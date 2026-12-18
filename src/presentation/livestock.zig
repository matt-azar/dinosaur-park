//! Goats and pigs use permanent stock numbers. An index into the animal
//! table can change twice during a single trip in a ranger jeep.
const std = @import("std");
const clay = @import("../ui/clay.zig");
const park = @import("park");
const hud = @import("../ui/hud/hud.zig");
const dev = @import("../ui/management/development.zig");
const overlay = @import("../ui/hud/overlay.zig");
const control = @import("../game/dinosaurs/animal_control.zig");
const birth = @import("../game/wildlife/stock_birth.zig");
const rescue = @import("../game/wildlife/stock_rescue.zig");
const cargo = @import("../game/wildlife/stock_passenger.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const an = park.animals;
const SF = an.SF;
const ST = an.ST;
const Text = []const u8;
const print = std.fmt.bufPrint;
const dim = 0x68523c;
const width = 338;

pub const Action = union(enum) { follow, collect: u32, mother: u32 };

fn reason(err: anyerror) Text {
    return switch (err) {
        error.NoRangers => "Employ rangers to catch wild livestock.",
        error.AlreadyDispatched => "Rangers have the request for this animal.",
        error.NoCarnivoreExhibit => "No enclosure has a carnivore to feed.",
        error.NotWildStock => "Rangers catch wild goats and pigs outside exhibits.",
        error.AnimalUnavailable => "This animal is no longer here.",
        error.DispatchLimit => "The crews already have a full day of work.",
        else => @errorName(err),
    };
}

pub fn click(ui: *hud.Ui, s: *Sim, a: Action, orbit: anytype) void {
    const state = &ui.range;
    const current = state.tracking orelse return;
    switch (a) {
        .collect => |number| {
            if (number != current) return;
            s.submit(.{ .dispatch = .{ .task = .collect, .lot = number } }) catch |err| return ui.message(reason(err));
            ui.message("Ranger request queued.");
            return;
        },
        .mother => |number| {
            if (control.stockAt(s, number) == null) return;
            state.tracking = number;
            state.following = true;
        },
        .follow => state.following = !state.following,
    }
    if (state.following) {
        orbit.pitch = 0.38;
        orbit.distance = 9;
        state.update(s, orbit);
    }
}

pub fn position(s: *const Sim, n: u32) ?[3]f32 {
    if (control.stockAt(s, n)) |a| {
        if (a.has(SF.SF_GONE)) return null;
        return .{ @floatCast(a.x), @floatCast(a.y + 0.6), @floatCast(a.z) };
    }
    const worker = cargo.aboard(s, n) orelse return null;
    const e = s.population.?.registry.read(worker.duty.person) orelse return null;
    return .{ @floatCast(e.x), @floatCast(e.y + 1), @floatCast(e.z) };
}

pub fn pick(s: *const Sim, x: f64, z: f64, range: f64) ?u32 {
    const k = s.population.?.herd.kernel;
    var best = std.math.clamp(range * 0.014, 1.1, 4.5);
    var found: ?u32 = null;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.has(SF.SF_GONE) or a.number <= 0) continue;
        const dist = an.hyp(a.x - x, a.z - z);
        if (dist >= best) continue;
        best = dist;
        found = @intFromFloat(a.number);
    }
    return found;
}

fn activity(a: *const an.Stock) Text {
    if (a.has(SF.SF_CONTROLLED)) return "Under your control";
    return switch (@as(u8, @intFromFloat(a.state))) {
        ST.ST_REST => if (a.herd > 1) "Resting with the herd" else "Resting",
        ST.ST_FOLLOW => "Keeping close to its mother",
        ST.ST_REJOIN => if (a.herd > 1) "Catching up with the herd" else "Looking for others of its kind",
        ST.ST_FLEE => "Running for its life",
        ST.ST_MOVE => if (a.herd > 1) "Moving with the herd" else "Wandering",
        ST.ST_WATER => "Going to water",
        ST.ST_DRINK => "Drinking",
        ST.ST_FORAGE => "Looking for better grazing",
        ST.ST_SCAVENGE => "Eating a carcass",
        ST.ST_WATCH => "Keeping watch for the herd",
        ST.ST_WALLOW => "Wallowing in the mud",
        ST.ST_BUTT => "Butting heads with a rival",
        ST.ST_DEFEND => "Standing up to a carnivore",
        ST.ST_WARY => "Keeping clear of a carnivore",
        ST.ST_ASIDE => "Making way for a dinosaur",
        ST.ST_SHELTER => "Sheltering from the storm",
        ST.ST_SHADE => "Resting in the shade",
        ST.ST_SHY => "Keeping away from you",
        ST.ST_CURIOUS => "Curious about you",
        ST.ST_TRAFFIC => "Getting out of the way of a vehicle",
        else => if (a.hunger >= 1) "Starving" else if (a.kind == park.spatial.GOAT) "Grazing" else "Rooting for food",
    };
}

const Herd = struct {
    count: usize = 0,
    partner: bool = false,
    mother: ?u32 = null,

    fn observe(s: *const Sim, a: *const an.Stock) Herd {
        const k = s.population.?.herd.kernel;
        var h = Herd{};
        for (k.s_live, 0..) |live, i| {
            if (live == 0) continue;
            const other = k.stockRow(i);
            if (other.has(SF.SF_DEAD | SF.SF_GONE) or other.kind != a.kind) continue;
            h.count += 1;
            if (a.mother == @as(f64, @floatFromInt(i)) and a.growth < 1) h.mother = @intFromFloat(other.number);
            if (a.band <= 0 or a.band != other.band or a.region != other.region or other.growth < 1 or !other.has(SF.SF_MALE)) continue;
            if (other.age >= k.kinds[@intFromFloat(a.kind)].mature and an.hyp(other.x - a.x, other.z - a.z) < 32) h.partner = true;
        }
        return h;
    }
};

fn breeding(s: *const Sim, i: usize, v: Herd, buf: []u8) !Text {
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    if (a.has(SF.SF_MALE)) return "";
    const mature = b.kernel.kinds[@intFromFloat(a.kind)].mature;
    const wait = @max(mature - a.age, (1 - a.growth) * mature);
    if (wait > 0) return print(buf, "Can breed in about {d:.1} days.", .{wait});
    if (!v.partner) return "No grown male in her herd.";
    if (a.hunger > 0.7 or a.thirst > 0.7) return if (a.thirst > a.hunger) "Too thirsty to breed." else "Too hungry to breed.";
    const all = birth.census(b);
    if (all.room() == 0 or (!s.isReserve() and all.stock >= 1000)) return "No room for more livestock.";
    const rate = if (s.isReserve()) birth.pace(all.stock) else @as(f64, 1);
    if (rate <= 0) return "The reserve's grazing land cannot feed more young.";
    const left = (3 - b.stock.social[i].breed_days) / rate;
    return print(buf, "Expect {s} in about {d:.1} days.", .{ if (a.kind == park.spatial.GOAT) @as(Text, "kids") else "piglets", left });
}

fn line(c: hud.Canvas, x: f32, y: f32, text: Text, color: u32) !void {
    try c.line(x, y, 318, text, 12, color);
}
fn bar(c: hud.Canvas, x: f32, y: f32, name: Text, amount: f64) !void {
    const v = std.math.clamp(amount, 0, 1);
    const color: u32 = if (v < 0.25) dev.red else dev.jade;
    var tmp: [18]u8 = undefined;
    try c.text(x + 1, y, name, 11, dev.ink);
    try c.centered(x + 61, y, 40, try print(&tmp, "{d:.0}%", .{v * 100}), 10.5, color);
    try dev.progress(c, x, y + 17, 100, 5, v, color);
}

fn placement(c: hud.Canvas, height: f32) f32 {
    const beside = c.ui.settings.minimap and overlay.inspectorHeight(c) < height;
    const edge = if (beside) overlay.bounds(c, false).left else c.width;
    const dock: f32 = if (c.ui.settings.labels) 167 else 66;
    const available = clay.Rect{ .x = dock, .y = 64, .w = @max(width, edge - dock - 10), .h = height };
    return clay.anchor(available, width, height, .end, .start).x - c.inset;
}
fn heading(c: hud.Canvas, n: u32, goat: bool, height: f32) !f32 {
    const x = placement(c, height) + 10;
    var buf: [64]u8 = undefined;
    try c.plate(x - 10, 64, width, height);
    var headCells: [2]clay.Rect = undefined;
    clay.row(.{ .x = x, .y = 71, .w = width - 20, .h = 30 }, 6, &.{ 0, 40 }, &headCells);
    try c.title(headCells[0].x, headCells[0].y + 6, try print(&buf, "{s} #{d}", .{ if (goat) @as(Text, "Goat") else "Pig", n }), 18, dev.teal);
    try c.control(headCells[1], "×", .close, false);
    return x;
}

fn actions(x: f32, y: f32) [2]clay.Rect {
    var cells: [2]clay.Rect = undefined;
    clay.row(.{ .x = x, .y = y, .w = width - 20, .h = 30 }, 5, &.{ 126, 0 }, &cells);
    return cells;
}
fn trace(c: hud.Canvas, s: *const Sim, x: f32, y: f32) !void {
    const cells = actions(x, y);
    try c.control(cells[0], if (c.ui.range.following) "Stop following" else "Follow", .{ .livestock = .follow }, c.ui.range.following);
    if (s.isReserve()) try c.control(cells[1], "Return to reserve", .census, false);
}

fn need(s: *const Sim, a: *const an.Stock) ?Text {
    const map = &park.world.get().map;
    const tile = map.cellOf(a.x, a.z);
    const r = map.regionOf(tile.x, tile.z);
    if (r < 0) return null;
    const area = map.regionInfo(r) orelse return null;
    if (area.fresh.len == 0) return "No fresh water here. Dig a pond within reach.";
    if (a.hunger > 0.4 and s.population.?.herd.kernel.pasture.at(an.Ground.now(), @intCast(tile.x), @intCast(tile.z)) < 0.08) return "The ground here is eaten bare. Lay fresh grass.";
    return null;
}

pub fn draw(c: hud.Canvas, s: *const Sim, n: u32) !void {
    var buf: [180]u8 = undefined;
    const b = &s.population.?.herd;
    const i = control.stockRow(s, n) orelse {
        const driver = cargo.aboard(s, n) orelse return;
        const x = try heading(c, n, driver.passenger.kind == park.spatial.GOAT, 130);
        try line(c, x, 118, "In a ranger jeep on the way to a carnivore exhibit.", dev.teal);
        return trace(c, s, x, 155);
    };
    const a = b.kernel.stockRow(i);
    const goat = a.kind == park.spatial.GOAT;
    if (a.has(SF.SF_DEAD)) {
        const x = try heading(c, n, goat, 100);
        try line(c, x, 118, try print(&buf, "Carcass with {d:.0} kg of meat left.", .{b.stock.extra[i].meat_kg}), dim);
        return;
    }
    const bio = &b.stock.social[i];
    const kin = Herd.observe(s, a);
    const title: Text = if (a.growth < 1) if (goat) "Kid" else "Piglet" else if (a.has(SF.SF_MALE)) if (goat) "Billy" else "Boar" else if (goat) "Nanny" else "Sow";
    const origin: Text = if (bio.born) "Born here" else if (bio.source_lot != 0) "Released by a Livestock Feeder" else if (s.isReserve()) "Released on the reserve" else "Wild stock";
    const young = kin.mother != null;
    var family: [160]u8 = undefined;
    const reproduction = if (kin.mother != null)
        "No grass or water needed while nursing."
    else if (young)
        ""
    else
        try breeding(s, i, kin, &family);
    const warning = if (kin.mother != null) null else need(s, a);
    const outside = !s.isReserve() and rescue.wild(a) != null;
    const extra: f32 = (if (reproduction.len > 0) @as(f32, 23) else 0) + (if (warning != null) @as(f32, 23) else 0) + (if (outside) @as(f32, 25) else 0);
    const x = try heading(c, n, goat, 218 + extra);
    try line(c, x, 110, try print(&buf, "{s}   •   {s}", .{ title, origin }), dim);
    try line(c, x, 133, activity(a), dev.ink);
    try bar(c, x, 156, "Health", a.health);
    if (kin.mother) |mother| {
        try c.button(x + 109, 152, 209, 30, try print(&buf, "Suckled by #{d}", .{mother}), .{ .livestock = .{ .mother = mother } }, false);
    } else {
        try bar(c, x + 109, 156, "Food", 1 - a.hunger);
        try bar(c, x + 218, 156, "Water", 1 - a.thirst);
    }
    var age: [32]u8 = undefined;
    var group: [32]u8 = undefined;
    const size: Text = if (a.age > a.life - 1.5) "Old" else if (a.growth >= 1) "Full grown" else try print(&age, "{d:.0}% grown", .{@floor(100 * a.growth)});
    const herd_size: Text = if (a.herd <= 1) "Alone" else try print(&group, "Herd of {d:.0}{s}", .{ a.herd, if (a.herd > b.kernel.tune.Stock_HERD_SEEN) @as(Text, "+") else "" });
    try line(c, x, 190, try print(&buf, "{d:.1} days old   •   {s}   •   {s}", .{ a.age, size, herd_size }), dim);
    const kg = b.stock.kinds[@intFromFloat(a.kind)].meat_kg * (0.2 + 0.8 * a.growth);
    try line(c, x, 213, try print(&buf, "{d:.0} kg of meat   •   {s} in the park   {d}", .{ kg, if (goat) @as(Text, "Goats") else "Pigs", kin.count }), dim);
    var y: f32 = 236;
    if (warning) |text| {
        try line(c, x, y, text, dev.red);
        y += 23;
    }
    if (reproduction.len > 0) {
        try line(c, x, y, reproduction, dim);
        y += 23;
    }
    var offer: ?Text = null;
    if (outside) {
        if (rescue.request(s, n)) |job| {
            const connected = rescue.reachable(s, job);
            try line(c, x, y, if (connected) "Wild. Rangers can take it to a carnivore pen for free." else "Wild. Connect a ranger route through a gate.", if (connected) dev.teal else dev.red);
            offer = if (connected) "Have rangers catch it" else "Queue a ranger catch";
        } else |err| {
            var message = reason(err);
            var color: u32 = if (err == error.AlreadyDispatched) dev.teal else dim;
            if (err == error.AlreadyDispatched) for (s.ops.orders.items) |order| {
                if (order.work.task != .collect or order.work.lot != n or order.worker != null) continue;
                if (!rescue.reachable(s, .{ .number = n, .pickup = rescue.wild(a).?, .destination = order.work.cell })) {
                    message = "Waiting for a ranger route. Add a gate or road.";
                    color = dev.red;
                }
                break;
            };
            try line(c, x, y, message, color);
        }
        y += 25;
    }
    try trace(c, s, x, y + 7);
    if (offer) |label| try c.control(actions(x, y + 7)[1], label, .{ .livestock = .{ .collect = n } }, false);
}

test "stock family: clicking a nursing kid or piglet leads to its mother until she dies" {
    const t = std.testing;
    var world = try @import("../game/dinosaurs/life_test.zig").Scene.init(true);
    defer world.deinit();
    const s = &world.s;
    const b = &s.population.?.herd;
    var mesh = @import("rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]usize{ park.spatial.GOAT, park.spatial.PIG }, 0..) |kind, pair| {
        const mother = try birth.grown(b, kind, 58, 43);
        const child = try birth.grown(b, kind, 59, 43);
        const baby = b.kernel.stockRow(pair * 2 + 1);
        baby.age = 0;
        baby.growth = 0.1;
        baby.mother = @floatFromInt(pair * 2);
        b.stock.social[pair * 2 + 1].born = true;
        for ([_]bool{ true, false }) |living| {
            b.kernel.stockRow(pair * 2).put(SF.SF_DEAD, !living);
            var ui = hud.Ui{};
            ui.range.tracking = child;
            const c = hud.Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 };
            var orbit = struct { pitch: f32 = 0, distance: f32 = 0, target: [3]f32 = @splat(0) }{};
            try draw(c, s, child);
            try t.expect(mesh.vertices.items.len > 0);
            for (ui.hits[0..ui.used]) |hit| {
                try t.expect(hit.rect.x >= 0 and hit.rect.y >= 0 and hit.rect.x + hit.rect.w <= c.width and hit.rect.y + hit.rect.h <= c.height);
                if (hit.action != .livestock or hit.action.livestock != .mother) continue;
                click(&ui, s, hit.action.livestock, &orbit);
            }
            try t.expectEqual(living, ui.range.following);
            try t.expectEqual(if (living) mother else child, ui.range.tracking.?);
            if (living) {
                try t.expectEqual(position(s, mother).?, orbit.target);
                try draw(c, s, mother);
            }
            mesh.clear();
        }
    }
}
