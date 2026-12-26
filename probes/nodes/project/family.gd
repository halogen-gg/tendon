extends Node
## Blood classes that extend Blood classes: what a child has, replaces and shares with the ones above it.

var checks := 0
var failures := 0


class Watched extends TendonPack:
	var asked: Array[StringName] = []
	func _get(property: StringName) -> Variant:
		asked.append(property)
		return null
	func _set(property: StringName, _value: Variant) -> bool:
		asked.append(property)
		return false

func check(ok: bool, what: String, got: Variant = null) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what, "" if ok else " got: %s" % [got])


func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _ready() -> void:
	var boss := TendonBoss.new()
	var dragon := TendonDragon.new()
	check(boss is TendonCreature and dragon is TendonBoss and dragon is TendonCreature and dragon is Node2D, "a child is what it extends")
	check(ClassDB.get_parent_class("TendonDragon") == "TendonBoss" and ClassDB.get_parent_class("TendonBoss") == "TendonCreature", "Godot knows the parents")
	check(dragon.get_class() == "TendonDragon", "and the class itself", dragon.get_class())
	check([boss.health, boss.awake, boss.rage] == [100, true, 0.5], "new() sets the parent's defaults", [boss.health, boss.awake, boss.rage])
	check([dragon.health, dragon.rage, dragon.hot, dragon.home] == [1000, 8.0, true, Vector2(3, 4)], "also two up", [dragon.health, dragon.rage, dragon.hot, dragon.home])
	check([boss.title, dragon.title, dragon.prey, dragon.loot] == ["creature", "creature", "sheep", []] and dragon.friend == null, "kept properties start as listed", [boss.title, dragon.title, dragon.prey, dragon.loot, dragon.friend])

	dragon.health = 7
	dragon.rage = 2.5
	dragon.hot = false
	dragon.home = Vector2(-1, 5)
	dragon.awake = false
	check([dragon.health, dragon.rage, dragon.hot, dragon.home, dragon.awake] == [7, 2.5, false, Vector2(-1, 5), false], "each level keeps its own numbers")
	dragon.title = "smaug"
	dragon.prey = "goat"
	dragon.loot = [1, "two"]
	dragon.friend = boss
	check([dragon.title, dragon.prey, dragon.loot, dragon.friend] == ["smaug", "goat", [1, "two"], boss], "and its own texts, lists and objects")
	check([boss.title, boss.loot, boss.health] == ["creature", [], 100], "another node has its own")
	dragon.set("health", 9)
	dragon.set("title", "fafnir")
	check(dragon.get("health") == 9 and dragon.get("title") == "fafnir", "by name too")
	dragon.friend = null

	var left := []
	dragon.was_hurt.connect(func(n: int) -> void: left.append(n))
	check(dragon.hurt(2) == 7 and left == [7], "a method and a signal of the parent", left)
	var as_creature: TendonCreature = dragon
	check(as_creature.hurt(1) == 6 and as_creature.health == 6, "through a variable of the parent's type")
	var untyped: Variant = dragon
	check(untyped.hurt(1) == 5 and untyped.health == 5, "and an untyped one")

	var kinds: Array[TendonCreature] = [TendonCreature.new(), boss, dragon]
	check(kinds.map(func(c: TendonCreature) -> int: return c.power()) == [1, 11, 111], "each class has its own version of a method, whatever the variable's type")
	check(kinds.map(func(c: Variant) -> int: return c.power()) == [1, 11, 111] and kinds.map(func(c: Object) -> int: return c.call("power")) == [1, 11, 111], "also untyped and by name")
	check(boss.power() == 11 and dragon.power() == 111, "and through its own type")
	check(kinds.map(func(c: TendonCreature) -> String: return c.greet("you")) == ["hello you", "bow, you", "bow, you"], "a class without its own version has the nearest above")
	check(Callable(dragon, "greet").call("me") == "bow, me", "a Callable gets it too")
	kinds[0].free()

	add_child(boss)
	add_child(dragon)
	check("readied 1" in boss.story() and boss.loot == ["gold"], "a replaced callback can call the one above", boss.story())
	check("angry true" in dragon.summary() and "entered 1" in dragon.summary(), "a callback from above runs, once", dragon.summary())
	check("readied 1" in dragon.summary() and dragon.loot == ["gold"], "with the state it belongs to")
	var health: int = dragon.health
	await frames(5)
	check("frames 0," in dragon.summary() and dragon.health > health, "a replaced callback runs instead of the one above", dragon.summary())
	check(not "frames 0" in boss.story(), "a node without its own runs the parent's", boss.story())
	dragon.process_mode = Node.PROCESS_MODE_DISABLED
	boss.process_mode = Node.PROCESS_MODE_DISABLED

	dragon.health = 50
	dragon.rage = 3.0
	check(dragon.roar() == "roar 3 of fafnir, 49 left, 1 loot, angry true" and dragon.rage == 6.0 and dragon.health == 49, "a method in the middle changes both states", [dragon.rage, dragon.health])
	check(dragon.poke(boss) == boss.health, "one creature calls another while it runs")

	dragon.start_dream("sheep")
	dragon.start_plan(21)
	for i in 600:
		if dragon.title != "fafnir" and dragon.rage == 42.0:
			break
		await get_tree().process_frame
	check(dragon.title == "dreamt of sheep" and dragon.awake, "a job of the parent answers in the child", dragon.title)
	check(dragon.health == 42 and dragon.rage == 42.0, "and so does one in the middle")

	var packed := PackedScene.new()
	dragon.prey = "cow"
	packed.pack(dragon)
	var again: TendonDragon = packed.instantiate()
	check([again.health, again.rage, again.prey, again.title, again.loot] == [42, 42.0, "cow", "dreamt of sheep", ["gold"]], "a scene saves every level", [again.health, again.rage, again.prey, again.title, again.loot])
	again.free()
	var fresh_scene := PackedScene.new()
	var untouched := TendonDragon.new()
	fresh_scene.pack(untouched)
	check(fresh_scene.get_state().get_node_property_count(0) == 0, "values that are the child's defaults aren't saved", fresh_scene.get_state().get_node_property_count(0))
	untouched.free()

	var names := dragon.get_property_list().map(func(p: Dictionary) -> String: return p.name)
	check(["health", "title", "rage", "loot", "home", "prey"].all(func(n: String) -> bool: return names.count(n) == 1), "the inspector lists each property once")
	check(not ClassDB.class_has_method("TendonCreature", "roar") and not ClassDB.class_has_method("TendonBoss", "summary"), "a parent doesn't get what its child has")

	var sword := TendonSword.new()
	check([sword.price, sword.edge, sword.label] == [50, 1.5, "item"] and sword is TendonItem and sword is Resource, "resources can extend each other")
	check(sword.sharpen() == 240 and sword.price == 60 and sword.edge == 2.5 and sword.runes == PackedStringArray(["sharp"]), "and use both states", [sword.price, sword.edge, sword.runes])
	sword.label = "big"
	ResourceSaver.save(sword, "user://sword.tres")
	var loaded: TendonSword = ResourceLoader.load("user://sword.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	check([loaded.price, loaded.edge, loaded.label, loaded.runes, loaded.worth()] == [60, 2.5, "big", PackedStringArray(["sharp"]), 180], "a saved resource comes back whole")
	DirAccess.remove_absolute("user://sword.tres")

	var many: Array[Node] = []
	for i in 1000:
		var d := TendonDragon.new()
		d.title = str(i)
		d.prey = str(-i)
		d.health = i
		d.home = Vector2(i, 0)
		many.append(d)
	check(range(1000).all(func(i: int) -> bool: return many[i].title == str(i) and many[i].prey == str(-i) and many[i].health == i and many[i].home.x == i), "a thousand keep apart")
	for d in many:
		d.free()

	var flock := TendonFlock.new()
	var pack := TendonPack.new()
	check([flock.size(), pack.size(), pack.names()] == [0, 0, "0:"], "a list of nodes starts empty")
	var birds: Array[Node2D] = []
	for i in 100:
		var bird: Node2D = Sprite2D.new() if i % 2 else Node2D.new()
		birds.append(bird)
		(flock if i < 70 else pack).add_child(bird)
	flock.add_child(Node.new())
	check([flock.gather(), pack.gather(), flock.size(), pack.size()] == [70, 30, 70, 30], "each node keeps its own list", [flock.size(), pack.size()])
	check(flock.fly(Vector2(2, 1)) == 70 and birds[69].position == Vector2(2, 1) and birds[70].position == Vector2.ZERO, "and uses it later")
	check(flock.forget_in_copy() == 70, "what it reads is a copy")
	check(pack.follow(flock) == 1 and pack.follow(pack) == 2 and pack.names().begins_with("30: "), "a child has the lists of its parent and its own", pack.names())
	for i in 10:
		birds[i].free()
	check(flock.size() == 70 and flock.fly(Vector2.ONE) == 130, "freed nodes stay in the list, not alive", flock.size())
	flock.fill(5000)
	flock.fill(3)
	check(flock.size() == 3 and pack.size() == 30, "a list can grow and shrink", flock.size())
	flock.fill(0)
	check(flock.size() == 0 and flock.gather() == 60, "and be empty in between")
	var listed := flock.get_property_list().map(func(p: Dictionary) -> String: return p.name)
	check(not "birds" in flock and not "birds" in listed and not flock.has_method("birds") and not flock.has_method("set_birds"), "scripts and the inspector don't see it")
	var copy := flock.duplicate() as TendonFlock
	check(copy.size() == 0 and flock.size() == 60, "a duplicate starts with none", copy.size())
	copy.free()
	var flocks: Array[TendonFlock] = []
	for i in 3000:
		flocks.append(TendonPack.new() if i % 3 else TendonFlock.new())
		flocks[i].fill(i % 7)
	for i in range(0, 3000, 2):
		flocks[i].free()
		flocks[i] = TendonFlock.new()
		flocks[i].fill(9)
	check(range(3000).all(func(i: int) -> bool: return flocks[i].size() == (i % 7 if i % 2 else 9)), "thousands keep apart, also in memory that was used before")
	for f in flocks:
		f.free()
	# Packed arrays as properties, next to the lists of nodes
	check(flock.trail.is_empty() and flock.lay_trail(3) == 3 and flock.trail == PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(2, 1)]), "Blood stores an array where Godot keeps it", flock.trail)
	var held := flock.trail
	check(flock.shift_trail(Vector2(10, 0)) == 3 and held[0] == Vector2(0, 1) and flock.trail[0] == Vector2(10, 1), "a script that holds the old one keeps it", [held, flock.trail])
	held = flock.trail
	held[1] = Vector2.ZERO
	held.append(Vector2.ZERO)
	check(flock.trail_of(flock) == 4 and flock.trail[1] == Vector2.ZERO and flock.shift_trail(Vector2.ZERO) == 4, "until then it is the same array, as with a variable of a script", flock.trail)
	flock.trail = held
	check(flock.trail_of(flock) == 4 and flock.shift_trail(Vector2.ONE) == 4 and held[1] == Vector2.ZERO and flock.trail[1] == Vector2.ONE, "Blood sees what a script stores, and doesn't change the script's")
	check([5, 5000, 0, 1].all(func(n: int) -> bool: return flock.lay_trail(n) == n and flock.trail.size() == n), "it can grow, shrink and be empty")
	var twin: TendonFlock = flock.duplicate()
	twin.shift_trail(Vector2(5, 5))
	check(twin.trail == PackedVector2Array([Vector2(5, 6)]) and flock.trail == PackedVector2Array([Vector2(0, 1)]), "a copy of the node has its own", [twin.trail, flock.trail])
	twin.free()
	var bags := {
		"octets": PackedByteArray([1, 2, 255]), "counts": PackedInt32Array([-1, 2]), "ids": PackedInt64Array([1 << 40, -3]),
		"halves": PackedFloat32Array([0.5, 1.5]), "weights": PackedFloat64Array([0.1, 1e300, -2.0]), "corners": PackedVector3Array([Vector3(1, 2, 3), Vector3(4, 5, 6)]),
		"planes": PackedVector4Array([Vector4(1, 2, 3, 4), Vector4(5, 6, 7, 8)]), "tints": PackedColorArray([Color.RED, Color(0, 0.25, 0.5, 0.75), Color.BLUE])}
	var full := TendonPack.new()
	for key: String in bags:
		full.set(key, bags[key])
	full.lay_trail(4)
	full.fill(6)
	full.follow(full)
	check(full.turn_around() == 19, "every kind of packed array of numbers", full.turn_around())
	full.turn_around()
	for key: String in bags:
		var turned: Variant = bags[key].duplicate()
		turned.reverse()
		check(full.get(key) == turned and typeof(full.get(key)) == typeof(turned), "%s are turned around" % key, full.get(key))
	check(full.size() == 6 and full.trail.size() == 4 and full.follow(null) == 1 and flock.trail_of(full) == 4, "next to the lists of the parent and those of nodes")
	full.free()
	# Godot asks a script first, so this one sees every access that goes through Godot.
	var watched := Watched.new()
	for key: String in bags:
		watched.set(key, bags[key])
	watched.lay_trail(3)
	watched.asked.clear()
	check(watched.turn_around() == 19 and watched.shift_trail(Vector2.ONE) == 3 and watched.asked.is_empty(), "Blood doesn't ask Godot for them", watched.asked)
	watched.free()
	var bytes := OS.get_static_memory_usage()
	for i in 1000:
		var f := TendonPack.new()
		f.lay_trail(1000)
		f.octets = bags.octets
		f.turn_around()
		f.free()
	check(OS.get_static_memory_usage() - bytes < 100000, "all are freed with their node", OS.get_static_memory_usage() - bytes)
	var wrong: Array[int] = [0]
	var lock := Mutex.new()
	var work := func(n: int) -> void:
		for i in 200:
			var f := TendonPack.new()
			f.fill(n + 1)
			if f.size() != n + 1 or f.follow(f) != 1 or f.lay_trail(n) != n or f.shift_trail(Vector2.ONE) != n or f.trail.size() != n:
				lock.lock()
				wrong[0] += 1
				lock.unlock()
			f.free()
	var group := WorkerThreadPool.add_group_task(work, 16)
	for i in 2000:
		var f := TendonFlock.new()
		f.fill(5)
		if f.size() != 5:
			lock.lock()
			wrong[0] += 1
			lock.unlock()
		f.free()
	WorkerThreadPool.wait_for_group_task_completion(group)
	check(wrong[0] == 0 and flock.size() == 60, "other threads can make nodes with lists at the same time", wrong[0])

	print("mistakes start")
	printerr("mistakes start")
	dragon.health = 50
	dragon.hurt_then_trap(5)
	check(dragon.health == 50, "a trap in the parent changes nothing", dragon.health)
	dragon.rage = 4.0
	dragon.rage_then_trap()
	check(dragon.health == 50 and dragon.rage == 4.0, "a trap in the middle undoes both states", [dragon.health, dragon.rage])
	check(dragon.greet("nobody") == "" and dragon.greet("you") == "bow, you", "a trap in a replaced method is reported like any other")
	check(dragon.poke(dragon) == null and dragon.health == 50, "a running child can't be entered through its parent")
	dragon.awake = false
	dragon.start_dream("falling")
	for i in 600:
		if dragon.awake:
			break
		await get_tree().process_frame
	check(dragon.title == "woke up" and dragon.awake and dragon.health == 50, "a job of the parent that fails tells the child", dragon.title)
	var creature := TendonCreature.new()
	check(not creature.has_method("roar") and creature.hurt(1) == 9, "the parent works on its own")
	creature.free()
	flock.empty_then_trap()
	check(flock.size() == 0 and flock.fly(Vector2.ZERO) == 130, "after a trap the list stays changed and the struct doesn't", flock.size())
	flock.gather()
	birds[11].free()
	flock.fly_blindly()
	check(birds[10].position == Vector2(103, 2) and birds[12].position == Vector2(3, 2) and flock.fly(Vector2.ZERO) == 189, "using a freed node from a list ends the callback", [birds[10].position, birds[12].position])
	flock.lay_trail_then_trap()
	check(flock.trail == PackedVector2Array([Vector2(7, 7)]) and flock.lay_trail(2) == 2, "an array that was stored before a trap stays, as with other properties")
	flock.mix_up()
	check(flock.fly(Vector2.ZERO) == 248, "a list can't be read as another class")
	var plain := Node2D.new()
	check(flock.trail_of(plain) == 0 and flock.trail_of(dragon) == 0, "a node without the property has an empty array")
	flock.look_into(plain)
	flock.look_into(dragon)
	check(flock.fly(Vector2.ZERO) == 307, "a node of another class has no such list")
	flock.look_into(pack)
	check(flock.fly(Vector2.ZERO) == 30 + 59, "one of a child class has", flock.fly(Vector2.ZERO))
	plain.free()
	pack.free()
	flock.free()
	boss.free()
	dragon.free()
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit()
