//! The player lives in the same fixed-step world as wildlife. The pack,
//! camp and life records survive a change of camera and a save at any tick.
const std = @import("std");
const park = @import("park");
const alloc = park.storage.host.allocator;
const codec = @import("../visitors/visitor_codec.zig");
const events = @import("../simulation/events.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const stock = @import("camp_supplies.zig");
const clock = @import("../../integration/clock.zig");
const camp = @import("camp.zig");
const outpost = @import("survival_outpost.zig");
const health = @import("survival_health.zig");
const forage = @import("../wildlife/forage.zig");
const hunting = @import("../dinosaurs/hunting_owner.zig");
pub const gear = @import("survival_gear.zig");
const timing = @import("control_time.zig");
pub const Pack = stock.Pack;
pub const Item = stock.Item;
pub const Transfer = stock.Transfer;
pub const Build = stock.Build;
pub const Cause = enum { none, thirst, hunger, sickness, blood_loss, cold, wildlife };
pub const Action = union(enum) {
    use,
    sip,
    eat,
    eat_raw,
    bandage,
    make_bandage,
    rest,
    wake,
    harvest,
    stow_axe,
    build: Build,
    stash: Transfer,
    take: Transfer,
    light,
    respawn,
    notes,
    make_spear,
    thrust,
    throw_spear,
    fire: gear.Aim,
    dart: gear.Aim,
    chamber: bool,
    steady: bool,
    reload,

    pub fn validate(action: Action) !void {
        switch (action) {
            .fire, .dart => |aim| if (aim != .sights and aim != .chase and @backingInt(aim) > 8500) return error.InvalidAim,
            .stash, .take => |x| if (x.count == 0) return error.NoTransfer,
            else => {},
        }
    }
};

pub const Life = struct {
    pack: Pack = Pack.carried(),
    water: u8 = stock.water_max,
    torch: bool = false,
    asleep: bool = false,
    wet: f64 = 0,
    cold: f64 = 0,
    bleed: f64 = 0,
    sprain: f64 = 0,
    sick: f64 = 0,
    bound: bool = false,
    last_bite: u64 = 0,
    bite_sum: f64 = 0,
    rolled: bool = false,
    elapsed: u64 = 0,
    hunter: u32 = 0,
    hunted: u64 = 0,
    home: u32 = 0,
    // A live command can collect more than one item between ticks.
    // These counters keep the next outcome reproducible across reloads.
    rolls: u32 = 0,
    fn validate(p: *const Life) !void {
        try p.pack.validate(true);
        if (p.water > stock.water_max or p.wet < 0 or p.wet > 1 or p.cold < 0 or p.cold > 1 or p.bleed < 0 or p.bleed > 0.6 or
            p.sprain < 0 or p.sprain > 360 or (p.bound and p.sprain == 0) or p.sick < 0 or p.sick > 240 or
            p.bite_sum < 0 or p.bite_sum > 1) return error.InvalidAilment;
    }
    pub fn random(p: *Life, tick: u64) f64 {
        p.rolls +%= 1;
        var rng = park.world.get().random(tick, @as(u64, p.rolls) ^ 0x73757276697665);
        return rng.float();
    }
};

pub const Records = struct {
    deaths: u32 = 0,
    longest: u64 = 0,
    last_life: u64 = 0,
    last_cause: Cause = .none,
    died: u64 = 0,
    foraged: u32 = 0,
    cooked: u32 = 0,
    spoiled: u32 = 0,
    fires: u32 = 0,
    builds: u32 = 0,
    timber: u32 = 0,
    rescued_packs: u32 = 0,
};

pub const State = struct {
    life: Life = .{},
    controls: timing.State = .{},
    // Scripted reserves use the simulation tick until a live player takes
    // control. Keep subsequent sight drift in real time through saves.
    sight_phase: ?u64 = null,
    // True only while the host drives controls from real elapsed time.
    live_controls: bool = false,
    gear: @import("survival_gear.zig").State = .{},
    poses: @import("../../presentation/wild_pose.zig").Cache = .{},
    records: Records = .{},
    // Across lives. Omit the optional record until the first successful hunt.
    longest_shot: f64 = 0,
    trophies: gear.Trophies = .{},
    volleys: @import("../wildlife/wild_shot.zig").Overflow = .{},
    outpost: outpost.State = .{},
    drop: ?stock.Drop = null,
    sites: std.ArrayList(stock.Site) = .empty,
    // Scratch rebuilt from occupied campsites, never serialized.
    lit_cells: std.bit_set.Dynamic = .{},
    lockers: std.ArrayList(stock.Locker) = .empty,
    work: std.ArrayList(stock.Work) = .empty,
    // Host observation of the last successful blow. A finished target
    // has already left the map before the host drains its event.
    impact: ?stock.Work = null,

    pub fn deinit(st: *State) void {
        st.poses.deinit();
        st.volleys.deinit();
        st.sites.deinit(alloc);
        st.lit_cells.deinit(alloc);
        st.lockers.deinit(alloc);
        st.work.deinit(alloc);
        st.* = .{};
    }
    pub fn empty(st: *const State) bool {
        return st.sight_phase == null and st.longest_shot == 0 and st.trophies.len == 0 and st.volleys.flights.items.len == 0 and std.meta.eql(st.controls, timing.State{}) and st.poses.active.items.len == 0 and std.meta.eql(st.gear, gear.State{}) and st.outpost.count == 0 and st.sites.items.len == 0 and st.lockers.items.len == 0 and st.work.items.len == 0 and st.drop == null and
            std.meta.eql(st.life, Life{}) and std.meta.eql(st.records, Records{});
    }
    pub fn write(st: *const State, out: *std.Io.Writer) !void {
        if (st.empty()) return;
        try out.writeAll("CMP1");
        try codec.put(out, st.life);
        try codec.put(out, st.records);
        try codec.put(out, st.drop);
        inline for (.{ st.sites, st.lockers, st.work }) |list| {
            try out.writeInt(u32, @intCast(list.items.len), .little);
            for (list.items) |value| try codec.put(out, value);
        }
        if (st.outpost.count != 0) {
            try out.writeAll("POST");
            try codec.put(out, st.outpost);
        }
        if (!std.meta.eql(st.gear, gear.State{})) {
            try out.writeAll("GEAR");
            try codec.put(out, st.gear);
        }
        if (st.longest_shot != 0) {
            try out.writeAll("SHOT");
            try codec.put(out, st.longest_shot);
        }
        if (!std.meta.eql(st.controls, timing.State{})) {
            try out.writeAll("TIME");
            try codec.put(out, st.controls);
        }
        if (st.sight_phase) |phase| {
            try out.writeAll("SWAY");
            try codec.put(out, phase);
        }
        try st.trophies.write(out);
        try st.volleys.write(out);
        try st.poses.write(out);
    }
    pub fn restore(bytes: []const u8) !State {
        if (bytes.len == 0) return .{};
        var st: State = .{};
        errdefer st.deinit();
        var in = std.Io.Reader.fixed(bytes);
        if (!std.mem.eql(u8, try in.take(4), "CMP1")) return error.InvalidSurvivalVersion;
        st.life = try codec.take(Life, &in);
        try st.life.validate();
        st.records = try codec.take(Records, &in);
        st.drop = try codec.take(?stock.Drop, &in);
        if (st.drop) |d| {
            try d.bag.validate(true);
            if (d.bag.fiber != 0 or d.bag.bandage != 0 or d.bag.empty()) return error.InvalidDroppedPack;
        }
        inline for (.{ &st.sites, &st.lockers, &st.work }, .{ stock.Site, stock.Locker, stock.Work }) |list, T| {
            const len = try in.takeInt(u32, .little);
            if (len > in.bufferedLen() / 8) return error.InvalidCampCount;
            try list.ensureTotalCapacityPrecise(alloc, len);
            for (0..len) |_| list.appendAssumeCapacity(try codec.take(T, &in));
        }
        if (in.bufferedLen() >= 4 and std.mem.eql(u8, try in.peek(4), "POST")) {
            in.toss(4);
            st.outpost = try codec.take(outpost.State, &in);
            if (st.outpost.count == 0) return error.InvalidOutpost;
        }
        if (in.bufferedLen() >= 4 and std.mem.eql(u8, try in.peek(4), "GEAR")) {
            in.toss(4);
            st.gear = try codec.take(gear.State, &in);
        }
        if (in.bufferedLen() >= 4 and std.mem.eql(u8, try in.peek(4), "SHOT")) {
            in.toss(4);
            st.longest_shot = try codec.take(f64, &in);
            if (!(st.longest_shot > 0 and st.longest_shot <= 16384)) return error.InvalidShotRecord;
        }
        if (in.bufferedLen() >= 4 and std.mem.eql(u8, try in.peek(4), "TIME")) {
            in.toss(4);
            st.controls = try codec.take(timing.State, &in);
        }
        if (in.bufferedLen() >= 4 and std.mem.eql(u8, try in.peek(4), "SWAY")) {
            in.toss(4);
            const phase = try codec.take(u64, &in);
            if (phase >= timing.sight_period) return error.InvalidControlClock;
            st.sight_phase = phase;
        }
        try st.trophies.restore(&in);
        try st.volleys.restore(&in);
        if (in.bufferedLen() >= 4) try st.poses.restore(&in);
        if (in.bufferedLen() != 0) return error.InvalidCampLength;
        return st;
    }
};

pub fn validate(s: *const Sim) !void {
    const st = &s.survival;
    try outpost.validate(s);
    if (st.empty()) return;
    if (s.catalog == null or s.population == null or !s.isReserve()) return error.InvalidSurvivalMode;
    const l = &st.life;
    const r = &st.records;
    if (l.elapsed > s.time.tick or l.last_bite > s.time.tick or l.hunted > s.time.tick or r.died > s.time.tick or
        r.longest > s.time.tick or r.last_life > r.longest or (r.last_cause == .none) != (r.deaths == 0) or
        (l.asleep and (!s.owner.active() or s.owner.dead))) return error.InvalidLifeRecord;
    try st.gear.validate(s);
    try st.controls.validate(s);
    try st.trophies.validate(s);
    try st.volleys.validate(s);
    try camp.validate(s);
}

pub fn deathText(s: *const Sim, buf: []u8) []const u8 {
    return switch (s.survival.records.last_cause) {
        .wildlife => blk: {
            const b = &s.population.?.herd;
            const number = s.survival.life.hunter;
            for (b.kernel.d_live, 0..) |live, i| {
                if (live == 0 or number == 0 or b.kernel.dinoRow(i).number != @as(f64, @floatFromInt(number))) continue;
                const animal = &b.plans[i].wild;
                if (animal.name_len != 0) return std.fmt.bufPrint(buf, "{s} killed you.", .{animal.label()}) catch "A carnivore killed you.";
                const name = s.catalog.?.data().species[animal.species].name;
                return std.fmt.bufPrint(buf, "{s} #{d} killed you.", .{ name, number }) catch "A carnivore killed you.";
            }
            break :blk "A carnivore killed you.";
        },
        .blood_loss => "You died of blood loss.",
        .thirst => "You died of thirst.",
        .hunger => "You died of hunger.",
        .sickness => "You died of sickness.",
        .cold => "You died of exposure.",
        .none => "You died.",
    };
}

pub fn canRun(s: *const Sim) bool {
    if (!s.isReserve()) return true;
    const life = &s.survival.life;
    return s.owner.energy >= 0.15 and !life.asleep and life.sprain <= 0 and life.sick <= 0;
}
pub fn pace(s: *const Sim) f64 {
    const life = &s.survival.life;
    if (life.asleep) return 0;
    if (life.sprain == 0) return 1;
    return if (life.bound) 0.8 else 0.55;
}

pub fn actionAt(s: *const Sim) ?Action {
    if (!s.isReserve() or !s.owner.active() or s.catalog == null) return null;
    if (s.owner.dead) return if (s.progress.mode == .mission) null else .respawn;
    if (s.survival.life.asleep) return .wake;
    if (!s.owner.exposed()) return null;
    return if (forage.target(s) != .none) .use else null;
}

pub fn apply(s: *Sim, action: Action, id: u64, out: *events.Event) !void {
    try action.validate();
    if (!s.isReserve() or s.population == null or s.catalog == null) return error.ReserveRequired;
    if (!s.owner.active()) return error.WalkModeRequired;
    if (s.owner.dead and action != .respawn) return error.RespawnFirst;
    if (s.survival.life.asleep and action != .wake) return error.WakeFirst;
    out.* = .{ .tick = s.time.tick, .kind = .survival_action, .id = id, .detail = @tagName(action) };
    switch (action) {
        .use => try forage.use(s, out),
        .sip, .eat, .eat_raw, .bandage, .make_bandage, .rest, .wake, .light => try health.action(s, action, out),
        .harvest => try timing.start(s, id),
        .stow_axe => timing.stop(s),
        .make_spear, .thrust, .throw_spear, .fire, .dart, .chamber, .steady, .reload => try gear.use(s, action, out),
        .build => |kind| try camp.build(s, kind, out),
        .stash, .take => |transfer| try camp.transfer(s, action == .stash, transfer, out),
        .respawn => try health.revive(s, out),
        .notes => try outpost.nextNote(s, out),
    }
}

pub fn prepare(s: *Sim) void {
    hunting.prepare(s);
}
pub fn advance(s: *Sim) !void {
    if (s.isReserve()) {
        try @import("../../presentation/wild_pose.zig").advance(s);
        gear.advance(s);
        if (!s.survival.live_controls) try timing.blade(s, timing.tick);
        try camp.tick(s);
        outpost.tick(s);
    }
    if (s.owner.active() and !s.owner.dead) {
        health.tick(s);
        if (s.owner.exposed()) hunting.contact(s);
    } else if (s.scenario.id == .pig or s.scenario.id == .rex) hunting.contact(s);
}

pub fn inspect(s: *const Sim, out: *std.Io.Writer) !void {
    const st = &s.survival;
    const l = &st.life;
    const p = &s.owner;
    const r = &st.records;
    try out.print("SURVIVAL active={} dead={} health={d:.4} hunger={d:.4} thirst={d:.4} energy={d:.4} asleep={} torch={} lived={d:.2} hunter={d}\n", .{ p.active(), p.dead, p.health, p.hunger, p.thirst, p.energy, l.asleep, l.torch, secs(l.elapsed), l.hunter });
    try out.print("AILMENTS bleed={d:.4} sprain={d:.2} bound={} sick={d:.2} wet={d:.4} cold={d:.4}\n", .{ l.bleed, l.sprain, l.bound, l.sick, l.wet, l.cold });
    try printBag(out, "PACK", &l.pack);
    const g = &st.gear;
    try out.print("GEAR loaded={d} spare={d} reload={d} cycle={d} spear={s} x={d:.2} z={d:.2} shots={d} hits={d} game={d} stock={d} previous={d} best={d}\n", .{ g.loaded, g.spare, g.reload, g.cycle, @tagName(g.spear), g.shaft.x, g.shaft.z, g.current.shots, g.current.hits, g.current.quarry, g.current.stock, g.previous.total(), @max(g.current.total(), g.best) });
    for (st.trophies.list()) |entry| try out.print("TAKEN species={s} count={d}\n", .{ @import("reserve.zig").key(s, entry.kind), entry.count });
    try out.print("CAMP water={d} home={d} sites={d} lockers={d} work={d} drop={} timber={d} fires={d} built={d}\n", .{ l.water, l.home, st.sites.items.len, st.lockers.items.len, st.work.items.len, st.drop != null, r.timber, r.fires, r.builds });
    if (st.drop) |d| {
        try out.print("DROP x={d:.2} z={d:.2} ", .{ d.x, d.z });
        try printBag(out, "supplies", &d.bag);
    }
    for (st.sites.items) |site| try out.print("SITE kind={s} cell={d} remaining={d:.2}\n", .{ @tagName(site.kind), site.cell, site.remaining });
    for (st.lockers.items) |locker| {
        try out.print("LOCKER lot={d} ", .{locker.lot});
        try printBag(out, "supplies", &locker.store);
    }
    try outpost.inspect(s, out);
    try out.print("LIVES deaths={d} best={d:.2} last={d:.2} cause={s} foraged={d} cooked={d} spoiled={d} recovered={d}\n", .{ r.deaths, secs(r.longest), secs(r.last_life), @tagName(r.last_cause), r.foraged, r.cooked, r.spoiled, r.rescued_packs });
}

fn secs(ticks: u64) f64 {
    return @as(f64, @floatFromInt(ticks)) * clock.TICK;
}
fn printBag(out: *std.Io.Writer, tag: []const u8, p: *const Pack) !void {
    try out.print("{s} wood={d} fiber={d} bandages={d} raw={d} cooked={d} raw_age={d:.2} cooked_age={d:.2}\n", .{ tag, p.wood, p.fiber, p.bandage, p.raw, p.cooked, p.raw_age, p.cooked_age });
}

test "survival save restores a partial day, locker, fire, injury and dropped bag" {
    const t = std.testing;
    var before: State = .{};
    defer before.deinit();
    var data: [2048]u8 = undefined;
    var out = std.Io.Writer.fixed(&data);
    try before.write(&out);
    try t.expectEqual(0, out.buffered().len);
    before.life.pack.raw = 2;
    before.life.pack.raw_age = 12;
    before.life.sick = 30;
    before.life.sprain = 70;
    before.life.bound = true;
    before.records.deaths = 1;
    before.records.last_cause = .cold;
    before.drop = .{ .x = 4, .z = 9, .bag = .{ .wood = 7 } };
    try before.sites.append(alloc, .{ .cell = 3, .kind = .fire, .remaining = 503 });
    try before.lockers.append(alloc, .{ .lot = 1, .store = .{ .cooked = 1, .cooked_age = 600 } });
    try before.write(&out);
    var after = try State.restore(out.buffered());
    defer after.deinit();
    var copy: [2048]u8 = undefined;
    var second = std.Io.Writer.fixed(&copy);
    try after.write(&second);
    try t.expectEqualSlices(u8, out.buffered(), second.buffered());
    try t.expectEqual(0, after.longest_shot);
    after.longest_shot = 120;
    second.end = 0;
    try after.write(&second);
    var with_shot = try State.restore(second.buffered());
    defer with_shot.deinit();
    try t.expectEqual(120, with_shot.longest_shot);
    try t.expectError(error.InvalidSurvivalVersion, State.restore("CMP2"));
    try out.writeByte(0);
    try t.expectError(error.InvalidCampLength, State.restore(out.buffered()));
}

test {
    _ = @import("field_test.zig");
}
