//! A ranger can only reach stock and dinosaurs in the jeep's drive zone.
//! Keep one reservation per animal, including while it waits for a gate
//! or for its home enclosure to be repaired.
const std = @import("std");
const park = @import("park");
const wildlife = @import("../wildlife/wildlife.zig");
const records = @import("operation_records.zig");
const operations = @import("operations.zig");
const walk = @import("staff_walk.zig");
const Handle = records.Handle;
const Actor = records.Actor;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const control = @import("../dinosaurs/animal_control.zig");
const stock_body = @import("../wildlife/stock_body.zig");
const HZ = @import("../../integration/clock.zig").HZ;

/// Whom a treatment is for. A goat or pig has no entity, so its order holds
/// its permanent number as the lot, as a catch does.
pub const Patient = union(enum) {
    dinosaur: Handle,
    stock: u32,

    pub fn of(work: records.Assignment) Patient {
        return if (work.subject) |h| .{ .dinosaur = h } else .{ .stock = work.lot };
    }
};

/// A crew already in the field can take the next order. Do not infer
/// staffing from a parked jeep or from the presence of the station alone.
pub fn requireCrew(s: *const Simulation) !void {
    if (s.buildings.count(s.catalog.?.data(), .ranger, s.time.tick) == 0) return error.RangerStationRequired;
    for (s.ops.actors.items) |crew| {
        if (crew.duty.post.role == .ranger) return;
    }
    return error.NoRangers;
}

pub fn animal(task: records.Task) bool {
    return task == .care or task == .spay or task == .rescue or task == .settle;
}

pub fn ready(s: *const Simulation, h: Handle) bool {
    if (h.kind != .dinosaur or !s.population.?.registry.contains(h)) return false;
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(h.index);
    return !herd.plans[h.index].wild.airborne and !d.has(park.spatial.DEAD | park.spatial.GONE | park.spatial.CARRIED);
}

pub fn reachable(from: i32, to: i32) bool {
    const m = &park.world.get().map;
    const zone = park.route.zoneOf(m, from);
    return zone >= 0 and zone == park.route.zoneOf(m, to);
}

fn careSite(s: *const Simulation, who: Patient) i32 {
    const p = &s.population.?;
    const h = switch (who) {
        .dinosaur => |h| h,
        .stock => |number| return stockSite(s, number) orelse -1,
    };
    const d = p.herd.kernel.dinoRow(h.index);
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    const plan = &p.herd.plans[h.index];
    return if (d.has(park.spatial.CARRIED) or plan.wild.airborne or plan.wild.foray >= 0)
        plan.home
    else if (m.isWater(c.x, c.z))
        (if (plan.wild.water.bank >= 0) plan.wild.water.bank else plan.home)
    else if (m.inBounds(c.x, c.z))
        @intCast(m.index(c.x, c.z))
    else
        -1;
}

/// Where it stands, or the bank beside one that wades or swims.
fn stockSite(s: *const Simulation, number: u32) ?i32 {
    const a = control.stockAt(s, number) orelse return null;
    if (a.has(park.animals.SF.SF_DEAD | park.animals.SF.SF_GONE)) return null;
    const m = &park.world.get().map;
    const c = m.cellOf(a.x, a.z);
    if (!m.inBounds(c.x, c.z)) return null;
    if (!m.isWater(c.x, c.z)) return @intCast(m.index(c.x, c.z));
    const bank = m.nearestWalkable(c.x, c.z, 12);
    return if (m.isWalkable(bank.x, bank.z)) @intCast(m.index(bank.x, bank.z)) else null;
}

/// A crew can finish treatment on foot inside the patient's enclosure.
/// Public land still requires the jeep to approach the patient directly.
pub fn exhibit(tile: i32) ?i32 {
    const m = &park.world.get().map;
    if (tile < 0 or tile >= m.n * m.n) return null;
    const r = m.regionOf(@mod(tile, m.n), @divTrunc(tile, m.n));
    return if (m.isExhibit(r)) r else null;
}

// A flyer can land briefly to hunt in a different exhibit. Its home
// is a prediction for staffing, never a place to administer a dose.
pub fn careReady(s: *const Simulation, who: Patient) bool {
    return switch (who) {
        .dinosaur => |h| ready(s, h) and s.population.?.herd.plans[h.index].wild.foray < 0,
        .stock => |number| stockSite(s, number) != null,
    };
}

/// Cure it, dress its wounds and set it on its way to health.
pub fn treat(s: *Simulation, who: Patient) void {
    const b = &s.population.?.herd;
    switch (who) {
        .dinosaur => |h| {
            const d = b.kernel.dinoRow(h.index);
            d.dflags = @floatFromInt(@as(u32, @intFromFloat(d.dflags)) & ~@as(u32, park.animals.DF.DF_SICK));
            @import("../dinosaurs/wounds.zig").dress(&d.health, &b.plans[h.index].wound, &d.lame);
        },
        .stock => |number| stock_body.treat(b, control.stockRow(s, number).?),
    }
}

/// Whether any crew can get to this goat or pig.
pub fn reaches(s: *const Simulation, number: u32) bool {
    const tile = stockSite(s, number) orelse return false;
    for (s.ops.actors.items) |*a| {
        if (a.duty.post.role == .ranger and a.duty.base >= 0 and reachable(a.duty.base, tile)) return true;
    }
    return false;
}

/// Goats and pigs are mostly feed, so a ranger comes to one only when the
/// player asks and pays for it.
pub fn requestStock(s: *const Simulation, number: u32) !i32 {
    if (s.isReserve() or s.population == null) return error.InvalidDispatch;
    if (s.ops.collecting(number) or s.ops.treating(number)) return error.AlreadyDispatched;
    const i = control.stockRow(s, number) orelse return error.AnimalUnavailable;
    if (!stock_body.treatable(&s.population.?.herd, i)) return error.NothingToTreat;
    const tile = stockSite(s, number) orelse return error.AnimalUnavailable;
    try requireCrew(s);
    return tile;
}

/// The driver and the automatic crew can finish on foot in the same
/// exhibit. On open ground retain the short treatment radius.
pub fn canTreatFrom(s: *const Simulation, who: Patient, from: i32, nearby: bool) bool {
    if (from < 0 or !careReady(s, who)) return false;
    const tile = careSite(s, who);
    if (exhibit(tile)) |region| return exhibit(from) == region;
    return nearby and exhibit(from) == null and reachable(from, tile);
}

/// A busy crew can take the next patient. Wait for a swimmer's return to
/// its bank or a flyer's landing, but never infer access to an ungated pen
/// from a different exhibit or from the mere presence of a station.
pub fn careCovered(s: *const Simulation, h: Handle) bool {
    const p = if (s.population) |*pop| pop else return false;
    if (h.kind != .dinosaur or !p.registry.contains(h)) return false;
    const d = p.herd.kernel.dinoRow(h.index);
    if (d.has(park.spatial.DEAD | park.spatial.GONE)) return false;
    var delayed = false;
    for (s.ops.orders.items) |*o| {
        if (o.work.task != .care or o.work.subject == null or !o.work.subject.?.eql(h)) continue;
        if (o.worker != null) return true;
        delayed = s.time.tick -| o.opened >= 10 * HZ;
    }
    const tile = careSite(s, .{ .dinosaur = h });
    for (s.ops.actors.items) |*a| {
        const duty = &a.duty;
        if (duty.post.role != .ranger or duty.base < 0 or @import("../vehicles/vehicle_manual.zig").active(s, duty.person)) continue;
        if (!reachable(duty.base, tile)) continue;
        if (!delayed or duty.phase != .idle or @import("../vehicles/vehicle_route.zig").careAccess(s, a, tile)) return true;
    }
    return false;
}

pub fn needsAttention(s: *const Simulation, h: Handle) bool {
    const p = if (s.population) |*pop| pop else return false;
    if (h.kind != .dinosaur or !p.registry.contains(h)) return false;
    const d = p.herd.kernel.dinoRow(h.index);
    return !d.has(park.spatial.DEAD | park.spatial.GONE) and
        @as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0 and !careCovered(s, h);
}

/// Injuries without illness can still benefit from a manual care order.
pub fn recommendCare(s: *const Simulation, h: Handle, d: *const park.animals.Dino) bool {
    if (@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0) return !careCovered(s, h);
    // Time does the rest once a wound is dressed.
    if (s.population.?.herd.plans[h.index].wound.dressed != 0) return false;
    return d.health < 0.6 and !reserved(s, h);
}

pub fn reserved(s: *const Simulation, h: Handle) bool {
    for (s.ops.orders.items) |o| {
        if (o.work.subject) |subject| if (subject.eql(h)) return true;
    }
    return false;
}

const Priority = enum { danger, loose, sick, requested };

fn priority(s: *const Simulation, h: Handle) ?Priority {
    if (!ready(s, h)) return null;
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    if (wildlife.escaped(s, h)) {
        if (d.state == park.animals.DS.DS_SLEEP and b.plans[h.index].home < 0) return null;
        return if (d.has(park.spatial.CARNIVORE)) .danger else .loose;
    }
    if (@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0) return if (careReady(s, .{ .dinosaur = h })) .sick else null;
    if (wildlife.canSpay(s, h)) return .requested;
    return null;
}

pub fn next(s: *Simulation, a: *Actor) !?u32 {
    const air = a.duty.post.role == .helicopter;
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    const e = s.population.?.registry.get(a.duty.person).?;
    const from = if (a.duty.job.task == .collect) walk.cell(m, e) else a.duty.base;
    var preferred: ?Priority = null;
    var best: f64 = std.math.inf(f64);
    var target: ?Handle = null;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const h = s.population.?.registry.handle(.dinosaur, i) orelse continue;
        const rank = priority(s, h) orelse continue;
        if (air and rank != .danger and rank != .loose) continue;
        if (preferred) |ranked| if (@backingInt(rank) > @backingInt(ranked)) continue;
        if (reserved(s, h)) continue;
        const d = b.kernel.dinoRow(i);
        const cell = m.cellOf(d.x, d.z);
        if (!m.inBounds(cell.x, cell.z)) continue;
        const tile: i32 = if (rank == .sick) careSite(s, .{ .dinosaur = h }) else @intCast(m.index(cell.x, cell.z));
        if (!air and !reachable(from, tile)) continue;
        const dx = d.x - e.x;
        const dz = d.z - e.z;
        const distance = dx * dx + dz * dz;
        if (rank == preferred and distance >= best) continue;
        preferred = rank;
        best = distance;
        target = h;
    }
    if (target) |h| {
        const task: records.Task = switch (preferred.?) {
            .danger, .loose => .rescue,
            .sick => .care,
            .requested => .spay,
        };
        const id = try operations.request(s, .{ .task = task, .subject = h });
        s.events.emit(.{ .kind = .urgent, .tick = s.time.tick, .subject = h, .value = id, .detail = @tagName(task) });
        return id;
    }
    return null;
}

pub fn nextStock(s: *Simulation, from: i32) !?u32 {
    const job = wildlife.catchJob(s, from) orelse return null;
    if (!reachable(from, job.pickup) or !reachable(from, job.destination)) return null;
    const now = s.time.tick;
    const id = s.ops.stats.next_order;
    try s.ops.orders.append(s.allocator, .{
        .id = id,
        .opened = now,
        .deadline = now + @import("../economy/economy.zig").dayTicks(s.catalog.?.data()),
        .work = .{ .task = .collect, .order = id, .lot = job.number, .cell = job.destination },
    });
    s.ops.stats.next_order += 1;
    return id;
}

pub fn targetCell(s: *Simulation, work: records.Assignment) ?i32 {
    if (work.task == .collect) return wildlife.catchCell(s, work.lot, work.cell);
    if (work.task == .care) {
        const who = Patient.of(work);
        if (!careReady(s, who)) return null;
        const at = careSite(s, who);
        return if (at >= 0) at else null;
    }
    const h = work.subject orelse return null;
    if (!ready(s, h)) return null;
    if (work.task == .settle and s.population.?.herd.kernel.dinoRow(h.index).state == park.animals.DS.DS_SLEEP) return null;
    if (work.task == .spay and !wildlife.canSpay(s, h)) return null;
    if (work.task == .rescue and !wildlife.escaped(s, h)) return null;
    const at = walk.cell(&park.world.get().map, s.population.?.registry.get(h).?);
    return if (at >= 0) at else null;
}

// Stay with the sleeping animal until a safe return is possible.
pub fn settle(s: *Simulation, a: *Actor) !bool {
    const d = &a.duty;
    if (!try sleep(s, d.job.subject.?, d.job.order, d.job.task == .settle)) return false;
    if (d.job.task == .rescue) {
        try s.ops.fences.refresh(s);
        wildlife.clearBreach(s, d.job.subject.?, s.ops.fences.gaps.items);
    }
    d.until = s.time.tick + HZ;
    return true;
}

/// All crews, including a ranger or pilot directed by the owner, share
/// one charge and one sleep transition.
pub fn sleep(s: *Simulation, h: Handle, order: u32, awake_only: bool) !bool {
    if (!ready(s, h)) return false;
    const b = &s.population.?.herd;
    const animal_row = b.kernel.dinoRow(h.index);
    if (animal_row.state == park.animals.DS.DS_SLEEP) {
        if (awake_only) return false;
        // Jobs.TOP_UP while guarding a broken enclosure is free.
        if (b.plans[h.index].timer < 20) b.plans[h.index].timer = 60;
    } else {
        const amount = s.catalog.?.data().settings.tranq_cost;
        try s.economy.?.lifetime.check(.{ .category = .staff_work, .amount = amount });
        if (!wildlife.sedate(s, h)) return false;
        try @import("dispatch.zig").charge(s, amount, false);
        s.ops.services.rangers.billed += 1;
        s.events.emit(.{ .kind = .rescued, .tick = s.time.tick, .subject = h, .value = order, .detail = "asleep" });
    }
    return true;
}

pub fn carry(s: *Simulation, a: *const Actor) void {
    const d = &a.duty;
    if (d.job.task == .collect) return; // A goat or pig rides inside the jeep.
    if (d.post.role == .helicopter) {
        // The pilot keeps at least 25 seconds on the dose in the sling.
        const plan = &s.population.?.herd.plans[d.job.subject.?.index];
        plan.timer = @max(plan.timer, 25);
    }
    const e = s.population.?.registry.get(d.person).?;
    wildlife.convey(s, d.job.subject.?, .{ .x = e.x, .y = if (d.post.role == .helicopter) e.y - 8 else e.y + 1.2, .z = e.z });
}

pub fn drop(s: *Simulation, a: *const Actor) !void {
    const d = &a.duty;
    const e = s.population.?.registry.get(d.person).?;
    const h = d.job.subject.?;
    const m = &park.world.get().map;
    if (wildlife.unload(s, h, walk.cell(m, e))) return;
    const o = s.ops.request(d.job.order) orelse return error.InvalidDispatch;
    if (wildlife.unload(s, h, o.work.cell) or wildlife.unload(s, h, d.job.cell) or wildlife.unload(s, h, d.base)) return;
    // A landscape edit may have flooded the pickup spot while the animal
    // was in the air. Cover the remaining island with the same 12-cell
    // landing search, preserving its clearance and ground checks.
    var z: i64 = 0;
    while (z < m.n) : (z += 24) {
        var x: i64 = 0;
        while (x < m.n) : (x += 24) {
            const tile = m.index(@min(x + 12, m.n - 1), @min(z + 12, m.n - 1));
            if (wildlife.unload(s, h, @intCast(tile))) return;
        }
    }
    return error.NoSafeLanding;
}
