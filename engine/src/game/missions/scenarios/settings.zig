//! Optional changes to a built-in challenge. Runtime rows contain only
//! validated values. Initial construction steps live in the design file.
const std = @import("std");
const list = @import("list.zig");
const check = @import("criteria.zig");
const Json = std.json.Value;
const Text = []const u8;
const Id = list.Id;
const mission = @import("expedition.zig");

pub const Storms = struct {
    count: u8 = 0,
    rows: [16]list.Storm = @splat(.{ .day = 1, .pct = 0, .intensity = 0, .seconds = 1 }),

    pub fn items(self: *const Storms) []const list.Storm {
        return self.rows[0..self.count];
    }

    pub fn parse(v: Json) !Storms {
        var result = Storms{};
        for (try check.array(v)) |storm| {
            const f = try check.array(storm);
            if (f.len != 4 or result.count == result.rows.len) return error.InvalidStorm;
            const fraction = try check.number(f[1]);
            const intensity = try check.number(f[2]);
            if (fraction < 0 or fraction > 1 or intensity <= 0 or intensity > 1) return error.InvalidStorm;
            result.rows[result.count] = .{
                .day = try check.integer(u8, f[0]),
                .pct = @intFromFloat(@round(fraction * 100)),
                .fraction = fraction,
                .intensity = @floatCast(intensity),
                .seconds = try check.integer(u16, f[3]),
            };
            result.count += 1;
        }
        try result.validate();
        return result;
    }

    fn validate(self: *const Storms) !void {
        if (self.count > self.rows.len) return error.InvalidStorm;
        for (self.items()) |r| {
            const f = r.fraction orelse return error.InvalidStorm;
            if (r.day < 1 or r.day > 30 or !(f >= 0 and f <= 1) or
                !(r.intensity > 0 and r.intensity <= 1) or r.seconds == 0) return error.InvalidStorm;
        }
    }
};

// Re-read this small object only on exercise startup and playtest. Keeping
// the catalog keys by name makes the design independent of table ordering.
pub const Opening = struct {
    json: [2048]u8 = @splat(0),

    pub fn read(self: *const Opening, a: std.mem.Allocator) !Json {
        const node = try std.json.parseFromSliceLeaky(Json, a, std.mem.sliceTo(&self.json, 0), .{});
        try validate(node);
        return node;
    }

    pub fn parse(v: Json) !Opening {
        try validate(v);
        var result = Opening{};
        var out = std.Io.Writer.fixed(&result.json);
        std.json.Stringify.value(v, .{}, &out) catch return error.ScenarioTextTooLong;
        return result;
    }

    fn validate(v: Json) !void {
        if (v != .object) return error.InvalidOpening;
        var it = v.object.iterator();
        while (it.next()) |item| {
            const id = item.key_ptr.*;
            const field = item.value_ptr.*;
            if (std.mem.eql(u8, id, "unlock")) {
                for (try check.array(field)) |tech| {
                    if (!@import("../../../../data/research.zig").validId(try check.text(tech))) return error.UnknownResearch;
                }
            } else if (std.mem.eql(u8, id, "genome")) {
                if (field != .object) return error.InvalidGenome;
                var species = field.object.iterator();
                while (species.next()) |row| {
                    if (check.Species.of(row.key_ptr.*) == .other) return error.UnknownSpecies;
                    const fraction = try check.number(row.value_ptr.*);
                    if (fraction < 0 or fraction > 1) return error.InvalidGenome;
                }
            } else if (std.mem.eql(u8, id, "prices")) {
                if (field != .object) return error.InvalidPrice;
                var prices = field.object.iterator();
                while (prices.next()) |row| {
                    const amount = try check.number(row.value_ptr.*);
                    if (amount < 0 or amount > 1000000) return error.InvalidPrice;
                    const set = @import("../../economy/prices.zig").Set{ .key = row.key_ptr.*, .value = amount };
                    try set.validate();
                }
            } else return error.UnknownOpeningField;
        }
    }
};

pub const Extras = struct {
    cells: ?u16 = null,
    seed: ?u64 = null,
    guests: ?u16 = null,
    opening: ?Opening = null,
    win: ?check.Conditions = null,
    lose: ?check.Conditions = null,
    storms: ?Storms = null,
    hold: ?u16 = null,
    options: ?mission.Options = null,
    herd: ?mission.Herd = null,

    pub fn validate(self: *const Extras, id: Id) !void {
        if (self.cells) |n| switch (n) {
            128, 192, 256, 384 => {},
            else => return error.UnsupportedIslandSize,
        };
        if (self.options) |*cfg| try cfg.validate(id, self.cells orelse id.definition().size);
        if (self.herd) |*groups| {
            if (id != .rex and id != .pig and id != .cull) return error.InvalidScenario;
            try groups.validate();
        }
        if (self.guests) |n| if (n > 1500) return error.TooManyGuests;
        if (self.hold) |n| if (n > 3600) return error.InvalidHold;
        if (self.win) |*v| try v.validate(false);
        if (self.lose) |*v| try v.validate(true);
        if (self.storms) |*v| try v.validate();
        if (id.mission() and (self.win != null or self.lose != null or self.hold != null or self.guests != null or
            self.storms != null or self.opening != null)) return error.InvalidScenario;
    }

    pub fn apply(self: *const Extras, def: *list.Definition) void {
        if (self.cells) |n| def.size = n;
        if (self.seed) |seed| def.seed = seed;
        if (self.guests) |n| def.guests = n;
        if (self.hold) |seconds| def.hold = seconds;
        if (self.storms) |*v| def.storms = v.items();
        if (self.win) |*v| def.riders = v.riders();
    }
};
