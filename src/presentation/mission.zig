//! A mission lives in the same world as the park. Only the two animal roles
//! replace the walk camera. Their controls act on real, persistent bodies.
const std = @import("std");
const sdl = @import("sdl");
const park = @import("park");
const scenario = @import("../game/missions/scenario.zig");
const owner = @import("../game/player/owner.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Orbit = @import("rendering/camera.zig").Orbit;
const geo = @import("rendering/mesh.zig");
const Library = @import("models.zig").Library;
const pi = std.math.pi;
const gold = 0xf4c764;
pub const draw = @import("../ui/hud/mission_hud.zig").draw;
const Ui = @import("../ui/hud/hud.zig").Ui;
const animal = @import("animal_play.zig");
const controls = @import("../game/dinosaurs/animal_control.zig");
const played = @import("../game/player/played_animal.zig");
const sense_card = @import("../ui/hud/sense_card.zig");

// The first key press is immediate. Only Eat repeats, and only between
// mouthfuls. A failed attempt waits out AnimalControl's 1.6 s message.
pub const Controls = struct {
    retry_at: u64 = 0,

    pub fn key(self: *Controls, s: *Simulation, ui: *Ui, code: u32) !void {
        if (!played.active(s) or (s.scenario.mission() and s.scenario.status != .running) or s.time.paused) return;
        const action: played.Act = switch (code) {
            sdl.SDLK_G => .interact,
            sdl.SDLK_X => .feed,
            // Matt (2026-12-21): F calls. T still drinks.
            sdl.SDLK_F => .call,
            sdl.SDLK_T => .drink,
            // One key to look closer, then to mate (`sense_card.press`).
            sdl.SDLK_E => switch (sense_card.press(&ui.sense, s)) {
                .inspect => |t| {
                    ui.sense.open = t;
                    return;
                },
                .close => {
                    ui.sense.open = null;
                    return;
                },
                .mate => .mate,
                .none => return,
            },
            sdl.SDLK_B => .rest,
            else => return,
        };
        var name: [96]u8 = undefined;
        const mate = if (action == .mate) played.partnerName(s, played.partner(s) orelse return, &name) else "";
        var said: [128]u8 = undefined;
        const slept = played.resting(s);
        submit(s, action) catch |err| switch (err) {
            error.NotTired, error.FindDryGround, error.TooTiredToWake => {
                if (action == .rest and (s.scenario.mission() or played.target(s).? == .egg)) return;
                ui.message(switch (err) {
                    error.NotTired => "Not tired enough to sleep",
                    error.FindDryGround => "Find dry ground to sleep",
                    else => "Too tired to get up",
                });
                ui.remaining = 1.6;
                return;
            },
            error.MissionRestricted => return,
            error.AnimalUnavailable, error.PlayableAnimalRequired, error.NoMate, error.NotReadyToMate => return,
            error.AnimalBusy => {
                if (action != .interact or !animal.breathless(s)) return;
                ui.message("Catching its breath");
                ui.remaining = 1.6;
                return;
            },
            error.TooHighToSwoop, error.NothingToSwoopOn, error.TooHeavyToLift => {
                ui.message(switch (err) {
                    error.TooHighToSwoop => "Fly lower to swoop",
                    error.TooHeavyToLift => "Too heavy to lift",
                    else => "Nothing to grab ahead",
                });
                ui.remaining = 1.6;
                return;
            },
            error.NoFoodOrWater => {
                self.retry_at = s.time.tick + 8 * @import("../integration/clock.zig").HZ / 5;
                ui.message(reason(s, action));
                ui.remaining = 1.6;
                return;
            },
            else => return err,
        };
        self.retry_at = 0;
        if (action == .rest) {
            ui.message(if (slept) "You get up." else "You lie down to sleep.");
            ui.remaining = 2.5;
        }
        if (action == .mate) {
            ui.message(std.fmt.bufPrint(&said, "Mated with {s}.", .{mate}) catch "Mated.");
            ui.remaining = 2.5;
        }
    }

    pub fn holdEat(self: *Controls, s: *Simulation, ui: *Ui) !void {
        if (s.time.tick < self.retry_at) return;
        const v = animal.current(s) orelse return;
        if (v.input.action == .none and v.input.dx == 0 and v.input.dz == 0)
            try self.key(s, ui, sdl.SDLK_X);
    }

    fn reason(s: *const Simulation, action: played.Act) []const u8 {
        const v = animal.current(s) orelse return "Animal unavailable";
        const d = played.body(s) orelse return "Animal unavailable";
        if (v.input.action != .none) return v.status();
        if (v.input.dx != 0 or v.input.dz != 0) return "Stand still to eat or drink";
        if (action == .drink) return if (@import("../game/wildlife/forage.zig").water(d.x, d.z) == .sea)
            "Seawater. Find a lake or pond."
        else
            "Move closer to fresh water";
        if (park.animals.felt(d.hunger) == 0) return "Full";
        if (!v.pig) {
            const t = played.target(s) orelse return "Animal unavailable";
            const p = &s.population.?.herd;
            const i = t.dinosaur.index;
            if (@import("../game/dinosaurs/herd.zig").eatsEggs(p, i)) return "Move closer to a carcass or another species' nest";
            if (v.sunk != null) return "Fish won't fill it. Lunge at prey on the bank.";
            return if (p.kernel.dinoRow(i).has(park.spatial.CARNIVORE)) "Move closer to a carcass" else if (!controls.freshGround(p, i)) "Eaten short here. Step on to fresh grass." else if (p.plans[i].wild.kind.profile().fallback_browse) "Nothing to eat here. Find grass, or trees if it is all gone." else "Nothing to eat here. Find grass or trees.";
        }
        if (v.water) return "Go ashore to eat";
        const herd = &s.population.?.herd;
        const row = controls.stockRow(s, played.target(s).?.stock) orelse return "Animal unavailable";
        return if (controls.freshStockGround(herd, row)) "Bare ground. Find fresh grass." else "Eaten short here. Step on to fresh grass.";
    }
};

/// Lies low, or stands up again: a Deinosuchus sinks out of sight and the
/// other hunters stalk. The key writes the role's stance as the mouse writes
/// its look, and every steering command carries it on.
pub fn lieLow(s: *Simulation, ui: *Ui) void {
    const v = animal.current(s) orelse return;
    if (!v.lurks and !v.stalks) return;
    const view = played.inputOf(s);
    if (view.stance == .crouch) {
        view.stance = .stand;
        return;
    }
    view.stance = .crouch;
    if (v.stalks or v.sunk != null) return;
    ui.message("Swim into deep water to sink");
    ui.remaining = 1.6;
}

/// The walk or run key ends a stalk at a run, as it stands the owner up.
pub fn standToRun(s: *Simulation) bool {
    const view = played.inputOf(s);
    if (view.stance != .crouch or !played.canStalk(s)) return false;
    view.stance = .stand;
    return true;
}

/// A mission keeps its own commands. A park or reserve takeover sends the
/// same acts through the owner's animal.
pub fn submit(s: *Simulation, action: played.Act) !void {
    if (s.scenario.playingAnimal()) return s.submit(.{ .scenario = switch (action) {
        .view => .view,
        .feed => .feed,
        .drink => .drink,
        .interact => .interact,
        .call => .call,
        .mate => return error.NoMate,
        .rest => return error.MissionRestricted,
    } });
    return s.submit(.{ .animal = switch (action) {
        .view => .view,
        .feed => .feed,
        .drink => .drink,
        .interact => .interact,
        .call => .call,
        .mate => .mate,
        .rest => .rest,
    } });
}
pub fn steer(s: *Simulation, i: owner.Input) !void {
    if (s.scenario.playingAnimal()) return s.submit(.{ .scenario = .{ .input = i } });
    return s.submit(.{ .animal = .{ .input = i } });
}

fn as32(x: f64) f32 {
    return @floatCast(x);
}
fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
pub fn camera(orbit: *Orbit, s: *Simulation) void {
    if (!played.active(s)) return;
    const d = played.body(s) orelse return;
    const look = played.input(s);
    const first = played.first(s);
    const base = geo.between(.{ d.px, d.py, d.pz }, .{ d.x, d.y, d.z }, s.time.alpha());
    // Ease a flyer's turns between ticks, as the drawn body does.
    const look_yaw = look.yaw - played.turnAhead(s, s.time.alpha());
    const yaw = as32(look_yaw + pi);
    const pitch = as32(-look.pitch);
    const actor = animal.current(s) orelse return;
    const m = &park.world.get().map;
    var eye = actor.eye(base, look_yaw, first, s.time.alpha());
    eye[1] = @max(eye[1], as32(m.waterY(eye[0], eye[2])) + 0.23);
    orbit.* = .{ .target = eye, .distance = 0, .extent = orbit.extent, .yaw = yaw, .pitch = pitch, .vertical_fov = 70 };
    if (first) return;
    orbit.vertical_fov = 58;
    orbit.pitch = std.math.clamp(pitch + 0.22, -1.3, 1.47);
    const ray = geo.local(.{ 0, 0, 0 }, yaw, .{ 0, @sin(orbit.pitch), @cos(orbit.pitch) });
    // A flyer is framed by its wingspan, about twice its body length.
    const reach: f32 = if (played.flying(s)) 2.6 else 1.35;
    const width = @max(3.5, as32(actor.length) * reach);
    var dist: f32 = 0.2;
    while (dist <= width + 0.125) : (dist += 0.125) {
        const at = geo.add(eye, geo.mul(ray, dist));
        if (@max(m.groundY(at[0], at[2]), m.waterY(at[0], at[2])) + 0.16 > at[1]) break;
    }
    orbit.distance = @min(dist - 0.2, width);
}

const pole_height = 7;
const cols = 12;
const rows = 4;

fn clothPoint(at: geo.Vec, col: usize, row: usize, t: f32, wind: f32) geo.Vec {
    const u = f(col) / cols;
    const phase = t * 3.2 - u * 5;
    const lift = @sin(phase * 0.7 + 1.3) * 0.05 * u;
    const wave = @sin(phase) * 0.22 * u * (0.6 + 0.4 * wind);
    return geo.add(at, .{ 0.05 + u * 2.6, pole_height - 0.15 - 1.6 * f(row) / rows + lift, wave });
}

/// The cairn, pole and finial as a Blender model (tools/blender/props).
/// False when the model is missing, and `pole` draws its own.
fn cairn(models: ?*Library, at: geo.Vec) !bool {
    const lib = models orelse return false;
    return lib.furnishing("camp/mission_cairn", @import("rendering/bounds.zig").world(at, 0, @splat(1)));
}

fn pole(mesh: *geo.Mesh, modeled: bool, at: geo.Vec, t: f32, wind: f32) !void {
    // A small cairn and a bright double-sided flag mark the actual finish.
    // The cloth stays in code because it waves.
    if (!modeled) {
        for (0..7) |i| {
            const a = f(i) * 2 * pi / 7;
            try mesh.ellipsoid(geo.local(at, a, .{ 0, 0.12, 0.44 }), .{ 0.45, 0.4, 0.54 }, a, 7, 4, if (i % 2 == 0) 0x827e6b else 0xafa58f);
        }
        try mesh.tube(at, geo.add(at, .{ 0, pole_height, 0 }), 0.067, 0.047, 8, 0xb8b8ad);
        try mesh.ellipsoid(geo.add(at, .{ 0, pole_height + 0.08, 0 }), .{ 0.2, 0.16, 0.2 }, 0, 8, 4, gold);
    }
    // The park pipeline draws both faces. A second coplanar cloth with
    // opposite normals z-fights across the red field and the pale stripe.
    // Share the tangent at each fold so light moves smoothly as it waves.
    var hem: [cols + 1]geo.Vec = undefined;
    var normal: [cols + 1]geo.Vec = undefined;
    for (&hem, 0..) |*p, i| p.* = clothPoint(at, i, 0, t, wind);
    for (&normal, 0..) |*v, i| {
        const run = geo.sub(hem[@min(i + 1, cols)], hem[i -| 1]);
        v.* = geo.unit(.{ -run[2], 0, run[0] });
    }
    for (0..cols) |i| {
        const a = hem[i];
        const b = hem[i + 1];
        for (0..rows) |j| {
            const down = geo.Vec{ 0, -1.6 / f(rows), 0 };
            const top = geo.mul(down, f(j));
            const left = geo.add(a, top);
            const right = geo.add(b, top);
            const lower = geo.add(left, down);
            const other = geo.add(right, down);
            const color: u32 = if (j == 1 and i >= 3 and i <= 8) 0xf7f0db else 0xdc291a;
            const vertices = try mesh.vertices.addManyAsArray(mesh.allocator, 6);
            const paint = geo.color(color);
            for (vertices, [6]geo.Vec{ left, lower, other, left, other, right }, [_]usize{ 0, 0, 1, 0, 1, 1 }) |*v, pos, offset| {
                v.* = .{ .pos = pos, .normal = normal[i + offset], .color = paint };
            }
        }
    }
}

test "mission flag fixes its hem to the seven metre pole and waves on both faces" {
    const t = std.testing;
    const at: geo.Vec = .{ 0, 0, 0 };
    const first = clothPoint(at, 0, 0, 0, 0.7);
    try t.expectEqualDeep(first, clothPoint(at, 0, 0, 13, 3.7));
    try t.expectApproxEqAbs(@as(f32, 6.85), first[1], 0.00001);
    const last = clothPoint(at, cols, rows, 0, 0.7);
    try t.expectApproxEqAbs(@as(f32, 2.6), last[0] - first[0], 0.00001);
    try t.expectApproxEqAbs(@as(f32, 1.6), clothPoint(at, cols, 0, 0, 0.7)[1] - last[1], 0.00001);
    try t.expect(@abs(clothPoint(at, cols, rows, 0, 3.7)[2]) > @abs(last[2]));
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    try pole(&mesh, false, at, 0, 0.7);
    const cloth = mesh.vertices.items[mesh.vertices.items.len - cols * rows * 6 ..];
    for (0..cols * rows) |i| {
        const face = cloth[i * 6 ..][0..6];
        try t.expect(face[0].normal[2] > 0.4);
        try t.expectEqualDeep(clothPoint(at, i / rows, i % rows, 0, 0.7)[0], face[0].pos[0]);
        if (i >= rows) {
            const previous = cloth[(i - rows) * 6 + 5];
            try t.expectEqualDeep(previous.pos, face[0].pos);
            try t.expectEqualDeep(previous.normal, face[0].normal);
        }
    }
}

pub fn world(mesh: *geo.Mesh, s: *const Simulation, models: ?*Library, wind: f32) !void {
    const st = &s.scenario;
    try @import("animal_ring.zig").draw(mesh, s);
    if (played.target(s)) |t| if (t == .stock and !played.first(s) and (!st.mission() or st.status == .running)) {
        const a = @import("../game/dinosaurs/animal_control.zig").stockAt(s, t.stock) orelse return;
        return @import("wild_splash.zig").swimmer(mesh, s, a);
    };
    if (!st.mission()) return;
    // Jessica's release point uses the same flag as Summit in the editor.
    // Remove it on Begin so finding her still depends on the collar.
    if (st.id == .stray and st.status == .editing) {
        const m = &park.world.get().map;
        const at = m.cellCenter(@rem(st.goal, m.n), @divTrunc(st.goal, m.n));
        const base: geo.Vec = .{ as32(at.x), as32(m.groundY(at.x, at.z)), as32(at.z) };
        return pole(mesh, try cairn(models, base), base, 0, wind);
    }
    if (st.id != .rex and st.id != .summit and st.id != .ridge) return;
    const target = scenario.marker(s) orelse return;
    const at = geo.Vec{ as32(target.x), as32(target.y), as32(target.z) };
    const t = (@as(f64, @floatFromInt(st.elapsed)) + s.time.alpha()) / @import("../integration/clock.zig").HZ;
    // Ridge Lift's markers are the same flag, on the slope under the pass.
    if (st.id == .summit or st.id == .ridge) return pole(mesh, try cairn(models, at), at, as32(t), wind);
    if (st.runner.caught) return;
    const r = &st.runner;
    const person = owner.State{ .mode = .foot, .stance = if (r.speed > 0) .stand else .crouch, .x = r.x, .y = target.y, .z = r.z, .yaw = r.yaw, .stride = t * 11, .speed = r.speed };
    try @import("walk.zig").figure(mesh, models, s, at, as32(r.yaw), &person);
    try @import("../ui/management/camp_gear.zig").runner(mesh, models, s, at, as32(r.yaw));
}
