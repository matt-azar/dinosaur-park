//! Dave's guest figures come from the same visitor, weather, publicity and
//! review records used by the simulation. No surveying RNG is advanced.
const std = @import("std");
const park = @import("park");
const g = park.guests;
const Sim = @import("../simulation/simulation.zig").Simulation;
const advice = @import("advisers.zig");
const feedback = @import("../visitors/visitor_feedback.zig");
const people = @import("../visitors/visitor_people.zig");
const services = @import("../visitors/services.zig");
const economy = @import("../economy/economy.zig");
const market = @import("../economy/marketing.zig");
const promotion = @import("adviser_market.zig");
const Analysis = @import("questions.zig").Analysis;
const Exchange = advice.Exchange;
const Text = []const u8;

// Only offer a seven-day order from a reply about that same audience
// and duration. A request for three days still opens the ordinary controls.
fn linkPromotion(s: *const Sim, e: *Exchange, issue: advice.Issue, audience: ?market.Audience) void {
    const cards = advice.list(s, .dave);
    for (cards.items()) |*item| {
        if (item.issue != issue) continue;
        if (audience) |a| if (item.action.campaign != a) continue;
        e.advice = item.id();
        e.add(" {s}", .{item.line.text()});
        return;
    }
}

fn marketing(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    const data = s.catalog.?.data();
    const m = &s.visits.market;
    const day = economy.dayTicks(data);
    const tick = s.time.tick;
    e.panel = .marketing;
    if (a.any("mascot mascots merchandise souvenirs")) {
        if (m.mascot) |i| e.add("{s} is our mascot. Its pull is {d:.0}% of the most watched species. ", .{ data.species[i].name, m.mascotPull() * 100 });
        if (promotion.mostPopular(s)) |i| e.add("{s} gets the most attention. ", .{data.species[i].name});
        e.add("Choose a species on display for ${d}. A Souvenir Shop sells the merchandise.", .{market.mascot_cost});
        linkPromotion(s, e, .mascot, null);
        return;
    }
    if (a.any("billboard billboards sign signs")) {
        const n = s.buildings.count(data, .billboard, tick);
        const board = data.buildingById("billboard") orelse return e.add("This park has no billboards available.", .{});
        e.add("Our {d} billboards add {d:.1}% to demand. The next one costs ${d} and would raise the total to {d:.1}%. Each one adds less.", .{ n, 100 * market.billboardDraw(n), board.cost, 100 * market.billboardDraw(n + 1) });
        return;
    }
    if (a.any("launch launches announce announcement")) {
        if (m.launch) |l| e.add("{s} has a launch on day {d}. {s}", .{ l.item.name(data), l.day, if (l.item.ready(s)) @as(Text, "It's ready.") else "It still needs to be on display by that morning." }) else e.add("Announce a new attraction or species {d} days ahead for ${d}. Have it ready by launch morning for 50% more visitors and favorable press. A missed launch costs 10 reputation points.", .{ market.launch_lead, market.launch_cost });
        linkPromotion(s, e, .launch, null);
        return;
    }
    if (a.any("headlines news papers reputation press publicity")) {
        e.add("Reputation is {d:.0}/100 ({s}), tending toward {d:.0}. ", .{ m.reputation, m.ratingWord(), m.target });
        var j: usize = m.press.len;
        var n: u8 = 0;
        while (j != 0 and n < 3) {
            j -= 1;
            const news = m.press[j] orelse continue;
            var buf: [300]u8 = undefined;
            e.add("Day {d}, {s} ({s}{d}). ", .{ news.day, promotion.headline(s, news, &buf) catch continue, if (news.event.delta() > 0) @as(Text, "+") else "", news.event.delta() });
            n += 1;
        }
        if (n == 0) e.add("Nothing has reached the papers yet.", .{});
        if (m.reputation < 35) linkPromotion(s, e, .campaign, null);
        return;
    }
    const audiences = [_]Text{ "family families children kids", "thrill thrills thrillseekers thrillseeking", "nature natural lovers", "learner learners students educational", "seniors senior elderly", "wealthy rich luxury" };
    for (market.audiences, audiences) |row, aliases| {
        if (!a.any(aliases)) continue;
        const duration = a.firstNumber() orelse 7;
        if (duration != 3 and duration != 7 and duration != 14) return e.add("Campaigns last 3, 7 or 14 days. {s} costs ${d} a day.", .{ row.name, market.price(row, market.reach(s)) });
        const daily = market.price(row, market.reach(s));
        e.add("{s} costs ${d} a day, ${d} over {d} days. We pay at the start and each morning while active. A partial day can add a payment. ", .{ row.name, daily, duration * daily, duration });
        if (m.running(row.id, tick)) e.add("The current run has {d} days left at {d:.0}% strength.", .{ m.daysLeft(row.id, tick, day), 100 * m.strength(row.id, tick, day) }) else if (!s.buildings.open) e.add("Open the park first.", .{}) else e.add("It can bring up to {d:.0}% more visitors after half a day.", .{100 * row.draw});
        if (duration == 7) linkPromotion(s, e, .campaign, row.id);
        return;
    }
    e.add("We spend ${d} a day on campaigns. Reputation is {d:.0}/100. Marketing multiplies attendance by {d:.2}. ", .{ m.cost(tick, market.reach(s)), m.reputation, market.drawFactor(s) });
    if (a.any("campaigns campaign advertising ads advertise")) for (market.audiences) |row| e.add("{s} ${d} per day. ", .{ row.name, market.price(row, market.reach(s)) });
    if ((a.firstNumber() orelse 7) == 7) linkPromotion(s, e, .campaign, null);
}

fn reviews(s: *const Sim, e: *Exchange) void {
    const v = &s.visits;
    const stats = v.feedback.summary();
    if (v.rating()) |score| e.add("The rating is {d:.2} stars from the last {d} reviews. ", .{ 5 * score, v.stats.recent_count }) else {
        e.add("Guests rate us on the way out. No reviews yet. ", .{});
        if (e.intent == .rating or e.intent == .how_rating) e.add("Dinosaur sightings contribute up to 2.25 stars, amenities up to one and admission value up to half a star.", .{});
        return;
    }
    if (e.intent == .praise) {
        e.add("In {d} reviews, {d} praised dinosaurs, {d} the scenery, {d} a tour and {d} the museum. {d} gave five stars.", .{ stats.count, stats.said(.dinosaurs), stats.said(.scenery), stats.said(.tour), stats.said(.museum), stats.stars[4] });
        return;
    }
    const hints = (feedback.Report{ .tick = s.time.tick, .due = s.time.tick + 1, .staff = services.surveyors(s), .summary = stats }).advice();
    if (hints.len == 0) e.add("No strong pattern of complaints. Keep paths close to exhibits and space amenities around the park.", .{}) else {
        var detail: [128]u8 = undefined;
        for (hints.rows[0..@min(3, hints.len)]) |h| e.add("About {d:.2} stars lost. {s} ", .{ h.stars, stats.remedy(h.problem, &detail) });
    }
    if (e.intent == .complaints) e.add("Of {d} reviews, {d} mention the ticket price and {d} mention queues.", .{ stats.count, stats.said(.expensive), stats.said(.queue) });
}

fn linkService(s: *const Sim, e: *Exchange, medical: bool) void {
    const cards = advice.list(s, .dave);
    for (cards.items()) |*item| {
        if (item.issue != .needs or item.action != .build or item.key >= 300) continue;
        const def = &s.catalog.?.data().buildings[item.action.build];
        if ((def.kind == .clinic) != medical) continue;
        e.advice = item.id();
        e.target = item.target;
        e.add(" {s}", .{item.line.text()});
        break;
    }
}

fn needs(s: *const Sim, e: *Exchange) void {
    var hungry: u32 = 0;
    var thirsty: u32 = 0;
    var tired: u32 = 0;
    var restroom: u32 = 0;
    var queue: u32 = 0;
    var longest: u32 = 0;
    for (s.visits.parties.items) |*party| {
        if (party.phase == .queuing) {
            queue += party.size;
            const elapsed: u32 = @intCast(@min(std.math.maxInt(u32), (s.time.tick - party.queued) / @import("../../integration/clock.zig").HZ));
            if (elapsed >= longest) {
                e.target = .{ .kind = .building, .id = party.goal.lot };
                longest = elapsed;
            }
        }
        for (party.members[0..party.size]) |person| {
            const row = s.visitors.kernel.d[person.handle.index * g.ROW ..][0..g.ROW];
            hungry += @intFromBool(row[g.HUNGER] > 0.65);
            thirsty += @intFromBool(row[g.THIRST] > 0.65);
            tired += @intFromBool(row[g.ENERGY] < 0.35);
            restroom += @intFromBool(row[g.BLADDER] > 0.65);
        }
    }
    if (e.intent == .crowding) {
        const path_count: f64 = @floatFromInt(@max(8, s.visits.reachable.items.len));
        const density = @as(f64, @floatFromInt(s.visits.count())) / path_count;
        e.add("We have {d:.1} guests per path tile. They start to mind above 2.5. ", .{density});
        if (@import("adviser_services.zig").busiest(s, false)) |here| {
            e.add("The busiest paths have {d} guests in a 32 m square. ", .{here.guests});
            e.target = here.target;
        }
        const stats = s.visits.feedback.summary();
        const percent = 100 * @as(f64, @floatFromInt(stats.said(.crowded))) / @as(f64, @floatFromInt(@max(1, stats.count)));
        if (percent >= 3) {
            e.add("{d:.0}% of recent guests complained of crowds. Widen paths or spread out attractions. ", .{percent});
        } else if (density <= 2.5) e.add("Crowding is not hurting us. ", .{});
        e.add("Guests queuing: {d}. Longest current wait: {d} game seconds.", .{ queue, longest });
        const cards = advice.list(s, .dave);
        for (cards.items()) |*item| {
            if (item.issue == .crowd) e.advice = item.id();
        }
        return;
    }
    e.add("Among {d} guests, {d} are hungry, {d} thirsty, {d} tired and {d} need a restroom. Place stalls, benches and toilets along busy paths so nobody has to walk more than 90 m for service.", .{ s.visits.count(), hungry, thirsty, tired, restroom });
    linkService(s, e, false);
    if (e.intent == .how_needs) e.add(" Check the Unmet needs map for gaps in service.", .{});
}

fn scenery(s: *const Sim, e: *Exchange) void {
    const data = s.catalog.?.data();
    var gardens: u32 = 0;
    var unkempt: u32 = 0;
    var statues: u32 = 0;
    for (s.buildings.rows.items) |lot| {
        if (lot.ready > s.time.tick) continue;
        const b = lot.definition(data);
        if (b.scenery == .garden) {
            gardens += 1;
            if (services.gardenCare(s, lot.id) < 0.5) {
                unkempt += 1;
                e.target = .{ .kind = .building, .id = lot.id };
            }
        } else if (b.kind == .decor) statues += 1;
    }
    const bill = economy.projected(s);
    e.add("We have {d} gardens and {d} other decorations. {d} gardens need tending. There are {d} gardeners. Keep gardens near guest paths and give the Landscaping Shed road access.", .{ gardens, statues, unkempt, bill.filled.get(.landscaping) });
}

fn safety(s: *const Sim, e: *Exchange) void {
    e.panel = .staff;
    const data = s.catalog.?.data();
    const stats = &s.ops.stats;
    const totals = &s.ops.services.totals;
    if (e.intent == .how_medical) {
        e.add("{d} First Aid clinics and {d} helipads are ready. A nearby paramedic can treat a visitor. Keep an unobstructed path to the clinic. A helicopter can reach distant patients. {d} cases have been treated and {d} evacuated.", .{ s.buildings.count(data, .clinic, s.time.tick), s.buildings.count(data, .helipad, s.time.tick), stats.treated, totals.evacuated });
        linkService(s, e, true);
    } else {
        const bill = economy.projected(s);
        if (totals.lost == 0) e.add("No guest has been killed since we opened. ", .{}) else if (totals.lost == 1) e.add("One guest has died since we opened. ", .{}) else e.add("{d} guests have died since we opened. ", .{totals.lost});
        var loose: usize = 0;
        const pop = &s.population.?;
        for (pop.herd.kernel.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const handle = pop.registry.handle(.dinosaur, i) orelse continue;
            loose += @intFromBool(@import("../wildlife/wildlife.zig").escaped(s, handle));
        }
        if (loose > 0) e.add("{d} {s} loose. ", .{ loose, if (loose == 1) @as([]const u8, "dinosaur is") else "dinosaurs are" });
        e.add("Treated by paramedics: {d}. Airlifted: {d}. ", .{ stats.treated, totals.evacuated });
        const open = s.ops.cases.rows.items.len;
        if (open == 1) e.add("There is 1 open case. ", .{}) else e.add("There are {d} open cases. ", .{open});
        e.add("We have {d} guards, {d} rangers and {d} First Aid clinics. {d} incidents recorded, {d} resolved, {d} expired. {d} recent reviews mention safety.", .{ bill.filled.get(.security), bill.filled.get(.ranger), s.buildings.count(data, .clinic, s.time.tick), stats.incidents, stats.resolved, stats.expired, s.visits.feedback.summary().said(.unsafe) });
        const cards = advice.list(s, .dave);
        for (cards.items()) |*item| if (item.issue == .close or item.issue == .escape or item.issue == .illness or item.issue == .safety) {
            e.target = item.target;
            e.advice = item.id();
            e.add(" {s}", .{item.line.text()});
            break;
        };
    }
}

fn excite(s: *const Sim, e: *Exchange) void {
    const d = people.report(s);
    e.add("{d} animals from {d} species are on display. Only animals in an enclosed exhibit with a nearby public view count. Run paths within 40 m of the fence. Trees and hills can block the view. Add a viewing platform, tower or dome.", .{ d.displayed, d.species });
    const cards = advice.list(s, .dave);
    for (cards.items()) |*item| if (item.issue == .hidden or item.issue == .exhibit or item.issue == .viewing) {
        e.add(" {s}", .{item.line.text()});
        e.advice = item.id();
        e.target = item.target;
        break;
    };
}

pub fn answer(s: *const Sim, a: *const Analysis, e: *Exchange) void {
    e.panel = .feedback;
    const v = &s.visits;
    switch (e.intent) {
        .marketing => marketing(s, a, e),
        .rating, .complaints, .praise, .how_rating => reviews(s, e),
        .how_excite => excite(s, e),
        .scenery => scenery(s, e),
        .safety, .how_medical => safety(s, e),
        .litter => {
            e.panel = .staff;
            if (v.litter.items.len > 0) e.target = .{ .kind = .cell, .id = @intCast(v.litter.items[0].cell) };
            e.add("There are {d} pieces of litter, {d} cleaners and {d} recent comments about dirt. Cleaners have swept up {d} pieces so far. Place a Cleaning Hut near busy food stalls.", .{ v.litter.items.len, services.cleaners(s), v.feedback.summary().said(.dirty), s.ops.stats.swept });
        },
        .needs, .how_needs, .crowding => needs(s, e),
        .guests => {
            const d = people.report(s);
            const mix = promotion.mix(s);
            e.add("The park is {s}. {d} guests are here now, with room for about {d}. We have admitted {d} in total. {d} are children and {d} seniors. ", .{ if (s.buildings.open) @as(Text, "open") else "closed", v.count(), d.cap, v.stats.admissions, mix.kids, mix.seniors });
            if (!s.buildings.open) e.add("Open the entrance after preparing an exhibit.", .{}) else if (d.displayed == 0) excite(s, e) else e.add("At current demand expect about {d:.1} arrivals per game minute before reaching capacity. The ticket price multiplies arrivals by {d:.2}, marketing by {d:.2} and the weather by {d:.2}.", .{ d.rate * 60, d.price_factor, d.market_factor, d.storm_factor });
        },
        else => unreachable,
    }
}
