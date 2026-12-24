//! Animal rows and the movement, sensing and needs kernels over them.
//! Each row holds position, heading, needs and current activity. The shared
//! world owns this table and its spatial index. Game systems read the sensed
//! records and decide herd destinations, hunts and breeding.
//! Keep decisions in game code and per-row work in these batch functions.
const std = @import("std");
const gd = @import("storage.zig").host;
const rows = @import("rows.zig");
const rng = @import("rng.zig");
const tm = @import("timers.zig");
const breath = @import("breath.zig");
const tiredness = @import("tiredness.zig");
const sp = @import("spatial.zig");
const senses = @import("senses.zig");
const world = @import("world.zig");
const map_zig = @import("map.zig");
const body_route = @import("body_route.zig");
pub const spacing = @import("body_spacing.zig");
const jobs = @import("jobs.zig");
const List = sp.List;

const PI: f64 = std.math.pi;
const TAU: f64 = 2.0 * std.math.pi;
/// How dinosaurs move a tick, for `park run --stats` (GAIT): ticks walking
/// nose first, at an angle, sideways or backing, turning on the spot, and
/// the turning maneuvers that start by backing away.
/// The browser build is wasm32, which has no 64-bit atomics.
const Count = if (@sizeOf(usize) >= 8) u64 else u32;

pub const gait = struct {
    pub var forward = std.atomic.Value(Count).init(0);
    pub var angled = std.atomic.Value(Count).init(0);
    pub var sideways = std.atomic.Value(Count).init(0);
    pub var backing = std.atomic.Value(Count).init(0);
    pub var spinning = std.atomic.Value(Count).init(0);
    pub var retreats = std.atomic.Value(Count).init(0);
    pub var planned = std.atomic.Value(Count).init(0); // of those not nose first, ticks in a body maneuver
    /// How smoothly they turn, for the SWAY line: ticks on their feet,
    /// ticks the turn swaps sides, ticks the nose swings sideways faster
    /// than `WHIP` m/s, ticks turning on the spot that fast, and the sums of
    /// the nose's sideways speed (mm/s) and of the change in turn rate
    /// (mrad/s a second).
    pub var ticks = std.atomic.Value(Count).init(0);
    pub var flips = std.atomic.Value(Count).init(0);
    pub var whips = std.atomic.Value(Count).init(0);
    pub var pivots = std.atomic.Value(Count).init(0);
    pub var nose_sum = std.atomic.Value(Count).init(0);
    pub var jerk_sum = std.atomic.Value(Count).init(0);
    pub const WHIP: f64 = 2.5;
    fn sway(h0: f64, was: f64, d: *const Dino, dt: f64, len: f64) void {
        const rate = wrapPi(d.heading - h0) / dt;
        const nose = @abs(rate) * @max(d.head_front, 1.0);
        _ = ticks.fetchAdd(1, .monotonic);
        if (rate * was < 0.0 and @abs(rate) > 0.05 and @abs(was) > 0.05) _ = flips.fetchAdd(1, .monotonic);
        if (nose > WHIP) {
            _ = whips.fetchAdd(1, .monotonic);
            if (len < 0.3 * dt) _ = pivots.fetchAdd(1, .monotonic);
        }
        _ = nose_sum.fetchAdd(@intFromFloat(@min(nose * 1000.0, 1.0e9)), .monotonic);
        _ = jerk_sum.fetchAdd(@intFromFloat(@min(@abs(rate - was) / dt * 1000.0, 1.0e9)), .monotonic);
    }
    fn note(x0: f64, z0: f64, h0: f64, was: f64, d: *const Dino, dt: f64, plan: bool) void {
        const dx = d.x - x0;
        const dz = d.z - z0;
        const len = @sqrt(dx * dx + dz * dz);
        if (dt > 0.0) sway(h0, was, d, dt, len);
        if (len < 0.05 * dt) {
            if (@abs(wrapPi(d.heading - h0)) > 0.02 * dt * 15.0) _ = spinning.fetchAdd(1, .monotonic);
            return;
        }
        const h = h0 + wrapPi(d.heading - h0) * 0.5;
        const c = (@sin(h) * dx + @cos(h) * dz) / len;
        const which = if (c >= 0.9) &forward else if (c >= 0.4) &angled else if (c >= -0.4) &sideways else &backing;
        _ = which.fetchAdd(1, .monotonic);
        if (c < 0.4 and plan) _ = planned.fetchAdd(1, .monotonic);
    }
};

// Scalar math for the motion kernels.

inline fn clamp(v: f64, lo: f64, hi: f64) f64 {
    return @max(lo, @min(hi, v));
}
inline fn lerp(a: f64, b: f64, t: f64) f64 {
    return a + (b - a) * t;
}
pub inline fn moveToward(from: f64, to: f64, by: f64) f64 {
    if (@abs(to - from) <= by) return to;
    return if (to > from) from + by else from - by;
}
/// wrapf(v, -PI, PI).
inline fn wrapPi(v: f64) f64 {
    const r = v - TAU * @floor((v + PI) / TAU);
    return if (r >= PI) -PI else r;
}
inline fn lerpAngle(from: f64, to: f64, weight: f64) f64 {
    const difference = @rem(to - from, TAU);
    return from + (@rem(2.0 * difference, TAU) - difference) * weight;
}
inline fn bits(v: f64) u32 {
    return @intFromFloat(v);
}
pub inline fn hyp(x: f64, z: f64) f64 {
    return @sqrt(x * x + z * z);
}

// --- Names the script checks its own against --------------------------------

/// The fields of a row struct, upper case with `prefix`, joined by commas.
pub fn fieldNames(comptime T: type, comptime prefix: []const u8) []const u8 {
    comptime {
        @setEvalBranchQuota(200000);
        var text: []const u8 = "";
        for (std.meta.fieldNames(T), 0..) |n, i| {
            if (i > 0) text = text ++ ",";
            var up: [n.len]u8 = undefined;
            for (n, 0..) |ch, k| up[k] = std.ascii.toUpper(ch);
            const fixed = up;
            text = text ++ prefix ++ &fixed;
        }
        return text;
    }
}
/// The whole-number constants of a namespace as `NAME=value`, joined by commas.
pub fn pairs(comptime T: type) []const u8 {
    comptime {
        @setEvalBranchQuota(200000);
        var text: []const u8 = "";
        for (std.meta.declarations(T), 0..) |d, i| {
            if (i > 0) text = text ++ ",";
            text = text ++ std.fmt.comptimePrint("{s}={d}", .{ d, @as(i64, @field(T, d)) });
        }
        return text;
    }
}

// --- Rows ---------------------------------------------------------------------

/// A goat's or a pig's row. Every field is a 64-bit number, in this order
/// (the script's `Animals.S_...`).
pub const Stock = extern struct {
    x: f64, // where it is: the truth during a tick
    y: f64,
    z: f64,
    px: f64, // where it was when the tick began (drawn between the two)
    py: f64,
    pz: f64,
    heading: f64,
    pheading: f64,
    speed: f64,
    phase: f64, // its gait
    kind: f64, // spatial.GOAT or spatial.PIG
    number: f64,
    flags: f64, // SF
    state: f64, // ST
    age: f64, // days in the park
    life: f64, // days it will live
    growth: f64, // 0 newborn .. 1 adult
    health: f64,
    hunger: f64,
    thirst: f64,
    mud: f64,
    region: f64, // as it last looked
    band: f64, // its herd (0: none yet)
    mother: f64, // her row, -1 none
    herd: f64, // itself and those of its herd in sight
    center_x: f64, // the middle of them (SF_CENTER)
    center_z: f64,
    anchor_x: f64, // the ground its herd grazes (SF_ANCHOR)
    anchor_z: f64,
    goal_x: f64, // where it is going (SF_GOAL)
    goal_z: f64,
    threat_x: f64, // what it runs from (SF_THREAT)
    threat_z: f64,
    scare_t: f64,
    hops: f64, // how many animals the alarm passed through
    stuck: f64,
    side: f64, // the way around a fence it is trying, 1 or -1
    think: f64, // game-seconds to its next decision
    company: f64, // how much further it sees with a plant-eating dinosaur near
    bolter_x: f64, // where a dinosaur bolting close by runs from (SF_BOLTER)
    bolter_z: f64,
    head: f64, // as drawn: 0 up .. 1 down
    lie: f64, // as drawn: 0 standing .. 1 lying

    pub inline fn has(self: *const Stock, bit: u32) bool {
        return bits(self.flags) & bit != 0;
    }
    pub inline fn put(self: *Stock, bit: u32, on: bool) void {
        const f = bits(self.flags);
        self.flags = @floatFromInt(if (on) f | bit else f & ~bit);
    }
};
/// The share of its pace a sick animal keeps.
const SICK_PACE: f64 = 0.6;
/// `Animals.stock_fit`.
pub const Fit = struct {
    lame: f64 = 0,
    drain: f64 = 1, // how fast an empty stomach takes its health
    most: f64 = 1, // the most health its wounds allow
    sick: bool = false,
};
pub const STOCK_W: usize = @sizeOf(Stock) / @sizeOf(f64);

pub fn defaultStock() Stock {
    var a = std.mem.zeroes(Stock);
    a.mother = -1.0;
    a.region = -2.0;
    a.health = 1.0;
    a.growth = 1.0;
    a.company = 1.0;
    a.side = 1.0;
    a.herd = 1.0;
    a.kind = @floatFromInt(sp.GOAT);
    return a;
}

/// A dinosaur's row (the script's `Animals.D_...`). Its `flags` are the
/// spatial index's bits (spatial.zig: DEAD, CARNIVORE, HUNTING, ...).
pub const Dino = extern struct {
    x: f64,
    y: f64,
    z: f64,
    px: f64,
    py: f64,
    pz: f64,
    heading: f64,
    pheading: f64,
    speed: f64,
    turn: f64,
    flags: f64,
    state: f64, // Dinosaur.State
    number: f64,
    growth: f64,
    girth: f64,
    walk: f64, // its walking speed
    target: f64, // the row of the goat or pig it hunts (AFTER_STOCK), else -1
    run: f64, // its running speed, with its own pace
    hunger: f64,
    thirst: f64,
    health: f64,
    age: f64, // days
    life: f64, // days it lives
    beaten: f64, // days a beaten male keeps his head down
    fight_cool: f64,
    hunt_rest: f64,
    raid_rest: f64,
    prowl_t: f64,
    shun_t: f64,
    struck_t: f64, // game-seconds since a defender last struck it
    lame: f64,
    stagger: f64,
    meal: f64, // days a full stomach lasts
    thirst_rate: f64, // thirst a game-second, awake
    grow: f64, // days from hatchling to grown
    starve: f64, // game-seconds an empty stomach takes to kill in a reserve
    armed: f64, // 1: its species stands its ground (GUARD once grown)
    dflags: f64, // `DF`
    shy_x: f64, // which way it gives ground to those it is about to walk into
    shy_z: f64,
    shy_t: f64,
    // The way it walks, as its script last handed it over (`dinoGo`).
    route_n: f64, // waypoints left, 0: none
    w0x: f64,
    w0z: f64,
    w1x: f64,
    w1z: f64,
    wn: f64, // how many of those two are still ahead
    go: f64, // `GO`
    skip: f64, // the row of the dinosaur it is making for, or -1
    lease: f64, // ticks of walking left before its script must say again
    stag: f64, // 1: a reserve animal on the third-tick schedule (not busy)
    owed: f64, // game time since its script last stepped it
    shown: f64, // its growth when its model was last sized
    lod: f64, // how closely it is watched (Dinosaur._watch_level), as of the last frame
    pose_owed: f64,
    away: f64, // 1: its node is drawn away from where it stands
    // Its body against the fences, meters at its size (map.zig `Shape`,
    // Dinosaur.body): its trunk and legs; its neck and head from the neck's
    // joint `neck_at` ahead of its middle to its nose; its tail from the
    // tail's joint `tail_at` behind its middle to the tip; each as wide as it
    // reaches to the side. Neck and tail bend at their joints, up to BODY_BEND.
    // With `trunk_front` 0 only its middle is kept from fences, cell by cell.
    trunk_front: f64,
    trunk_back: f64,
    trunk_half: f64,
    head_front: f64,
    head_half: f64,
    tail_back: f64,
    tail_half: f64,
    neck_at: f64,
    tail_at: f64,
    // How far its neck and tail are turned at their joints now, radians
    // (map.zig `bodyStep` keeps them clear of the fences; the drawing
    // starts from them, Dinosaur._drawn_bend).
    neck_bend: f64,
    tail_bend: f64,
    free_t: f64, // seconds before it looks again for a place clear of the fences (freeBody)
    fence_seen: f64, // 1 + the fence edges within its reach at its last step; 0 not yet looked (Dinosaur._drawn_bend)
    // Game-seconds held, nearest distance to its waypoint and origin of
    // this hold. Not saved. A new waypoint at the same spot does not clear it.
    held: f64,
    best: f64,
    ox: f64,
    oz: f64,

    pub inline fn has(self: *const Dino, bit: u32) bool {
        return bits(self.flags) & bit != 0;
    }
};
pub const DINO_W: usize = @sizeOf(Dino) / @sizeOf(f64);

/// A newly allocated dinosaur has the same nonzero defaults in either host.
pub fn defaultDino() Dino {
    var d = std.mem.zeroes(Dino);
    d.target = -1.0;
    d.skip = -1.0;
    d.growth = 1.0;
    d.shown = 1.0;
    d.health = 1.0;
    d.life = 1.0e9;
    d.meal = 1.0;
    d.grow = 1.0;
    d.starve = 90.0;
    d.walk = 1.0;
    d.run = 1.0;
    d.girth = 1.0;
    d.struck_t = 100.0;
    return d;
}

/// By dinosaur row, like footwork. These are the exhibit's running
/// observations, separate from the physical row (and its movement checksum).
/// Only the main thread writes them, in the order guests finish thinking.
pub const Watch = struct {
    total: [3]f64 = .{ 0, 0, 0 }, // raw, clear, show
    cells: [8]map_zig.Cell = @splat(map_zig.NO_CELL),
    used: usize = 0,

    pub fn note(self: *Watch, c: map_zig.Cell) void {
        if (self.used != 0) {
            const last = self.cells[self.used - 1];
            if (@abs(last.x - c.x) + @abs(last.z - c.z) < 3) return;
        }
        for (self.cells[0..self.used], 0..) |cell, i| {
            if (cell.eql(c)) {
                self.remove(i);
                break;
            }
        }
        if (self.used == self.cells.len) self.remove(0);
        self.cells[self.used] = c;
        self.used += 1;
    }

    fn remove(self: *Watch, i: usize) void {
        self.used -= 1;
        std.mem.copyForwards(map_zig.Cell, self.cells[i..self.used], self.cells[i + 1 .. self.used + 1]);
    }
};

/// A dinosaur's `dflags`.
pub const DF = struct {
    pub const DF_SICK = 1;
    pub const DF_CONTROLLED = 2;
    /// Too tired to run (`game/dinosaurs/rest.zig`).
    pub const DF_WINDED = 4;
    /// Out of stamina: it can run, but not sprint or take off.
    pub const DF_BLOWN = 8;
    /// The player asks it to sprint.
    pub const DF_SPRINT = 16;
};
/// How it walks its way (`go`).
/// How much faster a played dinosaur's run is than its own (Matt, 2026-12-20:
/// "slightly faster").
pub const PLAYED_RUN: f64 = 1.15;
/// How much faster a sprint is than a run, for every dinosaur. It uses up
/// stamina (Matt, 2026-12-22).
pub const SPRINT: f64 = 1.4;

pub const GO = struct {
    pub const GO_RUN = 1;
    pub const GO_STALK = 2; // at a stalk: slower
    pub const GO_SPRINT = 4; // with GO_RUN: all out while its stamina lasts
    pub const GO_FACE = 8; // stands and turns to the heading in `w0x`, no way to walk
};
/// `Dinosaur.State`, as far as the kernels tell them apart.
pub const DS = struct {
    pub const DS_IDLE = 0;
    pub const DS_EAT = 3;
    pub const DS_TO_FOOD = 2;
    pub const DS_TO_WATER = 4;
    pub const DS_HUNT = 6;
    pub const DS_FLEE = 7;
    pub const DS_RAMPAGE = 8;
    pub const DS_SLEEP = 9;
    pub const DS_DOZE = 12;
    pub const DS_WATCH = 13;
    pub const DS_GREET = 15;
    pub const DS_SWIM = 19;
    pub const DS_RETURN_BANK = 21;
    pub const DS_FIGHT = 23;
    pub const DS_AMBUSH = 24;
    pub const DS_DEFEND = 25;
    pub const DS_PLAY = 28;
    pub const DS_BASK = 30;
};
/// What `dinoNeeds` and `dinoMove` answer for a row.
pub const DE = struct {
    pub const DE_GREW = 1; // its model wants sizing
    pub const DE_END = 2; // its health or its days have run out
    pub const DE_POPS = 3; // the low two bits of a move's answer: waypoints reached
    pub const DE_BLOCKED = 16; // it met something it may not walk through: the way is off
};

/// A goat's or pig's `flags`.
pub const SF = struct {
    pub const SF_DEAD = 1;
    pub const SF_HEAD_DOWN = 2;
    pub const SF_GOAL = 4;
    pub const SF_TROT = 8;
    pub const SF_PLANNED = 16; // a way round has been looked for, for this goal
    pub const SF_RUSHING = 32; // running at a rival in a bout
    pub const SF_THREAT = 64;
    pub const SF_CENTER = 128;
    pub const SF_ANCHOR = 256;
    pub const SF_BOLTER = 512;
    pub const SF_GONE = 1024; // let go this tick: counts for nothing
    pub const SF_MALE = 2048;
    pub const SF_CONTROLLED = 4096;
    /// Out of stamina: it can run, but not sprint (`breath.zig`).
    pub const SF_BLOWN = 8192;
    /// The player asks it to sprint.
    pub const SF_SPRINT = 16384;
    /// Too tired to run until it has slept (`tiredness.zig`).
    pub const SF_WINDED = 32768;
};

/// What a goat or a pig is doing (`Stock.state`, by name in the script).
pub const ST = struct {
    pub const ST_GRAZE = 0;
    pub const ST_MOVE = 1;
    pub const ST_FOLLOW = 2;
    pub const ST_REJOIN = 3;
    pub const ST_FLEE = 4;
    pub const ST_REST = 5;
    pub const ST_WATER = 6;
    pub const ST_DRINK = 7;
    pub const ST_FORAGE = 8;
    pub const ST_SCAVENGE = 9;
    pub const ST_WATCH = 10;
    pub const ST_WALLOW = 11;
    pub const ST_BUTT = 12;
    pub const ST_DEFEND = 13;
    pub const ST_WARY = 14;
    pub const ST_ASIDE = 15;
    pub const ST_SHELTER = 16;
    pub const ST_SHADE = 17;
    pub const ST_SHY = 18;
    pub const ST_CURIOUS = 19;
    pub const ST_TRAFFIC = 20;
};

/// What `stockSense` tells the script about an animal due a decision: one
/// record of these numbers each.
pub const Rec = enum(usize) {
    R_ROW,
    R_FLAGS, // RF
    R_T, // game-seconds since its last decision
    R_STATE,
    R_AGE,
    R_GROWTH,
    R_HEALTH,
    R_HUNGER,
    R_THIRST,
    R_REGION,
    R_HERD,
    R_CENTER_X,
    R_CENTER_Z,
    R_FROM_HERD, // meters from the middle of its herd
    R_FROM_ANCHOR, // and from the ground the herd grazes
    R_ANCHOR_X,
    R_ANCHOR_Z,
    R_GOAL_X,
    R_GOAL_Z,
    R_LEAD, // the row of the herd's oldest in sight (its own if it is that)
    R_FIRST, // the row of one herd mate in sight, -1 none
    R_HUNTER, // the dinosaur row of a hunter it may stand up to (RF_HUNTER)
    R_HUNTER_X,
    R_HUNTER_Z,
    R_SCARE, // its fright, after what it saw and heard
    R_X,
    R_Z,
};
pub const REC_W: usize = std.meta.fieldNames(Rec).len;
inline fn ri(comptime f: Rec) usize {
    return @backingInt(f);
}

/// A record's `R_FLAGS`.
pub const RF = struct {
    pub const RF_OFF_MAP = 1; // it stands where nothing can: the script removes it
    pub const RF_OLD = 2; // it has lived its days
    pub const RF_DIED = 4; // of hunger or thirst
    pub const RF_DIED_THIRST = 8;
    pub const RF_GROWING = 16;
    pub const RF_MATES = 32; // an adult of the other sex in its herd
    pub const RF_KIN_FULL = 64; // as many herd mates in sight as it takes account of
    pub const RF_BY_WATER = 128;
    pub const RF_HUNTER = 256; // a hunter in sight that it may stand up to: the script decides
    pub const RF_GOAL = 512;
    pub const RF_ADULT = 1024;
    pub const RF_SUCKLED = 2048; // its mother lives
    pub const RF_CROWDED = 4096; // another of its kind within make-room distance
    pub const RF_DINO_NEAR = 8192; // a dinosaur near enough to keep clear of
    pub const RF_PEOPLE = 16384; // the owner on foot within its reach
    pub const RF_VEHICLE = 32768; // a moving vehicle close by
    pub const RF_WATCHED = 65536; // one of its herd is on watch
    pub const RF_HEAD_DOWN = 131072;
    pub const RF_LEAD = 262144; // it is the oldest of its herd in sight
    pub const RF_UNEASY = 524288; // it half notices a hunter, at R_HUNTER_X and R_HUNTER_Z
    pub const RF_CALM = 1048576; // and that one is not hunting
};

/// A stomach holds this much more than it takes to be full, so an animal
/// that has eaten or drunk its fill stays full for a while (Matt,
/// 2026-12-22). A share of the whole span from filled to empty.
pub const spare = 0.15;

/// Hunger or thirst as the animal feels it and the player sees it: 0 full,
/// 1 empty. The stored figure runs on evenly beneath, so a day's food is
/// still a day's food.
pub fn felt(need: f64) f64 {
    return @max(0, (need - spare) / (1 - spare));
}

/// How much danger still counts for an animal this thirsty and hungry (as
/// stored, not as felt): 1 while it can wait, 0 once it takes any risk.
/// Thirst kills sooner than hunger, so it makes bold earlier.
pub fn care(thirst: f64, hunger: f64) f64 {
    return std.math.clamp(@min((0.9 - thirst) / 0.4, (1 - hunger) / 0.4), 0, 1);
}

/// Danger round (x, z): the spot itself counts as `cost` meters farther away
/// than it is, less toward the edge of `reach`.
pub const Danger = struct {
    x: f64,
    z: f64,
    reach: f64,
    cost: f64,

    pub fn at(self: *const Danger, x: f64, z: f64) f64 {
        return self.cost * @max(0, 1 - hyp(self.x - x, self.z - z) / self.reach);
    }
};

/// What an action call answers (`keepClear`, `makeRoom`, `rejoin`).
pub const ACT = struct {
    pub const ACT_NONE = 0;
    pub const ACT_BOLT = 1; // keepClear: it bolted
    pub const ACT_WARY = 2; // keepClear: it keeps its distance from a carnivore
    pub const ACT_ASIDE = 3; // keepClear: it makes way
    pub const ACT_MOVED = 4; // makeRoom, rejoin: it set out
    pub const ACT_STAYED = 5; // makeRoom, rejoin: it took the state but found no way
    pub const ACT_MASK = 15;
    pub const ACT_PLAN = 16; // the straight line is shut: the script plans the way round
    pub const ACT_SHIFT = 8; // the dinosaur's row, above these bits
};

/// The script's constants the kernels use, by name: `Script_NAME`. The script
/// hands each over from its own constant of that name, so nothing is written
/// twice.
pub const Tune = extern struct {
    Game_DAY_LENGTH: f64 = 480.0,
    Stock_YOUNG_SIZE: f64 = 0,
    Stock_HUNGER_DAYS: f64 = 1,
    Stock_THIRST_DAYS: f64 = 1,
    Stock_MEAL_DAYS: f64 = 1,
    Stock_DRINK_TIME: f64 = 1,
    Stock_STARVE_DAYS: f64 = 1,
    Stock_PARCH_DAYS: f64 = 1,
    Stock_HEAL_DAYS: f64 = 1,
    Stock_WATER_REACH: f64 = 0,
    Stock_SENSE: f64 = 0,
    Stock_HERD_SEEN: f64 = 0,
    Stock_ROUTE_MOST: f64 = 0,
    Stock_RELAY_REACH: f64 = 0,
    Stock_RELAY_HOPS: f64 = 0,
    Stock_WARY: f64 = 0,
    Stock_BOLT_REACH: f64 = 0,
    Stock_COMPANY_REACH: f64 = 0,
    Stock_COMPANY_SIGHT: f64 = 1,
    Stock_BOLT_WITH: f64 = 0,
    Stock_CURIOUS_LOOK: f64 = 0,
    Stock_WILD_WARY: f64 = 0,
    Stock_TRAFFIC: f64 = 0,
    Dinosaur_STALK_SEEN: f64 = 1,
    Livestock_REGROW_DAYS: f64 = 12,
    Livestock_PATCH: f64 = 4,
    Dinosaur_NIGHT_SIGHT: f64 = 1,
    Dinosaur_NIGHT_BURN: f64 = 1,
    Dinosaur_DESPERATE: f64 = 1,
    Dinosaur_DESPERATE_REST: f64 = 1,
    Dinosaur_LAME_HEAL: f64 = 0,
    Dinosaur_LAME_SLOW: f64 = 0,
    Dinosaur_STAGGER_SLOW: f64 = 0,
    Dinosaur_STALK_PACE: f64 = 1,
    Dinosaur_QUICK_LEAST: f64 = 1,
    Dinosaur_QUICK_MOST: f64 = 5,
    Dinosaur_BRAKE: f64 = 1.6,
    Dinosaur_STRIDE: f64 = 0.9,
    Dinosaur_STEER: f64 = 0.45,
    Dinosaur_POSE_NEAR: f64 = 70,
    Dinosaur_POSE_FULL: f64 = 160,
};
pub const TUNE_N: usize = @sizeOf(Tune) / @sizeOf(f64);

/// What the kernels know of a kind of livestock (`Stock.KINDS`), by name.
pub const StockKind = extern struct {
    walk: f64 = 1,
    run: f64 = 1,
    mature: f64 = 1,
    alarm: f64 = 0,
    eat: f64 = 1,
    tusks: f64 = 0,
};

/// What a kind of livestock is like beside the figures a save holds:
/// `senses.Keen` on top of `StockKind.alarm`, and how a herd of it bolts.
const Nature = struct {
    sight: f64 = 1,
    nose: f64 = 1,
    ears: f64 = 1,
    /// Bolting, how far each leans toward the middle of the herd. At 0 each
    /// runs its own way from the hunter and the herd fans out.
    bunch: f64 = 0.7,
    /// How it turns (`Animals.tipCap`): the most it ever may, radians a
    /// second, and how far a grown one reaches from its hips to its nose,
    /// meters.
    agility: f64 = 6.5,
    reach: f64 = 0.95,
    /// How much faster its sprint is than its run. `SPRINT` for a dinosaur.
    sprint: f64 = SPRINT,
    /// How much longer than `Stock_THIRST_DAYS` it lasts between drinks.
    dry: f64 = 1,
    /// Where it is safe from what it can't outrun.
    refuge: Refuge = .wood,
};
/// Rough ground a small animal knows its way through and a big hunter
/// doesn't.
pub const Refuge = enum { crag, wood };
const nature: [sp.KINDS]Nature = blk: {
    var of: [sp.KINDS]Nature = @splat(.{});
    of[sp.GOAT] = .{ .sight = 1.2, .nose = 0.8, .ears = 1.25, .bunch = 0, .agility = 8, .reach = 0.75, .sprint = 1.7, .dry = 2, .refuge = .crag };
    of[sp.PIG] = .{ .nose = 1.5, .agility = 6.5, .reach = 0.95, .sprint = 2.4, .dry = 4.0 / 3.0 };
    break :blk of;
};
pub const KIND_N: usize = @sizeOf(StockKind) / @sizeOf(f64);

/// The moment's conditions, set by the script each tick.
pub const Env = struct {
    dark: bool = false,
    reserve: bool = false,
    player_on: bool = false, // the owner on foot where animals can reach
    player_x: f64 = 0,
    player_z: f64 = 0,
    wind: senses.Wind = .{},
};

// --- The ground -----------------------------------------------------------------

/// The ground the animals walk on: the world's map (map.zig, always
/// current), asked in the terms the animal code uses. A cell is two `i32`.
pub const Ground = struct {
    m: *map_zig.Map,
    /// The water the animal it is asked for can cross (map.zig `Wet`). None
    /// unless `crossing` says: dry ground only.
    wet: map_zig.Wet = .{},

    /// The same ground for an animal that can cross the water `wet`.
    pub inline fn crossing(self: Ground, wet: map_zig.Wet) Ground {
        return .{ .m = self.m, .wet = wet };
    }
    /// ParkMap.may_step, with the water it can cross open (`Map.wetStep`).
    pub inline fn mayStep(self: Ground, ax: i64, az: i64, bx: i64, bz: i64) bool {
        return self.m.wetStep(self.wet, ax, az, bx, bz);
    }
    /// Where its feet are: `roadY`, or for a swimmer in water deeper than it
    /// stands in, its body held `Wet.float` below the surface.
    pub inline fn standY(self: Ground, x: f64, z: f64) f64 {
        const y = self.m.roadY(x, z);
        if (!self.wet.swims or !self.m.isWater(self.cellOf(x), self.cellOf(z))) return y;
        return @max(y - self.wet.sag, self.m.waterY(x, z) - self.wet.float);
    }

    pub inline fn now() Ground {
        return .{ .m = &world.get().map };
    }
    /// Cells a side.
    pub inline fn n(self: Ground) i32 {
        return @intCast(@min(self.m.n, 1 << 20));
    }
    pub inline fn cell(self: Ground) f64 {
        return self.m.cellSize();
    }
    pub inline fn cellOf(self: Ground, v: f64) i32 {
        const c = @floor(v / self.m.cellSize());
        if (!(c > -1.0e6 and c < 1.0e6)) return -1;
        return @intFromFloat(c);
    }
    pub inline fn center(self: Ground, c: i32) f64 {
        return (@as(f64, @floatFromInt(c)) + 0.5) * self.m.cellSize();
    }
    pub inline fn inBounds(self: Ground, cx: i32, cz: i32) bool {
        return self.m.inBounds(cx, cz);
    }
    /// ParkMap.region_of: -1 off the map and where nothing can stand.
    pub inline fn regionAt(self: Ground, cx: i32, cz: i32) i32 {
        return self.m.regionOf(cx, cz);
    }
    pub inline fn regionOf(self: Ground, x: f64, z: f64) i32 {
        return self.m.regionOf(self.cellOf(x), self.cellOf(z));
    }
    /// ParkMap.is_walkable.
    pub inline fn walkable(self: Ground, cx: i32, cz: i32) bool {
        return self.m.isWalkable(cx, cz);
    }
    pub inline fn isExhibit(self: Ground, r: i32) bool {
        return r >= 0 and self.m.isExhibit(r);
    }
    /// ParkMap.can_step: neighbors only, a diagonal needs both ways round open.
    pub inline fn canStep(self: Ground, ax: i32, az: i32, bx: i32, bz: i32) bool {
        return self.m.canStep(ax, az, bx, bz);
    }
    /// The first open water it can drink from, in ParkMap.DIRS4 order.
    /// A dinosaur must fit facing that side of the cell, with a little
    /// room to turn its head either way. Use this both when choosing a
    /// bank and on arrival, so it faces the same edge it can drink at.
    pub fn drinkEdge(self: Ground, cx: i32, cz: i32, reserve: bool, body: []const map_zig.Shape) i64 {
        const m = self.m;
        const dirs = [4][2]i32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };
        const headings = [_]f64{ PI / 2, -PI / 2, 0, PI };
        var fences: map_zig.Fences = .{};
        if (body.len != 0) {
            var reach: f64 = 0;
            for (body) |b| reach = @max(reach, b.reach());
            m.gatherFences(self.center(cx), self.center(cz), self.center(cx), self.center(cz), reach, map_zig.BODY_ALL, &fences);
            if (fences.full) return -1;
        }
        for (dirs, headings) |d, h| {
            const qx = cx + d[0];
            const qz = cz + d[1];
            if (!m.inBounds(qx, qz) or !m.isWater(qx, qz) or m.bridgeAt(qx, qz) != 0 or
                m.fenceBetween(cx, cz, qx, qz) != map_zig.FENCE_NONE or (reserve and m.isSea(qx, qz))) continue;
            const i = @as(i64, qz) * @as(i64, self.n()) + qx;
            if (fences.n == 0) return i;
            for ([_]f64{ 0, 0.4, -0.4, 0.8, -0.8 }) |turn| {
                if (m.fitAmong(&fences, self.center(cx), self.center(cz), h + turn, body, null)) return i;
            }
        }
        return -1;
    }
    /// A grazer folding into a mud bath needs soft ground at the flank.
    /// A water cell next door can still be separated by a dry lip more
    /// than a meter high. Keep ordinary drinking and basking available.
    pub fn mudBank(self: Ground, x: f64, z: f64, water: i64) bool {
        if (water < 0) return false;
        const level = self.m.levelAt(@rem(water, self.m.n), @divTrunc(water, self.m.n));
        if (self.m.heightAt(x, z) - level > 0.38) return false;
        const target = self.m.cellCenter(@rem(water, self.m.n), @divTrunc(water, self.m.n));
        const reach = @min(1, 1 / @max(0.01, hyp(target.x - x, target.z - z)));
        const edge = self.m.heightAt(std.math.lerp(x, target.x, reach), std.math.lerp(z, target.z, reach));
        return edge - level <= 0.18;
    }

    /// Whether an animal can drink standing on the cell (`drinkEdge`).
    pub fn byWater(self: Ground, cx: i32, cz: i32, reserve: bool) bool {
        return self.drinkEdge(cx, cz, reserve, &.{}) >= 0;
    }
    /// Stock._fresh_bank: fresh water (not the sea, not under a bridge) beside the cell.
    pub fn freshBank(self: Ground, cx: i32, cz: i32) bool {
        const m = self.m;
        const dirs = [4][2]i32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };
        for (dirs) |d| {
            const qx = cx + d[0];
            const qz = cz + d[1];
            if (m.inBounds(qx, qz) and m.isWater(qx, qz) and m.bridgeAt(qx, qz) == 0 and !m.isSea(qx, qz)) return true;
        }
        return false;
    }
    /// Stock._clear: whether the straight line from a to b crosses no fence,
    /// water or building (only the water it can cross, `wet`).
    pub fn clear(self: Ground, ax: f64, az: f64, bx: f64, bz: f64) bool {
        var cx = self.cellOf(ax);
        var cz = self.cellOf(az);
        const steps: usize = @intFromFloat(@max(1.0, @ceil(@min(4.0e4, hyp(bx - ax, bz - az) / 0.5))));
        var i: usize = 1;
        while (i <= steps) : (i += 1) {
            const t = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(steps));
            const x1 = self.cellOf(ax + (bx - ax) * t);
            const z1 = self.cellOf(az + (bz - az) * t);
            if (x1 != cx or z1 != cz) {
                if (!self.m.wetCanStep(self.wet, cx, cz, x1, z1)) return false;
                cx = x1;
                cz = z1;
            }
        }
        return true;
    }
    /// ParkMap.road_y: the road itself under a footbridge, else a bridge deck or the ground.
    pub inline fn roadY(self: Ground, x: f64, z: f64) f64 {
        return self.m.roadY(x, z);
    }
    /// No grass grows here: paving, road or track.
    pub inline fn paved(self: Ground, cx: i32, cz: i32) bool {
        return self.m.flagsAt(cx, cz) & (map_zig.PATH | map_zig.ROAD | map_zig.TRACK) != 0;
    }
};

/// 0 for a small, light dinosaur that runs on over any ground, 1 for a big
/// one that has to weave between trunks and labors up and down a slope.
pub fn bulk(d: *const Dino) f64 {
    return clamp((d.girth - 0.55) / 0.6, 0.0, 1.0);
}

/// How much of its run a dinosaur keeps on the ground it is on. None of
/// them is as sure-footed on a crag as a goat.
fn footing(d: *const Dino, g: Ground) f64 {
    const heavy = bulk(d);
    const cx = g.cellOf(d.x);
    const cz = g.cellOf(d.z);
    if (g.m.isWater(cx, cz)) return 1;
    return 1.0 - @min(0.7, 1.5 * heavy * g.m.treeFraction(cx, cz, 2) + 0.6 * @max(heavy, 0.5) * g.m.grade(cx, cz, 1));
}

/// How much farther off prey counts as to a hunter that sees how hard it
/// would be to run down where it stands, on a crag or in a thicket.
pub fn trouble(d: *const Dino, x: f64, z: f64) f64 {
    if (bulk(d) < 0.3) return 1;
    const g = Ground.now();
    const cx = g.cellOf(x);
    const cz = g.cellOf(z);
    return if (g.m.grade(cx, cz, 1) >= 0.8 or g.m.treeFraction(cx, cz, 2) >= 0.2) 3 else 1;
}

/// A bolting goat or pig this near what it runs from, meters, runs straight
/// away and leaves its herd and its refuge for later.
const at_heels = 6.0;

/// How good a refuge a cell is for a goat or pig, 0 to 1.
pub fn haven(a: *const Stock, g: Ground, cx: i64, cz: i64) f64 {
    return switch (nature[@intFromFloat(a.kind)].refuge) {
        .crag => g.m.grade(cx, cz, 1),
        .wood => @min(1.0, 4.0 * g.m.treeFraction(cx, cz, 2)),
    };
}

/// The grass: what is left on each patch of `patch` cells square and when it
/// was last eaten (Livestock.pasture). It grows back in the rainy season only
/// (Matt, 2026-12-23).
pub const Pasture = struct {
    /// Under trees ferns, shoots and shaded grass grow back faster than open
    /// grass, three times as fast where a quarter of the cells have trees.
    const undergrowth = 8.0;

    side: usize = 0,
    patch: i32 = 4,
    left: []f32 = &.{},
    then: []f64 = &.{},
    /// Growth of leaves, fruit, trees and fish: faster in the rainy season,
    /// slower in the dry one.
    clock: f64 = 0.0,
    /// Growth of grass, what `then` is counted in: the seconds of daylit days
    /// that passed in rainy seasons.
    rain: f64 = 0.0,
    regrow: f64 = 5760.0, // game-seconds from bare to full

    pub fn deinit(self: *Pasture) void {
        if (self.left.len > 0) gd.allocator.free(self.left);
        if (self.then.len > 0) gd.allocator.free(self.then);
        self.* = .{};
    }
    /// For a map of `n` cells: every patch full if the size changed.
    pub fn fit(self: *Pasture, n: i32, patch: i32) void {
        const p = @max(1, patch);
        const side: usize = @intCast(@divTrunc(@max(0, n) + p - 1, p));
        if (side == self.side and p == self.patch) return;
        if (self.left.len > 0) gd.allocator.free(self.left);
        if (self.then.len > 0) gd.allocator.free(self.then);
        self.left = &.{};
        self.then = &.{};
        self.side = 0;
        self.patch = p;
        if (side == 0) return;
        self.left = gd.allocator.alloc(f32, side * side) catch &.{};
        self.then = gd.allocator.alloc(f64, side * side) catch &.{};
        if (self.left.len == 0 or self.then.len == 0) {
            if (self.left.len > 0) gd.allocator.free(self.left);
            if (self.then.len > 0) gd.allocator.free(self.then);
            self.left = &.{};
            self.then = &.{};
            return;
        }
        self.side = side;
        self.wipe();
    }
    pub fn wipe(self: *Pasture) void {
        @memset(self.left, 1.0);
        @memset(self.then, 0.0);
    }
    inline fn block(self: *const Pasture, cx: i32, cz: i32) ?usize {
        if (cx < 0 or cz < 0) return null;
        const bx: usize = @intCast(@divTrunc(cx, self.patch));
        const bz: usize = @intCast(@divTrunc(cz, self.patch));
        if (bx >= self.side or bz >= self.side) return null;
        return bz * self.side + bx;
    }
    /// Grass left on the patch a cell is in, 0..1: none on paving, road or track.
    pub fn at(self: *const Pasture, g: Ground, cx: i32, cz: i32) f64 {
        if (!g.inBounds(cx, cz) or g.paved(cx, cz)) return 0.0;
        const b = self.block(cx, cz) orelse return 1.0;
        return self.grown(g.m, b);
    }
    /// What is left on patch `b`, 0..1.
    pub fn grown(self: *const Pasture, m: *const map_zig.Map, b: usize) f64 {
        const bare: f64 = self.left[b];
        const open = (self.rain - self.then[b]) / self.regrow;
        if (bare + open >= 1.0 or open <= 0.0) return @min(1.0, bare + open);
        const half = @divTrunc(self.patch, 2);
        const cx = @as(i64, @intCast(b % self.side)) * self.patch + half;
        const cz = @as(i64, @intCast(b / self.side)) * self.patch + half;
        return @min(1.0, bare + open * (1.0 + undergrowth * m.treeFraction(cx, cz, half)));
    }
    /// An animal at the cell eats up to `want` of its patch: what it got.
    pub fn graze(self: *Pasture, g: Ground, cx: i32, cz: i32, want: f64) f64 {
        const have = self.at(g, cx, cz);
        const got = @min(have, want);
        if (got > 0.0) {
            if (self.block(cx, cz)) |b| {
                self.left[b] = @floatCast(have - got);
                self.then[b] = self.rain;
            }
        }
        return got;
    }
};

// --- Routes -------------------------------------------------------------------

/// A small number of moving vehicles can be checked directly. Large parks
/// index them by position once before an animal makes its decision. Parked
/// vehicles and aircraft never enter this list.
pub const Traffic = struct {
    const Lane = struct { x: f64, z: f64, fx: f64, fz: f64, half: f64 };
    pub const Aside = struct { x: f64, z: f64, vx: f64, vz: f64, distance: f64 };
    const linear = 24;
    lanes: List(Lane) = .{},
    grid: sp.SpatialIndex = .{},

    fn deinit(self: *Traffic) void {
        self.lanes.deinit();
        self.grid.deinit();
    }

    pub fn clear(self: *Traffic) void {
        self.lanes.clear();
    }

    pub fn add(self: *Traffic, x: f64, z: f64, vx: f64, vz: f64, half: f64) void {
        const speed2 = vx * vx + vz * vz;
        if (speed2 < 4) return;
        const len = @sqrt(speed2);
        self.lanes.push(.{ .x = x, .z = z, .fx = vx / len, .fz = vz / len, .half = half });
    }

    pub fn build(self: *Traffic) void {
        if (self.lanes.len <= linear) return;
        const g = Ground.now();
        self.grid.resize(@as(f64, @floatFromInt(@max(1, g.n()))) * g.cell());
        self.grid.begin();
        for (self.lanes.slice(), 0..) |v, i| self.grid.add(v.x, v.z, 0, i, 0);
        self.grid.build();
    }

    // Drive.aside uses the heading of travel, including when reversing.
    // Stay on the same side of its centre line and ignore vehicles already
    // past us or far enough to the side.
    fn avoid(v: Lane, x: f64, z: f64, range: f64) ?Aside {
        const dx = x - v.x;
        const dz = z - v.z;
        const d2 = dx * dx + dz * dz;
        if (d2 > range * range or d2 < 0.05 * 0.05 or dx * v.fx + dz * v.fz < -2) return null;
        const side = dx * v.fz - dz * v.fx;
        if (@abs(side) > v.half + 4) return null;
        const shift = @as(f64, if (side < 0) -1 else 1) * (v.half + 6 - @abs(side));
        const distance = @sqrt(d2);
        return .{ .x = x + v.fz * shift, .z = z - v.fx * shift, .vx = dx / distance, .vz = dz / distance, .distance = distance };
    }

    pub fn aside(self: *const Traffic, x: f64, z: f64, range: f64) ?Aside {
        if (self.lanes.len <= linear) {
            for (self.lanes.slice()) |v| if (avoid(v, x, z, range)) |p| return p;
            return null;
        }
        // Preserve vehicle order on either side of the indexing threshold.
        var best = self.lanes.len;
        var answer: ?Aside = null;
        var near = self.grid.near(x, z, range);
        while (near.next()) |entry| {
            const i = entry.row();
            if (i >= best) continue;
            const p = avoid(self.lanes.items[i], x, z, range) orelse continue;
            answer = p;
            best = i;
        }
        return answer;
    }
};

pub const P2 = struct { x: f32, z: f32 };

/// The way round to a goal, cell center by cell center.
pub const Route = struct {
    pts: List(P2) = .{},
    at: usize = 0,

    pub inline fn left(self: *const Route) usize {
        return self.pts.len - self.at;
    }
    pub inline fn empty(self: *const Route) bool {
        return self.at >= self.pts.len;
    }
    pub inline fn get(self: *const Route, k: usize) P2 {
        return self.pts.items[self.at + k];
    }
    pub inline fn pop(self: *Route, k: usize) void {
        self.at += k;
        if (self.at >= self.pts.len) self.clear();
    }
    pub inline fn clear(self: *Route) void {
        self.pts.clear();
        self.at = 0;
    }
};

const Hunt = struct { row: u32, d2: f64, seen: f64, x: f64, z: f64, after: bool, calm: bool = false };

/// A carnivore that is not hunting makes a goat or pig walk off from this
/// near in a reserve, and run from `calm_bolt_m`. In an exhibit it only
/// walks, from `pen_share` of this.
pub const calm_m = 15.0;
const calm_bolt_m = 6.0;
pub const pen_share = 0.5;
/// An animal in need still runs from a hunter coming at a run this near.
pub const bolt_m = 18.0;

/// A carnivore the player runs with is as plain a threat as a hunter. The
/// AI's own runs only when it hunts, flees or fights.
pub fn charging(d: *const Dino) bool {
    return d.has(sp.CARNIVORE) and bits(d.dflags) & DF.DF_CONTROLLED != 0 and d.speed > 0.5 * (d.walk + d.run);
}

/// Whether the player runs with it straight at a point.
pub fn rushesAt(d: *const Dino, x: f64, z: f64) bool {
    const gap = hyp(x - d.x, z - d.z);
    return charging(d) and (x - d.x) * @sin(d.heading) + (z - d.z) * @cos(d.heading) > 0.8 * gap;
}

/// Whether the player stalks with it. The AI's own stalks are a hunt's.
pub fn creeping(d: *const Dino) bool {
    return d.has(sp.STALKING) and bits(d.dflags) & DF.DF_CONTROLLED != 0;
}

/// The drawn height of a body lying dead at (x, z): over deep water it
/// floats, `draft` meters of it under.
pub fn afloatDead(x: f64, y: f64, z: f64, draft: f64) f64 {
    const m = &world.get().map;
    if (m.n <= 0) return y;
    const c = m.cellOf(x, z);
    if (!m.inBounds(c.x, c.z) or !m.isWater(c.x, c.z) or m.isBridge(c.x, c.z)) return y;
    return @max(y, m.waterY(x, z) - draft);
}

/// What a hunter shows and how loud it treads. `seen` is its share of the
/// open-ground sight radius.
pub fn hunterOf(d: *const Dino, seen: f64) senses.Hunter {
    return .{ .x = d.x, .y = d.y + d.girth, .z = d.z, .seen = seen, .sound = senses.soundRange(d.speed / d.run, d.girth) };
}

// --- The part of the world ------------------------------------------------------

/// Goes up each time the part is made anew (a new park): the script's lists
/// of rows and the tuning it handed over are then void.
pub var epoch: u64 = 0;

/// `rider`: it is on another animal's back, out of the way of those that
/// walk. `ridden`: one is on its back.
pub const Mount = enum(u8) { none, rider, ridden };

pub const Animals = struct {
    stock: rows.Table,
    dinos: rows.Table,
    s_all: []f64, // the tables' numbers, fetched again whenever a table grows
    s_live: []const u8,
    d_all: []f64,
    d_live: []const u8,
    /// The script object of each row (its instance id, 0 none) and the place
    /// last handed to it.
    stock_ids: List(u64),
    dino_ids: List(u64),
    stock_sent: List([3]f32),
    dino_sent: List([3]f32),
    watches: List(Watch),
    footwork: List(body_route.Plan), // the swept turn and step, by dinosaur row
    routes: List(Route), // a goat's or pig's way round, by row
    /// How fast each goat or pig turned over the last tick, radians a second,
    /// by row. Not saved: it is the row's `heading` less its `pheading`,
    /// taken as the tick begins (`stockTurned`).
    stock_turn: List(f64),
    stock_spent: List(f64), // stamina used up, 0 to 1 (`breath.zig`)
    stock_tired: List(f64), // need for sleep, 0 to 1 (`tiredness.zig`)
    /// What its wounds, condition and illness leave each goat and pig. The
    /// game sets it as the tick begins (`stock_body.zig`). Not saved.
    stock_fit: List(Fit),
    /// Rows let go since the index was built: freed (and their numbers given
    /// out again) only when it is built next, so nothing met this tick is
    /// mistaken for a newcomer.
    stock_freed: List(u32),
    dino_freed: List(u32),
    dino_region: List(i32), // the region under each dinosaur, as of the index
    /// The water each dinosaur can cross (map.zig `Wet`), by row. Its script
    /// sets it every tick before the index (`DinoBatch.begin`); nothing is
    /// saved. None (the default) keeps it on dry ground as before.
    dino_wet: List(map_zig.Wet),
    /// How fast an empty stomach takes each one's health, beside
    /// `Dino.starve`. The game sets it from the body's condition.
    dino_drain: List(f64),
    /// Half the drawn width of each body, by row. Worked out anew each tick
    /// from its growth, not saved. 0: as wide as its `trunk_half`.
    dino_flank: List(f64),
    /// Which ones sit on another's back and which carry one there, by row
    /// (`riding.mark`). Worked out anew each tick, not saved.
    dino_mount: List(Mount),
    /// The share of the sight radius at which each hunter's bearing shows,
    /// set just before the livestock look round (`stalking.shows`).
    dino_shows: List(f64),
    index: sp.SpatialIndex,
    pasture: Pasture,
    tune: Tune,
    kinds: [sp.KINDS]StockKind,
    env: Env,
    vehicles: Traffic, // moving vehicles, this tick
    /// Steps taken: the tick of the kernels' random numbers (a test may step
    /// several times in one of the world's ticks).
    steps: u64,
    recs: List(f64),
    hunt: List(Hunt),
    plans: List(i32), // from `stockMove`: (row, what) pairs
    d_events: List(i32), // from `dinoNeeds` and `dinoMove`: (row, what) pairs
    d_due: List(f32), // from `dinoDue`: (row, game time) pairs
    d_shown: List(f32), // from `dinoDraw`: (row, level, pose time, yaw, x, y, z)
    /// What the chunks of a job report (`dinoNeeds`, `dinoMove`, `stockMove`),
    /// a list a chunk, merged into `d_events` or `plans` in row order (jobs.zig).
    said: jobs.Lists(i32),
    /// Every dinosaur's (x, z) as `dinoMove` began, two a row: whom
    /// `dinoShy` steers round while chunks on other threads move the rows.
    d_was: List(spacing.Snapshot),
    walking: bool, // inside `dinoMove`'s job: `dinoShy` reads `d_was`
    wild: usize, // living goats and pigs outside any exhibit, as of the index

    pub fn init(self: *Animals) void {
        epoch += 1;
        self.stock.init(STOCK_W);
        self.dinos.init(DINO_W);
        self.s_all = &.{};
        self.s_live = &.{};
        self.d_all = &.{};
        self.d_live = &.{};
        self.stock_ids = .{};
        self.dino_ids = .{};
        self.stock_sent = .{};
        self.dino_sent = .{};
        self.routes = .{};
        self.stock_turn = .{};
        self.stock_spent = .{};
        self.stock_tired = .{};
        self.stock_fit = .{};
        self.watches = .{};
        self.footwork = .{};
        self.stock_freed = .{};
        self.dino_freed = .{};
        self.dino_region = .{};
        self.dino_wet = .{};
        self.dino_drain = .{};
        self.dino_flank = .{};
        self.dino_mount = .{};
        self.dino_shows = .{};
        self.index.init();
        self.pasture = .{};
        self.tune = .{};
        self.kinds = @splat(.{});
        self.env = .{};
        self.vehicles = .{};
        self.steps = 0;
        self.recs = .{};
        self.hunt = .{};
        self.plans = .{};
        self.d_events = .{};
        self.d_due = .{};
        self.d_shown = .{};
        self.said = .{};
        self.d_was = .{};
        self.walking = false;
        self.wild = 0;
    }
    pub fn deinit(self: *Animals) void {
        self.stock.deinit();
        self.dinos.deinit();
        self.s_all = &.{};
        self.s_live = &.{};
        self.d_all = &.{};
        self.d_live = &.{};
        self.stock_ids.deinit();
        self.dino_ids.deinit();
        self.stock_sent.deinit();
        self.dino_sent.deinit();
        for (self.routes.slice()) |*r| r.pts.deinit();
        self.routes.deinit();
        self.stock_turn.deinit();
        self.stock_spent.deinit();
        self.stock_tired.deinit();
        self.stock_fit.deinit();
        self.watches.deinit();
        self.footwork.deinit();
        self.stock_freed.deinit();
        self.dino_freed.deinit();
        self.dino_region.deinit();
        self.dino_wet.deinit();
        self.dino_drain.deinit();
        self.dino_flank.deinit();
        self.dino_mount.deinit();
        self.dino_shows.deinit();
        self.index.deinit();
        self.pasture.deinit();
        self.vehicles.deinit();
        self.recs.deinit();
        self.hunt.deinit();
        self.plans.deinit();
        self.d_events.deinit();
        self.d_due.deinit();
        self.d_shown.deinit();
        self.said.deinit();
        self.d_was.deinit();
    }

    // --- Rows in and out ---

    pub inline fn stockRow(self: *Animals, i: usize) *Stock {
        return @ptrCast(@alignCast(self.s_all.ptr + i * STOCK_W));
    }
    pub inline fn dinoRow(self: *Animals, i: usize) *Dino {
        return @ptrCast(@alignCast(self.d_all.ptr + i * DINO_W));
    }
    /// The live row `id` of a goat or pig that has not been let go, else null.
    pub fn stockAt(self: *Animals, id: i64) ?*Stock {
        if (id < 0 or @as(usize, @intCast(id)) >= self.stock.slots) return null;
        const i: usize = @intCast(id);
        if (self.s_live[i] == 0) return null;
        const a = self.stockRow(i);
        if (a.has(SF.SF_GONE)) return null;
        return a;
    }
    pub fn dinoAt(self: *Animals, id: i64) ?*Dino {
        if (id < 0 or @as(usize, @intCast(id)) >= self.dinos.slots) return null;
        const i: usize = @intCast(id);
        if (self.d_live[i] == 0) return null;
        const d = self.dinoRow(i);
        if (d.has(sp.GONE)) return null;
        return d;
    }

    pub fn stockAdd(self: *Animals, owner: u64) i64 {
        const i = self.stock.add();
        self.s_all = self.stock.all();
        self.s_live = self.stock.taken();
        self.stock_ids.grow(self.stock.slots, 0);
        self.stock_sent.grow(self.stock.slots, .{ 0, 0, 0 });
        self.routes.grow(self.stock.slots, .{});
        self.stock_turn.grow(self.stock.slots, 0);
        self.stock_spent.grow(self.stock.slots, 0);
        self.stock_tired.grow(self.stock.slots, 0);
        self.stock_fit.grow(self.stock.slots, .{});
        if (self.stock_ids.len < self.stock.slots or self.stock_sent.len < self.stock.slots or self.routes.len < self.stock.slots or self.stock_turn.len < self.stock.slots or self.stock_spent.len < self.stock.slots or self.stock_tired.len < self.stock.slots or self.stock_fit.len < self.stock.slots) {
            self.stock.remove(i);
            return -1;
        }
        self.stock_ids.items[i] = owner;
        self.routes.items[i].clear();
        self.stock_turn.items[i] = 0;
        self.stock_spent.items[i] = 0;
        self.stock_tired.items[i] = 0;
        self.stock_fit.items[i] = .{};
        self.stockRow(i).* = defaultStock();
        return @intCast(i);
    }
    pub fn dinoAdd(self: *Animals, owner: u64) i64 {
        const i = self.dinos.add();
        self.d_all = self.dinos.all();
        self.d_live = self.dinos.taken();
        self.dino_ids.grow(self.dinos.slots, 0);
        self.dino_sent.grow(self.dinos.slots, .{ 0, 0, 0 });
        self.dino_region.grow(self.dinos.slots, -1);
        self.dino_wet.grow(self.dinos.slots, .{});
        self.dino_drain.grow(self.dinos.slots, 1);
        self.dino_flank.grow(self.dinos.slots, 0);
        self.dino_mount.grow(self.dinos.slots, .none);
        self.dino_shows.grow(self.dinos.slots, 1);
        self.watches.grow(self.dinos.slots, .{});
        self.footwork.grow(self.dinos.slots, .{});
        if (self.watches.len < self.dinos.slots or self.footwork.len < self.dinos.slots or self.dino_ids.len < self.dinos.slots or self.dino_sent.len < self.dinos.slots or self.dino_region.len < self.dinos.slots or self.dino_wet.len < self.dinos.slots or self.dino_flank.len < self.dinos.slots or self.dino_mount.len < self.dinos.slots or self.dino_drain.len < self.dinos.slots or self.dino_shows.len < self.dinos.slots) {
            self.dinos.remove(i);
            return -1;
        }
        self.dino_ids.items[i] = owner;
        self.watches.items[i] = .{};
        self.footwork.items[i] = .{};
        self.dino_region.items[i] = -1;
        self.dino_wet.items[i] = .{};
        self.dino_drain.items[i] = 1;
        self.dino_flank.items[i] = 0;
        self.dino_mount.items[i] = .none;
        self.dino_shows.items[i] = 1;
        self.dinoRow(i).* = defaultDino();
        return @intCast(i);
    }

    /// Gives the rows let go since the last time back to their tables.
    fn freeGone(self: *Animals) void {
        if (self.stock_freed.len > 0) {
            for (self.stock_freed.slice()) |gone| {
                // No young keeps a row that is another's now for its mother.
                var i: usize = 0;
                while (i < self.stock.slots) : (i += 1) {
                    if (self.s_live[i] == 0) continue;
                    const o = self.stockRow(i);
                    if (o.mother == @as(f64, @floatFromInt(gone))) o.mother = -1.0;
                }
                self.stock.remove(gone);
            }
            self.stock_freed.clear();
        }
        if (self.dino_freed.len > 0) {
            for (self.dino_freed.slice()) |gone| self.dinos.remove(gone);
            self.dino_freed.clear();
        }
    }
    /// Every animal let go: a new park.
    pub fn clearRows(self: *Animals) void {
        self.stock.clear();
        self.dinos.clear();
        self.s_all = &.{};
        self.s_live = &.{};
        self.d_all = &.{};
        self.d_live = &.{};
        self.stock_ids.clear();
        self.dino_ids.clear();
        self.stock_sent.clear();
        self.dino_sent.clear();
        for (self.routes.slice()) |*r| r.pts.deinit();
        self.routes.clear();
        self.stock_turn.clear();
        self.footwork.clear();
        self.watches.clear();
        self.stock_freed.clear();
        self.dino_freed.clear();
        self.dino_region.clear();
        self.dino_wet.clear();
        self.dino_drain.clear();
        self.dino_flank.clear();
        self.dino_mount.clear();
        self.index.begin();
        self.index.build();
        self.pasture.wipe();
        self.steps = 0;
        self.wild = 0;
    }

    /// The grass, sized for the map as it is now.
    pub fn grass(self: *Animals) *Pasture {
        self.pasture.fit(Ground.now().n(), @intFromFloat(@max(1.0, self.tune.Livestock_PATCH)));
        self.pasture.regrow = @max(1.0, self.tune.Livestock_REGROW_DAYS * self.tune.Game_DAY_LENGTH);
        return &self.pasture;
    }

    pub inline fn sizeOf(self: *const Animals, a: *const Stock) f64 {
        return lerp(self.tune.Stock_YOUNG_SIZE, 1.0, a.growth);
    }
    pub inline fn kindOf(self: *const Animals, a: *const Stock) *const StockKind {
        const k: usize = @intFromFloat(clamp(a.kind, 0.0, @floatFromInt(sp.KINDS - 1)));
        return &self.kinds[k];
    }
    inline fn adult(self: *const Animals, a: *const Stock) bool {
        return a.growth >= 1.0 and a.age >= self.kindOf(a).mature;
    }
    /// The generator of row `id` this step for purpose `salt`.
    inline fn random(self: *const Animals, id: usize, salt: u64) rng.Rng {
        return rng.at(world.get().seed, id, self.steps, salt);
    }

    // --- The index ---

    /// A dinosaur's bits in the index: what its script keeps in `flags`
    /// (dead, carried, carnivore, male, stalking, after livestock) and what
    /// follows from its row (its state, size, speed and the ground under it).
    pub fn dinoBits(self: *const Animals, d: *const Dino, g: Ground) u32 {
        _ = self;
        const f = bits(d.flags);
        var e: u32 = f & (sp.DEAD | sp.CARRIED | sp.CARNIVORE | sp.MALE | sp.GONE);
        if (d.growth >= 0.5) e |= sp.GROWN;
        if (d.armed != 0 and d.growth > 0.7) e |= sp.GUARD;
        if (d.speed > 0.05) e |= sp.MOVING;
        const st: i32 = @intFromFloat(d.state);
        switch (st) {
            DS.DS_SLEEP => e |= sp.ASLEEP,
            DS.DS_DOZE => e |= sp.DOZING,
            DS.DS_FLEE => e |= sp.FLEEING,
            DS.DS_BASK => e |= sp.BASKING,
            DS.DS_HUNT => e |= sp.HUNTING | (f & (sp.STALKING | sp.AFTER_STOCK)),
            else => {},
        }
        // One the player stalks with is after whatever is near.
        if (creeping(d)) e |= sp.HUNTING | sp.STALKING | sp.AFTER_STOCK;
        const cx = g.cellOf(d.x);
        const cz = g.cellOf(d.z);
        if (g.inBounds(cx, cz) and g.m.isWater(cx, cz) and g.m.bridgeAt(cx, cz) == 0) e |= sp.IN_WATER;
        return e;
    }

    /// A new picture of where every animal is. The rows let go since the last
    /// one are freed first.
    pub fn buildIndex(self: *Animals) void {
        self.freeGone();
        const g = Ground.now();
        self.index.resize(@as(f64, @floatFromInt(@max(1, g.n()))) * g.cell());
        self.index.begin();
        var i: usize = 0;
        while (i < self.dinos.slots) : (i += 1) {
            if (self.d_live[i] == 0) continue;
            const d = self.dinoRow(i);
            const f = bits(d.flags);
            if (f & sp.GONE != 0) continue;
            // Crossing water on its way, an animal still belongs to the
            // region it set out in (`Wet.region`, which its script keeps).
            var region = g.regionOf(d.x, d.z);
            if (region < 0 and self.dino_wet.items[i].region >= 0 and g.m.isWater(g.cellOf(d.x), g.cellOf(d.z))) region = self.dino_wet.items[i].region;
            self.dino_region.items[i] = region;
            self.index.add(d.x, d.z, sp.DINO, i, self.dinoBits(d, g));
        }
        var wild: usize = 0;
        i = 0;
        while (i < self.stock.slots) : (i += 1) {
            if (self.s_live[i] == 0) continue;
            const a = self.stockRow(i);
            const f = bits(a.flags);
            if (f & SF.SF_GONE != 0) continue;
            var ef: u32 = 0;
            if (f & SF.SF_DEAD != 0) ef |= sp.DEAD;
            if (f & SF.SF_MALE != 0) ef |= sp.MALE;
            if (f & SF.SF_GOAL != 0) ef |= sp.MOVING;
            if (a.state == ST.ST_FLEE) ef |= sp.FLEEING;
            if (self.adult(a)) ef |= sp.GROWN;
            const r: i32 = @intFromFloat(a.region);
            if (f & SF.SF_DEAD == 0 and r >= 0 and !g.isExhibit(r)) {
                ef |= sp.WILD;
                wild += 1;
            }
            self.index.add(a.x, a.z, @intFromFloat(a.kind), i, ef);
        }
        self.wild = wild;
        self.index.build();
    }

    // --- Livestock: what each does every tick ---

    pub fn alarm(a: *Stock, x: f64, z: f64, time: f64, hops: f64) void {
        a.threat_x = x;
        a.threat_z = z;
        a.put(SF.SF_THREAT, true);
        a.scare_t = time;
        a.hops = hops;
    }
    fn stop(self: *Animals, row: usize, a: *Stock) void {
        a.put(SF.SF_GOAL, false);
        self.routes.items[row].clear();
    }

    /// One tick of looking about for every goat and pig: `dt` game-seconds off
    /// each one's time to its next decision, and for those whose time has
    /// come their age and needs moved on, their herd counted and the hunters
    /// and frights in sight taken in. A record for each of those is left in
    /// `recs` (REC_W numbers, `Rec`), for the script to decide on.
    pub fn stockSense(self: *Animals, dt: f64) void {
        self.steps += 1;
        self.recs.clear();
        var i: usize = 0;
        while (i < self.stock.slots) : (i += 1) {
            if (self.s_live[i] == 0) continue;
            const a = self.stockRow(i);
            if (bits(a.flags) & (SF.SF_DEAD | SF.SF_GONE) != 0) continue;
            a.think = tm.sub(a.think, dt);
            if (a.think > 0.0) continue;
            // All the time since the last decision.
            const t = @min(tm.sub(0.5, a.think), 5.0);
            a.think = 0.5;
            self.senseOne(i, a, t);
        }
    }

    fn senseOne(self: *Animals, row: usize, a: *Stock, el: f64) void {
        const t = &self.tune;
        const g = Ground.now();
        self.recs.reserve(self.recs.len + REC_W);
        if (self.recs.items.len < self.recs.len + REC_W) return;
        const rec = self.recs.items[self.recs.len .. self.recs.len + REC_W];
        self.recs.len += REC_W;
        @memset(rec, 0.0);
        var rf: u32 = 0;
        rec[ri(.R_ROW)] = @floatFromInt(row);
        rec[ri(.R_T)] = el;
        rec[ri(.R_X)] = a.x;
        rec[ri(.R_Z)] = a.z;
        rec[ri(.R_LEAD)] = @floatFromInt(row);
        rec[ri(.R_FIRST)] = -1.0;
        rec[ri(.R_HUNTER)] = -1.0;
        defer {
            if (a.has(SF.SF_GOAL)) rf |= RF.RF_GOAL;
            if (a.has(SF.SF_HEAD_DOWN)) rf |= RF.RF_HEAD_DOWN;
            rec[ri(.R_FLAGS)] = @floatFromInt(rf);
            rec[ri(.R_STATE)] = a.state;
            rec[ri(.R_AGE)] = a.age;
            rec[ri(.R_GROWTH)] = a.growth;
            rec[ri(.R_HEALTH)] = a.health;
            rec[ri(.R_HUNGER)] = a.hunger;
            rec[ri(.R_THIRST)] = a.thirst;
            rec[ri(.R_REGION)] = a.region;
            rec[ri(.R_HERD)] = a.herd;
            rec[ri(.R_SCARE)] = a.scare_t;
            rec[ri(.R_GOAL_X)] = a.goal_x;
            rec[ri(.R_GOAL_Z)] = a.goal_z;
            rec[ri(.R_ANCHOR_X)] = a.anchor_x;
            rec[ri(.R_ANCHOR_Z)] = a.anchor_z;
        }
        const cx = g.cellOf(a.x);
        const cz = g.cellOf(a.z);
        if (!g.walkable(cx, cz)) {
            rf |= RF.RF_OFF_MAP;
            return;
        }
        const region = g.regionAt(cx, cz);
        a.region = @floatFromInt(region);
        const days = el / t.Game_DAY_LENGTH;
        a.age = tm.addDays(a.age, el, t.Game_DAY_LENGTH);
        if (a.age >= a.life) {
            rf |= RF.RF_OLD;
            return;
        }
        const kd = self.kindOf(a);
        if (a.growth < 1.0) {
            a.growth = @min(1.0, a.growth + days / kd.mature);
            rf |= RF.RF_GROWING;
        }
        // Survival steps the player's needs every tick, even off the bank.
        // The player chooses where to go, so no AI senses are needed either.
        if (a.has(SF.SF_CONTROLLED)) return;
        // Food and water. The young are suckled: they want neither while
        // their mother lives.
        var suckled = false;
        if (self.stockAt(@intFromFloat(a.mother))) |m| {
            suckled = !m.has(SF.SF_DEAD);
        }
        if (suckled) {
            a.hunger = 0.0;
            a.thirst = 0.0;
            rf |= RF.RF_SUCKLED;
        } else {
            a.hunger = @min(1.0, a.hunger + days / t.Stock_HUNGER_DAYS);
            a.thirst = @min(1.0, a.thirst + days / self.thirstDays(a));
        }
        self.sustain(row, a, days);
        if (a.health <= 0.0) {
            rf |= RF.RF_DIED;
            if (a.thirst >= 1.0) rf |= RF.RF_DIED_THIRST;
            return;
        }
        const grown = self.adult(a);
        if (grown) rf |= RF.RF_ADULT;

        // One look at everything near: its herd, the dinosaurs, the hunters.
        const kind: u32 = @intFromFloat(a.kind);
        const male = a.has(SF.SF_MALE);
        const sense2 = t.Stock_SENSE * t.Stock_SENSE;
        const seen_most: usize = @intFromFloat(@max(0.0, t.Stock_HERD_SEEN));
        const relay2 = t.Stock_RELAY_REACH * t.Stock_RELAY_REACH;
        const company2 = t.Stock_COMPANY_REACH * t.Stock_COMPANY_REACH;
        const reach = @max(@max(t.Stock_SENSE, 26.0), kd.alarm * nature[kind].sight * 1.6 * t.Stock_COMPANY_SIGHT / senses.uneasy);
        var kin: usize = 0;
        var sum_x = a.x;
        var sum_z = a.z;
        var lead = row;
        var lead_age = a.age;
        var lead_number = a.number;
        var first: i64 = -1;
        var mates = false;
        var src: ?*Stock = null;
        var best_hops = t.Stock_RELAY_HOPS;
        var company: f64 = 1.0;
        var bolter = false;
        var bolter_x: f64 = 0.0;
        var bolter_z: f64 = 0.0;
        self.hunt.clear();
        var it = self.index.near(a.x, a.z, reach);
        while (it.next()) |e| {
            const k = e.kind();
            if (k == sp.DINO) {
                // What it is doing now, not when the index was built.
                const d = self.dinoRow(e.row());
                const df = self.dinoBits(d, Ground.now()); // what it is doing now
                if (df & (sp.GONE | sp.DEAD | sp.CARRIED) != 0) continue;
                const dx = d.x - a.x;
                const dz = d.z - a.z;
                const d2 = dx * dx + dz * dz;
                // One after other prey only matters on the same ground.
                // The player's stalker is only near them, so a fence still counts.
                if (df & sp.HUNTING != 0 and (df & sp.AFTER_STOCK != 0 and !creeping(d) or self.dino_region.items[e.row()] == region)) {
                    // A hunter is seen less far in the dark, and only from as near as its bearing shows.
                    const seen = self.dino_shows.items[e.row()] * (if (self.env.dark) t.Dinosaur_NIGHT_SIGHT else 1.0);
                    self.hunt.push(.{ .row = @intCast(e.row()), .d2 = d2, .seen = seen, .x = d.x, .z = d.z, .after = df & sp.AFTER_STOCK != 0 });
                }
                if (self.dino_region.items[e.row()] != region) continue;
                if (df & sp.CARNIVORE != 0 and df & (sp.HUNTING | sp.ASLEEP) == 0 and self.dino_shows.items[e.row()] > 0) {
                    const rush = charging(d);
                    const seen = self.dino_shows.items[e.row()] * (if (self.env.dark) t.Dinosaur_NIGHT_SIGHT else 1.0);
                    const calm = calm_m * @as(f64, if (self.env.reserve) 1 else pen_share);
                    if (rush or d2 < calm * calm) self.hunt.push(.{ .row = @intCast(e.row()), .d2 = d2, .seen = if (rush) self.dino_shows.items[e.row()] else seen, .x = d.x, .z = d.z, .after = rush or (self.env.reserve and d2 < calm_bolt_m * calm_bolt_m), .calm = true });
                }
                if (df & (sp.ASLEEP | sp.IN_WATER) == 0 and d2 <= 26.0 * 26.0) rf |= RF.RF_DINO_NEAR;
                // A grown plant-eater in sight is company (it sees a hunter
                // first), and one of them bolting sets them off.
                if (df & (sp.CARNIVORE | sp.IN_WATER) == 0 and d.growth >= 0.5 and d2 <= company2) {
                    if (df & sp.ASLEEP == 0) company = t.Stock_COMPANY_SIGHT;
                    if (df & sp.FLEEING != 0 and @sqrt(d2) < t.Stock_BOLT_WITH + d.girth and d.speed > d.walk) {
                        // What it runs from lies behind it.
                        bolter = true;
                        bolter_x = d.x - @sin(d.heading) * 8.0;
                        bolter_z = d.z - @cos(d.heading) * 8.0;
                    }
                }
                continue;
            }
            if (k != kind or e.row() == row) continue;
            const o = self.stockRow(e.row());
            if (bits(o.flags) & (SF.SF_GONE | SF.SF_DEAD) != 0 or o.region != a.region) continue;
            const dx = o.x - a.x;
            const dz = o.z - a.z;
            const d2 = dx * dx + dz * dz;
            if (d2 < 1.6 * 1.6) rf |= RF.RF_CROWDED;
            if (a.band == 0.0 or o.band != a.band or d2 >= sense2) continue;
            if (kin >= seen_most) {
                rf |= RF.RF_KIN_FULL;
                continue;
            }
            kin += 1;
            sum_x += o.x;
            sum_z += o.z;
            if (first < 0) first = @intCast(e.row());
            if (self.adult(o) and o.has(SF.SF_MALE) != male) mates = true;
            if (o.age > lead_age or (o.age == lead_age and o.number < lead_number)) {
                lead = e.row();
                lead_age = o.age;
                lead_number = o.number;
            }
            if (o.state == ST.ST_WATCH) rf |= RF.RF_WATCHED;
            // A herd mate bolting close by: the alarm it runs from.
            if (o.state == ST.ST_FLEE and o.scare_t > 0.5 and o.has(SF.SF_THREAT) and o.hops < best_hops and d2 < relay2) {
                src = o;
                best_hops = o.hops;
            }
        }
        if (kin >= seen_most and seen_most > 0) rf |= RF.RF_KIN_FULL;
        a.herd = @floatFromInt(kin + 1);
        a.center_x = sum_x / a.herd;
        a.center_z = sum_z / a.herd;
        a.put(SF.SF_CENTER, true);
        if (mates) rf |= RF.RF_MATES;
        if (lead == row) rf |= RF.RF_LEAD;
        rec[ri(.R_LEAD)] = @floatFromInt(lead);
        rec[ri(.R_FIRST)] = @floatFromInt(first);
        rec[ri(.R_CENTER_X)] = a.center_x;
        rec[ri(.R_CENTER_Z)] = a.center_z;

        // A hunt close by, or a fright, and the whole herd goes.
        a.scare_t = tm.sub(a.scare_t, el);
        a.mud = @max(0.0, a.mud - days * 2.0);
        a.company = company;
        a.bolter_x = bolter_x;
        a.bolter_z = bolter_z;
        a.put(SF.SF_BOLTER, bolter);
        // One with its head up sees further than one with its nose in the
        // grass, and the one keeping watch further still.
        const look: f64 = if (a.state == ST.ST_WATCH) 1.6 else if (a.has(SF.SF_HEAD_DOWN)) 0.85 else 1.3;
        // Parched, it lets a hunter come nearer before it runs.
        const nerve = @max(0.3, care(a.thirst, 0));
        const sight = kd.alarm * look * company * nature[kind].sight * nerve;
        const eye: senses.Observer = .{ .x = a.x, .eye = a.y + 0.8, .z = a.z, .heading = a.heading, .nose = nature[kind].nose, .ears = nature[kind].ears };
        // It smells as well with its head down.
        const nose = kd.alarm * 1.3 * company * nerve;
        var hunter: ?Hunt = null;
        var best_d = std.math.inf(f64);
        // The clearest hint of a hunter that is not yet alarming. One after
        // other prey is never more than that.
        var hint: ?Hunt = null;
        var hint_level: f64 = senses.uneasy;
        for (self.hunt.slice()) |h| {
            if (h.d2 >= best_d) continue;
            // One coming at it at a run it notices as well as if it needed
            // nothing, or it would not live to drink.
            const f = self.dinoRow(h.row);
            const rush = h.d2 < bolt_m * bolt_m and
                (rushesAt(f, a.x, a.z) or (h.after and !h.calm and f.target == @as(f64, @floatFromInt(row)) and !f.has(sp.STALKING)));
            const alert = if (rush) 1 / nerve else 1;
            const seen_m = sight * alert;
            const level = senses.exposure(Ground.now().m, self.env.wind, eye, hunterOf(f, h.seen), seen_m, nose * alert);
            // Out of sight, what it hears or smells only makes it look.
            if (level >= 1 and h.after and h.d2 < seen_m * seen_m) {
                best_d = h.d2;
                hunter = h;
            } else if (level >= hint_level) {
                hint = h;
                hint_level = level;
            }
        }
        if (hunter) |h| {
            if (!h.calm and kd.tusks != 0.0 and grown and a.health >= 0.45) {
                // It may stand up to it: the script's to decide.
                rf |= RF.RF_HUNTER;
                rec[ri(.R_HUNTER)] = @floatFromInt(h.row);
                rec[ri(.R_HUNTER_X)] = h.x;
                rec[ri(.R_HUNTER_Z)] = h.z;
            } else {
                alarm(a, h.x, h.z, 2.0, 0.0);
            }
        } else if (a.state != ST.ST_DEFEND) {
            if (src) |o| {
                if (a.scare_t <= 0.5 or o.hops + 1.0 < a.hops) alarm(a, o.threat_x, o.threat_z, 2.0, o.hops + 1.0);
            }
            // A dinosaur of the plains running: whatever it saw, they go too.
            if (a.scare_t <= 0.5 and bolter) alarm(a, bolter_x, bolter_z, 2.0, 1.0);
            if (a.scare_t <= 0) if (hint) |h| {
                rf |= RF.RF_UNEASY;
                if (h.calm) rf |= RF.RF_CALM;
                rec[ri(.R_HUNTER_X)] = h.x;
                rec[ri(.R_HUNTER_Z)] = h.z;
            };
        }

        // The herd grazes the ground its oldest chose.
        if (lead != row and self.stockRow(lead).has(SF.SF_ANCHOR)) {
            const l = self.stockRow(lead);
            a.anchor_x = l.anchor_x;
            a.anchor_z = l.anchor_z;
            a.put(SF.SF_ANCHOR, true);
        } else if (!a.has(SF.SF_ANCHOR)) {
            a.anchor_x = a.x;
            a.anchor_z = a.z;
            a.put(SF.SF_ANCHOR, true);
        }
        rec[ri(.R_FROM_HERD)] = hyp(a.center_x - a.x, a.center_z - a.z);
        rec[ri(.R_FROM_ANCHOR)] = hyp(a.anchor_x - a.x, a.anchor_z - a.z);
        if (g.byWater(cx, cz, self.env.reserve)) rf |= RF.RF_BY_WATER;

        // You on foot, and vehicles driving by.
        if (self.env.player_on) {
            const far = (if (self.env.reserve) t.Stock_WILD_WARY else t.Stock_CURIOUS_LOOK) + 4.0;
            if (hyp(a.x - self.env.player_x, a.z - self.env.player_z) <= far and g.regionOf(self.env.player_x, self.env.player_z) == region) rf |= RF.RF_PEOPLE;
        }
        if (self.vehicles.aside(a.x, a.z, t.Stock_TRAFFIC) != null) rf |= RF.RF_VEHICLE;
    }

    /// Stock._ok: whether it may stand at (x, z): dry open ground in the
    /// region it lives in.
    pub fn ok(self: *const Animals, a: *const Stock, x: f64, z: f64) bool {
        _ = self;
        const g = Ground.now();
        const r = g.regionOf(x, z);
        return r >= 0 and @as(f64, @floatFromInt(r)) == a.region;
    }

    /// Stock._head_for: sets out for (x, z), straight there or round what is
    /// in the way. 0: it is nowhere it can go. 1: on its way. 2: on its way,
    /// and the straight line is shut, so the script must plan the way round
    /// (`setRoute`).
    pub fn headFor(self: *Animals, row: usize, a: *Stock, x: f64, z: f64, trot: bool) u32 {
        if (!self.ok(a, x, z)) return 0;
        a.put(SF.SF_TROT, trot);
        a.put(SF.SF_HEAD_DOWN, false);
        const rt = &self.routes.items[row];
        if (a.has(SF.SF_GOAL) and hyp(a.goal_x - x, a.goal_z - z) < 1.5) {
            // Much the same place: the way there holds.
            if (rt.empty()) {
                a.goal_x = x;
                a.goal_z = z;
            }
            return 1;
        }
        a.goal_x = x;
        a.goal_z = z;
        a.put(SF.SF_GOAL, true);
        rt.clear();
        a.put(SF.SF_PLANNED, false);
        a.stuck = 0.0;
        if (!Ground.now().clear(a.x, a.z, x, z)) return 2;
        return 1;
    }

    /// The way round to its goal, as the script's path finder gave it (cell
    /// indices, the cell it stands in first). False, and the goal given up,
    /// if there is none or it is too long.
    pub fn setRoute(self: *Animals, row: usize, a: *Stock, ids: []const i64) bool {
        const g = Ground.now();
        const rt = &self.routes.items[row];
        rt.clear();
        a.put(SF.SF_PLANNED, true);
        if (ids.len < 2 or @as(f64, @floatFromInt(ids.len)) > self.tune.Stock_ROUTE_MOST or g.n() <= 0) {
            self.giveUp(row, a);
            return false;
        }
        const n: i64 = g.n();
        for (ids[1..]) |id| {
            if (id < 0 or id >= n * n) continue;
            rt.pts.push(.{ .x = @floatCast(g.center(@intCast(@rem(id, n)))), .z = @floatCast(g.center(@intCast(@divTrunc(id, n)))) });
        }
        self.pull(a, rt);
        return true;
    }
    /// Stock._give_up, the kernel's half: no goal, no route. (The script
    /// makes it stay put a while.)
    pub fn giveUp(self: *Animals, row: usize, a: *Stock) void {
        self.stop(row, a);
        a.stuck = 0.0;
    }
    /// Cuts the corners off its route: makes straight for the furthest point
    /// of the next few it can walk to directly.
    fn pull(self: *Animals, a: *const Stock, rt: *Route) void {
        _ = self;
        if (rt.left() == 0) return;
        var k = @min(rt.left() - 1, 6);
        while (k > 0) : (k -= 1) {
            const p = rt.get(k);
            if (Ground.now().clear(a.x, a.z, p.x, p.z)) {
                rt.pop(k);
                return;
            }
        }
    }

    /// How much of its speed an animal still has (Matt, 2026-12-11: the very
    /// old and the weakened slow down, so hunters take them; ours): from 1
    /// down to `aged` over the last fifth of its life, to 0.55 at no health,
    /// 0.8 starving or parched. Goats, pigs and dinosaurs alike.
    fn vigorBy(age: f64, life: f64, health: f64, hunger: f64, thirst: f64, aged: f64) f64 {
        const old = lerp(1.0, aged, clamp((age / @max(0.01, life) - 0.8) / 0.2, 0.0, 1.0));
        const hurt = lerp(0.55, 1.0, clamp(health / 0.6, 0.0, 1.0));
        const weak: f64 = if (@max(hunger, thirst) >= 0.95) 0.8 else 1.0;
        return @min(old, @min(hurt, weak));
    }
    /// A goat's or pig's (`vigorBy`): the very old down to 0.6. A limp and
    /// an illness slow it as they do a dinosaur.
    pub fn stockVigor(self: *const Animals, row: usize, a: *const Stock) f64 {
        const fit = &self.stock_fit.items[row];
        return vigorBy(a.age, a.life, a.health, a.hunger, a.thirst, 0.6) *
            (1.0 - self.tune.Dinosaur_LAME_SLOW * fit.lame) * (if (fit.sick) SICK_PACE else 1.0);
    }
    /// What `days` without food or water take off a goat or pig, or give
    /// back to a fed one. The AI and the played animal share it.
    pub fn sustain(self: *const Animals, row: usize, a: *Stock, days: f64) void {
        const t = &self.tune;
        const fit = &self.stock_fit.items[row];
        if (a.thirst >= 1.0) a.health -= days / t.Stock_PARCH_DAYS;
        if (a.hunger >= 1.0) a.health -= fit.drain * days / t.Stock_STARVE_DAYS;
        if (a.hunger < 0.8 and a.thirst < 0.8 and !fit.sick) a.health = @min(fit.most, a.health + days / t.Stock_HEAL_DAYS);
    }
    /// Stock._open: whether a step of `reach` meters along (dx, dz) keeps it,
    /// nose and all, on ground it can get to from the cell it is in.
    inline fn open(self: *const Animals, a: *const Stock, hx: i32, hz: i32, dx: f64, dz: f64, reach: f64) bool {
        _ = self;
        const g = Ground.now();
        const x1 = g.cellOf(a.x + dx * reach);
        const z1 = g.cellOf(a.z + dz * reach);
        return (x1 == hx and z1 == hz) or g.canStep(hx, hz, x1, z1);
    }

    /// The tick begins: how fast a goat or pig turned over the last one,
    /// and where it stands now as the place it is drawn from.
    pub fn stockTurned(self: *Animals, row: usize, dt: f64) void {
        const a = self.stockRow(row);
        self.stock_turn.items[row] = if (dt > 0.0) wrapPi(a.heading - a.pheading) / dt else 0.0;
        a.pheading = a.heading;
    }
    /// Turns a goat or pig toward `heading` as a dinosaur turns (`tipCap`,
    /// `steer`): by its size and pace, the turn gathering and easing off
    /// (Matt, 2026-12-22: they pivoted at once). Played or not, all of a
    /// goat's or pig's turning goes through here.
    pub fn turnStock(self: *Animals, row: usize, heading: f64, run: bool, speed: f64, dt: f64) void {
        const a = self.stockRow(row);
        const own = &nature[@intFromFloat(a.kind)];
        const cap = tipCap(own.reach * self.sizeOf(a), self.kindOf(a).run, own.agility, run, speed);
        const turn = &self.stock_turn.items[row];
        turn.* = steer(turn.*, wrapPi(heading - a.heading), cap, dt);
        a.heading = wrapPi(a.heading + turn.* * dt);
    }
    /// The share of its pace a goat or pig keeps while it faces (fx, fz) and
    /// wants to go along (dx, dz): it slows to come round, and walks on
    /// through the turn.
    pub fn throughTurn(fx: f64, fz: f64, dx: f64, dz: f64) f64 {
        return clamp((fx * dx + fz * dz) * 1.4 - 0.4, 0.15, 1.0);
    }

    /// One tick of walking and running for every goat and pig (Stock._move).
    /// Those that find the straight line shut, or give a goal up, are left in
    /// `plans` as (row, what) pairs for the script: 1 plan the way round,
    /// 2 it gave up.
    /// Threads: a chunk of rows a job (jobs.zig). A goat or pig walks by its
    /// own row and route and the ground alone, and its answers go to its
    /// chunk's list.
    pub fn stockMove(self: *Animals, dt: f64) void {
        const Ctx = struct {
            a: *Animals,
            dt: f64,
            fn body(c: *@This(), chunk: usize, from: usize, to: usize) void {
                const out = c.a.said.of(chunk);
                for (from..to) |i| {
                    if (c.a.s_live[i] == 0) continue;
                    c.a.moveRow(i, c.a.stockRow(i), c.dt, out);
                }
            }
        };
        self.said.ready(self.stock.slots);
        var ctx: Ctx = .{ .a = self, .dt = dt };
        // A bolting animal asks for regions, which are flooded on demand.
        Ground.now().m.settle();
        jobs.each(&ctx, self.stock.slots, Ctx.body);
        self.said.merge(&self.plans);
    }
    fn moveRow(self: *Animals, i: usize, a: *Stock, dt: f64, out: *List(i32)) void {
        const f = bits(a.flags);
        // The player's step moves a played one (`animal_control.moveStock`).
        if (f & (SF.SF_GONE | SF.SF_DEAD | SF.SF_CONTROLLED) != 0) return;
        self.breathe(i, a, dt);
        if (a.speed < 0.01 and f & SF.SF_GOAL == 0 and a.state != ST.ST_FLEE) {
            // Uneasy, it turns to look at what it noticed.
            if (a.state == ST.ST_WATCH and f & SF.SF_THREAT != 0 and a.scare_t <= 0) {
                self.turnStock(i, std.math.atan2(a.threat_x - a.x, a.threat_z - a.z), false, 0, dt);
            }
            return;
        }
        // Each step must stay within a cell so fences are not jumped.
        var left = dt;
        while (left > 0.0) {
            const h = @min(left, 0.8 / @max(a.speed, 1.0));
            left -= h;
            if (!self.moveOne(i, a, h, out)) break;
        }
        a.y = Ground.now().roadY(a.x, a.z);
    }

    /// Days a goat or pig goes from a full drink to parched.
    pub fn thirstDays(self: *const Animals, a: *const Stock) f64 {
        return self.tune.Stock_THIRST_DAYS * nature[@intFromFloat(a.kind)].dry;
    }

    /// How much faster than its run a goat or pig goes all out, 1 once it is
    /// out of breath.
    pub fn dash(_: *const Animals, a: *const Stock) f64 {
        return if (a.has(SF.SF_BLOWN)) 1 else nature[@intFromFloat(a.kind)].sprint;
    }

    /// Lying down: the drawing folds its legs, and it sleeps off its tiredness.
    pub fn stockLies(a: *const Stock) bool {
        return (a.state == ST.ST_REST or a.state == ST.ST_WALLOW or a.state == ST.ST_SHADE) and a.speed < 0.05;
    }

    /// A step of a goat or pig's stamina and need for sleep, the same as a
    /// dinosaur's. It sprints for its life, or at the player's word.
    pub fn breathe(self: *Animals, row: usize, a: *Stock, dt: f64) void {
        const spent = &self.stock_spent.items[row];
        const pace = a.speed / self.kindOf(a).walk;
        const g = Ground.now();
        const cx = g.cellOf(a.x);
        const cz = g.cellOf(a.z);
        const swims = g.m.isWater(cx, cz) and !g.m.isBridge(cx, cz);
        const keen = !swims and if (a.has(SF.SF_CONTROLLED)) a.has(SF.SF_SPRINT) else a.state == ST.ST_FLEE;
        if (keen and pace > 1.05 and !a.has(SF.SF_BLOWN)) breath.exert(spent, dt / breath.sprint_s) else breath.ease(spent, pace, dt);
        a.put(SF.SF_BLOWN, breath.isOut(spent.*, a.has(SF.SF_BLOWN)));
        const tired = &self.stock_tired.items[row];
        if (stockLies(a)) tiredness.sleep(tired, dt) else tiredness.tire(tired, pace, a.has(SF.SF_CONTROLLED), dt, self.tune.Game_DAY_LENGTH);
        a.put(SF.SF_WINDED, tiredness.isWinded(tired.*, a.state == ST.ST_FLEE or a.state == ST.ST_DEFEND));
    }

    /// Bolting, it bears toward rough ground if some lies ahead of it: a
    /// goat up the steepest way, a pig in among the trees. It never turns
    /// back toward what it runs from.
    fn takeCover(self: *const Animals, a: *const Stock, dir_x: *f64, dir_z: *f64) void {
        const g = Ground.now();
        const ahead = 14.0;
        const from = .{ dir_x.*, dir_z.* };
        var sum = [2]f64{ 0, 0 };
        for ([_]f64{ 0, 0.5, -0.5, 1.0, -1.0 }) |turn| {
            const c = @cos(turn);
            const s = @sin(turn);
            const tx = from[0] * c + from[1] * s;
            const tz = from[1] * c - from[0] * s;
            const x = a.x + tx * ahead;
            const z = a.z + tz * ahead;
            if (!self.ok(a, x, z)) continue;
            const climb: f64 = if (nature[@intFromFloat(a.kind)].refuge == .crag) 0.5 * (g.roadY(x, z) - a.y) / ahead else 0;
            const kept = tx * @sin(a.heading) + tz * @cos(a.heading);
            // The better ways count for more. Taking only the best would make
            // it weave as the ground changes from cell to cell.
            const share = @exp(3.0 * (c + kept + 2.0 * (haven(a, g, g.cellOf(x), g.cellOf(z)) + climb)));
            sum[0] += share * tx;
            sum[1] += share * tz;
        }
        const len = hyp(sum[0], sum[1]);
        if (len <= 0) return;
        dir_x.* = sum[0] / len;
        dir_z.* = sum[1] / len;
    }

    fn moveOne(self: *Animals, row: usize, a: *Stock, dt: f64, out: *List(i32)) bool {
        const kd = self.kindOf(a);
        const rt = &self.routes.items[row];
        var want: f64 = 0.0;
        var dir_x: f64 = 0.0;
        var dir_z: f64 = 0.0;
        const flee = a.state == ST.ST_FLEE;
        const bunch = nature[@intFromFloat(a.kind)].bunch;
        if (flee) {
            var ax = a.x - a.threat_x;
            var az = a.z - a.threat_z;
            var len = hyp(ax, az);
            if (!a.has(SF.SF_THREAT) or len < 0.1) {
                ax = @sin(a.heading);
                az = @cos(a.heading);
                len = 1.0;
            }
            dir_x = ax / len;
            dir_z = az / len;
            // Pigs bolt together, each leaning toward the middle of the herd.
            // Goats don't, so they scatter.
            // With the hunter at its heels it only gets away.
            const chased = len < at_heels;
            if (!chased and bunch > 0 and a.herd > 1.0 and a.has(SF.SF_CENTER)) {
                const tx = a.center_x - a.x;
                const tz = a.center_z - a.z;
                const tl = hyp(tx, tz);
                if (tl > 2.0 and (tx * dir_x + tz * dir_z) / tl > -0.5) {
                    const nx = dir_x + tx / tl * bunch;
                    const nz = dir_z + tz / tl * bunch;
                    const nl = hyp(nx, nz);
                    if (nl > 0.0) {
                        dir_x = nx / nl;
                        dir_z = nz / nl;
                    }
                }
            }
            if (!chased) self.takeCover(a, &dir_x, &dir_z);
            want = if (a.has(SF.SF_WINDED)) kd.walk else kd.run * lerp(0.7, 1.0, a.growth) * self.dash(a);
        } else if (a.has(SF.SF_GOAL)) {
            const charge = a.state == ST.ST_DEFEND or (a.state == ST.ST_BUTT and a.has(SF.SF_RUSHING));
            var to_x: f64 = 0.0;
            var to_z: f64 = 0.0;
            var tl: f64 = 0.0;
            while (a.has(SF.SF_GOAL)) {
                const lone = rt.empty();
                const tx: f64 = if (lone) a.goal_x else rt.get(0).x;
                const tz: f64 = if (lone) a.goal_z else rt.get(0).z;
                to_x = tx - a.x;
                to_z = tz - a.z;
                tl = hyp(to_x, to_z);
                if (tl >= @as(f64, if (lone) 0.5 else 0.8)) break;
                if (lone) {
                    a.put(SF.SF_GOAL, false);
                } else {
                    rt.pop(1);
                    self.pull(a, rt);
                }
            }
            if (a.has(SF.SF_GOAL)) {
                dir_x = to_x / tl;
                dir_z = to_z / tl;
                want = if (a.has(SF.SF_WINDED)) kd.walk else if (charge) kd.run else kd.walk * @as(f64, if (a.has(SF.SF_TROT)) 2.6 else 1.0);
                // Eases up as it arrives (a charge does not).
                if (rt.empty() and !charge) want *= clamp(tl / 1.2, 0.45, 1.0);
            }
        }
        want *= self.stockVigor(row, a);
        const was = a.speed;
        const quick: f64 = if (flee) 9.0 else 3.0;
        a.speed = moveToward(was, want, quick * dt);
        if (a.speed <= 0.01 or (dir_x == 0.0 and dir_z == 0.0)) {
            a.stuck = 0.0;
            return true;
        }
        const g = Ground.now();
        const hx = g.cellOf(a.x);
        const hz = g.cellOf(a.z);
        const size = self.sizeOf(a);
        const nose = 0.45 * size;
        var dx = dir_x;
        var dz = dir_z;
        if (!self.open(a, hx, hz, dx, dz, a.speed * dt + nose)) {
            if (!flee and !a.has(SF.SF_PLANNED)) {
                // The straight line is shut: the script finds the way round.
                a.put(SF.SF_PLANNED, true);
                out.push(@intCast(row));
                out.push(1);
                return false;
            }
            // Blocked by a fence, water or a building: along it, the same way
            // round for as long as that way is open.
            var found = false;
            const sides = [2]f64{ a.side, -a.side };
            const turns = [4]f64{ 0.7, 1.3, 1.9, 2.5 };
            sides: for (sides) |side| {
                for (turns) |turn| {
                    const ang = turn * side;
                    const c = @cos(ang);
                    const s = @sin(ang);
                    const tx = dir_x * c + dir_z * s;
                    const tz = -dir_x * s + dir_z * c;
                    if (self.open(a, hx, hz, tx, tz, a.speed * dt + nose)) {
                        dx = tx;
                        dz = tz;
                        a.side = side;
                        found = true;
                        break :sides;
                    }
                }
            }
            if (!found) {
                // Cornered.
                a.speed = moveToward(a.speed, 0.0, 12.0 * dt);
                a.stuck = tm.add(a.stuck, dt);
                if (a.stuck > 1.5 and !flee) {
                    self.giveUp(row, a);
                    out.push(@intCast(row));
                    out.push(2);
                }
                return true;
            }
            if (!flee) a.stuck += dt * 0.6;
        }
        // It turns as an animal does and walks the way it faces.
        self.turnStock(row, std.math.atan2(dx, dz), want > kd.walk * 1.5, a.speed, dt);
        const fx = @sin(a.heading);
        const fz = @cos(a.heading);
        const through = throughTurn(fx, fz, dx, dz);
        a.speed = moveToward(was, want * through, quick * dt);
        var go = a.speed;
        if (go > 0.0 and self.open(a, hx, hz, fx, fz, go * dt + nose)) {
            a.x += fx * go * dt;
            a.z += fz * go * dt;
            a.phase += go * dt / @as(f64, if (a.speed > 2.0) 0.9 else 0.55) / size;
        } else {
            go = 0.0;
        }
        if (go < want * 0.25) {
            a.stuck = tm.add(a.stuck, dt);
            if (a.stuck > 2.0) {
                if (flee) {
                    a.side = -a.side;
                    a.stuck = 0.0;
                } else {
                    self.giveUp(row, a);
                    out.push(@intCast(row));
                    out.push(2);
                }
            }
        } else {
            a.stuck = @max(0.0, a.stuck - dt * 2.0);
        }
        return true;
    }

    // --- Livestock: what the script asks for at a decision ---

    /// Stock._keep_clear's look at the dinosaurs about: a big animal coming
    /// its way, one running past, or a carnivore that is not hunting. It
    /// bolts, keeps its distance or steps aside (`ACT`, with the dinosaur's
    /// row above ACT_SHIFT), or does nothing (0).
    pub fn keepClear(self: *Animals, row: usize, a: *Stock) u32 {
        const t = &self.tune;
        var it = self.index.near(a.x, a.z, 26.0);
        while (it.next()) |e| {
            if (e.kind() != sp.DINO) continue;
            const d = self.dinoRow(e.row());
            const df = self.dinoBits(d, Ground.now()); // what it is doing now
            if (df & (sp.GONE | sp.DEAD | sp.CARRIED | sp.ASLEEP | sp.IN_WATER) != 0) continue;
            var off_x = a.x - d.x;
            var off_z = a.z - d.z;
            var dist = hyp(off_x, off_z);
            if (dist > 26.0 or @as(f64, @floatFromInt(self.dino_region.items[e.row()])) != a.region) continue;
            if (dist < 0.05) {
                off_x = @sin(a.heading);
                off_z = @cos(a.heading);
                dist = 1.0;
            }
            const away_x = off_x / dist;
            const away_z = off_z / dist;
            const girth = d.girth;
            const who: u32 = @as(u32, @intCast(e.row())) << ACT.ACT_SHIFT;
            // Something big running close by: they bolt from it.
            if (d.speed > d.walk * 1.5 and dist < t.Stock_BOLT_REACH + girth * 2.5 and (df & sp.CARNIVORE != 0 or girth > 0.9)) {
                alarm(a, d.x, d.z, 2.5, 0.0);
                a.state = ST.ST_FLEE;
                self.stop(row, a);
                a.put(SF.SF_HEAD_DOWN, false);
                return ACT.ACT_BOLT | who;
            }
            // A carnivore that is not after them: kept at a distance.
            const room = t.Stock_WARY + girth * 2.0;
            if (df & sp.CARNIVORE != 0 and d.growth > 0.3 and df & sp.DOZING == 0 and dist < room) {
                const go = self.headFor(row, a, a.x + away_x * (room - dist + 3.0), a.z + away_z * (room - dist + 3.0), dist < room * 0.5);
                if (go != 0) {
                    a.state = ST.ST_WARY;
                    return ACT.ACT_WARY | who | (if (go == 2) @as(u32, ACT.ACT_PLAN) else 0);
                }
            }
            // A big animal walking at it: out of its way, to the side it is on.
            if (d.speed > 0.3 and dist < girth * 2.0 + 3.0) {
                const fx = @sin(d.heading);
                const fz = @cos(d.heading);
                if (fx * away_x + fz * away_z > 0.3) {
                    var sx = fz;
                    var sz = -fx;
                    if (sx * off_x + sz * off_z < 0.0) {
                        sx = -sx;
                        sz = -sz;
                    }
                    const step = girth * 2.0 + 3.0 - @abs(sx * off_x + sz * off_z);
                    var go = self.headFor(row, a, a.x + sx * step, a.z + sz * step, true);
                    if (go == 0) go = self.headFor(row, a, a.x - sx * step, a.z - sz * step, true);
                    if (go != 0) {
                        a.state = ST.ST_ASIDE;
                        return ACT.ACT_ASIDE | who | (if (go == 2) @as(u32, ACT.ACT_PLAN) else 0);
                    }
                }
            }
        }
        return ACT.ACT_NONE;
    }

    /// Not on top of one another, whatever herd the other is of: steps off
    /// one of its kind that stands too close.
    pub fn makeRoom(self: *Animals, row: usize, a: *Stock) u32 {
        const kind: u32 = @intFromFloat(a.kind);
        const size = self.sizeOf(a);
        var seen: usize = 0;
        var out: u32 = ACT.ACT_NONE;
        var it = self.index.near(a.x, a.z, 1.6);
        while (it.next()) |e| {
            if (e.kind() != kind or e.row() == row) continue;
            const o = self.stockRow(e.row());
            if (bits(o.flags) & (SF.SF_GONE | SF.SF_DEAD) != 0 or o.region != a.region) continue;
            var off_x = a.x - o.x;
            var off_z = a.z - o.z;
            var len = hyp(off_x, off_z);
            if (len >= 1.6) continue;
            seen += 1;
            if (len < 0.75 * @max(size, self.sizeOf(o)) and (a.number > o.number or o.has(SF.SF_GOAL))) {
                if (len < 0.05) {
                    var r = self.random(row, 11);
                    const ang = r.float() * TAU;
                    off_x = @sin(ang);
                    off_z = @cos(ang);
                    len = 1.0;
                }
                a.state = ST.ST_GRAZE;
                out = ACT.ACT_STAYED;
                const go = self.headFor(row, a, a.x + off_x / len * 1.3, a.z + off_z / len * 1.3, false);
                if (go != 0) return ACT.ACT_MOVED | (if (go == 2) @as(u32, ACT.ACT_PLAN) else 0);
            }
            if (seen >= 6) break;
        }
        return out;
    }

    /// Alone: back to its herd, or to the nearest of its kind it can reach
    /// within `reach` meters. 0 if there is none.
    pub fn rejoin(self: *Animals, row: usize, a: *Stock, reach: f64) u32 {
        const g = Ground.now();
        var best: ?*Stock = null;
        var best_d = std.math.inf(f64);
        // The nearest of its herd, wherever it is.
        var i: usize = 0;
        while (i < self.stock.slots) : (i += 1) {
            if (self.s_live[i] == 0 or i == row) continue;
            const o = self.stockRow(i);
            if (o.kind != a.kind or o.band != a.band or o.region != a.region or bits(o.flags) & (SF.SF_DEAD | SF.SF_GONE) != 0) continue;
            const d2 = (o.x - a.x) * (o.x - a.x) + (o.z - a.z) * (o.z - a.z);
            if (d2 < best_d) {
                best_d = d2;
                best = o;
            }
        }
        if (best == null) {
            const kind: u32 = @intFromFloat(a.kind);
            const mine = g.regionOf(a.x, a.z);
            best_d = reach * reach;
            var it = self.index.near(a.x, a.z, reach);
            while (it.next()) |e| {
                if (e.kind() != kind or e.row() == row) continue;
                const o = self.stockRow(e.row());
                if (bits(o.flags) & (SF.SF_GONE | SF.SF_DEAD) != 0) continue;
                const d2 = (o.x - a.x) * (o.x - a.x) + (o.z - a.z) * (o.z - a.z);
                if (d2 < best_d and g.regionOf(o.x, o.z) == mine) {
                    best_d = d2;
                    best = o;
                }
            }
        }
        const o = best orelse return ACT.ACT_NONE;
        a.state = ST.ST_REJOIN;
        const go = self.headFor(row, a, o.x, o.z, true);
        if (go == 0) return ACT.ACT_STAYED;
        return ACT.ACT_MOVED | (if (go == 2) @as(u32, ACT.ACT_PLAN) else 0);
    }

    /// Head down on the grass where it stands, for `days`: eats what its
    /// hunger and the patch allow. Its hunger afterward, with 2 added if the
    /// patch gave next to nothing (nothing here: it looks up).
    pub fn eat(self: *Animals, a: *Stock, days: f64) f64 {
        const g = Ground.now();
        const kd = self.kindOf(a);
        const share = kd.eat * self.sizeOf(a);
        const bite = @min(a.hunger, days / self.tune.Stock_MEAL_DAYS);
        const got = self.grass().graze(g, g.cellOf(a.x), g.cellOf(a.z), bite * share);
        a.hunger = @max(0.0, a.hunger - got / share);
        return a.hunger + @as(f64, if (got < bite * 0.2 * share) 2.0 else 0.0);
    }

    /// What a thirsty animal asks of the shore (`bank`). Each kind's own ways
    /// are the fields: how far it walks, a bank it gave up on, and how a herd
    /// spreads along the shore (a goat's or pig's number, dinosaurs' banks
    /// others have taken and a companion's bank).
    pub const BankAsk = struct {
        x: f64, // where it stands
        z: f64,
        region: i32,
        reach: f64 = std.math.inf(f64), // meters it will walk to water
        bad_x: i32 = -1000, // center of the two-cell neighborhood it tries to avoid
        bad_z: i32 = -1000,
        body: []const map_zig.Shape = &.{}, // the dinosaur's standing pose
        refused: []const i64 = &.{}, // cells it will not route to from here
        any: bool = false, // checking for drinking water only: stop at the first usable bank
        spread: i64 = -1, // its number: 0-120 m² more for some banks than others, so a herd spreads; -1 none
        rest_grade: ?f64 = null, // only voluntary rests need a level stance
        mud: bool = false,
        near: i64 = -1, // a companion's bank: two cells² further a cell² away from it; -1 none
        busy: []const i64 = &.{}, // banks others drink at or make for
        room: f64 = 0, // meters it keeps from those, 0: just not the same bank
        danger: []const Danger = &.{}, // a bank is this much farther than it is, also for its reach
        held: []const Danger = &.{}, // drinkers it can't push aside: no bank within `reach` of one will do
        foul: f64 = 0, // meters farther that the foulest water counts. Never out of reach
        known: []const Danger = &.{}, // good water it knows. Any other counts as `cost` farther, but never out of reach
        aware: ?[]const Danger = null, // the only places whose banks it can know of, null for the whole shore
    };

    /// The bank a thirsty animal drinks at: of its region's shore cells
    /// (ParkMap.drink_shore: any bank in a park, fresh water in a reserve)
    /// the nearest where it can drink (`byWater`), within its reach, weighed
    /// by `ask`. The cell's index, or -1. Goats, pigs and dinosaurs alike.
    pub fn bank(self: *Animals, ask: BankAsk) i64 {
        const DETOUR = 10.0; // meters it goes farther along the shore for room to drink
        const g = Ground.now();
        const n = g.n();
        if (n <= 0) return -1;
        const info = g.m.regionInfo(ask.region) orelse return -1;
        const shore = if (self.env.reserve) info.fresh else info.shore;
        var best: i64 = -1;
        // The preferences below choose among the banks within reach. They
        // never put the only one out of reach.
        const most = ask.reach * ask.reach;
        var best_d = std.math.inf(f64);
        const occupied: f64 = 100.0; // same spacing around an approach that failed as around another drinker
        for (shore) |i| {
            if (i < 0 or i >= n * n) continue;
            const cx = @rem(i, n);
            const cz = @divTrunc(i, n);
            const bx = cx - ask.bad_x;
            const bz = cz - ask.bad_z;
            const close = bx * bx + bz * bz <= 4;
            if (close and (ask.body.len == 0 or (bx == 0 and bz == 0))) continue;
            const px = g.center(cx) - ask.x;
            const pz = g.center(cz) - ask.z;
            var dist = px * px + pz * pz;
            if (dist >= most) continue;
            // A small pond may have all its banks near a failed one.
            // Leave room where possible without sending a thirsty
            // dinosaur to the other end of the park.
            if (close) dist += occupied;
            if (dist >= best_d) continue;
            if (ask.aware) |places| for (places) |*p| {
                if (hyp(p.x - g.center(cx), p.z - g.center(cz)) < p.reach) break;
            } else continue;
            if (ask.spread >= 0) dist += @as(f64, @floatFromInt(@rem(@as(i64, i) * 7 + ask.spread * 13, 5))) * 30.0;
            if (ask.near >= 0) {
                const nx = cx - @rem(ask.near, n);
                const nz = cz - @divTrunc(ask.near, n);
                dist += 2.0 * g.cell() * g.cell() * @as(f64, @floatFromInt(nx * nx + nz * nz));
            }
            for (ask.busy) |b| {
                const ox = g.cell() * @as(f64, @floatFromInt(cx - @rem(b, n)));
                const oz = g.cell() * @as(f64, @floatFromInt(cz - @divTrunc(b, n)));
                if (b == i or ox * ox + oz * oz < ask.room * ask.room) {
                    dist += occupied + 2.0 * DETOUR * hyp(px, pz);
                    break;
                }
            }
            if (ask.danger.len > 0 or ask.known.len > 0 or ask.foul > 0) {
                const bank_x = g.center(cx);
                const bank_z = g.center(cz);
                const way = hyp(px, pz);
                var farther: f64 = 0;
                for (ask.danger) |*danger| farther += danger.at(bank_x, bank_z);
                if (way + farther >= ask.reach) continue;
                farther += for (ask.known) |*good| {
                    if (hyp(good.x - bank_x, good.z - bank_z) < good.reach) break 0;
                } else if (ask.known.len > 0) ask.known[0].cost else 0;
                if (ask.foul > 0) {
                    if (g.m.lakeAt(cx, cz)) |l| farther += ask.foul * l.foul();
                }
                dist += farther * (farther + 2 * way);
            }
            if (ask.held.len > 0 and for (ask.held) |*h| {
                if (hyp(h.x - g.center(cx), h.z - g.center(cz)) < h.reach) break true;
            } else false) continue;
            // Check only contenders. The ordinary herd preferences
            // apply to every usable bank, even if the nearest is barred.
            if (dist >= best_d or std.mem.findScalar(i64, ask.refused, i) != null) continue;
            if (ask.rest_grade) |grade| {
                if (g.m.cellSlope(cx, cz) > grade * g.cell()) continue;
            }
            const water = g.drinkEdge(cx, cz, self.env.reserve, ask.body);
            if (water < 0 or (ask.mud and !g.mudBank(g.center(cx), g.center(cz), water))) continue;
            if (ask.any) return i;
            best_d = dist;
            best = i;
        }
        return best;
    }

    /// Stock._bank_near: the nearest bank of fresh water in its region within
    /// `reach` meters where it can stand. The cell's index, or -1.
    pub fn bankNear(self: *Animals, a: *const Stock, reach: f64) i64 {
        _ = self;
        const g = Ground.now();
        const n = g.n();
        if (n <= 0) return -1;
        const info = g.m.regionInfo(@intFromFloat(a.region)) orelse return -1;
        var best: i64 = -1;
        var best_d = reach * reach;
        for (info.fresh) |i| {
            if (i < 0 or i >= n * n) continue;
            const cx = @rem(i, n);
            const cz = @divTrunc(i, n);
            const px = g.center(cx) - a.x;
            const pz = g.center(cz) - a.z;
            const dist = px * px + pz * pz;
            if (dist < best_d and g.walkable(cx, cz)) {
                best_d = dist;
                best = i;
            }
        }
        return best;
    }

    /// Stock._shade_near: the nearest cell within `r` cells of it with a tree
    /// on it, in its region, where it may stand. The cell's index, or -1.
    pub fn shadeNear(self: *Animals, a: *const Stock, r: i32) i64 {
        _ = self;
        const g = Ground.now();
        const n = g.n();
        const hx = g.cellOf(a.x);
        const hz = g.cellOf(a.z);
        var best: i64 = -1;
        var best_d: i32 = std.math.maxInt(i32);
        var dx: i32 = -r;
        while (dx <= r) : (dx += 1) {
            var dz: i32 = -r;
            while (dz <= r) : (dz += 1) {
                const cx = hx + dx;
                const cz = hz + dz;
                if (!g.inBounds(cx, cz) or g.m.treeAt(cx, cz) == 0 or !g.walkable(cx, cz)) continue;
                const reg = g.regionAt(cx, cz);
                if (reg < 0 or @as(f64, @floatFromInt(reg)) != a.region) continue;
                const d = dx * dx + dz * dz;
                if (d < best_d) {
                    best_d = d;
                    best = @as(i64, cz) * n + cx;
                }
            }
        }
        return best;
    }

    /// The nearest living goat or pig in region `r` (the region under it now):
    /// its row, or -1.
    pub fn stockNearest(self: *Animals, x: f64, y: f64, z: f64, r: i32) i64 {
        const g = Ground.now();
        var best: i64 = -1;
        var best_d = std.math.inf(f64);
        var i: usize = 0;
        while (i < self.stock.slots) : (i += 1) {
            if (self.s_live[i] == 0) continue;
            const a = self.stockRow(i);
            if (bits(a.flags) & (SF.SF_DEAD | SF.SF_GONE) != 0) continue;
            const d2 = (a.x - x) * (a.x - x) + (a.y - y) * (a.y - y) + (a.z - z) * (a.z - z);
            if (d2 < best_d and g.regionOf(a.x, a.z) == r) {
                best_d = d2;
                best = @intCast(i);
            }
        }
        return best;
    }

    /// The animal a ray from `from` along `dir` passes nearest to, within
    /// `slack` meters of its body and `reach` along the ray: its row, or -1.
    pub fn stockPick(self: *Animals, from: [3]f64, dir: [3]f64, reach: f64, slack: f64, living: bool) i64 {
        var best: i64 = -1;
        var best_t = reach;
        var i: usize = 0;
        while (i < self.stock.slots) : (i += 1) {
            if (self.s_live[i] == 0) continue;
            const a = self.stockRow(i);
            const f = bits(a.flags);
            if (f & SF.SF_GONE != 0 or (living and f & SF.SF_DEAD != 0)) continue;
            const size = self.sizeOf(a);
            const px = a.x - from[0];
            const py = a.y + 0.4 * size - from[1];
            const pz = a.z - from[2];
            const along = px * dir[0] + py * dir[1] + pz * dir[2];
            if (along <= 0.0 or along >= best_t) continue;
            const ox = px - dir[0] * along;
            const oy = py - dir[1] * along;
            const oz = pz - dir[2] * along;
            if (@sqrt(ox * ox + oy * oy + oz * oz) < slack + 0.5 * size) {
                best_t = along;
                best = @intCast(i);
            }
        }
        return best;
    }

    /// How many entries of the index within `r` of (x, z) are of `kinds` (bits
    /// `1 << kind`), with every bit of `need` and none of `skip`.
    pub fn countNear(self: *const Animals, x: f64, z: f64, r: f64, kinds: u32, need: u32, skip: u32) usize {
        var n: usize = 0;
        var it = self.index.near(x, z, r);
        const r2: f32 = @floatCast(r * r);
        while (it.next()) |e| {
            if (sp.wanted(e, kinds, need, skip | sp.GONE) and it.dist2(e) < r2) n += 1;
        }
        return n;
    }

    /// Dinosaur._look_out: which way a dinosaur at (x, z) gives ground to the
    /// dinosaurs it is about to walk into, longer the more they overlap (1
    /// at most). `skip` is the row of the one it is making for, or -1. Inside
    /// `dinoMove` the others are where they stood as it began (`d_was`): it
    /// asks this from many threads while their rows move (workstream H).
    /// Outside it (a test stepping one by hand, the script) where they stand.
    pub fn dinoShy(self: *Animals, row: usize, x: f64, z: f64, girth: f64, skip: i64) [2]f64 {
        if (self.walking) return self.steerPastNeighbors(true, row, x, z, girth, skip);
        return self.steerPastNeighbors(false, row, x, z, girth, skip);
    }

    fn steerPastNeighbors(self: *Animals, comptime walking: bool, row: usize, x: f64, z: f64, girth: f64, skip: i64) [2]f64 {
        var sx: f64 = 0;
        var sz: f64 = 0;
        const actor = self.dinoRow(row);
        var current: spacing.Snapshot = .{};
        if (!walking) current.update(actor, actor.heading, self.dino_flank.items[row]);
        const prev = if (walking) &self.d_was.items[row] else &current;
        const trunk = prev.facing(actor);
        var it = self.index.near(x, z, (girth + 6.0) * 1.1);
        while (it.next()) |e| {
            if (e.kind() != sp.DINO or e.row() == row or @as(i64, @intCast(e.row())) == skip) continue;
            if (e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
            const r = e.row();
            if (self.dino_mount.items[r] == .rider) continue;
            var live: spacing.Snapshot = .{};
            if (!walking) {
                const d = self.dinoRow(r);
                live.update(d, d.heading, self.dino_flank.items[r]);
            }
            const o = if (walking) &self.d_was.items[r] else &live;
            var dx = x - o.x;
            var dz = z - o.z;
            // Girth protects the hips. In a single-file queue or walking
            // past a feeder, the shoulders may already overlap another
            // trunk before the hips come within that radius.
            const room = (girth + o.girth) * 1.1;
            const widths = trunk.half + o.trunk.half;
            const margin = if (prev.margin < o.margin) prev.margin else o.margin;
            const reach = prev.reach + o.reach + margin;
            const dist_sq = dx * dx + dz * dz;
            if (dist_sq <= reach * reach + widths * widths and margin > 0) {
                const push = spacing.steer(trunk, o.trunk, dx, dz, row < r, widths, margin, o.still);
                sx += push[0];
                sz += push[1];
            }
            if (dist_sq >= room * room) continue;
            var d = @sqrt(dist_sq);
            if (d >= room) continue;
            if (d < 0.05) {
                const a = @as(f64, @floatFromInt(row % 628)) * 0.01;
                dx = @cos(a);
                dz = @sin(a);
                d = 1.0;
            }
            const w = (1.0 - @min(d, room) / room) / d;
            sx += dx * w;
            sz += dz * w;
        }
        const len = hyp(sx, sz);
        if (len > 1.0) {
            sx /= len;
            sz /= len;
        }
        return .{ sx, sz };
    }

    /// The body this one is deepest into, as `dinoMove` found them, or null.
    /// `skip` is the row of the one it is making for, or -1.
    fn touching(self: *Animals, row: usize, d: *const Dino) ?spacing.Contact {
        if (!self.walking) return null;
        const mine = &self.d_was.items[row];
        const trunk = mine.facing(d);
        var out: ?spacing.Contact = null;
        var it = self.index.near(d.x, d.z, (d.girth + 6.0) * 1.1);
        while (it.next()) |e| {
            const r = e.row();
            if (e.kind() != sp.DINO or r == row or @as(f64, @floatFromInt(r)) == d.skip or e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0 or self.dino_mount.items[r] == .rider) continue;
            const o = &self.d_was.items[r];
            const dx = d.x - o.x;
            const dz = d.z - o.z;
            const reach = mine.reach + o.reach + trunk.half + o.trunk.half;
            if (dx * dx + dz * dz >= reach * reach) continue;
            const c = spacing.contact(trunk, o.trunk, dx, dz, BRUSH) orelse continue;
            if (out == null or c.depth > out.?.depth) out = c;
        }
        return out;
    }

    /// Whether an animal standing still leaves this one no room at a point
    /// of its way.
    fn stoodOn(self: *Animals, row: usize, d: *const Dino, x: f64, z: f64) bool {
        if (!self.walking) return false;
        const half = self.d_was.items[row].trunk.half;
        var it = self.index.near(x, z, (d.girth + 6.0) * 1.1);
        while (it.next()) |e| {
            const r = e.row();
            if (e.kind() != sp.DINO or r == row or @as(f64, @floatFromInt(r)) == d.skip or e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0 or self.dino_mount.items[r] == .rider) continue;
            const o = &self.d_was.items[r];
            if (o.still and spacing.covers(o.trunk, half, x - o.x, z - o.z)) return true;
        }
        return false;
    }

    // --- Dinosaurs: needs, walking, drawing ---

    /// Dinosaur._update_needs for every living dinosaur: hunger and thirst
    /// grow, it ages and grows up, its timers run down, and its health goes
    /// by how it fares. Fills `d_events` with (row, `DE`) pairs for those
    /// whose script has something to do.
    /// Threads: a chunk of rows a job; each row its own (jobs.zig).
    pub fn dinoNeeds(self: *Animals, dt: f64) void {
        const Ctx = struct {
            a: *Animals,
            dt: f64,
            fn body(c: *@This(), chunk: usize, from: usize, to: usize) void {
                const out = c.a.said.of(chunk);
                for (from..to) |i| {
                    if (c.a.d_live[i] == 0) continue;
                    const what = c.a.needsOne(c.a.dinoRow(i), c.a.dino_drain.items[i], c.dt);
                    if (what != 0) {
                        out.push(@intCast(i));
                        out.push(what);
                    }
                }
            }
        };
        self.said.ready(self.dinos.slots);
        var ctx: Ctx = .{ .a = self, .dt = dt };
        jobs.each(&ctx, self.dinos.slots, Ctx.body);
        self.said.merge(&self.d_events);
    }
    pub fn needsOne(self: *Animals, d: *Dino, drain: f64, dt: f64) i32 {
        const t = &self.tune;
        const f = bits(d.flags);
        if (f & (sp.DEAD | sp.GONE) != 0) return 0;
        const st: i32 = @intFromFloat(d.state);
        const asleep = st == DS.DS_SLEEP;
        const slow: f64 = if (asleep) 0.3 else 1.0; // thirst only
        // A day's food a day, asleep or not. Asleep through a reserve's night
        // it burns less.
        const burn: f64 = if (self.env.reserve and (asleep or st == DS.DS_DOZE) and self.env.dark) t.Dinosaur_NIGHT_BURN else 1.0;
        const day = @max(1.0, t.Game_DAY_LENGTH);
        const controlled = bits(d.dflags) & DF.DF_CONTROLLED != 0;
        if (!controlled) {
            d.hunger = @min(1.0, d.hunger + burn * dt / (@max(0.01, d.meal) * day));
            d.thirst = @min(1.0, d.thirst + d.thirst_rate * dt * slow);
        }
        const day_dt = dt / day;
        d.age = tm.addDays(d.age, dt, day);
        d.beaten = tm.downDays(d.beaten, dt, day);
        d.fight_cool = tm.down(d.fight_cool, dt);
        const desperate = self.env.reserve and d.growth > 0.3 and (d.hunger > t.Dinosaur_DESPERATE or (f & sp.CARNIVORE == 0 and d.thirst > t.Dinosaur_DESPERATE));
        d.hunt_rest = @max(0.0, d.hunt_rest - dt * (if (desperate) t.Dinosaur_DESPERATE_REST else 1.0));
        d.raid_rest = tm.down(d.raid_rest, dt);
        d.prowl_t = tm.down(d.prowl_t, dt);
        d.shun_t = tm.down(d.shun_t, dt);
        d.struck_t = tm.add(d.struck_t, dt);
        d.stagger = tm.down(d.stagger, dt);
        if (d.lame > 0.0) d.lame = @max(0.0, d.lame - dt * t.Dinosaur_LAME_HEAL / day);
        var what: i32 = 0;
        if (d.growth < 1.0) {
            d.growth = @min(1.0, d.growth + day_dt / @max(0.01, d.grow));
            if (d.growth >= 1.0 or d.growth - d.shown >= 0.004) {
                d.shown = d.growth;
                what = DE.DE_GREW;
            }
        }
        // The player shares the owner's starvation and recovery rules.
        // Illness and aging still belong to the herd.
        if (d.hunger >= 1.0 or d.thirst >= 1.0) {
            if (!controlled) {
                const starve = d.thirst < 1.0;
                d.health -= if (starve) drain * dt / @max(1.0, d.starve) else dt / 90.0;
            }
        } else if (bits(d.dflags) & DF.DF_SICK != 0) {
            // In a reserve `contagion.zig` decides who dies of it.
            if (!self.env.reserve) d.health -= dt / 420.0;
        } else if (!controlled and d.hunger < 0.7 and d.thirst < 0.7) {
            d.health = @min(1.0, d.health + dt / 240.0);
        }
        if (d.health <= 0.0 or d.age > d.life) what = DE.DE_END;
        return what;
    }

    /// Reserve animals near the owner (40 m) or involved in a hunt, flight,
    /// fight, defense or swim need a decision every tick. Idle animals may update
    /// every third tick.
    fn reserveBusy(self: *const Animals, d: *const Dino) bool {
        if (bits(d.dflags) & DF.DF_CONTROLLED != 0) return true;
        const near: f64 = 40.0;
        const st: i32 = @intFromFloat(d.state);
        if (st == DS.DS_HUNT or st == DS.DS_AMBUSH) return true;
        // A carnivore eating is at a kill. A herbivore's meal is not a hunt.
        if (st == DS.DS_EAT and d.has(sp.CARNIVORE)) return true;
        if (st == DS.DS_FLEE or st == DS.DS_FIGHT or st == DS.DS_DEFEND) return true;
        if (st == DS.DS_SWIM or st == DS.DS_RETURN_BANK) return true;
        if (!self.env.player_on) return false;
        return hyp(d.x - self.env.player_x, d.z - self.env.player_z) <= near;
    }

    /// The dinosaurs whose script steps them this tick, with the game time
    /// each has waited. (row, time) pairs in `d_due`.
    /// The camera is not read (`eye`, `fwd`, `far`, `cam` stay so the call
    /// does not change): where it looks, and which graphics preset is on,
    /// must not change the run. A park steps every living dinosaur every
    /// tick. A reserve steps every living one every third tick, staggered
    /// by its number, unless it is busy (`reserveBusy`). Those keep `stag`
    /// so the walk lease stays three ticks. A carcass steps once a second
    /// either way. The first ticks follow the same rule: nothing waits for
    /// a camera to be placed.
    pub fn dinoDue(self: *Animals, dt: f64, tick: u64, eye: [3]f64, fwd: [3]f64, far: f64, cam: bool) void {
        _ = eye;
        _ = fwd;
        _ = far;
        _ = cam;
        self.d_due.clear();
        var i: usize = 0;
        while (i < self.dinos.slots) : (i += 1) {
            if (self.d_live[i] == 0) continue;
            const d = self.dinoRow(i);
            const f = bits(d.flags);
            if (f & sp.GONE != 0) continue;
            d.owed = tm.add(d.owed, dt);
            const turn = tick +% @as(u64, @intFromFloat(@max(0.0, d.number)));
            d.stag = 0.0;
            if (f & sp.DEAD != 0) {
                if (turn % 15 != 0) continue;
            } else if (self.env.reserve and !self.reserveBusy(d)) {
                d.stag = 1.0;
                if (turn % 3 != 0) continue;
            }
            self.d_due.push(@floatFromInt(i));
            self.d_due.push(@floatCast(d.owed));
            d.owed = 0.0;
        }
    }

    /// Its script hands over the way it walks: `n` waypoints left and the
    /// first two of them, and how it goes (`GO`). Good for this tick, or for
    /// three when it lives in steps of three.
    pub fn dinoGo(_: *Animals, d: *Dino, n: f64, w0x: f64, w0z: f64, w1x: f64, w1z: f64, go: f64) void {
        // A waypoint somewhere else (a new way, not the same one handed over
        // again): it starts afresh at working its way there. Standing still
        // passes zeros; that resets only when the old waypoint was not already
        // the origin, and a script that repeats the same waypoint does not.
        if (hyp(w0x - d.w0x, w0z - d.w0z) > 1.0) freshWay(d);
        d.route_n = n;
        d.w0x = w0x;
        d.w0z = w0z;
        d.w1x = w1x;
        d.w1z = w1z;
        d.wn = @min(n, 2.0);
        d.go = go;
        d.lease = if (d.stag != 0.0) 3.0 else 1.0;
    }

    /// Every dinosaur on its feet walks its way for a tick (Dinosaur._move).
    /// Fills `d_events` with (row, `DE`) pairs: waypoints reached, the way blocked.
    /// Threads: a chunk of rows a job (jobs.zig). A dinosaur walks by its own
    /// row; the others it steers round are where they stood as the walking
    /// began (`d_was`, `dinoShy`), never their rows, which other chunks are
    /// moving.
    pub fn dinoMove(self: *Animals, dt: f64) void {
        const Ctx = struct {
            a: *Animals,
            dt: f64,
            g: Ground,
            fn body(c: *@This(), chunk: usize, from: usize, to: usize) void {
                const out = c.a.said.of(chunk);
                for (from..to) |i| {
                    if (c.a.d_live[i] == 0) continue;
                    const d = c.a.dinoRow(i);
                    if (d.lease <= 0.0) continue;
                    d.lease -= 1.0;
                    const what = c.a.walkOne(d, i, c.dt, c.g);
                    if (what != 0) {
                        out.push(@intCast(i));
                        out.push(what);
                    }
                }
            }
        };
        self.said.ready(self.dinos.slots);
        self.d_was.grow(self.dinos.slots, .{});
        for (self.d_live[0..self.dinos.slots], 0..) |live, i| {
            if (live == 0) continue;
            const d = self.dinoRow(i);
            self.d_was.items[i].update(d, d.pheading, self.dino_flank.items[i]);
        }
        self.walking = true;
        defer self.walking = false;
        var ctx: Ctx = .{ .a = self, .dt = dt, .g = Ground.now() };
        jobs.each(&ctx, self.dinos.slots, Ctx.body);
        self.said.merge(&self.d_events);
    }
    /// One dinosaur's walking for `dt`, in steps short enough that it steers
    /// and reaches its waypoints as it would at a good frame rate.
    pub fn walkOne(self: *Animals, d: *Dino, row: usize, dt: f64, g: Ground) i32 {
        const f = bits(d.flags);
        if (f & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) return 0;
        if (@as(i32, @intFromFloat(d.state)) == DS.DS_SLEEP) return 0;
        var what: i32 = 0;
        var left = dt;
        const x0 = d.x;
        const z0 = d.z;
        const h0 = d.heading;
        const was = d.turn;
        const planned = self.footwork.items[row].active();
        defer gait.note(x0, z0, h0, was, d, dt, planned or self.footwork.items[row].active());
        defer d.turn = if (dt > 0.0) wrapPi(d.heading - h0) / dt else 0.0;
        const wg = if (row < self.dino_wet.len) g.crossing(self.dino_wet.items[row]) else g;
        while (left > 0.0) {
            const h = @min(left, self.tune.Dinosaur_STEER / @max(d.speed, 3.0));
            left -= h;
            what = self.walkStep(d, row, h, wg, what);
        }
        return what;
    }
    /// The most a neck or tail bends at its joint to keep off a fence, radians
    /// either way (Dinosaur.BODY_BEND).
    const BODY_BEND: f64 = 1.0;
    /// The half width of the tail's root, the only part of it that meets
    /// fences in the simulation, meters.
    const TAIL_ROOT: f64 = 0.05;
    /// A dinosaur's body as map.zig `Shape`s in `out`, its neck and tail at
    /// their bends, or none before its script has sized it.
    pub fn bodyOf(d: *const Dino, out: *[3]map_zig.Shape) []map_zig.Shape {
        if (d.trunk_front <= 0.0) return out[0..0];
        out[0] = .{ .front = d.trunk_front, .back = d.trunk_back, .half = d.trunk_half, .round = 0.0, .pivot = 0.0, .angle = 0.0, .most = 0.0 };
        out[1] = .{ .front = d.head_front - d.neck_at, .back = 0.0, .half = d.head_half, .round = 0.0, .pivot = d.neck_at, .angle = d.neck_bend, .most = BODY_BEND };
        // The tail is flexible (Matt, 2026-12-19): it curls around a fence
        // in the drawing (dino_rig.zig `curl`) instead of blocking a turn
        // as a stiff lever. Only its root at the hips counts here. A stiff
        // tail, even a third of it, made animals back and crab out of jams.
        out[2] = .{ .front = 0.0, .back = 0.0, .half = TAIL_ROOT, .round = 0.0, .pivot = -d.tail_at, .angle = 0.0, .most = 0.0 };
        return out[0..3];
    }
    /// Moves it to (x, z) facing `h` as far as its body lets it
    /// (map.zig `bodyStep`, its neck and tail bending to make room), the
    /// share of the way it went; with no body, the whole way.
    pub fn bodyTo(g: Ground, d: *Dino, body: []map_zig.Shape, fences: *const map_zig.Fences, x: f64, z: f64, h: f64) f64 {
        if (body.len == 0) {
            d.x = x;
            d.z = z;
            d.heading = h;
            return 1.0;
        }
        const turn = map_zig.wrapPi(h - d.heading);
        const f = g.m.bodyStep(fences, d.x, d.z, d.heading, x, z, h, body);
        d.x += (x - d.x) * f;
        d.z += (z - d.z) * f;
        d.heading += turn * f;
        d.neck_bend = body[1].angle;
        d.tail_bend = body[2].angle;
        return f;
    }
    /// The fences that could meet its body moving up to `go` meters.
    pub fn fencesNear(g: Ground, d: *const Dino, body: []const map_zig.Shape, go: f64, out: *map_zig.Fences) void {
        out.n = 0;
        out.full = false;
        var reach: f64 = 0.0;
        for (body) |b| reach = @max(reach, b.reach());
        if (body.len > 0) g.m.gatherFences(d.x - go, d.z - go, d.x + go, d.z + go, reach, map_zig.BODY_ALL, out);
    }
    /// The waypoint ahead is done: on to the next.
    fn popWaypoint(d: *Dino) void {
        d.route_n -= 1.0;
        d.wn -= 1.0;
        d.w0x = d.w1x;
        d.w0z = d.w1z;
        freshWay(d);
    }
    /// Count real headway even across a change of route.
    fn freshWay(d: *Dino) void {
        if (d.held <= 0.0 or hyp(d.x - d.ox, d.z - d.oz) >= 2.0) {
            d.held = 0.0;
            d.best = 0.0;
            d.ox = d.x;
            d.oz = d.z;
        } else d.best = 0.0;
    }
    /// Turns it by `by` radians, as far as its body clears the fences on the
    /// way round (its nose and tail sweep wide: every pose between is weighed).
    /// The share of the turn it made.
    fn turnBy(d: *Dino, g: Ground, body: []map_zig.Shape, fences: *const map_zig.Fences, by: f64) f64 {
        if (by == 0.0) return 1.0;
        return bodyTo(g, d, body, fences, d.x, d.z, d.heading + by);
    }
    /// How fast it may turn, radians a second. A long animal turns slowly
    /// (Matt, 2026-12-19: bodies pivoted at their middle and heads swung
    /// from side to side): its nose and tail tip may sweep sideways only so
    /// fast, by how quick its species is on its feet, quicker in a hurry,
    /// and faster as it walks on and the turn becomes a curve. Never more
    /// than its agility.
    pub fn turnCap(d: *const Dino, run: bool, speed: f64) f64 {
        return tipCap(@max(d.head_front, d.tail_back * TAIL_SWING, REACH_LEAST), d.run, clamp(3.4 - d.girth * 0.55, 1.5, 3.2), run, speed);
    }
    /// `turnCap` for any animal, goats and pigs too (`turnStock`), by its
    /// `reach` in meters from the middle it turns about, the running speed
    /// of its kind and its agility.
    pub fn tipCap(reach: f64, top: f64, agility: f64, run: bool, speed: f64) f64 {
        const still = @max(TIP_LEAST, TIP_QUICK * top) * (if (run) TIP_HURRY else 1.0);
        return @min(agility * (if (run) @as(f64, 0.8) else 1.0), (still + TIP_PACE * @abs(speed)) / reach);
    }
    /// The nose's sideways speed in a turn on the spot, m/s: this share of
    /// its running speed, at least TIP_LEAST, TIP_HURRY times that when it
    /// runs; and what each m/s of pace adds to it.
    const TIP_QUICK: f64 = 0.4;
    const TIP_LEAST: f64 = 2.0;
    const TIP_HURRY: f64 = 1.5;
    const TIP_PACE: f64 = 0.8;
    /// The tail lags and curls, so its tip counts for this much of its length.
    const TAIL_SWING: f64 = 0.6;
    const REACH_LEAST: f64 = 1.5;
    /// A turn gathers and loses pace like a stride: full rate in a third of a
    /// second (TURN_GAIN times its cap a second), and it eases off as the
    /// heading comes round instead of stopping dead.
    const TURN_GAIN: f64 = 3.0;
    const TURN_AIM: f64 = 3.0;
    /// The turn rate for this step toward a heading `diff` radians away.
    pub fn steerRate(d: *const Dino, diff: f64, cap: f64, dt: f64) f64 {
        return steer(d.turn, diff, cap, dt);
    }
    /// The same for any animal that turned at `turn` radians a second.
    pub fn steer(turn: f64, diff: f64, cap: f64, dt: f64) f64 {
        const accel = cap * TURN_GAIN;
        const most = @min(cap, @sqrt(2.0 * accel * @abs(diff)), @abs(diff) * TURN_AIM);
        const want = if (diff < 0.0) -most else most;
        return moveToward(clamp(turn, -cap, cap), want, accel * dt);
    }
    /// Turns one that stands toward `heading`, hurried as at a run. The one
    /// way to turn on the spot, for the AI and the player. False once a fence
    /// stops it.
    pub fn turnOnSpot(d: *Dino, g: Ground, body: []map_zig.Shape, fences: *const map_zig.Fences, heading: f64, dt: f64) bool {
        const rate = steerRate(d, wrapPi(heading - d.heading), turnCap(d, true, d.speed), dt);
        const turned = turnBy(d, g, body, fences, rate * dt);
        d.turn = rate * turned;
        if (@abs(rate * dt) < 1e-6 or turned >= 0.1) return true;
        d.turn = 0;
        return false;
    }
    /// Sliding round a shore on open ground. With a fence within reach,
    /// the body planner instead checks the whole step before it turns.
    fn shoreStep(d: *Dino, g: Ground, body: []map_zig.Shape, fences: *const map_zig.Fences, most: f64, turn_most: f64) f64 {
        const ax = d.w0x - d.x;
        const az = d.w0z - d.z;
        const dist = hyp(ax, az);
        if (dist < 0.05 or most <= 0.0) return 0.0;
        const toward = std.math.atan2(ax, az);
        const side: f64 = if (wrapPi(toward - d.heading) >= 0.0) 1.0 else -1.0;
        for ([_]f64{ 0.35, -0.35, 0.7, -0.7, 1.05, -1.05 }) |k| {
            const h = d.heading + k * side;
            const fx = @sin(h);
            const fz = @cos(h);
            if ((fx * ax + fz * az) / dist < 0.2) continue;
            const s = @min(most, 0.5);
            const nx = d.x + fx * s;
            const nz = d.z + fz * s;
            if (!g.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(nx), g.cellOf(nz))) continue;
            // It slides along the shore and comes round to face that way
            // at its own turning pace.
            const face = d.heading + clamp(wrapPi(h - d.heading), -turn_most, turn_most);
            _ = bodyTo(g, d, body, fences, d.x, d.z, face);
            const went = hyp(nx - d.x, nz - d.z);
            _ = bodyTo(g, d, body, fences, nx, nz, d.heading);
            return went;
        }
        return 0;
    }

    fn blocked(d: *Dino, g: Ground, what: i32) i32 {
        d.speed = 0;
        d.route_n = 0;
        d.wn = 0;
        d.held = 0;
        freshWay(d);
        d.y = g.standY(d.x, d.z);
        return what | DE.DE_BLOCKED;
    }

    pub fn walkStep(self: *Animals, d: *Dino, row: usize, dt: f64, g: Ground, so_far: i32) i32 {
        const t = &self.tune;
        var what = so_far;
        var want: f64 = 0.0;
        const plan = &self.footwork.items[row];
        const st: i32 = @intFromFloat(d.state);
        const rampage = st == DS.DS_RAMPAGE; // deliberately meeting the fence to attack it
        if (plan.active() and (rampage or !plan.matches(d, g))) plan.* = .{};
        // Its body and the fences it could meet this step.
        var shapes: [3]map_zig.Shape = undefined;
        const body = bodyOf(d, &shapes);
        var fences: map_zig.Fences = .{};
        fencesNear(g, d, body, (@max(d.speed, d.run) + 2.0) * dt + 0.5, &fences);
        d.fence_seen = 1.0 + @as(f64, @floatFromInt(fences.n));
        // Over a fence already (a save from before bodies, a fence put up
        // across it): it is set down at the nearest place its body is clear.
        d.free_t = tm.sub(d.free_t, dt);
        if (body.len > 0 and fences.n > 0 and d.free_t <= 0.0 and g.m.depthAmong(&fences, d.x, d.z, @sin(d.heading), @cos(d.heading), body) > 0.0) {
            if (freeBody(d, g)) {
                plan.* = .{};
                _ = bodyOf(d, body[0..3]);
                fencesNear(g, d, body, (@max(d.speed, d.run) + 2.0) * dt + 0.5, &fences);
            } else d.free_t = 5.0;
        }
        d.shy_t = tm.sub(d.shy_t, dt);
        if (d.shy_t <= 0.0) {
            d.shy_t = 0.25;
            const v = self.dinoShy(row, d.x, d.z, d.girth, @intFromFloat(d.skip));
            d.shy_x = v[0];
            d.shy_z = v[1];
        }
        const shy = d.shy_x != 0.0 or d.shy_z != 0.0;
        // One held up for long by others squeezes past them, sooner if it is
        // hungry, thirsty or on its way to drink, so that nobody goes
        // without water in a crowd.
        const pressing = st == DS.DS_TO_WATER or @max(d.hunger, d.thirst) > PRESSING;
        const held = d.held;
        const played = bits(d.dflags) & DF.DF_CONTROLLED != 0;
        const held_up = !played and held > @as(f64, if (pressing) SQUEEZE_SOON else SQUEEZE_AFTER);
        // It walks round another's body, not through it. The player's own
        // animal goes where the player sends it.
        const beside = if (shy and !rampage and !played) self.touching(row, d) else null;
        const against = if (held_up) null else beside;
        // Once it squeezes past it keeps on until it is clear.
        const squeezing = held_up and beside != null;
        defer if (squeezing and d.route_n > 0.0) {
            d.held = @max(d.held, held);
        };
        // Past the two waypoints it knows it waits for its script to say more.
        const known = d.route_n > 0.0 and d.wn > 0.0;
        const go = bits(d.go);
        const turning = !known and go & GO.GO_FACE != 0;
        if (!known and !turning and d.speed < 0.01 and !shy) return what; // standing still with room round it
        const gain = clamp(6.5 / (0.5 + d.girth), t.Dinosaur_QUICK_LEAST, t.Dinosaur_QUICK_MOST);
        const brake = if (gain < t.Dinosaur_QUICK_MOST) @max(gain * t.Dinosaur_BRAKE, 2.0) else gain;
        const run = go & GO.GO_RUN != 0;
        const agility = turnCap(d, run, d.speed);
        var motion = body_route.Motion{ .dt = dt, .speed = d.speed, .pace = d.walk, .agility = agility, .gain = gain, .brake = brake, .rate = d.turn, .accel = agility * TURN_GAIN };
        var dist: f64 = 0.0;
        if (known) {
            dist = hyp(d.w0x - d.x, d.w0z - d.z);
            // On open ground it looks a little way down its route and
            // steers for that, so the bends between cells become one curve
            // instead of a zigzag it swings its head along.
            const lead = clamp(0.5 * @max(d.head_front, 2.0), LEAD_LEAST, LEAD_MOST);
            var aim_x = d.w0x;
            var aim_z = d.w0z;
            var past = false;
            if (fences.n == 0 and d.wn > 1.0 and !rampage and dist < lead) {
                const sx = d.w1x - d.w0x;
                const sz = d.w1z - d.w0z;
                const seg = hyp(sx, sz);
                if (seg > 1.0e-6) {
                    const k = @min(seg, lead - dist) / seg;
                    const cx = d.w0x + sx * k;
                    const cz = d.w0z + sz * k;
                    if (g.clear(d.x, d.z, cx, cz)) {
                        aim_x = cx;
                        aim_z = cz;
                        past = hyp(d.w1x - d.x, d.w1z - d.z) < seg;
                    }
                }
            }
            // At a run it can miss a point by more than the reach it arrives
            // within. Once beside or behind it, it carries on to the next one
            // instead of circling back.
            if (!past and fences.n == 0 and d.wn > 1.0 and !rampage and d.speed > d.walk and dist < 2.0 * d.speed / agility and
                (d.w0x - d.x) * @sin(d.heading) + (d.w0z - d.z) * @cos(d.heading) <= 0.0 and
                g.clear(d.x, d.z, d.w1x, d.w1z)) past = true;
            // A point of its way under an animal that stands there cannot be
            // reached. It makes for the next one and goes round, or stops
            // short of the last one. A drinker needs its bank, a carnivore its
            // carcass.
            if (!past and shy and !held_up and !played and fences.n == 0 and !rampage and self.stoodOn(row, d, d.w0x, d.w0z)) {
                if (d.wn > 1.0) past = g.clear(d.x, d.z, d.w1x, d.w1z) else past = d.route_n == 1.0 and st != DS.DS_TO_WATER and st != DS.DS_HUNT and
                    (st != DS.DS_TO_FOOD or bits(d.flags) & sp.CARNIVORE == 0) and dist < d.trunk_front + 2.0;
            }
            const tx = aim_x - d.x;
            const tz = aim_z - d.z;
            const aim = hyp(tx, tz);
            // A scattered point can be within reach before the feet enter
            // its cell. Beside a fence that can cut the corner into water.
            const entered = g.cellOf(d.x) == g.cellOf(d.w0x) and g.cellOf(d.z) == g.cellOf(d.w0z);
            const near = fences.n > 0 and body.len > 0 and !rampage;
            // A turn between two end posts needs the full width of
            // the opening. Walk to the planned point before turning.
            const opening = near and !plan.active() and
                (body_route.byOpening(g, d.x, d.z) or body_route.byOpening(g, d.w0x, d.w0z));
            if ((dist < 0.8 or past) and !plan.active() and !opening and (fences.n == 0 or entered)) {
                popWaypoint(d);
                what += 1;
            } else if (!plan.active() and wayThrough(d, g)) {
                return blocked(d, g, what);
            } else {
                // A dinosaur the player runs is a little faster than its
                // own top speed (Matt, 2026-12-20).
                const top = (if (bits(d.dflags) & DF.DF_CONTROLLED != 0) d.run * PLAYED_RUN else d.run) *
                    (if (go & GO.GO_SPRINT != 0 and bits(d.dflags) & DF.DF_BLOWN == 0) SPRINT else 1) *
                    (if (g.wet.ashore < 1 and !g.m.isWater(g.cellOf(d.x), g.cellOf(d.z))) g.wet.ashore else 1);
                want = if (run and bits(d.dflags) & DF.DF_WINDED == 0) top else d.walk * (if (go & GO.GO_STALK != 0) t.Dinosaur_STALK_PACE else 1.0);
                want *= lerp(0.6, 1.0, d.growth) * (if (bits(d.dflags) & DF.DF_SICK != 0) SICK_PACE else 1.0) * self.vigorOf(d);
                // The player's own keeps its run until Matt says otherwise.
                if (run and bits(d.dflags) & DF.DF_CONTROLLED == 0) want *= footing(d, g);
                if (d.stagger > 0.0) want *= 1.0 - t.Dinosaur_STAGGER_SLOW * clamp(d.stagger / 0.4, 0.0, 1.0);
                // Steers round animals in its way instead of walking through
                // them, and slows while it is close to one ahead.
                var ax = tx / @max(1.0e-9, aim);
                var az = tz / @max(1.0e-9, aim);
                if (shy and !held_up and !(played and run)) {
                    const ahead = -(d.shy_x * ax + d.shy_z * az); // > 0: they are in front
                    const give: f64 = if (pressing) 1.2 else 2.2;
                    ax += d.shy_x * give;
                    az += d.shy_z * give;
                    // Beside it, it turns along its side instead of leaning on it.
                    if (against) |c| {
                        const into = @min(0.0, ax * c.x + az * c.z);
                        ax -= c.x * into;
                        az -= c.z * into;
                    }
                    const len = hyp(ax, az);
                    if (len > 1.0e-9) {
                        ax /= len;
                        az /= len;
                    }
                    const slow: f64 = if (run) 0.2 else if (pressing) 0.4 else 0.8;
                    want *= 1.0 - slow * clamp(ahead, 0.0, 1.0);
                }
                const diff = wrapPi(std.math.atan2(ax, az) - d.heading);
                motion.pace = want;
                // Headway: the distance to a moving target, otherwise
                // actual displacement when pinned against a fence.
                const chase = st == DS.DS_HUNT or st == DS.DS_FLEE or st == DS.DS_FIGHT or rampage;
                if (fences.n == 0 or chase) {
                    if (d.best == 0.0 or dist < d.best - 0.5) {
                        d.best = dist;
                        d.held = 0.0;
                    } else d.held = tm.add(d.held, dt);
                } else {
                    if (d.held <= 0.0) {
                        d.ox = d.x;
                        d.oz = d.z;
                    }
                    if (hyp(d.x - d.ox, d.z - d.oz) >= 2.0) {
                        d.ox = d.x;
                        d.oz = d.z;
                        d.held = 0.0;
                        d.best = dist;
                    } else {
                        d.held = tm.add(d.held, dt);
                        if (d.best == 0.0 or dist < d.best) d.best = dist;
                    }
                }
                if (d.held > HOLD_MOST + PI / turnCap(d, run, 0.0)) {
                    plan.* = .{};
                    return blocked(d, g, what);
                }

                // Turning forward toward a point behind us can carry
                // the feet out of a narrow lane. Check the whole move
                // before committing, even at a run. If steering around
                // other animals has kept us here for a half turn, give
                // the route priority as well.
                const constrained = near and !plan.active() and (opening or @abs(diff) > PI / 2.0 or
                    d.held >= PI / turnCap(d, run, 0.0) or g.m.depthAmong(&fences, d.w0x, d.w0z, ax, az, body) > 0);
                if (constrained) _ = plan.find(d, g, body, motion);
                if (plan.active()) {
                    const pops = plan.step(d, g, body, &fences, motion);
                    for (0..pops) |_| popWaypoint(d);
                    d.y = g.standY(d.x, d.z);
                    return what + pops;
                }
                const rate = steerRate(d, diff, agility, dt);
                const turned = turnBy(d, g, body, &fences, rate * dt);
                d.turn = rate * turned;
                if (near and turned < 1.0 and !constrained and plan.find(d, g, body, motion)) {
                    d.y = g.standY(d.x, d.z);
                    return what;
                }
                const face = (@sin(d.heading) * tx + @cos(d.heading) * tz) / @max(1.0e-9, aim);
                want *= @max(0.15, face);
                // It slows to a pace whose curve reaches the point it
                // steers for instead of circling it.
                const bend = @abs(wrapPi(std.math.atan2(tx, tz) - d.heading));
                if (bend > 1.0e-3 and bend < PI / 2.0) {
                    const radius = aim / (2.0 * @sin(bend));
                    want = @min(want, @max(turnCap(d, run, want) * radius, 0.15 * d.walk));
                }
                // A long animal beside the last point of its route would go
                // round and round it at that pace. It turns nearly on the
                // spot instead, in a circle smaller than the 0.8 m it
                // arrives within.
                if (d.route_n == 1 and !chase and aim < 3 and aim * turnCap(d, run, want) < 1.99 * want * @sin(bend))
                    want = @min(want, @max(0.06, 0.4 * turnCap(d, run, 0))); // below 0.05 it counts as stuck
            }
        } else if (!(turning and played) and hyp(d.shy_x, d.shy_z) > 0.3 and (st == DS.DS_IDLE or st == DS.DS_WATCH or st == DS.DS_GREET)) {
            // Standing on top of another: turn away and take a few steps clear.
            const diff = wrapPi(std.math.atan2(d.shy_x, d.shy_z) - d.heading);
            const rate = steerRate(d, diff, agility, dt);
            d.turn = rate * turnBy(d, g, body, &fences, rate * dt);
            if (@abs(diff) < 1.0) want = d.walk * 0.5;
        } else if (turning) _ = turnOnSpot(d, g, body, &fences, d.w0x, dt);
        // Weight: gather way and pull up at the usual rates.
        if (want > 0.0 and d.route_n == 1.0 and !(st == DS.DS_HUNT or st == DS.DS_FLEE or st == DS.DS_FIGHT or st == DS.DS_DEFEND or st == DS.DS_PLAY)) {
            const room = @max(0.0, dist - 0.8);
            want = @min(want, @sqrt(2.0 * brake * room) + 0.35);
        }
        d.speed = moveToward(d.speed, want, (if (want > d.speed) gain else brake) * dt);
        if (d.speed > 0.01) {
            // In strides of under half a cell, each checked, so that a
            // running animal never passes a fence it did not touch. Its
            // middle goes cell by cell (`mayStep`), and its body is swept
            // along each stride: no part of it, nose and tail tip too, goes
            // over a fence (Matt, 2026-12-14: a Brachiosaurus's nose went
            // 10.8 m through one and its tail 4.4 m).
            var left = d.speed * dt;
            while (left > 0.0) {
                const fx = @sin(d.heading);
                const fz = @cos(d.heading);
                const stride = @min(left, t.Dinosaur_STRIDE);
                left -= stride;
                if (against) |c| {
                    // Along its side, and a little away from it, never back.
                    const facing = fx * c.x + fz * c.z;
                    const out = if (facing < 0.0) -facing else 0.0;
                    const aside = 0.35 * @min(1.0, c.depth);
                    const wx = fx + c.x * out + (c.x - fx * facing) * aside;
                    const wz = fz + c.z * out + (c.z - fz * facing) * aside;
                    const ax = d.x + wx * stride;
                    const az = d.z + wz * stride;
                    d.speed = @min(d.speed, @max(0.06, d.speed * (1.0 - out * out * 0.2)));
                    if (g.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(ax), g.cellOf(az)) and
                        bodyTo(g, d, body, &fences, ax, az, d.heading) == 1.0) continue;
                    if (out > 0.5 and fences.n == 0) {
                        d.speed = 0;
                        break;
                    }
                }
                const nx = d.x + fx * stride;
                const nz = d.z + fz * stride;
                const dry = g.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(nx), g.cellOf(nz));
                if (dry and bodyTo(g, d, body, &fences, nx, nz, d.heading) == 1.0) continue;
                d.speed = 0;
                if (d.route_n <= 0 or d.wn <= 0 or body.len == 0) break;
                if (rampage) return blocked(d, g, what);
                if (fences.n > 0) {
                    // No shortcut based on the length of its neck. The
                    // feet must get round every bend in the path.
                    motion.speed = 0;
                    if (!plan.find(d, g, body, motion)) return blocked(d, g, what);
                } else {
                    const rest = stride + left;
                    const by = shoreStep(d, g, body, &fences, rest, agility * dt);
                    if (by > 0.0) {
                        left = rest - by;
                        continue;
                    }
                }
                break;
            }
        }
        d.y = g.standY(d.x, d.z);
        return what;
    }
    const HOLD_MOST: f64 = 15.0;
    /// Seconds without headway before it pushes past the animal in its way.
    const SQUEEZE_AFTER: f64 = 8.0;
    /// The same for one this hungry or thirsty.
    const SQUEEZE_SOON: f64 = 2.0;
    const PRESSING: f64 = 0.6;
    /// How near it walks along another's side, meters.
    const BRUSH: f64 = 0.4;
    /// How far down its route it steers for on open ground, meters.
    const LEAD_LEAST: f64 = 1.5;
    const LEAD_MOST: f64 = 4.0;
    /// True when a fence lies on the straight cell walk from where it
    /// stands to its next waypoint. A pathfinder's next cell is a neighbor
    /// and is clear; a waypoint set through a fence is not. Water is not a
    /// fence: a step into it is not taken, and the headway gives the way up
    /// if the body never comes nearer. A drink route whose chord only clips
    /// the shore is still a way.
    fn wayThrough(d: *const Dino, g: Ground) bool {
        return fencedWay(g, d.x, d.z, d.w0x, d.w0z);
    }
    /// The same for any two places. A caller that sets a waypoint more than
    /// a cell away checks it here: this walk can meet a fence that the
    /// straight line of `Ground.clear` passes by.
    pub fn fencedWay(g: Ground, x0: f64, z0: f64, x1: f64, z1: f64) bool {
        var ax: i64 = g.cellOf(x0);
        var az: i64 = g.cellOf(z0);
        const bx: i64 = g.cellOf(x1);
        const bz: i64 = g.cellOf(z1);
        var n: i32 = 0;
        while ((ax != bx or az != bz) and n < 48) : (n += 1) {
            const sx: i64 = if (bx > ax) 1 else if (bx < ax) -1 else 0;
            const sz: i64 = if (bz > az) 1 else if (bz < az) -1 else 0;
            if (g.m.fenced(ax, az, ax + sx, az + sz)) return true;
            ax += sx;
            az += sz;
        }
        return ax != bx or az != bz;
    }
    /// The nearest pose to where it stands, in its own region, with its body
    /// clear of the fences (straight back first, then any way, turned a
    /// little if need be, neck and tail straight): it is put there. False if
    /// there is none within FREE_MOST meters.
    fn freeBody(d: *Dino, g: Ground) bool {
        const here = g.regionOf(d.x, d.z);
        var t = d.*;
        t.neck_bend = 0.0;
        t.tail_bend = 0.0;
        var shapes: [3]map_zig.Shape = undefined;
        const body = bodyOf(&t, &shapes);
        const turns = [_]f64{ 0.0, 0.4, -0.4, 0.8, -0.8, 1.6, -1.6, std.math.pi };
        var headings: [turns.len]f64 = undefined;
        for (turns, 0..) |turn, i| headings[i] = d.heading + turn;
        const start = map_zig.Map.Pose{ .x = d.x, .z = d.z, .heading = d.heading };
        const pose = g.m.nearestPose(start, body, map_zig.BODY_ALL, FREE_MOST, &headings, .{ .walk = here }) orelse return false;
        d.x = pose.x;
        d.z = pose.z;
        d.heading = pose.heading;
        d.neck_bend = 0.0;
        d.tail_bend = 0.0;
        return true;
    }
    const FREE_MOST: f64 = 8.0;
    /// Dinosaur.vigor: how much of its speed and strength it has, by its
    /// age (the last fifth of its life, in parks too since 2026-12-13), its health, an empty stomach and a lame leg.
    pub fn vigorOf(self: *const Animals, d: *const Dino) f64 {
        return vigorBy(d.age, d.life, d.health, d.hunger, d.thirst, 0.65) * (1.0 - self.tune.Dinosaur_LAME_SLOW * d.lame);
    }

    /// A fright at (x, y, z): every living goat and pig within `r` runs from it.
    pub fn scareNear(self: *Animals, x: f64, y: f64, z: f64, r: f64, time: f64) void {
        var i: usize = 0;
        while (i < self.stock.slots) : (i += 1) {
            if (self.s_live[i] == 0) continue;
            const a = self.stockRow(i);
            if (bits(a.flags) & (SF.SF_DEAD | SF.SF_GONE) != 0) continue;
            if ((a.x - x) * (a.x - x) + (a.y - y) * (a.y - y) + (a.z - z) * (a.z - z) < r * r) alarm(a, x, z, @max(a.scare_t, time), 0.0);
        }
    }

    // --- Livestock: drawing ---

    /// Floats an instance in a MultiMesh buffer: a 3 x 4 transform, color, custom data.
    pub const INSTANCE: usize = 20;

    /// Fill one drawing instance, easing just the head and resting pose.
    /// A viewer can pass a private copy of its row to keep rendering read-only.
    pub fn stockPose(self: *const Animals, a: *Stock, alpha: f64, step: f64, o: *[INSTANCE]f32) void {
        const kd = self.kindOf(a);
        const dead = a.has(SF.SF_DEAD);
        const s = self.sizeOf(a);
        const yaw = lerpAngle(a.pheading, a.heading, alpha);
        const c = @cos(yaw) * s;
        const sn = @sin(yaw) * s;
        var y = lerp(a.py, a.y, alpha);
        if (dead) {
            // Lies on its side.
            y = afloatDead(a.x, y, a.z, 0.3 * s) + 0.16 * s;
            o[0] = 0.0;
            o[1] = @floatCast(-c);
            o[2] = @floatCast(sn);
            o[4] = @floatCast(s);
            o[5] = 0.0;
            o[6] = 0.0;
            o[8] = 0.0;
            o[9] = @floatCast(sn);
            o[10] = @floatCast(c);
        } else {
            o[0] = @floatCast(c);
            o[1] = 0.0;
            o[2] = @floatCast(sn);
            o[4] = 0.0;
            o[5] = @floatCast(s);
            o[6] = 0.0;
            o[8] = @floatCast(-sn);
            o[9] = 0.0;
            o[10] = @floatCast(c);
        }
        o[3] = @floatCast(lerp(a.px, a.x, alpha));
        o[7] = @floatCast(y);
        o[11] = @floatCast(lerp(a.pz, a.z, alpha));
        o[12] = 1.0;
        o[13] = 1.0;
        o[14] = 1.0;
        o[15] = 1.0;
        // The stride grows with its pace and the head goes down and comes
        // up over a moment: nothing snaps.
        var stride: f64 = 0.0;
        if (!dead) stride = @max(clamp(a.speed / kd.run * 1.3, 0.0, 1.0), 0.35 * clamp(a.speed / (0.5 * kd.walk), 0.0, 1.0));
        const butting = a.state == ST.ST_BUTT;
        // Head down to graze when still, and to butt a rival on the run.
        const lowered = a.has(SF.SF_HEAD_DOWN) and !dead and (a.speed < 0.05 or butting);
        // AnimalControl poses the snout on the tick, including the upward
        // toss. Leave its signed angle intact between frames.
        const controlled = a.has(SF.SF_CONTROLLED) and !dead;
        if (!controlled) a.head = moveToward(a.head, if (lowered) 1.0 else 0.0, step * @as(f64, if (butting) 5.0 else 2.2));
        // Lying down (resting, wallowing) folds the legs under it over a second or two.
        const lying = !dead and stockLies(a);
        a.lie = moveToward(a.lie, if (lying) 1.0 else 0.0, step * 1.2);
        var ph = @rem(a.phase * 0.5, 1.0);
        if (ph < 0.0) ph += 1.0;
        o[16] = @floatCast(ph);
        o[17] = @floatCast(stride);
        o[18] = @floatCast(if (controlled) a.head else a.head * a.head * (3.0 - 2.0 * a.head));
        // w: whole part the mud on it in fifteenths, fraction how far it is lying down.
        o[19] = @floatCast(@floor(clamp(a.mud, 0.0, 1.0) * 15.0) + @min(a.lie, 0.99));
    }

    /// A goat rearing to strike with its front hooves (ecology.StockWeapon):
    /// `phase` runs 0 to 1 over the strike. It goes in the instance's last
    /// float as a negative, the mud kept in the whole part and the phase in
    /// place of the lying down, which a rearing goat is not. The livestock
    /// shaders (`poseLivestock`) read it back.
    pub fn stockRear(o: *[INSTANCE]f32, phase: f64) void {
        if (!(phase > 0)) return;
        o[19] = -(@floor(o[19]) + @as(f32, @floatCast(@min(phase, 0.99))));
    }
};
