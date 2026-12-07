class_name Tex
extends RefCounted
## Every texture in the game is painted here, in code, the first time it is
## asked for: tiling ground and building surfaces, leaf and grass cards, the
## dinosaurs' scales, water ripples and clouds. Nothing is loaded from disk.
##
## Textures that are picked per vertex live in Texture2DArrays so one material
## (and one draw call) can cover many surfaces.

## Layers of ground().
enum { G_GRASS, G_DIRT, G_SAND, G_ROCK, G_PAVING }
## Layers of surface(): what MeshBuilder.mat selects.
enum { S_PLAIN, S_WOOD, S_BRICK, S_SHINGLE, S_METAL, S_STONE, S_STRIPE, S_GLASS }
## Layers of foliage().
enum { F_NEEDLES, F_FROND, F_LEAVES, F_BARK, F_TUFT, F_FLOWERS, F_STONE }

const GROUND_SIZE := 256
const SURFACE_SIZE := 128
const FOLIAGE_SIZE := 256

static var _cache := {}


# --- Noise helpers -----------------------------------------------------------

## A seamless square of noise as bytes (0..255), one per pixel.
static func _noise(size: int, type: int, freq: float, octaves := 1, seed_value := 1, cell_return := -1) -> PackedByteArray:
	var n := FastNoiseLite.new()
	n.noise_type = type
	n.seed = seed_value
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	n.fractal_octaves = octaves
	if cell_return >= 0:
		n.cellular_return_type = cell_return
		n.cellular_jitter = 1.0
	var img := n.get_seamless_image(size, size, false, false, 0.2, true)
	img.convert(Image.FORMAT_L8)
	return img.get_data()


static func _noise_image(size: int, type: int, freq: float, octaves := 1, seed_value := 1, cell_return := -1) -> Image:
	return Image.create_from_data(size, size, false, Image.FORMAT_L8, _noise(size, type, freq, octaves, seed_value, cell_return))


## A 256-entry colour ramp as RGB bytes: `stops` are evenly spaced colours.
static func _ramp(stops: Array[Color]) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(768)
	var last := stops.size() - 1
	for i in 256:
		var f := i / 255.0 * last
		var k := mini(int(f), last - 1)
		var c := stops[k].lerp(stops[k + 1], f - k)
		out[i * 3] = int(c.r * 255.0)
		out[i * 3 + 1] = int(c.g * 255.0)
		out[i * 3 + 2] = int(c.b * 255.0)
	return out


static func _array(images: Array[Image]) -> Texture2DArray:
	for img in images:
		img.generate_mipmaps()
	var t := Texture2DArray.new()
	t.create_from_images(images)
	return t


static func _texture(img: Image, mipmaps := true) -> ImageTexture:
	if mipmaps:
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# --- Ground ------------------------------------------------------------------

## Grass, forest-floor dirt, sand, rock, path paving and road tarmac; each tiles.
static func ground() -> Texture2DArray:
	if _cache.has("ground"):
		return _cache["ground"]
	var s := GROUND_SIZE
	var fbm := _noise(s, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.018, 4, 11)
	var mid := _noise(s, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.07, 3, 13)
	var fine := _noise(s, FastNoiseLite.TYPE_SIMPLEX, 0.24, 2, 12)
	var grit := _noise(s, FastNoiseLite.TYPE_SIMPLEX, 0.45, 1, 17)
	var pebble := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.11, 1, 15, FastNoiseLite.RETURN_DISTANCE)
	var crack := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.03, 1, 19, FastNoiseLite.RETURN_DISTANCE2_SUB)
	var slab_v := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.05, 1, 21, FastNoiseLite.RETURN_CELL_VALUE)
	var slab_e := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.05, 1, 21, FastNoiseLite.RETURN_DISTANCE2_SUB)
	var n := s * s
	var grass := PackedByteArray()
	var dirt := PackedByteArray()
	var sand := PackedByteArray()
	var rock := PackedByteArray()
	var paving := PackedByteArray()
	var tarmac := PackedByteArray()
	for a: PackedByteArray in [grass, dirt, sand, rock, paving, tarmac]:
		a.resize(n * 3)
	var r_grass := _ramp([Color(0.17, 0.29, 0.1), Color(0.25, 0.39, 0.14), Color(0.35, 0.48, 0.19), Color(0.46, 0.56, 0.25), Color(0.6, 0.64, 0.33)])
	var r_dirt := _ramp([Color(0.2, 0.15, 0.1), Color(0.33, 0.25, 0.16), Color(0.44, 0.34, 0.22), Color(0.55, 0.45, 0.31)])
	var r_sand := _ramp([Color(0.62, 0.54, 0.36), Color(0.76, 0.68, 0.47), Color(0.86, 0.79, 0.57), Color(0.93, 0.87, 0.67)])
	var r_rock := _ramp([Color(0.2, 0.19, 0.18), Color(0.38, 0.36, 0.33), Color(0.52, 0.5, 0.45), Color(0.66, 0.63, 0.57)])
	var r_tar := _ramp([Color(0.13, 0.13, 0.13), Color(0.24, 0.24, 0.23), Color(0.31, 0.31, 0.3), Color(0.42, 0.41, 0.39)])
	var r_pave := _ramp([Color(0.32, 0.29, 0.25), Color(0.6, 0.54, 0.43), Color(0.72, 0.65, 0.51), Color(0.82, 0.75, 0.6)])
	for i in n:
		var o := i * 3
		var fb := fbm[i]
		var md := mid[i]
		var fn := fine[i]
		var gr := grit[i]
		# Grass: blades (fine) over soft clumps.
		var t := (fn * 5 + gr * 3 + md * 5 + fb * 3) >> 4
		var k := t * 3
		grass[o] = r_grass[k]
		grass[o + 1] = r_grass[k + 1]
		grass[o + 2] = r_grass[k + 2]
		# Dirt: earth with paler pebbles.
		t = (fb * 6 + md * 5 + gr * 5) >> 4
		if pebble[i] < 26:
			t = mini(255, t + 90 - pebble[i] * 2)
		k = t * 3
		dirt[o] = r_dirt[k]
		dirt[o + 1] = r_dirt[k + 1]
		dirt[o + 2] = r_dirt[k + 2]
		# Sand: fine grain.
		t = (fb * 4 + gr * 7 + fn * 5) >> 4
		k = t * 3
		sand[o] = r_sand[k]
		sand[o + 1] = r_sand[k + 1]
		sand[o + 2] = r_sand[k + 2]
		# Rock: mottled, with dark cracks.
		t = (fb * 6 + md * 6 + gr * 4) >> 4
		var ck := crack[i]
		if ck < 28:
			t = t * (ck + 12) / 40
		k = t * 3
		rock[o] = r_rock[k]
		rock[o + 1] = r_rock[k + 1]
		rock[o + 2] = r_rock[k + 2]
		# Paving: irregular flagstones, each its own shade, dark joints between.
		t = 110 + (slab_v[i] >> 1) + ((gr - 128) >> 2)
		var e := slab_e[i]
		if e < 20:
			t = t * (e + 8) / 28
		k = clampi(t, 0, 255) * 3
		paving[o] = r_pave[k]
		paving[o + 1] = r_pave[k + 1]
		paving[o + 2] = r_pave[k + 2]
		# Tarmac: fine aggregate, worn paler in patches, the odd dark crack.
		t = (gr * 7 + fn * 4 + md * 3 + fb * 2) >> 4
		if ck < 14:
			t = t * (ck + 18) / 32
		k = clampi(t, 0, 255) * 3
		tarmac[o] = r_tar[k]
		tarmac[o + 1] = r_tar[k + 1]
		tarmac[o + 2] = r_tar[k + 2]
	var images: Array[Image] = []
	for a: PackedByteArray in [grass, dirt, sand, rock, paving, tarmac]:
		images.append(Image.create_from_data(s, s, false, Image.FORMAT_RGB8, a))
	_cache["rock_rgb"] = rock
	_cache["ground"] = _array(images)
	return _cache["ground"]


# --- Building surfaces -------------------------------------------------------

static func _hash(x: int, y: int) -> int:
	var h := (x * 73856093) ^ (y * 19349663)
	h = (h ^ (h >> 13)) * 1274126177
	return (h >> 8) & 0xff


## Greyscale detail for buildings, vehicles and fences: mid-grey (128) leaves
## the vertex colour as it is; darker and lighter shade it. One tile is 2 m.
static func surface() -> Texture2DArray:
	if _cache.has("surface"):
		return _cache["surface"]
	var s := SURFACE_SIZE
	var fbm := _noise(s, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.03, 3, 31)
	var grit := _noise(s, FastNoiseLite.TYPE_SIMPLEX, 0.4, 1, 32)
	var grain := _noise(s, FastNoiseLite.TYPE_SIMPLEX, 0.2, 2, 33)
	var n := s * s
	var layers: Array[PackedByteArray] = []
	for l in 8:
		var a := PackedByteArray()
		a.resize(n)
		layers.append(a)
	for y in s:
		for x in s:
			var i := y * s + x
			var fb := fbm[i] - 128
			var gr := grit[i] - 128
			# Plain painted wall: faint mottling.
			layers[S_PLAIN][i] = 128 + (fb >> 3) + (gr >> 4)
			# Wood: 8 planks across, grain running along them.
			var plank := x >> 4
			var px := x & 15
			var streak := grain[((y >> 3) & (s - 1)) * s + ((x * 3) & (s - 1))] - 128
			var v := 128 + (streak >> 2) + ((_hash(plank, 3) - 128) >> 3)
			if px == 0:
				v -= 60
			elif px == 1 or px == 15:
				v -= 18
			layers[S_WOOD][i] = clampi(v, 0, 255)
			# Brick: 8 courses, every other one shifted half a brick.
			var row := y >> 4
			var bx := (x + (16 if row & 1 == 1 else 0)) & (s - 1)
			var by := y & 15
			var col := bx >> 5
			v = 124 + ((_hash(col, row) - 128) >> 2) + (gr >> 3)
			if by < 2 or (bx & 31) < 2:
				v = 168 + (gr >> 3)
			elif by == 2 or (bx & 31) == 2:
				v -= 26
			layers[S_BRICK][i] = clampi(v, 0, 255)
			# Shingles: 8 overlapping rows, each tile darker under the row above.
			row = y >> 4
			by = y & 15
			bx = (x + (10 if row & 1 == 1 else 0)) & (s - 1)
			var tab := bx / 21
			v = 92 + by * 4 + ((_hash(tab, row + 9) - 128) >> 2) + (gr >> 3)
			if by == 15:
				v = 150
			if bx % 21 == 0:
				v -= 36
			layers[S_SHINGLE][i] = clampi(v, 0, 255)
			# Metal: sheet panels with seams and rivets, lightly brushed.
			v = 128 + (streak >> 3) + (fb >> 3)
			var my := y & 63
			var mx := x & 63
			if my == 0 or mx == 0:
				v -= 46
			elif my == 1 or mx == 1:
				v += 22
			if (my == 6 or my == 58) and (mx & 15) == 8:
				v += 40
			layers[S_METAL][i] = clampi(v, 0, 255)
			# Stone and concrete: stronger mottling and speckles.
			v = 128 + (fb >> 1) + (gr >> 2)
			layers[S_STONE][i] = clampi(v, 0, 255)
			# Stripes: canvas awnings and corrugated roofs.
			v = 128 + int(sin(x * TAU / 16.0) * 26.0) + (gr >> 4)
			layers[S_STRIPE][i] = clampi(v, 0, 255)
			layers[S_GLASS][i] = 128
	var images: Array[Image] = []
	for a in layers:
		images.append(Image.create_from_data(s, s, false, Image.FORMAT_L8, a))
	_cache["surface"] = _array(images)
	return _cache["surface"]


# --- Foliage -----------------------------------------------------------------

static func _put(a: PackedByteArray, i: int, c: Color, alpha: int) -> void:
	var o := i * 4
	a[o] = int(c.r * 255.0)
	a[o + 1] = int(c.g * 255.0)
	a[o + 2] = int(c.b * 255.0)
	a[o + 3] = alpha


static func _fill(a: PackedByteArray, n: int, c: Color) -> void:
	a.resize(n * 4)
	var r := int(c.r * 255.0)
	var g := int(c.g * 255.0)
	var b := int(c.b * 255.0)
	for i in n:
		var o := i * 4
		a[o] = r
		a[o + 1] = g
		a[o + 2] = b


## Cut-out cards for plants (alpha is the cut-out) plus tiling bark and stone.
static func foliage() -> Texture2DArray:
	if _cache.has("foliage"):
		return _cache["foliage"]
	ground()
	var s := FOLIAGE_SIZE
	var n := s * s
	var fine := _noise(s, FastNoiseLite.TYPE_SIMPLEX, 0.2, 2, 41)
	var fbm := _noise(s, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.03, 3, 42)
	var leaf_d := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.075, 1, 43, FastNoiseLite.RETURN_DISTANCE)
	var leaf_v := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.075, 1, 43, FastNoiseLite.RETURN_CELL_VALUE)
	var leaf_d2 := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.12, 1, 44, FastNoiseLite.RETURN_DISTANCE)
	var needles := PackedByteArray()
	var frond := PackedByteArray()
	var leaves := PackedByteArray()
	var bark := PackedByteArray()
	var tuft := PackedByteArray()
	var flowers := PackedByteArray()
	var stone := PackedByteArray()
	_fill(needles, n, Color(0.1, 0.22, 0.12))
	_fill(frond, n, Color(0.2, 0.38, 0.12))
	_fill(leaves, n, Color(0.16, 0.32, 0.1))
	_fill(tuft, n, Color(0.24, 0.4, 0.14))
	_fill(flowers, n, Color(0.24, 0.4, 0.14))
	bark.resize(n * 4)
	stone.resize(n * 4)
	var r_needle := _ramp([Color(0.07, 0.17, 0.1), Color(0.14, 0.3, 0.16), Color(0.22, 0.42, 0.22), Color(0.36, 0.54, 0.28)])
	var r_frond := _ramp([Color(0.12, 0.27, 0.08), Color(0.22, 0.42, 0.13), Color(0.36, 0.56, 0.2), Color(0.55, 0.68, 0.3)])
	var r_leaf := _ramp([Color(0.12, 0.26, 0.08), Color(0.2, 0.4, 0.12), Color(0.32, 0.53, 0.17), Color(0.48, 0.65, 0.24)])
	var r_bark := _ramp([Color(0.16, 0.11, 0.07), Color(0.3, 0.22, 0.14), Color(0.42, 0.32, 0.21), Color(0.54, 0.44, 0.31)])
	var rock: PackedByteArray = _cache["rock_rgb"]
	var inv := 1.0 / s
	for y in s:
		var v := (y + 0.5) * inv
		for x in s:
			var i := y * s + x
			var o := i * 4
			var u := (x + 0.5) * inv
			# Needles: a conifer bough's skirt, unrolled: the tip is at the top,
			# the ragged hem at the bottom; needle streaks run down it.
			var streak := fine[((y >> 2) & (s - 1)) * s + ((x * 3) & (s - 1))]
			var hem := 0.7 + 0.3 * absf(sin(u * PI * 8.0)) - (255 - streak) * 0.0012 * v
			if v < hem and (v < 0.45 or streak > 70):
				var t := clampi(int(streak * 0.7 + fbm[i] * 0.3 + (v - 0.6) * 120.0), 0, 255) * 3
				needles[o] = r_needle[t]
				needles[o + 1] = r_needle[t + 1]
				needles[o + 2] = r_needle[t + 2]
				needles[o + 3] = 255
			# Frond: a feather-shaped leaf growing up the image from its base.
			var along := 1.0 - v
			var d := absf(u - 0.5)
			var half := 0.47 * pow(sin(PI * clampf(along * 0.93 + 0.06, 0.0, 1.0)), 0.55)
			var rib := d < 0.022 * (1.15 - along)
			if rib or (d < half and fposmod(along * 22.0 - d * 7.0, 1.0) < 0.66 + 0.24 * (1.0 - d / half)):
				var t := clampi(int(60.0 + 150.0 * (1.0 - d / maxf(half, 0.01)) * 0.5 + (fine[i] - 128) * 0.5 + along * 50.0), 0, 255) * 3
				if rib:
					t = 215 * 3
				frond[o] = r_frond[t]
				frond[o + 1] = r_frond[t + 1]
				frond[o + 2] = r_frond[t + 2]
				frond[o + 3] = 255
			# Leaves: a round clump of small leaves with gaps towards the rim.
			var rr := Vector2(u - 0.5, v - 0.5).length() * 2.0 + (fbm[i] - 128) * 0.0016
			var ld := mini(leaf_d[i], leaf_d2[i] + 26)
			if rr < 0.96 and ld < 118 - int(maxf(0.0, rr - 0.45) * 120.0):
				var t := clampi(int(leaf_v[i] * 0.55 + (118 - ld) * 0.9 + (fine[i] - 128) * 0.25 - rr * 25.0 + (0.5 - v) * 70.0), 0, 255) * 3
				leaves[o] = r_leaf[t]
				leaves[o + 1] = r_leaf[t + 1]
				leaves[o + 2] = r_leaf[t + 2]
				leaves[o + 3] = 255
			# Bark: ridges running up the trunk.
			var ridge := fine[((y >> 3) & (s - 1)) * s + ((x * 2) & (s - 1))]
			var tb := clampi((ridge * 3 + fbm[i]) >> 2, 0, 255) * 3
			bark[o] = r_bark[tb]
			bark[o + 1] = r_bark[tb + 1]
			bark[o + 2] = r_bark[tb + 2]
			bark[o + 3] = 255
			stone[o] = rock[i * 3]
			stone[o + 1] = rock[i * 3 + 1]
			stone[o + 2] = rock[i * 3 + 2]
			stone[o + 3] = 255
	# Grass tuft: a fan of blades from the bottom edge.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for b in 22:
		var base_x := rng.randf_range(0.3, 0.7)
		var lean := rng.randf_range(-0.34, 0.34) + (base_x - 0.5) * 0.7
		var height := rng.randf_range(0.5, 0.97)
		var width := rng.randf_range(0.022, 0.04)
		var dark := Color(0.2, 0.36, 0.1).lerp(Color(0.26, 0.42, 0.13), rng.randf())
		var light := Color(0.4, 0.56, 0.2).lerp(Color(0.54, 0.66, 0.26), rng.randf())
		_blade(tuft, s, Rect2(0, 0, 1, 1), base_x, lean, height, width, dark, light)
	# Flowers: four kinds, one per quarter of the image.
	var petals: Array[Color] = [Color(0.98, 0.86, 0.22), Color(0.96, 0.96, 0.98), Color(0.9, 0.36, 0.52), Color(0.62, 0.46, 0.92)]
	for q in 4:
		var cell := Rect2((q % 2) * 0.5, (q / 2) * 0.5, 0.5, 0.5)
		for b in 5:
			_blade(flowers, s, cell, rng.randf_range(0.35, 0.65), rng.randf_range(-0.3, 0.3), rng.randf_range(0.35, 0.6), 0.035, Color(0.16, 0.3, 0.09), Color(0.36, 0.52, 0.18))
		for f in 3:
			var bx := 0.3 + 0.2 * f + rng.randf_range(-0.04, 0.04)
			var top := rng.randf_range(0.62, 0.84)
			_blade(flowers, s, cell, 0.5 + (bx - 0.5) * 0.3, (bx - 0.5) * 1.1, top, 0.022, Color(0.18, 0.32, 0.1), Color(0.3, 0.46, 0.16))
			var centre := cell.position + Vector2(bx, 1.0 - top) * cell.size
			_bloom(flowers, s, centre, 0.058, petals[q])
	var images: Array[Image] = []
	for a: PackedByteArray in [needles, frond, leaves, bark, tuft, flowers, stone]:
		images.append(Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, a))
	_cache["foliage"] = _array(images)
	return _cache["foliage"]


## Paints one grass blade into `cell` (a part of the image, in 0..1 units).
static func _blade(a: PackedByteArray, s: int, cell: Rect2, base_x: float, lean: float, height: float, width: float, dark: Color, light: Color) -> void:
	var y0 := int(cell.position.y * s)
	var rows := int(cell.size.y * s)
	var x0 := cell.position.x * s
	var w := cell.size.x * s
	for r in int(rows * height):
		var t := float(r) / (rows * height)
		var cx := x0 + (base_x + lean * t * t) * w
		var half := maxf(0.6, width * w * (1.0 - t * 0.85))
		var c := dark.lerp(light, t)
		var y := y0 + rows - 1 - r
		for x in range(maxi(int(x0), int(cx - half)), mini(int(x0 + w), int(cx + half) + 1)):
			_put(a, y * s + x, c.darkened(0.12) if x < cx else c, 255)


static func _bloom(a: PackedByteArray, s: int, centre: Vector2, radius: float, petal: Color) -> void:
	var r := int(radius * s)
	var cx := int(centre.x * s)
	var cy := int(centre.y * s)
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			if x < 0 or y < 0 or x >= s or y >= s:
				continue
			var p := Vector2(x - cx, y - cy) / float(r)
			var d := p.length()
			var lobes := 0.72 + 0.28 * cos(p.angle() * 5.0)
			if d < 0.3:
				_put(a, y * s + x, Color(0.95, 0.7, 0.15) if petal.g < 0.9 or petal.b > 0.5 else Color(0.8, 0.45, 0.1), 255)
			elif d < lobes:
				_put(a, y * s + x, petal.darkened(0.25 * (1.0 - d)), 255)


# --- Skin, water, sky --------------------------------------------------------

## Dinosaur hide: rounded scales. Returns [albedo detail (grey), normal map].
static func scales() -> Array:
	if not _cache.has("scales"):
		var s := 256
		var dist := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.09, 1, 51, FastNoiseLite.RETURN_DISTANCE)
		var value := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.09, 1, 51, FastNoiseLite.RETURN_CELL_VALUE)
		var fbm := _noise(s, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.025, 3, 52)
		var albedo := PackedByteArray()
		var height := PackedByteArray()
		albedo.resize(s * s)
		height.resize(s * s)
		for i in s * s:
			# Each scale is a dome: bright in the middle, dark in the creases.
			var dome := 255 - mini(255, dist[i] * 2)
			height[i] = dome
			albedo[i] = clampi(96 + (dome >> 2) + ((value[i] - 128) >> 3) + ((fbm[i] - 128) >> 2), 0, 255)
		var bump := Image.create_from_data(s, s, false, Image.FORMAT_L8, height)
		bump.convert(Image.FORMAT_RGBA8)
		bump.bump_map_to_normal_map(5.0)
		_cache["scales"] = [_texture(Image.create_from_data(s, s, false, Image.FORMAT_L8, albedo)), _texture(bump)]
	return _cache["scales"]


## Ripples for the water surface, as a tiling normal map.
static func water_normal() -> ImageTexture:
	if not _cache.has("water_n"):
		var img := _noise_image(256, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.035, 3, 61)
		img.convert(Image.FORMAT_RGBA8)
		img.bump_map_to_normal_map(7.0)
		_cache["water_n"] = _texture(img)
	return _cache["water_n"]


## Soft tiling noise. Red: billowy, for clouds in the sky, their shadows on
## the ground, foam, and ragged borders between ground textures. Green: broad
## and slow, for the patchy colour of open land that hides texture tiling.
static func clouds() -> ImageTexture:
	if not _cache.has("clouds"):
		var s := 256
		var billow := _noise(s, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.012, 5, 71)
		var broad := _noise(s, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.007, 2, 72)
		var data := PackedByteArray()
		data.resize(s * s * 2)
		for i in s * s:
			data[i * 2] = billow[i]
			data[i * 2 + 1] = broad[i]
		_cache["clouds"] = _texture(Image.create_from_data(s, s, false, Image.FORMAT_RG8, data))
	return _cache["clouds"]


## Builds everything now (so the first frame doesn't hitch) and returns how long it took.
static func warm_up() -> int:
	var t := Time.get_ticks_msec()
	ground()
	surface()
	foliage()
	scales()
	water_normal()
	clouds()
	return Time.get_ticks_msec() - t
