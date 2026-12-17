//! Objectives from Exercises._check. A saved scenario owns the validated
//! values and never needs the editor document again to evaluate a goal.
const std = @import("std");
const Id = @import("list.zig").Id;
const Definition = @import("list.zig").Definition;
pub const Species = @import("../../dinosaurs/ecology.zig").SpeciesId;
const Json = std.json.Value;
const Text = []const u8;

pub const Check = enum {
    profit,
    money,
    rating,
    contained,
    fences_whole,
    bus_riders,
    day,
    secure,
    debt,
    deaths,
    loose_time,
    species_loose,

    fn loss(self: Check) bool {
        return switch (self) {
            .debt, .deaths, .loose_time, .species_loose => true,
            else => false,
        };
    }
};

pub const Condition = struct {
    kind: Check = .contained,
    amount: i32 = 0,
    stars: f64 = 0,
    species: Species = .other,

    fn validate(c: Condition, loss: bool) !void {
        if (c.kind.loss() != loss) return error.InvalidConditionList;
        const ok = switch (c.kind) {
            .profit, .money => true,
            .rating => c.stars >= 0 and c.stars <= 5 and c.amount >= 1 and c.amount <= 100,
            .contained, .fences_whole => c.amount == 0,
            .bus_riders => c.amount >= 1 and c.amount <= 128,
            .day => c.amount >= 1 and c.amount <= 31,
            .secure, .species_loose => c.species != .other,
            .debt => c.amount >= 0,
            .deaths, .loose_time => c.amount > 0,
        };
        if (!ok) return error.InvalidCondition;
    }

    fn parse(row: Json, loss: bool) !Condition {
        const values = try array(row);
        if (values.len == 0) return error.InvalidCondition;
        const kind = std.meta.stringToEnum(Check, try text(values[0])) orelse return error.UnknownCondition;
        var result = Condition{ .kind = kind };
        switch (kind) {
            .contained, .fences_whole => if (values.len != 1) return error.InvalidCondition,
            .secure, .species_loose => {
                if (values.len != 2) return error.InvalidCondition;
                result.species = try animal(values[1]);
            },
            .rating => {
                if (values.len != 3) return error.InvalidCondition;
                result.stars = try number(values[1]);
                result.amount = try integer(i32, values[2]);
            },
            else => {
                if (values.len != 2) return error.InvalidCondition;
                result.amount = try integer(i32, values[1]);
            },
        }
        try result.validate(loss);
        return result;
    }

    pub fn jsonStringify(c: Condition, js: anytype) !void {
        try js.beginArray();
        try js.write(@tagName(c.kind));
        switch (c.kind) {
            .secure, .species_loose => try js.write(@tagName(c.species)),
            .contained, .fences_whole => {},
            .rating => {
                try js.write(c.stars);
                try js.write(c.amount);
            },
            else => try js.write(c.amount),
        }
        try js.endArray();
    }
};

pub const Conditions = struct {
    rows: [16]Condition = @splat(.{}),
    count: u8 = 0,

    pub fn items(self: *const Conditions) []const Condition {
        return self.rows[0..self.count];
    }

    fn add(self: *Conditions, c: Condition) void {
        self.rows[self.count] = c;
        self.count += 1;
    }

    pub fn parse(value: Json, loss: bool) !Conditions {
        const rows = try array(value);
        var set = Conditions{};
        if (rows.len > set.rows.len) return error.TooManyConditions;
        for (rows) |row| set.add(try Condition.parse(row, loss));
        try set.validate(loss);
        return set;
    }

    pub fn validate(self: *const Conditions, loss: bool) !void {
        if ((!loss and self.count == 0) or self.count > self.rows.len) return error.InvalidConditionList;
        for (self.items()) |c| try c.validate(loss);
    }

    pub fn riders(self: *const Conditions) u8 {
        var goal: u8 = 0;
        for (self.items()) |c| if (c.kind == .bus_riders) {
            goal = @max(goal, @as(u8, @intCast(c.amount)));
        };
        return goal;
    }

    pub fn defaults(d: Definition, loss: bool) Conditions {
        var set = Conditions{};
        if (!loss) {
            switch (d.id) {
                .turnaround => set.add(.{ .kind = .profit, .amount = @intCast(d.profit) }),
                .breakout => {
                    set.add(.{ .kind = .contained });
                    set.add(.{ .kind = .fences_whole });
                },
                .transit => set.add(.{ .kind = .bus_riders, .amount = d.riders }),
                .storm_season, .five_star => {
                    if (d.id == .storm_season) set.add(.{ .kind = .day, .amount = @as(i32, d.days) + 1 });
                    set.add(.{ .kind = .rating, .amount = d.reviews, .stars = @floatFromInt(d.stars) });
                    if (d.id == .storm_season) set.add(.{ .kind = .contained });
                },
                .apex => set.add(.{ .kind = .secure, .species = .tyrannosaurus }),
                else => {},
            }
        } else {
            if (d.id == .apex) set.add(.{ .kind = .species_loose, .species = .tyrannosaurus });
            if (d.deaths != 0) set.add(.{ .kind = .deaths, .amount = d.deaths });
            if (d.loose != 0) set.add(.{ .kind = .loose_time, .amount = d.loose });
            if (d.debt != 0) set.add(.{ .kind = .debt, .amount = @intCast(d.debt) });
        }
        return set;
    }
};

pub fn array(v: Json) ![]const Json {
    if (v != .array) return error.ExpectedArray;
    return v.array.items;
}
pub fn text(v: Json) !Text {
    if (v != .string) return error.ExpectedString;
    return v.string;
}
pub fn animal(v: Json) !Species {
    const sp = Species.of(try text(v));
    if (sp == .other) return error.UnknownSpecies;
    return sp;
}
pub fn number(v: Json) !f64 {
    const n: f64 = switch (v) {
        .float => v.float,
        .integer => @floatFromInt(v.integer),
        else => return error.ExpectedNumber,
    };
    if (!std.math.isFinite(n)) return error.ExpectedNumber;
    return n;
}
pub fn integer(comptime T: type, v: Json) !T {
    if (v == .integer) return std.math.cast(T, v.integer) orelse error.ExpectedInteger;
    const n = try number(v);
    if (n < @as(f64, @floatFromInt(std.math.minInt(T))) or n > @as(f64, @floatFromInt(std.math.maxInt(T))) or n != @trunc(n)) return error.ExpectedInteger;
    return @intFromFloat(n);
}
pub fn boolean(v: Json) !bool {
    if (v != .bool) return error.ExpectedBoolean;
    return v.bool;
}
