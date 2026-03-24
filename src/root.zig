//! By convention, root.zig is the root source file when making a package.
const std = @import("std");
const Io = std.Io;

pub const ast = @import("ast.zig");
pub const diagnostics = @import("diagnostics.zig");
pub const generated = @import("generated.zig");
pub const parser = @import("parser.zig");
pub const style = @import("style.zig");
pub const codegen = @import("codegen.zig");
pub const compiler = @import("compiler.zig");
pub const cli = @import("cli/root.zig");
pub const runtime = @import("runtime.zig");
pub const layout = @import("layout.zig");
pub const render = @import("render.zig");
pub const platform = @import("platform.zig");
pub const GeneratedAttribute = generated.GeneratedAttribute;
pub const GeneratedElement = generated.GeneratedElement;
pub const GeneratedStyle = generated.GeneratedStyle;
pub const GeneratedNode = generated.GeneratedNode;
pub const GeneratedDocument = generated.GeneratedDocument;
pub const runCli = cli.run;

/// This is a documentation comment to explain the `printAnotherMessage` function below.
///
/// Accepting an `Io.Writer` instance is a handy way to write reusable code.
pub fn printAnotherMessage(writer: *Io.Writer) Io.Writer.Error!void {
    try writer.print("Run `zig build test` to run the tests.\n", .{});
}

pub fn add(a: i32, b: i32) i32 {
    return a + b;
}

test "basic add functionality" {
    try std.testing.expect(add(3, 7) == 10);
}

test {
    _ = @import("examples_test.zig");
}
