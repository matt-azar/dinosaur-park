//! One short fact sheet per animal, shown on the loading screen and in the
//! Dinosaurs window. These are figures for the real animals. The game's own sizes can differ. Sources
//! and the differences are in docs/fact-sheets.md.
const std = @import("std");
const hud = @import("../hud/hud.zig");
const font = @import("../font.zig");
const prefs = @import("preferences.zig");
const kit = @import("kit.zig");
const Canvas = hud.Canvas;
const Text = []const u8;

pub const Sheet = struct {
    /// The species id in data/source.json.
    id: Text,
    /// Genus and species.
    name: Text,
    /// What the name means.
    meaning: Text,
    period: Text,
    /// Millions of years ago, first to last.
    from: u16,
    to: u16,
    /// The largest reliable estimates, in meters and kilograms.
    length: f64,
    span: enum { long, wingspan } = .long,
    mass: f64,
    looks: Text,
    fact: Text,
};

pub const sheets = [_]Sheet{
    .{
        .id = "edmontosaurus",
        .name = "Edmontosaurus annectens",
        .meaning = "\"Edmonton lizard\"",
        .period = "Late Cretaceous",
        .from = 66,
        .to = 66,
        .length = 12,
        .mass = 6000,
        .looks = "A broad, duck-like beak, strong hind legs and a deep tail. It walked on two legs or four.",
        .fact = "Fossil mummies show a fleshy crest along its back and hooves on its feet.",
    },
    .{
        .id = "deinonychus",
        .name = "Deinonychus antirrhopus",
        .meaning = "\"terrible claw\"",
        .period = "Early Cretaceous",
        .from = 115,
        .to = 108,
        .length = 3.4,
        .mass = 100,
        .looks = "A light hunter on two legs, probably feathered, with a stiff tail and a sickle claw on each foot.",
        .fact = "Its birdlike hands revived the idea that birds descend from dinosaurs.",
    },
    .{
        .id = "thescelosaurus",
        .name = "Thescelosaurus neglectus",
        .meaning = "\"marvelous neglected lizard\"",
        .period = "Late Cretaceous",
        .from = 66,
        .to = 66,
        .length = 4,
        .mass = 300,
        .looks = "A small, sturdy herbivore on two legs, with a beak and a long, stiff tail.",
        .fact = "It was called neglected because the first skeleton sat in an unopened box for years.",
    },
    .{
        .id = "deinosuchus",
        .name = "Deinosuchus riograndensis",
        .meaning = "\"terrible crocodile\"",
        .period = "Late Cretaceous",
        .from = 82,
        .to = 73,
        .length = 10.5,
        .mass = 5000,
        .looks = "A giant relative of crocodiles, with thick teeth made for crushing and heavy bony plates along its back.",
        .fact = "It was not a dinosaur. It may have taken 35 years to reach full size.",
    },
    .{
        .id = "stegosaurus",
        .name = "Stegosaurus ungulatus",
        .meaning = "\"roof lizard\"",
        .period = "Late Jurassic",
        .from = 155,
        .to = 145,
        .length = 9,
        .mass = 6900,
        .looks = "A small, low head, an arched back with tall plates and four long spikes on the tail.",
        .fact = "It weighed as much as an elephant, but its brain would fit in your hand.",
    },
    .{
        .id = "allosaurus",
        .name = "Allosaurus fragilis",
        .meaning = "\"different lizard\"",
        .period = "Late Jurassic",
        .from = 155,
        .to = 145,
        .length = 9,
        .mass = 2700,
        .looks = "A narrow skull with a short horn above each eye, and three hooked claws on each hand.",
        .fact = "One Allosaurus tail bone has a hole that fits a Stegosaurus spike.",
    },
    .{
        .id = "ankylosaurus",
        .name = "Ankylosaurus magniventris",
        .meaning = "\"fused lizard\"",
        .period = "Late Cretaceous",
        .from = 68,
        .to = 66,
        .length = 8,
        .mass = 8000,
        .looks = "A low, broad body covered in bony plates, a wide head and a heavy club on the tail.",
        .fact = "An adult could swing its tail club hard enough to break bone.",
    },
    .{
        .id = "triceratops",
        .name = "Triceratops horridus",
        .meaning = "\"three-horned face\"",
        .period = "Late Cretaceous",
        .from = 69,
        .to = 66,
        .length = 9,
        .mass = 10000,
        .looks = "Two long brow horns, a short nose horn, a parrot-like beak and a bony frill.",
        .fact = "The first horns, found in 1887, were thought to come from a giant bison.",
    },
    .{
        .id = "quetzalcoatlus",
        .name = "Quetzalcoatlus northropi",
        .meaning = "named for an Aztec serpent god",
        .period = "Late Cretaceous",
        .from = 67,
        .to = 66,
        .length = 11,
        .span = .wingspan,
        .mass = 250,
        .looks = "A pterosaur, not a dinosaur, with a very long neck, a toothless beak and a coat of fuzz.",
        .fact = "It probably took off by leaping higher than a person before its first wingbeat.",
    },
    .{
        .id = "brachiosaurus",
        .name = "Brachiosaurus altithorax",
        .meaning = "\"arm lizard\"",
        .period = "Late Jurassic",
        .from = 156,
        .to = 145,
        .length = 22,
        .mass = 46900,
        .looks = "A small head on a long, raised neck, front legs longer than the hind legs and a short tail.",
        .fact = "Scientists once thought it was too heavy for land and stood in water to hold itself up.",
    },
    .{
        .id = "spinosaurus",
        .name = "Spinosaurus aegyptiacus",
        .meaning = "\"spine lizard\"",
        .period = "Late Cretaceous",
        .from = 100,
        .to = 94,
        .length = 14,
        .mass = 7400,
        .looks = "A long, narrow snout like a crocodile's, a tall sail on its back and a deep, paddle-like tail.",
        .fact = "The first skeleton was destroyed when Munich was bombed in April 1944.",
    },
    .{
        .id = "tyrannosaurus",
        .name = "Tyrannosaurus rex",
        .meaning = "\"tyrant lizard king\"",
        .period = "Late Cretaceous",
        .from = 69,
        .to = 66,
        .length = 12.4,
        .mass = 9200,
        .looks = "A huge head with thick, bone-crushing teeth, powerful legs and tiny arms with two fingers each.",
        .fact = "Its bite was the strongest of any known land animal.",
    },
};

/// Sizes on the loading screen, where `Style.scale` is 1.
const line_h: f32 = 24;
/// The share of a row that "Lived" takes. "Size" has the rest.
const split: f32 = 0.6;
pub const height: f32 = 196;

/// The same sheet in two places.
pub const Style = struct {
    scale: f32 = 1,
    /// The picture's side, before scaling.
    side: f32 = 144,
    height: f32 = height,
    /// The tint of the picture, for fading in and out.
    picture: u32 = 0xffffff,
    heading: u32,
    text: u32,
    dim: u32,
    fact: u32,

    /// Where the words start, before scaling.
    fn textX(self: Style) f32 {
        return 24 + self.side + 24;
    }
};

/// The Dinosaurs window has narrower text, so its lines wrap once more.
pub const window = Style{
    .scale = 15.0 / 18.0,
    .side = 112,
    .height = 180,
    .heading = kit.head,
    .text = kit.text,
    .dim = kit.dim,
    .fact = kit.head,
};

/// "69 to 66 million years ago", or "About 66 million years ago".
fn age(buf: []u8, sheet: Sheet) Text {
    return (if (sheet.from == sheet.to)
        std.fmt.bufPrint(buf, "{s}, about {d} million years ago", .{ sheet.period, sheet.to })
    else
        std.fmt.bufPrint(buf, "{s}, {d} to {d} million years ago", .{ sheet.period, sheet.from, sheet.to })) catch unreachable;
}

/// Length in the player's height units, weight as the animal cards show it.
fn size(buf: []u8, sheet: Sheet, unit: prefs.Height) Text {
    const feet = unit == .feet;
    const span = if (feet) @round(sheet.length / 0.3048) else sheet.length;
    const label: Text = if (feet) "ft" else "m";
    const how: Text = if (sheet.span == .wingspan) "wingspan" else "long";
    const heavy = sheet.mass >= 1000;
    const mass = if (heavy) @round(sheet.mass / 100) / 10 else sheet.mass;
    return std.fmt.bufPrint(buf, "Up to {d} {s} {s}, {d} {s}", .{ span, label, how, mass, @as(Text, if (heavy) "t" else "kg") }) catch unreachable;
}

fn paragraph(c: Canvas, x: f32, top: f32, w: f32, body: Text, em: f32, step: f32, color: u32) !f32 {
    var rest = body;
    var y = top;
    while (rest.len > 0) : (y += step) try c.text(x, y, c.wrap(&rest, w, em), em, color);
    return y;
}

/// The sheet of a species in the park's catalog.
pub fn find(id: Text) ?Sheet {
    for (sheets) |sheet| if (std.mem.eql(u8, sheet.id, id)) return sheet;
    return null;
}

/// Draws the words and picture inside a panel. Returns where the words end.
pub fn draw(c: Canvas, sheet: Sheet, x: f32, y: f32, w: f32, style: Style) !f32 {
    const k = style.scale;
    const left = x + style.textX() * k;
    const room = w - (style.textX() + 24) * k;
    const body = Canvas.em(18) * k;
    const small = Canvas.em(14) * k;
    const title = Canvas.em(26) * k;
    const side = style.side * k;
    var icon: [48]u8 = undefined;
    const id = std.fmt.bufPrint(&icon, "dino_{s}", .{sheet.id}) catch unreachable;
    try font.symbol(c.mesh, c.width, c.height, x + 24 * k + c.inset, y + (style.height - side) / 2, side, id, style.picture);

    try c.title(left, y + 42 * k - title, sheet.name, title, style.heading);
    const meaning_x = left + c.titleWidth(sheet.name, title) + 16 * k;
    try c.line(meaning_x, y + 42 * k - body, left + room - meaning_x, sheet.meaning, body, style.dim);

    var buf: [96]u8 = undefined;
    const half = room * split;
    try c.text(left, y + 68 * k - small, "LIVED", small, style.dim);
    try c.line(left, y + 91 * k - body, half - 8, age(&buf, sheet), body, style.text);
    try c.text(left + half, y + 68 * k - small, "SIZE", small, style.dim);
    try c.line(left + half, y + 91 * k - body, room - half, size(&buf, sheet, c.ui.settings.height_unit), body, style.text);

    const next = try paragraph(c, left, y + 128 * k - body, room, sheet.looks, body, line_h * k, style.text);
    return try paragraph(c, left, next + 8 * k, room, sheet.fact, body, line_h * k, style.fact) - line_h * k + body;
}

test "every species has one fact sheet that fits its panel" {
    const t = std.testing;
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const species = catalog.data().species;
    try t.expectEqual(species.len, sheets.len);
    for (species) |kind| {
        var found: usize = 0;
        for (sheets) |sheet| if (std.mem.eql(u8, sheet.id, kind.id)) {
            found += 1;
            try t.expect(std.mem.startsWith(u8, sheet.name, kind.name));
        };
        try t.expectEqual(1, found);
    }
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    // The loading screen's canvas is never smaller than 1600 by 900.
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 1600, .height = 900 };
    var buf: [96]u8 = undefined;
    const loading = Style{ .heading = 0, .text = 0, .dim = 0, .fact = 0 };
    for (sheets) |sheet| {
        try t.expect(std.mem.indexOfScalar(u8, sheet.looks, ';') == null and std.mem.indexOfScalar(u8, sheet.fact, ';') == null);
        for ([_]Style{ loading, window }, [_]f32{ 1600.0 * 0.62, 653 }) |style, w| {
            const body = Canvas.em(18) * style.scale;
            const room = w - (style.textX() + 24) * style.scale;
            try t.expect(try draw(c, sheet, 0, 0, w, style) <= style.height - 6);
            try t.expect(c.titleWidth(sheet.name, Canvas.em(26) * style.scale) + 16 * style.scale + c.bodyWidth(sheet.meaning, body) <= room);
            try t.expect(c.bodyWidth(age(&buf, sheet), body) < room * split - 8);
            for (std.enums.values(prefs.Height)) |unit| try t.expect(c.bodyWidth(size(&buf, sheet, unit), body) < room * (1 - split));
        }
    }
    try t.expectEqualStrings("Up to 3.4 m long, 100 kg", size(&buf, sheets[1], .meters));
    try t.expectEqualStrings("Up to 36 ft wingspan, 250 kg", size(&buf, sheets[8], .feet));
}
