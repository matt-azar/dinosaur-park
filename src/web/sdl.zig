//! Browser event bridge for the common viewer. Use the same keycode and
//! modifier numbers so preferences and physical bindings stay meaningful.
//! No native window, threads, SDL binary or Emscripten runtime is required.
const std = @import("std");

pub const SDLK_0: u32 = 0x00000030;
pub const SDLK_1: u32 = 0x00000031;
pub const SDLK_2: u32 = 0x00000032;
pub const SDLK_3: u32 = 0x00000033;
pub const SDLK_4: u32 = 0x00000034;
pub const SDLK_5: u32 = 0x00000035;
pub const SDLK_6: u32 = 0x00000036;
pub const SDLK_7: u32 = 0x00000037;
pub const SDLK_8: u32 = 0x00000038;
pub const SDLK_A: u32 = 0x00000061;
pub const SDLK_B: u32 = 0x00000062;
pub const SDLK_BACKSPACE: u32 = 0x00000008;
pub const SDLK_C: u32 = 0x00000063;
pub const SDLK_CAPSLOCK: u32 = 0x40000039;
pub const SDLK_D: u32 = 0x00000064;
pub const SDLK_DELETE: u32 = 0x0000007f;
pub const SDLK_DOWN: u32 = 0x40000051;
pub const SDLK_E: u32 = 0x00000065;
pub const SDLK_END: u32 = 0x4000004d;
pub const SDLK_EQUALS: u32 = 0x0000003d;
pub const SDLK_ESCAPE: u32 = 0x0000001b;
pub const SDLK_F: u32 = 0x00000066;
pub const SDLK_F1: u32 = 0x4000003a;
pub const SDLK_F2: u32 = 0x4000003b;
pub const SDLK_F3: u32 = 0x4000003c;
pub const SDLK_F4: u32 = 0x4000003d;
pub const SDLK_F5: u32 = 0x4000003e;
pub const SDLK_F6: u32 = 0x4000003f;
pub const SDLK_F7: u32 = 0x40000040;
pub const SDLK_F8: u32 = 0x40000041;
pub const SDLK_F9: u32 = 0x40000042;
pub const SDLK_G: u32 = 0x00000067;
pub const SDLK_H: u32 = 0x00000068;
pub const SDLK_HOME: u32 = 0x4000004a;
pub const SDLK_I: u32 = 0x00000069;
pub const SDLK_J: u32 = 0x0000006a;
pub const SDLK_K: u32 = 0x0000006b;
pub const SDLK_KP_ENTER: u32 = 0x40000058;
pub const SDLK_KP_MINUS: u32 = 0x40000056;
pub const SDLK_KP_PLUS: u32 = 0x40000057;
pub const SDLK_L: u32 = 0x0000006c;
pub const SDLK_LALT: u32 = 0x400000e2;
pub const SDLK_LCTRL: u32 = 0x400000e0;
pub const SDLK_LEFT: u32 = 0x40000050;
pub const SDLK_LSHIFT: u32 = 0x400000e1;
pub const SDLK_M: u32 = 0x0000006d;
pub const SDLK_MINUS: u32 = 0x0000002d;
pub const SDLK_N: u32 = 0x0000006e;
pub const SDLK_O: u32 = 0x0000006f;
pub const SDLK_P: u32 = 0x00000070;
pub const SDLK_PAGEDOWN: u32 = 0x4000004e;
pub const SDLK_PAGEUP: u32 = 0x4000004b;
pub const SDLK_PERIOD: u32 = 0x0000002e;
pub const SDLK_PLUS: u32 = 0x0000002b;
pub const SDLK_Q: u32 = 0x00000071;
pub const SDLK_R: u32 = 0x00000072;
pub const SDLK_RALT: u32 = 0x400000e6;
pub const SDLK_RCTRL: u32 = 0x400000e4;
pub const SDLK_RETURN: u32 = 0x0000000d;
pub const SDLK_RIGHT: u32 = 0x4000004f;
pub const SDLK_RSHIFT: u32 = 0x400000e5;
pub const SDLK_S: u32 = 0x00000073;
pub const SDLK_SPACE: u32 = 0x00000020;
pub const SDLK_T: u32 = 0x00000074;
pub const SDLK_TAB: u32 = 0x00000009;
pub const SDLK_U: u32 = 0x00000075;
pub const SDLK_UP: u32 = 0x40000052;
pub const SDLK_V: u32 = 0x00000076;
pub const SDLK_W: u32 = 0x00000077;
pub const SDLK_X: u32 = 0x00000078;
pub const SDLK_Y: u32 = 0x00000079;
pub const SDLK_Z: u32 = 0x0000007a;
pub const SDL_KMOD_CTRL = 0x00c0;
pub const SDL_KMOD_ALT = 0x0300;
pub const SDL_KMOD_GUI = 0x0c00;
pub const SDL_KMOD_SHIFT = 3;
pub const SDL_BUTTON_LEFT = 1;
pub const SDL_BUTTON_MIDDLE = 2;
pub const SDL_BUTTON_RIGHT = 3;
pub const SDL_BUTTON_LMASK = 1;
pub const SDL_SCANCODE_UNKNOWN = 0;
pub const SDL_MOUSEWHEEL_FLIPPED = 1;
pub const SDL_WINDOW_MINIMIZED = 1;
pub const SDL_WINDOW_INPUT_FOCUS = 2;

pub const SDL_EVENT_KEY_UP = 0;
pub const SDL_EVENT_KEY_DOWN = 1;
pub const SDL_EVENT_MOUSE_MOTION = 2;
pub const SDL_EVENT_MOUSE_BUTTON_DOWN = 3;
pub const SDL_EVENT_MOUSE_BUTTON_UP = 4;
pub const SDL_EVENT_MOUSE_WHEEL = 5;
pub const SDL_EVENT_WINDOW_FOCUS_LOST = 6;
pub const SDL_EVENT_TEXT_INPUT = 7;
pub const SDL_EVENT_DROP_FILE = 8;
pub const SDL_EVENT_USER = 9;
pub const SDL_EVENT_QUIT = 10;
pub const SDL_EVENT_WINDOW_CLOSE_REQUESTED = 11;
pub const SDL_EVENT_FINGER_DOWN = 12;
pub const SDL_EVENT_FINGER_MOTION = 13;
pub const SDL_EVENT_FINGER_UP = 14;
pub const SDL_EVENT_FINGER_CANCELED = 15;
pub const SDL_EVENT_PINCH_UPDATE = 16;
pub const SDL_TOUCH_MOUSEID = std.math.maxInt(u32);
pub const SDL_MOUSE_TOUCHID = std.math.maxInt(u64);
pub const SDL_Window = struct {
    width: c_int = 1,
    height: c_int = 1,
    relative: bool = false,
    typing: bool = false,
};
pub const SDL_Event = struct {
    type: u32,
    key: struct { key: u32 = 0, repeat: bool = false } = .{},
    text: struct { text: [*c]const u8 = null } = .{},
    drop: struct { data: [*c]const u8 = null } = .{},
    user: struct { type: u32 = 0, data1: ?*anyopaque = null } = .{},
    tfinger: struct { fingerID: u64 = 0, touchID: u64 = 0, x: f32 = 0, y: f32 = 0 } = .{},
    pinch: struct { scale: f32 = 1 } = .{},
    wheel: struct { x: f32 = 0, y: f32 = 0, direction: u32 = 0 } = .{},
    motion: struct { which: u32 = 0, x: f32 = 0, y: f32 = 0, xrel: f32 = 0, yrel: f32 = 0 } = .{},
    button: struct { which: u32 = 0, button: u8 = 0, x: f32 = 0, y: f32 = 0 } = .{},
    mods: u16 = 0,
};
pub const SDL_DialogFileFilter = struct { name: []const u8, pattern: []const u8 };
pub const SDL_GPUDevice = struct {};
pub const SDL_GPUTextureFormat = u32;
pub const SDL_GPUGraphicsPipeline = struct {};
pub const SDL_GPUCommandBuffer = struct {};
pub const SDL_GPUTransferBuffer = opaque {};
pub const SDL_GPUBuffer = opaque {};
pub const SDL_GPUTexture = opaque {};
pub const SDL_GPUSampler = struct { clamp: bool = false };
pub const SDL_GPUSampleCount = u32;
pub const SDL_GPU_SAMPLECOUNT_1 = 1;
pub const SDL_GPUTextureSamplerBinding = struct { texture: ?*SDL_GPUTexture, sampler: *SDL_GPUSampler };

pub var window: SDL_Window = .{};
var keyboard: [512]bool = @splat(false);
var modifiers: u16 = 0;
var buttons: u32 = 0;
var queue: [256]SDL_Event = undefined;
// Ordinary fields fit a briefing. Share the same memory across queued events
// so pasting a layout can borrow 32 KiB without reserving 32 KiB per slot.
pub const text_capacity = 640;
var texts: [queue.len * (text_capacity + 1)]u8 = undefined;
var text_used: usize = 0;

pub fn availableText() usize {
    if (last -% first >= queue.len) return 0;
    return (texts.len - (if (first == last) @as(usize, 0) else text_used)) -| 1;
}

var first: usize = 0;
var last: usize = 0;
var clipboard: [4096:0]u8 = @splat(0);

// The page's functions, or the same five from the Godot host (src/godot.zig).
const godot_host = !@import("builtin").cpu.arch.isWasm() and @hasDecl(@import("root"), "godot_host");
const host = if (godot_host) @import("root").sdl_host else struct {
    extern "browser" fn clock() f64;
    extern "browser" fn focused() bool;
    extern "browser" fn capture(value: bool) void;
    extern "browser" fn copy(text: [*]const u8, len: usize) bool;
    extern "browser" fn chooseFile() void;
    extern "browser" fn releaseMesh(value: *SDL_GPUBuffer) void;
};
const clock = host.clock;
const focused = host.focused;
const capture = host.capture;
const copy = host.copy;
const chooseFile = host.chooseFile;
pub fn SDL_GetTicksNS() u64 {
    if (@import("builtin").is_test) return @intCast(std.Io.Clock.awake.now(std.testing.io).toNanoseconds());
    return @intFromFloat(clock() * 1e6);
}
pub fn SDL_Delay(_: u32) void {}
pub fn SDL_GetWindowFlags(_: *SDL_Window) u32 {
    if (@import("builtin").is_test) return SDL_WINDOW_INPUT_FOCUS;
    return if (focused()) SDL_WINDOW_INPUT_FOCUS else 0;
}
pub fn SDL_GetWindowSize(w: *SDL_Window, width: *c_int, height: *c_int) bool {
    width.* = w.width;
    height.* = w.height;
    return true;
}
pub const SDL_GetWindowSizeInPixels = SDL_GetWindowSize;
pub fn SDL_StartTextInput(w: *SDL_Window) bool {
    w.typing = true;
    return true;
}
pub fn SDL_StopTextInput(w: *SDL_Window) bool {
    w.typing = false;
    return true;
}
pub fn SDL_TextInputActive(w: *SDL_Window) bool {
    return w.typing;
}
pub fn SDL_GetWindowRelativeMouseMode(w: *SDL_Window) bool {
    return w.relative;
}
pub fn SDL_SetWindowRelativeMouseMode(w: *SDL_Window, value: bool) bool {
    w.relative = value;
    // Native CPU tests run the frame loop without a page to capture the pointer.
    if (!@import("builtin").is_test) capture(value);
    return true;
}
pub fn SDL_WarpMouseInWindow(_: *SDL_Window, _: f32, _: f32) void {}
pub fn SDL_GetScancodeFromKey(code: u32, _: ?*u16) usize {
    if (code < 128) return code;
    if (code & 0xffffff00 == 0x40000000) return 256 + (code & 255);
    return 0;
}
pub fn SDL_GetKeyboardState(_: ?*c_int) [*]const bool {
    return &keyboard;
}
pub fn SDL_GetModState() u16 {
    return modifiers;
}
pub fn SDL_GetMouseState(_: ?*f32, _: ?*f32) u32 {
    return buttons;
}
pub fn SDL_PollEvent(ev: *SDL_Event) bool {
    if (first == last) return false;
    ev.* = queue[first % queue.len];
    modifiers = ev.mods;
    first +%= 1;
    return true;
}
pub fn SDL_ShowOpenFileDialog(_: anytype, _: ?*anyopaque, _: ?*SDL_Window, _: [*]const SDL_DialogFileFilter, _: c_int, _: ?[*:0]const u8, _: bool) void {
    if (!@import("builtin").is_test) chooseFile();
}
pub fn SDL_GetClipboardText() [*c]u8 {
    return &clipboard;
}
pub fn SDL_SetClipboardText(value: [*:0]const u8) bool {
    const s = std.mem.span(value);
    const n = @min(s.len, clipboard.len);
    @memcpy(clipboard[0..n], s[0..n]);
    clipboard[n] = 0;
    if (@import("builtin").is_test) return n == s.len;
    return copy(value, s.len);
}
pub fn SDL_free(_: anytype) void {}
pub fn event(kind: u32, code: u32, mods: u16, x: f32, y: f32, dx: f32, dy: f32, repeat: bool, str: []const u8) void {
    const index = last % queue.len;
    modifiers = mods;
    if (kind == 0 or kind == SDL_EVENT_KEY_DOWN) {
        const sc = SDL_GetScancodeFromKey(code, null);
        if (sc != 0) keyboard[sc] = kind != 0;
        if (kind == 0) return;
    } else if (kind == SDL_EVENT_WINDOW_FOCUS_LOST) {
        keyboard = @splat(false);
        buttons = 0;
    } else if (kind == SDL_EVENT_MOUSE_BUTTON_DOWN or kind == SDL_EVENT_MOUSE_BUTTON_UP) {
        if (code < 1 or code > 5) return;
        const mask = @as(u32, 1) << @intCast(code - 1);
        if (kind == SDL_EVENT_MOUSE_BUTTON_DOWN) buttons |= mask else buttons &= ~mask;
    }
    if (last -% first >= queue.len) return;
    if (kind == SDL_EVENT_MOUSE_MOTION and first != last) {
        const prior = &queue[(last -% 1) % queue.len];
        if (prior.type == kind and prior.mods == mods) {
            prior.motion.x = x;
            prior.motion.y = y;
            prior.motion.xrel += dx;
            prior.motion.yrel += dy;
            return;
        }
    }
    var v = SDL_Event{ .type = kind, .mods = mods };
    switch (kind) {
        SDL_EVENT_KEY_DOWN => v.key = .{ .key = code, .repeat = repeat },
        SDL_EVENT_MOUSE_MOTION => v.motion = .{ .x = x, .y = y, .xrel = dx, .yrel = dy },
        SDL_EVENT_MOUSE_BUTTON_UP, SDL_EVENT_MOUSE_BUTTON_DOWN => v.button = .{ .x = x, .y = y, .button = @intCast(code) },
        SDL_EVENT_MOUSE_WHEEL => v.wheel = .{ .x = x, .y = y },
        SDL_EVENT_FINGER_DOWN, SDL_EVENT_FINGER_UP, SDL_EVENT_FINGER_MOTION, SDL_EVENT_FINGER_CANCELED => v.tfinger = .{ .fingerID = code, .touchID = 1, .x = x, .y = y },
        SDL_EVENT_PINCH_UPDATE => v.pinch.scale = y,
        SDL_EVENT_TEXT_INPUT, SDL_EVENT_DROP_FILE => {
            // Browsers enqueue synchronously between frames. Pointers remain
            // valid through the poll that consumes the last event in a batch.
            if (first == last) text_used = 0;
            if (str.len >= texts.len - text_used) return;
            const slot = texts[text_used..][0 .. str.len + 1];
            @memcpy(slot[0..str.len], str);
            slot[str.len] = 0;
            text_used += slot.len;
            const payload = slot[0..str.len :0].ptr;
            if (kind == SDL_EVENT_TEXT_INPUT) v.text.text = payload else v.drop.data = payload;
        },
        SDL_EVENT_WINDOW_FOCUS_LOST => {},
        else => return,
    }
    queue[index] = v;
    last +%= 1;
}
test "queued layout pastes and dropped saves retain independent UTF-8 payloads" {
    defer {
        first = 0;
        last = 0;
        text_used = 0;
    }
    const before = availableText();
    const spaces: [32765]u8 = @splat(' ');
    const layout = "[\n" ++ spaces ++ "]";
    var v: SDL_Event = undefined;
    for (0..2) |_| {
        for (0..5) |_| event(SDL_EVENT_TEXT_INPUT, 0, 0, 0, 0, 0, 0, false, layout);
        try std.testing.expect(availableText() < layout.len);
        event(SDL_EVENT_TEXT_INPUT, 0, 0, 0, 0, 0, 0, false, layout);
        event(SDL_EVENT_DROP_FILE, 0, 0, 0, 0, 0, 0, false, "Île.save");
        for (0..5) |_| {
            try std.testing.expect(SDL_PollEvent(&v));
            try std.testing.expectEqualStrings(layout, std.mem.span(v.text.text));
        }
        event(SDL_EVENT_TEXT_INPUT, 0, 0, 0, 0, 0, 0, false, "ß");
        try std.testing.expect(SDL_PollEvent(&v));
        try std.testing.expectEqualStrings("Île.save", std.mem.span(v.drop.data));
        try std.testing.expect(SDL_PollEvent(&v));
        try std.testing.expectEqualStrings("ß", std.mem.span(v.text.text));
        try std.testing.expect(!SDL_PollEvent(&v));
        try std.testing.expectEqual(before, availableText());
    }
}

pub fn SDL_ReleaseGPUBuffer(_: *SDL_GPUDevice, value: *SDL_GPUBuffer) void {
    host.releaseMesh(value);
}
pub fn SDL_ReleaseGPUTransferBuffer(_: *SDL_GPUDevice, _: *SDL_GPUTransferBuffer) void {
    unreachable;
}
