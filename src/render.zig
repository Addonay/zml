const std = @import("std");
const generated = @import("generated.zig");
const layout = @import("layout.zig");

pub const FillRectCommand = struct {
    rect: layout.Rect,
    color: u32,
    border_radius: f32,
};

pub const StrokeRectCommand = struct {
    rect: layout.Rect,
    color: u32,
    line_width: f32,
    border_radius: f32,
};

pub const TextCommand = struct {
    position_x: f32,
    position_y: f32,
    max_width: f32,
    text: []const u8,
    color: u32,
    font_size: f32,
    font_weight: generated.GeneratedFontWeight,
};

pub const DisplayCommand = union(enum) {
    fill_rect: FillRectCommand,
    stroke_rect: StrokeRectCommand,
    text: TextCommand,
};

pub const DisplayList = struct {
    viewport: layout.Size,
    commands: []DisplayCommand,

    pub fn deinit(self: *DisplayList, allocator: std.mem.Allocator) void {
        if (self.commands.len > 0) allocator.free(self.commands);
        self.* = .{ .viewport = .{ .width = 0, .height = 0 }, .commands = &.{} };
    }
};

pub fn buildDisplayList(
    allocator: std.mem.Allocator,
    document: layout.LayoutDocument,
) !DisplayList {
    var commands: std.ArrayList(DisplayCommand) = .empty;
    defer commands.deinit(allocator);

    for (document.nodes) |node| {
        try appendNode(&commands, allocator, node);
    }

    return .{
        .viewport = document.viewport,
        .commands = try commands.toOwnedSlice(allocator),
    };
}

fn appendNode(
    commands: *std.ArrayList(DisplayCommand),
    allocator: std.mem.Allocator,
    node: layout.LayoutNode,
) !void {
    switch (node) {
        .element => |element| {
            if (element.style.background_color) |color| {
                try commands.append(allocator, .{ .fill_rect = .{
                    .rect = element.frame,
                    .color = color,
                    .border_radius = element.style.border_radius orelse 0,
                } });
            }
            if (element.style.border_color) |color| {
                try commands.append(allocator, .{ .stroke_rect = .{
                    .rect = element.frame,
                    .color = color,
                    .line_width = element.style.border_width orelse 1,
                    .border_radius = element.style.border_radius orelse 0,
                } });
            }
            for (element.children) |child| {
                try appendNode(commands, allocator, child);
            }
        },
        .text => |text| {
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
