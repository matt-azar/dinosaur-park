//! Activity and operating constraints for the selected lot.
const std = @import("std");
const clay = @import("../clay.zig");
const park = @import("park");
const Body = @import("counsel.zig").Body;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Entry = @import("../../game/buildings/building_records.zig").Entry;
const payroll = @import("../../game/economy/economy_payroll.zig");
const Venue = @import("../../game/visitors/visitor_books.zig").Venue;
const Text = []const u8;
const hud = @import("../hud/hud.zig");
const dev = @import("development.zig");
const inspector = @import("inspection.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const print = std.fmt.bufPrint;
const kit = @import("kit.zig");
const ink = kit.text;
const teal = kit.good;
const rust = kit.bad;
const dim = kit.dim;

const services = @import("../../game/visitors/services.zig");
const site = @import("../../game/buildings/building_site.zig");
const activity = @import("../../game/staff/operation_records.zig");
const feed = @import("../../game/buildings/building_feed.zig");

fn line(b: *Body, t: Text, col: u32) !void {
    if (inspector.live(b)) return dev.bodyText(b, t, kit.body, 26, col);
    try b.paragraph(0, b.w, t, 10, 20, col);
    b.y += 4;
}
fn button(b: *Body, t: Text, a: hud.Action) !void {
    if (b.visible(b.y, 30)) {
        const c = b.c.?;
        const bw = if (inspector.live(b)) @min(b.w, hud.Canvas.labelWidth(t, kit.body) + 18) else @min(b.w, 240);
        const slot = clay.anchor(.{ .x = b.x, .y = b.y, .w = b.w, .h = 30 }, bw, 30, .start, .start);
        try c.control(slot, t, a, false);
    }
    b.y += if (inspector.live(b)) @as(f32, 34) else 35;
}

fn feeder(b: *Body, s: *const Sim, e: Entry) !void {
    const world = &park.world.get().map;
    const data = s.catalog.?.data();
    const def = e.definition(data);
    var buf: [250]u8 = undefined;
    if (def.diet != .carnivore) {
        var sides = feed.Sides.start(def, e.site);
        var sides_open: usize = 0;
        while (sides.next(world)) |_| sides_open += 1;
        if (sides_open == 0) try line(b, "Walled in. Leave open ground on one side for the animals.", rust) else try line(b, try print(&buf, "Feeding places available    {d}", .{sides_open}), teal);
        return;
    }
    const herd = &s.population.?.herd;
    const station = for (herd.stock.feeders) |gate| {
        if (gate.lot == e.id) break gate;
    } else return line(b, "Waiting for the feeder to connect.", dim);
    var goats: usize = 0;
    var pigs: usize = 0;
    var released: usize = 0;
    const flags = park.animals.SF;
    for (herd.kernel.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const animal = herd.kernel.stockRow(i);
        if (animal.has(flags.SF_DEAD | flags.SF_GONE)) continue;
        if (animal.kind == park.spatial.GOAT) goats += 1 else pigs += 1;
        if (herd.stock.social[i].source_lot == e.id) released += 1;
    }
    const full = if (s.isReserve()) @import("../../game/wildlife/stock_birth.zig").census(herd).room() == 0 else goats + pigs >= 1000;
    if (inspector.live(b) and e.feeding and station.high > 0) {
        if (b.visible(b.y, 25)) try dev.info(b.c.?, b.x + b.w - 12, b.y + 5, try print(&buf, "Pauses at {d} animals in this enclosure and restarts at {d} or fewer.", .{ station.high, station.low }));
        b.w -= 18;
    }
    if (!e.feeding) try line(b, "Switched off. Livestock already released stay in the park.", rust) else if (!station.on) try line(b, "Walled in. Leave open ground beside this feeder.", rust) else if (full) try line(b, "The island has reached its animal limit.", rust) else if (station.paused) try line(b, "Paused. This enclosure has enough goats and pigs.", dim) else {
        const minutes = @max(1, @round(station.left_s * 960 / data.settings.day_length));
        try line(b, try print(&buf, "Next goat or pig in about {d:.0} park minutes.", .{minutes}), dim);
    }
    if (inspector.live(b) and e.feeding and station.high > 0) b.w += 18;
    if (@import("../../game/missions/plot_line.zig").offering(s, e.id))
        try line(b, "This is Moby’s last working feeder. Removing it or switching it off breaks the peace.", rust);
    try button(b, if (e.feeding) "Switch off" else "Switch on", .{ .park_control = .{ .feeder = .{ .id = e.id, .on = !e.feeding } } });
    if (inspector.live(b)) {
        if (b.visible(b.y, 42)) {
            const c = b.c.?;
            const stride = (b.w + 4) / 3;
            for ([_]Text{ "GOATS", "PIGS", "FROM HERE" }, [_]usize{ goats, pigs, released }, 0..) |label, count, i| {
                try dev.stat(c, b.x + stride * @as(f32, @floatFromInt(i)), b.y, stride - 4, label, try print(&buf, "{d}", .{count}));
            }
            if (c.area(b.x + 2 * stride, b.y, stride - 4, 42, .block)) dev.hint(c, "Living animals this feeder let out.");
        }
        b.y += 46;
    } else try line(b, try print(&buf, "Goats    {d}      Pigs    {d}      From here    {d}", .{ goats, pigs, released }), teal);
    if (!inspector.live(b) and station.high > 0) try line(b, try print(&buf, "Pauses at {d} animals in this enclosure and restarts at {d} or fewer.", .{ station.high, station.low }), dim);
    if (feed.balance(world, herd, data, station.cell)) |meat| {
        const color: u32 = if (meat.supply >= meat.need) teal else rust;
        const share = meat.supply / @max(1, meat.need);
        if (inspector.live(b)) {
            if (meat.need > 0) {
                if (b.visible(b.y, 25)) {
                    const c = b.c.?;
                    try inspector.meter(c, b.x, b.y, b.w, "Meat supplied", try print(&buf, "{d:.0} / {d:.0} kg", .{ meat.supply, meat.need }), share);
                    if (c.area(b.x, b.y, b.w, 25, .block)) dev.hint(c, "Daily meat supply from this enclosure’s feeders and the amount its carnivores need.");
                }
                b.y += 29;
            }
            return;
        }
        try line(b, try print(&buf, "Daily meat supply    {d:.0} of {d:.0} kg", .{ meat.supply, meat.need }), color);
        if (b.visible(b.y, 10)) try @import("development.zig").progress(b.c.?, b.x, b.y, b.w, 10, @min(1, share), color);
        b.y += 17;
    }
}

fn servicePhase(d: *const activity.Duty) Text {
    if (d.blocked_since != 0) return "route blocked";
    if (d.change != null) return "changing shifts";
    return switch (d.phase) {
        .idle => "ready",
        .outbound => "on the way",
        .working => switch (d.job.task) {
            .survey => "asking guests",
            .patrol, .security => "patrolling",
            .sweep => "cleaning",
            .repair, .mend => "repairing",
            .care, .medical => "treating a patient",
            .tend, .mow => "gardening",
            .collect => "collecting livestock",
            .rescue => "returning an animal",
            .spay, .shield, .settle => "working with animals",
            .assist => "assisting guests",
            .inspect => "inspecting",
        },
        .returning => "returning",
        .boarding => "boarding passengers",
        .touring => "on tour",
        .calling => "at a stop",
        .driving => "driving",
        .delivering => "delivering",
    };
}

fn workers(b: *Body, s: *const Sim, e: Entry, bill: *const payroll.Bill) !void {
    const data = s.catalog.?.data();
    const kind = e.definition(data).kind;
    const role = payroll.Role.fromKind(kind);
    if (role == null and kind != .helipad and kind != .clinic) return;
    var buf: [166]u8 = undefined;
    const def = e.definition(data);
    const staff_chip = inspector.live(b) and role != null and def.price == 0 and def.meal_price == 0 and def.items.len == 0;
    if (role) |job| {
        if (bill.filled.get(job) == 0) try line(b, "No one is employed here. Hire someone in Staff.", rust) else if (!staff_chip) try line(b, try print(&buf, "Wages    ${d} per employee each day", .{job.wage(data)}), dim);
    }
    for (s.ops.actors.items) |*actor| {
        const d = &actor.duty;
        if (d.post.lot != e.id) continue;
        const who: Text = switch (d.post.role) {
            .maintenance => "Mechanic",
            .tour => "Tour driver",
            .old_truck => "Truck",
            .security => "Security cart",
            .cleaner => "Cleaner",
            .gardener => "Gardener",
            .surveyor => "Surveyor",
            .guard => "Guard",
            .manager => "Dave",
            .paleontologist => "Paula",
            .ranger => "Ranger",
            .bus => "Bus driver",
            .medic => "Medic",
            .helicopter => "Pilot",
            else => "Employee",
        };
        if (@import("../../game/simulation/people_names.zig").staff(s, d.person)) |person| {
            try line(b, try print(&buf, "{s} {s}, {s}    •    {s}    •    {d} jobs done", .{ person.first, person.last, who, servicePhase(d), d.finished }), if (d.blocked_since == 0) dim else rust);
        } else try line(b, try print(&buf, "{s}    •    {s}    •    {d} jobs done", .{ who, servicePhase(d), d.finished }), if (d.blocked_since == 0) dim else rust);
    }
    if (!staff_chip and (role == null or !role.?.permanent())) try button(b, "Staff and shifts", .{ .key = 'j' });
}

fn housing(b: *Body, s: *Sim, e: Entry, bill: *const payroll.Bill) !void {
    const data = s.catalog.?.data();
    const def = e.definition(data);
    var buf: [182]u8 = undefined;
    if (def.kind == .lodge) {
        var beds = bill.lodged;
        for (s.buildings.rows.items) |row| {
            if (row.id >= e.id) break;
            if (row.ready <= s.time.tick) beds -|= row.definition(data).beds;
        }
        const here = @min(beds, def.beds);
        try line(b, try print(&buf, "Residents    {d} of {d}    •    Rent    ${d} a day", .{ here, def.beds, here * payroll.lodge_rent }), teal);
        if (bill.hotel != 0) try line(b, try print(&buf, "{d} more employees use {d} hotel rooms.", .{ bill.hotel, bill.rooms }), dim);
        if (bill.commuters != 0) try line(b, try print(&buf, "{d} commute from the mainland for ${d} a day.", .{ bill.commuters, bill.transport }), rust);
        return;
    }
    const i = s.buildings.index(e.id).?;
    const held = if (i < s.ops.reserved_rooms.len) s.ops.reserved_rooms[i] else 0;
    var occupied: usize = 0;
    for (s.visits.parties.items) |*party| if (party.lodging == e.id) {
        occupied += party.rooms();
    };
    if (inspector.live(b)) {
        if (b.visible(b.y, 25)) {
            const c = b.c.?;
            const fraction = @as(f64, @floatFromInt(occupied)) / @as(f64, @floatFromInt(@max(1, def.rooms)));
            try inspector.meter(c, b.x, b.y, b.w, "Rooms booked", try print(&buf, "{d} / {d}", .{ occupied, def.rooms }), fraction);
            if (c.area(b.x, b.y, b.w, 25, .block)) dev.hint(c, "Happy guests may book rooms near the end of their day. Tourists stay longer and higher prices put guests off.");
        }
        b.y += 29;
        if (held > 0) try line(b, try print(&buf, "Employees hold {d} room{s} free of charge. Build an Employee Lodge to free them up.", .{ held, if (held == 1) @as(Text, "") else "s" }), 0x935018);
    } else try line(b, try print(&buf, "Rooms booked    {d} of {d}    •    Staff rooms    {d}", .{ occupied, def.rooms, held }), teal);
    if (@import("../../game/missions/story.zig").roomBonus(s, e.id, 100) != 0) try line(b, "Sea view bonus adds 10% to room income.", teal);
    const ticks = @import("../../game/economy/economy.zig").dayTicks(data);
    var shown: usize = 0;
    for (s.visits.parties.items) |*party| {
        if (party.lodging != e.id) continue;
        shown += 1;
        if (shown > 8) continue;
        var name: [110]u8 = undefined;
        const person = @import("guests_labels.zig").name(s, party, &party.members[0]);
        const nights = (party.through -| s.time.tick + ticks - 1) / ticks;
        try line(b, try print(&buf, "{s}    •    {d} nights left", .{ try person.full(&name), nights }), dim);
    }
    if (shown > 8) try line(b, try print(&buf, "And {d} more groups.", .{shown - 8}), dim);
}

fn buses(b: *Body, s: *const Sim, e: Entry) !void {
    var buf: [177]u8 = undefined;
    var found = false;
    var waiting: usize = 0;
    for (s.ops.rides.items) |trip| {
        if (trip.phase != .waiting or trip.board != e.id) continue;
        waiting += if (s.visits.party(trip.party)) |party| party.size else 1;
    }
    for (s.network.lines, 0..) |*route, i| {
        if (route.index(e.id) == null and std.mem.findScalar(u32, route.depots, e.id) == null) continue;
        if (!found and e.definition(s.catalog.?.data()).kind == .bus_stop) try line(b, try print(&buf, "{d} passengers waiting", .{waiting}), teal);
        found = true;
        try line(b, try print(&buf, "Line {d}    •    {d} stops    •    Every {d:.0}s", .{ i + 1, route.stops.len, route.gap() }), teal);
    }
    if (!found) try line(b, "No service. Connect a depot and two stops by road, provide paths beside the stops and hire a driver.", rust);
}

fn near(e: Entry, x: i64, z: i64) bool {
    const dx = x - e.site.x;
    const dz = z - e.site.z;
    const distance = @as(f64, @floatFromInt(dx * dx + dz * dz));
    const cell = park.world.get().map.cellSize();
    return distance * cell * cell <= 80 * 80;
}

fn grounds(b: *Body, s: *const Sim, e: Entry) !void {
    const map = &park.world.get().map;
    const blocks = &map.upkeep;
    var buf: [222]u8 = undefined;
    var over: usize = 0;
    var n: usize = 0;
    const date = services.growingClock(s);
    for (s.ops.services.grounds.blocks, 0..) |kind, i| {
        if (kind == .remote) continue;
        const index: i64 = @intCast(i);
        const x = @mod(index, blocks.blocks) * blocks.block_size;
        const z = @divTrunc(index, blocks.blocks) * blocks.block_size;
        if (!near(e, x, z)) continue;
        n += 1;
        if (blocks.length(index, date) > 0.55) over += 1;
    }
    if (n != 0) try line(b, try print(&buf, "{d}% of the grass along paths within 80 m is overgrown.", .{(over * 100 + n / 2) / n}), if (over * 10 > n) rust else teal);
    for (s.buildings.rows.items) |lot| {
        const def = lot.definition(s.catalog.?.data());
        if (!def.tend or lot.ready > s.time.tick or !near(e, lot.site.x, lot.site.z)) continue;
        const care = services.gardenCare(s, lot.id);
        try line(b, try print(&buf, "{s}    •    {d:.0}% tended", .{ def.name, 100 * care }), if (care > 0.5) teal else rust);
    }
}

fn service(b: *Body, s: *const Sim, e: Entry, v: *const Venue) !void {
    const data = s.catalog.?.data();
    const def = e.definition(data);
    if (def.serves == null and def.also.len == 0 and def.kind != .viewing and def.kind != .shelter) return;
    const map = &park.world.get().map;
    var buf: [176]u8 = undefined;
    const access = site.access(map, def, e.site);
    if (access < 0) try line(b, "No path to the door. Move the building or connect a path.", rust) else if (@import("../../game/buildings/construction.zig").door(e, data, s.time.tick) < 0 and !s.network.access(access)) try line(b, "Guests cannot reach the door from an entrance or bus line.", rust);
    var waiting: usize = 0;
    var inside: usize = 0;
    for (s.visits.parties.items) |*party| {
        if (party.goal.lot != e.id) continue;
        switch (party.phase) {
            .queuing => waiting += party.size,
            .serving, .riding => inside += party.size,
            else => {},
        }
    }
    if (def.kind == .tour and s.ops.station(e.id) == null) try line(b, "Closed. Connect at least six tiles of tour track beside the station.", rust);
    if (e.flight) |flight| try line(b, try print(&buf, "Balloon {s}    •    {d}s until landing", .{ if (flight.start > s.time.tick) @as(Text, "boarding") else "in flight", (flight.end -| s.time.tick + HZ - 1) / HZ }), teal);
    if (def.kind != .resort) try line(b, try print(&buf, "{d} using this building    •    {d} waiting", .{ inside, waiting }), ink);
    if (def.price == 0 and def.items.len == 0 and def.meal_price == 0) try line(b, try print(&buf, "Customers served    {d}", .{v.all().customers}), dim);
}

pub fn show(b: *Body, s: *Sim, e: Entry, v: *const Venue, bill: *const payroll.Bill) !void {
    const data = s.catalog.?.data();
    const def = e.definition(data);
    var buf: [215]u8 = undefined;
    if (def.kind == .feeder) return feeder(b, s, e);
    if (s.isReserve()) return;
    try service(b, s, e, v);
    switch (def.kind) {
        .entrance => {
            const main = for (s.buildings.rows.items) |row| {
                if (row.definition(data).kind == .entrance) break row.id == e.id;
            } else true;
            if (inspector.live(b) and b.visible(b.y, 25)) {
                const c = b.c.?;
                if (c.area(b.x, b.y, b.w, 25, .report)) dev.hint(c, "Open Park & Tickets.");
            }
            try line(b, if (main) "Main entrance" else "Second entrance", dim);
            if (!inspector.live(b)) try button(b, "Park & Tickets", .report);
        },
        .bus_stop, .bus_depot => try buses(b, s, e),
        .dome_entrance => {
            if (s.buildings.get(e.pair)) |other| {
                try line(b, try print(&buf, "Tunnel to {s}    •    Lot {d}", .{ other.definition(data).name, other.id }), if (other.ready <= s.time.tick) teal else dim);
                if (other.ready > s.time.tick) try line(b, "The linked dome is under construction.", dim);
            } else try line(b, "No viewing dome within 30 tiles. Build one nearby to reconnect this entrance.", rust);
        },
        .dome => {
            var count: u32 = 0;
            for (s.buildings.rows.items) |hut| {
                if (hut.pair != e.id) continue;
                count += 1;
                const ready = hut.ready <= s.time.tick;
                const open = ready and @import("../../game/buildings/construction.zig").door(hut, data, s.time.tick) >= 0;
                const status: Text = if (!ready) "Under construction" else if (open) "Open" else "Needs a path";
                try line(b, try print(&buf, "Tunnel from entrance {d}    •    {s}", .{ hut.id, status }), if (open) teal else dim);
            }
            if (count == 0) try line(b, "No tunnel entrance. Guests cannot reach this dome.", rust);
            try line(b, "Choose an entrance beside a path, then right-click this dome within 30 tiles.", dim);
            const tools = @import("build_tools.zig").Tools.init(data);
            for (tools.choices[0..tools.count], 0..) |idx, i| if (idx == e.kind) {
                const entrance = data.buildingById("dome_entrance") orelse break;
                try button(b, try print(&buf, "Add entrance    ${d}", .{entrance.cost}), .{ .advice_action = i });
                break;
            };
        },
        .resort, .lodge => try housing(b, s, e, bill),
        .landscaping => try grounds(b, s, e),
        .decor => if (def.tend) {
            const care = services.gardenCare(s, e.id);
            try line(b, try print(&buf, "Garden care    {d:.0}%", .{100 * care}), if (care > 0.5) teal else rust);
        },
        .cleaning => {
            const cleaners = services.cleaners(s);
            const capacity = 30 + 80 * cleaners;
            try line(b, try print(&buf, "{d} cleaners can serve {d} guests. There are {d} guests here now and {d} littered path tiles.", .{ cleaners, capacity, s.visits.count(), s.visits.litter.items.len }), if (capacity < s.visits.count()) rust else dim);
        },
        .guest_services => {
            try line(b, try print(&buf, "Guests surveyed across the park    {d}", .{s.ops.stats.surveys}), dim);
            try button(b, "Read the report", .feedback);
        },
        .security => {
            var kept: u64 = 0;
            for (s.ops.services.results.items) |row| if (row.lot == e.id) {
                kept = row.kept;
            };
            try line(b, try print(&buf, "Thefts prevented    {d}", .{kept}), teal);
        },
        .hq => {
            try line(b, try print(&buf, "Park manager    Dave    •    {d} unread tips", .{s.advisers.unseen(.dave)}), teal);
            try button(b, "Read the advice", .advice);
        },
        .lab => try button(b, "Paleontology", .paleo),
        .rd => try button(b, "Engineering", .engineering),
        .hatchery => {
            for (e.eggs) |egg| if (egg) |plan| {
                try line(b, try print(&buf, "{s}    •    Hatches in {d}s", .{ data.species[plan.species].name, (plan.due -| s.time.tick + HZ - 1) / HZ }), teal);
            };
            if (inspector.live(b)) try button(b, "Dinosaurs", .dinosaurs) else try button(b, "Open hatchery", .hatch);
        },
        .billboard => {
            const n = s.buildings.count(data, .billboard, s.time.tick);
            const gain = @import("../../game/economy/marketing.zig").billboardDraw(n);
            try line(b, try print(&buf, "{d} billboards increase demand by {d:.1}%.", .{ n, 100 * gain }), teal);
            try button(b, "Marketing", .marketing);
        },
        else => {},
    }
    try workers(b, s, e, bill);
}
