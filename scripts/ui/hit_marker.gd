class_name HitMarker
extends RefCounted
## The owner's hit marker, whatever he fires and in every mode (Matt,
## 2026-12-12: "show a hitmarker ... Make it satisfying"; one implementation
## for every weapon, Matt, 2026-12-13): four slanted ticks round the aim that
## punch out big and snap in, white for a hit, red and larger for a kill (a
## head-shot kill a little larger still), then fade. A weapon keeps one
## (`Rifle.mark`, `Helicopter.mark`), steps it in real time and calls `hit`;
## the Hud and SurvivalHud draw it with `draw`. Also the red arc on the side a
## bite came from (`bite_arc`), in a park and in a reserve.

const TIME := 0.35        # real seconds a hit shows
const KILL_TIME := 0.7    # and a kill

var t := 0.0              # real seconds left
var kill := false
var head := false


## Something alive was struck. `held`: a gun firing many rounds a second,
## whose later hits neither cut a kill's marker short nor restart a hit's.
func hit(is_kill: bool, is_head := false, held := false) -> void:
	if not held:
		t = KILL_TIME if is_kill else TIME
		kill = is_kill
		head = is_head
	elif is_kill:
		t = KILL_TIME
		kill = true
		head = is_head
	elif not kill or t < KILL_TIME - 0.25:
		t = maxf(t, TIME)
		kill = false
		head = false


func step(delta: float) -> void:
	t = maxf(0.0, t - delta)


## Draws it round `c` on `ci`. `inner` and `outer`: where the ticks start and
## end, for a hit (x) and for a kill (y), before the scale `s`.
func draw(ci: CanvasItem, c: Vector2, inner: Vector2, outer: Vector2, s := 1.0) -> void:
	if t <= 0.0:
		return
	var life := KILL_TIME if kill else TIME
	var pop := 1.0 + 0.55 * (1.0 - smoothstep(0.0, 0.07, life - t))
	var a := minf(1.0, t / 0.15)
	var col := Color(1.0, 0.22, 0.16, a) if kill else Color(1, 1, 1, a)
	var from := (inner.y if kill else inner.x) * s * pop
	var to := (outer.y if kill else outer.x) * s * pop * (1.12 if head and kill else 1.0)
	var width := (3.0 if kill else 2.2) * s
	for layer in 2:
		for k in 4:
			var d := Vector2(1, 1).rotated(k * PI * 0.5).normalized()
			if layer == 0:
				ci.draw_line(c + d * from, c + d * to, Color(0, 0, 0, a * 0.55), width + 2.5, true)
			else:
				ci.draw_line(c + d * from, c + d * to, col, width, true)


## The red arc round the middle of `ci` on the side the owner's last bite came
## from, fading as `Player.hurt_dir_t` runs out. Nothing when there is none.
static func bite_arc(ci: Control, pl: Player, cam: Camera3D) -> void:
	if pl == null or cam == null or pl.hurt_dir_t <= 0.0 or pl.hurt_from == Vector3.INF:
		return
	var to := pl.hurt_from - pl.position
	var right := cam.global_basis.x
	var fwd := -cam.global_basis.z
	right.y = 0.0
	fwd.y = 0.0
	var theta := atan2(to.dot(right.normalized()), to.dot(fwd.normalized())) - PI * 0.5
	var alpha := minf(1.0, pl.hurt_dir_t)
	ci.draw_arc(ci.size * 0.5, 130.0, theta - 0.4, theta + 0.4, 20, Color(0.9, 0.08, 0.05, 0.75 * alpha), 10.0, true)
