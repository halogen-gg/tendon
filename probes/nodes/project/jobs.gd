extends Node
## Starts jobs from scripts and from Blood, and looks at what comes back, when and on which thread.
## With `-- --leave` it quits while jobs are running.

var checks := 0
var failures := 0
var answers := []


func check(ok: bool, what: String, got: Variant = null) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", what, "" if ok else " got: %s" % [got])


func worker() -> TendonWorker:
	var w := TendonWorker.new()
	w.answered.connect(func(job: String, value: Variant) -> void: answers.append([job, value]))
	add_child(w)
	return w


## Waits for `count` answers, at most ten seconds.
func wait(count: int) -> Array:
	var end := Time.get_ticks_msec() + 10000
	while answers.size() < count and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	var got := answers
	answers = []
	return got


func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _ready() -> void:
	var w := worker()
	if "--leave" in OS.get_cmdline_user_args():
		for i in 200:
			w.start_slow(200)
		print("left with jobs running")
		get_tree().quit()
		return

	w.start_add(20, 22)
	check(answers.is_empty(), "a job answers later, not at once")
	check(await wait(1) == [["add", 42]], "and then with its result")
	w.call("start_add", 1.0, 2)
	check(await wait(1) == [["add", 3]], "a call by name converts its arguments")
	w.start_which_thread()
	var id: int = (await wait(1))[0][1]
	check(id != 0 and id != w.thread(), "it ran on another thread", id)
	w.start_shout("hello wörld")
	check(await wait(1) == [["shout", "hellO wörld!"]], "text")
	w.start_shout("")
	check(await wait(1) == [["shout", "!"]], "empty text")
	w.start_flip(false)
	check(await wait(1) == [["flip", true]], "bool")
	var at := Transform3D(Basis.from_euler(Vector3(1, 2, 3)), Vector3(1, 2, 3))
	w.start_push(at, Vector3(1, 0, -1), 2.0)
	check(await wait(1) == [["push", Transform3D(at.basis, Vector3(3, 2, 1))]], "value types")
	w.start_sort(PackedInt64Array([5, -1, 3]), PackedStringArray(["x", ""]))
	check(await wait(1) == [["sort", PackedStringArray(["-1", "3", "5", "x", ""])]], "packed arrays")
	w.start_sort(PackedInt64Array(), PackedStringArray())
	check(await wait(1) == [["sort", PackedStringArray()]], "empty arrays")

	var far := Projection(Vector4(1, 2, 3, 4), Vector4(5, 6, 7, 8), Vector4(9, 10, 11, 12), Vector4(13, 14, 15, 16))
	w.start_study(PackedInt64Array([5, -1, 8]), PackedStringArray(["äh", "b"]), far)
	var many_results := await wait(1)
	check(many_results == [["study", [PackedInt64Array([5, -1, 8]), "äh", 3, 4.0, true, far, PackedStringArray(["äh", "b"]), PackedVector2Array([Vector2(5, 5), Vector2(-1, 4), Vector2(8, 12)])]]], "eight results of one job", many_results)
	w.start_study(PackedInt64Array(), PackedStringArray(), Projection())
	many_results = await wait(1)
	check(many_results == [["study", [PackedInt64Array(), "", 0, 0.0, false, Projection(), PackedStringArray(), PackedVector2Array()]]], "also if they are empty", many_results)
	# Each has 160 kB of results, so one that wasn't freed shows. A release build says 0.
	var big := PackedInt64Array()
	big.resize(10000)
	w.start_study(big, PackedStringArray(["x".repeat(1000)]), far)
	await wait(1)
	var memory := OS.get_static_memory_usage()
	for i in 200:
		w.start_study(big, PackedStringArray(["x".repeat(1000)]), far)
	await wait(200)
	await frames(5)
	check(OS.get_static_memory_usage() - memory < 1000000, "their memory is given back", OS.get_static_memory_usage() - memory)

	var points := PackedVector2Array()
	points.resize(100000)
	points.fill(Vector2(1, 2))
	w.start_scale(points, 2.0)
	points.fill(Vector2.ZERO)
	var scaled: PackedVector2Array = (await wait(1))[0][1]
	check(scaled.size() == 100000 and scaled[0] == Vector2(2, 4) and scaled[99999] == Vector2(2, 4), "a job keeps the values it started with")

	w.start_three()
	var three := await wait(3)
	three.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	check(three == [["add", 3], ["shout", "frOm BlOOd!"], ["sort", PackedStringArray(["1", "2", "3", "b", "a"])]], "started from Blood", three)

	var before := w.count()
	for i in 500:
		w.start_add(i, i)
	var many := await wait(500)
	var sum := 0
	for a in many:
		sum += a[1]
	check(many.size() == 500 and sum == 249500 and w.count() == before + 500, "500 at once, each answered once", many.size())

	var others: Array[TendonWorker] = []
	for i in 10:
		others.append(worker())
		others[i].start_add(i, 0)
	var each := await wait(10)
	check(each.size() == 10 and others.all(func(o: TendonWorker) -> bool: return o.count() == 1), "each node gets its own answer")
	for o in others:
		o.start_slow(20)
		o.free()
	await frames(30)
	check(answers.is_empty(), "a freed node gets none")

	var start := Time.get_ticks_msec()
	w.start_slow(300)
	var longest := 0
	var last := Time.get_ticks_msec()
	while answers.is_empty() and Time.get_ticks_msec() < start + 10000:
		await get_tree().process_frame
		longest = maxi(longest, Time.get_ticks_msec() - last)
		last = Time.get_ticks_msec()
	var took := Time.get_ticks_msec() - start
	check(answers.size() == 1 and longest * 2 < took, "frames go on while a job runs", [longest, took])
	answers = []

	print("mistakes start")
	printerr("mistakes start")
	w.start_fussy(3)
	await frames(30)
	check(answers.is_empty(), "a job that traps has no answer")
	w.start_fussy(4)
	await frames(30)
	check(answers.is_empty(), "nor does one whose answer traps")
	w.start_fussy(5)
	check(await wait(1) == [["fussy", 5]], "and jobs go on working after both")
	w.risk(3, 0)
	check(await wait(1) == [["failed", w.count()]], "a job that traps tells the node, if it asked for that")
	var before_risk := w.count()
	w.risk(4, 0)
	check(await wait(2) == [["risky", 4], ["failed", before_risk]], "and so does one whose answer traps, with that one undone")
	w.risk(3, 7)
	check(await wait(2) == [["failed", before_risk], ["risky", 7]], "it can start the next one there")
	w.risk(3, -1)
	check(await wait(1) == [["failed", before_risk + 1]], "a trap there")
	await frames(30)
	check(answers.is_empty(), "isn't told again", answers)
	var before_study := w.count()
	w.start_study(PackedInt64Array([1]), PackedStringArray(["a", "stop"]), far)
	check(await wait(1) == [["study failed", before_study]], "a job with several results that traps")
	w.start_study(PackedInt64Array([1]), PackedStringArray(["stop late"]), far)
	check((await wait(2))[1] == ["study failed", before_study], "and one whose answer traps")
	var short := worker()
	short.start_risky(5)
	# Only a release build lets a node free itself there. In the others that is the mistake it is told about.
	var last_words := await wait(1)
	check(last_words[0] == ["risky", 5] and (last_words.size() == 2) == is_instance_valid(short), "a node that goes in its answer isn't told", last_words)
	if is_instance_valid(short):
		short.free()
	short = worker()
	short.start_risky(3)
	short.free()
	await frames(30)
	check(answers.is_empty(), "then nobody is told", answers)
	w.start_risky(8)
	check(await wait(1) == [["risky", 8]], "and it goes on working")
	var counted := RefCounted.new()
	w.set_meta("counted", counted)
	var references := counted.get_reference_count()
	w.start_slow(1)
	check(await wait(1) == [["slow", 1]] and counted.get_reference_count() == references, "what gets the result lets go of the objects it used", counted.get_reference_count() - references)
	w.call("_risky_finished", 1)
	w.call("_risky_finished", -1)
	w.call("_add_finished", 999)
	w.call("_add_finished", -1)
	check(answers.is_empty(), "a script can't make up an answer")
	var thread := Thread.new()
	thread.start(func() -> void: w.start_add(1, 1))
	thread.wait_to_finish()
	await frames(10)
	check(answers.is_empty(), "another thread can't start a job")
	# Deferred, because a wrong call ends the function that makes it.
	w.call_deferred("start_sort", PackedInt64Array(), 5)
	await frames(5)
	check(answers.is_empty(), "nor can a wrong argument")
	print("done: %d checks, %d failures" % [checks, failures])
	get_tree().quit()
