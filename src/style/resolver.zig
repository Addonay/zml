const std = @import("std");
const ast = @import("../ast.zig");
const generated = @import("../generated.zig");
const utilities = @import("utilities.zig");

pub fn resolveElementStyle(element: ast.Element, stylesheet: ?*const ast.StyleSheet) generated.GeneratedStyle {
    var style = generated.GeneratedStyle{};

    if (stylesheet) |sheet| {
        for (sheet.rules) |rule| {
            if (selectorMatches(element, rule.selector)) {
                applyRule(&style, rule);
            }
        }
    }

    if (attributeValue(element, "class")) |class_value| {
        var tokenizer = std.mem.tokenizeScalar(u8, class_value, ' ');
        while (tokenizer.next()) |token| {
            if (utilities.resolveClassToken(token)) |utility_style| {
                style.merge(utility_style);
            }
        }
    }

    return style;
}

fn selectorMatches(element: ast.Element, selector: ast.Selector) bool {
    return switch (selector) {
        .tag => |tag| std.mem.eql(u8, element.name, tag),
        .class_name => |class_name| hasClass(element, class_name),
        .id => |id_name| if (attributeValue(element, "id")) |value| std.mem.eql(u8, value, id_name) else false,
    };
}

fn hasClass(element: ast.Element, target: []const u8) bool {
    const class_value = attributeValue(element, "class") orelse return false;
    var tokenizer = std.mem.tokenizeScalar(u8, class_value, ' ');
    while (tokenizer.next()) |token| {
        if (std.mem.eql(u8, token, target)) return true;
    }
    return false;
}

fn attributeValue(element: ast.Element, name: []const u8) ?[]const u8 {
    for (element.attributes) |attribute| {
        if (std.mem.eql(u8, attribute.name, name)) return attribute.value;
    }
    return null;
}

fn applyRule(style: *generated.GeneratedStyle, rule: ast.Rule) void {
    for (rule.declarations) |declaration| {
        applyDeclaration(style, declaration);
    }
}

fn applyDeclaration(style: *generated.GeneratedStyle, declaration: ast.Declaration) void {
    if (std.mem.eql(u8, declaration.name, "background") or std.mem.eql(u8, declaration.name, "background-color")) {
        if (resolveColorValue(declaration.value)) |color| style.background_color = color;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "color")) {
        if (resolveColorValue(declaration.value)) |color| style.text_color = color;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "font-size")) {
        if (resolveNumberValue(declaration.value)) |value| style.font_size = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "font-weight")) {
        if (resolveFontWeight(declaration.value)) |value| style.font_weight = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "padding")) {
        if (resolveNumberValue(declaration.value)) |value| setPaddingAll(style, value);
        return;
    }
    if (std.mem.eql(u8, declaration.name, "padding-x")) {
        if (resolveNumberValue(declaration.value)) |value| {
            style.padding_left = value;
            style.padding_right = value;
        }
        return;
    }
    if (std.mem.eql(u8, declaration.name, "padding-y")) {
        if (resolveNumberValue(declaration.value)) |value| {
            style.padding_top = value;
            style.padding_bottom = value;
        }
        return;
    }
    if (std.mem.eql(u8, declaration.name, "padding-top")) {
        if (resolveNumberValue(declaration.value)) |value| style.padding_top = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "padding-right")) {
        if (resolveNumberValue(declaration.value)) |value| style.padding_right = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "padding-bottom")) {
        if (resolveNumberValue(declaration.value)) |value| style.padding_bottom = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "padding-left")) {
        if (resolveNumberValue(declaration.value)) |value| style.padding_left = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "gap")) {
        if (resolveNumberValue(declaration.value)) |value| style.gap = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "flex") or std.mem.eql(u8, declaration.name, "flex-grow")) {
        if (resolveNumberValue(declaration.value)) |value| {
            style.display = .flex;
            style.flex_grow = value;
        }
        return;
    }
    if (std.mem.eql(u8, declaration.name, "flex-direction")) {
        if (resolveFlexDirection(declaration.value)) |value| {
            style.display = .flex;
            style.flex_direction = value;
        }
        return;
    }
    if (std.mem.eql(u8, declaration.name, "display")) {
        if (resolveDisplay(declaration.value)) |value| style.display = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "border-radius")) {
        if (resolveNumberValue(declaration.value)) |value| style.border_radius = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "border-width")) {
        if (resolveNumberValue(declaration.value)) |value| style.border_width = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "border-color")) {
        if (resolveColorValue(declaration.value)) |value| style.border_color = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "width")) {
        if (resolveLengthValue(declaration.value)) |value| style.width = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "height")) {
        if (resolveLengthValue(declaration.value)) |value| style.height = value;
        return;
    }
}

fn resolveColorValue(value: ast.StyleValue) ?u32 {
    return switch (value) {
        .color => |color| utilities.resolveColorToken(color),
        .identifier => |identifier| utilities.resolveColorToken(identifier),
        .string => |string| utilities.resolveColorToken(string),
        .number => null,
    };
}

fn resolveNumberValue(value: ast.StyleValue) ?f32 {
    return switch (value) {
        .number => |number| @floatCast(number),
        else => null,
    };
}

fn resolveLengthValue(value: ast.StyleValue) ?generated.GeneratedLength {
    return switch (value) {
        .number => |number| .{ .px = @floatCast(number) },
        .identifier => |identifier| utilities.resolveLengthToken(identifier),
        .string => |string| utilities.resolveLengthToken(string),
        .color => null,
    };
}

fn resolveDisplay(value: ast.StyleValue) ?generated.GeneratedDisplay {
    return switch (value) {
        .identifier => |identifier| {
            if (std.mem.eql(u8, identifier, "block")) return .block;
            if (std.mem.eql(u8, identifier, "flex")) return .flex;
            if (std.mem.eql(u8, identifier, "text")) return .text;
            return null;
        },
        else => null,
    };
}

fn resolveFlexDirection(value: ast.StyleValue) ?generated.GeneratedFlexDirection {
    return switch (value) {
        .identifier => |identifier| {
            if (std.mem.eql(u8, identifier, "row")) return .row;
            if (std.mem.eql(u8, identifier, "column")) return .column;
            return null;
        },
        else => null,
    };
}

fn resolveFontWeight(value: ast.StyleValue) ?generated.GeneratedFontWeight {
    return switch (value) {
        .identifier => |identifier| {
            if (std.mem.eql(u8, identifier, "normal")) return .normal;
            if (std.mem.eql(u8, identifier, "medium")) return .medium;
            if (std.mem.eql(u8, identifier, "semibold")) return .semibold;
            if (std.mem.eql(u8, identifier, "bold")) return .bold;
            return null;
        },
        .number => |number| {
            if (number >= 700) return .bold;
            if (number >= 600) return .semibold;
            if (number >= 500) return .medium;
            return .normal;
        },
        else => null,
    };
}

fn setPaddingAll(style: *generated.GeneratedStyle, value: f32) void {
    style.padding_top = value;
    style.padding_right = value;
    style.padding_bottom = value;
    style.padding_left = value;
}


test "stylesheet selectors and utility classes resolve into one style" {
    var attributes = [_]ast.Attribute{
        .{ .name = "class", .value = "hero bg-zinc-900 text-white" },
        .{ .name = "id", .value = "root" },
    };
    var tag_declarations = [_]ast.Declaration{
        .{ .name = "padding", .value = .{ .number = 16 } },
    };
    var class_declarations = [_]ast.Declaration{
        .{ .name = "font-size", .value = .{ .number = 24 } },
    };
    var id_declarations = [_]ast.Declaration{
        .{ .name = "border-radius", .value = .{ .number = 12 } },
    };
    var rules = [_]ast.Rule{
        .{ .selector = .{ .tag = "view" }, .declarations = tag_declarations[0..] },
        .{ .selector = .{ .class_name = "hero" }, .declarations = class_declarations[0..] },
        .{ .selector = .{ .id = "root" }, .declarations = id_declarations[0..] },
    };
    const element = ast.Element{
        .name = "view",
        .attributes = attributes[0..],
        .children = &.{},
        .self_closing = false,
    };
    const stylesheet = ast.StyleSheet{
        .rules = rules[0..],
    };

    const style = resolveElementStyle(element, &stylesheet);
    try std.testing.expectEqual(@as(f32, 16), style.padding_left.?);
    try std.testing.expectEqual(@as(f32, 24), style.font_size.?);
    try std.testing.expectEqual(@as(f32, 12), style.border_radius.?);
    try std.testing.expectEqual(@as(u32, 0x18181bff), style.background_color.?);
    try std.testing.expectEqual(@as(u32, 0xffffffff), style.text_color.?);
}
