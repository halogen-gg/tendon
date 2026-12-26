extends Node
## Checks a resource and a node whose properties hold text, lists and objects.

const HOME := "user://tendon_level"
var checks := 0
var failures := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what)


func filled(texture: Texture2D = null) -> TendonLevel:
	var level := TendonLevel.new()
	level.title = "Zoë's \"cave\" $1 🎮"
	level.par = 7
	level.sky = Color.RED
	level.spawn = Vector3(1, 2, 3)
	level.sizes = PackedInt32Array([3, 5])
	level.waves = [{"kind": "bat", "count": 3}, "rest", null]
	level.info = {"author": "someone", 4: [1.5]}
	level.icon = texture if texture else GradientTexture2D.new()
	var after := Resource.new()
	after.resource_name = "The end"
	level.next = after
	return level


func same(a: TendonLevel, b: TendonLevel) -> bool:
	return a.title == b.title and a.par == b.par and a.sky == b.sky and a.spawn == b.spawn and a.sizes == b.sizes \
		and a.waves == b.waves and a.info == b.info and a.icon.get_width() == b.icon.get_width() and a.next.resource_name == b.next.resource_name


func _ready() -> void:
	var level := TendonLevel.new()
	check(level is Resource and level.get_reference_count() == 1, "a Blood resource is a Resource")
	var by_name: Object = level
	check(level.title == "Untitled \"$5\" \\ é" and level.par == 3, "defaults")
	check(level.sizes.is_empty() and level.waves == [] and level.info == {} and level.icon == null and level.next == null, "the rest starts empty")
	check(typeof(by_name.get("sizes")) == TYPE_PACKED_INT32_ARRAY and typeof(by_name.get("info")) == TYPE_DICTIONARY, "and with the right types")

	# Saving
	level = filled()
	for ending in [".tres", ".res"]:
		var path: String = HOME + ending
		check(ResourceSaver.save(level, path) == OK, "saved as " + ending)
		var back = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		check(back is TendonLevel and same(back, level) and back != level, "loaded from " + ending)
		check(back.describe() == "Zoë's \"cave\" $1 🎮, 3 waves, 64 wide, then The end", "Blood reads it from " + ending)
		DirAccess.remove_absolute(path)
	ResourceSaver.save(TendonLevel.new(), HOME + ".tres")
	check(not FileAccess.get_file_as_string(HOME + ".tres").contains("title"), "defaults are not written")
	DirAccess.remove_absolute(HOME + ".tres")
	var copy: TendonLevel = level.duplicate()
	copy.title = "Copy"
	check(level.title != "Copy" and copy.waves == level.waves and copy.par == 7, "a copy")
	copy = null

	# Blood changes its own properties while it runs
	var heard := []
	level.grown.connect(func(size: int): heard.append(size))
	level.changed.connect(func(): heard.append("changed"))
	check(level.add_wave(8) == 3 and level.sizes == PackedInt32Array([3, 5, 8]) and level.par == 8, "Blood adds to a list")
	check(level.title.ends_with("🎮!") and level.info["waves"] == 3 and level.info["author"] == "someone", "and to text and a dictionary")
	check(heard == ["changed", 8], "signals of a resource")
	var title := level.title
	level.finish()
	check(level.title == title + " (done)", "and text again")
	level.waves.append("more")
	check(level.waves.size() == 4 and level.describe().contains("4 waves"), "a list is shared with scripts, as in GDScript")

	# By name, and with other types
	by_name = level
	by_name.set("title", &"a name")
	check(by_name.get("title") == "a name" and typeof(by_name.get("title")) == TYPE_STRING, "a StringName becomes text")
	by_name.set("sizes", [1, 2])
	check(level.sizes == PackedInt32Array([1, 2]), "an Array becomes a packed array")
	by_name.call("set_waves", [9])
	check(by_name.call("get_waves") == [9], "the getter and setter by name")
	var icon := level.icon
	check(icon.get_reference_count() == 2, "the resource holds one reference to its icon")
	level.clear()
	check(level.title == "" and level.waves == [] and level.icon == null and icon.get_reference_count() == 1, "Blood clears them")

	# What the inspector sees
	var seen := {}
	for p in level.get_property_list():
		seen[p.name] = p
	check(seen.title.type == TYPE_STRING and seen.title.usage & PROPERTY_USAGE_STORAGE != 0, "text in the inspector")
	check(seen.difficulty.hint == PROPERTY_HINT_ENUM and seen.difficulty.hint_string == "Easy,Normal,Hard", "choices")
	check(seen.par.hint == PROPERTY_HINT_RANGE and seen.par.hint_string == "0,100,1", "a range")
	check(seen.music.hint == PROPERTY_HINT_FILE and seen.music.hint_string == "*.ogg,*.wav", "files")
	check(seen.icon.hint == PROPERTY_HINT_RESOURCE_TYPE and seen.icon.hint_string == "Texture2D" and seen.icon.class_name == &"Texture2D", "a resource type")

	# A node that knows another node
	var guide := TendonGuide.new()
	check(guide.target_name() == "nobody", "no node yet")
	var goal := Node2D.new()
	goal.name = "Goal"
	guide.target = goal
	check(guide.target_name() == "Goal" and guide.target == goal, "a node as a property")
	goal.free()
	check(guide.target_name() == "nobody" and not is_instance_valid(guide.target), "and after that node is gone")
	guide.free()

	# Leaks
	var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
	var memory := OS.get_static_memory_usage()
	for i in 2000:
		var one := filled(icon)
		one.title = "text number %d that is long enough to need its own memory" % i
		one.info = {"i": i}
		one.set("sizes", [i, i])
	check(Performance.get_monitor(Performance.OBJECT_COUNT) == objects, "2000 filled resources are freed")
	check(OS.get_static_memory_usage() - memory < 100000, "with everything in them")
	var ring := TendonLevel.new()
	ring.waves = [1]
	for i in 100:
		ring.waves = ring.waves
		ring.set("info", ring.info)
	check(ring.waves == [1], "setting a value to itself")

	# A level that another thread made, and then reads again after the main thread did
	var made: Array[TendonLevel] = []
	var ready_made := Semaphore.new()
	var go_on := Semaphore.new()
	var before: Array[int] = []
	var maker := Thread.new()
	maker.start(func() -> int:
		var own := TendonLevel.new()
		own.sizes = PackedInt32Array([1, 2, 3, 4])
		before.append(own.sizes_of(own))
		made.append(own)
		ready_made.post()
		go_on.wait()
		return own.add_wave(5))
	ready_made.wait()
	check(before == [4] and level.sizes_of(made[0]) == 4, "a list is read on the thread that made it, then on the main thread")

	print("mistakes start")
	printerr("mistakes start")
	go_on.post()
	check(not maker.wait_to_finish() and made[0].sizes.size() == 4, "which has taken it over")
	by_name.callv("set_icon", [self])
	by_name.callv("set_waves", [5])
	by_name.callv("set_waves", [])
	check(level.icon == null and level.waves == [], "wrong types are refused")
	level.par = 6
	level.change_then_trap()
	check(level.par == 6 and level.title == "changed", "a trap undoes the struct but not these")
	var thread := Thread.new()
	thread.start(func() -> String: return level.title)
	# The editor's Godot ends the lambda, an exported game goes on with null.
	check(not thread.wait_to_finish() and level.title == "changed", "another thread is refused")
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
