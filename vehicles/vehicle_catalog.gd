extends RefCounted

static var models: Dictionary
static var variants: Dictionary

static func read_tables() -> void:
	if models.is_empty():
		models = JSON.parse_string(FileAccess.get_file_as_string("res://vehicles/data/models.json"))
		variants = JSON.parse_string(FileAccess.get_file_as_string("res://vehicles/data/variants.json"))

static func resolve(id: String) -> Dictionary:
	read_tables()
	var preset: Dictionary = variants.get(id.to_lower(), {})
	if preset.is_empty():
		for name in models:
			if str(name).nocasecmp_to(id) == 0:
				preset = {"model": name, "skin": 1}
				break
	if preset.is_empty():
		push_warning("Unknown vehicle '%s', using Bullet350." % id)
		preset = variants.bullet350
	var result: Dictionary = models[preset.model].duplicate(true)
	result.merge(preset.get("settings", {}), true)
	result.merge(preset, true)
	return result

