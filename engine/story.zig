//! Employee interviews, clues, quests and the owner's journal. Dialogue
//! text belongs to the installed cast. A park remembers its lines by slot.
const std = @import("std");
const park = @import("park");
const codec = @import("visitor_codec.zig");
const dialog = @import("conversation.zig");
const plot = @import("plot.zig");
const giant = @import("moby.zig");
const Sim = @import("simulation.zig").Simulation;
const Data = @import("catalog.zig").Data;
const Text = []const u8;
const eq = std.mem.eql;
const HZ = @import("clock.zig").HZ;

pub const load = dialog.load;
pub const loaded = dialog.loaded;
pub const unload = dialog.unload;
pub const Decision = enum { peace, chase };
pub const Request = union(enum) {
    talk: u32,
    reply: u16,
    leave,
    tooth,
    read,
    decide: Decision,
    confront,

    pub fn validate(r: Request) !void {
        switch (r) {
            .reply => |n| if (n >= dialog.max_lines) return error.InvalidReply,
            else => {},
        }
    }
};

pub const Quest = enum {
    sea,
    noises,
    read,
    seen,
    starbuck,
    nights,
    log,
    counsel,
    choice,
    line,
    rachel,
    chase,

    pub fn title(q: Quest) Text {
        return switch (q) {
            .sea => "Rupert misses the sea",
            .noises => "Noises in the night",
            .read => "The tooth",
            .seen => "Hast seen the white rex",
            .starbuck => "What Starbuck knows",
            .nights => "Something comes at night",
            .log => "Rupert's log",
            .counsel => "Starbuck's counsel",
            .choice => "The choice",
            .line => "The line",
            .rachel => "Rachel's son",
            .chase => "The Chase",
        };
    }
};

const quest_count = std.enums.values(Quest).len;
pub const Quests = struct {
    order: [quest_count]Quest = @splat(.sea),
    len: u8 = 0,
    finished: [quest_count]bool = @splat(false),

    pub fn items(q: *const Quests) []const Quest {
        return q.order[0..q.len];
    }
    pub fn has(q: *const Quests, id: Quest) bool {
        return std.mem.findScalar(Quest, q.items(), id) != null;
    }
    pub fn done(q: *const Quests, id: Quest) bool {
        return q.finished[@backingInt(id)];
    }
    pub fn add(q: *Quests, id: Quest) void {
        if (q.has(id)) return;
        q.order[q.len] = id;
        q.len += 1;
    }
    pub fn finish(q: *Quests, id: Quest) void {
        q.add(id);
        q.finished[@backingInt(id)] = true;
    }
    pub fn erase(q: *Quests, id: Quest) void {
        const at = std.mem.findScalar(Quest, q.items(), id) orelse return;
        q.len -= 1;
        std.mem.copyForwards(Quest, q.order[at..q.len], q.order[at + 1 .. q.len + 1]);
        q.order[q.len] = .sea;
        q.finished[@backingInt(id)] = false;
    }
};

pub const Entry = struct {
    tick: u64,
    kind: plot.Page,
    person: u8 = 0,
    number: u32 = 0,

    pub fn title(e: Entry) Text {
        if (e.kind == .employee) if (dialog.get(e.person)) |c| return c.name;
        return e.kind.title();
    }
    pub fn text(e: Entry) Text {
        if (e.kind == .employee) if (dialog.get(e.person)) |c| return c.journal;
        return e.kind.text();
    }
};

pub const Flags = struct {
    tooth: bool = false,
    warned: bool = false,
    logged: bool = false,
    sea_done: bool = false,
    rachel: bool = false,
    turned: bool = false,
    gave_up: bool = false,
    breach: bool = false,
    final: bool = false,
    beaten: bool = false,
    escaped: bool = false,
    shut: bool = false,
    epilogue: bool = false,
    visit: bool = false,
    gone: bool = false,
    line_down: bool = false,
};

pub const State = struct {
    memory: dialog.Memory = .{},
    talk: ?dialog.Talk = null,
    quests: Quests = .{},
    journal: [256]?Entry = @splat(null),
    written: u16 = 0,
    unread: u16 = 0,
    flags: Flags = .{},
    stage: u8 = 0,
    incidents: u32 = 0,
    fang: i32 = -1,
    wild: i32 = -1,
    wild_size: u32 = 0,
    built: u32 = 0,
    grew: bool = true,
    chase_day: u8 = 0,
    moby: giant.Moby = .{},

    pub fn modified(st: *const State) bool {
        return st.memory.active() or st.talk != null or st.stage != 0 or st.quests.len != 0 or st.written != 0 or st.built != 0 or st.moby.visits != 0;
    }
    pub fn holds(st: *const State, word: Text) bool {
        if (eq(u8, word, "tooth")) return st.flags.tooth;
        if (eq(u8, word, "warned")) return st.flags.warned;
        if (eq(u8, word, "logged")) return st.stage == 2 and st.flags.logged;
        if (eq(u8, word, "sea_done")) return st.flags.sea_done;
        if (eq(u8, word, "arc2")) return st.stage == 2;
        if (eq(u8, word, "decide")) return st.stage == 3;
        if (eq(u8, word, "hunt")) return st.stage == 4 and st.moby.active();
        if (eq(u8, word, "chase")) return st.stage == 4;
        if (eq(u8, word, "lost")) return st.stage == 7;
        if (eq(u8, word, "search")) return st.stage == 6 and st.flags.rachel;
        if (eq(u8, word, "peace")) return st.stage == 6;
        if (eq(u8, word, "over")) return st.stage == 5;
        if (eq(u8, word, "beaten")) return st.stage == 5 and st.flags.beaten;
        return false;
    }
    pub fn write(st: *const State, w: *std.Io.Writer) !void {
        if (!st.modified()) return;
        try w.writeAll("STY1");
        try codec.put(w, st.*);
    }
    pub fn restore(bytes: Text, data: *const Data, now: u64) !State {
        if (bytes.len == 0) return .{};
        var input = std.Io.Reader.fixed(bytes);
        if (!eq(u8, try input.take(4), "STY1")) return error.InvalidStory;
        const st = try codec.take(State, &input);
        if (input.bufferedLen() != 0 or !st.modified() or st.stage > 7 or st.chase_day > 3 or st.quests.len > quest_count or st.written > st.journal.len or st.unread > st.written) return error.InvalidStory;
        const m = &park.world.get().map;
        for ([_]i32{ st.wild, st.fang }) |cell| if (cell < -1 or cell >= m.n * m.n) return error.InvalidStory;
        for (st.quests.items(), 0..) |quest, i| if (std.mem.findScalar(Quest, st.quests.items()[0..i], quest) != null) return error.InvalidStory;
        if (st.talk) |t| {
            if (t.person >= dialog.max_cast or t.node >= dialog.max_lines) return error.InvalidConversation;
            if (loaded()) {
                const person = dialog.get(t.person) orelse return error.InvalidConversation;
                if (t.node >= person.len or st.memory.at(t.lot) != t.person) return error.InvalidConversation;
            }
        }
        const day = 1 + now / @import("economy.zig").dayTicks(data);
        for (st.memory.working, 0..) |id, i| {
            if (st.memory.last_day[i] > day or (id != 0 and std.mem.findScalar(u32, st.memory.working[0..i], id) != null)) return error.InvalidConversation;
        }
        var previous: u64 = 0;
        for (st.journal, 0..) |maybe, i| {
            if ((maybe != null) != (i < st.written)) return error.InvalidJournal;
            if (maybe) |entry| {
                if (entry.tick < previous or entry.tick > now or entry.person >= dialog.max_cast) return error.InvalidJournal;
                previous = entry.tick;
            }
        }
        try st.moby.validate();
        return st;
    }
};

pub fn active(s: *const Sim) bool {
    return s.progress.mode == .park and s.catalog != null and s.catalog.?.data().has(.park, "story");
}
pub fn shut(s: *const Sim) bool {
    const st = &s.story;
    return active(s) and st.flags.rachel and (st.stage == 4 or st.stage == 7 or st.stage == 3);
}
pub fn roomBonus(s: *const Sim, lot: u32, amount: u32) u32 {
    if (!s.story.flags.sea_done or s.story.memory.job("rupert") != lot) return 0;
    return @intCast((@as(u64, amount) + 5) / 10);
}
pub fn journal(s: *Sim, kind: plot.Page, number: u32) void {
    const st = &s.story;
    if (st.written == st.journal.len) {
        std.mem.copyForwards(?Entry, st.journal[0 .. st.journal.len - 1], st.journal[1..]);
        st.written -= 1;
    }
    const entry = Entry{ .kind = kind, .tick = s.time.tick, .person = if (kind == .employee) @intCast(number) else 0, .number = number };
    st.journal[st.written] = entry;
    st.written += 1;
    st.unread = @min(st.written, st.unread + 1);
    s.events.emit(.{ .tick = s.time.tick, .kind = .journal, .value = st.written, .detail = entry.title() });
}

pub fn current(s: *const Sim) ?dialog.Line {
    const talk = s.story.talk orelse return null;
    const c = dialog.get(talk.person) orelse return null;
    if (talk.node >= c.len) return null;
    return c.rows[talk.node];
}
pub fn choices(s: *const Sim) dialog.Choices {
    return s.story.memory.choices(&s.story, s.story.talk orelse return .{});
}
pub fn speaker(s: *const Sim, lot: u32) ?Text {
    const i = s.story.memory.at(lot) orelse return null;
    const c = dialog.get(i) orelse return null;
    if (lot == 0 and !s.story.memory.heardLine("elijah", "z")) return "The stranger";
    return c.name;
}

pub fn pos(cell: i32) ?[2]f64 {
    const m = &park.world.get().map;
    if (cell < 0 or cell >= m.n * m.n) return null;
    const p = m.cellCenter(@mod(cell, m.n), @divTrunc(cell, m.n));
    return .{ p.x, p.z };
}
pub fn stranger(s: *const Sim) ?[2]f64 {
    if (!active(s) or s.economy.?.day < 2 or s.story.stage >= 2 or dialog.index("elijah") == null) return null;
    const m = &park.world.get().map;
    const gate = m.gate[0];
    if (gate < 0) return null;
    var best: i64 = 100;
    var target: i32 = -1;
    var dz: i64 = -5;
    while (dz <= 5) : (dz += 1) {
        var dx: i64 = -5;
        while (dx <= 5) : (dx += 1) {
            const dist = dx * dx + dz * dz;
            if (dist < 7 or dist >= best) continue;
            const x = @mod(gate, m.n) + dx;
            const z = @divTrunc(gate, m.n) + dz;
            if (!plot.emptyGround(m, x, z)) continue;
            best = dist;
            target = @intCast(m.index(x, z));
        }
    }
    return pos(target);
}
pub fn tooth(s: *const Sim) ?[2]f64 {
    return if (s.story.flags.tooth) null else pos(s.story.fang);
}
fn near(s: *const Sim, p: ?[2]f64, range: f64) bool {
    const target = p orelse return false;
    const dx = s.owner.x - target[0];
    const dz = s.owner.z - target[1];
    return s.owner.exposed() and dx * dx + dz * dz < range * range;
}
pub fn nearTooth(s: *const Sim) bool {
    return near(s, tooth(s), 3.2);
}
pub fn nearStranger(s: *const Sim) bool {
    return near(s, stranger(s), 2.6);
}

fn canSpeak(s: *const Sim, lot: u32) bool {
    if (s.owner.dead) return false;
    if (lot == 0) return nearStranger(s);
    const e = s.buildings.get(lot) orelse return false;
    if (e.broken or e.ready > s.time.tick) return false;
    if (s.owner.mode == .room and s.owner.lot == lot) return true;
    const m = &park.world.get().map;
    const size = e.size(s.catalog.?.data());
    const cell = m.cellSize();
    const dx = s.owner.x - std.math.clamp(s.owner.x, @as(f64, @floatFromInt(e.site.x)) * cell, @as(f64, @floatFromInt(e.site.x + size[0])) * cell);
    const dz = s.owner.z - std.math.clamp(s.owner.z, @as(f64, @floatFromInt(e.site.z)) * cell, @as(f64, @floatFromInt(e.site.z + size[1])) * cell);
    return s.owner.exposed() and dx * dx + dz * dz < 3.2 * 3.2;
}

fn say(s: *Sim, t: dialog.Talk) Text {
    const st = &s.story;
    st.talk = t;
    s.owner.stop();
    const line = current(s).?;
    const first = st.memory.record(t.person, t.node, s.economy.?.day);
    if (active(s)) plot.heard(s, line, t.person, first);
    return line.clip;
}

pub fn apply(s: *Sim, r: Request, id: u64) anyerror!Text {
    _ = id;
    try r.validate();
    if (s.catalog == null or s.economy == null) return error.GeneratedParkRequired;
    const st = &s.story;
    switch (r) {
        .talk => |lot| {
            if (s.isReserve() or !loaded()) return error.NoStaffConversation;
            if (!canSpeak(s, lot)) return error.OutOfReach;
            st.memory.settle(s);
            const person = st.memory.at(lot) orelse return error.NoStaffConversation;
            return say(s, .{ .person = person, .lot = lot, .node = st.memory.greeting(st, person) });
        },
        .reply => |node| {
            var t = st.talk orelse return error.NotTalking;
            if (!canSpeak(s, t.lot)) return error.OutOfReach;
            const opts = choices(s);
            if (std.mem.findScalar(u16, opts.items(), node) == null) return error.InvalidReply;
            t.node = node;
            return say(s, t);
        },
        .leave => st.talk = null,
        .read => st.unread = 0,
        .tooth => {
            if (!active(s) or !nearTooth(s)) return error.OutOfReach;
            plot.pickup(s);
        },
        .decide => |decision| try plot.decide(s, decision),
        .confront => try giant.confront(s),
    }
    return @tagName(r);
}

pub fn advance(s: *Sim) !void {
    if (s.catalog == null or s.economy == null or s.isReserve()) return;
    if (s.story.talk) |t| if (!canSpeak(s, t.lot)) {
        s.story.talk = null;
    };
    if (s.time.tick % HZ == 0 or s.time.tick == 1) s.story.memory.settle(s);
    if (!active(s)) return;
    try plot.advance(s);
    try giant.advance(s);
}

pub fn inspect(s: *const Sim, out: *std.Io.Writer) !void {
    const st = &s.story;
    try out.print("STORY stage={d} incidents={d} day={d} quests={d} journal={d} unread={d} tooth={d} wild={d} breach={} moby={s} health={d:.1}\n", .{ st.stage, st.incidents, st.chase_day, st.quests.len, st.written, st.unread, st.fang, st.wild, st.flags.breach, @tagName(st.moby.mode), st.moby.health });
    for (st.quests.items()) |quest| try out.print("QUEST id={s} done={} title={s}\n", .{ @tagName(quest), st.quests.done(quest), quest.title() });
    for (dialog.cast(), 0..) |*c, i| {
        if (st.memory.working[i] == 0 and st.memory.heard[i] == 0) continue;
        const progress = st.memory.progress(@intCast(i));
        try out.print("SPEAKER id={s} lot={d} progress={d}/{d} last_day={d}\n", .{ c.id, st.memory.working[i], progress[0], progress[1], st.memory.last_day[i] });
    }
    if (current(s)) |line| {
        try out.print("LINE id={s} voice={s} text={s}\n", .{ line.clip, line.voice, line.text });
        const opts = choices(s);
        const c = dialog.get(st.talk.?.person).?;
        for (opts.items()) |n| try out.print("REPLY index={d} key={s} heard={} ask={s}\n", .{ n, c.rows[n].key, st.memory.knows(st.talk.?.person, n), c.rows[n].ask });
    }
    for (st.journal[0..st.written]) |item| try out.print("ENTRY tick={d} title={s} text={s}\n", .{ item.?.tick, item.?.title(), item.?.text() });
}
