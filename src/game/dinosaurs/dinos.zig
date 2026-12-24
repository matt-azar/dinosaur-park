//! The dinosaur rows in the native world and the decisions' remaining
//! waypoints. The detached check renews each walk without choosing new
//! destinations. The autonomous simulation uses the same begin and go calls.
const std = @import("std");
const park = @import("park");
const allocator = park.storage.host.allocator;
const an = park.animals;
const sp = park.spatial;
const Footwork = park.body_route.Plan;
const Search = @import("../../world/routes.zig").Search;
const ecology_data = @import("ecology.zig");
const Stock = @import("../wildlife/stock.zig").Stock;
const tick_s = @import("../../integration/clock.zig").TICK;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;
const ticks = 60;
pub const max_slots = 8192;
const max_points = 4 * 1024 * 1024;
const max_feeders = 32768;
const dead = 10; // Dinosaur.State.DEAD
const has_ecology = 16;
const has_impact = 32;
const has_spent = 64; // `Plan.spent`, one figure for each live animal
const has_crop = 128; // the spot each live animal last grazed
const has_breath = 256; // stamina used up, one figure for each live goat and pig
const has_illness = 512; // illness and immunity, of each live animal
const has_wounds = 1024; // `Plan.wound` of each live dinosaur
const has_flesh = 2048; // `Plan.flesh` of each live dinosaur
const has_places = 4096; // `ecology.places`, what each band remembers
const has_lessons = 8192; // `ecology.lessons`, what each hunter has learned
const has_tired = 16384; // need for sleep, one figure for each live goat and pig
const has_bodies = 32768; // `Stock.bodies`, of each live goat and pig
const has_loads = 65536; // `ecology.loads`, what flyers carry
const memory = @import("memory.zig");
const lessons = @import("lessons.zig");
const loads = @import("../wildlife/flyer_load.zig");
const Crop = @import("../wildlife/cropping.zig").Crop;
const Illness = @import("../wildlife/contagion.zig").Illness;
const wounds = @import("wounds.zig");
const condition = @import("condition.zig");
const stock_body = @import("../wildlife/stock_body.zig");
const impact_data = @import("../wildlife/wild_impact.zig");
const has_livestock = 8; // New DIN1 captures also carry food and livestock.
pub const defaultRow = an.defaultDino;

pub const Feeder = extern struct {
    access: i32,
    inside: i32,

    fn check(f: Feeder) !void {
        const n = park.world.get().map.n;
        if (f.access < 0 or f.access >= n * n or f.inside < 0 or f.inside >= n * n or
            @abs(@mod(f.access, n) - @mod(f.inside, n)) + @abs(@divTrunc(f.access, n) - @divTrunc(f.inside, n)) != 1)
            return error.InvalidFeeder;
    }
};

// Growth and validation both treat the kernel's collision dimensions as
// one array. Even swapping two widths would change how a body fits a gate.
const body_fields = .{ "trunk_front", "trunk_back", "trunk_half", "head_front", "head_half", "tail_back", "tail_half", "neck_at", "tail_at" };
const Body = [body_fields.len]f64;

comptime {
    const start = @offsetOf(an.Dino, "trunk_front");
    for (body_fields, 0..) |name, i| {
        if (@FieldType(an.Dino, name) != f64 or @offsetOf(an.Dino, name) != start + i * @sizeOf(f64))
            @compileError("Dinosaur body layout changed at " ++ name);
    }
}

/// The unscaled body that Dinosaur._resize uses on a growth event.
pub const Growth = extern struct {
    scale: f64 = 1,
    build: f64 = 1,
    girth: f64 = 1,
    side_most: f64 = 0.75,
    body: Body = @splat(0),

    fn check(g: Growth) !void {
        if (!(g.scale > 0 and g.scale <= 10 and g.build > 0 and g.build <= 2 and
            g.girth > 0 and g.girth <= 5 and g.side_most > 0 and g.side_most <= 2))
            return error.InvalidGrowth;
        for (g.body) |v| if (!(v >= 0 and v * g.scale * g.build <= 64)) return error.InvalidGrowth;
    }

    pub fn resize(g: *const Growth, d: *an.Dino) void {
        const size = g.scale * (0.4 + 0.6 * d.growth) * g.build;
        d.girth = g.girth * size;
        const body: *Body = @ptrCast(&d.trunk_front);
        for (body, g.body) |*part, base| part.* = base * size;
        for ([_]usize{ 2, 4, 6 }) |i| body[i] = @min(body[i], g.side_most);
    }

    /// Half the width of the trunk as it is drawn, wider than the one that
    /// goes through gates (`side_most`).
    pub fn flank(g: *const Growth, d: *const an.Dino) f64 {
        return g.body[2] * d.girth / g.girth;
    }
};

pub const Plan = struct {
    wild: ecology_data.Bio = .{},
    routine: ecology_data.Routine = .{},
    ranger_tick: u64 = 0, // derived from assigned orders before each step
    familiar: u32 = 0, // Permanent hatch number of the last animal to answer a greeting.
    reply_at: u64 = 0,
    bed: i32 = -1,
    patrol_post: i32 = -1,

    impact: impact_data.State = .{},
    route: an.Route = .{},
    goal: i32 = -1,
    feeder: i32 = -1,
    home: i32 = -1,
    think: f64 = 0,
    timer: f64 = 0,
    fatigue: f64 = 0,
    spent: f64 = 0, // stamina used up by hard effort (`rest.zig`)
    crop: Crop = .{},
    illness: Illness = .{},
    wound: wounds.Wound = .{},
    flesh: f64 = 1, // the fat and muscle it carries (`condition.zig`)
    food_kg: f64 = 1, // adult daily requirement, including build
    mass_kg: f64 = 1, // adult body weight, including build
    attack: f64 = 1,
    meat_kg: f64 = 0,
    dead_s: f64 = 0,
    refused: [8]i32 = @splat(-1),
    refuse_s: [8]f64 = @splat(0),
    refuse_x: [8]f32 = @splat(0),
    refuse_z: [8]f32 = @splat(0),
    growth: Growth = .{},

    pub fn hasPlaces(p: *const Plan) bool {
        return p.bed != -1 or p.patrol_post != -1;
    }

    pub fn checkPlaces(p: *const Plan, limit: usize) !void {
        if (p.bed < -1 or p.bed >= limit or p.patrol_post < -1 or p.patrol_post >= limit) return error.InvalidDinoPlan;
    }

    fn checkFood(p: *const Plan) !void {
        if (!(p.food_kg >= 1e-6 and p.food_kg <= 1e6 and p.mass_kg > 0 and p.mass_kg <= 1e6 and
            p.attack >= 0 and p.attack <= 1e6 and p.meat_kg >= 0 and p.meat_kg <= 1e6 and
            p.dead_s >= 0 and p.dead_s <= 1 << 53)) return error.InvalidDinoFood;
    }

    pub fn check(p: *const Plan, feeders: []const Feeder) !void {
        try p.checkFood();
        try p.checkPlaces(park.world.get().map.flags.len);
        const n = park.world.get().map.n;
        if (p.goal < -1 or p.goal >= n * n or p.home < -1 or p.home >= n * n or
            p.feeder < -1 or p.feeder >= feeders.len or
            !bounded(p.think, 1e6) or !bounded(p.timer, 1e6) or !(p.fatigue >= 0 and p.fatigue <= 1) or !(p.spent >= 0 and p.spent <= 1))
            return error.InvalidDinoPlan;
        if (p.feeder >= 0 and feeders[@intCast(p.feeder)].access != p.goal) return error.InvalidFeeder;
        for (p.refused, p.refuse_s, p.refuse_x, p.refuse_z) |cell, seconds, x, z| {
            if (cell < -1 or cell >= n * n or !(seconds >= 0 and seconds <= 1e6) or
                !bounded(x, 8192) or !bounded(z, 8192)) return error.InvalidDinoPlan;
        }
        try p.growth.check();
        if (p.route.at > p.route.pts.len or p.route.pts.len > p.route.pts.items.len or p.route.left() > max_points)
            return error.InvalidDinoRoute;
        const extent = @as(f64, @floatFromInt(n)) * park.world.get().map.cellSize();
        for (p.route.pts.slice()[p.route.at..]) |pt| {
            if (!(pt.x >= 0 and pt.x < extent and pt.z >= 0 and pt.z < extent)) return error.InvalidDinoRoute;
        }
    }
};

fn bounded(value: f64, limit: f64) bool {
    return @abs(value) <= limit;
}

fn integer(v: f64, low: f64, high: f64) bool {
    return v >= low and v <= high and @trunc(v) == v;
}

fn checkRow(d: *const an.Dino) !void {
    // A body pivot beside a tall fence assumes the wall fits within a cell.
    const map = &park.world.get().map;
    if (map.n > 0 and map.cellSize() < 2 * park.map.FENCE_HALF_HIGH) return error.InvalidCellSize;
    const numbers: *const [an.DINO_W]f64 = @ptrCast(d);
    for (numbers) |v| if (!bounded(v, 1 << 53)) return error.InvalidDinoField;
    if (!integer(d.flags, 0, 65535) or d.has(sp.GONE) or !integer(d.dflags, 0, 31) or
        !integer(d.state, 0, an.DS.DS_BASK) or !integer(d.number, 0, 1 << 53) or
        !integer(d.target, -1, max_slots - 1) or !integer(d.skip, -1, max_slots - 1) or
        !integer(d.route_n, 0, max_points) or !integer(d.wn, 0, @min(2, d.route_n)) or
        !integer(d.go, 0, 15) or !integer(d.lease, 0, 3) or !integer(d.stag, 0, 1))
        return error.InvalidDinoField;
    if (d.walk <= 0 or d.walk > 128 or d.run <= 0 or d.run > 128 or d.speed < 0 or d.speed > 128 or
        d.girth <= 0 or d.girth > 100 or d.age < 0 or d.life <= 0 or d.meal <= 0 or d.thirst_rate < 0 or
        d.grow <= 0 or d.starve <= 0 or d.owed < 0 or d.owed > 60 or
        !bounded(d.x, 8192) or !bounded(d.z, 8192) or !bounded(d.w0x, 8192) or !bounded(d.w0z, 8192) or
        !bounded(d.w1x, 8192) or !bounded(d.w1z, 8192) or !bounded(d.neck_bend, 1) or !bounded(d.tail_bend, 1))
        return error.InvalidDinoField;
    for ([_]f64{ d.growth, d.health, d.hunger, d.thirst, d.lame, d.shown }) |v|
        if (v < 0 or v > 1) return error.InvalidDinoField;
    const body: *const Body = @ptrCast(&d.trunk_front);
    for (body) |v| if (v < 0 or v > 64) return error.InvalidDinoField;
}

fn checkTune(t: *const an.Tune) !void {
    const fields: *const [an.TUNE_N]f64 = @ptrCast(t);
    for (fields) |v| if (!(v >= 0 and v <= 1e6)) return error.InvalidDinoTuning;
    for ([_]f64{ t.Stock_HUNGER_DAYS, t.Stock_THIRST_DAYS, t.Stock_MEAL_DAYS, t.Stock_DRINK_TIME, t.Stock_STARVE_DAYS, t.Stock_PARCH_DAYS, t.Stock_HEAL_DAYS, t.Livestock_REGROW_DAYS }) |v|
        if (v < 1e-6) return error.InvalidDinoTuning;
    if (!integer(t.Livestock_PATCH, 1, 8192) or t.Stock_YOUNG_SIZE > 1 or t.Stock_COMPANY_SIGHT > 100)
        return error.InvalidDinoTuning;
    // Each of the walker's two inner loops must make progress. A tiny
    // positive stride can be just as unsafe here as zero.
    if (t.Game_DAY_LENGTH < 1 or t.Dinosaur_STEER < 0.01 or t.Dinosaur_STRIDE < 0.01 or
        t.Dinosaur_QUICK_LEAST <= 0 or t.Dinosaur_QUICK_LEAST > t.Dinosaur_QUICK_MOST or
        t.Dinosaur_QUICK_MOST > 100 or t.Dinosaur_BRAKE <= 0 or t.Dinosaur_STALK_PACE > 1 or
        t.Dinosaur_LAME_SLOW > 1 or t.Dinosaur_STAGGER_SLOW > 1)
        return error.InvalidDinoTuning;
}

// The wire layout matches park_dinos.gd. Saved state omits the reference
// answers (steps = 0) and may contain a pending turn after each route.
const Header = extern struct {
    magic: [8]u8 = "DPDINOS1".*,
    width: u32 = an.DINO_W,
    tuning: u32 = an.TUNE_N,
    slots: u32,
    rows: u32,
    points: u32,
    feeders: u32,
    steps: u32 = 0,
    env: u32,
    dt: f64 = tick_s,
    player_x: f64,
    player_z: f64,

    fn check(h: Header, steps: u32) !void {
        if (!std.mem.eql(u8, &h.magic, "DPDINOS1") or h.width != an.DINO_W or h.tuning != an.TUNE_N or
            h.slots > max_slots or h.rows > h.slots or h.points > max_points or h.feeders > max_feeders or
            h.steps != steps or h.env > 131071 or h.dt != tick_s or !bounded(h.player_x, 8192) or !bounded(h.player_z, 8192))
            return error.InvalidDinoHeader;
    }

    fn stateSize(h: Header) usize {
        return @sizeOf(an.Tune) + h.feeders * @sizeOf(Feeder) + h.rows * (@sizeOf(Record) + @sizeOf(an.Dino)) + h.points * 8;
    }
};

const Record = extern struct {
    id: u32,
    points: u32,
    goal: i32,
    feeder: i32,
    home: i32,
    turning: u32,
    think: f64,
    timer: f64,
    fatigue: f64,
    refused: [8]i32,
    refuse_s: [8]f64,
    refuse_x: [8]f32,
    refuse_z: [8]f32,
    growth: Growth,

    fn plan(r: Record) Plan {
        return .{
            .goal = r.goal,
            .feeder = r.feeder,
            .home = r.home,
            .think = r.think,
            .timer = r.timer,
            .fatigue = r.fatigue,
            .refused = r.refused,
            .refuse_s = r.refuse_s,
            .refuse_x = r.refuse_x,
            .refuse_z = r.refuse_z,
            .growth = r.growth,
        };
    }

    fn save(id: usize, p: *const Plan, turn: *const Footwork) Record {
        return .{
            .id = @intCast(id),
            .points = @intCast(p.route.left()),
            .turning = @as(u32, turn.pops) | @as(u32, @intFromBool(turn.retreat != null)) << 2 |
                @as(u32, @intFromBool(turn.turn != null)) << 3,
            .goal = p.goal,
            .feeder = p.feeder,
            .home = p.home,
            .think = p.think,
            .timer = p.timer,
            .fatigue = p.fatigue,
            .refused = p.refused,
            .refuse_s = p.refuse_s,
            .refuse_x = p.refuse_x,
            .refuse_z = p.refuse_z,
            .growth = p.growth,
        };
    }
};

// body_route.Plan contains optional poses and uninitialized scratch when
// inactive. Encode only a live plan, with explicit tags and no padding.
const Pose = @FieldType(Footwork, "to");
const Point = @FieldType(Pose, "p");
const Turn = extern struct {
    to: [5]f64,
    retreat: [5]f64,
    turn: [5]f64,
    expected: [2]f64,
    waypoint: [2]f64,
    next: [2]f64,

    fn point(values: [2]f64) !Point {
        if (!bounded(values[0], 8192) or !bounded(values[1], 8192)) return error.InvalidDinoTurn;
        return .{ .x = values[0], .z = values[1] };
    }

    fn pose(values: [5]f64) !Pose {
        if (!bounded(values[2], 1 << 53) or !bounded(values[3], 1) or !bounded(values[4], 1))
            return error.InvalidDinoTurn;
        return .{ .p = try point(values[0..2].*), .h = values[2], .neck = values[3], .tail = values[4] };
    }

    fn restore(t: Turn, flags: u32) !Footwork {
        if (flags > 15 or flags & 3 == 0 or flags & 3 == 3) return error.InvalidDinoTurn;
        const retreat = try pose(t.retreat);
        const turn = try pose(t.turn);
        return .{
            .pops = @intCast(flags & 3),
            .to = try pose(t.to),
            .retreat = if (flags & 4 != 0) retreat else null,
            .turn = if (flags & 8 != 0) turn else null,
            .expected = try point(t.expected),
            .waypoint = try point(t.waypoint),
            .next = try point(t.next),
        };
    }

    fn poseFields(p: ?Pose) [5]f64 {
        const v = p orelse return @splat(0);
        return .{ v.p.x, v.p.z, v.h, v.neck, v.tail };
    }

    fn save(t: *const Footwork) Turn {
        return .{
            .to = poseFields(t.to),
            .retreat = poseFields(t.retreat),
            .turn = poseFields(t.turn),
            .expected = .{ t.expected.x, t.expected.z },
            .waypoint = .{ t.waypoint.x, t.waypoint.z },
            .next = .{ t.next.x, t.next.z },
        };
    }
};

comptime {
    std.debug.assert(@sizeOf(Header) == 64 and @sizeOf(Feeder) == 8 and @sizeOf(Record) == 312);
    std.debug.assert(@sizeOf(Turn) == 168);
}

fn checkpoint(tick: usize) bool {
    return tick == 1 or tick % 15 == 0;
}

pub const route_budget = 16;

/// Every turn's due list is in row order. Starting at row zero can keep
/// later generations from ever walking to water on a busy island. Spread
/// first choice around the list by a golden-ratio increment, even as the
/// due count changes. The tick alone fixes the order across save/reload.
pub fn firstDue(tick: u64, count: usize) usize {
    if (count <= route_budget) return 0;
    const phase = @as(u32, @truncate(tick)) *% 0x9e3779b9;
    return @intCast((@as(u64, phase) * count) >> 32);
}

/// One batch owns the animal tables in the running world. Release it
/// before loading another batch or shutting down the park. The map, seed
/// and tick belong to that park and are shared with the other systems.
pub const DinoBatch = struct {
    kernel: *an.Animals,
    stock: Stock,
    ecology: ecology_data.State = .{},
    slots: usize = 0, // includes trailing holes, excludes unused capacity
    plans: []Plan = &.{},
    feeders: []Feeder,
    search: Search = .{},
    stock_path: std.ArrayList(i64) = .empty,

    pub fn empty(feeders: []const Feeder) !DinoBatch {
        const k = &park.world.get().animals;
        if (k.dinos.slots != 0 or k.stock.slots != 0) return error.AnimalWorldInUse;
        if (feeders.len > max_feeders) return error.InvalidDinoHeader;
        for (feeders) |f| try f.check();
        return .{ .kernel = k, .stock = .{ .kernel = k }, .feeders = try allocator.dupe(Feeder, feeders) };
    }

    pub fn deinit(self: *DinoBatch) void {
        self.search.deinit();
        self.stock_path.deinit(allocator);
        self.stock.deinit();
        self.ecology.deinit();
        for (self.plans) |*p| p.route.pts.deinit();
        allocator.free(self.plans);
        allocator.free(self.feeders);
        self.kernel.clearRows();
        self.kernel.d_events.clear();
        self.kernel.d_due.clear();
        self.kernel.tune = .{};
        self.kernel.env = .{};
        self.* = undefined;
    }

    fn reserve(self: *DinoBatch, count: usize) !void {
        const old = self.plans.len;
        if (count <= old) return;
        if (count > max_slots) return error.DinoLimit;
        const capacity = std.math.ceilPowerOfTwoAssert(usize, @max(count, 16));
        self.plans = try allocator.realloc(self.plans, capacity);
        @memset(self.plans[old..], .{});
    }

    /// Between ticks, copy an animal and its remaining waypoints. Taking
    /// the lowest hole preserves row order and the native table's policy.
    pub fn add(self: *DinoBatch, row: an.Dino, plan: Plan) !usize {
        try checkRow(&row);
        try plan.check(self.feeders);
        const k = self.kernel;
        if (row.skip >= 0 and k.dinoAt(@intFromFloat(row.skip)) == null) return error.InvalidDinoTarget;
        if (row.target >= 0 and k.stockAt(@intFromFloat(row.target)) == null) return error.InvalidDinoTarget;
        try self.reserve(k.dinos.used + 1);
        const points = try allocator.dupe(an.P2, plan.route.pts.slice()[plan.route.at..]);
        errdefer allocator.free(points);
        const slot = k.dinoAdd(0);
        if (slot < 0) return error.OutOfMemory;
        const id: usize = @intCast(slot);
        self.slots = @max(id + 1, self.slots);
        k.dinoRow(id).* = row;
        self.plans[id] = plan;
        self.plans[id].route = .{ .pts = .{ .items = points, .len = points.len } };
        return id;
    }

    /// Unbound rows have no script owner to call dinoRemove. Clear any
    /// references before the slot can be reused. The next begin() rebuilds
    /// the spatial index before another animal can consult it.
    pub fn remove(self: *DinoBatch, id: usize) !void {
        const k = self.kernel;
        if (id >= self.slots or k.d_live[id] == 0) return error.InvalidDinoId;
        k.dinos.remove(id);
        self.plans[id].route.pts.deinit();
        self.plans[id] = .{};
        k.footwork.items[id] = .{};
        for (k.s_live, 0..) |live, i| {
            if (live != 0 and self.stock.social[i].opponent == id and k.stockRow(i).kind == sp.PIG) self.stock.social[i].opponent = -1;
        }
        for (k.d_live, 0..) |live, other| {
            if (live != 0 and k.dinoRow(other).skip == @as(f64, @floatFromInt(id))) k.dinoRow(other).skip = -1;
        }
    }

    /// Validate and skip the reference answers. None is copied into the
    /// simulation or used to predict an animal's next step.
    pub fn init(section: []const u8) !DinoBatch {
        var in = Reader.fixed(section);
        var batch = try readState(&in, .capture);
        errdefer batch.deinit();
        const count = batch.kernel.dinos.used;
        for (1..ticks + 1) |tick| {
            for (0..3) |_| {
                const words = try in.takeInt(u32, .little);
                if (words % 2 != 0 or words > count * 2) return error.InvalidDinoEvents;
                _ = try in.take(words * 4);
            }
            if (checkpoint(tick)) _ = try in.take(count * (8 + @sizeOf(an.Dino)));
        }
        if (in.bufferedLen() != 0) return error.InvalidDinoLength;
        return batch;
    }

    pub fn restore(bytes: []const u8) !DinoBatch {
        var in = Reader.fixed(bytes);
        return readState(&in, .continuation);
    }

    fn readState(in: *Reader, mode: enum { capture, continuation, reference }) !DinoBatch {
        const steps: u32 = if (mode == .continuation) 0 else ticks;
        const h = try in.takeStruct(Header, .little);
        try h.check(steps);
        if (in.bufferedLen() < h.stateSize()) return error.InvalidDinoLength;
        const tune = try in.takeStruct(an.Tune, .little);
        try checkTune(&tune);
        var batch = try empty(&.{});
        errdefer batch.deinit();
        batch.feeders = try in.readSliceEndianAlloc(allocator, Feeder, h.feeders, .little);
        for (batch.feeders) |f| try f.check();
        const k = batch.kernel;
        k.tune = tune;
        k.env = .{
            .dark = h.env & 1 != 0,
            .reserve = h.env & 2 != 0,
            .player_on = h.env & 4 != 0,
            .player_x = h.player_x,
            .player_z = h.player_z,
        };
        batch.slots = h.slots;
        try batch.reserve(h.slots);
        // Reserve every slot before freeing holes. Target rows, steering
        // tie breaks and event order depend on the original numbering.
        for (0..h.slots) |i| if (k.dinoAdd(0) != i) return error.OutOfMemory;
        var next: usize = 0;
        var remaining = h.points;
        for (0..h.rows) |_| {
            const rec = try in.takeStruct(Record, .little);
            if (rec.id < next or rec.id >= h.slots) return error.InvalidDinoId;
            if (rec.points > remaining) return error.InvalidDinoRoute;
            for (next..rec.id) |i| k.dinos.remove(i);
            next = rec.id + 1;
            remaining -= rec.points;
            const row = k.dinoRow(rec.id);
            row.* = try in.takeStruct(an.Dino, .little);
            try checkRow(row);
            const p = &batch.plans[rec.id];
            p.* = rec.plan();
            const coords = try in.readSliceEndianAlloc(allocator, f32, rec.points * 2, .little);
            p.route.pts = .{ .items = @ptrCast(coords), .len = rec.points };
            try p.check(batch.feeders);
            if (rec.turning != 0) {
                if (steps != 0) return error.InvalidDinoTurn;
                const turn = try in.takeStruct(Turn, .little);
                k.footwork.items[rec.id] = try turn.restore(rec.turning);
            }
        }
        for (next..h.slots) |i| k.dinos.remove(i);
        if (remaining != 0) return error.InvalidDinoRoute;
        if (h.env & has_livestock != 0) {
            for (k.d_live, 0..) |live, id| {
                if (live == 0) continue;
                const p = &batch.plans[id];
                var food: [5]f64 = undefined;
                try in.readSliceEndian(f64, &food, .little);
                p.food_kg, p.mass_kg, p.attack, p.meat_kg, p.dead_s = food;
                try p.checkFood();
            }
            try batch.stock.readState(in);
        }
        if (h.env & has_ecology != 0) try ecology_data.read(&batch, in);
        if (h.env & has_impact != 0) try impact_data.read(&batch, in);
        if (h.env & has_spent != 0) for (k.d_live, 0..) |live, id| {
            if (live == 0) continue;
            batch.plans[id].spent = @bitCast(try in.takeInt(u64, .little));
            try batch.plans[id].check(batch.feeders);
        };
        if (h.env & has_crop != 0) {
            for (k.d_live, 0..) |live, id| if (live != 0) {
                batch.plans[id].crop = try readCrop(in);
            };
            for (k.s_live, 0..) |live, id| if (live != 0) {
                batch.stock.crops[id] = try readCrop(in);
            };
        }
        if (h.env & has_breath != 0) for (k.s_live, 0..) |live, id| {
            if (live == 0) continue;
            const spent: f64 = @bitCast(try in.takeInt(u64, .little));
            if (!(spent >= 0 and spent <= 1)) return error.InvalidStockField;
            k.stock_spent.items[id] = spent;
        };
        if (h.env & has_illness != 0) {
            for (k.d_live, 0..) |live, id| if (live != 0) {
                batch.plans[id].illness = try readIllness(in);
            };
            for (k.s_live, 0..) |live, id| if (live != 0) {
                batch.stock.illness[id] = try readIllness(in);
            };
        }
        if (h.env & has_wounds != 0) for (k.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const w = try in.takeStruct(wounds.Wound, .little);
            if (!w.valid()) return error.InvalidWound;
            batch.plans[id].wound = w;
        };
        if (h.env & has_flesh != 0) for (k.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const flesh: f64 = @bitCast(try in.takeInt(u64, .little));
            if (!(flesh >= 0 and flesh <= 1)) return error.InvalidDinoPlan;
            batch.plans[id].flesh = flesh;
        };
        if (h.env & has_places != 0) try memory.read(&batch, in);
        if (h.env & has_lessons != 0) try lessons.read(&batch, in);
        if (h.env & has_tired != 0) for (k.s_live, 0..) |live, id| {
            if (live == 0) continue;
            const tired: f64 = @bitCast(try in.takeInt(u64, .little));
            if (!(tired >= 0 and tired <= 1)) return error.InvalidStockField;
            k.stock_tired.items[id] = tired;
        };
        if (h.env & has_bodies != 0) for (k.s_live, 0..) |live, id| {
            if (live == 0) continue;
            const body = try in.takeStruct(stock_body.Body, .little);
            if (!body.valid()) return error.InvalidStockBody;
            batch.stock.bodies[id] = body;
        };
        if (h.env & has_loads != 0) try loads.read(&batch, in);
        try loads.adopt(&batch);
        if (steps == 0 and in.bufferedLen() != 0) return error.InvalidDinoLength;
        // Early captures stored a hunter's target row but omitted the
        // livestock table. Preserve those fields for the oracle only.
        if (h.env & has_livestock == 0 and mode != .reference) {
            for (k.d_live, 0..) |live, id| {
                if (live == 0) continue;
                const row = k.dinoRow(id);
                if (row.target >= 0) {
                    row.target = -1;
                    row.flags = @floatFromInt(@as(u32, @intFromFloat(row.flags)) & ~(sp.AFTER_STOCK | sp.STALKING));
                }
            }
        }
        try batch.checkTargets(h.env & has_livestock != 0);
        k.buildIndex();
        return batch;
    }

    fn readCrop(in: *Reader) !Crop {
        const c = try in.takeStruct(Crop, .little);
        return if (c.valid()) c else error.InvalidCrop;
    }

    fn readIllness(in: *Reader) !Illness {
        const c = try in.takeStruct(Illness, .little);
        return if (c.valid()) c else error.InvalidIllness;
    }

    fn ailing(self: *const DinoBatch) bool {
        for (self.kernel.d_live, 0..) |live, id| if (live != 0 and !std.meta.eql(self.plans[id].illness, Illness{})) return true;
        for (self.kernel.s_live, 0..) |live, id| if (live != 0 and !std.meta.eql(self.stock.illness[id], Illness{})) return true;
        return false;
    }

    fn cropped(self: *const DinoBatch) bool {
        for (self.kernel.d_live, 0..) |live, id| if (live != 0 and self.plans[id].crop.used != 0) return true;
        for (self.kernel.s_live, 0..) |live, id| if (live != 0 and self.stock.crops[id].used != 0) return true;
        return false;
    }

    fn checkTargets(self: *const DinoBatch, with_stock: bool) !void {
        const k = self.kernel;
        for (k.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const row = k.dinoRow(id);
            if (row.skip >= 0 and k.dinoAt(@intFromFloat(row.skip)) == null) return error.InvalidDinoTarget;
            if (with_stock and row.target >= 0 and !k.stock.isLive(@intFromFloat(row.target))) return error.InvalidDinoTarget;
        }
    }

    pub fn writeState(self: *const DinoBatch, out: *Writer) !void {
        const k = self.kernel;
        try checkTune(&k.tune);
        for (self.feeders) |f| try f.check();
        var points: usize = 0;
        for (k.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const p = &self.plans[id];
            try checkRow(k.dinoRow(id));
            try p.check(self.feeders);
            points += p.route.left();
            if (points > max_points) return error.InvalidDinoRoute;
        }
        try self.checkTargets(true);
        var wild: u32 = if (self.ecology.next_nest != 1 or self.ecology.next_band != 1 or self.stock.next_band != 1 or self.ecology.plants.items.len > 0 or self.ecology.lost_trees > 0 or self.ecology.fish.items.len > 0 or self.ecology.records.active()) has_ecology else 0;
        for (k.d_live, 0..) |live, id| {
            if (live != 0 and (self.plans[id].routine.active() or self.plans[id].hasPlaces() or self.plans[id].familiar != 0 or !std.meta.eql(self.plans[id].wild, ecology_data.Bio{}))) {
                wild = has_ecology;
                break;
            }
        }
        if (wild == 0) {
            for (k.s_live, 0..) |live, id| {
                if (live != 0 and !std.meta.eql(self.stock.social[id], @import("../wildlife/stock.zig").Social{})) {
                    wild = has_ecology;
                    break;
                }
            }
        }
        const impacts = impact_data.count(self);
        const spent = for (k.d_live, 0..) |live, id| {
            if (live != 0 and self.plans[id].spent != 0) break true;
        } else false;
        const crops = self.cropped();
        const breaths = for (k.s_live, 0..) |live, id| {
            if (live != 0 and k.stock_spent.items[id] != 0) break true;
        } else false;
        const tired = for (k.s_live, 0..) |live, id| {
            if (live != 0 and k.stock_tired.items[id] != 0) break true;
        } else false;
        const ill = self.ailing();
        const hurt = for (k.d_live, 0..) |live, id| {
            if (live != 0 and !std.meta.eql(self.plans[id].wound, wounds.Wound{})) break true;
        } else false;
        const fed = for (k.d_live, 0..) |live, id| {
            if (live != 0 and self.plans[id].flesh != 1) break false;
        } else true;
        const remembered = self.ecology.places.items.len > 0;
        const learned = self.ecology.lessons.items.len > 0;
        const marked = for (k.s_live, 0..) |live, id| {
            if (live != 0 and !std.meta.eql(self.stock.bodies[id], stock_body.Body{})) break true;
        } else false;
        const h: Header = .{
            .slots = @intCast(self.slots),
            .rows = @intCast(k.dinos.used),
            .points = @intCast(points),
            .feeders = @intCast(self.feeders.len),
            .env = @as(u32, @intFromBool(k.env.dark)) | @as(u32, @intFromBool(k.env.reserve)) << 1 |
                @as(u32, @intFromBool(k.env.player_on)) << 2 | has_livestock | wild | (if (impacts > 0) @as(u32, has_impact) else 0) | (if (spent) @as(u32, has_spent) else 0) |
                (if (crops) @as(u32, has_crop) else 0) | (if (breaths) @as(u32, has_breath) else 0) | (if (ill) @as(u32, has_illness) else 0) |
                (if (hurt) @as(u32, has_wounds) else 0) | (if (fed) 0 else @as(u32, has_flesh)) | (if (remembered) @as(u32, has_places) else 0) |
                (if (learned) @as(u32, has_lessons) else 0) | (if (tired) @as(u32, has_tired) else 0) |
                (if (marked) @as(u32, has_bodies) else 0) | (if (loads.count(self) > 0) @as(u32, has_loads) else 0),
            .player_x = k.env.player_x,
            .player_z = k.env.player_z,
        };
        try h.check(0);
        try out.writeStruct(h, .little);
        try out.writeStruct(k.tune, .little);
        for (self.feeders) |f| try out.writeStruct(f, .little);
        for (k.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const p = &self.plans[id];
            const turn = &k.footwork.items[id];
            const rec = Record.save(id, p, turn);
            try out.writeStruct(rec, .little);
            try out.writeStruct(k.dinoRow(id).*, .little);
            try out.writeSliceEndian(u32, @ptrCast(p.route.pts.slice()[p.route.at..]), .little);
            if (rec.turning != 0) {
                const saved = Turn.save(turn);
                _ = try saved.restore(rec.turning);
                try out.writeStruct(saved, .little);
            }
        }
        for (k.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const p = &self.plans[id];
            for ([_]f64{ p.food_kg, p.mass_kg, p.attack, p.meat_kg, p.dead_s }) |v|
                try out.writeInt(u64, @bitCast(v), .little);
        }
        try self.stock.writeState(out);
        if (wild != 0) try ecology_data.write(self, out);
        if (impacts > 0) try impact_data.write(self, out, impacts);
        if (spent) for (k.d_live, 0..) |live, id| {
            if (live != 0) try out.writeInt(u64, @bitCast(self.plans[id].spent), .little);
        };
        if (crops) {
            for (k.d_live, 0..) |live, id| if (live != 0) try out.writeStruct(self.plans[id].crop, .little);
            for (k.s_live, 0..) |live, id| if (live != 0) try out.writeStruct(self.stock.crops[id], .little);
        }
        if (breaths) for (k.s_live, 0..) |live, id| {
            if (live != 0) try out.writeInt(u64, @bitCast(k.stock_spent.items[id]), .little);
        };
        if (ill) {
            for (k.d_live, 0..) |live, id| if (live != 0) try out.writeStruct(self.plans[id].illness, .little);
            for (k.s_live, 0..) |live, id| if (live != 0) try out.writeStruct(self.stock.illness[id], .little);
        }
        if (hurt) for (k.d_live, 0..) |live, id| {
            if (live != 0) try out.writeStruct(self.plans[id].wound, .little);
        };
        if (!fed) for (k.d_live, 0..) |live, id| {
            if (live != 0) try out.writeInt(u64, @bitCast(self.plans[id].flesh), .little);
        };
        if (remembered) try memory.write(self, out);
        if (learned) try lessons.write(self, out);
        if (tired) for (k.s_live, 0..) |live, id| {
            if (live != 0) try out.writeInt(u64, @bitCast(k.stock_tired.items[id]), .little);
        };
        if (marked) for (k.s_live, 0..) |live, id| {
            if (live != 0) try out.writeStruct(self.stock.bodies[id], .little);
        };
        if (loads.count(self) > 0) try loads.write(self, out);
    }

    /// Herd tick through the point where the script normally chooses actions.
    /// d_events still holds the ordered needs events until dinoMove runs.
    pub fn begin(self: *DinoBatch, tick: u64, dt: f64) void {
        const k = self.kernel;
        for (k.s_live, 0..) |live, id| {
            if (live == 0) continue;
            const a = k.stockRow(id);
            a.px = a.x;
            a.py = a.y;
            a.pz = a.z;
            k.stockTurned(id, dt);
            stock_body.step(self, id, dt);
        }
        for (k.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const d = k.dinoRow(id);
            d.px = d.x;
            d.py = d.y;
            d.pz = d.z;
            d.pheading = d.heading;
            k.dino_drain.items[id] = condition.drain(&self.plans[id]);
            k.dino_flank.items[id] = self.plans[id].growth.flank(d);
            // Flight physics and flinching run at game rate even for a
            // sleeper or a carcass whose AI runs only once a second.
            const p = &self.plans[id];
            if ((p.wild.airborne or p.impact.active()) and impact_data.advance(self, id, dt)) d.owed = 0;
        }
        @import("riding.zig").mark(self);
        // The water each can cross this tick, before the index keeps a
        // crosser's region (`Animals.dino_wet`).
        if (self.ecology.species.len != 0) {
            const wild_water = @import("../wildlife/wild_water.zig");
            for (k.d_live, 0..) |live, id| {
                if (live != 0) k.dino_wet.items[id] = wild_water.crossing(self, id);
            }
        }
        k.buildIndex();
        k.dinoNeeds(dt);
        for (k.d_live, 0..) |live, id| {
            if (live == 0 or k.dinoRow(id).has(sp.DEAD)) continue;
            wounds.heal(self, id, dt);
            condition.step(self, id, dt);
        }
        const needs = k.d_events.slice();
        for (0..needs.len / 2) |i| {
            const id: usize = @intCast(needs[i * 2]);
            const d = k.dinoRow(id);
            switch (needs[i * 2 + 1]) {
                an.DE.DE_GREW => self.plans[id].growth.resize(d),
                an.DE.DE_END => {
                    const flags: u32 = @intFromFloat(d.flags);
                    d.flags = @floatFromInt((flags | sp.DEAD) & ~sp.CARRIED);
                    d.dflags = @floatFromInt(@as(u32, @intFromFloat(d.dflags)) & ~@as(u32, an.DF.DF_SICK));
                    d.state = dead;
                    d.speed = 0;
                    d.health = 0;
                    self.plans[id].route.clear();
                },
                else => unreachable,
            }
        }
        k.dinoDue(dt, tick, .{ 0, 0, 0 }, .{ 0, 0, -1 }, 0, false);
    }

    pub fn stand(self: *DinoBatch, id: usize) void {
        self.kernel.dinoGo(self.kernel.dinoRow(id), 0, 0, 0, 0, 0, 0);
    }

    /// Stand, and turn to `heading` at the walker's own pace.
    pub fn face(self: *DinoBatch, id: usize, heading: f64) void {
        self.kernel.dinoGo(self.kernel.dinoRow(id), 0, heading, 0, 0, 0, an.GO.GO_FACE);
    }

    pub fn go(self: *DinoBatch, id: usize, flags: u32) void {
        const route = &self.plans[id].route;
        if (route.empty()) return self.stand(id);
        const first = route.get(0);
        const second = if (route.left() > 1) route.get(1) else first;
        self.kernel.dinoGo(self.kernel.dinoRow(id), @floatFromInt(route.left()), first.x, first.z, second.x, second.z, @floatFromInt(flags));
    }

    /// The reference run only. Each due animal keeps its current route and
    /// pace. Consume waypoints after every walker has finished its stride.
    pub fn walkRoutes(self: *DinoBatch, dt: f64) !usize {
        const k = self.kernel;
        const due = k.d_due.slice();
        for (0..due.len / 2) |i| {
            const id: usize = @intFromFloat(due[i * 2]);
            const d = k.dinoRow(id);
            if (!d.has(sp.DEAD | sp.CARRIED) and d.state != an.DS.DS_SLEEP) self.go(id, @intFromFloat(d.go));
        }
        return self.finishMove(dt);
    }

    /// Preserve d_events for reactions such as refusing a blocked goal.
    pub fn finishMove(self: *DinoBatch, dt: f64) !usize {
        const k = self.kernel;
        k.dinoMove(dt);
        const moves = k.d_events.slice();
        var advanced: usize = 0;
        for (0..moves.len / 2) |i| {
            const id: usize = @intCast(moves[i * 2]);
            const code = moves[i * 2 + 1];
            const pops: usize = @intCast(code & an.DE.DE_POPS);
            const route = &self.plans[id].route;
            if (pops > route.left()) return error.InvalidDinoRoute;
            route.pop(pops);
            if (code & an.DE.DE_BLOCKED != 0) route.clear();
            advanced += pops;
        }
        return advanced;
    }
};

pub const Report = struct {
    ticks: usize,
    rows: usize,
    feeders: usize,
    moved: usize = 0, // animals that moved on the first step
    advanced: usize = 0,
    needs: usize = 0,
    due: usize = 0,
    events: usize = 0,
    turning: usize = 0, // active turns at the five checkpoints
    bit_differences: usize = 0,
};

fn checkWords(in: *Reader, tick: usize, stream: []const u8, actual: []const u32) !void {
    if (try in.takeInt(u32, .little) != actual.len) return error.DinoEventCountMismatch;
    for (actual, 0..) |got, index| {
        const want = try in.takeInt(u32, .little);
        if (got == want) continue;
        if (!@import("builtin").is_test)
            std.debug.print("dino tick={d} {s} word={d} expected={d} got={d}\n", .{ tick, stream, index, want, got });
        return error.DinoEventMismatch;
    }
}

/// Reproduce the detached game batch. Check the exact order and time of
/// each event, then all physical fields and route cursors at checkpoints.
pub fn verify(section: []const u8, start_tick: u64) !Report {
    var in = Reader.fixed(section);
    var batch = try DinoBatch.readState(&in, .reference);
    defer batch.deinit();
    const k = batch.kernel;
    // The reference replays only the dinosaurs. Leave their captured
    // target numbers untouched, as in the detached game kernel.
    for (k.s_live, 0..) |live, id| {
        if (live != 0) k.stock.remove(id);
    }
    var report: Report = .{ .ticks = ticks, .rows = k.dinos.used, .feeders = batch.feeders.len };
    for (1..ticks + 1) |tick| {
        batch.begin(try std.math.add(u64, start_tick, tick), tick_s);
        try checkWords(&in, tick, "needs", @ptrCast(k.d_events.slice()));
        try checkWords(&in, tick, "due", @ptrCast(k.d_due.slice()));
        report.needs += k.d_events.len / 2;
        report.due += k.d_due.len / 2;
        report.advanced += try batch.walkRoutes(tick_s);
        try checkWords(&in, tick, "move", @ptrCast(k.d_events.slice()));
        report.events += k.d_events.len / 2;
        if (!checkpoint(tick)) continue;
        for (k.d_live, 0..) |live, id| {
            if (live == 0) continue;
            const d = k.dinoRow(id);
            if (try in.takeInt(u32, .little) != batch.plans[id].route.left()) return error.DinoCursorMismatch;
            const active = k.footwork.items[id].active();
            if (try in.takeInt(u32, .little) != @intFromBool(active)) return error.DinoTurnMismatch;
            if (active) report.turning += 1;
            if (tick == 1 and (d.x != d.px or d.z != d.pz)) report.moved += 1;
            var expected: [an.DINO_W]f64 = undefined;
            try in.readSliceEndian(f64, &expected, .little);
            const row: *const [an.DINO_W]f64 = @ptrCast(d);
            for (row, expected, 0..) |got, want, field| {
                if (@as(u64, @bitCast(got)) == @as(u64, @bitCast(want))) continue;
                report.bit_differences += 1;
                if (@abs(got - want) / @max(1, @abs(want)) < 1e-9) continue;
                if (!@import("builtin").is_test)
                    std.debug.print("dino tick={d} id={d} field={s} expected={d} got={d}\n", .{ tick, id, std.meta.fieldNames(an.Dino)[field], want, got });
                return error.DinoRowMismatch;
            }
        }
    }
    if (in.bufferedLen() != 0) return error.InvalidDinoLength;
    return report;
}

test {
    _ = @import("dino_test.zig");
}
