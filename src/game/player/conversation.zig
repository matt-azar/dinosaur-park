//! Local staff cast and branching conversations from assets/staff.
//! Store indices and heard masks in each park, with no arena pointers.
const std = @import("std");
const Text = []const u8;
const Allocator = std.mem.Allocator;
const eq = std.mem.eql;
const Sim = @import("../simulation/simulation.zig").Simulation;
const story = @import("../missions/story.zig");

pub const max_cast = 96;
pub const max_lines = 64;
const files = [_]Text{ "front.json", "works.json", "grounds.json", "trade.json", "story.json" };

const Source = struct {
    id: Text,
    role: Text,
    name: Text,
    sex: Text = "m",
    age: Text = "",
    hello: Text,
    topics: []const Branch,
    last: Branch,
    journal: Text = "",
    again: Text = "",
    told: Text = "",
    key: bool = false,
    loose: bool = false,
    greet: []const Branch = &.{},
    more: []const Branch = &.{},
};
const Branch = struct {
    ask: Text = "",
    say: Text,
    when: Text = "",
    then: []const Branch = &.{},
};
const Kind = enum { hello, topic, last, again, told, greet, more };
pub const Line = struct {
    id: Text,
    name: Text,
    key: Text,
    text: Text,
    ask: Text,
    voice: Text,
    clip: Text,
    index: u16,
    parent: u16 = 0,
    kind: Kind,
    when: Text = "",

    pub fn personal(self: Line) bool {
        return self.kind == .topic or self.kind == .last;
    }
};

pub const Character = struct {
    female: bool = false,
    senior: bool = false,
    id: Text,
    role: Text,
    name: Text,
    journal: Text,
    key: bool,
    loose: bool,
    rows: [max_lines]Line = undefined,
    len: u8 = 0,

    fn insert(c: *Character, a: Allocator, key: Text, branch: Branch, kind: Kind, parent: u16) anyerror!void {
        if (c.len >= c.rows.len or key.len > 12 or branch.say.len == 0 or branch.say.len > 2048 or branch.ask.len > 400 or branch.when.len > 96) return error.InvalidConversation;
        const slot = c.len;
        c.rows[slot] = .{
            .id = c.id,
            .name = c.name,
            .key = key,
            .text = branch.say,
            .ask = branch.ask,
            .voice = try std.fmt.allocPrint(a, "c_{s}", .{c.id}),
            .clip = try std.fmt.allocPrint(a, "st_{s}_{s}", .{ c.id, key }),
            .index = slot,
            .parent = parent,
            .kind = kind,
            .when = branch.when,
        };
        c.len += 1;
        for (branch.then, 1..) |child, i| {
            if (i > 9) return error.InvalidConversation;
            try c.insert(a, try std.fmt.allocPrint(a, "{s}{d}", .{ key, i }), child, .topic, slot);
        }
    }
    fn create(c: *Character, a: Allocator, src: Source) !void {
        c.* = .{ .female = eq(u8, src.sex, "f"), .senior = eq(u8, src.age, "senior"), .id = src.id, .role = src.role, .name = src.name, .journal = src.journal, .key = src.key, .loose = src.loose };
        if (src.topics.len > 25 or src.id.len == 0 or src.id.len > 64 or src.name.len > 64 or src.journal.len > 2048) return error.InvalidConversation;
        try c.insert(a, "hello", .{ .say = src.hello }, .hello, 0);
        for (src.topics, 0..) |item, i| {
            const token: u8 = @as(u8, @intCast(i)) + 'a';
            try c.insert(a, try a.dupe(u8, &.{token}), item, .topic, 0);
        }
        try c.insert(a, "z", src.last, .last, 0);
        if (src.again.len > 0) try c.insert(a, "again", .{ .say = src.again }, .again, 0);
        if (src.told.len > 0) try c.insert(a, "told", .{ .say = src.told }, .told, 0);
        for (src.greet, 1..) |item, i| try c.insert(a, try std.fmt.allocPrint(a, "g{d}", .{i}), item, .greet, 0);
        for (src.more, 1..) |item, i| try c.insert(a, try std.fmt.allocPrint(a, "m{d}", .{i}), item, .more, 0);
    }
    pub fn lines(c: *const Character) []const Line {
        return c.rows[0..c.len];
    }
    pub fn node(c: *const Character, key: Text) ?u16 {
        for (c.lines()) |*l| if (eq(u8, key, l.key)) return l.index;
        return null;
    }
};

const Library = struct {
    arena: std.heap.ArenaAllocator,
    chars: []const Character,
};
var library: ?Library = null;

pub fn load(alloc: Allocator, io: std.Io, dir: std.Io.Dir) !void {
    var arena = std.heap.ArenaAllocator.init(alloc);
    errdefer arena.deinit();
    const a = arena.allocator();
    const table = try a.alloc(Character, max_cast);
    var n: usize = 0;
    for (files) |file| {
        const bytes = try dir.readFileAlloc(io, file, a, .limited(1024 * 1024));
        const rows = try std.json.parseFromSliceLeaky([]const Source, a, bytes, .{ .ignore_unknown_fields = true });
        for (rows) |src| {
            if (n >= max_cast) return error.TooManyCharacters;
            for (table[0..n]) |*old| if (eq(u8, old.id, src.id)) return error.DuplicateCharacter;
            try table[n].create(a, src);
            n += 1;
        }
    }
    unload();
    library = .{ .arena = arena, .chars = table[0..n] };
}
pub fn unload() void {
    if (library) |*lib| lib.arena.deinit();
    library = null;
}
pub fn loaded() bool {
    return library != null;
}
pub fn cast() []const Character {
    return if (library) |*lib| lib.chars else &.{};
}
pub fn index(id: Text) ?u8 {
    for (cast(), 0..) |*c, i| if (eq(u8, c.id, id)) return @intCast(i);
    return null;
}
pub fn get(i: usize) ?*const Character {
    const chars = cast();
    return if (i < chars.len) &chars[i] else null;
}

const roles = std.StaticStringMap(Text).initComptime(.{
    .{ "entrance", "hall" },         .{ "entrance_small", "hall" },         .{ "first_aid", "clinic" },
    .{ "souvenir_shop", "shop" },    .{ "food_stand", "food" },             .{ "drinks_stand", "drinks" },
    .{ "restaurant", "restaurant" }, .{ "fossil_museum", "museum" },        .{ "resort", "lobby" },
    .{ "fossil_lab", "lab" },        .{ "hatchery", "hatchery" },           .{ "rd_workshop", "rd" },
    .{ "ranger_station", "ranger" }, .{ "ranger_station_small", "ranger" }, .{ "cleaning_hut", "store" },
    .{ "bus_depot", "depot" },       .{ "maintenance", "workshop" },        .{ "maintenance_small", "workshop" },
    .{ "landscaping_shed", "shed" }, .{ "guest_office", "office" },         .{ "park_hq", "hq" },
    .{ "security_post", "guard" },   .{ "staff_lodge", "lodge" },
});
pub const Talk = struct { lot: u32, person: u8, node: u16 };
pub const Choices = struct {
    rows: [max_lines]u16 = undefined,
    len: usize = 0,
    fn add(list: *Choices, v: u16) void {
        if (std.mem.findScalar(u16, list.items(), v) != null) return;
        list.rows[list.len] = v;
        list.len += 1;
    }
    pub fn items(list: *const Choices) []const u16 {
        return list.rows[0..list.len];
    }
};

pub const Memory = struct {
    working: [max_cast]u32 = @splat(0),
    heard: [max_cast]u64 = @splat(0),
    last_day: [max_cast]u64 = @splat(0),

    pub fn active(mem: *const Memory) bool {
        return !std.mem.allEqual(u32, &mem.working, 0) or !std.mem.allEqual(u64, &mem.heard, 0);
    }
    pub fn at(mem: *const Memory, lot: u32) ?u8 {
        if (lot == 0) return index("elijah");
        for (mem.working, 0..) |assigned, i| if (assigned == lot) return @intCast(i);
        return null;
    }
    pub fn job(mem: *const Memory, id: Text) ?u32 {
        const lot = mem.working[index(id) orelse return null];
        return if (lot != 0) lot else null;
    }
    pub fn heardLine(mem: *const Memory, id: Text, key: Text) bool {
        const person = index(id) orelse return false;
        const c = get(person).?;
        return mem.knows(person, c.node(key) orelse return false);
    }
    pub fn knows(mem: *const Memory, i: u8, n: u16) bool {
        return mem.heard[i] & (@as(u64, 1) << @intCast(n)) != 0;
    }
    pub fn record(mem: *Memory, i: u8, n: u16, day: u64) bool {
        const first = !mem.knows(i, n);
        mem.heard[i] |= @as(u64, 1) << @intCast(n);
        mem.last_day[i] = day;
        return first;
    }
    pub fn progress(mem: *const Memory, i: u8) [2]u16 {
        var done: u16 = 0;
        var all: u16 = 0;
        const c = get(i) orelse return .{ 0, 0 };
        for (c.lines()) |*l| if (l.personal()) {
            all += 1;
            if (mem.knows(i, l.index)) done += 1;
        };
        return .{ done, all };
    }
    fn lastOpen(mem: *const Memory, i: u8) bool {
        const c = get(i) orelse return false;
        for (c.lines()) |*l| if (l.kind == .topic and !mem.knows(i, l.index)) return false;
        return true;
    }
    pub fn permitted(mem: *const Memory, state: *const story.State, i: u8, l: *const Line) bool {
        var iter = std.mem.tokenizeScalar(u8, l.when, ' ');
        while (iter.next()) |word| {
            if (eq(u8, word, "once")) {
                if (mem.knows(i, l.index)) return false;
            } else if (word[0] == '!') {
                if (state.holds(word[1..])) return false;
            } else if (!state.holds(word)) return false;
        }
        return true;
    }
    pub fn greeting(mem: *const Memory, state: *const story.State, i: u8) u16 {
        const c = get(i) orelse return 0;
        for (c.lines()) |*l| if (l.kind == .greet and mem.permitted(state, i, l)) return l.index;
        if (mem.knows(i, c.node("z").?)) return c.node("told") orelse 0;
        if (mem.heard[i] != 0) return c.node("again") orelse 0;
        return 0;
    }
    pub fn choices(mem: *const Memory, state: *const story.State, talk: Talk) Choices {
        var out = Choices{};
        const i = talk.person;
        const c = get(i) orelse return out;
        if (talk.node >= c.len) return out;
        const current = &c.rows[talk.node];
        for (c.lines()) |*l| if (l.kind == .more and l.index != talk.node and mem.permitted(state, i, l)) out.add(l.index);
        for (c.lines()) |*l| if (l.kind == .topic and l.parent == talk.node) out.add(l.index);
        var parent = current;
        while (parent.parent != 0) parent = &c.rows[parent.parent];
        for (c.lines()) |*l| if (l.kind == .topic and l.parent == 0 and l.index != parent.index) out.add(l.index);
        if (current.kind != .last and mem.lastOpen(i)) out.add(c.node("z").?);
        return out;
    }
    pub fn settle(mem: *Memory, s: *const Sim) void {
        if (!loaded()) return;
        const data = s.catalog.?.data();
        for (&mem.working) |*lot| if (lot.* != 0 and s.buildings.get(lot.*) == null) {
            lot.* = 0;
        };
        for (s.buildings.rows.items) |lot| {
            if (mem.at(lot.id) != null) continue;
            const b = lot.definition(data);
            const role = roles.get(b.id) orelse continue;
            var vacant: [max_cast]u8 = undefined;
            var n: usize = 0;
            for (cast(), 0..) |*c, i| {
                if (c.loose or mem.working[i] != 0 or !eq(u8, c.role, role)) continue;
                if (c.key) {
                    vacant[0] = @intCast(i);
                    n = 1;
                    break;
                }
                vacant[n] = @intCast(i);
                n += 1;
            }
            if (n == 0) continue;
            var buf: [128]u8 = undefined;
            const tag = std.fmt.bufPrint(&buf, "{s} {d} {d}", .{ b.id, lot.site.x, lot.site.z }) catch continue;
            var hash: u32 = 5381;
            for (tag) |byte| hash = hash *% 33 +% byte;
            mem.working[vacant[hash % n]] = lot.id;
        }
        // A demolition can leave a story character without a desk while a
        // newer branch has an employee the owner has never met. Keep every
        // established working relationship. Prefer transferring a key
        // character to an unvisited branch over requiring another building.
        for (cast(), 0..) |*speaker, slot| {
            if (!speaker.key or speaker.loose or mem.working[slot] != 0) continue;
            for (s.buildings.rows.items) |lot| {
                const other = mem.at(lot.id) orelse continue;
                if (mem.heard[other] != 0) continue;
                const present = get(other) orelse continue;
                if (present.key or !eq(u8, present.role, speaker.role)) continue;
                mem.working[other] = 0;
                mem.working[slot] = lot.id;
                break;
            }
        }
    }
};

comptime {
    const Heard = std.meta.Child(@FieldType(Memory, "heard"));
    if (max_lines > @bitSizeOf(Heard) or max_lines > std.math.maxInt(@FieldType(Character, "len")))
        @compileError("conversation exceeds heard mask or line count");
    if (max_cast - 1 > std.math.maxInt(@FieldType(Talk, "person")))
        @compileError("cast exceeds saved character index");
}

test "last conversation line survives a save and a further line is rejected" {
    var memory: Memory = .{};
    try std.testing.expect(memory.record(max_cast - 1, max_lines - 1, 7));
    const a = std.testing.allocator;
    const bytes = try std.json.Stringify.valueAlloc(a, memory, .{});
    defer a.free(bytes);
    const restored = try std.json.parseFromSlice(Memory, a, bytes, .{});
    defer restored.deinit();
    try std.testing.expect(restored.value.knows(max_cast - 1, max_lines - 1));
    var full: Character = undefined;
    full.len = max_lines;
    try std.testing.expectError(error.InvalidConversation, full.insert(a, "extra", .{ .say = "x" }, .topic, 0));
}
