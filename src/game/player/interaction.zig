//! Prompt and action share a target lookup. Handles are resolved on use,
//! even when a person or building moved since the last painted frame.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const owner = @import("owner.zig");
const rooms = @import("../buildings/rooms.zig");
const needs = @import("owner_needs.zig");
const story = @import("../missions/story.zig");
const decks = @import("../buildings/decks.zig");
const rides = @import("../visitors/attractions.zig");
const Handle = @import("../simulation/entities.zig").Handle;
const events = @import("../simulation/events.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const names = @import("../simulation/people_names.zig");
const Text = []const u8;
pub const Kind = enum { room, deck, back, balloon, enter, worker, adviser, guest, tooth, stranger, counter, sit, stand_up, shelter, closed, stop, waiting, station, drive, fly };
/// A vehicle beside the owner while the use key points at something else.
/// The drive key still takes it, so the prompt names it too.
pub const Wheel = struct { label: Text, fly: bool };
pub const Target = struct {
    kind: Kind,
    lot: u32 = 0,
    h: ?Handle = null,
    label: Text = "",
    person: ?names.Name = null,
    action: ?rooms.Use = null,
    order: ?Text = null,
    wheel: ?Wheel = null,
    distance: f64 = 3.01,
    /// A deck reached down a stair and a tunnel, not up one.
    tunnel: bool = false,

    pub fn prompt(t: Target, buf: []u8) Text {
        return t.promptKeys(buf, "F", "E");
    }
    /// The use key acts on the target. The drive key takes the vehicle
    /// beside the owner, whatever its kind (Matt, 2026-12-12 and 2026-12-20).
    pub fn promptKeys(t: Target, buf: []u8, use: Text, drive: Text) Text {
        const main = t.usePrompt(buf, use, drive);
        const w = t.wheel orelse return main;
        if (main.ptr != buf.ptr) {
            if (main.len > buf.len) return main;
            std.mem.copyForwards(u8, buf[0..main.len], main);
        }
        const tail = std.fmt.bufPrint(buf[main.len..], "    •    {s}  {s} {s}", .{ drive, if (w.fly) @as(Text, "Fly") else "Drive", w.label }) catch return buf[0..main.len];
        return buf[0 .. main.len + tail.len];
    }
    fn usePrompt(t: Target, buf: []u8, use: Text, drive: Text) Text {
        if (t.order) |item| return std.fmt.bufPrint(buf, "{s}  Order {s}    •    {s}", .{ use, item, t.label }) catch t.label;
        if (t.kind == .drive or t.kind == .fly) {
            const command: Text = if (t.kind == .fly) "Fly" else "Drive";
            if (t.person) |who| return std.fmt.bufPrint(buf, "{s}  Talk to {s} {s}    •    {s}  {s} {s}", .{
                use, who.first, who.last, drive, command, t.label,
            }) catch who.first;
            return std.fmt.bufPrint(buf, "{s}  Talk to crew    •    {s}  {s} {s}", .{ use, drive, command, t.label }) catch t.label;
        }
        if (t.person) |who| return std.fmt.bufPrint(buf, "{s}   Talk to {s} {s}", .{ use, who.first, who.last }) catch who.first;
        const verb: Text = switch (t.kind) {
            .room => if (t.action == .speak) "Talk to " else "",
            .enter => "Enter ",
            .deck => if (t.tunnel) "Walk into " else "Climb onto ",
            .balloon => "Board ",
            .guest => "Greet the guest",
            .worker => "Encourage ",
            .counter, .stranger, .adviser => "Speak to ",
            .sit => "Rest at ",
            .stand_up => "Stand up",
            .shelter => "Take shelter",
            .closed => "Closed for repairs at ",
            .tooth => "Examine the tooth",
            .back => "Return to the path",
            .stop => "Wait for a bus",
            .station => "Ride the safari tour",
            .waiting => return std.fmt.bufPrint(buf, "Waiting for a bus    •    Move or press {s} to cancel", .{use}) catch "Waiting for a bus",
            .drive, .fly => unreachable,
        };
        return std.fmt.bufPrint(buf, "{s}   {s}{s}", .{ use, verb, t.label }) catch t.label;
    }
};

fn distance(p: *const owner.State, x: f64, z: f64) f64 {
    const a = x - p.x;
    const b = z - p.z;
    const d = std.math.hypot(a, b);
    return if (d < 1.05 or a * @sin(p.yaw) + b * @cos(p.yaw) > 0.15 * d) d else 999;
}

// Serving guests are absent from the path grid. Use the rendered rail
// positions and member order, excluding people still on the stairs.
fn deckGuest(s: *const Sim) ?Target {
    const p = &s.owner;
    const way = decks.route(s, p.lot) orelse return null;
    if (p.deck_dist < way.total) return null;
    const pair = s.buildings.get(p.lot).?.pair;
    var occupied = [_]usize{ 0, 0 };
    var best: f64 = 1.6;
    var found: ?Handle = null;
    const g = park.guests;
    for (s.visits.parties.items) |*party| {
        if (party.phase != .serving or party.goal.service != .view or party.goal.lot == 0) continue;
        if (party.goal.lot != p.lot and party.goal.lot != pair) continue;
        const count = &occupied[@intFromBool(party.goal.lot != p.lot)];
        const first = count.*;
        count.* += party.size;
        for (party.members[0..party.size], 0..) |member, i| {
            const h = member.handle;
            if (!s.population.?.registry.contains(h)) continue;
            const flags = g.int(s.visitors.kernel.d[h.index * g.ROW + g.FLAGS]);
            if (flags & (g.HIDDEN | g.DEAD) != g.HIDDEN) continue;
            const at = decks.pose(s, party, first + i, i) orelse continue;
            if (at.speed != 0 or @abs(at.pos[1] - p.y) >= 1.0) continue;
            const dx = at.pos[0] - p.x;
            const dz = at.pos[2] - p.z;
            const d = std.math.hypot(dx, dz);
            if (d >= best or (d >= 0.6 and dx * @sin(p.yaw) + dz * @cos(p.yaw) <= 0.3 * d)) continue;
            best = d;
            found = h;
        }
    }
    const h = found orelse return null;
    return .{ .kind = .guest, .h = h, .person = names.visitor(s, h), .distance = best };
}

pub fn target(s: *const Sim) ?Target {
    var t = pick(s) orelse return null;
    if (t.kind != .drive and t.kind != .fly) {
        const fleet = @import("owner_ride.zig");
        if (fleet.nearby(s)) |v| t.wheel = .{ .label = fleet.label(v.role), .fly = v.role == .helicopter };
    }
    return t;
}

fn pick(s: *const Sim) ?Target {
    const p = &s.owner;
    if (!p.active() or p.dead or p.until_morning != 0 or s.catalog == null) return null;
    if (rooms.current(s)) |frame| {
        const t = frame.target(s) orelse return null;
        return .{ .kind = .room, .label = t.label, .action = t.use, .lot = p.lot };
    }
    if (p.mode == .sitting) return .{ .kind = .stand_up };
    if (p.mode == .deck) return deckGuest(s) orelse .{ .kind = .back };
    if (p.mode != .foot) return null;
    if (p.lot != 0) return .{ .kind = .waiting, .lot = p.lot };
    if (story.nearTooth(s)) return .{ .kind = .tooth };
    if (story.nearStranger(s)) return .{ .kind = .stranger, .label = story.speaker(s, 0) orelse "The stranger" };
    const m = &park.world.get().map;
    const cell = m.cellSize();
    const data = s.catalog.?.data();
    var t = Target{ .kind = .enter };
    for (s.buildings.rows.items) |e| {
        if (e.ready > s.time.tick) continue;
        const b = e.definition(data);
        const width, const depth = e.size(data);
        const x0 = cell * @as(f64, @floatFromInt(e.site.x));
        const z0 = cell * @as(f64, @floatFromInt(e.site.z));
        const x1 = x0 + cell * @as(f64, @floatFromInt(width));
        const z1 = z0 + cell * @as(f64, @floatFromInt(depth));
        if (p.x < x0 - 5 or p.z < z0 - 5 or p.x > x1 + 5 or p.z > z1 + 5) continue;
        if (e.broken) {
            if (!s.isReserve() and b.serves != null) {
                const d = distance(p, std.math.clamp(p.x, x0, x1), std.math.clamp(p.z, z0, z1));
                if (d < t.distance) t = .{ .kind = .closed, .lot = e.id, .label = b.name, .distance = d };
            }
            continue;
        }
        if (decks.route(s, e.id)) |path| {
            const at = path.points[0];
            const d = std.math.hypot(at[0] - p.x, at[2] - p.z);
            if (d < t.distance) t = .{ .kind = .deck, .lot = e.id, .label = b.name, .distance = d, .tunnel = b.kind == .dome_entrance };
            continue;
        }
        const d = distance(p, std.math.clamp(p.x, x0, x1), std.math.clamp(p.z, z0, z1));
        if (d >= t.distance) continue;
        if (!s.isReserve() and !p.swimming and (b.kind == .bus_stop or b.kind == .tour)) {
            t = .{ .kind = if (b.kind == .bus_stop) .stop else .station, .lot = e.id, .distance = d };
            continue;
        }
        const kind: Kind = if (b.balloon != null)
            .balloon
        else if (needs.counter(b.id))
            .counter
        else if (@import("content").rooms.find(b.id) != null)
            .enter
        else if (b.serves == .rest and !p.swimming and !s.isReserve() and p.jump == 0)
            .sit
        else if (b.kind == .shelter)
            .shelter
        else if (story.speaker(s, e.id) != null)
            .counter
        else
            continue;
        t = .{
            .kind = kind,
            .lot = e.id,
            .label = if (kind == .counter) rooms.employee(s, e.id, 0, 0).name else if (kind == .shelter) "" else b.name,
            .distance = d,
            .order = if (needs.counter(b.id)) (if (b.serves == .thirst) "a drink" else "food") else null,
        };
    }
    // When facing into a doorway at arm's length, a passer-by on the
    // path behind us must not intercept the use key. Turn toward the
    // person to speak instead. Counters and vehicle stops stay separate.
    if (t.kind == .enter and t.distance <= 1.05) {
        const front = m.cellOf(p.x + 1.3 * @sin(p.yaw), p.z + 1.3 * @cos(p.yaw));
        if (m.inBounds(front.x, front.z) and s.buildings.at(data, @intCast(front.x), @intCast(front.z)) == t.lot) return t;
    }
    const reg = &s.population.?.registry;
    for ([_]@import("../simulation/entities.zig").Kind{ .staff, .guest }) |k| {
        for (0..reg.slots(k)) |i| {
            const h = reg.handle(k, i) orelse continue;
            const e = reg.read(h).?;
            if (!e.visible or e.vehicle != null or @abs(e.y - p.y) > 3 or @abs(e.x - p.x) > 3 or @abs(e.z - p.z) > 3) continue;
            const d = distance(p, e.x, e.z);
            if (d >= t.distance) continue;
            const a = m.cellOf(p.x, p.z);
            const b = m.cellOf(e.x, e.z);
            if (!m.inBounds(b.x, b.z) or m.fenceBetween(a.x, a.z, b.x, b.z) != 0) continue;
            if (@import("../staff/staff_adviser.zig").role(e.role)) |who| {
                t = .{ .kind = .adviser, .h = h, .label = if (who == .dave) "Dave" else "Paula", .distance = d };
            } else t = .{ .kind = if (k == .staff) .worker else .guest, .h = h, .label = if (k == .staff) @tagName(e.role) else "", .distance = d };
        }
    }
    // While the driver is out, talking follows the employee. The parked
    // vehicle keeps the crew's identity for speech, shifts and encouragement.
    for (s.ops.actors.items) |*actor| {
        const crew = actor.crew;
        if (!crew.onFoot() or @abs(crew.y - p.y) > 3 or @abs(crew.x - p.x) > 3 or @abs(crew.z - p.z) > 3) continue;
        const d = distance(p, crew.x, crew.z);
        if (d >= t.distance) continue;
        const a = m.cellOf(p.x, p.z);
        const b = m.cellOf(crew.x, crew.z);
        if (m.fenceBetween(a.x, a.z, b.x, b.z) != 0) continue;
        t = .{ .kind = .worker, .h = actor.duty.person, .distance = d };
    }
    // Every vehicle answers the same two keys: use talks to its crew and
    // drive takes the controls (Matt, 2026-12-20: one key gets into the
    // bus and the helicopter alike). Passengers board at the bus stop or
    // the safari station, as in 0.3.1.
    const fleet = @import("owner_ride.zig");
    if (fleet.nearby(s)) |v| {
        if (v.d <= t.distance or (t.kind == .worker and t.h == null)) {
            t = .{ .kind = if (v.role == .helicopter) .fly else .drive, .h = v.h, .label = fleet.label(v.role), .distance = v.d };
        }
    }
    // Resolve only the selected person. A nearby passenger stop, door
    // or vehicle may have superseded the first guest in range.
    if (t.h) |h| t.person = switch (t.kind) {
        .guest => names.visitor(s, h),
        .worker, .drive, .fly => names.staff(s, h),
        else => null,
    };
    return if (t.lot != 0 or t.h != null) t else null;
}

pub fn apply(s: *Sim, id: u64, event: *events.Event) !void {
    const p = &s.owner;
    if (p.until_morning != 0) {
        p.until_morning = 0;
        event.detail = "wake";
        return;
    }
    if (p.mode == .room) return rooms.use(s, id, event);
    if (p.mode == .balloon) return error.WaitUntilLanding;
    const t = target(s) orelse return error.MoveCloser;
    event.detail = @tagName(t.kind);
    event.value = t.lot;
    event.subject = t.h;
    switch (t.kind) {
        .enter => try rooms.enter(s, t.lot),
        .deck => try owner.enterDeck(s, t.lot),
        .back => owner.leaveLot(s),
        .room => unreachable,
        .guest => {
            for (s.visits.parties.items) |*party| {
                if (party.idAt(t.h.?) == null) continue;
                if (!s.visits.feedback.note(t.h.?.index).saw(.met_owner)) event.detail = "guest_first";
                for (party.people()) |person| {
                    const e = s.population.?.registry.get(person.handle) orelse continue;
                    if (e.visible or person.handle.eql(t.h.?)) @import("../visitors/visitor_people.zig").incident(s, person.handle, .met_owner);
                }
                break;
            }
            p.spoken +|= 1;
        },
        .adviser => p.spoken +|= 1,
        .worker => {
            const fresh = !p.boosted(t.h.?, s.time.tick);
            if (t.h.?.kind == .vehicle) {
                event.detail = if (fresh) "crew_fresh" else "crew_talk";
            } else if (fresh) event.detail = "worker_fresh";
            p.encourage(t.h.?, @import("../staff/staff_effort.zig").dayEnd(s));
            p.spoken +|= 1;
        },
        .sit => {
            p.mode = .sitting;
            p.entered = s.time.tick;
            p.stance = .stand;
            p.stop();
        },
        .stand_up => p.mode = .foot,
        .closed, .shelter => {},
        .tooth, .stranger, .counter => {
            if (t.kind == .counter and story.speaker(s, t.lot) == null) {
                const b = s.buildings.get(t.lot).?.definition(s.catalog.?.data());
                event.detail = if (b.serves == .thirst) "drink" else "food";
            } else {
                event.kind = .story;
                event.detail = try story.apply(s, if (t.kind == .tooth) .tooth else .{ .talk = t.lot }, id);
            }
            if (t.kind == .counter) needs.serve(s, t.lot, true, false);
            if (t.kind != .tooth) p.talks += 1;
        },
        .balloon => {
            if (!rides.canBoard(s, t.lot)) return error.WaitUntilLanding;
            rides.boardOwner(s, t.lot);
            p.entrance_x = p.x;
            p.entrance_z = p.z;
            p.mode = .balloon;
            // Face over the front rail instead of preserving the approach
            // from the path, which can leave the pilot blocking the view.
            p.yaw = 0;
            p.pitch = -0.20;
            p.stance = .stand;
            p.lot = t.lot;
            p.entered = s.time.tick;
            p.stop();
            float(s);
            p.sync();
        },
        .stop => try @import("../vehicles/vehicle_passenger.zig").wait(s, t.lot, event),
        .waiting => p.lot = 0,
        .station => try @import("../vehicles/vehicle_passenger.zig").station(s, t.lot, event),
        .drive, .fly => {
            const h = t.h.?;
            if (s.ops.find(h) == null) return error.NoCrew;
            event.detail = if (p.boosted(h, s.time.tick)) "crew_talk" else "crew_fresh";
            p.encourage(h, @import("../staff/staff_effort.zig").dayEnd(s));
            p.spoken +|= 1;
        },
    }
}

/// Step off the basket onto nearby ground. The flight itself continues.
pub fn alight(s: *Sim) void {
    const p = &s.owner;
    const yaw = p.yaw;
    if (owner.startSpot(p.x, p.z, false) orelse owner.startSpot(p.x, p.z, true)) |spot| {
        owner.place(s, spot[0], spot[2], yaw) catch owner.leaveLot(s);
        return;
    }
    owner.leaveLot(s);
}

pub fn float(s: *Sim) void {
    const p = &s.owner;
    const e = s.buildings.get(p.lot) orelse return owner.leaveLot(s);
    if (e.flight == null or s.time.tick >= e.flight.?.end) return owner.leaveLot(s);
    const at = rides.balloonPosition(s, p.lot) orelse return owner.leaveLot(s);
    // Front left of the basket, with the pilot behind and guests on
    // the opposite rail. Keep this aligned with the rendered seats.
    p.x = at[0] - 0.50;
    p.y = at[1] + 0.16;
    p.z = at[2] + 0.59;
}

/// The nearest working clinic takes the owner, or HQ if there is no
/// clinic. The recovery bill belongs to the same operating statement.
pub fn recover(s: *Sim) void {
    const p = &s.owner;
    const data = s.catalog.?.data();
    const m = &park.world.get().map;
    var closest: f64 = std.math.inf(f64);
    var where: ?decks.Point = null;
    for (s.buildings.rows.items) |e| {
        if (e.ready > s.time.tick or e.broken) continue;
        const offset: f64 = switch (e.definition(data).kind) {
            .clinic => 0,
            .hq => 8192,
            .entrance => 16384,
            else => continue,
        };
        const at = decks.Frame.init(s, e).origin;
        const d = std.math.hypot(p.x - at[0], p.z - at[2]) + offset;
        if (d >= closest) continue;
        const door = @import("../buildings/construction.zig").door(e, data, s.time.tick);
        const spot = if (door >= 0) blk: {
            const a = m.cellCenter(@mod(door, m.n), @divTrunc(door, m.n));
            break :blk decks.Point{ a.x, a.y, a.z };
        } else owner.startSpot(at[0], at[2], true) orelse continue;
        where = spot;
        closest = d;
    }
    // Before the first clinic, HQ or gate exists, the paramedics use
    // the original landing. Keep the walk live if the site is usable.
    if (where == null) {
        const landing: i64 = @import("../../world/island.zig").landing(m);
        const at = m.cellCenter(@rem(landing, m.n), @divTrunc(landing, m.n));
        where = owner.startSpot(at.x, at.z, true);
    }
    s.story.talk = null;
    p.dead = false;
    p.health = 0.5;
    p.hurt = s.time.tick;
    p.spared_until = s.time.tick + 45 * HZ;
    if (where) |spot| owner.place(s, spot[0], spot[2], p.yaw) catch {
        p.mode = .map;
    } else p.mode = .map;
    s.economy.?.record(.{ .category = .compensation, .amount = 2500 }, &s.events, s.time.tick, 0);
    s.events.emit(.{ .tick = s.time.tick, .kind = .owner, .detail = "recovered", .value = 2500 });
}
