class_name DevTools
extends VBoxContainer
## The title menu's Developer tab (DevEdits; Matt, 2026-12-12): pick a mission
## or an exercise, change any of its data, write notes for the agent, and save
## it to the developer folder. "Edit the island" opens its island in the game
## to work on (DevBar), "Play" plays it as saved, "Revert" deletes the edit.
## A copy under a new name becomes a mission or exercise of its own.

var _pick: OptionButton
var _form: VBoxContainer
var _note: Label
var _new_id: LineEdit
var _notes: TextEdit
## key > [editor, the built-in value's type]
var _fields := {}
var _entries: Array = []   # [kind, id] in the order of _pick
var _kind := ""
var _id := ""
var _armed := ""


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var intro := Label.new()
	intro.text = "Change a mission or exercise and save it. Edits go to the folder below, where an agent can pick them up, and the game plays them as saved."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(480, 0)
	intro.modulate = Color(0.75, 0.78, 0.75)
	add_child(intro)
	var row := HBoxContainer.new()
	add_child(row)
	_pick = OptionButton.new()
	_pick.focus_mode = Control.FOCUS_NONE
	_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pick.item_selected.connect(func(i: int) -> void: _show(i))
	row.add_child(_pick)
	_btn(row, "Open folder", func() -> void:
		DirAccess.make_dir_recursive_absolute(DevEdits.DIR)
		OS.shell_open(DevEdits.folder()))
	var where := Label.new()
	where.text = DevEdits.folder()
	where.add_theme_font_size_override("font_size", 12)
	where.modulate = Color(0.7, 0.72, 0.7)
	where.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	where.custom_minimum_size = Vector2(480, 0)
	add_child(where)
	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size = Vector2(480, 0)
	_note.add_theme_color_override("font_color", Hud.ACCENT)
	add_child(_note)
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 6)
	add_child(acts)
	_btn(acts, "Save", _save).tooltip_text = "Save the data and notes below"
	_btn(acts, "Edit the island", func() -> void:
		if _save():
			DevEdits.start(_kind, _id, "edit", get_tree())).tooltip_text = "Save, then open the island in the game to change the ground, trees and rocks (and the start and goal of a mission)"
	_btn(acts, "Play", func() -> void:
		if _save():
			DevEdits.start(_kind, _id, "play", get_tree())).tooltip_text = "Save, then play it as a player would"
	_btn(acts, "Revert", _revert).tooltip_text = "Delete the edit and its island (a new one is deleted outright)"
	var copy := HBoxContainer.new()
	add_child(copy)
	var cl := Label.new()
	cl.text = "Copy as a new one named"
	copy.add_child(cl)
	_new_id = LineEdit.new()
	_new_id.placeholder_text = "e.g. summit_night"
	_new_id.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_child(_new_id)
	_btn(copy, "Save as new", _save_new)
	var nl := Label.new()
	nl.text = "Notes for the agent (what you changed, what you want)"
	add_child(nl)
	_notes = TextEdit.new()
	_notes.custom_minimum_size = Vector2(480, 80)
	_notes.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	add_child(_notes)
	_form = VBoxContainer.new()
	_form.add_theme_constant_override("separation", 6)
	add_child(_form)
	refresh()


func _btn(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## Lists them again, keeping the one shown if it is still there.
func refresh(keep_kind := "", keep_id := "") -> void:
	if keep_kind == "":
		keep_kind = _kind
		keep_id = _id
	_pick.clear()
	_entries.clear()
	var sel := 0
	for kind: String in DevEdits.KINDS:
		for id in DevEdits.ids(kind):
			var def := DevEdits.def_of(kind, id)
			var tag := ""
			if not DevEdits.base_list(kind).has(id):
				tag = "  (new)"
			elif DevEdits.edited(kind, id):
				tag = "  (edited)"
			if kind == keep_kind and id == keep_id:
				sel = _entries.size()
			_pick.add_item("%s: %s%s" % [kind.capitalize(), def.get("title", id), tag])
			_entries.append([kind, id])
	_pick.selected = sel
	_show(sel)


func _show(i: int) -> void:
	if i < 0 or i >= _entries.size():
		return
	_kind = String(_entries[i][0])
	_id = String(_entries[i][1])
	_armed = ""
	_fields.clear()
	for c in _form.get_children():
		_form.remove_child(c)
		c.queue_free()
	var def := DevEdits.def_of(_kind, _id)
	var file := DevEdits.read(_kind, _id)
	_notes.text = String(file.get("notes", ""))
	var bits: Array[String] = ["%s \"%s\"" % [_kind.capitalize(), _id]]
	if DevEdits.edited(_kind, _id):
		bits.append("edited %s" % file.get("saved_at", ""))
		var changed: Array = file.get("changed", [])
		if not changed.is_empty():
			bits.append("changed: %s" % ", ".join(changed))
		if DevEdits.has_island(_kind, _id):
			bits.append("island saved")
	else:
		bits.append("built-in, not edited")
	_note.text = ", ".join(bits) + "."
	var keys: Array = def.keys()
	if _kind == "mission" and not def.has("start_cell"):
		keys.append("start_cell")   # cells, set on the island or typed here
	if _kind == "mission" and not def.has("goal_cell"):
		keys.append("goal_cell")
	for k: String in keys:
		_field(k, def.get(k, []))


## One row: the key and an editor fit for its value.
func _field(key: String, v: Variant) -> void:
	var l := Label.new()
	l.text = key
	l.add_theme_color_override("font_color", Hud.ACCENT)
	_form.add_child(l)
	var ed: Control
	match typeof(v):
		TYPE_BOOL:
			var cb := CheckBox.new()
			cb.button_pressed = bool(v)
			cb.text = "yes"
			ed = cb
		TYPE_STRING:
			var s := String(v)
			if s.length() > 60:
				var te := TextEdit.new()
				te.text = s
				te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
				te.custom_minimum_size = Vector2(480, 90)
				ed = te
			else:
				var le := LineEdit.new()
				le.text = s
				ed = le
		TYPE_INT, TYPE_FLOAT:
			var le := LineEdit.new()
			le.text = _json(v)
			ed = le
		_:
			var te := TextEdit.new()
			te.text = _pretty(v)
			var lines := te.text.count("\n") + 1
			te.custom_minimum_size = Vector2(480, clampf(lines * 20.0 + 16.0, 40.0, 320.0))
			ed = te
	_form.add_child(ed)
	_fields[key] = [ed, typeof(v)]


## JSON with whole numbers written whole.
static func _json(v: Variant) -> String:
	match typeof(v):
		TYPE_FLOAT:
			var f := float(v)
			return str(int(f)) if f == floorf(f) and absf(f) < 1e15 else str(f)
		TYPE_ARRAY:
			var parts: Array[String] = []
			for e: Variant in v:
				parts.append(_json(e))
			return "[" + ", ".join(parts) + "]"
		TYPE_DICTIONARY:
			var parts: Array[String] = []
			for k: Variant in v:
				parts.append("%s: %s" % [JSON.stringify(str(k)), _json(v[k])])
			return "{" + ", ".join(parts) + "}"
	return JSON.stringify(v)


## Lists of lists (a layout, the conditions) one item a line.
static func _pretty(v: Variant) -> String:
	if v is Array and not (v as Array).is_empty() and ((v as Array)[0] is Array or (v as Array)[0] is Dictionary):
		var parts: Array[String] = []
		for e: Variant in v:
			parts.append("  " + _json(e))
		return "[\n" + ",\n".join(parts) + "\n]"
	return _json(v)


## The form as data, or a String saying what is wrong.
func _read() -> Variant:
	var def := {}
	for k: String in _fields:
		var ed: Control = _fields[k][0]
		var t := int(_fields[k][1])
		if ed is CheckBox:
			def[k] = (ed as CheckBox).button_pressed
			continue
		var text: String = (ed as LineEdit).text if ed is LineEdit else (ed as TextEdit).text
		match t:
			TYPE_STRING:
				def[k] = text
			TYPE_INT, TYPE_FLOAT:
				var s := text.strip_edges()
				if s.is_valid_int():
					def[k] = s.to_int()
				elif s.is_valid_float():
					def[k] = s.to_float()
				else:
					return "\"%s\" is not a number." % k
			_:
				var s := text.strip_edges()
				if s == "" or s == "[]":
					if k in ["start_cell", "goal_cell"]:
						continue   # not set: the mission finds its own
					def[k] = []
					continue
				var json := JSON.new()
				if json.parse(s) != OK:
					return "\"%s\": %s (line %d)." % [k, json.get_error_message(), json.get_error_line() + 1]
				if typeof(json.data) != t:
					return "\"%s\" must stay a %s." % [k, "list" if t == TYPE_ARRAY else "{...} table"]
				def[k] = json.data
	return def


func _save() -> bool:
	var def: Variant = _read()
	if def is String:
		_note.text = String(def)
		return false
	var err := DevEdits.save(_kind, _id, def, _notes.text)
	if err != "":
		_note.text = err
		return false
	refresh()
	_note.text = "Saved to %s.  %s" % [DevEdits.data_path(_kind, _id).get_file(), _note.text]
	return true


func _save_new() -> void:
	var id := DevEdits.clean_id(_new_id.text)
	if id == "":
		_note.text = "Give the new one a name (letters, digits and _)."
		return
	if DevEdits.has(_kind, id):
		_note.text = "There is already a %s named \"%s\"." % [_kind, id]
		return
	var def: Variant = _read()
	if def is String:
		_note.text = String(def)
		return
	var from := _id if DevEdits.base_list(_kind).has(_id) else String(DevEdits.read(_kind, _id).get("from", ""))
	var err := DevEdits.save(_kind, id, def, _notes.text, from)
	if err != "":
		_note.text = err
		return
	_new_id.text = ""
	refresh(_kind, id)
	_note.text = "Saved as a new %s, \"%s\".  %s" % [_kind, id, _note.text]


func _revert() -> void:
	if not DevEdits.edited(_kind, _id):
		_note.text = "Nothing to revert: this one is not edited."
		return
	var key := "%s:%s" % [_kind, _id]
	if _armed != key:
		_armed = key
		_note.text = "Click Revert again to delete this edit%s." % ("" if DevEdits.base_list(_kind).has(_id) else " (it is a new one, so it goes)")
		return
	DevEdits.revert(_kind, _id)
	_armed = ""
	refresh()
	_note.text = "Reverted. %s" % _note.text
