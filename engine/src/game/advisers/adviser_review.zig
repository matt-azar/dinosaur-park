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

fn suggest(s: *const Simulation, l: *List, issue: advice.Issue, key: Text, priority: u8, reason: Text) void {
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

fn demand(s: *const Simulation, l: *List, table: *const exhibits.State) void {
    const data = s.catalog.?.data();
    const book = &s.economy.?;
    const totals = &s.visits.stats;
    const draw = @import("../visitors/visitor_people.zig").withCards(s, table, null);
    if (draw.displayed == 0 and table.cards.items.len != 0)
        l.add(.viewing, @intCast(table.cards.items[0].region), 2, .{}, .{ .panel = .dinosaurs }, 0, "Visitors have no view of our animals at the moment. A path along another side of the fence can keep them in sight.", .{});
    const history = book.history.rows();
    if (history.len != 0) {
        const last = &history[history.len - 1];
        const profit = last.totals.profit();
        if (profit < 0) l.add(.losing, 0, if (book.cash < 10000) 3 else 2, .{}, .{ .panel = .finance }, 0, "Yesterday the park lost ${d} on operations. Income was ${d}. Check payroll and upkeep before expanding.", .{ -profit, last.totals.income() });
    }
    @import("adviser_business.zig").survey(s, l);
    const anchor: u32 = @intFromFloat(data.settings.fee_anchor);
    if (totals.departures >= 10 and book.prices.fee > anchor and draw.price_factor < 0.7 and s.visits.count() * 4 < draw.cap * 3) {
        const price = @max(anchor, book.prices.fee * 9 / 10);
        l.add(.fee, price, 2, .{}, .{ .price = .{ .value = price } }, 0, "The ${d} ticket holds back demand. Try ${d} while there is space at the gate.", .{ book.prices.fee, price });
    }
    if (!@import("adviser_market.zig").survey(s, l) and draw.displayed > 0 and totals.admissions >= 10 and s.visits.count() < draw.cap and book.cash >= 4500 and s.visits.market.cost(s.time.tick) == 0)
        l.add(.demand, 0, 0, .{}, .{ .panel = .marketing }, 0, "We have {d} guests with room for about {d}. Consider a campaign once the exhibits are ready.", .{ s.visits.count(), draw.cap });
    const bill = economy.projected(s);
    for (std.enums.values(payroll.Role)) |role| {
        if (role.permanent()) continue;
        const count = bill.filled.get(role);
        if (count >= bill.capacity.get(role)) continue;
        l.add(.staffing, @backingInt(role), if (count == 0) 2 else 1, .{}, .{ .staff = .{ .role = role, .count = count + 1 } }, 0, "{s} has {d} of {d} positions filled. One more worker costs ${d} a day before transport.", .{ @tagName(role), count, bill.capacity.get(role), role.wage(data) });
    }
    if (bill.commuters > 0 and bill.transport > 0 and building(s, "staff_lodge") == null) {
        const i = buildings.typeIndex(data, "staff_lodge") catch return;
        const cost = economy.buildCost(data, &s.buildings, i);
        const saving = @min(bill.commuters, data.buildings[i].beds) * bill.transport / bill.commuters;
        if (saving > 0) l.add(.staff_housing, i, if (cost <= 10 * saving) 2 else 0, .{}, .{ .build = i }, @intCast(cost), "Commuting costs ${d} a day for {d} staff. A lodge could save up to ${d} daily in fares.", .{ bill.transport, bill.commuters, saving });
    }
    if (totals.recent_count >= 10) {
        const stats = s.visits.feedback.summary();
        const Report = @import("../visitors/visitor_feedback.zig").Report;
        const hints = (Report{ .tick = s.time.tick, .due = s.time.tick + 1, .staff = 2, .summary = stats }).advice();
        for (hints.rows[0..hints.len]) |hint| {
            if (hint.stars < 0.1) continue;
            l.add(.needs, @backingInt(hint.problem), if (hint.stars >= 0.4) 2 else 1, .{}, .{ .panel = .feedback }, 0, "Guests lose about {d:.1} stars here. {s}", .{ hint.stars, hint.problem.remedy() });
        }
    }
}

fn animals(s: *const Simulation, l: *List, table: *const exhibits.State) void {
    const pop = &s.population.?;
    const herd = &pop.herd;
    const data = s.catalog.?.data();
    const vet = building(s, "ranger_station");
    const ranger = @import("../staff/dispatch_ranger.zig");
    const staffed = for (s.ops.actors.items) |crew| {
        if (crew.duty.post.role == .ranger) break true;
    } else false;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD | park.spatial.CARRIED) or d.number > std.math.maxInt(u32)) continue;
        const animal = pop.registry.handle(.dinosaur, i) orelse continue;
        const plan = &herd.plans[i];
        const idx = @import("../visitors/visitor_arrivals.zig").speciesIndex(data, plan.growth) orelse continue;
        const species = &data.species[idx];
        const serial: u32 = @intFromFloat(d.number);
        const target = Target{ .kind = .animal, .id = serial };
        if (l.role == .paula) {
            if (plan.wild.comfort < 0.65) l.add(.comfort, serial, if (plan.wild.comfort < 0.35) 2 else 1, target, .{ .panel = .dinosaurs }, 0, "{s} #{d} is only {d:.0}% comfortable. Its group should have {d} to {d} members and {d:.0}% tree cover.", .{ species.name, serial, 100 * plan.wild.comfort, species.social[0], species.social[1], 100 * species.forest });
            continue;
        }
        if (@import("../wildlife/wildlife.zig").escaped(s, animal)) {
            if (ranger.reserved(s, animal)) continue;
            if (staffed and ranger.ready(s, animal) and d.state != park.animals.DS.DS_SLEEP) {
                l.add(.escape, serial, 3, target, .{ .dispatch = .{ .task = .rescue, .subject = animal } }, data.settings.tranq_cost, "{s} #{d} is loose. Send a ranger to tranquilize it for ${d} and take it home. Secure the enclosure first.", .{ species.name, serial, data.settings.tranq_cost });
            } else if (vet == null) {
                suggest(s, l, .escape, "ranger_station", 3, "A dinosaur is loose. The ranger team can bring it home.");
            } else l.add(.escape, serial, 3, target, .{ .panel = .staff }, 0, "{s} #{d} is loose. Secure the enclosure and check ranger access.", .{ species.name, serial });
            continue;
        }
        const sick = @as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0;
        if (sick or d.health < 0.6) {
            if (vet == null and !s.isReserve()) suggest(s, l, .illness, "ranger_station", 3, "An animal needs treatment.") else l.add(.illness, serial, 3, target, .{ .dispatch = .{ .task = .care, .subject = animal } }, 0, "{s} #{d} needs care. Send a ranger to check the animal.", .{ species.name, serial });
        }
        if (d.hunger > 0.8 or d.thirst > 0.8) {
            const thirsty = d.thirst >= d.hunger;
            l.add(if (thirsty) .thirst else .hunger, serial, 2, target, .{ .panel = .dinosaurs }, 0, "{s} #{d} needs {s}. Check that it can reach {s}.", .{ species.name, serial, if (thirsty) @as(Text, "water") else "food", if (thirsty) @as(Text, "the fresh water") else "a working feeder" });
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
        for (s.visits.exhibits.rows.items) |*r| {
            if (r.region != card.region) continue;
            if (who.id == 0) who = .{ .kind = .animal, .id = r.number };
            if (r.seenShare()) |share| if (share < lowest) {
                who = .{ .kind = .animal, .id = r.number };
                lowest = share;
            };
        }
        if (lowest < 0.55 and s.buildings.open) {
            const p = trees.clear(s, card.region);
            if (p.len > 0) l.add(.hidden, who.id, 1, p.target(), .{ .clear = card.region }, 0, "Guests see dinosaur #{d} clearly only {d:.0}% of the time. Clearing {d} obstructing trees is free and keeps the exhibit's required cover.", .{ who.id, 100 * lowest, p.len }) else l.add(.hidden, who.id, 1, who, .{ .panel = .dinosaurs }, 0, "Guests see dinosaur #{d} clearly only {d:.0}% of the time. Run a path closer or add a viewing tower.", .{ who.id, 100 * lowest });
        }
        if (card.mark < 7.5 and card.weakest() != .welfare and !(lowest < 0.55 and card.weakest() == .visibility))
            l.add(.exhibit, @intCast(card.region), if (card.mark < 6) 2 else 0, who, .{ .panel = .dinosaurs }, 0, "Exhibit {d} scores {d:.1}/10. {s}", .{ card.region, card.mark, card.cause() });
    }
}

fn science(s: *const Simulation, l: *List) void {
    const state = if (s.research) |*r| r else return;
    const data = s.catalog.?.data();
    const cash = s.economy.?.cash;
    if (research.labs(s) == 0 and building(s, "fossil_lab") == null) {
        suggest(s, l, .lab, "fossil_lab", 2, "A lab can sequence fossils and run a study.");
    }
    if (cash <= 10000) return;
    for (data.paleo, 0..) |row, i| {
        const order = research.quote(s, .study, row.id) catch continue;
        if (cash < order.cost + 10000) continue;
        l.add(.study, @intCast(i), if (row.species != null) 2 else 1, .{}, .{ .study = @intCast(i) }, row.cost, "Study {s} for ${d}. {s}", .{ row.name, row.cost, row.desc });
        if (row.species != null) break;
    }
    for (data.dig_sites, 0..) |row, i| {
        const order = research.quote(s, .expedition, row.id) catch continue;
        if (cash < order.cost + 10000) continue;
        var need: ?Text = null;
        for (row.species) |find| {
            const j = @import("../dinosaurs/hatch.zig").speciesIndex(data, find.id) catch continue;
            if (state.r.species[j].genome < data.settings.hatch_genome) {
                need = data.species[j].name;
                break;
            }
        }
        if (need) |name| {
            l.add(.expedition, @intCast(i), 1, .{}, .{ .expedition = @intCast(i) }, row.cost, "An expedition to {s} could help recover {s} DNA. The trip costs ${d}.", .{ row.name, name, row.cost });
            break;
        }
    }
}

pub fn survey(s: *const Simulation, l: *List) void {
    var preview = exhibits.Preview.read(s);
    defer preview.deinit();
    if (l.role == .dave and !s.isReserve()) {
        const safe = safety.survey(s, l);
        if (s.buildings.open) demand(s, l, preview.table()) else setup(s, l, preview.table(), safe);
    } else if (l.role == .paula and !s.isReserve()) science(s, l);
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
        .none, .panel, .build => return error.NoDirectAction,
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
