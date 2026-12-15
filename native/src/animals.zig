//! Animals: every goat, pig and dinosaur as a row of numbers, the ground they
//! walk on, the grass they eat and the kernels that step them. Part of the one
//! `World` (world.zig); the class the script calls is `AnimalKernel`
//! (animal_kernel.zig). See docs/perf/animals.md.
//!
//! What lives here and what stays in the script: a row holds an animal's
//! place, heading, needs and what it is doing in a few numbers, and the
//! kernels do what every animal does every tick (move, steer round a fence,
//! look about, get hungry). What an animal decides (where the herd goes, who
//! is hunted, who breeds) stays in GDScript, which reads what the kernel
//! sensed (`stockSense`'s records) and answers with a few calls (`headFor`,
//! `keepClear`, ...).
//!
//! Nothing here touches the engine but the shared arrays the script hands
//! over (copy on write: nothing is copied).
const std = @import("std");
const gd = @import("gdext.zig");
const rows = @import("rows.zig");
const rng = @import("rng.zig");
const sp = @import("spatial.zig");
const world = @import("world.zig");
const map_zig = @import("map.zig");
const jobs = @import("jobs.zig");
const List = sp.List;

const PI: f64 = std.math.pi;
const TAU: f64 = 2.0 * std.math.pi;

// --- Small math, as GDScript has it -----------------------------------------

inline fn clamp(v: f64, lo: f64, hi: f64) f64 {
    return @max(lo, @min(hi, v));
}
inline fn lerp(a: f64, b: f64, t: f64) f64 {
    return a + (b - a) * t;
}
inline fn moveToward(from: f64, to: f64, by: f64) f64 {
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
inline fn hyp(x: f64, z: f64) f64 {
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
    side: f64, // the way round a fence it is trying, 1 or -1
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
pub const STOCK_W: usize = @sizeOf(Stock) / @sizeOf(f64);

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
    // Working its body round a fence (`walkStep`): meters it still steps
    // back, the way round it turns when the short way is barred (-1, 1, 0
    // none), game-seconds it has had a way and not moved off this spot,
    // the nearest it has come to the waypoint, and where this hold started.
    // Not saved. A new waypoint at the same spot does not clear them.
    back: f64,
    spin: f64,
    held: f64,
    best: f64,
    ox: f64,
    oz: f64,

    pub inline fn has(self: *const Dino, bit: u32) bool {
        return bits(self.flags) & bit != 0;
    }
};
pub const DINO_W: usize = @sizeOf(Dino) / @sizeOf(f64);

/// A dinosaur's `dflags`.
pub const DF = struct {
    pub const DF_SICK = 1;
    pub const DF_CONTROLLED = 2;
};
/// How it walks its way (`go`).
pub const GO = struct {
    pub const GO_RUN = 1;
    pub const GO_STALK = 2; // at a stalk: slower
};
/// `Dinosaur.State`, as far as the kernels tell them apart.
pub const DS = struct {
    pub const DS_IDLE = 0;
    pub const DS_HUNT = 6;
    pub const DS_FLEE = 7;
    pub const DS_SLEEP = 9;
    pub const DS_DOZE = 12;
    pub const DS_WATCH = 13;
    pub const DS_GREET = 15;
    pub const DS_FIGHT = 23;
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
    R_PASTURE, // grass where it stands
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
pub const KIND_N: usize = @sizeOf(StockKind) / @sizeOf(f64);

/// The moment's conditions, set by the script each tick.
pub const Env = struct {
    dark: bool = false,
    reserve: bool = false,
    player_on: bool = false, // the owner on foot where animals can reach
    player_x: f64 = 0,
    player_z: f64 = 0,
};

// --- The ground -----------------------------------------------------------------

/// The ground the animals walk on: the world's map (map.zig, always
/// current), asked in the terms the animal code uses. A cell is two `i32`.
pub const Ground = struct {
    m: *map_zig.Map,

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
    /// The water an animal standing on the cell drinks from: the first of its
    /// four sides (ParkMap.DIRS4's order) with open water, not under a
    /// bridge, no fence between, and in a nature reserve not the sea. The
    /// water cell's index, or -1. Goats, pigs and dinosaurs alike.
    pub fn drinkEdge(self: Ground, cx: i32, cz: i32, reserve: bool) i64 {
        const m = self.m;
        const dirs = [4][2]i32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };
        for (dirs) |d| {
            const qx = cx + d[0];
            const qz = cz + d[1];
            if (!m.inBounds(qx, qz)) continue;
            if (m.isWater(qx, qz) and m.bridgeAt(qx, qz) == 0 and m.fenceBetween(cx, cz, qx, qz) == map_zig.FENCE_NONE and !(reserve and m.isSea(qx, qz)))
                return @as(i64, qz) * @as(i64, self.n()) + qx;
        }
        return -1;
    }
    /// Whether an animal can drink standing on the cell (`drinkEdge`).
    pub fn byWater(self: Ground, cx: i32, cz: i32, reserve: bool) bool {
        return self.drinkEdge(cx, cz, reserve) >= 0;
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
    /// water or building.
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
                if (!self.m.canStep(cx, cz, x1, z1)) return false;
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

/// The grass: what is left on each patch of `patch` cells square and when it
/// was last eaten (Livestock.pasture). It grows back by the grass clock.
pub const Pasture = struct {
    side: usize = 0,
    patch: i32 = 4,
    left: []f32 = &.{},
    then: []f64 = &.{},
    clock: f64 = 0.0,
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
        return @min(1.0, @as(f64, self.left[b]) + (self.clock - self.then[b]) / self.regrow);
    }
    /// An animal at the cell eats up to `want` of its patch: what it got.
    pub fn graze(self: *Pasture, g: Ground, cx: i32, cz: i32, want: f64) f64 {
        const have = self.at(g, cx, cz);
        const got = @min(have, want);
        if (got > 0.0) {
            if (self.block(cx, cz)) |b| {
                self.left[b] = @floatCast(have - got);
                self.then[b] = self.clock;
            }
        }
        return got;
    }
};

// --- Routes -------------------------------------------------------------------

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

const Hunt = struct { row: u32, d2: f64, seen: f64, x: f64, z: f64 };

// --- The part of the world ------------------------------------------------------

/// Goes up each time the part is made anew (a new park): the script's lists
/// of rows and the tuning it handed over are then void.
pub var epoch: u64 = 0;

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
    routes: List(Route), // a goat's or pig's way round, by row
    /// Rows let go since the index was built: freed (and their numbers given
    /// out again) only when it is built next, so nothing met this tick is
    /// mistaken for a newcomer.
    stock_freed: List(u32),
    dino_freed: List(u32),
    dino_region: List(i32), // the region under each dinosaur, as of the index
    index: sp.SpatialIndex,
    pasture: Pasture,
    tune: Tune,
    kinds: [sp.KINDS]StockKind,
    env: Env,
    vehicles: List(P2), // moving vehicles, this tick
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
    d_was: List(f64),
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
        self.stock_freed = .{};
        self.dino_freed = .{};
        self.dino_region = .{};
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
        self.stock_freed.deinit();
        self.dino_freed.deinit();
        self.dino_region.deinit();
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
        if (self.stock_ids.len < self.stock.slots or self.stock_sent.len < self.stock.slots or self.routes.len < self.stock.slots) {
            self.stock.remove(i);
            return -1;
        }
        self.stock_ids.items[i] = owner;
        self.routes.items[i].clear();
        const a = self.stockRow(i);
        a.mother = -1.0;
        a.region = -2.0;
        a.health = 1.0;
        a.growth = 1.0;
        a.company = 1.0;
        a.side = 1.0;
        a.herd = 1.0;
        a.kind = @floatFromInt(sp.GOAT);
        return @intCast(i);
    }
    /// Lets row `id` go if `owner` is the object it was made for (a stale
    /// object from another park cannot take a newcomer's row with it).
    pub fn stockRemove(self: *Animals, id: i64, owner: u64) void {
        if (id < 0 or @as(usize, @intCast(id)) >= self.stock.slots or owner == 0) return;
        const i: usize = @intCast(id);
        if (self.s_live[i] == 0 or self.stock_ids.items[i] != owner) return;
        const a = self.stockRow(i);
        a.put(SF.SF_GONE, true);
        a.put(SF.SF_GOAL, false);
        self.stock_ids.items[i] = 0;
        self.routes.items[i].clear();
        self.stock_freed.push(@intCast(i));
    }
    pub fn dinoAdd(self: *Animals, owner: u64) i64 {
        const i = self.dinos.add();
        self.d_all = self.dinos.all();
        self.d_live = self.dinos.taken();
        self.dino_ids.grow(self.dinos.slots, 0);
        self.dino_sent.grow(self.dinos.slots, .{ 0, 0, 0 });
        self.dino_region.grow(self.dinos.slots, -1);
        if (self.dino_ids.len < self.dinos.slots or self.dino_sent.len < self.dinos.slots or self.dino_region.len < self.dinos.slots) {
            self.dinos.remove(i);
            return -1;
        }
        self.dino_ids.items[i] = owner;
        self.dino_region.items[i] = -1;
        const d = self.dinoRow(i);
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
        return @intCast(i);
    }
    pub fn dinoRemove(self: *Animals, id: i64, owner: u64) void {
        if (id < 0 or @as(usize, @intCast(id)) >= self.dinos.slots or owner == 0) return;
        const i: usize = @intCast(id);
        if (self.d_live[i] == 0 or self.dino_ids.items[i] != owner) return;
        const d = self.dinoRow(i);
        d.flags = @floatFromInt(bits(d.flags) | sp.GONE);
        self.dino_ids.items[i] = 0;
        self.dino_freed.push(@intCast(i));
    }
    /// The object of row `i` is on its way out (freed at the end of the
    /// frame) without having let its row go: it counts for nothing from now
    /// on. The row is given back when the object does let it go.
    pub fn stockOut(self: *Animals, i: usize) void {
        const a = self.stockRow(i);
        a.put(SF.SF_GONE, true);
        a.put(SF.SF_GOAL, false);
        self.routes.items[i].clear();
    }
    pub fn dinoOut(self: *Animals, i: usize) void {
        const d = self.dinoRow(i);
        d.flags = @floatFromInt(bits(d.flags) | sp.GONE);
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
        self.stock_freed.clear();
        self.dino_freed.clear();
        self.dino_region.clear();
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

    inline fn sizeOf(self: *const Animals, a: *const Stock) f64 {
        return lerp(self.tune.Stock_YOUNG_SIZE, 1.0, a.growth);
    }
    inline fn kindOf(self: *const Animals, a: *const Stock) *const StockKind {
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
            self.dino_region.items[i] = g.regionOf(d.x, d.z);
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

    fn alarm(a: *Stock, x: f64, z: f64, time: f64, hops: f64) void {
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
            a.think -= dt;
            if (a.think > 0.0) continue;
            // All the time since the last decision.
            const t = @min(0.5 - a.think, 5.0);
            a.think = 0.5;
            self.senseOne(i, a, t);
        }
    }

    /// The same for one animal (a test stepping it by hand, or deciding at
    /// once with `force`: then `dt` is the time since its last decision and
    /// its timer is left alone). True if a record was left.
    pub fn stockSenseRow(self: *Animals, row: usize, a: *Stock, dt: f64, force: bool) bool {
        self.steps += 1;
        self.recs.clear();
        if (bits(a.flags) & (SF.SF_DEAD | SF.SF_GONE) != 0) return false;
        var el = dt;
        if (!force) {
            a.think -= dt;
            if (a.think > 0.0) return false;
            el = @min(0.5 - a.think, 5.0);
            a.think = 0.5;
        }
        self.senseOne(row, a, el);
        return self.recs.len >= REC_W;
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
        a.age += days;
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
            a.thirst = @min(1.0, a.thirst + days / t.Stock_THIRST_DAYS);
        }
        if (a.thirst >= 1.0) a.health -= days / t.Stock_PARCH_DAYS;
        if (a.hunger >= 1.0) a.health -= days / t.Stock_STARVE_DAYS;
        if (a.hunger < 0.8 and a.thirst < 0.8) a.health = @min(1.0, a.health + days / t.Stock_HEAL_DAYS);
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
        const reach = @max(@max(t.Stock_SENSE, 26.0), kd.alarm * 1.6 * t.Stock_COMPANY_SIGHT);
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
                if (df & sp.HUNTING != 0 and df & sp.AFTER_STOCK != 0) {
                    // A hunter still creeping up is seen from closer, and any hunter less far in the dark.
                    const seen = (if (df & sp.STALKING != 0) t.Dinosaur_STALK_SEEN else 1.0) * (if (self.env.dark) t.Dinosaur_NIGHT_SIGHT else 1.0);
                    self.hunt.push(.{ .row = @intCast(e.row()), .d2 = d2, .seen = seen, .x = d.x, .z = d.z });
                }
                if (self.dino_region.items[e.row()] != region) continue;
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
        a.scare_t -= el;
        a.mud = @max(0.0, a.mud - days * 2.0);
        a.company = company;
        a.bolter_x = bolter_x;
        a.bolter_z = bolter_z;
        a.put(SF.SF_BOLTER, bolter);
        // One with its head up sees further than one with its nose in the
        // grass, and the one keeping watch further still.
        const look: f64 = if (a.state == ST.ST_WATCH) 1.6 else if (a.has(SF.SF_HEAD_DOWN)) 0.85 else 1.3;
        const sight = kd.alarm * look * company;
        var hunter: ?Hunt = null;
        var best_d = sight * sight;
        for (self.hunt.slice()) |h| {
            const far = sight * h.seen;
            if (h.d2 < best_d and h.d2 < far * far) {
                best_d = h.d2;
                hunter = h;
            }
        }
        if (hunter) |h| {
            if (kd.tusks != 0.0 and grown and a.health >= 0.45) {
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
        rec[ri(.R_PASTURE)] = self.grass().at(g, cx, cz);

        // You on foot, and vehicles driving by.
        if (self.env.player_on) {
            const far = (if (self.env.reserve) t.Stock_WILD_WARY else t.Stock_CURIOUS_LOOK) + 4.0;
            if (hyp(a.x - self.env.player_x, a.z - self.env.player_z) <= far and g.regionOf(self.env.player_x, self.env.player_z) == region) rf |= RF.RF_PEOPLE;
        }
        for (self.vehicles.slice()) |v| {
            if (hyp(a.x - v.x, a.z - v.z) <= t.Stock_TRAFFIC) {
                rf |= RF.RF_VEHICLE;
                break;
            }
        }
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
    /// A goat's or pig's (`vigorBy`): the very old down to 0.6.
    fn vigor(a: *const Stock) f64 {
        return vigorBy(a.age, a.life, a.health, a.hunger, a.thirst, 0.6);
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
        jobs.each(&ctx, self.stock.slots, Ctx.body);
        self.said.merge(&self.plans);
    }
    /// The same for one animal (a test stepping it by hand): 0, or what the
    /// script must do for it (1 plan the way round, 2 it gave up).
    pub fn stockMoveRow(self: *Animals, row: usize, a: *Stock, dt: f64) u32 {
        self.plans.clear();
        self.moveRow(row, a, dt, &self.plans);
        return if (self.plans.len >= 2) @intCast(self.plans.items[1]) else 0;
    }
    fn moveRow(self: *Animals, i: usize, a: *Stock, dt: f64, out: *List(i32)) void {
        const f = bits(a.flags);
        if (f & (SF.SF_GONE | SF.SF_DEAD) != 0) return;
        if (a.speed < 0.01 and f & SF.SF_GOAL == 0 and a.state != ST.ST_FLEE) return;
        // Each step must stay within a cell so fences are not jumped.
        var left = dt;
        while (left > 0.0) {
            const h = @min(left, 0.8 / @max(a.speed, 1.0));
            left -= h;
            if (!self.moveOne(i, a, h, out)) break;
        }
        a.y = Ground.now().roadY(a.x, a.z);
    }

    fn moveOne(self: *Animals, row: usize, a: *Stock, dt: f64, out: *List(i32)) bool {
        const kd = self.kindOf(a);
        const rt = &self.routes.items[row];
        var want: f64 = 0.0;
        var dir_x: f64 = 0.0;
        var dir_z: f64 = 0.0;
        const flee = a.state == ST.ST_FLEE;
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
            // They bolt together: each leans toward the middle of the herd.
            if (a.herd > 1.0 and a.has(SF.SF_CENTER)) {
                const tx = a.center_x - a.x;
                const tz = a.center_z - a.z;
                const tl = hyp(tx, tz);
                if (tl > 2.0 and (tx * dir_x + tz * dir_z) / tl > -0.5) {
                    const nx = dir_x + tx / tl * 0.7;
                    const nz = dir_z + tz / tl * 0.7;
                    const nl = hyp(nx, nz);
                    if (nl > 0.0) {
                        dir_x = nx / nl;
                        dir_z = nz / nl;
                    }
                }
            }
            want = kd.run * lerp(0.7, 1.0, a.growth);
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
                want = if (charge) kd.run else kd.walk * @as(f64, if (a.has(SF.SF_TROT)) 2.6 else 1.0);
                // Eases up as it arrives (a charge does not).
                if (rt.empty() and !charge) want *= clamp(tl / 1.2, 0.45, 1.0);
            }
        }
        want *= vigor(a);
        a.speed = moveToward(a.speed, want, @as(f64, if (flee) 9.0 else 3.0) * dt);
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
                a.stuck += dt;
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
        const diff = wrapPi(std.math.atan2(dx, dz) - a.heading);
        const rate: f64 = if (flee) 7.0 else 3.2 + a.speed;
        a.heading = wrapPi(a.heading + clamp(diff, -rate * dt, rate * dt));
        const fx = @sin(a.heading);
        const fz = @cos(a.heading);
        var go = a.speed * clamp((fx * dx + fz * dz) * 1.4 - 0.4, 0.0, 1.0);
        if (go > 0.0 and self.open(a, hx, hz, fx, fz, go * dt + nose)) {
            a.x += fx * go * dt;
            a.z += fz * go * dt;
            a.phase += go * dt / @as(f64, if (a.speed > 2.0) 0.9 else 0.55) / size;
        } else {
            go = 0.0;
        }
        if (go < a.speed * 0.25) {
            a.stuck += dt;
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
        bad_x: i32 = -1000, // the bank it last gave up on: none within two cells of it
        bad_z: i32 = -1000,
        spread: i64 = -1, // its number: 0-120 m² more for some banks than others, so a herd spreads; -1 none
        near: i64 = -1, // a companion's bank: two cells² further a cell² away from it; -1 none
        busy: []const i64 = &.{}, // banks others drink at or make for: 100 m² further
    };

    /// The bank a thirsty animal drinks at: of its region's shore cells
    /// (ParkMap.drink_shore: any bank in a park, fresh water in a reserve)
    /// the nearest where it can drink (`byWater`), within its reach, weighed
    /// by `ask`. The cell's index, or -1. Goats, pigs and dinosaurs alike.
    pub fn bank(self: *Animals, ask: BankAsk) i64 {
        const g = Ground.now();
        const n = g.n();
        if (n <= 0) return -1;
        const info = g.m.regionInfo(ask.region) orelse return -1;
        const shore = if (self.env.reserve) info.fresh else info.shore;
        var best: i64 = -1;
        var best_d = ask.reach * ask.reach;
        for (shore) |i| {
            if (i < 0 or i >= n * n) continue;
            const cx = @rem(i, n);
            const cz = @divTrunc(i, n);
            const bx = cx - ask.bad_x;
            const bz = cz - ask.bad_z;
            if (bx * bx + bz * bz <= 4 or !g.byWater(cx, cz, self.env.reserve)) continue;
            const px = g.center(cx) - ask.x;
            const pz = g.center(cz) - ask.z;
            var dist = px * px + pz * pz;
            if (ask.spread >= 0) dist += @as(f64, @floatFromInt(@rem(@as(i64, i) * 7 + ask.spread * 13, 5))) * 30.0;
            if (ask.near >= 0) {
                const nx = cx - @rem(ask.near, n);
                const nz = cz - @divTrunc(ask.near, n);
                dist += 2.0 * g.cell() * g.cell() * @as(f64, @floatFromInt(nx * nx + nz * nz));
            }
            for (ask.busy) |b| {
                if (b == i) {
                    dist += 100.0;
                    break;
                }
            }
            if (dist < best_d) {
                best_d = dist;
                best = i;
            }
        }
        return best;
    }

    /// The bank a goat or pig drinks at (`bank`): within Stock.WATER_REACH,
    /// not the very same cell as the rest of its herd, not within two cells
    /// of the one it gave up on.
    pub fn findWater(self: *Animals, a: *const Stock, bad_x: i32, bad_z: i32) i64 {
        return self.bank(.{ .x = a.x, .z = a.z, .region = @intFromFloat(a.region), .reach = self.tune.Stock_WATER_REACH, .bad_x = bad_x, .bad_z = bad_z, .spread = @intFromFloat(a.number) });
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

    /// The living goats and pigs of `a`'s herd in its sight, as the kernel
    /// counts them: rows into `out`.
    pub fn kinOf(self: *Animals, row: usize, a: *const Stock, out: *List(i32)) void {
        const kind: u32 = @intFromFloat(a.kind);
        const sense2 = self.tune.Stock_SENSE * self.tune.Stock_SENSE;
        const most: usize = @intFromFloat(@max(0.0, self.tune.Stock_HERD_SEEN));
        if (a.band == 0.0) return;
        var it = self.index.near(a.x, a.z, self.tune.Stock_SENSE);
        while (it.next()) |e| {
            if (e.kind() != kind or e.row() == row) continue;
            const o = self.stockRow(e.row());
            if (bits(o.flags) & (SF.SF_GONE | SF.SF_DEAD) != 0 or o.region != a.region or o.band != a.band) continue;
            if ((o.x - a.x) * (o.x - a.x) + (o.z - a.z) * (o.z - a.z) >= sense2) continue;
            out.push(@intCast(e.row()));
            if (out.len >= most) return;
        }
    }

    /// The living animals of row `a`'s kind in its region within `r` meters
    /// (not itself), `most` at most: rows into `out`.
    pub fn stockNear(self: *Animals, row: usize, a: *const Stock, r: f64, most: usize, out: *List(i32)) void {
        const kind: u32 = @intFromFloat(a.kind);
        var it = self.index.near(a.x, a.z, r);
        while (it.next()) |e| {
            if (e.kind() != kind or e.row() == row) continue;
            const o = self.stockRow(e.row());
            if (bits(o.flags) & (SF.SF_GONE | SF.SF_DEAD) != 0 or o.region != a.region) continue;
            if ((o.x - a.x) * (o.x - a.x) + (o.z - a.z) * (o.z - a.z) >= r * r) continue;
            out.push(@intCast(e.row()));
            if (out.len >= most) return;
        }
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

    /// The rows of the dinosaurs of the index within `r` of (x, z) with every
    /// bit of `need` and none of `skip`, into `out`.
    pub fn dinosNear(self: *const Animals, x: f64, z: f64, r: f64, need: u32, skip: u32, out: *List(i32)) void {
        var it = self.index.near(x, z, r);
        const r2: f32 = @floatCast(r * r);
        while (it.next()) |e| {
            if (sp.wanted(e, 1 << sp.DINO, need, skip | sp.GONE) and it.dist2(e) < r2) out.push(@intCast(e.row()));
        }
    }

    /// Dinosaur._look_out: which way a dinosaur at (x, z) gives ground to the
    /// dinosaurs it is about to walk into, longer the more they overlap (1
    /// at most). `skip` is the row of the one it is making for, or -1. Inside
    /// `dinoMove` the others are where they stood as it began (`d_was`): it
    /// asks this from many threads while their rows move (workstream H).
    /// Outside it (a test stepping one by hand, the script) where they stand.
    pub fn dinoShy(self: *Animals, row: usize, x: f64, z: f64, girth: f64, skip: i64) [2]f64 {
        var sx: f64 = 0;
        var sz: f64 = 0;
        var it = self.index.near(x, z, (girth + 6.0) * 1.1);
        while (it.next()) |e| {
            if (e.kind() != sp.DINO or e.row() == row or @as(i64, @intCast(e.row())) == skip) continue;
            if (e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
            const o = self.dinoRow(e.row());
            const r = e.row();
            var dx = x - (if (self.walking) self.d_was.items[2 * r] else o.x);
            var dz = z - (if (self.walking) self.d_was.items[2 * r + 1] else o.z);
            const room = (girth + o.girth) * 1.1;
            if (@abs(dx) > room or @abs(dz) > room) continue;
            var d = hyp(dx, dz);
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
                    const what = c.a.needsOne(c.a.dinoRow(i), c.dt);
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
    pub fn needsOne(self: *Animals, d: *Dino, dt: f64) i32 {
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
        d.age += day_dt;
        d.beaten = @max(0.0, d.beaten - day_dt);
        d.fight_cool = @max(0.0, d.fight_cool - dt);
        const desperate = self.env.reserve and d.growth > 0.3 and (d.hunger > t.Dinosaur_DESPERATE or (f & sp.CARNIVORE == 0 and d.thirst > t.Dinosaur_DESPERATE));
        d.hunt_rest = @max(0.0, d.hunt_rest - dt * (if (desperate) t.Dinosaur_DESPERATE_REST else 1.0));
        d.raid_rest = @max(0.0, d.raid_rest - dt);
        d.prowl_t = @max(0.0, d.prowl_t - dt);
        d.shun_t = @max(0.0, d.shun_t - dt);
        d.struck_t += dt;
        d.stagger = @max(0.0, d.stagger - dt);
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
                const starve = self.env.reserve and d.thirst < 1.0;
                d.health -= dt / (if (starve) @max(1.0, d.starve) else 90.0);
            }
        } else if (bits(d.dflags) & DF.DF_SICK != 0) {
            d.health -= dt / 420.0;
        } else if (!controlled and d.hunger < 0.7 and d.thirst < 0.7) {
            d.health = @min(1.0, d.health + dt / 240.0);
        }
        if (d.health <= 0.0 or d.age > d.life) what = DE.DE_END;
        return what;
    }

    /// How closely a camera at `eye` looking along `fwd` (a unit vector)
    /// watches a point: 0 within POSE_NEAR, 1 in view within POSE_FULL, 2 in
    /// view further off, 3 behind it or beyond `far`.
    pub fn watched(self: *const Animals, x: f64, y: f64, z: f64, eye: [3]f64, fwd: [3]f64, far: f64) f64 {
        const t = &self.tune;
        const tx = x - eye[0];
        const ty = y - eye[1];
        const tz = z - eye[2];
        const d2 = tx * tx + ty * ty + tz * tz;
        if (d2 < t.Dinosaur_POSE_NEAR * t.Dinosaur_POSE_NEAR) return 0.0;
        if (d2 > far * far or tx * fwd[0] + ty * fwd[1] + tz * fwd[2] < 0.2 * @sqrt(d2)) return 3.0;
        return if (d2 > t.Dinosaur_POSE_FULL * t.Dinosaur_POSE_FULL) 2.0 else 1.0;
    }

    /// A reserve animal whose script must run this tick, not on the
    /// third-tick walk. A hunt, a flee, a fight or a swim is decided in the
    /// script, so a skipped tick is a skipped decision, not a continued walk.
    /// Near the owner is a flat 40 m: the distances a dinosaur uses to notice
    /// him on foot live only in GDScript (OWNER_NOTICE 22, OWNER_WARY and
    /// OWNER_HUNGRY 45).
    fn reserveBusy(self: *const Animals, d: *const Dino) bool {
        if (bits(d.dflags) & DF.DF_CONTROLLED != 0) return true;
        const near: f64 = 40.0;
        // State.EAT, SWIM, RETURN_BANK and AMBUSH. Not added to `DS`:
        // Animals.check requires every DS_ name to exist in the script.
        const at_kill: i32 = 3;
        const swim: i32 = 19;
        const shore: i32 = 21;
        const ambush: i32 = 24;
        const st: i32 = @intFromFloat(d.state);
        if (st == DS.DS_HUNT or st == ambush) return true;
        // A carnivore eating is at a kill. A herbivore's meal is not a hunt.
        if (st == at_kill and d.has(sp.CARNIVORE)) return true;
        if (st == DS.DS_FLEE or st == DS.DS_FIGHT) return true;
        if (st == swim or st == shore) return true;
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
            d.owed += dt;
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
        self.d_was.clear();
        self.d_was.reserve(2 * self.dinos.slots);
        var i: usize = 0;
        while (i < self.dinos.slots) : (i += 1) {
            const live = self.d_live[i] != 0;
            self.d_was.push(if (live) self.dinoRow(i).x else 0.0);
            self.d_was.push(if (live) self.dinoRow(i).z else 0.0);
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
        while (left > 0.0) {
            const h = @min(left, self.tune.Dinosaur_STEER / @max(d.speed, 3.0));
            left -= h;
            what = self.walkStep(d, row, h, g, what);
        }
        return what;
    }
    /// The most a neck or tail bends at its joint to keep off a fence, radians
    /// either way (Dinosaur.BODY_BEND).
    const BODY_BEND: f64 = 1.0;
    /// A dinosaur's body as map.zig `Shape`s in `out`, its neck and tail at
    /// their bends, or none before its script has sized it.
    pub fn bodyOf(d: *const Dino, out: *[3]map_zig.Shape) []map_zig.Shape {
        if (d.trunk_front <= 0.0) return out[0..0];
        out[0] = .{ .front = d.trunk_front, .back = d.trunk_back, .half = d.trunk_half, .round = 0.0, .pivot = 0.0, .angle = 0.0, .most = 0.0 };
        out[1] = .{ .front = d.head_front - d.neck_at, .back = 0.0, .half = d.head_half, .round = 0.0, .pivot = d.neck_at, .angle = d.neck_bend, .most = BODY_BEND };
        out[2] = .{ .front = 0.0, .back = d.tail_back - d.tail_at, .half = d.tail_half, .round = 0.0, .pivot = -d.tail_at, .angle = d.tail_bend, .most = BODY_BEND };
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
        const turn = wrapPi(h - d.heading);
        const f = g.m.bodyStep(fences, d.x, d.z, d.heading, x, z, d.heading + turn, body);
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
    /// A new waypoint ahead: no backing off or turning the long way left
    /// over from the last. Headway is counted from where the body stands.
    /// A new waypoint planned from the same spot (the errand given up and
    /// taken again) is the same hold: clearing it here let a dinosaur
    /// stand at a fence for minutes while every route lasted only a few
    /// seconds.
    fn freshWay(d: *Dino) void {
        d.back = 0.0;
        d.spin = 0.0;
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
    /// Its body met a fence going straight: it turns along the fence, a
    /// little or more, the side that leads nearer its waypoint, if the
    /// turn and a short stride that way are both clear and still take it
    /// toward the waypoint. The meters it went, 0 if no way was clear.
    fn slideAlong(d: *Dino, g: Ground, body: []map_zig.Shape, fences: *const map_zig.Fences, most: f64) f64 {
        const ax = d.w0x - d.x;
        const az = d.w0z - d.z;
        const dist = hyp(ax, az);
        if (dist < 0.05 or most <= 0.0) return 0.0;
        const toward = std.math.atan2(ax, az);
        const side: f64 = if (wrapPi(toward - d.heading) >= 0.0) 1.0 else -1.0;
        const turns = [_]f64{ 0.35, -0.35, 0.7, -0.7, 1.05, -1.05 };
        for (turns) |k| {
            const h = d.heading + k * side;
            const fx = @sin(h);
            const fz = @cos(h);
            if ((fx * ax + fz * az) / dist < 0.2) continue;
            const s = @min(most, 0.5);
            const nx = d.x + fx * s;
            const nz = d.z + fz * s;
            if (!g.m.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(nx), g.cellOf(nz))) continue;
            // The turn has to be clear. The stride may stop short where the
            // body meets the fence, and that part is still taken.
            var t = d.*;
            var shapes: [3]map_zig.Shape = undefined;
            const b = bodyOf(&t, &shapes);
            if (bodyTo(g, &t, b, fences, t.x, t.z, h) < 1.0) continue;
            const f = bodyTo(g, &t, b, fences, nx, nz, h);
            const went = hyp(t.x - d.x, t.z - d.z);
            // A full step is kept however short the tick is (a hand-stepped
            // test moves a few millimeters). A step that stops early has to
            // gain SLIDE_BIT, and only once the animal is already stuck.
            if (went <= 1.0e-4 or (f < 1.0 and (went < SLIDE_BIT or !shortSlide(d)))) continue;
            d.heading = t.heading;
            d.x = t.x;
            d.z = t.z;
            d.neck_bend = t.neck_bend;
            d.tail_bend = t.tail_bend;
            @memcpy(body, b);
            return went;
        }
        return 0.0;
    }
    fn walkStep(self: *Animals, d: *Dino, row: usize, dt: f64, g: Ground, so_far: i32) i32 {
        const t = &self.tune;
        var what = so_far;
        var want: f64 = 0.0;
        var sidled = false;
        var back_turn: f64 = 0.0;
        // Its body and the fences it could meet this step (the broad phase:
        // with none near it walks as a point does).
        const x_was = d.x;
        const z_was = d.z;
        const h_was = d.heading;
        var shapes: [3]map_zig.Shape = undefined;
        const body = bodyOf(d, &shapes);
        var fences: map_zig.Fences = .{};
        fencesNear(g, d, body, (@max(d.speed, d.run) + 2.0) * dt + 0.5, &fences);
        d.fence_seen = 1.0 + @as(f64, @floatFromInt(fences.n));
        // Over a fence already (a save from before bodies, a fence put up
        // across it): it is set down at the nearest place its body is clear.
        d.free_t -= dt;
        if (body.len > 0 and fences.n > 0 and d.free_t <= 0.0 and g.m.depthAmong(&fences, d.x, d.z, @sin(d.heading), @cos(d.heading), body) > 0.0) {
            if (freeBody(d, g)) {
                _ = bodyOf(d, body[0..3]);
                fencesNear(g, d, body, (@max(d.speed, d.run) + 2.0) * dt + 0.5, &fences);
            } else d.free_t = 5.0;
        }
        d.shy_t -= dt;
        if (d.shy_t <= 0.0) {
            d.shy_t = 0.25;
            const v = self.dinoShy(row, d.x, d.z, d.girth, @intFromFloat(d.skip));
            d.shy_x = v[0];
            d.shy_z = v[1];
        }
        const shy = d.shy_x != 0.0 or d.shy_z != 0.0;
        // Past the two waypoints it knows it waits for its script to say more.
        const known = d.route_n > 0.0 and d.wn > 0.0;
        if (!known and d.speed < 0.01 and !shy) return what; // standing still with room round it
        const st: i32 = @intFromFloat(d.state);
        const go = bits(d.go);
        const run = go & GO.GO_RUN != 0;
        var dist: f64 = 0.0;
        if (known) {
            const tx = d.w0x - d.x;
            const tz = d.w0z - d.z;
            dist = hyp(tx, tz);
            if (dist < 0.8) {
                popWaypoint(d);
                what += 1;
            } else if (wayThrough(d, g)) {
                // The next waypoint lies across a fence. That is not a turn
                // to work the body round: the way is off at once. (A
                // pathfinder's next cell is a neighbor and is clear, so this
                // does not fire on a real route. Water is not a fence: a
                // step into it is given up when the stride meets it.)
                d.speed = 0.0;
                d.route_n = 0.0;
                d.wn = 0.0;
                freshWay(d);
                what |= DE.DE_BLOCKED;
                d.y = g.m.roadY(d.x, d.z);
                return what;
            } else {
                want = if (run) d.run else d.walk * (if (go & GO.GO_STALK != 0) t.Dinosaur_STALK_PACE else 1.0);
                want *= lerp(0.6, 1.0, d.growth) * (if (bits(d.dflags) & DF.DF_SICK != 0) @as(f64, 0.6) else 1.0) * self.vigorOf(d);
                if (d.stagger > 0.0) want *= 1.0 - t.Dinosaur_STAGGER_SLOW * clamp(d.stagger / 0.4, 0.0, 1.0);
                // Steers round animals in its way instead of walking through
                // them, and slows while it is close to one ahead.
                var ax = tx / dist;
                var az = tz / dist;
                if (shy and !run) {
                    const ahead = -(d.shy_x * ax + d.shy_z * az); // > 0: they are in front
                    ax += d.shy_x * 1.4;
                    az += d.shy_z * 1.4;
                    const len = hyp(ax, az);
                    if (len > 1.0e-9) {
                        ax /= len;
                        az /= len;
                    }
                    want *= 1.0 - 0.5 * clamp(ahead, 0.0, 1.0);
                }
                const diff = wrapPi(std.math.atan2(ax, az) - d.heading);
                // Big animals come round slowly, and a running one swings wider.
                const agility = clamp(3.4 - d.girth * 0.55, 1.5, 3.2) * (if (run) @as(f64, 0.8) else 1.0);
                const most = agility * dt;
                // Headway. Away from fences: the nearest it has come to this
                // waypoint. Beside a fence the clock is the body, not the
                // waypoint. A creep that gains half a meter and then loses
                // it, or a new route to a point a little nearer, used to
                // restart the 15 s every time, and the animal never left
                // the spot. Two meters of travel starts it again. A rampage
                // is not exempt: the route has to clear so the attack starts.
                // A hunt, a flee, a fight or a rampage keeps the waypoint
                // clock. The body clock gave a chase up while the quarry
                // was still getting nearer, and the goat at the feeder
                // got away. Those errands are at the fence on purpose or
                // on a moving target.
                const chase = st == DS.DS_HUNT or st == DS.DS_FLEE or st == DS.DS_FIGHT or st == 8;
                if (fences.n == 0 or chase) {
                    if (d.best == 0.0 or dist < d.best - 0.5) {
                        d.best = dist;
                        d.held = 0.0;
                    } else d.held += dt;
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
                        d.held += dt;
                        if (d.best == 0.0 or dist < d.best) d.best = dist;
                    }
                }
                if (d.held > HOLD_MOST) {
                    d.speed = 0.0;
                    d.route_n = 0.0;
                    d.wn = 0.0;
                    // This window is over. The next route gets its own 15 s.
                    // Leaving `held` set would give the way up again on the
                    // next tick and never take a step.
                    d.held = 0.0;
                    freshWay(d);
                    what |= DE.DE_BLOCKED;
                    d.y = g.m.roadY(d.x, d.z);
                    return what;
                }
                const face_was = (@sin(d.heading) * tx + @cos(d.heading) * tz) / dist;
                if (@abs(diff) < 0.35) d.spin = 0.0; // it faces its way: done coming round the long way
                // Toward its way the short way, or the long way once its
                // body barred the short one. Backing does not replace this
                // turn or the stride: a step back is only for a tick the
                // stride could not move (below).
                const by = if (d.spin != 0.0) d.spin * most else clamp(diff, -most, most);
                back_turn = by;
                const turned = turnBy(d, g, body, &fences, by);
                // A rampage (state 8) is at the fence on purpose. Stepping
                // back or sidling walks it off, and the attack never starts.
                // The stride below clears the route when the body meets it.
                if (st != 8 and fences.n > 0 and @abs(by) > 1.0e-9 and turned < 0.5) {
                    // The way is behind and the short turn is barred. Step
                    // back only when the step ahead is not one the body can
                    // take (the nose is on a fence, or the next cell is
                    // water). A one-centimeter sidestep used to count as
                    // success and a Deinosuchus shuffled in place with its
                    // bank behind it. When the ground ahead is clear, the
                    // stride walks as it always did: backing up on every
                    // blocked turn made a chase and a fishing trip late.
                    var ahead_clear = face_was >= FACING;
                    if (face_was < FACING) {
                        const ahead_x = d.x + @sin(d.heading) * 0.5;
                        const ahead_z = d.z + @cos(d.heading) * 0.5;
                        if (g.m.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(ahead_x), g.cellOf(ahead_z))) {
                            var acopy = d.*;
                            var ashapes: [3]map_zig.Shape = undefined;
                            const ab = bodyOf(&acopy, &ashapes);
                            ahead_clear = ab.len == 0 or bodyTo(g, &acopy, ab, &fences, ahead_x, ahead_z, d.heading) >= 1.0;
                        }
                    }
                    var moved = false;
                    if (face_was < FACING and !ahead_clear) {
                        if (d.back <= 0.0) d.back = backMost(d);
                        const went = stepBack(d, g, body, &fences, dt, back_turn);
                        if (went > 0.0) {
                            d.back -= went;
                            // Facing the waypoint ends the backup only before
                            // the animal is stuck. Once it has stood, one
                            // short step that happens to face the way is not
                            // a way out.
                            if (d.back <= 1.0e-6 or (d.held < STUCK_SLIDE and @abs(wrapPi(std.math.atan2(d.w0x - d.x, d.w0z - d.z) - d.heading)) < 0.6)) d.back = -1.0;
                            moved = true;
                        } else {
                            const pace = @max(BACK_LEAST, d.walk * BACK_PACE) * dt;
                            if (crab(d, g, body, &fences, pace, false) > 0.0) moved = true else if (slideAlong(d, g, body, &fences, pace) > 0.0) moved = true;
                        }
                    }
                    if (face_was < FACING and ahead_clear) {
                        // The stride below still has somewhere to go.
                    } else if (moved) {
                        sidled = true;
                    } else if (d.spin != 0.0) {
                        d.spin = 0.0;
                        d.back = 0.0;
                    } else if (d.back == 0.0) {
                        d.back = backMost(d);
                    } else {
                        d.spin = if (diff >= 0.0) -1.0 else 1.0;
                    }
                }
                if (!sidled) {
                    // It keeps a little pace while it turns, as it always
                    // did. A stride that would enter the water or cross a
                    // fence is not taken: it slides along the shore instead,
                    // and the way is not given up for that one step. Cutting
                    // the pace off entirely left a long animal turning on the
                    // spot until the headway refused a bank it could reach.
                    const face = (@sin(d.heading) * tx + @cos(d.heading) * tz) / dist;
                    want *= @max(0.15, face);
                }
            }
        } else if (hyp(d.shy_x, d.shy_z) > 0.3 and (st == DS.DS_IDLE or st == DS.DS_WATCH or st == DS.DS_GREET)) {
            // Standing on top of another: turn away and take a few steps clear.
            const diff = wrapPi(std.math.atan2(d.shy_x, d.shy_z) - d.heading);
            _ = turnBy(d, g, body, &fences, clamp(diff, -2.0 * dt, 2.0 * dt));
            if (@abs(diff) < 1.0) want = d.walk * 0.5;
        }
        if (sidled) {
            d.speed = @max(BACK_LEAST, d.walk * BACK_PACE);
            d.y = g.m.roadY(d.x, d.z);
            return what;
        }
        // Weight: a big animal gathers way slowly and takes longer to pull
        // up, and a walking one eases down as it comes to the end of its way.
        const gain = clamp(6.5 / (0.5 + d.girth), t.Dinosaur_QUICK_LEAST, t.Dinosaur_QUICK_MOST);
        const brake = if (gain < t.Dinosaur_QUICK_MOST) @max(gain * t.Dinosaur_BRAKE, 2.0) else gain;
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
                const nx = d.x + fx * stride;
                const nz = d.z + fz * stride;
                if (!g.m.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(nx), g.cellOf(nz))) {
                    // Water, or a cell it may not walk. Do not take the
                    // stride. A bank sits on that edge, so the way stays and
                    // one clipped step does not refuse the goal. Slide along
                    // the shore toward the waypoint when that step is clear.
                    // Headway gives the way up if the body never comes nearer.
                    // A waypoint across a fence is given up by wayThrough.
                    d.speed = 0.0;
                    if (body.len > 0 and d.route_n > 0.0 and d.wn > 0.0) {
                        const rest = stride + left;
                        const by = slideAlong(d, g, body, &fences, rest);
                        if (by > 0.0) {
                            left = rest - by;
                            continue;
                        }
                    }
                    break;
                }
                if (body.len > 0) {
                    const f = bodyTo(g, d, body, &fences, nx, nz, d.heading);
                    if (f < 1.0) {
                        // Up to the fence, then along it if that still takes
                        // it on its way; at a waypoint its head has reached,
                        // that waypoint is done. Short of it, the body stops
                        // and the headway says when to give the way up: one
                        // blocked stride is not a give-up.
                        if (d.route_n > 0.0 and d.wn > 0.0) {
                            // Rampage: clear the route while the nose is still
                            // on the fence. The script attacks from here.
                            // Backing or sidling would walk it out of reach,
                            // and one blocked stride is not a give-up for any
                            // other errand.
                            if (st == 8) {
                                d.speed = 0.0;
                                d.route_n = 0.0;
                                d.wn = 0.0;
                                freshWay(d);
                                what |= DE.DE_BLOCKED;
                                d.y = g.m.roadY(d.x, d.z);
                                return what;
                            }
                            const rest = stride * (1.0 - f) + left;
                            const by = slideAlong(d, g, body, &fences, rest);
                            if (by > 0.0) {
                                left = rest - by;
                                continue;
                            }
                            const ax = d.w0x - d.x;
                            const az = d.w0z - d.z;
                            const along = hyp(ax, az);
                            if (along <= d.head_front + 2.0) {
                                popWaypoint(d);
                                what += 1;
                                d.speed = 0.0;
                                break;
                            }
                            // Facing a waypoint that sits across a fence: the
                            // way goes through it. Give it up at once. A step
                            // back is for a turn the nose or the tail bars,
                            // not for a wall the animal is already heading at.
                            if ((fx * ax + fz * az) / along >= FACING and wayThrough(d, g)) {
                                d.speed = 0.0;
                                d.route_n = 0.0;
                                d.wn = 0.0;
                                freshWay(d);
                                what |= DE.DE_BLOCKED;
                                break;
                            }
                            // The nose is on the fence and a slide toward this
                            // waypoint will not clear. Step aside even while
                            // facing it. One blocked stride is not a give-up:
                            // the headway does that, or the route would be
                            // planned again every tick.
                            const side = crab(d, g, body, &fences, rest, true);
                            if (side > 0.0) {
                                left = rest - side;
                                continue;
                            }
                            if (d.back == 0.0) d.back = backMost(d);
                            d.speed = 0.0;
                            break;
                        }
                        d.speed = 0.0;
                        d.route_n = 0.0;
                        d.wn = 0.0;
                        freshWay(d);
                        what |= DE.DE_BLOCKED;
                        break;
                    }
                    continue;
                }
                d.x = nx;
                d.z = nz;
            }
        }
        // The stride did not get it off this spot. Step back, and once it
        // has been within half a meter of where the hold started for
        // STUCK_SLIDE, keep trying every tick (a sidestep, then a slide
        // along the fence) until the body leaves or the way is given up.
        // A centimeter of creep used to count as moving, so the step never
        // ran. One barred step used to retire backing for the rest of the
        // waypoint. A rampage stays on the fence. A stride that already
        // moved the body is left alone.
        const tick_moved = hyp(d.x - x_was, d.z - z_was);
        const from_mark = hyp(d.x - d.ox, d.z - d.oz);
        // Only when the way is behind. Shoving an animal that still faces
        // its waypoint walked the Spinosaurus off the bank it was about
        // to swim from, and a hunter off its goat. A ranger jeep stuck
        // behind a dinosaur is the script's to step aside for.
        var face_now: f64 = 1.0;
        if (d.route_n > 0.0 and d.wn > 0.0) {
            const along = hyp(d.w0x - d.x, d.w0z - d.z);
            if (along > 0.05) face_now = (@sin(d.heading) * (d.w0x - d.x) + @cos(d.heading) * (d.w0z - d.z)) / along;
        }
        const chase_now = st == DS.DS_HUNT or st == DS.DS_FLEE or st == DS.DS_FIGHT or st == 8;
        const pinned = !chase_now and face_now < FACING and d.held >= STUCK_SLIDE and from_mark < 0.5 and tick_moved < 0.15;
        if (st != 8 and fences.n > 0 and d.route_n > 0.0 and d.wn > 0.0 and (pinned or (d.back > 0.0 and tick_moved == 0.0 and !chase_now))) {
            if (d.back <= 0.0) d.back = backMost(d);
            const pace = @max(BACK_LEAST, d.walk * BACK_PACE) * dt;
            var went = stepBack(d, g, body, &fences, dt, back_turn);
            if (went <= 0.0) went = crab(d, g, body, &fences, @max(pace, 0.5), true);
            if (went <= 0.0) went = slideAlong(d, g, body, &fences, @max(pace, 0.5));
            if (went > 0.0) {
                d.back -= went;
                d.speed = @max(BACK_LEAST, d.walk * BACK_PACE);
                if (d.back <= 1.0e-6) d.back = -1.0;
            }
        }
        // Wedged: it wanted to go but its body let it neither turn nor step
        // (a long animal in a corner, nose against one fence and tail against
        // the other). It shuffles a little, the way that presses least.
        if (body.len > 0 and (want > 0.0 or (d.route_n > 0.0 and d.wn > 0.0)) and d.x == x_was and d.z == z_was and d.heading == h_was)
            shuffle(d, g, body, &fences);
        d.y = g.m.roadY(d.x, d.z);
        return what;
    }
    /// Working its body round a fence (Matt, 2026-12-15: "Dinosaurs are still
    /// getting stuck on fences."). The way is planned for the middle. It
    /// still creeps at 0.15 of its pace while it turns. When the way lies
    /// more than about 75 degrees off where it faces (`FACING` is that
    /// cosine) and the next half meter is not a step the body can take, it
    /// steps back at `BACK_PACE` of its walk (at least `BACK_LEAST` m/s) up
    /// to `backMost` meters, comes round the long way when backing does not
    /// free the short way, and sidesteps along the fence when backing is
    /// barred (never into the water). A step that would enter the water or
    /// cross a fence is not taken; the way stays, so a bank on that edge is
    /// not refused for one clipped stride. It gives the way up when it has
    /// come no nearer its next waypoint for `HOLD_MOST` game-seconds (away
    /// from fences), or has not moved 2 m in that time while a fence is
    /// near. A new waypoint from the same spot does not start that clock
    /// over. From `STUCK_SLIDE` it keeps stepping back or sideways until it
    /// has moved or the way is given up. The way is also given up at once
    /// when the next waypoint lies across a fence.
    const FACING: f64 = 0.26;
    const BACK_PACE: f64 = 0.35;
    const BACK_LEAST: f64 = 0.6;
    const HOLD_MOST: f64 = 15.0;
    /// A sidestep or a step back that gains at least this much is taken,
    /// even when the body cannot clear the whole try. Less than this is
    /// rounding against a fence it is already touching, and must not count
    /// as a move (a one-centimeter sidestep used to cancel the step back).
    const SLIDE_BIT: f64 = 0.05;
    /// Game-seconds without coming nearer the waypoint before a short
    /// slide counts. A full step is taken at once.
    const STUCK_SLIDE: f64 = 2.0;
    /// True when a fence lies on the straight cell walk from where it
    /// stands to its next waypoint. A pathfinder's next cell is a neighbor
    /// and is clear; a waypoint set through a fence is not. Water is not a
    /// fence: a step into it is not taken, and the headway gives the way up
    /// if the body never comes nearer. A drink route whose chord only clips
    /// the shore is still a way.
    fn wayThrough(d: *const Dino, g: Ground) bool {
        var ax: i64 = g.cellOf(d.x);
        var az: i64 = g.cellOf(d.z);
        const bx: i64 = g.cellOf(d.w0x);
        const bz: i64 = g.cellOf(d.w0z);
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
    /// How far it steps back off a fence at a time: a third of its reach
    /// ahead, 1.5 to 4 m.
    fn backMost(d: *const Dino) f64 {
        return clamp(d.head_front / 3.0, 1.5, 4.0);
    }
    /// One step of backing off: straight back along its line, turned by
    /// `turn` as it goes if its body lets it, else straight. Each tried on
    /// a copy: only a step clear all through is taken. The meters it went,
    /// 0 if something behind it bars the step.
    fn stepBack(d: *Dino, g: Ground, body: []map_zig.Shape, fences: *const map_zig.Fences, dt: f64, turn: f64) f64 {
        const s = @min(d.back, @max(BACK_LEAST, d.walk * BACK_PACE) * dt);
        if (s <= 0.0) return 0.0;
        const bx = d.x - @sin(d.heading) * s;
        const bz = d.z - @cos(d.heading) * s;
        if (!g.m.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(bx), g.cellOf(bz))) return 0.0;
        if (body.len == 0) {
            d.x = bx;
            d.z = bz;
            d.heading += turn;
            return s;
        }
        for ([_]f64{ turn, 0.0 }) |by| {
            var t = d.*;
            var shapes: [3]map_zig.Shape = undefined;
            const b = bodyOf(&t, &shapes);
            // Already touching: the whole step is rarely clear, but the part
            // that does not go deeper still moves it off the spot.
            const f = bodyTo(g, &t, b, fences, bx, bz, t.heading + by);
            const went = hyp(t.x - d.x, t.z - d.z);
            if (went <= 1.0e-4 or (f < 1.0 and (went < SLIDE_BIT or !shortSlide(d)))) continue;
            d.x = t.x;
            d.z = t.z;
            d.heading = t.heading;
            d.neck_bend = t.neck_bend;
            d.tail_bend = t.tail_bend;
            @memcpy(body, b);
            return went;
        }
        return 0.0;
    }
    /// A step to the side, heading unchanged, toward the waypoint, when the
    /// way is off to the side and a turn would swing the nose or the tail
    /// through the fence. The other side is tried second. The meters it went,
    /// 0 if neither side is clear. While it already faces its way this is
    /// skipped, unless `any_face` (the nose is on the fence and the straight
    /// stride will not go).
    fn crab(d: *Dino, g: Ground, body: []map_zig.Shape, fences: *const map_zig.Fences, most: f64, any_face: bool) f64 {
        const ax = d.w0x - d.x;
        const az = d.w0z - d.z;
        const dist = hyp(ax, az);
        if (dist < 0.05 or most <= 0.0) return 0.0;
        const fx = @sin(d.heading);
        const fz = @cos(d.heading);
        if (!any_face and (fx * ax + fz * az) / dist >= FACING) return 0.0;
        const rx = fz;
        const rz = -fx;
        const sign: f64 = if (rx * ax + rz * az >= 0.0) 1.0 else -1.0;
        const s = @min(most, 0.5);
        const sides = [_]f64{ sign, -sign };
        for (sides) |k| {
            const nx = d.x + rx * k * s;
            const nz = d.z + rz * k * s;
            if (!g.m.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(nx), g.cellOf(nz))) continue;
            if (body.len == 0) {
                d.x = nx;
                d.z = nz;
                return s;
            }
            var t = d.*;
            var shapes: [3]map_zig.Shape = undefined;
            const b = bodyOf(&t, &shapes);
            const f = bodyTo(g, &t, b, fences, nx, nz, t.heading);
            const went = hyp(t.x - d.x, t.z - d.z);
            if (went <= 1.0e-4 or (f < 1.0 and (went < SLIDE_BIT or !shortSlide(d)))) continue;
            d.x = t.x;
            d.z = t.z;
            d.heading = t.heading;
            d.neck_bend = t.neck_bend;
            d.tail_bend = t.tail_bend;
            @memcpy(body, b);
            return went;
        }
        return 0.0;
    }
    /// A short slide (the body could not clear the whole try) is only for an
    /// animal that has already failed to come nearer, and not for a hunt, a
    /// flee or a fight: taking one pulled an Allosaurus off its goat. A full
    /// step is taken at once, in every state.
    fn shortSlide(d: *const Dino) bool {
        if (d.held < STUCK_SLIDE) return false;
        const st: i32 = @intFromFloat(d.state);
        return st != 6 and st != 7 and st != 23;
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
        var reach: f64 = 0.0;
        for (body) |b| reach = @max(reach, b.reach());
        var fences: map_zig.Fences = .{};
        g.m.gatherFences(d.x - FREE_MOST, d.z - FREE_MOST, d.x + FREE_MOST, d.z + FREE_MOST, reach, map_zig.BODY_ALL, &fences);
        const turns = [_]f64{ 0.0, 0.4, -0.4, 0.8, -0.8, 1.6, -1.6, std.math.pi };
        var ring: f64 = 0.0;
        while (ring <= FREE_MOST) : (ring += 0.5) {
            const ways: usize = if (ring == 0.0) 1 else 16;
            var k: usize = 0;
            while (k < ways) : (k += 1) {
                // Straight back, then to either side of that, further round.
                const m: f64 = @floatFromInt((k + 1) / 2);
                const off = if (k % 2 == 1) m else -m;
                const a = d.heading + std.math.pi + off * (std.math.pi / 8.0);
                const x = d.x + @sin(a) * ring;
                const z = d.z + @cos(a) * ring;
                const cx = g.cellOf(x);
                const cz = g.cellOf(z);
                if (!g.inBounds(cx, cz) or !g.walkable(cx, cz) or g.regionAt(cx, cz) != here) continue;
                for (turns) |turn| {
                    const h = d.heading + turn;
                    if (g.m.depthAmong(&fences, x, z, @sin(h), @cos(h), body) > 0.0) continue;
                    d.x = x;
                    d.z = z;
                    d.heading = h;
                    d.neck_bend = 0.0;
                    d.tail_bend = 0.0;
                    return true;
                }
            }
        }
        return false;
    }
    const FREE_MOST: f64 = 8.0;
    /// A small step or turn that leaves its body pressing least on the
    /// fences about it (`Map.contactAmong`), never deeper over one than it is
    /// (each tried with `bodyTo`, its neck and tail bending as they need).
    fn shuffle(d: *Dino, g: Ground, body: []map_zig.Shape, fences: *const map_zig.Fences) void {
        const margin = 0.3;
        var best = g.m.contactAmong(fences, d.x, d.z, @sin(d.heading), @cos(d.heading), body, margin) - 1.0e-4;
        var pick: ?Dino = null;
        var k: usize = 0;
        while (k < 10) : (k += 1) {
            var x = d.x;
            var z = d.z;
            var h = d.heading;
            if (k < 8) {
                const a = d.heading + @as(f64, @floatFromInt(k)) * (std.math.pi / 4.0);
                x += @sin(a) * 0.2;
                z += @cos(a) * 0.2;
                if (!g.m.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(x), g.cellOf(z))) continue;
            } else {
                h += if (k == 8) @as(f64, 0.08) else -0.08;
            }
            var t = d.*;
            var shapes: [3]map_zig.Shape = undefined;
            const b = bodyOf(&t, &shapes);
            if (bodyTo(g, &t, b, fences, x, z, h) < 1.0) continue;
            const c = g.m.contactAmong(fences, t.x, t.z, @sin(t.heading), @cos(t.heading), b, margin);
            if (c < best) {
                best = c;
                pick = t;
            }
        }
        if (pick) |t| {
            d.x = t.x;
            d.z = t.z;
            d.heading = t.heading;
            d.neck_bend = t.neck_bend;
            d.tail_bend = t.tail_bend;
            _ = bodyOf(d, body[0..3]);
        }
    }
    /// Dinosaur.vigor: how much of its speed and strength it has, by its
    /// age (the last fifth of its life, in parks too since 2026-12-13), its health, an empty stomach and a lame leg.
    pub fn vigorOf(self: *const Animals, d: *const Dino) f64 {
        return vigorBy(d.age, d.life, d.health, d.hunger, d.thirst, 0.65) * (1.0 - self.tune.Dinosaur_LAME_SLOW * d.lame);
    }

    /// A frame: how closely each dinosaur is watched, the time to pose its
    /// skeleton by, and where it is drawn between the last tick's start and
    /// its end. Fills `d_shown` with (row, level, pose time, yaw, x, y, z)
    /// for those in view or due a pose.
    pub fn dinoDraw(self: *Animals, eye: [3]f64, fwd: [3]f64, far: f64, cam: bool, alpha: f64, frame: u64, dt: f64) void {
        self.d_shown.clear();
        var i: usize = 0;
        while (i < self.dinos.slots) : (i += 1) {
            if (self.d_live[i] == 0) continue;
            const d = self.dinoRow(i);
            if (bits(d.flags) & sp.GONE != 0) continue;
            const lod: f64 = if (cam) self.watched(d.x, d.y, d.z, eye, fwd, far) else 0.0;
            d.lod = lod;
            var adt = dt;
            if (lod >= 2.0) {
                d.pose_owed += dt;
                const every: u64 = if (lod >= 3.0) 30 else 3;
                if ((frame +% @as(u64, @intFromFloat(@max(0.0, d.number)))) % every != 0) {
                    adt = 0.0;
                } else {
                    adt = @min(d.pose_owed, 0.5);
                    d.pose_owed = 0.0;
                }
            }
            if (lod >= 3.0 and adt <= 0.0) continue;
            const a = clamp(alpha, 0.0, 1.0);
            const carried = bits(d.flags) & sp.CARRIED != 0;
            self.d_shown.push(@floatFromInt(i));
            self.d_shown.push(@floatCast(lod));
            self.d_shown.push(@floatCast(adt));
            self.d_shown.push(@floatCast(lerpAngle(d.pheading, d.heading, a)));
            // A carried animal is where its carrier has it.
            self.d_shown.push(@floatCast(if (carried) d.x else lerp(d.px, d.x, a)));
            self.d_shown.push(@floatCast(if (carried) d.y else lerp(d.py, d.y, a)));
            self.d_shown.push(@floatCast(if (carried) d.z else lerp(d.pz, d.z, a)));
        }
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

    /// How many of `kind` are within `reach2` (squared) of the eye, drawn
    /// between where the tick began and where it ended by `alpha`.
    pub fn stockShown(self: *Animals, kind: u32, eye: [3]f64, reach2: f64, alpha: f64) usize {
        var n: usize = 0;
        var i: usize = 0;
        while (i < self.stock.slots) : (i += 1) {
            if (self.s_live[i] == 0) continue;
            const a = self.stockRow(i);
            if (a.kind != @as(f64, @floatFromInt(kind)) or a.has(SF.SF_GONE)) continue;
            if (self.inView(a, eye, reach2, alpha)) n += 1;
        }
        return n;
    }
    inline fn inView(self: *const Animals, a: *const Stock, eye: [3]f64, reach2: f64, alpha: f64) bool {
        _ = self;
        const x = lerp(a.px, a.x, alpha) - eye[0];
        const y = lerp(a.py, a.y, alpha) - eye[1];
        const z = lerp(a.pz, a.z, alpha) - eye[2];
        return x * x + y * y + z * z <= reach2;
    }
    /// Fills `out` (INSTANCE floats each) with those `stockShown` counted, and
    /// eases each one's head and its lying down by `step` seconds.
    pub fn stockRender(self: *Animals, kind: u32, eye: [3]f64, reach2: f64, alpha: f64, step: f64, out: []f32) usize {
        var n: usize = 0;
        var i: usize = 0;
        const kd = &self.kinds[@min(kind, sp.KINDS - 1)];
        while (i < self.stock.slots) : (i += 1) {
            if (self.s_live[i] == 0) continue;
            const a = self.stockRow(i);
            if (a.kind != @as(f64, @floatFromInt(kind)) or a.has(SF.SF_GONE)) continue;
            if (!self.inView(a, eye, reach2, alpha)) continue;
            if ((n + 1) * INSTANCE > out.len) break;
            const o = out[n * INSTANCE .. (n + 1) * INSTANCE];
            n += 1;
            const dead = a.has(SF.SF_DEAD);
            const s = self.sizeOf(a);
            const yaw = lerpAngle(a.pheading, a.heading, alpha);
            const c = @cos(yaw) * s;
            const sn = @sin(yaw) * s;
            var y = lerp(a.py, a.y, alpha);
            if (dead) {
                // Lies on its side.
                y += 0.16 * s;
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
            const lying = !dead and (a.state == ST.ST_REST or a.state == ST.ST_WALLOW or a.state == ST.ST_SHADE) and a.speed < 0.05;
            a.lie = moveToward(a.lie, if (lying) 1.0 else 0.0, step * 1.2);
            var ph = @rem(a.phase * 0.5, 1.0);
            if (ph < 0.0) ph += 1.0;
            o[16] = @floatCast(ph);
            o[17] = @floatCast(stride);
            o[18] = @floatCast(if (controlled) a.head else a.head * a.head * (3.0 - 2.0 * a.head));
            // w: whole part the mud on it in fifteenths, fraction how far it is lying down.
            o[19] = @floatCast(@floor(clamp(a.mud, 0.0, 1.0) * 15.0) + @min(a.lie, 0.99));
        }
        return n;
    }
};
