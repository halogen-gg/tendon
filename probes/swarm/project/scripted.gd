extends RefCounted
## The movers without any native code.

const Mover := preload("res://mover.gd")
const SIZE := Vector2(1280, 720)
const PULL := 300.0
const DRAG := 0.995

var movers: Array[Mover] = []
var positions := PackedVector2Array()
var velocities := PackedVector2Array()


func spawn(field: Node2D, count: int) -> Array[Node2D]:
	var nodes: Array[Node2D] = []
	for i in count:
		var mover := Mover.new()
		field.add_child(mover)
		mover.set_process(false)
		movers.append(mover)
		nodes.append(mover)
	positions.resize(count)
	velocities.resize(count)
	return nodes


func restart() -> void:
	for n in movers.size():
		positions[n] = Vector2(n * 7919 % 1280, n * 104729 % 720)
		velocities[n] = Vector2(n * 31 % 201 - 100, n * 17 % 201 - 100)
		movers[n].position = positions[n]
		movers[n].velocity = velocities[n]


func move_all(delta: float) -> int:
	update_all(delta)
	return publish()


func update_all(delta: float) -> int:
	for n in positions.size():
		var at := positions[n]
		var direction := (SIZE * 0.5 - at).normalized()
		var velocity := (velocities[n] + direction * (PULL * delta)) * DRAG
		var next := at + velocity * delta
		if next.x < 0.0:
			next.x = 0.0
			velocity.x = -velocity.x
		elif next.x > SIZE.x:
			next.x = SIZE.x
			velocity.x = -velocity.x
		if next.y < 0.0:
			next.y = 0.0
			velocity.y = -velocity.y
		elif next.y > SIZE.y:
			next.y = SIZE.y
			velocity.y = -velocity.y
		positions[n] = next
		velocities[n] = velocity
	return positions.size()


func publish() -> int:
	for n in movers.size():
		movers[n].position = positions[n]
	return movers.size()
