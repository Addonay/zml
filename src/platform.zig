const std = @import("std");
const layout = @import("layout.zig");
const render = @import("render.zig");

pub fn formatHeadlessPreview(
    allocator: std.mem.Allocator,
    layout_document: layout.LayoutDocument,
    display_list: render.DisplayList,
) ![]u8 {
    var output: std.ArrayList(u8) = .empty;
    errdefer output.deinit(allocator);

    try appendFmt(
        allocator,
        &output,
        "preview backend: headless\nviewport: {d}x{d}\nlayout:\n",
        .{ layout_document.viewport.width, layout_document.viewport.height },
    );
    for (layout_document.nodes) |node| {
        try appendLayoutNode(allocator, &output, node, 0);
    }

    try output.appendSlice(allocator, "display-list:\n");
    for (display_list.commands) |command| {
        try appendCommand(allocator, &output, command);
    }

    return try output.toOwnedSlice(allocator);
}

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

fn appendIndent(allocator: std.mem.Allocator, output: *std.ArrayList(u8), depth: usize) !void {
    var index: usize = 0;
    while (index < depth) : (index += 1) {
        try output.appendSlice(allocator, "  ");
    }
}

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
