extends Node2D
## Shows what the plugin did while importing and exporting.


func _ready() -> void:
	var note := load("res://hello.note")
	print("note: %s, scene: %s, added: %s, plugin classes: %s" % [note.text if note else "none", name, FileAccess.get_file_as_string("res://added.txt"), ClassDB.class_exists("TendonPlugin")])
	get_tree().quit()
