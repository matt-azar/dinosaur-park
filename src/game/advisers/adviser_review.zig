//! The adviser list is a ranked view of live conditions. Build offers
//! enter placement mode. Financial, research and staffing changes run
//! through the same command pricing and checks as the ordinary controls.
const std = @import("std");
const park = @import("park");
const advice = @import("advisers.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Data = @import("../../integration/catalog.zig").Data;
const command = @import("../simulation/command.zig");
const economy = @import("../economy/economy.zig");
const research = @import("../research/research.zig");
const payroll = @import("../economy/economy_payroll.zig");
const buildings = @import("../buildings/building_records.zig");
const List = advice.List;
const Text = []const u8;
const Target = advice.Target;
const Action = advice.Recommendation;
const trees = @import("adviser_exhibits.zig");
const exhibits = @import("../visitors/exhibits.zig");
const safety = @import("adviser_safety.zig");

pub fn building(s: *const Simulation, key: Text) ?buildings.Entry {
    const data = s.catalog.?.data();
    const i = buildings.typeIndex(data, key) catch return null;
    for (s.buildings.rows.items) |e| if (e.kind == i) return e;
    return null;
}

pub fn suggest(s: *const Simulation, l: *List, issue: advice.Issue, key: Text, priority: u8, reason: Text) void {
    const data = s.catalog.?.data();
    const kind = buildings.typeIndex(data, key) catch return;
    const b = &data.buildings[kind];
    const cost = economy.buildCost(data, &s.buildings, kind);
    if (s.research) |*r| r.checkUnlock(data, key) catch {
        l.add(issue, kind, priority, .{}, .{ .panel = .research }, 0, "{s} Research the {s} first.", .{ reason, b.name });
        return;
    };
    if (cost == 0) return l.add(issue, kind, priority, .{}, .{ .build = kind }, 0, "{s} The investors cover the {s} construction cost.", .{ reason, b.name });
    l.add(issue, kind, priority, .{}, .{ .build = kind }, @intCast(@min(cost, std.math.maxInt(u32))), "{s} A {s} costs ${d}.", .{ reason, b.name, cost });
}

fn setup(s: *const Simulation, l: *List, table: *const exhibits.State, safe: bool) void {
    if (building(s, "park_hq") == null) return suggest(s, l, .headquarters, "park_hq", 3, "Start with a headquarters for the staff.");
    if (table.cards.items.len == 0 and building(s, "hatchery") == null) return suggest(s, l, .hatchery, "hatchery", 3, "A hatchery lets the park raise its first dinosaur.");
    const data = s.catalog.?.data();
    var slots: usize = 0;
    var occupied: usize = 0;
    for (s.buildings.waiting) |n| occupied += @intFromBool(n > 0);
    for (s.buildings.rows.items) |e| {
        if (e.definition(data).kind != .hatchery or e.ready > s.time.tick) continue;
        for (e.eggs) |egg| if (egg != null) {
            occupied += 1;
        } else {
            slots += 1;
        };
    }
    const d = @import("../visitors/visitor_people.zig").withCards(s, table, null);
    if (table.cards.items.len == 0) {
        if (occupied != 0) {
            l.add(.dinosaur, 0, 3, .{}, .{ .panel = .dinosaurs }, 0, "Check the hatchery. Release its hatchlings inside a fenced exhibit served by a guest path.", .{});
        } else if (slots > 0 and data.species.len > 0) {
            const first = &data.species[0];
            const action: Action = if (s.economy.?.cash >= first.cost) .{ .incubate = 0 } else .{ .panel = .finance };
            l.add(.hatch, 0, 3, .{}, action, first.cost, "The hatchery has room. A {s} egg costs ${d}. Prepare its fence, water and feeder first.", .{ first.name, first.cost });
        }
        return;
    }
    if (building(s, "entrance") == null) return suggest(s, l, .gate, "entrance", 3, "Connect a guest path to your exhibits.");
    const ledger = &s.economy.?;
    if (safe and !@import("../missions/story.zig").shut(s) and !s.buildings.open and s.buildings.count(data, .hq, s.time.tick) > 0 and s.buildings.count(data, .entrance, s.time.tick) > 0) {
        if (d.displayed == 0) {
            l.add(.open, 0, 2, .{}, .open, 0, "The gate can open. Guests cannot see our animals right now. Run a path along the fence so the animals draw visitors.", .{});
        } else l.add(.open, 0, 2, .{}, .open, 0, "The gate is closed. With {d} animals on display, admission is ${d} per adult.", .{ d.displayed, ledger.prices.fee });
    }
}

fn housing(s: *const Simulation, l: *List, bill: *const payroll.Bill) void {
    const data = s.catalog.?.data();
    const i = buildings.typeIndex(data, "staff_lodge") catch return;
    const lodge = &data.buildings[i];
    const cost = economy.buildCost(data, &s.buildings, i);
    for (s.buildings.rows.items) |lot| {
        if (lot.kind == i and lot.ready > s.time.tick) return;
    }
    if (s.research) |*r| r.checkUnlock(data, lodge.id) catch return;
    // Only count the commuters displaced by the new beds. A hotel room
    // freed for sale is an opportunity, not guaranteed daily income.
    const income: u64 = @as(u64, @min(bill.commuters, lodge.beds)) * (payroll.lodge_rent + payroll.commute_cost);
    const net = income -| lodge.upkeep;
    const days = if (net != 0) std.math.divCeil(u64, cost, net) catch return else 0;
    var where = Target{};
    var note = advice.Buffer(384){};
    if (bill.hotel > 0) {
        note.formatInto("{d} staff occupy {d} hotel rooms. ", .{ bill.hotel, bill.rooms });
        if (building(s, "resort")) |hotel| where = .{ .kind = .building, .id = hotel.id };
    }
    if (where.kind == .none) {
        if (building(s, "entrance")) |gate| where = .{ .kind = .building, .id = gate.id };
    }
    if (bill.commuters > 0) note.formatInto("Transport for {d} staff costs ${d} a day. ", .{ bill.commuters, bill.transport });
    note.formatInto("An Employee Lodge costs ${d} and has {d} beds at ${d} rent per day.", .{ cost, lodge.beds, payroll.lodge_rent });
    if (days != 0) note.formatInto(" After upkeep it pays for itself in about {d} {s}.", .{ days, if (days == 1) @as(Text, "day") else "days" });
    l.scored(.staff_housing, i, if (days > 0 and days <= 10) 1 else 0, 0.6, where, .{ .build = i }, @intCast(cost), "{s}", .{note.text()});
}

// A path on the far side of the island can still count toward an
// exhibit's sight lines. Check that guests can first step off the gate.
fn isolatedEntrance() ?u32 {
    const m = &park.world.get().map;
    const directions = [_][2]i64{ .{ -1, 0 }, .{ 1, 0 }, .{ 0, -1 }, .{ 0, 1 } };
    for (m.gate) |gate| {
        if (gate < 0) continue;
        const x = @mod(gate, m.n);
        const z = @divTrunc(gate, m.n);
        for (directions) |step| {
            const next = x + step[0];
            const row = z + step[1];
            if (m.isVisitorCell(next, row) and m.fenceBetween(x, z, next, row) == 0) break;
        } else return @intCast(gate);
    }
    return null;
}

fn demand(s: *const Simulation, l: *List, table: *const exhibits.State) void {
    const data = s.catalog.?.data();
    const book = &s.economy.?;
    const totals = &s.visits.stats;
    const draw = @import("../visitors/visitor_people.zig").withCards(s, table, null);
    if (isolatedEntrance()) |gate| {
        l.add(.viewing, gate, 2, .{ .kind = .cell, .id = gate }, .paths, 0, "Guests cannot walk out of the Welcome Center. Connect its gate to the exhibits with a path.", .{});
    } else if (draw.displayed == 0 and table.cards.items.len != 0)
        l.add(.viewing, @intCast(table.cards.items[0].region), 2, .{}, .{ .panel = .dinosaurs }, 0, "Visitors have no view of our animals at the moment. A path along another side of the fence can keep them in sight.", .{});
    const history = book.history.rows();
    if (history.len != 0) {
        const last = &history[history.len - 1];
        const profit = last.totals.profit();
        if (profit < 0) l.add(.losing, 0, if (book.cash < 10000) 3 else 2, .{}, .{ .panel = .finance }, 0, "Yesterday the park lost ${d} on operations. Income was ${d}. Check payroll and upkeep before expanding.", .{ -profit, last.totals.income() });
    }
    @import("adviser_business.zig").survey(s, l);
    const stats = s.visits.feedback.summary();
    @import("adviser_business.zig").admission(s, l, &stats, draw.cap);
    if (!@import("adviser_market.zig").survey(s, l) and draw.displayed > 0 and totals.admissions >= 10 and s.visits.count() < draw.cap and book.cash >= 4500 and s.visits.market.cost(s.time.tick, 1) == 0)
        l.add(.demand, 0, 0, .{}, .{ .panel = .marketing }, 0, "We have {d} guests with room for about {d}. Consider a campaign once the exhibits are ready.", .{ s.visits.count(), draw.cap });
    const bill = economy.projected(s);
    @import("adviser_services.zig").transit(s, l, &stats, &bill);
    for (std.enums.values(payroll.Role)) |role| {
        if (role.permanent() or role == .bus_depot) continue;
        const count = bill.filled.get(role);
        if (count >= bill.capacity.get(role)) continue;
        l.add(.staffing, @backingInt(role), if (count == 0) 2 else 1, .{}, .{ .staff = .{ .role = role, .count = count + 1 } }, 0, "{s} has {d} of {d} positions filled. One more worker costs ${d} a day before transport.", .{ @tagName(role), count, bill.capacity.get(role), role.wage(data) });
    }
    if (bill.commuters > 0 or bill.hotel > 0) housing(s, l, &bill);
    @import("adviser_services.zig").survey(s, l, &stats);
    const offers = @import("adviser_services.zig").comfort(s, l, &stats);
    if (totals.recent_count >= 10) {
        const Report = @import("../visitors/visitor_feedback.zig").Report;
        const hints = (Report{ .tick = s.time.tick, .due = s.time.tick + 1, .staff = 2, .summary = stats }).advice();
        for (hints.rows[0..hints.len]) |hint| {
            if (hint.stars < 0.1) continue;
            if ((hint.problem == .crowds and offers.crowd) or (hint.problem == .rain and offers.shelter)) continue;
            var detail: [128]u8 = undefined;
            l.add(.needs, @backingInt(hint.problem), if (hint.stars >= 0.4) 2 else 1, .{}, .{ .panel = .feedback }, 0, "Guests lose about {d:.1} stars here. {s}", .{ hint.stars, stats.remedy(hint.problem, &detail) });
        }
    }
}

fn animals(s: *const Simulation, l: *List, table: *const exhibits.State) void {
    const pop = &s.population.?;
    const herd = &pop.herd;
    const data = s.catalog.?.data();
    const vet = building(s, "ranger_station") orelse building(s, "ranger_station_small");
    const ranger = @import("../staff/dispatch_ranger.zig");
    const staffed = for (s.ops.actors.items) |crew| {
        if (crew.duty.post.role == .ranger) break true;
    } else false;
    // Paula reports a single representative per species and pen, even if
    // its card was dismissed. Further ties cannot outrank a full list.
    var unhappy: [l.cards.len + l.state.quiet.len]u64 = undefined;
    var reported: usize = 0;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD | park.spatial.CARRIED) or d.number > std.math.maxInt(u32)) continue;
        const animal = pop.registry.handle(.dinosaur, i) orelse continue;
        const plan = &herd.plans[i];
        const idx = @import("../visitors/visitor_arrivals.zig").speciesIndex(data, plan.growth) orelse continue;
        const species = &data.species[idx];
        const name = if (plan.wild.name_len > 0) plan.wild.label() else species.name;
        const serial: u32 = @intFromFloat(d.number);
        const target = Target{ .kind = .animal, .id = serial };
        if (l.role == .paula) {
            if (s.isReserve() or plan.wild.comfort >= 0.35 or reported == unhappy.len) continue;
            const region = exhibits.regionOf(herd, i);
            if (region < 0 or @import("../wildlife/wildlife.zig").escaped(s, animal)) continue;
            const group = (@as(u64, @intCast(region)) << 32) | idx;
            if (std.mem.findScalar(u64, unhappy[0..reported], group) != null) continue;
            unhappy[reported] = group;
            reported += 1;
            l.scored(.comfort, serial, 1, 3, target, .{ .panel = .dinosaurs }, 0, "{s} is only {d:.0}% comfortable. Its group should have {d} to {d} members and {d:.0}% tree cover.", .{ name, 100 * plan.wild.comfort, species.social[0], species.social[1], 100 * species.forest });
            continue;
        }
        if (@import("../wildlife/wildlife.zig").escaped(s, animal)) {
            if (ranger.reserved(s, animal)) continue;
            if (staffed and ranger.ready(s, animal) and d.state != park.animals.DS.DS_SLEEP) {
                l.scored(.escape, serial, 3, if (d.has(park.spatial.CARNIVORE)) 10 else 8, target, .{ .dispatch = .{ .task = .rescue, .subject = animal } }, data.settings.tranq_cost, "{s} is loose. Send a ranger to tranquilize it for ${d} and take it home. Secure the enclosure first.", .{ name, data.settings.tranq_cost });
            } else if (vet == null) {
                suggest(s, l, .escape, "ranger_station", 3, "A dinosaur is loose. The ranger team can bring it home.");
            } else l.add(.escape, serial, 3, target, .{ .panel = .staff }, 0, "{s} is loose. Secure the enclosure and check ranger access.", .{name});
            continue;
        }
        const sick = @as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0;
        if (ranger.recommendCare(s, animal, d)) {
            if (vet == null and !s.isReserve()) {
                suggest(s, l, .illness, "ranger_station", 3, "An animal needs treatment.");
            } else if (sick and !s.isReserve()) {
                if (!staffed) {
                    l.add(.illness, serial, 3, target, .{ .panel = .staff }, 0, "{s} is sick. Hire a ranger to treat it.", .{name});
                } else {
                    l.add(.illness, serial, 3, target, .{ .panel = .staff }, 0, "{s} is sick. Check the ranger shift and the route through the enclosure gate.", .{name});
                }
            } else l.add(.illness, serial, 3, target, .{ .dispatch = .{ .task = .care, .subject = animal } }, 0, "{s} needs care. Send a ranger to check the animal.", .{name});
        }
        if (d.hunger > 0.8 or d.thirst > 0.8) {
            const thirsty = d.thirst >= d.hunger;
            l.add(if (thirsty) .thirst else .hunger, serial, 2, target, .{ .panel = .dinosaurs }, 0, "{s} needs {s}. Check that it can reach {s}.", .{ name, if (thirsty) @as(Text, "water") else "food", if (thirsty) @as(Text, "the fresh water") else "a working feeder" });
        }
    }
    if (s.isReserve()) return;
    if (l.role == .paula) {
        for (table.cards.items) |*card| trees.coverAdvice(s, l, card.region);
        return;
    }
    for (table.cards.items) |*card| {
        if (!card.on_display) continue;
        var who = Target{};
        var lowest: f64 = 0.55;
        var exhibit = exhibits.Name{};
        var subject: Text = "this dinosaur";
        for (s.visits.exhibits.rows.items, 0..) |*r, i| {
            if (r.region != card.region or i >= herd.slots or herd.kernel.d_live[i] == 0) continue;
            if (herd.kernel.dinoRow(i).number != @as(f64, @floatFromInt(r.number))) continue;
            const wild = &herd.plans[i].wild;
            exhibit.include(wild.species);
            if (who.id == 0) who = .{ .kind = .animal, .id = r.number };
            if (r.seenShare()) |share| if (share < lowest) {
                who = .{ .kind = .animal, .id = r.number };
                lowest = share;
                subject = if (wild.name_len > 0) wild.label() else data.species[wild.species].name;
            };
        }
        if (lowest < 0.55 and s.buildings.open) {
            const p = trees.clear(s, card.region);
            if (p.len > 0) l.scored(.hidden, who.id, 1, 3 + (0.55 - lowest) * 5, p.target(), .{ .clear = card.region }, 0, "Guests see {s} clearly only {d:.0}% of the time. Clearing {d} obstructing trees is free and keeps the exhibit's required cover.", .{ subject, 100 * lowest, p.len }) else l.scored(.hidden, who.id, 1, 3 + (0.55 - lowest) * 5, who, .{ .panel = .dinosaurs }, 0, "Guests see {s} clearly only {d:.0}% of the time. Run a path closer or add a viewing tower.", .{ subject, 100 * lowest });
        }
        if (card.mark < 7.5 and card.weakest() != .welfare and !(lowest < 0.55 and card.weakest() == .visibility)) {
            var buf: [220]u8 = undefined;
            l.scored(.exhibit, @intCast(card.region), if (card.mark < 6) 1 else 0, 2.5 + (6 - card.mark) * 0.4, who, .{ .panel = .dinosaurs }, 0, "{s}  •  {d:.1}/10. {s}", .{ exhibit.text(s, &buf), card.mark, card.cause() });
        }
    }
}

const Site = @import("content").research.Site;
const speciesIndex = @import("../dinosaurs/hatch.zig").speciesIndex;
const reserve = 10_000;

fn expectedPerWeight(site: Site) f64 {
    var total: u32 = 0;
    for (site.species) |sp| total += sp.weight;
    const sum = @as(u32, site.finds[0]) + site.finds[1];
    return 0.5 * @as(f64, @floatFromInt(sum)) / @as(f64, @floatFromInt(total));
}

// Paula counts fossils on the bench and the expected haul of teams already
// away. This can change the best site as soon as the first team leaves.
fn fossilValues(s: *const Simulation) [256]f64 {
    const data = s.catalog.?.data();
    const r = &s.research.?.r;
    var values: [256]f64 = @splat(0);
    for (r.digs) |maybe| {
        const job = maybe orelse continue;
        const site = data.dig_sites[job.index];
        const per = expectedPerWeight(site);
        for (site.species) |sp| {
            const i = speciesIndex(data, sp.id) catch continue;
            values[i] += per * @as(f64, @floatFromInt(sp.weight));
        }
    }
    for (r.species, data.species, 0..) |g, sp, i| {
        const coming = values[i] + @as(f64, @floatFromInt(g.fossils));
        const genome = g.genome + coming / @as(f64, @floatFromInt(sp.fossils));
        if (genome >= data.settings.hatch_genome) {
            values[i] = if (genome < 1 and s.economy.?.cash >= 200_000) 0.15 * sp.wow else 0;
            continue;
        }
        var ready = true;
        for (data.paleo) |study| {
            if (!std.mem.eql(u8, study.species orelse continue, sp.id)) continue;
            for (study.needs) |need| for (data.paleo, r.studied) |prereq, done| {
                if (!done and std.mem.eql(u8, need, prereq.id)) ready = false;
            };
        }
        values[i] = if (ready) 2 * sp.wow else sp.wow;
    }
    return values;
}

const Haul = struct { value: f64 = 0, species: usize = 0 };
fn haul(data: *const Data, site: Site, values: *const [256]f64) Haul {
    var result = Haul{};
    var best: f64 = 0;
    for (site.species) |sp| {
        const i = speciesIndex(data, sp.id) catch continue;
        const v = values[i] * @as(f64, @floatFromInt(sp.weight));
        result.value += v;
        if (v > best) {
            best = v;
            result.species = i;
        }
    }
    result.value *= expectedPerWeight(site);
    return result;
}

fn nextStudy(s: *const Simulation, l: *List, values: *const [256]f64, labs: usize) void {
    if (s.research.?.r.study != null) return;
    const data = s.catalog.?.data();
    const cash = s.economy.?.cash;
    var best: ?usize = null;
    var high: f64 = 0;
    var affordable = false;
    for (data.paleo, 0..) |row, i| {
        _ = research.quote(s, .study, row.id) catch |err| switch (err) {
            error.InsufficientFunds => {},
            else => continue,
        };
        const can_pay = cash >= @as(i64, row.cost) + reserve;
        if (affordable and !can_pay) continue;
        var score: f64 = 2.6;
        if (row.species) |key| {
            score = 4 + (data.speciesById(key) orelse continue).wow;
        } else if (row.site) |key| {
            for (data.dig_sites) |site| {
                if (std.mem.eql(u8, site.id, key)) score = 2 + 0.5 * haul(data, site, values).value;
            }
            for (data.paleo) |other| for (other.needs) |need| {
                if (std.mem.eql(u8, row.id, need)) score += 0.5;
            };
        }
        if (can_pay != affordable or score > high) {
            affordable = can_pay;
            high = score;
            best = i;
        }
    }
    const i = best orelse return;
    const row = data.paleo[i];
    const hours = row.days * 16 / research.studyRate(labs);
    if (affordable) {
        l.scored(.study, @intCast(i), if (row.species != null) 2 else 1, high, .{}, .{ .study = @intCast(i) }, row.cost, "Study {s} for ${d}. It takes about {d:.0} park hours. {s}", .{ row.name, row.cost, hours, row.desc });
    } else {
        l.add(.study, @as(u32, @intCast(i)) + 256, 0, .{}, .none, 0, "Save up for {s}. The study costs ${d} and takes about {d:.0} park hours. We have ${d} and should keep $10,000 in reserve.", .{ row.name, row.cost, hours, cash });
    }
}

fn science(s: *const Simulation, l: *List) void {
    const state = if (s.research) |*r| r else return;
    const data = s.catalog.?.data();
    const cash = s.economy.?.cash;
    const labs = research.labs(s);
    if (labs == 0) {
        if (building(s, "fossil_lab") == null) suggest(s, l, .lab, "fossil_lab", 2, "A lab can sequence fossils and run a study.");
        return;
    }
    const values = fossilValues(s);
    nextStudy(s, l, &values, labs);
    var best: ?usize = null;
    var high = Haul{};
    for (data.dig_sites, 0..) |row, i| {
        if (!state.r.siteOpen(data, row.id)) continue;
        const target = haul(data, row, &values);
        if (target.value > high.value) {
            best = i;
            high = target;
        }
    }
    if (labs < @import("content").rules.study_labs_max or state.r.nextFossil(data) != null) {
        const kind = buildings.typeIndex(data, "fossil_lab") catch return;
        const cost = economy.buildCost(data, &s.buildings, kind);
        var waiting: u64 = 0;
        for (state.r.species) |sp| waiting += sp.fossils;
        const faster = labs < @import("content").rules.study_labs_max and std.mem.findScalar(bool, state.r.studied, false) != null;
        if ((faster or waiting >= 4 * labs) and cash >= @as(i64, @intCast(2 * cost)) + reserve) {
            var buf: [148]u8 = undefined;
            const speedup = 100 * (research.studyRate(labs + 1) / research.studyRate(labs) - 1);
            const reason = if (faster and waiting == 0)
                std.fmt.bufPrint(&buf, "Another lab would speed up studies by {d:.0}%.", .{speedup}) catch unreachable
            else if (faster)
                std.fmt.bufPrint(&buf, "{d} {s} waiting. Another lab would speed up studies by {d:.0}%.", .{ waiting, if (waiting == 1) @as(Text, "fossil is") else "fossils are", speedup }) catch unreachable
            else
                std.fmt.bufPrint(&buf, "{d} fossils are waiting. Another lab would help clear the backlog.", .{waiting}) catch unreachable;
            suggest(s, l, .lab, "fossil_lab", 1, reason);
        }
    }
    const i = best orelse return;
    const row = data.dig_sites[i];
    if (high.value < 0.4 or cash < @as(i64, row.cost) + reserve) return;
    const order = research.quote(s, .expedition, row.id) catch return;
    const teams = state.r.teams(data);
    const sp = data.species[high.species];
    l.scored(.expedition, @intCast(i), 1, high.value, .{}, .{ .expedition = @intCast(i) }, row.cost, "{d} of {d} teams are free. Send one to {s} for {s} fossils. The trip costs ${d} and takes about {d:.0} park hours.", .{ teams - order.slot, teams, row.name, sp.name, row.cost, row.days * 16 });
}

pub fn survey(s: *const Simulation, l: *List) void {
    var preview = exhibits.Preview.read(s);
    defer preview.deinit();
    if (l.role == .dave and !s.isReserve()) {
        const safe = safety.survey(s, l);
        if (s.buildings.open) demand(s, l, preview.table()) else setup(s, l, preview.table(), safe);
    } else if (l.role == .paula and !s.isReserve()) {
        @import("adviser_hatchery.zig").survey(s, l, preview.table(), reserve);
        science(s, l);
    }
    animals(s, l, preview.table());
}

pub fn execute(s: *Simulation, item: *const advice.Card, id: u64) anyerror!void {
    const data = s.catalog.?.data();
    if (item.action == .price) {
        if (item.action.price.kind) |kind| {
            if (data.buildings[kind].items.len != 0) return @import("adviser_business.zig").resetShop(s, kind, id);
        }
    }
    var arena = std.heap.ArenaAllocator.init(s.allocator);
    defer arena.deinit();
    var planting: trees.Plan = undefined;
    const action: command.Action = switch (item.action) {
        .none, .panel, .build, .release, .paths => return error.NoDirectAction,
        .open, .close => .{ .open = item.action == .open },
        .fence_repair => .{ .edit = try safety.repairPlan(s, item, arena.allocator()) },
        .upgrade => |q| .{ .edit = try @import("../visitors/visitor_fence.zig").upgradePlan(s, q, arena.allocator()) },
        .campaign => |audience| .{ .marketing = .{ .campaign = .{ .audience = audience, .days = 7 } } },
        .launch => |i| .{ .marketing = .{ .launch = .{ .kind = .species, .key = data.species[i].id } } },
        .mascot => |i| .{ .marketing = .{ .mascot = data.species[i].id } },
        .staff => |hire| .{ .staff = hire },
        .price => |offer| .{ .price = .{ .key = if (offer.kind) |kind| data.buildings[kind].id else "entrance", .value = @floatFromInt(offer.value) } },
        .study => |i| .{ .study = data.paleo[i].id },
        .expedition => |i| .{ .expedition = data.dig_sites[i].id },
        .project => |i| .{ .project = data.tech[i].id },
        .incubate => |i| .{ .incubate = .{ .species = data.species[i].id } },
        .repair => |lot| .{ .contract = lot },
        .dispatch => |work| .{ .dispatch = work },
        .plant, .clear => |region| blk: {
            planting = if (item.action == .plant) trees.plant(s, region) else trees.clear(s, region);
            if (planting.len == 0) return error.AdviceExpired;
            break :blk .{ .edit = planting.rows[0..planting.len] };
        },
    };
    try action.validate();
    try command.apply(s, .{ .id = id, .tick = s.time.tick, .action = action });
}

test "adviser cards use exhibit labels and keep the location in the action" {
    const t = std.testing;
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const island = try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128);
    defer t.allocator.free(island.bytes);
    var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer s.deinit();
    try command.load(&s, @import("content").file("examples/open.json"));
    try s.step();
    const hatch = @import("../dinosaurs/hatch.zig");
    _ = try hatch.spawn(&s.population.?, s.catalog.?.data(), .{ .species = "edmontosaurus", .x = 62, .z = 37 });
    const table = &s.visits.exhibits;
    try table.update(&s);
    const region = table.cards.items[0].region;
    var paula = List{ .role = .paula, .state = &s.advisers, .tick = s.time.tick };
    trees.coverAdvice(&s, &paula, region);
    try t.expectEqual(1, paula.len);
    const cover = paula.cards[0];
    try t.expect(std.mem.startsWith(u8, cover.line.text(), "Edmontosaurus exhibit"));
    try t.expectEqual(region, cover.action.plant);
    try t.expectEqual(.cell, cover.target.kind);

    _ = try hatch.spawn(&s.population.?, s.catalog.?.data(), .{ .species = "thescelosaurus", .x = 71, .z = 35 });
    try table.update(&s);
    table.cards.items[0] = .{ .region = region, .on_display = true, .welfare = 1, .mark = 4.5 };
    var dave = List{ .role = .dave, .state = &s.advisers, .tick = s.time.tick };
    animals(&s, &dave, table);
    for (dave.items()) |*item| {
        if (item.issue != .exhibit) continue;
        try t.expect(std.mem.startsWith(u8, item.line.text(), "Edmontosaurus and Thescelosaurus exhibit"));
        try t.expect(std.mem.find(u8, item.line.text(), "4.5/10") != null);
        try t.expectEqual(.animal, item.target.kind);
        return;
    }
    return error.MissingExhibitAdvice;
}

test "research-story Dave counts only commuters the next lodge can house" {
    const t = std.testing;
    var p = try @import("../research/program_test.zig").Park.init();
    defer p.deinit();
    const s = &p.sim;
    @memset(s.research.?.r.unlocked, true);
    for ([_]u32{ 0, 1, 8, 99 }, [_]u32{ 0, 160, 7, 5 }) |commuters, days| {
        var list = List{ .role = .dave, .state = &s.advisers, .tick = s.time.tick };
        const bill = payroll.Bill{ .commuters = commuters, .transport = commuters * payroll.commute_cost, .hotel = 2, .rooms = 1 };
        housing(s, &list, &bill);
        try t.expectEqual(1, list.len);
        const item = list.cards[0];
        try t.expectEqual(.staff_housing, item.issue);
        try t.expectEqual(@as(u8, @intFromBool(days > 0 and days <= 10)), item.priority);
        if (days == 0) {
            try t.expect(std.mem.find(u8, item.line.text(), "pays for itself") == null);
        } else {
            var buf: [64]u8 = undefined;
            const text = try std.fmt.bufPrint(&buf, "about {d} days", .{days});
            try t.expect(std.mem.find(u8, item.line.text(), text) != null);
        }
    }
}
