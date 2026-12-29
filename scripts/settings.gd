class_name Settings
extends RefCounted
## Player options and records, saved between sessions.

const PATH := "user://settings.cfg"
const WHEEL_ROTATIONS: Array[int] = [270, 360, 450, 540, 720, 900]

var automatic := true
## Circuit chosen for the last race, one of Circuits.IDS.
var circuit := Circuits.PWNED
var metric := false
## Force feedback strength, 0 to 1.
var force_feedback := 0.7
## Degrees of wheel rotation, lock to lock, that give full steering.
var wheel_rotation := 360
var volume := 0.8
var chase_camera := false
## Records of each circuit. A best race of 0 means none yet.
var best_laps := { Circuits.PWNED: 90.0, Circuits.HARD_DRIVIN: 110.0 }
var best_races := { Circuits.PWNED: 0.0, Circuits.HARD_DRIVIN: 0.0 }
var persistent := true


func load_from_disk() -> void:
	if not persistent:
		return
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return
	automatic = file.get_value("options", "automatic", automatic)
	metric = file.get_value("options", "metric", metric)
	force_feedback = clampf(file.get_value("options", "force_feedback", force_feedback), 0.0, 1.0)
	wheel_rotation = clampi(file.get_value("options", "wheel_rotation", wheel_rotation), 180, 900)
	volume = clampf(file.get_value("options", "volume", volume), 0.0, 1.0)
	chase_camera = file.get_value("options", "chase_camera", chase_camera)
	circuit = str(file.get_value("options", "circuit", circuit))
	if circuit not in Circuits.IDS:
		circuit = Circuits.PWNED
	for id in Circuits.IDS:
		best_laps[id] = float(file.get_value("records", _record_key(id, "best_lap"), best_laps[id]))
		best_races[id] = float(file.get_value("records", _record_key(id, "best_race"), best_races[id]))


func save_to_disk() -> void:
	if not persistent:
		return
	var file := ConfigFile.new()
	for key: String in ["automatic", "metric", "force_feedback", "wheel_rotation", "volume", "chase_camera", "circuit"]:
		file.set_value("options", key, get(key))
	for id in Circuits.IDS:
		file.set_value("records", _record_key(id, "best_lap"), best_laps[id])
		file.set_value("records", _record_key(id, "best_race"), best_races[id])
	file.save(PATH)


## The original circuit keeps the names used when it was the only one.
static func _record_key(id: String, record: String) -> String:
	return record if id == Circuits.PWNED else "%s_%s" % [id, record]
