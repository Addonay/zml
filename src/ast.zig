//! Abstract Syntax Tree (AST) definitions for ZML and ZSS
//!
//! This module defines the core data structures that represent parsed ZML markup
//! and ZSS stylesheets. These structures are the foundation of the zzag compiler
//! pipeline and are used throughout parsing, compilation, and code generation.
//!
//! ## ZML AST Structures
//! - `Document`: Root container for ZML files with optional script/style blocks and imports
//! - `Node`: Union type representing either elements or text content
//! - `Element`: HTML-like element with name, attributes, and children
//! - `Text`: Plain text content within elements
//! - `ScriptBlock`: Top-level Zig script block (Svelte-style `<script lang="zig">`)
//! - `StyleBlock`: Top-level style block (Svelte-style `<style lang="zss">`)
//! - `Import`: Component import declaration (`<import src="./Button.zml" as="Button" />`)
//! - `Attribute`: Key-value attribute pairs for elements
//!
//! ## ZSS AST Structures
//! - `StyleSheet`: Container for style rules
//! - `Rule`: Single style rule with selector and declarations
//! - `Selector`: Simple selector (tag, class, or ID)
//! - `Declaration`: CSS-like property-value pair
//! - `StyleValue`: Union type for different value types (identifiers, strings, numbers, colors)
//!
//! ## Memory Management
//! All heap-allocated slices have corresponding `deinit` methods that recursively
//! clean up nested structures. This design choice prioritizes explicit memory
//! management over automatic reference counting for predictability in a systems
//! programming context.
//!
//! ## TODOs and Future Enhancements
//! - Add support for more complex selectors (descendant, child, attribute selectors)
//! - Consider adding position information to nodes for better error reporting
//! - Add support for custom data attributes and event handlers
//! - Consider adding validation metadata to elements (required attributes, etc.)
//! - Add support for comments and whitespace preservation options
//! - Consider adding source location information for debugging

const std = @import("std");

/// Represents a key-value attribute pair on an element
/// Currently only supports string values, but could be extended to support
/// expressions, bindings, or other value types in the future.
pub const Attribute = struct {
    name: []const u8,
    value: []const u8,
};

/// Represents an HTML-like element in ZML markup
/// Elements can have attributes, child nodes, and can be self-closing
/// This is the primary building block of ZML documents
pub const Element = struct {
    name: []const u8,
    attributes: []Attribute,
    children: []Node,
    self_closing: bool,
};

/// Represents plain text content within an element
/// Text nodes are leaf nodes in the AST tree and contain raw string content
pub const Text = struct {
    content: []const u8,
};

/// Represents a top-level script block in a ZML file
/// Currently only supports "zig" as the language, but the structure allows
/// for future extension to other scripting languages
/// TODO: Consider adding position information for better error reporting
pub const ScriptBlock = struct {
    lang: []const u8,
    content: []const u8,
};

/// Represents a top-level style block in a ZML file
/// Currently only supports "zss" as the language, but the structure allows
/// for future extension to CSS or other styling languages
/// TODO: Consider adding position information for better error reporting
pub const StyleBlock = struct {
    lang: []const u8,
    content: []const u8,
};

/// Represents a component import declaration
/// Used for Svelte-style component composition where one ZML file can import
/// and use components from other ZML files
/// TODO: Add support for default exports and named exports
/// TODO: Consider adding import validation at the AST level
pub const Import = struct {
    src: []const u8,
    alias: []const u8,
};

/// Union type representing either an element or text content
/// This is the core discriminated union that makes up the tree structure
/// of ZML documents. Each node can be recursively nested within elements.
pub const Node = union(enum) {
    element: Element,
    text: Text,

    /// Recursively frees memory allocated for this node and all its children
    /// This method must be called to prevent memory leaks when the AST is no longer needed
    /// The method handles both element and text variants appropriately
    pub fn deinit(self: *Node, allocator: std.mem.Allocator) void {
        switch (self.*) {
            .element => |*element| {
                // Recursively deinitialize all child nodes
                for (element.children) |*child| {
                    child.deinit(allocator);
                }
                // Free allocated slices if they contain data
                if (element.children.len > 0) allocator.free(element.children);
                if (element.attributes.len > 0) allocator.free(element.attributes);
            },
            .text => {
                // Text nodes have no heap-allocated content to clean up
                // The content slice is typically owned by the source string
            },
        }
    }
};

/// Root container for a parsed ZML document
/// Documents can contain nodes (the markup tree), optional script/style blocks,
/// and component imports. This structure enables Svelte-like single-file components.
/// TODO: Consider adding metadata like source file path and encoding
/// TODO: Add support for multiple script/style blocks with different targets
pub const Document = struct {
    /// The main markup tree containing elements and text
    nodes: []Node,
    /// Optional Zig script block for component logic
    script: ?ScriptBlock = null,
    /// Optional ZSS style block for component styles
    style: ?StyleBlock = null,
    /// List of component imports for composition
    imports: []Import = &.{},

    /// Recursively frees all memory allocated for this document
    /// This method cleans up the node tree, imports, and optional blocks
    /// After calling deinit, the document should not be used again
    pub fn deinit(self: *Document, allocator: std.mem.Allocator) void {
        // Clean up the main node tree
        for (self.nodes) |*node| {
            node.deinit(allocator);
        }
        if (self.nodes.len > 0) allocator.free(self.nodes);
        
        // Clean up imports array
        if (self.imports.len > 0) allocator.free(self.imports);
        
        // Reset to empty state to prevent use-after-free
        self.* = .{ .nodes = &.{}, .script = null, .style = null, .imports = &.{} };
    }
};

/// ZSS (Zig Style Sheet) selector types
/// Currently supports simple selectors only, but designed for extension
/// TODO: Add support for complex selectors (descendant, child, sibling)
/// TODO: Add support for attribute selectors and pseudo-classes
/// TODO: Consider adding selector specificity calculation
pub const Selector = union(enum) {
    /// Tag selector like "div", "span", etc.
    tag: []const u8,
    /// Class selector like ".hero", ".button" (without the dot)
    class_name: []const u8,
    /// ID selector like "#header", "#main" (without the hash)
    id: []const u8,
};

/// Union type for different CSS-like value types
/// This allows the style resolver to handle different kinds of style values
/// TODO: Add support for units (px, rem, %, etc.) to number values
/// TODO: Add support for calculated values and expressions
/// TODO: Consider adding value validation at the AST level
pub const StyleValue = union(enum) {
    /// Identifier values like "flex", "block", "center"
    identifier: []const u8,
    /// String values (typically for content properties)
    string: []const u8,
    /// Numeric values for measurements
    number: f64,
    /// Color values (currently stored as strings, could be parsed to RGBA)
    color: []const u8,
};

/// Represents a single CSS-like declaration (property: value)
/// These are the building blocks of style rules
/// TODO: Add support for !important flag
/// TODO: Consider adding position information for better error reporting
pub const Declaration = struct {
    name: []const u8,
    value: StyleValue,
};

/// Represents a complete CSS-like rule with selector and declarations
/// Rules are the primary unit of styling in ZSS
/// TODO: Add support for media queries and conditional rules
/// TODO: Consider adding rule inheritance and composition
pub const Rule = struct {
    selector: Selector,
    declarations: []Declaration,
};

/// Container for a complete stylesheet with multiple rules
/// StyleSheets can be merged and resolved during compilation
/// TODO: Add support for @import statements within stylesheets
/// TODO: Consider adding stylesheet metadata and versioning
pub const StyleSheet = struct {
    rules: []Rule,

    /// Frees memory allocated for the stylesheet and all its rules
    /// This method recursively cleans up all declarations within rules
    pub fn deinit(self: *StyleSheet, allocator: std.mem.Allocator) void {
        // Clean up each rule's declarations
        for (self.rules) |rule| {
            if (rule.declarations.len > 0) allocator.free(rule.declarations);
        }
        // Free the rules array itself
        if (self.rules.len > 0) allocator.free(self.rules);
        
        // Reset to empty state
        self.* = .{ .rules = &.{} };
    }
};


/// Test case to verify proper memory cleanup of nested document structures
/// This test ensures that the deinit method correctly frees all allocated memory
/// including nested elements, attributes, and children. It's a critical test for
/// preventing memory leaks in the compiler pipeline.
test "document deinit handles nested tree" {
    const allocator = std.testing.allocator;
    
    // Create a nested structure: <view class="hero"><child>child</child></view>
    const children = try allocator.alloc(Node, 1);
    children[0] = .{ .text = .{ .content = "child" } };
    
    const attributes = try allocator.alloc(Attribute, 1);
    attributes[0] = .{ .name = "class", .value = "hero" };
    
    const nodes = try allocator.alloc(Node, 1);
    nodes[0] = .{ .element = .{
        .name = "view",
        .attributes = attributes,
        .children = children,
        .self_closing = false,
    } };

    var document = Document{ .nodes = nodes };
    
    // This should free all allocated memory
    document.deinit(allocator);

    // Verify memory was properly freed
    try std.testing.expectEqual(@as(usize, 0), document.nodes.len);
    try std.testing.expectEqual(@as(usize, 0), document.imports.len);
}
