//! The strategy camera keeps its previous orbit. The owner's camera uses
//! the same controls, surfaces, north and interpolation as the world.
const std = @import("std");
const park = @import("park");
const rooms = @import("../game/buildings/rooms.zig");
const interaction = @import("../game/player/interaction.zig");
const prefs = @import("../ui/management/preferences.zig");
const cab = @import("cockpit.zig");
const ride = @import("../game/player/owner_ride.zig");
const motor = @import("../game/player/owner_motor.zig");
const manual = @import("../game/vehicles/vehicle_manual.zig");
const owner = @import("../game/player/owner.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const Orbit = @import("rendering/camera.zig").Orbit;
const geo = @import("rendering/mesh.zig");
const clay = @import("../ui/clay.zig");
const Rect = clay.Rect;
const hud = @import("../ui/hud/hud.zig");
const Library = @import("models.zig").Library;
const Vec = geo.Vec;
const pi = std.math.pi;
const ink = 0x2b231d;
const paper = 0xf3e7cb;
const red = 0xa8432f;

pub const Controls = struct {
    from: ?Orbit = null,
    width: f32 = 4.6,
    jumping: bool = false,
    run: bool = true,
    aim: bool = false,
    stance: owner.Stance = .stand,
    free: bool = false,

    // Crouch (C or Shift) and prone (Z) are toggles: a press changes the
    // stance and it holds until the next press, a jump or a run.
    pub fn posture(ctrl: *Controls, p: *const owner.State) owner.Stance {
        if (p.vehicle != null or p.swimming) ctrl.stance = .stand;
        return ctrl.stance;
    }

    pub fn press(ctrl: *Controls, p: *const owner.State, action: enum { run, crouch, prone, jump }) void {
        if (p.vehicle != null) return;
        // 0.3.1 changed stance only on open ground, never in a room or on a deck.
        if (action != .run and (p.mode != .foot or p.swimming or p.jump > 0)) return;
        const pose = ctrl.stance;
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
        const position = p.position(s.time.alpha());
        const base = point(position);
        var eye = point(p.eyeAt(position));
        var look_yaw = p.yaw;
        var slope: f32 = 0;
        var centre = base;
        var flight_head: ?[3]f64 = null;
        if (p.vehicle) |h| if (s.population.?.registry.read(h)) |e| {
            const body = ride.pose(s, e, s.time.alpha());
            centre = point(body.base);
            if (e.role == .helicopter) flight_head = .{ body.base[0], body.base[1] + @import("../game/player/owner_chase.zig").flight_height, body.base[2] };
            const tilt = cab.Tilt.of(body);
            eye = tilt.offset(centre, @floatCast(body.yaw), cab.eye(e.role, p.mode == .ride));
            // Keep the horizon stable when banking. Follow the road in
            // the direction the player is looking, even through a side window.
            slope = @floatCast(body.slope(p.yaw - p.driver_yaw));
            look_yaw += body.yaw - p.driver_yaw;
        };
        const yaw: f32 = @floatCast(look_yaw + pi);
        const pitch: f32 = @floatCast(-p.pitch);
        orbit.* = .{ .extent = orbit.extent, .distance = 0, .target = eye, .yaw = yaw, .pitch = pitch + slope, .vertical_fov = 70 };
        if (ctrl.aim) {
            const offset = @import("../game/survival/survival_gear.zig").sway(s);
            orbit.yaw += @floatCast(offset.yaw);
            orbit.pitch -= @floatCast(offset.pitch);
            orbit.vertical_fov = 70.0 / 1.35;
            return;
        }
        var boom = ctrl.width;
        if (p.mode == .deck) {
            if (@import("../game/buildings/decks.zig").route(s, p.lot)) |way| {
                // Keep switchbacks from obscuring the owner in chase view.
                if (p.deck_dist < way.total) boom = @min(boom, 2.2);
                if (@import("../game/player/owner_deck.zig").enclosedPitch(&way, p)) |angle| {
                    orbit.pitch = std.math.clamp(pitch - @as(f32, @floatCast(angle)), -1.47, 1.47);
                    return;
                }
            }
        }
        if (p.first) return;
        const eyes = orbit.*;
        eye[1] -= @floatCast(p.chaseDrop());
        var clearance: f32 = 0.64;
        if (p.mode == .room) {
            // Interior.camera_reach kept at most four metres behind the
            // player. A closer view than 1.3 m would put the head in shot.
            boom = @min(boom, 4);
            clearance = 1.3;
        }
        if (p.vehicle) |h| if (s.population.?.registry.read(h)) |e| {
            // Follow the chassis, independent of seat offset and body lean.
            eye = if (flight_head) |v| point(v) else geo.add(centre, .{ 0, 1.9, 0 });
            clearance = cab.chaseClearance(e.role);
            boom *= switch (e.role) {
                .bus => @as(f32, 2.75),
                .helicopter => 3.6,
                .tour => 2.2,
                else => 1.7,
            };
            boom = @max(boom, clearance + 0.25);
        };
        orbit.target = eye;
        orbit.pitch = @floatCast(-p.chasePitch());
        if (p.mode == .balloon) {
            // The envelope starts just above the burner's suspension
            // cables. Stay below its taper when looking down at the herd.
            orbit.pitch = @min(orbit.pitch, 0.56);
            boom = @max(5.5, boom * 1.85);
            clearance = 2.4;
        }
        orbit.vertical_fov = 58;
        if (flight_head) |head| {
            // Keep the same precision as the reticle at cell boundaries.
            orbit.pitch = @floatCast(@import("../game/player/owner_chase.zig").flight(s, head, look_yaw, -p.chasePitch(), boom));
            orbit.distance = boom;
            return;
        }
        @import("chase.zig").follow(s, orbit, boom, clearance);
        // Restore the lens as well as the position. Otherwise squeezing
        // past a corner briefly zooms in while looking through the eyes.
        if (p.vehicle == null and orbit.distance < clearance) orbit.* = eyes;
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
    if (models) |lib| if (try lib.owner(at, yaw, p, w.isReserve(), if (p.active()) @floatCast(w.clothing.mud) else 0)) return;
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

pub fn interior(mesh: *geo.Mesh, models: ?*Library, w: *Simulation, f: rooms.Frame) !void {
    const origin = point(f.origin);
    const furnished = if (models) |lib| try lib.room(w, f.layout, origin) else false;
    if (std.mem.eql(u8, f.layout.key, "hq")) try @import("../ui/office/workstation.zig").hardware(mesh, models, w, furnished);
    if (furnished) {
        const contents = try @import("room_displays.zig").Contents.read(w, f.layout.key, w.owner.lot);
        try contents.drawWith(mesh, models.?, f.layout.key, origin);
        return;
    }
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
    if (p.mode != .room) try @import("wild_splash.zig").outdoor(mesh, w, orbit.camera(1).eye);
    if (p.active() and p.until_morning == 0 and !p.first and orbit.distance >= 0.64) {
        var base = point(p.position(w.time.alpha()));
        var yaw = p.yaw;
        if (p.vehicle) |h| if (w.population.?.registry.read(h)) |e| {
            const body = ride.pose(w, e, w.time.alpha());
            const seat = ride.driver(e.role, p.mode == .ride);
            yaw = body.yaw;
            base = cab.Tilt.of(body).offset(point(body.base), @floatCast(yaw), point(seat.offset));
        };
        try figure(mesh, models, w, base, @floatCast(yaw), p);
    }
}

pub fn hint(c: hud.Canvas) !void {
    var buf: [140]u8 = undefined;
    const text = if (c.ui.walk_valid) try std.fmt.bufPrint(&buf, "Click to start here    •    {s} for the nearest path    •    Esc to cancel", .{key(c, .walk_mode)}) else try std.fmt.bufPrint(&buf, "Choose open ground or press {s} to start near a path", .{key(c, .walk_mode)});
    const r = footStrip(c, c.bodyWidth(text, 13) + 32, 39, 68);
    try c.plate(r.x, r.y, r.w, r.h);
    try c.centered(r.x, r.y + 13, r.w, text, 13, if (c.ui.walk_valid) ink else red);
}

pub fn moveKey(code: u32) bool {
    const sdl = @import("rendering/gpu.zig").sdl;
    return switch (code) {
        sdl.SDLK_W, sdl.SDLK_A, sdl.SDLK_S, sdl.SDLK_D, sdl.SDLK_LEFT, sdl.SDLK_RIGHT, sdl.SDLK_UP, sdl.SDLK_DOWN => true,
        else => false,
    };
}

const Handle = @import("../game/simulation/entities.zig").Handle;
const effort = @import("../game/staff/staff_effort.zig");

/// Keep the confirmation visible when a worker or guest moves out of reach
/// during their reply. Only this grace period runs in real time. The
/// displayed work bonus always comes from the same simulation clock as the
/// roster. A worker's boost lasts until the end of the game day. A guest's
/// lifts the whole party's rating for the rest of the visit.
pub const Encouragement = struct {
    recent: ?Handle = null,
    life: f32 = 0,
    refreshed: bool = false,

    pub fn speaker(self: *Encouragement, w: *const Simulation, event: @import("../game/simulation/events.zig").Event) ?Handle {
        if (event.kind != .owner) return null;
        const h = event.subject orelse return null;
        const eq = std.mem.eql;
        const crew = eq(u8, event.detail, "crew_fresh") or eq(u8, event.detail, "crew_talk");
        if (h.kind == .vehicle and !crew) return null;
        const worker = eq(u8, event.detail, "worker_fresh") or eq(u8, event.detail, "worker");
        const guest = eq(u8, event.detail, "guest_first") or eq(u8, event.detail, "guest");
        self.* = .{};
        if (((crew or worker) and w.owner.boosted(h, w.time.tick)) or (guest and metOwner(w, h))) {
            self.* = .{ .recent = h, .life = 6, .refreshed = eq(u8, event.detail, "worker") or eq(u8, event.detail, "crew_talk") or eq(u8, event.detail, "guest") };
        }
        return h;
    }

    fn label(self: Encouragement, w: *const Simulation, target: ?interaction.Target, buf: []u8) ?[]const u8 {
        const recent = if (self.life > 0) self.recent else null;
        const focused = if (target) |t| switch (t.kind) {
            .worker, .drive, .fly, .guest => t.h,
            else => null,
        } else null;
        const h = recent orelse focused orelse return null;
        if (h.kind == .guest) {
            if (!metOwner(w, h)) return null;
            const name = @import("../game/simulation/people_names.zig").visitor(w, h) orelse return null;
            const percent = @as(u32, @intFromFloat(@round(mood.Mood.met_owner_bonus * 100)));
            const again: []const u8 = if (recent != null and self.refreshed) "    •    Already met you" else "";
            return std.fmt.bufPrint(buf, "{s} {s}    •    +{d}% satisfaction this visit{s}", .{
                name.first, name.last, percent, again,
            }) catch null;
        }
        const left = effort.remaining(w, h);
        if (left == 0) return null;
        const name = @import("../game/simulation/people_names.zig").staff(w, h) orelse return null;
        const percent = @as(u32, @intFromFloat(@round((effort.bonus - 1) * 100)));
        const again: []const u8 = if (recent != null and self.refreshed) "    •    Already encouraged today" else "";
        return std.fmt.bufPrint(buf, "{s} {s}    •    +{d}% productivity today    •    {d}:{d:0>2} left{s}", .{
            name.first, name.last, percent, left / 60, left % 60, again,
        }) catch null;
    }
};

const mood = @import("../game/visitors/visitor_mood.zig");

fn metOwner(w: *const Simulation, h: Handle) bool {
    if (h.kind != .guest or w.population == null or !w.population.?.registry.contains(h)) return false;
    return w.visits.feedback.note(h.index).saw(.met_owner);
}

pub fn panel(c: hud.Canvas, w: *Simulation) !void {
    const p = &w.owner;
    const survival = w.isReserve() and !w.scenario.mission();
    const fx = &c.ui.survival.fx;
    const flash = std.math.clamp((fx.danger - 1.1) / 0.3, 0, 1) * 0.45;
    const red_edge: f32 = @floatCast((0.5 - p.health) * 0.3);
    if (!p.dead and @max(flash, red_edge) > 0.01)
        try c.shade(0, 0, c.width, c.height, 0, 0xbf0d05, @max(flash, red_edge));
    if (!survival) {
        try @import("../ui/hud/hit_marker.zig").bite(c, @floatCast(p.yaw - fx.source), fx.danger);
        if (p.vehicle == null or vehicleNeeds(p)) try needs(c, p);
        if (p.first and p.until_morning == 0 and !(p.mode == .fly and w.story.gun.armed)) try crosshair(c, 0);
    }
    if (p.vehicle) |h| {
        if (w.survival.outpost.truck) |truck| if (h.eql(truck)) return @import("survival.zig").draw(c, w);
        return vehiclePanel(c, w);
    }
    // A single prompt directly above the need meters. Outdoors in a reserve
    // the equipped tool and the nearby object share the survival prompt.
    const outdoor = survival and (p.mode == .foot or p.mode == .deck);
    var tracks_bottom: f32 = 96;
    if (!outdoor and c.ui.panel == .none and w.story.talk == null and !w.survival.life.asleep) {
        const target = interaction.target(w);
        var buf: [180]u8 = undefined;
        const text: ?[]const u8 = if (p.until_morning != 0)
            try std.fmt.bufPrint(&buf, "Sleeping until morning    •    {s} to wake", .{key(c, .use)})
        else if (p.mode == .deck and (target == null or target.?.kind == .back))
            // He walks the stairs and the tunnel freely, so they need no keys.
            null
        else if (p.mode == .balloon)
            "Balloon ride    •    Returning after the circuit"
        else if (target) |action|
            action.promptKeys(&buf, key(c, .use), key(c, .drive))
        else
            null;
        if (text) |label| try prompt(c, if (survival) 143 else 54, label);
        if (p.mode == .foot and !p.dead) {
            if (c.ui.encouragement.label(w, target, &buf)) |boost| {
                const r = footStrip(c, c.bodyWidth(boost, 13) + 28, 30, tracks_bottom);
                try c.box(r.x, r.y, r.w, r.h, 6, 0x205644);
                try c.centered(r.x + 6, r.y + 8, r.w - 12, boost, 13, paper);
                tracks_bottom += r.h + 6;
            }
        }
    }
    if (!survival) try @import("animal_tracks.zig").hint(c, w, tracks_bottom);
    if (survival) try @import("survival.zig").draw(c, w);
}

/// The walking plus is white on a dark outline. The rifle at the hip
/// uses fine near-black ticks and a square aim point, with a single
/// physical pixel of light around them even at fractional UI scales.
pub fn crosshair(c: hud.Canvas, gap: f32) !void {
    if (c.ui.panel != .none or c.ui.at_desk or c.ui.survival.free_pointer) return;
    const point_at = @import("../ui/hud/hit_marker.zig").center(c);
    const x = point_at.x;
    const y = point_at.y;
    const scale = c.ui.scale;
    const weight = @max(1, @round(2 * scale)) / scale;
    if (gap == 0) {
        for ([_]f32{ 2, 0 }) |edge| {
            const col: u32 = if (edge != 0) 0 else 0xffffff;
            const alpha: f32 = if (edge != 0) 0.6 else 0.85;
            const half = weight * 0.5 + edge;
            try c.shade(x - 6 - edge, y - half, 12 + 2 * edge, 2 * half, 0, col, alpha);
            const arm = 6 + edge - half;
            try c.shade(x - half, y - 6 - edge, 2 * half, arm, 0, col, alpha);
            try c.shade(x - half, y + half, 2 * half, arm, 0, col, alpha);
        }
        return;
    }
    for ([_]f32{ 1 / scale, 0 }) |pad| {
        const col: u32 = if (pad != 0) 0xffffff else 0x050505;
        const alpha: f32 = if (pad != 0) 0.28 else 0.95;
        const w = weight + 2 * pad;
        for ([_]f32{ gap, -gap - 9 }) |offset| {
            try c.shade(x + offset - pad, y - w * 0.5, 9 + 2 * pad, w, 0, col, alpha);
            try c.shade(x - w * 0.5, y + offset - pad, w, 9 + 2 * pad, 0, col, alpha);
        }
        try c.shade(x - w * 0.5, y - w * 0.5, w, w, 0, col, alpha);
    }
}

// Center on the camera until a wide prompt reaches the map. The last
// line sits below the map image and only shares the navigation controls.
pub fn footStrip(c: hud.Canvas, preferred: f32, height: f32, bottom: f32) Rect {
    const right = if (bottom < 60 and bottom + height <= 60) c.width - 176 else if (c.ui.settings.minimap) @import("../ui/hud/overlay.zig").bounds(c, false).left - 8 else c.width - 10;
    const width = @min(preferred, right - 10);
    const area = Rect{ .w = right, .h = c.height - bottom };
    if ((c.width + width) / 2 > right) return clay.anchor(area, width, height, .end, .end);
    return clay.anchor(.{ .w = c.width, .h = area.h }, width, height, .center, .end);
}

fn prompt(c: hud.Canvas, bottom: f32, label: []const u8) !void {
    const r = footStrip(c, c.bodyWidth(label, 13) + 28, 36, bottom);
    try c.plate(r.x, r.y, r.w, r.h);
    try c.centered(r.x + 6, r.y + 11, r.w - 12, label, 13, ink);
}

/// Keep the labels beside their meters when there is room. At narrow
/// widths stack labels above them to leave every gauge readable.
fn needs(c: hud.Canvas, p: *const owner.State) !void {
    var buf: [120]u8 = undefined;
    const label: []const u8 = if (p.until_morning > 0) "Asleep" else switch (p.mode) {
        .sitting => "Sitting",
        .ride => "Riding",
        .drive => "Driving",
        .fly => "Flying the helicopter",
        .balloon => "Taking in the view",
        else => if (p.swimming) "Swimming" else if (p.mode == .foot and p.lot != 0) "Waiting for the bus" else try std.fmt.bufPrint(&buf, "{s} ({s} {s}){s}", .{
            if (p.running) @as([]const u8, "Running") else "Walking",
            key(c, .run),
            if (p.running) @as([]const u8, "walks") else "runs",
            switch (p.mode) {
                .room => @as([]const u8, "   |   Indoors"),
                .deck => "   |   On the viewing deck",
                else => "",
            },
        }),
    };
    const values = [_]f64{ p.health, 1 - p.hunger, 1 - p.thirst, 1 - p.bladder, p.energy };
    const labels = [_][]const u8{ "Health", "Food", "Drink", "Restroom", "Energy" };
    const first: usize = @intFromBool(p.health >= 0.995);
    const count = values.len - first;
    const n: f32 = @floatFromInt(count);
    const description = c.bodyWidth(label, 12);
    var total = description + 24 + 12 * n;
    var widths: [6]f32 = undefined;
    widths[0] = description;
    for (labels[first..], 1..) |name, i| {
        widths[i] = c.bodyWidth(name, 11.5) + 6 + 54;
        total += widths[i];
    }
    const box = footStrip(c, total, 40, 10);
    const stacked = total > box.w;
    if (stacked) {
        widths[0] = @min(description, box.w * 0.35);
        @memset(widths[1..], 0);
    }
    try c.plate(box.x, box.y, box.w, box.h);
    var parts: [6]Rect = undefined;
    clay.row(box.inset(12, 5), 12, widths[0 .. count + 1], parts[0 .. count + 1]);
    const text = parts[0];
    try c.centered(text.x - 2, text.y + 9, text.w + 4, label, 12, ink);
    for (values[first..], labels[first..], parts[1 .. count + 1]) |amount, name, r| {
        const v: f32 = @floatCast(std.math.clamp(amount, 0, 1));
        const bar = if (stacked) clay.anchor(r, r.w, 8, .center, .end) else clay.anchor(r, 54, 8, .end, .center);
        if (stacked) try c.centered(r.x, r.y + 2, r.w, name, 11.5, 0x554b3f) else try c.text(r.x, r.y + 9, name, 11.5, 0x554b3f);
        try c.box(bar.x, bar.y, bar.w, bar.h, 3, 0xd3c4a2);
        if (v > 0) try c.box(bar.x, bar.y, bar.w * v, bar.h, @min(3, bar.w * v / 2), @import("../ui/hud/readout.zig").needColor(v));
        if (r.contains(c.ui.mouse[0], c.ui.mouse[1])) {
            var tip: [32]u8 = undefined;
            const words = try std.fmt.bufPrint(&tip, "{s} {d:.0}%", .{ name, v * 100 });
            const tw = c.bodyWidth(words, 11.5) + 20;
            const left = @min(r.x, box.x + box.w - tw);
            try c.box(left, box.y - 28, tw, 26, 4, 0x1e4a48);
            try c.centered(left, box.y - 21, tw, words, 11.5, paper);
        }
    }
}

fn key(c: hud.Canvas, code: @import("../ui/bindings.zig").Id) []const u8 {
    return c.ui.settings.label(code);
}

pub fn driverJob(buf: []u8, notice: manual.Notice, unit: prefs.Distance) []const u8 {
    const target = notice.destination orelse return notice.text;
    var distance: [32]u8 = undefined;
    return std.fmt.bufPrint(buf, "{s}   {s} {s}", .{
        notice.text,
        prefs.steppedDistance(&distance, target.meters, unit, target.step),
        target.direction,
    }) catch notice.text;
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

fn vehicleNeeds(p: *const owner.State) bool {
    return p.health < 0.995 or p.hunger >= 0.7 or p.thirst >= 0.7 or p.bladder >= 0.7 or p.energy <= 0.3;
}

const VehicleStrip = struct {
    box: Rect,
    size: f32,
    cells: [3]Rect = @splat(.{ .w = 0, .h = 0 }),

    // Role and speed, actual call, context keys. Wrap whole groups so a
    // binding always stays with its action and an exit is never clipped off.
    fn layout(c: hud.Canvas, p: *const owner.State, words: [3][]const u8) VehicleStrip {
        const bottom: f32 = if (vehicleNeeds(p)) 54 else 10;
        const padding: f32 = if (c.width < 700) 8 else 12;
        const max_width = @max(1, footStrip(c, c.width, 71, bottom).w - padding * 2);
        const size: f32 = if (max_width < 400) 11.5 else 13;
        var lengths: [3]f32 = @splat(0);
        var line: [3]usize = @splat(0);
        var widths: [3]f32 = @splat(0);
        var count: usize = 1;
        const gap = 16;
        for (words, 0..) |word, index| {
            if (word.len == 0) continue;
            const length = @ceil(c.bodyWidth(word, size)) + 4;
            if (lengths[count - 1] != 0 and lengths[count - 1] + gap + length > max_width) count += 1;
            line[index] = count - 1;
            widths[index] = @min(length, max_width);
            if (lengths[count - 1] != 0) lengths[count - 1] += gap;
            lengths[count - 1] += widths[index];
        }
        const height: f32 = 14 + @as(f32, @floatFromInt(count)) * 19;
        var result = VehicleStrip{ .box = footStrip(c, @max(lengths[0], lengths[1], lengths[2]) + padding * 2, height, bottom), .size = size };
        var rows: [3]Rect = undefined;
        const equal = [_]f32{ 0, 0, 0 };
        clay.column(result.box.inset(padding, 7), 0, equal[0..count], rows[0..count]);
        for (rows[0..count], 0..) |row, index| {
            var slots: [3]usize = undefined;
            var sizes: [3]f32 = undefined;
            var n: usize = 0;
            for (words, 0..) |word, i| {
                if (word.len == 0 or line[i] != index) continue;
                slots[n] = i;
                sizes[n] = widths[i];
                n += 1;
            }
            var cells: [3]Rect = undefined;
            clay.flow(row, false, .center, .center, gap, sizes[0..n], -1, cells[0..n]);
            for (slots[0..n], cells[0..n]) |slot, cell| result.cells[slot] = cell;
        }
        return result;
    }
};

// Both Clay measurement and text drawing borrow the same formatted
// strings, including a job description that may already live in line.
const VehicleWords = struct {
    title: [232]u8,
    line: [280]u8,
    guided: [320]u8,
    reverse: [128]u8,
    remap: [340]u8,
    controls: [240]u8,
};

fn vehicleReadout(storage: *VehicleWords, c: hud.Canvas, w: *const Simulation) !?[3][]const u8 {
    const p = &w.owner;
    const h = p.vehicle.?;
    const a = w.ops.find(h) orelse return null;
    const e = w.population.?.registry.read(h) orelse return null;
    const pilot = e.role == .helicopter;
    const passenger = p.mode == .ride;
    const stopped = if (passenger) ride.boardable(w, h) else manual.stopped(w);
    const shuttle = e.role == .bus and !passenger;
    const print = std.fmt.bufPrint;
    var altitude: [32]u8 = undefined;
    var speed: [32]u8 = undefined;
    var details: [128]u8 = undefined;
    const m = &park.world.get().map;
    const where = if (pilot)
        try print(&details, "{s} above ground", .{prefs.length(&altitude, @max(0, e.y - @max(m.water_level, m.groundY(e.x, e.z))), c.ui.settings.height_unit)})
    else if (shuttle)
        try busRequests(&details, manual.requests(w, h), c.ui.settings.dist_unit)
    else if (ride.canRide(e.role)) try print(&details, "{d} aboard", .{a.duty.seats}) else "";
    const metrics = try print(&storage.title, "{s}   •   {s}/s{s}{s}", .{
        ride.label(e.role), prefs.length(&speed, p.velocity, c.ui.settings.dist_unit),
        if (where.len == 0) @as([]const u8, "") else "   •   ",
        where,
    });
    const job = driverJob(&storage.guided, manual.notice(w, h, &storage.line), c.ui.settings.dist_unit);
    const note: []const u8 = if (passenger)
        (if (pilot) "Pilot in control" else if (stopped) "" else if (e.role == .tour) "Exit at the station" else "Exit at the next stop")
    else if (pilot and p.rotor_wait != 0) "Starting the rotor …" else if (job.len != 0) job else if (!pilot and motor.backingOut(w, e))
        try print(&storage.reverse, "Hold {s} to back out of the bay", .{key(c, .back)})
    else
        "";
    const message = try vehicleNote(c, note, &storage.remap);
    var out = std.Io.Writer.fixed(&storage.controls);
    if (passenger) {
        if (e.role == .bus) try out.print("{s}  Map    ", .{key(c, .walk_mode)});
        try out.print("{s}  View", .{key(c, .view)});
    } else if (pilot) {
        var gun: [112]u8 = undefined;
        try out.writeAll(try @import("story_gun.zig").status(c, w, &gun));
        if (a.duty.job.order != 0 and !std.mem.startsWith(u8, note, "H  ")) try out.print("    {s}  Pilot", .{key(c, .hand_call)});
    }
    const exit = if (pilot) !passenger and motor.canLand(w, e) else stopped;
    if (exit) {
        if (out.buffered().len != 0) try out.writeAll("    ");
        try out.print("{s}  Get out", .{key(c, .use)});
    }
    return .{ metrics, message, out.buffered() };
}

fn vehiclePanel(c: hud.Canvas, w: *const Simulation) !void {
    if (c.ui.panel != .none) return;
    var storage: VehicleWords = undefined;
    const words = try vehicleReadout(&storage, c, w) orelse return;
    const p = &w.owner;
    const strip = VehicleStrip.layout(c, p, words);
    try c.plate(strip.box.x, strip.box.y, strip.box.w, strip.box.h);
    const colors = [_]u32{ ink, 0x1e4a48, if (p.mode == .fly and w.story.gun.armed) red else 0x1e4a48 };
    for (words, strip.cells, colors) |word, cell, color| {
        if (word.len != 0) try c.centered(cell.x, cell.y + (cell.h - strip.size) / 2, cell.w, word, strip.size, color);
    }
}

fn vehicleNote(c: hud.Canvas, note: []const u8, buf: []u8) ![]const u8 {
    if (note.len >= 3 and (note[0] == 'H' or note[0] == 'E') and note[1] == ' ' and note[2] == ' ')
        return std.fmt.bufPrint(buf, "{s}  {s}", .{ key(c, if (note[0] == 'H') .hand_call else .drive), note[3..] });
    return note;
}

// Both landmarks come from the same story state as the interaction prompt.
// A lone man looking away from the gate and a curved, half-buried tooth.
fn clues(mesh: *geo.Mesh, models: ?*Library, w: *const Simulation) !void {
    const tale = @import("../game/missions/story.zig");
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
        // The Blender tooth follows the same five lengths (tools/blender/props).
        if (models) |lib| if (try lib.furnishing("camp/tooth", @import("rendering/bounds.zig").world(at, yaw, @splat(1)))) return;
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

test "Walk mode shows encouragement with a spoken reply, on refresh and when refocusing a crew" {
    const t = std.testing;
    const hz = @import("../integration/clock.zig").HZ;
    var catalog = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const island = try @import("../world/island.zig").create(t.allocator, &catalog, 12345, 128);
    defer t.allocator.free(island.bytes);
    var w = try Simulation.init(try @import("../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer w.deinit();
    const registry = &w.population.?.registry;
    const worker = try registry.create(.staff, .{ .role = .cleaner, .number = 17, .x = 129, .z = 15 });
    w.owner = .{ .mode = .foot, .x = 129, .z = 15 };
    var ui = hud.Ui{};
    const note = &ui.encouragement;
    var event = @import("../game/simulation/events.zig").Event{ .tick = 0, .kind = .owner };
    var buf: [180]u8 = undefined;
    const target = interaction.target(&w).?;
    try t.expect(note.label(&w, target, &buf) == null);
    try owner.apply(&w, .use, 1, &event);
    try t.expect(note.speaker(&w, event).?.eql(worker));
    ui.message("Thanks, boss!");
    try t.expect(std.mem.find(u8, note.label(&w, null, &buf).?, "+30% productivity today    •    8:00 left") != null);
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = hud.Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 };
    registry.get(worker).?.x += 12;
    try panel(c, &w);
    const confirmed = mesh.vertices.items.len;
    try t.expectEqualStrings("Thanks, boss!", ui.notice[0..ui.notice_len]);
    note.life = 0;
    mesh.clear();
    try panel(c, &w);
    try t.expect(mesh.vertices.items.len < confirmed);
    w.time.tick = 67 * hz;
    try t.expect(std.mem.find(u8, note.label(&w, target, &buf).?, "6:53 left") != null);
    registry.get(worker).?.x -= 12;
    try owner.apply(&w, .use, 2, &event);
    try t.expect(note.speaker(&w, event).?.eql(worker));
    try t.expect(std.mem.find(u8, note.label(&w, target, &buf).?, "6:53 left    •    Already encouraged today") != null);

    const crew = try registry.create(.vehicle, .{ .role = .maintenance, .number = 18 });
    w.owner.encourage(crew, effort.dayEnd(&w));
    event.subject = crew;
    event.detail = "crew_fresh";
    try t.expect(note.speaker(&w, event).?.eql(crew));
    try t.expect(!note.refreshed);
    event.detail = "crew_talk";
    try t.expect(note.speaker(&w, event).?.eql(crew) and note.refreshed);
    note.life = 0;
    for ([_]interaction.Kind{ .drive, .fly, .worker }) |kind| {
        try t.expect(note.label(&w, .{ .kind = kind, .h = crew }, &buf) != null);
    }
    w.time.tick = 480 * hz - 1;
    try t.expect(note.label(&w, .{ .kind = .drive, .h = crew }, &buf) != null);
    w.time.tick += 1;
    try t.expect(note.label(&w, .{ .kind = .drive, .h = crew }, &buf) == null);
    event.detail = "drive";
    try t.expect(note.speaker(&w, event) == null);
    event.subject = null;
    event.detail = "counter";
    try t.expect(note.speaker(&w, event) == null);
    event.subject = worker;
    event.detail = "worker_fresh";
    try t.expect(note.speaker(&w, event).?.eql(worker) and note.recent == null);
    event.detail = "adviser";
    try t.expect(note.speaker(&w, event).?.eql(worker) and note.recent == null);
    event.subject = .{ .kind = .guest, .index = 0, .generation = 1 };
    event.detail = "guest_first";
    try t.expect(note.speaker(&w, event).?.kind == .guest and note.recent == null);
}

test "Walk mode shows a met guest's satisfaction boost, on greeting and when refocusing" {
    const t = std.testing;
    var p = try @import("../game/missions/story_comparison_test.zig").opened();
    defer p.deinit();
    const s = &p.sim;
    const h = s.visits.parties.items[0].leader();
    const e = s.population.?.registry.get(h).?;
    const pos = park.world.get().map.cellCenter(50, 28);
    e.visible = true;
    e.x = pos.x;
    e.z = pos.z;
    s.owner = .{ .mode = .foot, .x = e.x, .z = e.z + 0.3 };
    var ui = hud.Ui{};
    const note = &ui.encouragement;
    var buf: [180]u8 = undefined;
    const target = interaction.target(s).?;
    try t.expectEqual(.guest, target.kind);
    try t.expect(note.label(s, target, &buf) == null);
    const before = @import("../game/visitors/visitor_people.zig").opinion(s, &s.visits.parties.items[0], &s.visits.parties.items[0].members[0]).rating;
    var event = @import("../game/simulation/events.zig").Event{ .tick = s.time.tick, .kind = .owner };
    try owner.apply(s, .use, 1, &event);
    try t.expectEqualStrings("guest_first", event.detail);
    try t.expect(note.speaker(s, event).?.eql(h) and !note.refreshed);
    const who = target.person.?;
    var expected: [120]u8 = undefined;
    try t.expectEqualStrings(try std.fmt.bufPrint(&expected, "{s} {s}    •    +5% satisfaction this visit", .{ who.first, who.last }), note.label(s, null, &buf).?);
    const after = @import("../game/visitors/visitor_people.zig").opinion(s, &s.visits.parties.items[0], &s.visits.parties.items[0].members[0]).rating;
    try t.expect(after > before);
    try owner.apply(s, .use, 2, &event);
    try t.expect(note.speaker(s, event).?.eql(h) and note.refreshed);
    try t.expect(std.mem.endsWith(u8, note.label(s, null, &buf).?, "Already met you"));
    note.life = 0;
    try t.expect(std.mem.endsWith(u8, note.label(s, target, &buf).?, "this visit"));
}

test "drive parity cockpit readout wraps service actions and leaves healthy instruments clear" {
    const t = std.testing;
    var ui = hud.Ui{};
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var c = hud.Canvas{ .ui = &ui, .mesh = &mesh, .width = 1280, .height = 720 };
    var p = owner.State{ .mode = .drive };
    try t.expect(!vehicleNeeds(&p));
    var buf: [128]u8 = undefined;
    try ui.settings.shortcuts.bind(.drive, 'v');
    try ui.settings.shortcuts.bind(.hand_call, 'p');
    try t.expectEqualStrings("V  Fix the fence", try vehicleNote(c, "E  Fix the fence", &buf));
    try t.expectEqualStrings("P  Ask the pilot", try vehicleNote(c, "H  Ask the pilot", &buf));
    const normal = VehicleStrip.layout(c, &p, .{ "Maintenance truck   •   12 m/s", "", "" });
    try t.expect(normal.box.h == 33 and normal.box.y == c.height - 43);
    const content = [3][]const u8{ "Helicopter   •   12 m/s   •   55 m above ground", "P  Ask the pilot to collect Robert Jones   180 m NE", "G  Arm gun    F  Get out" };
    for ([_]f32{ 1280, 960, 720, 640 }) |width| {
        c.width = width;
        const strip = VehicleStrip.layout(c, &p, content);
        try t.expect(strip.box.x >= 9);
        for (strip.cells, content, 0..) |cell, word, i| {
            try t.expect(cell.x >= strip.box.x and cell.x + cell.w <= strip.box.x + strip.box.w);
            try t.expect(cell.y > strip.box.y and cell.y + cell.h < strip.box.y + strip.box.h);
            errdefer std.debug.print("display {d} cell {d} needs {d} got {d} box {d}\n", .{ width, i, c.bodyWidth(word, strip.size), cell.w, strip.box.w });
            try t.expect(cell.w - 4 >= c.bodyWidth(word, strip.size));
            if (i != 0) {
                const before = strip.cells[i - 1];
                try t.expect(cell.y >= before.y + before.h or cell.x >= before.x + before.w);
            }
        }
        if (width == 640) try t.expect(strip.box.h > 33);
    }
    for ([_]owner.State{ .{ .health = 0.97 }, .{ .thirst = 0.71 }, .{ .hunger = 0.7 }, .{ .bladder = 0.7 }, .{ .energy = 0.29 } }) |low| {
        p = low;
        try t.expect(vehicleNeeds(&p));
        const strip = VehicleStrip.layout(c, &p, content);
        try t.expect(strip.box.y + strip.box.h <= c.height - 54);
    }
}

test "drive parity remapped instruments follow the bay, steering, repair and pilot handover" {
    const t = std.testing;
    const fixture = @import("../game/staff/operation_test.zig");
    var ui = hud.Ui{};
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = hud.Canvas{ .ui = &ui, .mesh = &mesh, .width = 640, .height = 360 };
    var storage: VehicleWords = undefined;
    const keys = &ui.settings.shortcuts;
    try keys.bind(.back, 'b');
    try keys.bind(.use, 'j');
    try keys.bind(.drive, 'v');
    try keys.bind(.hand_call, 'p');
    {
        var f = try fixture.Park.init();
        defer f.deinit();
        const s = &f.s;
        const h = s.ops.at(30, 0).?.duty.person;
        try s.submit(.{ .owner = .{ .take = h } });
        const bay = (try vehicleReadout(&storage, c, s)).?;
        try t.expect(std.mem.indexOf(u8, bay[0], "0.0 m/s") != null);
        try t.expectEqualStrings("Hold B to back out of the bay", bay[1]);
        try t.expectEqualStrings("J  Get out", bay[2]);
        try owner.steer(s, .{ .forward = -1, .yaw = s.owner.yaw, .ticks = 30 });
        for (0..30) |_| try s.step();
        ui.settings.dist_unit = .feet;
        const moving = (try vehicleReadout(&storage, c, s)).?;
        try t.expect(std.mem.indexOf(u8, moving[0], "-15.7 ft/s") != null);
        try t.expectEqual(0, moving[2].len);
        for (0..90) |_| try s.step();
        try s.submit(.{ .owner = .use });
        try s.submit(.{ .owner = .{ .take = h } });
        const e = s.population.?.registry.get(h).?;
        e.x = 133;
        e.z = 56;
        s.buildings.rows.items[s.buildings.index(12).?].broken = true;
        const work = (try vehicleReadout(&storage, c, s)).?;
        try t.expect(std.mem.startsWith(u8, work[1], "V  Fix Restaurant #12"));
        try t.expectEqualStrings("J  Get out", work[2]);
        try s.submit(.{ .owner = .drive });
        const after = (try vehicleReadout(&storage, c, s)).?;
        try t.expect(std.mem.indexOf(u8, after[1], "Restaurant #12") == null);
    }
    {
        var f = try fixture.Park.init();
        defer f.deinit();
        const s = &f.s;
        const id = try fixture.helipad(s);
        const person = try fixture.firstCouple(s);
        try t.expect(try @import("../game/staff/operations.zig").emergency(s, person, .heart));
        const h = s.ops.at(id, 0).?.duty.person;
        try s.submit(.{ .owner = .{ .take = h } });
        const start = (try vehicleReadout(&storage, c, s)).?;
        try t.expect(std.mem.indexOf(u8, start[1], "rotor") != null);
        s.owner.rotor_wait = 0;
        const e = s.population.?.registry.get(h).?;
        e.y = park.world.get().map.groundY(e.x, e.z) + 10;
        ui.settings.height_unit = .feet;
        ui.settings.dist_unit = .yards;
        const call = (try vehicleReadout(&storage, c, s)).?;
        try t.expect(std.mem.indexOf(u8, call[0], "32.8 ft above ground") != null);
        try t.expect(std.mem.indexOf(u8, call[0], "yd/s") != null);
        try t.expect(std.mem.startsWith(u8, call[1], "P  "));
        try t.expect(std.mem.indexOf(u8, call[2], "Get out") == null);
        try vehiclePanel(c, s);
    }
}
