//! Preview the transaction under the cursor. The quote contains no draft
//! or borrowed map pointers. A click always repeats the actual validation.
const std = @import("std");
const park = @import("park");
const edit = @import("../../world/edit.zig");
const lots = @import("../../game/buildings/building_site.zig");
const construction = @import("../../game/buildings/construction.zig");
const builds = @import("build_tools.zig");
const Selection = @import("../../presentation/edit.zig").Selection;
const Extra = @import("../../presentation/edit.zig").Extra;
const Site = @import("../../game/buildings/building_records.zig").Site;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Text = []const u8;
const print = std.fmt.bufPrint;

const Key = struct {
    version: u64,
    stroke: u32 = 0,
    marked: @import("../../presentation/tree_brush.zig").Mask = .empty,
    paint: u8 = 0,
    period: u64,
    waiting: u64 = 0,
    action: edit.Action,
    extra: Extra,
    route: ?edit.Line,
    round: ?@import("../../world/edit_sculpt.zig").Stroke = null,
    mode: ?builds.Mode = null,
    id: u32 = 0,
    lot: u16 = 0,
    site: Site = .{ .x = 0, .z = 0 },
    door: ?Site = null,
    food_theme: @import("../../game/buildings/venue_design.zig").Style = .juniper,
    cost: u64 = 0,
};

pub const Estimate = struct {
    cost: u64 = 0,
    repairs: u64 = 0,
    refund: bool = false,
    reason: ?anyerror = null,

    pub fn caption(self: Estimate, buffer: []u8) !Text {
        if (self.refund) return print(buffer, "Refund ${d}", .{self.cost});
        if (self.repairs > 0) return print(buffer, "${d} incl. ${d} repairs", .{ self.cost, self.repairs });
        if (self.cost == 0) return "Free";
        return print(buffer, "${d}", .{self.cost});
    }
};

pub const Cache = struct {
    key: ?Key = null,
    last: Estimate = .{},

    pub fn query(self: *Cache, s: *Sim, sel: Selection, tools: ?*const builds.Tools, p: ?builds.Preview) Estimate {
        var k = Key{ .version = s.input.graph_version, .period = s.time.tick / 15, .action = sel.action(), .extra = sel.brush.extra, .route = sel.route, .round = if (p == null) sel.round else null };
        if (sel.plants != null and p == null) {
            k.marked = sel.plants.?.marked;
            k.paint = sel.settings.paint;
            k.stroke = sel.settings.stroke;
        }
        if (sel.removal) |target| switch (target) {
            .building => |b| {
                k.mode = .demolish;
                k.id = b.id;
                k.cost = @import("../../game/economy/economy.zig").refund(s.catalog.?.data(), &s.buildings, b.id);
            },
            .fence => |f| {
                k.extra = .regular;
                k.action = .{ .tool = .remove_fence, .x = @intCast(f.x), .z = @intCast(f.z), .axis = f.axis };
            },
        };
        if (p) |b| {
            k.mode = b.mode;
            k.id = b.id;
            k.lot = if (b.mode == .hatch) @intCast(tools.?.species) else tools.?.choices[tools.?.index];
            k.site = b.site;
            k.door = b.door;
            k.food_theme = b.food_theme;
            k.cost = b.cost;
            if (b.mode == .hatch) {
                // Cash, incubators and the nursery can all change while
                // paused. Check them before reusing a location quote.
                k.period = s.time.tick;
                k.waiting = s.buildings.waiting[k.lot];
                if (k.waiting == 0) {
                    if (tools.?.release_only) return .{ .reason = error.NoHatchlingReady };
                    _ = construction.incubator(s, s.catalog.?.data().species[k.lot].id) catch |err|
                        return .{ .reason = err, .cost = b.cost };
                }
            }
        }
        if (self.key == null or !std.meta.eql(k, self.key.?)) {
            self.last = estimate(s, k, &sel) catch |err| .{ .reason = err, .cost = if (k.mode == .demolish) 0 else k.cost };
            self.key = k;
        }
        var result = self.last;
        const cash = s.economy.?.cash;
        if (!result.refund and result.reason == null and result.cost > 0 and (cash < 0 or @as(u64, @intCast(cash)) < result.cost)) result.reason = error.InsufficientFunds;
        return result;
    }
};

fn estimate(s: *Sim, k: Key, selection: *const Selection) !Estimate {
    if (k.mode) |mode| {
        const data = s.catalog.?.data();
        switch (mode) {
            .hatch => try @import("../../game/dinosaurs/hatch.zig").check(&s.population.?, data, .{ .species = data.species[k.lot].id, .x = k.site.x, .z = k.site.z }),
            .door => {
                var d = try edit.Draft.init(s);
                defer d.deinit();
                try lots.place(&d.grid, data.buildingById("dome_entrance").?, k.site);
            },
            .build => {
                const b = &data.buildings[k.lot];
                _ = try construction.planBuild(s, builds.request(b, k.site, k.id, k.door, k.food_theme), false);
                if (!@import("../../game/vehicles/vehicle_garage.zig").siteClear(&park.world.get().map, b, k.site)) return error.GarageBlocked;
            },
            .move => try construction.planMove(s, .{ .id = k.id, .x = k.site.x, .z = k.site.z, .rotation = k.site.rotation }, false),
            .demolish => try construction.checkRemoval(s, k.id),
        }
        return .{ .cost = k.cost, .refund = mode == .demolish };
    }
    if (selection.plants) |*p| {
        var storage: @import("../../presentation/tree_brush.zig").Batch = undefined;
        const invoice = try edit.quoteBatch(s, try p.actions(k.action.tool, &storage));
        return .{ .cost = invoice.construction };
    }
    if (k.round) |st| return .{ .cost = try st.apply(s, false) };
    const a = k.action;
    switch (k.extra) {
        .bulldoze => return .{},
        .grass => {
            const brush = @import("../../world/edit_turf.zig").Brush{ .x = a.x, .z = a.z, .width = a.width, .depth = a.depth };
            return .{ .cost = try brush.quote(s) };
        },
        else => {},
    }
    if (selection.alreadyPaved(&park.world.get().map)) return error.AlreadyPaved;
    const invoice = try edit.quote(s, a, k.route);
    return .{ .cost = invoice.construction + invoice.repairs, .repairs = invoice.repairs };
}

pub fn reason(err: anyerror, removing: bool) Text {
    if (removing) switch (err) {
        error.HeadquartersRequired => return "A park with an entrance needs its headquarters.",
        error.HatcheryBusy => return "Wait for the eggs to hatch before removing this building.",
        else => {},
    };
    return switch (err) {
        error.NoTreeSites => "No planting sites. Move to clear land or try a new stroke.",
        error.GarageBlocked => "Leave a clear driveway or rotate the garage.",
        error.HatchSiteOccupied => "Occupied. Choose a clear spot or wait for it to move.",
        error.AnimalLimit => "The island has reached its animal limit.",
        error.InvalidEntranceFront => "Face the entrance toward open ground.",
        error.DomeTooFar => "The tunnel must be shorter than 30 tiles.",
        error.InvalidDomePair => "Choose the entrance first, then a viewing dome.",
        error.BuildingNeedsPath => "Rotate the front toward a path or add one.",
        error.BuildingNeedsRoad => "Face a road or build a connecting road first.",
        error.BuildingSiteBlocked => "Choose open land away from paths and other buildings.",
        error.FenceThroughBuilding => "Move the site clear of the fence.",
        error.BuildingSiteTooSteep => "Flatten the slope first.",
        error.InvalidBuildingSite, error.InvalidEditBounds => "Keep the whole site on the island.",
        error.BuildingInUse => "Wait for the occupants or vehicle to leave.",
        error.MoveEntranceInstead => "Move the entrance to keep the park connected.",
        error.TerrainLocked => "Move clear of buildings and crossings.",
        error.WouldFloodInfrastructure => "Choose ground farther from roads or paths.",
        error.AlreadyPaved => "Already built here. Drag to extend the route.",
        error.MissingTransport => "Nothing to change on this route.",
        error.InvalidTransportCell => "Leave open ground for the whole route.",
        error.InvalidBridgeSpan => "Span water with a clear landing on both banks.",
        error.FenceAcrossPath => "Keep the fence clear of paths and roads.",
        error.IslandBorder, error.InvalidFenceBounds => "Stay inside the edge of the island.",
        error.FenceOnBridge => "Move the fence off the crossing.",
        error.MixedFenceKinds => "Use the same fence for the whole gate.",
        error.InvalidGateWidth => "Choose a straight run of fence for this gate.",
        error.GateAlreadyExists => "There is already a gate on this section.",
        error.NoGate, error.NoManualGate => "Choose a gate that can be operated by hand.",
        error.NoFence => "Aim at a fence section.",
        error.OccupiedByResident => "Wait for the animal or person to move.",
        error.NoChange => "Nothing to change here.",
        else => @import("development.zig").reason(err),
    };
}
