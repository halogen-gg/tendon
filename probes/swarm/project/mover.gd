extends Node2D
## One mover in GDScript. The arithmetic matches swarm.blood step by step: Vector2 is single
## precision, so every operation rounds the same way.

const SIZE := Vector2(1280, 720)
const PULL := 300.0
const DRAG := 0.995

var velocity := Vector2.ZERO


func _process(delta: float) -> void:
	var direction := (SIZE * 0.5 - position).normalized()
	velocity = (velocity + direction * (PULL * delta)) * DRAG
	var next := position + velocity * delta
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
	position = next
