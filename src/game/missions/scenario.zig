//! One short challenge shares the ordinary world's clock, economy, wildlife,
//! controls and persistence. A mission is checkpointed for creation and
//! editing only. A player may continue a completed exercise as a normal park.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Catalog = @import("../../integration/catalog.zig").Catalog;
const entities = @import("../simulation/entities.zig");
const events = @import("../simulation/events.zig");
const codec = @import("../visitors/visitor_codec.zig");
const island = @import("../../world/island.zig");
const weather = @import("../../world/weather.zig");
const clock = @import("../../integration/clock.zig");
const HZ = clock.HZ;
const exercise = @import("exercise.zig");
const missions = @import("mission.zig");
const expedition = @import("scenarios/expedition.zig");
const editor = @import("mission_editor.zig");
const Conditions = @import("scenarios/criteria.zig").Conditions;
const Text = []const u8;

pub const Id = @import("scenarios/list.zig").Id;
pub const Definition = @import("scenarios/list.zig").Definition;
pub const list = @import("scenarios/list.zig").all;
pub const custom = @import("scenarios/custom.zig");
pub const Input = @import("../player/owner.zig").Input;
pub const Status = enum { ready, running, won, lost, editing };
pub const Reason = enum {
    none,
    time,
    debt,
    deaths,
    escape,
    loose,
    owner_died,
    animal_died,
    stray_died,
    stray_shot,
    pub fn label(reason: Reason) Text {
        return switch (reason) {
            .none => "",
            .time => "Time ran out.",
            .debt => "The park went too far into debt.",
            .deaths => "Too many guests were killed.",
            .escape => "The Tyrannosaurus escaped.",
            .loose => "A dinosaur stayed loose too long.",
            .owner_died => "You died.",
            .animal_died => "Your animal died.",
            .stray_died => "Jessica died.",
            .stray_shot => "You shot Jessica.",
        };
    }
};
pub const Action = union(enum) {
    begin,
    playtest,
    spawn: i32,
    goal: i32,
    stock,
    clear,
    remove_stock: u32,
    input: Input,
    view,
    interact,
    feed,
    drink,
    catch_owner,

    pub fn validate(action: Action) !void {
        switch (action) {
            .goal, .spawn => |cell| if (cell < 0) return error.InvalidScenarioCell,
            .remove_stock => |n| if (n == 0) return error.InvalidStockId,
            .input => |i| if (!i.valid()) return error.InvalidOwnerMotion,
            else => {},
        }
    }
};

pub const State = struct {
    id: Id = .none,
    status: Status = .running,
    reason: Reason = .none,
    elapsed: u64 = 0,
    practice: bool = false,
    variant: u32 = 0,
    spec: ?custom.Spec = null,
    first: bool = false,
    spawn: i32 = -1,
    goal: i32 = -1,
    hold: u64 = 0,
    loose: u64 = 0,
    riders: u8 = 0,
    seen: [128]u64 = @splat(0),
    subject: ?entities.Handle = null,
    stock: u32 = 0,
    input: Input = .{ .ticks = 0 },
    phase: enum { find, settling, waiting } = .find,
    remaining: u32 = 0,
    attempts: u8 = 4,
    // The ordinary loadout fits in Gear. Additional dose records only
    // exist when the author supplied more than those four darts.
    more_doses: ?[expedition.dart_limit - 4]@import("../survival/survival_gear.zig").Dart = null,
    fix_x: f64 = 0,
    fix_z: f64 = 0,
    radius: f64 = 0,
    next: u64 = 0, // Next collar fix or hunter heading decision.
    runner: Runner = .{},

    pub const Runner = struct {
        x: f64 = 0,
        z: f64 = 0,
        yaw: f64 = 0,
        speed: f64 = 0,
        pressure: f64 = 0,
        caught: bool = false,
    };

    pub fn definition(self: *const State) Definition {
        if (self.spec) |*spec| return spec.definition(self.id);
        return self.id.definition().*;
    }

    pub fn opening(self: *const State) ?*const @import("scenarios/settings.zig").Opening {
        const spec = if (self.spec) |*v| v else return null;
        return if (spec.extra.opening) |*v| v else null;
    }

    pub fn criteria(self: *const State, loss: bool) Conditions {
        if (self.spec) |*spec| {
            if (if (loss) spec.extra.lose else spec.extra.win) |rows| return rows;
        }
        return Conditions.defaults(self.definition(), loss);
    }

    pub fn customGoals(self: *const State) bool {
        const spec = if (self.spec) |*v| v else return false;
        return spec.extra.win != null or spec.extra.lose != null or spec.extra.hold != null;
    }

    pub fn result(self: *const State, buf: []u8) Text {
        return switch (self.reason) {
            .stray_died => std.fmt.bufPrint(buf, "{s} died.", .{self.strayName()}) catch "The stray died.",
            .stray_shot => std.fmt.bufPrint(buf, "You shot {s}.", .{self.strayName()}) catch "You shot the stray.",
            .escape => if (self.customGoals()) "A dinosaur that had to stay contained escaped." else self.reason.label(),
            else => self.reason.label(),
        };
    }

    pub fn riderGoal(self: *const State) u8 {
        if (self.id == .none or self.mission()) return 0;
        return self.definition().riders;
    }

    pub fn options(self: *const State) expedition.Options {
        if (self.spec) |*spec| if (spec.extra.options) |cfg| return cfg;
        return expedition.Options.init(self.definition());
    }
    pub fn herd(self: *const State) expedition.Herd {
        if (self.spec) |*spec| if (spec.extra.herd) |v| return v;
        return expedition.Herd.init(self.id);
    }
    pub fn strayName(self: *const State) Text {
        if (self.spec) |*spec| if (spec.extra.options) |*cfg| return cfg.label();
        return "Jessica";
    }
    pub fn darts(self: *const State) u8 {
        if (self.id != .stray) return 0;
        if (self.spec) |*spec| if (spec.extra.options) |*cfg| return cfg.darts;
        return 4;
    }
    pub fn rules(self: *const State) custom.Rules {
        return if (self.spec) |*spec| spec.rules else custom.Rules.init(self.id);
    }

    pub fn survivalTicks(self: *const State, s: *const Simulation) u64 {
        const seconds = self.rules().survive;
        return if (seconds == 0) @import("../economy/economy.zig").dayTicks(s.catalog.?.data()) else @as(u64, seconds) * HZ;
    }

    fn validateSpec(self: *const State) !void {
        if (self.id == .none or (self.variant != 0 and self.spec == null)) return error.InvalidScenario;
        if (self.spec) |*spec| {
            if (!self.practice) return error.InvalidScenario;
            try spec.validate(self.id);
        }
    }

    pub fn mission(self: *const State) bool {
        return self.id.mission();
    }
    /// Scored exercises have a fixed starting budget and a cash floor.
    /// Existing debt can still be paid off when resuming an older save.
    pub fn canBorrow(self: *const State) bool {
        return self.id == .none or (self.practice and !self.mission());
    }

    pub fn playingAnimal(self: *const State) bool {
        return (self.id == .rex or self.id == .pig) and self.status != .editing;
    }
    pub fn locked(self: *const State) bool {
        return self.id != .none and (self.status == .ready or self.status == .editing or (self.mission() and self.status != .running));
    }

    // Count a unique visitor lifetime, not a boarding.
    // Saving this set prevents a reload before a transfer scoring it twice.
    pub fn rider(self: *State, h: entities.Handle) void {
        if (self.status != .running or self.riders >= self.riderGoal() or h.kind != .guest) return;
        const key = @as(u64, h.generation) << 32 | h.index;
        for (self.seen[0..self.riders]) |previous| if (previous == key) return;
        self.seen[self.riders] = key;
        self.riders += 1;
    }
    pub fn write(self: *const State, w: *std.Io.Writer) !void {
        if (self.id != .none) try codec.put(w, self.*);
    }
    pub fn restore(bytes: []const u8) !State {
        if (bytes.len == 0) return .{};
        var reader = std.Io.Reader.fixed(bytes);
        const state = try codec.take(State, &reader);
        if (reader.bufferedLen() != 0 or state.id == .none or state.riders > state.seen.len or
            state.hold > state.elapsed or state.loose > state.elapsed or (state.id == .stray and state.attempts > state.darts()) or
            state.remaining > 240 * HZ or state.radius < 0 or state.radius > 90 or !state.input.valid() or
            (state.status == .lost) != (state.reason != .none)) return error.InvalidScenario;
        try state.validateSpec();
        if (state.riders > state.riderGoal()) return error.InvalidScenario;
        for (state.seen, 0..) |key, i| {
            if (i >= state.riders) {
                if (key != 0) return error.InvalidScenario;
                continue;
            }
            if (key >> 32 == 0 or @as(u32, @truncate(key)) >= 32768) return error.InvalidScenario;
            for (state.seen[0..i]) |prior| if (key == prior) return error.InvalidScenario;
        }
        return state;
    }
};

pub fn validate(s: *Simulation) !void {
    const st = &s.scenario;
    if (st.id == .none) return;
    try st.validateSpec();
    const required: island.Mode = if (st.mission()) .mission else .exercise;
    if (s.catalog == null or s.population == null or s.progress.mode != required or st.elapsed > s.time.tick) return error.InvalidScenario;
    const map = &park.world.get().map;
    if (map.n != st.definition().size or st.spawn < 0 or st.spawn >= map.n * map.n) return error.InvalidScenario;
    if ((st.id == .summit or st.id == .stray) and (st.goal < 0 or st.goal >= map.n * map.n)) return error.InvalidScenarioCell;
    if (st.id != .summit and st.id != .stray and st.goal != -1) return error.InvalidScenarioCell;
    if (st.riders > st.riderGoal()) return error.InvalidScenario;
    if ((st.status == .ready or st.status == .editing) and (st.elapsed != 0 or s.time.tick != 0)) return error.InvalidScenario;
    if (st.status == .editing and !st.practice) return error.InvalidScenario;
    if (st.mission() and st.elapsed != s.time.tick) return error.InvalidScenario;
    if ((st.id == .stray or st.id == .rex) != (st.subject != null) or
        (st.id == .pig) != (st.stock != 0) or
        (st.first and !st.playingAnimal()) or
        (!st.playingAnimal() and st.input.ticks != 0)) return error.InvalidScenario;
    if (st.subject) |h| {
        if (h.kind != .dinosaur or h.generation == 0 or h.index >= 8192) return error.InvalidScenario;
        if (st.status != .lost) {
            const p = &s.population.?;
            if (!p.registry.contains(h)) return error.MissingMissionAnimal;
            const i = p.herd.plans[h.index].wild.species;
            const cfg = st.options();
            const wanted: Text = @tagName(if (st.id == .stray) cfg.stray else cfg.animal);
            if (!std.mem.eql(u8, wanted, s.catalog.?.data().species[i].id)) return error.MissingMissionAnimal;
        }
    }
    if (st.id == .pig and st.status != .lost) {
        const row = @import("../wildlife/wildlife.zig").stockAt(s, st.stock) orelse return error.MissingMissionAnimal;
        if (row.kind != (if (st.options().livestock == .goat) @as(f64, park.spatial.GOAT) else @as(f64, park.spatial.PIG))) return error.MissingMissionAnimal;
    }
    const extent = @as(f64, @floatFromInt(map.n)) * map.cellSize();
    if (st.id == .rex) {
        const r = st.runner;
        if (r.x < 0 or r.z < 0 or r.x >= extent or r.z >= extent or @abs(r.yaw) > 4 * std.math.pi or
            r.speed < 0 or r.speed > @import("../player/owner_terrain.zig").run_speed or r.pressure < 0 or r.pressure > 2.5 or st.next > st.elapsed +| 6) return error.InvalidScenario;
    }
    if (st.id != .stray and (st.phase != .find or st.remaining != 0 or st.radius != 0 or st.attempts != 4 or (st.id != .rex and st.next != 0))) return error.InvalidScenario;
    if (st.id == .stray and st.attempts > st.darts()) return error.InvalidScenario;
    if (st.more_doses != null and st.darts() <= 4) return error.InvalidScenario;
    if (st.phase == .find and st.remaining != 0 or st.phase == .settling and st.remaining > 6 * HZ or
        st.phase == .waiting and st.radius != 0 or st.next > st.elapsed +| 6 * HZ or
        @abs(st.fix_x) > extent + 90 or @abs(st.fix_z) > extent + 90) return error.InvalidScenario;
    // A ready park is frozen at its briefing, so no dispatch cycle will
    // have rebuilt the gap list for the first report after a load.
    if (st.id == .breakout) try s.ops.fences.refresh(s);
}

pub fn forecast(s: *const Simulation, tick: u64, alpha: f64) weather.State {
    const ticks = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    var state = weather.at(s.input.seed, tick, alpha, ticks);
    if (s.scenario.id == .none or s.scenario.mission() or s.scenario.status == .editing) return state;
    for (s.scenario.definition().storms) |storm| {
        const offset = if (storm.fraction) |f| @as(u64, @intFromFloat(@ceil(f * @as(f64, @floatFromInt(ticks))))) else (ticks * storm.pct + 99) / 100;
        const start_tick = (storm.day - 1) * ticks + offset;
        const stop = start_tick + @as(u64, storm.seconds) * HZ;
        if (tick + 25 * HZ < start_tick or tick > stop + 18 * HZ) continue;
        if (s.scenario.status != .running and start_tick > s.scenario.elapsed) continue;
        // Authored weather uses the same thresholds as an ordinary park.
        // Do not carry unrelated natural rain into the warning period.
        const rules = @import("content").rules;
        const severe = storm.intensity >= rules.severe_min;
        const kind: weather.Kind = if (storm.intensity < rules.shower_max) .shower else if (severe) .severe else .storm;
        state.warning = null;
        state.severe = false;
        state.rain = 0;
        state.rain_start = 0;
        if (tick < start_tick) {
            state.kind = .cloudy;
            if (kind != .shower) state.warning = kind;
            state.cloud = @floatCast(@min(1, (@as(f64, @floatFromInt(tick + 25 * HZ - start_tick)) + alpha) / (10 * HZ)));
        } else if (tick < stop) {
            state.rain_start = start_tick;
            state.kind = kind;
            state.cloud = 1;
            state.rain = @floatCast(@min(storm.intensity, (@as(f64, @floatFromInt(tick - start_tick)) + alpha) / (8 * HZ)));
            state.severe = severe and state.stormy();
        } else {
            const after = (@as(f64, @floatFromInt(tick - stop)) + alpha) / HZ;
            state.rain = @floatCast(@max(0, storm.intensity - after / 8));
            state.cloud = @floatCast(std.math.clamp((18 - after) / 10, 0, 1));
            state.kind = .cloudy;
            state.severe = state.rain > 0.5 and severe;
        }
        break;
    }
    return state;
}

pub fn restrict(s: *const Simulation, action: @import("../simulation/command.zig").Action) !void {
    const st = &s.scenario;
    if (st.id == .none or action == .scenario or action == .marker) return;
    if (st.status == .editing) {
        // The editor uses park construction tools or reserve brushes.
        // Running a loan, a campaign or a work order here would leave its
        // invoice in the authored island after the budget is reset.
        switch (action) {
            .edit, .line, .bulldoze, .grass, .sculpt => return,
            .remove => |h| {
                if (h.kind != .dinosaur) return error.SelectAnAnimal;
                if (st.subject != null and st.subject.?.eql(h)) return error.MissionAnimalRequired;
                return;
            },
            .wildlife => |a| switch (a) {
                .release, .livestock, .stock_island, .rename => return,
                else => {},
            },
            .build, .relocate, .demolish, .hatch, .open, .staff => if (!st.mission()) return,
            else => {},
        }
        return error.EditorRestricted;
    }
    if (st.locked()) return error.ScenarioPaused;
    if (action == .borrow and !st.mission() and !st.canBorrow()) return error.FixedExerciseBudget;
    if (!st.mission()) return;
    if (action == .owner and !st.playingAnimal()) switch (action.owner) {
        .move, .view, .use => return,
        else => {},
    };
    if (action == .survival and !st.playingAnimal()) switch (action.survival) {
        .use, .sip, .eat, .eat_raw, .bandage, .make_bandage, .light, .make_spear, .harvest, .stow_axe, .build, .stash, .take, .fire, .steady, .reload, .thrust, .throw_spear => return,
        .dart, .chamber => if (st.id == .stray) return,
        else => {},
    };
    return error.MissionRestricted;
}

pub fn start(a: std.mem.Allocator, catalog: *const Catalog, id: Id, edit: bool) !island.Island {
    if (id == .none) return error.UnknownScenario;
    return startVariant(a, catalog, id, edit, 0, null);
}

pub fn startVariant(a: std.mem.Allocator, catalog: *const Catalog, id: Id, edit: bool, variant: u32, spec: ?custom.Spec) !island.Island {
    return startLayout(a, catalog, id, edit, variant, spec, null);
}

pub fn startLayout(a: std.mem.Allocator, catalog: *const Catalog, id: Id, edit: bool, variant: u32, spec: ?custom.Spec, layout: ?[]const @import("scenarios/list.zig").Step) !island.Island {
    if (layout != null and (id.mission() or spec == null)) return error.InvalidScenario;
    var state = State{ .id = id, .status = if (edit) .editing else .ready, .practice = edit or spec != null, .variant = variant, .spec = spec };
    try state.validateSpec();
    const def = state.definition();
    var rules = if (id.mission()) null else try exercise.rules(a, catalog, &def);
    defer if (rules) |*r| r.deinit();
    var result = try island.createMode(a, if (rules) |*r| r else catalog, def.seed, def.size, if (id.mission()) .mission else .exercise);
    const source = result.bytes;
    defer a.free(source);
    var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(result.bytes), a);
    defer s.deinit();
    state.spawn = @intCast(result.landing);
    s.scenario = state;
    if (id.mission()) try missions.setup(&s) else try exercise.setup(&s, layout orelse def.layout);
    s.time.pause();
    s.events = .{};
    try validate(&s);
    const bytes = try s.checkpoint(a);
    result.bytes = bytes;
    return result;
}

pub fn apply(s: *Simulation, action: Action, id: u64, event: *events.Event) !void {
    try action.validate();
    const st = &s.scenario;
    if (st.id == .none) return error.NoScenario;
    switch (action) {
        .begin => {
            if (st.status != .ready) return error.ScenarioAlreadyStarted;
            if (st.mission()) try missions.enter(s);
            st.status = .running;
            s.time.unpause();
        },
        .playtest => {
            if (st.status != .editing) return error.ScenarioEditorRequired;
            if (st.mission()) {
                try editor.prepare(s);
                try missions.prepare(s);
            } else try exercise.prepare(s);
            st.status = .ready;
            s.time.pause();
        },
        .stock, .clear, .remove_stock => {
            if (!st.mission() or st.status != .editing) return error.ScenarioEditorRequired;
            switch (action) {
                .stock => try editor.stock(s),
                .clear => try editor.clear(s),
                .remove_stock => |n| try editor.removeStock(s, n),
                else => unreachable,
            }
        },
        .spawn, .goal => |cell| {
            if (!st.mission() or st.status != .editing) return error.ScenarioEditorRequired;
            if (action == .goal and st.id != .summit and st.id != .stray) return error.FlagMissionRequired;
            const m = &park.world.get().map;
            if (cell >= m.n * m.n) return error.InvalidScenarioCell;
            const x, const z = .{ @rem(cell, m.n), @divTrunc(cell, m.n) };
            if (!m.isWalkable(x, z) or m.isWater(x, z) or m.treeAt(x, z) != 0) return error.FindOpenGround;
            if (action == .spawn) {
                try missions.respawn(s, cell);
                st.spawn = cell;
            } else {
                if (st.id == .stray) try missions.moveSubject(s, cell);
                st.goal = cell;
            }
        },
        else => {
            if (!st.mission() or st.status != .running) return error.MissionRequired;
            try missions.control(s, action);
        },
    }
    event.* = .{ .kind = .scenario_changed, .tick = s.time.tick, .id = id, .detail = @tagName(action) };
}

pub fn finish(s: *Simulation, reason: Reason) void {
    const st = &s.scenario;
    if (st.status != .running) return;
    st.status = if (reason == .none) .won else .lost;
    st.reason = reason;
    if (st.mission()) {
        // Projectile hits can end a run before this tick reaches step().
        // Include the impact tick in the result and frozen checkpoint.
        st.elapsed = @max(st.elapsed, s.time.tick);
        s.time.pause();
    }
    s.events.emit(.{ .kind = if (reason == .none) .scenario_won else .scenario_lost, .tick = s.time.tick, .value = @intCast(st.elapsed), .detail = @tagName(st.id) });
}

pub fn step(s: *Simulation) !void {
    const st = &s.scenario;
    if (st.id == .none or st.status != .running) return;
    st.elapsed += 1;
    if (st.mission()) {
        try missions.step(s);
        // A completion on the last tick wins. An official mission is untimed.
        const limit = st.rules().deadline;
        if (limit != 0 and st.elapsed >= @as(u64, limit) * HZ) finish(s, .time);
    } else if (st.elapsed % HZ == 0) try exercise.evaluate(s);
}

pub const marker = missions.marker;
pub const body = missions.body;
pub const timeText = missions.timeText;
pub fn line(s: *const Simulation, buf: []u8) []const u8 {
    if (s.scenario.id == .none) return "";
    return if (s.scenario.mission()) missions.line(s, buf) else exercise.line(s, buf);
}
