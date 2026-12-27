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


func count_directly(shelf: TendonShelf, list: Array) -> void: shelf.count(list)
func store_directly(shelf: TendonShelf, list: Array) -> void: shelf.marks = list
func count_entries(atlas: TendonAtlas, map: Dictionary) -> void: atlas.count(map)
func store_entries(atlas: TendonAtlas, map: Dictionary) -> void: atlas.prices = map
func noted_by(atlas: TendonAtlas) -> Signal: return atlas.noted


## The same as a script has it.
class Twin:
	@export var inside: Variant


## A property that can be anything.
func chests(cat: TendonCat, lure: TendonLure, atlas: TendonAtlas) -> void:
	var chest := TendonChest.new()
	add_child(chest)
	var twin := Twin.new()
	check(chest.inside == null and chest.spare == null and chest.look() == "nothing", "a Variant starts as null", chest.look())
	for value: Variant in [true, -7, 0.1, "grüß dich", &"name", ^"a/b:c", Vector2(1.5, -2), Vector2i(3, -4), Color(0.5, 0.25, 1, 0.75), Transform3D(Basis(), Vector3(0, 0, 3)), [1, "two", [3]], {"a": 1, 2: null},
			PackedInt64Array([1, -2]), PackedStringArray(["a", ""]), PackedByteArray(), [1, 2] as Array[int], count_entries, noted_by(atlas), RID(), cat, lure, null]:
		chest.inside = value
		twin.inside = value
		same(chest.inside, twin.inside, "%s is kept as in GDScript" % type_string(typeof(value)))
		chest.set("inside", null)
		chest.set("inside", value)
		same(chest.get("inside"), value, "%s also by name" % type_string(typeof(value)))
	same([chest.spare, chest.note], [null, ""], "the properties next to it stay as they are")
	var shared: Array = [1]
	chest.inside = shared
	shared.append(2)
	check(is_same(chest.inside, shared) and chest.inside == [1, 2], "an array in it is shared, as in GDScript", chest.inside)
	var looks: Array[String] = []
	for value: Variant in [2, "text", Vector2(1, 2), [1, 2], {"a": 1}, cat, lure, count_entries, null]:
		chest.inside = value
		looks.append(chest.look())
	same(looks, ["int 2", "text text", "vector 1.0 2.0", "2 items", "1 entries", "TendonCat", "TendonLure", "other", "nothing"] as Array[String], "Blood reads any of them")
	for value: Variant in [2, "text", Vector2(1, 2), [1, "b"], {"a": 1}, cat, lure, null]:
		chest.put(value)
		same(chest.inside, value, "Blood stores %s" % type_string(typeof(value)))
	chest.put(count_entries)
	same(chest.inside, null, "but a callable becomes null on its way through Blood")
	chest.add(3)
	chest.add(4)
	same(chest.inside, [3, 4], "and changes what is there")
	var full := TendonChest.new()
	full.inside = "full"
	chest.swap(full)
	same([chest.inside, full.inside], ["full", [3, 4]], "and what another node has")
	var held := TendonLure.new()
	# In Godot 4.7, GDScript itself can still hold a new object once more here.
	var first := held.get_reference_count()
	full.inside = held
	full.spare = held
	same(held.get_reference_count(), first + 2, "it keeps a resource alive")
	full.inside = 1
	same(held.get_reference_count(), first + 1, "until it has another value")
	full.free()
	same(held.get_reference_count(), first, "or the node is freed")
	var gone := Node.new()
	chest.inside = gone
	gone.free()
	same(chest.look(), "nothing", "a freed node is nothing to Blood")
	chest.inside = null
	var own := {}
	for p in chest.get_property_list():
		own[p.name] = [p.type, p.hint, p.hint_string, p.usage & PROPERTY_USAGE_DEFAULT, p.usage & PROPERTY_USAGE_NIL_IS_VARIANT]
	for p in twin.get_property_list():
		if p.name == "inside":
			same(own.inside, [p.type, p.hint, p.hint_string, p.usage & PROPERTY_USAGE_DEFAULT, p.usage & PROPERTY_USAGE_NIL_IS_VARIANT], "the inspector gets what it gets for a GDScript variable")
	check($Chest.inside == Vector2(1, 2) and $Chest.spare is TendonLure and $Chest.spare.power == 5 and $Chest.note == "oak", "a scene stores it", [$Chest.inside, $Chest.spare, $Chest.note])
	var copy: TendonChest = $Chest.duplicate()
	same([copy.inside, copy.spare.power], [Vector2(1, 2), 5], "a copy of the node has it too")
	copy.free()
	$Chest.inside = {"a": [1, 2.5]}
	var saved := PackedScene.new()
	saved.pack(self)
	var again := saved.instantiate()
	check(again.get_node("Chest").inside == {"a": [1, 2.5]} and again.get_node("Chest").spare.power == 5, "and so has a scene that is saved again", again.get_node("Chest").inside)
	again.free()
	chest.free()


## Names and paths, for which Godot has types of their own.
func signs() -> void:
	var sign := TendonSign.new()
	add_child(sign)
	same([sign.tag, sign.way, sign.tags, sign.ways, sign.paths, sign.last], [&"", ^"", [] as Array[StringName], {} as Dictionary[StringName, NodePath], [] as Array[NodePath], ""], "a name and a path start empty")
	check(typeof(sign.tag) == TYPE_STRING_NAME and typeof(sign.way) == TYPE_NODE_PATH, "with the right types", [typeof(sign.tag), typeof(sign.way)])
	var values := {"tag": [&"wolf", &"", &"grüß dich"], "way": [^"a/b:c:d", ^"/root/Main", ^"..", ^""], "tags": [[&"a", &"b"] as Array[StringName]], "ways": [{&"a": ^"b/c", &"d": ^""} as Dictionary[StringName, NodePath]], "paths": [[^"a/b", ^"."] as Array[NodePath]]}
	for key: String in values:
		for value: Variant in values[key]:
			same(sign.call("same_" + key, value), value, "%s goes to Blood and back: %s" % [key, value])
			sign.set(key, value)
			same(sign.get(key), value, "and is kept")
	var direct_tag: StringName = sign.same_tag(&"direct")
	var direct_way: NodePath = sign.same_way(^"direct/way:x")
	var direct_tags: Array[StringName] = sign.same_tags([&"x"])
	var direct_ways: Dictionary[StringName, NodePath] = sign.same_ways({&"x": ^"y"})
	check(direct_tag == &"direct" and direct_way == ^"direct/way:x" and direct_tags == [&"x"] and direct_ways == {&"x": ^"y"}, "also in typed calls", [direct_tag, direct_way, direct_tags, direct_ways])
	same(sign.call("same_tag", "text"), &"text", "text becomes a name")
	same(sign.call("same_way", "some/text"), ^"some/text", "and a path")
	same(sign.call("same_tags", ["x", &"y"]), [&"x", &"y"] as Array[StringName], "in an array too")
	sign.set("tag", "text")
	sign.set("way", "some/text")
	sign.set("ways", {"k": "v/w"})
	same([sign.tag, sign.way, sign.ways], [&"text", ^"some/text", {&"k": ^"v/w"} as Dictionary[StringName, NodePath]], "and in properties")
	check(sign.ways.is_same_typed({} as Dictionary[StringName, NodePath]) and sign.tags.is_same_typed([] as Array[StringName]), "which keep their types")
	sign.tag = &"typed"
	sign.way = ^"../Nest/Cat"
	same([sign.tag, sign.way, sign.follow()], [&"typed", ^"../Nest/Cat", $Nest/Cat], "Blood finds the node of a path")
	var second := TendonSign.new()
	same(sign.copy_to(second), "a b/c [d, e] 1 [f]", "Blood passes them on")
	same([second.tag, second.way, second.tags, second.ways, second.paths], [&"typed!", ^"../Nest/Cat", sign.tags, sign.ways, sign.paths], "and stores them in another node")
	second.free()
	var told := []
	sign.repainted.connect(func(tag: StringName, way: NodePath) -> void: told.append([tag, way]))
	sign.tell()
	same(told, [[&"typed", ^"../Nest/Cat"]], "a signal has them")
	var said := {}
	for p in sign.get_property_list():
		said[p.name] = [p.type, p.hint, p.hint_string]
	same([said.tag, said.way, said.tags, said.paths], [[TYPE_STRING_NAME, PROPERTY_HINT_NONE, ""], [TYPE_NODE_PATH, PROPERTY_HINT_NONE, ""], [TYPE_ARRAY, PROPERTY_HINT_ARRAY_TYPE, "StringName"], [TYPE_ARRAY, PROPERTY_HINT_ARRAY_TYPE, "NodePath"]], "the inspector knows them")
	for m in sign.get_method_list():
		if m.name == "same_tag":
			same([m.args[0].type, m.return.type], [TYPE_STRING_NAME, TYPE_STRING_NAME], "and so does a script")
	check($Sign.tag == &"exit" and $Sign.way == ^"../Nest/Cat" and $Sign.follow() == $Nest/Cat and $Sign.tags == [&"a"] and $Sign.ways == {&"b": ^"c"}, "a scene stores them", [$Sign.tag, $Sign.way, $Sign.tags, $Sign.ways])
	var saved := PackedScene.new()
	saved.pack(self)
	var again := saved.instantiate()
	same([again.get_node("Sign").tag, again.get_node("Sign").way, again.get_node("Sign").ways], [&"exit", ^"../Nest/Cat", {&"b": ^"c"} as Dictionary[StringName, NodePath]], "and so does one that is saved again")
	again.free()
	sign.free()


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

	# Lists that say what they hold.
	var shelf := TendonShelf.new()
	var spare := TendonShelf.new()
	add_child(shelf)
	var flags: Array[bool] = [true, false]
	var marks: Array[int] = [3, -9223372036854775807]
	var parts: Array[float] = [0.1, 2.0]
	var words: Array[String] = ["grüß", ""]
	var spots: Array[Vector2] = [Vector2(1, 2)]
	var turns: Array[Transform3D] = [Transform3D(Basis(), Vector3(0, 0, 3)), Transform3D()]
	var packs: Array[PackedInt64Array] = [PackedInt64Array([1, 2]), PackedInt64Array()]
	var rows: Array[Array] = [[1, "a"], []]
	var books: Array[Dictionary] = [{"a": 1}, {}]
	var friends: Array[TendonCat] = [cat, null]
	var nodes: Array[Node] = [cat, self]
	var lures: Array[TendonLure] = [lure]
	var objects: Array[Object] = [thing, tally, null]
	var given := {"flags": flags, "marks": marks, "parts": parts, "words": words, "spots": spots, "turns": turns, "packs": packs, "rows": rows, "books": books, "friends": friends, "nodes": nodes, "lures": lures, "any": objects}
	for key: String in given:
		var list: Array = given[key]
		var back: Array = shelf.call("same_" + key, list)
		check(back == list and back.is_same_typed(list), "Array of %s comes back as it was" % key, back)
		check(shelf.call("same_" + key, []).is_same_typed(list), "%s: an empty one too" % key)
		var plain_list: Array = Array(list, TYPE_NIL, &"", null)
		back = shelf.call("same_" + key, plain_list)
		check(back == list and back.is_same_typed(list), "%s: a plain array is fine if all items fit" % key, back)
	# The same without looking the method up by name.
	var direct_marks: Array[int] = shelf.same_marks(marks)
	var direct_friends: Array[TendonCat] = shelf.same_friends(friends)
	var loose: Array = [1, 2]
	var direct_parts: Array[float] = shelf.same_parts(loose)
	check(direct_marks == marks and direct_friends == friends and typeof(direct_parts[0]) == TYPE_FLOAT and direct_parts == [1.0, 2.0], "and with types a script knows", [direct_marks, direct_friends, direct_parts])
	check(shelf.call("same_marks", PackedInt32Array([5, 6])) == [5, 6], "a packed array fits too")
	check(tally.get_reference_count() == 2 and lure.get_reference_count() > 1, "without keeping a reference", tally.get_reference_count())

	for key: String in ["marks", "parts", "words", "spots", "rows", "friends", "lures"]:
		check(shelf.get(key) == [] and shelf.get(key).is_same_typed(given[key]), "%s starts empty, with its type" % key)
	shelf.marks = marks
	marks.append(8)
	same(shelf.marks, marks, "a list with the right type is shared, as in GDScript")
	shelf.set("parts", [1, 2.5])
	check(shelf.parts == [1.0, 2.5] and shelf.parts.is_same_typed(parts), "a plain one is stored with the type", shelf.parts)
	shelf.set("lures", [lure])
	shelf.lures = lures
	check(shelf.lures == lures, "also one of resources", shelf.lures)
	same(spare.tidy(shelf, cat), '[7] [a, ü] 18 [0.5, 2.0] 1 3 1', "Blood reads, stores and passes them on")
	check(shelf.words == ["a", "ü"] and shelf.words.is_same_typed(words) and shelf.friends == [cat, cat] and shelf.friends.is_same_typed(friends) and spare.marks == [7], "and scripts see what it stored", [shelf.words, shelf.friends, spare.marks])
	same(shelf.steps, 1, "and it ran there once")
	var heard := []
	shelf.shown.connect(func(who: Array[TendonCat], numbers: Array[int], plain_list: Array) -> void: heard.append([who, numbers, plain_list]))
	shelf.tell([cat, cat])
	check(heard == [[[cat, cat], [4, 5], [6, "b"]]] and not heard[0][2].is_typed(), "a signal has them, for a function that wants the type", heard)
	var ends := []
	shelf.labelled.connect(func(at: Array[Vector2]) -> void: ends.append(at))
	shelf.start([1, 2.5])
	for i in 600:
		if ends: break
		await get_tree().process_frame
	check(ends == [[Vector2(1, 0), Vector2(2.5, 0)]] and shelf.words == ["x1.0", "y2.5"] and shelf.spots == ends[0], "a job takes and gives them", [ends, shelf.words])
	ends.clear()
	var changing: Array[float] = [1.0, 2.0]
	shelf.start_label(changing, words)
	changing.clear()
	for i in 600:
		if ends: break
		await get_tree().process_frame
	check(ends == [[Vector2(1, 0), Vector2(2, 0)]], "and has its own copy", ends)
	said = {}
	for p in shelf.get_property_list():
		said[p.name] = [p.type, p.hint, p.hint_string]
	same([said.marks, said.spots, said.friends, said.lures], [[TYPE_ARRAY, PROPERTY_HINT_ARRAY_TYPE, "int"], [TYPE_ARRAY, PROPERTY_HINT_ARRAY_TYPE, "Vector2"], [TYPE_ARRAY, PROPERTY_HINT_TYPE_STRING, "24/34:TendonCat"], [TYPE_ARRAY, PROPERTY_HINT_ARRAY_TYPE, "24/17:TendonLure"]], "the inspector knows what they hold")
	for m in shelf.get_method_list():
		if m.name == "same_friends":
			same([m.args[0].hint, m.args[0].hint_string, m.return.hint, m.return.hint_string], [PROPERTY_HINT_ARRAY_TYPE, "TendonCat", PROPERTY_HINT_ARRAY_TYPE, "TendonCat"], "and so does a script")
	check($Shelf.marks == [1, 2] and $Shelf.marks.is_same_typed(marks) and $Shelf.friends == [$Nest/Cat] and $Shelf.lures[0].power == 5 and $Shelf.parts == [1.0, 2.0], "a scene stores them", [$Shelf.marks, $Shelf.friends, $Shelf.lures, $Shelf.parts])
	var twin: TendonShelf = $Shelf.duplicate()
	check(twin.marks == [1, 2] and twin.marks.is_same_typed(marks), "and a copy of the node has them", twin.marks)
	twin.free()
	var saved := PackedScene.new()
	saved.pack(self)
	var again := saved.instantiate()
	var kept: TendonShelf = again.get_node("Shelf")
	check(kept.friends == [again.get_node("Nest/Cat")] and kept.marks == [1, 2] and kept.lures[0].power == 5, "and a scene that is saved again too", [kept.friends, kept.marks, kept.lures])
	again.free()

	# Dictionaries that say what they hold.
	var atlas := TendonAtlas.new()
	var second := TendonAtlas.new()
	add_child(atlas)
	var switches: Dictionary[bool, String] = {true: "on", false: "grüß"}
	var prices: Dictionary[String, int] = {"oats": 3, "hay": -9223372036854775807, "": 1}
	var halves: Dictionary[int, float] = {4: 0.1, -1: 2.0}
	var tiles: Dictionary[Vector2i, Vector2] = {Vector2i(3, -4): Vector2(1, 2), Vector2i(): Vector2()}
	var angles: Dictionary[float, Transform3D] = {0.5: Transform3D(Basis(), Vector3(0, 0, 3))}
	var pots: Dictionary[Color, PackedInt64Array] = {Color(0.5, 0.25, 1, 0.75): PackedInt64Array([1, 2])}
	var tables: Dictionary[String, Array] = {"a": [1, "a"], "b": []}
	var volumes: Dictionary[String, Dictionary] = {"a": {1: "b"}, "b": {}}
	var mixed: Dictionary[String, Variant] = {"a": 1, "b": "c", "d": null, "e": [1]}
	var pals: Dictionary[String, TendonCat] = {"best": cat, "none": null}
	var baits: Dictionary[int, TendonLure] = {7: lure}
	var things: Dictionary[int, Object] = {1: thing, 2: tally, 3: null}
	var maps := {"flags": switches, "prices": prices, "parts": halves, "tiles": tiles, "turns": angles, "packs": pots, "rows": tables, "books": volumes, "any": mixed, "friends": pals, "lures": baits, "objects": things}
	for key: String in maps:
		var map: Dictionary = maps[key]
		var got: Dictionary = atlas.call("same_" + key, map)
		check(got == map and got.keys() == map.keys() and got.is_same_typed(map), "Dictionary of %s comes back as it was, in order" % key, got)
		got = atlas.call("same_" + key, {})
		check(got.is_empty() and got.is_same_typed(map), "%s: an empty dictionary too" % key)
		var plain_map := Dictionary(map, TYPE_NIL, &"", null, TYPE_NIL, &"", null)
		got = atlas.call("same_" + key, plain_map)
		check(got == map and got.is_same_typed(map), "%s: a plain dictionary is fine if all entries fit" % key, got)
	# The same without looking the method up by name.
	var direct_prices: Dictionary[String, int] = atlas.same_prices(prices)
	var direct_pals: Dictionary[String, TendonCat] = atlas.same_friends(pals)
	var loose_map: Dictionary = {1.0: 2, 3: 0.5}
	var direct_halves: Dictionary[int, float] = atlas.same_parts(loose_map)
	check(direct_prices == prices and direct_pals == pals and direct_halves == {1: 2.0, 3: 0.5} and typeof(direct_halves.keys()[0]) == TYPE_INT and typeof(direct_halves[1]) == TYPE_FLOAT, "and with types a script knows", [direct_prices, direct_pals, direct_halves])
	check(tally.get_reference_count() == 3, "without keeping a reference to a value", tally.get_reference_count())
	for key: String in ["prices", "tiles", "parts", "any", "friends", "lures"]:
		check(atlas.get(key) == {} and atlas.get(key).is_same_typed(maps[key]), "%s starts empty, with its types" % key)
	atlas.prices = prices
	prices["corn"] = 8
	same(atlas.prices, prices, "a dictionary with the right types is shared, as in GDScript")
	atlas.set("parts", {1: 2, 3.0: 2.5})
	check(atlas.parts == {1: 2.0, 3: 2.5} and atlas.parts.is_same_typed(halves), "a plain one is stored with the types", atlas.parts)
	atlas.any = mixed
	atlas.lures = baits
	check(atlas.any == mixed and atlas.lures == baits, "also one of anything, and of resources", [atlas.any, atlas.lures])
	same(atlas.tidy(second, cat), "[oats, , corn] [4, 1, 8] 9 true 1 3 0", "Blood reads, stores and passes dictionaries on")
	check(second.prices.keys() == ["oats", "", "corn"] and second.prices.is_same_typed(prices) and second.friends == {"best": cat} and second.friends.is_same_typed(pals) and second.tiles == {Vector2i(1, 2): Vector2(0.5, 0)}, "and scripts see what is in them", [second.prices, second.friends, second.tiles])
	same([second.steps, prices.has("hay")], [1, true], "and Blood had a copy")
	var notes := []
	atlas.noted.connect(func(who: Dictionary[String, TendonCat], what: Dictionary[String, int], plain_map: Dictionary) -> void: notes.append([who, what, plain_map]))
	atlas.tell(cat)
	check(notes == [[{"best": cat}, {"oats": 4}, {"b": "b"}]] and not notes[0][2].is_typed(), "a signal has dictionaries, for a function that wants the types", notes)
	var sums := []
	atlas.summed.connect(func(of: Dictionary[int, float]) -> void: sums.append(of))
	atlas.start({"a": 1, "b": 5})
	for i in 600:
		if sums: break
		await get_tree().process_frame
	check(sums == [{1: 0.5, 5: 2.5}] and atlas.prices == {"a": 1, "b": 5} and atlas.prices.keys() == ["a", "b"], "a job takes and gives dictionaries", [sums, atlas.prices])
	sums.clear()
	var moving: Dictionary[String, int] = {"c": 4}
	atlas.start_sum(moving)
	moving.clear()
	for i in 600:
		if sums: break
		await get_tree().process_frame
	check(sums == [{4: 2.0}], "and has its own copy of them", sums)
	said = {}
	for p in atlas.get_property_list():
		said[p.name] = [p.type, p.hint, p.hint_string]
	same([said.prices, said.any, said.friends, said.lures], [[TYPE_DICTIONARY, PROPERTY_HINT_TYPE_STRING, "4:;2:"], [TYPE_DICTIONARY, PROPERTY_HINT_TYPE_STRING, "4:;0:"], [TYPE_DICTIONARY, PROPERTY_HINT_TYPE_STRING, "4:;24/34:TendonCat"], [TYPE_DICTIONARY, PROPERTY_HINT_TYPE_STRING, "2:;24/17:TendonLure"]], "the inspector knows what dictionaries hold")
	for m in atlas.get_method_list():
		if m.name == "same_friends":
			same([m.args[0].hint, m.args[0].hint_string, m.return.hint, m.return.hint_string], [PROPERTY_HINT_DICTIONARY_TYPE, "String;TendonCat", PROPERTY_HINT_DICTIONARY_TYPE, "String;TendonCat"], "and a script knows it")
	check($Atlas.prices == {"oats": 2} and $Atlas.prices.is_same_typed(prices) and $Atlas.friends == {"best": $Nest/Cat} and $Atlas.lures[1].power == 5 and $Atlas.parts == {1: 2.0}, "a scene stores dictionaries", [$Atlas.prices, $Atlas.friends, $Atlas.lures, $Atlas.parts])
	var pair: TendonAtlas = $Atlas.duplicate()
	check(pair.prices == {"oats": 2} and pair.prices.is_same_typed(prices), "a copy of the node has them too", pair.prices)
	pair.free()
	saved = PackedScene.new()
	saved.pack(self)
	again = saved.instantiate()
	var stored: TendonAtlas = again.get_node("Atlas")
	check(stored.friends == {"best": again.get_node("Nest/Cat")} and stored.prices == {"oats": 2} and stored.lures[1].power == 5, "and so has a scene that is saved again", [stored.friends, stored.prices, stored.lures])
	again.free()

	chests(cat, lure, atlas)
	signs()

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
	shelf.steps = 0
	shelf.marks = [1, 2] as Array[int]
	for bad: Array in [[1, "x"], [null], [1, 2, cat]]:
		attempt(shelf, "count", [bad])
		count_directly(shelf, bad)
		shelf.set("marks", bad)
		store_directly(shelf, bad)
		same([shelf.steps, shelf.marks], [0, [1, 2]], "%s: an item that doesn't fit changes nothing" % [bad.size()])
	attempt(shelf, "start_label", [["x"], words])
	attempt(shelf, "same_friends", [[cat, beast]])
	shelf.friends = [cat] as Array[TendonCat]
	shelf.set("friends", [plain])
	same(shelf.friends, [cat], "nor does an object of another class")
	heard.clear()
	for method in ["give_wrong", "set_wrong", "tell_wrong", "ask_wrong"]:
		attempt(shelf, method, [plain])
		same([shelf.steps, shelf.friends, heard], [0, [cat], []], "%s: another class ends the callback" % method)
	same([shelf.count([1]), shelf.steps], [1, 1], "and the shelf still works")
	atlas.steps = 0
	atlas.prices = {"a": 1} as Dictionary[String, int]
	for bad: Dictionary in [{"a": 1, "b": "x"}, {2: 1}, {"a": null}, {cat: 1}]:
		attempt(atlas, "count", [bad])
		count_entries(atlas, bad)
		atlas.set("prices", bad)
		store_entries(atlas, bad)
		same([atlas.steps, atlas.prices], [0, {"a": 1}], "%s: an entry that doesn't fit changes nothing" % [bad.keys()])
	attempt(atlas, "count_parts", [{1: 0.5, 1.0: 2.5}])
	same(atlas.steps, 0, "nor do two keys that become the same")
	attempt(atlas, "start_sum", [{"x": "y"}])
	attempt(atlas, "same_friends", [{"a": cat, "b": beast}])
	atlas.friends = {"best": cat} as Dictionary[String, TendonCat]
	atlas.set("friends", {"best": plain})
	same(atlas.friends, {"best": cat}, "nor does a value of another class")
	notes.clear()
	for method in ["give_wrong", "set_wrong", "tell_wrong", "ask_wrong"]:
		attempt(atlas, method, [plain])
		same([atlas.steps, atlas.friends, notes], [0, {"best": cat}, []], "%s: another class in a dictionary ends the callback" % method)
	same([atlas.count({"a": 1}), atlas.steps], [1, 1], "and the atlas still works")
	for i in 3:
		attempt($Sign, "fail", [&"bad", ^"some/long/path:with/parts"])
		attempt($Sign, "same_tag", [5])
		attempt($Sign, "same_way", [[]])
		$Sign.set("tag", 5)
	same([$Sign.tag, $Sign.fail(&"good", ^"x/y")], [&"exit", ^"x/y"], "a sign still works after mistakes with names and paths")
	for node: Object in [atlas, second, shelf, spare, keeper, beast, cat, plain, nest, other, thing]:
		node.free()
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
