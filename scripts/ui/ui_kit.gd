class_name UiKit
## The shared look of the Hud's windows (2026-12-12, Matt: "do everything" after
## the review of which windows should be more visual): small-caps section heads,
## tables with striped, clickable rows, small need bars, chips, bar charts and
## code-drawn glyphs. The Controls tab's table set the style. Everything here is
## static and builds plain Controls, so any window or panel can use it:
##
##   UiKit.section(body, "In the park")
##   var t := UiKit.table(body, [["Animal", 0], ["Health", 64, "c"], ["Doing", 150]])
##   UiKit.row(t, ["Rex", UiKit.mini_bar(0.8), "Dozing"], func() -> void: ...)
##
## Cells are a String, a [text, color] pair or any Control. A column is
## [title, width, align]: width 0 takes the room left, align "l" (default),
## "c" or "r". Explanations belong in tooltips (`tip`), not in the window.

const HEAD := Palette.DEEP_TEAL
const TEXT := Palette.INK
const DIM := Color("#554b3f")
const GOOD := Color("#205644")
const BAD := Color("#913523")
const WARN := Palette.UMBER
const ACCENT := Palette.DEEP_TEAL
## The lines of a chart, first and second (Matt, 2026-12-15: the Finances
## chart's profit and money lines were two near-identical teals). A teal and an
## ochre, darker than the palette's so a 2 px line holds 3:1 on the paper and
## the two stay apart for color-blind players as well.
const LINE_A := Color("#1f6e69")
const LINE_B := Color("#a8681c")
const ROW_ODD := Color(Palette.INK, 0.05)
const ROW_EVEN := Color.TRANSPARENT
const ROW_HOVER := Color(Palette.OCHRE_LIGHT, 0.18)
const TRACK := Palette.LIMESTONE
const SMALL := 13
const TINY := 12


## Red through amber to green for a share that is good when full.
static func need_color(v: float) -> Color:
	if v < 0.25:
		return Palette.MADDER_RED
	if v < 0.6:
		return Palette.UMBER.lerp(Palette.OCHRE_LIGHT, inverse_lerp(0.25, 0.6, v))
	return Palette.DEEP_TEAL.lerp(Palette.JADE, inverse_lerp(0.6, 1.0, minf(v, 1.0)))


## A small-caps heading over a group of rows, as in the Controls tab.
static func section(parent: Node, text: String, color := HEAD) -> Label:
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_size_override("font_size", TINY)
	l.add_theme_color_override("font_color", color)
	# A little air above each heading but the first.
	if parent.get_child_count() > 0:
		l.custom_minimum_size.y = 26
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	parent.add_child(l)
	return l


## A line of dim, small text: what a tooltip cannot carry.
static func note(parent: Node, text: String, color := DIM) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(240, 0)
	l.add_theme_font_size_override("font_size", SMALL)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


static func _style(bg: Color, radius := 4, margin := 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	return s


## A table: a header row and nothing else yet. Add rows with `row`.
static func table(parent: Node, cols: Array, header := true) -> VBoxContainer:
	var t := VBoxContainer.new()
	t.add_theme_constant_override("separation", 1)
	t.set_meta("cols", cols)
	t.set_meta("rows", 0)
	parent.add_child(t)
	if header:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		var pad := MarginContainer.new()
		pad.add_theme_constant_override("margin_left", 9)
		pad.add_theme_constant_override("margin_right", 6)
		pad.add_child(h)
		t.add_child(pad)
		for c: Array in cols:
			var l := _cell_label(String(c[0]).to_upper(), HEAD, c)
			l.add_theme_font_size_override("font_size", TINY)
			h.add_child(l)
	return t


static func _cell_label(text: String, color: Color, col: Array) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_size_cell(l, col)
	var align := String(col[2]) if col.size() > 2 else "l"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if align == "r" else (HORIZONTAL_ALIGNMENT_CENTER if align == "c" else HORIZONTAL_ALIGNMENT_LEFT)
	if int(col[1]) > 0:
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


static func _size_cell(c: Control, col: Array) -> void:
	var w := int(col[1])
	if w > 0:
		c.custom_minimum_size.x = w
	else:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.custom_minimum_size.x = 60


## Keep direct references for tables that update cells between rebuilds.
class TableRow extends PanelContainer:
	var mark: ColorRect
	var cells: Array[Control] = []


## One row of a table. `stripe` colors a thin mark at its left edge (an animal
## in trouble, an urgent message). With `on_click` the row lights up under the
## pointer and acts on a left click.
static func row(t: VBoxContainer, cells: Array, on_click := Callable(), tip := "", stripe := Color(0, 0, 0, 0)) -> TableRow:
	var cols: Array = t.get_meta("cols")
	var n: int = t.get_meta("rows")
	t.set_meta("rows", n + 1)
	var base := ROW_ODD if n % 2 == 0 else ROW_EVEN
	var p := TableRow.new()
	var st := _style(base, 4, 0)
	st.content_margin_left = 3
	st.content_margin_right = 6
	p.add_theme_stylebox_override("panel", st)
	p.tooltip_text = tip
	p.mouse_filter = Control.MOUSE_FILTER_STOP if (on_click.is_valid() or tip != "") else Control.MOUSE_FILTER_PASS
	t.add_child(p)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(h)
	var mark := ColorRect.new()
	mark.color = stripe
	mark.custom_minimum_size = Vector2(3, 0)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(mark)
	p.mark = mark
	for i in cells.size():
		var col: Array = cols[i] if i < cols.size() else ["", 0]
		var c: Variant = cells[i]
		var ctl: Control
		if c is Control:
			ctl = c
			_size_cell(ctl, col)
			ctl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		elif c is Array:
			ctl = _cell_label(str(c[0]), c[1], col)
		else:
			ctl = _cell_label(str(c), TEXT, col)
		_quiet(ctl)
		h.add_child(ctl)
		p.cells.append(ctl)
	if on_click.is_valid():
		p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		p.mouse_entered.connect(func() -> void: st.bg_color = ROW_HOVER)
		p.mouse_exited.connect(func() -> void: st.bg_color = base)
		p.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				on_click.call())
	return p


## Labels and bars inside a row let the row take the pointer; buttons keep it.
static func _quiet(c: Control) -> void:
	if c is BaseButton or c is LineEdit:
		return
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in c.get_children():
		if k is Control:
			_quiet(k)


## A slim bar for a share 0..1, colored red to green unless `color` is given.
static func mini_bar(value: float, width := 56, color := Color(0, 0, 0, 0), height := 8) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(width, height)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bg := StyleBoxFlat.new()
	bg.bg_color = TRACK
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	update_mini_bar(bar, value, color)
	return bar


static func update_mini_bar(bar: ProgressBar, value: float, color := Color(0, 0, 0, 0)) -> void:
	bar.value = clampf(value, 0.0, 1.0)
	var fill := bar.get_theme_stylebox("fill") as StyleBoxFlat
	fill.bg_color = color if color.a > 0.0 else need_color(value)


## A labeled bar on its own line: name, bar, optional figure.
static func meter(parent: Node, name: String, value: float, name_width := 96, suffix := "", color := Color(0, 0, 0, 0), tip := "") -> HBoxContainer:
	var r := HBoxContainer.new()
	r.tooltip_text = tip
	r.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	var l := Label.new()
	l.text = name
	l.custom_minimum_size = Vector2(name_width, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_child(l)
	var bar := mini_bar(value, 120, color, 12)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_child(bar)
	if suffix != "":
		var s := Label.new()
		s.text = suffix
		s.custom_minimum_size = Vector2(44, 0)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.add_child(s)
	return r


## A rounded tag: a reward, a kind, a count.
static func chip(text: String, color := ACCENT, tip := "") -> PanelContainer:
	var p := PanelContainer.new()
	var c := color
	c.a = 0.07
	var st := _style(c, 9, 7)
	st.border_color = Color(color.r, color.g, color.b, 0.45)
	st.set_border_width_all(1)
	p.add_theme_stylebox_override("panel", st)
	p.tooltip_text = tip
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", SMALL)
	l.add_theme_color_override("font_color", color.lerp(TEXT, 0.25))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return p


## A small picture drawn in code: "check", "ring", "now", "alert", "info",
## "star", "star_empty", "coin", "clock", "dot", "staff", "cross".
static func glyph(kind: String, color := TEXT, size := 16) -> Control:
	var g := Glyph.new()
	g.kind = kind
	g.color = color
	g.custom_minimum_size = Vector2(size, size)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return g


## A row of `count` stars out of `of`.
static func stars(count: int, of := 5, size := 14, color := ACCENT) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 1)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in of:
		h.add_child(glyph("star" if i < count else "star_empty", color, size))
	return h


## A horizontal bar chart. Each row: {label, value, color, text, tip}; bars are
## scaled to `most` (the largest value if 0). Returns the table.
static func hbars(parent: Node, rows: Array, most := 0.0, label_width := 150, text_width := 56) -> VBoxContainer:
	if most <= 0.0:
		for r: Dictionary in rows:
			most = maxf(most, absf(float(r["value"])))
	most = maxf(most, 0.0001)
	var t := table(parent, [["", label_width], ["", 0], ["", text_width, "r"]], false)
	for r: Dictionary in rows:
		var v := absf(float(r["value"])) / most
		var bar := Bar.new()
		bar.share = v
		bar.color = r.get("color", ACCENT)
		bar.custom_minimum_size = Vector2(60, 12)
		row(t, [String(r["label"]), bar, [String(r.get("text", "")), r.get("text_color", TEXT)]], Callable(), String(r.get("tip", "")))
	return t


## One bar cut into colored parts ([label, value, color]), with a key under it.
static func stacked(parent: Node, parts: Array, height := 14, legend := true) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)
	var s := Stack.new()
	s.parts = parts
	s.custom_minimum_size = Vector2(200, height)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(s)
	if legend:
		var keys := HFlowContainer.new()
		keys.add_theme_constant_override("h_separation", 12)
		box.add_child(keys)
		for p: Array in parts:
			if float(p[1]) <= 0.0:
				continue
			var k := HBoxContainer.new()
			k.add_theme_constant_override("separation", 4)
			var sw := ColorRect.new()
			sw.color = p[2]
			sw.custom_minimum_size = Vector2(10, 10)
			sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			k.add_child(sw)
			var l := Label.new()
			l.text = String(p[0])
			l.add_theme_font_size_override("font_size", SMALL)
			l.add_theme_color_override("font_color", DIM)
			k.add_child(l)
			keys.add_child(k)
	return box


## "- 3 / 4 +": a count with buttons either side.
static func stepper(text: String, color: Color, minus: Callable, plus: Callable, tip_minus := "", tip_plus := "", width := 58) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 2)
	h.add_child(_small_button("-", minus, tip_minus))
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(width, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", color)
	h.add_child(l)
	h.add_child(_small_button("+", plus, tip_plus))
	return h


static func _small_button(text: String, cb: Callable, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(24, 0)
	b.pressed.connect(cb)
	return b


## A card with a colored edge on its left (a piece of advice by priority).
## Returns the column inside it to fill.
static func stripe_card(parent: Node, stripe: Color, bg := ROW_ODD) -> VBoxContainer:
	var p := PanelContainer.new()
	var st := _style(bg, 6, 10)
	st.content_margin_top = 6
	st.content_margin_bottom = 7
	st.border_color = stripe
	st.border_width_left = 3
	p.add_theme_stylebox_override("panel", st)
	parent.add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	p.add_child(col)
	return col



# --- Dialogs -----------------------------------------------------------------

static var _modals: Array = []   # the open dialogs' layers (`modal`); freed ones are skipped


## A dialog in the middle of the screen over the game: the welcome to a new
## park or reserve, a mission's or an exercise's briefing and result (one
## implementation for every mode, Matt, 2026-12-13). A title, the body (text,
## or a Control the caller has filled) and a row of buttons, each
## [text, callable] or [text, callable, tooltip], on a CanvasLayer of its own
## under `parent` (above the Hud, under the Esc menu). `pause` holds the game
## (`Game.hold`) until `close_modal` gives the speed back. `shade` dims the
## screen behind and takes every click; without it the park round the dialog
## stays clickable. While any is open in walk mode the pointer is free and the
## keys are the dialog's, not the owner's (`modal_open`). Nothing headless: null.
static func modal(parent: Node, title: String, body: Variant, buttons: Array, pause := false, shade := false) -> CanvasLayer:
	if DisplayServer.get_name() == "headless":
		return null
	var layer := CanvasLayer.new()
	layer.layer = 4
	parent.add_child(layer)
	layer.scale = Vector2.ONE * Settings.ui_scale
	var root := Control.new()
	root.theme = Hud.make_theme()
	root.size = Vector2(parent.get_viewport().get_visible_rect().size) / Settings.ui_scale
	layer.add_child(root)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if shade:
		var dim := ColorRect.new()
		dim.color = Color(0, 0, 0, 0.35)
		dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		root.add_child(dim)
	else:
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 22)
	t.theme_type_variation = "PlateTitle"
	col.add_child(t)
	if body is Control:
		col.add_child(body as Control)
	else:
		var text := Label.new()
		text.text = str(body)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size = Vector2(520, 0)
		col.add_child(text)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	for b: Array in buttons:
		var btn := Button.new()
		btn.text = String(b[0])
		if buttons.size() == 1:
			btn.theme_type_variation = "PlateAction"
		btn.focus_mode = Control.FOCUS_NONE
		if b.size() > 2:
			btn.tooltip_text = String(b[2])
		btn.pressed.connect(b[1])
		row.add_child(btn)
	if pause:
		Game.hold(layer)
	_modals.append(layer)
	return layer


## Closes a dialog from `modal` (null or already closed: nothing) and gives
## back the speed if it paused the game.
static func close_modal(layer: CanvasLayer) -> void:
	if layer == null or not is_instance_valid(layer):
		return
	_modals.erase(layer)
	Game.release(layer)
	layer.queue_free()


## Whether a dialog from `modal` is open: in walk mode the owner stands still
## and the pointer is free to press its buttons (CameraRig, Player.keys_taken).
static func modal_open() -> bool:
	for m: Variant in _modals:
		if is_instance_valid(m):
			return true
	return false

# --- Rebuilt panels keep the pointer's hover ---------------------------------

## Panels are rebuilt from scratch: windows and the inspector on a timer, many
## after a click. Godot only works out which control lies under a still pointer
## when the mouse next moves, so the button under it lost its hover highlight at
## every rebuild and blinked back as the hand moved (Matt, 2026-12-13: "buttons
## flicker and glitch when hovered"). `clear` empties a panel for its new rows
## and, if the pointer was over it, has the viewport look again once the new rows
## are laid out, later in the same frame, so they are drawn hovered at once.

## Deferred calls the look waits through: each level of nested containers is
## laid out a deferred call after its parent, so this covers the deepest panel
## with room to spare (two were enough for a window in the test).
const HOVER_HOPS := 12

static var _hover_pending := false


## Empties a panel that is about to be filled again. The old rows leave the tree
## at once (laid out beside rows still waiting to be freed, the new ones jumped
## for a frame) and are freed at the end of the frame.
static func clear(box: Node) -> void:
	keep_hover(box)
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


## Call before taking away the controls in `box` that the pointer may be over
## (`clear` does): the control that takes their place under the pointer is
## hovered in the same frame, with its highlight, a row's hover color, a hover
## card and the pointer's shape.
static func keep_hover(box: Node) -> void:
	if _hover_pending or not box.is_inside_tree():
		return
	var vp := box.get_viewport()
	var over := vp.gui_get_hovered_control()
	if over == null or not (over == box or box.is_ancestor_of(over)):
		return
	_hover_pending = true
	_hover_hop.call_deferred(vp.get_instance_id(), HOVER_HOPS)


static func _hover_hop(vp_id: int, left: int) -> void:
	if left > 0:
		_hover_hop.call_deferred(vp_id, left - 1)
		return
	_hover_pending = false
	var vp := instance_from_id(vp_id) as Viewport
	if vp != null and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		vp.update_mouse_cursor_state()


## The longest a panel's refresh waits for a tooltip to be read (seconds; 0
## never waits, which --hovertest uses).
static var tip_hold := 8.0

static var _tip_owner := 0     # the control whose tooltip is being read (instance id)
static var _tip_age := 0.0     # how long its panel's refresh has waited for it (s)


## Whether a panel's timed refresh should wait because the pointer rests on one
## of its controls that has a tooltip. A tooltip belongs to its control, so a
## rebuild takes it away, and it shows again only after the tooltip delay: a
## window rebuilt every second showed its tooltips half the time, the inspector
## (three times a second) never. The refresh waits at most `tip_hold` seconds on
## one control, counted in `period`, the time between the panel's refreshes
## (the Hud's own frame clock, as the refreshes are). Refreshes after a click
## are not held, only the timed ones.
static func reading_tip(box: Control, period: float) -> bool:
	if not box.is_visible_in_tree():
		return false
	var over := box.get_viewport().gui_get_hovered_control()
	if over == null or not box.is_ancestor_of(over):
		return false
	# The control whose tooltip shows: the one under the pointer or, if it has
	# none and lets the pointer through, a parent (as the viewport finds it).
	var at := over.get_local_mouse_position()
	var c := over
	var tip := ""
	while c != null and c != box:
		tip = c.get_tooltip(at)
		if tip != "" or c.mouse_filter == Control.MOUSE_FILTER_STOP:
			break
		at = c.get_transform() * at
		c = c.get_parent_control()
	if tip == "":
		return false
	if over.get_instance_id() != _tip_owner:
		_tip_owner = over.get_instance_id()
		_tip_age = 0.0
	else:
		_tip_age += period
	return _tip_age < tip_hold


## A bar filled to `share` of its width (a bar chart's bar).
class Bar extends Control:
	var share := 0.0
	var color := ACCENT

	func _draw() -> void:
		var h := minf(size.y, 12.0)
		var y := (size.y - h) * 0.5
		draw_rect(Rect2(0, y, size.x, h), TRACK)
		if share > 0.0:
			draw_rect(Rect2(0, y, maxf(2.0, size.x * clampf(share, 0.0, 1.0)), h), color)


## One bar in colored parts.
class Stack extends Control:
	var parts: Array = []

	func _draw() -> void:
		var total := 0.0
		for p: Array in parts:
			total += maxf(0.0, float(p[1]))
		draw_rect(Rect2(Vector2.ZERO, size), TRACK)
		if total <= 0.0:
			return
		var x := 0.0
		for p: Array in parts:
			var w := size.x * maxf(0.0, float(p[1])) / total
			if w > 0.0:
				draw_rect(Rect2(x, 0, w, size.y), p[2])
				x += w
				draw_line(Vector2(x, 0), Vector2(x, size.y), Color(0, 0, 0, 0.35), 1.0)


class Glyph extends Control:
	var kind := "dot"
	var color := TEXT

	func _draw() -> void:
		var s := minf(size.x, size.y)
		var c := size * 0.5
		var r := s * 0.42
		match kind:
			"check":
				draw_circle(c, r, Color(color.r, color.g, color.b, 0.22))
				draw_polyline(PackedVector2Array([c + Vector2(-r * 0.5, 0.0), c + Vector2(-r * 0.12, r * 0.4), c + Vector2(r * 0.55, -r * 0.45)]), color, maxf(1.5, s * 0.12), true)
			"ring":
				draw_arc(c, r, 0.0, TAU, 24, color, maxf(1.0, s * 0.08), true)
			"now":
				draw_arc(c, r, 0.0, TAU, 24, color, maxf(1.0, s * 0.1), true)
				draw_circle(c, r * 0.45, color)
			"dot":
				draw_circle(c, r * 0.6, color)
			"alert":
				var tri := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, r * 0.8), c + Vector2(-r, r * 0.8)])
				draw_colored_polygon(tri, color)
				draw_line(c + Vector2(0, -r * 0.35), c + Vector2(0, r * 0.25), Palette.PLATE_PAPER, maxf(1.5, s * 0.1))
				draw_circle(c + Vector2(0, r * 0.55), maxf(0.8, s * 0.05), Palette.PLATE_PAPER)
			"info":
				draw_circle(c, r, color)
				draw_line(c + Vector2(0, -r * 0.05), c + Vector2(0, r * 0.55), Palette.PLATE_PAPER, maxf(1.5, s * 0.1))
				draw_circle(c + Vector2(0, -r * 0.45), maxf(0.8, s * 0.06), Palette.PLATE_PAPER)
			"cross":
				draw_circle(c, r, Color(color.r, color.g, color.b, 0.22))
				draw_line(c + Vector2(-r, -r) * 0.45, c + Vector2(r, r) * 0.45, color, maxf(1.5, s * 0.12))
				draw_line(c + Vector2(r, -r) * 0.45, c + Vector2(-r, r) * 0.45, color, maxf(1.5, s * 0.12))
			"star", "star_empty":
				var pts := PackedVector2Array()
				for i in 10:
					var a := -PI * 0.5 + i * PI / 5.0
					pts.append(c + Vector2(cos(a), sin(a)) * (r * 1.12 if i % 2 == 0 else r * 0.46))
				if kind == "star":
					draw_colored_polygon(pts, color)
				else:
					pts.append(pts[0])
					draw_polyline(pts, Color(color.r, color.g, color.b, 0.5), 1.0, true)
			"coin":
				draw_circle(c, r, color)
				draw_arc(c, r * 0.68, 0.0, TAU, 20, Color(0, 0, 0, 0.35), 1.0, true)
			"clock":
				draw_arc(c, r, 0.0, TAU, 24, color, maxf(1.0, s * 0.09), true)
				draw_line(c, c + Vector2(0, -r * 0.6), color, maxf(1.0, s * 0.09))
				draw_line(c, c + Vector2(r * 0.45, 0), color, maxf(1.0, s * 0.09))
			"staff":
				draw_circle(c + Vector2(0, -r * 0.45), r * 0.36, color)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.7, r), c + Vector2(-r * 0.45, r * 0.05), c + Vector2(r * 0.45, r * 0.05), c + Vector2(r * 0.7, r)]), color)
