class_name Interior
extends Node3D
## The inside of a building, for the owner on foot (Player.enter).
##
## Nothing of this is on the map: a room is instantiated when the owner enters at
## the door (F beside the building in walk mode) and freed when he leaves, so
## interiors cost the park's frame rate nothing. The room stands far below
## the island (DEPTH), under its building; the camera's reach is cut short
## while inside (CameraRig), so nothing of the park is drawn, and
## main._update_sky supplies the ambient light (Game.indoors).
##
## Rooms come from a shared set (ROOMS: type -> room key): the same furniture
## kit in another arrangement and color, one mesh in the interior material
## plus the shared prop atlases. Each has at least one Employee, who is the
## same person every visit (`cast`: from the building's place, never the
## global RNG) and answers when spoken to (`talk`): a spoken line
## (Speech "desk_<key>") and a remark read from the park's state (`fact`).
## What the building sells is had from them (Player._use).
##
## Open counters have an employee who serves the owner from the path.
## E (drive) enters a food stand, where F orders at the counter. Only visitors currently using a room appear inside.
##
## Room space: floor at y = 0, center at the origin, the door in the +Z wall.

const DEPTH := -90.0
const WALL := 0.3          # how near a wall or a piece of furniture one can stand
const REACH := 2.6         # how far F reaches indoors

## Read once behind the loading screen, including pieces for buildings
## the owner can add later. Reserves only need the cabin.
const CABIN_ART: Array[String] = ["camp_cot", "camp_locker"]
const PARK_ART: Array[String] = [
	"banker_lamp", "chesterfield_sofa", "coffee_table", "filing_cabinet", "floor_globe",
	"fossil_skull", "framed_painting", "island_map", "office_bookcase", "office_computer",
	"owner_chair", "owner_desk", "potted_palm", "reception_desk", "supply_crate",
	"trophy_cabinet", "visitor_chair",
]

## Building type -> room key.
const ROOMS := {
	"entrance": "hall", "entrance_small": "hall",
	"restroom": "restroom", "first_aid": "clinic", "souvenir_shop": "shop",
	"food_stand": "food", "restaurant": "restaurant", "fossil_museum": "museum",
	"resort": "lobby",
	"fossil_lab": "lab", "hatchery": "hatchery", "rd_workshop": "rd",
	"ranger_station": "ranger", "ranger_station_small": "ranger", "cleaning_hut": "store", "bus_depot": "depot",
	"maintenance": "workshop", "maintenance_small": "workshop", "landscaping_shed": "shed",
	"guest_office": "office", "park_hq": "hq", "security_post": "guard",
	"staff_lodge": "lodge", "camp_cabin": "cabin",
}
## Stands served over an open counter: type -> key. `at`, `yaw`: where the
## server stands in the building's model.
const COUNTERS := {
	"food_stand": {"key": "food", "at": Vector3(0.0, 0.18, -0.1), "yaw": 0.0},
	"drinks_stand": {"key": "drinks", "at": Vector3(0.0, -0.26, 0.25), "yaw": 0.0},
}
## Room key -> who works there (`type`: a Person type, -1 = an adult in plain
## clothes with the room's shirt), the room's size (width, height, depth in
## meters) and its colors.
const ROLES := {
	"hall": {"role": "Ticket clerk", "type": -1, "shirt": 3, "size": Vector3(12, 3.8, 9), "wall": Color(0.9, 0.86, 0.74), "dado": Color(0.5, 0.36, 0.24), "floor": Color(0.74, 0.7, 0.62), "floor_mat": "tile"},
	"restroom": {"role": "Restroom attendant", "type": Person.TYPE_CLEANER, "size": Vector3(6, 2.8, 5), "wall": Color(0.86, 0.9, 0.9), "dado": Color(0.45, 0.66, 0.72), "floor": Color(0.7, 0.74, 0.76), "floor_mat": "tile"},
	"clinic": {"role": "Nurse", "type": -1, "shirt": 0, "size": Vector3(7, 2.9, 5.5), "wall": Color(0.92, 0.94, 0.92), "dado": Color(0.62, 0.8, 0.72), "floor": Color(0.78, 0.8, 0.78), "floor_mat": "tile"},
	"shop": {"role": "Shopkeeper", "type": -1, "shirt": 6, "size": Vector3(7, 3.0, 6), "wall": Color(0.93, 0.87, 0.74), "dado": Color(0.6, 0.34, 0.52), "floor": Color(0.6, 0.44, 0.3), "floor_mat": "wood"},
	"restaurant": {"role": "Waiter", "type": -1, "shirt": 1, "size": Vector3(10, 3.2, 8), "wall": Color(0.9, 0.82, 0.68), "dado": Color(0.5, 0.2, 0.18), "floor": Color(0.5, 0.36, 0.26), "floor_mat": "wood", "lights": "own"},
	"museum": {"role": "Museum guide", "type": -1, "shirt": 9, "size": Vector3(11, 5.2, 10), "wall": Color(0.88, 0.84, 0.74), "dado": Color(0.44, 0.4, 0.34), "floor": Color(0.72, 0.68, 0.6), "floor_mat": "tile"},
	"lobby": {"role": "Receptionist", "type": -1, "shirt": 4, "size": Vector3(24, 4.0, 14), "wall": Color(0.93, 0.87, 0.74), "dado": Color(0.34, 0.24, 0.17), "floor": Color(0.76, 0.7, 0.6), "floor_mat": "tile", "wall_mat": "plaster", "lights": "own"},
	"lab": {"role": "Lab technician", "type": -1, "shirt": 0, "size": Vector3(7.5, 3.0, 6), "wall": Color(0.9, 0.92, 0.93), "dado": Color(0.62, 0.68, 0.74), "floor": Color(0.66, 0.68, 0.7), "floor_mat": "tile"},
	"hatchery": {"role": "Hatchery keeper", "type": -1, "shirt": 0, "size": Vector3(7.5, 3.0, 6), "wall": Color(0.93, 0.91, 0.8), "dado": Color(0.72, 0.66, 0.42), "floor": Color(0.7, 0.68, 0.62), "floor_mat": "tile"},
	"rd": {"role": "Engineer", "type": Person.TYPE_MECHANIC, "size": Vector3(8.5, 3.2, 6), "wall": Color(0.84, 0.86, 0.86), "dado": Color(0.2, 0.42, 0.52), "floor": Color(0.56, 0.56, 0.54), "floor_mat": "concrete"},
	"ranger": {"role": "Duty ranger", "type": Person.TYPE_RANGER, "size": Vector3(6.5, 2.9, 6), "wall": Color(0.82, 0.76, 0.6), "dado": Color(0.3, 0.4, 0.28), "floor": Color(0.5, 0.38, 0.26), "floor_mat": "wood"},
	"store": {"role": "Cleaning supervisor", "type": Person.TYPE_CLEANER, "size": Vector3(5.5, 2.8, 5), "wall": Color(0.86, 0.88, 0.9), "dado": Color(0.35, 0.56, 0.78), "floor": Color(0.6, 0.6, 0.58), "floor_mat": "concrete"},
	"depot": {"role": "Dispatcher", "type": Person.TYPE_DRIVER, "size": Vector3(8, 3.0, 5.5), "wall": Color(0.86, 0.86, 0.82), "dado": Color(0.2, 0.4, 0.66), "floor": Color(0.55, 0.55, 0.53), "floor_mat": "concrete"},
	"workshop": {"role": "Workshop foreman", "type": Person.TYPE_MECHANIC, "size": Vector3(8.5, 3.4, 6.5), "wall": Color(0.8, 0.78, 0.72), "dado": Color(0.74, 0.48, 0.16), "floor": Color(0.5, 0.5, 0.48), "floor_mat": "concrete"},
	"shed": {"role": "Head landscaper", "type": -1, "shirt": 10, "size": Vector3(5.5, 2.8, 5), "wall": Color(0.62, 0.48, 0.32), "dado": Color(0.46, 0.34, 0.22), "floor": Color(0.52, 0.48, 0.42), "floor_mat": "concrete", "wall_mat": "wood"},
	"office": {"role": "Guest services clerk", "type": -1, "shirt": 2, "size": Vector3(7, 2.9, 6), "wall": Color(0.9, 0.88, 0.8), "dado": Color(0.25, 0.46, 0.66), "floor": Color(0.42, 0.48, 0.56), "floor_mat": "canvas"},
	"guard": {"role": "Duty guard", "type": Person.TYPE_GUARD, "size": Vector3(6, 2.9, 5.5), "wall": Color(0.88, 0.88, 0.84), "dado": Color(0.2, 0.28, 0.46), "floor": Color(0.52, 0.54, 0.56), "floor_mat": "concrete"},
	"lodge": {"role": "Lodge warden", "type": -1, "shirt": 8, "size": Vector3(8, 2.9, 6.5), "wall": Color(0.92, 0.87, 0.74), "dado": Color(0.42, 0.52, 0.42), "floor": Color(0.5, 0.38, 0.27), "floor_mat": "wood"},
	"hq": {"role": "Office secretary", "type": -1, "shirt": 5, "size": Vector3(14, 3.3, 8), "wall": Color(0.9, 0.86, 0.76), "dado": Color(0.36, 0.22, 0.14), "floor": Color(0.5, 0.36, 0.26), "floor_mat": "wood"},
	"food": {"role": "Cook", "type": -1, "shirt": 7, "size": Vector3(6.4, 2.9, 5.8), "wall": VenueDesign.PLASTER, "dado": VenueDesign.OAK, "floor": VenueDesign.STONE, "floor_mat": "tile"},
	"drinks": {"role": "Drinks seller", "type": -1, "shirt": 11},
	"cabin": {"role": "", "type": -1, "size": Vector3(4.6, 2.6, 4.2), "wall": Color(0.5, 0.36, 0.24), "dado": Color(0.4, 0.28, 0.18), "floor": Color(0.5, 0.38, 0.27), "floor_mat": "wood", "wall_mat": "wood", "lights": "own"},
}
## Rooms where nobody works (Matt, 2026-12-10: restrooms need no attendant).
const UNSTAFFED: Array[String] = ["restroom", "cabin"]
const MATS := {"tile": Tex.S_TILE, "wood": Tex.S_WOOD, "stone": Tex.S_STONE, "concrete": Tex.S_CONCRETE, "canvas": Tex.S_CANVAS, "plaster": Tex.S_PLASTER}

const WOOD := Building.WOOD
const WOOD_DARK := Building.WOOD_DARK
const WHITE := Building.WHITE
const STEEL := Building.STEEL
const TRIM := Building.TRIM
const PAPER := Color(0.93, 0.92, 0.86)
## The headquarters (room space): the partition between the front office and
## the owner's, where its doorway is, and the middle of the owner's desk.
const OFFICE_WALL := 1.6
const OFFICE_DOOR := 2.6
const OFFICE_DESK := Vector3(4.4, 0, -0.7)
const BONE := Color(0.87, 0.82, 0.68)

var building: Building
var _theme := ""
## Packed layouts keep only fixed data and drawing nodes. No building,
## staff, guests or other references into a park survive a visit.
@export_storage var _posts: Array[Dictionary] = []
@export_storage var key := ""
@export_storage var half := Vector2.ONE       # half the room's width and depth
@export_storage var height := 3.0
var staff: Array[Employee] = []
## Things to use: {"at": Vector3 (room space), "prompt": String, "do": String}.
@export_storage var uses: Array[Dictionary] = []
@export_storage var _blocks: Array[Rect2] = []
var _mb: MeshBuilder
var _shade: MeshBuilder
var _furnishings: Dictionary[String, Array] = {}
@export_storage var places: Array[Dictionary] = []
var _guests: InteriorGuests
## Where hotel guests take the lift to their rooms (INF: no lift here).
@export_storage var lift := Vector3.INF
var cot := Vector3.INF       # the cabin's cot: where he lies (room space) and which way
var cot_yaw := 0.0


# --- Who works where ---------------------------------------------------------

static func room_key(b: Building) -> String:
	return String(ROOMS.get(b.type, ""))


## Whether the owner can walk into `b`.
static func has_room(b: Building) -> bool:
	return ROOMS.has(b.type)


## The key of the room or counter of `b` ("" if it has no staff of its own).
static func staff_key(b: Building) -> String:
	if COUNTERS.has(b.type):
		return String(COUNTERS[b.type]["key"])
	return room_key(b)


## The person who works in `b` (`slot` 0 is the one at the counter or desk):
## decided by the building's type and place, so it is the same every visit
## and after loading. `type` -1 leaves the body to the cast.
static func cast(b: Building, slot := 0, type := -2) -> NpcProfile:
	var k := staff_key(b)
	var info: Dictionary = ROLES.get(k, {})
	var rng := RandomNumberGenerator.new()
	var at := b.cast_cell()   # where it was first built: a move changes nobody
	rng.seed = hash("%s %d %d %d" % [b.type, at.x, at.y, slot])
	if type == -2:
		type = int(info.get("type", -1))
	# The one at the counter or desk may be a character with a story (StaffStory):
	# the name, sex and age are theirs, the rest is cast as for anyone.
	var who: Dictionary = StaffStory.of(b) if slot == 0 else {}
	if not who.is_empty():
		var sex := String(who.get("sex", "m"))
		if String(who.get("age", "")) == "senior":
			type = Person.types_for("Senior", sex)[0]
		elif type < 0 or String(Person.TYPES[type]["build"]) != sex:
			type = Person.TYPE_POLO if sex == "m" else [6, 7][rng.randi() % 2]
	if type < 0:
		# Plain clothes: the types without a rucksack, a camera or a sun hat.
		type = [Person.TYPE_POLO, 6, Person.TYPE_POLO, 7][rng.randi() % 4]
	var p := NpcProfile.new(type, null, true)
	var tone := rng.randi() % Person.SKINS.size()
	var hair := rng.randi() % Person.HAIRS.size()
	p.look = Vector4i(int(info.get("shirt", 0)) if slot == 0 else rng.randi() % Person.GUEST_SHIRTS, rng.randi() % Person.PANTS.size(), tone, hair)
	if String(who.get("age", "")) == "senior":
		p.look.w = Person.HAIR_GRAY + rng.randi() % (Person.HAIRS.size() - Person.HAIR_GRAY)
	var names: Array = NpcProfile.MEN if p.male else NpcProfile.WOMEN
	p.first_name = names[rng.randi() % names.size()]
	if not who.is_empty():
		p.first_name = String(who["name"])
	p.speaker = rng.randi()
	p.height = 1.0 + rng.randf_range(-0.05, 0.05)
	p.frame = rng.randf_range(0.95, 1.05)
	return p


static func role(b: Building) -> String:
	return String((ROLES.get(staff_key(b), {}) as Dictionary).get("role", ""))


## "Linda, the shopkeeper": whoever serves at `b`.
static func staff_name(b: Building) -> String:
	return "%s, the %s" % [cast(b).first_name, role(b).to_lower()]


## A remark about how things stand, read from the park (never spoken: there
## is no clip for a figure). "" when there is nothing to say.
static func fact(b: Building) -> String:
	var res: Research = Game.research
	var st: Staff = Game.staff
	match staff_key(b):
		"hall":
			return "%d guests in the park just now, at $%d a ticket." % [Game.visitors.size(), Game.entrance_fee] if Advisor.park_open() else "Not a guest yet. We open when you say so."
		"shop", "restaurant", "food", "drinks", "museum":
			if b.broken:
				return "We're closed until the mechanics have been."
			if b.data.has("items"):
				return "%d sold so far, $%d taken." % [b.customers, b.revenue] if b.customers > 0 else "Nobody has bought anything yet today."
			return "%d served so far, $%d taken at $%d." % [b.customers, b.revenue, b.price] if b.customers > 0 else "Nobody has been in yet today."
		"lobby":
			return "%d of %d rooms are free tonight, at $%d a night." % [b.vacancies(), b.rooms(), b.price]
		"clinic":
			var med: Medical = Game.medical
			if med == null:
				return ""
			return "%d treated so far, and %d on our hands right now." % [med.treated, med.cases.size()] if med.treated + med.cases.size() > 0 else "A quiet day so far. Nobody has needed us."
		"lab":
			if res == null:
				return ""
			var waiting := res.fossils_waiting()
			return "%d fossil%s on the bench waiting to be decoded." % [waiting, "" if waiting == 1 else "s"] if waiting > 0 else "The bench is clear. Send out a dig team and we'll have work."
		"hatchery":
			if res == null:
				return ""
			if not res.eggs.is_empty():
				var names: PackedStringArray = []
				for e: Dictionary in res.eggs:
					names.append(String(Game.SPECIES[e["species"]]["name"]))
				return "In the incubators: %s." % ", ".join(names)
			return "%d hatchling%s ready for release." % [res.hatchlings.size(), "" if res.hatchlings.size() == 1 else "s"] if not res.hatchlings.is_empty() else "The incubators are empty just now."
		"rd":
			if res == null:
				return ""
			var running: PackedStringArray = []
			for p: Dictionary in res.projects():
				running.append("%s (%d%%)" % [String(Game.TECH[p["id"]]["name"]), roundi(100.0 * (1.0 - float(p["left"]) / maxf(0.01, float(p["total"]))))])
			return "On the boards: %s." % ", ".join(running) if not running.is_empty() else "Nothing on the boards. Pick a project in Engineering."
		"ranger":
			var loose := 0
			var sick := 0
			for d in Game.dinosaurs:
				if d.dead:
					continue
				if d.loose:
					loose += 1
				if d.sick:
					sick += 1
			if loose > 0:
				return "%d animal%s loose! The jeeps are out." % [loose, "" if loose == 1 else "s"]
			return "%d animal%s in the park, none loose, %d sick." % [Game.dinosaurs.size(), "" if Game.dinosaurs.size() == 1 else "s", sick] if not Game.dinosaurs.is_empty() else "No animals to watch yet."
		"store":
			return "%d cleaners on the paths. %s" % [st.cleaners.size(), "We can't keep up with this many guests." if st.litter_pressure > 0.0 else "We're keeping up."] if st != null else ""
		"depot":
			var line: BusLines.Line = st.bus.line_of_depot(b) if st != null else null
			if line == null:
				return "No line yet: the bus needs two stops to run between."
			return "Line %d calls at %d stops, %s." % [line.number, line.stops.size(), BusLines.every(line)]
		"workshop":
			var down := 0
			for o in Game.buildings:
				if o.broken:
					down += 1
			if down + Game.map.broken.size() == 0:
				return "Nothing is waiting for repair."
			return "%d fence section%s down and %d building%s out of order." % [Game.map.broken.size(), "" if Game.map.broken.size() == 1 else "s", down, "" if down == 1 else "s"]
		"shed":
			if st == null:
				return ""
			var long := roundi(100.0 * st.grounds.untidy_share(Game.map))
			return "About %d%% of the grass by the paths wants cutting." % long if long > 0 else "The grass is all in hand."
		"office":
			return "The guests give the park %.1f stars." % Game.rating if Advisor.park_open() else "No guests to ask yet."
		"guard":
			if st == null:
				return ""
			var out := 0
			for d in Game.dinosaurs:
				if d.loose and not d.dead:
					out += 1
			if out > 0:
				return "%d animal%s loose! Every guard is out with the guests." % [out, "" if out == 1 else "s"]
			return "%d guard%s on the paths and nothing loose." % [st.guards.size(), "" if st.guards.size() == 1 else "s"]
		"lodge":
			if st == null:
				return ""
			var h := st.housing
			if int(h["hotel"]) > 0:
				return "%d of %d beds taken here, and %d of the staff are up at the hotel." % [b.residents, b.beds(), int(h["hotel"])]
			return "%d of %d beds taken here." % [b.residents, b.beds()]
		"hq":
			var n := Game.manager.items.size() if Game.manager != null else 0
			return "%s has %d thing%s on his list for you." % [Manager.NAME, n, "" if n == 1 else "s"]
		"restroom":
			return ""
	return ""


# --- Building the room -------------------------------------------------------

## Only expensive layouts independent of park state. The lab, hatchery,
## depot and HQ need the current fossils, eggs, bus line and journal.
const FIXED_ROOMS := ["hall", "shop", "museum", "store", "lobby", "restaurant"]


static func prepare_layout(kind: String, theme: String) -> PackedScene:
	assert(kind in FIXED_ROOMS)
	var room := Interior.new()
	room.key = kind
	room._theme = theme
	room._build()
	for child in room.get_children():
		child.owner = room
	var layout := PackedScene.new()
	var result := layout.pack(room)
	room.free()
	assert(result == OK)
	return layout


## The room of `b`, placed under it; the caller adds it to the scene.
static func open(b: Building) -> Interior:
	var kind := room_key(b)
	var theme := b.food_theme if VenueDesign.themed(b.type) else ""
	var layout: PackedScene = Loading.room_layouts.get([kind, theme])
	var room := layout.instantiate() as Interior if layout != null else Interior.new()
	room.building = b
	if layout == null:
		room.key = kind
		room._theme = theme
		room._build()
	room._occupy()
	var c := b.center()
	room.position = Vector3(c.x, DEPTH, c.z)
	return room


## Where the owner stands on coming in (world space) : just inside the door.
func entry() -> Vector3:
	return position + Vector3(0, 0, half.y - 1.7)


func _build() -> void:
	var info: Dictionary = ROLES[key].duplicate()
	if not _theme.is_empty():
		var palette: Dictionary = VenueDesign.THEMES[_theme]
		info["dado"] = palette.accent
		info["floor_mat"] = "tile" if _theme == "tidewater" else "wood"
	var size: Vector3 = info["size"]
	half = Vector2(size.x, size.z) * 0.5
	height = size.y
	_mb = MeshBuilder.new()
	_shade = MeshBuilder.new()
	_shell(info)
	call("_room_" + key)
	_place_furnishings()
	var mi := MeshInstance3D.new()
	mi.mesh = _mb.commit()
	if not _mb.verts.is_empty():
		mi.mesh.surface_set_material(0, Looks.interior())
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_mb = null
	for post: Dictionary in _posts:
		_contact(post.at, Vector2(0.42, 0.28))
	var shadows := MeshInstance3D.new()
	shadows.mesh = _shade.commit()
	shadows.material_override = Looks.soft()
	shadows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shadows)
	_shade = null


func _occupy() -> void:
	uses.push_front({"at": Vector3(0, 0, half.y - 0.3), "prompt": "leave the %s" % building.display_name(), "do": "leave", "reach": 1.1})
	for slot in _posts.size():
		var post: Dictionary = _posts[slot]
		var person := cast(building, slot)
		var title: String = post.title if person.male else post.female_title
		var e := Employee.new()
		e.setup(building, key, title, person, post.at, post.yaw)
		e.key = post.service
		add_child(e)
		staff.append(e)
	if building.data.has("serves") or key == "clinic":
		_guests = InteriorGuests.new()
		_guests.setup(self)
		add_child(_guests)


## Floor, walls with a dado, ceiling with lights, the door and its mat.
func _shell(info: Dictionary) -> void:
	var mb := _mb
	var hw := half.x
	var hd := half.y
	var h := height
	var wall: Color = info["wall"]
	var clean := key in ["clinic", "restroom", "lab", "hatchery"]
	if info.get("wall_mat") != "wood":
		wall = wall.lerp(Palette.CREAM_PLASTER, 0.22 if clean else 0.55)
	var dado: Color = info["dado"]
	if _theme.is_empty():
		dado = dado.lerp(Palette.DEEP_TEAL if clean or dado.b > dado.r else Palette.STAINED_TIMBER, 0.42)
	mb.mat = MATS[info["floor_mat"]]
	mb.quad(Vector3(-hw, 0, -hd), Vector3(hw, 0, -hd), Vector3(hw, 0, hd), Vector3(-hw, 0, hd), info["floor"], Vector3.UP)
	var wall_mat: int = MATS[info.get("wall_mat", "plaster")]
	var corners: Array[Vector3] = [Vector3(-hw, 0, -hd), Vector3(hw, 0, -hd), Vector3(hw, 0, hd), Vector3(-hw, 0, hd)]
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		var inward := -((a + b) * 0.5).normalized()
		var up := Vector3.UP
		mb.mat = Tex.S_TILE if clean else Tex.S_WOOD
		mb.quad(a, b, b + up * 0.95, a + up * 0.95, dado, inward)
		mb.mat = wall_mat
		mb.quad(a + up * 0.95, b + up * 0.95, b + up * h, a + up * h, wall, inward)
		# Stiles, a brass picture rail and the shadow line under the cornice.
		mb.mat = Tex.S_WOOD
		mb.mat = Tex.S_PLAIN
		var mid := (a + b) * 0.5 + inward * 0.02
		var along := (b - a).length()
		var xf := Building._wall(mid, inward)
		var bays := ceili(along / 1.25)
		for j in bays:
			var x := along * (float(j) / bays - 0.5)
			_lbox(xf, Vector3(x, 0.52, -0.006), Vector3(0.052, 0.83, 0.026), dado.darkened(0.16), MeshBuilder.NO_BACK)
		_lbox(xf, Vector3(0, 1.014, 0), Vector3(along, 0.018, 0.046), Palette.BRASS, MeshBuilder.NO_BACK)
		_lbox(xf, Vector3(0, h - 0.12, 0), Vector3(along, 0.15, 0.075), WOOD_DARK, MeshBuilder.NO_BACK)
		_lbox(xf, Vector3(0, h - 0.07, 0.04), Vector3(along, 0.085, 0.09), WOOD, MeshBuilder.NO_BACK)
		mb.add_box(xf * Building._at(Vector3(0, 0.97, 0)), Vector3(along, 0.07, 0.04), dado.darkened(0.25), MeshBuilder.NO_BACK)
		mb.add_box(xf * Building._at(Vector3(0, 0.06, 0)), Vector3(along, 0.12, 0.03), dado.darkened(0.35), MeshBuilder.NO_BACK | MeshBuilder.NO_BOTTOM)
	mb.mat = Tex.S_PLASTER
	mb.quad(Vector3(-hw, h, -hd), Vector3(hw, h, -hd), Vector3(hw, h, hd), Vector3(-hw, h, hd), Color(0.93, 0.92, 0.88), Vector3.DOWN)
	# Keep the hanging fixtures in the dining rooms and cabin.
	var nx := maxi(1, roundi(hw / 1.9))
	var nz := maxi(1, roundi(hd / 1.9))
	if info.get("lights", "panel") == "panel":
		mb.mat = Tex.S_WOOD
		for ix in range(1, nx):
			_box(Vector3(hw * (2.0 * ix / nx - 1.0), h - 0.065, 0), Vector3(0.13, 0.13, hd * 2), WOOD, MeshBuilder.NO_TOP)
		for ix in nx:
			for iz in nz:
				var p := Vector3((ix + 0.5) / nx * 2.0 * hw - hw, h, (iz + 0.5) / nz * 2.0 * hd - hd)
				if clean or h < 3.0:
					mb.mat = Tex.S_METAL
					mb.add_cylinder(Building._at(p - Vector3.UP * 0.08), 0.3, 0.34, 0.08, 16, Palette.ENAMEL)
					mb.add_cylinder(Building._at(p - Vector3.UP * 0.1), 0.29, 0.3, 0.02, 16, Palette.BRASS)
					mb.mat = Tex.S_PLAIN
					mb.add_sphere(Building._at(p - Vector3.UP * 0.09), Vector3(0.26, 0.105, 0.26), 16, 6, Palette.CLOUD_LIT)
				else:
					_pendant(p - Vector3.UP * minf(h - 2.4, 1.2), Palette.ENAMEL)
	# One pool per wing, offset toward the visitor so faces catch the key.
	var wings := 2 if key in ["hq", "lobby"] else 1
	for i in wings:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(hw * (0.5 if i else -0.5) if wings == 2 else -hw * 0.19, minf(h - 0.45, 3.4), hd * 0.31)
		lamp.light_color = Palette.FOAM if clean else Palette.PLATE_PAPER
		lamp.light_energy = 0.85 if key != "cabin" else 0.52
		lamp.omni_range = hd + 2.1
		lamp.omni_attenuation = 0.65
		add_child(lamp)
	# The way out: a half-glazed door in the front wall, with daylight in its pane.
	var door := Building._wall(Vector3(0, 0, hd), Vector3.FORWARD)
	Building._door_at(mb, door, 1.1, 2.15, dado.darkened(0.2), TRIM, false)
	mb.mat = Tex.S_PLAIN
	mb.add_box(door * Building._at(Vector3(0, 1.5, 0.085)), Vector3(0.7, 0.8, 0.02), Color(1.25, 1.35, 1.5), MeshBuilder.NO_BACK)
	mb.add_box(door * Building._at(Vector3(0, 2.42, 0.05)), Vector3(0.62, 0.2, 0.04), Color(0.16, 0.42, 0.24), MeshBuilder.NO_BACK)
	mb.mat = Tex.S_CANVAS
	mb.add_box(Building._at(Vector3(0, 0.012, hd - 0.55)), Vector3(1.3, 0.024, 0.8), Color(0.3, 0.26, 0.2), MeshBuilder.NO_BOTTOM)


# --- The furniture kit -------------------------------------------------------
# Positions are on the floor unless said otherwise; yaw in quarter turns of
# PI / 2 for anything that blocks the way.

func _block(p: Vector3, size: Vector2, yaw := 0.0) -> void:
	var s := Vector2(size.y, size.x) if absf(sin(yaw)) > 0.5 else size
	if p.y < 0.1:
		_contact(p, s)
	_blocks.append(Rect2(Vector2(p.x, p.z) - s * 0.5, s).grow(WALL - 0.08))


## One translucent surface for the whole room. Feather the footprint out
## past the feet, just above the thickest carpet on every preset.
func _contact(p: Vector3, size: Vector2) -> void:
	var center := Vector3(p.x, 0.026, p.z)
	var ink := Color(Palette.DEEP_TEAL.lerp(Palette.VIOLET_SHADE, 0.4).darkened(0.55), 0.52)
	var inner := Vector3(size.x, 0, size.y) * 0.42
	var outer := inner + Vector3(0.24, 0, 0.24)
	const CORNERS := [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]
	for i in 4:
		var a: Vector3 = CORNERS[i]
		var b: Vector3 = CORNERS[(i + 1) % 4]
		_shade.tri(center, center + inner * a, center + inner * b, ink)
		var first := _shade.colors.size()
		_shade.quad(center + inner * a, center + inner * b, center + outer * b, center + outer * a, ink)
		# The two triangles are ABC and ACD. Fade C and D.
		for j in [2, 4, 5]:
			_shade.colors[first + j] = Color(ink, 0.0)


func _box(p: Vector3, size: Vector3, col: Color, skip := 0) -> void:
	_mb.add_box(Building._at(p), size, col, skip)


func _lbox(xf: Transform3D, p: Vector3, size: Vector3, col: Color, skip := 0) -> void:
	_mb.add_box(xf * Building._at(p), size, col, skip)


## A daylight window high on a wall (`out`: the way the wall faces, into the room).
func _window(p: Vector3, into: Vector3, w := 1.4, h := 1.0) -> void:
	var xf := Building._wall(p + into * 0.01, into)
	_mb.mat = Tex.S_PLAIN
	_lbox(xf, Vector3(0, 0, 0.02), Vector3(w + 0.16, h + 0.16, 0.05), TRIM, MeshBuilder.NO_BACK)
	_lbox(xf, Vector3(0, 0, 0.05), Vector3(w, h, 0.02), Color(1.2, 1.32, 1.5), MeshBuilder.NO_BACK)
	_lbox(xf, Vector3(0, 0, 0.065), Vector3(0.05, h, 0.02), TRIM, MeshBuilder.NO_BACK)
	_lbox(xf, Vector3(0, 0, 0.065), Vector3(w, 0.05, 0.02), TRIM, MeshBuilder.NO_BACK)
	_lbox(xf, Vector3(0, -h * 0.5 - 0.1, 0.08), Vector3(w + 0.26, 0.06, 0.16), TRIM.darkened(0.1), MeshBuilder.NO_BACK)


## A serving counter `length` long, its customers' side toward local +Z.
func _counter(p: Vector3, yaw: float, length: float, body: Color, top := Color(0.8, 0.78, 0.72), depth := 0.65) -> void:
	var xf := Building._yaw(p, yaw)
	_mb.mat = Tex.S_WOOD
	_lbox(xf, Vector3(0, 0.5, 0), Vector3(length, 1.0, depth), body.lerp(Palette.STAINED_TIMBER, 0.28), MeshBuilder.NO_BOTTOM | MeshBuilder.NO_TOP)
	# Recessed panels with brass inlay, a deeper toe kick and a bullnose.
	var bays := maxi(2, roundi(length / 0.84))
	var w := length / bays
	var front := depth * 0.5
	var paint := body.lerp(Palette.DEEP_TEAL, 0.35)
	for i in bays:
		var x := (i + 0.5) * w - length * 0.5
		_mb.mat = Tex.S_WOOD
		_lbox(xf, Vector3(x, 0.55, front + 0.009), Vector3(w - 0.045, 0.73, 0.018), WOOD_DARK, MeshBuilder.NO_BACK)
		_mb.mat = Tex.S_PLAIN
		_lbox(xf, Vector3(x, 0.55, front + 0.021), Vector3(w - 0.095, 0.68, 0.01), Palette.BRASS, MeshBuilder.NO_BACK)
		_lbox(xf, Vector3(x, 0.55, front + 0.03), Vector3(w - 0.125, 0.65, 0.018), paint, MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_METAL
	_lbox(xf, Vector3(0, 0.976, front + 0.025), Vector3(length + 0.04, 0.036, 0.07), Palette.BRASS, MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_STONE
	_lbox(xf, Vector3(0, 1.03, 0.03), Vector3(length + 0.1, 0.06, depth + 0.12), top)
	_lbox(xf, Vector3(0, 0.08, depth * 0.5 + 0.005), Vector3(length, 0.16, 0.02), WOOD_DARK, MeshBuilder.NO_BACK)
	_block(p, Vector2(length, depth), yaw)


## A cash register on a counter top at `p`.
func _till(p: Vector3, yaw: float) -> void:
	var xf := Building._yaw(p, yaw)
	_mb.mat = Tex.S_METAL
	_lbox(xf, Vector3(0, 0.1, 0), Vector3(0.36, 0.2, 0.34), Color(0.3, 0.32, 0.34), MeshBuilder.NO_BOTTOM)
	_lbox(xf, Vector3(0, 0.27, -0.1), Vector3(0.3, 0.16, 0.1), Color(0.22, 0.24, 0.26))
	_mb.mat = Tex.S_PLAIN
	_lbox(xf, Vector3(0, 0.28, -0.045), Vector3(0.22, 0.08, 0.01), Palette.SHALLOWS)
	_lbox(xf, Vector3(0, 0.1, 0.172), Vector3(0.32, 0.14, 0.012), Palette.CHARCOAL)
	_lbox(xf, Vector3(0, 0.14, 0.18), Vector3(0.15, 0.012, 0.012), Palette.BRASS)
	for i in 15:
		_lbox(xf, Vector3((i % 5 - 2) * 0.042, 0.209, 0.012 + (i / 5) * 0.043), Vector3(0.034, 0.018, 0.032), Palette.CREAM_PLASTER if i % 5 != 4 else Palette.JADE)
	_lbox(xf, Vector3(-0.14, 0.224, 0.02), Vector3(0.053, 0.052, 0.006), PAPER)


## An office desk (1.5 x 0.75 m) with whoever sits at it on the local -Z side.
func _desk(p: Vector3, yaw: float, computer: bool) -> void:
	var xf := Building._yaw(p, yaw)
	_art("owner_desk", p, yaw, Vector3(1.5, 0.77, 0.75))
	_art("banker_lamp", xf * Vector3(-0.51, 0.77, 0.1), yaw + PI)
	if computer:
		_art("office_computer", xf * Vector3(0.3, 0.77, 0), yaw + PI, Vector3(0.51, 0.42, 0.54))
	else:
		_journal(xf * Vector3(-0.08, 0.77, -0.14))
	_block(p, Vector2(1.5, 0.75), yaw)


func _chair(p: Vector3, yaw: float) -> void:
	_art("visitor_chair", p, yaw, Vector3(0.52, 0.96, 0.54))
	_contact(p, Vector2(0.43, 0.43))


## Shelves against a wall, open toward local +Z, stocked with `goods`.
func _shelf(p: Vector3, yaw: float, w: float, h: float, goods: Array, col := WOOD, depth := 0.4) -> void:
	if key == "lodge" or (key == "lobby" and p.x < -5.0):
		_art("office_bookcase", p, yaw, Vector3(w, h, depth))
		_block(p, Vector2(w, depth), yaw)
		return
	var xf := Building._yaw(p, yaw)
	_mb.mat = Tex.S_WOOD
	_lbox(xf, Vector3(0, h * 0.5, -depth * 0.5 + 0.02), Vector3(w, h, 0.04), col.darkened(0.15), MeshBuilder.NO_BACK | MeshBuilder.NO_BOTTOM)
	for s: float in [-1.0, 1.0]:
		_lbox(xf, Vector3(s * (w * 0.5 - 0.02), h * 0.5, 0), Vector3(0.04, h, depth), col, MeshBuilder.NO_BOTTOM)
	var rows := maxi(2, floori(h / 0.45))
	var seed_n := absi(roundi(p.x * 7.0 + p.z * 13.0 + h * 3.0))
	for r in rows + 1:
		var y := 0.08 + r * (h - 0.1) / rows
		_mb.mat = Tex.S_WOOD
		_lbox(xf, Vector3(0, y, 0), Vector3(w - 0.08, 0.035, depth), col)
		_lbox(xf, Vector3(0, y, depth * 0.5), Vector3(w, 0.025, 0.018), Palette.BRASS if col != STEEL else Palette.SEA_TRIM, MeshBuilder.NO_BACK)
		if r == rows or goods.is_empty():
			continue
		_mb.mat = Tex.S_PLAIN
		var n := maxi(1, floori((w - 0.2) / 0.3))
		for i in n:
			var k := (seed_n + r * 5 + i * 3) % 7
			if k == 6:
				continue
			var gw := 0.16 + 0.02 * (k % 3)
			var gh := minf((h - 0.1) / rows - 0.08, 0.16 + 0.05 * ((k + r) % 4))
			var g: Color = goods[(seed_n + i + r * 2) % goods.size()]
			g = g.lerp(Palette.GRAVEL, 0.28)
			var at := Vector3((i + 0.5) / n * (w - 0.2) - (w - 0.2) * 0.5, y + 0.018, 0.02)
			var item := xf * Building._at(at)
			if key in ["restaurant", "lobby", "store"] or (key in ["shop", "guard"] and k % 2 == 0):
				_bottle(item, gh * 1.18, g)
			else:
				_mb.mat = Tex.S_PLAIN
				_lbox(item, Vector3.UP * gh * 0.5, Vector3(gw, gh, depth * 0.6), g, MeshBuilder.NO_BOTTOM)
				_lbox(item, Vector3(0, gh * 0.75, depth * 0.3), Vector3(gw * 0.74, 0.046, 0.005), PAPER, MeshBuilder.NO_BACK)
				_lbox(item, Vector3(0, gh * 0.22, depth * 0.3), Vector3(gw, 0.023, 0.005), g.darkened(0.42), MeshBuilder.NO_BACK)
	_block(p, Vector2(w, depth), yaw)


## Glazed stoneware with a paper band and a rolled lip.
func _bottle(xf: Transform3D, h: float, c: Color) -> void:
	_mb.mat = Tex.S_PLAIN
	var r := minf(0.078, h * 0.27)
	_mb.add_cylinder(xf, r, r, h * 0.61, 8, c, false)
	_mb.add_cylinder(xf * Building._at(Vector3.UP * h * 0.16), r + 0.002, r + 0.002, h * 0.31, 8, Palette.CREAM_PLASTER, false)
	_mb.add_cylinder(xf * Building._at(Vector3.UP * h * 0.61), r, r * 0.45, h * 0.15, 8, c.lightened(0.08), false)
	_mb.add_cylinder(xf * Building._at(Vector3.UP * h * 0.76), r * 0.45, r * 0.45, h * 0.18, 8, c, false)
	_mb.add_cylinder(xf * Building._at(Vector3.UP * h * 0.94), r * 0.55, r * 0.55, h * 0.06, 8, Palette.BRASS)


## A cupboard, locker or filing cabinet with `doors` fronts, facing local +Z.
func _cabinet(p: Vector3, yaw: float, w: float, h: float, col: Color, doors := 2, depth := 0.5) -> void:
	if key == "office":
		_art("filing_cabinet", p, yaw, Vector3(w, h, depth))
		_block(p, Vector2(w, depth), yaw)
		return
	var xf := Building._yaw(p, yaw)
	_mb.mat = Tex.S_METAL
	_lbox(xf, Vector3(0, h * 0.5, 0), Vector3(w, h, depth), col, MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_PLAIN
	for i in doors:
		var x := (i + 0.5) / doors * w - w * 0.5
		var z := depth * 0.5 + 0.015
		for row in 4:
			_lbox(xf, Vector3(x, h - 0.15 - row * 0.036, z), Vector3(w / doors * 0.52, 0.014, 0.01), Palette.SLATE, MeshBuilder.NO_BACK)
		_lbox(xf, Vector3(x, h - 0.36, z), Vector3(0.2, 0.086, 0.016), Palette.BRASS, MeshBuilder.NO_BACK)
		_lbox(xf, Vector3(x, h - 0.36, z + 0.01), Vector3(0.16, 0.055, 0.01), PAPER, MeshBuilder.NO_BACK)
		_lbox(xf, Vector3(x, h * 0.5, depth * 0.5 + 0.006), Vector3(w / doors - 0.05, h - 0.1, 0.012), col.lerp(Palette.SAGE_ROOF, 0.22), MeshBuilder.NO_BACK)
		_lbox(xf, Vector3(x + w / doors * 0.3, h * 0.55, depth * 0.5 + 0.02), Vector3(0.03, 0.16, 0.04), Palette.BRASS, MeshBuilder.NO_BACK)
	_block(p, Vector2(w, depth), yaw)


## A work bench with a shelf underneath, `length` long.
func _bench(p: Vector3, yaw: float, length: float, top := WOOD, depth := 0.75, mat := Tex.S_WOOD) -> void:
	var xf := Building._yaw(p, yaw)
	_mb.mat = mat
	_lbox(xf, Vector3(0, 0.88, 0), Vector3(length, 0.07, depth), top)
	_lbox(xf, Vector3(0, 0.3, 0), Vector3(length - 0.2, 0.04, depth - 0.15), top.darkened(0.2))
	_mb.mat = Tex.S_METAL
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_lbox(xf, Vector3(sx * (length * 0.5 - 0.06), 0.43, sz * (depth * 0.5 - 0.06)), Vector3(0.07, 0.86, 0.07), STEEL, MeshBuilder.NO_BOTTOM | MeshBuilder.NO_TOP)
	_block(p, Vector2(length, depth), yaw)


## Positions refer to real pieces of furniture. Indoor guests reserve these
## only during a service visit. The approach point is on the aisle.
func _place(service: String, at: Vector3, yaw: float, pose := "stand", approach := Vector3.INF) -> void:
	places.append({"service": service, "at": at, "yaw": yaw, "pose": pose, "approach": at if approach == Vector3.INF else approach})


func _dining(p: Vector3, seats: int, cloth := PAPER) -> void:
	Building._table(_mb, p)
	_mb.mat = Tex.S_PLAIN
	_mb.add_cylinder(Building._at(p + Vector3(0, 0.62, 0)), 0.5, 0.46, 0.165, 12, cloth, false)
	_mb.add_cylinder(Building._at(p + Vector3(0, 0.775, 0)), 0.46, 0.46, 0.012, 12, cloth)
	# A small lamp in the middle.
	_mb.mat = Tex.S_PLAIN
	_mb.add_cylinder(Building._at(p + Vector3(0, 0.787, 0)), 0.05, 0.035, 0.05, 6, VenueDesign.BRASS)
	_mb.add_cylinder(Building._at(p + Vector3(0, 0.837, 0)), 0.03, 0.045, 0.07, 6, Color(1.6, 1.3, 0.7))
	for i in seats:
		var a := i * TAU / seats + 0.4
		var out := Vector3(sin(a), 0, cos(a))
		var at := p + out * 0.72
		_chair(at, a + PI)
		_place("meal", at, a + PI, "sit", p + out * 1.28)
		_mb.mat = Tex.S_PLAIN
		_mb.add_cylinder(Building._at(p + out * 0.27 + Vector3.UP * 0.787), 0.105, 0.11, 0.02, 16, WHITE)
		_mb.add_ring(p + out * 0.27 + Vector3.UP * 0.808, 0.088, 0.097, 16, Palette.SEA_TRIM)
		var side := out.cross(Vector3.UP)
		_mb.add_bar(p + out * 0.19 + side * 0.136 + Vector3.UP * 0.791, p + out * 0.37 + side * 0.136 + Vector3.UP * 0.791, 0.014, 0.009, STEEL)
	_block(p, Vector2(1.9, 1.9))


func _caption(words: String, p: Vector3, width: float, yaw := 0.0, lettering := 0.11) -> void:
	var xf := Building._yaw(p, yaw)
	_mb.mat = Tex.S_WOOD
	_mb.add_box(xf, Vector3(width, lettering * 2.1, 0.06), VenueDesign.ENAMEL)
	VenueDesign.lettering(self, words, xf * Vector3(0, 0, 0.04), lettering, yaw)


## A potted plant.
func _plant(p: Vector3, h := 1.2) -> void:
	_art("potted_palm", p, p.x + p.z, Vector3(0.96, h, 0.96))
	_block(p, Vector2(0.4, 0.4))


## Pictures hang from their center. The imported frames stand on their base.
func _picture(p: Vector3, into: Vector3, w: float, h: float, col: Color, icon := -1) -> void:
	var xf := Building._wall(p + into * 0.02, into)
	if icon >= 0:
		Building._sign(_mb, xf, w, h, col, icon, WOOD_DARK)
		return
	var map := key in ["guard", "hall", "ranger", "lab"]
	_art("island_map" if map else "framed_painting", p + into * 0.06 - Vector3.UP * h * 0.5, atan2(into.x, into.z), Vector3(w, h, 0.08))


## A notice board with pinned sheets.
func _board(p: Vector3, into: Vector3, w: float, h: float, base := Color(0.62, 0.48, 0.3)) -> void:
	var xf := Building._wall(p + into * 0.02, into)
	_mb.mat = Tex.S_PLAIN
	_lbox(xf, Vector3(0, 0, 0.012), Vector3(w + 0.1, h + 0.1, 0.025), WOOD_DARK, MeshBuilder.NO_BACK)
	_lbox(xf, Vector3(0, 0, 0.03), Vector3(w, h, 0.01), base, MeshBuilder.NO_BACK)
	var n := maxi(2, floori(w / 0.42))
	for i in n:
		var c: Color = [PAPER, Palette.SAND, Palette.SKY_MID, PAPER, Palette.CREAM_PLASTER][i % 5]
		var t := xf * Building._at(Vector3((i + 0.5) / n * w - w * 0.5, 0.08 * ((i % 3) - 1), 0.04))
		t.basis = t.basis.rotated(Vector3.BACK, sin(i * 3.8) * 0.09)
		_lbox(t, Vector3.ZERO, Vector3(0.26, 0.34 if i % 2 == 0 else 0.24, 0.006), c, MeshBuilder.NO_BACK)
		_mb.add_sphere(t * Building._at(Vector3(0, 0.1, 0.01)), Vector3.ONE * 0.014, 6, 3, Palette.MADDER)
		for j in 5:
			var width := 0.09 + ((i + j * 3) % 5) * 0.023
			_lbox(t, Vector3(width * 0.5 - 0.092, 0.058 - j * 0.031, 0.005), Vector3(width, 0.015 if j == 0 else 0.006, 0.003), Palette.SLATE, MeshBuilder.NO_BACK)


func _rug(p: Vector3, size: Vector2, col: Color) -> void:
	_mb.mat = Tex.S_PLAIN
	_box(p + Vector3(0, 0.008, 0), Vector3(size.x, 0.016, size.y), col.darkened(0.35), MeshBuilder.NO_BOTTOM)
	_box(p + Vector3(0, 0.012, 0), Vector3(size.x - 0.24, 0.016, size.y - 0.24), Palette.BRASS, MeshBuilder.NO_BOTTOM)
	_box(p + Vector3(0, 0.016, 0), Vector3(size.x - 0.32, 0.016, size.y - 0.32), col, MeshBuilder.NO_BOTTOM)
	for side: float in [-1.0, 1.0]:
		for i in 7:
			var at := p + Vector3((i - 3) * (size.x - 0.55) / 7.0, 0.024, side * (size.y * 0.5 - 0.28))
			_mb.add_box(Building._yaw(at, PI / 4), Vector3(0.095, 0.002, 0.095), Palette.KHAKI, MeshBuilder.NO_BOTTOM)


## A sofa with the seat toward local +Z.
func _sofa(p: Vector3, yaw: float, w: float) -> void:
	_art("chesterfield_sofa", p, yaw, Vector3(w, 0.88, 0.8))
	_block(p, Vector2(w, 0.8), yaw)


func _crate(p: Vector3, s: float, yaw := 0.0) -> void:
	_art("supply_crate", p, yaw, Vector3(s, s, s))
	_block(p, Vector2(s, s))


func _drum(p: Vector3, col: Color) -> void:
	Building._drum(_mb, p, col)
	_block(p, Vector2(0.56, 0.56))


## Key hooks share the same silhouette in dispatch and security.
func _key_hook(xf: Transform3D, p: Vector3, tag: Color) -> void:
	_mb.mat = Tex.S_METAL
	var hook := xf * Building._at(p)
	_lbox(hook, Vector3(0, 0.08, 0.02), Vector3(0.016, 0.018, 0.056), Palette.BRASS)
	_lbox(hook, Vector3(0, 0.053, 0.036), Vector3(0.062, 0.07, 0.016), tag)
	_lbox(hook, Vector3(0, -0.035, 0.036), Vector3(0.016, 0.11, 0.014), STEEL)
	_lbox(hook, Vector3(0.012, -0.073, 0.036), Vector3(0.033, 0.023, 0.014), STEEL)


## Hand tools hung on a wall board.
func _tool_board(p: Vector3, into: Vector3, w: float) -> void:
	var xf := Building._wall(p + into * 0.02, into)
	_mb.mat = Tex.S_WOOD
	_lbox(xf, Vector3(0, 0, 0.015), Vector3(w, 0.9, 0.03), Color(0.7, 0.6, 0.42), MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_METAL
	var n := floori(w / 0.3)
	for i in n:
		var x := (i + 0.5) / n * w - w * 0.5
		var long := 0.29 + 0.095 * ((i * 3) % 4)
		var handle: Color = [Palette.MADDER, Palette.SEA_TRIM, Palette.OCHRE_LIGHT][i % 3]
		_lbox(xf, Vector3(x, 0.26 - long, 0.063), Vector3(0.064, 0.17, 0.046), handle)
		_lbox(xf, Vector3(x, 0.29, 0.042), Vector3(0.12, 0.02, 0.046), Palette.BRASS)
		_lbox(xf, Vector3(x, 0.2 - long * 0.5, 0.05), Vector3(0.05, long, 0.03), STEEL)
		if i % 3 == 0:
			_lbox(xf, Vector3(x, 0.21, 0.06), Vector3(0.19, 0.07, 0.062), STEEL)
			_lbox(xf, Vector3(x + 0.094, 0.21, 0.06), Vector3(0.026, 0.092, 0.08), Palette.SLATE)
		elif i % 3 == 1:
			for sign_x: float in [-1.0, 1.0]:
				_mb.add_beam(xf * Vector3(x, 0.19, 0.055), xf * Vector3(x + sign_x * 0.066, 0.278, 0.055), 0.038, 0.034, STEEL)
		else:
			_lbox(xf, Vector3(x, 0.245, 0.055), Vector3(0.018, 0.112, 0.018), STEEL)


## A long-handled tool leaning in a corner.
func _handle(p: Vector3, lean: Vector3, head: Color, head_size := Vector3(0.3, 0.08, 0.1)) -> void:
	_mb.mat = Tex.S_WOOD
	_mb.add_beam(p, p + Vector3(0, 1.45, 0) + lean, 0.04, 0.04, WOOD)
	_mb.mat = Tex.S_PLAIN
	_box(p + Vector3(0, head_size.y * 0.5, 0), head_size, head, MeshBuilder.NO_BOTTOM)


## Record in cast order, with the counter employee first. The hotel's
## dining staff dress for the lobby but speak the restaurant lines.
func _add_staff(at: Vector3, yaw: float, title := "", female_title := "", service := "") -> void:
	if title.is_empty():
		title = ROLES[key]["role"]
	_posts.append({"at": at, "yaw": yaw, "title": title,
		"female_title": title if female_title.is_empty() else female_title,
		"service": key if service.is_empty() else service})


# --- The rooms ---------------------------------------------------------------

## Welcome Center: the ticket desks across the back, the park map, benches,
## leaflets, and guests buying tickets.
func _room_hall() -> void:
	var hw := half.x
	var hd := half.y
	_counter(Vector3(0, 0, -hd + 1.6), 0.0, 7.0, Color(0.42, 0.3, 0.2), Color(0.82, 0.8, 0.74), 0.7)
	for x: float in [-2.2, 0.0, 2.2]:
		_till(Vector3(x + 0.5, 1.06, -hd + 1.55), PI)
		_mb.mat = Tex.S_PLAIN
		_box(Vector3(x - 0.3, 1.075, -hd + 1.7), Vector3(0.3, 0.03, 0.22), PAPER)
	_add_staff(Vector3(0, 0, -hd + 0.85), 0.0)
	_add_staff(Vector3(-2.2, 0, -hd + 0.85), 0.0)
	_picture(Vector3(0, 2.5, -hd), Vector3.BACK, 2.4, 1.0, Color(0.2, 0.4, 0.27), Tex.SIGN_TICKET)
	_board(Vector3(-hw, 1.8, -1.0), Vector3.RIGHT, 2.6, 1.3, Color(0.5, 0.66, 0.5))
	_picture(Vector3(hw, 1.9, -1.5), Vector3.LEFT, 1.2, 1.2, Color(0.25, 0.5, 0.72), Tex.SIGN_INFO)
	_picture(Vector3(hw, 1.9, 1.2), Vector3.LEFT, 1.0, 1.3, Color(0.9, 0.82, 0.6))
	_shelf(Vector3(hw - 0.22, 0, -0.2), -PI * 0.5, 1.4, 1.3, [PAPER, Color(0.9, 0.8, 0.4), Color(0.5, 0.75, 0.6)], WOOD, 0.34)
	Building._bench(_mb, Vector3(-hw + 0.5, 0, 2.2), PI * 0.5)
	_block(Vector3(-hw + 0.5, 0, 2.2), Vector2(0.6, 1.5))
	Building._bench(_mb, Vector3(hw - 0.5, 0, 2.9), -PI * 0.5)
	_block(Vector3(hw - 0.5, 0, 2.9), Vector2(0.6, 1.5))
	_plant(Vector3(-hw + 0.5, 0, hd - 0.5), 1.5)
	_plant(Vector3(hw - 0.5, 0, hd - 0.5), 1.5)
	_rug(Vector3(0, 0, 0.8), Vector2(3.0, 4.6), Color(0.2, 0.4, 0.27))
	for x: float in [-3.5, 3.5]:
		_window(Vector3(x, 2.3, hd), Vector3.FORWARD, 2.0, 1.3)
	# Rope posts marshal the queue.
	_mb.mat = Tex.S_METAL
	for z: float in [-hd + 2.5, -hd + 3.9]:
		for x: float in [-1.2, 1.2]:
			var post := Vector3(x, 0, z)
			_mb.add_cylinder(Building._at(post), 0.14, 0.09, 0.055, 12, Palette.BRASS)
			_mb.add_cylinder(Building._at(post), 0.035, 0.028, 0.95, 10, Palette.BRASS)
			_mb.add_sphere(Building._at(post + Vector3.UP * 0.95), Vector3.ONE * 0.061, 10, 5, Palette.BRASS)
			_contact(post, Vector2(0.18, 0.18))
	for x: float in [-1.2, 1.2]:
		var start := Vector3(x, 0.85, -hd + 2.5)
		for i in range(1, 9):
			var end := Vector3(x, 0.85 - 0.2 * sin(i * PI / 8), -hd + 2.5 + 1.4 * i / 8)
			_mb.add_bar(start, end, 0.035, 0.035, Palette.MADDER)
			start = end


## Restrooms: stalls down one side, basins and a mirror down the other.
func _room_restroom() -> void:
	var hw := half.x
	var hd := half.y
	_mb.mat = Tex.S_PLAIN
	for i in 3:
		var z := -hd + 0.75 + i * 1.15
		_box(Vector3(-hw + 0.8, 1.05, z + 0.57), Vector3(1.6, 1.9, 0.04), Color(0.55, 0.7, 0.75))
		var door := Building._wall(Vector3(-hw + 1.6, 0.12, z), Vector3.RIGHT)
		for y: float in [0.22, 1.54]:
			_lbox(door, Vector3(-0.44, y, 0.024), Vector3(0.08, 0.13, 0.03), STEEL)
		_lbox(door, Vector3(0.47, 0.94, 0), Vector3(0.08, 2.12, 0.09), Palette.SEA_TRIM)
		_lbox(door, Vector3(0, 0.9, 0), Vector3(0.9, 1.8, 0.04), Color(0.45, 0.62, 0.7))
		_lbox(door, Vector3(0.3, 0.9, 0.03), Vector3(0.05, 0.1, 0.03), STEEL)
		_block(Vector3(-hw + 0.8, 0, z), Vector2(1.7, 1.15))
		_place("bladder", Vector3(-hw + 1.98, 0, z), -PI / 2, "private")
	uses.append({"at": Vector3(-hw + 1.9, 0, -hd + 1.9), "prompt": "use the restroom", "do": "bladder", "reach": 1.6})
	# Basins on a shelf, a long mirror over them.
	_box(Vector3(hw - 0.3, 0.8, -0.6), Vector3(0.55, 0.1, 3.0), Color(0.88, 0.88, 0.86))
	_block(Vector3(hw - 0.3, 0, -0.6), Vector2(0.55, 3.0))
	for i in 3:
		var z := -1.6 + i * 1.0
		var sink := Vector3(hw - 0.32, 0.85, z)
		_mb.mat = Tex.S_PLAIN
		_mb.add_cylinder(Building._at(sink), 0.135, 0.2, 0.073, 16, Palette.FOAM)
		_mb.add_ring(sink + Vector3.UP * 0.074, 0.166, 0.2, 16, WHITE)
		_mb.add_cylinder(Building._at(sink + Vector3.UP * 0.073), 0.164, 0.164, 0.001, 16, Palette.SKY_MID)
		_mb.add_cylinder(Building._at(sink + Vector3.UP * 0.074), 0.025, 0.025, 0.002, 10, STEEL)
		_mb.mat = Tex.S_METAL
		var faucet := sink + Vector3.RIGHT * 0.23
		_mb.add_cylinder(Building._at(faucet), 0.029, 0.02, 0.22, 10, STEEL)
		_mb.add_beam(faucet + Vector3.UP * 0.2, faucet + Vector3(-0.15, 0.19, 0), 0.035, 0.04, STEEL)
	_mb.mat = Tex.S_GLASS
	_mb.add_panel(Building._wall(Vector3(hw - 0.03, 1.6, -0.6), Vector3.LEFT), 2.8, 0.9, Color(0.7, 0.8, 0.85))
	_mb.mat = Tex.S_PLAIN
	_box(Vector3(hw - 0.15, 1.3, 1.5), Vector3(0.26, 0.36, 0.3), Color(0.9, 0.9, 0.9))
	_picture(Vector3(0, 2.0, -hd), Vector3.BACK, 0.7, 0.5, Building.WOOD_DARK, Tex.SIGN_WC)
	# Nobody works in here (Matt, 2026-12-10: restrooms need no attendant). The
	# cleaners' bucket, mop and wet-floor sign stay.
	_mb.mat = Tex.S_PLAIN
	_mb.add_cylinder(Building._at(Vector3(0.9, 0, -hd + 0.5)), 0.16, 0.2, 0.32, 8, Palette.OCHRE_LIGHT)
	_handle(Vector3(1.3, 0, -hd + 0.25), Vector3(0, 0, -0.1), Color(0.85, 0.85, 0.8), Vector3(0.34, 0.1, 0.14))
	_box(Vector3(1.2, 0.3, 0.2), Vector3(0.3, 0.6, 0.04), Palette.OCHRE_LIGHT)
	_window(Vector3(1.6, 2.1, hd), Vector3.FORWARD, 1.0, 0.6)


## First Aid Clinic: two beds behind curtains, a medicine cabinet, the nurse's desk.
func _room_clinic() -> void:
	var hw := half.x
	var hd := half.y
	for i in 2:
		var x := -hw + 1.1 + i * 2.1
		_place("first_aid", Vector3(x, 0, -hd + 1.15), 0, "sleep", Vector3(x, 0, -hd + 2.55))
		_bed(Vector3(x, 0, -hd + 1.15), 0.0)
		# A curtain on a rail.
		_mb.mat = Tex.S_PLAIN
		for fold in 16:
			var a := Vector3(x + 1.02, 1.15, -hd + 0.1 + fold * 0.106)
			var tilt := 0.48 if fold % 2 else -0.48
			var curtain := Building._yaw(a, tilt)
			var linen := Palette.SHALLOWS.lerp(Palette.FOAM, 0.44 if fold % 2 else 0.28)
			_mb.add_box(curtain, Vector3(0.008, 1.9, 0.12), linen)
			_lbox(curtain, Vector3(0, -0.87, 0), Vector3(0.01, 0.032, 0.12), Palette.SEA_TRIM)
		_mb.mat = Tex.S_METAL
		_mb.add_bar(Vector3(x + 1.02, 2.12, -hd), Vector3(x + 1.02, 2.12, -hd + 2.3), 0.03, 0.03, STEEL)
	_cabinet(Vector3(hw - 0.28, 0, -hd + 1.0), -PI * 0.5, 1.2, 1.9, Color(0.9, 0.92, 0.92), 2, 0.45)
	_mb.mat = Tex.S_PLAIN
	_lbox(Building._wall(Vector3(hw - 0.52, 1.45, -hd + 1.0), Vector3.LEFT), Vector3(0, 0, 0.01), Vector3(0.29, 0.09, 0.01), Palette.MADDER_RED, MeshBuilder.NO_BACK)
	_lbox(Building._wall(Vector3(hw - 0.52, 1.45, -hd + 1.0), Vector3.LEFT), Vector3(0, 0, 0.012), Vector3(0.09, 0.29, 0.01), Palette.MADDER_RED, MeshBuilder.NO_BACK)
	_desk(Vector3(hw - 1.2, 0, 1.0), PI, true)
	_chair(Vector3(hw - 1.2, 0, 1.75), PI)
	_add_staff(Vector3(hw - 2.4, 0, 0.2), -0.6)
	_picture(Vector3(-hw, 1.8, 0.8), Vector3.RIGHT, 0.9, 1.2, PAPER)
	_picture(Vector3(0.6, 2.0, -hd), Vector3.BACK, 0.7, 0.7, Color(0.2, 0.55, 0.38), Tex.SIGN_CROSS)
	# A stretcher trolley and scales.
	_mb.mat = Tex.S_METAL
	_box(Vector3(-hw + 0.5, 0.7, 1.6), Vector3(0.6, 0.06, 1.8), STEEL)
	for z: float in [0.8, 2.4]:
		_box(Vector3(-hw + 0.5, 0.35, z), Vector3(0.5, 0.7, 0.05), STEEL, MeshBuilder.NO_BOTTOM)
	_block(Vector3(-hw + 0.5, 0, 1.6), Vector2(0.6, 1.8))
	_window(Vector3(-1.8, 2.0, hd), Vector3.FORWARD, 1.4, 0.9)


## A bed with a pillow and a blanket, head toward local -Z.
func _bed(p: Vector3, yaw: float, blanket := Color(0.55, 0.75, 0.8)) -> void:
	var xf := Building._yaw(p, yaw)
	_mb.mat = Tex.S_METAL
	_lbox(xf, Vector3(0, 0.3, 0), Vector3(0.95, 0.12, 2.0), STEEL)
	_lbox(xf, Vector3(0, 0.5, -1.0), Vector3(0.95, 1.0, 0.05), STEEL, MeshBuilder.NO_BOTTOM)
	for sx: float in [-1.0, 1.0]:
		_lbox(xf, Vector3(sx * 0.42, 0.13, 0.9), Vector3(0.06, 0.26, 0.06), STEEL, MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_CANVAS
	_lbox(xf, Vector3(0, 0.44, 0), Vector3(0.9, 0.16, 1.95), WHITE)
	_mb.mat = Tex.S_PLAIN
	_mb.add_sphere(xf * Building._at(Vector3(0, 0.56, -0.7)), Vector3(0.34, 0.082, 0.19), 12, 6, Palette.FOAM)
	_lbox(xf, Vector3(0, 0.55, -0.19), Vector3(0.93, 0.06, 0.14), Palette.FOAM)
	_lbox(xf, Vector3(0, 0.53, 0.35), Vector3(0.92, 0.04, 1.2), blanket)
	_block(p, Vector2(0.95, 2.0), yaw)


## The souvenir plush takes its shape from the nursery's little longnecks.
func _hatchling(p: Vector3, c: Color, yaw: float) -> void:
	var xf := Building._yaw(p, yaw)
	var belly := c.lerp(Palette.BELLY_CREAM, 0.65)
	_mb.mat = Tex.S_PLAIN
	_mb.add_sphere(xf * Building._at(Vector3(0, 0.143, 0)), Vector3(0.137, 0.118, 0.17), 9, 6, c)
	_mb.add_sphere(xf * Building._at(Vector3(0, 0.125, 0.06)), Vector3(0.12, 0.093, 0.13), 8, 4, belly)
	_mb.add_sphere(xf * Building._at(Vector3(0, 0.234, 0.118)), Vector3(0.068, 0.15, 0.072), 8, 5, c)
	_mb.add_sphere(xf * Building._at(Vector3(0, 0.35, 0.16)), Vector3(0.081, 0.069, 0.105), 9, 5, c)
	_mb.add_sphere(xf * Building._at(Vector3(0, 0.334, 0.224)), Vector3(0.066, 0.04, 0.062), 8, 4, belly)
	var tail := xf * Transform3D(Basis(Vector3.RIGHT, -1.81), Vector3(0, 0.15, -0.1))
	_mb.add_cylinder(tail, 0.088, 0.01, 0.235, 8, c)
	for side: float in [-1.0, 1.0]:
		var eye := Vector3(side * 0.057, 0.366, 0.209)
		_mb.add_sphere(xf * Building._at(eye), Vector3.ONE * 0.018, 7, 4, Palette.INK)
		_mb.add_sphere(xf * Building._at(eye + Vector3(0, 0.008, 0.014)), Vector3.ONE * 0.005, 5, 3, PAPER)
		for z: float in [-0.084, 0.094]:
			_mb.add_cylinder(xf * Building._at(Vector3(side * 0.079, 0, z)), 0.047, 0.053, 0.12, 8, c.darkened(0.09))


## Souvenir Shop: stocked shelves round the walls, a table of plush
## dinosaurs, a rack of hats, the till by the door.
func _room_shop() -> void:
	var hw := half.x
	var hd := half.y
	var goods := [Color(0.3, 0.6, 0.35), Color(0.85, 0.5, 0.2), Color(0.7, 0.3, 0.6), Color(0.25, 0.45, 0.75), Color(0.9, 0.8, 0.3), Color(0.8, 0.25, 0.25)]
	for x: float in [-2.2, -0.4, 1.4]:
		_shelf(Vector3(x, 0, -hd + 0.22), 0.0, 1.7, 2.1, goods)
	for z: float in [-1.4, 0.5]:
		_shelf(Vector3(-hw + 0.22, 0, z), PI * 0.5, 1.8, 2.1, goods)
	# The plush table: a pile of round dinosaurs with tails.
	_mb.mat = Tex.S_WOOD
	_box(Vector3(-0.3, 0.42, 0.1), Vector3(1.8, 0.84, 1.1), WOOD, MeshBuilder.NO_BOTTOM)
	_block(Vector3(-0.3, 0, 0.1), Vector2(1.8, 1.1))
	_mb.mat = Tex.S_PLAIN
	for i in 7:
		var c: Color = goods[i % goods.size()]
		var at := Vector3(-1.0 + (i % 4) * 0.47 + (0.2 if i > 3 else 0.0), 0.84, -0.1 + (0.4 if i > 3 else 0.0))
		_hatchling(at, c.lerp(Palette.KHAKI, 0.32), 0.24 * sin(i * 3.7))
	# Hats on a stand, posters, and the counter.
	_mb.mat = Tex.S_METAL
	_mb.add_cylinder(Building._at(Vector3(hw - 0.7, 0, -1.6)), 0.03, 0.03, 1.7, 5, STEEL)
	_mb.mat = Tex.S_CANVAS
	for i in 4:
		_mb.add_cylinder(Building._at(Vector3(hw - 0.7, 0.7 + i * 0.3, -1.6)), 0.26, 0.2, 0.05, 8, goods[(i + 2) % goods.size()])
		_mb.add_cylinder(Building._at(Vector3(hw - 0.7, 0.75 + i * 0.3, -1.6)), 0.14, 0.12, 0.12, 8, goods[(i + 2) % goods.size()].lightened(0.1))
	_block(Vector3(hw - 0.7, 0, -1.6), Vector2(0.5, 0.5))
	_counter(Vector3(hw - 1.3, 0, 1.2), PI, 2.0, Color(0.5, 0.3, 0.44))
	_till(Vector3(hw - 0.9, 1.06, 1.2), 0.0)
	_add_staff(Vector3(hw - 1.3, 0, 2.0), PI)
	_place("souvenir", Vector3(hw - 1.3, 0, 0.35), 0)
	_place("souvenir", Vector3(-0.3, 0, 1.45), PI)
	for x: float in [-2.0, 0.0, 1.4]:
		_place("souvenir", Vector3(x, 0, -hd + 1.10), PI)
	_picture(Vector3(hw, 1.9, -0.2), Vector3.LEFT, 0.9, 1.2, Color(0.3, 0.55, 0.4))
	_picture(Vector3(hw, 1.9, 2.3), Vector3.LEFT, 0.8, 0.6, Color(0.7, 0.35, 0.65), Tex.SIGN_GIFT)
	_window(Vector3(-2.0, 1.9, hd), Vector3.FORWARD, 1.8, 1.2)


func _kitchen(p: Vector3) -> void:
	var palette: Dictionary = VenueDesign.THEMES[_theme]
	var xf := Building._at(p)
	_caption(String(palette.menu), p + Vector3.UP * 2.35, 2.22, 0.0, 0.16)
	_caption(String(palette.special), p + Vector3.UP * 1.94, 1.52)
	VenueDesign.kitchen_detail(_mb, xf * Vector3(0, 1.04, 0.38), _theme)
	match _theme:
		"juniper":
			_mb.mat = Tex.S_BRICK
			_lbox(xf, Vector3(0, 1.4, 0.12), Vector3(1.8, 0.8, 0.15), Color("#9b634f"))
			_lbox(xf, Vector3(0, 1.68, 0.3), Vector3(1.92, 0.17, 0.49), STEEL)
		"tidewater":
			for i in 3:
				var center := xf * Vector3((i - 1) * 0.55, 1.54, 0.12)
				_mb.mat = Tex.S_METAL
				_mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI / 2), center), 0.18, 0.18, 0.055, 16, VenueDesign.BRASS)
				_mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI / 2), center + Vector3.BACK * 0.06), 0.135, 0.135, 0.02, 16, VenueDesign.ENAMEL)
		"orchard":
			VenueDesign.awning(_mb, p + Vector3(0, 1.76, 0.13), 1.82, 0.42, palette.accent, palette.light)


func _room_food() -> void:
	var palette: Dictionary = VenueDesign.THEMES[_theme]
	_counter(Vector3(0, 0, -0.55), 0, 4.3, palette.accent)
	_till(Vector3(-1.36, 1.06, -0.55), 0)
	_bench(Vector3(0, 0, -half.y + 0.4), 0, 3.8, VenueDesign.STONE)
	_kitchen(Vector3(0, 0, -half.y + 0.05))
	_add_staff(Vector3(0, 0, -1.4), 0)
	_window(Vector3(2.1, 1.7, half.y), Vector3.FORWARD, 1.3, 0.85)
	for x: float in [-1.35, -0.45, 0.45, 1.35]:
		_place("hunger", Vector3(x, 0, 0.31), PI)


func _washroom(door: Vector3, normal: Vector3) -> void:
	var xf := Building._wall(door, normal)
	Building._door_at(_mb, xf, 0.85, 2.0, VenueDesign.ENAMEL)
	Building._sign(_mb, xf * Building._at(Vector3(0, 1.56, 0.10)), 0.28, 0.26, WOOD_DARK, Tex.SIGN_WC)
	var outside := door + normal * 0.68
	_place("bladder", outside, atan2(-normal.x, -normal.z), "private")
	uses.append({"at": outside, "prompt": "use the restroom", "do": "bladder", "reach": 0.9})


## Restaurant: laid tables, the bar and the kitchen hatch at the back.
func _room_restaurant() -> void:
	var hw := half.x
	var hd := half.y
	_washroom(Vector3(hw - 0.02, 0, 0.55), Vector3.LEFT)
	var k := 0
	for z: float in [-0.8, 1.9]:
		for x: float in [-3.4, -1.0, 2.6]:
			if z > 1.0 and absf(x) < 1.5:
				continue
			_dining(Vector3(x, 0, z), 3 + k % 2, Color(VenueDesign.THEMES[_theme].light).lightened(0.35))
			_pendant(Vector3(x, 2.2, z), VenueDesign.THEMES[_theme].accent.lightened(0.2))
			k += 1
	_counter(Vector3(1.2, 0, -hd + 1.5), 0.0, 4.4, VenueDesign.THEMES[_theme].accent, Color(0.25, 0.2, 0.18))
	_till(Vector3(-0.5, 1.06, -hd + 1.5), PI)
	# Bottles and glasses behind the bar, and the hatch to the kitchen.
	_shelf(Vector3(2.2, 0, -hd + 0.2), 0.0, 2.2, 2.2, [Color(0.3, 0.5, 0.3), Color(0.6, 0.3, 0.15), Color(0.8, 0.75, 0.5), Color(0.5, 0.15, 0.2)], WOOD_DARK, 0.32)
	_mb.mat = Tex.S_PLAIN
	_lbox(Building._wall(Vector3(-0.2, 1.55, -hd + 0.02), Vector3.BACK), Vector3(0, 0, 0.02), Vector3(1.6, 0.8, 0.03), Color(0.2, 0.19, 0.18), MeshBuilder.NO_BACK)
	_lbox(Building._wall(Vector3(-0.2, 1.12, -hd + 0.02), Vector3.BACK), Vector3(0, 0, 0.1), Vector3(1.8, 0.06, 0.2), STEEL)
	_mb.mat = Tex.S_METAL
	for i in 3:
		_mb.add_cylinder(Building._at(Vector3(-0.7 + i * 0.5, 1.15, -hd + 0.12)), 0.13, 0.13, 0.03, 8, WHITE)
	_add_staff(Vector3(0.6, 0, -hd + 0.8), 0.0)
	_add_staff(Vector3(-hw + 1.6, 0, -hd + 1.4), 0.6, "Waiter", "Waitress")
	_picture(Vector3(-hw, 1.9, 0.5), Vector3.RIGHT, 1.6, 1.0, Color(0.55, 0.3, 0.25))
	_picture(Vector3(hw, 1.9, 2.2), Vector3.LEFT, 0.8, 0.8, VenueDesign.THEMES[_theme].accent, Tex.SIGN_FOOD)
	_bench(Vector3(-2.75, 0, -hd + 0.35), 0, 2.2)
	_kitchen(Vector3(-2.75, 0, -hd + 0.05))
	_plant(Vector3(hw - 0.5, 0, hd - 0.5), 1.4)
	_plant(Vector3(-hw + 0.5, 0, hd - 0.5), 1.4)
	for x: float in [-3.0, 3.0]:
		_window(Vector3(x, 1.9, hd), Vector3.FORWARD, 2.0, 1.2)


## Fossil Museum: a mounted skeleton in the middle of the hall, cases of
## finds round the walls, slabs and charts, a guide and visitors.
func _room_museum() -> void:
	var hw := half.x
	var hd := half.y
	# The plinth and its rope.
	_mb.mat = Tex.S_WOOD
	_box(Vector3(0, 0.2, -0.6), Vector3(6.4, 0.4, 2.6), Color(0.3, 0.2, 0.14), MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_PLAIN
	_box(Vector3(0, 0.405, -0.6), Vector3(6.2, 0.01, 2.4), Color(0.4, 0.14, 0.14))
	_block(Vector3(0, 0, -0.6), Vector2(6.6, 2.8))
	_skeleton(Vector3(0, 0.4, -0.6))
	_mb.mat = Tex.S_PLAIN
	_box(Vector3(0, 0.62, 0.9), Vector3(0.7, 0.03, 0.4), Color(0.75, 0.65, 0.35))
	_box(Vector3(0, 0.4, 0.9), Vector3(0.06, 0.45, 0.06), WOOD_DARK)
	# Glass cases with finds, down both sides.
	for s: float in [-1.0, 1.0]:
		for z: float in [-3.0, 0.0, 3.0]:
			_case(Vector3(s * (hw - 0.6), 0, z), 1 + roundi(z / 3.0) + (1 if s > 0 else 0))
	# Slabs with fossils on the back wall, charts by the door.
	_mb.mat = Tex.S_STONE
	for i in 3:
		var xf := Building._wall(Vector3(-3.2 + i * 3.2, 2.2, -hd + 0.02), Vector3.BACK)
		_lbox(xf, Vector3(0, 0, 0.05), Vector3(2.2, 1.5, 0.1), Color(0.6, 0.52, 0.4), MeshBuilder.NO_BACK)
		_mb.mat = Tex.S_PLAIN
		for j in 5:
			_lbox(xf * Transform3D(Basis(Vector3.BACK, 0.5 - j * 0.25), Vector3.ZERO), Vector3(-0.5 + j * 0.25, 0.0, 0.11), Vector3(0.07, 0.8 - absf(j - 2.0) * 0.15, 0.02), BONE, MeshBuilder.NO_BACK)
		_lbox(xf, Vector3(0, -0.35, 0.11), Vector3(1.5, 0.09, 0.02), BONE, MeshBuilder.NO_BACK)
		_mb.mat = Tex.S_STONE
	_picture(Vector3(-3.4, 2.0, hd), Vector3.FORWARD, 1.5, 1.1, Color(0.85, 0.8, 0.62))
	_picture(Vector3(3.4, 2.0, hd), Vector3.FORWARD, 1.0, 1.0, Color(0.8, 0.72, 0.55), Tex.SIGN_BONE)
	_add_staff(Vector3(2.2, 0, 2.0), -0.4)
	_caption("EDMONTOSAURUS  /  MOUNTED SKELETON", Vector3(0, 0.70, 0.98), 2.8)
	# A floor slab records a sequence of three-toed tracks stepping across silt.
	var slab := Vector3(-2.1, 0.10, 2.67)
	_box(slab, Vector3(2.6, 0.18, 1.05), VenueDesign.STONE)
	_block(slab, Vector2(2.6, 1.05))
	for step in 5:
		var p := slab + Vector3(-0.98 + step * 0.48, 0.10, -0.20 if step % 2 == 0 else 0.16)
		for toe in [-0.58, 0.0, 0.58]:
			_mb.add_beam(p, p + Vector3(cos(toe), 0.005, sin(toe)) * 0.24, 0.08, 0.015, WOOD_DARK)
	_caption("TRACKWAY  /  THREE-TOED PRINTS", slab + Vector3(0, 0.21, 0.53), 2.2, 0, 0.095)
	for i in 3:
		_caption(["SKULL CAST", "NEST & EGGS", "FOSSIL TEETH"][i], Vector3(-hw + 1.035, 0.77, -3 + 3*i), 0.94, PI / 2, 0.10)
	for side: float in [-1.0, 1.0]:
		for z: float in [-3.0, 0.0, 2.4]:
			_place("museum", Vector3(side * (hw - 1.64), 0, z), side * PI / 2)
	for x: float in [-2.0, -0.7, 0.7, 1.6]:
		_place("museum", Vector3(x, 0, -2.85), 0)
	Building._bench(_mb, Vector3(-2.6, 0, hd - 0.45), PI)
	_block(Vector3(-2.6, 0, hd - 0.45), Vector2(1.5, 0.6))
	for x: float in [-3.5, 0.0, 3.5]:
		_window(Vector3(x, 4.1, -hd), Vector3.BACK, 1.6, 1.0)


## The frame of a glass case standing on `p`, `size` across and high. (The
## world material has no see-through glass, and what is inside is the point.)
func _glass_frame(p: Vector3, size: Vector3) -> void:
	_mb.mat = Tex.S_METAL
	var c := Color(0.3, 0.31, 0.33)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(p + Vector3(sx * size.x * 0.5, size.y * 0.5, sz * size.z * 0.5), Vector3(0.035, size.y, 0.035), c, MeshBuilder.NO_BOTTOM)
		_box(p + Vector3(sx * size.x * 0.5, size.y, 0), Vector3(0.035, 0.035, size.z), c)
		_box(p + Vector3(0, size.y, sx * size.z * 0.5), Vector3(size.x, 0.035, 0.035), c)


## A showcase: a base, a find on it, a glass box over it.
func _case(p: Vector3, what: int) -> void:
	_mb.mat = Tex.S_WOOD
	_box(p + Vector3(0, 0.45, 0), Vector3(0.8, 0.9, 1.4), WOOD_DARK, MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_PLAIN
	match what % 3:
		0:   # a skull
			_art("fossil_skull", p + Vector3.UP * 0.9, PI * 0.5 if p.x < 0 else -PI * 0.5, Vector3(0.74, 0.48, 0.5))
		1:   # eggs in a nest
			_mb.mat = Tex.S_THATCH
			_mb.add_cylinder(Building._at(p + Vector3(0, 0.9, 0)), 0.32, 0.36, 0.1, 8, Color(0.6, 0.5, 0.3))
			_mb.mat = Tex.S_PLAIN
			for i in 3:
				_mb.add_sphere(Building._at(p + Vector3(cos(i * 2.1) * 0.13, 1.06, sin(i * 2.1) * 0.13)), Vector3(0.09, 0.12, 0.09), 6, 4, Color(0.88, 0.85, 0.74))
		_:   # claws and teeth on a board
			_box(p + Vector3(0, 0.93, 0), Vector3(0.55, 0.04, 1.0), Color(0.4, 0.12, 0.14))
			for i in 4:
				_mb.add_beam(p + Vector3(-0.1, 0.97, -0.36 + i * 0.24), p + Vector3(0.14, 1.02, -0.3 + i * 0.24), 0.06, 0.05, BONE)
	_glass_frame(p + Vector3(0, 0.9, 0), Vector3(0.78, 0.7, 1.38))
	_block(p, Vector2(0.8, 1.4))


## A mounted skeleton of a big herbivore, about 6 m long, facing +X.
func _skeleton(p: Vector3) -> void:
	_mb.mat = Tex.S_PLAIN
	var spine: Array[Vector3] = []
	for i in 13:
		var t := i / 12.0
		var x := lerpf(-3.0, 2.7, t)
		var y := 1.6 + 0.55 * sin(clampf((t - 0.1) / 0.6, 0.0, 1.0) * PI) - 1.3 * maxf(0.0, 0.25 - t) * 4.0 * 0.3
		if t > 0.72:
			y += (t - 0.72) * 3.0   # the neck rises
		spine.append(p + Vector3(x, y, 0))
	for i in 12:
		_mb.add_beam(spine[i], spine[i + 1], 0.2 if i >= 2 and i <= 9 else 0.14, 0.2 if i >= 2 and i <= 9 else 0.14, BONE)
		# Vertebra spines and ribs along the trunk.
		if i >= 3 and i <= 8:
			var m := (spine[i] + spine[i + 1]) * 0.5
			_mb.add_beam(m, m + Vector3(0, 0.3, 0), 0.05, 0.05, BONE)
			for s: float in [-1.0, 1.0]:
				for half_step: float in [0.0, 0.24]:
					var r := m + Vector3(half_step, 0, 0)
					_mb.add_beam(r, r + Vector3(0, -0.45, s * 0.46), 0.07, 0.07, BONE)
					_mb.add_beam(r + Vector3(0, -0.45, s * 0.46), r + Vector3(0, -1.0, s * 0.24), 0.06, 0.06, BONE)
	# Skull, hips, shoulders and legs.
	var head := spine[12]
	_mb.add_box(Building._at(head + Vector3(0.3, 0.02, 0)), Vector3(0.6, 0.26, 0.26), BONE)
	_mb.add_box(Building._at(head + Vector3(0.32, -0.16, 0)), Vector3(0.5, 0.06, 0.2), BONE)
	for at: int in [3, 8]:
		var hip := (spine[at] + spine[at + 1]) * 0.5
		for s: float in [-1.0, 1.0]:
			var top := hip + Vector3(0, -0.1, s * 0.4)
			var knee := Vector3(top.x + (0.25 if at == 3 else -0.15), p.y + 0.85, top.z)
			var foot := Vector3(top.x + (0.0 if at == 3 else 0.1), p.y, top.z)
			_mb.add_beam(hip, top, 0.14, 0.2, BONE)
			_mb.add_beam(top, knee, 0.2, 0.2, BONE)
			_mb.add_beam(knee, foot + Vector3(0, 0.08, 0), 0.16, 0.16, BONE)
			_mb.add_box(Building._at(foot + Vector3(0.12, 0.04, 0)), Vector3(0.4, 0.08, 0.22), BONE, MeshBuilder.NO_BOTTOM)
	# The steel that holds it up.
	_mb.mat = Tex.S_METAL
	for i: int in [2, 6, 10]:
		_mb.add_beam(Vector3(spine[i].x, p.y, 0), spine[i] - Vector3(0, 0.06, 0), 0.05, 0.05, Color(0.2, 0.2, 0.22))


## A wall across the room from `a` to `b` (floor points), `h` high from `y0`.
func _partition(a: Vector3, b: Vector3, col: Color, y0 := 0.0, h := -1.0, thick := 0.2) -> void:
	var top := height if h < 0.0 else y0 + h
	var mid := (a + b) * 0.5
	var along := (b - a).length()
	var yaw := atan2((b - a).x, (b - a).z) - PI * 0.5
	_mb.mat = Tex.S_PLASTER
	_mb.add_box(Building._yaw(mid + Vector3.UP * (y0 + top) * 0.5, yaw), Vector3(along, top - y0, thick), col)
	if y0 < 0.1:
		_mb.mat = Tex.S_WOOD
		_mb.add_box(Building._yaw(mid + Vector3.UP * 0.5, yaw), Vector3(along + 0.02, 1.0, thick + 0.06), WOOD_DARK, MeshBuilder.NO_BOTTOM)
		_block(mid, Vector2(along, thick), yaw)


## A hanging lamp with a warm shade, its cord up to the ceiling.
func _pendant(p: Vector3, shade := Color(0.86, 0.66, 0.3), r := 0.3) -> void:
	_mb.mat = Tex.S_METAL
	_box(Vector3(p.x, (p.y + height) * 0.5 + 0.1, p.z), Vector3(0.03, height - p.y - 0.2, 0.03), Color(0.2, 0.18, 0.16))
	_mb.add_cylinder(Building._at(p), r, r * 0.35, 0.24, 16, shade)
	_mb.add_cylinder(Building._at(p + Vector3.UP * 0.24), r * 0.24, r * 0.2, 0.07, 12, Palette.BRASS)
	_mb.add_cylinder(Building._at(p), r * 1.02, r * 1.02, 0.025, 16, Palette.BRASS, false)
	_mb.mat = Tex.S_PLAIN
	_mb.add_cylinder(Building._at(p + Vector3(0, -0.012, 0)), r * 0.9, r * 0.9, 0.012, 16, Palette.CLOUD_LIT)


## A ring of lamps on chains: the middle of a tall room.
func _chandelier(p: Vector3, r := 0.9) -> void:
	_mb.mat = Tex.S_METAL
	_box(Vector3(p.x, (p.y + height) * 0.5 + 0.2, p.z), Vector3(0.05, height - p.y - 0.4, 0.05), VenueDesign.BRASS.darkened(0.3))
	_mb.add_ring(p, r - 0.05, r + 0.05, 16, VenueDesign.BRASS)
	_mb.add_cylinder(Building._at(p + Vector3(0, -0.03, 0)), r + 0.05, r + 0.05, 0.06, 16, VenueDesign.BRASS.darkened(0.15), false)
	for i in 8:
		var a := i * TAU / 8
		var q := p + Vector3(cos(a), 0, sin(a)) * r
		_mb.mat = Tex.S_METAL
		_mb.add_beam(q, Vector3(p.x, p.y + 0.55, p.z), 0.025, 0.025, VenueDesign.BRASS.darkened(0.3))
		_mb.mat = Tex.S_PLAIN
		_mb.add_cylinder(Building._at(q + Vector3(0, 0.03, 0)), 0.07, 0.05, 0.16, 8, Color(1.7, 1.5, 1.05))


## An armchair, its seat toward local +Z.
func _armchair(p: Vector3, yaw: float) -> void:
	_art("visitor_chair", p, yaw, Vector3(0.82, 1.03, 0.78))
	_block(p, Vector2(0.9, 0.8), yaw)


## A fireplace against a wall (`into`: the way the wall faces), with a fire.
func _fireplace(p: Vector3, into: Vector3) -> void:
	var xf := Building._wall(p + into * 0.01, into)
	_mb.mat = Tex.S_STONE
	for s: float in [-1.0, 1.0]:
		_lbox(xf, Vector3(s * 0.95, 0.7, 0.25), Vector3(0.5, 1.4, 0.5), VenueDesign.STONE, MeshBuilder.NO_BOTTOM | MeshBuilder.NO_BACK)
	_lbox(xf, Vector3(0, 1.55, 0.25), Vector3(2.4, 0.3, 0.5), VenueDesign.STONE, MeshBuilder.NO_BACK)
	_lbox(xf, Vector3(0, height * 0.5 + 0.85, 0.16), Vector3(1.7, height - 1.7, 0.32), VenueDesign.STONE.darkened(0.06), MeshBuilder.NO_BACK)
	_lbox(xf, Vector3(0, 0.05, 0.5), Vector3(2.6, 0.1, 1.0), VenueDesign.STONE.darkened(0.2), MeshBuilder.NO_BOTTOM | MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_WOOD
	_lbox(xf, Vector3(0, 1.74, 0.3), Vector3(2.7, 0.09, 0.62), WOOD_DARK)
	_mb.mat = Tex.S_PLAIN
	_lbox(xf, Vector3(0, 0.7, 0.03), Vector3(1.4, 1.4, 0.04), Color(0.06, 0.05, 0.05), MeshBuilder.NO_BACK)
	# Logs, embers and flames.
	_mb.mat = Tex.S_WOOD
	for i in 3:
		_mb.add_beam(xf * Vector3(-0.45, 0.18 + i * 0.01, 0.2 + i * 0.09), xf * Vector3(0.45, 0.18, 0.3 - i * 0.07), 0.13, 0.13, Color(0.2, 0.13, 0.09))
	_mb.mat = Tex.S_PLAIN
	_lbox(xf, Vector3(0, 0.12, 0.26), Vector3(0.9, 0.05, 0.3), Color(1.8, 0.6, 0.15))
	for i in 5:
		var x := -0.36 + i * 0.18
		var fh := 0.34 + 0.16 * ((i * 3) % 4) / 3.0
		_mb.add_cylinder(xf * Building._at(Vector3(x, 0.24, 0.26)), 0.09, 0.0, fh, 5, Color(1.9, 1.05 + 0.2 * (i % 2), 0.25), false)
	_block(p + into * 0.4, Vector2(2.6, 0.9), atan2(into.x, into.z))


## A square timber post from floor to ceiling.
func _post(p: Vector3, w := 0.26) -> void:
	_mb.mat = Tex.S_WOOD
	_box(Vector3(p.x, height * 0.5, p.z), Vector3(w, height, w), WOOD_DARK, MeshBuilder.NO_BOTTOM | MeshBuilder.NO_TOP)
	_box(Vector3(p.x, 0.18, p.z), Vector3(w + 0.12, 0.36, w + 0.12), VenueDesign.STONE, MeshBuilder.NO_BOTTOM)
	_box(Vector3(p.x, height - 0.12, p.z), Vector3(w + 0.14, 0.24, w + 0.14), WOOD_DARK.lightened(0.08), MeshBuilder.NO_TOP)
	_block(p, Vector2(w + 0.1, w + 0.1))


## Resort Hotel: the lobby (reception, the lifts to the rooms, a lounge by the
## fire) and, through an archway, the hotel's restaurant. The rooms themselves
## are upstairs: a guest with a room walks to the lift.
func _room_lobby() -> void:
	var hw := half.x
	var hd := half.y
	var wall_x := 3.6              # the wall between the lobby and the restaurant
	var arch := Vector2(0.3, 3.5)  # the archway through it, along z
	# --- The lobby -----------------------------------------------------------
	var mid := (-hw + wall_x) * 0.5
	_rug(Vector3(0, 0, 1.6), Vector2(2.2, 9.6), Color(0.5, 0.17, 0.17))
	var desk := Vector3(-1.6, 0, -hd + 1.6)
	_counter(desk, 0.0, 4.6, Color(0.3, 0.2, 0.14), Color(0.25, 0.3, 0.28), 0.75)
	_mb.mat = Tex.S_WOOD
	for i in 6:
		_box(desk + Vector3(-1.9 + i * 0.76, 0.5, 0.385), Vector3(0.6, 0.7, 0.02), Color(0.4, 0.28, 0.2), MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_METAL
	_mb.add_cylinder(Building._at(desk + Vector3(1.2, 1.06, 0.1)), 0.07, 0.02, 0.07, 8, VenueDesign.BRASS)
	_art("office_computer", desk + Vector3(-1.4, 1.06, 0), 0, Vector3(0.5, 0.4, 0.54))
	_pendant(desk + Vector3(-1.2, 2.5, 0.1), VenueDesign.ENAMEL.lightened(0.15), 0.26)
	_pendant(desk + Vector3(1.2, 2.5, 0.1), VenueDesign.ENAMEL.lightened(0.15), 0.26)
	# The key rack and the hotel's name behind the desk.
	var rack := Building._wall(Vector3(desk.x, 1.75, -hd + 0.02), Vector3.BACK)
	_mb.mat = Tex.S_WOOD
	_lbox(rack, Vector3(0, 0, 0.02), Vector3(2.6, 1.0, 0.04), WOOD_DARK, MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_PLAIN
	for r in 3:
		for c in 8:
			_lbox(rack, Vector3(-1.05 + c * 0.3, 0.3 - r * 0.3, 0.05), Vector3(0.05, 0.14, 0.02), VenueDesign.BRASS if (r * 3 + c) % 4 != 0 else WOOD, MeshBuilder.NO_BACK)
	_caption("RECEPTION", Vector3(desk.x, 2.75, -hd + 0.07), 2.2, 0, 0.16)
	_add_staff(desk + Vector3(0, 0, -0.8), 0.0)
	# The lifts, right of the desk.
	for x: float in [1.5, 2.75]:
		var door := Building._wall(Vector3(x, 0, -hd + 0.02), Vector3.BACK)
		_mb.mat = Tex.S_WOOD
		_lbox(door, Vector3(0, 1.15, 0.02), Vector3(1.16, 2.3, 0.05), WOOD_DARK, MeshBuilder.NO_BACK | MeshBuilder.NO_BOTTOM)
		_mb.mat = Tex.S_METAL
		_lbox(door, Vector3(0, 1.06, 0.045), Vector3(0.96, 2.1, 0.03), VenueDesign.BRASS.darkened(0.12), MeshBuilder.NO_BACK | MeshBuilder.NO_BOTTOM)
		_lbox(door, Vector3(0, 1.05, 0.065), Vector3(0.025, 2.08, 0.02), Color(0.2, 0.17, 0.12), MeshBuilder.NO_BACK)
		_mb.mat = Tex.S_PLAIN
		_lbox(door, Vector3(0, 2.46, 0.05), Vector3(0.46, 0.13, 0.03), Color(1.5, 1.2, 0.6), MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_METAL
	_box(Vector3(2.125, 1.2, -hd + 0.04), Vector3(0.1, 0.2, 0.04), VenueDesign.BRASS)
	lift = Vector3(2.1, 0, -hd + 0.75)
	uses.append({"at": Vector3(2.1, 0, -hd + 0.5), "prompt": "go up to a room and sleep until morning", "do": "sleep", "reach": 1.5})
	_caption("ROOMS", Vector3(2.125, 2.78, -hd + 0.07), 1.2, 0, 0.13)
	# A luggage trolley by the desk.
	var trolley := Vector3(-4.9, 0, -hd + 2.4)
	_mb.mat = Tex.S_METAL
	_box(trolley + Vector3(0, 0.16, 0), Vector3(1.0, 0.06, 0.6), VenueDesign.BRASS)
	for s: float in [-1.0, 1.0]:
		_box(trolley + Vector3(s * 0.47, 0.95, 0), Vector3(0.04, 1.6, 0.04), VenueDesign.BRASS, MeshBuilder.NO_BOTTOM)
	_box(trolley + Vector3(0, 1.74, 0), Vector3(0.98, 0.04, 0.04), VenueDesign.BRASS)
	_mb.mat = Tex.S_CANVAS
	_box(trolley + Vector3(-0.16, 0.42, 0), Vector3(0.56, 0.46, 0.4), Color(0.5, 0.3, 0.2))
	_box(trolley + Vector3(0.24, 0.33, 0.02), Vector3(0.3, 0.28, 0.44), Color(0.2, 0.3, 0.42))
	_box(trolley + Vector3(-0.1, 0.74, 0), Vector3(0.44, 0.18, 0.34), Color(0.36, 0.42, 0.3))
	_block(trolley, Vector2(1.0, 0.6))
	# The lounge: sofas and armchairs round the fire on the west wall.
	var hearth := Vector3(-hw, 0, 0.6)
	_fireplace(hearth, Vector3.RIGHT)
	_picture(Vector3(-hw + 0.34, 2.75, 0.6), Vector3.RIGHT, 1.3, 0.9, Color(0.4, 0.52, 0.42))
	_rug(Vector3(-8.3, 0, 0.6), Vector2(5.0, 5.4), Color(0.2, 0.34, 0.36))
	_sofa(Vector3(-8.4, 0, -1.75), 0.0, 2.4)
	_sofa(Vector3(-8.4, 0, 2.95), PI, 2.4)
	_armchair(Vector3(-5.9, 0, -0.1), -PI * 0.5)
	_armchair(Vector3(-5.9, 0, 1.3), -PI * 0.5)
	_mb.mat = Tex.S_WOOD
	_box(Vector3(-8.4, 0.38, 0.6), Vector3(1.5, 0.07, 0.8), WOOD_DARK)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(Vector3(-8.4 + sx * 0.65, 0.17, 0.6 + sz * 0.32), Vector3(0.08, 0.35, 0.08), WOOD_DARK, MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_PLAIN
	_box(Vector3(-8.7, 0.425, 0.55), Vector3(0.34, 0.02, 0.26), PAPER)
	_mb.add_cylinder(Building._at(Vector3(-8.0, 0.415, 0.7)), 0.09, 0.07, 0.14, 8, Color(0.3, 0.45, 0.5))
	_block(Vector3(-8.4, 0, 0.6), Vector2(1.5, 0.8))
	uses.append({"at": Vector3(-7.9, 0, -0.95), "prompt": "sit down for a while", "do": "rest", "reach": 1.3})
	for x: float in [-9.1, -8.4, -7.7]:
		_place("rest", Vector3(x, 0, -1.63), 0, "sit", Vector3(x, 0, -0.85))
		_place("rest", Vector3(x, 0, 2.83), PI, "sit", Vector3(x, 0, 2.05))
	for z: float in [-0.1, 1.3]:
		_place("rest", Vector3(-5.86, 0, z), -PI * 0.5, "sit", Vector3(-6.75, 0, z))
	# A side table with a lamp, bookshelves and a writing desk on the back wall.
	_shelf(Vector3(-9.6, 0, -hd + 0.25), 0.0, 3.2, 2.3, [Color(0.5, 0.2, 0.18), Color(0.22, 0.34, 0.3), Color(0.7, 0.6, 0.4), Color(0.24, 0.28, 0.42)], WOOD_DARK, 0.36)
	_desk(Vector3(-6.6, 0, -hd + 0.6), PI, false)
	_chair(Vector3(-6.6, 0, -hd + 1.3), PI)
	# Posts carry the ceiling beams; a chandelier hangs over the way in.
	for x: float in [-4.0, 3.0]:
		for z: float in [-2.4, 3.4]:
			if x < 0.0 or z < 0.0:
				_post(Vector3(x, 0, z))
	_mb.mat = Tex.S_WOOD
	for z: float in [-2.4, 3.4]:
		_box(Vector3(mid, height - 0.16, z), Vector3(wall_x + hw, 0.3, 0.24), WOOD_DARK, MeshBuilder.NO_TOP)
	_chandelier(Vector3(0, 2.85, 1.2), 1.0)
	_pendant(Vector3(-8.4, 2.6, 0.6), Color(0.8, 0.5, 0.26), 0.42)
	_plant(Vector3(-hw + 0.55, 0, hd - 0.55), 1.9)
	_plant(Vector3(wall_x - 0.6, 0, hd - 0.55), 1.9)
	_plant(Vector3(-hw + 0.55, 0, -hd + 0.55), 1.7)
	_plant(Vector3(-1.7, 0, hd - 0.5), 1.3)
	_plant(Vector3(1.7, 0, hd - 0.5), 1.3)
	_picture(Vector3(-hw, 2.1, -3.6), Vector3.RIGHT, 1.5, 1.0, Color(0.35, 0.5, 0.62))
	_picture(Vector3(-hw, 2.1, 4.6), Vector3.RIGHT, 1.1, 1.4, Color(0.74, 0.62, 0.42), Tex.SIGN_DINO)
	for x: float in [-9.0, -5.2, 2.6]:
		_window(Vector3(x, 2.0, hd), Vector3.FORWARD, 2.0, 1.7)
	Building._bench(_mb, Vector3(-4.2, 0, hd - 0.45), PI)
	_block(Vector3(-4.2, 0, hd - 0.45), Vector2(1.5, 0.6))
	for x: float in [-0.9, 0.0, 0.9]:
		_place("shelter", Vector3(x - 2.6, 0, 4.3), PI * 0.5)
	# --- The wall and its archway ---------------------------------------------
	var cream := VenueDesign.PLASTER
	_partition(Vector3(wall_x, 0, -hd), Vector3(wall_x, 0, arch.x), cream)
	_partition(Vector3(wall_x, 0, arch.y), Vector3(wall_x, 0, hd), cream)
	_partition(Vector3(wall_x, 0, arch.x), Vector3(wall_x, 0, arch.y), cream, 2.7)
	_mb.mat = Tex.S_WOOD
	for z: float in [arch.x, arch.y]:
		_box(Vector3(wall_x, 1.35, z), Vector3(0.34, 2.7, 0.2), WOOD_DARK, MeshBuilder.NO_BOTTOM)
	_box(Vector3(wall_x, 2.78, (arch.x + arch.y) * 0.5), Vector3(0.36, 0.2, arch.y - arch.x + 0.4), WOOD_DARK)
	_caption("THE TERRACE ROOM", Vector3(wall_x - 0.14, 3.25, (arch.x + arch.y) * 0.5), 3.0, -PI * 0.5, 0.2)
	_picture(Vector3(wall_x - 0.1, 1.9, -2.4), Vector3.LEFT, 0.7, 0.95, PAPER, Tex.SIGN_FOOD)
	# --- The restaurant ---------------------------------------------------------
	var east := (wall_x + hw) * 0.5
	var wide := hw - wall_x - 0.1
	_mb.mat = Tex.S_WOOD
	_mb.quad(Vector3(wall_x + 0.1, 0.006, -hd), Vector3(hw, 0.006, -hd), Vector3(hw, 0.006, hd), Vector3(wall_x + 0.1, 0.006, hd), Color(0.5, 0.36, 0.26), Vector3.UP)
	# Green paneling up to the rail, on the three outer walls and the partition.
	_mb.mat = Tex.S_WOOD
	_box(Vector3(east, 0.5, -hd + 0.03), Vector3(wide, 1.0, 0.06), VenueDesign.ENAMEL, MeshBuilder.NO_BACK | MeshBuilder.NO_BOTTOM)
	_box(Vector3(east, 0.5, hd - 0.03), Vector3(wide, 1.0, 0.06), VenueDesign.ENAMEL, MeshBuilder.NO_BOTTOM)
	_box(Vector3(hw - 0.03, 0.5, 0), Vector3(0.06, 1.0, hd * 2.0), VenueDesign.ENAMEL, MeshBuilder.NO_BOTTOM)
	_box(Vector3(east, 1.02, -hd + 0.05), Vector3(wide, 0.06, 0.1), VenueDesign.BRASS.darkened(0.25))
	_box(Vector3(hw - 0.05, 1.02, 0), Vector3(0.1, 0.06, hd * 2.0), VenueDesign.BRASS.darkened(0.25))
	var cloth := Color(0.9, 0.87, 0.8)
	for x: float in [6.3, 9.7]:
		for z: float in [-2.6, 0.9, 4.4]:
			_dining(Vector3(x, 0, z), 4, cloth)
			_pendant(Vector3(x, 2.35, z))
	# The bar and the pass to the kitchen across the back.
	var bar := Vector3(east, 0, -hd + 1.7)
	_counter(bar, 0, 5.2, VenueDesign.ENAMEL, Color(0.3, 0.22, 0.16))
	_till(bar + Vector3(2.0, 1.06, 0), PI)
	_mb.mat = Tex.S_METAL
	for i in 4:
		_mb.add_cylinder(Building._at(bar + Vector3(-2.0 + i * 0.5, 1.06, 0.05)), 0.12, 0.12, 0.03, 8, WHITE)
	_box(bar + Vector3(0, 0.3, 0.44), Vector3(5.0, 0.04, 0.04), VenueDesign.BRASS)
	_shelf(Vector3(east + 1.3, 0, -hd + 0.22), 0.0, 2.6, 2.3, [Color(0.3, 0.5, 0.3), Color(0.6, 0.3, 0.15), Color(0.8, 0.75, 0.5), Color(0.5, 0.15, 0.2)], WOOD_DARK, 0.32)
	var pass_xf := Building._wall(Vector3(east - 1.6, 1.6, -hd + 0.02), Vector3.BACK)
	_mb.mat = Tex.S_PLAIN
	_lbox(pass_xf, Vector3(0, 0, 0.02), Vector3(1.9, 0.9, 0.03), Color(0.16, 0.15, 0.14), MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_METAL
	_lbox(pass_xf, Vector3(0, -0.47, 0.12), Vector3(2.1, 0.06, 0.24), STEEL)
	_lbox(pass_xf, Vector3(0, 0.35, 0.1), Vector3(1.9, 0.04, 0.04), STEEL)
	for i in 3:
		_mb.add_cylinder(pass_xf * Building._at(Vector3(-0.55 + i * 0.55, 0.22, 0.1)), 0.11, 0.04, 0.12, 8, Color(1.6, 0.9, 0.4))
	_add_staff(bar + Vector3(0.6, 0, -0.85), 0, "Restaurant host", "", "restaurant")
	_add_staff(Vector3(wall_x + 1.0, 0, -1.2), PI * 0.5, "Waiter", "Waitress", "restaurant")
	# A dresser of plates, pictures, plants and tall windows.
	_shelf(Vector3(wall_x + 0.32, 0, -4.2), PI * 0.5, 2.4, 2.1, [WHITE, VenueDesign.BRASS, Color(0.8, 0.84, 0.86)], WOOD_DARK)
	for z: float in [-3.4, 0.9]:
		_window(Vector3(hw, 2.0, z), Vector3.LEFT, 2.2, 1.7)
	for x: float in [6.3, 9.7]:
		_window(Vector3(x, 2.0, hd), Vector3.FORWARD, 2.0, 1.7)
	_picture(Vector3(wall_x + 0.11, 2.0, 5.2), Vector3.RIGHT, 1.3, 0.9, Color(0.62, 0.4, 0.3))
	_plant(Vector3(hw - 0.55, 0, hd - 0.55), 1.7)
	_plant(Vector3(hw - 0.55, 0, -hd + 0.55), 1.7)
	_plant(Vector3(wall_x + 0.6, 0, hd - 0.55), 1.5)
	_washroom(Vector3(hw - 0.02, 0, 2.9), Vector3.LEFT)


## Fossil Lab: benches with bones and microscopes, specimen drawers, a terminal.
func _room_lab() -> void:
	var hw := half.x
	var hd := half.y
	_bench(Vector3(-0.8, 0, -0.9), 0.0, 3.2, Color(0.82, 0.84, 0.86), 1.0, Tex.S_PLAIN)
	_mb.mat = Tex.S_STONE
	_box(Vector3(-1.5, 0.95, -0.9), Vector3(0.9, 0.08, 0.6), Color(0.58, 0.5, 0.4))
	_mb.mat = Tex.S_PLAIN
	for i in 4:
		_mb.add_beam(Vector3(-1.8 + i * 0.2, 1.01, -1.1), Vector3(-1.75 + i * 0.2, 1.01, -0.7), 0.05, 0.04, BONE)
	_art("fossil_skull", Vector3(-1.5, 1.03, -0.9), -0.15, Vector3(0.68, 0.39, 0.46))
	_microscope(Vector3(-0.3, 0.915, -1.0))
	_box(Vector3(0.4, 0.93, -0.8), Vector3(0.4, 0.03, 0.3), Color(0.9, 0.9, 0.85))
	# Trays of fossils waiting: as many as the lab really has (up to eight).
	var res: Research = Game.research
	var waiting := mini(8, res.fossils_waiting()) if res != null else 3
	_shelf(Vector3(-hw + 0.25, 0, -0.8), PI * 0.5, 2.6, 2.0, [], Color(0.75, 0.77, 0.8), 0.46)
	_mb.mat = Tex.S_PLAIN
	for i in waiting:
		var at := Vector3(-hw + 0.28, 0.14 + (i / 2) * 0.47, -1.5 + (i % 2) * 1.3)
		_box(at + Vector3(0, 0.04, 0), Vector3(0.36, 0.06, 0.8), Color(0.55, 0.45, 0.32), MeshBuilder.NO_BOTTOM)
		_mb.add_beam(at + Vector3(0, 0.1, -0.25), at + Vector3(0.05, 0.1, 0.2), 0.07, 0.05, BONE)
	_bench(Vector3(1.6, 0, -hd + 0.45), 0.0, 3.4, Color(0.82, 0.84, 0.86), 0.75, Tex.S_PLAIN)
	_art("office_computer", Vector3(0.6, 0.915, -hd + 0.5), 0)
	_microscope(Vector3(1.6, 0.915, -hd + 0.45))
	_mb.mat = Tex.S_GLASS
	for i in 4:
		_mb.add_cylinder(Building._at(Vector3(2.3 + i * 0.22, 0.915, -hd + 0.4)), 0.05, 0.035, 0.2 + 0.05 * (i % 2), 6, [Color(0.4, 0.75, 0.6), Color(0.8, 0.6, 0.3), Color(0.5, 0.6, 0.9)][i % 3])
	_cabinet(Vector3(hw - 0.28, 0, 0.6), -PI * 0.5, 1.8, 1.3, Color(0.72, 0.74, 0.78), 3, 0.5)
	_add_staff(Vector3(-1.4, 0, -0.05), PI)
	_add_staff(Vector3(1.9, 0, -hd + 1.2), PI, "Lab assistant")
	_board(Vector3(hw, 1.8, -1.6), Vector3.LEFT, 1.6, 1.0, Color(0.95, 0.95, 0.93))
	_picture(Vector3(-2.2, 1.9, hd), Vector3.FORWARD, 0.9, 1.2, Color(0.85, 0.8, 0.62))
	_picture(Vector3(-2.0, 2.0, -hd), Vector3.BACK, 0.7, 0.7, Color(0.75, 0.8, 0.85), Tex.SIGN_BONE)
	_window(Vector3(2.2, 1.9, hd), Vector3.FORWARD, 1.6, 1.0)


func _microscope(p: Vector3) -> void:
	_mb.mat = Tex.S_METAL
	_box(p + Vector3(0, 0.02, 0), Vector3(0.18, 0.04, 0.24), Color(0.2, 0.2, 0.22), MeshBuilder.NO_BOTTOM)
	_mb.add_beam(p + Vector3(0, 0.04, -0.08), p + Vector3(0, 0.34, -0.02), 0.05, 0.05, Color(0.85, 0.85, 0.82))
	_box(p + Vector3(0, 0.12, 0.02), Vector3(0.15, 0.014, 0.14), Palette.SLATE)
	var tube := Transform3D(Basis(Vector3.RIGHT, -0.48), p + Vector3(0, 0.17, 0.046))
	_mb.add_cylinder(tube, 0.023, 0.042, 0.22, 10, Palette.DEEP_TEAL)
	_mb.add_cylinder(tube * Building._at(Vector3.UP * 0.22), 0.028, 0.028, 0.054, 10, Palette.CHARCOAL)
	_mb.add_cylinder(tube * Building._at(Vector3.UP * 0.045), 0.034, 0.036, 0.017, 10, Palette.BRASS)
	_mb.add_cylinder(Transform3D(Basis(Vector3.BACK, PI / 2), p + Vector3(0.053, 0.24, -0.044)), 0.033, 0.033, 0.106, 12, STEEL)


## Hatchery: a row of incubators with the eggs really being hatched, heat
## lamps, a record desk and a brooder pen.
func _room_hatchery() -> void:
	var hw := half.x
	var hd := half.y
	var res: Research = Game.research
	var eggs := res.eggs.size() if res != null else 1
	for i in 4:
		_incubator(Vector3(-hw + 1.1 + i * 1.6, 0, -hd + 0.7), i < eggs)
	_desk(Vector3(hw - 1.1, 0, 1.3), PI, true)
	_chair(Vector3(hw - 1.1, 0, 2.0), PI)
	_board(Vector3(hw, 1.8, -0.6), Vector3.LEFT, 1.6, 1.0, Color(0.95, 0.95, 0.93))
	# The brooder: a low pen with straw and a lamp, for the newly hatched.
	_mb.mat = Tex.S_WOOD
	var pen := Vector3(-hw + 1.3, 0, 1.4)
	for s: float in [-1.0, 1.0]:
		_box(pen + Vector3(s * 1.0, 0.3, 0), Vector3(0.05, 0.6, 1.8), WOOD, MeshBuilder.NO_BOTTOM)
		_box(pen + Vector3(0, 0.3, s * 0.9), Vector3(2.0, 0.6, 0.05), WOOD, MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_THATCH
	_box(pen + Vector3(0, 0.04, 0), Vector3(1.9, 0.08, 1.7), Color(0.78, 0.66, 0.38), MeshBuilder.NO_BOTTOM)
	_block(pen, Vector2(2.05, 1.85))
	var young := mini(3, res.hatchlings.size()) if res != null else 0
	_mb.mat = Tex.S_PLAIN
	for i in young:
		var at := pen + Vector3(-0.5 + i * 0.5, 0.08, -0.2 + (i % 2) * 0.4)
		_hatchling(at, Palette.OLIVE, 0.32 * (i - 1))
	_mb.mat = Tex.S_METAL
	_mb.add_beam(pen + Vector3(0, height, 0), pen + Vector3(0, 1.5, 0), 0.03, 0.03, STEEL)
	_mb.add_cylinder(Building._at(pen + Vector3(0, 1.32, 0)), 0.26, 0.08, 0.2, 8, Color(0.75, 0.2, 0.15))
	_mb.mat = Tex.S_PLAIN
	_mb.add_cylinder(Building._at(pen + Vector3(0, 1.3, 0)), 0.2, 0.2, 0.02, 8, Color(1.7, 1.2, 0.6))
	_add_staff(Vector3(0.3, 0, -1.1), PI)
	_picture(Vector3(1.4, 2.1, -hd), Vector3.BACK, 0.7, 0.5, WOOD_DARK, Tex.SIGN_EGG)
	_cabinet(Vector3(hw - 0.28, 0, -1.6), -PI * 0.5, 1.2, 1.9, Color(0.86, 0.86, 0.8), 2, 0.5)
	_window(Vector3(-2.2, 1.9, hd), Vector3.FORWARD, 1.5, 1.0)


## An incubator: a cabinet with a warm glass box on top, and an egg if `full`.
func _incubator(p: Vector3, full: bool) -> void:
	_mb.mat = Tex.S_METAL
	_box(p + Vector3(0, 0.45, 0), Vector3(1.2, 0.9, 0.8), Palette.SAGE_ROOF, MeshBuilder.NO_BOTTOM)
	_box(p + Vector3(0, 0.64, 0.399), Vector3(1.14, 0.31, 0.009), Palette.DEEP_TEAL, MeshBuilder.NO_BACK)
	_box(p + Vector3(0, 0.86, 0), Vector3(1.23, 0.07, 0.83), Palette.BRASS)
	_box(p + Vector3(0, 0.26, 0.401), Vector3(1.09, 0.36, 0.026), Palette.LIMESTONE, MeshBuilder.NO_BACK)
	_box(p + Vector3(0, 0.35, 0.43), Vector3(0.32, 0.024, 0.05), STEEL)
	for j in 4:
		_box(p + Vector3(0, 0.14 + j * 0.038, 0.416), Vector3(0.76, 0.014, 0.006), Palette.SLATE, MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_PLAIN
	_box(p + Vector3(-0.3, 0.62, 0.405), Vector3(0.3, 0.14, 0.01), Color(0.25, 0.8, 0.45) if full else Color(0.25, 0.3, 0.28))
	for i in 3:
		var dial := Transform3D(Basis(Vector3.RIGHT, PI / 2), p + Vector3(0.1 + i * 0.16, 0.62, 0.405))
		_mb.add_cylinder(dial, 0.056, 0.048, 0.032, 12, STEEL)
		_mb.add_cylinder(dial * Building._at(Vector3.UP * 0.032), 0.04, 0.04, 0.007, 12, [Palette.MADDER, Palette.OCHRE_LIGHT, Palette.JADE][i])
	_mb.mat = Tex.S_THATCH
	_box(p + Vector3(0, 0.93, 0), Vector3(1.0, 0.06, 0.62), Color(0.76, 0.66, 0.4))
	if full:
		_mb.mat = Tex.S_PLAIN
		_mb.add_sphere(Building._at(p + Vector3(0, 1.14, 0)), Vector3(0.17, 0.23, 0.17), 8, 5, Color(0.9, 0.87, 0.74))
		_box(p + Vector3(0, 1.48, 0), Vector3(0.3, 0.02, 0.2), Color(1.7, 1.25, 0.7))
	_glass_frame(p + Vector3(0, 0.96, 0), Vector3(1.04, 0.54, 0.66))
	_mb.mat = Tex.S_METAL
	_box(p + Vector3(0, 1.52, 0), Vector3(1.1, 0.05, 0.72), Color(0.6, 0.6, 0.58))
	_box(p + Vector3(0, 1.23, -0.34), Vector3(1.04, 0.54, 0.02), Color(0.5, 0.5, 0.48))
	_block(p, Vector2(1.2, 0.8))


## R&D Workshop: drawing boards, blueprints, a prototype on the bench.
func _room_rd() -> void:
	var hw := half.x
	var hd := half.y
	for x: float in [-2.8, -1.0]:
		_drawing_board(Vector3(x, 0, -hd + 0.9))
	_bench(Vector3(2.2, 0, -0.3), 0.0, 3.0, WOOD, 1.1)
	# The prototype: a fence post with its insulators and a coil of wire.
	_mb.mat = Tex.S_METAL
	_box(Vector3(1.6, 1.35, -0.3), Vector3(0.12, 0.9, 0.12), Color(0.3, 0.32, 0.34))
	for i in 3:
		_box(Vector3(1.6, 1.1 + i * 0.28, -0.3), Vector3(0.3, 0.05, 0.05), Color(0.85, 0.6, 0.15))
	_mb.add_cylinder(Building._at(Vector3(2.6, 0.915, -0.3)), 0.2, 0.2, 0.1, 10, Color(0.7, 0.45, 0.2))
	_box(Vector3(3.2, 0.96, -0.2), Vector3(0.3, 0.1, 0.2), Color(0.7, 0.2, 0.15))
	for i in 3:
		var plan := Building._at(Vector3(-2.6 + i * 1.5, 2.0, -hd + 0.04))
		_mb.mat = Tex.S_WOOD
		_lbox(plan, Vector3.ZERO, Vector3(1.24, 0.9, 0.045), WOOD_DARK, MeshBuilder.NO_BACK)
		_mb.mat = Tex.S_PLAIN
		_lbox(plan, Vector3(0, 0, 0.025), Vector3(1.16, 0.82, 0.012), Palette.SEA_TRIM, MeshBuilder.NO_BACK)
		# Elevations of three truss spans in white ink.
		for j in 4 + i:
			var a := Vector3(-0.48 + j * 0.96 / (4 + i), -0.15, 0.035)
			var b := a + Vector3.RIGHT * 0.96 / (4 + i)
			var peak := (a + b) * 0.5 + Vector3.UP * (0.22 + i * 0.06)
			_mb.add_bar(plan * a, plan * peak, 0.012, 0.006, PAPER)
			_mb.add_bar(plan * b, plan * peak, 0.012, 0.006, PAPER)
		for y: float in [-0.15, 0.07 + i * 0.06]:
			_lbox(plan, Vector3(0, y, 0.036), Vector3(1, 0.014, 0.004), PAPER, MeshBuilder.NO_BACK)
		_lbox(plan, Vector3(0.32, -0.31, 0.036), Vector3(0.39, 0.09, 0.005), Palette.SKY_MID, MeshBuilder.NO_BACK)
	_tool_board(Vector3(hw, 1.6, -0.4), Vector3.LEFT, 2.4)
	_cabinet(Vector3(hw - 0.3, 0, 1.9), -PI * 0.5, 1.2, 1.1, Color(0.7, 0.2, 0.16), 3, 0.55)
	_shelf(Vector3(-hw + 0.22, 0, 0.6), PI * 0.5, 2.2, 2.0, [Color(0.3, 0.36, 0.5), Color(0.6, 0.6, 0.58), Color(0.74, 0.48, 0.16)], STEEL)
	_crate(Vector3(-hw + 0.5, 0, 2.4), 0.7)
	_add_staff(Vector3(-1.8, 0, -hd + 1.9), PI)
	_add_staff(Vector3(2.0, 0, 0.8), PI, "Draftsman", "Draftswoman")
	_window(Vector3(2.6, 2.0, hd), Vector3.FORWARD, 1.8, 1.1)
	_window(Vector3(-2.6, 2.0, hd), Vector3.FORWARD, 1.8, 1.1)


func _drawing_board(p: Vector3) -> void:
	_mb.mat = Tex.S_METAL
	for s: float in [-1.0, 1.0]:
		_box(p + Vector3(s * 0.5, 0.45, 0), Vector3(0.05, 0.9, 0.5), STEEL, MeshBuilder.NO_BOTTOM)
	var top := Transform3D(Basis(Vector3.RIGHT, 0.5), p + Vector3(0, 1.05, 0))
	_mb.mat = Tex.S_WOOD
	_mb.add_box(top, Vector3(1.3, 0.04, 0.9), WOOD.lightened(0.2))
	_mb.mat = Tex.S_PLAIN
	_mb.add_box(top * Building._at(Vector3(0, 0.025, 0)), Vector3(1.1, 0.008, 0.75), Color(0.75, 0.84, 0.95))
	_mb.add_box(top * Building._at(Vector3(0, 0.04, 0.1)), Vector3(1.2, 0.015, 0.05), Color(0.2, 0.2, 0.22))
	_block(p, Vector2(1.3, 0.8))


## Ranger Station: the map table, the radio desk, the dart rifles, lockers.
func _room_ranger() -> void:
	var hw := half.x
	var hd := half.y
	# Lay the framed island survey flat, face up.
	var table := Vector3(-0.4, 0, -0.4)
	_mb.mat = Tex.S_WOOD
	_box(table + Vector3.UP * 0.42, Vector3(2.0, 0.84, 1.3), WOOD_DARK, MeshBuilder.NO_BOTTOM)
	_block(table, Vector2(2.0, 1.3))
	_art("island_map", table + Vector3(0, 0.864, 0.55), 0, Vector3(1.86, 1.1, 0.05), -PI * 0.5)
	_mb.mat = Tex.S_METAL
	for i in 4:
		var pin := Vector3(-1.0 + i * 0.4, 0.885, -0.7 + (i % 2) * 0.5)
		_mb.add_cylinder(Building._at(pin), 0.007, 0.007, 0.065, 6, Palette.BRASS)
		_mb.add_sphere(Building._at(pin + Vector3.UP * 0.065), Vector3.ONE * 0.026, 8, 4, Palette.MADDER if i % 2 else Palette.JADE)
	_desk(Vector3(hw - 1.1, 0, -hd + 0.6), 0.0, false)
	# The radio set.
	_mb.mat = Tex.S_METAL
	_box(Vector3(hw - 0.8, 0.95, -hd + 0.45), Vector3(0.6, 0.36, 0.3), Color(0.24, 0.28, 0.24))
	_mb.mat = Tex.S_PLAIN
	_box(Vector3(hw - 0.9, 1.0, -hd + 0.605), Vector3(0.2, 0.12, 0.01), Color(0.9, 0.8, 0.4))
	_mb.add_beam(Vector3(hw - 0.55, 1.13, -hd + 0.45), Vector3(hw - 0.55, 1.9, -hd + 0.4), 0.015, 0.015, STEEL)
	# Dart rifles in a rack, lockers, a notice board.
	var rack := Building._wall(Vector3(-hw + 0.02, 1.5, -1.4), Vector3.RIGHT)
	_mb.mat = Tex.S_WOOD
	_lbox(rack, Vector3(0, 0, 0.03), Vector3(1.8, 1.0, 0.05), WOOD, MeshBuilder.NO_BACK)
	for i in 3:
		_mb.mat = Tex.S_WOOD
		_lbox(rack, Vector3(-0.3, 0.3 - i * 0.3, 0.08), Vector3(0.5, 0.09, 0.05), WOOD_DARK, MeshBuilder.NO_BACK)
		_mb.mat = Tex.S_METAL
		_lbox(rack, Vector3(0.35, 0.32 - i * 0.3, 0.08), Vector3(0.9, 0.04, 0.04), Color(0.2, 0.2, 0.22), MeshBuilder.NO_BACK)
	_cabinet(Vector3(-hw + 0.28, 0, 1.4), PI * 0.5, 1.8, 1.9, Color(0.3, 0.4, 0.28), 3, 0.5)
	_board(Vector3(-1.2, 1.8, -hd), Vector3.BACK, 1.8, 1.0)
	_picture(Vector3(hw, 1.9, 0.6), Vector3.LEFT, 1.4, 1.0, Color(0.55, 0.66, 0.45))
	_add_staff(Vector3(hw - 1.6, 0, -hd + 1.4), PI * 0.8)
	_crate(Vector3(hw - 0.55, 0, 2.2), 0.7)
	_window(Vector3(1.9, 1.9, hd), Vector3.FORWARD, 1.4, 0.9)


## Cleaning Hut: shelves of supplies, brooms and mops, sacks, a little desk.
func _room_store() -> void:
	var hw := half.x
	var hd := half.y
	var goods := [Color(0.3, 0.55, 0.85), Color(0.95, 0.9, 0.4), Color(0.9, 0.9, 0.9), Color(0.3, 0.7, 0.45)]
	_shelf(Vector3(-0.9, 0, -hd + 0.24), 0.0, 3.0, 2.1, goods, STEEL, 0.44)
	_shelf(Vector3(-hw + 0.24, 0, 0.2), PI * 0.5, 2.0, 2.1, goods, STEEL, 0.44)
	for i in 3:
		_handle(Vector3(hw - 0.3, 0, -hd + 0.4 + i * 0.35), Vector3(0.12, 0, 0), [Color(0.8, 0.6, 0.3), Color(0.85, 0.85, 0.8), Color(0.3, 0.5, 0.8)][i])
	_mb.mat = Tex.S_PLAIN
	for i in 2:
		_mb.add_cylinder(Building._at(Vector3(hw - 0.5, 0, 0.0 + i * 0.6)), 0.24, 0.28, 0.8, 8, Building.PARK_GREEN)
		_block(Vector3(hw - 0.5, 0, 0.0 + i * 0.6), Vector2(0.5, 0.5))
	_mb.mat = Tex.S_PLAIN
	_mb.add_sphere(Building._at(Vector3(-hw + 0.5, 0.25, 1.9)), Vector3(0.34, 0.3, 0.3), 6, 4, Color(0.16, 0.16, 0.18))
	_mb.add_sphere(Building._at(Vector3(-hw + 1.0, 0.22, 2.1)), Vector3(0.3, 0.26, 0.28), 6, 4, Color(0.16, 0.16, 0.18))
	_block(Vector3(-hw + 0.7, 0, 2.0), Vector2(1.1, 0.7))
	_desk(Vector3(hw - 0.95, 0, 1.75), -PI * 0.5, false)
	_board(Vector3(hw, 1.8, 1.2), Vector3.LEFT, 1.2, 0.8)
	_add_staff(Vector3(-0.5, 0, -1.2), 0.0)
	_window(Vector3(-1.6, 2.0, hd), Vector3.FORWARD, 1.0, 0.7)


## Bus Depot: the dispatcher's desk under the route board, keys, spare wheels, fuel.
func _room_depot() -> void:
	var hw := half.x
	var hd := half.y
	_desk(Vector3(-1.5, 0, -hd + 1.3), 0.0, true)
	_chair(Vector3(-1.5, 0, -hd + 0.6), 0.0)
	# The route board: a line with a dot per stop the bus really serves.
	var st: Staff = Game.staff
	var line: BusLines.Line = st.bus.line_of_depot(building) if st != null else null
	var stops := clampi(line.stops.size() if line != null else 0, 0, 8)
	var board := Building._wall(Vector3(-1.5, 2.0, -hd + 0.02), Vector3.BACK)
	_mb.mat = Tex.S_PLAIN
	_lbox(board, Vector3(0, 0, 0.02), Vector3(3.0, 1.1, 0.03), Color(0.95, 0.95, 0.92), MeshBuilder.NO_BACK)
	_lbox(board, Vector3(0, 0, 0.04), Vector3(2.6, 0.05, 0.01), Color(0.2, 0.45, 0.75), MeshBuilder.NO_BACK)
	for i in stops:
		_lbox(board, Vector3(-1.2 + i * 2.4 / maxf(1.0, stops - 1.0), 0, 0.05), Vector3(0.14, 0.14, 0.01), Color(0.85, 0.2, 0.15), MeshBuilder.NO_BACK)
	# The key board.
	var keys := Building._wall(Vector3(hw - 0.02, 1.6, -1.4), Vector3.LEFT)
	_mb.mat = Tex.S_WOOD
	_lbox(keys, Vector3(0, 0, 0.02), Vector3(0.9, 0.6, 0.03), WOOD_DARK, MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_PLAIN
	for i in 5:
		_key_hook(keys, Vector3(-0.3 + i * 0.15, 0.05, 0.045), Palette.BRASS)
	# Spare wheels, fuel cans, a bench for the drivers.
	_mb.mat = Tex.S_PLAIN
	for i in 3:
		_mb.add_cylinder(Building._at(Vector3(hw - 0.7, 0.0 + i * 0.3, 1.4)), 0.5, 0.5, 0.28, 12, Color(0.12, 0.12, 0.13))
	_block(Vector3(hw - 0.7, 0, 1.4), Vector2(1.0, 1.0))
	_drum(Vector3(hw - 0.5, 0, -0.2), Color(0.75, 0.2, 0.15))
	_drum(Vector3(hw - 1.1, 0, -0.35), Color(0.2, 0.4, 0.66))
	Building._bench(_mb, Vector3(-hw + 0.5, 0, 0.8), PI * 0.5)
	_block(Vector3(-hw + 0.5, 0, 0.8), Vector2(0.6, 1.5))
	_cabinet(Vector3(1.4, 0, -hd + 0.28), 0.0, 1.6, 1.9, Color(0.2, 0.4, 0.66), 3, 0.5)
	_picture(Vector3(-hw, 1.9, -1.2), Vector3.RIGHT, 0.8, 0.8, Color(0.2, 0.45, 0.75), Tex.SIGN_BUS)
	_add_staff(Vector3(-0.2, 0, -hd + 1.8), PI * 0.9)
	_window(Vector3(2.4, 2.0, hd), Vector3.FORWARD, 1.6, 1.0)
	_window(Vector3(-2.4, 2.0, hd), Vector3.FORWARD, 1.6, 1.0)


## Maintenance Workshop: benches, a tool wall, a fence panel on trestles, drums and crates.
func _room_workshop() -> void:
	var hw := half.x
	var hd := half.y
	_bench(Vector3(-1.6, 0, -hd + 0.5), 0.0, 3.6, WOOD)
	_tool_board(Vector3(-1.6, 1.75, -hd), Vector3.BACK, 3.2)
	_mb.mat = Tex.S_METAL
	_box(Vector3(-2.8, 1.0, -hd + 0.5), Vector3(0.3, 0.16, 0.2), Color(0.3, 0.36, 0.5))
	_box(Vector3(-0.4, 0.98, -hd + 0.5), Vector3(0.5, 0.12, 0.3), Color(0.7, 0.2, 0.15))
	# The job in hand: a length of fence across two trestles.
	for x: float in [0.4, 2.4]:
		_mb.mat = Tex.S_WOOD
		_box(Vector3(x, 0.4, 0.4), Vector3(0.1, 0.8, 1.0), WOOD, MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_METAL
	for z: float in [0.1, 0.4, 0.7]:
		_mb.add_bar(Vector3(-0.2, 0.86, z), Vector3(3.0, 0.86, z), 0.06, 0.06, STEEL)
	for x: float in [0.0, 1.4, 2.8]:
		_box(Vector3(x, 0.86, 0.4), Vector3(0.1, 0.1, 0.9), Color(0.3, 0.32, 0.34))
	_block(Vector3(1.4, 0, 0.4), Vector2(3.2, 1.0))
	_shelf(Vector3(hw - 0.24, 0, -1.2), -PI * 0.5, 2.4, 2.2, [Color(0.3, 0.36, 0.5), Color(0.74, 0.48, 0.16), Color(0.5, 0.5, 0.5), Color(0.7, 0.2, 0.15)], STEEL, 0.46)
	_drum(Vector3(-hw + 0.5, 0, 0.6), Color(0.2, 0.4, 0.3))
	_drum(Vector3(-hw + 0.5, 0, 1.3), Color(0.74, 0.48, 0.16))
	_crate(Vector3(-hw + 0.6, 0, 2.4), 0.8)
	_crate(Vector3(hw - 0.6, 0, 2.3), 0.7, 0.3)
	# A welding set on a trolley.
	_mb.mat = Tex.S_METAL
	_mb.add_cylinder(Building._at(Vector3(hw - 0.6, 0, 0.9)), 0.14, 0.14, 1.2, 7, Color(0.2, 0.3, 0.6))
	_mb.add_cylinder(Building._at(Vector3(hw - 0.9, 0, 0.9)), 0.14, 0.14, 1.2, 7, Color(0.6, 0.15, 0.12))
	_block(Vector3(hw - 0.75, 0, 0.9), Vector2(0.6, 0.4))
	_add_staff(Vector3(-1.4, 0, -hd + 1.4), PI)
	_add_staff(Vector3(1.4, 0, 1.4), PI, "Mechanic")
	_board(Vector3(-hw, 1.8, -1.0), Vector3.RIGHT, 1.4, 0.9)
	_window(Vector3(2.6, 2.2, hd), Vector3.FORWARD, 1.8, 1.0)
	_window(Vector3(-2.6, 2.2, hd), Vector3.FORWARD, 1.8, 1.0)


## Landscaping Shed: a mower, tools on the wall, sacks of seed, a potting bench.
func _room_shed() -> void:
	var hw := half.x
	var hd := half.y
	_bench(Vector3(-0.9, 0, -hd + 0.45), 0.0, 2.6, WOOD)
	_mb.mat = Tex.S_PLAIN
	for i in 4:
		var at := Vector3(-1.8 + i * 0.5, 0.915, -hd + 0.45)
		_art("potted_palm", at, i * 2.1, Vector3(0.46, 0.5 + 0.08 * (i % 3), 0.46))
	_art("framed_painting", Vector3(-0.9, 1.54, -hd + 0.06), 0)
	_tool_board(Vector3(-hw, 1.6, -0.4), Vector3.RIGHT, 2.0)
	# The mower.
	var mower := Vector3(hw - 0.9, 0, -0.9)
	_mb.mat = Tex.S_METAL
	_box(mower + Vector3(0, 0.25, 0), Vector3(0.7, 0.26, 0.9), Color(0.75, 0.16, 0.12))
	_mb.add_cylinder(Building._at(mower + Vector3(0, 0.38, -0.1)), 0.22, 0.19, 0.18, 14, Palette.CHARCOAL)
	for i in 4:
		_mb.add_cylinder(Building._at(mower + Vector3(0, 0.406 + i * 0.034, -0.1)), 0.223, 0.223, 0.012, 14, STEEL)
	_mb.add_cylinder(Building._at(mower + Vector3(0, 0.56, -0.1)), 0.17, 0.14, 0.04, 14, Palette.MADDER)
	_mb.add_beam(mower + Vector3(-0.3, 0.3, 0.4), mower + Vector3(-0.3, 1.0, 1.0), 0.04, 0.04, STEEL)
	_mb.add_beam(mower + Vector3(0.3, 0.3, 0.4), mower + Vector3(0.3, 1.0, 1.0), 0.04, 0.04, STEEL)
	_mb.add_bar(mower + Vector3(-0.3, 1.0, 1.0), mower + Vector3(0.3, 1.0, 1.0), 0.04, 0.04, Color(0.12, 0.12, 0.13))
	_mb.mat = Tex.S_PLAIN
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_mb.add_cylinder(Transform3D(Basis(Vector3.BACK, PI * 0.5), mower + Vector3(sx * 0.36 + 0.04, 0.13, sz * 0.36)), 0.13, 0.13, 0.08, 8, Color(0.12, 0.12, 0.13))
	_block(mower + Vector3(0, 0, 0.3), Vector2(0.8, 1.6))
	# Sacks of seed and feed, a hose, rakes in the corner.
	_mb.mat = Tex.S_CANVAS
	for i in 3:
		_box(Vector3(-hw + 0.5, 0.12 + i * 0.22, 1.6 + (i % 2) * 0.06), Vector3(0.6, 0.22, 0.9), Color(0.8, 0.72, 0.52).darkened(i * 0.06), MeshBuilder.NO_BOTTOM)
	_block(Vector3(-hw + 0.5, 0, 1.6), Vector2(0.6, 0.95))
	_mb.mat = Tex.S_PLAIN
	_mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(1.6, 1.5, -hd + 0.14)), 0.3, 0.3, 0.12, 10, Color(0.2, 0.5, 0.25))
	_handle(Vector3(hw - 0.25, 0, 1.6), Vector3(0.1, 0, 0), STEEL, Vector3(0.4, 0.05, 0.08))
	_handle(Vector3(hw - 0.25, 0, 2.0), Vector3(0.1, 0, 0), STEEL, Vector3(0.2, 0.28, 0.04))
	_add_staff(Vector3(-0.9, 0, -1.2), 0.3)
	_window(Vector3(-1.6, 1.9, hd), Vector3.FORWARD, 1.0, 0.8)


## Guest Services Office: two desks, comment cards, filing cabinets, a lost-property shelf.
func _room_office() -> void:
	var hw := half.x
	var hd := half.y
	_counter(Vector3(-0.8, 0, -0.2), 0.0, 3.2, Color(0.22, 0.4, 0.58))
	_mb.mat = Tex.S_PLAIN
	_box(Vector3(-1.6, 1.12, -0.15), Vector3(0.3, 0.18, 0.24), Color(0.25, 0.5, 0.72))
	_box(Vector3(-0.3, 1.07, -0.15), Vector3(0.24, 0.02, 0.32), PAPER)
	_desk(Vector3(-1.9, 0, -hd + 0.8), 0.0, true)
	_chair(Vector3(-1.9, 0, -hd + 0.25), 0.0)
	_cabinet(Vector3(0.4, 0, -hd + 0.3), 0.0, 1.0, 1.4, Color(0.6, 0.62, 0.64), 2, 0.55)
	_cabinet(Vector3(1.5, 0, -hd + 0.3), 0.0, 1.0, 1.4, Color(0.6, 0.62, 0.64), 2, 0.55)
	# Lost property: hats, a bag, a toy.
	_shelf(Vector3(hw - 0.22, 0, -1.0), -PI * 0.5, 2.0, 1.9, [Color(0.8, 0.3, 0.3), Color(0.3, 0.5, 0.8), Color(0.9, 0.8, 0.3), Color(0.4, 0.7, 0.4)])
	_board(Vector3(-hw, 1.8, -0.8), Vector3.RIGHT, 2.2, 1.1)
	_picture(Vector3(-0.8, 2.1, -hd), Vector3.BACK, 0.8, 0.8, Color(0.25, 0.5, 0.72), Tex.SIGN_INFO)
	_add_staff(Vector3(-0.8, 0, -1.0), 0.0)
	_sofa(Vector3(hw - 0.55, 0, 1.7), -PI * 0.5, 1.8)
	_plant(Vector3(-hw + 0.5, 0, hd - 0.5), 1.3)
	_window(Vector3(-2.0, 1.9, hd), Vector3.FORWARD, 1.5, 1.0)
	_window(Vector3(2.0, 1.9, hd), Vector3.FORWARD, 1.5, 1.0)


## Employee Lodge: the common room on the ground floor. The warden's desk
## with the pigeonholes for the post, sofas round a rug, the table where the
## staff eat, the notice board with the rota. The apartments are upstairs.
func _room_lodge() -> void:
	var hw := half.x
	var hd := half.y
	var green := Color(0.42, 0.52, 0.42)
	_counter(Vector3(-2.2, 0, -1.4), 0.0, 2.4, green)
	_mb.mat = Tex.S_PLAIN
	_box(Vector3(-2.6, 1.07, -1.35), Vector3(0.3, 0.03, 0.4), PAPER)
	_box(Vector3(-1.6, 1.12, -1.35), Vector3(0.12, 0.14, 0.12), Color(0.85, 0.72, 0.3))
	# Pigeonholes for the residents' post, twelve of them, behind the desk.
	var post := Building._wall(Vector3(-2.2, 1.75, -hd + 0.02), Vector3.BACK)
	_mb.mat = Tex.S_WOOD
	_lbox(post, Vector3(0, 0, 0.1), Vector3(2.0, 1.0, 0.2), WOOD_DARK, MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_PLAIN
	for i in 12:
		var at := Vector3(-0.8 + (i % 6) * 0.32, 0.24 - (i / 6) * 0.46, 0.21)
		_lbox(post, at, Vector3(0.26, 0.36, 0.02), Color(0.2, 0.15, 0.1), MeshBuilder.NO_BACK)
		if i % 3 != 1:
			_lbox(post, at + Vector3(0, -0.1, 0.01), Vector3(0.2, 0.1, 0.02), PAPER, MeshBuilder.NO_BACK)
	_add_staff(Vector3(-2.2, 0, -2.2), 0.0)
	# The sitting corner.
	_rug(Vector3(2.0, 0, 1.2), Vector2(3.0, 2.4), Color(0.6, 0.3, 0.24))
	_sofa(Vector3(hw - 0.55, 0, 1.2), -PI * 0.5, 2.2)
	_sofa(Vector3(1.9, 0, hd - 0.6), PI, 2.0)
	_mb.mat = Tex.S_WOOD
	_art("coffee_table", Vector3(1.9, 0, 1.2), 0, Vector3(1, 0.44, 0.6))
	_block(Vector3(1.9, 0, 1.2), Vector2(1.0, 0.6))
	uses.append({"at": Vector3(2.6, 0, 1.2), "prompt": "sit down for a while", "do": "rest", "reach": 1.4})
	# The table where the staff eat, and a shelf of books and board games.
	_mb.mat = Tex.S_WOOD
	_box(Vector3(1.6, 0.74, -2.0), Vector3(2.2, 0.07, 1.0), WOOD)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(Vector3(1.6 + sx * 1.0, 0.36, -2.0 + sz * 0.4), Vector3(0.08, 0.72, 0.08), WOOD_DARK, MeshBuilder.NO_BOTTOM)
	_block(Vector3(1.6, 0, -2.0), Vector2(2.2, 1.0))
	for sx: float in [-0.6, 0.6]:
		_chair(Vector3(1.6 + sx, 0, -1.2), PI)
		_chair(Vector3(1.6 + sx, 0, -2.8), 0.0)
	_shelf(Vector3(-hw + 0.22, 0, 0.6), PI * 0.5, 1.8, 1.9, [Color(0.6, 0.25, 0.2), Color(0.25, 0.4, 0.6), Color(0.8, 0.7, 0.35), Color(0.35, 0.55, 0.4)])
	_board(Vector3(0.2, 1.8, -hd), Vector3.BACK, 1.8, 1.1)
	_picture(Vector3(hw, 1.9, -1.8), Vector3.LEFT, 1.4, 1.0, Color(0.5, 0.66, 0.45))
	_plant(Vector3(-hw + 0.5, 0, hd - 0.5), 1.4)
	_plant(Vector3(hw - 0.5, 0, -hd + 0.5), 1.2)
	_window(Vector3(-2.4, 1.9, hd), Vector3.FORWARD, 1.5, 1.0)
	_window(Vector3(2.4, 1.9, hd), Vector3.FORWARD, 1.5, 1.0)


## Security Post: the duty desk with its radio, the board of keys, lockers,
## a rack of flares and air horns, the park plan with the guards' rounds.
func _room_guard() -> void:
	var hw := half.x
	var hd := half.y
	_counter(Vector3(-0.6, 0, -0.3), 0.0, 2.8, Color(0.2, 0.28, 0.46))
	# The radio set and the log book on the desk.
	_mb.mat = Tex.S_METAL
	_box(Vector3(-1.4, 1.2, -0.3), Vector3(0.5, 0.3, 0.28), Color(0.22, 0.24, 0.28))
	_mb.mat = Tex.S_PLAIN
	_box(Vector3(-1.5, 1.24, -0.155), Vector3(0.18, 0.1, 0.01), Color(0.9, 0.8, 0.4))
	_mb.add_beam(Vector3(-1.2, 1.35, -0.3), Vector3(-1.2, 2.0, -0.34), 0.015, 0.015, STEEL)
	_box(Vector3(0.0, 1.07, -0.25), Vector3(0.3, 0.03, 0.4), PAPER)
	# Keys on their board behind the desk.
	var keys := Building._wall(Vector3(-0.6, 1.7, -hd + 0.02), Vector3.BACK)
	_mb.mat = Tex.S_WOOD
	_lbox(keys, Vector3(0, 0, 0.02), Vector3(1.6, 0.9, 0.04), WOOD_DARK, MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_PLAIN
	for i in 12:
		_key_hook(keys, Vector3(-0.62 + (i % 6) * 0.25, 0.2 - (i / 6) * 0.4, 0.05), Palette.BRASS if i % 3 else Palette.SEA_TRIM)
	# Lockers, and the rack of flares and air horns.
	_cabinet(Vector3(-hw + 0.28, 0, -1.2), PI * 0.5, 1.8, 1.9, Color(0.2, 0.28, 0.46), 3, 0.5)
	var rack := Building._wall(Vector3(hw - 0.02, 1.5, -1.3), Vector3.LEFT)
	_mb.mat = Tex.S_WOOD
	_lbox(rack, Vector3(0, 0, 0.03), Vector3(1.6, 0.9, 0.05), WOOD, MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_PLAIN
	for i in 5:
		_lbox(rack, Vector3(-0.6 + i * 0.3, 0.12, 0.09), Vector3(0.07, 0.4, 0.07), Color(0.82, 0.2, 0.15), MeshBuilder.NO_BACK)
		_lbox(rack, Vector3(-0.6 + i * 0.3, -0.3, 0.09), Vector3(0.1, 0.18, 0.1), Color(0.9, 0.78, 0.2), MeshBuilder.NO_BACK)
	_shelf(Vector3(hw - 0.22, 0, 0.9), -PI * 0.5, 1.6, 1.9, [Color(0.82, 0.2, 0.15), Color(0.9, 0.9, 0.9), Color(0.9, 0.78, 0.2), Color(0.3, 0.4, 0.6)], STEEL, 0.44)
	_board(Vector3(1.6, 1.8, -hd), Vector3.BACK, 1.6, 1.0)
	_picture(Vector3(-hw, 1.9, 1.0), Vector3.RIGHT, 1.4, 1.0, Color(0.5, 0.66, 0.45))
	_add_staff(Vector3(-0.6, 0, -1.1), 0.0)
	_chair(Vector3(-hw + 0.6, 0, hd - 0.7), PI * 0.5)
	_window(Vector3(-1.8, 1.9, hd), Vector3.FORWARD, 1.3, 0.9)
	_window(Vector3(1.8, 1.9, hd), Vector3.FORWARD, 1.3, 0.9)


## His cabin in a reserve (Matt, 2026-12-12: "an actual interior with a storage
## locker and a cot"): one timber room. The cot along the left wall (F sleeps,
## Player.sleep_on_cot), the locker against the back wall (F opens the
## inventory with the cabin's store beside his pack, Camp.locker_of), a table
## and stool under the window, a stove in the corner. Cot and locker are fal
## models (camp_cot, camp_locker, tools/environment/office_props.py), with
## plain ones in code if the files are missing. Nobody works here.
func _room_cabin() -> void:
	var hw := half.x
	var hd := half.y
	# The cot, its long side along the left wall, head to the back.
	var at := Vector3(-hw + 0.55, 0, -0.45)
	var size := _art("camp_cot", at, PI * 0.5)
	if size == Vector3.ZERO:
		_bed(at, 0.0, Color(0.5, 0.6, 0.45))
	else:
		_block(at, Vector2(0.85, 1.95))
	cot = at + Vector3(0, 0.46, 0.05)
	cot_yaw = PI
	uses.append({"at": at + Vector3(0.75, 0, 0), "prompt": "sleep on the cot", "do": "cot", "reach": 1.2})
	# The locker against the back wall.
	var lk := Vector3(0.9, 0, -hd + 0.42)
	if _art("camp_locker", lk, 0.0) == Vector3.ZERO:
		_crate(lk, 0.8)
	_block(lk, Vector2(1.15, 0.7))
	uses.append({"at": lk + Vector3(0, 0, 0.75), "prompt": "open the locker", "do": "locker", "reach": 1.2})
	# A shelf of tins and a coil of rope over it.
	_shelf(Vector3(0.9, 1.25, -hd + 0.16), 0.0, 1.3, 0.75, [Color(0.7, 0.3, 0.22), Color(0.82, 0.76, 0.5), Color(0.36, 0.46, 0.36), Color(0.6, 0.6, 0.62)], WOOD_DARK, 0.26)
	# A small iron stove in the back left corner, its pipe up through the roof.
	var st := Vector3(-hw + 0.5, 0, -hd + 0.5)
	_mb.mat = Tex.S_METAL
	_box(st + Vector3(0, 0.4, 0), Vector3(0.55, 0.6, 0.5), Color(0.14, 0.14, 0.15))
	_box(st + Vector3(0, 0.05, 0), Vector3(0.62, 0.1, 0.56), Color(0.1, 0.1, 0.11))
	_box(st + Vector3(0, 0.72, 0), Vector3(0.6, 0.04, 0.54), Color(0.2, 0.2, 0.21))
	_mb.add_beam(st + Vector3(0, 0.74, -0.1), st + Vector3(0, height, -0.1), 0.07, 0.07, Color(0.16, 0.16, 0.17))
	_mb.mat = Tex.S_PLAIN
	_box(st + Vector3(0, 0.38, 0.255), Vector3(0.26, 0.2, 0.01), Color(1.5, 0.7, 0.25))
	_block(st, Vector2(0.7, 0.65))
	# A table and stool under the window in the right wall, a lantern and a tin mug on it.
	var tb := Vector3(hw - 0.5, 0, 0.5)
	_mb.mat = Tex.S_WOOD
	_box(tb + Vector3(0, 0.74, 0), Vector3(0.7, 0.05, 1.1), WOOD)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(tb + Vector3(sx * 0.29, 0.36, sz * 0.48), Vector3(0.06, 0.72, 0.06), WOOD_DARK, MeshBuilder.NO_BOTTOM)
	_box(tb + Vector3(-0.75, 0.24, 0), Vector3(0.36, 0.05, 0.36), WOOD)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(tb + Vector3(-0.75 + sx * 0.13, 0.11, sz * 0.13), Vector3(0.05, 0.22, 0.05), WOOD_DARK, MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_METAL
	_box(tb + Vector3(0.05, 0.8, -0.3), Vector3(0.12, 0.06, 0.12), Color(0.2, 0.28, 0.22))
	_box(tb + Vector3(0.05, 1.0, -0.3), Vector3(0.1, 0.03, 0.1), Color(0.2, 0.28, 0.22))
	_box(tb + Vector3(-0.1, 0.81, 0.25), Vector3(0.08, 0.09, 0.08), Color(0.75, 0.76, 0.78))
	_mb.mat = Tex.S_PLAIN
	_box(tb + Vector3(0.05, 0.9, -0.3), Vector3(0.08, 0.16, 0.08), Color(1.7, 1.35, 0.8))
	_block(tb, Vector2(0.75, 1.15))
	_block(tb + Vector3(-0.75, 0, 0), Vector2(0.4, 0.4))
	_window(Vector3(hw, 1.6, 0.5), Vector3.LEFT, 0.9, 0.8)
	_rug(Vector3(0.1, 0, 0.5), Vector2(1.7, 1.3), Color(0.42, 0.3, 0.24))
	_pendant(Vector3(0.0, height - 0.55, 0.2), Color(0.3, 0.36, 0.3), 0.22)
	# Pegs by the door with a coat and a coil of rope.
	var pegs := Building._wall(Vector3(-1.3, 1.6, hd - 0.02), Vector3.FORWARD)
	_mb.mat = Tex.S_WOOD
	_lbox(pegs, Vector3(0, 0, 0.02), Vector3(0.9, 0.08, 0.04), WOOD_DARK, MeshBuilder.NO_BACK)
	_mb.mat = Tex.S_CANVAS
	_lbox(pegs, Vector3(-0.2, -0.4, 0.06), Vector3(0.36, 0.75, 0.08), Color(0.36, 0.4, 0.3), MeshBuilder.NO_BACK)
	_lbox(pegs, Vector3(0.25, -0.2, 0.06), Vector3(0.26, 0.3, 0.06), Color(0.74, 0.66, 0.48), MeshBuilder.NO_BACK)


## Park Headquarters (Matt, 2026-12-11: "give the player an office in the
## headquarters"): the front office with the secretary and Dave's desk under
## the park plan, and through a doorway in the partition the owner's own
## office, furnished with fal models (tools/environment/office_props.py). Its computer opens the
## park's windows (Player.use_desk, Hud "office"), the journal lies on the
## desk, the trophy case opens the achievements, and the sofa is a seat.
func _room_hq() -> void:
	var hw := half.x
	var hd := half.y
	var px := OFFICE_WALL
	_office_wall(px, OFFICE_DOOR, 1.15)
	# --- The front office ---
	var dave := Vector3(-3.2, 0, -hd + 1.45)
	_art("owner_desk", dave, 0.0)
	_block(dave, Vector2(2.0, 1.25))
	_art("owner_chair", dave + Vector3(0, 0, -0.95), PI)
	_art("office_computer", dave + Vector3(0.55, 0.79, -0.15), PI)
	_art("banker_lamp", dave + Vector3(-0.7, 0.79, -0.3), PI)
	_mb.mat = Tex.S_PLAIN
	_box(dave + Vector3(-0.15, 0.8, 0.3), Vector3(0.5, 0.06, 0.05), Color(0.85, 0.72, 0.3))
	_art("island_map", Vector3(dave.x, 1.5, -hd + 0.06), 0.0)
	for x: float in [-0.65, 0.65]:
		_art("visitor_chair", dave + Vector3(x, 0, 1.25), PI)
	_rug(dave + Vector3(0, 0, 0.7), Vector2(3.4, 2.6), Palette.MADDER.darkened(0.3))
	uses.append({"at": dave + Vector3(0, 0, 1.0), "prompt": "look over %s's list" % Manager.NAME, "do": "window:manager", "reach": 1.2})
	var desk := Vector3(-1.8, 0, 1.4)
	var desk_size := _art("reception_desk", desk, 0.0)
	_block(desk + Vector3(0, 0, 0.2), Vector2(desk_size.x, maxf(0.9, desk_size.z - 0.5)))
	_add_staff(desk + Vector3(0, 0, -1.1), 0.0)
	for z: float in [-hd + 0.45, -hd + 1.1]:
		_art("filing_cabinet", Vector3(-hw + 0.36, 0, z), PI * 0.5)
		_block(Vector3(-hw + 0.36, 0, z), Vector2(0.62, 0.62))
	for z: float in [1.2, 2.0]:
		_art("visitor_chair", Vector3(-hw + 0.45, 0, z), PI * 0.5)
		_block(Vector3(-hw + 0.45, 0, z), Vector2(0.6, 0.6))
	var shelf := Vector3(px - 1.0, 0, -hd + 0.3)
	_art("office_bookcase", shelf, 0.0)
	_block(shelf, Vector2(1.56, 0.56))
	_art("framed_painting", Vector3(-hw + 0.06, 1.35, 1.6), PI * 0.5)
	_board(Vector3(-hw, 1.8, -1.0), Vector3.RIGHT, 1.4, 0.9)
	for c: Vector3 in [Vector3(-hw + 0.6, 0, hd - 0.6), Vector3(px - 0.6, 0, hd - 0.6)]:
		_art("potted_palm", c, 0.6)
		_block(c, Vector2(0.6, 0.6))
	_window(Vector3(-hw + 2.4, 2.0, hd), Vector3.FORWARD, 1.6, 1.2)
	# --- The owner's office ---
	var ox := (px + hw) * 0.5
	_rug(Vector3(ox + 0.35, 0, -0.7), Vector2(3.6, 3.2), Palette.MADDER.darkened(0.3))
	var top := _art("owner_desk", OFFICE_DESK, -PI * 0.5).y
	_block(OFFICE_DESK, Vector2(2.0, 1.0), PI * 0.5)
	var seat := OFFICE_DESK + Vector3(1.0, 0, 0)
	_art("owner_chair", seat, -PI * 0.5)
	_art("office_computer", OFFICE_DESK + Vector3(0.05, top, -0.5), PI * 0.5)
	_art("banker_lamp", OFFICE_DESK + Vector3(-0.18, top, 0.62), PI * 0.5)
	_journal(OFFICE_DESK + Vector3(0.15, top, 0.18))
	if Plot.holds("tooth"):
		_tooth(OFFICE_DESK + Vector3(-0.25, top, -0.05))
	for z: float in [-1.05, 0.25]:
		_art("visitor_chair", OFFICE_DESK + Vector3(-1.2, 0, z), PI * 0.5)
		_block(OFFICE_DESK + Vector3(-1.2, 0, z), Vector2(0.55, 0.55))
	var case_at := Vector3(ox - 0.3, 0, -hd + 0.3)
	var case_size := _art("trophy_cabinet", case_at, 0.0)
	_block(case_at, Vector2(case_size.x, case_size.z))
	var books := Vector3(hw - 0.25, 0, -0.7)
	var books_size := _art("office_bookcase", books, -PI * 0.5)
	_block(books, Vector2(books_size.z, books_size.x))
	var globe := Vector3(hw - 0.55, 0, -hd + 0.55)
	_art("floor_globe", globe, PI * 0.25)
	_block(globe, Vector2(0.6, 0.6))
	var sofa := Vector3(ox + 0.6, 0, hd - 0.55)
	var sofa_size := _art("chesterfield_sofa", sofa, PI)
	_block(sofa, Vector2(sofa_size.x, sofa_size.z))
	# A low sideboard by the partition with the skull cast on it.
	var side := Vector3(px + 0.4, 0, -1.9)
	_cabinet(side, PI * 0.5, 1.5, 0.8, WOOD_DARK, 3, 0.5)
	_art("fossil_skull", side + Vector3(0, 0.8, 0), PI * 0.5)
	_art("island_map", Vector3(px + 0.14, 1.85, -1.9), PI * 0.5)
	_art("framed_painting", Vector3(hw - 0.06, 1.3, 2.1), -PI * 0.5)
	_art("coffee_table", sofa + Vector3(0, 0, -1.6), 0.0)
	_block(sofa + Vector3(0, 0, -1.6), Vector2(1.2, 0.62))
	_art("potted_palm", Vector3(px + 0.6, 0, hd - 0.6), 2.0)
	_block(Vector3(px + 0.6, 0, hd - 0.6), Vector2(0.6, 0.6))
	_window(Vector3(ox + 0.6, 2.05, hd), Vector3.FORWARD, 2.0, 1.1)
	uses.append({"at": seat, "prompt": "use the computer", "do": "computer", "reach": 0.75})
	uses.append({"at": OFFICE_DESK + Vector3(-0.8, 0, 0.18), "prompt": "read your journal", "do": "window:journal", "reach": 0.65})
	uses.append({"at": case_at + Vector3(0, 0, 0.9), "prompt": "look at your trophies", "do": "window:awards", "reach": 1.0})
	uses.append({"at": sofa + Vector3(0, 0, -0.8), "prompt": "sit down for a while", "do": "rest", "reach": 1.0})


## The office's partition: a wall across the room at x = `x`, with an open
## doorway centered on `door_z`, `w` wide.
func _office_wall(x: float, door_z: float, w: float) -> void:
	var info: Dictionary = ROLES[key]
	var wall: Color = info["wall"]
	var clean := key in ["clinic", "restroom", "lab", "hatchery"]
	if info.get("wall_mat") != "wood":
		wall = wall.lerp(Palette.CREAM_PLASTER, 0.22 if clean else 0.55)
	var dado: Color = info["dado"]
	if _theme.is_empty():
		dado = dado.lerp(Palette.DEEP_TEAL if clean or dado.b > dado.r else Palette.STAINED_TIMBER, 0.42)
	var t := 0.16
	var z0 := door_z - w * 0.5
	var z1 := door_z + w * 0.5
	for span: Vector2 in [Vector2(-half.y, z0), Vector2(z1, half.y)]:
		var mid := (span.x + span.y) * 0.5
		var span_len := span.y - span.x
		_mb.mat = Tex.S_PLAIN
		_box(Vector3(x, 0.475, mid), Vector3(t + 0.01, 0.95, span_len), dado)
		_mb.mat = Tex.S_PLASTER
		_box(Vector3(x, 0.95 + (height - 0.95) * 0.5, mid), Vector3(t, height - 0.95, span_len), wall, MeshBuilder.NO_TOP | MeshBuilder.NO_BOTTOM)
		_mb.mat = Tex.S_PLAIN
		_box(Vector3(x, 0.97, mid), Vector3(t + 0.05, 0.07, span_len), dado.darkened(0.25))
		_block(Vector3(x, 0, mid), Vector2(t, span_len))
	_mb.mat = Tex.S_PLASTER
	_box(Vector3(x, 2.3 + (height - 2.3) * 0.5, door_z), Vector3(t, height - 2.3, w), wall, MeshBuilder.NO_TOP)
	_mb.mat = Tex.S_WOOD
	for z: float in [z0, z1]:
		_box(Vector3(x, 1.15, z), Vector3(t + 0.06, 2.3, 0.08), WOOD_DARK)
	_box(Vector3(x, 2.33, door_z), Vector3(t + 0.06, 0.08, w + 0.08), WOOD_DARK)
	_caption("Owner", Vector3(x - t * 0.5 - 0.04, 2.6, door_z), 0.9, -PI * 0.5, 0.1)


## A fal model (tools/environment/office_props.py) standing at `p`, turned by `yaw`. Returns its size
## (width, height, depth before the turn), or zero if the file is missing.
func _art(model: String, p: Vector3, yaw: float, fit := Vector3.ZERO, tilt := 0.0) -> Vector3:
	if not ResourceLoader.exists("res://assets/environment/%s.res" % model):
		return Vector3.ZERO
	var size := ParkArt.mesh(model).get_aabb().size
	var xf := Building._yaw(p, yaw)
	xf.basis *= Basis(Vector3.RIGHT, tilt)
	if fit != Vector3.ZERO:
		xf.basis = xf.basis.scaled_local(fit / size)
	if not _furnishings.has(model):
		_furnishings[model] = []
	_furnishings[model].append(xf)
	return size


## A full dining room draws its chairs once. Keep the shared indexed meshes
## intact so entering a room never copies a mesh for every chair.
func _place_furnishings() -> void:
	for model: String in _furnishings:
		var placements: Array = _furnishings[model]
		# Give sparse props individual bounds. The office's two sides are
		# rarely visible together, and a batch would draw both every time.
		if placements.size() < 4:
			for xf: Transform3D in placements:
				var piece := MeshInstance3D.new()
				piece.mesh = ParkArt.mesh(model)
				piece.transform = xf
				piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(piece)
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = ParkArt.mesh(model)
		mm.instance_count = placements.size()
		for i in placements.size():
			mm.set_instance_transform(i, placements[i])
		var group := MultiMeshInstance3D.new()
		group.multimesh = mm
		group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(group)
	_furnishings.clear()


## The owner's journal: a leather book lying open, as many entries thick as he has written.
func _journal(p: Vector3) -> void:
	var n := Game.plot.journal.size() if Game.plot != null else 0
	var thick := 0.025 + minf(0.03, n * 0.002)
	_mb.mat = Tex.S_CANVAS
	_box(p + Vector3(0, thick * 0.5, 0), Vector3(0.24, thick, 0.32), Color(0.32, 0.18, 0.1), MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_PLAIN
	_box(p + Vector3(0, thick + 0.004, 0), Vector3(0.2, 0.008, 0.29), PAPER, MeshBuilder.NO_BOTTOM)
	_box(p + Vector3(0.02, thick + 0.009, 0), Vector3(0.006, 0.004, 0.26), Color(0.6, 0.12, 0.1), MeshBuilder.NO_BOTTOM)


## The tooth found on the island, on a small stand.
func _tooth(p: Vector3) -> void:
	_mb.mat = Tex.S_WOOD
	_box(p + Vector3(0, 0.02, 0), Vector3(0.12, 0.04, 0.34), WOOD_DARK, MeshBuilder.NO_BOTTOM)
	_mb.mat = Tex.S_PLAIN
	_box(p + Vector3(0, 0.06, 0), Vector3(0.05, 0.05, 0.05), Color(0.62, 0.5, 0.3), MeshBuilder.NO_BOTTOM)
	_mb.add_cylinder(Building._at(p + Vector3(0, 0.085, 0)), 0.04, 0.004, 0.3, 8, Color(0.9, 0.88, 0.8))


# --- Moving about and using things ------------------------------------------

## Whether the owner may stand at `p` (world space).
func can_stand(p: Vector3) -> bool:
	var q := Vector2(p.x - position.x, p.z - position.z)
	if absf(q.x) > half.x - WALL or absf(q.y) > half.y - WALL:
		return false
	for r in _blocks:
		if r.has_point(q):
			return false
	for e in staff:
		if Vector2(e.position.x, e.position.z).distance_to(q) < 0.45:
			return false
	return true


## How far a camera can go from `head` along `back` (both world space, up to
## `reach`) and still be inside the room.
func camera_reach(head: Vector3, back: Vector3, reach: float) -> float:
	var h := head - position
	var lo := Vector3(-half.x + 0.25, 0.3, -half.y + 0.25)
	var hi := Vector3(half.x - 0.25, height - 0.2, half.y - 0.25)
	var t := reach
	for axis in 3:
		if back[axis] > 0.0001:
			t = minf(t, (hi[axis] - h[axis]) / back[axis])
		elif back[axis] < -0.0001:
			t = minf(t, (lo[axis] - h[axis]) / back[axis])
	return maxf(0.0, t)


## What F (use) would do for someone at `p` (world space) facing `heading`:
## {"obj": Employee or this room, "prompt", "do"} or {}.
func target(p: Vector3, heading: float) -> Dictionary:
	var q := p - position
	var fwd := Vector3(sin(heading), 0, cos(heading))
	var key_name := Keys.short("use")
	var best: Employee = null
	var best_d := REACH
	for e in staff:
		var to := e.position - q
		to.y = 0.0
		var d := to.length()
		if d < best_d and (d < 1.0 or to.normalized().dot(fwd) > 0.2):
			best = e
			best_d = d
	var use := {}
	var use_d := 99.0
	for u: Dictionary in uses:
		var to: Vector3 = u["at"] - q
		to.y = 0.0
		if to.length() < float(u["reach"]) and to.length() < use_d:
			use = u
			use_d = to.length()
	# The door wins when the owner is at it; otherwise the person in front.
	if not use.is_empty() and (best == null or use_d < best_d * 0.6):
		return {"obj": self, "prompt": "%s: %s" % [key_name, use["prompt"]], "do": use["do"]}
	if best != null:
		return {"obj": best, "prompt": "%s: talk to %s" % [key_name, best.display_name], "do": "talk"}
	return {}
