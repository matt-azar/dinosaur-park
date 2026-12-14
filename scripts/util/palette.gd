class_name Palette
extends RefCounted
## Living Paleoart swatches in sRGB (docs/art-direction.md).

const DEEP_TEAL := Color("#1e4a48")
const JADE := Color("#3f7f6d")
const LEAF := Color("#6d8f45")
const OCHRE_LIGHT := Color("#c68a2e")
const VIOLET_SHADE := Color("#5a5884")
const PLATE_PAPER := Color("#f3e7cb")
const INK := Color("#2b231d")

const MOSS := Color("#3e5d3a")
const DRY_GRASS := Color("#a99a5b")
const PACKED_EARTH := Color("#8f6e4e")
const GRAVEL := Color("#8c8577")
const SAND := Color("#d8c49a")
const ROCK_LIT := Color("#a39a88")
const ROCK_SHADE := Color("#625d6e")

const SHALLOWS := Color("#5f9e8f")
const DEEP := DEEP_TEAL
const FOAM := Color("#efe6cf")
const ZENITH := Color("#4f7aa3")
const SKY_MID := Color("#9db8c8")
const HORIZON := Color("#ecdcbc")
const CLOUD_LIT := Color("#f6ead2")
const CLOUD_SHADE := Color("#9d9ab3")

const CREAM_PLASTER := Color("#e9dcc0")
const LIMESTONE := Color("#d3c4a2")
const STAINED_TIMBER := Color("#5b3f2b")
const SAGE_ROOF := Color("#7f927a")
const BRASS := Color("#b0893f")
const ENAMEL := DEEP_TEAL
const SEA_TRIM := Color("#3d6b78")

const HAZARD := OCHRE_LIGHT
const ROAD_PAINT := Color("#e6d6b2")
const MADDER_RED := Color("#a8432f")
const AMBER := Color("#d9902e")

const KHAKI := Color("#b9a77a")
const MADDER := Color("#9e4a37")
const SLATE_BLUE := Color("#4f6a86")
const CHARCOAL := Color("#3a3936")
const ROSE := Color("#b67a6e")
const HEATHER := Color("#6a6590")

const UMBER := Color("#6b5139")
const OLIVE := Color("#6b6a42")
const SLATE := Color("#5a6068")
const HIDE_OCHRE := Color("#b38545")
const BELLY_CREAM := Color("#d9c9a4")

const FLOWER_MADDER := MADDER_RED
const FLOWER_OCHRE := Color("#d2a03c")
const FLOWER_HEATHER := Color("#7a6aa0")
const FLOWER_CREAM := Color("#efe2c4")
const FLOWER_ROSE := Color("#c27f7a")


## Keep the packed indices and the two uniform slots. The moving crowd
## and baked passengers share this texture. Only cloth needs the 0.6 cap.
static func dress_guests() -> void:
	var shirts: Array[Color] = [
		MADDER, SLATE_BLUE, OCHRE_LIGHT, JADE, CREAM_PLASTER, HEATHER, OCHRE_LIGHT,
		JADE, ROSE, CHARCOAL, SLATE_BLUE, KHAKI, KHAKI, MADDER,
	]
	var pants: Array[Color] = [SLATE_BLUE, KHAKI, CHARCOAL, HEATHER, CHARCOAL, JADE, MADDER, CREAM_PLASTER]
	assert(shirts.size() == Person.GUEST_SHIRTS and pants.size() == Person.PANTS.size())
	var texture := Person.palette()
	var image := texture.get_image()
	for y in 2:
		var row := shirts if y == 0 else pants
		for x in row.size():
			var color := row[x]
			color.s = minf(color.s, 0.6)
			image.set_pixel(x, y, color)
	texture.update(image)
