//! Manager and paleontologist. A saved question is an interview from a
//! particular day. Any action it offered must still match a fresh survey.
const std = @import("std");
const park = @import("park");
const codec = @import("../visitors/visitor_codec.zig");
const questions = @import("questions.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Data = @import("../../integration/catalog.zig").Data;
const HZ = @import("../../integration/clock.zig").HZ;
const economy = @import("../economy/economy.zig");
const Text = []const u8;
const Writer = std.Io.Writer;

pub const load = questions.load;
pub const unload = questions.unload;
pub const loaded = questions.loaded;

pub const Role = enum { dave, paula };
pub const Panel = enum { manager, marketing, paleo, finance, feedback, dinosaurs, research, staff, report, goals };
// The viewer supplies the bindings at the time of the question. The
// simulator can replay the same answer without reading a player's profile.
pub const Labels = struct {
    walk_mode: Text,
    view: Text,
    forward: Text,
    left: Text,
    back: Text,
    right: Text,
    turn_left: Text,
    turn_right: Text,
    run: Text,
    use: Text,
    drive: Text,
    inventory: Text = "Inventory",
    eat: Text = "Eat",
    sip: Text = "Drink",
    pause: Text,
    speed_1: Text,
    speed_2: Text,
    speed_3: Text,
    map: Text,
    advice: Text,
    quick_save: Text,
    quick_load: Text,
    rotate: Text,
    tool_raise: Text,
    tool_lower: Text,
    tool_flatten: Text,
    tool_pond: Text,
    tool_bulldoze: Text,
};
pub const Ask = struct { text: Text, x: f64 = 0, z: f64 = 0, labels: ?*const Labels = null };
pub const Request = union(enum) {
    ask: Ask,
    dismiss: u64,
    accept: u64,
    seen: Role,
    review,

    pub fn validate(self: Request) !void {
        switch (self) {
            .ask => |q| {
                if (q.text.len > 256 or std.mem.trim(u8, q.text, " \t\r\n").len == 0 or !std.unicode.utf8ValidateSlice(q.text)) return error.InvalidQuestion;
                for (q.text) |c| if (c < 32 or c == 127) return error.InvalidQuestion;
                if (!(@abs(q.x) <= 1e6 and @abs(q.z) <= 1e6)) return error.InvalidQuestion;
                if (q.labels) |labels| {
                    inline for (@typeInfo(Labels).@"struct".field_names) |name| {
                        const text = @field(labels, name);
                        if (text.len == 0 or text.len > 24 or !std.unicode.utf8ValidateSlice(text)) return error.InvalidQuestion;
                        for (text) |c| if (c < 32 or c == 127) return error.InvalidQuestion;
                    }
                }
            },
            .dismiss, .accept => |id| if (id == 0) return error.InvalidAdvice,
            else => {},
        }
    }
};

pub fn Buffer(comptime max: usize) type {
    return struct {
        bytes: [max]u8 = @splat(0),
        len: u16 = 0,
        const Self = @This();
        pub fn text(self: *const Self) Text {
            return self.bytes[0..self.len];
        }
        pub fn set(self: *Self, value: Text) void {
            self.* = .{};
            self.add(value);
        }
        pub fn add(self: *Self, value: Text) void {
            var n = @min(max - self.len, value.len);
            while (n > 0 and n < value.len and value[n] & 0xc0 == 0x80) n -= 1;
            @memcpy(self.bytes[self.len..][0..n], value[0..n]);
            self.len += @intCast(n);
        }
        pub fn formatInto(self: *Self, comptime fmt: Text, args: anytype) void {
            var tmp: [max]u8 = undefined;
            const value = std.fmt.bufPrint(&tmp, fmt, args) catch return;
            self.add(value);
        }
        pub fn valid(self: *const Self) bool {
            return self.len <= max and std.unicode.utf8ValidateSlice(self.text()) and std.mem.allEqual(u8, self.bytes[self.len..], 0);
        }
    };
}

pub const Topic = struct {
    kind: questions.Kind,
    key: Buffer(96) = .{},
    qty: u32 = 1,
};
pub const Target = struct {
    kind: enum { none, cell, building, animal, staff, guest } = .none,
    id: u32 = 0,

    pub fn position(self: Target, s: *const Simulation) ?[2]f64 {
        const map = &park.world.get().map;
        switch (self.kind) {
            .none => return null,
            .cell => {
                if (self.id >= map.n * map.n) return null;
                const p = map.cellCenter(@mod(self.id, map.n), @divTrunc(self.id, map.n));
                return .{ p.x, p.z };
            },
            .building => {
                const e = s.buildings.get(self.id) orelse return null;
                const pos = @import("../buildings/decks.zig").Frame.init(s, e).origin;
                return .{ pos[0], pos[2] };
            },
            .animal => {
                const herd = &s.population.?.herd;
                for (herd.kernel.d_live, 0..) |live, i| {
                    if (live == 0) continue;
                    const d = herd.kernel.dinoRow(i);
                    if (d.number == @as(f64, @floatFromInt(self.id)) and !d.has(park.spatial.DEAD)) return .{ d.x, d.z };
                }
            },
            .staff, .guest => {
                const pop = &s.population.?;
                const h = pop.registry.handle(if (self.kind == .staff) .staff else .guest, self.id) orelse return null;
                const e = &pop.registry.pools[@backingInt(h.kind)].rows.items[h.index].entity;
                return .{ e.x, e.z };
            },
        }
        return null;
    }
};

pub const Exchange = struct {
    tick: u64 = 0,
    role: Role = .dave,
    intent: questions.Intent = .other,
    confidence: f64 = 0,
    question: Buffer(256) = .{},
    answer: Buffer(1536) = .{},
    animal: u32 = 0,
    topics: [8]?Topic = @splat(null),
    target: Target = .{},
    advice: u64 = 0,
    panel: ?Panel = null,
    quip: u8 = 0,

    pub fn add(self: *Exchange, comptime fmt: Text, args: anytype) void {
        self.answer.formatInto(fmt, args);
    }
    pub fn topic(self: *const Exchange, kind: questions.Kind) ?*const Topic {
        for (&self.topics) |*maybe| if (maybe.*) |*item| {
            if (item.kind == kind) return item;
        };
        return null;
    }
    pub fn include(self: *Exchange, kind: questions.Kind, key: Text, qty: u32) void {
        if (key.len > 96 or key.len == 0) return;
        for (&self.topics) |*maybe| {
            if (maybe.*) |*item| {
                if (item.kind == kind and std.mem.eql(u8, item.key.text(), key)) return;
                continue;
            }
            maybe.* = .{ .kind = kind, .qty = @max(1, qty) };
            maybe.*.?.key.set(key);
            return;
        }
    }
    fn validate(self: *const Exchange, now: u64) !void {
        if (self.tick > now or self.confidence < 0 or self.confidence > 1 or !self.question.valid() or !self.answer.valid() or self.answer.len == 0 or self.question.len == 0) return error.InvalidQuestionHistory;
        for (&self.topics) |*maybe| if (maybe.*) |*item| {
            if (item.qty == 0 or !item.key.valid() or item.key.len == 0) return error.InvalidQuestionHistory;
        };
    }
};

pub const Issue = enum {
    welcome,
    headquarters,
    gate,
    hatchery,
    dinosaur,
    viewing,
    open,
    empty,
    losing,
    fee,
    price,
    needs,
    crowd,
    repairs,
    staffing,
    safety,
    cleaners,
    grounds,
    staff_housing,
    demand,
    exhibit,
    hidden,
    launch,
    illness,
    hunger,
    thirst,
    escape,
    comfort,
    cover,
    group,
    feeder,
    study,
    lab,
    expedition,
    project,
    hatch,
    genome,
    nests,
    breeding,
    fence,
    contracts,
    preservation,
    close,
    fence_repair,
    campaign,
    mascot,
    release,
};

pub const Recommendation = union(enum) {
    none,
    panel: Panel,
    build: u16,
    open,
    price: struct { kind: ?u16 = null, value: u32 },
    staff: @import("../staff/operations.zig").Staffing,
    study: u16,
    expedition: u16,
    project: u16,
    incubate: u16,
    release: u16,
    repair: u32,
    dispatch: @import("../staff/operations.zig").Dispatch,
    clear: i32,
    plant: i32,
    close,
    fence_repair,
    upgrade: @import("../visitors/visitor_fence.zig").Quote,
    campaign: @import("../economy/marketing.zig").Audience,
    launch: u16,
    mascot: u16,
    paths,

    pub fn label(self: Recommendation) Text {
        return switch (self) {
            .none => "",
            .panel => |p| switch (p) {
                .manager => "Ask Dave",
                .report => "Park & Tickets",
                .marketing => "Marketing",
                .paleo => "Paleontology",
                .research => "Engineering",
                .finance => "Accounts",
                .feedback => "Feedback",
                .dinosaurs => "Dinosaurs",
                .staff => "Staff",
                .goals => "Goals",
            },
            .build => "Build",
            .paths => "Lay paths",
            .open => "Open park",
            .price => |p| if (p.kind == null) "Set price" else "Set to fair",
            .staff => "Employ",
            .study => "Start study",
            .expedition => "Send team",
            .project => "Develop",
            .incubate => "Incubate",
            .release => "Release",
            .repair => |id| if (id == 0) "Call contractors" else "Repair",
            .close => "Close the park",
            .fence_repair => "Repair fences",
            .upgrade => "Upgrade fence",
            .campaign => "Run for 7 days",
            .launch => "Announce",
            .mascot => "Choose mascot",
            .dispatch => |job| if (job.task == .rescue) "Send a ranger" else "Send help",
            .clear => "Clear trees",
            .plant => "Plant trees",
        };
    }
    fn settle(self: Recommendation) f64 {
        return switch (self) {
            .price => |p| if (p.kind == null) 1.5 else 1,
            .staff => 0.5,
            .study, .project, .repair, .fence_repair, .upgrade => 0.25,
            .campaign, .launch, .mascot => 1,
            .expedition => 0.01,
            .open, .close => 0.02,
            else => 0.1,
        };
    }
};

pub const Card = struct {
    role: Role,
    issue: Issue,
    key: u32 = 0,
    priority: u8 = 0,
    score: f64 = 0,
    line: Buffer(448) = .{},
    target: Target = .{},
    action: Recommendation = .none,
    cost: u32 = 0,

    pub fn id(self: *const Card) u64 {
        const owner = @as(u64, @backingInt(self.role)) + 1;
        return (owner << 40) | ((@as(u64, @backingInt(self.issue)) + 1) << 32) | self.key;
    }
};

const Pause = struct { id: u64, until: u64, acted: bool };
pub const State = struct {
    replies: [3]?Exchange = @splat(null),
    quiet: [48]?Pause = @splat(null),
    viewed: [2][7]u64 = @splat(@splat(0)),
    important: [2][7]u64 = @splat(@splat(0)),
    reviewed: u64 = 0,
    accepted: u32 = 0,
    dismissed: u32 = 0,

    pub fn modified(self: *const State) bool {
        return self.replies[0] != null or self.reviewed != 0 or self.quiet[0] != null or self.dismissed != 0 or self.accepted != 0 or !std.mem.allEqual(u64, &self.viewed[0], 0) or !std.mem.allEqual(u64, &self.viewed[1], 0);
    }
    pub fn write(self: *const State, w: *Writer) !void {
        if (!self.modified()) return;
        try w.writeAll("ADV1");
        try codec.put(w, self.*);
    }
    pub fn restore(bytes: Text, data: *const Data, now: u64) !State {
        if (bytes.len == 0) return .{};
        var input = std.Io.Reader.fixed(bytes);
        if (!std.mem.eql(u8, try input.take(4), "ADV1")) return error.InvalidAdvice;
        const result = try codec.take(State, &input);
        if (input.bufferedLen() != 0 or result.reviewed > now or !result.modified()) return error.InvalidAdvice;
        var last = now;
        var empty = false;
        for (&result.replies) |*maybe| {
            const answer = if (maybe.*) |*item| item else {
                empty = true;
                continue;
            };
            if (empty) return error.InvalidQuestionHistory;
            try answer.validate(last);
            last = answer.tick;
        }
        for (result.quiet) |maybe| if (maybe) |pause| {
            if (pause.id == 0 or pause.until > now + 2 * economy.dayTicks(data)) return error.InvalidAdvice;
        };
        return result;
    }
    fn hidden(self: *const State, id: u64, now: u64) bool {
        for (self.quiet) |maybe| if (maybe) |p| {
            if (p.id == id and p.until > now) return true;
        };
        return false;
    }
    fn remember(self: *State, item: Exchange) void {
        self.replies[2] = self.replies[1];
        self.replies[1] = self.replies[0];
        self.replies[0] = item;
    }
    fn pauseItem(self: *State, id: u64, until: u64, acted: bool) void {
        var index: usize = 0;
        var earliest: u64 = std.math.maxInt(u64);
        for (self.quiet, 0..) |maybe, i| {
            const p = maybe orelse {
                index = i;
                break;
            };
            if (p.id == id) {
                index = i;
                break;
            }
            if (p.until < earliest) {
                index = i;
                earliest = p.until;
            }
        }
        self.quiet[index] = .{ .id = id, .until = until, .acted = acted };
        if (acted) self.accepted +|= 1 else self.dismissed +|= 1;
    }
    pub fn unseen(self: *const State, role: Role) u8 {
        const i = @backingInt(role);
        var n: u8 = 0;
        for (self.important[i]) |id| if (id != 0 and std.mem.findScalar(u64, &self.viewed[i], id) == null) {
            n += 1;
        };
        return n;
    }
};

pub const List = struct {
    pub const Purpose = enum { advice, rounds };
    cards: [7]Card = undefined,
    len: usize = 0,
    role: Role,
    purpose: Purpose = .advice,
    state: *const State,
    tick: u64,

    pub fn items(self: *const List) []const Card {
        return self.cards[0..self.len];
    }
    pub fn add(self: *List, issue: Issue, key: u32, priority: u8, target: Target, action: Recommendation, cost: u32, comptime fmt: Text, args: anytype) void {
        // Shipping review scores within each priority. Use scored() for
        // a variable severity, return on investment or expected haul.
        const score: f64 = switch (issue) {
            .close => 9.5,
            .headquarters, .hatchery, .gate, .dinosaur, .open, .hatch, .fence, .escape => 9,
            .fence_repair => 7,
            .staffing, .hunger, .thirst, .feeder => 6,
            .illness, .release => 5,
            .repairs, .contracts, .losing => 4,
            .lab => 2,
            else => 1,
        };
        self.scored(issue, key, priority, score, target, action, cost, fmt, args);
    }

    pub fn scored(self: *List, issue: Issue, key: u32, priority: u8, score: f64, target: Target, action: Recommendation, cost: u32, comptime fmt: Text, args: anytype) void {
        std.debug.assert(std.math.isFinite(score));
        var item = Card{ .role = self.role, .issue = issue, .key = key, .priority = priority, .score = score, .target = target, .action = action, .cost = cost };
        if (self.state.hidden(item.id(), self.tick)) return;
        var i: usize = 0;
        for (self.items()) |*old| {
            if (old.id() == item.id()) return;
            if (old.priority > priority or (old.priority == priority and old.score >= score)) i += 1;
        }
        if (i == self.cards.len) return;
        item.line.formatInto(fmt, args);
        if (item.line.len == 0) return;
        self.len = @min(self.len + 1, self.cards.len);
        std.mem.copyBackwards(Card, self.cards[i + 1 .. self.len], self.cards[i .. self.len - 1]);
        self.cards[i] = item;
    }
};

pub fn list(s: *const Simulation, role: Role) List {
    return listFor(s, role, .advice);
}

pub fn listFor(s: *const Simulation, role: Role, purpose: List.Purpose) List {
    var result = List{ .role = role, .purpose = purpose, .state = &s.advisers, .tick = s.time.tick };
    if (s.catalog == null) return result;
    @import("adviser_review.zig").survey(s, &result);
    return result;
}

pub fn top(s: *const Simulation, role: Role, buf: []u8) Text {
    const cards = list(s, role);
    if (cards.len == 0) return "";
    const title = cards.cards[0].line.text();
    var n = @min(70, buf.len, title.len);
    while (n > 0 and n < title.len and title[n] & 0xc0 == 0x80) n -= 1;
    @memcpy(buf[0..n], title[0..n]);
    return buf[0..n];
}

pub fn find(s: *const Simulation, id: u64) ?Card {
    for (std.enums.values(Role)) |role| {
        const cards = list(s, role);
        for (cards.items()) |*item| if (item.id() == id) return item.*;
    }
    return null;
}

fn review(s: *Simulation) void {
    const state = &s.advisers;
    for (std.enums.values(Role)) |role| {
        const cards = list(s, role);
        const index = @backingInt(role);
        state.important[index] = @splat(0);
        for (cards.items(), 0..) |*item, i| if (item.priority >= 2) {
            state.important[index][i] = item.id();
        };
    }
    state.reviewed = s.time.tick;
}

pub fn advance(s: *Simulation) !void {
    const elapsed = s.time.tick - s.advisers.reviewed;
    if (elapsed < 4 * HZ) return;
    // Closing a working park doesn't put its advisers back into setup.
    // A placed entrance remains established while its gates are closed.
    if (elapsed < 45 * HZ and (s.progress.mode == .exercise or s.isReserve() or
        park.world.get().map.gate[0] >= 0 or @import("../progression/progress.zig").hasEntrance(s))) return;
    review(s);
}

pub fn apply(s: *Simulation, r: Request, id: u64) anyerror!Text {
    try r.validate();
    if (s.catalog == null) return error.GeneratedParkRequired;
    const state = &s.advisers;
    switch (r) {
        .ask => |q| {
            const reply = try @import("dave.zig").answer(s, q);
            state.remember(reply);
            return @tagName(reply.intent);
        },
        .seen => |role| {
            review(s);
            state.viewed[@backingInt(role)] = state.important[@backingInt(role)];
        },
        .review => review(s),
        .accept, .dismiss => |key| {
            const item = find(s, key) orelse return error.AdviceExpired;
            const acted = r == .accept;
            if (acted) try @import("adviser_review.zig").execute(s, &item, id);
            const duration = if (acted) item.action.settle() else 1;
            const ticks: u64 = @intFromFloat(@ceil(duration * @as(f64, @floatFromInt(economy.dayTicks(s.catalog.?.data())))));
            state.pauseItem(key, s.time.tick + ticks, acted);
            review(s);
        },
    }
    return @tagName(r);
}

pub fn inspect(s: *const Simulation, out: *Writer) !void {
    if (s.catalog == null) return error.GeneratedParkRequired;
    const state = &s.advisers;
    try out.print("ADVICE tick={d} classifier={s} reviewed={d} accepted={d} dismissed={d}\n", .{ s.time.tick, if (loaded()) @as(Text, "trained") else "rules", state.reviewed, state.accepted, state.dismissed });
    for (std.enums.values(Role)) |role| {
        const cards = list(s, role);
        try out.print("ADVISER name={s} count={d} new={d}\n", .{ @tagName(role), cards.len, state.unseen(role) });
        for (cards.items()) |*item| {
            try out.print("TIP id={d} kind={s} priority={d} action={s} cost={d} target={s}:{d} ", .{ item.id(), @tagName(item.issue), item.priority, @tagName(item.action), item.cost, @tagName(item.target.kind), item.target.id });
            try std.json.Stringify.value(item.line.text(), .{}, out);
            try out.writeByte('\n');
        }
    }
    for (&state.replies) |*maybe| if (maybe.*) |*e| {
        try out.print("ANSWER tick={d} adviser={s} intent={s} confidence={d:.4} action={d} target={s}:{d} question=", .{ e.tick, @tagName(e.role), @tagName(e.intent), e.confidence, e.advice, @tagName(e.target.kind), e.target.id });
        try std.json.Stringify.value(e.question.text(), .{}, out);
        try out.writeAll(" answer=");
        try std.json.Stringify.value(e.answer.text(), .{}, out);
        try out.writeByte('\n');
    };
}
test {
    _ = questions;
    _ = @import("dave.zig");
    _ = @import("adviser_safety.zig");
    _ = @import("adviser_test.zig");
}

test "Dave reads every reference prompt without changing the world and rechecks orders" {
    const t = std.testing;
    var dir = std.Io.Dir.cwd().openDir(t.io, "assets/dave", .{}) catch std.Io.Dir.cwd().openDir(t.io, "../assets/dave", .{}) catch return error.SkipZigTest;
    defer dir.close(t.io);
    try load(t.allocator, t.io, dir);
    defer unload();
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    const ask = @import("dave.zig").answer;
    const initial = try s.digest(t.allocator);
    var j: usize = 0;
    while (questions.reference(j)) |prompt| : (j += 1) {
        errdefer std.debug.print("Dave prompt {s}\n", .{prompt});
        const reply = try ask(&s, .{ .text = prompt });
        try reply.validate(s.time.tick);
        _ = reply.target.position(&s);
    }
    try t.expect(j > 0);
    try t.expectEqual(initial, try s.digest(t.allocator));
    try s.submit(.{ .adviser = .{ .ask = .{ .text = "Can we afford two more viewing towers and a hatchery?" } } });
    const last = &s.advisers.replies[0].?;
    try t.expectEqual(2, last.topic(.building).?.qty);
    const repeated = try ask(&s, .{ .text = "Can we afford them?" });
    try t.expectEqualStrings(last.answer.text(), repeated.answer.text());
    const empty = list(&s, .paula);
    for (empty.items()) |*c| try t.expect(c.issue != .expedition);
    try @import("../simulation/command.zig").load(&s, @import("content").file("examples/research.json"));
    while (s.time.tick < 59) try s.step();
    const balance = s.economy.?.cash;
    s.economy.?.cash = 100;
    const saving = list(&s, .paula);
    for (saving.items()) |*c| {
        try t.expect(c.issue != .expedition);
        if (c.issue == .study) try t.expect(c.action == .none);
    }
    s.economy.?.cash = balance;
    const data = s.catalog.?.data();
    const state = &s.research.?.r;
    for (state.species, data.species) |*sp, row| sp.fossils = row.fossils;
    const stocked = list(&s, .paula);
    for (stocked.items()) |*c| try t.expect(c.issue != .expedition);
    for (state.species) |*sp| sp.fossils = 0;
    const cards = list(&s, .paula);
    var studies: usize = 0;
    for (cards.items()) |*c| if (c.issue == .study) {
        studies += 1;
        try t.expect(c.action == .study);
    };
    try t.expectEqual(1, studies);
    for (cards.items()) |*c| {
        if (c.issue != .expedition) continue;
        try s.submit(.{ .adviser = .{ .accept = c.id() } });
        try t.expectEqual(balance - c.cost, s.economy.?.cash);
        try t.expectError(error.AdviceExpired, s.submit(.{ .adviser = .{ .accept = c.id() } }));
        break;
    } else return error.NoExpeditionRecommendation;
    const dave = list(&s, .dave);
    const key = dave.cards[0].id();
    try s.submit(.{ .adviser = .{ .dismiss = key } });
    try t.expect(find(&s, key) == null);
    var output = std.Io.Writer.Allocating.init(t.allocator);
    defer output.deinit();
    try s.advisers.write(&output.writer);
    const restored = try State.restore(output.written(), s.catalog.?.data(), s.time.tick);
    try t.expectEqual(1, restored.accepted);
    try t.expectEqual(1, restored.dismissed);
    try t.expectEqualStrings(last.question.text(), restored.replies[0].?.question.text());
}
