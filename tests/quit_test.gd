extends Node
## Leaves in the middle of loading a drive, with sounds still being made. The game must close
## by itself; if it hangs, the time limit given to tools/godot_run.sh reports it.
## Only a machine with few cores queues enough work to hang. To see that on a bigger one, put this in
## override.cfg while testing: [threading] worker_pool/max_threads=4 worker_pool/low_priority_thread_ratio=0.3


func _ready() -> void:
	SoundBank.find("ambience") # the slowest one
	SoundBank.prepare()
	var session := DriveSession.new()
	add_child(session)
	session.start({"scene": "world", "vehicle": "hatchback"})
	for i in 3:
		await get_tree().process_frame
	print("leaving with %d pieces of the world to go" % session.world.jobs.pending_count())
	print("PASSED")
	get_tree().quit()
