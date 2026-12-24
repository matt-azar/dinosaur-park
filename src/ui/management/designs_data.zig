//! Data tab and design files use the same typed readers. No borrowed
//! strings from a JSON document survive in the simulation or the form.
const std = @import("std");
const list = @import("../../game/missions/scenarios/list.zig");
const read = @import("../../game/missions/scenarios/read.zig");
const expedition = @import("../../game/missions/scenarios/expedition.zig");
const Draft = @import("designs.zig").Draft;
const Json = std.json.Value;
const Text = []const u8;
const Id = list.Id;
const Allocator = std.mem.Allocator;

pub const raw_limit = 32768;
pub const file_limit = 128 * 1024;
pub const memory = if (@import("builtin").cpu.arch.isWasm()) std.heap.wasm_allocator else std.heap.page_allocator;

pub const Section = enum {
    island,
    mission,
    herd,

    pub fn listFor(id: Id) []const Section {
        if (id == .summit or id == .stray or id == .ridge) return &.{ .island, .mission };
        return &.{ .island, .mission, .herd };
    }

    pub fn title(self: Section) Text {
        return switch (self) {
            .island => "Island",
            .mission => "Mission",
            .herd => "Herd",
        };
    }

    pub fn hint(self: Section, id: Id) Text {
        return switch (self) {
            .island => "Island width in cells and terrain seed. Use 128, 192, 256, 384 or 768.",
            .mission => switch (id) {
                .summit => "Use summit or generated terrain. Empty cells choose a start or peak.",
                .stray => "Choose a species, name, collar range, darts (0 to 32) and cells.",
                .ridge => "Choose the start cell. Use [] for the slope below the peak.",
                .pig => "Play as pig (feral hog) or goat. Hunger sets the predators' minimum, 0 to 1.",
                .cull => "Spare rounds (0 to 255) beyond the five loaded. Hunger is 0 to 1.",
                else => "Set the animal species and start cell. Use [] for the landing.",
            },
            .herd => "Use species IDs and counts up to 1,500 total. Leave room to space them.",
        };
    }

    pub fn changed(self: Section, d: *const Draft) bool {
        const v = &d.spec.extra;
        return switch (self) {
            .island => v.cells != null or v.seed != null,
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
            },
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

fn parse(d: *Draft, id: Id, sec: Section, node: Json) !void {
    if (std.mem.findScalar(Section, Section.listFor(id), sec) == null) return error.InvalidScenario;
    sec.reset(d);
    const v = &d.spec.extra;
    const base = d.spec.definition(id);
    switch (sec) {
        .island => {
            try keys(node, .{ "seed", "cells" });
            if (node.object.get("seed")) |n| v.seed = try readSeed(n);
            if (node.object.get("cells")) |n| v.cells = try read.integer(u16, n);
        },
        .mission => v.options = try expedition.Options.parse(node, base),
        .herd => v.herd = try expedition.Herd.parse(node),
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
    try parse(&copy, id, sec, v);
    d.* = copy;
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
        }),
        .herd => return asValue(a, v.herd orelse expedition.Herd.init(id)),
        .mission => {
            const cfg = v.options orelse expedition.Options.init(def);
            return asValue(a, cfg.fields(id));
        },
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
    mission: ?Json = null,
    herd: ?Json = null,

    pub fn read(self: *const Sections, d: *Draft, id: Id) !void {
        inline for (std.enums.values(Section)) |sec| {
            if (@field(self, @tagName(sec))) |v| try parse(d, id, sec, v);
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
