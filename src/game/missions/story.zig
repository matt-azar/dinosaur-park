//! Employee interviews, clues, quests and the owner's journal. Dialogue
//! text belongs to the installed cast. A park remembers its lines by slot.
const std = @import("std");
const park = @import("park");
const codec = @import("../visitors/visitor_codec.zig");
const dialog = @import("../player/conversation.zig");
const plot = @import("plot.zig");
const giant = @import("moby.zig");
const gunner = @import("moby_gun.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Data = @import("../../integration/catalog.zig").Data;
const Text = []const u8;
const eq = std.mem.eql;
const HZ = @import("../../integration/clock.zig").HZ;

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
    gun,
    trigger: u16,
    summon,

    pub fn validate(r: Request) !void {
        switch (r) {
            .reply => |n| if (n >= dialog.max_lines) return error.InvalidReply,
            .trigger => |n| if (n > 900) return error.InvalidTrigger,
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

const Detail = @import("../advisers/advisers.zig").Buffer(128);

pub const Entry = struct {
    tick: u64,
    kind: plot.Page,
    // Employee index for interviews, section count for night damage.
    subject: u8 = 0,
    number: u32 = 0,

    pub fn title(e: Entry) Text {
        if (e.kind == .outpost) return @import("../survival/survival_outpost.zig").note(e.number).title;
        if (e.kind == .employee) if (dialog.get(e.subject)) |c| return c.name;
        return e.kind.title();
    }
    pub fn text(e: Entry) Text {
        if (e.kind == .outpost) return @import("../survival/survival_outpost.zig").note(e.number).text;
        if (e.kind == .employee) if (dialog.get(e.subject)) |c| return c.journal;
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

// Normal parks keep the original inline pages and STY1/STY2 wire layout.
// Only parks that outgrow them allocate a continuation, in batches. The
// limit keeps even a hostile file below 20 MiB of decoded journal storage.
const inline_pages = 256;
const max_pages = 128 * 1024;
const Continuation = struct { entry: Entry, detail: Detail = .{} };
comptime {
    std.debug.assert(@sizeOf(Continuation) * max_pages <= 20 * 1024 * 1024);
}

pub const State = struct {
    memory: dialog.Memory = .{},
    talk: ?dialog.Talk = null,
    quests: Quests = .{},
    journal: [inline_pages]?Entry = @splat(null),
    // Only names of lost animals and reasons for a broken pact need
    // owned text. Other pages are reconstructed from the installed text.
    details: [inline_pages]Detail = @splat(.{}),
    continuation: std.ArrayList(Continuation) = .empty,
    written: u32 = 0,
    unread: u32 = 0,
    flags: Flags = .{},
    stage: u8 = 0,
    incidents: u32 = 0,
    fang: i32 = -1,
    wild: i32 = -1,
    wild_size: u32 = 0,
    line_graph: u64 = 0,
    built: u32 = 0,
    grew: bool = true,
    chase_day: u8 = 0,
    moby: giant.Moby = .{},
    gun: gunner.Gun = .{},

    pub fn modified(st: *const State) bool {
        return st.memory.active() or st.talk != null or st.stage != 0 or st.quests.len != 0 or st.written != 0 or st.built != 0 or st.moby.visits != 0 or st.moby.due != 0 or st.gun.changed();
    }
    pub fn deinit(st: *State, alloc: std.mem.Allocator) void {
        st.continuation.deinit(alloc);
    }
    pub fn at(st: *const State, i: usize) Entry {
        std.debug.assert(i < st.written);
        return if (i < inline_pages) st.journal[i].? else st.continuation.items[i - inline_pages].entry;
    }
    fn note(st: *const State, i: usize) *const Detail {
        return if (i < inline_pages) &st.details[i] else &st.continuation.items[i - inline_pages].detail;
    }
    pub fn recorded(st: *const State, page: plot.Page) bool {
        for (0..st.written) |i| if (st.at(i).kind == page) return true;
        return false;
    }
    pub fn caption(st: *const State, i: usize, buf: []u8) !Text {
        const entry = st.at(i);
        const detail = st.note(i).text();
        const print = std.fmt.bufPrint;
        switch (entry.kind) {
            .lost => if (detail.len != 0) return print(buf, "{s} was gone from its exhibit this morning. The fence is whole. There is no carcass and no blood, only flattened grass. I know what took it. I do not know how it got in and out.", .{detail}),
            .lost_again => return print(buf, "{s} is gone the same way, with nothing left behind. That is {d} nights it has come, and the gaps are getting shorter.", .{ detail, entry.number }),
            .fence, .fence_again => if (entry.subject != 0) {
                const sections: Text = if (entry.subject > 1) "sections" else "section";
                if (entry.kind == .fence_again)
                    return print(buf, "More fence flattened in the night, {d} {s} this time. That is {d} nights it has come. Each time it picks a weaker stretch.", .{ entry.subject, sections, entry.number });
                return print(buf, "I found {d} {s} of fence flat on the ground this morning, pushed over from outside, posts and all. The mechanics asked me what did it, and I said I did not know.", .{ entry.subject, sections });
            },
            .closer => return print(buf, "That is {d} nights now, and each one closer in. It is going round the park, not past it. Rupert has every one of those nights in his log. I should see what else is in it.", .{entry.number}),
            .breach => if (detail.len != 0) return print(buf, "{s} I have until dawn to put things right.", .{detail}),
            .quiet => return print(buf, "{s} {s}", .{ entry.text(), if (entry.number != 0) @as(Text, "I found it in what is left of my office.") else "It is on my desk at headquarters." }),
            .reversal => if (entry.number != 0) return print(buf, "{s} He has brought the helicopter back from the search. I did not ask him to.", .{entry.text()}),
            .evening => if (entry.number != 0) return "He took fire from the helicopter for a while and turned back into the trees. He is wounded. The park has damage to repair. I expect him back tomorrow.",
            .second => if (entry.number != 0) return "He left on his own feet again. He is bleeding and he limps. A lot of fence is down.",
            .escape => if (entry.number != 0) return print(buf, "{s} I am building the headquarters again, somewhere else.", .{entry.text()}),
            else => {},
        }
        return entry.text();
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
        const extended = st.written > inline_pages;
        std.debug.assert(st.continuation.items.len == st.written -| inline_pages);
        const armed = st.gun.changed();
        try w.writeAll(if (extended) "STY3" else if (armed) "STY2" else "STY1");
        inline for (@typeInfo(State).@"struct".field_names) |field| {
            if (comptime eq(u8, field, "continuation") or eq(u8, field, "details")) continue;
            if (comptime eq(u8, field, "written") or eq(u8, field, "unread")) {
                const n = @field(st, field);
                if (extended) try codec.put(w, n) else try codec.put(w, @as(u16, @intCast(n)));
            } else if (comptime eq(u8, field, "gun")) {
                if (extended or armed) try codec.put(w, st.gun);
            } else try codec.put(w, @field(st, field));
        }
        for (st.continuation.items) |*page| try codec.put(w, page.entry);
        // A page index, a byte count and exactly the text once per note.
        for (0..st.written) |i| {
            const detail = st.note(i);
            if (detail.len == 0) continue;
            if (extended) try w.writeInt(u32, @intCast(i), .little) else try w.writeByte(@intCast(i));
            try w.writeByte(@intCast(detail.len));
            try w.writeAll(detail.text());
        }
    }
    pub fn restore(alloc: std.mem.Allocator, bytes: Text, data: *const Data, now: u64) !State {
        if (bytes.len == 0) return .{};
        var input = std.Io.Reader.fixed(bytes);
        const tag = try input.take(4);
        const extended = eq(u8, tag, "STY3");
        const armed = extended or eq(u8, tag, "STY2");
        if (!armed and !eq(u8, tag, "STY1")) return error.InvalidStory;
        var st = State{};
        errdefer st.deinit(alloc);
        inline for (@typeInfo(State).@"struct".field_names) |field| {
            if (comptime eq(u8, field, "continuation") or eq(u8, field, "details")) continue;
            if (comptime eq(u8, field, "written") or eq(u8, field, "unread")) {
                @field(st, field) = if (extended) try codec.take(u32, &input) else try codec.take(u16, &input);
            } else if (comptime eq(u8, field, "gun")) {
                if (armed) st.gun = try codec.take(gunner.Gun, &input);
            } else @field(st, field) = try codec.take(@TypeOf(@field(st, field)), &input);
        }
        if (!st.modified() or st.stage > 7 or st.chase_day > 3 or st.quests.len > quest_count or st.written > max_pages or extended != (st.written > inline_pages) or st.unread > st.written) return error.InvalidStory;
        if (extended) {
            const extra = st.written - inline_pages;
            // tick, page kind, subject and number, with no padding.
            if (extra > input.bufferedLen() / 14) return error.InvalidJournal;
            try st.continuation.ensureTotalCapacityPrecise(alloc, extra);
            for (0..extra) |_| st.continuation.appendAssumeCapacity(.{ .entry = try codec.take(Entry, &input) });
        }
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
        const day = 1 + now / @import("../economy/economy.zig").dayTicks(data);
        for (st.memory.working, 0..) |id, i| {
            if (st.memory.last_day[i] > day or (id != 0 and std.mem.findScalar(u32, st.memory.working[0..i], id) != null)) return error.InvalidConversation;
        }
        var previous: u64 = 0;
        for (st.journal, 0..) |maybe, i| if ((maybe != null) != (i < st.written)) return error.InvalidJournal;
        for (0..st.written) |i| {
            const entry = st.at(i);
            if (entry.tick < previous or entry.tick > now or entry.subject >= dialog.max_cast) return error.InvalidJournal;
            if (entry.kind == .outpost and entry.number >= @import("../survival/survival_outpost.zig").note_count) return error.InvalidJournal;
            previous = entry.tick;
        }
        while (input.bufferedLen() != 0) {
            const i: u32 = if (extended) try input.takeInt(u32, .little) else try input.takeByte();
            const n = try input.takeByte();
            if (i >= st.written) return error.InvalidJournal;
            const detail = if (i < inline_pages) &st.details[i] else &st.continuation.items[i - inline_pages].detail;
            if (n == 0 or n > detail.bytes.len or detail.len != 0) return error.InvalidJournal;
            const kind = st.at(i).kind;
            if (kind != .lost and kind != .lost_again and kind != .breach) return error.InvalidJournal;
            const value = try input.take(n);
            if (!std.unicode.utf8ValidateSlice(value)) return error.InvalidJournal;
            for (value) |c| if (c < 32 or c == 127) return error.InvalidJournal;
            detail.set(value);
        }
        try st.moby.validate();
        try st.gun.validate(now);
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
pub fn journal(s: *Sim, kind: plot.Page, number: u32) !void {
    try journalDetail(s, kind, number, if (kind == .employee) @intCast(number) else 0, "");
}
pub fn journalDetail(s: *Sim, kind: plot.Page, number: u32, subject: u8, detail: Text) !void {
    const st = &s.story;
    const entry = Entry{ .kind = kind, .tick = s.time.tick, .subject = subject, .number = number };
    if (st.written < inline_pages) {
        st.details[st.written].set(detail);
        st.journal[st.written] = entry;
    } else {
        if (st.written >= max_pages) return error.JournalFull;
        var page = Continuation{ .entry = entry };
        page.detail.set(detail);
        try st.continuation.append(s.allocator, page);
    }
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
    if (lot == 0 and !s.story.memory.heardLine("elijah", "z")) return "A ragged stranger";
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

fn say(s: *Sim, t: dialog.Talk) !Text {
    const st = &s.story;
    st.talk = t;
    s.owner.stop();
    const line = current(s).?;
    const first = st.memory.record(t.person, t.node, s.economy.?.day);
    if (active(s)) try plot.heard(s, line, t.person, first);
    return line.clip;
}

pub fn apply(s: *Sim, r: Request, id: u64) anyerror!Text {
    _ = id;
    try r.validate();
    if (s.isReserve() and r == .read) {
        s.story.unread = 0;
        return "read";
    }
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
            try plot.pickup(s);
        },
        .decide => |decision| try plot.decide(s, decision),
        .gun => try gunner.toggle(s),
        .trigger => |ticks| try gunner.trigger(s, ticks),
        .summon => {
            if (s.progress.mode != .sandbox) return error.SandboxRequired;
            if (st.moby.active()) return error.GiantAlreadyHere;
            if (!try giant.summon(s, 0)) return error.NoDryGround;
        },
    }
    return @tagName(r);
}

pub fn advance(s: *Sim) !void {
    if (s.catalog == null or s.economy == null or s.isReserve()) return;
    if (s.story.talk) |t| if (!canSpeak(s, t.lot)) {
        s.story.talk = null;
    };
    if (s.time.tick % HZ == 0 or s.time.tick == 1) s.story.memory.settle(s);
    try gunner.advance(s);
    if (s.progress.mode == .sandbox and s.story.moby.active()) return giant.advance(s);
    if (!active(s)) return;
    try plot.advance(s);
    try giant.advance(s);
}

pub fn inspect(s: *const Sim, out: *std.Io.Writer) !void {
    const st = &s.story;
    try out.print("STORY stage={d} incidents={d} day={d} quests={d} journal={d} unread={d} tooth={d} wild={d} breach={} moby={s} health={d:.1}\n", .{ st.stage, st.incidents, st.chase_day, st.quests.len, st.written, st.unread, st.fang, st.wild, st.flags.breach, @tagName(st.moby.mode), st.moby.health });
    try out.print("PLOT warned={} logged={} turned={} gave_up={} shut={} beaten={} escaped={}\n", .{ st.flags.warned, st.flags.logged, st.flags.turned, st.flags.gave_up, shut(s), st.flags.beaten, st.flags.escaped });
    if (st.gun.changed()) {
        const g = &st.gun;
        try out.print("HELICOPTER armed={} firing={} hits={d} last={s} stock={d} today={d} rebate={d} staff_lost={d}\n", .{ g.armed, g.firing, g.hits, @tagName(g.last), g.stock_kills, g.shot_today, g.rebate, g.staff_deaths });
    }
    if (st.moby.visits != 0) {
        const m = &st.moby;
        try out.print("MOBY visits={d} day={d} x={d:.1} z={d:.1} goal={s} remaining={d} progress={d:.3} fences={d} freed={d} trees={d} buildings={d} guests={d} dinosaurs={d} hq={}\n", .{ m.visits, m.day, m.x, m.z, @tagName(m.goal.kind), m.timeLeft(), m.progress(), m.fences, m.freed, m.trees, m.buildings, m.guests, m.dinosaurs, m.wrecked_hq });
    }
    if (st.stage == 3 or st.stage == 7 or st.stage == 6) {
        const line = @import("plot_line.zig").status(s);
        try out.print("LINE split={} feeder={} size={d} obstruction={d} damaged={}\n", .{ line.split, line.fed(), line.size, line.obstacle, st.flags.line_down });
    }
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
    var note: [512]u8 = undefined;
    for (0..st.written) |i| try out.print("ENTRY tick={d} title={s} text={s}\n", .{ st.at(i).tick, st.at(i).title(), try st.caption(i, &note) });
}

/// A staff member's greeting includes a current observation about the
/// building. Compute it from park books and live assignments so a reopened
/// conversation never repeats stale figures from a previous shift.
pub fn fact(s: *const Sim, buf: []u8) !Text {
    const talk = s.story.talk orelse return "";
    const role = (dialog.get(talk.person) orelse return "").role;
    return factAt(s, talk.lot, role, buf);
}

/// Unassigned counters share the same live observations as story characters.
pub fn factAt(s: *const Sim, id: u32, role: Text, buf: []u8) !Text {
    const lot = s.buildings.get(id) orelse return "";
    const data = s.catalog.?.data();
    const prices = &s.economy.?.prices;
    const print = std.fmt.bufPrint;
    const bill = @import("../economy/economy.zig").projected;
    if (eq(u8, role, "hall")) return if (s.buildings.open) try print(buf, "{d} guests in the park just now, at ${d} a ticket.", .{ s.visits.count(), prices.fee }) else "We open when you say so.";
    if (eq(u8, role, "lobby")) {
        const rooms = lot.definition(data).rooms;
        var used: usize = 0;
        for (s.visits.parties.items) |*p| if (p.lodging == lot.id) {
            used += p.rooms();
        };
        if (s.buildings.index(lot.id)) |idx| if (idx < s.ops.reserved_rooms.len) {
            used += s.ops.reserved_rooms[idx];
        };
        return print(buf, "{d} of {d} rooms are free tonight, at ${d} a night.", .{ @as(usize, rooms) -| used, rooms, prices.price(data, lot.kind) });
    }
    for ([_]Text{ "shop", "food", "restaurant", "drinks", "museum" }) |service| if (eq(u8, role, service)) {
        for (s.visits.venues.items) |v| if (v.id == lot.id and v.uses > 0) return print(buf, "{d} served so far, ${d} taken.", .{ v.uses, v.income });
        return "Nobody has been in yet.";
    };
    if (eq(u8, role, "clinic")) return print(buf, "{d} treated so far, and {d} on our hands right now.", .{ s.ops.stats.treated, s.ops.cases.rows.items.len });
    if (eq(u8, role, "lab")) {
        var total: u64 = 0;
        if (s.research) |*r| for (r.r.species) |sp| {
            total += sp.fossils;
        };
        return if (total > 0) try print(buf, "We have {d} fossils waiting on the bench.", .{total}) else "The bench is clear. Send out a dig team and we'll have work.";
    }
    if (eq(u8, role, "hatchery")) {
        var waiting: u64 = 0;
        for (s.buildings.waiting) |n| waiting +|= n;
        var eggs: usize = 0;
        for (lot.eggs) |egg| if (egg != null) {
            eggs += 1;
        };
        return print(buf, "{d} eggs here, {d} hatchlings ready for release in the park.", .{ eggs, waiting });
    }
    if (eq(u8, role, "rd")) {
        var projects: u8 = 0;
        if (s.research) |*r| for (r.r.projects) |p| {
            projects += @intFromBool(p != null);
        };
        return if (projects > 0) try print(buf, "We have {d} engineering projects under way.", .{projects}) else "Nothing on the boards. Pick a project in Engineering.";
    }
    if (eq(u8, role, "ranger") or eq(u8, role, "guard")) {
        var loose: u32 = 0;
        var sick: u32 = 0;
        var animals: u32 = 0;
        const herd = &s.population.?.herd;
        for (herd.kernel.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const d = herd.kernel.dinoRow(i);
            if (d.has(park.spatial.DEAD)) continue;
            animals += 1;
            loose += @intFromBool(herd.plans[i].wild.loose);
            sick += @intFromBool(@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0);
        }
        if (eq(u8, role, "guard")) return print(buf, "{d} guards on the paths. {d} animals loose.", .{ bill(s).filled.get(.security), loose });
        return print(buf, "{d} animals in the park, {d} loose and {d} sick.", .{ animals, loose, sick });
    }
    if (eq(u8, role, "store")) return print(buf, "{d} cleaners on the paths. {s}", .{ @import("../visitors/services.zig").cleaners(s), if (@import("../visitors/visitor_people.zig").litterPressure(s) > 0) @as(Text, "We can't keep up with this many guests.") else "We're keeping up." });
    if (eq(u8, role, "workshop")) {
        var broken: usize = 0;
        for (s.buildings.rows.items) |e| broken += @intFromBool(e.broken);
        return print(buf, "{d} buildings out of order. {d} repairs waiting on the fence.", .{ broken, s.ops.fences.gaps.items.len });
    }
    if (eq(u8, role, "shed")) return print(buf, "We have tended the grounds {d} times.", .{s.ops.services.totals.mowed});
    if (eq(u8, role, "office")) return if (s.visits.rating()) |stars| try print(buf, "The guests give the park {d:.1} stars.", .{stars * 5}) else "No guests have rated the park yet.";
    if (eq(u8, role, "lodge")) {
        const wage = bill(s);
        return print(buf, "{d} staff in lodges, {d} at the hotel.", .{ wage.lodged, wage.hotel });
    }
    if (eq(u8, role, "hq")) return print(buf, "Dave has {d} things on his list for you.", .{@import("../advisers/advisers.zig").list(s, .dave).len});
    if (eq(u8, role, "depot")) return "A bus needs at least two stops to run between.";
    return "";
}

test "story cast, locked replies, quest clues, travel and interview resume" {
    const t = std.testing;
    var dir = std.Io.Dir.cwd().openDir(t.io, "assets/staff", .{}) catch std.Io.Dir.cwd().openDir(t.io, "../assets/staff", .{}) catch return error.SkipZigTest;
    defer dir.close(t.io);
    try load(t.allocator, t.io, dir);
    defer unload();
    try t.expect(dialog.cast().len >= 60);
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    const data = s.catalog.?.data();
    for ([_]Text{ "resort", "drinks_stand", "fossil_lab", "ranger_station", "ranger_station" }, 0..) |id, i| {
        for (data.buildings, 0..) |b, kind| {
            if (!eq(u8, b.id, id)) continue;
            _ = try s.buildings.add(t.allocator, data, @intCast(kind), .{ .x = @intCast(32 + i * 10), .z = 64 }, 0);
            break;
        } else return error.UnknownBuilding;
    }
    s.time.tick = 3000;
    s.story.memory.settle(&s);
    const rupert = dialog.index("rupert").?;
    const lucinda = dialog.index("lucinda").?;
    const hotel = s.story.memory.job("rupert").?;
    s.story.memory.working[rupert] = 0;
    s.story.memory.working[lucinda] = hotel;
    _ = s.story.memory.record(lucinda, 0, 1);
    s.story.memory.settle(&s);
    try t.expectEqual(lucinda, s.story.memory.at(hotel).?);
    s.story.memory.heard[lucinda] = 0;
    s.story.memory.settle(&s);
    try t.expectEqual(rupert, s.story.memory.at(hotel).?);
    const interview = struct {
        fn start(game: *Sim, id: Text) !void {
            const lot = game.story.memory.job(id) orelse return error.Unassigned;
            game.owner.mode = .room;
            game.owner.lot = lot;
            _ = try apply(game, .{ .talk = lot }, 1);
            var buf: [512]u8 = undefined;
            _ = try fact(game, &buf);
            try t.expectEqualStrings(id, current(game).?.id);
        }
        fn ask(game: *Sim, key: Text) !void {
            const n = dialog.get(game.story.talk.?.person).?.node(key) orelse return error.MissingTopic;
            _ = try apply(game, .{ .reply = n }, 1);
            try t.expectEqualStrings(key, current(game).?.key);
        }
    };
    try interview.start(&s, "rupert");
    try t.expectError(error.InvalidReply, interview.ask(&s, "m2"));
    try interview.ask(&s, "a");
    try interview.ask(&s, "a1");
    try t.expect(s.story.quests.has(.noises));
    const found = tooth(&s) orelse return error.MissingTooth;
    _ = try apply(&s, .leave, 2);
    try t.expectError(error.OutOfReach, apply(&s, .tooth, 3));
    s.owner.mode = .foot;
    s.owner.lot = 0;
    s.owner.x = found[0];
    s.owner.z = found[1];
    _ = try apply(&s, .tooth, 4);
    try t.expect(tooth(&s) == null);
    try interview.start(&s, "ansel");
    try interview.ask(&s, "m1");
    try t.expect(s.story.quests.done(.read));
    try interview.start(&s, "silas");
    try t.expect(s.story.quests.has(.starbuck));
    try interview.start(&s, "starbuck");
    try interview.ask(&s, "m4");
    try t.expect(s.story.flags.warned);
    try journalDetail(&s, .lost, 1, 0, "Hazel 🦕");
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try s.story.write(&saved.writer);
    const replay = try State.restore(t.allocator, saved.written(), data, s.time.tick);
    try t.expectEqualDeep(s.story, replay);
    var note: [512]u8 = undefined;
    try t.expect(std.mem.startsWith(u8, try replay.caption(replay.written - 1, &note), "Hazel 🦕 was gone"));
    try t.expectError(error.EndOfStream, State.restore(t.allocator, saved.written()[0 .. saved.written().len - 1], data, s.time.tick));
    s.story.stage = 2;
    try interview.start(&s, "rupert");
    try interview.ask(&s, "m2");
    try interview.start(&s, "starbuck");
    try interview.ask(&s, "m5");
    try t.expect(s.story.quests.has(.choice));
    _ = try apply(&s, .{ .decide = .peace }, 6);
    try t.expect(s.story.quests.has(.line));
    _ = try apply(&s, .{ .decide = .chase }, 7);
    try t.expect(s.story.quests.has(.chase));
    try t.expectError(error.NotDeciding, apply(&s, .{ .decide = .peace }, 8));
}

test "story helicopter fire persists through the three dawns and Rachel's choice" {
    const t = std.testing;
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    const data = s.catalog.?.data();
    s.story.stage = 3;
    _ = try apply(&s, .{ .decide = .chase }, 1);
    const day = @import("../economy/economy.zig").dayTicks(data);
    var now: u64 = 0;
    const heli = try s.population.?.registry.create(.vehicle, .{ .role = .helicopter });
    for (1..4) |i| {
        now = day * i;
        s.time.tick = now;
        park.world.get().tick = now;
        try advance(&s);
        const m = &s.story.moby;
        try t.expect(m.active());
        try t.expectEqual(i, m.day);
        try t.expectEqual(@as(f64, @floatFromInt((4 - i) * 4000)), m.health);
        s.owner.mode = .map;
        try t.expectError(error.FlyHelicopter, apply(&s, .gun, 2));
        s.owner.mode = .fly;
        s.owner.first = true;
        s.owner.vehicle = heli;
        s.owner.entered = now;
        _ = try apply(&s, .gun, 3);
        _ = try apply(&s, .{ .trigger = 900 }, 4);
        while (m.active() and now < day * i + day - 1) {
            now += 1;
            s.time.tick = now;
            park.world.get().tick = now;
            const craft = s.population.?.registry.get(heli).?;
            craft.x = m.x;
            craft.z = m.z - 22;
            craft.y = park.world.get().map.groundY(m.x, m.z) + 5.8;
            // Aim away first. Holding the trigger and following the rex
            // at close range alone must never wound him.
            s.owner.yaw = if (m.age < 70) std.math.pi else 0;
            try advance(&s);
            if (m.age == 60) try t.expectEqual(m.started, m.health);
            if (m.age == 130) {
                var saved = std.Io.Writer.Allocating.init(t.allocator);
                defer saved.deinit();
                try s.story.write(&saved.writer);
                const restored = try State.restore(t.allocator, saved.written(), data, now);
                try t.expectEqualDeep(s.story, restored);
                s.story = restored;
            }
        }
        try t.expect(!m.active());
        _ = try apply(&s, .gun, 5);
        try t.expectEqual(@as(f64, @floatFromInt((3 - i) * 4000)), m.health);
        if (i == 1) {
            try t.expectEqual(7, s.story.stage);
            try t.expect(shut(&s));
            const decision = s.story;
            _ = try apply(&s, .{ .decide = .peace }, 4);
            try t.expect(s.story.flags.turned);
            try t.expectEqual(3, s.story.stage);
            s.story = decision;
            _ = try apply(&s, .{ .decide = .chase }, 5);
            try t.expect(s.story.flags.gave_up);
        }
    }
    try t.expect(s.story.flags.beaten and !s.story.flags.escaped);
    try t.expectEqual(0, s.story.gun.downs);
    try t.expectEqual(5, s.story.stage);
    try t.expect(!shut(&s));
    try t.expect(s.story.quests.done(.chase));
    try t.expect(s.story.quests.done(.rachel));
    _ = try apply(&s, .read, 6);
    try t.expectEqual(0, s.story.unread);
}

test "story physical line separates working livestock from park, forgives storm damage and enforces breach" {
    const t = std.testing;
    const build = @import("../buildings/construction.zig");
    const editor = @import("../../world/edit.zig");
    const line = @import("plot_line.zig");
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    try editor.apply(&s, &.{.{ .tool = .fence, .x = 0, .z = 64, .axis = .x, .length = 128 }});
    _ = try build.build(&s, .{ .type = "park_hq", .x = 62, .z = 40 });
    const id = try build.build(&s, .{ .type = "carnivore_feeder", .x = 62, .z = 80 });
    s.time.tick = 3000;
    try build.tick(&s);
    build.refreshStock(&s);
    s.story.stage = 3;
    s.story.quests.add(.choice);
    try line.observe(&s);
    try t.expectEqual(6, s.story.stage);
    try t.expect(s.story.quests.done(.line));
    const m = &park.world.get().map;
    const wild = line.wildRegion(&s);
    const edge = blk: {
        for (0..128) |i| {
            const x: i64 = @intCast(i);
            if (m.regionAt(x, 64) == wild and m.regionAt(x, 63) >= 0 and m.regionAt(x, 63) != wild) break :blk @import("../../world/edit_fence.zig").Edge{ .axis = .x, .x = i, .z = 64 };
        }
        return error.MissingBorder;
    };
    try editor.damageFence(&s, edge, 3000);
    try line.observe(&s);
    try t.expect(s.story.flags.line_down and !s.story.flags.breach);
    try t.expect(try @import("../staff/operation_fence.zig").mend(&s, @intCast(edge.id())));
    try line.observe(&s);
    try t.expect(!s.story.flags.line_down and !s.story.flags.breach);
    try build.demolish(&s, id);
    const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    s.time.tick = day;
    try advance(&s);
    try t.expect(s.story.flags.breach and s.story.stage == 6);
    var note: [512]u8 = undefined;
    const warning = try s.story.caption(s.story.written - 1, &note);
    try t.expect(std.mem.find(u8, warning, "Feeder") != null);
    s.time.tick = 2 * day;
    try advance(&s);
    try t.expectEqual(4, s.story.stage);
    try t.expect(s.story.flags.final and s.story.moby.active());
    const titan = &s.story.moby;
    try t.expect(!giant.hit(&s, 20000));
    try t.expectEqual(.leaving, titan.mode);
    titan.x = titan.home_x;
    titan.z = titan.home_z;
    try giant.advance(&s);
    try t.expect(!titan.active());
    try t.expectEqual(4, s.story.stage);
    try t.expect(s.story.flags.rachel and s.story.flags.gave_up);
    try t.expect(!s.story.quests.has(.rachel));
    try t.expectError(error.NotDeciding, apply(&s, .{ .decide = .peace }, 7));
}
