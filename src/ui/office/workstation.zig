//! The computer at the owner's chair in headquarters. The CRT has a
//! 260 x 208 mm raster. Its face and our seated view are parallel.
const std = @import("std");
const rooms = @import("../../game/buildings/rooms.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const geo = @import("../../presentation/rendering/mesh.zig");
const camera = @import("../../presentation/rendering/camera.zig");
const hud = @import("../hud/hud.zig");
const clay = @import("../clay.zig");

const width = 0.260;
const distance = 0.44;

// Use the player's computer, not the one on the secretary's desk. In
// model space the middle of the curved glass is 64 mm in front of the
// origin. The lit surface sits just clear of the high point.
const monitor = blk: {
    @setEvalBranchQuota(5000);
    for (@import("content").rooms.find("park_hq").?.fixtures) |prop| {
        if (std.mem.eql(u8, prop.key, "office_computer") and prop.xf[6] == 1)
            break :blk geo.Vec{ prop.xf[9] + 0.066, prop.xf[10] + 0.2805, prop.xf[11] + 0.019 };
    }
    @compileError("Check the position of the HQ computer");
};

fn center(s: *const Simulation) geo.Vec {
    const origin = rooms.current(s).?.origin;
    return geo.add(.{ @floatCast(origin[0]), @floatCast(origin[1]), @floatCast(origin[2]) }, monitor);
}

pub fn focus(orbit: *camera.Orbit, s: *const Simulation, aspect: f32) void {
    const span = @max(0.26, 0.32 / aspect);
    orbit.* = .{
        .extent = orbit.extent,
        .target = geo.add(center(s), .{ distance, 0, 0 }),
        .distance = 0,
        .yaw = std.math.pi / 2.0,
        .pitch = 0,
        .vertical_fov = std.math.atan(span * (0.5 / distance)) * (360.0 / std.math.pi),
    };
}

// Begin a layer without allocating a second mesh. All new vertices and
// actions share one transform. Hover operates in the same local pixels.
pub const Layer = struct {
    vertex: usize,
    hit: usize,
    mouse: @Vector(2, f32),
    x: f32 = 0,
    y: f32 = 0,
    scale: f32 = 0,

    pub fn begin(c: hud.Canvas) Layer {
        return .{ .vertex = c.mesh.vertices.items.len, .hit = c.ui.used, .mouse = c.ui.mouse };
    }

    fn place(l: *Layer, ui: *hud.Ui, x: f32, y: f32, scale: f32) void {
        l.x = x;
        l.y = y;
        l.scale = scale;
        ui.mouse = .{ (l.mouse[0] - x) / scale, (l.mouse[1] - y) / scale };
    }

    // The first plate gives the actual window bounds, including reports
    // anchored to the right edge or offset by a park toolbar.
    pub fn window(l: *Layer, c: hud.Canvas, x: f32, y: f32, w: f32, h: f32) void {
        if (l.scale != 0) return;
        const bounds = (clay.Rect{ .w = 800, .h = 600 }).inset(12, 12);
        const scale = @min(1.22, bounds.w / w, bounds.h / h);
        const frame = clay.anchor(bounds, w * scale, h * scale, .center, .center);
        l.place(c.ui, frame.x - x * scale, frame.y - y * scale, scale);
    }

    pub fn end(l: Layer, c: hud.Canvas, parent: hud.Canvas) void {
        c.ui.mouse = l.mouse;
        const sx = c.width * l.scale / parent.width;
        const sy = c.height * l.scale / parent.height;
        const x0 = 2 * l.x / parent.width + sx - 1;
        const y0 = 1 - 2 * l.y / parent.height - sy;
        for (c.mesh.vertices.items[l.vertex..]) |*v| {
            v.pos[0] = x0 + v.pos[0] * sx;
            v.pos[1] = y0 + v.pos[1] * sy;
        }
        for (c.ui.hits[l.hit..c.ui.used]) |*hit| {
            const r = &hit.rect;
            r.x = l.x + r.x * l.scale;
            r.y = l.y + r.y * l.scale;
            r.w *= l.scale;
            r.h *= l.scale;
        }
    }
};

pub fn draw(c: hud.Canvas, s: *Simulation, info: hud.Info, orbit: camera.Orbit) !void {
    const cam = orbit.camera(c.width / c.height);
    const face = center(s);
    const mid = camera.projected(cam, face);
    const right = camera.projected(cam, geo.add(face, .{ 0, 0, -width * 0.5 }));
    const scale = (right[0] - mid[0]) * c.width / 800;
    if (scale <= 0) return;
    _ = c.area(0, 0, c.width, c.height, .block);
    var screen = Layer.begin(c);
    screen.place(c.ui, (1 + mid[0]) * c.width * 0.5 - 400 * scale, (1 - mid[1]) * c.height * 0.5 - 320 * scale, scale);
    const desktop = hud.Canvas{ .mesh = c.mesh, .width = 800, .height = 640, .ui = c.ui };
    defer screen.end(desktop, c);
    try @import("office.zig").draw(desktop, s, info);
}

// Keep a physical monitor in diagnostic builds without the room art.
// The power light and the lower ventilation slots are ordinary scene
// geometry and remain on the same machine when the player stands up.
// With the room art they are a model (tools/blender/props/shapes_gear.py
// monitor_vents) about the screen's center when the pack has it. `models`
// is the optional model Library (anytype keeps it out of unit tests).
pub fn hardware(mesh: *geo.Mesh, models: anytype, s: *const Simulation, furnished: bool) !void {
    const face = center(s);
    if (furnished) if (models) |lib| {
        const at: [16]f32 = .{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, face[0], face[1], face[2], 1 };
        if (try lib.furnishing("camp/monitor_vents", at)) return;
    };
    if (!furnished) {
        try mesh.box(geo.add(face, .{ -0.078, -0.150, 0 }), .{ 0.33, 0.048, 0.36 }, 0, 0xd2c8ac);
        try mesh.box(geo.add(face, .{ -0.117, 0, 0 }), .{ 0.238, 0.272, 0.327 }, 0, 0xd9d0b7);
        try mesh.box(face, .{ 0.008, 0.223, 0.269 }, 0, 0x133734);
    }
    for (0..11) |i| {
        const index: f32 = @floatFromInt(i);
        // The original housing curves slightly across the lower edge.
        const x = if (furnished) -0.009 + index * 0.00014 else 0.002;
        try mesh.box(geo.add(face, .{ x, -0.121, 0.109 - index * 0.004 }), .{ 0.0016, 0.0065, 0.0014 }, 0, 0x615849);
    }
    const light: f32 = if (furnished) -0.0085 else 0.0023;
    try mesh.box(geo.add(face, .{ light, -0.121, -0.105 }), .{ 0.0016, 0.0048, 0.010 }, 0, 0x5d5849);
    try mesh.box(geo.add(face, .{ light + 0.0009, -0.121, -0.105 }), .{ 0.0005, 0.0028, 0.0085 }, 0, 0x8cf054);
}
