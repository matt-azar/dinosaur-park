//! Buildings from Game.BUILDINGS. The primary service sets the ticket price.
//! A building may offer extra services even without a primary one.
const std = @import("std");
const validId = @import("research.zig").validId;

pub const Kind = enum {
    attraction,
    /// Removed from the game on 2026-12-21 (Matt). Kept so older saves,
    /// whose catalogs still list billboards, load. They have no effect,
    /// can't be built and can be demolished.
    billboard,
    bus_depot,
    bus_stop,
    cleaning,
    clinic,
    decor,
    dome,
    dome_entrance,
    entrance,
    feeder,
    guest_services,
    hatchery,
    helipad,
    hq,
    hut,
    lab,
    landscaping,
    lodge,
    lookout,
    maintenance,
    play,
    ranger,
    rd,
    resort,
    rest,
    ruin,
    security,
    shelter,
    shop,
    tour,
    tower,
    viewing,
};
pub const Diet = enum { herbivore, carnivore };
pub const Service = enum { hunger, thirst, meal, bladder, souvenir, rest, first_aid, play, museum, room, view, tour, shelter };
pub const Scenery = enum { garden, sculpture, gazebo };
pub const Play = enum { dig_pit, playground };
pub const View = struct { range: f32, bonus: f32, height: f32, time: f32 };
pub const Balloon = struct { parties: u16, altitude: f32 };
pub const Taste = struct { family: f32 = 0, nature: f32 = 0, learner: f32 = 0, thrill: f32 = 0 };

fn bounded(value: f32, lower: f32, upper: f32) bool {
    return value >= lower and value <= upper;
}

fn label(value: []const u8, limit: usize) bool {
    if (value.len > limit or std.mem.trim(u8, value, " ").len == 0 or !std.unicode.utf8ValidateSlice(value)) return false;
    for (value) |c| if (std.ascii.isControl(c)) return false;
    return true;
}

pub const Item = struct {
    id: []const u8,
    name: []const u8,
    price: u32,
    /// What one sale costs the shop at the fair price: stock and the
    /// extra till time. Charged per item sold, whatever the player charges.
    cost: f32 = 0,
    age: [3]f32,
    tourist: f32 = 0,
    taste: Taste = .{},

    fn valid(self: Item) bool {
        if (!validId(self.id) or !label(self.name, 128) or self.price == 0 or self.price > 1_000_000 or !bounded(self.cost, 0, 1_000_000)) return false;
        for (self.age) |weight| if (!bounded(weight, 0, 100)) return false;
        inline for (@typeInfo(Taste).@"struct".field_names) |f| if (!bounded(@field(self.taste, f), 0, 100)) return false;
        return bounded(self.tourist, 0, 100);
    }
};

pub const Garage = struct {
    // Vehicle centers, door line and room limits in meters in the model's space.
    bays: []const [2]f32,
    door: f32,
    width: f32,
    vehicle: f32,
    length: f32,
    inside: [4]f32,
    kit: enum { ranger, workshop },

    fn valid(self: Garage, kind: Kind) bool {
        if (kind != (switch (self.kit) {
            .ranger => Kind.ranger,
            .workshop => Kind.maintenance,
        })) return false;
        if (self.bays.len == 0 or self.bays.len > 32 or !bounded(self.vehicle, 0.1, self.width) or
            !bounded(self.length, 0.1, 256)) return false;
        const left, const right, const back, const front = self.inside;
        if (!(left >= -256 and left < right and right <= 256 and back >= -256 and back < front and
            front <= self.door and self.door <= 256)) return false;
        for (self.bays, 0..) |bay, i| {
            if (!bounded(bay[0], left + self.width / 2, right - self.width / 2) or
                !bounded(bay[1], back + self.length / 2, front - self.length / 2)) return false;
            for (self.bays[0..i]) |other| if (@abs(other[0] - bay[0]) < self.width) return false;
        }
        return true;
    }
};

pub const Building = struct {
    id: []const u8,
    name: []const u8,
    desc: []const u8,
    kind: Kind,
    size: [2]u16,
    color: [3]f32,
    cost: u32 = 0,
    /// The fixed part of running a building for a day, open or idle.
    upkeep: u32 = 0,
    salaries: u32 = 0,
    price: u32 = 0,
    meal_price: u32 = 0,
    /// The cost that scales with trade, in dollars with cents: per
    /// customer of the main service, per room night at a resort, per
    /// animal a livestock feeder releases. Items carry their own cost.
    unit_cost: f32 = 0,
    meal_cost: f32 = 0,
    serves: ?Service = null,
    also: []const Service = &.{},
    items: []const Item = &.{},
    diet: ?Diet = null,
    scenery: ?Scenery = null,
    play: ?Play = null,
    view: ?View = null,
    balloon: ?Balloon = null,
    garage: ?Garage = null,
    rooms: u16 = 0,
    beds: u16 = 0,
    hidden: bool = false,
    unique: bool = false,
    any_side: bool = false,
    tend: bool = false,
    walks: bool = false,

    pub fn supports(self: *const Building, service: Service) bool {
        // Visitor can wait out rain in a resort lobby without a booking.
        if (service == .shelter) return self.kind == .shelter or self.kind == .resort;
        return self.serves == service or std.mem.findScalar(Service, self.also, service) != null;
    }

    fn validService(self: *const Building) bool {
        return switch (self.kind) {
            .shop => switch (self.serves orelse return false) {
                .hunger, .thirst, .meal, .souvenir, .bladder => true,
                else => false,
            },
            .attraction => self.serves == .museum or self.serves == .view,
            .rest => self.serves == .rest,
            .resort => self.serves == .room,
            .play => self.serves == .play,
            .tour => self.serves == .tour,
            .clinic => self.serves == .first_aid,
            .tower, .dome_entrance => self.serves == .view,
            else => self.serves == null,
        };
    }

    /// The bays use model meters while the building footprint uses map cells.
    pub fn validateCell(self: *const Building, cell: f64) !void {
        const g = self.garage orelse return;
        const x = @as(f64, @floatFromInt(self.size[0])) * cell / 2;
        const z = @as(f64, @floatFromInt(self.size[1])) * cell / 2;
        if (!(g.inside[0] >= -x and g.inside[1] <= x and g.inside[2] >= -z and g.door <= z))
            return error.InvalidGarage;
    }

    pub fn validate(self: *const Building) !void {
        if (!label(self.name, 128) or !label(self.desc, 4096)) return error.InvalidBuilding;
        for (self.size) |n| if (n == 0 or n > 128) return error.InvalidBuilding;
        for (self.color) |v| if (!bounded(v, 0, 1)) return error.InvalidBuilding;
        if (@max(self.cost, self.upkeep, self.salaries) > 100_000_000 or
            @max(self.price, self.meal_price) > 1_000_000 or
            !bounded(self.unit_cost, 0, 1_000_000) or !bounded(self.meal_cost, 0, 1_000_000)) return error.InvalidBuildingPrice;
        if (self.meal_cost > 0 and self.meal_price == 0) return error.InvalidBuildingPrice;

        if (!self.validService() or (self.price > 0 and self.serves == null)) return error.InvalidBuildingService;
        for (self.also, 0..) |service, i| {
            if (self.serves == service or std.mem.findScalar(Service, self.also[0..i], service) != null)
                return error.DuplicateBuildingService;
            switch (service) {
                .bladder, .rest, .meal => {},
                else => return error.InvalidBuildingService,
            }
        }
        if (self.meal_price > 0 and std.mem.findScalar(Service, self.also, .meal) == null)
            return error.InvalidBuildingPrice;
        if ((self.kind == .feeder) != (self.diet != null) or (self.kind == .play) != (self.play != null) or
            (self.kind == .lodge) != (self.beds != 0) or (self.kind == .resort) != (self.rooms != 0))
            return error.InvalidBuilding;
        if (self.tend and self.scenery == null) return error.InvalidBuilding;
        // Building.is_walk uses a fixed nine-cell square with a loop and four arms.
        if (self.walks and (self.scenery != .garden or self.size[0] != 9 or self.size[1] != 9))
            return error.InvalidBuilding;

        if ((self.serves == .view) != (self.view != null)) return error.InvalidBuildingView;
        if (self.view) |v| {
            if (!bounded(v.range, 0.01, 4096) or !bounded(v.bonus, 0, 100) or
                !bounded(v.height, 0, 256) or !bounded(v.time, 0.01, 86400)) return error.InvalidBuildingView;
        }
        if (self.balloon) |b| {
            if (self.kind != .attraction or self.view == null or b.parties == 0 or
                !bounded(b.altitude, 0.01, 256)) return error.InvalidBalloon;
        }
        if (self.garage) |g| {
            if (!g.valid(self.kind)) return error.InvalidGarage;
        }

        if ((self.serves == .souvenir) != (self.items.len != 0) or self.items.len > 256)
            return error.InvalidBuildingInventory;
        for (self.items, 0..) |item, i| {
            if (!item.valid()) return error.InvalidBuildingInventory;
            for (self.items[0..i]) |other| {
                if (std.mem.eql(u8, other.id, item.id)) return error.DuplicateBuildingItem;
            }
        }
    }
};

const t = std.testing;

test "game building rows validate with both primary and additional services" {
    const data = try std.json.parseFromSlice(struct { buildings: []const Building, settings: struct { cell: f64 } }, t.allocator, @embedFile("game.json"), .{ .ignore_unknown_fields = true });
    defer data.deinit();
    var walks = false;
    var lodging = false;
    var shop = false;
    var garages: usize = 0;
    for (data.value.buildings) |*b| {
        try b.validate();
        try b.validateCell(data.value.settings.cell);
        if (b.walks) walks = b.serves == null and b.supports(.rest);
        if (b.kind == .resort) lodging = b.supports(.meal) and b.supports(.room) and !b.supports(.view);
        if (b.serves == .souvenir) shop = b.items.len == 6;
        if (b.garage != null) garages += 1;
    }
    try t.expect(walks and lodging and shop and garages == 2);
}

fn example(kind: Kind) Building {
    return .{ .id = "venue", .name = "Venue", .desc = "At the beach.", .kind = kind, .size = .{ 5, 3 }, .color = .{ 0, 0.5, 1 } };
}

test "building bounds and service correlations" {
    var b = example(.feeder);
    try t.expectError(error.InvalidBuilding, b.validate());
    b.diet = .herbivore;
    try b.validate();
    b.size[0] = 0;
    try t.expectError(error.InvalidBuilding, b.validate());
    b = example(.rest);
    b.serves = .rest;
    b.also = &.{.rest};
    try t.expectError(error.DuplicateBuildingService, b.validate());
    b.also = &.{ .bladder, .bladder };
    try t.expectError(error.DuplicateBuildingService, b.validate());
    b.also = &.{};
    b.price = std.math.maxInt(u32);
    try t.expectError(error.InvalidBuildingPrice, b.validate());
    b.price = 0;
    b.color[2] = std.math.nan(f32);
    try t.expectError(error.InvalidBuilding, b.validate());
}

test "souvenir shop needs unique, valid stock" {
    var b = example(.shop);
    b.serves = .souvenir;
    try t.expectError(error.InvalidBuildingInventory, b.validate());
    const item: Item = .{ .id = "pin", .name = "Pin", .price = 8, .age = .{ 1, 0, 1 } };
    var items = [_]Item{ item, item };
    b.items = &items;
    try t.expectError(error.DuplicateBuildingItem, b.validate());
    items[1].id = "plush";
    try b.validate();
    items[0].taste.family = -0.1;
    try t.expectError(error.InvalidBuildingInventory, b.validate());
}

test "invalid views, balloons and overlapping garage bays" {
    var b = example(.attraction);
    b.serves = .view;
    try t.expectError(error.InvalidBuildingView, b.validate());
    b.view = .{ .range = 95, .bonus = 2, .height = 28, .time = 55 };
    b.balloon = .{ .parties = 0, .altitude = 28 };
    try t.expectError(error.InvalidBalloon, b.validate());
    b.balloon.?.parties = 3;
    try b.validate();
    b.view.?.time = std.math.inf(f32);
    try t.expectError(error.InvalidBuildingView, b.validate());
    b = example(.maintenance);
    b.garage = .{ .bays = &.{ .{ -2, 0 }, .{ 2, 0 } }, .door = 3, .width = 2, .vehicle = 1.5, .length = 4, .inside = .{ -4, 4, -2, 2 }, .kit = .workshop };
    try b.validate();
    try b.validateCell(2);
    try t.expectError(error.InvalidGarage, b.validateCell(1));
    b.garage.?.bays = &.{ .{ 0, 0 }, .{ 1.5, 0 } };
    try t.expectError(error.InvalidGarage, b.validate());
}
