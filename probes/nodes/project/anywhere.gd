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
	loading(loader, saver)
	ResourceLoader.remove_resource_format_loader(loader)
	ResourceSaver.remove_resource_format_saver(saver)

	var dots := TendonDots.new()
	dots.add_format_loader()
	var file := FileAccess.open("user://a.dot", FileAccess.WRITE)
	file.store_buffer([255, 0, 255])
	file.close()
	var image := Image.new()
	check(image.load("user://a.dot") == OK and image.get_size() == Vector2i(2, 2) and image.get_pixel(1, 1) == Color(1, 0, 1), "_load_image", image)
	image = aside(func() -> Image: return Image.load_from_file("user://a.dot"))
	check(image != null and image.get_pixel(0, 0) == Color(1, 0, 1), "_load_image on another thread", image)
	dots.remove_format_loader()


func write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


## Blood objects on the threads that load: made there, used there, and then only by the main thread.
func loading(loader: TendonLoader, saver: TendonSaver) -> void:
	const FRESH := ResourceLoader.CACHE_MODE_IGNORE
	var get_one := func(path: String, sub := false) -> Resource:
		ResourceLoader.load_threaded_request(path, "", sub, FRESH)
		return ResourceLoader.load_threaded_get(path)
	var one: Resource = get_one.call("user://a.lamp")
	check(one is TendonItem and one.label == "Lämp" and one.price == 7 and one.get_meta("worth") == 35, "_load on another thread makes a Blood resource and uses it", one)
	one.label = "mine"
	check(one.worth() == 28 and one.label == "mine", "and the main thread takes it over")
	loader.bright = true
	check(get_one.call("user://a.lamp").label == "Lämp!", "a loader sees its fields there")
	loader.bright = false

	write("user://b.lamp", "like user://a.lamp")
	write("user://c.lamp", "like user://b.lamp")
	# One inside another. Godot loses resources when there are more, with a loader in GDScript as well.
	check(get_one.call("user://b.lamp").label == "Lämp, again", "a loader loads other files on that thread")
	check(ResourceLoader.load("user://c.lamp", "", FRESH).label == "Lämp, again, again", "and on the main thread")
	# Godot's own loader, with Blood resources inside.
	var sword := TendonSword.new()
	sword.label = "Excalibur"
	sword.edge = 9.5
	sword.runes = ["a", "b"]
	var item := TendonItem.new()
	item.label = "inside"
	sword.set_meta("item", item)
	ResourceSaver.remove_resource_format_saver(saver)
	check(ResourceSaver.save(sword, "user://sword.tres") == OK, "a Blood resource in a .tres")
	ResourceSaver.add_resource_format_saver(saver)
	for sub: bool in [false, true]:
		var again: Resource = get_one.call("user://sword.tres", sub)
		check(again is TendonSword and again.label == "Excalibur" and again.edge == 9.5 and again.runes == PackedStringArray(["a", "b"]) and again.get_meta("item").label == "inside",
			"load_threaded_request of a Blood resource" + (" with more threads" if sub else ""), again)

	var scene: PackedScene = get_one.call("res://anywhere_scene.tscn")
	var node: Node = aside(func() -> Node: return scene.instantiate())
	add_child(node)
	check(node.get_node("Marker").radius == 33.0, "a scene with a Blood node, made on another thread", node.get_child_count())
	node.free()

	var saved: Array = aside(func() -> Array:
		var lamp := TendonItem.new()
		lamp.label = "saved there"
		return [ResourceSaver.save(lamp, "user://e.lamp"), lamp.worth(), lamp.call("worth")])
	check(saved == [OK, 55, 55] and FileAccess.get_file_as_string("user://e.lamp") == "saved there", "_save on another thread", saved)

	# Many at once, while the main thread makes some too.
	var kept: Array[Resource] = []
	kept.resize(64)
	var wrong := [0]
	var lock := Mutex.new()
	var work := func(n: int) -> void:
		var bad := 0
		for i in 150:
			var lamp: Resource = ResourceLoader.load("user://c.lamp" if i % 10 == 0 else "user://a.lamp", "", FRESH)
			var made := TendonSword.new()
			made.label = "number %d" % i
			made.runes = ["x"]
			if lamp.label != ("Lämp, again, again" if i % 10 == 0 else "Lämp") or made.sharpen() != 60 * made.label.length() or made.runes.size() != 2:
				bad += 1
			if i == 149:
				kept[n] = made
		lock.lock()
		wrong[0] += bad
		lock.unlock()
	var group := WorkerThreadPool.add_group_task(work, 64, -1, true)
	var mine: Array[Resource] = []
	for i in 20000:
		var item_here := TendonItem.new()
		item_here.label = "here"
		if i % 50 == 0:
			mine.append(item_here)
		if item_here.worth() != 20:
			wrong[0] += 1
	WorkerThreadPool.wait_for_group_task_completion(group)
	check(wrong[0] == 0 and mine.size() == 400, "64 tasks load and make resources while the main thread does", wrong[0])
	check(kept.all(func(r: Resource) -> bool: return r.label == "number 149" and r.edge == 2.5), "and what they made is the main thread's")
	var gone := kept
	kept = []
	aside(func() -> void: gone.clear())
	check(gone.is_empty(), "the last reference goes on another thread")

	print("mistakes start")
	printerr("mistakes start")
	# Last, because Godot doesn't load anything inside another load on a thread where one has failed, in GDScript either.
	write("user://broken.lamp", "broken")
	check(get_one.call("user://broken.lamp") == null, "a mistake there ends the load")
	write("user://d.lamp", "like user://broken.lamp")
	check(get_one.call("user://d.lamp") == null and get_one.call("user://a.lamp").label == "Lämp", "and only that one")
	var seen: Variant = aside(func() -> Variant: return one.worth())
	check(seen == null or seen == 0, "an object the main thread uses is closed to other threads", seen)
	check(one.worth() == 28, "and still works")
	print("mistakes end")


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
