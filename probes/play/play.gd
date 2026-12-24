extends Node
## Plays Sparks with the keyboard, as an autoload the gate adds to a copy of the game. Exits 0 only
## if everything went as it should. `-- --shots FOLDER` also saves a few pictures.

const KEYS := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}

var checks := 0
var failures := 0
var held := {}
var hits: Array[int] = []
var scores: Array[int] = []
var shots := ""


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


## Holds the arrow keys that lead from one place to another.
func steer(from: Vector2, to: Vector2) -> void:
	for key: Key in KEYS:
		press(key, (to - from).dot(KEYS[key]) > 6.0)


func let_go() -> void:
	for key: Key in KEYS:
		press(key, false)


func frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func shot(name: String) -> void:
	if shots != "":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--shots":
		shots = args[1]
	await get_tree().process_frame
	await frames(2)
	var game: SparkRound = get_tree().current_scene
	var bead: Bead = game.get_node("Bead")
	bead.was_hit.connect(func(left: int) -> void: hits.append(left))
	game.finished.connect(func(score: int) -> void: scores.append(score))
	var stones: Array[Node] = [game.get_node("Stone1"), game.get_node("Stone2"), game.get_node("Stone3"), game.get_node("Stone4")]
	var text := func(label: String) -> String: return game.get_node(label).text

	check(game.is_playing() and text.call("Score") == "0" and text.call("Health").length() == 3, "a round starts by itself")
	check(stones[0].drift == Vector2(105, -70) and stones[3].spin == -0.4 and bead.speed == 320.0, "the scene sets some properties, Blood the others")

	# Movement. The stones stay away for now.
	for stone in stones:
		stone.process_mode = PROCESS_MODE_DISABLED
		stone.position = Vector2(60, 480)
	var start := bead.position
	press(KEY_RIGHT, true)
	await frames(30)
	press(KEY_RIGHT, false)
	var moved := bead.position - start
	check(absf(moved.x - 160.0) < 12.0 and moved.y == 0.0, "the right key moves it %d in half a second" % moved.x)
	await frames(5)
	start = bead.position
	await frames(10)
	check(bead.position == start, "it stops when the key is let go")
	press(KEY_UP, true)
	await frames(80)
	press(KEY_UP, false)
	check(bead.position.y == 18.0, "it stays on the field")

	# Sparks
	for wanted in 4:
		var spark: Node2D = game.get_node("Spark%d" % (wanted % 3 + 1))
		var place := spark.position
		for i in 300:
			if spark.position != place:
				break
			steer(bead.position, place)
			await get_tree().physics_frame
	let_go()
	check(game.score >= 4 and text.call("Score") == str(game.score), "sparks score %d and move away" % game.score)
	check(int(text.call("Time")) < 30 and int(text.call("Time")) > 15, "the clock runs: %s left" % text.call("Time"))
	await shot("playing")

	# Stones
	var stone: Stone = stones[0]
	stone.process_mode = PROCESS_MODE_INHERIT
	stone.drift = Vector2.ZERO
	start = bead.position
	stone.position = start + Vector2(30, 0)
	await frames(12)
	check(hits == [2] and text.call("Health").length() == 2, "a stone costs health")
	check(bead.position.x < start.x - 20.0, "and pushes the bead away")
	await shot("hit")
	stone.position = bead.position + Vector2(-300, 0)
	await frames(3)
	stone.position = bead.position + Vector2(10, 0)
	await frames(6)
	check(hits == [2], "a second hit right after does nothing")
	for i in 2:
		stone.position = Vector2(60, 480) if bead.position.x > 480 else Vector2(900, 480)
		await frames(90)
		stone.position = bead.position + Vector2(20, 0)
		await frames(8)
	check(hits == [2, 1, 0] and scores == [game.score] and not game.is_playing(), "three hits end the round")
	check(text.call("Message").begins_with("Too many stones"), "and it says so")
	await shot("over")

	# Again, by keyboard, until the time is up
	start = bead.position
	press(KEY_LEFT, true)
	await frames(10)
	press(KEY_LEFT, false)
	check(bead.position == start, "nothing moves after the end")
	stone.position = Vector2(60, 480)
	game.seconds = 2
	press(KEY_ENTER, true)
	await frames(3)
	press(KEY_ENTER, false)
	check(game.is_playing() and game.score == 0 and text.call("Message") == "" and text.call("Health").length() == 3, "Enter starts again")
	await frames(150)
	check(scores.size() == 2 and text.call("Message").begins_with("Time's up"), "the round ends when the time is up")
	await shot("time")
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
