extends Resource

## Build defaults mirror Globals.txt, MenuEvents.txt and the released Settings.ini.
@export_category("New campaign")
@export var starting_money := 50000
@export var starting_car := "Bullet350"
@export var starting_cars := PackedStringArray(["Bullet350","PhaserGti"])
@export_enum("City","Desert","Snow","Jungle","Industrial") var starting_region := "City"
@export var starting_marker := "CityFromDesert_Marker"
@export_category("World presentation")
@export_enum("Day","Night") var time_of_day := "Day"

