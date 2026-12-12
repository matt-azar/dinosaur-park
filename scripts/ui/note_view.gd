class_name NoteView
extends Control
## The abandoned outpost on screen (`Outpost`, 2026-12-12): a researcher's note
## being read (a paper card in the middle, from searching a ruin or J on foot,
## which goes through the notes read so far), and under the compass the radio's
## parts found and the helicopter's time. Drawn in code beside SurvivalHud, in
## the Hud's scaled units. Costs nothing while hidden.

const PAPER := Color(0.88, 0.85, 0.74, 0.96)
const INK := Color(0.16, 0.14, 0.12)
const FADED := Color(0.35, 0.32, 0.27)
const BACK := Color(0.05, 0.07, 0.065, 0.62)
const LIGHT := Color(0.96, 0.95, 0.9)
const DIM := Color(0.78, 0.8, 0.76, 0.85)
const WIDE := 460.0

var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = get_theme_default_font()


func _process(_delta: float) -> void:
	var on := Outpost.active() and SurvivalHud.shown()
	if visible != on:
		visible = on
	if on:
		queue_redraw()


func _input(event: InputEvent) -> void:
	var pl := Game.player
	if not (event is InputEventKey) or not event.pressed or event.echo or not Keys.hit((event as InputEventKey).keycode, "notes"):
		return
	if not Outpost.active() or pl == null or not Survival.active(pl) or pl.keys_taken() or pl.pack_open:
		return
	Outpost.next_note(pl)
	get_viewport().set_input_as_handled()


func _draw() -> void:
	_status()
	if not Outpost.reading.is_empty():
		_card()


func _status() -> void:
	var line := ""
	if Outpost.evac == "called":
		line = "Helicopter in %s. Wait by the relay." % Survival.span(Outpost.evac_t)
	elif Outpost.evac == "landed":
		line = "Helicopter down by the relay. It leaves in %s." % Survival.span(Outpost.evac_t)
	elif not Outpost.have.is_empty():
		line = "Radio parts %d of %d" % [Outpost.have.size(), Outpost.PARTS.size()]
		if Outpost.have.size() >= Outpost.PARTS.size():
			line += ". Call from the relay."
	if line == "":
		return
	var w := _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 24.0
	var box := Rect2((size.x - w) * 0.5, 42, w, 22)
	draw_rect(box, BACK)
	draw_string(_font, Vector2(box.position.x, box.position.y + 16), line, HORIZONTAL_ALIGNMENT_CENTER, w, 14, LIGHT)


func _card() -> void:
	var n := Outpost.note_by_id(String(Outpost.reading.get("id", "")))
	if n.is_empty():
		return
	var title := String(n.get("title", ""))
	var text := String(n.get("text", ""))
	var lines := _wrap(text, WIDE - 40.0, 15)
	var h := 64.0 + lines.size() * 21.0 + 26.0
	var box := Rect2((size.x - WIDE) * 0.5, size.y * 0.5 - h * 0.5 - 40.0, WIDE, h)
	draw_rect(Rect2(box.position + Vector2(4, 5), box.size), Color(0, 0, 0, 0.35))
	draw_rect(box, PAPER)
	draw_rect(box, Color(0.55, 0.5, 0.4, 0.8), false, 1.5)
	draw_string(_font, box.position + Vector2(20, 32), title, HORIZONTAL_ALIGNMENT_LEFT, WIDE - 40.0, 16, INK)
	draw_line(box.position + Vector2(20, 42), box.position + Vector2(WIDE - 20, 42), Color(0.55, 0.5, 0.4, 0.6), 1.0)
	var y := box.position.y + 66.0
	for l: String in lines:
		draw_string(_font, Vector2(box.position.x + 20, y), l, HORIZONTAL_ALIGNMENT_LEFT, WIDE - 40.0, 15, INK)
		y += 21.0
	var k := Outpost.read.find(String(Outpost.reading.get("id", "")))
	var foot := "Note %d of %d found.  %s: %s" % [k + 1, Outpost.read.size(), Keys.short("notes"), "next" if k < Outpost.read.size() - 1 else "put it away"]
	draw_string(_font, Vector2(box.position.x + 20, box.end.y - 12), foot, HORIZONTAL_ALIGNMENT_LEFT, WIDE - 40.0, 12, FADED)


func _wrap(text: String, width: float, fs: int) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for word: String in text.split(" ", false):
		var trial := word if line == "" else line + " " + word
		if _font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width and line != "":
			out.append(line)
			line = word
		else:
			line = trial
	if line != "":
		out.append(line)
	return out
