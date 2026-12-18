//! Orbit Rex. All dimensions are in playfield pixels and seconds. The
//! table has its own fixed clock and never consumes the island's RNG.
const std = @import("std");
pub const Vec = @Vector(2, f32);
pub const radius = 7.2;
pub const pivot = [2]Vec{ .{ 100, 450 }, .{ 258, 450 } };
pub const flipper_length = 65;
pub const flipper_radius = 7;
pub const bumpers = [3]Vec{ .{ 127, 143 }, .{ 231, 143 }, .{ 179, 211 } };
pub const lanes = [3]f32{ 139, 179, 219 };
pub const posts = [6]Vec{ .{ 78, 178 }, .{ 280, 178 }, .{ 77, 297 }, .{ 281, 297 }, .{ 38, 354 }, .{ 320, 354 } };
pub const bumper_radius = 20;
pub const post_radius = 5;
pub const rail_radius = 3;
pub const width = 396;
pub const height = 520;
pub const spring_x = 370;
pub const spring_y = 445;
const dt: f32 = 1.0 / 240.0;
const gravity: f32 = 940;
const resting: f32 = 0.46;
const raised: f32 = -0.53;
const extra_life: f32 = 5.0;
pub const Section = struct {
    a: Vec,
    b: Vec,
    kind: enum { rail, sling, target, wall } = .rail,
    index: usize = 0,
};

fn splat(s: f32) Vec {
    return @splat(s);
}
fn normSq(v: Vec) f32 {
    return @reduce(.Add, v * v);
}
fn mirror(p: Vec) Vec {
    return .{ 358 - p[0], p[1] };
}

const Track = struct {
    rows: [96]Section = undefined,
    n: usize = 0,
    fn add(self: *Track, a: Vec, b: Vec) void {
        self.rows[self.n] = .{ .a = a, .b = b };
        self.n += 1;
    }
    fn line(self: *Track, points: []const Vec, flip: bool) void {
        for (points[1..], points[0 .. points.len - 1]) |b, a| {
            self.add(if (flip) mirror(a) else a, if (flip) mirror(b) else b);
        }
    }
    fn arc(self: *Track, x: f32, y: f32, r: f32, right: bool) void {
        var start: Vec = .{ x, y - r };
        for (1..13) |j| {
            const angle = @as(f32, @floatFromInt(j)) * (std.math.pi / 24.0);
            const next: Vec = .{ if (right) x + r * @sin(angle) else x - r * @sin(angle), y - r * @cos(angle) };
            self.add(start, next);
            start = next;
        }
    }
};

fn tracks() Track {
    @setEvalBranchQuota(10000);
    var t: Track = .{};
    // The outer orbit carries the launch up the right side and across
    // the top. The launch chute is open to returning balls.
    t.add(.{ 12, 93 }, .{ 12, 416 });
    t.arc(93, 93, 81, false);
    t.add(.{ 93, 12 }, .{ 296, 12 });
    t.arc(296, 100, 88, true);
    t.add(.{ 384, 100 }, .{ 384, 508 });
    t.add(.{ 356, 111 }, .{ 356, 508 });
    t.add(.{ 346, 111 }, .{ 346, 416 });
    for (t.rows[0..t.n]) |*s| s.kind = .wall;
    for ([_]bool{ false, true }) |flip| {
        t.line(&.{ .{ 12, 416 }, .{ 30, 452 }, .{ 137, 515 } }, flip);
        t.line(&.{ .{ 38, 354 }, .{ 38, 407 }, .{ 100, 450 } }, flip);
        t.line(&.{ .{ 78, 178 }, .{ 53, 151 }, .{ 46, 129 }, .{ 46, 96 }, .{ 51, 76 }, .{ 68, 56 }, .{ 90, 47 }, .{ 109, 47 } }, flip);
        t.line(&.{ .{ 119, 56 }, .{ 119, 94 } }, flip);
        t.line(&.{ .{ 159, 56 }, .{ 159, 94 } }, flip);
        // Two elastic kickers above the return lanes.
        t.line(&.{ .{ 69, 344 }, .{ 69, 390 }, .{ 119, 419 }, .{ 69, 344 } }, flip);
        t.rows[t.n - 1].kind = .sling;
        t.rows[t.n - 1].index = @intFromBool(flip);
        t.line(&.{ .{ 12, 198 }, .{ 22, 209 } }, flip);
        for (0..3) |i| {
            const h: f32 = @floatFromInt(i);
            t.line(&.{ .{ 22 + 7 * h, 209 + 25 * h }, .{ 29 + 7 * h, 234 + 25 * h } }, flip);
            t.rows[t.n - 1].kind = .target;
            t.rows[t.n - 1].index = (if (flip) @as(usize, 3) else 0) + i;
        }
        t.line(&.{ .{ 43, 284 }, .{ 12, 318 } }, flip);
    }
    return t;
}
const track = tracks();
pub const rails = track.rows[0..track.n];
pub const Phase = enum { ready, live, draining, over };
pub const Action = enum { minimize, pause, help, restart, cancel, launch, left, right, nudge };
pub const Input = struct { left: bool = false, right: bool = false, launch: bool = false };
pub const Sound = enum { flipper, fire, ping, kick, lane, mission, lost, tilt, finish };
pub const Status = enum { launch, skill, bumper, target, lane, multiball, lost, saved, bonus, tilt, nudge, none };
const Ball = struct {
    p: Vec = .{ spring_x, spring_y },
    v: Vec = .{ 0, 0 },
    live: bool = false,
    idle: f32 = 0,
    lane: u8 = 0,
};
pub const Flipper = struct {
    angle: f32 = resting,
    speed: f32 = 0,
    rising: bool = false,
    pub fn tip(self: Flipper, idx: usize) Vec {
        return pivot[idx] + splat(flipper_length) * Vec{ if (idx == 0) @cos(self.angle) else -@cos(self.angle), @sin(self.angle) };
    }
    fn move(self: *Flipper, held: bool, tilted: bool) void {
        // A tap can arrive entirely between two frames. Power the coil
        // until the end of its stroke, then let the spring take over.
        // Keep lane rotation on the input edge, separate from this motion.
        const old = self.angle;
        const powered = !tilted and (held or self.rising);
        // Eight steps up and sixteen down. Even at the tip the bat and
        // fastest ball close by less than their combined radii per step.
        self.angle = if (powered) @max(raised, old - dt * 30) else @min(resting, old + dt * 15);
        self.rising = powered and self.angle > raised;
        self.speed = (self.angle - old) / dt;
    }
};
pub const Game = struct {
    phase: Phase = .ready,
    balls: [3]Ball = @splat(.{}),
    bats: [2]Flipper = @splat(.{}),
    score: u64 = 0,
    high: u64 = 0,
    saved: u64 = 0,
    save_failed: bool = false,
    number: u8 = 1,
    multiplier: u8 = 1,
    circuits: u16 = 0,
    lit: u8 = 0,
    rolled: u8 = 0,
    bank: u8 = 0,
    pop: [3]f32 = @splat(0),
    kicked: [2]f32 = @splat(0),
    struck: [6]f32 = @splat(0),
    time: f32 = 0,
    left: f32 = 0,
    charge: f32 = 0,
    save_time: f32 = 0,
    used_save: bool = false,
    tilt_meter: f32 = 0,
    tilted: bool = false,
    paused: bool = false,
    minimized: bool = false,
    help: bool = false,
    confirm: bool = false,
    prior: Input = .{},
    pressed: Input = .{},
    status: Status = .none,
    flash: f32 = 0,
    delay: f32 = 0,
    skill: u8 = 1,
    sound: ?Sound = null,
    nudge_left: bool = true,

    pub fn playing(self: *const Game) bool {
        return !self.paused and !self.help and !self.confirm;
    }
    pub fn count(self: *const Game) u8 {
        var n: u8 = 0;
        for (self.balls) |b| n += @intFromBool(b.live);
        return n;
    }
    pub fn restart(self: *Game) void {
        self.* = .{ .high = self.high, .saved = self.saved, .save_failed = self.save_failed };
    }
    pub fn hide(self: *Game) void {
        self.minimized = true;
        self.suspendPlay();
    }
    pub fn suspendPlay(self: *Game) void {
        if (self.phase == .live) self.paused = true;
        self.charge = 0;
        self.pressed = .{};
        self.prior = .{};
    }

    pub fn act(self: *Game, action: Action) void {
        if (self.help) {
            if (action == .help or action == .cancel or action == .pause) self.help = false;
            return;
        }
        if (self.confirm) {
            if (action == .restart) self.restart();
            if (action == .cancel) self.confirm = false;
            return;
        }
        switch (action) {
            .minimize => self.hide(),
            .pause => self.paused = !self.paused,
            .help => self.help = true,
            .restart => if (self.phase == .over or (self.phase == .ready and self.score == 0 and self.number == 1)) self.restart() else {
                self.confirm = true;
            },
            .launch => {
                if (self.phase == .over) self.restart();
                if (self.paused) {
                    self.paused = false;
                    return;
                }
                self.pressed.launch = true;
            },
            .left => self.pressed.left = true,
            .right => self.pressed.right = true,
            .nudge => self.nudge(),
            .cancel => self.paused = false,
        }
    }

    fn chime(self: *Game, fx: Sound) void {
        if (self.sound == null or @backingInt(fx) > @backingInt(self.sound.?)) self.sound = fx;
    }
    fn notice(self: *Game, event: Status, seconds: f32) void {
        if (self.flash > 0 and (self.status == .multiball or self.status == .skill or self.status == .bonus) and (event == .bumper or event == .lane or event == .target)) return;
        self.status = event;
        self.flash = seconds;
    }
    fn points(self: *Game, value: u32) void {
        if (self.tilted) return;
        self.score +|= @as(u64, value) * self.multiplier;
        self.high = @max(self.high, self.score);
    }
    fn nudge(self: *Game) void {
        if (self.phase != .live or !self.playing() or self.tilted) return;
        self.tilt_meter += 1;
        if (self.tilt_meter >= 2.7) {
            self.tilted = true;
            self.save_time = 0;
            self.notice(.tilt, 5);
            self.chime(.tilt);
            return;
        }
        for (&self.balls) |*b| if (b.live) {
            b.v += Vec{ if (self.nudge_left) 102 else -102, -105 };
        };
        self.nudge_left = !self.nudge_left;
        self.notice(.nudge, 0.7);
        self.chime(.kick);
    }
    fn launch(self: *Game) void {
        self.balls[0] = .{ .p = .{ spring_x, spring_y + 32 * self.charge }, .v = .{ 0, -(1015 + 300 * self.charge) }, .live = true };
        self.phase = .live;
        self.charge = 0;
        self.save_time = if (self.used_save) 0 else extra_life;
        self.notice(.launch, 0.9);
        self.chime(.fire);
    }
    fn drain(self: *Game) void {
        if (self.count() != 0) return;
        self.phase = .draining;
        self.delay = 1.15;
        if (self.save_time > 0) {
            self.used_save = true;
            self.notice(.saved, 1.5);
            self.chime(.lane);
        } else {
            self.notice(.lost, 1.25);
            self.chime(.lost);
        }
    }
    fn nextBall(self: *Game) void {
        if (self.save_time == 0) {
            if (self.number == 3) {
                self.phase = .over;
                self.chime(.finish);
                return;
            }
            self.number += 1;
            self.used_save = false;
            self.multiplier = 1;
        }
        self.phase = .ready;
        self.tilt_meter = 0;
        self.tilted = false;
        self.save_time = 0;
        self.skill = (self.skill + 1) % 3;
    }
    // Three independent sets can be filled in any order. A complete
    // board releases two new balls and lights the next score multiplier.
    pub fn bankDone(self: *const Game) bool {
        return self.bank & 7 == 7 or self.bank & 56 == 56;
    }
    fn checkMission(self: *Game) void {
        if (self.lit != 7 or self.rolled != 7 or !self.bankDone()) return;
        self.points(25000);
        self.circuits +|= 1;
        self.multiplier = @min(5, self.multiplier + 1);
        self.lit = 0;
        self.rolled = 0;
        self.bank = 0;
        for (&self.balls, 0..) |*b, i| {
            if (b.live) continue;
            b.* = .{ .p = .{ if (i == 1) 53 else 305, 117 }, .v = .{ if (i == 1) 115 else -115, 205 }, .live = true };
        }
        self.save_time = 0;
        self.notice(.multiball, 2.0);
        self.chime(.mission);
    }

    fn rollover(self: *Game, b: *Ball) void {
        if (self.tilted) return;
        var crossed: u8 = 0;
        if (@abs(b.p[1] - 74) < 10) {
            for (lanes, 0..) |x, i| {
                if (@abs(b.p[0] - x) > 17) continue;
                crossed = bit(i);
                if (b.lane == crossed) break;
                const skill_shot = i == self.skill and self.save_time > extra_life - 1.8;
                const was = self.rolled;
                self.rolled |= crossed;
                self.points(if (skill_shot) 5000 else if (was != self.rolled) 1200 else 200);
                if (self.rolled == 7 and was != 7) {
                    self.points(5000);
                    self.multiplier = @min(self.multiplier + 1, 5);
                    self.notice(.bonus, 1.2);
                } else self.notice(if (skill_shot) .skill else .lane, 0.7);
                self.chime(.lane);
                self.checkMission();
                break;
            }
        }
        b.lane = crossed;
    }

    fn stepBall(self: *Game, b: *Ball) void {
        b.v[1] += gravity * dt;
        b.v *= splat(0.99978);
        const vv = normSq(b.v);
        if (vv > 1340 * 1340) b.v *= splat(1340 / @sqrt(vv));
        b.p += b.v * splat(dt);
        if (b.p[1] > height + radius) {
            b.live = false;
            self.drain();
            return;
        }
        if (b.p[0] > 356 and b.p[1] > spring_y and b.v[1] > 0) {
            // A weak return into the shooter lane is served again.
            b.p[1] = spring_y;
            b.v = .{ 0, -1150 };
            self.chime(.fire);
        }
        for (rails) |s| {
            if (!near(b.p, s.a, s.b, rail_radius + radius)) continue;
            const p = nearest(b.p, s.a, s.b);
            const rebound: f32 = if (s.kind == .wall and b.p[1] < 130) 0.88 else 0.68;
            const n = contact(b, p, rail_radius, .{ 0, 0 }, rebound) orelse continue;
            if (self.tilted) continue;
            switch (s.kind) {
                .sling => {
                    if (self.kicked[s.index] > 0.06) continue;
                    kick(b, n, 520);
                    self.kicked[s.index] = 0.16;
                    self.points(100);
                    self.chime(.kick);
                },
                .target => {
                    if (self.struck[s.index] > 0.045) continue;
                    self.struck[s.index] = 0.18;
                    kick(b, n, 290);
                    const was = self.bank;
                    self.bank |= bit(s.index);
                    self.points(if (was == self.bank) 200 else 1000);
                    self.chime(.ping);
                    self.notice(.target, 0.55);
                    self.checkMission();
                },
                else => {},
            }
        }
        for (posts) |p| {
            if (contact(b, p, post_radius, .{ 0, 0 }, 0.75) != null and !self.tilted) self.points(10);
        }
        for (bumpers, 0..) |p, i| {
            const n = contact(b, p, bumper_radius, .{ 0, 0 }, 0.84) orelse continue;
            if (self.tilted or self.pop[i] > 0.095) continue;
            self.pop[i] = 0.17;
            kick(b, n, 620);
            self.points(if (self.lit & bit(i) == 0) 750 else 300);
            self.lit |= bit(i);
            self.notice(.bumper, 0.4);
            self.chime(.ping);
            self.checkMission();
        }
        for (self.bats, 0..) |bat, i| {
            const p = nearest(b.p, pivot[i], bat.tip(i));
            const arm = p - pivot[i];
            const omega = if (i == 0) bat.speed else -bat.speed;
            const motion = Vec{ -arm[1], arm[0] } * splat(omega);
            if (contact(b, p, flipper_radius, motion, if (bat.speed < 0) 0.48 else 0.31) != null and bat.speed < 0)
                self.chime(.flipper);
        }
        self.rollover(b);
        // Resting on a raised bat is a deliberate catch. Elsewhere a
        // motionless ball gets a gentle cabinet shake, even during tilt.
        if (normSq(b.v) < 24 * 24 and (b.p[1] < 404 or (self.bats[0].angle == resting and self.bats[1].angle == resting))) {
            b.idle += dt;
            if (b.idle > 1.8) {
                b.v = .{ if (b.p[0] < 179) 123 else -123, -256 };
                b.idle = 0;
            }
        } else b.idle = 0;
    }

    fn step(self: *Game, keys: Input) void {
        self.time += dt;
        self.flash = @max(0, self.flash - dt);
        if (self.flash == 0) self.status = .none;
        self.tilt_meter = @max(0, self.tilt_meter - 0.55 * dt);
        for (&self.pop) |*v| v.* = @max(0, v.* - dt);
        for (&self.kicked) |*v| v.* = @max(0, v.* - dt);
        for (&self.struck) |*v| v.* = @max(0, v.* - dt);
        const flip = [2]bool{ keys.left, keys.right };
        for (&self.bats, 0..) |*bat, i| {
            if (flip[i] and !(if (i == 0) self.prior.left else self.prior.right) and !self.tilted) {
                self.chime(.flipper);
                // Flippers rotate the lit upper lanes to line up a shot.
                if (i == 0) self.rolled = (self.rolled >> 1) | ((self.rolled & 1) << 2) else self.rolled = ((self.rolled << 1) & 7) | (self.rolled >> 2);
            }
            bat.move(flip[i], self.tilted);
        }
        switch (self.phase) {
            .ready => {
                if (keys.launch) self.charge = @min(1, self.charge + dt * 1.5) else if (self.prior.launch and self.charge > 0) self.launch();
            },
            .live => {
                self.save_time = @max(0, self.save_time - dt);
                for (&self.balls, 0..) |*b, i| {
                    if (!b.live) continue;
                    self.stepBall(b);
                    if (!b.live) continue;
                    for (self.balls[0..i]) |*other| if (other.live) separate(b, other);
                }
            },
            .draining => {
                self.delay -= dt;
                if (self.delay <= 0) self.nextBall();
            },
            .over => {},
        }
        self.prior = keys;
    }

    pub fn advance(self: *Game, seconds: f32, held: Input) void {
        if (!self.playing()) {
            self.pressed = .{};
            return;
        }
        self.left += std.math.clamp(seconds, 0, 0.1);
        while (self.left >= dt) {
            self.left -= dt;
            self.step(.{ .left = held.left or self.pressed.left, .right = held.right or self.pressed.right, .launch = held.launch or self.pressed.launch });
            self.pressed = .{};
        }
    }
};

pub fn bit(i: usize) u8 {
    return @as(u8, 1) << @intCast(i);
}
fn near(p: Vec, a: Vec, b: Vec, margin: f32) bool {
    return @reduce(.And, p >= @min(a, b) - splat(margin)) and @reduce(.And, p <= @max(a, b) + splat(margin));
}
fn nearest(pos: Vec, a: Vec, b: Vec) Vec {
    const ab = b - a;
    return a + ab * splat(std.math.clamp(@reduce(.Add, (pos - a) * ab) / normSq(ab), 0, 1));
}
fn contact(b: *Ball, p: Vec, r: f32, surface: Vec, bounce: f32) ?Vec {
    const d = b.p - p;
    const reach = radius + r;
    const dist_sq = normSq(d);
    if (dist_sq >= reach * reach) return null;
    const n = if (dist_sq > 0.00001) d / splat(@sqrt(dist_sq)) else Vec{ 0, -1 };
    b.p = p + n * splat(reach + 0.001);
    const approaching = @reduce(.Add, (b.v - surface) * n);
    if (approaching >= 0) return null;
    b.v -= n * splat((1 + bounce) * approaching);
    return if (approaching < -22) n else null;
}
fn kick(b: *Ball, n: Vec, speed: f32) void {
    b.v += n * splat(@max(0, speed - @reduce(.Add, b.v * n)));
}
fn separate(a: *Ball, b: *Ball) void {
    const d = a.p - b.p;
    const length = @sqrt(normSq(d));
    if (length >= radius * 2) return;
    const n = if (length > 0.0001) d / splat(length) else Vec{ 1, 0 };
    const shift = n * splat(radius - length / 2);
    a.p += shift;
    b.p -= shift;
    const speed = @reduce(.Add, (a.v - b.v) * n);
    if (speed < 0) {
        a.v -= n * splat(speed * 0.96);
        b.v += n * splat(speed * 0.96);
    }
}

test "tap to launch, keep time across different render rates, pause in flight" {
    const t = std.testing;
    var a: Game = .{};
    a.act(.launch);
    var b = a;
    for (0..60) |_| a.advance(1.0 / 60.0, .{});
    for (0..120) |_| b.advance(1.0 / 120.0, .{});
    try t.expectEqual(Phase.live, a.phase);
    try t.expect(a.balls[0].p[0] < 346);
    try t.expectEqualDeep(a.balls, b.balls);
    a.hide();
    const saved = a;
    a.advance(0.05, .{ .left = true });
    try t.expectEqualDeep(saved, a);
}

test "the flipper lifts a falling ball and a complete circuit releases multiball" {
    const t = std.testing;
    var g = Game{ .phase = .live };
    g.balls[0] = .{ .live = true, .p = .{ 143, 450 }, .v = .{ 0, 134 } };
    g.advance(1.0 / 30.0, .{ .left = true });
    try t.expect(g.balls[0].v[1] < -400);
    g.rolled = 7;
    g.lit = 7;
    g.bank = 56;
    g.checkMission();
    try t.expectEqual(3, g.count());
    try t.expectEqual(25000, g.score);
    try t.expectEqual(2, g.multiplier);
    g.restart();
    try t.expectEqual(25000, g.high);
    try t.expectEqual(0, g.score);
}

test "one early save per ball and a tilted table cannot score" {
    const t = std.testing;
    var g: Game = .{};
    for (1..4) |num| {
        for (0..2) |attempt| {
            try t.expectEqual(num, g.number);
            g.launch();
            if (attempt == 1) {
                try t.expectEqual(0, g.save_time);
                for (0..3) |_| g.nudge();
                try t.expect(g.tilted);
                g.points(100);
                try t.expectEqual(0, g.score);
            }
            g.balls[0].p[1] = 536;
            g.advance(0.05, .{});
            try t.expectEqual(Phase.draining, g.phase);
            for (0..14) |_| g.advance(0.1, .{});
        }
    }
    try t.expectEqual(Phase.over, g.phase);
}

test "flipper taps between frames complete one stroke at any render rate" {
    const t = std.testing;
    for ([_]Action{ .left, .right }, 0..) |action, i| {
        for ([_]usize{ 1, 2, 4, 8 }) |steps| {
            var g = Game{ .rolled = 1 };
            // Key down and up were polled together. Only the edge remains.
            g.act(action);
            for (0..steps) |_| g.advance(8 * dt / @as(f32, @floatFromInt(steps)), .{});
            try t.expectEqual(raised, g.bats[i].angle);
            try t.expectEqual(resting, g.bats[1 - i].angle);
            try t.expectEqual(@as(u8, if (i == 0) 4 else 2), g.rolled);
            g.advance(17 * dt, .{});
            try t.expectEqual(resting, g.bats[i].angle);
        }
    }
}

test "a brief flipper press can return the ball, hold a catch and reverse the return spring" {
    const t = std.testing;
    var g = Game{ .phase = .live };
    g.balls[0] = .{ .live = true, .p = .{ 143, 450 }, .v = .{ 0, 134 } };
    g.act(.left);
    g.advance(4 * dt, .{});
    try t.expect(g.bats[0].angle < 0);
    try t.expect(g.balls[0].v[1] < -400);
    g.advance(8 * dt, .{ .left = true, .right = true });
    for (g.bats) |bat| try t.expectEqual(raised, bat.angle);
    g.advance(5 * dt, .{ .right = true });
    const released = g.bats[0].angle;
    try t.expect(released > raised);
    try t.expectEqual(raised, g.bats[1].angle);
    g.act(.left);
    g.advance(dt, .{});
    try t.expect(g.bats[0].angle < released);
    g.tilted = true;
    g.advance(17 * dt, .{ .left = true, .right = true });
    for (g.bats) |bat| try t.expectEqual(resting, bat.angle);
}

test "win-retry either bank completes the circuit and only the new multiplier applies to later shots" {
    const t = std.testing;
    for ([_]u8{ 7, 56 }) |bank| {
        var g = Game{ .phase = .live, .multiplier = 2, .rolled = 7, .lit = 7, .bank = bank & (bank - 1) };
        g.balls[0] = .{ .live = true, .p = .{ 143, 450 }, .v = .{ 0, 134 } };
        g.checkMission();
        try t.expectEqual(0, g.score);
        g.bank = bank;
        g.checkMission();
        try t.expectEqual(3, g.count());
        try t.expectEqual(50_000, g.score);
        try t.expectEqual(3, g.multiplier);
        try t.expectEqual(0, g.lit | g.rolled | g.bank);
        g.points(100);
        try t.expectEqual(50_300, g.score);
        g.checkMission();
        try t.expectEqual(1, g.circuits);
    }
}

test "win-retry pointer and keyboard hold both flippers, focus loss pauses them and tilt locks both" {
    const t = std.testing;
    const keyboard = @import("pinball_table.zig");
    const sdl = @import("../../presentation/rendering/gpu.zig").sdl;
    const hud = @import("../hud/hud.zig");
    var ui = hud.Ui{};
    for ([_]Action{ .left, .right }, 0..) |action, i| {
        const code: u32 = if (i == 0) sdl.SDLK_Z else '/';
        var g = Game{ .rolled = 1 };
        try t.expectEqual(action, keyboard.key(code, &g).?);
        g.act(keyboard.key(code, &g).?);
        ui.pressed = .{ .pin = action };
        const input = keyboard.held(&ui, null);
        try t.expectEqual(i == 0, input.left);
        try t.expectEqual(i == 1, input.right);
        for (0..48) |_| g.advance(dt, input);
        try t.expectEqual(raised, g.bats[i].angle);
        try t.expectEqual(resting, g.bats[1 - i].angle);
        try t.expectEqual(@as(u8, if (i == 0) 4 else 2), g.rolled);
        g.launch();
        g.suspendPlay();
        try t.expect(g.paused);
        try t.expectEqual(Input{}, g.prior);
        try t.expectEqual(Input{}, g.pressed);
        const position = g.balls[0].p;
        g.advance(0.1, input);
        try t.expectEqual(position, g.balls[0].p);
        g.act(.pause);
        ui.pressed = null;
        g.advance(17 * dt, keyboard.held(&ui, null));
        try t.expectEqual(resting, g.bats[i].angle);
        for (0..3) |_| g.nudge();
        try t.expect(g.tilted);
        g.advance(8 * dt, input);
        try t.expectEqual(resting, g.bats[i].angle);
    }
}

test "pinball replays hold the launcher and either bat until the matching release" {
    const t = std.testing;
    const keyboard = @import("pinball_table.zig");
    const Bot = @import("../../presentation/input_bot.zig").Bot;
    const sdl = @import("../../presentation/rendering/gpu.zig").sdl;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    var bot = try Bot.parse(arena.allocator(), "0:Space+;0:Z+;0.5:Space-;0.5:/+;1:Z-;1.5:/-");
    const ui = @import("../hud/hud.zig").Ui{};
    var g = Game{};
    var event: sdl.SDL_Event = undefined;
    for ([_]Input{ .{ .launch = true, .left = true }, .{ .left = true, .right = true }, .{ .right = true }, .{} }, 0..) |expected, index| {
        bot.tick(index * std.time.ns_per_s / 2, .{ 1024, 640 });
        while (bot.poll(&event) == .event) {}
        const input = keyboard.held(&ui, &bot);
        try t.expectEqual(expected, input);
        for (0..48) |_| g.advance(dt, input);
        try t.expectEqual(if (expected.left) raised else resting, g.bats[0].angle);
        try t.expectEqual(if (expected.right) raised else resting, g.bats[1].angle);
    }
}
