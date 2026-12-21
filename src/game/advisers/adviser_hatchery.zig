//! Paula considers every waiting hatchling separately. For the next
//! purchase, include eggs already ordered and animals awaiting release.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const advice = @import("advisers.zig");
const exhibits = @import("../visitors/exhibits.zig");
const review = @import("adviser_review.zig");
const Text = []const u8;

const Count = struct {
    living: u32 = 0,
    pending: u64 = 0,
    showing: bool = false,
    home: i32 = -1,
    kin: u16 = 0,
};

const Choice = struct {
    index: u16 = 0,
    score: f64 = 0,
    gain: f64 = 0,
};

pub fn survey(s: *const Sim, list: *advice.List, table: *const exhibits.State, reserve: i64) void {
    const data = s.catalog.?.data();
    const research = if (s.research) |*r| r else return;
    var counts: [256]Count = @splat(.{});
    for (data.species, 0..) |sp, i| {
        const n = s.buildings.waiting[i];
        if (n == 0) continue;
        counts[i].pending = n;
        const singular = n == 1;
        list.add(.release, @intCast(i), 2, .{}, .{ .release = @intCast(i) }, 0, "{d} {s} hatchling{s} waiting in the hatchery. Choose Release and right-click inside a suitable enclosure.", .{ n, sp.name, if (singular) @as(Text, " is") else "s are" });
    }
    const herd = &s.population.?.herd;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD)) continue;
        const count = &counts[herd.plans[i].wild.species];
        count.living += 1;
        if (d.has(park.spatial.CARRIED)) continue;
        const card = table.animal(i) orelse continue;
        if (!card.on_display) continue;
        count.showing = true;
        const band = @import("../dinosaurs/breeding.zig").bandFor(herd, i) orelse continue;
        if (band.size > count.kin) {
            count.kin = band.size;
            count.home = card.region;
        }
    }
    for (s.buildings.rows.items) |*lot| {
        if (lot.definition(data).kind != .hatchery) continue;
        for (lot.eggs) |maybe| if (maybe) |egg| {
            counts[egg.species].pending +|= 1;
        };
    }
    var best = Choice{};
    for (data.species, 0..) |sp, i| {
        if (s.economy.?.cash < @as(i64, sp.cost) + reserve) continue;
        research.canHatch(data, i) catch continue;
        const have = counts[i].living +| counts[i].pending;
        const score: f64 = if (have == 0) 3 + sp.wow else if (have < sp.social[0]) 2 + 0.5 * sp.wow else continue;
        if (score > best.score) best = .{ .index = @intCast(i), .score = score };
    }
    if (best.score == 0) {
        if (!s.buildings.open) return;
        best = another(s, table, &counts, reserve);
        if (best.score == 0) return;
    }
    if (review.building(s, "hatchery") == null) {
        if (@import("../progression/progress.zig").hasEntrance(s)) review.suggest(s, list, .hatchery, "hatchery", 1, "New species are ready to hatch.");
        return;
    }
    const i = best.index;
    const sp = data.species[i];
    _ = @import("../buildings/construction.zig").incubator(s, sp.id) catch return;
    var note = advice.Buffer(324){};
    if (best.gain != 0) {
        note.formatInto("Another {s} could attract about {d:.0} more guests when grown. Its exhibit has room.", .{ sp.name, best.gain });
    } else if (counts[i].living +| counts[i].pending > 0) {
        note.formatInto("{s} wants company. It's happier with at least {d} of its kind.", .{ sp.name, sp.social[0] });
    } else {
        note.formatInto("Hatch a new species for our guests. Prepare an enclosure for {s} first.", .{sp.name});
    }
    if (sp.security != 0) note.add(" It needs high-security fences.");
    if (sp.aquatic) note.add(" Provide a large pond inside the fence.") else if (sp.flies) note.add(" Stock its pond with fish and keep rangers ready. Hungry flyers can leave to hunt.") else if (sp.diet == .carnivore) {
        note.add(" Keep it away from herbivores and supply a Livestock Feeder.");
        if (sp.social[0] > 1) note.add(" Hatch a companion soon.");
        if (s.buildings.count(data, .ranger, s.time.tick) == 0) note.add(" Build a Ranger Station in case it escapes.");
    }
    const hours = @max(1, @round(data.settings.incubation * 16 / data.settings.day_length));
    list.scored(.hatch, i, if (counts[i].showing) 1 else 2, best.score, .{}, .{ .incubate = i }, sp.cost, "{s} An egg costs ${d} and hatches in about {d:.0} park hour{s}.", .{ note.text(), sp.cost, hours, if (hours == 1) @as([]const u8, "") else "s" });
}

// Same guest capacity curve as the admissions report. The ecology survey
// already knows the largest group and the room used by its pen and nests.
fn another(s: *const Sim, table: *const exhibits.State, counts: *const [256]Count, reserve: i64) Choice {
    const data = s.catalog.?.data();
    const arrivals = @import("../visitors/visitor_arrivals.zig");
    var details = arrivals.Highlights{};
    const now = @import("../visitors/visitor_people.zig").withCards(s, table, &details);
    var best = Choice{};
    for (data.species, 0..) |sp, i| {
        const count = counts[i];
        if (count.home < 0 or count.pending +| count.kin >= sp.social[1] or sp.cost == 0 or s.economy.?.cash < @as(i64, sp.cost) + reserve) continue;
        s.research.?.canHatch(data, i) catch continue;
        const pen = s.population.?.herd.ecology.pens.get(count.home) orelse continue;
        const available = pen.cells + pen.pool -| pen.space;
        if (available < (count.pending + 1) * sp.space) continue;
        const card = table.card(count.home) orelse continue;
        var base = now;
        base.attraction += sp.wow * card.draw() * details.variety;
        const forecast = arrivals.scale(data, &s.economy.?.prices, details.entrances, s.visits.rating(), now.market_factor, base);
        const gain = forecast.plain * forecast.ease - now.plain * now.ease;
        if (gain < 2) continue;
        const score = 1 + gain * 1000 / @as(f64, @floatFromInt(sp.cost));
        if (score > best.score) best = .{ .index = @intCast(i), .score = score, .gain = gain };
    }
    return best;
}
