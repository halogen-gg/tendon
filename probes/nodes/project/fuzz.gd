extends Node
## Calls every method and property of the Blood classes with random values, many of them wrong. Nothing may
## crash, leak or stop working. The same seed makes the same calls: `-- --seed=N`. With `--aside`, a second thread
## makes the objects and the calls.

const CALLS := 21000
const SKIP := ["TendonBroken"]
## `churn` repeats its work as often as it is told, which can be four billion times. `classes` starts a
## timer that lives for five seconds.
const SKIP_METHODS := ["churn", "classes"]
var random := RandomNumberGenerator.new()
var aside := false


func value(depth: int) -> Variant:
	match random.randi_range(0, 27 if depth < 3 else 21):
		0: return null
		1: return random.randi() % 2 == 0
		2: return random.randi_range(-3, 12)
		3: return [9223372036854775807, -9223372036854775807 - 1, 4294967296, -1][random.randi() % 4]
		4: return random.randf_range(-10, 10)
		5: return [NAN, INF, -INF, 1e308, -0.0][random.randi() % 5]
		6: return ""
		7: return "text %d Zoë 🎮 \" $ \\" % random.randi()
		8: return StringName("name%d" % (random.randi() % 5))
		9: return NodePath(["..", "a/b:c", ""][random.randi() % 3])
		10: return Vector2(random.randf(), NAN)
		11: return Vector3(1, INF, random.randf())
		12: return Color(random.randf(), 2, -1, 0)
		13: return Basis()
		14: return RID()
		15: return Callable(self, "value")
		16: return PackedByteArray([1, 2, random.randi() % 256])
		17: return PackedVector2Array([Vector2(1, 2), Vector2(random.randf(), 4)])
		18: return PackedStringArray(["b", "", "a"])
		19: return PackedInt32Array(range(random.randi() % 50))
		20: return self
		21: return RefCounted.new()
		22: return TendonLevel.new()
		23, 24:
			var list := []
			for i in random.randi() % 5: list.append(value(depth + 1))
			return list
		25, 26:
			var made := {}
			for i in random.randi() % 5: made[str(i)] = value(depth + 1)
			return made
		_:
			var gone := Node.new()
			gone.free()
			return [gone]


func fresh(kind: String) -> Object:
	var made: Object = ClassDB.instantiate(kind)
	if made is Node and not aside and random.randi() % 2 == 0:
		add_child(made)
	return made


## What a trapped call held is let go when the next one ends.
func settle() -> void:
	var node := TendonSubject.new()
	node.echo("")
	node.free()


func call_all(kinds: Array, methods: Dictionary) -> int:
	var done := 0
	for number in kinds.size():
		var kind: String = kinds[number]
		var on: Variant = fresh(kind)
		for i in CALLS / kinds.size() + (1 if number < CALLS % kinds.size() else 0):
			if not is_instance_valid(on):
				on = fresh(kind)
			var method: Dictionary = methods[kind][random.randi() % methods[kind].size()]
			var count: int = method.args.size()
			if random.randi() % 8 == 0:
				count = random.randi() % 10
			var given := []
			for j in count:
				given.append(value(0))
			on.callv(method.name, given)
			done += 1
			if i % 200 == 199:
				if is_instance_valid(on) and on is Node:
					on.free()
				on = fresh(kind)
		if is_instance_valid(on) and on is Node:
			on.free()
		on = null
		if not aside:
			for child in get_children():
				child.free()
	if aside:
		settle()
	return done


func _ready() -> void:
	var seed_ := 1
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			seed_ = argument.trim_prefix("--seed=").to_int()
		aside = aside or argument == "--aside"
	random.seed = seed_
	var kinds := Array(ClassDB.get_class_list()).filter(func(k: String) -> bool: return k.begins_with("Tendon") and k not in SKIP)
	kinds.sort()
	var methods := {}
	for kind: String in kinds:
		methods[kind] = []
		var from := kind
		while from.begins_with("Tendon"):
			methods[kind].append_array(ClassDB.class_get_method_list(from, true).filter(func(m: Dictionary) -> bool: return m.name not in SKIP_METHODS))
			from = ClassDB.get_parent_class(from)
	kinds = kinds.filter(func(k: String) -> bool: return not methods[k].is_empty())
	Engine.print_error_messages = false
	# Some things are made on first use and stay.
	for method: Dictionary in methods["TendonSubject"]:
		var warm: Node = ClassDB.instantiate("TendonSubject")
		add_child(warm)
		if method.args.is_empty():
			warm.callv(method.name, [])
		if is_instance_valid(warm):
			warm.free()
	settle()
	await get_tree().process_frame
	await get_tree().process_frame
	var before := Performance.get_monitor(Performance.OBJECT_COUNT)
	var done: int
	if aside:
		var thread := Thread.new()
		thread.start(call_all.bind(kinds, methods))
		# Some of the engine waits for the main thread.
		while thread.is_alive():
			await get_tree().process_frame
		done = thread.wait_to_finish()
	else:
		done = call_all(kinds, methods)
	settle()
	await get_tree().process_frame
	await get_tree().process_frame
	Engine.print_error_messages = true
	var subject := TendonSubject.new()
	var works := subject.echo("still") == "still!" and subject.mix(2, 3.0, true) == 7.0
	subject.free()
	var left := Performance.get_monitor(Performance.OBJECT_COUNT) - before
	print("FUZZ seed %d%s: %d calls to %d classes, %d objects left, %s" % [seed_, " aside" if aside else "", done, kinds.size(), left, "works" if works else "BROKEN"])
	get_tree().quit(0 if works and left == 0 else 1)
