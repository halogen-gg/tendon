extends Node
## Blood classes that extend Blood classes: what a child has, replaces and shares with the ones above it.

var checks := 0
var failures := 0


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

	print("mistakes start")
	dragon.health = 50
	dragon.hurt_then_trap(5)
	check(dragon.health == 50, "a trap in the parent changes nothing", dragon.health)
	dragon.rage = 4.0
	dragon.rage_then_trap()
	check(dragon.health == 50 and dragon.rage == 4.0, "a trap in the middle undoes both states", [dragon.health, dragon.rage])
	check(dragon.greet("nobody") == "" and dragon.greet("you") == "bow, you", "a trap in a replaced method is reported like any other")
	check(dragon.poke(dragon) == null and dragon.health == 50, "a running child can't be entered through its parent")
	var creature := TendonCreature.new()
	check(not creature.has_method("roar") and creature.hurt(1) == 9, "the parent works on its own")
	creature.free()
	boss.free()
	dragon.free()
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit()
