//! Host-side sampling follows the shipping Sound controller. All randomness
//! here is private to the listener. Looking away or muting never advances the
//! park's clock, consumes simulation events or changes an animal's behaviour.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const events = @import("../../game/simulation/events.zig");
const played = @import("../../game/player/played_animal.zig");
const entities = @import("../../game/simulation/entities.zig");
const Handle = entities.Handle;
const clock = @import("../../integration/clock.zig");
const HZ = clock.HZ;
const sound = @import("sound.zig");
const mix = @import("mixer.zig");
const Cue = sound.Cue;
const Vec = mix.Vec;
const DS = park.animals.DS;
const sp = park.spatial;
const Text = []const u8;

pub fn point(e: anytype) Vec {
    return .{ @floatCast(e.x), @floatCast(e.y), @floatCast(e.z) };
}

const Call = struct {
    model: Text,
    idle: Cue,
    alarm: ?Cue = null,
    pitch: f32 = 1,
    every: f64,
};

const calls = [_]Call{
    .{ .model = "hadrosaur", .idle = .honk_hadrosaur, .every = 45 },
    .{ .model = "ceratopsian", .idle = .grunt_ceratopsian, .every = 40 },
    .{ .model = "stegosaur", .idle = .grunt_stegosaur, .every = 45 },
    .{ .model = "sauropod", .idle = .bellow_sauropod, .every = 70 },
    .{ .model = "raptor", .idle = .call_raptor, .alarm = .screech_raptor, .every = 30 },
    .{ .model = "theropod", .idle = .roar_allosaurus, .every = 80 },
    .{ .model = "spinosaur", .idle = .roar_spinosaurus, .every = 80 },
    .{ .model = "crocodilian", .idle = .roar_spinosaurus, .pitch = 0.72, .every = 120 },
    .{ .model = "ankylosaur", .idle = .grunt_ceratopsian, .pitch = 0.8, .every = 50 },
    .{ .model = "thescelosaur", .idle = .honk_hadrosaur, .alarm = .call_raptor, .pitch = 1.45, .every = 40 },
    .{ .model = "pterosaur", .idle = .screech_raptor, .pitch = 0.6, .every = 70 },
    .{ .model = "tyrannosaur", .idle = .roar_tyrannosaurus, .every = 90 },
};

const model_index = @import("content").model_index;
const call_index = model_index.order(calls, "model", &.{});

fn callFor(model: Text) ?Call {
    const id = model_index.get(model) orelse return null;
    return calls[call_index[id] orelse return null];
}

test "sound: model names select their own calls and unknown models stay silent" {
    for (calls) |call| try std.testing.expectEqualDeep(call, callFor(call.model).?);
    try std.testing.expect(callFor("unknown") == null);
    try std.testing.expect(callFor("raptor2") == null);
}

/// Seconds an animal that calls with its head up takes over it, a little
/// longer than its recording. Carnivores roar on the rig's own clock.
pub fn callTime(kind: @import("../../game/dinosaurs/ecology.zig").SpeciesId) f64 {
    return switch (kind) {
        .brachiosaurus => 3.5,
        .edmontosaurus => 1.9,
        .thescelosaurus => 1.2,
        else => 1.4,
    };
}

const Resident = struct {
    generation: u32 = 0,
    state: f64 = 0,
    loose: bool = false,
    next: f64 = 0,
    step_after: f64 = 0,
    step_pos: ?Vec = null,
    alternate: bool = false,
    step: ?i64 = null,
    phase: ?i64 = null,
    last_pose: f64 = -1,
    roar: f64 = -1,
};

const Motor = struct {
    generation: u32 = 0,
    speed: f32 = 0,
    idle_until: u64 = 0,

    // A parked vehicle is scenery until it moves. In particular, loading
    // a park must not turn on the whole motor pool for the first few seconds.
    fn running(self: *Motor, generation: u32, time: clock.Clock, speed: f32, dt: f32) bool {
        if (self.generation != generation) self.* = .{ .generation = generation };
        self.speed += (speed - self.speed) * @min(1, dt * 4);
        if (time.paused) {
            // Do not leave a two-second idle queued for the next unpause.
            self.idle_until = 0;
            return speed > 0.15;
        }
        if (speed > 0.15) self.idle_until = time.tick +| 2 * HZ;
        return time.tick < self.idle_until;
    }
};
const Walk = struct {
    feet: Vec,
    yaw: f32,
    running: bool,
    flooring: bool,
    walking: bool,
    wet: bool,
    step: bool,

    fn of(s: *const Simulation) ?Walk {
        const o = &s.owner;
        if (!o.active()) return null;
        return .{
            .feet = point(o),
            .yaw = @floatCast(o.yaw),
            .running = o.running,
            .flooring = o.mode == .room or o.mode == .deck,
            .walking = !s.time.paused and (o.exposed() or o.mode == .room or o.mode == .deck) and o.speed > 0.1 and o.jump <= 0 and o.until_morning == 0,
            .wet = o.swimming,
            .step = o.stride >= std.math.pi,
        };
    }
};

fn smooth(lo: f32, hi: f32, x: f32) f32 {
    const k = std.math.clamp((x - lo) / (hi - lo), 0, 1);
    return k * k * (3 - 2 * k);
}

const Sample = struct {
    listener: mix.Listener,
    eye: Vec,
    walk: ?Walk,

    fn at(s: *Simulation, orbit: anytype) Sample {
        if (Walk.of(s)) |walk| {
            var eye = walk.feet;
            eye[1] += @floatCast(s.owner.eye());
            return .{ .listener = .{ .pos = eye, .right = .{ -@cos(walk.yaw), 0, @sin(walk.yaw) } }, .eye = eye, .walk = walk };
        }
        const tilt = @cos(orbit.pitch);
        const ray = Vec{ tilt * @sin(orbit.yaw), @sin(orbit.pitch), tilt * @cos(orbit.yaw) };
        var result = Sample{ .listener = .{ .right = .{ @cos(orbit.yaw), 0, -@sin(orbit.yaw) } }, .eye = undefined, .walk = null };
        for (0..3) |i| {
            result.eye[i] = orbit.target[i] + ray[i] * orbit.distance;
            result.listener.pos[i] = orbit.target[i] + ray[i] * @min(30, orbit.distance);
        }
        return result;
    }
};

const Terrain = struct {
    gains: [mix.layers.len]f32 = @splat(0),
    fountain: Vec = @splat(0),

    fn scan(s: *Simulation, sample: Sample) Terrain {
        const data = if (s.catalog) |*c| c.data() else return .{};
        const map = &park.world.get().map;
        const e = sample.eye;
        const p = sample.listener.pos;
        const alt: f32 = @floatCast(std.math.clamp((e[1] - map.groundY(e[0], e[2]) - 10) / 160, 0, 1));
        const reserve = @import("../../game/survival/reserve.zig");
        const weather = if (s.isReserve()) reserve.season(s) else s.forecast orelse @import("../../game/missions/scenario.zig").forecast(s, s.time.tick, 0);
        const storm = weather.rain;
        const cloud = weather.cloud;
        const ticks = @import("../../game/economy/economy.zig").dayTicks(data);
        const sun = if (s.isReserve()) reserve.daytimeTick(s.time.tick, ticks) else s.time.tick;
        const t = @as(f32, @floatFromInt(sun % ticks)) / @as(f32, @floatFromInt(ticks));
        const dusk = 1 - smooth(0.04, 0.20, t) + smooth(0.80, 0.96, t);
        const c = map.cellOf(p[0], p[2]);
        var trees: f32 = 0;
        for (0..9) |x| for (0..9) |z| {
            if (map.treeAt(c.x + @as(i64, @intCast(x * 3)) - 12, c.z + @as(i64, @intCast(z * 3)) - 12) != 0) trees += 1;
        };
        const wooded = @min(1, trees / 27);
        var sea: f32 = 0;
        for ([_]f32{ 14, 28, 45 }) |r| for (0..12) |i| {
            const angle = std.math.tau / 12.0 * @as(f32, @floatFromInt(i));
            const o = map.cellOf(p[0] + @cos(angle) * r, p[2] + @sin(angle) * r);
            if (!map.inBounds(o.x, o.z) or map.isWater(o.x, o.z)) sea += 1;
        };
        const shore = @min(1, sea / 36 * 2.2) * @as(f32, if (sea == 36) 0.4 else 1);
        const near: f32 = if (sample.walk != null) 22 else 34;
        const close: f32 = if (sample.walk != null) 1.25 else 1;
        var guests: f32 = 0;
        if (s.population) |*pop| {
            const reg = &pop.registry;
            for (0..reg.slots(.guest)) |i| {
                const person = reg.get(reg.handle(.guest, i) orelse continue).?;
                if (!person.visible or person.vehicle != null) continue;
                const dx: f32 = @floatCast(person.x - p[0]);
                const dz: f32 = @floatCast(person.z - p[2]);
                const weight = @max(0, 1 - (dx * dx + dz * dz) / (near * near));
                guests += weight * weight;
            }
        }
        // The crowd bed already contains fourteen simultaneous voices.
        // Save it for actual groups and leave space for individual remarks.
        const crowd = smooth(0.5, 20, guests);
        const forest = (1 - 0.9 * storm) * (1 - 0.6 * alt) * close;
        var out = Terrain{
            .gains = .{
                // A little air survives in a sheltered clearing. Height opens
                // the canopy, but only bad weather should sound like a gale.
                (0.18 + 0.13 * alt + 0.10 * cloud + 0.54 * storm) * (1 - 0.32 * wooded * (1 - alt)),
                (1 - dusk) * (0.13 + 0.55 * wooded) * forest,
                dusk * (0.14 + 0.32 * wooded) * forest,
                (0.10 + 0.54 * wooded) * (1 - 0.8 * storm) * (1 - 0.6 * alt),
                shore * (0.68 + 0.3 * storm) * (1 - 0.5 * alt),
                @min(storm * 1.05, 1),
                crowd * (1 - 0.65 * alt) * (1 - 0.5 * storm),
                0,
            },
        };
        var best: f32 = 45 * 45;
        for (s.buildings.rows.items) |lot| {
            const id = lot.definition(data).id;
            if (!std.mem.eql(u8, id, "garden") and !std.mem.eql(u8, id, "grand_garden")) continue;
            const w, const h = lot.size(data);
            const x = (@as(f64, @floatFromInt(lot.site.x)) + 0.5 * @as(f64, @floatFromInt(w))) * map.cellSize();
            const z = (@as(f64, @floatFromInt(lot.site.z)) + 0.5 * @as(f64, @floatFromInt(h))) * map.cellSize();
            const center = Vec{ @floatCast(x), @floatCast(map.groundY(x, z) + 1), @floatCast(z) };
            const distance = mix.squared(center, p);
            if (distance >= best) continue;
            best = distance;
            out.fountain = center;
            out.gains[7] = 1 - 0.5 * storm;
        }
        // Keep the park audible through the walls without drowning out a
        // conversation at the desk. Speech and indoor footsteps stay dry.
        if (s.owner.mode == .room) for (&out.gains) |*level| {
            level.* *= 0.16;
        };
        return out;
    }
};

pub const Observer = struct {
    random: std.Random.DefaultPrng = .init(0x766f696365),
    now: f64 = 0,
    park_id: ?u64 = null,
    tick: u64 = 0,
    last_motion: f64 = 0,
    riding: ?Handle = null,
    travelled: f64 = 0,
    drive_until: f64 = 0,
    cash: ?i64 = null,
    coins_in: f64 = 0,
    coins_out: f64 = 0,
    terrain: Terrain = .{},
    scan: f64 = 0,
    voices: f64 = 0,
    idle: f64 = 0,
    thunder: f64 = 0,
    near: bool = false,
    contact: [8]Handle = undefined,
    n_contact: usize = 0,
    /// Goats and pigs that called, by livestock number.
    bleats: [8]struct { number: u32, pig: bool } = undefined,
    n_bleats: usize = 0,
    equipment: @import("equipment.zig").Tracker = .{},
    giant: Resident = .{},
    roars: ?u32 = null,
    thuds: ?u32 = null,
    foot: ?bool = null,
    on_foot: bool = false,
    animals: [8192]Resident = @splat(.{}),
    motors: [8192]Motor = @splat(.{}),

    pub fn leavePark(self: *Observer) void {
        // Invalidating park_id refreshes animals, vehicles, the listener
        // and the terrain scan together on the next in-world frame.
        self.park_id = null;
        self.on_foot = false;
        self.n_contact = 0;
        self.n_bleats = 0;
        self.thunder = 0;
        self.idle = 0;
        self.coins_in = 0;
        self.coins_out = 0;
        self.drive_until = 0;
        self.equipment = .{};
    }

    pub fn varying(self: *Observer, low: f32, high: f32) f32 {
        return low + (high - low) * self.random.random().float(f32);
    }

    pub fn event(self: *Observer, e: events.Event) void {
        self.equipment.event(e);
        switch (e.kind) {
            .lightning => {
                const delay = self.varying(0.2, 3.5);
                self.thunder = self.now + delay;
                self.near = delay < 1.2;
            },
            .animal_call => if (e.subject) |h| {
                if (h.kind == .dinosaur and self.n_contact < self.contact.len) {
                    self.contact[self.n_contact] = h;
                    self.n_contact += 1;
                }
            } else if (self.n_bleats < self.bleats.len) {
                self.bleats[self.n_bleats] = .{ .number = @intCast(e.value), .pig = std.mem.eql(u8, e.detail, "pig") };
                self.n_bleats += 1;
            },
            else => {},
        }
    }

    /// Sample rig phase on the rendering side and play an accepted roar
    /// once. The renderer is allowed to cull unseen herd members.
    pub fn poses(self: *Observer, models: anytype) void {
        const titan = &models.titan;
        if (titan.generation != 0 and titan.generation == self.giant.generation and titan.last == models.seconds) {
            const c = &titan.state.clock;
            self.giant.phase = @intFromFloat(@floor(c.phase / std.math.pi));
            self.giant.last_pose = self.now;
            if (self.giant.roar >= self.now) c.roar = 1.8;
            self.giant.roar = -1;
        }
        var rows = models.herd.iterator();
        while (rows.next()) |entry| {
            const actor = entry.value_ptr;
            const i = entry.key_ptr.*;
            if (i >= self.animals.len or actor.last != models.seconds) continue;
            const st = &self.animals[i];
            if (st.generation != actor.generation) continue;
            const c = &actor.state.clock;
            st.phase = @intFromFloat(@floor(c.phase / std.math.pi));
            st.last_pose = self.now;
            if (st.roar >= self.now) c.roar = 1.8;
            st.roar = -1;
        }
    }

    fn money(self: *Observer, s: *const Simulation, q: *mix.Queue) void {
        const e = if (s.economy) |*v| v else return;
        defer self.cash = e.cash;
        const last = self.cash orelse return;
        if (last < 0 or s.time.paused) return;
        const diff = e.cash -| last;
        if (diff >= 1500 and self.now >= self.coins_in) {
            q.request(.coins_in);
            self.coins_in = self.now + 2;
        } else if (diff <= -1000 and self.now >= self.coins_out) {
            q.request(.coins_out);
            self.coins_out = self.now + 1;
        }
    }

    fn engines(self: *Observer, s: *Simulation, f: *mix.Frame, dt: f32) void {
        // Some modal overlays halt simulation ticks without changing the
        // pause flag. Do not sustain the last throttle input behind them.
        if (s.time.paused) {
            if (self.now >= self.drive_until) return;
        } else if (self.now - self.last_motion > 0.3) return;
        const pop = if (s.population) |*p| p else return;
        const reg = &pop.registry;
        for (0..reg.slots(.vehicle)) |i| {
            const h = reg.handle(.vehicle, i) orelse continue;
            const v = reg.get(h).?;
            const motor = &self.motors[i];
            if (!v.visible) {
                motor.* = .{};
                continue;
            }
            const rotor = v.role == .helicopter;
            const cart = v.role == .medic or v.role == .security;
            const speed: f32 = @floatCast(@sqrt(v.vx * v.vx + v.vz * v.vz));
            const manual = s.owner.vehicle != null and s.owner.vehicle.?.eql(h) and (s.owner.mode == .fly or s.owner.mode == .drive);
            if (s.time.paused and !manual) continue;
            if (rotor and !manual) {
                const actor = s.ops.find(h) orelse continue;
                if (actor.duty.phase == .idle) continue;
            }
            if (cart and speed <= 0.15) continue;
            if (!rotor and !motor.running(h.generation, s.time, speed, dt)) continue;
            const k = @min(1.2, motor.speed / 11);
            const pitch: f32 = if (v.role == .bus) 0.85 else 1;
            const key = @as(u64, h.generation) << 32 | h.index;
            if (rotor and manual and s.story.gun.firing) {
                const heading = s.owner.driver_yaw;
                f.engines.add(f.listener, .{
                    .key = key,
                    .cue = .minigun,
                    .pos = .{ @floatCast(v.x + @sin(heading) * 1.75), @floatCast(v.y + 0.66), @floatCast(v.z + @cos(heading) * 1.75) },
                });
            }
            var pos = point(v);
            pos[1] += 1;
            f.engines.add(f.listener, .{
                .key = key,
                .cue = switch (v.role) {
                    .helicopter => .rotor,
                    .bus, .maintenance, .old_truck => .engine_truck,
                    else => .engine_jeep,
                },
                .pos = pos,
                .volume = if (rotor) 1 else if (cart) sound.db(-5) else sound.db(-11 + 11 * @min(1, k * 1.5)),
                .pitch = if (rotor) 1 else if (cart) 1.15 else pitch * (0.75 + k * 0.75),
            });
        }
    }

    // Helicopter._thud and Titan.draw_frame. These counters survive a
    // save. Start from the first sample and play only subsequent changes.
    fn story(self: *Observer, s: *const Simulation, f: *const mix.Frame, q: *mix.Queue) void {
        const gun = &s.story.gun;
        defer self.thuds = gun.thuds;
        defer self.roars = gun.roars;
        if (self.thuds != null and gun.thuds > self.thuds.?) {
            q.add(.{ .cue = if (gun.heavy) .hit_kill else .hit_flesh, .pos = f.listener.pos, .db = if (gun.heavy) 0 else -2 });
        }
        const m = &s.story.moby;
        if (!m.active()) return;
        const st = &self.giant;
        if (st.generation != m.visits) st.* = .{ .generation = m.visits };
        const dying = m.mode == .dying;
        const y = park.world.get().map.heightAt(m.x, m.z);
        if (self.roars != null and gun.roars > self.roars.?) {
            const height: f64 = if (dying) 5.1 else 8.16;
            q.add(.{
                .cue = .roar_tyrannosaurus,
                .pos = .{ @floatCast(m.x), @floatCast(y + height), @floatCast(m.z) },
                .db = 6,
                .pitch = if (dying) 0.6 else 0.8,
            });
            if (!dying) st.roar = self.now + 0.15;
        }
        if (dying or s.time.paused) return;
        const p = Vec{ @floatCast(m.x), @floatCast(y), @floatCast(m.z) };
        const phase = if (self.now - st.last_pose <= 0.2) st.phase else null;
        defer st.step = phase;
        if (st.step_pos == null or m.speed < 0.3 or mix.squared(p, f.listener.pos) > 50 * 50) {
            st.step_pos = p;
            return;
        }
        // The fallback rig has no clock. Use the same scale and distance
        // threshold as a regular animal while the model is out of view.
        const scale = comptime for (@import("content").rules.profiles) |pr| {
            if (std.mem.eql(u8, pr.model, "tyrannosaur")) break 10.2 / pr.head;
        } else unreachable;
        if (if (phase != null) st.step == null or st.step == phase else mix.squared(p, st.step_pos.?) < scale * scale * 1.2) return;
        const odd = if (phase) |step| @mod(step, 2) != 0 else st.alternate;
        const side: f64 = if (odd) -0.35 * scale else 0.35 * scale;
        q.add(.{
            .cue = if (odd) .step_heavy2 else .step_heavy,
            .pos = .{ @floatCast(m.x + @cos(m.yaw) * side), p[1], @floatCast(m.z - @sin(m.yaw) * side) },
            .db = 6,
            .pitch = 0.75,
        });
        st.step_pos = p;
        st.alternate = !st.alternate;
    }

    fn livestock(self: *Observer, s: *Simulation, q: *mix.Queue) void {
        defer self.n_bleats = 0;
        for (self.bleats[0..self.n_bleats]) |call| {
            const a = @import("../../game/dinosaurs/animal_control.zig").stockAt(s, call.number) orelse continue;
            q.add(.{
                .cue = if (call.pig) .grunt_pig else .bleat_goat,
                // A kid or piglet is higher.
                .pitch = @as(f32, @floatCast(1.5 - 0.5 * std.math.clamp(a.growth, 0, 1))) * self.varying(0.9, 1.1),
                .pos = .{ @floatCast(a.x), @floatCast(a.y + 0.6), @floatCast(a.z) },
            });
        }
    }

    fn dinosaurs(self: *Observer, s: *Simulation, f: *const mix.Frame, q: *mix.Queue) void {
        const pop = if (s.population) |*p| p else return;
        const data = if (s.catalog) |*c| c.data() else return;
        const listen = self.now >= self.voices or self.n_contact != 0;
        if (listen) self.voices = self.now + 0.2;
        defer self.n_contact = 0;
        const steps = !s.time.paused and s.time.speed <= 2;
        if (!listen and !steps) return;
        var walkers: usize = 0;
        const k = pop.herd.kernel;
        for (k.d_live, 0..) |live, i| {
            if (!listen and walkers >= 3) break;
            if (live == 0) continue;
            const d = k.dinoRow(i);
            if (d.has(sp.DEAD | sp.GONE | sp.CARRIED)) continue;
            const p = point(d);
            const distance = mix.squared(p, f.listener.pos);
            if (distance > 252 * 252 or (!listen and distance > 50 * 50)) continue;
            const h = pop.registry.handle(.dinosaur, i) orelse continue;
            const st = &self.animals[i];
            const plan = &pop.herd.plans[i];
            if (plan.wild.species >= data.species.len) continue;
            const def = &data.species[plan.wild.species];
            const size: f32 = @floatCast(plan.growth.scale * (0.4 + 0.6 * d.growth) * plan.growth.build);
            const loose = @import("../../game/wildlife/wildlife.zig").escaped(s, h);
            const info = callFor(def.model) orelse continue;
            const speed: f64 = @floatFromInt(@min(3, s.time.speed));
            if (st.generation != h.generation) st.* = .{
                .generation = h.generation,
                .state = d.state,
                .loose = loose,
                .next = self.now + self.varying(3, @floatCast(info.every)) / speed,
            };
            const heavy = def.bulk * size;
            if (steps and walkers < 3 and heavy >= 0.8 and distance < 50 * 50) {
                walkers += 1;
                const phase = if (self.now - st.last_pose <= 0.2) st.phase else null;
                defer st.step = phase;
                if (d.speed < 0.3 or st.step_pos == null) {
                    st.step_pos = p;
                } else if (self.now >= st.step_after and (if (phase != null) st.step != null and st.step != phase else mix.squared(p, st.step_pos.?) >= @max(0.32, size * size * 1.2))) {
                    const odd = if (phase) |step| @mod(step, 2) != 0 else st.alternate;
                    q.add(.{
                        .cue = if (odd) .step_heavy2 else .step_heavy,
                        .pos = p,
                        .pitch = self.varying(0.85, 1.05) / @sqrt(@max(0.6, heavy)),
                        .db = std.math.clamp(6.020599913 * @log2(heavy / 1.5), -10, 4),
                    });
                    st.alternate = !st.alternate;
                    st.step_after = self.now + 0.3;
                    st.step_pos = p;
                }
            }
            if (!listen) continue;
            const changed = st.state != d.state;
            const rage = (changed and (d.state == DS.DS_RAMPAGE or d.state == DS.DS_FIGHT)) or (loose and !st.loose);
            const alarm = changed and (d.state == DS.DS_FLEE or d.state == DS.DS_HUNT);
            st.state = d.state;
            st.loose = loose;
            if (d.state == DS.DS_SLEEP or d.state == DS.DS_DOZE or d.state == DS.DS_GREET) continue;
            const contact = for (self.contact[0..self.n_contact]) |peer| {
                if (peer.eql(h)) break true;
            } else false;
            if (!rage and !alarm and !contact) {
                // The player's animal speaks when the player does.
                if (played.isDinosaur(s, h)) continue;
                if (s.time.paused or self.now < st.next) continue;
                st.next = self.now + info.every * self.varying(0.6, 1.6) / speed;
                if (self.now < self.idle) continue;
                self.idle = self.now + 3;
            }
            const growth: f32 = @floatCast(std.math.clamp(d.growth, 0, 1));
            var pitch = (1.7 - 0.7 * growth) * self.varying(0.92, 1.08) * info.pitch;
            if (alarm and !d.has(sp.CARNIVORE)) pitch *= 1.15;
            const cue = if (rage or alarm) info.alarm orelse info.idle else info.idle;
            q.add(.{
                .cue = cue,
                .roar = if (!contact and std.mem.startsWith(u8, @tagName(cue), "roar_")) h.index else null,
                .pitch = pitch,
                .pos = .{ p[0], p[1] + 3 * size, p[2] },
                .db = -8 + 8 * growth + @as(f32, if (rage) 3 else 0),
            });
        }
    }

    fn feet(self: *Observer, walk: ?Walk, q: *mix.Queue) void {
        const w = walk orelse {
            self.foot = null;
            return;
        };
        if (!w.walking or w.wet) {
            self.foot = null;
            return;
        }
        // Use the owner's actual half-strides, including the current
        // stance, instead of measuring distance a second time on screen.
        defer self.foot = w.step;
        if (self.foot == null or self.foot.? == w.step) return;
        const map = &park.world.get().map;
        const c = map.cellOf(w.feet[0], w.feet[2]);
        // Player.water_depth measures the bed even during a leap. A
        // bridge across the same water is still a dry walking surface.
        if (!w.flooring and map.isWater(c.x, c.z) and !map.isBridge(c.x, c.z) and
            map.waterY(w.feet[0], w.feet[2]) - map.heightAt(w.feet[0], w.feet[2]) > 0.3) return;
        q.add(.{
            .pos = w.feet,
            .cue = if (w.flooring or map.isPath(c.x, c.z) or map.isRoad(c.x, c.z)) .step_path else .step_grass,
            .db = if (w.running) 2 else 0,
            .pitch = self.varying(0.9, 1.1),
        });
    }

    pub fn observe(self: *Observer, q: *mix.Queue, settings: sound.Settings, sim: ?*Simulation, orbit: anytype, dt: f32) mix.Frame {
        self.now += dt;
        var f = mix.Frame{ .settings = settings };
        if (q.ui == .ui_click) q.clicks = self.varying(0.97, 1.03);
        const s = sim orelse {
            self.leavePark();
            return f;
        };
        if (self.park_id != s.input.seed or self.tick > s.time.tick) {
            if (self.park_id != null) self.leavePark();
            self.park_id = s.input.seed;
            self.riding = null;
            self.last_motion = self.now;
            self.scan = 0;
            self.voices = 0;
            self.cash = null;
            self.foot = null;
            self.giant = .{};
            self.thuds = null;
            self.roars = null;
            @memset(&self.animals, .{});
            @memset(&self.motors, .{});
        }
        const changed_vehicle = !std.meta.eql(self.riding, s.owner.vehicle);
        if (self.tick != s.time.tick or changed_vehicle) self.last_motion = self.now;
        // PausedDrive advances only the driver's odometer, even in reverse.
        // Bridge frames between its 60 Hz updates, but never sustain a loop
        // from the frozen velocity behind a menu or in a loaded save.
        if (changed_vehicle or !s.time.paused or s.owner.mode != .drive or settings.mute) {
            self.drive_until = 0;
        } else if (s.owner.travelled > self.travelled) {
            self.drive_until = self.now + 2 * @import("../../game/player/owner_motor.zig").dt;
        }
        self.travelled = s.owner.travelled;
        self.riding = s.owner.vehicle;
        self.tick = s.time.tick;
        const sample = Sample.at(s, orbit);
        self.on_foot = s.owner.exposed() and s.owner.until_morning == 0 and s.story.talk == null;
        f.listener = sample.listener;
        f.menu = false;
        f.indoors = s.owner.mode == .room;
        self.money(s, q);
        if (settings.mute) {
            self.thunder = 0;
            self.n_contact = 0;
            self.n_bleats = 0;
            self.equipment = .{};
            self.giant = .{};
            self.thuds = null;
            self.roars = null;
            self.foot = null;
            return f;
        }
        if (self.now >= self.scan) {
            self.terrain = Terrain.scan(s, sample);
            self.scan = self.now + 0.4;
        }
        f.ambient = self.terrain.gains;
        f.fountain = self.terrain.fountain;
        self.engines(s, &f, dt);
        self.equipment.observe(s, &f, q, self);
        self.story(s, &f, q);
        self.dinosaurs(s, &f, q);
        self.livestock(s, q);
        self.feet(sample.walk, q);
        if (self.thunder != 0 and self.now >= self.thunder) {
            q.add(.{
                .cue = if (self.near) .thunder_near else .thunder_far,
                .pos = f.listener.pos,
                .db = self.varying(-3, 0),
                .pitch = self.varying(0.85, 1.05),
            });
            self.thunder = 0;
        }
        return f;
    }
};

test "sound: empty landing, daytime, parking and pausing a moving truck" {
    const t = std.testing;
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const island = try @import("../../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer s.deinit();
    const reg = &s.population.?.registry;
    const h = try reg.create(.vehicle, .{ .role = .maintenance, .x = 130, .z = 60, .y = 1 });
    const o = try t.allocator.create(Observer);
    defer t.allocator.destroy(o);
    o.* = .{};
    const orbit = .{ .target = Vec{ 130, 1, 60 }, .distance = @as(f32, 5), .yaw = @as(f32, 0), .pitch = @as(f32, 0.2) };
    var queue: mix.Queue = .{};
    s.time.tick = @import("../../game/economy/economy.zig").dayTicks(data.data()) / 2;
    const landing = o.observe(&queue, .{}, &s, orbit, 0);
    try t.expectEqual(0, landing.ambient[2]);
    try t.expectEqual(0, landing.ambient[6]);
    try t.expectEqual(0, landing.engines.count);
    reg.get(h).?.vx = 3;
    const moving = o.observe(&queue, .{}, &s, orbit, 0.05);
    try t.expectEqual(1, moving.engines.count);
    try t.expectEqual(Cue.engine_truck, moving.engines.rows[0].cue);
    s.time.pause();
    try t.expectEqual(0, o.observe(&queue, .{}, &s, orbit, 0.05).engines.count);
    s.time.unpause();
    try t.expectEqual(0, o.observe(&queue, .{}, &s, orbit, 0.5).engines.count);
    reg.get(h).?.vx = 0;
    s.time.tick += 1;
    try t.expectEqual(1, o.observe(&queue, .{}, &s, orbit, 0.05).engines.count);
    s.time.tick += 2 * HZ;
    try t.expectEqual(0, o.observe(&queue, .{}, &s, orbit, 0.05).engines.count);
}

test "sound: three nearby engines start on motion, idle for two seconds and clear on park switch" {
    const t = std.testing;
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    const island = try @import("../../world/island.zig").create(t.allocator, &data, 12345, 128);
    defer t.allocator.free(island.bytes);
    var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(island.bytes), t.allocator);
    defer s.deinit();
    const observer = try t.allocator.create(Observer);
    defer t.allocator.destroy(observer);
    observer.* = .{};
    const orbit = .{ .target = Vec{ 130, 1, 60 }, .distance = @as(f32, 5), .yaw = @as(f32, 0), .pitch = @as(f32, 0.2) };
    var queue: mix.Queue = .{};
    const here = observer.observe(&queue, .{}, &s, orbit, 0).listener.pos;
    const reg = &s.population.?.registry;
    var trucks: [3]Handle = undefined;
    for (&trucks, [_]f64{ 1, 9, 69.9 }) |*h, dx| {
        h.* = try reg.create(.vehicle, .{ .role = .maintenance, .x = here[0] + dx, .y = here[1] - 1, .z = here[2] });
    }
    s.time.tick += 1;
    try t.expectEqual(0, observer.observe(&queue, .{}, &s, orbit, 0.05).engines.count);
    for (trucks) |h| reg.get(h).?.vx = -4;
    s.time.tick += 1;
    const reverse = observer.observe(&queue, .{}, &s, orbit, 0.05);
    try t.expectEqual(3, reverse.engines.count);
    for (reverse.engines.rows[0..3]) |motor| {
        try t.expectEqual(Cue.engine_truck, motor.cue);
        try t.expect(motor.pitch > 0.75);
    }
    reg.get(trucks[2]).?.x = @as(f64, here[0]) + 70.1;
    s.time.tick += 1;
    try t.expectEqual(2, observer.observe(&queue, .{}, &s, orbit, 0.05).engines.count);
    reg.get(trucks[2]).?.x -= 0.2;
    for (trucks) |h| reg.get(h).?.vx = 0;
    s.time.tick += 2 * HZ - 1;
    try t.expectEqual(3, observer.observe(&queue, .{}, &s, orbit, 0.05).engines.count);
    s.time.tick += 1;
    try t.expectEqual(0, observer.observe(&queue, .{}, &s, orbit, 0.05).engines.count);

    for (trucks) |h| reg.get(h).?.vx = 4;
    s.time.tick += 1;
    try t.expectEqual(3, observer.observe(&queue, .{}, &s, orbit, 0.05).engines.count);
    observer.leavePark();
    for (trucks) |h| reg.get(h).?.vx = 0;
    try t.expectEqual(0, observer.observe(&queue, .{}, &s, orbit, 0.05).engines.count);
}
