//! Host commands take effect at completed tick boundaries. Structural
//! errors reject a submission. World-dependent refusals are reported in
//! order and leave later scheduled commands free to run.
const std = @import("std");
const edit = @import("../../world/edit.zig");
const entities = @import("entities.zig");
const events = @import("events.zig");
const construction = @import("../buildings/construction.zig");
const economy = @import("../economy/economy.zig");
const Simulation = @import("simulation.zig").Simulation;

const BySpecies = struct { species: []const u8 };

pub const Action = union(enum) {
    edit: []const edit.Action,
    line: edit.Line,
    bulldoze: edit.Bulldoze,
    grass: @import("../../world/edit_turf.zig").Brush,
    sculpt: @import("../../world/edit_sculpt.zig").Stroke,
    remove: entities.Handle,
    sell: entities.Handle,
    marker: i64,
    build: construction.Build,
    relocate: construction.Move,
    demolish: u32,
    hatch: @import("../dinosaurs/hatch.zig").Request,
    incubate: BySpecies,
    expedition: []const u8,
    study: []const u8,
    project: []const u8,
    wildlife: @import("../wildlife/wildlife.zig").Action,
    adviser: @import("../advisers/advisers.zig").Request,
    owner: @import("../player/owner.zig").Action,
    story: @import("../missions/story.zig").Request,
    survival: @import("../survival/survival.zig").Action,
    scenario: @import("../missions/scenario.zig").Action,
    animal: @import("../player/played_animal.zig").Action,
    marketing: @import("../economy/marketing.zig").Request,
    release_hatchling: @import("../dinosaurs/hatch.zig").Request,
    sell_hatchling: BySpecies,
    staff: @import("../staff/operations.zig").Staffing,
    dispatch: @import("../staff/operations.zig").Dispatch,
    read_notices,
    open: bool,
    feeder: struct { id: u32, on: bool },
    price: @import("../economy/prices.zig").Set,
    /// Ask guest services for the fair price of "entrance" or a building type.
    price_study: []const u8,
    borrow: u32,
    repay: u32,
    contract: u32,
    grant: u32,

    pub fn validate(self: Action) !void {
        switch (self) {
            .edit => |batch| {
                if (batch.len == 0 or batch.len > edit.max_actions) return error.InvalidEditCount;
                for (batch) |action| if (!std.math.isFinite(action.amount)) return error.InvalidTerrainAmount;
            },
            .remove, .sell => |handle| if (handle.generation == 0) return error.InvalidHandle,
            .build => |r| {
                if (r.type.len == 0 or r.type.len > 128 or r.rotation > 3 or (r.door != null and r.door.?.rotation > 3)) return error.InvalidBuildingSite;
            },
            .relocate => |r| if (r.rotation > 3 or r.id == 0) return error.InvalidBuildingSite,
            .demolish => |id| if (id == 0) return error.NoSuchBuilding,
            inline .hatch, .incubate, .release_hatchling, .sell_hatchling => |r| if (r.species.len == 0 or r.species.len > 128) return error.UnknownSpecies,
            .expedition, .study, .project, .price_study => |id| if (!@import("content").research.validId(id)) return error.UnknownResearch,
            .wildlife => |req| try req.validate(),
            .adviser => |req| try req.validate(),
            .owner => |req| try req.validate(),
            .story => |req| try req.validate(),
            .survival => |req| try req.validate(),
            .scenario => |req| try req.validate(),
            .animal => |req| try req.validate(),
            .marketing => |req| try req.validate(),
            .price => |change| try change.validate(),
            .grant => |amount| switch (amount) {
                10_000, 100_000, 1_000_000 => {},
                else => return error.InvalidGrant,
            },
            .borrow, .repay => |amount| if (amount == 0) return error.InvalidLoanAmount,
            .feeder => |req| if (req.id == 0) return error.NoSuchBuilding,
            .sculpt => |s| try s.validate(),
            .line, .bulldoze, .grass, .staff, .dispatch, .contract, .marker, .read_notices, .open => {},
        }
    }
};

pub const Queue = @import("../../core/simulation/command_queue.zig").Queue(Action);
pub const Request = Queue.Request;
pub const max_document_bytes = 4 * 1024 * 1024;

pub fn load(s: *Simulation, bytes: []const u8) !void {
    if (bytes.len > max_document_bytes) return error.CommandPayloadTooLarge;
    const doc = try std.json.parseFromSlice([]const Request, s.allocator, bytes, .{});
    defer doc.deinit();
    try s.commands.schedule(s.allocator, s.time.tick, doc.value);
}

pub fn execute(s: *Simulation, record: Queue.Record) anyerror!void {
    apply(s, record) catch |err| {
        s.events.refuse(describe(record.id, record.action));
        s.events.emit(.{
            .tick = s.time.tick,
            .kind = .rejected,
            .id = record.id,
            .subject = if (record.action == .remove) record.action.remove else null,
            .detail = @errorName(err),
        });
        return err;
    };
}

/// The command's kind and, for a nested request, its own kind
/// ("animal" "interact"), for the console's refused lines.
fn describe(id: u64, action: Action) @import("events.zig").Stream.Refusal {
    return switch (action) {
        inline else => |payload, tag| .{ .id = id, .action = @tagName(tag), .sub = innerTag(payload) },
    };
}

fn innerTag(payload: anytype) []const u8 {
    const P = @TypeOf(payload);
    return switch (@typeInfo(P)) {
        .@"union" => |u| if (u.tag_type != null) @tagName(std.meta.activeTag(payload)) else "",
        .@"enum" => |e| if (e.is_exhaustive) @tagName(payload) else "",
        else => "",
    };
}

/// Price an action before touching a resident, building or path. Landscape
/// costs depend on the final draft and are checked inside edit.purchase.
fn quote(s: *const Simulation, action: Action) !?economy.Line {
    const e = if (s.economy) |*e| e else return switch (action) {
        .price, .price_study, .borrow, .repay, .grant, .sell, .sell_hatchling => error.GeneratedParkRequired,
        else => null,
    };
    const data = s.catalog.?.data();
    const table = &s.buildings;
    const line: economy.Line = switch (action) {
        .build => |req| .{ .category = .construction, .amount = economy.buildCost(data, table, try @import("../buildings/building_records.zig").typeIndex(data, req.type)) },
        .relocate => |req| .{ .category = .construction, .amount = economy.moveCost(data, (table.get(req.id) orelse return error.NoSuchBuilding).kind) },
        .demolish => |id| .{ .category = .refunds, .amount = economy.refund(data, table, id) },
        .sell_hatchling => |req| .{ .category = .sales, .amount = economy.salePrice(data, (data.speciesById(req.species) orelse return error.UnknownSpecies).cost) },
        inline .hatch, .incubate => |req| .{ .category = .incubation, .amount = (data.speciesById(req.species) orelse return error.UnknownSpecies).cost },
        .sell => |h| .{ .category = .sales, .amount = try economy.sale(s, h) },
        .grant => |amount| .{ .category = .grants, .amount = amount },
        .borrow => |amount| .{ .category = .borrowed, .amount = amount },
        .repay => |amount| .{ .category = .repaid, .amount = amount },
        else => return null,
    };
    try e.check(line);
    return line;
}

pub fn apply(s: *Simulation, record: Queue.Record) !void {
    const action = record.action;
    try @import("../missions/scenario.zig").restrict(s, action);
    // The owner stays off the map while the player is an animal.
    if (s.owner.animal.kind != .none and (action == .owner or action == .survival)) return error.LeaveTheAnimalFirst;
    if (action == .grant and s.progress.mode != .sandbox) return error.SandboxRequired;
    if (s.isSurvival()) {
        const lot = switch (action) {
            .demolish => |id| id,
            .relocate => |req| req.id,
            else => 0,
        };
        if (lot != 0) if (s.buildings.get(lot)) |e| switch (e.definition(s.catalog.?.data()).kind) {
            .hut, .lookout => return error.RemoveAtCamp,
            else => {},
        };
    }
    if (s.isReserve()) switch (action) {
        .edit => |batch| for (batch) |a| switch (a.tool) {
            .tree, .giant_tree, .rock, .low_plant, .clear, .raise, .lower, .level, .smooth => {},
            else => return error.ParkRequired,
        },
        .story => |q| if (q != .read) return error.ParkRequired,
        // scenario.restrict already protects the mission animal and
        // rejects general removal while the time trial is running.
        .remove => if (s.scenario.status != .editing) return error.ParkRequired,
        .bulldoze, .grass, .sculpt, .demolish, .relocate, .read_notices, .feeder, .scenario, .animal, .owner, .survival, .wildlife, .marker => {},
        else => return error.ParkRequired,
    };
    const payment = if (s.isReserve()) null else try quote(s, action);
    var landscape: edit.Invoice = .{};
    var event: events.Event = .{ .tick = s.time.tick, .kind = undefined, .id = record.id };
    switch (action) {
        .read_notices => {
            s.events.log.read();
            event.kind = .notices_read;
        },
        .feeder => |req| {
            const e = &s.buildings.rows.items[s.buildings.index(req.id) orelse return error.NoSuchBuilding];
            if (e.definition(s.catalog.?.data()).diet != .carnivore) return error.InvalidFeederBuilding;
            if (e.feeding == req.on) return error.NoChange;
            e.feeding = req.on;
            construction.refreshStock(s);
            event.kind = .feeder_changed;
            event.value = e.id;
            event.detail = if (req.on) "on" else "off";
        },
        .edit, .line, .bulldoze, .grass, .sculpt => {
            landscape = switch (action) {
                .sculpt => |req| .{ .construction = try req.apply(s, true) },
                .line => |req| try edit.line(s, req),
                .grass => |req| .{ .construction = try req.lay(s) },
                .edit => |batch| try edit.purchase(s, batch),
                .bulldoze => |req| blk: {
                    try req.apply(s);
                    break :blk .{};
                },
                else => unreachable,
            };
            event.kind = .landscape;
            event.value = @intCast(s.input.graph_version);
        },
        .remove, .sell => |handle| {
            event.subject = handle;
            const p = if (s.population) |*p| p else return error.CaptureRequired;
            try @import("../staff/operations.zig").checkRemoval(s, handle);
            if (!try p.remove(&s.visitors, handle)) return error.StaleHandle;
            @import("../visitors/visitor_people.zig").detached(s, handle);
            if (handle.kind == .dinosaur) construction.refreshStock(s);
            event.kind = if (action == .sell) .sold else .removed;
            if (action == .sell) event.value = @intCast(payment.?.amount);
        },
        .build => |r| {
            const id = try construction.build(s, r);
            event.kind = .building_started;
            event.value = id;
            event.detail = s.buildings.get(id).?.definition(s.catalog.?.data()).id;
        },
        .relocate => |r| {
            try construction.relocate(s, r);
            event.kind = .relocated;
            event.value = r.id;
        },
        .demolish => |id| {
            try construction.demolish(s, id);
            event.kind = .demolished;
            event.value = id;
        },
        inline .expedition, .study, .project => |id, tag| {
            const research = @import("../research/research.zig");
            event.kind = switch (tag) {
                .expedition => .dig_started,
                .study => .study_started,
                .project => .project_started,
                else => unreachable,
            };
            event.detail = try research.start(s, @field(research.Action, @tagName(tag)), id, record.id);
        },
        inline .hatch, .incubate => |r, tag| {
            event.kind = .incubating;
            event.value = try construction.incubate(s, r.species, if (tag == .hatch) .{ .x = r.x, .z = r.z } else null);
            event.detail = s.catalog.?.data().speciesById(r.species).?.id;
        },
        .release_hatchling => |r| {
            event.kind = .hatchling_released;
            event.subject = try construction.takeReady(s, r.species, .{ .x = r.x, .z = r.z });
            event.detail = s.catalog.?.data().speciesById(r.species).?.id;
        },
        .sell_hatchling => |r| {
            _ = try construction.takeReady(s, r.species, null);
            event.kind = .sold;
            event.value = @intCast(payment.?.amount);
            event.detail = s.catalog.?.data().speciesById(r.species).?.id;
        },
        .wildlife => |req| try @import("../wildlife/wildlife.zig").apply(s, req, record.id, &event),
        .adviser => |req| {
            event.kind = .adviser;
            event.detail = try @import("../advisers/advisers.zig").apply(s, req, record.id);
        },
        .owner => |req| {
            try @import("../player/owner.zig").apply(s, req, record.id, &event);
        },
        .story => |req| {
            event.kind = .story;
            event.detail = try @import("../missions/story.zig").apply(s, req, record.id);
        },
        .survival => |req| {
            try @import("../survival/survival.zig").apply(s, req, record.id, &event);
        },
        .scenario => |req| {
            try @import("../missions/scenario.zig").apply(s, req, record.id, &event);
        },
        .animal => |req| {
            try @import("../player/played_animal.zig").apply(s, req);
            event.kind = .owner;
            event.detail = @tagName(req);
            if (req == .take) event.subject = switch (req.take) {
                .dinosaur => |h| h,
                .stock, .egg => null,
            };
        },
        .marketing => |req| {
            event.kind = .marketing;
            event.detail = try @import("../economy/marketing.zig").apply(s, req, record.id);
        },
        .staff => |req| {
            try @import("../staff/operations.zig").employ(s, req);
            event.kind = .staff_changed;
            event.detail = @tagName(req.role);
            event.value = req.count;
        },
        .contract => |id| {
            event.kind = .contracted;
            event.value = try @import("../staff/operations.zig").contract(s, id, record.id);
        },
        .dispatch => |req| {
            event.value = try @import("../staff/operations.zig").request(s, req);
            event.kind = .requested;
            event.detail = @tagName(req.task);
            event.subject = req.subject;
        },
        .open => |yes| {
            try construction.setOpen(s, yes);
            event.kind = if (yes) .park_opened else .park_closed;
        },
        .price_study => |id| {
            event.kind = .price_study_started;
            event.detail = try @import("../economy/price_study.zig").request(s, id);
        },
        .price => |change| {
            const e = &s.economy.?;
            try e.prices.apply(s.catalog.?.data(), change, e.day);
            event.kind = .price_changed;
            // Concessions are reported as the new whole-dollar ticket.
            if (std.mem.eql(u8, change.key, "child")) {
                event.detail = "child";
                event.value = e.prices.ticket(.child);
            } else if (std.mem.eql(u8, change.key, "senior")) {
                event.detail = "senior";
                event.value = e.prices.ticket(.senior);
            } else {
                event.detail = if (std.mem.eql(u8, change.key, "entrance")) "entrance" else "service";
                event.value = @intFromFloat(change.value);
            }
        },
        .grant => |amount| {
            event.kind = .granted;
            event.value = amount;
        },
        .borrow, .repay => |amount| {
            event.kind = if (action == .borrow) .borrowed else .repaid;
            event.value = amount;
        },
        .marker => |value| {
            event.kind = .marker;
            event.value = value;
        },
    }
    s.events.emit(.{ .tick = s.time.tick, .kind = .applied, .id = record.id, .detail = @tagName(action) });
    s.events.emit(event);
    landscape.pay(s, record.id);
    if (payment) |line| s.economy.?.record(line, &s.events, s.time.tick, record.id);
}

/// The dinosaur a death notice points at, while its row is still in use.
fn deadDinosaur(s: *const Simulation, row: u64) ?entities.Handle {
    if (row == 0) return null;
    const pop = if (s.population) |*p| p else return null;
    return pop.registry.handle(.dinosaur, @intCast(row - 1));
}

/// Counters for a single completed step, emitted in a fixed order. The
/// cumulative profiling counters are never an input to the simulation.
pub fn activity(s: *Simulation, walks: u64, stats: @import("../dinosaurs/behavior.zig").Stats) void {
    const tick = s.time.tick;
    if (walks != 0) s.events.emit(.{ .tick = tick, .kind = .guest_routes, .value = @intCast(walks) });
    inline for (
        .{ "meals", "meat_meals", "hunts", "kills", "releases", "drinks", "rests", "blocked", "deaths" },
        .{ .meal, .meat_meal, .hunt, .kill, .release, .drink, .rest, .blocked, .death },
    ) |field, kind| {
        const count = @field(stats, field);
        if (count != 0) s.events.emit(.{
            .tick = tick,
            .kind = kind,
            .value = @intCast(count),
            .subject = if (kind == .death) deadDinosaur(s, stats.last_dead) else null,
            .history_only = kind == .death and s.isReserve(),
        });
    }
    const length = if (s.catalog) |*catalog| catalog.data().settings.day_length else 480.0;
    const day_ticks: u64 = @intFromFloat(length * @import("../../integration/clock.zig").HZ);
    if (tick % day_ticks == 0) s.events.emit(.{ .tick = tick, .kind = .day, .value = @intCast(1 + tick / day_ticks) });
}

test {
    _ = @import("command_test.zig");
    _ = @import("../player/played_animal.zig");
}
