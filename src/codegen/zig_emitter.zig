//! Legacy Zig Code Generation Emitter
//!
//! This module implements a simplified Zig code generation logic that converts parsed
//! ZML documents into executable Zig source code. This appears to be an older
//! version of the codegen emitter that generates basic Zig code without style
//! resolution or single-file component support.
//!
//! ## Generated Code Structure
//! The emitter produces Zig code with the following structure:
//! ```zig
//! const zzag = @import("zzag");
//!
//! pub const document: zzag.GeneratedDocument = .{
//!     .nodes = &.{
//!         .{ .element = .{
//!             .name = "view",
//!             .attributes = &.{ .{ .name = "class", .value = "hero" } },
//!             .children = &.{ ... },
//!             .self_closing = false,
//!         }},
//!         .{ .text = .{ .content = "Hello" } },
//!     },
//! };
//! ```
//!
//! ## Code Generation Process
//! 1. **Header**: Import zzag module
//! 2. **Document**: Generate document tree structure
//! 3. **Nodes**: Recursively generate element and text nodes
//! 4. **Attributes**: Generate attribute arrays with escaped strings
//! 
//! ## Limitations
//! - No style resolution (styles are not processed)
//! - No single-file component support (no script/style blocks)
//! - No utility class resolution
//! - No ZSS stylesheet integration
//! - Basic attribute and node generation only
//!
//! ## String Escaping
//! All string literals are properly escaped for Zig syntax:
//! - Backslashes: `\\`
//! - Quotes: `\"`
//! - Newlines: `\n`
//! - Carriage returns: `\r`
//! - Tabs: `\t`
//!
//! ## Formatting Standards
//! - 4-space indentation for nested structures
//! - Field ordering: name, attributes, children, self_closing
//! - Optional fields omitted when null/undefined
//!
//! ## TODOs and Future Enhancements
//! - Consider migrating to the full emitter.zig implementation
//! - Add style resolution support
//! - Add single-file component support
//! - Consider adding utility class resolution
//! - Add support for ZSS stylesheet integration
//! - Consider deprecating this in favor of the full emitter

const std = @import("std");
const ast = @import("../ast.zig");

/// Emit Zig source code from a ZML document (legacy version)
/// 
/// This is the main entry point for basic code generation. It converts a parsed
//! ZML document into executable Zig source code that represents the same
//! document structure, but without style resolution or advanced features.
/// 
/// # Parameters
/// - allocator: Memory allocator for generated code
/// - document: Parsed ZML AST document
/// 
/// # Returns
/// Allocated string containing generated Zig source code
/// 
/// # Limitations
/// This legacy version does not include:
//! - Style resolution from ZSS or utility classes
//! - Single-file component script/style blocks
//! - Advanced code generation features
/// 
/// # Generated Code
/// See module documentation for the basic generated code structure
pub fn emitDocument(allocator: std.mem.Allocator, document: ast.Document) ![]u8 {
    var output: std.ArrayList(u8) = .empty;
    errdefer output.deinit(allocator);

    // Header with zzag import
    try output.appendSlice(allocator, "const zzag = @import(\"zzag\");\n\n");
    
    // Document structure with nodes (no style resolution)
    try output.appendSlice(allocator, "pub const document: zzag.GeneratedDocument = .{\n");
    try output.appendSlice(allocator, "    .nodes = &.{\n");
    for (document.nodes) |node| {
        try appendNode(allocator, &output, node, 2);
    }
    try output.appendSlice(allocator, "    },\n");
    try output.appendSlice(allocator, "};\n");

    return try output.toOwnedSlice(allocator);
}

/// Append a node (element or text) to the generated output
/// 
/// Recursively generates Zig code for AST nodes with proper indentation.
/// This legacy version handles basic elements and text nodes without style processing.
/// 
/// # Parameters
/// - allocator: Memory allocator for string operations
/// - output: Output buffer to append to
/// - node: AST node to generate code for
/// - indent_level: Indentation level for formatting
fn appendNode(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    node: ast.Node,
    indent_level: usize,
) !void {
    try writeIndent(allocator, output, indent_level);
    switch (node) {
        .text => |text| {
            try output.appendSlice(allocator, ".{ .text = ");
            try appendQuoted(allocator, output, text.content);
            try output.appendSlice(allocator, " },\n");
        },
        .element => |element| {
            // Generate basic element structure (no style)
            try output.appendSlice(allocator, ".{ .element = .{\n");
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, ".name = ");
            try appendQuoted(allocator, output, element.name);
            try output.appendSlice(allocator, ",\n");
            
            // Generate attributes array
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, ".attributes = &.{\n");
            for (element.attributes) |attribute| {
                try writeIndent(allocator, output, indent_level + 2);
                try output.appendSlice(allocator, ".{ .name = ");
                try appendQuoted(allocator, output, attribute.name);
                try output.appendSlice(allocator, ", .value = ");
                try appendQuoted(allocator, output, attribute.value);
                try output.appendSlice(allocator, " },\n");
            }
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, "},\n");
            
            // Generate children recursively
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, ".children = &.{\n");
            for (element.children) |child| {
                try appendNode(allocator, output, child, indent_level + 2);
            }
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, "},\n");
            
            // Self-closing flag
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, if (element.self_closing) ".self_closing = true,\n" else ".self_closing = false,\n");
            
            // Close element structure
            try writeIndent(allocator, output, indent_level);
            try output.appendSlice(allocator, "} },\n");
        },
    }
}

/// Append a quoted string with proper Zig escaping
/// 
/// Escapes special characters for Zig string literals and wraps in quotes.
/// Handles backslashes, quotes, newlines, carriage returns, and tabs.
/// 
/// # Parameters
/// - allocator: Memory allocator for string operations
/// - output: Output buffer to append to
/// - value: String content to escape and quote
fn appendQuoted(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    value: []const u8,
) !void {
    try output.append(allocator, '"');
    for (value) |char| {
        switch (char) {
            '\\' => try output.appendSlice(allocator, "\\\\"),
            '"' => try output.appendSlice(allocator, "\\\""),
            '\n' => try output.appendSlice(allocator, "\\n"),
            '\r' => try output.appendSlice(allocator, "\\r"),
            '\t' => try output.appendSlice(allocator, "\\t"),
            else => try output.append(allocator, char),
        }
    }
    try output.append(allocator, '"');
}

/// Write indentation spaces for code formatting
/// 
/// Adds 4-space indentation based on the specified level for proper
/// Zig code formatting and readability.
/// 
/// # Parameters
/// - allocator: Memory allocator for string operations
/// - output: Output buffer to append to
/// - indent_level: Number of indentation levels
fn writeIndent(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    indent_level: usize,
) !void {
    var index: usize = 0;
    while (index < indent_level) : (index += 1) {
        try output.appendSlice(allocator, "    ");
    }
}


test "emit generated zig source from zml document" {
    const allocator = std.testing.allocator;
    const zml = @import("../parser/zml.zig");
    const diagnostics = @import("../diagnostics.zig");

    var diagnostic: ?diagnostics.Diagnostic = null;
    var document = try zml.parse(
        allocator,
        "<view class=\"hero\"><text>Hello</text></view>",
        &diagnostic,
    );
    defer document.deinit(allocator);

    const zig_source = try emitDocument(allocator, document);
    defer allocator.free(zig_source);

    try std.testing.expect(diagnostic == null);
    try std.testing.expect(std.mem.indexOf(u8, zig_source, "GeneratedDocument") != null);
    try std.testing.expect(std.mem.indexOf(u8, zig_source, "\"view\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, zig_source, "\"Hello\"") != null);
}
