//! The loading-screen collection in 0.3.1, scripts/ui/loading_screen.gd.
//! The artwork, text, key names and footprints share the menu's UI scale.
const std = @import("std");
const Canvas = @import("../hud/hud.zig").Canvas;
const Preferences = @import("preferences.zig").Preferences;
const clay = @import("../clay.zig");
const Text = []const u8;
const Entry = struct {
    fact: bool = false,
    text: Text,
    controls: enum { none, walk, advice, time } = .none,
};
const entries = [_]Entry{
    .{ .text = "Guests walk only a few hundred meters in a day. Keep food, drinks and restrooms close to the exhibits." },
    .{ .text = "The biggest carnivores break ordinary fence. Give them high-security fence before they hatch." },
    .{ .text = "Dinosaurs drink only from water inside their own enclosure. The Dig Pond tool makes some." },
    .{ .text = "One species thrills a guest only so far. A second and a third fill the rest." },
    .{ .text = "A Bus Depot and a few stops carry guests and staff to the far end of a big island. Buses never cross a fence." },
    .{ .text = "Long grass and neglected gardens put guests off. A Landscaping Shed looks after both." },
    .{ .text = "Litter appears when guests outnumber what the cleaners can sweep. Add a Cleaning Hut before the crowd grows." },
    .{ .controls = .walk, .text = "Press {s} to walk your own park. Say hello to the guests. It makes their day." },
    .{ .text = "Every key can be changed. Open the menu (Esc), then Controls, and click a key." },
    .{ .text = "Water is no escape on foot. Deinosuchus and Spinosaurus swim after you, and other carnivores wait on the bank." },
    .{ .text = "A Guest Services Office finds out what guests think. With two on its staff, the Feedback window shows everything." },
    .{ .text = "Service roads get ranger jeeps and maintenance trucks where they are going quickly." },
    .{ .text = "Tour track may pass through a fence. A gate lets the trucks in and keeps the animals where they are." },
    .{ .controls = .advice, .text = "Dave, the park manager, spots problems and offers one-click fixes. Press {s} for his advice, or to ask him a question." },
    .{ .text = "Lightning can damage fences in a storm. A Maintenance Workshop sends a truck to mend them." },
    .{ .text = "Herbivores without a feeder browse on the trees in their pen." },
    .{ .controls = .time, .text = "{s} pauses the park. {s}, {s} and {s} set how fast the day goes by." },
    .{ .fact = true, .text = "The plates of Stegosaurus were not joined to its skeleton. They grew from the skin." },
    .{ .fact = true, .text = "Brachiosaurus had front legs longer than its hind legs, so its back sloped up toward the neck." },
    .{ .fact = true, .text = "The skull of Triceratops was among the largest of any land animal, nearly a third as long as its body." },
    .{ .fact = true, .text = "Edmontosaurus chewed with hundreds of tightly packed teeth, replaced all through its life." },
    .{ .fact = true, .text = "Deinonychus means \"terrible claw\", after the curved claw on each second toe." },
    .{ .fact = true, .text = "The spines along the back of Spinosaurus stood taller than a person." },
    .{ .fact = true, .text = "Deinosuchus was no dinosaur but a giant relative of the alligators. Its tooth marks are found on dinosaur bones." },
    .{ .fact = true, .text = "The tail club of Ankylosaurus was solid bone, swung on a tail stiffened like the handle of an axe." },
    .{ .text = "A Deinosuchus lies in its pool and lunges at prey on the bank. Give it deep water and a Livestock Feeder." },
    .{ .fact = true, .text = "Allosaurus lived some 80 million years before Tyrannosaurus. Less time than that separates Tyrannosaurus from us." },
    .{ .fact = true, .text = "Birds are living dinosaurs. A sparrow is a distant cousin of Deinonychus." },
    .{ .fact = true, .text = "Fossil trackways show how fast a dinosaur was moving. The longer the stride, the quicker the pace." },
};

pub const interval_ns = 7 * std.time.ns_per_s;

pub const Clock = struct {
    start: u64 = 0,
    first: usize = 0,
    previous: u64 = 0,
    gap: u64 = 0,
    stage: Text = "Starting",
    slowest: Text = "Starting",
    frames: u32 = 0,
    first_world: u8 = 0,

    pub fn reset(self: *Clock, now: u64, choice: u64) void {
        self.* = .{ .start = now, .previous = now, .first = @intCast(choice % entries.len) };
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

    fn index(self: Clock, elapsed: u64) usize {
        return @intCast((self.first + 7 * (elapsed / interval_ns)) % entries.len);
    }
};

fn message(entry: Entry, settings: *const Preferences, buffer: *[256]u8) Text {
    const print = std.fmt.bufPrint;
    // Format the three control-specific tips using the bindings the player
    // has actually chosen. Other names and numbers in the text are literal.
    return switch (entry.controls) {
        .none => entry.text,
        .walk => print(buffer, entries[7].text, .{settings.label(.walk_mode)}) catch unreachable,
        .advice => print(buffer, entries[13].text, .{settings.label(.advice)}) catch unreachable,
        .time => print(buffer, entries[16].text, .{ settings.label(.pause), settings.label(.speed_1), settings.label(.speed_2), settings.label(.speed_3) }) catch unreachable,
    };
}

const Point = @Vector(2, f32);

fn ink(amount: f32) u32 {
    const v = std.math.clamp(amount, 0, 1);
    const r: u32 = @intFromFloat(9 + v * 241);
    const g: u32 = @intFromFloat(13 + v * 186);
    const b: u32 = @intFromFloat(11 + v * 81);
    return r << 16 | g << 8 | b;
}

// Alternate sides. Each footprint lands over 0.18 s, then fades in place.
// Drawing them here also provides feedback during a slow island survey.
fn trail(c: Canvas, center: Point, width: f32, seconds: f32) !void {
    const step = 0.42;
    const scale = @min(0.66, width / 680);
    for (0..11) |i| {
        const n: f32 = @floatFromInt(i);
        const age = @mod(seconds - n * step, 15 * step);
        if (age >= 3.8) continue;
        const a = @min(1, age / 0.18) * @min(1, (3.8 - age) / 2.2);
        const color = ink(a * 0.74);
        const side: f32 = if (i % 2 == 0) -1 else 1;
        const heel = center + Point{ (n / 10 - 0.5) * (width - 18), side * 7 + @sin(n * 0.9) * 2 };
        for ([_]f32{ -0.62, 0, 0.62 }) |toe| {
            const angle = toe + side * 0.14;
            const axis = Point{ @cos(angle) * scale, @sin(angle) * scale };
            const across = Point{ -axis[1], axis[0] };
            const length: f32 = if (toe == 0) 27 else 21;
            const joint = heel + axis * @as(Point, @splat(length * 0.48));
            const spread = across * @as(Point, @splat(3.1));
            try c.tri(heel, joint - spread, joint + spread, color);
            try c.tri(joint + spread, joint - spread, heel + axis * @as(Point, @splat(length)), color);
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
    const entry = entries[clock.index(elapsed)];
    const width = @min(780, c.width - 44);
    const bounds = clay.Rect{ .w = c.width, .h = c.height };
    const box = clay.anchor(bounds, width, 104, .center, .end);
    const y = c.height - 110;
    const bar = @min(570, width - 52);
    const left = (c.width - bar) / 2;
    try trail(c, .{ c.width / 2, y - 100 }, bar, @as(f32, @floatFromInt(elapsed % (63 * std.time.ns_per_s))) / std.time.ns_per_s);
    try c.box(left, y - 63, bar, 7, 3, 0x31463f);
    try c.box(left, y - 63, bar * std.math.clamp(progress, 0, 1), 7, 3, 0xfac75c);
    var buf: [256]u8 = undefined;
    const percent = try std.fmt.bufPrint(&buf, "{d}%", .{@as(u8, @intFromFloat(@round(progress * 100)))});
    try c.text(left, y - 42, stage, 14, 0xc8dacf);
    try c.right(left + bar - 70, y - 42, 70, percent, 14, 0xa4c7b2);
    const body = message(entry, &c.ui.settings, &buf);
    var wrapped: [3]Text = undefined;
    const count = try lines(c, body, width - 46, 14, &wrapped);
    const top = y + 4;
    const height: f32 = if (count == 3) 98 else 84;
    try c.box(box.x, top, box.w, height, 8, 0x16251f);
    try c.box(box.x, top + 12, 3, height - 24, 1, 0xd8a950);
    try c.text(box.x + 22, top + 11, if (entry.fact) "DID YOU KNOW?" else "TIP", 11, 0xfac75c);
    for (wrapped[0..count], 0..) |line, i| {
        try c.text(box.x + 22, top + 33 + @as(f32, @floatFromInt(i)) * 20, line, 14, 0xffefd4);
    }
}

test "loading tips show every original entry on a seven-second wall clock at the narrowest menu" {
    const t = std.testing;
    const hud = @import("../hud/hud.zig");
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = hud.Canvas{ .ui = &ui, .mesh = &mesh, .width = 716, .height = 660 };
    var clock = Clock{};
    clock.reset(400, std.math.maxInt(u64));
    try t.expectEqual(std.math.maxInt(u64) % entries.len, clock.index(0));
    clock.reset(400, 7);
    clock.frame(500, "Preparing terrain");
    clock.frame(800, "Opening");
    clock.frame(810, "Playing");
    try t.expectEqual(300, clock.gap);
    try t.expectEqualStrings("Preparing terrain", clock.slowest);
    try t.expectEqual(7, clock.index(interval_ns - 1));
    try t.expectEqual(14, clock.index(interval_ns));
    try t.expectEqual(29, entries.len);
    try ui.settings.shortcuts.bind(.walk_mode, 'k');
    try ui.settings.shortcuts.bind(.advice, 'z');
    try ui.settings.shortcuts.bind(.speed_3, 'j');
    var seen: [entries.len]bool = @splat(false);
    for (0..entries.len) |i| {
        const elapsed = i * interval_ns;
        const idx = clock.index(elapsed);
        try t.expect(!seen[idx]);
        seen[idx] = true;
        var buf: [256]u8 = undefined;
        const text = message(entries[idx], &ui.settings, &buf);
        const expected: Text = switch (entries[idx].controls) {
            .none => entries[idx].text,
            .walk => "Press K",
            .advice => "Press Z",
            .time => "and J",
        };
        try t.expect(std.mem.indexOf(u8, text, expected) != null);
        mesh.clear();
        try draw(c, clock, clock.start + elapsed, 0.54, "Opening the gate and welcoming guests");
        try t.expect(mesh.vertices.items.len > 100);
        try t.expectEqual(0, ui.used);
    }
}
