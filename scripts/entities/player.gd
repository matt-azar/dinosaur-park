class_name Player
extends Node3D
## The park's owner on foot (walk mode: Tab). Walks the park with WASD (R
## switches to running and back, Shift runs while held), bumping into buildings and fences on the grid, wading and swimming through water (there is
## no physics); stands on bridge decks. F (use) talks to the guest or staff member in
## front, or uses the building there: food, drinks, restrooms, seats, the
## safari tour, the bus, viewing platforms, towers and domes, and a night at the
## resort, and takes the controls of a helicopter standing on its Helipad
## (busy "fly"; see Helicopter). F at a building with a room goes in (busy
## "inside"; see Interior): they walk about it, talk to whoever works there and
## leave by the door. Has light needs of their own. On foot he is prey
## (Matt, 2026-12-11): a carnivore in the same region hunts him (see
## `Dinosaur._hunt_owner`), its bites take `health`, which comes back once he
## is out of harm's way, and at none he is knocked down (`_mauled`): the
## paramedics take him to the nearest First Aid Clinic (else the headquarters
## or the gate) and the park pays `MAUL_BILL`. He never dies.
## In a nature reserve (Matt, 2026-12-11) he carries a rifle on foot
## (`rifle`, see Rifle), crouches and lies down (C goes round `stance`: animals
## make him out from less far, `noticed_by`), and must eat and drink to live
## (see Survival): there he can die, and dying returns him to the park view.
## A chat cheers a guest up for the rest of their visit (once each), and spurs a
## member of staff on: they work and drive BOOST times as fast for BOOST_TIME.
## CameraRig places the camera; Hud shows the needs, the prompt and replies.

const WALK_SPEED := 1.6
const RUN_SPEED := 5.5
const SWIM_SPEED := 1.3
const SWIM_FAST := 2.0      # with Shift or running on
## Water deeper than this is swum, shallower is waded (meters).
const SWIM_DEPTH := 1.15
const REACH := 3.0          # how far F (use) reaches, meters
const EYE := 1.65
const BOOST := 1.3
const BOOST_TIME := 120.0   # game-seconds
## Prey (Matt, 2026-12-11: carnivores hunt the owner on foot; the figures are
## ours). A bite takes the attacker's attack x dt / OWNER_HP of his health: a
## grown raptor needs about four seconds, a tyrannosaur under one.
const OWNER_HP := 60.0
const HEAL_AFTER := 6.0     # game-seconds unhurt before health comes back
const HEAL_TIME := 90.0     # game-seconds from nothing to full
## How long after being knocked down nothing hunts him (game-seconds).
const SPARED := 45.0
## What the hospital costs the park ("Medical").
const MAUL_BILL := 2500
## A chase is given up once he is this far ahead (meters).
const OUTRAN := 60.0
## In a reserve a hunter keeps after him further: he may have shot at it from afar.
const OUTRAN_WILD := 110.0


static func outran() -> float:
	return OUTRAN_WILD if Game.reserve else OUTRAN

## Standing, crouching or lying down (C, in a reserve only).
enum Stance { STAND, CROUCH, PRONE }
const CROUCH_SPEED := 1.1
const PRONE_SPEED := 0.45
const STANCE_EYE := [1.65, 1.05, 0.38]
## How far off an animal makes him out, as a share of its usual reach.
const STANCE_SEEN := [1.0, 0.55, 0.3]
## The most `stealth()` can be (running, standing): reaches beyond this times
## an animal's own are never checked.
const STEALTH_MOST := 1.4
const NIGHT_SEEN := 0.65
const TORCH_SEEN := 1.3         # the torch lit in the dark: he shows further off than by day       # a reserve's night: the share of his showing that is left in the dark
var stance := Stance.STAND
var rifle: Rifle = null
## A reserve on foot (Camp): what is in his hands (Q: "rifle", "axe",
## "build"), what he carries, what he means to build, the inventory open (I),
## blows landed on trees and fence sections not yet down.
var axe: Axe = null
var held := "rifle"
var last_held := "axe"          # Q swaps back to it, as in most shooters
var torch_on := false           # L in a reserve: a torch that lights the way and shows him up
var _torch: SpotLight3D
var hurt_from := Vector3.INF    # where the last bite came from (the Hud's red arc)
var hurt_dir_t := 0.0           # real seconds the arc still shows
var home_hut: Building = null   # where he wakes after a death: the hut he last slept in or built
var _fell := false              # died on foot: the next walk starts at his hut
var pack := Camp.empty_pack()
var build_pick := "fence"
var pack_open := false
## At the computer in his office (Interior._room_hq): the mouse is free and the
## Hud shows the office window until he closes it or walks off.
var at_desk := false
## A window the Hud should open for something he used indoors ("" for none).
var want_window := ""
var chopping := {}
var _ghost: MeshInstance3D
var deaths := 0
# The survival record in a reserve (Survival): this life on foot and the best.
var alive_time := 0.0           # game-seconds on foot since he last died
var best_alive := 0.0
var life_kills := {}            # species or livestock kind -> animals he shot this life
var most_kills := 0
var longest_shot := 0.0         # meters, any life
var hunger := 0.1
var thirst := 0.1
var bladder := 0.1
var energy := 1.0
var health := 1.0
# What else ails him in a reserve (Ailments).
var bleed := 0.0                # health he still has to lose to an open wound
var sprain := 0.0               # game-seconds his sprained leg has left
var sprain_bound := false
var sick := 0.0                 # game-seconds of sickness left
var wet := 0.0                  # 0..1, from rain or a swim
var cold := 0.0                 # 0..1, chilled through at 1
var spear: Spear
var _bite_sum := 0.0
var _bite_at := -100.0
var _bite_rolled := false
var circled_at := -1000.0       # `alive_time` when he was last told the pack circles his fire
## Always false: he is never killed (Dinosaur._valid_prey reads it).
var dead := false
var _hurt_t := 0.0          # game-seconds since the last bite
var _spared := 0.0          # game-seconds left before anything hunts him again
## 1 just bitten, fading: the Hud's red flash.
var hurt_flash := 0.0
## How often he has been knocked down (tests).
var maulings := 0
## What they are doing instead of walking: "", "sit", "ride", "bus_wait", "view" (in
## the balloon's basket), "deck" (walking a viewing deck), "sleep", "inside", "fly", "drive".
## Walking along a road under the footbridge that crosses it (not up on its deck).
var under_deck := false
## In water too deep to stand in: they swim (see `_wet`). 0..1, eased, for the pose.
var swimming := false
var _swim := 0.0
var _splash_t := 0.0
var busy := ""
var riding: Vehicle = null
var balloon: Balloon = null
var heli: Helicopter = null       # the helicopter they are flying
var driving: Node3D = null        # the Vehicle or Medic buggy they are driving (busy "drive")
var wait_stop: Building = null    # the bus stop they are waiting at
var view_eye := Vector3.INF       # where they look from up a tower or in a dome
var inside: Interior = null       # the room they are in (busy "inside")
## In a viewing building (busy "deck"): he walks in from the ground and up its
## stairs, or down its dome entrance's stairs and through the tunnel, on its
## floors (`walkway`, see Walkway), and off it again onto the ground. `deck` is
## the deck it leads to (a platform's landing, a tower's deck or a dome's
## floor, see Deck), whose guests he can talk to; `_piece` the floor he is on.
var deck: Deck = null
var walkway: Walkway = null
var _piece := -1
var _deck_said := false
var heading := 0.0
## Where a load put him, until the first time he walks. Entering walk mode
## stands him where the camera looks; `_reclaim_where` puts him back that once.
var _kept_at := Vector3.INF
var _kept_heading := 0.0
var moving := false
## R toggles running (Shift runs while held either way).
## Running is how he moves unless the toggle has set him walking (Matt, 2026-12-12:
## "Make running the default movement mode for the player in all game modes. Hitting
## the toggle for the first time makes you walk").
var run_on := true
## Space on foot: a small jump (Matt, 2026-12-12). `leap` is how far his feet are off the ground.
const JUMP_SPEED := 4.2      # m/s upward at the start: about 0.7 m high, two thirds of a second in the air (ours)
const JUMP_FALL := 13.0      # m/s2
var leap := 0.0
var _leap_v := 0.0
## Staff spurred on by a chat: Object -> game-seconds left.
var boosts := {}
## The last line someone said to them (Hud shows it for a few seconds).
var reply := ""
var _served := -1          # counter replies heard, so they take turns
## The conversation with a staff character (StaffStory), {} when there is
## none: "id", "who" (Node3D), "name", "node" (the line just said), "text",
## "fact" (a remark on the park, shown with the greeting), "at" (where it began).
var talk := {}
## Counts up whenever the conversation changes (the Hud redraws its panel).
var talk_rev := 0
const TALK_REACH := 3.2    # walking this far from where it began ends it
var reply_t := 0.0

var animal: AnimalControl
var rig: CameraRig = null
var _model: MultiMeshInstance3D
var _seated: MeshInstance3D
var _look := Vector4i(5, 1, 2, 3)
var _type := 0
var _phase := 0.0
var _gait := Gait.new()
var _gait_rest := Vector3.ZERO
var _busy_t := 0.0
var _speed_before := 1.0
var _sleep_day := -1
var _door_cell := Vector2i.ZERO   # where they stood when they went indoors
var _prone := 0.0          # 0 standing .. 1 lying flat (drawing)
## The animated owner (OwnerBody) in place of the crowd figure, in every park.
var body: OwnerBody = null


func _ready() -> void:
	_type = Person.TYPE_SURVIVAL if Game.reserve else Person.types_for("Adult")[0]
	_model = Person.single(_type, _look)
	add_child(_model)
	if OwnerBody.available():
		body = OwnerBody.new()
		body.player = self
		add_child(body)
		_model.visible = false
	if Game.has(&"kit"):
		rifle = Rifle.new()
		rifle.player = self
		add_child(rifle)
		axe = Axe.new()
		axe.player = self
		add_child(axe)
		spear = Spear.new()
		spear.player = self
		add_child(spear)
		Camp.restore(self)
		Outpost.restore(self)


## He carries the rifle: in a reserve, walking on foot (not swimming, not talking).
func armed() -> bool:
	return rifle != null and held == "rifle" and Game.has(&"kit") and rig != null and rig.walking() and (busy == "" or on_lookout()) and not swimming and talk.is_empty()


## On the deck of his lookout in a reserve (not on its stairs): he may shoot from there.
func on_lookout() -> bool:
	return busy == "deck" and walkway != null and walkway.is_deck(_piece) and is_instance_valid(walkway.building) and walkway.building.type == Camp.TOWER


## 1, 2, 3 pick the rifle, the axe or building, Q swaps back to the last one
## (a reserve on foot, as in most shooters).
const TOOLS := ["rifle", "axe", "build"]
const TOOL_NAMES := {"rifle": "Rifle", "axe": "Axe", "build": "Build", "dart": "Darts", "spear": "Spear"}

func cycle_tool() -> void:
	if rifle == null or busy != "":
		return
	set_held(TOOLS[(TOOLS.find(held) + 1) % TOOLS.size()])


## Q: back to what he held before.
func swap_tool() -> void:
	if rifle == null or busy != "":
		return
	set_held(last_held if last_held != held else TOOLS[(TOOLS.find(held) + 1) % TOOLS.size()])


func set_held(what: String) -> void:
	if rifle == null:
		return
	if what != held:
		last_held = held
	held = what
	rifle.sighting = false
	if what == "build":
		say("You", "%s: %s. Right click builds." % [Camp.NAMES[build_pick], Camp.cost_text(build_pick)])
	elif what == "spear":
		say("You", "Spear. Left thrusts, right throws.")


## The hotbar (Matt, 2026-12-12, as Minecraft's: the number keys and the wheel): the
## rifle, the axe, a spear once made, and a mission's darts last. What he can build
## is picked in the inventory only (Matt, same day: "Take Fence, Gate, Fire, Cabin,
## Tower, Snare out of the bottom bar. Leave them in the inventory for now").
func hotbar() -> Array:
	var bar: Array = ["rifle", "axe"]
	if int(pack.get("spear", 0)) > 0:
		bar.append("spear")   # once he has made one (Ailments.make)
	if rifle != null and rifle.darts_max > 0:
		bar.append("dart")
	return bar


## Which hotbar slot is in his hands.
func hot() -> String:
	if held == "build":
		return build_pick
	if held == "rifle" and rifle != null and rifle.ammo == "dart":
		return "dart"
	return held


func set_hot(what: String) -> void:
	if rifle == null or busy != "" or not (hotbar().has(what) or Camp.BUILDS.has(what)):
		return
	if what == "rifle" or what == "dart":
		set_held("rifle")
		rifle.set_ammo("dart" if what == "dart" else "round")
	elif what == "axe" or what == "spear":
		set_held(what)
	else:
		var same := held == "build" and build_pick == what
		build_pick = what
		if held != "build":
			set_held("build")
		elif not same:
			say("You", "%s: %s. Right click builds." % [Camp.NAMES[build_pick], Camp.cost_text(build_pick)])


## The wheel: the next or last hotbar slot.
func cycle_hot(step: int) -> void:
	var bar := hotbar()
	var i := bar.find(hot())
	if i < 0:
		# Building in hand (picked in the inventory): the wheel goes back to the tools.
		set_hot(bar[0] if step > 0 else bar[-1])
		return
	set_hot(bar[posmod(i + step, bar.size())])


## The next or last thing to build (tests).
func cycle_build(step: int) -> void:
	var i := Camp.BUILDS.find(build_pick)
	build_pick = Camp.BUILDS[posmod(i + step, Camp.BUILDS.size())]


## Animal commands follow the same input restrictions as the owner's kit.
## Queue the press here. The herd tick resolves contact and consumes food.
func _input(event: InputEvent) -> void:
	if animal == null or not animal.alive() or Game.speed <= 0.0 or keys_taken() or rig.cursor_free():
		return
	if Keys.pressed(event, "bite"):
		use_held()
	elif Keys.pressed(event, "eat"):
		animal.meal_requested = true
	elif Keys.pressed(event, "use") or Keys.pressed(event, "sip"):
		animal.drink_requested = true
	else:
		return
	get_viewport().set_input_as_handled()


## A mouse button on foot in a reserve, by what is in his hands: the left one
## fires or chops, the right one builds (Matt, 2026-12-12: as in Minecraft).
func use_held(right := false) -> void:
	if animal != null:
		if not right:
			animal.attack_requested = true
		return
	if (busy != "" and not (held == "rifle" and on_lookout())) or swimming or not talk.is_empty():
		return
	match held:
		"rifle":
			if armed() and not right:
				rifle.fire()
		"axe":
			if axe != null and not right:
				axe.swing()
		"spear":
			if spear != null and right:
				spear.throw()
			elif spear != null:
				spear.thrust()
		"build":
			if right:
				Camp.build(self)


## The frame that shows where the thing he is building will go, green or red.
func _show_ghost() -> void:
	var want := held == "build" and Game.has(&"kit") and rig != null and rig.walking() and busy == "" and not swimming
	if not want:
		if _ghost != null:
			_ghost.visible = false
		return
	if _ghost == null:
		_ghost = MeshInstance3D.new()
		_ghost.top_level = true
		_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost.mesh = BoxMesh.new()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.no_depth_test = false
		_ghost.material_override = m
		add_child(_ghost)
	var ok := Camp.build_problem(self, build_pick) == ""
	(_ghost.material_override as StandardMaterial3D).albedo_color = Color(0.3, 1.0, 0.4, 0.35) if ok else Color(1.0, 0.3, 0.25, 0.35)
	var box := _ghost.mesh as BoxMesh
	var map := Game.map
	_ghost.visible = true
	match build_pick:
		"fence", "gate":
			var e := Camp.faced_edge(self)
			var cs := map.edge_cells(e)
			var mid := (map.cell_center(cs[0]) + map.cell_center(cs[1])) * 0.5
			mid.y = Game.terrain.height_at(mid.x, mid.z) + 0.6
			box.size = Vector3(0.12, 1.2, Game.CELL) if e.z == 1 else Vector3(Game.CELL, 1.2, 0.12)
			_ghost.global_transform = Transform3D(Basis.IDENTITY, mid)
		"snare":
			var p := Camp.fire_spot(self)
			box.size = Vector3(0.8, 0.5, 0.8)
			_ghost.global_transform = Transform3D(Basis.IDENTITY, p + Vector3(0, 0.25, 0))
		"fire":
			var p := Camp.fire_spot(self)
			box.size = Vector3(1.2, 0.3, 1.2)
			_ghost.global_transform = Transform3D(Basis.IDENTITY, p + Vector3(0, 0.15, 0))
		"tower":
			var o := Camp.tower_origin(self)
			var mid := map.cell_center(o + Vector2i(1, 1))
			mid.y = Game.terrain.height_at(mid.x, mid.z) + 4.5
			box.size = Vector3(Game.CELL * 3, 9.0, Game.CELL * 3)
			_ghost.global_transform = Transform3D(Basis.IDENTITY, mid)
		"hut":
			var o := Camp.hut_origin(self)
			var a := map.cell_center(o) - Vector3(Game.CELL, 0, Game.CELL) * 0.5
			var mid := a + Vector3(Game.CELL, 0, Game.CELL)
			mid.y = Game.terrain.height_at(mid.x, mid.z) + 1.5
			box.size = Vector3(Game.CELL * 2, 3.0, Game.CELL * 2)
			_ghost.global_transform = Transform3D(Basis.IDENTITY, mid)


## C: crouch or stand up again (from lying down, up to a crouch).
func toggle_crouch() -> void:
	_set_stance(Stance.STAND if stance == Stance.CROUCH else Stance.CROUCH)


## Z (a tap): lie down or get up again.
func toggle_prone() -> void:
	_set_stance(Stance.STAND if stance == Stance.PRONE else Stance.PRONE)


func _set_stance(to: Stance) -> void:
	if busy != "":
		return
	if water_depth() > 0.3:
		stance = Stance.STAND
		return
	stance = to


## What he is doing, for the Hud.
func stance_name() -> String:
	if busy == "camp":
		return "Asleep in the cabin" if hut != null else "Asleep"
	if on_lookout():
		return "On the lookout"
	if swimming:
		return "Swimming"
	return ["Running" if running() else ("Walking" if moving else "Standing"), "Crouching", "Lying down"][stance]


## How far off a herbivore would make him out in the open just now (cover
## hides him more): the reach of a wary one times `stealth()`.
func seen_from() -> float:
	return Dinosaur.OWNER_WARY * stealth()


## L in a reserve on foot: the torch on or off.
func toggle_torch() -> void:
	torch_on = not torch_on
	if torch_on and not Game.dark():
		say("You", "Torch on. Animals see it.")


## The torch: a spot light from his eye along the view, while he is on foot.
func _show_torch() -> void:
	var want := torch_on and Game.has(&"kit") and rig != null and rig.walking() and busy in ["", "deck"] and not swimming
	if not want:
		if _torch != null:
			_torch.visible = false
		return
	if _torch == null:
		_torch = SpotLight3D.new()
		_torch.top_level = true
		_torch.light_color = Color(1.0, 0.93, 0.78)
		_torch.light_energy = 2.6
		_torch.spot_range = 38.0
		_torch.spot_angle = 24.0
		_torch.spot_attenuation = 0.8
		_torch.shadow_enabled = false
		add_child(_torch)
	_torch.visible = true
	var cam := rig.camera
	var dir := -cam.global_basis.z
	var from := eye() + Vector3.UP * 0.1
	_torch.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD), from)


## C: stand > crouch > lie down > stand (tests; the keys now toggle each).
func cycle_stance() -> void:
	if not Game.has(&"stealth"):
		return
	if water_depth() > 0.3:
		stance = Stance.STAND
		return
	stance = (stance + 1) % 3 as Stance


## How plainly he shows, as a share of an animal's reach: lower crouched,
## lower again lying down, higher on the move and running. Always 1 in a
## park, where nothing of this applies.
func stealth() -> float:
	if not Game.has(&"stealth"):
		return 1.0
	var k: float = STANCE_SEEN[stance]
	if moving:
		k *= 1.4 if running() else 1.1
	else:
		k *= 0.85
	if Game.dark():
		k *= TORCH_SEEN if torch_on else NIGHT_SEEN
	return k


## Whether an animal looking from `from` makes him out, when it would see a
## man standing in the open at `reach` meters: within `reach` x `stealth()`,
## and further in only as far as the trees and the lie of the ground let it
## (`ParkMap.sight`: each cell of trees between lets less through, a rise
## hides him). Close up nothing hides him. In a park: within `reach`.
func noticed_by(from: Vector3, reach: float) -> bool:
	var dist := Vector2(position.x - from.x, position.z - from.z).length()
	if not Game.has(&"stealth"):
		return dist <= reach
	# Downwind of him an animal smells him, whatever his stance or cover (Wind).
	if dist <= reach * Wind.SCENT * Wind.scent(position, from):
		return true
	var r := reach * stealth()
	if dist > r:
		return false
	if dist < r * 0.3:
		return true
	return dist < r * Game.map.sight(from, eye())


## The hut he wakes at after a death: the one he last slept in, else the
## newest standing. Null with none.
func home() -> Building:
	if home_hut != null and is_instance_valid(home_hut) and not home_hut.is_queued_for_deletion():
		return home_hut
	var best: Building = null
	for b in Game.buildings:
		if is_instance_valid(b) and b.type == Camp.HUT and not b.is_queued_for_deletion():
			best = b
	return best


func fell() -> void:
	_fell = true


## Where the next walk starts after a death (his hut), or INF to start where the camera looks.
func respawn_spot() -> Vector3:
	if not _fell:
		return Vector3.INF
	_fell = false
	var h := home()
	if h == null:
		return Vector3.INF
	return h.global_position + h.global_basis.z * Game.CELL * 2.0


## Whether the next walk starts at his hut (after a death), not where the player picks.
func respawn_pending() -> bool:
	return _fell and home() != null


## How far (cells) a picked start spot moves to the nearest open ground when
## the click lands on water or a building.
const START_SNAP := 3


## Where a walk picked at world point `p` starts (the build tool's "walk"
## tool): right there on open ground or a path, else in the middle of the
## nearest open cell within START_SNAP, else INF (deep in a lake or a building).
static func start_spot(p: Vector3) -> Vector3:
	var map := Game.map
	var c := map.world_to_cell(p)
	if not map.in_bounds(c):
		return Vector3.INF
	if map.is_visitor_cell(c) or map.is_walkable(c):
		if map.is_bridge(c):
			return map.cell_center(c)
		return Vector3(p.x, map.ground_y(p.x, p.z), p.z)
	var near := map.nearest_walkable(c, START_SNAP)
	return Vector3.INF if near == ParkMap.NO_CELL else map.cell_center(near)


## After a death: whole again, fed and watered, standing, a full magazine.
func revive() -> void:
	health = 1.0
	hunger = 0.1
	thirst = 0.1
	energy = 1.0
	if busy == "camp":
		wake("")
	stance = Stance.STAND
	torch_on = false
	alive_time = 0.0
	life_kills = {}
	Ailments.reset(self)
	pack["bandage"] = maxi(int(pack.get("bandage", 0)), Ailments.BANDAGES)
	pack["water"] = Survival.CANTEEN
	_hurt_t = 0.0
	hurt_flash = 0.0
	_spared = 0.0
	# The magazine is not filled again: rounds come only from the crates (Outpost).


## Puts the player on the path (or open ground) nearest to `p`.
func place_near(p: Vector3) -> void:
	var map := Game.map
	var c := map.world_to_cell(p)
	var best := ParkMap.NO_CELL
	var best_d := 1 << 30
	for dz in range(-12, 13):
		for dx in range(-12, 13):
			var o := c + Vector2i(dx, dz)
			var d := dx * dx + dz * dz
			if d < best_d and map.is_visitor_cell(o):
				best = o
				best_d = d
	if best == ParkMap.NO_CELL:
		best = map.nearest_walkable(c, 12)
	if best == ParkMap.NO_CELL:
		best = c
	position = map.cell_center(best)


## A load put him at `at`, facing `face`. The first step into walk mode stands
## him where the camera looks (`CameraRig._set_mode`); this puts him back, once.
## A later walk starts where the view says.
func keep_where(at: Vector3, face: float) -> void:
	position = at
	heading = face
	_kept_at = at
	_kept_heading = face
	if rig != null and not rig.walk_changed.is_connected(_reclaim_where):
		rig.walk_changed.connect(_reclaim_where)


func _reclaim_where(m: String) -> void:
	if m == "orbit" or _kept_at == Vector3.INF:
		return
	position = _kept_at
	heading = _kept_heading
	_kept_at = Vector3.INF
	if rig != null and rig.walk_changed.is_connected(_reclaim_where):
		rig.walk_changed.disconnect(_reclaim_where)


## Eye position for the first-person camera.
func eye() -> Vector3:
	if busy == "ride" and is_instance_valid(riding):
		return riding.passenger_eye()
	var v := controls()
	if v != null:
		return v.view_eye() if v.has_method("view_eye") else v.driver_eye()
	if busy == "view" and is_instance_valid(balloon):
		return balloon.eye()
	if busy == "view" and view_eye != Vector3.INF:
		return view_eye
	if _swim > 0.0:
		# The head leads, just above the water.
		var fwd := Vector3(sin(heading), 0, cos(heading))
		return position + fwd * (1.5 * _swim) + Vector3(0, lerpf(EYE, 0.55, _swim), 0)
	if stance == Stance.PRONE:
		var ahead := Vector3(sin(heading), 0, cos(heading))
		return position + ahead * 1.3 + Vector3(0, STANCE_EYE[stance], 0)
	return position + Vector3(0, STANCE_EYE[stance], 0)


func _process(delta: float) -> void:
	if animal != null:
		return
	position.y -= leap   # he stands on the ground for everything below
	var sdt := Game.sim_dt(delta)
	if sdt > 0.0 and Survival.active(self):
		var died := Survival.tick(self, sdt)
		if died != "":
			_downed(died, null)
			return
	elif sdt > 0.0 and rig.walking():
		Needs.step_owner(self, sdt, Needs.PARK)
	_show_ghost()
	_show_torch()
	_hold_shift()
	if Gates.current != null and inside == null and busy != "drive" and busy != "fly":
		Gates.current.near_owner(global_position)
	hurt_dir_t = maxf(0.0, hurt_dir_t - delta)
	reply_t = maxf(0.0, reply_t - delta)
	hurt_flash = maxf(0.0, hurt_flash - delta * 1.5)
	if sdt > 0.0:
		_spared = maxf(0.0, _spared - sdt)
		_hurt_t += sdt
		if _hurt_t > HEAL_AFTER:
			Survival.heal(self, sdt, HEAL_TIME)
	if not talk.is_empty():
		var who: Variant = talk["who"]
		if not is_instance_valid(who) or not rig.walking() or position.distance_to(talk["at"]) > TALK_REACH or busy not in ["", "inside"]:
			end_talk()
	if sdt > 0.0 and not boosts.is_empty():
		for o: Variant in boosts.keys():
			var left := float(boosts[o]) - sdt
			if left <= 0.0 or not is_instance_valid(o):
				boosts.erase(o)
			else:
				boosts[o] = left
	moving = false
	match busy:
		"ride":
			if not is_instance_valid(riding):
				dismount(Game.map.world_to_cell(position))
			else:
				position = riding.passenger_eye() - Vector3.UP * EYE
				heading = riding.rotation.y
		"fly", "drive":
			var v := controls()
			if v == null:
				leave_controls()
			else:
				position = v.position
				heading = v.rotation.y
		"sit":
			_busy_t -= delta
			if _busy_t <= 0.0 or energy >= 1.0:
				busy = ""
		"camp":
			if not rig.walking() or not Game.has(&"survival"):
				wake("")
			elif energy >= 1.0 and not Game.dark():
				wake("You wake rested.")
		"sleep":
			if Game.day != _sleep_day:
				_time_back()
				energy = 1.0
				busy = ""
				say("You", "Slept well. Good morning!")
		"inside":
			if not is_instance_valid(inside) or not is_instance_valid(inside.building) or inside.building.is_queued_for_deletion():
				leave_building()
			elif rig.walking():
				_walk(delta)
				position.y = inside.position.y
		"deck":
			if walkway == null or deck == null or not is_instance_valid(walkway.building) or walkway.building.is_queued_for_deletion() or not is_instance_valid(deck.building):
				leave_deck()
			elif rig.walking():
				_walk(delta)
		"":
			if rig.walking():
				_walk(delta)
	if busy == "" or busy == "bus_wait":
		if not Game.map.is_over(Game.map.world_to_cell(position)):
			under_deck = false
		position.y = Game.terrain.height_at(position.x, position.z) if under_deck else Game.map.ground_y(position.x, position.z)
		_wet(delta)
		_leap(delta)
	else:
		leap = 0.0
		_leap_v = 0.0
		swimming = false
		_swim = 0.0
	if swimming or water_depth() > 0.3:
		stance = Stance.STAND
	rotation.y = heading
	# Swimming: stretched out forward along the surface. Lying down: flat on
	# the ground, the head ahead (the eye is there too).
	_prone = move_toward(_prone, 1.0 if stance == Stance.PRONE else 0.0, delta * 3.0)
	if body != null:
		rotation.x = 0.0   # the animated owner lies and swims by his clips
	else:
		rotation.x = maxf(_swim * 1.25, _prone * 1.48)
	_model.position.y = _prone * 0.16
	# Legs by the ground really covered: walking and running differ, and the
	# stride stops when a wall does (see Gait).
	if busy == "" or busy == "inside" or busy == "deck":
		_gait.step(delta, position, heading)
	else:
		_gait.step(delta, _gait_rest, heading)
	_phase = _gait.phase
	if stance == Stance.CROUCH:
		# Crouched: the seated pose, sunk till the feet are on the ground,
		# shuffling on the move.
		var stride := minf(_gait.stride, 0.08)
		_model.multimesh.set_instance_custom_data(0, Person.custom(_gait.phase, stride, _look, 0, Person.POSE_SIT))
		_model.position.y = -0.62 * (1.0 - smoothstep(0.0, 0.2, stride) * 0.5)
	else:
		_model.multimesh.set_instance_custom_data(0, Person.custom(_gait.phase, _gait.stride * (0.6 if stance == Stance.PRONE else 1.0), _look))
	var shown := rig.mode == "third" and (hut == null or inside != null) and busy not in ["view", "sleep", "ride", "fly", "drive"] and not (rig.close_view and busy == "inside") and not enclosed() and not (rifle != null and Rifle.iron() and rifle.aim_k > 0.5)
	var at_wheel := busy == "drive" and is_instance_valid(driving)
	var show_seat := rig.mode == "third" and ((busy == "ride" and is_instance_valid(riding)) or at_wheel)
	if body != null:
		_model.visible = false
		body.seated = show_seat
		if show_seat:
			_seat_body(at_wheel)
		body.visible = shown or show_seat
		body.update(delta)
		if _seated != null:
			_seated.visible = false
		return
	_model.visible = shown
	if show_seat:
		if _seated == null:
			var mb := MeshBuilder.new()
			Person.bake(mb, Transform3D(Basis(), Vector3(0, -EYE, 0)), _type, _look, true)
			_seated = MeshInstance3D.new()
			_seated.mesh = mb.commit()
			add_child(_seated)
		_seated.global_transform = Transform3D(driving.global_transform.basis, driving.driver_eye()) if at_wheel else riding.passenger_mount()
	if _seated != null:
		_seated.visible = show_seat


## The animated owner on the driver's cushion or the crew seat (drawing only).
func _seat_body(at_wheel: bool) -> void:
	var v: Node3D = driving if at_wheel else riding
	var kind: String = v.kind if v is Vehicle else "medic"
	var plan := Seating.plan(kind)
	var cushion: Vector3 = plan["driver"] if at_wheel else plan["crew"]
	var frame: Transform3D = v.passenger_mount() * Transform3D(Basis(), -Seating.eye(kind, plan["crew"])) if v.has_method("passenger_mount") else v.global_transform
	body.seat = Transform3D(frame.basis, frame * cushion)
	body.wheel = float(plan["reach"]) if at_wheel else -1.0


## Whether the keys are someone else's now: the menu is open, a box is being typed in or a dialog is up.
func keys_taken() -> bool:
	if UiKit.modal_open():
		return true   # a briefing or result is up (a mission's, an exercise's): he stands still
	return (rig != null and rig.menu != null and rig.menu.is_open()) or get_viewport().gui_get_focus_owner() is LineEdit


func move_keys() -> Vector2:
	var input := Vector2.ZERO
	if keys_taken():
		return input
	if Keys.held("forward"):
		input.y += 1.0
	if Keys.held("back"):
		input.y -= 1.0
	if Keys.held("right"):
		input.x += 1.0
	if Keys.held("left"):
		input.x -= 1.0
	return input


func _walk(delta: float) -> void:
	var input := move_keys()
	if input == Vector2.ZERO:
		return
	# On foot in a reserve nothing moves while the game is paused, and neither does he.
	if Game.speed <= 0.0 and Survival.active(self) and inside == null:
		return
	at_desk = false
	var speed := RUN_SPEED if running() else WALK_SPEED
	if stance == Stance.CROUCH:
		speed = CROUCH_SPEED
	elif stance == Stance.PRONE:
		speed = PRONE_SPEED
	if rifle != null and rifle.aim_k > 0.5:
		speed = minf(speed, CROUCH_SPEED)
	speed *= Ailments.pace(self)   # a sprained leg
	var deep := water_depth()
	if swimming:
		speed = SWIM_FAST if running() else SWIM_SPEED
	elif deep > 0.3:
		# Wading: slower the deeper it gets.
		speed = minf(speed, lerpf(WALK_SPEED, SWIM_SPEED, clampf(deep / SWIM_DEPTH, 0.0, 1.0)))
	elif _rough_going():
		speed *= slope_pace(input.normalized())
	move(input.normalized(), speed * delta)


# On foot the ground counts (Matt, 2026-12-12, after a bot ran Summit Run in
# 0:56.2: "do all 4"; in parks too since Matt's "incorporate them wherever
# practical", same day; the figures are ours): steep ground slows him and
# trees and rocks are solid.
const SLOPE_EASY := 0.2        # rise over run he still runs up at full speed
const SLOPE_UP := 2.2          # how fast steeper ground slows him going up
const SLOPE_DOWN_EASY := 0.5   # going down, from this steep he must mind his feet
const SLOPE_LEAST := 0.3       # the least share of his speed a slope leaves
const SLOPE_PROBE := 0.6       # meters ahead the ground is felt
const TRUNK := 0.4             # meters from a tree's middle he cannot come nearer (trunk and himself)
const TRUNK_GIANT := 1.1
const ROCK_STEP := 1.0         # rocks narrower than this are stepped over
const BODY := 0.2

func _rough_going() -> bool:
	return inside == null and deck == null and walkway == null and not under_deck and busy == ""


## The share of his speed the slope ahead leaves, moving along `input` (as in `move`).
func slope_pace(input: Vector2) -> float:
	var dir := move_direction(input)
	var here := Game.map.ground_y(position.x, position.z)
	var there := Game.map.ground_y(position.x + dir.x * SLOPE_PROBE, position.z + dir.z * SLOPE_PROBE)
	return slope_share((there - here) / SLOPE_PROBE)


## The share of his speed left on ground that rises `grade` (rise over run, negative downhill).
static func slope_share(grade: float) -> float:
	if grade > SLOPE_EASY:
		return maxf(SLOPE_LEAST, 1.0 / (1.0 + SLOPE_UP * (grade - SLOPE_EASY)))
	if grade < -SLOPE_DOWN_EASY:
		return maxf(0.6, 1.0 + (grade + SLOPE_DOWN_EASY) * 0.8)
	return 1.0


## Where a step from `a` to `b` ends once trees' trunks and rocks have had
## their say: he is kept out of them and so slides round. One he is already
## inside (set down there) lets him out: he is only kept from going further in.
func clear_of_scenery(a: Vector3, b: Vector3) -> Vector3:
	var map := Game.map
	var cb := map.world_to_cell(b)
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var c := cb + Vector2i(dx, dz)
			if not map.in_bounds(c):
				continue
			var i := map.idx_v(c)
			var t := map.tree[i]
			if t != 0 and absi(dx) <= 1 and absi(dz) <= 1:
				b = _keep_out(a, b, ParkVisuals.tree_spot(c.x, c.y), TRUNK_GIANT if t == ParkMap.TREE_GIANT else TRUNK)
			var rk := map.rock[i]
			if rk != 0:
				var w := Rocks.width(Rocks.size_of(rk))
				if w >= ROCK_STEP:
					var rp := ParkVisuals.rock_base(Game.terrain, c)
					b = _keep_out(a, b, Vector2(rp.x, rp.z), w * 0.4 + BODY)
	return b


func _keep_out(a: Vector3, b: Vector3, at: Vector2, r: float) -> Vector3:
	var off := Vector2(b.x - at.x, b.z - at.y)
	var d := off.length()
	if d >= r:
		return b
	var keep := minf(r, Vector2(a.x - at.x, a.z - at.y).length())
	if d >= keep:
		return b
	if d < 0.001:
		off = Vector2(a.x - at.x, a.z - at.y)
		if off.length() < 0.001:
			return a
		d = off.length()
	off = off / d * keep
	return Vector3(at.x + off.x, b.y, at.y + off.y)


## In open water (wading or swimming), not up on a bridge, a deck or indoors.
func in_water() -> bool:
	if inside != null or deck != null or under_deck:
		return false
	var c := Game.map.world_to_cell(position)
	return Game.map.is_water(c) and not Game.map.is_bridge(c)


## How deep the water is where they are (0 on land, on a bridge or indoors).
func water_depth() -> float:
	if inside != null or deck != null or under_deck:
		return 0.0
	var c := Game.map.world_to_cell(position)
	if not Game.map.is_water(c) or Game.map.is_bridge(c):
		return 0.0
	return maxf(0.0, Game.WATER_LEVEL - Game.terrain.height_at(position.x, position.z))


## Wading and swimming: in water over SWIM_DEPTH they float at the surface
## and swim; in the shallows they walk on the bed.
func _wet(delta: float) -> void:
	var deep := water_depth()
	swimming = deep > SWIM_DEPTH
	_swim = move_toward(_swim, 1.0 if swimming else 0.0, delta * 2.5)
	if deep <= 0.0:
		return
	if swimming or _swim > 0.0:
		# Shoulders at the surface standing; lying along it once stretched out.
		var afloat := Game.WATER_LEVEL - lerpf(SWIM_DEPTH, 0.28, _swim)
		position.y = maxf(position.y, afloat)
	_splash_t -= delta
	if moving and _splash_t <= 0.0 and Game.fx != null:
		_splash_t = 0.5 if swimming else 0.7
		Game.fx.splash(Vector3(position.x, Game.WATER_LEVEL, position.z), 0.35)


## Drawing: how far into swimming he is (0..1, eased) and how fast he is going over the ground.
func swim_share() -> float:
	return _swim


func walk_pace() -> float:
	return _gait.pace


## Drawing: a movement of the animated owner (OwnerBody.ACTIONS), if he has one.
func gesture(action: String) -> void:
	if body != null:
		body.play(action)


func running() -> bool:
	if rifle != null and rifle.sighting:
		return false
	if stance != Stance.STAND or (Survival.active(self) and (energy < Survival.WEARY or not Ailments.can_run(self))):
		return false
	# Running is the default and Ctrl or Caps Lock switches to walking and back (Matt, 2026-12-12).
	# In a reserve Shift crouches. In a park Shift held gives the other pace.
	if rifle != null and Game.has(&"stealth"):
		return run_on
	return run_on


## Space: a jump from standing on dry ground. Crouched or lying down, he gets up instead.
func jump() -> void:
	if busy != "" or swimming or leap > 0.0 or not talk.is_empty() or keys_taken() or water_depth() > 0.3:
		return
	if Game.speed <= 0.0 and Survival.active(self):
		return
	if stance != Stance.STAND:
		_set_stance(Stance.STAND)
		return
	_leap_v = JUMP_SPEED
	leap = 0.001


func _leap(delta: float) -> void:
	if leap <= 0.0:
		return
	if swimming:
		leap = 0.0
		_leap_v = 0.0
		return
	_leap_v -= JUMP_FALL * delta
	leap = maxf(0.0, leap + _leap_v * delta)
	if leap <= 0.0:
		_leap_v = 0.0
	position.y += leap


func toggle_run() -> void:
	if stance != Stance.STAND:
		# Crouched or lying down, the key gets him up and running.
		stance = Stance.STAND
		run_on = true
		return
	run_on = not run_on


## How much faster a member of staff works just now (BOOST after a chat, else 1).
static func work_boost(o: Object) -> float:
	return BOOST if Game.player != null and Game.player.boosts.has(o) else 1.0


## Game-seconds of boost left for `o`.
static func boost_left(o: Object) -> float:
	return float(Game.player.boosts.get(o, 0.0)) if Game.player != null else 0.0


## Walk controls relative to the view (x right, y forward).
func move_direction(input: Vector2) -> Vector3:
	var yaw := rig.yaw
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := fwd.cross(Vector3.UP)
	return (right * input.x + fwd * input.y).normalized()


## Move one axis at a time so the player slides along walls.
func slide_step(p: Vector3, step: Vector3) -> Vector3:
	var nx := Vector3(p.x + step.x, p.y, p.z)
	if can_move(p, nx):
		p = nx
	var nz := Vector3(p.x, p.y, p.z + step.z)
	if can_move(p, nz):
		p = nz
	return p


func move(input: Vector2, dist: float) -> void:
	var dir := move_direction(input)
	var p := slide_step(position, dir * dist)
	if p != position and _rough_going():
		# Trunks and rocks are solid there: he slides round them (onto ground he may stand on).
		var q := clear_of_scenery(position, p)
		if q != p:
			p = q if can_move(position, Vector3(q.x, position.y, position.z)) and can_move(Vector3(q.x, position.y, position.z), q) else position
	if p != position:
		moving = true
		heading = atan2(dir.x, dir.z)
		position = p
	_settle_walkway()


## Tests: walks `pl` to world point `to` (flat) in small steps by the keys'
## own rules; "" once there, else where he stuck.
static func walk_test(pl: Player, to: Vector3) -> String:
	for k in 2000:
		var gap := Vector2(to.x - pl.position.x, to.z - pl.position.z).length()
		if gap < 0.03:
			return ""
		var was := pl.position
		pl.step_toward(to, 0.05)
		if pl.position.is_equal_approx(was):
			var nxt := pl.position + Vector3(to.x - pl.position.x, 0, to.z - pl.position.z).normalized() * 0.05
			var bw := Game.map.building_at(Game.map.world_to_cell(nxt))
			var ww := pl.walkway if pl.walkway != null else (Walkway.of(bw) if bw != null else null)
			return "stuck at %s (y %.2f, busy %s) [%s]" % [str(Vector2(pl.position.x, pl.position.z)), pl.position.y, pl.busy, ww.debug(nxt, pl.position.y) if ww != null else "no walkway"]
	return "too far"


## A step toward world point `to` (tests: walking a building's way by its points).
func step_toward(to: Vector3, dist: float) -> void:
	var flat := Vector2(to.x - position.x, to.z - position.z)
	if flat.length() < 0.001:
		return
	var yaw := atan2(flat.x, flat.y)
	rig.yaw = yaw + PI
	move(Vector2(0, 1), minf(dist, flat.length()))


## Whether a step from `a` to `b` (one axis at a time) is allowed: not into a
## building, open water (bridges are fine) or the map edge, not through a fence.
func can_move(a: Vector3, b: Vector3) -> bool:
	if inside != null:
		return inside.can_stand(b)
	var map := Game.map
	var ca := map.world_to_cell(a)
	var cb := map.world_to_cell(b)
	if animal != null:
		if not map.in_bounds(cb) or map.fenced(ca, cb):
			return false
		if map.is_water(cb) and not map.is_bridge(cb):
			return (animal.body as Stock).kind == "pig"
		return map.is_walkable(cb) and not (map.is_bridge(cb) and map.is_water(ca) and not map.is_bridge(ca))
	if walkway != null:
		if walkway.find(b, a.y) >= 0:
			return true
		# Off it onto the open ground, at about the same height.
		if not map.in_bounds(cb) or map.building_at(cb) != null:
			return false
		return absf(map.ground_y(b.x, b.z) - a.y) <= Walkway.STEP and map.fence_between(ca, cb) <= 0.0
	if ca == cb:
		return true
	if not map.in_bounds(cb):
		return false
	var there := map.building_at(cb)
	if there != null:
		# Into a viewing building: on its floors.
		var w := Walkway.of(there)
		return w != null and busy == "" and w.find(b, a.y) >= 0 and map.fence_between(ca, cb) <= 0.0
	# Open water is waded and swum; a bridge is not climbed onto from the water.
	if map.is_water(ca) and not map.is_bridge(ca) and map.is_bridge(cb):
		return false
	# Off the side of a bridge into the water is caught above; onto one from
	# the side is not allowed either (decks have rails).
	if map.is_bridge(cb) and not map.is_bridge(ca):
		var along_z := map.bridge[map.idx_v(cb)] & ParkMap.BRIDGE_ALONG_Z != 0
		if (along_z and ca.x != cb.x) or (not along_z and ca.y != cb.y):
			# Except along a road, under the footbridge that crosses it.
			if not (map.is_over(cb) and map.is_road(cb)):
				return false
			under_deck = true
	elif map.is_over(ca):
		var along_z := map.bridge[map.idx_v(ca)] & ParkMap.BRIDGE_ALONG_Z != 0
		var sideways := (along_z and ca.x != cb.x) or (not along_z and ca.y != cb.y)
		if under_deck:
			# Down on the road: on along it, not through the stairs.
			if not sideways and not map.is_road(cb):
				return false
		elif sideways:
			return false   # up on the deck, between the rails
	# A fence stops him, but a gate lets him through (it opens as he comes, Gates).
	return map.fence_between(ca, cb) <= 0.0 or (ca.x == cb.x or ca.y == cb.y) and map.gate_between(ca, cb)


# --- Interacting -------------------------------------------------------------

## Which way he is looking, for what F (use) reaches: in his own view the camera's
## way (he can turn his head without a step), otherwise the way he last walked.
func facing() -> float:
	if animal != null:
		return rig.yaw + PI
	if rig != null and rig.mode == "first":
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var f := -cam.global_basis.z
			if Vector2(f.x, f.z).length() > 0.05:
				return atan2(f.x, f.z)
	return heading


## The nearest thing F (use) would use: {"obj": Object, "prompt": String} or {}.
## "W / S: forward, brake and reverse     A / D: steer" with the player's keys.
static func _drive_keys() -> String:
	return "%s / %s: forward, brake and reverse     %s / %s: steer" % [Keys.short("forward"), Keys.short("back"), Keys.short("left"), Keys.short("right")]


func target() -> Dictionary:
	if busy == "view":
		return {"obj": null, "prompt": "%s or move: come back down" % Keys.short("use")}
	if busy == "ride" and is_instance_valid(riding) and riding.kind == "bus" and riding.phase == "dwell" and riding.current_stop() != null:
		return {"obj": riding, "prompt": "%s: get off at the %s" % [Keys.short("use"), riding.current_stop().display_name()]}
	if busy == "drive" and is_instance_valid(driving):
		var out := Keys.short("use")   # a reserve on foot: F uses, E is the pack
		var work := _job_line(driving)
		if work != "":
			return {"obj": driving, "prompt": work + ("     %s: get out" % out if driving.can_get_out() else "")}
		if driving.can_get_out():
			return {"obj": driving, "prompt": "%s     %s: get out" % [_drive_keys(), out]}
		return {"obj": driving, "prompt": "%s     Stop and press %s to get out" % [_drive_keys(), out]}
	if busy == "fly" and is_instance_valid(heli):
		if heli.on_call():
			return {"obj": heli, "prompt": "The pilot has the controls: %s" % heli.status.to_lower()}
		if heli.rotor < 1.0:
			return {"obj": heli, "prompt": "The rotor is spinning up..."}
		var work := _job_line(heli)
		if work == "" and not heli.waiting_call().is_empty():
			work = "%s: let the pilot take the call" % Keys.short("hand_call")
		if heli.gun_on:
			return {"obj": heli, "prompt": "Gun live: hold the left mouse button to fire%s     %s: gun off%s" % [
				" at the reticle" if rig.mode == "first" else " (%s: your own view, with a reticle to aim by)" % Keys.short("view"), Keys.short("gun"), "     " + work if work != "" else ""]}
		if work != "":
			return {"obj": heli, "prompt": work + ("     %s: get out" % Keys.short("use") if heli.can_get_out() else "")}
		if heli.can_get_out():
			return {"obj": heli, "prompt": "%s: take off     %s: get out" % [Keys.short("climb"), Keys.short("use")]}
		return {"obj": heli, "prompt": "%s / %s: forward, back     %s / %s: turn     %s: climb     %s: descend     %s: gun     Land and press %s to get out" % [Keys.short("forward"), Keys.short("back"), Keys.short("left"), Keys.short("right"), Keys.short("climb"), Keys.short("descend"), Keys.short("gun"), Keys.short("use")]}
	if busy == "inside" and inside != null:
		return inside.target(position, facing())
	if busy == "deck" and deck != null:
		return _deck_target()
	if busy != "":
		return {}
	if Survival.active(self):
		var need := Survival.target(self)
		if not need.is_empty():
			return need
	if Game.plot != null and Game.plot.near_tooth(position):
		return {"obj": Game.plot, "prompt": "%s: pick up the tooth" % Keys.short("use")}
	if Game.plot != null and Game.plot.near_stranger(position):
		return {"obj": Game.plot.stranger(), "prompt": "%s: talk to the stranger" % Keys.short("use")}
	var f := facing()
	var fwd := Vector3(sin(f), 0, cos(f))
	var best: Object = null
	var best_d := REACH
	for v in Game.visitors:
		if v.hidden or v.dead or v.on_deck != null:
			continue
		var to := v.shown_at() - position
		var d := Vector2(to.x, to.z).length()
		if d < best_d and (d < 1.0 or Vector3(to.x, 0, to.z).normalized().dot(fwd) > 0.3):
			best = v
			best_d = d
	if Game.staff != null:
		for c in Game.staff.cleaners:
			var d := Vector2(c.position.x - position.x, c.position.z - position.z).length()
			if d < best_d:
				best = c
				best_d = d
		for j in Game.staff.vehicles:
			var d := Vector2(j.position.x - position.x, j.position.z - position.z).length()
			if d < best_d:
				best = j
				best_d = d
		# Staff on foot: landscapers, guest services, the park manager.
		for w in Game.staff.walkers():
			var d := Vector2(w.position.x - position.x, w.position.z - position.z).length()
			if w.visible and d < best_d:
				best = w
				best_d = d
	if Game.medical != null:
		for u in Game.medical.units():
			var d := Vector2(u.position.x - position.x, u.position.z - position.z).length() - (2.0 if u is Helicopter else 0.0)
			if d < best_d and (u is Medic or u.position.y - Game.map.ground_y(u.position.x, u.position.z) < 1.0):
				best = u
				best_d = d
	# One prompt for anything he can take over (a parked helicopter as a car): F talks, E takes it.
	if best is Vehicle or best is Medic or (best is Helicopter and (best as Helicopter).can_take()):
		return {"obj": best, "prompt": "%s: talk to the %s     %s: %s it yourself" % [Keys.short("use"), best.crew_word(), Keys.short("drive"), "fly" if best is Helicopter else "drive"]}
	if best != null:
		var name: String = best.display_name if best is Visitor or (best is StaffWalker and not (best is Cleaner)) else ("the %s" % ("cleaner" if best is Cleaner else best.crew_word()))
		return {"obj": best, "prompt": "%s: talk to %s" % [Keys.short("use"), name]}
	var b := _building_near()
	if b != null:
		var what := _building_action(b)
		if what != "":
			return {"obj": b, "prompt": "%s: %s" % [Keys.short("use"), what]}
		if busy == "" and Walkway.of(b) != null:
			var how := {"tower": "Walk in under the frame to climb the stairs", "platform": "Walk up the stairs to the landing", "dome": "Walk in at the door and down to the tunnel"}
			return {"obj": null, "prompt": how.get(Walkway.of(b).kind, "")}
	# Footprints in a park too (a reserve reads them in Survival.target).
	if Tracks.it != null and not Game.has(&"survival"):
		var sign := Tracks.it.read(position)
		if sign != "":
			return {"obj": null, "prompt": sign}
	return {}


## The building whose footprint is within reach.
func _building_near() -> Building:
	var best: Building = null
	var best_d := 2.2
	for b in Game.buildings:
		var lo := b.position
		var hi := b.position + Vector3(b.size.x * Game.CELL, 0, b.size.y * Game.CELL)
		var q := Vector3(clampf(position.x, lo.x, hi.x), 0, clampf(position.z, lo.z, hi.z))
		var d := Vector2(q.x - position.x, q.z - position.z).length()
		if d < best_d:
			best = b
			best_d = d
	return best


## What the use key (F) does at a building, in words ("" if nothing).
func _building_action(b: Building) -> String:
	var kind: String = b.data.get("kind", "")
	if b.type == "food_stand":
		return "order at the counter     %s: go inside" % Keys.short("drive")
	if Interior.has_room(b):
		return "go into the %s" % b.display_name()
	match String(b.data.get("serves", "")):
		"hunger":
			return "get something to eat at the %s" % b.display_name()
		"thirst":
			return "buy a drink at the %s" % b.display_name()
		"meal":
			return "have a meal at the %s" % b.display_name()
		"bladder":
			return "use the restroom"
		"rest":
			return "sit down for a while"
		"souvenir":
			return "browse the souvenirs"
		"museum":
			return "look around the museum"
		"tour":
			return "ride the safari tour" if b.tour_open else ""
		"view":
			if b.data.has("balloon"):
				return "take a balloon ride" if not (b.get_node("Balloon") as Balloon).aloft() else ""
			return ""
		"room":
			return "sleep at the hotel until morning"
	match kind:
		"viewing":
			return ""
		"bus_stop":
			return "wait for the bus" if Game.staff.bus_route.has(b) else ""
		"shelter":
			return "shelter from the weather"
	return ""


## F (use): talk to whoever is in front, or use the building there.
func interact() -> void:
	if busy == "view":
		_come_down()
		return
	if busy == "fly" or busy == "drive":
		var v := controls()
		if v != null and v.can_get_out():
			leave_controls()
		return
	if busy == "ride":
		if is_instance_valid(riding) and riding.kind == "bus" and riding.phase == "dwell" and riding.current_stop() != null:
			dismount(Game.staff.stop_walk_cell(riding.current_stop()))
		return
	var t := target()
	if not talk.is_empty():
		# F on the one he is talking to says goodbye. On anything else it does that instead.
		var same: bool = t.get("obj") == talk["who"] and position.distance_to(talk["at"]) <= TALK_REACH
		end_talk()
		if same or t.is_empty():
			return
	if t.is_empty():
		return
	if t.has("survival"):
		Survival.use(self, t)
		return
	var obj: Object = Game.live(t["obj"])
	if Game.plot != null and obj == Game.plot.stranger():
		start_talk(obj as Node3D, Plot.STRANGER, Game.plot.stranger_name())
		return
	if obj is Plot:
		(obj as Plot).find_tooth()
		say("You", "A tooth, longer than your forearm. It is in your journal.")
		return
	if busy == "inside":
		_use_indoors(t)
		return
	if busy == "deck" and obj == null:
		return
	var spoken_to := boosts.has(obj)   # staff: already spurred on (for the spoken line)
	if obj is Cleaner:   # a StaffWalker, with his own line
		say("Cleaner", Speech.staff_text(obj, not spoken_to, true, "Keeping the paths tidy. %s%s" % [(obj as Cleaner).status, _spur(obj)]))
		Audio.talk(obj, not spoken_to)
		Speech.next_turn(obj)
		Game.select(obj)
	elif obj is StaffWalker:
		var w := obj as StaffWalker
		say(w.display_name, Speech.staff_text(w, true, false, w.status + "."))
		Audio.talk(w, true, false)
		Speech.next_turn(w)
		Game.select(w)
	elif obj is Visitor:
		var v := obj as Visitor
		var first := v.meet_owner()
		if v.party != null:
			for m in v.party.members:
				if m != v and is_instance_valid(m) and not m.dead and not m.hidden:
					m.meet_owner()
		say(v.display_name, (Speech.owner_text(v) + " " if first else "") + v.speech())
		Audio.talk(v, first)
		Speech.next_turn(v)
		Game.select(v)
	elif obj is Vehicle:
		say("Driver", Speech.staff_text(obj, not spoken_to, true, (obj as Vehicle).status + _spur(obj)))
		Audio.talk(obj, not spoken_to)
		Speech.next_turn(obj)
		Game.select(obj)
	elif obj is Medic or obj is Helicopter:
		say((obj as Medic).crew_word().capitalize() if obj is Medic else "Pilot", Speech.staff_text(obj, not spoken_to, true, String(obj.status) + _spur(obj)))
		Audio.talk(obj, not spoken_to)
		Speech.next_turn(obj)
		Game.select(obj)
	elif obj is Building:
		_use(obj as Building)


## What the person behind a counter says: another of `lines` each time.
func _counter(lines: Array[String]) -> String:
	_served += 1
	return lines[_served % lines.size()]


## A word of encouragement: the member of staff works faster for a while.
func _spur(o: Object) -> String:
	var fresh := not boosts.has(o)
	boosts[o] = BOOST_TIME
	return " Thanks, boss! I'll get a move on." if fresh else " Still on it, boss!"


func _use(b: Building) -> void:
	var kind: String = b.data.get("kind", "")
	var serves := String(b.data.get("serves", ""))
	if Interior.has_room(b) and not Interior.COUNTERS.has(b.type):
		enter(b)
		return
	if Interior.COUNTERS.has(b.type) and not b.broken:
		# Served over the counter by whoever works the stand.
		Needs.serve(self, serves, true)
		b.customers += 1
		_served += 1
		var story := StaffStory.of(b)
		if not story.is_empty():
			start_talk(b, String(story["id"]), Interior.staff_name(b))
			return
		var id := Speech.pick("desk_" + Interior.staff_key(b), _served)
		say(Interior.staff_name(b), Speech.text(id))
		var ids: Array[String] = [id]
		Audio.say(b, Speech.STAFF[0] if Interior.cast(b).male else Speech.STAFF[1], ids)
		return
	if b.broken and serves != "":
		say(b.display_name(), "Sorry, closed for repairs.")
		return
	match serves:
		"hunger":
			Needs.serve(self, serves, true)
			b.customers += 1
			say(b.display_name(), _counter(["Here you go, enjoy!", "Fresh off the grill. Enjoy!", "There you are. Mind, it's hot!", "One for the boss. On the house!"]))
		"thirst":
			Needs.serve(self, serves, true)
			b.customers += 1
			say(b.display_name(), _counter(["Nice and cold.", "Ice cold, just as it should be.", "That will cool you down.", "Thirsty work, running a park. Here you go."]))
		"meal":
			Needs.serve(self, serves, true)
			b.customers += 1
			say(b.display_name(), _counter(["That hit the spot.", "Our best table for the owner. Enjoy your meal!", "The chef sends his compliments.", "A proper lunch. You look like you needed it."]))
		"bladder":
			Needs.serve(self, serves, true)
			say("You", "Much better.")
		"rest":
			busy = "sit"
			_busy_t = 8.0
			say("You", "A good place to sit and watch.")
		"souvenir":
			b.customers += 1
			say(b.display_name(), _counter(["Every dinosaur in the park, in plush. Take one home!", "Hats, mugs, posters: something for everyone.", "The model skeletons are selling well today.", "Have a look round. The plush ones go fastest."]))
		"museum":
			say(b.display_name(), _counter(["Skeletons, casts and the dig-site finds: worth a look.", "Everything in here came out of our own digs.", "Mind the casts, please. They took weeks to make.", "The guests love the big skeleton in the hall."]))
		"tour":
			_board_tour(b)
		"view":
			if b.data.has("balloon"):
				var basket := b.get_node("Balloon") as Balloon
				if basket.aloft():
					return
				balloon = basket
				basket.board_player()
				_go_up(b.view_eye(), "Up and away: the burner roars and the park drops below.")
			elif Walkway.of(b) != null:
				say("You", "Walk in to go up." if kind == "tower" else "Walk in at the door to go down.")
		"room":
			sleep_till_morning(b.display_name(), _counter(["Sweet dreams. See you at breakfast.", "Your room is ready. Sleep well!", "Good night. We'll wake you in the morning."]))
		_:
			match kind:
				"viewing":
					say("You", "Walk up its stairs.")
				"bus_stop":
					busy = "bus_wait"
					wait_stop = b
					say("You", "Waiting for the bus. (Move to give up.)")
				"shelter":
					say("You", "Dry in here, at least.")


# --- Indoors -----------------------------------------------------------------

## In at the door of `b`: into its room (Interior), which exists only while
## they are in it.
func enter(b: Building) -> void:
	cancel_busy()
	if busy != "" or not Interior.has_room(b):
		return
	inside = Interior.open(b)
	get_parent().add_child(inside)
	_door_cell = Game.map.world_to_cell(position)
	busy = "inside"
	position = inside.entry()
	heading = PI
	rig.face_direction(Vector3.FORWARD, 0.2 if rig.mode == "third" else 0.0)
	Game.indoors = true
	if Game.selected != null:
		Game.select(null)
	var who := inside.staff[0] if not inside.staff.is_empty() else null
	say("You", "The %s.%s" % [b.display_name(), " %s is at work here." % who.display_name if who != null else ""])


## Out again, to where they came in (or the nearest ground if that has gone).
func leave_building() -> void:
	at_desk = false
	if is_instance_valid(inside):
		inside.queue_free()
	inside = null
	Game.indoors = false
	if busy == "inside":
		busy = ""
	var map := Game.map
	var out := _door_cell
	if map.building_at(out) != null or not map.is_walkable(out):
		out = map.nearest_walkable(out, 8)
	position = map.cell_center(out if out != ParkMap.NO_CELL else _door_cell)
	heading += PI


## F indoors: a word with whoever works there (and what the building sells),
## something in the room, or the door.
func _use_indoors(t: Dictionary) -> void:
	var b := inside.building
	var act := String(t.get("do", ""))
	if act.begins_with("window:"):
		want_window = act.substr(7)
		at_desk = true
		return
	match act:
		"leave":
			leave_building()
		"computer":
			use_desk()
		"cot":
			sleep_on_cot()
		"locker":
			pack_open = true
		"bladder":
			Needs.serve(self, "bladder", true)
			say("You", "Much better.")
		"sleep":
			leave_building()
			sleep_till_morning("You", "Up to the room, and straight to sleep.")
		"rest":
			Needs.serve(self, "rest", true)
			say("You", "A comfortable seat. That's better.")
		"talk":
			var e := t["obj"] as Employee
			var fact := Interior.fact(b) if e == inside.staff[0] else ""
			var story := StaffStory.of(b) if e == inside.staff[0] else {}
			if not story.is_empty():
				start_talk(e, String(story["id"]), e.display_name, fact)
			else:
				var line := Speech.staff_text(e, true, false, e.role + ".")
				say(e.display_name, line + (" " + fact if fact != "" else ""))
				Audio.talk(e, true, false)
				Speech.next_turn(e)
			if e.key == "restaurant" and b.data.get("kind") == "resort" and not b.broken:
				Needs.serve(self, "meal", true)
				b.customers += 1
			elif e == inside.staff[0] and not b.broken:
				_served_indoors(b)


## Sits him at his office computer (Interior._room_hq): it opens the park's windows.
func use_desk() -> void:
	if not is_instance_valid(inside):
		return
	position = inside.position + Interior.OFFICE_DESK + Vector3(1.0, 0, 0)
	heading = -PI * 0.5
	rig.face_direction(Vector3.LEFT, -0.5 if rig.mode == "first" else 0.4)
	at_desk = true
	want_window = "office"


## What the person at the counter or desk does for the owner besides talking.
func _served_indoors(b: Building) -> void:
	var serves := String(b.data.get("serves", ""))
	match serves:
		"hunger", "meal":
			Needs.serve(self, serves, true)
			b.customers += 1
		"souvenir":
			b.customers += 1


func _go_up(eye_at: Vector3, line: String) -> void:
	busy = "view"
	view_eye = eye_at
	if is_instance_valid(balloon):
		rig.face_direction(balloon.global_transform.basis.z, -0.20)
	else:
		# Start with an exhibit in view. The player can look freely from here.
		var nearest := 70.0
		var aim := Vector3.ZERO
		for d in Game.dinosaurs:
			var offset := d.position + Vector3.UP * 1.5 - eye_at
			if not d.dead and offset.length() < nearest:
				nearest = offset.length()
				aim = offset
		if aim.length_squared() > 0.01:
			rig.face_direction(aim, clampf(asin(aim.normalized().y), -0.5, 0.15))
	say("You", line)


## On the floors of a viewing building (busy "deck"): he has walked in from
## the ground (`_settle_walkway`), or is set straight onto its deck (`walk_deck`).
func _on_walkway(w: Walkway, i: int) -> void:
	walkway = w
	_piece = i
	deck = w.deck
	busy = "deck"
	under_deck = false
	_deck_said = false
	if Game.selected != null:
		Game.select(null)


## After a step: onto a viewing building's floors from the ground, along them
## (at their height), or off them onto the ground again.
func _settle_walkway() -> void:
	if walkway != null:
		var i := walkway.find(position, position.y)
		if i < 0:
			_off_walkway()
			return
		position.y = walkway.y_at(i, position)
		if walkway.is_deck(i) and not walkway.is_deck(_piece) and not _deck_said:
			_deck_said = true
			say("You", {"tower": "From up here you can see the whole enclosure.", "platform": "A fine view over the fence.", "dome": "Face to face with them, behind the glass."}.get(walkway.kind, ""))
		_piece = i
	elif busy == "":
		var b := Game.map.building_at(Game.map.world_to_cell(position))
		var w := Walkway.of(b) if b != null else null
		if w != null:
			var i := w.find(position, position.y)
			if i >= 0:
				_on_walkway(w, i)
				position.y = w.y_at(i, position)


func _off_walkway() -> void:
	walkway = null
	deck = null
	_piece = -1
	if busy == "deck":
		busy = ""
	position.y = Game.map.ground_y(position.x, position.z)


## Straight onto the deck of a platform or tower, or a dome's floor by entrance `b` (tests, pictures).
func walk_deck(b: Building, line := "") -> void:
	var w := Walkway.of(b)
	if w == null or busy != "":
		return
	_on_walkway(w, w.pieces.size() - 1)
	_on_floor()
	_deck_said = true
	if line != "":
		say("You", line)


## Off the stairs onto the deck: facing out over the rail, an exhibit in view if one is near.
func _on_floor() -> void:
	position = deck.entry()
	_piece = walkway.pieces.size() - 1 if walkway != null else -1
	var aim := deck.world(deck.mid) - deck.world(deck.door)
	var nearest := 70.0
	for dino in Game.dinosaurs:
		var offset := dino.position - position
		if not dino.dead and offset.length() < nearest:
			nearest = offset.length()
			aim = offset
	aim.y = 0.0
	heading = atan2(aim.x, aim.z)


## In the dome's hut, on its closed stairs or in the tunnel, where there is no room for a view from behind.
func enclosed() -> bool:
	return busy == "deck" and walkway != null and walkway.is_closed(_piece)


## How steeply the floor climbs where he is, the way he is facing (radians, down negative).
func way_pitch() -> float:
	if walkway == null or not walkway.is_stair(_piece):
		return 0.0
	var f := Vector3(sin(heading), 0, cos(heading)) * 0.4
	var i := _piece
	var a := walkway.y_at(i, position - f)
	var b := walkway.y_at(i, position + f)
	return atan2(b - a, 0.8)


## On the stairs, the ground under a tower or in the tunnel (not on the deck).
func on_way() -> bool:
	return busy == "deck" and walkway != null and not walkway.is_deck(_piece)


## Out of the viewing building at once (leaving walk mode, the building gone):
## set down where its way starts outside.
func leave_deck() -> void:
	var foot := walkway.outside() if walkway != null and is_instance_valid(walkway.building) else position
	walkway = null
	deck = null
	_piece = -1
	if busy == "deck":
		busy = ""
	var map := Game.map
	var out := map.world_to_cell(foot)
	if map.building_at(out) != null or not map.is_walkable(out):
		out = map.nearest_walkable(out, 8)
		foot = map.cell_center(out) if out != ParkMap.NO_CELL else foot
	position = foot
	position.y = map.ground_y(position.x, position.z)


## On a deck F talks to the guest in front, or takes the stairs back at their head.
func _deck_target() -> Dictionary:
	if not walkway.is_deck(_piece):
		return {}
	var f := facing()
	var fwd := Vector3(sin(f), 0, cos(f))
	var best: Visitor = null
	var best_d := 1.6
	for v in Game.visitors:
		if v.on_deck != deck or v.hidden or v.dead:
			continue
		var to := v.draw_pos - position
		var d := Vector2(to.x, to.z).length()
		if absf(v.draw_pos.y - position.y) < 1.0 and d < best_d and (d < 0.6 or Vector3(to.x, 0, to.z).normalized().dot(fwd) > 0.3):
			best = v
			best_d = d
	if best != null:
		return {"obj": best, "prompt": "%s: talk to %s" % [Keys.short("use"), best.display_name]}
	return {}


func _come_down() -> void:
	balloon = null
	busy = ""
	view_eye = Vector3.INF


func _board_tour(station: Building) -> void:
	for v in Game.staff.vehicles:
		if v.kind == "tour" and v.home == station and v.phase == "wait":
			v.player_aboard = true
			riding = v
			busy = "ride"
			rig.face_direction(v.global_transform.basis.z, -0.05)
			say("Guide", "Welcome aboard! Hands inside the vehicle at all times.")
			return
	say("You", "The jeep is out on a tour: try again in a moment.")


## Called by the bus when it calls at the stop they are waiting at. They ride
## until they press F (use) at another stop.
func board_bus(bus: Vehicle) -> void:
	riding = bus
	wait_stop = null
	busy = "ride"
	rig.face_direction(bus.global_transform.basis.z, -0.05)
	say("Driver", "Hop on! Press %s at the stop you want." % Keys.short("use"))


## Off the tour jeep or bus at `c`.
func dismount(c: Vector2i) -> void:
	if is_instance_valid(riding):
		riding.player_aboard = false
	riding = null
	busy = ""
	position = Game.map.cell_center(c)


## E (drive): take the wheel of the vehicle in front (or the helicopter's
## controls), or do its job from the seat; anything else as F (use).
func take_wheel() -> void:
	if busy == "drive" or busy == "fly":
		var v := controls()
		if v != null:
			var job := OwnerJobs.action(v)
			if job.has("do"):
				(job["do"] as Callable).call()
		return
	if busy == "":
		var obj: Object = target().get("obj")
		if obj is Building and obj.type == "food_stand":
			enter(obj)
			return
		if obj is Vehicle or obj is Medic or (obj is Helicopter and (obj as Helicopter).can_take()):
			take_controls(obj as Node3D)
			return
	interact()


## What the drive key (E) would do from the vehicle the owner has taken over (OwnerJobs), as
## the prompt's text ("" if nothing just now).
func _job_line(v: Node3D) -> String:
	return String(OwnerJobs.action(v).get("prompt", ""))


## H in the helicopter: the pilot takes the call that is waiting.
func hand_call() -> void:
	if busy == "fly" and is_instance_valid(heli) and not heli.on_call() and not heli.waiting_call().is_empty():
		heli.hand_to_pilot()


## Takes the controls of a vehicle (a crew's Vehicle, a Medic's or a
## SecurityCart's buggy) or of the helicopter on its pad: the one way in for
## every vehicle the owner takes over (shared mechanics item 11). The crew
## says so if it is in the middle of something and lets him have it (moving
## over to ride along, or, the helicopter's pilot, taking calls), and its
## `take_over` keeps what is its own (the fence and off-road factors of a
## Vehicle, the old truck's silence, the helicopter's gun made safe).
## Each such vehicle has the same calls: `pilot`, `can_take()`,
## `take_over(pl)` (the crew's line), `hand_back()`, `can_get_out()`,
## `driver_eye()` and `crew_word()`.
func take_controls(v: Node3D) -> void:
	if not v.can_take():
		return
	cancel_busy()
	if busy != "":
		return
	if v is Helicopter:
		heli = v as Helicopter
		busy = "fly"
	else:
		driving = v
		busy = "drive"
	var line: String = v.take_over(self)
	position = v.position
	rig.face_direction(v.global_transform.basis.z, 0.3 if rig.mode == "third" else (-0.1 if v is Helicopter else -0.05))
	if line != "":
		say(String(v.crew_word()).capitalize(), line)
	if Game.selected == v:
		Game.select(null)


## The vehicle or helicopter he has the controls of, or null.
func controls() -> Node3D:
	if busy == "fly" and is_instance_valid(heli):
		return heli
	if busy == "drive" and is_instance_valid(driving):
		return driving
	return null


## Out of the vehicle, beside it, or out of the helicopter: beside it if it
## stands on the ground, else set down on the ground below (leaving walk mode
## in mid-air, or its helipad was demolished). The crew carries on with the
## job (the helicopter's pilot flies it home).
func leave_controls() -> void:
	var v := controls()
	# A car always stands on the ground; the helicopter only once it has landed.
	var down: bool = v != null and (not v is Helicopter or v.can_get_out())
	heli = null
	driving = null
	busy = ""
	if v == null:
		return
	v.hand_back()
	if down:
		var map := Game.map
		var c := map.world_to_cell(v.position)
		var side := Vector2i(roundi(cos(v.rotation.y)) * 2, -roundi(sin(v.rotation.y)) * 2)
		var out := map.nearest_walkable(c + side, 6)
		position = map.cell_center(out if out != ParkMap.NO_CELL else c)
	else:
		place_near(v.position)


## The driving and flying keys, when they are his (walk mode, and no menu,
## box or dialog has the keys): x forward (+1) or back, y left (+1) or right,
## z climb (+1) or descend. All of a vehicle's own keys read here.
func steering() -> Vector3:
	if rig == null or not rig.walking() or keys_taken():
		return Vector3.ZERO
	return Vector3(float(Keys.held("forward")) - float(Keys.held("back")),
		float(Keys.held("left")) - float(Keys.held("right")),
		float(Keys.held("climb")) - float(_descending()))


## The descend keys held. In a browser Ctrl + W closes the tab, so Ctrl never descends there.
static func _descending() -> bool:
	for c: int in Keys.keys("descend"):
		if Input.is_key_pressed(c) and not (c == KEY_CTRL and OS.has_feature("web")):
			return true
	return false


## Any key that moves them gets them out of a seat, off a viewing deck or away from the bus stop.
func cancel_busy() -> void:
	match busy:
		"camp":
			wake("You get up.")
		"sit":
			busy = ""
		"view":
			_come_down()
		"bus_wait":
			busy = ""
			wait_stop = null


# --- Prey ---------------------------------------------------------------------

## Whether a carnivore could get at him: on foot in the park, in walk mode.
## In a vehicle, the helicopter, a building, up a viewing deck or asleep in
## his room he is out of reach.
func exposed() -> bool:
	return rig != null and rig.walking() and (busy in ["", "sit", "bus_wait", "camp"] or (busy == "deck" and walkway != null and walkway.is_ground(_piece))) and _spared <= 0.0 and hut == null


# --- Sleeping rough (a nature reserve) ------------------------------------------
## Z lies him down to sleep where he is (`busy` "camp", lying, the game at
## SLEEP_SPEED), when he is tired enough (`Survival.SLEEPY`). Out of energy he
## falls asleep where he stands. He wakes rested once it is day, to a bite, or
## when he moves. Asleep he is in the open: the hunters can find him.
const SLEEP_SPEED := 4.0

func sleep_rough() -> void:
	if busy == "camp":
		wake("You get up.")
		return
	if not Survival.active(self) or busy != "" or not talk.is_empty():
		return
	if swimming or water_depth() > 0.1:
		say("You", "Not in the water.")
		return
	if energy > Survival.SLEEPY:
		say("You", "Not tired enough to sleep.")
		return
	if hunter_near():
		say("You", "Not with a carnivore after you.")
		return
	_lie_down("You sleep in the open.")


## Z pressed (a reserve on foot): a tap lies him down or gets him up, held
## (sleep is on B).

func press_z() -> void:
	if busy == "camp":
		wake("You get up.")
		return
	toggle_prone()


## Shift held on foot in a reserve: crouched while it is down (Matt, 2026-12-12: as Minecraft sneaks; C still toggles).
var _shift_crouch := false

func _hold_shift() -> void:
	if rig == null or not rig.walking():
		return
	var down := Keys.held("crouch_hold") and busy == "" and not keys_taken() and talk.is_empty()
	if down and stance == Stance.STAND and not swimming and leap <= 0.0:
		_set_stance(Stance.CROUCH)
		_shift_crouch = stance == Stance.CROUCH
	elif not down and _shift_crouch:
		_shift_crouch = false
		if stance == Stance.CROUCH:
			_set_stance(Stance.STAND)


## Out of energy: asleep where he stands, whatever is about.
func collapse() -> void:
	if busy == "camp" or not Survival.active(self) or busy != "":
		return
	_lie_down("You collapse, asleep.")


## E at his hut when tired: asleep inside it, where nothing can get at him.
var hut: Building = null

func sleep_in_hut(b: Building) -> void:
	if b == null or busy != "" or not Survival.active(self):
		return
	_lie_down("You sleep in your cabin.")
	hut = b
	home_hut = b


func _lie_down(line: String) -> void:
	end_talk()
	pack_open = false
	if rifle != null:
		rifle.sighting = false
	busy = "camp"
	stance = Stance.PRONE
	_hurry_time()
	say("You", line)


## A night in a park's hotel room (at the resort's door, or its room
## indoors): asleep till the next morning (`busy` "sleep"), then fresh.
## `who` says `line`.
func sleep_till_morning(who: String, line: String) -> void:
	busy = "sleep"
	_sleep_day = Game.day
	_hurry_time()
	say(who, line)


## Every sleep, rough or in a bed, hurries the game to SLEEP_SPEED, and it goes
## back to the speed before when he wakes (`_time_back`). Lying down in a
## paused game, he wakes to 1x (a hotel night used to end paused).
func _hurry_time() -> void:
	_speed_before = Game.speed if Game.speed > 0.0 else 1.0
	Game.set_speed(maxf(Game.speed, SLEEP_SPEED), true)


func _time_back() -> void:
	Game.set_speed(_speed_before)


## F at the cot in his cabin: asleep on it, the door barred (nothing can get at him).
var _cot_from := Vector3.ZERO

func sleep_on_cot() -> void:
	if inside == null or busy != "inside" or not Survival.active(self):
		return
	if energy > Survival.SLEEPY:
		say("You", "Not tired enough to sleep.")
		return
	_cot_from = position
	var b := inside.building
	_lie_down("You sleep on the cot.")
	hut = b
	home_hut = b
	if inside.cot != Vector3.INF:
		position = inside.position + inside.cot
		heading = inside.cot_yaw


func wake(line: String) -> void:
	if busy != "camp":
		return
	var indoors := inside != null and is_instance_valid(inside)
	busy = "inside" if indoors else ""
	if hut != null:
		stance = Stance.STAND
		hut = null
		if indoors:
			position = _cot_from
	_time_back()
	if line != "":
		say("You", line)


## A carnivore is after him now.
func hunter_near() -> bool:
	for d in Game.dinosaurs:
		if not d.dead and d.state == Dinosaur.State.HUNT and d._target == self:
			return true
	return false


## A bite from `attacker` (Dinosaur._act, State.HUNT).
func take_damage(amount: float, attacker: Node) -> void:
	if not exposed():
		return
	if busy == "camp":
		wake("You wake to teeth!")
	elif busy != "":
		cancel_busy()
	health -= amount / OWNER_HP
	_hurt_t = 0.0
	if health > 0.0:
		# A bite leaves a wound, and enough of it in a few seconds may sprain his leg.
		if alive_time - _bite_at > 6.0:
			_bite_sum = 0.0
			_bite_rolled = false
		_bite_at = alive_time
		_bite_sum += amount / OWNER_HP
		Ailments.bitten(self, amount / OWNER_HP)
	if hurt_flash < 0.5:
		gesture("hit")
	hurt_flash = 1.0
	if attacker is Node3D:
		hurt_from = (attacker as Node3D).global_position
		hurt_dir_t = 1.4
	if health <= 0.0:
		_downed("", attacker as Dinosaur if attacker is Dinosaur else null)


## At no health, whatever brought him down (a bite, or in a reserve hunger,
## thirst or cold, `how`): his mode's outcome, the one way for all of them. A
## hunter that downed him eats a quarter of its hunger off him. In a reserve
## he dies (`Survival.die`, which fails a mission instead), in a park the
## paramedics take him to a clinic for a fee (`_mauled`).
func _downed(how: String, by: Dinosaur) -> void:
	if by != null:
		by.hunger = maxf(0.0, by.hunger - 0.25)
	if Game.has(&"survival"):
		Survival.die(self, how, by.display_name if by != null else "" if how != "" else "a dinosaur")
	else:
		_mauled(by)


## A hunter has set its sights on him: a warning, once per chase.
func hunted_by(d: Dinosaur) -> void:
	if Game.has(&"survival"):
		say("You", "%s is hunting you!" % d.display_name)
		return
	say("You", "%s is hunting you. Get inside!" % d.display_name)


## Knocked down: the paramedics take him to the nearest First Aid Clinic (the
## headquarters or the gate if there is none), where he comes to half mended.
func _mauled(attacker: Dinosaur) -> void:
	maulings += 1
	var by := attacker.display_name if attacker != null else "A dinosaur"
	end_talk()
	var to := _recovery_building(position)
	var where := "the gate"
	if to != null:
		var doors := Game.map.access_cells(to, "visitor")
		place_near(Game.map.cell_center(doors[0]) if not doors.is_empty() else to.position)
		where = "the " + String(to.data["name"])
	elif not Game.map.gates().is_empty():
		place_near(Game.map.cell_center(Game.map.nearest_gate(position)))
	else:
		place_near(Game.map.cell_center(Game.terrain.landing_cell()))
	health = 0.5
	_hurt_t = 0.0
	_spared = SPARED
	hurt_flash = 1.0
	Game.charge(MAUL_BILL, "Medical")
	var bill := "" if not Game.has(&"money") else " The treatment cost $%d." % MAUL_BILL
	Game.post("%s mauled you. The paramedics took you to %s.%s" % [by, where, bill], "alert")
	say("You", "Patched up at %s." % where)


## Where the paramedics take him: the clinic nearest (Medical's own choice
## for a guest), else the headquarters.
func _recovery_building(p: Vector3) -> Building:
	var clinic := Game.medical.nearest_clinic(p) if Game.medical != null else null
	if clinic != null:
		return clinic
	for b in Game.buildings:
		if b.type == "park_hq":
			return b
	return null


# --- Staff with a story ------------------------------------------------------

## Begins a conversation with the character `id`, who stands at `who`: they
## greet the owner, and the Hud offers what he may ask (1 to 9, or a click).
func start_talk(who: Node3D, id: String, called: String, fact := "") -> void:
	talk = {"id": id, "who": who, "name": called, "node": "", "text": "", "fact": fact, "at": position}
	_say_node(StaffStory.greeting(id))


## What the owner may ask now: [{"node", "ask", "heard"}] (StaffStory.choices).
func talk_choices() -> Array[Dictionary]:
	if talk.is_empty():
		return []
	return StaffStory.choices(String(talk["id"]), String(talk["node"]))


## Asks choice `i` of `talk_choices`. One past the last says goodbye.
func choose(i: int) -> void:
	var list := talk_choices()
	if talk.is_empty() or i < 0 or i > list.size():
		return
	if i == list.size():
		end_talk()
		return
	_say_node(String(list[i]["node"]))


func _say_node(node: String) -> void:
	var id := String(talk["id"])
	var t := StaffStory.tree(id)
	if not t.has(node):
		return
	talk["node"] = node
	talk["text"] = String(t[node]["say"])
	if node != "hello":
		StaffStory.mark(id, node)
	Plot.heard(id, node)
	talk_rev += 1
	reply = "%s: \"%s\"" % [talk["name"], talk["text"]]
	reply_t = 0.0
	var ids: Array[String] = [StaffStory.line(id, node)]
	Audio.say(talk["who"] as Node3D, StaffStory.voice(id), ids)


func end_talk() -> void:
	if talk.is_empty():
		return
	talk = {}
	talk_rev += 1
	Audio.hush()


func say(who: String, line: String) -> void:
	reply = "%s: \"%s\"" % [who, line] if who != "You" else line
	reply_t = 5.0
