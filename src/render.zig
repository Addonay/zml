//! Rendering Engine and Display List Generation
//!
//! This module implements a lightweight rendering engine that converts layout documents
//! into display lists with drawing commands. It provides a platform-agnostic
//! rendering abstraction that can be implemented by different backends.
//!
//! ## Rendering Pipeline
//! 1. **Layout Document**: Input with computed frames and styles
//! 2. **Display List**: Sequential list of drawing commands
//! 3. **Backend Implementation**: Platform-specific rendering execution
//! 
//! The rendering engine walks the layout tree and generates appropriate drawing
//! commands based on element styles and computed frames.
//!
//! ## Display List Architecture
//! - **Command List**: Sequential array of drawing operations
//! - **Command Types**: fill_rect, stroke_rect, text
//! - **Viewport**: Output dimensions and coordinate space
//! - **Platform Agnostic**: Commands are backend-independent
//!
//! ## Drawing Commands
//! 
//! ### fill_rect
//! Draws a filled rectangle with optional border radius:
//! - Rectangle: position and size from layout frame
//! - Color: RGBA color value (0xAARRGGBB format)
//! - Border Radius: Corner rounding in pixels
//! 
//! ### stroke_rect  
//! Draws a rectangle outline with optional border radius:
//! - Rectangle: position and size from layout frame
//! - Color: RGBA color value for the stroke
//! - Line Width: Thickness of the outline in pixels
//! - Border Radius: Corner rounding in pixels
//! 
//! ### text
//! Renders text with styling:
//! - Position: Top-left position from layout frame
//! - Max Width: Width constraint from layout frame
//! - Text Content: String to render
//! - Color: RGBA color value for text
//! - Font Size: Font size in pixels
//! - Font Weight: Normal, medium, semibold, or bold
//!
//! ## Color Format
//! Colors use 32-bit RGBA format (0xAARRGGBB):
//! - Alpha in high 8 bits (0x00-0xFF)
//! - Red, Green, Blue in lower 24 bits
//! - Example: 0xFF0000FF = opaque red
//! - Default text color: 0x000000FF (opaque black)
//!
//! ## Coordinate System
//! - Origin (0,0) is top-left corner
//! - X increases to the right
//! - Y increases downward
//! - All coordinates are in pixels
//! - Viewport defines the drawable area
//!
//! ## Rendering Order
//! Commands are generated in depth-first order:
//! 1. Parent element backgrounds (fill_rect)
//! 2. Parent element borders (stroke_rect)
//! 3. Child elements (recursive)
//! 4. Text content (text)
//! 
//! This ensures proper layering with parents behind children.
//!
//! ## Limitations
//! - No gradient or pattern fills
//! - No image or icon rendering
//! - No text wrapping or advanced typography
//! - No clipping or masking operations
//! - No transform matrices or rotation
//!
//! ## TODOs and Future Enhancements
//! - Add gradient and pattern fill support
//! - Consider adding image and icon rendering
//! - Add text wrapping and advanced typography
//! - Consider adding clipping and masking operations
//! - Add transform support (rotation, scaling, translation)
//! - Consider adding z-index and layering control
//! - Add support for custom shaders and effects

const std = @import("std");
const generated = @import("generated.zig");
const layout = @import("layout.zig");

/// Fill rectangle drawing command
/// 
/// Draws a solid filled rectangle with optional corner rounding.
/// Used for element backgrounds and solid color fills.
pub const FillRectCommand = struct {
    rect: layout.Rect,
    color: u32,
    border_radius: f32,
};

/// Stroke rectangle drawing command
/// 
/// Draws a rectangle outline with specified line width and optional corner rounding.
/// Used for element borders and outlines.
pub const StrokeRectCommand = struct {
    rect: layout.Rect,
    color: u32,
    line_width: f32,
    border_radius: f32,
};

/// Text rendering command
/// 
/// Renders text with position, styling, and width constraints.
/// Used for all text content display.
pub const TextCommand = struct {
    position_x: f32,
    position_y: f32,
    max_width: f32,
    text: []const u8,
    color: u32,
    font_size: f32,
    font_weight: generated.GeneratedFontWeight,
};

/// Union of all supported drawing commands
/// 
/// Represents any drawing operation that can be performed by the rendering
/// backend. Each command type contains the specific parameters needed.
pub const DisplayCommand = union(enum) {
    fill_rect: FillRectCommand,
    stroke_rect: StrokeRectCommand,
    text: TextCommand,
};

/// Complete display list for rendering
/// 
/// Contains the viewport dimensions and sequential drawing commands.
/// This is the main output of the rendering engine that backends consume.
pub const DisplayList = struct {
    viewport: layout.Size,
    commands: []DisplayCommand,

    /// Free allocated memory for the display list
    pub fn deinit(self: *DisplayList, allocator: std.mem.Allocator) void {
        if (self.commands.len > 0) allocator.free(self.commands);
        self.* = .{ .viewport = .{ .width = 0, .height = 0 }, .commands = &.{} };
    }
};

/// Build a display list from a layout document
/// 
/// This is the main entry point for the rendering engine. It walks the
/// layout tree and generates appropriate drawing commands based on element
/// styles and computed frames.
/// 
/// # Parameters
/// - allocator: Memory allocator for command array
/// - document: Layout document with computed frames and styles
/// 
/// # Returns
/// Complete display list with all drawing commands
/// 
/// # Process
/// 1. Create command list array
/// 2. Walk layout tree depth-first
/// 3. Generate commands for backgrounds, borders, and text
/// 4. Return ordered command list
pub fn buildDisplayList(
    allocator: std.mem.Allocator,
    document: layout.LayoutDocument,
) !DisplayList {
    var commands: std.ArrayList(DisplayCommand) = .empty;
    defer commands.deinit(allocator);

    // Generate commands for all top-level nodes
    for (document.nodes) |node| {
        try appendNode(&commands, allocator, node);
    }

    return .{
        .viewport = document.viewport,
        .commands = try commands.toOwnedSlice(allocator),
    };
}

/// Append rendering commands for a layout node
/// 
/// Recursively processes layout nodes and generates appropriate drawing
/// commands based on the node type and styles.
/// 
/// # Parameters
/// - commands: Command list to append to
/// - allocator: Memory allocator for command storage
/// - node: Layout node to process
fn appendNode(
    commands: *std.ArrayList(DisplayCommand),
    allocator: std.mem.Allocator,
    node: layout.LayoutNode,
) !void {
    switch (node) {
        .element => |element| {
            // Generate background fill command
            if (element.style.background_color) |color| {
                try commands.append(allocator, .{ .fill_rect = .{
                    .rect = element.frame,
                    .color = color,
                    .border_radius = element.style.border_radius orelse 0,
                } });
            }
            
            // Generate border stroke command
            if (element.style.border_color) |color| {
                try commands.append(allocator, .{ .stroke_rect = .{
                    .rect = element.frame,
                    .color = color,
                    .line_width = element.style.border_width orelse 1,
                    .border_radius = element.style.border_radius orelse 0,
                } });
            }
            
            // Recursively process children
            for (element.children) |child| {
                try appendNode(commands, allocator, child);
            }
        },
        .text => |text| {
            // Generate text rendering command
            try commands.append(allocator, .{ .text = .{
                .position_x = text.frame.x,
                .position_y = text.frame.y,
                .max_width = text.frame.width,
                .text = text.content,
                .color = text.style.text_color orelse 0x000000ff,
                .font_size = text.style.font_size orelse 16,
                .font_weight = text.style.font_weight orelse .normal,
            } });
        },
    }
}

test "display list captures fills strokes and text" {
    const allocator = std.testing.allocator;
    const document = layout.LayoutDocument{
        .viewport = .{ .width = 320, .height = 240 },
        .nodes = &.{
            .{ .element = .{
                .name = "div",
                .frame = .{ .x = 0, .y = 0, .width = 100, .height = 40 },
                .style = .{ .background_color = 0x18181bff, .border_color = 0xffffffff, .border_width = 1 },
                .children = &.{
                    .{ .text = .{
                        .content = "Hello",
                        .frame = .{ .x = 8, .y = 8, .width = 40, .height = 18 },
                        .style = .{ .text_color = 0xffffffff, .font_size = 16, .font_weight = .bold },
                    } },
                },
            } },
        },
    };

    var list = try buildDisplayList(allocator, document);
    defer list.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 3), list.commands.len);
}
