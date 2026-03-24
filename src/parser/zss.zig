//! ZSS (Zig Style Sheet) Parser
//!
//! This module implements a CSS-like parser for ZSS, the styling language used
//! by zzag components. It parses stylesheet source into AST structures that can
//! be merged with utility classes and applied to elements during compilation.
//!
//! ## Supported ZSS Features
//! - **Selectors**: Tag selectors (`div`), class selectors (`.hero`), ID selectors (`#main`)
//! - **Properties**: CSS-like property names with kebab-case (`font-size`, `background-color`)
//! - **Values**: Identifiers, quoted strings, hex colors, numeric values
//! - **Rules**: Complete rule sets with selectors and declaration blocks
//! - **Whitespace**: Flexible whitespace handling for readability
//!
//! ## Grammar
//! ```zss
//! stylesheet ::= rule*
//! rule       ::= selector '{' declaration* '}'
//! selector   ::= tag | '.' class | '#' id
//! declaration ::= property ':' value ';'
//! property   ::= identifier
//! value      ::= identifier | string | color | number
//! color      ::= '#' hex-digit+
//! number     ::= ['+'|'-'] digit+ ['.' digit+]
//! string     ::= '"' ~'"' | "'" ~"'"
//! ```
//!
//! ## Implementation Strategy
//! - Recursive descent parser with manual tokenization
//! - Single-pass parsing with position tracking for errors
//! - Minimal memory allocation with arena-friendly patterns
//! - Strict validation with detailed error messages
//!
//! ## Error Handling
//! - Detailed error messages with source position
//! - Proper cleanup of partial parses on failure
//! - Validation of syntax and structure
//!
//! ## Limitations
//! - No support for complex selectors (descendant, child, sibling)
//! - No support for media queries or conditional rules
//! - No support for CSS custom properties (variables)
//! - No support for comments or whitespace preservation
//!
//! ## TODOs and Future Enhancements
//! - Add support for complex selectors and combinators
//! - Consider adding media queries and conditional rules
//! - Add support for CSS custom properties and calc() expressions
//! - Consider adding comments and whitespace preservation options
//! - Add support for @import statements within stylesheets
//! - Consider adding validation for specific properties and values

const std = @import("std");
const ast = @import("../ast.zig");
const diagnostics = @import("../diagnostics.zig");

/// Error types that can occur during ZSS parsing
/// - ParseFailed: Syntax errors, validation failures, structural problems
/// - OutOfMemory: Allocation failures (propagated from allocator)
pub const ParseError = error{ ParseFailed, OutOfMemory };

/// Main entry point for parsing ZSS source code
/// 
/// # Parameters
/// - allocator: Memory allocator for AST structures
/// - source: Raw ZSS source code to parse
/// - diagnostic: Output parameter for error information (null on success)
/// 
/// # Returns
/// - Parsed AST stylesheet on success
/// - ParseFailed on syntax errors with diagnostic information
/// - OutOfMemory if allocation fails
/// 
/// # Notes
/// The caller is responsible for calling `stylesheet.deinit(allocator)` to free memory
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

/// Internal parser implementation using recursive descent
/// 
/// This struct contains the parsing state and methods for parsing different
/// parts of ZSS syntax. The parser maintains a position index into the source
/// string and uses manual lookahead for parsing decisions.
const Parser = struct {
    allocator: std.mem.Allocator,
    source: []const u8,
    index: usize,
    diagnostic: *?diagnostics.Diagnostic,

    /// Parse a complete ZSS stylesheet
    /// 
    /// Parses a sequence of rules until EOF, handling whitespace
    /// and creating the final stylesheet structure.
    /// 
    /// # Returns
    /// Complete AST stylesheet with all parsed rules
    fn parseStyleSheet(self: *Parser) ParseError!ast.StyleSheet {
        var rules: std.ArrayList(ast.Rule) = .empty;
        errdefer {
            // Clean up on error to prevent memory leaks
            for (rules.items) |rule| {
                if (rule.declarations.len > 0) self.allocator.free(rule.declarations);
            }
            rules.deinit(self.allocator);
        }

        // Parse rules until end of file
        while (true) {
            self.skipWhitespace();
            if (self.eof()) break;
            try rules.append(self.allocator, try self.parseRule());
        }

        return .{ .rules = if (rules.items.len == 0) &.{} else try rules.toOwnedSlice(self.allocator) };
    }

    /// Parse a single CSS-like rule
    /// 
    /// Parses the form: `selector { declaration1; declaration2; ... }`
    /// 
    /// # Returns
    /// Complete AST rule with selector and declarations
    fn parseRule(self: *Parser) ParseError!ast.Rule {
        const selector = try self.parseSelector();
        self.skipWhitespace();
        try self.expectChar('{', "expected '{' after selector");

        var declarations: std.ArrayList(ast.Declaration) = .empty;
        errdefer declarations.deinit(self.allocator);

        // Parse declarations until closing brace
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

    /// Parse a CSS-like selector
    /// 
    /// Supports three types of selectors:
    /// - Tag selectors: `div`, `span`, `view`
    /// - Class selectors: `.hero`, `.button` (dot without class name)
    /// - ID selectors: `#main`, `#header` (hash without id name)
    /// 
    /// # Returns
    /// AST selector of the appropriate type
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

    /// Parse a style value (identifier, string, color, or number)
    /// 
    /// Determines the value type based on the first character:
    /// - Quoted strings: `"value"` or `'value'`
    /// - Hex colors: `#ff00aa`, `#123`
    /// - Numbers: `16`, `1.5`, `-10`, `+0.5`
    /// - Identifiers: everything else
    /// 
    /// # Returns
    /// AST style value of the appropriate type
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

    /// Parse a hex color value starting with #
    /// 
    /// Parses hex color values like `#ff00aa` or `#123`.
    /// The raw string (including #) is returned for later processing.
    /// 
    /// # Returns
    /// Raw hex color string including the # prefix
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

    /// Parse a numeric value (integer or floating point)
    /// 
    /// Supports signed integers and floating point numbers:
    /// - Integers: `16`, `-10`, `+5`
    /// - Floats: `1.5`, `-0.25`, `+3.14`
    /// 
    /// # Returns
    /// Parsed numeric value as f64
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

    /// Parse a quoted string value
    /// 
    /// Parses strings enclosed in single or double quotes.
    /// The quotes are not included in the returned value.
    /// 
    /// # Returns
    /// String content without surrounding quotes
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

    /// Parse an identifier (property name, class, ID, or tag)
    /// 
    /// Identifiers can contain letters, digits, hyphens, and underscores,
    /// but must start with a letter, hyphen, or underscore.
    /// 
    /// # Parameters
    /// - message: Error message if parsing fails
    /// 
    /// # Returns
    /// Parsed identifier string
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
