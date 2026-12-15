extends SceneTree
## Project facial strokes through the original UV seams into the guest skin masks.
## Run after pack.gd with the unpainted mask directory as the argument (README).

# Rest pose in millimeters. Eye height, face depth cutoff, half pupil spacing,
# then distances down to nostrils and mouth, brow rise and smile at the corners.
const FACES := {
	"polo": [1615, 33, 31, 44, 69, 15, 3],
	"hiker": [1612, 165, 35, 47, 75, 14, 4],
	"photographer": [1624, 46, 34, 52, 81, 17, 1],
	"birder": [1604, 39, 35, 47, 71, 16, 3],
	"backpacker": [1555, 114, 35, 47, 72, 18, 2],
	"sundress": [1528, 60, 38, 46, 70, 19, 6],
	"day_visitor": [1569, 32, 33, 42, 67, 17, 2],
	"shoulder_bag": [1543, 41, 32, 43, 66, 18, 5],
	"boy": [1450, 40, 50, 52, 83, 29, 5],
	"girl": [1480, 133, 48, 43, 66, 28, 7],
	"flat_cap": [1615, 53, 35, 52, 76, 14, 4],
	"cardigan": [1560, 53, 36, 42, 64, 17, 5],
}


# Soft, tapered stroke with a flat center.
func dab(x: float, y: float, rx: float, ry: float) -> float:
	return 1.0 - smoothstep(0.45, 1.18, Vector2(x / rx, y / ry).length())


func paint(base: Color, point: Vector3, face: Array) -> Color:
	var x := absf(point.x)
	var y: float = face[0] - point.y
	var eye: float = face[2]
	var u := (x - eye) / (eye * 0.52)
	var v := y / (eye * 0.22) + u * 0.12
	var nose: float = y - face[3]
	var lip: float = y - face[4] + face[6] * pow(x / 28.0, 2)
	var coverage := maxf(dab(u, y + 6, 1.82, face[5] + 24), dab(x, nose, 39, 45))
	coverage = smoothstep(0.02, 0.55, maxf(coverage, dab(x, lip, 43, 27)))
	if coverage == 0.0:
		return base

	# Keep the selected skin tone under the socket and along the bridge.
	var shade := 1.0 - 0.18 * dab(u, v + 0.38, 1.8, 1.95)
	shade -= 0.13 * dab(x - 12, nose + 14, 9, 24)
	shade -= 0.21 * dab(x, nose, 20, 6)
	shade -= 0.33 * dab(x - 10, nose, 5, 3.2)
	shade -= 0.17 * dab(x, lip - 2, 25, 9)
	shade -= 0.38 * dab(x, lip + 1.3 * sin(x * 0.24), 32, 4.9)

	# A low arch, a dark upper lid and a narrow sliver of warm ivory
	# either side of the iris. Store ivory separately so it survives tinting.
	var brow: float = y + face[5] - 4.5 * pow(u - 0.22, 2)
	shade *= 1.0 - 0.60 * dab(u, brow, 1.44, 4.2)
	var opening := dab(u, v, 0.98, 0.87)
	var iris := dab(u, v + 0.12, 0.45, 0.93)
	var lid := dab(u, v + 0.75 - 0.62 * u * u, 1.18, 0.41)
	var paper := 0.63 * opening * (1.0 - iris) * (1.0 - lid)
	shade = lerpf(shade, 0.15, maxf(iris, lid))
	return base.lerp(Color(1, shade * (1.0 - paper) / 1.55, 0, 1.0 - paper), coverage)


func bake(mask: Image, mesh: ArrayMesh, face: Array) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var size := Vector2(mask.get_size())
	var painted: Dictionary[Vector2i, Color] = {}
	var distance: Dictionary[Vector2i, int] = {}
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		if maxf(pos[a].y, maxf(pos[b].y, pos[c].y)) * 1000 < face[0] - 120:
			continue
		var atlas := Transform2D((uv[b] - uv[a]) * size, (uv[c] - uv[a]) * size, uv[a] * size)
		if is_zero_approx(atlas.determinant()):
			continue
		var inverse := atlas.affine_inverse()
		var bounds := Rect2(atlas.origin, Vector2.ZERO).expand(uv[b] * size).expand(uv[c] * size)
		for y in range(floori(bounds.position.y), ceili(bounds.end.y)):
			for x in range(floori(bounds.position.x), ceili(bounds.end.x)):
				var w := inverse * Vector2(x + 0.5, y + 0.5)
				if w.x < 0 or w.y < 0 or w.x + w.y > 1:
					continue
				distance[Vector2i(x, y)] = 0
				var p := pos[a] + w.x * (pos[b] - pos[a]) + w.y * (pos[c] - pos[a])
				p *= 1000.0
				if p.z > face[1]:
					var base := mask.get_pixel(x, y)
					var color := paint(base, p, face)
					if color != base:
						painted[Vector2i(x, y)] = color
						mask.set_pixel(x, y, color)

	# Fill two pixels of the four-pixel UV gutter before filtering. The
	# nearest painted texel wins, including at the seam down the nose.
	var extent := Rect2i(Vector2i.ZERO, mask.get_size())
	for pixel in painted:
		for y in range(-2, 3):
			for x in range(-2, 3):
				var offset := Vector2i(x, y)
				var target := pixel + offset
				var d := offset.length_squared()
				if d < distance.get(target, 5) and extent.has_point(target):
					distance[target] = d
					mask.set_pixelv(target, painted[pixel])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Pass the directory of original guest masks.")
		quit(1)
		return
	for name: String in FACES:
		var path := "res://assets/people/" + name
		var mask := Image.load_from_file(args[0].path_join(name + "_skin.png"))
		if mask == null:
			quit(1)
			return
		mask.convert(Image.FORMAT_RGBA8)
		bake(mask, load(path + ".res"), FACES[name])
		if mask.save_png(path + "_skin.png") != OK:
			quit(1)
			return
	quit()
