const std = @import("std");
const generated = @import("../generated.zig");

pub fn resolveClassToken(token: []const u8) ?generated.GeneratedStyle {
    var style = generated.GeneratedStyle{};

    if (std.mem.eql(u8, token, "block")) {
        style.display = .block;
        return style;
    }
    if (std.mem.eql(u8, token, "flex")) {
        style.display = .flex;
        return style;
    }
    if (std.mem.eql(u8, token, "flex-1")) {
        style.display = .flex;
        style.flex_grow = 1;
        return style;
    }
    if (std.mem.eql(u8, token, "flex-row")) {
        style.display = .flex;
        style.flex_direction = .row;
        return style;
    }
    if (std.mem.eql(u8, token, "flex-col")) {
        style.display = .flex;
        style.flex_direction = .column;
        return style;
    }
    if (std.mem.eql(u8, token, "w-full")) {
        style.width = .full;
        return style;
    }
    if (std.mem.eql(u8, token, "h-full")) {
        style.height = .full;
        return style;
    }
    if (std.mem.eql(u8, token, "border")) {
        style.border_width = 1;
        return style;
    }
    if (std.mem.eql(u8, token, "rounded")) {
        style.border_radius = 4;
        return style;
    }
    if (std.mem.eql(u8, token, "rounded-md")) {
        style.border_radius = 6;
        return style;
    }
    if (std.mem.eql(u8, token, "rounded-lg")) {
        style.border_radius = 8;
        return style;
    }
    if (std.mem.eql(u8, token, "rounded-xl")) {
        style.border_radius = 12;
        return style;
    }
    if (std.mem.eql(u8, token, "rounded-2xl")) {
        style.border_radius = 16;
        return style;
    }
    if (std.mem.eql(u8, token, "rounded-3xl")) {
        style.border_radius = 24;
        return style;
    }
    if (std.mem.eql(u8, token, "rounded-full")) {
        style.border_radius = 9999;
        return style;
    }
    if (std.mem.eql(u8, token, "font-thin")) {
        style.font_weight = .normal;
        return style;
    }
    if (std.mem.eql(u8, token, "font-extralight")) {
        style.font_weight = .normal;
        return style;
    }
    if (std.mem.eql(u8, token, "font-light")) {
        style.font_weight = .normal;
        return style;
    }
    if (std.mem.eql(u8, token, "font-normal")) {
        style.font_weight = .normal;
        return style;
    }
    if (std.mem.eql(u8, token, "font-medium")) {
        style.font_weight = .medium;
        return style;
    }
    if (std.mem.eql(u8, token, "font-semibold")) {
        style.font_weight = .semibold;
        return style;
    }
    if (std.mem.eql(u8, token, "font-bold")) {
        style.font_weight = .bold;
        return style;
    }
    if (std.mem.eql(u8, token, "font-extrabold")) {
        style.font_weight = .bold;
        return style;
    }
    if (std.mem.eql(u8, token, "font-black")) {
        style.font_weight = .bold;
        return style;
    }

    if (std.mem.startsWith(u8, token, "bg-")) {
        if (resolveColorToken(token[3..])) |color| {
            style.background_color = color;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "text-")) {
        const suffix = token[5..];
        if (resolveFontSizeToken(suffix)) |font_size| {
            style.font_size = font_size;
            return style;
        }
        if (resolveColorToken(suffix)) |color| {
            style.text_color = color;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "border-")) {
        if (resolveColorToken(token[7..])) |color| {
            style.border_color = color;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "gap-")) {
        if (resolveSpacingToken(token[4..])) |value| {
            style.gap = value;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "p-")) {
        if (resolveSpacingToken(token[2..])) |value| {
            setPaddingAll(&style, value);
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "px-")) {
        if (resolveSpacingToken(token[3..])) |value| {
            style.padding_left = value;
            style.padding_right = value;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "py-")) {
        if (resolveSpacingToken(token[3..])) |value| {
            style.padding_top = value;
            style.padding_bottom = value;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "pt-")) {
        if (resolveSpacingToken(token[3..])) |value| {
            style.padding_top = value;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "pr-")) {
        if (resolveSpacingToken(token[3..])) |value| {
            style.padding_right = value;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "pb-")) {
        if (resolveSpacingToken(token[3..])) |value| {
            style.padding_bottom = value;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "pl-")) {
        if (resolveSpacingToken(token[3..])) |value| {
            style.padding_left = value;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "w-")) {
        if (resolveLengthToken(token[2..])) |value| {
            style.width = value;
            return style;
        }
    }
    if (std.mem.startsWith(u8, token, "h-")) {
        if (resolveLengthToken(token[2..])) |value| {
            style.height = value;
            return style;
        }
    }

    return null;
}

pub fn resolveColorToken(token: []const u8) ?u32 {
    if (token.len > 0 and token[0] == '#') {
        return parseHexColor(token);
    }
    if (token.len > 1 and token[0] == '[' and token[token.len - 1] == ']') {
        return parseHexColor(token[1 .. token.len - 1]);
    }
    if (std.mem.eql(u8, token, "white")) return 0xffffffff;
    if (std.mem.eql(u8, token, "black")) return 0x000000ff;
    if (std.mem.eql(u8, token, "slate-50")) return 0xf8fafcff;
    if (std.mem.eql(u8, token, "slate-100")) return 0xf1f5f9ff;
    if (std.mem.eql(u8, token, "slate-300")) return 0xcbd5e1ff;
    if (std.mem.eql(u8, token, "slate-400")) return 0x94a3b8ff;
    if (std.mem.eql(u8, token, "slate-500")) return 0x64748bff;
    if (std.mem.eql(u8, token, "slate-700")) return 0x334155ff;
    if (std.mem.eql(u8, token, "slate-800")) return 0x1e293bff;
    if (std.mem.eql(u8, token, "slate-900")) return 0x0f172aff;
    if (std.mem.eql(u8, token, "slate-950")) return 0x020617ff;
    if (std.mem.eql(u8, token, "zinc-50")) return 0xfafafaff;
    if (std.mem.eql(u8, token, "zinc-100")) return 0xf4f4f5ff;
    if (std.mem.eql(u8, token, "zinc-300")) return 0xd4d4d8ff;
    if (std.mem.eql(u8, token, "zinc-400")) return 0xa1a1aaff;
    if (std.mem.eql(u8, token, "zinc-500")) return 0x71717aff;
    if (std.mem.eql(u8, token, "zinc-700")) return 0x3f3f46ff;
    if (std.mem.eql(u8, token, "zinc-800")) return 0x27272aff;
    if (std.mem.eql(u8, token, "zinc-900")) return 0x18181bff;
    if (std.mem.eql(u8, token, "zinc-950")) return 0x09090bff;
    if (std.mem.eql(u8, token, "indigo-400")) return 0x818cf8ff;
    if (std.mem.eql(u8, token, "indigo-500")) return 0x6366f1ff;
    if (std.mem.eql(u8, token, "indigo-600")) return 0x4f46e5ff;
    if (std.mem.eql(u8, token, "emerald-400")) return 0x34d399ff;
    if (std.mem.eql(u8, token, "emerald-500")) return 0x10b981ff;
    if (std.mem.eql(u8, token, "amber-400")) return 0xfbbf24ff;
    if (std.mem.eql(u8, token, "amber-500")) return 0xf59e0bff;
    if (std.mem.eql(u8, token, "red-400")) return 0xf87171ff;
    if (std.mem.eql(u8, token, "red-500")) return 0xef4444ff;
    if (std.mem.eql(u8, token, "sky-400")) return 0x38bdf8ff;
    if (std.mem.eql(u8, token, "blue-500")) return 0x3b82f6ff;
    if (std.mem.eql(u8, token, "violet-500")) return 0x8b5cf6ff;
    if (std.mem.eql(u8, token, "purple-500")) return 0xa855f7ff;
    if (std.mem.eql(u8, token, "pink-500")) return 0xec4899ff;
    if (std.mem.eql(u8, token, "rose-500")) return 0xf43f5eff;
    return null;
}

pub fn resolveFontSizeToken(token: []const u8) ?f32 {
    if (token.len > 1 and token[0] == '[' and token[token.len - 1] == ']') {
        return parseBracketedNumericValue(token);
    }
    if (std.mem.eql(u8, token, "xs")) return 12;
    if (std.mem.eql(u8, token, "sm")) return 14;
    if (std.mem.eql(u8, token, "base")) return 16;
    if (std.mem.eql(u8, token, "lg")) return 18;
    if (std.mem.eql(u8, token, "xl")) return 20;
    if (std.mem.eql(u8, token, "2xl")) return 24;
    if (std.mem.eql(u8, token, "3xl")) return 30;
    if (std.mem.eql(u8, token, "4xl")) return 36;
    if (std.mem.eql(u8, token, "5xl")) return 48;
    if (std.mem.eql(u8, token, "6xl")) return 60;
    if (std.mem.eql(u8, token, "7xl")) return 72;
    if (std.mem.eql(u8, token, "8xl")) return 96;
    if (std.mem.eql(u8, token, "9xl")) return 128;
    return null;
}

pub fn resolveSpacingToken(token: []const u8) ?f32 {
    if (token.len > 1 and token[0] == '[' and token[token.len - 1] == ']') {
        return parseBracketedNumericValue(token);
    }
    if (std.mem.eql(u8, token, "0")) return 0;
    if (std.mem.eql(u8, token, "0.5")) return 2;
    if (std.mem.eql(u8, token, "1")) return 4;
    if (std.mem.eql(u8, token, "1.5")) return 6;
    if (std.mem.eql(u8, token, "2")) return 8;
    if (std.mem.eql(u8, token, "2.5")) return 10;
    if (std.mem.eql(u8, token, "3")) return 12;
    if (std.mem.eql(u8, token, "3.5")) return 14;
    if (std.mem.eql(u8, token, "4")) return 16;
    if (std.mem.eql(u8, token, "5")) return 20;
    if (std.mem.eql(u8, token, "6")) return 24;
    if (std.mem.eql(u8, token, "7")) return 28;
    if (std.mem.eql(u8, token, "8")) return 32;
    if (std.mem.eql(u8, token, "9")) return 36;
    if (std.mem.eql(u8, token, "10")) return 40;
    if (std.mem.eql(u8, token, "11")) return 44;
    if (std.mem.eql(u8, token, "12")) return 48;
    if (std.mem.eql(u8, token, "14")) return 56;
    if (std.mem.eql(u8, token, "16")) return 64;
    if (std.mem.eql(u8, token, "20")) return 80;
    if (std.mem.eql(u8, token, "24")) return 96;
    return null;
}

pub fn resolveLengthToken(token: []const u8) ?generated.GeneratedLength {
    if (std.mem.eql(u8, token, "auto")) return .auto;
    if (std.mem.eql(u8, token, "full")) return .full;
    if (std.mem.eql(u8, token, "screen")) return .full;
    if (resolveFractionPercent(token)) |value| return .{ .percent = value };
    if (resolveSpacingToken(token)) |value| return .{ .px = value };
    if (token.len > 1 and token[0] == '[' and token[token.len - 1] == ']') {
        if (parseBracketedNumericValue(token)) |value| return .{ .px = value };
    }
    return null;
}

fn parseBracketedNumericValue(token: []const u8) ?f32 {
    const raw = token[1 .. token.len - 1];
    const px_trimmed = if (std.mem.endsWith(u8, raw, "px")) raw[0 .. raw.len - 2] else raw;
    return std.fmt.parseFloat(f32, px_trimmed) catch null;
}

fn parseHexColor(token: []const u8) ?u32 {
    const digits = if (token.len > 0 and token[0] == '#') token[1..] else token;
    if (digits.len != 6 and digits.len != 8) return null;
    const parsed = std.fmt.parseUnsigned(u32, digits, 16) catch return null;
    return if (digits.len == 6) (parsed << 8) | 0xff else parsed;
}

fn resolveFractionPercent(token: []const u8) ?f32 {
    if (std.mem.eql(u8, token, "1/2")) return 50;
    if (std.mem.eql(u8, token, "1/3")) return 33.333333;
    if (std.mem.eql(u8, token, "2/3")) return 66.666667;
    if (std.mem.eql(u8, token, "1/4")) return 25;
    if (std.mem.eql(u8, token, "2/4")) return 50;
    if (std.mem.eql(u8, token, "3/4")) return 75;
    if (std.mem.eql(u8, token, "1/5")) return 20;
    if (std.mem.eql(u8, token, "2/5")) return 40;
    if (std.mem.eql(u8, token, "3/5")) return 60;
    if (std.mem.eql(u8, token, "4/5")) return 80;
    if (std.mem.eql(u8, token, "1/6")) return 16.666667;
    if (std.mem.eql(u8, token, "2/6")) return 33.333333;
    if (std.mem.eql(u8, token, "3/6")) return 50;
    if (std.mem.eql(u8, token, "4/6")) return 66.666667;
    if (std.mem.eql(u8, token, "5/6")) return 83.333333;
    return null;
}

fn setPaddingAll(style: *generated.GeneratedStyle, value: f32) void {
    style.padding_top = value;
    style.padding_right = value;
    style.padding_bottom = value;
    style.padding_left = value;
}


test "utility classes resolve to style" {
    const bg = resolveClassToken("bg-zinc-900").?;
    try std.testing.expectEqual(@as(u32, 0x18181bff), bg.background_color.?);

    const padding = resolveClassToken("px-4").?;
    try std.testing.expectEqual(@as(f32, 16), padding.padding_left.?);
    try std.testing.expectEqual(@as(f32, 16), padding.padding_right.?);

    const width = resolveClassToken("w-[320]").?;
    try std.testing.expectEqual(@as(f32, 320), width.width.?.px);

    const fraction = resolveClassToken("w-1/2").?;
    try std.testing.expectEqual(@as(f32, 50), fraction.width.?.percent);

    const font_size = resolveClassToken("text-5xl").?;
    try std.testing.expectEqual(@as(f32, 48), font_size.font_size.?);
}
