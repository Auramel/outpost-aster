extends RefCounted

# A fixed-FPS headless run can finish before the audio thread releases
# the last shot. Only retain IDs while unloading the scene.
static func finish(tree: SceneTree, game: Node) -> int:
	var failures := 0
	var voices := PackedInt64Array()
	for kind in ["AudioStreamPlayer", "AudioStreamPlayer3D"]:
		for voice in game.find_children("*", kind, true, false):
			if voice.has_stream_playback():
				voices.append(voice.get_stream_playback().get_instance_id())
				voice.stop()
	game._stop_audio()
	game.queue_free()
	tree.current_scene = null
	# The dummy mixer uses real time even under --fixed-fps. At high
	# polyphony it can still own retired playbacks from an earlier shot,
	# which are no longer reachable through the player's latest ID.
	var drained := Time.get_ticks_msec() + 180
	for i in 30:
		await tree.process_frame
	while Time.get_ticks_msec() < drained:
		OS.delay_msec(4)
		await tree.process_frame
	var deadline := Time.get_ticks_msec() + 1000
	for playback in voices:
		while is_instance_id_valid(playback) and Time.get_ticks_msec() < deadline:
			await tree.process_frame
		if is_instance_id_valid(playback):
			failures += 1
			printerr("FAIL playback still active")
	return failures
