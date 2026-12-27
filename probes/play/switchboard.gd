extends Node
## Plays Switchboard with the keyboard and the mouse, as an autoload the gate adds to a copy of the
## game. Exits 0 only if everything went as it should. `-- --shots FOLDER` also saves a few pictures.

const SAVE := "user://scores.tres"
## The lamps to press for each puzzle after the first.
const ANSWERS := [[0, 2, 6, 8], [1, 6, 11], [3, 4, 8, 13, 14], [2, 6, 10, 12, 18, 22]]

var checks := 0
var failures := 0
var solved: Array[int] = []
var shots := ""
var game: Switchboard


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what)


func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func tap(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		Input.parse_input_event(event)
		await frames(2)


func click(at: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = get_viewport().get_screen_transform() * at
		event.global_position = event.position
		event.pressed = down
		Input.parse_input_event(event)
		await frames(2)


func lamps() -> Array[Node]:
	return game.get_node("%Lamps").get_children()


func pattern() -> String:
	return "".join(lamps().map(func(l: Node) -> String: return "#" if l.lit else "."))


func text(label: String) -> String:
	return game.get_node("%" + label).text


## Moves the focus to a lamp with the arrow keys, then presses it.
func press(which: int, width: int) -> void:
	for i in 12:
		var here := lamps().find(get_viewport().gui_get_focus_owner())
		if here == which:
			break
		@warning_ignore("integer_division")
		var down := which / width - here / width
		if down != 0:
			await tap(KEY_DOWN if down > 0 else KEY_UP)
		else:
			await tap(KEY_RIGHT if which > here else KEY_LEFT)
	await tap(KEY_ENTER)


func shot(name: String) -> void:
	if shots != "" and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))


func _enter_tree() -> void:
	# The gate gives the copy a name of its own, so this is never a player's file.
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(SAVE)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--shots":
		shots = args[1]
	await frames(5)
	game = get_tree().current_scene
	game.solved.connect(func(moves: int) -> void: solved.append(moves))

	check(text("Title") == "One switch" and lamps().size() == 9 and pattern() == ".#.###.#.", "the first puzzle of the list comes from its file")
	check(game.puzzles.size() == 5 and game.puzzles[1].title == "Corners" and text("Par") == "1" and text("Best") == "–", "with its par and the next one")
	check(get_viewport().gui_get_focus_owner() == lamps()[0], "the keyboard starts on the first lamp")
	await press(0, 3)
	check(pattern() == "#...##.#." and text("Moves") == "1", "a press changes the lamp and its neighbours")
	await shot("start")
	check(game.get_node("%Next").disabled and not game.is_solved(), "there is no way on yet")
	await click(game.get_node("%Restart").get_global_rect().get_center())
	check(pattern() == ".#.###.#." and text("Moves") == "0", "the mouse restarts it")
	await click(lamps()[4].get_global_rect().get_center())
	check(solved == [1] and pattern() == "........." and text("Best") == "1" and game.is_solved(), "one press solves it")
	check(lamps()[0].disabled and get_viewport().gui_get_focus_owner() == game.get_node("%Next"), "the focus is on the next step")
	await shot("solved")
	check(FileAccess.file_exists(SAVE) and load(SAVE).best == {"One switch": 1}, "the score is saved")

	# The rest, by keyboard
	for i in ANSWERS.size():
		await tap(KEY_ENTER)
		var width := int(sqrt(lamps().size()))
		var before := pattern()
		if i == 0:
			# Twice the same lamp changes nothing but the count.
			await press(4, width)
			await press(4, width)
			check(pattern() == before and text("Moves") == "2", "a lamp pressed twice is as it was")
		if i == 3:
			await shot("last")
		for lamp: int in ANSWERS[i]:
			await press(lamp, width)
		check(game.is_solved() and int(text("Moves")) == int(text("Par")) + (2 if i == 0 else 0), "solved: " + text("Title"))
	check(solved == [1, 6, 3, 5, 6] and text("Message").begins_with("That was the last one"), "that was all of them")
	await shot("end")
	await tap(KEY_ENTER)
	check(text("Title") == "One switch" and text("Best") == "1", "and it starts over, with the best score")

	# Scores survive, and only better ones replace them
	await press(0, 3)
	await press(0, 3)
	await press(4, 3)
	check(solved.back() == 3 and text("Best") == "1", "a worse score is not kept")
	var kept: Scores = ResourceLoader.load(SAVE, "", ResourceLoader.CACHE_MODE_IGNORE)
	check(kept.best == {"One switch": 1, "Corners": 6, "Four by four": 3, "Staircase": 5, "Night shift": 6}, "the file has every best")
	var count := Performance.get_monitor(Performance.OBJECT_COUNT)
	for i in 50:
		game.on_restart()
		await frames(1)
	await frames(3)
	check(Performance.get_monitor(Performance.OBJECT_COUNT) - count < 20, "50 restarts leave no lamps behind")
	get_tree().reload_current_scene()
	await frames(5)
	game = get_tree().current_scene
	check(text("Best") == "1" and text("Moves") == "0", "a new board reads the saved scores")
	# As Tendon 1.8.0 saved it, before the dictionary said what it holds.
	var old := FileAccess.open(SAVE, FileAccess.WRITE)
	old.store_string('[gd_resource type="Scores" format=3]\n\n[resource]\nbest = {\n"One switch": 4\n}\n')
	old.close()
	game = null
	get_tree().reload_current_scene()
	await frames(5)
	game = get_tree().current_scene
	check(text("Best") == "4" and game.scores.best.is_typed(), "and those of an older version")
	DirAccess.remove_absolute(SAVE)
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
