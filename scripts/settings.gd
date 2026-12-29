class_name Settings
extends RefCounted
## Player options and records, saved between sessions.

const PATH := "user://settings.cfg"
const WHEEL_ROTATIONS: Array[int] = [270, 360, 450, 540, 720, 900]

var automatic := true
var metric := false
## Force feedback strength, 0 to 1.
var force_feedback := 0.7
## Degrees of wheel rotation, lock to lock, that give full steering.
var wheel_rotation := 360
var volume := 0.8
var chase_camera := false
var best_lap := 90.0
var best_race := 0.0
var persistent := true


func load_from_disk() -> void:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return
	automatic = file.get_value("options", "automatic", automatic)
	metric = file.get_value("options", "metric", metric)
	force_feedback = clampf(file.get_value("options", "force_feedback", force_feedback), 0.0, 1.0)
	wheel_rotation = clampi(file.get_value("options", "wheel_rotation", wheel_rotation), 180, 900)
	volume = clampf(file.get_value("options", "volume", volume), 0.0, 1.0)
	chase_camera = file.get_value("options", "chase_camera", chase_camera)
	best_lap = file.get_value("records", "best_lap", best_lap)
	best_race = file.get_value("records", "best_race", best_race)


func save_to_disk() -> void:
	if not persistent:
		return
	var file := ConfigFile.new()
	for key: String in ["automatic", "metric", "force_feedback", "wheel_rotation", "volume", "chase_camera"]:
		file.set_value("options", key, get(key))
	file.set_value("records", "best_lap", best_lap)
	file.set_value("records", "best_race", best_race)
	file.save(PATH)
