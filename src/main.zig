//! Headless Dinosaur Park. A process owns one park from load to shutdown.
const std = @import("std");
const park = @import("park");
const resources = @import("integration/resources.zig");
const pack = @import("integration/pack.zig");
const commands = @import("game/simulation/command.zig");
const edit = @import("world/edit.zig");
const island = @import("world/island.zig");
const catalog = @import("integration/catalog.zig");
const format = @import("saves/format.zig");
const routes = @import("world/routes.zig");
const guests = @import("game/visitors/guests.zig");
const dinos = @import("game/dinosaurs/dinos.zig");
const crowding = @import("game/dinosaurs/crowding.zig");
const entities = @import("game/simulation/entities.zig");
const sim = @import("game/simulation/simulation.zig");
const Simulation = sim.Simulation;
const Writer = std.Io.Writer;

const usage =
    \\park commands FILE SCRIPT.json TICKS [--save NEW_FILE]
    \\park events FILE TICKS [--save NEW_FILE]
    \\park edit FILE EDITS.json --save NEW_FILE
    \\park advice FILE
    \\park reserve FILE
    \\park owner FILE
    \\park story FILE
    \\park survival FILE
    \\park challenge ID [--edit] --save NEW_FILE
    \\park {showcase|starter} --save NEW_FILE
    \\park scenario FILE
    \\park wildlife FILE
    \\park research FILE
    \\park goals FILE
    \\park finance FILE
    \\park visitors FILE
    \\park operations FILE
    \\park prices FILE
    \\park buildings FILE
    \\park cell FILE X Z
    \\park ground-file SEED SIZE --save NEW_FILE
    \\park new SEED [SIZE] [--mode park|sandbox|reserve] [--stock normal|empty|full] [--landing natural|level] [--catalog FILE.json|PACK] --save NEW_FILE
    \\park catalog default|FILE.json|PACK [settings|TABLE ID]
    \\park pack NEW_FILE ROOT NAME...
    \\park assets FILE [NAME]
    \\park verify FILE
    \\park ground FILE X_METERS Z_METERS
    \\park route FILE dinosaur|vehicle|bus FROM_CELL TO_CELL [WEIGHT]
    \\park run FILE TICKS [--save NEW_FILE]
    \\park pace FILE FPS SECONDS SPEED [--save NEW_FILE]
    \\park inspect FILE [guest|dinosaur|staff|vehicle SLOT]
    \\park trace FILE SCENARIO.json [--save NEW_FILE]
    \\park remove FILE KIND SLOT GENERATION --save NEW_FILE
    \\Options after arguments: --threads N, --seed N, --stats
    \\
;
const Command = enum { commands, events, trace, edit, buildings, finance, research, advice, reserve, owner, story, survival, scenario, wildlife, goals, visitors, operations, prices, cell, verify, ground, route, run, pace, inspect, remove };

// Only commands that read a park file pass through options(). Check the
// synopsis separately so editing help can never loosen argument checks.
const arities = blk: {
    @setEvalBranchQuota(30_000);
    var table: std.enums.EnumArray(Command, [5]bool) = undefined;
    var documented: std.EnumSet(Command) = .empty;
    var lines = std.mem.tokenizeScalar(u8, usage, '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        if (!std.mem.eql(u8, words.next().?, "park")) continue;
        const cmd = std.meta.stringToEnum(Command, words.next().?) orelse continue;
        if (documented.contains(cmd) or !std.mem.eql(u8, words.next() orelse "", "FILE"))
            @compileError("Invalid usage for " ++ @tagName(cmd));
        documented.insert(cmd);
        const accepted: []const usize = switch (cmd) {
            .verify, .buildings, .finance, .research, .advice, .reserve, .owner, .story, .survival, .scenario, .wildlife, .goals, .visitors, .operations, .prices => &.{0},
            .ground, .cell, .commands => &.{2},
            .route => &.{ 3, 4 },
            .run, .edit, .events, .trace => &.{1},
            .pace, .remove => &.{3},
            .inspect => &.{ 0, 2 },
        };
        // A single bracketed group is all or nothing. Stop at flags.
        var required: usize = 0;
        var total: usize = 0;
        var optional = false;
        var closed = false;
        while (words.next()) |word| {
            if (std.mem.startsWith(u8, word, "--") or std.mem.startsWith(u8, word, "[--")) break;
            if (closed or (optional and word[0] == '['))
                @compileError("Expected a single optional group for " ++ @tagName(cmd));
            if (word[0] == '[') optional = true;
            if (!optional) required += 1;
            closed = word[word.len - 1] == ']';
            total += 1;
        }
        if (optional != closed or accepted[0] != required or accepted[accepted.len - 1] != total)
            @compileError("Wrong positional arguments in usage for " ++ @tagName(cmd));
        var valid: [5]bool = @splat(false);
        for (accepted) |count| valid[count] = true;
        table.set(cmd, valid);
    }
    for (std.enums.values(Command)) |cmd| {
        if (!documented.contains(cmd)) @compileError("Missing usage for " ++ @tagName(cmd));
    }
    break :blk table;
};
const Args = []const [:0]const u8;
const Options = struct {
    args: Args,
    dest: ?[]const u8 = null,
    threads: usize = 1,
    seed: ?u64 = null,
    stats: bool = false,
};

fn int(comptime T: type, str: []const u8) !T {
    return std.fmt.parseInt(T, str, 10) catch error.InvalidArguments;
}

fn coord(str: []const u8) !f64 {
    const v = std.fmt.parseFloat(f64, str) catch return error.InvalidArguments;
    if (!std.math.isFinite(v) or @abs(v) > 1e9) return error.InvalidArguments;
    return v;
}

fn options(cmd: Command, args: Args) !Options {
    var pos: usize = 0;
    while (pos < args.len and !std.mem.startsWith(u8, args[pos], "--")) pos += 1;
    const valid = arities.get(cmd);
    if (pos >= valid.len or !valid[pos]) return error.InvalidArguments;
    var opts = Options{ .args = args[0..pos] };
    var threads_set = false;
    while (pos < args.len) {
        const name = args[pos];
        pos += 1;
        if (std.mem.eql(u8, name, "--stats") and !opts.stats) {
            opts.stats = true;
            continue;
        }
        if (pos >= args.len or args[pos].len == 0 or std.mem.startsWith(u8, args[pos], "--")) return error.InvalidArguments;
        if (std.mem.eql(u8, name, "--threads") and !threads_set) {
            opts.threads = try int(usize, args[pos]);
            if (opts.threads == 0 or opts.threads > park.jobs.MOST) return error.InvalidThreadCount;
            threads_set = true;
        } else if (std.mem.eql(u8, name, "--seed") and opts.seed == null and (cmd == .trace or cmd == .run or cmd == .commands or cmd == .events)) {
            opts.seed = try int(u64, args[pos]);
        } else if (std.mem.eql(u8, name, "--save") and opts.dest == null and (cmd == .run or cmd == .pace or cmd == .remove or cmd == .edit or cmd == .commands or cmd == .events or cmd == .trace)) {
            opts.dest = args[pos];
        } else return error.InvalidArguments;
        pos += 1;
    }
    if ((cmd == .remove or cmd == .edit) and opts.dest == null) return error.InvalidArguments;
    if (opts.stats and (cmd == .commands or cmd == .events or cmd == .trace)) return error.InvalidArguments;
    return opts;
}

fn advance(s: *Simulation, cmd: Command, args: Args, crowd: ?*crowding.Tally) !void {
    if (cmd == .run) {
        for (0..try int(u32, args[0])) |_| {
            try s.step();
            if (crowd) |tally| if (s.population) |*p| crowding.sample(&p.herd, s.time.tick, tally);
        }
        return;
    }
    const fps = try int(u32, args[0]);
    if (fps == 0 or fps > 1000) return error.InvalidArguments;
    const frames = @as(u64, fps) * try int(u32, args[1]);
    try s.time.setSpeed(try int(u8, args[2]));
    for (0..frames) |i| try s.frame(sim.frameDuration(i, fps));
}

fn report(s: *Simulation, out: *Writer, alloc: std.mem.Allocator) !void {
    try out.print("RUN tick={d} steps={d} phase={d} guests={d}", .{
        s.time.tick, s.time.tick - s.input.tick, s.time.phase, s.visitors.kernel.table.used,
    });
    if (s.population) |*p| try out.print(" dinosaurs={d} staff={d} vehicles={d} livestock={d}", .{
        p.registry.count(.dinosaur), p.registry.count(.staff), p.registry.count(.vehicle), p.herd.kernel.stock.used,
    });
    try out.print(" sha256={x}\n", .{try s.digest(alloc)});
}

fn verify(input: format.Capture, out: *Writer, alloc: std.mem.Allocator) !void {
    const m = &park.world.get().map;
    try routes.verify(m, input.routes, alloc);
    const g = try guests.verify(input.guests, input.graph_version);
    if (input.kind == .capture) {
        const a = try dinos.verify(input.dinos, input.tick);
        var s = try Simulation.init(input, alloc);
        defer s.deinit();
        const r = &s.population.?.registry;
        try out.print("HERD dinosaurs={d} feeders={d} moved={d} due={d} events={d} turns={d} bit_differences={d}\n", .{
            a.rows, a.feeders, a.moved, a.due, a.events, a.turning, a.bit_differences,
        });
        try out.print("WORLD staff={d} vehicles={d} scenery={d}\n", .{ r.count(.staff), r.count(.vehicle), s.scenery.rows.len });
    }
    try out.print("PASS map={d} routes={d} ticks={d} guests={d} vehicles={d} moved={d} followers={d} separated={d} waypoints={d} needs={d} events={d} bit_differences={d}\n", .{
        m.n, std.mem.readInt(u32, input.routes[0..4], .little), g.ticks, g.rows, g.vehicles, g.moved, g.followers, g.separated, g.advanced, g.needs, g.events, g.bit_differences,
    });
}

fn resident(s: *Simulation, cmd: Command, args: Args, out: *Writer) !void {
    const p = if (s.population) |*p| p else return error.CaptureRequired;
    const reg = &p.registry;
    const kind = std.meta.stringToEnum(entities.Kind, args[0]) orelse return error.InvalidArguments;
    const h = reg.handle(kind, try int(u32, args[1])) orelse return error.NoSuchEntity;
    if (cmd == .remove) {
        if (h.generation != try int(u32, args[2])) return error.StaleHandle;
        try s.submit(.{ .remove = h });
        return;
    }
    const e = reg.get(h).?;
    try out.print("ENTITY kind={s} slot={d} generation={d} number={d} role={s} x={d} y={d} z={d} vx={d} vz={d} visible={}\n", .{
        @tagName(h.kind), h.index, h.generation, e.number, @tagName(e.role), e.x, e.y, e.z, e.vx, e.vz, e.visible,
    });
}

fn packAssets(init: std.process.Init, args: Args, out: *Writer) !void {
    if (args.len < 5 or args.len - 4 > resources.max_entries) return error.InvalidArguments;
    const dir = try std.Io.Dir.cwd().openDir(init.io, args[3], .{});
    defer dir.close(init.io);
    const names = try init.gpa.alloc([]const u8, args.len - 4);
    defer init.gpa.free(names);
    for (names, args[4..]) |*name, arg| name.* = arg;
    const bytes = try pack.build(init.gpa, init.io, dir, names);
    defer init.gpa.free(bytes);
    try @import("saves/save.zig").create(.cwd(), init.io, args[2], bytes);
    try out.print("PACK entries={d} bytes={d} sha256={x}\n", .{ names.len, bytes.len, bytes[bytes.len - 32 ..] });
}

fn listAssets(init: std.process.Init, args: Args, out: *Writer) !void {
    if (args.len > 4) return error.InvalidArguments;
    var store = try resources.Store.open(init.gpa, init.io, args[2]);
    defer store.deinit();
    const entries = if (args.len == 4) &[_]resources.Entry{try store.lookup(args[3])} else store.entries;
    for (entries) |e| {
        var hash: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(e.data, &hash, .{});
        try out.print("ASSET name={s} kind={s} bytes={d} sha256={x}\n", .{ e.name, @tagName(e.kind), e.data.len, hash });
    }
}

fn showCatalog(init: std.process.Init, args: Args, out: *Writer) !void {
    if (args.len > 5) return error.InvalidArguments;
    var tables = try catalog.Catalog.open(init.gpa, init.io, args[2]);
    defer tables.deinit();
    const d = tables.data();
    if (args.len == 5) {
        const table = std.meta.stringToEnum(catalog.Table, args[3]) orelse return error.InvalidArguments;
        return d.describe(table, args[4], out);
    }
    if (args.len == 4) {
        if (!std.mem.eql(u8, args[3], "settings")) return error.InvalidArguments;
        try std.json.Stringify.value(d.settings, .{}, out);
        return out.writeByte('\n');
    }
    try out.print("CATALOG version={d} species={d} buildings={d} sites={d} paleo={d} tech={d} objectives={d} rules={d} sha256={x}\n", .{
        d.version, d.species.len, d.buildings.len, d.dig_sites.len, d.paleo.len, d.tech.len, d.objectives.len, d.rules.len, tables.digest,
    });
}

/// `park ground-file SEED SIZE --save FILE`: the generated island's ground
/// in the plain stored-ground form (see data/islands/README.md).
fn groundFile(init: std.process.Init, args: Args, out: *Writer) !void {
    if (args.len != 6 or !std.mem.eql(u8, args[4], "--save")) return error.InvalidArguments;
    const seed = try int(u64, args[2]);
    const size = try int(u32, args[3]);
    var game = try catalog.Catalog.open(init.gpa, init.io, "default");
    defer game.deinit();
    const bytes = try island.groundPlain(init.gpa, &game, seed, size);
    defer init.gpa.free(bytes);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[5], .data = bytes });
    try out.print("GROUND seed={d} size={d} bytes={d}\n", .{ seed, size, bytes.len });
}

fn newPark(init: std.process.Init, args: Args, out: *Writer) !void {
    const seed = try int(u64, args[2]);
    var i: usize = 3;
    var size: u32 = 256;
    if (i < args.len and !std.mem.startsWith(u8, args[i], "--")) {
        size = try int(u32, args[i]);
        i += 1;
    }
    var path: ?[]const u8 = null;
    var mode: ?island.Mode = null;
    var founders: ?island.Stock = null;
    var content: ?[]const u8 = null;
    // A plan scripted at the landing levels it. A player's island never is.
    const Landing = enum { natural, level };
    var landing: ?Landing = null;
    while (i < args.len) : (i += 2) {
        if (i + 1 == args.len or args[i + 1].len == 0 or std.mem.startsWith(u8, args[i + 1], "--")) return error.InvalidArguments;
        if (std.mem.eql(u8, args[i], "--save") and path == null) {
            path = args[i + 1];
        } else if (std.mem.eql(u8, args[i], "--mode") and mode == null) {
            mode = std.meta.stringToEnum(island.Mode, args[i + 1]) orelse return error.InvalidArguments;
            if (mode != .park and mode != .sandbox and mode != .reserve) return error.InvalidArguments;
        } else if (std.mem.eql(u8, args[i], "--stock") and founders == null) {
            founders = std.meta.stringToEnum(island.Stock, args[i + 1]) orelse return error.InvalidArguments;
        } else if (std.mem.eql(u8, args[i], "--catalog") and content == null) {
            content = args[i + 1];
        } else if (std.mem.eql(u8, args[i], "--landing") and landing == null) {
            landing = std.meta.stringToEnum(Landing, args[i + 1]) orelse return error.InvalidArguments;
        } else return error.InvalidArguments;
    }
    const dest = path orelse return error.InvalidArguments;
    var game = try catalog.Catalog.open(init.gpa, init.io, content orelse "default");
    defer game.deinit();
    defer park.world.shutdown();
    const created = if (landing == .level)
        try island.startLeveled(init.gpa, &game, seed, size, mode orelse .park, founders orelse .normal)
    else
        try island.start(init.gpa, &game, seed, size, mode orelse .park, founders orelse .normal);
    defer init.gpa.free(created.bytes);
    try @import("saves/save.zig").create(.cwd(), init.io, dest, created.bytes);
    try out.print("ISLAND seed={d} size={d} landing={d} land={d} freshwater={d} ocean={d} peak={d:.2} trees={d} rocks={d} sha256={x}\n", .{
        seed,          size,          created.landing,                          created.land, created.freshwater, created.ocean, created.peak,
        created.trees, created.rocks, created.bytes[created.bytes.len - 32 ..],
    });
}

fn run(init: std.process.Init, out: *Writer) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len == 2 and std.mem.eql(u8, args[1], "--help")) return out.writeAll(usage);
    if (args.len < 3) return error.InvalidArguments;
    if (std.mem.eql(u8, args[1], "challenge")) return @import("game/missions/scenario_cli.zig").create(init, args, out);
    if (std.mem.eql(u8, args[1], "showcase") or std.mem.eql(u8, args[1], "starter")) return @import("game/openings/showcase.zig").create(init, args, out);
    if (std.mem.eql(u8, args[1], "new")) return newPark(init, args, out);
    if (std.mem.eql(u8, args[1], "ground-file")) return groundFile(init, args, out);
    if (std.mem.eql(u8, args[1], "catalog")) return showCatalog(init, args, out);
    if (std.mem.eql(u8, args[1], "pack")) return packAssets(init, args, out);
    if (std.mem.eql(u8, args[1], "assets")) return listAssets(init, args, out);
    const cmd = std.meta.stringToEnum(Command, args[1]) orelse return error.InvalidArguments;
    const opts = try options(cmd, args[3..]);
    @import("integration/park_assets.zig").staff(init);
    defer @import("game/missions/story.zig").unload();
    @import("game/advisers/adviser_assets.zig").load(init);
    defer @import("game/advisers/advisers.zig").unload();
    const rest = opts.args;
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[2], init.gpa, .limited(format.max_bytes));
    defer init.gpa.free(bytes);
    const input = try format.Capture.parse(bytes);
    if (input.kind == .legacy and opts.dest != null) return error.CaptureRequired;
    defer park.world.shutdown();
    try sim.loadMap(input, init.gpa);
    try park.jobs.start(init.io, opts.threads);
    const m = &park.world.get().map;
    switch (cmd) {
        .cell => {
            const x = try int(usize, rest[0]);
            const z = try int(usize, rest[1]);
            if (x >= m.n or z >= m.n) return error.OutsideMap;
            const n: usize = @intCast(m.n);
            const i = z * n + x;
            const v = z * (n + 1) + x;
            const f = m.flags[i];
            try out.print("CELL id={d} x={d} z={d} region={d} water={d} sea={d} path={d} road={d} track={d} bridge={d} bollard={d} built={d} tree={d} fence_x={d} fence_z={d} graph={d}\n", .{
                i,                                    x,                                    z,                                     m.region[i],         @intFromBool(f & park.map.WATER != 0),   m.sea[i],
                @intFromBool(f & park.map.PATH != 0), @intFromBool(f & park.map.ROAD != 0), @intFromBool(f & park.map.TRACK != 0), m.bridge[i],         @intFromBool(f & park.map.BOLLARD != 0), @intFromBool(f & park.map.BUILT != 0),
                m.tree[i],                            m.fence_h[i],                         m.fence_v[v],                          input.graph_version,
            });
        },
        .ground => {
            const x = try coord(rest[0]);
            const z = try coord(rest[1]);
            try out.print("GROUND x={d} z={d} terrain={d} walking={d} road={d} water={d}\n", .{
                x, z, m.heightAt(x, z), m.groundY(x, z), m.roadY(x, z), m.water_level,
            });
        },
        .route => {
            const kind = std.meta.stringToEnum(park.route.Kind, rest[0]) orelse return error.InvalidArguments;
            const weight = if (rest.len == 4) try int(u32, rest[3]) else 1;
            var search: routes.Search = .{};
            defer search.deinit();
            const path = try search.find(m, kind, try int(i64, rest[1]), try int(i64, rest[2]), weight);
            try out.print("ROUTE cells={d} expanded={d}", .{ path.len, search.expanded() });
            for (path) |id| try out.print(" {d}", .{id});
            try out.writeByte('\n');
        },
        .verify, .run, .pace, .inspect, .remove, .edit, .commands, .events, .trace, .buildings, .finance, .research, .advice, .reserve, .owner, .story, .survival, .scenario, .wildlife, .goals, .visitors, .operations, .prices => {
            if (cmd == .verify and input.kind != .save) {
                try verify(input, out, init.gpa);
            } else {
                var s = try Simulation.init(input, init.gpa);
                defer s.deinit();
                if (opts.seed) |seed| @import("integration/paritydiff/reseed.zig").apply(&s, seed);
                var crowd: crowding.Tally = .{};
                switch (cmd) {
                    .trace => {
                        try @import("integration/paritydiff/trace.zig").runFile(&s, init.io, rest[0], out);
                        if (opts.dest) |path| try s.saveTo(init.gpa, init.io, path);
                        return;
                    },
                    .goals => return @import("game/progression/progress.zig").inspect(&s, out),
                    .advice => return @import("game/advisers/advisers.zig").inspect(&s, out),
                    .reserve => return @import("game/survival/reserve.zig").inspect(&s, out),
                    .owner => return @import("game/player/owner.zig").inspect(&s, out),
                    .story => return @import("game/missions/story.zig").inspect(&s, out),
                    .survival => return @import("game/survival/survival.zig").inspect(&s, out),
                    .scenario => return @import("game/missions/scenario_cli.zig").inspect(&s, out),
                    .wildlife => return @import("game/wildlife/wildlife.zig").inspect(&s, out),
                    .research => return @import("game/research/research.zig").inspect(&s, out),
                    .finance => return @import("game/economy/economy.zig").inspect(&s, out),
                    .visitors => return @import("game/visitors/visitors.zig").inspect(&s, out),
                    .operations => return @import("game/staff/operations.zig").inspect(&s, out),
                    .prices => {
                        if (s.economy) |*e| return e.prices.inspect(s.catalog.?.data(), out);
                        return error.GeneratedParkRequired;
                    },
                    .buildings => return @import("game/buildings/construction.zig").inspect(&s, out),
                    .commands, .events => {
                        if (s.population == null) return error.CaptureRequired;
                        const count = try int(u32, rest[rest.len - 1]);
                        if (cmd == .commands) {
                            const script = try std.Io.Dir.cwd().readFileAlloc(init.io, rest[0], init.gpa, .limited(commands.max_document_bytes));
                            defer init.gpa.free(script);
                            try commands.load(&s, script);
                        }
                        s.output = out;
                        try s.flush();
                        for (0..count) |_| try s.step();
                        if (opts.dest) |path| try s.saveTo(init.gpa, init.io, path);
                        return;
                    },
                    .edit => {
                        const document = try std.Io.Dir.cwd().readFileAlloc(init.io, rest[0], init.gpa, .limited(edit.max_bytes));
                        defer init.gpa.free(document);
                        const changes = try std.json.parseFromSlice([]const edit.Action, init.gpa, document, .{});
                        defer changes.deinit();
                        try s.submit(.{ .edit = changes.value });
                        try out.print("EDIT count={d} graph={d} scenery={d}\n", .{ changes.value.len, s.input.graph_version, s.scenery.rows.len });
                    },
                    .run, .pace => try advance(&s, cmd, rest, if (opts.stats) &crowd else null),
                    .inspect, .remove => if (rest.len != 0) try resident(&s, cmd, rest, out),
                    .verify => {
                        const again = try s.checkpoint(init.gpa);
                        defer init.gpa.free(again);
                        if (!std.mem.eql(u8, bytes, again)) return error.CheckpointMismatch;
                        try out.writeAll("PASS checkpoint round trip\n");
                    },
                    else => unreachable,
                }
                if (opts.dest) |path| try s.saveTo(init.gpa, init.io, path);
                if (cmd == .inspect) try out.print("PARK source={s} cells={d} seed={d} speed={d} paused={} scenery={d}\n", .{
                    @tagName(input.kind), m.n, input.seed, s.time.speed, s.time.paused, s.scenery.rows.len,
                });
                if (cmd == .inspect) {
                    try out.print("COMMANDS pending={d} next_id={d}\n", .{ s.commands.count(), s.commands.next_id });
                    if (s.catalog) |*tables| try out.print("DEFINITIONS sha256={x} day_length={d} start_money={d}\n", .{
                        tables.digest, tables.data().settings.day_length, tables.data().settings.start_money,
                    });
                }
                try report(&s, out, init.gpa);
                if (opts.stats) {
                    const a = &s.dinosaur_stats;
                    try out.print("ACTIVITY guest_routes={d} decisions={d} dinosaur_routes={d} meals={d} meat_meals={d} hunts={d} kills={d} releases={d} drinks={d} rests={d} blocked={d} deaths={d}\n", .{
                        s.guest_routes, a.decisions, a.routes, a.meals, a.meat_meals, a.hunts, a.kills, a.releases, a.drinks, a.rests, a.blocked, a.deaths,
                    });
                    const g = park.animals.gait;
                    try out.print("GAIT forward={d} angled={d} sideways={d} backing={d} spinning={d} retreats={d} planned={d}\n", .{
                        g.forward.load(.monotonic), g.angled.load(.monotonic), g.sideways.load(.monotonic), g.backing.load(.monotonic), g.spinning.load(.monotonic), g.retreats.load(.monotonic), g.planned.load(.monotonic),
                    });
                    const n = @max(g.ticks.load(.monotonic), 1);
                    try out.print("SWAY ticks={d} flips={d} whips={d} pivots={d} nose_mean_mm_s={d} turn_change_mean_mrad_s2={d}\n", .{
                        g.ticks.load(.monotonic), g.flips.load(.monotonic), g.whips.load(.monotonic), g.pivots.load(.monotonic), g.nose_sum.load(.monotonic) / n, g.jerk_sum.load(.monotonic) / n,
                    });
                    try crowd.print(out);
                }
            }
        },
    }
    if (opts.stats) try out.print("JOBS threads={d} caller_chunks={d} worker_chunks={d}\n", .{
        park.jobs.threads, park.jobs.chunks_caller, park.jobs.chunks_helpers.load(.monotonic),
    });
}

pub fn main(init: std.process.Init) u8 {
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    run(init, &stdout.interface) catch |err| {
        if (err == error.InvalidArguments) {
            std.debug.print("{s}", .{usage});
        } else {
            std.debug.print("park: {s}\n", .{@errorName(err)});
        }
        return 1;
    };
    stdout.interface.flush() catch return 1;
    return 0;
}

test {
    _ = @import("ui/office/pinball_scores.zig");
    _ = commands;
    _ = edit;
    _ = island;
    _ = catalog;
    _ = pack;
    _ = resources;
    _ = format;
    _ = sim;
    _ = @import("world/world.zig");
    _ = routes;
    _ = guests;
    _ = dinos;
    _ = entities;
    _ = @import("game/simulation/population.zig");
    _ = @import("game/visitors/guest_routes.zig");
    _ = @import("game/dinosaurs/behavior.zig");
    _ = @import("saves/save.zig");
    _ = @import("integration/clock_test.zig");
}

test "simulator positional groups are all or nothing before flags" {
    const t = std.testing;
    _ = try options(.inspect, &.{"--stats"});
    _ = try options(.inspect, &.{ "guest", "4", "--threads", "1" });
    try t.expectError(error.InvalidArguments, options(.inspect, &.{"guest"}));
    try t.expectError(error.InvalidArguments, options(.inspect, &.{ "guest", "0", "1" }));
    _ = try options(.route, &.{ "bus", "0", "1" });
    _ = try options(.route, &.{ "bus", "0", "1", "5" });
    try t.expectError(error.InvalidArguments, options(.route, &.{ "bus", "0" }));
    try t.expectError(error.InvalidArguments, options(.route, &.{ "bus", "0", "1", "5", "6" }));
    try t.expectError(error.InvalidArguments, options(.inspect, &.{ "--save", "new" }));
    try t.expectError(error.InvalidArguments, options(.inspect, &.{ "--stats", "--stats" }));
    try t.expectError(error.InvalidArguments, options(.run, &.{ "5", "--threads" }));
}
