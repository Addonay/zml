//! Style Resolution Engine
//!
//! This module implements the core style resolution system that merges ZSS stylesheet
//! rules with Tailwind-inspired utility classes to produce the final computed style
//! for each element. It's responsible for selector matching, style inheritance, and
//! property value resolution.
//!
//! ## Resolution Process
//! 1. **Selector Matching**: Apply ZSS rules that match the element (tag, class, ID)
//! 2. **Utility Class Resolution**: Parse and apply Tailwind-style utility classes
//! 3. **Style Merging**: Combine all resolved properties into final computed style
//! 4. **Value Resolution**: Convert AST values to runtime style values
//!
//! ## Supported Selectors
//! - **Tag selectors**: `div`, `span`, `view` (matches element name)
//! - **Class selectors**: `.hero`, `.button` (matches class attribute)
//! - **ID selectors**: `#main`, `#header` (matches id attribute)
//! 
//! Note: Selector specificity follows order of appearance (no CSS cascade complexity)
//!
//! ## Supported Properties
//! - **Layout**: `display`, `flex`, `flex-direction`, `flex-grow`, `gap`
//! - **Sizing**: `width`, `height` (with auto/full/percent/px support)
//! - **Spacing**: `padding`, `padding-*`, `gap` (all four sides)
//! - **Typography**: `font-size`, `font-weight`, `color`
//! - **Visual**: `background`, `background-color`, `border-*`
//! - **Borders**: `border-radius`, `border-width`, `border-color`
//!
//! ## Value Types
//! - **Colors**: Hex values, Tailwind color names, string identifiers
//! - **Numbers**: Pixel values, font sizes, spacing
//! - **Lengths**: Auto, full, percentage, pixel values
//! - **Identifiers**: Display types, flex directions, font weights
//!
//! ## Implementation Strategy
//! - Single-pass resolution with early returns for performance
//! - Direct property mapping (no complex cascade calculations)
//! - Utility class integration via the utilities module
//! - Type-safe value conversion with null handling
//!
//! ## Performance Considerations
//! - No heap allocations during resolution
//! - String equality checks for fast matching
//! - Early returns for unsupported properties
//! - Minimal function call overhead
//!
//! ## TODOs and Future Enhancements
//! - Add selector specificity calculations (CSS cascade)
//! - Consider adding style inheritance from parent elements
//! - Add support for CSS custom properties (variables)
//! - Consider adding CSS calc() expressions and units
//! - Add support for more CSS properties and shorthand notations
//! - Consider adding style validation and conflict detection

const std = @import("std");
const ast = @import("../ast.zig");
const generated = @import("../generated.zig");
const utilities = @import("utilities.zig");

/// Resolve the complete computed style for an element
/// 
/// This is the main entry point for style resolution. It combines:
/// 1. ZSS stylesheet rules that match the element's selectors
/// 2. Tailwind-style utility classes from the class attribute
/// 
/// The resolution follows a simple order-of-appearance model where later
/// styles override earlier ones (no CSS cascade specificity).
/// 
/// # Parameters
/// - element: The AST element to resolve styles for
/// - stylesheet: Optional parsed ZSS stylesheet (null if no external styles)
/// 
/// # Returns
/// Complete GeneratedStyle with all resolved properties
/// 
/// # Examples
/// ```zml
/// <view class="hero bg-zinc-900 text-white" id="root">
/// ```
/// With stylesheet:
/// ```zss
/// view { padding: 16; }
/// .hero { font-size: 24; }
/// #root { border-radius: 12; }
/// ```
/// Results in merged style with all properties combined
pub fn resolveElementStyle(element: ast.Element, stylesheet: ?*const ast.StyleSheet) generated.GeneratedStyle {
    var style = generated.GeneratedStyle{};

    // Apply ZSS stylesheet rules first
    if (stylesheet) |sheet| {
        for (sheet.rules) |rule| {
            if (selectorMatches(element, rule.selector)) {
                applyRule(&style, rule);
            }
        }
    }

    // Apply utility classes from class attribute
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

/// Check if a selector matches an element
/// 
/// Supports three selector types:
/// - Tag: Matches element.name exactly
/// - Class: Matches any class in the class attribute
/// - ID: Matches the id attribute exactly
/// 
/// # Parameters
/// - element: The element to test against
/// - selector: The selector to match
/// 
/// # Returns
/// true if selector matches, false otherwise
fn selectorMatches(element: ast.Element, selector: ast.Selector) bool {
    return switch (selector) {
        .tag => |tag| std.mem.eql(u8, element.name, tag),
        .class_name => |class_name| hasClass(element, class_name),
        .id => |id_name| if (attributeValue(element, "id")) |value| std.mem.eql(u8, value, id_name) else false,
    };
}

/// Check if an element has a specific class in its class attribute
/// 
/// Tokenizes the class attribute by spaces and checks for exact matches.
/// 
/// # Parameters
/// - element: The element to check
/// - target: The class name to look for
/// 
/// # Returns
/// true if element has the class, false otherwise
fn hasClass(element: ast.Element, target: []const u8) bool {
    const class_value = attributeValue(element, "class") orelse return false;
    var tokenizer = std.mem.tokenizeScalar(u8, class_value, ' ');
    while (tokenizer.next()) |token| {
        if (std.mem.eql(u8, token, target)) return true;
    }
    return false;
}

/// Get the value of an attribute by name
/// 
/// Linear search through element attributes for the specified name.
/// 
/// # Parameters
/// - element: The element to search
/// - name: The attribute name to find
/// 
/// # Returns
/// Attribute value if found, null otherwise
fn attributeValue(element: ast.Element, name: []const u8) ?[]const u8 {
    for (element.attributes) |attribute| {
        if (std.mem.eql(u8, attribute.name, name)) return attribute.value;
    }
    return null;
}

/// Apply all declarations from a CSS rule to a style
/// 
/// Iterates through the rule's declarations and applies each one.
/// 
/// # Parameters
/// - style: The target style to modify
/// - rule: The CSS rule with declarations to apply
fn applyRule(style: *generated.GeneratedStyle, rule: ast.Rule) void {
    for (rule.declarations) |declaration| {
        applyDeclaration(style, declaration);
    }
}

/// Apply a single CSS declaration to a style
/// 
/// Maps CSS property names to GeneratedStyle fields and resolves
/// the appropriate value types. Unsupported properties are ignored.
/// 
/// # Parameters
/// - style: The target style to modify
/// - declaration: The CSS declaration to apply
/// 
/// # Supported Properties
/// See module documentation for the complete list of supported properties.
fn applyDeclaration(style: *generated.GeneratedStyle, declaration: ast.Declaration) void {
    // Background and text colors
    if (std.mem.eql(u8, declaration.name, "background") or std.mem.eql(u8, declaration.name, "background-color")) {
        if (resolveColorValue(declaration.value)) |color| style.background_color = color;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "color")) {
        if (resolveColorValue(declaration.value)) |color| style.text_color = color;
        return;
    }

    // Typography
    if (std.mem.eql(u8, declaration.name, "font-size")) {
        if (resolveNumberValue(declaration.value)) |value| style.font_size = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "font-weight")) {
        if (resolveFontWeight(declaration.value)) |value| style.font_weight = value;
        return;
    }

    // Spacing (all sides)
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

    // Spacing (individual sides)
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

    // Layout and flexbox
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
    if (std.mem.eql(u8, declaration.name, "display")) {
        if (resolveDisplay(declaration.value)) |value| style.display = value;
        return;
    }

    // Borders
    if (std.mem.eql(u8, declaration.name, "border-radius")) {
        if (resolveNumberValue(declaration.value)) |value| style.border_radius = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "border-width")) {
        if (resolveNumberValue(declaration.value)) |value| style.border_width = value;
        return;
    }
    if (std.mem.eql(u8, declaration.name, "border-color")) {
        if (resolveColorValue(declaration.value)) |color| style.border_color = color;
        return;
    }

    // Sizing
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
