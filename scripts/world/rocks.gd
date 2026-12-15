class_name Rocks
extends RefCounted
## Rocks the player sets down as scenery (the Rocks tool, Terrain tab): five
## shapes in eight sizes, one to a cell (`ParkMap.rock`, 0 = none, else
## `code(shape, size)`). They are looks only: nothing is blocked by one, and
## a path, road, track or building laid over a rock clears it, as with trees.
## ParkVisuals merges a chunk's rocks into one mesh in the world material.

enum { BOULDER, SLAB, SPIRE, OUTCROP, CRAG }
const SHAPES := 5
const NAMES: Array[String] = ["Boulder", "Slab", "Standing stone", "Outcrop", "Crag"]
const SIZES := 8
## How far across the smallest rock is, in meters, and how much each size step adds.
const BASE_WIDTH := 0.6
const STEP := 1.4
const COST := 20


const SIDES := [7, 7, 6, 6, 5]
const ROUGHNESS := [0.22, 0.16, 0.20, 0.24, 0.42]
## A shared spoke runs through each tier so the faces line up across a ledge.
## Profile pairs give radius and height as fractions of the local radii.
const PROFILES := [
	[Vector2(0.62, 0.78), Vector2(1.0, 0.15), Vector2(0.82, -0.65)],
	[Vector2(0.88, 0.45), Vector2(0.98, -0.75)],
	[Vector2(0.46, 0.78), Vector2(0.76, 0.18), Vector2(0.90, -0.82)],
	[Vector2(0.70, 0.70), Vector2(0.98, -0.64)],
	[Vector2(0.60, 0.55), Vector2(0.96, -0.65)],
]


static func code(shape: int, size: int) -> int:
	return 1 + clampi(shape, 0, SHAPES - 1) + 8 * clampi(size, 0, SIZES - 1)


static func shape_of(v: int) -> int:
	return (v - 1) & 7


static func size_of(v: int) -> int:
	return (v - 1) >> 3


## About how wide a rock of this size is, in meters.
static func width(size: int) -> float:
	return BASE_WIDTH * pow(STEP, size)


static func cost(size: int) -> int:
	return COST * (size + 1)


## The shape the "mixed" setting gives a cell.
static func mixed_shape(c: Vector2i) -> int:
	return int(Terrain._hash01(c.x * 11 + 5, c.y * 17 + 3) * 4.999)


## Adds the rock for cell `c` standing at `p` (its base, on the ground).
## `tint` (the build preview) replaces the stone's own color.
static func add(mb: MeshBuilder, v: int, c: Vector2i, p: Vector3, tint := Color(0, 0, 0, 0)) -> void:
	var shape := shape_of(v)
	var w := width(size_of(v))
	var seed := c.x * 131 + c.y * 977
	var yaw := Terrain._hash01(c.x * 5 + 1, c.y * 3 + 7) * TAU
	var preview := tint.a > 0.0
	var shade := Terrain._hash01(c.x + 31, c.y + 57)
	var col := Palette.ROCK_LIT.lerp(Palette.LIMESTONE, shade * 0.42)
	if preview:
		col = tint
	var turn := Basis(Vector3.UP, yaw)
	match shape:
		BOULDER:
			_stone(mb, Transform3D(turn, p), Vector3(0.5, 0.42, 0.44) * w, shape, 0.28, seed, col, preview)
		SLAB:
			var tilt := Basis(Vector3.RIGHT, 0.12 * (Terrain._hash01(seed, 3) - 0.5))
			_stone(mb, Transform3D(turn * tilt, p), Vector3(0.62, 0.17, 0.42) * w, shape, 0.2, seed, col, preview)
		SPIRE:
			var lean := Basis(Vector3.RIGHT, 0.1 + 0.16 * Terrain._hash01(seed, 5))
			_stone(mb, Transform3D(turn * lean, p), Vector3(0.24, 0.72, 0.2) * w, shape, 0.12, seed, col, preview)
		OUTCROP:
			_stone(mb, Transform3D(turn, p), Vector3(0.36, 0.36, 0.33) * w, shape, 0.28, seed, col, preview)
			_stone(mb, Transform3D(turn.rotated(Vector3.UP, 1.9), p + turn * Vector3(0.36, 0, 0.14) * w), Vector3(0.24, 0.2, 0.22) * w, shape, 0.3, seed + 7, col if preview else col.darkened(0.06), preview)
			_stone(mb, Transform3D(turn.rotated(Vector3.UP, 4.1), p + turn * Vector3(-0.3, 0, -0.26) * w), Vector3(0.2, 0.26, 0.18) * w, shape, 0.26, seed + 13, col if preview else col.lightened(0.05), preview)
		_:
			var lean := Basis(Vector3.FORWARD, 0.22 + 0.2 * Terrain._hash01(seed, 9))
			_stone(mb, Transform3D(turn * lean, p), Vector3(0.42, 0.56, 0.34) * w, shape, 0.22, seed, col, preview)


static func _stone(mb: MeshBuilder, xf: Transform3D, radius: Vector3, shape: int, sunk: float, seed: int, col: Color, preview: bool) -> void:
	var profile: Array = PROFILES[shape]
	var sides: int = SIDES[shape]
	var rough: float = ROUGHNESS[shape]
	var lift := 1.0 - 2.0 * sunk
	var crown := (0.55 if shape == SLAB else 1.0) * (1.0 + rough * (Terrain._hash01(seed, seed * 3) * 2.0 - 1.0))
	var points: Array[Vector3] = []
	var colors: Array[Color] = []
	var normals: Array[Vector3] = []
	var uv: Array[Vector2] = []
	var cap: Array[Vector2] = []
	var phase := Terrain._hash01(seed, 17)
	# Two repeats around the perimeter. Duplicate the shared edge at each
	# wrap because the integer part of the texture coordinate selects paint.
	for half in 2:
		var first := sides * half / 2
		var count := sides * (half + 1) / 2 - first
		for i in count + 1:
			var spoke := (first + i) % sides
			var angle := TAU * (spoke + 0.32 * Terrain._hash01(seed, spoke)) / sides
			var radial := Vector3(cos(angle), 0, sin(angle))
			var cut := rough * (Terrain._hash01(seed + 71, spoke) - 0.5)
			var start := points.size()
			for r in profile.size() + 2:
				var q := Vector3.UP * crown if r == 0 else Vector3.DOWN
				if r > 0 and r <= profile.size():
					var tier: Vector2 = profile[r - 1]
					var chip := Terrain._hash01(seed + r * 37, spoke) - 0.5
					q = radial * tier.x * (1.0 + cut + rough * chip)
					q.y = tier.y * crown if tier.y > 0 else tier.y
					q.y += chip * (0.12 if shape == SLAB else 0.3)
				points.append(xf * ((q + Vector3.UP * lift) * radius))
				normals.append(xf.basis * (q / radius).normalized())
				var high := smoothstep(-lift - 0.36, crown, q.y)
				colors.append(col if preview else Palette.ROCK_SHADE.lerp(col, high))
				var v := phase + q.y * 0.55 + q.x * 0.12 - q.z * 0.07
				uv.append(Vector2(Tex.S_STRATA + 0.98 * (float(i) / count - 0.5), v))
				# Paint across the flat breaks without pinching at the poles.
				cap.append(Vector2(Tex.S_STRATA + q.x * 0.34, phase + q.z * 0.48))
			if i == 0:
				continue
			var prev := start - profile.size() - 2
			for r in profile.size() + 1:
				var a := prev + r
				var b := start + r
				if r > 0:
					_face(mb, points, normals, colors, cap if r == profile.size() else uv, a, a + 1, b, shape)
				if r < profile.size():
					_face(mb, points, normals, colors, cap if r == 0 else uv, b, a + 1, b + 1, shape)


static func _face(mb: MeshBuilder, points: Array[Vector3], normals: Array[Vector3], colors: Array[Color], uv: Array[Vector2], a: int, b: int, c: int, shape: int) -> void:
	var plane := (points[c] - points[a]).cross(points[b] - points[a]).normalized()
	var softness := 0.48 if shape == BOULDER else 0.23
	for corner in 3:
		var i := a if corner == 0 else (b if corner == 1 else c)
		mb.verts.append(points[i])
		mb.normals.append(plane.lerp(normals[i], softness).normalized())
		mb.colors.append(colors[i])
		mb.uvs.append(uv[i])
