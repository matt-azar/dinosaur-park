extends DinoModel
## GDScript reference only for --posetest. Live models use the native kernel.


var _backing := 0.0
var _lean := 0.0
var _bank := 0.0
var _neck_yaw := 0.0
var _tilt := 0.0
var _pace := 0.0


## Pitch, gape, yaw and extra bend at the root of the neck. Counter
## that bend at the skull so a low stalk keeps the eyes level.
func _hunt_pose(yaw: float, pitch: float) -> Vector4:
	var dip := _graze_pitch * 1.22
	var t := _hunt_s / _style.x
	var aim := clampf(pitch, -0.15, dip * 0.55)
	match _hunt:
		Hunt.STALK:
			return Vector4(0.28 * dip, 0.0, yaw, _style.w)
		Hunt.RUSH:
			return Vector4(aim - 0.12, _style.y * 0.32, yaw, _style.w * 0.45)
		Hunt.BITE:
			var phase := fposmod(t, 1.0)
			var open := smoothstep(0.0, 0.17, phase) * (1.0 - smoothstep(0.23, 0.36, phase))
			var strike := smoothstep(0.13, 0.34, phase) * (1.0 - smoothstep(0.48, 0.85, phase))
			var pull := smoothstep(0.34, 0.56, phase) * (1.0 - smoothstep(0.58, 0.95, phase))
			return Vector4(aim - 0.24 * open + (dip * 0.86 - aim) * strike, _style.y * open + _grip * strike,
					yaw + _style.z * pull, _style.w * (strike - open) * 0.45)
		Hunt.KILL:
			var wrench := sin(t * TAU) * (1.0 - smoothstep(0.55, 1.0, t))
			return Vector4(dip * (0.84 - 0.5 * sin(t * PI)), _grip, _style.z * 1.6 * wrench, 0.0)
	# Take hold low, pull up to one side, swallow and reach down again.
	var phase := fposmod(t * 0.5, 1.0)
	var grip := smoothstep(0.0, 0.12, phase) * (1.0 - smoothstep(0.15, 0.25, phase))
	var lift := smoothstep(0.26, 0.51, phase) * (1.0 - smoothstep(0.68, 1.0, phase))
	var chew := sin(PI * smoothstep(0.53, 0.72, phase))
	return Vector4(dip * (1.0 - lift * 0.72) - 0.12 * lift, _style.y * (0.44 * grip + 0.22 * chew) + _grip * lift,
			_style.z * lift * cos(floorf(t * 0.5) * PI), _style.w * (1.0 - lift) * 0.85)


## speed_factor: speed relative to walking. look_yaw: where the head should
## turn, relative to the body, in radians. sleeping: lie down.
func animate(dt: float, speed_factor: float, grazing: bool, look_yaw: float, sleeping: bool, attention := Attention.NEUTRAL, look_pitch := 0.0, floor_y := Callable()) -> void:
	if Game.no_draw:
		return
	if _dead:
		_feet = null
		if _fall < 1.0:
			_fall = minf(1.0, _fall + dt * 1.2)
			var f := _fall * _fall
			rotation.z = PI * 0.5 * f
			position.y = 0.8 * _size * f
			_turn(_jaw, Quaternion(Vector3.RIGHT, 0.25 * f))
		return
	_time += dt
	var signed_speed := speed_factor
	speed_factor = absf(speed_factor)
	var moving := speed_factor > 0.05
	var sf := clampf(speed_factor, 0.0, 2.2)
	var running := 0.0 if signed_speed < 0.0 else smoothstep(1.0, 1.8, sf)
	if moving:
		# Limit the bob and sway, but never the ground distance covered by the legs.
		# With no foot placement the unmodified clips need their baked stride.
		var stride := _gait.x if floor_y.is_valid() else 1.0
		_phase += TAU * dt * _walk_cadence * signed_speed / (stride * lerpf(1.0, 2.4, running))
	_crouch = lerpf(_crouch, 1.0 if sleeping else 0.0, minf(1.0, dt * 2.0))
	var awake := 1.0 - _crouch
	# Running bipeds lean into the stride, body level, tail out behind.
	_backing = lerpf(_backing, 1.0 if moving and signed_speed < 0.0 else 0.0, minf(1.0, dt * 5.0))
	_lean = lerpf(_lean, clampf(signed_speed - 1.0, 0.0, 1.0) * (0.07 if _biped else 0.03) - 0.035 * _backing, minf(1.0, dt * 3.0))
	var cycle := fposmod(_phase / TAU, 1.0)
	var body_pitch := _lean + cos(_phase * 2.0) * 0.012 * sf
	# A jolt from a hit: fast up, slow back (`flinch`).
	var jolt := 0.0
	if _flinch > 0.0:
		_flinch = maxf(0.0, _flinch - dt * 2.0)
		var ft := 1.0 - _flinch
		jolt = smoothstep(0.0, 0.08, ft) * (1.0 - smoothstep(0.08, 1.0, ft)) * _flinch_k
		body_pitch -= 0.16 * jolt
	# Start with the clips at the current phase (a pose that
	# trails behind lifts planted feet and makes the two legs differ) and
	# ease between the stride and the stance it was modeled in.
	# (a big animal takes longer over its first and last step)
	# (and half as fast again over the last one: the legs settle into the
	# stance rather than snapping to it when the clock stops)
	_stride = move_toward(_stride, 1.0 if moving else 0.0, dt * clampf(9.0 / maxf(_hip * _size, 0.5), 1.6, 5.0) * (1.0 if moving else 0.5))
	var striding := smoothstep(0.0, 1.0, _stride)
	for leg: Array in _leg_tracks:
		var pose := _walk.rotation_track_interpolate(leg[1], cycle * _walk.length)
		if running > 0.0:
			pose = pose.slerp(_run.rotation_track_interpolate(leg[2], cycle * _run.length), running)
		if leg[4]:
			# The legs hang from the body bone: take its pitch back out, or a
			# leaning runner drives its leading foot into the ground.
			pose = Quaternion(Vector3.RIGHT, -body_pitch) * pose
		pose = Quaternion.IDENTITY.slerp(pose, striding).slerp(Quaternion(Vector3.RIGHT, leg[3]), _crouch)
		if attention == Attention.SWIM:
			pose = Quaternion(Vector3.RIGHT, leg[3] * 0.22 + sin(_time * 2.2 + leg[0]) * 0.09)
		_skel.set_bone_pose_rotation(leg[0], pose)
	# The clips also slide knees and ankles along their bones: both legs of a
	# pair walk at one length whatever pose each was modeled in, and a planted
	# foot stays on the ground (see tools/rigging/rig.py, stride).
	for leg: Array in _leg_slides:
		var at := _walk.position_track_interpolate(leg[1], cycle * _walk.length)
		if running > 0.0 and int(leg[2]) >= 0:
			at = at.lerp(_run.position_track_interpolate(leg[2], cycle * _run.length), running)
		_skel.set_bone_pose_position(leg[0], (leg[3] as Vector3).lerp(at, striding * (1.0 - _crouch)))
	# Weight: the body drops onto each planted foot and rides over it, and
	# rolls and sways a little toward the leg that carries it; at rest it
	# shifts slowly from foot to foot.
	var s2 := sin(_phase)
	var bob := (absf(s2) - 0.6) * 0.07 * clampf(speed_factor, 0.0, 2.0) * (_hip / 2.6)
	# Favoring a leg: on the bad leg's step the body drops and rolls away from it.
	var hitch := maxf(0.0, sin(_phase)) * limp * clampf(sf, 0.0, 1.5) if moving else 0.0
	bob -= 0.06 * hitch * (_hip / 2.6)
	var sway := s2 * _gait.z * _hip * (clampf(speed_factor, 0.0, 1.5) + 0.35 * _backing)
	var idle := (1.0 - clampf(speed_factor * 3.0, 0.0, 1.0)) * awake
	var shift := sin(_time * 0.37) * 0.6 + sin(_time * 0.23 + 1.0) * 0.4
	sway += shift * 0.025 * idle * (_hip / 2.6)
	# Breathing: the chest swells (the body bone scales a little, its child
	# bones scale back so legs and neck keep their size), slower and deeper
	# asleep.
	var br := sin(_time * lerpf(1.5, 0.9, _crouch) * (2.6 / maxf(_hip, 1.5)) ** 0.5)
	var breathe := 1.0 + br * lerpf(0.009, 0.014, _crouch)
	_skel.set_bone_pose_scale(_body, Vector3.ONE * breathe)
	for c in _body_kids:
		_skel.set_bone_pose_scale(c, Vector3.ONE / breathe)
	_skel.set_bone_pose_position(_body, _body_rest + Vector3(sway, -_hip * 0.45 * _crouch + bob + br * 0.01, 0))
	var roll := s2 * 0.04 * clampf(speed_factor, 0.0, 1.5) + shift * 0.015 * idle
	roll += 0.09 * hitch - 0.14 * jolt * _flinch_side
	# Leaning into a turn, more the faster it goes.
	_bank = lerpf(_bank, clampf(-turn_rate * 0.1 * clampf(speed_factor, 0.0, 2.0), -0.16, 0.16), minf(1.0, dt * 4.0))
	roll += _bank
	var hips_yaw := cos(_phase) * (0.05 if _biped else 0.025) * clampf(speed_factor, 0.0, 1.5)
	_turn(_body, Quaternion.from_euler(Vector3(body_pitch, hips_yaw, roll)))
	# Head: graze, sleep, roar or look about.
	var roaring := 0.0
	if _roar > 0.0:
		_roar -= dt
		var t := 1.8 - _roar
		roaring = smoothstep(0.0, 0.35, t) * (1.0 - smoothstep(1.3, 1.8, t))
	# Idle animals glance about: a new spot every few seconds, the head
	# snapping there quickly and holding.
	_glance_t -= dt
	if _glance_t <= 0.0:
		_glance_t = _rng.randf_range(1.5, 5.0)
		_glance = Vector2(_rng.randf_range(-0.7, 0.7), _rng.randf_range(-0.12, 0.2)) if _rng.randf() < 0.75 else Vector2.ZERO
	var want_pitch := 0.0
	var want_jaw := 0.0
	var want_yaw := clampf(look_yaw, -0.9, 0.9)
	var curl := 0.0
	if _style.x > 0.0:
		var hunter := get_parent() as Dinosaur
		var stage := _hunt_stage(hunter, attention == Attention.SWIM) if hunter != null else Hunt.NONE
		if stage != _hunt:
			_hunt = stage
			_hunt_s = 0.0
		_hunt_s += dt
	if _hunt != Hunt.NONE:
		var pose := _hunt_pose(want_yaw, look_pitch)
		want_pitch = pose.x
		want_jaw = pose.y
		want_yaw = pose.z
		curl = pose.w
	elif sleeping:
		want_pitch = _graze_pitch * 0.8
		want_yaw = 0.0
	elif attention == Attention.INVESTIGATE:
		# Nose down, sweeping slowly from side to side, mouth shut.
		want_pitch = _graze_pitch * (0.7 + 0.14 * sin(_time * 2.0))
		want_yaw = 0.45 * sin(_time * 1.6)
	elif attention == Attention.WATCH:
		want_pitch = -0.22
		if absf(look_yaw) < 0.01:
			want_yaw = 0.72 * sin(_time * 0.8)
	elif attention == Attention.BROWSE:
		want_pitch = -0.1 + sin(_time * 2.5) * 0.09
		want_jaw = (0.5 + 0.5 * sin(_time * 6.0)) * 0.18
	elif grazing:
		want_pitch = _graze_pitch + sin(_time * 5.0) * 0.06
		want_jaw = (0.5 + 0.5 * sin(_time * 9.0)) * 0.14
		want_yaw = sin(_time * 0.6) * 0.15
	else:
		# The head stays steady while walking: counter the body's pitch.
		want_pitch = sin(_phase * 2.0) * 0.02 * clampf(speed_factor, 0.0, 1.5) + sin(_time * 0.7) * 0.03 - body_pitch * 0.8 - 0.12 * _backing
		want_jaw = maxf(0.0, sin(_time * 0.37) - 0.93) * 0.8
		if absf(look_yaw) < 0.01 and not moving:
			want_yaw = _glance.x
			want_pitch += _glance.y
		elif absf(look_yaw) < 0.01:
			# Walking: it looks where it is turning to before the body gets there.
			want_yaw = clampf(turn_rate * 0.45, -0.5, 0.5)
	if _hunt == Hunt.NONE and not sleeping and not grazing and attention != Attention.INVESTIGATE and attention != Attention.BROWSE:
		# Looking at something above or below it (positive: down).
		want_pitch += look_pitch
	if _contact > 0.0:
		_contact = maxf(0.0, _contact - dt)
		if not sleeping:
			var call_open := sin(PI * _contact)
			want_pitch -= 0.16 * call_open
			want_jaw += 0.32 * call_open
	want_pitch = lerpf(want_pitch, -0.45, roaring)
	want_pitch -= 0.5 * jolt
	want_jaw += 0.4 * jolt
	want_jaw = lerpf(want_jaw, 0.62 + sin(_time * 30.0) * 0.03, roaring)
	want_yaw = want_yaw * (1.0 - roaring) + sin(_time * 7.0) * 0.06 * roaring
	var hunting := _hunt != Hunt.NONE
	_curl = lerpf(_curl, curl, minf(1.0, dt * 12.0))
	_head_pitch = lerpf(_head_pitch, want_pitch, minf(1.0, dt * ((14.0 if hunting else 3.0) + roaring * 6.0 + jolt * 20.0)))
	_jaw_open = lerpf(_jaw_open, want_jaw, minf(1.0, dt * (24.0 if hunting else 10.0)))
	_head_yaw = lerpf(_head_yaw, want_yaw, minf(1.0, dt * (14.0 if hunting else 4.0)))
	_neck_yaw = lerpf(_neck_yaw, _head_yaw, minf(1.0, dt * 1.6))
	_tilt = lerpf(_tilt, -_head_yaw * 0.25 - roll * 0.8, minf(1.0, dt * 3.0))
	# A turn reaches the shoulders first and the tail later. Once the pace
	# settles, the extra pitch dies away, even at a sustained run.
	var signed_pace := -sf if signed_speed < 0.0 else sf
	_pace = lerpf(_pace, signed_pace, 1.0 - exp(-5.0 * dt))
	var impulse := Vector2(clampf(_pace - signed_pace, -1.0, 1.0) * 0.055, clampf(-turn_rate * 0.08, -0.12, 0.12))
	if sleeping or attention == Attention.SWIM:
		impulse = Vector2.ZERO
	_neck_lag = _neck_lag.lerp(impulse, 1.0 - exp(-11.0 * dt))
	_tail_lag = _tail_lag.lerp(_neck_lag, 1.0 - exp(-5.0 * dt))
	# The neck carries most of a slow turn, the head leads a quick one; both
	# cancel some of the body's sway so the head stays on target.
	var y1 := _neck_yaw * 0.4 - hips_yaw * 0.6 + _neck_lag.y
	var y2 := _neck_yaw * 0.35 - hips_yaw * 0.4
	var y3 := _head_yaw - _neck_yaw * 0.75 - _neck_lag.y
	# The tail swings in a wave traveling back from the hips (countering
	# their turn as the animal walks), rises behind a running animal and to
	# roar, and droops asleep.
	var wag := (0.07 + 0.06 * clampf(speed_factor, 0.0, 2.0)) * awake
	var tail_yaw: Array[float] = []
	var tail_pitch: Array[float] = []
	var tail_at := hips_yaw
	for i in _tail.size():
		var lag := i * 0.7
		var yaw := sin(_time * 1.3 - lag) * wag * (0.6 + 0.25 * i) * (1.0 - 0.6 * clampf(speed_factor, 0.0, 1.0))
		yaw += -cos(_phase - lag * 0.6) * (0.05 if _biped else 0.035) * clampf(speed_factor, 0.0, 1.5) * (0.7 + 0.3 * i)
		if attention == Attention.SWIM:
			yaw += sin(_time * 2.7 - lag) * (0.12 + i * 0.035)
		var pitch := 0.09 * _crouch - 0.05 * roaring - _lean * (0.6 if i == 0 else 0.15)
		pitch += sin(_phase * 2.0 - lag) * 0.015 * sf + br * 0.006 * idle
		yaw += _tail_lag.y * 0.65
		pitch += _tail_lag.x * 0.4
		tail_yaw.append(yaw)
		tail_pitch.append(pitch)
		tail_at += yaw * float(_tail.size() - i) / _tail.size()
	# Near a fence the neck and tail bend at their joints just enough to keep
	# off it: the angle the bones above would put the nose (and the tail's
	# tip) at, about the joint, against the nearest the fences allow.
	var want := Vector2.ZERO
	if bend_of.is_valid():
		var neck_at := hips_yaw + y1 + y2 * _neck_w.y + y3 * _neck_w.z
		want = Vector2(float(bend_of.call(1, neck_at)) - neck_at, float(bend_of.call(2, tail_at)) - tail_at)
	_fence = _fence.move_toward(want, dt * FENCE_TURN)
	_turn(_neck1, Quaternion.from_euler(Vector3(_head_pitch * 0.45 + _curl + _neck_lag.x, y1 + _fence.x, 0)))
	_turn(_neck2, Quaternion.from_euler(Vector3(_head_pitch * 0.35, y2, 0)))
	_turn(_head, Quaternion.from_euler(Vector3(_head_pitch * 0.2 - _curl - _neck_lag.x, y3, _tilt)))
	_turn(_jaw, Quaternion(Vector3.RIGHT, _jaw_open))
	for i in _tail.size():
		_turn(_tail[i], Quaternion.from_euler(Vector3(tail_pitch[i], tail_yaw[i] + (_fence.y if i == 0 else 0.0), 0)))
	# Arms (the carnivores): held tucked, swinging a little against the stride.
	for i in _arms.size():
		var side := 1.0 if _skel.get_bone_name(_arms[i]).ends_with("_L") else -1.0
		var a := (-sin(_phase) * 0.12 * side * clampf(speed_factor, 0.0, 1.5) + sin(_time * 0.9 + i) * 0.03) * awake + 0.25 * _crouch
		_turn(_arms[i], Quaternion(Vector3.RIGHT, a))
	if floor_y.is_valid():
		_floor = floor_y
	var contact := 1.0 if floor_y.is_valid() and _crouch < 0.01 and not sleeping else 0.0
	_planted = move_toward(_planted, contact, dt / CONTACT_FADE)
	if _planted > 0.0 and _floor.is_valid():
		if _feet == null:
			_feet = DinoFeet.new(_skel)
		_feet.plant(_skel, _floor, _phase / TAU, running, striding, _hip, smoothstep(0.0, 1.0, _planted))
	else:
		_feet = null
		_floor = Callable()
