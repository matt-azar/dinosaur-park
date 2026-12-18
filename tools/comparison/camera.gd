# reference.py --probe tools/comparison/camera.gd --method _brush_test
# --marker "CAMERA PROBE PASS" -- --brushtest --cells=128 --speed=0
# "--inputbot=0.1:F3;0.2:W+;0.35:W-;0.5:to=400,260;0.55:lmb+;0.6:move=30,-10;0.7:lmb-"
	match _frame:
		1:
			rig.target = Vector3(100,4,100)
			rig.set_view(0, deg_to_rad(48.0), 20.0)
			var pan := InputEventPanGesture.new()
			pan.delta = Vector2(3,-2)
			rig._unhandled_input(pan)
			print("CAMERA PROBE pan ", rig.target)
			var mag := InputEventMagnifyGesture.new()
			mag.factor = 2.0
			rig._unhandled_input(mag)
			print("CAMERA PROBE pinch ", rig._want_distance)
			assert(is_equal_approx(rig._want_distance,10.0))
			mag.factor = 0.5
			rig._unhandled_input(mag)
			assert(is_equal_approx(rig._want_distance,20.0))
			rig.zoom_by(0.001)
			assert(rig._want_distance == 8.0)
			rig.zoom_by(1000)
			assert(rig._want_distance == 260.0)
			rig.set_view(0, deg_to_rad(48.0), 20.0)
			for button in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
				var wheel := InputEventMouseButton.new()
				wheel.button_index = button
				wheel.pressed = true
				rig._unhandled_input(wheel)
				print("CAMERA PROBE wheel ",rig._want_distance)
				wheel.shift_pressed = true
				rig._unhandled_input(wheel)
				print("CAMERA PROBE tilt ",rad_to_deg(rig._want_pitch))
			rig.rotate_by(TAU + 0.46)
			rig.toggle_top_down()
			print("CAMERA PROBE overhead ",rad_to_deg(rig._want_pitch))
			rig.toggle_top_down()
			rig.reset_view()
			print("CAMERA PROBE Home ",rig.target," ",rig._want_distance," ",rad_to_deg(rig._want_yaw)," ",rad_to_deg(rig._want_pitch))
			rig.set_view(0, deg_to_rad(48.0), 20.0)
			Settings.set_value("show_stats",false)
		12, 27, 55:
			print("CAMERA PROBE frame ", _frame," ",rig.target," d=",rig.distance," y=",rig._want_yaw," p=",rig._want_pitch," stats=",Settings.show_stats," ",hud._fps.text)
		60:
			print("CAMERA PROBE PASS")
			get_tree().quit()
