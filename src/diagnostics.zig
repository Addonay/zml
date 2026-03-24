//! Error Diagnostics and Position Tracking
//!
//! This module provides diagnostic information for parsing and compilation errors.
//! It tracks source positions (line, column, offset) and formats user-friendly error messages
//! that help developers identify and fix issues in their ZML/ZSS code.
//!
//! ## Features
//! - Source position tracking with line/column calculation
//! - Offset-based positioning for precise error location
//! - Formatted error messages in standard compiler format
//! - Zero-allocation position calculation
//! - Safe handling of out-of-bounds offsets
//!
//! ## Error Format
//! Errors are formatted in the standard compiler format:
//! `filename:line:column: message`
//! 
//! Example: `app.zml:5:12: unexpected closing tag`
//!
//! ## Implementation Notes
//! - Line numbers are 1-based (first line is line 1)
//! - Column numbers are 1-based (first character is column 1)
//! - Offsets are 0-based byte positions into the source
//! - Handles UTF-8 bytes (not Unicode code points)
//! - Gracefully handles offsets beyond source length
//!
//! ## Usage
//! Used throughout the compiler pipeline:
//! - Parser: Syntax errors, malformed markup
//! - Compiler: Import resolution failures, validation errors
//! - CLI: User-facing error reporting
//!
//! ## TODOs and Future Enhancements
//! - Add support for multi-line error spans
//! - Consider adding source code snippets in error messages
//! - Add support for warning levels (info, warning, error)
//! - Consider adding error codes for programmatic handling
//! - Add support for related error context (suggestions, notes)

const std = @import("std");

/// Diagnostic information for compiler errors
/// 
/// Contains the error message along with precise position information
/// to help users locate and fix issues in their source code.
pub const Diagnostic = struct {
    /// Human-readable error message describing the problem
    message: []const u8,
    /// Byte offset from the start of the source (0-based)
    offset: usize,
    /// Line number where the error occurred (1-based)
    line: usize,
    /// Column number where the error occurred (1-based)
    column: usize,

    /// Create a new diagnostic with calculated line and column
    /// 
    /// This method calculates the line and column numbers by scanning
    /// the source string up to the given offset. It handles edge cases
    /// like offsets beyond the source length gracefully.
    /// 
    /// # Parameters
    /// - source: The source code text
    /// - offset: Byte offset where the error occurred
    /// - message: Human-readable error description
    /// 
    /// # Returns
    /// Diagnostic with calculated position information
    /// 
    /// # Safety
    /// - Offsets beyond source length are clamped to source length
    /// - Empty source is handled gracefully
    /// - UTF-8 bytes are counted (not Unicode code points)
    pub fn init(source: []const u8, offset: usize, message: []const u8) Diagnostic {
        var line: usize = 1;
        var column: usize = 1;
        var index: usize = 0;
        const bounded_offset = @min(offset, source.len);

        // Scan source to calculate line and column
        while (index < bounded_offset) : (index += 1) {
            if (source[index] == '\n') {
                line += 1;
                column = 1;
            } else {
                column += 1;
            }
        }

        return .{
            .message = message,
            .offset = bounded_offset,
            .line = line,
            .column = column,
        };
    }

    /// Format the diagnostic as a compiler-style error message
    /// 
    /// Creates a user-friendly error message in the standard format:
    /// `filename:line:column: message`
    /// 
    /// # Parameters
    /// - allocator: Memory allocator for the formatted string
    /// - source_name: Name of the source file (e.g., "app.zml")
    /// 
    /// # Returns
    /// Allocated string with the formatted error message
    /// 
    /// # Example
    /// ```
    /// const diagnostic = Diagnostic.init(source, 42, "unexpected token");
    /// const formatted = try diagnostic.format(allocator, "app.zml");
    /// // Result: "app.zml:3:15: unexpected token"
    /// ```
    pub fn format(
        self: Diagnostic,
        allocator: std.mem.Allocator,
        source_name: []const u8,
    ) ![]u8 {
        return std.fmt.allocPrint(
            allocator,
            "{s}:{d}:{d}: {s}",
            .{ source_name, self.line, self.column, self.message },
        );
    }
};

/// Test case for diagnostic position calculation
/// 
/// Verifies that line and column numbers are correctly calculated
/// for a given offset in a multi-line source string.
test "diagnostic line and column" {
    const diagnostic = Diagnostic.init("a\nxyz", 3, "problem");
    try std.testing.expectEqual(@as(usize, 2), diagnostic.line);
    try std.testing.expectEqual(@as(usize, 2), diagnostic.column);
}
