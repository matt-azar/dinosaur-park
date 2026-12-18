//! Check actual labels submitted by the HUD, including truncation. This
//! reads the same glyph quads as the renderer. It does not test occlusion,
//! blending, clipping against another layer or the final GPU image.
const std = @import("std");
const t = std.testing;
const Mesh = @import("../presentation/rendering/mesh.zig").Mesh;
const Vertex = @import("../presentation/rendering/types.zig").Vertex;
const font = @import("../ui/font.zig");

// Match atlas coordinates and relative glyph positions. Moving a label or
// changing its font size is fine. Blank space inside the text matters and
// consecutive labels on different rows cannot form a match together.
fn matches(actual: []const Vertex, sample: []const Vertex) bool {
    if (sample.len == 0 or sample.len > actual.len) return false;
    outer: for (actual[0 .. actual.len - sample.len + 1], 0..) |first, i| {
        if (first.color[3] != -1 or !std.meta.eql(first.normal, sample[0].normal)) continue;
        const line = actual[i..][0..sample.len];
        const sx = (line[1].pos[0] - first.pos[0]) / (sample[1].pos[0] - sample[0].pos[0]);
        const sy = (line[2].pos[1] - first.pos[1]) / (sample[2].pos[1] - sample[0].pos[1]);
        for (sample, line) |glyph, v| {
            if (!std.meta.eql(glyph.normal, v.normal)) continue :outer;
            const dx = sx * (glyph.pos[0] - sample[0].pos[0]);
            const dy = sy * (glyph.pos[1] - sample[0].pos[1]);
            if (@abs(v.pos[0] - first.pos[0] - dx) > 0.0001 or @abs(v.pos[1] - first.pos[1] - dy) > 0.0001) continue :outer;
        }
        return true;
    }
    return false;
}

/// Substring within one rendered line. Leading and trailing spaces have
/// no glyph, so only the spaces between printed characters count.
pub fn has(mesh: *const Mesh, text: []const u8) !bool {
    var sample = Mesh.init(t.allocator);
    defer sample.deinit();
    for ([_]font.Face{ .body, .sans, .heading, .serif }) |face| {
        sample.clear();
        try font.draw(&sample, 1024, 768, 0, 0, text, 0, 16, face);
        if (matches(mesh.vertices.items, sample.vertices.items)) return true;
    }
    return false;
}

pub fn expectText(mesh: *const Mesh, text: []const u8) !void {
    if (try has(mesh, text)) return;
    std.debug.print("Expected HUD line containing \"{s}\"\n", .{text});
    return error.MissingHudLabel;
}

test "HUD text: a substring can change size and face, but never consume the next line or lose a space" {
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]font.Face{ .body, .sans, .heading, .serif }) |face| {
        mesh.clear();
        try font.draw(&mesh, 1280, 900, 27, 14, "Mother  Hazel", 0x112233, 10.5, face);
        try font.draw(&mesh, 1280, 900, 27, 48, "Oak", 0, 10.5, face);
        try expectText(&mesh, "Hazel");
        try expectText(&mesh, "Mother  Hazel");
        try t.expect(!try has(&mesh, "Mother Hazel"));
        try t.expect(!try has(&mesh, "HazelOak"));
        try t.expect(!try has(&mesh, "Hazelnut"));
    }
}
