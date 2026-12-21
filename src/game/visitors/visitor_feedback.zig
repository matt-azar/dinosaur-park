//! The last hundred exit interviews, including reasons and spending.
//! A separate per-slot record follows the active guest even if the party
//! changes leaders. It is removed before the native slot can be reused.
const flags = @import("../simulation/saved_flags.zig");
const std = @import("std");
const codec = @import("visitor_codec.zig");
const arrival = @import("visitor_arrivals.zig");
const mood = @import("visitor_mood.zig");
const records = @import("visitor_records.zig");
const Allocator = std.mem.Allocator;
const Simulation = @import("../simulation/simulation.zig").Simulation;

pub const Incident = enum { rowdy, robbed, mauled, unsafe, ill, death, met_owner, saw_guard, treated, no_help, sick_dino, dead_dino, saw_wild, unhappy_dino, fright_eligible, wild_pests };

const incident_mask = flags.mask(Incident, u16);

pub const Memory = struct {
    incidents: u16 = 0,
    scenery: u64 = 0,
    saw_garden: bool = false,
    show: ?@import("visitor_shows.zig").Visit = null,
    alarm: ?@import("visitor_outings.zig").Alarm = null,
    reach: f64 = 0,
    complaints: u64 = 0,
    balloon: bool = false,
    play: u8 = 0,
    shows: u8 = 0,
    dirty_seconds: u8 = 0,
    moments: [8]Moment = @splat(.{}),
    obscured: f64 = 0,
    clear: f64 = 0,
    fear: f64 = 0,

    flop: bool = false,
    wealthy: bool = false,
    saw_kill: bool = false,
    upset: bool = false,
    neglected: bool = false,
    dirt: f64 = 0,
    scruff: f64 = 0,
    pests: f64 = 0,

    pub const Moment = struct { number: u32 = 0, tick: u64 = 0 };

    /// A wealthy campaign upgrades a guest independently of the rest of the family.
    pub fn tourist(self: *const Memory, p: *const records.Party) bool {
        return p.tourist or self.wealthy;
    }

    pub fn recent(self: *const Memory, serial: u32, now: u64) bool {
        for (self.moments) |moment| {
            if (moment.tick == 0 or now - moment.tick >= 90 * @import("../../integration/clock.zig").HZ) break;
            if (moment.number == serial) return true;
        }
        return false;
    }

    pub fn remember(self: *Memory, serial: u32, now: u64) void {
        std.mem.copyBackwards(Moment, self.moments[1..], self.moments[0 .. self.moments.len - 1]);
        self.moments[0] = .{ .number = serial, .tick = now };
    }

    pub fn saw(self: *const Memory, what: Incident) bool {
        return self.incidents & (@as(u16, 1) << @backingInt(what)) != 0;
    }
    pub fn record(self: *Memory, what: Incident) void {
        self.incidents |= @as(u16, 1) << @backingInt(what);
    }

    // Visitor.notice_wild distinguishes a glimpse from repeated crowding.
    // A negative reaction clears slowly. Only a fresh sighting can replace it.
    pub fn noticeWild(self: *Memory, nearby: usize) void {
        self.pests += ((if (nearby >= 7) @as(f64, 1) else 0) - self.pests) * 0.2;
        if (self.pests > 0.45) {
            self.record(.wild_pests);
            self.incidents &= ~(@as(u16, 1) << @backingInt(Incident.saw_wild));
        } else if (self.pests < 0.1) {
            self.incidents &= ~(@as(u16, 1) << @backingInt(Incident.wild_pests));
            if (nearby > 0 and nearby <= 4) self.record(.saw_wild);
        }
    }

    /// Path dirt affects the score immediately. Guests complain only
    /// after nine one-second samples above 0.6. A clean stretch takes
    /// the complaint away without erasing the earlier exposure.
    pub fn noticeLitter(self: *Memory, here: f64) void {
        const ease = 1 - 0.96 * 0.96;
        self.dirt += (@min(1, here) - self.dirt) * ease;
        if (here > 0.6) {
            self.dirty_seconds = @min(9, self.dirty_seconds + 1);
            if (self.dirty_seconds > 8) self.complaints |= mood.flag(.dirty);
        } else if (self.dirt < 0.1) self.complaints &= ~mood.flag(.dirty);
    }

    // REV1 and REV2 save four show bits in a byte. Pack the capped timer
    // into the unused high half here only. Older saves start at zero.
    fn write(self: Memory, w: *std.Io.Writer) !void {
        if (self.shows > 15 or self.dirty_seconds > 9) return error.InvalidGuestMemory;
        inline for (@typeInfo(Memory).@"struct".field_names) |key| {
            if (comptime std.mem.eql(u8, key, "dirty_seconds") or std.mem.eql(u8, key, "balloon")) continue;
            if (comptime std.mem.eql(u8, key, "shows")) {
                try w.writeByte(self.shows | self.dirty_seconds << 4);
            } else if (comptime std.mem.eql(u8, key, "complaints")) {
                // This word stores the guest's remembered remarks. Keep
                // positive feedback out of the live complaint count.
                try codec.put(w, self.complaints | if (self.balloon) mood.flag(.balloon) else @as(u64, 0));
            } else try codec.put(w, @field(self, key));
        }
    }

    fn read(r: *std.Io.Reader) !Memory {
        var row = Memory{};
        inline for (@typeInfo(Memory).@"struct".field_names) |key| {
            if (comptime std.mem.eql(u8, key, "dirty_seconds") or std.mem.eql(u8, key, "balloon")) continue;
            if (comptime std.mem.eql(u8, key, "shows")) {
                const value = try r.takeByte();
                row.shows = value & 15;
                row.dirty_seconds = value >> 4;
                if (row.dirty_seconds > 9) return error.InvalidGuestMemory;
            } else if (comptime std.mem.eql(u8, key, "complaints")) {
                const remarks = try codec.take(u64, r);
                row.balloon = remarks & mood.flag(.balloon) != 0;
                row.complaints = remarks & ~mood.flag(.balloon);
            } else @field(row, key) = try codec.take(@TypeOf(@field(row, key)), r);
        }
        return row;
    }

    fn validate(self: *const Memory, tick: u64) !void {
        if (self.incidents & ~incident_mask != 0 or (self.saw(.wild_pests) and self.saw(.saw_wild)) or self.reach < 0 or self.reach > 1e6 or self.complaints & ~mood.thought_mask != 0 or self.play > 3 or self.shows > 15 or
            self.obscured < 0 or self.clear < 0 or self.fear < 0 or self.fear > 1 or self.dirt < 0 or self.dirt > 1 or self.scruff < 0 or self.scruff > 1 or self.pests < 0 or self.pests > 1)
            return error.InvalidGuestMemory;
        if (self.show) |visit| try visit.validate(tick);
        if (self.alarm) |a| {
            if (a.tick > tick or a.hops > 2 or @abs(a.x) > 1e6 or @abs(a.z) > 1e6) return error.InvalidGuestMemory;
        }
        var last = tick;
        for (self.moments) |moment| {
            if (moment.tick > last) return error.InvalidGuestMemory;
            last = moment.tick;
        }
    }

    pub fn satisfied(self: *const Memory, observations: *const @import("visitor_glances.zig").History, data: *const @import("../../integration/catalog.zig").Data, p: *const records.Party, m: *const records.Person) bool {
        const index = p.idAt(m.handle) orelse return false;
        switch (m.taste) {
            .thrill => {
                if (self.saw_kill or self.shows & 1 != 0) return true;
                for (data.species, 0..) |row, i| if (row.diet == .carnivore and observations.seen(p, index, @intCast(i))) return true;
                return false;
            },
            .nature => {
                var herbivores: usize = 0;
                for (data.species, 0..) |row, i| if (row.diet == .herbivore and observations.seen(p, index, @intCast(i))) {
                    herbivores += 1;
                };
                return herbivores >= 2 or (herbivores == 1 and self.scenery != 0);
            },
            .family => return self.play != 0 or m.mood.amenity >= 0.1 or self.shows & 8 != 0,
            .learner => return m.mood.used(.museum) or observations.count(p, index) >= 3,
        }
    }
};

const Review = struct {
    safety_weight: bool = false,
    rating: f64,
    taste: arrival.Taste,
    age: arrival.Age,
    tourist: bool,
    reach: f64,
    met: bool,
    primary: mood.Thought,
    parts: mood.Parts,
    ticket: u32,
    spent: u32,
};

pub const Demographic = struct {
    count: u32 = 0,
    met: u32 = 0,
    earned: u64 = 0,
    total: f64 = 0,

    pub fn stars(self: Demographic) f64 {
        return (5 * self.total) / @as(f64, @floatFromInt(@max(1, self.count)));
    }
};

pub const Summary = struct {
    count: u32 = 0,
    tastes: [4]Demographic = @splat(.{}),
    ages: [3]u32 = @splat(0),
    tourists: u32 = 0,
    reach: f64 = 0,
    visitor_spend: u64 = 0,
    local_spend: u64 = 0,
    thoughts: [std.enums.values(mood.Thought).len]u32 = @splat(0),
    parts: mood.Parts = .{},
    stars: [5]u32 = @splat(0),

    fn percent(s: *const Summary, which: mood.Thought) u32 {
        if (s.count == 0) return 0;
        return (s.said(which) * 100 + s.count / 2) / s.count;
    }

    fn common(s: *const Summary, keys: []const mood.Thought) ?mood.Thought {
        var best: ?mood.Thought = null;
        for (keys) |key| {
            if (s.percent(key) < 5) continue;
            if (best == null or s.said(key) > s.said(best.?)) best = key;
        }
        return best;
    }

    const distant = [_]mood.Thought{ .far_food, .far_drink, .far_restroom, .far_seat };
    const missing = [_]mood.Thought{ .no_food, .no_drink, .no_restroom, .no_seat, .broken };
    const prices = [_]mood.Thought{ .pricey_food, .pricey_drink, .pricey_souvenir, .pricey_tour, .pricey_museum, .pricey_room };

    /// Keep advice specific to this survey, including after newer reviews arrive.
    pub fn remedy(s: *const Summary, problem: Problem, buf: []u8) []const u8 {
        const which = (switch (problem) {
            .value => if (s.percent(.expensive) >= 10) mood.Thought.expensive else s.common(&prices),
            .distance => s.common(&distant),
            .amenities => s.common(&missing),
            .unhappy => mood.Thought.unhappy_dino,
            .hidden => mood.Thought.hidden_dino,
            else => null,
        }) orelse return problem.remedy();
        const action: []const u8 = switch (which) {
            .pricey_food => "found food too expensive. Lower food prices.",
            .pricey_drink => "found drinks too expensive. Lower drink prices.",
            .pricey_souvenir => "balked at souvenir prices. Check the shop.",
            .pricey_tour => "found tours too expensive. Lower the fare.",
            .pricey_museum => "found the museum too expensive. Lower entry prices.",
            .pricey_room => "found rooms too expensive. Lower resort rates.",
            .expensive => "felt overcharged at the gate. Lower admission.",
            .far_food => "found food too far away. Add a closer food stand.",
            .far_drink => "walked too far for drinks. Add a closer stand.",
            .far_restroom => "walked too far for a restroom. Add one nearby.",
            .far_seat => "could not reach a seat. Add benches on long paths.",
            .no_food => "went hungry. Add food stands on busy paths.",
            .no_drink => "went thirsty. Add drink stands on busy paths.",
            .no_restroom => "needed a restroom. Add one on a busy path.",
            .no_seat => "needed a rest. Add seats on busy paths.",
            .broken => "found a breakdown. Check maintenance coverage.",
            .unhappy_dino => "saw unhappy animals. Check food, space and company.",
            .hidden_dino => "could hardly see animals. Thin trees near paths.",
            else => return problem.remedy(),
        };
        return std.fmt.bufPrint(buf, "{d}% {s}", .{ s.percent(which), action }) catch problem.remedy();
    }

    pub fn persons(self: *const Summary) u32 {
        return self.ages[0] + self.ages[1] + self.ages[2];
    }
    pub fn said(self: *const Summary, which: mood.Thought) u32 {
        return self.thoughts[@backingInt(which)];
    }
};

// Only a survey snapshot stores one counter per thought. Guest memories
// and individual exit reviews already reserve 64 bits for complaint flags.
// A summary keeps the oldest encoding that can represent it. A guest
// can remember a flight without any new bytes until an employee surveys it.
const rev1_counts = @backingInt(mood.Thought.bus_slow);
const rev2_counts = @backingInt(mood.Thought.balloon);
const rev3_counts = @backingInt(mood.Thought.balloon_queue) + 1;

fn writeReport(w: *std.Io.Writer, report: ?Report) !void {
    if (report) |*row| {
        if (row.summary.said(.balloon) != 0 or row.summary.said(.balloon_queue) != 0) return putReport(w, report, "REV3", rev3_counts);
        if (row.summary.said(.bus_slow) != 0) return putReport(w, report, "REV2", rev2_counts);
    }
    return putReport(w, report, "REV1", rev1_counts);
}

fn putReport(w: *std.Io.Writer, report: ?Report, tag: []const u8, comptime counters: usize) !void {
    try w.writeAll(tag);
    try codec.put(w, report != null);
    const row = report orelse return;
    try codec.put(w, row.tick);
    try codec.put(w, row.due);
    try codec.put(w, row.staff);
    inline for (@typeInfo(Summary).@"struct".field_names) |key| {
        if (comptime std.mem.eql(u8, key, "thoughts")) {
            try codec.put(w, row.summary.thoughts[0..counters].*);
        } else try codec.put(w, @field(row.summary, key));
    }
}

fn readReport(r: *std.Io.Reader, comptime counters: usize) !?Report {
    if (!try codec.take(bool, r)) return null;
    var row = Report{ .tick = try codec.take(u64, r), .due = try codec.take(u64, r), .staff = try codec.take(u32, r), .summary = .{} };
    inline for (@typeInfo(Summary).@"struct".field_names) |key| {
        if (comptime std.mem.eql(u8, key, "thoughts")) {
            row.summary.thoughts[0..counters].* = try codec.take([counters]u32, r);
        } else @field(row.summary, key) = try codec.take(@TypeOf(@field(row.summary, key)), r);
    }
    return row;
}

pub const Feedback = struct {
    notes: std.ArrayList(Memory) = .empty,
    reviews: [100]Review = undefined,
    count: u8 = 0,
    next: u8 = 0,
    report: ?Report = null,

    pub fn deinit(self: *Feedback, a: Allocator) void {
        self.notes.deinit(a);
        self.* = .{};
    }

    pub fn grow(self: *Feedback, a: Allocator, slots: usize) !void {
        const len = self.notes.items.len;
        if (len >= slots) return;
        try self.notes.resize(a, slots);
        @memset(self.notes.items[len..], .{});
    }

    pub fn note(self: *const Feedback, id: usize) *Memory {
        return &self.notes.items[id];
    }

    pub fn previous(self: *const Feedback, i: usize) *const Review {
        return &self.reviews[(self.next + self.reviews.len - 1 - i) % self.reviews.len];
    }

    pub fn leave(self: *Feedback, observations: *const @import("visitor_glances.zig").History, data: *const @import("../../integration/catalog.zig").Data, p: *const records.Party, m: *const records.Person, parts: mood.Parts) f64 {
        const n = self.note(m.handle.index);
        defer n.* = .{};
        const reason: mood.Thought = @fromBackingInt(m.mood.feedback);
        var breakdown = parts;
        breakdown.reasons |= mood.flag(reason);
        // Game.visitor_killed counts a single death four times against
        // ratings and safety. Only the actual person belongs in demographic
        // counts and contributes money or a walking distance.
        if (reason == .death) {
            for (0..3) |_| self.append(.{
                .safety_weight = true,
                .rating = 0,
                .taste = m.taste,
                .age = m.age,
                .tourist = false,
                .reach = 0,
                .met = false,
                .primary = .death,
                .parts = breakdown,
                .ticket = 0,
                .spent = 0,
            });
        }
        self.append(.{
            .rating = m.rating,
            .taste = m.taste,
            .age = m.age,
            .tourist = n.tourist(p),
            .reach = n.reach,
            .met = n.satisfied(observations, data, p, m),
            .primary = reason,
            .parts = breakdown,
            .ticket = m.ticket,
            .spent = m.spent,
        });
        return self.rating().?;
    }

    fn append(self: *Feedback, item: Review) void {
        self.reviews[self.next] = item;
        self.next = @intCast((@as(usize, self.next) + 1) % self.reviews.len);
        self.count = @min(self.count + 1, self.reviews.len);
    }

    pub fn rating(self: *const Feedback) ?f64 {
        const n = @min(self.count, 50);
        if (n == 0) return null;
        var total: f64 = 0;
        for (0..n) |i| total += self.previous(i).rating;
        return total / @as(f64, @floatFromInt(n));
    }

    pub fn summary(self: *const Feedback) Summary {
        var out = Summary{ .count = self.count };
        if (self.count == 0) return out;
        for (0..self.count) |i| {
            const r = self.previous(i);
            if (!r.safety_weight) {
                const group = &out.tastes[@backingInt(r.taste)];
                group.count += 1;
                group.met += @intFromBool(r.met);
                group.earned += @as(u64, r.ticket) + r.spent;
                group.total += r.rating;
                out.ages[@backingInt(r.age)] += 1;
                out.tourists += @intFromBool(r.tourist);
                out.reach += r.reach;
                const paid = @as(u64, r.ticket) + r.spent;
                if (r.tourist) out.visitor_spend += paid else out.local_spend += paid;
            }
            for (&out.thoughts, 0..) |*count, idx| count.* += @intFromBool(r.parts.reasons & (@as(u64, 1) << @intCast(idx)) != 0);
            if (i < 50) out.stars[@max(1, @as(usize, @intFromFloat(@round(r.rating * 5)))) - 1] += 1;
            inline for (@typeInfo(mood.Parts).@"struct".field_names) |key| if (comptime !std.mem.eql(u8, key, "reasons")) {
                @field(out.parts, key) += @field(r.parts, key) / @as(f64, @floatFromInt(self.count));
            };
        }
        out.reach /= @as(f64, @floatFromInt(@max(1, out.persons())));
        return out;
    }

    pub fn write(self: *const Feedback, w: *std.Io.Writer) !void {
        var modified: u32 = 0;
        for (self.notes.items) |n| if (!std.meta.eql(n, Memory{})) {
            modified += 1;
        };
        if (modified == 0 and self.count == 0 and self.report == null) return;
        try writeReport(w, self.report);
        try codec.put(w, modified);
        for (self.notes.items, 0..) |n, i| {
            if (std.meta.eql(n, Memory{})) continue;
            try codec.put(w, @as(u32, @intCast(i)));
            try n.write(w);
        }
        try codec.put(w, self.count);
        var left: usize = self.count;
        while (left != 0) {
            left -= 1;
            try codec.put(w, self.previous(left).*);
        }
    }

    pub fn read(self: *Feedback, a: Allocator, r: *std.Io.Reader, active: []const bool, now: u64, departures: u32) !void {
        try self.grow(a, active.len);
        if (r.bufferedLen() < 4) return;
        const tag = try r.peek(4);
        const version = if (std.mem.eql(u8, tag, "REV1")) @as(u8, 1) else if (std.mem.eql(u8, tag, "REV2")) @as(u8, 2) else if (std.mem.eql(u8, tag, "REV3")) @as(u8, 3) else return;
        r.toss(4);
        self.report = switch (version) {
            1 => try readReport(r, rev1_counts),
            2 => try readReport(r, rev2_counts),
            3 => try readReport(r, rev3_counts),
            else => unreachable,
        };
        if (self.report) |*rep| try rep.validate(now, departures);
        const modified = try codec.take(u32, r);
        if (modified > active.len) return error.InvalidGuestMemory;
        var next: usize = 0;
        for (0..modified) |_| {
            const i = try codec.take(u32, r);
            if (i < next or i >= active.len or !active[i]) return error.InvalidGuestMemory;
            const n = try Memory.read(r);
            try n.validate(now);
            if (std.meta.eql(n, Memory{})) return error.InvalidGuestMemory;
            self.notes.items[i] = n;
            next = i + 1;
        }
        self.count = try codec.take(u8, r);
        if (self.count > self.reviews.len or self.count > @as(u64, departures) * 4 or (self.count == 0 and modified == 0 and self.report == null)) return error.InvalidFeedback;
        self.next = @intCast(self.count % self.reviews.len);
        for (self.reviews[0..self.count]) |*rev| {
            rev.* = try codec.take(Review, r);
            if (rev.safety_weight and (rev.primary != .death or rev.rating != 0 or rev.ticket != 0 or rev.spent != 0)) return error.InvalidFeedback;
            if (rev.reach < 0 or rev.reach > 1e6 or rev.rating < 0 or rev.rating > 1 or rev.parts.reasons & ~mood.thought_mask != 0 or rev.parts.reasons & mood.flag(rev.primary) == 0) return error.InvalidFeedback;
            inline for (@typeInfo(mood.Parts).@"struct".field_names) |key| if (!std.mem.eql(u8, key, "reasons") and @abs(@field(rev.parts, key)) > 4) return error.InvalidFeedback;
        }
    }
};

/// A guest services office prepares four reports per game day per worker.
/// The rating and histogram are live. Specific complaints come from the
/// last staffed survey, so adding a second surveyor improves the next one.
pub const Report = struct {
    tick: u64,
    due: u64,
    staff: u32,
    summary: Summary,

    pub fn advice(self: *const Report) Advice {
        var list = Advice{};
        const s = &self.summary;
        const count: f64 = @floatFromInt(s.count);
        if (count == 0) return list;
        const p = s.parts;
        list.add(.dinosaurs, 5 * (0.45 - p.dinosaurs), 0.2);
        const loss = 5 * (0.45 - p.dinosaurs);
        if (loss > 0.2 and s.percent(.hidden_dino) >= 5) list.add(.hidden, 0.6 * loss, 0);
        if (loss > 0.2 and s.percent(.unhappy_dino) >= 5) list.add(.unhappy, 0.4 * loss, 0);
        const needs = 5 * (0.2 - p.amenities);
        if (needs > 0.2) {
            const far = s.common(&Summary.distant) != null;
            const missing = s.common(&Summary.missing) != null;
            const split = if (far and missing) needs / 2 else needs;
            if (far) list.add(.distance, split, 0);
            if (!far or missing) list.add(.amenities, split, 0);
        }
        list.add(.value, 5 * (0.1 - p.value), 0.2);
        list.add(.safety, -5 * p.safety, 0.1);
        list.add(.rain, -5 * p.weather, 0.1);
        list.add(.crowds, -5 * p.crowding, 0.1);
        list.add(.litter, -5 * p.cleanliness, 0.1);
        list.add(.scenery, -5 * p.scenery, 0.1);
        const special = [_]struct { mood.Thought, Problem, f64, u32 }{
            .{ .kill_upset, .kill, 0.75, 3 },
            .{ .rowdy_guest, .rowdy, 0.30, 3 },
            .{ .launch_flop, .launch, 0.30, 5 },
            .{ .sent_home, .closed, 0.25, 5 },
        };
        for (special) |case| {
            const share = @as(f64, @floatFromInt(s.said(case[0]))) / count;
            if (s.percent(case[0]) >= case[3]) list.add(case[1], case[2] * share, 0);
        }
        // Only real guests have a taste. A death contributes four reviews
        // to the rating, but neither its weight nor older untyped entries
        // can be counted as other diners when comparing preferences.
        var asked: f64 = 0;
        for (s.tastes) |group| asked += @floatFromInt(group.count);
        if (asked >= 10) {
            var total: f64 = 0;
            for (s.tastes) |group| total += group.total;
            for (s.tastes, [_]Problem{ .nature, .thrill, .family, .learner }) |group, problem| {
                const n: f64 = @floatFromInt(group.count);
                const share = n / asked;
                if (share < 0.1 or n >= asked) continue;
                const gap = 5 * (total - group.total) / (asked - n) - group.stars();
                if (gap >= 0.3) list.add(problem, share * gap, 0);
            }
        }
        if (self.staff == 1) list.len = @min(2, list.len);
        return list;
    }

    fn validate(self: *const Report, now: u64, departures: u32) !void {
        const s = &self.summary;
        if (s.reach < 0 or s.reach > 1e6 or self.tick > now or self.due <= self.tick or self.staff == 0 or s.count > 100 or s.count > @as(u64, departures) * 4 or s.tourists > s.count) return error.InvalidSurvey;
        var n: u64 = 0;
        for (s.tastes) |group| {
            if (group.count > s.count or group.met > group.count or group.total < 0 or group.total > @as(f64, @floatFromInt(group.count))) return error.InvalidSurvey;
            n += group.count;
        }
        for (s.ages) |age| if (age > s.count) return error.InvalidSurvey;
        if (n != s.persons() or n > s.count or n > departures or s.tourists > n) return error.InvalidSurvey;
        inline for (@typeInfo(mood.Parts).@"struct".field_names) |key| if (!std.mem.eql(u8, key, "reasons") and @abs(@field(s.parts, key)) > 4) return error.InvalidSurvey;
        for (s.thoughts) |said| if (said > s.count) return error.InvalidSurvey;
    }
};

pub const Problem = enum {
    dinosaurs,
    hidden,
    unhappy,
    amenities,
    value,
    safety,
    rain,
    crowds,
    litter,
    scenery,
    kill,
    rowdy,
    launch,
    closed,
    nature,
    thrill,
    family,
    learner,
    distance,

    pub fn remedy(p: Problem) []const u8 {
        return switch (p) {
            .hidden => "Thin trees between paths and feeding sites or build a tower.",
            .unhappy => "Check which animals lack room, food or company.",
            .dinosaurs => "Run paths within 40 m of more species and add viewing platforms.",
            .amenities => "Space food, drinks, toilets and seats every 60 to 80 m.",
            .distance => "Add services along the longer walks between exhibits.",
            .value => "Check admission and shop prices against what guests see.",
            .safety => "Check escaped or sick animals, rangers and first aid.",
            .rain => "Add covered stops and storm shelters near paths.",
            .crowds => "Widen busy paths or connect parallel routes.",
            .litter => "Keep cleaners on duty near food and drink stalls.",
            .scenery => "Maintain gardens and mow verges.",
            .kill => "Keep prey away from visible carnivore exhibits.",
            .rowdy => "Staff security posts near restaurants and hotels.",
            .launch => "Have the attraction ready by launch morning.",
            .closed => "Reopen once the paths are safe.",
            .nature => "Show herbivores and add well-kept gardens.",
            .thrill => "Give carnivores a tower, dome or balloon viewpoint.",
            .family => "Offer play areas, refreshments and a souvenir shop.",
            .learner => "Add species, a fossil museum and a safari tour.",
        };
    }
};

pub const Advice = struct {
    const Entry = struct { problem: Problem, stars: f64 };
    rows: [std.enums.values(Problem).len]Entry = undefined,
    len: usize = 0,

    fn add(self: *Advice, problem: Problem, lost: f64, threshold: f64) void {
        if (lost <= threshold) return;
        var i = self.len;
        while (i > 0 and self.rows[i - 1].stars < lost) : (i -= 1) self.rows[i] = self.rows[i - 1];
        self.rows[i] = .{ .problem = problem, .stars = lost };
        self.len += 1;
    }
};

pub fn survey(s: *Simulation) void {
    const n = @import("services.zig").surveyors(s);
    if (n == 0) return;
    const f = &s.visits.feedback;
    const now = s.time.tick;
    if (f.report) |rep| if (now < rep.due) return;
    const interval = @import("../economy/economy.zig").dayTicks(s.catalog.?.data()) / (4 * @as(u64, n));
    f.report = .{ .tick = now, .due = now + @max(1, interval), .staff = n, .summary = f.summary() };
}

/// The admission report counts people now in the park. Survey groups
/// below count departures and can have very different proportions.
pub const Audience = struct {
    total: u32 = 0,
    counts: std.enums.EnumArray(arrival.Taste, u32) = .initFill(0),

    pub fn share(self: *const Audience, taste: arrival.Taste) f64 {
        if (self.total == 0) return 0;
        return @as(f64, @floatFromInt(self.counts.get(taste))) / @as(f64, @floatFromInt(self.total));
    }
};

pub fn liveAudience(s: *const Simulation) Audience {
    var result = Audience{};
    for (s.visits.parties.items) |*party| {
        result.total += party.size;
        for (party.members[0..party.size]) |*person| result.counts.getPtr(person.taste).* += 1;
    }
    return result;
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    const f = &s.visits.feedback;
    const all = f.summary();
    const staff = @import("services.zig").surveyors(s);
    try out.print("FEEDBACK reviews={d} stars={d:.3} histogram={d},{d},{d},{d},{d} children={d} adults={d} seniors={d} tourists={d} surveyors={d}\n", .{
        all.count, (f.rating() orelse 0) * 5, all.stars[0], all.stars[1], all.stars[2], all.stars[3], all.stars[4], all.ages[0], all.ages[1], all.ages[2], all.tourists, staff,
    });
    try out.print("REACH average_m={d:.1} locals={d} local_spend={d} tourists={d} tourist_spend={d}\n", .{
        all.reach, all.persons() - all.tourists, all.local_spend, all.tourists, all.visitor_spend,
    });
    // The headless report includes raw diagnostics even when the player
    // has no surveyors. In-game advice is staff-limited.
    const audience = liveAudience(s);
    for (all.tastes, std.enums.values(arrival.Taste)) |group, taste| {
        try out.print("TASTE name={s} guests={d} satisfied={d} stars={d:.3} spent={d} present={d} percent={d:.0}\n", .{ @tagName(taste), group.count, group.met, group.stars(), group.earned, audience.counts.get(taste), audience.share(taste) * 100 });
    }
    for (all.thoughts, std.enums.values(mood.Thought)) |n, thought| if (n != 0) {
        try out.print("THOUGHT reason={s} guests={d}\n", .{ @tagName(thought), n });
    };
    if (staff == 0) return;
    if (f.report) |*report| {
        const tips = report.advice();
        var buf: [128]u8 = undefined;
        for (tips.rows[0..tips.len]) |tip| try out.print("ADVICE tick={d} workers={d} problem={s} lost={d:.3} fix=\"{s}\"\n", .{
            report.tick, report.staff, @tagName(tip.problem), tip.stars, report.summary.remedy(tip.problem, &buf),
        });
    }
}

test "saved Incident ordinals" {
    try flags.expectOrder(Incident, "rowdy robbed mauled unsafe ill death met_owner saw_guard treated" ++
        " no_help sick_dino dead_dino saw_wild unhappy_dino fright_eligible wild_pests");
}

test "open-operate clean paths remove a dirty thought after a saved eight second delay and leave show bits intact" {
    const t = std.testing;
    var row = Memory{ .shows = 15 };
    var storage: [512]u8 = undefined;
    var w = std.Io.Writer.fixed(&storage);
    try row.write(&w);
    const width = w.end;
    var old = std.Io.Reader.fixed(w.buffered());
    try t.expectEqualDeep(row, try Memory.read(&old));
    row.noticeLitter(0.6);
    for (0..8) |_| row.noticeLitter(1);
    try t.expectEqual(8, row.dirty_seconds);
    try t.expectEqual(0, row.complaints & mood.flag(.dirty));
    w = std.Io.Writer.fixed(&storage);
    try row.write(&w);
    try t.expectEqual(width, w.end);
    var r = std.Io.Reader.fixed(w.buffered());
    var saved = try Memory.read(&r);
    try t.expectEqualDeep(row, saved);
    saved.noticeLitter(1);
    try t.expectEqual(9, saved.dirty_seconds);
    try t.expect(saved.complaints & mood.flag(.dirty) != 0);
    for (0..60) |_| saved.noticeLitter(0);
    try t.expectEqual(0, saved.complaints & mood.flag(.dirty));
    try t.expectEqual(15, saved.shows);
    const at = std.mem.findScalar(u8, w.buffered(), 0x8f) orelse return error.ExpectedShowByte;
    for (10..16) |bad| {
        w.buffered()[at] = @intCast(bad * 16 + 15);
        r = std.Io.Reader.fixed(w.buffered());
        try t.expectError(error.InvalidGuestMemory, Memory.read(&r));
    }
}

test "open-operate REV1 and REV2 surveys remain stable alongside remembered balloon flights in REV3" {
    const t = std.testing;
    var bytes: [4096]u8 = undefined;
    var again: [4096]u8 = undefined;
    var lengths: [3]usize = undefined;
    for ([_][]const u8{ "REV1", "REV2", "REV3" }, 0..) |tag, i| {
        var source = Feedback{};
        defer source.deinit(t.allocator);
        try source.grow(t.allocator, 1);
        source.note(0).* = .{ .balloon = i == 2, .complaints = mood.flag(.broken), .shows = 6, .dirty_seconds = 3 };
        const primary: mood.Thought = switch (i) {
            0 => .tour,
            1 => .bus_slow,
            else => .balloon,
        };
        const thoughts = mood.flag(primary) | if (i == 2) mood.flag(.balloon_queue) | mood.flag(.bus_slow) else @as(u64, 0);
        source.append(.{ .rating = 0.6, .taste = .family, .age = .child, .tourist = true, .met = true, .reach = 76, .primary = primary, .parts = .{ .reasons = thoughts }, .ticket = 150, .spent = 60 });
        source.report = .{ .tick = 3, .due = 8, .staff = 1, .summary = source.summary() };
        var w = std.Io.Writer.fixed(&bytes);
        try source.write(&w);
        try t.expectEqualStrings(tag, bytes[0..4]);
        lengths[i] = w.end;
        var r = std.Io.Reader.fixed(w.buffered());
        var loaded = Feedback{};
        defer loaded.deinit(t.allocator);
        try loaded.read(t.allocator, &r, &.{true}, 4, 1);
        try t.expectEqual(0, r.bufferedLen());
        try t.expectEqualDeep(source.note(0).*, loaded.note(0).*);
        try t.expectEqualDeep(source.report, loaded.report);
        try t.expectEqualDeep(source.summary(), loaded.summary());
        var after = std.Io.Writer.fixed(&again);
        try loaded.write(&after);
        try t.expectEqualSlices(u8, w.buffered(), after.buffered());
        if (i == 2) {
            var report_bytes = std.Io.Writer.fixed(&again);
            try writeReport(&report_bytes, source.report);
            for ([_]usize{ 4, report_bytes.end - 1, w.end - 1 }) |limit| {
                var cut = std.Io.Reader.fixed(bytes[0..limit]);
                var truncated = Feedback{};
                defer truncated.deinit(t.allocator);
                try t.expectError(error.EndOfStream, truncated.read(t.allocator, &cut, &.{true}, 4, 1));
            }
            source.report.?.summary.thoughts[@backingInt(mood.Thought.balloon_queue)] = 2;
            w = std.Io.Writer.fixed(&bytes);
            try source.write(&w);
            var corrupt = std.Io.Reader.fixed(w.buffered());
            var invalid = Feedback{};
            defer invalid.deinit(t.allocator);
            try t.expectError(error.InvalidSurvey, invalid.read(t.allocator, &corrupt, &.{true}, 4, 1));
        }
    }
    try t.expectEqual(lengths[0] + 4, lengths[1]);
    try t.expectEqual(lengths[1] + 8, lengths[2]);
}
