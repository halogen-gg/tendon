extends RefCounted
## The movers from the extension, Blood or C.

var movers: Array[TendonMover] = []


func spawn(field: Node2D, count: int) -> Array[Node2D]:
	var nodes: Array[Node2D] = []
	for i in count:
		var mover := TendonMover.new()
		field.add_child(mover)
		mover.set_process(false)
		movers.append(mover)
		nodes.append(mover)
	return nodes


func restart() -> void:
	for n in movers.size():
		movers[n].restart(n)


func move_all(delta: float) -> int:
	return movers[0].move_all(delta)


func update_all(delta: float) -> int:
	return movers[0].update_all(delta)


func publish() -> int:
	return movers[0].publish()
