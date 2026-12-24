//! Shared park and reserve animal records. The native kernel owns motion,
//! health and needs. Family links use permanent animal numbers, not slots
//! which can be reused as soon as a carcass is cleared.
const std = @import("std");
const park = @import("park");
const rules = @import("content").rules;
const Species = @import("../../integration/catalog.zig").Species;
const allocator = park.storage.host.allocator;
const fishery = @import("../wildlife/fishery.zig");
const Writer = std.Io.Writer;
const Reader = std.Io.Reader;

pub const Profile = struct {
    grow: f64 = 5,
    brood: [2]u8 = .{ 2, 4 },
    every: f64 = 10,
    herd: u16 = 14,
    males: u16 = 99,
    spread: i32 = 7,
    territory: i32 = 0,
    /// Only the oldest grown female of a band lays.
    one_mother: bool = false,
    browse: f64 = 0,
    /// Eats grass, and strips leaves only once the grass around it is gone.
    fallback_browse: bool = false,
    safe: bool = false,
    night: bool = false,
    run: f64 = 0,
    /// Its senses beside an ordinary animal's.
    keen: park.senses.Keen = .{},
    /// Which way it runs from a hunter.
    flight: Bolt = .away,
    /// It leaps onto the back of prey bigger than itself (`riding.zig`).
    rides: bool = false,
    /// Any of them that bolts calls, and its whole herd takes notice.
    calls: bool = false,
};

pub const Bolt = enum {
    away, // straight away from the hunter
    scatter, // each its own way
    together, // the whole herd the same way
};

// Wildlife.ECO. The catalog's prices, anatomy, food and movement rates
// remain per park. Keep the ecology keyed by species instead of slot.
pub const SpeciesId = enum(u8) {
    edmontosaurus,
    deinonychus,
    thescelosaurus,
    deinosuchus,
    stegosaurus,
    allosaurus,
    ankylosaurus,
    triceratops,
    quetzalcoatlus,
    brachiosaurus,
    spinosaurus,
    tyrannosaurus,
    other,
    pub fn of(id: []const u8) SpeciesId {
        return std.meta.stringToEnum(SpeciesId, id) orelse .other;
    }

    pub fn profile(sp: SpeciesId) Profile {
        return switch (sp) {
            .edmontosaurus => .{ .browse = 0.25, .keen = .{ .ears = 1.4 }, .flight = .together, .calls = true },
            .deinonychus => .{ .night = true, .grow = 4, .brood = .{ 2, 3 }, .every = 8, .herd = 6, .males = 3, .spread = 6, .territory = 22, .rides = true, .keen = .{ .sight = 1.3, .ears = 1.2 } },
            .thescelosaurus => .{ .grow = 4, .brood = .{ 2, 4 }, .every = 8, .herd = 12, .spread = 6, .browse = 0.3, .keen = .{ .sight = 1.15, .nose = 0.8, .ears = 1.3 }, .flight = .scatter },
            .triceratops => .{ .grow = 6, .brood = .{ 2, 3 }, .herd = 8, .fallback_browse = true, .keen = .{ .sight = 0.85, .nose = 1.4 } },
            .stegosaurus => .{ .grow = 6, .brood = .{ 1, 3 }, .every = 12, .herd = 6, .browse = 0.6, .keen = .{ .sight = 0.7, .nose = 1.3 } },
            .allosaurus => .{ .grow = 6, .brood = .{ 2, 3 }, .every = 9, .herd = 3, .males = 1, .spread = 6, .territory = 28 },
            .ankylosaurus => .{ .grow = 6, .brood = .{ 1, 3 }, .every = 12, .herd = 5, .browse = 0.15, .keen = .{ .sight = 0.7, .nose = 1.3 } },
            .deinosuchus => .{ .night = true, .grow = 8, .every = 12, .herd = 3, .males = 1, .spread = 5, .territory = 20 },
            .quetzalcoatlus => .{ .brood = .{ 1, 2 }, .one_mother = true, .herd = 4, .males = 2, .spread = 8, .territory = 40, .keen = .{ .sight = 1.4 } },
            .brachiosaurus => .{ .grow = 9, .brood = .{ 1, 2 }, .every = 18, .herd = 6, .spread = 9, .safe = true, .browse = 1, .keen = .{ .sight = 1.3, .nose = 0.8 } },
            .spinosaurus => .{ .grow = 7, .brood = .{ 1, 3 }, .herd = 2, .males = 1, .spread = 8, .territory = 32, .run = 5 },
            .tyrannosaurus => .{ .grow = 8, .brood = .{ 1, 3 }, .herd = 2, .males = 1, .spread = 8, .territory = 36, .run = 5 },
            .other => .{},
        };
    }
};
/// Days a clutch takes to hatch, least and most, for every species (Matt,
/// 2026-12-22). Each clutch rolls its own time. Eggs bought at a hatchery
/// keep `settings.incubation`.
pub const incubation = [2]f64{ 2, 3 };
pub const species_count = @backingInt(SpeciesId.other) + 1;
pub const Gene = struct {
    build: f64 = 1,
    pace: f64 = 1,
    life_factor: f64 = 1,
    pub fn valid(self: Gene) bool {
        return self.build >= 0.5 and self.build <= 1.5 and self.pace >= 0.5 and self.pace <= 1.5 and self.life_factor >= 0.8 and self.life_factor <= 1.2;
    }
};
/// Shared by AnimalControl and the skeleton. Impact is 34 percent into
/// each model's own cycle, including the slow Tyrannosaurus bite.
pub const Bite = struct {
    pub const raptor = 0.59;
    pub const theropod = 0.84;
    pub const tyrannosaur = 1.12;
    pub const spinosaur = 0.92;
    pub const crocodilian = 1.03;
    pub const pterosaur = 0.69;
    pub const pig = 0.8;

    pub fn period(kind: SpeciesId) f64 {
        return switch (kind) {
            .deinonychus => raptor,
            .allosaurus => theropod,
            .tyrannosaurus => tyrannosaur,
            .spinosaurus => spinosaur,
            .deinosuchus => crocodilian,
            .quetzalcoatlus => pterosaur,
            else => 0.8,
        };
    }
};

/// Every animal's attack (Matt, 2026-12-20: "Every animal should have an
/// attack, including herbivores"). One strike mechanic serves the played
/// animal and the AI's defense alike: `Manual.action == .strike` runs for
/// `Weapon.period` seconds, lands at `animal_control.impact` of it, and the
/// drawn pose follows the move. Carnivores bite with their `attack`. The
/// others hit back with `defense`, or `strength` where the catalog gives
/// them none, so their weapon never makes them hunters.
pub const Weapon = enum(u8) {
    bite, // jaws, the carnivores
    kick, // a leg strikes forward: Brachiosaurus, Edmontosaurus, Thescelosaurus
    gore, // head down, horns driven up: Triceratops
    tail, // a sideways tail swing that hits beside and behind: Stegosaurus, Ankylosaurus
    rear, // up on the hind legs, front hooves strike down: goats
    tusk, // a tusk thrust upward: pigs

    pub fn of(kind: SpeciesId) Weapon {
        return switch (kind) {
            .brachiosaurus, .edmontosaurus, .thescelosaurus => .kick,
            .triceratops => .gore,
            .stegosaurus, .ankylosaurus => .tail,
            .other => .kick,
            else => .bite,
        };
    }

    /// Seconds per strike. Bites keep each model's own jaw cycle.
    pub fn period(kind: SpeciesId) f64 {
        return switch (of(kind)) {
            .bite => Bite.period(kind),
            .kick => switch (kind) {
                .brachiosaurus => 1.5,
                .edmontosaurus => 1.0,
                else => 0.7,
            },
            .gore => 1.1,
            .tail => if (kind == .ankylosaurus) 1.2 else 1.3,
            .rear, .tusk => unreachable,
        };
    }

    /// Damage a second of contact, the same unit as the catalog's attack
    /// and defense. Only species with neither take a figure from here.
    pub fn strength(kind: SpeciesId, attack: f64, defense: f64) f64 {
        if (of(kind) == .bite) return attack;
        if (defense > 0) return defense;
        return switch (kind) {
            .edmontosaurus => 12,
            .thescelosaurus => 5,
            else => 5,
        };
    }

    /// Hits beside and behind instead of ahead.
    pub fn behind(self: Weapon) bool {
        return self == .tail;
    }
};

/// Livestock strikes. A pig's tusk keeps Bite.pig. A goat rears and kicks
/// with its front hooves.
pub const StockWeapon = struct {
    pub const goat_period = 0.9;
    pub const goat_damage = 4.0; // per second of the strike, like the pig's 6
};

pub const Manual = struct {
    /// `lunge`, `grip`, `held` and `fish`: the ambush from the water
    /// (`wildlife/lurker.zig`). A gripped animal of either kind is `held`.
    /// `ride`: on the back of bigger prey (`riding.zig`).
    /// Saves store the index, so new actions go at the end.
    action: enum(u8) { none, eat, drink, strike, rest, lunge, grip, held, fish, ride } = .none,
    remaining: f64 = 0,
    dx: f64 = 0,
    dz: f64 = 0,
    run: bool = false,
    /// Between two moves: a hunter's breath after a bite, or an animal that
    /// a much bigger one threw (`heft.throw`). It can start nothing yet.
    pub fn recovering(a: Manual) bool {
        return a.action == .none and a.remaining > 0;
    }
    pub fn valid(a: Manual) bool {
        return a.remaining >= 0 and a.remaining <= 8 and @abs(a.dx) <= 1 and @abs(a.dz) <= 1;
    }
};
pub const Food = enum(u8) { none, grass, tree, eggs, fish };
pub const Block = enum(u8) {
    ready,
    sterile,
    immature,
    outside,
    old,
    hungry,
    injured,
    comfort,
    subordinate,
    unmated,
    contested, // a grown rival of her kind is on her ground
    capacity,
    crowded,
    asleep,
    male,
    neutered,
    mate_far,
    thin, // poorly fed for days (`condition.zig`)
    scouting, // a flyer on the way to a safer place to nest (`nest_site.zig`)
};
pub const Water = struct {
    version: u64 = 0,
    wading: bool = false,
    first: i32 = -1,
    cooldown: f64 = 0,
    bank: i32 = -1,
    target: i32 = -1,
    poor: f64 = 0,
    balance: f64 = 0,
    misses: u8 = 0,
    catch_tick: u64 = 0,
    catch_kg: f64 = 0,
    rest: f64 = 0,
    fn valid(a: Water, limit: usize) bool {
        return a.first >= -1 and a.first < limit and a.cooldown >= 0 and a.cooldown <= 45 and a.bank >= -1 and a.bank < limit and a.target >= -1 and a.target < limit and
            a.poor >= 0 and a.poor <= 90 and @abs(a.balance) <= 1e6 and a.misses <= 4 and a.catch_kg >= 0 and a.catch_kg <= 640 and a.rest >= 0 and a.rest <= 120;
    }
};
/// Why a flyer is aloft away from its route. `played`: the player flies it
/// (`player/played_flight.zig`), and `Flight` holds the free flight's
/// velocity instead of a route (x, z: horizontal velocity, y: bank,
/// top: climb rate).
///
/// `stoop` and `glide` (`lift` in a few old saves) are the AI's own free flight on a hunt from
/// the air (`wildlife/flyer_hunt.zig`). Saves store the index, so new ones
/// go at the end.
pub const Stray = enum(u8) {
    none,
    storm,
    fish,
    played,
    stoop,
    lift,
    glide,

    /// Flown by its velocity, kept in `Flight`, not along a fixed arc.
    pub fn free(self: Stray) bool {
        return switch (self) {
            .none, .storm, .fish => false,
            .played, .stoop, .lift, .glide => true,
        };
    }
};
pub const Flight = struct {
    x: f64 = 0,
    y: f64 = 0,
    z: f64 = 0,
    top: f64 = 0,
    elapsed: f64 = 0,
    span: f64 = 0,
    goal: i32 = -1,
    carry: u32 = 0,
    away: f64 = 0,
    check: f64 = 0,
    rest: f64 = 0,
    stray: Stray = .none,
    fn valid(a: Flight, limit: usize, airborne: bool) bool {
        return @abs(a.x) <= 8192 and @abs(a.y) <= 8192 and @abs(a.z) <= 8192 and @abs(a.top) <= 1e6 and
            a.elapsed >= 0 and a.elapsed <= a.span and a.span <= 1e5 and a.goal >= -1 and a.goal < limit and
            (!airborne or (a.goal >= 0 and a.span > 0)) and a.away >= 0 and a.away <= 125 and a.check >= 0 and a.check <= 8 and a.rest >= 0 and a.rest <= 90;
    }
};
pub const Temperament = enum(u2) {
    sociable,
    watchful,
    curious,
    easygoing,

    pub fn label(t: Temperament) []const u8 {
        return switch (t) {
            .sociable => "Sociable",
            .watchful => "Watchful",
            .curious => "Curious",
            .easygoing => "Easygoing",
        };
    }
};

/// The reason for a walk remains valid only for that route. The social
/// clock, by contrast, survives a change of plans (including an alarm).
pub const Routine = struct {
    pub const Errand = enum(u8) { none, mud, dust, bask, crowd, ranger };
    errand: Errand = .none,
    focus: i32 = -1, // cell of a guest, wallow, or moving companion
    lead: bool = false,
    available: u64 = 0,
    chorus_day: u64 = 0,
    answer_at: u64 = 0,
    shunned: u64 = 0,
    shunned_stock: bool = false,

    pub fn active(self: Routine) bool {
        return !std.meta.eql(self, Routine{});
    }

    pub fn check(self: Routine, limit: usize) !void {
        if (self.focus < -1 or self.focus >= limit or self.shunned > 1 << 53 or
            self.available > std.math.maxInt(i64) or self.answer_at > std.math.maxInt(i64) or
            self.chorus_day > std.math.maxInt(i64)) return error.InvalidAnimalRecord;
    }
};

pub const Bio = struct {
    species: u8 = 0,
    kind: SpeciesId = .other,
    genome: f64 = 1,
    life_factor: f64 = 1,
    pace: f64 = 1,
    comfort: f64 = 1,
    name: [96]u8 = @splat(0),
    name_len: u8 = 0,
    birth_tick: u64 = 0,
    mother: u32 = 0,
    sire: u32 = 0,
    band: u32 = 0,
    leader: u32 = 0,
    group_size: u16 = 1,
    center_x: f64 = 0,
    center_z: f64 = 0,
    loose: bool = false,
    edge: i64 = -1,
    vulture: f64 = 0,
    ease: f64 = 0,
    manual: Manual = .{},
    feeder_coverage: f64 = 0,
    food: Food = .none,
    food_cell: i32 = -1,
    breeding: Block = .immature,
    wins: u32 = 0,
    breed_days: f64 = 0,
    sterile: bool = false,
    spay_wanted: bool = false,
    from_nest: bool = false,
    water: Water = .{},
    air: Flight = .{},
    airborne: bool = false,
    foray: i32 = -1,
    kills: u32 = 0,
    pursuit: i32 = -1,
    raid: u32 = 0,
    challenged: u64 = 0,
    called: u64 = 0,
    killed_tick: u64 = 0,
    kill_x: f64 = 0,
    kill_z: f64 = 0,

    // Like DinoRoutine, tie the trait to species and hatch number. It
    // survives renaming and slot reuse, and consumes no decision draws.
    pub fn temperament(self: *const Bio, number: f64) Temperament {
        const kind: u64 = if (self.kind == .other) 256 + @as(u64, self.species) else @backingInt(self.kind);
        var stream = park.rng.at(0x7472616974, @intFromFloat(number), kind, 1);
        return @fromBackingInt(@intCast(stream.below(4)));
    }

    pub fn label(self: *const Bio) []const u8 {
        return self.name[0..self.name_len];
    }
    pub fn gene(self: *const Bio, build: f64) Gene {
        return .{ .build = build, .pace = self.pace, .life_factor = self.life_factor };
    }
    fn check(self: *const Bio, limit: usize) !void {
        if (self.vulture < 0 or self.vulture > 1e12 or self.edge < -1 or self.edge > 0x1ffffff or !self.water.valid(limit) or !self.air.valid(limit, self.airborne) or !self.manual.valid() or self.name_len > self.name.len or !validName(self.label()) or
            !self.gene(1).valid() or self.genome < 0 or self.genome > 1 or self.comfort < 0 or self.comfort > 1 or
            self.pursuit < -1 or self.pursuit >= limit or self.feeder_coverage < 0 or self.feeder_coverage > 1 or self.food_cell < -1 or self.food_cell >= limit or
            (self.food != .none and self.food_cell < 0) or self.group_size == 0 or self.ease < 0 or self.ease > 1 or @abs(self.center_x) > 8192 or @abs(self.center_z) > 8192 or
            self.breed_days < 0 or self.breed_days > 1e6 or self.foray < -1 or self.foray >= limit or
            @abs(self.kill_x) > 8192 or @abs(self.kill_z) > 8192 or (self.sterile and self.spay_wanted)) return error.InvalidAnimalRecord;
    }
};
pub fn validName(name: []const u8) bool {
    if (name.len > 96 or (std.unicode.utf8CountCodepoints(name) catch return false) > 24) return false;
    for (name) |c| if (c < 32 or c == 127) return false;
    return true;
}
pub const Nest = struct {
    id: u32,
    cell: u32,
    species: u8,
    count: u8,
    days: f64,
    band: u32,
    mother: u32,
    sire: u32,
    genes: [2]Gene,
};
pub const Band = struct {
    /// A herd of goats or pigs. `first` and `lead` are then stock rows.
    livestock: bool = false,
    region: i32 = -1,
    changed: bool = false,
    first: ?usize = null,
    lead: ?usize = null,
    eldest: ?usize = null,
    size: u16 = 0,
    adults: u16 = 0,
    males: u16 = 0,
    x: f64 = 0,
    z: f64 = 0,
};
pub const Pen = struct {
    count: u16 = 0,
    predators: u16 = 0,
    space: usize = 0,
    cells: usize = 0,
    pool: usize = 0,
    forest: f64 = 0,
    herbivore_kg: f64 = 0,
    feeders: u16 = 0,
    weak: bool = false,
    water: bool = false,
};
pub const Plant = struct {
    cell: i32,
    leaves: f64 = 1,
    fruit: f64 = 1,
    last: f64 = 0,
    strain: f64 = 0,
    /// A `sapling` is a young tree on the map. Its `fruit` is how far it has
    /// grown toward its first crop. Saves store the index.
    stage: enum(u8) { growing, snag, seed, giant_seed, sapling } = .growing,

    pub fn alive(self: Plant) bool {
        return self.stage == .growing or self.stage == .sapling;
    }

    pub fn seed(self: Plant) bool {
        return self.stage == .seed or self.stage == .giant_seed;
    }
    fn valid(self: Plant, clock: f64, limit: usize) bool {
        if (self.cell < 0 or self.cell >= limit) return false;
        if ((park.world.get().map.tree[@intCast(self.cell)] == 0) != self.seed()) return false;
        return self.leaves >= 0 and self.leaves <= 1 and self.fruit >= 0 and self.fruit <= 1 and
            self.last >= 0 and self.last <= clock and self.strain >= 0 and self.strain <= 1;
    }
};
pub const State = struct {
    /// Saved orders and records, kept between sessions.
    next_nest: u32 = 1,
    nests: std.ArrayList(Nest) = .empty,
    next_band: u32 = 1,
    plants: std.ArrayList(Plant) = .empty,
    lost_trees: u32 = 0,
    /// What each band remembers of places, by species and band (`memory.zig`).
    places: std.ArrayList(@import("memory.zig").Place) = .empty,
    /// What each hunter has learned about its prey (`lessons.zig`).
    lessons: std.ArrayList(@import("lessons.zig").Lesson) = .empty,
    /// What flyers carry or let fall (`wildlife/flyer_load.zig`).
    loads: std.ArrayList(@import("../wildlife/flyer_load.zig").Load) = .empty,
    fish: std.ArrayList(fishery.Patch) = .empty,
    caught: f64 = 0,
    survey: fishery.Survey = .{},
    records: @import("../survival/reserve_records.zig").Ledger = .{},
    // Scratch for the second-by-second census. Never checkpointed. The
    // result of the survey on each animal is all it needs until the next one.
    bands: std.AutoHashMapUnmanaged(u64, Band) = .empty,
    pens: std.AutoHashMapUnmanaged(i32, Pen) = .empty,
    next: std.ArrayList(?usize) = .empty,
    adults: std.ArrayList(usize) = .empty,
    /// A borrowed view of this park's immutable definitions, refreshed
    /// before each tick. Captured oracle scenes have no catalog.
    species: []const Species = &.{},
    deaths: u64 = 0,
    /// Row of the last dinosaur killed this tick, plus one (0 = none).
    last_dead: u64 = 0,
    kills: u64 = 0,
    traveler: @import("hunting_owner.zig").Traveler = .{},
    tracks: ?*@import("animal_tracks.zig").State = null,
    lightning: bool = false,
    /// The player's animal is told to lie low: to sink in the water
    /// (`lurker.zig`) or to stalk on land (`stalking.prowls`). Set from the
    /// saved input before each step (`wildlife.prepare`).
    crouched: bool = false,
    /// How far the player's stalker is down, before and after the last step,
    /// for the eye that goes down with it. Drawing only, so never saved.
    stoop: [2]f64 = @splat(0),
    day: u64 = 1,
    day_fraction: f64 = 0,
    storm: bool = false,
    severe: bool = false,

    pub fn deinit(self: *State) void {
        if (self.tracks) |tracks| tracks.deinit();
        self.nests.deinit(allocator);
        self.places.deinit(allocator);
        self.lessons.deinit(allocator);
        self.loads.deinit(allocator);
        self.plants.deinit(allocator);
        self.fish.deinit(allocator);
        self.survey.deinit();
        self.records.deinit();
        self.bands.deinit(allocator);
        self.pens.deinit(allocator);
        self.next.deinit(allocator);
        self.adults.deinit(allocator);
    }

    pub fn index(self: *const State, id: u32) ?usize {
        for (self.nests.items, 0..) |nest, i| if (nest.id == id) return i;
        return null;
    }

    pub fn eggCount(self: *const State) usize {
        var n: usize = 0;
        for (self.nests.items) |nest| n += nest.count;
        return n;
    }
};

// Append to DIN1. No host padding or pointers enter a checkpoint.
// Only writes when live state requires this extension.
const tag = "ECO1";
const feeder_tag = "ECO2";
const familiar_tag = "ECO3";
const places_tag = "ECO4";
const routine_tag = "ECO5";
const social_fields = std.meta.fieldNames(@import("../wildlife/stock.zig").Social);
pub fn write(batch: *const @import("dinos.zig").DinoBatch, out: *Writer) !void {
    const wild = &batch.ecology;
    const k = batch.kernel;
    const sources = for (k.s_live, 0..) |live, id| {
        if (live != 0 and batch.stock.social[id].source_lot != 0) break true;
    } else false;
    const routines = for (k.d_live, 0..) |live, id| {
        if (live != 0 and batch.plans[id].routine.active()) break true;
    } else false;
    const places = routines or for (k.d_live, 0..) |live, id| {
        if (live != 0 and batch.plans[id].hasPlaces()) break true;
    } else false;
    const companions = places or for (k.d_live, 0..) |live, id| {
        if (live != 0 and batch.plans[id].familiar != 0) break true;
    } else false;
    try out.writeAll(if (routines) routine_tag else if (places) places_tag else if (companions) familiar_tag else if (sources) feeder_tag else tag);
    const limit = park.world.get().map.flags.len;
    for (k.d_live, 0..) |live, id| {
        if (live == 0) continue;
        const row = &batch.plans[id].wild;
        try row.check(limit);
        try encode(out, row.*);
        if (companions) {
            try encode(out, batch.plans[id].familiar);
            try encode(out, batch.plans[id].reply_at);
        }
        if (places) {
            try batch.plans[id].checkPlaces(limit);
            try encode(out, batch.plans[id].bed);
            try encode(out, batch.plans[id].patrol_post);
        }
        if (routines) {
            try batch.plans[id].routine.check(limit);
            try encode(out, batch.plans[id].routine);
        }
    }
    try encode(out, batch.stock.next_band);
    for (k.s_live, 0..) |live, id| {
        if (live == 0) continue;
        const data = batch.stock.social[id];
        try data.check();
        inline for (social_fields) |field| {
            if (companions or sources or !std.mem.eql(u8, field, "source_lot")) try encode(out, @field(data, field));
        }
    }
    try encode(out, wild.lost_trees);
    try encode(out, @as(u32, @intCast(wild.plants.items.len)));
    for (wild.plants.items) |plant| try encode(out, plant);
    try encode(out, wild.caught);
    try encode(out, @as(u32, @intCast(wild.fish.items.len)));
    for (wild.fish.items) |patch| try encode(out, patch);
    try wild.records.write(out);
    try encode(out, wild.next_band);
    try encode(out, wild.next_nest);
    try encode(out, @as(u16, @intCast(wild.nests.items.len)));
    for (wild.nests.items) |n| try encode(out, n);
}
pub fn read(batch: *@import("dinos.zig").DinoBatch, in: *Reader) !void {
    const fmt = try in.take(tag.len);
    const routines = std.mem.eql(u8, fmt, routine_tag);
    const places = routines or std.mem.eql(u8, fmt, places_tag);
    const companions = places or std.mem.eql(u8, fmt, familiar_tag);
    const sources = companions or std.mem.eql(u8, fmt, feeder_tag);
    if (!sources and !std.mem.eql(u8, fmt, tag)) return error.InvalidDinoLength;
    const k = batch.kernel;
    const limit = park.world.get().map.flags.len;
    for (k.d_live, 0..) |live, id| {
        if (live == 0) continue;
        const row = &batch.plans[id].wild;
        try decode(in, row);
        if (companions) {
            try decode(in, &batch.plans[id].familiar);
            try decode(in, &batch.plans[id].reply_at);
        }
        if (places) {
            try decode(in, &batch.plans[id].bed);
            try decode(in, &batch.plans[id].patrol_post);
            try batch.plans[id].checkPlaces(limit);
        }
        if (routines) {
            try decode(in, &batch.plans[id].routine);
            try batch.plans[id].routine.check(limit);
        }
        try row.check(limit);
    }
    const wild = &batch.ecology;
    try decode(in, &batch.stock.next_band);
    if (batch.stock.next_band == 0) return error.InvalidAnimalRecord;
    for (k.s_live, 0..) |live, id| {
        if (live == 0) continue;
        inline for (social_fields) |field| {
            if (sources or !std.mem.eql(u8, field, "source_lot")) try decode(in, &@field(batch.stock.social[id], field));
        }
        try batch.stock.social[id].check();
    }
    try decode(in, &wild.lost_trees);
    const total = try in.takeInt(u32, .little);
    if (total > limit or total > in.bufferedLen() / 37) return error.InvalidPlant;
    try wild.plants.ensureTotalCapacity(allocator, total);
    var previous: i32 = -1;
    for (0..total) |_| {
        var plant: Plant = undefined;
        try decode(in, &plant);
        if (!plant.valid(k.pasture.clock, limit) or plant.cell <= previous) return error.InvalidPlant;
        wild.plants.appendAssumeCapacity(plant);
        previous = plant.cell;
    }
    try decode(in, &wild.caught);
    if (wild.caught < 0 or wild.caught > 1e15) return error.InvalidFish;
    const patches = try in.takeInt(u32, .little);
    const side: usize = @intCast(@divTrunc(park.world.get().map.n + 7, 8));
    if (patches > side * side or patches > in.bufferedLen() / 20) return error.InvalidFish;
    try wild.fish.ensureTotalCapacity(allocator, patches);
    previous = -1;
    for (0..patches) |_| {
        var patch: fishery.Patch = undefined;
        try decode(in, &patch);
        if (!patch.valid(k.pasture.clock) or patch.cell <= previous) return error.InvalidFish;
        wild.fish.appendAssumeCapacity(patch);
        previous = patch.cell;
    }
    try wild.records.read(in);
    try decode(in, &wild.next_band);
    if (wild.next_band == 0) return error.InvalidAnimalRecord;
    try decode(in, &wild.next_nest);
    const count = try in.takeInt(u16, .little);
    if (wild.next_nest == 0 or count > rules.ceiling) return error.InvalidNest;
    try wild.nests.ensureTotalCapacity(allocator, count);
    var last: u32 = 0;
    for (0..count) |_| {
        var nest: Nest = undefined;
        try decode(in, &nest);
        if (nest.id <= last or nest.id >= wild.next_nest or nest.cell >= limit or nest.count == 0 or nest.count > 5 or
            nest.days < 0 or nest.days > incubation[1] or !nest.genes[0].valid() or !nest.genes[1].valid()) return error.InvalidNest;
        wild.nests.appendAssumeCapacity(nest);
        last = nest.id;
    }
    if (wild.eggCount() > rules.ceiling) return error.InvalidNest;
}
pub fn encode(out: *Writer, value: anytype) !void {
    const T = @TypeOf(value);
    switch (@typeInfo(T)) {
        .@"struct" => inline for (comptime std.meta.fieldNames(T)) |field| try encode(out, @field(value, field)),
        .array => |a| if (a.child == u8) try out.writeAll(&value) else for (value) |element| try encode(out, element),
        .int => try out.writeInt(T, value, .little),
        .float => try out.writeInt(u64, @bitCast(value), .little),
        .bool => try out.writeByte(@intFromBool(value)),
        .@"enum" => try out.writeByte(@backingInt(value)),
        else => @compileError("unsupported animal record"),
    }
}
pub fn decode(in: *Reader, dst: anytype) !void {
    const T = @TypeOf(dst.*);
    switch (@typeInfo(T)) {
        .@"struct" => inline for (comptime std.meta.fieldNames(T)) |field| try decode(in, &@field(dst.*, field)),
        .array => |a| if (a.child == u8) try in.readSliceAll(dst) else for (dst) |*element| try decode(in, element),
        .int => dst.* = try in.takeInt(T, .little),
        .float => {
            dst.* = @bitCast(try in.takeInt(u64, .little));
            if (!std.math.isFinite(dst.*)) return error.InvalidAnimalRecord;
        },
        .bool => dst.* = switch (try in.takeByte()) {
            0 => false,
            1 => true,
            else => return error.InvalidAnimalRecord,
        },
        .@"enum" => {
            const code = try in.takeByte();
            if (code >= std.meta.fieldNames(T).len) return error.InvalidAnimalRecord;
            dst.* = @fromBackingInt(code);
        },
        else => @compileError("unsupported animal record"),
    }
}
