//! The player's inventory opens beside the world. Slot changes are local
//! UI state. All actions that change the island go through the command log.
const std = @import("std");
const sdl = @import("sdl");
const park = @import("park");
const hud = @import("hud.zig");
const geo = @import("mesh.zig");
const Sim = @import("../simulation.zig").Simulation;
const play = @import("../survival.zig");
const camp = @import("../camp.zig");
const forage = @import("../forage.zig");
const contact = @import("../interaction.zig");
const station = @import("survival_outpost.zig");
const inventory = @import("camp_inventory.zig");
const dev = @import("development.zig");
const Canvas = hud.Canvas;
const Text = []const u8;
const print = std.fmt.bufPrint;
const f = dev.f;
const dark = 0x202c26;
const warm = 0xffffec;
const gold = 0xf4c764;
const sage = 0xbdd7cc;
const orange = 0xf49069;

pub const Tool = enum { rifle, timber, spear, darts, build };
pub const Ui = struct {
    held: Tool = .rifle,
    aiming: bool = false,
    fx: @import("aim_fx.zig").State = .{},
    previous: Tool = .timber,
    build: play.Build = .fence,
    locker: bool = false,
    scroll: f32 = 0,
};
pub const Action = union(enum) {
    inventory,
    locker,
    close,
    equip: Tool,
    select: play.Build,
    command: play.Action,
    stack: play.Transfer,
    store_all,
    take_all,
};

fn choose(ui: *hud.Ui, tool: Tool) void {
    const q = &ui.survival;
    q.scroll = 0;
    q.aiming = false;
    if (q.held != tool) {
        q.previous = q.held;
        q.held = tool;
    }
    ui.panel = .none;
}

pub fn click(ui: *hud.Ui, s: *Sim, action: Action) !?play.Action {
    if (!s.isReserve() or !s.owner.active()) return null;
    switch (action) {
        .inventory => {
            ui.survival.locker = false;
            ui.panel = if (ui.panel == .inventory) .none else .inventory;
            ui.scroll = 0;
        },
        .locker => {
            if (camp.locker(s) == null) return error.EnterCabin;
            ui.panel = .inventory;
            ui.survival.locker = !ui.survival.locker;
        },
        .close => ui.panel = .none,
        .stack => |stack| return switch (stack.item) {
            .cooked => .eat,
            .raw => .eat_raw,
            else => null,
        },
        .store_all, .take_all => {
            const lot = camp.locker(s) orelse return error.EnterCabin;
            const into = action == .store_all;
            const transfers = @import("../camp_supplies.zig").bulk(s.survival.life.pack, camp.contents(s, lot), into);
            var moved: u32 = 0;
            for (transfers) |t| {
                if (t.count == 0) continue;
                // Preserve ordinary command validation and replay order.
                try s.submit(.{ .survival = if (into) .{ .stash = t } else .{ .take = t } });
                moved += t.count;
            }
            if (moved == 0) {
                const stored = camp.contents(s, lot);
                if (!into and (stored.wood > 0 or stored.meat() > 0)) return error.PackFull;
                return error.NothingToTransfer;
            }
            ui.message(if (into) "Stored in the locker." else "Taken from the locker.");
        },
        .equip => |tool| {
            if (tool == .spear and s.survival.gear.spear != .carried) return error.NeedSpear;
            choose(ui, tool);
            return chamber(ui, s);
        },
        .select => |kind| {
            ui.survival.build = kind;
            choose(ui, .build);
        },
        .command => |command| {
            if (command == .rest or command == .wake or command == .respawn) ui.panel = .none;
            return command;
        },
    }
    return null;
}

/// A right click cannot accidentally consume food or select a tool.
/// In the pack the quantity is the visible stack, including a partial one.
pub fn rightClick(ui: *const hud.Ui, s: *const Sim, a: Action) ?play.Action {
    if (ui.panel != .inventory or camp.locker(s) == null) return null;
    const stack = @import("../camp_supplies.zig").stack;
    return switch (a) {
        .stack => |t| .{ .stash = t },
        .command => |cmd| switch (cmd) {
            .take => |t| .{ .take = .{ .item = t.item, .count = stack(t.item) } },
            .stash => |t| .{ .stash = .{ .item = t.item, .count = stack(t.item) } },
            else => null,
        },
        else => null,
    };
}

/// Selecting the other ammunition starts the same chamber cycle for
/// number keys, wheel, inventory, clicks and the last-tool shortcut.
pub fn chamber(ui: *const hud.Ui, s: *const Sim) ?play.Action {
    const tool = ui.survival.held;
    if (s.scenario.darts() == 0 or (tool != .rifle and tool != .darts)) return null;
    const dart = tool == .darts;
    return if (dart == s.survival.gear.dart_mode) null else .{ .chamber = dart };
}

pub fn problem(err: anyerror) Text {
    return switch (err) {
        error.MoreWoodRequired => "Gather more wood from a tree.",
        error.MoreFiberRequired => "Gather more fiber from trees.",
        error.SpearAlreadyMade => "You already have a spear.",
        error.NeedSpear => "Recover your spear or make one in the inventory.",
        error.NoDarts => "You have used all four darts.",
        error.NoSpareRounds => "Search the supply crates at abandoned buildings.",
        error.GearBusy => "Wait for the current action to finish.",
        error.AlreadyLoaded => "Your rifle is already full.",
        error.NeedTwoFiber => "You need two fiber to make a bandage.",
        error.FenceAlreadyHere => "A fence is here already. You can fit a gate.",
        error.GateAlreadyExists => "There is already a gate here.",
        error.FenceThroughBuilding => "A fence cannot run through a building.",
        error.FenceAcrossPath => "Choose an edge clear of the path.",
        error.BlockedGate, error.FenceOnBridge => "Both sides need to be on open, dry ground.",
        error.BuildingSiteTooSteep => "Choose more level ground.",
        error.CampSiteBlocked, error.BuildingSiteBlocked, error.InvalidBuildingSite, error.TerrainLocked => "Choose a clear spot on dry, level ground.",
        error.FindDryGround => "Come ashore first.",
        error.FindFreshWater => "Find fresh water at a pond or stream.",
        error.CanteenEmpty => "Refill your canteen at a pond or stream.",
        error.NotThirsty => "You have had enough to drink.",
        error.NoFood => "Your pack is out of food.",
        error.NoMaterialNearby => "Face a tree, fence or camp building.",
        error.BuildingInUse => "Someone is still using this building.",
        error.EnterCabin => "Go inside the cabin to use its locker.",
        error.EmptyLockerFirst => "Empty the cabin locker first.",
        error.NoTransfer, error.NothingToTransfer => "There is nothing left to move.",
        error.PackFull, error.OverloadedPack => "Make room in your pack first.",
        error.NoInjury => "You have no injuries that need a bandage.",
        error.NoNotesFound => "Search the abandoned buildings for notes.",
        error.NotTired => "You are not tired enough to sleep.",
        error.HunterNearby => "Find shelter before sleeping. A predator is near.",
        error.RespawnFirst => "Choose where to wake up first.",
        error.WakeFirst => "Wake up first.",
        error.NothingNearby => "Move closer to use it.",
        else => @errorName(err),
    };
}

// Match Player.target. Nearby supplies, meat and fire come before a
// doorway, while a thirsty player's seawater hint must never block entry.
fn priority(s: *const Sim) bool {
    return switch (forage.target(s)) {
        .pack, .spear, .cook, .fuel, .collect, .cut, .outpost => true,
        else => false,
    };
}

pub fn handles(ui: *const hud.Ui, s: *const Sim, code: u32) bool {
    if (!s.isReserve() or !s.owner.active()) return false;
    if (s.owner.dead) return code == sdl.SDLK_F or code == sdl.SDLK_RETURN;
    if (s.survival.life.asleep) return code == sdl.SDLK_B or code == sdl.SDLK_F or code == sdl.SDLK_Z;
    return switch (code) {
        sdl.SDLK_ESCAPE => ui.panel == .inventory,
        sdl.SDLK_J => s.survival.outpost.count > 0 and ui.panel == .none,
        sdl.SDLK_E, sdl.SDLK_I => s.owner.mode == .foot or s.owner.mode == .deck or s.owner.mode == .room,
        sdl.SDLK_X, sdl.SDLK_T, sdl.SDLK_B, sdl.SDLK_H, sdl.SDLK_L => true,
        sdl.SDLK_Q, sdl.SDLK_1, sdl.SDLK_2 => s.owner.exposed() or play.gear.lookout(s),
        sdl.SDLK_R => ui.survival.held == .rifle and (s.owner.mode == .foot or play.gear.lookout(s)),
        sdl.SDLK_3 => s.owner.exposed() and (ui.panel == .inventory or s.survival.gear.spear == .carried),
        sdl.SDLK_4 => s.owner.exposed() and (ui.panel == .inventory or s.scenario.darts() != 0),
        sdl.SDLK_5, sdl.SDLK_6, sdl.SDLK_7, sdl.SDLK_8 => ui.panel == .inventory and s.owner.exposed(),
        sdl.SDLK_F => ui.panel == .none and s.owner.mode == .foot and (priority(s) or contact.target(s) == null) and play.actionAt(s) != null,
        else => false,
    };
}

pub fn key(ui: *hud.Ui, s: *Sim, code: u32) !?play.Action {
    if (!handles(ui, s, code)) return null;
    if (s.owner.dead) return if (s.progress.mode == .mission) null else .respawn;
    if (s.survival.life.asleep) return .wake;
    return switch (code) {
        sdl.SDLK_ESCAPE => click(ui, s, .close),
        sdl.SDLK_E, sdl.SDLK_I => click(ui, s, .inventory),
        sdl.SDLK_J => .notes,
        sdl.SDLK_T => .sip,
        sdl.SDLK_H => .bandage,
        sdl.SDLK_X => .eat,
        sdl.SDLK_L => .light,
        sdl.SDLK_B => click(ui, s, .{ .command = .rest }),
        sdl.SDLK_Q => click(ui, s, .{ .equip = ui.survival.previous }),
        sdl.SDLK_1 => click(ui, s, .{ .equip = .rifle }),
        sdl.SDLK_2 => click(ui, s, .{ .equip = .timber }),
        sdl.SDLK_R => .reload,
        sdl.SDLK_3 => if (ui.panel == .inventory) click(ui, s, .{ .select = .fence }) else click(ui, s, .{ .equip = .spear }),
        sdl.SDLK_4 => if (ui.panel == .inventory) click(ui, s, .{ .select = .gate }) else click(ui, s, .{ .equip = .darts }),
        sdl.SDLK_5, sdl.SDLK_6, sdl.SDLK_7, sdl.SDLK_8 => click(ui, s, .{ .select = @fromBackingInt(@intCast(code - sdl.SDLK_3)) }),
        sdl.SDLK_F => play.actionAt(s),
        else => null,
    };
}

fn inHand(ui: *const hud.Ui, s: *const Sim) bool {
    return s.isReserve() and !s.scenario.playingAnimal() and !s.scenario.locked() and ui.panel == .none and (s.owner.exposed() or play.gear.lookout(s)) and !s.survival.life.asleep;
}

const Belt = struct {
    items: [4]Tool = .{ .rifle, .timber, .spear, .darts },
    len: usize = 2,
};
fn belt(s: *const Sim) Belt {
    var list = Belt{};
    if (s.survival.gear.spear == .carried) list.len += 1;
    if (s.scenario.darts() != 0) {
        list.items[list.len] = .darts;
        list.len += 1;
    }
    return list;
}

/// The pack is the only place to pick a project. Scrolling down from a
/// project selects the first tool. Scrolling up selects the last one.
/// Accumulate fractional trackpad input so a small motion is one choice.
pub fn wheel(ui: *hud.Ui, s: *const Sim, y: f32) bool {
    if (!inHand(ui, s)) return false;
    const q = &ui.survival;
    // Iron sights consume wheel input without changing the held tool.
    if (q.aiming) return true;
    const total = q.scroll + std.math.clamp(y, -16, 16);
    const steps = @trunc(total);
    var n = @abs(steps);
    const list = belt(s);
    while (n >= 1) : (n -= 1) {
        const items = list.items[0..list.len];
        const pos = std.mem.indexOfScalar(Tool, items, q.held);
        const index = if (steps < 0) ((pos orelse (items.len - 1)) + 1) % items.len else ((pos orelse 0) + items.len - 1) % items.len;
        choose(ui, items[index]);
    }
    q.scroll = total - steps;
    return true;
}

pub fn use(ui: *hud.Ui, s: *const Sim, right: bool) ?play.Action {
    if (!inHand(ui, s) or (s.owner.mode != .foot and !play.gear.lookout(s)) or s.owner.swimming) return null;
    const q = &ui.survival;
    if (right and (q.held == .rifle or q.held == .darts)) {
        q.aiming = true;
        return null;
    }
    return switch (q.held) {
        .rifle => .{ .fire = q.aiming and q.fx.raised > 0.85 },
        .darts => .{ .dart = q.aiming and q.fx.raised > 0.85 },
        .timber => if (right) null else .harvest,
        .spear => if (right) .throw_spear else .thrust,
        .build => if (right) .{ .build = q.build } else null,
    };
}

pub fn ready(ui: *hud.Ui, s: *const Sim) bool {
    const q = &ui.survival;
    if (s.survival.gear.spear != .carried) {
        if (q.held == .spear) q.held = if (q.previous == .spear) .timber else q.previous;
        if (q.previous == .spear) q.previous = if (q.held == .timber) .rifle else .timber;
    }
    if (s.scenario.darts() == 0) {
        if (q.held == .darts) q.held = .rifle;
        if (q.previous == .darts) q.previous = .timber;
    } else if (q.held == .rifle or q.held == .darts) {
        q.held = if (s.survival.gear.dart_mode) .darts else .rifle;
    }
    if (!inHand(ui, s) or (q.held != .rifle and q.held != .darts) or s.owner.swimming or (s.owner.mode != .foot and !play.gear.lookout(s))) q.aiming = false;
    return q.aiming and s.survival.gear.reload == 0;
}

pub fn frame(ui: *hud.Ui, s: *const Sim, seconds: f32) void {
    const q = &ui.survival;
    q.fx.step(seconds, q.aiming and s.survival.gear.reload == 0);
}

pub fn sight(ui: *hud.Ui, s: *const Sim, orbit: *@import("camera.zig").Orbit) void {
    const fx = &ui.survival.fx;
    if (s.owner.mode == .fly) {
        fx.helicopter(s);
    } else if (s.isReserve() and !s.scenario.playingAnimal() and (s.owner.mode == .foot or play.gear.lookout(s))) {
        fx.sight(orbit);
    }
}

pub fn notify(ui: *hud.Ui, s: *const Sim, e: @import("../events.zig").Event) void {
    if (!s.isReserve()) return;
    ui.survival.fx.onEvent(s, e);
    if (s.scenario.playingAnimal() or e.kind != .survival_action) return;
    const eq = std.mem.eql;
    const head = eq(u8, e.detail, "game_head");
    const down = head or eq(u8, e.detail, "game_down");
    const darted = eq(u8, e.detail, "darted");
    var note: [160]u8 = undefined;
    if (e.subject) |h| {
        if ((!down and !darted) or h.kind != .dinosaur or !s.population.?.registry.contains(h)) return;
        const animal = &s.population.?.herd.plans[h.index].wild;
        const data = s.catalog.?.data();
        if (animal.species >= data.species.len) return;
        const name = if (animal.name_len != 0) animal.label() else data.species[animal.species].name;
        ui.message(print(&note, "{s} {s}{s}.", .{ if (darted) @as(Text, "Darted") else "Killed", name, if (head) @as(Text, " with a head shot") else "" }) catch return);
    } else if (down or eq(u8, e.detail, "shot_ground")) {
        const stock: Text = switch (e.value) {
            park.spatial.GOAT => "goat",
            park.spatial.PIG => "pig",
            else => return,
        };
        ui.message(print(&note, "{s} {s}.", .{ if (down) @as(Text, "Killed the") else "The dart hit a", stock }) catch return);
    }
}

fn feedback(c: Canvas, s: *const Sim) !void {
    const q = &c.ui.survival;
    const x = c.width * 0.5;
    const y = c.height * 0.5;
    try q.fx.contact.draw(c, x, y, false);
    try @import("hit_marker.zig").bite(c, @floatCast(s.owner.yaw - q.fx.source), q.fx.danger);
    const g = &s.survival.gear;
    if (!q.aiming or q.fx.raised <= 0.85 or g.reload > 0) return;
    var buf: [64]u8 = undefined;
    const label: Text = if (g.gasp > 0) "Catching your breath" else if (play.gear.holding(g)) "Holding your breath" else try print(&buf, "Hold {s} to steady", .{c.ui.settings.label(.breath)});
    const yy = @min(c.height - 208, y + c.height * 0.22);
    try c.box(x - 81, yy, 162, 28, 5, dark);
    try c.centered(x - 79, yy + 3, 158, label, 10, warm);
    try c.rect(x - 60, yy + 19, 120, 4, 0x101910);
    if (g.lungs > 0) try c.rect(x - 60, yy + 19, 120 * f(g.lungs) / 225, 4, if (g.gasp > 0) orange else sage);
}

pub fn applied(ui: *hud.Ui, s: *const Sim, action: play.Action) void {
    switch (action) {
        .make_spear => choose(ui, .spear),
        .use => {
            const stream = &s.events;
            if (stream.len == 0) return;
            const event = stream.rows[(stream.head + stream.len - 1) % stream.rows.len];
            if (std.mem.eql(u8, event.detail, "spear")) {
                choose(ui, .spear);
                ui.message("Spear recovered.");
            } else station.feedback(ui, s);
        },
        .throw_spear => _ = ready(ui, s),
        .respawn, .wake => ui.panel = .none,
        else => {},
    }
}

pub fn world(mesh: *geo.Mesh, models: ?*@import("models.zig").Library, ui: *const hud.Ui, s: *const Sim, orbit: @import("camera.zig").Orbit) !void {
    if (!s.isReserve() or s.population == null) return;
    try @import("camp_world.zig").draw(mesh, models, ui, s);
    try @import("camp_gear.zig").draw(mesh, models, ui, s, orbit);
}

fn warningRow(c: Canvas, edge: *f32, text: Text, rgb: u32) !void {
    const w = @min(240, 20 + @import("font.zig").measure(text, 11, .sans));
    edge.* -= 26;
    try c.box(12, edge.*, w, 22, 4, dark);
    try c.centered(14, edge.* + 5, w - 4, text, 11, rgb);
}

// Show each active condition independently. A bleeding owner may also have
// a sprain to bind, or need shelter before the night turns cold.
fn conditions(c: Canvas, s: *const Sim, top: f32) !void {
    const l = &s.survival.life;
    const bandage_key = c.ui.settings.label(.bandage);
    var buf: [90]u8 = undefined;
    var edge = top;
    if (l.torch) try warningRow(c, &edge, "Torch on", gold);
    if (s.owner.energy < 0.15) try warningRow(c, &edge, "Weary", sage);
    if (l.cold >= 1.0) {
        try warningRow(c, &edge, "Chilled through. Find a fire.", 0x99d9ff);
    } else if (l.cold > 0.35) {
        try warningRow(c, &edge, "Cold and wet", 0xb3e0ff);
    } else if (l.wet > 0.3) try warningRow(c, &edge, "Wet", 0xbfd9f2);
    if (l.sick > 0) try warningRow(c, &edge, "Sick", 0xbfe673);
    if (l.sprain > 0) try warningRow(c, &edge, if (l.bound) "Sprained leg, bound" else try print(&buf, "Sprained leg. Press {s} to bind it.", .{bandage_key}), 0xffbf73);
    if (l.bleed > 0) try warningRow(c, &edge, try print(&buf, "Bleeding. Press {s} to bandage.", .{bandage_key}), 0xff7366);
}

fn reachColor(meters: f64) u32 {
    const risk = std.math.clamp((meters - 10) / 40, 0, 1);
    const red: u32 = @intFromFloat(@round(255 * (0.55 + 0.45 * risk)));
    const green: u32 = @intFromFloat(@round(255 * (0.9 - 0.4 * risk)));
    const blue: u32 = @intFromFloat(@round(255 * (0.5 - 0.15 * risk)));
    return (red << 16) | (green << 8) | blue;
}

pub fn status(c: Canvas, s: *const Sim) !void {
    const p = &s.owner;
    const l = &s.survival.life;
    const labels = [_]Text{ "Health", "Food", "Water", "Rest" };
    const colors = [_]u32{ 0xe45644, 0xf09e42, 0x53c7e8, 0xbb9ae8 };
    const values = [_]f64{ p.health, 1 - p.hunger, 1 - p.thirst, p.energy };
    const y = c.height - 130;
    try c.box(12, y, 240, 118, 4, dark);
    const motion: Text = if (p.dead) "Fallen" else if (l.asleep) "Asleep" else if (p.mode == .drive) "Driving" else if (p.mode == .room) "Indoors" else if (p.mode == .deck) "Lookout" else if (p.swimming) "Swimming" else if (p.stance == .prone) "Prone" else if (p.stance == .crouch) "Crouching" else if (p.speed < 0.05) "Standing" else if (p.running) "Running" else "Walking";
    if (p.exposed() and !l.asleep) {
        const reach = @import("../hunting_owner.zig").seenFrom(s);
        var distance: [30]u8 = undefined;
        const label = @import("preferences.zig").steppedDistance(&distance, reach, c.ui.settings.dist_unit, 1);
        var line: [80]u8 = undefined;
        try c.text(22, y + 10, try print(&line, "{s}, visible from {s}", .{ motion, label }), 11, reachColor(reach));
    } else try c.text(22, y + 10, motion, 11, gold);
    if (!p.dead) try conditions(c, s, y);
    var buf: [28]u8 = undefined;
    for (labels, values, colors, 0..) |label, value, color, i| {
        const yy = y + 34 + f(i) * 21;
        const v: f32 = @floatCast(std.math.clamp(value, 0, 1));
        try c.text(22, yy, label, 9.5, warm);
        try c.rect(76, yy + 1, 130, 10, 0x101910);
        if (v > 0) try c.rect(76, yy + 1, 130 * v, 10, color);
        try c.centered(210, yy, 32, try print(&buf, "{d:.0}", .{v * 100}), 9.5, if (v < 0.16) orange else sage);
    }
}

fn ribbon(c: Canvas, y: f32, text: Text, color: u32) !void {
    const width = @min(c.width - 520, 18 + @import("font.zig").measure(text, 9.75, .sans));
    const x = (c.width - width) / 2;
    try c.box(x, y, width, 21, 3, dark);
    try c.centered(x, y + 4, width, text, 9.75, color);
}

pub fn tools(c: Canvas, s: *const Sim) !void {
    try feedback(c, s);
    const control = &c.ui.survival;
    const l = &s.survival.life;
    const bag = &l.pack;
    var buf: [240]u8 = undefined;
    const keys = &c.ui.settings;
    const top = c.height - 66;
    if (s.owner.mode == .drive) {
        const speed = @abs(s.owner.velocity) * 3.6;
        var getout: [48]u8 = undefined;
        const action: Text = if (speed < 2.16) keys.useHint(&getout, "F   Get out") else "Stop to get out";
        try ribbon(c, c.height - 64, try print(&buf, "Old station truck    •    {d:.0} km/h", .{speed}), gold);
        return ribbon(c, c.height - 40, try print(&buf, "{s} {s}   Drive     {s} {s}   Turn     {s}", .{ keys.label(.forward), keys.label(.back), keys.label(.left), keys.label(.right), action }), warm);
    }
    const platform = play.gear.lookout(s);
    if (s.owner.mode == .foot or platform) {
        const g = &s.survival.gear;
        const list = belt(s);
        const titles = [_]Text{ "Rifle", "Axe", "Spear", "Darts" };
        for (list.items[0..list.len], 0..) |tool, i| {
            const title = titles[@backingInt(tool)];
            const x = c.width * 0.5 - 42 * f(list.len) + 3 + 84 * f(i);
            const active = control.held == tool;
            const hot = c.area(x, top, 78, 54, .{ .survival = .{ .equip = tool } });
            try c.box(x, top, 78, 54, 4, if (active or hot) gold else 0x75887c);
            const pad: f32 = if (active or hot) 2 else 1;
            try c.box(x + pad, top + pad, 78 - 2 * pad, 54 - 2 * pad, 3, dark);
            const slots = [_]@import("bindings.zig").Id{ .slot_1, .slot_2, .slot_3, .slot_4 };
            try c.text(x + 5, top + 4, keys.label(slots[@backingInt(tool)]), 8.75, gold);
            try c.centered(x, top + 16, 78, title, 10.5, warm);
            const caption: Text = switch (tool) {
                .rifle => if (g.reload > 0) "Reloading" else if (g.cycle > 0) "Cycling" else try print(&buf, "{d} / {d}", .{ g.loaded, g.spare }),
                .timber => "Gather",
                .spear => "Throw",
                .darts => if (g.dart_cycle > 0) "Reloading" else try print(&buf, "{d} left", .{s.scenario.attempts}),
                .build => unreachable,
            };
            try c.centered(x, top + 35, 78, caption, 9.25, if (tool == .rifle and g.loaded == 0) orange else sage);
        }
    }
    const low = if (s.owner.mode == .foot or platform) top - 25 else c.height - 39;
    try ribbon(c, low, try print(&buf, "{s}  Drink {d}/4    Wood {d}/40    {s}  Bandage {d}    {s}  Inventory    {s}  Use", .{ keys.label(.sip), l.water, bag.wood, keys.label(.bandage), bag.bandage, keys.label(.inventory), keys.label(.use) }), sage);
    if (s.scenario.mission()) {
        try ribbon(c, low - 22, try print(&buf, "{s}  Eat    {s}  View    {s}  Torch    {s}  Last tool", .{ keys.label(.eat), keys.label(.view), keys.label(.torch), keys.label(.swap) }), warm);
    } else try ribbon(c, low - 22, try print(&buf, "{s}  Eat {d} cooked, {d} raw    Fiber {d}/20    {s}  Rest    {s}  Torch", .{ keys.label(.eat), bag.cooked, bag.raw, bag.fiber, keys.label(.sleep), keys.label(.torch) }), warm);
    if (l.hunter != 0 and s.owner.exposed()) {
        const b = &s.population.?.herd;
        for (b.kernel.d_live, 0..) |v, i| {
            if (v == 0 or b.kernel.dinoRow(i).number != @as(f64, @floatFromInt(l.hunter))) continue;
            const circling = @import("../hunting_owner.zig").circling(s, i);
            const animal = &b.plans[i].wild;
            const name = if (animal.name_len != 0) animal.label() else s.catalog.?.data().species[animal.species].name;
            const warning = if (circling) "Raptors circle the fire. Keep it burning." else try print(&buf, "{s} is hunting you!", .{name});
            try ribbon(c, low - 84, warning, orange);
            break;
        }
    }
    if (platform) {
        try ribbon(c, low - 48, try print(&buf, "{s}  Rifle     Right mouse  Aim     {s}  Descend     {s}  Leave", .{ keys.label(.slot_1), keys.label(.back), keys.label(.use) }), warm);
    } else if (s.owner.mode == .deck) {
        try ribbon(c, low - 48, try print(&buf, "{s}  Climb    {s}  Descend    {s}  Leave", .{ keys.label(.forward), keys.label(.back), keys.label(.use) }), warm);
    } else if (s.owner.exposed()) {
        const hand: Text = switch (control.held) {
            .rifle => blk: {
                const prompt = forage.target(s).prompt();
                if (prompt.len != 0) break :blk prompt;
                if (s.owner.swimming) break :blk "";
                const gear = &s.survival.gear;
                if (gear.reload > 0) break :blk "Reloading";
                if (gear.cycle > 0) break :blk "Working the bolt";
                if (gear.loaded == 0 and gear.spare == 0) break :blk if (s.scenario.mission()) "Out of rounds. Make a spear in the inventory." else "Out of rounds. Search the outposts.";
                break :blk if (control.aiming) "Click to fire" else try print(&buf, "Hold right mouse to aim    {s}  Reload", .{keys.label(.reload)});
            },
            .darts => switch (s.scenario.phase) {
                .find => if (s.scenario.attempts == 0) "No darts left" else if (s.survival.gear.dart_cycle > 0) "Loading a dart" else try print(&buf, "Aim with right mouse    Click to dart {s}", .{s.scenario.strayName()}),
                .settling => try print(&buf, "{s} is settling", .{s.scenario.strayName()}),
                .waiting => try print(&buf, "Protect {s} until the rangers arrive", .{s.scenario.strayName()}),
            },
            .spear => "Click to thrust    Right-click to throw",
            .timber => if (camp.workLeft(s)) |n| try print(&buf, "Click to gather timber    {d} more", .{n}) else "Face a tree, fence or camp building",
            .build => blk: {
                const name = control.build.name();
                const site = camp.preview(s, control.build) orelse break :blk try print(&buf, "{s}    Find dry ground", .{name});
                camp.check(s, control.build, site) catch |err| switch (err) {
                    error.MoreWoodRequired => break :blk try print(&buf, "{s}    Needs {d} wood", .{ name, control.build.wood() }),
                    error.MoreFiberRequired => break :blk try print(&buf, "{s}    Needs {d} fiber", .{ name, control.build.fiber() }),
                    else => break :blk problem(err),
                };
                break :blk try print(&buf, "Right-click to build    {s}", .{name});
            },
        };
        var object_buf: [128]u8 = undefined;
        const hint = if (priority(s)) keys.useHint(&object_buf, forage.target(s).prompt()) else if (contact.target(s)) |obj| obj.promptKeys(&object_buf, keys.label(.use), keys.label(.drive)) else keys.useHint(&object_buf, hand);
        if (hint.len != 0) {
            const width = @min(c.width - 520, @import("font.zig").measure(hint, 11, .sans) + 25);
            const x = (c.width - width) / 2;
            try c.box(x, low - 61, width, 31, 7, dev.bone);
            try c.centered(x, low - 52, width, hint, 11, dev.ink);
        }
    }
}

fn map(c: Canvas, s: *Sim) !void {
    if (c.ui.map.cells == 0) return;
    const m = &park.world.get().map;
    const side: f32 = if (c.height < 660) 160 else 208;
    const x = c.width - side - 18;
    const y = c.height - side - 18;
    const p = &s.owner;
    const orbit = @import("camera.zig").Orbit{
        .distance = 0,
        .extent = @floatCast(@as(f64, @floatFromInt(m.n)) * m.cellSize()),
        .target = .{ @floatCast(p.x), @floatCast(p.y), @floatCast(p.z) },
        .yaw = @floatCast(p.yaw + std.math.pi),
    };
    try c.plate(x - 7, y - 7, side + 14, side + 14);
    try c.ui.map.draw(c, x, y, side, orbit, s);
    try station.mapMarks(c, s, x, y, side, orbit.extent);
}

fn direction(c: Canvas, s: *const Sim) !void {
    const width = @min(c.width - 552, 420);
    const x = std.math.clamp(c.width * 0.5 - width / 2, 364, c.width - 182 - width);
    const center = x + width / 2;
    const yaw: f32 = @floatCast(-s.owner.yaw);
    const pi = std.math.pi;
    const span: f32 = pi * 2 / 3.0;
    const bearing = if (yaw == 0) @as(f32, 0) else @mod(yaw, 2 * pi);
    try c.box(x, 10, width, 29, 4, dark);
    try c.rect(center - 1, 9, 2, 7, gold);
    for ([_]Text{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" }, 0..) |label, i| {
        const offset = @mod(f(i) * pi / 4 - bearing + pi, 2 * pi) - pi;
        if (@abs(offset) <= span * 0.48) try c.centered(center + offset * width / span - 14, 19, 28, label, 9.5, if (i % 2 == 0) gold else warm);
    }
    var buf: [88]u8 = undefined;
    const w = @import("../hunting_owner.zig").wind(s);
    const angle: f32 = @floatCast(std.math.atan2(-w.x, w.z));
    const rel = angle - yaw;
    const tracking = s.survival.outpost.count != 0 and c.ui.panel != .inventory;
    const x0 = center - if (tracking) @as(f32, 124) else 49;
    const y0: f32 = 53;
    const dx = @sin(rel);
    const dy = -@cos(rel);
    try c.box(x0 - 11, 41, 120, 24, 6, dark);
    try c.tri(.{ x0 + dx * 8, y0 + dy * 8 }, .{ x0 - dx * 5 - dy * 4, y0 - dy * 5 + dx * 4 }, .{ x0 - dx * 5 + dy * 4, y0 - dy * 5 - dx * 4 }, gold);
    try c.text(x0 + 12, y0 - 5, "Scent", 9.5, warm);
    try c.centered(x0 + 67, y0 - 5, 36, try print(&buf, "{d:.0}", .{bearing * (180.0 / pi)}), 9.5, gold);
    if (tracking) try station.bearing(c, s, center - 9);
    if (c.ui.panel == .inventory and c.height < 690) return;
    const p = &s.owner;
    if (s.survival.drop) |pack| {
        try c.centered(x, 70, width, try print(&buf, "Pack {d:.0} m", .{park.animals.hyp(pack.x - p.x, pack.z - p.z)}), 10, gold);
    } else if (camp.homePosition(s)) |q| {
        const distance = park.animals.hyp(q.x - p.x, q.z - p.z);
        try c.centered(x, 70, width, if (distance < 1) "Cabin entrance" else try print(&buf, "Cabin {d:.0} m", .{distance}), 10, gold);
    }
}

pub fn draw(c: Canvas, s: *Sim) !void {
    if (!s.isReserve() or !s.owner.active()) return;
    const l = &s.survival.life;
    try status(c, s);
    if (s.owner.mode != .room) try direction(c, s);
    if (c.ui.settings.minimap and c.ui.panel != .inventory) try map(c, s);
    if (s.owner.dead) {
        const box = (c.width - 392) / 2;
        const y = c.height * 0.5 - 74;
        try c.plate(box, y, 392, 148);
        var buf: [130]u8 = undefined;
        const cause: Text = switch (s.survival.records.last_cause) {
            .wildlife => "Taken by a carnivore",
            .blood_loss => "Lost too much blood",
            .thirst => "Died of thirst",
            .hunger => "Died of hunger",
            .sickness => "Died of sickness",
            .cold => "Died of exposure",
            .none => "Your journey ended",
        };
        try c.centered(box, y + 22, 392, cause, 16, dev.teal);
        try c.centered(box, y + 56, 392, try print(&buf, "Survived {d:.1} hours    •    {d} deaths", .{ @as(f64, @floatFromInt(s.survival.records.last_life)) / 450, s.survival.records.deaths }), 11, dev.ink);
        const g = &s.survival.gear;
        try c.centered(box, y + 74, 392, try print(&buf, "Game taken  {d}    •    Best  {d}    •    Hits  {d}/{d}", .{ g.current.total(), @max(g.current.total(), g.best), g.current.hits, g.current.shots }), 10, dev.teal);
        if (s.progress.mode != .mission) try c.button(box + 56, y + 93, 280, 35, try print(&buf, "{s}   {s}", .{ if (camp.homePosition(s) != null) @as(Text, "Wake at your cabin") else "Return to the map", c.ui.settings.label(.use) }), .{ .survival = .{ .command = .respawn } }, true);
    } else if (l.asleep) {
        var buf: [96]u8 = undefined;
        try ribbon(c, c.height - 56, try print(&buf, "Asleep    •    {s} to wake", .{c.ui.settings.label(.sleep)}), warm);
    } else if (c.ui.panel == .inventory) {
        try inventory.draw(c, s);
    } else {
        try tools(c, s);
        try station.draw(c, s);
        if (s.owner.first and c.ui.survival.fx.raised < 0.85 and s.survival.outpost.card == null) try c.box(c.width * 0.5 - 2, c.height * 0.5 - 2, 4, 4, 2, warm);
    }
}
