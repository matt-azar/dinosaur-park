//! UTF-8 navigation shared by the Data editor's caret and visible lines.
//! Offsets are byte positions, columns count full code points.
const std = @import("std");
const Text = []const u8;
pub const page_lines = 14;

pub fn start(bytes: Text, cursor: usize) usize {
    const n = std.mem.findScalarLast(u8, bytes[0..cursor], '\n') orelse return 0;
    return n + 1;
}
pub fn end(bytes: Text, cursor: usize) usize {
    return cursor + (std.mem.findScalar(u8, bytes[cursor..], '\n') orelse return bytes.len - cursor);
}
pub fn advance(bytes: Text, cursor: usize) usize {
    if (cursor >= bytes.len) return bytes.len;
    return cursor + (std.unicode.utf8ByteSequenceLength(bytes[cursor]) catch 1);
}
pub fn row(bytes: Text, cursor: usize) usize {
    return std.mem.countScalar(u8, bytes[0..cursor], '\n');
}
pub fn vertical(bytes: Text, cursor: usize, down: bool, count: usize) usize {
    var line = start(bytes, cursor);
    const column = std.unicode.utf8CountCodepoints(bytes[line..cursor]) catch 0;
    for (0..count) |_| {
        if (down) {
            const last = end(bytes, line);
            if (last == bytes.len) break;
            line = last + 1;
        } else {
            if (line == 0) break;
            line = start(bytes, line - 1);
        }
    }
    var target = line;
    const last = end(bytes, line);
    for (0..column) |_| {
        if (target == last) break;
        target = advance(bytes, target);
    }
    return target;
}
pub fn first(bytes: Text, cursor: usize) usize {
    const line = row(bytes, cursor);
    const count = row(bytes, bytes.len) + 1;
    return @min(line -| (page_lines / 2), count -| page_lines);
}
