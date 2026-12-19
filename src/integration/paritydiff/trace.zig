//! Execute a shared paritydiff JSON scenario against a loaded Zig Simulation,
//! emitting the same `t\tkind\tname\tvalue\tfields` TSV stream as Godot 0.3.1's
//! `tools/paritydiff/godot/recorder.gd`. Read-only on gameplay rules.
const std = @import("std");
const park = @import("park");
const clock = @import("../clock.zig");
const commands = @import("../../game/simulation/command.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const economy = @import("../../game/economy/economy.zig");
const payroll = @import("../../game/economy/economy_payroll.zig");
const research = @import("../../game/research/research.zig");
const mood = @import("../../game/visitors/visitor_mood.zig");
const feedback = @import("../../game/visitors/visitor_feedback.zig");
const reserve = @import("../../game/survival/reserve.zig");
const edit = @import("../../world/edit.zig");
const sculpt = @import("../../world/edit_sculpt.zig");
const ground = @import("../../world/edit_ground.zig");
const walk = @import("../../game/staff/staff_walk.zig");
const arrival = @import("../../game/visitors/visitor_arrivals.zig");
const people = @import("../../game/visitors/visitor_people.zig");
const decisions = @import("../../game/visitors/visitor_decisions.zig");
const service = @import("../../game/visitors/visitor_service.zig");
const buildings = @import("../../game/buildings/building_records.zig");
const hatch = @import("../../game/dinosaurs/hatch.zig");
const stock_birth = @import("../../game/wildlife/stock_birth.zig");
const Writer = std.Io.Writer;

const hz: f64 = @floatFromInt(clock.HZ);

const LitterWatch = struct {
    cell: i32 = -1,
    placed: f64 = 0,
};

fn litterAt(s: *const Simulation, cell: i32) f64 {
    if (cell < 0) return 0;
    for (s.visits.litter.items) |item| {
        if (item.cell == cell) return @as(f64, @floatFromInt(item.amount)) / 100.0;
    }
    return 0;
}

fn emit(out: *Writer, t_sec: f64, kind: []const u8, name: []const u8, value: anytype, fields: []const u8) !void {
    const T = @TypeOf(value);
    if (T == f64 or T == f32) {
        try out.print("{d:.4}\t{s}\t{s}\t{d:.4}\t{s}\n", .{ t_sec, kind, name, value, fields });
    } else if (T == []const u8 or T == []u8) {
        try out.print("{d:.4}\t{s}\t{s}\t{s}\t{s}\n", .{ t_sec, kind, name, value, fields });
    } else {
        try out.print("{d:.4}\t{s}\t{s}\t{d}\t{s}\n", .{ t_sec, kind, name, value, fields });
    }
}

const Counters = struct {
    births: u64 = 0,
    deaths: u64 = 0,
    kills: u64 = 0,
};

fn drainEvents(s: *Simulation, c: *Counters) void {
    while (s.events.pop()) |ev| {
        switch (ev.kind) {
            .nest_hatched, .stock_born => c.births += 1,
            .death, .stock_died => c.deaths += 1,
            .kill => c.kills += 1,
            else => {},
        }
    }
}

fn sampleMetrics(s: *const Simulation, out: *Writer, metrics: []const std.json.Value, t_sec: f64, c: *const Counters, lw: *const LitterWatch) !void {
    const p = if (s.population) |*pop| pop else null;
    const sp = park.spatial;
    for (metrics) |mv| {
        if (mv != .string) continue;
        const name = mv.string;
        if (std.mem.eql(u8, name, "park.cash")) {
            try emit(out, t_sec, "sample", name, if (s.economy) |e| e.cash else 0, "");
        } else if (std.mem.eql(u8, name, "park.day")) {
            try emit(out, t_sec, "sample", name, if (s.economy) |e| e.day else 1, "");
        } else if (std.mem.eql(u8, name, "park.guests")) {
            try emit(out, t_sec, "sample", name, s.visits.count(), "");
        } else if (std.mem.eql(u8, name, "park.visitors_total")) {
            try emit(out, t_sec, "sample", name, s.visits.stats.admissions, "");
        } else if (std.mem.eql(u8, name, "park.dinosaurs") or std.mem.eql(u8, name, "reserve.dinosaurs")) {
            var n: u32 = 0;
            if (p) |pop| {
                const k = pop.herd.kernel;
                for (k.d_live, 0..) |live, i| {
                    if (live != 0 and !k.dinoRow(i).has(sp.DEAD | sp.GONE)) n += 1;
                }
            }
            try emit(out, t_sec, "sample", name, n, "");
        } else if (std.mem.eql(u8, name, "reserve.herbivores")) {
            var n: u32 = 0;
            if (p) |pop| {
                const k = pop.herd.kernel;
                for (k.d_live, 0..) |live, i| {
                    if (live == 0) continue;
                    const d = k.dinoRow(i);
                    if (!d.has(sp.DEAD | sp.GONE) and !d.has(sp.CARNIVORE)) n += 1;
                }
            }
            try emit(out, t_sec, "sample", name, n, "");
        } else if (std.mem.eql(u8, name, "reserve.carnivores")) {
            var n: u32 = 0;
            if (p) |pop| {
                const k = pop.herd.kernel;
                for (k.d_live, 0..) |live, i| {
                    if (live == 0) continue;
                    const d = k.dinoRow(i);
                    if (!d.has(sp.DEAD | sp.GONE) and d.has(sp.CARNIVORE)) n += 1;
                }
            }
            try emit(out, t_sec, "sample", name, n, "");
        } else if (std.mem.eql(u8, name, "park.livestock") or std.mem.eql(u8, name, "reserve.livestock")) {
            var n: u32 = 0;
            if (p) |pop| {
                const k = pop.herd.kernel;
                for (k.s_live, 0..) |live, i| {
                    if (live != 0 and !k.stockRow(i).has(park.animals.SF.SF_DEAD | park.animals.SF.SF_GONE)) n += 1;
                }
            }
            try emit(out, t_sec, "sample", name, n, "");
        } else if (std.mem.eql(u8, name, "reserve.carcasses")) {
            var n: u32 = 0;
            if (p) |pop| {
                const k = pop.herd.kernel;
                for (k.d_live, 0..) |live, i| {
                    if (live != 0 and k.dinoRow(i).has(sp.DEAD) and !k.dinoRow(i).has(sp.GONE)) n += 1;
                }
            }
            try emit(out, t_sec, "sample", name, n, "");
        } else if (std.mem.eql(u8, name, "reserve.day")) {
            try emit(out, t_sec, "sample", name, reserve.day(s), "");
        } else if (std.mem.eql(u8, name, "reserve.births")) {
            try emit(out, t_sec, "sample", name, c.births, "");
        } else if (std.mem.eql(u8, name, "reserve.deaths")) {
            try emit(out, t_sec, "sample", name, c.deaths, "");
        } else if (std.mem.eql(u8, name, "reserve.kills")) {
            try emit(out, t_sec, "sample", name, c.kills, "");
        } else if (std.mem.eql(u8, name, "park.rating")) {
            try emit(out, t_sec, "sample", name, (s.visits.rating() orelse 0.0) * 5.0, "");
        } else if (std.mem.eql(u8, name, "park.fin_tickets")) {
            try emit(out, t_sec, "sample", name, if (s.economy) |e| e.today.get(.tickets) else 0, "");
        } else if (std.mem.eql(u8, name, "park.fin_food")) {
            try emit(out, t_sec, "sample", name, if (s.economy) |e| e.today.get(.food) else 0, "");
        } else if (std.mem.eql(u8, name, "park.fin_hotel")) {
            try emit(out, t_sec, "sample", name, if (s.economy) |e| e.today.get(.resort) else 0, "");
        } else if (std.mem.eql(u8, name, "park.fin_souvenirs")) {
            try emit(out, t_sec, "sample", name, if (s.economy) |e| e.today.get(.souvenirs) else 0, "");
        } else if (std.mem.eql(u8, name, "park.fin_rides")) {
            try emit(out, t_sec, "sample", name, if (s.economy) |e| e.today.get(.tours) else 0, "");
        } else if (std.mem.eql(u8, name, "park.fin_upkeep")) {
            const v: u64 = if (s.economy) |e| e.today.get(.upkeep) + e.today.get(.salaries) else 0;
            try emit(out, t_sec, "sample", name, v, "");
        } else if (std.mem.eql(u8, name, "park.fin_profit")) {
            try emit(out, t_sec, "sample", name, if (s.economy) |e| e.today.profit() else 0, "");
        } else if (std.mem.eql(u8, name, "park.litter_tiles")) {
            try emit(out, t_sec, "sample", name, s.visits.litter.items.len, "");
        } else if (std.mem.eql(u8, name, "park.litter_total")) {
            var sum: f64 = 0;
            for (s.visits.litter.items) |it| sum += @as(f64, @floatFromInt(it.amount)) / 100.0;
            try emit(out, t_sec, "sample", name, sum, "");
        } else if (std.mem.eql(u8, name, "litter.amount") or std.mem.eql(u8, name, "litter.remaining")) {
            try emit(out, t_sec, "sample", name, litterAt(s, lw.cell), "");
        } else if (std.mem.eql(u8, name, "litter.swept")) {
            const rem = litterAt(s, lw.cell);
            try emit(out, t_sec, "sample", name, @max(0.0, lw.placed - rem), "");
        }
    }
}

fn opPlaceLitter(s: *Simulation, obj: std.json.ObjectMap, _: *Writer, _: f64, lw: *LitterWatch) !void {
    const m = &park.world.get().map;
    const amount: f64 = if (obj.get("amount")) |v| switch (v) {
        .float => |f| f,
        .integer => |n| @floatFromInt(n),
        else => 3.0,
    } else 3.0;
    const units: u16 = @intFromFloat(@round(@min(3.0, amount) * 100.0));
    var tile: i32 = -1;
    var chosen: ?*std.meta.Child(@TypeOf(s.ops.actors.items)) = null;
    if (obj.get("x")) |xv| if (obj.get("z")) |zv| {
        const cx: i64 = xv.integer;
        const cz: i64 = zv.integer;
        tile = @intCast(m.index(cx, cz));
    };
    if (tile < 0) {
        for (s.ops.actors.items) |*a| {
            if (a.duty.post.role != .cleaner or a.duty.base < 0) continue;
            const e = s.population.?.registry.get(a.duty.person) orelse continue;
            const pos = walk.cell(m, e);
            if (pos >= 0 and e.visible and m.isVisitorCell(@mod(pos, m.n), @divTrunc(pos, m.n))) {
                const center = m.cellCenter(@mod(pos, m.n), @divTrunc(pos, m.n));
                e.x = center.x;
                e.y = center.y;
                e.z = center.z;
                tile = pos;
                chosen = a;
                break;
            }
        }
    }
    if (tile < 0) return error.MissingCleaner;
    if (chosen) |a| {
        a.duty.phase = .idle;
        a.duty.job = .{};
        a.duty.motor = .{};
        a.duty.until = s.time.tick;
    }
    s.visits.litter.clearRetainingCapacity();
    try s.visits.litter.append(s.allocator, .{ .cell = tile, .tick = s.time.tick, .amount = units });
    lw.* = .{ .cell = tile, .placed = @as(f64, @floatFromInt(units)) / 100.0 };
}

fn opStagePartialMeal(s: *Simulation, out: *Writer, t_sec: f64) !void {
    const data = s.catalog.?.data();
    const rest_kind = try buildings.typeIndex(data, "restaurant");
    try decisions.prepare(s);
    var venue: u32 = 0;
    for (s.buildings.rows.items, 0..) |e, idx| {
        if (e.kind == rest_kind and !e.broken and s.visits.loads.items[idx].door >= 0) {
            venue = e.id;
            break;
        }
    }
    if (venue == 0) return error.MissingRestaurant;
    const party_index = s.visits.parties.items.len;
    const seq = s.visits.stats.sequence + 1;
    // Party index 1 is family of 4: Adult, Adult, Child, Child (matching 0.3.1 Party.KINDS[1]).
    var group = arrival.rollSelected(data, &s.economy.?.prices, seq, 1, .{});
    group.tourist = true;
    group.purse = 5000;
    try people.admit(s, &group, seq);
    s.visits.stats.sequence = seq;
    try s.population.?.sync(&s.visitors);
    try decisions.prepare(s);
    const load = &s.visits.loads.items[s.buildings.index(venue).?];
    if (load.door < 0) return error.NoDoor;
    const m = &park.world.get().map;
    const pos = m.cellCenter(@mod(load.door, m.n), @divTrunc(load.door, m.n));
    const party = &s.visits.parties.items[party_index];
    const hungers = [_]f64{ 0.9, 0.0, 0.9, 0.0 };
    for (party.people(), 0..) |*member, i| {
        const row = member.row(&s.visitors);
        row[park.guests.SX] = pos.x;
        row[park.guests.SY] = pos.y;
        row[park.guests.SZ] = pos.z;
        row[park.guests.HUNGER] = if (i < hungers.len) hungers[i] else 0.0;
        row[park.guests.THIRST] = 0.0;
        row[park.guests.BLADDER] = 0.0;
        row[park.guests.ENERGY] = 1.0;
        member.rating = 1.0;
    }
    try s.population.?.sync(&s.visitors);
    party.goal = .{ .cell = load.door, .lot = venue, .service = .meal };
    try service.arrived(s, party);
    try decisions.prepare(s);
    try service.serve(s, party, party_index);
    const served_n: u32 = @popCount(party.served);
    var visible_out: u32 = 0;
    var hidden_in: u32 = 0;
    for (party.people()) |member| {
        const row = member.row(&s.visitors);
        if (park.guests.int(row[park.guests.FLAGS]) & park.guests.HIDDEN != 0) {
            hidden_in += 1;
        } else {
            visible_out += 1;
        }
    }
    try emit(out, t_sec, "case", "companion.served_count", served_n, "venue=restaurant");
    try emit(out, t_sec, "case", "companion.visible_outside", visible_out, "venue=restaurant");
    try emit(out, t_sec, "case", "companion.hidden_inside", hidden_in, "venue=restaurant");
}

fn flattenPlateau(s: *Simulation, x: u16, z: u16, w: u16, d: u16, h: f64) !void {
    const actions = [_]edit.Action{.{ .tool = .level, .x = x, .z = z, .width = w, .depth = d, .amount = h }};
    edit.apply(s, &actions) catch |err| if (err != error.NoChange) return err;
}

fn opProbeGradeBrushes(s: *Simulation, out: *Writer) !void {
    const data = s.catalog.?.data();
    const unit = data.settings.cost_terrain;
    if (s.economy) |*e| e.cash = 5_000_000;
    edit.apply(s, &.{.{ .tool = .clear, .x = 29, .z = 22, .width = 66, .depth = 48 }}) catch |err| {
        if (err != error.NoChange) return err;
    };
    try flattenPlateau(s, 32, 27, 61, 41, 2.0);
    // 1. All 11 brush sizes (0..10)
    for (0..11) |size| {
        var fbuf: [32]u8 = undefined;
        const fields = try std.fmt.bufPrint(&fbuf, "size={d}", .{size});
        try emit(out, 0, "case", "terrain.brush_cost", sculpt.cost(unit, @intCast(size)), fields);
    }
    // 2. 4 modes x vertex & cell center at size 2 on a 2.0 m plateau
    const m = &park.world.get().map;
    const modes = [_]@FieldType(sculpt.Stroke, "mode"){ .raise, .lower, .level, .pond };
    for ([_]struct { label: []const u8, off: f64 }{
        .{ .label = "vertex", .off = 0.0 },
        .{ .label = "center", .off = 0.5 },
    }) |at| {
        for (modes) |mode| {
            try flattenPlateau(s, 35, 28, 23, 23, 2.0);
            const st = sculpt.Stroke{ .mode = mode, .x = 45.0 + at.off, .z = 38.0 + at.off, .target = 1.0, .size = 2 };
            _ = try st.apply(s, true);
            const cs = m.cellSize();
            const vh = m.heightAt(45.0 * cs, 38.0 * cs);
            const eh = m.heightAt(47.0 * cs, 38.0 * cs);
            var fbuf: [64]u8 = undefined;
            const fields = try std.fmt.bufPrint(&fbuf, "at={s},mode={s}", .{ at.label, @tagName(mode) });
            try emit(out, 0, "case", "terrain.vertex_h", vh, fields);
            try emit(out, 0, "case", "terrain.edge_h", eh, fields);
        }
    }
    // 3. Sub-3mm flatten threshold
    try flattenPlateau(s, 35, 28, 23, 23, 2.0);
    const nearly = sculpt.Stroke{ .mode = .level, .x = 45.0, .z = 38.0, .target = 1.998, .size = 2 };
    const charge = try nearly.apply(s, true);
    try emit(out, 0, "case", "terrain.sub3mm_moved", @as(u8, if (charge > 0) 1 else 0), "target=1.998");
    // 4. 8-stroke ponding on cells occupied by dino, goat, guest, deck
    const p = &s.population.?;
    const names = [_][]const u8{ "dino", "goat", "guest", "deck" };
    for (names, 0..) |label, row| {
        const cx: u16 = @intCast(39 + row * 14);
        const cz: u16 = 57;
        try flattenPlateau(s, cx - 6, cz - 6, 12, 12, 2.0);
        const cs = m.cellSize();
        switch (row) {
            0 => {
                const was_reserve = p.herd.kernel.env.reserve;
                p.herd.kernel.env.reserve = true;
                defer p.herd.kernel.env.reserve = was_reserve;
                _ = try hatch.spawn(p, data, .{ .species = "edmontosaurus", .x = cx, .z = cz });
            },
            1 => _ = try stock_birth.grown(&p.herd, park.spatial.GOAT, cx, cz),
            2 => {
                const seq = s.visits.stats.sequence + 1;
                var group = arrival.rollSelected(data, &s.economy.?.prices, seq, 3, .{});
                try people.admit(s, &group, seq);
                s.visits.stats.sequence = seq;
                try p.sync(&s.visitors);
                const party = &s.visits.parties.items[s.visits.parties.items.len - 1];
                const center = m.cellCenter(cx, cz);
                for (party.people()) |member| {
                    const gr = member.row(&s.visitors);
                    gr[park.guests.SX] = center.x;
                    gr[park.guests.SY] = center.y;
                    gr[park.guests.SZ] = center.z;
                }
                try p.sync(&s.visitors);
            },
            3 => {
                var draft = try edit.Draft.init(s);
                defer draft.deinit();
                draft.grid.bridge[@as(usize, cz) * draft.grid.h.n + @as(usize, cx)] = 1;
                try draft.publish(s);
            },
            else => unreachable,
        }
        var check_draft = try edit.Draft.init(s);
        const locked: u8 = if (ground.locked(&check_draft.grid, cx, cz)) 1 else 0;
        check_draft.deinit();
        const pond = sculpt.Stroke{ .mode = .pond, .x = @as(f64, @floatFromInt(cx)) + 0.5, .z = @as(f64, @floatFromInt(cz)) + 0.5, .size = 5 };
        for (0..8) |_| _ = pond.apply(s, true) catch {};
        const wet: u8 = if (m.isWater(cx, cz)) 1 else 0;
        const ch = m.heightAt((@as(f64, @floatFromInt(cx)) + 0.5) * cs, (@as(f64, @floatFromInt(cz)) + 0.5) * cs);
        const nh = m.heightAt((@as(f64, @floatFromInt(cx)) + 2.5) * cs, (@as(f64, @floatFromInt(cz)) + 0.5) * cs);
        var fbuf: [64]u8 = undefined;
        const fields = try std.fmt.bufPrint(&fbuf, "occupant={s}", .{label});
        try emit(out, 0, "case", "terrain.pond_locked", locked, fields);
        try emit(out, 0, "case", "terrain.pond_wet", wet, fields);
        try emit(out, 0, "case", "terrain.pond_h", ch, fields);
        try emit(out, 0, "case", "terrain.pond_near_h", nh, fields);
    }
}

fn opProbeEconomy(s: *Simulation, out: *Writer) !void {
    const data = s.catalog.?.data();
    const fair = data.settings.fee_anchor;
    for ([_]f64{ 0.0, 0.5, 1.0 }) |exc| {
        for ([_]bool{ false, true }) |tour| {
            const tf: u8 = if (tour) 1 else 0;
            var fbuf: [64]u8 = undefined;
            const wf = try std.fmt.bufPrint(&fbuf, "exc={d:.1},tour={d}", .{ exc, tf });
            const base = mood.Ticket.value(fair, exc, tour, fair);
            try emit(out, 0, "case", "economy.felt_worth", base.worth, wf);
            for ([_]u32{ 150, 300, 600, 900 }) |paid| {
                const tv = mood.Ticket.value(fair, exc, tour, @floatFromInt(paid));
                const net = tv.bonus - tv.penalty;
                var vbuf: [64]u8 = undefined;
                const vf = try std.fmt.bufPrint(&vbuf, "exc={d:.1},paid={d},tour={d}", .{ exc, paid, tf });
                try out.print("0.0000\tcase\teconomy.ticket_value\t{d:.6}\t{s}\n", .{ net, vf });
            }
        }
    }
    const prev_fee = s.economy.?.prices.fee;
    for ([_]u32{ 300, 450 }) |fee| {
        s.economy.?.prices.fee = fee;
        inline for (.{ .child, .adult, .senior }) |age| {
            var abuf: [48]u8 = undefined;
            const af = try std.fmt.bufPrint(&abuf, "age={s},fee={d}", .{ @tagName(age), fee });
            try emit(out, 0, "case", "economy.ticket_for", s.economy.?.prices.ticket(age), af);
        }
    }
    s.economy.?.prices.fee = prev_fee;
}

fn opProbeStaffFleet(s: *Simulation, out: *Writer) !void {
    if (s.ops.actors.items.len == 0) try s.step();
    const data = s.catalog.?.data();
    var alive_dinos: usize = 0;
    if (s.population) |*p| {
        const k = p.herd.kernel;
        for (k.d_live, 0..) |live, i| {
            if (live != 0 and !k.dinoRow(i).has(park.spatial.DEAD | park.spatial.GONE)) alive_dinos += 1;
        }
    }
    var occupied_rooms: usize = 0;
    for (s.visits.parties.items) |*p| {
        if (p.lodging != 0) occupied_rooms += 1;
    }
    const bill = payroll.estimateWith(data, s.buildings.rows.items, s.time.tick, alive_dinos, occupied_rooms, s.ops.vacancies);
    try emit(out, 0, "case", "staff.buildings", s.buildings.rows.items.len, "");
    try emit(out, 0, "case", "staff.employees", bill.employees, "");
    try emit(out, 0, "case", "staff.bill_upkeep", bill.upkeep, "");
    try emit(out, 0, "case", "staff.bill_salaries", bill.salaries, "");
    var ranger: u32 = 0;
    var maintenance: u32 = 0;
    var tour: u32 = 0;
    var bus: u32 = 0;
    var helicopter: u32 = 0;
    for (s.ops.actors.items) |a| {
        switch (a.duty.post.role) {
            .ranger => ranger += 1,
            .maintenance => maintenance += 1,
            .tour => tour += 1,
            .bus => bus += 1,
            .helicopter => helicopter += 1,
            else => {},
        }
    }
    try emit(out, 0, "case", "vehicles.fleet", ranger, "kind=ranger");
    try emit(out, 0, "case", "vehicles.fleet", maintenance, "kind=maintenance");
    try emit(out, 0, "case", "vehicles.fleet", tour, "kind=tour");
    try emit(out, 0, "case", "vehicles.fleet", bus, "kind=bus");
    try emit(out, 0, "case", "vehicles.fleet", helicopter, "kind=helicopter");
    try emit(out, 0, "case", "vehicles.bus_lines", s.network.lines.len, "");
}

fn opProbeRatingCases(s: *Simulation, out: *Writer) !void {
    const data = s.catalog.?.data();
    const fair = data.settings.fee_anchor;
    const Case = struct {
        label: []const u8,
        exc: f64,
        tour: bool = false,
        paid: u32 = 300,
        hunger: f64 = 0,
        thirst: f64 = 0,
        bladder: f64 = 0,
        energy: f64 = 1,
        litter: f64 = 0,
        soaked: f64 = 0,
        crowding: f64 = 0,
        saw_dead: bool = false,
        no_help: bool = false,
    };
    const cases = [_]Case{
        .{ .label = "baseline", .exc = 0.0 },
        .{ .label = "happy_dinos", .exc = 1.0, .tour = true },
        .{ .label = "hungry_thirsty", .exc = 0.5, .hunger = 0.9, .thirst = 0.9 },
        .{ .label = "dirty_crowd", .exc = 0.5, .litter = 0.8, .crowding = 4.0 },
        .{ .label = "storm_soaked", .exc = 0.5, .soaked = 15.0 },
        .{ .label = "saw_dead", .exc = 0.5, .saw_dead = true },
        .{ .label = "no_help", .exc = 0.5, .no_help = true },
        .{ .label = "overpriced", .exc = 0.5, .paid = 900 },
    };
    for (cases) |c| {
        var m = mood.Mood{ .excitement = c.exc };
        if (c.tour) m.service(.tour);
        var mem = feedback.Memory{};
        if (c.saw_dead) mem.record(.dead_dino);
        if (c.no_help) mem.record(.no_help);
        const score = m.rate(.{
            .hunger = c.hunger,
            .thirst = c.thirst,
            .bladder = c.bladder,
            .energy = c.energy,
            .paid = c.paid,
            .fair = fair,
            .elapsed_s = 60.0,
            .crowding = c.crowding,
            .litter = c.litter,
            .soaked = c.soaked,
            .taste = .learner,
            .memory = mem,
        });
        var fbuf: [48]u8 = undefined;
        const fields = try std.fmt.bufPrint(&fbuf, "case={s}", .{c.label});
        try out.print("0.0000\tcase\trating.score\t{d:.6}\t{s}\n", .{ score, fields });
    }
    var m_mus = mood.Mood{ .excitement = 0.6 };
    m_mus.service(.museum);
    m_mus.watch(0.01, 1);
    try out.print("0.0000\tcase\trating.museum_exc\t{d:.6}\tspecies=1\n", .{m_mus.excitement});
    var clinics: u32 = 0;
    for (s.buildings.rows.items) |row| {
        if (row.definition(data).kind == .clinic and !row.broken and row.ready <= s.time.tick) clinics += 1;
    }
    try emit(out, 0, "case", "emergencies.clinics", clinics, "");
}

fn opProbeResearch(s: *Simulation, out: *Writer) !void {
    const data = s.catalog.?.data();
    for ([_]usize{ 0, 1, 2, 3, 5, 6 }) |labs| {
        var fbuf: [24]u8 = undefined;
        const fields = try std.fmt.bufPrint(&fbuf, "labs={d}", .{labs});
        try emit(out, 0, "case", "research.study_rate", research.studyRate(labs), fields);
    }
    for (data.dig_sites) |site| {
        var fbuf: [64]u8 = undefined;
        const fields = try std.fmt.bufPrint(&fbuf, "site={s}", .{site.id});
        try emit(out, 0, "case", "research.dig_cost", site.cost, fields);
    }
    for (data.paleo) |study| {
        var fbuf: [64]u8 = undefined;
        const fields = try std.fmt.bufPrint(&fbuf, "id={s}", .{study.id});
        try emit(out, 0, "case", "research.study_cost", study.cost, fields);
        try emit(out, 0, "case", "research.study_days", study.days, fields);
    }
    try emit(out, 0, "case", "research.max_teams", @import("content").rules.max_expeditions, "");
    try emit(out, 0, "case", "research.hatch_genome", data.settings.hatch_genome, "");
}

fn execOp(s: *Simulation, value: std.json.Value, out: *Writer, t_sec: f64, lw: *LitterWatch) !void {
    const obj = value.object;
    const op_name = (obj.get("op") orelse return error.MissingOp).string;
    if (std.mem.eql(u8, op_name, "place_litter")) return opPlaceLitter(s, obj, out, t_sec, lw);
    if (std.mem.eql(u8, op_name, "stage_partial_meal")) return opStagePartialMeal(s, out, t_sec);
    if (std.mem.eql(u8, op_name, "probe_grade_brushes")) return opProbeGradeBrushes(s, out);
    if (std.mem.eql(u8, op_name, "probe_economy")) return opProbeEconomy(s, out);
    if (std.mem.eql(u8, op_name, "probe_staff_fleet")) return opProbeStaffFleet(s, out);
    if (std.mem.eql(u8, op_name, "probe_rating_cases")) return opProbeRatingCases(s, out);
    if (std.mem.eql(u8, op_name, "probe_research")) return opProbeResearch(s, out);
    if (std.mem.eql(u8, op_name, "open")) {
        const val = if (obj.get("value")) |v| v.bool else true;
        s.submit(.{ .open = val }) catch |err| if (err != error.NoChange) return err;
        return;
    }
    if (std.mem.eql(u8, op_name, "grant")) {
        const amount: u32 = @intCast((obj.get("amount") orelse return error.InvalidGrant).integer);
        if (s.economy) |*e| e.cash += amount;
        return;
    }
    // Standard Zig command.Action payload carried in "action".
    if (obj.get("action")) |action_val| {
        const parsed = try std.json.parseFromValue(commands.Action, s.allocator, action_val, .{});
        defer parsed.deinit();
        try s.submit(parsed.value);
        return;
    }
    return error.UnsupportedOp;
}

pub fn runJson(s: *Simulation, bytes: []const u8, out: *Writer) !void {
    const parsed = try std.json.parseFromSlice(std.json.Value, s.allocator, bytes, .{});
    defer parsed.deinit();
    const root = parsed.value.object;
    const warmup_s: f64 = if (root.get("warmup")) |v| switch (v) {
        .float => |f| f,
        .integer => |n| @floatFromInt(n),
        else => 0,
    } else 0;
    const seconds: f64 = if (root.get("seconds")) |v| switch (v) {
        .float => |f| f,
        .integer => |n| @floatFromInt(n),
        else => 0,
    } else 0;
    const every_s: f64 = if (root.get("every")) |v| switch (v) {
        .float => |f| f,
        .integer => |n| @floatFromInt(n),
        else => 1,
    } else 1;
    const warmup_ticks: u64 = @intFromFloat(@round(warmup_s * hz));
    const end_ticks: u64 = warmup_ticks + @as(u64, @intFromFloat(@round(seconds * hz)));
    const every_ticks: u64 = @max(1, @as(u64, @intFromFloat(@round(every_s * hz))));
    const metrics: []const std.json.Value = if (root.get("metrics")) |v| v.array.items else &.{};
    const ops: []const std.json.Value = if (root.get("ops")) |v| v.array.items else &.{};
    const cases: []const std.json.Value = if (root.get("cases")) |v| v.array.items else &.{};

    try out.writeAll("t\tkind\tname\tvalue\tfields\n");
    var lw: LitterWatch = .{};
    var counters: Counters = .{};
    var op_idx: usize = 0;

    while (op_idx < ops.len) {
        const at_s: f64 = if (ops[op_idx].object.get("at")) |v| switch (v) {
            .float => |f| f,
            .integer => |n| @floatFromInt(n),
            else => 0,
        } else 0;
        if (@as(u64, @intFromFloat(@round(at_s * hz))) > 0) break;
        try execOp(s, ops[op_idx], out, 0, &lw);
        drainEvents(s, &counters);
        op_idx += 1;
    }
    if (cases.len > 0) {
        for (cases) |c| {
            try execOp(s, c, out, 0, &lw);
            drainEvents(s, &counters);
        }
        return;
    }
    if (seconds <= 0) {
        try sampleMetrics(s, out, metrics, 0, &counters, &lw);
        return;
    }
    var rel: u64 = 0;
    while (rel <= end_ticks) : (rel += 1) {
        while (op_idx < ops.len) {
            const at_s: f64 = if (ops[op_idx].object.get("at")) |v| switch (v) {
                .float => |f| f,
                .integer => |n| @floatFromInt(n),
                else => 0,
            } else 0;
            if (@as(u64, @intFromFloat(@round(at_s * hz))) > rel) break;
            try execOp(s, ops[op_idx], out, @as(f64, @floatFromInt(rel)) / hz, &lw);
            drainEvents(s, &counters);
            op_idx += 1;
        }
        if (rel >= warmup_ticks and (rel - warmup_ticks) % every_ticks == 0) {
            try sampleMetrics(s, out, metrics, @as(f64, @floatFromInt(rel)) / hz, &counters, &lw);
        }
        if (rel == end_ticks) break;
        try s.step();
        drainEvents(s, &counters);
    }
}

pub fn runFile(s: *Simulation, io: std.Io, path: []const u8, out: *Writer) !void {
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, s.allocator, .limited(4 * 1024 * 1024));
    defer s.allocator.free(bytes);
    try runJson(s, bytes, out);
}
