//! Action names, context masks and key defaults follow scripts/keys.gd.
//! No SDL import here. Desktop and browser both deliver SDL3 keycodes.
const std = @import("std");
const browser = @import("builtin").cpu.arch.isWasm();
const scan = 1 << 30;
pub const escape = 27;
const ctrl = scan + 224;
const shift = scan + 225;
const alt = scan + 226;
const park = 1;
const place = 2;
const walk = 4;
const wild = 8;
const drive = 16;
const fly = 32;
const aim = 64;
const pack = 128;
/// Playing as an animal, in any mode.
const beast = 256;
const foot = walk | wild;
const player = foot | drive | fly | beast;
const all = park | player;

pub const Context = enum(u16) { park_view = park, walking = walk, reserve = wild, driving = drive, flying = fly, animal = beast };
const Keys = [3]u32;
const Definition = struct { title: []const u8, scope: u16, defaults: Keys };
pub const Id = enum(u8) {
    pause,
    forward,
    back,
    left,
    right,
    turn_left,
    turn_right,
    tilt_down,
    tilt_up,
    zoom_in,
    zoom_out,
    top_down,
    reset_view,
    rotate,
    brush_shape,
    speed_1,
    speed_2,
    speed_3,
    map,
    advice,
    quick_save,
    quick_load,
    stats,
    hide_ui,
    walk_mode,
    view,
    tool_select,
    tool_path,
    tool_road,
    tool_fence,
    tool_high,
    tool_track,
    tool_tree,
    tool_rock,
    tool_raise,
    tool_lower,
    tool_flatten,
    tool_pond,
    tool_bulldoze,
    tool_measure,
    bite,
    jump,
    run,
    use,
    drive,
    free_mouse,
    climb,
    descend,
    gun,
    hand_call,
    crouch,
    prone,
    sleep,
    slot_1,
    slot_2,
    slot_3,
    slot_4,
    swap,
    reload,
    breath,
    inventory,
    eat,
    sip,
    bandage,
    torch,
    notes,
    apply,
    previous,
    step,
    next_animal,
    dinosaurs,
    finances,
    staff,
    guests,
    pack_fence,
    pack_gate,
    pack_fire,
    pack_cabin,
    pack_lookout,
    pack_snare,
    inspect,
    sink,
    sprint,
    hints,
};
pub const catalog = std.enums.EnumArray(Id, Definition).init(.{
    .pause = .{ .title = "Pause", .scope = park, .defaults = .{ ' ', 0, 0 } },
    .forward = .{ .title = "Forward", .scope = all, .defaults = .{ 'w', scan + 82, 0 } },
    .back = .{ .title = "Back", .scope = all, .defaults = .{ 's', scan + 81, 0 } },
    .left = .{ .title = "Left", .scope = all, .defaults = .{ 'a', scan + 80, 0 } },
    .right = .{ .title = "Right", .scope = all, .defaults = .{ 'd', scan + 79, 0 } },
    .turn_left = .{ .title = "Turn left", .scope = park, .defaults = .{ 'q', 0, 0 } },
    .turn_right = .{ .title = "Turn right", .scope = park, .defaults = .{ 'e', 0, 0 } },
    .tilt_down = .{ .title = "Look down more steeply", .scope = park, .defaults = .{ 'z', scan + 75, 0 } },
    .tilt_up = .{ .title = "Look toward the horizon", .scope = park, .defaults = .{ 'c', scan + 78, 0 } },
    .zoom_in = .{ .title = "Zoom in", .scope = park, .defaults = .{ '=', scan + 87, '+' } },
    .zoom_out = .{ .title = "Zoom out", .scope = park, .defaults = .{ '-', scan + 86, 0 } },
    .top_down = .{ .title = "Top-down view", .scope = park, .defaults = .{ 'v', 0, 0 } },
    .reset_view = .{ .title = "Reset the view", .scope = park, .defaults = .{ scan + 74, 0, 0 } },
    .brush_shape = .{ .title = "Terrain brush shape", .scope = place, .defaults = .{ '5', 0, 0 } },
    .rotate = .{ .title = "Rotate while placing", .scope = place, .defaults = .{ 'r', 0, 0 } },
    .speed_1 = .{ .title = "Normal speed", .scope = park | walk, .defaults = .{ '1', 0, 0 } },
    .speed_2 = .{ .title = "Fast", .scope = park | walk, .defaults = .{ '2', 0, 0 } },
    .speed_3 = .{ .title = "Fastest", .scope = park | walk, .defaults = .{ '3', 0, 0 } },
    .map = .{ .title = "Map", .scope = park | walk | wild | beast, .defaults = .{ 'm', 0, 0 } },
    .advice = .{ .title = "Dave's advice", .scope = park | walk, .defaults = .{ 'n', 0, 0 } },
    .quick_save = .{ .title = "Quick save", .scope = all, .defaults = .{ scan + 62, 0, 0 } },
    .quick_load = .{ .title = "Quick load", .scope = all, .defaults = .{ scan + 66, 0, 0 } },
    .stats = .{ .title = "Stats", .scope = all, .defaults = .{ scan + 60, 0, 0 } },
    .hide_ui = .{ .title = "Hide or show the interface", .scope = all, .defaults = .{ scan + 58, 0, 0 } },
    .walk_mode = .{ .title = "Walk mode on or off", .scope = all, .defaults = .{ '\t', 0, 0 } },
    .view = .{ .title = "First or third person", .scope = player, .defaults = .{ 'v', 0, 0 } },
    .tool_select = .{ .title = "Inspect", .scope = park, .defaults = .{ 'i', 0, 0 } },
    .tool_path = .{ .title = "Path", .scope = park, .defaults = .{ 'p', 0, 0 } },
    .tool_road = .{ .title = "Road", .scope = park, .defaults = .{ 'r', 0, 0 } },
    .tool_fence = .{ .title = "Fence", .scope = park, .defaults = .{ 'f', 0, 0 } },
    .tool_high = .{ .title = "High-security fence", .scope = park, .defaults = .{ 'h', 0, 0 } },
    .tool_track = .{ .title = "Tour track", .scope = park, .defaults = .{ 'k', 0, 0 } },
    .tool_tree = .{ .title = "Trees", .scope = park, .defaults = .{ 't', 0, 0 } },
    .tool_rock = .{ .title = "Rocks", .scope = park, .defaults = .{ 'g', 0, 0 } },
    .tool_raise = .{ .title = "Raise ground", .scope = park, .defaults = .{ 'u', 0, 0 } },
    .tool_lower = .{ .title = "Lower ground", .scope = park, .defaults = .{ 'j', 0, 0 } },
    .tool_flatten = .{ .title = "Level ground", .scope = park, .defaults = .{ 'l', 0, 0 } },
    .tool_pond = .{ .title = "Dig pond", .scope = park, .defaults = .{ 'o', 0, 0 } },
    .tool_bulldoze = .{ .title = "Bulldoze", .scope = park, .defaults = .{ 'x', 127, 0 } },
    .tool_measure = .{ .title = "Measure", .scope = park, .defaults = .{ 'b', 0, 0 } },
    .bite = .{ .title = "Attack (also left click)", .scope = wild | beast, .defaults = .{ 'g', 0, 0 } },
    .jump = .{ .title = "Jump", .scope = foot, .defaults = .{ ' ', 0, 0 } },
    .run = .{ .title = "Walk or run", .scope = foot | beast, .defaults = .{ ctrl, scan + 57, 0 } },
    .use = .{ .title = "Use, talk, enter, get out or call", .scope = player, .defaults = .{ 'f', 0, 0 } },
    .drive = .{ .title = "Drive, or do the vehicle's job", .scope = walk | drive | fly, .defaults = .{ 'e', 0, 0 } },
    .free_mouse = .{ .title = "Free the mouse (hold)", .scope = player, .defaults = .{ alt, 0, 0 } },
    .climb = .{ .title = "Climb", .scope = fly, .defaults = .{ ' ', 0, 0 } },
    .descend = .{ .title = "Descend", .scope = fly, .defaults = .{ 'c', if (browser) 0 else ctrl, 0 } },
    .gun = .{ .title = "Arm or disarm the gun", .scope = fly, .defaults = .{ 'g', 0, 0 } },
    .hand_call = .{ .title = "Hand a call to the pilot", .scope = fly, .defaults = .{ 'h', 0, 0 } },
    .crouch = .{ .title = "Crouch or stand", .scope = foot, .defaults = .{ 'c', shift, 0 } },
    .prone = .{ .title = "Lie down or get up", .scope = foot, .defaults = .{ 'z', 0, 0 } },
    .sleep = .{ .title = "Sleep or wake", .scope = wild | beast, .defaults = .{ 'b', 0, 0 } },
    .slot_1 = .{ .title = "Rifle", .scope = wild, .defaults = .{ '1', 0, 0 } },
    .slot_2 = .{ .title = "Axe", .scope = wild, .defaults = .{ '2', 0, 0 } },
    .slot_3 = .{ .title = "Spear (once made)", .scope = wild, .defaults = .{ '3', 0, 0 } },
    .slot_4 = .{ .title = "Darts (in a mission)", .scope = wild, .defaults = .{ '4', 0, 0 } },
    .swap = .{ .title = "The last one in hand", .scope = wild, .defaults = .{ 'q', 0, 0 } },
    .reload = .{ .title = "Reload", .scope = wild, .defaults = .{ 'r', 0, 0 } },
    .breath = .{ .title = "Hold your breath (aiming)", .scope = aim, .defaults = .{ ctrl, 0, 0 } },
    .inventory = .{ .title = "Inventory", .scope = wild, .defaults = .{ 'e', 'i', 0 } },
    .eat = .{ .title = "Eat", .scope = wild | beast, .defaults = .{ 'x', 0, 0 } },
    .sip = .{ .title = "Drink from the canteen", .scope = wild | beast, .defaults = .{ 't', 0, 0 } },
    .bandage = .{ .title = "Bandage", .scope = wild, .defaults = .{ 'h', 0, 0 } },
    .torch = .{ .title = "Torch", .scope = wild, .defaults = .{ 'l', 0, 0 } },
    .notes = .{ .title = "Read the notes you found", .scope = wild, .defaults = .{ 'j', 0, 0 } },
    .apply = .{ .title = "Apply tool", .scope = park, .defaults = .{ '\r', scan + 88, 0 } },
    .previous = .{ .title = "Previous selection", .scope = park | walk, .defaults = .{ 8, 0, 0 } },
    .step = .{ .title = "Step one tick", .scope = park, .defaults = .{ '.', 0, 0 } },
    .next_animal = .{ .title = "Next animal", .scope = park, .defaults = .{ 'y', 0, 0 } },
    .dinosaurs = .{ .title = "Dinosaurs", .scope = park, .defaults = .{ scan + 61, 0, 0 } },
    .finances = .{ .title = "Finances", .scope = park, .defaults = .{ scan + 63, 0, 0 } },
    .staff = .{ .title = "Staff", .scope = park, .defaults = .{ scan + 64, 0, 0 } },
    .guests = .{ .title = "Guests", .scope = park, .defaults = .{ scan + 65, 0, 0 } },
    .pack_fence = .{ .title = "Pack fence", .scope = pack, .defaults = .{ '3', 0, 0 } },
    .pack_gate = .{ .title = "Pack gate", .scope = pack, .defaults = .{ '4', 0, 0 } },
    .pack_fire = .{ .title = "Pack fire", .scope = pack, .defaults = .{ '5', 0, 0 } },
    .pack_cabin = .{ .title = "Pack cabin", .scope = pack, .defaults = .{ '6', 0, 0 } },
    .pack_lookout = .{ .title = "Pack lookout", .scope = pack, .defaults = .{ '7', 0, 0 } },
    .pack_snare = .{ .title = "Pack snare", .scope = pack, .defaults = .{ '8', 0, 0 } },
    .inspect = .{ .title = "Inspect or mate (as an animal)", .scope = beast, .defaults = .{ 'e', 0, 0 } },
    .sink = .{ .title = "Sink or rise (as a Deinosuchus)", .scope = beast, .defaults = .{ 'c', 0, 0 } },
    .sprint = .{ .title = "Sprint (hold, as an animal)", .scope = beast, .defaults = .{ shift, 0, 0 } },
    .hints = .{ .title = "Show the key hints (hold)", .scope = player, .defaults = .{ 'k', 0, 0 } },
});

/// Shared by the settings page, shortcut hints and input validation.
pub fn keyName(key: u32) []const u8 {
    const ascii = "!\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`ABCDEFGHIJKLMNOPQRSTUVWXYZ{|}~";
    const fnames = [_][]const u8{ "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12" };
    const keypad = [_][]const u8{ "Num /", "Num *", "Num -", "Num +", "Num Enter", "Num 1", "Num 2", "Num 3", "Num 4", "Num 5", "Num 6", "Num 7", "Num 8", "Num 9", "Num 0", "Num ." };
    const mods = [_][]const u8{ "Ctrl", "Shift", "Alt", "GUI", "Ctrl", "Shift", "Alt", "GUI" };
    return switch (key) {
        8 => "Backspace",
        '\t' => "Tab",
        '\r' => "Enter",
        escape => "Esc",
        ' ' => "Space",
        '!'...'@', '['...'~' => ascii[key - '!' ..][0..1],
        127 => "Delete",
        scan + 57 => "Caps Lock",
        scan + 58...scan + 69 => fnames[key - (scan + 58)],
        scan + 72 => "Pause",
        scan + 73 => "Insert",
        scan + 74 => "Home",
        scan + 75 => "Page Up",
        scan + 77 => "End",
        scan + 78 => "Page Down",
        scan + 79 => "Right",
        scan + 80 => "Left",
        scan + 81 => "Down",
        scan + 82 => "Up",
        scan + 84...scan + 99 => keypad[key - (scan + 84)],
        scan + 224...scan + 231 => mods[key - (scan + 224)],
        else => "",
    };
}

pub const ids = std.enums.values(Id);
pub const Section = enum {
    park_view,
    walking,
    driving,
    helicopter,
    reserve,
    animal,
    missions,

    pub fn shows(self: Section, id: Id) bool {
        const scope = catalog.get(id).scope;
        return switch (self) {
            .park_view => scope & (park | place) != 0,
            .walking => scope & walk != 0,
            .driving => scope & drive != 0,
            .helicopter => scope & fly != 0,
            .reserve => scope & (wild | aim | pack) != 0 and id != .slot_4 and id != .bite,
            // A flyer takes off and lands with the helicopter's keys.
            .animal => scope & beast != 0 or id == .climb or id == .descend,
            .missions => id == .slot_4,
        };
    }

    // The list and its order are fixed. Key choices remain in the player's Set.
    pub fn actions(self: Section) []const Id {
        return switch (self) {
            inline else => |section| comptime blk: {
                @setEvalBranchQuota(5_000);
                var rows: [ids.len]Id = undefined;
                var n: usize = 0;
                for (ids) |id| if (section.shows(id)) {
                    rows[n] = id;
                    n += 1;
                };
                const page = rows[0..n].*;
                break :blk &page;
            },
        };
    }
};

/// Godot exposes a single Control, Alt or Shift key. Accept either side
/// in SDL without leaving an unwanted alternative when it is reassigned.
fn normalize(code: u32) u32 {
    return switch (code) {
        scan + 228...scan + 231 => code - 4,
        else => code,
    };
}

fn checkKey(key: u32) !void {
    if (key == escape) return error.ReservedKey;
    if (keyName(key).len == 0) return error.UnsupportedKey;
}

fn defaults() [ids.len]Keys {
    var out: [ids.len]Keys = undefined;
    for (ids, &out) |id, *row| row.* = catalog.get(id).defaults;
    return out;
}

pub const Legacy = struct { action: u32, key: u32 };

pub const Set = struct {
    entries: [ids.len]Keys = defaults(),

    pub fn bind(self: *Set, id: Id, physical: u32) !void {
        try checkKey(physical);
        const k = normalize(physical);
        // Ctrl+W closes browser tabs. Keep Ctrl for breath, not descent.
        if (browser and id == .descend and k == ctrl) return error.ReservedKey;
        self.entries[@backingInt(id)] = .{ k, 0, 0 };
    }

    pub fn reset(self: *Set, id: Id) void {
        self.entries[@backingInt(id)] = catalog.get(id).defaults;
    }

    pub fn changed(self: *const Set, id: Id) bool {
        return !std.mem.eql(u32, &self.entries[@backingInt(id)], &catalog.get(id).defaults);
    }

    pub fn label(self: *const Set, id: Id) []const u8 {
        return keyName(self.entries[@backingInt(id)][0]);
    }

    pub fn names(self: *const Set, id: Id, buf: []u8) []const u8 {
        var out = std.Io.Writer.fixed(buf);
        for (self.entries[@backingInt(id)], 0..) |k, i| {
            if (k == 0) break;
            if (i != 0) out.writeAll(" or ") catch break;
            out.writeAll(keyName(k)) catch break;
        }
        return out.buffered();
    }

    pub fn hit(self: *const Set, id: Id, code: u32) bool {
        return code != 0 and std.mem.indexOfScalar(u32, &self.entries[@backingInt(id)], normalize(code)) != null;
    }

    pub fn held(self: *const Set, id: Id, comptime down: fn (u32) bool) bool {
        for (self.entries[@backingInt(id)]) |k| {
            if (k == 0) break;
            if (down(k)) return true;
            if (k >= ctrl and k <= scan + 227 and down(k + 4)) return true;
        }
        return false;
    }

    // Catalog order breaks ties when the player binds two actions to one key.
    fn candidates(comptime scope: u16) []const Id {
        const list = comptime blk: {
            @setEvalBranchQuota(5_000);
            var rows: [ids.len]Id = undefined;
            var n: usize = 0;
            for (ids) |id| {
                if (scopes(id) & scope == 0) continue;
                rows[n] = id;
                n += 1;
            }
            break :blk rows[0..n].*;
        };
        return &list;
    }

    /// Resolve physical presses once, before the existing per-mode command
    /// handlers. Their numeric codes are still used by mouse buttons.
    pub fn codeFor(self: *const Set, context: Context, key: u32, inventory: bool) u32 {
        if (key == escape) return escape;
        const actions = if (context == .reserve and inventory)
            candidates(pack)
        else switch (context) {
            inline else => |mode| candidates(@backingInt(mode)),
        };
        for (actions) |id| if (self.hit(id, key)) return catalog.get(id).defaults[0];
        return 0;
    }

    /// Clashes are visible warnings. Assigning a key never edits a second
    /// command; the player can choose which of the two to change.
    pub fn clash(self: *const Set, id: Id) ?Id {
        const scope = scopes(id);
        for (ids) |other| {
            if (id == other or scope & scopes(other) == 0) continue;
            for (self.entries[@backingInt(id)]) |k| {
                if (k == 0) break;
                if (self.hit(other, k)) return other;
            }
        }
        return null;
    }

    fn scopes(id: Id) u16 {
        const s = catalog.get(id).scope;
        return if (s & wild != 0 and id != .slot_3 and id != .slot_4) s | pack else s;
    }

    pub fn validate(self: *const Set) !void {
        for (self.entries) |keys| {
            try checkKey(keys[0]);
            for (keys, 0..) |k, i| {
                if (k == 0) continue;
                try checkKey(k);
                if (normalize(k) != k) return error.UnsupportedKey;
                if (i > 0 and (keys[i - 1] == 0 or std.mem.indexOfScalar(u32, keys[0..i], k) != null)) return error.DuplicateKey;
            }
        }
    }

    /// Earlier standalone builds saved physical substitutions. Expand them
    /// once across all the actions which formerly used each default key.
    pub fn migrate(self: *Set, substitutions: []const Legacy) !void {
        for (substitutions, 0..) |pair, i| {
            try checkKey(pair.action);
            try checkKey(pair.key);
            for (substitutions[0..i]) |prior| if (pair.action == prior.action) return error.DuplicateAction;
        }
        for (&self.entries) |*row| {
            var keys: Keys = @splat(0);
            var n: usize = 0;
            for (row.*) |old| {
                if (old == 0) break;
                var k = old;
                for (substitutions) |pair| if (normalize(pair.action) == old) {
                    k = normalize(pair.key);
                    break;
                };
                if (std.mem.indexOfScalar(u32, &keys, k) != null) continue;
                keys[n] = k;
                n += 1;
            }
            row.* = keys;
        }
    }
};

comptime {
    // Run the same context-aware checks as the settings page for this target.
    @setEvalBranchQuota(300_000);
    const b = Set{};
    b.validate() catch |err| @compileError("Invalid default binding: " ++ @errorName(err));
    // New defaults must also obey the target's interactive rebinding rules.
    var probe = b;
    for (ids) |id| {
        for (catalog.get(id).defaults) |key| {
            if (key == 0) break;
            probe.bind(id, key) catch |err| @compileError("Invalid default for " ++ @tagName(id) ++ ": " ++ @errorName(err));
        }
        if (b.clash(id)) |other| @compileError("Default binding conflict: " ++ @tagName(id) ++ " and " ++ @tagName(other));
        for (std.enums.values(Section)) |group| {
            if (group.shows(id)) break;
        } else @compileError("No controls page for " ++ @tagName(id));
    }
}

test "controls pages retain catalog order and contextual membership" {
    for (std.enums.values(Section)) |section| {
        const page = section.actions();
        var n: usize = 0;
        for (ids) |id| if (section.shows(id)) {
            try std.testing.expectEqual(id, page[n]);
            n += 1;
        };
        try std.testing.expectEqual(n, page.len);
    }
}

test "input dispatch keeps binding precedence and reserve inventory overrides" {
    const t = std.testing;
    var b = Set{};
    try b.bind(.pause, 'w');
    try t.expectEqual(' ', b.codeFor(.park_view, 'w', true));
    try t.expectEqual('w', b.codeFor(.walking, 'w', false));
    try b.bind(.slot_3, '9');
    try b.bind(.slot_4, '0');
    try b.bind(.pack_fence, '0');
    try t.expectEqual('3', b.codeFor(.reserve, '9', false));
    try t.expectEqual(0, b.codeFor(.reserve, '9', true));
    try t.expectEqual('4', b.codeFor(.reserve, '0', false));
    try t.expectEqual('3', b.codeFor(.reserve, '0', true));
    try t.expectEqual(escape, b.codeFor(.reserve, escape, true));
}

test "independent pressed and held controls have no hidden physical defaults" {
    const t = std.testing;
    var b = Set{};
    try b.bind(.gun, 'p');
    try b.bind(.bite, 'i');
    try t.expectEqual('p', b.codeFor(.park_view, 'p', false));
    try t.expectEqual('g', b.codeFor(.flying, 'p', false));
    try t.expectEqual(0, b.codeFor(.flying, 'g', false));
    try t.expectEqual('g', b.codeFor(.park_view, 'g', false));
    try t.expectEqual(Id.inventory, b.clash(.bite).?);
    try t.expectEqual(null, b.clash(.gun));
    try b.bind(.inventory, 'v');
    try t.expectEqual('g', b.codeFor(.reserve, 'i', false));
    try t.expectEqual('e', b.codeFor(.walking, 'e', false));
    try t.expectEqual(0, b.codeFor(.reserve, 'e', false));
    // An animal's keys are its own: E inspects wherever the pack key went.
    try t.expectEqual('e', b.codeFor(.animal, 'e', false));
    try t.expectEqual(0, b.codeFor(.animal, 'n', false));
    try b.bind(.inspect, 'k');
    try t.expectEqual('e', b.codeFor(.animal, 'k', false));
    try t.expectEqual(0, b.codeFor(.animal, 'e', false));
    const right_control = struct {
        fn down(k: u32) bool {
            return k == ctrl + 4;
        }
    }.down;
    try t.expect(b.held(.run, right_control));
    try b.bind(.run, '9');
    try t.expect(!b.held(.run, right_control));
    try t.expect(b.held(.breath, right_control));
    try t.expect(b.held(.descend, right_control));
    try b.bind(.forward, '9');
    try t.expect(!b.hit(.forward, scan + 82));
    b.reset(.forward);
    try t.expect(b.hit(.forward, scan + 82));
    try t.expectError(error.ReservedKey, b.bind(.forward, escape));
    try t.expectError(error.UnsupportedKey, b.bind(.forward, 0));
}
