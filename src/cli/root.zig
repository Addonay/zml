const std = @import("std");
const Io = std.Io;
const compiler = @import("../compiler.zig");
const diagnostics = @import("../diagnostics.zig");
const zml = @import("../parser/zml.zig");
const zss = @import("../parser/zss.zig");
const fs = @import("fs.zig");

const ExampleSpec = struct {
    name: []const u8,
    zml_path: []const u8,
    zss_path: ?[]const u8,
};

const example_specs = [_]ExampleSpec{
    .{ .name = "hello-world", .zml_path = "examples/hello-world/app.zml", .zss_path = null },
    .{ .name = "todo-app", .zml_path = "examples/todo-app/app.zml", .zss_path = "examples/todo-app/app.zss" },
    .{ .name = "advanced-todo-app", .zml_path = "examples/advanced-todo-app/app.zml", .zss_path = "examples/advanced-todo-app/app.zss" },
};

pub fn run(
    allocator: std.mem.Allocator,
    args: []const []const u8,
    io: Io,
    writer: *Io.Writer,
) !void {
    if (args.len < 2) {
        try printUsage(writer);
        return;
    }

    const command = args[1];
    if (std.mem.eql(u8, command, "parse")) {
        try handleParse(allocator, io, writer, args[2..]);
        return;
    }
    if (std.mem.eql(u8, command, "parse-zml")) {
        try parseZmlFile(allocator, io, writer, if (args.len >= 3) args[2] else return error.InvalidArguments);
        return;
    }
    if (std.mem.eql(u8, command, "parse-zss")) {
        try parseZssFile(allocator, io, writer, if (args.len >= 3) args[2] else return error.InvalidArguments);
        return;
    }
    if (std.mem.eql(u8, command, "emit-zig")) {
        try handleEmit(allocator, io, writer, args[2..]);
        return;
    }
    if (std.mem.eql(u8, command, "build")) {
        try handleBuild(allocator, io, writer, args[2..]);
        return;
    }
    if (std.mem.eql(u8, command, "dev")) {
        try handleDev(allocator, io, writer, args[2..]);
        return;
    }
    if (std.mem.eql(u8, command, "preview")) {
        try handlePreview(allocator, io, writer, args[2..]);
        return;
    }
    if (std.mem.eql(u8, command, "examples")) {
        try handleExamples(allocator, io, writer, args[2..]);
        return;
    }

    try writer.print("unknown command: {s}\n\n", .{command});
    try printUsage(writer);
}

fn handleParse(
    allocator: std.mem.Allocator,
    io: Io,
    writer: *Io.Writer,
    args: []const []const u8,
) !void {
    if (args.len < 2) {
        try printUsage(writer);
        return error.InvalidArguments;
    }

    if (std.mem.eql(u8, args[0], "zml")) {
        try parseZmlFile(allocator, io, writer, args[1]);
        return;
    }
    if (std.mem.eql(u8, args[0], "zss")) {
        try parseZssFile(allocator, io, writer, args[1]);
        return;
    }

    try writer.print("unknown parse target: {s}\n", .{args[0]});
    return error.InvalidArguments;
}

fn handleEmit(
    allocator: std.mem.Allocator,
    io: Io,
    writer: *Io.Writer,
    args: []const []const u8,
) !void {
    if (args.len < 1) {
        try printUsage(writer);
        return error.InvalidArguments;
    }

    const input_path = args[0];
    var explicit_zss_path: ?[]const u8 = null;
    var detected_zss_path: ?[]u8 = null;
    defer if (detected_zss_path) |path| allocator.free(path);

    var index: usize = 1;
    while (index < args.len) : (index += 1) {
        const arg = args[index];
        if (std.mem.eql(u8, arg, "--zss")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            explicit_zss_path = args[index];
            continue;
        }
        return error.InvalidArguments;
    }

    if (explicit_zss_path == null) {
        detected_zss_path = try fs.detectStylesheetPath(allocator, io, input_path);
    }
    const final_zss_path = explicit_zss_path orelse detected_zss_path;

    var zml_diagnostic: ?diagnostics.Diagnostic = null;
    var zss_diagnostic: ?diagnostics.Diagnostic = null;
    const emitted = compiler.emitFromPath(
        allocator,
        io,
        input_path,
        final_zss_path,
        &zml_diagnostic,
        &zss_diagnostic,
    ) catch |err| {
        try writeCompileError(allocator, writer, input_path, final_zss_path, zml_diagnostic, zss_diagnostic, err);
        return;
    };
    defer allocator.free(emitted);

    try writer.writeAll(emitted);
}

fn handleBuild(
    allocator: std.mem.Allocator,
    io: Io,
    writer: *Io.Writer,
    args: []const []const u8,
) !void {
    if (args.len < 1) {
        try printUsage(writer);
        return error.InvalidArguments;
    }

    if (std.mem.eql(u8, args[0], "example")) {
        if (args.len < 2) return error.InvalidArguments;
        const spec = findExample(args[1]) orelse return error.InvalidArguments;
        const output_path = try fs.defaultOutputPath(allocator, spec.zml_path);
        defer allocator.free(output_path);
        try buildToFile(allocator, io, writer, spec.zml_path, spec.zss_path, output_path);
        return;
    }

    const input_path = args[0];
    var output_path: ?[]const u8 = null;
    var explicit_zss_path: ?[]const u8 = null;
    var detected_zss_path: ?[]u8 = null;
    defer if (detected_zss_path) |path| allocator.free(path);

    var index: usize = 1;
    while (index < args.len) : (index += 1) {
        const arg = args[index];
        if (std.mem.eql(u8, arg, "--out")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            output_path = args[index];
            continue;
        }
        if (std.mem.eql(u8, arg, "--zss")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            explicit_zss_path = args[index];
            continue;
        }
        return error.InvalidArguments;
    }

    if (explicit_zss_path == null) {
        detected_zss_path = try fs.detectStylesheetPath(allocator, io, input_path);
    }

    const owned_output_path = if (output_path) |path|
        try allocator.dupe(u8, path)
    else
        try fs.defaultOutputPath(allocator, input_path);
    defer allocator.free(owned_output_path);

    try buildToFile(allocator, io, writer, input_path, explicit_zss_path orelse detected_zss_path, owned_output_path);
}

fn handleDev(
    allocator: std.mem.Allocator,
    io: Io,
    writer: *Io.Writer,
    args: []const []const u8,
) !void {
    if (args.len < 1) {
        try printUsage(writer);
        return error.InvalidArguments;
    }

    const input_path = args[0];
    var output_path: ?[]const u8 = null;
    var explicit_zss_path: ?[]const u8 = null;
    var detected_zss_path: ?[]u8 = null;
    defer if (detected_zss_path) |path| allocator.free(path);
    var interval_ms: u64 = 500;

    var index: usize = 1;
    while (index < args.len) : (index += 1) {
        const arg = args[index];
        if (std.mem.eql(u8, arg, "--out")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            output_path = args[index];
            continue;
        }
        if (std.mem.eql(u8, arg, "--zss")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            explicit_zss_path = args[index];
            continue;
        }
        if (std.mem.eql(u8, arg, "--interval-ms")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            interval_ms = try std.fmt.parseUnsigned(u64, args[index], 10);
            continue;
        }
        return error.InvalidArguments;
    }

    if (explicit_zss_path == null) {
        detected_zss_path = try fs.detectStylesheetPath(allocator, io, input_path);
    }

    const owned_output_path = if (output_path) |path|
        try allocator.dupe(u8, path)
    else
        try fs.defaultOutputPath(allocator, input_path);
    defer allocator.free(owned_output_path);

    const final_zss_path = explicit_zss_path orelse detected_zss_path;
    try writer.print("watching {s}\n", .{input_path});
    if (final_zss_path) |path| try writer.print("watching stylesheet {s}\n", .{path});
    try writer.print("writing generated Zig to {s}\n", .{owned_output_path});
    try writer.print("dev mode currently regenerates Zig only; run `zzag preview` for the headless runtime pipeline while the native window backend is still pending\n", .{});

    var last_hash: u64 = 0;
    var first = true;
    while (true) {
        const zml_source = try fs.readFileAlloc(allocator, io, input_path);
        defer allocator.free(zml_source);

        var zss_source: ?[]u8 = null;
        defer if (zss_source) |source| allocator.free(source);
        if (final_zss_path) |path| {
            zss_source = try fs.readFileAlloc(allocator, io, path);
        }

        var hasher = std.hash.Wyhash.init(0);
        hasher.update(zml_source);
        if (zss_source) |source| hasher.update(source);
        const current_hash = hasher.final();

        if (first or current_hash != last_hash) {
            first = false;
            last_hash = current_hash;
            try buildToFile(
                allocator,
                io,
                writer,
                input_path,
                final_zss_path,
                owned_output_path,
            );
        }

        waitInterval(interval_ms);
    }
}

fn handlePreview(
    allocator: std.mem.Allocator,
    io: Io,
    writer: *Io.Writer,
    args: []const []const u8,
) !void {
    if (args.len < 1) {
        try printUsage(writer);
        return error.InvalidArguments;
    }

    const input_path = args[0];
    var explicit_zss_path: ?[]const u8 = null;
    var detected_zss_path: ?[]u8 = null;
    var output_path: ?[]const u8 = null;
    defer if (detected_zss_path) |path| allocator.free(path);
    var width: f32 = 1280;
    var height: f32 = 720;

    var index: usize = 1;
    while (index < args.len) : (index += 1) {
        const arg = args[index];
        if (std.mem.eql(u8, arg, "--zss")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            explicit_zss_path = args[index];
            continue;
        }
        if (std.mem.eql(u8, arg, "--out")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            output_path = args[index];
            continue;
        }
        if (std.mem.eql(u8, arg, "--width")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            width = try std.fmt.parseFloat(f32, args[index]);
            continue;
        }
        if (std.mem.eql(u8, arg, "--height")) {
            index += 1;
            if (index >= args.len) return error.InvalidArguments;
            height = try std.fmt.parseFloat(f32, args[index]);
            continue;
        }
        return error.InvalidArguments;
    }

    if (explicit_zss_path == null) {
        detected_zss_path = try fs.detectStylesheetPath(allocator, io, input_path);
    }
    const final_zss_path = explicit_zss_path orelse detected_zss_path;
    const owned_output_path = if (output_path) |path|
        try allocator.dupe(u8, path)
    else
        try fs.defaultPreviewOutputPath(allocator, input_path);
    defer allocator.free(owned_output_path);

    var zml_diagnostic: ?diagnostics.Diagnostic = null;
    var zss_diagnostic: ?diagnostics.Diagnostic = null;
    const preview = compiler.buildHeadlessPreviewFromPath(
        allocator,
        io,
        input_path,
        final_zss_path,
        .{ .width = width, .height = height },
        &zml_diagnostic,
        &zss_diagnostic,
    ) catch |err| {
        try writeCompileError(allocator, writer, input_path, final_zss_path, zml_diagnostic, zss_diagnostic, err);
        return;
    };
    defer allocator.free(preview);

    try fs.writeFile(io, owned_output_path, preview);

    const staged_assets = try fs.stageAssets(allocator, io, input_path);
    defer if (staged_assets) |path| allocator.free(path);

    const manifest_path = try writeArtifactManifest(
        allocator,
        io,
        input_path,
        null,
        owned_output_path,
        final_zss_path,
        staged_assets,
    );
    defer allocator.free(manifest_path);

    try writer.print("preview {s} -> {s}\n", .{ input_path, owned_output_path });
    if (staged_assets) |path| try writer.print("staged assets -> {s}\n", .{path});
    try writer.print("wrote manifest -> {s}\n", .{manifest_path});
}

fn handleExamples(
    allocator: std.mem.Allocator,
    io: Io,
    writer: *Io.Writer,
    args: []const []const u8,
) !void {
    if (args.len == 0 or std.mem.eql(u8, args[0], "list")) {
        try writer.print("examples:\n", .{});
        for (example_specs) |spec| {
            try writer.print("  {s}\n", .{spec.name});
        }
        return;
    }

    if (std.mem.eql(u8, args[0], "build")) {
        if (args.len < 2) return error.InvalidArguments;
        const spec = findExample(args[1]) orelse return error.InvalidArguments;
        const output_path = try fs.defaultOutputPath(allocator, spec.zml_path);
        defer allocator.free(output_path);
        try buildToFile(allocator, io, writer, spec.zml_path, spec.zss_path, output_path);
        return;
    }

    return error.InvalidArguments;
}

fn parseZmlFile(
    allocator: std.mem.Allocator,
    io: Io,
    writer: *Io.Writer,
    path: []const u8,
) !void {
    const source = try fs.readFileAlloc(allocator, io, path);
    defer allocator.free(source);

    var diagnostic: ?diagnostics.Diagnostic = null;
    var document = zml.parse(allocator, source, &diagnostic) catch |err| {
        if (err == error.ParseFailed) {
            try writeDiagnostic(allocator, writer, path, diagnostic);
            return;
        }
        return err;
    };
    defer document.deinit(allocator);

    try writer.print("ok zml {d} root node(s)\n", .{document.nodes.len});
}

fn parseZssFile(
    allocator: std.mem.Allocator,
    io: Io,
    writer: *Io.Writer,
    path: []const u8,
) !void {
    const source = try fs.readFileAlloc(allocator, io, path);
    defer allocator.free(source);

    var diagnostic: ?diagnostics.Diagnostic = null;
    var stylesheet = zss.parse(allocator, source, &diagnostic) catch |err| {
        if (err == error.ParseFailed) {
            try writeDiagnostic(allocator, writer, path, diagnostic);
            return;
        }
        return err;
    };
    defer stylesheet.deinit(allocator);

    try writer.print("ok zss {d} rule(s)\n", .{stylesheet.rules.len});
}

fn buildToFile(
    allocator: std.mem.Allocator,
    io: Io,
    writer: *Io.Writer,
    input_path: []const u8,
    zss_path: ?[]const u8,
    output_path: []const u8,
) !void {
    var zml_diagnostic: ?diagnostics.Diagnostic = null;
    var zss_diagnostic: ?diagnostics.Diagnostic = null;
    const emitted = compiler.emitFromPath(
        allocator,
        io,
        input_path,
        zss_path,
        &zml_diagnostic,
        &zss_diagnostic,
    ) catch |err| {
        try writeCompileError(allocator, writer, input_path, zss_path, zml_diagnostic, zss_diagnostic, err);
        return;
    };
    defer allocator.free(emitted);

    try fs.writeFile(io, output_path, emitted);
    const staged_assets = try fs.stageAssets(allocator, io, input_path);
    defer if (staged_assets) |path| allocator.free(path);

    const manifest_path = try writeArtifactManifest(
        allocator,
        io,
        input_path,
        output_path,
        null,
        zss_path,
        staged_assets,
    );
    defer allocator.free(manifest_path);

    try writer.print("built {s} -> {s}\n", .{ input_path, output_path });
    if (staged_assets) |path| try writer.print("staged assets -> {s}\n", .{path});
    try writer.print("wrote manifest -> {s}\n", .{manifest_path});
}

fn writeCompileError(
    allocator: std.mem.Allocator,
    writer: *Io.Writer,
    input_path: []const u8,
    zss_path: ?[]const u8,
    zml_diagnostic: ?diagnostics.Diagnostic,
    zss_diagnostic: ?diagnostics.Diagnostic,
    err: compiler.CompileError,
) !void {
    switch (err) {
        error.ZmlParseFailed => try writeDiagnostic(allocator, writer, input_path, zml_diagnostic),
        error.ZssParseFailed => try writeDiagnostic(allocator, writer, zss_path orelse input_path, zss_diagnostic),
        error.ImportResolveFailed => if (zml_diagnostic) |diagnostic|
            try writeDiagnostic(allocator, writer, input_path, diagnostic)
        else
            try writeDiagnostic(allocator, writer, zss_path orelse input_path, zss_diagnostic),
        error.OutOfMemory => return error.OutOfMemory,
    }
}

fn writeDiagnostic(
    allocator: std.mem.Allocator,
    writer: *Io.Writer,
    path: []const u8,
    diagnostic: ?diagnostics.Diagnostic,
) !void {
    const actual = diagnostic orelse diagnostics.Diagnostic.init("", 0, "parse failed");
    const formatted = try actual.format(allocator, path);
    defer allocator.free(formatted);
    try writer.print("{s}\n", .{formatted});
}

fn writeArtifactManifest(
    allocator: std.mem.Allocator,
    io: Io,
    input_path: []const u8,
    generated_path: ?[]const u8,
    preview_path: ?[]const u8,
    zss_path: ?[]const u8,
    asset_path: ?[]const u8,
) ![]u8 {
    const manifest_path = try fs.defaultManifestPath(allocator, input_path);
    errdefer allocator.free(manifest_path);

    const manifest = try std.fmt.allocPrint(
        allocator,
        "entry = {s}\nstylesheet = {s}\ngenerated = {s}\npreview = {s}\nassets = {s}\n",
        .{
            input_path,
            zss_path orelse "none",
            generated_path orelse "none",
            preview_path orelse "none",
            asset_path orelse "none",
        },
    );
    defer allocator.free(manifest);

    try fs.writeFile(io, manifest_path, manifest);
    return manifest_path;
}

fn findExample(name: []const u8) ?ExampleSpec {
    for (example_specs) |spec| {
        if (std.mem.eql(u8, spec.name, name)) return spec;
    }
    return null;
}

fn printUsage(writer: *Io.Writer) !void {
    try writer.print("usage:\n", .{});
    try writer.print("  zzag parse zml <file>\n", .{});
    try writer.print("  zzag parse zss <file>\n", .{});
    try writer.print("  zzag emit-zig <file> [--zss <file>]\n", .{});
    try writer.print("  zzag build <file> [--zss <file>] [--out <file>]\n", .{});
    try writer.print("  zzag build example <name>\n", .{});
    try writer.print("  zzag dev <file> [--zss <file>] [--out <file>] [--interval-ms <n>]\n", .{});
    try writer.print("  zzag preview <file> [--zss <file>] [--out <file>] [--width <n>] [--height <n>]\n", .{});
    try writer.print("  zzag examples list\n", .{});
    try writer.print("  zzag examples build <name>\n", .{});
}

fn waitInterval(interval_ms: u64) void {
    var outer: u64 = 0;
    while (outer < interval_ms) : (outer += 1) {
        var inner: usize = 0;
        while (inner < 2048) : (inner += 1) {
            std.Thread.yield() catch {};
        }
    }
}
