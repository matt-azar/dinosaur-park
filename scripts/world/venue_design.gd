class_name VenueDesign
extends RefCounted
## Guest buildings share limestone bases, stained oak frames and enamel signs.
## Theme keys are stored in saves. Names, colors and menus belong together.

const DEFAULT := "juniper"
const THEMES := {
	"juniper": {"name": "Brassclaw Grill", "menu": "CHARCOAL GRILL", "special": "Smoked brisket", "accent": Color("#873e32"), "light": Color("#e3b976"), "icon": Tex.SIGN_CLAW},
	"tidewater": {"name": "Tidewater Café", "menu": "COASTAL KITCHEN", "special": "Fish sandwiches", "accent": Color("#317579"), "light": Color("#f2dcb3"), "icon": Tex.SIGN_SUN},
	"orchard": {"name": "Orchard Kitchen", "menu": "FARM KITCHEN", "special": "Orchard pies", "accent": Color("#526d42"), "light": Color("#e9bf72"), "icon": Tex.SIGN_LEAF},
}
const STONE := Color("#bca681")
const PLASTER := Color("#e2d5b6")
const OAK := Color("#5a4132")
const ENAMEL := Color("#35564e")
const BRASS := Color("#ceaa67")
const SLATE := Color("#586565")

static func themed(t: String) -> bool:
	return t == "food_stand" or t == "restaurant"


## The model for a themed building: the type's own model for the first theme,
## `<type>_<theme>` for the others.
static func art_key(type: String, theme: String) -> String:
	var key := "%s_%s" % [type, theme]
	return key if ResourceLoader.exists("res://assets/environment/%s.res" % key) else type


static func resolve(key: String) -> String:
	return key if THEMES.has(key) else DEFAULT


static func box(m: MeshBuilder, p: Vector3, size: Vector3, col: Color, surface: int) -> void:
	m.mat = surface
	m.add_box(Building._at(p), size, col, MeshBuilder.NO_BOTTOM)


## Canvas cut to fit the elevation. The valance follows the same seams.
static func awning(m: MeshBuilder, p: Vector3, w: float, depth: float, a: Color, b: Color) -> void:
	var count := maxi(3, roundi(w / 0.34))
	var width := w / count
	var angle := 0.22
	for i in count:
		var col := a if i % 2 == 0 else b
		var x := -w * 0.5 + (i + 0.5) * width
		var xf := Transform3D(Basis(Vector3.RIGHT, angle), p + Vector3(x, -sin(angle) * depth * 0.5, depth * 0.5))
		m.mat = Tex.S_CANVAS
		m.add_box(xf, Vector3(width, 0.055, depth), col)
		box(m, p + Vector3(x, -sin(angle) * depth - 0.06, depth * 0.98), Vector3(width, 0.14, 0.04), col, Tex.S_CANVAS)


static func kitchen_detail(m: MeshBuilder, p: Vector3, key: String) -> void:
	match key:
		"juniper":
			box(m, p + Vector3.UP * 0.08, Vector3(0.78, 0.16, 0.46), OAK, Tex.S_METAL)
			for i in 8:
				box(m, p + Vector3(-0.32 + i * 0.09, 0.18, 0), Vector3(0.035, 0.035, 0.44), SLATE, Tex.S_METAL)
		"tidewater":
			for i in 3:
				var base := p + Vector3((i - 1) * 0.23, 0, 0)
				m.mat = Tex.S_METAL
				m.add_cylinder(Building._at(base), 0.08, 0.095, 0.26, 10, [PLASTER, BRASS, ENAMEL][i])
				box(m, base + Vector3(0, 0.28, 0.06), Vector3(0.13, 0.045, 0.15), SLATE, Tex.S_METAL)
		"orchard":
			box(m, p + Vector3.UP * 0.06, Vector3(0.83, 0.12, 0.39), OAK, Tex.S_WOOD)
			for i in 8:
				var fruit := p + Vector3((i % 4 - 1.5) * 0.17, 0.17, (i / 4 - 0.5) * 0.15)
				m.add_sphere(Building._at(fruit), Vector3(0.10, 0.09, 0.10), 7, 4, [Color("#aa4d30"), BRASS][i % 2])


## Lettering sits on a physical fascia. Hide it once it is too small to read.
static func lettering(parent: Node3D, words: String, p: Vector3, height: float, yaw := 0.0) -> Label3D:
	var label := Label3D.new()
	label.text = words
	label.font_size = 64
	label.pixel_size = height / 64.0
	label.outline_size = 0
	label.double_sided = false
	label.modulate = Color("#ffebc6")
	label.position = p
	label.rotation.y = yaw
	label.visibility_range_end = 65.0
	parent.add_child(label)
	return label
