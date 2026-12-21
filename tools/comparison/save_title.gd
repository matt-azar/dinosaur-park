# Probe _test with --title --titletest in the isolated 0.3.1 checkout.
	for i in 3:
		await get_tree().process_frame
	assert(_model != null and _camera != null)
	var lights := find_children("*", "DirectionalLight3D", true, false)
	var bones := _model.find_children("*", "Skeleton3D", true, false)
	var list := []
	for row: Node in _buttons.get_children():
		if row is Button:
			list.append([row.text, row.position.y, row.size.y])
	print("LOBBY menu ", list)
	var showcase := SaveSystem.read_showcase()
	var platforms := 0
	var stops := 0
	for lot in showcase.buildings:
		if lot.type == "viewing_platform":
			platforms += 1
		if lot.type == "bus_stop":
			stops += 1
	assert(showcase.dinosaurs.size() == 30 and showcase.livestock.animals.size() == 25)
	assert(platforms == 31 and stops == 5)
	print("LOBBY example ", SaveSystem.showcase_summary(), " lots ", showcase.buildings.size(), " platforms ", platforms, " stops ", stops, " livestock ", showcase.livestock.animals.size())
	var initial := _camera.position
	var yaw := _model.rotation.y
	for i in 15:
		await get_tree().process_frame
	print("LOBBY stage lights ", lights.size(), " skeletons ", bones.size(), " camera drift ", _camera.position.distance_to(initial), " yaw ", yaw)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(980, 440)
	_unhandled_input(press)
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(145.0, 0.0)
	_input(move)
	var angle := _model.rotation.y - yaw
	press.pressed = false
	_input(press)
	var initial_spin := _spin
	for i in 20:
		await get_tree().process_frame
	print("LOBBY drag 145 ", angle, " spin from ", initial_spin, " to ", _spin)
	_spin = 0
	_menu.open(0)
	await get_tree().process_frame
	yaw = _model.rotation.y
	var center := get_viewport().get_visible_rect().size * 0.5
	press.position = center
	press.pressed = true
	get_viewport().push_input(press)
	move.position = center + move.relative
	get_viewport().push_input(move)
	press.pressed = false
	get_viewport().push_input(press)
	await get_tree().process_frame
	print("LOBBY turn across menu ", _model.rotation.y - yaw)
	_menu.close()
	_toggle_new()
	await get_tree().process_frame
	var layout := []
	for i in Game.MAP_SIZES.size():
		layout.append([_size_pick.get_item_text(i),_size_pick.is_item_disabled(i),_size_pick.get_item_tooltip(i)])
		if not _size_pick.is_item_disabled(i):
			_size_pick.selected = i
			_size_pick.item_selected.emit(i)
			assert(Settings.map_size == i)
	print("LOBBY choices ", layout," next ",Edition.new_park_size()," preview ",_preview.size)
	var stage := _model
	_model = null
	press.pressed = true
	_unhandled_input(press)
	assert(not _dragging)
	_model = stage
	print("LOBBY PROBE PASS")
	get_tree().quit()
