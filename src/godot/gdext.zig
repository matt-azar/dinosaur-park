//! A thin binding to Godot's extension interface: enough to register a class
//! whose methods take and return numbers, packed arrays, Vector2, Vector3 and engine
//! objects. No strings beyond names. Uses only the C interface (`gde.zig`,
//! made from Godot's own header by `zig translate-c`) and no libc. Memory of
//! our own comes from the engine (`allocator`).
const std = @import("std");
pub const c = @import("gde.zig");

// Opaque engine values. Sizes follow the pointer width (extension_api.json,
// builds float_32 and float_64): a name or string is one pointer, a packed
// array two, a Variant 24 bytes.
pub const StringName = extern struct { p: usize = 0 };
pub const String = extern struct { p: usize = 0 };
pub const Variant = extern struct { d: [3]u64 = .{ 0, 0, 0 } };
pub const Vector2 = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    pub const variant_type = c.GDEXTENSION_VARIANT_TYPE_VECTOR2;
};
pub const Color = extern struct { r: f32, g: f32, b: f32, a: f32 };
/// An engine object, passed in and returned by value (the pointer). A kernel
/// may keep it only while the script keeps the object alive, and may call it
/// only on the main thread (`methodBind`, `callBind`).
pub const Object = extern struct {
    ptr: ?*anyopaque = null,
    pub const variant_type = c.GDEXTENSION_VARIANT_TYPE_OBJECT;
};
/// Passed in as `*const Vector3`, returned by value.
pub const Vector3 = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,
    pub const variant_type = c.GDEXTENSION_VARIANT_TYPE_VECTOR3;
};

pub fn Packed(comptime Elem: type, comptime vtype: c_uint, comptime index_name: [:0]const u8) type {
    return extern struct {
        raw: [2]usize = .{ 0, 0 },
        const Self = @This();
        pub const variant_type = vtype;
        // The engine has two ways to an element. The writing one first makes
        // the handle the data's only owner, which copies an array anyone else
        // holds (and the script always still holds the one it passed in). The
        // reading one never copies.
        var index_fn: ?*const fn (?*const anyopaque, i64) callconv(.c) ?*anyopaque = null;
        var index_const_fn: ?*const fn (?*const anyopaque, i64) callconv(.c) ?*const anyopaque = null;
        var size_fn: c.GDExtensionPtrBuiltInMethod = null;
        var resize_fn: c.GDExtensionPtrBuiltInMethod = null;
        var ctor0: c.GDExtensionPtrConstructor = null;
        var ctor1: c.GDExtensionPtrConstructor = null;
        var dtor: c.GDExtensionPtrDestructor = null;

        fn load() void {
            if (dtor != null) return;
            index_fn = @ptrCast(get_proc.?(index_name.ptr));
            const const_name: [:0]const u8 = index_name ++ "_const";
            index_const_fn = @ptrCast(get_proc.?(const_name.ptr));
            const get_method = proc(c.GDExtensionInterfaceVariantGetPtrBuiltinMethod, "variant_get_ptr_builtin_method");
            var n = name("size");
            size_fn = get_method.?(vtype, &n, 3173160232);
            n = name("resize");
            resize_fn = get_method.?(vtype, &n, 848867239);
            const get_ctor = proc(c.GDExtensionInterfaceVariantGetPtrConstructor, "variant_get_ptr_constructor");
            ctor0 = get_ctor.?(vtype, 0);
            ctor1 = get_ctor.?(vtype, 1);
            dtor = proc(c.GDExtensionInterfaceVariantGetPtrDestructor, "variant_get_ptr_destructor").?(vtype);
        }
        pub fn init() Self {
            load();
            var s: Self = undefined;
            ctor0.?(&s, null);
            return s;
        }
        /// Another handle on the same data (copy on write: nothing is copied).
        pub fn share(self: *const Self) Self {
            load();
            var s: Self = undefined;
            const args = [_]?*const anyopaque{self};
            ctor1.?(&s, &args);
            return s;
        }
        pub fn deinit(self: *Self) void {
            load();
            dtor.?(self);
        }
        pub fn len(self: *const Self) usize {
            load();
            var r: i64 = 0;
            size_fn.?(@constCast(self), null, &r, 0);
            return @intCast(r);
        }
        pub fn resize(self: *Self, n: usize) void {
            load();
            var r: i64 = 0;
            const want: i64 = @intCast(n);
            const args = [_]?*const anyopaque{&want};
            resize_fn.?(self, &args, &r, 1);
        }
        /// To read only. Never copies: an array the script passed in, or a
        /// handle kept with `share()`, stays the script's own data. So what it
        /// returns is good only until the array is next written or resized,
        /// by either side.
        pub fn items(self: *const Self) []const Elem {
            const n = self.len();
            if (n == 0) return &.{};
            const p: [*]const Elem = @ptrCast(@alignCast(index_const_fn.?(self, 0)));
            return p[0..n];
        }
        /// Writable: makes this handle the data's only owner first (a copy, if
        /// anyone else holds the data).
        pub fn itemsMut(self: *Self) []Elem {
            const n = self.len();
            if (n == 0) return &.{};
            const p: [*]Elem = @ptrCast(@alignCast(index_fn.?(self, 0)));
            return p[0..n];
        }
    };
}
pub const PackedFloat32Array = Packed(f32, c.GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, "packed_float32_array_operator_index");
pub const PackedFloat64Array = Packed(f64, c.GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY, "packed_float64_array_operator_index");
pub const PackedInt32Array = Packed(i32, c.GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY, "packed_int32_array_operator_index");
pub const PackedByteArray = Packed(u8, c.GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, "packed_byte_array_operator_index");
pub const PackedVector2Array = Packed(Vector2, c.GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY, "packed_vector2_array_operator_index");
pub const PackedInt64Array = Packed(i64, c.GDEXTENSION_VARIANT_TYPE_PACKED_INT64_ARRAY, "packed_int64_array_operator_index");
pub const PackedVector3Array = Packed(Vector3, c.GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR3_ARRAY, "packed_vector3_array_operator_index");
pub const PackedColorArray = Packed(Color, c.GDEXTENSION_VARIANT_TYPE_PACKED_COLOR_ARRAY, "packed_color_array_operator_index");

/// A packed byte array holding `text` (how a kernel hands a short string to
/// the script: `get_string_from_ascii()` there).
pub fn bytes(text: []const u8) PackedByteArray {
    var out = PackedByteArray.init();
    out.resize(text.len);
    @memcpy(out.itemsMut(), text);
    return out;
}

pub var get_proc: c.GDExtensionInterfaceGetProcAddress = null;
pub var library: c.GDExtensionClassLibraryPtr = null;

pub fn proc(comptime T: type, comptime fname: [*:0]const u8) T {
    return @ptrCast(get_proc.?(fname));
}

// Memory of our own, from the engine's allocator (so the engine's counters
// see it and there is still no libc). Any alignment: the block is over-asked
// and the engine's pointer kept just below what is handed out.
fn memAlloc(_: *anyopaque, len: usize, alignment: std.mem.Alignment, _: usize) ?[*]u8 {
    const a = alignment.toByteUnits();
    const raw = mem_alloc_fn.?(len + a + @sizeOf(usize)) orelse return null;
    const base = @intFromPtr(raw);
    const at = std.mem.alignForward(usize, base + @sizeOf(usize), a);
    @as(*usize, @ptrFromInt(at - @sizeOf(usize))).* = base;
    return @ptrFromInt(at);
}
fn memResize(_: *anyopaque, memory: []u8, _: std.mem.Alignment, new_len: usize, _: usize) bool {
    return new_len <= memory.len;
}
fn memRemap(_: *anyopaque, memory: []u8, _: std.mem.Alignment, new_len: usize, _: usize) ?[*]u8 {
    return if (new_len <= memory.len) memory.ptr else null;
}
fn memFree(_: *anyopaque, memory: []u8, _: std.mem.Alignment, _: usize) void {
    const base = @as(*usize, @ptrFromInt(@intFromPtr(memory.ptr) - @sizeOf(usize))).*;
    mem_free_fn.?(@ptrFromInt(base));
}
var mem_alloc_fn: c.GDExtensionInterfaceMemAlloc = null;
var mem_free_fn: c.GDExtensionInterfaceMemFree = null;
const mem_vtable: std.mem.Allocator.VTable = .{ .alloc = memAlloc, .resize = memResize, .remap = memRemap, .free = memFree };
/// The library's allocator: the engine's. Main thread or worker, as the engine's is.
pub const allocator: std.mem.Allocator = .{ .ptr = undefined, .vtable = &mem_vtable };

/// An engine method to call from the library (main thread only), looked up
/// once: `hash` is the method's in extension_api.json.
pub fn methodBind(class: [*:0]const u8, method: [*:0]const u8, hash: i64) c.GDExtensionMethodBindPtr {
    var cls = name(class);
    var m = name(method);
    return proc(c.GDExtensionInterfaceClassdbGetMethodBind, "classdb_get_method_bind").?(&cls, &m, hash);
}
/// Calls `bind` on `obj`: `args` point at the values (numbers, packed arrays,
/// an `Object`), `ret` at where the result goes (null for none).
pub fn callBind(bind: c.GDExtensionMethodBindPtr, obj: Object, args: []const c.GDExtensionConstTypePtr, ret: ?*anyopaque) void {
    proc(c.GDExtensionInterfaceObjectMethodBindPtrcall, "object_method_bind_ptrcall").?(bind, obj.ptr, args.ptr, ret);
}

/// A name that lives as long as the library (never freed, like godot-cpp's).
pub fn name(text: [*:0]const u8) StringName {
    var sn: StringName = .{};
    proc(c.GDExtensionInterfaceStringNameNewWithLatin1Chars, "string_name_new_with_latin1_chars").?(&sn, text, 1);
    return sn;
}

fn variantType(comptime T: type) c_uint {
    return switch (T) {
        void => c.GDEXTENSION_VARIANT_TYPE_NIL,
        i64 => c.GDEXTENSION_VARIANT_TYPE_INT,
        f64 => c.GDEXTENSION_VARIANT_TYPE_FLOAT,
        else => switch (@typeInfo(T)) {
            .pointer => |p| p.child.variant_type,
            else => T.variant_type,
        },
    };
}

fn metadata(comptime T: type) c_uint {
    return switch (T) {
        i64 => c.GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64,
        f64 => c.GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE,
        else => c.GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
    };
}

/// Whether a value owns engine memory (a packed array): it has a `deinit`.
fn owns(comptime T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "deinit");
}

/// The value a typed call passes for a parameter: numbers by value, packed arrays by pointer.
fn Stored(comptime T: type) type {
    return switch (@typeInfo(T)) {
        .pointer => |p| p.child,
        else => T,
    };
}

/// Registers `Class` (a Zig struct with `init(self)`, `deinit(self)` and a
/// `pub const VERSION: i64`) under `class_name`, extending RefCounted, with a
/// `version()` method answering VERSION: the script names the version it was
/// written for (`Native.make(cls, want)`), class by class.
pub fn registerClass(comptime Class: type, comptime class_name: [*:0]const u8) void {
    if (!@hasDecl(Class, "VERSION")) @compileError("a native class needs `pub const VERSION: i64`");
    const V = struct {
        fn version(_: *Class) i64 {
            return Class.VERSION;
        }
    };
    registerClassOnly(Class, class_name);
    registerMethod(Class, class_name, "version", V.version);
}

fn registerClassOnly(comptime Class: type, comptime class_name: [*:0]const u8) void {
    const S = struct {
        var cname: StringName = .{};
        var parent: StringName = .{};
        fn create(_: ?*anyopaque, notify: c.GDExtensionBool) callconv(.c) c.GDExtensionObjectPtr {
            const obj = proc(c.GDExtensionInterfaceClassdbConstructObject3, "classdb_construct_object3").?(&parent);
            const mem = proc(c.GDExtensionInterfaceMemAlloc, "mem_alloc").?(@sizeOf(Class));
            const self: *Class = @ptrCast(@alignCast(mem));
            self.init();
            proc(c.GDExtensionInterfaceObjectSetInstance, "object_set_instance").?(obj, &cname, self);
            if (notify != 0) {
                // Object.notification(NOTIFICATION_POSTINITIALIZE), as godot-cpp sends it.
                var object = name("Object");
                var method = name("notification");
                const bind = proc(c.GDExtensionInterfaceClassdbGetMethodBind, "classdb_get_method_bind").?(&object, &method, 4023243586);
                const what: i64 = 0;
                const reversed: u8 = 0;
                const args = [_]c.GDExtensionConstTypePtr{ &what, &reversed };
                proc(c.GDExtensionInterfaceObjectMethodBindPtrcall, "object_method_bind_ptrcall").?(bind, obj, &args, null);
            }
            return obj;
        }
        fn free(_: ?*anyopaque, instance: c.GDExtensionClassInstancePtr) callconv(.c) void {
            const self: *Class = @ptrCast(@alignCast(instance));
            self.deinit();
            proc(c.GDExtensionInterfaceMemFree, "mem_free").?(instance);
        }
    };
    S.cname = name(class_name);
    S.parent = name("RefCounted");
    var info = std.mem.zeroes(c.GDExtensionClassCreationInfo6);
    info.is_exposed = 1;
    info.create_instance_func = S.create;
    info.free_instance_func = S.free;
    proc(c.GDExtensionInterfaceClassdbRegisterExtensionClass6, "classdb_register_extension_class6").?(library, &S.cname, &S.parent, &info);
}

/// Registers `func` (`fn (self: *Class, ...) R`) as a method. Parameters and
/// the result may be i64, f64, `Object` (by value), packed arrays, Vector2 and Vector3
/// (`*const ...` in, by value out).
pub fn registerMethod(comptime Class: type, comptime class_name: [*:0]const u8, comptime method_name: [*:0]const u8, comptime func: anytype) void {
    const F = @typeInfo(@TypeOf(func)).@"fn";
    const R = F.return_type.?;
    const argc = F.param_types.len - 1;
    const S = struct {
        fn ptrcall(_: ?*anyopaque, instance: c.GDExtensionClassInstancePtr, args: [*c]const c.GDExtensionConstTypePtr, ret: c.GDExtensionTypePtr) callconv(.c) void {
            const self: *Class = @ptrCast(@alignCast(instance));
            var call_args: std.meta.ArgsTuple(@TypeOf(func)) = undefined;
            call_args[0] = self;
            inline for (0..argc) |i| {
                const P = F.param_types[i + 1].?;
                const src: *const Stored(P) = @ptrCast(@alignCast(args[i]));
                call_args[i + 1] = if (@typeInfo(P) == .pointer) src else src.*;
            }
            if (R == void) {
                @call(.auto, func, call_args);
            } else {
                const out: *R = @ptrCast(@alignCast(ret));
                // The engine hands over a live default value: a packed array's must go first.
                if (comptime owns(R)) out.deinit();
                out.* = @call(.auto, func, call_args);
            }
        }
        // The untyped road (a call on a Variant): turn each Variant into its type, then as above.
        fn call(_: ?*anyopaque, instance: c.GDExtensionClassInstancePtr, args: [*c]const c.GDExtensionConstVariantPtr, count: c.GDExtensionInt, ret: c.GDExtensionVariantPtr, err: [*c]c.GDExtensionCallError) callconv(.c) void {
            if (count != argc) {
                err.*.@"error" = if (count < argc) c.GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS else c.GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
                err.*.expected = @intCast(argc);
                return;
            }
            var store: @Tuple(&storedTypes()) = undefined;
            var ptrs: [argc + 1]c.GDExtensionConstTypePtr = undefined;
            inline for (0..argc) |i| {
                to_type[i].?(&store[i], @constCast(args[i]));
                ptrs[i] = &store[i];
            }
            if (R == void) {
                ptrcall(null, instance, &ptrs, null);
            } else {
                var out: R = if (R == i64 or R == f64) 0 else if (comptime owns(R)) R.init() else .{};
                ptrcall(null, instance, &ptrs, &out);
                from_type.?(ret, &out);
                if (comptime owns(R)) out.deinit();
            }
            inline for (0..argc) |i| {
                if (comptime owns(Stored(F.param_types[i + 1].?))) store[i].deinit();
            }
            err.*.@"error" = c.GDEXTENSION_CALL_OK;
        }
        // Converters between Variant and each parameter's type, looked up once at registration.
        var to_type: [argc + 1]c.GDExtensionTypeFromVariantConstructorFunc = undefined;
        var from_type: c.GDExtensionVariantFromTypeConstructorFunc = null;
        fn storedTypes() [argc]type {
            var t: [argc]type = undefined;
            for (0..argc) |i| t[i] = Stored(F.param_types[i + 1].?);
            return t;
        }
    };
    inline for (0..argc) |i| {
        S.to_type[i] = proc(c.GDExtensionInterfaceGetVariantToTypeConstructor, "get_variant_to_type_constructor").?(variantType(F.param_types[i + 1].?));
    }
    if (R != void) S.from_type = proc(c.GDExtensionInterfaceGetVariantFromTypeConstructor, "get_variant_from_type_constructor").?(variantType(R));
    var cname = name(class_name);
    var mname = name(method_name);
    var none: StringName = .{};
    var empty: String = .{};
    var arg_info: [argc + 1]c.GDExtensionPropertyInfo = undefined;
    var arg_meta: [argc + 1]c.GDExtensionClassMethodArgumentMetadata = undefined;
    var arg_names: [argc + 1]StringName = undefined;
    inline for (0..argc) |i| {
        const P = F.param_types[i + 1].?;
        arg_names[i] = name("arg");
        arg_info[i] = .{ .type = variantType(P), .name = &arg_names[i], .class_name = &none, .hint = 0, .hint_string = &empty, .usage = 6 };
        arg_meta[i] = metadata(P);
    }
    var ret_info: c.GDExtensionPropertyInfo = .{ .type = variantType(R), .name = &none, .class_name = &none, .hint = 0, .hint_string = &empty, .usage = 6 };
    var info = std.mem.zeroes(c.GDExtensionClassMethodInfo);
    info.name = &mname;
    info.call_func = S.call;
    info.ptrcall_func = S.ptrcall;
    info.method_flags = c.GDEXTENSION_METHOD_FLAGS_DEFAULT;
    info.has_return_value = if (R == void) 0 else 1;
    info.return_value_info = &ret_info;
    info.return_value_metadata = metadata(R);
    info.argument_count = argc;
    info.arguments_info = &arg_info;
    info.arguments_metadata = &arg_meta;
    proc(c.GDExtensionInterfaceClassdbRegisterExtensionClassMethod, "classdb_register_extension_class_method").?(library, &cname, &info);
}

/// The library's entry point calls this with what Godot passed it, a function
/// that registers the classes and one that lets go of what the library holds
/// when the engine shuts down.
pub fn start(p_get_proc: c.GDExtensionInterfaceGetProcAddress, p_library: c.GDExtensionClassLibraryPtr, r_init: [*c]c.GDExtensionInitialization, comptime register: fn () void, comptime unregister: fn () void) c.GDExtensionBool {
    get_proc = p_get_proc;
    library = p_library;
    mem_alloc_fn = proc(c.GDExtensionInterfaceMemAlloc, "mem_alloc");
    mem_free_fn = proc(c.GDExtensionInterfaceMemFree, "mem_free");
    const S = struct {
        fn up(_: ?*anyopaque, level: c.GDExtensionInitializationLevel) callconv(.c) void {
            if (level == c.GDEXTENSION_INITIALIZATION_SCENE) register();
        }
        fn down(_: ?*anyopaque, level: c.GDExtensionInitializationLevel) callconv(.c) void {
            if (level == c.GDEXTENSION_INITIALIZATION_SCENE) unregister();
        }
    };
    r_init.*.minimum_initialization_level = c.GDEXTENSION_INITIALIZATION_SCENE;
    r_init.*.userdata = null;
    r_init.*.initialize = S.up;
    r_init.*.deinitialize = S.down;
    return 1;
}
