class_name Flight
extends RefCounted
## A Quetzalcoatlus in the air (species data `"flies"`, `Dinosaur.flies()`).
## A grown one with a long way to walk takes off and flies it instead: up,
## a glide, and down at the end of the route it was given. The route comes
## from the dinosaur graph, so in a park it lands in its own exhibit, and it
## counts as being where it took off until it is down (`home`): a flyer never
## escapes by flying. While aloft the rigged model is hidden and one gliding
## mesh is drawn instead (`assets/environment/pterosaur_flight.res`,
## `shaders/pterosaur.gdshader`). Not saved: a park loaded mid-flight has it
## standing where it took off. The figures are ours.

const MESH := "res://assets/environment/pterosaur_flight.res"
## Routes longer than this take off (meters, straight line). In a nature
## reserve it flies from a shorter distance than in a park's exhibit.
const FLY_FROM := 50.0
const FLY_FROM_WILD := 36.0
## Height over the higher end and speed in the glide (meters, m/s).
const CRUISE := 22.0
const SPEED := 13.0
## Seconds of beating wings to take off and to land.
const LIFT := 3.0

var active := false
var home := ParkMap.NO_CELL     # the cell it took off from
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _t := 0.0
var _span := 1.0                # seconds aloft in all
var _top := 0.0
var _mesh: MeshInstance3D
var _mat: ShaderMaterial


## Whether a walk of this route is worth flying.
static func worth(d: Dinosaur, route: Array[Vector3]) -> bool:
	if route.is_empty() or not d.flies():
		return false
	var end := route[route.size() - 1]
	var far := Vector2(end.x - d.position.x, end.z - d.position.z).length()
	return far >= (FLY_FROM_WILD if Game.reserve else FLY_FROM)


func start(d: Dinosaur, route: Array[Vector3]) -> void:
	if route.is_empty():
		return
	active = true
	home = d.cell()
	_from = d.position
	_to = route[route.size() - 1]
	_to.y = Game.map.road_y(_to.x, _to.z)
	var far := Vector2(_to.x - _from.x, _to.z - _from.z).length()
	_span = far / SPEED + LIFT * 2.0
	_t = 0.0
	_top = maxf(_from.y, _to.y) + CRUISE * maxf(0.6, d.size() / float(d.data["scale"]))
	_top = maxf(_top, Game.WATER_LEVEL + CRUISE)
	d._heading = atan2(_to.x - _from.x, _to.z - _from.z)
	d.rotation.y = d._heading
	_show(d, true)


## One frame aloft. Lands at the end of the route and hands back.
func step(d: Dinosaur, dt: float, _adt: float) -> void:
	_t += dt
	var k := clampf(_t / _span, 0.0, 1.0)
	# Along the line at an even pace once up, height eased up and down.
	var lift := LIFT / _span
	var along := smoothstep(0.0, 1.0, k)
	var p := _from.lerp(_to, along)
	var up := smoothstep(0.0, lift * 1.6, k) * (1.0 - smoothstep(1.0 - lift * 1.6, 1.0, k))
	p.y = lerpf(lerpf(_from.y, _to.y, along), _top, up)
	d.position = p
	if _mat != null:
		var beat := 1.0 - smoothstep(lift * 0.6, lift * 1.6, k) + smoothstep(1.0 - lift * 1.6, 1.0 - lift * 0.6, k)
		_mat.set_shader_parameter("flap", clampf(beat, 0.0, 1.0))
		# Banked a little into the glide, tipped nose up to land.
		_mesh.rotation = Vector3(-0.25 * smoothstep(1.0 - lift * 1.2, 1.0, k), 0.0, 0.0)
	if k >= 1.0:
		land(d)


## Down where it was going (or wherever it is, called from outside).
func land(d: Dinosaur) -> void:
	if not active:
		return
	active = false
	var c := Game.map.nearest_walkable(d.cell(), 4)
	if c != ParkMap.NO_CELL and Game.map.cell_center(c).distance_to(Vector3(d.position.x, 0, d.position.z)) > 1.5:
		var at := Game.map.cell_center(c)
		d.position.x = at.x
		d.position.z = at.z
	d.position.y = Game.map.road_y(d.position.x, d.position.z)
	_show(d, false)


func _show(d: Dinosaur, flying: bool) -> void:
	if d.model != null:
		d.model.visible = not flying
	if DisplayServer.get_name() == "headless":
		return
	if flying and _mesh == null:
		var mesh: Mesh = load(MESH) if ResourceLoader.exists(MESH) else null
		if mesh == null:
			return
		_mesh = MeshInstance3D.new()
		_mesh.mesh = mesh
		var m := mesh.surface_get_material(0)
		if m is ShaderMaterial:
			_mat = (m as ShaderMaterial).duplicate()
			_mat.set_shader_parameter("phase", float(d.number % 7))
			_mesh.material_override = _mat
		var s := d.size() / float(d.data["scale"])
		_mesh.scale = Vector3.ONE * s
		d.add_child(_mesh)
	if _mesh != null:
		_mesh.visible = flying
