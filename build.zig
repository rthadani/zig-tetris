const std = @import("std");

// Return an SDK path whose libSystem.B.tbd exports arm64-macos symbols.
// macOS 26 SDK only exports arm64e-macos, which Zig 0.15's self-hosted
// linker does not accept for arm64 targets.  MacOSX15.4.sdk (or any 15.x
// SDK) exports arm64-macos and links correctly.
//
// Strategy (in priority order):
//  1. SDKROOT env var, if already pointing at a 15.x SDK
//  2. /Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk (fixed path)
//  3. null (caller must cope)
fn findSdk(b: *std.Build) ?[]const u8 {
    // Prefer an explicit env override that names a 15.x SDK.
    if (b.graph.environ_map.get("SDKROOT")) |sr| {
        if (std.mem.indexOf(u8, sr, "15") != null or
            std.mem.indexOf(u8, sr, "14") != null or
            std.mem.indexOf(u8, sr, "13") != null)
        {
            return sr;
        }
    }

    // Hard-coded fallback: MacOSX15.4.sdk is present on this machine and
    // its libSystem.B.tbd includes arm64-macos.
    const sdk15 = "/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk";
    if (std.Io.Dir.accessAbsolute(b.graph.io, sdk15 ++ "/usr/lib/libSystem.B.tbd", .{})) |_| {
        return sdk15;
    } else |_| {}

    return null;
}

pub fn build(b: *std.Build) void {
    // Default to the host target so `zig build` works on Linux, macOS, etc.
    // without requiring a cross-compile toolchain.
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // The SDK shim is only relevant when targeting macOS — Linux uses the
    // system libc/headers picked up by zig directly.
    const sdk_path: ?[]const u8 = if (target.result.os.tag == .macos) findSdk(b) else null;

    const root_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    const exe = b.addExecutable(.{
        .name = "zig-tetris",
        .root_module = root_module,
    });
    if (sdk_path) |sdk| {
        // Use cwd_relative with absolute paths — Zig passes them straight to
        // the linker as -L flags, letting it find the arm64-macos TBD stubs.
        root_module.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/usr/lib", .{sdk}) });
        root_module.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/usr/include", .{sdk}) });
    }

    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());

    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);

    const test_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    const unit_tests = b.addTest(.{
        .root_module = test_module,
    });
    if (sdk_path) |sdk| {
        test_module.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/usr/lib", .{sdk}) });
        test_module.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/usr/include", .{sdk}) });
    }

    const run_unit_tests = b.addRunArtifact(unit_tests);

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_unit_tests.step);
}
