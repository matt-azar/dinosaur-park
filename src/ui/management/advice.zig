//! Two advisers share the current park's records. Suggestions prepare the
//! ordinary tools. Only the player's placement commits a construction cost.
const std = @import("std");
const clay = @import("../clay.zig");
const park = @import("park");
const hud = @import("../hud/hud.zig");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
pub const Action = union(enum) { toggle: u64, show: u64 };
pub const Ui = struct {
    expanded: ?u64 = null,
    observed: ?u64 = null,
    pending: ?u64 = null,
};

const Tools = @import("build_tools.zig").Tools;
const Data = @import("../../integration/catalog.zig").Data;
const HZ = @import("../../integration/clock.zig").HZ;
const print = std.fmt.bufPrint;
const Text = []const u8;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const sand = 0xd8c49a;
const madder = 0xa8432f;

const Tip = struct { message: Text, label: Text, action: hud.Action };

fn tip(message: Text, label: Text, action: hud.Action) Tip {
    return .{ .message = message, .label = label, .action = action };
}

fn suggest(data: *const Data, id: Text, message: Text) Tip {
    const tools = Tools.init(data);
    for (tools.choices[0..tools.count], 0..) |idx, i| {
        const b = &data.buildings[idx];
        if (std.mem.eql(u8, b.id, id)) return tip(message, b.name, .{ .advice_action = i });
    }
    return tip("Check the building list for this island.", "Buildings", .build);
}

pub const Survey = struct {
    hq: bool = false,
    hq_ready: bool = false,
    gate: bool = false,
    gate_ready: bool = false,
    hatchery: bool = false,
    lab_ready: bool = false,
    feeder: bool = false,
    viewing: bool = false,
    ranger: bool = false,
    egg: ?u64 = null,
    exhibited: usize = 0,
    hungry: usize = 0,
    thirsty: usize = 0,
    sick: usize = 0,

    pub fn read(world: anytype, data: *const Data) Survey {
        var s: Survey = .{};
        for (world.buildings.rows.items) |row| {
            const b = row.definition(data);
            const ready = row.ready <= world.time.tick;
            if (row.eggs[0]) |egg| s.egg = @min(s.egg orelse egg.due, egg.due);
            if (b.supports(.view)) s.viewing = true;
            switch (b.kind) {
                .hq => {
                    s.hq = true;
                    s.hq_ready = s.hq_ready or ready;
                },
                .entrance => {
                    s.gate = true;
                    s.gate_ready = s.gate_ready or ready;
                },
                .hatchery => {
                    s.hatchery = true;
                    s.lab_ready = s.lab_ready or ready;
                },
                .ranger => s.ranger = true,
                .feeder => if (b.diet == .herbivore) {
                    s.feeder = true;
                },
                else => {},
            }
        }
        if (world.population) |*p| {
            const k = p.herd.kernel;
            for (k.d_live, 0..) |live, i| {
                if (live == 0) continue;
                const d = k.dinoRow(i);
                if (d.has(park.spatial.DEAD)) continue;
                s.exhibited += @intFromBool(@import("../../game/buildings/construction.zig").exhibited(world, i));
                s.hungry += @intFromBool(d.hunger >= 0.8);
                s.thirsty += @intFromBool(d.thirst >= 0.8);
                const h = p.registry.handle(.dinosaur, i) orelse continue;
                const ranger = @import("../../game/staff/dispatch_ranger.zig");
                s.sick += @intFromBool(ranger.recommendCare(world, h, d));
            }
        }
        return s;
    }
};

pub fn dave(world: anytype, s: Survey, topic: u8, buf: []u8) !Tip {
    const books = if (world.economy) |*e| e else return tip("This is a snapshot. Start a new island to build and manage a park.", "Park journal", .journal);
    const data = world.catalog.?.data();
    if (topic == 1) return tip(try print(buf, "We have ${d} in cash and ${d} in debt. Check wages before we expand.", .{ books.cash, books.debt }), "Finances", .{ .key = 'f' });
    if (topic == 2 and world.visits.count() != 0)
        return tip(try print(buf, "We have {d} guests. Follow a party to see what they need next.", .{world.visits.count()}), "Meet guests", .{ .key = 'g' });
    if (books.cash < 0) return tip("We're overdrawn. Check our costs and credit before we build.", "Finances", .{ .key = 'f' });
    if (!s.hq) return suggest(data, "park_hq", "Let's put my office near the landing. Our first headquarters is free.");
    if (!s.hq_ready) return tip("My office is going up. Let's lay out a path to the first exhibit.", "Lay paths", .terrain);
    if (s.exhibited == 0) return tip("We need a dinosaur on exhibit. Fence a pen and keep public paths outside.", "Shape a pen", .terrain);
    if (!s.gate) return suggest(data, "entrance", "We're ready for guests. Face the entrance toward a path to the exhibit.");
    if (!s.gate_ready) return tip("While the entrance goes up, check that the path reaches our exhibit.", "Check paths", .terrain);
    if (!world.buildings.open) return tip("Our gates are closed. Open them when you're ready to welcome guests.", "Open gates", .gate);
    if (!s.viewing) return suggest(data, "viewing_platform", "Give guests a better look. Put a platform by the fence with a clear view.");
    if (world.visits.count() == 0) return tip("The park is open. Check our ticket price while we wait for visitors.", "Ticket prices", .{ .key = 'f' });
    return tip("Follow a family to find long lines and see where a new stand could help.", "Meet guests", .{ .key = 'g' });
}

pub fn paula(world: anytype, s: Survey, topic: u8, buf: []u8) !Tip {
    const data = if (world.catalog) |*catalog| catalog.data() else return tip("Follow an animal and watch its hunger and thirst change as it moves.", "Find animals", .animals);
    if (topic == 2) return tip(try print(buf, "Dinosaurs on exhibit: {d}. Leave gaps in the trees so guests can see in.", .{s.exhibited}), "Edit terrain", .terrain);
    if (s.sick != 0 and !s.ranger) return suggest(data, "ranger_station", "An animal is in poor health. We need a ranger crew and a route into the pen.");
    if (s.sick != 0) return tip("An animal is in poor health. Check our ranger shifts and vehicle access.", "Check staff", .{ .key = 'j' });
    if (s.thirsty != 0) return tip("I see signs of thirst. Check for an open bank the herd can reach.", "Find animals", .animals);
    if (s.hungry != 0) return tip("An animal is hungry. Check its diet and leave room to reach the feeder.", "Find animals", .animals);
    if (topic == 1 and s.exhibited != 0) return tip("Check the herd after feeding. A crowded pen can block a route to water.", "Find animals", .animals);
    if (!s.hatchery) return suggest(data, "hatchery", "We'll need a hatchery for eggs. Save room nearby for a fenced pen.");
    if (!s.lab_ready) return tip("While we build, fence a pen with open ground and water for the hatchling.", "Build a pen", .terrain);
    if (s.egg) |due| return tip(try print(buf, "Our next egg is due in {d} game seconds. Keep the release site clear.", .{(due -| world.time.tick + HZ - 1) / HZ}), "Park journal", .journal);
    if (!s.feeder and s.exhibited == 0) return suggest(data, "herbivore_feeder", "For a plant eater, place a feeder with one side open inside the pen.");
    const map = &park.world.get().map;
    for (0..map.regionCount()) |i| {
        if (map.isExhibit(@intCast(i))) return tip("Choose a species and mark a clear patch inside a fenced exhibit for release.", "Choose egg", .hatch);
    }
    return tip("Enclose a patch of land with fences. Keep guest paths outside the pen.", "Build a pen", .terrain);
}

fn card(c: anytype, y: f32, id: Text, name: Text, t: Tip) !void {
    try c.picture(32, y, 62, id);
    try c.title(104, y + 2, name, 14, teal);
    try c.paragraph(104, y + 26, 247, t.message, 4);
    try c.button(104, y + 109, 246, 27, t.label, t.action, true);
}

const notices = @import("../../game/simulation/park_log.zig");
const Entry = notices.Entry;
const Body = @import("counsel.zig").Body;
const Canvas = hud.Canvas;
const dim = 0x675b4b;
const gold = 0x8c581c;
const green = 0x27685d;
const intro_menu = std.math.maxInt(u64);
const intro_park = intro_menu - 1;
const Destination = struct { label: Text, action: hud.Action };
fn go(label: Text, action: hud.Action) Destination {
    return .{ .label = label, .action = action };
}
fn same(a: Text, b: Text) bool {
    return std.mem.eql(u8, a, b);
}

fn subject(s: *const Sim, h: @import("../../game/simulation/entities.zig").Handle) ?Destination {
    const pop = if (s.population) |*p| p else return null;
    const e = pop.registry.read(h) orelse return null;
    if (h.kind == .dinosaur) {
        const d = pop.herd.kernel.dinoRow(h.index);
        if (d.has(park.spatial.GONE) or !e.visible) return null;
        // The body stays until it is eaten or cleared. Its card gives the cause.
        if (d.has(park.spatial.DEAD)) return go("Go to the body", .{ .animal = h.index });
        return go("Follow dinosaur", .{ .animal = h.index });
    }
    if (h.kind == .guest) return go("Find guest", .{ .counsel = .{ .show = .{ .kind = .guest, .id = h.index } } });
    if (h.kind == .staff) return go("Find staff member", .{ .counsel = .{ .show = .{ .kind = .staff, .id = h.index } } });
    const map = &park.world.get().map;
    const spot = map.cellOf(e.x, e.z);
    if (spot.x < 0 or spot.z < 0 or spot.x >= map.n or spot.z >= map.n) return null;
    return go("Find vehicle", .{ .counsel = .{ .show = .{ .kind = .cell, .id = @intCast(map.index(spot.x, spot.z)) } } });
}

fn building(s: *const Sim, id: u32) ?Destination {
    if (s.buildings.get(id) == null) return null;
    return go("Show building", .{ .counsel = .{ .show = .{ .kind = .building, .id = id } } });
}
fn fence(id: u32) ?Destination {
    const n: usize = @intCast(park.world.get().map.n);
    const cell = @import("../../game/staff/operation_fence.zig").cell(id, n) orelse return null;
    return go("Show fence", .{ .counsel = .{ .show = .{ .kind = .cell, .id = @intCast(cell) } } });
}
fn destination(s: *const Sim, id: u64) ?Destination {
    if (id == intro_menu) return go("Open menu", .menu);
    if (id == intro_park) return go("Dinosaurs", .dinosaurs);
    const entry = s.events.log.find(id) orelse return null;
    const key = std.math.cast(u32, entry.value);
    switch (entry.kind) {
        .building_started, .completed, .breakdown, .feeder_changed, .relocated, .theft, .theft_prevented, .trip_blocked, .incubating => if (key) |lot| {
            if (building(s, lot)) |show| return show;
        },
        .fence_damaged, .fence_broken => if (key) |edge| return fence(edge),
        .urgent, .emergency, .requested, .dispatched => if (key) |order| {
            if (s.ops.request(order)) |job| {
                if (job.work.subject) |h| if (subject(s, h)) |show| return show;
                if (job.work.task == .mend) return fence(job.work.lot);
                if (job.work.task != .collect and job.work.task != .care and job.work.lot != 0) if (building(s, job.work.lot)) |show| return show;
                if (job.work.cell >= 0) return go("Show incident", .{ .counsel = .{ .show = .{ .kind = .cell, .id = @intCast(job.work.cell) } } });
            }
        },
        else => {},
    }
    // Revalidate a generation at click time. A slot may already have a
    // different patient, employee or hatchling by the time the row opens.
    if (entry.subject) |who| if (subject(s, who)) |show| return show;
    if (s.catalog == null) return null;
    if (s.isReserve()) return switch (entry.kind) {
        .survival_death, .survival_hurt, .survival_respawn => null,
        else => go("Island census", .census),
    };
    return switch (entry.kind) {
        .borrowed, .repaid, .overdrawn, .granted, .sold => go("Finances", .{ .key = 'f' }),
        .park_opened, .park_closed, .day => go("Park & Tickets", .report),
        .fossil_lab_needed => blk: {
            if (@import("../../game/research/research.zig").labs(s) != 0) break :blk go("Paleontology", .paleo);
            const build = suggest(s.catalog.?.data(), "fossil_lab", "");
            break :blk go(build.label, build.action);
        },
        .genome_ready => blk: {
            const data = s.catalog.?.data();
            const index = @import("../../game/dinosaurs/hatch.zig").speciesIndex(data, entry.detail()) catch return null;
            if (s.research) |*r| r.canHatch(data, index) catch break :blk go("Paleontology", .paleo);
            break :blk go("Dinosaurs", .dinosaurs);
        },
        .study_completed => blk: {
            for (s.catalog.?.data().paleo) |row| if (same(row.id, entry.detail()) and row.species != null) break :blk go("Dinosaurs", .dinosaurs);
            break :blk go("Paleontology", .paleo);
        },
        .fossil_decoded, .fossils_found, .dig_started, .dig_returned, .study_started, .genome_complete => go("Paleontology", .paleo),
        .fossils_sold => go("Finances", .{ .key = 'f' }),
        .project_started, .project_completed => go("Engineering", .engineering),
        .nest_moved, .nest_hatched, .nest_laid, .hatched, .hatch_failed, .incubating, .hatchling_ready, .hatchling_released, .animal_fled, .animal_sick, .spay_requested, .sterilized, .wildlife_moved, .wildlife_released => go("Dinosaurs", .dinosaurs),
        .objective => go("Goals", .goals),
        .journal, .removed => if (s.progress.mode == .park) go("Journal", .journal) else null,
        .campaign_ended, .headline, .marketing => go("Marketing", .marketing),
        .litter, .theft, .theft_prevented, .staff_changed, .rescued, .emergency, .requested, .urgent, .expired, .dispatched, .work_done, .contracted, .trip_blocked, .tour_refunded, .breakdown => go("Staff", .{ .key = 'j' }),
        .story => if (same(entry.detail(), "kitchen_rebate")) go("Finances", .{ .key = 'f' }) else if (s.progress.mode == .park) go("Journal", .journal) else null,
        .death => if (entry.subject != null and entry.subject.?.kind == .staff) go("Staff", .{ .key = 'j' }) else if (entry.subject != null and entry.subject.?.kind == .guest) go("Guest Feedback", .feedback) else go("Dinosaurs", .dinosaurs),
        .escorted => go("Guest Feedback", .feedback),
        .rain_shower, .storm_started, .storm_warning, .lightning, .season, .storm_passed => go("Park & Tickets", .report),
        else => null,
    };
}

pub fn click(ui: *hud.Ui, s: *Sim, a: Action) ?hud.Action {
    switch (a) {
        .toggle => |id| {
            if (id != intro_park and id != intro_menu and s.events.log.find(id) == null) return null;
            ui.notice_ui.expanded = if (ui.notice_ui.expanded == id) null else id;
        },
        .show => |id| {
            if (destination(s, id)) |target| return target.action;
            ui.message("That location is no longer available.");
        },
    }
    return null;
}

fn human(detail: Text, buf: []u8) Text {
    var n: usize = 0;
    for (detail) |ch| {
        if (n + 2 >= buf.len) break;
        if (n != 0 and std.ascii.isUpper(ch) and buf[n - 1] != ' ') {
            buf[n] = ' ';
            n += 1;
        }
        buf[n] = if (ch == '_') ' ' else if (n == 0) std.ascii.toUpper(ch) else std.ascii.toLower(ch);
        n += 1;
    }
    return buf[0..n];
}
fn entryName(entry: *const Entry, data: ?*const Data, buf: []u8) Text {
    const detail = entry.detail();
    if (entry.kind == .journal) return detail;
    if (data) |d| switch (entry.kind) {
        .building_started, .completed, .theft, .theft_prevented, .breakdown => if (d.buildingById(detail)) |b| return b.name,
        .animal_fled, .animal_sick, .survival_hurt, .incubating, .hatchling_ready, .hatchling_released, .hatched, .fossil_decoded, .fossils_found, .genome_ready, .genome_complete, .nest_laid, .nest_moved, .nest_hatched, .wildlife_released => if (d.speciesById(detail)) |sp| return sp.name,
        .dig_started, .dig_returned, .fossils_sold => for (d.dig_sites) |row| {
            if (same(row.id, detail)) return row.name;
        },
        .study_started, .study_completed => for (d.paleo) |row| {
            if (same(row.id, detail)) return row.name;
        },
        .project_started, .project_completed => for (d.tech) |row| {
            if (same(row.id, detail)) return row.name;
        },
        .objective => for (d.objectives) |row| {
            if (same(row.id, detail)) return row.text;
        },
        .scenario_won, .scenario_lost => if (std.meta.stringToEnum(@import("../../game/missions/scenario.zig").Id, detail)) |id| {
            if (id != .none) return id.definition().title;
        },
        .campaign_ended, .marketing => {
            for (@import("../../game/economy/marketing.zig").audiences) |row| if (same(@tagName(row.id), detail)) return row.name;
            if (d.buildingById(detail)) |b| return b.name;
            if (d.speciesById(detail)) |sp| return sp.name;
        },
        else => {},
    };
    return human(detail, buf);
}

fn task(id: Text) Text {
    const work = std.meta.stringToEnum(@import("../../game/staff/operation_records.zig").Task, id) orelse return "staff assignment";
    return switch (work) {
        .repair => "building repair",
        .mend => "fence repair",
        .medical => "medical emergency",
        .rescue => "escaped animal",
        .spay => "sterilization",
        .settle => "animal sedation",
        .security => "security incident",
        .shield => "guest protection",
        .collect => "livestock recovery",
        .care => "animal care",
        .assist => "guest assistance",
        .inspect => "inspection",
        .patrol => "patrol",
        .survey => "guest survey",
        .sweep => "cleaning",
        .tend, .mow => "garden maintenance",
    };
}
fn emergency(id: Text) Text {
    const cause = std.meta.stringToEnum(@import("../../game/staff/dispatch_medical.zig").Cause, id) orelse return "A guest needs medical attention.";
    return switch (cause) {
        .faint => "A guest has fainted.",
        .fall => "A guest is injured after a fall.",
        .allergy => "A guest has had an allergic reaction.",
        .asthma => "A guest is struggling to breathe.",
        .heart => "A guest has a heart emergency.",
        .panic => "A guest is having a panic attack.",
        .fright_fall => "A guest fell while fleeing a dinosaur.",
        .mauled => "A dinosaur has seriously injured a guest.",
        .dispatch => "A guest needs an ambulance.",
    };
}
fn headline(id: Text) Text {
    const kind = std.meta.stringToEnum(@import("../../game/economy/marketing.zig").Headline, id) orelse return "Park news";
    return switch (kind) {
        .death => "A guest has died.",
        .mauled => "A dinosaur attacked a guest.",
        .loose_carnivore => "A carnivore is loose.",
        .loose => "A dinosaur has escaped.",
        .giant => "Moby is on the island.",
        .giant_down => "Moby has fallen.",
        .species => "A new species is attracting attention.",
        .attraction => "A new attraction is drawing visitors.",
        .launch => "The launch was a success.",
        .flop => "The launch disappointed visitors.",
    };
}

fn storyNotice(raw: Text, n: i64, buf: []u8) !Text {
    if (same(raw, "kitchen_rebate")) {
        if (n == 0) return "No open restaurant could take today’s livestock.";
        return print(buf, "Meat delivered by helicopter saved the restaurants ${d} on upkeep.", .{n});
    }
    if (same(raw, "incoming")) {
        if (n == 0) return "Moby, the white rex, has appeared on the island.";
        return print(buf, "The Chase, day {d}. Take the helicopter up and use the gun against Moby.", .{n});
    }
    if (same(raw, "harmed")) return "Moby has turned back. He will return at dawn.";
    if (same(raw, "retreat")) return "Moby is returning to the wilds.";
    if (same(raw, "beaten")) return "Moby is still on his feet and heading for the headquarters.";
    if (same(raw, "wrecked")) return "Moby destroyed Park HQ. Rebuild it before reopening.";
    if (same(raw, "down")) return "Moby is down. The old stories say he never stays dead.";
    if (same(raw, "gone")) return "Moby has gone back into the wilds.";
    if (same(raw, "escaped")) return "Moby survived all three mornings. The Chase is over.";
    return "Moby is slowing. Keep the gun on him.";
}

fn deathNotice(entry: *const Entry, buf: []u8) !Text {
    if (entry.subject) |h| switch (h.kind) {
        .staff => return "A staff member died in the helicopter shooting. Compensation was paid. Hire a replacement in Staff.",
        .guest => return if (same(entry.detail(), "helicopter")) "A guest died in the helicopter shooting. Compensation was paid." else "A guest has died. Inspect safety and medical coverage.",
        else => {},
    };
    if (entry.value == 1) return "A dinosaur has died.";
    return print(buf, "{d} dinosaurs have died.", .{entry.value});
}

fn studyNotice(buf: []u8, data: ?*const Data, entry: *const Entry, name: Text) !Text {
    if (data) |d| for (d.paleo) |row| {
        if (!same(row.id, entry.detail())) continue;
        if (row.species) |id| if (d.speciesById(id)) |sp| return print(buf, "{s} complete. You can now hatch {s} eggs.", .{ name, sp.name });
        if (row.site) |id| for (d.dig_sites) |site| {
            if (same(site.id, id)) return print(buf, "{s} complete. Dig teams can now go to {s}.", .{ name, site.name });
        };
        if (row.teams != null and entry.value > 0) return print(buf, "{s} complete. You now have {d} dig teams.", .{ name, entry.value });
    };
    return print(buf, "Study complete. {s}.", .{name});
}

fn projectNotice(buf: []u8, data: ?*const Data, id: Text, name: Text) !Text {
    if (data) |d| for (d.tech) |row| {
        if (!same(row.id, id) or row.unlocks.len == 0) continue;
        var out = std.Io.Writer.fixed(buf);
        try out.print("{s} complete. You can now build ", .{name});
        @import("development.zig").unlockNames(&out, d, row.unlocks) catch break;
        out.writeByte('.') catch break;
        return out.buffered();
    };
    return print(buf, "{s} complete. Check Engineering for new building options.", .{name});
}

// scripts/util/article.gd uses the first sound, including the "yoo" in Utahraptor.
fn article(word: Text) Text {
    const name = std.mem.trim(u8, word, " \t");
    if (name.len == 0) return "A";
    if (std.ascii.startsWithIgnoreCase(name, "uni") or std.ascii.startsWithIgnoreCase(name, "use") or std.ascii.startsWithIgnoreCase(name, "eu")) return "A";
    if (std.ascii.startsWithIgnoreCase(name, "un")) return "An";
    if (std.ascii.toLower(name[0]) == 'u' and name.len > 1 and std.mem.findScalar(u8, "aeiou", std.ascii.toLower(name[1])) == null) return "A";
    return if (std.mem.findScalar(u8, "aeiou", std.ascii.toLower(name[0])) != null) "An" else "A";
}

pub fn entryText(entry: *const Entry, data: ?*const Data, buf: []u8) !Text {
    const n = entry.value;
    const raw = entry.detail();
    var label_buf: [210]u8 = undefined;
    const label = entryName(entry, data, &label_buf);
    return switch (entry.kind) {
        .day => try print(buf, "Day {d} begins.", .{n}),
        .litter => if (same(raw, "hire_cleaners"))
            try print(buf, "Cleaners cannot keep up with {d} guests. Hire more cleaners in Staff.", .{n})
        else if (same(raw, "more_huts"))
            try print(buf, "The cleaning crews are at capacity with {d} guests. Build another Cleaning Hut.", .{n})
        else
            try print(buf, "Bins are overflowing. Build a Cleaning Hut to serve {d} guests.", .{n}),
        .season => if (same(raw, "Wet"))
            (if (n == 2) "The wet season has begun. Grass and leaves grow back fast, and storms come more often and refill the lakes." else if (n == 1) "The wet season has begun. Grass and leaves grow back fast and storms come more often." else "The wet season has begun. Grass grows fast, so there is more mowing, and storms come more often.")
        else
            (if (n == 2) "The dry season has begun. Eaten grass stops growing back, leaves grow back slowly, lakes fall and small ponds can dry up. Storms are rare." else if (n == 1) "The dry season has begun. Eaten grass stops growing back and the rest turns brown, and leaves grow back slowly. Storms are rare." else "The dry season has begun. Eaten grass stops growing back and the rest turns brown. Storms are rare."),
        .building_started => try print(buf, "Construction started on {s}.", .{label}),
        .completed => try print(buf, "{s} is ready.", .{label}),
        .feeder_changed => try print(buf, "Livestock feeder switched {s}.", .{raw}),
        .incubating => try print(buf, "{s} {s} egg is incubating.", .{ article(label), label }),
        .hatched => try print(buf, "{s} {s} has hatched. It is now on the island.", .{ article(label), label }),
        .hatch_failed => try print(buf, "Hatching failed. {s}.", .{label}),
        .hatchling_ready => try print(buf, "{s} {s} has hatched and is ready to release. Choose a site in Dinosaurs.", .{ article(label), label }),
        .hatchling_released, .wildlife_released => if (same(raw, "island")) try print(buf, "{d} animals released across the island.", .{n}) else try print(buf, "{s} was released.", .{label}),
        .nest_laid => try print(buf, "{s} has laid a clutch. Eggs in the nest  {d}.", .{ label, n }),
        .nest_hatched => try print(buf, "A {s} nest has hatched. Young born  {d}.", .{ label, n }),
        .nest_moved => try print(buf, "A {s} nest has been moved.", .{label}),
        .spay_requested => try print(buf, "Sterilization requested. The procedure costs ${d}.", .{n}),
        .sterilized => try print(buf, "A dinosaur has been sterilized. The procedure cost ${d}.", .{n}),
        .wildlife_moved => "An animal was relocated.",
        .animal_fled => try print(buf, "{s} has escaped. Check the enclosure and make sure rangers can reach the animal.", .{label}),
        .animal_sick => if (entry.history_only)
            try print(buf, "{s} is ill. The rangers will treat it.", .{label})
        else
            try print(buf, "{s} is ill. Check ranger staffing and access to the animal.", .{label}),
        .rejected => try print(buf, "Action declined. {s}.", .{label}),
        .park_opened => "The park is open. Guests can now enter.",
        .park_closed => if (raw.len != 0) try print(buf, "The park is closed. {s}.", .{label}) else "The park is closed. Day guests are heading home.",
        .demolished => "A building was removed.",
        .relocated => "A building was moved.",
        .sold => try print(buf, "An animal was sold for ${d}.", .{n}),
        .borrowed => try print(buf, "Borrowed ${d}.", .{n}),
        .repaid => try print(buf, "Repaid ${d}.", .{n}),
        .granted => try print(buf, "Received a grant of ${d}.", .{n}),
        .overdrawn => try print(buf, "Overdrawn by ${d}. Review expenses and loan options in Finances.", .{@abs(n)}),
        .urgent => if (same(raw, "security"))
            (if (entry.history_only) "Security is responding to a disturbance." else "A guest is making a scene. Check security staffing and access.")
        else
            try print(buf, "Staff call    •    {s}. Request {d}.", .{ task(raw), n }),
        .requested => try print(buf, "Help requested    •    {s}. Request {d}.", .{ task(raw), n }),
        .dispatched => try print(buf, "Staff assigned    •    {s}. Request {d}.", .{ task(raw), n }),
        .work_done => try print(buf, "Staff finished the job    •    {s}. Request {d}.", .{ task(raw), n }),
        .expired => if (entry.history_only)
            try print(buf, "The patient was unavailable for ranger visit {d}.", .{n})
        else
            try print(buf, "Call expired    •    {s}. Staff could not finish request {d}. Check staffing and access.", .{ task(raw), n }),
        .staff_changed => try print(buf, "{s} staffing changed. Employees  {d}.", .{ label, n }),
        .theft => try print(buf, "Theft reported at {s}. Check guard coverage nearby.", .{label}),
        .theft_prevented => try print(buf, "A guard prevented a theft at {s}.", .{label}),
        .emergency => try print(buf, "{s} {s}", .{ emergency(raw), if (entry.history_only) @as(Text, "Help is on the way.") else "Check clinic access and available medical crews." }),
        .rescued => if (same(raw, "asleep")) "A ranger has calmed the animal." else if (same(raw, "air")) "A helicopter reached the patient." else "A guest received medical attention.",
        .escorted => try print(buf, "A group needed an escort to the gate. Guests  {d}. Check that paths lead all the way back.", .{n}),
        .story => try storyNotice(raw, n, buf),
        .death => try deathNotice(entry, buf),
        .trip_blocked => if (entry.history_only)
            "Traffic delayed a staff vehicle."
        else
            "A staff route is blocked. Check the paths and roads near the building.",
        .tour_refunded => try print(buf, "An interrupted tour was refunded. Guests received ${d}.", .{n}),
        .rain_shower => "A rain shower is passing over the park.",
        .storm_warning => try print(buf, "A {s}storm is approaching.{s}", .{ if (same(raw, "severe")) @as(Text, "severe ") else "", if (entry.history_only) @as(Text, "") else " Guests will want shelter." }),
        .storm_started => if (same(raw, "severe")) "A severe storm has hit the park! Expect lightning damage to fences." else "A storm has hit the park!",
        .storm_passed => "The storm has passed.",
        .lightning => "Lightning struck the island.",
        .fence_damaged => if (entry.history_only) "A mechanic will patch a damaged fence." else "A fence was damaged. Repair the section or hire a mechanic.",
        .fence_broken => "Fence down. Patch the gap or send a mechanic. Check for escaped animals while the fence is open.",
        .breakdown => if (entry.history_only)
            try print(buf, "{s} has broken down. A mechanic will repair it.", .{label})
        else
            try print(buf, "{s} has broken down. Check that a mechanic can reach it or call a contractor.", .{label}),
        .contracted => if (n == 1) "A contractor repaired a building." else try print(buf, "A contractor repaired {d} buildings.", .{n}),
        .objective => try print(buf, "Goal reached. {s}   •   Reward ${d}", .{ label, n }),
        .dig_started => try print(buf, "An expedition has set out. Destination    {s}.", .{label}),
        .dig_returned => try print(buf, "The expedition returned from {s}. Fossils found    {d}.", .{ label, n }),
        .fossil_lab_needed => "Build a Fossil Lab to extract DNA from your fossils.",
        .fossils_sold => try print(buf, "Duplicate fossils from {s} sold for ${d}.", .{ label, n }),
        .fossils_found => try print(buf, "Fossils found for {s}. Samples    {d}.", .{ label, n }),
        .fossil_decoded => try print(buf, "{s} genome reached {d}%.", .{ label, n }),
        .genome_ready => if (n != 0)
            try print(buf, "The {s} genome is ready for embryology. Start the study in Paleontology.", .{label})
        else
            try print(buf, "{s} can now be hatched. Choose it in Dinosaurs.", .{label}),
        .genome_complete => try print(buf, "The {s} genome is complete.", .{label}),
        .study_started => try print(buf, "Study started. {s}.", .{label}),
        .study_completed => try studyNotice(buf, data, entry, label),
        .project_started => try print(buf, "Engineering started on {s}.", .{label}),
        .project_completed => try projectNotice(buf, data, raw, label),
        .scenario_won => try print(buf, "{s} completed.", .{label}),
        .scenario_lost => try print(buf, "{s} ended before the objective was met.", .{label}),
        .survival_hurt => try print(buf, "A {s} injured you. Health lost    {d:.1}%.", .{ label, @as(f64, @floatFromInt(n)) / 100 }),
        .survival_death => try print(buf, "You died on the island. {s}.", .{label}),
        .survival_respawn => "You have returned to camp.",
        .journal => try print(buf, "New journal entry. {s}", .{label}),
        .removed => "An animal went missing in the night. Read the journal.",
        .campaign_ended => if (n > 0)
            try print(buf, "The campaign for {s} stopped. The park could not pay today's ${d} fee.", .{ label, n })
        else
            try print(buf, "The campaign for {s} ended. Its effect fades within a day.", .{label}),
        .headline => try print(buf, "{s} Reputation {s}{d}.", .{ headline(raw), if (n > 0) @as(Text, "+") else "", n }),
        .marketing => try print(buf, "Marketing changed. {s}.", .{label}),
        else => "There is a new park report.",
    };
}

const Stamp = struct { day: u64, minutes: u64 };
fn when(s: *const Sim, tick: u64) Stamp {
    const sunlight = if (s.catalog) |*cat| @import("../../game/economy/economy.zig").dayTicks(cat.data()) else 480 * HZ;
    const cycle = if (s.catalog != null and s.isReserve()) @import("../../game/survival/reserve.zig").dayTicks(s) else sunlight;
    const at = tick % cycle;
    return .{ .day = 1 + tick / cycle, .minutes = if (at < sunlight) 360 + 960 * at / sunlight else (1320 + 480 * (at - sunlight) / (cycle - sunlight)) % 1440 };
}

fn glyph(c: Canvas, x: f32, y: f32, color: u32, level: notices.Severity) !void {
    if (level == .good) {
        try c.quad(.{ x + 1, y + 8 }, .{ x + 3, y + 6 }, .{ x + 6, y + 10 }, .{ x + 5, y + 12 }, color);
        try c.quad(.{ x + 4, y + 10 }, .{ x + 6, y + 12 }, .{ x + 13, y + 3 }, .{ x + 11, y + 2 }, color);
    } else if (level == .info) {
        try c.box(x, y + 1, 14, 14, 7, color);
        try c.box(x + 6, y + 4, 2, 2, 1, 0xf3e7cb);
        try c.rect(x + 6, y + 7, 2, 5, 0xf3e7cb);
    } else {
        try c.box(x, y + 1, 14, 14, 7, color);
        try c.rect(x + 6, y + 3.5, 2, 5.5, 0xf3e7cb);
        try c.box(x + 6, y + 10.5, 2, 2, 1, 0xf3e7cb);
    }
}
fn notification(b: *Body, s: *const Sim, stamp: Stamp, serial: u64, index: usize, appearance: notices.Style, text: Text, day: *u64, expanded: ?u64) !void {
    const em15 = Canvas.button_size;
    const open = expanded == serial;
    const next = if (open) destination(s, serial) else null;
    const level = appearance.level;
    const color: u32 = if (appearance.minor) 0x554b3f else switch (level) {
        .good => 0x205644,
        .info => ink,
        .warning => 0x6b5139,
        .alert => 0x913523,
    };
    const split: f32 = 146;
    const view = b.w - split - 6;
    var buf: [1200]u8 = undefined;
    const shown = if (!open and std.mem.find(u8, text, ". ") != null) try print(&buf, "{s}  ...", .{text[0 .. std.mem.find(u8, text, ". ").? + 1]}) else text;
    var measure = Body{};
    try measure.paragraph(split, view, shown, em15, 25, color);
    const height = @max(26, measure.y + 1);
    const new_day = day.* != stamp.day;
    day.* = stamp.day;
    if (b.c) |c| {
        const top = @max(b.y, b.lo);
        const bottom = @min(b.y + height, b.hi);
        if (top < bottom) {
            const hot = c.area(b.x, top, b.w, bottom - top, .{ .notice_action = .{ .toggle = serial } });
            if (hot or open) {
                try c.shade(b.x, top, b.w, bottom - top, 4, 0xc68a2e, 0.18);
            } else if (index % 2 == 0) try c.shade(b.x, top, b.w, bottom - top, 4, ink, 0.05);
            if (level == .warning or level == .alert) try c.rect(b.x + 3, top + 2, 3, @max(0, bottom - top - 4), color);
            const mid = b.y + height / 2;
            if (b.visible(mid - 9, 18)) {
                var date: [65]u8 = undefined;
                const clock = if (new_day) try print(&date, "Day {d}  {d:0>2}:{d:0>2}", .{ stamp.day, stamp.minutes / 60, stamp.minutes % 60 }) else try print(&date, "{d:0>2}:{d:0>2}", .{ stamp.minutes / 60, stamp.minutes % 60 });
                try glyph(c, b.x + 12, mid - 8, if (level == .info) 0x554b3f else color, level);
                try c.line(b.x + 42, mid + 5 - em15, split - 48, clock, em15, 0x554b3f);
            }
            var words = b.*;
            words.y += 2;
            try words.paragraph(split, view, shown, em15, 25, color);
        }
    }
    b.y += height + 1;
    if (next) |dest| {
        if (b.visible(b.y, 30)) try b.c.?.button(b.x + split, b.y, @min(175, view), 30, dest.label, .{ .notice_action = .{ .show = serial } }, false);
        b.y += 34;
    }
}

fn stream(b: *Body, s: *const Sim, expanded: ?u64) !void {
    const log = &s.events.log;
    var day: u64 = 0;
    var index: usize = 0;
    var message_buf: [1024]u8 = undefined;
    const data = if (s.catalog) |*cat| cat.data() else null;
    for (0..log.count()) |i| {
        const serial = log.total - i;
        const entry = log.find(serial).?;
        const text = try entryText(entry, data, &message_buf);
        const appearance = entry.display();
        try notification(b, s, when(s, entry.tick), serial, index, appearance, text, &day, expanded);
        index += 1;
    }
    if (data != null and !s.isReserve() and s.scenario.id == .none and index < notices.capacity) {
        try notification(b, s, when(s, 0), intro_menu, index, .{}, "Esc or the menu button (top left) saves, loads and changes settings. The Controls tab lists every key.", &day, expanded);
        index += 1;
        if (index < notices.capacity) try notification(b, s, when(s, 0), intro_park, index, .{ .level = .good }, "Welcome! Fence an enclosure, then hatch your first dinosaurs in the Dinosaurs window.", &day, expanded);
    } else if (index == 0) return b.text("Nothing has been reported yet.", 0x554b3f);
    b.y += 6;
    try b.paragraph(0, b.w, "Newest first. Dimmed messages need no action. Click a row to read it in full.", Canvas.em(13), 20, 0x554b3f);
}
fn journal(c: Canvas, s: *Sim) !void {
    const width = @min(576, @max(326, c.width - c.inset - 32));
    const expanded = c.ui.notice_ui.expanded;
    var measure = Body{ .w = width - 28 };
    try stream(&measure, s, expanded);
    const height = @min(490, @max(110, c.height - 132), measure.y + 50);
    try @import("guests.zig").frame(c, 16, 64, width, height, "Notifications");
    var body = try Body.scroll(c, 24, 106, width - 16, height - 50, measure.y);
    try stream(&body, s, expanded);
}

pub fn draw(c: anytype, world: anytype) !void {
    const news = c.ui.panel == .journal or c.ui.panel == .notices;
    if (news) return journal(c, world);
    try c.plate(16, 90, 354, 384);
    var top: [2]clay.Rect = undefined;
    clay.row(.{ .x = 34, .y = 103, .w = 318, .h = 30 }, 6, &.{ 0, 68 }, &top);
    try c.title(top[0].x, top[0].y + 5, switch (c.ui.panel) {
        .journal => "Park journal",
        .notices => "Notifications",
        .paleo => "Paleontology",
        else => "Manager",
    }, 19, teal);
    try c.control(top[1], "Close", .close, false);
    try c.rect(34, 140, 317, 1, sand);
    const topic = c.ui.topic;
    var tabs: [3]clay.Rect = undefined;
    clay.row(.{ .x = 34, .y = 150, .w = 318, .h = 28 }, 5, &.{ 0, -114, 0 }, &tabs);
    for ([_]Text{ "Next steps", "Money & care", "Visitors" }, 0..) |name, i| {
        const index: u8 = @intCast(i);
        try c.control(tabs[i], name, .{ .topic = index }, topic == index);
    }
    const survey = if (world.catalog) |*cat| Survey.read(world, cat.data()) else Survey{};
    var buf: [200]u8 = undefined;
    const paleo = c.ui.panel == .paleo;
    for ([_]f32{ 184, 331 }, [_]bool{ paleo, !paleo }) |y, show_paula| {
        if (show_paula) {
            try card(c, y, "paula", "Paula • Paleontologist", try paula(world, survey, topic, &buf));
        } else try card(c, y, "dave", "Dave • Manager", try dave(world, survey, topic, &buf));
    }
    try c.rect(34, 325, 317, 1, sand);
}

fn present(s: *const Sim, entry: *const Entry) bool {
    if (entry.display().minor) return false;
    // The result dialog already names the outcome and offers the next
    // action. Keep its history entry without repeating it over the title.
    if ((entry.kind == .scenario_won or entry.kind == .scenario_lost) and
        (s.scenario.status == .won or s.scenario.status == .lost)) return false;
    if (entry.kind == .death and (entry.subject == null or entry.subject.?.kind == .dinosaur) and s.isReserve()) return false;
    if (entry.kind == .litter) return @import("../../game/staff/overflow.zig").relevant(s, entry.detail());
    if (entry.kind == .animal_sick) return @import("../../game/staff/dispatch_ranger.zig").needsAttention(s, entry.subject orelse return false);
    // A modal dialog can hide the feed long enough for crews to arrive.
    // Keep the history, but do not ask the player to rescue a resolved case.
    if (entry.kind == .emergency or entry.kind == .urgent) {
        const id = std.math.cast(u32, entry.value) orelse return false;
        const call = s.ops.request(id) orelse return false;
        if (call.worker != null or call.helped) return false;
        if (call.work.task == .medical) {
            if (s.ops.cases.get(id)) |case| if (case.visit.clinic != 0) return false;
        } else if (call.work.task == .security and @import("../../game/staff/staff_security.zig").responder(s, call.work.lot) != null) return false;
    }
    return true;
}

fn post(ui: *hud.Ui, s: *const Sim, entry: *const Entry) void {
    var buf: [1024]u8 = undefined;
    const data = if (s.catalog) |*cat| cat.data() else null;
    ui.news.post(entryText(entry, data, &buf) catch return, entry.display().level);
    if (entry.kind == .animal_sick) ui.news.lines[ui.news.lines.len - 1].patient = entry.subject;
}

/// Start at the end of loaded history. Defer new messages behind modal
/// dialogs, then deliver the whole unread batch to the park HUD. Only
/// single-line displays need to choose one alert behind a click response.
pub fn notify(ui: *hud.Ui, s: *const Sim) void {
    for (&ui.news.lines) |*line| {
        const patient = line.patient orelse continue;
        if (line.life > 0 and !@import("../../game/staff/dispatch_ranger.zig").needsAttention(s, patient)) line.life = 0;
    }
    const log = &s.events.log;
    const state = &ui.notice_ui;
    const before = state.observed orelse log.total;
    state.observed = log.total;
    if (before > log.total or ui.at_title or ui.panel == .notices or (ui.panel == .journal and s.progress.mode != .park)) {
        state.pending = null;
        return;
    }
    const feed = ui.usesFeed(s);
    if (feed) {
        if (!ui.feedVisible(s)) {
            state.observed = before;
            return;
        }
        // A pending flash can outlive the return from the office to the park.
        if (state.pending) |prior| {
            if (prior > log.read_at) if (log.find(prior)) |entry| if (present(s, entry)) post(ui, s, entry);
            state.pending = null;
        }
    }
    const oldest = @max(before, log.total - log.count(), log.read_at);
    var i = oldest;
    while (i < log.total) {
        i += 1;
        const entry = log.find(i).?;
        const appearance = entry.display();
        if (!present(s, entry)) continue;
        if (feed) {
            post(ui, s, entry);
            continue;
        }
        if (state.pending) |prior| if (log.find(prior)) |older| {
            if (@backingInt(older.display().level) > @backingInt(appearance.level)) continue;
        };
        state.pending = i;
    }
    if (ui.remaining > 0 or ui.menu != null or s.story.talk != null) return;
    const serial = state.pending orelse return;
    state.pending = null;
    if (serial <= log.read_at) return;
    const entry = log.find(serial) orelse return;
    if (!present(s, entry)) return;
    var buf: [1024]u8 = undefined;
    const data = if (s.catalog) |*cat| cat.data() else null;
    const full = entryText(entry, data, &buf) catch return;
    const text = if (std.mem.find(u8, full, ". ")) |end| full[0 .. end + 1] else full;
    if (text.len <= ui.notice.len) ui.message(text) else {
        var n = ui.notice.len - 3;
        while (n > 0 and !std.unicode.utf8ValidateSlice(text[0..n])) n -= 1;
        var short: [128]u8 = undefined;
        ui.message(print(&short, "{s}...", .{text[0..n]}) catch return);
    }
}

test "park notices keep location numbers out of alerts and history" {
    const t = std.testing;
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    var log = notices.Log{};
    var buf: [1024]u8 = undefined;
    const Case = struct { @FieldType(Entry, "kind"), Text, Text };
    for ([_]Case{
        .{ .building_started, "park_hq", "Park Headquarters" },
        .{ .completed, "park_hq", "Park Headquarters" },
        .{ .feeder_changed, "off", "off" },
        .{ .incubating, "deinonychus", "A Deinonychus egg is incubating." },
        .{ .incubating, "edmontosaurus", "An Edmontosaurus egg is incubating." },
        .{ .hatchling_ready, "ankylosaurus", "An Ankylosaurus has hatched" },
        .{ .hatchling_ready, "tyrannosaurus", "A Tyrannosaurus has hatched" },
        .{ .theft, "park_hq", "Park Headquarters" },
        .{ .theft_prevented, "park_hq", "Park Headquarters" },
        .{ .breakdown, "park_hq", "Park Headquarters" },
        .{ .trip_blocked, "path", "staff" },
        .{ .demolished, "", "removed" },
        .{ .relocated, "", "moved" },
    }) |case| {
        for ([_]bool{ false, true }) |quiet| {
            log.record(.{ .kind = case[0], .tick = 0, .value = 8493, .detail = case[1], .history_only = quiet });
            const entry = log.find(log.total).?;
            const message = try entryText(entry, catalog.data(), &buf);
            try t.expect(std.mem.find(u8, message, case[2]) != null);
            try t.expect(std.mem.find(u8, message, "8493") == null);
            try t.expectEqual(8493, entry.value);
        }
    }
}

test "genome milestone points to embryology until the species can hatch" {
    const t = std.testing;
    const research = @import("../../game/research/research.zig");
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    try @import("../../game/simulation/command.zig").load(&s, @import("content").file("examples/research.json"));
    while (s.time.tick < 61) try s.step();
    try t.expectEqual(1, research.labs(&s));
    const data = s.catalog.?.data();
    const species = try @import("../../game/dinosaurs/hatch.zig").speciesIndex(data, "deinonychus");
    const record = &s.research.?.r;
    const sp = &record.species[species];
    sp.genome = data.settings.hatch_genome - 0.01;
    sp.fossils = 1;
    record.lab_progress = 0.9999999;
    try research.advance(&s);
    try t.expectError(error.EmbryologyRequired, s.research.?.canHatch(data, species));
    const log = &s.events.log;
    const id = log.total;
    const notice = log.find(id).?;
    try t.expectEqual(.genome_ready, notice.kind);
    try t.expectEqualStrings("Paleontology", destination(&s, id).?.label);
    var buf: [1024]u8 = undefined;
    try t.expect(std.mem.find(u8, try entryText(notice, data, &buf), "embryology") != null);
    for (data.paleo, record.studied) |study, *done| {
        if (same(study.species orelse continue, "deinonychus")) done.* = true;
    }
    try s.research.?.canHatch(data, species);
    try t.expectEqualStrings("Dinosaurs", destination(&s, id).?.label);
}

test "covered medical incidents and automatic work stay in history, untreated cases reach the feed" {
    const t = std.testing;
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    try @import("../../game/simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1200) try s.step();
    s.visits.stats.credit = 100;
    try @import("../../game/visitors/visitor_people.zig").arrivals(&s);
    var ui = hud.Ui{};
    const log = &s.events.log;
    log.clear();
    notify(&ui, &s);
    const parties = s.visits.parties.items;
    const ops = @import("../../game/staff/operations.zig");
    try t.expect(try ops.emergency(&s, parties[0].leader(), .heart));
    notify(&ui, &s);
    try t.expectEqual(0, ui.news.lines[6].life);
    try s.step();
    notify(&ui, &s);
    try t.expect(s.ops.orders.items[0].worker != null);
    try t.expectEqual(0, ui.news.lines[6].life);
    try t.expect(log.count() > 0);
    try t.expectEqual(0, log.unread);
    try t.expect(try ops.emergency(&s, s.visits.parties.items[1].leader(), .heart));
    try s.step();
    notify(&ui, &s);
    try t.expect(s.ops.orders.items[1].worker == null);
    try t.expectEqual(1, log.unread);
    try t.expect(ui.news.lines[5].life == 0 and ui.news.lines[6].level == .alert);
    ui.news.advance(11);
    s.events.emit(.{ .tick = s.time.tick, .kind = .urgent, .detail = "care" });
    s.events.emit(.{ .tick = s.time.tick, .kind = .headline, .detail = "loose", .value = -2 });
    notify(&ui, &s);
    try t.expectEqual(0, ui.news.lines[6].life);
    s.events.emit(.{ .tick = s.time.tick, .kind = .fence_broken, .detail = "x" });
    notify(&ui, &s);
    try t.expect(ui.news.lines[6].level == .alert and ui.news.lines[6].life > 0);
    ui.news.advance(11);

    // Births are listed without a pop-up or an unread mark, in every mode.
    const unread = log.unread;
    const mode = s.progress.mode;
    for ([_]@TypeOf(mode){ .park, .reserve }) |each| {
        s.progress.mode = each;
        for ([_]@FieldType(Entry, "kind"){ .nest_hatched, .hatched, .hatchling_ready }) |kind| {
            const listed = log.total;
            s.events.emit(.{ .tick = s.time.tick, .kind = kind, .value = 2, .detail = "edmontosaurus" });
            notify(&ui, &s);
            try t.expectEqual(listed + 1, log.total);
            try t.expectEqual(0, ui.news.lines[6].life);
        }
    }
    try t.expectEqual(unread, log.unread);
    s.progress.mode = mode;

    const dispatch = @import("../../game/staff/dispatch.zig");
    const venue = s.buildings.get(12).?;
    dispatch.breakdown(&s, venue);
    notify(&ui, &s);
    try t.expect(log.find(log.total).?.history_only);
    try t.expectEqual(0, ui.news.lines[6].life);
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 0 } });
    dispatch.breakdown(&s, venue);
    notify(&ui, &s);
    try t.expect(!log.find(log.total).?.history_only);
    try t.expect(ui.news.lines[6].level == .warning and ui.news.lines[6].life > 0);
    const show = destination(&s, log.total).?.action.counsel.show;
    try t.expectEqual(.building, show.kind);
    try t.expectEqual(venue.id, show.id);

    ui.news.advance(11);
    log.read();
    s.progress.mode = .reserve;
    const activity = @import("../../game/simulation/command.zig").activity;
    activity(&s, 0, .{ .deaths = 1 });
    try t.expectEqual(0, log.unread);
    notify(&ui, &s);
    try t.expectEqual(0, ui.news.lines[6].life);
    s.progress.mode = .park;
    activity(&s, 0, .{ .deaths = 1 });
    try t.expectEqual(1, log.unread);
    notify(&ui, &s);
    try t.expect(ui.news.lines[6].level == .alert and ui.news.lines[6].life > 0);
}

test "a dinosaur death notice offers a button to the body while it lasts" {
    const t = std.testing;
    var p = try @import("../../game/dinosaurs/life_test.zig").Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const pop = &s.population.?;
    const victim = try @import("../../game/dinosaurs/hatch.zig").founder(pop, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 60, .z = 42 }, false);
    const d = pop.herd.kernel.dinoRow(victim.index);
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | park.spatial.DEAD);
    d.health = 0;
    const log = &s.events.log;
    log.clear();
    s.progress.mode = .park;
    @import("../../game/simulation/command.zig").activity(s, 0, .{ .deaths = 1, .last_dead = victim.index + 1 });
    // A day line can follow the death on the same tick. Find the notice.
    var id = log.total;
    while (log.find(id).?.kind != .death) id -= 1;
    const entry = log.find(id).?;
    try t.expect(entry.subject.?.eql(victim));
    var buf: [128]u8 = undefined;
    try t.expectEqualStrings("A dinosaur has died.", try entryText(entry, s.catalog.?.data(), &buf));
    const target = destination(s, id).?;
    try t.expectEqualStrings("Go to the body", target.label);
    try t.expectEqual(victim.index, target.action.animal);
    // Once the body is gone the notice falls back to the Dinosaurs window.
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | park.spatial.GONE);
    try t.expectEqualStrings("Dinosaurs", destination(s, id).?.label);
}

test "a changed adviser quote cannot charge the park" {
    const t = std.testing;
    const counsel = @import("counsel.zig");
    const advice = @import("../../game/advisers/advisers.zig");
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    try @import("../../game/simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    try s.flush();
    const lot = &s.buildings.rows.items[s.buildings.index(6).?];
    lot.broken = true;
    // A staffed workshop can handle this even before its next dispatch.
    for (advice.list(&s, .dave).items()) |item| try t.expect(item.action != .repair);
    try s.submit(.{ .staff = .{ .role = .maintenance, .count = 0 } });
    const cards = advice.list(&s, .dave);
    const original = for (cards.items()) |*item| {
        if (item.issue == .repairs and item.target.id == lot.id) break counsel.Offer.from(item);
    } else return error.NoOffer;
    var ui = counsel.Ui{};
    const balance = s.economy.?.cash;
    var stale = original;
    stale.cost -= 1;
    try t.expectError(error.QuoteChanged, counsel.click(&ui, &s, .{ .accept = stale }));
    stale = original;
    stale.action = .close;
    try t.expectError(error.QuoteChanged, counsel.click(&ui, &s, .{ .accept = stale }));
    try t.expectEqual(balance, s.economy.?.cash);
    try t.expect(lot.broken);
    _ = try counsel.click(&ui, &s, .{ .accept = original });
    try t.expectEqual(balance - original.cost, s.economy.?.cash);
}

fn inColumn(s: *Sim, x: i64) bool {
    const p = &s.population.?;
    for (0..p.registry.slots(.dinosaur)) |i| {
        const h = p.registry.handle(.dinosaur, i) orelse continue;
        const e = p.registry.get(h).?;
        if (park.world.get().map.cellOf(e.x, e.z).x == x) return true;
    }
    return false;
}

test "rangers enter a wooded exhibit and handle illness without a page or a second call from Dave" {
    const t = std.testing;
    const wildlife = @import("../../game/wildlife/wildlife.zig");
    const ranger = @import("../../game/staff/dispatch_ranger.zig");
    const walk = @import("../../game/staff/staff_walk.zig");
    const advice = @import("../../game/advisers/advisers.zig");
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    try @import("../../game/simulation/command.zig").load(&s, @import("content").file("examples/operations.json"));
    while (s.time.tick < 1100) try s.step();
    const m = &park.world.get().map;
    // Planting under an animal would hold up every edit after it.
    while (s.time.tick < 1600 and inColumn(&s, 74)) try s.step();
    const trees = try t.allocator.dupe(u8, m.tree);
    defer t.allocator.free(trees);
    for (30..48) |z| trees[z * 128 + 74] = park.map.TREE_GIANT;
    try t.expect(m.setTrees(trees));
    const h = s.population.?.registry.handle(.dinosaur, 0).?;
    const route = @import("../../game/vehicles/vehicle_route.zig");
    const driver = for (s.ops.actors.items) |*crew| {
        if (crew.duty.post.role == .ranger) break crew.duty.person;
    } else return error.MissingRanger;
    const patient = walk.cell(m, s.population.?.registry.get(h).?);
    try t.expect(route.careAccess(&s, s.ops.find(driver).?, patient));
    try s.submit(.{ .edit = &.{.{ .tool = .ungate, .x = 79, .z = 43, .axis = .z, .length = 2 }} });
    try t.expect(!route.careAccess(&s, s.ops.find(driver).?, patient));
    // A paused Manager redraw must reuse the failure. A second search
    // would move the first answer into slot two.
    for (0..60) |_| try t.expect(!route.careAccess(&s, s.ops.find(driver).?, patient));
    try t.expect(s.ops.find(driver).?.care_routes[2] == null);
    try s.submit(.{ .edit = &.{.{ .tool = .gate, .x = 79, .z = 43, .axis = .z, .length = 2 }} });
    try t.expect(route.careAccess(&s, s.ops.find(driver).?, patient));
    const log = &s.events.log;
    log.clear();
    var ui = hud.Ui{};
    notify(&ui, &s);
    wildlife.startIllness(&s, h);
    notify(&ui, &s);
    try t.expect(log.find(1).?.history_only);
    try t.expectEqual(0, log.unread);
    try t.expectEqual(0, ui.news.lines[6].life);
    const cards = advice.list(&s, .dave);
    for (cards.items()) |item| try t.expect(item.issue != .illness);
    const animal = s.population.?.registry.get(h).?;
    const exhibit = ranger.exhibit(walk.cell(m, animal)) orelse return error.MissingExhibit;
    const plan = &s.population.?.herd.plans[h.index];
    try t.expect(!ranger.canTreatFrom(&s, .{ .dinosaur = h }, @intCast(m.index(79, 44)), false));
    plan.wild.foray = plan.home;
    try t.expect(!ranger.careReady(&s, .{ .dinosaur = h }));
    try t.expect(ranger.targetCell(&s, .{ .task = .care, .subject = h }) == null);
    plan.wild.foray = -1;
    var entered = false;
    while (s.time.tick < 2600 and s.ops.stats.care == 0) {
        try s.step();
        for (s.ops.actors.items) |*a| {
            if (a.duty.job.task != .care or a.duty.phase != .working) continue;
            const jeep = s.population.?.registry.get(a.duty.person).?;
            try t.expectEqual(exhibit, ranger.exhibit(walk.cell(m, jeep)).?);
            if (@abs(jeep.x - s.population.?.registry.get(h).?.x) > 9) {
                entered = true;
                try t.expect(ranger.canTreatFrom(&s, .{ .dinosaur = h }, walk.cell(m, jeep), false));
                const job = @import("../../game/vehicles/vehicle_jobs.zig").pick(&s, a);
                try t.expectEqual(.care, job.order.task);
                try t.expect(job.order.subject.?.eql(h));
            }
        }
    }
    try t.expect(entered);
    try t.expectEqual(1, s.ops.stats.care);
    try s.submit(.{ .edit = &.{.{ .tool = .ungate, .x = 79, .z = 43, .axis = .z, .length = 2 }} });
    notify(&ui, &s);
    ui.news.advance(11);
    log.read();
    wildlife.startIllness(&s, h);
    notify(&ui, &s);
    try t.expectEqual(1, log.unread);
    try t.expect(ui.news.lines[6].life > 0);
    try s.submit(.{ .edit = &.{.{ .tool = .gate, .x = 79, .z = 43, .axis = .z, .length = 2 }} });
    notify(&ui, &s);
    try t.expectEqual(0, ui.news.lines[6].life);
}
