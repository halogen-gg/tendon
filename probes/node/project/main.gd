extends Node
## Uses the native class from a scene and checks every answer. Exits 0 only if all checks pass.

var checks := 0
var failures := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what)


func _ready() -> void:
	var probe: Node = $Probe
	check(probe.get_class() == "TendonProbe" and probe is Node, "scene holds a native TendonProbe")
	check(probe.ready_count() == 1, "engine called the native _ready once")
	check(probe.answer() == 42, "dynamic call returns 42")
	var typed: TendonProbe = $Probe
	var answer: int = typed.answer()
	check(answer == 42, "typed call returns 42")
	check(typed.add(41) == 42 and probe.add(-2) == -1, "argument reaches the method")

	var made := ClassDB.instantiate("TendonProbe") as Node
	check(made.ready_count() == 0, "a node outside the tree has not been readied")
	add_child(made)
	check(made.ready_count() == 1 and probe.ready_count() == 1, "instances keep separate state")
	check(probe.live_count() == 2, "two instances alive")
	made.free()
	check(probe.live_count() == 1, "free() reaches the native side")

	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 and checks == 9 else 1)
