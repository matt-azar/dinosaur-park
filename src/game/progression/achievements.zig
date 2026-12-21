//! Achievements and mission times belong to a player profile. A saved
//! island can supply evidence, but never replaces or clears these records.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const scenario = @import("../missions/scenario.zig");
const Text = []const u8;
const eq = std.mem.eql;
const path = "achievements.json";
const mirror = path ++ ".bak";
const HZ = @import("../../integration/clock.zig").HZ;
pub const Id = enum { hq, exhibit, open, edmontosaurus, deinonychus, thescelosaurus, deinosuchus, stegosaurus, allosaurus, ankylosaurus, triceratops, quetzalcoatlus, brachiosaurus, spinosaurus, tyrannosaurus, all_species, guests100, guests300, guests600, profit10, profit50, profit200, rating4, rating45, day30, day100, goals, pilot, moby };
pub const Medal = struct { id: Id, title: Text, text: Text, hatch: bool = false };
pub const catalog = [_]Medal{
    .{ .id = .hq, .title = "Breaking Ground", .text = "Build the Park Headquarters." },
    .{ .id = .exhibit, .title = "First Exhibit", .text = "Have a living dinosaur in a fenced exhibit." },
    .{ .id = .open, .title = "Open for Business", .text = "Open the park to guests." },
    .{ .id = .edmontosaurus, .title = "Edmontosaurus", .hatch = true, .text = "Hatch an Edmontosaurus." },
    .{ .id = .deinonychus, .title = "Deinonychus", .hatch = true, .text = "Hatch a Deinonychus." },
    .{ .id = .thescelosaurus, .title = "Thescelosaurus", .hatch = true, .text = "Hatch a Thescelosaurus." },
    .{ .id = .deinosuchus, .title = "Deinosuchus", .hatch = true, .text = "Hatch a Deinosuchus." },
    .{ .id = .stegosaurus, .title = "Stegosaurus", .hatch = true, .text = "Hatch a Stegosaurus." },
    .{ .id = .allosaurus, .title = "Allosaurus", .hatch = true, .text = "Hatch an Allosaurus." },
    .{ .id = .ankylosaurus, .title = "Ankylosaurus", .hatch = true, .text = "Hatch an Ankylosaurus." },
    .{ .id = .triceratops, .title = "Triceratops", .hatch = true, .text = "Hatch a Triceratops." },
    .{ .id = .quetzalcoatlus, .title = "Quetzalcoatlus", .hatch = true, .text = "Hatch a Quetzalcoatlus." },
    .{ .id = .brachiosaurus, .title = "Brachiosaurus", .hatch = true, .text = "Hatch a Brachiosaurus." },
    .{ .id = .spinosaurus, .title = "Spinosaurus", .hatch = true, .text = "Hatch a Spinosaurus." },
    .{ .id = .tyrannosaurus, .title = "Tyrannosaurus", .hatch = true, .text = "Hatch a Tyrannosaurus." },
    .{ .id = .all_species, .title = "The Full Roster", .text = "Have every species alive in the park at the same time." },
    .{ .id = .guests100, .title = "A Good Crowd", .text = "Have 100 guests in the park at once." },
    .{ .id = .guests300, .title = "Standing Room Only", .text = "Have 300 guests in the park at once." },
    .{ .id = .guests600, .title = "The Whole Mainland", .text = "Have 600 guests in the park at once." },
    .{ .id = .profit10, .title = "In the Black", .text = "Make an operating profit of $10,000 in one day." },
    .{ .id = .profit50, .title = "Money Machine", .text = "Make an operating profit of $50,000 in one day." },
    .{ .id = .profit200, .title = "The Investors Are Smiling", .text = "Make an operating profit of $200,000 in one day." },
    .{ .id = .rating4, .title = "Four Stars", .text = "Reach a park rating of 4.0 from at least 50 guests." },
    .{ .id = .rating45, .title = "World Class", .text = "Reach a park rating of 4.5 from at least 50 guests." },
    .{ .id = .day30, .title = "A Month on the Island", .text = "Keep a park running to day 30." },
    .{ .id = .day100, .title = "Here to Stay", .text = "Keep a park running to day 100." },
    .{ .id = .goals, .title = "Everything on the List", .text = "Complete every objective in the Goals window." },
    .{ .id = .pilot, .title = "Taking the Controls", .text = "Fly the helicopter yourself." },
    .{ .id = .moby, .title = "The White Whale", .text = "Bring Moby down with the helicopter's gun." },
};

// Species IDs come from the active content pack. Only explicitly marked
// medals can be earned by hatching, regardless of the order of Id.
const hatch_medals = blk: {
    @setEvalBranchQuota(10_000);
    var seen: std.enums.EnumSet(Id) = .empty;
    var entries: [catalog.len]struct { Text, Id } = undefined;
    var n: usize = 0;
    for (catalog) |medal| {
        if (seen.contains(medal.id)) @compileError("Duplicate medal " ++ @tagName(medal.id));
        seen.insert(medal.id);
        if (medal.hatch) {
            entries[n] = .{ @tagName(medal.id), medal.id };
            n += 1;
        }
    }
    for (std.enums.values(Id)) |id| {
        if (!seen.contains(id)) @compileError("Missing medal " ++ @tagName(id));
    }
    break :blk std.StaticStringMap(Id).initComptime(entries[0..n].*);
};

pub const State = struct {
    // UTC days since epoch. Zero means this entry has yet to be earned.
    days: [catalog.len]u32 = @splat(0),
    best: [scenario.list.len]u64 = @splat(0),

    pub fn earned(self: *const State, id: Id) u32 {
        return self.days[@backingInt(id)];
    }
    pub fn count(self: *const State) usize {
        var n: usize = 0;
        for (self.days) |d| n += @intFromBool(d != 0);
        return n;
    }
    pub fn record(self: *const State, key: scenario.Id) u64 {
        return if (key == .none) 0 else self.best[@backingInt(key) - 1];
    }
    fn mark(self: *State, id: Id, day: u32) void {
        const slot = &self.days[@backingInt(id)];
        if (slot.* == 0) slot.* = day;
    }
    pub fn finish(self: *State, st: *const scenario.State) void {
        if (st.status != .won or st.practice or st.id == .none) return;
        const slot = &self.best[@backingInt(st.id) - 1];
        if (st.elapsed != 0 and (slot.* == 0 or st.elapsed < slot.*)) slot.* = st.elapsed;
    }
    /// The awards a park already meets, as bits for progress.waived.
    pub fn met(s: *const Sim) u32 {
        var probe = State{};
        probe.scan(s, 1);
        var bits: u32 = 0;
        for (probe.days, 0..) |d, i| bits |= @as(u32, @intFromBool(d != 0)) << @intCast(i);
        return bits;
    }
    pub fn survey(self: *State, s: *const Sim, day: u32) void {
        const waived = s.progress.waived orelse return self.scan(s, day);
        const before = self.days;
        self.scan(s, day);
        for (&self.days, before, 0..) |*d, old, i| {
            if (waived >> @intCast(i) & 1 != 0) d.* = old;
        }
    }
    fn scan(self: *State, s: *const Sim, day: u32) void {
        if (s.catalog == null or s.economy == null) return;
        if (s.scenario.id != .none) return self.finish(&s.scenario);
        if (s.progress.mode != .park) return;
        const data = s.catalog.?.data();
        const book = &s.economy.?;
        if (s.buildings.count(data, .hq, s.time.tick) != 0) self.mark(.hq, day);
        if (@import("progress.zig").hasEntrance(s)) {
            self.mark(.open, day);
            if (book.day >= 30) self.mark(.day30, day);
            if (book.day >= 100) self.mark(.day100, day);
        }
        if (s.owner.mode == .fly) self.mark(.pilot, day);
        // The third morning ends in a final charge, never the ordinary
        // death animation. Its story flag also outlives the encounter.
        if (s.story.flags.beaten or s.story.moby.mode == .dying) self.mark(.moby, day);
        const goals = std.enums.values(@import("progress.zig").Goal);
        if (@popCount(s.progress.completed) == goals.len) self.mark(.goals, day);
        const n = s.visits.count();
        if (n >= 100) self.mark(.guests100, day);
        if (n >= 300) self.mark(.guests300, day);
        if (n >= 600) self.mark(.guests600, day);
        if (book.day > 1) {
            const profit = book.lastProfit();
            if (profit >= 10000) self.mark(.profit10, day);
            if (profit >= 50000) self.mark(.profit50, day);
            if (profit >= 200000) self.mark(.profit200, day);
        }
        if (s.visits.stats.recent_count >= 50) {
            const stars = 5 * (s.visits.rating() orelse 0);
            if (stars >= 4) self.mark(.rating4, day);
            if (stars >= 4.5) self.mark(.rating45, day);
        }
        const herd = &s.population.?.herd;
        var alive: [256]bool = @splat(false);
        var distinct: usize = 0;
        for (herd.kernel.d_live, 0..) |live, i| {
            if (live == 0 or herd.kernel.dinoRow(i).has(park.spatial.DEAD | park.spatial.GONE)) continue;
            if (self.earned(.exhibit) == 0 and @import("../buildings/construction.zig").exhibited(s, i)) self.mark(.exhibit, day);
            const animal = &herd.plans[i].wild;
            const ix = animal.species;
            if (ix >= data.species.len) continue;
            if (!alive[ix]) {
                alive[ix] = true;
                distinct += 1;
            }
            // The full roster counts every resident. A species medal
            // requires a hatch, including when an adult founder of the
            // same species occupies an earlier slot. Nursery releases and
            // nest births in paid parks always follow the first tick.
            if (animal.birth_tick == 0 and !animal.from_nest) continue;
            if (hatch_medals.get(data.species[ix].id)) |id| self.mark(id, day);
        }
        if (distinct > 0 and distinct == data.species.len) self.mark(.all_species, day);
    }

    // Keys, rather than enum ordinals, are written so that changing the
    // catalog order cannot turn one earned medal into another.
    const Item = struct { key: Text, value: u64 };
    const File = struct { awards: []const Item, times: []const Item };
    pub fn load(a: std.mem.Allocator, io: std.Io, dir: std.Io.Dir) !State {
        var result: ?State = null;
        var damaged = false;
        for ([_]Text{ path, mirror }) |name| {
            const saved = read(a, io, dir, name) catch |err| switch (err) {
                // A cut-off JSON document is recoverable. Preserve unknown
                // keys and formats, even if the other file is still readable.
                error.SyntaxError, error.UnexpectedEndOfInput => {
                    damaged = true;
                    continue;
                },
                else => return err,
            };
            if (saved) |value| {
                if (result) |*book| book.merge(&value) else result = value;
            }
        }
        if (result) |book| return book;
        if (damaged) return error.DamagedProfile;
        return .{};
    }

    fn merge(self: *State, saved: *const State) void {
        // Neither an earlier save nor another window can undo an unlock or
        // put back a slower time. Zero means no record yet in both arrays.
        for (&self.days, saved.days) |*d, other| if (other != 0 and (d.* == 0 or other < d.*)) {
            d.* = other;
        };
        for (&self.best, saved.best) |*t, other| if (other != 0 and (t.* == 0 or other < t.*)) {
            t.* = other;
        };
    }

    fn read(a: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, name: Text) !?State {
        const bytes = dir.readFileAlloc(io, name, a, .limited(65536)) catch |err| switch (err) {
            error.FileNotFound => return null,
            else => return err,
        };
        defer a.free(bytes);
        const doc = try std.json.parseFromSlice(File, a, bytes, .{});
        defer doc.deinit();
        var book: State = .{};
        for (doc.value.awards) |r| {
            // The exercises and their award were removed on 2026-12-20.
            // A profile that earned it keeps its other awards.
            if (std.mem.eql(u8, r.key, "exercise")) continue;
            const id = std.meta.stringToEnum(Id, r.key) orelse return error.UnknownAward;
            if (book.earned(id) != 0 or r.value == 0 or r.value > 2932896) return error.InvalidAward;
            book.mark(id, @intCast(r.value));
        }
        for (doc.value.times) |r| {
            const id = std.meta.stringToEnum(scenario.Id, r.key) orelse return error.UnknownMission;
            if (id == .none or book.record(id) != 0 or r.value == 0 or r.value > HZ * 86400 * 365) return error.InvalidBestTime;
            book.best[@backingInt(id) - 1] = r.value;
        }
        return book;
    }
    pub fn save(self: *State, a: std.mem.Allocator, io: std.Io, dir: std.Io.Dir) !void {
        const writer = try @import("../../integration/desktop_lock.zig").acquire(dir, io, ".achievements.lock");
        defer writer.close(io);
        const saved = try load(a, io, dir);
        self.merge(&saved);
        var earned_rows: [catalog.len]Item = undefined;
        var times: [scenario.list.len]Item = undefined;
        var n: usize = 0;
        var t: usize = 0;
        for (catalog) |r| {
            const d = self.earned(r.id);
            if (d == 0) continue;
            earned_rows[n] = .{ .key = @tagName(r.id), .value = d };
            n += 1;
        }
        for (scenario.list) |def| {
            const ticks = self.record(def.id);
            if (ticks == 0) continue;
            times[t] = .{ .key = @tagName(def.id), .value = ticks };
            t += 1;
        }
        const bytes = try std.json.Stringify.valueAlloc(a, File{ .awards = earned_rows[0..n], .times = times[0..t] }, .{ .whitespace = .indent_2 });
        defer a.free(bytes);
        for ([_]Text{ path, mirror }) |name| {
            var file = try dir.createFileAtomic(io, name, .{ .replace = true });
            defer file.deinit(io);
            try file.file.writeStreamingAll(io, bytes);
            try file.file.sync(io);
            try file.replace(io);
        }
    }
};

test "the fastest official mission time survives a new player session" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var state = try State.load(t.allocator, t.io, tmp.dir);
    var st = scenario.State{ .id = .summit, .status = .won, .elapsed = 877, .practice = true };
    state.finish(&st);
    try t.expectEqual(0, state.record(.summit));
    st.practice = false;
    state.finish(&st);
    st.elapsed = 980;
    state.finish(&st);
    st.elapsed = 562;
    state.finish(&st);
    st.practice = true;
    st.elapsed = 192;
    state.finish(&st);
    try state.save(t.allocator, t.io, tmp.dir);
    const again = try State.load(t.allocator, t.io, tmp.dir);
    try t.expectEqual(0, again.count());
    try t.expectEqual(562, again.record(.summit));
}

test "a profile that earned the removed exercise award keeps its other awards" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const old = "{\"awards\":[{\"key\":\"hq\",\"value\":20900},{\"key\":\"exercise\",\"value\":20901}],\"times\":[{\"key\":\"summit\",\"value\":562}]}";
    try tmp.dir.writeFile(t.io, .{ .sub_path = path, .data = old });
    const book = try State.load(t.allocator, t.io, tmp.dir);
    try t.expectEqual(1, book.count());
    try t.expectEqual(20900, book.earned(.hq));
    try t.expectEqual(562, book.record(.summit));
}

test "two open profiles retain first awards and fastest times after an interrupted write" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var first: State = .{};
    var second: State = .{};
    first.mark(.open, 20100);
    second.mark(.open, 20103);
    second.mark(.hq, 20101);
    first.finish(&.{ .id = .summit, .status = .won, .elapsed = 310 });
    second.finish(&.{ .id = .summit, .status = .won, .elapsed = 500 });
    try first.save(t.allocator, t.io, tmp.dir);
    try second.save(t.allocator, t.io, tmp.dir);
    try t.expectEqual(20100, second.earned(.open));
    try t.expectEqual(310, second.record(.summit));
    try tmp.dir.writeFile(t.io, .{ .sub_path = path, .data = "{\"awards\":[" });
    const recovered = try State.load(t.allocator, t.io, tmp.dir);
    try t.expectEqualDeep(second, recovered);
    try tmp.dir.writeFile(t.io, .{ .sub_path = path, .data = "{\"awards\":[{\"key\":\"new_medal\",\"value\":1}],\"times\":[]}" });
    try t.expectError(error.UnknownAward, first.save(t.allocator, t.io, tmp.dir));
    try t.expectError(error.UnknownAward, State.load(t.allocator, t.io, tmp.dir));
    try tmp.dir.deleteFile(t.io, path);
    try t.expectEqualDeep(second, try State.load(t.allocator, t.io, tmp.dir));
    try tmp.dir.writeFile(t.io, .{ .sub_path = mirror, .data = "{" });
    try t.expectError(error.DamagedProfile, State.load(t.allocator, t.io, tmp.dir));
}

test "the secret covers both endings but excludes a wounded visitor, sandbox and authored islands" {
    const t = std.testing;
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const input = try @import("../../world/island.zig").createMode(t.allocator, &data, 12345, 128, .park);
    defer t.allocator.free(input.bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(input.bytes), t.allocator);
    defer s.deinit();
    var profile = State{};
    s.story.moby = .{ .mode = .leaving, .health = 4000, .day = 2 };
    profile.survey(&s, 20900);
    try t.expectEqual(0, profile.count());
    s.story.moby = .{ .mode = .dying, .health = 0 };
    s.progress.mode = .sandbox;
    profile.survey(&s, 20901);
    try t.expectEqual(0, profile.count());
    s.progress.mode = .park;
    profile.survey(&s, 20902);
    try t.expectEqual(20902, profile.earned(.moby));
    profile = .{};
    s.story.moby = .{ .mode = .final, .health = 0, .day = 3 };
    s.story.flags.beaten = true;
    s.scenario = .{ .id = .summit, .status = .running };
    profile.survey(&s, 20903);
    try t.expectEqual(0, profile.count());
    s.scenario = .{};
    profile.survey(&s, 20904);
    s.story.moby.mode = .away;
    profile.survey(&s, 20905);
    try t.expectEqual(20904, profile.earned(.moby));
    try t.expectEqual(1, profile.count());
}

test "only species medals can be unlocked by an animal's catalog ID" {
    const t = std.testing;
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    for (data.data().species) |species| {
        const medal = hatch_medals.get(species.id) orelse return error.MissingHatchMedal;
        try t.expectEqualStrings(species.id, @tagName(medal));
    }
    try t.expect(hatch_medals.get("exhibit") == null);
    try t.expect(hatch_medals.get("all_species") == null);
    try t.expect(hatch_medals.get("unknown") == null);
}

test "a park founder counts for the roster and later hatchlings of its species earn the medal" {
    const t = std.testing;
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const input = try @import("../../world/island.zig").createMode(t.allocator, &data, 12, 256, .park);
    defer t.allocator.free(input.bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(input.bytes), t.allocator);
    defer s.deinit();
    s.time.tick = 12 * @import("../economy/economy.zig").dayTicks(data.data());
    park.world.get().tick = s.time.tick;
    try @import("../openings/showcase_layout.zig").publish(&s);
    try @import("../openings/showcase_animals.zig").install(&s, 3826);
    var profile = State{};
    profile.survey(&s, 20901);
    try t.expectEqual(20901, profile.earned(.all_species));
    try t.expectEqual(20901, profile.earned(.triceratops));
    try t.expectEqual(0, profile.earned(.edmontosaurus));
    _ = try @import("../dinosaurs/hatch.zig").spawn(&s.population.?, data.data(), .{ .species = "edmontosaurus", .x = 72, .z = 60 });
    profile.survey(&s, 20902);
    try t.expectEqual(20902, profile.earned(.edmontosaurus));
    try t.expectEqual(20901, profile.earned(.all_species));
}

test "a closed park earns the entrance and anniversary awards only after construction" {
    const t = std.testing;
    const buildings = @import("../buildings/building_records.zig");
    const progress = @import("progress.zig");
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const input = try @import("../../world/island.zig").createMode(t.allocator, &data, 12345, 128, .park);
    defer t.allocator.free(input.bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(input.bytes), t.allocator);
    defer s.deinit();
    const kind = try buildings.typeIndex(data.data(), "entrance");
    _ = try s.buildings.add(s.allocator, data.data(), kind, .{ .x = 62, .z = 6 }, s.time.tick);
    const ready = s.buildings.rows.items[0].ready;
    var profile = State{};
    s.time.tick = ready - 1;
    s.economy.?.day = 29;
    profile.survey(&s, 1000);
    try t.expectEqual(0, profile.earned(.open));
    try t.expect(!progress.Report.collect(&s).measure(&s, .open).met());
    s.time.tick = ready;
    profile.survey(&s, 1001);
    try t.expect(progress.Report.collect(&s).measure(&s, .open).met());
    try t.expectEqual(1001, profile.earned(.open));
    try t.expectEqual(0, profile.earned(.day30));
    s.economy.?.day = 30;
    profile.survey(&s, 1002);
    try t.expectEqual(1002, profile.earned(.day30));
    try t.expectEqual(0, profile.earned(.day100));
    s.economy.?.day = 100;
    profile.survey(&s, 1072);
    try t.expectEqual(1072, profile.earned(.day100));
    try t.expectEqual(1001, profile.earned(.open));
    try t.expect(!s.buildings.open);
}

test "research-story each hatched species and operating milestone earns a distinct first date" {
    const t = std.testing;
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const source = try @import("../../world/island.zig").createMode(t.allocator, &data, 12, 256, .park);
    defer t.allocator.free(source.bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(source.bytes), t.allocator);
    defer s.deinit();
    s.time.tick = 12 * @import("../economy/economy.zig").dayTicks(data.data());
    park.world.get().tick = s.time.tick;
    try @import("../openings/showcase_layout.zig").publish(&s);
    try @import("../openings/showcase_animals.zig").install(&s, 3826);

    const herd = &s.population.?.herd;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        herd.plans[i].wild.birth_tick = 0;
        herd.plans[i].wild.from_nest = false;
    }
    var profile = State{};
    profile.survey(&s, 21000);
    for ([_]Id{ .hq, .open, .exhibit, .all_species }) |id| try t.expectEqual(21000, profile.earned(id));
    for (data.data().species, 0..) |row, ix| {
        const key = hatch_medals.get(row.id).?;
        try t.expectEqual(0, profile.earned(key));
        for (herd.kernel.d_live, 0..) |live, i| {
            if (live == 0 or herd.plans[i].wild.species != ix) continue;
            herd.plans[i].wild.birth_tick = 1;
            break;
        } else return error.MissingResident;
        const day: u32 = @intCast(21001 + ix);
        profile.survey(&s, day);
        try t.expectEqual(day, profile.earned(key));
    }

    const stats = &s.visits.stats;
    for ([_]Id{ .guests100, .guests300, .guests600 }, [_]u32{ 100, 300, 600 }) |id, n| {
        stats.admissions = n - 1;
        profile.survey(&s, 21013);
        try t.expectEqual(0, profile.earned(id));
        stats.admissions += 1;
        profile.survey(&s, 21014);
        try t.expectEqual(21014, profile.earned(id));
    }
    const book = &s.economy.?;
    for ([_]Id{ .day30, .day100 }, [_]u32{ 30, 100 }) |id, n| {
        book.day = n - 1;
        profile.survey(&s, 21015);
        try t.expectEqual(0, profile.earned(id));
        book.day += 1;
        profile.survey(&s, 21016);
        try t.expectEqual(21016, profile.earned(id));
    }
    for ([_]Id{ .profit10, .profit50, .profit200 }, [_]u32{ 10000, 50000, 200000 }) |id, n| {
        var totals: @import("../economy/finance.zig").Totals = .{};
        totals.record(.{ .category = .tickets, .amount = n - 1 });
        book.history.append(.{ .day = book.day, .cash = book.cash, .debt = 0, .fee = 300, .peak = 0, .totals = totals });
        profile.survey(&s, 21017);
        try t.expectEqual(0, profile.earned(id));
        totals.record(.{ .category = .tickets, .amount = 1 });
        book.history.append(.{ .day = book.day + 1, .cash = book.cash, .debt = 0, .fee = 300, .peak = 0, .totals = totals });
        profile.survey(&s, 21018);
        try t.expectEqual(21018, profile.earned(id));
    }
    for ([_]Id{ .rating4, .rating45 }, [_]f64{ 0.8, 0.9 }) |id, n| {
        stats.recent_rating = n;
        stats.recent_count = 49;
        profile.survey(&s, 21019);
        try t.expectEqual(0, profile.earned(id));
        stats.recent_count += 1;
        profile.survey(&s, 21020);
        try t.expectEqual(21020, profile.earned(id));
    }
    s.progress.completed = (1 << std.enums.values(@import("progress.zig").Goal).len) - 1;
    s.owner.mode = .fly;
    profile.survey(&s, 21021);
    try t.expectEqual(21021, profile.earned(.goals));
    try t.expectEqual(21021, profile.earned(.pilot));
    try t.expectEqual(catalog.len - 1, profile.count());
    try t.expectEqual(0, profile.earned(.moby));
}

test "an example park never earns the awards it meets on opening" {
    const t = std.testing;
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const input = try @import("../../world/island.zig").createMode(t.allocator, &data, 12, 256, .park);
    defer t.allocator.free(input.bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(input.bytes), t.allocator);
    defer s.deinit();
    s.time.tick = 12 * @import("../economy/economy.zig").dayTicks(data.data());
    park.world.get().tick = s.time.tick;
    try @import("../openings/showcase_layout.zig").publish(&s);
    try @import("../openings/showcase_animals.zig").install(&s, 3826);
    s.progress.waived = State.met(&s);
    try t.expect(s.progress.waived.? >> @backingInt(Id.all_species) & 1 != 0);
    var profile = State{};
    profile.survey(&s, 20901);
    try t.expectEqual(0, profile.count());

    // Later awards are still open, and the waiver survives a save.
    _ = try @import("../dinosaurs/hatch.zig").spawn(&s.population.?, data.data(), .{ .species = "edmontosaurus", .x = 72, .z = 60 });
    profile.survey(&s, 20902);
    try t.expectEqual(20902, profile.earned(.edmontosaurus));
    try t.expectEqual(1, profile.count());
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try s.progress.write(&out.writer);
    const back = try @import("progress.zig").State.restore(t.allocator, out.written(), true);
    try t.expectEqual(s.progress.waived, back.waived);
}

comptime {
    if (catalog.len > 32) @compileError("progress.waived holds one bit per medal");
}
