//! Story transitions use employee line keys from assets/staff. One clock
//! drives both midnight incidents and the three dawns of the Chase.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const story = @import("story.zig");
const giant = @import("moby.zig");
const build = @import("../buildings/construction.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const eq = std.mem.eql;
const write = story.journal;
const Text = []const u8;
const line_watch = @import("plot_line.zig");
const night = @import("plot_incident.zig");

pub const Page = enum {
    employee,
    damaged,
    dawn_one,
    dawn_two,
    dawn_three,
    log_intro,
    tracks,
    water,
    tooth_read,
    silas,
    log,
    sea,
    shore,
    wilds,
    tooth,
    warning,
    seen,
    first,
    quiet,
    gone,
    reversal,
    turn,
    off,
    line,
    resumed,
    chase,
    rachel,
    search,
    peace,
    giant,
    second,
    escape,
    epilogue,
    moved,
    choice,
    lost,
    fence,
    closer,
    breach,
    repair,
    missing,
    evening,
    hq,
    last,
    outpost,
    lost_again,
    fence_again,
    rebuilding,
    reopen,

    pub fn title(self: Page) Text {
        return switch (self) {
            .outpost => "Outpost note",
            .employee => "The staff",
            .damaged => "A gap in the line",
            .dawn_one => "The Chase — First Day",
            .dawn_two => "The Chase — Second Day",
            .dawn_three => "The Chase — Third Day",
            .log_intro => "Rupert's log",
            .tracks => "Tracks",
            .water => "The water",
            .tooth_read => "What the tooth says",
            .silas => "Silas sends me on",
            .log => "The log",
            .sea => "Rupert and the sea",
            .shore => "Rupert and the sea",
            .wilds => "Into the wilds",
            .tooth => "The tooth",
            .warning => "Moby",
            .seen => "Three accounts",
            .first => "Day one",
            .quiet => "A quiet night",
            .gone => "Gone from the gate",
            .reversal => "Reversal",
            .turn => "Turning back",
            .off => "Called off",
            .line => "A line",
            .resumed => "Called off",
            .chase => "The hunt",
            .rachel => "Rachel",
            .search => "The line",
            .peace => "The line",
            .giant => "The white one",
            .second => "Second night",
            .escape => "Into the trees",
            .epilogue => "The search",
            .moved => "By the sea",
            .choice => "The choice",
            .lost => "Gone in the night",
            .lost_again => "Another one gone",
            .fence_again => "Fence down again",
            .rebuilding => "The gates are still closed",
            .reopen => "Open again",
            .fence => "Fence down",
            .closer => "Not passing through",
            .breach => "A broken promise",
            .repair => "Mending the line",
            .missing => "Rachel",
            .evening => "First night",
            .hq => "The headquarters",
            .last => "He would not fall",
        };
    }

    pub fn text(self: Page) Text {
        return switch (self) {
            .outpost => "",
            .employee => "One of the staff told me a story.",
            .damaged => "Part of the line has fallen. The mechanics will mend it. Moby is still keeping the peace.",
            .dawn_one => "First light. Rupert heard him before anybody saw him. Then the birds went up all along the tree line and he came out under them, white, walking straight at the park. I am going up in the helicopter.",
            .dawn_two => "He came back the way he left, with yesterday's wounds still open, and he was moving faster. Silas says a wounded animal that comes back like that will not stop.",
            .dawn_three => "He did not go for the animals or the fences this morning. He came straight for the headquarters.",
            .log_intro => "Rupert keeps a log of the noises the park makes at night. Last storm season, at ten past three, something a long way north called out after the thunder, four times. He says it was none of ours. He locked the front door.",
            .tracks => "Silas has found tracks in the wilds that he could not name. Too big, and the stride too long for anything we keep. He left them out of his report.",
            .water => "Jericho saw the water bulge over something large off the rocks. I took it for a fish story when he told me. I am less sure tonight.",
            .tooth_read => "Ansel looked at the tooth under his lamp. A tyrannosaur, half again the size of any on record. Shed, not dug up, perhaps last season. The edges are worn flat, so the animal is old, and it is alive and growing a new one.",
            .silas => "Silas would not say more until I had seen Starbuck. He calls him the best ranger he has worked with, and says the others do what he says. Years ago Starbuck told him something big lived up north, and Silas laughed at him.",
            .log => "Rupert laid his log beside my building records. Every night it came was after a day we built further north. Nothing was taken on the other nights. Rupert says he is a night clerk and does not know what to do about that. He told me to take the log to Starbuck.",
            .sea => "Rupert spent twenty years at sea. His desk is close enough to the shore that he can hear the surf through the lobby window. He says that is why he took the job.",
            .shore => "Rupert spent twenty years at sea, until satellites took his job. He cannot hear the water from the night desk. If I moved the Resort Hotel down by the shore, he could. It would cost me, but I think I will do it.",
            .wilds => "Too many sensible people on this island have heard or seen something out where nobody goes, and none of them can name it. I am going to walk the empty country myself.",
            .tooth => "I found it sticking half out of the ground in the empty country. A tooth longer than my forearm, white, with an edge on both sides. It is not stone. Nothing in my exhibits has teeth this size. I will take it to the Fossil Lab, and I want to hear what Silas and Horatio say.",
            .warning => "Starbuck calls it Moby. The name comes from his survey ship. A white tyrannosaur, twice the size of any I will hatch. He says Moby leaves us alone while we stay down this end, and comes to look each time the fences move north. If I keep building out he will do more than look. I have a park to build, so I will keep building for now.",
            .seen => "Silas has its tracks and a scrap of white hide. Horatio saw it walk the north shore years before the park. Rupert hears it call after the thunder. They are describing one animal, and it was here before I was.",
            .first => "The investors paid for an office and a gate. The rest is mine to build. I am going to keep this journal of what happens on the island and what the staff tell me.",
            .quiet => "The first quiet night. Nothing in Rupert's log. Every animal was in its exhibit this morning. I kept the tooth.",
            .gone => "The ragged man has not been at the gate since the nights began. Dave asked the bus drivers. None of them ever carried him, on or off the island.",
            .reversal => "I crossed my own line. He gave me one night to put it right, and I did not. Rupert heard him coming at first light. Starbuck says there will be no second line.",
            .turn => "I have turned back. The helicopter went north at first light with Starbuck flying. I am putting up the line, a fence from shore to shore and a feeder beyond it. Moby is wounded and may not accept it. The boy has not been found.",
            .off => "I have called off the search. There is one helicopter, and tomorrow it hunts.",
            .line => "I will build the line. A fence from shore to shore at the edge of what we have built, and a Livestock Feeder beyond it for him. Then we stay on our side. It will take a lot of fence.",
            .resumed => "I have brought the helicopter back. The line is not finished and I am not going to finish it. Starbuck is loading the gun. The boy has not been found, and the search is over.",
            .chase => "I have decided to hunt him. Silas says it will not be over in a day. Starbuck says I should not do it at all. We start at first light.",
            .rachel => "A boy of nine ran from the gate when Moby came, through a gap in the fence and into the wilds. His mother is Rachel. There is one helicopter, and it hunts or it searches. Starbuck says Moby will hold off while his wounds close, and that I will not get another chance to turn back.",
            .search => "The fence runs from shore to shore, and the feeder stands on his side. Two goats were gone from it this morning, so he is using it. Starbuck flies a search north of the line every morning. The boy has not been found.",
            .peace => "The fence runs from shore to shore now, and the feeder stands on his side. Everything past the wire is his. I have told Dave that nothing of ours crosses it. Starbuck has drawn the line on his chart in ink.",
            .giant => "A white tyrannosaur as tall as a house came out of the wilds today and walked through my park. My staff were less surprised than I was. Some of them know more than they have told me.",
            .second => "He came and went again as he pleased. We did not hurt him.",
            .escape => "He has gone into the wilds with three days of wounds on him. Starbuck followed the blood as far as the north ridge and lost it on the rock. There is no body. Rupert has heard nothing since. Silas thinks an animal hurt that badly finds a quiet place and dies. Starbuck says Moby is different.",
            .epilogue => "Starbuck took the helicopter north as soon as it was over. He flew until dark and found nothing.",
            .moved => "The hotel stands by the sea now. The housekeepers say Rupert opened every window on the ground floor. The rooms are earning more.",
            .choice => "Starbuck read the log and offered me a choice. I could run a fence from shore to shore, put a feeder on his side, and leave him his country. Or we could take the helicopter up at dawn and use the gun every morning he comes, until it is settled. He asked me for the fence.",
            .lost, .lost_again => "One animal missing this morning. The fence is whole. There was nothing left behind.",
            .rebuilding => "The search has ended, but the gate will stay closed until we have a working entrance, a headquarters and a dinosaur safely on exhibit.",
            .reopen => "The gate is open again. The drivers can bring the guests back.",
            .fence, .fence_again => "More fence flat on the ground this morning. Someone or something pushed it over from outside.",
            .closer => "Every night a little closer in. I am going to ask Rupert for the log.",
            .breach => "The line no longer gives Moby the country we promised. I have until dawn to put things right.",
            .repair => "The line is whole and we have kept our word.",
            .missing => "A boy ran from the gate and through a gap in the fence. His mother is Rachel. A search needs the helicopter. I broke the peace, so Moby comes again in the morning, and the helicopter is the only weapon I have. There will be no search.",
            .evening => "He has gone back into the trees for the night. Silas says he will come back at first light.",
            .hq => "He turned and went through the headquarters in a single rush. When the dust cleared it was all over.",
            .last => "Three days of the gun and Moby is still alive. At the end he walked back into the wilds. I did not follow.",
        };
    }
};

pub fn emptyGround(m: *park.map.Map, x: i64, z: i64) bool {
    return m.inBounds(x, z) and m.isWalkable(x, z) and !m.isWater(x, z) and !m.isRoad(x, z) and !m.isPath(x, z) and !m.isBuilt(x, z) and m.treeAt(x, z) == 0 and !m.isExhibit(m.regionOf(x, z));
}
fn shore(s: *const Sim) bool {
    const row = s.buildings.get(s.story.memory.job("rupert") orelse return false) orelse return false;
    const size = row.size(s.catalog.?.data());
    const m = &park.world.get().map;
    var z: i64 = @as(i64, row.site.z) - 10;
    while (z < row.site.z + size[1] + 10) : (z += 1) {
        var x: i64 = @as(i64, row.site.x) - 10;
        while (x < row.site.x + size[0] + 10) : (x += 1) {
            if (m.inBounds(x, z) and m.isSea(x, z)) return true;
        }
    }
    return false;
}
fn dist2(x: f64, z: f64) f64 {
    return x * x + z * z;
}
fn chooseFang(s: *const Sim) i32 {
    const w = park.world.get();
    const m = &w.map;
    var rng = w.random(0, 0x746f6f7468);
    var cell: i32 = -1;
    var best: f64 = -1;
    const k = s.population.?.herd.kernel;
    if (m.n <= 12) return -1;
    const width: u64 = @intCast(m.n - 12);
    const gate = story.pos(@intCast(m.gate[0]));
    const half = m.cellSize() * 0.5;
    const data = s.catalog.?.data();
    for (0..500) |_| {
        const x: i64 = @intCast(6 + rng.below(width));
        const z: i64 = @intCast(6 + rng.below(width));
        if (!emptyGround(m, x, z)) continue;
        const p = m.cellCenter(x, z);
        var apart: f64 = 160 * 160;
        if (gate) |g| apart = @min(apart, dist2(g[0] - p.x, g[1] - p.z));
        for (s.buildings.rows.items) |e| {
            const q = m.cellCenter(e.site.x, e.site.z);
            const size = e.size(data);
            const dx = half * @as(f64, @floatFromInt(size[0] - 1));
            const dz = half * @as(f64, @floatFromInt(size[1] - 1));
            apart = @min(apart, dist2(q.x + dx - p.x, q.z + dz - p.z));
        }
        for (k.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const d = k.dinoRow(i);
            if (d.has(park.spatial.DEAD)) continue;
            apart = @min(apart, dist2(d.x - p.x, d.z - p.z));
        }
        const score = @sqrt(apart) + 60 * @as(f64, @floatFromInt(z)) / @as(f64, @floatFromInt(m.n));
        if (score <= best) continue;
        best = score;
        cell = @intCast(m.index(x, z));
    }
    if (cell >= 0) return cell;
    // On a crowded island there may be very few empty cells left. Search
    // from the north after the ordinary samples miss them all.
    var z = m.n - 7;
    while (z >= 6) : (z -= 1) {
        var x: i64 = 6;
        while (x < m.n - 6) : (x += 1) if (emptyGround(m, x, z)) return @intCast(m.index(x, z));
    }
    return -1;
}
fn noises(s: *Sim) !void {
    const st = &s.story;
    if (st.flags.tooth or st.quests.has(.noises)) return;
    st.fang = chooseFang(s);
    st.quests.add(.noises);
    try write(s, .wilds, 0);
}
fn checkSeen(s: *Sim) !void {
    const st = &s.story;
    if (!st.quests.has(.seen) or st.quests.done(.seen) or !st.memory.heardLine("silas", "z") or !st.memory.heardLine("horatio", "z")) return;
    st.quests.finish(.seen);
    try write(s, .seen, 0);
}
pub fn heard(s: *Sim, line: @import("../player/conversation.zig").Line, person: u8, first: bool) !void {
    const st = &s.story;
    const f = &st.flags;
    const q = &st.quests;
    const key = line.key;
    const id = line.id;
    if (eq(u8, key, "z")) {
        if (first and @import("../player/conversation.zig").get(person).?.journal.len > 0) try write(s, .employee, person);
        if (eq(u8, id, "silas") or eq(u8, id, "horatio") or eq(u8, id, "elijah")) try noises(s);
        if (eq(u8, id, "jericho") and st.stage > 0 and !st.recorded(.water)) try write(s, .water, 0);
        try checkSeen(s);
    }
    if (eq(u8, id, "rupert")) {
        if (eq(u8, key, "b1") and !q.has(.sea)) {
            q.add(.sea);
            f.sea_done = shore(s);
            if (f.sea_done) q.finish(.sea);
            try write(s, if (f.sea_done) .sea else .shore, 0);
        } else if (eq(u8, key, "a1")) {
            if (first) try write(s, .log_intro, 0);
            try noises(s);
        } else if (eq(u8, key, "m2") and st.stage == 2 and !f.logged) {
            f.logged = true;
            q.finish(.log);
            q.add(.counsel);
            try write(s, .log, 0);
        }
    } else if (eq(u8, id, "silas")) {
        if (first and eq(u8, key, "c")) try write(s, .tracks, 0);
        if (eq(u8, key, "g2") and !f.warned and !q.has(.starbuck)) {
            q.add(.starbuck);
            try write(s, .silas, 0);
        }
    } else if (eq(u8, id, "ansel") and eq(u8, key, "m1") and !q.done(.read)) {
        q.finish(.read);
        try write(s, .tooth_read, 0);
    } else if (eq(u8, id, "starbuck")) {
        if (eq(u8, key, "m4") and f.tooth and !f.warned) {
            f.warned = true;
            q.finish(.starbuck);
            q.add(.nights);
            try write(s, .warning, 0);
        }
        if (eq(u8, key, "m5") and st.stage == 2 and f.logged) {
            st.stage = 3;
            q.finish(.counsel);
            q.add(.choice);
            try write(s, .choice, 0);
        }
    }
}
pub fn pickup(s: *Sim) !void {
    const st = &s.story;
    st.flags.tooth = true;
    st.stage = 1;
    st.fang = -1;
    st.quests.finish(.noises);
    st.quests.add(.read);
    st.quests.add(.seen);
    try write(s, .tooth, 0);
    try checkSeen(s);
}
pub fn decide(s: *Sim, decision: story.Decision) !void {
    const st = &s.story;
    if (!story.active(s) or (st.stage != 3 and st.stage != 7)) return error.NotDeciding;
    const turn = st.stage == 7;
    if (decision == .peace and st.quests.has(.line) and !turn) return error.NoChange;
    if (turn) st.quests.finish(.rachel);
    st.quests.finish(.choice);
    if (decision == .peace) {
        st.stage = 3;
        st.flags.turned = turn;
        st.quests.add(.line);
        try write(s, if (turn) .turn else .line, 0);
        return;
    }
    st.stage = 4;
    if (turn or st.flags.turned) st.flags.gave_up = true;
    st.quests.erase(.line);
    st.quests.add(.chase);
    try write(s, if (turn) .off else if (st.flags.turned) .resumed else .chase, 0);
    st.flags.turned = false;
}
fn pendingRebuild(st: *const story.State) bool {
    var i: usize = st.written;
    while (i > 0) {
        i -= 1;
        switch (st.at(i).kind) {
            .rebuilding => return true,
            .reopen => return false,
            else => {},
        }
    }
    return false;
}
pub fn reopen(s: *Sim) !void {
    if (!s.story.flags.shut or story.shut(s)) return;
    const pending = pendingRebuild(&s.story);
    if (!s.buildings.open) build.setOpen(s, true) catch {
        if (!pending) try write(s, .rebuilding, 0);
        return;
    };
    s.story.flags.shut = false;
    if (pending) try write(s, .reopen, 0);
}
fn close(s: *Sim) !void {
    if (story.shut(s) and s.buildings.open) {
        s.story.flags.shut = true;
        try build.setOpen(s, false);
    }
}
pub fn left(s: *Sim) !void {
    const st = &s.story;
    if (st.stage != 4) return;
    const hurt = @intFromBool(st.moby.health < st.moby.started);
    switch (st.chase_day) {
        1 => {
            try write(s, .evening, hurt);
            if (st.flags.rachel) return;
            st.flags.rachel = true;
            if (st.flags.final) st.flags.gave_up = true;
            if (!st.flags.final) {
                st.stage = 7;
                st.quests.add(.rachel);
            }
            try write(s, if (st.flags.final) .missing else .rachel, 0);
            try close(s);
        },
        2 => try write(s, .second, hurt),
        3 => {
            st.stage = 5;
            st.quests.finish(.chase);
            if (st.flags.beaten) {
                for (st.quests.items()) |q| st.quests.finished[@backingInt(q)] = true;
            }
            try write(s, if (st.flags.escaped) .last else .escape, @intFromBool(st.moby.wrecked_hq));
            if (st.flags.gave_up) try write(s, .epilogue, 0);
            try reopen(s);
        },
        else => {},
    }
}
pub fn advance(s: *Sim) !void {
    const st = &s.story;
    const tick = s.time.tick;
    if (tick % HZ != 0) return;
    if (st.quests.has(.sea) and !st.flags.sea_done and shore(s)) {
        st.flags.sea_done = true;
        st.quests.finish(.sea);
        try write(s, .moved, 0);
    }
    if (st.quests.has(.noises) and !st.flags.tooth) {
        const grid = &park.world.get().map;
        // A new path or building may cover a clue before the owner walks there.
        if (st.fang < 0 or !emptyGround(grid, @mod(st.fang, grid.n), @divTrunc(st.fang, grid.n))) st.fang = chooseFang(s);
    }
    try close(s);
    if (st.flags.shut and (st.stage == 6 or st.stage == 5)) try reopen(s);
    const dawn = tick != 0 and tick % @import("../economy/economy.zig").dayTicks(s.catalog.?.data()) == 0;
    const warned = st.flags.breach;
    if (dawn or tick % (2 * HZ) == 0) try line_watch.observe(s);
    if (!dawn) return;
    if (st.written == 0) try write(s, .first, 0);
    const built = @as(u32, @intCast(s.buildings.rows.items.len)) + night.countFences();
    st.grew = built > st.built;
    st.built = built;
    if (st.stage >= 2 and !st.flags.gone and st.memory.heardLine("elijah", "z")) {
        st.flags.gone = true;
        try write(s, .gone, 0);
    }
    if (st.stage == 5 and !st.flags.epilogue) {
        st.flags.epilogue = true;
        try write(s, .quiet, @intFromBool(st.moby.wrecked_hq));
    }
    if (st.moby.active()) return;
    if (st.stage == 6 and warned and st.flags.breach) {
        st.flags.breach = false;
        st.flags.final = true;
        st.flags.gave_up = st.flags.rachel;
        st.stage = 4;
        st.chase_day = 0;
        st.quests.erase(.chase);
        st.quests.add(.chase);
        st.quests.finish(.line);
        try write(s, .reversal, @intFromBool(st.flags.rachel));
        try close(s);
    }
    if (st.stage == 4 and st.chase_day < 3) {
        if (try giant.summon(s, st.chase_day + 1)) st.chase_day += 1;
    } else if (st.stage == 0) giant.schedule(s) else try night.roll(s);
}
