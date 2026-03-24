const std = @import("std");
const ast = @import("../ast.zig");
const diagnostics = @import("../diagnostics.zig");

pub const ParseError = error{ ParseFailed, OutOfMemory };

pub fn parse(
    allocator: std.mem.Allocator,
    source: []const u8,
    diagnostic: *?diagnostics.Diagnostic,
) ParseError!ast.StyleSheet {
    diagnostic.* = null;
    var parser = Parser{
        .allocator = allocator,
        .source = source,
        .index = 0,
        .diagnostic = diagnostic,
    };
    return parser.parseStyleSheet();
}

const Parser = struct {
    allocator: std.mem.Allocator,
    source: []const u8,
    index: usize,
    diagnostic: *?diagnostics.Diagnostic,

    fn parseStyleSheet(self: *Parser) ParseError!ast.StyleSheet {
        var rules: std.ArrayList(ast.Rule) = .empty;
        errdefer {
            for (rules.items) |rule| {
                if (rule.declarations.len > 0) self.allocator.free(rule.declarations);
            }
            rules.deinit(self.allocator);
        }

        while (true) {
            self.skipWhitespace();
            if (self.eof()) break;
            try rules.append(self.allocator, try self.parseRule());
        }

        return .{ .rules = if (rules.items.len == 0) &.{} else try rules.toOwnedSlice(self.allocator) };
    }

    fn parseRule(self: *Parser) ParseError!ast.Rule {
        const selector = try self.parseSelector();
        self.skipWhitespace();
        try self.expectChar('{', "expected '{' after selector");

        var declarations: std.ArrayList(ast.Declaration) = .empty;
        errdefer declarations.deinit(self.allocator);

        while (true) {
            self.skipWhitespace();
            if (self.consumeChar('}')) break;

            const name = try self.parseIdentifier("expected declaration name");
            self.skipWhitespace();
            try self.expectChar(':', "expected ':' after declaration name");
            self.skipWhitespace();
            const value = try self.parseValue();
            self.skipWhitespace();
            try self.expectChar(';', "expected ';' after declaration");

            try declarations.append(self.allocator, .{
                .name = name,
                .value = value,
            });
        }

        return .{
            .selector = selector,
            .declarations = if (declarations.items.len == 0) &.{} else try declarations.toOwnedSlice(self.allocator),
        };
    }

    fn parseSelector(self: *Parser) ParseError!ast.Selector {
        if (self.eof()) return self.fail("expected selector");
        return switch (self.peek()) {
            '.' => blk: {
                self.index += 1;
                break :blk .{ .class_name = try self.parseIdentifier("expected class selector") };
            },
            '#' => blk: {
                self.index += 1;
                break :blk .{ .id = try self.parseIdentifier("expected id selector") };
            },
            else => .{ .tag = try self.parseIdentifier("expected tag selector") },
        };
    }

    fn parseValue(self: *Parser) ParseError!ast.StyleValue {
        if (self.eof()) return self.fail("expected style value");
        const char = self.peek();

        if (char == '"' or char == '\'') {
            return .{ .string = try self.parseQuotedString() };
        }
        if (char == '#') {
            const value = try self.parseColor();
            return .{ .color = value };
        }
        if (std.ascii.isDigit(char) or ((char == '-' or char == '+') and self.hasDigitAfterSign())) {
            return .{ .number = try self.parseNumber() };
        }
        return .{ .identifier = try self.parseIdentifier("expected style value") };
    }

    fn parseColor(self: *Parser) ParseError![]const u8 {
        const start = self.index;
        self.index += 1;
        const hex_start = self.index;
        while (!self.eof() and std.ascii.isHex(self.peek())) {
            self.index += 1;
        }
        if (self.index == hex_start) return self.fail("expected hex color value");
        return self.source[start..self.index];
    }

    fn parseNumber(self: *Parser) ParseError!f64 {
        const start = self.index;
        if (self.peek() == '-' or self.peek() == '+') self.index += 1;
        while (!self.eof() and std.ascii.isDigit(self.peek())) {
            self.index += 1;
        }
        if (!self.eof() and self.peek() == '.') {
            self.index += 1;
            while (!self.eof() and std.ascii.isDigit(self.peek())) {
                self.index += 1;
            }
        }
        return std.fmt.parseFloat(f64, self.source[start..self.index]) catch return self.fail("invalid number literal");
    }

    fn parseQuotedString(self: *Parser) ParseError![]const u8 {
        const quote = self.peek();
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

    fn hasDigitAfterSign(self: *Parser) bool {
        return self.index + 1 < self.source.len and std.ascii.isDigit(self.source[self.index + 1]);
    }

    fn expectChar(self: *Parser, char: u8, message: []const u8) ParseError!void {
        if (!self.consumeChar(char)) return self.fail(message);
    }

    fn consumeChar(self: *Parser, char: u8) bool {
        if (self.eof() or self.source[self.index] != char) return false;
        self.index += 1;
        return true;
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
    return std.ascii.isAlphabetic(char) or char == '_' or char == '-';
}

fn isIdentifierContinue(char: u8) bool {
    return isIdentifierStart(char) or std.ascii.isDigit(char);
}


test "parse zss stylesheet" {
    const allocator = std.testing.allocator;
    var diagnostic: ?diagnostics.Diagnostic = null;
    var stylesheet = try parse(
        allocator,
        "view { color: #ff00aa; padding: 16; } .hero { font-size: 24; }",
        &diagnostic,
    );
    defer stylesheet.deinit(allocator);

    try std.testing.expect(diagnostic == null);
    try std.testing.expectEqual(@as(usize, 2), stylesheet.rules.len);
    try std.testing.expectEqualStrings("view", stylesheet.rules[0].selector.tag);
    try std.testing.expectEqualStrings("color", stylesheet.rules[0].declarations[0].name);
    try std.testing.expectEqualStrings("#ff00aa", stylesheet.rules[0].declarations[0].value.color);
    try std.testing.expectEqualStrings("hero", stylesheet.rules[1].selector.class_name);
}


test "parse zss reports invalid declaration" {
    const allocator = std.testing.allocator;
    var diagnostic: ?diagnostics.Diagnostic = null;
    const result = parse(allocator, "view { color #fff; }", &diagnostic);

    try std.testing.expectError(error.ParseFailed, result);
    try std.testing.expect(diagnostic != null);
    try std.testing.expectEqualStrings("expected ':' after declaration name", diagnostic.?.message);
}
