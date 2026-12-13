class_name Snare
extends Node3D
## A snare for small game in a nature reserve (Matt, 2026-12-12, from the
## survival list he approved: "Snares for small game"). Built from the hotbar
## like a fire (a wood and three fiber, `Camp.build`). The small game is not
## simulated animal by animal: a set snare catches something after WAIT
## game-seconds (sooner among trees, not while he stands by it or a fire
## burns beside it), and holds MEAT portions of raw meat until he takes it
## (F), which sets it again. Left too long (HOLDS), a scavenger has it and
## the snare is empty and set again. The axe takes it up for its wood. Saved
## with the camp. The figures are ours. The model is fal's (`camp_snare`).
##
## Its timers are game time and step on the simulation's tick (`sim_tick`,
## slot "world", 2026-12-13). The wait is drawn from the library's generator
## for this snare's cell and this tick (`Sim.core.random`), not the global
## one, which code that runs every frame shares.

const WAIT := [200.0, 420.0]   # game-seconds to a catch: under half a day to most of one
const WOODS := 0.6             # share of that with three or more trees within two cells
const MEAT := 2
const HOLDS := 480.0           # game-seconds a catch keeps before a scavenger takes it
const REACH := 2.4
const SCARED := 12.0           # meters: nothing comes to it while he is this near, or a fire burns this near
const MODEL := "res://assets/environment/camp_snare.res"
const SALT := 0x534E4152       # the purpose number of a snare's draws ("SNAR")

static var all: Array[Snare] = []
static var _mesh: Mesh

var wait := 0.0                # game-seconds until it catches
var caught := false
var held := 0.0                # game-seconds the catch has hung there
var _catch: MeshInstance3D


static func make(parent: Node, at: Vector3, wait_s := -1.0, has := false, held_s := 0.0) -> Snare:
	var s := Snare.new()
	parent.add_child(s)
	at.y = Game.map.ground_y(at.x, at.z)
	s.global_position = at
	s.rotation.y = Terrain._hash01(int(at.x * 3.0), int(at.z * 3.0)) * TAU
	s.wait = wait_s if wait_s >= 0.0 else s._roll()
	s.caught = has
	s.held = held_s
	s._show()
	return s


func _ready() -> void:
	all.append(self)
	Sim.register("world", self)
	if _mesh == null:
		_mesh = load(MODEL) as Mesh if ResourceLoader.exists(MODEL) else _build()
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	add_child(mi)
	# What hangs in it: a small furred shape, shown only with a catch.
	_catch = MeshInstance3D.new()
	var body := CapsuleMesh.new()
	body.radius = 0.09
	body.height = 0.42
	body.radial_segments = 6
	body.rings = 2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.33, 0.24)
	mat.roughness = 1.0
	# The environment has no ambient light: a little of its own color so it is not black in the shade.
	mat.emission_enabled = true
	mat.emission = Color(0.42, 0.33, 0.24)
	mat.emission_energy_multiplier = 0.25
	body.material = mat
	_catch.mesh = body
	_catch.position = Vector3(0, 0.16, 0.1)
	_catch.rotation.z = PI * 0.5
	_catch.rotation.y = 0.5
	add_child(_catch)


func _exit_tree() -> void:
	all.erase(self)


func _roll() -> float:
	var c := Game.map.world_to_cell(global_position)
	var r: float = Sim.core.call("random", c.y * 4099 + c.x, SALT, 0)
	var t := lerpf(float(WAIT[0]), float(WAIT[1]), r)
	var trees := 0
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var o := c + Vector2i(dx, dz)
			if Game.map.in_bounds(o) and Game.map.tree[Game.map.idx_v(o)] != 0:
				trees += 1
	return t * (WOODS if trees >= 3 else 1.0)


func _show() -> void:
	if _catch != null:
		_catch.visible = caught


## The simulation's tick: the wait for a catch, and how long a catch hangs.
func sim_tick(sdt: float) -> void:
	if not Game.has(&"kit"):
		return
	if caught:
		held += sdt
		if held >= HOLDS:
			caught = false
			held = 0.0
			wait = _roll()
			_show()
			Game.post("Something took a snare's catch.", "info", true)
		return
	var pl: Player = Game.player
	if pl != null and pl.rig != null and pl.rig.walking() and pl.global_position.distance_to(global_position) < SCARED:
		return
	if Campfire.near(global_position, SCARED) != null:
		return
	wait -= sdt
	if wait <= 0.0:
		caught = true
		held = 0.0
		_show()
		Game.post("A snare caught something.", "good", true)


## F at it: the catch into his pack, and it is set again.
func collect(pl: Player) -> void:
	if not caught:
		pl.say("You", "Nothing in the snare yet.")
		return
	var room := Camp.MEAT_MOST - Camp.meat(pl.pack)
	if room <= 0:
		pl.say("You", "No room for more meat.")
		return
	var n := mini(MEAT, room)
	Ailments.add_meat(pl.pack, "raw", n, minf(held, Ailments.RAW_KEEPS * 0.8))
	caught = false
	held = 0.0
	wait = _roll()
	_show()
	pl.gesture("pick_up")
	pl.say("You", "Snare: %d raw meat." % n)


static func near(p: Vector3, reach := REACH) -> Snare:
	var best: Snare = null
	var best_d := reach * reach
	for s in all:
		if not is_instance_valid(s) or s.is_queued_for_deletion():
			continue
		var d := Vector2(s.global_position.x - p.x, s.global_position.z - p.z).length_squared()
		if d < best_d:
			best_d = d
			best = s
	return best


static func clear() -> void:
	for s in all.duplicate():
		if is_instance_valid(s):
			s.queue_free()
	all.clear()


## Two pegs, a bent pole and a loop if the model is missing.
static func _build() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.mat = Tex.S_WOOD
	var wood := Color(0.5, 0.36, 0.22)
	for x in [-0.18, 0.18]:
		mb.add_box(Transform3D(Basis.IDENTITY, Vector3(x, 0.12, 0)), Vector3(0.04, 0.24, 0.04), wood)
	mb.add_beam(Vector3(-0.45, 0, 0), Vector3(-0.3, 0.9, 0), 0.03, 0.03, Color(0.35, 0.5, 0.25))
	mb.add_beam(Vector3(-0.3, 0.9, 0), Vector3(0.0, 0.3, 0), 0.015, 0.015, Color(0.7, 0.62, 0.42))
	return mb.commit()
