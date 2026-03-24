//! ZML (Zig Markup Language) Parser
//!
//! This module implements a recursive descent parser for ZML, which is an HTML-like
//! markup language with Svelte-style top-level blocks for scripts, styles, and imports.
//! The parser converts raw source text into the AST structures defined in `ast.zig`.
//!
//! ## Parsing Strategy
//! - Recursive descent with manual tokenization for simplicity and performance
//! - Single-pass parsing with position tracking for error reporting
//! - Supports HTML-like elements, attributes, text content, and top-level blocks
//! - Whitespace handling: ignorable text nodes are filtered out automatically
//!
//! ## Supported Features
//! - HTML-like elements: `<div class="container">content</div>`
//! - Self-closing elements: `<spacer />`
//! - Attributes with quoted values: `class="hero"`, `id="main"`
//! - Top-level script blocks: `<script lang="zig">...code...</script>`
//! - Top-level style blocks: `<style lang="zss">...styles...</style>`
//! - Component imports: `<import src="./Button.zml" as="Button" />`
//! - Text content and whitespace handling
//!
//! ## Error Handling
//! - Detailed error messages with source position information
//! - Proper cleanup of partially parsed structures on failure
//! - Validation of tag matching, attribute syntax, and block termination
//!
//! ## Implementation Notes
//! - The parser maintains an index into the source string rather than creating tokens
//! - Memory is allocated using the provided allocator and properly cleaned up
//! - Top-level blocks must appear before regular markup elements
//! - Import blocks must be self-closing and require both src and as attributes
//!
//! ## TODOs and Future Enhancements
//! - Add support for comments in ZML markup
//! - Consider adding support for custom delimiters or template syntax
//! - Add support for entity decoding (e.g., &lt;, &gt;, &amp;)
//! - Consider adding position information to AST nodes for better error reporting
//! - Add support for conditional compilation directives
//! - Consider adding validation for specific element types and required attributes

const std = @import("std");
const ast = @import("../ast.zig");
const diagnostics = @import("../diagnostics.zig");

/// Error types that can occur during parsing
/// ParseFailed: Syntax errors, validation errors, structural problems
/// OutOfMemory: Allocation failures (propagated from allocator)
pub const ParseError = error{ ParseFailed, OutOfMemory };

/// Main entry point for parsing ZML source code
/// 
/// # Parameters
/// - allocator: Memory allocator for AST structures
/// - source: Raw ZML source code to parse
/// - diagnostic: Output parameter for error information (null on success)
/// 
/// # Returns
/// - Parsed AST document on success
/// - ParseFailed on syntax errors with diagnostic information
/// - OutOfMemory if allocation fails
/// 
/// # Notes
/// The caller is responsible for calling `document.deinit(allocator)` to free memory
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

/// Internal parser implementation using recursive descent
/// 
/// This struct contains the parsing state and methods for parsing different
/// parts of ZML syntax. The parser maintains a position index into the source
/// string and uses manual lookahead for parsing decisions.
const Parser = struct {
    allocator: std.mem.Allocator,
    source: []const u8,
    index: usize,
    diagnostic: *?diagnostics.Diagnostic,

    /// Parse a complete ZML document with top-level blocks and markup
    /// 
    /// This is the main parsing entry point that handles:
    /// - Top-level import blocks
    /// - Top-level script blocks (max one)
    /// - Top-level style blocks (max one)
    /// - Regular markup elements and text
    /// 
    /// # Returns
    /// Complete AST document with all parsed content
    /// 
    /// # Error Handling
    /// - Duplicate top-level blocks are rejected
    /// - Malformed syntax generates detailed diagnostics
    /// - Memory is properly cleaned up on failure
    fn parseDocument(self: *Parser) ParseError!ast.Document {
        var nodes: std.ArrayList(ast.Node) = .empty;
        var script: ?ast.ScriptBlock = null;
        var style: ?ast.StyleBlock = null;
        var imports: std.ArrayList(ast.Import) = .empty;
        errdefer {
            // Clean up on error to prevent memory leaks
            for (nodes.items) |*node| {
                node.deinit(self.allocator);
            }
            nodes.deinit(self.allocator);
            imports.deinit(self.allocator);
        }

        // Parse top-level content until EOF
        while (true) {
            self.skipWhitespace();
            if (self.eof()) break;
            
            // Handle top-level blocks first (must appear before markup)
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
            
            // Parse regular markup elements
            const node = try self.parseNode();
            if (isIgnorableText(node)) continue; // Skip whitespace-only text
            try nodes.append(self.allocator, node);
        }

        return .{
            .nodes = if (nodes.items.len == 0) &.{} else try nodes.toOwnedSlice(self.allocator),
            .script = script,
            .style = style,
            .imports = if (imports.items.len == 0) &.{} else try imports.toOwnedSlice(self.allocator),
        };
    }

    /// Parse a single node (element or text)
    /// 
    /// This is the main dispatch method that decides whether to parse an element
    /// (starts with '<') or text content based on the next character.
    fn parseNode(self: *Parser) ParseError!ast.Node {
        if (self.peek() == '<') {
            return self.parseElement();
        }
        return self.parseText();
    }

    /// Parse an HTML-like element with attributes and children
    /// 
    /// Handles both regular elements with children and self-closing elements.
    /// Validates proper tag matching and attribute syntax.
    /// 
    /// # Grammar
    /// element ::= '<' name attributes '>' children '</' name '>'
    ///           | '<' name attributes '/>'
    /// 
    /// # Returns
    /// Complete AST element with parsed attributes and children
    fn parseElement(self: *Parser) ParseError!ast.Node {
        try self.expectChar('<', "expected '<'");
        if (self.eof()) return self.fail("unexpected end of input after '<'");
        if (self.peek() == '/') return self.fail("unexpected closing tag");

        const name = try self.parseIdentifier("expected tag name");
        var attributes: std.ArrayList(ast.Attribute) = .empty;
        errdefer attributes.deinit(self.allocator);

        // Parse attributes until closing bracket
        while (true) {
            self.skipWhitespace();
            if (self.startsWith("/>")) {
                // Self-closing element
                self.index += 2;
                return .{ .element = .{
                    .name = name,
                    .attributes = if (attributes.items.len == 0) &.{} else try attributes.toOwnedSlice(self.allocator),
                    .children = &.{},
                    .self_closing = true,
                } };
            }
            if (self.consumeChar('>')) break; // Start of children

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

        // Parse children until closing tag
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
                // Closing tag found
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
            if (isIgnorableText(child)) continue; // Skip whitespace-only text
            try children.append(self.allocator, child);
        }

        return .{ .element = .{
            .name = name,
            .attributes = if (attributes.items.len == 0) &.{} else try attributes.toOwnedSlice(self.allocator),
            .children = if (children.items.len == 0) &.{} else try children.toOwnedSlice(self.allocator),
            .self_closing = false,
        } };
    }

    /// Parse text content until the next '<' character
    /// 
    /// Text nodes include all characters up to (but not including) the next '<'.
    /// This method does not perform any entity decoding or whitespace normalization.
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
