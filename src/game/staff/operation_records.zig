//! OPS1 keeps long-running work beside its registry identity. Building
//! IDs identify a post. A moving vehicle or the worker covering a shift
//! uses a generation-checked registry handle. Cache data is never saved.
const std = @import("std");
const park = @import("park");
const entities = @import("../simulation/entities.zig");
const posts = @import("staff_posts.zig");
const payroll = @import("../economy/economy_payroll.zig");
const codec = @import("../visitors/visitor_codec.zig");
const buildings = @import("../buildings/building_records.zig");
const Path = @import("staff_walk.zig").Path;
const Motor = @import("../vehicles/vehicle_motion.zig").Motor;
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;
pub const Handle = entities.Handle;
pub const max_orders = 1024;
pub const max_riders = 32768;

pub const Task = enum {
    patrol,
    sweep,
    tend,
    survey,
    assist,
    inspect,
    repair,
    care,
    medical,
    security,
    mend,
    mow,
    spay,
    rescue,
    collect,
    shield,
    settle,
};
pub const Phase = enum {
    idle,
    outbound,
    working,
    returning,
    boarding,
    touring,
    calling,
    driving,
    delivering,
};

pub const Assignment = struct {
    task: Task = .patrol,
    lot: u32 = 0, // Packed edge for mend, stock number for collect, building ID otherwise.
    cell: i32 = -1,
    subject: ?Handle = null,
    order: u32 = 0,
};

/// A dispatch request keeps its target until completed, canceled, or
/// expired. Ordinary patrols and sweeps do not need a persistent request.
pub const Order = struct {
    id: u32,
    work: Assignment,
    opened: u64,
    deadline: u64,
    worker: ?Handle = null,
    party: u32 = 0,
    aided: u32 = 0,
    helped: bool = false,
    pub fn urgent(self: Order) bool {
        return self.work.task == .medical or self.work.task == .security;
    }
};

pub const Commute = struct {
    person: Handle,
    coming: bool,
    target: i32,
    started: u64,
    next_attempt: u64 = 0,
    version: u64 = 0,
};

pub const Duty = struct {
    post: posts.Post,
    person: Handle,
    phase: Phase = .idle,
    job: Assignment = .{},
    motor: Motor = .{},
    base: i32 = -1,
    version: u64 = 0,
    shift: u8 = 0,
    next_shift: u64,
    change: ?Commute = null,
    until: u64 = 0,
    blocked_since: u64 = 0,
    stop: u32 = 0,
    next_stop: u32 = 0,
    seats: u16 = 0,
    trips: u32 = 0,
    finished: u32 = 0,
    distance: f64 = 0,

    pub fn key(self: *const Duty) u64 {
        return self.post.key();
    }

    pub fn occupied(self: *const Duty) bool {
        return self.seats > 0 or self.job.order != 0;
    }
};

pub const Actor = struct {
    duty: Duty,
    flight: @import("dispatch_air.zig").Flight = .{},
    crew: @import("crew_walk.zig").Crew = .{},
    cabin: @import("../vehicles/bus_cabin.zig").Cabin = .{},
    exiting: @import("../vehicles/bus_cabin.zig").Cabin = .{},
    garage: @import("../vehicles/vehicle_dock.zig").Drive = .{},
    yield: @import("../vehicles/vehicle_yield.zig").Yield = .{},
    passenger: @import("../wildlife/stock_passenger.zig").Passenger = .{},
    passenger_body: @import("../wildlife/stock_body.zig").Body = .{},
    outing: @import("staff_outings.zig").Outing = .{},
    path: Path = .{},
    commute: Path = .{},
    // Derived only. A stalled order can be examined by the Manager on
    // every frame, including while paused. Never serialize route probes.
    care_routes: [4]?@import("../vehicles/vehicle_route.zig").Access = @splat(null),

    pub fn occupied(self: *const Actor) bool {
        return self.duty.occupied() or self.crew.onFoot() or self.exiting.generation != 0;
    }

    pub fn deinit(self: *Actor, a: Allocator) void {
        self.path.deinit(a);
        self.commute.deinit(a);
    }
    pub fn stop(self: *Actor) void {
        self.path.finish();
        self.duty.motor = .{};
        self.garage = .{};
        self.yield = .{};
        self.duty.blocked_since = 0;
    }
};

pub const Connection = enum { walking, waiting, aboard, boarding, alighting };
pub const Trip = struct {
    party: u32 = 0, // staff trips use commuter instead
    commuter: ?Handle = null,
    line: u32,
    board: u32,
    alight: u32,
    final: u32,
    phase: Connection = .walking,
    carrier: ?Handle = null,
    from: u64, // Start tick for each leg, or the first step out for an alighting commuter.
    version: u64,
    leaving: bool = false,
    transfers: u16 = 0,
};

pub const Totals = struct {
    hired: u64 = 0,
    dismissed: u64 = 0,
    changes: u64 = 0,
    commuters: u64 = 0,
    late: u64 = 0,
    patrols: u64 = 0,
    swept: u64 = 0,
    tended: u64 = 0,
    surveys: u64 = 0,
    survey_score: f64 = 0,
    guards: u64 = 0,
    inspections: u64 = 0,
    repaired: u64 = 0,
    care: u64 = 0,
    cases: u64 = 0,
    treated: u64 = 0,
    incidents: u64 = 0,
    resolved: u64 = 0,
    expired: u64 = 0,
    canceled: u64 = 0,
    work_cost: u64 = 0,
    compensation: u64 = 0,
    tours: u64 = 0,
    safari_guests: u64 = 0,
    stops: u64 = 0,
    boardings: u64 = 0,
    transfers: u64 = 0,
    bus_staff: u64 = 0,
    missed: u64 = 0,
    reroutes: u64 = 0,
    blocked: u64 = 0,
    next_order: u32 = 1,
};

// Save the actual charge at boarding. A change to the park's price
// list cannot change the refund for a cut route.
pub const Receipt = struct { party: u32, fare: u32 };

pub const Station = struct { lot: u32, access: i32, route: []i32 };

pub const Office = struct {
    // Derived after loading or changing a map, a roster, or a booking.
    built_for: ?u64 = null,
    routes_for: ?u64 = null,
    reserved_rooms: []u16 = &.{},
    guest_rooms: usize = 0,
    stations: std.ArrayList(Station) = .empty,
    fences: @import("operation_fence.zig").Cache = .{},
    services: @import("../visitors/services.zig").State = .{},
    cases: @import("dispatch_medical.zig").Cases = .{},
    stats: Totals = .{},
    // Earlier saves used flat repair and ranger rates. Count only work
    // invoiced at catalog rates so the historical ledger stays exact.
    billed: Charges = .{},
    contracted: u64 = 0,
    mended: u64 = 0,

    vacancies: payroll.Counts = .initFill(0),
    actors: std.ArrayList(Actor) = .empty,
    orders: std.ArrayList(Order) = .empty,
    rides: std.ArrayList(Trip) = .empty,
    tickets: std.ArrayList(Receipt) = .empty,

    pub const Charges = struct {
        fixes: u64 = 0,
        treatments: u64 = 0,
        patches: u64 = 0,

        fn any(self: Charges) bool {
            return self.fixes != 0 or self.treatments != 0 or self.patches != 0;
        }
    };

    pub fn deinit(self: *Office, a: Allocator) void {
        for (self.actors.items) |*worker| worker.deinit(a);
        self.actors.deinit(a);
        a.free(self.reserved_rooms);
        self.clearStations(a);
        self.stations.deinit(a);
        self.fences.deinit(a);
        self.services.deinit(a);
        self.cases.deinit(a);
        self.orders.deinit(a);
        self.rides.deinit(a);
        self.tickets.deinit(a);
        self.* = .{};
    }
    pub fn clearStations(self: *Office, a: Allocator) void {
        self.routes_for = null;
        for (self.stations.items) |row| a.free(row.route);
        self.stations.clearRetainingCapacity();
    }
    pub fn station(self: *const Office, lot: u32) ?Station {
        for (self.stations.items) |row| if (row.lot == lot) return row;
        return null;
    }
    pub fn changed(self: *const Office) bool {
        return self.services.changed() or self.stats.hired != 0 or self.stats.next_order != 1 or self.billed.any() or self.contracted != 0 or self.mended != 0;
    }
    pub fn at(self: *const Office, lot: u32, slot: u8) ?*Actor {
        const key = (@as(u64, lot) << 8) | slot;
        var lo: usize = 0;
        var hi = self.actors.items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const other = self.actors.items[mid].duty.key();
            if (other == key) return &self.actors.items[mid];
            if (other < key) lo = mid + 1 else hi = mid;
        }
        return null;
    }
    pub fn find(self: *const Office, person: Handle) ?*Actor {
        for (self.actors.items) |*worker| if (worker.duty.person.eql(person)) return worker;
        return null;
    }
    pub fn held(self: *const Office, lot: u32) bool {
        return self.holdsSite(lot, false);
    }

    /// A moved garage retains its roster and calls. Repair crews also
    /// resolve their destination by lot ID whenever the road graph changes.
    /// Removal must still leave every assigned worker and patient a home.
    pub fn holdsSite(self: *const Office, lot: u32, moving: bool) bool {
        for (self.cases.rows.items) |*case|
            if (case.visit.clinic == lot and case.visit.treated_at != 0) return true;
        for (self.actors.items) |*worker| {
            const d = &worker.duty;
            if (d.post.lot != lot) continue;
            if (moving and (d.post.role == .ranger or d.post.role == .maintenance)) continue;
            if (worker.occupied() or worker.garage.stage != .none) return true;
        }
        for (self.orders.items) |work| {
            if (work.work.lot != lot) continue;
            switch (work.work.task) {
                .mend, .collect, .care => continue, // These tasks store a fence edge or an animal's number.
                .repair, .inspect, .security => if (moving) continue,
                else => {},
            }
            return true;
        }
        return false;
    }

    /// Reverse and docking curves end at the old driveway. Stop following
    /// them in place. Dispatch replans from here on the next tick using
    /// the new graph and the same job, including a loaded ranger jeep.
    pub fn moved(self: *Office, lot: u32) void {
        for (self.actors.items) |*worker| {
            if (worker.duty.post.lot != lot or worker.garage.stage == .none) continue;
            const yaw = worker.duty.motor.yaw;
            worker.stop();
            worker.duty.motor.yaw = yaw;
        }
    }
    pub fn collecting(self: *const Office, number: u32) bool {
        for (self.orders.items) |o| if (o.work.task == .collect and o.work.lot == number) return true;
        return false;
    }
    /// Whether rangers have been asked to treat this goat or pig.
    pub fn treating(self: *const Office, number: u32) bool {
        for (self.orders.items) |o| if (o.work.task == .care and o.work.subject == null and o.work.lot == number) return true;
        return false;
    }
    pub fn repairing(self: *const Office, lot: u32) bool {
        for (self.orders.items) |o| if (o.work.task == .repair and o.work.lot == lot) return true;
        return false;
    }
    pub fn request(self: *const Office, id: u32) ?*Order {
        if (id == 0) return null;
        for (self.orders.items) |*o| if (o.id == id) return o;
        return null;
    }
    pub fn inTransit(self: *const Office, party: u32) ?*Trip {
        if (party == 0) return null;
        for (self.rides.items) |*ride| if (ride.party == party) return ride;
        return null;
    }

    // Optional per-actor work survives roster sorting and a reused slot.
    // Keep checkpoints compact by writing only nondefault records.
    // The OPS1 wire order differs from the field order in Actor.
    const detail_tags = .{
        .flight = "AIR1",
        .outing = "FREE",
        .passenger = "LIVE",
        .garage = "BAYS",
        .cabin = "SEAT",
        .exiting = "EXIT",
        .crew = "WALK",
        .yield = "BACK",
        .passenger_body = "HURT",
    };
    const detail_fields = std.meta.fieldNames(@TypeOf(detail_tags));

    fn writeDetail(self: *const Office, w: *Writer, comptime field: []const u8) !void {
        const T = @FieldType(Actor, field);
        var n: u32 = 0;
        for (self.actors.items) |*a| n += @intFromBool(!std.meta.eql(@field(a, field), T{}));
        if (n == 0) return;
        const magic: *const [4]u8 = @field(detail_tags, field);
        try w.writeAll(magic);
        try w.writeInt(u32, n, .little);
        for (self.actors.items, 0..) |*a, i| {
            const detail = @field(a, field);
            if (std.meta.eql(detail, T{})) continue;
            try w.writeInt(u32, @intCast(i), .little);
            try codec.put(w, detail);
        }
    }

    fn readDetail(self: *Office, r: *Reader, comptime field: []const u8) !void {
        const magic: *const [4]u8 = @field(detail_tags, field);
        if (r.bufferedLen() < 4 or !std.mem.eql(u8, try r.peek(4), magic)) return;
        r.toss(4);
        const T = @FieldType(Actor, field);
        const count = try r.takeInt(u32, .little);
        if (count == 0 or count > self.actors.items.len) return error.InvalidRoster;
        var start: usize = 0;
        for (0..count) |_| {
            const i = try r.takeInt(u32, .little);
            if (i < start or i >= self.actors.items.len) return error.InvalidRoster;
            const detail = try codec.take(T, r);
            if (std.meta.eql(detail, T{})) return error.InvalidRoster;
            @field(self.actors.items[i], field) = detail;
            start = i + 1;
        }
    }

    pub fn writeState(self: *const Office, w: *Writer) !void {
        try codec.put(w, self.stats);
        for (std.enums.values(payroll.Role)) |role| try codec.put(w, self.vacancies.get(role));
        try w.writeInt(u32, @intCast(self.actors.items.len), .little);
        for (self.actors.items) |*actor| {
            try codec.put(w, actor.duty);
            try actor.path.write(w);
            try actor.commute.write(w);
        }
        try w.writeInt(u32, @intCast(self.orders.items.len), .little);
        for (self.orders.items) |o| try codec.put(w, o);
        try w.writeInt(u32, @intCast(self.rides.items.len), .little);
        for (self.rides.items) |ride| try codec.put(w, ride);
        if (self.billed.any()) {
            try w.writeAll("BILL");
            try codec.put(w, self.billed);
        }
        if (self.mended != 0) {
            try w.writeAll("MEND");
            try w.writeInt(u64, self.mended, .little);
        }
        if (self.contracted != 0) {
            try w.writeAll("FIRM");
            try w.writeInt(u64, self.contracted, .little);
        }
        if (self.tickets.items.len != 0) {
            try w.writeAll("FARE");
            try w.writeInt(u32, @intCast(self.tickets.items.len), .little);
            for (self.tickets.items) |item| try codec.put(w, item);
        }
        try self.services.write(w);
        try self.cases.write(w);
        inline for (detail_fields) |field| try self.writeDetail(w, field);
    }

    pub fn restore(a: Allocator, bytes: []const u8, registry: *entities.Registry, table: *const buildings.Table, tick: u64, version: u64) !Office {
        var self = Office{};
        errdefer self.deinit(a);
        // The outpost truck is a private vehicle. It has no hired driver
        // and its sole registry slot is checked by survival.validate.
        var total = registry.count(.staff) + registry.count(.vehicle);
        if (total == 1 and registry.count(.vehicle) == 1) {
            if (registry.handle(.vehicle, 0)) |h| if (registry.read(h).?.role == .old_truck) {
                total = 0;
            };
        }
        if (bytes.len == 0) {
            if (total != 0) return error.MissingOperations;
            return self;
        }
        var r = Reader.fixed(bytes);
        const m = &park.world.get().map;
        self.stats = try codec.take(Totals, &r);
        const stats = &self.stats;
        if (stats.next_order == 0 or stats.dismissed > stats.hired or stats.hired - stats.dismissed > total or
            stats.survey_score < 0 or stats.survey_score > @as(f64, @floatFromInt(stats.surveys))) return error.InvalidWorkTotals;
        for (std.enums.values(payroll.Role)) |role| {
            const n = try r.takeInt(u32, .little);
            if (n > 3 * buildings.limit or (role.permanent() and n != 0)) return error.InvalidVacancies;
            self.vacancies.set(role, n);
        }
        const count = try r.takeInt(u32, .little);
        if (count != stats.hired - stats.dismissed or count > buildings.limit * 3) return error.InvalidRoster;
        try self.actors.ensureTotalCapacity(a, count);
        var seen = std.AutoHashMapUnmanaged(u64, void).empty;
        defer seen.deinit(a);
        var prior: u64 = 0;
        var all: usize = 0;
        for (0..count) |_| {
            const d = try codec.take(Duty, &r);
            const e = registry.get(d.person) orelse return error.MissingEmployee;
            if ((d.person.kind != .staff and d.person.kind != .vehicle) or d.key() <= prior or
                (try seen.getOrPut(a, identity(d.person))).found_existing or e.role != d.post.role or
                d.post.role == .none or d.post.role == .commuter or d.post.role == .old_truck or
                d.shift > 1 or d.post.slot > 2 or d.post.lot >= table.next_id or d.version > version or
                d.distance < 0 or d.blocked_since > tick or d.seats > 256 or !location(m, d.base) or !location(m, d.job.cell)) return error.InvalidRoster;
            prior = d.key();
            all += 1;
            if (d.change) |runner| {
                const c = registry.get(runner.person) orelse return error.MissingEmployee;
                if (c.role != .commuter or (try seen.getOrPut(a, identity(runner.person))).found_existing or
                    runner.started > tick or runner.version > version or !location(m, runner.target)) return error.InvalidCommute;
                all += 1;
            }
            var actor = Actor{ .duty = d };
            errdefer actor.deinit(a);
            actor.path = try Path.read(a, &r, m);
            actor.commute = try Path.read(a, &r, m);
            if (!d.motor.valid(actor.path.cells.items.len) or (d.change == null and !actor.commute.done())) return error.InvalidStaffPath;
            self.actors.appendAssumeCapacity(actor);
        }
        if (total != all) return error.InvalidRoster;
        const n = try r.takeInt(u32, .little);
        if (n > max_orders) return error.InvalidDispatch;
        var last: u32 = 0;
        for (0..n) |_| {
            const o = try codec.take(Order, &r);
            if (o.id <= last or o.id >= stats.next_order or o.opened > tick or o.deadline < o.opened or o.work.order != o.id or
                !location(m, o.work.cell) or (o.work.task != .mend and o.work.task != .collect and o.work.task != .care and o.work.lot >= table.next_id)) return error.InvalidDispatch;
            if (o.worker) |h| {
                const actor = self.find(h) orelse return error.InvalidDispatch;
                if (actor.duty.job.order != o.id) return error.InvalidDispatch;
            }
            try self.orders.append(a, o);
            last = o.id;
        }
        for (self.actors.items) |*worker| {
            if (worker.duty.job.order == 0) continue;
            const order = self.request(worker.duty.job.order) orelse return error.InvalidDispatch;
            if (order.worker == null or !order.worker.?.eql(worker.duty.person)) return error.InvalidDispatch;
        }
        const riders = try r.takeInt(u32, .little);
        if (riders > max_riders) return error.InvalidBoarding;
        seen.clearRetainingCapacity();
        for (0..riders) |_| {
            const trip = try codec.take(Trip, &r);
            if ((trip.party == 0) != (trip.commuter != null) or trip.board == 0 or trip.alight == 0 or trip.final == 0 or
                trip.version > version) return error.InvalidBoarding;
            const at_door = trip.phase == .boarding or trip.phase == .alighting;
            const latest = tick +| if (trip.phase == .alighting and trip.commuter != null) @as(u64, @import("../vehicles/bus_doors.zig").last_exit) else 0;
            if (trip.from > latest or
                (at_door or trip.phase == .aboard) != (trip.carrier != null)) return error.InvalidBoarding;
            const key: u64 = if (trip.commuter) |h| identity(h) else (@as(u64, 1) << 63) | trip.party;
            if ((try seen.getOrPut(a, key)).found_existing) return error.InvalidBoarding;
            if (trip.commuter) |h| {
                if ((registry.get(h) orelse return error.InvalidBoarding).role != .commuter) return error.InvalidBoarding;
            }
            if (trip.carrier) |h| {
                if ((registry.get(h) orelse return error.InvalidBoarding).role != .bus) return error.InvalidBoarding;
            }
            try self.rides.append(a, trip);
        }
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "BILL")) {
            r.toss(4);
            self.billed = try codec.take(Charges, &r);
            if (!self.billed.any()) return error.InvalidWorkTotals;
        }
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "MEND")) {
            r.toss(4);
            self.mended = try r.takeInt(u64, .little);
            if (self.mended == 0) return error.InvalidWorkTotals;
        }
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "FIRM")) {
            r.toss(4);
            self.contracted = try r.takeInt(u64, .little);
            if (self.contracted == 0) return error.InvalidWorkTotals;
        }
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "FARE")) {
            r.toss(4);
            const tickets = try r.takeInt(u32, .little);
            if (tickets == 0 or tickets > max_riders) return error.InvalidTicket;
            seen.clearRetainingCapacity();
            for (0..tickets) |_| {
                const item = try codec.take(Receipt, &r);
                if (item.party == 0 or item.fare == 0 or (try seen.getOrPut(a, item.party)).found_existing) return error.InvalidTicket;
                try self.tickets.append(a, item);
            }
        }
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "SVCS")) {
            r.toss(4);
            try self.services.read(a, &r, table, tick);
        }
        if (r.bufferedLen() >= 4 and std.mem.eql(u8, try r.peek(4), "AID1")) {
            r.toss(4);
            try self.cases.read(a, &r, version);
        }
        inline for (detail_fields) |field| try self.readDetail(&r, field);
        if (r.bufferedLen() != 0) return error.InvalidOperationsLength;
        return self;
    }
};

fn identity(person: Handle) u64 {
    return (@as(u64, @backingInt(person.kind)) << 32) | person.index;
}

fn location(m: *const park.map.Map, tile: i32) bool {
    return tile >= -1 and tile < m.n * m.n;
}

test "OPS1 optional details retain their original bytes across a gap in the roster" {
    const t = std.testing;
    // Duty and paths are separate from the optional part of the record.
    var rows: [3]Actor = @splat(.{ .duty = undefined });
    for ([_]usize{ 0, 2 }) |i| {
        rows[i].flight.goal = @intCast(i + 10);
        rows[i].outing.goal = @intCast(i + 20);
        rows[i].passenger.number = @intCast(i + 30);
        rows[i].garage.through = @floatFromInt(i + 40);
        rows[i].cabin.generation = @intCast(i + 50);
        rows[i].exiting.generation = @intCast(i + 60);
    }
    var office = Office{ .actors = .initBuffer(&rows) };
    office.actors.items.len = rows.len;
    var out = Writer.Allocating.init(t.allocator);
    defer out.deinit();
    inline for (Office.detail_fields) |field| try office.writeDetail(&out.writer, field);
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(out.written(), &digest, .{});
    try t.expectEqualStrings("49e8deece38ee4f5dd9a4fb17bf941d54b087e3254516a448587bb2878bc7c05", &std.fmt.bytesToHex(digest, .lower));

    var r = Reader.fixed(out.written());
    inline for (Office.detail_fields) |field| {
        const first = @field(rows[0], field);
        const last = @field(rows[2], field);
        for (&rows) |*row| @field(row, field) = .{};
        try office.readDetail(&r, field);
        try t.expectEqualDeep(first, @field(rows[0], field));
        try t.expectEqualDeep(@FieldType(Actor, field){}, @field(rows[1], field));
        try t.expectEqualDeep(last, @field(rows[2], field));
    }
    try t.expectEqual(0, r.bufferedLen());
}

test "an empty office can be loaded, but an unknown post cannot be invented" {
    const t = std.testing;
    defer park.world.shutdown();
    var reg = entities.Registry.init(t.allocator);
    defer reg.deinit();
    const table = buildings.Table{};
    var office = Office{};
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try office.writeState(&out.writer);
    var back = try Office.restore(t.allocator, out.written(), &reg, &table, 0, 0);
    defer back.deinit(t.allocator);
    try t.expect(!back.changed());
    _ = try reg.create(.staff, .{ .role = .cleaner });
    try t.expectError(error.MissingOperations, Office.restore(t.allocator, &.{}, &reg, &table, 0, 0));
    try t.expectError(error.InvalidRoster, Office.restore(t.allocator, out.written(), &reg, &table, 0, 0));
}
