class_name Campfire
extends Node3D
## A campfire the owner lights in a nature reserve (Matt, 2026-12-11: "Let
## him start fires too. Let him store and cook meat."). It is made from his
## wood (`Survival.FIRE_WOOD`) where he stands and burns for `FUEL_PER_WOOD`
## game-seconds a piece of wood, at most `FUEL_MOST`. E at it cooks the raw
## meat he carries (`Survival.cook`) or puts on another piece of wood. While
## it burns it lights the ground round it (`light`), crackles (`fire_loop`)
## and keeps the hunters off him: a carnivore does not come for him within
## `GUARD` meters of a burning fire unless it is starving (`guards`). A fire
## that has burned out leaves its ring of stones for `ASH_TIME`, then goes.
## Saved with the reserve (`Survival.to_dict`). The figures are ours.
##
## The wood burns down on the simulation's tick (`sim_tick`, slot "world",
## 2026-12-13). The flame's flicker is drawing, every frame in real time
## (`draw_frame`).

const FUEL_PER_WOOD := 120.0   # game-seconds a piece of wood burns
const FUEL_MOST := 600.0
const GUARD := 9.0             # meters round a burning fire the hunters keep off him
const STARVING := 0.9          # hunger past which a hunter comes anyway
const REACH := 2.6             # meters from which he uses it
const ASH_TIME := 240.0

static var all: Array[Campfire] = []

var fuel := 0.0
var _ash := 0.0
var _flame: MeshInstance3D
var _light: OmniLight3D
var _t := 0.0

const MODEL := "res://assets/environment/campfire.res"
static var _ring_mesh: ArrayMesh
static var _flame_mesh: ArrayMesh
static var _flame_mat: StandardMaterial3D


static func make(parent: Node, at: Vector3, wood_fuel: float) -> Campfire:
	var f := Campfire.new()
	f.fuel = wood_fuel
	parent.add_child(f)
	f.global_position = at
	return f


func _ready() -> void:
	all.append(self)
	Sim.register("world", self)
	if _ring_mesh == null:
		_build_meshes()
	var ring := MeshInstance3D.new()
	ring.mesh = _ring_mesh
	add_child(ring)
	_flame = MeshInstance3D.new()
	_flame.mesh = _flame_mesh
	_flame.material_override = _flame_mat
	_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flame)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.62, 0.3)
	_light.omni_range = 11.0
	_light.omni_attenuation = 1.4
	_light.position = Vector3(0, 0.9, 0)
	_light.shadow_enabled = false
	add_child(_light)
	_show()


func _exit_tree() -> void:
	all.erase(self)
	Audio.detach_loop(self)


func burning() -> bool:
	return fuel > 0.0


func add_wood(n: int) -> void:
	fuel = minf(FUEL_MOST, maxf(fuel, 0.0) + FUEL_PER_WOOD * n)
	_ash = 0.0
	_show()


## Game-seconds it will burn on what it has.
func left() -> float:
	return maxf(0.0, fuel)


func _show() -> void:
	var on := burning()
	_flame.visible = on
	_light.visible = on
	if on:
		Audio.attach_loop(self, "fire_loop")
	else:
		Audio.detach_loop(self)


## The simulation's tick: the wood burns down, and a dead fire's ring goes in time.
func sim_tick(dt: float) -> void:
	if burning():
		fuel -= dt
		if fuel <= 0.0:
			fuel = 0.0
			_show()
	else:
		_ash += dt
		if _ash > ASH_TIME:
			queue_free()


## Drawing, in real time: the flame breathes and the light wavers.
func draw_frame(delta: float, _alpha: float) -> void:
	_t += delta
	if not burning():
		return
	var k := 1.0 + 0.12 * sin(_t * 9.0) + 0.08 * sin(_t * 23.0 + 1.3)
	var low := clampf(fuel / 60.0, 0.35, 1.0)
	_flame.scale = Vector3(1.0, k, 1.0) * low
	_flame.rotation.y = _t * 0.7
	_light.light_energy = (1.4 + 0.35 * sin(_t * 13.0) + 0.2 * sin(_t * 31.0)) * low


## A burning fire within `reach` meters of `p`, nearest first, or null.
static func near(p: Vector3, reach: float, lit := true) -> Campfire:
	var best: Campfire = null
	var best_d := reach * reach
	for f in all:
		if not is_instance_valid(f) or f.is_queued_for_deletion() or (lit and not f.burning()):
			continue
		var d := Vector2(f.global_position.x - p.x, f.global_position.z - p.z).length_squared()
		if d <= best_d:
			best_d = d
			best = f
	return best


## Whether a fire keeps a hunter of `hunger` off someone standing at `p`.
static func guards(p: Vector3, hunger: float) -> bool:
	return hunger < STARVING and near(p, GUARD) != null


static func clear() -> void:
	for f in all.duplicate():
		if is_instance_valid(f):
			f.queue_free()
	all.clear()


static func _build_meshes() -> void:
	var mb := MeshBuilder.new()
	mb.mat = Tex.S_STONE
	var stone := Color(0.5, 0.48, 0.44)
	for i in 9:
		var a := TAU * i / 9.0
		var p := Vector3(cos(a) * 0.55, 0.08, sin(a) * 0.55)
		mb.add_box(Transform3D(Basis(Vector3.UP, -a), p), Vector3(0.24 + 0.06 * (i % 3), 0.18, 0.2), stone.darkened(0.08 * (i % 2)))
	mb.mat = Tex.S_WOOD
	var log_col := Color(0.32, 0.22, 0.14)
	for i in 4:
		var a := TAU * i / 4.0 + 0.4
		var out := Vector3(cos(a), 0, sin(a))
		mb.add_beam(out * 0.42 + Vector3(0, 0.06, 0), out * 0.05 + Vector3(0, 0.36, 0), 0.1, 0.1, log_col)
	mb.add_box(Transform3D(Basis.IDENTITY, Vector3(0, 0.02, 0)), Vector3(0.76, 0.04, 0.76), Color(0.12, 0.11, 0.1))
	_ring_mesh = mb.commit()
	# The fal model of stones, logs and ash (tools/environment/camp_props.py) when it is there.
	if ResourceLoader.exists(MODEL):
		_ring_mesh = load(MODEL) as ArrayMesh
		(_ring_mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter("shade", 0.62)
	# The flame: tongues of fire, crossed cards of several heights that fade
	# out toward their tips, added onto what is behind them.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const TONGUES := [[0.0, 0.0, 1.05, 0.26], [0.6, 0.12, 0.75, 0.2], [2.1, 0.14, 0.82, 0.18],
			[3.7, 0.13, 0.68, 0.2], [5.0, 0.1, 0.9, 0.17], [1.4, 0.05, 0.55, 0.3]]
	for t: Array in TONGUES:
		var at := Vector3(cos(t[0]) * t[1], 0.1, sin(t[0]) * t[1])
		for j in 2:
			var a: float = t[0] + PI * 0.5 * j + 0.3
			var side := Vector3(cos(a), 0, sin(a)) * float(t[3])
			var top := at + Vector3(sin(t[0]) * 0.06, float(t[2]), cos(t[0]) * 0.06)
			var mid := at + Vector3(0, float(t[2]) * 0.35, 0)
			# A diamond: wide low down, narrowing to the tip.
			for q in [[at, mid - side, mid + side], [mid - side, mid + side, top]]:
				for v in 3:
					var y: float = (q[v] as Vector3).y
					var k := clampf((y - 0.1) / float(t[2]), 0.0, 1.0)
					st.set_color(Color(1.0, 0.85 - 0.6 * k, 0.4 - 0.35 * k, 0.95 * (1.0 - k)))
					st.add_vertex(q[v])
	_flame_mesh = st.commit()
	_flame_mat = StandardMaterial3D.new()
	_flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flame_mat.vertex_color_use_as_albedo = true
	_flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flame_mat.albedo_color = Color(1.3, 1.1, 0.9)
	_flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flame_mat.no_depth_test = false
