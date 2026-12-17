//! Text entry for the park's single-line fields. The last code point
//! always fits in full, including pasted Latin names with accents.
const std = @import("std");

pub fn insert(field: anytype, text: []const u8) void {
    if (!std.unicode.utf8ValidateSlice(text)) return;
    var pos: usize = 0;
    while (pos < text.len) {
        const n = std.unicode.utf8ByteSequenceLength(text[pos]) catch return;
        if (text[pos] >= 32 and text[pos] != 127) {
            if (@hasField(@TypeOf(field.*), "all_selected") and field.all_selected) {
                field.used = 0;
                field.all_selected = false;
            }
            if (field.used + n > field.buffer.len) break;
            if (@hasDecl(@TypeOf(field.*), "character_limit")) {
                const count = std.unicode.utf8CountCodepoints(field.buffer[0..field.used]) catch return;
                if (count >= @TypeOf(field.*).character_limit) break;
            }
            @memcpy(field.buffer[field.used..][0..n], text[pos..][0..n]);
            field.used += n;
        }
        pos += n;
    }
}

pub fn backspace(field: anytype) void {
    if (@hasField(@TypeOf(field.*), "all_selected") and field.all_selected) {
        field.used = 0;
        field.all_selected = false;
    }
    if (field.used == 0) return;
    field.used -= 1;
    while (field.used > 0 and field.buffer[field.used] & 0xc0 == 0x80) field.used -= 1;
}
