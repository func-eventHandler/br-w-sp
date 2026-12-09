extends RefCounted
const Recipe:=preload("res://worlds/tile_edit/recipe.gd")
const DIRECTORY:="user://custom_tiles"
var items:Dictionary={}

func refresh() -> void:
	items.clear()
	DirAccess.make_dir_recursive_absolute(DIRECTORY)
	for file in DirAccess.get_files_at(DIRECTORY):
		if not file.ends_with(".json"): continue
		var data=JSON.parse_string(FileAccess.get_file_as_string(DIRECTORY+"/"+file))
		if data is Dictionary and data.get("version")==1 and data.get("name") is String and Recipe.CATALOG.data.tiles.has(data.get("base","")) and Recipe.valid(data.get("edits"),data.base):
			items[data.name]=data

func store_tile(label: String,tile: String,edits: Dictionary, decorative:=false, guide:="") -> String:
	label=label.strip_edges()
	if label.is_empty() or label.length()>64: return "Use a name between 1 and 64 characters."
	if not Recipe.valid(edits,tile): return "The tile contains unsupported edits."
	var entry:={"version":1,"name":label,"base":tile,"edits":edits.duplicate(true),"decorative":decorative,"guide":guide}
	var path:=DIRECTORY+"/"+label.sha256_text()+".json"
	DirAccess.make_dir_recursive_absolute(DIRECTORY)
	var file:=FileAccess.open(path+".tmp",FileAccess.WRITE)
	if not file: return error_string(FileAccess.get_open_error())
	file.store_string(JSON.stringify(entry,"",true,true))
	file.flush()
	var error:=file.get_error()
	file.close()
	if error==OK: error=DirAccess.rename_absolute(path+".tmp",path)
	if error!=OK: return error_string(error)
	items[label]=entry
	return ""
