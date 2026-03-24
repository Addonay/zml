//! Code Generation Public API
//!
//! This module provides the public interface for Zig code generation from compiled
//! ZML documents. It acts as a thin wrapper around the internal emitter implementation,
//! exposing only the necessary public API while keeping implementation details private.
//!
//! ## Architecture
//! - **Public API**: This module provides the external interface used by the compiler
//! - **Internal Implementation**: `codegen/emitter.zig` contains the actual generation logic
//! - **Separation of Concerns**: Keeps public API clean while allowing complex internals
//!
//! ## Usage
//! The codegen module is typically used by the compiler pipeline to convert parsed
//! AST documents into executable Zig source code that can be compiled and run.
//!
//! ## TODOs and Future Enhancements
//! - Consider adding multiple output formats (JSON, binary, etc.)
//! - Add support for code generation options and configuration
//! - Consider adding source map generation for debugging
//! - Add support for different Zig target platforms

const zig_emitter = @import("codegen/emitter.zig");

/// Emit Zig source code from a compiled ZML document
/// 
/// This is the main entry point for code generation. It takes a parsed AST document
/// and optional stylesheet, then generates Zig source code that can be compiled
/// into a native application.
/// 
/// # Parameters
/// - allocator: Memory allocator for generated code
/// - document: Compiled ZML AST document
/// - stylesheet: Optional resolved stylesheet for styling
/// 
/// # Returns
/// Allocated string containing generated Zig source code
/// 
/// # Errors
/// - OutOfMemory: If allocation fails during generation
/// 
/// # Notes
/// The caller is responsible for freeing the returned string
pub const emitDocument = zig_emitter.emitDocument;
