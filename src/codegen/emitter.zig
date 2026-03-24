const std = @import("std");
const ast = @import("../ast.zig");
const generated = @import("../generated.zig");
const resolver = @import("../style/resolver.zig");

pub fn emitDocument(
    allocator: std.mem.Allocator,
    document: ast.Document,
    stylesheet: ?*const ast.StyleSheet,
) ![]u8 {
    var output: std.ArrayList(u8) = .empty;
    errdefer output.deinit(allocator);

    try output.appendSlice(allocator, "const zzag = @import(\"zzag\");\n\n");
    try output.appendSlice(allocator, "pub const component_script_zig_source: ?[]const u8 = ");
    try appendOptionalQuoted(allocator, &output, if (document.script) |script| script.content else null);
    try output.appendSlice(allocator, ";\n");
    try output.appendSlice(allocator, "pub const component_style_zss_source: ?[]const u8 = ");
    try appendOptionalQuoted(allocator, &output, if (document.style) |style| style.content else null);
    try output.appendSlice(allocator, ";\n\n");
    try output.appendSlice(allocator, "pub const document: zzag.GeneratedDocument = .{\n");
    try output.appendSlice(allocator, "    .nodes = &.{\n");
    for (document.nodes) |node| {
        try appendNode(allocator, &output, node, 2, stylesheet);
    }
    try output.appendSlice(allocator, "    },\n");
    try output.appendSlice(allocator, "};\n");
    return try output.toOwnedSlice(allocator);
}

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
            const style = resolver.resolveElementStyle(element, stylesheet);
            try output.appendSlice(allocator, ".{ .element = .{\n");
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, ".name = ");
            try appendQuoted(allocator, output, element.name);
            try output.appendSlice(allocator, ",\n");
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
            try appendStyle(allocator, output, style, indent_level + 1);
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, ".children = &.{\n");
            for (element.children) |child| {
                try appendNode(allocator, output, child, indent_level + 2, stylesheet);
            }
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, "},\n");
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, if (element.self_closing) ".self_closing = true,\n" else ".self_closing = false,\n");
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
