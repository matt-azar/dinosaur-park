class_name Hud
extends CanvasLayer
## The on-screen interface, built in code and kept out of the way:
##   top-left   park status (money, date and weather, guests, rating), each
##              opening its own panel, plus the next objective;
##   left       a strip of icons for the management windows (Park, Manager,
##              Dinosaurs, Paleontology, ...) with red badges when something
##              needs attention; a window opens beside it, only as tall as
##              what it holds;
##   top-right  game speed;
##   bottom     one row of build categories; a category's items open in a
##              flyout above it only while you are building;
##   right      the inspector, only while something is selected;
##   corners    the compass, measuring, map, camera and walk buttons (the
##              keys are listed in the Esc menu's Controls tab).
## UI scale comes from Settings.ui_scale.

signal menu_requested

var build_tool: BuildTool
var rig: CameraRig

var _root: Control
var _money: Button
var _clock: Label
var _clock_grow := -1   # the day and growth rate the clock's season tooltip was written for
var _guests: Button
var _rating: Button
var _wild: Button            # a nature reserve's count of dinosaurs, in place of money
var _fps: Label
var _speed_buttons: Array[Button] = []
var _dock: Dictionary = {}          # window kind -> IconButton
var _hint: Label
var _hint_panel: PanelContainer
var _food_style: OptionButton
var _flyout: PanelContainer
var _items: HFlowContainer
var _card: PanelContainer           # the hover card over the flyout (BuildIcons, _show_card)
var _card_for: Button
var _cat_buttons: Array[Button] = []
var _item_buttons: Array = []      # [Button, key, label, tooltip] for the open flyout
var _dock_panel: PanelContainer
var _bottom_col: VBoxContainer
var _categories_panel: Control
var _corner_panel: Control
var _walk_box: VBoxContainer
var _walk_reply: Label
var _talk_panel: PanelContainer   # the conversation with a staff character (Player.talk)
var _pack_panel: PanelContainer   # the inventory in a reserve on foot (I, Camp)
var _pack_body: VBoxContainer
var _pack_key := ""
var _talk_body: VBoxContainer
var _talk_rev := -1
var _walk_prompt: Label
var _walk_needs: Label
## The park walk's needs as small bars beside the status text (2026-12-12):
## name -> [box, ProgressBar].
var _walk_meters := {}
var _walk_meter_box: HBoxContainer
var _hurt: ColorRect        # walk mode: a red flash when a dinosaur bites the owner
var _hurt_arc: Control      # walk mode in a park: a red arc on the side the bite came from (a reserve's is SurvivalHud's)
var _crosshair: Label
var _reticle: Control        # the gun's sight, in place of the cross while it is live
var _hip_gap := 0.0          # pixels: the rifle's loose crosshair from the hip, 0 for the gun's reticle
var _survival: SurvivalHud    # on foot in a reserve: vitals, hotbar, compass (see SurvivalHud)
var status_box: Control       # the status bar top left (money, clock, guests): SurvivalHud keeps its compass clear of it
var _scope: Control          # the rifle's scope: dark round a circle of view, with its cross hairs
var _shot_note: Label        # what the last rifle shot did
var _map_panel: PanelContainer
var _map_button: IconButton
var minimap: Minimap
var compass: CompassButton
var ruler: IconButton
var _messages: VBoxContainer
## Messages with buttons (the park manager's advice): right of the dock,
## below the plain messages; hidden while a window or walk mode is up.
## Left edge of the advisers' messages: clear of the dock.
## The advisers' cards sit in the bottom left corner of the screen, all one width.
const ADVICE_LEFT := 12.0
const ADVICE_WIDTH := 372.0
const ADVICE_NARROW := 150.0
const DOCK_RAISE := 80.0
const ADVICE_FACE := 40.0
## How solid an advice card is until the mouse is on it.
const ADVICE_QUIET := 0.95
var _advice: VBoxContainer
var _advice_hint: Label
var _welcome: CanvasLayer   # the welcome to a new park or reserve (show_welcome, `UiKit.modal`)
var _info: PanelContainer
var _info_title: Label
var _name_edit: LineEdit            # renaming the selected dinosaur, in place of the title
var _name_button: Button
var _name_for: Dinosaur
var _info_body: VBoxContainer
var _info_scroll: ScrollContainer
var _window: PanelContainer
var _window_title: Label
var _window_body: VBoxContainer
var _window_scroll: ScrollContainer
var _window_kind := ""
var reserve_tab := 0       # the Reserve window's tab: 0 animals, 1 ecosystem
## What the Ecosystem chart shows (Matt, 2026-12-11): history keys turned on.
var eco_shown := {"herbivores": true, "carnivores": true}
var paleo_tab := 0         # the Paleontology window's tab: 0 species, 1 studies, 2 dig sites, 3 advice
var paleo_pick := ""       # the species picked in its strip
var goals_tab := 0         # the Goals window's tab: 0 park objectives, 1 story
var _hunt_armed := 0      # ticks until which a second click on "Hunt Moby" begins The Chase
var _sell_armed := ""     # the Sell button waiting for its second click (`_sell_button`)
var _sell_armed_until := 0
var _ask_row: HBoxContainer         # "Ask Dave": kept outside the body, which is rebuilt every second
var _ask_edit: LineEdit
var _tool_group := ButtonGroup.new()
var _category_group := ButtonGroup.new()
var _categories: Array = []
var _shown_category := -1
var _syncing := false
var _fast_t := 0.0
var _slow_t := 0.0
var _fps_samples := 0.0
var _fps_time := 0.0
var _fps_advised := false

const FEE_STEP := 5
const FEE_MAX := 1000
const SPEEDS: Array[float] = [0.0, 1.0, 2.0, 4.0]
const GOOD := UiKit.GOOD
const BAD := UiKit.BAD
const WARN := UiKit.WARN
const DIM := UiKit.DIM
const ACCENT := UiKit.ACCENT
const MESSAGE_COLORS := {"info": UiKit.TEXT, "good": GOOD, "warn": WARN, "alert": BAD}
## Seconds an achievement's card stays up.
const TOAST_TIME := 5.0
var _toasts: Array[String] = []
var _toast: PanelContainer = null
var _toast_t := 0.0
const WINDOW_TITLES := {"park": "Park & Tickets", "dinos": "Dinosaurs", "research": "Paleontology", "engineering": "Engineering", "finances": "Finances", "feedback": "Guest Feedback", "goals": "Objectives", "journal": "Journal", "notices": "Notifications", "staff": "Staff", "manager": "Park Manager", "awards": "Achievements", "reserve": "Nature Reserve", "marketing": "Marketing", "office": "Office Computer"}


func _ready() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = make_theme()
	add_child(_root)
	_categories = _make_categories()
	_build_status(_root)
	_build_dock(_root)
	_build_speed(_root)
	_build_bottom(_root)
	_build_corner_tools(_root)
	_build_info(_root)
	_build_window(_root)
	_build_walk(_root)
	_messages = VBoxContainer.new()
	_messages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_messages.position = Vector2(14, 92)
	_messages.add_theme_constant_override("separation", 2)
	_root.add_child(_messages)
	# A burst of notices must never paint over the controls underneath.
	_root.move_child(_messages, 0)
	for panel: Control in [_window, _info]:
		panel.resized.connect(_fit_messages)
		panel.visibility_changed.connect(_fit_messages)
	_advice = VBoxContainer.new()
	_advice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Bottom left: beside the dock, stacked upward from just above the build
	# bar (and its flyout when open; see _place_advice).
	_advice.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_advice.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_advice.alignment = BoxContainer.ALIGNMENT_END
	_advice.offset_left = ADVICE_LEFT
	_advice.offset_bottom = -64
	_advice.add_theme_constant_override("separation", 4)
	_root.add_child(_advice)
	_root.add_child(TitanBar.new())
	# Walking, the mouse steers the view: say how to reach the cards.
	_advice_hint = Label.new()
	_advice_hint.text = "Hold %s to use the mouse" % Keys.short("free_mouse")
	_advice_hint.add_theme_font_size_override("font_size", 13)
	_advice_hint.add_theme_color_override("font_color", Palette.PLATE_PAPER)
	_advice_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_advice_hint.add_theme_constant_override("outline_size", 4)
	_advice_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_advice_hint.visible = false
	_root.add_child(_advice_hint)
	Game.message_posted.connect(_on_message)
	Game.action_message_posted.connect(_on_action_message)
	Achievements.unlocked.connect(_on_achievement)
	Game.manager.show_requested.connect(_show_advice)
	Game.paleo.show_requested.connect(_show_advice)
	Game.selection_changed.connect(func(_o: Object) -> void: _update_info())
	build_tool.tool_changed.connect(_on_tool_changed)
	var measure := MeasureView.new()
	measure.tool = build_tool
	measure.camera = build_tool.camera
	_root.add_child(measure)
	_root.move_child(measure, 0)  # under the panels
	Game.research.unlocked_changed.connect(_refresh_locks)
	Settings.changed.connect(_apply_scale)
	get_viewport().size_changed.connect(_apply_scale)
	_apply_scale()
	_show_category(0)


## Walk mode's overlay: a crosshair, and at the bottom what was last said,
## what E would do, and the player's needs.
func _build_walk(root: Control) -> void:
	_scope = Control.new()
	_scope.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope.visible = false
	_scope.draw.connect(_draw_scope)
	root.add_child(_scope)
	_shot_note = Label.new()
	_shot_note.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_shot_note.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_shot_note.offset_top = 46
	_shot_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shot_note.add_theme_font_size_override("font_size", 16)
	_shot_note.add_theme_color_override("font_color", Palette.PLATE_PAPER)
	_shot_note.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_shot_note.add_theme_constant_override("outline_size", 5)
	_shot_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shot_note.visible = false
	root.add_child(_shot_note)
	_hurt = ColorRect.new()
	_hurt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hurt.color = Color(0.75, 0.05, 0.02, 0.0)
	_hurt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt.visible = false
	root.add_child(_hurt)
	_hurt_arc = Control.new()
	_hurt_arc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hurt_arc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_arc.visible = false
	_hurt_arc.draw.connect(_draw_hurt_arc)
	root.add_child(_hurt_arc)
	_survival = SurvivalHud.new()
	_survival.hud = self
	root.add_child(_survival)
	_crosshair = Label.new()
	_crosshair.text = "+"
	_crosshair.add_theme_font_size_override("font_size", 22)
	_crosshair.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	_crosshair.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_crosshair.add_theme_constant_override("outline_size", 4)
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crosshair.grow_vertical = Control.GROW_DIRECTION_BOTH
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.visible = false
	root.add_child(_crosshair)
	_reticle = Control.new()
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.visible = false
	_reticle.draw.connect(_draw_reticle)
	root.add_child(_reticle)
	_walk_box = VBoxContainer.new()
	_walk_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_walk_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_walk_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_walk_box.offset_bottom = -14
	_walk_box.alignment = BoxContainer.ALIGNMENT_END
	_walk_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_walk_box.visible = false
	root.add_child(_walk_box)
	_talk_panel = PanelContainer.new()
	_talk_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_talk_panel.visible = false
	_walk_box.add_child(_talk_panel)
	var talk_margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		talk_margin.add_theme_constant_override("margin_" + side, 10)
	_talk_panel.add_child(talk_margin)
	_talk_body = VBoxContainer.new()
	_talk_body.add_theme_constant_override("separation", 4)
	talk_margin.add_child(_talk_body)
	for k in 3:
		var p := PanelContainer.new()
		p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_walk_box.add_child(p)
		var holder: Node = p
		if k == 2:
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 14)
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			p.add_child(h)
			holder = h
		var l := _label(holder)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		match k:
			0: _walk_reply = l
			1: _walk_prompt = l
			2:
				_walk_needs = l
				_walk_meter_box = HBoxContainer.new()
				_walk_meter_box.add_theme_constant_override("separation", 12)
				holder.add_child(_walk_meter_box)
				for name: String in ["Health", "Food", "Drink", "Restroom", "Energy"]:
					var m := HBoxContainer.new()
					m.add_theme_constant_override("separation", 5)
					var ml := _label(m, name)
					ml.add_theme_font_size_override("font_size", 13)
					ml.add_theme_color_override("font_color", DIM)
					var bar := UiKit.mini_bar(1.0, 54, Color(0, 0, 0, 0), 8)
					m.add_child(bar)
					_walk_meter_box.add_child(m)
					_walk_meters[name] = [m, bar]
	_walk_needs.add_theme_font_size_override("font_size", 14)
	_pack_panel = PanelContainer.new()
	_pack_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_pack_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_pack_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_pack_panel.offset_right = -24
	_pack_panel.visible = false
	root.add_child(_pack_panel)
	var pm := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		pm.add_theme_constant_override("margin_" + side, 12)
	_pack_panel.add_child(pm)
	_pack_body = VBoxContainer.new()
	_pack_body.add_theme_constant_override("separation", 6)
	_pack_body.custom_minimum_size = Vector2(300, 0)
	pm.add_child(_pack_body)


## The inventory (Matt, 2026-12-11; I in a reserve on foot, see Camp): what he
## carries, eating, what he can build and the store of a hut he stands by.
## Rebuilt only when what it shows changes.
func _fill_pack(pl: Player) -> void:
	var hut := Camp.locker_of(pl)   # the locker in his cabin, when he is inside it
	var store: Dictionary = Camp.store_of(hut) if hut != null else {}
	var rounds := pl.rifle.rounds if pl.rifle != null else 0
	var counted := {}
	for k: String in pl.pack:
		if not k.ends_with("_t"):
			counted[k] = pl.pack[k]
	var stored := {}
	for k: String in store:
		if not k.ends_with("_t"):
			stored[k] = store[k]
	var key := "%s|%s|%s|%s|%s|%d|%s" % [str(counted), pl.build_pick, pl.held, str(stored), pl.hunger > 0.02, int(pl.alive_time / Survival.HOUR), str(pl.life_kills)] \
			+ "|%s|%s|%s|%d|%s" % [pl.torch_on, pl.energy > Survival.SLEEPY, str(Camp.dropped), rounds, pl.thirst > 0.05] \
			+ "|%s|%s|%d|%d" % [pl.bleed > 0.0, pl.sprain > 0.0 and not pl.sprain_bound, int(Ailments.keeps_left(pl.pack, "raw") / Survival.HOUR), int(Ailments.keeps_left(pl.pack, "cooked") / Survival.HOUR)]
	if key == _pack_key:
		return
	_pack_key = key
	_clear(_pack_body)
	var title := _label(_pack_body, "Inventory")
	title.add_theme_font_size_override("font_size", 18)
	var p := pl.pack
	# What he points at is told here, under the slots.
	var about := Label.new()
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size = Vector2(0, 40 * Settings.ui_scale)
	about.add_theme_color_override("font_color", DIM)
	about.text = "Left click uses. Right click moves to or from the locker." if hut != null else "Left click uses or picks."
	var tell := func(slot: InvSlot) -> void:
		slot.hovered.connect(func(on: bool) -> void:
			if is_instance_valid(about):
				about.text = (slot.title + ". " + slot.hint) if on else ("Left click uses. Right click moves to or from the locker." if hut != null else "Left click uses or picks."))
	# In his hands: 1, 2, 3.
	_label(_pack_body, "In your hands").add_theme_color_override("font_color", ACCENT)
	var hands := HBoxContainer.new()
	_pack_body.add_child(hands)
	for i in Player.TOOLS.size():
		var tool: String = Player.TOOLS[i]
		var slot := InvSlot.new(tool)
		slot.key = Keys.short("slot_%d" % (i + 1)) if tool != "build" else ""   # building has no number key
		slot.selected = pl.held == tool
		match tool:
			"rifle":
				slot.sub = "%d/%d" % [rounds, Rifle.MAG]
				slot.title = "Rifle"
				slot.hint = "Right mouse sights in, left fires, %s reloads." % Keys.short("reload")
			"axe":
				slot.title = "Axe"
				slot.hint = "Fells trees for wood and takes down fences."
			"build":
				slot.title = "Build: " + String(Camp.NAMES[pl.build_pick])
				slot.hint = "Right mouse builds it."
		slot.used.connect(func(_right: bool) -> void:
			pl.set_held(tool)
			pl.pack_open = false)
		tell.call(slot)
		hands.add_child(slot)
	# The pack: stacks of wood and meat, and the canteen.
	_label(_pack_body, "Pack").add_theme_color_override("font_color", ACCENT)
	var grid := GridContainer.new()
	grid.columns = 4
	_pack_body.add_child(grid)
	var stacks: Array = []
	for kind: String in ["wood", "cooked", "raw"]:
		var n := int(p[kind])
		var per: int = PACK_STACK[kind]
		while n > 0:
			stacks.append([kind, mini(n, per)])
			n -= per
	stacks.append(["water", int(p.get("water", 0))])
	stacks.append(["bandage", int(p.get("bandage", 0))])
	if int(p.get("fiber", 0)) > 0:
		stacks.append(["fiber", int(p.get("fiber", 0))])
	if int(p.get("spear", 0)) > 0:
		stacks.append(["spear", 1])
	for i in PACK_SLOTS:
		var slot := InvSlot.new()
		if i < stacks.size():
			var kind: String = stacks[i][0]
			var n: int = stacks[i][1]
			slot.kind = kind
			slot.count = n
			match kind:
				"wood":
					slot.title = "Wood (%d of %d carried)" % [int(p["wood"]), Camp.WOOD_MOST]
					slot.hint = "For fences, fires, cabins and lookouts."
				"bandage":
					slot.key = Keys.short("bandage")
					slot.title = "Bandages"
					slot.hint = "Click to use one (%s). Stops bleeding, or binds a sprained leg. Two fiber make one." % Keys.short("bandage")
					slot.enabled = n > 0 and (pl.bleed > 0.0 or (pl.sprain > 0.0 and not pl.sprain_bound))
					slot.used.connect(func(right: bool) -> void:
						if not right:
							Ailments.bandage(pl))
				"fiber":
					slot.title = "Fiber (%d of %d carried)" % [n, Ailments.FIBER_MOST]
					slot.hint = "Bark and vine from felled trees. For bandages, a spear and snares."
				"spear":
					slot.title = "Spear"
					slot.hint = "Click to take it in hand. Left mouse thrusts, right mouse throws. Quiet."
					slot.used.connect(func(right: bool) -> void:
						if not right:
							pl.set_held("spear")
							pl.pack_open = false)
				"cooked":
					slot.title = "Cooked meat (spoils in %s)" % Survival.span(Ailments.keeps_left(p, "cooked"))
					slot.hint = "Click to eat (%s). Takes off a good share of hunger." % Keys.short("eat")
					slot.enabled = pl.hunger > 0.02
					slot.used.connect(func(right: bool) -> void:
						if right and hut != null:
							Camp.move_kind(pl, hut, "cooked", true, n)
						elif not right:
							Camp.eat(pl))
				"raw":
					slot.title = "Raw meat (spoils in %s)" % Survival.span(Ailments.keeps_left(p, "raw"))
					slot.hint = "Cook it at a fire. Click to eat it raw: feeds less and may make you sick."
					slot.used.connect(func(right: bool) -> void:
						if right and hut != null:
							Camp.move_kind(pl, hut, "raw", true, n)
						elif not right:
							Camp.eat(pl, true))
				"water":
					slot.sub = "%d/%d" % [n, Survival.CANTEEN]
					slot.count = n
					slot.key = Keys.short("sip")
					slot.title = "Canteen"
					slot.hint = "Click to drink (%s). Fill it at a lake or a pond with %s." % [Keys.short("sip"), Keys.short("use")]
					slot.enabled = n > 0
					slot.used.connect(func(right: bool) -> void:
						if not right:
							Survival.sip(pl))
			if kind == "wood":
				slot.used.connect(func(right: bool) -> void:
					if right and hut != null:
						Camp.move_kind(pl, hut, "wood", true, n))
			tell.call(slot)
		grid.add_child(slot)
	# What he can build.
	_label(_pack_body, "Build").add_theme_color_override("font_color", ACCENT)
	var builds := HBoxContainer.new()
	_pack_body.add_child(builds)
	for what: String in Camp.BUILDS:
		var slot := InvSlot.new(what)
		slot.sub = "%d" % int(Camp.COST[what])
		slot.selected = pl.build_pick == what and pl.held == "build"
		slot.enabled = int(p["wood"]) >= int(Camp.COST[what]) and int(p.get("fiber", 0)) >= int(Camp.FIBER.get(what, 0))
		slot.title = "%s, %s" % [Camp.NAMES[what], Camp.cost_text(what)]
		slot.hint = BUILD_HINTS[what]
		slot.used.connect(func(_right: bool) -> void:
			pl.build_pick = what
			pl.set_held("build")
			pl.pack_open = false)
		tell.call(slot)
		builds.add_child(slot)
	# What he can make by hand.
	_label(_pack_body, "Make").add_theme_color_override("font_color", ACCENT)
	var makes := HBoxContainer.new()
	_pack_body.add_child(makes)
	for what: String in Ailments.RECIPES:
		var slot := InvSlot.new(what)
		slot.enabled = Ailments.can_make(pl, what)
		slot.title = "Make %s: %s" % [Ailments.MADE_NAMES[what], Ailments.needs_text(what)]
		slot.hint = "A felled tree gives fiber." if what == "bandage" else "A quiet weapon. Left mouse thrusts, right mouse throws. You carry one."
		slot.used.connect(func(right: bool) -> void:
			if not right:
				Ailments.make(pl, what))
		tell.call(slot)
		makes.add_child(slot)
	if hut != null:
		_label(_pack_body, "Locker").add_theme_color_override("font_color", ACCENT)
		var shelf := HBoxContainer.new()
		_pack_body.add_child(shelf)
		for kind: String in ["wood", "cooked", "raw"]:
			var slot := InvSlot.new(kind if int(store[kind]) > 0 else "", int(store[kind]))
			slot.title = "%s in the locker" % {"wood": "Wood", "cooked": "Cooked meat", "raw": "Raw meat"}[kind]
			slot.hint = "Click to take a stack." if kind == "wood" else "Click to take a stack. Spoils in %s." % Survival.span(Ailments.keeps_left(store, kind))
			slot.used.connect(func(_right: bool) -> void:
				Camp.move_kind(pl, hut, kind, false, int(PACK_STACK[kind])))
			tell.call(slot)
			shelf.add_child(slot)
		var hrow := VBoxContainer.new()
		shelf.add_child(hrow)
		_button(hrow, "Store all", func() -> void: Camp.move_store(pl, hut, true))
		_button(hrow, "Take all", func() -> void: Camp.move_store(pl, hut, false))
	_pack_body.add_child(about)
	var rest := HBoxContainer.new()
	_pack_body.add_child(rest)
	var sl := _button(rest, "Sleep here (%s)" % Keys.short("sleep"), func() -> void:
		pl.pack_open = false
		pl.sleep_rough(), "Lie down and sleep where you are. Carnivores can find you. A cabin is safe.")
	sl.disabled = pl.energy > Survival.SLEEPY
	_button(rest, ("Torch off (%s)" if pl.torch_on else "Torch on (%s)") % Keys.short("torch"), func() -> void: pl.toggle_torch(), "Lights the way at night. Animals see you from much further off with it on.")
	if not Camp.dropped.is_empty():
		var lost := _label(_pack_body, "Your dropped pack: %d wood, %d raw, %d cooked. The compass shows where." % [Camp.dropped["wood"], Camp.dropped["raw"], Camp.dropped["cooked"]])
		lost.add_theme_color_override("font_color", DIM)
		lost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(_pack_body, "Survival record").add_theme_color_override("font_color", ACCENT)
	_label(_pack_body, "This life: %s on foot, kills: %s" % [Survival.span(pl.alive_time), Survival.kills_text(pl.life_kills)]).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var best := _label(_pack_body, "Best: %s on foot, %d kills in one life. Longest shot %s. Deaths %d." % [Survival.span(maxf(pl.best_alive, pl.alive_time)),
		maxi(pl.most_kills, Survival.kill_count(pl.life_kills)), Units.dist(pl.longest_shot), pl.deaths])
	best.add_theme_color_override("font_color", DIM)
	best.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(_pack_body, "Close (%s)" % Keys.short("inventory"), func() -> void: pl.pack_open = false)


## The inventory's slots: how many a pack has and how much one holds.
const PACK_SLOTS := 12
const PACK_STACK := {"wood": 10, "cooked": 5, "raw": 5}
const BUILD_HINTS := {
	"fence": "One section on the edge of the ground you stand on, on the side you face.",
	"gate": "A gate on the edge you face, or in place of a fence section there. You walk through it. Animals do not.",
	"fire": "A fire in front of you. It burns two minutes a piece of wood, cooks meat, and keeps carnivores off you.",
	"hut": "A cabin in front of you. Sleep safe on its cot and keep things in its locker.",
	"snare": "A snare in front of you. It catches small game while you are away: two portions of raw meat. Sooner among trees.",
	"tower": "A lookout tower in front of you, 9 m to the deck. Nothing can reach you up there, and you can shoot from the rail.",
}


func set_walking(on: bool) -> void:
	var started := on and not _walk_box.visible
	_dock_panel.visible = not on
	_bottom_col.visible = not on
	_crosshair.visible = on and rig.mode == "first"
	if not on:
		_reticle.visible = false
		_hurt.visible = false
		_hurt_arc.visible = false
		_scope.visible = false
		_shot_note.visible = false
	_walk_box.visible = on
	if started and Game.player.animal == null:
		if Game.reserve:
			Game.post("On foot with a rifle. Carnivores hunt you, in the water too, and herds run if they see or smell you: the compass shows where your scent drifts. You need food, water and sleep. %s opens your inventory. Esc, then Controls, lists every key." % Keys.short("inventory"))
			return
		Game.post("Walking. %s talks to people and uses what is in front, %s beside a vehicle drives it, %s goes back to the park view. Carnivores hunt you on foot and in the water. Esc, then Controls, lists every key." % [Keys.short("use"), Keys.short("drive"), Keys.short("walk_mode")])


## The rifle's scope: the world through a round window, black beyond it,
## fine cross hairs thickening toward the edge, and a dot at each 2 milliradians
## below the middle for holding over at long range.
func _draw_scope() -> void:
	var size := _scope.size
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.46
	var far := size.length()
	_scope.draw_arc(c, r + far * 0.5, 0.0, TAU, 96, Color.BLACK, far, false)
	_scope.draw_arc(c, r, 0.0, TAU, 96, Color(0, 0, 0, 0.9), 6.0, true)
	var ink := Color(0.02, 0.02, 0.02, 0.95)
	var fine := maxf(1.0, Settings.ui_scale)
	for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		_scope.draw_line(c + d * r * 0.12, c + d * r * 0.62, ink, fine, true)
		_scope.draw_line(c + d * r * 0.62, c + d * r, ink, fine * 4.0, true)
	_scope.draw_line(c - Vector2(r * 0.12, 0), c + Vector2(r * 0.12, 0), ink, fine, true)
	_scope.draw_line(c - Vector2(0, r * 0.12), c + Vector2(0, r * 0.12), ink, fine, true)
	# Holdover dots: 2 mrad apart at the scope's power.
	var pl := Game.player
	if pl != null and pl.rifle != null and rig != null:
		var per_rad := size.y * 0.5 / tan(deg_to_rad(rig.camera.fov) * 0.5)
		for k in range(1, 6):
			var y := c.y + per_rad * 0.002 * k
			if y < c.y + r * 0.6:
				_scope.draw_circle(Vector2(c.x, y), fine * 1.6, ink)


## The gun's sight: a ring, four ticks and a dot, dark under red. With the
## rifle from the hip (Matt, 2026-12-12) it is a loose one instead: four ticks
## round a gap as wide as the shot may go off (`Rifle.spread_now`) and a small dot.
func _draw_reticle() -> void:
	var s: float = Settings.ui_scale
	if _hip_gap > 0.0:
		# Matt's reference (2026-12-12): thin black ticks top, bottom, left and
		# right round a gap, and a small square dot, a faint light edge under
		# them so they read on dark ground.
		var tick := 9.0 * s
		var w := maxf(1.0, roundf(2.0 * s))
		for layer in 2:
			var col := Color(1, 1, 1, 0.28) if layer == 0 else Color(0.02, 0.02, 0.02, 0.95)
			var pad := 1.0 if layer == 0 else 0.0
			for k in 4:
				var d := Vector2.RIGHT.rotated(k * PI * 0.5)
				var n := Vector2(-d.y, d.x)
				var a := d * (_hip_gap - pad) - n * (w * 0.5 + pad)
				var b := d * (_hip_gap + tick + pad) + n * (w * 0.5 + pad)
				_reticle.draw_rect(Rect2(a.min(b), (b - a).abs()), col)
			var dot := w + pad * 2.0
			_reticle.draw_rect(Rect2(Vector2(-dot * 0.5, -dot * 0.5), Vector2(dot, dot)), col)
		return
	for layer in 2:
		var col := Color(0, 0, 0, 0.55) if layer == 0 else Color(1.0, 0.32, 0.22, 0.95)
		var w := (4.0 if layer == 0 else 2.0) * s
		_reticle.draw_arc(Vector2.ZERO, 15.0 * s, 0.0, TAU, 40, col, w, true)
		for k in 4:
			var d := Vector2.RIGHT.rotated(k * PI * 0.5)
			_reticle.draw_line(d * 9.0 * s, d * 24.0 * s, col, w, true)
		_reticle.draw_circle(Vector2.ZERO, (2.6 if layer == 0 else 1.6) * s, col)
	# The gun's hit marker (the rifle's, `HitMarker`), round the ring.
	var pl := Game.player
	var heli: Helicopter = pl.heli if pl != null and is_instance_valid(pl.heli) else null
	if heli != null:
		heli.mark.draw(_reticle, Vector2.ZERO, Vector2(27.0, 30.0), Vector2(38.0, 46.0), s)


## Which side the last bite came from (the survival HUD's arc, in a park too:
## Matt, 2026-12-12, "incorporate them wherever practical").
func _draw_hurt_arc() -> void:
	if rig != null:
		HitMarker.bite_arc(_hurt_arc, Game.player, rig.camera)


func _update_walk() -> void:
	if not _walk_box.visible or Game.player == null:
		return
	var pl := Game.player
	if pl.animal != null:
		_walk_prompt.text = pl.animal.prompt()
		_walk_prompt.get_parent().visible = true
		_walk_reply.get_parent().visible = false
		_walk_needs.get_parent().visible = false
		return
	# Bitten: a red flash, and a faint red edge while badly hurt.
	var red := maxf(pl.hurt_flash * 0.45, (0.5 - pl.health) * 0.3)
	_hurt.visible = red > 0.01
	_hurt.color.a = red
	_hurt_arc.visible = pl.hurt_dir_t > 0.0 and pl.hurt_from != Vector3.INF and not SurvivalHud.shown()
	if _hurt_arc.visible:
		_hurt_arc.queue_redraw()
	_crosshair.visible = (rig.mode == "first" or (pl.armed() and pl.held == "rifle")) and pl.busy != "sleep" and not rig.cursor_free()
	# While the helicopter's gun is live a reticle takes the cross's place (Matt, 2026-12-09).
	# The same reticle while the rifle is in his hands (Matt, 2026-12-12), but
	# not at his eye: the scope's cross hairs or the iron sights are the sight then.
	var armed := (pl.busy == "fly" and is_instance_valid(pl.heli) and pl.heli.gun_on) \
			or (pl.armed() and pl.held == "rifle" and not pl.rifle.at_eye())
	if pl.armed() and pl.held == "rifle" and pl.rifle.at_eye() and Rifle.iron():
		_crosshair.visible = false
	_reticle.visible = _crosshair.visible and armed
	if armed:
		_crosshair.visible = false
	# From the hip: the loose crosshair, as wide on the screen as the shot may go off.
	var hip := _reticle.visible and pl.busy != "fly" and pl.rifle != null and pl.held == "rifle"
	var want := 0.0
	if hip:
		var half := deg_to_rad(rig.camera.fov) * 0.5
		want = maxf(6.0 * Settings.ui_scale, tan(pl.rifle.spread_now()) / tan(half) * _reticle.get_viewport_rect().size.y * 0.5)
	_hip_gap = (want if _hip_gap <= 0.0 or want <= 0.0 else lerpf(_hip_gap, want, minf(1.0, get_process_delta_time() * 12.0)))
	if _reticle.visible:
		_reticle.queue_redraw()
	# The rifle: the scope over the view, and what the last shot did.
	var scoped := pl.rifle != null and pl.rifle.scoped() and pl.armed()
	if _scope.visible != scoped:
		_scope.visible = scoped
	if scoped:
		_crosshair.visible = false
		_scope.queue_redraw()
	if pl.rifle != null:
		_shot_note.visible = pl.rifle.last_t > 0.0
		_shot_note.text = pl.rifle.last
	_pack_panel.visible = pl.pack_open and pl.rifle != null
	if _pack_panel.visible:
		_fill_pack(pl)
	else:
		_pack_key = ""
	var talking := not pl.talk.is_empty()
	_talk_panel.visible = talking
	if talking and _talk_rev != pl.talk_rev:
		_talk_rev = pl.talk_rev
		_fill_talk(pl)
	_walk_reply.text = Keys.relabel(pl.reply, Keys.context())
	_walk_reply.get_parent().visible = pl.reply_t > 0.0 and pl.reply != "" and not talking
	var t := pl.target()
	_walk_prompt.text = String(t.get("prompt", ""))
	if _walk_prompt.text == "" and pl.rifle != null and pl.busy == "" and Game.has(&"kit"):
		match pl.held:
			"rifle":
				var reload := Keys.short("reload")
				_walk_prompt.text = ("Right mouse: aim     Left mouse: fire     %s: reload" % reload if Rifle.iron() else "Right mouse: scope     Left mouse: fire     %s: reload" % reload) if not pl.rifle.sighting else ("Hold %s: steady" % Keys.short("breath") if Rifle.iron() else "Wheel: zoom     Hold %s: steady" % Keys.short("breath"))
			"axe":
				var aim := Camp.chop_target(pl)
				_walk_prompt.text = ("Left mouse: chop the tree" if aim.has("tree") else ("Left mouse: chop the fence down (wood back)" if aim.has("fence") else "Left mouse: take it down (half the wood back)" if aim.has("building") else "Axe: face a tree"))
			"build":
				var why := Camp.build_problem(pl, pl.build_pick)
				_walk_prompt.text = (("Right mouse: build a %s (%d wood)" % [String(Camp.NAMES[pl.build_pick]).to_lower(), Camp.COST[pl.build_pick]]) if why == "" else why) + "     Wheel: back to your tools     %s: pick another" % Keys.short("inventory")
		if pl.energy <= Survival.SLEEPY:
			_walk_prompt.text += "     %s: sleep" % Keys.short("sleep")
	elif pl.busy == "camp":
		_walk_prompt.text = "Asleep.     %s or a move key: get up" % Keys.short("prone")
	if talking:
		_walk_prompt.text = "1 to %d: ask     %s: goodbye     Hold %s to click" % [pl.talk_choices().size() + 1, Keys.short("use"), Keys.short("free_mouse")]
	else:
		_walk_prompt.text = Keys.relabel(_walk_prompt.text, Keys.context())
	_walk_prompt.get_parent().visible = _walk_prompt.text != ""
	var busy := {"sit": "Sitting", "ride": "Riding", "bus_wait": "Waiting for the bus", "view": "Taking in the view", "deck": ("On the viewing deck" if not pl.on_way() else ("In the tunnel" if pl.enclosed() else "On the stairs")), "sleep": "Asleep", "fly": "Flying the helicopter", "drive": "Driving", "inside": "Indoors"}
	var wild := SurvivalHud.shown()
	_walk_box.offset_bottom = -_survival.hotbar_top - 8.0 if wild else -14.0
	_walk_needs.get_parent().visible = not wild
	if wild:
		return
	_walk_meter_box.visible = false
	_walk_needs.visible = true
	if Game.has(&"survival") and (pl.busy in ["", "camp"] or pl.on_lookout()):
		_walk_needs.text = "Health %d%%   Hunger %d%%   Thirst %d%%   Rest %d%%   |   %s   |   %s   |   Wood %d   Meat %d" % [
			roundi(pl.health * 100), roundi(pl.hunger * 100), roundi(pl.thirst * 100), roundi(pl.energy * 100),
			("Asleep in the cabin" if pl.hut != null else "Asleep") if pl.busy == "camp" else "On the lookout" if pl.on_lookout() else ("Swimming" if pl.swimming else (["Running" if pl.running() else "Standing", "Crouching", "Lying down"][pl.stance])),
			("Rifle: " + pl.rifle.status()) if pl.held == "rifle" and pl.rifle != null else Player.TOOL_NAMES[pl.held],
			pl.pack["wood"], Camp.meat(pl.pack)]
		if pl.rifle != null and pl.rifle.sighting:
			_walk_needs.text += ("   |   Iron sights" if Rifle.iron() else "   |   Scope %dx" % roundi(pl.rifle.power))
		return
	if Game.has(&"survival") and pl.busy == "drive":
		# The old truck in a reserve: his survival needs, no restroom.
		_walk_needs.text = "Driving   |   Health %d%%   Hunger %d%%   Thirst %d%%   Rest %d%%" % [
			roundi(pl.health * 100), roundi(pl.hunger * 100), roundi(pl.thirst * 100), roundi(pl.energy * 100)]
		return
	# The park: what he is doing in words, his needs as bars (full is good).
	var doing: Array[String] = []
	if pl.busy in ["", "inside", "deck"]:
		doing.append("Swimming" if pl.swimming else ("Running (%s walks)" % Keys.short("run") if pl.running() else "Walking (%s runs)" % Keys.short("run")))
	if busy.has(pl.busy):
		doing.append(String(busy[pl.busy]))
	_walk_needs.text = "   |   ".join(doing)
	_walk_needs.visible = not doing.is_empty()
	_walk_meter_box.visible = true
	_set_walk_meter("Health", pl.health, pl.health < 0.995)
	_set_walk_meter("Food", 1.0 - pl.hunger)
	_set_walk_meter("Drink", 1.0 - pl.thirst)
	_set_walk_meter("Restroom", 1.0 - pl.bladder)
	_set_walk_meter("Energy", pl.energy)


func _set_walk_meter(name: String, v: float, shown := true) -> void:
	var m: Array = _walk_meters[name]
	(m[0] as Control).visible = shown
	var bar := m[1] as ProgressBar
	bar.value = clampf(v, 0.0, 1.0)
	(bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = UiKit.need_color(v)
	(m[0] as Control).tooltip_text = "%s %d%%" % [name, roundi(v * 100.0)]


## The conversation panel: who speaks, what they just said, and what the
## owner may ask next (number keys, or a click with Alt held).
func _fill_talk(pl: Player) -> void:
	_clear(_talk_body)
	var id := String(pl.talk["id"])
	var head := HBoxContainer.new()
	_talk_body.add_child(head)
	var who := _label(head, String(pl.talk["name"]))
	who.add_theme_color_override("font_color", ACCENT)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var got := StaffStory.progress(id)
	var how := _label(head, "Story told" if StaffStory.complete(id) else "Story %d of %d" % [got.x, got.y])
	how.add_theme_color_override("font_color", DIM)
	how.add_theme_font_size_override("font_size", 13)
	var said := _text(_talk_body, "\"%s\"" % String(pl.talk["text"]))
	said.custom_minimum_size = Vector2(560, 0)
	if StaffStory.is_greeting(id, String(pl.talk["node"])) and String(pl.talk["fact"]) != "":
		var fact := _text(_talk_body, String(pl.talk["fact"]), DIM)
		fact.custom_minimum_size = Vector2(560, 0)
		fact.add_theme_font_size_override("font_size", 14)
	var list := pl.talk_choices()
	for i in list.size() + 1:
		var bye := i == list.size()
		var heard := not bye and bool(list[i]["heard"])
		var b := _button(_talk_body, "%d.  %s" % [i + 1, "Goodbye" if bye else String(list[i]["ask"])], pl.choose.bind(i))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.flat = true
		if heard or bye:
			b.add_theme_color_override("font_color", DIM)
		if heard:
			b.tooltip_text = "Asked before"


## Scales the whole interface; the root is sized so anchors still fill the screen.
func _apply_scale() -> void:
	var s := Settings.ui_scale
	scale = Vector2(s, s)
	_root.position = Vector2.ZERO
	_root.size = Vector2(get_viewport().get_visible_rect().size) / s
	_dock_labels()
	# Leave the status strip clear even at Larger on a short screen. Sized
	# afresh: a panel grows to fit by itself but never shrinks back.
	var dock_h := _dock_panel.get_combined_minimum_size().y
	_dock_panel.position = Vector2(10.0, maxf(64.0, (_root.size.y - dock_h) * 0.5 - DOCK_RAISE))
	_dock_panel.reset_size()
	_fit_messages()
	# Shift the build row only as far as the corner tools require.
	var width := _root.size.x
	var room := width - _corner_panel.get_combined_minimum_size().x - 18.0
	var half := _categories_panel.get_combined_minimum_size().x * 0.5
	var center := minf(width * 0.5, maxf(room - half, half + 10.0))
	var anchor := center / maxf(width, 1.0)
	_bottom_col.set_anchor(SIDE_LEFT, anchor, true)
	_bottom_col.set_anchor(SIDE_RIGHT, anchor, true)
	_fit_hint()
	if _window.visible:
		_fit_window()
	if _info.visible:
		_fit_info()
	if _items != null:
		_fit_flyout()


## How much of the world shows through a panel (Matt, 2026-12-15: the panes
## felt too intrusive). The style guide allows slightly see-through paper,
## never dark glass. Tooltips and drop-down lists stay solid.
const PANE_ALPHA := 0.92


## Two fine rules on the sheet itself, independent of the viewport scale, with
## rounded corners (Matt, 2026-12-15).
class Plate extends StyleBox:
	const RADIUS := 8
	var _rule := StyleBoxFlat.new()    # the ochre rule, no fill
	var _sheet := StyleBoxFlat.new()   # the sand hairline and the paper inside it

	func _init(see_through := 1.0) -> void:
		set_content_margin_all(8)
		for box: StyleBoxFlat in [_rule, _sheet]:
			box.set_border_width_all(1)
			box.corner_detail = 6
			box.anti_aliasing = true
		_rule.draw_center = false
		_rule.border_color = Palette.OCHRE_LIGHT
		_rule.set_corner_radius_all(RADIUS)
		_sheet.border_color = Palette.SAND
		_sheet.bg_color = Color(Palette.PLATE_PAPER, see_through)
		_sheet.set_corner_radius_all(RADIUS - 1)

	func _draw(canvas: RID, rect: Rect2) -> void:
		_rule.draw(canvas, rect)
		_sheet.draw(canvas, rect.grow(-1))


static func _box(bg: Color, edge: Color, x: int, y: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(3)
	box.corner_detail = 2
	box.content_margin_left = x
	box.content_margin_right = x
	box.content_margin_top = y
	box.content_margin_bottom = y
	return box


static func make_theme() -> Theme:
	var theme := Theme.new()
	var body := FontVariation.new()
	# Autoloads parse Hud before the first import has made the fonts available.
	body.base_font = load("res://assets/fonts/sourcesans3/SourceSans3.ttf")
	# The variable face defaults to ExtraLight. Its lining figures are tabular.
	body.variation_opentype = {0x77676874: 500} # wght
	theme.default_font = body
	theme.default_font_size = 15
	var title := FontVariation.new()
	title.base_font = load("res://assets/fonts/fraunces/Fraunces-Italic.ttf")
	title.variation_opentype = {0x77676874: 600, 0x6f70737a: 22} # wght, opsz
	theme.set_type_variation("PlateTitle", "Label")
	theme.set_font("font", "PlateTitle", title)
	theme.set_color("font_color", "PlateTitle", ACCENT)
	theme.set_color("font_color", "Label", UiKit.TEXT)
	theme.set_stylebox("panel", "PanelContainer", Plate.new(PANE_ALPHA))
	var plate := Plate.new()
	for kind: String in ["TooltipPanel", "PopupMenu"]:
		theme.set_stylebox("panel", kind, plate)
	theme.set_color("font_color", "TooltipLabel", UiKit.TEXT)
	theme.set_font_size("font_size", "TooltipLabel", 14)

	var outline := _box(Palette.PLATE_PAPER, ACCENT, 9, 4)
	var hover := _box(Palette.ROAD_PAINT, ACCENT, 9, 4)
	var solid := _box(ACCENT, ACCENT, 9, 4)
	var muted := _box(Palette.CREAM_PLASTER, Palette.KHAKI, 9, 4)
	var focus := _box(Color.TRANSPARENT, Palette.OCHRE_LIGHT, 0, 0)
	theme.set_type_variation("PlateAction", "Button")
	for kind: String in ["Button", "OptionButton", "PlateAction"]:
		var primary := kind == "PlateAction"
		theme.set_stylebox("normal", kind, solid if primary else outline)
		theme.set_stylebox("hover", kind, _box(GOOD, Palette.OCHRE_LIGHT, 9, 4) if primary else hover)
		theme.set_stylebox("pressed", kind, solid)
		theme.set_stylebox("hover_pressed", kind, solid)
		theme.set_stylebox("disabled", kind, muted)
		theme.set_stylebox("focus", kind, focus)
		for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
			theme.set_color(state, kind, Palette.PLATE_PAPER if primary else ACCENT)
		theme.set_color("font_pressed_color", kind, Palette.PLATE_PAPER)
		theme.set_color("font_hover_pressed_color", kind, Palette.PLATE_PAPER)
		theme.set_color("font_disabled_color", kind, DIM)
	# Leave room for an icon and the full dock label beside an open window.
	theme.set_type_variation("PlateIcon", "Button")
	theme.set_constant("h_separation", "PlateIcon", 4)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var box := theme.get_stylebox(state, "Button").duplicate() as StyleBoxFlat
		box.content_margin_left = 3
		box.content_margin_right = 3
		theme.set_stylebox(state, "PlateIcon", box)
	theme.set_color("icon_normal_color", "PlateIcon", Palette.INK)
	theme.set_color("icon_hover_color", "PlateIcon", Palette.INK)
	theme.set_color("icon_pressed_color", "PlateIcon", Palette.PLATE_PAPER)
	theme.set_color("icon_hover_pressed_color", "PlateIcon", Palette.PLATE_PAPER)
	theme.set_color("icon_disabled_color", "PlateIcon", DIM)
	theme.set_constant("modulate_arrow", "OptionButton", 1)
	theme.set_color("font_color", "PopupMenu", UiKit.TEXT)
	theme.set_color("font_hover_color", "PopupMenu", Palette.PLATE_PAPER)
	theme.set_color("font_disabled_color", "PopupMenu", DIM)
	theme.set_stylebox("hover", "PopupMenu", solid)
	theme.set_stylebox("normal", "LineEdit", _box(Palette.CLOUD_LIT, ACCENT, 7, 4))
	theme.set_stylebox("read_only", "LineEdit", muted)
	theme.set_stylebox("focus", "LineEdit", focus)
	theme.set_color("font_color", "LineEdit", UiKit.TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", DIM)
	theme.set_color("font_uneditable_color", "LineEdit", DIM)
	theme.set_color("caret_color", "LineEdit", ACCENT)
	theme.set_color("selection_color", "LineEdit", Palette.SAND)
	theme.set_color("font_selected_color", "LineEdit", UiKit.TEXT)

	theme.set_stylebox("panel", "TabContainer", _box(Palette.PLATE_PAPER, Palette.SAND, 10, 10))
	theme.set_stylebox("tab_selected", "TabContainer", solid)
	theme.set_stylebox("tab_unselected", "TabContainer", muted)
	theme.set_stylebox("tab_hovered", "TabContainer", hover)
	theme.set_color("font_selected_color", "TabContainer", Palette.PLATE_PAPER)
	theme.set_color("font_unselected_color", "TabContainer", ACCENT)
	theme.set_color("font_hovered_color", "TabContainer", UiKit.TEXT)
	theme.set_stylebox("scroll", "VScrollBar", _box(Palette.SAND, Palette.SAND, 6, 2))
	theme.set_stylebox("grabber", "VScrollBar", _box(Palette.JADE, ACCENT, 5, 5))
	for state: String in ["grabber_highlight", "grabber_pressed"]:
		theme.set_stylebox(state, "VScrollBar", _box(ACCENT, ACCENT, 5, 5))
	return theme


## A rounded panel holding one row of controls.
func _bar_panel(parent: Control, sep := 10) -> HBoxContainer:
	var p := PanelContainer.new()
	parent.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", sep)
	p.add_child(row)
	return row


# --- Status (top left) -------------------------------------------------------

func _build_status(root: Control) -> void:
	var col := VBoxContainer.new()
	status_box = col
	col.position = Vector2(10, 10)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 6)
	root.add_child(col)
	var row := _bar_panel(col, 4)
	(row.get_parent() as Control).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var menu_b := IconButton.new("menu", "Menu: save, load, settings, controls, quit (Esc).\n%s quick-saves, %s quick-loads." % [Keys.short("quick_save"), Keys.short("quick_load")])
	menu_b.pressed.connect(func() -> void: menu_requested.emit())
	row.add_child(menu_b)
	_money = _button(row, "", func() -> void: _toggle_window("finances"), "Money. Click for finances: where it comes from and goes.")
	_money.add_theme_font_size_override("font_size", 17)
	_clock = _label(row)
	_clock.custom_minimum_size = Vector2(170, 0)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock.mouse_filter = Control.MOUSE_FILTER_STOP
	_guests = _button(row, "", func() -> void: _toggle_window("park"), "")
	_guests.mouse_entered.connect(_refresh_guests_tip)
	_rating = _button(row, "", func() -> void: _toggle_window("feedback"), "Park rating. Click to see why guests rate the park the way they do.")
	if Game.reserve:
		# No money, guests or rating in a reserve: the animals are the count.
		_money.visible = false
		_guests.visible = false
		_rating.visible = false
		_wild = _button(row, "", func() -> void: _toggle_window("reserve"), "The animals on the island. Click for each species, births and deaths.")


# --- Management dock (left) -------------------------------------------------

const DOCK_BUTTON := 32.0   # each icon of the dock, pixels square
const DOCK_WIDE := 124.0    # a dock button with its name beside the icon
var _dock_toggle: IconButton   # at the dock's foot: names shown or icons only

func _build_dock(root: Control) -> void:
	var p := PanelContainer.new()
	_dock_panel = p
	# Placed and sized by _apply_scale: a little above the middle of the left
	# edge (the bottom left corner is the advisers'), as wide as its buttons.
	p.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	p.add_child(col)
	# At the top, a plain arrow rather than a button like the windows' (Matt,
	# 2026-12-15): widens the strip to show the names, and back.
	_dock_toggle = IconButton.new("expand")
	_dock_toggle.flat = true
	_dock_toggle.add_theme_color_override("icon_normal_color", DIM)
	_dock_toggle.add_theme_color_override("icon_hover_color", ACCENT)
	_dock_toggle.add_theme_color_override("icon_pressed_color", ACCENT)
	_dock_toggle.add_theme_color_override("icon_hover_pressed_color", ACCENT)
	_dock_toggle.pressed.connect(func() -> void: Settings.set_value("dock_labels", not Settings.dock_labels))
	col.add_child(_dock_toggle)
	var entries := [
		["park", "Park", "Ticket price, guest numbers and what brings guests in."],
		["manager", "Manager", "Dave, your park manager and chief adviser: his advice, and a box to ask him anything (%s). A badge counts new important advice." % Keys.short("advice")],
		["dinos", "Dinosaurs", "Hatch eggs, release or sell hatchlings, see how every dinosaur is doing, and spay or sell it. A badge counts hatchlings ready to release and animals that need help."],
		["research", "Paleontology", "Your head paleontologist's advice, her studies and surveys, the dig sites and how far each species' genome has come. A badge counts new important advice."],
		["engineering", "Engineering", "Park development: the projects that unlock more buildings and tools."],
		["finances", "Finances", "Income and costs, today and yesterday."],
		["marketing", "Marketing", "The park's reputation and what the papers say, campaigns aimed at families, thrill-seekers, seniors or the wealthy, launches, billboards and the souvenir mascot."],
		["staff", "Staff", "How many of each kind of staff you employ, and their wages."],
		["feedback", "Feedback", "What guests think of the park."],
		["goals", "Goals", "Objectives and their rewards, and the goals that come out of the island's story."],
		["journal", "Journal", "Your own notes on what happens on the island and what your staff tell you. A badge counts new entries."],
		["notices", "Notifications", "Everything that has been reported, newest first: also the small things the staff dealt with themselves, which do not pop up on the screen."],
		["awards", "Achievements", "What you have achieved as a park owner. These are yours whatever park you play, and the last one is a secret."],
	]
	if Game.reserve:
		entries = [
			["reserve", "Reserve", "Every species on the island: how many, how they are made up, births and deaths, and how the numbers have gone."],
			["notices", "Notifications", "What has happened on the island, newest first."],
		]
		if Game.has(&"outpost"):
			entries.insert(1, ["journal", "Journal", "The notes you have found in the old outpost. A badge counts new ones."])
	# A narrow strip of icons (Matt, 2026-12-15: the panes felt too intrusive),
	# which the button at its foot widens to show the names as well (same day,
	# Settings.dock_labels). The name heads each tooltip either way.
	for e: Array in entries:
		var kind: String = e[0]
		var b := IconButton.new(kind, "%s\n%s" % [e[1], e[2]])
		b.toggle_mode = true
		b.set_meta("name", e[1])
		b.pressed.connect(func() -> void: _toggle_window(kind))
		col.add_child(b)
		_dock[kind] = b
	_dock_labels()


## The dock's right edge.
func _dock_right() -> float:
	return _dock_panel.position.x + _dock_panel.get_combined_minimum_size().x


## The dock as icons only, or with each window's name beside its icon.
func _dock_labels() -> void:
	var names := Settings.dock_labels
	for kind: String in _dock:
		var b: IconButton = _dock[kind]
		b.text = String(b.get_meta("name")) if names else ""
		b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT if names else HORIZONTAL_ALIGNMENT_CENTER
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(DOCK_WIDE if names else DOCK_BUTTON, DOCK_BUTTON)
	_dock_toggle.set_symbol("collapse" if names else "expand")
	_dock_toggle.tooltip_text = "Icons only" if names else "Show the names"
	_dock_toggle.custom_minimum_size = Vector2(DOCK_BUTTON, 22)
	_dock_toggle.size_flags_horizontal = Control.SIZE_SHRINK_END if names else Control.SIZE_SHRINK_CENTER


# --- Speed (top right) -------------------------------------------------------

func _build_speed(root: Control) -> void:
	var holder := HBoxContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	holder.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	holder.offset_right = -10
	holder.offset_top = 10
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	_fps = Label.new()
	_fps.add_theme_color_override("font_color", Palette.PLATE_PAPER)
	_fps.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_fps.add_theme_constant_override("outline_size", 4)
	holder.add_child(_fps)
	var row := _bar_panel(holder, 2)
	var kinds: Array[String] = ["pause", "play", "fast", "faster"]
	var tips: Array[String] = ["Pause (%s)" % Keys.short("pause"), "Normal speed (%s)" % Keys.short("speed_1"), "Fast (%s)" % Keys.short("speed_2"), "Fastest (%s)" % Keys.short("speed_3")]
	for i in kinds.size():
		var sp := SPEEDS[i]
		var b := IconButton.new(kinds[i], tips[i])
		b.toggle_mode = true
		b.pressed.connect(func() -> void: Game.set_speed(sp))
		row.add_child(b)
		_speed_buttons.append(b)


# --- Build menu (bottom) -----------------------------------------------------

## [label, [[item label, tool, arg, cost, tooltip], ...]] per category.
func _make_categories() -> Array:
	if Game.has(&"wild_build"):
		return reserve_categories()
	# Buildings sorted into small groups (no flyout over seven items), by kind.
	var amen_b: Array = []
	var attr_b: Array = []
	var roads_b: Array = []
	var staff_b: Array = []
	var ops_b: Array = [["Park Entrance", "entrance", "entrance", 0, "Place or move the park entrance, a Welcome Center (free the first time, $%d to move). %s rotates." % [Game.ENTRANCE_MOVE_COST, Keys.short("rotate")]],
		["Second Entrance", "entrance", "2", Game.SECOND_ENTRANCE_COST, "A second Welcome Center costs $%s to build, $%s a day to run and $%d to move. Each entrance brings its own stream of guests, and they leave by the nearest. It must be at least %s from the first. %s rotates." % [thousands(Game.SECOND_ENTRANCE_COST), thousands(Game.SECOND_ENTRANCE_UPKEEP), Game.ENTRANCE_MOVE_COST, Units.dist(Game.ENTRANCE_GAP * Game.CELL, false, 10), Keys.short("rotate")]]]
	for key: String in Game.BUILDINGS:
		var info: Dictionary = Game.BUILDINGS[key]
		if info.get("hidden", false):
			continue
		var entry := [info["name"], "building", key, info["cost"], info["desc"]]
		if key == "viewing_dome":
			# One tool places the dome's entrance and then the dome, and charges for both.
			entry[3] = BuildTool.dome_cost()
		match info["kind"]:
			"shop", "rest", "play", "decor", "shelter", "resort":
				amen_b.append(entry)
			"viewing", "tower", "dome", "attraction", "tour":
				attr_b.append(entry)
			"bus_stop", "bus_depot":
				roads_b.append(entry)
			"feeder", "lab", "hatchery", "hq", "rd", "billboard":
				ops_b.append(entry)
			"ranger", "cleaning", "maintenance", "landscaping", "guest_services", "security", "clinic", "helipad", "lodge":
				staff_b.append(entry)
	attr_b.append(["Tour Track", "track", "", Game.COST_TRACK, "For safari jeeps, two tiles wide. Start beside a Safari Tour Station. A loop works best. It may cross fences (a gate is added). Right-drag it straight across water and it builds a timber bridge."])
	return [
		["Inspect", [["Inspect", "select", "", 0, "Left-click things to see how they are doing (works with any tool). Build tools use the right button."]]],
		["Terrain", [
			["Raise", "raise", "", Game.COST_TERRAIN, "Hold the right button to raise the ground."],
			["Lower", "lower", "", Game.COST_TERRAIN, "Hold the right button to lower the ground. Dig below sea level to make a lake for drinking."],
			["Flatten", "flatten", "", Game.COST_TERRAIN, "Hold the right button to level the ground to where you first clicked."],
			["Dig Pond", "pond", "", Game.COST_TERRAIN, "Hold the right button to dig below the water line. Every enclosure needs water for its dinosaurs to drink."],
			["Grass", "grass", "", Game.COST_GRASS, "Lays fresh turf where animals have grazed the grass down or trampled it bare. Right-click or right-drag over the ground. The mouse wheel sets the size."],
			["Trees", "tree", "", Game.COST_TREE, "Cover for dinosaurs, and emergency food for herbivores. The mouse wheel sets how many are planted at once."],
			["Giant Trees", "tree", "giant", Game.COST_GIANT_TREE, "Towering conifers whose leaves only a grown Brachiosaurus can reach. It feeds from them before any feeder. Guests on the ground see under the crowns."],
			["Rocks", "rock", "", Rocks.COST, "Boulders, slabs, standing stones, outcrops and crags to dress the park, on land or in water. The mouse wheel sets the size, %s the shape." % Keys.short("rotate")]]],
		["Paths", [
			["Path", "path", "", Game.COST_PATH, "Guests walk only on paths. Connect them to the entrance. The mouse wheel sets the width, one to four cells. Dragged across water it builds a footbridge, which dinosaurs can't use. Dragged across a road it builds a footbridge over the traffic."],
			["Employees Only", "bollard", "", Bollards.COST, "Bollards across a path keep guests out and let staff through. Use them to close off staff lodges and work areas. Right-drag across the path. Right-click a bollard to take it down."],
			["Fence", "fence", "", Game.COST_FENCE, "Right-drag along grid lines. A closed loop of fence makes an enclosure. Fences may stand in water."],
			["High-Security Fence", "fence", "high", int(ParkMap.FENCE_TYPES[ParkMap.FENCE_HIGH]["cost"]), "Six times as strong. The only fence that holds Brachiosaurus, Spinosaurus and Tyrannosaurus. Right-drag along an ordinary fence to upgrade it, or click a fence to upgrade a whole exhibit."],
			["Gate", "gate", "", Gates.COST, "A sliding gate, two fence sections wide, that opens for vehicles and closes behind them. Rangers and mechanics drive into an exhibit only through a gate or where tour track or a road crosses its fence. Animals never pass one. Right-click a fence. $%d in a high-security fence." % Gates.COST_HIGH]]],
		["Roads", [
			["Road", "road", "", Game.COST_ROAD, "A two-lane road, four tiles wide. Rangers, mechanics and buses drive faster on roads and keep to them. Roads may cross paths (a crossing) and fences (a gate staff vehicles use), but buses never cross a fence. Dragged across water it builds a bridge."]] + roads_b],
		["Amenities", amen_b],
		["Attractions", attr_b],
		["Operations", ops_b],
		["Staff", staff_b],
		["Bulldoze", [["Bulldoze", "bulldoze", "", 0, "Remove fences, buildings, trees, rocks, track, roads and paths."]]],
	]


## A nature reserve's tools: the ground, the animals and the Livestock Feeder.
## The reserve's build bar: also the one list of the tools a mode with
## `wild_build` may pick (`BuildTool.allowed`).
static func reserve_categories() -> Array:
	var plants: Array = []
	var hunters: Array = []
	for sp: String in Game.SPECIES:
		var info: Dictionary = Game.SPECIES[sp]
		var e: Dictionary = Wildlife.ECO[sp]
		var group := Wildlife.group_word(sp)
		var tip := "Right-click on dry ground to release a grown %s. They are released male and female in turn. Lives in a %s of up to %d, about %d days." % [
			info["name"], group, int(e["herd"]), (int(e["life"][0]) + int(e["life"][1])) / 2]
		var entry := [info["name"], "dino", sp, 0, tip]
		if info["diet"] == "carnivore":
			hunters.append(entry)
		else:
			plants.append(entry)
	for kind in Livestock.KINDS:
		var k: Dictionary = Stock.KINDS[kind]
		plants.append([k["name"], "stock", kind, 0, "Right-click on dry ground to release a grown %s. They are released male and female in turn. They graze, drink, form herds and breed, and carnivores hunt them. Lives about %d days." % [
			String(k["name"]).to_lower(), (int(k["life"][0]) + int(k["life"][1])) / 2]])
	var feeder: Dictionary = Game.BUILDINGS["carnivore_feeder"]
	hunters.append([feeder["name"], "building", "carnivore_feeder", 0, "Switched on, it lets out a live goat or pig four times a day. They form herds, graze, drink and breed, and carnivores hunt them. Switch it off when there are enough."])
	return [
		["Inspect", [["Inspect", "select", "", 0, "Left-click an animal to see how it is doing (works with any tool). The other tools use the right button."]]],
		["Terrain", [
			["Raise", "raise", "", 0, "Hold the right button to raise the ground."],
			["Lower", "lower", "", 0, "Hold the right button to lower the ground. Dig below sea level to make a lake."],
			["Flatten", "flatten", "", 0, "Hold the right button to level the ground to where you first clicked."],
			["Dig Pond", "pond", "", 0, "Hold the right button to dig below the water line. Animals need water within reach."],
			["Grass", "grass", "", 0, "Lays fresh turf where the animals have grazed the grass down or trampled it bare. Right-click or right-drag over the ground. The mouse wheel sets the size."],
			["Trees", "tree", "", 0, "Cover for the animals, and food for the browsers. The mouse wheel sets how many are planted at once."],
			["Giant Trees", "tree", "giant", 0, "Towering conifers whose leaves only a grown Brachiosaurus can reach."],
			["Rocks", "rock", "", 0, "Boulders, slabs, standing stones, outcrops and crags, on land or in water. The mouse wheel sets the size, %s the shape." % Keys.short("rotate")]]],
		["Herbivores", plants],
		["Carnivores", hunters],
		["Bulldoze", [["Bulldoze", "bulldoze", "", 0, "Remove trees, rocks and feeders."]]],
	]


func _build_bottom(root: Control) -> void:
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	col.offset_bottom = -10
	col.alignment = BoxContainer.ALIGNMENT_END
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 6)
	root.add_child(col)
	_bottom_col = col
	_hint_panel = PanelContainer.new()
	_hint_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_hint_panel)
	_hint = _label(_hint_panel)
	_hint.add_theme_font_size_override("font_size", 14)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_food_style = OptionButton.new()
	_food_style.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for key: String in VenueDesign.THEMES:
		_food_style.add_item(VenueDesign.THEMES[key].name)
		_food_style.set_item_metadata(_food_style.item_count - 1, key)
	_food_style.item_selected.connect(func(index: int) -> void:
		build_tool.food_theme = String(_food_style.get_item_metadata(index)))
	build_tool.style_changed.connect(func(key: String) -> void:
		for i in _food_style.item_count:
			if String(_food_style.get_item_metadata(i)) == key:
				_food_style.select(i))
	_food_style.tooltip_text = "Choose the kitchen and exterior for the next building. The mouse wheel goes through them while placing."
	_food_style.hide()
	col.add_child(_food_style)
	_flyout = PanelContainer.new()
	_flyout.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(_flyout)
	_items = HFlowContainer.new()
	_items.add_theme_constant_override("h_separation", 6)
	_items.add_theme_constant_override("v_separation", 6)
	_flyout.add_child(_items)
	var cats := _bar_panel(col, 4)
	_categories_panel = cats.get_parent()
	_categories_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for i in _categories.size():
		var b := _button(cats, _categories[i][0], func() -> void: _on_category(i))
		b.toggle_mode = true
		b.button_group = _category_group
		_cat_buttons.append(b)


## A category button: open its items; clicking the open one again closes it.
func _on_category(index: int) -> void:
	if index == _shown_category and index != 0 and _flyout.visible:
		build_tool.set_tool("select")
		return
	_show_category(index)


## Shows a category's items. `pick` >= 0 highlights that item without activating it;
## otherwise the first item is activated.
func _show_category(index: int, pick := -1) -> void:
	_shown_category = index
	for i in _cat_buttons.size():
		_cat_buttons[i].set_pressed_no_signal(i == index)
	_hide_card()
	_clear(_items)
	_item_buttons.clear()
	var entries: Array = _categories[index][1]
	# Inspect has a single tool: no flyout needed.
	_flyout.visible = index != 0
	var first := -1
	for k in entries.size():
		var e: Array = entries[k]
		var cost: int = e[3]
		var t: String = e[1]
		var a: String = e[2]
		var pick_tool := func() -> void:
			if not _syncing:
				build_tool.set_tool(t, a)
		var label := BuildTool.with_hotkey(String(e[0]), t, a)
		var b := _button(_items, label if cost <= 0 else "%s\n$%s" % [label, thousands(cost)], pick_tool)
		b.toggle_mode = true
		b.button_group = _tool_group
		b.custom_minimum_size = Vector2(96, 46)
		b.add_theme_font_size_override("font_size", 14)
		var picture := BuildIcons.texture(BuildIcons.icon_id(t, a))
		if picture != null:
			b.icon = picture
			b.expand_icon = true
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			b.add_theme_constant_override("icon_max_width", ICON_SIDE)
			b.custom_minimum_size = Vector2(92, ICON_SIDE + (44 if cost > 0 else 26))
		b.mouse_entered.connect(_show_card.bind(b, e))
		b.mouse_exited.connect(_hide_card.bind(b))
		_item_buttons.append([b, BuildTool.lock_key(t, a), e[4]])
		if first < 0 and Game.research.is_unlocked(BuildTool.lock_key(t, a)):
			first = k
	_fit_flyout()
	_refresh_locks()
	var chosen := pick if pick >= 0 else first
	if chosen >= 0:
		(_item_buttons[chosen][0] as Button).set_pressed_no_signal(true)
	if pick < 0 and first >= 0:
		_syncing = true
		build_tool.set_tool(entries[first][1], entries[first][2])
		_syncing = false


# --- The build menu's hover card --------------------------------------------

const ICON_SIDE := 60     # the picture on a flyout button, pixels
const CARD_PICTURE := 112  # and on the hover card


## Pointing at a flyout item: a card above it with its picture, price, upkeep,
## size and what it needs (the long tooltip sentence it replaced).
func _show_card(b: Button, e: Array) -> void:
	_hide_card()
	if not is_instance_valid(b) or not b.is_visible_in_tree():
		return
	_card_for = b
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.top_level = true
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(row)
	var picture := BuildIcons.texture(BuildIcons.icon_id(String(e[1]), String(e[2])))
	if picture != null:
		var pic := TextureRect.new()
		pic.texture = picture
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.custom_minimum_size = Vector2(CARD_PICTURE, CARD_PICTURE)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(pic)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var facts := card_facts(e)
	var title := Label.new()
	title.text = String(e[0])
	title.add_theme_font_size_override("font_size", 18)
	title.theme_type_variation = "PlateTitle"
	col.add_child(title)
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 6)
	chips.add_theme_constant_override("v_separation", 4)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for chip: Array in facts["chips"]:
		chips.add_child(UiKit.chip(String(chip[0]), chip[1]))
	col.add_child(chips)
	var text := Label.new()
	text.text = String(facts["text"])
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 300
	text.add_theme_font_size_override("font_size", 14)
	col.add_child(text)
	for need: Array in facts["needs"]:
		var l := Label.new()
		l.text = "• " + String(need[0])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 300
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", need[1])
		col.add_child(l)
	for c in _card.find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_card)
	_place_card.call_deferred()


## Shows the hover card of the item the tool is on (pictures, --buildcard).
func card_for_tool() -> void:
	var pressed := _tool_group.get_pressed_button()
	if pressed == null or _shown_category < 0:
		return
	for k in _item_buttons.size():
		if _item_buttons[k][0] == pressed:
			_show_card(pressed, _categories[_shown_category][1][k])


## Sets the card above its button, inside the screen.
func _place_card() -> void:
	if _card == null or not is_instance_valid(_card_for):
		return
	var card_size := _card.get_combined_minimum_size()
	_card.size = card_size
	var r := _card_for.get_global_rect()
	# Over everything stacked above the flyout too (the hint, the style list).
	var top := r.position.y
	for c: Control in [_flyout, _food_style, _hint_panel]:
		if c.is_visible_in_tree():
			top = minf(top, c.get_global_rect().position.y)
	var x := clampf(r.get_center().x - card_size.x * 0.5, 8.0, _root.size.x - card_size.x - 8.0)
	_card.global_position = Vector2(x, maxf(8.0, top - card_size.y - 8.0))


func _hide_card(b: Button = null) -> void:
	if b != null and b != _card_for:
		return
	if _card != null:
		_card.queue_free()
	_card = null
	_card_for = null


## What the card says about a menu entry [label, tool, arg, cost, text]:
## {"chips": [[text, color]], "text", "needs": [[text, color]]}.
static func card_facts(e: Array) -> Dictionary:
	var tool := String(e[1])
	var arg := String(e[2])
	var cost: int = e[3]
	var chips: Array = []
	var needs: Array = []
	var text := String(e[4])
	if tool == "building" and Game.BUILDINGS.has(arg):
		var info: Dictionary = Game.BUILDINGS[arg]
		chips.append(["$" + thousands(cost) if cost > 0 else "Free", UiKit.ACCENT])
		var upkeep := int(info.get("upkeep", 0))
		if upkeep > 0 and not Game.reserve:
			chips.append(["$%s a day" % thousands(upkeep), UiKit.DIM])
		var wages := int(info.get("salaries", 0))
		if wages > 0 and not Game.reserve:
			chips.append(["Staff $%s a day" % thousands(wages), UiKit.DIM])
		var foot: Vector2i = info.get("size", Vector2i.ONE)
		chips.append(["%s x %s" % [Units.dist(foot.x * Game.CELL), Units.dist(foot.y * Game.CELL)], UiKit.TEXT])
		# Sentences that say where it may stand become needs.
		var kept: PackedStringArray = []
		for sentence in text.split(". ", false):
			var line := sentence.strip_edges().trim_suffix(".")
			if line.begins_with("Must touch") or line.begins_with("Must face") or line.begins_with("Needs no path"):
				needs.append([line, UiKit.TEXT if line.begins_with("Needs no") else UiKit.WARN])
			else:
				kept.append(line)
		text = ". ".join(kept) + ("." if not kept.is_empty() else "")
		if info.get("unique", false):
			needs.append(["One per park", UiKit.TEXT])
	elif cost > 0:
		var unit := " a tile"
		if tool in ["tree", "rock"]:
			unit = " each" if tool == "tree" else " and up"
		elif tool == "grass":
			unit = " per %s square" % Units.dist(Livestock.PATCH * Game.CELL)
		elif tool == "entrance":
			unit = ""
		chips.append(["$%s%s" % [thousands(cost), unit], UiKit.ACCENT])
	elif tool in ["dino", "stock"]:
		chips.append(["Free", UiKit.ACCENT])
	var key := BuildTool.lock_key(tool, arg)
	if Game.research != null and not Game.research.is_unlocked(key):
		var tech := Game.tech_for(key)
		if tech != "":
			needs.append(["Locked: develop %s first (Engineering)" % Game.TECH[tech]["name"], UiKit.BAD])
	return {"chips": chips, "text": text, "needs": needs}


## The build bar shifts left to clear the corner tools. Wrap long instructions
## at the nearer edge, keeping short ones only as wide as their text.
func _fit_hint() -> void:
	var center := _bottom_col.anchor_left * _root.size.x
	var padding := _hint_panel.get_theme_stylebox("panel").get_minimum_size().x
	var room := 2.0 * (minf(center, _root.size.x - center) - 10.0) - padding
	var font := _hint.get_theme_font("font")
	var width := font.get_string_size(_hint.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _hint.get_theme_font_size("font_size")).x
	_hint.custom_minimum_size.x = minf(ceilf(width), maxf(1.0, floorf(room)))


## Sizes the item flyout: one row if it fits between the corner panels (the
## minimap on the right), otherwise as many rows as it needs.
func _fit_flyout() -> void:
	var row := 0.0
	var widest := 0.0
	for c in _items.get_children():
		var w := (c as Control).get_combined_minimum_size().x
		row += w + 6.0
		widest = maxf(widest, w)
	row -= 6.0
	var side := 260.0
	if _map_panel != null and _map_panel.visible:
		side = maxf(side, _map_panel.get_combined_minimum_size().x + 40.0)
	var room := _root.size.x - side * 2.0
	_items.custom_minimum_size.x = clampf(row, widest, maxf(room, widest))


## Grays out the open flyout's items that park development hasn't unlocked yet.
func _refresh_locks() -> void:
	for item: Array in _item_buttons:
		var b: Button = item[0]
		if not is_instance_valid(b):
			continue
		var key: String = item[1]
		var locked := not Game.research.is_unlocked(key)
		b.disabled = locked
	if _window.visible and _window_kind == "engineering":
		_fill_window()


## Keeps the menu in step when the tool changes by hotkey, Escape or the game.
## The ruler button by the compass: picks the Measure tool, or puts it away.
func toggle_measure() -> void:
	build_tool.set_tool("select" if build_tool.tool == "measure" else "measure")
	ruler.set_pressed_no_signal(build_tool.tool == "measure")


## Tools whose menu entry is told apart by its argument too (a building's type,
## the fence's kind, a species...).
const ARG_TOOLS: Array[String] = ["building", "fence", "bridge", "dino", "stock", "tree"]


func _on_tool_changed(tool: String) -> void:
	if ruler != null:
		ruler.set_pressed_no_signal(tool == "measure")
	_food_style.visible = tool == "building" and VenueDesign.themed(build_tool.arg)
	if _syncing:
		return
	for i in _categories.size():
		var entries: Array = _categories[i][1]
		for k in entries.size():
			if tool == "entrance" and entries[k][1] == tool and (entries[k][2] == "2") != (build_tool.entrance_slot == 1):
				continue
			if entries[k][1] == tool and (not tool in ARG_TOOLS or entries[k][2] == build_tool.arg):
				if tool in ARG_TOOLS and i == _shown_category and _flyout.visible:
					return
				_show_category(i, k)
				return
	# Tools with no menu entry ("dino", "move"): show nothing as selected.
	_flyout.visible = false
	_hide_card()
	var pressed := _tool_group.get_pressed_button()
	if pressed != null:
		pressed.set_pressed_no_signal(false)
	var cat := _category_group.get_pressed_button()
	if cat != null:
		cat.set_pressed_no_signal(false)


# --- Camera and map (bottom corners) -----------------------------------------

func _build_corner_tools(root: Control) -> void:
	var holder := VBoxContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	holder.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
	holder.offset_right = -10
	holder.offset_bottom = -10
	holder.alignment = BoxContainer.ALIGNMENT_END
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	_map_panel = PanelContainer.new()
	_map_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	holder.add_child(_map_panel)
	var map_col := VBoxContainer.new()
	map_col.add_theme_constant_override("separation", 3)
	_map_panel.add_child(map_col)
	var map_row := HBoxContainer.new()
	map_col.add_child(map_row)
	_map_head = map_row
	map_row.visible = false   # shown while the pointer is on the map (_update_map_head)
	_map_mode = OptionButton.new()
	_map_mode.tooltip_text = "What the map shows: the ground, or what is going on in the park."
	_map_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for m in Minimap.MODES:
		_map_mode.add_item(String(Minimap.MODE_NAMES[m]))
	_map_mode.item_selected.connect(func(i: int) -> void: set_map_mode(Minimap.MODES[i]))
	map_row.add_child(_map_mode)
	_map_size = Button.new()
	_map_size.text = "Larger"
	_map_size.tooltip_text = "Make the map larger or smaller."
	_map_size.pressed.connect(func() -> void: set_map_large(not minimap.large))
	map_row.add_child(_map_size)
	minimap = Minimap.new()
	minimap.rig = rig
	map_col.add_child(minimap)
	_map_legend = _text(map_col, "", DIM)
	_map_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_legend.custom_minimum_size = Vector2(Minimap.SIDE, 0)
	_map_legend.visible = false
	_map_panel.visible = Settings.show_minimap
	var row := _bar_panel(holder, 2)
	_corner_panel = row.get_parent()
	_corner_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	compass = CompassButton.new()
	compass.rig = rig
	compass.camera = build_tool.camera
	row.add_child(compass)
	ruler = IconButton.new("ruler", "Measure distance, bearing and height (%s)" % Keys.short("tool_measure"))
	ruler.toggle_mode = true
	ruler.pressed.connect(toggle_measure)
	row.add_child(ruler)
	_map_button = IconButton.new("map", "Map (%s)" % Keys.short("map"))
	_map_button.toggle_mode = true
	_map_button.button_pressed = Settings.show_minimap
	_map_button.toggled.connect(func(on: bool) -> void:
		_map_panel.visible = on
		_fit_flyout()
		if on != Settings.show_minimap:
			Settings.set_value("show_minimap", on))
	row.add_child(_map_button)
	var walk_b := IconButton.new("walk", "Walk the park yourself (%s). Then click the ground where you want to start, or press %s again to start in the middle of the view. %s switches between third and first person." % [Keys.short("walk_mode"), Keys.short("walk_mode"), Keys.short("view")])
	walk_b.pressed.connect(func() -> void: rig.walk_key())
	row.add_child(walk_b)


var _map_mode: OptionButton
var _map_size: Button
var _map_legend: Label
var _map_head: HBoxContainer   # the overlay list and Larger, above the map


## The map's header (which overlay, Larger) shows only while the pointer is on
## the map, while its list is open or while an overlay is shown (Matt,
## 2026-12-15: the panes felt too intrusive).
func _update_map_head() -> void:
	if not _map_panel.is_visible_in_tree():
		return
	var on := minimap.mode != "" or _map_mode.get_popup().visible \
		or _map_panel.get_global_rect().grow(6.0).has_point(_map_panel.get_global_mouse_position())
	if _map_head.visible != on:
		_map_head.visible = on
		_fit_flyout()


## Sets what the map shows (Minimap.MODES) and opens the map if it is shut.
func set_map_mode(mode: String) -> void:
	minimap.mode = mode
	_map_mode.select(Minimap.MODES.find(minimap.mode))
	_map_legend.text = String(Minimap.LEGEND[minimap.mode])
	_map_legend.visible = minimap.mode != ""
	if minimap.mode != "" and not _map_button.button_pressed:
		_map_button.button_pressed = true
	_fit_flyout()


func set_map_large(on: bool) -> void:
	minimap.large = on
	_map_size.text = "Smaller" if on else "Larger"
	_map_legend.custom_minimum_size = Vector2(minimap.custom_minimum_size.x, 0)
	_fit_flyout()


func show_minimap(on: bool) -> void:
	_map_button.button_pressed = on


func toggle_minimap() -> void:
	_map_button.button_pressed = not _map_button.button_pressed


# --- Inspector ---------------------------------------------------------------

func _build_info(root: Control) -> void:
	_info = PanelContainer.new()
	_info.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_info.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_info.offset_top = 64
	_info.offset_right = -10
	_info.custom_minimum_size = Vector2(330, 0)
	root.add_child(_info)
	var col := VBoxContainer.new()
	_info.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	_info_title = _label(head)
	_info_title.add_theme_font_size_override("font_size", 18)
	_info_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_title.theme_type_variation = "PlateTitle"
	_name_edit = LineEdit.new()
	_name_edit.max_length = Dinosaur.NAME_MAX
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.visible = false
	_name_edit.text_submitted.connect(func(_t: String) -> void: _end_rename(true))
	_name_edit.focus_exited.connect(func() -> void: _end_rename(true))
	_name_edit.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			_name_edit.accept_event()
			_end_rename(false))
	head.add_child(_name_edit)
	_name_button = _button(head, "Rename", _start_rename, "Give this dinosaur a name of your own. Leave it empty for its usual name.")
	_name_button.visible = false
	var close := IconButton.new("close", "Close (Esc)")
	close.pressed.connect(func() -> void: Game.select(null))
	head.add_child(close)
	_info_scroll = ScrollContainer.new()
	_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_info_scroll)
	_info_body = VBoxContainer.new()
	_info_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_scroll.add_child(_info_body)
	_info.visible = false


## The title gives way to a box holding the dinosaur's name. Enter or a click
## elsewhere keeps what was typed, Esc leaves the name as it was.
func _start_rename() -> void:
	var d := Game.selected as Dinosaur
	if d == null or not is_instance_valid(d):
		return
	_name_for = d
	_name_edit.text = d.custom_name
	_name_edit.placeholder_text = d.default_name()
	_info_title.visible = false
	_name_button.visible = false
	_name_edit.visible = true
	_name_edit.grab_focus()
	_name_edit.select_all()


func _end_rename(keep: bool) -> void:
	if not _name_edit.visible:
		return
	_name_edit.visible = false
	var d := Game.live(_name_for) as Dinosaur   # (sold or gone while being renamed: null)
	_name_for = null
	if keep and d != null:
		d.rename(_name_edit.text)
	_name_edit.release_focus()
	_info_title.visible = true
	_update_info()


## Fits the inspector's scroll area to its content, up to the screen's height.
func _fit_info() -> void:
	var max_h := _root.size.y - 200.0
	if _map_panel.is_visible_in_tree():
		# Keep a usable scroll area even when the map itself is enlarged.
		var room := _map_panel.get_global_rect().position.y - _info.position.y - 58.0
		max_h = minf(max_h, maxf(110.0, room))
	_info_scroll.custom_minimum_size = Vector2(320, minf(_info_body.get_minimum_size().y, max_h))
	UiKit.keep_hover(_info_body)   # the panel may move under the pointer


# --- Pop-up window -----------------------------------------------------------

func _build_window(root: Control) -> void:
	_window = PanelContainer.new()
	# Placed and sized by _fit_window: beside the dock, from under the status strip.
	_window.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.add_child(_window)
	var col := VBoxContainer.new()
	_window.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	_window_title = _label(head)
	_window_title.add_theme_font_size_override("font_size", 21)
	_window_title.theme_type_variation = "PlateTitle"
	_window_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := IconButton.new("close", "Close")
	close.pressed.connect(func() -> void: _toggle_window(_window_kind))
	head.add_child(close)
	# The question box of the Manager window. It is not part of the body:
	# that is rebuilt on a timer, which would wipe what is being typed.
	_ask_row = HBoxContainer.new()
	_ask_row.visible = false
	col.add_child(_ask_row)
	_ask_edit = LineEdit.new()
	_ask_edit.placeholder_text = "Ask %s about the park... (%s is an AI chatbot and can make mistakes)" % [Manager.NAME, Manager.NAME]
	_ask_edit.tooltip_text = "Enter to ask. Esc to stop typing and keep your question."
	_ask_edit.max_length = 200
	_ask_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ask_edit.keep_editing_on_text_submit = true
	_ask_edit.text_submitted.connect(func(_t: String) -> void: _ask_dave())
	_ask_edit.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			_ask_edit.release_focus()
			_ask_edit.accept_event())
	_ask_row.add_child(_ask_edit)
	_button(_ask_row, "Ask", _ask_dave, "Ask the park manager (Enter).").theme_type_variation = "PlateAction"
	_window_scroll = ScrollContainer.new()
	_window_scroll.custom_minimum_size = Vector2(560, 440)
	_window_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_window_scroll)
	_window_body = VBoxContainer.new()
	_window_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_window_scroll.add_child(_window_body)
	_window.visible = false


func open_window(kind: String) -> void:
	if _window_kind != kind:
		_toggle_window(kind)


func _toggle_window(kind: String) -> void:
	# The advice shortcut is available even in modes without a Manager dock button.
	if kind == "manager" and _window_kind != kind and (Game.manager == null or not Game.manager.active()):
		return
	Audio.ui("ui_close" if _window_kind == kind else "ui_open")
	_ask_edit.release_focus()
	if _window_kind == kind:
		_window_kind = ""
		_window.visible = false
	else:
		_window_kind = kind
		_window.visible = true
		_window_scroll.scroll_vertical = 0
		_fill_window()
	for k: String in _dock:
		(_dock[k] as Button).set_pressed_no_signal(k == _window_kind)


const WINDOW_TOP := 64.0   # the window's top edge, level with the inspector's


## The window opens beside the dock with its top edge fixed under the status
## strip, and is only as tall as what it holds, up to the usual height (Matt,
## 2026-12-15: the panes felt too intrusive). Fitted again once a rebuild's
## held height is let go (_fill_window).
func _fit_window() -> void:
	# Keep the title and Dave's question outside the scrolling area.
	var big := _window_kind == "reserve" and reserve_tab == 1
	var height := clampf(_root.size.y - 340.0, 440.0, 560.0) if big else 440.0
	var room := _root.size.y - WINDOW_TOP - (150.0 if _ask_row.visible else 116.0)
	var want := _window_body.get_combined_minimum_size().y
	var most := minf(height, maxf(120.0, room))
	_window_scroll.custom_minimum_size = Vector2(720 if big else 560, clampf(want, minf(60.0, most), most))
	_window.position = Vector2(_dock_right() + 8.0, WINDOW_TOP)
	_window.reset_size()


func _fill_window() -> void:
	var scroll := _window_scroll.scroll_vertical
	_hold_height(_window_body)
	_window_title.text = WINDOW_TITLES.get(_window_kind, "")
	_ask_row.visible = _window_kind == "manager" and Game.manager != null and Game.manager.active()
	_fit_window()
	if not get_tree().process_frame.is_connected(_fit_window):
		get_tree().process_frame.connect(_fit_window, CONNECT_ONE_SHOT)
	if not _ask_row.visible:
		_ask_edit.release_focus()
	if _window_kind != "dinos":
		_roster = null
	if _window_kind != "manager":
		_manager_page = null
	if _window_kind != "dinos" and _window_kind != "manager":
		_clear(_window_body)
		_office_back(_window_body)
	match _window_kind:
		"park":
			_fill_park(_window_body)
		"feedback":
			_fill_feedback(_window_body)
		"finances":
			_fill_finances(_window_body)
		"dinos":
			_fill_dinos(_window_body)
		"research":
			_fill_research(_window_body)
		"engineering":
			_fill_development(_window_body)
		"goals":
			_fill_goals(_window_body)
		"journal":
			_fill_journal(_window_body)
		"notices":
			_fill_notices(_window_body)
		"staff":
			_fill_staff(_window_body)
		"awards":
			Achievements.fill(_window_body)
		"marketing":
			_fill_marketing(_window_body)
		"reserve":
			_fill_reserve(_window_body)
		"manager":
			_fill_manager(_window_body)
		"office":
			_fill_office(_window_body)
	_window_scroll.scroll_vertical = scroll


func _fill_park(body: VBoxContainer) -> void:
	if Advisor.park_open():
		var gate := HBoxContainer.new()
		body.add_child(gate)
		var state := _label(gate, "The park is closed" if Game.closed else "The park is open")
		state.add_theme_color_override("font_color", WARN if Game.closed else GOOD)
		state.custom_minimum_size = Vector2(190, 0)
		if Game.closed and Game.plot != null and Game.plot.shut():
			_text(body, Plot.SHUT_TEXT, WARN)
		elif Game.closed:
			_button(gate, "Reopen the park", func() -> void:
				Game.set_closed(false)
				_fill_window(), "Let guests in again.")
		else:
			_button(gate, "Close the park", func() -> void:
				Game.set_closed(true)
				_fill_window(), "Nobody else is let in and the day guests make for the gate (resort guests stay). For emergencies: it costs the rest of the day's tickets, and guests sent home early think less of the park.")
		_text(body, "")
	var row := HBoxContainer.new()
	body.add_child(row)
	_label(row, "Ticket price").custom_minimum_size = Vector2(120, 0)
	_button(row, "-", func() -> void:
		Game.entrance_fee = maxi(0, Game.entrance_fee - FEE_STEP)
		_fill_window(), "Lower the ticket price.")
	var fee := _label(row, "$%d" % Game.entrance_fee)
	fee.custom_minimum_size = Vector2(64, 0)
	fee.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fee.add_theme_font_size_override("font_size", 18)
	_button(row, "+", func() -> void:
		Game.entrance_fee = mini(FEE_MAX, Game.entrance_fee + FEE_STEP)
		_fill_window(), "Raise the ticket price. Fewer guests come. The rating dips only when the visit was not worth the price.")
	_concession_row(body, "Child", "Children pay")
	_concession_row(body, "Senior", "Seniors pay")
	_text(body, "Guests think about $%d is fair for an average visit. A higher ticket brings fewer guests. It nicks the rating only when the price is well above what the visit gave them. Guests deciding whether to come count the cheaper tickets, so a discount brings more families and seniors." % int(Game.FEE_ANCHOR), DIM)
	_text(body, "")
	_text(body, "Guests and rating, day by day", ACCENT)
	var graph := Graph.new()
	graph.setup(Game.history, [["guests", "Most guests at once", UiKit.LINE_A, "%d", 20.0], ["rating", "Rating", UiKit.LINE_B, "%.1f", 5.0]])
	body.add_child(graph)
	_text(body, "The left scale is guests, the right is stars. A tick along the bottom marks a day the ticket price changed. Point at a day for its figures.", DIM)
	_taste_mix(body)
	_text(body, "")
	_text(body, "Prices (each applies to every building of that type, including ones you build later):", DIM)
	for key: String in Game.BUILDINGS:
		var info: Dictionary = Game.BUILDINGS[key]
		var built := Game.count_buildings_of_type(key)
		var shop_name := "%s%s" % [info["name"], "" if built == 0 else "  (%d)" % built]
		if ShopItems.has_items(key):
			# A shop with a range of items: a line for the shop, one for each item.
			_label(body, shop_name).add_theme_color_override("font_color", DIM if built == 0 else UiKit.TEXT)
			for it: Dictionary in ShopItems.of(key):
				_price_row(body, ShopItems.key(key, String(it["id"])), "    " + ShopItems.name_of(it), built)
		elif int(info.get("price", 0)) > 0:
			_price_row(body, key, shop_name, built)
	_text(body, "")
	for line in guests_tooltip().split("\n"):
		_text(body, line, DIM if line.begins_with("  ") else UiKit.TEXT)


## What the guests in the park now come for (Taste): a bar a taste.
func _taste_mix(body: VBoxContainer) -> void:
	var mix := Taste.mix()
	if int(mix["n"]) == 0:
		return
	_text(body, "")
	_text(body, "What guests come for", ACCENT)
	var rows: Array = []
	for t in Taste.KINDS:
		var share := float(mix[t])
		rows.append({"label": Taste.many(t), "value": share, "text": "%d%%" % roundi(share * 100.0), "tip": Taste.desc(t)})
	UiKit.hbars(body, rows, 1.0, 130, 44)
	_text(body, "Each guest comes for one thing. Who comes depends on age, children in the party and marketing campaigns. See how each kind rates the park in Guest Feedback.", DIM)


## One price in the Park window: `key` is a building type or a shop's item
## ("type/item"), `built` how many of its buildings the park has.
func _price_row(body: VBoxContainer, key: String, label: String, built: int) -> void:
	var fair := Game.fair_of(key)
	var prow := HBoxContainer.new()
	body.add_child(prow)
	var name_l := _label(prow, label)
	name_l.custom_minimum_size = Vector2(230, 0)
	if built == 0:
		name_l.add_theme_color_override("font_color", DIM)
	var step := price_step(fair)
	var cur := Game.price_of(key)
	_button(prow, "-", func() -> void:
		Game.set_type_price(key, maxi(0, Game.price_of(key) - step))
		_fill_window(), "Lower the price.")
	var pl := _label(prow, "$%d" % cur)
	pl.custom_minimum_size = Vector2(60, 0)
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ratio := float(cur) / maxf(1.0, fair)
	pl.add_theme_color_override("font_color", BAD if ratio > 1.3 else (WARN if ratio > 1.05 else GOOD))
	_button(prow, "+", func() -> void:
		Game.set_type_price(key, mini(fair * 4, Game.price_of(key) + step))
		_fill_window(), "Raise the price.")
	_label(prow, "fair $%d" % fair).add_theme_color_override("font_color", DIM)


## A shop that sells a range of items (ShopItems): each item's price at every
## shop of its type, the fair price and how many this one sold today.
func _shop_items(body: VBoxContainer, b: Building) -> void:
	var same := Game.count_buildings_of_type(b.type)
	var where := " at all %d of your %ss" % [same, b.data["name"]] if same > 1 else ""
	var t := UiKit.table(body, [["Item", 0], ["Price", 100, "c"], ["Fair", 40, "r"], ["Today", 44, "r"]])
	for it: Dictionary in ShopItems.of(b.type):
		var id := String(it["id"])
		var k := ShopItems.key(b.type, id)
		var fair := int(it["price"])
		var cur := Game.price_of(k)
		var step := price_step(fair)
		var ratio := float(cur) / maxf(1.0, fair)
		var item_name := ShopItems.name_of(it)
		var stepper := UiKit.stepper("$%d" % cur, BAD if ratio > 1.3 else (WARN if ratio > 1.05 else GOOD),
			func() -> void:
				Game.set_type_price(k, maxi(0, Game.price_of(k) - step))
				_update_info(),
			func() -> void:
				Game.set_type_price(k, mini(fair * 4, Game.price_of(k) + step))
				_update_info(),
			"Lower the price%s." % where, "Raise the price%s." % where, 44)
		UiKit.row(t, [item_name, stepper, ["$%d" % fair, DIM], str(b.sold_today(id))], Callable(),
			"%s: guests think $%d is fair. Tourists and happy guests pay more, and above about 130%% of fair most won't buy it. That nicks the rating a little. Sold here today: %d, all time: %d." % [
				item_name, fair, b.sold_today(id), int((b.sold.get(id, [0, 0]) as Array)[0])])
	Readout.line(body, "Guests look around. Many buy something, some more than one thing, and some buy nothing. Excited guests buy more often.",
		"Each guest likes some items more than others: children the plush toys, seniors the postcards and field guides. Below fair price an item tempts more, above it less, and a guest short of money buys less. Prices apply to every %s." % b.data["name"], DIM, 12)


## A discounted ticket in words: "Free", "Quarter", "Half", "Three quarters", "Full".
func _share_word(t: float) -> String:
	if t <= 0.0:
		return "Free"
	if t >= 1.0:
		return "Full price"
	return {0.25: "Quarter", 0.5: "Half", 0.75: "Three quarters"}.get(snappedf(t, 0.25), "%d%%" % roundi(t * 100.0))


## One row of Park & Tickets: what children or seniors pay, in quarters of the ticket.
func _concession_row(body: VBoxContainer, age: String, title: String) -> void:
	var row := HBoxContainer.new()
	body.add_child(row)
	_label(row, title).custom_minimum_size = Vector2(120, 0)
	var at := Game.CONCESSION_SHARES.find(snappedf(Game.concession(age), 0.25))
	var who := age.to_lower() + "s" if age != "Child" else "children"
	_button(row, "-", func() -> void:
		Game.set_concession(age, Game.CONCESSION_SHARES[maxi(0, at - 1)])
		_fill_window(), "A bigger discount for %s." % who)
	var l := _label(row, "%s ($%d)" % [_share_word(Game.concession(age)), Game.ticket_for(age)])
	l.custom_minimum_size = Vector2(150, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(row, "+", func() -> void:
		Game.set_concession(age, Game.CONCESSION_SHARES[mini(Game.CONCESSION_SHARES.size() - 1, at + 1)])
		_fill_window(), "A smaller discount for %s." % who)


## Staff window: how many of each kind to employ (up to what their buildings
## hold), their wages and what fewer of them means.

func _fill_staff(body: VBoxContainer) -> void:
	# A table (2026-12-12): one row per role, what each does in its tooltip.
	var st := Game.staff
	var missing: Array[String] = []
	var t := UiKit.table(body, [["Role", 0], ["Employed", 112, "c"], ["Crew", 64], ["Wage", 60, "r"], ["A day", 72, "r"]])
	for kind in Staff.kinds():
		var building := ""
		for key: String in Game.BUILDINGS:
			if Game.BUILDINGS[key].get("kind", "") == kind and not Game.BUILDINGS[key].get("hidden", false):
				building = String(Game.BUILDINGS[key]["name"])
				break
		var cap := st.capacity(kind)
		if cap == 0:
			missing.append("%s (%s)" % [Staff.role_name(kind), building])
			continue
		var have := st.employed(kind)
		var pay := Staff.wage(kind)
		var tip := String(Staff.ROLE_NOTES.get(kind, ""))
		if Staff.PERMANENT.has(kind):
			# Dave and Paula: with the park from the start, not hired or laid off.
			var adviser: Advisor = Game.manager if kind == "hq" else Game.paleo
			UiKit.row(t, [Staff.role_name(kind), [adviser.ensure_name(), DIM], "", "$%d" % pay, ["$%s" % thousands(have * pay), DIM]], Callable(), tip)
			continue
		var color := GOOD if have == cap else (BAD if have == 0 else WARN)
		var step := UiKit.stepper("%d / %d" % [have, cap], color, func() -> void:
			st.set_employed(kind, st.employed(kind) - 1)
			_fill_window(), func() -> void:
			st.set_employed(kind, st.employed(kind) + 1)
			_fill_window(), "Lay one off.", "Hire one (up to the crew of your %d %s%s)." % [Game.count_buildings(kind), building, "" if Game.count_buildings(kind) == 1 else "s"], 54)
		UiKit.row(t, [Staff.role_name(kind), step, UiKit.mini_bar(float(have) / float(cap), 56, color), "$%d" % pay, ["$%s" % thousands(have * pay), DIM]], Callable(), tip)
	if st.payroll() == 0 and missing.size() == Staff.kinds().size():
		_text(body, "You have no staff buildings yet (Staff category of the build menu).", DIM)
	var total := HBoxContainer.new()
	body.add_child(total)
	var tl := _label(total, "Wages a day")
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.add_theme_color_override("font_color", DIM)
	_label(total, "$%s" % thousands(st.payroll())).add_theme_color_override("font_color", ACCENT)
	if st.headcount() > 0:
		var h := st.housing
		UiKit.section(body, "Housing")
		if int(h["staff"]) > 0:
			UiKit.stacked(body, [["In lodges", float(h["lodged"]), GOOD], ["In hotel rooms", float(h["hotel"]), WARN], ["From the mainland", float(h["none"]), DIM]], 12)
		_text(body, st.housing_text(), WARN if int(h["rooms"]) > 0 or int(h["none"]) > 0 else UiKit.TEXT)
		if st.shifts != null:
			UiKit.note(body, st.shifts.text())
		if int(h["lodged"]) < int(h["staff"]):
			UiKit.note(body, "An Employee Lodge houses 12, and each pays $%d a day in rent. Without a bed there they take free Resort Hotel rooms, two to a room. With no room either, each costs $%d a day to bring over from the mainland." % [Staff.LODGE_RENT, Staff.COMMUTE_COST])
	if not missing.is_empty():
		UiKit.section(body, "Not built yet")
		UiKit.note(body, ", ".join(missing))
	UiKit.note(body, "Each staff building holds a crew. Employ fewer to save wages, and the service slows or stops. Wages are paid at the end of each day. Point at a role to see what it does.")


func _fill_goals(body: VBoxContainer) -> void:
	# Goals live here only: nothing about them stays on the screen.
	if Game.exercise != null:
		_text(body, Game.exercise.goal_line(), WARN)
		for line: Array in Game.exercise.progress_lines():
			_text(body, String(line[0]), GOOD if line[1] else UiKit.TEXT)
		return
	# Two tabs (Matt, 2026-12-10): the park's objectives, and the story.
	var story: Array = Game.plot.quest_lines() if Game.plot != null else []
	var open_story := 0
	for line: Array in story:
		if not line[1]:
			open_story += 1
	var tabs := HBoxContainer.new()
	body.add_child(tabs)
	var names := ["Park objectives", "Story (%d)" % open_story if open_story > 0 else "Story"]
	for i in names.size():
		var tab := _button(tabs, names[i], func() -> void:
			goals_tab = i
			_fill_window())
		tab.toggle_mode = true
		tab.button_pressed = goals_tab == i
	if goals_tab == 1:
		_fill_story(body, story)
		return
	# Checks, the current goal's progress and rewards as chips (2026-12-12).
	var current := true
	var t := UiKit.table(body, [["", 20], ["", 0], ["", 84, "r"]], false)
	for o in Game.OBJECTIVES:
		var done := Game.events.objective_done(o["id"])
		var now := current and not done
		var mark := UiKit.glyph("check" if done else ("now" if now else "ring"), GOOD if done else (WARN if now else DIM), 16)
		var cell: Control
		if now:
			var col := VBoxContainer.new()
			col.add_theme_constant_override("separation", 2)
			var l := Label.new()
			l.text = String(o["text"])
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.add_theme_color_override("font_color", WARN)
			col.add_child(l)
			var prog: Array = Game.events.objective_progress(o["id"])
			if not prog.is_empty():
				var line := HBoxContainer.new()
				line.add_theme_constant_override("separation", 8)
				var bar := UiKit.mini_bar(float(prog[0]) / float(prog[1]), 160, WARN, 8)
				line.add_child(bar)
				var fig := Label.new()
				fig.add_theme_font_size_override("font_size", UiKit.SMALL)
				fig.add_theme_color_override("font_color", DIM)
				if String(prog[2]) == "stars":
					fig.text = "%.1f of %.1f stars" % [float(prog[0]), float(prog[1])]
				elif String(prog[2]) == "profit":
					fig.text = "$%s of $%s" % [thousands(int(prog[0])), thousands(int(prog[1]))]
				else:
					fig.text = "%d of %d %s" % [int(prog[0]), int(prog[1]), prog[2]]
				line.add_child(fig)
				col.add_child(line)
			cell = col
		else:
			var l2 := Label.new()
			l2.text = String(o["text"])
			l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l2.add_theme_color_override("font_color", DIM if done else UiKit.TEXT)
			cell = l2
		var reward: Variant = ""
		if int(o["reward"]) > 0:
			reward = UiKit.chip("$%s" % thousands(int(o["reward"])), GOOD if done else ACCENT, "Reward")
		UiKit.row(t, [mark, cell, reward], Callable(), "", WARN if now else Color(0, 0, 0, 0))
		if not done:
			current = false


## The Goals window's Story tab: the story goals in the order they came up,
## "Show me" where one sends the owner somewhere, and the story's choices.
func _fill_story(body: VBoxContainer, story: Array) -> void:
	if story.is_empty():
		_text(body, "No story goals yet. Talk to the people who work in your buildings (%s to walk, %s to talk)." % [Keys.short("walk_mode"), Keys.short("use")], DIM)
		return
	for line: Array in story:
		_text(body, "%s %s" % ["[done]" if line[1] else "[now]", line[0]], GOOD if line[1] else WARN)
		var targets: Array = line[2]
		if not targets.is_empty():
			var shows := HBoxContainer.new()
			body.add_child(shows)
			for t: GoalMark in targets:
				var pos := t.pos
				_button(shows, t.label, func() -> void:
					if rig.walking():
						rig.toggle_walk()
					rig.focus(pos), "Look at where this goal sends you.")
	var plot := Game.plot
	if plot.stage == 3 or plot.stage == 7:
		# The story's choices: the line or the hunt, and after the first day
		# of The Chase the search or the hunt. The hunt takes a second click.
		var lost := plot.stage == 7
		var row := HBoxContainer.new()
		body.add_child(row)
		if lost or not plot.quests.has("line"):
			_button(row, "Turn back and search" if lost else "Make peace", func() -> void:
				Game.plot.decide(true)
				_fill_window()).tooltip_text = "Fence the island in two at the edge of the park and leave a Livestock Feeder on the wild side. Then build nothing beyond the line." + (" The helicopter searches for the boy." if lost else "")
		var sure := _hunt_armed > Time.get_ticks_msec()
		var hunt := "Go on with The Chase" if lost or plot.flags.has("rachel") else "Hunt Moby"
		var tip := "He comes each morning until it is settled, and only the helicopter's gun hurts him. This cannot be taken back."
		if lost or plot.flags.has("rachel"):
			tip = "The helicopter hunts, and the search for Rachel's son is called off. This cannot be taken back."
		_button(row, "Click again to be sure" if sure else hunt, func() -> void:
			if _hunt_armed > Time.get_ticks_msec():
				_hunt_armed = 0
				Game.plot.decide(false)
			else:
				_hunt_armed = Time.get_ticks_msec() + 4000
			_fill_window()).tooltip_text = tip


## The owner's journal, newest entry first.
## Windows the owner opened indoors (Player.want_window), and getting up from
## the computer when its windows are closed or he has walked off.
func _update_desk() -> void:
	var pl := Game.player
	if pl == null:
		return
	if pl.want_window != "":
		var kind := pl.want_window
		pl.want_window = ""
		open_window(kind)
	if pl.at_desk and _window_kind == "":
		pl.at_desk = false
	elif not pl.at_desk and _window_kind == "office":
		_toggle_window("office")
	if not pl.at_desk:
		_from_office = false


## The owner's computer in his office at the headquarters (Interior._room_hq,
## Player.use_desk): the day at a glance and every window of the park.
var _from_office := false
const OFFICE_WINDOWS := ["park", "manager", "finances", "staff", "marketing", "feedback", "dinos", "research", "engineering", "goals", "journal", "awards", "notices"]


func _fill_office(body: VBoxContainer) -> void:
	_text(body, "Day %d. Cash %s, yesterday's operating profit %s." % [Game.day, dollars(Game.money), dollars(Game.last_profit)])
	if Advisor.park_open():
		_text(body, "%d guests in the park%s. Rating %s." % [Game.visitors.size(), ", closed to new arrivals" if Game.closed else "", "%.1f" % Game.rating if Game.has_rating() else "not known yet"])
	var earned := Achievements.earned.size()
	_text(body, "%d of %d achievements earned." % [earned, Achievements.roster.size()])
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	body.add_child(grid)
	for kind: String in OFFICE_WINDOWS:
		var b := _button(grid, WINDOW_TITLES[kind], func() -> void:
			_from_office = true
			open_window(kind))
		b.custom_minimum_size = Vector2(250, 34)
	_text(body, "Walk away or close this window to get up.", DIM)


## A row at the head of a window opened from the office computer, back to it.
func _office_back(body: VBoxContainer) -> void:
	var pl := Game.player
	if pl == null or not pl.at_desk or not _from_office or _window_kind == "office":
		return
	_button(body, "Back to the computer", func() -> void: open_window("office"))


func _fill_journal(body: VBoxContainer) -> void:
	var plot := Game.plot
	if plot == null or plot.journal.is_empty():
		if Game.reserve:
			_text(body, "Nothing found yet. Notes in the old outpost's buildings are kept here.", DIM)
			return
		_text(body, "Nothing written yet. Talk to the people who work in your buildings (%s to walk, %s to talk)." % [Keys.short("walk_mode"), Keys.short("use")], DIM)
		return
	for i in range(plot.journal.size() - 1, -1, -1):
		var e: Dictionary = plot.journal[i]
		var minutes := int(float(e["time"]) * 16.0 * 60.0) + 6 * 60
		var head := _text(body, "Day %d, %02d:%02d.  %s" % [int(e["day"]), minutes / 60, minutes % 60, String(e["title"])], ACCENT)
		head.add_theme_font_size_override("font_size", 14)
		_text(body, String(e["text"]))


## Everything posted this session, newest first; what the staff handled
## themselves (never shown on the screen) is dimmed.
## Notices opened by a click in the Notifications window (by day, time and text).
var _notice_open := {}

func _fill_notices(body: VBoxContainer) -> void:
	if Game.notices.is_empty():
		_text(body, "Nothing has been reported yet.", DIM)
		return
	# One row each (2026-12-12): who or what kind, when, and the first sentence.
	# A click opens the whole message. Dimmed rows were handled by the staff.
	var glyphs := {"info": ["info", DIM], "good": ["check", GOOD], "warn": ["alert", WARN], "alert": ["alert", BAD]}
	var t := UiKit.table(body, [["", 24], ["When", 98], ["", 0]], false)
	var last_day := -1
	for i in range(Game.notices.size() - 1, -1, -1):
		var n: Dictionary = Game.notices[i]
		var kind := String(n["kind"])
		var minutes := int(float(n["time"]) * 16.0 * 60.0) + 6 * 60
		var key := "%d|%.5f|%s" % [int(n["day"]), float(n["time"]), String(n["text"]).left(40)]
		var open := bool(_notice_open.get(key, false))
		var icon := String(n.get("icon", ""))
		var mark: Control
		if Portrait.has(icon):
			mark = Portrait.new(icon, 22.0)
			mark.custom_minimum_size = Vector2(22, 22)
		else:
			var g: Array = glyphs.get(kind, glyphs["info"])
			mark = UiKit.glyph(String(g[0]), g[1], 16)
		var text := String(n["text"])
		var who := String(n.get("from", ""))
		var cut := text.find(". ")
		var shown := text if open or cut < 0 else text.substr(0, cut + 1) + "  ..."
		var msg := Label.new()
		msg.text = (who + ": " if who != "" and open else "") + shown
		msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		msg.add_theme_color_override("font_color", MESSAGE_COLORS.get(kind, UiKit.TEXT) if not bool(n["minor"]) else DIM)
		var when := "%02d:%02d" % [minutes / 60, minutes % 60]
		if int(n["day"]) != last_day:
			when = "Day %d  %s" % [int(n["day"]), when]
			last_day = int(n["day"])
		var stripe := BAD if kind == "alert" else (WARN if kind == "warn" else Color(0, 0, 0, 0))
		UiKit.row(t, [mark, [when, DIM], msg], func() -> void:
			_notice_open[key] = not open
			_fill_window(), (who + "\n" if who != "" else "") + ("Click to open." if cut >= 0 and not open else ""), stripe)
	UiKit.note(body, "Newest first. Dimmed lines were handled by your staff and did not pop up. Click a line to read all of it.")


func _update_info() -> void:
	var obj: Object = Game.selected
	if _name_edit.visible and obj != _name_for:
		_end_rename(true)
		return
	_name_button.visible = is_instance_valid(obj) and obj is Dinosaur and not _name_edit.visible
	if obj == null or not is_instance_valid(obj) or (obj is Nest and not (obj as Nest).exists()):
		_info.visible = false
		return
	_info.visible = true
	_hold_height(_info_body)
	_clear(_info_body)
	# Fitted after the held height is let go (see _hold_height): fitted while it
	# was held, the panel kept the old rows' height and cut the new ones short.
	if not get_tree().process_frame.is_connected(_fit_info):
		get_tree().process_frame.connect(_fit_info, CONNECT_ONE_SHOT)
	var body := _info_body
	if obj is Dinosaur:
		var d := obj as Dinosaur
		_info_title.text = d.display_name
		var kind := "%s %s" % [DinoRoutine.TRAITS[d.routine.temperament], d.data["diet"]]
		Readout.line(body, kind + (", " + d.default_name() if d.custom_name != "" else ""), String(d.data.get("desc", "")), DIM)
		if d.dead:
			_text(body, "Dead: %s" % d.cause_of_death, BAD)
			if d.meat > Carcass.GONE:
				_bar(body, "Meat left", d.meat_share())
				_text(body, "About %d kg of meat left." % roundi(Carcass.meat_on(d)), DIM)
			return
		if Game.reserve:
			_fill_wild_dino(body, d)
			return
		_fill_dino(body, d)
	elif obj is Stock:
		_fill_stock(body, obj as Stock)
	elif obj is Visitor:
		_fill_visitor(body, obj as Visitor)
	elif obj is Cleaner:
		var c := obj as Cleaner
		_info_title.text = c.display_name
		_text(body, "Cleaner from the Cleaning Hut", DIM)
		_text(body, c.status)
		_text(body, "Litter swept up: %d bags" % roundi(c.swept * 3.0))
	elif obj is StaffWalker:
		var w := obj as StaffWalker
		_info_title.text = w.display_name
		if w is Commuter:
			_text(body, "%s, off duty. %s" % [(w as Commuter).job, (w as Commuter).lives()], DIM)
		else:
			_text(body, "From the %s" % w.home.display_name() if is_instance_valid(w.home) else "Staff", DIM)
		_text(body, w.status)
		if w is Gardener:
			_text(body, "Grass blocks mowed: %d, gardens tended: %d" % [(w as Gardener).mowed, (w as Gardener).tended])
		elif w is Surveyor:
			_text(body, "Guests asked about their visit: %d" % (w as Surveyor).surveyed)
		elif w is Guard:
			_text(body, "Guests kept calm in a scare: %d, given first aid: %d, scenes settled: %d" % [(w as Guard).calmed, (w as Guard).aided, (w as Guard).settled])
	elif obj is Vehicle:
		var j := obj as Vehicle
		_info_title.text = {"ranger": "Ranger jeep", "maintenance": "Maintenance truck", "tour": "Safari tour jeep", "bus": "Park bus"}.get(j.kind, "Vehicle")
		_text(body, j.status)
		_take_button(body, j)
	elif obj is Medic or obj is Helicopter:
		_info_title.text = obj.display_title()
		for line: String in obj.lines():
			if line != "":
				_text(body, line)
		_take_button(body, obj as Node3D)
	elif obj is Building:
		_fill_building(body, obj as Building)
	elif obj is FencePart:
		_fill_fence(body, obj as FencePart)
	elif obj is Nest:
		_fill_nest(body, obj as Nest)
	if obj is Vehicle or obj is Cleaner or obj is Medic or obj is Helicopter:
		var boost := Player.boost_left(obj)
		if boost > 0.0:
			_text(body, "Spurred on by a word from you: working %d%% faster for %s" % [roundi((Player.BOOST - 1.0) * 100.0), _park_hours(boost)], GOOD)


## A park's dinosaur: its key figures, what it is doing, its needs as bars
## and what troubles it. Explanations are in the tooltips.
func _fill_dino(body: VBoxContainer, d: Dinosaur) -> void:
	var eats := "%d kg of plants a day." % roundi(d.food_per_day())
	if d.fishes():
		eats = "%d kg a day: half fish it catches, half goats and pigs." % roundi(d.food_per_day())
	elif d.is_carnivore():
		eats = "%d kg of meat a day (a goat is %d kg, a pig %d)." % [roundi(d.food_per_day()), roundi(float(Stock.KINDS["goat"]["meat"])), roundi(float(Stock.KINDS["pig"]["meat"]))]
	var stage := "Adult" if d.growth >= 1.0 else "Juvenile, %d%% grown" % int(d.growth * 100.0)
	Readout.stats(body, [
		_age_stat(d, stage),
		["Sex", "Male" if d.male else "Female"],
		["Weight", Dinosaur.weight_text(d.weight_kg()), UiKit.TEXT, "%s Genome %d%% complete." % [d.traits_text(), int(d.genome * 100.0)]],
		["Eats", "%d kg" % roundi(d.food_per_day()), UiKit.TEXT, eats],
	])
	var doing := d.state_name()
	var friend := ""
	if d.routine.familiar >= 0 and d.state != Dinosaur.State.GREET:
		friend = "%s #%d" % [d.data["name"], d.routine.familiar]
		for o: Dinosaur in Game.dinosaurs:
			if o.species == d.species and o.number == d.routine.familiar:
				friend = o.display_name
		friend = "Recognizes %s." % friend
	Readout.line(body, doing, friend)
	if d.loose:
		_text(body, "LOOSE IN THE PARK", BAD)
	if d.sick:
		_text(body, "Sick: needs a ranger", WARN)
	Readout.bars(body, [["Health", d.health], ["Fed", 1.0 - d.hunger], ["Watered", 1.0 - d.thirst], ["Comfort", d.comfort]])
	if d.needs_high_fence():
		Readout.line(body, "Needs high-security fences", "Ordinary fence will not hold it.", WARN if d.in_weak_pen() else DIM, 13)
	for note in d.comfort_notes():
		_text(body, "- " + note, WARN)
	var e := Exhibit.of_dino(d, Exhibit.Preview.new())
	if e != null and not e.on_display:
		Readout.line(body, "In a holding pen", Exhibit.HOLDING, DIM)
	elif e != null:
		var draw := roundi((e.draw() - 1.0) * 100.0)
		var weak := e.weakest()
		var why := "%s: %s" % [Exhibit.SCORE_NAMES[weak], e.cause(weak)] if weak != "" and e.score(weak) < 0.75 else "Click its fence for the exhibit's scores."
		Readout.line(body, "Exhibit %.1f / 10%s" % [e.mark, "" if draw == 0 else ", draws %s%d%% guests" % ["+" if draw > 0 else "", draw]], why,
			GOOD if e.mark >= 8.8 else (WARN if e.mark < 6.0 else UiKit.TEXT))
	if d.fishes() and Game.fishery != null:
		_text(body, Game.fishery.near_text(d.cell(), 40), WARN if d.fish_poor > 0.0 else DIM)
	_dino_family(body, d)
	var row := HBoxContainer.new()
	body.add_child(row)
	_button(row, "Follow", func() -> void: Game.follow_requested.emit(d), "Keep the camera on this dinosaur.")
	if d.state == Dinosaur.State.SLEEP:
		var heli := Game.medical.has_helicopter()
		_button(row, "Move  $%d" % Game.MOVE_COST, func() -> void: build_tool.start_move(d),
			"Airlift this sleeping dinosaur to a spot you right-click." if heli else BuildTool.NO_HELICOPTER).disabled = not heli
	else:
		_button(row, "Tranquilize", func() -> void: Game.staff.request_tranq(d), "Send a ranger to put it to sleep, so it can be moved.")
	_spay_button(row, d)
	var row2 := HBoxContainer.new()
	body.add_child(row2)
	_dino_sell_button(row2, d)


func _sale_key(d: Dinosaur) -> String:
	return "dino:%d" % d.get_instance_id()


## Sell a park's dinosaur (the inspector's and the Dinosaurs window's list).
func _dino_sell_button(row: HBoxContainer, d: Dinosaur, compact := false) -> void:
	_sell_button(row, _sale_key(d), Game.sale_price(d.species), Game.research.sell_problem(d),
		"Sell %s for a tenth of %s egg's price. %s leaves the park for good." % ["him" if d.male else "her", "his" if d.male else "her", "He" if d.male else "She"],
		func() -> void:
			if build_tool.move_target == d:
				build_tool.move_target = null
				build_tool.set_tool("select")
			Game.research.sell(d), compact)


func _sale_pending(key: String) -> bool:
	return _sell_armed == key and _sell_armed_until > Time.get_ticks_msec()


## A Sell button that takes a second click within a few seconds, so one slip
## doesn't sell an animal (the inspector's, the hatchery's and the list's).
## `key` names what it sells, so only that button waits for the second
## click. `compact` (in a table): "Sell" and "Sure?", the price in the tip.
func _sell_button(row: HBoxContainer, key: String, price: int, problem: String, tip: String, sell: Callable, compact := false) -> void:
	var sure := _sale_pending(key)
	var text := "Sell  $%s" % thousands(price)
	if compact:
		text = "Sure?" if sure else "Sell"
		tip = "$%s. %s" % [thousands(price), tip]
	elif sure:
		text = "Click again to sell"
	var b := _button(row, text, func() -> void:
		if _sale_pending(key):
			_sell_armed = ""
			sell.call()
		else:
			_sell_armed = key
			_sell_armed_until = Time.get_ticks_msec() + 4000
		_update_info()
		if _window_kind == "dinos":
			_fill_window(), problem if problem != "" else tip + (" Click again to sell." if sure else ""))
	b.disabled = problem != ""
	if sure:
		b.add_theme_color_override("font_color", WARN)


## A nest of eggs in a park (Matt, 2026-12-13: "Let the player move/sell eggs
## in exhibits"): what it is, when it hatches, and Move and Sell.
func _fill_nest(body: VBoxContainer, nest: Nest) -> void:
	_info_title.text = nest.title()
	var w := Game.wildlife
	var n := nest.eggs()
	var left := float(nest.data["left"])
	Readout.stats(body, [
		["Eggs", str(n)],
		["Hatch in", "under a day" if left < 1.0 else "%d day%s" % [roundi(left), "" if roundi(left) == 1 else "s"]],
	])
	var mom := w.by_number(int(nest.data["mother"]))
	if mom != null and not mom.dead:
		_text(body, "Laid by %s." % mom.display_name, DIM)
	var r := Game.map.region_of(nest.cell())
	if Game.map.is_exhibit(r):
		_text(body, "In %s." % Game.map.exhibit_name(r), DIM)
	else:
		_text(body, "Outside any exhibit: rangers take the eggs to the hatchery when they hatch.", WARN)
	if not Game.has(&"money"):
		return
	var row := HBoxContainer.new()
	body.add_child(row)
	_nest_move_button(row, nest)
	_nest_sell_button(row, nest)


## Move a nest (the inspector's and the Dinosaurs window's list).
func _nest_move_button(row: HBoxContainer, nest: Nest, compact := false) -> void:
	_button(row, "Move" if compact else "Move  $%d" % Game.MOVE_COST, func() -> void:
		Game.select(nest)
		build_tool.start_move(nest)
		rig.focus(nest.position())
		if _window_kind == "dinos":
			_toggle_window("dinos"),
		"Move the nest to a spot you right-click, for $%d: another exhibit or a holding pen. Its parents stay behind." % Game.MOVE_COST)


func _nest_sale_key(nest: Nest) -> String:
	return "nest:%d:%d:%d" % [int(nest.data["mother"]), roundi(float(nest.data["x"]) * 10.0), roundi(float(nest.data["z"]) * 10.0)]


## Sell a nest (the inspector's and the Dinosaurs window's list).
func _nest_sell_button(row: HBoxContainer, nest: Nest, compact := false) -> void:
	var n := nest.eggs()
	var key := _nest_sale_key(nest)
	_sell_button(row, key, Game.sale_price(nest.species()) * n, "",
		"Sell the %d egg%s for a tenth of an egg's price each." % [n, "" if n == 1 else "s"],
		func() -> void: Game.research.sell_nest(nest), compact)


## Age against its natural lifespan, the same row in a park and a reserve.
func _age_stat(d: Dinosaur, stage: String) -> Array:
	var tip := "%s, %d days old. Lives about %d days." % [stage, int(d.age), roundi(d.lifespan())]
	if d.genome < 1.0:
		tip += " Its genome was %d%% complete when it hatched, which shortened its life: %d days with a whole one." % [int(d.genome * 100.0), roundi(Wildlife.life_days(d))]
	return ["Age", "%d / %d d" % [int(d.age), roundi(d.lifespan())], WARN if d.age > d.lifespan() * 0.9 else UiKit.TEXT, tip]


## Its parents, and for a grown female what stands between her and her next
## clutch, or when she lays (a park's and a reserve's dinosaurs alike).
func _dino_family(body: VBoxContainer, d: Dinosaur) -> void:
	var w := Game.wildlife
	var dam := w.by_number(d.mother) if d.mother >= 0 else null
	var dad := w.by_number(d.sire) if d.sire >= 0 else null
	if d.mother >= 0 or d.sire >= 0:
		_text(body, "Hatched here. Mother %s, father %s." % [dam.display_name if dam != null and not dam.dead else "dead", dad.display_name if dad != null and not dad.dead else "dead or unknown"], DIM)
	if d.sterile:
		_text(body, "%s: cannot breed." % d.spay_word().capitalize(), DIM)
	elif d.spay_wanted:
		_text(body, "A ranger is coming to %s %s." % ["neuter" if d.male else "spay", "him" if d.male else "her"], DIM)
	elif d.growth >= 1.0 and not d.male:
		var block := w.breeding_block(d)
		if block != "":
			_text(body, block + ".", DIM)
		else:
			var left := Breeding.days_left(d, float(Wildlife.ECO[d.species]["breed"]))
			_text(body, "Lays her next eggs in about %s." % ("a day" if left < 1.5 else "%d days" % roundi(left)), GOOD)
	var nest := w.nest_of(d.number)
	if not nest.is_empty():
		var hatch := float(nest["left"])
		_text(body, "Her nest of %d egg%s hatches in %s." % [int(nest["eggs"]), "" if int(nest["eggs"]) == 1 else "s", "under a day" if hatch < 1.0 else "about %d days" % roundi(hatch)], GOOD)


## Spay or neuter (where the park has staff): the inspector's and, `compact`,
## the Dinosaurs window's list (Matt, 2026-12-13), with the price in the tip
## there. One click and no taking it back (Matt, same day: no "Keep" undo):
## once a ranger is sent the button is gone.
func _spay_button(row: HBoxContainer, d: Dinosaur, compact := false) -> void:
	if d.sterile or d.spay_wanted or not Game.has(&"staff"):
		return
	var verb := "Neuter" if d.male else "Spay"
	var cost := Game.spay_cost(d.species)
	_button(row, verb if compact else "%s  $%d" % [verb, cost], func() -> void:
		Game.staff.request_spay(d)
		_update_info()
		if _window_kind == "dinos":
			_fill_window(),
		"%sSend a ranger to %s %s so %s never breeds. It cannot be undone. Dinosaurs in a park breed when a grown female and male share an exhibit with room for young." % [
			"$%s. " % thousands(cost) if compact else "", verb.to_lower(), "him" if d.male else "her", "he" if d.male else "she"])


## A dinosaur in a nature reserve: no exhibit, no rangers. Its herd, its age
## against its lifespan, and for a female what stands between her and a clutch.
func _fill_wild_dino(body: VBoxContainer, d: Dinosaur) -> void:
	var eats := "%d kg of plants a day." % roundi(d.food_per_day())
	if d.fishes():
		eats = "%d kg of fish and meat a day." % roundi(d.food_per_day())
	elif d.is_carnivore():
		eats = "%d kg of meat a day." % roundi(d.food_per_day())
	var stage := "Adult" if d.growth >= 1.0 else "Young, %d%% grown" % int(d.growth * 100.0)
	Readout.stats(body, [
		["Sex", "Male" if d.male else "Female"],
		_age_stat(d, stage),
		["Weight", Dinosaur.weight_text(d.weight_kg()), UiKit.TEXT, d.traits_text()],
		["Kills", str(d.kills), UiKit.TEXT, eats],
	])
	Readout.line(body, d.state_name())
	Readout.bars(body, [["Health", d.health], ["Fed", 1.0 - d.hunger], ["Watered", 1.0 - d.thirst], ["Comfort", d.comfort]])
	for note in d.comfort_notes():
		_text(body, "- " + note, WARN)
	var w := Game.wildlife
	var group := Wildlife.group_word(d.species)
	var b := w.band_of(d)
	if not b.is_empty():
		_text(body, "%s of %d (%d grown males, %d grown females)" % [group.capitalize(), (b["members"] as Array).size(), int(b["males"]), int(b["females"])], DIM)
	_dino_family(body, d)
	if d.growth >= 1.0 and d.male and d.is_carnivore():
		if d.beaten > 0.0:
			_text(body, "Beaten by a rival. He keeps his head down for now.", WARN)
		elif d.wins > 0:
			_text(body, "Has won %d fight%s." % [d.wins, "" if d.wins == 1 else "s"], DIM)
	if d.fishes() and Game.fishery != null:
		_text(body, Game.fishery.near_text(d.cell(), 60), WARN if d.fish_poor > 0.0 else DIM)
	var row := HBoxContainer.new()
	body.add_child(row)
	_button(row, "Follow", func() -> void: Game.follow_requested.emit(d), "Keep the camera on this dinosaur.")


## "Drive it yourself" on a vehicle or a paramedic's or security buggy, "Fly
## it yourself" on a helicopter: the owner takes the controls
## (`Player.take_controls`).
func _take_button(body: VBoxContainer, v: Node3D) -> void:
	var fly := v is Helicopter
	if v.pilot != null:
		if not fly:
			_text(body, "You are driving it.", GOOD)
		return
	var go := func() -> void:
		if not is_instance_valid(v) or not v.can_take():
			return
		if not rig.walking():
			rig.toggle_walk()
		Game.player.take_controls(v)
	if not fly:
		_button(body, "Drive it yourself", go, "Take the wheel, and do its work yourself if you like (%s). The driver rides along and goes on with the job when you get out." % Keys.short("drive"))
		return
	var b := _button(body, "Fly it yourself", go, "Take the controls to see the park from above or do its work yourself (%s). The pilot points out calls. %s lets the pilot fly one." % [Keys.short("drive"), Keys.short("hand_call")])
	b.disabled = not v.can_take()
	if b.disabled:
		b.tooltip_text = "It is out on a call: wait until it is back on its pad."


func _fill_visitor(body: VBoxContainer, v: Visitor) -> void:
	_info_title.text = v.display_name
	var since := "today" if v.arrived_day == Game.day else "since Day %d" % v.arrived_day
	Readout.line(body, "%s, %s%s" % [v.age_group, v.origin.to_lower(), (", " + Taste.one(v.taste)) if v.taste != "" else ""],
		"In the park %s.%s" % [since, ("\n" + Taste.desc(v.taste)) if v.taste != "" else ""], DIM)
	var spent_bits: Array[String] = []
	for k: String in v.spent:
		if int(v.spent[k]) > 0:
			spent_bits.append("%s $%d" % [k.to_lower(), v.spent[k]])
	var mood: Array[String] = []
	for p in Game.PARTS:
		var val := float(v.parts.get(p, 0.0)) * 5.0
		if absf(val) >= 0.05:
			mood.append("%s %+.1f" % [p, val])
	var stars := v.happiness * 5.0
	var leaves := "%d night%s" % [v.nights_left(), "" if v.nights_left() == 1 else "s"] if v.staying else _park_hours(v.time_left())
	Readout.stats(body, [
		["Stars", "%.1f" % stars, GOOD if stars >= 3.5 else (WARN if stars >= 2.0 else BAD), "Stars from: " + (", ".join(mood) if not mood.is_empty() else "nothing yet")],
		["Cash", "$%d" % v.cash, UiKit.TEXT, "$%d left of $%d brought." % [v.cash, v.budget]],
		["Spent", "$%d" % v.total_spent(), UiKit.TEXT, ", ".join(spent_bits) if not spent_bits.is_empty() else "Nothing yet."],
		["Leaves in", leaves, UiKit.TEXT, "Booked at the resort." if v.staying else "When he plans to head home."],
	])
	Readout.line(body, v.state_name())
	if v.emergency != "" and Game.medical != null:
		_text(body, Game.medical.case_text(v), BAD)
	if v.met_owner:
		_text(body, "Has met you, the park owner.", GOOD)
	Readout.bars(body, [["Happiness", v.happiness], ["Excitement", minf(v.excitement, 1.0)], ["Fed", 1.0 - v.hunger],
		["Hydrated", 1.0 - v.thirst], ["Energy", v.energy], ["Comfort", 1.0 - v.bladder]])
	if v.party != null and v.party.size() > 1:
		Readout.line(body, "With %s%s" % [v.party.label(), ", leading the way" if v.party.leader == v else ""], "", DIM, 13)
		var row := HFlowContainer.new()
		body.add_child(row)
		for m in v.party.members:
			if m == v or not is_instance_valid(m) or m.dead:
				continue
			var pick := func() -> void:
				if is_instance_valid(m) and not m.dead:
					Game.select(m)
			_button(row, m.first_name, pick, "%s (%s)" % [m.display_name, m.age_group.to_lower()])
	if v.staying:
		Readout.line(body, "Staying at the %s: %d night%s booked" % [v.room.display_name() if is_instance_valid(v.room) else "resort", v.nights, "" if v.nights == 1 else "s"],
			"Why %d night%s:\n%s" % [v.nights, "" if v.nights == 1 else "s", "\n".join(v.stay_reasons)], GOOD, 13)
	var fav := v.favorite_species()
	var seen: Array[String] = []
	for sp in v.species_seen():
		seen.append(String(Game.SPECIES[sp]["name"]))
	Readout.line(body, "Seen: %s" % (", ".join(seen) if not seen.is_empty() else "no dinosaurs yet"),
		"Favorite dinosaur: %s." % Game.SPECIES[fav]["name"] if fav != "" else "", DIM, 13)
	if not v.thoughts.is_empty():
		UiKit.section(body, "Thinking")
	for key: String in v.thoughts:
		var t := _text(body, "\"%s\"" % Game.thought_text(key), GOOD if Game.thought_is_good(key) else BAD)
		t.add_theme_font_size_override("font_size", 13)


## Game-seconds as park hours (a 240-second day is the park's 16 open hours).
func _park_hours(seconds: float) -> String:
	var hours := seconds / Game.DAY_LENGTH * 16.0
	if hours < 1.0:
		return "%d min" % maxi(5, roundi(hours * 60.0 / 5.0) * 5)
	if hours >= 16.0:
		return "%.1f days" % (hours / 16.0)
	return "%d h" % roundi(hours)


## A dinosaur's age in game days.
static func age_text(days: float) -> String:
	var n := maxi(0, floori(days))
	return "%d day%s" % [n, "" if n == 1 else "s"]


static func price_step(fair: int) -> int:
	return 1 if fair < 20 else (5 if fair < 200 else 10)


## A clicked fence section: its health, what it closes off, the state of
## each exhibit's whole fence (with an upgrade for the sections still
## ordinary), and the line of fence it belongs to.
func _fill_fence(body: VBoxContainer, f: FencePart) -> void:
	if not f.exists():
		Game.select(null)
		return
	var map := Game.map
	var high := f.kind() == ParkMap.FENCE_HIGH
	_info_title.text = String(ParkMap.FENCE_TYPES[f.kind()]["name"])
	if f.standing():
		_bar(body, "Health", f.health())
		if map.damaged.has(f.edge):
			_text(body, "Damaged: a mechanic or ranger will patch it up.", WARN)
	else:
		_text(body, "Destroyed: waiting for a mechanic or ranger to rebuild it.", BAD)
	# What it closes off.
	var sides := f.sides()
	var exhibits := f.exhibits()
	if not f.standing():
		_text(body, "While it is down, the area behind it is open.", BAD)
	elif exhibits.size() == 2:
		_text(body, "Divides two exhibits: it is part of both fences.", GOOD)
	elif exhibits.size() == 1:
		_text(body, "Part of an exhibit's fence.", GOOD)
	elif not f.on_ground():
		# In water or with a building across it: no animal can stand beside
		# it, so it is not a gap (it used to read as "Incomplete").
		_text(body, "Stands in water or against a building, where no animal can walk: it does not close off an exhibit by itself.", DIM)
	elif sides[0] == sides[1]:
		_text(body, "Incomplete: the ground is open on both sides, so animals can walk around it. Close the gap to make an exhibit.", WARN)
	else:
		_text(body, "Separates two open areas: it does not close off an exhibit.", DIM)
	for r in exhibits:
		_fence_exhibit(body, r)
	# The line of fence as a whole.
	var line := FencePart.survey(f.run())
	_text(body, "This fence line: %d sections, %d high-security%s%s." % [line["sections"], line["high"],
		", %d damaged" % line["damaged"] if int(line["damaged"]) > 0 else "",
		", %d destroyed" % line["destroyed"] if int(line["destroyed"]) > 0 else ""], DIM)
	if exhibits.is_empty():
		var todo: Array[Vector3i] = line["to_upgrade"]
		if not todo.is_empty() and Game.research.is_unlocked("high_fence"):
			var b := _button(body, "Upgrade this fence line: %d sections, $%s" % [todo.size(), thousands(int(line["cost"]))],
				func() -> void: FencePart.upgrade(todo); _update_info(),
				"Rebuild every ordinary section of this line as high-security fence ($%d a section)." % BuildTool.upgrade_cost())
			b.disabled = int(line["cost"]) > Game.money


## An exhibit as something to visit (Exhibit): its mark, the four scores and
## what holds the weakest back. `brief` (an animal's inspector): mark and cause only.
func _exhibit_card(body: VBoxContainer, e: Exhibit, brief: bool) -> void:
	if e == null:
		return
	if not e.on_display:
		_text(body, "A holding pen: out of the guests' sight", DIM)
		_text(body, Exhibit.HOLDING, DIM)
		if not brief:
			_bar(body, String(Exhibit.SCORE_NAMES["welfare"]), e.welfare)
		return
	var draw := roundi((e.draw() - 1.0) * 100.0)
	_text(body, "As an exhibit: %.1f / 10%s" % [e.mark, "" if draw == 0 else " (draws %s%d%% guests)" % ["+" if draw > 0 else "", draw]],
		GOOD if e.mark >= 8.8 else (WARN if e.mark < 6.0 else UiKit.TEXT))
	if not brief:
		for key in Exhibit.SCORES:
			_bar(body, String(Exhibit.SCORE_NAMES[key]), e.score(key))
		if not e.watched:
			_text(body, "No guests have looked in yet: Visibility is an estimate from the paths.", DIM)
	var weak := e.weakest()
	if weak != "" and e.score(weak) < 0.75:
		_text(body, "%s: %s" % [Exhibit.SCORE_NAMES[weak], e.cause(weak)], DIM)


## One exhibit's fence: its size, animals, soundness and the upgrade price.
func _fence_exhibit(body: VBoxContainer, r: int) -> void:
	var map := Game.map
	var fence := map.region_fence(r)
	var s := FencePart.survey(fence)
	var head := _text(body, "%s, %d tiles" % [map.exhibit_name(r), map.region_size(r)])
	head.add_theme_font_size_override("font_size", 16)
	var parts: Array[String] = ["%d sections" % s["sections"]]
	parts.append("all high-security" if int(s["high"]) == int(s["sections"]) else "%d high-security, %d ordinary" % [s["high"], s["sections"] - s["high"]])
	if int(s["damaged"]) > 0:
		parts.append("%d damaged" % s["damaged"])
	_text(body, "  Fence: " + ", ".join(parts) + ".", WARN if int(s["damaged"]) > 0 else DIM)
	_exhibit_card(body, Exhibit.of(r, Exhibit.Preview.new()), false)
	var big := false
	for d in map.region_dinosaurs(r):
		big = big or d.needs_high_fence()
	var todo: Array[Vector3i] = s["to_upgrade"]
	if big and not todo.is_empty():
		_text(body, "  Holds animals that break ordinary fence: upgrade it.", BAD)
	if todo.is_empty():
		return
	if not Game.research.is_unlocked("high_fence"):
		_text(body, "  High-security fence needs the %s project." % Game.TECH[Game.tech_for("high_fence")]["name"], DIM)
		return
	var b := _button(body, "Upgrade to high-security: %d sections, $%s" % [todo.size(), thousands(int(s["cost"]))],
		func() -> void: FencePart.upgrade(todo); _update_info(),
		"Rebuild this exhibit's ordinary fence sections as high-security fence ($%d a section). Sections already high-security, including any it shares with a neighboring exhibit, cost nothing." % BuildTool.upgrade_cost())
	b.disabled = int(s["cost"]) > Game.money


func _fill_stock(body: VBoxContainer, a: Stock) -> void:
	_info_title.text = a.display_name
	var stock := Game.livestock
	_text(body, "%s. %s." % [a.title(), "Born in the park" if a.born else ("Released by hand" if a.by_hand or (Game.reserve and a.feeder == null) else "Let out by a Livestock Feeder")], DIM)
	_text(body, a.state_name(), BAD if a.dead else UiKit.TEXT)
	if a.dead:
		_text(body, "About %d kg of meat left." % roundi(maxf(0.0, a.meat)), DIM)
		# Causes read "died of thirst", "starved", "shot", "killed by ...".
		var why := a.cause
		_text(body, ("It %s." if why.begins_with("died") or why == "starved" else "It was %s.") % why, DIM)
		return
	_bar(body, "Health", a.health)
	if a.mother != null and is_instance_valid(a.mother) and not a.mother.dead:
		_text(body, "Suckled by %s: it needs no grass or water of its own yet." % a.mother.display_name, DIM)
	else:
		_bar(body, "Food", 1.0 - a.hunger)
		_bar(body, "Water", 1.0 - a.thirst)
		if a.dry:
			_text(body, "No water it can walk to: it drinks from ponds and lakes.", BAD)
		elif a.hunger > Stock.SEEK_GRASS and stock.pasture(a.cell()) < 0.08:
			_text(body, "The ground here is eaten bare.", WARN)
	var days := maxi(0, floori(a.age))
	_text(body, "%s in the park. %s" % ["Less than a day" if days == 0 else "%d day%s" % [days, "" if days == 1 else "s"],
		"Old." if a.age > a.life - 1.5 else ("Full grown." if a.growth >= 1.0 else "%d%% grown." % int(a.growth * 100.0))], DIM)
	var kin: String = a.data["plural"]
	_text(body, "Alone: no other %s nearby." % kin if a.herd <= 1 else "In a herd of %s %s." % ["%d or more" % a.herd if a.herd > Stock.HERD_SEEN else str(a.herd), kin], DIM)
	var note := a.breeding_note()
	if note != "":
		_text(body, note, DIM if note.begins_with("Will have") else WARN)
	_text(body, "A carnivore gets %d kg of meat from it. The park has %d %s." % [roundi(a.full_meat()), stock.count(a.kind), kin], DIM)
	if stock.is_wild(a):
		var to := stock.best_exhibit()
		if Game.staff != null and Game.staff.catching(a):
			_text(body, "Wild. Rangers are coming for it.", DIM)
		elif Game.staff == null or Game.staff.ranger_count() == 0:
			_text(body, "Wild: it lives outside any enclosure. Rangers could catch it for the carnivores, but the park employs none.", DIM)
		elif to < 0:
			_text(body, "Wild: it lives outside any enclosure. There is no carnivores' enclosure to take it to.", DIM)
		else:
			_text(body, "Wild: it lives outside any enclosure.", DIM)
			_button(body, "Have rangers catch it", func() -> void: Game.staff.request_catch(a); _update_info(),
				"Rangers fetch it and let it out in the %s. Free. They also fetch wild ones unasked when a carnivores' enclosure runs low." % Game.map.exhibit_name(to))
	_button(body, "Follow", func() -> void: Game.follow_requested.emit(a), "Keep the camera on this animal.")


func _fill_building(body: VBoxContainer, b: Building) -> void:
	_info_title.text = b.display_name()
	var desc := String(b.data["desc"])
	var first := desc.get_slice(". ", 0).trim_suffix(".") + "."
	Readout.line(body, first, desc if first != desc else "", DIM, 13)
	# Key figures first.
	var kind_key: String = b.data.get("kind", "")
	var chips: Array = []
	var running := "Upkeep $%d a day" % b.daily_upkeep()
	if Game.staff.pays(b):
		running += ", plus %d %s at $%d each (Staff window)" % [Game.staff.employed(kind_key), Staff.role_name(kind_key).to_lower(), Staff.wage(kind_key)]
	elif b.data.has("salaries"):
		running += ", wages $%d" % int(b.data["salaries"])
	if b.is_priced():
		var ratio := float(b.price) / maxf(1.0, b.fair_price())
		var same := Game.count_buildings_of_type(b.type)
		chips.append(["Sold today", str(b.customers_today()), UiKit.TEXT, ("%d looked around and bought nothing today, %d were put off by the prices." % [b.looked_today(), b.refusals_today()]) if b.data.has("items") else "%d turned away by the price today." % b.refusals_today()])
		chips.append(["Taken today", "$%s" % thousands(b.income_today), UiKit.TEXT, "Takings since the morning."])
		chips.append(["Cost a day", "$%s" % thousands(b.daily_cost()), UiKit.TEXT, running + "."])
		if not b.days.is_empty():
			var pr := b.profit()
			chips.append(["Yesterday", ("+$" if pr > 0 else "$") + thousands(pr), GOOD if pr >= 0 else BAD, "Income less running cost, yesterday."])
	elif Game.staff.pays(b):
		chips.append(["Upkeep a day", "$%d" % b.daily_upkeep(), UiKit.TEXT, running + "."])
		chips.append(["Staff", "%d of %d" % [Game.staff.employed(kind_key), Game.staff.capacity(kind_key)], UiKit.TEXT, "%s employed. $%d a day each. Change it in the Staff window." % [Staff.role_name(kind_key), Staff.wage(kind_key)]])
	else:
		chips.append(["Upkeep a day", "$%d" % (b.daily_upkeep() + int(b.data.get("salaries", 0))), UiKit.TEXT, running + "."])
	if not chips.is_empty():
		Readout.stats(body, chips)
	if b.broken:
		_text(body, "BROKEN DOWN: guests can't use it", BAD)
		if Game.staff.count("maintenance") == 0:
			var fix := func() -> void:
				var one: Array[Building] = [b]
				Jobs.contract(one)
			_button(body, "Call a contractor  $%d" % Game.CONTRACTOR_COST, fix, "Pay an outside firm to fix it now. A Maintenance Workshop does this automatically and cheaper.")
		else:
			_text(body, "A mechanic will fix it soon.", DIM)
	if b.data.has("items"):
		_shop_items(body, b)
		_building_books(body, b)
	elif b.is_priced():
		var row := HBoxContainer.new()
		body.add_child(row)
		_label(row, "Price per night" if kind_key == "resort" else "Price").custom_minimum_size = Vector2(110, 0)
		var step := price_step(b.fair_price())
		var ratio := float(b.price) / maxf(1.0, b.fair_price())
		row.add_child(UiKit.stepper("$%d" % b.price, BAD if ratio > 1.3 else (WARN if ratio > 1.05 else GOOD),
			func() -> void:
				Game.set_type_price(b.type, maxi(0, b.price - step))
				_update_info(),
			func() -> void:
				Game.set_type_price(b.type, mini(b.fair_price() * 4, b.price + step))
				_update_info(),
			"Lower the price at every %s." % b.data["name"], "Raise the price at every %s." % b.data["name"]))
		var same := Game.count_buildings_of_type(b.type)
		var fair := _label(row, "fair $%d" % b.fair_price())
		fair.tooltip_text = "Guests think about $%d is fair. Tourists and happy guests pay more. Above about 130%% of fair most refuse, and that nicks the rating a little.%s" % [b.fair_price(),
			" The price applies to all %d of your %s buildings." % [same, b.data["name"]] if same > 1 else ""]
		fair.mouse_filter = Control.MOUSE_FILTER_STOP
		fair.add_theme_color_override("font_color", DIM)
		fair.add_theme_font_size_override("font_size", 13)
		fair.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fair.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_building_books(body, b)
	if Livestock.is_feeder(b) and Game.livestock != null:
		var stock := Game.livestock
		var wait := stock.next_release(b)
		var when := "Switched off." if not b.feeder_on else (("The island is full: it lets no more out." if Game.reserve else "The park is full of livestock: it lets no more out.") if stock.full() else "Walled in: no open ground beside it.")
		var lim := stock.limits(b)
		if b.feeder_on and stock.paused(b):
			when = "Paused: this enclosure has enough goats and pigs."
		if wait >= 0.0:
			when = "Next goat or pig in about %d park minutes." % maxi(1, roundi(wait / Game.DAY_LENGTH * 16.0 * 60.0))
		var when_tip := ""
		if b.feeder_on and lim.y > 0:
			when_tip = "It pauses itself at %d goats and pigs in this enclosure and starts again at %d or fewer." % [lim.y, lim.x]
		Readout.line(body, when, when_tip, DIM if b.feeder_on and (wait >= 0.0 or stock.paused(b)) else WARN)
		if Plot.is_offering(b):
			_text(body, "This feeder is the offering to Moby. Switching it off, moving it off his side or removing it breaks the peace.", WARN)
		_button(body, "Switch off" if b.feeder_on else "Switch on", func() -> void: b.feeder_on = not b.feeder_on; _update_info(),
			"On, it lets a goat or a pig out four times a day. In an enclosure it pauses when there are enough and restarts when they run low. In the open it never pauses. Off, it lets none out. Those already out stay.").size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		Readout.stats(body, [["Goats", str(stock.count("goat"))], ["Pigs", str(stock.count("pig"))], ["From here", str(stock.alive(b)), UiKit.TEXT, "Living animals this feeder let out."]])
		for c in Game.map.access_cells(b, "dino"):
			var r := Game.map.region_of(c)
			if Game.map.is_exhibit(r) and Livestock.demand(r) > 0.0:
				var have := Livestock.supply() * Livestock.feeders_in(r)
				var need := Livestock.demand(r)
				Readout.bars(body, [["Meat supplied", have / maxf(1.0, need), "This enclosure's carnivores need %d kg of meat a day. Its feeders supply about %d kg." % [roundi(need), roundi(have)], "%d / %d kg" % [roundi(have), roundi(need)]]], 1)
				break
	match b.data.get("kind", ""):
		"entrance":
			var slot := BuildTool.entrance_slot_of(b)
			_text(body, "Main entrance" if slot == 0 else "Second entrance", DIM)
			_button(body, "Move entrance  $%d" % Game.ENTRANCE_MOVE_COST, func() -> void: build_tool.set_tool("entrance", "2" if slot == 1 else ""), "Pick a new spot for this entrance.")
		"shop", "rest", "play":
			if not b.is_priced():
				_text(body, "Customers served: %d" % b.customers)
		"tour":
			_text(body, "Open, %d guests waiting" % b.queue.size() if b.tour_open else "Closed: needs tour track beside it (6+ tiles)", GOOD if b.tour_open else WARN)
		"dome_entrance":
			var dome := b.linked_dome()
			_text(body, "Leads to the %s" % dome.display_name() if dome != null else "No Viewing Dome within 30 tiles: pick Viewing Dome (Attractions), choose a place for a new entrance, then click a dome to join them", GOOD if dome != null else WARN)
		"dome":
			var linked := false
			for o in Game.buildings:
				if o.data.get("kind", "") == "dome_entrance" and o.linked_dome() == b:
					linked = true
			_text(body, "Reached by tunnel from a Dome Entrance" if linked else "No entrance within 30 tiles: pick Viewing Dome (Attractions), choose a place for an entrance beside a path, then click this dome", GOOD if linked else WARN)
		"bus_stop":
			var served := Game.staff.bus_route.has(b)
			_text(body, "%s, %d guests waiting" % [Game.staff.bus.names_at(b), b.queue.size()] if served else "Not served: needs a path and a road beside it, a Bus Depot, and at least two stops", GOOD if served else WARN)
			for line in Game.staff.bus.lines_at(b):
				_text(body, "Line %d: %d stops, %s" % [line.number, line.stops.size(), BusLines.every(line)], DIM)
		"resort":
			Readout.bars(body, [["Rooms booked", float(b.occupants.size()) / maxf(1.0, float(b.rooms())),
				"How guests decide: near the end of their day, happy guests may book (tourists far more than locals, fewer as the price rises). They stay 1 night, +1-2 if they loved the park, +1-2 for things they haven't seen yet, +1 for tourists, -1 per third over the fair price. Locals stay 1 night. Nobody stays more than 5 nights or longer than they can afford. The price changes how many book. Paying it does not sink the rating. A price well over fair puts a guest off and nicks the rating a little. Click a guest to see his reasons.",
				"%d / %d" % [b.occupants.size(), b.rooms()]]], 1)
			if b.staff_rooms > 0:
				_text(body, "Employees hold %d room%s free of charge. Build an Employee Lodge to get %s back." % [b.staff_rooms, "" if b.staff_rooms == 1 else "s", "it" if b.staff_rooms == 1 else "them"], WARN)
			for k in mini(b.occupants.size(), 8):
				var g := b.occupants[k]
				_text(body, "  %s: %d of %d nights left" % [g.display_name, g.nights_left(), g.nights], DIM)
			if b.occupants.size() > 8:
				_text(body, "  ...and %d more" % (b.occupants.size() - 8), DIM)
		"cleaning":
			var stats := Game.map.litter_stats()
			_text(body, "%d%% of path tiles are littered" % roundi(stats.y * 100.0), WARN if stats.y > 0.1 else GOOD)
			var can := Game.staff.cleaning_capacity()
			var guests := Game.visitors.size()
			_text(body, "Your %d cleaners keep the park clean for about %d guests (%d here now). Litter only appears beyond that." % [Game.staff.cleaners.size(), can, guests], WARN if guests > can else DIM)
			for c in Game.staff.cleaners:
				if c.home == b:
					_text(body, "  %s: %s" % [c.display_name, c.status], DIM)
		"lodge":
			_text(body, "Residents: %d of %d" % [b.residents, b.beds()], GOOD if b.residents > 0 else UiKit.TEXT)
			_text(body, "Rent: $%d a day ($%d each)" % [b.residents * Staff.LODGE_RENT, Staff.LODGE_RENT])
			var h := Game.staff.housing
			if int(h["hotel"]) > 0:
				_text(body, "%d more employees are in %d free hotel room%s." % [int(h["hotel"]), int(h["rooms"]), "" if int(h["rooms"]) == 1 else "s"], WARN)
			elif int(h["none"]) > 0:
				_text(body, "%d more employees have no bed in the park and cost $%s a day to bring over from the mainland." % [int(h["none"]), thousands(Game.staff.commute_cost())], WARN)
		"maintenance", "ranger":
			for v in Game.staff.vehicles:
				if v.home == b:
					_text(body, "  %s" % v.status, DIM)
		"landscaping":
			var grounds := Game.staff.grounds
			var share := grounds.untidy_share(Game.map, b.origin, Gardener.WORK_RADIUS)
			_text(body, "%d%% of the grass beside the paths within 80 m is overgrown." % roundi(share * 100.0), WARN if share > 0.1 else GOOD)
			for g in Game.staff.gardeners:
				if g.home == b:
					_text(body, "  %s: %s (mowed %d, gardens tended %d)" % [g.display_name, g.status, g.mowed, g.tended], DIM)
			for o in Game.buildings:
				if o.data.get("tend", false) and Vector2(o.origin - b.origin).length() <= Gardener.WORK_RADIUS:
					var care := grounds.care(o)
					_text(body, "  %s: %s" % [o.display_name(), "well kept" if care > 0.5 else ("needs tending" if care > 0.0 else "neglected")], GOOD if care > 0.5 else WARN)
		"guest_services":
			for s in Game.staff.surveyors:
				if s.home == b:
					_text(body, "  %s: %s (%d guests asked)" % [s.display_name, s.status, s.surveyed], DIM)
			_button(body, "Read the report", func() -> void: open_window("feedback"), "Open the Feedback window.")
		"security":
			for g in Game.staff.guards:
				if g.home == b:
					_text(body, "  %s: %s" % [g.display_name, g.status], DIM)
			if Game.security != null:
				for c in Game.security.carts:
					if c.home == b:
						_text(body, "  %s: %s" % [c.display_name, c.status], DIM)
				_text(body, "Thefts prevented: %d" % int(Game.security.kept.get(b, 0)), DIM)
			if Game.staff.capacity("security") > 0 and Game.staff.employed("security") == 0:
				_text(body, "No guards are employed. Hire them in the Staff window.", WARN)
		"hq":
			var m := Game.manager
			_text(body, "Park manager: %s" % m.ensure_name(), GOOD)
			for w in Game.staff.managers:
				_text(body, "  %s" % w.status, DIM)
			_text(body, "%d piece%s of advice at the moment." % [m.items.size(), "" if m.items.size() == 1 else "s"])
			_button(body, "Read the advice (%s)" % Keys.short("advice"), func() -> void: open_window("manager"), "Open the Manager window.")
	if BuildTool.faces_away(b):
		_text(body, "Faces away from the %s. Move it to turn it round." % BuildTool.faces(b.type), WARN)
	if b.data.get("kind", "") != "entrance" and not (Game.reserve and not Livestock.is_feeder(b)):
		_button(body, "Move  $%d" % BuildTool.move_cost(b), func() -> void: build_tool.start_relocate(b),
			"Pick it up and right-click where it should stand. It keeps its staff, its books and its guests' bookings.").size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


## The rating and its spread are always shown; the rest is the latest report
## by guest services (Staff.report): with one employee, the main points; with
## two or more, everything, more often.
func _fill_feedback(body: VBoxContainer) -> void:
	var n := Game.feedback.size()
	if n == 0:
		_text(body, "No guests have left yet. Their opinions will appear here.", DIM)
		return
	# The rating as stars and a chart of how the last guests rated the park
	# (2026-12-12: it was a paragraph and one line of counts).
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	body.add_child(head)
	var big := _label(head, "%.1f" % Game.rating)
	big.add_theme_font_size_override("font_size", 30)
	big.add_theme_color_override("font_color", ACCENT)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	head.add_child(col)
	col.add_child(UiKit.stars(roundi(Game.rating), 5, 18))
	UiKit.note(col, "Park rating: the stars the last %d guests to leave would give." % mini(n, 50))
	var counts := Game.star_counts()
	var hist: Array = []
	for k in range(4, -1, -1):
		hist.append({"label": "%d star%s" % [k + 1, "" if k == 0 else "s"], "value": float(counts[k]),
			"color": UiKit.need_color(float(k) / 4.0), "text": str(counts[k])})
	UiKit.hbars(body, hist, 0.0, 70, 40)
	var staff := Game.staff.employed("guest_services")
	var rep: Dictionary = Game.staff.report
	if staff == 0 or rep.is_empty():
		_text(body, "")
		if Game.staff.capacity("guest_services") > 0:
			_text(body, "Nobody works at your Guest Services Office: employ someone in the Staff window to find out why guests rate the park as they do.", WARN)
		else:
			_text(body, "Build a Guest Services Office (Staff category) to see why guests rate the park as they do. Its staff survey guests and write a report here.", WARN)
		return
	var at := float(rep["at"])
	var minutes := int(fposmod(at, 1.0) * 16.0 * 60.0) + 6 * 60
	var every := Game.staff.report_interval() / Game.DAY_LENGTH * 16.0
	var full := int(rep["staff"]) >= 2
	var s: Dictionary = rep["summary"]
	var advice: Array = rep["advice"]
	if not full:
		advice = advice.slice(0, 2)
	UiKit.section(body, "Where stars are lost" if full else "The biggest reasons stars are lost")
	if advice.is_empty():
		_text(body, "Guests have nothing to complain about.", GOOD)
	else:
		var most := 0.0
		for a: Array in advice:
			most = maxf(most, float(a[0]))
		var t := UiKit.table(body, [["", 0], ["", 90], ["", 40, "r"]], false)
		for a: Array in advice:
			var lost := float(a[0])
			var text := String(a[1])
			# The first sentence on the row, the rest when pointed at.
			var cut := text.find(". ")
			var first := text if cut < 0 else text.substr(0, cut + 1)
			var why := Label.new()
			why.text = first
			why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var bar := UiKit.Bar.new()
			bar.share = lost / maxf(most, 0.01)
			bar.color = BAD if lost >= 0.4 else WARN
			bar.custom_minimum_size = Vector2(90, 12)
			UiKit.row(t, [why, bar, ["-%.1f" % lost, BAD if lost >= 0.4 else WARN]], Callable(), text)
	var tastes: Dictionary = s.get("tastes", {})
	if not tastes.is_empty():
		UiKit.section(body, "Stars by what guests came for")
		var asked := 0
		for t: String in tastes:
			asked += int(tastes[t][0])
		var trows: Array = []
		for t in Taste.KINDS:
			if not tastes.has(t):
				continue
			var stars := float(tastes[t][1]) * 5.0
			trows.append({"label": "%s (%d%%)" % [Taste.many(t), roundi(100.0 * int(tastes[t][0]) / maxf(1.0, asked))], "value": stars,
				"color": UiKit.need_color(clampf((stars - 1.0) / 4.0, 0.0, 1.0)), "text": "%.1f" % stars, "tip": Taste.desc(t)})
		UiKit.hbars(body, trows, 5.0, 190, 40)
	UiKit.section(body, "What makes up the average guest's stars")
	var parts: Dictionary = s["parts"]
	var rows: Array = [{"label": "Just being here", "value": Game.BASE_HAPPINESS * 5.0, "color": GOOD, "text": "%+.2f" % (Game.BASE_HAPPINESS * 5.0),
		"tip": "A guest with no complaints who saw no dinosaurs gives %.1f stars. Thrilling dinosaurs add up to %.2f, amenities up to %.1f, good value up to %.1f. Problems take stars away." % [
		Game.BASE_HAPPINESS * 5.0, Game.DINO_HAPPINESS * 5.0, Game.AMENITY_HAPPINESS * 5.0, Game.VALUE_HAPPINESS * 5.0]}]
	for p in Game.PARTS:
		var v := float(parts.get(p, 0.0)) * 5.0
		if absf(v) < 0.005:
			v = 0.0
		rows.append({"label": p, "value": v, "color": GOOD if v >= 0.0 else BAD, "text": "0.00" if v == 0.0 else "%+.2f" % v,
			"text_color": GOOD if v > 0.05 else (BAD if v < -0.05 else DIM)})
	UiKit.hbars(body, rows, 0.0, 150, 52)
	if full:
		UiKit.section(body, "What guests are saying, by share of guests")
		var said: Array = []
		for t2: Array in s["thoughts"]:
			var key: String = t2[0]
			var share := float(t2[1])
			var good := Game.thought_is_good(key)
			said.append({"label": Game.thought_text(key), "value": share, "color": GOOD if good else BAD,
				"text": "%d%%" % roundi(share * 100.0), "tip": Game.thought_text(key) + "\nA comment is not a score: the chart above says what each costs."})
		UiKit.hbars(body, said, 1.0, 290, 44)
	UiKit.note(body, "Report from Day %d, %02d:%02d, by %d member%s of guest services staff (a new one about every %d hours).%s" % [
		int(at), minutes / 60, minutes % 60, int(rep["staff"]), "" if int(rep["staff"]) == 1 else "s", roundi(every),
		"" if staff >= 2 else " A second employee adds every comment and complaint."])


## Colors of the finance categories in the Finances window's bars. Neighbors
## in a bar (the order of `Game.INCOME_CATEGORIES` and `RUNNING_CATEGORIES`)
## differ in hue or lightness, and no two share a color family (2026-12-15:
## Resort and Staff rent, Upkeep and Marketing were near twins).
const FINANCE_COLORS := {
	"Tickets": Palette.JADE, "Resort": Palette.SEA_TRIM, "Food & drink": Palette.OCHRE_LIGHT,
	"Souvenirs": Palette.HEATHER, "Tours": Palette.SHALLOWS, "Museum": Palette.PACKED_EARTH, "Staff rent": Palette.KHAKI,
	"Upkeep": Palette.MADDER_RED, "Salaries": Palette.AMBER, "Staff work": Palette.VIOLET_SHADE, "Staff transport": Palette.ROSE,
	"Compensation": Palette.STAINED_TIMBER, "Marketing": Palette.SLATE_BLUE}


func _fill_finances(body: VBoxContainer) -> void:
	# Yesterday at a glance (2026-12-12): what came in and what running the
	# park cost, as bars cut by category on one scale, then the table.
	var y_book: Dictionary = Game.finance_yesterday
	var inc: Array = []
	var run: Array = []
	var inc_total := 0.0
	var run_total := 0.0
	for c: String in Game.INCOME_CATEGORIES:
		var v := float(y_book.get(c, 0))
		if v > 0.0:
			inc.append([c, v, FINANCE_COLORS.get(c, GOOD)])
			inc_total += v
	for c: String in Game.RUNNING_CATEGORIES:
		var v := -float(y_book.get(c, 0))
		if v > 0.0:
			run.append([c, v, FINANCE_COLORS.get(c, BAD)])
			run_total += v
	if inc_total > 0.0 or run_total > 0.0:
		UiKit.section(body, "Yesterday's operating profit")
		var big := _label(body, "%s$%s" % ["" if Game.last_profit >= 0 else "-", thousands(absi(Game.last_profit))])
		big.add_theme_font_size_override("font_size", 24)
		big.add_theme_color_override("font_color", GOOD if Game.last_profit >= 0 else BAD)
		var most := maxf(inc_total, run_total)
		for pair: Array in [["Income", inc, inc_total], ["Running costs", run, run_total]]:
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 8)
			body.add_child(line)
			var l := _label(line, String(pair[0]))
			l.custom_minimum_size = Vector2(110, 0)
			var area := HBoxContainer.new()
			area.add_theme_constant_override("separation", 0)
			area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(area)
			var st := UiKit.Stack.new()
			st.parts = pair[1]
			st.custom_minimum_size = Vector2(4, 16)
			st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			st.size_flags_stretch_ratio = maxf(0.001, float(pair[2]))
			var bits: Array[String] = []
			for part: Array in pair[1]:
				bits.append("%s $%s" % [part[0], thousands(int(part[1]))])
			st.tooltip_text = "\n".join(bits)
			area.add_child(st)
			var rest := Control.new()
			rest.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rest.size_flags_stretch_ratio = maxf(0.001, most - float(pair[2]))
			rest.mouse_filter = Control.MOUSE_FILTER_IGNORE
			area.add_child(rest)
			var fig := _label(line, "$%s" % thousands(int(pair[2])))
			fig.custom_minimum_size = Vector2(90, 0)
			fig.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			fig.add_theme_color_override("font_color", DIM)
		UiKit.note(body, "Income minus running costs: building and research are left out. Upkeep and salaries are charged at the end of each day. Point at a bar for its parts.")
	UiKit.section(body, "By category")
	var cats := {}
	for k: String in Game.finance_today:
		cats[k] = true
	for k: String in Game.finance_yesterday:
		cats[k] = true
	var names: Array = cats.keys()
	names.sort_custom(func(a: String, b: String) -> bool:
		return int(Game.finance_today.get(a, 0)) + int(Game.finance_yesterday.get(a, 0)) > int(Game.finance_today.get(b, 0)) + int(Game.finance_yesterday.get(b, 0)))
	var tbl := UiKit.table(body, [["", 16], ["Category", 0], ["Today", 120, "r"], ["Yesterday", 120, "r"]])
	for k: String in names:
		var dot := UiKit.glyph("dot", FINANCE_COLORS.get(k, Color(0.6, 0.6, 0.6)), 14)
		var tv := int(Game.finance_today.get(k, 0))
		var yv := int(Game.finance_yesterday.get(k, 0))
		UiKit.row(tbl, [dot, k, _money_text(tv), _money_text(yv)])
	var t := Game.finance_totals(Game.finance_today)
	var y := Game.finance_totals(Game.finance_yesterday)
	UiKit.row(tbl, ["", ["Total", ACCENT], _money_text(t.x - t.y), _money_text(y.x - y.y)])
	UiKit.section(body, "Profit and money, day by day")
	var graph := Graph.new()
	graph.setup(Game.history, [["profit", "Operating profit", UiKit.LINE_A, "$", 1000.0], ["money", "Money at the day's end", UiKit.LINE_B, "$", 1000.0]])
	body.add_child(graph)
	UiKit.note(body, "The left scale is the day's operating profit, the right is money in hand. Point at a day for its figures.")
	_fill_building_table(body)


## A signed amount for a table cell: [text, color].
func _money_text(v: int) -> Array:
	if v == 0:
		return ["-", DIM]
	return ["%s$%s" % ["+" if v > 0 else "-", thousands(absi(v))], GOOD if v > 0 else BAD]


## The books of every building that sells something, worst first: yesterday's
## income, running cost and profit, the mean income of the days kept, and
## yesterday's customers and those the price turned away.
func _fill_building_table(body: VBoxContainer) -> void:
	var rows: Array[Building] = []
	for b in Game.buildings:
		if b.is_priced():
			rows.append(b)
	if rows.is_empty():
		return
	_text(body, "")
	_text(body, "Buildings, yesterday", ACCENT)
	if rows[0].days.is_empty():
		_text(body, "Each building's income, cost and profit appear here after its first full day.", DIM)
		return
	rows.sort_custom(func(a: Building, b: Building) -> bool: return a.profit() < b.profit())
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 14)
	body.add_child(grid)
	for head: String in ["", "Income", "Cost", "Profit", "%d-day income" % Building.DAYS_KEPT, "Sold", "Refused"]:
		var hl := _label(grid, head)
		hl.add_theme_color_override("font_color", DIM)
		hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for b in rows:
		if b.days.is_empty():
			continue
		var day: Array = b.days[-1]
		var name_b := _button(grid, String(b.data["name"]), func() -> void:
			rig.focus(b.center())
			Game.select(b), "Go to this one.")
		name_b.flat = true
		name_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_money_cell(grid, int(day[0]))
		_money_cell(grid, -int(day[3]))
		_money_cell(grid, b.profit())
		var avg := _label(grid, "$%s" % thousands(roundi(b.mean(0))))
		avg.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		avg.add_theme_color_override("font_color", DIM)
		var sold := _label(grid, str(int(day[1])))
		sold.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var refused := _label(grid, str(int(day[2])) if int(day[2]) > 0 else "-")
		refused.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		refused.add_theme_color_override("font_color", WARN if int(day[2]) > int(day[1]) / 3 and int(day[2]) > 2 else DIM)
	_text(body, "Worst first. Cost is upkeep plus the wages of those who work there. The map's Takings view shows where the money is made.", DIM)


## A building's books in its inspector: today so far, a bar per finished day
## (income, green; red where the day lost money) and when its price last changed.
func _building_books(body: VBoxContainer, b: Building) -> void:
	var changed := Game.price_day(b.type)
	Readout.line(body, "Last %d days" % maxi(1, b.days.size()) if not b.days.is_empty() else "Its days",
		"Bars are a day's income: green made money, red lost it. The white tick is the day's running cost. A yellow line marks the day the price changed%s. All time: %d customers, %d turned away, $%s taken." % [
		" (day %d)" % changed if changed > 0 else "", b.customers, b.refusals, thousands(b.revenue)], UiKit.HEAD, 12)
	var chart := BooksChart.new()
	chart.setup(b.days, Game.day - 1, changed)
	body.add_child(chart)


func _money_cell(grid: GridContainer, v: int) -> void:
	var l := _label(grid, ("+" if v > 0 else "") + dollars(v) if v != 0 else "-")
	l.add_theme_color_override("font_color", GOOD if v > 0 else (BAD if v < 0 else DIM))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.custom_minimum_size = Vector2(100, 0)


## The Reserve window: the count by species, the day so far and the history.
func _fill_reserve(body: VBoxContainer) -> void:
	var w := Game.wildlife
	# Two tabs (Matt, 2026-12-11): the animals, and the ecosystem's chart.
	var tabs := HBoxContainer.new()
	body.add_child(tabs)
	var names := ["Animals", "Ecosystem"]
	for i in names.size():
		var tab := _button(tabs, names[i], func() -> void:
			reserve_tab = i
			_fill_window())
		tab.toggle_mode = true
		tab.button_pressed = reserve_tab == i
	if reserve_tab == 1:
		_fill_ecosystem(body, w)
		return
	var now := w.census()
	_text(body, "%d herbivores, %d carnivores, %d goats and pigs" % [int(now["herbivores"]), int(now["carnivores"]), int(now["livestock"])], ACCENT)
	var died := 0
	var causes: Array[String] = []
	for cause: String in w.died_today:
		died += int(w.died_today[cause])
		causes.append("%d %s" % [int(w.died_today[cause]), cause])
	_text(body, "Today: %d born, %d died%s. %d eggs in %d nests." % [w.born_today, died, " (%s)" % ", ".join(causes) if died > 0 else "", w.eggs(), w.nests.size()], DIM)
	_text(body, "%s. Grass and leaves regrow at %d%% of the usual rate." % [Wildlife.season_text(), roundi(Wildlife.season_rate() * 100.0)], GOOD if Wildlife.wet_season() else WARN)
	if w.full():
		_text(body, "The island is full: %d dinosaurs, eggs, goats and pigs. No more eggs are laid or young born until numbers fall." % Wildlife.CEILING, WARN)
	if not w.has_fresh_water():
		_text(body, "No fresh water on the island. Animals cannot drink from the sea. Dig a pond.", WARN)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 16)
	body.add_child(grid)
	# Young count under their sex (Matt, 2026-12-11: no Young column).
	for head: String in ["Species", "Males", "Females", "Eggs", "Herds"]:
		_label(grid, head).add_theme_color_override("font_color", DIM)
	for sp: String in Game.SPECIES:
		var m := 0
		var f := 0
		var young := 0
		for d in Game.dinosaurs:
			if d.dead or d.species != sp:
				continue
			if d.male:
				m += 1
			else:
				f += 1
		var herds := 0
		for id: int in w.bands:
			if w.bands[id]["species"] == sp:
				herds += 1
		# The name goes to one of them, the next each time.
		var name_l := _button(grid, String(Game.SPECIES[sp]["name"]), func() -> void: _next_of(sp), "Click to follow one. Click again for the next.")
		name_l.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_l.flat = true
		if m + f + young == 0:
			name_l.add_theme_color_override("font_color", DIM)
			name_l.disabled = true
		for v: int in [m, f, w.eggs(sp), herds]:
			var l := _label(grid, str(v) if m + f + young + w.eggs(sp) > 0 else "-")
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for kind in Livestock.KINDS:
		var m := 0
		var f := 0
		var young := 0
		var herds := {}
		for a in Game.livestock.animals:
			if a.dead or a.kind != kind:
				continue
			herds[Vector2i(a.region, a.band)] = true
			if a.male:
				m += 1
			else:
				f += 1
		var name_l := _button(grid, String(Stock.KINDS[kind]["plural"]).capitalize(), func() -> void: _next_stock(kind), "Click to follow one. Click again for the next.")
		name_l.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_l.flat = true
		if m + f + young == 0:
			name_l.add_theme_color_override("font_color", DIM)
			name_l.disabled = true
		for v: int in [m, f, -1, herds.size()]:
			var l := _label(grid, str(v) if v >= 0 and m + f + young > 0 else "-")
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_food_web(body, w)
	var notes := w.notables()
	if not notes.is_empty():
		_text(body, "")
		_text(body, "Notable animals", ACCENT)
		var ng := GridContainer.new()
		ng.columns = 3
		ng.add_theme_constant_override("h_separation", 16)
		body.add_child(ng)
		for row: Array in notes:
			var who: Dinosaur = row[1]
			_label(ng, String(row[0])).add_theme_color_override("font_color", DIM)
			var b := _button(ng, who.display_name, func() -> void:
				if is_instance_valid(who) and not who.dead:
					Game.select(who)
					Game.follow_requested.emit(who), "Click to follow it.")
			b.flat = true
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			_label(ng, String(row[2]))
	_text(body, "")
	var row := HBoxContainer.new()
	body.add_child(row)
	_button(row, "Stock the island", func() -> void:
		var n: int = Game.wildlife.stock_island()
		Game.post("%d animals released across the island." % n, "good"), "Releases herds of each herbivore, a raptor pack, a pair of each big carnivore and herds of goats and pigs, spread over the island.")


## The Ecosystem tab (Matt, 2026-12-11: one large chart, herbivores and
## carnivores by default, any animals the player picks): a button per line,
## colored as its line, toggles it. All lines share one scale.
func _eco_series() -> Array:
	var out: Array = [["herbivores", "Herbivores", UiKit.LINE_A], ["carnivores", "Carnivores", BAD]]
	var hues := 0
	for sp: String in Game.SPECIES:
		out.append([sp, String(Game.SPECIES[sp]["name"]), Color.from_hsv(fmod(0.08 + hues * 0.618, 1.0), 0.55, 0.50)])
		hues += 1
	for kind in Livestock.KINDS:
		out.append([kind, String(Stock.KINDS[kind]["plural"]).capitalize(), Color.from_hsv(fmod(0.08 + hues * 0.618, 1.0), 0.35, 0.45)])
		hues += 1
	out.append(["born", "Born in the day", UiKit.LINE_B])
	out.append(["died", "Died in the day", Palette.FLOWER_HEATHER])
	return out


func _fill_ecosystem(body: VBoxContainer, w: Wildlife) -> void:
	var series := _eco_series()
	var lines: Array = []
	for s: Array in series:
		if eco_shown.get(s[0], false):
			lines.append([s[0], s[1], s[2], "%d"])
	_text(body, "Show:", DIM)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 4)
	body.add_child(flow)
	for s: Array in series:
		var key: String = s[0]
		var b := _button(flow, String(s[1]), func() -> void:
			eco_shown[key] = not eco_shown.get(key, false)
			_fill_window())
		b.toggle_mode = true
		b.button_pressed = eco_shown.get(key, false)
		var swatch := ColorRect.new()
		swatch.color = s[2]
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		swatch.offset_left = 3
		swatch.offset_right = 7
		swatch.offset_top = 4
		swatch.offset_bottom = -4
		b.add_child(swatch)
	var g := Graph.new()
	g.setup(w.history, lines)
	g.shared = true
	g.custom_minimum_size = Vector2(680, 340)
	body.add_child(g)
	if w.history.size() < 2:
		_text(body, "The chart fills in as the days end.", DIM)


## Who has been eating whom over the last week (the Reserve window): a row per
## hunter with its kills, and what the hunters took, from `Wildlife.history`
## and today's counts.
const WEB_DAYS := 7

func _food_web(body: VBoxContainer, w: Wildlife) -> void:
	var kills := w.kills_today.duplicate()
	var lost := w.lost_today.duplicate()
	for i in range(maxi(0, w.history.size() - WEB_DAYS), w.history.size()):
		var row: Dictionary = w.history[i]
		for key: String in row:
			if key.begins_with("kill_"):
				kills[key.substr(5)] = int(kills.get(key.substr(5), 0)) + int(row[key])
			elif key.begins_with("lost_"):
				lost[key.substr(5)] = int(lost.get(key.substr(5), 0)) + int(row[key])
	if kills.is_empty():
		return
	_text(body, "")
	_text(body, "Kills in the last %d days" % mini(WEB_DAYS + 1, w.history.size() + 1), ACCENT)
	var hunters: Array[String] = []
	hunters.assign(kills.keys())
	hunters.sort_custom(func(a: String, b: String) -> bool: return int(kills[a]) > int(kills[b]))
	var parts: Array[String] = []
	for sp in hunters:
		parts.append("%s %d" % [_kind_name(sp, true), int(kills[sp])])
	_text(body, "By: " + ", ".join(parts), DIM)
	var prey: Array[String] = []
	prey.assign(lost.keys())
	prey.sort_custom(func(a: String, b: String) -> bool: return int(lost[a]) > int(lost[b]))
	parts.clear()
	for sp in prey:
		parts.append("%s %d" % [_kind_name(sp, true), int(lost[sp])])
	_text(body, "Taken: " + ", ".join(parts), DIM)


## A species' or livestock kind's name for the Reserve window.
func _kind_name(key: String, plural: bool) -> String:
	if Game.SPECIES.has(key):
		return String(Game.SPECIES[key]["name"])
	if Stock.KINDS.has(key):
		return String(Stock.KINDS[key]["plural" if plural else "name"]).capitalize()
	return key.capitalize()


## Selects and follows the next living animal of a species (the Reserve window).
func _next_stock(kind: String) -> void:
	var after := -1
	if is_instance_valid(Game.selected) and Game.selected is Stock and (Game.selected as Stock).kind == kind:
		after = (Game.selected as Stock).number
	var first: Stock = null
	var next: Stock = null
	for a in Game.livestock.animals:
		if a.dead or a.kind != kind:
			continue
		if first == null or a.number < first.number:
			first = a
		if a.number > after and (next == null or a.number < next.number):
			next = a
	var pick := next if next != null else first
	if pick != null:
		Game.select(pick)
		Game.follow_requested.emit(pick)


func _next_of(sp: String) -> void:
	var after := -1
	if is_instance_valid(Game.selected) and Game.selected is Dinosaur and (Game.selected as Dinosaur).species == sp:
		after = (Game.selected as Dinosaur).number
	var first: Dinosaur = null
	var next: Dinosaur = null
	for d in Game.dinosaurs:
		if d.dead or d.species != sp:
			continue
		if first == null or d.number < first.number:
			first = d
		if d.number > after and (next == null or d.number < next.number):
			next = d
	var pick := next if next != null else first
	if pick != null:
		Game.select(pick)
		Game.follow_requested.emit(pick)


# The controls in one table share a lifetime. Only reuse them when the
# buttons still act on the same targets, with the same prices and permissions.
class RosterTable extends VBoxContainer:
	var heading: Label
	var bindings: Array = []
	var animals: Array[UiKit.TableRow] = []
	var nests: Array = []

	func rebuild(next: Array, clutches: Array = []) -> bool:
		# Equal dictionaries can belong to different nests. Buttons
		# capture the dictionary itself, so compare identity too.
		var same := get_child_count() > 0 and bindings == next and nests.size() == clutches.size()
		if same:
			for i in nests.size():
				if not is_same(nests[i], clutches[i]):
					same = false
					break
		if same:
			return false
		UiKit.clear(self)
		animals.clear()
		bindings = next
		nests = clutches
		return true


class Roster:
	var order: Array = []
	var tables: Dictionary[String, RosterTable] = {}
	var hatchery: RosterTable
	var egg_heading: Label
	var incubating: VBoxContainer
	var office := false


var _roster: Roster


func _fill_dinos(body: VBoxContainer) -> void:
	var nests: Array = Game.wildlife.nests if not Game.reserve else []
	# A park's list sells and spays from each row, and moves and sells nests
	# (Matt, 2026-12-13).
	var acts := Game.has(&"money")
	# A roster (2026-12-12): one row per animal with its needs as bars, grouped
	# by exhibit, trouble marked at the row's edge. A click follows the animal.
	# exhibit_name scans the herd. Ask just once per region per refresh.
	var names := {}
	var groups := {}
	var order: Array = []
	var eggs := {}   # exhibit name -> eggs in its nests (a park's)
	for d in Game.dinosaurs:
		var key := "Loose" if (d.loose and not d.dead) else ("Dead" if d.dead else "")
		if key == "":
			var r := d.exhibit_region()
			if r >= 0 and not Game.reserve:
				if not names.has(r):
					names[r] = Game.map.exhibit_name(r)
				key = names[r]
			else:
				key = "On the island" if Game.reserve else "Elsewhere"
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		(groups[key] as Array).append(d)
	var laid := {}   # group -> its nests, listed under its animals
	for nest: Dictionary in nests:
		var r := Game.wildlife.nest_region(nest)
		var key := "Elsewhere"
		if r >= 0 and Game.map.is_exhibit(r):
			if not names.has(r):
				names[r] = Game.map.exhibit_name(r)
			key = names[r]
		eggs[key] = int(eggs.get(key, 0)) + int(nest["eggs"])
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		if not laid.has(key):
			laid[key] = []
		(laid[key] as Array).append(nest)
	order.sort_custom(func(x: String, y: String) -> bool:
		var px := 0 if x == "Loose" else (2 if x == "Dead" else 1)
		var py := 0 if y == "Loose" else (2 if y == "Dead" else 1)
		return px < py if px != py else x < y)
	# A change of sections needs new headings and tables. Within a section
	# update the live readings, even while its buttons stay in place.
	var office := _from_office and Game.player != null and Game.player.at_desk
	var fresh := _roster == null or _roster.order != order or _roster.office != office
	if fresh:
		_clear(body)
		_office_back(body)
		_roster = Roster.new()
		_roster.order = order
		_roster.office = office
		if not Game.reserve:
			UiKit.section(body, "Hatchery")
			_roster.hatchery = RosterTable.new()
			body.add_child(_roster.hatchery)
			_roster.egg_heading = UiKit.section(body, "Incubating")
			_roster.incubating = VBoxContainer.new()
			body.add_child(_roster.incubating)
	if not Game.reserve:
		_fill_hatching(_roster.hatchery)
		_fill_incubating(_roster.incubating)
	if order.is_empty() and fresh:
		UiKit.section(body, "On the island" if Game.reserve else "In the park")
		_text(body, "No dinosaurs yet.", DIM)
	var cols := [["Animal", 0], ["Health", 50, "c"], ["Food", 50, "c"], ["Water", 50, "c"], ["Mood", 50, "c"], ["Doing", 150]]
	if acts:
		cols = [["Animal", 0], ["Health", 50, "c"], ["Food", 50, "c"], ["Water", 50, "c"], ["Mood", 50, "c"], ["Doing", 116], ["", 72], ["", 52]]
	for key: String in order:
		var list: Array = groups[key]
		var box: RosterTable
		if fresh:
			box = RosterTable.new()
			box.heading = UiKit.section(body, "", BAD if key == "Loose" else UiKit.HEAD)
			body.add_child(box)
			_roster.tables[key] = box
		else:
			box = _roster.tables[key]
		var egg_n := int(eggs.get(key, 0))
		box.heading.text = ("%s  (%d%s)" % [key, list.size(), "" if egg_n == 0 else ", %d egg%s" % [egg_n, "" if egg_n == 1 else "s"]]).to_upper()
		_fill_exhibit_table(box, cols, list, laid.get(key, []), acts)


func _fill_exhibit_table(box: RosterTable, cols: Array, list: Array, nests: Array, acts: bool) -> void:
	var bindings: Array = []
	for d: Dinosaur in list:
		bindings.append([d.get_instance_id(), d.dead, d.sterile, d.spay_wanted, d.carried, d.loose, _sale_pending(_sale_key(d))])
	for nest: Dictionary in nests:
		var nn := Nest.new(nest)
		var key := _nest_sale_key(nn)
		bindings.append([nn.species(), nn.eggs(), _nest_time(nest), key, _sale_pending(key)])
	if box.rebuild(bindings, nests):
		var t := UiKit.table(box, cols)
		for d: Dinosaur in list:
			box.animals.append(_animal_row(t, d, acts))
		for nest: Dictionary in nests:
			var nn := Nest.new(nest)
			var cells: Array = [["%s, %d egg%s" % [nn.title(), nn.eggs(), "" if nn.eggs() == 1 else "s"], UiKit.TEXT], "", "", "", "",
				[_nest_time(nest), DIM]]
			if acts:
				var move := HBoxContainer.new()
				var sell := HBoxContainer.new()
				_nest_move_button(move, nn, true)
				_nest_sell_button(sell, nn, true)
				cells.append_array([move, sell])
			UiKit.row(t, cells, func() -> void:
				Game.select(nn)
				rig.focus(nn.position()), "Click to select it and look at it.")
	for i in list.size():
		_update_animal_row(box.animals[i], list[i])


func _nest_time(nest: Dictionary) -> String:
	var left := float(nest["left"])
	return "Hatches today" if left < 1.0 else "%d day%s to hatch" % [roundi(left), "" if roundi(left) == 1 else "s"]


func _animal_row(t: VBoxContainer, d: Dinosaur, acts: bool) -> UiKit.TableRow:
	var pick := func() -> void:
		Game.select(d)
		Game.follow_requested.emit(d)
	var cells: Array = [""]
	if d.dead:
		cells.append_array(["", "", "", ""])
	else:
		for i in 4:
			cells.append(UiKit.mini_bar(0.0, 44))
	cells.append(["", DIM])
	if acts:
		var spay: Variant = ""
		var sell: Variant = ""
		if not d.dead:
			if d.sterile:
				spay = [d.spay_word().capitalize(), DIM]
			elif d.spay_wanted:
				spay = ["Neutering" if d.male else "Spaying", DIM]
			else:
				spay = HBoxContainer.new()
				_spay_button(spay, d, true)
			sell = HBoxContainer.new()
			_dino_sell_button(sell, d, true)
		cells.append_array([spay, sell])
	return UiKit.row(t, cells, pick)


func _update_animal_row(row: UiKit.TableRow, d: Dinosaur) -> void:
	var problems := d.problems()
	var tip: Array[String] = []
	var name_color := UiKit.TEXT
	var stripe := Color(0, 0, 0, 0)
	if d.dead or d.loose:
		stripe = BAD
		name_color = BAD
	elif not problems.is_empty():
		stripe = WARN
		name_color = WARN
	if d.newborn() and not d.dead:
		tip.append("Newly hatched: a crowd-puller.")
	elif d.growth < 1.0 and not d.dead:
		tip.append("Juvenile.")
	for p in problems:
		tip.append(p)
	if d.sterile:
		tip.append(d.spay_word().capitalize() + ".")
	elif d.spay_wanted:
		tip.append("A ranger is coming to %s %s." % ["neuter" if d.male else "spay", "him" if d.male else "her"])
	tip.append("Click to select and follow.")
	var label := d.display_name
	if d.growth < 1.0 and not d.dead:
		label += "  (young)"
	row.tooltip_text = "\n".join(tip)
	row.mark.color = stripe
	var animal := row.cells[0] as Label
	animal.text = label
	if animal.get_theme_color("font_color") != name_color:
		animal.add_theme_color_override("font_color", name_color)
	(row.cells[5] as Label).text = d.state_name()
	if not d.dead:
		UiKit.update_mini_bar(row.cells[1], d.health)
		UiKit.update_mini_bar(row.cells[2], 1.0 - d.hunger)
		UiKit.update_mini_bar(row.cells[3], 1.0 - d.thirst)
		UiKit.update_mini_bar(row.cells[4], d.comfort)


func _fill_incubating(body: VBoxContainer) -> void:
	var eggs := Game.research.eggs
	if eggs.is_empty() and not _roster.egg_heading.visible:
		return
	_roster.egg_heading.visible = not eggs.is_empty()
	_clear(body)
	for egg in eggs:
		_bar(body, "%s egg" % Game.SPECIES[egg["species"]]["name"], 1.0 - float(egg["left"]) / float(egg["total"]), 200, _park_hours(float(egg["left"])))
	_text(body, "")


## Eggs, at the head of the Dinosaurs window: a row for each species that has
## its genome (or a hatchling waiting).
func _fill_hatching(body: RosterTable) -> void:
	var r := Game.research
	var have := {}
	for d in Game.dinosaurs:
		if not d.dead:
			have[d.species] = int(have.get(d.species, 0)) + 1
	var rows: Array = []
	for sp: String in Game.SPECIES:
		var waiting_n := r.ready_count(sp)
		if not r.can_hatch(sp) and waiting_n == 0:
			continue
		rows.append([sp, waiting_n, int(have.get(sp, 0)), r.hatch_problem(sp), _sale_pending("hatch:" + sp)])
	if not body.rebuild(rows):
		return
	var t: VBoxContainer = null
	for row: Array in rows:
		var sp: String = row[0]
		var waiting_n: int = row[1]
		if t == null:
			t = UiKit.table(body, [["Species", 0], ["Diet", 92], ["Here", 40, "c"], ["", 132], ["", 104], ["", 124]])
		var info: Dictionary = Game.SPECIES[sp]
		var problem: String = row[3]
		var hatch := func() -> void:
			r.hatch(sp)
			_fill_window()
		var hb := Button.new()
		hb.text = "Hatch  $%s" % thousands(int(info["cost"]))
		hb.focus_mode = Control.FOCUS_NONE
		hb.tooltip_text = problem if problem != "" else String(info["desc"])
		hb.theme_type_variation = "PlateAction"
		hb.disabled = problem != ""
		hb.pressed.connect(hatch)
		var release_cell: Variant = ""
		if waiting_n > 0:
			var rb := Button.new()
			rb.text = "Release (%d)" % waiting_n
			rb.focus_mode = Control.FOCUS_NONE
			rb.tooltip_text = "Click, then right-click inside an enclosure to release the hatchling."
			rb.theme_type_variation = "PlateAction"
			rb.pressed.connect(func() -> void:
				build_tool.set_tool("dino", sp)
				_toggle_window("dinos"))
			release_cell = rb
		# A hatchling not wanted is sold from here (Matt, 2026-12-13).
		var sell_cell: Variant = ""
		if waiting_n > 0:
			var sb := HBoxContainer.new()
			_sell_button(sb, "hatch:" + sp, Game.sale_price(sp), "",
				"Sell a waiting hatchling for a tenth of its egg's price instead of releasing it.",
				func() -> void: r.sell_hatchling(sp))
			sell_cell = sb
		var diet := String(info["diet"])
		var chip := UiKit.chip(diet, BAD if diet == "carnivore" else GOOD)
		UiKit.row(t, [[String(info["name"]), DIM if problem != "" else UiKit.TEXT], chip, [str(row[2]), DIM], hb, release_cell, sell_cell],
			Callable(), (problem + "\n" if problem != "" else "") + String(info["desc"]))
	if t == null:
		_text(body, "No species can be hatched yet. Paleontology shows how far each genome has come.", DIM)


## The Engineering window: the projects that unlock more buildings and tools.
func _fill_development(body: VBoxContainer) -> void:
	var r := Game.research
	var two := r.project_slots() >= 2
	_text(body, "Park development (%s)" % ("two projects at a time" if two else "one project at a time"), ACCENT)
	if not two:
		var shop: Dictionary = Game.BUILDINGS["rd_workshop"]
		_text(body, "An %s (Operations, $%s) adds a second team, so two projects can run at once." % [shop["name"], thousands(int(shop["cost"]))], DIM)
	for p in r.projects():
		var held: bool = p == r.project2 and not two
		_bar(body, String(Game.TECH[p["id"]]["name"]), 1.0 - float(p["left"]) / float(p["total"]), 200,
			"waiting for an R&D Workshop" if held else _park_hours(float(p["left"])))
	var todo := 0
	for id: String in Game.TECH:
		if r.unlocked.has(id):
			continue
		todo += 1
		var info: Dictionary = Game.TECH[id]
		var row := HBoxContainer.new()
		body.add_child(row)
		var problem := r.project_problem(id)
		var start := func() -> void:
			r.start_project(id)
			_fill_window()
		var running: bool = not r.running_project(id).is_empty()
		var b := _button(row, "Under way" if running else "Develop  $%s" % thousands(int(info["cost"])), start,
			problem if problem != "" else "Takes about %s." % _park_hours(float(info["days"]) * Game.DAY_LENGTH))
		b.disabled = problem != ""
		b.custom_minimum_size = Vector2(130, 0)
		var l := _label(row, "%s: %s Unlocks %s." % [info["name"], info["desc"], ", ".join(Game.tech_unlock_names(id))])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if problem.begins_with("Needs"):
			l.add_theme_color_override("font_color", DIM)
	if todo == 0:
		_text(body, "Everything has been developed.", GOOD)


## The Paleontology window (2026-12-12, the UI review Matt approved): four
## tabs. Species: Paula's headline, a strip of every species in research order
## with its genome as a ring and its next step, and the picked species' card
## with that step's button. Studies: a card each, with what it opens. Dig sites:
## a card each, with what its fossils are likely to be. Advice: all of Paula's.
func _fill_research(body: VBoxContainer) -> void:
	var tabs := HBoxContainer.new()
	body.add_child(tabs)
	var n := Game.paleo.items.size() if Game.paleo != null else 0
	var names := ["Species", "Studies", "Dig sites", "Advice (%d)" % n if n > 0 else "Advice"]
	for i in names.size():
		var tab := _button(tabs, names[i], func() -> void:
			paleo_tab = i
			_fill_window())
		tab.toggle_mode = true
		tab.button_pressed = paleo_tab == i
	match paleo_tab:
		1:
			_fill_studies(body)
		2:
			_fill_digs(body)
		3:
			_fill_paleontologist(body)
		_:
			_fill_species_strip(body)


## Paula's top advice in one row, with its first button and a way to the rest.
func _paleo_headline(body: VBoxContainer) -> void:
	var p := Game.paleo
	if p == null:
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	body.add_child(row)
	row.add_child(Portrait.new("paleo", 40.0))
	if p.items.is_empty():
		var l := Readout.line(row, "%s has nothing to suggest at the moment." % p.ensure_name(), "", UiKit.DIM)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return
	var it: Dictionary = p.items[0]
	var title := Readout.line(row, String(it["title"]), String(it["text"]), ACCENT if int(it["prio"]) < 2 else WARN)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var b: Array = p.buttons(it)
	if not b.is_empty() and String(b[0][0]) != "Show me" and String(b[0][0]) != "Dismiss":
		var cb: Callable = b[0][1]
		_button(row, String(b[0][0]), func() -> void:
			cb.call()
			_fill_window(), String(b[0][2])).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if p.items.size() > 1:
		_button(row, "+%d more" % (p.items.size() - 1), func() -> void:
			paleo_tab = 3
			_fill_window(), "All of %s's advice." % p.ensure_name()).size_flags_vertical = Control.SIZE_SHRINK_CENTER


## A dig site's first word ("Kestrel" for Kestrel Ridge Quarry).
static func _site_short(site: String) -> String:
	return String(Game.DIG_SITES[site]["name"]).get_slice(" ", 0)


## The chance a fossil from `site` is of `sp` (0 if it has none).
static func _site_share(site: String, sp: String) -> float:
	var weights: Dictionary = Game.DIG_SITES[site]["species"]
	var total := 0.0
	for k: String in weights:
		total += float(weights[k])
	return float(weights.get(sp, 0.0)) / maxf(1.0, total)


## What a species needs next, from fossils to its first egg: {"text", "color",
## "tip", "button": [label, callable, tip, problem]} ("button" may be absent).
func _species_step(sp: String) -> Dictionary:
	var r := Game.research
	var info: Dictionary = Game.SPECIES[sp]
	var name := String(info["name"])
	var labs := Game.count_buildings("lab")
	if r.can_breed(sp):
		var eggs := 0
		for egg in r.eggs:
			if String(egg["species"]) == sp:
				eggs += 1
		var waiting_n := r.ready_count(sp)
		if waiting_n > 0:
			return {"text": "Release", "color": GOOD, "tip": "%d %s hatchling%s waiting to be released." % [waiting_n, name, "" if waiting_n == 1 else "s"],
				"button": ["Release (%d)" % waiting_n, func() -> void:
					build_tool.set_tool("dino", sp)
					_toggle_window("dinos"), "Click, then right-click inside an enclosure to release the hatchling.", ""]}
		var problem := r.hatch_problem(sp)
		var step := {"text": "Incubating" if eggs > 0 else "Hatch", "color": GOOD,
			"tip": "%d egg%s in the hatchery." % [eggs, "" if eggs == 1 else "s"] if eggs > 0 else "Ready for its first egg.",
			"button": ["Hatch  $%s" % thousands(int(info["cost"])), func() -> void: r.hatch(sp), problem if problem != "" else "Start an egg in the hatchery.", problem]}
		var alive := 0
		for d in Game.dinosaurs:
			if d.species == sp and not d.dead:
				alive += 1
		if alive > 0 and eggs == 0:
			step["text"] = "%d in park" % alive
		return step
	var e := Game.embryo_for(sp)
	if r.can_hatch(sp) and e != "":
		var study: Dictionary = Game.PALEO[e]
		if not r.study.is_empty() and String(r.study["id"]) == e:
			return {"text": "Studying", "color": ACCENT, "tip": "%s is under way: %s left." % [study["name"], _park_hours(float(r.study["left"]) / maxf(0.01, Research.study_rate()))]}
		var problem := r.study_problem(e)
		return {"text": "Study", "color": WARN, "tip": "The genome is ready. %s comes next." % study["name"],
			"button": ["Study  $%s" % thousands(int(study["cost"])), func() -> void: r.start_study(e), problem if problem != "" else "%s, about %s." % [study["name"], _park_hours(r.study_time(e))], problem]}
	var left := r.fossils_to_hatch(sp)
	var waiting := int(r.fossils.get(sp, 0))
	if waiting > 0:
		if labs == 0:
			return {"text": "Needs a lab", "color": WARN, "tip": "%d fossil%s waiting. Build a Fossil Lab (Operations) to decode them." % [waiting, "" if waiting == 1 else "s"]}
		return {"text": "In the lab", "color": ACCENT, "tip": "%d fossil%s being decoded. %d more needed to hatch." % [waiting, "" if waiting == 1 else "s", left]}
	for x in r.expeditions:
		if _site_share(String(x["site"]), sp) > 0.0:
			return {"text": "Digging", "color": ACCENT, "tip": "A team is at %s: back in %s." % [Game.DIG_SITES[x["site"]]["name"], _park_hours(float(x["left"]))]}
	var best := ""
	var locked := ""
	for site: String in Game.DIG_SITES:
		var share := _site_share(site, sp)
		if share <= 0.0:
			continue
		if r.site_open(site):
			if best == "" or share > _site_share(best, sp):
				best = site
		elif locked == "" or share > _site_share(locked, sp):
			locked = site
	if best != "":
		var problem := r.send_problem(best)
		return {"text": "Dig: %s" % _site_short(best), "color": UiKit.TEXT,
			"tip": "%d more fossil%s to hatch. %s gives the most (%d%% of its finds)." % [left, "" if left == 1 else "s", Game.DIG_SITES[best]["name"], roundi(_site_share(best, sp) * 100.0)],
			"button": ["Dig  $%s" % thousands(int(Game.DIG_SITES[best]["cost"])), func() -> void: r.send(best), problem if problem != "" else "Send a team to %s, about %s." % [Game.DIG_SITES[best]["name"], _park_hours(float(Game.DIG_SITES[best]["days"]) * Game.DAY_LENGTH)], problem]}
	if locked != "":
		var s := Game.survey_for(locked)
		var problem := r.study_problem(s)
		return {"text": "Survey", "color": UiKit.DIM, "tip": "Its fossils are at %s, which needs %s first." % [Game.DIG_SITES[locked]["name"], Game.PALEO[s]["name"]],
			"button": ["Survey  $%s" % thousands(int(Game.PALEO[s]["cost"])), func() -> void: r.start_study(s), problem if problem != "" else "%s, about %s." % [Game.PALEO[s]["name"], _park_hours(r.study_time(s))], problem]}
	return {"text": "-", "color": UiKit.DIM, "tip": ""}


func _fill_species_strip(body: VBoxContainer) -> void:
	var r := Game.research
	_paleo_headline(body)
	UiKit.section(body, "Species, in research order")
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	body.add_child(grid)
	if not Game.SPECIES.has(paleo_pick):
		paleo_pick = ""
	var steps := {}
	for sp: String in Game.SPECIES:
		steps[sp] = _species_step(sp)
		if paleo_pick == "" and steps[sp].has("button") and not Game.research.can_breed(sp):
			paleo_pick = sp
	if paleo_pick == "":
		paleo_pick = String(Game.SPECIES.keys()[0])
	if paleo_pick == "":
		for sp: String in Game.SPECIES:
			if steps[sp].has("button"):
				paleo_pick = sp
				break
	for sp: String in Game.SPECIES:
		var info: Dictionary = Game.SPECIES[sp]
		var step: Dictionary = steps[sp]
		var tile := PanelContainer.new()
		var st := StyleBoxFlat.new()
		st.bg_color = UiKit.ROW_HOVER if sp == paleo_pick else UiKit.ROW_ODD
		st.set_corner_radius_all(6)
		st.content_margin_top = 4
		st.content_margin_bottom = 4
		if sp == paleo_pick:
			st.border_color = ACCENT
			st.set_border_width_all(1)
		tile.add_theme_stylebox_override("panel", st)
		tile.custom_minimum_size = Vector2(87, 0)
		tile.tooltip_text = "%s (%s)\n%s" % [info["name"], info["diet"], step["tip"]]
		tile.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tile.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				paleo_pick = sp
				_fill_window())
		grid.add_child(tile)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(col)
		var ring := GenomeRing.new(48.0)
		ring.share = float(r.genome[sp])
		ring.mark = Game.HATCH_GENOME
		ring.color = GOOD if r.can_breed(sp) else (Palette.MADDER_RED if info["diet"] == "carnivore" else ACCENT)
		ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(ring)
		for t: Array in [[String(info["name"]), UiKit.TEXT, 11], [String(step["text"]), step["color"], 11]]:
			var l := Label.new()
			l.text = t[0]
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.clip_text = true
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			l.custom_minimum_size = Vector2(84, 0)
			l.add_theme_font_size_override("font_size", t[2])
			l.add_theme_color_override("font_color", t[1])
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			col.add_child(l)
	_species_card(body, paleo_pick, steps[paleo_pick])
	# What is under way.
	var busy := not r.study.is_empty() or not r.expeditions.is_empty() or r.fossils_waiting() > 0
	if busy:
		UiKit.section(body, "Under way")
	if not r.study.is_empty():
		var rate := Research.study_rate()
		Readout.bars(body, [[String(Game.PALEO[r.study["id"]]["name"]), 1.0 - float(r.study["left"]) / float(r.study["total"]), "",
			_park_hours(float(r.study["left"]) / rate) if rate > 0.0 and r.team_at_work() else "waiting"]], 1)
	var digs: Array = []
	for x in r.expeditions:
		digs.append(["Dig at %s" % _site_short(String(x["site"])), 1.0 - float(x["left"]) / float(x["total"]), "", _park_hours(float(x["left"]))])
	if not digs.is_empty():
		Readout.bars(body, digs, 2)
	var waiting := r.fossils_waiting()
	if waiting > 0:
		var labs := Game.count_buildings("lab")
		Readout.line(body, "%d fossil%s waiting, %d lab%s decoding." % [waiting, "" if waiting == 1 else "s", labs, "" if labs == 1 else "s"],
			"A Fossil Lab decodes one fossil at a time, the species nearest its next egg first." if labs > 0 else "Build a Fossil Lab (Operations) to decode them.",
			UiKit.DIM if labs > 0 else WARN, 13)


## The picked species: genome, where its fossils come from, and its next step.
func _species_card(body: VBoxContainer, sp: String, step: Dictionary) -> void:
	var r := Game.research
	var info: Dictionary = Game.SPECIES[sp]
	var card := Readout.card(body, step["color"] if step.has("button") else Color(0, 0, 0, 0))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	card.add_child(head)
	var name := Readout.line(head, "%s, %s" % [info["name"], info["diet"]], String(info["desc"]), ACCENT, 16)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if step.has("button"):
		var bt: Array = step["button"]
		var cb: Callable = bt[1]
		var b := _button(head, String(bt[0]), func() -> void:
			cb.call()
			_fill_window(), String(bt[2]))
		b.disabled = String(bt[3]) != ""
	var where: Array[String] = []
	for site: String in Game.DIG_SITES:
		var share := _site_share(site, sp)
		if share > 0.0:
			where.append("%s %d%%%s" % [_site_short(site), roundi(share * 100.0), "" if r.site_open(site) else " (not surveyed)"])
	var g := float(r.genome[sp])
	var left := r.fossils_to_hatch(sp)
	var alive := 0
	for d in Game.dinosaurs:
		if d.species == sp and not d.dead:
			alive += 1
	Readout.stats(card, [
		["Genome", "%d%%" % floori(g * 100.0), GOOD if r.can_hatch(sp) else UiKit.TEXT, "An egg needs %d%%. Each fossil adds about %d%%." % [roundi(Game.HATCH_GENOME * 100.0), roundi(Research.per_fossil(sp) * 100.0)]],
		["Fossils to go", str(left) if left > 0 else "none", UiKit.TEXT, "Fossils still to decode before its first egg."],
		["In the lab", str(int(r.fossils.get(sp, 0))), UiKit.TEXT, "Fossils of it waiting for a Fossil Lab."],
		["In the park", str(alive), UiKit.TEXT, "Living animals of this species in the park."],
	])
	var e := Game.embryo_for(sp)
	var bits := "Found at %s." % ", ".join(where) if not where.is_empty() else "Known from the start."
	if e != "" and not r.studied.has(e):
		bits += " Needs %s before its first egg." % Game.PALEO[e]["name"]
	Readout.line(card, bits, String(step["tip"]), UiKit.DIM, 13)


## The head paleontologist and all her advice (the Advice tab).
func _fill_paleontologist(body: VBoxContainer) -> void:
	var p := Game.paleo
	p.mark_seen()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	body.add_child(head)
	head.add_child(Portrait.new("paleo", 56.0))
	var who := Readout.line(head, "%s, head paleontologist" % p.ensure_name(),
		"She goes over the fossils every hour and a half. Ask %s (Manager window) if you have a question for her.%s" % [Game.manager.ensure_name(),
		"" if Game.count_buildings("lab") > 0 else " She needs a Fossil Lab (Operations, $%s) to decode fossils and run the studies." % thousands(int(Game.BUILDINGS["fossil_lab"]["cost"]))], ACCENT)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_button(head, "Review now", func() -> void:
		p.review()
		_fill_window(), "Ask the head paleontologist to go over the research again now.").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if Game.count_buildings("lab") == 0:
		_text(body, "She needs a Fossil Lab (Operations) to decode fossils and run the studies.", WARN)
	if p.items.is_empty():
		_text(body, "Nothing to suggest at the moment.", GOOD)
		return
	for it in p.items:
		_advice_card(body, p, it)


## What a study opens, in a few words.
static func _study_opens(id: String) -> String:
	var info: Dictionary = Game.PALEO[id]
	if info.has("site"):
		var names: Array[String] = []
		for sp: String in Game.DIG_SITES[info["site"]]["species"]:
			names.append(String(Game.SPECIES[sp]["name"]))
		return "Opens %s: %s" % [Game.DIG_SITES[info["site"]]["name"], ", ".join(names)]
	if info.has("species"):
		return "First %s egg" % Game.SPECIES[info["species"]]["name"]
	if info.has("teams"):
		return "+%d dig team" % int(info["teams"])
	return ""


## Studies shown in the Dig sites tab, not the Studies tab (Matt, 2026-12-13:
## surveys belong with the sites): a site's survey sits on its card, and field
## work that adds dig teams goes under the sites.
static func _dig_study(id: String) -> bool:
	var info: Dictionary = Game.PALEO[id]
	return info.has("site") or info.has("teams")


## Studies not yet done that `keep` accepts: the one under way first, then
## those that can start, then those still held back.
static func _studies_left(keep: Callable) -> Array[String]:
	var r := Game.research
	var ready: Array[String] = []
	var later: Array[String] = []
	for id: String in Game.PALEO:
		if r.studied.has(id) or not keep.call(id):
			continue
		if _study_running(id):
			ready.push_front(id)
		elif _study_blocker(id) != "":
			later.append(id)
		else:
			ready.append(id)
	return ready + later


static func _study_running(id: String) -> bool:
	var r := Game.research
	return not r.study.is_empty() and String(r.study["id"]) == id


## The line on the study slot both tabs share: one study at a time and the
## labs' speed.
static func _study_slot_line(body: VBoxContainer) -> void:
	var labs := Game.count_buildings("lab")
	var rate := Research.study_rate(labs)
	Readout.line(body, ("One study or survey at a time. %d lab%s: %d%% speed." % [labs, "" if labs == 1 else "s", roundi(rate * 100.0)]) if labs > 0 else "Studies and surveys need a Fossil Lab.",
		"More Fossil Labs make studies and surveys faster, up to %d." % Research.STUDY_LABS_MAX, UiKit.DIM if labs > 0 else WARN, 13)


## A study's kind and the color of its chip and card.
static func _study_kind(id: String) -> Array:
	var info: Dictionary = Game.PALEO[id]
	if info.has("site"):
		return ["Survey", Palette.SEA_TRIM]
	if info.has("species"):
		return ["Embryology", ACCENT]
	return ["Field work", Palette.VIOLET_SHADE]


## The foot of a study, on its own card or a dig site's: its progress while
## under way, otherwise its kind, its time and its Start button, or what holds
## it back.
func _study_foot(card: VBoxContainer, id: String) -> void:
	var r := Game.research
	if _study_running(id):
		Readout.bars(card, [["Under way", 1.0 - float(r.study["left"]) / float(r.study["total"]), "",
			_park_hours(float(r.study["left"]) / Research.study_rate()) if r.team_at_work() else "waiting"]], 1)
		return
	var problem := r.study_problem(id)
	var blocker := _study_blocker(id)
	var kind := _study_kind(id)
	var kind_color: Color = kind[1]
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	card.add_child(foot)
	foot.add_child(UiKit.chip(String(kind[0]), UiKit.DIM if blocker != "" else kind_color))
	var cost := Label.new()
	cost.text = _park_hours(r.study_time(id))
	cost.add_theme_font_size_override("font_size", UiKit.SMALL)
	cost.add_theme_color_override("font_color", UiKit.DIM)
	cost.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_child(cost)
	if blocker != "":
		var why := Label.new()
		why.text = blocker
		why.tooltip_text = problem
		why.add_theme_font_size_override("font_size", UiKit.SMALL)
		why.add_theme_color_override("font_color", UiKit.DIM)
		why.mouse_filter = Control.MOUSE_FILTER_PASS
		foot.add_child(why)
		return
	var b := _button(foot, "Start  $%s" % thousands(int(Game.PALEO[id]["cost"])), func() -> void:
		r.start_study(id)
		_fill_window(), problem if problem != "" else "Start it now.")
	b.disabled = problem != ""


## A study's own card: its name, what it opens and its foot.
func _study_card(parent: Node, id: String) -> void:
	var info: Dictionary = Game.PALEO[id]
	var locked := _study_blocker(id) != ""
	var kind_color: Color = _study_kind(id)[1]
	var color: Color = GOOD if _study_running(id) else (UiKit.DIM if locked else kind_color)
	var card := Readout.card(parent, color, String(info["desc"]))
	card.get_parent().custom_minimum_size = Vector2(268, 0)
	var t := Label.new()
	t.text = String(info["name"])
	t.add_theme_color_override("font_color", UiKit.DIM if locked else ACCENT)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(t)
	var opens := UiKit.note(card, _study_opens(id), UiKit.TEXT if not locked else UiKit.DIM)
	opens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_study_foot(card, id)


## The Studies tab: one card per study left, those that can start first.
## Surveys and field work are in the Dig sites tab (`_dig_study`).
func _fill_studies(body: VBoxContainer) -> void:
	var r := Game.research
	_study_slot_line(body)
	if not r.study.is_empty() and _dig_study(String(r.study["id"])):
		Readout.line(body, "%s is under way (see Dig sites)." % Game.PALEO[r.study["id"]]["name"], "", UiKit.DIM, 13)
	var left := _studies_left(func(id: String) -> bool: return not _dig_study(id))
	var done: Array[String] = []
	for id: String in Game.PALEO:
		if r.studied.has(id) and not _dig_study(id):
			done.append(String(Game.PALEO[id]["name"]))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	body.add_child(grid)
	for id in left:
		_study_card(grid, id)
	if left.is_empty():
		_text(body, "Every study is done.", GOOD)
	if not done.is_empty():
		Readout.line(body, "Done: %d stud%s" % [done.size(), "y" if done.size() == 1 else "ies"], ", ".join(done), GOOD, 13)


## What holds a study back, in a few words: "After Raptor", "After Red Mesa
## Basin" (a survey, by its site) or "Genome 20% of 50%"; "" if nothing does
## but money, a lab or the study under way.
static func _study_blocker(id: String) -> String:
	var r := Game.research
	var info: Dictionary = Game.PALEO[id]
	for need: String in info.get("needs", []):
		if not r.studied.has(need):
			return "After %s" % String(Game.PALEO[need]["name"]).trim_prefix("Survey ").trim_suffix(" Embryology")
	var sp := String(info.get("species", ""))
	if sp != "" and not r.can_hatch(sp):
		return "Genome %d%% of %d%%" % [int(float(r.genome[sp]) * 100.0), int(Game.HATCH_GENOME * 100.0)]
	return ""


## A color for each species, for the dig sites' finds.
const SPECIES_COLORS := [Palette.LEAF, Palette.MADDER_RED, Palette.DRY_GRASS, Palette.JADE,
	Palette.OCHRE_LIGHT, Palette.ROSE, Palette.OLIVE, Palette.HEATHER,
	Palette.SLATE_BLUE, Palette.KHAKI, Palette.PACKED_EARTH, Palette.MADDER]


## The Dig sites tab: a card per site with what its fossils are likely to be.
## A site not yet surveyed carries its survey at the foot of its card (Matt,
## 2026-12-13: surveys folded in from the Studies tab), and field work that
## adds dig teams follows the sites.
func _fill_digs(body: VBoxContainer) -> void:
	var r := Game.research
	var labs := Game.count_buildings("lab")
	Readout.stats(body, [
		["Teams out", "%d of %d" % [r.expeditions.size(), r.max_expeditions()], UiKit.TEXT, "Field work like Field Camp adds dig teams."],
		["Fossils waiting", str(r.fossils_waiting()), WARN if r.fossils_waiting() > 0 and labs == 0 else UiKit.TEXT, "Fossils brought back and not yet decoded."],
		["Fossil Labs", str(labs), WARN if labs == 0 else UiKit.TEXT, "Each lab decodes fossils and speeds up studies and surveys."],
		["Digs done", str(r.completed), UiKit.TEXT, "Expeditions that came back."],
	])
	var left := _studies_left(_dig_study)
	if not left.is_empty():
		_study_slot_line(body)
	var keys: Array = Game.SPECIES.keys()
	for site: String in Game.DIG_SITES:
		var info: Dictionary = Game.DIG_SITES[site]
		var open := r.site_open(site)
		var survey := Game.survey_for(site)
		var out := {}
		for x in r.expeditions:
			if String(x["site"]) == site:
				out = x
		var busy := not out.is_empty() or (not open and _study_running(survey))
		var card := Readout.card(body, GOOD if busy else (ACCENT if open else Color(0, 0, 0, 0)), "" if open else String(Game.PALEO[survey]["desc"]))
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 8)
		card.add_child(top)
		var t := Label.new()
		t.text = String(info["name"])
		t.add_theme_color_override("font_color", ACCENT if open else UiKit.DIM)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(t)
		var finds: Vector2i = info["finds"]
		var meta := Label.new()
		meta.text = "%d-%d fossils, %s" % [finds.x, finds.y, _park_hours(float(info["days"]) * Game.DAY_LENGTH)]
		meta.add_theme_font_size_override("font_size", UiKit.SMALL)
		meta.add_theme_color_override("font_color", UiKit.DIM)
		meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(meta)
		if not out.is_empty():
			top.add_child(UiKit.chip("Team out", GOOD))
		elif open:
			var problem := r.send_problem(site)
			var b := _button(top, "Send  $%s" % thousands(int(info["cost"])), func() -> void:
				r.send(site)
				_fill_window(), problem if problem != "" else "Send a dig team.")
			b.disabled = problem != ""
		else:
			top.add_child(UiKit.chip("Surveying" if _study_running(survey) else "Not surveyed", GOOD if _study_running(survey) else UiKit.DIM))
		var parts: Array = []
		for sp: String in info["species"]:
			parts.append([String(Game.SPECIES[sp]["name"]), _site_share(site, sp), SPECIES_COLORS[keys.find(sp) % SPECIES_COLORS.size()]])
		UiKit.stacked(card, parts, 10)
		if not out.is_empty():
			Readout.bars(card, [["Back in", 1.0 - float(out["left"]) / float(out["total"]), "", _park_hours(float(out["left"]))]], 1)
		elif not open:
			_study_foot(card, survey)
	for id in left:
		if not Game.PALEO[id].has("site"):
			_study_card(body, id)


# --- Frame update ------------------------------------------------------------

# Changing an override invalidates the control's theme and layout.
func _status_color(control: Control, color: Color) -> void:
	if control.get_theme_color("font_color") != color:
		control.add_theme_color_override("font_color", color)


func _process(delta: float) -> void:
	_update_desk()
	_update_walk()
	_update_toast(delta)
	_advice.visible = not _window.visible and not _walk_box.visible
	_place_advice()
	_update_map_head()
	if _wild != null:
		_wild.text = "Dinosaurs %d" % Game.alive_dinosaurs()
	_money.text = "$%s" % thousands(Game.money)
	_status_color(_money, BAD if Game.money < 0 else UiKit.TEXT)
	var minutes := Game.clock_minutes()
	var wet := Season.wet()
	_clock.text = "Day %d, %s season  %02d:%02d  %s" % [Game.day, "wet" if wet else "dry", minutes / 60, minutes % 60, Game.events.weather_name()]
	var grow := roundi(Season.rate() * 100.0) + Game.day * 1000
	if grow != _clock_grow:
		_clock_grow = grow
		_clock.tooltip_text = Season.summary()
	_status_color(_clock, WARN if Game.events.is_stormy() else UiKit.TEXT)
	_guests.text = "Guests %d%s" % [Game.visitors.size(), "  (closed)" if Game.closed else ""]
	_rating.text = "Rating %.1f" % Game.rating if Game.has_rating() else "Rating -"
	_status_color(_rating, UiKit.TEXT if not Game.has_rating() else (GOOD if Game.rating >= 3.5 else (WARN if Game.rating >= 2.0 else BAD)))
	_fps.visible = Settings.show_stats
	if Settings.show_stats:
		_fps.text = "%d fps  %d draws  %dk tris  " % [Engine.get_frames_per_second(),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000]
	for i in _speed_buttons.size():
		_speed_buttons[i].set_pressed_no_signal(is_equal_approx(Game.speed, SPEEDS[i]))
	# The hint only shows while building; inspecting needs no instructions on screen.
	var building := build_tool.tool != "select"
	if building and _hint.text != Game.tool_hint:
		_hint.text = Game.tool_hint
		_fit_hint()
	_hint_panel.visible = building and Game.tool_hint != ""
	if not building and _flyout.visible and _shown_category != 0:
		_flyout.visible = false
		_hide_card()
		for i in _cat_buttons.size():
			_cat_buttons[i].set_pressed_no_signal(i == 0)
		_shown_category = 0
	_watch_fps(delta)
	# Panels are rebuilt on a timer, but never mid-click (that would eat the click).
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	# Neither waits while the pointer rests on one of their tooltips (UiKit.reading_tip).
	_fast_t -= delta
	if _fast_t <= 0.0:
		_fast_t = 0.3
		if not (is_instance_valid(Game.selected) and UiKit.reading_tip(_info_body, 0.3)):
			_update_info()
	_slow_t -= delta
	if _slow_t <= 0.0:
		_slow_t = 1.0
		_update_badges()
		_drop_stale_messages()
		# A mission's clock sits under the status bar: the messages go below it.
		var clock := Game.in_mission() and Game.mission.status != "editing"
		_messages.position.y = 108.0 if clock else 92.0
		if _guests.is_hovered():
			_refresh_guests_tip()
		if _window.visible and not UiKit.reading_tip(_window_body, 1.0):
			_fill_window()


var _hidden_hint: Label   # "F1 shows the interface", for a moment after it is hidden


## The hide-interface key: everything on screen goes, for looking at the park,
## and comes back on the next press. A note says how for a few seconds.
func toggle_interface() -> void:
	_root.visible = not _root.visible
	if _hidden_hint == null:
		_hidden_hint = Label.new()
		_hidden_hint.add_theme_font_size_override("font_size", 14)
		_hidden_hint.add_theme_color_override("font_color", Palette.PLATE_PAPER)
		_hidden_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		_hidden_hint.add_theme_constant_override("outline_size", 4)
		_hidden_hint.position = Vector2(14, 12)
		_hidden_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_hidden_hint)
	_hidden_hint.text = "%s shows the interface" % Keys.short("hide_ui")
	_hidden_hint.visible = not _root.visible
	_hidden_hint.modulate.a = 1.0
	if _hidden_hint.visible:
		var fade := create_tween()
		fade.tween_interval(2.5)
		fade.tween_property(_hidden_hint, "modulate:a", 0.0, 1.0)


## "  ($3,000)", or nothing for an objective without a reward.
static func reward_text(o: Dictionary) -> String:
	return "  ($%s)" % thousands(int(o["reward"])) if int(o["reward"]) > 0 else ""


## Red counts on the dock for things that need the player.
func _update_badges() -> void:
	var trouble := 0
	for d in Game.dinosaurs:
		if not d.dead and (d.loose or d.sick or not d.problems().is_empty()):
			trouble += 1
	if Game.reserve:
		if Game.plot != null and _dock.has("journal"):
			if _window_kind == "journal":
				Game.plot.mark_read()
			(_dock["journal"] as IconButton).set_badge(Game.plot.unread)
		return
	(_dock["dinos"] as IconButton).set_badge(trouble + Game.research.hatchlings.size())
	if _window_kind == "research":
		Game.paleo.mark_seen()
	(_dock["research"] as IconButton).set_badge(Game.paleo.unseen_count())
	(_dock["finances"] as IconButton).set_badge(1 if Game.money < 0 else 0)
	if Game.plot != null:
		if _window_kind == "journal":
			Game.plot.mark_read()
		(_dock["journal"] as IconButton).set_badge(Game.plot.unread)
	if _window_kind == "manager":
		Game.manager.mark_seen()
	(_dock["manager"] as IconButton).set_badge(Game.manager.unseen_count())


## If the game runs slowly for a while, suggest a lower graphics preset (once).
func _watch_fps(delta: float) -> void:
	if _fps_advised or Game.speed <= 0.0 or Settings.preset == 0 or not get_window().has_focus():
		return
	_fps_time += delta
	_fps_samples += Engine.get_frames_per_second() * delta
	if _fps_time < 30.0:
		return
	var avg := _fps_samples / _fps_time
	_fps_time = 0.0
	_fps_samples = 0.0
	if avg < 40.0:
		_fps_advised = true
		Game.post("The game is running at about %d fps. A lower graphics preset (Menu > Graphics) will make it smoother." % roundi(avg), "warn")


## Building the report can measure every exhibit. Only do that for a reader.
func _refresh_guests_tip() -> void:
	_guests.tooltip_text = guests_tooltip() + "\n\nClick for ticket price and details."


## Explains how many guests can come and how fast, for the Guests counter.
func guests_tooltip() -> String:
	var r := ParkSim.forecast()
	var lines: Array[String] = []
	var day_guests := Game.day_visitors()
	lines.append("Guests in the park: %d (%d on a day ticket, %d staying at a resort)" % [Game.visitors.size(), day_guests, Game.visitors.size() - day_guests])
	lines.append("Day guests your dinosaurs draw at once: about %d" % int(r["cap"]))
	if not ParkSim.entrance_open():
		lines.append("No guests can arrive: build the park entrance first.")
		return "\n".join(lines)
	if Game.closed:
		lines.append("The park is closed: nobody is arriving.")
		return "\n".join(lines)
	var per_day := float(r["rate"]) * Game.DAY_LENGTH
	lines.append("Arriving: about %d per day ($%d a ticket, children $%d, seniors $%d)" % [roundi(per_day), Game.entrance_fee, Game.ticket_for("Child"), Game.ticket_for("Senior")])
	lines.append("")
	lines.append("Attraction %.1f = dinosaur wow %.1f x variety %.2f (%d species)" % [r["attraction"], r["base"], r["variety"], r["species"]])
	var dinos: Array = r["dinos"]
	if dinos.is_empty():
		lines.append("  No dinosaurs on show yet. Guests come for dinosaurs!")
	dinos.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	for k in mini(dinos.size(), 12):
		var d: Array = dinos[k]
		lines.append("  %s  +%.1f%s" % [d[0], d[1], "" if d[2] == "" else "  (%s)" % d[2]])
	if dinos.size() > 12:
		lines.append("  ...and %d more" % (dinos.size() - 12))
	lines.append("")
	lines.append("Day guests drawn = (%.1f + %.1f per point of attraction) x %d open entrance%s. Resort guests come on top" % [ParkSim.BASE_CAP, ParkSim.CAP_PER_WOW, int(r["gates"]), "" if int(r["gates"]) == 1 else "s"])
	if float(r["ease"]) < 0.995:
		lines.append("A park this big draws less from each further animal: %d of the %d guests that sum gives. The draw eases off from %d an entrance and is slow to pass %d." % [int(r["cap"]), int(r["plain"]), int(ParkSim.EASE_FROM), 600])
	if int(r["gates"]) == 1 and BuildTool.entrance_building(1) == null:
		lines.append("A second entrance brings another stream of guests. In Operations, it costs $%s to build and $%s a day to run." % [thousands(Game.SECOND_ENTRANCE_COST), thousands(Game.SECOND_ENTRANCE_UPKEEP)])
	lines.append("Arrival speed multipliers:")
	lines.append("  Rating     x%.2f%s" % [r["rating_f"], "  (no rating yet)" if not Game.has_rating() else ""])
	lines.append("  Ticket     x%.2f  (fair price about $%d)" % [r["price_f"], int(Game.FEE_ANCHOR)])
	if float(r["storm_f"]) < 1.0:
		lines.append("  Storm      x%.2f" % r["storm_f"])
	if Game.marketing != null and absf(float(r.get("market", 1.0)) - 1.0) >= 0.005:
		lines.append("Marketing  x%.2f on the draw and arrivals (reputation, campaigns, billboards, a launch: Marketing window)" % float(r["market"]))
	lines.append("")
	lines.append("More guests: more and bigger dinosaurs, more species, healthy adults, a better rating.")
	return "\n".join(lines)


# --- Marketing ----------------------------------------------------------------

## The Marketing window (Game.marketing): reputation and the press, campaigns,
## a launch, billboards and the mascot.
func _fill_marketing(body: VBoxContainer) -> void:
	var mk := Game.marketing
	if mk == null:
		return
	var rep := mk.reputation
	_bar(body, "Reputation", rep / 100.0, 96, "%d" % roundi(rep))
	var f := mk.draw_factor()
	var parts: Array[String] = []
	for p: Array in mk.draw_parts():
		if absf(float(p[1]) - 1.0) >= 0.005:
			parts.append("%s x%.2f" % [p[0], p[1]])
	var more := ("%d%% more" % roundi((f - 1.0) * 100.0)) if f >= 1.0 else ("%d%% fewer" % roundi((1.0 - f) * 100.0))
	_text(body, "%s. Marketing brings %s guests than none would%s." % [Marketing.rep_word(rep), more, (" (%s)" % ", ".join(parts)) if not parts.is_empty() else ""], DIM)
	_text(body, "It drifts toward %d, from the rating, the species on show and billboards. Bad news pulls it down at once. Campaigns win it back." % roundi(mk.target()), DIM)
	_text(body, "")
	_text(body, "In the papers", ACCENT)
	if mk.press.is_empty():
		_text(body, "Nothing yet.", DIM)
	for i in range(mk.press.size() - 1, maxi(-1, mk.press.size() - 7), -1):
		var p: Dictionary = mk.press[i]
		var d := float(p["delta"])
		_text(body, "Day %d  \"%s\"  %s%d" % [int(p["day"]), String(p["text"]), "+" if d >= 0.0 else "", roundi(d)], GOOD if d > 0.0 else WARN)
	_text(body, "")
	_text(body, "Campaigns", ACCENT)
	if not Advisor.park_open():
		_text(body, "Open the park first.", DIM)
	for a: String in Marketing.AUDIENCES:
		var info: Dictionary = Marketing.AUDIENCES[a]
		var row := HBoxContainer.new()
		body.add_child(row)
		var name_l := _label(row, String(info["name"]))
		name_l.custom_minimum_size = Vector2(110, 0)
		name_l.tooltip_text = String(info["desc"])
		name_l.mouse_filter = Control.MOUSE_FILTER_PASS
		var cost := int(info["cost"])
		_label(row, "$%s a day" % thousands(cost)).custom_minimum_size = Vector2(100, 0)
		var aa := a
		if mk.running(a):
			var left := mk.days_left(a)
			_label(row, "%d day%s left, %d%%" % [left, "" if left == 1 else "s", roundi(mk.strength(a) * 100.0)]).custom_minimum_size = Vector2(150, 0)
			_button(row, "Stop", func() -> void:
				mk.stop_campaign(aa)
				_fill_window(), "Stop paying for it. What it has built up fades over %d days." % int(Marketing.FADE_DAYS))
			continue
		if mk.strength(a) > 0.0:
			_label(row, "fading, %d%%" % roundi(mk.strength(a) * 100.0)).custom_minimum_size = Vector2(90, 0)
		for days: int in Marketing.CAMPAIGN_DAYS:
			var dd := days
			var b := _button(row, "%d days" % days, func() -> void:
				mk.start_campaign(aa, dd)
				_fill_window(), "%s\n$%s a day, $%s in all. Up to %d%% more guests once it has built up (half a day). It fades over %d days after it ends." % [String(info["desc"]), thousands(cost), thousands(cost * days), roundi(float(info["draw"]) * 100.0), int(Marketing.FADE_DAYS)])
			b.disabled = mk.campaign_problem(a, days) != ""
	_text(body, "Running now: $%s a day." % thousands(mk.campaign_cost()), DIM)
	var mix := {"Child": 0, "Senior": 0, "wealthy": 0}
	var n := 0
	for v in Game.visitors:
		if v.dead or v.staying:
			continue
		n += 1
		if mix.has(v.age_group):
			mix[v.age_group] += 1
		if mix.has(v.audience):
			mix[v.audience] += 1
	if n > 0:
		_text(body, "Guests now: children %d%%, seniors %d%%, wealthy %d%%." % [
			roundi(100.0 * mix["Child"] / n), roundi(100.0 * mix["Senior"] / n), roundi(100.0 * mix["wealthy"] / n)], DIM)
	var tastes := Taste.mix()
	if int(tastes["n"]) > 0:
		var bits: Array[String] = []
		for t in Taste.KINDS:
			bits.append("%s %d%%" % [Taste.many(t).to_lower(), roundi(float(tastes[t]) * 100.0)])
		_text(body, "Here for: %s." % ", ".join(bits), DIM)
	_text(body, "")
	_text(body, "Launch", ACCENT)
	if not mk.launch.is_empty():
		var l := mk.launch
		var lname := Marketing.launch_name(l)
		if Game.day < int(l["day"]):
			var ok := Marketing.ready(l)
			_text(body, "The %s launch is on day %d. %s" % [lname, int(l["day"]),
				"It's ready." if ok else ("Not on show yet. Have it ready by that morning." if String(l["kind"]) == "species" else "Not built yet. Build it before that morning.")], GOOD if ok else WARN)
		elif mk.launch_result == "on":
			_text(body, "Launch day: crowds have come for the %s." % lname, GOOD)
		else:
			_text(body, "Launch day: the %s isn't there and the guests know it." % lname, BAD)
	else:
		_text(body, "Announce a new species or a new kind of attraction %d days ahead for $%s. On the day %d%% more guests come. If it isn't ready by that morning, the crowd still comes, goes home let down, and the papers say so." % [Marketing.LAUNCH_LEAD, thousands(Marketing.LAUNCH_COST), roundi((Marketing.LAUNCH_DRAW - 1.0) * 100.0)], DIM)
		var opts := mk.launch_options()
		if opts.is_empty():
			_text(body, "Nothing to launch now: no new species with a genome and no new attraction unlocked.", DIM)
		var flow := HFlowContainer.new()
		body.add_child(flow)
		for o: Dictionary in opts:
			var oo := o
			var b := _button(flow, String(o["name"]), func() -> void:
				mk.announce(String(oo["kind"]), String(oo["key"]))
				_fill_window(), "Announce the %s for day %d." % [String(o["name"]), Game.day + Marketing.LAUNCH_LEAD])
			b.disabled = mk.launch_problem() != ""
	_text(body, "")
	_text(body, "Billboards and the mascot", ACCENT)
	var boards := mk.billboards()
	_text(body, "%d billboard%s: %d%% more guests. Each one adds less. Build them from Operations." % [boards, "" if boards == 1 else "s", roundi(Marketing.billboard_draw_of(boards) * 100.0)], DIM)
	_button(body, "Build a billboard ($%s)" % thousands(int(Game.BUILDINGS["billboard"]["cost"])), func() -> void:
		build_tool.set_tool("building", "billboard"), "Pick the Billboard tool.")
	if mk.mascot == "":
		_text(body, "No mascot. A souvenir line of one species sells best when it is the one guests watch most.", DIM)
	else:
		_text(body, "Mascot: %s. Pull %d%% (how popular it is against the most watched species). More guests buy souvenirs, pay a little more and spread the word." % [String(Game.SPECIES[mk.mascot]["name"]), roundi(mk.mascot_pull() * 100.0)])
	if Game.count_buildings_of_type("souvenir_shop") == 0:
		_text(body, "A mascot needs a Souvenir Shop to sell it.", DIM)
	var top := Marketing.most_popular()
	var flow2 := HFlowContainer.new()
	body.add_child(flow2)
	for sp: String in Game.species_on_show(true):
		if sp == mk.mascot:
			continue
		var ss := sp
		var label := String(Game.SPECIES[sp]["name"]) + (" (most watched)" if sp == top else "")
		var b := _button(flow2, label, func() -> void:
			mk.set_mascot(ss)
			_fill_window(), "Make the %s the mascot for $%s." % [String(Game.SPECIES[sp]["name"]), thousands(Marketing.MASCOT_COST)])
		b.disabled = Game.money < Marketing.MASCOT_COST


# --- Small helpers -----------------------------------------------------------

## Panels are rebuilt from scratch on a timer. While the old rows are gone and
## the new ones not yet laid out, the scroll area would briefly be too short
## and clamp the scroll position (the list jumped back up as you scrolled to
## the bottom). So the panel keeps its height until the next frame, when the
## new rows have been measured.
func _hold_height(box: Control) -> void:
	box.custom_minimum_size.y = box.size.y
	if not get_tree().process_frame.is_connected(_release_heights):
		get_tree().process_frame.connect(_release_heights, CONNECT_ONE_SHOT)


func _release_heights() -> void:
	_window_body.custom_minimum_size.y = 0.0
	_info_body.custom_minimum_size.y = 0.0
	# The window grows both ways from its middle: its rows may move under the pointer.
	UiKit.keep_hover(_window_body)


## Empties a panel for its new rows; the control under the pointer stays
## hovered through the rebuild (`UiKit.clear`).
func _clear(box: Node) -> void:
	UiKit.clear(box)


func _text(parent: Node, text: String, color := UiKit.TEXT) -> Label:
	var l := _label(parent, text)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(280, 0)
	return l


func _bar(parent: Node, name: String, value: float, name_width := 96, suffix := "") -> void:
	# The shared meter (UiKit): a track shows even when the bar is empty, so an
	# empty bar no longer looks like a missing one.
	UiKit.meter(parent, name, value, name_width, suffix)


func _fit_messages() -> void:
	var left := _dock_right() + 8.0 if _dock_panel.position.y < 150.0 else 14.0
	if _window.visible and _window.position.y < 150.0:
		left = _window.get_rect().end.x + 8.0
	var right := _info.position.x if _info.visible else _root.size.x
	_messages.position.x = left
	_messages.size.x = clampf(right - left - 10.0, 140.0, 700.0)


func _on_message(text: String, kind: String) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Palette.PLATE_PAPER)
	l.add_theme_color_override("font_outline_color", MESSAGE_COLORS.get(kind, UiKit.TEXT))
	l.add_theme_constant_override("outline_size", 4)
	_messages.add_child(l)
	while _messages.get_child_count() > 7:
		var old := _messages.get_child(0)
		_messages.remove_child(old)
		old.queue_free()
	var fade := Timer.new()
	fade.one_shot = true
	fade.wait_time = 10.0
	fade.autostart = true
	fade.timeout.connect(l.queue_free)
	l.add_child(fade)


# --- Achievements -------------------------------------------------------------

## A small card at the top of the screen, in the middle, for a few seconds:
## one at a time, never in the way of a click. It is also logged in the
## Notifications window.
func _on_achievement(id: String) -> void:
	var a := Achievements.find(id)
	Game.post("Achievement: %s. %s" % [a["title"], a["text"]], "good", true)
	_toasts.append(id)


func _update_toast(delta: float) -> void:
	if _toast == null:
		if _toasts.is_empty():
			return
		var a := Achievements.find(String(_toasts.pop_front()))
		_toast = PanelContainer.new()
		_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_toast.offset_top = 10
		_toast.modulate.a = 0.0
		_root.add_child(_toast)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 8)
		_toast.add_child(row)
		row.add_child(Achievements.medal(true, false))
		var l := _label(row, "Achievement:  %s" % a["title"])
		l.add_theme_color_override("font_color", ACCENT)
		_toast_t = 0.0
		Audio.ui("msg_good")
		return
	_toast_t += delta
	_toast.modulate.a = 0.92 * clampf(minf(_toast_t / 0.4, (TOAST_TIME - _toast_t) / 0.8), 0.0, 1.0)
	if _toast_t >= TOAST_TIME:
		_toast.queue_free()
		_toast = null


# --- The welcome to a new park ---------------------------------------------------

## Dave and Paula introduce themselves and the way to opening day. Shown once,
## when a new park starts (main); the game waits until it is closed.
## A new nature reserve: what it is, and the offer to stock it.
func show_reserve_welcome() -> void:
	if _welcome != null:
		return
	var text := "No park, no guests and no money. The island belongs to the animals.\n\n" \
		+ "Release dinosaurs from the Herbivores and Carnivores tabs. They form herds and packs, graze, hunt, fight their rivals, breed, grow old and die. " \
		+ "The Livestock Feeder adds goats and pigs. Terrain shapes the ground, the water and the forest.\n\n" \
		+ "The Reserve window shows how the numbers go."
	_welcome = UiKit.modal(self, "A nature reserve", text, [
		["Stock the island for me", func() -> void:
			var n: int = Game.wildlife.stock_island()
			Game.post("%d animals released across the island." % n, "good")
			_close_reserve_welcome(), "Releases herds of each herbivore, a raptor pack, a pair of each big carnivore and herds of goats and pigs."],
		["Start with an empty island", _close_reserve_welcome, "Close this and release what you like."]], true)


func _close_reserve_welcome() -> void:
	UiKit.close_modal(_welcome)
	_welcome = null


func show_welcome() -> void:
	if _welcome != null or DisplayServer.get_name() == "headless":
		return
	var dave := Game.manager.ensure_name()
	var paula := Game.paleo.ensure_name()
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	for part: Array in [
		["manager", "%s, park manager" % dave,
			"Morning, boss. I'm %s. I'll run the park with you and tell you what I'd do next, from today until the place runs itself. " % dave
			+ "The investors have already paid for the bare essentials: the Park Headquarters and the Park Entrance cost you nothing. The rest comes out of the $%s they have put in the bank.\n\n" % thousands(Game.money)
			+ "They have one condition. The gates stay shut until there is something to see, so the entrance can't be built before we have an office and at least one dinosaur in an exhibit. Start with the Park Headquarters (Operations). I'll take you through it a step at a time, and you can ask me anything in the Manager window (%s)." % Keys.short("advice")],
		["paleo", "%s, head paleontologist" % paula,
			"And I'm %s. The dinosaurs are my side of things: digs, studies and hatching. I've brought one complete genome with me, %s, so give me a Hatchery and an enclosure and I'll have your first animal ready. If you have a question for me, ask %s. He knows where to find me." % [
				paula, Game.SPECIES["edmontosaurus"]["name"], dave]]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		col.add_child(row)
		row.add_child(Portrait.new(String(part[0]), 112.0))
		var says := VBoxContainer.new()
		row.add_child(says)
		var who := _label(says, String(part[1]))
		who.add_theme_color_override("font_color", DIM)
		who.add_theme_font_size_override("font_size", 13)
		var text := _label(says, String(part[2]))
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size = Vector2(520, 0)
	_welcome = UiKit.modal(self, "Welcome to your island", col, [["Let's build a park", _close_welcome, "Close this and start."]], true)


func _close_welcome() -> void:
	if _welcome == null:
		return
	UiKit.close_modal(_welcome)
	_welcome = null
	# No tool picked for the player (Matt, 2026-12-13: let him think about
	# how he wants to lay out the park first). Dave's advice points the way.
	Game.manager.review()


# --- Messages with buttons (park manager's advice) ----------------------------

## A message with buttons (Game.post_actions). It arrives as a slim card: who
## says it (an adviser's face) and the title on one line, a little see-through.
## Pointing at the card opens it (`_open_advice`): the reason and the buttons.
## It goes when a button is pressed, when it no longer applies ("alive") or
## after a while.
func _on_action_message(msg: Dictionary) -> void:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.custom_minimum_size = Vector2(ADVICE_WIDTH, 0)
	if msg.has("alive"):
		p.set_meta("alive", msg["alive"])
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var face := Portrait.has(String(msg.get("icon", "")))
	if face:
		# An adviser speaking: their face beside what they say.
		var across := HBoxContainer.new()
		across.add_theme_constant_override("separation", 8)
		p.add_child(across)
		var pic := Portrait.new(String(msg["icon"]), ADVICE_FACE)
		pic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		pic.tooltip_text = String(msg.get("from", ""))
		across.add_child(pic)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		across.add_child(col)
	else:
		p.add_child(col)
	var color: Color = MESSAGE_COLORS.get(String(msg.get("kind", "info")), UiKit.TEXT)
	var head := HBoxContainer.new()
	col.add_child(head)
	if msg.has("icon") and not face:
		var ic := IconButton.new(String(msg["icon"]), String(msg.get("from", "")))
		ic.flat = true
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic.custom_minimum_size = Vector2(26, 24)
		head.add_child(ic)
	var who: Label = null
	if msg.has("from"):
		who = _label(head, String(msg["from"]) + ":")
		who.add_theme_color_override("font_color", DIM)
		who.add_theme_font_size_override("font_size", 13)
		# The face says who it is until the card is opened.
		who.visible = not face
	if msg.has("title"):
		var t := _label(head, String(msg["title"]))
		t.add_theme_color_override("font_color", color)
		t.add_theme_font_size_override("font_size", 14)
		# One width whatever the title: a long one is cut short until opened.
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.clip_text = true
		t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		t.tooltip_text = String(msg["title"])
		t.mouse_filter = Control.MOUSE_FILTER_PASS
		p.set_meta("title", t)
	var more := VBoxContainer.new()
	more.add_theme_constant_override("separation", 3)
	more.visible = false
	col.add_child(more)
	var body := _label(more, String(msg.get("text", "")))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(ADVICE_WIDTH - 72.0, 0)
	p.set_meta("body", body)
	body.add_theme_font_size_override("font_size", 14)
	var actions: Array = msg.get("actions", [])
	if not actions.is_empty():
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 6)
		row.add_theme_constant_override("v_separation", 4)
		more.add_child(row)
		for a: Array in actions:
			var cb: Callable = a[1]
			var b := _button(row, String(a[0]), func() -> void:
				cb.call()
				if is_instance_valid(p):
					p.queue_free()
				if _window.visible:
					_fill_window(), String(a[2]) if a.size() > 2 else "")
			b.add_theme_font_size_override("font_size", 14)
	p.set_meta("rank", ["info", "good", "warn", "alert"].find(String(msg.get("kind", "info"))))
	p.set_meta("more", more)
	p.modulate.a = ADVICE_QUIET
	_advice.add_child(p)
	if p.has_meta("title"):
		# Closed, the card is only as wide as its whole title (_size_advice).
		# A label that trims its text asks for no width, so measure the words.
		var t: Label = p.get_meta("title")
		var words := t.get_theme_font("font").get_string_size(t.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, t.get_theme_font_size("font_size")).x
		p.custom_minimum_size.x = 0.0
		p.set_meta("fit", ceilf(p.get_combined_minimum_size().x + words) + 4.0)
		_size_advice(p)
	# At most three: the oldest of the least pressing goes first.
	while _advice.get_child_count() > 3:
		var old: Node = null
		for c in _advice.get_children():
			if old == null or int(c.get_meta("rank", 0)) < int(old.get_meta("rank", 0)):
				old = c
		_advice.remove_child(old)
		old.queue_free()
	var fade := Timer.new()
	fade.name = "Fade"
	fade.one_shot = true
	fade.wait_time = 30.0
	fade.autostart = true
	fade.timeout.connect(p.queue_free)
	p.add_child(fade)


## Opens the advice card under the mouse (the reason and the buttons) and
## closes the others. An open card does not time out.
func _open_advice() -> void:
	var at := _advice.get_global_mouse_position()
	for c in _advice.get_children():
		var card := c as Control
		if card == null or not card.has_meta("more"):
			continue
		var open := _advice.visible and card.get_global_rect().has_point(at)
		var more: Control = card.get_meta("more")
		if more.visible == open:
			continue
		more.visible = open
		_size_advice(card)
		if card.has_meta("title"):
			# Opened, a long title is shown whole.
			var t: Label = card.get_meta("title")
			t.clip_text = not open
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if open else TextServer.AUTOWRAP_OFF
			t.custom_minimum_size.x = (card.custom_minimum_size.x - 72.0) if open else 0.0
		card.modulate.a = 1.0 if open else ADVICE_QUIET
		var fade := card.get_node_or_null("Fade") as Timer
		if fade != null:
			fade.paused = open


## Keeps the advisers' messages in the bottom left corner of the screen, under
## the dock. When the build bar or its flyout reaches toward that corner the
## cards narrow to stay beside it (the title is clipped, pointing opens it);
## only with no room at all (`ADVICE_NARROW`) do they stand on top of it, and
## never over the dock: cards that do not fit there wait hidden.
func _place_advice() -> void:
	var floor_y := _root.size.y - 12.0
	var w := ADVICE_WIDTH
	if _bottom_col != null and _bottom_col.visible:
		var room := _bottom_col.position.x - ADVICE_LEFT - 8.0
		if room < ADVICE_NARROW:
			floor_y = _bottom_col.position.y - 8.0
		else:
			w = minf(w, room)
	for c in _advice.get_children():
		var card := c as Control
		if card != null and card.has_meta("body"):
			card.set_meta("full", w)
			_size_advice(card)
	# Never over the dock: with no room between it and the floor, the oldest
	# cards wait hidden until there is (newest at the bottom).
	var roof := 0.0
	if _dock_panel != null and _dock_panel.visible:
		roof = _dock_panel.get_global_rect().end.y - _root.get_global_rect().position.y + 8.0
	var live: Array[Control] = []
	for c in _advice.get_children():
		var card := c as Control
		if card != null and not card.is_queued_for_deletion():
			card.visible = true
			live.append(card)
	_open_advice()
	var h := _advice.get_combined_minimum_size().y
	var sep := float(_advice.get_theme_constant("separation"))
	for card in live:
		if floor_y - h >= roof:
			break
		h -= card.get_combined_minimum_size().y + sep
		card.visible = false
	h = maxf(h, 0.0)
	_advice.offset_left = ADVICE_LEFT
	_advice.offset_bottom = floor_y - _root.size.y
	_advice.offset_top = _advice.offset_bottom - h
	var cards := 0
	for c in _advice.get_children():
		if not c.is_queued_for_deletion() and c.has_meta("more"):
			cards += 1
	_advice_hint.visible = cards > 0 and _advice.visible and rig != null and rig.walking() and not rig.cursor_free()
	_advice_hint.position = Vector2(ADVICE_LEFT + 4.0, floor_y - h - 22.0)


## An advice card's width: closed, as wide as its title (up to the room there
## is); opened, the full width for the reason and the buttons (Matt,
## 2026-12-15: the panes felt too intrusive).
func _size_advice(card: Control) -> void:
	var full: float = card.get_meta("full", ADVICE_WIDTH)
	var open := (card.get_meta("more") as Control).visible
	var w := full if open else minf(full, float(card.get_meta("fit", full)))
	if card.custom_minimum_size.x != w:
		card.custom_minimum_size.x = w
	var body := card.get_meta("body") as Control
	if body.custom_minimum_size.x != full - 72.0:
		body.custom_minimum_size.x = full - 72.0


## Removes messages with buttons whose advice has been dealt with.
func _drop_stale_messages() -> void:
	for c in _advice.get_children():
		if c.has_meta("alive") and not (c.get_meta("alive") as Callable).call():
			c.queue_free()


## "Show me" on a piece of advice: look at the place, open the window, pick the tool.
func _show_advice(show: Dictionary) -> void:
	if show.has("cell"):
		if rig.walking():
			rig.toggle_walk()
		rig.focus(Game.map.cell_center(show["cell"]))
	if show.has("window"):
		open_window(String(show["window"]))
	if show.has("map"):
		set_map_mode(String(show["map"]))
	if show.has("tool"):
		var t: Array = show["tool"]
		build_tool.set_tool(String(t[0]), String(t[1]))


func toggle_manager() -> void:
	_toggle_window("manager")


## Puts the typed question to the manager and shows his answer at the top.
func _ask_dave() -> void:
	var text := _ask_edit.text.strip_edges()
	if text == "" or Game.manager == null or not Game.manager.active():
		return
	# The camera orbits the player, vehicle or point being inspected.
	Game.manager.ask(text, rig.target)
	_ask_edit.clear()
	_fill_window()
	_window_scroll.scroll_vertical = 0


## A click outside the question box ends typing. Scrolling through the answers
## while composing a question should leave the caret where it was.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and _ask_edit != null and _ask_edit.has_focus() \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE] \
			and not _ask_edit.get_global_rect().has_point((event as InputEventMouseButton).position):
		_ask_edit.release_focus()
	if event is InputEventMouseButton and event.pressed and _name_edit != null and _name_edit.visible \
			and not _name_edit.get_global_rect().has_point((event as InputEventMouseButton).position):
		_end_rename(true)


## The answers to the last questions put to the manager, newest first, the
## newest with its "Show me" and one-click buttons.
func _fill_answers(body: VBoxContainer, m: Manager) -> void:
	for k in range(m.asked.size() - 1, -1, -1):
		var a: Dictionary = m.asked[k]
		var newest := k == m.asked.size() - 1
		var asked := _text(body, "You: %s" % String(a["q"]), Palette.OCHRE_LIGHT if newest else DIM)
		asked.add_theme_font_size_override("font_size", 14 if newest else 13)
		var said := _text(body, "%s: %s" % [m.person_name, String(a["text"])], UiKit.TEXT if newest else DIM)
		said.add_theme_font_size_override("font_size", 15 if newest else 14)
		if newest:
			var buttons := HBoxContainer.new()
			buttons.add_theme_constant_override("separation", 6)
			var it := m.find(String(a["advice"]))
			var show: Dictionary = a["show"]
			var advice_show: Dictionary = it.get("show", {})
			if not it.is_empty():
				for b: Array in m.buttons(it):
					if String(b[0]) in ["Dismiss", "Show me"]:
						continue
					var cb: Callable = b[1]
					_button(buttons, String(b[0]), func() -> void:
						cb.call()
						_fill_window(), String(b[2]))
			if not show.is_empty() or not advice_show.is_empty():
				_button(buttons, "Show me", func() -> void:
					var target := Dave.destination(show, advice_show)
					if target.has("tool") and rig.walking():
						rig.toggle_walk()
						if rig.walking():
							return
					m.show_requested.emit(target), "Look at what this is about.")
			if buttons.get_child_count() > 0:
				body.add_child(buttons)
			else:
				buttons.free()
		_text(body, "")
	if m.asked.is_empty():
		_text(body, "Type a question above: \"How much did we make yesterday?\", \"Are any dinosaurs sick?\", \"How do I unlock the viewing dome?\"", DIM).add_theme_font_size_override("font_size", 13)
		_text(body, "")


class AdviceCard:
	var panel: Control
	var title: Label
	var reason: Label
	var bindings: Array


class ManagerPage:
	var header := VBoxContainer.new()
	var header_bindings: Array = []
	var empty: Label
	var cards: Array[AdviceCard] = []


var _manager_page: ManagerPage


## Apply and Dismiss use the id, but Show me captures the actual destination.
static func _advice_bindings(it: Dictionary) -> Array:
	if it.is_empty():
		return []
	return [it["id"], it["prio"], (it["action"] as Dictionary).get("label", ""), it["show"]]


func _fill_manager(body: VBoxContainer) -> void:
	var m := Game.manager
	m.mark_seen()
	if _manager_page == null:
		_clear(body)
		_manager_page = ManagerPage.new()
		body.add_child(_manager_page.header)
		_manager_page.empty = _text(body, "Nothing needs your attention at the moment.", GOOD)
	var page := _manager_page
	var office := _from_office and Game.player != null and Game.player.at_desk
	var linked := {} if m.asked.is_empty() else m.find(String(m.asked.back()["advice"]))
	var header := [office, m.ensure_name(), Game.paleo.ensure_name(), m.asked, _advice_bindings(linked)]
	if page.header_bindings != header:
		page.header_bindings = header.duplicate(true)
		_clear(page.header)
		_office_back(page.header)
		_manager_header(page.header, m)
		_fill_answers(page.header, m)
	page.empty.visible = m.items.is_empty()
	# A survey can reorder up to Advisor.MAX_ITEMS cards. Reuse each at most
	# once, even if two findings have the same id.
	var previous := page.cards
	page.cards = []
	for it in m.items:
		var bindings := _advice_bindings(it)
		var index := previous.find_custom(func(c: AdviceCard) -> bool: return c.bindings == bindings)
		var row: AdviceCard
		if index < 0:
			row = _advice_card(body, m, it)
			row.bindings = bindings.duplicate(true)
		else:
			row = previous.pop_at(index)
			row.title.text = it["title"]
			row.reason.text = it["text"]
		var slot := page.empty.get_index() + 1 + page.cards.size()
		if row.panel.get_index() != slot:
			UiKit.keep_hover(body)
			body.move_child(row.panel, slot)
		page.cards.append(row)
	if not previous.is_empty():
		UiKit.keep_hover(body)
		for row in previous:
			body.remove_child(row.panel)
			row.panel.queue_free()


func _manager_header(body: VBoxContainer, m: Manager) -> void:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	body.add_child(head)
	head.add_child(Portrait.new("manager", 72.0))
	var who := _text(head, "%s, park manager and chief adviser. He reviews the park every hour and a half and re-checks one-click changes before making them. Research questions go through him to %s, the head paleontologist." % [m.ensure_name(), Game.paleo.ensure_name()], DIM)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(head, "Review now", func() -> void:
		m.review()
		_fill_window(), "Ask the manager to go over the park again now.").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_text(body, "")


## Both advisers use the same card and button callbacks.
func _advice_card(body: VBoxContainer, m: Advisor, it: Dictionary) -> AdviceCard:
	# Cards (2026-12-12): the edge and the tag say how pressing it is.
	var labels := ["Suggestion", "Worth doing", "Important", "Urgent"]
	var colors := [DIM, Palette.VIOLET_SHADE, WARN, BAD]
	var prio := clampi(int(it["prio"]), 0, 3)
	var card := UiKit.stripe_card(body, colors[prio])
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	card.add_child(top)
	var title := _label(top, String(it["title"]))
	title.add_theme_color_override("font_color", colors[prio] if prio >= 2 else ACCENT)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(UiKit.chip(String(labels[prio]), colors[prio]))
	var why := _text(card, String(it["text"]), UiKit.TEXT)
	why.add_theme_font_size_override("font_size", 14)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	card.add_child(buttons)
	for a: Array in m.buttons(it):
		var cb: Callable = a[1]
		_button(buttons, String(a[0]), func() -> void:
			cb.call()
			_fill_window(), String(a[2]))
	var row := AdviceCard.new()
	row.panel = card.get_parent() as Control
	row.title = title
	row.reason = why
	return row


func _label(parent: Node, text := "") -> Label:
	var l := Label.new()
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l


func _button(parent: Node, text: String, cb: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## An amount of money with its sign before the dollar: "-$8,000", "$950".
static func dollars(v: int) -> String:
	return ("-$" if v < 0 else "$") + thousands(absi(v))


static func thousands(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + s + out
