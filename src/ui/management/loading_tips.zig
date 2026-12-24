//! The loading screen's tips, facts and fact sheets, one at a time. The look
//! is 0.3.1's, scripts/ui/loading_screen.gd.
//! The artwork, text, key names and footprints share the menu's UI scale.
const std = @import("std");
const Canvas = @import("../hud/hud.zig").Canvas;
const fact_sheets = @import("fact_sheets.zig");
const sheets = fact_sheets.sheets;
const Preferences = @import("preferences.zig").Preferences;
const Text = []const u8;
const Entry = struct {
    fact: bool = false,
    text: Text,
    controls: enum { none, walk, advice, time, play, hints } = .none,
};
const entries = [_]Entry{
    .{ .text = "Guests walk only a few hundred meters in a day. Keep food, drinks and restrooms close to the exhibits." },
    .{ .text = "The biggest dinosaurs break ordinary fences. Give them high-security fences before they hatch." },
    .{ .text = "A Bus Depot and bus stops allow guests to spread out in a big park to see more exhibits and use more amenities." },
    .{ .text = "Litter appears when guests outnumber what the cleaners can sweep." },
    .{ .controls = .walk, .text = "Press {s} to walk your own park. Say hello to the guests and employees to boost their satisfaction and productivity." },
    .{ .text = "For more detailed guest feedback, build a Guest Services Office." },
    .{ .text = "Roads allow park rangers and maintenance staff to work faster." },
    .{ .text = "Male and female dinosaurs of the same species in an exhibit can breed during the wet season. Prevent overpopulation by selling or spaying/neutering." },
    .{ .text = "Make sure every exhibit has at least one gate for park rangers to access the dinosaurs." },
    .{ .controls = .advice, .text = "Dave, the park manager, spots problems and offers one-click fixes. Press {s} for his advice or to ask him a question." },
    .{ .text = "Lightning can damage fences in a storm. A Maintenance Workshop sends a truck to mend them." },
    .{ .text = "Herbivores without a feeder browse on the grass, trees, and plants in their exhibit. Make sure they don't run out of food." },
    .{ .controls = .time, .text = "{s} pauses the park. {s}, {s} and {s} set how fast the day goes by." },
    .{ .controls = .play, .text = "Select a dinosaur and click Play to control it yourself. Press {s} to hand it back." },
    .{ .controls = .hints, .text = "On foot, driving or playing as an animal, hold {s} to see which keys you can use." },
    .{ .text = "Some dinosaurs are unhappy alone. Keep at least two Edmontosaurus or Deinonychus together, and at least three Thescelosaurus." },
    .{ .text = "A well-kept exhibit draws more guests than a neglected one with the same dinosaurs." },
    .{ .fact = true, .text = "The plates of Stegosaurus were not joined to its skeleton. They grew from the skin." },
    .{ .fact = true, .text = "Brachiosaurus had front legs longer than its hind legs, so its back sloped up toward the neck." },
    .{ .fact = true, .text = "The skull of Triceratops was among the largest of any land animal, nearly a third as long as its body." },
    .{ .fact = true, .text = "Edmontosaurus chewed with hundreds of tightly packed teeth, replaced all through its life." },
    .{ .fact = true, .text = "Deinonychus means \"terrible claw\", after the curved claw on each second toe." },
    .{ .fact = true, .text = "The spines along the back of Spinosaurus were about as tall as a person." },
    .{ .fact = true, .text = "Deinosuchus was no dinosaur but a giant relative of alligators and crocodiles. Its tooth marks are found on dinosaur bones." },
    .{ .fact = true, .text = "The tail club of Ankylosaurus was solid bone, swung on a tail stiffened like the handle of an axe." },
    .{ .text = "A Deinosuchus lies in its pool and lunges at prey on the bank. Give it deep water and a Livestock Feeder." },
    .{ .fact = true, .text = "Allosaurus lived some 80 million years before Tyrannosaurus. Less time than that separates Tyrannosaurus from us." },
    .{ .fact = true, .text = "Birds are living dinosaurs. A sparrow is a distant cousin of Deinonychus." },
    .{ .fact = true, .text = "Fossil trackways show how fast a dinosaur was moving. The longer the stride, the quicker the pace." },
};

pub const interval_ns = 7 * std.time.ns_per_s;
/// A fact sheet holds more to read, so it stays twice as long as a tip.
const sheet_ns = 2 * interval_ns;
const cycle_ns = interval_ns + sheet_ns;
/// Steps through the tips far apart in the list. Every tip still comes up,
/// because the two numbers share no factor.
const stride = 7;
comptime {
    if (entries.len % stride == 0) @compileError("the tips need a count that 7 does not divide");
}

const Page = struct {
    shows: union(enum) { tip: usize, sheet: usize },
    /// How long it has been up, and how long it stays.
    age: u64,
    stay: u64,
};

pub const Clock = struct {
    start: u64 = 0,
    first: usize = 0,
    first_sheet: usize = 0,
    /// Every other loading screen opens with a fact sheet.
    sheet_leads: bool = false,
    previous: u64 = 0,
    gap: u64 = 0,
    stage: Text = "Starting",
    slowest: Text = "Starting",
    frames: u32 = 0,
    first_world: u8 = 0,

    pub fn reset(self: *Clock, now: u64, choice: u64) void {
        self.* = .{ .start = now, .previous = now, .first = @intCast(choice % entries.len), .first_sheet = @intCast(choice / 2 % sheets.len), .sheet_leads = choice % 2 == 1 };
    }

    pub fn frame(self: *Clock, now: u64, next: Text) void {
        const gap = now -| self.previous;
        if (gap > self.gap) {
            self.gap = gap;
            self.slowest = self.stage;
        }
        self.stage = next;
        self.previous = now;
        self.frames += 1;
    }

    /// Tips and fact sheets take turns.
    fn page(self: Clock, elapsed: u64) Page {
        const turn: usize = @intCast(elapsed / cycle_ns);
        const within = elapsed % cycle_ns;
        const lead: u64 = if (self.sheet_leads) sheet_ns else interval_ns;
        const sheet = self.sheet_leads == (within < lead);
        return .{
            .shows = if (sheet) .{ .sheet = (self.first_sheet + turn) % sheets.len } else .{ .tip = (self.first + stride * turn) % entries.len },
            .age = if (within < lead) within else within - lead,
            .stay = if (sheet) sheet_ns else interval_ns,
        };
    }
};

/// The tip that names these keys. Found by its kind, so tips can be added,
/// removed and reordered freely.
fn template(comptime controls: @FieldType(Entry, "controls")) Text {
    for (entries) |entry| if (entry.controls == controls) return entry.text;
    unreachable;
}

fn message(entry: Entry, settings: *const Preferences, buffer: *[256]u8) Text {
    const print = std.fmt.bufPrint;
    // Format the control-specific tips using the bindings the player
    // has actually chosen. Other names and numbers in the text are literal.
    return switch (entry.controls) {
        .none => entry.text,
        .walk => print(buffer, comptime template(.walk), .{settings.label(.walk_mode)}) catch unreachable,
        .advice => print(buffer, comptime template(.advice), .{settings.label(.advice)}) catch unreachable,
        .play => print(buffer, comptime template(.play), .{settings.label(.walk_mode)}) catch unreachable,
        .hints => print(buffer, comptime template(.hints), .{settings.label(.hints)}) catch unreachable,
        .time => print(buffer, comptime template(.time), .{ settings.label(.pause), settings.label(.speed_1), settings.label(.speed_2), settings.label(.speed_3) }) catch unreachable,
    };
}

const record = @import("../record.zig");
const Point = @Vector(2, f32);
const bg_color = 0x090d0b;
const panel_color = 0x121716;
const accent_color = 0xfac75c;
const text_color = 0xebf0eb;
const dim_color = 0x9eaba3;

fn blend(from: u32, to: u32, amount: f32) u32 {
    const v = std.math.clamp(amount, 0, 1);
    const fr: f32 = @floatFromInt((from >> 16) & 0xff);
    const fg: f32 = @floatFromInt((from >> 8) & 0xff);
    const fb: f32 = @floatFromInt(from & 0xff);
    const tr: f32 = @floatFromInt((to >> 16) & 0xff);
    const tg: f32 = @floatFromInt((to >> 8) & 0xff);
    const tb: f32 = @floatFromInt(to & 0xff);
    const r: u32 = @intFromFloat(fr + (tr - fr) * v);
    const g: u32 = @intFromFloat(fg + (tg - fg) * v);
    const b: u32 = @intFromFloat(fb + (tb - fb) * v);
    return r << 16 | g << 8 | b;
}

/// Fades a panel's words and pictures in and out.
const Fade = struct {
    amount: f32,
    pub fn over(self: Fade, color: u32) u32 {
        return blend(panel_color, color, self.amount);
    }
    pub fn tint(self: Fade, color: u32) u32 {
        return blend(0, color, self.amount);
    }
};

fn ink(amount: f32) u32 {
    return blend(bg_color, accent_color, amount);
}

// Alternate sides. Each footprint lands over 0.18 s, then fades in place.
// Drawing them here also provides feedback during a slow island survey.
fn trail(c: Canvas, center: Point, width: f32, seconds: f32) !void {
    record.begin(.{
        .kind = .picture,
        .x = center[0] - width * 0.5 + c.inset,
        .y = center[1] - 32,
        .w = width,
        .h = 64,
        .rgb = accent_color,
        .text = "footprint_trail",
    });
    defer record.end();
    const step: f32 = 0.42;
    const scale: f32 = 1.75;
    const head = seconds / step;
    const cycle: f32 = 15.0;
    for (0..11) |i| {
        const n: f32 = @floatFromInt(i);
        const age = @mod(head - n, cycle) * step;
        if (age > cycle * step * 0.72) continue;
        const a = std.math.clamp(age / 0.18, 0, 1) * std.math.clamp(1.0 - (age - 1.6) / 2.2, 0, 1);
        if (a <= 0) continue;
        const color = ink(a * 0.6);
        const side: f32 = if (i % 2 == 0) -1 else 1;
        const heel = center + Point{ (n / 10 - 0.5) * width, side * 20 + @sin(n * 0.9) * 4 };
        for ([_]f32{ -0.62, 0, 0.62 }) |toe| {
            const angle = -std.math.pi * 0.5 + std.math.pi * 0.5 + side * 0.14 + toe;
            const axis = Point{ @cos(angle) * scale, @sin(angle) * scale };
            const across = Point{ -axis[1], axis[0] };
            const length: f32 = if (toe == 0) 27 else 21;
            const p0 = heel + axis * @as(Point, @splat(3)) - across * @as(Point, @splat(2.3));
            const p1 = heel + axis * @as(Point, @splat(3)) + across * @as(Point, @splat(2.3));
            const mid0 = heel + axis * @as(Point, @splat(length * 0.5)) - across * @as(Point, @splat(3.1));
            const mid1 = heel + axis * @as(Point, @splat(length * 0.5)) + across * @as(Point, @splat(3.1));
            const tip = heel + axis * @as(Point, @splat(length));
            try c.tri(p0, mid0, mid1, color);
            try c.tri(p0, mid1, p1, color);
            try c.tri(mid0, tip, mid1, color);
        }
        const radius = 4.6 * scale;
        try c.box(heel[0] - radius, heel[1] - radius, radius * 2, radius * 2, radius, color);
    }
}

fn lines(c: Canvas, body: Text, w: f32, size: f32, result: *[3]Text) !usize {
    var rest = body;
    for (result, 0..) |*line, i| {
        line.* = c.wrap(&rest, w - 6, size);
        if (rest.len == 0) return i + 1;
    }
    return error.LoadingTipTooLong;
}

pub fn draw(c: Canvas, clock: Clock, now: u64, progress: f32, stage: Text) !void {
    const elapsed = now -| clock.start;
    const page = clock.page(elapsed);
    const seconds = @as(f32, @floatFromInt(elapsed % (63 * std.time.ns_per_s))) / std.time.ns_per_s;
    const cx = c.width * 0.5;
    const bar_w = @min(c.width * 0.56, 900.0);
    const bar_h: f32 = 12.0;
    const bar_x = cx - bar_w * 0.5;
    const bar_y = c.height * 0.655;
    try trail(c, .{ cx, c.height * 0.53 }, bar_w, seconds);
    try c.shade(bar_x, bar_y, bar_w, bar_h, 6, 0xffffff, 0.08);
    try c.box(bar_x, bar_y, @max(bar_h, bar_w * std.math.clamp(progress, 0, 1)), bar_h, 6, accent_color);

    const label_em = Canvas.em(19);
    const dots_count = 1 + (@as(usize, @intFromFloat(@floor(seconds * 2.5))) % 3);
    const dots: Text = switch (dots_count) {
        1 => ".",
        2 => "..",
        else => "...",
    };
    var stage_buf: [192]u8 = undefined;
    const stage_line = try std.fmt.bufPrint(&stage_buf, "{s}{s}", .{ stage, dots });
    var buf: [256]u8 = undefined;
    const percent = try std.fmt.bufPrint(&buf, "{d}%", .{@as(u8, @intFromFloat(@round(std.math.clamp(progress, 0, 1) * 100)))});
    const label_y = bar_y + bar_h + 30.0 - label_em;
    try c.text(bar_x + 2.0, label_y, stage_line, label_em, text_color);
    try c.right(bar_x, label_y, bar_w, percent, label_em, dim_color);

    const pw = if (c.width < 1100) @min(780.0, c.width - 44.0) else @min(c.width * 0.62, 1000.0);
    const ph: f32 = if (page.shows == .sheet) fact_sheets.height else 104.0;
    const px = cx - pw * 0.5;
    const py = c.height * @as(f32, if (page.shows == .sheet) 0.74 else 0.8);
    const up = @as(f32, @floatFromInt(page.age)) / std.time.ns_per_s;
    const left = @as(f32, @floatFromInt(page.stay - page.age)) / std.time.ns_per_s;
    const fade = Fade{ .amount = std.math.clamp(@min(up, left) / 0.4, 0, 1) };
    try c.box(px, py, pw, ph, 10, panel_color);
    try c.ruleAlpha(px, py, pw, ph, 10, 0xffffff, 0.07);
    try c.rect(px, py + 14.0, 3.0, ph - 28.0, accent_color);
    const entry = switch (page.shows) {
        .sheet => |i| {
            _ = try fact_sheets.draw(c, sheets[i], px, py, pw, .{
                .picture = fade.tint(0xffffff),
                .heading = fade.over(accent_color),
                .text = fade.over(text_color),
                .dim = fade.over(dim_color),
                .fact = fade.over(accent_color),
            });
            return;
        },
        .tip => |i| entries[i],
    };
    const body = message(entry, &c.ui.settings, &buf);
    const head_em = Canvas.em(14);
    const body_em = Canvas.em(18);
    var wrapped: [3]Text = undefined;
    const count = try lines(c, body, pw - 48.0, body_em, &wrapped);
    try c.text(px + 24.0, py + 32.0 - head_em, if (entry.fact) "DID YOU KNOW?" else "TIP", head_em, fade.over(accent_color));
    for (wrapped[0..count], 0..) |line, i| {
        try c.text(px + 24.0, py + 60.0 + @as(f32, @floatFromInt(i)) * 22.0 - body_em, line, body_em, fade.over(text_color));
    }
}

test "loading tips and fact sheets take turns until every one has shown" {
    const t = std.testing;
    const hud = @import("../hud/hud.zig");
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = hud.Canvas{ .ui = &ui, .mesh = &mesh, .width = 1600, .height = 900 };
    var clock = Clock{};
    clock.reset(400, std.math.maxInt(u64));
    try t.expect(clock.page(0).shows == .sheet);
    try t.expect(clock.page(sheet_ns - 1).shows == .sheet);
    try t.expect(clock.page(sheet_ns).shows == .tip);
    clock.reset(400, 8);
    clock.frame(500, "Preparing terrain");
    clock.frame(800, "Opening");
    clock.frame(810, "Playing");
    try t.expectEqual(300, clock.gap);
    try t.expectEqualStrings("Preparing terrain", clock.slowest);
    try t.expectEqual(8, clock.page(interval_ns - 1).shows.tip);
    try t.expectEqual(4, clock.page(interval_ns).shows.sheet);
    try t.expectEqual(15, clock.page(cycle_ns).shows.tip);
    try ui.settings.shortcuts.bind(.walk_mode, 'k');
    try ui.settings.shortcuts.bind(.advice, 'z');
    try ui.settings.shortcuts.bind(.speed_3, 'j');
    var seen: [entries.len]bool = @splat(false);
    var seen_sheets: [sheets.len]bool = @splat(false);
    for (0..entries.len) |i| {
        const elapsed = i * cycle_ns;
        const idx = clock.page(elapsed).shows.tip;
        try t.expect(!seen[idx]);
        seen[idx] = true;
        seen_sheets[clock.page(elapsed + interval_ns).shows.sheet] = true;
        var buf: [256]u8 = undefined;
        const text = message(entries[idx], &ui.settings, &buf);
        const expected: Text = switch (entries[idx].controls) {
            .none => entries[idx].text,
            .walk => "Press K",
            .advice => "Press Z",
            .time => "and J",
            .play => "Press K",
            .hints => "hold ",
        };
        try t.expect(std.mem.indexOf(u8, text, expected) != null);
        for ([_]u64{ 0, interval_ns }) |into| {
            mesh.clear();
            try draw(c, clock, clock.start + elapsed + into + interval_ns / 2, 0.54, "Opening the gate and welcoming guests");
            try t.expect(mesh.vertices.items.len > 100);
            try t.expectEqual(0, ui.used);
        }
    }
    for (seen_sheets) |shown| try t.expect(shown);
}
