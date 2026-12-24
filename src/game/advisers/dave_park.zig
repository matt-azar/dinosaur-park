//! Costs, prices, staffing, buildings and on-site operations.
const std = @import("std");
const park = @import("park");
const records = @import("../buildings/building_records.zig");
const economy = @import("../economy/economy.zig");
const advice = @import("advisers.zig");
const payroll = @import("../economy/economy_payroll.zig");
const security = @import("../staff/staff_security.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Analysis = @import("questions.zig").Analysis;
const Exchange = advice.Exchange;
const Text = []const u8;
const eq = std.mem.eql;
const Role = payroll.Role;

fn kind(s: *const Sim, e: *const Exchange) ?u16 {
    const topic = e.topic(.building) orelse return null;
    return records.typeIndex(s.catalog.?.data(), topic.key.text()) catch null;
}

fn quote(s: *const Sim, e: *Exchange) void {
    const data = s.catalog.?.data();
    var total: u64 = 0;
    var daily: u64 = 0;
    var entrances = s.buildings.count(data, .entrance, records.never);
    var any = false;
    for (&e.topics) |*maybe| {
        const t = if (maybe.*) |*topic| topic else continue;
        if (t.kind != .building) continue;
        const i = records.typeIndex(data, t.key.text()) catch continue;
        const b = &data.buildings[i];
        const qty: u64 = t.qty;
        var cost = @import("../economy/economy.zig").buildCost(data, &s.buildings, i) * qty;
        var upkeep = @as(u64, b.upkeep) * qty;
        if (b.kind == .dome) if (data.buildingById("dome_entrance")) |door| {
            upkeep += qty * door.upkeep;
        };
        if (b.kind == .entrance) {
            const first: u64 = @intFromBool(entrances == 0);
            cost = (qty - first) * data.settings.second_entrance_cost;
            upkeep = (qty - first) * data.settings.second_entrance_upkeep + first * b.upkeep;
            entrances += t.qty;
            if (entrances > 2) e.add("The island has room for only two entrances. ", .{});
        }
        if (b.unique and qty > 1) e.add("Only one {s} is allowed. ", .{b.name});
        if (qty > 1) e.add("{d} x ", .{qty});
        e.add("{s}{s} costs ${d}. ", .{ b.name, if (b.kind == .dome) @as(Text, " with its entrance") else "", cost });
        if (s.research) |*r| r.checkUnlock(data, b.id) catch {
            e.add("Unlock it through Engineering first. ", .{});
            e.panel = .research;
        };
        total += cost;
        daily += upkeep;
        any = true;
    }
    if (!any) return;
    const cash: i128 = s.economy.?.cash;
    if (e.topics[1] != null) e.add("The total is ${d}. ", .{total});
    e.add("Upkeep is ${d} a day before wages. ", .{daily});
    if (cash < total) e.add("We're ${d} short.", .{total - cash}) else e.add("We'd have ${d} left.", .{cash - total});
    if (e.panel == null) e.panel = .finance;
}

fn takings(s: *const Sim, a: *const Analysis, e: *Exchange, i: u16) void {
    const data = s.catalog.?.data();
    const def = &data.buildings[i];
    const ledger = &s.economy.?;
    const history = ledger.history.rows();
    const last = a.any("yesterday last") or (a.any("profit loss") and !a.any("today now ever"));
    const ever = a.any("ever lifetime");
    const day: Text = if (last) "Yesterday" else if (ever) "In total" else "Today";
    e.panel = .finance;
    if (last and history.len == 0) return e.add("The first day has not closed yet. Ask again about {s} sales tomorrow.", .{def.name});
    if (def.kind == .entrance or def.kind == .lodge) {
        const totals = if (last) &history[history.len - 1].totals else if (ever) &ledger.lifetime else &ledger.today;
        if (def.kind == .entrance) return e.add("{s}, admission tickets brought in ${d}.", .{ day, totals.get(.tickets) });
        if (!last and !ever) return e.add("Employee lodges collect rent at closing. At current occupancy we'll receive ${d}.", .{economy.projected(s).rent});
        return e.add("{s}, staff rent brought in ${d}.", .{ day, totals.get(.staff_rent) });
    }
    var sites: usize = 0;
    var recorded: usize = 0;
    var receipts: u128 = 0;
    var buyers: u128 = 0;
    var refused: u128 = 0;
    var costs: u128 = 0;
    for (s.buildings.rows.items) |lot| {
        if (lot.kind != i) continue;
        if (sites == 0) e.target = .{ .kind = .building, .id = lot.id };
        sites += 1;
        const v = s.visits.receipts(lot.id) orelse continue;
        const totals = if (last) blk: {
            const d = v.days[0] orelse continue;
            costs += d.cost;
            recorded += 1;
            break :blk d.total;
        } else if (ever) v.all() else v.today();
        receipts += totals.income;
        buyers += totals.customers;
        refused += totals.refused;
    }
    if (sites == 0) return e.add("There is no {s} in the park yet.", .{def.name});
    if (def.price == 0 and def.meal_price == 0 and def.items.len == 0) return e.add("The {s} has no separate sales. Daily upkeep is ${d} before wages.", .{ def.name, def.upkeep });
    if (last and recorded == 0) return e.add("We don't have a completed day's accounts for the {s} yet.", .{def.name});
    if (buyers == 0) {
        e.add("{s}, the {s} had no sales.", .{ day, def.name });
    } else e.add("{s}, {s} sales totaled ${d} from {d} customer{s}.", .{ day, def.name, receipts, buyers, if (buyers == 1) @as(Text, "") else "s" });
    if (refused != 0) e.add(" {d} guest{s} declined to buy.", .{ refused, if (refused == 1) @as(Text, "") else "s" });
    if (last) {
        const net = @as(i128, @intCast(receipts)) - @as(i128, @intCast(costs));
        if (net == 0) {
            e.add(" The business broke even after upkeep and wages.", .{});
        } else e.add(" After ${d} in upkeep and wages, the {d} site{s} with records made a {s} of ${d}.", .{ costs, recorded, if (recorded == 1) @as(Text, "") else "s", if (net < 0) @as(Text, "loss") else "profit", @abs(net) });
    }
    const cards = advice.list(s, .dave);
    for (cards.items()) |*offer| {
        if (offer.issue != .losing or offer.target.kind != .building) continue;
        const lot = s.buildings.get(offer.target.id) orelse continue;
        if (lot.kind != i) continue;
        e.advice = offer.id();
        e.target = offer.target;
        e.add(" {s}", .{offer.line.text()});
        break;
    }
}

fn accounts(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    e.panel = .finance;
    const ledger = &s.economy.?;
    const bill = economy.projected(s);
    const history = ledger.history.rows();
    const last = a.any("yesterday last") or a.any("profit loss") and !a.any("today now ever");
    if (a.any("loan debt owe credit borrow")) {
        e.add("Cash is ${d}. We owe ${d} with a credit limit of ${d}. Interest paid so far is ${d}.", .{ ledger.cash, ledger.debt, economy.credit_limit, ledger.lifetime.get(.interest) });
        return;
    }
    if (last and history.len == 0) {
        e.add("The first day has not closed. We have ${d} in cash.", .{ledger.cash});
        return;
    }
    const totals = if (last) &history[history.len - 1].totals else if (a.any("lifetime ever total")) &ledger.lifetime else &ledger.today;
    const period: Text = if (last) "Yesterday's" else if (totals == &ledger.today) "Today's" else "Total";
    switch (e.intent) {
        .income => e.add("{s} operating income was ${d}, including ${d} in tickets, ${d} food and drinks, ${d} souvenirs, ${d} tours, ${d} museum, ${d} resort and ${d} rent.", .{ period, totals.income(), totals.get(.tickets), totals.get(.food), totals.get(.souvenirs), totals.get(.tours), totals.get(.museum), totals.get(.resort), totals.get(.staff_rent) }),
        .costs => {
            e.add("{s} operating costs were ${d}. Construction used ${d}, eggs ${d} and research ${d} separately.", .{ period, totals.expenses(), totals.get(.construction), totals.get(.incubation), totals.get(.research) });
            if (!last) e.add(" Daily payroll is ${d}, upkeep ${d}, transport ${d} and campaigns ${d}.", .{ bill.salaries, bill.upkeep, bill.transport, s.visits.market.cost(s.time.tick, @import("../economy/marketing.zig").reach(s)) });
        },
        .how_money => {
            const d = @import("../visitors/visitor_people.zig").report(s);
            e.add("Collect admission and sell meals, souvenirs and tours. Our ticket is ${d}. A cheaper one brings more guests, a dearer one fewer. We have {d} guests and at a fair ticket could draw about {d} at once. Daily wages, upkeep and transport total ${d}.", .{ ledger.prices.fee, s.visits.count(), d.draw(), bill.salaries + bill.transport + bill.upkeep });
        },
        else => e.add("{s} income was ${d} and operating profit was ${d}. Cash changed by ${d} after borrowing and one-time purchases. We have ${d} now and owe ${d}.", .{ period, totals.income(), totals.profit(), totals.net(), ledger.cash, ledger.debt }),
    }
}

fn fees(s: *const Sim, e: *Exchange) void {
    const ledger = &s.economy.?;
    const p = &ledger.prices;
    e.panel = .finance;
    e.add("Admission is ${d} for adults, ${d} for children and ${d} for seniors.", .{ p.fee, p.ticket(.child), p.ticket(.senior) });
    if (ledger.studies.found(@import("../economy/price_study.zig").ticket)) |found| e.add(" On day {d} guests thought ${d} was fair.", .{ found.day, found.price }) else e.add(" Guest services can study what guests think is fair.", .{});
    const cards = advice.list(s, .dave);
    for (cards.items()) |*c| if (c.issue == .fee) {
        e.add(" {s}", .{c.line.text()});
        e.advice = c.id();
        return;
    };
}

fn prices(s: *const Sim, e: *Exchange, i: u16) void {
    const data = s.catalog.?.data();
    const b = &data.buildings[i];
    if (b.kind == .entrance) return fees(s, e);
    const p = &s.economy.?.prices;
    e.panel = .finance;
    const studied = s.economy.?.studies.guests(p, i);
    const current = p.price(data, i);
    if (current > 0 or b.price > 0) {
        e.add("{s} charges ${d}. The usual price is ${d}. ", .{ b.name, current, b.price });
    } else if (b.items.len == 0) e.add("{s} has no separate admission charge. ", .{b.name});
    if (b.meal_price > 0) e.add("A meal is ${d}. ", .{p.meal(data, i)});
    for (b.items, 0..) |item, j| {
        const item_price = p.item(data, i, j);
        e.add("{s} ${d}", .{ item.name, item_price });
        const worth = if (studied) |g| g.fairItem(data, i, j) else 0;
        if (studied == null) e.add(". ", .{}) else if (item_price == worth) e.add(" (fair). ", .{}) else e.add(" (fair ${d}). ", .{worth});
    }
    if (current > 0 or b.price > 0 or b.items.len > 0) {
        if (studied) |g| {
            const day = s.economy.?.studies.found(i).?.day;
            if (b.price > 0) e.add("On day {d} guests thought ${d} was fair. ", .{ day, g.fair(data, i) }) else e.add("The fair prices are from day {d}. ", .{day});
        } else e.add("Guest services can study what guests think is fair. ", .{});
    }
    var uses: u64 = 0;
    var sales: u64 = 0;
    for (s.visits.venues.items) |venue| {
        const lot = s.buildings.get(venue.id) orelse continue;
        if (lot.kind != i) continue;
        uses += venue.all().customers;
        sales += venue.income;
    }
    if (uses > 0) e.add("Across our {s} sites we have {d} paying customers and ${d} of receipts.", .{ b.name, uses, sales });
    const cards = advice.list(s, .dave);
    for (cards.items()) |*offer| if (offer.issue == .price and offer.key == i) {
        e.advice = offer.id();
        e.target = offer.target;
        e.add(" {s}", .{offer.line.text()});
        break;
    };
}

fn lodges(s: *const Sim, e: *Exchange) void {
    const data = s.catalog.?.data();
    const bill = economy.projected(s);
    e.panel = .staff;
    e.add("{d} staff use {d} lodge beds, returning ${d} daily in rent. {d} more staff use {d} spare hotel rooms. {d} commute for ${d} a day. ", .{ bill.lodged, bill.beds, bill.rent, bill.hotel, bill.rooms, bill.commuters, bill.transport });
    const lodge = data.buildingById("staff_lodge") orelse return;
    const residents: u64 = @min(lodge.beds, bill.commuters + bill.hotel);
    const saved = @min(residents, bill.commuters) * payroll.commute_cost + residents * payroll.lodge_rent;
    if (saved <= lodge.upkeep) return e.add("Another lodge would cost at least as much as it saves now.", .{});
    const net = saved - lodge.upkeep;
    e.add("A ${d} lodge could save ${d} a day after upkeep and recover its cost in about {d} days.", .{ lodge.cost, net, (lodge.cost + net - 1) / net });
}

const StaffWords = struct { name: Text, tokens: []const Text };
const staff_words = std.enums.EnumArray(Role, StaffWords).init(.{
    .ranger = .{ .name = "rangers", .tokens = &.{ "ranger", "rangers" } },
    .maintenance = .{ .name = "mechanics", .tokens = &.{ "mechanics", "mechanic", "maintenance", "engineers", "engineer" } },
    .tour = .{ .name = "tour drivers", .tokens = &.{ "tour", "tours", "guides", "driver" } },
    .bus_depot = .{ .name = "bus drivers", .tokens = &.{ "bus", "buses", "depot" } },
    .cleaning = .{ .name = "cleaners", .tokens = &.{ "cleaning", "cleaners", "cleaner", "janitors" } },
    .landscaping = .{ .name = "gardeners", .tokens = &.{ "gardeners", "gardener", "landscaping" } },
    .guest_services = .{ .name = "surveyors", .tokens = &.{ "surveyors", "surveyor", "feedback" } },
    .security = .{ .name = "guards", .tokens = &.{ "security", "guards", "guard" } },
    .hq = .{ .name = "managers", .tokens = &.{ "manager", "dave" } },
    .lab = .{ .name = "paleontologists", .tokens = &.{ "lab", "paula", "scientists", "paleontologist" } },
});

// The first matching payroll role wins even when a question names several.
fn staffRole(post: ?Role, key: Text, a: *const Analysis) ?Role {
    for (std.enums.values(Role)) |role| {
        const words = staff_words.get(role);
        if (role != post) {
            for (words.tokens) |token| {
                if (eq(u8, token, key) or a.has(token)) break;
            } else continue;
        }
        return role;
    }
    return null;
}

test "staff questions preserve payroll order across topics, words and posts" {
    var a: Analysis = .{};
    for (std.enums.values(Role)) |role| {
        const words = staff_words.get(role);
        try std.testing.expect(words.name.len > 0 and words.tokens.len > 0);
        for (words.tokens) |token| try std.testing.expectEqual(role, staffRole(null, token, &a).?);
    }
    try std.testing.expect(staffRole(null, "unknown", &a) == null);
    a.words[0..2].* = .{ "guards", "mechanic" };
    a.count = 2;
    try std.testing.expectEqual(.maintenance, staffRole(.lab, "manager", &a).?);
    try std.testing.expectEqual(.ranger, staffRole(.ranger, "", &a).?);
    try std.testing.expectEqual(.ranger, staffRole(null, "rangers", &a).?);
}

fn staff(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    const data = s.catalog.?.data();
    const bill = economy.projected(s);
    e.panel = .staff;
    const post = if (kind(s, e)) |i| Role.fromKind(data.buildings[i].kind) else null;
    const key = if (e.topic(.staff)) |t| t.key.text() else "";
    if (staffRole(post, key, a)) |role| {
        const name = staff_words.get(role).name;
        const active = bill.filled.get(role);
        const total = bill.capacity.get(role);
        e.add("We have {d} {s} in {d} positions. Each earns ${d} a day. ", .{ active, name, total, role.wage(data) });
        if (total == 0) {
            for (data.buildings) |b| if (Role.fromKind(b.kind) == role and !b.hidden) {
                e.add("A {s} provides {d} positions. ", .{ b.name, role.crewSize() });
                break;
            };
        } else if (active < total) e.add("There are {d} vacancies. ", .{total - active});
        if (role.permanent()) e.add("This is a permanent post. ", .{});
    }
    if (e.answer.len == 0) e.add("We employ {d} people at ${d} a day plus ${d} in transport. ", .{ bill.employees, bill.salaries, bill.transport });
    if (a.any("shift working break off")) e.add("Staff work in shifts. A replacement still needs time to reach the post. {d} shift changes and {d} late arrivals so far.", .{ s.ops.stats.changes, s.ops.stats.late }) else if (e.intent == .how_staff or a.any("more hire employ fire dismiss")) e.add("Build the workplace first, then fill vacancies or change staffing in Staff. An Employee Lodge cuts transport costs.", .{});
}

fn nearest(s: *const Sim, q: advice.Ask, e: *Exchange, i: ?u16) void {
    const data = s.catalog.?.data();
    var built: u32 = 0;
    var down: u32 = 0;
    var active: u32 = 0;
    var guard: u32 = 0;
    var best: f64 = std.math.inf(f64);
    var nearest_offline = false;
    var name: Text = if (i) |j| data.buildings[j].name else "buildings";
    for (s.buildings.rows.items) |lot| {
        if (i != null and lot.kind != i) continue;
        built += 1;
        down += @intFromBool(lot.broken);
        if (e.intent == .security) for (s.ops.actors.items) |*guard_actor| {
            const post = guard_actor.duty.post;
            if (post.role != .guard or post.slot != 0) continue;
            const office = s.buildings.get(post.lot) orelse continue;
            if (security.covers(office, lot, 70)) {
                guard += 1;
                break;
            }
        };
        active += @intFromBool(lot.ready <= s.time.tick and !lot.broken);
        if (e.intent == .broken and !lot.broken) continue;
        const target = advice.Target{ .kind = .building, .id = lot.id };
        const pos = target.position(s) orelse continue;
        const dx = pos[0] - q.x;
        const dz = pos[1] - q.z;
        const distance = dx * dx + dz * dz;
        if (distance >= best) continue;
        best = distance;
        e.target = target;
        nearest_offline = lot.broken or lot.ready > s.time.tick;
        name = lot.definition(data).name;
    }
    if (e.intent == .security) {
        if (i == null) e.add("We employ {d} guards. A staffed Security Post deters theft near busy businesses. ", .{economy.projected(s).filled.get(.security)});
        const totals = &s.ops.services.totals;
        e.add("{d} of {d} {s} entrances are within 70 tiles of a staffed guard post. We recorded {d} thefts costing ${d} and prevented {d}.", .{ guard, built, if (i == null) @as(Text, "building") else name, totals.thefts, totals.losses, totals.prevented });
        if (guard < built) e.add(" Place a Security Post near a busy shop, restaurant or hotel.", .{});
        return;
    }
    if (e.intent == .interiors) {
        const key = if (i) |idx| data.buildings[idx].id else "";
        if (eq(u8, key, "viewing_dome") or eq(u8, key, "dome_entrance")) return e.add("Reach the dome through its entrance outside the fence. The tunnel connects the two.", .{});
        if (i != null) {
            if (eq(u8, key, "food_stand") or eq(u8, key, "drinks_stand"))
                return e.add("The {s} serves from the path. Walk up to the counter and use the order prompt. Restaurants have indoor dining rooms.", .{name});
            const inside = @import("content").rooms.find(key) != null;
            e.add("The {s} {s}. ", .{ name, if (inside) @as(Text, "has an interior") else "is an outdoor facility" });
            if (!inside) return;
        }
        e.add("In walk mode approach the entrance and use the doorway prompt. Walk back to the door to leave.", .{});
        if (q.labels) |k| e.add(" Press {s} when the exit prompt appears.", .{k.use});
        return;
    }
    if (e.intent == .broken) {
        e.add("{d} of {d} sites are broken. ", .{ down, built });
        if (down == 0) return e.add("No repairs are needed here.", .{});
        const lot = s.buildings.get(e.target.id) orelse return;
        if (!@import("adviser_safety.zig").needsContractor(s, lot)) {
            if (s.ops.repairing(lot.id)) {
                e.add("The {s} already has a repair order. ", .{name});
            } else e.add("Our mechanics will take care of the {s}. ", .{name});
            return e.add("It's {d:.0} m from here.", .{@sqrt(best)});
        }
        e.add("A mechanic can help, or a contractor costs ${d}. ", .{data.settings.contractor_cost});
        const cards = advice.list(s, .dave);
        for (cards.items()) |*card| if ((card.issue == .repairs and card.target.id == e.target.id) or card.issue == .contracts) {
            if (card.issue == .contracts) e.add("{s} ", .{card.line.text()});
            e.advice = card.id();
            break;
        };
    } else if (i != null) {
        if (built == 0) e.add("There is no {s} here yet. ", .{name}) else e.add("{s} has {d} sites, {d} in working order. ", .{ name, built, active });
    } else e.add("There are {d} buildings, {d} broken and {d} under construction. ", .{ built, down, built - active - down });
    if (built == 0 and i != null) {
        const cost = economy.buildCost(data, &s.buildings, i.?);
        e.add("One costs ${d}. ", .{cost});
        if (s.research) |*r| r.checkUnlock(data, data.buildings[i.?].id) catch {
            e.add("Unlock it in Engineering first.", .{});
            e.panel = .research;
        };
    }
    if (e.target.kind != .none) e.add("The nearest {s} is {d:.0} m from here{s}.", .{ name, @sqrt(best), if (nearest_offline) @as(Text, ", currently unavailable") else "" });
}

fn fences(s: *const Sim, e: *Exchange) void {
    const data = s.catalog.?.data();
    const bytes = s.input.map;
    var reader = std.Io.Reader.fixed(bytes);
    const h = reader.takeStruct(@import("../../world/world.zig").Header, .little) catch return;
    const plane = @import("../staff/operation_fence.zig").Planes.fromHeader(bytes, h);
    const length = plane.len;
    const strengths = @import("../../world/edit_fence.zig").health;
    var basic: u32 = 0;
    var strong: u32 = 0;
    var gaps: u32 = 0;
    var damage: u32 = 0;
    for (0..2 * length) |i| {
        const hp = plane.health(i);
        if (hp == 0) continue;
        const k = plane.kinds[i];
        if (hp > 0) {
            if (k == 0) basic += 1 else strong += 1;
            if (hp >= strengths[k]) continue;
            damage += 1;
        } else gaps += 1;
        if (e.target.kind == .none or hp < 0) {
            const stride = h.n + @as(u32, @intFromBool(i >= length));
            e.target = .{ .kind = .cell, .id = @intCast(@min(h.n - 1, i % length % stride) + h.n * @min(h.n - 1, i % length / stride)) };
        }
    }
    if (e.intent == .gates) {
        e.add("Gates are two sections wide. We have {d} manual gate records and {d} open sections. A gate allows staff and vehicles through without opening the whole enclosure to animals. Keep roads clear on both sides.", .{ h.hand, h.opened });
    } else {
        e.add("{d} basic and {d} high-security fence sections. {d} damaged, {d} gaps. Close the loop around a pen. Basic sections cost ${d}. High-security sections cost ${d} and hold {d} against {d} for basic ones.", .{ basic, strong, damage, gaps, data.settings.cost_fence, 3 * @as(u64, data.settings.cost_fence), strengths[1], strengths[0] });
        if (e.intent == .how_fences) {
            var names = false;
            for (data.species) |sp| {
                if (sp.security == 0) continue;
                e.add("{s}{s}", .{ if (names) @as(Text, ", ") else " Only high-security fences can hold ", sp.name });
                names = true;
            }
            if (names) e.add(".", .{});
        }
        const list = advice.list(s, .dave);
        for (list.items()) |*card| if (card.issue == .fence_repair or (card.issue == .fence and damage + gaps == 0)) {
            e.advice = card.id();
            e.target = card.target;
            e.add(" {s}", .{card.line.text()});
            return;
        };
        if (gaps + damage > 0) e.add(" A mechanic can mend reachable sections. You can also drag the matching fence over damaged or missing sections.", .{});
    }
}

fn describe(s: *const Sim, e: *Exchange, i: u16) void {
    const data = s.catalog.?.data();
    const b = &data.buildings[i];
    e.add("{s} occupies {d} by {d} tiles. {s} ", .{ b.name, b.size[0], b.size[1], b.desc });
    const door = if (b.kind == .dome) data.buildingById("dome_entrance") orelse b else b;
    if (door.view) |v| e.add("The viewing range is {d:.0} m and excitement is multiplied by {d:.1}. ", .{ v.range, v.bonus });
    if (b.balloon) |ride| e.add("Each flight takes {d} parties up {d:.0} m. ", .{ ride.parties, ride.altitude });
    quote(s, e);
}

pub fn answer(s: *const Sim, q: advice.Ask, a: *const Analysis, e: *Exchange) void {
    const data = s.catalog.?.data();
    const i = kind(s, e);
    if (i) |idx| {
        if (e.intent == .income) return takings(s, a, e, idx);
        if (e.intent == .prices) return prices(s, e, idx);
    }
    if (i != null and a.any("afford cost costs costed buy build price prices upkeep much") and !a.any("ticket charge sell charging menu rent worth unlock")) {
        return quote(s, e);
    }
    if (i != null and a.any("where nearest closest many have built location find show")) e.intent = .buildings;
    if (a.any("patrol guard guards covered theft security") and e.intent != .buildings and e.intent != .staff and e.intent != .how_fences and e.intent != .fences) e.intent = .security;
    if (a.any("enter inside interior indoors")) e.intent = .interiors;
    switch (e.intent) {
        .prices => if (i) |idx| prices(s, e, idx) else fees(s, e),
        .fee => fees(s, e),
        .staff, .how_staff => staff(s, a, e),
        .lodges => lodges(s, e),
        .money, .costs, .income, .how_money => accounts(s, a, e),
        .fences, .gates, .how_fences => fences(s, e),
        .buses => {
            const ops = &s.ops.stats;
            const bill = economy.projected(s);
            e.add("We have {d} bus stops, {d} depots and {d} drivers. There have been {d} boardings, {d} staff trips and {d} missed stops. Link stops by road, leave room for turns and provide a path at each stop.", .{ s.buildings.count(data, .bus_stop, s.time.tick), s.buildings.count(data, .bus_depot, s.time.tick), bill.filled.get(.bus_depot), ops.boardings, ops.bus_staff, ops.missed });
        },
        .building_info => {
            if (a.has("park") and a.any("close shut reopen")) {
                e.panel = .report;
                if (@import("../missions/story.zig").shut(s)) return e.add("The park stays closed until Moby is dealt with. Check Goals for the next step.", .{});
                if (a.has("reopen")) return e.add("Use Park & Tickets to open the gates once you have a headquarters, a finished entrance and a dinosaur safely on exhibit.", .{});
                return e.add("Close the park in Park & Tickets. New arrivals stop, day visitors head home and hotel guests stay.", .{});
            }
            if (i) |idx| describe(s, e, idx) else e.add("Name a building for its price, upkeep or use. I can also find the nearest one.", .{});
        },
        else => nearest(s, q, e, i),
    }
}
