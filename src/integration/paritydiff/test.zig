//! In-process parity diff tests run by `zig build test-paritydiff`.
const std = @import("std");
const park = @import("park");
const Capture = @import("../../saves/format.zig").Capture;
const format = @import("../../saves/format.zig");
const sim = @import("../../game/simulation/simulation.zig");
const Simulation = sim.Simulation;
const reseed = @import("reseed.zig");
const trace = @import("trace.zig");

const t = std.testing;
const Allocator = std.mem.Allocator;

const MetricRule = struct {
    rel_tol: f64 = 0.05,
    abs_tol: f64 = 1e-4,
};

const EntryKey = struct {
    scenario: []const u8,
    metric: []const u8,
    stat: []const u8,

    fn formatBuf(self: EntryKey, buf: []u8) ![]const u8 {
        return std.fmt.bufPrint(buf, "{s}\t{s}\t{s}", .{ self.scenario, self.metric, self.stat });
    }
};

const ScenarioSpec = struct {
    id: []const u8,
    save_path: []const u8,
    scenario_path: []const u8,
    ref_path: []const u8,
    stats: []const []const u8,
};

const SummaryMap = std.StringHashMap([]const u8);

fn loadMetrics(a: Allocator, bytes: []const u8) !std.StringHashMap(MetricRule) {
    var map = std.StringHashMap(MetricRule).init(a);
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    _ = lines.next(); // header
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (line.len == 0 or line[0] == '#') continue;
        var cols = std.mem.splitScalar(u8, line, '\t');
        const name = cols.next() orelse continue;
        _ = cols.next() orelse continue; // unit
        _ = cols.next() orelse continue; // kind
        _ = cols.next() orelse continue; // ref031
        _ = cols.next() orelse continue; // zig
        const rel_s = cols.next() orelse continue;
        const abs_s = cols.next() orelse continue;
        try map.put(try a.dupe(u8, name), .{
            .rel_tol = try std.fmt.parseFloat(f64, rel_s),
            .abs_tol = try std.fmt.parseFloat(f64, abs_s),
        });
    }
    return map;
}

fn loadListKeys(a: Allocator, bytes: []const u8) !std.StringHashMap(void) {
    var map = std.StringHashMap(void).init(a);
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    _ = lines.next(); // header
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (line.len == 0 or line[0] == '#') continue;
        var cols = std.mem.splitScalar(u8, line, '\t');
        const scenario = cols.next() orelse continue;
        const metric = cols.next() orelse continue;
        const stat = cols.next() orelse continue;
        const k = try std.fmt.allocPrint(a, "{s}\t{s}\t{s}", .{ scenario, metric, stat });
        try map.put(k, {});
    }
    return map;
}

fn metricKey(a: Allocator, name: []const u8, fields: []const u8) ![]const u8 {
    if (fields.len == 0) return a.dupe(u8, name);
    return std.fmt.allocPrint(a, "{s}[{s}]", .{ name, fields });
}

fn lookupKey(a: Allocator, kind: []const u8, mkey: []const u8, stat: []const u8) ![]const u8 {
    return std.fmt.allocPrint(a, "{s}\t{s}\t{s}", .{ kind, mkey, stat });
}

fn loadRefSummary(a: Allocator, bytes: []const u8) !SummaryMap {
    var out = SummaryMap.init(a);
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    const hdr = std.mem.trimEnd(u8, lines.next() orelse return error.InvalidRefFixture, "\r");
    if (!std.mem.eql(u8, hdr, "seed\tkind\tname\tstat\tvalue\tfields")) return error.InvalidRefFixture;
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (line.len == 0) continue;
        var cols = std.mem.splitScalar(u8, line, '\t');
        _ = cols.next() orelse continue; // seed
        const kind = cols.next() orelse continue;
        const name = cols.next() orelse continue;
        const stat = cols.next() orelse continue;
        const value = cols.next() orelse continue;
        const fields = cols.next() orelse "";
        const mkey = try metricKey(a, name, fields);
        const k = try lookupKey(a, kind, mkey, stat);
        try out.put(k, try a.dupe(u8, value));
    }
    return out;
}

fn percentile(vals: []f64, p: f64) f64 {
    std.mem.sort(f64, vals, {}, std.sort.asc(f64));
    if (vals.len == 1) return vals[0];
    const k = @as(f64, @floatFromInt(vals.len - 1)) * p;
    const lo: usize = @intFromFloat(@floor(k));
    const hi: usize = @min(vals.len - 1, lo + 1);
    return vals[lo] + (vals[hi] - vals[lo]) * (k - @as(f64, @floatFromInt(lo)));
}

fn summarizeRaw(a: Allocator, raw_bytes: []const u8, stats: []const []const u8) !SummaryMap {
    var out = SummaryMap.init(a);
    var samples = std.StringHashMap(std.ArrayList(f64)).init(a);
    var lines = std.mem.splitScalar(u8, raw_bytes, '\n');
    const hdr = std.mem.trimEnd(u8, lines.next() orelse return error.InvalidRawTrace, "\r");
    if (!std.mem.startsWith(u8, hdr, "t\tkind\tname\tvalue")) return error.InvalidRawTrace;
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (line.len == 0) continue;
        var cols = std.mem.splitScalar(u8, line, '\t');
        _ = cols.next() orelse continue; // t
        const kind = cols.next() orelse continue;
        const name = cols.next() orelse continue;
        const value = cols.next() orelse continue;
        const fields = cols.next() orelse "";
        const mkey = try metricKey(a, name, fields);
        if (std.mem.eql(u8, kind, "case")) {
            try out.put(try lookupKey(a, kind, mkey, "exact"), try a.dupe(u8, value));
        } else {
            const gop = try samples.getOrPut(mkey);
            if (!gop.found_existing) gop.value_ptr.* = .empty;
            try gop.value_ptr.append(a, try std.fmt.parseFloat(f64, value));
        }
    }
    var it = samples.iterator();
    while (it.next()) |entry| {
        const vals = entry.value_ptr.items;
        if (vals.len == 0) continue;
        const final_val = vals[vals.len - 1];
        for (stats) |st| {
            const computed: f64 = if (std.mem.eql(u8, st, "final"))
                final_val
            else if (std.mem.eql(u8, st, "p50")) blk: {
                const copy = try a.dupe(f64, vals);
                break :blk percentile(copy, 0.50);
            } else if (std.mem.eql(u8, st, "mean")) blk: {
                var sum: f64 = 0;
                for (vals) |v| sum += v;
                break :blk sum / @as(f64, @floatFromInt(vals.len));
            } else continue;
            try out.put(
                try lookupKey(a, "sample", entry.key_ptr.*, st),
                try std.fmt.allocPrint(a, "{d:.6}", .{computed}),
            );
        }
    }
    return out;
}

fn baseMetricName(mkey: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, mkey, '[')) |i| return mkey[0..i];
    return mkey;
}

fn compareScenario(
    a: Allocator,
    scenario_id: []const u8,
    ref_map: *const SummaryMap,
    zig_map: *const SummaryMap,
    metrics: *const std.StringHashMap(MetricRule),
    noisy: *const std.StringHashMap(void),
    known: *const std.StringHashMap(void),
    accepted: *const std.StringHashMap(void),
) !usize {
    var failures: usize = 0;
    var all_keys = std.StringHashMap(void).init(a);
    var seen_list = std.StringHashMap(void).init(a);
    var rit = ref_map.keyIterator();
    while (rit.next()) |k| try all_keys.put(k.*, {});
    var zit = zig_map.keyIterator();
    while (zit.next()) |k| try all_keys.put(k.*, {});

    var kit = all_keys.keyIterator();
    while (kit.next()) |kp| {
        var parts = std.mem.splitScalar(u8, kp.*, '\t');
        _ = parts.next() orelse continue; // kind
        const mkey = parts.next() orelse continue;
        const stat = parts.next() orelse continue;
        const lkey = try std.fmt.allocPrint(a, "{s}\t{s}\t{s}", .{ scenario_id, mkey, stat });
        try seen_list.put(lkey, {});

        const rv_opt = ref_map.get(kp.*);
        const zv_opt = zig_map.get(kp.*);
        if (rv_opt == null or zv_opt == null) {
            if (!known.contains(lkey) and !accepted.contains(lkey)) {
                std.debug.print("DIFF {s} {s} {s}: missing on one side (ref={s} zig={s})\n", .{
                    scenario_id, mkey, stat, rv_opt orelse "MISSING", zv_opt orelse "MISSING",
                });
                failures += 1;
            }
            continue;
        }
        const rv_s = rv_opt.?;
        const zv_s = zv_opt.?;
        const rule = metrics.get(baseMetricName(mkey)) orelse MetricRule{};
        var differs = false;
        const rv_f = std.fmt.parseFloat(f64, rv_s) catch null;
        const zv_f = std.fmt.parseFloat(f64, zv_s) catch null;
        if (rv_f != null and zv_f != null) {
            const tol = @max(rule.abs_tol, rule.rel_tol * @abs(rv_f.?));
            differs = @abs(zv_f.? - rv_f.?) > tol;
        } else {
            differs = !std.mem.eql(u8, rv_s, zv_s);
        }

        if (noisy.contains(lkey)) continue;
        if (differs) {
            if (!known.contains(lkey) and !accepted.contains(lkey)) {
                std.debug.print("DIFF {s} {s} {s}: ref={s} zig={s}\n", .{ scenario_id, mkey, stat, rv_s, zv_s });
                failures += 1;
            }
        } else if (known.contains(lkey)) {
            std.debug.print("FIXED {s} {s} {s}: known entry now matches (ref={s} zig={s})\n", .{ scenario_id, mkey, stat, rv_s, zv_s });
            failures += 1;
        }
    }

    inline for (.{ .{ "known", known }, .{ "accepted", accepted }, .{ "noisy", noisy } }) |pair| {
        const prefix = try std.fmt.allocPrint(a, "{s}\t", .{scenario_id});
        var it = pair[1].keyIterator();
        while (it.next()) |lp| {
            if (std.mem.startsWith(u8, lp.*, prefix) and !seen_list.contains(lp.*)) {
                std.debug.print("STALE {s} {s}\n", .{ pair[0], lp.* });
                failures += 1;
            }
        }
    }
    return failures;
}

test "parity diff deterministic scenarios match 0.3.1 fixtures" {
    _ = @import("reseed.zig");
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const cwd = std.Io.Dir.cwd();

    const metrics_bytes = try cwd.readFileAlloc(t.io, "tools/paritydiff/metrics.tsv", a, .limited(1024 * 1024));
    const known_bytes = try cwd.readFileAlloc(t.io, "tests/fixtures/paritydiff/known.tsv", a, .limited(1024 * 1024));
    const accepted_bytes = try cwd.readFileAlloc(t.io, "tests/fixtures/paritydiff/accepted.tsv", a, .limited(1024 * 1024));
    const noisy_bytes = try cwd.readFileAlloc(t.io, "tests/fixtures/paritydiff/noisy.tsv", a, .limited(1024 * 1024));

    const metrics = try loadMetrics(a, metrics_bytes);
    const known = try loadListKeys(a, known_bytes);
    const accepted = try loadListKeys(a, accepted_bytes);
    const noisy = try loadListKeys(a, noisy_bytes);

    const specs = [_]ScenarioSpec{
        .{
            .id = "upkeep/cleanable_litter",
            .save_path = "tests/fixtures/paritydiff/parks/showcase.save",
            .scenario_path = "tests/fixtures/paritydiff/upkeep/scenarios/cleanable_litter.json",
            .ref_path = "tests/fixtures/paritydiff/upkeep/godot-0.3.1/cleanable_litter.tsv",
            .stats = &.{ "p50", "final" },
        },
        .{
            .id = "guests/partial_sale_companions",
            .save_path = "tests/fixtures/paritydiff/parks/showcase.save",
            .scenario_path = "tests/fixtures/paritydiff/guests/scenarios/partial_sale_companions.json",
            .ref_path = "tests/fixtures/paritydiff/guests/godot-0.3.1/partial_sale_companions.tsv",
            .stats = &.{"exact"},
        },
        .{
            .id = "terrain/grade_brushes",
            .save_path = "tests/fixtures/paritydiff/parks/starter.save",
            .scenario_path = "tests/fixtures/paritydiff/terrain/scenarios/grade_brushes.json",
            .ref_path = "tests/fixtures/paritydiff/terrain/godot-0.3.1/grade_brushes.tsv",
            .stats = &.{"exact"},
        },
        .{
            .id = "economy/ticket_pricing",
            .save_path = "tests/fixtures/paritydiff/parks/starter.save",
            .scenario_path = "tests/fixtures/paritydiff/economy/scenarios/ticket_pricing.json",
            .ref_path = "tests/fixtures/paritydiff/economy/godot-0.3.1/ticket_pricing.tsv",
            .stats = &.{"exact"},
        },
        .{
            .id = "staff/payroll_and_fleet",
            .save_path = "tests/fixtures/paritydiff/parks/showcase.save",
            .scenario_path = "tests/fixtures/paritydiff/staff/scenarios/payroll_and_fleet.json",
            .ref_path = "tests/fixtures/paritydiff/staff/godot-0.3.1/payroll_and_fleet.tsv",
            .stats = &.{"exact"},
        },
        .{
            .id = "emergencies/rating_and_clinics",
            .save_path = "tests/fixtures/paritydiff/parks/showcase.save",
            .scenario_path = "tests/fixtures/paritydiff/emergencies/scenarios/rating_and_clinics.json",
            .ref_path = "tests/fixtures/paritydiff/emergencies/godot-0.3.1/rating_and_clinics.tsv",
            .stats = &.{"exact"},
        },
        .{
            .id = "research/paleontology_lab",
            .save_path = "tests/fixtures/paritydiff/parks/lab.save",
            .scenario_path = "tests/fixtures/paritydiff/research/scenarios/paleontology_lab.json",
            .ref_path = "tests/fixtures/paritydiff/research/godot-0.3.1/paleontology_lab.tsv",
            .stats = &.{"exact"},
        },
    };

    defer park.world.shutdown();
    var total_failures: usize = 0;
    for (specs) |spec| {
        const save_bytes = try cwd.readFileAlloc(t.io, spec.save_path, a, .limited(format.max_bytes));
        const scen_bytes = try cwd.readFileAlloc(t.io, spec.scenario_path, a, .limited(4 * 1024 * 1024));
        const ref_bytes = try cwd.readFileAlloc(t.io, spec.ref_path, a, .limited(4 * 1024 * 1024));

        park.world.reset();
        const cap = try Capture.parse(save_bytes);
        try sim.loadMap(cap, t.allocator);
        var s = try Simulation.init(cap, t.allocator);
        defer s.deinit();
        reseed.apply(&s, 101);

        var raw_out: std.Io.Writer.Allocating = .init(a);
        try trace.runJson(&s, scen_bytes, &raw_out.writer);

        const ref_map = try loadRefSummary(a, ref_bytes);
        const zig_map = try summarizeRaw(a, raw_out.written(), spec.stats);
        const fails = try compareScenario(a, spec.id, &ref_map, &zig_map, &metrics, &noisy, &known, &accepted);
        total_failures += fails;
    }
    try t.expectEqual(@as(usize, 0), total_failures);
}
