extends RefCounted
## The movers written with the typed SDK. Takes the place of native.gd in that version.

var movers: Array[TendonMover] = []
var crowd := TendonCrowd.new()
var field: Node2D


func spawn(parent: Node2D, count: int) -> Array[Node2D]:
	field = parent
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
	crowd.restart(movers.size())


func move_all(delta: float) -> int:
	return crowd.move_all(field, delta)


func update_all(delta: float) -> int:
	return crowd.update_all(delta)


func publish() -> int:
	return crowd.publish(field)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		crowd.free()
