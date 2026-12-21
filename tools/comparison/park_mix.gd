# reference.py --probe tools/comparison/park_mix.gd --method _brush_test
# --marker "PARK MIX PASS" -- --brushtest --showcase --speed=1
# PARK_PROBE_PCM optionally receives the first 16s of interleaved stereo f32.
	if _frame == 1:
		rig.target = Vector3(193,4.34,47)
		rig.set_view(-3.12,0.10934,13.947)
		Audio.start()
		var capture := AudioEffectCapture.new()
		capture.buffer_length = 2.0
		AudioServer.add_bus_effect(0, capture)
		set_meta("mic", capture)
		set_meta("sample_frames", 0)
		set_meta("mic_start", Time.get_ticks_msec())
		var path := OS.get_environment("PARK_PROBE_PCM")
		if path != "":
			var file := FileAccess.open(path, FileAccess.WRITE)
			assert(file != null)
			set_meta("pcm", file)
		print("PARK MIX rate=", AudioServer.get_mix_rate(), " bank=", Audio.streams.size(), " master=", Settings.vol_master)
	if not has_meta("mic"):
		return
	# The dummy audio driver advances in wall time even with fixed render deltas.
	var mic: AudioEffectCapture = get_meta("mic")
	var n := int(get_meta("sample_frames"))
	var rate := int(AudioServer.get_mix_rate())
	var target := mini(rate * 16, int(float(_frame) * rate / 60))
	var deadline := Time.get_ticks_msec() + 1500
	while n < target:
		var count := mini(mic.get_frames_available(), target - n)
		if count == 0:
			if Time.get_ticks_msec() > deadline:
				print("PARK MIX FAIL no samples after ", n)
				get_tree().quit(1)
				return
			OS.delay_msec(2)
			continue
		var samples := mic.get_buffer(count)
		if has_meta("pcm"):
			var pcm: FileAccess = get_meta("pcm")
			pcm.store_buffer(samples.to_byte_array())
		n += samples.size()
	set_meta("sample_frames", n)
	if _frame % 120 == 0:
		var loops := 0
		for player in Audio._loops:
			loops += int(player.playing)
		print("PARK MIX t=", _frame / 60, " listener=", Audio._listener.global_position, " motors=", loops, " layers=", Audio._amb_want, " fountain=", Audio._fountain_want, " music=", Audio._music_name)
	if _frame == 960:
		if has_meta("pcm"):
			var output: FileAccess = get_meta("pcm")
			output.close()
		assert(mic.get_discarded_frames() == 0)
		assert(n == rate * 16)
		AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
		print("PARK MIX PASS ", n, " frames in ", Time.get_ticks_msec() - int(get_meta("mic_start")), "ms")
		get_tree().quit()
