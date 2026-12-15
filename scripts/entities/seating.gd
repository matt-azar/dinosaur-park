class_name Seating
extends RefCounted
## Who sits where in a vehicle, and the mesh that shows them (Matt, 2026-12-08:
## the passengers really aboard, in the seats, standing in the aisle once the
## seats are full, each party together and the parties spread through the bus).
##
## A vehicle's places are its guest seats (front to back) followed by its
## standing places; `places` maps a guest's instance id to a place. The crew
## seat is never a guest's: the owner rides there as a passenger, and the
## driver moves to it when the owner takes the wheel.

## From a seat cushion down to a sitting person's origin (their feet when standing).
const SIT := Vector3(0, -0.87, -0.01)
## How far person.gdshader lowers a figure in `Person.POSE_SIT` (its `v.y -= 0.38 * sit`).
const SHADER_SIT_DROP := 0.38
## Beyond this the passengers are not drawn (a full bus is 30,000 triangles).
const SHOW_REACH := 110.0

const BUS_ROWS: Array[float] = [0.41, -0.47, -1.35, -2.23, -3.11]
const BUS_Y := 1.33
const BUS_FLOOR := 0.95
const BUS_SINGLE := -0.76
const BUS_PAIR: Array[float] = [0.27, 0.78]
const BUS_FRONT := 1.29          # the short bench behind the driver
const BUS_AISLE := -0.235
const SAFARI_ROWS: Array[float] = [-0.93, -2.06]
const SAFARI_Y := 1.22
const SAFARI_BENCH: Array[float] = [-0.5, 0.0, 0.5]

static var _plans := {}


## {"seats", "stand": Array[Vector3] in the model's space (cushions; floor
## points), "driver", "crew": Vector3 (cushions), "sit": the offset to a
## sitting person's origin, "reach": how far the driver's arms go forward}.
static func plan(kind: String) -> Dictionary:
	if _plans.has(kind):
		return _plans[kind]
	var seats: Array[Vector3] = []
	var stand: Array[Vector3] = []
	var p := {"seats": seats, "stand": stand, "sit": Vector3(0, -0.9, 0.05), "reach": 0.5,
		"driver": Vector3(0.40, 1.12, 0.05)}
	match kind:
		"bus":
			for z in BUS_ROWS:
				seats.append(Vector3(BUS_SINGLE, BUS_Y, z))
				for x in BUS_PAIR:
					seats.append(Vector3(x, BUS_Y, z))
			seats.append(Vector3(BUS_PAIR[0], BUS_Y, BUS_FRONT))
			for z: float in [0.85, -0.03, -0.91, -1.79, -2.67, 0.2]:
				stand.append(Vector3(BUS_AISLE, BUS_FLOOR, z))
			p["driver"] = RideModels.SHUTTLE_DRIVER
			p["crew"] = Vector3(BUS_PAIR[1], BUS_Y, BUS_FRONT)
			p["sit"] = SIT
			p["reach"] = 0.9
		"tour":
			for z in SAFARI_ROWS:
				for x in SAFARI_BENCH:
					seats.append(Vector3(x, SAFARI_Y, z))
			p["driver"] = RideModels.SAFARI_DRIVER
			p["sit"] = SIT
			p["reach"] = 0.9
		"maintenance":
			p["driver"] = Vector3(0.42, 1.30, 0.72)
		"medic":
			p["driver"] = Vector3(0.33, 0.82, -0.15)
	if not p.has("crew"):
		var d: Vector3 = p["driver"]
		p["crew"] = Vector3(-d.x, d.y, d.z)
	_plans[kind] = p
	return p


## Guests a vehicle of this kind holds, sitting and standing.
static func capacity(kind: String) -> int:
	var p := plan(kind)
	return (p["seats"] as Array).size() + (p["stand"] as Array).size()


## Where the eyes of someone sitting on this cushion are.
static func eye(kind: String, seat: Vector3) -> Vector3:
	return seat + (plan(kind)["sit"] as Vector3) + Vector3.UP * Player.EYE


## Everyone the riding parties' leaders have brought aboard.
static func members(riders: Array[Visitor]) -> Array[Visitor]:
	var out: Array[Visitor] = []
	for v in riders:
		if not is_instance_valid(v) or v.dead:
			continue
		if v.party == null:
			out.append(v)
			continue
		for m: Visitor in v.party.members:
			if is_instance_valid(m) and not m.dead:
				out.append(m)
	return out


## Changes whenever somebody gets on or off.
static func key(riders: Array[Visitor]) -> int:
	var k := 17
	for v in riders:
		if is_instance_valid(v):
			k = (k * 31 + int(v.get_instance_id() % 1000003) + v.party_size() * 7) % 2147483647
	return k


## Forgets those who have got off and gives every newcomer a place: each party
## in neighboring seats, as far from the others as the free seats allow; when
## the seats run out the old and the young sit and the rest stand near them.
## The places of the ids in `keep` (staff riding along) are kept and taken.
static func assign(kind: String, places: Dictionary, riders: Array[Visitor], keep := {}) -> void:
	var p := plan(kind)
	var seats: Array[Vector3] = p["seats"]
	var stand: Array[Vector3] = p["stand"]
	var aboard := {}
	for m in members(riders):
		aboard[m.get_instance_id()] = true
	for id: int in places.keys():
		if not aboard.has(id) and not keep.has(id):
			places.erase(id)
	var taken := {}
	for id: int in places:
		taken[places[id]] = true
	# The biggest parties choose first, so a family is not left with only
	# scattered seats between the couples who came before it.
	var order: Array[Visitor] = []
	var size_of := {}
	for lead in riders:
		if not is_instance_valid(lead) or lead.dead:
			continue
		var one: Array[Visitor] = [lead]
		size_of[lead.get_instance_id()] = members(one).size()
		order.append(lead)
	order.sort_custom(func(a: Visitor, b: Visitor) -> bool: return int(size_of[a.get_instance_id()]) > int(size_of[b.get_instance_id()]))
	for lead in order:
		var group: Array[Visitor] = []
		var one: Array[Visitor] = [lead]
		for m in members(one):
			if not places.has(m.get_instance_id()):
				group.append(m)
		if group.is_empty():
			continue
		# Seats first for those who need them most.
		group.sort_custom(func(a: Visitor, b: Visitor) -> bool: return _need(a) > _need(b))
		var free: Array[int] = []
		for i in seats.size():
			if not taken.has(i):
				free.append(i)
		var want := mini(group.size(), free.size())
		var got: Array[int] = []
		if want > 0:
			# The park guest number, not the engine's instance id. An id shifts
			# when the worker pool allocates while guests are created (a loaded
			# run), and the same party then takes a different block.
			got = _block(seats, free, taken, want, lead._n % 9973)
		var near := Vector3.ZERO
		for k in got.size():
			places[group[k].get_instance_id()] = got[k]
			taken[got[k]] = true
			near += seats[got[k]] / got.size()
		for k in range(got.size(), group.size()):
			var best := -1
			var best_d := INF
			for j in stand.size():
				if taken.has(seats.size() + j):
					continue
				var d := absf(stand[j].z - near.z) if not got.is_empty() else float(j)
				if d < best_d:
					best_d = d
					best = j
			if best < 0:
				break   # over capacity: not shown (boarding should not allow it)
			places[group[k].get_instance_id()] = seats.size() + best
			taken[seats.size() + best] = true
			if got.is_empty():
				near = stand[best]
				got.append(-1)


## Staff riding the bus (`Vehicle.staff_riders`, Commuter): each one without
## a place gets the free seat furthest from those taken, else a place
## standing. Untyped: read through `Game.live`.
static func assign_staff(kind: String, places: Dictionary, staff: Array) -> void:
	var p := plan(kind)
	var seats: Array[Vector3] = p["seats"]
	var stand: Array[Vector3] = p["stand"]
	var taken := {}
	for id: int in places:
		taken[places[id]] = true
	var k := 0
	for x: Variant in staff:
		var c := Game.live(x)
		if c == null:
			continue
		k += 1
		var id := c.get_instance_id()
		if places.has(id):
			continue
		var free: Array[int] = []
		for i in seats.size():
			if not taken.has(i):
				free.append(i)
		var at := -1
		if not free.is_empty():
			at = _block(seats, free, taken, 1, k * 131)[0]
		else:
			for j in stand.size():
				if not taken.has(seats.size() + j):
					at = seats.size() + j
					break
		if at < 0:
			continue   # over capacity: not shown (boarding does not allow it)
		places[id] = at
		taken[at] = true


static func _need(v: Visitor) -> int:
	return 2 if v.age_group == "Senior" else (1 if v.age_group == "Child" else 0)


## The `want` free seats that sit closest together and furthest from the seats
## already taken (`salt` varies the choice in an empty vehicle).
static func _block(seats: Array[Vector3], free: Array[int], taken: Dictionary, want: int, salt: int) -> Array[int]:
	var best: Array[int] = []
	var best_score := -INF
	for a in free:
		var order := free.duplicate()
		order.sort_custom(func(i: int, j: int) -> bool: return _apart(seats[a], seats[i]) < _apart(seats[a], seats[j]))
		var block: Array[int] = order.slice(0, want)
		# How far apart the two furthest of them sit (measured from `a` alone,
		# a party of four could take the rows in front of and behind it).
		var spread := 0.0
		for i in block:
			for j in block:
				spread = maxf(spread, _apart(seats[i], seats[j]))
		var clear := 6.0
		for i in block:
			for t: int in taken:
				if t < seats.size():
					clear = minf(clear, _apart(seats[i], seats[t]))
		var jitter := float((a * 7919 + salt * 31) % 97) / 97.0
		var score := clear - spread * 2.5 + jitter * 0.8
		if score > best_score:
			best_score = score
			best = block
	return best


## How far apart two seats feel: a row away is further than across the aisle.
static func _apart(a: Vector3, b: Vector3) -> float:
	return absf(a.z - b.z) * 1.6 + absf(a.x - b.x)


## Draws everyone in `places` in `holder`, a node in the vehicle's own space
## (its body): one MultiMesh a person type, posed by the person shader as the
## guests are (seated ones in `Person.POSE_SIT`, hands on their knees). Before
## 2026-12-13 each change of who is aboard baked every passenger into one mesh
## in script (`mesh`), 25 to 32 ms for a full bus near the camera on the
## showcase and 87 ms at worst: a hitch at every boarding. Now a change writes
## a few instances. Returns how many are drawn. `skip`: still walking to their
## places (the crowd draws them). `staff`: staff riding along (as in `mesh`).
static func draw(holder: Node3D, kind: String, places: Dictionary, riders: Array[Visitor], skip := {}, staff: Array = []) -> int:
	var p := plan(kind)
	var seats: Array[Vector3] = p["seats"]
	var stand: Array[Vector3] = p["stand"]
	var sit: Vector3 = p["sit"]
	var by_type := {}   # person type -> Array of [Transform3D, custom Color]
	var n := 0
	for m in members(riders):
		var id := m.get_instance_id()
		if not places.has(id) or skip.has(id):
			continue
		var at: int = places[id]
		var size := m.body_scale
		var basis := Basis().scaled(size)
		var xf: Transform3D
		var custom: Color
		if at < seats.size():
			# Sitting: the hips stay on the cushion whatever the height.
			# The shader lowers a seated figure by SHADER_SIT_DROP: lifted back here.
			xf = Transform3D(basis, seats[at] + Vector3(0, (sit.y + SHADER_SIT_DROP) * size.y, sit.z))
			custom = Person.custom(0.0, 0.0, m.look, 0, Person.POSE_SIT)
		elif at - seats.size() < stand.size():
			# Standing in the aisle, turned a little one way or the other.
			var turn := (float(m._n % 7) - 3.0) * 0.22
			xf = Transform3D(Basis(Vector3.UP, turn) * basis, stand[at - seats.size()])
			custom = Person.custom(0.0, 0.0, m.look)
		else:
			continue
		if not by_type.has(m.variant):
			by_type[m.variant] = []
		(by_type[m.variant] as Array).append([xf, custom])
		n += 1
	# Staff riding along (Commuter nodes, `Vehicle.staff_riders`), at full size.
	for x: Variant in staff:
		var c := Game.live(x)
		if c == null or not places.has(c.get_instance_id()):
			continue
		var who: NpcProfile = c.get("profile")
		var at: int = places[c.get_instance_id()]
		var xf: Transform3D
		var custom: Color
		if at < seats.size():
			xf = Transform3D(Basis(), seats[at] + sit + Vector3(0, SHADER_SIT_DROP, 0))
			custom = Person.custom(0.0, 0.0, who.look, 0, Person.POSE_SIT)
		elif at - seats.size() < stand.size():
			xf = Transform3D(Basis(Vector3.UP, 0.3), stand[at - seats.size()])
			custom = Person.custom(0.0, 0.0, who.look)
		else:
			continue
		if not by_type.has(who.variant):
			by_type[who.variant] = []
		(by_type[who.variant] as Array).append([xf, custom])
		n += 1
	for c in holder.get_children():
		var mmi := c as MultiMeshInstance3D
		if mmi != null and not by_type.has(int(mmi.get_meta(&"type", -1))):
			mmi.multimesh.instance_count = 0
			mmi.visible = false
	for type: int in by_type:
		var list: Array = by_type[type]
		var mmi := holder.get_node_or_null("riders%d" % type) as MultiMeshInstance3D
		if mmi == null:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			# Colors on too: without them this renderer reads the custom data as colors.
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = Person.meshes()[type]
			mmi = MultiMeshInstance3D.new()
			mmi.name = "riders%d" % type
			mmi.set_meta(&"type", type)
			mmi.multimesh = mm
			mmi.custom_aabb = _box(kind)
			mmi.visibility_range_end = SHOW_REACH
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if Settings.shadows >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(mmi)
		var mm := mmi.multimesh
		mm.instance_count = list.size()
		for i in list.size():
			var e: Array = list[i]
			mm.set_instance_transform(i, e[0])
			mm.set_instance_color(i, Color.WHITE)
			mm.set_instance_custom_data(i, e[1])
		mmi.visible = true
	return n


## Triangles drawn by `draw` in `holder` (--seattest).
static func drawn_triangles(holder: Node3D) -> int:
	var tris := 0
	if holder == null:
		return 0
	for c in holder.get_children():
		var mmi := c as MultiMeshInstance3D
		if mmi != null and mmi.visible:
			var mesh := mmi.multimesh.mesh
			tris += mmi.multimesh.instance_count * mesh.surface_get_array_index_len(0) / 3
	return tris


## A box round every place in a vehicle of this kind, with room for heads and feet.
static func _box(kind: String) -> AABB:
	var p := plan(kind)
	var box := AABB(p["crew"], Vector3.ZERO)
	for at: Vector3 in (p["seats"] as Array) + (p["stand"] as Array):
		box = box.expand(at)
	return box.grow(1.2)


## One mesh of everyone in `places` (plus the crew member in the crew seat,
## if `crew` is given, and the staff riding along in `staff`, nodes with a
## `profile`), in the vehicle's own space; null when nobody is shown.
static func mesh(kind: String, places: Dictionary, riders: Array[Visitor], crew: NpcProfile = null, skip := {}, staff: Array = []) -> ArrayMesh:
	var p := plan(kind)
	var seats: Array[Vector3] = p["seats"]
	var stand: Array[Vector3] = p["stand"]
	var sit: Vector3 = p["sit"]
	var mb := MeshBuilder.new()
	var any := false
	for m in members(riders):
		if not places.has(m.get_instance_id()) or skip.has(m.get_instance_id()):
			continue   # (`skip`: still walking to their places)
		var at: int = places[m.get_instance_id()]
		var size := m.body_scale
		var basis := Basis().scaled(size)
		if at < seats.size():
			# Sitting: the hips stay on the cushion whatever the height.
			Person.bake(mb, Transform3D(basis, seats[at] + Vector3(0, sit.y * size.y, sit.z)), m.variant, m.look, true)
		else:
			# Standing in the aisle, turned a little one way or the other.
			var turn := (float(m._n % 7) - 3.0) * 0.22
			Person.bake(mb, Transform3D(Basis(Vector3.UP, turn) * basis, stand[at - seats.size()]), m.variant, m.look, false)
		any = true
	for x: Variant in staff:
		var c := Game.live(x)
		if c == null or not places.has(c.get_instance_id()):
			continue
		var who: NpcProfile = c.get("profile")
		var at: int = places[c.get_instance_id()]
		if at < seats.size():
			Person.bake(mb, Transform3D(Basis(), seats[at] + sit), who.variant, who.look, true)
		else:
			Person.bake(mb, Transform3D(Basis(Vector3.UP, 0.3), stand[at - seats.size()]), who.variant, who.look, false)
		any = true
	if crew != null:
		Person.bake(mb, Transform3D(Basis(), (p["crew"] as Vector3) + sit), crew.variant, crew.look, true)
		any = true
	return mb.commit() if any else null
