//! Data tab and design files use the same typed readers. No borrowed
//! strings from a JSON document survive in the simulation or the form.
const std = @import("std");
const list = @import("../../game/missions/scenarios/list.zig");
const criteria = @import("../../game/missions/scenarios/criteria.zig");
const settings = @import("../../game/missions/scenarios/settings.zig");
const plan = @import("../../game/missions/scenarios/plan.zig");
const expedition = @import("../../game/missions/scenarios/expedition.zig");
const custom = @import("../../game/missions/scenarios/custom.zig");
const Draft = @import("designs.zig").Draft;
const Json = std.json.Value;
const Text = []const u8;
const Id = list.Id;
const Allocator = std.mem.Allocator;
const ConditionSet = criteria.Conditions;

pub const raw_limit = 32768;
pub const file_limit = 128 * 1024;
pub const memory = if (@import("builtin").cpu.arch.isWasm()) std.heap.wasm_allocator else std.heap.page_allocator;

pub const Section = enum {
    island,
    opening,
    layout,
    objectives,
    storms,
    mission,
    herd,

    pub fn listFor(id: Id) []const Section {
        if (id == .summit or id == .stray) return &.{ .island, .mission };
        if (id.mission()) return &.{ .island, .mission, .herd };
        return &.{ .island, .opening, .layout, .objectives, .storms };
    }

    pub fn title(self: Section) Text {
        return switch (self) {
            .island => "Island",
            .opening => "Opening",
            .layout => "Layout",
            .objectives => "Goals",
            .storms => "Storms",
            .mission => "Mission",
            .herd => "Herd",
        };
    }

    pub fn hint(self: Section, id: Id) Text {
        return switch (self) {
            .island => if (id.mission()) "Island width in cells and terrain seed. Use 128, 192, 256, 384 or 768." else "Island width (128, 192, 256, 384 or 768), seed and initial guests.",
            .opening => "Prices in dollars, research IDs or \"all\", genomes from 0 to 1.",
            .layout => "X is relative to the center column. Z is the row number from 0.",
            .objectives => "Meet every win condition for the hold time. Any loss ends play.",
            .storms => "Each storm uses [day, fraction of day, intensity 0 to 1, seconds].",
            .mission => switch (id) {
                .summit => "Use summit or generated terrain. Empty cells choose a start or peak.",
                .stray => "Choose a species, name, collar range, darts (0 to 32) and cells.",
                .pig => "Play as pig or goat. Hunger sets the predators' minimum, 0 to 1.",
                .cull => "Spare rounds (0 to 255) beyond the five loaded. Hunger is 0 to 1.",
                else => "Set the animal species and start cell. Use [] for the landing.",
            },
            .herd => "Use species IDs and counts up to 1,500 total. Leave room to space them.",
        };
    }

    pub fn changed(self: Section, d: *const Draft) bool {
        const v = &d.spec.extra;
        return switch (self) {
            .island => v.cells != null or v.seed != null or v.guests != null,
            .opening => v.opening != null,
            .layout => d.layout[0] != 0,
            .objectives => v.win != null or v.lose != null or v.hold != null,
            .storms => v.storms != null,
            .mission => v.options != null,
            .herd => v.herd != null,
        };
    }

    pub fn reset(self: Section, d: *Draft) void {
        const v = &d.spec.extra;
        switch (self) {
            .island => {
                v.cells = null;
                v.seed = null;
                v.guests = null;
            },
            .opening => v.opening = null,
            .layout => @memset(&d.layout, 0),
            .objectives => {
                v.win = null;
                v.lose = null;
                v.hold = null;
            },
            .storms => v.storms = null,
            .mission => v.options = null,
            .herd => v.herd = null,
        }
    }
};

fn keys(v: Json, comptime allowed: anytype) !void {
    if (v != .object) return error.ExpectedObject;
    var it = v.object.iterator();
    while (it.next()) |row| {
        inline for (allowed) |k| {
            if (std.mem.eql(u8, row.key_ptr.*, k)) break;
        } else return error.UnknownDesignField;
    }
}

fn readSeed(node: Json) !u64 {
    return switch (node) {
        .integer => |n| std.math.cast(u64, n) orelse error.InvalidSeed,
        .number_string => |n| std.fmt.parseInt(u64, n, 10) catch error.InvalidSeed,
        else => error.InvalidSeed,
    };
}

fn parse(a: Allocator, d: *Draft, id: Id, sec: Section, node: Json) !void {
    if (std.mem.findScalar(Section, Section.listFor(id), sec) == null) return error.InvalidScenario;
    sec.reset(d);
    const v = &d.spec.extra;
    const base = d.spec.definition(id);
    switch (sec) {
        .island => {
            try keys(node, .{ "seed", "cells", "guests" });
            if (node.object.get("seed")) |n| v.seed = try readSeed(n);
            if (node.object.get("cells")) |n| v.cells = try criteria.integer(u16, n);
            if (node.object.get("guests")) |n| v.guests = try criteria.integer(u16, n);
        },
        .opening => v.opening = try settings.Opening.parse(node),
        .mission => v.options = try expedition.Options.parse(node, base),
        .herd => v.herd = try expedition.Herd.parse(node),
        .objectives => {
            try keys(node, .{ "win", "lose", "hold" });
            if (node.object.get("win")) |seq| {
                const set = try ConditionSet.parse(seq, false);
                if (!std.meta.eql(set, ConditionSet.defaults(base, false))) v.win = set;
            }
            if (node.object.get("lose")) |seq| {
                const set = try ConditionSet.parse(seq, true);
                if (!std.meta.eql(set, ConditionSet.defaults(base, true))) v.lose = set;
            }
            if (node.object.get("hold")) |n| {
                const hold = try criteria.integer(u16, n);
                if (hold != base.hold) v.hold = hold;
            }
        },
        .storms => v.storms = try settings.Storms.parse(node),
        .layout => {
            const rows = try plan.parse(a, node, base.size);
            var out = std.Io.Writer.fixed(&d.layout);
            std.json.Stringify.value(plan.Layout{ .rows = rows }, .{}, &out) catch return error.LayoutTooLong;
        },
    }
    try v.validate(id);
}

// Only a complete section replaces the previous draft. A user may correct
// invalid JSON in place or cancel without partially applying any fields.
pub fn accept(d: *Draft, id: Id, sec: Section, raw: Text) !void {
    var diag = std.json.Diagnostics{};
    return check(d, id, sec, raw, &diag);
}

pub fn check(d: *Draft, id: Id, sec: Section, raw: Text, diag: *std.json.Diagnostics) !void {
    if (raw.len > raw_limit) return error.ScenarioTextTooLong;
    var arena = std.heap.ArenaAllocator.init(memory);
    defer arena.deinit();
    const a = arena.allocator();
    var scanner = std.json.Scanner.initCompleteInput(a, raw);
    defer scanner.deinit();
    scanner.enableDiagnostics(diag);
    const v = try std.json.parseFromTokenSourceLeaky(Json, a, &scanner, .{});
    var copy = d.*;
    try parse(a, &copy, id, sec, v);
    if (sec == .layout or sec == .opening) try validate(a, &copy, id);
    d.* = copy;
}

pub fn steps(a: Allocator, d: *const Draft, id: Id) !?[]const list.Step {
    if (d.layout[0] == 0) return null;
    const raw = custom.read(&d.layout);
    return try plan.parse(a, try std.json.parseFromSliceLeaky(Json, a, raw, .{}), d.spec.definition(id).size);
}

fn asValue(a: Allocator, v: anytype) !Json {
    const bytes = try std.json.Stringify.valueAlloc(a, v, .{ .emit_null_optional_fields = false });
    return std.json.parseFromSliceLeaky(Json, a, bytes, .{});
}

fn value(a: Allocator, d: *const Draft, id: Id, sec: Section, defaults: bool) !Json {
    const def = d.spec.definition(id);
    const v = &d.spec.extra;
    switch (sec) {
        .island => return asValue(a, .{
            .cells = if (defaults) @as(?u16, @intCast(def.size)) else v.cells,
            .seed = if (defaults) @as(?u64, def.seed) else v.seed,
            .guests = if (defaults and !id.mission()) @as(?u16, def.guests) else v.guests,
        }),
        .opening => {
            const stored = if (v.opening) |*data| try data.read(a) else Json{ .object = .empty };
            if (!defaults) return stored;
            var prices = Json{ .object = .empty };
            for (def.prices) |price| try prices.object.put(a, price.key, .{ .integer = price.value });
            var genome = Json{ .object = .empty };
            if (def.genome) |sp| try genome.object.put(a, sp, .{ .integer = 1 });
            return asValue(a, .{
                .prices = stored.object.get("prices") orelse prices,
                .unlock = stored.object.get("unlock") orelse try asValue(a, def.unlock),
                .genome = stored.object.get("genome") orelse genome,
            });
        },
        .objectives => {
            const win = v.win orelse ConditionSet.defaults(def, false);
            const lose = v.lose orelse ConditionSet.defaults(def, true);
            return asValue(a, .{
                .win = if (defaults or v.win != null) @as(?[]const criteria.Condition, win.items()) else null,
                .lose = if (defaults or v.lose != null) @as(?[]const criteria.Condition, lose.items()) else null,
                .hold = if (defaults) @as(?u16, def.hold) else v.hold,
            });
        },
        .storms => {
            var seq = Json{ .array = std.array_list.Managed(Json).init(a) };
            for (def.storms) |r| {
                const fraction = r.fraction orelse @as(f64, @floatFromInt(r.pct)) / 100;
                try seq.array.append(try asValue(a, .{ r.day, fraction, r.intensity, r.seconds }));
            }
            return seq;
        },
        .herd => return asValue(a, v.herd orelse expedition.Herd.init(id)),
        .mission => {
            const cfg = v.options orelse expedition.Options.init(def);
            return asValue(a, cfg.fields(id));
        },
        .layout => return asValue(a, plan.Layout{ .rows = try steps(a, d, id) orelse def.layout }),
    }
}

pub fn source(d: *const Draft, id: Id, sec: Section, buffer: []u8) !Text {
    var arena = std.heap.ArenaAllocator.init(memory);
    defer arena.deinit();
    const a = arena.allocator();
    const node = try value(a, d, id, sec, true);
    var out = std.Io.Writer.fixed(buffer);
    // Put one row on each line as the shipping editor does. Saving keeps
    // standard JSON formatting for inspection outside the game.
    if (node == .array and node.array.items.len > 0) {
        try out.writeAll("[\n  ");
        for (node.array.items, 0..) |item, i| {
            if (i > 0) try out.writeAll(",\n  ");
            try std.json.Stringify.value(item, .{}, &out);
        }
        try out.writeAll("\n]");
    } else try std.json.Stringify.value(node, .{ .whitespace = .indent_2 }, &out);
    return out.buffered();
}

// Documents omit sections still inherited from a template. The form shows
// the resolved values for all available sections, including inherited fields.
pub const Sections = struct {
    island: ?Json = null,
    opening: ?Json = null,
    layout: ?Json = null,
    objectives: ?Json = null,
    storms: ?Json = null,
    mission: ?Json = null,
    herd: ?Json = null,

    pub fn read(self: *const Sections, a: Allocator, d: *Draft, id: Id) !void {
        inline for (std.enums.values(Section)) |sec| {
            if (@field(self, @tagName(sec))) |v| try parse(a, d, id, sec, v);
        }
    }

    pub fn from(a: Allocator, d: *const Draft, id: Id) !Sections {
        var result = Sections{};
        inline for (std.enums.values(Section)) |sec| {
            if (sec.changed(d)) @field(result, @tagName(sec)) = try value(a, d, id, sec, false);
        }
        return result;
    }
};

// Diagnose a stale building, item price or research key before opening a
// world. Browsing the library only checks document syntax and shape.
pub fn validate(a: Allocator, d: *const Draft, id: Id) !void {
    if (id.mission()) return;
    const def = d.spec.definition(id);
    const rows = try steps(a, d, id) orelse def.layout;
    try plan.validate(rows, def.size);
    if (d.spec.extra.opening == null and d.layout[0] == 0) return;
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(a);
    defer catalog.deinit();
    const data = catalog.data();
    for (rows) |row| {
        if (row == .lot) _ = try @import("../../game/buildings/building_records.zig").typeIndex(data, row.lot.kind);
    }
    const initial = if (d.spec.extra.opening) |*v| (try v.read(a)).object else return;
    if (initial.get("unlock")) |tech| {
        for (tech.array.items) |node| {
            if (std.mem.eql(u8, node.string, "all")) continue;
            for (data.tech) |study| {
                if (std.mem.eql(u8, node.string, study.id)) break;
            } else return error.UnknownResearch;
        }
    }
    if (initial.get("prices")) |v| {
        var prices = @import("../../game/economy/prices.zig").Prices.init(data);
        var it = v.object.iterator();
        while (it.next()) |entry| {
            prices.apply(data, .{ .key = entry.key_ptr.*, .value = try criteria.number(entry.value_ptr.*) }, 1) catch |err| {
                if (err != error.NoChange) return err;
            };
        }
    }
}
