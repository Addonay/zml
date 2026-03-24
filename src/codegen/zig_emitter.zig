const std = @import("std");
const ast = @import("../ast.zig");

pub fn emitDocument(allocator: std.mem.Allocator, document: ast.Document) ![]u8 {
    var output: std.ArrayList(u8) = .empty;
    errdefer output.deinit(allocator);

    try output.appendSlice(allocator, "const zzag = @import(\"zzag\");\n\n");
    try output.appendSlice(allocator, "pub const document: zzag.GeneratedDocument = .{\n");
    try output.appendSlice(allocator, "    .nodes = &.{\n");
    for (document.nodes) |node| {
        try appendNode(allocator, &output, node, 2);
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
) !void {
    try writeIndent(allocator, output, indent_level);
    switch (node) {
        .text => |text| {
            try output.appendSlice(allocator, ".{ .text = ");
            try appendQuoted(allocator, output, text.content);
            try output.appendSlice(allocator, " },\n");
        },
        .element => |element| {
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
            try writeIndent(allocator, output, indent_level + 1);
            try output.appendSlice(allocator, ".children = &.{\n");
            for (element.children) |child| {
                try appendNode(allocator, output, child, indent_level + 2);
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
