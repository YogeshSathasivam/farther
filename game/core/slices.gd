class_name Slices
extends RefCounted
## Spreads work that has to be done on the main thread over as many frames as it needs.

const BUDGET := 9.0 # ms of each frame


## Calls each step in turn, going on to the next frame whenever this one has had enough.
## Stops early if the node it works for has gone. Longer steps are noted for --warm-log.
static func run(node: Node, steps: Array[Callable], budget: float = BUDGET) -> void:
	var tree := node.get_tree()
	var log_it := Args.has("warm-log")
	var from := Time.get_ticks_usec()
	for step in steps:
		var began := Time.get_ticks_usec()
		step.call()
		var now := Time.get_ticks_usec()
		if FrameProbe.on:
			FrameProbe.note("slice " + step.get_method(), began)
		if log_it and now - began > 6000:
			print("slice %s %s: %.1f ms" % [step.get_method(), step.get_bound_arguments(), (now - began) / 1000.0])
		if now - from > budget * 1000.0:
			await tree.process_frame
			if not is_instance_valid(node) or not node.is_inside_tree():
				return
			from = Time.get_ticks_usec()


## Lets a drive or a world that stood still go again, one part a frame, the world before what drives in it:
## all of them doing their first round in the same frame would hold the picture up.
static func wake(node: Node, mode: Node.ProcessMode) -> void:
	var tree := node.get_tree()
	var log_it := Args.has("warm-log")
	var parts: Array[Node] = []
	var after: Array[Node] = []
	for c in node.get_children():
		if c is World:
			parts.append_array(c.get_children())
		elif c is CanvasLayer:
			after.append_array(c.get_children())
		else:
			after.append(c)
	parts.append_array(after)
	parts = parts.filter(func(p: Node) -> bool: return p.get_script() != null and p.process_mode != Node.PROCESS_MODE_ALWAYS and p.process_mode != Node.PROCESS_MODE_DISABLED)
	var modes: Array[int] = []
	for p in parts:
		modes.append(p.process_mode)
		p.process_mode = Node.PROCESS_MODE_DISABLED
	await tree.process_frame # what was built last has had its share of this one
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	node.process_mode = mode
	await tree.process_frame
	for i in parts.size():
		if not is_instance_valid(node) or not node.is_inside_tree():
			return
		if not is_instance_valid(parts[i]):
			continue
		var from := Time.get_ticks_usec()
		parts[i].process_mode = modes[i] as Node.ProcessMode
		FrameProbe.waking = parts[i].name
		await tree.process_frame
		if log_it and Time.get_ticks_usec() - from > 20000 and is_instance_valid(parts[i]):
			print("woke %s: %.1f ms" % [parts[i].name, (Time.get_ticks_usec() - from) / 1000.0])
	FrameProbe.waking = ""


## Runs work on a thread and gives its answer when it is done, without waiting for it in the frame.
static func on_thread(tree: SceneTree, work: Callable) -> Variant:
	var box := []
	var id := WorkerThreadPool.add_task(func() -> void: box.append(work.call()))
	while not WorkerThreadPool.is_task_completed(id):
		await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(id)
	return box[0] if not box.is_empty() else null


## Takes a drive or a world away a little at a time: letting go of a whole country at once
## would hold the picture still.
static func clear(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var tree := node.get_tree()
	node.process_mode = Node.PROCESS_MODE_DISABLED
	if node is Node3D:
		(node as Node3D).visible = false
	var world: World = node if node is World else (node.get("world") as World)
	var pieces: Array[Node] = []
	if world != null:
		world.jobs.cancel()
		while not world.jobs.quiet():
			await tree.process_frame
			if not is_instance_valid(world):
				return
		_gather(world, pieces)
	var from := Time.get_ticks_usec()
	for piece in pieces:
		if is_instance_valid(piece):
			piece.free()
		if Time.get_ticks_usec() - from > 5000:
			await tree.process_frame
			from = Time.get_ticks_usec()
	if is_instance_valid(node):
		node.queue_free()
		await tree.process_frame


## The plain pieces of the scene, those without a script of their own.
static func _gather(node: Node, into: Array[Node]) -> void:
	for c in node.get_children():
		if c.get_script() == null and c.get_child_count() <= 24 and node.get_child_count() > 4 and node.get_script() != null and not node is Vehicle and not node is World:
			into.append(c)
		elif not c is Vehicle:
			_gather(c, into)
