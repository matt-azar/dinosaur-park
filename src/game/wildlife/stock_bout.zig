//! Two adult billy goats back off, face one another and charge for two
//! to four rounds. Use the existing opponent, rest and cooldown fields
//! so that a save between charges resumes the same round.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Hz = @import("../../integration/clock.zig").HZ;

fn available(a: *const an.Stock) bool {
    return a.kind == sp.GOAT and a.has(SF.SF_MALE) and !a.has(SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED) and
        a.growth >= 1 and a.health > 0.6 and a.scare_t <= 0;
}

pub fn offer(b: *Batch, i: usize, rng: *park.rng.Rng) bool {
    const k = b.kernel;
    const a = k.stockRow(i);
    const data = &b.stock.social[i];
    if (!available(a) or a.hunger >= 0.5 or a.thirst >= 0.5 or a.band <= 0 or data.tussle_cool > 0) return false;
    var near = k.index.near(a.x, a.z, 12);
    while (near.next()) |entry| {
        if (entry.kind() != sp.GOAT or entry.row() == i) continue;
        const j = entry.row();
        const rival = k.stockRow(j);
        if (!available(rival) or rival.state != ST.ST_GRAZE or rival.band != a.band or rival.region != a.region or
            b.stock.social[j].tussle_cool >= 60) continue;
        const dx = a.x - rival.x;
        const dy = a.y - rival.y;
        const dz = a.z - rival.z;
        if (dx * dx + dy * dy + dz * dz >= 144 or !an.Ground.now().clear(a.x, a.z, rival.x, rival.z)) continue;
        const duration: f64 = @floatFromInt((rng.below(3) + 2) * 3);
        for ([_]usize{ i, j }, [_]usize{ j, i }) |row, opponent| {
            const actor = k.stockRow(row);
            const social = &b.stock.social[row];
            k.giveUp(row, actor);
            actor.state = ST.ST_BUTT;
            actor.put(SF.SF_RUSHING | SF.SF_HEAD_DOWN, false);
            social.opponent = @intCast(opponent);
            social.rest = duration;
            social.tussle_cool = rng.range(180, 360);
        }
        return true;
    }
    // A failed search does not prevent another male from challenging him.
    data.tussle_cool = 30;
    return false;
}

fn end(b: *Batch, i: usize) void {
    const a = b.kernel.stockRow(i);
    const data = &b.stock.social[i];
    data.opponent = -1;
    a.put(SF.SF_RUSHING, false);
    if (a.state != ST.ST_BUTT) return;
    data.rest = 0;
    a.put(SF.SF_HEAD_DOWN, false);
    b.kernel.giveUp(i, a);
    a.state = ST.ST_GRAZE;
}

fn strength(b: *Batch, i: usize, rng: *park.rng.Rng) f64 {
    const a = b.kernel.stockRow(i);
    const wins: f64 = @floatFromInt(@min(5, b.stock.social[i].wins));
    return a.health * (1 + 0.1 * wins) * rng.range(0.8, 1.2) * (1 + @min(a.age, 10) * 0.02);
}

// A bout stays on open ground. If a fence closes, break off instead of
// planning an approach round it or allowing heads to meet through it.
fn straight(k: *an.Animals, i: usize, a: *an.Stock, x: f64, z: f64, run: bool) bool {
    if (k.headFor(i, a, x, z, run) == 1) return true;
    k.giveUp(i, a);
    return false;
}

fn face(a: *an.Stock, other: *const an.Stock) void {
    if (a.speed >= 0.05 or a.has(SF.SF_GOAL)) return;
    const angle = std.math.atan2(other.x - a.x, other.z - a.z);
    const diff = @mod(angle - a.heading + std.math.pi, std.math.tau) - std.math.pi;
    const rate: f64 = 3.0 / @as(f64, Hz);
    a.heading += std.math.clamp(diff, -rate, rate);
}

pub fn step(b: *Batch, i: usize, tick: u64) void {
    const k = b.kernel;
    const a = k.stockRow(i);
    const data = &b.stock.social[i];
    const other = k.stockAt(data.opponent) orelse return end(b, i);
    const j: usize = @intCast(data.opponent);
    const partner = &b.stock.social[j];
    if (j == i or other.kind != sp.GOAT or partner.opponent != i) return end(b, i);
    // The smaller row owns both commands, after movement workers join.
    if (j < i) return;
    if (!available(a) or !available(other) or a.state != ST.ST_BUTT or other.state != ST.ST_BUTT or
        a.region != other.region or !an.Ground.now().clear(a.x, a.z, other.x, other.z))
    {
        end(b, i);
        end(b, j);
        return;
    }
    const dx = a.x - other.x;
    const dz = a.z - other.z;
    const gap = an.hyp(dx, dz);
    const left: u32 = @intFromFloat(@round(data.rest * Hz));
    if (left == 0) {
        var rng = park.rng.at(park.world.get().seed, @intFromFloat(a.number), tick, 0x62757474);
        const first = strength(b, i, &rng);
        const winner = if (first >= strength(b, j, &rng)) i else j;
        const loser = if (winner == i) j else i;
        b.stock.social[winner].wins +|= 1;
        end(b, i);
        end(b, j);
        if (gap > 0.05) {
            const l = k.stockRow(loser);
            const away = @as(f64, if (loser == i) 8 else -8) / gap;
            if (straight(k, loser, l, l.x + dx * away, l.z + dz * away, false)) l.state = ST.ST_MOVE;
        }
        return;
    }
    data.rest = @as(f64, @floatFromInt(left - 1)) / Hz;
    partner.rest = data.rest;
    const cycle = 3 * Hz;
    const phase = (cycle - left % cycle) % cycle;
    const charge = 8 * Hz / 5;
    if (phase < charge) {
        a.put(SF.SF_RUSHING | SF.SF_HEAD_DOWN, false);
        other.put(SF.SF_RUSHING | SF.SF_HEAD_DOWN, false);
        if (gap < 3.2) {
            const mid_x = (a.x + other.x) * 0.5;
            const mid_z = (a.z + other.z) * 0.5;
            const x = 1.9 * (if (gap > 0.05) dx / gap else -@sin(a.heading));
            const z = 1.9 * (if (gap > 0.05) dz / gap else -@cos(a.heading));
            _ = straight(k, i, a, mid_x + x, mid_z + z, false);
            _ = straight(k, j, other, mid_x - x, mid_z - z, false);
        }
    } else if (phase == charge or a.has(SF.SF_RUSHING)) {
        if (gap < 1.45) {
            for ([_]usize{ i, j }) |row| {
                const actor = k.stockRow(row);
                k.giveUp(row, actor);
                actor.speed = 0;
                actor.put(SF.SF_RUSHING, false);
            }
        } else {
            if (!straight(k, i, a, other.x, other.z, true) or !straight(k, j, other, a.x, a.z, true)) {
                end(b, i);
                end(b, j);
                return;
            }
            a.put(SF.SF_RUSHING | SF.SF_HEAD_DOWN, true);
            other.put(SF.SF_RUSHING | SF.SF_HEAD_DOWN, true);
        }
    }
    face(a, other);
    face(other, a);
}
