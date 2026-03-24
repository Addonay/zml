//! Runtime Document Model
//!
//! This module implements the runtime representation of ZML documents with resolved
//! styles. It converts AST structures into owned runtime objects that contain
//! computed styles and can be used for layout, rendering, and preview generation.
//!
//! ## Runtime Model vs AST
//! - **AST**: Parse-time representation with references to source strings
//! - **Runtime**: Owned representation with allocated strings and resolved styles
//! - **Style Resolution**: ZSS rules and utility classes merged into final styles
//! - **Memory Ownership**: Runtime structures own their data and must be deinitialized
//!
//! ## Runtime Structures
//! - **RuntimeDocument**: Root container with top-level nodes
//! - **RuntimeNode**: Union of element and text nodes
//! - **RuntimeElement**: Element with owned attributes, children, and resolved style
//! - **RuntimeText**: Text node with owned content
//! - **RuntimeAttribute**: Attribute with owned name and value
//!
//! ## Style Resolution
//! Each runtime element has its style fully resolved at build time:
//! - ZSS stylesheet rules applied based on selectors
//! - Utility classes parsed and merged
//! - Final computed style stored in GeneratedStyle format
//! - No runtime style calculations needed
//!
//! ## Memory Management
//! - All strings are owned (allocated) copies
//! - Recursive deinit for proper cleanup
//! - Error handling with partial cleanup on failure
//! - Arena-friendly design for batch allocation
//!
//! ## Usage
//! Runtime documents are used by:
//! - Layout engine for size and position calculations
//! - Render engine for drawing operations
//! - Preview generation for headless output
//! - Testing and validation
//!
//! ## TODOs and Future Enhancements
//! - Consider adding runtime style inheritance from parent elements
//! - Add support for dynamic style updates and re-resolution
//! - Consider adding layout caching and invalidation
//! - Add support for component state and lifecycle management
//! - Consider adding animation and transition support

const std = @import("std");
const ast = @import("ast.zig");
const generated = @import("generated.zig");
const resolver = @import("style/resolver.zig");

/// Runtime attribute with owned string data
/// 
/// Represents an attribute with allocated name and value strings.
/// This differs from AST attributes which reference source strings.
pub const RuntimeAttribute = struct {
    name: []u8,
    value: []u8,

    /// Free allocated memory for the attribute
    pub fn deinit(self: *RuntimeAttribute, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        allocator.free(self.value);
        self.* = undefined;
    }
};

/// Runtime element with owned data and resolved style
/// 
/// Represents an element with allocated name, attributes, and children.
/// The style is fully resolved from ZSS rules and utility classes.
pub const RuntimeElement = struct {
    name: []u8,
    attributes: []RuntimeAttribute,
    style: generated.GeneratedStyle,
    children: []RuntimeNode,
    self_closing: bool,

    /// Recursively free allocated memory for the element
    pub fn deinit(self: *RuntimeElement, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        for (self.attributes) |*attribute| {
            attribute.deinit(allocator);
        }
        if (self.attributes.len > 0) allocator.free(self.attributes);
        for (self.children) |*child| {
            child.deinit(allocator);
        }
        if (self.children.len > 0) allocator.free(self.children);
        self.* = undefined;
    }
};

/// Runtime text node with owned content
/// 
/// Represents text content with allocated string data.
/// This differs from AST text which references source strings.
pub const RuntimeText = struct {
    content: []u8,

    /// Free allocated memory for the text content
    pub fn deinit(self: *RuntimeText, allocator: std.mem.Allocator) void {
        allocator.free(self.content);
        self.* = undefined;
    }
};

/// Runtime node union (element or text)
/// 
/// Represents either an element or text node in the runtime tree.
/// This mirrors the AST Node structure but with owned data.
pub const RuntimeNode = union(enum) {
    element: RuntimeElement,
    text: RuntimeText,

    /// Recursively free allocated memory for the node
    pub fn deinit(self: *RuntimeNode, allocator: std.mem.Allocator) void {
        switch (self.*) {
            .element => |*element| element.deinit(allocator),
            .text => |*text| text.deinit(allocator),
        }
    }
};

/// Runtime document root container
/// 
/// Represents the complete runtime document with owned nodes.
/// This is the main structure used by layout and rendering systems.
pub const RuntimeDocument = struct {
    nodes: []RuntimeNode,

    /// Recursively free allocated memory for the document
    pub fn deinit(self: *RuntimeDocument, allocator: std.mem.Allocator) void {
        for (self.nodes) |*node| {
            node.deinit(allocator);
        }
        if (self.nodes.len > 0) allocator.free(self.nodes);
        self.* = .{ .nodes = &.{} };
    }
};

/// Build a runtime document from AST with style resolution
/// 
/// This is the main entry point for converting parsed AST structures
/// into runtime documents with resolved styles.
/// 
/// # Parameters
/// - allocator: Memory allocator for all runtime structures
/// - document: Parsed AST document to convert
/// - stylesheet: Optional ZSS stylesheet for style resolution
/// 
/// # Returns
/// Complete runtime document with owned data and resolved styles
/// 
/// # Errors
/// - OutOfMemory: If allocation fails during building
/// 
/// # Process
/// 1. Allocate runtime nodes array
/// 2. Convert each AST node to runtime node
/// 3. Resolve styles for each element
/// 4. Handle errors with proper cleanup
pub fn buildDocument(
    allocator: std.mem.Allocator,
    document: ast.Document,
    stylesheet: ?*const ast.StyleSheet,
) !RuntimeDocument {
    const nodes = try allocator.alloc(RuntimeNode, document.nodes.len);
    var built_count: usize = 0;
    errdefer {
        // Clean up partially built nodes on error
        for (nodes[0..built_count]) |*node| {
            node.deinit(allocator);
        }
        allocator.free(nodes);
    }

    // Convert each AST node to runtime node
    for (document.nodes, 0..) |node, index| {
        nodes[index] = try buildNode(allocator, node, stylesheet);
        built_count = index + 1;
    }

    return .{ .nodes = nodes };
}

/// Build a runtime node from an AST node
/// 
/// Dispatches to the appropriate builder based on node type.
/// 
/// # Parameters
/// - allocator: Memory allocator for runtime structures
/// - node: AST node to convert
/// - stylesheet: Optional stylesheet for style resolution
/// 
/// # Returns
/// Runtime node with owned data
fn buildNode(
    allocator: std.mem.Allocator,
    node: ast.Node,
    stylesheet: ?*const ast.StyleSheet,
) std.mem.Allocator.Error!RuntimeNode {
    return switch (node) {
        .text => |text| .{ .text = .{ .content = try allocator.dupe(u8, text.content) } },
        .element => |element| .{ .element = try buildElement(allocator, element, stylesheet) },
    };
}

/// Build a runtime element from an AST element with style resolution
/// 
/// Converts an AST element to a runtime element with:
/// - Owned name and attributes
/// - Resolved style from ZSS and utility classes
/// - Converted children nodes
/// 
/// # Parameters
/// - allocator: Memory allocator for runtime structures
/// - element: AST element to convert
/// - stylesheet: Optional stylesheet for style resolution
/// 
/// # Returns
/// Runtime element with resolved style and owned data
fn buildElement(
    allocator: std.mem.Allocator,
    element: ast.Element,
    stylesheet: ?*const ast.StyleSheet,
) std.mem.Allocator.Error!RuntimeElement {
    // Build runtime attributes
    const attributes = try allocator.alloc(RuntimeAttribute, element.attributes.len);
    var built_attribute_count: usize = 0;
    errdefer {
        for (attributes[0..built_attribute_count]) |*attribute| {
            attribute.deinit(allocator);
        }
        allocator.free(attributes);
    }
    for (element.attributes, 0..) |attribute, index| {
        attributes[index] = .{
            .name = try allocator.dupe(u8, attribute.name),
            .value = try allocator.dupe(u8, attribute.value),
        };
        built_attribute_count = index + 1;
    }

    // Build runtime children
    const children = try allocator.alloc(RuntimeNode, element.children.len);
    var built_child_count: usize = 0;
    errdefer {
        for (children[0..built_child_count]) |*child| {
            child.deinit(allocator);
        }
        allocator.free(children);
    }
    for (element.children, 0..) |child, index| {
        children[index] = try buildNode(allocator, child, stylesheet);
        built_child_count = index + 1;
    }

    return .{
        .name = try allocator.dupe(u8, element.name),
        .attributes = attributes,
        .style = resolver.resolveElementStyle(element, stylesheet),
        .children = children,
        .self_closing = element.self_closing,
    };
}

test "runtime document builds owned tree with resolved style" {
    const allocator = std.testing.allocator;
    const diagnostics = @import("diagnostics.zig");
    const zml = @import("parser/zml.zig");

    var diagnostic: ?diagnostics.Diagnostic = null;
    var document = try zml.parse(
        allocator,
        "<div class=\"flex gap-4 bg-zinc-900\"><span>Hello</span></div>",
        &diagnostic,
    );
    defer document.deinit(allocator);

    var runtime_document = try buildDocument(allocator, document, null);
    defer runtime_document.deinit(allocator);

    try std.testing.expect(diagnostic == null);
    try std.testing.expectEqual(@as(usize, 1), runtime_document.nodes.len);
    const root = runtime_document.nodes[0].element;
    try std.testing.expectEqualStrings("div", root.name);
    try std.testing.expectEqual(generated.GeneratedDisplay.flex, root.style.display.?);
    try std.testing.expectEqual(@as(f32, 16), root.style.gap.?);
}
