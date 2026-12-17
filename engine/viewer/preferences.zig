//! Local viewer preferences. Bindings use SDL3 keycodes, not scancodes, so
//! both window events and translated held keys respect the keyboard layout.
//! The headless build can read these records without SDL installed.
const std = @import("std");

pub const Distance = enum { meters, yards, feet };
pub const Height = enum { meters, feet };
fn distance(meters: f64, unit: anytype) struct { value: f64, label: []const u8 } {
    const feet = unit == .feet;
    const yards = if (comptime @TypeOf(unit) == Distance) unit == .yards else false;
    const factor: f64 = if (feet) 1.0 / 0.3048 else if (yards) 1.0 / 0.9144 else 1;
    const label: []const u8 = if (feet) "ft" else if (yards) "yd" else "m";
    return .{ .value = meters * factor, .label = label };
}

pub fn length(buf: []u8, meters: f64, unit: anytype) []const u8 {
    const d = distance(meters, unit);
    return std.fmt.bufPrint(buf, "{d:.1} {s}", .{ d.value, d.label }) catch "";
}

/// Units.dist rounds to the selected display unit. This matters for the
/// collar signal, which deliberately gives only a rough distance.
pub fn steppedDistance(buf: []u8, meters: f64, unit: Distance, step: u16) []const u8 {
    const d = distance(meters, unit);
    const size: f64 = @floatFromInt(@max(step, 1));
    const n: u64 = @intFromFloat(@round(@abs(d.value) / size) * size);
    const sign: []const u8 = if (d.value < 0 and n != 0) "-" else "";
    if (n >= 1000) return std.fmt.bufPrint(buf, "{s}{d},{d:0>3} {s}", .{ sign, n / 1000, n % 1000, d.label }) catch "";
    return std.fmt.bufPrint(buf, "{s}{d} {s}", .{ sign, n, d.label }) catch "";
}

test "collar distance rounds after converting to the selected units" {
    const t = std.testing;
    var buf: [32]u8 = undefined;
    try t.expectEqualStrings("150 m", steppedDistance(&buf, 173, .meters, 50));
    try t.expectEqualStrings("200 yd", steppedDistance(&buf, 173, .yards, 50));
    try t.expectEqualStrings("550 ft", steppedDistance(&buf, 173, .feet, 50));
    try t.expectEqualStrings("190 ft", steppedDistance(&buf, 58, .feet, 5));
    try t.expectEqualStrings("1,050 ft", steppedDistance(&buf, 320, .feet, 1));
}
const scan = 1 << 30;
const escape = 27;
const quick_save = scan + 62;
const quick_load = scan + 66;
const Action = struct { title: []const u8, key: u32 };

// A key's meaning can depend on the open window. Keep those commands on
// the same binding and give each alternate key its own editable slot.
pub const actions = [_]Action{
    .{ .title = "Pause or jump", .key = ' ' },
    .{ .title = "Normal speed or rifle", .key = '1' },
    .{ .title = "Fast or axe", .key = '2' },
    .{ .title = "Fastest, spear or fence", .key = '3' },
    .{ .title = "Walk mode", .key = '\t' },
    .{ .title = "Dave’s advice", .key = 'n' },
    .{ .title = "Map", .key = 'm' },
    .{ .title = "Quick save", .key = quick_save },
    .{ .title = "Quick load", .key = quick_load },
    .{ .title = "Show frame rate", .key = scan + 60 },
    .{ .title = "Hide or show interface", .key = scan + 58 },
    .{ .title = "Forward", .key = 'w' },
    .{ .title = "Back", .key = 's' },
    .{ .title = "Left", .key = 'a' },
    .{ .title = "Right", .key = 'd' },
    .{ .title = "Turn left", .key = 'q' },
    .{ .title = "Turn right or drive", .key = 'e' },
    .{ .title = "Tilt down or lie down", .key = 'z' },
    .{ .title = "Tilt up or crouch", .key = 'c' },
    .{ .title = "Top down or change view", .key = 'v' },
    .{ .title = "Reset camera", .key = scan + 74 },
    .{ .title = "Inspect or open pack", .key = 'i' },
    .{ .title = "Path", .key = 'p' },
    .{ .title = "Road, rotate or reload", .key = 'r' },
    .{ .title = "Fence or interact", .key = 'f' },
    .{ .title = "High fence or call pilot", .key = 'h' },
    .{ .title = "Tour track", .key = 'k' },
    .{ .title = "Trees or drink", .key = 't' },
    .{ .title = "Rocks, gun or bite", .key = 'g' },
    .{ .title = "Raise ground", .key = 'u' },
    .{ .title = "Lower ground", .key = 'j' },
    .{ .title = "Level ground", .key = 'l' },
    .{ .title = "Dig a pond", .key = 'o' },
    .{ .title = "Bulldoze or eat", .key = 'x' },
    .{ .title = "Bulldoze (alt)", .key = 127 },
    .{ .title = "Measure", .key = 'b' },
    .{ .title = "Run / hold breath", .key = scan + 224 },
    .{ .title = "Toggle running (alt)", .key = scan + 57 },
    .{ .title = "Toggle running (alt)", .key = scan + 228 },
    .{ .title = "Crouch while held", .key = scan + 225 },
    .{ .title = "Crouch while held (alt)", .key = scan + 229 },
    .{ .title = "Free pointer", .key = scan + 226 },
    .{ .title = "Tilt down (alt)", .key = scan + 75 },
    .{ .title = "Tilt up (alt)", .key = scan + 78 },
    .{ .title = "Apply tool", .key = '\r' },
    .{ .title = "Previous selection", .key = 8 },
    .{ .title = "Step one tick", .key = '.' },
    .{ .title = "Next animal", .key = 'y' },
    .{ .title = "Darts / pack gate", .key = '4' },
    .{ .title = "Pack fire", .key = '5' },
    .{ .title = "Pack cabin", .key = '6' },
    .{ .title = "Pack lookout", .key = '7' },
    .{ .title = "Pack snare", .key = '8' },
    .{ .title = "Dinosaurs", .key = scan + 61 },
    .{ .title = "Finances", .key = scan + 63 },
    .{ .title = "Staff", .key = scan + 64 },
    .{ .title = "Guests", .key = scan + 65 },
    .{ .title = "Zoom in or increase", .key = '=' },
    .{ .title = "Zoom out or decrease", .key = '-' },
    .{ .title = "Pan forward (alt)", .key = scan + 82 },
    .{ .title = "Pan back (alt)", .key = scan + 81 },
    .{ .title = "Pan left (alt)", .key = scan + 80 },
    .{ .title = "Pan right (alt)", .key = scan + 79 },
    .{ .title = "Apply tool (alt)", .key = scan + 88 },
    .{ .title = "Increase", .key = '+' },
    .{ .title = "Increase (alt)", .key = scan + 87 },
    .{ .title = "Decrease (alt)", .key = scan + 86 },
};

/// Shared by the settings page, shortcut hints and input validation.
pub fn keyName(key: u32) []const u8 {
    const ascii = "!\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`ABCDEFGHIJKLMNOPQRSTUVWXYZ{|}~";
    const fnames = [_][]const u8{ "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12" };
    const keypad = [_][]const u8{ "Num /", "Num *", "Num -", "Num +", "Num Enter", "Num 1", "Num 2", "Num 3", "Num 4", "Num 5", "Num 6", "Num 7", "Num 8", "Num 9", "Num 0", "Num ." };
    const mods = [_][]const u8{ "Left Ctrl", "Left Shift", "Left Alt", "Left GUI", "Right Ctrl", "Right Shift", "Right Alt", "Right GUI" };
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

fn indexOf(key: u32) ?usize {
    for (actions, 0..) |a, i| if (a.key == key) return i;
    return null;
}

fn defaults() [actions.len]u32 {
    var keys: [actions.len]u32 = undefined;
    for (actions, &keys) |a, *k| k.* = a.key;
    return keys;
}

fn checkKey(key: u32) !void {
    if (key == escape) return error.ReservedKey;
    if (keyName(key).len == 0) return error.UnsupportedKey;
}

const filename = "preferences.json";
const max_bytes = 8192;
// Store only changes, addressed by the stable default key. Adding an action
// or reordering the menu must never shift a player's saved bindings.
const Binding = struct { action: u32, key: u32 };
pub const presets = [_][]const u8{ "Low", "Medium", "High", "Ultra" };

const File = struct {
    version: u8,
    scale: f32,
    minimap: bool,
    autosave: bool,
    labels: bool,
    island_size: u32 = 128,
    quality: u8 = 1,
    custom: bool = false,
    render_scale: u8 = 2,
    msaa: u8 = 0,
    glow: bool = false,
    shadow: u8 = 1,
    clutter: u8 = 1,
    view_range: u8 = 1,
    surface: u8 = 1,
    night: u8 = 1,
    first: bool = false,
    audio: @import("../sound.zig").Settings = .{},
    dist_unit: Distance = .meters,
    height_unit: Height = .meters,
    stats: bool = false,
    bindings: []const Binding,
};

pub const Preferences = struct {
    scale: f32 = 1,
    minimap: bool = true,
    autosave: bool = true,
    labels: bool = false,
    island_size: u32 = 128,
    quality: u8 = 1,
    custom: bool = false,
    render_scale: u8 = 2,
    msaa: u8 = 0,
    glow: bool = false,
    shadow: u8 = 1,
    clutter: u8 = 1,
    view_range: u8 = 1,
    surface: u8 = 1,
    night: u8 = 1,
    first: bool = false,
    audio: @import("../sound.zig").Settings = .{},
    dist_unit: Distance = .meters,
    height_unit: Height = .meters,
    stats: bool = false,
    keys: [actions.len]u32 = defaults(),

    pub fn canonical(self: *const Preferences, key: u32) u32 {
        if (key == escape) return key;
        for (self.keys, actions) |k, action| if (key == k) return action.key;
        return 0;
    }

    pub fn physical(self: *const Preferences, key: u32) u32 {
        return self.keys[indexOf(key) orelse return key];
    }

    pub fn label(self: *const Preferences, code: u32) []const u8 {
        return keyName(self.physical(code));
    }

    /// Forage and station targets share the default interact prefix.
    /// Keep non-interactive messages such as a seawater warning intact.
    pub fn useHint(self: *const Preferences, buf: []u8, hint: []const u8) []const u8 {
        if (!std.mem.startsWith(u8, hint, "F   ")) return hint;
        return std.fmt.bufPrint(buf, "{s}{s}", .{ self.label('f'), hint[1..] }) catch hint;
    }

    pub fn bind(self: *Preferences, index: usize, key: u32) !void {
        if (index >= self.keys.len) return error.UnknownAction;
        try checkKey(key);
        // Swapping, including a no-op swap, keeps every command reachable.
        for (&self.keys) |*k| {
            if (k.* == key) {
                k.* = self.keys[index];
                break;
            }
        }
        self.keys[index] = key;
    }

    pub fn reset(self: *Preferences) void {
        self.keys = defaults();
    }

    /// Night brightness and the FPS display are independent of the preset.
    pub fn preset(self: *Preferences, index: u8) void {
        std.debug.assert(index < presets.len);
        self.quality = index;
        self.custom = false;
        self.render_scale = if (index == 0) 1 else 2;
        self.msaa = index -| 1;
        self.glow = index >= 2;
        self.shadow = index;
        self.clutter = index;
        self.view_range = index;
        self.surface = index;
    }

    fn validate(self: *const Preferences) !void {
        if (!self.audio.valid()) return error.InvalidVolume;
        if (@max(self.quality, self.shadow, self.clutter, self.view_range, self.surface, self.night) >= presets.len)
            return error.InvalidQuality;
        if (self.render_scale > 3 or self.msaa > 2) return error.InvalidQuality;
        switch (self.island_size) {
            128, 192, 256, 384 => {},
            else => return error.InvalidIslandSize,
        }
        if (!(self.scale >= 0.5 and self.scale <= 2.0)) return error.InvalidScale;
        for (self.keys, 0..) |k, i| {
            try checkKey(k);
            if (std.mem.indexOfScalar(u32, self.keys[0..i], k) != null) return error.DuplicateKey;
        }
    }

    pub fn load(io: std.Io, dir: std.Io.Dir) !Preferences {
        var bytes: [max_bytes + 1]u8 = undefined;
        const src = dir.readFile(io, filename, &bytes) catch |err| switch (err) {
            error.FileNotFound => return .{},
            else => return err,
        };
        if (src.len > max_bytes) return error.PreferencesTooLarge;
        var scratch: [16384]u8 = undefined;
        var allocator = std.heap.FixedBufferAllocator.init(&scratch);
        const file = try std.json.parseFromSliceLeaky(File, allocator.allocator(), src, .{});
        if (file.version != 1) return error.UnknownPreferencesVersion;
        var result: Preferences = .{
            .scale = file.scale,
            .minimap = file.minimap,
            .autosave = file.autosave,
            .labels = file.labels,
            .island_size = file.island_size,
            .quality = file.quality,
            .custom = file.custom,
            .render_scale = file.render_scale,
            .msaa = file.msaa,
            .glow = file.glow,
            .shadow = file.shadow,
            .clutter = file.clutter,
            .view_range = file.view_range,
            .surface = file.surface,
            .night = file.night,
            .first = file.first,
            .audio = file.audio,
            .dist_unit = file.dist_unit,
            .height_unit = file.height_unit,
            .stats = file.stats,
        };
        var seen: [actions.len]bool = @splat(false);
        for (file.bindings) |b| {
            const i = indexOf(b.action) orelse return error.UnknownAction;
            if (seen[i]) return error.DuplicateAction;
            seen[i] = true;
            result.keys[i] = b.key;
        }
        try result.validate();
        // Profiles saved before individual controls stored only quality.
        if (!result.custom) result.preset(result.quality);
        return result;
    }

    pub fn save(self: *const Preferences, io: std.Io, dir: std.Io.Dir) !void {
        try self.validate();
        var changed: [actions.len]Binding = undefined;
        var n: usize = 0;
        for (self.keys, actions) |key, action| {
            if (key == action.key) continue;
            changed[n] = .{ .action = action.key, .key = key };
            n += 1;
        }
        var bytes: [max_bytes]u8 = undefined;
        var out: std.Io.Writer = .fixed(&bytes);
        try std.json.Stringify.value(File{
            .version = 1,
            .scale = self.scale,
            .minimap = self.minimap,
            .autosave = self.autosave,
            .labels = self.labels,
            .island_size = self.island_size,
            .quality = self.quality,
            .custom = self.custom,
            .render_scale = self.render_scale,
            .msaa = self.msaa,
            .glow = self.glow,
            .shadow = self.shadow,
            .clutter = self.clutter,
            .view_range = self.view_range,
            .surface = self.surface,
            .night = self.night,
            .first = self.first,
            .audio = self.audio,
            .dist_unit = self.dist_unit,
            .height_unit = self.height_unit,
            .stats = self.stats,
            .bindings = changed[0..n],
        }, .{}, &out);
        var file = try dir.createFileAtomic(io, filename, .{ .replace = true });
        defer file.deinit(io);
        try file.file.writeStreamingAll(io, out.buffered());
        try file.file.sync(io);
        try file.replace(io);
    }
};

test "key conflicts swap, freed keys stay inactive, reset leaves other preferences alone" {
    const t = std.testing;
    var p = Preferences{ .labels = false };
    for (actions) |a| {
        try t.expectEqual(a.key, p.canonical(p.physical(a.key)));
        try t.expect(keyName(a.key).len != 0);
    }
    try p.bind(indexOf('w').?, 's');
    try t.expectEqual('w', p.canonical('s'));
    try t.expectEqual('s', p.canonical('w'));
    try p.bind(indexOf('s').?, ';');
    try t.expectEqual(0, p.canonical('w'));
    try t.expectEqualStrings(";", keyName(p.physical('s')));
    try t.expectError(error.ReservedKey, p.bind(0, escape));
    try p.bind(0, quick_save);
    try t.expectEqual(quick_save, p.canonical(32));
    try p.bind(0, quick_load);
    try t.expectEqual(32, p.canonical(quick_load));
    try t.expectError(error.UnsupportedKey, p.bind(0, 0));
    p.reset();
    try t.expectEqual('s', p.physical('s'));
    try t.expect(!p.labels);
}

test "a full remap survives a restart, bad settings cannot replace the profile" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try t.expectEqualDeep(Preferences{}, try Preferences.load(t.io, tmp.dir));
    try tmp.dir.writeFile(t.io, .{
        .sub_path = filename,
        .data =
        \\{"version":1,"scale":1.15,"minimap":false,"autosave":false,"labels":true,"bindings":[]}
        ,
    });
    var p = try Preferences.load(t.io, tmp.dir);
    try t.expectEqualDeep(Preferences{ .scale = 1.15, .minimap = false, .autosave = false, .labels = true }, p);
    p.island_size = 384;
    p.preset(3);
    p.stats = true;
    for (0..actions.len - 1) |i| try p.bind(i, actions[i + 1].key);
    try p.save(t.io, tmp.dir);
    try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
    p.reset();
    try p.save(t.io, tmp.dir);
    try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
    var bad = p;
    bad.quality = presets.len;
    try t.expectError(error.InvalidQuality, bad.save(t.io, tmp.dir));
    bad = p;
    bad.scale = std.math.nan(f32);
    try t.expectError(error.InvalidScale, bad.save(t.io, tmp.dir));
    try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
    try tmp.dir.writeFile(t.io, .{ .sub_path = filename, .data = "{" });
    try t.expectError(error.UnexpectedEndOfInput, Preferences.load(t.io, tmp.dir));
}

test "older presets populate detail controls and custom graphics survive restart" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(t.io, .{
        .sub_path = filename,
        .data =
        \\{"version":1,"scale":1,"minimap":true,"autosave":true,"labels":true,"quality":2,"stats":true,"bindings":[]}
        ,
    });
    var p = try Preferences.load(t.io, tmp.dir);
    try t.expectEqualDeep(Preferences{
        .quality = 2,
        .glow = true,
        .msaa = 1,
        .shadow = 2,
        .clutter = 2,
        .view_range = 2,
        .surface = 2,
        .stats = true,
        .labels = true,
    }, p);
    p.custom = true;
    p.quality = 0;
    p.render_scale = 3;
    p.msaa = 2;
    p.shadow = 0;
    p.clutter = 1;
    p.view_range = 3;
    p.night = 3;
    try p.save(t.io, tmp.dir);
    try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
    p.msaa = 3;
    try t.expectError(error.InvalidQuality, p.save(t.io, tmp.dir));
    p.preset(0);
    try t.expect(p.render_scale == 1 and p.msaa == 0 and !p.glow);
    p.render_scale = 4;
    try t.expectError(error.InvalidQuality, p.save(t.io, tmp.dir));
    p.preset(3);
    try t.expect(p.render_scale == 2 and p.msaa == 2 and p.glow);
    p.surface = 4;
    try t.expectError(error.InvalidQuality, p.save(t.io, tmp.dir));
    p.preset(1);
    try t.expectEqualDeep(Preferences{ .night = 3, .stats = true, .labels = true }, p);
}
