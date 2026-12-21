//! A played animal that inspects something turns its head to it and sniffs
//! for a moment, and a living dinosaur it inspects looks back (Matt,
//! 2026-12-21: "improve animations around the new behaviors"). Poses only:
//! it follows the open card (`ui/hud/sense_card.zig`) and the simulation
//! never sees it.
const std = @import("std");
const geo = @import("rendering/mesh.zig");
const rig = @import("animation/dino_rig.zig");
const played = @import("../game/player/played_animal.zig");
const sense = @import("../game/player/played_sense.zig");
const control = @import("../game/dinosaurs/animal_control.zig");
const head = @import("../game/wildlife/wild_water.zig").head;
const Sim = @import("../game/simulation/simulation.zig").Simulation;

/// Seconds of sniffing. The gaze holds while the card is open.
const span = 2.6;
/// Seconds a living dinosaur looks back.
const answer = 3.5;

pub const State = struct {
    open: ?sense.Target = null,
    since: f64 = 0,
    age: f64 = 0,
    /// Rows of the played animal and the one it inspects.
    dino: ?usize = null,
    stock: ?usize = null,
    other: ?usize = null,
    at: geo.Vec = @splat(0),
    from: geo.Vec = @splat(0),

    pub fn update(self: *State, s: *const Sim, open: ?sense.Target, seconds: f64) void {
        self.dino = null;
        self.stock = null;
        self.other = null;
        const it = open orelse {
            self.open = null;
            return;
        };
        if (self.open == null or !std.meta.eql(self.open.?, it) or seconds < self.since) self.since = seconds;
        self.open = it;
        self.age = seconds - self.since;
        const me = played.target(s) orelse return;
        self.at = point(s, it) orelse return;
        self.from = point(s, me) orelse return;
        switch (me) {
            .dinosaur => |h| self.dino = h.index,
            .stock => |n| self.stock = control.stockRow(s, n),
            .egg => {},
        }
        if (it == .dinosaur) self.other = it.dinosaur.index;
    }

    pub fn pose(self: *const State, i: usize, input: *rig.Input) void {
        const d = input.dino orelse return;
        if (input.afloat) return;
        if (self.dino == i) {
            input.focus = self.at;
            input.sniff = self.age < span and @abs(d.speed) < 0.4;
        } else if (self.other == i and self.age > 0.4 and self.age < answer) switch (@import("../game/dinosaurs/behavior.zig").state(d)) {
            .idle, .watch, .wander, .follow, .patrol => input.focus = self.from,
            else => {},
        };
    }

    /// How far a played goat or pig lowers its head, 0 to 1.
    pub fn stockHead(self: *const State, i: usize, speed: f64) ?f64 {
        if (self.stock != i or self.age >= span or speed > 0.4) return null;
        const envelope = @sin(std.math.pi * self.age / span);
        return envelope * (0.45 + 0.12 * @sin(self.age * 9));
    }
};

fn point(s: *const Sim, t: sense.Target) ?geo.Vec {
    const at = sense.place(s, t) orelse return null;
    const up: f64 = switch (t) {
        .dinosaur => |h| blk: {
            const b = &s.population.?.herd;
            const d = b.kernel.dinoRow(h.index);
            break :blk if (d.has(@import("park").spatial.DEAD)) 0.3 else head(&b.plans[h.index], d) * 0.85;
        },
        .stock => 0.6,
        .egg => 0.2,
    };
    return .{ @floatCast(at.x), @floatCast(at.y + up), @floatCast(at.z) };
}
