extends RefCounted

## Strong references keep the imported models and materials hot for later spawns.
static var cache: Dictionary = {}
static var ready := false

static func warm(owner: Node, label: Label) -> void:
	if ready: return
	var paths: Array[String] = []
	for folder in ["res://vehicles/models/", "res://vehicles/textures/", "res://race/models/"]:
		for file in ResourceLoader.list_directory(folder):
			if file.get_extension().to_lower() in ["fbx","png","jpg","obj","tres"]:
				paths.append(folder+file)
	await owner.get_tree().process_frame
	var slice_start := Time.get_ticks_usec()
	for i in paths.size():
		var path := paths[i]
		if not cache.has(path):
			var asset: Resource
			# The itch build runs its entire engine on one browser thread.
			if OS.has_feature("web"):
				asset = ResourceLoader.load(path)
			elif ResourceLoader.load_threaded_request(path)==OK:
				while ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
					await owner.get_tree().process_frame
				asset = ResourceLoader.load_threaded_get(path)
			if asset: cache[path]=asset
			else: push_warning("Could not preload "+path)
		if Time.get_ticks_usec()-slice_start>=6000:
			label.text="Loading vehicles and weapons… %d%%" % (100*(i+1)/paths.size())
			await owner.get_tree().process_frame
			slice_start=Time.get_ticks_usec()
	ready=cache.size()==paths.size()
	print("Vehicle and weapon cache: %d/%d resources" % [cache.size(),paths.size()])
