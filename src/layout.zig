//! Layout Engine
//!
//! This module implements a lightweight layout engine that computes frames (positions
//! and sizes) for runtime documents. It supports basic CSS-like layout modes including
//! block, flex, and text layout with style inheritance and padding/gap calculations.
//!
//! ## Layout Model
//! The layout engine follows a simplified CSS box model:
//! - **Content Area**: Where child elements are laid out
//! - **Padding**: Space around content (respects padding-* properties)
//! - **Frame**: Final position and size including padding
//! - **Gap**: Space between flex children (flex-gap property)
//!
//! ## Supported Layout Modes
//! - **Block**: Vertical stacking of children (default for most elements)
//! - **Flex**: Flexible layout with row/column directions
//! - **Text**: Horizontal inline layout (for span elements)
//! 
//! Layout mode is determined by:
//! 1. Explicit `display` property in style
//! 2. Element name defaults (span→text, button→block, others→block)
//!
//! ## Layout Process
//! 1. **Style Inheritance**: Merge parent styles with element styles
//! 2. **Size Resolution**: Compute width/height from style or content
//! 3. **Child Layout**: Recursively layout children based on display mode
//! 4. **Frame Calculation**: Compute final frame including padding
//! 5. **Positioning**: Set absolute positions within parent
//!
//! ## Size Resolution
//! - **Width**: `auto`/`full` → available width, `px` → fixed, `percent` → percentage
//! - **Height**: `auto` → content height, `px` → fixed, defaults to 16px for empty elements
//! - **Content**: Calculated from children or estimated for text
//!
//! ## Text Layout
//! Text nodes use simple estimation:
//! - Width: character count × font-size × 0.6 (clamped to available)
//! - Height: font-size × 1.4 (line height)
//! - No text wrapping or advanced typography
//!
//! ## Limitations
//! - No text wrapping or overflow handling
//! - No absolute/relative positioning
//! - No complex flex properties (grow, shrink, basis)
//! - No margin collapsing or box-sizing modes
//! - No viewport units (vh, vw) or calc() expressions
//!
//! ## TODOs and Future Enhancements
//! - Add text wrapping and overflow handling
//! - Consider adding more flex properties (align, justify, wrap)
//! - Add support for margins and box-sizing
//! - Consider adding absolute/relative positioning
//! - Add support for viewport units and calc() expressions
//! - Consider adding layout caching and incremental updates

const std = @import("std");
const generated = @import("generated.zig");
const runtime = @import("runtime.zig");

/// 2D size structure
/// 
/// Represents width and height dimensions.
pub const Size = struct {
    width: f32,
    height: f32,
};

/// 2D rectangle frame
/// 
/// Represents position (x, y) and size (width, height) for layout elements.
/// All coordinates are absolute within the parent container.
pub const Rect = struct {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
};

/// Layout element with computed frame
/// 
/// Represents an element after layout calculation with its final frame,
/// resolved style, and laid-out children.
pub const LayoutElement = struct {
    name: []const u8,
    frame: Rect,
    style: generated.GeneratedStyle,
    children: []LayoutNode,
};

/// Layout text node with computed frame
/// 
/// Represents a text node after layout calculation with its final frame
/// and inherited style. Text nodes don't have children.
pub const LayoutText = struct {
    content: []const u8,
    frame: Rect,
    style: generated.GeneratedStyle,
};

/// Layout node union (element or text)
/// 
/// Represents either an element or text node in the layout tree.
/// This mirrors the runtime node structure but with computed frames.
pub const LayoutNode = union(enum) {
    element: LayoutElement,
    text: LayoutText,

    /// Recursively free allocated memory for the node
    pub fn deinit(self: *LayoutNode, allocator: std.mem.Allocator) void {
        switch (self.*) {
            .element => |*element| {
                for (element.children) |*child| {
                    child.deinit(allocator);
                }
                if (element.children.len > 0) allocator.free(element.children);
            },
            .text => {},
        }
    }

    /// Get the frame for this node
    pub fn frame(self: LayoutNode) Rect {
        return switch (self) {
            .element => |element| element.frame,
            .text => |text| text.frame,
        };
    }
};

/// Layout document with viewport and computed nodes
/// 
/// Represents the complete layout result with viewport dimensions
/// and all nodes with their computed frames.
pub const LayoutDocument = struct {
    viewport: Size,
    nodes: []LayoutNode,

    /// Recursively free allocated memory for the document
    pub fn deinit(self: *LayoutDocument, allocator: std.mem.Allocator) void {
        for (self.nodes) |*node| {
            node.deinit(allocator);
        }
        if (self.nodes.len > 0) allocator.free(self.nodes);
        self.* = .{ .viewport = .{ .width = 0, .height = 0 }, .nodes = &.{} };
    }
};

/// Layout context for allocation and state
/// 
/// Contains the allocator and any layout state needed during
/// the layout calculation process.
const LayoutContext = struct {
    allocator: std.mem.Allocator,
};

/// Compute layout for a complete runtime document
/// 
/// This is the main entry point for layout calculation. It takes a runtime
/// document and viewport size, then computes frames for all elements.
/// 
/// # Parameters
/// - allocator: Memory allocator for layout structures
/// - document: Runtime document to layout
/// - viewport: Available space for layout
/// 
/// # Returns
/// Complete layout document with computed frames
/// 
/// # Process
/// 1. Create layout context
/// 2. Layout top-level nodes vertically
/// 3. Recursively layout children
/// 4. Return computed layout
pub fn computeDocumentLayout(
    allocator: std.mem.Allocator,
    document: runtime.RuntimeDocument,
    viewport: Size,
) !LayoutDocument {
    var context = LayoutContext{ .allocator = allocator };
    const nodes = try allocator.alloc(LayoutNode, document.nodes.len);
    var built_count: usize = 0;
    errdefer {
        for (nodes[0..built_count]) |*node| {
            node.deinit(allocator);
        }
        allocator.free(nodes);
    }

    // Layout top-level nodes vertically (stacked)
    var cursor_y: f32 = 0;
    for (document.nodes, 0..) |node, index| {
        nodes[index] = try layoutNode(&context, node, .{}, viewport.width, 0, cursor_y);
        built_count = index + 1;
        cursor_y += nodes[index].frame().height;
    }

    return .{ .viewport = viewport, .nodes = nodes };
}

fn layoutNode(
    context: *LayoutContext,
    node: runtime.RuntimeNode,
    inherited_style: generated.GeneratedStyle,
    available_width: f32,
    offset_x: f32,
    offset_y: f32,
) std.mem.Allocator.Error!LayoutNode {
    return switch (node) {
        .text => |text| .{ .text = layoutText(text, inherited_style, available_width, offset_y, offset_x) },
        .element => |element| .{ .element = try layoutElement(context, element, inherited_style, available_width, offset_y, offset_x) },
    };
}

fn layoutElement(
    context: *LayoutContext,
    element: runtime.RuntimeElement,
    inherited_style: generated.GeneratedStyle,
    available_width: f32,
    offset_y: f32,
    offset_x: f32,
) std.mem.Allocator.Error!LayoutElement {
    var cascaded_style = inherited_style;
    cascaded_style.merge(element.style);

    const padding_left = cascaded_style.padding_left orelse 0;
    const padding_right = cascaded_style.padding_right orelse 0;
    const padding_top = cascaded_style.padding_top orelse 0;
    const padding_bottom = cascaded_style.padding_bottom orelse 0;
    const gap = cascaded_style.gap orelse 0;

    const width = resolveWidth(cascaded_style, available_width);
    const content_width = @max(@as(f32, 0), width - padding_left - padding_right);
    const display = effectiveDisplay(element.name, cascaded_style);

    const children = try context.allocator.alloc(LayoutNode, element.children.len);
    var built_child_count: usize = 0;
    errdefer {
        for (children[0..built_child_count]) |*child| {
            child.deinit(context.allocator);
        }
        context.allocator.free(children);
    }

    var content_height: f32 = 0;
    var content_max_width: f32 = 0;
    switch (display) {
        .text => {
            var cursor_x: f32 = padding_left;
            var max_height: f32 = 0;
            for (element.children, 0..) |child, index| {
                children[index] = try layoutNode(
                    context,
                    child,
                    cascaded_style,
                    content_width,
                    offset_x + cursor_x,
                    offset_y + padding_top,
                );
                built_child_count = index + 1;
                const child_frame = children[index].frame();
                cursor_x += child_frame.width;
                max_height = @max(max_height, child_frame.height);
            }
            content_height = max_height;
            content_max_width = cursor_x - padding_left;
        },
        .flex => {
            const direction = cascaded_style.flex_direction orelse .column;
            if (direction == .row) {
                var cursor_x: f32 = padding_left;
                var max_height: f32 = 0;
                for (element.children, 0..) |child, index| {
                    children[index] = try layoutNode(
                        context,
                        child,
                        cascaded_style,
                        content_width,
                        offset_x + cursor_x,
                        offset_y + padding_top,
                    );
                    built_child_count = index + 1;
                    const child_frame = children[index].frame();
                    cursor_x += child_frame.width;
                    if (index + 1 < element.children.len) cursor_x += gap;
                    max_height = @max(max_height, child_frame.height);
                }
                content_height = max_height;
                content_max_width = @max(content_max_width, cursor_x - padding_left);
            } else {
                var cursor_y: f32 = padding_top;
                for (element.children, 0..) |child, index| {
                    children[index] = try layoutNode(
                        context,
                        child,
                        cascaded_style,
                        content_width,
                        offset_x + padding_left,
                        offset_y + cursor_y,
                    );
                    built_child_count = index + 1;
                    const child_frame = children[index].frame();
                    cursor_y += child_frame.height;
                    if (index + 1 < element.children.len) cursor_y += gap;
                    content_max_width = @max(content_max_width, child_frame.width);
                }
                content_height = if (element.children.len == 0) 0 else cursor_y - padding_top;
            }
        },
        .block => {
            var cursor_y: f32 = padding_top;
            for (element.children, 0..) |child, index| {
                children[index] = try layoutNode(
                    context,
                    child,
                    cascaded_style,
                    content_width,
                    offset_x + padding_left,
                    offset_y + cursor_y,
                );
                built_child_count = index + 1;
                const child_frame = children[index].frame();
                cursor_y += child_frame.height;
                if (index + 1 < element.children.len) cursor_y += gap;
                content_max_width = @max(content_max_width, child_frame.width);
            }
            content_height = if (element.children.len == 0) 0 else cursor_y - padding_top;
        },
    }

    const resolved_height = resolveHeight(cascaded_style, padding_top + content_height + padding_bottom, element.children.len == 0);

    return .{
        .name = element.name,
        .frame = .{
            .x = offset_x,
            .y = offset_y,
            .width = if (display == .text and content_max_width > 0 and element.style.width == null) padding_left + content_max_width + padding_right else width,
            .height = resolved_height,
        },
        .style = cascaded_style,
        .children = children,
    };
}

fn layoutText(
    text: runtime.RuntimeText,
    inherited_style: generated.GeneratedStyle,
    available_width: f32,
    offset_y: f32,
    offset_x: f32,
) LayoutText {
    const font_size = inherited_style.font_size orelse 16;
    const line_height = font_size * 1.4;
    const estimated_width = @min(available_width, @as(f32, @floatFromInt(text.content.len)) * font_size * 0.6);
    return .{
        .content = text.content,
        .frame = .{
            .x = offset_x,
            .y = offset_y,
            .width = estimated_width,
            .height = line_height,
        },
        .style = inherited_style,
    };
}

fn resolveWidth(style: generated.GeneratedStyle, available_width: f32) f32 {
    if (style.width) |value| {
        return switch (value) {
            .auto => available_width,
            .full => available_width,
            .px => |px| px,
            .percent => |percent| available_width * (percent / 100),
        };
    }
    return available_width;
}

fn resolveHeight(style: generated.GeneratedStyle, natural_height: f32, empty: bool) f32 {
    if (style.height) |value| {
        return switch (value) {
            .auto => natural_height,
            .full => natural_height,
            .px => |px| px,
            .percent => natural_height,
        };
    }
    if (empty and natural_height == 0) return 16;
    return natural_height;
}

fn effectiveDisplay(name: []const u8, style: generated.GeneratedStyle) generated.GeneratedDisplay {
    if (style.display) |display| return display;
    if (std.mem.eql(u8, name, "span")) return .text;
    if (std.mem.eql(u8, name, "button")) return .block;
    return .block;
}

test "layout computes frames for flex column document" {
    const allocator = std.testing.allocator;
    const children = try allocator.alloc(runtime.RuntimeNode, 2);
    children[0] = .{ .text = .{ .content = try allocator.dupe(u8, "Hello") } };
    children[1] = .{ .text = .{ .content = try allocator.dupe(u8, "World") } };

    const nodes = try allocator.alloc(runtime.RuntimeNode, 1);
    nodes[0] = .{ .element = .{
        .name = try allocator.dupe(u8, "div"),
        .attributes = &.{},
        .style = .{ .display = .flex, .flex_direction = .column, .padding_top = 10, .padding_right = 10, .padding_bottom = 10, .padding_left = 10, .gap = 8 },
        .children = children,
        .self_closing = false,
    } };

    var owned = runtime.RuntimeDocument{ .nodes = nodes };
    defer owned.deinit(allocator);

    var layout_document = try computeDocumentLayout(allocator, owned, .{ .width = 320, .height = 240 });
    defer layout_document.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 1), layout_document.nodes.len);
    try std.testing.expect(layout_document.nodes[0].frame().height > 20);
}
