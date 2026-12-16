//! Museum plates for the standalone viewer. Append after all world geometry.
//! The vertex shader treats alpha -1 as unlit clip space at the near plane.
const std = @import("std");
const geo = @import("mesh.zig");
const font = @import("font.zig");

pub const Info = struct {
    guests: usize,
    dinos: usize,
    tick: u64,
    paused: bool,
    speed: u8,
    following: ?u32,
    health: f32 = 0,
    hunger: f32 = 0,
    thirst: f32 = 0,
};

const paper = 0xf3e7cb;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const ochre = 0xc68a2e;
const sand = 0xd8c49a;
const jade = 0x3f7f6d;
const madder = 0xa8432f;
const Point = @Vector(2, f32);
const margin = 16;
const bar_height = 46;

const Canvas = struct {
    mesh: *geo.Mesh,
    width: f32,
    height: f32,

    fn tri(c: Canvas, a: Point, b: Point, d: Point, rgb: u32) !void {
        var rgba = geo.color(rgb);
        rgba[3] = -1;
        const verts = try c.mesh.vertices.addManyAsArray(c.mesh.allocator, 3);
        for (verts, [3]Point{ a, b, d }) |*v, pt| v.* = .{
            .pos = .{ 2 * pt[0] / c.width - 1, 1 - 2 * pt[1] / c.height, 0 },
            .normal = .{ 0, 0, 0 },
            .color = rgba,
        };
    }

    fn quad(c: Canvas, a: Point, b: Point, d: Point, e: Point, rgb: u32) !void {
        try c.tri(a, b, d, rgb);
        try c.tri(a, d, e, rgb);
    }

    fn rect(c: Canvas, x: f32, y: f32, w: f32, h: f32, rgb: u32) !void {
        try c.quad(.{ x, y }, .{ x + w, y }, .{ x + w, y + h }, .{ x, y + h }, rgb);
    }

    fn box(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32) !void {
        // Horizontal strips across the top and bottom quarter-circles.
        const arc = [_]f32{ 0, 0.38268343, 0.70710678, 0.92387953, 1 };
        for (1..arc.len) |i| {
            const dx0 = r * (1 - arc[i - 1]);
            const dx1 = r * (1 - arc[i]);
            const dy0 = r * (1 - arc[arc.len - i]);
            const dy1 = r * (1 - arc[arc.len - 1 - i]);
            for ([_]bool{ true, false }) |top| {
                const a = if (top) y + dy0 else y + h - dy0;
                const b = if (top) y + dy1 else y + h - dy1;
                try c.quad(.{ x + dx0, a }, .{ x + w - dx0, a }, .{ x + w - dx1, b }, .{ x + dx1, b }, rgb);
            }
        }
        if (h > r * 2) try c.rect(x, y + r, w, h - 2 * r, rgb);
    }

    fn plate(c: Canvas, x: f32, y: f32, w: f32, h: f32) !void {
        try c.box(x, y, w, h, 12, ochre);
        try c.box(x + 2, y + 2, w - 4, h - 4, 10, paper);
        try c.box(x + 4, y + 4, w - 8, h - 8, 8, sand);
        try c.box(x + 5, y + 5, w - 10, h - 10, 7, paper);
    }

    fn label(c: Canvas, x: f32, y: f32, s: []const u8, rgb: u32) !void {
        var pen = x + 1;
        for (s) |ch| {
            var last: ?Point = null;
            for (font.glyph(ch)) |pt| {
                if (pt[0] == font.lift[0]) {
                    last = null;
                    continue;
                }
                const b: Point = .{ pen + @as(f32, @floatFromInt(pt[0])), y + 1 + @as(f32, @floatFromInt(pt[1])) };
                if (last) |a| {
                    // Square caps meet at the joints, including diagonal strokes.
                    const delta = b - a;
                    const axis = delta / @as(Point, @splat(@sqrt(@reduce(.Add, delta * delta))));
                    const n: Point = .{ -axis[1], axis[0] };
                    try c.quad(a - axis + n, a - axis - n, b + axis - n, b + axis + n, rgb);
                }
                last = b;
            }
            pen += font.advance(ch);
        }
    }
};

fn counts(c: Canvas, animals: []const u8, guests: []const u8, w: f32) !void {
    try c.plate(margin, margin, w, bar_height);
    // A three-toed track on an enamel badge.
    const x = margin + 25;
    const y = margin + bar_height / 2;
    try c.box(x - 15, y - 14, 30, 28, 13, teal);
    try c.tri(.{ x - 4, y + 6 }, .{ x, y - 11 }, .{ x + 4, y + 6 }, paper);
    try c.tri(.{ x - 10, y - 5 }, .{ x + 2, y + 2 }, .{ x - 3, y + 7 }, paper);
    try c.tri(.{ x + 10, y - 5 }, .{ x + 3, y + 7 }, .{ x - 2, y + 2 }, paper);
    const split = margin + 50 + font.width(animals) + 16;
    try c.label(margin + 50, margin + 16, animals, teal);
    try c.rect(split, margin + 12, 1, 22, ochre);
    try c.label(split + 17, margin + 16, guests, ink);
}

fn playback(c: Canvas, info: Info, tick: []const u8, w: f32) !void {
    const x = c.width - margin - w;
    const y = margin + 16;
    try c.plate(x, margin, w, bar_height);
    if (tick.len > 0) try c.label(x + 18, y, tick, ink);
    const badge = c.width - margin - 124;
    try c.box(badge, margin + 9, 114, 28, 6, if (info.paused) ochre else teal);
    if (info.paused) {
        try c.rect(badge + 10, y, 4, 14, ink);
        try c.rect(badge + 17, y, 4, 14, ink);
        try c.label(badge + 29, y, "PAUSED", ink);
    } else {
        const arrows: u8 = if (info.speed >= 4) 3 else if (info.speed >= 2) 2 else 1;
        for (0..arrows) |i| {
            const left = badge + 50 - 11 * @as(f32, @floatFromInt(arrows - i));
            try c.tri(.{ left, y }, .{ left + 10, y + 7 }, .{ left, y + 14 }, paper);
        }
        var buf: [4]u8 = undefined;
        try c.label(badge + 60, y, try std.fmt.bufPrint(&buf, "{d}X", .{info.speed}), paper);
    }
}

fn meter(c: Canvas, y: f32, name: []const u8, value: f32, need: bool) !void {
    const x = margin + 18;
    const level = @min(@max(value, 0), 1);
    const risk = if (need) level else 1 - level;
    const fill: u32 = if (risk >= 0.8) madder else if (risk >= 0.55) ochre else jade;
    try c.label(x, y, name, ink);
    try c.rect(x + 89, y + 3, 100, 8, sand);
    const amount = @round(level * 100);
    if (amount > 0) try c.rect(x + 89, y + 3, amount, 8, fill);
    var buf: [4]u8 = undefined;
    const percent = try std.fmt.bufPrint(&buf, "{d}%", .{@as(u8, @intFromFloat(amount))});
    try c.label(x + 254 - font.width(percent), y, percent, ink);
}

fn follow(c: Canvas, info: Info, animal: u32) !void {
    const y = margin + bar_height + 10;
    var buf: [24]u8 = undefined;
    const title = try std.fmt.bufPrint(&buf, "FOLLOWING #{d}", .{animal});
    try c.plate(margin, y, 290, 136);
    try c.label(margin + 18, y + 16, title, teal);
    try c.rect(margin + 18, y + 40, 254, 1, ochre);
    try meter(c, y + 52, "HEALTH", info.health, false);
    try meter(c, y + 79, "HUNGER", info.hunger, true);
    try meter(c, y + 106, "THIRST", info.thirst, true);
}

const Hint = struct {
    key: []const u8,
    action: []const u8,
    visible: bool = true,

    fn width(h: Hint) f32 {
        return font.width(h.key) + 24 + font.width(h.action);
    }
};

fn hints(c: Canvas, info: Info) !void {
    const items = [_]Hint{
        .{ .key = "SPACE", .action = if (info.paused) "PLAY" else "PAUSE" },
        .{ .key = ".", .action = "STEP", .visible = info.paused },
        .{ .key = "TAB", .action = if (info.following == null) "FOLLOW" else "NEXT" },
        .{ .key = "M", .action = "MAP" },
        .{ .key = "WASD", .action = "PAN" },
        .{ .key = "RMB", .action = "ORBIT" },
        .{ .key = "WHEEL", .action = "ZOOM" },
        .{ .key = "1 2 4", .action = "SPEED" },
        .{ .key = "HOME", .action = "RESET" },
        .{ .key = "H", .action = "HIDE" },
    };
    // Always leave room for hiding the overlay. Drop trailing shortcuts on
    // smaller windows so the remaining keys keep the same readable cap height.
    const hide = items[items.len - 1];
    var w = 30 + hide.width();
    var visible: [items.len]Hint = undefined;
    var shown: usize = 0;
    for (items[0 .. items.len - 1]) |h| {
        if (!h.visible) continue;
        if (w + 20 + h.width() > c.width - margin * 2) break;
        w += 20 + h.width();
        visible[shown] = h;
        shown += 1;
    }
    visible[shown] = hide;
    const y = c.height - margin - bar_height;
    var x = @floor((c.width - w) / 2);
    try c.plate(x, y, w, bar_height);
    x += 15;
    for (visible[0 .. shown + 1]) |h| {
        const key_w = font.width(h.key) + 16;
        try c.box(x, y + 10, key_w, 26, 5, teal);
        try c.label(x + 8, y + 16, h.key, paper);
        try c.label(x + key_w + 8, y + 16, h.action, ink);
        x += h.width() + 20;
    }
}

pub fn add(mesh: *geo.Mesh, width: u32, height: u32, info: Info) !void {
    if (width < 160 or height < 90) return;
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    const scale = if (width < 720 or height < 400) 0.5 else @max(1, @round(@min(w / 640, h / 360)) / 2);
    const c: Canvas = .{ .mesh = mesh, .width = w / scale, .height = h / scale };
    var a: [28]u8 = undefined;
    var g: [28]u8 = undefined;
    var t: [25]u8 = undefined;
    const animals = try std.fmt.bufPrint(&a, "{d} DINOS", .{info.dinos});
    const guests = try std.fmt.bufPrint(&g, "{d} GUESTS", .{info.guests});
    const tick = try std.fmt.bufPrint(&t, "TICK {d}", .{info.tick});
    const left = 101 + font.width(animals) + font.width(guests);
    const right = 158 + font.width(tick);
    const show_tick = left + right + 3 * margin <= c.width;
    const clock_w = if (show_tick) right else 134;
    if (left + clock_w + 3 * margin <= c.width) try counts(c, animals, guests, left);
    try playback(c, info, if (show_tick) tick else "", clock_w);
    if (info.following) |id| {
        if (c.height >= 286) try follow(c, info, id);
    }
    try hints(c, info);
}

test "plates append unlit clip-space triangles and leave the world untouched" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const defaults: Info = .{ .guests = 213, .dinos = 17, .tick = 6840, .speed = 1, .paused = false, .following = null };
    try mesh.tri(.{ 0, 0, 1 }, .{ 1, 0, 1 }, .{ 0, 1, 1 }, paper);
    const world = mesh.vertices.items[0..3].*;
    try add(&mesh, 0, 720, defaults);
    try t.expectEqual(3, mesh.vertices.items.len);
    try add(&mesh, 1280, 720, defaults);
    try t.expectEqualDeep(world, mesh.vertices.items[0..3].*);
    const ordinary = mesh.vertices.items.len;
    try t.expect(ordinary > 3);
    var detail = defaults;
    detail.following = 12;
    detail.health = 0.91;
    detail.thirst = 0.67;
    detail.hunger = 0.89;
    detail.speed = 4;
    mesh.clear();
    try add(&mesh, 1280, 720, detail);
    try t.expect(mesh.vertices.items.len > ordinary);

    detail.guests = std.math.maxInt(usize);
    detail.dinos = detail.guests;
    detail.tick = std.math.maxInt(u64);
    detail.following = std.math.maxInt(u32);
    detail.health = 1.2;
    detail.thirst = -0.01;
    detail.paused = true;
    const sizes = [_][2]u32{ .{ 160, 90 }, .{ 320, 240 }, .{ 799, 423 }, .{ 1280, 720 }, .{ 1920, 1080 }, .{ 3840, 2160 } };
    for ([_]Info{ defaults, detail }) |info| {
        for (sizes) |size| {
            mesh.clear();
            try add(&mesh, size[0], size[1], info);
            try t.expect(mesh.vertices.items.len > 0 and mesh.vertices.items.len % 3 == 0);
            for (mesh.vertices.items) |v| {
                try t.expectEqual(@as(f32, -1), v.color[3]);
                try t.expectEqual(@as(f32, 0), v.pos[2]);
                try t.expect(@abs(v.pos[0]) <= 1 and @abs(v.pos[1]) <= 1);
                try t.expectEqual(geo.Vec{ 0, 0, 0 }, v.normal);
            }
        }
    }
}

test "lettering has no zero-length strokes and keeps numerals tabular" {
    const t = std.testing;
    for ("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.#%") |ch| {
        var prev = font.lift;
        for (font.glyph(ch)) |pt| {
            try t.expect(!std.meta.eql(pt, prev));
            if (pt[0] != font.lift[0]) try t.expect(pt[0] <= 8 and pt[1] <= 12);
            prev = pt;
        }
        try t.expect(prev[0] != font.lift[0]);
    }
    try t.expectEqual(font.width("1111"), font.width("8888"));
}
