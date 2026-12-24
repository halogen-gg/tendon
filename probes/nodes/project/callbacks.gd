extends Node
## Makes Godot call every callback a Blood class can have, by doing what a player or the engine would.

var checks := 0
var failures := 0


func check(ok: bool, what: String, got: Variant = null) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what, "" if ok else " got: %s" % [got])


func said(node: Object) -> String:
	return node.get_meta("log", "")


func frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
		await get_tree().process_frame


func move(to: Vector2, held := 0) -> void:
	var e := InputEventMouseMotion.new()
	e.position = to
	e.global_position = to
	e.relative = Vector2(20, 20)
	e.button_mask = held
	get_viewport().push_input(e)


func button(at: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = MOUSE_BUTTON_LEFT
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	e.pressed = pressed
	get_viewport().push_input(e)


func click(at: Vector2) -> void:
	button(at, true)
	button(at, false)


func add(node: Node) -> Node:
	add_child(node)
	return node


func _ready() -> void:
	get_window().size = Vector2i(800, 600)
	await input()
	await controls()
	await dragging()
	await widgets()
	await physics()
	await tiles_and_bones()
	paths()
	await boxes_and_text()
	await shapes()
	resources()
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)


func input() -> void:
	var keys := add(TendonKeys.new())
	var e := InputEventKey.new()
	e.keycode = KEY_A
	e.pressed = true
	get_viewport().push_input(e)
	check(said(keys) == "input:InputEventKey shortcut key:65 unhandled ", "a key reaches the four input callbacks in order", said(keys))
	keys.free()


func controls() -> void:
	var board: TendonBoard = add(TendonBoard.new())
	board.position = Vector2(100, 100)
	await frames(3)
	check(board.drawn >= 1, "_draw", board.drawn)
	var drawn := board.drawn
	board.queue_redraw()
	await frames(2)
	check(board.drawn == drawn + 1, "_draw again when asked")
	check(board.get_combined_minimum_size() == Vector2(70, 60) and board.size == Vector2(70, 60), "_get_minimum_size", board.size)
	board.size = Vector2(1000, 1000)
	check(board.get_combined_maximum_size() == Vector2(300, 200), "_get_maximum_size", board.get_combined_maximum_size())
	board.size = Vector2(70, 60)
	check(board.get_tooltip(Vector2(5, 5)) == "tip at 5", "_get_tooltip", board.get_tooltip(Vector2(5, 5)))
	check(board.get_cursor_shape(Vector2(5, 5)) == 2 and board.get_cursor_shape(Vector2(20, 5)) == 3, "_get_cursor_shape")
	click(Vector2(110, 110))
	var inside := said(board)
	check(inside.contains("gui:InputEventMouseButton"), "_gui_input", inside)
	click(Vector2(160, 110))
	check(said(board) == inside, "_has_point decides what counts as inside", said(board))
	move(Vector2(110, 110))
	await get_tree().create_timer(1.0).timeout
	check(said(board).contains("tooltip:tip_at_10"), "_make_custom_tooltip", said(board))
	check(not get_tree().root.find_children("BloodTip", "", true, false).is_empty(), "Godot shows the tooltip Blood made")
	move(Vector2(700, 500))
	board.free()
	await frames(2)


func dragging() -> void:
	var from: TendonBoard = add(TendonBoard.new())
	var to: TendonBoard = add(TendonBoard.new())
	to.position = Vector2(200, 0)
	await frames(2)
	button(Vector2(10, 10), true)
	move(Vector2(30, 30), MOUSE_BUTTON_MASK_LEFT)
	move(Vector2(45, 45), MOUSE_BUTTON_MASK_LEFT)
	check(get_viewport().gui_get_drag_data() == ["card", 7], "_get_drag_data", get_viewport().gui_get_drag_data())
	move(Vector2(210, 10), MOUSE_BUTTON_MASK_LEFT)
	button(Vector2(210, 10), false)
	check(said(to).contains("drop:[card,7,]"), "_can_drop_data and _drop_data", said(to))
	from.free()
	to.free()


func widgets() -> void:
	var push: TendonPush = add(TendonPush.new())
	push.size = Vector2(80, 40)
	push.toggle_mode = true
	await frames(2)
	click(Vector2(10, 10))
	click(Vector2(10, 10))
	check(said(push).count("pressed") == 2 and said(push).contains("toggled:true") and said(push).contains("toggled:false"), "_pressed and _toggled", said(push))
	push.free()
	var slide: TendonSlide = add(TendonSlide.new())
	slide.value = 42
	check(said(slide) == "value:42 ", "_value_changed", said(slide))
	slide.free()
	var pane := TendonPane.new()
	pane.visible = false
	add(pane)
	check(pane.get_contents_minimum_size() == Vector2(321, 123), "_get_contents_minimum_size", pane.get_contents_minimum_size())
	pane.free()


func physics() -> void:
	get_viewport().physics_object_picking = true
	var ball: TendonBall = TendonBall.new()
	var circle := CollisionShape2D.new()
	circle.shape = CircleShape2D.new()
	circle.shape.radius = 30
	ball.add_child(circle)
	ball.input_pickable = true
	ball.position = Vector2(400, 300)
	add(ball)
	await frames(3)
	check(said(ball).contains("forces:0"), "_integrate_forces in 2D", said(ball))
	move(Vector2(400, 300))
	await frames(3)
	click(Vector2(400, 300))
	await frames(3)
	move(Vector2(700, 500))
	await frames(3)
	var log := said(ball)
	check(log.contains(" enter ") and log.contains("shape_enter:0"), "_mouse_enter and _mouse_shape_enter in 2D", log)
	check(log.contains("event:0:true"), "_input_event in 2D", log)
	check(log.contains(" exit ") and log.contains("shape_exit:0"), "_mouse_exit and _mouse_shape_exit in 2D", log)
	# Godot adds gravity after the callback, so one step of it is left. Falling freely would be 10 steps.
	check(ball.linear_velocity.y < 20, "the velocity Blood set counts", ball.linear_velocity)
	ball.free()

	var camera := Camera3D.new()
	camera.position = Vector3(0, 0, 5)
	add(camera)
	camera.make_current()
	var crate: TendonCrate = TendonCrate.new()
	var box := CollisionShape3D.new()
	box.shape = BoxShape3D.new()
	crate.add_child(box)
	add(crate)
	await frames(3)
	check(said(crate).contains("forces"), "_integrate_forces in 3D", said(crate))
	var middle := camera.unproject_position(crate.position)
	move(middle)
	await frames(3)
	click(middle)
	await frames(3)
	move(Vector2(5, 5))
	await frames(3)
	log = said(crate)
	check(log.contains(" enter ") and log.contains(" exit "), "_mouse_enter and _mouse_exit in 3D", log)
	check(log.contains("event:0:1:true"), "_input_event in 3D", log)
	crate.free()
	camera.free()


func tiles_and_bones() -> void:
	var tiles := TileSet.new()
	var source := TileSetAtlasSource.new()
	source.texture = ImageTexture.create_from_image(Image.create_empty(16, 16, false, Image.FORMAT_RGBA8))
	source.texture_region_size = Vector2i(16, 16)
	source.create_tile(Vector2i.ZERO)
	var id := tiles.add_source(source)
	var ground: TendonGround = TendonGround.new()
	ground.tile_set = tiles
	for x in 4:
		ground.set_cell(Vector2i(x, 1), id, Vector2i.ZERO)
	add(ground)
	await frames(3)
	check(said(ground).contains("tile:2,1") and said(ground).count("tile:") == said(ground).count("tile:2,1"), "_use_tile_data_runtime_update picks the cell and _tile_data_runtime_update changes it", said(ground))
	ground.free()

	var skeleton := Skeleton3D.new()
	skeleton.add_bone("root")
	var bend := TendonBend.new()
	skeleton.add_child(bend)
	add(skeleton)
	await frames(3)
	check(said(bend).count("bend:true ") == 1, "_process_modification_with_delta", said(bend))
	check(said(bend).contains("skeleton:false:true") and said(bend).contains("names"), "_skeleton_changed and _validate_bone_names", said(bend))
	skeleton.free()


## Four corners: from 1 to 4 over 2 or 3 or 5.
func corners(graph: Object, at: Callable) -> void:
	for i in range(1, 6):
		graph.add_point(i, at.call(i))
	for middle in [2, 3, 5]:
		graph.connect_points(1, middle)
		graph.connect_points(middle, 4)


func paths() -> void:
	for graph: Object in [TendonRoute.new(), TendonClimb.new()]:
		var flat := graph is AStar2D
		corners(graph, func(i: int) -> Variant: return Vector2(i, 0) if flat else Vector3(i, 0, 0))
		check(graph.get_id_path(1, 4)[1] != 3, "_compute_cost in %s" % ["2D" if flat else "3D"], graph.get_id_path(1, 4))
		graph.neighbor_filter_enabled = true
		check(Array(graph.get_id_path(1, 4)) == [1, 5, 4], "_filter_neighbor in %s" % ["2D" if flat else "3D"], graph.get_id_path(1, 4))
		check(said(graph).contains("estimate:5:4"), "_estimate_cost in %s" % ["2D" if flat else "3D"], said(graph))
	var grid := TendonGrid.new()
	grid.region = Rect2i(0, 0, 3, 3)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	var path := grid.get_id_path(Vector2i(0, 0), Vector2i(0, 2))
	check(path.has(Vector2i(2, 1)) and path.size() == 7, "_compute_cost on a grid", path)
	check(said(grid).contains("estimate:0,2"), "_estimate_cost on a grid", said(grid))


func boxes_and_text() -> void:
	var frame := TendonFrame.new()
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", frame)
	add(panel)
	await frames(3)
	check(said(frame).contains("draw:true:44x33"), "_draw of a style box", said(frame))
	check(panel.size == Vector2(44, 33), "_get_minimum_size of a style box", panel.size)
	check(frame.test_mask(Vector2(10, 5), Rect2(0, 0, 44, 33)) and not frame.test_mask(Vector2(30, 5), Rect2(0, 0, 44, 33)), "_test_mask")
	panel.free()
	# Godot asks when it draws a box upside down, as for a title at the bottom.
	var fold := FoldableContainer.new()
	fold.title_position = FoldableContainer.POSITION_BOTTOM
	fold.add_theme_stylebox_override("title_panel", frame)
	add(fold)
	await frames(3)
	check(said(frame).contains("rect "), "_get_draw_rect", said(frame))
	fold.free()

	var notes := TendonNotes.new()
	notes.size = Vector2(200, 100)
	add(notes)
	notes.grab_focus()
	await frames(2)
	var e := InputEventKey.new()
	e.keycode = KEY_B
	e.unicode = 98
	e.pressed = true
	get_viewport().push_input(e)
	check(notes.text == "<98>" and said(notes).contains("letter:98:"), "_handle_unicode_input", [notes.text, said(notes)])
	notes.backspace()
	notes.cut()
	notes.copy()
	notes.paste()
	check(notes.text == "<98>" and said(notes).ends_with("backspace:-1 cut:-1 copy:-1 paste:-1 "), "_backspace, _cut, _copy and _paste", said(notes))
	notes.paste_primary_clipboard()
	check(said(notes).ends_with("primary:-1 "), "_paste_primary_clipboard", said(notes))
	notes.free()

	var wave := TendonWave.new()
	var label := RichTextLabel.new()
	label.size = Vector2(300, 50)
	label.push_customfx(wave, {})
	label.add_text("wavy")
	label.pop()
	add(label)
	await frames(5)
	check(said(wave).begins_with("letter:0 letter:1 letter:2"), "_process_custom_fx", said(wave))
	label.free()

	var port := TendonPort.new()
	port.size = Vector2(100, 100)
	var inner := SubViewport.new()
	port.add_child(inner)
	var keys := TendonKeys.new()
	inner.add_child(keys)
	add(port)
	await frames(2)
	click(Vector2(10, 10))
	check(said(port).contains("asked:InputEventMouseButton") and said(keys) == "", "_propagate_input_event stops a click", [said(port), said(keys)])
	get_viewport().push_input(e)
	check(said(keys).contains("input:InputEventKey"), "_propagate_input_event lets a key through", said(keys))
	port.free()


func shapes() -> void:
	var shape: TendonShape = add(TendonShape.new())
	check(shape.get_aabb() == AABB(Vector3(1, 2, 3), Vector3(4, 5, 6)), "_get_aabb", shape.get_aabb())
	shape.free()
	var sheet := TendonSheet.new()
	var made := sheet.get_mesh_arrays()
	check(made.size() == Mesh.ARRAY_MAX and made[Mesh.ARRAY_VERTEX] == PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 0, 2)]), "_create_mesh_array", made)
	check(sheet.get_aabb().size == Vector3(1, 0, 2), "Godot uses the mesh Blood made", sheet.get_aabb())

	var skeleton := Skeleton3D.new()
	skeleton.add_bone("root")
	var simulator := PhysicalBoneSimulator3D.new()
	var limb := TendonLimb.new()
	limb.bone_name = "root"
	var box := CollisionShape3D.new()
	box.shape = BoxShape3D.new()
	limb.add_child(box)
	simulator.add_child(limb)
	skeleton.add_child(simulator)
	add(skeleton)
	simulator.physical_bones_start_simulation()
	await frames(5)
	check(said(limb) == "forces:true ", "_integrate_forces of a bone", said(limb))
	skeleton.free()


func resources() -> void:
	var card := TendonCard.new()
	card.reset_state()
	check(said(card) == "reset ", "_reset_state", said(card))
	card.remove_meta("log")
	card.resource_local_to_scene = true
	var holder := Node.new()
	holder.set_meta("card", card)
	var scene := PackedScene.new()
	scene.pack(holder)
	var copy := scene.instantiate()
	check(copy.get_meta("card") != card and said(copy.get_meta("card")).contains("local:true"), "_setup_local_to_scene", said(copy.get_meta("card")))
	copy.free()
	holder.free()
