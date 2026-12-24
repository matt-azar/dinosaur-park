//! The authoring surface is deliberately data only. Every number is applied
//! by an existing mission rule. Descriptions never execute code.
//! Fixed buffers keep the current mission self-contained in ordinary saves.
const std = @import("std");
const List = @import("list.zig");
const Id = List.Id;
const Text = []const u8;
const fmt = std.fmt.bufPrint;
pub const Field = enum { title, goal, brief };
pub const Rule = enum {
    deadline,
    survive,
    radius,
    pickup,

    pub fn label(r: Rule) Text {
        return switch (r) {
            .deadline => "Time limit (seconds)",
            .survive => "Survive (seconds)",
            .radius => "Reach flag within (m)",
            .pickup => "Ranger wait (seconds)",
        };
    }

    pub fn range(r: Rule) struct { min: u32 = 0, max: u32, step: u32 = 1 } {
        return switch (r) {
            .deadline, .survive => .{ .max = 86400, .step = 30 },
            .radius => .{ .min = 1, .max = 50 },
            .pickup => .{ .max = 240, .step = 5 },
        };
    }

    pub fn fields(id: Id) []const Rule {
        return switch (id) {
            .summit, .ridge => &.{ .deadline, .radius },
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
    deadline: u32 = 0,
    survive: u32 = 0,
    radius: u32 = 0,
    pickup: u32 = 0,

    pub fn init(id: Id) Rules {
        var r = Rules{};
        if (id == .summit) r.radius = 4;
        // A marker counts within this many meters of its pole, in the air.
        if (id == .ridge) r.radius = 20;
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

    // Generate text on request, keeping an author's own wording intact.
    pub fn goal(r: *const Rules, id: Id, buf: []u8) !Text {
        switch (id) {
            .pig => if (r.survive != 0) return fmt(buf, "Survive {d} seconds as a feral hog.", .{r.survive}),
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

    pub fn summary(self: *const Spec, id: Id, buf: []u8) !Text {
        const r = self.rules;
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
        // Designs from before 2026-12-24 call the feral hog a feral pig.
        var stored: [200]u8 = undefined;
        const old = self.text(.goal);
        const goal = stored[0..old.len];
        _ = std.mem.replace(u8, old, "feral pig.", "feral hog.", goal);
        return std.mem.eql(u8, goal, id.definition().goal) or
            std.mem.eql(u8, goal, self.summary(id, &buf) catch return false);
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
        self.extra.apply(&result);
        return result;
    }
};

test "a mission saved as a feral pig's still rewrites its own goal" {
    var spec = Spec.init(.pig);
    try assign(&spec.goal, "Survive one full day as a feral pig.");
    try std.testing.expect(spec.autoGoal(.pig));
    spec.rules.survive = 90;
    try assign(&spec.goal, "Survive 90 seconds as a feral pig.");
    try std.testing.expect(spec.autoGoal(.pig));
    try assign(&spec.goal, "Outlast my feral pig.");
    try std.testing.expect(!spec.autoGoal(.pig));
}

test "custom definitions preserve the shipping defaults and validate only relevant controls" {
    const t = std.testing;
    for (List.all) |def| {
        var spec = Spec.init(def.id);
        try spec.validate(def.id);
        const custom = spec.definition(def.id);
        try t.expectEqualStrings(def.title, custom.title);
        try t.expectEqualStrings(def.brief, custom.brief);
        try t.expectEqual(def.size, custom.size);
        var buf: [200]u8 = undefined;
        try t.expect((try spec.rules.goal(def.id, &buf)).len > 0);
        for (Rule.fields(def.id)) |r| try t.expectError(error.InvalidScenarioRule, spec.rules.set(def.id, r, r.range().max + 1));
    }
    var example = Spec.init(.summit);
    try t.expectError(error.InvalidScenarioRule, example.rules.set(.summit, .survive, 30));
    try example.rules.set(.summit, .radius, 12);
    try assign(&example.title, "A wider flag");
    try t.expectEqual(12, example.rules.radius);
    try t.expectEqual(4, Rules.init(.summit).radius);
    try assign(&example.title, " ");
    try t.expectError(error.ScenarioTextRequired, example.validate(.summit));
}
