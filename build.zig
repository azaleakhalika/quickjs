//! Zig build script for quickjs-ng.
//!
//! This package exposes:
//!   - module "quickjs":   Zig bindings generated from the C headers
//!   - artifact "quickjs": the static C library
//!
//! Steps:
//!   zig build         Build the static library
//!   zig build exe     Build the `qjs` and `qjsc` executables
//!   zig build run     Run `qjs`
//!   zig build test    Test the bindings and the `qjs` executable

const std = @import("std");
const Translator = @import("translate_c").Translator;

/// Core engine sources, relative to the upstream root.
const lib_sources: []const []const u8 = &.{
    "quickjs.c",
    "libregexp.c",
    "libunicode.c",
    "dtoa.c",
};

/// Compiler flags shared by every C source file.
const cflags: []const []const u8 = &.{
    "-std=gnu11",
    "-funsigned-char",
    "-Wno-implicit-fallthrough",
    "-Wno-sign-compare",
    "-Wno-missing-field-initializers",
    "-Wno-unused-parameter",
    "-Wno-unused-but-set-variable",
    "-Wno-array-bounds",
    "-Wno-format-truncation",
};

const Config = struct {
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    upstream: *std.Build.Dependency,
    stdlib: bool,
};

pub fn build(b: *std.Build) void {
    const config: Config = .{
        .target = b.standardTargetOptions(.{}),
        .optimize = b.standardOptimizeOption(.{}),
        .upstream = b.dependency("quickjs", .{}),
        .stdlib = b.option(bool, "stdlib", "Include quickjs-libc in the library (default: true)") orelse true,
    };

    const lib = buildLib(b, config);
    const mod = buildModule(b, config, lib);
    const qjs = buildExe(b, config, lib);
    buildTests(b, config, mod, qjs);
}

/// Creates a C module with the settings shared by the library and executables.
fn createCModule(b: *std.Build, config: Config) *std.Build.Module {
    const mod = b.createModule(.{
        .target = config.target,
        .optimize = config.optimize,
        .link_libc = true,
        // Keep Zig's C sanitizer from trapping inside upstream code.
        .sanitize_c = .off,
    });
    mod.addIncludePath(config.upstream.path("."));
    mod.addCMacro("_GNU_SOURCE", "1");
    mod.addCMacro("QUICKJS_NG_BUILD", "1");

    switch (config.target.result.os.tag) {
        .windows => {
            mod.addCMacro("WIN32_LEAN_AND_MEAN", "1");
            mod.addCMacro("_WIN32_WINNT", "0x0601");
        },
        .linux => {
            mod.linkSystemLibrary("m", .{});
            mod.linkSystemLibrary("dl", .{});
        },
        .wasi => {
            mod.addCMacro("_WASI_EMULATED_PROCESS_CLOCKS", "1");
            mod.addCMacro("_WASI_EMULATED_SIGNAL", "1");
            mod.linkSystemLibrary("wasi-emulated-process-clocks", .{});
            mod.linkSystemLibrary("wasi-emulated-signal", .{});
        },
        else => {},
    }
    return mod;
}

fn addSources(mod: *std.Build.Module, config: Config, files: []const []const u8) void {
    mod.addCSourceFiles(.{
        .root = config.upstream.path("."),
        .files = files,
        .flags = cflags,
    });
}

/// Builds and installs the static library and its public headers.
fn buildLib(b: *std.Build, config: Config) *std.Build.Step.Compile {
    const mod = createCModule(b, config);
    addSources(mod, config, lib_sources);
    if (config.stdlib) addSources(mod, config, &.{"quickjs-libc.c"});

    const lib = b.addLibrary(.{
        .name = "quickjs",
        .linkage = .static,
        .root_module = mod,
    });
    lib.installHeader(config.upstream.path("quickjs.h"), "quickjs.h");
    if (config.stdlib) {
        lib.installHeader(config.upstream.path("quickjs-libc.h"), "quickjs-libc.h");
    }
    b.installArtifact(lib);
    return lib;
}

/// Exposes the translated C API as the public "quickjs" module.
fn buildModule(b: *std.Build, config: Config, lib: *std.Build.Step.Compile) *std.Build.Module {
    const translate_c = b.dependency("translate_c", .{});
    const translator: Translator = .init(translate_c, .{
        .c_source_file = config.upstream.path(if (config.stdlib) "quickjs-libc.h" else "quickjs.h"),
        .target = config.target,
        .optimize = config.optimize,
    });
    translator.addIncludePath(config.upstream.path("."));

    const mod = b.addModule("quickjs", .{
        .root_source_file = translator.output_file,
        .target = config.target,
        .optimize = config.optimize,
        .link_libc = true,
    });
    // The generated code relies on translate-c's helper modules.
    const imports = translator.mod.import_table;
    for (imports.keys(), imports.values()) |name, imported| {
        mod.addImport(name, imported);
    }
    mod.linkLibrary(lib);
    return mod;
}

/// Creates one executable linked against the library.
fn addExe(
    b: *std.Build,
    config: Config,
    lib: *std.Build.Step.Compile,
    name: []const u8,
    sources: []const []const u8,
) *std.Build.Step.Compile {
    const mod = createCModule(b, config);
    addSources(mod, config, sources);
    // The executables always need quickjs-libc.
    if (!config.stdlib) addSources(mod, config, &.{"quickjs-libc.c"});
    mod.linkLibrary(lib);

    const exe = b.addExecutable(.{ .name = name, .root_module = mod });
    if (config.target.result.os.tag == .windows) {
        exe.stack_size = 8 * 1024 * 1024;
    }
    return exe;
}

/// Registers the `exe` and `run` steps. Returns `qjs` for testing.
fn buildExe(b: *std.Build, config: Config, lib: *std.Build.Step.Compile) *std.Build.Step.Compile {
    const qjs = addExe(b, config, lib, "qjs", &.{ "qjs.c", "gen/repl.c", "gen/standalone.c" });

    qjs.rdynamic = true;
    const qjsc = addExe(b, config, lib, "qjsc", &.{"qjsc.c"});

    const exe_step = b.step("exe", "Build the qjs and qjsc executables");
    exe_step.dependOn(&b.addInstallArtifact(qjs, .{}).step);
    exe_step.dependOn(&b.addInstallArtifact(qjsc, .{}).step);

    const run = b.addRunArtifact(qjs);
    run.addPassthruArgs();
    b.step("run", "Run qjs").dependOn(&run.step);

    return qjs;
}

fn buildTests(
    b: *std.Build,
    config: Config,
    mod: *std.Build.Module,
    qjs: *std.Build.Step.Compile,
) void {
    const tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("quickjs_test.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "quickjs", .module = mod },
            },
        }),
    });

    const smoke = b.addRunArtifact(qjs);
    smoke.addArgs(&.{ "-e", "console.log(1 + 2)" });
    smoke.expectStdOutEqual(if (config.target.result.os.tag == .windows) "3\r\n" else "3\n");

    const test_step = b.step("test", "Run all tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    test_step.dependOn(&smoke.step);
}
