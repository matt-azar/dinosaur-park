//! Direct touch has no reliable primary-button release on a pinch. Defer
//! park taps until lift and send controls through the normal pointer path.
const std = @import("std");
const sdl = @import("sdl");

pub const Point = [2]f32;
const Contact = struct { device: u64, id: u64, point: Point };
pub const Motion = struct { from: Point, to: Point, factor: f32 = 1 };
pub const Result = union(enum) { none, cancel, change: Motion };

fn center(pair: []const Contact) Point {
    if (pair.len == 1) return pair[0].point;
    return .{ (pair[0].point[0] + pair[1].point[0]) / 2, (pair[0].point[1] + pair[1].point[1]) / 2 };
}

fn span(a: Point, b: Point) f32 {
    return std.math.hypot(a[0] - b[0], a[1] - b[1]);
}

pub const Gesture = struct {
    contacts: [8]Contact = undefined,
    count: usize = 0,
    mode: enum { camera, control, ignore } = .ignore,
    start: Point = .{ 0, 0 },
    moved: bool = false,
    paired: bool = false,
    pending: ?sdl.SDL_Event = null,
    release: bool = false,

    pub fn reset(self: *Gesture) void {
        self.* = .{};
    }

    fn pointer(self: *Gesture, kind: u32, point: Point, previous: Point) void {
        var event = std.mem.zeroes(sdl.SDL_Event);
        event.type = kind;
        if (kind == sdl.SDL_EVENT_MOUSE_MOTION) {
            event.motion.x = point[0];
            event.motion.y = point[1];
            event.motion.xrel = point[0] - previous[0];
            event.motion.yrel = point[1] - previous[1];
        } else {
            event.button.button = sdl.SDL_BUTTON_LEFT;
            event.button.x = point[0];
            event.button.y = point[1];
        }
        self.pending = event;
    }

    /// Queued taps precede any later events even when SDL delivers a whole
    /// gesture between two game frames.
    pub fn poll(self: *Gesture, ev: *sdl.SDL_Event) bool {
        ev.* = self.pending orelse return false;
        self.pending = null;
        if (self.release) {
            self.release = false;
            self.pointer(sdl.SDL_EVENT_MOUSE_BUTTON_UP, .{ ev.button.x, ev.button.y }, self.start);
        }
        return true;
    }

    pub fn finger(self: *Gesture, kind: u32, device: u64, id: u64, point: Point, camera: bool) Result {
        if (device == sdl.SDL_MOUSE_TOUCHID) return .none;
        const slot = for (self.contacts[0..self.count], 0..) |c, i| {
            if (c.id == id and c.device == device) break i;
        } else self.count;
        if (kind == sdl.SDL_EVENT_FINGER_DOWN) {
            if (slot != self.count) return .none;
            if (self.count == self.contacts.len) {
                self.mode = .ignore;
                return .cancel;
            }
            self.contacts[self.count] = .{ .device = device, .id = id, .point = point };
            self.count += 1;
            if (self.count == 1) {
                self.mode = if (camera) .camera else .control;
                self.start = point;
                self.moved = false;
                self.paired = false;
                if (!camera) self.pointer(sdl.SDL_EVENT_MOUSE_BUTTON_DOWN, point, point);
            } else {
                self.paired = true;
                if (self.mode != .camera or self.count > 2 or self.contacts[0].device != device or !camera) {
                    self.mode = .ignore;
                    return .cancel;
                }
            }
            return .none;
        }
        if (slot == self.count) return .none;
        const pair = self.contacts[0..self.count];
        const prior = pair[slot].point;
        if (kind != sdl.SDL_EVENT_FINGER_MOTION) {
            self.count -= 1;
            pair[slot] = pair[self.count];
            const mode = self.mode;
            // Lifting either finger ends the gesture. The other cannot tap.
            self.mode = .ignore;
            if (kind == sdl.SDL_EVENT_FINGER_CANCELED) return .cancel;
            if (mode == .control) self.pointer(sdl.SDL_EVENT_MOUSE_BUTTON_UP, point, prior);
            if (mode == .camera and !self.paired and !self.moved and camera and span(self.start, point) < 5) {
                self.pointer(sdl.SDL_EVENT_MOUSE_BUTTON_DOWN, point, point);
                self.release = true;
            }
            return .none;
        }
        if (self.mode == .ignore) return .none;
        const before = center(pair);
        const old = if (self.paired) span(pair[0].point, pair[1].point) else 0;
        pair[slot].point = point;
        if (self.mode == .control) {
            self.pointer(sdl.SDL_EVENT_MOUSE_MOTION, point, prior);
            return .none;
        }
        if (!self.paired and !self.moved and span(self.start, point) < 5) return .none;
        const from = if (self.paired or self.moved) before else self.start;
        self.moved = true;
        const next = if (self.paired) span(pair[0].point, pair[1].point) else 0;
        return .{ .change = .{ .from = from, .to = center(pair), .factor = if (old >= 8 and next >= 8) next / old else 1 } };
    }
};

test "pinch moves the midpoint, multiplies scale and never replays an edit" {
    const t = std.testing;
    var g = Gesture{};
    var ev: sdl.SDL_Event = undefined;
    _ = g.finger(sdl.SDL_EVENT_FINGER_DOWN, 1, 7, .{ 25, 60 }, true);
    _ = g.finger(sdl.SDL_EVENT_FINGER_DOWN, 1, 8, .{ 75, 60 }, true);
    try t.expect(!g.poll(&ev));
    const a = g.finger(sdl.SDL_EVENT_FINGER_MOTION, 1, 7, .{ 10, 70 }, true).change;
    const b = g.finger(sdl.SDL_EVENT_FINGER_MOTION, 1, 8, .{ 110, 70 }, true).change;
    try t.expectEqualDeep(Point{ 50, 60 }, a.from);
    try t.expectEqualDeep(Point{ 60, 70 }, b.to);
    try t.expectApproxEqAbs(2, a.factor * b.factor, 0.0001);
    _ = g.finger(sdl.SDL_EVENT_FINGER_UP, 1, 7, .{ 10, 70 }, true);
    _ = g.finger(sdl.SDL_EVENT_FINGER_UP, 1, 8, .{ 110, 70 }, true);
    try t.expect(!g.poll(&ev));
    try t.expectEqual(0, g.count);
}

test "touch taps dispatch once, drags and canceled contacts never click" {
    const t = std.testing;
    var g = Gesture{};
    var ev: sdl.SDL_Event = undefined;
    const at = Point{ 44, 55 };
    _ = g.finger(sdl.SDL_EVENT_FINGER_DOWN, 1, 7, at, true);
    try t.expect(!g.poll(&ev));
    _ = g.finger(sdl.SDL_EVENT_FINGER_UP, 1, 7, at, true);
    try t.expect(g.poll(&ev) and ev.type == sdl.SDL_EVENT_MOUSE_BUTTON_DOWN and ev.button.x == 44);
    try t.expect(g.poll(&ev) and ev.type == sdl.SDL_EVENT_MOUSE_BUTTON_UP and ev.button.y == 55);
    try t.expect(!g.poll(&ev));
    _ = g.finger(sdl.SDL_EVENT_FINGER_DOWN, 1, 7, at, true);
    _ = g.finger(sdl.SDL_EVENT_FINGER_MOTION, 1, 7, .{ 80, 55 }, true);
    _ = g.finger(sdl.SDL_EVENT_FINGER_UP, 1, 7, at, true);
    try t.expect(!g.poll(&ev));
    _ = g.finger(sdl.SDL_EVENT_FINGER_DOWN, 1, 7, at, false);
    try t.expect(g.poll(&ev) and ev.type == sdl.SDL_EVENT_MOUSE_BUTTON_DOWN);
    try t.expect(g.finger(sdl.SDL_EVENT_FINGER_CANCELED, 1, 7, at, false) == .cancel);
    try t.expect(!g.poll(&ev));
    _ = g.finger(sdl.SDL_EVENT_FINGER_DOWN, 1, 7, at, true);
    g.reset();
    _ = g.finger(sdl.SDL_EVENT_FINGER_UP, 1, 7, at, true);
    try t.expect(!g.poll(&ev));
}

fn push(kind: u32, id: u64, x: f32, y: f32) !void {
    var ev = std.mem.zeroes(sdl.SDL_Event);
    ev.type = kind;
    ev.tfinger.touchID = 1;
    ev.tfinger.fingerID = id;
    ev.tfinger.x = x;
    ev.tfinger.y = y;
    if (!sdl.SDL_PushEvent(&ev)) return error.CouldNotQueueTouch;
}

/// Native window exercise. Feed the same SDL queue as a hardware gesture,
/// including a synthesized first-finger mouse press between the contacts.
pub fn enqueuePair() !void {
    try push(sdl.SDL_EVENT_FINGER_DOWN, 7, 0.4, 0.42);
    var ev = std.mem.zeroes(sdl.SDL_Event);
    ev.type = sdl.SDL_EVENT_MOUSE_BUTTON_DOWN;
    ev.button.which = sdl.SDL_TOUCH_MOUSEID;
    ev.button.button = sdl.SDL_BUTTON_LEFT;
    if (!sdl.SDL_PushEvent(&ev)) return error.CouldNotQueueTouch;
    try push(sdl.SDL_EVENT_FINGER_DOWN, 8, 0.6, 0.42);
    try push(sdl.SDL_EVENT_FINGER_MOTION, 7, 0.3, 0.51);
    try push(sdl.SDL_EVENT_FINGER_MOTION, 8, 0.7, 0.51);
    try push(sdl.SDL_EVENT_FINGER_UP, 7, 0.3, 0.51);
    try push(sdl.SDL_EVENT_FINGER_UP, 8, 0.7, 0.51);
}

pub fn enqueuePinch() !void {
    var ev = std.mem.zeroes(sdl.SDL_Event);
    if (@hasDecl(sdl, "SDL_EVENT_PINCH_UPDATE")) {
        ev.type = sdl.SDL_EVENT_PINCH_UPDATE;
        ev.pinch.scale = 0.5;
        if (!sdl.SDL_PushEvent(&ev)) return error.CouldNotQueueTouch;
    } else {
        try push(sdl.SDL_EVENT_FINGER_DOWN, 7, 0.3, 0.51);
        try push(sdl.SDL_EVENT_FINGER_DOWN, 8, 0.7, 0.51);
        try push(sdl.SDL_EVENT_FINGER_MOTION, 7, 0.4, 0.51);
        try push(sdl.SDL_EVENT_FINGER_MOTION, 8, 0.6, 0.51);
        try push(sdl.SDL_EVENT_FINGER_UP, 7, 0.4, 0.51);
        try push(sdl.SDL_EVENT_FINGER_UP, 8, 0.6, 0.51);
    }
    try push(sdl.SDL_EVENT_FINGER_DOWN, 7, 0.4, 0.45);
    ev.type = sdl.SDL_EVENT_WINDOW_FOCUS_LOST;
    if (!sdl.SDL_PushEvent(&ev)) return error.CouldNotQueueTouch;
    try push(sdl.SDL_EVENT_FINGER_UP, 7, 0.4, 0.45);
}
