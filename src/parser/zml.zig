const std = @import("std");
const ast = @import("../ast.zig");
const diagnostics = @import("../diagnostics.zig");

pub const ParseError = error{ ParseFailed, OutOfMemory };

pub fn parse(
    allocator: std.mem.Allocator,
    source: []const u8,
    diagnostic: *?diagnostics.Diagnostic,
) ParseError!ast.Document {
    diagnostic.* = null;
    var parser = Parser{
        .allocator = allocator,
        .source = source,
        .index = 0,
        .diagnostic = diagnostic,
    };
    return parser.parseDocument();
}

const Parser = struct {
    allocator: std.mem.Allocator,
    source: []const u8,
    index: usize,
    diagnostic: *?diagnostics.Diagnostic,

    fn parseDocument(self: *Parser) ParseError!ast.Document {
        var nodes: std.ArrayList(ast.Node) = .empty;
        var script: ?ast.ScriptBlock = null;
        var style: ?ast.StyleBlock = null;
        var imports: std.ArrayList(ast.Import) = .empty;
        errdefer {
            for (nodes.items) |*node| {
                node.deinit(self.allocator);
            }
            nodes.deinit(self.allocator);
            imports.deinit(self.allocator);
        }

        while (true) {
            self.skipWhitespace();
            if (self.eof()) break;
            if (self.startsWithTopLevelTag("import")) {
                try imports.append(self.allocator, try self.parseImportBlock());
                continue;
            }
            if (self.startsWithTopLevelTag("script")) {
                if (script != null) return self.fail("duplicate top-level script block");
                script = try self.parseScriptBlock();
                continue;
            }
            if (self.startsWithTopLevelTag("style")) {
                if (style != null) return self.fail("duplicate top-level style block");
                style = try self.parseStyleBlock();
                continue;
            }
            const node = try self.parseNode();
            if (isIgnorableText(node)) continue;
            try nodes.append(self.allocator, node);
        }

        return .{
            .nodes = if (nodes.items.len == 0) &.{} else try nodes.toOwnedSlice(self.allocator),
            .script = script,
            .style = style,
            .imports = if (imports.items.len == 0) &.{} else try imports.toOwnedSlice(self.allocator),
        };
    }

    fn parseNode(self: *Parser) ParseError!ast.Node {
        if (self.peek() == '<') {
            return self.parseElement();
        }
        return self.parseText();
    }

    fn parseElement(self: *Parser) ParseError!ast.Node {
        try self.expectChar('<', "expected '<'");
        if (self.eof()) return self.fail("unexpected end of input after '<'");
        if (self.peek() == '/') return self.fail("unexpected closing tag");

        const name = try self.parseIdentifier("expected tag name");
        var attributes: std.ArrayList(ast.Attribute) = .empty;
        errdefer attributes.deinit(self.allocator);

        while (true) {
            self.skipWhitespace();
            if (self.startsWith("/>")) {
                self.index += 2;
                return .{ .element = .{
                    .name = name,
                    .attributes = if (attributes.items.len == 0) &.{} else try attributes.toOwnedSlice(self.allocator),
                    .children = &.{},
                    .self_closing = true,
                } };
            }
            if (self.consumeChar('>')) break;

            const attribute_name = try self.parseIdentifier("expected attribute name");
            self.skipWhitespace();
            try self.expectChar('=', "expected '=' after attribute name");
            self.skipWhitespace();
            const attribute_value = try self.parseQuotedString();
            try attributes.append(self.allocator, .{
                .name = attribute_name,
                .value = attribute_value,
            });
        }

        var children: std.ArrayList(ast.Node) = .empty;
        errdefer {
            for (children.items) |*child| {
                child.deinit(self.allocator);
            }
            children.deinit(self.allocator);
        }

        while (true) {
            self.skipWhitespace();
            if (self.startsWith("</")) {
                self.index += 2;
                const closing_name = try self.parseIdentifier("expected closing tag name");
                if (!std.mem.eql(u8, closing_name, name)) {
                    return self.fail("mismatched closing tag");
                }
                self.skipWhitespace();
                try self.expectChar('>', "expected '>' after closing tag");
                break;
            }
            if (self.eof()) return self.fail("unterminated element");

            const child = try self.parseNode();
            if (isIgnorableText(child)) continue;
            try children.append(self.allocator, child);
        }

        return .{ .element = .{
            .name = name,
            .attributes = if (attributes.items.len == 0) &.{} else try attributes.toOwnedSlice(self.allocator),
            .children = if (children.items.len == 0) &.{} else try children.toOwnedSlice(self.allocator),
            .self_closing = false,
        } };
    }

    fn parseText(self: *Parser) ParseError!ast.Node {
        const start = self.index;
        while (!self.eof() and self.peek() != '<') {
            self.index += 1;
        }
        return .{ .text = .{ .content = self.source[start..self.index] } };
    }

    fn parseQuotedString(self: *Parser) ParseError![]const u8 {
        if (self.eof()) return self.fail("expected quoted string");
        const quote = self.peek();
        if (quote != '"' and quote != '\'') return self.fail("expected quoted string");
        self.index += 1;
        const start = self.index;
        while (!self.eof() and self.peek() != quote) {
            self.index += 1;
        }
        if (self.eof()) return self.fail("unterminated string literal");
        const value = self.source[start..self.index];
        self.index += 1;
        return value;
    }

    fn parseIdentifier(self: *Parser, message: []const u8) ParseError![]const u8 {
        if (self.eof()) return self.fail(message);
        const start = self.index;
        if (!isIdentifierStart(self.peek())) return self.fail(message);
        self.index += 1;
        while (!self.eof() and isIdentifierContinue(self.peek())) {
            self.index += 1;
        }
        return self.source[start..self.index];
    }

    fn expectChar(self: *Parser, char: u8, message: []const u8) ParseError!void {
        if (!self.consumeChar(char)) return self.fail(message);
    }

    fn consumeChar(self: *Parser, char: u8) bool {
        if (self.eof() or self.source[self.index] != char) return false;
        self.index += 1;
        return true;
    }

    fn startsWith(self: *Parser, needle: []const u8) bool {
        return std.mem.startsWith(u8, self.source[self.index..], needle);
    }

    fn startsWithTopLevelTag(self: *Parser, name: []const u8) bool {
        if (!self.startsWith("<")) return false;
        const after_open = self.index + 1;
        if (after_open + name.len > self.source.len) return false;
        if (!std.mem.eql(u8, self.source[after_open .. after_open + name.len], name)) return false;
        if (after_open + name.len >= self.source.len) return false;

        const terminator = self.source[after_open + name.len];
        return std.ascii.isWhitespace(terminator) or terminator == '>';
    }

    fn parseScriptBlock(self: *Parser) ParseError!ast.ScriptBlock {
        const parsed = try self.parseTopLevelBlock("script", "zig");
        return .{ .lang = parsed.lang, .content = parsed.content };
    }

    fn parseStyleBlock(self: *Parser) ParseError!ast.StyleBlock {
        const parsed = try self.parseTopLevelBlock("style", "zss");
        return .{ .lang = parsed.lang, .content = parsed.content };
    }

    fn parseImportBlock(self: *Parser) ParseError!ast.Import {
        try self.expectChar('<', "expected '<'");
        const name = try self.parseIdentifier("expected tag name");
        if (!std.mem.eql(u8, name, "import")) {
            return self.fail("unexpected top-level import block");
        }

        var attributes: std.ArrayList(ast.Attribute) = .empty;
        defer attributes.deinit(self.allocator);

        while (true) {
            self.skipWhitespace();
            if (self.startsWith("/>")) {
                self.index += 2;
                break;
            }
            if (self.consumeChar('>')) return self.fail("top-level import blocks must be self closing");

            const attribute_name = try self.parseIdentifier("expected attribute name");
            self.skipWhitespace();
            try self.expectChar('=', "expected '=' after attribute name");
            self.skipWhitespace();
            const attribute_value = try self.parseQuotedString();
            try attributes.append(self.allocator, .{ .name = attribute_name, .value = attribute_value });
        }

        const src = attributeValue(attributes.items, "src") orelse return self.fail("top-level import blocks require src");
        const alias = attributeValue(attributes.items, "as") orelse return self.fail("top-level import blocks require as");
        return .{ .src = src, .alias = alias };
    }

    fn parseTopLevelBlock(
        self: *Parser,
        expected_name: []const u8,
        default_lang: []const u8,
    ) ParseError!struct { lang: []const u8, content: []const u8 } {
        try self.expectChar('<', "expected '<'");
        const name = try self.parseIdentifier("expected tag name");
        if (!std.mem.eql(u8, name, expected_name)) {
            return self.fail("unexpected top-level block");
        }

        var attributes: std.ArrayList(ast.Attribute) = .empty;
        defer attributes.deinit(self.allocator);

        while (true) {
            self.skipWhitespace();
            if (self.startsWith("/>")) return self.fail("top-level block cannot be self closing");
            if (self.consumeChar('>')) break;

            const attribute_name = try self.parseIdentifier("expected attribute name");
            self.skipWhitespace();
            try self.expectChar('=', "expected '=' after attribute name");
            self.skipWhitespace();
            const attribute_value = try self.parseQuotedString();
            try attributes.append(self.allocator, .{ .name = attribute_name, .value = attribute_value });
        }

        const closing_tag = if (std.mem.eql(u8, expected_name, "script")) "</script>" else "</style>";
        const close_index = std.mem.indexOfPos(u8, self.source, self.index, closing_tag) orelse {
            return self.fail("unterminated top-level block");
        };
        const content = self.source[self.index..close_index];
        self.index = close_index + closing_tag.len;

        return .{
            .lang = attributeValue(attributes.items, "lang") orelse default_lang,
            .content = content,
        };
    }

    fn skipWhitespace(self: *Parser) void {
        while (!self.eof() and std.ascii.isWhitespace(self.peek())) {
            self.index += 1;
        }
    }

    fn peek(self: *Parser) u8 {
        return self.source[self.index];
    }

    fn eof(self: *Parser) bool {
        return self.index >= self.source.len;
    }

    fn fail(self: *Parser, message: []const u8) ParseError {
        self.diagnostic.* = diagnostics.Diagnostic.init(self.source, self.index, message);
        return error.ParseFailed;
    }
};

fn isIdentifierStart(char: u8) bool {
    return std.ascii.isAlphabetic(char) or char == '_' or char == ':';
}

fn isIdentifierContinue(char: u8) bool {
    return isIdentifierStart(char) or std.ascii.isDigit(char) or char == '-';
}

fn isIgnorableText(node: ast.Node) bool {
    return switch (node) {
        .text => |text| isWhitespaceOnly(text.content),
        .element => false,
    };
}

fn isWhitespaceOnly(text: []const u8) bool {
    for (text) |char| {
        if (!std.ascii.isWhitespace(char)) return false;
    }
    return true;
}

fn attributeValue(attributes: []const ast.Attribute, name: []const u8) ?[]const u8 {
    for (attributes) |attribute| {
        if (std.mem.eql(u8, attribute.name, name)) return attribute.value;
    }
    return null;
}


test "parse zml document with nested elements" {
    const allocator = std.testing.allocator;
    var diagnostic: ?diagnostics.Diagnostic = null;
    var document = try parse(
        allocator,
        "<view class=\"hero\"><text>Hello</text><spacer /></view>",
        &diagnostic,
    );
    defer document.deinit(allocator);

    try std.testing.expect(diagnostic == null);
    try std.testing.expectEqual(@as(usize, 1), document.nodes.len);

    const root = document.nodes[0].element;
    try std.testing.expectEqualStrings("view", root.name);
    try std.testing.expectEqual(@as(usize, 1), root.attributes.len);
    try std.testing.expectEqualStrings("class", root.attributes[0].name);
    try std.testing.expectEqualStrings("hero", root.attributes[0].value);
    try std.testing.expectEqual(@as(usize, 2), root.children.len);
    try std.testing.expectEqualStrings("text", root.children[0].element.name);
    try std.testing.expectEqualStrings("Hello", root.children[0].element.children[0].text.content);
    try std.testing.expect(root.children[1].element.self_closing);
}


test "parse zml document with html-like tag names" {
    const allocator = std.testing.allocator;
    var diagnostic: ?diagnostics.Diagnostic = null;
    var document = try parse(
        allocator,
        "<div class=\"shell\"><span>Hello</span><button class=\"cta\">Ship it</button></div>",
        &diagnostic,
    );
    defer document.deinit(allocator);

    try std.testing.expect(diagnostic == null);
    try std.testing.expectEqual(@as(usize, 1), document.nodes.len);
    try std.testing.expectEqualStrings("div", document.nodes[0].element.name);
    try std.testing.expectEqualStrings("span", document.nodes[0].element.children[0].element.name);
    try std.testing.expectEqualStrings("button", document.nodes[0].element.children[1].element.name);
}


test "parse zml document with top-level script and style blocks" {
    const allocator = std.testing.allocator;
    var diagnostic: ?diagnostics.Diagnostic = null;
    var document = try parse(
        allocator,
        "<script lang=\"zig\">const count: i32 = 1;</script><style lang=\"zss\">div { padding: 16; }</style><div>Hello</div>",
        &diagnostic,
    );
    defer document.deinit(allocator);

    try std.testing.expect(diagnostic == null);
    try std.testing.expect(document.script != null);
    try std.testing.expect(document.style != null);
    try std.testing.expectEqualStrings("zig", document.script.?.lang);
    try std.testing.expectEqualStrings("const count: i32 = 1;", document.script.?.content);
    try std.testing.expectEqualStrings("zss", document.style.?.lang);
    try std.testing.expectEqualStrings("div { padding: 16; }", document.style.?.content);
    try std.testing.expectEqual(@as(usize, 1), document.nodes.len);
    try std.testing.expectEqualStrings("div", document.nodes[0].element.name);
}


test "parse zml document with top-level imports" {
    const allocator = std.testing.allocator;
    var diagnostic: ?diagnostics.Diagnostic = null;
    var document = try parse(
        allocator,
        "<import src=\"./Button.zml\" as=\"Button\" /><div><Button /></div>",
        &diagnostic,
    );
    defer document.deinit(allocator);

    try std.testing.expect(diagnostic == null);
    try std.testing.expectEqual(@as(usize, 1), document.imports.len);
    try std.testing.expectEqualStrings("./Button.zml", document.imports[0].src);
    try std.testing.expectEqualStrings("Button", document.imports[0].alias);
    try std.testing.expectEqualStrings("Button", document.nodes[0].element.children[0].element.name);
}


test "parse zml reports mismatched closing tag" {
    const allocator = std.testing.allocator;
    var diagnostic: ?diagnostics.Diagnostic = null;
    const result = parse(allocator, "<view><text></view>", &diagnostic);

    try std.testing.expectError(error.ParseFailed, result);
    try std.testing.expect(diagnostic != null);
    try std.testing.expectEqualStrings("mismatched closing tag", diagnostic.?.message);
}
