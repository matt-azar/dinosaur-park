//! The amount of litter controls how much of a stable, per-tile scatter
//! is visible. Shapes sit on the same walking surface as the guests.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const bounds = @import("rendering/bounds.zig");
const Vec = geo.Vec;
const Litter = @import("../game/visitors/visitor_records.zig").Litter;
const Library = @import("models.zig").Library;

const Kind = enum {
    wrapper,
    napkin,
    cup,
    can,
    bottle,
    box,
    fn palette(self: Kind) []const u32 {
        return switch (self) {
            .wrapper => &.{ 0xdb332b, 0xf2c733, 0x4080d1, 0xccd1d6, 0x4d9e59, 0xed8029 },
            .napkin => &.{ 0xf2f2eb, 0xe6e0cc, 0xd1bd99 },
            .cup => &.{ 0xf5f5f0, 0xf7e6c7, 0xcce6f5 },
            .can => &.{ 0xd12924, 0x3373c7, 0x339952, 0xc7ccd1, 0xf2991f },
            .bottle => &.{ 0x9ed1e6, 0x80c78c, 0xd9e6eb, 0xbf8c4d },
            .box => &.{ 0xf2f0e6, 0xe6c78c, 0xedd966 },
        };
    }
};

fn hash(x: i64, z: i64) f64 {
    const h = (x *% 73856093) ^ (z *% 19349663);
    const v = (h ^ (h >> 13)) *% 1274126177;
    return @as(f64, @floatFromInt(v & 0xffff)) / 65535;
}

const Piece = struct {
    kind: Kind,
    rgb: u32,
    pos: Vec,
    size: f32,
    turn: f32,

    fn place(base: Vec, x: i64, z: i64, j: usize) Piece {
        const k: i64 = @intCast(j);
        const u = hash(x * 7 + k, z * 13 + 3 * k);
        const v = hash(x * 11 + 5 * k, z * 3 + k);
        const r = hash(x * 23 + 3 * k, z * 29 + 11 * k);
        const pick = @as(u8, @intFromFloat(hash(x * 5 + 17 * k, z * 19 + 7 * k) * 20)) % 20;
        const kind: Kind = switch (pick) {
            0...4 => .wrapper,
            5...8 => .napkin,
            9...12 => .cup,
            13...15 => .can,
            16...17 => .bottle,
            else => .box,
        };
        const colors = kind.palette();
        return .{ .kind = kind, .rgb = colors[@as(usize, @intFromFloat(u * 97 + v * 31)) % colors.len], .pos = geo.add(base, .{ @floatCast((u - 0.5) * 1.7), 0, @floatCast((v - 0.5) * 1.7) }), .size = @floatCast(0.95 + r * 0.45), .turn = @floatCast(2 * std.math.pi * r) };
    }

    fn at(self: Piece, p: Vec) Vec {
        return geo.local(self.pos, self.turn, geo.mul(p, self.size));
    }

    fn emit(self: Piece, m: *geo.Mesh, near: bool) !void {
        const s = self.size;
        const paper = 0xfff4d9;
        if (!near) {
            // Below a few pixels the folded profile and color are enough.
            const center = self.at(.{ 0, 0.08, 0 });
            const a = self.at(.{ -0.14, 0.02, -0.07 });
            const b = self.at(.{ 0.14, 0.035, 0.07 });
            try m.tri(a, self.at(.{ -0.12, 0.03, 0.08 }), center, self.rgb);
            try m.tri(center, b, a, self.rgb);
            try m.tri(center, self.at(.{ 0.12, 0.015, -0.07 }), b, self.rgb);
            return;
        }
        switch (self.kind) {
            .wrapper => {
                const a = self.at(.{ -0.11, 0.021, -0.074 });
                const b = self.at(.{ 0.10, 0.026, -0.074 });
                const c = self.at(.{ 0.10, 0.026, 0.061 });
                const d = self.at(.{ -0.11, 0.021, 0.061 });
                try m.quad(a, d, c, b, self.rgb);
                try m.quad(b, c, self.at(.{ 0.158, 0.075, 0.048 }), self.at(.{ 0.17, 0.091, -0.05 }), self.rgb);
                try m.quad(d, a, self.at(.{ -0.17, 0.05, -0.062 }), self.at(.{ -0.16, 0.085, 0.053 }), self.rgb);
                try m.box(self.at(.{ -0.01, 0.029, 0 }), geo.mul(.{ 0.049, 0.004, 0.14 }, s), self.turn, paper);
            },
            .napkin => {
                try m.ellipsoid(self.at(.{ 0, 0.045, 0 }), geo.mul(.{ 0.156, 0.10, 0.139 }, s), self.turn, 5, 3, self.rgb);
                try m.tri(self.at(.{ -0.06, 0.036, -0.024 }), self.at(.{ -0.121, 0.082, 0.081 }), self.at(.{ 0.069, 0.034, 0.085 }), self.rgb);
            },
            .cup, .can, .bottle => {
                const cup = self.kind == .cup;
                const bottle = self.kind == .bottle;
                const half: f32 = if (cup) 0.11 else 0.086;
                const rad: f32 = if (cup) 0.055 else 0.044;
                const metal = 0xb6baba;
                const p = self.at(.{ -half, 0.044, 0 });
                const q = self.at(.{ half, rad, 0 });
                try m.tube(p, q, 0.041 * s, rad * s, 7, self.rgb);
                try m.tube(self.at(.{ -half - 0.006, 0.044, 0 }), p, 0.042 * s, 0.042 * s, 7, if (cup) paper else metal);
                if (bottle) {
                    const neck = self.at(.{ 0.13, rad, 0 });
                    try m.tube(q, neck, rad * s, 0.019 * s, 6, self.rgb);
                    try m.tube(neck, self.at(.{ 0.19, rad, 0 }), 0.019 * s, 0.021 * s, 6, 0x456d88);
                } else {
                    try m.tube(q, self.at(.{ half + 0.01, rad, 0 }), rad * 1.04 * s, rad * 1.04 * s, 7, if (cup) paper else metal);
                    if (cup) try m.tube(q, self.at(.{ 0.184, 0.014, 0.019 }), 0.006 * s, 0.006 * s, 4, 0xd54938);
                }
            },
            .box => {
                try m.box(self.at(.{ 0, 0.052, 0 }), geo.mul(.{ 0.195, 0.105, 0.18 }, s), self.turn, self.rgb);
                try m.quad(self.at(.{ -0.096, 0.104, 0.085 }), self.at(.{ -0.102, 0.173, 0.156 }), self.at(.{ 0.1, 0.173, 0.156 }), self.at(.{ 0.096, 0.104, 0.085 }), paper);
            },
        }
    }

    /// The Blender piece (tools/blender/props), tinted with the piece's
    /// color. False when the model pack lacks it.
    fn model(self: Piece, lib: *Library) !bool {
        const key = switch (self.kind) {
            inline else => |k| "camp/litter_" ++ @tagName(k),
        };
        var tint: @FieldType(@import("rendering/model_gpu.zig").Instance, "tint") = @splat(1);
        // The model is painted near white where the color goes.
        for (0..3) |i| tint[i] = srgbToLinear(@as(f32, @floatFromInt(self.rgb >> @intCast(16 - 8 * i) & 0xff)) / 255);
        return lib.tinted(key, bounds.world(self.pos, self.turn, @splat(self.size)), tint);
    }
};

fn srgbToLinear(c: f32) f32 {
    return if (c <= 0.04045) c / 12.92 else std.math.pow(f32, (c + 0.055) / 1.055, 2.4);
}

pub fn draw(mesh: *geo.Mesh, models: ?*Library, camera: @import("rendering/types.zig").Camera, items: []const Litter) !void {
    if (items.len == 0) return;
    const view = bounds.View.from(camera);
    const map = &park.world.get().map;
    for (items) |item| {
        const x = @mod(item.cell, map.n);
        const z = @divTrunc(item.cell, map.n);
        if (!map.isVisitorCell(x, z)) continue;
        const c = map.cellCenter(x, z);
        const base = Vec{ @floatCast(c.x), @floatCast(c.y), @floatCast(c.z) };
        if (!view.sees(.{ .center = base, .radius = 2 })) continue;
        const span = view.coverage(.{ .center = base, .radius = 0.14 });
        if (span < 0.0009) continue;
        for (0..item.pieces()) |i| {
            var piece = Piece.place(base, x, z, i);
            piece.pos[1] = @floatCast(map.groundY(piece.pos[0], piece.pos[2]) + 0.015);
            if (span > 0.006) if (models) |lib| if (try piece.model(lib)) continue;
            try piece.emit(mesh, span > 0.006);
        }
    }
}

test "sweeping removes the last scraps first and all six shapes have a distant profile" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var used: [6]bool = @splat(false);
    for (0..24) |x| {
        const base = Vec{ @floatFromInt(x * 2 + 1), 1, 7 };
        for (0..9) |j| {
            const p = Piece.place(base, @intCast(x), 3, j);
            used[@backingInt(p.kind)] = true;
            try t.expectEqualDeep(p, Piece.place(base, @intCast(x), 3, j));
            try t.expect(@abs(p.pos[0] - base[0]) <= 0.851 and @abs(p.pos[2] - base[2]) <= 0.851);
            mesh.clear();
            try p.emit(&mesh, false);
            try t.expectEqual(9, mesh.vertices.items.len);
            mesh.clear();
            try p.emit(&mesh, true);
            try t.expect(mesh.vertices.items.len >= 9);
        }
    }
    for (used) |b| try t.expect(b);
    for ([_]u16{ 0, 14, 15, 30, 60, 150, 300 }, [_]usize{ 0, 0, 1, 2, 3, 6, 9 }) |amount, expected| {
        const pile = Litter{ .cell = 4, .tick = 0, .amount = amount };
        try t.expectEqual(expected, pile.pieces());
    }
}
