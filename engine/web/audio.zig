//! The shared mixer produces short interleaved stereo blocks. The host
//! schedules them on the browser's clock after the first user gesture.
const mix = @import("../src/presentation/audio/mixer.zig");
const Bank = @import("../src/presentation/audio/library.zig").Bank;
pub const SDL_GetTicksNS = @import("sdl").SDL_GetTicksNS;
var current: ?*Device = null;
var block: [4096 * 2]f32 = undefined;
pub const Device = struct {
    mixer: mix.Mixer = .{},
    bank: *const Bank,
    pub fn open(self: *Device, bank: *const Bank) !void {
        self.* = .{ .bank = bank };
        self.mixer.frame.settings.mute = true;
        current = self;
    }
    pub fn close(_: *Device) void {
        current = null;
    }
    // Input, the simulation and the audio pump run on this one thread.
    pub fn lock(_: *Device) bool {
        return true;
    }
    pub fn unlock(_: *Device) void {}
};
pub fn render(frames: usize) usize {
    const device = current orelse return 0;
    if (frames == 0 or frames > block.len / 2) return 0;
    device.mixer.render(device.bank, block[0 .. frames * 2]);
    return @intFromPtr(&block);
}
