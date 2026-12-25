extends Node
## Lets Godot use Blood classes from its own threads: the one for sound, those that load, and any other.

var checks := 0
var failures := 0


func check(ok: bool, what: String, got: Variant = null) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what, "" if ok else " got: %s" % [got])


## Waits for something another thread does, but not for long.
func until(what: Callable) -> bool:
	for i in 500:
		if what.call():
			return true
		await get_tree().create_timer(0.01, true, false, true).timeout
	return false


func aside(what: Callable) -> Variant:
	var thread := Thread.new()
	thread.start(what)
	return thread.wait_to_finish()


func _ready() -> void:
	await sound()
	await effects()
	logging()
	words()
	formats()
	connections()
	await players()
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)


func sound() -> void:
	var tone := TendonTone.new()
	check(tone.get_length() == 60.0 and not tone.is_monophonic(), "_get_length and _is_monophonic")
	var player := AudioStreamPlayer.new()
	player.stream = tone
	add_child(player)
	player.play()
	var playback: TendonPlayback = player.get_stream_playback()
	check(await until(func() -> bool: return playback.mixed > 4096), "Godot's sound thread mixes what Blood makes", playback.mixed)
	check(playback.starts == 1 and player.playing, "_start and _is_playing", playback.starts)
	check(player.get_playback_position() > 0.0 and playback.get_loop_count() == 0, "_get_playback_position and _get_loop_count")
	player.set("parameters/pitch", 150)
	check(playback.pitch == 150, "_get_parameter_list and _set_parameter", playback.pitch)
	# Both threads use the same object all the time.
	var before := playback.mixed
	var fine := true
	for i in 20000:
		var now := playback.mixed
		fine = fine and now >= before
		before = now
	check(fine, "reading a field while the sound thread writes it")
	playback.seek(10.0)
	check(playback.seeks == 1 and playback.mixed >= 441000, "_seek", playback.mixed)
	var own: TendonPlayback = tone.instantiate_playback()
	own.start(0.0)
	var frames := own.mix_audio(1.0, 200)
	check(frames.size() == 200 and frames[0] == Vector2(0.25, 0.25) and frames[60] == Vector2(-0.25, -0.25), "_mix gives the frames asked for", frames.slice(0, 2))
	own.stop()
	check(not own.is_playing(), "_stop")
	own = null
	playback.broken = true
	check(await until(func() -> bool: return not player.playing), "a mistake on the sound thread ends that sound")
	playback.broken = false
	check(playback.starts == 1 and playback.seeks == 1, "and the object still works")
	player.play()
	var next: TendonPlayback = player.get_stream_playback()
	check(next != playback and await until(func() -> bool: return next.mixed > 4096), "and so does the next sound", next.mixed)
	player.stop()

	var slow := TendonTone.new()
	slow.sampled = true
	player.stream = slow
	player.play()
	var sampled: TendonSampled = player.get_stream_playback()
	var start := sampled.mixed
	check(await until(func() -> bool: return sampled.mixed > start + 1000), "a stream with another rate is mixed", sampled.mixed)
	check(sampled.is_playing() and sampled.get_playback_position() > 0.0, "and says where it is")
	player.stop()
	player.free()


func effects() -> void:
	var gain := TendonGain.new()
	AudioServer.add_bus_effect(0, gain)
	var player := AudioStreamPlayer.new()
	player.stream = TendonTone.new()
	add_child(player)
	player.play()
	var made: TendonGainInstance = gain.get_meta("made")
	check(await until(func() -> bool: return made.peak > 0.2), "an effect gets the sound", [made.frames, made.peak])
	player.stop()
	check(await until(func() -> bool: return made.silent > 0), "_process_silence")
	gain.remove_meta("made")
	AudioServer.remove_bus_effect(0, 0)
	player.free()
	made = null
	await get_tree().create_timer(0.1).timeout


func logging() -> void:
	var logger := TendonLog.new()
	OS.add_logger(logger)
	print("a line to the log")
	aside(func() -> void:
		for i in 100:
			print("a line to the log")
		push_warning("a warning to the log"))
	OS.remove_logger(logger)
	print("no line to the log")
	check(logger.messages == 101, "_log_message from two threads", logger.messages)
	check(logger.errors == 1 and logger.line > 0, "_log_error", [logger.errors, logger.line])


func words() -> void:
	var german := TendonWords.new()
	german.locale = "de"
	TranslationServer.add_translation(german)
	TranslationServer.set_locale("de")
	check(tr("HELLO") == "Hallö" and tr("other") == "other", "_get_message", tr("HELLO"))
	check(tr_n("WOLF", "WOLVES", 1) == "ein Wolf" and tr_n("WOLF", "WOLVES", 3) == "3 Wölfe", "_get_plural_message", tr_n("WOLF", "WOLVES", 3))
	german.loud = true
	var found: Array = aside(func() -> Array: return [TranslationServer.translate("HELLO"), TranslationServer.translate_plural("WOLF", "WOLVES", 4)])
	check(found == [&"HALLÖ", &"4 Wölfe"], "a translation on another thread", found)
	TranslationServer.remove_translation(german)


func formats() -> void:
	var loader := TendonLoader.new()
	var saver := TendonSaver.new()
	ResourceLoader.add_resource_format_loader(loader)
	ResourceSaver.add_resource_format_saver(saver)
	var lamp := TendonItem.new()
	lamp.label = "Lämp"
	check("lamp" in ResourceSaver.get_recognized_extensions(lamp), "_recognize and _get_recognized_extensions of a saver")
	check(ResourceSaver.save(lamp, "user://a.lamp") == OK and FileAccess.get_file_as_string("user://a.lamp") == "Lämp", "_save")
	check("lamp" in ResourceLoader.get_recognized_extensions_for_type("Resource"), "_get_recognized_extensions and _handles_type of a loader")
	var again: Resource = ResourceLoader.load("user://a.lamp", "", ResourceLoader.CACHE_MODE_IGNORE)
	check(again is TendonItem and again.label == "Lämp", "_load and _get_resource_type", again)
	# Godot asks every loader about every file, on the threads that load.
	ResourceLoader.load_threaded_request("res://main.tscn")
	check(ResourceLoader.load_threaded_get("res://main.tscn") is PackedScene, "other files still load on other threads")
	ResourceLoader.remove_resource_format_loader(loader)
	ResourceSaver.remove_resource_format_saver(saver)

	var dots := TendonDots.new()
	dots.add_format_loader()
	var file := FileAccess.open("user://a.dot", FileAccess.WRITE)
	file.store_buffer([255, 0, 255])
	file.close()
	var image := Image.new()
	check(image.load("user://a.dot") == OK and image.get_size() == Vector2i(2, 2) and image.get_pixel(1, 1) == Color(1, 0, 1), "_load_image", image)
	dots.remove_format_loader()


func connections() -> void:
	var packets := TendonPackets.new()
	check(packets.put_packet([1, 2, 3]) == OK and packets.get_available_packet_count() == 1, "_put_packet and _get_available_packet_count")
	var back := packets.get_packet()
	check(back == PackedByteArray([1, 2, 3]) and packets.get_available_packet_count() == 0, "_get_packet", back)
	packets.put_var({"a": [1, "zwei"]})
	check(packets.get_var() == {"a": [1, "zwei"]}, "a value in a packet")

	var stream := TendonStream.new()
	stream.put_u32(77)
	stream.put_utf8_string("Grüße")
	check(stream.get_available_bytes() == 15, "_put_data and _get_available_bytes", stream.get_available_bytes())
	check(stream.get_u32() == 77 and stream.get_utf8_string() == "Grüße", "_get_data")
	check(stream.put_partial_data([5, 6, 7]) == [OK, 3], "_put_partial_data")
	var part := stream.get_partial_data(10)
	check(part == [OK, PackedByteArray([5, 6, 7])], "_get_partial_data gives what there is", part)


func players() -> void:
	var peer := TendonPeer.new()
	peer.transfer_channel = 3
	peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	check(peer.transfer_channel == 3 and peer.transfer_mode == MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, "_set_ and _get_transfer_channel and _mode")
	peer.refuse_new_connections = true
	check(peer.refuse_new_connections and not peer.is_server_relay_supported(), "_set_refuse_new_connections and _is_refusing_new_connections")
	var api := SceneMultiplayer.new()
	api.root_path = get_path()
	api.multiplayer_peer = peer
	check(api.is_server() and api.get_unique_id() == 1, "_is_server and _get_unique_id")
	var heard := []
	api.peer_packet.connect(func(from: int, bytes: PackedByteArray) -> void: heard.append([from, bytes]))
	peer.put_packet([1, 1, 1])
	check(peer.get_packet_peer() == 2 and peer.get_packet_channel() == 3 and peer.get_packet_mode() == MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, "_get_packet_peer, _channel and _mode")
	peer.get_packet()
	# Godot greets the new player, and gets its own greeting back.
	peer.peer_connected.emit(2)
	api.poll()
	api.poll()
	check(peer.polls == 2 and Array(api.get_peers()) == [2], "_poll, and Godot knows the other player", [peer.polls, api.get_peers()])
	api.send_bytes([4, 5, 6], 2, MultiplayerPeer.TRANSFER_MODE_RELIABLE, 1)
	check(peer.target == 2 and peer.transfer_channel == 1, "_set_target_peer", [peer.target, peer.transfer_channel])
	api.poll()
	check(heard == [[2, PackedByteArray([4, 5, 6])]], "a message through a connection in Blood", heard)
	api.disconnect_peer(2)
	check(peer.target == -2, "_disconnect_peer", peer.target)
	peer.close()
	check(peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, "_close and _get_connection_status")
	api.multiplayer_peer = null
	await get_tree().process_frame
