//! Collects what the interface drew (`src/ui/record.zig`) for the interface
//! comparison and writes it in the same JSON lines as tools/uidiff/record.gd
//! writes 0.3.1's: one element per line, window pixels.
const std = @import("std");
const record = @import("../ui/record.zig");
const Text = []const u8;

/// Capital height over em size of each `font.Face` as the atlas baked it
/// (`src/viewer/atlas.zig` caps at 48 px), and the font each face uses
/// (tools/standalone/art/hud.py), in tools/uidiff/record.gd's naming.
pub const faces = [_]struct { cap: f32, font: Text }{
    .{ .cap = 31.0 / 48.0, .font = "SourceSans3-600" },
    .{ .cap = 34.0 / 48.0, .font = "Fraunces-Italic-600" },
    .{ .cap = 31.0 / 48.0, .font = "SourceSans3-500" },
    .{ .cap = 34.0 / 48.0, .font = "Fraunces-Italic-600" },
};

pub const Recorder = struct {
    arena: std.mem.Allocator,
    list: std.ArrayList(record.Element) = .empty,
    failed: bool = false,
    sink: record.Sink = undefined,

    pub fn start(self: *Recorder) void {
        self.list = .empty;
        self.sink = .{ .context = self, .add = add };
        record.sink = &self.sink;
    }

    pub fn stop(_: *Recorder) void {
        record.sink = null;
    }

    fn add(context: *anyopaque, e: record.Element) void {
        const self: *Recorder = @ptrCast(@alignCast(context));
        var copy = e;
        copy.text = self.arena.dupe(u8, e.text) catch {
            self.failed = true;
            return;
        };
        self.list.append(self.arena, copy) catch {
            self.failed = true;
        };
    }

    /// One JSON line per element in window pixels (`scale` is `Ui.scale`).
    pub fn write(self: *const Recorder, out: *std.Io.Writer, view: Text, scale: f32) !void {
        for (self.list.items, 0..) |e, i| {
            try out.print("{{\"view\":\"{s}\",\"kind\":\"{s}\",\"src\":\"{s}\",\"z\":{d}", .{ view, kindName(e.kind), @tagName(e.kind), i + 1 });
            switch (e.kind) {
                .text => {
                    const face = faces[e.face];
                    // font.draw puts the capital's top at y, the baseline a capital below.
                    try out.print(",\"x\":{d:.2},\"base\":{d:.2},\"em\":{d:.2},\"w\":{d:.2},\"font\":\"{s}\",\"color\":\"#{x:0>6}\",\"cap\":{d:.2},\"text\":", .{
                        e.x * scale, (e.y + e.size) * scale, e.size / face.cap * scale, e.w * scale, face.font, e.rgb, e.size * scale,
                    });
                    try std.json.Stringify.encodeJsonString(e.text, .{}, out);
                },
                else => {
                    try out.print(",\"x\":{d:.2},\"y\":{d:.2},\"w\":{d:.2},\"h\":{d:.2}", .{ e.x * scale, e.y * scale, e.w * scale, e.h * scale });
                    switch (e.kind) {
                        .area => {
                            try out.writeAll(",\"action\":");
                            try std.json.Stringify.encodeJsonString(e.text, .{}, out);
                        },
                        .picture => {
                            try out.print(",\"tint\":\"#{x:0>6}\",\"texture\":", .{e.rgb});
                            try std.json.Stringify.encodeJsonString(e.text, .{}, out);
                        },
                        else => {
                            const border = e.kind == .rule;
                            try out.print(",\"{s}\":\"#{x:0>6}\",\"{s}\":{d:.3},\"radius\":{d:.2}", .{
                                if (border) "border_color" else "fill", e.rgb, if (border) "border_a" else "fill_a", e.alpha, e.radius * scale,
                            });
                        },
                    }
                },
            }
            try out.writeAll("}\n");
        }
    }
};

fn kindName(k: record.Kind) Text {
    return switch (k) {
        .plate => "plate",
        .box, .shade, .rect => "box",
        .rule => "rule",
        .text => "text",
        .picture => "icon",
        .area => "button",
    };
}
