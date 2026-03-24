//! CLI Filesystem Helpers
//!
//! This module provides filesystem utilities for the zzag CLI, including path resolution,
//! file I/O operations, and artifact management for the build/dist workflow. It implements
//! the filesystem layer that separates generated code (build/) from distributable artifacts (dist/).
//!
//! ## Directory Layout
//! - `build/`: Generated Zig source code and intermediate compilation artifacts
//!   - `component.generated.zig`: Compiled Zig code for ZML components
//! - `dist/`: Distributable artifacts and preview outputs
//!   - `preview.txt`: Headless preview output
//!   - `manifest.txt`: Artifact manifest with build metadata
//!   - `assets/`: Staged static assets (images, fonts, etc.)
//! - `assets/`: Source directory for static assets (copied to dist/ on build)
//!
//! ## Path Resolution Strategy
//! - Generated code goes to `build/` relative to input file location
//! - Preview outputs go to `dist/` relative to input file location
//! - Asset staging preserves directory structure from source to destination
//! - Stylesheet detection follows conventions: sibling `.zss` or `app.zss`
//!
//! ## Features
//! - Automatic directory creation for output paths
//! - Asset staging with recursive directory copying
//! - Manifest generation for build tracking
//! - Error handling with proper cleanup
//! - Cross-platform path handling
//!
//! ## TODOs and Future Enhancements
//! - Add support for custom output directories via configuration
//! - Consider adding file watching for hot reloading
//! - Add support for asset optimization and transformation
//! - Consider adding cache invalidation for changed assets
//! - Add support for different preview output formats (JSON, HTML, etc.)
//! - Consider adding integrity checksums for generated artifacts

const std = @import("std");
const Io = std.Io;

/// Read a file into an allocated buffer
/// 
/// This is a wrapper around std.Io.Dir.cwd().readFileAlloc that provides
/// a consistent interface for file reading throughout the CLI.
/// 
/// # Parameters
/// - allocator: Memory allocator for the file buffer
/// - io: I/O context for filesystem operations
/// - path: Path to the file to read
/// 
/// # Returns
/// - Allocated buffer containing file contents
/// 
/// # Errors
/// - FileNotFound: File does not exist
/// - AccessDenied: Permission denied
/// - OutOfMemory: Allocation failed
pub fn readFileAlloc(allocator: std.mem.Allocator, io: Io, path: []const u8) ![]u8 {
    return try std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .unlimited);
}

/// Write data to a file, creating directories as needed
/// 
/// This function ensures the parent directory exists before writing
/// the file content. It's used throughout the CLI for writing generated
/// code, previews, and artifacts.
/// 
/// # Parameters
/// - io: I/O context for filesystem operations
/// - path: Output file path
/// - data: Data to write to the file
/// 
/// # Features
/// - Automatic parent directory creation
/// - Overwrites existing files
/// - Atomic write operations (platform-dependent)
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

/// Check if a file exists
/// 
/// Used for conditional operations and validation throughout the CLI.
/// 
/// # Parameters
/// - io: I/O context for filesystem operations
/// - path: Path to check
/// 
/// # Returns
/// - true if file exists and is accessible
/// - false if file does not exist or cannot be accessed
pub fn fileExists(io: Io, path: []const u8) bool {
    var file = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return false,
    };
    defer file.close(io);
    return true;
}

/// Generate the default output path for generated Zig code
/// 
/// Follows the convention: `build/{component_name}.generated.zig`
/// The build directory is used for intermediate compilation artifacts.
/// 
/// # Examples
/// - `app.zml` → `build/app.generated.zig`
/// - `components/Button.zml` → `components/build/Button.generated.zig`
/// 
/// # Parameters
/// - allocator: Memory allocator for path string
/// - input_path: Path to the input ZML file
/// 
/// # Returns
/// - Allocated string with the output path
pub fn defaultOutputPath(allocator: std.mem.Allocator, input_path: []const u8) ![]u8 {
    const stem = std.fs.path.stem(input_path);
    if (std.fs.path.dirname(input_path)) |dir_name| {
        if (dir_name.len > 0 and !std.mem.eql(u8, dir_name, ".")) {
            return try std.fmt.allocPrint(allocator, "{s}/build/{s}.generated.zig", .{ dir_name, stem });
        }
    }
    return try std.fmt.allocPrint(allocator, "build/{s}.generated.zig", .{stem});
}

/// Generate the default distribution directory path
/// 
/// The dist directory contains artifacts meant for distribution or deployment,
/// including previews, manifests, and staged assets.
/// 
/// # Examples
/// - `app.zml` → `dist`
/// - `components/Button.zml` → `components/dist`
/// 
/// # Parameters
/// - allocator: Memory allocator for path string
/// - input_path: Path to the input ZML file
/// 
/// # Returns
/// - Allocated string with the dist directory path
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
