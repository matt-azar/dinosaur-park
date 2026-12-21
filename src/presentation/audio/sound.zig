//! Sound preferences and the cue table belong to the viewer. The same
//! values are available to the settings parser without SDL or a device.
const std = @import("std");
pub const Bus = enum { effects, ambience, ui, music, speech };

pub const Settings = struct {
    vol_master: u8 = 80,
    vol_effects: u8 = 100,
    vol_ambience: u8 = 80,
    vol_ui: u8 = 70,
    vol_music: u8 = 50,
    vol_speech: u8 = 90,
    mute: bool = false,
    music: bool = false,
    manager_voice: bool = true,
    guest_remarks: bool = true,

    pub fn valid(self: Settings) bool {
        inline for (@typeInfo(Settings).@"struct".field_names) |name| {
            if (comptime std.mem.startsWith(u8, name, "vol_")) {
                if (@field(self, name) > 100) return false;
            }
        }
        return true;
    }

    fn level(pct: u8) f32 {
        const fraction = @as(f32, @floatFromInt(@min(pct, 100))) * 0.01;
        return fraction * fraction;
    }

    // Same squared sliders as Audio.slider_db. A zero slider is silent.
    pub fn gain(self: Settings, bus: Bus) f32 {
        if (self.mute) return 0;
        const pct = switch (bus) {
            inline else => |b| @field(self, "vol_" ++ @tagName(b)),
        };
        return level(self.vol_master) * level(pct);
    }
};

pub const Ui = enum {
    click,
    select,
    open,
    close,
    info,
    coins_in,
    coins_out,
    good,
    warn,
    deny,
    build,
    bulldoze,
    objective,
    alert,

    pub fn sound(self: Ui) Cue {
        return switch (self) {
            inline .info, .good, .warn, .objective, .alert => |c| @field(Cue, "msg_" ++ @tagName(c)),
            inline else => |c| @field(Cue, "ui_" ++ @tagName(c)),
        };
    }
};

pub fn db(decibels: f32) f32 {
    return @exp2(decibels / 6.020599913);
}

pub const Spec = struct {
    bus: Bus,
    level: f32,
    priority: u8 = 0,
    reach: f32 = 0,
    loop: bool = false,
};

// Audio.SOUNDS with the continuous beds and motors trimmed for the
// standalone stereo mix. The names are the asset stems from tools/sound.
pub const Cue = enum {
    ui_click,
    ui_select,
    ui_open,
    ui_close,
    msg_info,
    ui_coins_out,
    ui_coins_in,
    msg_good,
    msg_warn,
    ui_deny,
    ui_build,
    ui_bulldoze,
    msg_objective,
    msg_alert,
    roar_tyrannosaurus,
    roar_allosaurus,
    roar_spinosaurus,
    screech_raptor,
    call_raptor,
    honk_hadrosaur,
    bellow_sauropod,
    grunt_ceratopsian,
    grunt_stegosaur,
    bleat_goat,
    grunt_pig,
    step_heavy,
    step_heavy2,
    step_grass,
    step_path,
    engine_jeep,
    engine_truck,
    rotor,
    minigun,
    rifle,
    rifle_bolt,
    bolt_open,
    bolt_close,
    round_in,
    hit_flesh,
    hit_kill,
    axe_chop,
    tree_fall,
    fire_loop,
    amb_wind,
    amb_birds,
    amb_night,
    amb_jungle,
    amb_surf,
    amb_rain,
    amb_crowd,
    amb_fountain,
    thunder_near,
    thunder_far,
    music_loop,
    music_menu,
    pub fn spec(c: Cue) Spec {
        return switch (c) {
            .ui_click => .{ .bus = .ui, .level = -2.0 },
            .ui_select => .{ .bus = .ui, .level = -4.0, .priority = 1 },
            .ui_open => .{ .bus = .ui, .level = -2.0, .priority = 2 },
            .ui_close => .{ .bus = .ui, .level = -3.0, .priority = 2 },
            .msg_info => .{ .bus = .ui, .level = -4.0, .priority = 2 },
            .ui_coins_out => .{ .bus = .ui, .level = -2.0, .priority = 3 },
            .ui_coins_in => .{ .bus = .ui, .level = -1.0, .priority = 3 },
            .msg_good => .{ .bus = .ui, .level = -2.0, .priority = 3 },
            .msg_warn => .{ .bus = .ui, .level = -3.0, .priority = 4 },
            .ui_deny => .{ .bus = .ui, .level = -2.0, .priority = 4 },
            .ui_build => .{ .bus = .ui, .level = -3.0, .priority = 5 },
            .ui_bulldoze => .{ .bus = .ui, .level = -3.0, .priority = 5 },
            .msg_objective => .{ .bus = .ui, .level = 0.0, .priority = 6 },
            .msg_alert => .{ .bus = .ui, .level = 0.0, .priority = 7 },
            .roar_tyrannosaurus => .{ .bus = .effects, .level = 2.0, .priority = 5, .reach = 260.0 },
            .roar_allosaurus => .{ .bus = .effects, .level = 1.0, .priority = 5, .reach = 220.0 },
            .roar_spinosaurus => .{ .bus = .effects, .level = 2.0, .priority = 5, .reach = 240.0 },
            .screech_raptor => .{ .bus = .effects, .level = 0.0, .priority = 4, .reach = 160.0 },
            .call_raptor => .{ .bus = .effects, .level = -3.0, .priority = 3, .reach = 110.0 },
            .honk_hadrosaur => .{ .bus = .effects, .level = -1.0, .priority = 3, .reach = 190.0 },
            .bellow_sauropod => .{ .bus = .effects, .level = 1.0, .priority = 4, .reach = 260.0 },
            .grunt_ceratopsian => .{ .bus = .effects, .level = -2.0, .priority = 2, .reach = 90.0 },
            .grunt_stegosaur => .{ .bus = .effects, .level = -2.0, .priority = 2, .reach = 90.0 },
            .bleat_goat => .{ .bus = .effects, .level = -5.0, .priority = 2, .reach = 60.0 },
            .grunt_pig => .{ .bus = .effects, .level = -5.0, .priority = 2, .reach = 60.0 },
            .step_heavy => .{ .bus = .effects, .level = -3.0, .priority = 1, .reach = 50 },
            .step_heavy2 => .{ .bus = .effects, .level = -3.0, .priority = 1, .reach = 50 },
            .step_grass => .{ .bus = .effects, .level = -6.0, .priority = 2, .reach = 20.0 },
            .step_path => .{ .bus = .effects, .level = -6.0, .priority = 2, .reach = 20.0 },
            .engine_jeep => .{ .bus = .effects, .level = -9.0, .reach = 70, .loop = true },
            .engine_truck => .{ .bus = .effects, .level = -9.0, .reach = 70, .loop = true },
            .rotor => .{ .bus = .effects, .level = -8.0, .reach = 160.0, .loop = true },
            .minigun => .{ .bus = .effects, .level = 0, .priority = 2, .reach = 220, .loop = true },
            .rifle => .{ .bus = .effects, .level = 0, .priority = 3, .reach = 400 },
            .rifle_bolt => .{ .bus = .effects, .level = -4, .priority = 2, .reach = 15 },
            .bolt_open => .{ .bus = .effects, .level = -3, .priority = 3, .reach = 15 },
            .bolt_close => .{ .bus = .effects, .level = -2, .priority = 3, .reach = 15 },
            .round_in => .{ .bus = .effects, .level = -4, .priority = 3, .reach = 15 },
            .hit_flesh => .{ .bus = .effects, .level = -1, .priority = 4, .reach = 15 },
            .hit_kill => .{ .bus = .effects, .level = 0, .priority = 4, .reach = 15 },
            .axe_chop => .{ .bus = .effects, .level = -2, .priority = 2, .reach = 60 },
            .tree_fall => .{ .bus = .effects, .level = 0, .priority = 3, .reach = 150 },
            .fire_loop => .{ .bus = .effects, .level = -3, .reach = 30, .loop = true },
            .amb_wind => .{ .bus = .ambience, .level = -2.0, .loop = true },
            .amb_birds => .{ .bus = .ambience, .level = -1.0, .loop = true },
            .amb_night => .{ .bus = .ambience, .level = -2.0, .loop = true },
            .amb_jungle => .{ .bus = .ambience, .level = 0.0, .loop = true },
            .amb_surf => .{ .bus = .ambience, .level = -2.0, .loop = true },
            .amb_rain => .{ .bus = .ambience, .level = 0.0, .loop = true },
            .amb_crowd => .{ .bus = .ambience, .level = -9.0, .loop = true },
            .amb_fountain => .{ .bus = .ambience, .level = -3.0, .reach = 45.0, .loop = true },
            .thunder_near => .{ .bus = .ambience, .level = 4.0, .priority = 6 },
            .thunder_far => .{ .bus = .ambience, .level = 0.0, .priority = 6 },
            .music_loop => .{ .bus = .music, .level = -4.0, .loop = true },
            .music_menu => .{ .bus = .music, .level = -8.0, .loop = true },
        };
    }
};

// Only the asset stem and initial amplitude are fixed. Mixer gain still
// follows the listener, current settings and individual shot adjustments.
const Fixed = struct { stem: []const u8, amplitude: f32 };
pub const fixed = blk: {
    var rows: std.enums.EnumArray(Cue, Fixed) = undefined;
    for (std.enums.values(Cue)) |cue| {
        rows.set(cue, .{ .stem = "sounds/" ++ @tagName(cue), .amplitude = db(cue.spec().level) });
    }
    for (std.enums.values(Ui)) |ui| {
        if (ui.sound().spec().bus != .ui) @compileError("Wrong audio bus for " ++ @tagName(ui));
    }
    break :blk rows;
};

test "fixed cue paths and amplitudes match the asset and mixer conventions" {
    for (std.enums.values(Cue)) |cue| {
        var buf: [128]u8 = undefined;
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buf, "sounds/{s}", .{@tagName(cue)}), fixed.get(cue).stem);
        try std.testing.expectEqual(db(cue.spec().level), fixed.get(cue).amplitude);
    }
}

test "shipping slider defaults and independent mute" {
    var cfg = Settings{};
    try std.testing.expect(cfg.valid());
    try std.testing.expectApproxEqAbs(@as(f32, 0.16), cfg.gain(.music), 1e-6);
    cfg.vol_speech = 0;
    try std.testing.expectEqual(0, cfg.gain(.speech));
    try std.testing.expect(cfg.gain(.ambience) > 0);
    cfg.mute = true;
    for (std.enums.values(Bus)) |b| try std.testing.expectEqual(0, cfg.gain(b));
    cfg.vol_effects = 101;
    try std.testing.expect(!cfg.valid());
    for (std.enums.values(Ui)) |ui| try std.testing.expectEqual(.ui, ui.sound().spec().bus);
}
