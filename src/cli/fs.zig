const std = @import("std");
const Io = std.Io;

pub fn readFileAlloc(allocator: std.mem.Allocator, io: Io, path: []const u8) ![]u8 {
    return try std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .unlimited);
}

pub fn writeFile(io: Io, path: []const u8, data: []const u8) !void {
    if (std.fs.path.dirname(path)) |dir_name| {
        if (dir_name.len > 0 and !std.mem.eql(u8, dir_name, ".")) {
            try std.Io.Dir.cwd().createDirPath(io, dir_name);
        }
    }
    try std.Io.Dir.cwd().writeFile(io, .{
        .sub_path = path,
        .data = data,
    });
}

pub fn fileExists(io: Io, path: []const u8) bool {
    var file = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return false,
    };
    defer file.close(io);
    return true;
}

pub fn defaultOutputPath(allocator: std.mem.Allocator, input_path: []const u8) ![]u8 {
    const stem = std.fs.path.stem(input_path);
    if (std.fs.path.dirname(input_path)) |dir_name| {
        if (dir_name.len > 0 and !std.mem.eql(u8, dir_name, ".")) {
            return try std.fmt.allocPrint(allocator, "{s}/build/{s}.generated.zig", .{ dir_name, stem });
        }
    }
    return try std.fmt.allocPrint(allocator, "build/{s}.generated.zig", .{stem});
}

pub fn defaultDistDir(allocator: std.mem.Allocator, input_path: []const u8) ![]u8 {
    if (std.fs.path.dirname(input_path)) |dir_name| {
        if (dir_name.len > 0 and !std.mem.eql(u8, dir_name, ".")) {
            return try std.fmt.allocPrint(allocator, "{s}/dist", .{dir_name});
        }
    }
    return try allocator.dupe(u8, "dist");
}

pub fn defaultPreviewOutputPath(allocator: std.mem.Allocator, input_path: []const u8) ![]u8 {
    const dist_dir = try defaultDistDir(allocator, input_path);
    defer allocator.free(dist_dir);
    return try std.fmt.allocPrint(allocator, "{s}/preview.txt", .{dist_dir});
}

pub fn defaultManifestPath(allocator: std.mem.Allocator, input_path: []const u8) ![]u8 {
    const dist_dir = try defaultDistDir(allocator, input_path);
    defer allocator.free(dist_dir);
    return try std.fmt.allocPrint(allocator, "{s}/manifest.txt", .{dist_dir});
}

pub fn defaultAssetDistPath(allocator: std.mem.Allocator, input_path: []const u8) ![]u8 {
    const dist_dir = try defaultDistDir(allocator, input_path);
    defer allocator.free(dist_dir);
    return try std.fmt.allocPrint(allocator, "{s}/assets", .{dist_dir});
}

pub fn detectAssetSourcePath(allocator: std.mem.Allocator, input_path: []const u8) ![]u8 {
    if (std.fs.path.dirname(input_path)) |dir_name| {
        if (dir_name.len > 0 and !std.mem.eql(u8, dir_name, ".")) {
            return try std.fmt.allocPrint(allocator, "{s}/assets", .{dir_name});
        }
    }
    return try allocator.dupe(u8, "assets");
}

pub fn dirExists(io: Io, path: []const u8) bool {
    var dir = std.Io.Dir.cwd().openDir(io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return false,
    };
    defer dir.close(io);
    return true;
}

pub fn stageAssets(allocator: std.mem.Allocator, io: Io, input_path: []const u8) !?[]u8 {
    const asset_source_path = try detectAssetSourcePath(allocator, input_path);
    errdefer allocator.free(asset_source_path);
    if (!dirExists(io, asset_source_path)) {
        allocator.free(asset_source_path);
        return null;
    }

    const asset_dist_path = try defaultAssetDistPath(allocator, input_path);
    errdefer allocator.free(asset_dist_path);
    try copyDirectoryRecursive(allocator, io, asset_source_path, asset_dist_path);
    allocator.free(asset_source_path);
    return asset_dist_path;
}

fn copyDirectoryRecursive(
    allocator: std.mem.Allocator,
    io: Io,
    source_path: []const u8,
    destination_path: []const u8,
) !void {
    try std.Io.Dir.cwd().createDirPath(io, destination_path);

    var source_dir = try std.Io.Dir.cwd().openDir(io, source_path, .{ .iterate = true });
    defer source_dir.close(io);

    var walker = try source_dir.walk(allocator);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        const source_entry_path = try std.fs.path.join(allocator, &.{ source_path, entry.path });
        defer allocator.free(source_entry_path);

        const destination_entry_path = try std.fs.path.join(allocator, &.{ destination_path, entry.path });
        defer allocator.free(destination_entry_path);

        switch (entry.kind) {
            .directory => try std.Io.Dir.cwd().createDirPath(io, destination_entry_path),
            .file => {
                const file_contents = try readFileAlloc(allocator, io, source_entry_path);
                defer allocator.free(file_contents);
                try writeFile(io, destination_entry_path, file_contents);
            },
            else => {},
        }
    }
}

pub fn detectStylesheetPath(allocator: std.mem.Allocator, io: Io, input_path: []const u8) !?[]u8 {
    const stem = std.fs.path.stem(input_path);
    if (std.fs.path.dirname(input_path)) |dir_name| {
        const sibling = try std.fmt.allocPrint(allocator, "{s}/{s}.zss", .{ dir_name, stem });
        if (fileExists(io, sibling)) return sibling;
        allocator.free(sibling);

        const styles = try std.fmt.allocPrint(allocator, "{s}/app.zss", .{dir_name});
        if (fileExists(io, styles)) return styles;
        allocator.free(styles);
    } else {
        const sibling = try std.fmt.allocPrint(allocator, "{s}.zss", .{stem});
        if (fileExists(io, sibling)) return sibling;
        allocator.free(sibling);
    }
    return null;
}
