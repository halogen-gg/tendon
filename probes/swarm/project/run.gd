extends Node2D
## One benchmark session, printed as one JSON line for tools/bench.py. Run it with --fixed-fps 60.
##
## each:   the engine calls _process on every node, and each node moves itself
## batch:  one call per frame moves every node
## update: one call per frame, and the nodes are only moved after the last one
##
## Every trial starts over and ends with the same positions, to the last bit.
##
## With `-- start` it only makes one mover and quits, which times a cold start.

const MOVERS := 10000
const FRAMES := 20
const WARMUPS := 2
const TRIALS := 20
const EXPECTED := "3942a5420591cee576250cca61366d361d8a5e6e5dbc56e7f7f329aa6ed93fb4"

var ok := true


func digest(nodes: Array[Node2D]) -> String:
	var points := PackedVector2Array()
	for node in nodes:
		points.append(node.position)
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(points.to_byte_array())
	return hash.finish().hex_encode()


func _process(delta: float) -> void:
	set_process(false)
	var native := ClassDB.class_exists(&"TendonMover")
	var swarm: RefCounted = load("res://native.gd" if native else "res://scripted.gd").new()
	var field := Node2D.new()
	add_child(field)
	if OS.get_cmdline_user_args() == PackedStringArray(["start"]):
		ok = swarm.spawn(field, 1).size() == 1
		print("BENCH ", JSON.stringify({"ok": ok, "debug": OS.is_debug_build(), "native": native}))
		get_tree().quit(0 if ok else 1)
		return
	var nodes: Array[Node2D] = swarm.spawn(field, MOVERS)
	var seen := {}
	var times := {}
	for mode: String in ["each", "batch", "update"]:
		var list: Array[float] = []
		for trial in WARMUPS + TRIALS:
			swarm.restart()
			var start := Time.get_ticks_usec()
			match mode:
				"each":
					for frame in FRAMES:
						field.propagate_notification(NOTIFICATION_PROCESS)
				"batch":
					for frame in FRAMES:
						ok = swarm.move_all(delta) == MOVERS and ok
				"update":
					for frame in FRAMES:
						ok = swarm.update_all(delta) == MOVERS and ok
			var spent := Time.get_ticks_usec() - start
			if mode == "update":
				ok = swarm.publish() == MOVERS and ok
			seen[digest(nodes)] = true
			list.append(spent * 1000.0 / (MOVERS * FRAMES))
		# The first trial in a fresh process is the cold one, and the second is still warming up.
		times[mode] = {"cold": list[0], "warm": list.slice(WARMUPS)}
	ok = ok and delta == 1.0 / 60.0 and seen.keys() == [EXPECTED]
	field.free()
	print("BENCH ", JSON.stringify({"ok": ok, "debug": OS.is_debug_build(), "native": native, "digests": seen.keys(), "ns": times}))
	get_tree().quit(0 if ok else 1)
