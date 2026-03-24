const std = @import("std");

pub const Attribute = struct {
    name: []const u8,
    value: []const u8,
};

pub const Element = struct {
    name: []const u8,
    attributes: []Attribute,
    children: []Node,
    self_closing: bool,
};

pub const Text = struct {
    content: []const u8,
};

pub const ScriptBlock = struct {
    lang: []const u8,
    content: []const u8,
};

pub const StyleBlock = struct {
    lang: []const u8,
    content: []const u8,
};

pub const Import = struct {
    src: []const u8,
    alias: []const u8,
};

pub const Node = union(enum) {
    element: Element,
    text: Text,

    pub fn deinit(self: *Node, allocator: std.mem.Allocator) void {
        switch (self.*) {
            .element => |*element| {
                for (element.children) |*child| {
                    child.deinit(allocator);
                }
                if (element.children.len > 0) allocator.free(element.children);
                if (element.attributes.len > 0) allocator.free(element.attributes);
            },
            .text => {},
        }
    }
};

pub const Document = struct {
    nodes: []Node,
    script: ?ScriptBlock = null,
    style: ?StyleBlock = null,
    imports: []Import = &.{},

    pub fn deinit(self: *Document, allocator: std.mem.Allocator) void {
        for (self.nodes) |*node| {
            node.deinit(allocator);
        }
        if (self.nodes.len > 0) allocator.free(self.nodes);
        if (self.imports.len > 0) allocator.free(self.imports);
        self.* = .{ .nodes = &.{}, .script = null, .style = null, .imports = &.{} };
    }
};

pub const Selector = union(enum) {
    tag: []const u8,
    class_name: []const u8,
    id: []const u8,
};

pub const StyleValue = union(enum) {
    identifier: []const u8,
    string: []const u8,
    number: f64,
    color: []const u8,
};

pub const Declaration = struct {
    name: []const u8,
    value: StyleValue,
};

pub const Rule = struct {
    selector: Selector,
    declarations: []Declaration,
};

pub const StyleSheet = struct {
    rules: []Rule,

    pub fn deinit(self: *StyleSheet, allocator: std.mem.Allocator) void {
        for (self.rules) |rule| {
            if (rule.declarations.len > 0) allocator.free(rule.declarations);
        }
        if (self.rules.len > 0) allocator.free(self.rules);
        self.* = .{ .rules = &.{} };
    }
};


test "document deinit handles nested tree" {
    const allocator = std.testing.allocator;
    const children = try allocator.alloc(Node, 1);
    children[0] = .{ .text = .{ .content = "child" } };
    const attributes = try allocator.alloc(Attribute, 1);
    attributes[0] = .{ .name = "class", .value = "hero" };
    const nodes = try allocator.alloc(Node, 1);
    nodes[0] = .{ .element = .{
        .name = "view",
        .attributes = attributes,
        .children = children,
        .self_closing = false,
    } };

    var document = Document{ .nodes = nodes };
    document.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 0), document.nodes.len);
    try std.testing.expectEqual(@as(usize, 0), document.imports.len);
}
