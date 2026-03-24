//! zzag - Zig Markup Language Framework
//!
//! This is the root module for the zzag framework, providing a comprehensive
//! Svelte-like authoring experience for native applications. zzag combines
//! HTML-like markup (ZML), CSS-like styling (ZSS), and Zig scripting into
//! a single-file component model that compiles to native code.
//!
//! ## Architecture Overview
//! 
//! **Compilation Pipeline:**
//! ```
//! ZML + ZSS Sources → Parser → AST → Compiler → Codegen → Zig Code
//!                ↓
//!            Style Resolution → Layout → Render → Platform Output
//! ```
//!
//! **Core Modules:**
//! - **AST**: Abstract syntax trees for ZML/ZSS documents
//! - **Parser**: Recursive descent parsers for ZML and ZSS
//! - **Style**: Utility class resolution and stylesheet merging
//! - **Compiler**: Pipeline orchestration and import resolution
//! - **Codegen**: Zig source code generation from AST
//! - **Runtime**: Document model with resolved styles
//! - **Layout**: Frame computation and CSS-like layout
//! - **Render**: Display list generation for drawing
//! - **Platform**: Backend abstraction and output formatting
//! - **CLI**: Command-line interface and build tools
//!
//! ## Features
//! - **Single-file Components**: ZML with embedded Zig script and ZSS style blocks
//! - **Component Imports**: Compile-time component composition and expansion
//! - **Tailwind Utilities**: Comprehensive utility class system
//! - **CSS-like Styling**: ZSS with selectors, properties, and cascade
//! - **Native Compilation**: Compiles to efficient Zig code
//! - **Multiple Outputs**: Zig code, runtime documents, headless previews
//! - **Asset Management**: Build system with dist/build folders
//!
//! ## Usage Examples
//! 
//! **Basic Component:**
//! ```zml
//! <view class="hero bg-zinc-900 text-white p-4">
//!   <text class="text-lg font-bold">Hello, zzag!</text>
//! </view>
//! ```
//! 
//! **Single-file Component:**
//! ```zml
//! <script>
//!   const name = "World";
//! </script>
//! 
//! <style>
//! .hero { padding: 16; background: #1a1a1a; }
//! </style>
//! 
//! <view class="hero">
//!   <text>Hello, {name}!</text>
//! </view>
//! ```
//! 
//! **Component Import:**
//! ```zml
//! import "./button.zml" as Button;
//! 
//! <view class="flex gap-4">
//!   <Button label="Cancel" variant="secondary" />
//!   <Button label="Submit" variant="primary" />
//! </view>
//! ```
//!
//! ## CLI Commands
//! - `zzag emit-zig <file>` - Generate Zig source code
//! - `zzag build <file>` - Build with artifacts and manifest
//! - `zzag preview <file>` - Generate headless preview
//! - `zzag dev <file>` - Development mode with file watching
//! - `zzag examples list` - List available examples
//! - `zzag examples build <name>` - Build example project
//!
//! ## Memory Management
//! The framework uses careful memory management patterns:
//! - AST nodes reference source strings (no copying)
//! - Runtime structures own their data and require explicit cleanup
//! - Arena allocation for batch operations
//! - Error handling with proper cleanup on failure
//!
//! ## Performance Characteristics
//! - **Parse Time**: Linear in source size with minimal allocation
//! - **Compile Time**: Style resolution and code generation are O(n)
//! - **Runtime**: No style calculations, just layout and rendering
//! - **Memory**: Efficient slice-based structures with minimal copying
//!
//! ## Platform Support
//! - **Headless**: Text-based preview for CI and debugging
//! - **Native**: Planned window-based rendering with GPU acceleration
//! - **Web**: Planned HTML/CSS output for web deployment
//! - **Mobile**: Planned platform-specific mobile rendering
//!
//! ## TODOs and Future Enhancements
//! - Add native windowing platform backend
//! - Implement hot reloading in development mode
//! - Add language server protocol support
//! - Consider adding plugin system for custom transformers
//! - Add support for animations and transitions
//! - Consider adding web and mobile target backends

const std = @import("std");
const Io = std.Io;

// Core AST and parsing modules
pub const ast = @import("ast.zig");
pub const diagnostics = @import("diagnostics.zig");
pub const generated = @import("generated.zig");
pub const parser = @import("parser/zml.zig");
pub const parser_zss = @import("parser/zss.zig");

// Style system modules
pub const style_resolver = @import("style/resolver.zig");
pub const style_utilities = @import("style/utilities.zig");

// Compilation and code generation
pub const codegen = @import("codegen.zig");
pub const compiler = @import("compiler.zig");

// Runtime and rendering pipeline
pub const runtime = @import("runtime.zig");
pub const layout = @import("layout.zig");
pub const render = @import("render.zig");
pub const platform = @import("platform.zig");

// CLI and build system
pub const cli = @import("cli/root.zig");

// Re-export commonly used types for convenience
pub const GeneratedAttribute = generated.GeneratedAttribute;
pub const GeneratedElement = generated.GeneratedElement;
pub const GeneratedStyle = generated.GeneratedStyle;
pub const GeneratedNode = generated.GeneratedNode;
pub const GeneratedDocument = generated.GeneratedDocument;

// Re-export main CLI function
pub const runCli = cli.run;

/// Legacy function for demo purposes
/// 
/// This function demonstrates the Io.Writer interface pattern used
/// throughout the codebase for reusable I/O operations.
/// 
/// # Parameters
/// - writer: Io.Writer instance for output
/// 
/// # Usage
/// Typically used in CLI commands and testing utilities
pub fn printAnotherMessage(writer: *Io.Writer) Io.Writer.Error!void {
    try writer.print("Run `zig build test` to run the tests.\n", .{});
}

/// Simple arithmetic function for demonstration
/// 
/// This is a placeholder function from the original template.
/// It demonstrates basic function definition and testing patterns.
/// 
/// # Parameters
/// - a: First operand
/// - b: Second operand
/// 
/// # Returns
/// Sum of a and b
/// 
/// # TODO
/// This function should be removed in a real application
pub fn add(a: i32, b: i32) i32 {
    return a + b;
}

// Test suite
test "basic add functionality" {
    try std.testing.expect(add(3, 7) == 10);
}

test {
    // Import and run example tests
    _ = @import("examples_test.zig");
}
