//! Goats and pigs use permanent stock numbers. An index into the animal
//! table can change twice during a single trip in a ranger jeep.
const std = @import("std");
const clay = @import("../ui/clay.zig");
const park = @import("park");
const felt = park.animals.felt;
const hud = @import("../ui/hud/hud.zig");
const dev = @import("../ui/management/development.zig");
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
const kit = @import("../ui/management/kit.zig");
const condition = @import("../game/dinosaurs/condition.zig");
const inspector = @import("../ui/management/inspection.zig");
const dim = kit.dim;
const width = 336;

pub const Action = union(enum) { follow, collect: u32, treat: u32, mother: u32, play: u32 };

fn reason(err: anyerror) Text {
    return switch (err) {
        error.NoRangers, error.RangerStationRequired => dev.reason(err),
        error.AlreadyDispatched => "Rangers have the request for this animal.",
        error.NoCarnivoreExhibit => "No enclosure has a carnivore to feed.",
        error.NotWildStock => "Rangers catch wild goats and hogs outside exhibits.",
        error.AnimalUnavailable => "This animal is no longer here.",
        error.NothingToTreat => "A ranger can do no more for it now.",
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
        .treat => |number| {
            if (number != current) return;
            s.submit(.{ .dispatch = .{ .task = .care, .lot = number } }) catch |err| return ui.message(reason(err));
            ui.message("Ranger request queued.");
            return;
        },
        .mother => |number| {
            if (control.stockAt(s, number) == null) return;
            state.tracking = number;
            state.following = true;
        },
        .follow => state.following = !state.following,
        .play => return,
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

fn activity(a: *const an.Stock, tired: f64) Text {
    if (a.has(SF.SF_CONTROLLED)) return "Under your control";
    return switch (@as(u8, @intFromFloat(a.state))) {
        ST.ST_REST => if (tired >= park.tiredness.winded) "Sleeping off exhaustion" else if (a.herd > 1) "Resting with the herd" else "Resting",
        ST.ST_FOLLOW => "Keeping close to its mother",
        ST.ST_REJOIN => if (a.herd > 1) "Catching up with the herd" else "Looking for others of its kind",
        ST.ST_FLEE => "Running for its life",
        ST.ST_MOVE => if (a.herd > 1) "Moving with the herd" else "Wandering",
        ST.ST_WATER => "Going to water",
        ST.ST_DRINK => "Drinking",
        ST.ST_FORAGE => "Looking for better grazing",
        ST.ST_SCAVENGE => "Scavenging",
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
    if (wait > 0) return print(buf, "Will breed in about {d:.1} days.", .{wait});
    if (!v.partner) return "Will not breed: no grown male in her herd.";
    const ready = birth.vigor(b, i);
    if (ready == 0) return if (a.thirst > 0.7) "Will not breed: too thirsty." else if (a.hunger >= 1) "Will not breed: too hungry." else "Will not breed: too thin.";
    const all = birth.census(b);
    if (all.room() == 0 or (!s.isReserve() and all.stock >= 1000)) return "Will not breed: no room for more livestock.";
    const rate = if (s.isReserve()) birth.pace(all.stock) else @as(f64, 1);
    if (rate <= 0) return "Will not breed: grazing land cannot feed more young.";
    const left = (birth.litter_days - b.stock.social[i].breed_days) / (rate * ready);
    return print(buf, "Will have {s} in about {d:.1} days.", .{ if (a.kind == park.spatial.GOAT) @as(Text, "kids") else "piglets", left });
}

fn line(c: hud.Canvas, x: f32, y: f32, text: Text, color: u32) !void {
    try dev.line(c, x, kit.capTop(y, 15), 320, text, kit.body, color);
}

fn wrappedHeight(c: hud.Canvas, text: Text) f32 {
    var rest = text;
    var h: f32 = 0;
    while (rest.len > 0) {
        _ = dev.wrap(c, &rest, 320, kit.body);
        h += 25;
    }
    return if (h > 0) h + 1 else 0;
}

fn wrapped(c: hud.Canvas, x: f32, y: *f32, text: Text, color: u32) !void {
    var rest = text;
    while (rest.len > 0) {
        const part = dev.wrap(c, &rest, 320, kit.body);
        try dev.line(c, x, kit.capTop(y.*, 15), 320, part, kit.body, color);
        y.* += 25;
    }
    y.* += 1;
}

fn bar(c: hud.Canvas, x: f32, y: f32, name: Text, amount: f64) !void {
    const v: f32 = @floatCast(std.math.clamp(amount, 0, 1));
    try dev.line(c, x, kit.capTop(y, 15), 96, name, kit.body, kit.text);
    try kit.miniBar(c, x + 100, y + 5, 220, 12, v, kit.needColor(v));
}

fn placement(c: hud.Canvas) f32 {
    return @max(10, c.width - width - 10 - c.inset);
}

fn heading(c: hud.Canvas, n: u32, goat: bool, height: f32) !f32 {
    const px = placement(c);
    var buf: [64]u8 = undefined;
    try inspector.inspectorFrame(c, px, width, height, try print(&buf, "{s} {d}", .{ if (goat) @as(Text, "Goat") else "Feral hog", n }));
    return px + 8;
}

// Follow, Play and, in a reserve, the way back to its census.
fn actions(x: f32, y: f32, reserve: bool, playable: bool) [3]clay.Rect {
    const play: f32 = if (playable) 64 else 0;
    const gap: f32 = if (playable) 4 else 0;
    const follow: f32 = if (reserve) 120 else 320 - play - gap;
    const back = x + follow + gap + play + 4;
    return .{
        .{ .x = x, .y = y, .w = follow, .h = 30 },
        .{ .x = x + follow + gap, .y = y, .w = play, .h = 30 },
        .{ .x = back, .y = y, .w = x + 320 - back, .h = 30 },
    };
}

fn trace(c: hud.Canvas, s: *const Sim, x: f32, y: f32, n: ?u32) !void {
    const cells = actions(x, y, s.isReserve(), n != null);
    try c.control(cells[0], if (c.ui.range.following) "Stop following" else "Follow", .{ .livestock = .follow }, c.ui.range.following);
    if (n) |number| try c.featured(cells[1], "Play", .{ .livestock = .{ .play = number } });
    if (s.isReserve()) try c.control(cells[2], "Return to reserve", .census, false);
}

fn need(s: *const Sim, a: *const an.Stock, sick: bool) ?Text {
    if (sick) return "Sick. It can pass the illness to others of its kind.";
    const map = &park.world.get().map;
    const tile = map.cellOf(a.x, a.z);
    const r = map.regionOf(tile.x, tile.z);
    if (r < 0) return null;
    const area = map.regionInfo(r) orelse return null;
    if (area.fresh.len == 0) return "No water it can walk to: it drinks from ponds and lakes.";
    if (a.hunger > 0.4 and @import("../game/wildlife/stock_day.zig").foodAt(&s.population.?.herd, a, @intCast(tile.x), @intCast(tile.z)) < 0.08) return "The ground here is eaten bare.";
    return null;
}

pub fn draw(c: hud.Canvas, s: *const Sim, n: u32) !void {
    var buf: [220]u8 = undefined;
    const b = &s.population.?.herd;
    const i = control.stockRow(s, n) orelse {
        const driver = cargo.aboard(s, n) orelse return;
        const x = try heading(c, n, driver.passenger.kind == park.spatial.GOAT, 130);
        try line(c, x, 106, "In a ranger jeep on the way to a carnivore exhibit.", kit.good);
        return trace(c, s, x, 140, null);
    };
    const a = b.kernel.stockRow(i);
    const goat = a.kind == park.spatial.GOAT;
    const bio = &b.stock.social[i];
    const title: Text = if (a.growth < 1) if (goat) "Kid" else "Piglet" else if (a.has(SF.SF_MALE)) if (goat) "Billy" else "Boar" else if (goat) "Nanny" else "Sow";
    const origin: Text = if (bio.born) "Born in the park" else if (bio.source_lot != 0) "Let out by a Livestock Feeder" else if (s.isReserve()) "Released by hand" else "Wild stock";
    var sub_buf: [140]u8 = undefined;
    if (a.has(SF.SF_DEAD)) {
        const x = try heading(c, n, goat, 50 + 26 * 3);
        try line(c, x, 106, try print(&sub_buf, "{s}. {s}.", .{ title, origin }), dim);
        var state_buf: [64]u8 = undefined;
        try line(c, x, 132, try print(&state_buf, "Carcass: {d:.0} kg of meat left", .{@max(0, b.stock.extra[i].meat_kg)}), kit.bad);
        try line(c, x, 158, try print(&buf, "About {d:.0} kg of meat left.", .{@max(0, b.stock.extra[i].meat_kg)}), dim);
        return;
    }
    const kin = Herd.observe(s, a);
    var age_buf: [32]u8 = undefined;
    var days_buf: [32]u8 = undefined;
    var herd_buf: [64]u8 = undefined;
    var meat_buf: [140]u8 = undefined;
    var family: [160]u8 = undefined;
    const plural: Text = if (goat) "goats" else "hogs";
    const days: u32 = @intFromFloat(@max(0, @floor(a.age)));
    const stay: Text = if (days == 0) "Less than a day" else try print(&days_buf, "{d} day{s}", .{ days, if (days == 1) @as(Text, "") else "s" });
    const size: Text = if (a.age > a.life - 1.5) "Old." else if (a.growth >= 1) "Full grown." else try print(&age_buf, "{d:.0}% grown.", .{@floor(100 * a.growth)});
    const age_text = try print(&buf, "{s} in the park. {s}", .{ stay, size });
    var count_buf: [32]u8 = undefined;
    const herd_text = if (a.herd <= 1)
        try print(&herd_buf, "Alone: no other {s} nearby.", .{plural})
    else
        try print(&herd_buf, "In a herd of {s} {s}.", .{ if (a.herd > b.kernel.tune.Stock_HERD_SEEN) try print(&count_buf, "{d:.0} or more", .{a.herd}) else try print(&count_buf, "{d:.0}", .{a.herd}), plural });
    const kg = @import("../game/dinosaurs/dino_damage.zig").stockMeat(b, a);
    const meat_text = try print(&meat_buf, "A carnivore gets {d:.0} kg of meat from it. The park has {d} {s}.", .{ kg, kin.count, plural });
    const reproduction = if (kin.mother != null) "" else try breeding(s, i, kin, &family);
    const ill = b.stock.illness[i].left > 0;
    const body = &b.stock.bodies[i];
    var hurt_buf: [96]u8 = undefined;
    const hurt = try @import("../ui/management/animal_card.zig").wounded(body.lame, body.wound, &hurt_buf);
    var thin_buf: [96]u8 = undefined;
    const thin: Text = if (condition.word(body)) |word| try print(&thin_buf, "{s} from days of poor feeding.", .{word}) else "";
    const warning = if (kin.mother != null and !ill) null else need(s, a, ill);
    const treating = s.ops.treating(n);
    const outside = !s.isReserve() and !treating and rescue.wild(a) != null;
    var outside_msg: Text = "";
    var outside_color: u32 = dim;
    var offer: ?Text = null;
    if (outside) {
        if (rescue.request(s, n)) |job| {
            const connected = rescue.reachable(s, job);
            outside_msg = if (connected) "Wild: it lives outside any enclosure." else "Wild. Connect a ranger route through a gate.";
            outside_color = if (connected) dim else kit.bad;
            offer = if (connected) "Have rangers catch it" else "Queue a ranger catch";
        } else |err| {
            outside_msg = reason(err);
            outside_color = if (err == error.AlreadyDispatched) kit.good else dim;
            if (err == error.AlreadyDispatched) for (s.ops.orders.items) |order| {
                if (order.work.task != .collect or order.work.lot != n or order.worker != null) continue;
                if (!rescue.reachable(s, .{ .number = n, .pickup = rescue.wild(a).?, .destination = order.work.cell })) {
                    outside_msg = "Waiting for a ranger route. Add a gate or road.";
                    outside_color = kit.bad;
                }
                break;
            };
        }
    }
    var body_h: f32 = 26 + 26 + 26 + 26;
    if (kin.mother != null) body_h += 34 else body_h += 26 + 26;
    if (warning) |text| body_h += wrappedHeight(c, text);
    body_h += wrappedHeight(c, hurt) + wrappedHeight(c, thin);
    body_h += wrappedHeight(c, age_text);
    body_h += wrappedHeight(c, herd_text);
    if (reproduction.len > 0) body_h += wrappedHeight(c, reproduction);
    body_h += wrappedHeight(c, meat_text);
    if (outside) body_h += wrappedHeight(c, outside_msg);
    const care = !s.isReserve() and s.catalog != null and !treating and !s.ops.collecting(n) and @import("../game/wildlife/stock_body.zig").treatable(b, i);
    var care_buf: [48]u8 = undefined;
    if (treating) body_h += 26;
    if (care or offer != null) body_h += 34;
    body_h += 30;
    const x = try heading(c, n, goat, 50 + body_h);
    var y: f32 = 106;
    try line(c, x, y, try print(&sub_buf, "{s}. {s}.", .{ title, origin }), dim);
    y += 26;
    try line(c, x, y, activity(a, b.kernel.stock_tired.items[i]), kit.text);
    y += 26;
    try bar(c, x, y, "Health", a.health);
    y += 26;
    try bar(c, x, y, "Rested", 1 - b.kernel.stock_tired.items[i]);
    y += 26;
    if (kin.mother) |mother| {
        var mom_buf: [64]u8 = undefined;
        try c.button(x, y, 320, 30, try print(&mom_buf, "Suckled by {s} {d}", .{ if (goat) @as(Text, "Goat") else "Feral hog", mother }), .{ .livestock = .{ .mother = mother } }, false);
        y += 34;
    } else {
        try bar(c, x, y, "Food", 1 - felt(a.hunger));
        y += 26;
        try bar(c, x, y, "Water", 1 - felt(a.thirst));
        y += 26;
    }
    if (warning) |text| try wrapped(c, x, &y, text, if (a.hunger > 0.4) kit.warn else kit.bad);
    if (hurt.len > 0) try wrapped(c, x, &y, hurt, kit.warn);
    if (thin.len > 0) try wrapped(c, x, &y, thin, if (body.flesh < 0.5) kit.bad else kit.warn);
    try wrapped(c, x, &y, age_text, dim);
    try wrapped(c, x, &y, herd_text, dim);
    if (reproduction.len > 0) {
        const rep_color: u32 = if (std.mem.startsWith(u8, reproduction, "Will have")) dim else kit.warn;
        try wrapped(c, x, &y, reproduction, rep_color);
    }
    try wrapped(c, x, &y, meat_text, dim);
    if (outside) try wrapped(c, x, &y, outside_msg, outside_color);
    if (treating) {
        const comes = @import("../game/staff/dispatch_ranger.zig").reaches(s, n);
        try line(c, x, y, if (comes) "A ranger will come to treat it." else "Waiting for a ranger route. Add a gate or road.", if (comes) kit.good else kit.bad);
        y += 26;
    }
    // Side by side when there are both.
    const half: f32 = if (care and offer != null) 158 else 320;
    if (care) {
        const label = try dev.costLabel(&care_buf, if (half < 320) "Treat " else "Have a ranger treat it ", s.catalog.?.data().settings.treat_cost);
        try c.control(.{ .x = x, .y = y, .w = half, .h = 30 }, label, .{ .livestock = .{ .treat = n } }, false);
    }
    if (offer) |label| try c.control(.{ .x = x + 320 - half, .y = y, .w = half, .h = 30 }, label, .{ .livestock = .{ .collect = n } }, false);
    if (care or offer != null) y += 34;
    try trace(c, s, x, y, if (a.has(SF.SF_DEAD)) null else n);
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
