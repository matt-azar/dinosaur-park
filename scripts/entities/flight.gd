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

## Loaded with the script, not on the first takeoff (that load ran inside the
## herd tick: about 20 ms here, and the livestock tick on the old laptop).
const GLIDE: Mesh = preload("res://assets/environment/pterosaur_flight.res")
## Routes longer than this take off (meters, straight line). In a nature
## reserve it flies from a shorter distance than in a park's exhibit.
const FLY_FROM := 50.0
const FLY_FROM_WILD := 36.0
## Height over the higher end and speed in the glide (meters, m/s).
const CRUISE := 22.0
const SPEED := 13.0
## Seconds of beating wings to take off and to land.
const LIFT := 3.0

## Why a park's flyers come home (Matt, 2026-12-12: the player must be told
## why they do not just fly off; Paula explains it). They are hand-reared and
## imprinted on their exhibit's water, where the fish are, and wear tracking
## collars. So a flight in a park ends in its own exhibit, unless:
## - a storm blows it off course: a flight that starts in a storm ends outside
##   with the chance STRAY_STORM (STRAY_SEVERE in a severe one);
## - it is hungry and its water is fished out (`Dinosaur.fish_poor`, hunger
##   over STRAY_HUNGER): it flies off to fish elsewhere, on average once in
##   STRAY_HUNGRY_TIME game-seconds.
## It lands on open ground guests can reach, STRAY_LEAST to STRAY_REACH meters
## off (near water when it went for fish), so it is loose, and the rangers dart
## it and bring it home as any other (`Staff._ranger_jobs`). Never in a nature
## reserve, where nothing is fenced. The figures are ours.
const STRAY_STORM := 0.3
const STRAY_SEVERE := 0.5
const STRAY_HUNGER := 0.6
const STRAY_HUNGRY_TIME := 120.0
const STRAY_LEAST := 40.0
const STRAY_REACH := 160.0
const STRAY_TRIES := 80

## Hunting outside its exhibit (Matt, 2026-12-13: "let quetzalcoatlus in
## exhibits leave to hunt wild goats and pigs", "they should carry the carcass
## back to their exhibit, and guests get the same excitement"). A park's flyer
## at home with meat due and none in its exhibit (`Dinosaur._hunter_eat`, after
## its own goats and pigs) flies out to the nearest wild goat or pig within
## FORAY_REACH, out of a storm. It comes down FORAY_LAND short of
## it, stalks and runs it down on foot, and flies the carcass home
## (`Dinosaur.carry`, hanging CARRY_HANG under it), where it eats it. Out there
## it is not loose (`Dinosaur.foray`: it counts as in its exhibit, no escape
## alert, no rangers, it hunts no guests), and guests see the hunt and the
## carry as a hunt in an exhibit (`Dinosaur.spectacle`). With no kill after
## FORAY_MOST game-seconds it flies home without, and waits FORAY_REST before
## the next try. Should its exhibit go (a fence taken down) it is loose where
## it stands, and the rangers bring it home. The figures are ours.
const FORAY_REACH := 200.0   # meters from it a wild goat or pig may be
const FORAY_LAND := 12.0     # meters short of the prey it comes down
const FORAY_NEAR := 40.0     # once down: meters within which it hunts, or takes meat lying there
const FORAY_MOST := 120.0    # game-seconds out without a kill before it gives up
const FORAY_REST := 90.0     # game-seconds home after an empty trip before it goes again
const FORAY_LOOK := 8.0      # game-seconds between looks for wild prey while none is in reach
const CARRY_HANG := 1.3      # meters under it (times its size) the carcass hangs

var active := false
var home := ParkMap.NO_CELL     # the cell it took off from
var strayed := ""               # "storm" or "fish" while flying off course
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _t := 0.0
var _span := 1.0                # seconds aloft in all
var _top := 0.0
var _mesh: MeshInstance3D
var _mat: ShaderMaterial
## Put in front of the camera for one frame at load so its shader compiles
## under the loading screen, then put back (`present_for_compile`).
var _kept := Transform3D.IDENTITY
var _kept_range := 0.0
var _kept_ok := false
static var _warming: Flight = null
## Coming down out of the sky (Matt, 2026-12-12: one shot in flight dropped to
## the ground at once): `come_down` hands the flight from the glide to a fall.
## A dead or sleeping flyer drops limp under gravity and tumbles; a live one
## (shot, startled, called away) dives steeply with weak, ragged wingbeats and
## lands. The figures are ours.
var falling := false
var _limp := false
var _vel := Vector3.ZERO
var _last := Vector3.INF
var _spin := Vector3.ZERO
const GRAVITY := 9.8
const DIVE_SINK := 11.0       # m/s down in a live dive
const DIVE_DRAG := 0.9        # forward speed lost a second in a dive
const LIMP_DRAG := 0.35       # the same, falling limp
const MAX_FALL := 40.0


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
	var to := route[route.size() - 1]
	var why := ""
	if Game.events != null and Game.events.is_stormy() and may_stray(d):
		var odds := STRAY_SEVERE if Game.events.severity >= Events.SEVERE_MIN else STRAY_STORM
		if Animals.rng.randf() < odds:
			var c := stray_spot(d, false)
			if c != ParkMap.NO_CELL:
				to = Game.map.cell_center(c)
				why = "storm"
	start_to(d, to, why)


## Whether this flyer could stray now: a park's, grown enough to fly, at home
## (not out hunting).
static func may_stray(d: Dinosaur) -> bool:
	return not Game.reserve and d.flies() and not d.loose and d.home_cell != ParkMap.NO_CELL \
		and d.foray == ParkMap.NO_CELL and Game.map.is_exhibit(d.exhibit_region())


## Whether it may fly out hunting now (see FORAY_REACH): at home and standing
## in its exhibit, out of a storm, with wild goats or pigs in reach.
static func may_foray(d: Dinosaur) -> bool:
	if not may_stray(d) or d._in_water() or Game.livestock == null:
		return false
	if Game.events != null and Game.events.is_stormy():
		return false
	return Game.map.region_of(d.cell()) == d.exhibit_region() and Game.livestock.wild_near(d.position, FORAY_REACH) > 0


## The wild goat or pig it flies out for and the cell it comes down on, or
## [null, NO_CELL].
static func foray_prey(d: Dinosaur) -> Array:
	var prey: Stock = Game.livestock.wild_nearest(d.position, FORAY_REACH)
	if prey == null:
		return [null, ParkMap.NO_CELL]
	var c := landing_near(d, prey)
	return [prey if c != ParkMap.NO_CELL else null, c]


## A cell of dry open ground in the prey's region FORAY_LAND short of it on
## the side it comes from (else further round), off roads and paths.
static func landing_near(d: Dinosaur, prey: Stock) -> Vector2i:
	var map := Game.map
	var pc := prey.cell()
	var r := map.region_of(pc)
	if r < 0 or map.is_exhibit(r):
		return ParkMap.NO_CELL
	var back := Vector2(d.position.x - prey.position.x, d.position.z - prey.position.z)
	back = back.normalized() if back.length() > 0.1 else Vector2(1, 0)
	var cells := FORAY_LAND / Game.CELL
	for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.3, -2.3, PI]:
		for k: float in [1.0, 0.6, 1.4]:
			var v := back.rotated(turn) * cells * k
			var c := pc + Vector2i(roundi(v.x), roundi(v.y))
			if map.in_bounds(c) and map.is_walkable(c) and not map.is_water(c) and map.region_of(c) == r \
					and not map.is_road(c) and map.path[map.idx_v(c)] == 0:
				return c
	return ParkMap.NO_CELL


## Where the carcass it carries hangs: under its beak as it flies, never
## below the ground (as it takes off and lands).
static func carry_point(d: Dinosaur) -> Vector3:
	var s := d.size() / float(d.data["scale"])
	var p := d.position + Vector3(sin(d._heading), 0.0, cos(d._heading)) * (0.8 * s) - Vector3(0.0, CARRY_HANG * s, 0.0)
	p.y = maxf(p.y, Game.map.road_y(p.x, p.z) + 0.15)
	return p


## Hungry with its water fished out: whether to fly off for fish this step.
static func wants_out(d: Dinosaur, dt: float) -> bool:
	return d.fish_poor > 0.0 and d.hunger > STRAY_HUNGER and may_stray(d) and Animals.rng.randf() < dt / STRAY_HUNGRY_TIME


## Where a stray comes down: a cell of public ground (guests can reach it, so
## it counts as loose) STRAY_LEAST to STRAY_REACH meters off. For fish, beside
## water with fish in it if there is any such place in reach.
static func stray_spot(d: Dinosaur, for_fish: bool) -> Vector2i:
	var map := Game.map
	var at := d.cell()
	var cells := STRAY_REACH / Game.CELL
	var least := STRAY_LEAST / Game.CELL
	var best := ParkMap.NO_CELL
	var best_s := -1.0
	for i in STRAY_TRIES:
		var a := Animals.rng.randf() * TAU
		var r := lerpf(least, cells, sqrt(Animals.rng.randf()))
		var c := at + Vector2i(roundi(cos(a) * r), roundi(sin(a) * r))
		if not map.in_bounds(c) or not map.is_walkable(c):
			continue
		var reg := map.region_of(c)
		if reg < 0 or not map.is_region_public(reg) or map.is_road(c) or map.path[map.idx_v(c)] != 0:
			continue
		var s := Animals.rng.randf() * 0.1
		if for_fish and Game.fishery != null:
			var f: Vector2 = Game.fishery.near(c, 4)
			s += f.x if f.y >= 1.0 else 0.0
		if s > best_s:
			best_s = s
			best = c
	return best


func start_to(d: Dinosaur, to: Vector3, why := "") -> void:
	active = true
	strayed = why
	home = d.cell()
	_from = d.position
	_to = to
	_to.y = Game.map.road_y(_to.x, _to.z)
	var far := Vector2(_to.x - _from.x, _to.z - _from.z).length()
	_span = far / SPEED + LIFT * 2.0
	_t = 0.0
	_top = maxf(_from.y, _to.y) + CRUISE * maxf(0.6, d.size() / float(d.data["scale"]))
	_top = maxf(_top, Game.WATER_LEVEL + CRUISE)
	d._heading = atan2(_to.x - _from.x, _to.z - _from.z)
	d.rotation.y = d._heading
	_show(d, true)


## Where this flight comes down (as it was given).
func bound_for() -> Vector3:
	return _to


## One frame aloft. Lands at the end of the route and hands back.
func step(d: Dinosaur, dt: float, _adt: float) -> void:
	if falling:
		_fall(d, dt)
		return
	_t += dt
	var k := clampf(_t / _span, 0.0, 1.0)
	# Along the line at an even pace once up, height eased up and down.
	var lift := LIFT / _span
	var along := smoothstep(0.0, 1.0, k)
	var p := _from.lerp(_to, along)
	var up := smoothstep(0.0, lift * 1.6, k) * (1.0 - smoothstep(1.0 - lift * 1.6, 1.0, k))
	p.y = lerpf(lerpf(_from.y, _to.y, along), _top, up)
	if dt > 0.0 and _last != Vector3.INF:
		_vel = (p - _last) / dt
	_last = p
	d.position = p
	if _mat != null:
		var beat := 1.0 - smoothstep(lift * 0.6, lift * 1.6, k) + smoothstep(1.0 - lift * 1.6, 1.0 - lift * 0.6, k)
		_mat.set_shader_parameter("flap", clampf(beat, 0.0, 1.0))
		# Banked a little into the glide, tipped nose up to land.
		_mesh.rotation = Vector3(-0.25 * smoothstep(1.0 - lift * 1.2, 1.0, k), 0.0, 0.0)
	if k >= 1.0:
		land(d)


## From the glide into a fall where it is: limp (dead or asleep) or a live dive.
## Turning limp mid-dive (killed by a second shot) is allowed.
func come_down(d: Dinosaur, limp: bool) -> void:
	if not active or (falling and (_limp or not limp)):
		return
	if not falling:
		strayed = ""   # it never reaches where it was going
	falling = true
	_limp = limp
	if _vel == Vector3.ZERO:
		_vel = Vector3(sin(d._heading), 0.0, cos(d._heading)) * SPEED
	if limp:
		_vel.y = minf(_vel.y, 1.5)
		var r := float(d.number % 5) - 2.0
		_spin = Vector3(2.2 + absf(r) * 0.4, 0.0, 1.6 * signf(r + 0.5))


func _fall(d: Dinosaur, dt: float) -> void:
	if dt <= 0.0:
		return
	var p := d.position
	if _limp:
		_vel.y = maxf(_vel.y - GRAVITY * dt, -MAX_FALL)
		var keep := exp(-LIMP_DRAG * dt)
		_vel.x *= keep
		_vel.z *= keep
	else:
		_vel.y = move_toward(_vel.y, -DIVE_SINK, GRAVITY * 1.5 * dt)
		var keep := exp(-DIVE_DRAG * dt)
		_vel.x *= keep
		_vel.z *= keep
	p += _vel * dt
	var ground := maxf(Game.map.road_y(p.x, p.z), Game.WATER_LEVEL if Game.map.is_water(Game.map.world_to_cell(p)) else -INF)
	d.position = p
	if _mesh != null:
		if _limp:
			_mesh.rotation += _spin * dt
			if _mat != null:
				_mat.set_shader_parameter("flap", 0.0)
		else:
			# Nose down, wings beating weakly and out of time.
			_mesh.rotation = _mesh.rotation.lerp(Vector3(0.5, 0.0, sin(_t * 9.0) * 0.12), minf(1.0, dt * 4.0))
			if _mat != null:
				_mat.set_shader_parameter("flap", 0.45 + 0.35 * sin(_t * 5.0))
	_t += dt
	if p.y <= ground + 0.05:
		d.position.y = ground
		if Game.fx != null and Game.map.is_water(d.cell()):
			Game.fx.splash(d.position, d.size())
		land(d)


## Down where it was going (or wherever it is, called from outside).
func land(d: Dinosaur) -> void:
	if not active:
		return
	active = false
	falling = false
	_limp = false
	_last = Vector3.INF
	_vel = Vector3.ZERO
	if _mesh != null:
		_mesh.rotation = Vector3.ZERO
	if strayed != "":
		d.stray_why = strayed
		strayed = ""
	var c := Game.map.nearest_walkable(d.cell(), 4)
	if c != ParkMap.NO_CELL and Game.map.cell_center(c).distance_to(Vector3(d.position.x, 0, d.position.z)) > 1.5:
		var at := Game.map.cell_center(c)
		d.position.x = at.x
		d.position.z = at.z
	d.position.y = Game.map.road_y(d.position.x, d.position.z)
	_show(d, false)
	d._landed()


## The glide mesh, made when the animal is placed (`BuildTool.spawn_dino`),
## hidden until it takes off. Headless runs draw nothing and skip it.
func prepare(d: Dinosaur) -> void:
	if _mesh != null:
		return
	_make_mesh(d)


func _make_mesh(d: Dinosaur) -> void:
	if DisplayServer.get_name() == "headless" or GLIDE == null:
		return
	_mesh = MeshInstance3D.new()
	_mesh.mesh = GLIDE
	var m := GLIDE.surface_get_material(0)
	if m is ShaderMaterial:
		_mat = (m as ShaderMaterial).duplicate()
		_mat.set_shader_parameter("phase", float(d.number % 7))
		_mesh.material_override = _mat
	var s := d.size() / float(d.data["scale"])
	_mesh.scale = Vector3.ONE * s
	_mesh.visible = false
	d.add_child(_mesh)


## One glide in front of the camera for the frame about to be drawn, so the
## Compatibility renderer compiles its shader under the loading screen instead
## of the first time a flyer is on screen. No mesh on a headless run.
static func present_for_compile(main: Node) -> void:
	if DisplayServer.get_name() == "headless" or _warming != null:
		return
	var cam := main.get_viewport().get_camera_3d()
	if cam == null and main.get("rig") != null and main.rig != null:
		cam = main.rig.camera
	if cam == null:
		return
	for d in Game.dinosaurs:
		if d.flight != null and d.flight._mesh != null:
			_warming = d.flight
			break
	if _warming == null:
		return
	var mesh := _warming._mesh
	_warming._kept = mesh.transform
	_warming._kept_range = mesh.visibility_range_end
	_warming._kept_ok = true
	mesh.visibility_range_end = 0.0
	mesh.visible = true
	# A speck in view: enough for the renderer to compile the shader, too
	# small to see, including the frame a benchmark switches preset.
	mesh.global_position = cam.global_position - cam.global_transform.basis.z * 12.0
	mesh.scale = Vector3.ONE * 0.001


## Back where `prepare` left it, hidden, before the player can see it.
static func stow_after_compile() -> void:
	if _warming == null:
		return
	var mesh := _warming._mesh
	if mesh != null and _warming._kept_ok:
		mesh.transform = _warming._kept
		mesh.visibility_range_end = _warming._kept_range
		mesh.visible = false
	_warming._kept_ok = false
	_warming = null


func _show(d: Dinosaur, flying: bool) -> void:
	if d.model != null:
		d.model.visible = not flying
	if DisplayServer.get_name() == "headless":
		return
	if _mesh == null:
		_make_mesh(d)
	if _mesh != null:
		_mesh.visible = flying
