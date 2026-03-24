//! ZML/ZSS Compiler Pipeline
//!
//! This module implements the core compilation pipeline that connects parsing, style resolution,
//! component imports, and code generation. It provides multiple compilation modes for different
//! use cases: code generation, runtime document building, and headless preview generation.
//!
//! ## Compilation Pipeline
//! 1. Parse ZML source into AST (with optional inline styles)
//! 2. Parse external ZSS stylesheet (if provided)
//! 3. Merge inline and external styles
//! 4. Resolve component imports (path-based compilation only)
//! 5. Generate output based on compilation mode:
//!    - Code generation: Emit Zig source code
//!    - Runtime: Build runtime document for rendering
//!    - Preview: Generate headless preview with layout and rendering
//!
//! ## Compilation Modes
//! - **Source-based**: Works with in-memory source strings (used by tests and CLI emit-zig)
//! - **Path-based**: Loads from filesystem with import resolution (used by CLI build/preview)
//! 
//! ## Import Resolution
//! - Recursive component import loading with cyclic detection
//! - Inline style merging from imported components
//! - Component expansion at compile time
//! - Filesystem-based path resolution
//!
//! ## Error Handling
//! - Detailed diagnostics for parsing and compilation errors
//! - Proper cleanup of allocated resources on failure
//! - Distinct error types for different failure modes
//!
//! ## Memory Management
//! - Explicit cleanup with deinit methods
//! - Proper error handling with errdefer
//! - Source buffer tracking for path-based compilation
//!
//! ## TODOs and Future Enhancements
//! - Add support for hot reloading and incremental compilation
//! - Consider adding compilation cache for better performance
//! - Add support for conditional compilation and feature flags
//! - Consider adding plugin system for custom compilation steps
//! - Add support for external component libraries and package management
//! - Consider adding optimization passes for generated code

const std = @import("std");
const Io = std.Io;
const ast = @import("ast.zig");
const codegen = @import("codegen.zig");
const diagnostics = @import("diagnostics.zig");
const layout = @import("layout.zig");
const platform = @import("platform.zig");
const zml = @import("parser/zml.zig");
const render = @import("render.zig");
const runtime = @import("runtime.zig");
const zss = @import("parser/zss.zig");

/// Compilation error types
/// - ZmlParseFailed: ZML syntax errors or validation failures
/// - ZssParseFailed: ZSS syntax errors or validation failures  
/// - ImportResolveFailed: Component import resolution failures
/// - OutOfMemory: Memory allocation failures
pub const CompileError = error{ ZmlParseFailed, ZssParseFailed, ImportResolveFailed, OutOfMemory };

/// Container for parsed ZML and ZSS sources
/// Used by source-based compilation functions that work with in-memory strings
const ParsedSources = struct {
    document: ast.Document,
    stylesheet: ?ast.StyleSheet,

    /// Clean up allocated memory for parsed sources
    fn deinit(self: *ParsedSources, allocator: std.mem.Allocator) void {
        self.document.deinit(allocator);
        if (self.stylesheet) |*sheet| sheet.deinit(allocator);
        self.* = undefined;
    }
};

/// Container for parsed sources with file system buffer tracking
/// Used by path-based compilation to track and clean up file buffers
const ResolvedPathSources = struct {
    document: ast.Document,
    stylesheet: ?ast.StyleSheet,
    source_buffers: [][]u8,

    /// Clean up allocated memory including file buffers
    fn deinit(self: *ResolvedPathSources, allocator: std.mem.Allocator) void {
        self.document.deinit(allocator);
        if (self.stylesheet) |*sheet| sheet.deinit(allocator);
        // Clean up all file buffers that were allocated during import resolution
        for (self.source_buffers) |buffer| {
            allocator.free(buffer);
        }
        if (self.source_buffers.len > 0) allocator.free(self.source_buffers);
        self.* = undefined;
    }
};

/// Container for a resolved component import
/// Used during import resolution to track component aliases and their parsed documents
const ResolvedImport = struct {
    alias: []const u8,
    document: ast.Document,
};

/// Generate Zig source code from ZML and ZSS sources (source-based compilation)
/// 
/// This function provides the simplest compilation path: parsing ZML/ZSS strings
/// and emitting Zig code. It does NOT handle component imports - use the path-based
/// functions for import resolution.
/// 
/// # Parameters
/// - allocator: Memory allocator for all compilation artifacts
/// - zml_source: Raw ZML source code (may contain inline script/style blocks)
/// - zss_source: Optional external ZSS stylesheet (null if none)
/// - zml_diagnostic: Output for ZML parsing errors
/// - zss_diagnostic: Output for ZSS parsing errors
/// 
/// # Returns
/// - Generated Zig source code as allocated string
/// 
/// # Usage
/// Used by CLI `emit-zig` command and test cases
/// 
/// # Limitations
/// - Does not resolve component imports
/// - Works only with in-memory source strings
/// - No filesystem access
pub fn emitFromSources(
    allocator: std.mem.Allocator,
    zml_source: []const u8,
    zss_source: ?[]const u8,
    zml_diagnostic: *?diagnostics.Diagnostic,
    zss_diagnostic: *?diagnostics.Diagnostic,
) CompileError![]u8 {
    var parsed = try parseSources(allocator, zml_source, zss_source, zml_diagnostic, zss_diagnostic);
    defer parsed.deinit(allocator);

    return codegen.emitDocument(
        allocator,
        parsed.document,
        if (parsed.stylesheet) |*sheet| sheet else null,
    ) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
}

/// Build a runtime document from ZML and ZSS sources (source-based compilation)
/// 
/// Creates a runtime-ready document structure that can be used for rendering
/// and layout calculations. This is the foundation for preview generation.
/// 
/// # Parameters
/// - allocator: Memory allocator for runtime structures
/// - zml_source: Raw ZML source code
/// - zss_source: Optional external ZSS stylesheet
/// - zml_diagnostic: Output for ZML parsing errors
/// - zss_diagnostic: Output for ZSS parsing errors
/// 
/// # Returns
/// - Runtime document ready for layout and rendering
/// 
/// # Usage
/// Used by preview generation and runtime testing
/// 
/// # Limitations
/// - Does not resolve component imports
/// - Works only with in-memory source strings
pub fn buildRuntimeDocumentFromSources(
    allocator: std.mem.Allocator,
    zml_source: []const u8,
    zss_source: ?[]const u8,
    zml_diagnostic: *?diagnostics.Diagnostic,
    zss_diagnostic: *?diagnostics.Diagnostic,
) CompileError!runtime.RuntimeDocument {
    var parsed = try parseSources(allocator, zml_source, zss_source, zml_diagnostic, zss_diagnostic);
    defer parsed.deinit(allocator);

    return runtime.buildDocument(
        allocator,
        parsed.document,
        if (parsed.stylesheet) |*sheet| sheet else null,
    ) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
}

/// Generate a headless preview from ZML and ZSS sources (source-based compilation)
/// 
/// Creates a complete preview including layout calculation and rendering output.
/// This is the most comprehensive compilation mode that produces a visual representation.
/// 
/// # Parameters
/// - allocator: Memory allocator for all preview artifacts
/// - zml_source: Raw ZML source code
/// - zss_source: Optional external ZSS stylesheet
/// - viewport: Size constraints for layout calculation
/// - zml_diagnostic: Output for ZML parsing errors
/// - zss_diagnostic: Output for ZSS parsing errors
/// 
/// # Returns
/// - Formatted preview output as allocated string
/// 
/// # Usage
/// Used by CLI `preview` command for headless rendering
/// 
/// # Limitations
/// - Does not resolve component imports
/// - Works only with in-memory source strings
/// - Preview format is currently text-based (could be extended to other formats)
pub fn buildHeadlessPreviewFromSources(
    allocator: std.mem.Allocator,
    zml_source: []const u8,
    zss_source: ?[]const u8,
    viewport: layout.Size,
    zml_diagnostic: *?diagnostics.Diagnostic,
    zss_diagnostic: *?diagnostics.Diagnostic,
) CompileError![]u8 {
    var runtime_document = try buildRuntimeDocumentFromSources(
        allocator,
        zml_source,
        zss_source,
        zml_diagnostic,
        zss_diagnostic,
    );
    defer runtime_document.deinit(allocator);

    var layout_document = layout.computeDocumentLayout(allocator, runtime_document, viewport) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
    defer layout_document.deinit(allocator);

    var display_list = render.buildDisplayList(allocator, layout_document) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
    defer display_list.deinit(allocator);

    return platform.formatHeadlessPreview(allocator, layout_document, display_list) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
}

pub fn emitFromPath(
    allocator: std.mem.Allocator,
    io: Io,
    input_path: []const u8,
    zss_path: ?[]const u8,
    zml_diagnostic: *?diagnostics.Diagnostic,
    zss_diagnostic: *?diagnostics.Diagnostic,
) CompileError![]u8 {
    var parsed = try parsePath(allocator, io, input_path, zss_path, zml_diagnostic, zss_diagnostic);
    defer parsed.deinit(allocator);

    return codegen.emitDocument(
        allocator,
        parsed.document,
        if (parsed.stylesheet) |*sheet| sheet else null,
    ) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
}

pub fn buildRuntimeDocumentFromPath(
    allocator: std.mem.Allocator,
    io: Io,
    input_path: []const u8,
    zss_path: ?[]const u8,
    zml_diagnostic: *?diagnostics.Diagnostic,
    zss_diagnostic: *?diagnostics.Diagnostic,
) CompileError!runtime.RuntimeDocument {
    var parsed = try parsePath(allocator, io, input_path, zss_path, zml_diagnostic, zss_diagnostic);
    defer parsed.deinit(allocator);

    return runtime.buildDocument(
        allocator,
        parsed.document,
        if (parsed.stylesheet) |*sheet| sheet else null,
    ) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
}

pub fn buildHeadlessPreviewFromPath(
    allocator: std.mem.Allocator,
    io: Io,
    input_path: []const u8,
    zss_path: ?[]const u8,
    viewport: layout.Size,
    zml_diagnostic: *?diagnostics.Diagnostic,
    zss_diagnostic: *?diagnostics.Diagnostic,
) CompileError![]u8 {
    var runtime_document = try buildRuntimeDocumentFromPath(
        allocator,
        io,
        input_path,
        zss_path,
        zml_diagnostic,
        zss_diagnostic,
    );
    defer runtime_document.deinit(allocator);

    var layout_document = layout.computeDocumentLayout(allocator, runtime_document, viewport) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
    defer layout_document.deinit(allocator);

    var display_list = render.buildDisplayList(allocator, layout_document) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
    defer display_list.deinit(allocator);

    return platform.formatHeadlessPreview(allocator, layout_document, display_list) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
}

fn parseSources(
    allocator: std.mem.Allocator,
    zml_source: []const u8,
    zss_source: ?[]const u8,
    zml_diagnostic: *?diagnostics.Diagnostic,
    zss_diagnostic: *?diagnostics.Diagnostic,
) CompileError!ParsedSources {
    zml_diagnostic.* = null;
    zss_diagnostic.* = null;

    var document = zml.parse(allocator, zml_source, zml_diagnostic) catch |err| switch (err) {
        error.ParseFailed => return error.ZmlParseFailed,
        error.OutOfMemory => return error.OutOfMemory,
    };
    errdefer document.deinit(allocator);

    if (document.script) |script_block| {
        if (!std.mem.eql(u8, script_block.lang, "zig")) {
            zml_diagnostic.* = diagnostics.Diagnostic.init(zml_source, 0, "top-level <script> blocks must use lang=\"zig\"");
            return error.ZmlParseFailed;
        }
    }

    var inline_stylesheet: ?ast.StyleSheet = null;
    errdefer if (inline_stylesheet) |*sheet| sheet.deinit(allocator);

    if (document.style) |style_block| {
        if (!std.mem.eql(u8, style_block.lang, "zss")) {
            zss_diagnostic.* = diagnostics.Diagnostic.init(zml_source, 0, "top-level <style> blocks must use lang=\"zss\"");
            return error.ZssParseFailed;
        }

        inline_stylesheet = zss.parse(allocator, style_block.content, zss_diagnostic) catch |err| switch (err) {
            error.ParseFailed => return error.ZssParseFailed,
            error.OutOfMemory => return error.OutOfMemory,
        };
    }

    var external_stylesheet: ?ast.StyleSheet = null;
    errdefer if (external_stylesheet) |*sheet| sheet.deinit(allocator);

    if (zss_source) |source| {
        external_stylesheet = zss.parse(allocator, source, zss_diagnostic) catch |err| switch (err) {
            error.ParseFailed => return error.ZssParseFailed,
            error.OutOfMemory => return error.OutOfMemory,
        };
    }

    var stylesheet_storage: ?ast.StyleSheet = null;
    errdefer if (stylesheet_storage) |*sheet| sheet.deinit(allocator);

    if (inline_stylesheet != null or external_stylesheet != null) {
        stylesheet_storage = try mergeStyleSheets(allocator, inline_stylesheet, external_stylesheet);
    }

    if (inline_stylesheet) |*sheet| sheet.deinit(allocator);
    if (external_stylesheet) |*sheet| sheet.deinit(allocator);

    return .{
        .document = document,
        .stylesheet = stylesheet_storage,
    };
}

fn mergeStyleSheets(
    allocator: std.mem.Allocator,
    inline_stylesheet: ?ast.StyleSheet,
    external_stylesheet: ?ast.StyleSheet,
) std.mem.Allocator.Error!ast.StyleSheet {
    const inline_rules = if (inline_stylesheet) |sheet| sheet.rules else &.{};
    const external_rules = if (external_stylesheet) |sheet| sheet.rules else &.{};
    const total_rules = inline_rules.len + external_rules.len;
    const rules = try allocator.alloc(ast.Rule, total_rules);

    var index: usize = 0;
    for (inline_rules) |rule| {
        rules[index] = try cloneRule(allocator, rule);
        index += 1;
    }
    for (external_rules) |rule| {
        rules[index] = try cloneRule(allocator, rule);
        index += 1;
    }

    return .{ .rules = rules };
}

fn cloneRule(allocator: std.mem.Allocator, rule: ast.Rule) std.mem.Allocator.Error!ast.Rule {
    const declarations = try allocator.alloc(ast.Declaration, rule.declarations.len);
    for (rule.declarations, 0..) |declaration, index| {
        declarations[index] = declaration;
    }
    return .{
        .selector = rule.selector,
        .declarations = declarations,
    };
}

fn parsePath(
    allocator: std.mem.Allocator,
    io: Io,
    input_path: []const u8,
    zss_path: ?[]const u8,
    zml_diagnostic: *?diagnostics.Diagnostic,
    zss_diagnostic: *?diagnostics.Diagnostic,
) CompileError!ResolvedPathSources {
    var source_buffers: std.ArrayList([]u8) = .empty;
    errdefer {
        for (source_buffers.items) |buffer| {
            allocator.free(buffer);
        }
        source_buffers.deinit(allocator);
    }

    var import_stack: std.ArrayList([]u8) = .empty;
    defer import_stack.deinit(allocator);

    var parsed = try loadComponent(
        allocator,
        io,
        &source_buffers,
        &import_stack,
        input_path,
        zss_path,
        zml_diagnostic,
        zss_diagnostic,
    );
    errdefer parsed.deinit(allocator);

    const result: ResolvedPathSources = .{
        .document = parsed.document,
        .stylesheet = parsed.stylesheet,
        .source_buffers = if (source_buffers.items.len == 0) &.{} else try source_buffers.toOwnedSlice(allocator),
    };
    parsed.document = .{ .nodes = &.{}, .script = null, .style = null, .imports = &.{} };
    parsed.stylesheet = null;

    return result;
}

fn loadComponent(
    allocator: std.mem.Allocator,
    io: Io,
    source_buffers: *std.ArrayList([]u8),
    import_stack: *std.ArrayList([]u8),
    component_path: []const u8,
    explicit_zss_path: ?[]const u8,
    zml_diagnostic: *?diagnostics.Diagnostic,
    zss_diagnostic: *?diagnostics.Diagnostic,
) CompileError!ParsedSources {
    if (containsPath(import_stack.items, component_path)) {
        zml_diagnostic.* = diagnostics.Diagnostic.init("", 0, "cyclic component import detected");
        return error.ImportResolveFailed;
    }

    const owned_path = allocator.dupe(u8, component_path) catch return error.OutOfMemory;
    import_stack.append(allocator, owned_path) catch {
        allocator.free(owned_path);
        return error.OutOfMemory;
    };
    defer allocator.free(import_stack.pop() orelse unreachable);

    const zml_source = try readTrackedFile(allocator, io, source_buffers, component_path, zml_diagnostic, "failed to read component source");

    var detected_zss_path: ?[]u8 = null;
    defer if (detected_zss_path) |path| allocator.free(path);
    if (explicit_zss_path == null) {
        detected_zss_path = try detectStylesheetPath(allocator, io, component_path);
    }

    var external_zss_source: ?[]const u8 = null;
    const final_zss_path = explicit_zss_path orelse detected_zss_path;
    if (final_zss_path) |path| {
        external_zss_source = try readTrackedFile(allocator, io, source_buffers, path, zss_diagnostic, "failed to read stylesheet source");
    }

    var parsed = try parseSources(allocator, zml_source, external_zss_source, zml_diagnostic, zss_diagnostic);
    errdefer parsed.deinit(allocator);

    var resolved_imports: std.ArrayList(ResolvedImport) = .empty;
    defer {
        for (resolved_imports.items) |*resolved_import| {
            resolved_import.document.deinit(allocator);
        }
        resolved_imports.deinit(allocator);
    }

    var aggregated_rules: std.ArrayList(ast.Rule) = .empty;
    errdefer {
        for (aggregated_rules.items) |rule| {
            if (rule.declarations.len > 0) allocator.free(rule.declarations);
        }
        aggregated_rules.deinit(allocator);
    }

    for (parsed.document.imports) |import_spec| {
        const resolved_path = resolveImportPath(allocator, component_path, import_spec.src) catch return error.OutOfMemory;
        defer allocator.free(resolved_path);

        var imported = try loadComponent(
            allocator,
            io,
            source_buffers,
            import_stack,
            resolved_path,
            null,
            zml_diagnostic,
            zss_diagnostic,
        );

        if (imported.stylesheet) |sheet| {
            try appendStyleSheetRules(allocator, &aggregated_rules, sheet);
        }

        resolved_imports.append(allocator, .{
            .alias = import_spec.alias,
            .document = imported.document,
        }) catch {
            imported.deinit(allocator);
            return error.OutOfMemory;
        };
        imported.document = .{ .nodes = &.{}, .script = null, .style = null, .imports = &.{} };
        if (imported.stylesheet) |*sheet| sheet.deinit(allocator);
    }

    if (parsed.stylesheet) |sheet| {
        try appendStyleSheetRules(allocator, &aggregated_rules, sheet);
        if (parsed.stylesheet) |*owned_sheet| owned_sheet.deinit(allocator);
        parsed.stylesheet = null;
    }

    const preserved_script = parsed.document.script;
    const preserved_style = parsed.document.style;
    const expanded_nodes = try expandNodes(allocator, parsed.document.nodes, resolved_imports.items, zml_diagnostic);

    parsed.document.deinit(allocator);
    parsed.document = .{
        .nodes = expanded_nodes,
        .script = preserved_script,
        .style = preserved_style,
        .imports = &.{},
    };

    if (aggregated_rules.items.len > 0) {
        parsed.stylesheet = .{ .rules = try aggregated_rules.toOwnedSlice(allocator) };
    }

    return parsed;
}

fn readTrackedFile(
    allocator: std.mem.Allocator,
    io: Io,
    source_buffers: *std.ArrayList([]u8),
    path: []const u8,
    diagnostic: *?diagnostics.Diagnostic,
    failure_message: []const u8,
) CompileError![]const u8 {
    const buffer = std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .unlimited) catch {
        diagnostic.* = diagnostics.Diagnostic.init("", 0, failure_message);
        return error.ImportResolveFailed;
    };
    source_buffers.append(allocator, buffer) catch {
        allocator.free(buffer);
        return error.OutOfMemory;
    };
    return buffer;
}

fn detectStylesheetPath(allocator: std.mem.Allocator, io: Io, input_path: []const u8) std.mem.Allocator.Error!?[]u8 {
    const stem = std.fs.path.stem(input_path);
    if (std.fs.path.dirname(input_path)) |dir_name| {
        const sibling = try std.fmt.allocPrint(allocator, "{s}/{s}.zss", .{ dir_name, stem });
        if (fileExists(io, sibling)) return sibling;
        allocator.free(sibling);
    } else {
        const sibling = try std.fmt.allocPrint(allocator, "{s}.zss", .{stem});
        if (fileExists(io, sibling)) return sibling;
        allocator.free(sibling);
    }
    return null;
}

fn fileExists(io: Io, path: []const u8) bool {
    var file = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return false,
    };
    defer file.close(io);
    return true;
}

fn resolveImportPath(allocator: std.mem.Allocator, current_path: []const u8, import_src: []const u8) std.mem.Allocator.Error![]u8 {
    if (std.fs.path.isAbsolute(import_src)) {
        return try allocator.dupe(u8, import_src);
    }

    const base_dir = std.fs.path.dirname(current_path) orelse ".";
    return try std.fs.path.join(allocator, &.{ base_dir, import_src });
}

fn containsPath(paths: []const []const u8, target: []const u8) bool {
    for (paths) |path| {
        if (std.mem.eql(u8, path, target)) return true;
    }
    return false;
}

fn appendStyleSheetRules(
    allocator: std.mem.Allocator,
    target: *std.ArrayList(ast.Rule),
    stylesheet: ast.StyleSheet,
) CompileError!void {
    for (stylesheet.rules) |rule| {
        target.append(allocator, cloneRule(allocator, rule) catch return error.OutOfMemory) catch return error.OutOfMemory;
    }
}

fn expandNodes(
    allocator: std.mem.Allocator,
    nodes: []const ast.Node,
    imports: []const ResolvedImport,
    zml_diagnostic: *?diagnostics.Diagnostic,
) CompileError![]ast.Node {
    var expanded: std.ArrayList(ast.Node) = .empty;
    errdefer {
        for (expanded.items) |*node| {
            node.deinit(allocator);
        }
        expanded.deinit(allocator);
    }

    for (nodes) |node| {
        try appendExpandedNode(allocator, &expanded, node, imports, zml_diagnostic);
    }

    return if (expanded.items.len == 0)
        &.{}
    else
        expanded.toOwnedSlice(allocator) catch return error.OutOfMemory;
}

fn appendExpandedNode(
    allocator: std.mem.Allocator,
    expanded: *std.ArrayList(ast.Node),
    node: ast.Node,
    imports: []const ResolvedImport,
    zml_diagnostic: *?diagnostics.Diagnostic,
) CompileError!void {
    switch (node) {
        .text => |text| {
            expanded.append(allocator, .{ .text = .{ .content = text.content } }) catch return error.OutOfMemory;
        },
        .element => |element| {
            if (findResolvedImport(imports, element.name)) |resolved_import| {
                if (element.attributes.len > 0 or element.children.len > 0) {
                    zml_diagnostic.* = diagnostics.Diagnostic.init("", 0, "component invocations do not support attributes or children yet");
                    return error.ImportResolveFailed;
                }
                for (resolved_import.document.nodes) |imported_node| {
                    try appendClonedNode(allocator, expanded, imported_node);
                }
                return;
            }

            const attributes = try cloneAttributes(allocator, element.attributes);
            errdefer if (attributes.len > 0) allocator.free(attributes);

            const children = try expandNodes(allocator, element.children, imports, zml_diagnostic);
            errdefer {
                for (children) |*child| {
                    child.deinit(allocator);
                }
                if (children.len > 0) allocator.free(children);
            }

            expanded.append(allocator, .{ .element = .{
                .name = element.name,
                .attributes = attributes,
                .children = children,
                .self_closing = element.self_closing,
            } }) catch return error.OutOfMemory;
        },
    }
}

fn appendClonedNode(
    allocator: std.mem.Allocator,
    expanded: *std.ArrayList(ast.Node),
    node: ast.Node,
) CompileError!void {
    switch (node) {
        .text => |text| {
            expanded.append(allocator, .{ .text = .{ .content = text.content } }) catch return error.OutOfMemory;
        },
        .element => |element| {
            const attributes = try cloneAttributes(allocator, element.attributes);
            errdefer if (attributes.len > 0) allocator.free(attributes);

            const children = try cloneNodes(allocator, element.children);
            errdefer {
                for (children) |*child| {
                    child.deinit(allocator);
                }
                if (children.len > 0) allocator.free(children);
            }

            expanded.append(allocator, .{ .element = .{
                .name = element.name,
                .attributes = attributes,
                .children = children,
                .self_closing = element.self_closing,
            } }) catch return error.OutOfMemory;
        },
    }
}

fn cloneNodes(allocator: std.mem.Allocator, nodes: []const ast.Node) CompileError![]ast.Node {
    var cloned: std.ArrayList(ast.Node) = .empty;
    errdefer {
        for (cloned.items) |*node| {
            node.deinit(allocator);
        }
        cloned.deinit(allocator);
    }

    for (nodes) |node| {
        try appendClonedNode(allocator, &cloned, node);
    }

    return if (cloned.items.len == 0)
        &.{}
    else
        cloned.toOwnedSlice(allocator) catch return error.OutOfMemory;
}

fn cloneAttributes(allocator: std.mem.Allocator, attributes: []const ast.Attribute) CompileError![]ast.Attribute {
    if (attributes.len == 0) return &.{};
    const cloned = allocator.alloc(ast.Attribute, attributes.len) catch return error.OutOfMemory;
    for (attributes, 0..) |attribute, index| {
        cloned[index] = attribute;
    }
    return cloned;
}

fn findResolvedImport(imports: []const ResolvedImport, name: []const u8) ?ResolvedImport {
    for (imports) |resolved_import| {
        if (std.mem.eql(u8, resolved_import.alias, name)) return resolved_import;
    }
    return null;
}
