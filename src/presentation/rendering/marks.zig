//! What tools draw on the ground: brush circles, path and fence outlines,
//! building lots, the measuring line. Each area gets a see-through tint
//! under a soft line. The line lights itself, so night and shade do not dim
//! it, and a soft shadow sets it off from pale sand and blossom. From far
//! out it keeps a minimum width on screen. Where trees, buildings or hills
//! are in the way it shows through faintly. Tools queue shapes on
//! `Mesh.marks`. `draw` turns the queue into ribbons that face the camera,
//! once the camera is final.
const std = @import("std");
const geo = @import("mesh.zig");
const Map = @import("park").map.Map;
const Vec = geo.Vec;
const Flat = [2]f64;

/// Bright enough to tell apart in a line two pixels wide.
pub const ready = 0xfff3d2;
pub const applied = 0x6cf0b4;
pub const rejected = 0xff5b3a;
pub const hint = 0x5fe3ea;
pub const gold = 0xffb021;
const shade = 0x0b1712;

/// Vertex alpha of a mark: unlit in zig_world_overlay.gdshader and park.frag.
/// The normal carries its opacity, the place across the ribbon (-1 to 1)
/// and the profile.
pub const tag = -15;
const Profile = enum(u2) { flat, line, shadow };

pub const Style = struct {
    rgb: u32,
    /// Half the width in meters before `slim`, used while it is wider than
    /// the minimum.
    radius: f32,
    /// Light marks are thinner and have no shadow, for many small squares
    /// inside a brush circle.
    light: bool = false,
};

const Path = struct { first: usize, count: usize, closed: bool, style: Style };
const Fill = struct { at: [3]Vec, rgb: u32, opacity: f32 };

pub const Queue = struct {
    points: std.ArrayList(Vec) = .empty,
    paths: std.ArrayList(Path) = .empty,
    fills: std.ArrayList(Fill) = .empty,

    pub fn deinit(q: *Queue, allocator: std.mem.Allocator) void {
        q.points.deinit(allocator);
        q.paths.deinit(allocator);
        q.fills.deinit(allocator);
    }

    pub fn clear(q: *Queue) void {
        q.points.clearRetainingCapacity();
        q.paths.clearRetainingCapacity();
        q.fills.clearRetainingCapacity();
    }
};

/// Half the least width, as a part of the picture's height.
const least = 0.0011;
/// Up close a line is this part of the size its tool asks for.
const slim = 0.6;
/// Ribbons are wider than the line they show, for the soft edges.
const line_width = 1.4;
const shadow_width = 4.0;
const shadow_opacity = 0.8;
const hidden_opacity = 0.5;
const tint = 0.25;
/// Corners are rounded by this part of a cell.
const corner = 0.24;

/// Queue a line through finished points.
pub fn line(mesh: *geo.Mesh, points: []const Vec, closed: bool, style: Style) !void {
    const q = &mesh.marks;
    const first = q.points.items.len;
    for (points) |p| {
        if (q.points.items.len == first or !std.meta.eql(q.points.items[q.points.items.len - 1], p)) try q.points.append(mesh.allocator, p);
    }
    if (closed and q.points.items.len > first + 1 and std.meta.eql(q.points.items[first], q.points.items[q.points.items.len - 1])) _ = q.points.pop();
    const count = q.points.items.len - first;
    if (count < 2) return q.points.shrinkRetainingCapacity(first);
    try q.paths.append(mesh.allocator, .{ .first = first, .count = count, .closed = closed, .style = style });
}

/// The ground or water a tool works on, `x` and `z` in cells.
fn height(map: *const Map, p: Flat) f64 {
    const n: f64 = @floatFromInt(map.n);
    const x = std.math.clamp(p[0], 0, n) * map.cellSize();
    const z = std.math.clamp(p[1], 0, n) * map.cellSize();
    return @max(map.groundY(x, z), map.waterY(x, z));
}

fn place(map: *const Map, p: Flat, y: f64) Vec {
    const cell = map.cellSize();
    return .{ @floatCast(p[0] * cell), @floatCast(y), @floatCast(p[1] * cell) };
}

/// Queue a line over the ground through corners given in cells. It bends
/// smoothly over bumps. A closed line has rounded corners and takes its
/// height just inside them (they run clockwise from above), so it follows
/// the edge of a bridge deck and not the bank below.
pub fn ground(mesh: *geo.Mesh, map: *const Map, corners: []const Flat, closed: bool, style: Style) !void {
    const a = mesh.allocator;
    var flat: std.ArrayList(Flat) = .empty;
    defer flat.deinit(a);
    const n = corners.len;
    for (corners, 0..) |c, i| {
        if (!closed and (i == 0 or i + 1 == n)) {
            try flat.append(a, c);
            continue;
        }
        const before = corners[(i + n - 1) % n];
        const after = corners[(i + 1) % n];
        const in = toward(c, before);
        const out = toward(c, after);
        for (0..5) |k| {
            const t = @as(f64, @floatFromInt(k)) / 4;
            const u = (1 - t) * (1 - t);
            const v = t * t;
            try flat.append(a, .{ c[0] + u * in[0] + v * out[0], c[1] + u * in[1] + v * out[1] });
        }
    }
    try drape(mesh, map, flat.items, closed, style, if (closed) 0.02 else 0);
}

/// From a corner to where its rounding starts.
fn toward(from: Flat, to: Flat) Flat {
    const dx = to[0] - from[0];
    const dz = to[1] - from[1];
    const length = std.math.hypot(dx, dz);
    const part = @min(corner / @max(length, 1e-9), 0.5);
    return .{ dx * part, dz * part };
}

fn drape(mesh: *geo.Mesh, map: *const Map, flat: []const Flat, closed: bool, style: Style, inset: f64) !void {
    const a = mesh.allocator;
    var spots: std.ArrayList(Flat) = .empty;
    defer spots.deinit(a);
    var raw: std.ArrayList(f64) = .empty;
    defer raw.deinit(a);
    const n = flat.len;
    for (0..if (closed) n else n - 1) |i| {
        const p = flat[i];
        const q = flat[(i + 1) % n];
        const dx = q[0] - p[0];
        const dz = q[1] - p[1];
        const length = std.math.hypot(dx, dz);
        if (length < 1e-6) continue;
        const parts: usize = @intFromFloat(@max(1, @ceil(length / 0.34)));
        for (0..parts) |k| {
            const t = @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(parts));
            const at = Flat{ p[0] + dx * t, p[1] + dz * t };
            try spots.append(a, at);
            try raw.append(a, height(map, .{ at[0] - dz / length * inset, at[1] + dx / length * inset }));
        }
    }
    if (!closed) {
        try spots.append(a, flat[n - 1]);
        try raw.append(a, height(map, flat[n - 1]));
    }
    const count = spots.items.len;
    if (count < 2) return;
    // Two passes take the kinks out. The line never sinks below the ground.
    const smooth = try a.alloc(f64, count);
    defer a.free(smooth);
    const points = try a.alloc(Vec, count);
    defer a.free(points);
    for (smooth, 0..) |*y, i| y.* = @max(raw.items[i], blend(raw.items, i, closed, &.{ 6, 4, 1 }));
    const lift = map.cellSize() * 0.06;
    for (points, spots.items, 0..) |*p, at, i| {
        const y = @max(raw.items[i] - lift * 0.5, blend(smooth, i, closed, &.{ 6, 4, 1 }));
        p.* = place(map, at, y + lift);
    }
    try line(mesh, points, closed, style);
}

fn blend(values: []const f64, i: usize, closed: bool, weights: []const f64) f64 {
    var sum = weights[0] * values[i];
    var total = weights[0];
    for (weights[1..], 1..) |w, k| {
        const before = if (i >= k) i - k else if (closed) (i + values.len - k % values.len) % values.len else 0;
        const after = if (i + k < values.len) i + k else if (closed) (i + k) % values.len else values.len - 1;
        sum += w * (values[before] + values[after]);
        total += 2 * w;
    }
    return sum / total;
}

/// A brush circle with its tint, in cells. Clamped at the island's edge
/// just like the brush.
pub fn circle(mesh: *geo.Mesh, map: *const Map, cx: f64, cz: f64, radius: f64, style: Style) !void {
    const edge: f64 = @floatFromInt(map.n);
    var last: [65]Flat = undefined;
    const rings: usize = @intFromFloat(std.math.clamp(@ceil(radius * 1.5), 1, 16));
    for (0..rings + 1) |r| {
        const reach = radius * @as(f64, @floatFromInt(r)) / @as(f64, @floatFromInt(rings));
        var now: [65]Flat = undefined;
        for (&now, 0..) |*p, i| {
            const angle = @as(f64, @floatFromInt(i % 64)) * (std.math.tau / 64.0);
            p.* = .{ std.math.clamp(cx + @cos(angle) * reach, 0, edge), std.math.clamp(cz + @sin(angle) * reach, 0, edge) };
        }
        if (r > 0) for (0..64) |i| {
            try patch(mesh, map, .{ last[i], last[i + 1], now[i + 1], now[i] }, .{ 0, 0 }, style);
        };
        last = now;
    }
    try drape(mesh, map, last[0..64], true, style, 0);
}

/// Tint four corners of ground. Heights come from slightly nearer `middle`
/// when that is set, to stay on the right side of a bridge deck's edge.
fn patch(mesh: *geo.Mesh, map: *const Map, corners: [4]Flat, middle: Flat, style: Style) !void {
    var at: [4]Vec = undefined;
    for (&at, corners) |*v, c| {
        const inside = if (middle[0] == 0 and middle[1] == 0) c else Flat{ c[0] + (middle[0] - c[0]) * 0.02, c[1] + (middle[1] - c[1]) * 0.02 };
        v.* = place(map, c, height(map, inside) + map.cellSize() * 0.03);
    }
    const opacity: f32 = if (style.light) 0.4 else tint;
    for ([_][3]Vec{ .{ at[0], at[1], at[2] }, .{ at[0], at[2], at[3] } }) |t| {
        if (std.meta.eql(t[0], t[1]) or std.meta.eql(t[1], t[2]) or std.meta.eql(t[2], t[0])) continue;
        try mesh.marks.fills.append(mesh.allocator, .{ .at = t, .rgb = style.rgb, .opacity = opacity });
    }
}

pub const Rect = struct {
    x: i64,
    z: i64,
    w: i64,
    d: i64,

    pub fn contains(r: Rect, x: i64, z: i64) bool {
        return x >= r.x and z >= r.z and x < r.x + r.w and z < r.z + r.d;
    }
};

/// One or two rectangles, such as both legs of a path.
pub const Rects = struct {
    items: []const Rect,

    pub fn contains(self: Rects, x: i64, z: i64) bool {
        for (self.items) |r| if (r.contains(x, z)) return true;
        return false;
    }
};

pub fn rect(mesh: *geo.Mesh, map: *const Map, r: Rect, style: Style) !void {
    return region(mesh, map, r, Rects{ .items = &.{r} }, style);
}

const Step = struct { x: i64, z: i64, dir: u2 };
const dirs = [4][2]i64{ .{ 1, 0 }, .{ 0, 1 }, .{ -1, 0 }, .{ 0, -1 } };

/// Tint the cells of `shape` inside `box` and trace around them. Cells that
/// touch share one outline.
pub fn region(mesh: *geo.Mesh, map: *const Map, box: Rect, shape: anytype, style: Style) !void {
    const a = mesh.allocator;
    var edges: std.array_hash_map.Auto(Step, void) = .empty;
    defer edges.deinit(a);
    var z = box.z;
    while (z < box.z + box.d) : (z += 1) {
        var x = box.x;
        while (x < box.x + box.w) : (x += 1) {
            if (!shape.contains(x, z)) continue;
            // Clockwise from above, so the inside is always to the same hand.
            if (!shape.contains(x, z - 1)) try edges.put(a, .{ .x = x, .z = z, .dir = 0 }, {});
            if (!shape.contains(x + 1, z)) try edges.put(a, .{ .x = x + 1, .z = z, .dir = 1 }, {});
            if (!shape.contains(x, z + 1)) try edges.put(a, .{ .x = x + 1, .z = z + 1, .dir = 2 }, {});
            if (!shape.contains(x - 1, z)) try edges.put(a, .{ .x = x, .z = z + 1, .dir = 3 }, {});
        }
    }
    try tintCells(mesh, map, box, shape, style);
    var corners: std.ArrayList(Flat) = .empty;
    defer corners.deinit(a);
    while (edges.count() > 0) {
        corners.clearRetainingCapacity();
        const start = edges.keys()[0];
        var at = start;
        while (true) {
            _ = edges.swapRemove(at);
            const x = at.x + dirs[at.dir][0];
            const y = at.z + dirs[at.dir][1];
            // Turn toward the inside first, which parts cells that only
            // touch at a corner.
            const next = for ([_]u2{ 1, 0, 3 }) |turn| {
                const candidate = Step{ .x = x, .z = y, .dir = at.dir +% turn };
                if (edges.contains(candidate) or std.meta.eql(candidate, start)) break candidate;
            } else break;
            if (next.dir != at.dir) try corners.append(a, .{ @floatFromInt(x), @floatFromInt(y) });
            if (std.meta.eql(next, start)) break;
            at = next;
        }
        if (corners.items.len > 2) try ground(mesh, map, corners.items, true, style);
    }
}

/// Small areas get four patches a cell, to lie close on bumpy ground. Large
/// ones are seen from far out and get one patch for a block of cells.
fn tintCells(mesh: *geo.Mesh, map: *const Map, box: Rect, shape: anytype, style: Style) !void {
    const cells = @as(f64, @floatFromInt(box.w)) * @as(f64, @floatFromInt(box.d));
    const block: i64 = @intFromFloat(@max(1, @ceil(@sqrt(cells / 2500))));
    const halves: usize = if (cells <= 256) 2 else 1;
    var z = box.z;
    while (z < box.z + box.d) : (z += block) {
        var x = box.x;
        while (x < box.x + box.w) : (x += block) {
            const w = @min(block, box.x + box.w - x);
            const d = @min(block, box.z + box.d - z);
            if (block > 1 and full(shape, x, z, w, d)) {
                try tintBlock(mesh, map, x, z, w, d, 1, style);
                continue;
            }
            for (0..@intCast(d)) |k| for (0..@intCast(w)) |i| {
                const cx = x + @as(i64, @intCast(i));
                const cz = z + @as(i64, @intCast(k));
                if (shape.contains(cx, cz)) try tintBlock(mesh, map, cx, cz, 1, 1, halves, style);
            };
        }
    }
}

fn full(shape: anytype, x: i64, z: i64, w: i64, d: i64) bool {
    for (0..@intCast(d)) |k| for (0..@intCast(w)) |i| {
        if (!shape.contains(x + @as(i64, @intCast(i)), z + @as(i64, @intCast(k)))) return false;
    };
    return true;
}

fn tintBlock(mesh: *geo.Mesh, map: *const Map, x: i64, z: i64, w: i64, d: i64, parts: usize, style: Style) !void {
    const x0: f64 = @floatFromInt(x);
    const z0: f64 = @floatFromInt(z);
    const n: f64 = @floatFromInt(parts);
    const dx = @as(f64, @floatFromInt(w)) / n;
    const dz = @as(f64, @floatFromInt(d)) / n;
    const middle = Flat{ x0 + 0.5 * @as(f64, @floatFromInt(w)), z0 + 0.5 * @as(f64, @floatFromInt(d)) };
    for (0..parts) |k| for (0..parts) |i| {
        const px = x0 + dx * @as(f64, @floatFromInt(i));
        const pz = z0 + dz * @as(f64, @floatFromInt(k));
        try patch(mesh, map, .{ .{ px, pz }, .{ px, pz + dz }, .{ px + dx, pz + dz }, .{ px + dx, pz } }, middle, style);
    };
}

const View = struct {
    eye: Vec,
    forward: Vec,
    least: f32,

    fn halfWidth(view: View, at: Vec, radius: f32) f32 {
        return @max(radius * slim, geo.dot(view.forward, geo.sub(at, view.eye)) * view.least);
    }
};

/// How far a shape moves along the line of sight, as a part of its distance.
/// It stays where it is on screen, but wins over the coarser ground and the
/// grass. The faint copy wins over nearly everything in front of it.
const near_fill = 0.008;
const near_shadow = 0.010;
const near_line = 0.012;
const near_hidden = 0.6;

pub fn draw(mesh: *geo.Mesh, camera: *const @import("types.zig").Camera) !void {
    const m = &camera.mvp;
    const view = View{
        .eye = camera.eye,
        .forward = .{ m[3], m[7], m[11] },
        .least = 2 * least / @max(1e-3, @sqrt(m[1] * m[1] + m[5] * m[5] + m[9] * m[9])),
    };
    const q = &mesh.marks;
    defer q.clear();
    // The overlay blends in the order of its triangles: tints, then every
    // shadow, then the lines, then their faint copies on top. A faint copy
    // over its own line changes nothing, so only hidden parts look faint.
    try mesh.vertices.ensureUnusedCapacity(mesh.allocator, q.fills.items.len * 3);
    for (q.fills.items) |f| for (f.at) |at| {
        mesh.vertices.appendAssumeCapacity(vertex(pulled(view, at, near_fill), f.rgb, f.opacity, 0, .flat));
    };
    for (q.paths.items) |p| {
        if (!p.style.light) try ribbon(mesh, view, p, shadow_width, near_shadow, shade, shadow_opacity, .shadow);
    }
    for (q.paths.items) |p| try ribbon(mesh, view, p, if (p.style.light) line_width * 0.6 else line_width, near_line, p.style.rgb, 1, .line);
    for (q.paths.items) |p| {
        if (!p.style.light) try ribbon(mesh, view, p, line_width, near_hidden, p.style.rgb, hidden_opacity, .line);
    }
}

fn pulled(view: View, at: Vec, pull: f32) Vec {
    return geo.add(at, geo.mul(geo.sub(view.eye, at), pull));
}

fn vertex(at: Vec, rgb: u32, opacity: f32, across: f32, profile: Profile) @import("types.zig").Vertex {
    var color = geo.color(rgb);
    color[3] = tag;
    return .{ .pos = at, .normal = .{ opacity, across, @floatFromInt(@backingInt(profile)) }, .color = color };
}

/// One strip along the path. Neighboring pieces share their corners, so a
/// see-through ribbon has no dark joints.
fn ribbon(mesh: *geo.Mesh, view: View, path: Path, scale: f32, pull: f32, rgb: u32, opacity: f32, profile: Profile) !void {
    const points = mesh.marks.points.items[path.first..][0..path.count];
    const n = points.len;
    try mesh.vertices.ensureUnusedCapacity(mesh.allocator, n * 6);
    var first: [2]Vec = undefined;
    var last: [2]Vec = undefined;
    for (0..if (path.closed) n + 1 else n) |k| {
        const i = k % n;
        var pair: [2]Vec = first;
        if (k < n) {
            const at = points[i];
            const sight = geo.sub(view.eye, at);
            const in = if (i > 0 or path.closed) geo.unit(geo.cross(geo.sub(at, points[(i + n - 1) % n]), sight)) else null;
            const out = if (i + 1 < n or path.closed) geo.unit(geo.cross(geo.sub(points[(i + 1) % n], at), sight)) else null;
            const half = view.halfWidth(at, path.style.radius) * scale * (1 - pull);
            var side = geo.unit(geo.add(in orelse out.?, out orelse in.?));
            if (geo.dot(side, side) < 0.5) side = in orelse out.?;
            // Keep the width around a bend, short of a spike.
            const bend = @max(0.6, geo.dot(side, in orelse out.?));
            const across = geo.mul(side, half / bend);
            var center = pulled(view, at, pull);
            // Loose ends reach on by half a width and close the corners
            // where straight pieces meet.
            if (in == null) center = geo.sub(center, geo.mul(geo.unit(geo.sub(points[1], at)), half * 0.5));
            if (out == null) center = geo.add(center, geo.mul(geo.unit(geo.sub(at, points[n - 2])), half * 0.5));
            pair = .{ geo.sub(center, across), geo.add(center, across) };
        }
        if (k == 0) first = pair else {
            for ([_]Vec{ last[0], pair[0], pair[1], last[0], pair[1], last[1] }, [_]f32{ -1, -1, 1, -1, 1, 1 }) |at, across|
                mesh.vertices.appendAssumeCapacity(vertex(at, rgb, opacity, across, profile));
        }
        last = pair;
    }
}

test "a mark keeps its width on screen from far out and never gets thinner than its own size up close" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]f32{ 5, 100, 400 }) |distance| {
        mesh.clear();
        // Looking down -Z with a 90 degree field of view.
        var mvp: [16]f32 = @splat(0);
        mvp[0] = 1;
        mvp[5] = 1;
        mvp[11] = -1;
        const camera = @import("types.zig").Camera{ .mvp = mvp, .eye = .{ 0, 0, distance }, .fog_start = 0, .sky = @splat(0), .fog_end = 0 };
        try mesh.mark(.{ -1, 0, 0 }, .{ 1, 0, 0 }, 0.05, ready);
        try draw(&mesh, &camera);
        try t.expectEqual(0, mesh.marks.paths.items.len);
        // The shadow, the line and its faint copy.
        try t.expectEqual(18, mesh.vertices.items.len);
        for ([_]usize{ 6, 12 }) |i| {
            const strip = mesh.vertices.items[i..];
            const depth = distance - strip[0].pos[2];
            const width = @abs(strip[0].pos[1] - strip[5].pos[1]) / depth;
            try t.expectApproxEqRel(line_width * @max(2 * 0.05 * slim / distance, 4 * least), width, 0.01);
        }
        for (mesh.vertices.items) |v| try t.expectEqual(@as(f32, tag), v.color[3]);
    }
}

test "both legs of a path share one outline over a full tint, and cells that touch at a corner stay apart" {
    const t = std.testing;
    var map: Map = undefined;
    map.init();
    defer map.deinit();
    try @import("../edit.zig").flatIsland(&map, 16);
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const style = Style{ .rgb = ready, .radius = 0.08 };
    const box = Rect{ .x = 2, .z = 3, .w = 6, .d = 6 };
    const legs = Rects{ .items = &.{ .{ .x = 2, .z = 3, .w = 6, .d = 1 }, .{ .x = 7, .z = 4, .w = 1, .d = 5 } } };
    try region(&mesh, &map, box, legs, style);
    try t.expectEqual(1, mesh.marks.paths.items.len);
    try t.expect(mesh.marks.paths.items[0].closed);
    try t.expectApproxEqAbs(@as(f64, 11 * 4), tinted(&mesh), 0.01);
    mesh.clear();
    const apart = Rects{ .items = &.{ .{ .x = 2, .z = 3, .w = 1, .d = 1 }, .{ .x = 3, .z = 4, .w = 1, .d = 1 } } };
    try region(&mesh, &map, box, apart, style);
    try t.expectEqual(2, mesh.marks.paths.items.len);
    mesh.clear();
    // A drag across a whole island stays cheap enough to draw every frame.
    try t.expect(map.n == 16);
    try rect(&mesh, &map, .{ .x = 0, .z = 0, .w = 300, .d = 200 }, style);
    try t.expect(mesh.marks.fills.items.len < 6000);
    mesh.clear();
    try circle(&mesh, &map, 8, 8, 3, style);
    try t.expectApproxEqRel(@as(f64, std.math.pi * 36), tinted(&mesh), 0.01);
}

fn tinted(mesh: *const geo.Mesh) f64 {
    var area: f64 = 0;
    for (mesh.marks.fills.items) |f| area += 0.5 * @abs((f.at[1][0] - f.at[0][0]) * (f.at[2][2] - f.at[0][2]) - (f.at[1][2] - f.at[0][2]) * (f.at[2][0] - f.at[0][0]));
    return area;
}
