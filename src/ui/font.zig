//! One shared, baked atlas for the HUD. Sizes are in capital heights.
//! Both measurement and drawing use the same fractional pen positions.
const std = @import("std");
const geo = @import("../presentation/rendering/mesh.zig");
const atlas = @import("../viewer/atlas.zig");
const pairs = @embedFile("../viewer/atlas.kern");
const record = @import("record.zig");
const ascii_count = 126 - 32 + 1;
const latin_count = 255 - 160 + 1;
const count = ascii_count + latin_count + atlas.extra.len;
pub const Face = enum { sans, serif, body, heading };

comptime {
    const faces = std.enums.values(Face).len;
    if (atlas.caps.len != faces or atlas.glyphs.len != faces * count)
        @compileError("HUD atlas needs one complete glyph table per face");
    if (pairs.len != faces * ascii_count * ascii_count)
        @compileError("HUD kerning table must cover every ASCII pair per face");
    if (atlas.title_letters.len != atlas.title_glyphs.len)
        @compileError("Title letters and glyphs must match");
}

fn index(c: u21) usize {
    if (c >= 32 and c <= 126) return c - 32;
    if (c >= 160 and c <= 255) return ascii_count + c - 160;
    for (atlas.extra, ascii_count + latin_count..) |code, i| if (c == code) return i;
    return '?' - 32;
}

pub fn advance(c: u8) f32 {
    return atlas.glyphs[index(c)][6] * (14.0 / 64.0 / atlas.caps[0]);
}

pub fn width(s: []const u8) f32 {
    return measure(s, 14, .sans);
}

const Run = struct {
    text: []const u8,
    face: usize,
    scale: f32,
    prev: usize = count,
    pen: f32 = 0,

    fn init(text: []const u8, size: f32, face: Face) Run {
        const f = @backingInt(face);
        return .{ .text = text, .face = f, .scale = size / atlas.caps[f] };
    }

    fn next(self: *Run) ?struct { offset: f32, glyph: [7]f32 } {
        if (self.text.len == 0) return null;
        const n = @min(self.text.len, std.unicode.utf8ByteSequenceLength(self.text[0]) catch 1);
        const i = index(std.unicode.utf8Decode(self.text[0..n]) catch '?');
        self.text = self.text[n..];
        if (i < ascii_count and self.prev < ascii_count) {
            const k: i8 = @bitCast(pairs[(self.face * ascii_count + self.prev) * ascii_count + i]);
            self.pen += @as(f32, @floatFromInt(k)) / 16;
        }
        const offset = self.pen;
        const glyph = atlas.glyphs[self.face * count + i];
        self.pen += glyph[6] / 64;
        self.prev = i;
        return .{ .offset = offset, .glyph = glyph };
    }
};

pub fn measure(text: []const u8, size: f32, face: Face) f32 {
    var run = Run.init(text, size, face);
    while (run.next()) |_| {}
    return run.pen * run.scale;
}

// Keep the requested cap height. The slice and its advance always end at
// the same glyph boundary, including kerning for the last pair.
pub const Prefix = struct { text: []const u8, width: f32 };

pub fn prefix(text: []const u8, room: f32, size: f32, face: Face) Prefix {
    var run = Run.init(text, size, face);
    var result = Prefix{ .text = "", .width = 0 };
    while (run.next()) |_| {
        const pixels = run.pen * run.scale;
        // Reserving an ellipsis subtracts separately rounded advances.
        if (pixels > room + 0.001) break;
        result = .{ .text = text[0 .. text.len - run.text.len], .width = pixels };
    }
    return result;
}

// Put the desktop artwork beside the live map below the museum icons.
pub const map_y = atlas.height + 8;
pub const max_cells = 1024;
pub const texture_height = map_y + max_cells;
pub const office_x = max_cells;
pub const office_y = map_y + 8;
pub const cards_y = office_y + 64 + 8;
pub const ranks_y = cards_y + 128 + 8;
pub const pinball_y = ranks_y + 64 + 8;
pub const office_h = pinball_y + 728 - office_y;

comptime {
    if (office_x + 1024 > atlas.width or office_y + office_h > texture_height) @compileError("Office art no longer fits beside the map");
}
pub fn quad(mesh: *geo.Mesh, w: f32, h: f32, screen: [4]f32, tex: [4]f32, rgb: u32) !void {
    var rgba = geo.color(rgb);
    rgba[3] = -1;
    const verts = try mesh.vertices.addManyAsArray(mesh.allocator, 6);
    for (verts, [_]f32{ 0, 1, 1, 0, 1, 0 }, [_]f32{ 0, 0, 1, 0, 1, 1 }) |*v, dx, dy| {
        v.* = .{
            .pos = .{ 2 * (screen[0] + dx * screen[2]) / w - 1, 1 - 2 * (screen[1] + dy * screen[3]) / h, 0 },
            .normal = .{ (tex[0] + dx * tex[2]) / atlas.width, (tex[1] + dy * tex[3]) / texture_height, if (tex[1] < atlas.row) 2 else 1 },
            .color = rgba,
        };
    }
}

pub fn draw(mesh: *geo.Mesh, w: f32, h: f32, x: f32, y: f32, text: []const u8, rgb: u32, size: f32, face: Face) !void {
    if (record.sink != null) record.leaf(.{ .kind = .text, .x = x, .y = y, .w = measure(text, size, face), .h = size, .rgb = rgb, .text = text, .size = size, .face = @backingInt(face) });
    var run = Run.init(text, size, face);
    while (run.next()) |item| {
        const g = item.glyph;
        if (g[2] == 0 or g[3] == 0) continue;
        // Include the ink's filtered fringe when the outline and pixel
        // boundaries fall at different positions.
        const tx = [4]f32{ g[0] - 2, g[1] - 2, g[2] + 4, g[3] + 4 };
        try quad(mesh, w, h, .{ x + (item.offset + g[4] - 2) * run.scale, y + size + (g[5] - 2) * run.scale, tx[2] * run.scale, tx[3] * run.scale }, tx, rgb);
    }
}

pub fn picture(mesh: *geo.Mesh, w: f32, h: f32, x: f32, y: f32, side: f32, id: []const u8) !void {
    return symbol(mesh, w, h, x, y, side, id, 0xffffff);
}

// Keep the packed atlas order even though the lookup groups keys by length.
const icon_rects = blk: {
    const pitch = atlas.side + 2 * atlas.gap;
    const columns = atlas.width / pitch;
    var entries: [atlas.icons.len]struct { []const u8, [4]f32 } = undefined;
    for (atlas.icons, 0..) |name, i| {
        const u = atlas.gap + i % columns * pitch;
        const v = atlas.row + i / columns * pitch;
        entries[i] = .{ name, .{ @floatFromInt(u), @floatFromInt(v), atlas.side, atlas.side } };
    }
    break :blk std.StaticStringMap([4]f32).initComptime(entries);
};

pub fn symbol(mesh: *geo.Mesh, w: f32, h: f32, x: f32, y: f32, side: f32, id: []const u8, rgb: u32) !void {
    const rect = icon_rects.get(id) orelse return;
    record.leaf(.{ .kind = .picture, .x = x, .y = y, .w = side, .h = side, .rgb = rgb, .text = id });
    return quad(mesh, w, h, .{ x, y, side, side }, rect, rgb);
}

test "every named HUD icon resolves to its original atlas cell" {
    const pitch = atlas.side + 2 * atlas.gap;
    var x: usize = atlas.gap;
    var y: usize = atlas.row;
    for (atlas.icons) |name| {
        const expected = [4]f32{ @floatFromInt(x), @floatFromInt(y), atlas.side, atlas.side };
        try std.testing.expectEqual(expected, icon_rects.get(name).?);
        x += pitch;
        if (x + atlas.side + atlas.gap > atlas.width) {
            x = atlas.gap;
            y += pitch;
        }
    }
}

test "HUD faces, kerning, clear spaces and named artwork" {
    const t = std.testing;
    try t.expectEqual(width("1111"), width("8888"));
    try t.expect(width("A") + width("V") > width("AV"));
    try t.expect(width(" ") > 0);
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    try draw(&mesh, 640, 480, 8, 8, "É …", 0xffffff, 18, .serif);
    try picture(&mesh, 640, 480, 42, 8, 32, "dave");
    try picture(&mesh, 640, 480, 42, 8, 32, "unknown");
    try t.expectEqual(@as(usize, 18), mesh.vertices.items.len);
    for (mesh.vertices.items, 0..) |v, i| {
        try t.expectEqual(@as(f32, if (i < 12) 2 else 1), v.normal[2]);
        for (v.normal[0..2]) |uv| try t.expect(uv >= 0 and uv <= 1);
    }
}

test "a line keeps kerning and ends at a complete glyph" {
    const t = std.testing;
    for (std.enums.values(Face)) |face| {
        const sample = "AVé…";
        for ([_][]const u8{ "", "A", "AV", "AVé", sample }) |s| {
            const width_px = measure(s, 11, face);
            const visible = prefix(sample, width_px, 11, face);
            try t.expectEqualStrings(s, visible.text);
            try t.expectEqual(width_px, visible.width);
        }
    }
}
