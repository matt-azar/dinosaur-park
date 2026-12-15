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


# Orthographic front proof, one pixel per millimeter. Project the actual
# baked texture back onto the mesh to expose stretching along UV seams.
func portrait(mask: Image, mesh: ArrayMesh, face: Array, albedo: Image) -> Image:
	var image := Image.create(256, 256, false, Image.FORMAT_RGB8)
	image.fill(Color("283336"))
	var center := Vector2i(128, 116)
	var depth := PackedFloat32Array()
	depth.resize(256 * 256)
	depth.fill(-INF)
	var arrays := mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var projected := PackedVector2Array()
	for p in pos:
		projected.append(Vector2(center) + Vector2(p.x * 1000, face[0] - p.y * 1000))
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var bounds := Rect2(projected[a], Vector2.ZERO).expand(projected[b]).expand(projected[c])
		bounds = bounds.intersection(Rect2(0, 0, 256, 256))
		if not bounds.has_area():
			continue
		var plane := Transform2D(projected[b] - projected[a], projected[c] - projected[a], projected[a])
		if is_zero_approx(plane.determinant()):
			continue
		var inverse := plane.affine_inverse()
		for y in range(floori(bounds.position.y), ceili(bounds.end.y)):
			for x in range(floori(bounds.position.x), ceili(bounds.end.x)):
				var w := inverse * Vector2(x + 0.5, y + 0.5)
				if w.x < 0 or w.y < 0 or w.x + w.y > 1:
					continue
				var z := pos[a].z + w.x * (pos[b].z - pos[a].z) + w.y * (pos[c].z - pos[a].z)
				if z <= depth[y * 256 + x]:
					continue
				depth[y * 256 + x] = z
				var tex := uv[a] + w.x * (uv[b] - uv[a]) + w.y * (uv[c] - uv[a])
				var pixel := Vector2i(tex * Vector2(mask.get_size())).clamp(Vector2i.ZERO, mask.get_size() - Vector2i.ONE)
				var skin := mask.get_pixelv(pixel)
				var tint := Color("dca37c") * (skin.g * 1.55) + Color(0.89, 0.84, 0.75) * (1.0 - skin.a)
				image.set_pixel(x, y, albedo.get_pixelv(pixel).lerp(tint, skin.r))
	for side: int in [-1, 1]:
		var eye := center + Vector2i(side * face[2], 0)
		for offset in range(4, 10):
			for along in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				image.set_pixelv(eye + along * offset, Color.CYAN)
	return image


const PEOPLE := "res://assets/people/"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 1 or args.size() > 2:
		push_error("Pass the directory of original guest masks and an optional proof directory.")
		quit(1)
		return
	var source := args[0]
	var directory := DirAccess.open(source)
	var proof := args.size() == 2
	var output := args[1] if proof else PEOPLE
	if directory == null or directory.is_equivalent(source, ProjectSettings.globalize_path(PEOPLE)) or (proof and DirAccess.dir_exists_absolute(output)):
		push_error("Use original masks outside assets/people and a new directory for proofs.")
		quit(1)
		return
	var hashes: Dictionary[String, String] = {}
	for line in FileAccess.get_file_as_string("res://tools/people/faces.sha256").split("\n", false):
		var fields := line.split("  ")
		if fields.size() != 2 or fields[0].length() != 64:
			push_error("Expected SHA-256 and filename in faces.sha256.")
			quit(1)
			return
		hashes[fields[1]] = fields[0]

	# Check the entire roster before touching even the first destination.
	var masks: Dictionary[String, Image] = {}
	var meshes: Dictionary[String, ArrayMesh] = {}
	var colors: Dictionary[String, Image] = {}
	for name: String in FACES:
		var path := source.path_join(name + "_skin.png")
		var model := PEOPLE + name + ".res"
		if directory.is_equivalent(path, ProjectSettings.globalize_path(PEOPLE + name + "_skin.png")):
			push_error("Keep original masks separate from installed masks and proofs.")
			quit(1)
			return
		for file: String in [path, model]:
			if not hashes.has(file.get_file()) or FileAccess.get_sha256(file) != hashes[file.get_file()]:
				push_error("Missing or changed face input: " + file + " (see tools/people/README.md).")
				quit(1)
				return
		masks[name] = Image.load_from_file(path)
		meshes[name] = load(model)
		if masks[name] == null or meshes[name] == null:
			quit(1)
			return
		masks[name].convert(Image.FORMAT_RGBA8)
		if proof:
			colors[name] = Image.load_from_file(ProjectSettings.globalize_path(PEOPLE + name + ".jpg"))
			if colors[name] == null or colors[name].get_size() != masks[name].get_size():
				push_error("Missing or mismatched albedo for " + name)
				quit(1)
				return
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		push_error("Cannot create " + output)
		quit(1)
		return
	for name: String in FACES:
		var mask := masks[name]
		bake(mask, meshes[name], FACES[name])
		if mask.save_png(output.path_join(name + "_skin.png")) != OK:
			quit(1)
			return
		if proof:
			var front := portrait(mask, meshes[name], FACES[name], colors[name])
			if front.save_png(output.path_join(name + "_front.png")) != OK:
				quit(1)
				return
	print("Baked %d guest faces in %s" % [FACES.size(), output])
	quit()
