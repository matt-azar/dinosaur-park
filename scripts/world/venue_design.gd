class_name VenueDesign
extends RefCounted
## Guest buildings share limestone bases, stained oak frames and enamel signs.
## Theme keys are stored in saves. Names, colours and menus belong together.

const DEFAULT := "juniper"
const THEMES := {
	"juniper": {"name": "Juniper Grill", "menu": "CHARCOAL GRILL", "special": "Smoked brisket", "accent": Color("#873e32"), "light": Color("#e3b976"), "icon": Tex.SIGN_CLAW},
	"tidewater": {"name": "Tidewater Café", "menu": "COASTAL KITCHEN", "special": "Fish sandwiches", "accent": Color("#317579"), "light": Color("#f2dcb3"), "icon": Tex.SIGN_SUN},
	"orchard": {"name": "Orchard Kitchen", "menu": "FARM KITCHEN", "special": "Orchard pies", "accent": Color("#526d42"), "light": Color("#e9bf72"), "icon": Tex.SIGN_LEAF},
}
const STONE := Color("#bca681")
const PLASTER := Color("#e2d5b6")
const OAK := Color("#5a4132")
const ENAMEL := Color("#35564e")
const BRASS := Color("#ceaa67")
const SLATE := Color("#586565")
const WAYFINDING := {"souvenir_shop": Tex.SIGN_GIFT, "shelter": Tex.SIGN_UMBRELLA,
	"tour_station": Tex.SIGN_JEEP, "fossil_lab": Tex.SIGN_BONE, "park_hq": Tex.SIGN_BADGE,
	"ranger_station": Tex.SIGN_BADGE, "restroom": Tex.SIGN_WC, "hatchery": Tex.SIGN_EGG,
	"herbivore_feeder": Tex.SIGN_LEAF, "carnivore_feeder": Tex.SIGN_CLAW, "drinks_stand": Tex.SIGN_DRINK}

static func themed(t: String) -> bool:
	return t == "food_stand" or t == "restaurant"


static func resolve(key: String) -> String:
	return key if THEMES.has(key) else DEFAULT


static func box(m: MeshBuilder, p: Vector3, size: Vector3, col: Color, surface: int) -> void:
	m.mat = surface
	m.add_box(Building._at(p), size, col, MeshBuilder.NO_BOTTOM)


static func marker(m: MeshBuilder, w: float, d: float, icon: int) -> void:
	var p := Vector3(-w * 0.43, 0, d * 0.45)
	box(m, p + Vector3.UP * 0.47, Vector3(0.16, 0.94, 0.14), OAK, Tex.S_WOOD)
	Building._sign(m, Building._at(p + Vector3.UP * 1.08), 0.46, 0.44, ENAMEL, icon, BRASS, true)
	box(m, p + Vector3(0.80, 1.08, 0), Vector3(1.2, 0.34, 0.08), ENAMEL, Tex.S_WOOD)
	box(m, p + Vector3(0.80, 0.89, 0), Vector3(1.22, 0.035, 0.09), BRASS, Tex.S_METAL)
	box(m, p + Vector3(1.32, 0.46, 0), Vector3(0.08, 0.92, 0.09), OAK, Tex.S_WOOD)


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


static func porthole(m: MeshBuilder, p: Vector3, radius: float) -> void:
	var xf := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), p)
	m.mat = Tex.S_METAL
	m.add_cylinder(xf, radius, radius, 0.095, 24, BRASS)
	m.mat = Tex.S_GLASS
	m.add_cylinder(xf * Building._at(Vector3.UP * 0.098), radius * 0.84, radius * 0.84, 0.012, 24, Building.GLASS)
	for i in 8:
		var a := i * TAU / 8
		var rivet := p + Vector3(cos(a) * radius * 0.92, sin(a) * radius * 0.92, 0.103)
		box(m, rivet, Vector3(0.033, 0.033, 0.019), OAK, Tex.S_METAL)


static func food(m: MeshBuilder, stand: bool, key: String, w: float, d: float) -> void:
	var palette: Dictionary = THEMES[key]
	var accent: Color = palette.accent
	var eave := 2.64 if stand else 3.15
	var bw := w - 0.42
	var depth := d - 1.05
	var z := -0.29
	var face := z + depth * 0.5
	box(m, Vector3(0, 0.12, 0), Vector3(w - 0.09, 0.24, d - 0.08), STONE, Tex.S_STONE)
	if stand:
		# A real opening in the front lets the cook and kitchen read from the path.
		box(m, Vector3(0, eave * 0.5, z - depth * 0.5), Vector3(bw, eave, 0.17), PLASTER, Tex.S_PLASTER)
		for side: float in [-1.0, 1.0]:
			box(m, Vector3(side * (bw * 0.5 - 0.08), eave * 0.5, z - 0.18), Vector3(0.16, eave, depth - 0.36), PLASTER, Tex.S_PLASTER)
			var wall := Building._wall(Vector3(side * bw * 0.5, 1.55, z - 0.2), Vector3.RIGHT * side)
			Building._win(m, wall, 0.88, 0.78, OAK)
			for offset: float in [-0.57, 0.57]:
				box(m, wall * Vector3(offset, 0, 0.055), Vector3(0.12, 0.82, 0.12), accent, Tex.S_WOOD)
		# Order rail and a framed enamel menu on the kitchen wall.
		Building._sign(m, Building._at(Vector3(-bw * 0.21, 1.68, z - depth * 0.5 + 0.13)), 0.62, 0.53, accent, palette.icon, BRASS)
		box(m, Vector3(0, 0.54, face), Vector3(bw, 1.08, 0.42), accent, Tex.S_WOOD)
		box(m, Vector3(0, 1.09, face + 0.06), Vector3(bw + 0.1, 0.10, 0.58), STONE, Tex.S_STONE)
		kitchen_detail(m, Vector3(bw * 0.3, 1.15, face), key)
		for i in 4:
			box(m, Vector3(-bw * 0.34 + i * bw * 0.23, 0.61, face + 0.22), Vector3(0.045, 0.70, 0.04), palette.light, Tex.S_WOOD)
	else:
		box(m, Vector3(0, eave * 0.5, z), Vector3(bw, eave, depth), PLASTER, Tex.S_PLASTER)
		Building._door_at(m, Building._at(Vector3(0, 0.18, face)), 1.05, 2.04, accent, OAK, true)
		for side: float in [-1.0, 1.0]:
			if key == "tidewater":
				porthole(m, Vector3(side * bw * 0.32, 1.44, face + 0.01), 0.64)
			else:
				Building._win(m, Building._at(Vector3(side * bw * 0.32, 1.41, face)), 1.32, 1.25, OAK, accent if key == "orchard" else Color.TRANSPARENT)
			Building._win(m, Building._wall(Vector3(side * bw * 0.5, 1.5, z), Vector3.RIGHT * side), 1.48, 1.30, OAK)
	for side: float in [-1.0, 1.0]:
		box(m, Vector3(side * (bw * 0.5 - 0.08), eave * 0.5, face + 0.04), Vector3(0.16, eave, 0.17), OAK, Tex.S_WOOD)
	if key == "tidewater":
		box(m, Vector3(0, eave + 0.04, z), Vector3(w - 0.03, 0.34, depth + 0.4), accent, Tex.S_METAL)
		for h: float in [0.0, 0.14]:
			box(m, Vector3(0, eave + h, z), Vector3(w, 0.045, depth + 0.44), palette.light, Tex.S_METAL)
	else:
		m.mat = Tex.S_SHINGLE if key == "juniper" else Tex.S_METAL
		m.add_roof(Building._at(Vector3(0, eave, z)), Vector3(w - 0.04, 0.78 if stand else 1.02, depth + 0.42), SLATE if key == "juniper" else accent)
		if key == "juniper":
			box(m, Vector3(bw * 0.28, eave + 0.45, z - depth * 0.25), Vector3(0.42, 1.52, 0.46), Color("#965945"), Tex.S_BRICK)
			box(m, Vector3(bw * 0.28, eave + 1.24, z - depth * 0.25), Vector3(0.53, 0.12, 0.57), STONE, Tex.S_STONE)
	awning(m, Vector3(0, eave - 0.36, face + 0.12), bw - 0.12, 0.64, accent, palette.light)
	box(m, Vector3(0, eave - 0.04, face + 0.17), Vector3(bw * 0.80, 0.45, 0.17), OAK, Tex.S_WOOD)

	if key == "orchard":
		# A produce trestle and green shutters read as a farm stand from the path.
		var x := -bw * 0.30 if not stand else -bw * 0.21
		var shelf := Vector3(x, 1.15, face) if stand else Vector3(x, 0.68, face + 0.39)
		if not stand:
			for dx: float in [-0.33, 0.33]:
				box(m, shelf + Vector3(dx, -0.25, 0), Vector3(0.08, 0.50, 0.30), OAK, Tex.S_WOOD)
		kitchen_detail(m, shelf, key)
	elif key == "tidewater":
		for h: float in [0.43, 0.54]:
			box(m, Vector3(0, h, face + (0.23 if stand else 0.04)), Vector3(bw, 0.046, 0.025), BRASS, Tex.S_METAL)
			for side: float in [-1.0, 1.0]:
				box(m, Vector3(side * bw * 0.5, h, z), Vector3(0.032, 0.046, depth), accent, Tex.S_METAL)


static func museum(m: MeshBuilder) -> void:
	box(m, Vector3(0, 0.17, 0), Vector3(5.9, 0.34, 5.84), STONE, Tex.S_STONE)
	box(m, Vector3(0, 1.75, -0.34), Vector3(5.46, 3.30, 4.31), PLASTER, Tex.S_STONE)
	box(m, Vector3(0, 3.39, -0.34), Vector3(5.67, 0.19, 4.50), BRASS, Tex.S_METAL)
	m.mat = Tex.S_SHINGLE
	m.add_roof(Building._at(Vector3(0, 3.47, -0.34)), Vector3(5.82, 0.93, 4.7), SLATE)
	Building._door_at(m, Building._at(Vector3(0, 0.25, 1.82)), 1.54, 2.30, OAK, BRASS, true)
	for side: float in [-1.0, 1.0]:
		for z: float in [-1.74, -0.34, 1.06]:
			Building._win(m, Building._wall(Vector3(side * 2.73, 1.94, z), Vector3.RIGHT * side), 0.90, 1.54, OAK)
		Building._win(m, Building._at(Vector3(side * 1.85, 1.65, 1.82)), 0.83, 1.40, OAK)
		for x: float in [0.98, 2.34]:
			var p := Vector3(side * x, 0, 2.52)
			box(m, p + Vector3.UP * 0.43, Vector3(0.36, 0.55, 0.35), STONE, Tex.S_STONE)
			box(m, p + Vector3.UP * 1.64, Vector3(0.18, 2.08, 0.18), OAK, Tex.S_WOOD)
	box(m, Vector3(0, 2.8, 2.24), Vector3(5.05, 0.43, 1.04), ENAMEL, Tex.S_WOOD)
	box(m, Vector3(0, 3.045, 2.24), Vector3(5.14, 0.075, 1.13), BRASS, Tex.S_METAL)
	# A bronze ammonite set into the gable, with a raised spiral and radial ribs.
	var center := Vector3(0, 3.66, 2.02)
	var previous := center
	for i in range(1, 34):
		var a := i * 0.31
		var rad := 0.024 + i * 0.0125
		var next := center + Vector3(cos(a), sin(a), 0) * rad
		m.add_beam(previous, next, 0.063, 0.06, BRASS)
		previous = next


static func resort(m: MeshBuilder) -> void:
	# The front court is open. Two gallery wings share a continuous sill line.
	box(m, Vector3(0, 0.16, 0), Vector3(15.7, 0.32, 11.7), STONE, Tex.S_STONE)
	box(m, Vector3(0, 3.15, -2.45), Vector3(14.8, 5.84, 5.48), PLASTER, Tex.S_PLASTER)
	m.mat = Tex.S_SHINGLE
	m.add_roof(Building._yaw(Vector3(0, 6.05, -2.45), PI * 0.5), Vector3(5.88, 1.35, 15.4), SLATE)
	for x: float in [-5.9, -4.0, -2.05, 0.0, 2.05, 4.0, 5.9]:
		Building._win(m, Building._wall(Vector3(x, 4.6, -5.19), Vector3.FORWARD), 1.32, 1.62, OAK)
		Building._win(m, Building._at(Vector3(x, 4.6, 0.29)), 1.32, 1.62, OAK)
	# A cantilevered balcony and a continuous cornice give the central lodge a horizontal silhouette.
	box(m, Vector3(0, 3.58, 0.60), Vector3(6.65, 0.17, 0.82), STONE, Tex.S_STONE)
	box(m, Vector3(0, 4.12, 0.98), Vector3(6.66, 0.08, 0.08), OAK, Tex.S_WOOD)
	for i in 23:
		box(m, Vector3(-3.21 + i * 0.292, 3.85, 0.98), Vector3(0.048, 0.52, 0.048), BRASS, Tex.S_METAL)
	for side: float in [-1.0, 1.0]:
		for z: float in [-3.82, -1.33]:
			var wall := Building._wall(Vector3(side * 7.4, 4.55, z), Vector3.RIGHT * side)
			Building._win(m, wall, 1.27, 1.46, OAK)
		box(m, Vector3(side * 3.28, 4.12, 0.65), Vector3(0.08, 0.08, 0.72), OAK, Tex.S_WOOD)
		var x := side * 5.63
		box(m, Vector3(x, 1.59, 1.95), Vector3(3.53, 2.67, 4.76), PLASTER, Tex.S_PLASTER)
		m.mat = Tex.S_SHINGLE
		m.add_roof(Building._at(Vector3(x, 2.91, 1.95)), Vector3(3.84, 0.92, 5.08), SLATE)
		Building._win(m, Building._at(Vector3(x, 1.70, 4.33)), 2.14, 1.43, OAK)
		for z: float in [0.46, 2.0, 3.54]:
			Building._win(m, Building._wall(Vector3(x - side * 1.765, 1.66, z), -side * Vector3.RIGHT), 0.98, 1.42, OAK)
			Building._glazing(m, Building._wall(Vector3(x + side * 1.765, 1.66, z), side * Vector3.RIGHT), 0.95, 1.32)
		for px: float in [1.62, 3.14]:
			box(m, Vector3(side * px, 1.58, 1.94), Vector3(0.20, 2.65, 0.20), OAK, Tex.S_WOOD)
		Building._planter(m, Vector3(side * 2.15, 0.28, 3.1), Vector3(1.35, 0.52, 0.65))
	Building._door_at(m, Building._at(Vector3(0, 0.30, 0.30)), 2.05, 2.48, OAK, BRASS, true)
	box(m, Vector3(0, 2.92, 1.2), Vector3(7.12, 0.48, 2.08), ENAMEL, Tex.S_WOOD)
	box(m, Vector3(0, 3.20, 1.20), Vector3(7.24, 0.10, 2.18), BRASS, Tex.S_METAL)
	for side: float in [-1.0, 1.0]:
		Building._lamp(m, Vector3(side * 1.45, 0.32, 4.8), 2.35)
	Building._parasol(m, Vector3(-5.64, 0.31, 5.06), ENAMEL, 0.83)
	Building._table(m, Vector3(-5.64, 0.31, 5.06))
	# Coping, water and a ladder on the east side of the terrace leave the entrance clear.
	var pool := Vector3(3.23, 0.36, 4.76)
	box(m, pool, Vector3(2.29, 0.12, 1.78), PLASTER, Tex.S_STONE)
	box(m, pool + Vector3.UP * 0.065, Vector3(2.06, 0.014, 1.55), Color("#48a5a6"), Tex.S_PLAIN)
	for x: float in [-0.27, 0.27]:
		m.mat = Tex.S_METAL
		var foot := pool + Vector3(x, 0.08, 0.72)
		m.add_bar(foot, foot + Vector3.UP * 0.36, 0.025, 0.025, BRASS)
		m.add_bar(foot + Vector3.UP * 0.36, foot + Vector3(0, 0.36, 0.19), 0.025, 0.025, BRASS)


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
