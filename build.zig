const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    // Compile the core as its own module. Relative imports cannot leave
    // this directory, and no host or game dependencies are provided.
    const core = b.createModule(.{
        .root_source_file = b.path("src/core/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const core_program = b.addTest(.{ .root_module = core });
    const core_tests = b.addRunArtifact(core_program);
    b.step("test-core", "Test the local core in isolation").dependOn(&core_tests.step);
    const park = b.createModule(.{
        .root_source_file = b.path("src/kernels/standalone.zig"),
        .target = target,
        .optimize = optimize,
    });
    const content = b.createModule(.{ .root_source_file = b.path("data/root.zig"), .target = target, .optimize = optimize });
    const root = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "content", .module = content }, .{ .name = "park", .module = park } },
    });
    const exe = b.addExecutable(.{ .name = "park", .root_module = root });
    b.installArtifact(exe);
    // The game converts 0.3 saves itself (Load park). This is the same
    // converter as a command line tool, kept out of the default install.
    const importer = b.addExecutable(.{
        .name = "import-park",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/import_park.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{ .{ .name = "content", .module = content }, .{ .name = "park", .module = park } },
        }),
    });
    b.step("importer", "Build the 0.3 save converter for the command line").dependOn(&b.addInstallArtifact(importer, .{}).step);
    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run a captured park").dependOn(&run.step);
    const tests = b.step("test", "Test the standalone world and its kernels");
    tests.dependOn(&core_tests.step);
    // The same test programs, left in PREFIX/test for tests/unit.py to share
    // out over several processes.
    const programs = b.step("test-programs", "Build the test programs without running them");
    installProgram(b, programs, core_program, "core");
    // Exercise UI input with the portable key and event code. No SDL
    // headers or graphics driver are required to run these tests.
    const unit = b.createModule(.{
        .root_source_file = b.path("src/unit.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "content", .module = content },                                                        .{ .name = "park", .module = park },
            .{ .name = "sdl", .module = b.createModule(.{ .root_source_file = b.path("src/web/sdl.zig") }) },
        },
    });
    unit.addCSourceFile(.{ .file = b.path("src/ui/clay/layout.c") });
    // The key comparison with Godot 0.3.1 (tools/inputdiff/README.md).
    for ([_][2][]const u8{
        .{ "inputdiff_godot", "tests/fixtures/inputdiff/godot-0.3.1.tsv" },
        .{ "inputdiff_accepted", "tests/fixtures/inputdiff/accepted.tsv" },
        .{ "inputdiff_known", "tests/fixtures/inputdiff/known.tsv" },
    }) |pair| unit.addAnonymousImport(pair[0], .{ .root_source_file = b.path(pair[1]) });
    // The Godot host's slot table (src/godot/model_slots.zig) needs nothing but std.
    const slots = b.createModule(.{ .root_source_file = b.path("src/godot/model_slots.zig"), .target = target, .optimize = optimize });
    // So does its ground cover visibility (src/godot/terrain_vis.zig).
    const cover = b.createModule(.{ .root_source_file = b.path("src/godot/terrain_vis.zig"), .target = target, .optimize = optimize });
    for ([_]*std.Build.Module{ park, content, unit, slots, cover }, [_][]const u8{ "park", "content", "game", "slots", "cover" }) |mod, name| {
        const artifact = b.addTest(.{ .root_module = mod });
        tests.dependOn(&b.addRunArtifact(artifact).step);
        installProgram(b, programs, artifact, name);
    }
    const keys = b.addTest(.{ .root_module = unit, .filters = &.{"input diff"} });
    b.step("test-inputdiff", "Compare every key in every player state with Godot 0.3.1").dependOn(&b.addRunArtifact(keys).step);
    const looks = b.addTest(.{ .root_module = unit, .filters = &.{"interface diff"} });
    // It reads its fixtures and the stored showcase at run time: run it every time.
    const looks_run = b.addRunArtifact(looks);
    looks_run.has_side_effects = true;
    b.step("test-uidiff", "Compare every interface element of every view with Godot 0.3.1").dependOn(&looks_run.step);
    const parity = b.addTest(.{ .root_module = unit, .filters = &.{"parity diff"} });
    b.step("test-paritydiff", "Compare deterministic paritydiff scenarios with Godot 0.3.1").dependOn(&b.addRunArtifact(parity).step);

    // The 0.5.0 trial: the game as a Godot GDExtension drawn by godot/.
    // No SDL: the browser's event bridge stands in (src/web/sdl.zig).
    const host = b.createModule(.{
        .root_source_file = b.path("src/godot.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        // -Dstrip=true drops debug info: about a fifth less LLVM time
        // (tools/godot.sh does it for play builds, docs/build-speed.md).
        .strip = b.option(bool, "strip", "Build the Godot host without debug info") orelse null,
        .imports = &.{
            .{ .name = "content", .module = content },                                                                                                .{ .name = "park", .module = park },
            .{ .name = "sdl", .module = b.createModule(.{ .root_source_file = b.path("src/web/sdl.zig"), .target = target, .optimize = optimize }) },
        },
    });
    host.addCSourceFile(.{ .file = b.path("src/ui/clay/layout.c") });
    // A Debug host builds in seconds but would take over a minute to unpack
    // the models. That part stays optimized (src/host_codec.zig).
    if (optimize == .debug) host.addObject(b.addObject(.{ .name = "dinopark_codec", .root_module = b.createModule(.{
        .root_source_file = b.path("src/host_codec.zig"),
        .target = target,
        .optimize = .fast,
        .link_libc = true,
        .pic = true,
        .strip = true,
    }) }));
    // -Dtracy=true links the Tracy profiler client (docs/profiling.md).
    // Desktop Godot host only: the default build has no Tracy code.
    const tracy = b.option(bool, "tracy", "Build the Godot host with Tracy profiler zones (docs/profiling.md)") orelse false;
    if (tracy) {
        host.root_source_file = b.path("src/godot_traced.zig");
        host.link_libcpp = true;
        host.addCSourceFile(.{
            // TracyClient.cpp behind src/trace/platform.hpp: the C allocator,
            // so Godot can dlopen the library.
            .file = b.path("src/trace/client.cpp"),
            .flags = &.{
                "-DTRACY_ENABLE",         "-DTRACY_ON_DEMAND",    "-DTRACY_MANUAL_LIFETIME",  "-DTRACY_DELAYED_INIT",
                // Listen on this computer only, never announce the game on
                // the network, and leave crash handling to Godot.
                "-DTRACY_ONLY_LOCALHOST", "-DTRACY_NO_BROADCAST", "-DTRACY_NO_CRASH_HANDLER", "-fno-sanitize=undefined",
                "-std=c++17",
            },
        });
    }
    const extension = b.addLibrary(.{ .name = "dinopark_host", .linkage = .dynamic, .root_module = host });
    // A Tracy function declared in src/kernels/trace.zig but missing from the
    // vendored client fails here, not when Godot loads the library.
    if (tracy) extension.linker_allow_shlib_undefined = false;
    const place = b.addInstallFileWithDir(extension.getEmittedBin(), .{ .custom = "../godot/bin" }, "libdinopark_host.linux.x86_64.so");
    b.step("godot", "Build the Godot host library into godot/bin").dependOn(&place.step);

    // The pack trainer (tools/training/README.md): the simulation as a C
    // library for Python. No other build includes it.
    const training = b.addLibrary(.{ .name = "pack_arena", .linkage = .dynamic, .root_module = b.createModule(.{
        .root_source_file = b.path("src/training.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .strip = optimize != .debug,
        .imports = &.{ .{ .name = "content", .module = content }, .{ .name = "park", .module = park } },
    }) });
    b.step("training", "Build the pack hunting arena for tools/training").dependOn(&b.addInstallArtifact(training, .{}).step);

    // view.sh prepares bindings and shaders under a content-addressed SDK
    // directory. Keep that optional dependency out of all headless builds.
    if (b.option(std.Build.LazyPath, "viewer-sdk", "Prepared SDL3 and shader directory")) |sdk| {
        const sdl = b.createModule(.{ .root_source_file = sdk.path(b, "sdl.zig") });
        const view = b.createModule(.{
            .root_source_file = b.path("src/view.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "content", .module = content }, .{ .name = "park", .module = park },
                .{ .name = "sdl", .module = sdl },
            },
        });
        const lib = sdk.path(b, "lib");
        view.addCSourceFile(.{ .file = b.path("src/ui/clay/layout.c") });
        view.addLibraryPath(lib);
        view.addRPath(lib);
        view.linkSystemLibrary("SDL3", .{ .use_pkg_config = .no });
        const viewer = b.addExecutable(.{ .name = "park-view", .root_module = view });
        const install = b.addInstallArtifact(viewer, .{});
        b.step("viewer", "Build the SDL3 viewer").dependOn(&install.step);
    }
}

fn installProgram(b: *std.Build, step: *std.Build.Step, program: *std.Build.Step.Compile, name: []const u8) void {
    step.dependOn(&b.addInstallArtifact(program, .{
        .dest_dir = .{ .override = .{ .custom = "test" } },
        .dest_sub_path = name,
    }).step);
}
