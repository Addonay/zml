const std = @import("std");

pub const Diagnostic = struct {
    message: []const u8,
    offset: usize,
    line: usize,
    column: usize,

    pub fn init(source: []const u8, offset: usize, message: []const u8) Diagnostic {
        var line: usize = 1;
        var column: usize = 1;
        var index: usize = 0;
        const bounded_offset = @min(offset, source.len);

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


test "diagnostic line and column" {
    const diagnostic = Diagnostic.init("a\nxyz", 3, "problem");
    try std.testing.expectEqual(@as(usize, 2), diagnostic.line);
    try std.testing.expectEqual(@as(usize, 2), diagnostic.column);
}
