extends Node
## Uses classes written in Blood the way a game would, then the way a buggy game would. Every line
## that starts with FAIL is a failure. Exits 0 only if there are none.

var checks := 0
var failures := 0
var hurt: Array[int] = []
var deaths := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what)


func property(object: Object, name: String) -> Dictionary:
	for p in object.get_property_list():
		if p.name == name:
			return p
	return {}


func _ready() -> void:
	var subject: TendonSubject = $Subject
	var other: TendonSubject = $Untouched

	# Properties
	check(subject.health == 7 and subject.offset == Vector2(5, 6), "values from the scene")
	check(other.health == 5 and other.speed == 120.5 and other.active and other.offset == Vector2(1, 2) and other.tint == Color(1, 0.5, 0), "values left alone keep the Blood defaults")
	var p := property(subject, "health")
	check(p.type == TYPE_INT and p.hint == PROPERTY_HINT_RANGE and p.hint_string == "0,10,1" and p.usage & PROPERTY_USAGE_EDITOR, "the inspector gets type, range and visibility")
	check(ClassDB.class_get_property_default_value("TendonSubject", "health") == 5, "Godot knows the default")
	subject.speed = 3
	subject.tint = Color.RED
	check(subject.speed == 3.0 and subject.tint == Color.RED and other.speed == 120.5, "setting one node leaves the other alone")

	# Methods, typed and by name
	var untyped: Node = subject
	check(subject.mix(2, 1.5, true) == 4.0 and untyped.mix(2, 1.5, false) == 3.0, "numbers and bools")
	check(subject.echo("Zoë 🎮") == "Zoë 🎮!" and untyped.echo(&"name") == "name!" and subject.echo("") == "!", "text")
	check(subject.shift(Vector2(1, 1)) == Vector2(6, 7) and subject.offset == Vector2(6, 7), "vectors, and state that stays")
	check(subject.describe(self) == "Main" and subject.describe(null) == "nothing", "objects and null")
	check(other is Node2D and other.get_class() == "TendonSubject" and not (other as Node) is TendonPlain, "classes")
	var plain: Object = ClassDB.instantiate("TendonPlain")
	check(plain.get("size") == 3, "a second class")
	plain.free()

	# Signals
	check(subject.has_signal("was_hurt") and subject.has_signal("died"), "signals are declared")
	subject.was_hurt.connect(func(left: int) -> void: hurt.append(left))
	subject.died.connect(func() -> void: deaths += 1)
	subject.health = 3
	subject.hurt(1)
	subject.hurt(2)
	check(hurt == [2, 0] and deaths == 1, "signals reach GDScript with their arguments")
	other.listen(subject)
	subject.hurt(1)
	check(other.heard() == 1, "a Blood node hears another")
	other.stop_listening(subject)
	subject.hurt(1)
	check(other.heard() == 1 and hurt.size() == 4, "and stops hearing it")

	# What Blood sees
	for line in subject.report().split("\n", false):
		check(line.begins_with("PASS "), "from Blood: " + line.substr(5))

	# Reference counting
	var thing := RefCounted.new()
	var seen: int = subject.count_references(thing)
	for i in 1000:
		subject.count_references(thing)
	check(seen >= 1 and thing.get_reference_count() == 1, "1000 borrowed references are all given back")

	await get_tree().physics_frame
	await get_tree().physics_frame
	# This signal comes before the nodes process that frame.
	await get_tree().process_frame
	await get_tree().process_frame
	check(subject.calls() == "1 1 true true 0", "enter_tree, ready, process and physics_process")
	remove_child(subject)
	check(subject.calls() == "1 1 true true 1", "exit_tree")
	add_child(subject)

	if "--no-mistakes" in OS.get_cmdline_user_args():
		finish()
		return

	# Mistakes. Each one is reported, and the game goes on.
	print("mistakes start")
	subject.health = 6
	subject.change_then_trap()
	check(subject.health == 6 and subject.speed == 3.0, "a callback that traps changes nothing")
	subject.use_freed_node()
	check(subject.echo("still") == "still!", "using a freed node ends that call only")
	var before := Performance.get_monitor(Performance.OBJECT_COUNT)
	for i in 10:
		subject.hold_then_trap()
	subject.echo("")
	check(Performance.get_monitor(Performance.OBJECT_COUNT) <= before, "objects held by a trapped call are let go")
	subject.call_myself()
	check(subject.health == 6, "a running node can't be entered again")
	check(subject.echo("again") == "again!", "and works afterwards")
	var doomed := TendonSubject.new()
	doomed.free_myself()
	check(not is_instance_valid(doomed), "a node can destroy itself")
	untyped.callv("mix", [1])
	untyped.callv("mix", ["a", "b", "c"])
	check(untyped.mix(1, 1, false) == 1.0, "wrong arguments are refused")
	var thread := Thread.new()
	thread.start(func() -> int: return subject.mix(5, 5.0, true))
	check(thread.wait_to_finish() == 0, "another thread is refused")

	var nodes := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	for i in 1000:
		var made := TendonSubject.new()
		made.health = i
		made.free()
	check(Performance.get_monitor(Performance.OBJECT_NODE_COUNT) == nodes, "1000 nodes made and freed")
	finish()


func finish() -> void:
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
