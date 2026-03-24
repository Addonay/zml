const std = @import("std");
const ast = @import("ast.zig");
const generated = @import("generated.zig");
const resolver = @import("style/resolver.zig");

pub const RuntimeAttribute = struct {
    name: []u8,
    value: []u8,

    pub fn deinit(self: *RuntimeAttribute, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.value);
        self.* = undefined;
    }
};

pub const RuntimeElement = struct {
    name: []u8,
    attributes: []RuntimeAttribute,
    style: generated.GeneratedStyle,
    children: []RuntimeNode,
    self_closing: bool,

    pub fn deinit(self: *RuntimeElement, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        for (self.attributes) |*attribute| {
            attribute.deinit(allocator);
        }
        if (self.attributes.len > 0) allocator.free(self.attributes);
        for (self.children) |*child| {
            child.deinit(allocator);
        }
        if (self.children.len > 0) allocator.free(self.children);
        self.* = undefined;
    }
};

pub const RuntimeText = struct {
    content: []u8,

    pub fn deinit(self: *RuntimeText, allocator: std.mem.Allocator) void {
        allocator.free(self.content);
        self.* = undefined;
    }
};

pub const RuntimeNode = union(enum) {
    element: RuntimeElement,
    text: RuntimeText,

    pub fn deinit(self: *RuntimeNode, allocator: std.mem.Allocator) void {
        switch (self.*) {
            .element => |*element| element.deinit(allocator),
            .text => |*text| text.deinit(allocator),
        }
    }
};

pub const RuntimeDocument = struct {
    nodes: []RuntimeNode,

    pub fn deinit(self: *RuntimeDocument, allocator: std.mem.Allocator) void {
        for (self.nodes) |*node| {
            node.deinit(allocator);
        }
        if (self.nodes.len > 0) allocator.free(self.nodes);
        self.* = .{ .nodes = &.{} };
    }
};

pub fn buildDocument(
    allocator: std.mem.Allocator,
    document: ast.Document,
    stylesheet: ?*const ast.StyleSheet,
) !RuntimeDocument {
    const nodes = try allocator.alloc(RuntimeNode, document.nodes.len);
    var built_count: usize = 0;
    errdefer {
        for (nodes[0..built_count]) |*node| {
            node.deinit(allocator);
        }
        allocator.free(nodes);
    }

    for (document.nodes, 0..) |node, index| {
        nodes[index] = try buildNode(allocator, node, stylesheet);
        built_count = index + 1;
    }

    return .{ .nodes = nodes };
}

fn buildNode(
    allocator: std.mem.Allocator,
    node: ast.Node,
    stylesheet: ?*const ast.StyleSheet,
) std.mem.Allocator.Error!RuntimeNode {
    return switch (node) {
        .text => |text| .{ .text = .{ .content = try allocator.dupe(u8, text.content) } },
        .element => |element| .{ .element = try buildElement(allocator, element, stylesheet) },
    };
}

fn buildElement(
    allocator: std.mem.Allocator,
    element: ast.Element,
    stylesheet: ?*const ast.StyleSheet,
) std.mem.Allocator.Error!RuntimeElement {
    const attributes = try allocator.alloc(RuntimeAttribute, element.attributes.len);
    var built_attribute_count: usize = 0;
    errdefer {
        for (attributes[0..built_attribute_count]) |*attribute| {
            attribute.deinit(allocator);
        }
        allocator.free(attributes);
    }
    for (element.attributes, 0..) |attribute, index| {
        attributes[index] = .{
            .name = try allocator.dupe(u8, attribute.name),
            .value = try allocator.dupe(u8, attribute.value),
        };
        built_attribute_count = index + 1;
    }

    const children = try allocator.alloc(RuntimeNode, element.children.len);
    var built_child_count: usize = 0;
    errdefer {
        for (children[0..built_child_count]) |*child| {
            child.deinit(allocator);
        }
        allocator.free(children);
    }
    for (element.children, 0..) |child, index| {
        children[index] = try buildNode(allocator, child, stylesheet);
        built_child_count = index + 1;
    }

    return .{
        .name = try allocator.dupe(u8, element.name),
        .attributes = attributes,
        .style = resolver.resolveElementStyle(element, stylesheet),
        .children = children,
        .self_closing = element.self_closing,
    };
}

test "runtime document builds owned tree with resolved style" {
    const allocator = std.testing.allocator;
    const diagnostics = @import("diagnostics.zig");
    const zml = @import("parser/zml.zig");

    var diagnostic: ?diagnostics.Diagnostic = null;
    var document = try zml.parse(
        allocator,
        "<div class=\"flex gap-4 bg-zinc-900\"><span>Hello</span></div>",
        &diagnostic,
    );
    defer document.deinit(allocator);

    var runtime_document = try buildDocument(allocator, document, null);
    defer runtime_document.deinit(allocator);

    try std.testing.expect(diagnostic == null);
    try std.testing.expectEqual(@as(usize, 1), runtime_document.nodes.len);
    const root = runtime_document.nodes[0].element;
    try std.testing.expectEqualStrings("div", root.name);
    try std.testing.expectEqual(generated.GeneratedDisplay.flex, root.style.display.?);
    try std.testing.expectEqual(@as(f32, 16), root.style.gap.?);
}
