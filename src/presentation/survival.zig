//! The player's inventory opens beside the world. Slot changes are local
//! UI state. All actions that change the island go through the command log.
const std = @import("std");
const sdl = @import("sdl");
const park = @import("park");
const clay = @import("../ui/clay.zig");
const Rect = clay.Rect;
const hud = @import("../ui/hud/hud.zig");
const marker = @import("../ui/hud/hit_marker.zig");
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
    free_pointer: bool = false,
    hip_gap: f32 = 0,
    gap_blend: f32 = 1,
    fx: @import("aim_fx.zig").State = .{},
    previous: Tool = .timber,
    build: play.Build = .fence,
    locker: bool = false,
    scroll: f32 = 0,
    reading: station.Reading = .{},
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
            return chamber(ui, s);
        },
        .command => |command| {
            // A refused rest leaves the pack open (0.3.1). `applied` closes it.
            if (command == .wake or command == .respawn) ui.panel = .none;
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
    if (s.scenario.darts() != 0 and (tool == .rifle or tool == .darts)) {
        const dart = tool == .darts;
        if (dart != s.survival.gear.dart_mode) return .{ .chamber = dart };
    }
    const g = &s.survival.gear;
    return if ((tool != .timber and g.axe != 0) or (tool != .spear and g.jab != 0)) .stow_axe else null;
}

pub fn problem(err: anyerror) Text {
    return switch (err) {
        error.MoreWoodRequired => "Gather more wood from a tree.",
        error.MoreFiberRequired => "Gather more fiber from trees.",
        error.SpearAlreadyMade => "You already have a spear.",
        error.NeedSpear => "Recover your spear or make one in the inventory.",
        error.NoDarts => "No darts left. Switch to rifle rounds.",
        error.NoSpareRounds => "No spare rounds.",
        error.GearBusy => "Wait for the current action to finish.",
        error.AlreadyLoaded => "Your rifle is already full.",
        error.NeedTwoFiber => "You need two fiber to make a bandage.",
        error.FenceAlreadyHere => "A fence is here already. You can fit a gate.",
        error.GateAlreadyExists => "There is already a gate here.",
        error.FenceThroughBuilding => "A fence cannot run through a building.",
        error.FenceOnBridge => "A fence cannot cross a bridge deck.",
        error.BlockedGate => "Both sides need to be on open, dry ground.",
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
fn priority(target: forage.Target) bool {
    return switch (target) {
        .pack, .spear, .cook, .fuel, .set_snare, .collect, .cut, .outpost => true,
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
        sdl.SDLK_F => (ui.panel == .none or ui.panel == .inventory) and s.owner.mode == .foot and (priority(forage.target(s)) or contact.target(s) == null) and play.actionAt(s) != null,
        else => false,
    };
}

pub fn key(ui: *hud.Ui, s: *Sim, code: u32) !?play.Action {
    if (!handles(ui, s, code)) return null;
    if (s.owner.dead) return if (s.progress.mode == .mission) null else .respawn;
    if (s.survival.life.asleep) return .wake;
    // 0.3.1 kept the pack open while a tool or project key changed what
    // is in hand. Only E, I and Esc close it from the keyboard.
    const open = ui.panel == .inventory;
    defer if (open and code != sdl.SDLK_ESCAPE and code != sdl.SDLK_E and code != sdl.SDLK_I and code != sdl.SDLK_B) {
        ui.panel = .inventory;
    };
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
    return s.isReserve() and !@import("../game/player/played_animal.zig").active(s) and !s.scenario.locked() and ui.panel == .none and (s.owner.exposed() or play.gear.lookout(s)) and !s.survival.life.asleep;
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
    if (s.survival.outpost.card != null) {
        q.reading.wheel(y);
        return true;
    }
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
            .{ .fire = q.fx.trigger() },
        .darts => .{ .dart = q.fx.trigger() },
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
    q.gap_blend = @min(1, 12 * seconds);
}

pub fn sight(ui: *hud.Ui, s: *const Sim, orbit: *@import("rendering/camera.zig").Orbit) void {
    const fx = &ui.survival.fx;
    if (s.owner.mode == .fly) {
        fx.helicopter(s);
    } else if (s.isReserve() and !@import("../game/player/played_animal.zig").active(s) and (s.owner.mode == .foot or play.gear.lookout(s))) {
        fx.sight(orbit);
        if (!fx.chasing and fx.raised > 0) {
            // walk.orient applies full sway on aim. Scale it to the same
            // lift as the trigger, including the frames while lowering.
            const was: f64 = if (ui.survival.aiming and s.survival.gear.reload == 0) 1 else 0;
            const delta = fx.trigger().amount() - was;
            const drift = play.gear.sway(s);
            orbit.yaw += @floatCast(delta * drift.yaw);
            orbit.pitch -= @floatCast(delta * drift.pitch);
        }
    }
    // Follow the rendered view, even when a wall retracts the chase
    // camera. Easing uses real frame time and never advances on redraw.
    const q = &ui.survival;
    const target = if (s.isReserve() and !q.free_pointer and ui.panel == .none and hip(q, s)) spread(q, s) else 0;
    q.hip_gap = if (q.hip_gap <= 0 or target <= 0) target else q.hip_gap + q.gap_blend * (target - q.hip_gap);
    q.gap_blend = 0;
}

pub fn notify(ui: *hud.Ui, s: *const Sim, e: @import("../game/simulation/events.zig").Event) void {
    if (!s.isReserve() and e.kind != .survival_hurt) return;
    ui.survival.fx.onEvent(s, e);
    if (@import("../game/player/played_animal.zig").active(s) or e.kind != .survival_action) return;
    // Hit markers already distinguish hits, kills and head shots. Reserve
    // text for a change of objective that the player might not see.
    var note: [160]u8 = undefined;
    if (std.mem.eql(u8, e.detail, "stray_asleep"))
        ui.message(print(&note, "{s} is asleep. Keep watch until the rangers arrive.", .{s.scenario.strayName()}) catch return);
    if (std.mem.eql(u8, e.detail, "stray_awake"))
        ui.message(print(&note, "{s} woke up. Use another dart.", .{s.scenario.strayName()}) catch return);
}

fn feedback(c: Canvas, s: *const Sim) !void {
    const q = &c.ui.survival;
    const aim = marker.center(c);
    const x = aim.x;
    const y = aim.y;
    if (!q.free_pointer) try q.fx.contact.draw(c, x, y, false);
    try marker.bite(c, @floatCast(s.owner.yaw - q.fx.source), q.fx.danger);
    const g = &s.survival.gear;
    if (!q.aiming or q.fx.raised <= 0.85 or g.reload > 0) return;
    if (g.gasp == 0 and !play.gear.holding(g) and g.lungs == 225) return;
    const yy = @min(c.height - 195, y + @min(c.width, c.height) * 0.27);
    try c.shade(x - 60, yy, 120, 5, 0, 0, 0.6);
    if (g.lungs > 0) try c.shade(x - 60, yy, 120 * f(g.lungs) / 225, 5, 0, if (g.gasp > 0) orange else 0xd9e6f2, 0.85);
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
            } else station.feedback(ui, s);
        },
        .throw_spear => _ = ready(ui, s),
        .respawn => ui.panel = .none,
        // 0.3.1's lines on lying down and getting up.
        .rest => {
            ui.panel = .none;
            ui.message(if (s.owner.mode == .room) "You sleep in your cabin." else "You sleep in the open.");
        },
        .wake => {
            ui.panel = .none;
            ui.message("You get up.");
        },
        // 0.3.1's own lines after a sip, a meal and the torch.
        .sip => {
            var buf: [48]u8 = undefined;
            const left = s.survival.life.water;
            ui.message(std.fmt.bufPrint(&buf, "Drank from the canteen. {d} sip{s} left.", .{ left, if (left == 1) "" else "s" }) catch unreachable);
        },
        .eat, .eat_raw => {
            const stream = &s.events;
            if (stream.len == 0) return;
            const event = stream.rows[(stream.head + stream.len - 1) % stream.rows.len];
            ui.message(if (std.mem.eql(u8, event.detail, "raw_meal")) "Ate raw meat." else "Ate cooked meat.");
        },
        .light => if (s.survival.life.torch and !@import("../game/wildlife/wildlife.zig").dark(s)) ui.message("Torch on. Animals see it."),
        else => {},
    }
}

pub fn world(mesh: *geo.Mesh, models: ?*@import("models.zig").Library, ui: *const hud.Ui, s: *const Sim, orbit: @import("rendering/camera.zig").Orbit) !void {
    if (!s.isReserve() or s.population == null) return;
    try @import("camp_world.zig").draw(mesh, models, ui, s);
    try @import("../ui/management/camp_gear.zig").draw(mesh, models, ui, s, orbit);
}

fn warningRow(c: Canvas, edge: *f32, text: Text, rgb: u32) !void {
    const w = @min(240, 20 + c.bodyWidth(text, 12));
    edge.* -= 30;
    try overlay.plate(c, 12, edge.*, w, 26);
    try overlay.label(c, 14, edge.* + 7, w - 4, text, 12, rgb);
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
    const box = clay.anchor(c.bounds().inset(12, 12), 240, 132, .start, .end);
    try overlay.plate(c, box.x, box.y, box.w, box.h);
    var rows: [5]Rect = undefined;
    clay.column(box.inset(10, 8), 3, &.{ 20, 0, 0, 0, 0 }, &rows);
    const head = rows[0];
    if (p.exposed() and !l.asleep) {
        const reach = @import("../game/dinosaurs/hunting_owner.zig").seenFrom(s);
        var distance: [30]u8 = undefined;
        const label = @import("../ui/management/preferences.zig").steppedDistance(&distance, reach, c.ui.settings.dist_unit, 1);
        var line: [80]u8 = undefined;
        const visibility: Text = if (p.stance == .prone) "Prone, visible" else if (p.stance == .crouch) "Crouching, visible" else "Visible";
        try c.text(head.x, head.y + 3, try print(&line, "{s} from {s}", .{ visibility, label }), 11.5, reachColor(reach));
    } else try c.text(head.x, head.y + 3, if (p.dead) "Fallen" else if (l.asleep) "Asleep" else if (p.mode == .drive) "Driving" else if (p.mode == .deck) "Lookout" else "Indoors", 12, sage);
    if (!p.dead) try conditions(c, s, box.y);
    try overlay.meters(c, s, rows[1..], &labels, &values, &colors);
}

fn beltBounds(c: Canvas, s: *const Sim, preferred: f32) Rect {
    const left: f32 = 260;
    const right = @max(left + 1, overlay.rightEdge(c, s));
    const width = @min(preferred, right - left);
    return .{ .x = std.math.clamp((c.width - width) / 2, left, right - width), .w = width, .h = c.height - 12 };
}

fn ribbon(c: Canvas, s: *const Sim, y: f32, text: Text, color: u32) !void {
    const r = beltBounds(c, s, 22 + c.bodyWidth(text, 12));
    try overlay.plate(c, r.x, y, r.w, 26);
    try overlay.label(c, r.x, y + 7, r.w, text, 12, color);
}

fn fieldHint(ui: *const hud.Ui, s: *const Sim, buf: []u8) !Text {
    const control = &ui.survival;
    if (control.aiming or s.survival.outpost.card != null) return "";
    const keys = &ui.settings;
    if (s.owner.mode == .deck) return keys.useHint(buf, "F   Leave");
    if (s.owner.mode != .foot) return "";
    const nearby = forage.target(s);
    if (priority(nearby)) return keys.useHint(buf, nearby.prompt());
    if (contact.target(s)) |obj| return obj.promptKeys(buf, keys.label(.use), keys.label(.drive));
    if (control.held != .build) return keys.useHint(buf, nearby.prompt());

    const kind = control.build;
    const name = kind.name();
    const site = camp.preview(s, kind) orelse return print(buf, "{s}    Find dry ground", .{name});
    camp.check(s, kind, site) catch |err| return switch (err) {
        error.MoreWoodRequired => print(buf, "{s}    Needs {d} wood", .{ name, kind.wood() }),
        error.MoreFiberRequired => print(buf, "{s}    Needs {d} fiber", .{ name, kind.fiber() }),
        else => problem(err),
    };
    if (kind.fiber() != 0) return print(buf, "{s}    {d} wood, {d} fiber", .{ name, kind.wood(), kind.fiber() });
    return print(buf, "{s}    {d} wood", .{ name, kind.wood() });
}

pub fn tools(c: Canvas, s: *const Sim) !void {
    try feedback(c, s);
    const control = &c.ui.survival;
    var buf: [240]u8 = undefined;
    const keys = &c.ui.settings;
    const list = belt(s);
    const lane = beltBounds(c, s, 94 * f(list.len) - 6);
    const compact = lane.w < 70 * f(list.len);
    const top = c.height - 74;
    const rows: usize = if (compact) 2 else 1;
    if (s.owner.mode == .drive) {
        const speed = @abs(s.owner.velocity) * 3.6;
        var getout: [48]u8 = undefined;
        const action: Text = if (speed < 2.16) try print(&getout, "    {s}   Get out", .{keys.label(.use)}) else "";
        return ribbon(c, s, c.height - 40, try print(&buf, "{d:.0} km/h{s}", .{ speed, action }), warm);
    }
    const platform = play.gear.lookout(s);
    if (s.owner.mode == .foot or platform) {
        const g = &s.survival.gear;
        var strips: [2]Rect = undefined;
        const tray = clay.anchor(lane, lane.w, 68 * f(rows) - 6, .center, .end);
        clay.column(tray, 6, (&[_]f32{ 0, 0 })[0..rows], strips[0..rows]);
        var boxes: [4]Rect = undefined;
        const cols = (list.len + rows - 1) / rows;
        for (strips[0..rows], 0..) |row, i| {
            const cells = boxes[i * cols .. @min((i + 1) * cols, list.len)];
            clay.row(row, 6, (&[_]f32{ 0, 0, 0, 0 })[0..cells.len], cells);
        }
        const titles = [_]Text{ "Rifle", "Axe", "Spear", "Darts" };
        for (list.items[0..list.len], 0..) |tool, i| {
            const title = titles[@backingInt(tool)];
            const r = boxes[i];
            const active = control.held == tool;
            const hot = c.area(r.x, r.y, r.w, r.h, .{ .survival = .{ .equip = tool } });
            const slots = [_]@import("../ui/bindings.zig").Id{ .slot_1, .slot_2, .slot_3, .slot_4 };
            const caption: Text = switch (tool) {
                .rifle => try rounds(&buf, g),
                .timber => blk: {
                    if (!active or s.owner.swimming or platform) break :blk "";
                    const n = camp.workLeft(s) orelse break :blk "";
                    break :blk try print(&buf, "{d} left", .{n});
                },
                .spear => "",
                .darts => try print(&buf, "{d} left", .{s.scenario.attempts}),
                .build => unreachable,
            };
            const scarce = (tool == .rifle and g.loaded <= 1) or (tool == .darts and s.scenario.attempts <= 1);
            try overlay.slot(c, r, active or hot, keys.label(slots[@backingInt(tool)]), title, caption, scarce);
            if (cycleProgress(tool, g)) |progress| {
                try c.shade(r.x + 6, r.y + r.h - 6, r.w - 12, 2, 0, 0xffffff, 0.22);
                if (progress > 0) try c.rect(r.x + 6, r.y + r.h - 6, (r.w - 12) * progress, 2, gold);
            }
        }
    }
    const low = top - 8 - 68 * f(rows - 1);
    if (s.owner.mode == .foot or platform) try @import("animal_tracks.zig").hint(c, s, c.height - low + 84);
    // No on-screen notice names a hunter (Matt, 2026-12-21). Sounds and
    // the animals themselves are the warning.
    const hint = try fieldHint(c.ui, s, &buf);
    if (hint.len != 0) {
        const h = beltBounds(c, s, c.bodyWidth(hint, 13) + 28);
        try c.plate(h.x, low - 34, h.w, 34);
        try c.centered(h.x + 4, low - 23, h.w - 8, hint, 13, dev.ink);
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

fn death(c: Canvas, s: *const Sim) !void {
    const respawn = s.progress.mode != .mission;
    const st = &s.survival;
    const list = st.trophies.list();
    const width = @min(c.bounds().w - 20, 504);
    const base: f32 = if (respawn) 188 else 142;
    var buf: [256]u8 = undefined;
    var widths: [@import("../game/survival/reserve.zig").kinds]f32 = undefined;
    var cells: [widths.len]Rect = undefined;
    const strip = Rect{ .w = width - 52, .h = 0 };
    for (list, 0..) |entry, i| widths[i] = @min(strip.w, c.bodyWidth(try entry.label(s, &buf), 13) + 16);
    const count = clay.wrap(strip, 6, 18, widths[0..list.len], 0, 0, cells[0..list.len]);
    const visible = @min(count, @as(usize, @intFromFloat(@max(1, (c.height - base - 24) / 24))));
    const extra = f(visible) * 24;
    const box = clay.anchor(c.bounds(), width, base + extra, .center, .center);
    try c.plate(box.x, box.y, box.w, box.h);
    var rows: [5]Rect = undefined;
    clay.column(box.inset(18, 18), 6, &.{ 31, 20, 20, @max(1, extra), 0 }, &rows);
    const cause = play.deathText(s, &buf);
    try c.centered(rows[0].x, rows[0].y + 3, rows[0].w, cause, 18, dev.teal);
    var duration: [64]u8 = undefined;
    try c.centered(rows[1].x, rows[1].y, rows[1].w, try print(&buf, "Survived {s}    •    {d} {s}", .{ try span(&duration, st.records.last_life), st.records.deaths, if (st.records.deaths == 1) @as(Text, "death") else "deaths" }), 13, dev.ink);
    const g = &st.gear;
    try c.centered(rows[2].x, rows[2].y, rows[2].w, try print(&buf, "Game taken  {d}    •    Best  {d}    •    Hits  {d}/{d}    •    Longest shot  {d:.1} m", .{ g.current.total(), @max(g.current.total(), g.best), g.current.hits, g.current.shots, st.longest_shot }), 13, dev.teal);
    if (visible != 0) {
        const first = if (count > visible) try c.scrollbar(rows[3].x + rows[3].w - 12, rows[3].y, extra, visible, count) else 0;
        const area = clay.anchor(rows[3], strip.w, extra, .start, .start);
        _ = clay.wrap(area, 6, 18, widths[0..list.len], first, visible, cells[0..list.len]);
        for (list, cells[0..list.len]) |entry, cell| {
            if (cell.w > 0) try c.centered(cell.x, cell.y, cell.w, try entry.label(s, &buf), 13, dev.ink);
        }
    }
    if (respawn) try c.control(clay.anchor(rows[4], @min(300, rows[4].w), 38, .center, .end), try print(&buf, "{s}   {s}", .{ if (camp.homePosition(s) != null) @as(Text, "Wake at your cabin") else "Return to the map", c.ui.settings.label(.use) }), .{ .survival = .{ .command = .respawn } }, true);
}

pub fn draw(c: Canvas, s: *Sim) !void {
    if (!s.isReserve() or !s.owner.active()) return;
    const l = &s.survival.life;
    try status(c, s);
    if (s.owner.mode == .foot or play.gear.lookout(s)) try overlay.direction(c, s);
    if (c.ui.settings.minimap and c.ui.panel == .none) try map(c, s);
    if (s.owner.dead) {
        try death(c, s);
    } else if (l.asleep) {
        var buf: [96]u8 = undefined;
        try ribbon(c, s, c.height - 56, try print(&buf, "Asleep    •    {s} to wake", .{c.ui.settings.label(.sleep)}), warm);
    } else if (c.ui.panel == .inventory) {
        try inventory.draw(c, s);
    } else {
        try tools(c, s);
        try station.draw(c, s);
        try reticle(c, s);
    }
}

fn hip(q: *const Ui, s: *const Sim) bool {
    return (q.held == .rifle or q.held == .darts) and (s.owner.mode == .foot or play.gear.lookout(s)) and
        !s.owner.swimming and q.fx.trigger() != .sights;
}

/// Radius as a fraction of the viewport height. As in Rifle.spread_now
/// movement widens the gap, raising the stock narrows it, and both
/// rounds and darts kick it out briefly while working the bolt.
fn spread(q: *const Ui, s: *const Sim) f32 {
    const gear = &s.survival.gear;
    const bolt = if (q.held == .darts) gear.dart_cycle else gear.cycle;
    const bloom = 1 + 0.6 * @min(1, f(bolt) / play.gear.cycle_ticks);
    const cone: f32 = @floatCast(q.fx.trigger().spread(&s.owner));
    const angle = cone * bloom;
    return 0.5 * @tan(angle) / @tan(q.fx.view_fov * std.math.pi / 360);
}

pub fn reticle(c: Canvas, s: *const Sim) !void {
    const q = &c.ui.survival;
    // No crosshair in third person (Matt, 2026-12-20).
    if (!s.owner.first or q.free_pointer or s.owner.dead or s.survival.life.asleep or s.survival.outpost.card != null) return;
    if (hip(q, s)) {
        const gap = if (q.hip_gap > 0) q.hip_gap else spread(q, s);
        try @import("walk.zig").crosshair(c, @max(6, gap * c.height));
    } else if (q.fx.trigger() != .sights) try @import("walk.zig").crosshair(c, 0);
}

fn rounds(buf: []u8, g: *const play.gear.State) !Text {
    if (g.dart_mode) return print(buf, "{d} / {d}", .{ g.loaded, play.gear.full });
    return print(buf, "{d} of {d}", .{ g.loaded, g.spare });
}

// Reading these timers directly also handles switching weapons or opening
// a save partway through a reload, without a second UI clock.
fn cycleProgress(tool: Tool, g: *const play.gear.State) ?f32 {
    if (tool == .rifle and g.reload > 0) return 1 - f(g.reload) / play.gear.refill_ticks;
    if (tool == .rifle and g.cycle > 0) return 1 - f(g.cycle) / play.gear.cycle_ticks;
    if (tool == .darts and g.dart_cycle > 0) return 1 - f(g.dart_cycle) / play.gear.dart_cycle_ticks;
    return null;
}

test "rifle slot keeps ammunition visible through bolt, reload and chamber cycles" {
    const t = std.testing;
    var buf: [24]u8 = undefined;
    var g = play.gear.State{ .loaded = 3, .spare = 17 };
    try t.expectEqualStrings("3 of 17", try rounds(&buf, &g));
    try t.expect(cycleProgress(.rifle, &g) == null);
    g.reload = play.gear.refill_ticks;
    try t.expectEqualStrings("3 of 17", try rounds(&buf, &g));
    try t.expectEqual(0, cycleProgress(.rifle, &g).?);
    try t.expect(cycleProgress(.timber, &g) == null);
    g.reload = 0;
    g.spare = 0;
    g.cycle = play.gear.cycle_ticks / 2;
    try t.expectEqualStrings("3 of 0", try rounds(&buf, &g));
    try t.expectEqual(0.5, cycleProgress(.rifle, &g).?);
    g.cycle = 0;
    g.dart_mode = true;
    g.dart_cycle = play.gear.dart_cycle_ticks / 2;
    try t.expectEqual(0.5, cycleProgress(.darts, &g).?);
    try t.expect(cycleProgress(.rifle, &g) == null);
    try t.expectEqualStrings("3 / 5", try rounds(&buf, &g));
}

test "field tools show no default instructions or action popups while keeping interactions and hits" {
    const t = std.testing;
    var s = Sim{ .allocator = t.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
    var ui = hud.Ui{};
    var buf: [240]u8 = undefined;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const canvas = Canvas{ .mesh = &mesh, .ui = &ui, .width = 900, .height = 580 };
    s.owner.mode = .foot;
    for ([_]@TypeOf(s.progress.mode){ .reserve, .survival, .mission }) |mode| {
        s.progress.mode = mode;
        if (mode == .mission) s.scenario.id = .stray;
        for ([_]Tool{ .rifle, .timber, .spear, .darts }) |tool| {
            ui.survival.held = tool;
            try t.expectEqualStrings("", try fieldHint(&ui, &s, &buf));
        }
        ui.survival.held = .rifle;
        s.survival.gear.loaded = 4;
        s.survival.gear.reload = 30;
        try t.expectEqualStrings("", try fieldHint(&ui, &s, &buf));
        mesh.clear();
        ui.used = 0;
        try tools(canvas, &s);
        try t.expectEqual(belt(&s).len, ui.used);
        s.survival.gear.reload = 0;
    }
    try ui.settings.shortcuts.bind(.use, 'k');
    s.owner.mode = .deck;
    try t.expectEqualStrings("K   Leave", try fieldHint(&ui, &s, &buf));
    ui.survival.aiming = true;
    try t.expectEqualStrings("", try fieldHint(&ui, &s, &buf));
    for ([_]Text{ "reload", "darted", "game_hit", "game_down", "game_head" }) |detail|
        notify(&ui, &s, .{ .kind = .survival_action, .detail = detail, .tick = 1, .value = park.spatial.PIG });
    try t.expect(!ui.fresh_notice);
    const hit = ui.survival.fx.contact;
    try t.expect(hit.kill and hit.head and hit.left > 0);
    notify(&ui, &s, .{ .kind = .survival_action, .detail = "stray_awake", .tick = 2 });
    try t.expect(ui.fresh_notice);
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

test "Clay centers the rifle reticle, preserves the light keyline, eases movement and bolt spread and hides it in third person" {
    const t = std.testing;
    var s = Sim{ .allocator = t.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
    s.progress.mode = .survival;
    s.owner.mode = .foot;
    s.owner.first = true;
    var ui = hud.Ui{};
    const q = &ui.survival;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var orbit = @import("rendering/camera.zig").Orbit{ .target = @splat(0), .extent = 100, .distance = 0 };
    frame(&ui, &s, 1.0 / 60.0);
    sight(&ui, &s, &orbit);
    const resting = q.hip_gap;
    try t.expectApproxEqAbs(0.5 * @tan(@as(f32, 0.05)) / @tan(@as(f32, 35) * std.math.pi / 180), resting, 1e-6);
    for ([_]f32{ 1, 1.5, 0.88, 2 }, [_]f32{ 1365, 1920, 960, 3840 }, [_]f32{ 769, 1080, 540, 2160 }) |scale, width, height| {
        ui.scale = scale;
        const c = Canvas{ .mesh = &mesh, .ui = &ui, .width = width / scale, .height = height / scale };
        mesh.clear();
        try reticle(c, &s);
        const vertices = mesh.vertices.items;
        try t.expectEqual(60, vertices.len);
        for ([_]usize{ 24, 54 }, 0..) |i, layer| {
            const a = vertices[i];
            const b = vertices[i + 2];
            try t.expectApproxEqAbs(0, a.pos[0] + b.pos[0], 1e-6);
            try t.expectApproxEqAbs(0, a.pos[1] + b.pos[1], 1e-6);
            const dot = @round(2 * scale) + @as(f32, if (layer == 0) 2 else 0);
            try t.expectApproxEqAbs(dot, (b.pos[0] - a.pos[0]) * width * 0.5, 0.001);
            try t.expectApproxEqAbs(@as(f32, if (layer == 0) 1.0 else 5.0 / 255.0), a.color[0], 1e-6);
            try t.expectEqual(@as(f32, if (layer == 0) 0.28 else 0.95), a.normal[0]);
        }
        try t.expectApproxEqAbs(height * resting, vertices[30].pos[0] * width * 0.5, 0.001);
    }
    s.owner.speed = 2;
    frame(&ui, &s, 1.0 / 60.0);
    sight(&ui, &s, &orbit);
    try t.expectApproxEqAbs(resting + 0.2 * (spread(q, &s) - resting), q.hip_gap, 1e-6);
    try t.expect(q.hip_gap > resting and q.hip_gap < spread(q, &s));
    s.owner.speed = 0;
    s.survival.gear.cycle = play.gear.cycle_ticks;
    const shot = spread(q, &s);
    try t.expect(shot > resting * 1.5);
    q.held = .darts;
    s.survival.gear.cycle = 0;
    s.survival.gear.dart_cycle = play.gear.dart_cycle_ticks;
    try t.expectEqual(shot, spread(q, &s));
    s.survival.gear.dart_cycle = 0;
    q.aiming = true;
    frame(&ui, &s, 0.1);
    sight(&ui, &s, &orbit);
    try t.expect(q.hip_gap > 0 and q.hip_gap < resting);
    frame(&ui, &s, 0.1);
    sight(&ui, &s, &orbit);
    try t.expectEqual(0, q.hip_gap);
    mesh.clear();
    const c = Canvas{ .mesh = &mesh, .ui = &ui, .width = 900, .height = 580 };
    try reticle(c, &s);
    try t.expectEqual(0, mesh.vertices.items.len);
    s.owner.first = false;
    q.aiming = false;
    orbit.distance = 4;
    orbit.vertical_fov = 58;
    frame(&ui, &s, 1.0 / 30.0);
    sight(&ui, &s, &orbit);
    try t.expect(q.hip_gap > resting);
    q.free_pointer = true;
    try reticle(c, &s);
    try t.expectEqual(0, mesh.vertices.items.len);
    q.free_pointer = false;
    try reticle(c, &s);
    try t.expectEqual(0, mesh.vertices.items.len);
    s.owner.first = true;
    try reticle(c, &s);
    try t.expectEqual(60, mesh.vertices.items.len);
    mesh.clear();
    try marker.gunSight(c, 450, 290);
    var mark = marker.Mark{};
    mark.hit(true, true, true);
    mark.step(0.2);
    mark.hit(false, false, true);
    try t.expect(mark.kill and mark.head);
    try mark.draw(c, 450, 290, true);
    try t.expect(mesh.vertices.items.len > 60);
}

test "Clay field belt wraps beside the enlarged map and each tool still has its own hit target" {
    const t = std.testing;
    var s = Sim{ .allocator = t.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
    s.owner.mode = .foot;
    s.progress.mode = .survival;
    s.survival.gear.spear = .carried;
    var ui = hud.Ui{ .large_map = true };
    ui.map.layers.walking = true;
    ui.settings.minimap = true;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]f32{ 900, 1280 }) |width| {
        const c = Canvas{ .mesh = &mesh, .ui = &ui, .width = width, .height = 900 };
        const map_box = @import("../ui/hud/overlay.zig").bounds(c, false);
        try t.expect(map_box.left >= 426);
        mesh.clear();
        ui.used = 0;
        try tools(c, &s);
        try t.expectEqual(3, ui.used);
        const held = belt(&s);
        for (ui.hits[0..ui.used], held.items[0..held.len]) |hit, tool| {
            const r = hit.rect;
            try t.expect(r.x >= 260 and r.x + r.w <= map_box.left - 12 and r.w >= 70);
            try t.expectEqual(tool, ui.hit(r.x + r.w / 2, r.y + r.h / 2).?.action.survival.equip);
        }
        try t.expectEqual(width == 900, ui.hits[0].rect.y < ui.hits[2].rect.y);
    }
}

test "Clay death card wraps the species list above the return action" {
    const t = std.testing;
    var s = Sim{ .allocator = t.allocator, .input = undefined, .time = .{}, .visitors = undefined, .population = null, .scenery = undefined };
    s.owner.mode = .foot;
    s.owner.dead = true;
    s.progress.mode = .survival;
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    s.catalog = data;
    s.survival.records = .{ .deaths = 1, .last_cause = .thirst };
    s.survival.trophies.add(@import("../game/survival/reserve.zig").goat);
    for (0..data.data().species.len) |i| s.survival.trophies.add(@intCast(i));
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]f32{ 380, 740, 1280 }) |width| {
        var ui = hud.Ui{};
        const c = Canvas{ .mesh = &mesh, .ui = &ui, .width = width, .height = 332 };
        mesh.clear();
        try death(c, &s);
        const panel = ui.hits[0].rect;
        const button = ui.hits[ui.used - 1];
        try t.expect(panel.x >= 0 and panel.y >= 0 and panel.x + panel.w <= width and panel.y + panel.h <= c.height);
        try t.expect(button.action.survival.command == .respawn);
        try t.expect(button.rect.y + button.rect.h <= panel.y + panel.h);
        if (ui.max_scroll) |last| {
            ui.used = 0;
            ui.scroll = last;
            try death(c, &s);
            try t.expectEqual(last, ui.scroll);
        }
    }
}

test "field parity inventory key, wheel, project selection, note binding and quiet mission hints" {
    const t = std.testing;
    const field = @import("../game/survival/field_test.zig");
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    var ui = hud.Ui{};
    const q = &ui.survival;
    _ = try key(&ui, &s, sdl.SDLK_2);
    try t.expect(q.held == .timber);
    _ = try key(&ui, &s, sdl.SDLK_1);
    q.aiming = true;
    try t.expect(wheel(&ui, &s, -1) and q.held == .rifle);
    q.aiming = false;
    try t.expect(wheel(&ui, &s, -0.5) and q.held == .rifle);
    try t.expect(wheel(&ui, &s, -0.5) and q.held == .timber);
    _ = try key(&ui, &s, sdl.SDLK_E);
    try t.expect(ui.panel == .inventory);
    s.survival.outpost.count = 1;
    try t.expect(!handles(&ui, &s, sdl.SDLK_J));
    _ = try key(&ui, &s, sdl.SDLK_7);
    // A project key keeps the pack open, as 0.3.1 did. A click closes it.
    try t.expect(q.held == .build and q.build == .tower and ui.panel == .inventory);
    _ = try click(&ui, &s, .{ .select = .cabin });
    try t.expect(q.build == .cabin and ui.panel == .none);
    _ = try click(&ui, &s, .{ .equip = .rifle });
    try t.expect(q.held == .rifle);
    try t.expect((try key(&ui, &s, sdl.SDLK_J)).? == .notes);
    s.survival.outpost.count = 0;
    var buf: [256]u8 = undefined;
    s.progress.mode = .mission;
    s.scenario.status = .running;
    for ([_]@TypeOf(s.scenario.id){ .stray, .cull, .summit }) |id| {
        s.scenario.id = id;
        s.survival.gear.reload = 30;
        try t.expectEqualStrings("", try fieldHint(&ui, &s, &buf));
        notify(&ui, &s, .{ .kind = .survival_action, .detail = "reload", .tick = 1 });
        try t.expect(!ui.fresh_notice);
    }
}
