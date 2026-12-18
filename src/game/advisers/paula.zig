//! Paula's replies use the park's own research table, inventory and egg slots.
//! Digs have a distribution of finds. A quote is never a promise of DNA.
const std = @import("std");
const Sim = @import("../simulation/simulation.zig").Simulation;
const research = @import("../research/research.zig");
const rules = @import("content").rules;
const advice = @import("advisers.zig");
const Analysis = @import("questions.zig").Analysis;
const Exchange = advice.Exchange;
const Text = []const u8;
const eq = std.mem.eql;
const HZ = @import("../../integration/clock.zig").HZ;
const buildings = @import("../buildings/building_records.zig");
const survey = @import("adviser_review.zig");

fn report(s: *const Sim, e: *Exchange, sp: ?usize) void {
    const data = s.catalog.?.data();
    var ready: u64 = 0;
    var running: u32 = 0;
    var spare: u32 = 0;
    var next: u64 = std.math.maxInt(u64);
    var kind: usize = 0;
    for (s.buildings.waiting, 0..) |n, i| if (sp == null or sp == i) {
        ready +|= n;
    };
    for (s.buildings.rows.items) |lot| {
        if (lot.definition(data).kind != .hatchery or lot.ready > s.time.tick) continue;
        if (e.target.kind == .none) e.target = .{ .kind = .building, .id = lot.id };
        for (lot.eggs) |slot| {
            const egg = slot orelse {
                spare += 1;
                continue;
            };
            if (sp != null and egg.species != sp) continue;
            running += 1;
            if (egg.due < next) {
                kind = egg.species;
                next = egg.due;
                e.target = .{ .kind = .building, .id = lot.id };
            }
        }
    }
    e.panel = .dinosaurs;
    if (sp) |i| e.add("{s} has ", .{data.species[i].name}) else e.add("We have ", .{});
    e.add("{d} egg{s} incubating and {d} hatchling{s} waiting for release. ", .{ running, if (running == 1) @as(Text, "") else "s", ready, if (ready == 1) @as(Text, "") else "s" });
    if (spare == 1) e.add("1 incubator is free.", .{}) else e.add("{d} incubators are free.", .{spare});
    if (running > 0) e.add(" The next {s} is due in about {d} game seconds.", .{ data.species[kind].name, (next - s.time.tick + HZ - 1) / HZ });
    if (ready > 0 or running > 0) e.add(" Choose Release in Dinosaurs and pick dry land inside a fenced pen with drinking water.", .{});
}

fn starter(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    const data = s.catalog.?.data();
    const first = &data.species[0];
    const science = a.any("fossils fossil survey research discover unlock dig dna genome expedition digs sites species");
    if (science) {
        e.add("In Paleontology, send a dig team for fossils. Survey a site to open it. A Fossil Lab decodes finds automatically. At {d:.0}% DNA, study that species' embryology, then hatch it in Dinosaurs. We already know how to hatch {s}.", .{ 100 * data.settings.hatch_genome, first.name });
        return;
    }
    const existing = survey.building(s, "hatchery");
    const idx = buildings.typeIndex(data, "hatchery") catch return;
    for (s.buildings.waiting) |n| if (n > 0) return report(s, e, null);
    for (s.buildings.rows.items) |lot| if (lot.eggs[0] != null) return report(s, e, null);
    e.panel = .dinosaurs;
    e.add("Start with {s}. We have its whole genome. ", .{first.name});
    if (existing) |lot| {
        e.target = .{ .kind = .building, .id = lot.id };
        if (lot.ready > s.time.tick) e.add("The Hatchery is still under construction. ", .{});
    } else e.add("Build a Hatchery for ${d}. ", .{@import("../economy/economy.zig").buildCost(data, &s.buildings, idx)});
    e.add("Each Hatchery holds {d} eggs. In Dinosaurs choose Hatch for ${d}. After about {d:.0} game seconds, choose Release and pick dry ground inside a fenced pen with a pond, grass and trees. A Fossil Lab helps unlock other species.", .{ rules.eggs_per_hatchery, first.cost, data.settings.incubation });
    e.include(.species, first.id, 1);
}

fn firstSteps(s: *const Sim, e: *Exchange) void {
    const data = s.catalog.?.data();
    const state = &s.research.?.r;
    var complete: u32 = 0;
    var queued: u64 = 0;
    for (state.species) |sp| {
        complete += @intFromBool(sp.genome >= data.settings.hatch_genome);
        queued += sp.fossils;
    }
    const n = research.labs(s);
    e.add("{d} of {d} species have at least {d:.0}% DNA. There are {d} fossils waiting and {d} working labs. ", .{ complete, data.species.len, data.settings.hatch_genome * 100, queued, n });
    if (state.study) |job| {
        const speed = research.studyRate(n);
        if (n == 0) e.add("{s} is paused. Build a Fossil Lab to finish it.", .{data.paleo[job.index].name}) else e.add("{s} has about {d:.0} game seconds left.", .{ data.paleo[job.index].name, job.left / speed });
    } else if (n == 0) e.add("A Fossil Lab decodes fossils and runs a study at the same time. ", .{}) else e.add("The study slot is free. Each extra lab through the fifth adds 25% speed. ", .{});
    for (state.projects) |maybe| if (maybe) |job| {
        e.add(" Engineering is developing {s}, with {d:.0} game seconds left.", .{ data.tech[job.index].name, job.left });
    };
    if (n == 0 or state.study == null) {
        const cards = advice.list(s, .paula);
        for (cards.items()) |*item| if (item.issue == .study or item.issue == .expedition or item.issue == .lab) {
            e.advice = item.id();
            e.answer.add(item.line.text());
            break;
        };
    }
}

fn required(e: *Exchange, rows: anytype, done: []const bool, i: usize) void {
    for (rows[i].needs) |id| {
        for (rows, done) |row, ended| {
            if (ended or !eq(u8, row.id, id)) continue;
            e.add(" Complete {s} first.", .{row.name});
        }
    }
}

fn study(s: *const Sim, e: *Exchange, id: Text) bool {
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    for (data.paleo, 0..) |p, i| {
        if (!eq(u8, id, p.id)) continue;
        const rate = research.studyRate(research.labs(s));
        e.add("{s} costs ${d} and takes about {d:.0} park hours{s}. {s}", .{ p.name, p.cost, 16 * p.days / @max(1, rate), if (rate == 0) @as(Text, " with one lab") else "", p.desc });
        if (r.studied[i]) {
            e.add(" That study is complete.", .{});
            return true;
        }
        required(e, data.paleo, r.studied, i);
        if (p.species) |key| {
            const j = @import("../dinosaurs/hatch.zig").speciesIndex(data, key) catch continue;
            if (r.species[j].genome < data.settings.hatch_genome) e.add(" We need {d:.0}% DNA and have {d:.0}%.", .{ 100 * data.settings.hatch_genome, 100 * r.species[j].genome });
        }
        if (p.teams) |n| e.add(" It adds {d} dig team.", .{n});
        if (r.study) |job| e.add(" {s} occupies our single study slot.", .{data.paleo[job.index].name});
        if (research.labs(s) == 0) e.add(" Build a Fossil Lab to run studies.", .{});
        if (research.quote(s, .study, id)) |_| e.add(" We can start now.", .{}) else |_| {}
        return true;
    }
    return false;
}

fn project(s: *const Sim, e: *Exchange, tech: ?Text, building: ?Text) void {
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    e.role = .dave;
    e.panel = .research;
    for (data.tech, 0..) |t, i| {
        if (tech) |id| {
            if (!eq(u8, id, t.id)) continue;
        } else if (building) |id| {
            for (t.unlocks) |key| {
                if (eq(u8, key, id)) break;
            } else continue;
            e.add("For the {s}, ", .{if (data.buildingById(id)) |b| b.name else id});
        } else continue;
        if (r.unlocked[i]) {
            e.add("{s} is complete. {s}", .{ t.name, t.desc });
            return;
        }
        e.add("develop {s} in Engineering for ${d}. It takes {d:.2} days. {s}", .{ t.name, t.cost, t.days, t.desc });
        required(e, data.tech, r.unlocked, i);
        for (r.projects, 0..) |maybe, j| if (maybe) |job| {
            if (job.index == i) {
                e.add(" It's already in progress. {d:.0} game seconds remain.", .{job.left});
                if (j == 1 and !research.workshop(s)) e.add(" Replace the R&D Workshop to resume it.", .{});
                return;
            }
        };
        if (research.quote(s, .project, t.id)) |_| e.add(" We can start now.", .{}) else |err| switch (err) {
            error.NoProjectSlot => e.add(" Both project slots are occupied or the R&D Workshop is missing.", .{}),
            else => {},
        }
        return;
    }
    if (building) |id| if (data.buildingById(id)) |b| {
        e.add("The {s} needs no engineering project. It costs ${d}.", .{ b.name, b.cost });
        return;
    };
    e.add("Choose an Engineering project to unlock buildings. A second project can run while an R&D Workshop is active. Which building are you after?", .{});
}

fn where(s: *const Sim, e: *Exchange, key: Text) void {
    const data = s.catalog.?.data();
    const state = &s.research.?.r;
    var count: u8 = 0;
    for (data.dig_sites) |site| {
        var sum: u32 = 0;
        var weight: u32 = 0;
        for (site.species) |find| {
            sum += find.weight;
            if (eq(u8, key, find.id)) weight = find.weight;
        }
        if (weight == 0) continue;
        e.add(" {s} has a {d}% chance per find", .{ site.name, (100 * weight + sum / 2) / sum });
        if (!state.siteOpen(data, site.id)) e.add(" after the survey", .{});
        e.add(" (${d} a trip).", .{site.cost});
        count += 1;
        if (count == 4) break;
    }
    if (count == 0) e.add(" No listed site yields these fossils.", .{});
}

fn digs(s: *const Sim, e: *Exchange, site_key: ?Text, species: ?Text) void {
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    if (site_key) |key| for (data.dig_sites) |site| {
        if (!eq(u8, key, site.id)) continue;
        e.add("{s} costs ${d} per trip. Teams return after {d:.2} days with {d} to {d} fossils.", .{ site.name, site.cost, site.days, site.finds[0], site.finds[1] });
        var sum: u32 = 0;
        for (site.species) |find| sum += find.weight;
        for (site.species) |find| {
            if (species != null and !eq(u8, find.id, species.?)) continue;
            e.add(" {s} accounts for {d}% of finds.", .{ data.speciesById(find.id).?.name, (find.weight * 100 + sum / 2) / sum });
        }
        if (!r.siteOpen(data, site.id)) {
            for (data.paleo) |p| {
                if (eq(u8, p.site orelse continue, site.id)) e.add(" Complete {s} first for ${d}.", .{ p.name, p.cost });
            }
        } else if (research.quote(s, .expedition, site.id)) |_| e.add(" We can leave now.", .{}) else |_| e.add(" Check the available teams and cash before booking.", .{});
        return;
    };
    if (species) |key| if (data.speciesById(key)) |sp| {
        e.add("For {s} fossils, check the dig sites in Paleontology.", .{sp.name});
        return where(s, e, key);
    };
    var busy: u32 = 0;
    for (r.digs) |maybe| if (maybe) |job| {
        busy += 1;
        e.add("The {s} team returns in {d:.0} game seconds. ", .{ data.dig_sites[job.index].name, job.left });
    };
    const available = r.teams(data);
    var queued: u64 = 0;
    for (r.species) |sp| queued += sp.fossils;
    e.add("{d} of {d} dig teams are free. Completed expeditions: {d}. Fossils waiting: {d}.", .{ available - busy, available, r.completed, queued });
    for (data.dig_sites) |site| {
        if (!r.siteOpen(data, site.id)) continue;
        e.add(" {s} costs ${d} over {d:.2} days.", .{ site.name, site.cost, site.days });
    }
}

fn genome(s: *const Sim, e: *Exchange, i: usize, qty: u32) void {
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    const sp = &data.species[i];
    const g = r.species[i];
    const cash = s.economy.?.cash;
    const bill: i64 = @as(i64, sp.cost) * qty;
    if (qty > 1) e.add("{d} {s} eggs cost ${d} total (${d} each). ", .{ qty, sp.name, bill, sp.cost }) else e.add("One {s} egg costs ${d}. ", .{ sp.name, sp.cost });
    e.add("The genome is {d:.0}% complete.", .{@floor(100 * g.genome)});
    if (cash < bill) e.add(" We're ${d} short.", .{@as(i128, bill) - cash}) else if (qty > 1) e.add(" We'd have ${d} left.", .{cash - bill});
    if (s.research.?.canHatch(data, i)) |_| {
        e.panel = .dinosaurs;
        var spare: u32 = 0;
        for (s.buildings.rows.items) |lot| {
            if (lot.definition(data).kind != .hatchery or lot.ready > s.time.tick) continue;
            if (e.target.kind == .none) e.target = .{ .kind = .building, .id = lot.id };
            for (lot.eggs) |slot| spare += @intFromBool(slot == null);
        }
        if (e.target.kind == .none) {
            e.add(" We need a finished Hatchery.", .{});
            return;
        }
        const affordable: u32 = if (sp.cost == 0) spare else @intCast(@min(spare, @divTrunc(@max(0, cash), sp.cost)));
        e.add(" We can start {d} now, with {d} free slots. Choose Hatch in Dinosaurs.", .{ @min(qty, affordable), spare });
        return;
    } else |_| {}
    const left: u32 = @intFromFloat(@ceil(@max(0, data.settings.hatch_genome - g.genome) / (1 / @as(f64, @floatFromInt(sp.fossils)) + 0.0001)));
    if (left > 0) {
        e.add(" Decode {d} more fossils to reach {d:.0}% DNA. We have {d} waiting.", .{ left, 100 * data.settings.hatch_genome, g.fossils });
        if (left > g.fossils) where(s, e, sp.id);
    }
    if (research.labs(s) == 0) e.add(" Build a Fossil Lab for sequencing and studies.", .{});
    for (data.paleo, r.studied) |p, done| {
        if (!done and eq(u8, p.species orelse continue, sp.id)) e.add(" Complete {s} (${d}) before hatching.", .{ p.name, p.cost });
    }
}

pub fn answer(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    e.role = .paula;
    e.panel = .paleo;
    if (s.research == null) return e.add("Research is disabled here. In a park, a Fossil Lab sequences fossils for the Hatchery.", .{});
    const data = s.catalog.?.data();
    const key = if (e.topic(.species)) |item| item.key.text() else null;
    const site = if (e.topic(.site)) |item| item.key.text() else null;
    const b = if (e.topic(.building)) |item| item.key.text() else null;
    if (e.topic(.study)) |item| if (study(s, e, item.key.text())) return;
    if (e.topic(.tech)) |item| return project(s, e, item.key.text(), null);
    if (site != null or e.intent == .digs or (key != null and a.any("where dig bones site sites"))) return digs(s, e, site, key);
    const species: ?usize = if (key) |id| @import("../dinosaurs/hatch.zig").speciesIndex(data, id) catch null else null;
    if (a.any("waiting incubating hatchlings release babies") or (a.any("eggs") and a.any("ready when status how") and !a.any("cost afford expensive"))) return report(s, e, species);
    if (species) |i| {
        var sum: i128 = 0;
        var count: usize = 0;
        for (&e.topics) |*maybe| {
            const t = if (maybe.*) |*value| value else continue;
            if (t.kind != .species) continue;
            const animal = data.speciesById(t.key.text()) orelse continue;
            sum += @as(i128, animal.cost) * t.qty;
            count += 1;
        }
        if (count < 2) return genome(s, e, i, e.topic(.species).?.qty);
        for (&e.topics) |*maybe| {
            const t = if (maybe.*) |*value| value else continue;
            if (t.kind != .species) continue;
            const j = @import("../dinosaurs/hatch.zig").speciesIndex(data, t.key.text()) catch continue;
            const animal = data.species[j];
            e.add("{d} × {s} at ${d} each comes to ${d}. ", .{ t.qty, animal.name, animal.cost, @as(i128, animal.cost) * t.qty });
            s.research.?.canHatch(data, j) catch {
                e.add("Complete its research before hatching. ", .{});
            };
        }
        const cash: i128 = s.economy.?.cash;
        e.add("The eggs cost ${d} in total. ", .{sum});
        if (cash < sum) e.add("We're ${d} short.", .{sum - cash}) else e.add("We'd have ${d} left.", .{cash - sum});
        return;
    }
    if (e.intent == .unlock or (b != null and !eq(u8, b.?, "fossil_lab") and !eq(u8, b.?, "hatchery"))) return project(s, e, null, b);
    if (e.intent == .how_newdinos or a.any("hatch incubate hatching")) return starter(s, a, e);
    firstSteps(s, e);
}
