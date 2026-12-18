class_name Grade
extends RefCounted
## Living Paleoart color grade. One 33-cube table in the adjustment pass, built
## once at startup (the pass is already on: saturation and contrast 1.06).
## The compatibility renderer samples it in sRGB, after tonemap.
##
## Shadows lift toward a deep teal-violet, lights move toward ochre and the
## white point toward plate paper, and midtones stay on the input so a material
## keeps its own color. A lerp of the whole shadow range toward a dark teal
## (the scratch prototype) darkened and muddied those colors, so this is a
## screen lift that ends by mid gray and a highlight pull that starts above it.


const SIDE := 33

# Black-point lift: deep teal-violet, still dark (g above r, b above g).
const LIFT_R := 0.042
const LIFT_G := 0.055
const LIFT_B := 0.074
# Lights lean ochre. White settles part way from pure white toward plate paper.
const OCHRE_R := 1.0
const OCHRE_G := 0.86
const OCHRE_B := 0.62
const WHITE_R := 0.974
const WHITE_G := 0.948
const WHITE_B := 0.888


## Puts the table on `env` and returns how long the build took, in milliseconds.
static func apply(env: Environment) -> float:
	var t0 := Time.get_ticks_usec()
	env.adjustment_color_correction = _table()
	return (Time.get_ticks_usec() - t0) / 1000.0


static func _table() -> ImageTexture3D:
	var n := SIDE
	var last := float(n - 1)
	var slices: Array[Image] = []
	var stride := n * 4
	for z in n:
		var b := float(z) / last
		var bytes := PackedByteArray()
		bytes.resize(n * n * 4)
		for y in n:
			var g := float(y) / last
			var row := y * stride
			for x in n:
				var mapped := _map(float(x) / last, g, b)
				var i := row + x * 4
				bytes[i] = mapped.x
				bytes[i + 1] = mapped.y
				bytes[i + 2] = mapped.z
				bytes[i + 3] = 255
		slices.append(Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, bytes))
	var tex := ImageTexture3D.new()
	var err := tex.create(Image.FORMAT_RGBA8, n, n, n, false, slices)
	assert(err == OK, "grade table failed to build")
	return tex


## sRGB in, sRGB byte out. Luminance is the scratch prototype's weights.
static func _map(r: float, g: float, b: float) -> Vector3i:
	var lum := 0.3 * r + 0.55 * g + 0.15 * b
	# 1 at black, 0 by the middle. 0 through the mids, 1 at white.
	var shadow_w := pow(clampf((0.45 - lum) / 0.45, 0.0, 1.0), 1.7)
	var light_w := pow(clampf((lum - 0.62) / 0.38, 0.0, 1.0), 1.45)
	# Screen with the lift: black rises, a color already lighter than the lift does not sink.
	r = r + LIFT_R * (1.0 - r) * shadow_w
	g = g + LIFT_G * (1.0 - g) * shadow_w
	b = b + LIFT_B * (1.0 - b) * shadow_w
	var hw := light_w * 0.28
	r = r + (OCHRE_R - r) * hw
	g = g + (OCHRE_G - g) * hw
	b = b + (OCHRE_B - b) * hw
	var pw := light_w * 0.40
	r = r + (WHITE_R - r) * pw
	g = g + (WHITE_G - g) * pw
	b = b + (WHITE_B - b) * pw
	return Vector3i(_byte(r), _byte(g), _byte(b))


static func _byte(v: float) -> int:
	return clampi(int(round(clampf(v, 0.0, 1.0) * 255.0)), 0, 255)
