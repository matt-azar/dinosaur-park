class_name TitanBar
extends Control
## The giant's health, top centre of the screen while it is in the park
## (Matt, 2026-12-09). Drawn in code; reads Game.titan and costs nothing
## while it is away.

const WIDE := 420.0
const HIGH := 16.0

var _shown := 1.0      # the bar eases down to the real figure
var _hit := 0.0        # seconds the bar stays lit after a hit
var _last := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_left = -WIDE * 0.5
	offset_right = WIDE * 0.5
	offset_top = 52.0
	offset_bottom = 52.0 + HIGH + 26.0
	visible = false


## The share of its health left, 0..1.
static func share() -> float:
	var t := Game.titan
	return clampf(t.health / Titan.MAX_HEALTH, 0.0, 1.0) if t != null else 0.0


func _process(delta: float) -> void:
	var t := Game.titan
	var on := t != null and t.active()
	if on != visible:
		visible = on
		_shown = share()
		_last = _shown
	if not on:
		return
	var now := share()
	if now < _last - 0.00001:
		_hit = 0.25
	_last = now
	_hit = maxf(0.0, _hit - delta)
	_shown = move_toward(_shown, now, delta * 0.4) if _shown > now else now
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var now := share()
	var title := Titan.NAME if now > 0.0 else "%s is down" % Titan.NAME
	if now > 0.0 and Game.titan.chase > 0 and Game.plot != null:
		title = "%s: %s" % [Game.plot.chase_title(), Titan.NAME]
	var size := font.get_string_size(title, HORIZONTAL_ALIGNMENT_CENTER, -1, 18)
	draw_string_outline(font, Vector2((WIDE - size.x) * 0.5, 18), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 5, Color(0, 0, 0, 0.85))
	draw_string(font, Vector2((WIDE - size.x) * 0.5, 18), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.96, 0.96, 0.92))
	var box := Rect2(0, 24, WIDE, HIGH)
	draw_rect(box.grow(2.0), Color(0, 0, 0, 0.75))
	draw_rect(box, Color(0.16, 0.05, 0.05, 0.9))
	# What was just shot off shows pale for a moment, then drains.
	draw_rect(Rect2(box.position, Vector2(WIDE * _shown, HIGH)), Color(0.95, 0.85, 0.6, 0.9))
	var red := Color(0.78, 0.12, 0.1).lerp(Color(1.0, 0.45, 0.35), _hit * 4.0)
	draw_rect(Rect2(box.position, Vector2(WIDE * now, HIGH)), red)
	draw_rect(Rect2(box.position, Vector2(WIDE * now, HIGH * 0.35)), Color(1, 1, 1, 0.14))
