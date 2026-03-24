//! Zig Code Generation Emitter
//!
//! This module implements the core Zig code generation logic that converts parsed
//! ZML documents into executable Zig source code. It generates structured Zig
//! code representing the document tree with resolved styles and embedded script/style
//! content for single-file components.
//!
//! ## Generated Code Structure
//! The emitter produces Zig code with the following structure:
//! ```zig
//! const zzag = @import("zzag");
//!
//! pub const component_script_zig_source: ?[]const u8 = "...";
//! pub const component_style_zss_source: ?[]const u8 = "...";
//!
//! pub const document: zzag.GeneratedDocument = .{
//!     .nodes = &.{
//!         .{ .element = .{
//!             .name = "view",
//!             .attributes = &.{ .{ .name = "class", .value = "hero" } },
//!             .style = .{ .display = .flex, .padding_top = 16, ... },
//!             .children = &.{ ... },
//!             .self_closing = false,
//!         }},
//!         .{ .text = .{ .content = "Hello" } },
//!     },
//! };
//! ```
//!
//! ## Code Generation Process
//! 1. **Header**: Import zzag module and declare constants
//! 2. **Script/Style**: Embed component script and style sources
//! 3. **Document**: Generate document tree with resolved styles
//! 4. **Nodes**: Recursively generate element and text nodes
//! 5. **Styles**: Emit resolved style properties with proper formatting
//! 6. **Attributes**: Generate attribute arrays with escaped strings
//!
//! ## Style Resolution
//! Styles are resolved at generation time by:
//! - Applying ZSS stylesheet rules based on selectors
//! - Resolving utility classes from the style resolver
//! - Merging all styles into final computed style
//! - Emitting only non-null style properties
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
//! - Field ordering: name, attributes, style, children, self_closing
//! - Style fields: display properties first, then visual, then typography
//! - Optional fields omitted when null/undefined
//!
//! ## Generated Types
//! The code generates structures compatible with:
//! - `zzag.GeneratedDocument`: Root document container
//! - `zzag.GeneratedNode`: Element or text node union
//! - `zzag.GeneratedElement`: Element with attributes and style
//! - `zzag.GeneratedStyle`: Resolved style properties
//! - `zzag.GeneratedLength`: Auto/full/px/percent values
//!
//! ## Memory Management
//! Generated code uses compile-time constants and slices:
//! - No dynamic allocation in generated code
//! - All strings are compile-time literals
//! - Arrays are slices of compile-time data
//! - Styles use optional fields for missing properties
//!
//! ## TODOs and Future Enhancements
//! - Add source map generation for debugging
//! - Consider adding pretty-printing options
//! - Add support for custom code generation templates
//! - Consider adding optimization passes
//! - Add support for conditional compilation flags
//! - Consider adding import generation for component dependencies

const std = @import("std");
const ast = @import("../ast.zig");
const generated = @import("../generated.zig");
const resolver = @import("../style/resolver.zig");

/// Emit Zig source code from a ZML document with resolved styles
/// 
/// This is the main entry point for code generation. It converts a parsed
//! ZML document into executable Zig source code that represents the same
//! document structure with resolved styles.
/// 
/// # Parameters
//! - allocator: Memory allocator for generated code
//! - document: Parsed ZML AST document
//! - stylesheet: Optional ZSS stylesheet for style resolution
//! 
/// # Returns
//! Allocated string containing generated Zig source code
/// 
/// # Generated Code
//! See module documentation for the complete generated code structure
pub fn emitDocument(
    allocator: std.mem.Allocator,
    document: ast.Document,
    stylesheet: ?*const ast.StyleSheet,
) ![]u8 {
    var output: std.ArrayList(u8) = .empty;
    errdefer output.deinit(allocator);

    // Header with zzag import
    try output.appendSlice(allocator, "const zzag = @import(\"zzag\");\n\n");
    
    // Component script and style sources for single-file components
    try output.appendSlice(allocator, "pub const component_script_zig_source: ?[]const u8 = ");
    try appendOptionalQuoted(allocator, &output, if (document.script) |script| script.content else null);
    try output.appendSlice(allocator, ";\n");
    try output.appendSlice(allocator, "pub const component_style_zss_source: ?[]const u8 = ");
    try appendOptionalQuoted(allocator, &output, if (document.style) |style| style.content else null);
    try output.appendSlice(allocator, ";\n\n");
    
    // Document structure with nodes
    try output.appendSlice(allocator, "pub const document: zzag.GeneratedDocument = .{\n");
    try output.appendSlice(allocator, "    .nodes = &.{\n");
    for (document.nodes) |node| {
        try appendNode(allocator, &output, node, 2, stylesheet);
    }
    try output.appendSlice(allocator, "    },\n");
    try output.appendSlice(allocator, "};\n");
    return try output.toOwnedSlice(allocator);
}

/// Append a node (element or text) to the generated output
/// 
/// Recursively generates Zig code for AST nodes with proper indentation
//! and style resolution. Handles both elements and text nodes.
/// 
/// # Parameters
//! - allocator: Memory allocator for string operations
//! - output: Output buffer to append to
//! - node: AST node to generate code for
//! - indent_level: Indentation level for formatting
//! - stylesheet: Optional stylesheet for style resolution
fn appendNode(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    node: ast.Node,
    indent_level: usize,
    stylesheet: ?*const ast.StyleSheet,
) !void {
    try writeIndent(allocator, output, indent_level);
    switch (node) {
        .text => |text| {
            try output.appendSlice(allocator, ".{ .text = ");
            try appendQuoted(allocator, output, text.content);
            try output.appendSlice(allocator, " },\n");
        },
        .element => |element| {
            // Resolve styles for this element
            const style = resolver.resolveElementStyle(element, stylesheet);
            
            // Generate element structure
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
            
            // Generate resolved style
            try appendStyle(allocator, output, style, indent_level + 1);
            
            // Generate children recursively
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, ".children = &.{\n");
            for (element.children) |child| {
                try appendNode(allocator, output, child, indent_level + 2, stylesheet);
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

fn appendStyle(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    style: generated.GeneratedStyle,
    indent_level: usize,
) !void {
    try writeIndent(allocator, output, indent_level);
    try output.appendSlice(allocator, ".style = .{\n");
    if (style.display) |display| {
        try writeIndent(allocator, output, indent_level + 1);
        const value = switch (display) {
            .block => ".block",
            .flex => ".flex",
            .text => ".text",
        };
        try appendFmt(allocator, output, ".display = {s},\n", .{value});
    }
    if (style.flex_grow) |value| {
        try writeIndent(allocator, output, indent_level + 1);
        try appendFmt(allocator, output, ".flex_grow = {d},\n", .{value});
    }
    if (style.flex_direction) |direction| {
        try writeIndent(allocator, output, indent_level + 1);
        const value = switch (direction) {
            .row => ".row",
            .column => ".column",
        };
        try appendFmt(allocator, output, ".flex_direction = {s},\n", .{value});
    }
    if (style.gap) |value| try appendNumberField(allocator, output, indent_level + 1, "gap", value);
    if (style.width) |value| try appendLengthField(allocator, output, indent_level + 1, "width", value);
    if (style.height) |value| try appendLengthField(allocator, output, indent_level + 1, "height", value);
    if (style.padding_top) |value| try appendNumberField(allocator, output, indent_level + 1, "padding_top", value);
    if (style.padding_right) |value| try appendNumberField(allocator, output, indent_level + 1, "padding_right", value);
    if (style.padding_bottom) |value| try appendNumberField(allocator, output, indent_level + 1, "padding_bottom", value);
    if (style.padding_left) |value| try appendNumberField(allocator, output, indent_level + 1, "padding_left", value);
    if (style.border_radius) |value| try appendNumberField(allocator, output, indent_level + 1, "border_radius", value);
    if (style.border_width) |value| try appendNumberField(allocator, output, indent_level + 1, "border_width", value);
    if (style.background_color) |value| try appendColorField(allocator, output, indent_level + 1, "background_color", value);
    if (style.text_color) |value| try appendColorField(allocator, output, indent_level + 1, "text_color", value);
    if (style.font_size) |value| try appendNumberField(allocator, output, indent_level + 1, "font_size", value);
    if (style.font_weight) |weight| {
        try writeIndent(allocator, output, indent_level + 1);
        const value = switch (weight) {
            .normal => ".normal",
            .medium => ".medium",
            .semibold => ".semibold",
            .bold => ".bold",
        };
        try appendFmt(allocator, output, ".font_weight = {s},\n", .{value});
    }
    if (style.border_color) |value| try appendColorField(allocator, output, indent_level + 1, "border_color", value);
    try writeIndent(allocator, output, indent_level);
    try output.appendSlice(allocator, "},\n");
}

fn appendNumberField(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    indent_level: usize,
    field_name: []const u8,
    value: f32,
) !void {
    try writeIndent(allocator, output, indent_level);
    try appendFmt(allocator, output, ".{s} = {d},\n", .{ field_name, value });
}

fn appendColorField(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    indent_level: usize,
    field_name: []const u8,
    value: u32,
) !void {
    try writeIndent(allocator, output, indent_level);
    try appendFmt(allocator, output, ".{s} = 0x{x:0>8},\n", .{ field_name, value });
}

fn appendLengthField(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    indent_level: usize,
    field_name: []const u8,
    value: generated.GeneratedLength,
) !void {
    try writeIndent(allocator, output, indent_level);
    switch (value) {
        .auto => try appendFmt(allocator, output, ".{s} = .auto,\n", .{field_name}),
        .full => try appendFmt(allocator, output, ".{s} = .full,\n", .{field_name}),
        .px => |px| try appendFmt(allocator, output, ".{s} = .{{ .px = {d} }},\n", .{ field_name, px }),
        .percent => |percent| try appendFmt(allocator, output, ".{s} = .{{ .percent = {d} }},\n", .{ field_name, percent }),
    }
}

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

fn appendOptionalQuoted(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    value: ?[]const u8,
) !void {
    if (value) |actual| {
        try appendQuoted(allocator, output, actual);
        return;
    }
    try output.appendSlice(allocator, "null");
}

fn appendFmt(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    comptime format: []const u8,
    args: anytype,
) !void {
    const formatted = try std.fmt.allocPrint(allocator, format, args);
    defer allocator.free(formatted);
    try output.appendSlice(allocator, formatted);
}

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


test "emit generated zig source with resolved styles" {
    const allocator = std.testing.allocator;
    const zml = @import("../parser/zml.zig");
    const zss = @import("../parser/zss.zig");
    const diagnostics = @import("../diagnostics.zig");

    var zml_diagnostic: ?diagnostics.Diagnostic = null;
    var zss_diagnostic: ?diagnostics.Diagnostic = null;
    var document = try zml.parse(
        allocator,
        "<view class=\"hero bg-zinc-900 text-white\"><text>Hello</text></view>",
        &zml_diagnostic,
    );
    defer document.deinit(allocator);
    var stylesheet = try zss.parse(
        allocator,
        ".hero { padding: 16; font-size: 24; }",
        &zss_diagnostic,
    );
    defer stylesheet.deinit(allocator);

    const zig_source = try emitDocument(allocator, document, &stylesheet);
    defer allocator.free(zig_source);

    try std.testing.expect(zml_diagnostic == null);
    try std.testing.expect(zss_diagnostic == null);
    try std.testing.expect(std.mem.indexOf(u8, zig_source, ".background_color = 0x18181bff") != null);
    try std.testing.expect(std.mem.indexOf(u8, zig_source, ".padding_left = 16") != null);
    try std.testing.expect(std.mem.indexOf(u8, zig_source, ".font_size = 24") != null);
}
