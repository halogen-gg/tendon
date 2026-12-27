extends Node
## Plays Starlings with the keyboard, as an autoload the gate adds to a copy of the game. Exits 0 only
## if everything went as it should. `-- --shots FOLDER` also saves a few pictures.

const KEYS := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}

var checks := 0
var failures := 0
var held := {}
var ends: Array[Array] = []
var shots := ""
## Frames since the birds last moved.
var late := 0
var game: Dusk
var flock: Flock
var guide: Guide
var hawk: Hawk


func check(ok: bool, what: String, got: Variant = null) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what, "" if ok else " got: %s" % [got])


func press(key: Key, down: bool) -> void:
	if held.get(key, false) == down:
		return
	held[key] = down
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = down
	Input.parse_input_event(event)


func steer(to: Vector2) -> void:
	for key: Key in KEYS:
		press(key, (to - guide.position).dot(KEYS[key]) > 6.0)


func let_go() -> void:
	for key: Key in KEYS:
		press(key, false)


## Frames come much faster here than in a real game. If the job that moves the birds can't keep up, it gets some
## of the time that it has there.
func frames(count: int) -> void:
	for i in count:
		var before := flock.flying if flock else PackedVector4Array()
		await get_tree().process_frame
		late = late + 1 if flock and game.is_playing() and flock.flying == before else 0
		if late > 1:
			OS.delay_msec(mini(late * 2, 16))


func enter() -> void:
	press(KEY_ENTER, true)
	await frames(2)
	press(KEY_ENTER, false)
	await frames(2)


func shot(name: String) -> void:
	if shots != "":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))


func text(label: String) -> String:
	return game.get_node(label).text


## All birds are somewhere: in the air, at home or lost.
func adds_up() -> bool:
	return flock.flying.size() + flock.home + flock.lost == game.evening.birds


## Leads birds home until the evening ends: to the middle of those far from the roost, then back to it.
func play(picture := "") -> void:
	var from := game.left
	while game.is_playing():
		var roost: Vector2 = game.evening.roost
		var flying := flock.flying
		if flying.is_empty():
			break
		if flock.following < mini(120, flying.size() / 2 + 1):
			var best := Vector2(flying[0].x, flying[0].y)
			for i in range(0, flying.size(), 17):
				var at := Vector2(flying[i].x, flying[i].y)
				if at.distance_to(guide.position) < best.distance_to(guide.position) and at.distance_to(guide.position) > 60:
					best = at
			steer(best)
			await frames(8)
			continue
		var until := game.left - 7.0
		while game.is_playing() and game.left > until and guide.position.distance_to(roost) > 12.0:
			steer(roost)
			await frames(1)
			if picture != "" and from - game.left > 6.0:
				await shot(picture)
				picture = ""
		# Those that follow need a moment to land.
		until = game.left - 1.5
		while game.is_playing() and game.left > until:
			await frames(1)
	let_go()


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--shots":
		shots = args[1]
	await frames(2)
	game = get_tree().current_scene
	flock = game.get_node("Flock")
	guide = game.get_node("Guide")
	hawk = game.get_node("Hawk")
	game.finished.connect(func(home: int, won: bool) -> void: ends.append([home, won]))

	check(game.is_playing() and game.evening.title == "First cold night" and text("Title") == "First cold night", "an evening starts by itself")
	check(flock.get_child_count() == 600 and flock.flying.size() == 600, "with all of its birds", flock.get_child_count())
	check(text("Home") == "0 of 300" and text("Lost") == "0", "and says how many have to get home", text("Home"))
	check(flock.wind == Vector2(6, 0) and hawk.speed == 180.0, "the evening sets the wind and the hawk")
	var level: Evening = load("res://evenings/3.tres")
	check(level.birds == 2000 and level.next == null and game.evening.next.next == level, "evenings are files that lead to each other")

	# The birds fly by themselves. Without the hawk nothing happens to them.
	hawk.speed = 0.0
	var before := flock.flying
	await frames(60)
	var moved := 0
	for i in mini(before.size(), flock.flying.size()):
		if before[i] != flock.flying[i]:
			moved += 1
	check(moved == before.size() and flock.lost == 0, "every bird flies", moved)
	var bird: Node2D = flock.get_child(7)
	var place := Vector2(flock.flying[7].x, flock.flying[7].y)
	check(bird.position.distance_to(place) < 40.0, "its node goes along", bird.position.distance_to(place))

	var start := guide.position
	press(KEY_UP, true)
	await frames(30)
	press(KEY_UP, false)
	check(absf(start.y - guide.position.y - 125.0) < 13.0 and guide.position.x == start.x, "the up key moves the guide", guide.position - start)
	await frames(3)
	press(KEY_LEFT, true)
	await frames(400)
	press(KEY_LEFT, false)
	check(guide.position.x == 16.0, "it stays on the field", guide.position)

	# Birds that follow, and the roost.
	flock.fill(200, 5)
	check(flock.flying.size() == 200 and flock.home == 0, "a new flock replaces the old one")
	guide.position = Vector2(flock.flying[0].x, flock.flying[0].y)
	await frames(90)
	check(flock.following > 25, "birds follow the guide", flock.following)
	var flown := flock.flying
	var spread := 0
	for b in flown:
		if Vector2(b.x, b.y).distance_to(guide.position) < 190.0:
			spread += 1
	check(absi(spread - flock.following) < 30, "and are counted", [spread, flock.following])
	flock.roost = guide.position
	await frames(60)
	check(flock.home > 10 and flock.flying.size() + flock.home + flock.lost == 200, "birds at the roost are home", flock.home)

	# The hawk.
	flock.fill(300, 9)
	flock.roost = Vector2(-5000, 0)
	await frames(10)
	hawk.position = Vector2(flock.flying[0].x, flock.flying[0].y)
	await frames(20)
	check(flock.lost > 0 and text("Lost") == str(flock.lost), "it catches birds that are close", flock.lost)
	var near := 0
	await frames(60)
	for b in flock.flying:
		if Vector2(b.x, b.y).distance_to(hawk.position) < 60.0:
			near += 1
	check(near < 12, "the others flee", near)

	# The sound, without the sound thread.
	var stream := Wings.new()
	var wings: AudioStreamPlayback = stream.instantiate_playback()
	wings.start(0.0)
	var quiet := loudest(wings.mix_audio(1.0, 4410))
	wings.crowd = 1.0
	wings.mix_audio(1.0, 44100)
	var loud := loudest(wings.mix_audio(1.0, 4410))
	check(quiet == 0.0 and loud > 0.05 and loud <= 1.0, "a larger flock is louder", [quiet, loud])

	# Until dark: this evening is lost.
	game.left = 0.05
	await frames(5)
	check(ends.size() == 1 and not ends[0][1] and not game.is_playing() and text("Message").contains("try again"), "it ends when it is dark", ends)
	check(not FileAccess.file_exists("user://records.tres"), "a lost evening isn't a record")
	await enter()
	check(game.is_playing() and flock.flying.size() == 600 and flock.lost == 0 and text("Message") == "", "Enter starts it again", flock.flying.size())

	# Played like a person would.
	await shot("start")
	await play("flock")
	check(ends.size() == 2 and ends[1][1], "the first evening can be won", [ends, flock.lost])
	check(adds_up(), "no bird is counted twice", [flock.flying.size(), flock.home, flock.lost])
	check(text("Message").contains("next evening"), "it says what comes next")
	await shot("won")
	var kept: Records = ResourceLoader.load("user://records.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	check(kept != null and kept.best.get("First cold night") == ends[1][0], "the record is saved")
	await enter()
	check(game.evening.title == "Wind from the north" and flock.flying.size() == 1200, "the next evening has more birds")

	# The whole sky.
	game.evening = level
	game.left = 0.0
	await frames(5)
	await enter()
	check(flock.flying.size() == 2000 and game.is_playing(), "2,000 birds")
	await play("sky")
	check(ends.size() == 4 and adds_up(), "the last evening ends too", ends)
	print("evenings: ", ends)
	await shot("last")
	# As Tendon 1.8.0 saved it, before the dictionary said what it holds.
	var old := FileAccess.open("user://records.tres", FileAccess.WRITE)
	old.store_string('[gd_resource type="Records" format=3]\n\n[resource]\nbest = {\n"First cold night": 412\n}\n')
	old.close()
	kept = ResourceLoader.load("user://records.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	check(kept != null and kept.best == {"First cold night": 412} and kept.best.is_typed(), "the records of an older version can be read")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://records.tres"))

	# One place too many, so what gets the job's result fails.
	print("mistakes start")
	printerr("mistakes start")
	flock.fill(200, 5)
	flock.roost = Vector2(-5000, 0)
	hawk.speed = 0.0
	check(await flies(), "a new flock flies after an evening")
	# A job that is still running replaces the list when it's done. Once the list stays, the jobs fail.
	var stays := 0
	for i in 2000:
		if stays == 200:
			break
		stays += 1
		if flock.flying.size() == flock.get_child_count():
			flock.flying = flock.flying + PackedVector4Array([Vector4(400, 300, 60, 0)])
			stays = 0
		OS.delay_msec(5)
		await frames(1)
	check(stays == 200, "with one place too many, what gets the job's result fails", stays)
	flock.flying = flock.flying.slice(0, flock.get_child_count())
	check(await flies(), "after a job that failed the birds go on")

	# Closing the window while the birds can be heard. The gate looks for a sound that stays behind.
	await enter()
	var sound: AudioStreamPlayer = game.get_node("Sound")
	check(game.is_playing() and sound.playing, "a new evening can be heard")
	print("done: %d checks, %d failures" % [checks, failures])
	if failures:
		get_tree().quit(1)
	# What Godot does when somebody closes the window.
	get_tree().root.close_requested.emit()
	if sound.playing:
		printerr("ERROR: the sound goes on after the window was closed")


## Whether a job moves the birds within ten seconds, however busy the computer is.
func flies() -> bool:
	var before := flock.flying
	for i in 2000:
		if flock.flying != before:
			return true
		OS.delay_msec(5)
		await frames(1)
	return false


func loudest(sound: PackedVector2Array) -> float:
	var most := 0.0
	for frame in sound:
		most = maxf(most, absf(frame.x))
	return most
