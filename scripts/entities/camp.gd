class_name Camp
extends RefCounted
## Living off the land in a nature reserve (Matt, 2026-12-11: "Give him an
## axe, let him chop down trees, and let him build some small structures like
## a fence and a small hut (repurposed from existing buildings) when he has
## enough wood. Let him start fires too. Let him store and cook meat. Create
## an inventory interface."). The figures are ours.
##
## What he carries is `Player.pack` (wood, raw and cooked meat, up to
## `WOOD_MOST` and `MEAT_MOST`). Q goes round what is in his hands
## (`Player.held`): the rifle, the axe (`Axe`: left mouse swings it, a tree
## falls after `CHOPS` blows, a giant after `GIANT_CHOPS`, for `TREE_WOOD` or
## `GIANT_WOOD`, and two blows take down a fence section for one piece back)
## and building (left mouse puts up `Player.build_pick` where the ghost
## shows: a fence section on the cell edge he faces, a campfire, or a hut, for
## `COST` wood). I opens the inventory (`Hud._fill_pack`): eat, the things to
## build, and the store of a hut he stands by. E at a carcass cuts a portion
## of raw meat, E at a fire cooks what he carries or feeds it, X eats (cooked
## first), and raw meat feeds less and sits badly. The hut is a Landscaping
## Shed's model (`camp_hut`): E there sleeps safe inside, and it keeps what he
## stores in it (`stores`, by the hut's cell). Saved with the reserve.

const WOOD_MOST := 40
const MEAT_MOST := 10           # portions of meat, raw and cooked together
const CHOPS := 4
const GIANT_CHOPS := 10
const FENCE_CHOPS := 2
const TREE_WOOD := 4
const GIANT_WOOD := 12
const PORTION_KG := 1.5         # meat a portion takes off a carcass
const CUT := 2                  # portions he cuts at a time
const COOKED_MEAL := 0.45       # hunger a cooked portion takes off
const RAW_MEAL := 0.25
const RAW_HARM := 0.04          # health a raw portion costs
const COST := {"fence": 2, "gate": 3, "fire": 3, "hut": 30, "tower": 40, "snare": 1}
const FIBER := {"snare": 3}     # fiber on top of the wood (Ailments: a felled tree gives it)
const NAMES := {"fence": "Fence section", "gate": "Gate", "fire": "Campfire", "hut": "Cabin", "tower": "Lookout", "snare": "Snare"}
const SHORT := {"fence": "Fence", "gate": "Gate", "fire": "Fire", "hut": "Cabin", "tower": "Tower", "snare": "Snare"}
const BUILDS := ["fence", "gate", "fire", "hut", "tower", "snare"]   # hotbar slots, in this order
## Taking his own things down with the axe (Matt, 2026-12-12: "to get some of the wood back"): blows, and the share of the wood that comes back.
const BUILDING_CHOPS := 8
const WOOD_BACK := 0.5
const PACK_REACH := 2.5         # meters from a dropped pack at which E picks it up
const HUT := "camp_cabin"
const TOWER := "camp_tower"     # the lookout (2026-12-11): a full load of wood, ten trees
const TOWER_REACH := 7.0        # meters from its middle at which E climbs it
const HUT_REACH := 5.0          # meters from a hut's middle at which its store is open
const BUILD_AHEAD := 3.0        # meters in front of him a fire or a hut goes

## A hut's store by its origin cell: {"wood", "raw", "cooked"}.
static var stores := {}
## Saved fires and the pack, waiting for the park to be built on loading.
static var _pending := {}
## The pack he dropped when he last died: {"p": Vector3, wood, raw, cooked},
## or empty. Only the last one lies (an older one is gone).
static var dropped := {}
static var _drop_node: MeshInstance3D


static func empty_pack() -> Dictionary:
	return {"wood": 0, "raw": 0, "cooked": 0, "water": Survival.CANTEEN,
		"fiber": 0, "bandage": Ailments.BANDAGES, "spear": 0, "raw_t": 0.0, "cooked_t": 0.0}


## "1 wood, 3 fiber": what `what` costs to build.
static func cost_text(what: String) -> String:
	var t := "%d wood" % int(COST[what])
	if FIBER.has(what):
		t += ", %d fiber" % int(FIBER[what])
	return t


static func meat(p: Dictionary) -> int:
	return int(p["raw"]) + int(p["cooked"])


# --- Eating and cooking ----------------------------------------------------------

## E at a carcass: a couple of portions of raw meat into his pack.
static func cut_meat(pl: Player, c: Node3D) -> void:
	var room := MEAT_MOST - meat(pl.pack)
	if room <= 0:
		pl.say("You", "No room for more meat.")
		return
	var n := 0
	while n < mini(CUT, room) and Carcass.meat_on(c) > Carcass.GONE:
		Carcass.take(c, PORTION_KG)
		n += 1
	if n == 0:
		return
	Ailments.add_meat(pl.pack, "raw", n)
	pl.say("You", "Cut %d meat from the %s." % [n, Survival._name(c)])


## X or the inventory: eat a portion, cooked if he has one.
static func eat(pl: Player, raw := false) -> void:
	if not raw and int(pl.pack["cooked"]) > 0:
		pl.pack["cooked"] = int(pl.pack["cooked"]) - 1
		pl.hunger = maxf(0.0, pl.hunger - COOKED_MEAL)
		pl.gesture("eat")
		pl.say("You", "Ate cooked meat.")
	elif int(pl.pack["raw"]) > 0:
		pl.pack["raw"] = int(pl.pack["raw"]) - 1
		pl.hunger = maxf(0.0, pl.hunger - RAW_MEAL)
		pl.gesture("eat")
		pl.say("You", "Ate raw meat.")
		Ailments.ate_raw(pl)   # as often as not it makes him sick
	else:
		pl.say("You", "Nothing to eat.")


## E at a burning fire: cook all he carries, or feed it a piece of wood.
static func at_fire(pl: Player, f: Campfire) -> void:
	var raw := int(pl.pack["raw"])
	if raw > 0:
		pl.pack["raw"] = 0
		pl.pack["raw_t"] = 0.0
		Ailments.add_meat(pl.pack, "cooked", raw)   # cooking makes it keep
		pl.say("You", "Cooked %d meat." % raw)
	elif int(pl.pack["wood"]) > 0:
		pl.pack["wood"] = int(pl.pack["wood"]) - 1
		f.add_wood(1)
		pl.say("You", "Wood on the fire.")
	else:
		pl.say("You", "No wood.")


# --- Chopping ---------------------------------------------------------------------

## Shared reach and facing for chopping and foraging. Use the simulated
## body position when an animal's camera interpolates between ticks.
static func tree_ahead(at: Vector3, fwd: Vector3) -> Vector2i:
	var map := Game.map
	var here := map.world_to_cell(at)
	var best := ParkMap.NO_CELL
	var best_d := Axe.REACH + Game.CELL * 0.5
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var c := here + Vector2i(dx, dz)
			if not map.in_bounds(c) or map.tree[map.idx_v(c)] == 0:
				continue
			var to := map.cell_center(c) - at
			to.y = 0.0
			var d := to.length()
			if d < best_d and (d < 1.0 or to.normalized().dot(fwd) > 0.5):
				best_d = d
				best = c
	return best


## The tree or fence section in front of him, within the axe's reach:
## {"tree": cell} or {"fence": edge}, or {}.
static func chop_target(pl: Player) -> Dictionary:
	var map := Game.map
	var f := pl.facing()
	var fwd := Vector3(sin(f), 0, cos(f))
	var e := faced_edge(pl)
	var best := tree_ahead(pl.position, fwd)
	if best != ParkMap.NO_CELL:
		return {"tree": best}
	if map.edge_hp(e) > 0.0:
		return {"fence": e}
	# His own cabin or lookout, right in front of him.
	for reach: float in [1.0, 2.0]:
		var c := map.world_to_cell(pl.position + fwd * reach)
		var b: Building = map.building_at(c) if map.in_bounds(c) else null
		if b != null and (b.type == HUT or b.type == TOWER):
			return {"building": b}
	var sn := Snare.near(pl.position + fwd * 1.2, 1.6)
	if sn != null:
		return {"snare": sn}
	return {}


# --- Gates ------------------------------------------------------------------------

## A gate of his (Matt, 2026-12-12: "you place it like any other fence piece";
## a fal model, `camp_gate`, tools/environment/office_props.py): a fence
## section on the map (`ParkMap.hand_gates`), so animals are kept out, drawn
## as a timber leaf between the fence's posts that swings open while he is
## within Gates.OPEN_FOOT of it. Since 2026-12-13 one mechanism with the
## park's gates (`Gates`: the leaf, its opening, vehicles through it), with
## this model and a swing as the reserve's difference; `Player.can_move` lets
## him through. Saved with the map.


## Wood back for taking `what` ("fence", "gate", "hut", "tower") down.
static func wood_back(what: String) -> int:
	return int(floor(float(COST[what]) * WOOD_BACK))


static func _give_wood(pl: Player, n: int) -> int:
	var got := mini(n, WOOD_MOST - int(pl.pack["wood"]))
	pl.pack["wood"] = int(pl.pack["wood"]) + got
	return got


## A blow of the axe landed: chop the tree or the fence it was aimed at.
static func chop(pl: Player, t: Dictionary) -> String:
	var map := Game.map
	if t.has("tree"):
		var c: Vector2i = t["tree"]
		if map.tree[map.idx_v(c)] == 0:
			return ""
		var giant := map.tree[map.idx_v(c)] == ParkMap.TREE_GIANT
		var hits := int(pl.chopping.get(c, 0)) + 1
		pl.chopping[c] = hits
		var p := map.cell_center(c)
		Audio.at("axe_chop", p + Vector3(0, 1.2, 0))
		if hits < (GIANT_CHOPS if giant else CHOPS):
			return "chop"
		pl.chopping.erase(c)
		map.remove_tree(c)
		Audio.at("tree_fall", p)
		if Game.fx != null:
			Game.fx.dust(p, 2.5 if giant else 1.5)
		var got := mini(GIANT_WOOD if giant else TREE_WOOD, WOOD_MOST - int(pl.pack["wood"]))
		pl.pack["wood"] = int(pl.pack["wood"]) + got
		# Bark and vine off it: fiber for bandages, snares and a spear.
		var fiber := mini(Ailments.TREE_FIBER, Ailments.FIBER_MOST - int(pl.pack.get("fiber", 0)))
		pl.pack["fiber"] = int(pl.pack.get("fiber", 0)) + fiber
		var more := (" and %d fiber" % fiber) if fiber > 0 else ""
		if got <= 0:
			pl.say("You", "Tree down. No room for wood.")
		else:
			pl.say("You", "Tree down: %d wood%s." % [got, more])
		return "felled"
	if t.has("snare"):
		var sn: Snare = Game.live(t["snare"])
		if sn == null:
			return ""
		sn.queue_free()
		Snare.all.erase(sn)
		var back := _give_wood(pl, 1)
		pl.say("You", "Snare taken up%s." % (": 1 wood back" if back > 0 else ""))
		return "felled"
	if t.has("fence"):
		var e: Vector3i = t["fence"]
		if map.edge_hp(e) <= 0.0:
			return ""
		var hits := int(pl.chopping.get(e, 0)) + 1
		pl.chopping[e] = hits
		Audio.at("axe_chop", pl.position + Vector3(0, 1.0, 0))
		if hits < FENCE_CHOPS:
			return "chop"
		pl.chopping.erase(e)
		var gate := map.hand_gates.has(e)
		map.remove_fence(e)
		var got := _give_wood(pl, wood_back("gate" if gate else "fence"))
		pl.say("You", "%s down: %d wood back." % ["Gate" if gate else "Fence", got])
		return "felled"
	if t.has("building"):
		var b: Building = Game.live(t["building"])
		if b == null or b.is_queued_for_deletion():
			return ""
		var cabin := b.type == HUT
		if cabin:
			var st := store_of(b)
			if int(st["wood"]) + int(st["raw"]) + int(st["cooked"]) > 0:
				pl.say("You", "Empty the locker first.")
				return ""
		var hits := int(pl.chopping.get(b, 0)) + 1
		pl.chopping[b] = hits
		Audio.at("axe_chop", pl.position + Vector3(0, 1.0, 0))
		if hits < BUILDING_CHOPS:
			return "chop"
		pl.chopping.erase(b)
		var at := b.global_position
		stores.erase(b.origin)
		if pl.home_hut == b:
			pl.home_hut = null
		BuildTool.demolish(b)
		Audio.at("tree_fall", at)
		if Game.fx != null:
			Game.fx.dust(at, 2.5)
		var got := _give_wood(pl, wood_back("hut" if cabin else "tower"))
		pl.say("You", "%s down: %d wood back." % ["Cabin" if cabin else "Lookout", got])
		return "felled"
	return ""


# --- Building ---------------------------------------------------------------------

## The cell edge he faces: the side of the cell he stands in that he looks toward.
static func faced_edge(pl: Player) -> Vector3i:
	var c := Game.map.world_to_cell(pl.position)
	var f := pl.facing()
	var fx := sin(f)
	var fz := cos(f)
	if absf(fx) > absf(fz):
		return Vector3i(c.x + 1, c.y, 1) if fx > 0.0 else Vector3i(c.x, c.y, 1)
	return Vector3i(c.x, c.y + 1, 0) if fz > 0.0 else Vector3i(c.x, c.y, 0)


## Where a hut would go: its origin, the cells BUILD_AHEAD in front of him.
static func hut_origin(pl: Player) -> Vector2i:
	var f := pl.facing()
	var ahead := pl.position + Vector3(sin(f), 0, cos(f)) * (BUILD_AHEAD + Game.CELL * 0.5)
	return Game.map.world_to_cell(ahead) - Vector2i(1, 1)


## Where a lookout would go: 3 x 3 cells, its middle a little further out.
static func tower_origin(pl: Player) -> Vector2i:
	var f := pl.facing()
	var ahead := pl.position + Vector3(sin(f), 0, cos(f)) * (BUILD_AHEAD + Game.CELL)
	return Game.map.world_to_cell(ahead) - Vector2i(1, 1)


static func fire_spot(pl: Player) -> Vector3:
	var f := pl.facing()
	var p := pl.position + Vector3(sin(f), 0, cos(f)) * 1.6
	p.y = Game.terrain.height_at(p.x, p.z)
	return p


## Why `what` cannot go up in front of him now, or "".
static func build_problem(pl: Player, what: String) -> String:
	if int(pl.pack["wood"]) < int(COST[what]):
		return "Needs %d wood. You have %d." % [COST[what], pl.pack["wood"]]
	if FIBER.has(what) and int(pl.pack.get("fiber", 0)) < int(FIBER[what]):
		return "Needs %d fiber. You have %d." % [FIBER[what], int(pl.pack.get("fiber", 0))]
	var map := Game.map
	match what:
		"snare":
			var c := map.world_to_cell(fire_spot(pl))
			if not map.in_bounds(c) or map.is_water(c) or map.building_at(c) != null:
				return "Not on water or against a building."
			if Snare.near(fire_spot(pl), 3.0) != null:
				return "A snare is here already."
		"fence":
			var e := faced_edge(pl)
			if not map.can_place_fence(e):
				return "A fence can't go there."
		"gate":
			# On a bare edge, or in place of a fence section of his that stands there.
			var e := faced_edge(pl)
			if map.hand_gates.has(e):
				return "A gate is here already."
			if map.edge_hp(e) <= 0.0 and not map.can_place_fence(e):
				return "A gate can't go there."
		"fire":
			var c := map.world_to_cell(fire_spot(pl))
			if not map.in_bounds(c) or map.is_water(c) or map.building_at(c) != null:
				return "Not on water or against a building."
			if Campfire.near(fire_spot(pl), 2.5, false) != null:
				return "A fire is here already."
		"hut":
			var why := BuildTool.site_problem(HUT, hut_origin(pl), _hut_rot(pl))
			if why != "":
				return "A cabin needs clear, level ground."
		"tower":
			var why := BuildTool.site_problem(TOWER, tower_origin(pl), _hut_rot(pl))
			if why != "":
				return "A lookout needs clear, level ground."
	return ""


## Left mouse with building in hand: put up `pl.build_pick`.
static func build(pl: Player) -> bool:
	var what := pl.build_pick
	var why := build_problem(pl, what)
	if why != "":
		pl.say("You", why)
		return false
	pl.pack["wood"] = int(pl.pack["wood"]) - int(COST[what])
	if FIBER.has(what):
		pl.pack["fiber"] = int(pl.pack.get("fiber", 0)) - int(FIBER[what])
	match what:
		"snare":
			Snare.make(pl.get_parent(), fire_spot(pl))
			pl.say("You", "Snare set.")
		"fence":
			var e := faced_edge(pl)
			var one: Array[Vector3i] = [e]
			Game.map.add_fences(one)
			Audio.at("axe_chop", pl.position + Vector3(0, 0.6, 0), -3.0, 1.3)
			pl.say("You", "Fence up. %d wood left." % pl.pack["wood"])
		"gate":
			var e := faced_edge(pl)
			if Game.map.edge_hp(e) <= 0.0:
				var one: Array[Vector3i] = [e]
				Game.map.add_fences(one)
			Game.map.set_hand_gate(e, true)
			Audio.at("axe_chop", pl.position + Vector3(0, 0.6, 0), -3.0, 1.3)
			pl.say("You", "Gate up. %d wood left." % pl.pack["wood"])
		"fire":
			Campfire.make(pl.get_parent(), fire_spot(pl), Campfire.FUEL_PER_WOOD * int(COST["fire"]))
			pl.say("You", "Fire lit.")
		"hut":
			var o := hut_origin(pl)
			for c in BuildTool._rect_cells(o, Building.footprint(HUT, _hut_rot(pl))):
				Game.map.remove_tree(c as Vector2i)
			var b := BuildTool.spawn_building(HUT, o, _hut_rot(pl))
			stores[b.origin] = empty_pack()
			pl.home_hut = b
			Audio.ui("ui_build")
			pl.say("You", "Cabin built. %s at the door goes in." % Keys.short("use"))
		"tower":
			var o := tower_origin(pl)
			for c in BuildTool._rect_cells(o, Building.footprint(TOWER, _hut_rot(pl))):
				Game.map.remove_tree(c as Vector2i)
			BuildTool.spawn_building(TOWER, o, _hut_rot(pl))
			Audio.ui("ui_build")
			pl.say("You", "Lookout built. Walk in to climb.")
	return true


## His lookout within TOWER_REACH, or null.
static func tower_near(p: Vector3) -> Building:
	for b in Game.buildings:
		if b.type != TOWER or not is_instance_valid(b):
			continue
		var mid := b.global_position
		if Vector2(mid.x - p.x, mid.z - p.z).length() <= TOWER_REACH:
			return b
	return null


## The hut faces him: its front (+Z) toward where he stands.
static func _hut_rot(pl: Player) -> int:
	var f := wrapf(pl.facing() + PI, 0.0, TAU)
	return posmod(roundi(f / (PI * 0.5)), 4)


# --- Huts --------------------------------------------------------------------------

## His hut within HUT_REACH, or null.
static func hut_near(p: Vector3) -> Building:
	for b in Game.buildings:
		if b.type != HUT or not is_instance_valid(b):
			continue
		var mid := b.global_position
		if Vector2(mid.x - p.x, mid.z - p.z).length() <= HUT_REACH:
			return b
	return null


## The cabin whose locker he can reach: the one he is inside, or null.
static func locker_of(pl: Player) -> Building:
	if pl.inside != null and is_instance_valid(pl.inside) and is_instance_valid(pl.inside.building) and pl.inside.building.type == HUT:
		return pl.inside.building
	return null


static func store_of(b: Building) -> Dictionary:
	if not stores.has(b.origin):
		stores[b.origin] = empty_pack()
	return stores[b.origin]


## Everything he carries into the hut's store (`into`), or all of it out
## again as far as he can carry it.
static func move_store(pl: Player, b: Building, into: bool) -> void:
	var s := store_of(b)
	var from: Dictionary = pl.pack if into else s
	var to: Dictionary = s if into else pl.pack
	for k in ["wood", "raw", "cooked"]:
		var n := int(from[k])
		if not into:
			if k == "wood":
				n = mini(n, WOOD_MOST - int(to["wood"]))
			else:
				n = mini(n, MEAT_MOST - meat(to))
		from[k] = int(from[k]) - n
		if k == "wood":
			to[k] = int(to[k]) + n
		else:
			Ailments.add_meat(to, k, n, float(from.get(k + "_t", 0.0)))
	pl.say("You", "Stored in the locker." if into else "Taken from the locker.")


## One kind ("wood", "raw", "cooked"), up to `n`, between his pack and a hut's
## store (the inventory's slots, a right click). How many moved.
static func move_kind(pl: Player, b: Building, kind: String, into: bool, n: int) -> int:
	var s := store_of(b)
	var from: Dictionary = pl.pack if into else s
	var to: Dictionary = s if into else pl.pack
	n = mini(n, int(from[kind]))
	if not into:
		n = mini(n, WOOD_MOST - int(to["wood"]) if kind == "wood" else MEAT_MOST - meat(to))
	if n <= 0:
		if not into:
			pl.say("You", "No room.")
		return 0
	from[kind] = int(from[kind]) - n
	if kind == "wood":
		to[kind] = int(to[kind]) + n
	else:
		Ailments.add_meat(to, kind, n, float(from.get(kind + "_t", 0.0)))
	return n


# --- Saving -------------------------------------------------------------------------

# --- The pack he drops when he dies ---------------------------------------------

## Leaves what he carried (wood and meat; the canteen stays on him) where he
## stands. True if there was anything.
static func drop_pack(pl: Player) -> bool:
	var p := pl.pack
	if int(p["wood"]) + int(p["raw"]) + int(p["cooked"]) <= 0:
		return false
	var at := pl.global_position
	at.y = Game.map.ground_y(at.x, at.z) if Game.map != null else at.y
	dropped = {"p": at, "wood": int(p["wood"]), "raw": int(p["raw"]), "cooked": int(p["cooked"]),
		"raw_t": float(p.get("raw_t", 0.0)), "cooked_t": float(p.get("cooked_t", 0.0))}
	p["wood"] = 0
	p["raw"] = 0
	p["cooked"] = 0
	_show_drop(pl.get_parent())
	return true


static func pack_near(p: Vector3) -> bool:
	if dropped.is_empty():
		return false
	var at: Vector3 = dropped["p"]
	return Vector2(at.x - p.x, at.z - p.z).length() <= PACK_REACH


## E at it: as much as he can carry back into his pack.
static func take_pack(pl: Player) -> void:
	if dropped.is_empty():
		return
	var p := pl.pack
	var wood := mini(int(dropped["wood"]), WOOD_MOST - int(p["wood"]))
	p["wood"] = int(p["wood"]) + wood
	var room := MEAT_MOST - meat(p)
	var cooked := mini(int(dropped["cooked"]), room)
	var raw := mini(int(dropped["raw"]), room - cooked)
	Ailments.add_meat(p, "cooked", cooked, float(dropped.get("cooked_t", 0.0)))
	Ailments.add_meat(p, "raw", raw, float(dropped.get("raw_t", 0.0)))
	dropped["wood"] = int(dropped["wood"]) - wood
	dropped["cooked"] = int(dropped["cooked"]) - cooked
	dropped["raw"] = int(dropped["raw"]) - raw
	if int(dropped["wood"]) + int(dropped["raw"]) + int(dropped["cooked"]) <= 0:
		dropped = {}
		pl.say("You", "Pack recovered.")
	else:
		pl.say("You", "Took what fits.")
	_show_drop(pl.get_parent())


## A bedroll and bag on the ground where the pack lies (code-built, a few boxes).
static func _show_drop(parent: Node) -> void:
	if _drop_node != null and not is_instance_valid(_drop_node):
		_drop_node = null
	if dropped.is_empty():
		if _drop_node != null:
			_drop_node.queue_free()
			_drop_node = null
		return
	if _drop_node == null:
		if parent == null:
			return
		var mb := MeshBuilder.new()
		mb.mat = Tex.S_CANVAS
		mb.add_box(Transform3D(Basis(), Vector3(0, 0.22, 0)), Vector3(0.5, 0.44, 0.3), Color(0.36, 0.33, 0.22))
		mb.add_box(Transform3D(Basis(), Vector3(0, 0.47, 0)), Vector3(0.44, 0.08, 0.26), Color(0.3, 0.27, 0.18))
		mb.add_box(Transform3D(Basis(), Vector3(0, 0.1, 0.32)), Vector3(0.62, 0.2, 0.2), Color(0.28, 0.36, 0.3))
		_drop_node = MeshInstance3D.new()
		_drop_node.mesh = mb.commit()
		parent.add_child(_drop_node)
	_drop_node.global_position = dropped["p"]


static func to_dict() -> Dictionary:
	var fires: Array = []
	for f in Campfire.all:
		if is_instance_valid(f) and not f.is_queued_for_deletion():
			fires.append([snappedf(f.global_position.x, 0.01), snappedf(f.global_position.y, 0.01), snappedf(f.global_position.z, 0.01), snappedf(f.fuel, 0.1)])
	var keep: Array = []
	for o: Vector2i in stores:
		var s: Dictionary = stores[o]
		keep.append([o.x, o.y, s["wood"], s["raw"], s["cooked"], snappedf(float(s.get("raw_t", 0.0)), 0.1), snappedf(float(s.get("cooked_t", 0.0)), 0.1)])
	var pack: Dictionary = Game.player.pack if Game.player != null else empty_pack()
	var record := {}
	if Game.player != null:
		var pl := Game.player
		record = {"alive": snappedf(pl.alive_time, 0.1), "best": snappedf(pl.best_alive, 0.1), "kills": pl.life_kills.duplicate(),
			"most": pl.most_kills, "shot": snappedf(pl.longest_shot, 0.1), "deaths": pl.deaths,
			"ail": [snappedf(pl.bleed, 0.001), snappedf(pl.sprain, 0.1), pl.sprain_bound, snappedf(pl.sick, 0.1), snappedf(pl.wet, 0.01), snappedf(pl.cold, 0.01)]}
		if pl.spear != null and pl.spear.lying:
			var sp := pl.spear.global_position
			record["spear"] = [snappedf(sp.x, 0.01), snappedf(sp.y, 0.01), snappedf(sp.z, 0.01)]
	if Game.player != null and Game.player.home_hut != null and is_instance_valid(Game.player.home_hut):
		record["home"] = [Game.player.home_hut.origin.x, Game.player.home_hut.origin.y]
	var out := {"fires": fires, "stores": keep, "pack": pack.duplicate(), "record": record}
	var snares: Array = []
	for sn in Snare.all:
		if is_instance_valid(sn) and not sn.is_queued_for_deletion():
			snares.append([snappedf(sn.global_position.x, 0.01), snappedf(sn.global_position.z, 0.01), snappedf(sn.wait, 0.1), sn.caught, snappedf(sn.held, 0.1)])
	if not snares.is_empty():
		out["snares"] = snares
	if not dropped.is_empty():
		var at: Vector3 = dropped["p"]
		out["dropped"] = [snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01), dropped["wood"], dropped["raw"], dropped["cooked"]]
	if Game.player != null:
		out["body"] = _owner_body(Game.player)
		var chops := _chop_rows(Game.player)
		if not chops.is_empty():
			out["chopping"] = chops
	return out


static func from_dict(d: Dictionary) -> void:
	stores = {}
	for row: Array in d.get("stores", []):
		stores[Vector2i(int(row[0]), int(row[1]))] = {"wood": int(row[2]), "raw": int(row[3]), "cooked": int(row[4]),
			"raw_t": float(row[5]) if row.size() > 5 else 0.0, "cooked_t": float(row[6]) if row.size() > 6 else 0.0}
	_pending = d


## Hunger, thirst, where he stands and what he holds. The camera is not here.
## `chopping` is beside it: a save cannot hold a cell, a fence edge or a building.
static func _owner_body(pl: Player) -> Dictionary:
	var p := pl.position
	return {
		"hunger": snappedf(pl.hunger, 0.001), "thirst": snappedf(pl.thirst, 0.001),
		"bladder": snappedf(pl.bladder, 0.001), "energy": snappedf(pl.energy, 0.001),
		"health": snappedf(pl.health, 0.001),
		"position": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)],
		"heading": snappedf(pl.heading, 0.001), "stance": int(pl.stance),
		"held": pl.held, "last_held": pl.last_held, "torch": pl.torch_on,
	}


## ["t", x, y, hits] a tree, ["f", x, y, axis, hits] a fence edge,
## ["b", origin x, origin y, hits] a cabin or a lookout (its origin, the id its own save uses).
static func _chop_rows(pl: Player) -> Array:
	var rows: Array = []
	for k in pl.chopping:
		var hits := int(pl.chopping[k])
		if k is Vector2i:
			rows.append(["t", k.x, k.y, hits])
		elif k is Vector3i:
			rows.append(["f", k.x, k.y, k.z, hits])
		elif k is Building and is_instance_valid(k):
			rows.append(["b", k.origin.x, k.origin.y, hits])
	return rows


## Once the player stands: his pack, his body and the fires come back.
static func restore(pl: Player) -> void:
	if _pending.is_empty():
		return
	var pack: Dictionary = _pending.get("pack", {})
	for k in ["wood", "raw", "cooked"]:
		pl.pack[k] = int(pack.get(k, 0))
	pl.pack["water"] = int(pack.get("water", Survival.CANTEEN))
	for k in ["fiber", "spear"]:
		pl.pack[k] = int(pack.get(k, 0))
	pl.pack["bandage"] = int(pack.get("bandage", Ailments.BANDAGES))
	for k in ["raw_t", "cooked_t"]:
		pl.pack[k] = float(pack.get(k, 0.0))
	var record: Dictionary = _pending.get("record", {})
	pl.alive_time = float(record.get("alive", 0.0))
	pl.best_alive = float(record.get("best", 0.0))
	pl.life_kills = record.get("kills", {}).duplicate()
	pl.most_kills = int(record.get("most", 0))
	pl.longest_shot = float(record.get("shot", 0.0))
	pl.deaths = int(record.get("deaths", pl.deaths))
	var ail: Array = record.get("ail", [])
	if ail.size() == 6:
		pl.bleed = float(ail[0])
		pl.sprain = float(ail[1])
		pl.sprain_bound = bool(ail[2])
		pl.sick = float(ail[3])
		pl.wet = float(ail[4])
		pl.cold = float(ail[5])
	var lay: Array = record.get("spear", [])
	if lay.size() == 3 and pl.spear != null:
		pl.spear.lie_at(Vector3(float(lay[0]), float(lay[1]), float(lay[2])))
	for row: Array in _pending.get("snares", []):
		Snare.make(pl.get_parent(), Vector3(float(row[0]), 0, float(row[1])), float(row[2]), bool(row[3]), float(row[4]))
	var home: Array = record.get("home", [])
	if home.size() == 2:
		var o := Vector2i(int(home[0]), int(home[1]))
		for b in Game.buildings:
			if is_instance_valid(b) and b.type == HUT and b.origin == o:
				pl.home_hut = b
	# Saves from before 2026-12-13 kept his gates here; the map keeps them now.
	for g: Array in _pending.get("gates", []):
		var e := Vector3i(int(g[0]), int(g[1]), int(g[2]))
		if Game.map.edge_hp(e) > 0.0:
			Game.map.set_hand_gate(e, true)
	var d: Array = _pending.get("dropped", [])
	if d.size() == 6:
		dropped = {"p": Vector3(float(d[0]), float(d[1]), float(d[2])), "wood": int(d[3]), "raw": int(d[4]), "cooked": int(d[5])}
		_show_drop(pl.get_parent())
	for row: Array in _pending.get("fires", []):
		var f := Campfire.make(pl.get_parent(), Vector3(float(row[0]), float(row[1]), float(row[2])), float(row[3]))
		if f.fuel <= 0.0:
			f._show()
	# A save from before this has no body: he keeps the fresh one, as he did.
	var body: Dictionary = _pending.get("body", {})
	if not body.is_empty():
		pl.hunger = float(body.get("hunger", pl.hunger))
		pl.thirst = float(body.get("thirst", pl.thirst))
		pl.bladder = float(body.get("bladder", pl.bladder))
		pl.energy = float(body.get("energy", pl.energy))
		pl.health = float(body.get("health", pl.health))
		pl.stance = clampi(int(body.get("stance", pl.stance)), 0, 2) as Player.Stance
		pl.held = String(body.get("held", pl.held))
		pl.last_held = String(body.get("last_held", pl.last_held))
		pl.torch_on = bool(body.get("torch", pl.torch_on))
		var at: Array = body.get("position", [])
		var face := float(body.get("heading", pl.heading))
		if at.size() == 3:
			# The camera stands him where it looks the first time he walks. This puts him back.
			pl.keep_where(Vector3(float(at[0]), float(at[1]), float(at[2])), face)
		else:
			pl.heading = face
	for row: Array in _pending.get("chopping", []):
		if row.is_empty():
			continue
		var kind := String(row[0])
		if kind == "t" and row.size() >= 4:
			pl.chopping[Vector2i(int(row[1]), int(row[2]))] = int(row[3])
		elif kind == "f" and row.size() >= 5:
			pl.chopping[Vector3i(int(row[1]), int(row[2]), int(row[3]))] = int(row[4])
		elif kind == "b" and row.size() >= 4:
			var origin := Vector2i(int(row[1]), int(row[2]))
			for built in Game.buildings:
				if is_instance_valid(built) and built.origin == origin:
					pl.chopping[built] = int(row[3])
					break
	_pending = {}


static func reset() -> void:
	stores = {}
	_pending = {}
	dropped = {}
	_drop_node = null
	Campfire.all.clear()
	Snare.all.clear()
