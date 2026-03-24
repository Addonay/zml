//! Platform Abstraction and Preview Formatting
//!
//! This module provides platform abstraction for different rendering backends
//! and implements formatting for headless preview output. It serves as the
//! bridge between the layout/render system and platform-specific output formats.
//!
//! ## Architecture
//! - **Platform Abstraction**: Interface for different rendering backends
//! - **Headless Backend**: Text-based preview output for debugging and CI
//! - **Future Platforms**: Native windowing, web, mobile backends
//! - **Formatting**: Structured output for layout and display lists
//!
//! ## Headless Preview Format
//! The headless backend produces a structured text format showing:
//! ```
//! preview backend: headless
//! viewport: 320x240
//! layout:
//!   element view frame=(0,0,320,240)
//!     text "Hello" frame=(10,10,40,18)
//! display-list:
//!   fill_rect color=0xffffffff rect=(0,0,320,240) radius=0
//!   text color=0x000000ff size=16 pos=(10,10) max_width=40 "Hello"
//! ```
//!
//! ## Supported Commands
//! - **fill_rect**: Solid rectangle fills with color and border radius
//! - **stroke_rect**: Rectangle outlines with line width and border radius
//! - **text**: Text rendering with position, color, size, and constraints
//!
//! ## Color Format
//! Colors are formatted as 32-bit hex values in RGBA format:
//! - `0xffffffff` = white (opaque)
//! - `0x000000ff` = black (opaque)
//! - `0xff0000ff` = red (opaque)
//!
//! ## Frame Format
//! Frames are formatted as (x,y,width,height) tuples with pixel values:
//! - All coordinates are absolute within the viewport
//! - Origin (0,0) is top-left corner
//! - Width and height are positive values
//!
//! ## Future Platform Support
//! This module is designed to support multiple rendering backends:
//! - **Native**: Window-based rendering with GPU acceleration
//! - **Web**: HTML/CSS output for web deployment
//! - **Mobile**: Platform-specific mobile rendering
//! - **Headless**: Current text-based debugging output
//!
//! ## TODOs and Future Enhancements
//! - Add native windowing platform backend
//! - Consider adding web HTML/CSS output backend
//! - Add support for image and font resource embedding
//! - Consider adding animation and transition output
//! - Add support for different output formats (JSON, XML, etc.)
//! - Consider adding platform-specific optimizations

const std = @import("std");
const layout = @import("layout.zig");
const render = @import("render.zig");

/// Format a headless preview from layout and display list
/// 
/// This is the main entry point for generating headless preview output.
/// It combines the computed layout with the render display list to produce
/// a structured text representation of the final rendered output.
/// 
/// # Parameters
/// - allocator: Memory allocator for output string
/// - layout_document: Computed layout with frames and styles
/// - display_list: Render commands for drawing operations
/// 
/// # Returns
/// Formatted preview string with layout and display list information
/// 
/// # Output Format
/// See module documentation for the complete output format specification
pub fn formatHeadlessPreview(
    allocator: std.mem.Allocator,
    layout_document: layout.LayoutDocument,
    display_list: render.DisplayList,
) ![]u8 {
    var output: std.ArrayList(u8) = .empty;
    errdefer output.deinit(allocator);

    // Header with backend info and viewport
    try appendFmt(
        allocator,
        &output,
        "preview backend: headless\nviewport: {d}x{d}\nlayout:\n",
        .{ layout_document.viewport.width, layout_document.viewport.height },
    );
    
    // Layout tree with frames and nesting
    for (layout_document.nodes) |node| {
        try appendLayoutNode(allocator, &output, node, 0);
    }

    // Display list with render commands
    try output.appendSlice(allocator, "display-list:\n");
    for (display_list.commands) |command| {
        try appendCommand(allocator, &output, command);
    }

    return try output.toOwnedSlice(allocator);
}

/// Append a layout node with proper indentation
/// 
/// Recursively formats layout nodes showing their type, name/content,
/// and computed frames. Handles both elements and text nodes.
/// 
/// # Parameters
/// - allocator: Memory allocator for string operations
/// - output: Output buffer to append to
/// - node: Layout node to format
/// - depth: Indentation level for nesting
fn appendLayoutNode(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    node: layout.LayoutNode,
    depth: usize,
) !void {
    try appendIndent(allocator, output, depth);
    switch (node) {
        .element => |element| {
            try appendFmt(
                allocator,
                output,
                "element {s} frame=({d},{d},{d},{d})\n",
                .{ element.name, element.frame.x, element.frame.y, element.frame.width, element.frame.height },
            );
            // Recursively format children with increased indentation
            for (element.children) |child| {
                try appendLayoutNode(allocator, output, child, depth + 1);
            }
        },
        .text => |text| {
            try appendFmt(
                allocator,
                output,
                "text \"{s}\" frame=({d},{d},{d},{d})\n",
                .{ text.content, text.frame.x, text.frame.y, text.frame.width, text.frame.height },
            );
        },
    }
}

/// Append a display command with proper formatting
/// 
/// Formats render commands showing their type and parameters.
/// Each command type has its own specific format.
/// 
/// # Parameters
/// - allocator: Memory allocator for string operations
/// - output: Output buffer to append to
/// - command: Display command to format
fn appendCommand(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    command: render.DisplayCommand,
) !void {
    switch (command) {
        .fill_rect => |fill| {
            try appendFmt(
                allocator,
                output,
                "  fill_rect color=0x{x} rect=({d},{d},{d},{d}) radius={d}\n",
                .{ fill.color, fill.rect.x, fill.rect.y, fill.rect.width, fill.rect.height, fill.border_radius },
            );
        },
        .stroke_rect => |stroke| {
            try appendFmt(
                allocator,
                output,
                "  stroke_rect color=0x{x} rect=({d},{d},{d},{d}) width={d} radius={d}\n",
                .{ stroke.color, stroke.rect.x, stroke.rect.y, stroke.rect.width, stroke.rect.height, stroke.line_width, stroke.border_radius },
            );
        },
        .text => |text| {
            try appendFmt(
                allocator,
                output,
                "  text color=0x{x} size={d} pos=({d},{d}) max_width={d} \"{s}\"\n",
                .{ text.color, text.font_size, text.position_x, text.position_y, text.max_width, text.text },
            );
        },
    }
}

/// Append indentation for nested output
/// 
/// Adds spaces based on depth level to create proper indentation
/// for the hierarchical layout tree display.
/// 
/// # Parameters
/// - allocator: Memory allocator for string operations
/// - output: Output buffer to append to
/// - depth: Number of indentation levels
fn appendIndent(allocator: std.mem.Allocator, output: *std.ArrayList(u8), depth: usize) !void {
    var index: usize = 0;
    while (index < depth) : (index += 1) {
        try output.appendSlice(allocator, "  ");
    }
}

/// Helper function for formatted string appending
/// 
/// Formats a string using std.fmt.allocPrint and appends it to the output.
/// This is a convenience function to reduce code duplication.
/// 
/// # Parameters
/// - allocator: Memory allocator for formatted string
/// - output: Output buffer to append to
/// - fmt: Format string (comptime for compile-time checking)
/// - args: Arguments for formatting
fn appendFmt(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    comptime fmt: []const u8,
    args: anytype,
) !void {
    const formatted = try std.fmt.allocPrint(allocator, fmt, args);
    defer allocator.free(formatted);
    try output.appendSlice(allocator, formatted);
}

test "headless preview formatter includes layout and display list" {
    const allocator = std.testing.allocator;
    const layout_document = layout.LayoutDocument{
        .viewport = .{ .width = 320, .height = 240 },
        .nodes = &.{
            .{ .text = .{
                .content = "hello",
                .frame = .{ .x = 0, .y = 0, .width = 40, .height = 18 },
                .style = .{ .text_color = 0xffffffff, .font_size = 16, .font_weight = .normal },
            } },
        },
    };
    const display_list = render.DisplayList{
        .viewport = .{ .width = 320, .height = 240 },
        .commands = &.{
            .{ .text = .{ .position_x = 0, .position_y = 0, .max_width = 40, .text = "hello", .color = 0xffffffff, .font_size = 16, .font_weight = .normal } },
        },
    };

    const output = try formatHeadlessPreview(allocator, layout_document, display_list);
    defer allocator.free(output);

    try std.testing.expect(std.mem.indexOf(u8, output, "preview backend: headless") != null);
    try std.testing.expect(std.mem.indexOf(u8, output, "display-list") != null);
}
