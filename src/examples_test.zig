const std = @import("std");
const compiler = @import("compiler.zig");
const diagnostics = @import("diagnostics.zig");

const hello_world_zml =
    "<div class=\"flex flex-col gap-4 p-6 bg-zinc-900 rounded-xl\">\n" ++
    "  <span class=\"text-white text-2xl font-bold\">Hello from ZZAG</span>\n" ++
    "  <span class=\"text-zinc-300\">Parser-first native UI pipeline.</span>\n" ++
    "  <div class=\"rounded-lg bg-indigo-600 px-4 py-2\">\n" ++
    "    <span class=\"text-white font-medium\">Build once, render later.</span>\n" ++
    "  </div>\n" ++
    "</div>\n";

const todo_app_zml =
    "<div class=\"app-shell flex flex-col gap-4 p-6 bg-zinc-950\">\n" ++
    "  <div class=\"card flex flex-col gap-4\">\n" ++
    "    <span class=\"text-white text-2xl font-bold\">Todo App</span>\n" ++
    "    <span class=\"text-zinc-300\">Ship zzag 0.0.1</span>\n" ++
    "    <div class=\"input-row flex gap-2\">\n" ++
    "      <div class=\"input border border-zinc-700 rounded-lg px-4 py-2\">\n" ++
    "        <span class=\"text-zinc-300\">Write parser tests</span>\n" ++
    "      </div>\n" ++
    "      <button class=\"button bg-indigo-600 rounded-lg px-4 py-2\">\n" ++
    "        <span class=\"text-white font-medium\">Add</span>\n" ++
    "      </button>\n" ++
    "    </div>\n" ++
    "    <div class=\"list flex flex-col gap-2\">\n" ++
    "      <div class=\"todo-item\">\n" ++
    "        <span class=\"todo-text text-white\">Ship zzag 0.0.1</span>\n" ++
    "      </div>\n" ++
    "      <div class=\"todo-item todo-item--done\">\n" ++
    "        <span class=\"todo-text text-zinc-300\">Polish examples</span>\n" ++
    "      </div>\n" ++
    "    </div>\n" ++
    "  </div>\n" ++
    "</div>\n";

const todo_app_zss =
    ".app-shell { gap: 16; }\n" ++
    ".card { background: #18181b; border-radius: 12; padding: 16; }\n" ++
    ".input-row { flex-direction: row; }\n" ++
    ".todo-item { background: #27272a; border-radius: 12; padding: 12; }\n" ++
    ".todo-item--done { border-color: #3f3f46; border-width: 1; }\n";

const advanced_todo_app_zml =
    "<div class=\"dashboard flex flex-col gap-6 p-6 bg-zinc-950\">\n" ++
    "  <div class=\"hero flex flex-col gap-2\">\n" ++
    "    <span class=\"text-white text-3xl font-bold\">Advanced Todo App</span>\n" ++
    "    <span class=\"text-zinc-300\">Backlog</span>\n" ++
    "  </div>\n" ++
    "  <div class=\"columns flex gap-4\">\n" ++
    "    <div class=\"panel w-[320]\">\n" ++
    "      <span class=\"text-white font-semibold\">Backlog</span>\n" ++
    "      <div class=\"card border border-zinc-700 rounded-lg p-4\">\n" ++
    "        <span class=\"text-white\">Compiler pipeline</span>\n" ++
    "      </div>\n" ++
    "    </div>\n" ++
    "    <div class=\"panel w-[320]\">\n" ++
    "      <span class=\"text-white font-semibold\">In Progress</span>\n" ++
    "      <div class=\"card card--active rounded-lg p-4\">\n" ++
    "        <span class=\"text-white\">Dev mode</span>\n" ++
    "      </div>\n" ++
    "    </div>\n" ++
    "  </div>\n" ++
    "</div>\n";

const advanced_todo_app_zss =
    ".dashboard { gap: 24; }\n" ++
    ".columns { display: flex; flex-direction: row; gap: 16; }\n" ++
    ".panel { background: #18181b; border-radius: 12; padding: 16; }\n" ++
    ".card { background: #27272a; border-color: #3f3f46; border-width: 1; }\n" ++
    ".card--active { background: #4f46e5; }\n";

fn expectExampleCompiles(zml_source: []const u8, zss_source: ?[]const u8, expected_fragments: []const []const u8) !void {
    const allocator = std.testing.allocator;
    var zml_diagnostic: ?diagnostics.Diagnostic = null;
    var zss_diagnostic: ?diagnostics.Diagnostic = null;
    const emitted = try compiler.emitFromSources(
        allocator,
        zml_source,
        zss_source,
        &zml_diagnostic,
        &zss_diagnostic,
    );
    defer allocator.free(emitted);

    try std.testing.expect(zml_diagnostic == null);
    try std.testing.expect(zss_diagnostic == null);
    for (expected_fragments) |fragment| {
        try std.testing.expect(std.mem.indexOf(u8, emitted, fragment) != null);
    }
}


test "hello-world example emits utility styles" {
    try expectExampleCompiles(
        hello_world_zml,
        null,
        &.{ "GeneratedDocument", ".background_color = 0x18181bff", ".font_size = 24", "Hello from ZZAG" },
    );
}


test "todo-app example emits zss and utility styles" {
    try expectExampleCompiles(
        todo_app_zml,
        todo_app_zss,
        &.{ ".border_radius = 12", ".gap = 16", ".text_color = 0xffffffff", "Ship zzag 0.0.1" },
    );
}


test "advanced-todo-app example emits combined layout styles" {
    try expectExampleCompiles(
        advanced_todo_app_zml,
        advanced_todo_app_zss,
        &.{ ".display = .flex", ".flex_direction = .column", ".border_color = 0x3f3f46ff", "Backlog" },
    );
}
