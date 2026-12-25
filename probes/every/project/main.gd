extends Node
## Calls every method a Blood class can override, as Godot would, and compares what comes back.


## Nothing says what is in the padding of a structure.
func same_bytes(got: PackedByteArray, want: PackedByteArray, padding: Array) -> bool:
	for i: int in padding:
		if i < got.size():
			got[i] = 0
	return got == want


func same(got: Variant, want: Variant, on: Object) -> bool:
	if want is StringName and want == &"self":
		return is_same(got, on)
	if got is PackedByteArray and want is Array:
		return same_bytes(got, want[0], want[1])
	if want is Array:
		if not got is Array or got.size() != want.size():
			return false
		for i in want.size():
			if not same(got[i], want[i], on):
				return false
		return true
	# Godot turns texts in a list of names into names itself.
	return got == want and (typeof(got) == typeof(want) or (got is String and want is StringName))


## Once more, with nowhere to put things and nobody to call.
func without_room(probe: Object, c: Array) -> void:
	var args: Array = c[5].duplicate()
	for i in range(0, args.size(), 2):
		if args[i] in [-6, -7, -9]:
			args[i + 1] = 0
		elif args[i] == TYPE_CALLABLE:
			args[i + 1] = Callable()
	if args != c[5]:
		var got: Array = probe.callv("run", [c[0], c[1], c[2], c[3]] + args)
		got[1].free()


func _ready() -> void:
	var probe: Object = ClassDB.instantiate("TendonEvery")
	var marks := {}
	for n in range(10, 26):
		marks[n] = Node.new()
		marks[n].set_meta("n", n)
	var calls: Array = preload("res://calls.gd").all(marks)
	var failures := 0
	for c in calls:
		var args: Array = [c[0], c[1], c[2], c[3]] + c[5]
		var got: Variant = probe.callv("run", args)
		var fine: bool = got is Array and same(got[0], c[6], got[1]) and same(got.slice(2), c[7], got[1])
		if fine and c[8]:
			fine = c[8].has_meta("heard")
			c[8].remove_meta("heard")
		if not fine:
			failures += 1
			print("FAIL %s.%s got: %s\n    wanted: %s %s" % [c[4], c[1], got, c[6], c[7]])
		if got is Array:
			got[1].free()
		without_room(probe, c)
	for n in marks:
		marks[n].free()
	probe.free()
	var methods := {}
	for c in calls:
		methods["%s.%s" % [c[4], c[1]]] = true
	print("every: %d methods, %d failures" % [methods.size(), failures])
	get_tree().quit(0 if failures == 0 else 1)
