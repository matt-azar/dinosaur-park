class_name Tex
extends RefCounted
## Procedural tiling ground, building surfaces, dinosaur scales, water and clouds.
## Grass, wildflowers and stones share a procedural texture array.
##
## Textures that are picked per vertex live in Texture2DArrays so one material
## (and one draw call) can cover many surfaces.

## Layers of ground().
enum { G_GRASS, G_DIRT, G_SAND, G_ROCK, G_PAVING, G_TARMAC, G_CLIFF }
## Layers of surface(): what MeshBuilder.mat selects. From S_CANVAS on, the
## layers are paint rather than shading: 128 is the vertex color, lighter is
## white paint (awning stripes, sign pictures), darker is dark paint. S_SIGN
## and S_SIGN2 are atlases of sign pictures (MeshBuilder.add_sign).
enum { S_PLAIN, S_WOOD, S_BRICK, S_SHINGLE, S_METAL, S_STONE, S_STRIPE, S_GLASS,
	S_PLASTER, S_TILE, S_CONCRETE, S_THATCH, S_LEAF, S_CANVAS, S_SIGN, S_SIGN2, S_STRATA, S_JOINERY }
const SURFACE_LAYERS := S_JOINERY + 1
## Sign pictures (cells of the S_SIGN / S_SIGN2 atlases, 4 x 4 each): white
## (or dark) paint on the board's own color. Pass one to MeshBuilder.add_sign.
enum { SIGN_TEXT, SIGN_TITLE, SIGN_FOOD, SIGN_DRINK, SIGN_GIFT, SIGN_WC, SIGN_BONE, SIGN_EGG,
	SIGN_BUS, SIGN_WRENCH, SIGN_VIEW, SIGN_STAR, SIGN_LEAF, SIGN_CROSS, SIGN_BROOM, SIGN_JEEP,
	SIGN_UMBRELLA, SIGN_BADGE, SIGN_CLAW, SIGN_ARROW, SIGN_INFO, SIGN_BOLT, SIGN_DINO, SIGN_TICKET,
	SIGN_MENU, SIGN_HAZARD, SIGN_NOTICE, SIGN_CLOCK, SIGN_TRACK, SIGN_DOME, SIGN_BED, SIGN_SUN }

## Layers of foliage(), shared by ground-detail chunks.
enum { F_TUFT, F_FLOWERS, F_STONE }

const GROUND_SIZE := 256
const SURFACE_SIZE := 128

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


## A 256-entry color ramp as RGB bytes: `stops` are evenly spaced colors.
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

## Grass, forest-floor dirt, sand, rock, path paving, road tarmac and cliffs.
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
	var n := s * s
	var grass := PackedByteArray()
	var dirt := PackedByteArray()
	var sand := PackedByteArray()
	var rock := PackedByteArray()
	var tarmac := PackedByteArray()
	for a: PackedByteArray in [grass, dirt, sand, rock, tarmac]:
		a.resize(n * 3)
	var r_grass := _ramp([Palette.MOSS, Palette.MOSS.lerp(Palette.LEAF, 0.6), Palette.LEAF,
		Palette.LEAF.lightened(0.08), Palette.DRY_GRASS])
	var r_dirt := _ramp([Palette.STAINED_TIMBER, Palette.PACKED_EARTH.darkened(0.15),
		Palette.PACKED_EARTH, Palette.PACKED_EARTH.lerp(Palette.SAND, 0.45)])
	var r_sand := _ramp([Palette.SAND.darkened(0.25), Palette.SAND.darkened(0.08), Palette.SAND, Palette.CREAM_PLASTER])
	var r_rock := _ramp([Palette.ROCK_SHADE.darkened(0.3), Palette.ROCK_SHADE,
		Palette.ROCK_SHADE.lerp(Palette.ROCK_LIT, 0.65), Palette.ROCK_LIT])
	var r_tar := _ramp([Palette.CHARCOAL, Palette.SLATE.darkened(0.25), Palette.SLATE, Palette.GRAVEL])
	for i in n:
		var o := i * 3
		var fb := fbm[i]
		var md := mid[i]
		var fn := fine[i]
		var gr := grit[i]
		# Grass: tufts (bright middles, dark roots between) over soft clumps
		# and blades, with the odd paler, drier tuft.
		var tuft := pebble[i]
		var t := (fn * 5 + gr * 3 + md * 5 + fb * 3) >> 4
		t += (40 - mini(tuft, 80)) >> 1
		if slab_v[i] > 226:
			t += 34
		var k := clampi(t, 0, 255) * 3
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
		# Tarmac (a tile is 4 m): fine dark aggregate with pale chips, patched
		# repairs a shade apart, and the odd hairline crack.
		t = 112 + ((gr - 128) >> 2) + ((fn - 128) >> 3) + ((md - 128) >> 3) + ((slab_v[i] - 128) >> 4)
		if gr > 214:
			t += 46
		elif gr < 36:
			t -= 22
		if ck < 7:
			t = t * (ck + 14) / 21
		k = clampi(t, 0, 255) * 3
		tarmac[o] = r_tar[k]
		tarmac[o + 1] = r_tar[k + 1]
		tarmac[o + 2] = r_tar[k + 2]
	var images: Array[Image] = []
	for a: PackedByteArray in [grass, dirt, sand, rock]:
		images.append(Image.create_from_data(s, s, false, Image.FORMAT_RGB8, a))
	images.append(_paving(s))
	images.append(Image.create_from_data(s, s, false, Image.FORMAT_RGB8, tarmac))
	images.append(_cliff(s, fbm, slab_v, crack))
	_cache["rock_rgb"] = rock
	_cache["ground"] = _array(images)
	return _cache["ground"]


## Four meters of limestone. Vary course widths and interrupt the fine seams
## with broad strokes of the same stone, so they disappear at strategy scale.
static func _paving(s: int) -> Image:
	var img := Image.create_empty(s, s, false, Image.FORMAT_RGB8)
	var stone := Palette.LIMESTONE.lerp(Palette.ROCK_LIT, 0.24)
	img.fill(stone.darkened(0.11))
	var y := 0
	for row in 6:
		var depth := s / 4 if row % 3 == 1 else s / 8
		var width := s / 4
		var offset := _hash(row, 7) % width
		for col in 4:
			var h := _hash(col, row + 40)
			var face := stone * (0.98 + h * 0.00016)
			# Wrap the slab that straddles the left edge.
			for x: int in [col * width - offset, col * width - offset + s]:
				img.fill_rect(Rect2i(x + 1, y + 1, width - 1, depth - 1), face)
				for i in 5:
					var k := _hash(h, i)
					var u := x + k % 24
					var v := y + _hash(i, h) % (depth - 5)
					var paint := face * (1.035 if k & 1 else 0.97)
					img.fill_rect(Rect2i(u, v, 22 + k % 16, 3), paint)
					img.fill_rect(Rect2i(u + 9, v + 3, 28, 2), paint)
		y += depth
	return img


# --- Building surfaces -------------------------------------------------------

static func _hash(x: int, y: int) -> int:
	var h := (x * 73856093) ^ (y * 19349663)
	h = (h ^ (h >> 13)) * 1274126177
	return (h >> 8) & 0xff


## Grayscale detail for buildings, vehicles and fences: mid-gray (128) leaves
## the vertex color as it is; darker and lighter shade it (with surface
## detail on, the shader also bumps the surface by it: dark is recessed). One
## tile is 2 m. Signs and placed stone use explicit UVs for their paint.
static func surface() -> Texture2DArray:
	if _cache.has("surface"):
		return _cache["surface"]
	var s := SURFACE_SIZE
	var fbm := _noise(s, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.03, 3, 31)
	var grit := _noise(s, FastNoiseLite.TYPE_SIMPLEX, 0.4, 1, 32)
	var grain := _noise(s, FastNoiseLite.TYPE_SIMPLEX, 0.2, 2, 33)
	var clump := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.09, 1, 34, FastNoiseLite.RETURN_DISTANCE)
	var clump_v := _noise(s, FastNoiseLite.TYPE_CELLULAR, 0.09, 1, 34, FastNoiseLite.RETURN_CELL_VALUE)
	var n := s * s
	var layers: Array[PackedByteArray] = []
	for l in SURFACE_LAYERS:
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
			# Plaster: a soft render, blotchy, with fine sand in it.
			v = 134 + (fb >> 3) + (gr >> 4) + ((grain[i] - 128) >> 4)
			layers[S_PLASTER][i] = clampi(v, 0, 255)
			# Roof tiles: curved clay tiles in 8 rows, channels running down the
			# roof (along y), each row shaded under the one above.
			row = y >> 4
			by = y & 15
			var ch := x & 15
			v = 104 - int(cos((ch - 7.5) * PI / 8.0) * 34.0) + by * 3 + ((_hash(x >> 4, row + 31) - 128) >> 3) + (gr >> 4)
			if by >= 14:
				v -= 40
			layers[S_TILE][i] = clampi(v, 0, 255)
			# Concrete: cast panels 1 m by 0.5 m with thin joints and tie holes.
			v = 132 + (fb >> 2) + (gr >> 3)
			var cy := y & 31
			var cx := x & 63
			if cy == 0 or cx == 0:
				v -= 34
			elif (cy == 8 or cy == 24) and (cx == 12 or cx == 52):
				v -= 50
			layers[S_CONCRETE][i] = clampi(v, 0, 255)
			# Thatch: palm leaf in 4 overlapping courses, fibers running down it.
			var fiber := grain[((y >> 4) & (s - 1)) * s + ((x * 5) & (s - 1))] - 128
			by = y & 31
			v = 104 + (fiber >> 1) + by * 2 + (gr >> 3)
			if by >= 29:
				v -= 50
			layers[S_THATCH][i] = clampi(v, 0, 255)
			# Leaves (hedges, bushes in planters): bright clumps, dark gaps.
			v = 200 - clump[i] + ((clump_v[i] - 128) >> 2) + (gr >> 2)
			layers[S_LEAF][i] = clampi(v, 0, 255)
			# Canvas: broad white and colored stripes (awnings, parasols).
			var band := (x + 8) & 31
			v = 128 + (gr >> 4)
			if band < 15:
				v = 236 + (gr >> 4)
			elif band == 15 or band == 31:
				v = 182
			layers[S_CANVAS][i] = clampi(v, 0, 255)
	# Each fence member gets the full tile along its grain. A light rim
	# borders the face, with a deeper tone at the socket on either end.
	var joinery := layers[S_JOINERY]
	joinery.fill(124)
	for i in 96:
		var x := _hash(i, 12) % s
		var y := _hash(i, 43) % s
		var length := 12 + _hash(i, 21) % 64
		var width := 2 + _hash(i, 6) % 9
		for dx in length:
			var row := y + dx * (i % 5 - 2) / 12
			for dy in range(width * (length - dx) / length):
				joinery[posmod(row + dy, s) * s + (x + dx) % s] = 109 if i % 2 else 132
	for y in s:
		var rim := mini(y, s - 1 - y)
		for x in s:
			var edge := mini(x, s - 1 - x)
			var k := y * s + x
			if rim < 8:
				joinery[k] = 145 if rim >= 4 else 96
			joinery[k] -= maxi(0, 10 - edge) * 4
	_strata(layers[S_STRATA], s)
	_paint_signs(layers[S_SIGN], layers[S_SIGN2])
	var images: Array[Image] = []
	for a in layers:
		images.append(Image.create_from_data(s, s, false, Image.FORMAT_L8, a))
	_cache["surface"] = _array(images)
	return _cache["surface"]


## The same brush as placed rocks, with broad shifts in the stone color.
static func _cliff(s: int, wash: PackedByteArray, slabs: PackedByteArray,
		cracks: PackedByteArray) -> Image:
	var paint := PackedByteArray()
	paint.resize(s * s)
	_strata(paint, s)
	var ramp := _ramp([Palette.ROCK_SHADE, Palette.ROCK_LIT, Palette.LIMESTONE])
	var rgb := PackedByteArray()
	rgb.resize(s * s * 3)
	for i in paint.size():
		# Break up the long beds with angular blocks and occasional fractures.
		var tone := 114 + (paint[i] - 126) * 2 + ((wash[i] - 128) >> 1)
		tone += (slabs[i] - 128) >> 2
		tone -= maxi(0, 16 - cracks[i]) * 3
		var k := clampi(tone, 0, 255) * 3
		rgb[i * 3] = ramp[k]
		rgb[i * 3 + 1] = ramp[k + 1]
		rgb[i * 3 + 2] = ramp[k + 2]
	return Image.create_from_data(s, s, false, Image.FORMAT_RGB8, rgb)


## Tapered strokes across the beds, then broken seams with a pale mineral lip.
## Wrap both ends so the same tile can meet itself around the stone.
static func _strata(pixels: PackedByteArray, s: int) -> void:
	var tiles := s * s / (SURFACE_SIZE * SURFACE_SIZE)
	pixels.fill(126)
	for i in 176 * tiles:
		var seam := i >= 160 * tiles
		var x := _hash(i, 11) % s
		var y := _hash(i, 29) % s
		var length := 10 + _hash(i, 5) % 50
		var width := 2 if seam else 2 + _hash(i, 7) % 10
		if i >= 96 * tiles and not seam:
			length = 3 + length / 4
			width = 1 + width / 4
		var slope := (_hash(i, 17) - 128) * 0.001
		if seam and i % 4 == 0:
			slope += 1.2
			length /= 2
		var value := 108 if _hash(i, 23) < 128 else 133
		if seam:
			value = 86
		for j in length:
			var t := float(j) / length
			var edge := y + roundi(slope * j + 2.0 * absf(t - 0.4))
			var depth := ceili(width * minf(1.0, minf(t * 4.0, (1.0 - t) * 2.0)))
			for k in depth:
				var index := posmod(edge + k, s) * s + (x + j) % s
				pixels[index] = 140 if seam and k == 1 else value


# --- Signs -------------------------------------------------------------------
# Each picture is a few shapes in cell units (0..1, y down). The value 128 is
# the board's own color, 255 white paint and low values dark paint.

## Picture `k` of the atlases: shapes [kind, value, params...]: "r" rect
## (x0, y0, x1, y1), "c" disk (x, y, r), "o" ring (x, y, r, width), "l" line
## (x0, y0, x1, y1, width), "t" triangle (x0, y0, x1, y1, x2, y2).
static func _sign_shapes(k: int) -> Array:
	var w := roundi(Palette.PLATE_PAPER.get_luminance() * 255.0)
	var dk := roundi(Palette.INK.get_luminance() * 255.0)
	var out := []
	match k:
		SIGN_TEXT:
			var xs: Array[float] = [0.08, 0.22, 0.3, 0.45, 0.58, 0.66, 0.8, 0.92]
			for i in xs.size() - 1:
				out.append(["r", w, xs[i], 0.3, xs[i + 1] - 0.03, 0.46])
			for i in 4:
				out.append(["r", w, 0.1 + i * 0.21, 0.58, 0.26 + i * 0.21, 0.68])
		SIGN_TITLE:
			for i in 5:
				var x0 := 0.06 + i * 0.18
				out.append(["r", w, x0, 0.28, x0 + 0.13, 0.72])
				out.append(["r", 128, x0 + 0.045, 0.38 + (i % 2) * 0.14, x0 + 0.085, 0.56 + (i % 2) * 0.14])
		SIGN_FOOD:
			out = [["l", w, 0.36, 0.18, 0.36, 0.84, 0.08], ["r", w, 0.25, 0.16, 0.47, 0.4], ["r", 128, 0.3, 0.12, 0.33, 0.32], ["r", 128, 0.39, 0.12, 0.42, 0.32],
				["l", w, 0.64, 0.5, 0.64, 0.84, 0.08], ["c", w, 0.64, 0.32, 0.13]]
		SIGN_DRINK:
			out = [["t", w, 0.28, 0.32, 0.72, 0.32, 0.62, 0.86], ["t", w, 0.28, 0.32, 0.62, 0.86, 0.38, 0.86], ["l", w, 0.52, 0.32, 0.64, 0.1, 0.06], ["r", w, 0.24, 0.26, 0.76, 0.33]]
		SIGN_GIFT:
			out = [["r", w, 0.22, 0.4, 0.78, 0.86], ["r", w, 0.18, 0.3, 0.82, 0.4], ["r", 128, 0.47, 0.3, 0.53, 0.86], ["c", w, 0.4, 0.22, 0.08], ["c", w, 0.6, 0.22, 0.08]]
		SIGN_WC:
			out = [["c", w, 0.3, 0.2, 0.08], ["r", w, 0.22, 0.32, 0.38, 0.6], ["r", w, 0.23, 0.6, 0.29, 0.86], ["r", w, 0.31, 0.6, 0.37, 0.86],
				["l", w, 0.5, 0.12, 0.5, 0.88, 0.04],
				["c", w, 0.7, 0.2, 0.08], ["t", w, 0.7, 0.3, 0.86, 0.66, 0.54, 0.66], ["r", w, 0.63, 0.66, 0.67, 0.86], ["r", w, 0.73, 0.66, 0.77, 0.86]]
		SIGN_BONE:
			out = [["l", w, 0.28, 0.28, 0.72, 0.72, 0.13], ["c", w, 0.21, 0.31, 0.1], ["c", w, 0.31, 0.21, 0.1], ["c", w, 0.79, 0.69, 0.1], ["c", w, 0.69, 0.79, 0.1]]
		SIGN_EGG:
			out = [["c", w, 0.5, 0.58, 0.26], ["c", w, 0.5, 0.42, 0.21], ["c", w, 0.5, 0.3, 0.15], ["l", 128, 0.3, 0.56, 0.42, 0.48, 0.04], ["l", 128, 0.42, 0.48, 0.54, 0.6, 0.04], ["l", 128, 0.54, 0.6, 0.7, 0.5, 0.04]]
		SIGN_BUS:
			out = [["r", w, 0.16, 0.2, 0.84, 0.74], ["r", 128, 0.23, 0.27, 0.77, 0.46], ["c", w, 0.32, 0.78, 0.08], ["c", w, 0.68, 0.78, 0.08], ["r", 128, 0.25, 0.56, 0.36, 0.65], ["r", 128, 0.64, 0.56, 0.75, 0.65]]
		SIGN_WRENCH:
			out = [["l", w, 0.28, 0.74, 0.62, 0.38, 0.12], ["c", w, 0.68, 0.32, 0.17], ["c", 128, 0.76, 0.24, 0.09], ["c", w, 0.26, 0.76, 0.09]]
		SIGN_VIEW:
			out = [["c", w, 0.31, 0.58, 0.18], ["c", w, 0.69, 0.58, 0.18], ["r", w, 0.38, 0.4, 0.62, 0.56], ["c", 128, 0.31, 0.6, 0.08], ["c", 128, 0.69, 0.6, 0.08], ["r", w, 0.22, 0.24, 0.4, 0.46], ["r", w, 0.6, 0.24, 0.78, 0.46]]
		SIGN_STAR:
			out = [["t", w, 0.5, 0.1, 0.63, 0.5, 0.37, 0.5], ["t", w, 0.12, 0.4, 0.88, 0.4, 0.5, 0.66], ["t", w, 0.5, 0.56, 0.22, 0.88, 0.36, 0.46], ["t", w, 0.5, 0.56, 0.78, 0.88, 0.64, 0.46]]
		SIGN_LEAF:
			out = [["c", w, 0.42, 0.5, 0.27], ["c", w, 0.58, 0.5, 0.27], ["c", 128, 0.19, 0.19, 0.23], ["c", 128, 0.81, 0.81, 0.23], ["l", 128, 0.3, 0.7, 0.7, 0.3, 0.035], ["l", w, 0.2, 0.88, 0.32, 0.7, 0.05]]
		SIGN_CROSS:
			out = [["r", w, 0.37, 0.13, 0.63, 0.87], ["r", w, 0.13, 0.37, 0.87, 0.63]]
		SIGN_BROOM:
			out = [["l", w, 0.74, 0.1, 0.44, 0.58, 0.06], ["t", w, 0.32, 0.5, 0.58, 0.62, 0.36, 0.92], ["t", w, 0.32, 0.5, 0.36, 0.92, 0.12, 0.78], ["r", w, 0.6, 0.8, 0.88, 0.88]]
		SIGN_JEEP:
			out = [["r", w, 0.1, 0.42, 0.9, 0.66], ["r", w, 0.3, 0.24, 0.68, 0.42], ["r", 128, 0.35, 0.29, 0.47, 0.4], ["r", 128, 0.51, 0.29, 0.63, 0.4], ["c", w, 0.3, 0.72, 0.12], ["c", w, 0.72, 0.72, 0.12], ["c", 128, 0.3, 0.72, 0.045], ["c", 128, 0.72, 0.72, 0.045]]
		SIGN_UMBRELLA:
			out = [["c", w, 0.5, 0.52, 0.36], ["r", 128, 0.0, 0.52, 1.0, 1.0], ["l", w, 0.5, 0.2, 0.5, 0.8, 0.05], ["o", w, 0.42, 0.8, 0.08, 0.05], ["r", 128, 0.3, 0.68, 0.5, 0.8]]
		SIGN_BADGE:
			out = [["r", w, 0.25, 0.14, 0.75, 0.5], ["t", w, 0.25, 0.5, 0.75, 0.5, 0.5, 0.88], ["t", 128, 0.5, 0.24, 0.61, 0.52, 0.39, 0.52], ["t", 128, 0.36, 0.42, 0.64, 0.42, 0.5, 0.62]]
		SIGN_CLAW:
			out = [["l", w, 0.24, 0.18, 0.36, 0.82, 0.07], ["l", w, 0.46, 0.14, 0.54, 0.86, 0.07], ["l", w, 0.68, 0.18, 0.74, 0.82, 0.07]]
		SIGN_ARROW:
			out = [["r", w, 0.14, 0.41, 0.6, 0.59], ["t", w, 0.54, 0.2, 0.88, 0.5, 0.54, 0.8]]
		SIGN_INFO:
			out = [["c", w, 0.5, 0.2, 0.09], ["r", w, 0.42, 0.36, 0.58, 0.82], ["r", w, 0.34, 0.36, 0.5, 0.43], ["r", w, 0.34, 0.78, 0.66, 0.86]]
		SIGN_BOLT:
			out = [["t", w, 0.6, 0.08, 0.26, 0.58, 0.54, 0.58], ["t", w, 0.46, 0.42, 0.74, 0.42, 0.4, 0.92]]
		SIGN_DINO:
			# A long-necked herbivore in profile.
			out = [["c", w, 0.42, 0.64, 0.2], ["l", w, 0.5, 0.56, 0.72, 0.2, 0.08], ["c", w, 0.76, 0.18, 0.08], ["l", w, 0.26, 0.68, 0.06, 0.84, 0.06],
				["r", w, 0.3, 0.68, 0.38, 0.9], ["r", w, 0.47, 0.68, 0.55, 0.9]]
		SIGN_TICKET:
			out = [["r", w, 0.12, 0.3, 0.88, 0.7], ["c", 128, 0.12, 0.5, 0.09], ["c", 128, 0.88, 0.5, 0.09], ["l", 128, 0.64, 0.33, 0.64, 0.67, 0.03]]
		SIGN_MENU:
			out = [["r", w, 0.2, 0.08, 0.8, 0.18]]
			for i in 6:
				out.append(["r", w, 0.12, 0.28 + i * 0.11, 0.58 - (i % 3) * 0.08, 0.33 + i * 0.11])
				out.append(["r", w, 0.72, 0.28 + i * 0.11, 0.88, 0.33 + i * 0.11])
		SIGN_HAZARD:
			# The sign atlas stores a scalar multiplier of linear board color.
			# Match ink luminance against the ochre band in world_surface.
			dk = roundi(127.5 * Palette.INK.srgb_to_linear().get_luminance() / Palette.HAZARD.srgb_to_linear().get_luminance())
			for i in 5:
				var x0 := -0.4 + i * 0.36
				out.append(["t", dk, x0, 1.0, x0 + 0.18, 1.0, x0 + 0.62, 0.0])
				out.append(["t", dk, x0, 1.0, x0 + 0.62, 0.0, x0 + 0.44, 0.0])
		SIGN_NOTICE:
			out = [["r", dk, 0.12, 0.08, 0.88, 0.2]]
			for i in 6:
				out.append(["r", dk, 0.12, 0.3 + i * 0.1, 0.88 - (i * 37 % 5) * 0.07, 0.35 + i * 0.1])
		SIGN_CLOCK:
			out = [["c", w, 0.5, 0.5, 0.4], ["o", dk, 0.5, 0.5, 0.36, 0.07], ["l", dk, 0.5, 0.5, 0.5, 0.24, 0.05], ["l", dk, 0.5, 0.5, 0.7, 0.58, 0.05]]
		SIGN_TRACK:
			# A three-toed footprint: the park's mark.
			out = [["c", w, 0.5, 0.7, 0.17], ["l", w, 0.5, 0.62, 0.5, 0.12, 0.09], ["l", w, 0.45, 0.62, 0.18, 0.26, 0.09], ["l", w, 0.55, 0.62, 0.82, 0.26, 0.09]]
		SIGN_DOME:
			out = [["c", w, 0.5, 0.68, 0.36], ["r", 128, 0.0, 0.68, 1.0, 1.0], ["r", w, 0.1, 0.68, 0.9, 0.78], ["l", 128, 0.5, 0.32, 0.5, 0.68, 0.035], ["l", 128, 0.24, 0.48, 0.76, 0.48, 0.035]]
		SIGN_BED:
			out = [["r", w, 0.1, 0.5, 0.9, 0.67], ["r", w, 0.1, 0.28, 0.19, 0.82], ["r", w, 0.81, 0.58, 0.9, 0.82], ["c", w, 0.32, 0.42, 0.09], ["r", w, 0.44, 0.36, 0.88, 0.5]]
		SIGN_SUN:
			out = [["c", w, 0.5, 0.5, 0.18]]
			for i in 8:
				var a := i * TAU / 8.0
				out.append(["l", w, 0.5 + cos(a) * 0.27, 0.5 + sin(a) * 0.27, 0.5 + cos(a) * 0.4, 0.5 + sin(a) * 0.4, 0.06])
	return out


## Paints every sign picture into the two atlas layers (4 x 4 cells each).
static func _paint_signs(a: PackedByteArray, b: PackedByteArray) -> void:
	var s := SURFACE_SIZE
	a.fill(128)
	b.fill(128)
	var cell := s / 4
	# A margin of plain board keeps mipmaps from bleeding between cells.
	var inner := cell - 4
	for k in 32:
		var dst := a if k < 16 else b
		var ox := (k % 4) * cell + 2
		var oy := ((k % 16) / 4) * cell + 2
		for shape: Array in _sign_shapes(k):
			var kind: String = shape[0]
			var val: int = shape[1]
			var px: Array[float] = []
			for i in range(2, shape.size()):
				px.append(float(shape[i]) * inner)
			var lo := Vector2.ZERO
			var hi := Vector2.ZERO
			match kind:
				"r":
					lo = Vector2(px[0], px[1])
					hi = Vector2(px[2], px[3])
				"c", "o":
					lo = Vector2(px[0] - px[2], px[1] - px[2])
					hi = Vector2(px[0] + px[2], px[1] + px[2])
				"l":
					lo = Vector2(minf(px[0], px[2]), minf(px[1], px[3])) - Vector2.ONE * px[4]
					hi = Vector2(maxf(px[0], px[2]), maxf(px[1], px[3])) + Vector2.ONE * px[4]
				"t":
					lo = Vector2(minf(px[0], minf(px[2], px[4])), minf(px[1], minf(px[3], px[5])))
					hi = Vector2(maxf(px[0], maxf(px[2], px[4])), maxf(px[1], maxf(px[3], px[5])))
			for y in range(maxi(0, floori(lo.y) - 1), mini(inner, ceili(hi.y) + 1)):
				for x in range(maxi(0, floori(lo.x) - 1), mini(inner, ceili(hi.x) + 1)):
					var p := Vector2(x + 0.5, y + 0.5)
					var dist := 0.0   # signed distance in pixels, negative inside
					match kind:
						"r":
							dist = maxf(maxf(px[0] - p.x, p.x - px[2]), maxf(px[1] - p.y, p.y - px[3]))
						"c":
							dist = p.distance_to(Vector2(px[0], px[1])) - px[2]
						"o":
							dist = absf(p.distance_to(Vector2(px[0], px[1])) - px[2]) - px[3] * 0.5
						"l":
							var a0 := Vector2(px[0], px[1])
							var ab := Vector2(px[2], px[3]) - a0
							var t := clampf((p - a0).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
							dist = p.distance_to(a0 + ab * t) - px[4] * 0.5
						"t":
							dist = _tri_dist(p, Vector2(px[0], px[1]), Vector2(px[2], px[3]), Vector2(px[4], px[5]))
					var cover := clampf(0.5 - dist, 0.0, 1.0)
					if cover > 0.0:
						var i := (oy + y) * s + ox + x
						dst[i] = int(lerpf(dst[i], val, cover))


## Signed distance (pixels) from `p` to a triangle: negative inside.
static func _tri_dist(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> float:
	var d := INF
	var inside := true
	var area := (b - a).cross(c - a)
	var pts: Array[Vector2] = [a, b, c]
	for k in 3:
		var e0 := pts[k]
		var ed := pts[(k + 1) % 3] - e0
		var t := clampf((p - e0).dot(ed) / maxf(ed.length_squared(), 0.0001), 0.0, 1.0)
		d = minf(d, p.distance_to(e0 + ed * t))
		if ed.cross(p - e0) * area < 0.0:
			inside = false
	return -d if inside else d


# --- Ground cover ------------------------------------------------------------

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


## Grass, flowers and the same rock grain used by road curbs.
static func foliage() -> Texture2DArray:
	if _cache.has("foliage"):
		return _cache["foliage"]
	ground()
	var s := GROUND_SIZE
	var tuft := PackedByteArray()
	var flowers := PackedByteArray()
	_fill(tuft, s * s, Palette.LEAF)
	_fill(flowers, s * s, Palette.MOSS)
	# Three loose sweeps. Keep leaf green in transparent texels too so
	# filtering the silhouette at a distance picks up the lawn color.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for b in 22:
		var group := b % 3 - 1
		var base_x := 0.5 + group * 0.19 + rng.randf_range(-0.09, 0.09)
		var lean := group * 0.09 + rng.randf_range(-0.08, 0.12)
		var height := rng.randf_range(0.38, 0.76) + (0.16 if group == 0 else 0.0)
		var width := rng.randf_range(0.025, 0.047)
		var root := Palette.LEAF.lerp(Palette.MOSS, rng.randf() * 0.16)
		var tip := Palette.LEAF.lerp(Palette.DRY_GRASS, rng.randf_range(0.3, 1.0)).lightened(0.1)
		_blade(tuft, s, Rect2(0, 0, 1, 1), base_x, lean, height, width, root, tip)
	# Flowers: four kinds, one per quarter of the image.
	var petals: Array[Color] = [Palette.FLOWER_OCHRE, Palette.FLOWER_CREAM, Palette.FLOWER_ROSE, Palette.FLOWER_HEATHER]
	for q in 4:
		var cell := Rect2((q % 2) * 0.5, (q / 2) * 0.5, 0.5, 0.5)
		for b in 5:
			_blade(flowers, s, cell, rng.randf_range(0.35, 0.65), rng.randf_range(-0.3, 0.3), rng.randf_range(0.35, 0.6), 0.035, Palette.MOSS, Palette.LEAF)
		for f in 3:
			var bx := 0.3 + 0.2 * f + rng.randf_range(-0.04, 0.04)
			var top := rng.randf_range(0.62, 0.84)
			_blade(flowers, s, cell, 0.5 + (bx - 0.5) * 0.3, (bx - 0.5) * 1.1, top, 0.022, Palette.MOSS, Palette.LEAF)
			var center := cell.position + Vector2(bx, 1.0 - top) * cell.size
			_bloom(flowers, s, center, 0.058, petals[q])
	var stone := Image.create_from_data(s, s, false, Image.FORMAT_RGB8, _cache["rock_rgb"])
	stone.convert(Image.FORMAT_RGBA8)
	var images: Array[Image] = [
		Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, tuft),
		Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, flowers),
		stone,
	]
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


static func _bloom(a: PackedByteArray, s: int, center: Vector2, radius: float, petal: Color) -> void:
	var r := int(radius * s)
	var cx := int(center.x * s)
	var cy := int(center.y * s)
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			if x < 0 or y < 0 or x >= s or y >= s:
				continue
			var p := Vector2(x - cx, y - cy) / float(r)
			var d := p.length()
			var lobes := 0.72 + 0.28 * cos(p.angle() * 5.0)
			if d < 0.3:
				_put(a, y * s + x, Palette.FLOWER_MADDER if petal == Palette.FLOWER_OCHRE else Palette.FLOWER_OCHRE, 255)
			elif d < lobes:
				_put(a, y * s + x, petal.darkened(0.25 * (1.0 - d)), 255)


# --- Skin, water, sky --------------------------------------------------------

## Dinosaur hide: rounded scales. Returns [albedo detail (gray), normal map].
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
## and slow, for the patchy color of open land that hides texture tiling.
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
	if not _cache.has("clothes"):
		Palette.dress_guests()
		_cache["clothes"] = true
	ground()
	surface()
	foliage()
	scales()
	water_normal()
	clouds()
	return Time.get_ticks_msec() - t
