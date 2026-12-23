//! Static SCN1 placements. Model space runs from -0.5 to +0.5 across a
//! footprint and from 0 to 1 in height. A building's front faces local +Z.
const std = @import("std");
const scenery = @import("scenery.zig");
const geo = @import("rendering/mesh.zig");
const Vec = geo.Vec;
const Mesh = geo.Mesh;
const tint = geo.tint;

const timber = 0x5b3f2b;
const stone = 0xd3c4a2;
const cream = 0xe9dcc0;
const sage = 0x7f927a;
const teal = 0x1e4a48;
const brass = 0xb0893f;
const madder = 0x9e4a37;
const jade = 0x3f7f6d;
const leaf = 0x6d8f45;

// Low byte of String.hash() for the ASCII building keys in scripts/game.gd.
// This is a style hint. Some keys share a byte (billboard and fossil museum).
pub fn variantId(key: []const u8) u8 {
    var hash: u8 = 5;
    for (key) |c| hash = hash *% 33 +% c;
    return hash;
}

fn style(comptime key: []const u8) u8 {
    return comptime variantId(key);
}

// The SCN1 exporter assigns .pad only to known outdoor amenities.
// Keep this distinct from every completed pad style.
pub const construction: u8 = 0;

fn angle(i: usize, n: usize) f32 {
    return 2 * std.math.pi * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
}

pub fn add(mesh: *Mesh, rows: []const scenery.Row) !void {
    try draw(mesh, rows, false);
}

/// Generated parks have a construction stage and operational landmarks.
/// Keep the appearance of captured SCN1 comparison scenes stable.
pub fn addPark(mesh: *Mesh, rows: []const scenery.Row) !void {
    try draw(mesh, rows, true);
}

fn draw(mesh: *Mesh, rows: []const scenery.Row, park: bool) !void {
    for (rows) |row| {
        const s: Site = .{ .m = mesh, .r = row, .c = @cos(row.yaw), .s = @sin(row.yaw) };
        switch (row.kind) {
            .conifer, .broadleaf, .giant => try s.tree(),
            .cycad, .low_plant => try s.cycad(),
            .rock => try s.rock(),
            .building => try s.building(park),
            .gate => try s.gate(),
            .tower, .platform => try s.lookout(),
            .dome => try s.dome(),
            .garden => try s.garden(),
            .pad => if (row.variant == construction) try s.frame() else try s.pad(park),
        }
    }
}

const Site = struct {
    m: *Mesh,
    r: scenery.Row,
    c: f32,
    s: f32,

    fn p(self: Site, x: f32, y: f32, z: f32) Vec {
        const dx = x * self.r.width;
        const dz = z * self.r.depth;
        return .{ self.r.x + self.c * dx + self.s * dz, self.r.y + self.r.height * y, self.r.z + self.c * dz - self.s * dx };
    }

    fn box(self: Site, at: Vec, size: Vec, color: u32) !void {
        try self.m.box(self.p(at[0], at[1], at[2]), .{ size[0] * self.r.width, size[1] * self.r.height, size[2] * self.r.depth }, self.r.yaw, color);
    }

    // A band is {height, radius, value}. Carry the same irregular outline
    // through adjacent bands so the facets form ridges along the grain.
    fn profile(self: Site, at: Vec, size: Vec, color: u32, sides: usize, rough: f32, bands: []const Vec) !void {
        var spokes: [12]Vec = undefined;
        for (spokes[0..sides], 0..) |*v, i| {
            const a = angle(i, sides) + rough * (at[1] * 1.5 + at[0]);
            const radius = 1 - rough * (0.08 + 0.08 * @sin(3 * a + 0.6));
            v.* = .{ @cos(a) * radius, 0.12 * rough * @cos(2 * a + 1), @sin(a) * radius };
        }
        var prev: [12]Vec = undefined;
        for (bands, 0..) |band, j| {
            var ring: [12]Vec = undefined;
            for (spokes[0..sides], 0..) |v, i| {
                ring[i] = self.p(at[0] + size[0] * band[1] * v[0], at[1] + size[1] * (band[0] + band[1] * v[1]), at[2] + size[2] * band[1] * v[2]);
            }
            if (j != 0) {
                const paint = tint(color, band[2]);
                for (0..sides) |i| {
                    const k = (i + 1) % sides;
                    if (band[1] == 0) {
                        try self.m.tri(prev[i], ring[i], prev[k], paint);
                    } else if (bands[j - 1][1] == 0) {
                        try self.m.tri(prev[i], ring[i], ring[k], paint);
                    } else {
                        try self.m.quad(prev[i], ring[i], ring[k], prev[k], paint);
                    }
                }
            }
            prev = ring;
        }
    }

    // Three faces suffice for a tapered branch buried in the crown.
    fn fork(self: Site, y: f32, radius: f32, tip: Vec, bark: u32) !void {
        const a = self.p(-radius, y, -radius);
        const b = self.p(0, y, radius);
        const c = self.p(radius, y, -radius);
        try self.m.tri(a, b, tip, bark);
        try self.m.tri(b, c, tip, bark);
        try self.m.tri(c, a, tip, bark);
    }

    fn crown(self: Site, at: Vec, size: Vec, color: u32) !void {
        try self.profile(at, size, color, 5, 1, &.{
            .{ 0, 0, 0 }, .{ 0.36, 0.50, 0.83 }, .{ 0.76, 0.40, 1.04 }, .{ 1, 0, 1.22 },
        });
    }

    fn tree(self: Site) !void {
        const v = self.r.variant;
        const giant = self.r.kind == .giant;
        const broad = self.r.kind == .broadleaf;
        const bark: u32 = if (giant) 0x8e5237 else 0x765237;
        const foliage = self.r.rgb;
        const cypress = self.r.kind == .conifer and v == 1;
        const pine = !broad and v == 2;
        const foot: f32 = if (cypress or (giant and v == 2)) 0.16 else if (giant) 0.12 else 0.086;
        const shoulder: f32 = if (giant) 0.77 else if (cypress) 0.32 else 0.71;
        // Flared, shadowed foot, narrowing into the leader.
        try self.profile(.{ 0, 0, 0 }, .{ foot, shoulder, foot }, bark, if (giant) 6 else 4, 0.7, &.{
            .{ -0.05, 1, 0 }, .{ 0.15, 0.57, 0.71 }, .{ 1, 0.28, 1.08 },
        });
        if (cypress) {
            try self.profile(.{ 0, 0.13, 0 }, .{ 1, 0.87, 1 }, foliage, 6, 1, &.{
                .{ 0, 0, 0 },       .{ 0.13, 0.35, 0.78 }, .{ 0.34, 0.50, 0.92 },
                .{ 0.63, 0.40, 1 }, .{ 0.84, 0.22, 1.12 }, .{ 1, 0, 1.27 },
            });
        } else if (pine) {
            // Spaced whorls on Norfolk pine, high and close on redwood.
            const base: f32 = if (giant) 0.49 else 0.20;
            for (0..4) |i| {
                const t = @as(f32, @floatFromInt(i)) / 4;
                const width = 1 - 0.76 * t;
                try self.profile(.{ 0, base + (1 - base) * 0.8 * t, 0 }, .{ width, (1 - base) * 0.40, width }, foliage, 7, 1, &.{
                    .{ 0, 0, 0 }, .{ 0.14, 0.50, 0.81 }, .{ 1, 0, 1.02 + 0.21 * t },
                });
            }
        } else {
            // A high umbrella on stone pine and araucaria, a blunt sequoia,
            // or a low fork under a fig, willow or magnolia.
            const willow = broad and v == 1;
            const tall = (broad and v == 2) or (giant and v == 1);
            const base: f32 = if (broad) 0.31 else if (tall) 0.60 else 0.67;
            const spread: f32 = if (tall) 0.23 else 0.28;
            const arms: usize = if (willow) 5 else 3;
            try self.crown(.{ 0, base, 0 }, .{ 0.88, 1 - base, 0.86 }, tint(foliage, 1.12));
            for (0..arms) |i| {
                const a = angle(i, arms) + 0.23;
                const x = spread * @cos(a);
                const z = spread * @sin(a);
                const y = base + 0.03 * @sin(a);
                if (!willow or i % 2 == 0) try self.fork(y - 0.21, foot * 0.47, self.p(x, y + 0.13, z), bark);
                const bottom = if (willow) 0.13 + 0.08 * @cos(a * 3) else y;
                const top = y + (1 - base) * (0.76 + 0.12 * @cos(a));
                try self.profile(.{ x, bottom, z }, .{ 0.54, top - bottom, 0.53 }, foliage, 5, 1, &.{
                    .{ 0, 0, 0 }, .{ if (willow) 0.60 else 0.39, 0.5, 0.87 }, .{ 1, 0, 1.17 },
                });
            }
        }
    }

    fn cycad(self: Site) !void {
        const twin = self.r.variant == 1;
        try self.profile(.{ 0, 0, 0 }, .{ 0.19, 0.60, 0.19 }, 0x8f6e4e, 5, 0.43, &.{
            .{ -0.04, 0.48, 0 }, .{ 0.28, 0.31, 0.75 }, .{ 0.88, 0.49, 1 }, .{ 1, 0, 1.18 },
        });
        if (twin) {
            try self.m.tube(self.p(0, 0.27, 0), self.p(0.21, 0.53, 0), self.r.width * 0.06, self.r.width * 0.04, 4, 0x8f6e4e);
            try self.fronds(0.21, 0.53, 0.30, 0.35, 7);
        }
        try self.fronds(0, 0.59, if (twin) 0.40 else 0.50, 0.41, if (twin) 7 else 13);
    }

    // A blade bends through a raised midrib to a drooping tip. Alternate
    // younger upright fronds and older, wider spokes of the fountain.
    fn fronds(self: Site, x: f32, y: f32, span: f32, rise: f32, count: usize) !void {
        const root = self.p(x, y, 0);
        for (0..count) |i| {
            const a = angle(i, count);
            const young = i % 2 == 1;
            const dx = @cos(a) * span;
            const dz = @sin(a) * span;
            const reach: f32 = if (young) 0.66 else 1;
            const mx = x + dx * reach * 0.53;
            const mz = dz * reach * 0.53;
            const my = y + rise * (if (young) @as(f32, 0.84) else 0.47) + 0.035 * @sin(a * 3);
            const mid = self.p(mx, my, mz);
            const l = self.p(mx - dz * 0.23, my - 0.075, mz + dx * 0.23);
            const r = self.p(mx + dz * 0.23, my - 0.075, mz - dx * 0.23);
            const tip = self.p(x + dx * reach, if (young) y + rise else y - 0.13, dz * reach);
            const color = tint(self.r.rgb, if (young) 1.19 else 0.97);
            try self.m.tri(root, l, mid, color);
            try self.m.tri(root, mid, r, tint(color, 0.85));
            try self.m.tri(mid, l, tip, tint(color, 1.09));
            try self.m.tri(mid, tip, r, color);
        }
    }

    fn rock(self: Site) !void {
        const shape = self.r.variant;
        const group = shape == 3;
        const size: f32 = if (group) 0.68 else 1;
        try self.profile(.{ 0, 0, 0 }, .{ size, 1, size }, self.r.rgb, if (shape == 4) 5 else 7, 1, &.{
            .{ -0.19, 0.45, 0 },                                                       .{ 0.35, 0.5, 0.76 },
            .{ 0.82, if (shape == 1) 0.45 else if (shape == 2) 0.21 else 0.32, 0.94 }, .{ 1, 0, 1.13 },
        });
        if (group) for ([_]f32{ -1, 1 }) |sign| {
            try self.profile(.{ sign * 0.30, 0, sign * 0.19 }, .{ 0.43, 0.59 + sign * 0.09, 0.49 }, self.r.rgb, 5, 1, &.{
                .{ -0.2, 0.46, 0 }, .{ 0.64, 0.42, 0.85 }, .{ 1, 0, 1.04 },
            });
        };
    }

    // Hipped roof with a deep timber fascia and a raised ridge cap.
    fn roof(self: Site, at: Vec, size: Vec, color: u32) !void {
        const x, const y, const z = at;
        const w = size[0] * 0.5;
        const d = size[2] * 0.5;
        const h = y + size[1];
        const a = self.p(x - w, y, z + d);
        const b = self.p(x + w, y, z + d);
        const c = self.p(x + w, y, z - d);
        const e = self.p(x - w, y, z - d);
        const l = self.p(x - 0.61 * w, h, z);
        const r = self.p(x + 0.61 * w, h, z);
        try self.m.quad(a, b, r, l, color);
        try self.m.tri(b, c, r, tint(color, 0.9));
        try self.m.quad(c, e, l, r, color);
        try self.m.tri(e, a, l, tint(color, 0.9));
        try self.box(.{ x, y - 0.019, z }, .{ 2 * w, 0.038, 2 * d }, timber);
        try self.box(.{ x, h - 0.006, z }, .{ 1.27 * w, 0.02, 0.085 * d }, tint(color, 1.17));
    }

    fn panel(self: Site, x: f32, y: f32, z: f32, w: f32, h: f32, color: u32) !void {
        const a = x - w * 0.5;
        const b = x + w * 0.5;
        try self.m.quad(self.p(a, y, z), self.p(b, y, z), self.p(b, y + h, z), self.p(a, y + h, z), color);
    }

    fn building(self: Site, park: bool) !void {
        const v = self.r.variant;
        if (v == style("statue") or v == style("egg_sculpture")) {
            try self.box(.{ 0, 0.08, 0 }, .{ 0.90, 0.18, 0.71 }, stone);
            try self.box(.{ 0, 0.21, 0 }, .{ 0.76, 0.13, 0.51 }, cream);
            try self.panel(0, 0.17, 0.26, 0.22, 0.09, brass);
            if (v == style("statue")) return self.sculpture(true, 0x426456);
            for ([_]f32{ -0.22, 0, 0.22 }) |x| {
                try self.profile(.{ x, 0.26, if (x == 0) -0.10 else 0.09 }, .{ 0.29, if (x == 0) 0.74 else 0.55, 0.29 }, cream, 7, 0, &.{
                    .{ 0, 0.24, 0 }, .{ 0.33, 0.5, 0.76 }, .{ 0.76, 0.38, 1 }, .{ 1, 0, 1.04 },
                });
            }
            return;
        }
        if (v == style("fossil_display") or (v == style("billboard") and self.r.width > 1.5 * self.r.depth)) {
            for ([_]f32{ -0.34, 0.34 }) |x| {
                try self.box(.{ x, 0.05, 0 }, .{ 0.14, 0.13, 0.30 }, stone);
                try self.box(.{ x, 0.48, 0 }, .{ 0.067, 0.88, 0.14 }, timber);
            }
            try self.box(.{ 0, 0.62, 0 }, .{ 0.91, 0.53, 0.16 }, timber);
            try self.panel(0, 0.40, 0.084, 0.83, 0.43, if (v == style("billboard")) 0x618d96 else stone);
            // Two overlapping ridgelines and the rising sun.
            try self.m.tube(self.p(0.17, 0.69, 0.087), self.p(0.17, 0.69, 0.09), self.r.width * 0.096, self.r.width * 0.096, 10, 0xd2a03c);
            try self.m.tri(self.p(-0.41, 0.40, 0.10), self.p(0.34, 0.40, 0.10), self.p(-0.19, 0.73, 0.10), jade);
            try self.m.tri(self.p(-0.19, 0.40, 0.11), self.p(0.41, 0.40, 0.11), self.p(0.26, 0.60, 0.11), teal);
            return self.roof(.{ 0, 0.91, 0 }, .{ 0.98, 0.09, 0.39 }, sage);
        }
        const stand = v == style("food_stand") or v == style("drinks_stand");
        // The souvenir shop and tunnel hut share a style byte. The hut
        // occupies a deep, narrow lot with a broad, open stairwell.
        const hut = park and v == style("dome_entrance") and self.r.depth > self.r.width;
        const shop = stand or (v == style("souvenir_shop") and !hut) or v == style("restaurant");
        const garage = v == style("maintenance") or v == style("ranger_station") or v == style("bus_depot") or
            (park and (v == style("maintenance_small") or v == style("ranger_station_small")));
        const floors: usize = if (garage) 1 else if (self.r.height > 9) 3 else if (self.r.height > 5.5) 2 else 1;
        const top: f32 = if (floors > 1) 0.84 else 0.74;
        const roof_color: u32 = if (v == style("food_stand")) madder else if (garage) 0x4f6a86 else if (v % 3 == 0) 0x3d6b78 else sage;
        try self.box(.{ 0, 0.04, 0 }, .{ 0.89, 0.13, 0.84 }, stone);
        try self.box(.{ 0, top * 0.5, 0 }, .{ 0.81, top - 0.01, 0.72 }, self.r.rgb);
        try self.box(.{ 0, 0.14, 0 }, .{ 0.83, 0.08, 0.74 }, timber);
        if (park and v == style("hatchery")) {
            // Louvered air handler over the incubation room.
            try self.box(.{ 0, top + 0.026, 0 }, .{ 0.89, 0.052, 0.83 }, timber);
            try self.box(.{ -0.08, 0.896, -0.075 }, .{ 0.37, 0.208, 0.24 }, 0x4f6a86);
            for ([_]f32{ 0.82, 0.86, 0.90, 0.94 }) |y|
                try self.panel(-0.08, y, 0.05, 0.31, 0.022, teal);
        } else if (park and v == style("park_hq")) {
            // A glass cupola over the two-story office.
            try self.roof(.{ 0, top, 0 }, .{ 1, 0.084, 0.95 }, sage);
            try self.box(.{ 0, 0.929, 0 }, .{ 0.29, 0.075, 0.25 }, teal);
            try self.roof(.{ 0, 0.966, 0 }, .{ 0.37, 0.034, 0.31 }, 0x3d6b78);
        } else {
            try self.roof(.{ 0, top, 0 }, .{ 1, 1 - top, 0.95 }, roof_color);
        }
        for ([_]f32{ -1, 1 }) |sign| {
            try self.box(.{ 0.394 * sign, top * 0.5, 0.354 }, .{ 0.035, top, 0.045 }, timber);
            try self.box(.{ sign * 0.405, top * 0.60, 0 }, .{ 0.018, 0.20, 0.45 }, 0x3d6b78);
        }
        if (hut or (park and v == style("tour_station"))) {
            try self.panel(0, 0.075, 0.376, 0.72, 0.625, teal);
            for ([_]f32{ -0.36, 0.36 }) |x|
                try self.box(.{ x, 0.35, 0.438 }, .{ 0.047, 0.7, 0.041 }, timber);
            try self.box(.{ 0, 0.69, 0.42 }, .{ 0.9, 0.05, 0.16 }, if (hut) jade else 0xc68a2e);
            if (hut) {
                for (0..3) |i| {
                    const f: f32 = @floatFromInt(i);
                    try self.box(.{ 0, 0.012 + 0.04 * f, 0.473 - 0.035 * f }, .{ 0.63, 0.04, 0.035 }, stone);
                }
            } else {
                try self.box(.{ 0, 0.17, 0.40 }, .{ 0.033, 0.3, 0.18 }, brass);
                try self.box(.{ 0, 0.32, 0.40 }, .{ 0.049, 0.04, 0.19 }, brass);
            }
        } else if (garage) {
            for ([_]f32{ -0.19, 0.19 }) |x| {
                try self.box(.{ x, 0.315, 0.374 }, .{ 0.33, 0.53, 0.042 }, teal);
                for ([_]f32{ 0.18, 0.29, 0.40, 0.51 }) |y| try self.panel(x, y, 0.399, 0.306, 0.02, sage);
            }
        } else if (shop) {
            try self.panel(0, 0.27, 0.365, 0.68, 0.35, teal);
            try self.box(.{ 0, 0.28, 0.414 }, .{ 0.73, 0.055, 0.18 }, timber);
            for (0..9) |i| {
                const x = @as(f32, @floatFromInt(i)) * 0.084 - 0.378;
                const color: u32 = if (i % 2 == 0) cream else if (v == style("drinks_stand")) teal else madder;
                try self.m.quad(self.p(x, 0.57, 0.51), self.p(x + 0.084, 0.57, 0.51), self.p(x + 0.084, 0.68, 0.36), self.p(x, 0.68, 0.36), color);
                try self.panel(x + 0.042, 0.525, 0.51, 0.084, 0.045, color);
            }
        } else {
            // Dark reveals and high sky reflections give the windows depth.
            const story = (top - 0.14) / @as(f32, @floatFromInt(floors));
            for (0..floors) |i| {
                const y = 0.14 + @as(f32, @floatFromInt(i)) * story;
                for ([_]f32{ -0.255, 0, 0.255 }) |x| {
                    if (i == 0 and x == 0) continue;
                    try self.panel(x, y + 0.19 * story, 0.364, 0.18, 0.49 * story, teal);
                    try self.panel(x, y + 0.45 * story, 0.368, 0.16, 0.19 * story, 0x5f8790);
                    try self.panel(x, y + 0.14 * story, 0.372, 0.195, 0.05 * story, cream);
                }
            }
            try self.box(.{ 0, 0.10 + story * 0.36, 0.38 }, .{ 0.19, 0.72 * story, 0.04 }, teal);
            try self.box(.{ 0, 0.045, 0.45 }, .{ 0.29, 0.09, 0.105 }, stone);
            try self.box(.{ 0, 0.12 + 0.72 * story, 0.42 }, .{ 0.32, 0.035, 0.17 }, roof_color);
            if (park and v == style("first_aid")) {
                try self.panel(0, 0.579, 0.417, 0.105, 0.15, cream);
                try self.panel(0, 0.631, 0.419, 0.075, 0.046, 0xa8432f);
                try self.panel(0, 0.594, 0.421, 0.024, 0.12, 0xa8432f);
                try self.box(.{ 0, 0.65, 0.387 }, .{ 0.109, 0.155, 0.058 }, timber);
            } else if (park and v == style("fossil_museum")) {
                for ([_]f32{ -0.34, -0.16, 0.16, 0.34 }) |x|
                    try self.box(.{ x, 0.367, 0.445 }, .{ 0.044, 0.725, 0.044 }, stone);
                try self.box(.{ 0, 0.688, 0.433 }, .{ 0.82, 0.084, 0.128 }, cream);
            }
        }
    }

    // The topiary and play sculpture are long-necked. The patinated bronze
    // on the plinth has the high frill and paired brow horns of a ceratopsian.
    fn sculpture(self: Site, bronze: bool, color: u32) !void {
        const w = self.r.width;
        const z = self.r.depth;
        const h = self.r.height;
        const hoof: f32 = if (bronze) 0.27 else 0.08;
        try self.m.ellipsoid(self.p(0, 0.54, 0), .{ 0.53 * w, 0.33 * h, 0.32 * z }, self.r.yaw, 7, 3, color);
        for ([_]f32{ -0.14, 0.14 }) |x| {
            for ([_]f32{ -0.076, 0.076 }) |side| {
                try self.m.tube(self.p(x, hoof, side), self.p(x * 0.9, 0.51, side), w * 0.038, w * 0.061, 4, color);
            }
        }
        try self.m.tube(self.p(-0.18, 0.53, 0), self.p(-0.50, if (bronze) 0.46 else 0.19, 0), w * 0.080, 0, 5, color);
        if (bronze) {
            try self.m.ellipsoid(self.p(0.23, 0.74, 0), .{ 0.11 * w, 0.52 * h, 0.41 * z }, self.r.yaw, 8, 3, color);
            try self.m.ellipsoid(self.p(0.32, 0.64, 0), .{ 0.26 * w, 0.24 * h, 0.22 * z }, self.r.yaw, 6, 3, color);
            for ([_]f32{ -0.068, 0.068 }) |side| try self.m.tube(self.p(0.29, 0.72, side), self.p(0.46, 0.92, side), w * 0.032, 0, 4, brass);
        } else {
            try self.m.tube(self.p(0.17, 0.55, 0), self.p(0.32, 0.92, 0), w * 0.084, w * 0.042, 5, color);
            try self.m.ellipsoid(self.p(0.36, 0.92, 0), .{ 0.18 * w, 0.16 * h, 0.14 * z }, self.r.yaw, 5, 3, color);
        }
    }

    fn gate(self: Site) !void {
        // Keep the portal clear through the middle of both ticket houses.
        for ([_]f32{ -0.35, 0.35 }) |x| {
            try self.box(.{ x, 0.08, 0 }, .{ 0.29, 0.18, 0.73 }, stone);
            try self.box(.{ x, 0.33, 0 }, .{ 0.24, 0.58, 0.67 }, self.r.rgb);
            try self.box(.{ x, 0.38, 0 }, .{ 0.246, 0.19, 0.68 }, teal);
            try self.roof(.{ x, 0.61, 0 }, .{ 0.30, 0.16, 0.80 }, sage);
            try self.box(.{ x * 0.61, 0.425, 0.30 }, .{ 0.065, 0.85, 0.085 }, timber);
        }
        try self.box(.{ 0, 0.725, 0.30 }, .{ 0.51, 0.21, 0.085 }, teal);
        try self.roof(.{ 0, 0.85, 0.3 }, .{ 0.65, 0.15, 0.22 }, 0x3d6b78);
        try self.box(.{ 0, 0.65, 0.30 }, .{ 0.52, 0.024, 0.097 }, brass);
        // A brass medallion faces arriving guests.
        try self.m.tube(self.p(0, 0.73, 0.34), self.p(0, 0.73, 0.36), self.r.height * 0.068, self.r.height * 0.054, 10, brass);
    }

    fn lookout(self: Site) !void {
        const tower = self.r.kind == .tower;
        const stop = !tower and self.r.variant == style("bus_stop");
        const deck: f32 = if (tower) 0.73 else if (self.r.variant == style("viewing_platform")) 0.36 else 0.09;
        for ([_]f32{ -0.34, 0.34 }) |x| {
            for ([_]f32{ -0.34, 0.34 }) |z| {
                try self.box(.{ x, 0.41, z }, .{ 0.065, 0.86, 0.065 }, timber);
            }
            if (tower) {
                try self.m.tube(self.p(x, 0.02, -0.34), self.p(-x, deck, -0.34), 0.12, 0.12, 4, timber);
                try self.m.tube(self.p(x, 0.02, 0.34), self.p(-x, deck, 0.34), 0.12, 0.12, 4, timber);
            }
            try self.box(.{ x, deck + 0.093, 0 }, .{ 0.045, 0.032, 0.72 }, brass);
        }
        try self.box(.{ 0, deck - 0.035, 0 }, .{ 0.85, 0.07, 0.85 }, timber);
        try self.box(.{ 0, deck + 0.093, -0.34 }, .{ 0.7, 0.032, 0.05 }, timber);
        if (stop) {
            try self.box(.{ 0, 0.44, -0.34 }, .{ 0.68, 0.70, 0.04 }, self.r.rgb);
            try self.box(.{ 0, 0.24, -0.18 }, .{ 0.59, 0.06, 0.24 }, timber);
        }
        try self.roof(.{ 0, 0.85, 0 }, .{ 1, 0.15, 1 }, if (stop) 0x3d6b78 else sage);
    }

    fn dome(self: Site) !void {
        try self.profile(.{ 0, 0, 0 }, .{ 1, 1, 1 }, stone, 12, 0, &.{
            .{ -0.03, 0.5, 0 }, .{ 0.22, 0.5, 0.88 }, .{ 0.26, 0.45, 1.03 },
        });
        try self.profile(.{ 0, 0, 0 }, .{ 1, 1, 1 }, 0x569398, 12, 0, &.{
            .{ 0.26, 0.45, 0 }, .{ 0.62, 0.39, 0.88 }, .{ 0.89, 0.225, 1.1 }, .{ 1, 0, 1.34 },
        });
        for (0..6) |i| {
            const a = angle(i, 6);
            const x = @cos(a);
            const z = @sin(a);
            const mid = self.p(x * 0.395, 0.62, z * 0.395);
            const top = self.p(x * 0.23, 0.89, z * 0.23);
            try self.m.tube(self.p(x * 0.45, 0.25, z * 0.45), mid, 0.045, 0.045, 3, cream);
            try self.m.tube(mid, top, 0.045, 0.045, 3, cream);
        }
    }

    fn garden(self: Site) !void {
        try self.box(.{ 0, 0.035, 0 }, .{ 0.97, 0.09, 0.97 }, stone);
        for ([_]f32{ -0.32, 0.32 }) |x| {
            for ([_]f32{ -0.32, 0.32 }) |z| {
                try self.crown(.{ x, 0.05, z }, .{ 0.31, 0.44, 0.31 }, leaf);
                try self.profile(.{ x, 0.35, z }, .{ 0.18, 0.22, 0.19 }, if (x == z) madder else 0xd2a03c, 5, 1, &.{
                    .{ 0, 0, 0 }, .{ 0.48, 0.50, 1 }, .{ 1, 0, 1.09 },
                });
            }
        }
        if (self.r.variant == style("topiary")) {
            try self.sculpture(false, jade);
        } else {
            try self.profile(.{ 0, 0, 0 }, .{ 1, 1, 1 }, cream, 9, 0, &.{
                .{ 0.06, 0.21, 0 }, .{ 0.36, 0.25, 0.84 }, .{ 0.36, 0.21, 1 },
            });
            try self.profile(.{ 0, 0, 0 }, .{ 1, 1, 1 }, 0x5f9e8f, 9, 0, &.{
                .{ 0.36, 0.21, 0 }, .{ 0.35, 0, 1 },
            });
            try self.profile(.{ 0, 0, 0 }, .{ 1, 1, 1 }, stone, 7, 0, &.{
                .{ 0.32, 0.06, 0 }, .{ 0.68, 0.033, 0.86 }, .{ 0.86, 0.14, 1 }, .{ 1, 0, 1.05 },
            });
        }
    }

    fn frame(self: Site) !void {
        // An open timber frame on a shallow foundation. Leave a clear line
        // of sight through the front to the materials under the rafters.
        try self.box(.{ 0, 0.04, 0 }, .{ 0.97, 0.11, 0.97 }, stone);
        for ([_]f32{ -0.39, 0.39 }) |x| {
            for ([_]f32{ -0.39, 0.39 }) |z| {
                try self.box(.{ x, 0.51, z }, .{ 0.043, 0.98, 0.043 }, timber);
            }
            try self.box(.{ x, 0.85, 0 }, .{ 0.044, 0.08, 0.88 }, timber);
            try self.box(.{ 0, 0.94, x }, .{ 0.86, 0.08, 0.05 }, timber);
        }
        try self.box(.{ -0.16, 0.21, -0.06 }, .{ 0.37, 0.23, 0.49 }, self.r.rgb);
        try self.box(.{ 0.23, 0.16, -0.06 }, .{ 0.19, 0.13, 0.58 }, sage);
        try self.box(.{ 0, 0.37, 0.416 }, .{ 0.86, 0.135, 0.03 }, 0xc68a2e);
        for (0..7) |i| {
            const x = @as(f32, @floatFromInt(i)) * 0.12 - 0.414;
            try self.m.quad(self.p(x, 0.3025, 0.433), self.p(x + 0.055, 0.3025, 0.433), self.p(x + 0.105, 0.4375, 0.433), self.p(x + 0.05, 0.4375, 0.433), 0x2b231d);
        }
    }

    fn pad(self: Site, park: bool) !void {
        const v = self.r.variant;
        try self.box(.{ 0, 0.035, 0 }, .{ 1, 0.09, 1 }, stone);
        if (park and v == style("dig_pit")) {
            // A fossil spine in pale sand under an open shade canopy.
            try self.box(.{ 0, 0.092, 0 }, .{ 0.84, 0.055, 0.84 }, 0xd8c49a);
            for ([_]f32{ -0.43, 0.43 }) |x| {
                for ([_]f32{ -0.42, 0.42 }) |z|
                    try self.box(.{ x, 0.47, z }, .{ 0.033, 0.83, 0.033 }, timber);
            }
            try self.box(.{ 0, 0.13, 0 }, .{ 0.71, 0.065, 0.048 }, cream);
            for ([_]f32{ -0.18, -0.09, 0, 0.09, 0.18 }) |x|
                try self.box(.{ x, 0.125, 0 }, .{ 0.035, 0.049, 0.52 - @abs(x) }, cream);
            try self.roof(.{ 0, 0.88, -0.31 }, .{ 0.96, 0.12, 0.37 }, 0xc68a2e);
            for ([_]f32{ -0.43, 0.43 }) |x|
                try self.box(.{ x, 0.86, 0.13 }, .{ 0.041, 0.052, 0.66 }, timber);
        } else if (v == style("playground")) {
            try self.sculpture(false, sage);
        } else if (v == style("picnic_area")) {
            for ([_]f32{ -0.22, 0.22 }) |x| {
                try self.box(.{ x, 0.21, 0 }, .{ 0.09, 0.29, 0.36 }, timber);
                try self.box(.{ x, 0.36, 0 }, .{ 0.21, 0.04, 0.54 }, timber);
                for ([_]f32{ -0.15, 0.15 }) |dx| try self.box(.{ x + dx, 0.24, 0 }, .{ 0.075, 0.05, 0.54 }, timber);
            }
            try self.box(.{ -0.22, 0.63, 0 }, .{ 0.023, 0.62, 0.023 }, brass);
            try self.profile(.{ -0.22, 0, 0 }, .{ 0.59, 1, 0.59 }, sage, 10, 0, &.{
                .{ 0.80, 0.5, 0 }, .{ 0.94, 0.32, 1 }, .{ 1, 0, 1.1 },
            });
        } else if (v == style("helipad") or v == style("balloon_field")) {
            try self.profile(.{ 0, 0, 0 }, .{ 1, 1, 1 }, brass, 12, 0, &.{ .{ 0.09, 0.43, 0 }, .{ 0.09, 0.39, 1 } });
            for ([_]f32{ -0.39, 0.39 }) |x| {
                try self.box(.{ x, 0.53, -0.43 }, .{ 0.03, 0.92, 0.03 }, timber);
                try self.box(.{ x, 0.94, -0.43 }, .{ 0.06, 0.12, 0.06 }, madder);
            }
            if (v == style("helipad")) {
                for ([_]f32{ -0.12, 0.12 }) |x| try self.box(.{ x, 0.082, 0 }, .{ 0.068, 0.025, 0.41 }, cream);
                try self.box(.{ 0, 0.082, 0 }, .{ 0.18, 0.025, 0.064 }, cream);
            }
        } else {
            try self.box(.{ 0, 0.26, 0 }, .{ 0.72, 0.39, 0.52 }, timber);
            try self.box(.{ 0, 0.47, 0 }, .{ 0.65, 0.09, 0.44 }, if (v == style("herbivore_feeder")) leaf else self.r.rgb);
            for ([_]f32{ -0.34, 0.34 }) |x| try self.box(.{ x, 0.47, 0 }, .{ 0.05, 0.78, 0.055 }, timber);
            try self.roof(.{ 0, 0.83, 0 }, .{ 0.87, 0.17, 0.70 }, sage);
        }
    }
};

test "every silhouette has finite faces, fits its placement and stays in budget" {
    const t = std.testing;
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const cases = [_]struct { scenery.Kind, []const u8 }{
        .{ .conifer, &.{ 0, 1, 2 } },    .{ .cycad, &.{ 0, 1 } },               .{ .low_plant, &.{ 0, 5 } },                            .{ .broadleaf, &.{ 0, 1, 2 } }, .{ .giant, &.{ 0, 1, 2 } },
        .{ .rock, &.{ 0, 1, 2, 3, 4 } }, .{ .gate, &.{245} },                   .{ .tower, &.{14} },                                    .{ .dome, &.{194} },            .{ .garden, &.{ 118, 173 } },
        .{ .platform, &.{ 2, 84, 93 } }, .{ .pad, &.{ 42, 83, 88, 111, 220 } }, .{ .building, &.{ 5, 59, 62, 64, 74, 166, 208, 233 } },
    };
    var trees: usize = 0;
    var triangles: usize = 0;
    for (cases) |case| {
        for (case[1]) |v| {
            mesh.clear();
            const row: scenery.Row = .{
                .kind = case[0],
                .variant = v,
                .x = 41,
                .y = -0.5,
                .z = 130,
                .width = 5,
                .height = 11,
                .depth = 3,
                .yaw = 0.74,
                .rgb = 0x4d6d3d,
            };
            try add(&mesh, &.{row});
            const n = mesh.vertices.items.len / 3;
            try t.expect(n > 0 and n < 300);
            if (@backingInt(row.kind) < @backingInt(scenery.Kind.rock)) {
                triangles += n;
                trees += 1;
            }
            var height: f32 = 0;
            for (mesh.vertices.items) |vertex| {
                const q = geo.local(.{ 0, 0, 0 }, -row.yaw, geo.sub(vertex.pos, .{ row.x, row.y, row.z }));
                try t.expect(@abs(q[0]) <= 0.60 * row.width and @abs(q[2]) <= 0.60 * row.depth);
                try t.expect(q[1] >= -0.27 * row.height and q[1] <= 1.01 * row.height);
                try t.expectApproxEqAbs(@as(f32, 1), geo.dot(vertex.normal, vertex.normal), 1e-4);
                height = @max(height, q[1]);
            }
            try t.expect(height >= 0.99 * row.height);
        }
    }
    try t.expect(triangles < 80 * trees);
}
