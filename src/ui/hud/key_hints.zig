//! Brief key hints. When the player takes a new role (an animal, on foot,
//! at the wheel, at the controls of the helicopter) a short card lists that
//! role's keys at the right edge, then slides away. Keys always come from
//! the player's bindings. One mechanic for every mode: a role is chosen from
//! the world's state, and a new role shows its card once. Holding the hints
//! key shows it again for as long as it is held (Matt, 2026-12-22).
const std = @import("std");
const bindings = @import("../bindings.zig");
const hud = @import("hud.zig");
const Canvas = hud.Canvas;
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const played = @import("../../game/player/played_animal.zig");
const flight = @import("../../game/player/played_flight.zig");
const lurker = @import("../../game/wildlife/lurker.zig");
const Text = []const u8;

pub const Role = enum { none, animal, stalker, flyer, lurker, livestock, egg, walk, reserve, mission, drive, fly };

/// How long a card stays, and how long it takes to slide in and out.
pub const shown: f32 = 8;
const slide_in: f32 = 0.25;
const slide_out: f32 = 0.45;

pub const State = struct {
    role: Role = .none,
    life: f32 = 0,
    /// How far the held key has brought the card in, 0 to 1.
    hold: f32 = 0,

    /// Shows the card of a role the player has just taken. The time only
    /// runs while the game is in view (`running`), so a card is not spent
    /// behind the menu. A mission on foot keeps to its own hints, so its
    /// card waits for the key.
    pub fn frame(self: *State, now: Role, seconds: f32, running: bool, held: bool) void {
        self.hold = if (now == .none or !running) 0 else if (held) @min(1, self.hold + seconds / slide_in) else @max(0, self.hold - seconds / slide_out);
        if (now != self.role) {
            self.role = now;
            self.life = if (now == .none or now == .mission) 0 else shown;
        } else if (running) self.life = @max(0, self.life - seconds);
    }

    /// How far the card has slid in, by its own time or the held key.
    pub fn reach(self: State) f32 {
        return @max(reveal(self.life), ease(self.hold));
    }
};

pub fn role(w: *const Simulation) Role {
    if (played.target(w)) |t| return switch (t) {
        .egg => .egg,
        .dinosaur => |h| if (lurker.ambusher(&w.population.?.herd, h.index)) .lurker else if (flight.isFlyer(w, h)) .flyer else if (played.canStalk(w)) .stalker else .animal,
        .stock => .livestock,
    };
    return switch (w.owner.mode) {
        .foot => if (w.scenario.mission()) .mission else if (w.isReserve()) .reserve else .walk,
        .drive => .drive,
        .fly => .fly,
        else => .none,
    };
}

/// `click`: the left mouse button does it first, the keys second.
const Row = struct { keys: []const bindings.Id, text: Text, click: bool = false };
fn one(comptime id: bindings.Id, comptime text: Text) Row {
    return .{ .keys = &.{id}, .text = text };
}
pub const move: []const bindings.Id = &.{ .forward, .left, .back, .right };

const stock_rows = [_]Row{
    // Matt (2026-12-20): left click is the attack, the key the second way.
    .{ .keys = &.{.bite}, .text = "Attack", .click = true },
    one(.inspect, "Inspect"),
    one(.eat, "Eat"),
    one(.sip, "Drink"),
    one(.use, "Call"),
    one(.run, "Run"),
    one(.view, "Change view"),
    one(.walk_mode, "Return to overview"),
};
// Livestock does not tire or sprint, and a mission leaves no time to sleep.
const mission_rows = stock_rows[0..6].* ++ [_]Row{one(.sprint, "Sprint (hold)")} ++ stock_rows[6 .. stock_rows.len - 1].*;
const dinosaur_rows = stock_rows[0..4].* ++ [_]Row{one(.sleep, "Sleep")} ++ stock_rows[4..6].* ++ [_]Row{one(.sprint, "Sprint (hold)")} ++ stock_rows[6..].*;
// One that flies, with the helicopter's keys (`player/played_flight.zig`).
const air = [_]Row{ one(.climb, "Take off or climb"), one(.descend, "Descend") };
// A hunter that creeps up on its prey (`dinosaurs/stalking.zig`).
const stalk = [_]Row{one(.sink, "Stalk or stand up")};
const stalker_rows = stalk ++ dinosaur_rows;
const stalker_mission_rows = stalk ++ mission_rows;
const flyer_stalk = [_]Row{one(.sink, "Stalk (on the ground)")};
const flyer_rows = air ++ flyer_stalk ++ dinosaur_rows;
const flyer_mission_rows = air ++ flyer_stalk ++ mission_rows;
// One that hunts from the water (`wildlife/lurker.zig`).
const lurker_rows = [_]Row{
    one(.sink, "Sink or rise"),
    .{ .keys = &.{.bite}, .text = "Lunge, bite or let go", .click = true },
    one(.eat, "Eat or fish"),
    one(.sip, "Drink"),
    one(.use, "Call"),
    one(.inspect, "Inspect"),
    one(.run, "Swim fast or run"),
    one(.sprint, "Sprint (hold)"),
    one(.sleep, "Sleep"),
    one(.view, "Change view"),
    one(.walk_mode, "Return to overview"),
};
// A click rocks the egg too.
const egg_rows = [_]Row{
    .{ .keys = move, .text = "Rock or hatch" },
    one(.view, "Change view"),
    one(.walk_mode, "Return to overview"),
};
const walk_rows = [_]Row{
    one(.use, "Use, talk or enter"),
    one(.drive, "Drive"),
    one(.run, "Run"),
    one(.jump, "Jump"),
    one(.crouch, "Crouch"),
    one(.view, "Change view"),
    one(.map, "Map"),
    one(.walk_mode, "Return to overview"),
};
const foot_rows = [_]Row{
    one(.use, "Use or pick up"),
    one(.reload, "Reload"),
    one(.run, "Run"),
    one(.jump, "Jump"),
    one(.crouch, "Crouch"),
    one(.prone, "Lie down"),
    one(.view, "Change view"),
    one(.map, "Map"),
};
const reserve_rows = [_]Row{
    one(.use, "Use or pick up"),
    one(.inventory, "Inventory"),
    one(.eat, "Eat"),
    one(.sip, "Drink"),
    one(.reload, "Reload"),
    one(.torch, "Torch"),
    one(.sleep, "Sleep"),
    one(.crouch, "Crouch"),
};
const drive_rows = [_]Row{
    .{ .keys = move, .text = "Drive" },
    one(.drive, "Vehicle's job"),
    one(.use, "Get out"),
    one(.view, "Change view"),
};
const fly_rows = [_]Row{
    .{ .keys = move, .text = "Fly" },
    one(.climb, "Climb"),
    one(.descend, "Descend"),
    one(.gun, "Gun"),
    one(.use, "Get out"),
};

/// A mission's animal has no park to go back to, so its card has no
/// leave key.
pub fn rows(r: Role, mission: bool) []const Row {
    return switch (r) {
        .none => &.{},
        .animal => if (mission) &mission_rows else &dinosaur_rows,
        .stalker => if (mission) &stalker_mission_rows else &stalker_rows,
        .flyer => if (mission) &flyer_mission_rows else &flyer_rows,
        .livestock => if (mission) stock_rows[0 .. stock_rows.len - 1] else &stock_rows,
        .lurker => if (mission) lurker_rows[0 .. lurker_rows.len - 1] else &lurker_rows,
        .egg => &egg_rows,
        .walk => &walk_rows,
        .reserve => &reserve_rows,
        .mission => &foot_rows,
        .drive => &drive_rows,
        .fly => &fly_rows,
    };
}

/// The keys of a row as the player has bound them. Four single letters,
/// such as the move keys, read as one word ("WASD").
pub fn keyText(set: *const bindings.Set, ids: []const bindings.Id, buf: []u8) Text {
    var out = std.Io.Writer.fixed(buf);
    var short = true;
    for (ids) |id| short = short and set.label(id).len == 1;
    for (ids, 0..) |id, i| {
        if (i != 0 and !short) out.writeAll(" ") catch break;
        out.writeAll(set.label(id)) catch break;
    }
    return out.buffered();
}

/// A row's keys, the left click first where the mouse does it.
pub fn rowKeys(set: *const bindings.Set, r: Row, buf: []u8) Text {
    if (!r.click) return keyText(set, r.keys, buf);
    var keys: [40]u8 = undefined;
    return std.fmt.bufPrint(buf, "Left click / {s}", .{keyText(set, r.keys, &keys)}) catch "Left click";
}

/// How far the card has slid in, 0 (out of sight) to 1.
pub fn reveal(life: f32) f32 {
    if (life <= 0) return 0;
    const in = std.math.clamp((shown - life) / slide_in, 0, 1);
    const out = std.math.clamp(life / slide_out, 0, 1);
    return ease(@min(in, out));
}

fn ease(t: f32) f32 {
    return t * t * (3 - 2 * t);
}

/// The card's last row names the key that brings it back.
const again = one(.hints, "Show these keys (hold)");

const paper = 0xf3e7cb;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const size: f32 = 13;
const row_h: f32 = 26;

pub fn draw(c: Canvas, w: *const Simulation) !void {
    const st = &c.ui.key_hints;
    const t = st.reach();
    if (t <= 0 or st.role != role(w)) return;
    var all: [20]Row = undefined;
    const own = rows(st.role, w.scenario.mission());
    if (own.len == 0) return;
    @memcpy(all[0..own.len], own);
    all[own.len] = again;
    const list = all[0 .. own.len + 1];
    const set = &c.ui.settings.shortcuts;
    var cap: f32 = 0;
    var label: f32 = 0;
    for (list) |r| {
        var buf: [48]u8 = undefined;
        cap = @max(cap, c.bodyWidth(rowKeys(set, r, &buf), size) + 14);
        label = @max(label, c.bodyWidth(r.text, size));
    }
    const width = @ceil(12 + cap + 10 + label + 14);
    const height = 12 + row_h * @as(f32, @floatFromInt(list.len)) - 4 + 8;
    const x = c.width - 12 - width * t + (1 - t) * 12;
    const y = @floor((c.height - height) / 2);
    try c.plate(x, y, width, height);
    for (list, 0..) |r, i| {
        var buf: [48]u8 = undefined;
        const keys = rowKeys(set, r, &buf);
        const top = y + 10 + row_h * @as(f32, @floatFromInt(i));
        try c.box(x + 12, top, cap, row_h - 6, 4, teal);
        try c.centered(x + 12, top + 3, cap, keys, size, paper);
        try c.text(x + 12 + cap + 10, top + 3, r.text, size, ink);
    }
}

test "a new role shows its card once and the time runs only in view" {
    const t = std.testing;
    var s = State{};
    s.frame(.animal, 0.1, true, false);
    try t.expectEqual(shown, s.life);
    s.frame(.animal, 1, false, false);
    try t.expectEqual(shown, s.life);
    s.frame(.animal, 3, true, false);
    try t.expectEqual(shown - 3, s.life);
    s.frame(.animal, 10, true, false);
    try t.expectEqual(0, s.life);
    try t.expectEqual(0, reveal(s.life));
    s.frame(.none, 0.1, true, false);
    s.frame(.walk, 0.1, true, false);
    try t.expectEqual(shown, s.life);
    try t.expect(reveal(shown - 1) == 1);
    try t.expect(reveal(shown) == 0 and reveal(0.1) < 1);
}

test "holding the hints key shows the card for as long as it is held" {
    const t = std.testing;
    var s = State{};
    s.frame(.animal, 0, true, false);
    s.frame(.animal, 20, true, false);
    try t.expectEqual(0, s.reach());
    for (0..200) |_| s.frame(.animal, 0.1, true, true);
    try t.expectEqual(1, s.reach());
    s.frame(.animal, slide_out / 2, true, false);
    try t.expect(s.reach() > 0 and s.reach() < 1);
    s.frame(.animal, slide_out, true, false);
    try t.expectEqual(0, s.reach());
    // A mission on foot shows its card only for the key, and a menu hides it.
    s.frame(.mission, 0.1, true, false);
    try t.expectEqual(0, s.reach());
    s.frame(.mission, 1, true, true);
    try t.expectEqual(1, s.reach());
    s.frame(.mission, 0.1, false, true);
    try t.expectEqual(0, s.reach());
}

test "hints read the player's keys and join single letters" {
    const t = std.testing;
    var set = bindings.Set{};
    var buf: [48]u8 = undefined;
    try t.expectEqualStrings("WASD", keyText(&set, move, &buf));
    try t.expectEqualStrings("G", keyText(&set, &.{.bite}, &buf));
    try t.expectEqualStrings("Left click / G", rowKeys(&set, rows(.animal, false)[0], &buf));
    try set.bind(.bite, 'k');
    try t.expectEqualStrings("K", keyText(&set, &.{.bite}, &buf));
    try set.bind(.forward, ' ');
    try t.expectEqualStrings("Space A S D", keyText(&set, move, &buf));
    // Every role's rows name a key the player can press.
    for (std.enums.values(Role)) |r| for ([_]bool{ false, true }) |m| for (rows(r, m)) |row| {
        try t.expect(row.text.len > 0 and std.mem.indexOfScalar(u8, row.text, ';') == null);
        try t.expect(keyText(&bindings.Set{}, row.keys, &buf).len > 0);
    };
}

test "the card slides in at the right edge and stays clear of the left plates" {
    const t = std.testing;
    var w = Simulation{ .allocator = t.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
    w.owner.mode = .foot;
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 };
    try draw(c, &w);
    try t.expectEqual(0, mesh.vertices.items.len);
    ui.key_hints.frame(role(&w), 0, true, false);
    ui.key_hints.frame(role(&w), 1, true, false);
    try draw(c, &w);
    try t.expect(mesh.vertices.items.len > 0);
    for (mesh.vertices.items) |v| try t.expect(v.pos[0] > 0.3 and v.pos[0] <= 1.001);
    // A different role than the card's draws nothing.
    mesh.clear();
    w.owner.mode = .drive;
    try draw(c, &w);
    try t.expectEqual(0, mesh.vertices.items.len);
}

test "key hints: every key on a played animal's card works while playing it" {
    const keys = bindings.Set{};
    for ([_][]const Row{ &dinosaur_rows, &mission_rows, &stalker_rows, &stock_rows, &lurker_rows, &.{again} }) |list| for (list) |row| for (row.keys) |id| {
        const code = keys.entries[@backingInt(id)][0];
        try std.testing.expectEqual(code, keys.codeFor(.animal, code, false));
    };
}
