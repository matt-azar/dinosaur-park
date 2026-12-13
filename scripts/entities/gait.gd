class_name Gait
extends RefCounted
## Walking, for anyone on two legs. The legs are driven by the ground really
## covered: `step` is told where the walker is each frame and works out the
## rest (how wide the legs swing for that speed, how far through the stride
## they are, which way the body faces). So nobody can slide along standing
## still, whatever moved them, and feet do not skate at any speed.
##
## Guests do the same sums inline (`Visitor._present`) with `swing` and
## `cadence`; staff on foot and the player keep one of these each.

## Hip to sole of the crowd meshes, meters (person.gdshader swings the leg
## from there).
const LEG := 0.9
const WALK_SWING := 0.42
const RUN_SWING := 0.62
## Speeds (for a body of scale 1) at which the stride is a full walk and a full run.
const WALK_PACE := 1.6
const RUN_PACE := 4.0

var phase := 0.0
var stride := 0.0
var yaw := 0.0
var pace := 0.0
var _at := Vector3.INF


## How far the legs swing each way (radians) at `pace` meters a second:
## short steps at a shuffle, a full stride at walking pace, longer running.
static func swing(pace: float) -> float:
	if pace <= WALK_PACE:
		return maxf(0.14, WALK_SWING * sqrt(pace / WALK_PACE))
	return lerpf(WALK_SWING, RUN_SWING, clampf((pace - WALK_PACE) / (RUN_PACE - WALK_PACE), 0.0, 1.0))


## Radians of stride per meter covered: one cycle is two steps, each as long
## as the legs spread at that swing.
static func cadence(stride_now: float, body_scale := 1.0) -> float:
	return PI / (2.0 * LEG * sin(stride_now) * body_scale)


## The walker was not followed for a while (out of view): the next `step`
## starts again from where he is then, standing, and not from here.
func forget() -> void:
	_at = Vector3.INF


## Call every frame with the walker's position. `facing` is used while
## standing; while moving the body turns to the way it is going.
func step(dt: float, at: Vector3, facing: float, body_scale := 1.0) -> void:
	if dt <= 0.0:
		return
	if _at == Vector3.INF or Vector2(at.x - _at.x, at.z - _at.z).length_squared() > 9.0:
		_at = at
		yaw = facing
		pace = 0.0
		stride = 0.0
		return
	var dx := at.x - _at.x
	var dz := at.z - _at.z
	_at = at
	var dist := sqrt(dx * dx + dz * dz)
	pace = lerpf(pace, dist / dt, 1.0 - exp(-dt * 8.0))
	var p := pace / body_scale
	if p < 0.1:
		stride = move_toward(stride, 0.0, dt * 2.5)
		yaw = lerp_angle(yaw, facing, 1.0 - exp(-dt * 6.0))
	else:
		stride = move_toward(stride, swing(p), dt * 2.5)
		if dist > 0.0005:
			yaw = lerp_angle(yaw, atan2(dx, dz), 1.0 - exp(-dt * 9.0))
	phase += dist * cadence(maxf(stride, 0.12), body_scale)
