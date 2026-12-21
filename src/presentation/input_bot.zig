//! Replays the original --inputbot syntax through the normal scene event
//! loop. Time starts after the first picture. World loads suspend the clock.
const std = @import("std");
const sdl = @import("sdl");
const Text = []const u8;
const Point = [2]f32;
const Action = union(enum) { key: u32, button: u8, move: Point, to: Point, wheel: f32, quit, mark };
const Step = struct {
    ns: u64,
    action: Action,
    edge: enum { press, release, tap } = .tap,
};

fn number(text: Text) !f32 {
    const n = std.fmt.parseFloat(f32, text) catch return error.InvalidInputScript;
    if (!std.math.isFinite(n) or @abs(n) > 1_000_000) return error.InvalidInputScript;
    return n;
}

fn point(text: Text) !Point {
    const i = std.mem.indexOfScalar(u8, text, ',') orelse return error.InvalidInputScript;
    return .{ try number(text[0..i]), try number(text[i + 1 ..]) };
}

fn key(name: Text) !u32 {
    if (name.len == 1 and std.ascii.isPrint(name[0])) return std.ascii.toLower(name[0]);
    const mapping = .{
        .{ "Shift", sdl.SDLK_LSHIFT },  .{ "Alt", sdl.SDLK_LALT },      .{ "Ctrl", sdl.SDLK_LCTRL },
        .{ "Control", sdl.SDLK_LCTRL }, .{ "Space", sdl.SDLK_SPACE },   .{ "Tab", sdl.SDLK_TAB },
        .{ "Enter", sdl.SDLK_RETURN },  .{ "Escape", sdl.SDLK_ESCAPE }, .{ "Esc", sdl.SDLK_ESCAPE },
    };
    inline for (mapping) |pair| if (std.ascii.eqlIgnoreCase(name, pair[0])) return pair[1];
    if (name.len >= 2 and std.ascii.toLower(name[0]) == 'f') {
        const n = std.fmt.parseInt(u8, name[1..], 10) catch 0;
        if (n >= 1 and n <= 12) return sdl.SDLK_F1 + @as(u32, n) - 1;
    }
    if (@hasDecl(sdl, "SDL_GetKeyFromName") and name.len < 48) {
        var buffer: [48]u8 = undefined;
        const code = sdl.SDL_GetKeyFromName(try std.fmt.bufPrintSentinel(&buffer, "{s}", .{name}, 0));
        if (code != 0 and slot(code) != null) return code;
    }
    return error.UnknownInputKey;
}

fn slot(code: u32) ?usize {
    if (code < 128) return code;
    if (code >= 0x40000000 and code < 0x40000200) return 128 + code - 0x40000000;
    return null;
}

fn parseStep(raw: Text) !Step {
    const i = std.mem.indexOfScalar(u8, raw, ':') orelse return error.InvalidInputScript;
    const seconds = std.fmt.parseFloat(f64, raw[0..i]) catch return error.InvalidInputScript;
    if (!(seconds >= 0 and seconds <= 86400)) return error.InvalidInputScript;
    const ev = std.mem.trim(u8, raw[i + 1 ..], " \t");
    if (ev.len == 0) return error.InvalidInputScript;
    var step = Step{ .ns = @intFromFloat(@round(seconds * std.time.ns_per_s)), .action = .quit };
    if (std.mem.eql(u8, ev, "quit")) return step;
    if (std.mem.eql(u8, ev, "mark")) {
        step.action = .mark;
    } else if (std.mem.startsWith(u8, ev, "move=")) {
        step.action = .{ .move = try point(ev[5..]) };
    } else if (std.mem.startsWith(u8, ev, "to=")) {
        step.action = .{ .to = try point(ev[3..]) };
    } else if (std.mem.startsWith(u8, ev, "wheel=")) {
        step.action = .{ .wheel = try number(ev[6..]) };
    } else {
        if (ev.len > 1) step.edge = switch (ev[ev.len - 1]) {
            '+' => .press,
            '-' => .release,
            else => .tap,
        };
        const name = if (step.edge == .tap) ev else ev[0 .. ev.len - 1];
        step.action = if (std.ascii.eqlIgnoreCase(name, "lmb")) .{ .button = sdl.SDL_BUTTON_LEFT } else if (std.ascii.eqlIgnoreCase(name, "rmb")) .{ .button = sdl.SDL_BUTTON_RIGHT } else if (std.ascii.eqlIgnoreCase(name, "mmb")) .{ .button = sdl.SDL_BUTTON_MIDDLE } else .{ .key = try key(name) };
    }
    return step;
}

pub const Bot = struct {
    schedule: []const Step,
    index: usize = 0,
    elapsed: u64 = 0,
    last: ?u64 = null,
    release: bool = false,
    buttons: u32 = 0,
    keys: std.StaticBitSet(640) = .empty,
    cursor: ?Point = null,

    /// The caller owns the arena for the duration of the session.
    pub fn parse(arena: std.mem.Allocator, script: Text) !Bot {
        if (script.len == 0 or script.len > 65536) return error.InvalidInputScript;
        var it = std.mem.tokenizeScalar(u8, script, ';');
        var steps: std.ArrayList(Step) = .empty;
        while (it.next()) |part| {
            const step = try parseStep(std.mem.trim(u8, part, " \t"));
            if (steps.items.len != 0 and step.ns < steps.items[steps.items.len - 1].ns)
                return error.UnsortedInputScript;
            try steps.append(arena, step);
        }
        if (steps.items.len == 0) return error.InvalidInputScript;
        return .{ .schedule = steps.items };
    }

    pub fn tick(self: *Bot, now: u64, size: Point) void {
        if (self.last) |start| self.elapsed +|= now -| start;
        self.last = now;
        if (self.cursor == null) self.cursor = .{ size[0] / 2, size[1] / 2 };
    }

    pub fn held(self: *const Bot, code: u32) bool {
        return self.keys.isSet(slot(code) orelse return false);
    }

    pub fn modifiers(self: *const Bot) u16 {
        var flags: u16 = 0;
        if (self.held(sdl.SDLK_LSHIFT)) flags |= sdl.SDL_KMOD_SHIFT;
        if (self.held(sdl.SDLK_LCTRL)) flags |= sdl.SDL_KMOD_CTRL;
        if (self.held(sdl.SDLK_LALT)) flags |= sdl.SDL_KMOD_ALT;
        return flags;
    }

    /// Advance button state when the scene consumes the event. A tap's
    /// release is therefore processed after its press, including in a burst.
    pub fn poll(self: *Bot, ev: *sdl.SDL_Event) enum { empty, mark, event } {
        if (self.last == null or self.index == self.schedule.len) return .empty;
        const step = self.schedule[self.index];
        if (self.elapsed < step.ns) return .empty;
        const press = !self.release and step.edge != .release;
        self.release = press and step.edge == .tap and (step.action == .button or step.action == .key);
        if (!self.release) self.index += 1;
        ev.* = std.mem.zeroes(sdl.SDL_Event);
        switch (step.action) {
            .key => |code| {
                self.keys.setValue(slot(code).?, press);
                ev.type = if (press) sdl.SDL_EVENT_KEY_DOWN else sdl.SDL_EVENT_KEY_UP;
                ev.key.key = code;
            },
            .button => |button| {
                const mask = @as(u32, 1) << @intCast(button - 1);
                if (press) self.buttons |= mask else self.buttons &= ~mask;
                ev.type = if (press) sdl.SDL_EVENT_MOUSE_BUTTON_DOWN else sdl.SDL_EVENT_MOUSE_BUTTON_UP;
                ev.button.button = button;
                ev.button.x = self.cursor.?[0];
                ev.button.y = self.cursor.?[1];
            },
            .move, .to => |v| {
                const was = self.cursor.?;
                const pos = if (step.action == .move) Point{ was[0] + v[0], was[1] + v[1] } else v;
                self.cursor = pos;
                ev.type = sdl.SDL_EVENT_MOUSE_MOTION;
                ev.motion.x = pos[0];
                ev.motion.y = pos[1];
                ev.motion.xrel = pos[0] - was[0];
                ev.motion.yrel = pos[1] - was[1];
            },
            .wheel => |steps| {
                ev.type = sdl.SDL_EVENT_MOUSE_WHEEL;
                ev.wheel.y = steps;
            },
            .mark => return .mark,
            .quit => ev.type = sdl.SDL_EVENT_QUIT,
        }
        return .event;
    }
};

test "inputbot delivers held keys, modifiers, drags and one tap in schedule order" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    var bot = try Bot.parse(arena.allocator(), "0:W+;0:Shift+;0.25:move=20,-1;0.25:lmb+;0.25:to=14,32;0.5:lmb-;0.5:Shift-;0.5:W-;0.5:F3;1:mark;1:quit");
    var e: sdl.SDL_Event = undefined;
    const size = Point{ 800, 450 };
    try t.expect(bot.poll(&e) == .empty);
    bot.tick(0, size);
    try t.expect(bot.poll(&e) == .event and bot.held('w'));
    try t.expect(bot.poll(&e) == .event and bot.modifiers() & sdl.SDL_KMOD_SHIFT != 0);
    try t.expect(bot.poll(&e) == .empty);
    bot.tick(std.time.ns_per_s / 4, size);
    try t.expect(bot.poll(&e) == .event and e.motion.x == 420 and e.motion.y == 224);
    try t.expect(bot.poll(&e) == .event and bot.buttons == sdl.SDL_BUTTON_LMASK);
    try t.expect(bot.poll(&e) == .event and e.motion.xrel == -406);
    bot.last = null;
    bot.tick(10 * std.time.ns_per_s, size);
    try t.expect(bot.poll(&e) == .empty);
    bot.tick(11 * std.time.ns_per_s, size);
    try t.expect(bot.poll(&e) == .event and bot.buttons == 0);
    try t.expect(bot.poll(&e) == .event and bot.modifiers() == 0);
    try t.expect(bot.poll(&e) == .event and !bot.held('w'));
    try t.expect(bot.poll(&e) == .event and bot.held(sdl.SDLK_F3));
    try t.expect(bot.poll(&e) == .event and !bot.held(sdl.SDLK_F3));
    try t.expect(bot.poll(&e) == .mark);
    try t.expect(bot.poll(&e) == .event and e.type == sdl.SDL_EVENT_QUIT);
}

test "inputbot validates the entire schedule before the first press" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    for ([_]Text{ "", "nan:w", "-1:F5", "1:to=0,inf", "0:move=1", "2:" }) |bad|
        try t.expectError(error.InvalidInputScript, Bot.parse(arena.allocator(), bad));
    try t.expectError(error.UnsortedInputScript, Bot.parse(arena.allocator(), "1:W+;0:W-"));
}
