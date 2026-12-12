#include "kernel.h"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>

using namespace godot;

class MapKernelCpp : public RefCounted {
	GDCLASS(MapKernelCpp, RefCounted)
	PackedFloat32Array heights; // shares the script's array (copy on write)
	HeightField field;

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("set_heights", "heights", "n", "cell"), &MapKernelCpp::set_heights);
		ClassDB::bind_method(D_METHOD("height_at", "x", "z"), &MapKernelCpp::height_at);
		ClassDB::bind_method(D_METHOD("heights_at", "points"), &MapKernelCpp::heights_at);
	}

public:
	void set_heights(const PackedFloat32Array &p_heights, int64_t p_n, double p_cell) {
		ERR_FAIL_COND(p_heights.size() != (p_n + 1) * (p_n + 1));
		heights = p_heights;
		field.heights = heights.ptr();
		field.n = p_n;
		field.cell = p_cell;
	}
	double height_at(double x, double z) const {
		ERR_FAIL_NULL_V(field.heights, 0.0);
		return field.height_at(x, z);
	}
	PackedFloat32Array heights_at(const PackedVector2Array &points) const {
		PackedFloat32Array out;
		ERR_FAIL_NULL_V(field.heights, out);
		out.resize(points.size());
		const Vector2 *p = points.ptr();
		float *o = out.ptrw();
		for (int64_t i = 0; i < points.size(); i++) {
			o[i] = float(field.height_at(p[i].x, p[i].y));
		}
		return out;
	}
};

static void init_level(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(MapKernelCpp);
	}
}
static void deinit_level(ModuleInitializationLevel) {}

extern "C" GDExtensionBool GDE_EXPORT kernel_cpp_init(GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
	GDExtensionBinding::InitObject obj(get_proc, library, init);
	obj.register_initializer(init_level);
	obj.register_terminator(deinit_level);
	obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return obj.init();
}
