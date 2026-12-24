//! Reserve animals range around their band's shared ground. Keep its
//! cell on every member so a lost leader or a mid-census save cannot
//! displace the family. Park animals still keep private patrol posts.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const Batch = @import("dinos.zig").DinoBatch;
const Band = @import("ecology.zig").Band;
const Bio = @import("ecology.zig").Bio;
const Rng = park.rng.Rng;
const Routine = @import("behavior.zig").Routine;
const niche = @import("../wildlife/niche.zig");
const memory = @import("memory.zig");
const risk = @import("risk.zig");
const trek = @import("trek.zig");
const explore = @import("explore.zig");
const hz = @import("../../integration/clock.zig").HZ;

pub const Range = struct { x: i64, z: i64, reach: i32 };

/// An exhausted local food supply is a reason to leave the home patch.
/// Keep the destination through repeated decisions, but recheck food,
/// water and danger first so a real opportunity interrupts the search.
pub fn rangeFar(r: *Routine) !bool {
    const d = r.d;
    if (@import("behavior.zig").state(d) == .patrol and d.prowl_t > 0 and !r.plan.route.empty()) return true;
    if (d.has(sp.CARNIVORE) and r.turn.searches > 0) if (huntingGround(r.turn.batch, r.g, r.id, r.region)) |cell| {
        if (try r.routeTo(cell, .patrol)) {
            d.prowl_t = 20;
            return true;
        }
    };
    const b = r.turn.batch;
    for (0..8) |_| {
        if (r.turn.searches == 0) break;
        // Rather where its band has not been lately.
        const goal = explore.pick(b, r.g, memory.dinosaur(b, r.id), r.region, d.x, d.z, .{ .least = 25, .most = 60, .must = true }, &r.rng) orelse continue;
        if (try r.routeTo(goal, .patrol)) {
            d.prowl_t = 20;
            return true;
        }
    }
    return false;
}

/// Where the band of this hunter remembers a kill, the clearest and nearest.
/// It came to nothing if it is there already, and that place fades.
fn huntingGround(b: *Batch, g: an.Ground, i: usize, region: i32) ?i32 {
    const d = b.kernel.dinoRow(i);
    const tick = park.world.get().tick;
    var best: ?i32 = null;
    var top: f64 = 0;
    for (memory.of(b, memory.dinosaur(b, i))) |*p| {
        if (p.kind != .prey) continue;
        const gap = an.hyp(p.x - d.x, p.z - d.z);
        if (gap < 25) {
            p.strength = p.now(tick) * 0.5;
            p.tick = tick;
            continue;
        }
        const score = p.now(tick) / (1 + gap / 150);
        const c = g.m.cellOf(p.x, p.z);
        if (score <= top or p.now(tick) < memory.faint or !g.m.inBounds(c.x, c.z)) continue;
        const cell: i32 = @intCast(g.m.index(c.x, c.z));
        if (!valid(g, cell, region)) continue;
        top = score;
        best = cell;
    }
    return best;
}

pub fn valid(g: an.Ground, cell: i32, region: i32) bool {
    if (cell < 0 or region < 0) return false;
    const x = @rem(cell, g.n());
    const z = @divTrunc(cell, g.n());
    return g.m.regionOf(x, z) == region and g.m.isWalkable(x, z);
}

pub fn offset(rng: *Rng, reach: i32) i32 {
    return @as(i32, @intCast(rng.below(@intCast(reach * 2 + 1)))) - reach;
}

// Probe only the local index. Count each neighboring herd once even
// if a large family has gathered at the same drinking spot.
pub fn spacing(b: *Batch, g: an.Ground, lead: usize, x: i32, z: i32, hunter: bool) f64 {
    const here = g.m.cellCenter(x, z);
    const w = &b.plans[lead].wild;
    const reach: f64 = if (hunter) 60 else 20;
    var neighbors = b.kernel.index.near(here.x, here.z, reach * g.cell());
    var score: f64 = if (hunter) reach else 0;
    var seen: [32]u32 = undefined;
    var count: usize = 0;
    for (0..128) |_| {
        const other = neighbors.next() orelse break;
        if (other.kind() != sp.DINO or other.flags & (sp.DEAD | sp.CARRIED) != 0) continue;
        const p = &b.plans[other.row()];
        if (p.wild.band == w.band or p.wild.band == 0) continue;
        if (if (hunter) p.wild.species != w.species else p.wild.kind.profile().territory != 0) continue;
        if (std.mem.findScalar(u32, seen[0..count], p.wild.band) != null) continue;
        seen[count] = p.wild.band;
        count += 1;
        const c = g.m.cellOf(other.x, other.z);
        const dx = x - if (p.patrol_post < 0) c.x else @rem(p.patrol_post, g.n());
        const dz = z - if (p.patrol_post < 0) c.z else @divTrunc(p.patrol_post, g.n());
        const gap = dx * dx + dz * dz;
        if (hunter) {
            score = @min(score, @sqrt(@as(f64, @floatFromInt(gap))));
        } else if (gap < 100) score -= 3;
        if (count == seen.len) break;
    }
    return score;
}

/// What ideal ground is worth to a hunter, in cells from the next hunters
/// of its kind, and to a herd, where the lushest grass is worth 8.
const hunter_ground = 20;
const herd_ground = 6;
/// What a place where the herd has just lost a member counts against it.
const herd_dread = 12;
/// Below this the band looks farther afield for ground that suits it.
const poor = 0.5;

fn suits(b: *const Batch, g: an.Ground, lead: usize, x: i32, z: i32) f64 {
    return niche.suit(g.m, .{ .dinosaur = b.plans[lead].wild.kind }, x, z);
}

pub fn choose(b: *Batch, g: an.Ground, band: *const Band, from: i32, hunter: bool, reach: i32, rng: *Rng) i32 {
    var best = from;
    var best_score = -std.math.inf(f64);
    const attempts: usize = if (hunter) 14 else 8;
    for (0..attempts) |_| {
        const dx = offset(rng, reach);
        const dz = offset(rng, reach);
        const x = @rem(from, g.n()) + dx;
        const z = @divTrunc(from, g.n()) + dz;
        if (g.m.regionOf(x, z) != band.region or !g.m.isWalkable(x, z)) continue;
        var score = spacing(b, g, band.lead.?, x, z, hunter);
        const suited = suits(b, g, band.lead.?, x, z);
        if (hunter) {
            score += suited * hunter_ground - 0.15 * @sqrt(@as(f64, @floatFromInt(dx * dx + dz * dz)));
        } else {
            score += suited * herd_ground;
            score += b.kernel.grass().at(g, x, z) * 8 + rng.float() * 2;
            score -= 8 * (1 - trek.water(g.m, band.region, x, z));
            // The herd moves away from where it was attacked.
            const at = g.m.cellCenter(x, z);
            score -= herd_dread * risk.dread(b, memory.dinosaur(b, band.lead.?), at.x, at.z);
        }
        if (score > best_score) {
            best_score = score;
            best = @intCast(g.m.index(x, z));
        }
    }
    return best;
}

/// How many seconds ago a band last thought about its ground, and how often
/// it does. Each band has its own moment.
pub fn turn(band: u32, tick: u64, hunter: bool) struct { u64, u64 } {
    var schedule = park.rng.at(park.world.get().seed, band, 0, 0x6d6f7665);
    const period: u64 = if (hunter) 120 else 90 + schedule.below(61);
    return .{ (tick / hz + schedule.below(period)) % period, period };
}

// Called only for the first member in the completed, stable census.
// Stagger the shifts by group rather than storing a second migration
// countdown. No scratch band table is needed between censuses.
pub fn refresh(b: *Batch, band: *const Band, tick: u64) !void {
    const g = an.Ground.now();
    const lead = band.lead.?;
    const p = &b.plans[lead];
    const territory = p.wild.kind.profile().territory;
    var anchor = p.patrol_post;
    var hunger: f64 = 0;
    var i = band.first;
    while (i) |id| : (i = b.ecology.next.items[id]) {
        if (!valid(g, anchor, band.region)) anchor = b.plans[id].patrol_post;
        hunger += b.kernel.dinoRow(id).hunger;
    }
    hunger /= @floatFromInt(band.size);
    var rng = park.rng.at(park.world.get().seed, p.wild.band, tick, 0x6c616e64);
    if (!valid(g, anchor, band.region)) {
        const d = b.kernel.dinoRow(lead);
        const here = g.m.cellOf(d.x, d.z);
        anchor = if (territory == 0 and g.m.regionOf(here.x, here.z) == band.region and g.m.isWalkable(here.x, here.z))
            // A herd that has parted from another settles where it is, which
            // can be far from where it hatched.
            @intCast(g.m.index(here.x, here.z))
        else if (valid(g, p.home, band.region)) p.home else -1;
        if (anchor >= 0 and territory != 0) anchor = choose(b, g, band, anchor, true, territory * 3, &rng);
    } else if (try trek.follow(b, g, band, anchor)) |next| {
        anchor = next;
    } else {
        const phase, const period = turn(p.wild.band, tick, territory != 0);
        const suited = if (phase == 0) suits(b, g, lead, @rem(anchor, g.n()), @divTrunc(anchor, g.n())) else 1;
        if (territory != 0) {
            const meal = if (hunger > 0.8 and phase == 0)
                // With nothing on the wind, to where it made a kill before.
                @import("hunting_select.zig").scent(b, lead, band.region) orelse huntingGround(b, g, lead, band.region)
            else
                null;
            if (meal) |cell| {
                anchor = cell;
            } else if (phase == 0 and hunger > 0.4 and !trek.game(b, g, anchor) and
                (trek.ambush(b, g, band, anchor, &rng) or trek.outing(b, g, band, anchor, true, &rng)))
            {
                // It sets out at the next census.
            } else if (phase == 0 and hunger <= 0.8 and (trek.homeward(b, g, band, anchor) or trek.outing(b, g, band, anchor, false, &rng))) {
                // The same, to look round or back home.
            } else if (hunger < 0.6 and phase == 0 and suited < poor) {
                // Fed again after following prey, it goes back to ground
                // where its way of hunting works.
                const better = choose(b, g, band, anchor, true, territory * 2, &rng);
                if (suits(b, g, lead, @rem(better, g.n()), @divTrunc(better, g.n())) > suited + 0.15) anchor = better;
            }
        } else if (phase == 0 and (trek.migrate(b, g, band, anchor, &rng) or trek.outing(b, g, band, anchor, false, &rng))) {
            // It sets out at the next census.
        } else if (phase == 0 or (phase == period - 59 and hunger > 0.45)) {
            const bare = b.kernel.grass().at(g, @rem(anchor, g.n()), @divTrunc(anchor, g.n())) < 0.3;
            if (phase == 0 or bare) anchor = choose(b, g, band, anchor, false, if (bare or suited < poor) 30 else 12, &rng);
        }
    }
    // A herd stays round its clutch until the eggs hatch.
    if (territory == 0) for (b.ecology.nests.items) |n| {
        if (n.band == p.wild.band and n.species == p.wild.species and valid(g, @intCast(n.cell), band.region) and
            (anchor == @as(i32, @intCast(n.cell)) or !trek.forsaken(b, g, band, @intCast(n.cell)))) anchor = @intCast(n.cell);
    };
    i = band.first;
    while (i) |id| : (i = b.ecology.next.items[id]) b.plans[id].patrol_post = anchor;
}

/// How far a hunter's own ground reaches, in meters: one and a half times
/// its `Profile.territory`. Zero for a herd.
fn reaches(w: *const Bio) f64 {
    return 1.5 * an.Ground.now().cell() * @as(f64, @floatFromInt(w.kind.profile().territory));
}

/// Whether hunter `j` is a grown rival of `i`: one of its kind from another
/// band of a reserve, on the ground and not played.
fn rivals(b: *const Batch, i: usize, j: usize) bool {
    const w = &b.plans[i].wild;
    const o = &b.plans[j].wild;
    const f = b.kernel.dinoRow(j);
    return b.kernel.env.reserve and i != j and w.species == o.species and w.band != 0 and w.band != o.band and
        w.kind.profile().territory > 0 and f.has(sp.CARNIVORE) and !f.has(sp.DEAD | sp.CARRIED | sp.GONE) and
        f.growth >= 0.8 and !o.airborne and @as(u32, @intFromFloat(f.dflags)) & an.DF.DF_CONTROLLED == 0;
}

/// Whether a grown rival of this hunter's kind is on the ground round it. No
/// female nests there until one of the two has gone (Matt, 2026-12-22:
/// pressure on numbers has to come from how real animals live).
pub fn contested(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    return contestedAt(b, i, d.x, d.z);
}

/// The same for a place she might go to.
pub fn contestedAt(b: *const Batch, i: usize, x: f64, z: f64) bool {
    const reach = reaches(&b.plans[i].wild);
    if (reach <= 0) return false;
    const g = an.Ground.now();
    const region = g.regionOf(x, z);
    var near = b.kernel.index.near(x, z, reach);
    while (near.next()) |e| {
        if (e.kind() != sp.DINO or !rivals(b, i, e.row())) continue;
        const f = b.kernel.dinoRow(e.row());
        if (an.hyp(f.x - x, f.z - z) < reach and g.regionOf(f.x, f.z) == region) return true;
    }
    return false;
}

/// Whether hunter `i` may drive `j`, a rival of its kind, off its band's
/// ground. Where two bands live on the same ground it belongs to the bigger
/// one, then to the older. A band with a clutch stays by it.
pub fn trespasses(b: *const Batch, i: usize, j: usize) bool {
    if (!rivals(b, i, j)) return false;
    const f = b.kernel.dinoRow(j);
    const w = &b.plans[i].wild;
    const o = &b.plans[j].wild;
    if (an.hyp(f.x - w.center_x, f.z - w.center_z) >= reaches(w)) return false;
    if (an.hyp(o.center_x - w.center_x, o.center_z - w.center_z) >= reaches(w)) return true;
    for (b.ecology.nests.items) |nest| if (nest.band == o.band and nest.species == o.species) return false;
    return if (w.group_size == o.group_size) w.band < o.band else w.group_size > o.group_size;
}

/// Hunter `j` gives way to `i`. If its band's home is on that ground it has
/// to find another, at the next census.
pub fn lose(b: *Batch, i: usize, j: usize) void {
    const w = &b.plans[i].wild;
    const o = &b.plans[j].wild;
    const g = an.Ground.now();
    const post = b.plans[j].patrol_post;
    if (post < 0) return;
    const at = g.m.cellCenter(@rem(post, g.n()), @divTrunc(post, g.n()));
    if (an.hyp(at.x - w.center_x, at.z - w.center_z) < reaches(w)) evict(b, o.band, o.species);
}

/// Its band gives up the ground it held. The next census finds it another.
fn evict(b: *Batch, band: u32, species: u8) void {
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const w = &b.plans[i].wild;
        if (w.band == band and w.species == species and !b.kernel.dinoRow(i).has(sp.DEAD | sp.CARRIED)) b.plans[i].patrol_post = -1;
    }
}

/// How far from the middle of its ground an animal wanders, in cells.
pub fn roams(profile: @import("ecology.zig").Profile) i32 {
    return if (profile.territory > 0) @divTrunc(profile.territory * 3, 5) else profile.spread;
}

pub fn around(r: *Routine) Range {
    const b = r.turn.batch;
    const d = r.d;
    const w = &r.plan.wild;
    const profile = w.kind.profile();
    const here = r.g.m.cellOf(d.x, d.z);
    const n = r.g.n();
    if (d.growth < 0.6 and w.mother != 0) {
        var near = b.kernel.index.near(d.x, d.z, 100);
        while (near.next()) |f| {
            if (f.kind() != sp.DINO or f.flags & (sp.DEAD | sp.CARRIED) != 0 or b.kernel.dinoRow(f.row()).number != @as(f64, @floatFromInt(w.mother))) continue;
            const c = r.g.m.cellOf(f.x, f.z);
            if (r.g.m.regionOf(c.x, c.z) == r.region) return .{ .x = c.x, .z = c.z, .reach = 3 };
        }
    }
    if (!d.has(sp.MALE) or d.has(sp.CARNIVORE)) {
        const number: u32 = @intFromFloat(d.number);
        for (b.ecology.nests.items) |clutch| {
            if ((if (d.has(sp.MALE)) clutch.sire else clutch.mother) != number or !valid(r.g, @intCast(clutch.cell), r.region)) continue;
            return .{ .x = @rem(@as(i32, @intCast(clutch.cell)), n), .z = @divTrunc(@as(i32, @intCast(clutch.cell)), n), .reach = 4 };
        }
    }
    const post = r.plan.patrol_post;
    const reach = roams(profile);
    if (!valid(r.g, post, r.region)) return .{ .x = here.x, .z = here.z, .reach = reach };
    return .{ .x = @rem(post, n), .z = @divTrunc(post, n), .reach = reach };
}
