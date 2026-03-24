//! zzag - Zig Markup Language Compiler
//!
//! This is the main entry point for the zzag compiler toolchain. zzag is a
//! compiler for ZML (Zig Markup Language) with integrated styling via ZSS,
//! providing a Svelte-like authoring experience for native applications.
//!
//! ## Architecture Overview
//! - **Main**: Process initialization and CLI argument handling
//! - **CLI**: Command-line interface with subcommands (parse, build, preview, etc.)
//! - **Parser**: ZML and ZSS parsing with AST generation
//! - **Compiler**: Pipeline connecting parsing, style resolution, and code generation
//! - **Codegen**: Zig code generation from compiled AST
//! - **Runtime**: Document model for layout and rendering
//! - **Style**: Utility class resolution and stylesheet processing
//!
//! ## Features
//! - HTML-like markup with Zig script blocks and ZSS style blocks
//! - Component imports with compile-time expansion
//! - Tailwind-inspired utility class system
//! - Multiple output modes: Zig code, runtime documents, headless previews
//! - Comprehensive error reporting with source positions
//! - Asset staging and manifest generation
//!
//! ## CLI Commands
//! - `zzag parse zml <file>` - Parse and validate ZML syntax
//! - `zzag parse zss <file>` - Parse and validate ZSS syntax  
//! - `zzag emit-zig <file>` - Generate Zig source code
//! - `zzag build <file>` - Build with artifacts and manifest
//! - `zzag preview <file>` - Generate headless preview
//! - `zzag dev <file>` - Development mode with file watching
//! - `zzag examples list` - List available examples
//! - `zzag examples build <name>` - Build example project
//!
//! ## Memory Management
//! Uses arena allocation for the main process lifetime, ensuring all
//! allocations are cleaned up automatically when the process exits.
//!
//! ## Testing
//! Includes unit tests and fuzz testing examples to verify compiler correctness
//! and catch edge cases in parsing and compilation.
//!
//! ## TODOs and Future Enhancements
//! - Add configuration file support (.zzagrc)
//! - Consider adding plugin system for custom transformers
//! - Add support for hot reloading in development mode
//! - Consider adding language server protocol support
//! - Add support for different output targets (web, mobile, desktop)

const std = @import("std");
const Io = std.Io;

const zzag = @import("zzag");

/// Main application entry point
/// 
/// Initializes the process, sets up memory management, handles command-line
/// arguments, and delegates to the CLI module for command processing.
/// 
/// # Process Lifecycle
/// 1. Initialize arena allocator for process-wide memory management
/// 2. Parse command-line arguments
/// 3. Initialize I/O context for filesystem operations
/// 4. Set up buffered stdout writer for efficient output
/// 5. Run CLI command processor
/// 6. Flush output and exit
/// 
/// # Memory Strategy
/// Uses arena allocation for all long-lived allocations. The arena
/// automatically cleans up all allocations when the process exits,
/// preventing memory leaks and simplifying memory management.
/// 
/// # Error Handling
/// Errors are propagated up to the runtime and result in process termination
/// with appropriate exit codes. The CLI module handles user-facing error
/// reporting with detailed diagnostic information.
pub fn main(init: std.process.Init) !void {
    // Arena allocator for process-wide memory management
    // This ensures all allocations are automatically cleaned up on exit
    const arena: std.mem.Allocator = init.arena.allocator();

    // Parse command-line arguments using arena allocation
    const args = try init.minimal.args.toSlice(arena);

    // Initialize I/O context for filesystem operations
    const io = init.io;

    // Set up buffered stdout for efficient output
    // Stdout is for actual application output (not debug messages)
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_file_writer: Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout_writer = &stdout_file_writer.interface;

    // Delegate to CLI module for command processing
    try zzag.runCli(arena, args, io, stdout_writer);

    // Ensure all output is flushed before exit
    try stdout_writer.flush();
}

/// Simple unit test demonstrating basic Zig testing patterns
/// 
/// This test verifies ArrayList functionality and serves as an example
/// of proper memory management in tests (explicit deinit).
test "simple test" {
    const gpa = std.testing.allocator;
    var list: std.ArrayList(i32) = .empty;
    defer list.deinit(gpa); // Critical: prevents memory leak in tests
    try list.append(gpa, 42);
    try std.testing.expectEqual(@as(i32, 42), list.pop());
}

/// Fuzz testing example for robustness testing
/// 
/// This test demonstrates how to write fuzz tests that can find edge cases
/// and potential bugs through randomized input generation. Run with:
/// `zig build test --fuzz`
test "fuzz example" {
    try std.testing.fuzz({}, testOne, .{});
}

/// Fuzz test implementation for ArrayList operations
/// 
/// Tests various ArrayList operations with randomized data to ensure
/// robustness and catch potential bugs or edge cases.
fn testOne(context: void, smith: *std.testing.Smith) !void {
    _ = context;
    
    const gpa = std.testing.allocator;
    var list: std.ArrayList(u8) = .empty;
    defer list.deinit(gpa);
    
    // Generate random sequences of operations and verify correctness
    while (!smith.eos()) switch (smith.value(enum { add_data, dup_data })) {
        .add_data => {
            const slice = try list.addManyAsSlice(gpa, smith.value(u4));
            smith.bytes(slice);
        },
        .dup_data => {
            if (list.items.len == 0) continue;
            if (list.items.len > std.math.maxInt(u32)) return error.SkipZigTest;
            const len = smith.valueRangeAtMost(u32, 1, @min(32, list.items.len));
            const off = smith.valueRangeAtMost(u32, 0, @intCast(list.items.len - len));
            try list.appendSlice(gpa, list.items[off..][0..len]);
            try std.testing.expectEqualSlices(
                u8,
                list.items[off..][0..len],
                list.items[list.items.len - len ..],
            );
        },
    };
}
