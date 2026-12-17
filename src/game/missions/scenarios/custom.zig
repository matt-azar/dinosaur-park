//! The authoring surface is deliberately data only. Every number is applied
//! by an existing mission or exercise rule. Descriptions never execute code.
//! Fixed buffers keep the current exercise self-contained in ordinary saves.
const std = @import("std");
const List = @import("list.zig");
const Id = List.Id;
const Text = []const u8;
const fmt = std.fmt.bufPrint;
pub const Field = enum { title, goal, brief, lesson };
pub const Rule = enum {
    money,
    fee,
    days,
    profit,
    riders,
    hold,
    stars,
    reviews,
    debt,
    deaths,
    loose,
    deadline,
    survive,
    radius,
    pickup,

    pub fn label(r: Rule) Text {
        return switch (r) {
            .money => "Starting cash ($)",
            .fee => "Entrance ticket ($)",
            .days => "Days to finish",
            .profit => "One day's profit ($)",
            .riders => "Distinct bus riders",
            .hold => "Hold goal (seconds)",
            .stars => "Minimum stars",
            .reviews => "Minimum reviews",
            .debt => "Debt limit ($)",
            .deaths => "Lose on guest death no.",
            .loose => "Loose limit (seconds)",
            .deadline => "Time limit (seconds)",
            .survive => "Survive (seconds)",
            .radius => "Reach flag within (m)",
            .pickup => "Ranger wait (seconds)",
        };
    }

    pub fn range(r: Rule) struct { min: u32 = 0, max: u32, step: u32 = 1 } {
        return switch (r) {
            .money, .debt => .{ .max = 10_000_000, .step = 1000 },
            .fee => .{ .max = 1000, .step = 5 },
            .days => .{ .min = 1, .max = 30 },
            .profit => .{ .min = 1, .max = 10_000_000, .step = 500 },
            .riders => .{ .min = 1, .max = 128, .step = 5 },
            .hold, .loose => .{ .max = 3600, .step = 5 },
            .stars => .{ .min = 1, .max = 5 },
            .reviews => .{ .min = 1, .max = 100, .step = 5 },
            .deaths => .{ .max = 255 },
            .deadline, .survive => .{ .max = 86400, .step = 30 },
            .radius => .{ .min = 1, .max = 50 },
            .pickup => .{ .max = 240, .step = 5 },
        };
    }

    pub fn fields(id: Id) []const Rule {
        return switch (id) {
            .turnaround => &.{ .days, .profit, .money, .fee, .debt, .deaths },
            .transit => &.{ .days, .riders, .money, .fee, .debt, .deaths },
            .breakout, .apex => &.{ .days, .hold, .money, .fee, .debt, .deaths, .loose },
            .five_star => &.{ .days, .stars, .reviews, .money, .fee, .debt, .deaths },
            .storm_season => &.{ .days, .stars, .reviews, .money, .fee, .debt, .deaths, .loose },
            .summit => &.{ .deadline, .radius },
            .stray => &.{ .deadline, .pickup },
            .cull, .rex => &.{.deadline},
            .pig => &.{.survive},
            .none => &.{},
        };
    }

    pub fn applies(r: Rule, id: Id) bool {
        return std.mem.findScalar(Rule, fields(id), r) != null;
    }
};

pub const Rules = struct {
    money: u32 = 0,
    fee: u32 = 0,
    days: u32 = 0,
    profit: u32 = 0,
    riders: u32 = 0,
    hold: u32 = 0,
    stars: u32 = 0,
    reviews: u32 = 0,
    debt: u32 = 0,
    deaths: u32 = 0,
    loose: u32 = 0,
    deadline: u32 = 0,
    survive: u32 = 0,
    radius: u32 = 0,
    pickup: u32 = 0,

    const common = .{ "money", "fee", "days", "profit", "riders", "hold", "stars", "reviews", "debt", "deaths", "loose" };

    pub fn init(id: Id) Rules {
        var r = Rules{};
        const d = id.definition();
        inline for (common) |key| @field(r, key) = @intCast(@field(d, key));
        if (id == .summit) r.radius = 4;
        if (id == .stray) r.pickup = 120;
        return r;
    }

    pub fn get(self: *const Rules, r: Rule) u32 {
        return switch (r) {
            inline else => |key| @field(self, @tagName(key)),
        };
    }

    pub fn set(self: *Rules, id: Id, r: Rule, value: u32) !void {
        if (!r.applies(id) or value < r.range().min or value > r.range().max) return error.InvalidScenarioRule;
        switch (r) {
            inline else => |key| @field(self, @tagName(key)) = value,
        }
    }

    pub fn validate(self: *const Rules, id: Id) !void {
        for (std.enums.values(Rule)) |key| {
            const val = self.get(key);
            if (key.applies(id)) {
                if (val < key.range().min or val > key.range().max) return error.InvalidScenarioRule;
            } else if (val != 0) return error.InvalidScenarioRule;
        }
        if (id == .stray and self.deadline != 0 and self.deadline <= self.pickup + 6) return error.ImpossibleDeadline;
    }

    fn apply(r: *const Rules, def: *List.Definition) void {
        inline for (common) |key| @field(def, key) = @intCast(@field(r, key));
    }

    // Generate text on request, keeping an author's own wording intact.
    pub fn goal(r: *const Rules, id: Id, buf: []u8) !Text {
        switch (id) {
            .turnaround => return fmt(buf, "Earn ${d} in one day by the end of day {d}.", .{ r.profit, r.days }),
            .breakout => return fmt(buf, "Keep all dinosaurs behind a whole fence for {d} seconds by the end of day {d}.", .{ r.hold, r.days }),
            .apex => return fmt(buf, "Keep a Tyrannosaurus behind high-security fencing with water for {d} seconds by day {d}.", .{ r.hold, r.days }),
            .transit => return fmt(buf, "Get {d} guests to ride a bus by the end of day {d}.", .{ r.riders, r.days }),
            .storm_season => return fmt(buf, "Reach day {d} with {d} stars from at least {d} reviews and no dinosaur loose.", .{ r.days + 1, r.stars, r.reviews }),
            .five_star => return fmt(buf, "Earn {d} stars from at least {d} reviews by the end of day {d}.", .{ r.stars, r.reviews, r.days }),
            .pig => if (r.survive != 0) return fmt(buf, "Survive {d} seconds as a feral pig.", .{r.survive}),
            .summit => return fmt(buf, "Reach the mountaintop within {d} m of the flag without dying.", .{r.radius}),
            .stray => return fmt(buf, "Follow Jessica's collar, dart her and keep her alive until the rangers arrive in {d} {s}.", .{ r.pickup, if (r.pickup == 1) @as(Text, "second") else "seconds" }),
            .none => return error.UnknownScenario,
            else => {},
        }
        return id.definition().goal;
    }
};

pub fn read(bytes: []const u8) Text {
    return std.mem.sliceTo(bytes, 0);
}

pub fn assign(out: []u8, text: Text) !void {
    if (text.len > out.len) return error.ScenarioTextTooLong;
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidScenarioText;
    for (text) |b| if (b < ' ' or b == 127) return error.InvalidScenarioText;
    @memcpy(out[0..text.len], text);
    @memset(out[text.len..], 0);
}

pub const Spec = struct {
    title: [80]u8 = @splat(0),
    goal: [200]u8 = @splat(0),
    brief: [640]u8 = @splat(0),
    lesson: [100]u8 = @splat(0),
    rules: Rules,
    extra: @import("settings.zig").Extras = .{},

    pub fn init(id: Id) Spec {
        const def = id.definition();
        var spec = Spec{ .rules = Rules.init(id) };
        inline for (std.enums.values(Field)) |f| assign(spec.bytes(f), @field(def, @tagName(f))) catch unreachable;
        return spec;
    }

    pub fn bytes(self: *Spec, f: Field) []u8 {
        return switch (f) {
            inline else => |key| &@field(self, @tagName(key)),
        };
    }

    pub fn text(self: *const Spec, f: Field) Text {
        return switch (f) {
            inline else => |key| read(&@field(self, @tagName(key))),
        };
    }

    pub fn overridden(self: *const Spec, key: Rule) bool {
        return switch (key) {
            .profit, .riders, .stars, .reviews => self.extra.win != null,
            .deaths, .debt, .loose => self.extra.lose != null,
            .hold => self.extra.hold != null,
            else => false,
        };
    }

    pub fn summary(self: *const Spec, id: Id, buf: []u8) !Text {
        var r = self.rules;
        if (self.extra.hold) |seconds| r.hold = seconds;
        if (self.extra.win != null or (r.hold != 0 and id != .breakout and id != .apex)) {
            if (r.hold != 0) return fmt(buf, "Meet every objective for {d} seconds by the end of day {d}.", .{ r.hold, r.days });
            return fmt(buf, "Meet every objective by the end of day {d}.", .{r.days});
        }
        if (self.extra.options) |*cfg| {
            if (id == .pig and cfg.livestock == .goat) {
                if (r.survive == 0) return "Survive one full day as a feral goat.";
                return fmt(buf, "Survive {d} seconds as a feral goat.", .{r.survive});
            }
            if (id == .stray) return fmt(buf, "Track {s} by the collar and keep the stray safe until the rangers arrive.", .{cfg.label()});
        }
        return r.goal(id, buf);
    }

    pub fn autoGoal(self: *const Spec, id: Id) bool {
        var buf: [200]u8 = undefined;
        return std.mem.eql(u8, self.text(.goal), id.definition().goal) or
            std.mem.eql(u8, self.text(.goal), self.summary(id, &buf) catch return false);
    }

    pub fn validate(self: *const Spec, id: Id) !void {
        if (id == .none) return error.UnknownScenario;
        try self.rules.validate(id);
        try self.extra.validate(id);
        inline for (std.enums.values(Field)) |f| {
            const value = self.text(f);
            if ((f == .title or f == .goal) and std.mem.trim(u8, value, " ").len == 0) return error.ScenarioTextRequired;
            if (!std.unicode.utf8ValidateSlice(value)) return error.InvalidScenarioText;
            for (value) |b| if (b < ' ' or b == 127) return error.InvalidScenarioText;
            for (@field(self, @tagName(f))[value.len..]) |b| if (b != 0) return error.InvalidScenarioText;
        }
    }

    pub fn definition(self: *const Spec, id: Id) List.Definition {
        var result = id.definition().*;
        inline for (std.enums.values(Field)) |f| @field(result, @tagName(f)) = self.text(f);
        self.rules.apply(&result);
        self.extra.apply(&result);
        return result;
    }
};

test "custom definitions preserve the shipping defaults and validate only relevant controls" {
    const t = std.testing;
    for (List.all) |def| {
        var spec = Spec.init(def.id);
        try spec.validate(def.id);
        const custom = spec.definition(def.id);
        try t.expectEqualStrings(def.title, custom.title);
        try t.expectEqualStrings(def.brief, custom.brief);
        try t.expectEqual(def.money, custom.money);
        var buf: [200]u8 = undefined;
        try t.expect((try spec.rules.goal(def.id, &buf)).len > 0);
        for (Rule.fields(def.id)) |r| try t.expectError(error.InvalidScenarioRule, spec.rules.set(def.id, r, r.range().max + 1));
    }
    var example = Spec.init(.transit);
    try t.expectError(error.InvalidScenarioRule, example.rules.set(.transit, .stars, 3));
    try example.rules.set(.transit, .riders, 75);
    try assign(&example.title, "A bigger fleet");
    try t.expectEqual(75, example.definition(.transit).riders);
    try t.expectEqual(40, Id.transit.definition().riders);
    try assign(&example.title, " ");
    try t.expectError(error.ScenarioTextRequired, example.validate(.transit));
}
