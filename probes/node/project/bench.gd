extends Node
## One timing session: 2 warmups, then 20 measured trials, printed as one JSON line for
## tools/bench.py. Every loop also checks its result.

const CALLS := 200000
const NODES := 10000
const WARMUPS := 2
const TRIALS := 20


func empty_loop(_node: TendonProbe) -> bool:
	var sum := 0
	for i in CALLS:
		sum += 42
	return sum == 42 * CALLS


func typed_call(node: TendonProbe) -> bool:
	var sum := 0
	for i in CALLS:
		sum += node.answer()
	return sum == 42 * CALLS


func typed_argument(node: TendonProbe) -> bool:
	var sum := 0
	for i in CALLS:
		sum = node.add(sum)
	return sum == CALLS


func dynamic_call(node: Object) -> bool:
	var sum := 0
	for i in CALLS:
		sum += node.answer()
	return sum == 42 * CALLS


func create_free(_node: TendonProbe) -> bool:
	var before := Performance.get_monitor(Performance.OBJECT_COUNT)
	for i in NODES:
		TendonProbe.new().free()
	return before > 0 and Performance.get_monitor(Performance.OBJECT_COUNT) == before


func ready_callback(_node: TendonProbe) -> bool:
	var child := TendonProbe.new()
	for i in NODES:
		child.request_ready()
		add_child(child)
		remove_child(child)
	var ok := child.ready_count() == NODES
	child.free()
	return ok


func _process(_delta: float) -> void:
	var node := TendonProbe.new()
	var work := {
		"empty_loop": [empty_loop, CALLS], "typed_call": [typed_call, CALLS],
		"typed_argument": [typed_argument, CALLS], "dynamic_call": [dynamic_call, CALLS],
		"create_free": [create_free, NODES], "ready_callback": [ready_callback, NODES],
	}
	if ClassDB.class_has_method(&"TendonProbe", &"set_value"):
		var properties: Script = load("res://bench_property.gd")
		work["property_update"] = [properties.property_update.bind(CALLS), CALLS]
		work["property_read"] = [properties.property_read.bind(CALLS), CALLS]
	var ok := true
	var result := {}
	for key: String in work:
		var times: Array[float] = []
		var cold := 0.0
		for trial in WARMUPS + TRIALS:
			var start := Time.get_ticks_usec()
			ok = work[key][0].call(node) and ok
			var spent := Time.get_ticks_usec() - start
			if trial == 0:
				cold = spent * 1000.0 / work[key][1]
			if trial >= WARMUPS:
				times.append(spent * 1000.0 / work[key][1])
		result[key] = {"cold": cold, "warm": times}
	node.free()
	print("BENCH ", JSON.stringify({"ok": ok, "debug": OS.is_debug_build(), "native": true, "ns": result}))
	get_tree().quit(0 if ok else 1)
