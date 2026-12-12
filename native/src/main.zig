//! The game's native library: one entry point that registers every class.
//! A new class: a file with a `register()` and a line in `register` below.
//! Built by native/build.sh; see docs/native.md.
const gd = @import("gdext.zig");

/// Bumped when a class or method is added, so the game can tell an old build
/// in bin/ from a current one (Native.VERSION in scripts/util/native.gd).
pub const VERSION: i64 = 3;

const Info = struct {
    unused: u8 = 0, // never zero-sized: the binding allocates @sizeOf(Class)
    pub fn init(_: *Info) void {}
    pub fn deinit(_: *Info) void {}
    pub fn version(_: *Info) i64 {
        return VERSION;
    }
};

fn register() void {
    gd.registerClass(Info, "DinoparkNative");
    gd.registerMethod(Info, "DinoparkNative", "version", Info.version);
    @import("map_kernel.zig").MapKernel.register();
    @import("guest_kernel.zig").GuestKernel.register();
}

export fn dinopark_native_init(get_proc: gd.c.GDExtensionInterfaceGetProcAddress, library: gd.c.GDExtensionClassLibraryPtr, r_init: [*c]gd.c.GDExtensionInitialization) gd.c.GDExtensionBool {
    return gd.start(get_proc, library, r_init, register);
}
