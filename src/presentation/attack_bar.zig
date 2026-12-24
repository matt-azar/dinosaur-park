//! The health of an animal a carnivore is attacking, at the top of the
//! screen and centered like Moby's bar in The Chase (Matt, 2026-12-20).
//! Presentation only: it compares the rows' health from frame to frame
//! and keeps nothing in the simulation or the save. A hunter that is still
//! stalking or rushing shows nothing until its prey's health drops. Only a
//! hunt (or a fight or defense between dinosaurs) pairs two animals, and
//! only a drop faster than hunger, thirst and illness can cause is a hit.
const std = @import("std");
const park = @import("park");
const hud = @import("../ui/hud/hud.zig");
const story = @import("story.zig");
const Canvas = hud.Canvas;
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Orbit = @import("rendering/camera.zig").Orbit;
const played = @import("../game/player/played_animal.zig");
const control = @import("../game/dinosaurs/animal_control.zig");
const strike = @import("../game/dinosaurs/strike.zig");
const contagion = @import("../game/wildlife/contagion.zig");
const Event = @import("../game/simulation/events.zig").Event;
const an = park.animals;
const sp = park.spatial;
const Text = []const u8;

/// UI time the bar stays after the last drop in health.
pub const hold_ns: u64 = 3 * std.time.ns_per_s;
const lit_ns: u64 = 400 * std.time.ns_per_ms;
/// An animal no carnivore has touched for this long is forgotten.
const forget_ns: u64 = std.time.ns_per_s;
/// A hunter this close to its prey is in contact, meters.
const contact: f64 = 14;

pub const Victim = struct {
    stock: bool,
    row: u32,
    number: f64,

    fn eql(a: Victim, b: Victim) bool {
        return a.stock == b.stock and a.row == b.row and a.number == b.number;
    }
};

const Entry = struct {
    victim: Victim,
    health: f64,
    dead: bool = false,
    // The dinosaur row last in contact, and its species.
    attacker: u32 = 0,
    species: u8 = 0,
    contact_ns: u64 = 0,
    hit_ns: ?u64 = null,
    // The simulation tick `health` was read at.
    tick: u64 = 0,
    touched: bool = false,
    /// The owner's shot, thrown spear or blow hit it (`event`).
    owner: bool = false,
    x: f64 = 0,
    z: f64 = 0,

    fn recent(e: *const Entry, now: u64) bool {
        const hit = e.hit_ns orelse return false;
        return now -| hit < hold_ns;
    }
};

pub const State = struct {
    entries: [32]Entry = undefined,
    len: usize = 0,
    shown: ?Victim = null,
    /// The bar was drawn this frame: notices move below it.
    showing: bool = false,
};

const Reading = struct { health: f64, dead: bool, number: f64, x: f64, z: f64, needs: f64 };

/// Health a game second the animal can lose to hunger, thirst and illness
/// as `Animals` and `AnimalControl.needs` take it, at most.
fn needsRate(k: *an.Animals, stock: bool, row: usize) f64 {
    if (stock) {
        const a = k.stockRow(row);
        const t = &k.tune;
        var days: f64 = if (k.env.reserve) 1.0 / @as(f64, contagion.course) else 0;
        if (a.thirst >= 1) days += 1 / t.Stock_PARCH_DAYS;
        if (a.hunger >= 1) days += @max(1, k.stock_fit.items[row].drain) / t.Stock_STARVE_DAYS;
        return days / t.Game_DAY_LENGTH;
    }
    const d = k.dinoRow(row);
    var rate: f64 = 0;
    if (d.hunger >= 1) rate += 1 / @max(1, @min(90, d.starve));
    if (d.thirst >= 1) rate += 1.0 / 90.0;
    if (@as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0) rate += if (k.env.reserve) 1 / (contagion.course * k.tune.Game_DAY_LENGTH) else 1.0 / 420.0;
    return rate;
}

fn read(k: *an.Animals, stock: bool, row: usize) ?Reading {
    if (stock) {
        if (row >= k.s_live.len or k.s_live[row] == 0) return null;
        const a = k.stockRow(row);
        if (a.has(an.SF.SF_GONE)) return null;
        const dead = a.has(an.SF.SF_DEAD);
        return .{ .health = if (dead) 0 else @max(0, a.health), .dead = dead, .number = a.number, .x = a.x, .z = a.z, .needs = needsRate(k, true, row) };
    }
    if (row >= k.d_live.len or k.d_live[row] == 0) return null;
    const d = k.dinoRow(row);
    if (d.has(sp.GONE)) return null;
    const dead = d.has(sp.DEAD);
    return .{ .health = if (dead) 0 else @max(0, d.health), .dead = dead, .number = d.number, .x = d.x, .z = d.z, .needs = needsRate(k, false, row) };
}

fn find(st: *State, v: Victim) ?*Entry {
    for (st.entries[0..st.len]) |*e| if (e.victim.eql(v)) return e;
    return null;
}

fn remove(st: *State, i: usize) void {
    st.len -= 1;
    st.entries[i] = st.entries[st.len];
}

/// The entry of the animal at `row`, made if it has none unless `existing`.
fn entryOf(st: *State, stock: bool, row: usize, r: Reading, now: u64, tick: u64, existing: bool) ?*Entry {
    const v: Victim = .{ .stock = stock, .row = @intCast(row), .number = r.number };
    if (find(st, v)) |e| return e;
    if (existing) return null;
    if (st.len == st.entries.len) {
        // Make room by forgetting the longest untouched animal.
        var oldest: usize = 0;
        for (st.entries, 0..) |old, i| if (old.contact_ns < st.entries[oldest].contact_ns) {
            oldest = i;
        };
        if (st.entries[oldest].recent(now)) return null;
        remove(st, oldest);
    }
    st.entries[st.len] = .{ .victim = v, .health = r.health, .dead = r.dead, .tick = tick };
    st.len += 1;
    return &st.entries[st.len - 1];
}

/// The owner's rifle, thrown spear, jab or axe hit a dinosaur
/// (`wild_target.apply` names it in the event): its bar shows at once,
/// for the same hold as a bite (Matt, 2026-12-21: "Dinosaur health bars
/// should be shown when you shoot a dinosaur in a mission / survival mode").
pub fn event(st: *State, s: *const Sim, ev: Event, now: u64) void {
    if (ev.kind != .survival_action) return;
    const d = ev.detail;
    if (!(std.mem.eql(u8, d, "game_hit") or std.mem.eql(u8, d, "game_down") or std.mem.eql(u8, d, "game_head"))) return;
    const h = ev.subject orelse return;
    const p = &(s.population orelse return);
    if (h.kind != .dinosaur or !p.registry.contains(h)) return;
    const r = read(p.herd.kernel, false, h.index) orelse return;
    const e = entryOf(st, false, h.index, r, now, s.time.tick, false) orelse return;
    e.owner = true;
    e.contact_ns = now;
    e.hit_ns = now;
    e.health = r.health;
    e.dead = r.dead;
    e.tick = s.time.tick;
    e.x = r.x;
    e.z = r.z;
}

/// A carnivore at `attacker` is after the animal at `row`.
fn pair(st: *State, b: anytype, attacker: usize, stock: bool, row: usize, now: u64, tick: u64) void {
    const k = b.kernel;
    const d = k.dinoRow(attacker);
    const r = read(k, stock, row) orelse return;
    if (std.math.hypot(r.x - d.x, r.z - d.z) > contact) return;
    // A carcass being eaten is no attack.
    const e = entryOf(st, stock, row, r, now, tick, r.dead) orelse return;
    e.touched = true;
    e.contact_ns = now;
    e.attacker = @intCast(attacker);
    e.species = b.plans[attacker].wild.species;
}

/// Follow every carnivore in contact with its prey, and the health of
/// those it has hurt. Called once a drawn frame.
pub fn observe(st: *State, s: *const Sim, now: u64) void {
    const p = &(s.population orelse {
        st.len = 0;
        return;
    });
    var striker: ?usize = null;
    if (played.target(s)) |t| if (t == .dinosaur and p.registry.contains(t.dinosaur)) {
        striker = t.dinosaur.index;
    };
    observeHerd(st, &p.herd, striker, now, s.time.tick);
}

/// `striker`: the played dinosaur's row. `tick`: the simulation's tick.
pub fn observeHerd(st: *State, b: anytype, striker: ?usize, now: u64, tick: u64) void {
    for (st.entries[0..st.len]) |*e| e.touched = false;
    const k = b.kernel;
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (!d.has(sp.CARNIVORE) or d.has(sp.DEAD | sp.GONE | sp.CARRIED)) continue;
        // Stock uses target and a dinosaur uses skip (hunting.zig `choose`).
        // Only a hunt names its prey there: `skip` is also a playmate, a
        // mother or a rival, and `target` a young one's play quarry. A
        // fight or a defense names the dinosaur it strikes.
        const mode = d.state;
        const hunt = mode == an.DS.DS_HUNT or mode == an.DS.DS_AMBUSH;
        if (hunt and d.has(sp.AFTER_STOCK)) {
            if (d.target >= 0) pair(st, b, i, true, @intFromFloat(d.target), now, tick);
        } else if (hunt or mode == an.DS.DS_FIGHT or mode == an.DS.DS_DEFEND) {
            if (d.skip >= 0 and @as(usize, @intFromFloat(d.skip)) != i) pair(st, b, i, false, @intFromFloat(d.skip), now, tick);
        }
    }
    // The played animal's strike names no target: the one its blow is
    // aimed at (`strike.aimed`, what the blow lands on), not every animal
    // nearby. A herbivore's kick, gore or tail counts as much as a bite.
    if (striker) |i| {
        const d = k.dinoRow(i);
        const manual = b.plans[i].wild.manual;
        if (!d.has(sp.DEAD | sp.GONE | sp.CARRIED) and manual.action == .strike) {
            if (strike.marked(b, i, false, manual, d.heading)) |entry| {
                const stock = entry.kind() != sp.DINO;
                if (stock or entry.row() != i) pair(st, b, i, stock, entry.row(), now, tick);
            }
        }
    }
    var i: usize = 0;
    while (i < st.len) {
        const e = &st.entries[i];
        const recent = e.recent(now);
        if (read(k, e.victim.stock, e.victim.row)) |r| {
            if (r.number != e.victim.number) {
                remove(st, i);
                continue;
            }
            // Hunger, thirst and illness wear health down too: a hit is a
            // drop faster than they can make it since the last reading.
            const seconds = @as(f64, @floatFromInt(tick -| e.tick)) * @import("../integration/clock.zig").TICK;
            const worn = r.needs * seconds * 1.25 + 1e-9;
            if (!e.dead and e.health - r.health > worn and (e.touched or recent)) e.hit_ns = now;
            e.health = r.health;
            e.tick = tick;
            e.dead = r.dead;
            e.x = r.x;
            e.z = r.z;
        } else if (recent and !e.dead) {
            // Gone from its row in the middle of the attack.
            e.health = 0;
            e.dead = true;
            e.hit_ns = now;
        } else if (!recent) {
            remove(st, i);
            continue;
        }
        if (!e.recent(now) and (e.dead or (!e.touched and now -| e.contact_ns > forget_ns))) {
            remove(st, i);
            continue;
        }
        i += 1;
    }
}

/// Which attacks show: the played animal's own fights (it is hurt, or it
/// struck), else the selected animal's. Never one only because it is near
/// (Matt, 2026-12-20, twice: bars popped up for attacks nearby that his
/// animal was not in). While an animal is played only its own fights show.
pub const Focus = struct {
    played_dino: ?usize = null,
    played_stock: ?usize = null,
    selected_dino: ?usize = null,
    selected_stock: ?usize = null,
    x: f64 = 0,
    z: f64 = 0,

    fn is(row: ?usize, stock: bool, v: Victim, want_stock: bool) bool {
        return row != null and stock == want_stock and v.row == row.?;
    }
    fn rank(self: Focus, e: *const Entry) ?u8 {
        const v = e.victim;
        if (e.owner or is(self.played_dino, v.stock, v, false) or is(self.played_stock, v.stock, v, true) or
            (self.played_dino != null and self.played_dino.? == e.attacker)) return 0;
        if (self.played_dino != null or self.played_stock != null) return null;
        if (is(self.selected_dino, v.stock, v, false) or is(self.selected_stock, v.stock, v, true)) return 1;
        return null;
    }
};

pub fn choose(st: *State, focus: Focus, now: u64) ?*Entry {
    var best: ?*Entry = null;
    var best_rank: u8 = 3;
    var best_dist: f64 = 0;
    var best_shown = false;
    for (st.entries[0..st.len]) |*e| {
        if (!e.recent(now)) continue;
        const r = focus.rank(e) orelse continue;
        const dist = std.math.hypot(e.x - focus.x, e.z - focus.z);
        const shown = st.shown != null and st.shown.?.eql(e.victim);
        if (best != null) {
            if (r > best_rank) continue;
            if (r == best_rank) {
                if (best_shown and !shown) continue;
                if (best_shown == shown and dist >= best_dist) continue;
            }
        }
        best = e;
        best_rank = r;
        best_dist = dist;
        best_shown = shown;
    }
    return best;
}

fn focusOf(c: Canvas, s: *const Sim, orbit: Orbit) Focus {
    var f: Focus = .{ .x = orbit.target[0], .z = orbit.target[2] };
    if (s.owner.active()) {
        f.x = s.owner.x;
        f.z = s.owner.z;
    }
    if (played.target(s)) |t| switch (t) {
        .dinosaur => |h| f.played_dino = h.index,
        .stock => |n| f.played_stock = control.stockRow(s, n),
        .egg => {},
    };
    if (played.body(s)) |b| {
        f.x = b.x;
        f.z = b.z;
    }
    if (orbit.follow) |i| if (s.population) |*p| if (p.registry.handle(.dinosaur, i)) |h| {
        if (h.generation == orbit.generation) f.selected_dino = i;
    };
    if (c.ui.range.tracking) |n| f.selected_stock = control.stockRow(s, n);
    return f;
}

fn victimName(s: *const Sim, v: Victim) Text {
    if (v.stock) {
        const a = s.population.?.herd.kernel.stockRow(v.row);
        if (a.kind != @as(f64, @floatFromInt(sp.PIG))) return "Goat";
        return if (s.isReserve()) "Feral pig" else "Pig";
    }
    const w = &s.population.?.herd.plans[v.row].wild;
    if (w.name_len != 0) return w.label();
    return speciesName(s, w.species);
}

fn speciesName(s: *const Sim, species: u8) Text {
    const data = (s.catalog orelse return "Dinosaur").data();
    return if (species < data.species.len) data.species[species].name else "Dinosaur";
}

pub fn draw(c: Canvas, s: *const Sim, orbit: Orbit) !void {
    const st = &c.ui.attack;
    st.showing = false;
    const now = c.ui.story_ui.now_ns;
    observe(st, s, now);
    const ui = c.ui;
    if (ui.at_title or ui.welcome or ui.panel != .none or s.story.talk != null or s.story.moby.active()) {
        st.shown = null;
        return;
    }
    const e = choose(st, focusOf(c, s, orbit), now) orelse {
        st.shown = null;
        return;
    };
    st.shown = e.victim;
    st.showing = true;
    var buf: [96]u8 = undefined;
    const by = speciesName(s, e.species);
    const detail = if (e.owner) (if (e.dead) "Killed" else "Wounded") else std.fmt.bufPrint(&buf, "{s} by {s}", .{ if (e.dead) "Killed" else "Attacked", by }) catch by;
    try story.healthBar(c, .{
        .title = victimName(s, e.victim),
        .fraction = @floatCast(e.health),
        .lit = !e.dead and now -| e.hit_ns.? < lit_ns,
        .detail = detail,
    });
}

fn ticks(ns: u64) u64 {
    return ns * @import("../integration/clock.zig").HZ / std.time.ns_per_s;
}

test "attack bar waits for contact and a drop in health, prefers the selected victim, shows only a played animal's own fight and holds three seconds" {
    const t = std.testing;
    const fixture = @import("../game/dinosaurs/behavior_test.zig");
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var b = try @import("../game/dinosaurs/dinos.zig").DinoBatch.empty(&.{});
    defer b.deinit();
    const k = b.kernel;
    var hunter = fixture.at(4, 4);
    hunter.number = 1;
    // Hunting livestock (hunting.zig `choose`).
    hunter.flags = @floatFromInt(sp.CARNIVORE | sp.AFTER_STOCK);
    hunter.state = an.DS.DS_HUNT;
    const near = try b.add(hunter, .{});
    hunter.number = 2;
    const far_hunter = fixture.at(20, 4);
    hunter.x = far_hunter.x;
    hunter.z = far_hunter.z;
    const far = try b.add(hunter, .{});
    var goat = an.defaultStock();
    goat.life = 30;
    goat.number = 7;
    goat.x = k.dinoRow(near).x + 3;
    goat.z = k.dinoRow(near).z;
    const first = try b.stock.add(goat, .{});
    goat.number = 8;
    goat.x = k.dinoRow(far).x + 3;
    goat.z = k.dinoRow(far).z;
    const second = try b.stock.add(goat, .{});
    k.dinoRow(near).target = @floatFromInt(first);
    k.dinoRow(far).target = @floatFromInt(second);
    var st: State = .{};
    const s = std.time.ns_per_s;
    const nearby: Focus = .{ .x = k.dinoRow(near).x, .z = k.dinoRow(near).z };
    var focus = nearby;
    focus.selected_stock = first;
    // Stalking in contact without harm shows nothing.
    observeHerd(&st, &b, null, s, ticks(s));
    observeHerd(&st, &b, null, 2 * s, ticks(2 * s));
    try t.expect(choose(&st, focus, 2 * s) == null);
    // Both bitten: an attack only nearby shows nothing, a selected one does.
    k.stockRow(first).health -= 0.1;
    k.stockRow(second).health -= 0.1;
    observeHerd(&st, &b, null, 3 * s, ticks(3 * s));
    try t.expect(choose(&st, nearby, 3 * s) == null);
    try t.expectEqual(@as(u32, @intCast(first)), choose(&st, focus, 3 * s).?.victim.row);
    var selected = nearby;
    selected.selected_stock = second;
    try t.expectEqual(@as(u32, @intCast(second)), choose(&st, selected, 3 * s).?.victim.row);
    // Playing an animal, only its own fight shows: not a selected or a
    // nearby one it is not in.
    var playing = selected;
    playing.played_dino = 99;
    try t.expect(choose(&st, playing, 3 * s) == null);
    playing.played_dino = near;
    try t.expectEqual(@as(u32, @intCast(first)), choose(&st, playing, 3 * s).?.victim.row);
    // The bar holds three seconds after the last bite, then the kill.
    try t.expect(choose(&st, focus, 5 * s) != null);
    try t.expect(choose(&st, focus, 6 * s + 1) == null);
    @import("../game/dinosaurs/hunting.zig").perish(&b, first, k.stockRow(first), false);
    observeHerd(&st, &b, null, 7 * s, ticks(7 * s));
    const kill = choose(&st, focus, 7 * s).?;
    try t.expect(kill.dead and kill.health == 0);
    observeHerd(&st, &b, null, 9 * s, ticks(9 * s));
    try t.expect(choose(&st, focus, 9 * s) != null);
    observeHerd(&st, &b, null, 10 * s + 1, ticks(10 * s + 1));
    try t.expect(choose(&st, focus, 10 * s + 1) == null);
    // Out of contact, a later loss of health is no attack.
    k.dinoRow(far).x += 40;
    observeHerd(&st, &b, null, 11 * s, ticks(11 * s));
    k.stockRow(second).health -= 0.1;
    observeHerd(&st, &b, null, 12 * s, ticks(12 * s));
    try t.expect(choose(&st, selected, 12 * s) == null);
}

test "attack bar: a playing young raptor beside a starving goat shows nothing, a hunter's bite does" {
    const t = std.testing;
    const fixture = @import("../game/dinosaurs/behavior_test.zig");
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var b = try @import("../game/dinosaurs/dinos.zig").DinoBatch.empty(&.{});
    defer b.deinit();
    const k = b.kernel;
    var young = fixture.at(4, 4);
    young.number = 1;
    young.growth = 0.3;
    young.flags = @floatFromInt(sp.CARNIVORE);
    young.state = an.DS.DS_PLAY;
    const raptor = try b.add(young, .{});
    var goat = an.defaultStock();
    goat.life = 30;
    goat.number = 7;
    goat.hunger = 1;
    goat.x = k.dinoRow(raptor).x + 2;
    goat.z = k.dinoRow(raptor).z;
    const row = try b.stock.add(goat, .{});
    // Play names its quarry in `target` and its playmate in `skip`.
    k.dinoRow(raptor).target = @floatFromInt(row);
    const s = std.time.ns_per_s;
    const focus: Focus = .{ .x = k.dinoRow(raptor).x, .z = k.dinoRow(raptor).z, .selected_stock = row };
    const starving = 1 / (k.tune.Stock_STARVE_DAYS * k.tune.Game_DAY_LENGTH);
    var st: State = .{};
    observeHerd(&st, &b, null, s, ticks(s));
    k.stockRow(row).health -= starving;
    observeHerd(&st, &b, null, 2 * s, ticks(2 * s));
    try t.expect(choose(&st, focus, 2 * s) == null);
    // Hunting it, starvation alone is still no attack. A bite is.
    k.dinoRow(raptor).state = an.DS.DS_HUNT;
    k.dinoRow(raptor).flags = @floatFromInt(sp.CARNIVORE | sp.AFTER_STOCK);
    observeHerd(&st, &b, null, 3 * s, ticks(3 * s));
    k.stockRow(row).health -= starving;
    observeHerd(&st, &b, null, 4 * s, ticks(4 * s));
    try t.expect(choose(&st, focus, 4 * s) == null);
    k.stockRow(row).health -= starving + 0.05;
    observeHerd(&st, &b, null, 5 * s, ticks(5 * s));
    try t.expect(choose(&st, focus, 5 * s) != null);
}

test "attack bar: a played animal's strike pairs only the animal it is aimed at, not one hurt beside it" {
    const t = std.testing;
    const life = @import("../game/dinosaurs/life_test.zig");
    const stock = @import("../game/wildlife/stock_birth.zig");
    var p = try life.Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    _ = try stock.grown(b, sp.GOAT, 30, 40);
    const h = try p.founder("triceratops", 40, 40, false);
    const r = try p.founder("deinonychus", 50, 40, false);
    try p.census();
    const k = b.kernel;
    const d = k.dinoRow(h.index);
    const raptor = k.dinoRow(r.index);
    const goat = k.stockRow(0);
    d.heading = std.math.pi / 2.0;
    raptor.x = d.x + 3;
    raptor.z = d.z;
    // Behind the played animal, inside the old 10 m search.
    goat.x = d.x - 5;
    goat.z = d.z;
    k.buildIndex();
    try t.expect(try control.strike(s, h, 1, 0));
    const sec = std.time.ns_per_s;
    var st: State = .{};
    observeHerd(&st, b, h.index, sec, ticks(sec));
    goat.health -= 0.2;
    raptor.health -= 0.2;
    observeHerd(&st, b, h.index, 2 * sec, ticks(2 * sec));
    const focus: Focus = .{ .x = d.x, .z = d.z, .played_dino = h.index };
    const e = choose(&st, focus, 2 * sec).?;
    try t.expect(!e.victim.stock and e.victim.row == r.index);
    for (st.entries[0..st.len]) |entry| try t.expect(!entry.victim.stock);
}

test "attack bar: the owner's hit on a dinosaur shows its bar at once and holds three seconds" {
    const t = std.testing;
    const life = @import("../game/dinosaurs/life_test.zig");
    const wild = @import("../game/wildlife/wild_target.zig");
    var p = try life.Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const h = try p.founder("triceratops", 40, 40, false);
    try p.census();
    const b = &s.population.?.herd;
    var ev = Event{ .kind = .survival_action, .tick = s.time.tick };
    wild.apply(s, .{ .zone = .chest, .row = h.index, .distance = 2 }, .axe, .{ s.owner.x, s.owner.y, s.owner.z }, &ev);
    try t.expectEqualStrings("game_hit", ev.detail);
    try t.expect(b.kernel.dinoRow(h.index).health < 1);
    const sec = std.time.ns_per_s;
    var st: State = .{};
    event(&st, s, ev, sec);
    // Nothing selected, nothing played: the owner's own hit shows.
    const focus: Focus = .{};
    const e = choose(&st, focus, sec).?;
    try t.expect(e.owner and !e.victim.stock and e.victim.row == h.index);
    observeHerd(&st, b, null, 2 * sec, ticks(2 * sec));
    try t.expect(choose(&st, focus, 2 * sec) != null);
    observeHerd(&st, b, null, 4 * sec + 1, ticks(4 * sec + 1));
    try t.expect(choose(&st, focus, 4 * sec + 1) == null);
}
