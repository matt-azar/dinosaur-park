const __root = @This();
pub const __builtin = @import("std").zig.c_translation.builtins;
pub const __helpers = @import("std").zig.c_translation.helpers;
pub const ptrdiff_t = c_long;
pub const wchar_t = c_int;
pub const max_align_t = extern struct {
    __aro_max_align_ll: c_longlong = 0,
    __aro_max_align_ld: c_longdouble = 0,
};
pub const __u_char = u8;
pub const __u_short = c_ushort;
pub const __u_int = c_uint;
pub const __u_long = c_ulong;
pub const __int8_t = i8;
pub const __uint8_t = u8;
pub const __int16_t = c_short;
pub const __uint16_t = c_ushort;
pub const __int32_t = c_int;
pub const __uint32_t = c_uint;
pub const __int64_t = c_long;
pub const __uint64_t = c_ulong;
pub const __int_least8_t = __int8_t;
pub const __uint_least8_t = __uint8_t;
pub const __int_least16_t = __int16_t;
pub const __uint_least16_t = __uint16_t;
pub const __int_least32_t = __int32_t;
pub const __uint_least32_t = __uint32_t;
pub const __int_least64_t = __int64_t;
pub const __uint_least64_t = __uint64_t;
pub const __quad_t = c_long;
pub const __u_quad_t = c_ulong;
pub const __intmax_t = c_long;
pub const __uintmax_t = c_ulong;
pub const __dev_t = c_ulong;
pub const __uid_t = c_uint;
pub const __gid_t = c_uint;
pub const __ino_t = c_ulong;
pub const __ino64_t = c_ulong;
pub const __mode_t = c_uint;
pub const __nlink_t = c_ulong;
pub const __off_t = c_long;
pub const __off64_t = c_long;
pub const __pid_t = c_int;
pub const __fsid_t = extern struct {
    __val: [2]c_int = @import("std").mem.zeroes([2]c_int),
};
pub const __clock_t = c_long;
pub const __rlim_t = c_ulong;
pub const __rlim64_t = c_ulong;
pub const __id_t = c_uint;
pub const __time_t = c_long;
pub const __useconds_t = c_uint;
pub const __suseconds_t = c_long;
pub const __suseconds64_t = c_long;
pub const __daddr_t = c_int;
pub const __key_t = c_int;
pub const __clockid_t = c_int;
pub const __timer_t = ?*anyopaque;
pub const __blksize_t = c_long;
pub const __blkcnt_t = c_long;
pub const __blkcnt64_t = c_long;
pub const __fsblkcnt_t = c_ulong;
pub const __fsblkcnt64_t = c_ulong;
pub const __fsfilcnt_t = c_ulong;
pub const __fsfilcnt64_t = c_ulong;
pub const __fsword_t = c_long;
pub const __ssize_t = c_long;
pub const __syscall_slong_t = c_long;
pub const __syscall_ulong_t = c_ulong;
pub const __loff_t = __off64_t;
pub const __caddr_t = [*c]u8;
pub const __intptr_t = c_long;
pub const __socklen_t = c_uint;
pub const __sig_atomic_t = c_int;
pub const int_least8_t = __int_least8_t;
pub const int_least16_t = __int_least16_t;
pub const int_least32_t = __int_least32_t;
pub const int_least64_t = __int_least64_t;
pub const uint_least8_t = __uint_least8_t;
pub const uint_least16_t = __uint_least16_t;
pub const uint_least32_t = __uint_least32_t;
pub const uint_least64_t = __uint_least64_t;
pub const int_fast8_t = i8;
pub const int_fast16_t = c_long;
pub const int_fast32_t = c_long;
pub const int_fast64_t = c_long;
pub const uint_fast8_t = u8;
pub const uint_fast16_t = c_ulong;
pub const uint_fast32_t = c_ulong;
pub const uint_fast64_t = c_ulong;
pub const intmax_t = __intmax_t;
pub const uintmax_t = __uintmax_t;
pub const char32_t = u32;
pub const char16_t = u16;
pub const GDEXTENSION_VARIANT_TYPE_NIL: c_int = 0;
pub const GDEXTENSION_VARIANT_TYPE_BOOL: c_int = 1;
pub const GDEXTENSION_VARIANT_TYPE_INT: c_int = 2;
pub const GDEXTENSION_VARIANT_TYPE_FLOAT: c_int = 3;
pub const GDEXTENSION_VARIANT_TYPE_STRING: c_int = 4;
pub const GDEXTENSION_VARIANT_TYPE_VECTOR2: c_int = 5;
pub const GDEXTENSION_VARIANT_TYPE_VECTOR2I: c_int = 6;
pub const GDEXTENSION_VARIANT_TYPE_RECT2: c_int = 7;
pub const GDEXTENSION_VARIANT_TYPE_RECT2I: c_int = 8;
pub const GDEXTENSION_VARIANT_TYPE_VECTOR3: c_int = 9;
pub const GDEXTENSION_VARIANT_TYPE_VECTOR3I: c_int = 10;
pub const GDEXTENSION_VARIANT_TYPE_TRANSFORM2D: c_int = 11;
pub const GDEXTENSION_VARIANT_TYPE_VECTOR4: c_int = 12;
pub const GDEXTENSION_VARIANT_TYPE_VECTOR4I: c_int = 13;
pub const GDEXTENSION_VARIANT_TYPE_PLANE: c_int = 14;
pub const GDEXTENSION_VARIANT_TYPE_QUATERNION: c_int = 15;
pub const GDEXTENSION_VARIANT_TYPE_AABB: c_int = 16;
pub const GDEXTENSION_VARIANT_TYPE_BASIS: c_int = 17;
pub const GDEXTENSION_VARIANT_TYPE_TRANSFORM3D: c_int = 18;
pub const GDEXTENSION_VARIANT_TYPE_PROJECTION: c_int = 19;
pub const GDEXTENSION_VARIANT_TYPE_COLOR: c_int = 20;
pub const GDEXTENSION_VARIANT_TYPE_STRING_NAME: c_int = 21;
pub const GDEXTENSION_VARIANT_TYPE_NODE_PATH: c_int = 22;
pub const GDEXTENSION_VARIANT_TYPE_RID: c_int = 23;
pub const GDEXTENSION_VARIANT_TYPE_OBJECT: c_int = 24;
pub const GDEXTENSION_VARIANT_TYPE_CALLABLE: c_int = 25;
pub const GDEXTENSION_VARIANT_TYPE_SIGNAL: c_int = 26;
pub const GDEXTENSION_VARIANT_TYPE_DICTIONARY: c_int = 27;
pub const GDEXTENSION_VARIANT_TYPE_ARRAY: c_int = 28;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY: c_int = 29;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY: c_int = 30;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_INT64_ARRAY: c_int = 31;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY: c_int = 32;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY: c_int = 33;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_STRING_ARRAY: c_int = 34;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY: c_int = 35;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR3_ARRAY: c_int = 36;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_COLOR_ARRAY: c_int = 37;
pub const GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR4_ARRAY: c_int = 38;
pub const GDEXTENSION_VARIANT_TYPE_VARIANT_MAX: c_int = 39;
pub const GDExtensionVariantType = c_uint;
pub const GDEXTENSION_VARIANT_OP_EQUAL: c_int = 0;
pub const GDEXTENSION_VARIANT_OP_NOT_EQUAL: c_int = 1;
pub const GDEXTENSION_VARIANT_OP_LESS: c_int = 2;
pub const GDEXTENSION_VARIANT_OP_LESS_EQUAL: c_int = 3;
pub const GDEXTENSION_VARIANT_OP_GREATER: c_int = 4;
pub const GDEXTENSION_VARIANT_OP_GREATER_EQUAL: c_int = 5;
pub const GDEXTENSION_VARIANT_OP_ADD: c_int = 6;
pub const GDEXTENSION_VARIANT_OP_SUBTRACT: c_int = 7;
pub const GDEXTENSION_VARIANT_OP_MULTIPLY: c_int = 8;
pub const GDEXTENSION_VARIANT_OP_DIVIDE: c_int = 9;
pub const GDEXTENSION_VARIANT_OP_NEGATE: c_int = 10;
pub const GDEXTENSION_VARIANT_OP_POSITIVE: c_int = 11;
pub const GDEXTENSION_VARIANT_OP_MODULE: c_int = 12;
pub const GDEXTENSION_VARIANT_OP_POWER: c_int = 13;
pub const GDEXTENSION_VARIANT_OP_SHIFT_LEFT: c_int = 14;
pub const GDEXTENSION_VARIANT_OP_SHIFT_RIGHT: c_int = 15;
pub const GDEXTENSION_VARIANT_OP_BIT_AND: c_int = 16;
pub const GDEXTENSION_VARIANT_OP_BIT_OR: c_int = 17;
pub const GDEXTENSION_VARIANT_OP_BIT_XOR: c_int = 18;
pub const GDEXTENSION_VARIANT_OP_BIT_NEGATE: c_int = 19;
pub const GDEXTENSION_VARIANT_OP_AND: c_int = 20;
pub const GDEXTENSION_VARIANT_OP_OR: c_int = 21;
pub const GDEXTENSION_VARIANT_OP_XOR: c_int = 22;
pub const GDEXTENSION_VARIANT_OP_NOT: c_int = 23;
pub const GDEXTENSION_VARIANT_OP_IN: c_int = 24;
pub const GDEXTENSION_VARIANT_OP_MAX: c_int = 25;
pub const GDExtensionVariantOperator = c_uint;
pub const GDExtensionVariantPtr = ?*anyopaque;
pub const GDExtensionConstVariantPtr = ?*const anyopaque;
pub const GDExtensionUninitializedVariantPtr = ?*anyopaque;
pub const GDExtensionStringNamePtr = ?*anyopaque;
pub const GDExtensionConstStringNamePtr = ?*const anyopaque;
pub const GDExtensionUninitializedStringNamePtr = ?*anyopaque;
pub const GDExtensionStringPtr = ?*anyopaque;
pub const GDExtensionConstStringPtr = ?*const anyopaque;
pub const GDExtensionUninitializedStringPtr = ?*anyopaque;
pub const GDExtensionObjectPtr = ?*anyopaque;
pub const GDExtensionConstObjectPtr = ?*const anyopaque;
pub const GDExtensionUninitializedObjectPtr = ?*anyopaque;
pub const GDExtensionTypePtr = ?*anyopaque;
pub const GDExtensionConstTypePtr = ?*const anyopaque;
pub const GDExtensionUninitializedTypePtr = ?*anyopaque;
pub const GDExtensionMethodBindPtr = ?*const anyopaque;
pub const GDExtensionInt = i64;
pub const GDExtensionBool = u8;
pub const GDObjectInstanceID = u64;
pub const GDExtensionRefPtr = ?*anyopaque;
pub const GDExtensionConstRefPtr = ?*const anyopaque;
pub const GDEXTENSION_CALL_OK: c_int = 0;
pub const GDEXTENSION_CALL_ERROR_INVALID_METHOD: c_int = 1;
pub const GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT: c_int = 2;
pub const GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS: c_int = 3;
pub const GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS: c_int = 4;
pub const GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL: c_int = 5;
pub const GDEXTENSION_CALL_ERROR_METHOD_NOT_CONST: c_int = 6;
pub const GDExtensionCallErrorType = c_uint;
pub const GDExtensionCallError = extern struct {
    @"error": GDExtensionCallErrorType = @import("std").mem.zeroes(GDExtensionCallErrorType),
    argument: i32 = 0,
    expected: i32 = 0,
};
pub const GDExtensionVariantFromTypeConstructorFunc = ?*const fn (GDExtensionUninitializedVariantPtr, GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionTypeFromVariantConstructorFunc = ?*const fn (GDExtensionUninitializedTypePtr, GDExtensionVariantPtr) callconv(.c) void;
pub const GDExtensionVariantGetInternalPtrFunc = ?*const fn (GDExtensionVariantPtr) callconv(.c) ?*anyopaque;
pub const GDExtensionPtrOperatorEvaluator = ?*const fn (p_left: GDExtensionConstTypePtr, p_right: GDExtensionConstTypePtr, r_result: GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionPtrBuiltInMethod = ?*const fn (p_base: GDExtensionTypePtr, p_args: [*c]const GDExtensionConstTypePtr, r_return: GDExtensionTypePtr, p_argument_count: i32) callconv(.c) void;
pub const GDExtensionPtrConstructor = ?*const fn (p_base: GDExtensionUninitializedTypePtr, p_args: [*c]const GDExtensionConstTypePtr) callconv(.c) void;
pub const GDExtensionPtrDestructor = ?*const fn (p_base: GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionPtrSetter = ?*const fn (p_base: GDExtensionTypePtr, p_value: GDExtensionConstTypePtr) callconv(.c) void;
pub const GDExtensionPtrGetter = ?*const fn (p_base: GDExtensionConstTypePtr, r_value: GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionPtrIndexedSetter = ?*const fn (p_base: GDExtensionTypePtr, p_index: GDExtensionInt, p_value: GDExtensionConstTypePtr) callconv(.c) void;
pub const GDExtensionPtrIndexedGetter = ?*const fn (p_base: GDExtensionConstTypePtr, p_index: GDExtensionInt, r_value: GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionPtrKeyedSetter = ?*const fn (p_base: GDExtensionTypePtr, p_key: GDExtensionConstTypePtr, p_value: GDExtensionConstTypePtr) callconv(.c) void;
pub const GDExtensionPtrKeyedGetter = ?*const fn (p_base: GDExtensionConstTypePtr, p_key: GDExtensionConstTypePtr, r_value: GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionPtrKeyedChecker = ?*const fn (p_base: GDExtensionConstVariantPtr, p_key: GDExtensionConstVariantPtr) callconv(.c) u32;
pub const GDExtensionPtrUtilityFunction = ?*const fn (r_return: GDExtensionTypePtr, p_args: [*c]const GDExtensionConstTypePtr, p_argument_count: i32) callconv(.c) void;
pub const GDExtensionClassConstructor = ?*const fn (...) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionInstanceBindingCreateCallback = ?*const fn (p_token: ?*anyopaque, p_instance: ?*anyopaque) callconv(.c) ?*anyopaque;
pub const GDExtensionInstanceBindingFreeCallback = ?*const fn (p_token: ?*anyopaque, p_instance: ?*anyopaque, p_binding: ?*anyopaque) callconv(.c) void;
pub const GDExtensionInstanceBindingReferenceCallback = ?*const fn (p_token: ?*anyopaque, p_binding: ?*anyopaque, p_reference: GDExtensionBool) callconv(.c) GDExtensionBool;
pub const GDExtensionInstanceBindingCallbacks = extern struct {
    create_callback: GDExtensionInstanceBindingCreateCallback = null,
    free_callback: GDExtensionInstanceBindingFreeCallback = null,
    reference_callback: GDExtensionInstanceBindingReferenceCallback = null,
};
pub const GDExtensionClassInstancePtr = ?*anyopaque;
pub const GDExtensionClassSet = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_name: GDExtensionConstStringNamePtr, p_value: GDExtensionConstVariantPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionClassGet = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_name: GDExtensionConstStringNamePtr, r_ret: GDExtensionVariantPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionClassGetRID = ?*const fn (p_instance: GDExtensionClassInstancePtr) callconv(.c) u64;
pub const GDExtensionPropertyInfo = extern struct {
    type: GDExtensionVariantType = @import("std").mem.zeroes(GDExtensionVariantType),
    name: GDExtensionStringNamePtr = null,
    class_name: GDExtensionStringNamePtr = null,
    hint: u32 = 0,
    hint_string: GDExtensionStringPtr = null,
    usage: u32 = 0,
};
pub const GDExtensionMethodInfo = extern struct {
    name: GDExtensionStringNamePtr = null,
    return_value: GDExtensionPropertyInfo = @import("std").mem.zeroes(GDExtensionPropertyInfo),
    flags: u32 = 0,
    id: i32 = 0,
    argument_count: u32 = 0,
    arguments: [*c]GDExtensionPropertyInfo = null,
    default_argument_count: u32 = 0,
    default_arguments: [*c]GDExtensionVariantPtr = null,
};
pub const GDExtensionClassGetPropertyList = ?*const fn (p_instance: GDExtensionClassInstancePtr, r_count: [*c]u32) callconv(.c) [*c]const GDExtensionPropertyInfo;
pub const GDExtensionClassFreePropertyList = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_list: [*c]const GDExtensionPropertyInfo) callconv(.c) void;
pub const GDExtensionClassFreePropertyList2 = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_list: [*c]const GDExtensionPropertyInfo, p_count: u32) callconv(.c) void;
pub const GDExtensionClassPropertyCanRevert = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_name: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionBool;
pub const GDExtensionClassPropertyGetRevert = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_name: GDExtensionConstStringNamePtr, r_ret: GDExtensionVariantPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionClassValidateProperty = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_property: [*c]GDExtensionPropertyInfo) callconv(.c) GDExtensionBool;
pub const GDExtensionClassNotification = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_what: i32) callconv(.c) void;
pub const GDExtensionClassNotification2 = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_what: i32, p_reversed: GDExtensionBool) callconv(.c) void;
pub const GDExtensionClassToString = ?*const fn (p_instance: GDExtensionClassInstancePtr, r_is_valid: [*c]GDExtensionBool, p_out: GDExtensionStringPtr) callconv(.c) void;
pub const GDExtensionClassReference = ?*const fn (p_instance: GDExtensionClassInstancePtr) callconv(.c) void;
pub const GDExtensionClassUnreference = ?*const fn (p_instance: GDExtensionClassInstancePtr) callconv(.c) void;
pub const GDExtensionClassCallVirtual = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_args: [*c]const GDExtensionConstTypePtr, r_ret: GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionClassCreateInstance = ?*const fn (p_class_userdata: ?*anyopaque) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionClassCreateInstance2 = ?*const fn (p_class_userdata: ?*anyopaque, p_notify_postinitialize: GDExtensionBool) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionClassCreateInstance3 = ?*const fn (p_class_userdata: ?*anyopaque, p_notify_postinitialize: GDExtensionBool) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionClassFreeInstance = ?*const fn (p_class_userdata: ?*anyopaque, p_instance: GDExtensionClassInstancePtr) callconv(.c) void;
pub const GDExtensionClassRecreateInstance = ?*const fn (p_class_userdata: ?*anyopaque, p_object: GDExtensionObjectPtr) callconv(.c) GDExtensionClassInstancePtr;
pub const GDExtensionClassGetVirtual = ?*const fn (p_class_userdata: ?*anyopaque, p_name: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionClassCallVirtual;
pub const GDExtensionClassGetVirtual2 = ?*const fn (p_class_userdata: ?*anyopaque, p_name: GDExtensionConstStringNamePtr, p_hash: u32) callconv(.c) GDExtensionClassCallVirtual;
pub const GDExtensionClassGetVirtualCallData = ?*const fn (p_class_userdata: ?*anyopaque, p_name: GDExtensionConstStringNamePtr) callconv(.c) ?*anyopaque;
pub const GDExtensionClassGetVirtualCallData2 = ?*const fn (p_class_userdata: ?*anyopaque, p_name: GDExtensionConstStringNamePtr, p_hash: u32) callconv(.c) ?*anyopaque;
pub const GDExtensionClassCallVirtualWithData = ?*const fn (p_instance: GDExtensionClassInstancePtr, p_name: GDExtensionConstStringNamePtr, p_virtual_call_userdata: ?*anyopaque, p_args: [*c]const GDExtensionConstTypePtr, r_ret: GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionClassCreationInfo = extern struct {
    is_virtual: GDExtensionBool = 0,
    is_abstract: GDExtensionBool = 0,
    set_func: GDExtensionClassSet = null,
    get_func: GDExtensionClassGet = null,
    get_property_list_func: GDExtensionClassGetPropertyList = null,
    free_property_list_func: GDExtensionClassFreePropertyList = null,
    property_can_revert_func: GDExtensionClassPropertyCanRevert = null,
    property_get_revert_func: GDExtensionClassPropertyGetRevert = null,
    notification_func: GDExtensionClassNotification = null,
    to_string_func: GDExtensionClassToString = null,
    reference_func: GDExtensionClassReference = null,
    unreference_func: GDExtensionClassUnreference = null,
    create_instance_func: GDExtensionClassCreateInstance = null,
    free_instance_func: GDExtensionClassFreeInstance = null,
    get_virtual_func: GDExtensionClassGetVirtual = null,
    get_rid_func: GDExtensionClassGetRID = null,
    class_userdata: ?*anyopaque = null,
};
pub const GDExtensionClassCreationInfo2 = extern struct {
    is_virtual: GDExtensionBool = 0,
    is_abstract: GDExtensionBool = 0,
    is_exposed: GDExtensionBool = 0,
    set_func: GDExtensionClassSet = null,
    get_func: GDExtensionClassGet = null,
    get_property_list_func: GDExtensionClassGetPropertyList = null,
    free_property_list_func: GDExtensionClassFreePropertyList = null,
    property_can_revert_func: GDExtensionClassPropertyCanRevert = null,
    property_get_revert_func: GDExtensionClassPropertyGetRevert = null,
    validate_property_func: GDExtensionClassValidateProperty = null,
    notification_func: GDExtensionClassNotification2 = null,
    to_string_func: GDExtensionClassToString = null,
    reference_func: GDExtensionClassReference = null,
    unreference_func: GDExtensionClassUnreference = null,
    create_instance_func: GDExtensionClassCreateInstance = null,
    free_instance_func: GDExtensionClassFreeInstance = null,
    recreate_instance_func: GDExtensionClassRecreateInstance = null,
    get_virtual_func: GDExtensionClassGetVirtual = null,
    get_virtual_call_data_func: GDExtensionClassGetVirtualCallData = null,
    call_virtual_with_data_func: GDExtensionClassCallVirtualWithData = null,
    get_rid_func: GDExtensionClassGetRID = null,
    class_userdata: ?*anyopaque = null,
};
pub const GDExtensionClassCreationInfo3 = extern struct {
    is_virtual: GDExtensionBool = 0,
    is_abstract: GDExtensionBool = 0,
    is_exposed: GDExtensionBool = 0,
    is_runtime: GDExtensionBool = 0,
    set_func: GDExtensionClassSet = null,
    get_func: GDExtensionClassGet = null,
    get_property_list_func: GDExtensionClassGetPropertyList = null,
    free_property_list_func: GDExtensionClassFreePropertyList2 = null,
    property_can_revert_func: GDExtensionClassPropertyCanRevert = null,
    property_get_revert_func: GDExtensionClassPropertyGetRevert = null,
    validate_property_func: GDExtensionClassValidateProperty = null,
    notification_func: GDExtensionClassNotification2 = null,
    to_string_func: GDExtensionClassToString = null,
    reference_func: GDExtensionClassReference = null,
    unreference_func: GDExtensionClassUnreference = null,
    create_instance_func: GDExtensionClassCreateInstance = null,
    free_instance_func: GDExtensionClassFreeInstance = null,
    recreate_instance_func: GDExtensionClassRecreateInstance = null,
    get_virtual_func: GDExtensionClassGetVirtual = null,
    get_virtual_call_data_func: GDExtensionClassGetVirtualCallData = null,
    call_virtual_with_data_func: GDExtensionClassCallVirtualWithData = null,
    get_rid_func: GDExtensionClassGetRID = null,
    class_userdata: ?*anyopaque = null,
};
pub const GDExtensionClassCreationInfo4 = extern struct {
    is_virtual: GDExtensionBool = 0,
    is_abstract: GDExtensionBool = 0,
    is_exposed: GDExtensionBool = 0,
    is_runtime: GDExtensionBool = 0,
    icon_path: GDExtensionConstStringPtr = null,
    set_func: GDExtensionClassSet = null,
    get_func: GDExtensionClassGet = null,
    get_property_list_func: GDExtensionClassGetPropertyList = null,
    free_property_list_func: GDExtensionClassFreePropertyList2 = null,
    property_can_revert_func: GDExtensionClassPropertyCanRevert = null,
    property_get_revert_func: GDExtensionClassPropertyGetRevert = null,
    validate_property_func: GDExtensionClassValidateProperty = null,
    notification_func: GDExtensionClassNotification2 = null,
    to_string_func: GDExtensionClassToString = null,
    reference_func: GDExtensionClassReference = null,
    unreference_func: GDExtensionClassUnreference = null,
    create_instance_func: GDExtensionClassCreateInstance2 = null,
    free_instance_func: GDExtensionClassFreeInstance = null,
    recreate_instance_func: GDExtensionClassRecreateInstance = null,
    get_virtual_func: GDExtensionClassGetVirtual2 = null,
    get_virtual_call_data_func: GDExtensionClassGetVirtualCallData2 = null,
    call_virtual_with_data_func: GDExtensionClassCallVirtualWithData = null,
    class_userdata: ?*anyopaque = null,
};
pub const GDExtensionClassCreationInfo5 = GDExtensionClassCreationInfo4;
pub const GDExtensionClassCreationInfo6 = extern struct {
    is_virtual: GDExtensionBool = 0,
    is_abstract: GDExtensionBool = 0,
    is_exposed: GDExtensionBool = 0,
    is_runtime: GDExtensionBool = 0,
    icon_path: GDExtensionConstStringPtr = null,
    set_func: GDExtensionClassSet = null,
    get_func: GDExtensionClassGet = null,
    get_property_list_func: GDExtensionClassGetPropertyList = null,
    free_property_list_func: GDExtensionClassFreePropertyList2 = null,
    property_can_revert_func: GDExtensionClassPropertyCanRevert = null,
    property_get_revert_func: GDExtensionClassPropertyGetRevert = null,
    validate_property_func: GDExtensionClassValidateProperty = null,
    notification_func: GDExtensionClassNotification2 = null,
    to_string_func: GDExtensionClassToString = null,
    reference_func: GDExtensionClassReference = null,
    unreference_func: GDExtensionClassUnreference = null,
    create_instance_func: GDExtensionClassCreateInstance3 = null,
    free_instance_func: GDExtensionClassFreeInstance = null,
    recreate_instance_func: GDExtensionClassRecreateInstance = null,
    get_virtual_func: GDExtensionClassGetVirtual2 = null,
    get_virtual_call_data_func: GDExtensionClassGetVirtualCallData2 = null,
    call_virtual_with_data_func: GDExtensionClassCallVirtualWithData = null,
    class_userdata: ?*anyopaque = null,
};
pub const GDExtensionClassLibraryPtr = ?*anyopaque;
pub const GDExtensionEditorGetClassesUsedCallback = ?*const fn (p_packed_string_array: GDExtensionTypePtr) callconv(.c) void;
pub const GDEXTENSION_METHOD_FLAG_NORMAL: c_int = 1;
pub const GDEXTENSION_METHOD_FLAG_EDITOR: c_int = 2;
pub const GDEXTENSION_METHOD_FLAG_CONST: c_int = 4;
pub const GDEXTENSION_METHOD_FLAG_VIRTUAL: c_int = 8;
pub const GDEXTENSION_METHOD_FLAG_VARARG: c_int = 16;
pub const GDEXTENSION_METHOD_FLAG_STATIC: c_int = 32;
pub const GDEXTENSION_METHOD_FLAG_VIRTUAL_REQUIRED: c_int = 128;
pub const GDEXTENSION_METHOD_FLAGS_DEFAULT: c_int = 1;
pub const GDExtensionClassMethodFlags = c_uint;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE: c_int = 0;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT8: c_int = 1;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT16: c_int = 2;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT32: c_int = 3;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64: c_int = 4;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_UINT8: c_int = 5;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_UINT16: c_int = 6;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_UINT32: c_int = 7;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_UINT64: c_int = 8;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_FLOAT: c_int = 9;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE: c_int = 10;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_CHAR16: c_int = 11;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_CHAR32: c_int = 12;
pub const GDEXTENSION_METHOD_ARGUMENT_METADATA_OBJECT_IS_REQUIRED: c_int = 13;
pub const GDExtensionClassMethodArgumentMetadata = c_uint;
pub const GDExtensionClassMethodCall = ?*const fn (method_userdata: ?*anyopaque, p_instance: GDExtensionClassInstancePtr, p_args: [*c]const GDExtensionConstVariantPtr, p_argument_count: GDExtensionInt, r_return: GDExtensionVariantPtr, r_error: [*c]GDExtensionCallError) callconv(.c) void;
pub const GDExtensionClassMethodValidatedCall = ?*const fn (method_userdata: ?*anyopaque, p_instance: GDExtensionClassInstancePtr, p_args: [*c]const GDExtensionConstVariantPtr, r_return: GDExtensionVariantPtr) callconv(.c) void;
pub const GDExtensionClassMethodPtrCall = ?*const fn (method_userdata: ?*anyopaque, p_instance: GDExtensionClassInstancePtr, p_args: [*c]const GDExtensionConstTypePtr, r_ret: GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionClassMethodInfo = extern struct {
    name: GDExtensionStringNamePtr = null,
    method_userdata: ?*anyopaque = null,
    call_func: GDExtensionClassMethodCall = null,
    ptrcall_func: GDExtensionClassMethodPtrCall = null,
    method_flags: u32 = 0,
    has_return_value: GDExtensionBool = 0,
    return_value_info: [*c]GDExtensionPropertyInfo = null,
    return_value_metadata: GDExtensionClassMethodArgumentMetadata = @import("std").mem.zeroes(GDExtensionClassMethodArgumentMetadata),
    argument_count: u32 = 0,
    arguments_info: [*c]GDExtensionPropertyInfo = null,
    arguments_metadata: [*c]GDExtensionClassMethodArgumentMetadata = null,
    default_argument_count: u32 = 0,
    default_arguments: [*c]GDExtensionVariantPtr = null,
};
pub const GDExtensionClassVirtualMethodInfo = extern struct {
    name: GDExtensionStringNamePtr = null,
    method_flags: u32 = 0,
    return_value: GDExtensionPropertyInfo = @import("std").mem.zeroes(GDExtensionPropertyInfo),
    return_value_metadata: GDExtensionClassMethodArgumentMetadata = @import("std").mem.zeroes(GDExtensionClassMethodArgumentMetadata),
    argument_count: u32 = 0,
    arguments: [*c]GDExtensionPropertyInfo = null,
    arguments_metadata: [*c]GDExtensionClassMethodArgumentMetadata = null,
};
pub const GDExtensionCallableCustomCall = ?*const fn (callable_userdata: ?*anyopaque, p_args: [*c]const GDExtensionConstVariantPtr, p_argument_count: GDExtensionInt, r_return: GDExtensionVariantPtr, r_error: [*c]GDExtensionCallError) callconv(.c) void;
pub const GDExtensionCallableCustomIsValid = ?*const fn (callable_userdata: ?*anyopaque) callconv(.c) GDExtensionBool;
pub const GDExtensionCallableCustomFree = ?*const fn (callable_userdata: ?*anyopaque) callconv(.c) void;
pub const GDExtensionCallableCustomHash = ?*const fn (callable_userdata: ?*anyopaque) callconv(.c) u32;
pub const GDExtensionCallableCustomEqual = ?*const fn (callable_userdata_a: ?*anyopaque, callable_userdata_b: ?*anyopaque) callconv(.c) GDExtensionBool;
pub const GDExtensionCallableCustomLessThan = ?*const fn (callable_userdata_a: ?*anyopaque, callable_userdata_b: ?*anyopaque) callconv(.c) GDExtensionBool;
pub const GDExtensionCallableCustomToString = ?*const fn (callable_userdata: ?*anyopaque, r_is_valid: [*c]GDExtensionBool, r_out: GDExtensionStringPtr) callconv(.c) void;
pub const GDExtensionCallableCustomGetArgumentCount = ?*const fn (callable_userdata: ?*anyopaque, r_is_valid: [*c]GDExtensionBool) callconv(.c) GDExtensionInt;
pub const GDExtensionCallableCustomInfo = extern struct {
    callable_userdata: ?*anyopaque = null,
    token: ?*anyopaque = null,
    object_id: GDObjectInstanceID = 0,
    call_func: GDExtensionCallableCustomCall = null,
    is_valid_func: GDExtensionCallableCustomIsValid = null,
    free_func: GDExtensionCallableCustomFree = null,
    hash_func: GDExtensionCallableCustomHash = null,
    equal_func: GDExtensionCallableCustomEqual = null,
    less_than_func: GDExtensionCallableCustomLessThan = null,
    to_string_func: GDExtensionCallableCustomToString = null,
};
pub const GDExtensionCallableCustomInfo2 = extern struct {
    callable_userdata: ?*anyopaque = null,
    token: ?*anyopaque = null,
    object_id: GDObjectInstanceID = 0,
    call_func: GDExtensionCallableCustomCall = null,
    is_valid_func: GDExtensionCallableCustomIsValid = null,
    free_func: GDExtensionCallableCustomFree = null,
    hash_func: GDExtensionCallableCustomHash = null,
    equal_func: GDExtensionCallableCustomEqual = null,
    less_than_func: GDExtensionCallableCustomLessThan = null,
    to_string_func: GDExtensionCallableCustomToString = null,
    get_argument_count_func: GDExtensionCallableCustomGetArgumentCount = null,
};
pub const GDExtensionScriptInstanceDataPtr = ?*anyopaque;
pub const GDExtensionScriptInstanceSet = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_name: GDExtensionConstStringNamePtr, p_value: GDExtensionConstVariantPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionScriptInstanceGet = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_name: GDExtensionConstStringNamePtr, r_ret: GDExtensionVariantPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionScriptInstanceGetPropertyList = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, r_count: [*c]u32) callconv(.c) [*c]const GDExtensionPropertyInfo;
pub const GDExtensionScriptInstanceFreePropertyList = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_list: [*c]const GDExtensionPropertyInfo) callconv(.c) void;
pub const GDExtensionScriptInstanceFreePropertyList2 = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_list: [*c]const GDExtensionPropertyInfo, p_count: u32) callconv(.c) void;
pub const GDExtensionScriptInstanceGetClassCategory = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_class_category: [*c]GDExtensionPropertyInfo) callconv(.c) GDExtensionBool;
pub const GDExtensionScriptInstanceGetPropertyType = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_name: GDExtensionConstStringNamePtr, r_is_valid: [*c]GDExtensionBool) callconv(.c) GDExtensionVariantType;
pub const GDExtensionScriptInstanceValidateProperty = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_property: [*c]GDExtensionPropertyInfo) callconv(.c) GDExtensionBool;
pub const GDExtensionScriptInstancePropertyCanRevert = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_name: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionBool;
pub const GDExtensionScriptInstancePropertyGetRevert = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_name: GDExtensionConstStringNamePtr, r_ret: GDExtensionVariantPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionScriptInstanceGetOwner = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionScriptInstancePropertyStateAdd = ?*const fn (p_name: GDExtensionConstStringNamePtr, p_value: GDExtensionConstVariantPtr, p_userdata: ?*anyopaque) callconv(.c) void;
pub const GDExtensionScriptInstanceGetPropertyState = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_add_func: GDExtensionScriptInstancePropertyStateAdd, p_userdata: ?*anyopaque) callconv(.c) void;
pub const GDExtensionScriptInstanceGetMethodList = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, r_count: [*c]u32) callconv(.c) [*c]const GDExtensionMethodInfo;
pub const GDExtensionScriptInstanceFreeMethodList = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_list: [*c]const GDExtensionMethodInfo) callconv(.c) void;
pub const GDExtensionScriptInstanceFreeMethodList2 = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_list: [*c]const GDExtensionMethodInfo, p_count: u32) callconv(.c) void;
pub const GDExtensionScriptInstanceHasMethod = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_name: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionBool;
pub const GDExtensionScriptInstanceGetMethodArgumentCount = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_name: GDExtensionConstStringNamePtr, r_is_valid: [*c]GDExtensionBool) callconv(.c) GDExtensionInt;
pub const GDExtensionScriptInstanceCall = ?*const fn (p_self: GDExtensionScriptInstanceDataPtr, p_method: GDExtensionConstStringNamePtr, p_args: [*c]const GDExtensionConstVariantPtr, p_argument_count: GDExtensionInt, r_return: GDExtensionVariantPtr, r_error: [*c]GDExtensionCallError) callconv(.c) void;
pub const GDExtensionScriptInstanceNotification = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_what: i32) callconv(.c) void;
pub const GDExtensionScriptInstanceNotification2 = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, p_what: i32, p_reversed: GDExtensionBool) callconv(.c) void;
pub const GDExtensionScriptInstanceToString = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr, r_is_valid: [*c]GDExtensionBool, r_out: GDExtensionStringPtr) callconv(.c) void;
pub const GDExtensionScriptInstanceRefCountIncremented = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr) callconv(.c) void;
pub const GDExtensionScriptInstanceRefCountDecremented = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionScriptInstanceGetScript = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionScriptInstanceIsPlaceholder = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionScriptLanguagePtr = ?*anyopaque;
pub const GDExtensionScriptInstanceGetLanguage = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr) callconv(.c) GDExtensionScriptLanguagePtr;
pub const GDExtensionScriptInstanceFree = ?*const fn (p_instance: GDExtensionScriptInstanceDataPtr) callconv(.c) void;
pub const GDExtensionScriptInstancePtr = ?*anyopaque;
pub const GDExtensionScriptInstanceInfo = extern struct {
    set_func: GDExtensionScriptInstanceSet = null,
    get_func: GDExtensionScriptInstanceGet = null,
    get_property_list_func: GDExtensionScriptInstanceGetPropertyList = null,
    free_property_list_func: GDExtensionScriptInstanceFreePropertyList = null,
    property_can_revert_func: GDExtensionScriptInstancePropertyCanRevert = null,
    property_get_revert_func: GDExtensionScriptInstancePropertyGetRevert = null,
    get_owner_func: GDExtensionScriptInstanceGetOwner = null,
    get_property_state_func: GDExtensionScriptInstanceGetPropertyState = null,
    get_method_list_func: GDExtensionScriptInstanceGetMethodList = null,
    free_method_list_func: GDExtensionScriptInstanceFreeMethodList = null,
    get_property_type_func: GDExtensionScriptInstanceGetPropertyType = null,
    has_method_func: GDExtensionScriptInstanceHasMethod = null,
    call_func: GDExtensionScriptInstanceCall = null,
    notification_func: GDExtensionScriptInstanceNotification = null,
    to_string_func: GDExtensionScriptInstanceToString = null,
    refcount_incremented_func: GDExtensionScriptInstanceRefCountIncremented = null,
    refcount_decremented_func: GDExtensionScriptInstanceRefCountDecremented = null,
    get_script_func: GDExtensionScriptInstanceGetScript = null,
    is_placeholder_func: GDExtensionScriptInstanceIsPlaceholder = null,
    set_fallback_func: GDExtensionScriptInstanceSet = null,
    get_fallback_func: GDExtensionScriptInstanceGet = null,
    get_language_func: GDExtensionScriptInstanceGetLanguage = null,
    free_func: GDExtensionScriptInstanceFree = null,
};
pub const GDExtensionScriptInstanceInfo2 = extern struct {
    set_func: GDExtensionScriptInstanceSet = null,
    get_func: GDExtensionScriptInstanceGet = null,
    get_property_list_func: GDExtensionScriptInstanceGetPropertyList = null,
    free_property_list_func: GDExtensionScriptInstanceFreePropertyList = null,
    get_class_category_func: GDExtensionScriptInstanceGetClassCategory = null,
    property_can_revert_func: GDExtensionScriptInstancePropertyCanRevert = null,
    property_get_revert_func: GDExtensionScriptInstancePropertyGetRevert = null,
    get_owner_func: GDExtensionScriptInstanceGetOwner = null,
    get_property_state_func: GDExtensionScriptInstanceGetPropertyState = null,
    get_method_list_func: GDExtensionScriptInstanceGetMethodList = null,
    free_method_list_func: GDExtensionScriptInstanceFreeMethodList = null,
    get_property_type_func: GDExtensionScriptInstanceGetPropertyType = null,
    validate_property_func: GDExtensionScriptInstanceValidateProperty = null,
    has_method_func: GDExtensionScriptInstanceHasMethod = null,
    call_func: GDExtensionScriptInstanceCall = null,
    notification_func: GDExtensionScriptInstanceNotification2 = null,
    to_string_func: GDExtensionScriptInstanceToString = null,
    refcount_incremented_func: GDExtensionScriptInstanceRefCountIncremented = null,
    refcount_decremented_func: GDExtensionScriptInstanceRefCountDecremented = null,
    get_script_func: GDExtensionScriptInstanceGetScript = null,
    is_placeholder_func: GDExtensionScriptInstanceIsPlaceholder = null,
    set_fallback_func: GDExtensionScriptInstanceSet = null,
    get_fallback_func: GDExtensionScriptInstanceGet = null,
    get_language_func: GDExtensionScriptInstanceGetLanguage = null,
    free_func: GDExtensionScriptInstanceFree = null,
};
pub const GDExtensionScriptInstanceInfo3 = extern struct {
    set_func: GDExtensionScriptInstanceSet = null,
    get_func: GDExtensionScriptInstanceGet = null,
    get_property_list_func: GDExtensionScriptInstanceGetPropertyList = null,
    free_property_list_func: GDExtensionScriptInstanceFreePropertyList2 = null,
    get_class_category_func: GDExtensionScriptInstanceGetClassCategory = null,
    property_can_revert_func: GDExtensionScriptInstancePropertyCanRevert = null,
    property_get_revert_func: GDExtensionScriptInstancePropertyGetRevert = null,
    get_owner_func: GDExtensionScriptInstanceGetOwner = null,
    get_property_state_func: GDExtensionScriptInstanceGetPropertyState = null,
    get_method_list_func: GDExtensionScriptInstanceGetMethodList = null,
    free_method_list_func: GDExtensionScriptInstanceFreeMethodList2 = null,
    get_property_type_func: GDExtensionScriptInstanceGetPropertyType = null,
    validate_property_func: GDExtensionScriptInstanceValidateProperty = null,
    has_method_func: GDExtensionScriptInstanceHasMethod = null,
    get_method_argument_count_func: GDExtensionScriptInstanceGetMethodArgumentCount = null,
    call_func: GDExtensionScriptInstanceCall = null,
    notification_func: GDExtensionScriptInstanceNotification2 = null,
    to_string_func: GDExtensionScriptInstanceToString = null,
    refcount_incremented_func: GDExtensionScriptInstanceRefCountIncremented = null,
    refcount_decremented_func: GDExtensionScriptInstanceRefCountDecremented = null,
    get_script_func: GDExtensionScriptInstanceGetScript = null,
    is_placeholder_func: GDExtensionScriptInstanceIsPlaceholder = null,
    set_fallback_func: GDExtensionScriptInstanceSet = null,
    get_fallback_func: GDExtensionScriptInstanceGet = null,
    get_language_func: GDExtensionScriptInstanceGetLanguage = null,
    free_func: GDExtensionScriptInstanceFree = null,
};
pub const GDExtensionWorkerThreadPoolGroupTask = ?*const fn (?*anyopaque, u32) callconv(.c) void;
pub const GDExtensionWorkerThreadPoolTask = ?*const fn (?*anyopaque) callconv(.c) void;
pub const GDEXTENSION_INITIALIZATION_CORE: c_int = 0;
pub const GDEXTENSION_INITIALIZATION_SERVERS: c_int = 1;
pub const GDEXTENSION_INITIALIZATION_SCENE: c_int = 2;
pub const GDEXTENSION_INITIALIZATION_EDITOR: c_int = 3;
pub const GDEXTENSION_MAX_INITIALIZATION_LEVEL: c_int = 4;
pub const GDExtensionInitializationLevel = c_uint;
pub const GDExtensionInitializeCallback = ?*const fn (p_userdata: ?*anyopaque, p_level: GDExtensionInitializationLevel) callconv(.c) void;
pub const GDExtensionDeinitializeCallback = ?*const fn (p_userdata: ?*anyopaque, p_level: GDExtensionInitializationLevel) callconv(.c) void;
pub const GDExtensionInitialization = extern struct {
    minimum_initialization_level: GDExtensionInitializationLevel = @import("std").mem.zeroes(GDExtensionInitializationLevel),
    userdata: ?*anyopaque = null,
    initialize: GDExtensionInitializeCallback = null,
    deinitialize: GDExtensionDeinitializeCallback = null,
};
pub const GDExtensionInterfaceFunctionPtr = ?*const fn (...) callconv(.c) void;
pub const GDExtensionInterfaceGetProcAddress = ?*const fn (p_function_name: [*c]const u8) callconv(.c) GDExtensionInterfaceFunctionPtr;
pub const GDExtensionInitializationFunction = ?*const fn (p_get_proc_address: GDExtensionInterfaceGetProcAddress, p_library: GDExtensionClassLibraryPtr, r_initialization: [*c]GDExtensionInitialization) callconv(.c) GDExtensionBool;
pub const GDExtensionGodotVersion = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    string: [*c]const u8 = null,
};
pub const GDExtensionGodotVersion2 = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    hex: u32 = 0,
    status: [*c]const u8 = null,
    build: [*c]const u8 = null,
    hash: [*c]const u8 = null,
    timestamp: u64 = 0,
    string: [*c]const u8 = null,
};
pub const GDExtensionMainLoopStartupCallback = ?*const fn (...) callconv(.c) void;
pub const GDExtensionMainLoopShutdownCallback = ?*const fn (...) callconv(.c) void;
pub const GDExtensionMainLoopFrameCallback = ?*const fn (...) callconv(.c) void;
pub const GDExtensionMainLoopCallbacks = extern struct {
    startup_func: GDExtensionMainLoopStartupCallback = null,
    shutdown_func: GDExtensionMainLoopShutdownCallback = null,
    frame_func: GDExtensionMainLoopFrameCallback = null,
};
pub const GDExtensionInterfaceGetGodotVersion = ?*const fn (r_godot_version: [*c]GDExtensionGodotVersion) callconv(.c) void;
pub const GDExtensionInterfaceGetGodotVersion2 = ?*const fn (r_godot_version: [*c]GDExtensionGodotVersion2) callconv(.c) void;
pub const GDExtensionInterfaceMemAlloc = ?*const fn (p_bytes: usize) callconv(.c) ?*anyopaque;
pub const GDExtensionInterfaceMemRealloc = ?*const fn (p_ptr: ?*anyopaque, p_bytes: usize) callconv(.c) ?*anyopaque;
pub const GDExtensionInterfaceMemFree = ?*const fn (p_ptr: ?*anyopaque) callconv(.c) void;
pub const GDExtensionInterfaceMemAlloc2 = ?*const fn (p_bytes: usize, p_pad_align: GDExtensionBool) callconv(.c) ?*anyopaque;
pub const GDExtensionInterfaceMemRealloc2 = ?*const fn (p_ptr: ?*anyopaque, p_bytes: usize, p_pad_align: GDExtensionBool) callconv(.c) ?*anyopaque;
pub const GDExtensionInterfaceMemFree2 = ?*const fn (p_ptr: ?*anyopaque, p_pad_align: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfacePrintError = ?*const fn (p_description: [*c]const u8, p_function: [*c]const u8, p_file: [*c]const u8, p_line: i32, p_editor_notify: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfacePrintErrorWithMessage = ?*const fn (p_description: [*c]const u8, p_message: [*c]const u8, p_function: [*c]const u8, p_file: [*c]const u8, p_line: i32, p_editor_notify: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfacePrintWarning = ?*const fn (p_description: [*c]const u8, p_function: [*c]const u8, p_file: [*c]const u8, p_line: i32, p_editor_notify: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfacePrintWarningWithMessage = ?*const fn (p_description: [*c]const u8, p_message: [*c]const u8, p_function: [*c]const u8, p_file: [*c]const u8, p_line: i32, p_editor_notify: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfacePrintScriptError = ?*const fn (p_description: [*c]const u8, p_function: [*c]const u8, p_file: [*c]const u8, p_line: i32, p_editor_notify: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfacePrintScriptErrorWithMessage = ?*const fn (p_description: [*c]const u8, p_message: [*c]const u8, p_function: [*c]const u8, p_file: [*c]const u8, p_line: i32, p_editor_notify: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceGetNativeStructSize = ?*const fn (p_name: GDExtensionConstStringNamePtr) callconv(.c) u64;
pub const GDExtensionInterfaceVariantNewCopy = ?*const fn (r_dest: GDExtensionUninitializedVariantPtr, p_src: GDExtensionConstVariantPtr) callconv(.c) void;
pub const GDExtensionInterfaceVariantNewNil = ?*const fn (r_dest: GDExtensionUninitializedVariantPtr) callconv(.c) void;
pub const GDExtensionInterfaceVariantDestroy = ?*const fn (p_self: GDExtensionVariantPtr) callconv(.c) void;
pub const GDExtensionInterfaceVariantCall = ?*const fn (p_self: GDExtensionVariantPtr, p_method: GDExtensionConstStringNamePtr, p_args: [*c]const GDExtensionConstVariantPtr, p_argument_count: GDExtensionInt, r_return: GDExtensionUninitializedVariantPtr, r_error: [*c]GDExtensionCallError) callconv(.c) void;
pub const GDExtensionInterfaceVariantCallStatic = ?*const fn (p_type: GDExtensionVariantType, p_method: GDExtensionConstStringNamePtr, p_args: [*c]const GDExtensionConstVariantPtr, p_argument_count: GDExtensionInt, r_return: GDExtensionUninitializedVariantPtr, r_error: [*c]GDExtensionCallError) callconv(.c) void;
pub const GDExtensionInterfaceVariantEvaluate = ?*const fn (p_op: GDExtensionVariantOperator, p_a: GDExtensionConstVariantPtr, p_b: GDExtensionConstVariantPtr, r_return: GDExtensionUninitializedVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantSet = ?*const fn (p_self: GDExtensionVariantPtr, p_key: GDExtensionConstVariantPtr, p_value: GDExtensionConstVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantSetNamed = ?*const fn (p_self: GDExtensionVariantPtr, p_key: GDExtensionConstStringNamePtr, p_value: GDExtensionConstVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantSetKeyed = ?*const fn (p_self: GDExtensionVariantPtr, p_key: GDExtensionConstVariantPtr, p_value: GDExtensionConstVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantSetIndexed = ?*const fn (p_self: GDExtensionVariantPtr, p_index: GDExtensionInt, p_value: GDExtensionConstVariantPtr, r_valid: [*c]GDExtensionBool, r_oob: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantGet = ?*const fn (p_self: GDExtensionConstVariantPtr, p_key: GDExtensionConstVariantPtr, r_ret: GDExtensionUninitializedVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantGetNamed = ?*const fn (p_self: GDExtensionConstVariantPtr, p_key: GDExtensionConstStringNamePtr, r_ret: GDExtensionUninitializedVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantGetKeyed = ?*const fn (p_self: GDExtensionConstVariantPtr, p_key: GDExtensionConstVariantPtr, r_ret: GDExtensionUninitializedVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantGetIndexed = ?*const fn (p_self: GDExtensionConstVariantPtr, p_index: GDExtensionInt, r_ret: GDExtensionUninitializedVariantPtr, r_valid: [*c]GDExtensionBool, r_oob: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantIterInit = ?*const fn (p_self: GDExtensionConstVariantPtr, r_iter: GDExtensionUninitializedVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceVariantIterNext = ?*const fn (p_self: GDExtensionConstVariantPtr, r_iter: GDExtensionVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceVariantIterGet = ?*const fn (p_self: GDExtensionConstVariantPtr, r_iter: GDExtensionVariantPtr, r_ret: GDExtensionUninitializedVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantHash = ?*const fn (p_self: GDExtensionConstVariantPtr) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceVariantRecursiveHash = ?*const fn (p_self: GDExtensionConstVariantPtr, p_recursion_count: GDExtensionInt) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceVariantHashCompare = ?*const fn (p_self: GDExtensionConstVariantPtr, p_other: GDExtensionConstVariantPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceVariantBooleanize = ?*const fn (p_self: GDExtensionConstVariantPtr) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceVariantDuplicate = ?*const fn (p_self: GDExtensionConstVariantPtr, r_ret: GDExtensionVariantPtr, p_deep: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceVariantStringify = ?*const fn (p_self: GDExtensionConstVariantPtr, r_ret: GDExtensionStringPtr) callconv(.c) void;
pub const GDExtensionInterfaceVariantGetType = ?*const fn (p_self: GDExtensionConstVariantPtr) callconv(.c) GDExtensionVariantType;
pub const GDExtensionInterfaceVariantHasMethod = ?*const fn (p_self: GDExtensionConstVariantPtr, p_method: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceVariantHasMember = ?*const fn (p_type: GDExtensionVariantType, p_member: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceVariantHasKey = ?*const fn (p_self: GDExtensionConstVariantPtr, p_key: GDExtensionConstVariantPtr, r_valid: [*c]GDExtensionBool) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceVariantGetObjectInstanceId = ?*const fn (p_self: GDExtensionConstVariantPtr) callconv(.c) GDObjectInstanceID;
pub const GDExtensionInterfaceVariantGetTypeName = ?*const fn (p_type: GDExtensionVariantType, r_name: GDExtensionUninitializedStringPtr) callconv(.c) void;
pub const GDExtensionInterfaceVariantGetTypeByName = ?*const fn (p_type_name: GDExtensionConstStringPtr) callconv(.c) GDExtensionVariantType;
pub const GDExtensionInterfaceVariantCanConvert = ?*const fn (p_from: GDExtensionVariantType, p_to: GDExtensionVariantType) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceVariantCanConvertStrict = ?*const fn (p_from: GDExtensionVariantType, p_to: GDExtensionVariantType) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceGetVariantFromTypeConstructor = ?*const fn (p_type: GDExtensionVariantType) callconv(.c) GDExtensionVariantFromTypeConstructorFunc;
pub const GDExtensionInterfaceGetVariantToTypeConstructor = ?*const fn (p_type: GDExtensionVariantType) callconv(.c) GDExtensionTypeFromVariantConstructorFunc;
pub const GDExtensionInterfaceGetVariantGetInternalPtrFunc = ?*const fn (p_type: GDExtensionVariantType) callconv(.c) GDExtensionVariantGetInternalPtrFunc;
pub const GDExtensionInterfaceVariantGetPtrOperatorEvaluator = ?*const fn (p_operator: GDExtensionVariantOperator, p_type_a: GDExtensionVariantType, p_type_b: GDExtensionVariantType) callconv(.c) GDExtensionPtrOperatorEvaluator;
pub const GDExtensionInterfaceVariantGetPtrBuiltinMethod = ?*const fn (p_type: GDExtensionVariantType, p_method: GDExtensionConstStringNamePtr, p_hash: GDExtensionInt) callconv(.c) GDExtensionPtrBuiltInMethod;
pub const GDExtensionInterfaceVariantGetPtrConstructor = ?*const fn (p_type: GDExtensionVariantType, p_constructor: i32) callconv(.c) GDExtensionPtrConstructor;
pub const GDExtensionInterfaceVariantGetPtrDestructor = ?*const fn (p_type: GDExtensionVariantType) callconv(.c) GDExtensionPtrDestructor;
pub const GDExtensionInterfaceVariantConstruct = ?*const fn (p_type: GDExtensionVariantType, r_base: GDExtensionUninitializedVariantPtr, p_args: [*c]const GDExtensionConstVariantPtr, p_argument_count: i32, r_error: [*c]GDExtensionCallError) callconv(.c) void;
pub const GDExtensionInterfaceVariantGetPtrSetter = ?*const fn (p_type: GDExtensionVariantType, p_member: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionPtrSetter;
pub const GDExtensionInterfaceVariantGetPtrGetter = ?*const fn (p_type: GDExtensionVariantType, p_member: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionPtrGetter;
pub const GDExtensionInterfaceVariantGetPtrIndexedSetter = ?*const fn (p_type: GDExtensionVariantType) callconv(.c) GDExtensionPtrIndexedSetter;
pub const GDExtensionInterfaceVariantGetPtrIndexedGetter = ?*const fn (p_type: GDExtensionVariantType) callconv(.c) GDExtensionPtrIndexedGetter;
pub const GDExtensionInterfaceVariantGetPtrKeyedSetter = ?*const fn (p_type: GDExtensionVariantType) callconv(.c) GDExtensionPtrKeyedSetter;
pub const GDExtensionInterfaceVariantGetPtrKeyedGetter = ?*const fn (p_type: GDExtensionVariantType) callconv(.c) GDExtensionPtrKeyedGetter;
pub const GDExtensionInterfaceVariantGetPtrKeyedChecker = ?*const fn (p_type: GDExtensionVariantType) callconv(.c) GDExtensionPtrKeyedChecker;
pub const GDExtensionInterfaceVariantGetConstantValue = ?*const fn (p_type: GDExtensionVariantType, p_constant: GDExtensionConstStringNamePtr, r_ret: GDExtensionUninitializedVariantPtr) callconv(.c) void;
pub const GDExtensionInterfaceVariantGetPtrUtilityFunction = ?*const fn (p_function: GDExtensionConstStringNamePtr, p_hash: GDExtensionInt) callconv(.c) GDExtensionPtrUtilityFunction;
pub const GDExtensionInterfaceStringNewWithLatin1Chars = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const u8) callconv(.c) void;
pub const GDExtensionInterfaceStringNewWithUtf8Chars = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const u8) callconv(.c) void;
pub const GDExtensionInterfaceStringNewWithUtf16Chars = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const char16_t) callconv(.c) void;
pub const GDExtensionInterfaceStringNewWithUtf32Chars = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const char32_t) callconv(.c) void;
pub const GDExtensionInterfaceStringNewWithWideChars = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const wchar_t) callconv(.c) void;
pub const GDExtensionInterfaceStringNewWithLatin1CharsAndLen = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const u8, p_size: GDExtensionInt) callconv(.c) void;
pub const GDExtensionInterfaceStringNewWithUtf8CharsAndLen = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const u8, p_size: GDExtensionInt) callconv(.c) void;
pub const GDExtensionInterfaceStringNewWithUtf8CharsAndLen2 = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const u8, p_size: GDExtensionInt) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceStringNewWithUtf16CharsAndLen = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const char16_t, p_char_count: GDExtensionInt) callconv(.c) void;
pub const GDExtensionInterfaceStringNewWithUtf16CharsAndLen2 = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const char16_t, p_char_count: GDExtensionInt, p_default_little_endian: GDExtensionBool) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceStringNewWithUtf32CharsAndLen = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const char32_t, p_char_count: GDExtensionInt) callconv(.c) void;
pub const GDExtensionInterfaceStringNewWithWideCharsAndLen = ?*const fn (r_dest: GDExtensionUninitializedStringPtr, p_contents: [*c]const wchar_t, p_char_count: GDExtensionInt) callconv(.c) void;
pub const GDExtensionInterfaceStringToLatin1Chars = ?*const fn (p_self: GDExtensionConstStringPtr, r_text: [*c]u8, p_max_write_length: GDExtensionInt) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceStringToUtf8Chars = ?*const fn (p_self: GDExtensionConstStringPtr, r_text: [*c]u8, p_max_write_length: GDExtensionInt) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceStringToUtf16Chars = ?*const fn (p_self: GDExtensionConstStringPtr, r_text: [*c]char16_t, p_max_write_length: GDExtensionInt) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceStringToUtf32Chars = ?*const fn (p_self: GDExtensionConstStringPtr, r_text: [*c]char32_t, p_max_write_length: GDExtensionInt) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceStringToWideChars = ?*const fn (p_self: GDExtensionConstStringPtr, r_text: [*c]wchar_t, p_max_write_length: GDExtensionInt) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceStringOperatorIndex = ?*const fn (p_self: GDExtensionStringPtr, p_index: GDExtensionInt) callconv(.c) [*c]char32_t;
pub const GDExtensionInterfaceStringOperatorIndexConst = ?*const fn (p_self: GDExtensionConstStringPtr, p_index: GDExtensionInt) callconv(.c) [*c]const char32_t;
pub const GDExtensionInterfaceStringOperatorPlusEqString = ?*const fn (p_self: GDExtensionStringPtr, p_b: GDExtensionConstStringPtr) callconv(.c) void;
pub const GDExtensionInterfaceStringOperatorPlusEqChar = ?*const fn (p_self: GDExtensionStringPtr, p_b: char32_t) callconv(.c) void;
pub const GDExtensionInterfaceStringOperatorPlusEqCstr = ?*const fn (p_self: GDExtensionStringPtr, p_b: [*c]const u8) callconv(.c) void;
pub const GDExtensionInterfaceStringOperatorPlusEqWcstr = ?*const fn (p_self: GDExtensionStringPtr, p_b: [*c]const wchar_t) callconv(.c) void;
pub const GDExtensionInterfaceStringOperatorPlusEqC32str = ?*const fn (p_self: GDExtensionStringPtr, p_b: [*c]const char32_t) callconv(.c) void;
pub const GDExtensionInterfaceStringResize = ?*const fn (p_self: GDExtensionStringPtr, p_resize: GDExtensionInt) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceStringNameNewWithLatin1Chars = ?*const fn (r_dest: GDExtensionUninitializedStringNamePtr, p_contents: [*c]const u8, p_is_static: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceStringNameNewWithUtf8Chars = ?*const fn (r_dest: GDExtensionUninitializedStringNamePtr, p_contents: [*c]const u8) callconv(.c) void;
pub const GDExtensionInterfaceStringNameNewWithUtf8CharsAndLen = ?*const fn (r_dest: GDExtensionUninitializedStringNamePtr, p_contents: [*c]const u8, p_size: GDExtensionInt) callconv(.c) void;
pub const GDExtensionInterfaceXmlParserOpenBuffer = ?*const fn (p_instance: GDExtensionObjectPtr, p_buffer: [*c]const u8, p_size: usize) callconv(.c) GDExtensionInt;
pub const GDExtensionInterfaceFileAccessStoreBuffer = ?*const fn (p_instance: GDExtensionObjectPtr, p_src: [*c]const u8, p_length: u64) callconv(.c) void;
pub const GDExtensionInterfaceFileAccessGetBuffer = ?*const fn (p_instance: GDExtensionConstObjectPtr, p_dst: [*c]u8, p_length: u64) callconv(.c) u64;
pub const GDExtensionInterfaceImagePtrw = ?*const fn (p_instance: GDExtensionObjectPtr) callconv(.c) [*c]u8;
pub const GDExtensionInterfaceImagePtr = ?*const fn (p_instance: GDExtensionObjectPtr) callconv(.c) [*c]const u8;
pub const GDExtensionInterfaceWorkerThreadPoolAddNativeGroupTask = ?*const fn (p_instance: GDExtensionObjectPtr, p_func: GDExtensionWorkerThreadPoolGroupTask, p_userdata: ?*anyopaque, p_elements: i32, p_tasks: i32, p_high_priority: GDExtensionBool, p_description: GDExtensionConstStringPtr) callconv(.c) i64;
pub const GDExtensionInterfaceWorkerThreadPoolAddNativeTask = ?*const fn (p_instance: GDExtensionObjectPtr, p_func: GDExtensionWorkerThreadPoolTask, p_userdata: ?*anyopaque, p_high_priority: GDExtensionBool, p_description: GDExtensionConstStringPtr) callconv(.c) i64;
pub const GDExtensionInterfacePackedByteArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]u8;
pub const GDExtensionInterfacePackedByteArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]const u8;
pub const GDExtensionInterfacePackedFloat32ArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]f32;
pub const GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]const f32;
pub const GDExtensionInterfacePackedFloat64ArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]f64;
pub const GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]const f64;
pub const GDExtensionInterfacePackedInt32ArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]i32;
pub const GDExtensionInterfacePackedInt32ArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]const i32;
pub const GDExtensionInterfacePackedInt64ArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]i64;
pub const GDExtensionInterfacePackedInt64ArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) [*c]const i64;
pub const GDExtensionInterfacePackedStringArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionStringPtr;
pub const GDExtensionInterfacePackedStringArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionStringPtr;
pub const GDExtensionInterfacePackedVector2ArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionTypePtr;
pub const GDExtensionInterfacePackedVector2ArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionTypePtr;
pub const GDExtensionInterfacePackedVector3ArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionTypePtr;
pub const GDExtensionInterfacePackedVector3ArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionTypePtr;
pub const GDExtensionInterfacePackedVector4ArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionTypePtr;
pub const GDExtensionInterfacePackedVector4ArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionTypePtr;
pub const GDExtensionInterfacePackedColorArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionTypePtr;
pub const GDExtensionInterfacePackedColorArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionTypePtr;
pub const GDExtensionInterfaceArrayOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionVariantPtr;
pub const GDExtensionInterfaceArrayOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_index: GDExtensionInt) callconv(.c) GDExtensionVariantPtr;
pub const GDExtensionInterfaceArrayRef = ?*const fn (p_self: GDExtensionTypePtr, p_from: GDExtensionConstTypePtr) callconv(.c) void;
pub const GDExtensionInterfaceArraySetTyped = ?*const fn (p_self: GDExtensionTypePtr, p_type: GDExtensionVariantType, p_class_name: GDExtensionConstStringNamePtr, p_script: GDExtensionConstVariantPtr) callconv(.c) void;
pub const GDExtensionInterfaceDictionaryOperatorIndex = ?*const fn (p_self: GDExtensionTypePtr, p_key: GDExtensionConstVariantPtr) callconv(.c) GDExtensionVariantPtr;
pub const GDExtensionInterfaceDictionaryOperatorIndexConst = ?*const fn (p_self: GDExtensionConstTypePtr, p_key: GDExtensionConstVariantPtr) callconv(.c) GDExtensionVariantPtr;
pub const GDExtensionInterfaceDictionarySetTyped = ?*const fn (p_self: GDExtensionTypePtr, p_key_type: GDExtensionVariantType, p_key_class_name: GDExtensionConstStringNamePtr, p_key_script: GDExtensionConstVariantPtr, p_value_type: GDExtensionVariantType, p_value_class_name: GDExtensionConstStringNamePtr, p_value_script: GDExtensionConstVariantPtr) callconv(.c) void;
pub const GDExtensionInterfaceObjectMethodBindCall = ?*const fn (p_method_bind: GDExtensionMethodBindPtr, p_instance: GDExtensionObjectPtr, p_args: [*c]const GDExtensionConstVariantPtr, p_arg_count: GDExtensionInt, r_ret: GDExtensionUninitializedVariantPtr, r_error: [*c]GDExtensionCallError) callconv(.c) void;
pub const GDExtensionInterfaceObjectMethodBindPtrcall = ?*const fn (p_method_bind: GDExtensionMethodBindPtr, p_instance: GDExtensionObjectPtr, p_args: [*c]const GDExtensionConstTypePtr, r_ret: GDExtensionTypePtr) callconv(.c) void;
pub const GDExtensionInterfaceObjectDestroy = ?*const fn (p_o: GDExtensionObjectPtr) callconv(.c) void;
pub const GDExtensionInterfaceGlobalGetSingleton = ?*const fn (p_name: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionInterfaceObjectGetInstanceBinding = ?*const fn (p_o: GDExtensionObjectPtr, p_token: ?*anyopaque, p_callbacks: [*c]const GDExtensionInstanceBindingCallbacks) callconv(.c) ?*anyopaque;
pub const GDExtensionInterfaceObjectSetInstanceBinding = ?*const fn (p_o: GDExtensionObjectPtr, p_token: ?*anyopaque, p_binding: ?*anyopaque, p_callbacks: [*c]const GDExtensionInstanceBindingCallbacks) callconv(.c) void;
pub const GDExtensionInterfaceObjectFreeInstanceBinding = ?*const fn (p_o: GDExtensionObjectPtr, p_token: ?*anyopaque) callconv(.c) void;
pub const GDExtensionInterfaceObjectSetInstance = ?*const fn (p_o: GDExtensionObjectPtr, p_classname: GDExtensionConstStringNamePtr, p_instance: GDExtensionClassInstancePtr) callconv(.c) void;
pub const GDExtensionInterfaceObjectGetClassName = ?*const fn (p_object: GDExtensionConstObjectPtr, p_library: GDExtensionClassLibraryPtr, r_class_name: GDExtensionUninitializedStringNamePtr) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceObjectCastTo = ?*const fn (p_object: GDExtensionConstObjectPtr, p_class_tag: ?*anyopaque) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionInterfaceObjectGetInstanceFromId = ?*const fn (p_instance_id: GDObjectInstanceID) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionInterfaceObjectGetInstanceId = ?*const fn (p_object: GDExtensionConstObjectPtr) callconv(.c) GDObjectInstanceID;
pub const GDExtensionInterfaceObjectHasScriptMethod = ?*const fn (p_object: GDExtensionConstObjectPtr, p_method: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionBool;
pub const GDExtensionInterfaceObjectCallScriptMethod = ?*const fn (p_object: GDExtensionObjectPtr, p_method: GDExtensionConstStringNamePtr, p_args: [*c]const GDExtensionConstVariantPtr, p_argument_count: GDExtensionInt, r_return: GDExtensionUninitializedVariantPtr, r_error: [*c]GDExtensionCallError) callconv(.c) void;
pub const GDExtensionInterfaceRefGetObject = ?*const fn (p_ref: GDExtensionConstRefPtr) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionInterfaceRefSetObject = ?*const fn (p_ref: GDExtensionRefPtr, p_object: GDExtensionObjectPtr) callconv(.c) void;
pub const GDExtensionInterfaceScriptInstanceCreate = ?*const fn (p_info: [*c]const GDExtensionScriptInstanceInfo, p_instance_data: GDExtensionScriptInstanceDataPtr) callconv(.c) GDExtensionScriptInstancePtr;
pub const GDExtensionInterfaceScriptInstanceCreate2 = ?*const fn (p_info: [*c]const GDExtensionScriptInstanceInfo2, p_instance_data: GDExtensionScriptInstanceDataPtr) callconv(.c) GDExtensionScriptInstancePtr;
pub const GDExtensionInterfaceScriptInstanceCreate3 = ?*const fn (p_info: [*c]const GDExtensionScriptInstanceInfo3, p_instance_data: GDExtensionScriptInstanceDataPtr) callconv(.c) GDExtensionScriptInstancePtr;
pub const GDExtensionInterfacePlaceHolderScriptInstanceCreate = ?*const fn (p_language: GDExtensionObjectPtr, p_script: GDExtensionObjectPtr, p_owner: GDExtensionObjectPtr) callconv(.c) GDExtensionScriptInstancePtr;
pub const GDExtensionInterfacePlaceHolderScriptInstanceUpdate = ?*const fn (p_placeholder: GDExtensionScriptInstancePtr, p_properties: GDExtensionConstTypePtr, p_values: GDExtensionConstTypePtr) callconv(.c) void;
pub const GDExtensionInterfaceObjectGetScriptInstance = ?*const fn (p_object: GDExtensionConstObjectPtr, p_language: GDExtensionObjectPtr) callconv(.c) GDExtensionScriptInstanceDataPtr;
pub const GDExtensionInterfaceObjectSetScriptInstance = ?*const fn (p_object: GDExtensionObjectPtr, p_script_instance: GDExtensionScriptInstanceDataPtr) callconv(.c) void;
pub const GDExtensionInterfaceCallableCustomCreate = ?*const fn (r_callable: GDExtensionUninitializedTypePtr, p_callable_custom_info: [*c]GDExtensionCallableCustomInfo) callconv(.c) void;
pub const GDExtensionInterfaceCallableCustomCreate2 = ?*const fn (r_callable: GDExtensionUninitializedTypePtr, p_callable_custom_info: [*c]GDExtensionCallableCustomInfo2) callconv(.c) void;
pub const GDExtensionInterfaceCallableCustomGetUserData = ?*const fn (p_callable: GDExtensionConstTypePtr, p_token: ?*anyopaque) callconv(.c) ?*anyopaque;
pub const GDExtensionInterfaceClassdbConstructObject = ?*const fn (p_classname: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionInterfaceClassdbConstructObject2 = ?*const fn (p_classname: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionInterfaceClassdbConstructObject3 = ?*const fn (p_classname: GDExtensionConstStringNamePtr) callconv(.c) GDExtensionObjectPtr;
pub const GDExtensionInterfaceClassdbGetMethodBind = ?*const fn (p_classname: GDExtensionConstStringNamePtr, p_methodname: GDExtensionConstStringNamePtr, p_hash: GDExtensionInt) callconv(.c) GDExtensionMethodBindPtr;
pub const GDExtensionInterfaceClassdbGetClassTag = ?*const fn (p_classname: GDExtensionConstStringNamePtr) callconv(.c) ?*anyopaque;
pub const GDExtensionInterfaceClassdbRegisterExtensionClass = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_parent_class_name: GDExtensionConstStringNamePtr, p_extension_funcs: [*c]const GDExtensionClassCreationInfo) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClass2 = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_parent_class_name: GDExtensionConstStringNamePtr, p_extension_funcs: [*c]const GDExtensionClassCreationInfo2) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClass3 = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_parent_class_name: GDExtensionConstStringNamePtr, p_extension_funcs: [*c]const GDExtensionClassCreationInfo3) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClass4 = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_parent_class_name: GDExtensionConstStringNamePtr, p_extension_funcs: [*c]const GDExtensionClassCreationInfo4) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClass5 = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_parent_class_name: GDExtensionConstStringNamePtr, p_extension_funcs: [*c]const GDExtensionClassCreationInfo5) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClass6 = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_parent_class_name: GDExtensionConstStringNamePtr, p_extension_funcs: [*c]const GDExtensionClassCreationInfo6) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClassMethod = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_method_info: [*c]const GDExtensionClassMethodInfo) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClassVirtualMethod = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_method_info: [*c]const GDExtensionClassVirtualMethodInfo) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClassIntegerConstant = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_enum_name: GDExtensionConstStringNamePtr, p_constant_name: GDExtensionConstStringNamePtr, p_constant_value: GDExtensionInt, p_is_bitfield: GDExtensionBool) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClassProperty = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_info: [*c]const GDExtensionPropertyInfo, p_setter: GDExtensionConstStringNamePtr, p_getter: GDExtensionConstStringNamePtr) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClassPropertyIndexed = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_info: [*c]const GDExtensionPropertyInfo, p_setter: GDExtensionConstStringNamePtr, p_getter: GDExtensionConstStringNamePtr, p_index: GDExtensionInt) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClassPropertyGroup = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_group_name: GDExtensionConstStringPtr, p_prefix: GDExtensionConstStringPtr) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClassPropertySubgroup = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_subgroup_name: GDExtensionConstStringPtr, p_prefix: GDExtensionConstStringPtr) callconv(.c) void;
pub const GDExtensionInterfaceClassdbRegisterExtensionClassSignal = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr, p_signal_name: GDExtensionConstStringNamePtr, p_argument_info: [*c]const GDExtensionPropertyInfo, p_argument_count: GDExtensionInt) callconv(.c) void;
pub const GDExtensionInterfaceClassdbUnregisterExtensionClass = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_class_name: GDExtensionConstStringNamePtr) callconv(.c) void;
pub const GDExtensionInterfaceGetLibraryPath = ?*const fn (p_library: GDExtensionClassLibraryPtr, r_path: GDExtensionUninitializedStringPtr) callconv(.c) void;
pub const GDExtensionInterfaceEditorAddPlugin = ?*const fn (p_class_name: GDExtensionConstStringNamePtr) callconv(.c) void;
pub const GDExtensionInterfaceEditorRemovePlugin = ?*const fn (p_class_name: GDExtensionConstStringNamePtr) callconv(.c) void;
pub const GDExtensionsInterfaceEditorHelpLoadXmlFromUtf8Chars = ?*const fn (p_data: [*c]const u8) callconv(.c) void;
pub const GDExtensionsInterfaceEditorHelpLoadXmlFromUtf8CharsAndLen = ?*const fn (p_data: [*c]const u8, p_size: GDExtensionInt) callconv(.c) void;
pub const GDExtensionInterfaceEditorRegisterGetClassesUsedCallback = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_callback: GDExtensionEditorGetClassesUsedCallback) callconv(.c) void;
pub const GDExtensionInterfaceRegisterMainLoopCallbacks = ?*const fn (p_library: GDExtensionClassLibraryPtr, p_callbacks: [*c]const GDExtensionMainLoopCallbacks) callconv(.c) void;

pub const __VERSION__ = "Aro aro-zig";
pub const __Aro__ = "";
pub const __STDC__ = @as(c_int, 1);
pub const __STDC_HOSTED__ = @as(c_int, 1);
pub const __STDC_UTF_16__ = @as(c_int, 1);
pub const __STDC_UTF_32__ = @as(c_int, 1);
pub const __STDC_EMBED_NOT_FOUND__ = @as(c_int, 0);
pub const __STDC_EMBED_FOUND__ = @as(c_int, 1);
pub const __STDC_EMBED_EMPTY__ = @as(c_int, 2);
pub const __STDC_VERSION__ = @as(c_long, 201710);
pub const __GNUC__ = @as(c_int, 7);
pub const __GNUC_MINOR__ = @as(c_int, 1);
pub const __GNUC_PATCHLEVEL__ = @as(c_int, 0);
pub const __ARO_EMULATE_NO__ = @as(c_int, 0);
pub const __ARO_EMULATE_CLANG__ = @as(c_int, 1);
pub const __ARO_EMULATE_GCC__ = @as(c_int, 2);
pub const __ARO_EMULATE_MSVC__ = @as(c_int, 3);
pub const __ARO_EMULATE__ = __ARO_EMULATE_GCC__;
pub inline fn __building_module(x: anytype) @TypeOf(@as(c_int, 0)) {
    _ = &x;
    return @as(c_int, 0);
}
pub const linux = @as(c_int, 1);
pub const __linux = @as(c_int, 1);
pub const __linux__ = @as(c_int, 1);
pub const unix = @as(c_int, 1);
pub const __unix = @as(c_int, 1);
pub const __unix__ = @as(c_int, 1);
pub const __code_model_small__ = @as(c_int, 1);
pub const __amd64__ = @as(c_int, 1);
pub const __amd64 = @as(c_int, 1);
pub const __x86_64__ = @as(c_int, 1);
pub const __x86_64 = @as(c_int, 1);
pub const __SEG_GS = @as(c_int, 1);
pub const __SEG_FS = @as(c_int, 1);
pub const __seg_gs = @compileError("unable to translate macro: undefined identifier `address_space`");
// <builtin>:33:9
pub const __seg_fs = @compileError("unable to translate macro: undefined identifier `address_space`");
// <builtin>:34:9
pub const __LAHF_SAHF__ = @as(c_int, 1);
pub const __AES__ = @as(c_int, 1);
pub const __VAES__ = @as(c_int, 1);
pub const __PCLMUL__ = @as(c_int, 1);
pub const __VPCLMULQDQ__ = @as(c_int, 1);
pub const __LZCNT__ = @as(c_int, 1);
pub const __RDRND__ = @as(c_int, 1);
pub const __FSGSBASE__ = @as(c_int, 1);
pub const __BMI__ = @as(c_int, 1);
pub const __BMI2__ = @as(c_int, 1);
pub const __POPCNT__ = @as(c_int, 1);
pub const __RTM__ = @as(c_int, 1);
pub const __PRFCHW__ = @as(c_int, 1);
pub const __RDSEED__ = @as(c_int, 1);
pub const __ADX__ = @as(c_int, 1);
pub const __MOVBE__ = @as(c_int, 1);
pub const __FMA__ = @as(c_int, 1);
pub const __F16C__ = @as(c_int, 1);
pub const __GFNI__ = @as(c_int, 1);
pub const __AVX10_1__ = @as(c_int, 1);
pub const __AVX10_1_512__ = @as(c_int, 1);
pub const __AVX512CD__ = @as(c_int, 1);
pub const __AVX512VPOPCNTDQ__ = @as(c_int, 1);
pub const __AVX512VNNI__ = @as(c_int, 1);
pub const __AVX512BF16__ = @as(c_int, 1);
pub const __AVX512FP16__ = @as(c_int, 1);
pub const __AVX512DQ__ = @as(c_int, 1);
pub const __AVX512BITALG__ = @as(c_int, 1);
pub const __AVX512BW__ = @as(c_int, 1);
pub const __AVX512VL__ = @as(c_int, 1);
pub const __EVEX256__ = @as(c_int, 1);
pub const __AVX512VBMI__ = @as(c_int, 1);
pub const __AVX512VBMI2__ = @as(c_int, 1);
pub const __AVX512IFMA__ = @as(c_int, 1);
pub const __SHA__ = @as(c_int, 1);
pub const __FXSR__ = @as(c_int, 1);
pub const __XSAVE__ = @as(c_int, 1);
pub const __XSAVEOPT__ = @as(c_int, 1);
pub const __XSAVEC__ = @as(c_int, 1);
pub const __XSAVES__ = @as(c_int, 1);
pub const __PKU__ = @as(c_int, 1);
pub const __CLFLUSHOPT__ = @as(c_int, 1);
pub const __CLWB__ = @as(c_int, 1);
pub const __WBNOINVD__ = @as(c_int, 1);
pub const __PREFETCHI__ = @as(c_int, 1);
pub const __RDPID__ = @as(c_int, 1);
pub const __CLDEMOTE__ = @as(c_int, 1);
pub const __MOVDIRI__ = @as(c_int, 1);
pub const __MOVDIR64B__ = @as(c_int, 1);
pub const __INVPCID__ = @as(c_int, 1);
pub const __AMX_TILE__ = @as(c_int, 1);
pub const __AMX_INT8__ = @as(c_int, 1);
pub const __AMX_BF16__ = @as(c_int, 1);
pub const __AMX_FP16__ = @as(c_int, 1);
pub const __AVXVNNI__ = @as(c_int, 1);
pub const __SERIALIZE__ = @as(c_int, 1);
pub const __TSXLDTRK__ = @as(c_int, 1);
pub const __CRC32__ = @as(c_int, 1);
pub const __AVX512F__ = @as(c_int, 1);
pub const __AVX2__ = @as(c_int, 1);
pub const __AVX__ = @as(c_int, 1);
pub const __SSE4_2__ = @as(c_int, 1);
pub const __SSE4_1__ = @as(c_int, 1);
pub const __SSSE3__ = @as(c_int, 1);
pub const __SSE3__ = @as(c_int, 1);
pub const __SSE2__ = @as(c_int, 1);
pub const __SSE__ = @as(c_int, 1);
pub const __SSE_MATH__ = @as(c_int, 1);
pub const __MMX__ = @as(c_int, 1);
pub const __GCC_HAVE_SYNC_COMPARE_AND_SWAP_8 = @as(c_int, 1);
pub const __SIZEOF_FLOAT128__ = @as(c_int, 16);
pub const _LP64 = @as(c_int, 1);
pub const __LP64__ = @as(c_int, 1);
pub const __FLOAT128__ = @as(c_int, 1);
pub const __ORDER_LITTLE_ENDIAN__ = @as(c_int, 1234);
pub const __ORDER_BIG_ENDIAN__ = @as(c_int, 4321);
pub const __ORDER_PDP_ENDIAN__ = @as(c_int, 3412);
pub const __BYTE_ORDER__ = __ORDER_LITTLE_ENDIAN__;
pub const __LITTLE_ENDIAN__ = @as(c_int, 1);
pub const __ELF__ = @as(c_int, 1);
pub const __ATOMIC_RELAXED = @as(c_int, 0);
pub const __ATOMIC_CONSUME = @as(c_int, 1);
pub const __ATOMIC_ACQUIRE = @as(c_int, 2);
pub const __ATOMIC_RELEASE = @as(c_int, 3);
pub const __ATOMIC_ACQ_REL = @as(c_int, 4);
pub const __ATOMIC_SEQ_CST = @as(c_int, 5);
pub const __ATOMIC_BOOL_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_CHAR_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_CHAR16_T_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_CHAR32_T_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_WCHAR_T_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_WINT_T_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_SHORT_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_INT_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_LONG_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_LLONG_LOCK_FREE = @as(c_int, 1);
pub const __ATOMIC_POINTER_LOCK_FREE = @as(c_int, 1);
pub const __WINT_UNSIGNED__ = @as(c_int, 1);
pub const __CHAR_BIT__ = @as(c_int, 8);
pub const __BOOL_WIDTH__ = @as(c_int, 8);
pub const __SCHAR_MAX__ = @as(c_int, 127);
pub const __SCHAR_WIDTH__ = @as(c_int, 8);
pub const __SHRT_MAX__ = @as(c_int, 32767);
pub const __SHRT_WIDTH__ = @as(c_int, 16);
pub const __INT_MAX__ = __helpers.promoteIntLiteral(c_int, 2147483647, .decimal);
pub const __INT_WIDTH__ = @as(c_int, 32);
pub const __LONG_MAX__ = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const __LONG_WIDTH__ = @as(c_int, 64);
pub const __LONG_LONG_MAX__ = @as(c_longlong, 9223372036854775807);
pub const __LONG_LONG_WIDTH__ = @as(c_int, 64);
pub const __WCHAR_MAX__ = __helpers.promoteIntLiteral(c_int, 2147483647, .decimal);
pub const __WCHAR_WIDTH__ = @as(c_int, 32);
pub const __WINT_MAX__ = __helpers.promoteIntLiteral(c_uint, 4294967295, .decimal);
pub const __WINT_WIDTH__ = @as(c_int, 32);
pub const __INTMAX_MAX__ = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const __INTMAX_WIDTH__ = @as(c_int, 64);
pub const __SIZE_MAX__ = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const __SIZE_WIDTH__ = @as(c_int, 64);
pub const __UINTMAX_MAX__ = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const __UINTMAX_WIDTH__ = @as(c_int, 64);
pub const __PTRDIFF_MAX__ = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const __PTRDIFF_WIDTH__ = @as(c_int, 64);
pub const __INTPTR_MAX__ = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const __INTPTR_WIDTH__ = @as(c_int, 64);
pub const __UINTPTR_MAX__ = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const __UINTPTR_WIDTH__ = @as(c_int, 64);
pub const __SIG_ATOMIC_MAX__ = __helpers.promoteIntLiteral(c_int, 2147483647, .decimal);
pub const __SIG_ATOMIC_WIDTH__ = @as(c_int, 32);
pub const __BITINT_MAXWIDTH__ = __helpers.promoteIntLiteral(c_int, 65535, .decimal);
pub const __SIZEOF_FLOAT__ = @as(c_int, 4);
pub const __SIZEOF_DOUBLE__ = @as(c_int, 8);
pub const __SIZEOF_LONG_DOUBLE__ = @as(c_int, 10);
pub const __SIZEOF_SHORT__ = @as(c_int, 2);
pub const __SIZEOF_INT__ = @as(c_int, 4);
pub const __SIZEOF_LONG__ = @as(c_int, 8);
pub const __SIZEOF_LONG_LONG__ = @as(c_int, 8);
pub const __SIZEOF_POINTER__ = @as(c_int, 8);
pub const __SIZEOF_PTRDIFF_T__ = @as(c_int, 8);
pub const __SIZEOF_SIZE_T__ = @as(c_int, 8);
pub const __SIZEOF_WCHAR_T__ = @as(c_int, 4);
pub const __SIZEOF_WINT_T__ = @as(c_int, 4);
pub const __SIZEOF_INT128__ = @as(c_int, 16);
pub const __INTPTR_TYPE__ = c_long;
pub const __UINTPTR_TYPE__ = c_ulong;
pub const __INTMAX_TYPE__ = c_long;
pub const __INTMAX_C_SUFFIX__ = @compileError("unable to translate macro: undefined identifier `L`");
// <builtin>:181:9
pub const __INTMAX_C = __helpers.L_SUFFIX;
pub const __UINTMAX_TYPE__ = c_ulong;
pub const __UINTMAX_C_SUFFIX__ = @compileError("unable to translate macro: undefined identifier `UL`");
// <builtin>:184:9
pub const __UINTMAX_C = __helpers.UL_SUFFIX;
pub const __PTRDIFF_TYPE__ = c_long;
pub const __SIZE_TYPE__ = c_ulong;
pub const __WCHAR_TYPE__ = c_int;
pub const __WINT_TYPE__ = c_uint;
pub const __CHAR16_TYPE__ = c_ushort;
pub const __CHAR32_TYPE__ = c_uint;
pub const __INT8_TYPE__ = i8;
pub const __INT8_FMTd__ = "hhd";
pub const __INT8_FMTi__ = "hhi";
pub const __INT8_C_SUFFIX__ = "";
pub inline fn __INT8_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub const __INT16_TYPE__ = c_short;
pub const __INT16_FMTd__ = "hd";
pub const __INT16_FMTi__ = "hi";
pub const __INT16_C_SUFFIX__ = "";
pub inline fn __INT16_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub const __INT32_TYPE__ = c_int;
pub const __INT32_FMTd__ = "d";
pub const __INT32_FMTi__ = "i";
pub const __INT32_C_SUFFIX__ = "";
pub inline fn __INT32_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub const __INT64_TYPE__ = c_long;
pub const __INT64_FMTd__ = "ld";
pub const __INT64_FMTi__ = "li";
pub const __INT64_C_SUFFIX__ = @compileError("unable to translate macro: undefined identifier `L`");
// <builtin>:210:9
pub const __INT64_C = __helpers.L_SUFFIX;
pub const __UINT8_TYPE__ = u8;
pub const __UINT8_FMTo__ = "hho";
pub const __UINT8_FMTu__ = "hhu";
pub const __UINT8_FMTx__ = "hhx";
pub const __UINT8_FMTX__ = "hhX";
pub const __UINT8_C_SUFFIX__ = "";
pub inline fn __UINT8_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub const __UINT8_MAX__ = @as(c_int, 255);
pub const __INT8_MAX__ = @as(c_int, 127);
pub const __UINT16_TYPE__ = c_ushort;
pub const __UINT16_FMTo__ = "ho";
pub const __UINT16_FMTu__ = "hu";
pub const __UINT16_FMTx__ = "hx";
pub const __UINT16_FMTX__ = "hX";
pub const __UINT16_C_SUFFIX__ = "";
pub inline fn __UINT16_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub const __UINT16_MAX__ = __helpers.promoteIntLiteral(c_int, 65535, .decimal);
pub const __INT16_MAX__ = @as(c_int, 32767);
pub const __UINT32_TYPE__ = c_uint;
pub const __UINT32_FMTo__ = "o";
pub const __UINT32_FMTu__ = "u";
pub const __UINT32_FMTx__ = "x";
pub const __UINT32_FMTX__ = "X";
pub const __UINT32_C_SUFFIX__ = @compileError("unable to translate macro: undefined identifier `U`");
// <builtin>:235:9
pub const __UINT32_C = __helpers.U_SUFFIX;
pub const __UINT32_MAX__ = __helpers.promoteIntLiteral(c_uint, 4294967295, .decimal);
pub const __INT32_MAX__ = __helpers.promoteIntLiteral(c_int, 2147483647, .decimal);
pub const __UINT64_TYPE__ = c_ulong;
pub const __UINT64_FMTo__ = "lo";
pub const __UINT64_FMTu__ = "lu";
pub const __UINT64_FMTx__ = "lx";
pub const __UINT64_FMTX__ = "lX";
pub const __UINT64_C_SUFFIX__ = @compileError("unable to translate macro: undefined identifier `UL`");
// <builtin>:244:9
pub const __UINT64_C = __helpers.UL_SUFFIX;
pub const __UINT64_MAX__ = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const __INT64_MAX__ = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const __INT_LEAST8_TYPE__ = i8;
pub const __INT_LEAST8_MAX__ = @as(c_int, 127);
pub const __INT_LEAST8_WIDTH__ = @as(c_int, 8);
pub const INT_LEAST8_FMTd__ = "hhd";
pub const INT_LEAST8_FMTi__ = "hhi";
pub const __UINT_LEAST8_TYPE__ = u8;
pub const __UINT_LEAST8_MAX__ = @as(c_int, 255);
pub const UINT_LEAST8_FMTo__ = "hho";
pub const UINT_LEAST8_FMTu__ = "hhu";
pub const UINT_LEAST8_FMTx__ = "hhx";
pub const UINT_LEAST8_FMTX__ = "hhX";
pub const __INT_FAST8_TYPE__ = i8;
pub const __INT_FAST8_MAX__ = @as(c_int, 127);
pub const __INT_FAST8_WIDTH__ = @as(c_int, 8);
pub const INT_FAST8_FMTd__ = "hhd";
pub const INT_FAST8_FMTi__ = "hhi";
pub const __UINT_FAST8_TYPE__ = u8;
pub const __UINT_FAST8_MAX__ = @as(c_int, 255);
pub const UINT_FAST8_FMTo__ = "hho";
pub const UINT_FAST8_FMTu__ = "hhu";
pub const UINT_FAST8_FMTx__ = "hhx";
pub const UINT_FAST8_FMTX__ = "hhX";
pub const __INT_LEAST16_TYPE__ = c_short;
pub const __INT_LEAST16_MAX__ = @as(c_int, 32767);
pub const __INT_LEAST16_WIDTH__ = @as(c_int, 16);
pub const INT_LEAST16_FMTd__ = "hd";
pub const INT_LEAST16_FMTi__ = "hi";
pub const __UINT_LEAST16_TYPE__ = c_ushort;
pub const __UINT_LEAST16_MAX__ = __helpers.promoteIntLiteral(c_int, 65535, .decimal);
pub const UINT_LEAST16_FMTo__ = "ho";
pub const UINT_LEAST16_FMTu__ = "hu";
pub const UINT_LEAST16_FMTx__ = "hx";
pub const UINT_LEAST16_FMTX__ = "hX";
pub const __INT_FAST16_TYPE__ = c_short;
pub const __INT_FAST16_MAX__ = @as(c_int, 32767);
pub const __INT_FAST16_WIDTH__ = @as(c_int, 16);
pub const INT_FAST16_FMTd__ = "hd";
pub const INT_FAST16_FMTi__ = "hi";
pub const __UINT_FAST16_TYPE__ = c_ushort;
pub const __UINT_FAST16_MAX__ = __helpers.promoteIntLiteral(c_int, 65535, .decimal);
pub const UINT_FAST16_FMTo__ = "ho";
pub const UINT_FAST16_FMTu__ = "hu";
pub const UINT_FAST16_FMTx__ = "hx";
pub const UINT_FAST16_FMTX__ = "hX";
pub const __INT_LEAST32_TYPE__ = c_int;
pub const __INT_LEAST32_MAX__ = __helpers.promoteIntLiteral(c_int, 2147483647, .decimal);
pub const __INT_LEAST32_WIDTH__ = @as(c_int, 32);
pub const INT_LEAST32_FMTd__ = "d";
pub const INT_LEAST32_FMTi__ = "i";
pub const __UINT_LEAST32_TYPE__ = c_uint;
pub const __UINT_LEAST32_MAX__ = __helpers.promoteIntLiteral(c_uint, 4294967295, .decimal);
pub const UINT_LEAST32_FMTo__ = "o";
pub const UINT_LEAST32_FMTu__ = "u";
pub const UINT_LEAST32_FMTx__ = "x";
pub const UINT_LEAST32_FMTX__ = "X";
pub const __INT_FAST32_TYPE__ = c_int;
pub const __INT_FAST32_MAX__ = __helpers.promoteIntLiteral(c_int, 2147483647, .decimal);
pub const __INT_FAST32_WIDTH__ = @as(c_int, 32);
pub const INT_FAST32_FMTd__ = "d";
pub const INT_FAST32_FMTi__ = "i";
pub const __UINT_FAST32_TYPE__ = c_uint;
pub const __UINT_FAST32_MAX__ = __helpers.promoteIntLiteral(c_uint, 4294967295, .decimal);
pub const UINT_FAST32_FMTo__ = "o";
pub const UINT_FAST32_FMTu__ = "u";
pub const UINT_FAST32_FMTx__ = "x";
pub const UINT_FAST32_FMTX__ = "X";
pub const __INT_LEAST64_TYPE__ = c_long;
pub const __INT_LEAST64_MAX__ = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const __INT_LEAST64_WIDTH__ = @as(c_int, 64);
pub const INT_LEAST64_FMTd__ = "ld";
pub const INT_LEAST64_FMTi__ = "li";
pub const __UINT_LEAST64_TYPE__ = c_ulong;
pub const __UINT_LEAST64_MAX__ = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const UINT_LEAST64_FMTo__ = "lo";
pub const UINT_LEAST64_FMTu__ = "lu";
pub const UINT_LEAST64_FMTx__ = "lx";
pub const UINT_LEAST64_FMTX__ = "lX";
pub const __INT_FAST64_TYPE__ = c_long;
pub const __INT_FAST64_MAX__ = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const __INT_FAST64_WIDTH__ = @as(c_int, 64);
pub const INT_FAST64_FMTd__ = "ld";
pub const INT_FAST64_FMTi__ = "li";
pub const __UINT_FAST64_TYPE__ = c_ulong;
pub const __UINT_FAST64_MAX__ = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const UINT_FAST64_FMTo__ = "lo";
pub const UINT_FAST64_FMTu__ = "lu";
pub const UINT_FAST64_FMTx__ = "lx";
pub const UINT_FAST64_FMTX__ = "lX";
pub const __FLT16_DENORM_MIN__ = @as(f16, 5.9604644775390625e-8);
pub const __FLT16_HAS_DENORM__ = "";
pub const __FLT16_DIG__ = @as(c_int, 3);
pub const __FLT16_DECIMAL_DIG__ = @as(c_int, 5);
pub const __FLT16_EPSILON__ = @as(f16, 9.765625e-4);
pub const __FLT16_HAS_INFINITY__ = "";
pub const __FLT16_HAS_QUIET_NAN__ = "";
pub const __FLT16_MANT_DIG__ = @as(c_int, 11);
pub const __FLT16_MAX_10_EXP__ = @as(c_int, 4);
pub const __FLT16_MAX_EXP__ = @as(c_int, 16);
pub const __FLT16_MAX__ = @as(f16, 6.5504e+4);
pub const __FLT16_MIN_10_EXP__ = -@as(c_int, 4);
pub const __FLT16_MIN_EXP__ = -@as(c_int, 13);
pub const __FLT16_MIN__ = @as(f16, 6.103515625e-5);
pub const __FLT_DENORM_MIN__ = @as(f32, 1.40129846e-45);
pub const __FLT_HAS_DENORM__ = "";
pub const __FLT_DIG__ = @as(c_int, 6);
pub const __FLT_DECIMAL_DIG__ = @as(c_int, 9);
pub const __FLT_EPSILON__ = @as(f32, 1.19209290e-7);
pub const __FLT_HAS_INFINITY__ = "";
pub const __FLT_HAS_QUIET_NAN__ = "";
pub const __FLT_MANT_DIG__ = @as(c_int, 24);
pub const __FLT_MAX_10_EXP__ = @as(c_int, 38);
pub const __FLT_MAX_EXP__ = @as(c_int, 128);
pub const __FLT_MAX__ = @as(f32, 3.40282347e+38);
pub const __FLT_MIN_10_EXP__ = -@as(c_int, 37);
pub const __FLT_MIN_EXP__ = -@as(c_int, 125);
pub const __FLT_MIN__ = @as(f32, 1.17549435e-38);
pub const __DBL_DENORM_MIN__ = @as(f64, 4.9406564584124654e-324);
pub const __DBL_HAS_DENORM__ = "";
pub const __DBL_DIG__ = @as(c_int, 15);
pub const __DBL_DECIMAL_DIG__ = @as(c_int, 17);
pub const __DBL_EPSILON__ = @as(f64, 2.2204460492503131e-16);
pub const __DBL_HAS_INFINITY__ = "";
pub const __DBL_HAS_QUIET_NAN__ = "";
pub const __DBL_MANT_DIG__ = @as(c_int, 53);
pub const __DBL_MAX_10_EXP__ = @as(c_int, 308);
pub const __DBL_MAX_EXP__ = @as(c_int, 1024);
pub const __DBL_MAX__ = @as(f64, 1.7976931348623157e+308);
pub const __DBL_MIN_10_EXP__ = -@as(c_int, 307);
pub const __DBL_MIN_EXP__ = -@as(c_int, 1021);
pub const __DBL_MIN__ = @as(f64, 2.2250738585072014e-308);
pub const __LDBL_DENORM_MIN__ = @as(c_longdouble, 3.64519953188247460253e-4951);
pub const __LDBL_HAS_DENORM__ = "";
pub const __LDBL_DIG__ = @as(c_int, 18);
pub const __LDBL_DECIMAL_DIG__ = @as(c_int, 21);
pub const __LDBL_EPSILON__ = @as(c_longdouble, 1.08420217248550443401e-19);
pub const __LDBL_HAS_INFINITY__ = "";
pub const __LDBL_HAS_QUIET_NAN__ = "";
pub const __LDBL_MANT_DIG__ = @as(c_int, 64);
pub const __LDBL_MAX_10_EXP__ = @as(c_int, 4932);
pub const __LDBL_MAX_EXP__ = @as(c_int, 16384);
pub const __LDBL_MAX__ = @as(c_longdouble, 1.18973149535723176502e+4932);
pub const __LDBL_MIN_10_EXP__ = -@as(c_int, 4931);
pub const __LDBL_MIN_EXP__ = -@as(c_int, 16381);
pub const __LDBL_MIN__ = @as(c_longdouble, 3.36210314311209350626e-4932);
pub const __FLT_EVAL_METHOD__ = @as(c_int, 0);
pub const __FLT_RADIX__ = @as(c_int, 2);
pub const __DECIMAL_DIG__ = __LDBL_DECIMAL_DIG__;
pub const __pic__ = @as(c_int, 2);
pub const __PIC__ = @as(c_int, 2);
pub const __GLIBC_MINOR__ = @as(c_int, 39);
pub const __STDC_VERSION_STDDEF_H__ = @as(c_long, 202311);
pub const NULL = __helpers.cast(?*anyopaque, @as(c_int, 0));
pub const offsetof = @compileError("unable to translate macro: undefined identifier `__builtin_offsetof`");
// /root/.cache/uv/archive-v0/LWut5sAdMXo5_7yc/lib/python3.13/site-packages/ziglang/lib/compiler/aro/include/stddef.h:18:9
pub const __CLANG_STDINT_H = "";
pub const _STDINT_H = @as(c_int, 1);
pub const _FEATURES_H = @as(c_int, 1);
pub const __KERNEL_STRICT_NAMES = "";
pub inline fn __GNUC_PREREQ(maj: anytype, min: anytype) @TypeOf(((__GNUC__ << @as(c_int, 16)) + __GNUC_MINOR__) >= ((maj << @as(c_int, 16)) + min)) {
    _ = &maj;
    _ = &min;
    return ((__GNUC__ << @as(c_int, 16)) + __GNUC_MINOR__) >= ((maj << @as(c_int, 16)) + min);
}
pub inline fn __glibc_clang_prereq(maj: anytype, min: anytype) @TypeOf(@as(c_int, 0)) {
    _ = &maj;
    _ = &min;
    return @as(c_int, 0);
}
pub const __GLIBC_USE = @compileError("unable to translate macro: undefined identifier `__GLIBC_USE_`");
// /usr/include/features.h:188:9
pub const _DEFAULT_SOURCE = @as(c_int, 1);
pub const __GLIBC_USE_ISOC2X = @as(c_int, 0);
pub const __USE_ISOC11 = @as(c_int, 1);
pub const __USE_POSIX_IMPLICITLY = @as(c_int, 1);
pub const _POSIX_SOURCE = @as(c_int, 1);
pub const _POSIX_C_SOURCE = @as(c_long, 200809);
pub const __USE_POSIX = @as(c_int, 1);
pub const __USE_POSIX2 = @as(c_int, 1);
pub const __USE_POSIX199309 = @as(c_int, 1);
pub const __USE_POSIX199506 = @as(c_int, 1);
pub const __USE_XOPEN2K = @as(c_int, 1);
pub const __USE_ISOC95 = @as(c_int, 1);
pub const __USE_ISOC99 = @as(c_int, 1);
pub const __USE_XOPEN2K8 = @as(c_int, 1);
pub const _ATFILE_SOURCE = @as(c_int, 1);
pub const __WORDSIZE = @as(c_int, 64);
pub const __WORDSIZE_TIME64_COMPAT32 = @as(c_int, 1);
pub const __SYSCALL_WORDSIZE = @as(c_int, 64);
pub const __TIMESIZE = __WORDSIZE;
pub const __USE_MISC = @as(c_int, 1);
pub const __USE_ATFILE = @as(c_int, 1);
pub const __USE_FORTIFY_LEVEL = @as(c_int, 0);
pub const __GLIBC_USE_DEPRECATED_GETS = @as(c_int, 0);
pub const __GLIBC_USE_DEPRECATED_SCANF = @as(c_int, 0);
pub const __GLIBC_USE_C2X_STRTOL = @as(c_int, 0);
pub const _STDC_PREDEF_H = @as(c_int, 1);
pub const __STDC_IEC_559__ = @as(c_int, 1);
pub const __STDC_IEC_60559_BFP__ = @as(c_long, 201404);
pub const __STDC_IEC_559_COMPLEX__ = @as(c_int, 1);
pub const __STDC_IEC_60559_COMPLEX__ = @as(c_long, 201404);
pub const __STDC_ISO_10646__ = @as(c_long, 201706);
pub const __GNU_LIBRARY__ = @as(c_int, 6);
pub const __GLIBC__ = @as(c_int, 2);
pub inline fn __GLIBC_PREREQ(maj: anytype, min: anytype) @TypeOf(((__GLIBC__ << @as(c_int, 16)) + __GLIBC_MINOR__) >= ((maj << @as(c_int, 16)) + min)) {
    _ = &maj;
    _ = &min;
    return ((__GLIBC__ << @as(c_int, 16)) + __GLIBC_MINOR__) >= ((maj << @as(c_int, 16)) + min);
}
pub const _SYS_CDEFS_H = @as(c_int, 1);
pub const __glibc_has_attribute = @compileError("unable to translate macro: undefined identifier `__has_attribute`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:45:10
pub inline fn __glibc_has_builtin(name: anytype) @TypeOf(__builtin.has_builtin(name)) {
    _ = &name;
    return __builtin.has_builtin(name);
}
pub const __glibc_has_extension = @compileError("unable to translate macro: undefined identifier `__has_extension`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:55:10
pub const __LEAF = @compileError("unable to translate macro: undefined identifier `__leaf__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:65:11
pub const __LEAF_ATTR = @compileError("unable to translate macro: undefined identifier `__leaf__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:66:11
pub const __THROW = @compileError("unable to translate macro: undefined identifier `__nothrow__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:79:11
pub const __THROWNL = @compileError("unable to translate macro: undefined identifier `__nothrow__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:80:11
pub const __NTH = @compileError("unable to translate macro: undefined identifier `__nothrow__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:81:11
pub const __NTHNL = @compileError("unable to translate macro: undefined identifier `__nothrow__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:82:11
pub const __COLD = @compileError("unable to translate macro: undefined identifier `__cold__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:102:11
pub inline fn __P(args: anytype) @TypeOf(args) {
    _ = &args;
    return args;
}
pub inline fn __PMT(args: anytype) @TypeOf(args) {
    _ = &args;
    return args;
}
pub const __CONCAT = @compileError("unable to translate C expr: unexpected token '##'");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:131:9
pub const __STRING = @compileError("unable to translate C expr: unexpected token ''");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:132:9
pub const __ptr_t = ?*anyopaque;
pub const __BEGIN_DECLS = "";
pub const __END_DECLS = "";
pub inline fn __bos(ptr: anytype) @TypeOf(__builtin.object_size(ptr, __USE_FORTIFY_LEVEL > @as(c_int, 1))) {
    _ = &ptr;
    return __builtin.object_size(ptr, __USE_FORTIFY_LEVEL > @as(c_int, 1));
}
pub inline fn __bos0(ptr: anytype) @TypeOf(__builtin.object_size(ptr, @as(c_int, 0))) {
    _ = &ptr;
    return __builtin.object_size(ptr, @as(c_int, 0));
}
pub inline fn __glibc_objsize0(__o: anytype) @TypeOf(__bos0(__o)) {
    _ = &__o;
    return __bos0(__o);
}
pub inline fn __glibc_objsize(__o: anytype) @TypeOf(__bos(__o)) {
    _ = &__o;
    return __bos(__o);
}
pub const __warnattr = @compileError("unable to translate macro: undefined identifier `__warning__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:212:10
pub const __errordecl = @compileError("unable to translate macro: undefined identifier `__error__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:213:10
pub const __flexarr = @compileError("unable to translate C expr: unexpected token '['");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:225:10
pub const __glibc_c99_flexarr_available = @as(c_int, 1);
pub const __REDIRECT = @compileError("unable to translate C expr: unexpected token '__asm__'");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:256:10
pub const __REDIRECT_NTH = @compileError("unable to translate C expr: unexpected token '__asm__'");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:263:11
pub const __REDIRECT_NTHNL = @compileError("unable to translate C expr: unexpected token '__asm__'");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:265:11
pub const __ASMNAME = @compileError("unable to translate macro: undefined identifier `__USER_LABEL_PREFIX__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:268:10
pub inline fn __ASMNAME2(prefix: anytype, cname: anytype) @TypeOf(__STRING(prefix) ++ cname) {
    _ = &prefix;
    _ = &cname;
    return __STRING(prefix) ++ cname;
}
pub const __REDIRECT_FORTIFY = __REDIRECT;
pub const __REDIRECT_FORTIFY_NTH = __REDIRECT_NTH;
pub const __attribute_malloc__ = @compileError("unable to translate macro: undefined identifier `__malloc__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:298:10
pub const __attribute_alloc_size__ = @compileError("unable to translate macro: undefined identifier `__alloc_size__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:306:10
pub const __attribute_alloc_align__ = @compileError("unable to translate macro: undefined identifier `__alloc_align__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:315:10
pub const __attribute_pure__ = @compileError("unable to translate macro: undefined identifier `__pure__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:325:10
pub const __attribute_const__ = @compileError("unable to translate C expr: unexpected token '__attribute__'");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:332:10
pub const __attribute_maybe_unused__ = @compileError("unable to translate macro: undefined identifier `__unused__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:338:10
pub const __attribute_used__ = @compileError("unable to translate macro: undefined identifier `__used__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:347:10
pub const __attribute_noinline__ = @compileError("unable to translate macro: undefined identifier `__noinline__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:348:10
pub const __attribute_deprecated__ = @compileError("unable to translate macro: undefined identifier `__deprecated__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:356:10
pub const __attribute_deprecated_msg__ = @compileError("unable to translate macro: undefined identifier `__deprecated__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:366:10
pub const __attribute_format_arg__ = @compileError("unable to translate macro: undefined identifier `__format_arg__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:379:10
pub const __attribute_format_strfmon__ = @compileError("unable to translate macro: undefined identifier `__format__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:389:10
pub const __attribute_nonnull__ = @compileError("unable to translate macro: undefined identifier `__nonnull__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:401:11
pub inline fn __nonnull(params: anytype) @TypeOf(__attribute_nonnull__(params)) {
    _ = &params;
    return __attribute_nonnull__(params);
}
pub const __returns_nonnull = @compileError("unable to translate macro: undefined identifier `__returns_nonnull__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:414:10
pub const __attribute_warn_unused_result__ = @compileError("unable to translate macro: undefined identifier `__warn_unused_result__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:423:10
pub const __wur = "";
pub const __always_inline = @compileError("unable to translate macro: undefined identifier `__always_inline__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:441:10
pub const __attribute_artificial__ = @compileError("unable to translate macro: undefined identifier `__artificial__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:450:10
pub const __extern_inline = @compileError("unable to translate C expr: unexpected token 'extern'");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:472:11
pub const __extern_always_inline = @compileError("unable to translate C expr: unexpected token 'extern'");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:473:11
pub const __fortify_function = __extern_always_inline ++ __attribute_artificial__;
pub const __va_arg_pack = @compileError("unable to translate macro: undefined identifier `__builtin_va_arg_pack`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:484:10
pub const __va_arg_pack_len = @compileError("unable to translate macro: undefined identifier `__builtin_va_arg_pack_len`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:485:10
pub const __restrict_arr = @compileError("unable to translate C expr: unexpected token '__restrict'");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:512:10
pub inline fn __glibc_unlikely(cond: anytype) @TypeOf(__builtin.expect(cond, @as(c_int, 0))) {
    _ = &cond;
    return __builtin.expect(cond, @as(c_int, 0));
}
pub inline fn __glibc_likely(cond: anytype) @TypeOf(__builtin.expect(cond, @as(c_int, 1))) {
    _ = &cond;
    return __builtin.expect(cond, @as(c_int, 1));
}
pub const __attribute_nonstring__ = "";
pub inline fn __attribute_copy__(arg: anytype) void {
    _ = &arg;
    return;
}
pub const __LDOUBLE_REDIRECTS_TO_FLOAT128_ABI = @as(c_int, 0);
pub inline fn __LDBL_REDIR1(name: anytype, proto: anytype, alias: anytype) @TypeOf(name ++ proto) {
    _ = &name;
    _ = &proto;
    _ = &alias;
    return name ++ proto;
}
pub inline fn __LDBL_REDIR(name: anytype, proto: anytype) @TypeOf(name ++ proto) {
    _ = &name;
    _ = &proto;
    return name ++ proto;
}
pub inline fn __LDBL_REDIR1_NTH(name: anytype, proto: anytype, alias: anytype) @TypeOf(name ++ proto ++ __THROW) {
    _ = &name;
    _ = &proto;
    _ = &alias;
    return name ++ proto ++ __THROW;
}
pub inline fn __LDBL_REDIR_NTH(name: anytype, proto: anytype) @TypeOf(name ++ proto ++ __THROW) {
    _ = &name;
    _ = &proto;
    return name ++ proto ++ __THROW;
}
pub inline fn __LDBL_REDIR2_DECL(name: anytype) void {
    _ = &name;
    return;
}
pub inline fn __LDBL_REDIR_DECL(name: anytype) void {
    _ = &name;
    return;
}
pub inline fn __REDIRECT_LDBL(name: anytype, proto: anytype, alias: anytype) @TypeOf(__REDIRECT(name, proto, alias)) {
    _ = &name;
    _ = &proto;
    _ = &alias;
    return __REDIRECT(name, proto, alias);
}
pub inline fn __REDIRECT_NTH_LDBL(name: anytype, proto: anytype, alias: anytype) @TypeOf(__REDIRECT_NTH(name, proto, alias)) {
    _ = &name;
    _ = &proto;
    _ = &alias;
    return __REDIRECT_NTH(name, proto, alias);
}
pub const __glibc_macro_warning1 = @compileError("unable to translate macro: undefined identifier `_Pragma`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:653:10
pub const __glibc_macro_warning = @compileError("unable to translate macro: undefined identifier `GCC`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:654:10
pub const __HAVE_GENERIC_SELECTION = @as(c_int, 1);
pub inline fn __fortified_attr_access(a: anytype, o: anytype, s: anytype) void {
    _ = &a;
    _ = &o;
    _ = &s;
    return;
}
pub inline fn __attr_access(x: anytype) void {
    _ = &x;
    return;
}
pub inline fn __attr_access_none(argno: anytype) void {
    _ = &argno;
    return;
}
pub inline fn __attr_dealloc(dealloc: anytype, argno: anytype) void {
    _ = &dealloc;
    _ = &argno;
    return;
}
pub const __attr_dealloc_free = "";
pub const __attribute_returns_twice__ = @compileError("unable to translate macro: undefined identifier `__returns_twice__`");
// /usr/include/x86_64-linux-gnu/sys/cdefs.h:718:10
pub const __stub___compat_bdflush = "";
pub const __stub_chflags = "";
pub const __stub_fchflags = "";
pub const __stub_gtty = "";
pub const __stub_revoke = "";
pub const __stub_setlogin = "";
pub const __stub_sigreturn = "";
pub const __stub_stty = "";
pub const __GLIBC_USE_LIB_EXT2 = @as(c_int, 0);
pub const __GLIBC_USE_IEC_60559_BFP_EXT = @as(c_int, 0);
pub const __GLIBC_USE_IEC_60559_BFP_EXT_C2X = @as(c_int, 0);
pub const __GLIBC_USE_IEC_60559_EXT = @as(c_int, 0);
pub const __GLIBC_USE_IEC_60559_FUNCS_EXT = @as(c_int, 0);
pub const __GLIBC_USE_IEC_60559_FUNCS_EXT_C2X = @as(c_int, 0);
pub const __GLIBC_USE_IEC_60559_TYPES_EXT = @as(c_int, 0);
pub const _BITS_TYPES_H = @as(c_int, 1);
pub const __S16_TYPE = c_short;
pub const __U16_TYPE = c_ushort;
pub const __S32_TYPE = c_int;
pub const __U32_TYPE = c_uint;
pub const __SLONGWORD_TYPE = c_long;
pub const __ULONGWORD_TYPE = c_ulong;
pub const __SQUAD_TYPE = c_long;
pub const __UQUAD_TYPE = c_ulong;
pub const __SWORD_TYPE = c_long;
pub const __UWORD_TYPE = c_ulong;
pub const __SLONG32_TYPE = c_int;
pub const __ULONG32_TYPE = c_uint;
pub const __S64_TYPE = c_long;
pub const __U64_TYPE = c_ulong;
pub const _BITS_TYPESIZES_H = @as(c_int, 1);
pub const __SYSCALL_SLONG_TYPE = __SLONGWORD_TYPE;
pub const __SYSCALL_ULONG_TYPE = __ULONGWORD_TYPE;
pub const __DEV_T_TYPE = __UQUAD_TYPE;
pub const __UID_T_TYPE = __U32_TYPE;
pub const __GID_T_TYPE = __U32_TYPE;
pub const __INO_T_TYPE = __SYSCALL_ULONG_TYPE;
pub const __INO64_T_TYPE = __UQUAD_TYPE;
pub const __MODE_T_TYPE = __U32_TYPE;
pub const __NLINK_T_TYPE = __SYSCALL_ULONG_TYPE;
pub const __FSWORD_T_TYPE = __SYSCALL_SLONG_TYPE;
pub const __OFF_T_TYPE = __SYSCALL_SLONG_TYPE;
pub const __OFF64_T_TYPE = __SQUAD_TYPE;
pub const __PID_T_TYPE = __S32_TYPE;
pub const __RLIM_T_TYPE = __SYSCALL_ULONG_TYPE;
pub const __RLIM64_T_TYPE = __UQUAD_TYPE;
pub const __BLKCNT_T_TYPE = __SYSCALL_SLONG_TYPE;
pub const __BLKCNT64_T_TYPE = __SQUAD_TYPE;
pub const __FSBLKCNT_T_TYPE = __SYSCALL_ULONG_TYPE;
pub const __FSBLKCNT64_T_TYPE = __UQUAD_TYPE;
pub const __FSFILCNT_T_TYPE = __SYSCALL_ULONG_TYPE;
pub const __FSFILCNT64_T_TYPE = __UQUAD_TYPE;
pub const __ID_T_TYPE = __U32_TYPE;
pub const __CLOCK_T_TYPE = __SYSCALL_SLONG_TYPE;
pub const __TIME_T_TYPE = __SYSCALL_SLONG_TYPE;
pub const __USECONDS_T_TYPE = __U32_TYPE;
pub const __SUSECONDS_T_TYPE = __SYSCALL_SLONG_TYPE;
pub const __SUSECONDS64_T_TYPE = __SQUAD_TYPE;
pub const __DADDR_T_TYPE = __S32_TYPE;
pub const __KEY_T_TYPE = __S32_TYPE;
pub const __CLOCKID_T_TYPE = __S32_TYPE;
pub const __TIMER_T_TYPE = ?*anyopaque;
pub const __BLKSIZE_T_TYPE = __SYSCALL_SLONG_TYPE;
pub const __FSID_T_TYPE = @compileError("unable to translate macro: undefined identifier `__val`");
// /usr/include/x86_64-linux-gnu/bits/typesizes.h:73:9
pub const __SSIZE_T_TYPE = __SWORD_TYPE;
pub const __CPU_MASK_TYPE = __SYSCALL_ULONG_TYPE;
pub const __OFF_T_MATCHES_OFF64_T = @as(c_int, 1);
pub const __INO_T_MATCHES_INO64_T = @as(c_int, 1);
pub const __RLIM_T_MATCHES_RLIM64_T = @as(c_int, 1);
pub const __STATFS_MATCHES_STATFS64 = @as(c_int, 1);
pub const __KERNEL_OLD_TIMEVAL_MATCHES_TIMEVAL64 = @as(c_int, 1);
pub const __FD_SETSIZE = @as(c_int, 1024);
pub const _BITS_TIME64_H = @as(c_int, 1);
pub const __TIME64_T_TYPE = __TIME_T_TYPE;
pub const _BITS_WCHAR_H = @as(c_int, 1);
pub const __WCHAR_MAX = __WCHAR_MAX__;
pub const __WCHAR_MIN = -__WCHAR_MAX - @as(c_int, 1);
pub const _BITS_STDINT_INTN_H = @as(c_int, 1);
pub const _BITS_STDINT_UINTN_H = @as(c_int, 1);
pub const _BITS_STDINT_LEAST_H = @as(c_int, 1);
pub const __intptr_t_defined = "";
pub const INT8_MIN = -@as(c_int, 128);
pub const INT16_MIN = -@as(c_int, 32767) - @as(c_int, 1);
pub const INT32_MIN = -__helpers.promoteIntLiteral(c_int, 2147483647, .decimal) - @as(c_int, 1);
pub const INT64_MIN = -__INT64_C(__helpers.promoteIntLiteral(c_int, 9223372036854775807, .decimal)) - @as(c_int, 1);
pub const INT8_MAX = @as(c_int, 127);
pub const INT16_MAX = @as(c_int, 32767);
pub const INT32_MAX = __helpers.promoteIntLiteral(c_int, 2147483647, .decimal);
pub const INT64_MAX = __INT64_C(__helpers.promoteIntLiteral(c_int, 9223372036854775807, .decimal));
pub const UINT8_MAX = @as(c_int, 255);
pub const UINT16_MAX = __helpers.promoteIntLiteral(c_int, 65535, .decimal);
pub const UINT32_MAX = __helpers.promoteIntLiteral(c_uint, 4294967295, .decimal);
pub const UINT64_MAX = __UINT64_C(__helpers.promoteIntLiteral(c_int, 18446744073709551615, .decimal));
pub const INT_LEAST8_MIN = -@as(c_int, 128);
pub const INT_LEAST16_MIN = -@as(c_int, 32767) - @as(c_int, 1);
pub const INT_LEAST32_MIN = -__helpers.promoteIntLiteral(c_int, 2147483647, .decimal) - @as(c_int, 1);
pub const INT_LEAST64_MIN = -__INT64_C(__helpers.promoteIntLiteral(c_int, 9223372036854775807, .decimal)) - @as(c_int, 1);
pub const INT_LEAST8_MAX = @as(c_int, 127);
pub const INT_LEAST16_MAX = @as(c_int, 32767);
pub const INT_LEAST32_MAX = __helpers.promoteIntLiteral(c_int, 2147483647, .decimal);
pub const INT_LEAST64_MAX = __INT64_C(__helpers.promoteIntLiteral(c_int, 9223372036854775807, .decimal));
pub const UINT_LEAST8_MAX = @as(c_int, 255);
pub const UINT_LEAST16_MAX = __helpers.promoteIntLiteral(c_int, 65535, .decimal);
pub const UINT_LEAST32_MAX = __helpers.promoteIntLiteral(c_uint, 4294967295, .decimal);
pub const UINT_LEAST64_MAX = __UINT64_C(__helpers.promoteIntLiteral(c_int, 18446744073709551615, .decimal));
pub const INT_FAST8_MIN = -@as(c_int, 128);
pub const INT_FAST16_MIN = -__helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal) - @as(c_int, 1);
pub const INT_FAST32_MIN = -__helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal) - @as(c_int, 1);
pub const INT_FAST64_MIN = -__INT64_C(__helpers.promoteIntLiteral(c_int, 9223372036854775807, .decimal)) - @as(c_int, 1);
pub const INT_FAST8_MAX = @as(c_int, 127);
pub const INT_FAST16_MAX = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const INT_FAST32_MAX = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const INT_FAST64_MAX = __INT64_C(__helpers.promoteIntLiteral(c_int, 9223372036854775807, .decimal));
pub const UINT_FAST8_MAX = @as(c_int, 255);
pub const UINT_FAST16_MAX = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const UINT_FAST32_MAX = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const UINT_FAST64_MAX = __UINT64_C(__helpers.promoteIntLiteral(c_int, 18446744073709551615, .decimal));
pub const INTPTR_MIN = -__helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal) - @as(c_int, 1);
pub const INTPTR_MAX = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const UINTPTR_MAX = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const INTMAX_MIN = -__INT64_C(__helpers.promoteIntLiteral(c_int, 9223372036854775807, .decimal)) - @as(c_int, 1);
pub const INTMAX_MAX = __INT64_C(__helpers.promoteIntLiteral(c_int, 9223372036854775807, .decimal));
pub const UINTMAX_MAX = __UINT64_C(__helpers.promoteIntLiteral(c_int, 18446744073709551615, .decimal));
pub const PTRDIFF_MIN = -__helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal) - @as(c_int, 1);
pub const PTRDIFF_MAX = __helpers.promoteIntLiteral(c_long, 9223372036854775807, .decimal);
pub const SIG_ATOMIC_MIN = -__helpers.promoteIntLiteral(c_int, 2147483647, .decimal) - @as(c_int, 1);
pub const SIG_ATOMIC_MAX = __helpers.promoteIntLiteral(c_int, 2147483647, .decimal);
pub const SIZE_MAX = __helpers.promoteIntLiteral(c_ulong, 18446744073709551615, .decimal);
pub const WCHAR_MIN = __WCHAR_MIN;
pub const WCHAR_MAX = __WCHAR_MAX;
pub const WINT_MIN = @as(c_uint, 0);
pub const WINT_MAX = __helpers.promoteIntLiteral(c_uint, 4294967295, .decimal);
pub inline fn INT8_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub inline fn INT16_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub inline fn INT32_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub const INT64_C = __helpers.L_SUFFIX;
pub inline fn UINT8_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub inline fn UINT16_C(c: anytype) @TypeOf(c) {
    _ = &c;
    return c;
}
pub const UINT32_C = __helpers.U_SUFFIX;
pub const UINT64_C = __helpers.UL_SUFFIX;
pub const INTMAX_C = __helpers.L_SUFFIX;
pub const UINTMAX_C = __helpers.UL_SUFFIX;
