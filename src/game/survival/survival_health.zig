//! Owner needs, injuries, weather exposure and recovery. Keep all clocks
//! in game seconds, independent of display frames and simulation speed.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Event = @import("../simulation/events.zig").Event;
const owner = @import("../player/owner.zig");
const survival = @import("survival.zig");
const camp = @import("camp.zig");
const clock = @import("../../integration/clock.zig");
const dt = clock.TICK;
const HZ = clock.HZ;
const supplies = @import("camp_supplies.zig");

fn crafted(p: *survival.Pack) !void {
    if (p.fiber < 2) return error.NeedTwoFiber;
    if (p.room(.bandage) == 0) return error.PackFull;
    p.fiber -= 2;
    p.bandage += 1;
}

fn sleep(s: *Sim) void {
    const p = &s.owner;
    s.survival.life.asleep = true;
    p.stop();
    if (p.mode == .foot and !p.swimming) p.stance = .prone;
    if (p.mode == .room and camp.cabin(s, p.lot)) s.survival.life.home = p.lot;
}
pub fn wake(s: *Sim) void {
    if (!s.survival.life.asleep) return;
    s.survival.life.asleep = false;
    s.owner.stance = .stand;
}

pub fn action(s: *Sim, a: survival.Action, event: *Event) !void {
    const p = &s.owner;
    const l = &s.survival.life;
    const bag = &l.pack;
    switch (a) {
        .rest => {
            if (p.swimming or (p.mode != .foot and p.mode != .room and p.mode != .deck)) return error.FindDryGround;
            if (p.mode == .foot and @import("../player/owner_terrain.zig").depth(&park.world.get().map, .{ .x = p.x, .z = p.z, .under_deck = p.under_deck }) > 0.1) return error.FindDryGround;
            if (p.energy > 0.75) return error.NotTired;
            if (l.hunter != 0 and p.exposed()) return error.HunterNearby;
            // A deliberate rest at pause resumes at 1x after sleep. A
            // later pause, including on a restored save, still holds.
            if (s.time.paused) try s.time.setSpeed(1);
            sleep(s);
        },
        .wake => {
            if (!l.asleep) return error.AlreadyAwake;
            wake(s);
        },
        .sip => {
            if (l.water == 0) return error.CanteenEmpty;
            if (p.thirst < 0.05) return error.NotThirsty;
            l.water -= 1;
            p.thirst = @max(0, p.thirst - 0.3);
            event.value = l.water;
        },
        .light => {
            l.torch = !l.torch;
            event.value = @intFromBool(l.torch);
        },
        .eat, .eat_raw => {
            if (bag.cooked != 0 and a == .eat) {
                bag.remove(.cooked, 1);
                p.hunger = @max(0, p.hunger - 0.45);
                event.detail = "cooked_meal";
            } else if (bag.raw != 0) {
                bag.remove(.raw, 1);
                p.hunger = @max(0, p.hunger - 0.25);
                if (l.random(s.time.tick) < 0.5) l.sick = 240;
                event.detail = "raw_meal";
            } else return error.NoFood;
        },
        .make_bandage => try crafted(bag),
        .bandage => {
            if (l.bleed == 0 and (l.sprain == 0 or l.bound)) return error.NoInjury;
            if (bag.bandage == 0) try crafted(bag);
            bag.bandage -= 1;
            if (l.bleed > 0) l.bleed = 0 else l.bound = true;
        },
        else => unreachable,
    }
}

fn hurt(s: *Sim, amount: f64, cause: survival.Cause) bool {
    const p = &s.owner;
    p.health = @max(0, p.health - amount);
    p.hurt = s.time.tick;
    if (p.health > 0) return false;
    p.dead = true;
    p.stop();
    if (s.isReserve()) {
        wake(s);
        const st = &s.survival;
        const l = &st.life;
        const r = &st.records;
        l.torch = false;
        if (p.vehicle != null) @import("survival_truck.zig").stop(s);
        l.hunter = 0;
        r.deaths +|= 1;
        r.last_life = l.elapsed;
        r.longest = @max(l.elapsed, r.longest);
        r.last_cause = cause;
        r.died = s.time.tick;
        if (s.progress.mode != .mission and (l.pack.wood > 0 or l.pack.meat() > 0)) {
            // Only the most recent pack remains on the ground.
            var drop: supplies.Drop = .{ .x = p.x, .z = p.z, .bag = .{} };
            _ = l.pack.recover(&drop.bag);
            st.drop = drop;
        }
    }
    s.events.emit(.{ .kind = .survival_death, .tick = s.time.tick, .detail = @tagName(cause) });
    return true;
}

/// Repeated small bites within six seconds count as a single mauling.
pub fn bite(s: *Sim, i: usize, fraction: f64) void {
    const p = &s.owner;
    if (fraction <= 0 or p.dead or p.spared_until > s.time.tick) return;
    const l = &s.survival.life;
    const share = @min(fraction, p.health);
    if (s.isReserve()) {
        wake(s);
        if (l.bite_sum == 0 or s.time.tick -| l.last_bite > 6 * HZ) {
            l.bite_sum = 0;
            l.rolled = false;
            p.maulings +|= 1;
        }
        l.last_bite = s.time.tick;
        l.bite_sum = @min(1, l.bite_sum + share);
        l.bleed = @min(0.6, l.bleed + share * 0.6);
        if (l.sprain <= 0 and l.bite_sum >= 0.12 and !l.rolled) {
            l.rolled = true;
            if (l.random(s.time.tick) < 0.4) {
                l.sprain = 360;
                l.bound = false;
            }
        }
    } else if (p.maulings == 0 or s.time.tick -| p.hurt > 6 * HZ) p.maulings +|= 1;
    const pop = &s.population.?;
    const def = &s.catalog.?.data().species[pop.herd.plans[i].wild.species];
    s.events.emit(.{ .kind = .survival_hurt, .subject = pop.registry.handle(.dinosaur, i), .tick = s.time.tick, .value = @intFromFloat(@round(share * 10000)), .detail = def.id });
    if (hurt(s, share, .wildlife) and s.isReserve()) {
        // The last bite can come from a different hunter than the one
        // shown on the approach. Keep the animal's stable number.
        l.hunter = @intFromFloat(pop.herd.kernel.dinoRow(i).number);
    }
}

pub fn revive(s: *Sim, event: *Event) !void {
    const p = &s.owner;
    if (!p.dead) return error.StillAlive;
    if (s.progress.mode == .mission) return error.MissionOver;
    const l = &s.survival.life;
    const home = camp.homePosition(s);
    s.survival.gear.finish(false);
    s.survival.volleys.flights.clearRetainingCapacity();
    s.survival.trophies.len = 0;
    s.survival.controls = .{ .weapon = s.survival.controls.weapon };
    const old = l.*;
    l.* = .{ .pack = old.pack, .rolls = old.rolls, .home = if (home != null) camp.homeLot(s) else 0 };
    l.pack.bandage = @max(2, l.pack.bandage);
    p.health = 1;
    p.hunger = 0.1;
    p.thirst = 0.1;
    p.energy = 1;
    p.dead = false;
    p.spared_until = 0;
    p.hurt = s.time.tick;
    p.mode = .map;
    p.vehicle = null;
    p.lot = 0;
    p.stance = .stand;
    p.swimming = false;
    p.stop();
    if (home) |at| owner.place(s, at.x, at.z, p.yaw) catch {
        l.home = 0;
    };
    event.kind = .survival_respawn;
    event.value = l.home;
    event.detail = if (l.home == 0) "island" else "cabin";
}

fn exposure(s: *Sim) void {
    const p = &s.owner;
    const l = &s.survival.life;
    const roof = p.mode == .room;
    const fire = camp.nearFire(s, 4.5) != null;
    const dark = @import("../wildlife/wildlife.zig").dark(s);
    const rain = if (s.forecast) |f| f.rain > 0.25 else false;
    if (!roof and (p.swimming or rain)) {
        l.wet = @min(1, l.wet + dt / @as(f64, if (p.swimming) 2 else 25));
    } else if (fire or roof or !dark) {
        l.wet = @max(0, l.wet - dt / @as(f64, if (fire) 30 else if (roof) 60 else 150));
    }
    if (l.wet > 0.3 and dark and !roof and !fire) {
        l.cold = @min(1, l.cold + dt / 75);
    } else {
        l.cold = @max(0, l.cold - dt / @as(f64, if (fire or roof) 18 else 45));
    }
    if (l.cold >= 1) {
        p.energy = @max(0, p.energy - dt * 0.6 / 900);
        _ = hurt(s, dt / 420, .cold);
    }
}

fn remaining(seconds: f64, rate: f64) f64 {
    const left = seconds - dt * rate;
    return if (left <= supplies.second_tolerance) 0 else left;
}

pub fn tick(s: *Sim) void {
    const p = &s.owner;
    if (s.isReserve()) {
        const l = &s.survival.life;
        l.elapsed +|= 1;
        if (l.asleep and p.input.ticks > 0 and (p.input.forward != 0 or p.input.side != 0 or p.input.jump)) wake(s);
        const need: f64 = if (l.asleep) dt * 0.5 else dt;
        p.hunger = @min(1, p.hunger + need / 960);
        p.thirst = @min(1, p.thirst + need / 480);
        if (l.asleep) {
            p.energy = @min(1, p.energy + dt / 220);
            if (p.energy >= 1 and !@import("../wildlife/wildlife.zig").dark(s)) wake(s);
        } else {
            p.energy = @max(0, p.energy - dt / 900);
            if (p.energy == 0 and (p.mode == .foot or p.mode == .room or p.mode == .deck)) sleep(s);
        }
        const loss = (if (p.hunger >= 1) dt / 300 else 0) + (if (p.thirst >= 1) dt / 150 else 0);
        if (loss > 0 and hurt(s, loss, if (p.thirst >= 1) .thirst else .hunger)) return;
        if (l.bleed > 0) {
            const amount = @min(l.bleed, dt / 240);
            l.bleed -= amount;
            if (hurt(s, amount, .blood_loss)) return;
        }
        if (l.sprain > 0) {
            l.sprain = remaining(l.sprain, if (l.bound) 2 else 1);
            if (l.sprain == 0) l.bound = false;
        }
        if (l.sick > 0) {
            l.sick = remaining(l.sick, 1);
            p.thirst = @min(1, p.thirst + dt * 1.5 / 480);
            p.hunger = @min(1, p.hunger + dt * 0.5 / 960);
            if (hurt(s, dt / 1200, .sickness)) return;
        }
        exposure(s);
    }
    if (!p.dead and p.health < 1 and s.time.tick -| p.hurt > 6 * HZ and (!s.isReserve() or (p.hunger < 0.8 and p.thirst < 0.8))) p.health = @min(1, p.health + dt / 90);
}
