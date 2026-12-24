//! Moves the grazing ground of goats and pigs on their journeys in a reserve
//! (Matt, 2026-12-24: "You need to apply common sense on this sort of
//! thing"). When a herd sets out and where to is decided by the dinosaurs'
//! own rules (`dinosaurs/trek.zig`). On other days its leader chooses the ground
//! nearby (`stock_day.lead`), and members keep to it (`stock_routine.rejoin`).
const park = @import("park");
const an = park.animals;
const SF = an.SF;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Band = @import("../dinosaurs/ecology.zig").Band;
const territory = @import("../dinosaurs/territory.zig");
const trek = @import("../dinosaurs/trek.zig");
const herds = @import("stock_bands.zig");

/// Once a second, right after the herds were counted (`Bands.gather`).
pub fn census(b: *Batch, tick: u64) !void {
    const k = b.kernel;
    if (!k.env.reserve or b.ecology.species.len == 0) return;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.region < 0 or !(a.band >= 1) or a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
        // A herd that has just parted or merged waits for the next count.
        const group = b.stock.bands.groups.get(herds.key(a)) orelse continue;
        if (group.first != i or group.count == 0) continue;
        if (herdOf(b, i, group.count)) |band| try refresh(b, &band, tick);
    }
}

/// The herd that begins at row `first`, led by its oldest, which has the
/// lowest number. (Ages move on in steps, so those of littermates keep
/// overtaking each other.) An animal the
/// player controls goes its own way.
pub fn herdOf(b: *const Batch, first: usize, count: usize) ?Band {
    const k = b.kernel;
    const one = k.stockRow(first);
    var band: Band = .{ .livestock = true, .region = @intFromFloat(one.region), .first = first };
    var row = first;
    for (0..count) |_| {
        const a = k.stockRow(row);
        if (herds.together(a, one) and !a.has(SF.SF_CONTROLLED)) {
            band.size += 1;
            if (band.lead == null or a.number < k.stockRow(band.lead.?).number) band.lead = row;
        }
        row = b.stock.bands.links.items[row];
    }
    return if (band.lead == null) null else band;
}

pub fn refresh(b: *Batch, band: *const Band, tick: u64) !void {
    const k = b.kernel;
    const g = an.Ground.now();
    const lead = k.stockRow(band.lead.?);
    const number: u32 = @intFromFloat(lead.band);
    var post = cellAt(g, lead.anchor_x, lead.anchor_z);
    // The ground was dug up or flooded under the herd.
    if (!territory.valid(g, post, band.region)) post = cellAt(g, lead.x, lead.z);
    if (!territory.valid(g, post, band.region)) return;
    if (try trek.follow(b, g, band, post)) |next| {
        var at: park.map.Point = .{ .x = lead.anchor_x, .y = 0, .z = lead.anchor_z };
        if (next != cellAt(g, at.x, at.z)) at = g.m.cellCenter(@rem(next, g.n()), @divTrunc(next, g.n()));
        var row = band.first.?;
        while (true) {
            const a = k.stockRow(row);
            if (herds.together(a, lead)) {
                a.anchor_x = at.x;
                a.anchor_z = at.z;
                a.put(SF.SF_ANCHOR, true);
            }
            const following = b.stock.bands.links.items[row];
            if (following == row) return;
            row = following;
        }
    }
    const since, _ = territory.turn(number, tick, false);
    if (since != 0) return;
    var rng = park.rng.at(park.world.get().seed, number, tick, 0x6c616e64);
    if (!trek.migrate(b, g, band, post, &rng)) _ = trek.outing(b, g, band, post, false, &rng);
}

fn cellAt(g: an.Ground, x: f64, z: f64) i32 {
    const c = g.m.cellOf(x, z);
    return if (g.m.inBounds(c.x, c.z)) @intCast(g.m.index(c.x, c.z)) else -1;
}

test {
    _ = @import("stock_trek_test.zig");
}
