extends Node
## Uses classes written in Blood the way a game would, then the way a buggy game would. Every line
## that starts with FAIL is a failure. Exits 0 only if there are none.

var checks := 0
var failures := 0
var hurt: Array[int] = []
var deaths := 0


var stash: Variant

## What Blood finds under each key when `value` is a property of this script.
func peek(value: Variant, keys: Array) -> Array:
	stash = value
	return keys.map(func(key: Variant) -> Array: return $Subject.peek(self, "stash", key))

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

	for line in subject.classes().split("\n", false):
		check(line.begins_with("PASS "), "from Blood: " + line.substr(5))
	DirAccess.remove_absolute("user://tendon_dusk.tres")
	check(subject.axis_x_2d(Transform2D(Vector2(1, 2), Vector2(3, 4), Vector2(5, 6))) == Vector2(1, 2), "Transform2D.x is the x axis")
	var turned := Basis(Vector3(1, 2, 3), Vector3(4, 5, 6), Vector3(7, 8, 9))
	check(subject.axis_x(turned) == turned.x and subject.from_axes(turned.x, turned.y, turned.z) == turned, "Basis has the axes GDScript has")

	# Vector math in Blood against Godot's, to the last bit except where a sine or an arc tangent is involved
	var wrong_2d := 0
	var wrong_3d := 0
	var far := 0
	var dice := RandomNumberGenerator.new()
	dice.seed = 48
	for i in 2000:
		var size := pow(10.0, dice.randf_range(-6, 6))
		var v: Array[float] = []
		for n in 6:
			# Many zeros, because those are the special cases.
			v.append(0.0 if dice.randf() < 0.2 else dice.randf_range(-size, size))
		var k := dice.randf_range(0.001, 2.0) * (size if i % 2 else 1.0)
		var a := Vector2(v[0], v[1])
		var b := a if i % 10 == 0 else Vector2(v[2], v[3])
		var got: PackedVector2Array = subject.math_2d(a, b, k)
		var want := PackedVector2Array([a + b, a - b, a * k, a / k, a.normalized(), a.direction_to(b), a.lerp(b, k), a.limit_length(k),
			a.move_toward(b, k), Vector2(a.length(), a.length_squared()), Vector2(a.distance_to(b), a.dot(b)), Vector2(a.cross(b), 0)])
		wrong_2d += int(got.slice(0, 12).to_byte_array() != want.to_byte_array())
		far += int(got.size() != 15 or absf(got[12].x - a.angle()) > 1e-6 or got[13].distance_to(a.rotated(k)) > 1e-6 * a.length()
			or got[14].distance_to(Vector2.from_angle(k)) > 1e-6)
		var c := Vector3(v[0], v[1], v[2])
		var d := c if i % 10 == 0 else Vector3(v[3], v[4], v[5])
		var got_3d: PackedVector3Array = subject.math_3d(c, d, k)
		var want_3d := PackedVector3Array([c + d, c - d, c * k, c / k, c.normalized(), c.direction_to(d), c.lerp(d, k), c.limit_length(k),
			c.move_toward(d, k), c.cross(d), Vector3(c.length(), c.length_squared(), 0), Vector3(c.distance_to(d), c.dot(d), 0)])
		wrong_3d += int(got_3d.to_byte_array() != want_3d.to_byte_array())
	check(wrong_2d == 0, "Vector2 math has Godot's bits")
	check(wrong_3d == 0, "Vector3 math has Godot's bits")
	check(far == 0, "angles are as close as they can be")

	# Arrays and dictionaries
	for line in subject.copies().split("\n", false):
		check(line.begins_with("PASS "), "from Blood: " + line.substr(5))
	var nested: Array = [1, "two", {"three": [3, null], 4: {}}, [], [&"name", ^"path"]]
	subject.set_meta("nested", nested)
	check(subject.read_meta("nested") == "[1,two,{three:[3,nil,],4:{},},[],[name,path,],]", "nested values in order")
	var twice := [7]
	subject.set_meta("twice", [twice, twice])
	check(subject.read_meta("twice") == "[[7,],[7,],]", "one array in two places is no loop")
	var typed_ints: Array[int] = [1, 2]
	subject.set_meta("ints", typed_ints)
	check(subject.read_meta("ints") == "[1,2,]", "a typed array in a Variant")
	var by_name: Node = subject
	var values := [null, true, 7, 1.5, "text", Vector2(1, 2), Color.RED, [1, [2]], {"a": 1}, PackedInt32Array([3]), subject]
	check(values.all(func(v): return typeof(subject.same(v)) == typeof(v) and subject.same(v) == v), "any value in and out")
	check(values.all(func(v): return typeof(by_name.same(v)) == typeof(v) and by_name.same(v) == v), "any value, called by name")
	check(subject.reverse([1, "a", null]) == [null, "a", 1] and by_name.reverse([]) == [] and by_name.reverse([[2]]) == [[2]], "Array in and out")
	check(subject.merge({"a": 1}, {2: "b"}) == {"a": 1, 2: "b"} and by_name.merge({}, {}) == {}, "Dictionary in and out")
	var doubled := subject.double(PackedVector2Array([Vector2(1, 2)]))
	check(doubled == PackedVector2Array([Vector2(2, 4)]) and by_name.double(doubled)[0] == Vector2(4, 8), "PackedVector2Array in and out")
	check(subject.sort_names(["c", "a"]) == PackedStringArray(["a", "c"]) and by_name.sort_names(PackedStringArray()).is_empty(), "PackedStringArray in and out")
	check(subject.sum(PackedByteArray([200, 100])) == 300, "PackedByteArray")
	# Items cross 64 at a time, so try both sides of that.
	var wrong := []
	for count in [0, 1, 63, 64, 65, 127, 128, 129, 1000]:
		var numbers := range(count)
		for list in [PackedByteArray(numbers), PackedInt32Array(numbers), PackedInt64Array(numbers), PackedFloat32Array(numbers), PackedFloat64Array(numbers),
				PackedStringArray(numbers.map(func(n: int) -> String: return str(n))), PackedVector2Array(numbers.map(func(n: int) -> Vector2: return Vector2(n, -n))),
				PackedVector3Array(numbers.map(func(n: int) -> Vector3: return Vector3(n, -n, 0.5))), PackedVector4Array(numbers.map(func(n: int) -> Vector4: return Vector4(n, -n, 0.5, 9))),
				PackedColorArray(numbers.map(func(n: int) -> Color: return Color(n, 0.25, 0.5, 1))), numbers]:
			var got: Variant = subject.same(list)
			if typeof(got) != typeof(list) or got != list or list.size() != count:
				wrong.append([type_string(typeof(list)), count])
	if not wrong.is_empty(): print(wrong)
	check(wrong.is_empty(), "lists of any length come back as they were")
	check(peek([5, "six", null, [7]], [0, 1, 2, 3, 4, -1, "x"]) == [[4, 5], [4, "six"], [4, null], [4, [7]], [4], [4], [4]], "one item of an array")
	check(peek(PackedInt32Array([1, 2]), [1, 2]) == [[2, 2], [2]] and peek(PackedStringArray(["a", ""]), [0, 1]) == [[2, "a"], [2, ""]]
		and peek(PackedVector3Array([Vector3.ONE]), [0, 9223372036854775807]) == [[1, Vector3.ONE], [1]] and peek(PackedColorArray(), [0]) == [[0]], "and of a packed array")
	check(peek({"a": 1, 2: "two", Vector2(1, 2): null, null: 4}, ["a", 2, Vector2(1, 2), null, "b", 3]) == [[4, 1], [4, "two"], [4, null], [4, 4], [4], [4]], "one entry of a dictionary")
	check(peek("text", [0, "t"]) == [[0], [0]] and peek(null, [0]) == [[0]] and peek(Vector2(1, 2), [0, "x"]) == [[0], [0]] and subject.peek(self, "no_such_thing", 0) == [0], "and nothing of anything else")
	stash = [1, [2]]
	var part: Array = subject.peek(self, "stash", 1)[1]
	part.append(3)
	check(stash == [1, [2]], "what Blood got is a copy")
	stash = []
	stash.append(stash)
	stash.append(8)
	check(subject.peek(self, "stash", 1) == [2, 8], "one item of an array that contains itself")
	stash.clear()
	stash = null
	var inner := Node.new()
	inner.name = "Inner"
	subject.add_child(inner)
	check(subject.child("Inner") == inner and by_name.child("Inner") == inner and subject.child("Nobody") == null, "a node as the result")
	inner.free()
	var fresh: RefCounted = subject.new_thing()
	var also: RefCounted = by_name.new_thing()
	subject.echo("")
	check(fresh.get_reference_count() == 1 and also.get_reference_count() == 1, "a new RefCounted belongs to the script")
	var weak := [weakref(fresh), weakref(also)]
	fresh = null
	also = null
	check(weak[0].get_ref() == null and weak[1].get_ref() == null, "and is freed with it")
	var kept := RefCounted.new()
	for i in 100:
		var typed_back: RefCounted = subject.same_thing(kept)
		var untyped_back = by_name.same_thing(kept)
		assert(typed_back == untyped_back)
	subject.echo("")
	check(kept.get_reference_count() == 1 and subject.same_thing(null) == null, "returning an object keeps its count right")
	subject.churn(20)
	var memory := Performance.get_monitor(Performance.MEMORY_STATIC)
	subject.churn(2000)
	for i in 2000:
		by_name.merge({"list": [i, "text"]}, {"more": PackedByteArray([1, 2])})
		subject.reverse(["some text", {}])
		by_name.sort_names(["b", "a"])
		by_name.same({"some": ["text", i]})
	check(Performance.get_monitor(Performance.MEMORY_STATIC) - memory < 65536, "2000 copies each way leave nothing behind")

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
	subject.build_world()
	var landed := false
	for i in 60:
		await get_tree().physics_frame
		landed = landed or subject.step_world()
	check(landed, "CharacterBody3D lands on a floor and Area3D sees both")
	subject.get_node("World").free()
	check(subject.calls() == "1 1 true true 0", "enter_tree, ready, process and physics_process")
	remove_child(subject)
	check(subject.calls() == "1 1 true true 1", "exit_tree")
	add_child(subject)

	if "--no-mistakes" in OS.get_cmdline_user_args():
		finish()
		return

	# Mistakes. Each one is reported, and the game goes on.
	print("mistakes start")
	printerr("mistakes start")
	subject.health = 6
	subject.change_then_trap()
	check(subject.health == 6 and subject.speed == 3.0, "a callback that traps changes nothing")
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
	var broken := range(10).map(func(_i): return ClassDB.instantiate("TendonBroken"))
	check(broken.all(func(b): return b == null) and Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == orphans and Performance.get_monitor(Performance.OBJECT_COUNT) == objects, "a node whose new() traps is not made and leaves nothing behind")
	subject.use_freed_node()
	check(subject.echo("still") == "still!", "using a freed node ends that call only")
	var before := Performance.get_monitor(Performance.OBJECT_COUNT)
	for i in 10:
		subject.hold_then_trap()
	subject.echo("")
	check(Performance.get_monitor(Performance.OBJECT_COUNT) <= before, "objects held by a trapped call are let go")
	var looped := []
	looped.append(looped)
	subject.set_meta("loop", looped)
	check(subject.read_meta("loop") == "", "an array that contains itself is refused")
	looped.clear()
	var round := {}
	round["again"] = [round]
	subject.set_meta("loop", round)
	check(subject.read_meta("loop") == "", "and so is a dictionary")
	round.clear()
	var deep := []
	for i in 200:
		deep = [deep]
	subject.set_meta("loop", deep)
	check(subject.read_meta("loop") == "", "and nesting without end")
	subject.remove_meta("loop")
	check(subject.array_then_trap([1]) == {}, "a trap in a method that returns a dictionary gives an empty one")
	results_of_traps(subject)
	left_by_traps(subject)
	freed_while_running()
	memory_used_again()
	subject.pass_freed_in_array()
	check(not subject.has_meta("freed") and subject.echo("ok") == "ok!", "a freed object in an array is refused")
	subject.call_myself()
	check(subject.health == 6, "a running node can't be entered again")
	check(subject.echo("again") == "again!", "and works afterwards")
	var doomed := TendonSubject.new()
	doomed.free_myself()
	check(not is_instance_valid(doomed), "a node can destroy itself")
	untyped.callv("mix", [1])
	untyped.callv("mix", ["a", "b", "c"])
	untyped.callv("sum", [{}])
	untyped.callv("child", [null])
	var stranger := RefCounted.new()
	# After a refused call, also one of its own methods, Godot 4.7 can keep one more reference on the script's stack.
	var references := stranger.get_reference_count()
	check(untyped.callv("describe", [stranger]) == null and untyped.callv("same_thing", [self]) == null, "an object of another class is refused")
	for i in 10:
		untyped.callv("describe", [stranger])
	check(untyped.describe(self) == str(name) and stranger.get_reference_count() <= references + 1, "one that extends the class is not")
	var gone = Node.new()
	gone.free()
	check(untyped.describe(gone) == "nothing" and untyped.describe(null) == "nothing", "a freed object arrives as nothing")
	check(untyped.mix(1, 1, false) == 1.0, "wrong arguments are refused")
	check(untyped.mix(1.9, 1, 1) == 2.0 and untyped.sum([1, 2]) == 3, "what Godot would convert is converted")
	var thread := Thread.new()
	thread.start(func() -> int: return subject.mix(5, 5.0, true))
	check(thread.wait_to_finish() == 0, "another thread is refused")

	# Properties have a way in of their own, one for typed calls and one by name
	subject.set_health(8)
	untyped.speed = 4
	untyped.active = true
	untyped.tint = Color.BLUE
	check(subject.get_health() == 8 and untyped.health == 8 and is_same(untyped.speed, 4.0), "a whole number fits a float property")
	check(subject.get_active() and is_same(untyped.active, true) and subject.get_tint() == Color.BLUE, "every kind of value, typed and by name")
	untyped.set("health", "nine")
	untyped.callv("set_health", [])
	untyped.callv("get_health", [1])
	check(subject.health == 8, "a value of another type is refused")
	subject.change_then_trap()
	subject.set_health(9)
	check(subject.get_health() == 9 and untyped.health == 9, "properties work after a trap")
	var during := []
	var busy := func(_left: int) -> void:
		subject.set_health(50)
		untyped.set("health", 60)
		during.append(subject.get_health())
		other.set_health(70)
	subject.was_hurt.connect(busy)
	subject.hurt(1)
	subject.was_hurt.disconnect(busy)
	check(subject.health == 8 and during == [0] and other.health == 70, "a running node's properties can't be reached, another node's can")
	thread = Thread.new()
	thread.start(func() -> int:
		subject.set_health(80)
		untyped.set("health", 90)
		return subject.get_health())
	check(thread.wait_to_finish() == 0 and subject.health == 8, "nor from another thread")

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


## A node can go away in its own callback. The next call on it is refused, and nothing crashes.
func freed_while_running() -> void:
	var one := TendonSubject.new()
	check(not one.free_then_use("") and not is_instance_valid(one), "a node that frees itself can't be used after that")
	Engine.print_error_messages = false
	for i in 200:
		var by_name: Node = TendonSubject.new()
		by_name.callv("free_then_use", [""])
	Engine.print_error_messages = true
	var other := TendonSubject.new()
	other.add_user_signal("gone")
	other.connect("gone", func() -> void:
		var inner := TendonSubject.new()
		inner.echo("x")
		inner.free())
	check(other.free_then_use("gone") and is_equal_approx(other.rotation, 1.0), "another node that ran and went away in between changes nothing")
	other.free()


## Freed objects leave their memory to the next ones of their class. Nothing of the old ones may show.
func memory_used_again() -> void:
	var fresh := func(count: int) -> bool:
		var all: Array[TendonSubject] = []
		var ok := true
		for i in count:
			var one := TendonSubject.new()
			ok = ok and one.health == 5 and one.speed == 120.5 and one.offset == Vector2(1, 2)
			one.health = i
			one.offset = Vector2(i, i)
			all.append(one)
		for i in count:
			ok = ok and all[i].health == i and all[i].offset == Vector2(i, i)
		# Every third one first, so that the order is not the one they were made in.
		for start in 3:
			for i in range(start, count, 3):
				all[i].free()
		return ok
	# More than a class keeps.
	check(fresh.call(3000) and fresh.call(3000), "new nodes start with their defaults, not with what freed ones had")
	var bytes := Performance.get_monitor(Performance.MEMORY_STATIC)
	var ok := true
	for i in 10:
		ok = fresh.call(3000) and ok
	bytes = Performance.get_monitor(Performance.MEMORY_STATIC) - bytes
	check(ok and bytes < 4096, "and making them again and again takes no more memory (%d bytes)" % bytes)

	var gone := TendonSubject.new()
	var method: Callable = gone.echo
	gone.free()
	var next := TendonSubject.new()
	check(not is_instance_valid(gone) and not method.is_valid() and next.echo("x") == "x!", "a reference to a freed node never reaches the one that has its memory now")
	next.free()

	var kept := TendonMarker.new()
	kept.note = "old"
	kept.links = [1, 2]
	kept.free()
	kept = TendonMarker.new()
	var again := TendonMarker.new()
	check(kept.note == again.note and kept.note != "old" and kept.links == again.links and kept.links != [1, 2], "text and lists start again too")
	kept.free()
	again.free()

	# Made on another thread, used and freed here, then made here.
	var thread := Thread.new()
	thread.start(func() -> Array: return range(50).map(func(i: int) -> TendonItem:
		var item := TendonItem.new()
		item.label = "made there"
		item.price = i
		return item))
	var items: Array = thread.wait_to_finish()
	ok = items[49].price == 49 and items[0].label == "made there"
	items.clear()
	var plain := TendonItem.new()
	for i in 100:
		var item := TendonItem.new()
		ok = ok and item.price == plain.price and item.label == plain.label
		items.append(item)
	check(ok, "also when another thread made the old ones")


## The same line runs twice, so that the result of the second call goes where the first one was.
func results_of_traps(subject: TendonSubject) -> void:
	var got := []
	for trap: bool in [false, true]:
		got = [subject.give_flag(trap), subject.give_number(trap), subject.give_part(trap), subject.give_place(trap), subject.give_turn(trap), subject.give_text(trap), subject.give_list(trap), subject.give_names(trap), subject.give_node(trap), subject.give_thing(trap), subject.give_any(trap)]
	check(got.slice(0, 8) == [false, 0, 0.0, Vector3.ZERO, Projection.IDENTITY, "", [], PackedStringArray()] and got.slice(8).all(func(v: Variant) -> bool: return v == null), "a method that traps gives an empty result, not the one before")


## A call by name gets its arguments as copies, and a trap must not leave them behind.
func left_by_traps(subject: TendonSubject) -> void:
	for method in ["array_then_trap", "write_to_freed"]:
		subject.callv(method, [[RefCounted.new()]])
		subject.echo("")
		var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
		var bytes := Performance.get_monitor(Performance.MEMORY_STATIC)
		Engine.print_error_messages = false
		for i in 200:
			subject.callv(method, [[RefCounted.new(), "text"]])
		Engine.print_error_messages = true
		# What a trapped call held is let go when the next one ends.
		subject.echo("")
		objects = Performance.get_monitor(Performance.OBJECT_COUNT) - objects
		bytes = Performance.get_monitor(Performance.MEMORY_STATIC) - bytes
		check(objects == 0 and bytes < 4096, "%s leaves nothing behind (%d objects, %d bytes)" % [method, objects, bytes])
