//! The strategy camera keeps its previous orbit. The owner's camera uses
//! the same controls, surfaces, north and interpolation as the world.
const std = @import("std");
const park = @import("park");
const rooms = @import("../rooms.zig");
const interaction = @import("../interaction.zig");
const prefs = @import("preferences.zig");
const ride = @import("../owner_ride.zig");
const motor = @import("../owner_motor.zig");
const manual = @import("../vehicle_manual.zig");
const owner = @import("../owner.zig");
const Simulation = @import("../simulation.zig").Simulation;
const Orbit = @import("camera.zig").Orbit;
const geo = @import("mesh.zig");
const hud = @import("hud.zig");
const Library = @import("models.zig").Library;
const Vec = geo.Vec;
const pi = std.math.pi;
const ink = 0x244643;
const paper = 0xf6edd7;
const red = 0xb44830;

pub const Controls = struct {
    from: ?Orbit = null,
    width: f32 = 4.6,
    jumping: bool = false,
    run: bool = true,
    aim: bool = false,
    stance: owner.Stance = .stand,
    free: bool = false,
    shift_crouch: bool = false,
    shift_used: bool = false,

    // Shift borrows a standing pose. A deliberate stance change takes
    // precedence until Shift is released, including standing up to run.
    pub fn posture(ctrl: *Controls, p: *const owner.State, shift: bool) owner.Stance {
        if (!shift) ctrl.shift_used = false;
        if (p.vehicle != null or p.swimming) ctrl.stance = .stand;
        ctrl.shift_crouch = shift and !ctrl.shift_used and ctrl.stance == .stand and p.mode == .foot and !p.swimming and p.jump <= 0;
        return if (ctrl.shift_crouch) .crouch else ctrl.stance;
    }

    pub fn press(ctrl: *Controls, p: *const owner.State, action: enum { run, crouch, prone, jump }) void {
        if (p.vehicle != null) return;
        if (action != .run and (p.swimming or p.jump > 0)) return;
        const pose = if (ctrl.shift_crouch) owner.Stance.crouch else ctrl.stance;
        if (ctrl.shift_crouch) ctrl.shift_used = true;
        ctrl.shift_crouch = false;
        switch (action) {
            .run => {
                ctrl.run = pose != .stand or !ctrl.run;
                ctrl.stance = .stand;
            },
            .crouch => ctrl.stance = if (pose == .crouch) .stand else .crouch,
            .prone => ctrl.stance = if (pose == .prone) .stand else .prone,
            .jump => {
                ctrl.jumping = pose == .stand;
                ctrl.stance = .stand;
            },
        }
    }

    pub fn look(ctrl: *Controls, p: *owner.State, dx: f32, dy: f32) void {
        const factor: f32 = if (ctrl.aim) 1.0 / 1.35 else 1;
        p.yaw = @mod(p.yaw - dx * factor * 0.0031, 2 * pi);
        p.pitch = std.math.clamp(p.pitch - dy * factor * 0.0027, -1.47, 1.47);
    }

    pub fn zoom(ctrl: *Controls, y: f32) void {
        ctrl.width = std.math.clamp(ctrl.width * @exp(-y * 0.12), 2, 11);
    }

    pub fn orient(ctrl: *Controls, s: *Simulation, orbit: *Orbit) void {
        const p = &s.owner;
        if (!p.active()) {
            if (ctrl.from) |saved| {
                orbit.* = saved;
                orbit.target = .{ @floatCast(p.x), @floatCast(p.y), @floatCast(p.z) };
                orbit.follow = null;
                orbit.distance = std.math.clamp(orbit.distance, 24, 90);
                ctrl.* = .{};
            }
            return;
        }
        if (ctrl.from == null) {
            ctrl.from = orbit.*;
            ctrl.stance = p.stance;
            ctrl.run = p.input.running;
        }
        const base = point(p.position(s.time.alpha()));
        var eye = geo.add(base, .{ 0, @floatCast(p.eye()), 0 });
        if (p.vehicle) |h| if (s.population.?.registry.read(h)) |e| {
            if (e.role == .helicopter) {
                // Helicopter.COCKPIT is a sight line through the canopy.
                // The seats are farther aft. Track the same altitude as
                // the hull while it descends between two owner ticks.
                const body = @import("residents.zig").dutyPosition(e, s.time.alpha());
                eye = geo.local(body, @floatCast(p.driver_yaw), .{ 0, 1.72, 1.35 });
            } else if (e.role == .old_truck) {
                const body = @import("residents.zig").dutyPosition(e, s.time.alpha());
                eye = geo.local(body, @floatCast(p.driver_yaw), .{ 0.40, 1.83, 0.84 });
            }
        };
        const first_eye = eye;
        const yaw: f32 = @floatCast(p.yaw + pi);
        const pitch: f32 = @floatCast(-p.pitch);
        orbit.* = .{ .extent = orbit.extent, .distance = 0, .target = eye, .yaw = yaw, .pitch = pitch, .vertical_fov = 70 };
        if (ctrl.aim) {
            const offset = @import("../survival_gear.zig").sway(s);
            orbit.yaw += @floatCast(offset.yaw);
            orbit.pitch -= @floatCast(offset.pitch);
            orbit.vertical_fov = 70.0 / 1.35;
            return;
        }
        if (p.first) return;
        eye[1] -= if (p.swimming) @as(f32, 0.12) else 0.22;
        var boom = ctrl.width;
        const truck = p.vehicle != null and s.survival.outpost.truck != null and s.survival.outpost.truck.?.eql(p.vehicle.?);
        if (p.vehicle) |h| if (s.population.?.registry.read(h)) |e| {
            // Centre the chase camera on the body, even when seated to one side.
            const body = @import("residents.zig").dutyPosition(e, s.time.alpha());
            eye[0] = body[0];
            eye[2] = body[2];
            boom *= switch (e.role) {
                .bus => @as(f32, 2.75),
                .helicopter => 3.6,
                .tour => 2.2,
                else => 1.7,
            };
        };
        orbit.target = eye;
        orbit.pitch = std.math.clamp(pitch + 0.22, -1.32, 1.47);
        orbit.vertical_fov = 58;
        // Shorten the boom against the ground, walls and slopes. Never
        // show the inside of the head when backed into a corner.
        const ray = geo.local(.{ 0, 0, 0 }, yaw, .{ 0, @sin(orbit.pitch), @cos(orbit.pitch) });
        const m = &park.world.get().map;
        const start = m.cellOf(eye[0], eye[2]);
        const inside = rooms.current(s);
        var d: f32 = 0.2;
        while (d <= boom + 0.125) : (d += 0.125) {
            const at = geo.add(eye, geo.mul(ray, d));
            if (inside) |room| {
                if (!room.contains(at[0], at[2], 0.24) or at[1] < room.origin[1] + 0.2 or at[1] > room.origin[1] + room.layout.height - 0.23) break;
                if (at[1] - room.origin[1] < 1.05 and !room.passable(at[0], at[2])) break;
                continue;
            }
            const cell = m.cellOf(at[0], at[2]);
            if (m.inBounds(cell.x, cell.z)) {
                if (@max(m.groundY(at[0], at[2]), m.water_level) + 0.16 > at[1]) break;
                if ((truck or (p.mode == .foot and (cell.x != start.x or cell.z != start.z))) and m.isBuilt(cell.x, cell.z) and !m.isVisitorCell(cell.x, cell.z)) break;
            }
        }
        orbit.distance = @min(d - 0.2, boom);
        if (orbit.distance < (if (truck) @as(f32, 3.9) else 0.64)) {
            orbit.target = first_eye;
            orbit.distance = 0;
            orbit.pitch = pitch;
        }
    }
};

fn point(v: [3]f64) Vec {
    return .{ @floatCast(v[0]), @floatCast(v[1]), @floatCast(v[2]) };
}

pub fn facing(o: Orbit) f64 {
    return @as(f64, o.yaw) + pi;
}

pub fn marker(ui: *hud.Ui, mesh: *geo.Mesh, models: ?*Library, w: *const Simulation, orbit: Orbit, where: ?Vec) !void {
    ui.walk_valid = false;
    const pos = where orelse return;
    const chosen = owner.startSpot(pos[0], pos[2], false);
    const at = if (chosen) |v| point(v) else pos;
    const axis: f32 = @floatCast(facing(orbit));
    const center = geo.add(at, .{ 0, 0.14, 0 });
    const tint: u32 = if (chosen != null) 0xffca57 else 0xea5740;
    const k = std.math.clamp(orbit.distance * 0.026, 0.95, 4);
    var prev = geo.local(center, 0, .{ 0, 0, k });
    for (1..33) |i| {
        const next = geo.local(center, @as(f32, @floatFromInt(i)) * pi / 16, .{ 0, 0, k });
        try mesh.tube(prev, next, 0.05 * k, 0.05 * k, 5, tint);
        prev = next;
    }
    const tip = geo.local(center, axis, .{ 0, 0, k * 2.05 });
    const mid = geo.local(center, axis, .{ 0, 0, k });
    try mesh.tube(mid, tip, 0.07 * k, 0.07 * k, 5, tint);
    for ([_]f32{ -1, 1 }) |side| try mesh.tube(geo.local(center, axis, .{ k * 0.36 * side, 0, k * 1.6 }), tip, 0.06 * k, 0.06 * k, 5, tint);
    if (chosen != null) {
        ui.walk_valid = true;
        try figure(mesh, models, w, at, axis, &.{});
    }
}

pub fn figure(mesh: *geo.Mesh, models: ?*Library, w: *const Simulation, at: Vec, yaw: f32, p: *const owner.State) !void {
    if (models) |lib| if (try lib.owner(at, yaw, p, w.isReserve())) return;
    const hip = geo.local(at, yaw, .{ 0, 0.91, 0 });
    const neck = geo.local(at, yaw, .{ 0, 1.48, 0 });
    try mesh.tube(hip, neck, 0.19, 0.225, 8, 0xb87534);
    try mesh.ellipsoid(geo.local(at, yaw, .{ 0, 1.63, 0 }), .{ 0.28, 0.35, 0.30 }, yaw, 10, 6, 0xc28e65);
    try mesh.ellipsoid(geo.local(at, yaw, .{ 0, 1.75, 0 }), .{ 0.287, 0.16, 0.32 }, yaw, 9, 5, 0x493427);
    for ([_]f32{ -1, 1 }) |side| {
        const dz: f32 = @floatCast(@sin(p.stride) * side * @min(p.speed * 0.14, 0.4));
        try mesh.tube(geo.local(hip, yaw, .{ 0.10 * side, 0, 0 }), geo.local(at, yaw, .{ 0.12 * side, 0.08, dz }), 0.104, 0.069, 7, 0x395157);
        try mesh.tube(geo.local(neck, yaw, .{ 0.198 * side, -0.1, 0 }), geo.local(at, yaw, .{ 0.26 * side, 0.83, -dz }), 0.085, 0.055, 7, 0xc28e65);
    }
}

pub fn interior(mesh: *geo.Mesh, models: ?*Library, w: *const Simulation, f: rooms.Frame) !void {
    const origin = point(f.origin);
    const furnished = if (models) |lib| try lib.room(w, f.layout, origin) else false;
    if (std.mem.eql(u8, f.layout.key, "hq")) try @import("workstation.zig").hardware(mesh, w, furnished);
    if (furnished) return;
    // Diagnostic rendering without the full art pack. Walls, props and
    // staff come from exactly the same layout as in normal play.
    const a: f32 = @floatCast(f.layout.width);
    const b: f32 = @floatCast(f.layout.depth);
    const h: f32 = @floatCast(f.layout.height);
    try mesh.box(geo.add(origin, .{ 0, -0.05, 0 }), .{ a, 0.1, b }, 0, 0xa68359);
    try mesh.box(geo.add(origin, .{ 0, h + 0.05, 0 }), .{ a, 0.1, b }, 0, 0xe6d6b8);
    for ([_]f32{ -1, 1 }) |k| {
        try mesh.box(geo.add(origin, .{ k * a * 0.5, h * 0.5, 0 }), .{ 0.1, h, b }, 0, 0xe6d6b8);
        try mesh.box(geo.add(origin, .{ 0, h * 0.5, k * b * 0.5 }), .{ a, h, 0.1 }, 0, 0xe1c5a6);
    }
    try mesh.box(geo.add(origin, .{ 0, 1.08, b * 0.5 - 0.06 }), .{ 1.25, 2.16, 0.05 }, 0, 0x4a7567);
    for (f.layout.blocks) |r| {
        try mesh.box(geo.add(origin, .{ @floatCast((r[0] + r[2]) * 0.5), 0.46, @floatCast((r[1] + r[3]) * 0.5) }), .{ @floatCast(@max(0.14, r[2] - r[0] - 0.46)), 0.92, @floatCast(@max(0.14, r[3] - r[1] - 0.46)) }, 0, 0x785035);
    }
    for (f.layout.posts) |post| try figure(mesh, models, w, geo.add(origin, .{ @floatCast(post.x), 0, @floatCast(post.z) }), @floatCast(post.yaw), &.{});
}

pub fn draw(mesh: *geo.Mesh, models: ?*Library, w: *const Simulation, orbit: Orbit) !void {
    const p = &w.owner;
    if (p.mode != .room and w.catalog != null and w.progress.mode == .park) try clues(mesh, models, w);
    try @import("animal_tracks.zig").draw(mesh, w);
    if (p.active() and p.until_morning == 0 and !p.first and orbit.distance >= 0.64) {
        var base = point(p.position(w.time.alpha()));
        if (p.vehicle) |h| if (w.population.?.registry.read(h)) |e| {
            const body = @import("residents.zig").dutyPosition(e, w.time.alpha());
            const seat = ride.driver(e.role, p.mode == .ride);
            base = geo.local(body, @floatCast(p.driver_yaw), point(seat.offset));
        };
        try figure(mesh, models, w, base, @floatCast(if (p.vehicle != null) p.driver_yaw else p.yaw), p);
    }
}

pub fn hint(c: hud.Canvas) !void {
    const width: f32 = 486;
    const x = (c.width - width) * 0.5;
    try c.plate(x, c.height - 107, width, 39);
    var buf: [140]u8 = undefined;
    const text = if (c.ui.walk_valid) try std.fmt.bufPrint(&buf, "Click to start here    •    {s} for the nearest path    •    Esc to cancel", .{key(c, .walk_mode)}) else try std.fmt.bufPrint(&buf, "Choose open ground or press {s} to start near a path", .{key(c, .walk_mode)});
    try c.centered(x, c.height - 95, width, text, 13, if (c.ui.walk_valid) ink else red);
}

pub fn moveKey(code: u32) bool {
    const sdl = @import("gpu.zig").sdl;
    return switch (code) {
        sdl.SDLK_W, sdl.SDLK_A, sdl.SDLK_S, sdl.SDLK_D, sdl.SDLK_LEFT, sdl.SDLK_RIGHT, sdl.SDLK_UP, sdl.SDLK_DOWN => true,
        else => false,
    };
}

pub fn panel(c: hud.Canvas, w: *Simulation) !void {
    const p = &w.owner;
    try c.plate(10, 10, 342, 48);
    try c.button(18, 18, 66, 32, "Menu", .menu, false);
    try @import("report.zig").clock(c, w, 86, 21, 256);
    try c.plate(c.width - 174, 10, 164, 48);
    try c.button(c.width - 166, 18, 76, 32, if (p.first) "First" else "Third", .walk_view, p.first);
    try c.button(c.width - 86, 18, 68, 32, "Park view", .walk, false);
    if (p.vehicle) |h| {
        if (w.survival.outpost.truck) |truck| if (h.eql(truck)) return @import("survival.zig").draw(c, w);
        return vehiclePanel(c, w);
    }
    if (rooms.current(w)) |_| {
        const e = w.buildings.get(p.lot).?;
        const x = @max(362, c.width * 0.5 - 155);
        try c.plate(x, 10, 310, 42);
        var buf: [160]u8 = undefined;
        try c.centered(x, 24, 310, try e.displayName(w.catalog.?.data(), &buf), 15, ink);
    }
    // Survival combines the nearby object and the hands action into a
    // single prompt so the key always names the action it will perform.
    const outdoor = w.isReserve() and !w.scenario.mission() and (p.mode == .foot or p.mode == .deck);
    if (!outdoor and c.ui.panel == .none and w.story.talk == null and !w.survival.life.asleep) {
        var hint_buf: [140]u8 = undefined;
        const text: ?[]const u8 = if (p.until_morning != 0) try std.fmt.bufPrint(&hint_buf, "Sleeping until morning    •    {s} to wake", .{key(c, .use)}) else if (p.mode == .deck) try std.fmt.bufPrint(&hint_buf, "{s} to climb    •    {s} to descend    •    {s} to leave", .{ key(c, .forward), key(c, .back), key(c, .use) }) else if (p.mode == .balloon) "Balloon ride    •    Returning after the circuit" else if (interaction.target(w)) |action| action.promptKeys(&hint_buf, key(c, .use), key(c, .drive)) else null;
        if (text) |label| {
            const y = c.height - if (w.isReserve()) @as(f32, 188) else 139;
            try c.plate(c.width * 0.5 - 221, y, 442, 38);
            try c.centered(c.width * 0.5 - 221, y + 12, 442, label, 14, ink);
        }
    }
    try @import("animal_tracks.zig").hint(c, w, c.height - if (outdoor) @as(f32, 202) else 166);
    if (w.isReserve() and !w.scenario.mission()) return @import("survival.zig").draw(c, w);
    try needs(c, p);
    var help_buf: [240]u8 = undefined;
    const help = try std.fmt.bufPrint(&help_buf, "{s}{s}{s}{s} move   •   {s} view   •   {s} interact   •   {s} map   •   {s} park view   •   Hold {s} for pointer", .{ key(c, .forward), key(c, .left), key(c, .back), key(c, .right), key(c, .view), key(c, .use), key(c, .map), key(c, .walk_mode), key(c, .free_mouse) });
    const width: f32 = @min(c.width - 24, @max(468, @import("font.zig").measure(help, 12, .sans) + 20));
    const x = (c.width - width) * 0.5;
    try c.box(x, c.height - 48, width, 38, 9, ink);
    try c.centered(x, c.height - 36, width, help, 12, paper);
    if (p.first) {
        try c.box(c.width * 0.5 - 2, c.height * 0.5 - 2, 4, 4, 2, paper);
    }
}

/// The shipping walk meters all fill in the same direction. Show
/// health only after an injury so the everyday needs stay in view.
fn needs(c: hud.Canvas, p: *const owner.State) !void {
    const label: []const u8 = if (p.until_morning > 0) "Sleeping" else switch (p.mode) {
        .sitting => "Resting",
        .room => "Inside",
        .balloon => "In flight",
        .deck => "Viewing deck",
        else => if (p.swimming) "Swimming" else if (p.stance == .prone) "Prone" else if (p.stance == .crouch) "Crouching" else if (p.running) "Running" else "Walking",
    };
    const values = [_]f64{ p.health, 1 - p.hunger, 1 - p.thirst, 1 - p.bladder, p.energy };
    const labels = [_][]const u8{ "Health", "Food", "Drink", "Restroom", "Energy" };
    const first: usize = @intFromBool(p.health >= 0.995);
    const n: f32 = @floatFromInt(values.len - first);
    const step = @min(117, @floor((c.width - 146) / n));
    const width = 112 + n * step;
    const x = @floor((c.width - width) / 2);
    const y = c.height - 95;
    try c.plate(x, y, width, 42);
    try c.centered(x + 5, y + 14, 95, label, 14, ink);
    for (values[first..], labels[first..], 0..) |amount, name, i| {
        const v: f32 = @floatCast(amount);
        const left = x + 102 + step * @as(f32, @floatFromInt(i));
        const col: u32 = if (v < 0.25) red else if (v < 0.6) 0xbc7727 else ink;
        const w = step - 10;
        var buf: [24]u8 = undefined;
        const text = try std.fmt.bufPrint(&buf, "{s}  {d:.0}%", .{ name, 100 * v });
        try c.centered(left, y + 6, w, text, 12, col);
        try c.box(left, y + 24, w, 8, 4, 0xc3b58f);
        if (v > 0) try c.box(left, y + 24, w * v, 8, @min(4, w * v / 2), col);
    }
}

fn key(c: hud.Canvas, code: @import("bindings.zig").Id) []const u8 {
    return c.ui.settings.label(code);
}

fn busRequests(buf: []u8, r: manual.Requests, unit: prefs.Distance) ![]const u8 {
    var out = std.Io.Writer.fixed(buf);
    var distance: [32]u8 = undefined;
    try out.print("{d} aboard", .{r.aboard});
    if (r.staff != 0) try out.print(" ({d} staff)", .{r.staff});
    if (r.stop != 0) {
        try out.print(" • {d} for #{d}, {s} {s}", .{ r.people, r.stop, prefs.steppedDistance(&distance, r.meters, unit, 10), r.direction });
        if (r.people < r.aboard) try out.print(" • {d} elsewhere", .{r.aboard - r.people});
    }
    return out.buffered();
}

fn vehiclePanel(c: hud.Canvas, w: *const Simulation) !void {
    if (c.ui.panel != .none) return;
    const p = &w.owner;
    const h = p.vehicle.?;
    const a = w.ops.find(h) orelse return;
    const e = w.population.?.registry.read(h) orelse return;
    const pilot = e.role == .helicopter;
    const passenger = p.mode == .ride;
    const stopped = manual.stopped(w);
    const shuttle = e.role == .bus and !passenger;
    const width = @min(if (shuttle) @as(f32, 670) else 590, c.width - 20);
    const x = (c.width - width) * 0.5;
    const y = c.height - 101;
    const print = std.fmt.bufPrint;
    var line: [280]u8 = undefined;
    var altitude: [32]u8 = undefined;
    var speed: [32]u8 = undefined;
    var details: [128]u8 = undefined;
    const m = &park.world.get().map;
    const where = if (pilot)
        try print(&details, "{s} above ground", .{prefs.length(&altitude, @max(0, e.y - @max(m.water_level, m.groundY(e.x, e.z))), c.ui.settings.height_unit)})
    else if (shuttle)
        try busRequests(&details, manual.requests(w, h), c.ui.settings.dist_unit)
    else if (ride.canRide(e.role)) try print(&details, "Crew seat   •   {d} passenger{s}", .{ a.duty.seats, if (a.duty.seats == 1) @as([]const u8, "") else "s" }) else if (a.duty.job.order != 0) try print(&details, "Job #{d}", .{a.duty.job.order}) else "On duty";
    try c.plate(x, y, width, 91);
    try c.centered(x + 7, y + 10, width - 14, try print(&line, "{s}   •   {s}/s   •   {s}", .{ ride.label(e.role), prefs.length(&speed, p.velocity, c.ui.settings.dist_unit), where }), 14, ink);
    const job = manual.prompt(w, h, &line);
    const note: []const u8 = if (passenger)
        (if (pilot) "The pilot has control until the rescue is complete." else if (stopped) "The driver is waiting at the stop." else "Riding    •    Wait for a stop to get off.")
    else if (pilot and w.time.tick - p.entered < motor.spool) "Starting the rotor …" else if (job.len != 0) job else if (pilot) if (motor.canLand(w, e)) "Ready to lift off" else "Land on open ground or a pad to step out" else if (stopped) "Stopped    •    The crew will take over when you leave." else "Come to a stop to get out.";
    var remap: [320]u8 = undefined;
    const prompt = if (note.len >= 3 and (note[0] == 'H' or note[0] == 'E') and note[1] == ' ' and note[2] == ' ')
        try print(&remap, "{s}  {s}", .{ key(c, if (note[0] == 'H') .hand_call else .drive), note[3..] })
    else
        note;
    try c.centered(x + 8, y + 33, width - 16, prompt, 13, ink);
    try c.box(x + 6, y + 56, width - 12, 29, 6, ink);
    const help = if (passenger) try print(&line, "{s} view    •    Mouse to look around    •    {s}", .{ key(c, .view), if (pilot) "Back to the controls after the call" else try print(&details, "{s} get out at a stop", .{key(c, .use)}) }) else try print(&line, "{s}{s} {s}{s} steer    •    {s}    •    {s} view    •    {s} get out", .{ key(c, .forward), key(c, .back), key(c, .left), key(c, .right), if (pilot) try print(&details, "{s} rise    •    {s} descend", .{ key(c, .climb), key(c, .descend) }) else try print(&details, "{s} brake or reverse", .{key(c, .back)}), key(c, .view), key(c, .use) });
    try c.centered(x + 10, y + 64, width - 20, help, 12, paper);
}

// Both landmarks come from the same story state as the interaction prompt.
// A lone man looking away from the gate and a curved, half-buried tooth.
fn clues(mesh: *geo.Mesh, models: ?*Library, w: *const Simulation) !void {
    const tale = @import("../story.zig");
    const m = &park.world.get().map;
    if (tale.stranger(w)) |pos| {
        const at = point(.{ pos[0], m.groundY(pos[0], pos[1]), pos[1] });
        const gate = tale.pos(m.gate[0]).?;
        const near = w.owner.exposed() and std.math.hypot(w.owner.x - pos[0], w.owner.z - pos[1]) < 4;
        const yaw: f32 = @floatCast(if (near) std.math.atan2(w.owner.x - pos[0], w.owner.z - pos[1]) else std.math.atan2(pos[0] - gate[0], pos[1] - gate[1]));
        const shown = if (models) |lib| try lib.passenger(.{ .kind = .staff, .index = 0x108001, .generation = 1 }, .{ .type_id = 10, .look = .{ 0, 1 + 6 * 8, 0, 0 }, .scale = .{ 0.94, 1.02, 0.94 } }, at, yaw) else false;
        if (!shown) try figure(mesh, null, w, at, yaw, &.{});
    }
    if (tale.tooth(w)) |pos| {
        var at = point(.{ pos[0], m.groundY(pos[0], pos[1]) - 0.15, pos[1] });
        const yaw = @as(f32, @floatFromInt(@mod(w.story.fang *% 7919, 628))) / 100;
        var radius: f32 = 0.2;
        for (0..5) |k| {
            const i: f32 = @floatFromInt(k);
            const lean = 0.35 + 0.16 * i;
            const top = radius * if (k == 4) @as(f32, 0.05) else 0.78;
            const end = geo.local(at, yaw, .{ 0, 0.3 * @cos(lean), 0.3 * @sin(lean) });
            try mesh.tube(at, end, radius, top, 8, geo.tint(0xede6cc, 0.84 + 0.04 * i));
            at = end;
            radius = top;
        }
    }
}
