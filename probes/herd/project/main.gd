extends Node
## Blood classes that use each other with the functions that `build` writes for them.

var checks := 0
var failures := 0


func check(ok: bool, what: String, got: Variant = null) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what, "" if ok else " got: %s" % [got])


func same(got: Variant, want: Variant, what: String) -> void:
	check(typeof(got) == typeof(want) and got == want, what, got)


## In the editor's Godot, a call that fails also ends the function that made it.
func attempt(node: Object, method: String, arguments := []) -> void:
	node.callv(method, arguments)


func _ready() -> void:
	var keeper := TendonKeeper.new()
	var beast := TendonBeast.new()
	var cat := TendonCat.new()
	var values := keeper.values()
	same(values[0], "false 3 1.5 2.0 1.0", "a new one has its own start values")
	same(values[1], "true -9223372036854775807 0.1 6.5 7.0 Bo", "each property can be set and read")
	var there: Array = keeper.same(beast)
	var want := [true, -7, 0.1, "grüß dich", Vector2(1.5, -2), Vector2i(3, -4), Color(0.5, 0.25, 1, 0.75), Transform3D(Basis(), Vector3(0, 0, 3)), [1, "two"], {"a": 1},
		PackedInt64Array([1, -2]), PackedVector2Array([Vector2(1, 2)]), PackedStringArray(["a", ""]), 5, null, true, true, "true 2 3.5 four 5.0 6 1.0 3.0"]
	same(there.size(), want.size(), "every type was sent")
	for i in mini(there.size(), want.size()):
		same(there[i], want[i], "value %d comes back as it was" % i)
	same(keeper.family(), ["growl", "meow", "meow", 6, 8], "a child can be used as its parent, and keeps its own version of a method")
	same(keeper.others(), [6, 6, 8, 8, 0.75, 0.75], "classes that aren't nodes work too")
	same(keeper.steps, 0, "nothing of this changed the keeper")

	# The classes as types.
	var nest := TendonNest.new()
	var other := TendonNest.new()
	var lure := TendonLure.new()
	var tally := TendonTally.new()
	var thing := TendonThing.new()
	check(nest.same_cat(cat) == cat and nest.same_cat(null) == null, "a class listed later is a type")
	check(nest.same_nest(other) == other and nest.same_nest(nest) == nest, "and so is the class itself")
	check(nest.same_lure(lure) == lure and nest.same_tally(tally) == tally and nest.same_thing(thing) == thing, "and those that aren't nodes")
	check(tally.get_reference_count() == 1, "without keeping a reference", tally.get_reference_count())
	same(nest.ask(other), "nothing", "such a property starts empty")
	nest.cat = cat
	nest.lure = lure
	same(nest.ask(other), "9 2 true true", "Blood passes them on, reads them and stores them")
	check(nest.next == other and other.cat == cat and nest.lure == lure, "and scripts see what it stored")
	same(nest.fill(cat), 18, "a list keeps them")
	var found := []
	nest.found.connect(func(it: TendonCat) -> void: found.append(it))
	nest.tell(cat)
	same(found, [cat], "a signal has them")
	var said := {}
	for p in nest.get_property_list():
		said[p.name] = [p.class_name, p.hint, p.hint_string]
	same([said.cat, said.next, said.lure], [[&"TendonCat", PROPERTY_HINT_NODE_TYPE, "TendonCat"], [&"TendonNest", PROPERTY_HINT_NODE_TYPE, "TendonNest"], [&"TendonLure", PROPERTY_HINT_RESOURCE_TYPE, "TendonLure"]], "the inspector knows the class")
	for m in nest.get_method_list():
		if m.name == "same_cat":
			same([m.args[0].class_name, m.return.class_name], [&"TendonCat", &"TendonCat"], "and so does a script")
	check($Nest.cat == $Nest/Cat and $Nest.next == null and $Nest.lure.power == 5, "a scene stores them", [$Nest.cat, $Nest.lure])
	var hum := TendonHum.new()
	check(hum.give(tally) == tally and hum.loud == 5.0, "a class of the sound thread gives one")
	hum.loud = 0.5
	check(nest.give_gone(TendonCat.new()) == null, "a freed one is nothing")

	print("mistakes start")
	printerr("mistakes start")
	var plain := Node2D.new()
	for method in ["read_wrong", "write_wrong", "call_wrong"]:
		attempt(keeper, method, [plain])
		same(keeper.steps, 0, "%s: another class ends the callback" % method)
	attempt(keeper, "cat_wrong", [beast])
	same(keeper.steps, 0, "a parent isn't its child")
	for method in ["read_self", "write_self", "call_self"]:
		attempt(keeper, method)
		same(keeper.steps, 0, "%s: a node that is running refuses" % method)
	beast.age = 3
	attempt(keeper, "visit", [beast])
	same([keeper.steps, beast.age], [0, 3], "also if another one asks, and that one ends as well")
	for method in ["call_failing", "call_failing_quietly"]:
		attempt(keeper, method, [beast])
		same([keeper.steps, beast.age], [0, 3], "%s: a method that fails ends the one that called it" % method)
	attempt(keeper, "make_moody")
	same(keeper.steps, 0, "a class that can't be made ends the callback")
	attempt(keeper, "read_gone", [TendonBeast.new()])
	same(keeper.steps, 0, "a freed node ends the callback")
	same(keeper.steps_twice(), 0, "and the keeper still works")
	for wrong: Node in [beast, plain]:
		attempt(nest, "same_cat", [wrong])
		nest.set("cat", wrong)
		check(nest.cat == cat, "%s: a script can't store another class" % wrong.get_class(), nest.cat)
		for method in ["give_wrong", "set_wrong", "keep_wrong", "ask_wrong"]:
			attempt(nest, method, [wrong])
			same([nest.steps, nest.cat], [0, cat], "%s: another class ends the callback, %s" % [method, wrong.get_class()])
	same(nest.fill(cat), 18, "and the nest still works")
	attempt(hum, "give", [lure])
	same([hum.loud, hum.louder(0.25)], [0.5, 0.75], "one of the sound thread can also be used after such a mistake")
	for node: Object in [keeper, beast, cat, plain, nest, other, thing]:
		node.free()
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
