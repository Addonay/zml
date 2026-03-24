pub const GeneratedDisplay = enum {
    block,
    flex,
    text,
};

pub const GeneratedFlexDirection = enum {
    row,
    column,
};

pub const GeneratedFontWeight = enum {
    normal,
    medium,
    semibold,
    bold,
};

pub const GeneratedLength = union(enum) {
    auto,
    full,
    px: f32,
    percent: f32,
};

pub const GeneratedStyle = struct {
    display: ?GeneratedDisplay = null,
    flex_grow: ?f32 = null,
    flex_direction: ?GeneratedFlexDirection = null,
    gap: ?f32 = null,
    width: ?GeneratedLength = null,
    height: ?GeneratedLength = null,
    padding_top: ?f32 = null,
    padding_right: ?f32 = null,
    padding_bottom: ?f32 = null,
    padding_left: ?f32 = null,
    border_radius: ?f32 = null,
    border_width: ?f32 = null,
    background_color: ?u32 = null,
    text_color: ?u32 = null,
    font_size: ?f32 = null,
    font_weight: ?GeneratedFontWeight = null,
    border_color: ?u32 = null,

    pub fn merge(self: *GeneratedStyle, other: GeneratedStyle) void {
        if (other.display) |value| self.display = value;
        if (other.flex_grow) |value| self.flex_grow = value;
        if (other.flex_direction) |value| self.flex_direction = value;
        if (other.gap) |value| self.gap = value;
        if (other.width) |value| self.width = value;
        if (other.height) |value| self.height = value;
        if (other.padding_top) |value| self.padding_top = value;
        if (other.padding_right) |value| self.padding_right = value;
        if (other.padding_bottom) |value| self.padding_bottom = value;
        if (other.padding_left) |value| self.padding_left = value;
        if (other.border_radius) |value| self.border_radius = value;
        if (other.border_width) |value| self.border_width = value;
        if (other.background_color) |value| self.background_color = value;
        if (other.text_color) |value| self.text_color = value;
        if (other.font_size) |value| self.font_size = value;
        if (other.font_weight) |value| self.font_weight = value;
        if (other.border_color) |value| self.border_color = value;
    }
};

pub const GeneratedAttribute = struct {
    name: []const u8,
    value: []const u8,
};

pub const GeneratedElement = struct {
    name: []const u8,
    attributes: []const GeneratedAttribute,
    style: GeneratedStyle = .{},
    children: []const GeneratedNode,
    self_closing: bool,
};

pub const GeneratedNode = union(enum) {
    element: GeneratedElement,
    text: []const u8,
};

pub const GeneratedDocument = struct {
    nodes: []const GeneratedNode,
};
