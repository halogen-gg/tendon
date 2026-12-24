extends Node
## Plays Lanterns with the keyboard, as an autoload the gate adds to a copy of the game. Exits 0 only
## if everything went as it should. `-- --shots FOLDER` also saves a few pictures.

const KEYS := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}

var checks := 0
var failures := 0
var held := {}
var falls := [0]
var ends: Array[bool] = []
var shots := ""
var game: LanternRound
var walker: Walker


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what)


func press(key: Key, down: bool) -> void:
	if held.get(key, false) == down:
		return
	held[key] = down
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = down
	Input.parse_input_event(event)


func let_go() -> void:
	for key: Key in KEYS:
		press(key, false)


func frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func shot(name: String) -> void:
	if shots != "" and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))


func flat(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)


## Walks to a place with the arrow keys. With `edge`, jumps once the walker is that far from `from`.
func walk(to: Vector2, from := Vector2.ZERO, edge := 0.0) -> bool:
	var jumped := edge == 0.0
	for i in 400:
		if not game.is_playing():
			break
		var here := flat(walker.position)
		if here.distance_to(to) < 0.25 and walker.is_on_floor():
			let_go()
			await frames(2)
			return true
		for key: Key in KEYS:
			press(key, (to - here).dot(KEYS[key]) > 0.1)
		if not jumped and walker.is_on_floor() and here.distance_to(from) > edge:
			jumped = true
			press(KEY_SPACE, true)
		elif jumped:
			press(KEY_SPACE, false)
		await get_tree().physics_frame
	let_go()
	return false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--shots":
		shots = args[1]
	await get_tree().process_frame
	await frames(30)
	game = get_tree().current_scene
	walker = game.get_node("Walker")
	var camera: FollowCamera = game.get_node("Camera")
	var lift: Lift = game.get_node("Lift")
	walker.fell.connect(func() -> void: falls[0] += 1)
	game.finished.connect(func(won: bool) -> void: ends.append(won))
	var text := func(label: String) -> String: return game.get_node("Screen/" + label).text
	var lit := func(island: String) -> bool: return game.get_node("Lanterns/" + island).is_lit()

	check(game.is_playing() and text.call("Lit") == "0 of 5" and walker.is_on_floor(), "a round starts by itself")
	check(camera.target == walker and camera.offset == Vector3(0, 9, 13) and walker.speed == 5.0, "the scene sets some properties, Blood the others")
	await shot("start")

	# Moving
	var start := walker.position
	press(KEY_RIGHT, true)
	await frames(30)
	let_go()
	var moved := walker.position - start
	check(absf(moved.x - 2.5) < 0.2 and absf(moved.z) < 0.01, "the right key moves it %.2f in half a second" % moved.x)
	await frames(5)
	start = walker.position
	press(KEY_SPACE, true)
	var top := 0.0
	for i in 60:
		await get_tree().physics_frame
		press(KEY_SPACE, false)
		top = maxf(top, walker.position.y - start.y)
	check(top > 1.3 and top < 1.7 and walker.is_on_floor() and absf(walker.position.y - start.y) < 0.02, "a jump goes %.2f up and lands" % top)
	await frames(60)
	check((camera.position - walker.position).distance_to(camera.offset) < 0.1, "the camera follows")

	# Falling
	press(KEY_DOWN, true)
	for i in 200:
		if walker.position.y < 0.0:
			let_go()
		if falls[0] > 0:
			break
		await get_tree().physics_frame
	check(falls[0] == 1 and flat(walker.position).distance_to(Vector2(0, 1.5)) < 0.3, "a fall leads back to the start")
	await frames(30)

	# Every island
	check(await walk(Vector2(-1.4, -1.1)) and lit.call("Home") and text.call("Lit") == "1 of 5", "touching a lantern lights it")
	check(game.get_node("Lanterns/Home/Light").visible, "its light is on")
	await walk(Vector2(2.2, -0.6))
	check(await walk(Vector2(7.4, -2.2), Vector2.ZERO, 2.8) and lit.call("East"), "a jump to the next island")
	check(await walk(Vector2(7.2, -9.0), Vector2(7, -2), 1.8) and lit.call("Hill"), "and up the hill")
	await shot("hill")
	await walk(Vector2(5.3, -8.5))
	for i in 600:
		if lift.position.x > 2.95:
			break
		await get_tree().physics_frame
	check(await walk(Vector2(3.0, -8.5)), "onto the lift")
	start = walker.position
	await frames(60)
	check(walker.position.x < start.x - 0.3 and absf(walker.position.x - lift.position.x) < 0.6, "the lift carries the walker")
	await shot("lift")
	for i in 600:
		if lift.position.x < -3.95:
			break
		await get_tree().physics_frame
	check(await walk(Vector2(-8.4, -8.9)) and lit.call("Far") and falls[0] == 1, "and off on the other side")
	check(game.is_playing() and text.call("Lit") == "4 of 5", "one is missing")
	await walk(Vector2(-7.7, -7.4))
	await walk(Vector2(-8.0, -1.8), Vector2(-8, -8.5), 1.8)
	check(ends == [true] and not game.is_playing(), "the last lantern ends the round")
	check(text.call("Message").begins_with("Every lantern is lit") and text.call("Message").contains("1 fall\n"), "and it says so")
	await shot("won")

	# Again, until the time is up. The walker is told to stop a moment after the round ends.
	await frames(10)
	start = walker.position
	press(KEY_RIGHT, true)
	await frames(10)
	let_go()
	check(flat(walker.position).distance_to(flat(start)) < 0.01, "nothing moves after the end")
	game.seconds = 2
	press(KEY_ENTER, true)
	await frames(3)
	press(KEY_ENTER, false)
	check(game.is_playing() and text.call("Lit") == "0 of 5" and not lit.call("West") and text.call("Message") == "" and flat(walker.position).length() < 2.0, "Enter starts again")
	await frames(130)
	check(ends == [true, false] and text.call("Message").begins_with("The night is over\n0 of 5"), "the round ends when the time is up")
	await shot("over")
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
