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
	for node: Node in [keeper, beast, cat, plain]:
		node.free()
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
