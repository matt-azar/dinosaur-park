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

/// The survey tool keeps tenths below 100 displayed units, then
/// uses the same rounded and grouped value as the rest of the HUD.
pub fn surveyLength(buf: []u8, meters: f64, unit: anytype) []const u8 {
    const d = distance(meters, unit);
    if (@abs(d.value) < 100) return length(buf, meters, unit);
    return roundedDistance(buf, d.value, d.label, 1);
}

/// Units.dist rounds to the selected display unit. This matters for the
/// collar signal, which deliberately gives only a rough distance.
pub fn steppedDistance(buf: []u8, meters: f64, unit: Distance, step: u16) []const u8 {
    const d = distance(meters, unit);
    return roundedDistance(buf, d.value, d.label, step);
}

fn roundedDistance(buf: []u8, value: f64, label: []const u8, step: u16) []const u8 {
    const size: f64 = @floatFromInt(@max(step, 1));
    const n: u64 = @intFromFloat(@round(@abs(value) / size) * size);
    const sign: []const u8 = if (value < 0 and n != 0) "-" else "";
    if (n >= 1000) return std.fmt.bufPrint(buf, "{s}{d},{d:0>3} {s}", .{ sign, n / 1000, n % 1000, label }) catch "";
    return std.fmt.bufPrint(buf, "{s}{d} {s}", .{ sign, n, label }) catch "";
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
const keys = @import("../bindings.zig");
const filename = "preferences.json";
const max_bytes = 8192;

pub const presets = [_][]const u8{ "Low", "Medium", "High", "Ultra" };

/// 3D resolution steps in eighths of the window: 50%, 75%, 87.5%, 100%,
/// 125%. Medium renders at 87.5% (Matt, 2026-12-19, performance audit
/// choice 2). Profiles before version 4 stored quarters without 87.5%.
pub const render_eighths = [_]u32{ 4, 6, 7, 8, 10 };
pub const render_labels = [render_eighths.len][]const u8{ "50%", "75%", "87.5%", "100%", "125%" };

pub fn renderScale(index: u8) f32 {
    return @as(f32, @floatFromInt(render_eighths[@min(index, render_eighths.len - 1)])) / 8;
}

const File = struct {
    version: u8,
    scale: f32,
    minimap: bool,
    autosave: bool,
    labels: bool,
    island_size: u32 = 256,
    quality: u8 = 1,
    custom: bool = false,
    render_scale: u8 = 2,
    msaa: u8 = 0,
    glow: bool = false,
    shadow: u8 = 1,
    clutter: u8 = 1,
    view_range: u8 = 1,
    surface: u8 = 1,
    water: u8 = 1,
    effects: bool = true,
    night: u8 = 1,
    first: bool = false,
    audio: @import("../../presentation/audio/sound.zig").Settings = .{},
    dist_unit: Distance = .meters,
    height_unit: Height = .meters,
    stats: bool = false,
    bindings: []const keys.Legacy = &.{},
    shortcuts: []const Stored = &.{},
};

// Actions are stored by name. A retired action in an older file is skipped,
// so one changed key does not throw away the rest of the preferences.
const Stored = struct { action: []const u8, keys: [3]u32 };
const retired = [_][]const u8{"crouch_hold"}; // Shift joined "Crouch or stand", 2026-12-20.

// The version and both binding formats need explicit migration logic.
const settings = [_][]const u8{
    "scale",       "minimap", "autosave",     "labels",  "island_size",
    "quality",     "custom",  "render_scale", "msaa",    "glow",
    "shadow",      "clutter", "view_range",   "surface", "night",
    "water",       "effects", "first",        "audio",   "dist_unit",
    "height_unit", "stats",
};
comptime {
    const special = [_][]const u8{ "version", "bindings", "shortcuts" };
    var seen: [std.meta.fieldNames(File).len]bool = @splat(false);
    for (settings ++ special) |name| {
        const i = std.meta.fieldIndex(File, name) orelse @compileError("Unknown preference: " ++ name);
        if (seen[i]) @compileError("Duplicate preference: " ++ name);
        seen[i] = true;
    }
    for (seen) |classified| if (!classified) @compileError("Unclassified preference");
    for (settings) |name| {
        if (@FieldType(File, name) != @FieldType(Preferences, name))
            @compileError("Mismatched preference: " ++ name);
    }
}

pub const Preferences = struct {
    scale: f32 = 1,
    minimap: bool = true,
    autosave: bool = true,
    labels: bool = false,
    island_size: u32 = 256,
    quality: u8 = 1,
    custom: bool = false,
    render_scale: u8 = 2,
    msaa: u8 = 0,
    glow: bool = false,
    shadow: u8 = 1,
    clutter: u8 = 1,
    view_range: u8 = 1,
    surface: u8 = 1,
    water: u8 = 1,
    effects: bool = true,
    night: u8 = 1,
    first: bool = false,
    audio: @import("../../presentation/audio/sound.zig").Settings = .{},
    dist_unit: Distance = .meters,
    height_unit: Height = .meters,
    stats: bool = false,
    shortcuts: keys.Set = .{},

    pub fn label(self: *const Preferences, action: keys.Id) []const u8 {
        return self.shortcuts.label(action);
    }

    /// Forage and station targets share the default interact prefix.
    /// Keep non-interactive messages such as a seawater warning intact.
    pub fn useHint(self: *const Preferences, buf: []u8, hint: []const u8) []const u8 {
        if (!std.mem.startsWith(u8, hint, "F   ")) return hint;
        return std.fmt.bufPrint(buf, "{s}{s}", .{ self.label(.use), hint[1..] }) catch hint;
    }

    /// Night brightness and the FPS display are independent of the preset.
    pub fn preset(self: *Preferences, index: u8) void {
        std.debug.assert(index < presets.len);
        self.quality = index;
        self.custom = false;
        self.render_scale = switch (index) {
            0 => 1,
            1 => 2,
            else => 3,
        };
        self.msaa = index -| 1;
        self.glow = index >= 2;
        self.shadow = index;
        self.clutter = index;
        self.view_range = index;
        self.surface = index;
        self.water = index;
        self.effects = index != 0;
    }

    /// Model detail uniquely identifies the only preset that can match.
    /// Changing an option back clears Custom without resetting other choices.
    pub fn rematch(self: *Preferences) void {
        var candidate = Preferences{};
        candidate.preset(self.quality);
        inline for (.{ "render_scale", "msaa", "glow", "shadow", "clutter", "view_range", "surface", "water", "effects" }) |name| {
            if (@field(self, name) != @field(candidate, name)) {
                self.custom = true;
                return;
            }
        }
        self.custom = false;
    }

    fn validate(self: *const Preferences) !void {
        if (!self.audio.valid()) return error.InvalidVolume;
        if (@max(self.quality, self.shadow, self.clutter, self.view_range, self.surface, self.water, self.night) >= presets.len)
            return error.InvalidQuality;
        if (self.render_scale >= render_eighths.len or self.msaa > 2) return error.InvalidQuality;
        switch (self.island_size) {
            128, 192, 256, 384, 768 => {},
            else => return error.InvalidIslandSize,
        }
        if (!(self.scale >= 0.5 and self.scale <= 2.0)) return error.InvalidScale;
        try self.shortcuts.validate();
    }

    pub fn load(io: std.Io, dir: std.Io.Dir) !Preferences {
        return loadForDevice(io, dir, "");
    }

    /// Use the tested 1660 class and newer desktop graphics on first
    /// run. Unknown and software adapters keep the portable preset.
    pub fn loadForDevice(io: std.Io, dir: std.Io.Dir, gpu: []const u8) !Preferences {
        var bytes: [max_bytes + 1]u8 = undefined;
        const src = dir.readFile(io, filename, &bytes) catch |err| switch (err) {
            error.FileNotFound => {
                var p = Preferences{};
                for ([_][]const u8{ "GeForce GTX 1660", "GeForce RTX", "Radeon RX 6", "Radeon RX 7", "Radeon RX 9" }) |name| {
                    if (std.mem.indexOf(u8, gpu, name) != null) {
                        p.preset(2);
                        break;
                    }
                }
                return p;
            },
            else => return err,
        };
        if (src.len > max_bytes) return error.PreferencesTooLarge;
        var scratch: [32768]u8 = undefined;
        var allocator = std.heap.FixedBufferAllocator.init(&scratch);
        const file = try std.json.parseFromSliceLeaky(File, allocator.allocator(), src, .{});
        if (file.version < 1 or file.version > 4) return error.UnknownPreferencesVersion;
        var result: Preferences = .{};
        inline for (settings) |name| @field(result, name) = @field(file, name);
        if (file.version == 1) {
            try result.shortcuts.migrate(file.bindings);
        } else {
            var seen: [keys.ids.len]bool = @splat(false);
            for (file.shortcuts) |entry| {
                const action = std.meta.stringToEnum(keys.Id, entry.action) orelse {
                    for (retired) |name| {
                        if (std.mem.eql(u8, name, entry.action)) break;
                    } else return error.UnknownAction;
                    continue;
                };
                const i = @backingInt(action);
                if (seen[i]) return error.DuplicateAction;
                seen[i] = true;
                result.shortcuts.entries[i] = entry.keys;
            }
        }
        if (file.version < 3) {
            // The old Grass and water control set both shader levels.
            result.water = result.surface;
            result.effects = result.quality != 0;
        }
        // Version 4 put 87.5% between 75% and 100%.
        if (file.version < 4 and result.render_scale >= 2) result.render_scale += 1;
        try result.validate();
        if (result.custom) {
            result.rematch();
        } else {
            // Profiles saved before individual controls stored only quality.
            result.preset(result.quality);
        }
        return result;
    }

    pub fn save(self: *const Preferences, io: std.Io, dir: std.Io.Dir) !void {
        try self.validate();
        var changed: [keys.ids.len]Stored = undefined;
        var n: usize = 0;
        for (keys.ids, self.shortcuts.entries) |id, bindings| {
            if (!self.shortcuts.changed(id)) continue;
            changed[n] = .{ .action = @tagName(id), .keys = bindings };
            n += 1;
        }
        var bytes: [max_bytes]u8 = undefined;
        var out: std.Io.Writer = .fixed(&bytes);
        var record = std.mem.zeroInit(File, .{ .version = 4, .shortcuts = changed[0..n] });
        inline for (settings) |name| @field(record, name) = @field(self, name);
        try std.json.Stringify.value(record, .{}, &out);
        var file = try dir.createFileAtomic(io, filename, .{ .replace = true });
        defer file.deinit(io);
        try file.file.writeStreamingAll(io, out.buffered());
        try file.file.sync(io);
        try file.replace(io);
    }
};

test "old key substitutions become independent actions after migration" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(t.io, .{
        .sub_path = filename,
        .data =
        \\{"version":1,"scale":1,"minimap":true,"autosave":true,"labels":true,"bindings":[{"action":103,"key":107},{"action":107,"key":103}]}
        ,
    });
    var p = try Preferences.load(t.io, tmp.dir);
    try t.expect(p.shortcuts.hit(.gun, 'k') and p.shortcuts.hit(.tool_rock, 'k') and p.shortcuts.hit(.bite, 'k'));
    try p.shortcuts.bind(.gun, ';');
    try t.expect(p.shortcuts.hit(.bite, 'k') and p.shortcuts.hit(.gun, ';'));
    p.shortcuts.reset(.gun);
    try p.save(t.io, tmp.dir);
    try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
    p.shortcuts = .{};
    try t.expect(p.labels and p.shortcuts.hit(.bite, 'g'));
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
    for (keys.ids) |id| try p.shortcuts.bind(id, ';');
    try p.save(t.io, tmp.dir);
    try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
    p.shortcuts = .{};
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
        .render_scale = 3,
        .glow = true,
        .msaa = 1,
        .shadow = 2,
        .clutter = 2,
        .view_range = 2,
        .surface = 2,
        .water = 2,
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
    // A saved Low preset follows the restored scale. Keep an explicit
    // 50% choice when the player has customized their graphics.
    var previous_low = p;
    previous_low.render_scale = 0;
    try previous_low.save(t.io, tmp.dir);
    try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
    previous_low.custom = true;
    try previous_low.save(t.io, tmp.dir);
    try t.expectEqualDeep(previous_low, try Preferences.load(t.io, tmp.dir));
    p.preset(1);
    try t.expect(p.render_scale == 2 and p.msaa == 0 and !p.glow);
    p.render_scale = 5;
    try t.expectError(error.InvalidQuality, p.save(t.io, tmp.dir));
    p.preset(3);
    try t.expect(p.render_scale == 3 and p.msaa == 2 and p.glow);
    p.surface = 4;
    try t.expectError(error.InvalidQuality, p.save(t.io, tmp.dir));
    p.preset(1);
    try t.expectEqualDeep(Preferences{ .night = 3, .stats = true, .labels = true }, p);
}

test "a known gaming GPU gets High once and always respects a saved preset" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const gpu = "NVIDIA GeForce GTX 1660 Ti";
    var p = try Preferences.loadForDevice(t.io, tmp.dir, gpu);
    try t.expectEqual(2, p.quality);
    try t.expect(p.glow and p.shadow == 2 and p.surface == 2);
    try t.expectEqual(1, (try Preferences.loadForDevice(t.io, tmp.dir, "llvmpipe")).quality);
    p.preset(0);
    try p.save(t.io, tmp.dir);
    try t.expectEqualDeep(p, try Preferences.loadForDevice(t.io, tmp.dir, gpu));
}

test "version two migrates only graphics and rejects duplicate shortcuts" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    // Produced by the previous writer with custom graphics, sound and units.
    const original =
        \\{"version":2,"scale":1,"minimap":true,"autosave":true,"labels":true,"island_size":256,"quality":0,"custom":true,"render_scale":3,"msaa":2,"glow":true,"shadow":0,"clutter":1,"view_range":3,"surface":2,"night":3,"first":false,"audio":{"vol_master":80,"vol_effects":100,"vol_ambience":80,"vol_ui":70,"vol_music":25,"vol_speech":90,"mute":false,"music":false,"manager_voice":true,"guest_remarks":true},"dist_unit":"yards","height_unit":"feet","stats":true,"bindings":[],"shortcuts":[]}
    ;
    try tmp.dir.writeFile(t.io, .{ .sub_path = filename, .data = original });
    const p = try Preferences.loadForDevice(t.io, tmp.dir, "GeForce RTX");
    try t.expect(p.custom and p.audio.vol_music == 25 and p.view_range == 3);
    // 125% was step 3 before 87.5% joined the list.
    try t.expect(p.render_scale == 4 and renderScale(p.render_scale) == 1.25);
    try t.expectEqual(p.surface, p.water);
    try t.expect(!p.effects);
    try t.expect(p.dist_unit == .yards and p.height_unit == .feet);
    try p.save(t.io, tmp.dir);
    var bytes: [max_bytes]u8 = undefined;
    const watered = try std.mem.replaceOwned(u8, t.allocator, original, "\"surface\":2,", "\"surface\":2,\"water\":2,\"effects\":false,");
    defer t.allocator.free(watered);
    const expected = try std.mem.replaceOwned(u8, t.allocator, watered, "\"render_scale\":3,", "\"render_scale\":4,");
    defer t.allocator.free(expected);
    expected["{\"version\":".len] = '4';
    try t.expectEqualStrings(expected, try tmp.dir.readFile(t.io, filename, &bytes));
    try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
    try tmp.dir.writeFile(t.io, .{
        .sub_path = filename,
        .data =
        \\{"version":2,"scale":1,"minimap":true,"autosave":true,"labels":false,"shortcuts":[{"action":"gun","keys":[103,0,0]},{"action":"gun","keys":[107,0,0]}]}
        ,
    });
    try t.expectError(error.DuplicateAction, Preferences.load(t.io, tmp.dir));
    try tmp.dir.writeFile(t.io, .{
        .sub_path = filename,
        .data =
        \\{"version":4,"scale":1,"minimap":true,"autosave":true,"labels":false,"shortcuts":[{"action":"crouch_hold","keys":[107,0,0]},{"action":"gun","keys":[59,0,0]}]}
        ,
    });
    const kept = try Preferences.load(t.io, tmp.dir);
    try t.expect(!kept.labels and kept.shortcuts.hit(.gun, ';') and kept.shortcuts.hit(.crouch, 'c'));
    try tmp.dir.writeFile(t.io, .{
        .sub_path = filename,
        .data =
        \\{"version":4,"scale":1,"minimap":true,"autosave":true,"labels":false,"shortcuts":[{"action":"no_such_key","keys":[107,0,0]}]}
        ,
    });
    try t.expectError(error.UnknownAction, Preferences.load(t.io, tmp.dir));
}

test "water and effects are independent and reverting one choice rematches every preset" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    for (0..presets.len) |index| {
        var p = Preferences{};
        p.preset(@intCast(index));
        const target = p;
        p.night = 3;
        p.stats = true;
        p.water = if (index == 0) 3 else 0;
        p.rematch();
        try t.expect(p.custom and p.effects == target.effects and p.surface == target.surface);
        p.effects = !p.effects;
        p.water = target.water;
        p.rematch();
        try t.expect(p.custom and p.shadow == target.shadow and p.clutter == target.clutter);
        try p.save(t.io, tmp.dir);
        try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
        p.effects = target.effects;
        p.shadow = if (index == 0) 1 else 0;
        p.rematch();
        try t.expect(p.custom);
        p.shadow = target.shadow;
        p.rematch();
        try t.expect(!p.custom and p.night == 3 and p.stats);
        try p.save(t.io, tmp.dir);
        try t.expectEqualDeep(p, try Preferences.load(t.io, tmp.dir));
        p.water = 4;
        try t.expectError(error.InvalidQuality, p.save(t.io, tmp.dir));
    }
}

test "rebinding use, walk, stats and quick save survives reopening and dispatches in the field" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var p = Preferences{};
    const scan = 1 << 30;
    const remap = [_]struct { keys.Id, u32, []const u8 }{
        .{ .use, scan + 63, "F6" },
        .{ .walk_mode, scan + 64, "F7" },
        .{ .stats, scan + 65, "F8" },
        .{ .quick_save, scan + 67, "F10" },
    };
    for (remap) |entry| try p.shortcuts.bind(entry[0], entry[1]);
    try p.save(t.io, tmp.dir);
    const restored = try Preferences.load(t.io, tmp.dir);
    const original = Preferences{};
    for (remap) |entry| {
        const id = entry[0];
        try t.expectEqualStrings(entry[2], restored.label(id));
        const code = original.shortcuts.entries[@backingInt(id)][0];
        try t.expectEqual(code, restored.shortcuts.codeFor(.walking, entry[1], false));
        try t.expect(!restored.shortcuts.hit(id, code));
    }
    var buf: [96]u8 = undefined;
    try t.expectEqualStrings("F6   Talk to Maria Diaz", restored.useHint(&buf, "F   Talk to Maria Diaz"));
}
