//! Illness that spreads through a reserve's animals (item-249). A sick one
//! passes it to those of its own kind close by. Some die, and the rest can't
//! catch it again for a while. So it sweeps through crowded herds and burns
//! out in thin ones, without counting anyone (Matt, 2026-12-22: "making
//! animal behavior and the environment realistic enough that overpopulation
//! naturally fixes itself"). A park's dinosaurs fall ill in
//! `wildlife.illness` instead, where a ranger treats them.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const condition = @import("../dinosaurs/condition.zig");
const SF = an.SF;
const DF = an.DF;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Sim = @import("../simulation/simulation.zig").Simulation;
const hz = @import("../../integration/clock.zig").HZ;

/// Days an animal is ill, and safe from it afterwards.
pub const course = 2;
pub const immunity = 20;
/// How near a sick animal must be, in meters, and the chance a day that it
/// passes the illness on to each neighbor.
const reach = 15;
const catching = 0.5;
/// The share that die of it.
const fatal = 0.3;
/// The chance a day that a healthy animal falls ill by itself.
const outbreak = 0.001;
/// Stands for bad water where a sick animal's number would be. No animal has
/// it, and it gives the draw a stream of its own.
const water = 1 << 31;
/// Ticks between two rounds of catching it.
const period = 2 * hz;

pub const Illness = extern struct {
    /// Days until it is over, 0 while healthy.
    left: f64 = 0,
    immune: f64 = 0,
    /// 1 when it will die of it.
    dying: f64 = 0,

    pub fn valid(c: Illness) bool {
        return c.left >= 0 and c.left <= course and c.immune >= 0 and c.immune <= immunity and (c.dying == 0 or (c.dying == 1 and c.left > 0));
    }
};

/// A living dinosaur, goat or pig, whichever table it is in.
pub const Patient = union(enum) {
    dinosaur: usize,
    stock: usize,

    fn illness(p: Patient, b: *Batch) *Illness {
        return switch (p) {
            .dinosaur => |i| &b.plans[i].illness,
            .stock => |i| &b.stock.illness[i],
        };
    }

    fn number(p: Patient, b: *const Batch) f64 {
        return switch (p) {
            .dinosaur => |i| b.kernel.dinoRow(i).number,
            .stock => |i| b.kernel.stockRow(i).number,
        };
    }

    /// A thin dinosaur has less to fight it with. Goats and pigs keep no
    /// record of how they have fed.
    fn frailty(p: Patient, b: *const Batch) f64 {
        return switch (p) {
            .dinosaur => |i| condition.frailty(&b.plans[i]),
            .stock => 1,
        };
    }

    fn played(p: Patient, b: *const Batch) bool {
        return switch (p) {
            .dinosaur => |i| @as(u32, @intFromFloat(b.kernel.dinoRow(i).dflags)) & DF.DF_CONTROLLED != 0,
            .stock => |i| b.kernel.stockRow(i).has(SF.SF_CONTROLLED),
        };
    }

    /// The card, Dave and the walk all read the flag of a sick dinosaur.
    fn mark(p: Patient, b: *Batch, on: bool) void {
        if (p != .dinosaur) return;
        const d = b.kernel.dinoRow(p.dinosaur);
        const flags: u32 = @intFromFloat(d.dflags);
        d.dflags = @floatFromInt(if (on) flags | DF.DF_SICK else flags & ~@as(u32, DF.DF_SICK));
    }
};

fn living(b: *const Batch, dinosaurs: bool, i: usize) ?Patient {
    const k = b.kernel;
    if (dinosaurs) return if (k.d_live[i] != 0 and !k.dinoRow(i).has(sp.DEAD | sp.CARRIED | sp.GONE)) .{ .dinosaur = i } else null;
    return if (k.s_live[i] != 0 and !k.stockRow(i).has(SF.SF_DEAD | SF.SF_GONE)) .{ .stock = i } else null;
}

/// Whether two rows of the spatial index can give each other the illness.
fn alike(b: *const Batch, p: Patient, kind: u32, row: usize) bool {
    return switch (p) {
        .dinosaur => |i| kind == sp.DINO and row != i and b.plans[row].wild.species == b.plans[i].wild.species,
        .stock => |i| kind != sp.DINO and row != i and b.kernel.stockRow(row).kind == b.kernel.stockRow(i).kind,
    };
}

/// The player's own animal never falls ill. One taken over while sick cannot
/// die of it, and is well once the illness has run its course.
fn infect(b: *Batch, p: Patient, tick: u64, source: f64, chance: f64) void {
    const c = p.illness(b);
    if (c.left > 0 or c.immune > 0 or p.played(b)) return;
    const salt = 0x696c6c << 32 | @as(u64, @intFromFloat(source));
    var rng = park.rng.at(park.world.get().seed, @as(u64, @intFromFloat(p.number(b))) << 1 | @intFromBool(p == .stock), tick, salt);
    const frail = p.frailty(b);
    if (rng.float() >= frail * chance) return;
    c.* = .{ .left = course, .dying = if (rng.float() < frail * fatal) 1 else 0 };
    p.mark(b, true);
}

pub fn spread(b: *Batch, p: Patient, tick: u64, chance: f64) void {
    const x, const z = switch (p) {
        .dinosaur => |i| .{ b.kernel.dinoRow(i).x, b.kernel.dinoRow(i).z },
        .stock => |i| .{ b.kernel.stockRow(i).x, b.kernel.stockRow(i).z },
    };
    const source = p.number(b);
    var near = b.kernel.index.near(x, z, reach);
    while (near.next()) |e| {
        const row = e.row();
        // The index also returns what stands in the squares round about.
        if (!alike(b, p, e.kind(), row) or an.hyp(e.x - x, e.z - z) >= reach) continue;
        infect(b, living(b, e.kind() == sp.DINO, row) orelse continue, tick, source, chance);
    }
}

/// It has drunk from fouled water, which made it ill at this chance.
pub fn swallowed(b: *Batch, p: Patient, tick: u64, chance: f64) void {
    infect(b, p, tick, water, chance);
}

/// One tick for a sick or recovered animal. The dying weaken bit by bit, or
/// their health bar would take each step for a blow.
fn suffer(b: *Batch, p: Patient, days: f64) void {
    const c = p.illness(b);
    if (c.left <= 0) {
        c.immune = @max(0, c.immune - days);
        return;
    }
    if (p.played(b)) c.dying = 0;
    c.left = @max(0, c.left - days);
    if (c.dying != 0) switch (p) {
        .dinosaur => |i| b.kernel.dinoRow(i).health = @min(b.kernel.dinoRow(i).health, c.left / course),
        .stock => |i| b.kernel.stockRow(i).health = @min(b.kernel.stockRow(i).health, c.left / course),
    };
    if (c.left > 0) return;
    if (c.dying == 0) {
        c.* = .{ .immune = immunity };
        return p.mark(b, false);
    }
    // A dinosaur without health dies in its next needs step. The flag stays
    // on until then, so it can't recover first.
    c.* = .{};
    if (p == .stock) {
        @import("../survival/reserve_records.zig").death(b, .other);
        @import("../dinosaurs/hunting.zig").perish(b, p.stock, b.kernel.stockRow(p.stock), false);
    }
}

pub fn advance(s: *Sim) void {
    if (!s.isReserve() or s.progress.mode == .mission) return;
    const b = &s.population.?.herd;
    const tick = s.time.tick;
    const step = 1.0 / @as(f64, hz) / b.kernel.tune.Game_DAY_LENGTH;
    const days = step * period;
    for ([_]bool{ true, false }) |dinosaurs| {
        for (0..if (dinosaurs) b.kernel.d_live.len else b.kernel.s_live.len) |i| {
            const p = living(b, dinosaurs, i) orelse continue;
            if (tick % period == 0) {
                // Zero stands for no source: animals are numbered from 1.
                infect(b, p, tick, 0, outbreak * days);
                if (p.illness(b).left > 0) spread(b, p, tick, catching * days);
            }
            suffer(b, p, step);
        }
    }
}

test {
    _ = @import("contagion_test.zig");
}
