// The kernel itself: plain C++, no Godot types, so it can be tested alone.
#pragma once
#include <cstdint>

struct HeightField {
	const float *heights = nullptr; // (n + 1) * (n + 1) corners
	int64_t n = 0;
	double cell = 2.0;

	inline double vh(int64_t x, int64_t z) const {
		x = x < 0 ? 0 : (x > n ? n : x);
		z = z < 0 ? 0 : (z > n ? n : z);
		return heights[z * (n + 1) + x];
	}
	// Terrain.height_at, step for step, in doubles as GDScript computes it.
	inline double height_at(double wx, double wz) const {
		double fx = wx / cell, fz = wz / cell, top = double(n) - 0.001;
		fx = fx < 0.0 ? 0.0 : (fx > top ? top : fx);
		fz = fz < 0.0 ? 0.0 : (fz > top ? top : fz);
		int64_t ix = int64_t(fx), iz = int64_t(fz);
		double tx = fx - double(ix), tz = fz - double(iz);
		double h00 = vh(ix, iz), h10 = vh(ix + 1, iz), h01 = vh(ix, iz + 1), h11 = vh(ix + 1, iz + 1);
		if (tx >= tz) {
			return h00 + (h10 - h00) * tx + (h11 - h10) * tz;
		}
		return h00 + (h11 - h01) * tx + (h01 - h00) * tz;
	}
};
