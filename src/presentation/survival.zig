//! The player's inventory opens beside the world. Slot changes are local
//! UI state. All actions that change the island go through the command log.
const std = @import("std");
const sdl = @import("sdl");
const park = @import("park");
const hud = @import("../ui/hud/hud.zig");
const geo = @import("rendering/mesh.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const play = @import("../game/survival/survival.zig");
const camp = @import("../game/survival/camp.zig");
const forage = @import("../game/wildlife/forage.zig");
const contact = @import("../game/player/interaction.zig");
const station = @import("survival_outpost.zig");
const inventory = @import("../ui/management/camp_inventory.zig");
const overlay = @import("../ui/hud/camp_hud.zig");
const dev = @import("../ui/management/development.zig");
const Canvas = hud.Canvas;
const Text = []const u8;
const print = std.fmt.bufPrint;
const f = dev.f;
const dark = overlay.back;
const warm = overlay.ink;
const gold = overlay.gold;
const sage = overlay.dim;
const orange = 0xff9973;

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
            const transfers = @import("../game/survival/camp_supplies.zig").bulk(s.survival.life.pack, camp.contents(s, lot), into);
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
    const stack = @import("../game/survival/camp_supplies.zig").stack;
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
        error.NoDarts => "No darts left. Switch to rifle rounds.",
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
        .rifle => if (s.survival.gear.loaded == 0 and s.survival.gear.spare > 0 and s.survival.gear.reload == 0)
            .reload
        else
            .{ .fire = q.fx.trigger(q.aiming) },
        .darts => .{ .dart = q.fx.trigger(q.aiming) },
        .timber => if (right or s.survival.gear.axe > 0) null else .harvest,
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

pub fn sight(ui: *hud.Ui, s: *const Sim, orbit: *@import("rendering/camera.zig").Orbit) void {
    const fx = &ui.survival.fx;
    if (s.owner.mode == .fly) {
        fx.helicopter(s);
    } else if (s.isReserve() and !s.scenario.playingAnimal() and (s.owner.mode == .foot or play.gear.lookout(s))) {
        fx.sight(orbit);
    }
}

pub fn notify(ui: *hud.Ui, s: *const Sim, e: @import("../game/simulation/events.zig").Event) void {
    if (!s.isReserve() and e.kind != .survival_hurt) return;
    ui.survival.fx.onEvent(s, e);
    if (s.scenario.playingAnimal() or e.kind != .survival_action) return;
    const eq = std.mem.eql;
    const head = eq(u8, e.detail, "game_head");
    const down = head or eq(u8, e.detail, "game_down");
    const darted = eq(u8, e.detail, "darted");
    var note: [160]u8 = undefined;
    if (eq(u8, e.detail, "stray_asleep"))
        return ui.message(print(&note, "{s} is asleep. Keep watch until the rangers arrive.", .{s.scenario.strayName()}) catch return);
    if (eq(u8, e.detail, "stray_awake"))
        return ui.message(print(&note, "{s} woke up. Use another dart.", .{s.scenario.strayName()}) catch return);
    if (e.subject) |h| {
        const hit = eq(u8, e.detail, "game_hit");
        if ((!down and !darted and !hit) or h.kind != .dinosaur or !s.population.?.registry.contains(h)) return;
        const animal = &s.population.?.herd.plans[h.index].wild;
        const data = s.catalog.?.data();
        if (animal.species >= data.species.len) return;
        const name = if (animal.name_len != 0) animal.label() else data.species[animal.species].name;
        ui.message(print(&note, "{s} {s}{s}.", .{ if (darted) @as(Text, "Darted") else if (hit) "Hit" else "Killed", name, if (head) @as(Text, " with a head shot") else "" }) catch return);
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
    try @import("../ui/hud/hit_marker.zig").bite(c, @floatCast(s.owner.yaw - q.fx.source), q.fx.danger);
    const g = &s.survival.gear;
    if (!q.aiming or q.fx.raised <= 0.85 or g.reload > 0) return;
    var buf: [64]u8 = undefined;
    const label: Text = if (g.gasp > 0) "Catching your breath" else if (play.gear.holding(g)) "Holding your breath" else try print(&buf, "Hold {s} to steady", .{c.ui.settings.label(.breath)});
    const yy = @min(c.height - 195, y + @min(c.width, c.height) * 0.27);
    try c.shade(x - 60, yy, 120, 5, 0, 0, 0.6);
    if (g.lungs > 0) try c.shade(x - 60, yy, 120 * f(g.lungs) / 225, 5, 0, if (g.gasp > 0) orange else 0xd9e6f2, 0.85);
    try overlay.label(c, x - 100, yy + 10, 200, label, 9.25, warm);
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

pub fn world(mesh: *geo.Mesh, models: ?*@import("models.zig").Library, ui: *const hud.Ui, s: *const Sim, orbit: @import("rendering/camera.zig").Orbit) !void {
    if (!s.isReserve() or s.population == null) return;
    try @import("camp_world.zig").draw(mesh, models, ui, s);
    try @import("../ui/management/camp_gear.zig").draw(mesh, models, ui, s, orbit);
}

fn warningRow(c: Canvas, edge: *f32, text: Text, rgb: u32) !void {
    const w = @min(240, 20 + c.bodyWidth(text, 10));
    edge.* -= 26;
    try overlay.plate(c, 12, edge.*, w, 22);
    try overlay.label(c, 14, edge.* + 5, w - 4, text, 10, rgb);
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
    const colors = [_]u32{ 0xdb4238, 0xeb9e38, 0x529ef5, 0xa885eb };
    const values = [_]f64{ p.health, 1 - p.hunger, 1 - p.thirst, p.energy };
    const y = c.height - 130;
    try overlay.plate(c, 12, y, 240, 118);
    const motion: Text = if (p.dead) "Fallen" else if (l.asleep) "Asleep" else if (p.mode == .drive) "Driving" else if (p.mode == .room) "Indoors" else if (p.mode == .deck) "Lookout" else if (p.swimming) "Swimming" else if (p.stance == .prone) "Prone" else if (p.stance == .crouch) "Crouching" else if (p.speed < 0.05) "Standing" else if (p.running) "Running" else "Walking";
    if (p.exposed() and !l.asleep) {
        const reach = @import("../game/dinosaurs/hunting_owner.zig").seenFrom(s);
        var distance: [30]u8 = undefined;
        const label = @import("../ui/management/preferences.zig").steppedDistance(&distance, reach, c.ui.settings.dist_unit, 1);
        var line: [80]u8 = undefined;
        try c.text(22, y + 10, try print(&line, "{s}, visible from {s}", .{ motion, label }), 10, reachColor(reach));
    } else try c.text(22, y + 10, motion, 10, sage);
    if (!p.dead) try conditions(c, s, y);
    var buf: [28]u8 = undefined;
    for (labels, values, colors, 0..) |label, value, color, i| {
        const yy = y + 32 + f(i) * 21;
        const v: f32 = @floatCast(std.math.clamp(value, 0, 1));
        try c.text(22, yy + 3, label, 10, if (v < 0.25) 0xffb399 else warm);
        try c.shade(76, yy + 4, 130, 10, 0, 0, 0.55);
        if (v > 0) {
            try c.rect(76, yy + 4, 130 * v, 10, color);
            if (v < 0.25) {
                const t: f32 = @floatCast((@as(f64, @floatFromInt(s.time.tick)) + s.time.alpha()) * @import("../integration/clock.zig").TICK);
                try c.shade(76, yy + 4, 130 * v, 10, 0, 0xffffff, 0.175 * (1 + @sin(t * 7)));
            }
            try c.shade(76, yy + 4, 130 * v, 3, 0, 0xffffff, 0.18);
        }
        try c.text(214, yy + 3, try print(&buf, "{d:.0}", .{v * 100}), 9.25, sage);
    }
}

fn ribbon(c: Canvas, y: f32, text: Text, color: u32) !void {
    const width = @min(c.width - 520, 18 + c.bodyWidth(text, 9.75));
    const x = (c.width - width) / 2;
    try overlay.plate(c, x, y, width, 21);
    try overlay.label(c, x, y + 5, width, text, 9.75, color);
}

pub fn tools(c: Canvas, s: *const Sim) !void {
    try feedback(c, s);
    const control = &c.ui.survival;
    const l = &s.survival.life;
    var buf: [240]u8 = undefined;
    const keys = &c.ui.settings;
    const top = c.height - 66;
    if (s.owner.mode == .drive) {
        const speed = @abs(s.owner.velocity) * 3.6;
        var getout: [48]u8 = undefined;
        const action: Text = if (speed < 2.16) keys.useHint(&getout, "F   Get out") else "Stop to get out";
        const p = &s.owner;
        const needs = try print(&buf, "Driving   |   Health {d:.0}%   Hunger {d:.0}%   Thirst {d:.0}%   Rest {d:.0}%", .{ p.health * 100, p.hunger * 100, p.thirst * 100, p.energy * 100 });
        const width = @min(c.width - 360, c.bodyWidth(needs, 10) + 28);
        const x = (c.width - width) / 2;
        try c.plate(x, c.height - 48, width, 34);
        try c.centered(x + 4, c.height - 37, width - 8, needs, 10, dev.ink);
        return ribbon(c, c.height - 74, try print(&buf, "Old station truck   {d:.0} km/h    {s}/{s} drive    {s}/{s} turn    {s}", .{ speed, keys.label(.forward), keys.label(.back), keys.label(.left), keys.label(.right), action }), warm);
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
            const slots = [_]@import("../ui/bindings.zig").Id{ .slot_1, .slot_2, .slot_3, .slot_4 };
            const caption: Text = switch (tool) {
                .rifle => try rounds(&buf, g),
                .timber => "Swing",
                .spear => "Thrust",
                .darts => if (active and s.scenario.attempts > 0 and (g.dart_cycle > 0 or g.reload > 0)) "Loading" else try print(&buf, "{d} left", .{s.scenario.attempts}),
                .build => unreachable,
            };
            const scarce = (tool == .rifle and g.loaded <= 1) or (tool == .darts and s.scenario.attempts <= 1);
            try overlay.slot(c, x, top, active or hot, keys.label(slots[@backingInt(tool)]), title, caption, scarce);
        }
    }
    const supply_top = try overlay.supplies(c, s, if (s.owner.mode == .foot or platform) top else c.height - 12);
    const low = supply_top - 8; // bottom of the interaction prompt
    if (l.hunter != 0 and s.owner.exposed()) {
        const b = &s.population.?.herd;
        for (b.kernel.d_live, 0..) |v, i| {
            if (v == 0 or b.kernel.dinoRow(i).number != @as(f64, @floatFromInt(l.hunter))) continue;
            const circling = @import("../game/dinosaurs/hunting_owner.zig").circling(s, i);
            const animal = &b.plans[i].wild;
            const name = if (animal.name_len != 0) animal.label() else s.catalog.?.data().species[animal.species].name;
            const warning = if (circling) "Raptors circle the fire. Keep it burning." else try print(&buf, "{s} is hunting you!", .{name});
            try ribbon(c, low - 61, warning, orange);
            break;
        }
    }
    if (platform) {
        try ribbon(c, low - 24, try print(&buf, "{s}  Rifle     Right mouse  Aim     {s}  Descend     {s}  Leave", .{ keys.label(.slot_1), keys.label(.back), keys.label(.use) }), warm);
    } else if (s.owner.mode == .deck) {
        try ribbon(c, low - 24, try print(&buf, "{s}  Climb    {s}  Descend    {s}  Leave", .{ keys.label(.forward), keys.label(.back), keys.label(.use) }), warm);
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
                break :blk if (control.aiming)
                    try print(&buf, "Hold {s} to steady", .{keys.label(.breath)})
                else
                    try print(&buf, "Right mouse to aim     Left mouse to fire     {s} to reload", .{keys.label(.reload)});
            },
            .darts => switch (s.scenario.phase) {
                .find => if (s.scenario.attempts == 0) "No darts left" else if (s.survival.gear.dart_cycle > 0) "Loading a dart" else try print(&buf, "Aim with right mouse    Click to dart {s}", .{s.scenario.strayName()}),
                .settling => try print(&buf, "{s} is settling", .{s.scenario.strayName()}),
                .waiting => try print(&buf, "Protect {s} until the rangers arrive", .{s.scenario.strayName()}),
            },
            .spear => "Click to thrust    Right-click to throw",
            .timber => if (camp.workLeft(s)) |n| try print(&buf, "Click to gather timber    {d} more", .{n}) else "Click to strike an animal or chop wood",
            .build => blk: {
                const name = control.build.name();
                const site = camp.preview(s, control.build) orelse break :blk try print(&buf, "{s}    Find dry ground", .{name});
                camp.check(s, control.build, site) catch |err| switch (err) {
                    error.MoreWoodRequired => break :blk try print(&buf, "{s}    Needs {d} wood", .{ name, control.build.wood() }),
                    error.MoreFiberRequired => break :blk try print(&buf, "{s}    Needs {d} fiber", .{ name, control.build.fiber() }),
                    else => break :blk problem(err),
                };
                break :blk try print(&buf, "Right-click to build {s} ({d} wood)     Wheel for tools     {s} to choose", .{ name, control.build.wood(), keys.label(.inventory) });
            },
        };
        var object_buf: [128]u8 = undefined;
        const hint = if (priority(s)) keys.useHint(&object_buf, forage.target(s).prompt()) else if (contact.target(s)) |obj| obj.promptKeys(&object_buf, keys.label(.use), keys.label(.drive)) else keys.useHint(&object_buf, hand);
        if (hint.len != 0) {
            const right = overlay.rightEdge(c, s);
            const width = @min(@max(130, right - 260), c.bodyWidth(hint, 11) + 28);
            const x = @max(260, @min(right - width, (c.width - width) / 2));
            try c.plate(x, low - 34, width, 34);
            try c.centered(x + 4, low - 23, width - 8, hint, 11, dev.ink);
        }
    }
}

fn map(c: Canvas, s: *Sim) !void {
    if (c.ui.map.cells == 0) return;
    const m = &park.world.get().map;
    const p = &s.owner;
    const orbit = @import("rendering/camera.zig").Orbit{
        .distance = 0,
        .extent = @floatCast(@as(f64, @floatFromInt(m.n)) * m.cellSize()),
        .target = .{ @floatCast(p.x), @floatCast(p.y), @floatCast(p.z) },
        .yaw = @floatCast(p.yaw + std.math.pi),
    };
    try @import("../ui/hud/park_hud.zig").map(c, s, orbit, false);
    const box = @import("../ui/hud/overlay.zig").bounds(c, false);
    try station.mapMarks(c, s, box.left + 8, box.top + 8, box.side, orbit.extent);
}

pub fn draw(c: Canvas, s: *Sim) !void {
    if (!s.isReserve() or !s.owner.active()) return;
    const l = &s.survival.life;
    if (s.owner.mode != .drive) try status(c, s);
    if (s.owner.mode == .foot or play.gear.lookout(s)) try overlay.direction(c, s);
    if (c.ui.settings.minimap and c.ui.panel == .none) try map(c, s);
    if (s.owner.dead) {
        const box = (c.width - 392) / 2;
        const y = c.height * 0.5 - 74;
        try c.plate(box, y, 392, 148);
        var buf: [130]u8 = undefined;
        const cause = play.deathText(s, &buf);
        try c.centered(box, y + 22, 392, cause, 16, dev.teal);
        var duration: [64]u8 = undefined;
        try c.centered(box, y + 56, 392, try print(&buf, "Survived {s}    •    {d} {s}", .{ try span(&duration, s.survival.records.last_life), s.survival.records.deaths, if (s.survival.records.deaths == 1) @as(Text, "death") else "deaths" }), 11, dev.ink);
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
        try reticle(c, s);
    }
}

/// Both reserve modes draw the same projected hip spread. The iron
/// sights replace it at the same point the firing model switches aim.
pub fn reticle(c: Canvas, s: *const Sim) !void {
    const q = &c.ui.survival;
    if (q.fx.trigger(q.aiming) != .sights and s.survival.outpost.card == null) {
        const armed = (q.held == .rifle or q.held == .darts) and (s.owner.mode == .foot or play.gear.lookout(s)) and !s.owner.swimming;
        if (armed) {
            // Project the unaimed angular spread from survival_gear.sight.
            const bloom = 1 + 0.6 * f(s.survival.gear.cycle) / play.gear.cycle_ticks;
            const spread = @as(f32, @floatCast(play.gear.spreadAngle(&s.owner, false))) * bloom;
            const half_fov = q.fx.view_fov * 0.5;
            const gap = @max(6, @tan(spread) / @tan(half_fov * std.math.pi / 180) * c.height * 0.5);
            try @import("walk.zig").crosshair(c, gap);
        } else if (s.owner.first) try @import("walk.zig").crosshair(c, 0);
    }
}

fn rounds(buf: []u8, g: *const play.gear.State) !Text {
    if (g.dart_mode) return print(buf, "{d} / {d}", .{ g.loaded, play.gear.full });
    if (g.reload > 0) return "Reloading";
    if (g.cycle > 0) return "Bolt";
    return print(buf, "{d} of {d}", .{ g.loaded, g.spare });
}

test "rifle slot shows the magazine and the actual reserve" {
    var buf: [24]u8 = undefined;
    var g = play.gear.State{ .loaded = 3, .spare = 17 };
    try std.testing.expectEqualStrings("3 of 17", try rounds(&buf, &g));
    g.spare = 0;
    try std.testing.expectEqualStrings("3 of 0", try rounds(&buf, &g));
    g.cycle = 1;
    try std.testing.expectEqualStrings("Bolt", try rounds(&buf, &g));
    g.cycle = 0;
    g.dart_mode = true;
    try std.testing.expectEqualStrings("3 / 5", try rounds(&buf, &g));
}

// Survival.span counts full hours, including the night.
fn span(buf: []u8, ticks: u64) !Text {
    const total = ticks / (30 * @import("../integration/clock.zig").HZ);
    if (total == 0) return "under an hour";
    const days = total / 24;
    const hours = total % 24;
    const unit: Text = if (hours == 1) "hour" else "hours";
    if (days == 0) return print(buf, "{d} {s}", .{ hours, unit });
    return print(buf, "{d} {s} {d} {s}", .{ days, if (days == 1) @as(Text, "day") else "days", hours, unit });
}

test "survival elapsed time matches full daylight and night hours" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("under an hour", try span(&buf, 449));
    try std.testing.expectEqualStrings("1 hour", try span(&buf, 450));
    try std.testing.expectEqualStrings("1 day 6 hours", try span(&buf, 30 * 450));
    try std.testing.expectEqualStrings("2 days 1 hour", try span(&buf, 49 * 450));
}
