//! Standalone WebAssembly fixture for tests/web_input.mjs. Only the test
//! imports both SDL adapters. No native library or browser globals are used.
const std = @import("std");
const desktop = @import("desktop");
const web = @import("web");
const bindings = @import("bindings");

const keys = blk: {
    @setEvalBranchQuota(500_000);
    for (std.meta.declarations(web)) |name| {
        if (!std.mem.startsWith(u8, name, "SDLK_")) continue;
        if (@field(web, name) != @field(desktop, name) or bindings.keyName(@field(web, name)).len == 0)
            @compileError("Unsupported or mismatched web key " ++ name);
    }
    // The browser translates the entire bindable keyboard, including
    // keypad and punctuation codes that have no hard-wired game action.
    var rows: []const u8 = "";
    for (std.meta.declarations(desktop)) |name| {
        if (!std.mem.startsWith(u8, name, "SDLK_")) continue;
        const code = @field(desktop, name);
        const label = bindings.keyName(code);
        if (label.len == 0) continue;
        rows = rows ++ std.fmt.comptimePrint("{s}\t{d}\t{s}\n", .{ name[5..], code, label });
    }
    break :blk rows ++ "\x00";
};

export fn fixture() [*]const u8 {
    return keys.ptr;
}

// Exercise real overrides on the browser target, including normalization
// and reserved keys. Return zero only for a rejected binding.
var set: bindings.Set = .{};
export fn bind(code: u32, descend: bool) u32 {
    const action: bindings.Id = if (descend) .descend else .breath;
    set.bind(action, code) catch return 0;
    return set.entries[@backingInt(action)][0];
}

export fn descends(code: u32) bool {
    return set.hit(.descend, code);
}
