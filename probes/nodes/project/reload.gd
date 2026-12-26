@tool
extends Node2D
## Open in the editor while the gate builds the library again. Writes down what is left of its nodes after
## each reload, one JSON line at a time.

const DESCRIPTOR := "res://tendon.gdextension"
const NOTES := "res://reload-notes.txt"

@onready var marker: TendonMarker = $Marker
@onready var beacon: TendonBeacon = $Beacon
var sword: TendonSword
var item: TendonItem
var built := ""
var waited := 0
var ids := []

func _ready() -> void:
	set_process(Engine.is_editor_hint())
	if not Engine.is_editor_hint():
		return
	built = FileAccess.get_file_as_string(DESCRIPTOR)
	sword = TendonSword.new()
	sword.price = 5
	sword.label = "blade"
	sword.edge = 2.5
	sword.runes = PackedStringArray(["a", "b"])
	item = sword
	ids = things().map(func(o: Object) -> int: return o.get_instance_id())

func things() -> Array:
	return [marker, beacon, $Asleep, sword]

func _process(_delta: float) -> void:
	waited += 1
	if waited < 10:
		return
	if waited == 10:
		write()
		# So that a reload finds a job at work.
		marker.start_area(marker.radius)
	var now := FileAccess.get_file_as_string(DESCRIPTOR)
	if FileAccess.file_exists("res://reload-stop.txt"):
		set_process(false)
		get_tree().quit()
	elif now != built and now != "":
		built = now
		waited = -1000
		var extensions := Engine.get_singleton("GDExtensionManager")
		extensions.connect("extensions_reloaded", reloaded, CONNECT_ONE_SHOT)
		# The editor looks for new builds when its window gets the focus.
		get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)

func reloaded() -> void:
	waited = 0
	write_line({"seen_at_once": marker.seen(), "near_at_once": marker.count_near()})

func write() -> void:
	# A property the build may not have is read by name.
	var names := marker.get_property_list().map(func(p: Dictionary) -> String: return p.name)
	write_line({
		"version": [marker.version(), beacon.version(), marker.call("version")],
		"marker": [marker.radius, marker.note, marker.links], "beacon": [beacon.radius, beacon.note, beacon.links],
		"asleep": $Asleep.radius, "sword": [sword.price, sword.label, sword.edge, sword.runes, item.worth()],
		"glow": marker.get("glow") if "glow" in names else null, "running": marker.seen() > 0, "near": [marker.count_near(), beacon.count_near()],
		"same": ids == things().map(func(o: Object) -> int: return o.get_instance_id()),
		"classes": things().map(func(o: Object) -> String: return o.get_class()),
		"new": made(),
	})

func made() -> Array:
	var fresh := TendonBeacon.new()
	var out := [fresh.radius, fresh.version(), fresh is TendonMarker]
	fresh.free()
	return out

func write_line(what: Dictionary) -> void:
	var file := FileAccess.open(NOTES, FileAccess.READ_WRITE if FileAccess.file_exists(NOTES) else FileAccess.WRITE)
	file.seek_end()
	file.store_line(JSON.stringify(what))
	file.close()
