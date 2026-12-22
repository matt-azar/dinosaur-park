//! What a click in the park view lands on. Follow the pointer's ray to the
//! bodies as they are drawn, instead of comparing the ground behind the
//! pointer with the spot where an animal stands (Matt, 2026-12-22).
//!
//! Dinosaurs use the posed skin that rifle shots hit. Livestock, people and
//! vehicles use the bounds of their models. Neither needs figures of its own,
//! so a remade model brings its own shape.
const std = @import("std");
const park = @import("park");
const data = @import("../core/assets/model_data.zig");
const geo = @import("rendering/mesh.zig");
const target = @import("../game/wildlife/wild_target.zig");
const wild_pose = @import("wild_pose.zig");
const residents = @import("residents.zig");
const people = @import("people.zig");
const places = @import("places.zig");
const visitor = park.guests;
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Handle = @import("../game/simulation/entities.zig").Handle;
const Library = @import("models.zig").Library;
const Ray = @import("../ui/hud/minimap.zig").Ray;
const Vec = geo.Vec;
const SF = park.animals.SF;

pub const Subject = union(enum) {
    dinosaur: Handle,
    /// The number of a goat or pig. Rows are reused.
    stock: u32,
    guest: struct { party: u32, handle: Handle },
    /// A worker on foot or a vehicle.
    crew: Handle,

    fn animal(s: Subject) bool {
        return s == .dinosaur or s == .stock;
    }
};

pub const Found = struct {
    /// The nearest body under the pointer.
    direct: ?Subject = null,
    /// Without one, the body closest to the pointer within a few pixels.
    animal: ?Subject = null,
    other: ?Subject = null,
    /// The first building the ray enters.
    lot: ?u32 = null,
    /// One it only grazes, past a roof's edge or over an open garden.
    grazed: ?u32 = null,
};

/// How far from a body a click still counts, as a share of its distance.
/// About 13 pixels in a 1080-pixel view, the same as for a flying helicopter.
const slack: f32 = 0.011;

const Near = struct { subject: Subject, gap: f32, depth: f32 };

const Search = struct {
    ray: Ray,
    /// Distance to the ground. Water does not hide a swimmer.
    limit: f32,
    direct: ?Subject = null,
    depth: f32,
    animal: ?Near = null,
    other: ?Near = null,

    fn hit(f: *Search, subject: Subject, depth: f32) void {
        if (depth >= f.depth) return;
        f.depth = depth;
        f.direct = subject;
    }

    /// `gap` is the clear space between the ray and the body in meters.
    fn miss(f: *Search, subject: Subject, gap: f32, depth: f32) void {
        const margin = depth * slack;
        // Beside its feet the ray meets the ground a little before the body.
        if (depth <= 0 or gap > margin or depth > f.limit + 2 + 2 * margin) return;
        const best = if (subject.animal()) &f.animal else &f.other;
        const share = gap / depth;
        if (best.*) |b| if (b.gap <= share) return;
        best.* = .{ .subject = subject, .gap = share, .depth = depth };
    }

    fn reaches(f: *const Search, center: Vec, radius: f32) bool {
        const offset = geo.sub(center, f.ray.eye);
        const depth = @max(0, geo.dot(offset, f.ray.dir));
        const gap = geo.sub(offset, geo.mul(f.ray.dir, depth));
        const reach = radius + depth * slack;
        return geo.dot(gap, gap) <= reach * reach and depth - radius <= f.limit + 2 + 2 * depth * slack;
    }

    /// Test an upright box, turned by `yaw` about `base`.
    fn box(f: *Search, subject: Subject, base: Vec, yaw: f32, b: data.Bounds) void {
        const offset = geo.sub(f.ray.eye, base);
        const eye = geo.local(@splat(0), -yaw, offset);
        const dir = geo.local(@splat(0), -yaw, f.ray.dir);
        var enter: f32 = 0;
        var leave = std.math.inf(f32);
        for (eye, dir, b.min, b.max) |e, d, lo, hi| {
            if (@abs(d) < 1e-7) {
                if (e < lo or e > hi) leave = -1;
                continue;
            }
            const p = (lo - e) / d;
            const q = (hi - e) / d;
            enter = @max(enter, @min(p, q));
            leave = @min(leave, @max(p, q));
        }
        if (enter <= leave) return f.hit(subject, enter);
        // Step between the closest points of the ray and the box. A few
        // rounds settle well within the margin.
        var depth = geo.dot(geo.sub(geo.mul(geo.add(b.min, b.max), 0.5), eye), dir);
        var gap: f32 = 0;
        for (0..12) |_| {
            const at = geo.add(eye, geo.mul(dir, depth));
            var corner = at;
            for (&corner, b.min, b.max) |*v, lo, hi| v.* = std.math.clamp(v.*, lo, hi);
            const apart = geo.sub(at, corner);
            gap = @sqrt(geo.dot(apart, apart));
            depth = geo.dot(geo.sub(corner, eye), dir);
        }
        f.miss(subject, gap, depth);
    }
};

/// Bounds of the drawn model, or of the simple figure used without one.
fn extent(models: ?*const Library, key: []const u8, plain: data.Bounds) data.Bounds {
    const lib = models orelse return plain;
    return lib.extentOf(key) orelse plain;
}

fn scaled(b: data.Bounds, s: Vec) data.Bounds {
    var out = b;
    for (&out.min, &out.max, s) |*lo, *hi, k| {
        lo.* *= k;
        hi.* *= k;
    }
    return out;
}

const figure: data.Bounds = .{ .min = .{ -0.25, 0, -0.2 }, .max = .{ 0.25, 1.75, 0.2 } };
const beast: data.Bounds = .{ .min = .{ -0.2, 0, -0.55 }, .max = .{ 0.2, 0.85, 0.55 } };
const car: data.Bounds = .{ .min = .{ -1.05, 0, -2.1 }, .max = .{ 1.05, 2, 2.1 } };

fn person(f: *Search, models: ?*const Library, subject: Subject, style: people.Style, base: Vec, yaw: f32) void {
    var name: [32]u8 = undefined;
    const key = std.fmt.bufPrint(&name, "people/{d}", .{style.type_id}) catch return;
    f.box(subject, base, yaw, scaled(extent(models, key, figure), style.scale));
}

fn dinosaurs(f: *Search, s: *Sim, models: ?*const Library, alpha: f64) void {
    const pop = &s.population.?;
    const k = pop.herd.kernel;
    for (0..pop.registry.slots(.dinosaur)) |i| {
        const h = pop.registry.handle(.dinosaur, i) orelse continue;
        const e = pop.registry.get(h).?;
        if (!e.visible or e.vehicle != null) continue;
        const d = k.dinoRow(i);
        if (d.has(park.spatial.GONE | park.spatial.CARRIED) or d.walk <= 0) continue;
        const base = residents.dinosaurPosition(d, pop.herd.plans[i].growth.body[3], alpha);
        const radius = 2 * @max(@max(d.head_front, d.tail_back), 3 * @max(d.girth, 0.12));
        if (!f.reaches(base, @floatCast(radius))) continue;
        if (s.catalog == null) {
            // A bare capture has no species to pose.
            const half: f32 = @floatCast(d.girth);
            f.box(.{ .dinosaur = h }, base, @floatCast(d.heading), .{
                .min = .{ -half, 0, @floatCast(-d.tail_back) },
                .max = .{ half, 2 * half, @floatCast(d.head_front) },
            });
            continue;
        }
        const state = if (models) |lib| lib.dinosaurState(h) else null;
        const body = wild_pose.shown(s, i, alpha, state) catch |err| {
            std.log.warn("Cannot pose dinosaur {d} for a click ({s})", .{ i, @errorName(err) });
            continue;
        };
        const line: target.Line = .{
            .origin = .{ f.ray.eye[0], f.ray.eye[1], f.ray.eye[2] },
            .dir = .{ f.ray.dir[0], f.ray.dir[1], f.ray.dir[2] },
        };
        const subject = Subject{ .dinosaur = h };
        var contact: target.Pick = .{ .distance = f.depth };
        body.mesh.cast(body.world, line, i, &contact);
        if (contact.zone != null) {
            f.hit(subject, @floatCast(contact.distance));
        } else {
            const beside = body.mesh.clearance(body.world, line);
            f.miss(subject, beside.gap, beside.depth);
        }
    }
}

fn livestock(f: *Search, s: *Sim, models: ?*const Library, alpha: f64) void {
    const k = s.population.?.herd.kernel;
    const lift = @import("feeder_lift.zig");
    var buf: [64]lift.Lift = undefined;
    const lifts = lift.lifts(s, alpha, &buf);
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.has(SF.SF_GONE) or a.number <= 0) continue;
        var base = geo.between(.{ a.px, a.py, a.pz }, .{ a.x, a.y, a.z }, alpha);
        for (lifts) |*l| base[1] -= l.sink(a.x, a.z);
        if (!f.reaches(base, 4)) continue;
        const size: f32 = @floatCast(std.math.lerp(k.tune.Stock_YOUNG_SIZE, 1.0, a.growth));
        var b = scaled(extent(models, if (a.kind == park.spatial.GOAT) "environment/goat" else "environment/pig", beast), @splat(size));
        if (a.has(SF.SF_DEAD)) {
            // It lies on its side.
            base[1] = @floatCast(park.animals.afloatDead(base[0], base[1], base[2], 0.3 * size));
            const width = b.max[0] - b.min[0];
            const half = 0.5 * (b.max[1] - b.min[1]);
            b.min = .{ -half, 0, b.min[2] };
            b.max = .{ half, width, b.max[2] };
        }
        f.box(.{ .stock = @intFromFloat(a.number) }, base, @floatCast(visitor.lerpAngle(a.pheading, a.heading, alpha)), b);
    }
}

fn crowd(f: *Search, s: *Sim, models: ?*const Library, alpha: f64) void {
    const reg = &s.population.?.registry;
    for (s.visits.parties.items) |*party| {
        for (party.members[0..party.size]) |member| {
            const e = reg.get(member.handle) orelse continue;
            if (!e.visible or e.vehicle != null) continue;
            const i = member.handle.index;
            const row = s.visitors.kernel.d[i * visitor.ROW ..][0..visitor.ROW];
            const base = residents.guestPosition(row, alpha) orelse continue;
            if (!f.reaches(base, 3)) continue;
            person(f, models, .{ .guest = .{ .party = party.id, .handle = member.handle } }, people.guest(s, i), base, @floatCast(row[visitor.SYAW]));
        }
    }
    for (0..reg.slots(.staff)) |i| {
        const h = reg.handle(.staff, i) orelse continue;
        const e = reg.read(h) orelse continue;
        if (!e.visible or e.vehicle != null) continue;
        const base = residents.dutyPosition(e, alpha);
        if (!f.reaches(base, 3)) continue;
        const yaw: f32 = if (e.vx == 0 and e.vz == 0) 0 else @floatCast(std.math.atan2(e.vx, e.vz));
        person(f, models, .{ .crew = h }, people.worker(e.role, if (e.number == 0) h.index else e.number), base, yaw);
    }
    for (0..reg.slots(.vehicle)) |i| {
        const h = reg.handle(.vehicle, i) orelse continue;
        const e = reg.read(h) orelse continue;
        if (!e.visible or e.vehicle != null) continue;
        const base = residents.dutyPosition(e, alpha);
        if (!f.reaches(base, 12)) continue;
        const yaw: f32 = @floatCast(@import("../game/player/owner_ride.zig").yaw(s, h, e));
        // Its rotor spans the whole pad, so aim at the cabin or tail as in
        // flight. `staff.pickFlight` has already tested the ones in the air.
        if (e.role == .helicopter) {
            const actor = s.ops.find(h) orelse continue;
            if (actor.flight.stage != .docked) continue;
            if (@import("staff.zig").airframe(f.ray, base, yaw)) |depth| f.hit(.{ .crew = h }, depth);
            continue;
        }
        const p = places.vehicle(base, yaw);
        const b = if (places.vehicleKey(e.role)) |key| extent(models, key, car) else car;
        f.box(.{ .crew = h }, p.position, p.yaw, b);
    }
}

/// Whether a building stands between the eye and `depth`. A roof seldom
/// fills the top of its bounds, so an animal seen past its edge still counts.
fn covered(s: *const Sim, ray: Ray, depth: f32) bool {
    const catalog = if (s.catalog) |*c| c.data() else return false;
    const m = &park.world.get().map;
    const step: f32 = @floatCast(0.4 * m.cellSize());
    var last: ?u32 = null;
    var top: f64 = 0;
    var t: f32 = 0;
    while (t < depth) : (t += step) {
        const at = geo.add(ray.eye, geo.mul(ray.dir, t));
        const c = m.cellOf(at[0], at[2]);
        if (!m.inBounds(c.x, c.z) or !m.isBuilt(c.x, c.z) or m.isVisitorCell(c.x, c.z)) continue;
        const cell: u32 = @intCast(m.index(c.x, c.z));
        if (last != cell) {
            last = cell;
            top = -std.math.inf(f64);
            const lot = s.buildings.at(catalog, @intCast(c.x), @intCast(c.z)) orelse continue;
            const def = s.buildings.get(lot).?.definition(catalog);
            switch (def.kind) {
                // Open ground, or a deck or glass to see through.
                .helipad, .decor, .rest, .play, .viewing, .tower, .lookout, .dome => continue,
                else => if (def.balloon != null) continue,
            }
            top = 0.75 * @import("../game/player/owner_chase.zig").roofHeight(s, lot);
        }
        if (at[1] < m.groundY(at[0], at[2]) + top) return true;
    }
    return false;
}

/// Find the first building under the pointer by its footprint and drawn
/// height. The ground behind a tall one can lie on another lot. Roofs narrow
/// upward, so near the top only the middle of the footprint counts.
fn buildings(s: *const Sim, ray: Ray, limit: f32, found: *Found) void {
    const catalog = if (s.catalog) |*c| c.data() else return;
    const m = &park.world.get().map;
    const step: f32 = @floatCast(0.4 * m.cellSize());
    var last: ?u32 = null;
    var id: ?u32 = null;
    var top: f64 = 0;
    var open = false;
    var center: [2]f64 = undefined;
    var half: [2]f64 = undefined;
    var t: f32 = 0;
    while (t < limit) : (t += step) {
        const at = geo.add(ray.eye, geo.mul(ray.dir, t));
        const c = m.cellOf(at[0], at[2]);
        if (!m.inBounds(c.x, c.z)) continue;
        const cell: u32 = @intCast(m.index(c.x, c.z));
        if (last != cell) {
            last = cell;
            id = null;
            if (!m.isBuilt(c.x, c.z)) continue;
            const lot = s.buildings.at(catalog, @intCast(c.x), @intCast(c.z)) orelse continue;
            const row = s.buildings.get(lot).?;
            // A building site has not reached its height yet.
            if (s.time.tick < row.ready) continue;
            const def = row.definition(catalog);
            id = lot;
            top = @import("../game/player/owner_chase.zig").roofHeight(s, lot);
            const w, const d = row.size(catalog);
            half = .{ 0.5 * m.cellSize() * @as(f64, @floatFromInt(w)), 0.5 * m.cellSize() * @as(f64, @floatFromInt(d)) };
            center = .{ m.cellSize() * @as(f64, @floatFromInt(row.site.x)) + half[0], m.cellSize() * @as(f64, @floatFromInt(row.site.z)) + half[1] };
            open = def.balloon != null or switch (def.kind) {
                .helipad, .decor, .rest, .play => true,
                else => false,
            };
        }
        const lot = id orelse continue;
        const height = at[1] - m.groundY(at[0], at[2]);
        if (height >= top) continue;
        const middle = @abs(at[0] - center[0]) < 0.7 * half[0] and @abs(at[2] - center[1]) < 0.7 * half[1];
        if (!open and (middle or height < 0.75 * top)) {
            found.lot = lot;
            return;
        }
        if (found.grazed == null) found.grazed = lot;
    }
}

pub fn pick(s: *Sim, models: ?*const Library, ray: Ray, reach: f32) Found {
    if (s.population == null) return .{};
    const m = &park.world.get().map;
    const land = m.raycast(.{ .x = ray.eye[0], .y = ray.eye[1], .z = ray.eye[2] }, .{ .x = ray.dir[0], .y = ray.dir[1], .z = ray.dir[2] }, reach);
    const limit = if (land) |p| geo.dot(geo.sub(.{ p.x, p.y, p.z }, ray.eye), ray.dir) else reach;
    // Feet sink a little into a slope.
    var f = Search{ .ray = ray, .limit = limit, .depth = limit + 0.3 };
    const alpha = s.time.alpha();
    dinosaurs(&f, s, models, alpha);
    if (s.catalog != null) {
        livestock(&f, s, models, alpha);
        crowd(&f, s, models, alpha);
    }
    var found = Found{};
    buildings(s, ray, limit, &found);
    if (f.direct) |subject| if (!covered(s, ray, f.depth)) {
        found.direct = subject;
    };
    if (f.animal) |n| if (!covered(s, ray, n.depth)) {
        found.animal = n.subject;
    };
    if (f.other) |n| if (!covered(s, ray, n.depth)) {
        found.other = n.subject;
    };
    return found;
}
