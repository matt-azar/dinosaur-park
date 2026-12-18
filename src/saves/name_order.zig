//! 0.3.1 SaveSystem.free_name compares the lowercase forms of the titles.
//! Keep display text untouched. Lowercase one scalar at a time so a name
//! lookup does not allocate memory or depend on the machine's locale.
const std = @import("std");
const runs = @import("title_case.zig").runs;

pub fn lower(ch: u21) u21 {
    if (ch < 128) return std.ascii.toLower(@intCast(ch));
    var start: usize = 1; // run zero is ASCII
    var end: usize = runs.len;
    while (start < end) {
        const mid = start + (end - start) / 2;
        const first, const last, const step, const delta = runs[mid];
        if (ch < first) {
            end = mid;
        } else if (ch > last) {
            start = mid + 1;
        } else {
            return if (@mod(@as(i32, ch) - first, step) == 0) @intCast(@as(i32, ch) + delta) else ch;
        }
    }
    return ch;
}

pub fn order(a: []const u8, b: []const u8) std.math.Order {
    // All slot titles are validated while reading or creating their headers.
    var lhs = std.unicode.Utf8View.initUnchecked(a).iterator();
    var rhs = std.unicode.Utf8View.initUnchecked(b).iterator();
    while (lhs.nextCodepoint()) |left| {
        const right = rhs.nextCodepoint() orelse return .gt;
        if (left == right) continue;
        const result = std.math.order(lower(left), lower(right));
        if (result != .eq) return result;
    }
    return if (rhs.nextCodepoint() == null) .eq else .lt;
}

test "title order keeps accents, compares case and respects alternating uppercase ranges" {
    const t = std.testing;
    try t.expectEqual(.eq, order("RÍO / Öland 🦕", "río / öLAND 🦕"));
    try t.expectEqual(.eq, order("ĀŽΣЯİ", "āžσяi"));
    try t.expect(order("Rio", "Río") != .eq);
    try t.expectEqual(.lt, order("río", "RÍO 2"));
    try t.expectEqual(.gt, order("RÍO 2", "río"));
    try t.expect(order("Fern  Bay", "fern bay") != .eq);
}
