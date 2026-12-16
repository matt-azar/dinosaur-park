//! Local viewer preferences. Bindings use SDL3 keycodes, not scancodes, so
//! both window events and translated held keys respect the keyboard layout.
//! The headless build can read these records without SDL installed.
const std = @import("std");

const scan = 1 << 30;
const escape = 27;
const quick_save = scan + 62;
const quick_load = scan + 66;
const Action = struct { title: []const u8, key: u32 };

// A key's meaning can depend on the open window. Keep those commands on
// the same binding and give each alternate key its own editable slot.
pub const actions = [_]Action{
    .{ .title = "Pause or resume", .key = ' ' },
    .{ .title = "Normal speed", .key = '1' },
    .{ .title = "Double speed", .key = '2' },
    .{ .title = "Quadruple speed", .key = '4' },
    .{ .title = "Step one tick", .key = '.' },
    .{ .title = "Finances", .key = 'f' },
    .{ .title = "Guests", .key = 'g' },
    .{ .title = "Staff", .key = 'j' },
    .{ .title = "Next person", .key = 'n' },
    .{ .title = "Next tool or animal", .key = '\t' },
    .{ .title = "Previous selection", .key = 8 },
    .{ .title = "Landscape", .key = 'b' },
    .{ .title = "Construction", .key = 'c' },
    .{ .title = "Apply tool", .key = '\r' },
    .{ .title = "Rotate", .key = 'r' },
    .{ .title = "Hatch a dinosaur", .key = 'i' },
    .{ .title = "Move a building", .key = 'v' },
    .{ .title = "Demolish", .key = 'x' },
    .{ .title = "Open or close park", .key = 'o' },
    .{ .title = "Landing or borrow", .key = 'l' },
    .{ .title = "Repay loan", .key = 'p' },
    .{ .title = "Map overview", .key = 'm' },
    .{ .title = "Reset camera", .key = scan + 74 },
    .{ .title = "Hide or show HUD", .key = 'h' },
    .{ .title = "Pan forward", .key = 'w' },
    .{ .title = "Pan back", .key = 's' },
    .{ .title = "Pan left", .key = 'a' },
    .{ .title = "Pan right", .key = 'd' },
    .{ .title = "Turn left", .key = 'q' },
    .{ .title = "Turn right", .key = 'e' },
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
    if (key == escape or key == quick_save or key == quick_load) return error.ReservedKey;
    if (keyName(key).len == 0) return error.UnsupportedKey;
}

const filename = "preferences.json";
const max_bytes = 4096;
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
    quality: u8 = 1,
    stats: bool = false,
    bindings: []const Binding,
};

pub const Preferences = struct {
    scale: f32 = 1,
    minimap: bool = true,
    autosave: bool = true,
    labels: bool = true,
    quality: u8 = 1,
    stats: bool = false,
    keys: [actions.len]u32 = defaults(),

    pub fn canonical(self: *const Preferences, key: u32) u32 {
        if (key == escape or key == quick_save or key == quick_load) return key;
        for (self.keys, actions) |k, action| if (key == k) return action.key;
        return 0;
    }

    pub fn physical(self: *const Preferences, key: u32) u32 {
        return self.keys[indexOf(key) orelse return key];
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

    fn validate(self: *const Preferences) !void {
        if (self.quality >= presets.len) return error.InvalidQuality;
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
            .quality = file.quality,
            .stats = file.stats,
        };
        var seen: [actions.len]bool = @splat(false);
        for (file.bindings) |b| {
            const i = indexOf(b.action) orelse return error.UnknownAction;
            if (seen[i]) return error.DuplicateAction;
            seen[i] = true;
            result.keys[i] = b.key;
        }
        // Early profiles allowed F9. Reclaim it for quick load, swapping
        // the displaced binding onto its own default without losing others.
        if (std.mem.indexOfScalar(u32, &result.keys, quick_load)) |i| {
            var replacement = actions[i].key;
            for (0..actions.len) |_| {
                const owner = std.mem.indexOfScalar(u32, &result.keys, replacement) orelse break;
                replacement = actions[owner].key;
            }
            result.keys[i] = replacement;
        }
        try result.validate();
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
            .quality = self.quality,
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
    try p.bind(indexOf('s').?, 'k');
    try t.expectEqual(0, p.canonical('w'));
    try t.expectEqualStrings("K", keyName(p.physical('s')));
    try t.expectError(error.ReservedKey, p.bind(0, escape));
    try t.expectError(error.ReservedKey, p.bind(0, quick_save));
    try t.expectError(error.ReservedKey, p.bind(0, quick_load));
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
    try t.expectEqualDeep(Preferences{ .scale = 1.15, .minimap = false, .autosave = false }, p);
    p.quality = 3;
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
