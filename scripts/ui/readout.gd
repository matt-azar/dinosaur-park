class_name Readout
## The inspector's pieces (2026-12-12, the UI review Matt approved): a row of
## key figures in boxes at the top, two bars a row under it, and lines whose
## explanation is in a tooltip, marked with a small "i". In the look of UiKit.
##
##   Readout.stats(body, [["Age", "4 days"], ["Weight", "2.1 t", Color.WHITE, "Build 1.04"]])
##   Readout.bars(body, [["Health", d.health], ["Fed", 1.0 - d.hunger]])
##   Readout.line(body, "As an exhibit 7.4 / 10", "Visibility: ...")


## A row of figures, each a caption over a value: [caption, value, color, tip].
static func stats(parent: Node, items: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	for it: Array in items:
		var p := PanelContainer.new()
		var st := StyleBoxFlat.new()
		st.bg_color = Color(1, 1, 1, 0.06)
		st.set_corner_radius_all(4)
		st.content_margin_left = 6
		st.content_margin_right = 6
		st.content_margin_top = 2
		st.content_margin_bottom = 3
		p.add_theme_stylebox_override("panel", st)
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tip := String(it[3]) if it.size() > 3 else ""
		p.tooltip_text = tip
		p.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_IGNORE
		row.add_child(p)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", -2)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(col)
		var cap := Label.new()
		cap.text = String(it[0]).to_upper()
		cap.add_theme_font_size_override("font_size", UiKit.TINY - 1)
		cap.add_theme_color_override("font_color", UiKit.HEAD)
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(cap)
		var val := Label.new()
		val.text = String(it[1])
		val.add_theme_font_size_override("font_size", 15)
		val.add_theme_color_override("font_color", it[2] if it.size() > 2 and it[2] is Color else UiKit.TEXT)
		val.clip_text = true
		val.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		val.custom_minimum_size = Vector2(30, 0)
		val.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(val)
	return row


## Bars with the name and value inside, `cols` a row: [name, share, tip, figure].
static func bars(parent: Node, items: Array, cols := 2) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = cols
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	parent.add_child(grid)
	for it: Array in items:
		var m := MeterBar.new(String(it[0]), float(it[1]), String(it[2]) if it.size() > 2 else "", String(it[3]) if it.size() > 3 else "")
		grid.add_child(m)
	return grid


## A line of text that says more when pointed at: the text, then a small "i".
## With no tip it is a plain line.
static func line(parent: Node, text: String, tip := "", color := UiKit.TEXT, size := 0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 5)
	h.tooltip_text = tip
	h.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_IGNORE
	parent.add_child(h)
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size = Vector2(200, 0)
	l.add_theme_color_override("font_color", color)
	if size > 0:
		l.add_theme_font_size_override("font_size", size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(l)
	if tip != "":
		var g := UiKit.glyph("info", Color(0.72, 0.76, 0.74, 0.8), 13)
		g.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		h.add_child(g)
	return h


## A dark, rounded box to hold a card's rows (a study, a dig site, a species).
static func card(parent: Node, border := Color(0, 0, 0, 0), tip := "") -> VBoxContainer:
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(1, 1, 1, 0.045)
	st.set_corner_radius_all(6)
	st.content_margin_left = 8
	st.content_margin_right = 8
	st.content_margin_top = 5
	st.content_margin_bottom = 6
	if border.a > 0.0:
		st.border_color = border
		st.border_width_left = 3
	p.add_theme_stylebox_override("panel", st)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.tooltip_text = tip
	p.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_PASS
	parent.add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	p.add_child(col)
	return col
