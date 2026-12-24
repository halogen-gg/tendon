extends Node
## Misuse and repetition: godot --headless --path . res://stress.tscn
## The deliberate mistakes make Godot print errors. What counts is that every check passes.

const CYCLES := 10000

var checks := 0
var failures := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what)


# In the editor's Godot a failed call ends the function it is in, so each mistake gets its own. In an
# exported game the function goes on, and the call gives null.
func dynamic_trap(node: Node) -> Variant:
	return node.trap()


func typed_trap(node: TendonProbe) -> int:
	return node.trap()


func too_many(node: Node) -> Variant:
	return node.add(1, 2)


func wrong_type(node: Node) -> Variant:
	return node.add("text")


func off_thread(node: Node) -> Variant:
	return node.answer()


func _ready() -> void:
	var probe := TendonProbe.new()
	check(dynamic_trap(probe) == null, "a trap fails the call")
	check(probe.answer() == 42, "still usable after a trap")
	check(typed_trap(probe) == 0, "a trap in a typed call gives 0")
	check(probe.answer() == 42, "still usable after a typed trap")
	check(too_many(probe) == null, "too many arguments refused")
	check(wrong_type(probe) == null, "wrong argument type refused")

	var thread := Thread.new()
	thread.start(off_thread.bind(probe))
	check(thread.wait_to_finish() == null, "call from another thread refused")
	check(probe.answer() == 42, "still usable on the main thread")

	var ok := true
	for i in CYCLES:
		var node := TendonProbe.new()
		ok = ok and node.answer() == 42 and probe.live_count() == 2
		node.free()
	check(ok and probe.live_count() == 1, "%d create/free cycles leave nothing behind" % CYCLES)

	var nodes: Array[TendonProbe] = []
	for i in CYCLES:
		nodes.append(TendonProbe.new())
	check(probe.live_count() == CYCLES + 1, "%d alive at once" % CYCLES)
	for node in nodes:
		add_child(node)
	ok = nodes.all(func(node: TendonProbe) -> bool: return node.is_inside_tree())
	check(ok, "all in the tree")
	for node in nodes:
		node.free()
	check(probe.live_count() == 1, "all freed")
	check(probe.rejected_count() == 0, "no stale handle seen")
	probe.free()

	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 and checks == 13 else 1)
