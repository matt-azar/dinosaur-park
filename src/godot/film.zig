//! Finding and following a subject for `tools/film.sh`, which pictures one
//! animal, person, vehicle, building or spot while the game runs. Testing
//! only: nothing here runs in normal play (godot/scripts/film.gd calls it).
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const Scene = @import("../view.zig").Scene;
const Handle = @import("../game/simulation/entities.zig").Handle;
const residents = @import("../presentation/residents.zig");
const played = @import("../game/player/played_animal.zig");
const Orbit = @import("../presentation/rendering/camera.zig").Orbit;
const State = @import("../game/dinosaurs/behavior.zig").State;
const Vec = [3]f32;

/// What the camera follows. Handles and livestock numbers outlast a reused row.
pub const Subject = union(enum) {
    dinosaur: Handle,
    stock: u32,
    /// A guest, worker or vehicle.
    body: Handle,
    /// A building's lot number.
    lot: u32,
    spot: Vec,
};

/// Where the subject is drawn, and how much room it takes.
const Pose = struct { at: Vec, yaw: f32 = 0, reach: f32, height: f32 };

pub const Angle = enum { side, front, back, quarter, above, foot };

pub var subject: ?Subject = null;
/// How the camera stands to the subject: bearing, height and distance.
const Stand = struct { yaw: f32, pitch: f32, distance: f32 };
/// The followed point and stand, eased so steps and turns do not shake them.
var aim: ?struct { at: Vec, now: Stand, want: Stand } = null;
var text: [256]u8 = undefined;

pub fn reset() void {
    subject = null;
    aim = null;
}

fn lower(buf: []u8, s: []const u8) []const u8 {
    const n = @min(buf.len, s.len);
    return std.ascii.lowerString(buf[0..n], s[0..n]);
}

fn stockRow(scene: *Scene, number: u32) ?*an.Stock {
    const k = scene.world.population.?.herd.kernel;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (!a.has(an.SF.SF_GONE) and a.number == @as(f64, @floatFromInt(number))) return a;
    }
    return null;
}

fn building(scene: *Scene, id: u32) ?usize {
    for (scene.world.buildings.rows.items, 0..) |e, i| if (e.id == id) return i;
    return null;
}

fn pose(scene: *Scene, s: Subject) ?Pose {
    const w = scene.world;
    const alpha = w.time.alpha();
    switch (s) {
        .spot => |p| return .{ .at = p, .reach = 12, .height = 2 },
        .lot => |id| {
            const e = &w.buildings.rows.items[building(scene, id) orelse return null];
            const m = &park.world.get().map;
            const size = @import("../game/buildings/building_site.zig").dimensions(e.definition(w.catalog.?.data()), e.site.rotation);
            const cell = m.cellSize();
            const wide = cell * @as(f64, @floatFromInt(size[0]));
            const deep = cell * @as(f64, @floatFromInt(size[1]));
            const x = cell * @as(f64, @floatFromInt(e.site.x)) + 0.5 * wide;
            const z = cell * @as(f64, @floatFromInt(e.site.z)) + 0.5 * deep;
            return .{
                .at = .{ @floatCast(x), @floatCast(m.groundY(x, z)), @floatCast(z) },
                .yaw = @as(f32, @floatFromInt(e.site.rotation)) * std.math.pi / 2,
                .reach = @floatCast(@max(wide, deep)),
                .height = @floatCast(0.4 * @max(wide, deep)),
            };
        },
        .dinosaur => |h| {
            const p = &w.population.?;
            if (!p.registry.contains(h)) return null;
            const d = p.herd.kernel.dinoRow(h.index);
            if (d.has(sp.GONE)) return null;
            return .{
                .at = residents.dinosaurPosition(d, p.herd.plans[h.index].growth.body[3], alpha),
                .yaw = @floatCast(park.guests.lerpAngle(d.pheading, d.heading, alpha)),
                .reach = @floatCast(@max(0.8, d.head_front + d.tail_back)),
                // Girth is 55 percent of hip height (Orbit.track).
                .height = @floatCast(@max(0.4, d.girth * 1.5 / 0.55)),
            };
        },
        .stock => |n| {
            const a = stockRow(scene, n) orelse return null;
            return .{
                .at = .{ @floatCast(std.math.lerp(a.px, a.x, alpha)), @floatCast(std.math.lerp(a.py, a.y, alpha)), @floatCast(std.math.lerp(a.pz, a.z, alpha)) },
                .yaw = @floatCast(park.guests.lerpAngle(a.pheading, a.heading, alpha)),
                .reach = 1.6,
                .height = 0.9,
            };
        },
        .body => |h| {
            const e = w.population.?.registry.read(h) orelse return null;
            if (!e.visible) return null;
            const yaw: f32 = if (e.vx == 0 and e.vz == 0) 0 else @floatCast(std.math.atan2(e.vx, e.vz));
            const vehicle = h.kind == .vehicle;
            const at = if (h.kind == .guest) blk: {
                const row = w.visitors.kernel.d[h.index * park.guests.ROW ..][0..park.guests.ROW];
                break :blk residents.guestPosition(row, alpha) orelse return null;
            } else residents.dutyPosition(e, alpha);
            return .{ .at = at, .yaw = yaw, .reach = if (vehicle) 6 else 2.2, .height = if (vehicle) 2.2 else 1.8 };
        },
    }
}

fn stockState(a: *const an.Stock) []const u8 {
    inline for (@typeInfo(an.ST).@"struct".decl_names) |name| {
        if (@field(an.ST, name) == @as(i64, @intFromFloat(a.state))) return name[3..];
    }
    return "";
}

/// What an animal is doing, in words `wait` can look for.
fn doing(scene: *Scene, s: Subject, buf: []u8) []const u8 {
    var out = std.Io.Writer.fixed(buf);
    switch (s) {
        .dinosaur => |h| {
            const p = &scene.world.population.?;
            if (!p.registry.contains(h)) return "gone";
            const d = p.herd.kernel.dinoRow(h.index);
            const wild = &p.herd.plans[h.index].wild;
            if (d.has(sp.DEAD)) return "dead";
            const state = std.enums.fromInt(State, @as(u8, @intFromFloat(d.state)));
            out.writeAll(if (state) |v| @tagName(v) else "unknown") catch {};
            if (d.has(sp.STALKING)) out.writeAll(" stalking") catch {};
            if (d.has(sp.ASLEEP)) out.writeAll(" tranquilized") catch {};
            if (d.has(sp.IN_WATER)) out.writeAll(" in_water") catch {};
            if (wild.airborne) out.writeAll(" flying") catch {};
            if (wild.air.stray == .stoop) out.writeAll(" swooping") catch {};
            const load = @import("../game/wildlife/flyer_load.zig");
            if (load.of(&p.herd, h.index)) |l| out.writeAll(if (l.phase == .pinned) " holding" else " carrying") catch {};
            if (wild.manual.action != .none) out.print(" {s}", .{@tagName(wild.manual.action)}) catch {};
        },
        .stock => |n| {
            const a = stockRow(scene, n) orelse return "gone";
            if (a.has(an.SF.SF_DEAD)) return "dead";
            var low: [32]u8 = undefined;
            out.writeAll(lower(&low, stockState(a))) catch {};
        },
        .body, .lot, .spot => {},
    }
    return out.buffered();
}

fn speciesOf(scene: *Scene, h: Handle) ?*const @import("content").species.Species {
    const data = (scene.world.catalog orelse return null).data();
    const id = scene.world.population.?.herd.plans[h.index].wild.species;
    return if (id < data.species.len) &data.species[id] else null;
}

fn named(want: []const u8, name: []const u8) bool {
    var low: [96]u8 = undefined;
    return want.len > 0 and std.mem.indexOf(u8, lower(&low, name), want) != null;
}

/// One of several comma-separated words is in `have`. No words: always.
fn matches(words: []const u8, have: []const u8) bool {
    if (words.len == 0) return true;
    var it = std.mem.tokenizeScalar(u8, words, ',');
    while (it.next()) |word| if (std.mem.indexOf(u8, have, word) != null) return true;
    return false;
}

const Hunt = struct {
    scene: *Scene,
    want: []const u8,
    when: []const u8,
    left: usize,
    found: ?Subject = null,

    fn offer(self: *Hunt, s: Subject) bool {
        var buf: [128]u8 = undefined;
        if (self.when.len > 0 and !matches(self.when, doing(self.scene, s, &buf))) return false;
        if (pose(self.scene, s) == null) return false;
        if (self.left > 0) {
            self.left -= 1;
            return false;
        }
        self.found = s;
        return true;
    }

    fn animals(self: *Hunt, grown: bool) bool {
        const p = &(self.scene.world.population orelse return false);
        const dead_wanted = std.mem.indexOf(u8, self.when, "dead") != null;
        for (0..p.registry.slots(.dinosaur)) |i| {
            const h = p.registry.handle(.dinosaur, i) orelse continue;
            const e = p.registry.get(h).?;
            const d = p.herd.kernel.dinoRow(i);
            if (!e.visible or e.vehicle != null or d.has(sp.GONE | sp.CARRIED)) continue;
            if (d.has(sp.DEAD) and !dead_wanted) continue;
            if (grown != (d.growth >= 0.8)) continue;
            const kind = speciesOf(self.scene, h) orelse continue;
            const wild = &p.herd.plans[i].wild;
            const fits = named(self.want, kind.id) or named(self.want, kind.name) or
                std.mem.eql(u8, self.want, @tagName(kind.diet)) or
                std.mem.eql(u8, self.want, "dinosaur") or
                (wild.name_len > 0 and named(self.want, wild.label()));
            if (fits and self.offer(.{ .dinosaur = h })) return true;
        }
        const k = p.herd.kernel;
        for (k.s_live, 0..) |live, i| {
            if (live == 0) continue;
            const a = k.stockRow(i);
            if (a.has(an.SF.SF_GONE) or a.number <= 0) continue;
            if (a.has(an.SF.SF_DEAD) and !dead_wanted) continue;
            if (grown != (a.growth >= 0.8)) continue;
            const kind = if (a.kind == sp.GOAT) "goat" else "pig";
            if ((std.mem.eql(u8, self.want, kind) or std.mem.eql(u8, self.want, "livestock")) and
                self.offer(.{ .stock = @intFromFloat(a.number) })) return true;
        }
        return false;
    }

    fn rest(self: *Hunt) bool {
        const w = self.scene.world;
        if (w.catalog) |*catalog| for (w.buildings.rows.items) |*e| {
            const b = e.definition(catalog.data());
            if ((named(self.want, b.id) or named(self.want, b.name)) and self.offer(.{ .lot = e.id })) return true;
        };
        const p = &(w.population orelse return false);
        for ([_]@TypeOf(@as(Handle, undefined).kind){ .guest, .staff, .vehicle }) |kind| {
            for (0..p.registry.slots(kind)) |i| {
                const h = p.registry.handle(kind, i) orelse continue;
                const e = p.registry.read(h) orelse continue;
                if (!e.visible or e.vehicle != null) continue;
                const fits = std.mem.eql(u8, self.want, @tagName(kind)) or std.mem.eql(u8, self.want, @tagName(e.role));
                if (fits and self.offer(.{ .body = h })) return true;
            }
        }
        return false;
    }
};

/// The subject called `want`: a species, an animal's own name, a diet,
/// "goat", "guest", "ranger", a building, or a spot as "X,Z" in meters.
/// Living adults come first. `nth` skips that many. With `when` it must
/// also be doing one of those things (`doing`).
pub fn find(scene: *Scene, want_raw: []const u8, when: []const u8, nth: usize) bool {
    var low: [96]u8 = undefined;
    const want = lower(&low, want_raw);
    aim = null;
    subject = null;
    if (std.mem.indexOfScalar(u8, want, ',')) |comma| {
        const x = std.fmt.parseFloat(f64, want[0..comma]) catch return false;
        const z = std.fmt.parseFloat(f64, want[comma + 1 ..]) catch return false;
        const m = &park.world.get().map;
        subject = .{ .spot = .{ @floatCast(x), @floatCast(@max(m.water_level, m.groundY(x, z))), @floatCast(z) } };
        return true;
    }
    var hunt: Hunt = .{ .scene = scene, .want = want, .when = when, .left = nth };
    if (hunt.animals(true) or hunt.animals(false) or hunt.rest()) subject = hunt.found;
    return subject != null;
}

/// Runs the park undrawn until a subject fits, at most `ticks`. Returns the
/// ticks it took, or -1.
pub fn wait(scene: *Scene, want: []const u8, when: []const u8, nth: usize, ticks: usize) !i64 {
    for (0..ticks + 1) |t| {
        if (find(scene, want, when, nth)) return @intCast(t);
        if (t < ticks) try scene.world.step();
    }
    return -1;
}

/// The top of the subject, for the marker over it.
pub fn top(scene: *Scene) ?Vec {
    const p = pose(scene, subject orelse return null) orelse return null;
    return .{ p.at[0], p.at[1] + 1.05 * p.height + 0.15, p.at[2] };
}

/// Runs the park undrawn.
pub fn run(scene: *Scene, ticks: usize) !void {
    for (0..ticks) |_| try scene.world.step();
}

/// Makes the subject want something now: "hungry", "thirsty", "tired", "thin"
/// or "lame".
pub fn need(scene: *Scene, what: []const u8) bool {
    switch (subject orelse return false) {
        .dinosaur => |h| {
            const herd = &scene.world.population.?.herd;
            const d = herd.kernel.dinoRow(h.index);
            if (std.mem.eql(u8, what, "hungry")) d.hunger = 0.95 //
            else if (std.mem.eql(u8, what, "thirsty")) d.thirst = 0.95 //
            else if (std.mem.eql(u8, what, "thin")) herd.plans[h.index].flesh = 0.1 //
            else if (std.mem.eql(u8, what, "lame")) d.lame = 0.9 //
            else if (std.mem.eql(u8, what, "tired")) herd.plans[h.index].fatigue = 0.95 //
            else return false;
            // Its next meal would otherwise wait out the last hunt's rest.
            d.hunt_rest = 0;
        },
        .stock => |n| {
            const a = stockRow(scene, n) orelse return false;
            const body = &scene.world.population.?.herd.stock.bodies[@import("../game/dinosaurs/animal_control.zig").stockRow(scene.world, n) orelse return false];
            if (std.mem.eql(u8, what, "thin")) body.flesh = 0.1 //
            else if (std.mem.eql(u8, what, "lame")) body.lame = 0.9 //
            else if (std.mem.eql(u8, what, "hungry")) a.hunger = 0.95 //
            else if (std.mem.eql(u8, what, "thirsty")) a.thirst = 0.95 //
            else if (std.mem.eql(u8, what, "tired")) scene.world.population.?.herd.kernel.stock_tired.items[@import("../game/dinosaurs/animal_control.zig").stockRow(scene.world, n).?] = 0.95 //
            else return false;
        },
        else => return false,
    }
    return true;
}

/// Hands the subject to the player, for pictures from its own camera.
pub fn take(scene: *Scene, first: bool) !void {
    const target: played.Target = switch (subject orelse return error.NoSubject) {
        .dinosaur => |h| .{ .dinosaur = h },
        .stock => |n| .{ .stock = n },
        else => return error.NotAnAnimal,
    };
    try scene.world.submit(.{ .animal = .{ .take = target } });
    if (first != played.first(scene.world)) try scene.world.submit(.{ .animal = .view });
}

/// The worse of the views of its two ends: a head behind a tree is no picture.
fn blocked(from: Orbit, stand: Stand, own_lot: bool, reach: f32) f32 {
    var worst: f32 = 0;
    for ([_]f32{ -0.3, 0.3 }) |end| {
        var orbit = from;
        orbit.target[0] += end * reach * @sin(facing);
        orbit.target[2] += end * reach * @cos(facing);
        worst = @max(worst, between(orbit, stand, own_lot, reach));
    }
    return worst;
}

/// How much stands between the eye and a point: hills, buildings and fences
/// block, trees thin out the view.
fn between(from: Orbit, stand: Stand, own_lot: bool, reach: f32) f32 {
    const m = &park.world.get().map;
    var orbit = from;
    orbit.yaw = stand.yaw;
    orbit.pitch = stand.pitch;
    orbit.distance = stand.distance;
    const eye = orbit.camera(16.0 / 9.0).eye;
    const steps: usize = @intFromFloat(@ceil(orbit.distance / 0.5));
    var sum: f32 = 0;
    var last: ?[2]i64 = null;
    for (0..steps) |i| {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
        const at: Vec = .{ std.math.lerp(eye[0], orbit.target[0], t), std.math.lerp(eye[1], orbit.target[1], t), std.math.lerp(eye[2], orbit.target[2], t) };
        const c = m.cellOf(at[0], at[2]);
        if (!m.inBounds(c.x, c.z)) continue;
        const above = at[1] - @as(f32, @floatCast(m.groundY(at[0], at[2])));
        const beside = (1 - t) * orbit.distance < 0.5 * reach;
        if (above < 0 and !beside) sum += 2;
        const cell = [2]i64{ c.x, c.z };
        if (last) |old| {
            if (std.meta.eql(old, cell)) continue;
            const x: usize = @intCast(@max(old[0], cell[0]));
            const z: usize = @intCast(@max(old[1], cell[1]));
            const n: usize = @intCast(m.n);
            const fenced = (old[0] != cell[0] and m.fence_v[@as(usize, @intCast(cell[1])) * (n + 1) + x] != 0) or
                (old[1] != cell[1] and m.fence_h[z * n + @as(usize, @intCast(cell[0]))] != 0);
            if (fenced and above < 5) sum += 3;
        }
        last = cell;
        if (above < 10) {
            // A crown is wider than its cell.
            const lens = t * orbit.distance < 5;
            if (m.treeAt(c.x, c.z) != 0) sum += if (lens) 2.5 else 1;
            for ([_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |d| {
                if (m.treeAt(c.x + d[0], c.z + d[1]) != 0) sum += 0.35;
            }
        }
        if (!own_lot and m.isBuilt(c.x, c.z) and above < 7) sum += 3;
    }
    return sum;
}

fn ease(from: f32, to: f32, rate: f64, dt: f64) f32 {
    return from + (to - from) * @as(f32, @floatCast(1 - @exp(-rate * dt)));
}

/// Points the camera at the subject. `zoom` above 1 is closer. `turn` adds
/// to the angle, in radians. False once the subject is gone: the camera
/// stays where it last was.
pub fn follow(scene: *Scene, angle: Angle, zoom: f64, turn: f64, light: f64, fov: f64, dt: f64) bool {
    const s = subject orelse return false;
    const p = pose(scene, s);
    if (p == null and aim == null) return false;
    const m = &park.world.get().map;
    var at = if (p) |now| now.at else aim.?.at;
    if (p) |now| at[1] += 0.5 * now.height;
    const reach = if (p) |now| now.reach else last_reach;
    last_reach = reach;
    if (p) |now| tall = now.height;
    if (p) |now| facing = now.yaw;
    const lens: f32 = if (fov > 0) @floatCast(fov) else 45;
    var orbit = scene.orbit;
    orbit.vertical_fov = lens;
    orbit.target = at;
    // The subject takes about half the width of a wide picture.
    const across = 0.5 * reach / (@tan(lens * std.math.pi / 360) * 16.0 / 9.0);
    const want: Stand = .{
        // From where it heads: a yaw of 0 looks from +z, the way heading 0 faces.
        .yaw = (if (p) |now| now.yaw else 0) + @as(f32, @floatCast(turn)) + @as(f32, switch (angle) {
            .side, .foot, .above => std.math.pi / 2.0,
            .front => 0,
            .back => std.math.pi,
            .quarter => std.math.pi / 4.0,
        }),
        .pitch = switch (angle) {
            .above => 1.05,
            .foot => 0.05,
            else => 0.28,
        },
        .distance = @floatCast(@max(2 * across + 0.3 * reach, 1.2 * tall / @tan(lens * std.math.pi / 360)) / zoom),
    };
    const own_lot = s == .lot;
    if (aim == null) {
        const clear = clearest(orbit, want, own_lot, reach);
        aim = .{ .at = at, .now = clear, .want = clear };
    }
    const a = &aim.?;
    if (dt > 0) {
        // Move only when the subject is lost to view.
        const cost = blocked(orbit, a.want, own_lot, reach);
        if (cost >= 1.5) {
            var from = want;
            from.yaw = a.want.yaw;
            const clear = clearest(orbit, from, own_lot, reach);
            if (blocked(orbit, clear, own_lot, reach) + 1 < cost) a.want = clear;
        }
        a.now.yaw += @floatCast(park.map.wrapPi(a.want.yaw - a.now.yaw) * (1 - @exp(-2.5 * dt)));
        a.now.pitch = ease(a.now.pitch, a.want.pitch, 2.5, dt);
        a.now.distance = ease(a.now.distance, a.want.distance, 2.5, dt);
        for (&a.at, at) |*v, to| v.* = ease(v.*, to, 8, dt);
    }
    orbit.target = a.at;
    orbit.yaw = a.now.yaw;
    orbit.pitch = a.now.pitch;
    orbit.distance = a.now.distance;
    if (angle == .foot) {
        // A visitor's eye, 1.7 m over the ground there.
        const flat = orbit.distance;
        const x = orbit.target[0] + flat * @sin(orbit.yaw);
        const z = orbit.target[2] + flat * @cos(orbit.yaw);
        const rise = @as(f32, @floatCast(@max(m.water_level, m.groundY(x, z)))) + 1.7 - orbit.target[1];
        orbit.pitch = std.math.atan2(rise, flat);
        orbit.distance = std.math.hypot(rise, flat);
    } else orbit.clearTerrain(m);
    scene.capture = .{
        .camera = .{ orbit.target[0], orbit.target[1], orbit.target[2], orbit.distance, orbit.yaw, orbit.pitch },
        .fov = lens,
        .light_time = if (light >= 0) @floatCast(light) else null,
    };
    scene.overlay = false;
    return p != null;
}
var last_reach: f32 = 4;
var tall: f32 = 1;
var facing: f32 = 0;

/// The clearest stand, as near the wanted one as the view allows.
fn clearest(orbit: Orbit, want: Stand, own_lot: bool, reach: f32) Stand {
    var best = want;
    var least = std.math.inf(f32);
    for ([_]f32{ 0, 0.35 }) |lift| for ([_]f32{ 1, 0.7 }) |near| for (0..16) |i| {
        // 0, +1, -1, +2, -2 ... sixteenths of a turn.
        const n: f32 = @floatFromInt((i + 1) / 2);
        const stand: Stand = .{
            .yaw = want.yaw + (if (i % 2 == 1) n else -n) * std.math.pi / 8.0,
            .pitch = @min(1.2, want.pitch + lift),
            .distance = want.distance * near,
        };
        const cost = blocked(orbit, stand, own_lot, reach) + 0.25 * n + 1.5 * lift + 2 * (1 - near);
        if (cost < least) {
            least = cost;
            best = stand;
        }
    };
    return best;
}

/// "Tyrannosaurus Rosie · hunt stalking · 12.3,45.6", for the log and captions.
pub fn describe(scene: *Scene) []const u8 {
    const s = subject orelse return "";
    var out = std.Io.Writer.fixed(&text);
    var state: [128]u8 = undefined;
    switch (s) {
        .dinosaur => |h| if (scene.world.population.?.registry.contains(h)) {
            const wild = &scene.world.population.?.herd.plans[h.index].wild;
            out.writeAll(if (speciesOf(scene, h)) |kind| kind.name else "Dinosaur") catch {};
            if (wild.name_len > 0) out.print(" {s}", .{wild.label()}) catch {};
        },
        .stock => |n| if (stockRow(scene, n)) |a| out.writeAll(if (a.kind == sp.GOAT) "Goat" else "Feral hog") catch {},
        .body => |h| if (scene.world.population.?.registry.read(h)) |e| out.writeAll(if (e.role == .none) @tagName(h.kind) else @tagName(e.role)) catch {},
        .lot => |id| if (building(scene, id)) |i| out.writeAll(scene.world.buildings.rows.items[i].definition(scene.world.catalog.?.data()).name) catch {},
        .spot => out.writeAll("Spot") catch {},
    }
    const what = doing(scene, s, &state);
    if (what.len > 0) out.print(" | {s}", .{what}) catch {};
    if (pose(scene, s)) |p| out.print(" | {d:.0},{d:.0}", .{ p.at[0], p.at[2] }) catch {};
    return out.buffered();
}

/// Every kind of subject in the park with how many there are, one a line.
pub fn census(scene: *Scene, out: *std.Io.Writer) !void {
    const w = scene.world;
    const p = &(w.population orelse return);
    const data = (w.catalog orelse return).data();
    for (data.species, 0..) |kind, id| {
        var n: usize = 0;
        for (0..p.registry.slots(.dinosaur)) |i| {
            if (p.registry.handle(.dinosaur, i) == null) continue;
            if (p.herd.plans[i].wild.species == id and !p.herd.kernel.dinoRow(i).has(sp.DEAD | sp.GONE)) n += 1;
        }
        if (n > 0) try out.print("{s} {d}\n", .{ kind.id, n });
    }
    var herds: [2]usize = .{ 0, 0 };
    for (p.herd.kernel.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = p.herd.kernel.stockRow(i);
        if (!a.has(an.SF.SF_DEAD | an.SF.SF_GONE)) herds[if (a.kind == sp.GOAT) 0 else 1] += 1;
    }
    for ([_][]const u8{ "goat", "pig" }, herds) |name, n| if (n > 0) try out.print("{s} {d}\n", .{ name, n });
    for (data.buildings, 0..) |b, id| {
        var n: usize = 0;
        for (w.buildings.rows.items) |e| n += @intFromBool(e.kind == id);
        if (n > 0) try out.print("{s} {d}\n", .{ b.id, n });
    }
    try out.print("guest {d}\n", .{p.registry.count(.guest)});
    var roles: std.enums.EnumArray(@TypeOf(@as(@import("../game/simulation/entities.zig").Entity, .{}).role), usize) = .initFill(0);
    for ([_]@TypeOf(@as(Handle, undefined).kind){ .staff, .vehicle }) |kind| for (0..p.registry.slots(kind)) |i| {
        const h = p.registry.handle(kind, i) orelse continue;
        roles.getPtr(p.registry.read(h).?.role).* += 1;
    };
    for (std.enums.values(@TypeOf(@as(@import("../game/simulation/entities.zig").Entity, .{}).role))) |role| {
        if (role != .none and roles.get(role) > 0) try out.print("{s} {d}\n", .{ @tagName(role), roles.get(role) });
    }
}
