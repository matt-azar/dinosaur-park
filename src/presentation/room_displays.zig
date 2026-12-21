//! A few furnishings in the room archive were baked with sample contents.
//! Remove just those references at upload, then draw actual inventory from
//! the park. The decorative furniture, cases and collision stay unchanged.
const std = @import("std");
const geo = @import("rendering/mesh.zig");
const data = @import("../core/assets/model_data.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const bounds = @import("rendering/bounds.zig");
const Vec = geo.Vec;
const eq = std.mem.eql;

const Sample = struct {
    low: Vec,
    high: Vec,
    rgb: u32,

    fn contains(self: Sample, v: data.Vertex) bool {
        const color = geo.color(self.rgb);
        for (0..3) |i| {
            if (v.position[i] < self.low[i] or v.position[i] > self.high[i]) return false;
            if (@abs(v.color[i] - color[i]) > 0.001) return false;
        }
        return true;
    }
};

// The samples share a single surface with the furniture. Match *all* three
// corners, including the original vertex paint, to avoid cutting into a
// rack, the glass casing or a similarly colored prop elsewhere in the room.
const lab = [_]Sample{
    .{ .low = .{ -3.66, 0.14, -1.91 }, .high = .{ -3.28, 0.69, 0.21 }, .rgb = 0x8c7251 },
    .{ .low = .{ -3.52, 0.20, -1.77 }, .high = .{ -3.37, 0.75, 0.02 }, .rgb = 0xddd1ad },
};
const journal = [_]Sample{
    .{ .low = .{ 4.42, 0.78, -0.69 }, .high = .{ 4.68, 0.82, -0.35 }, .rgb = 0x512d19 },
    .{ .low = .{ 4.44, 0.81, -0.67 }, .high = .{ 4.66, 0.83, -0.37 }, .rgb = 0xedeadb },
    .{ .low = .{ 4.56, 0.82, -0.66 }, .high = .{ 4.58, 0.83, -0.38 }, .rgb = 0x991e19 },
};
const hatchery = [_]Sample{
    .{ .low = .{ -3.11, 0.54, -1.91 }, .high = .{ -2.79, 0.70, -1.88 }, .rgb = 0x3fcc72 },
    .{ .low = .{ -2.83, 0.90, -2.47 }, .high = .{ -2.47, 1.38, -2.13 }, .rgb = 0xe5ddbc },
    .{ .low = .{ -2.81, 1.46, -2.41 }, .high = .{ -2.49, 1.50, -2.19 }, .rgb = 0xffffb2 },
};

pub fn prepare(a: std.mem.Allocator, key: []const u8, model: *data.Model) !void {
    const samples: []const Sample = if (eq(u8, key, "art/room_lab")) &lab else if (eq(u8, key, "art/room_hatchery")) &hatchery else if (eq(u8, key, "art/room_hq")) &journal else return;
    const surfaces = try a.dupe(data.Surface, model.surfaces);
    const indices = try a.alloc(u32, model.indices.len);
    var end: u32 = 0;
    for (surfaces, 0..) |*surface, index| {
        const start = end;
        const original = model.indices[surface.first..][0..surface.count];
        var i: usize = 0;
        triangles: while (i < original.len) : (i += 3) {
            const tri = original[i..][0..3];
            if (index == 0) {
                for (samples) |sample| {
                    for (tri) |vertex| {
                        if (!sample.contains(model.vertices[vertex])) break;
                    } else continue :triangles;
                }
            }
            @memcpy(indices[end..][0..3], tri);
            end += 3;
        }
        surface.first = start;
        surface.count = end - start;
    }
    model.indices = indices[0..end];
    model.surfaces = surfaces;
}

pub const Contents = struct {
    trays: u8 = 0,
    eggs: u8 = 0,
    young: u8 = 0,
    stops: u8 = 0,
    pages: u8 = 0,
    tooth: bool = false,

    // As in Interior._room_hatchery the lab and hatchery summarize the
    // entire park. Each depot shows only its own line.
    pub fn read(s: *Sim, key: []const u8, lot: u32) !Contents {
        var c = Contents{};
        if (eq(u8, key, "lab")) {
            if (s.research) |*work| {
                for (work.r.species) |sp| {
                    c.trays += @intCast(@min(8 - c.trays, sp.fossils));
                    if (c.trays == 8) break;
                }
            }
        } else if (eq(u8, key, "hatchery")) {
            for (&s.buildings.waiting) |count| {
                c.young += @intCast(@min(3 - c.young, count));
                if (c.young == 3) break;
            }
            outer: for (s.buildings.rows.items) |*e| {
                for (e.eggs) |egg| {
                    if (egg == null) break;
                    c.eggs += 1;
                    if (c.eggs == 4) break :outer;
                }
            }
        } else if (eq(u8, key, "hq")) {
            c.pages = @intCast(@min(15, s.story.written));
            c.tooth = s.story.flags.tooth;
        } else if (eq(u8, key, "depot")) {
            // The derived network can still be cold after a paused load.
            try @import("../game/staff/staff_roster.zig").ensureRoutes(s);
            if (s.network.line(lot)) |line| c.stops = @intCast(@min(8, line.stops.len));
        }
        return c;
    }

    pub fn draw(c: Contents, mesh: *geo.Mesh, key: []const u8, origin: Vec) !void {
        return c.drawWith(mesh, null, key, origin);
    }

    /// Draws the contents with the Blender models in `lib` (a model Library,
    /// or null for the code shapes). Each piece keeps its code shape as the
    /// fallback when its model is missing. `anytype` keeps the Library out
    /// of the unit tests that call `draw`.
    pub fn drawWith(c: Contents, mesh: *geo.Mesh, lib: anytype, key: []const u8, origin: Vec) !void {
        for (0..c.trays) |i| {
            const p = geo.add(origin, .{ -3.47, 0.14 + f(i / 2) * 0.47, -1.5 + f(i % 2) * 1.3 });
            if (try placed(lib, if (i % 3 == 1) "camp/fossil_tray_b" else "camp/fossil_tray_a", bounds.world(p, 0, @splat(1)))) continue;
            try mesh.box(geo.add(p, .{ 0, 0.04, 0 }), .{ 0.36, 0.06, 0.8 }, 0, 0x8c7251);
            const a = geo.add(p, .{ 0, 0.1, -0.25 });
            const b = geo.add(p, .{ 0.05, 0.1, 0.2 });
            try mesh.tube(a, b, 0.058, 0.04, 7, 0xddd1ad);
            try mesh.ellipsoid(a, .{ 0.135, 0.12, 0.10 }, 0, 6, 4, 0xeee0b8);
        }
        if (eq(u8, key, "hatchery")) {
            for (0..4) |i| {
                const p = geo.add(origin, .{ -2.65 + 1.6 * f(i), 0, -2.30 });
                // The three empty incubators already have dark indicators.
                if (i == 0 or i < c.eggs) try mesh.box(geo.add(p, .{ -0.3, 0.62, 0.414 }), .{ 0.30, 0.14, 0.01 }, 0, if (i < c.eggs) 0x3fcc72 else 0x3f4c47);
                if (i >= c.eggs) continue;
                if (!try placed(lib, "camp/incubator_egg", bounds.world(p, 0, @splat(1))))
                    try mesh.ellipsoid(geo.add(p, .{ 0, 1.17, 0 }), .{ 0.34, 0.46, 0.34 }, 0, 14, 9, 0xe5ddbc);
                try mesh.box(geo.add(p, .{ 0, 1.48, 0 }), .{ 0.30, 0.02, 0.20 }, 0, 0xffe6a0);
            }
            for (0..c.young) |i| {
                const p = geo.add(origin, .{ -2.95 + 0.5 * f(i), 0.08, 1.2 + 0.4 * f(i % 2) });
                const yaw = 0.32 * (f(i) - 1);
                if (!try placed(lib, "camp/hatchling", bounds.world(p, yaw, @splat(1)))) try hatchling(mesh, p, yaw);
            }
        }
        if (eq(u8, key, "hq")) {
            const book = geo.add(origin, .{ 4.55, 0.791, -0.52 });
            const thick = 0.025 + f(c.pages) * 0.002;
            // The model is 3.4 cm to the top page: the block grows with the pages.
            if (!try placed(lib, "camp/journal", bounds.world(book, 0, .{ 1, (thick + 0.008) / 0.034, 1 }))) {
                try mesh.box(geo.add(book, .{ 0, thick * 0.5, 0 }), .{ 0.24, thick, 0.32 }, 0, 0x512d19);
                try mesh.box(geo.add(book, .{ 0, thick + 0.004, 0 }), .{ 0.2, 0.008, 0.29 }, 0, 0xedeadb);
                try mesh.box(geo.add(book, .{ 0.02, thick + 0.009, 0 }), .{ 0.006, 0.004, 0.26 }, 0, 0x991e19);
            }
            if (c.tooth) {
                const stand = geo.add(origin, .{ 4.15, 0.791, -0.75 });
                if (try placed(lib, "camp/tooth_stand", bounds.world(stand, 0, @splat(1)))) {
                    _ = try placed(lib, "camp/tooth", standing(geo.add(stand, .{ 0, 0.085, 0 })));
                } else {
                    try mesh.box(geo.add(stand, .{ 0, 0.02, 0 }), .{ 0.12, 0.04, 0.34 }, 0, 0x563724);
                    try mesh.box(geo.add(stand, .{ 0, 0.06, 0 }), @splat(0.05), 0, 0x9e804c);
                    try mesh.tube(geo.add(stand, .{ 0, 0.085, 0 }), geo.add(stand, .{ 0, 0.385, 0.055 }), 0.04, 0.004, 10, 0xe5e0cc);
                }
            }
        }
        for (0..c.stops) |i| {
            const x = -2.7 + f(i) * 2.4 / f(@max(c.stops - 1, 1));
            try mesh.box(geo.add(origin, .{ x, 2, -2.68 }), .{ 0.14, 0.14, 0.01 }, 0, 0xd83326);
        }
    }
};

fn placed(lib: anytype, key: []const u8, m: data.Mat4) !bool {
    if (@TypeOf(lib) == @TypeOf(null)) return false;
    return lib.furnishing(key, m);
}

/// The tooth model is the story clue's (1.5 m along its curve, leaning
/// toward +z from the root). On the office stand it is a fifth of that,
/// tipped back so its point is over the plinth as the code tooth was.
fn standing(at: Vec) data.Mat4 {
    const s = 0.2;
    const a = -0.49;
    return .{ s, 0, 0, 0, 0, s * @cos(a), s * @sin(a), 0, 0, -s * @sin(a), s * @cos(a), 0, at[0], at[1], at[2], 1 };
}

fn f(v: usize) f32 {
    return @floatFromInt(v);
}

// The low nursery pen holds the small olive sauropod figures from the
// original hatchery. The cream underside continues onto the muzzle.
fn hatchling(mesh: *geo.Mesh, p: Vec, yaw: f32) !void {
    const olive = 0x6b6a42;
    const cream = 0xb2a883;
    try mesh.ellipsoid(geo.local(p, yaw, .{ 0, 0.143, 0 }), .{ 0.274, 0.236, 0.34 }, yaw, 10, 6, olive);
    try mesh.ellipsoid(geo.local(p, yaw, .{ 0, 0.125, 0.06 }), .{ 0.24, 0.186, 0.26 }, yaw, 8, 5, cream);
    try mesh.ellipsoid(geo.local(p, yaw, .{ 0, 0.234, 0.118 }), .{ 0.136, 0.30, 0.144 }, yaw, 8, 6, olive);
    try mesh.ellipsoid(geo.local(p, yaw, .{ 0, 0.35, 0.16 }), .{ 0.162, 0.138, 0.210 }, yaw, 10, 6, olive);
    try mesh.ellipsoid(geo.local(p, yaw, .{ 0, 0.334, 0.224 }), .{ 0.132, 0.08, 0.124 }, yaw, 8, 5, cream);
    try mesh.tube(geo.local(p, yaw, .{ 0, 0.15, -0.1 }), geo.local(p, yaw, .{ 0, 0.095, -0.33 }), 0.088, 0.01, 8, olive);
    for ([_]f32{ -1, 1 }) |side| {
        const eye = geo.local(p, yaw, .{ side * 0.057, 0.366, 0.209 });
        try mesh.ellipsoid(eye, @splat(0.036), yaw, 7, 4, 0x2b231d);
        try mesh.ellipsoid(geo.local(eye, yaw, .{ 0, 0.008, 0.014 }), @splat(0.01), yaw, 5, 3, 0xfff6da);
        for ([_]f32{ -0.084, 0.094 }) |z| {
            const foot = geo.local(p, yaw, .{ side * 0.079, 0, z });
            try mesh.tube(foot, geo.add(foot, .{ 0, 0.12, 0 }), 0.047, 0.053, 8, 0x61603c);
        }
    }
}
