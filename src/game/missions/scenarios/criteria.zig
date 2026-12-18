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
};

const Rule = struct {
    args: enum { none, amount, species, rating },
    side: enum { win, loss },
};
const rules = std.enums.EnumArray(Check, Rule).init(.{
    .profit = .{ .args = .amount, .side = .win },
    .money = .{ .args = .amount, .side = .win },
    .rating = .{ .args = .rating, .side = .win },
    .contained = .{ .args = .none, .side = .win },
    .fences_whole = .{ .args = .none, .side = .win },
    .bus_riders = .{ .args = .amount, .side = .win },
    .day = .{ .args = .amount, .side = .win },
    .secure = .{ .args = .species, .side = .win },
    .debt = .{ .args = .amount, .side = .loss },
    .deaths = .{ .args = .amount, .side = .loss },
    .loose_time = .{ .args = .amount, .side = .loss },
    .species_loose = .{ .args = .species, .side = .loss },
});

pub const Condition = struct {
    kind: Check = .contained,
    amount: i32 = 0,
    stars: f64 = 0,
    species: Species = .other,

    fn validate(c: Condition, loss: bool) !void {
        if ((rules.get(c.kind).side == .loss) != loss) return error.InvalidConditionList;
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
        switch (rules.get(kind).args) {
            .none => if (values.len != 1) return error.InvalidCondition,
            .species => {
                if (values.len != 2) return error.InvalidCondition;
                result.species = try animal(values[1]);
            },
            .rating => {
                if (values.len != 3) return error.InvalidCondition;
                result.stars = try number(values[1]);
                result.amount = try integer(i32, values[2]);
            },
            .amount => {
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
        switch (rules.get(c.kind).args) {
            .species => try js.write(@tagName(c.species)),
            .none => {},
            .rating => {
                try js.write(c.stars);
                try js.write(c.amount);
            },
            .amount => try js.write(c.amount),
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

test "scenario conditions round trip every argument shape and reject the wrong list or arity" {
    const t = std.testing;
    const win = "[[\"profit\",-3],[\"money\",9],[\"rating\",3.5,4],[\"contained\"],[\"fences_whole\"],[\"bus_riders\",2],[\"day\",5],[\"secure\",\"tyrannosaurus\"]]";
    const loss = "[[\"debt\",2],[\"deaths\",3],[\"loose_time\",4],[\"species_loose\",\"tyrannosaurus\"]]";
    var seen: std.EnumSet(Check) = .empty;
    for ([_]Text{ win, loss }, [_]bool{ false, true }) |bytes, losing| {
        const parsed = try std.json.parseFromSlice(Json, t.allocator, bytes, .{});
        defer parsed.deinit();
        for (try array(parsed.value)) |row| {
            const condition = try Condition.parse(row, losing);
            seen.insert(condition.kind);
            const written = try std.json.Stringify.valueAlloc(t.allocator, condition, .{});
            defer t.allocator.free(written);
            const copy = try std.json.parseFromSlice(Json, t.allocator, written, .{});
            defer copy.deinit();
            try t.expectEqualDeep(condition, try Condition.parse(copy.value, losing));
            try t.expectError(error.InvalidConditionList, Condition.parse(row, !losing));
            var truncated = row;
            truncated.array.items.len -= 1;
            try t.expectError(error.InvalidCondition, Condition.parse(truncated, losing));
        }
    }
    try t.expectEqual(std.enums.values(Check).len, seen.count());
    const bad = try std.json.parseFromSlice(Json, t.allocator, "[[\"secure\",\"unknown\"],[\"contained\",1]]", .{});
    defer bad.deinit();
    try t.expectError(error.UnknownSpecies, Condition.parse(bad.value.array.items[0], false));
    try t.expectError(error.InvalidCondition, Condition.parse(bad.value.array.items[1], false));
}
