//! The player inside an animal's body. One role serves the rex and pig
//! missions and taking over any dinosaur or livestock animal in a park or
//! a reserve (Matt, 2026-12-19), or an egg in a nest until it hatches
//! (2026-12-20, `played_egg.zig`). The animal stays a row of the herd: the
//! same steps, needs, bites and meals as the AI's, with input in place of
//! its decisions (`animal_control.zig`).
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const Input = @import("owner.zig").Input;
const tired = @import("../dinosaurs/rest.zig");
const control = @import("../dinosaurs/animal_control.zig");
const flight = @import("played_flight.zig");
const sp = park.spatial;
const breeding = @import("../dinosaurs/breeding.zig");
const stock_birth = @import("../wildlife/stock_birth.zig");
const egg = @import("played_egg.zig");
const swoop = @import("played_swoop.zig");
const calls = @import("../dinosaurs/calls.zig");
const stalking = @import("../dinosaurs/stalking.zig");
const lurker = @import("../wildlife/lurker.zig");

/// An egg is named by its nest: the player is the clutch's first egg.
pub const Target = union(enum) { dinosaur: Handle, stock: u32, egg: u32 };

/// A park or reserve takeover. Missions keep their role in the scenario.
/// Saved with the owner, after its own fields (`owner.State.write`).
pub const State = struct {
    kind: enum { none, dinosaur, stock, egg } = .none,
    subject: ?Handle = null,
    /// The livestock number, or the nest's id for an egg.
    stock: u32 = 0,
    first: bool = false,
    input: Input = .{ .ticks = 0 },

    pub fn target(self: *const State) ?Target {
        return switch (self.kind) {
            .none => null,
            .dinosaur => .{ .dinosaur = self.subject orelse return null },
            .stock => .{ .stock = self.stock },
            .egg => .{ .egg = self.stock },
        };
    }
    /// The nest whose egg the player is, if any.
    pub fn egg(self: *const State) ?u32 {
        return if (self.kind == .egg) self.stock else null;
    }
    pub fn valid(self: *const State) bool {
        if (!self.input.valid()) return false;
        return switch (self.kind) {
            .none => self.subject == null and self.stock == 0 and !self.first and self.input.ticks == 0,
            .dinosaur => self.stock == 0 and self.subject != null and self.subject.?.kind == .dinosaur and self.subject.?.generation != 0,
            .stock, .egg => self.subject == null and self.stock != 0,
        };
    }
};

pub const Action = union(enum) {
    take: Target,
    release,
    input: Input,
    view,
    interact,
    feed,
    drink,
    mate,
    rest,
    call,

    pub fn validate(action: Action) !void {
        switch (action) {
            .take => |t| switch (t) {
                .dinosaur => |h| if (h.kind != .dinosaur or h.generation == 0) return error.InvalidHandle,
                .stock => |n| if (n == 0) return error.InvalidStockId,
                .egg => |n| if (n == 0) return error.MissingNest,
            },
            .input => |i| if (!i.valid()) return error.InvalidOwnerMotion,
            else => {},
        }
    }
};

fn mission(s: *const Simulation) bool {
    return s.scenario.playingAnimal();
}

/// The animal the player is, from a mission or a takeover.
pub fn target(s: *const Simulation) ?Target {
    const st = &s.scenario;
    if (mission(s)) return if (st.id == .pig) .{ .stock = st.stock } else .{ .dinosaur = st.subject orelse return null };
    return s.owner.animal.target();
}
pub fn active(s: *const Simulation) bool {
    return target(s) != null;
}
pub fn input(s: *const Simulation) Input {
    return if (mission(s)) s.scenario.input else s.owner.animal.input;
}
/// The view writes the look straight into the role between commands,
/// as walking does with the owner's yaw.
pub fn inputOf(s: *Simulation) *Input {
    return if (mission(s)) &s.scenario.input else &s.owner.animal.input;
}
pub fn first(s: *const Simulation) bool {
    return if (mission(s)) s.scenario.first else s.owner.animal.first;
}
fn firstOf(s: *Simulation) *bool {
    return if (mission(s)) &s.scenario.first else &s.owner.animal.first;
}
pub fn isDinosaur(s: *const Simulation, h: Handle) bool {
    const t = target(s) orelse return false;
    return t == .dinosaur and t.dinosaur.eql(h);
}
pub fn isStock(s: *const Simulation, number: u32) bool {
    const t = target(s) orelse return false;
    return t == .stock and t.stock == number;
}

fn row(s: *const Simulation, h: Handle) ?*park.animals.Dino {
    const p = &(s.population orelse return null);
    if (!p.registry.contains(h)) return null;
    const d = p.herd.kernel.dinoRow(h.index);
    return if (d.has(sp.DEAD | sp.GONE)) null else d;
}

/// Stamina is for sprinting and flying. Rest is what sleep gives back, null
/// in a mission, which has no time for it.
pub const Vigor = struct { stamina: f64, rest: ?f64 };
pub const Body = struct {
    x: f64,
    y: f64,
    z: f64,
    px: f64,
    py: f64,
    pz: f64,
    heading: f64,
    health: f64,
    hunger: f64,
    thirst: f64,
    /// Null for eggs and a mission's flyer, which never tire.
    vigor: ?Vigor = null,
    size: f64 = 1,
    speed: f64,
};
fn rowBody(d: anytype, size: f64) Body {
    return .{ .x = d.x, .y = d.y, .z = d.z, .px = d.px, .py = d.py, .pz = d.pz, .heading = d.heading, .health = d.health, .hunger = d.hunger, .thirst = d.thirst, .speed = d.speed, .size = size };
}
pub fn body(s: *const Simulation) ?Body {
    return bodyOf(s, target(s) orelse return null);
}
pub fn bodyOf(s: *const Simulation, t: Target) ?Body {
    switch (t) {
        .stock => |n| {
            var out = rowBody(control.stockAt(s, n) orelse return null, 0.7);
            out.vigor = .{ .stamina = control.stockStamina(s, n), .rest = if (mission(s)) null else control.stockRest(s, n) };
            return out;
        },
        .egg => |n| return egg.body(s, n),
        .dinosaur => |h| {
            const d = row(s, h) orelse return null;
            const plan = &s.population.?.herd.plans[h.index];
            const g = plan.growth;
            var out = rowBody(d, g.scale * g.build * (0.4 + 0.6 * d.growth));
            if (!mission(s) or !flight.isFlyer(s, h)) {
                out.vigor = .{ .stamina = tired.stamina(plan), .rest = if (mission(s)) null else 1 - plan.fatigue };
            }
            return out;
        },
    }
}

/// The plate's title: a named animal by its name, otherwise its kind.
pub fn title(s: *const Simulation, buf: []u8) []const u8 {
    if (mission(s)) return switch (s.scenario.id) {
        .pig => "Feral pig",
        .ridge => "Quetzalcoatlus",
        else => "Tyrannosaurus",
    };
    switch (target(s) orelse return "") {
        .egg => |n| return egg.title(s, n, buf),
        .stock => |n| {
            const a = control.stockAt(s, n) orelse return "";
            const pig = a.kind == @as(f64, @floatFromInt(sp.PIG));
            return if (pig) (if (s.isReserve()) "Feral pig" else "Pig") else "Goat";
        },
        .dinosaur => |h| {
            const p = &s.population.?;
            const w = &p.herd.plans[h.index].wild;
            if (w.name_len != 0) return std.fmt.bufPrint(buf, "{s}", .{w.label()}) catch w.label();
            const data = (s.catalog orelse return "Dinosaur").data();
            return if (w.species < data.species.len) data.species[w.species].name else "Dinosaur";
        },
    }
}

/// Whether the played animal is of a kind that stalks, and on the ground.
pub fn canStalk(s: *const Simulation) bool {
    const t = target(s) orelse return false;
    if (t != .dinosaur or flying(s) or row(s, t.dinosaur) == null) return false;
    return stalking.of(s.population.?.herd.plans[t.dinosaur.index].wild.kind).posts;
}

/// Whether the player stalks with it now.
pub fn creeping(s: *const Simulation) bool {
    const t = target(s) orelse return false;
    if (t != .dinosaur) return false;
    return park.animals.creeping(row(s, t.dinosaur) orelse return false);
}

/// Movement relative to the view. The whole step is the animal's own.
pub fn steer(s: *Simulation, told: Input) !void {
    const t = target(s) orelse return error.PlayableAnimalRequired;
    var i = told;
    if (t == .dinosaur) {
        const b = &s.population.?.herd;
        // A sprint ends a stalk at once (Matt, 2026-12-22), and so does
        // taking off or swimming.
        if (flying(s) or canStalk(s) and (i.sprint or i.lift > 0 and flight.canFly(s, t.dinosaur) or
            lurker.swims(b.kernel.dinoRow(t.dinosaur.index)))) i.stance = .stand;
        b.ecology.crouched = i.stance == .crouch;
    }
    const length = @max(1, std.math.hypot(i.forward, i.side));
    const x = (@sin(i.yaw) * i.forward - @cos(i.yaw) * i.side) / length;
    const z = (@cos(i.yaw) * i.forward + @sin(i.yaw) * i.side) / length;
    switch (t) {
        // WASD rocks the egg, and breaks it open once it is due. A hatched
        // egg's input is not handed to the hatchling or an empty role.
        .egg => |n| {
            if (i.forward != 0 or i.side != 0) try egg.push(s, n);
            if (s.owner.animal.egg() == n) inputOf(s).* = i;
            return;
        },
        .stock => |n| try control.steerStock(s, n, x, z, i.running, i.sprint),
        // A flyer in the air, or taking off, steers as the helicopter
        // does on its next step (`played_flight.step`).
        .dinosaur => |h| if (!flying(s) and !(i.lift > 0 and flight.canFly(s, h))) try control.steer(s, h, x, z, i.running, i.sprint),
    }
    inputOf(s).* = i;
    if (t == .dinosaur) {
        const action = &s.population.?.herd.plans[t.dinosaur.index].wild.manual;
        if (action.action == .strike) {
            action.dx = @sin(i.yaw);
            action.dz = @cos(i.yaw);
        }
    }
}

/// Whether the played animal is in the air under the player's control.
pub fn flying(s: *const Simulation) bool {
    const t = target(s) orelse return false;
    return t == .dinosaur and flight.flying(s, t.dinosaur);
}
/// A flyer turns the view with it once a tick (`stepAnimal`, the Ridge
/// Lift mission), so a camera drawn between ticks would turn in steps.
/// The part of the last tick's turn not yet reached at `alpha`, in
/// radians, for the view to take off the look while the body eases round.
pub fn turnAhead(s: *const Simulation, alpha: f64) f64 {
    if (!flying(s)) return 0;
    const d = row(s, target(s).?.dinosaur) orelse return 0;
    const turn = park.map.wrapPi(d.heading - d.pheading);
    return turn * (1 - std.math.clamp(alpha, 0, 1));
}
/// Whether it can take off now (a grown flyer on the ground).
pub fn canFly(s: *const Simulation) bool {
    const t = target(s) orelse return false;
    return t == .dinosaur and !flight.flying(s, t.dinosaur) and flight.canFly(s, t.dinosaur);
}

/// A female the played male may mate with, by row.
pub const Partner = union(enum) { dinosaur: usize, stock: usize };

/// The nearest grown, fertile female of its kind ready to mate with the
/// played animal, if it is a grown, fertile male (Matt, 2026-12-20). The
/// rules are the breeding mechanic's own, in parks and reserves alike.
pub fn partner(s: *const Simulation) ?Partner {
    if (mission(s)) return null;
    const t = target(s) orelse return null;
    const b = &(s.population orelse return null).herd;
    const k = b.kernel;
    switch (t) {
        .egg => return null,
        .dinosaur => |h| {
            const m = h.index;
            if (!breeding.canSire(b, m)) return null;
            const d = k.dinoRow(m);
            // A plain scan of saved rows: the spatial index is rebuilt at
            // other moments after a load, and a command must not depend on it.
            var best: ?usize = null;
            var nearest: f64 = std.math.inf(f64);
            for (k.d_live, 0..) |live, i| {
                if (live == 0 or !breeding.canCourt(b, m, i)) continue;
                const o = k.dinoRow(i);
                const dist = std.math.hypot(o.x - d.x, o.z - d.z);
                if (dist < nearest) {
                    nearest = dist;
                    best = i;
                }
            }
            return .{ .dinosaur = best orelse return null };
        },
        .stock => |n| {
            const m = control.stockRow(s, n) orelse return null;
            const a = k.stockRow(m);
            var best: ?usize = null;
            var nearest: f64 = std.math.inf(f64);
            for (k.s_live, 0..) |live, i| {
                if (live == 0 or !stock_birth.canCourt(b, m, i)) continue;
                const o = k.stockRow(i);
                const dist = std.math.hypot(o.x - a.x, o.z - a.z);
                if (dist < nearest) {
                    nearest = dist;
                    best = i;
                }
            }
            return .{ .stock = best orelse return null };
        },
    }
}

/// The partner's name for the prompt: a named dinosaur's name, otherwise
/// what she is.
pub fn partnerName(s: *const Simulation, p: Partner, buf: []u8) []const u8 {
    const b = &s.population.?.herd;
    switch (p) {
        .stock => |i| {
            const pig = b.kernel.stockRow(i).kind == @as(f64, @floatFromInt(sp.PIG));
            return if (pig) "the sow" else "the nanny goat";
        },
        .dinosaur => |i| {
            const w = &b.plans[i].wild;
            if (w.name_len != 0) return std.fmt.bufPrint(buf, "{s}", .{w.label()}) catch w.label();
            return "the female";
        },
    }
}

fn mate(s: *Simulation) !void {
    const t = target(s) orelse return error.PlayableAnimalRequired;
    const p = partner(s) orelse return error.NoMate;
    const b = &s.population.?.herd;
    switch (p) {
        .dinosaur => |f| {
            if (b.plans[t.dinosaur.index].wild.manual.action == .rest) return error.AnimalBusy;
            try breeding.court(b, t.dinosaur.index, f);
        },
        .stock => |f| {
            const i = control.stockRow(s, t.stock).?;
            if (b.stock.social[i].manual.action == .rest) return error.AnimalBusy;
            try stock_birth.court(b, i, f);
        },
    }
}

pub const Act = enum { view, feed, drink, interact, mate, rest, call };
pub fn act(s: *Simulation, what: Act) !void {
    const t = target(s) orelse return error.PlayableAnimalRequired;
    // It can call in the air, at a run and with its mouth full.
    if (what == .call) return calls.start(s, t);
    // In the air its attack is a swoop, or lets go of what it carries.
    if (what == .interact and flying(s)) return swoop.attack(s, t.dinosaur);
    if (what != .view and flying(s)) return error.AnimalBusy;
    // A click rocks the egg like WASD. It neither eats nor drinks.
    if (t == .egg and what != .view) return if (what == .interact) egg.push(s, t.egg) else error.AnimalBusy;
    switch (what) {
        .view => firstOf(s).* = !firstOf(s).*,
        .feed, .drink => {
            const feed = what == .feed;
            const ok = switch (t) {
                .stock => |n| if (feed) try control.feedStock(s, n) else try control.drinkStock(s, n),
                .dinosaur => |h| if (feed) try control.feed(s, h) else try control.drink(s, h),
                .egg => unreachable,
            };
            if (!ok) return error.NoFoodOrWater;
        },
        .mate => try mate(s),
        .rest => {
            if (mission(s)) return error.MissionRestricted;
            switch (t) {
                .dinosaur => |h| try control.rest(s, h),
                .stock => |n| try control.restStock(s, n),
                .egg => return error.NotTired,
            }
        },
        .call => unreachable,
        .interact => {
            const yaw = input(s).yaw;
            const ok = switch (t) {
                .stock => |n| try control.strikeStock(s, n, @sin(yaw), @cos(yaw)),
                .dinosaur => |h| try control.strike(s, h, @sin(yaw), @cos(yaw)),
                .egg => unreachable,
            };
            if (!ok) return error.AnimalBusy;
        },
    }
}

/// Whether the played animal is lying asleep. Time then runs at 4x, as it
/// does while the owner sleeps.
pub fn resting(s: *const Simulation) bool {
    const t = target(s) orelse return false;
    if (t == .stock) return control.stockAsleep(&s.population.?.herd, control.stockRow(s, t.stock) orelse return false);
    if (t != .dinosaur or row(s, t.dinosaur) == null) return false;
    const b = &s.population.?.herd;
    return b.plans[t.dinosaur.index].wild.manual.action == .rest and b.kernel.dinoRow(t.dinosaur.index).state == park.animals.DS.DS_DOZE;
}

/// Decays a held input the way a mission does, one fixed step at a time.
pub fn hold(s: *Simulation) !void {
    if (mission(s)) if (target(s)) |t| if (t == .dinosaur) if (row(s, t.dinosaur)) |d| {
        const plan = &s.population.?.herd.plans[t.dinosaur.index];
        tired.refresh(d, plan, flight.isFlyer(s, t.dinosaur));
        // A mission lasts minutes, so its animal mends in minutes too.
        plan.wound = .{};
        // Nor has it days of fat to live off once its stomach is empty.
        plan.flesh = 1;
        if (d.hunger >= 1) d.health = @max(0, d.health - @import("../../integration/clock.zig").TICK / d.starve);
    };
    if (mission(s)) if (target(s)) |t| if (t == .stock) if (control.stockRow(s, t.stock)) |n| {
        s.population.?.herd.kernel.stock_tired.items[n] = 0;
    };
    const i = inputOf(s);
    if (i.ticks == 0) return;
    i.ticks -= 1;
    if (i.ticks == 0) try steer(s, .{ .yaw = i.yaw, .pitch = i.pitch, .stance = i.stance, .ticks = 0 });
}

/// Park and reserve takeovers. A mission's animal is its own.
pub fn apply(s: *Simulation, action: Action) !void {
    try action.validate();
    if (s.scenario.mission()) return error.MissionRestricted;
    if (s.scenario.locked()) return error.ScenarioPaused;
    const a = &s.owner.animal;
    switch (action) {
        .take => |t| {
            if (s.owner.active()) return error.LeaveWalkModeFirst;
            if (s.population == null) return error.AnimalUnavailable;
            const yaw = switch (t) {
                .dinosaur => |h| blk: {
                    if (!control.controllable(s, h)) return error.AnimalUnavailable;
                    break :blk s.population.?.herd.kernel.dinoRow(h.index).heading;
                },
                .stock => |n| blk: {
                    if (!control.stockControllable(s, n)) return error.AnimalUnavailable;
                    // Not one in a flyer's feet or falling from them.
                    const held = &s.owner.grip;
                    if (held.held == .stock and held.stock == n and held.phase != .swoop) return error.AnimalUnavailable;
                    break :blk control.stockAt(s, n).?.heading;
                },
                .egg => |n| blk: {
                    if (!egg.exists(s, n)) return error.MissingNest;
                    break :blk egg.heading(s, n);
                },
            };
            if (a.target()) |old| release(s, old);
            a.* = switch (t) {
                .dinosaur => |h| .{ .kind = .dinosaur, .subject = h },
                .stock => |n| .{ .kind = .stock, .stock = n },
                .egg => |n| .{ .kind = .egg, .stock = n },
            };
            errdefer a.* = .{};
            // An egg starts looking down at its nest from above.
            try steer(s, .{ .ticks = 0, .yaw = yaw, .pitch = if (t == .egg) -0.75 else 0 });
        },
        .release => {
            const t = a.target() orelse return error.PlayableAnimalRequired;
            release(s, t);
        },
        .input => |i| try steer(s, i),
        .view => try act(s, .view),
        .interact => try act(s, .interact),
        .feed => try act(s, .feed),
        .drink => try act(s, .drink),
        .mate => try act(s, .mate),
        .rest => try act(s, .rest),
        .call => try act(s, .call),
    }
}

fn release(s: *Simulation, t: Target) void {
    switch (t) {
        .dinosaur => |h| {
            // What it carries falls as it would if it let go.
            swoop.letGo(s) catch {};
            flight.release(s, h);
            control.releaseControl(s, h);
        },
        .stock => |n| control.releaseStock(s, n),
        .egg => {},
    }
    s.owner.animal = .{};
}

fn lost(s: *const Simulation, t: Target) bool {
    return switch (t) {
        .dinosaur => |h| !control.controllable(s, h),
        .stock => |n| !control.stockControllable(s, n),
        .egg => |n| !egg.exists(s, n),
    };
}

/// Each fixed step of a takeover, then of what a played flyer carries or
/// dropped (which falls on after the player leaves the animal).
pub fn step(s: *Simulation) !void {
    try stepAnimal(s);
    try swoop.advance(s);
}

/// An animal that died, was put to sleep, sold or carried off hands the
/// player back to the park view.
fn stepAnimal(s: *Simulation) !void {
    if (mission(s)) return;
    const a = &s.owner.animal;
    const t = a.target() orelse return;
    if (lost(s, t)) {
        release(s, t);
        s.events.emit(.{ .tick = s.time.tick, .kind = .owner, .detail = if (t == .egg) "egg_lost" else "animal_lost" });
        return;
    }
    try hold(s);
    // The view turns with the flyer, as it does with the helicopter.
    if (t == .dinosaur) a.input.yaw = @mod(a.input.yaw + try flight.step(s, t.dinosaur, a.input), 2 * std.math.pi);
}

/// A restored takeover must name an animal under control. One sold,
/// removed or put to sleep while the game was paused is handed back.
pub fn validate(s: *Simulation) !void {
    try swoop.validate(s);
    const a = &s.owner.animal;
    if (!a.valid()) return error.InvalidOwner;
    const t = a.target() orelse return;
    if (s.scenario.mission() or s.owner.active()) return error.InvalidOwner;
    if (lost(s, t)) return release(s, t);
    switch (t) {
        .dinosaur => |h| {
            const d = row(s, h) orelse return error.InvalidOwner;
            if (@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED == 0) return error.InvalidOwner;
        },
        .stock => |n| {
            const r = control.stockAt(s, n) orelse return error.InvalidOwner;
            if (!r.has(park.animals.SF.SF_CONTROLLED)) return error.InvalidOwner;
        },
        .egg => {},
    }
}

test {
    _ = @import("played_animal_test.zig");
    _ = @import("played_flight.zig");
    _ = @import("played_egg.zig");
    _ = swoop;
    _ = calls;
}
