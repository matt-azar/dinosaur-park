const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const park = b.createModule(.{
        .root_source_file = b.path("../native/src/standalone.zig"),
        .target = target,
        .optimize = optimize,
    });
    const root = b.createModule(.{
        .root_source_file = b.path("main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "park", .module = park }},
    });
    const exe = b.addExecutable(.{ .name = "park", .root_module = root });
    b.installArtifact(exe);
    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run a captured park").dependOn(&run.step);
    const tests = b.step("test", "Test the standalone world and its kernels");
    for ([_]*std.Build.Module{ park, root }) |mod| {
        const artifact = b.addTest(.{ .root_module = mod });
        tests.dependOn(&b.addRunArtifact(artifact).step);
    }
}
