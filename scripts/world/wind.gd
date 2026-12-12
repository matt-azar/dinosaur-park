class_name Wind
extends RefCounted
## The wind over a nature reserve and the owner's scent on it (Matt,
## 2026-12-12, from the survival list he approved: "Carnivores smell you
## downwind and herbivores bolt early. A wind arrow would make stalking a real
## skill."). The wind swings slowly through the day (`toward`: the unit
## direction it blows to on the ground, x and z) and rises and falls
## (`strength`, 0.35..1). An animal downwind of him smells him whatever his
## stance or cover (`scent`, used by `Player.noticed_by`): within SCENT of its
## reach straight downwind in a full wind, less off the line, nothing outside
## the cone. The compass marks where his scent drifts ("Scent"). The figures
## are ours.

const SCENT := 0.85            # share of an animal's reach at which it smells him, straight downwind in a full wind
const CONE := 0.5              # cosine of the half angle of the scent's cone (60 degrees)
const SWING_DAYS := 0.9        # days for the slow swing to come round

static var fixed: Variant = null   # tests: a Vector2 the wind blows toward, null for the day's wind


static func _days() -> float:
	return float(Game.day) + Game.day_time


static func angle() -> float:
	var t := _days() * TAU / SWING_DAYS
	var s := float(Game.island_seed % 997) * 0.37
	return s + 1.3 * sin(t * 0.31 + s) + 0.5 * sin(t * 1.07 + 2.0 * s) + 0.25 * sin(t * 2.9)


## The unit direction the wind blows toward, on the ground (x, z).
static func toward() -> Vector2:
	if fixed != null:
		return (fixed as Vector2).normalized()
	var a := angle()
	return Vector2(sin(a), cos(a))


static func strength() -> float:
	if fixed != null:
		return 1.0
	var t := _days() * TAU
	return clampf(0.68 + 0.22 * sin(t * 0.83 + 1.0) + 0.12 * sin(t * 3.1), 0.35, 1.0)


## How much of his scent reaches `nose` from `source`, 0..1, by direction
## alone: 1 straight downwind, 0 outside the cone.
static func scent(source: Vector3, nose: Vector3) -> float:
	var d := Vector2(nose.x - source.x, nose.z - source.z)
	if d.length_squared() < 0.01:
		return 1.0
	var c := d.normalized().dot(toward())
	return clampf((c - CONE) / (1.0 - CONE), 0.0, 1.0) * strength()


## "southwest": where it blows to, for texts.
static func toward_name() -> String:
	var v := toward()
	var names := ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
	return names[int(round(fposmod(atan2(-v.x, v.y), TAU) / (TAU / 8.0))) % 8]
