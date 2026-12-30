class_name Settings
extends RefCounted
## Player options and records, saved between sessions.

const PATH := "user://settings.cfg"
const WHEEL_ROTATIONS: Array[int] = [270, 360, 450, 540, 720, 900]
## Pictures per second of each choice, 0 for no limit. The old machines have no documented figure:
## these are estimates, the Mega Drive being much slower than the arcade cabinet.
const FRAME_RATES: Array[int] = [0, 15, 6]
const FRAME_RATE_NAMES: Array[String] = ["MODERN", "ARCADE 1989", "MEGA DRIVE"]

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
## Index in FRAME_RATES.
var frame_rate := 0
## Shown to the others in network games.
var player_name := Network.DEFAULT_NAME
## Index in VehicleModels.CAR_COLORS.
var car_color := 0
## Last choices for the network games.
var net_race := false
var net_minutes := 5
var net_bots := 3
var net_address := ""
## Records of each circuit. A best race of 0 means none yet.
var best_laps := {
	Circuits.PWNED: 90.0, Circuits.HARD_DRIVIN: 110.0, Circuits.AUTOCROSS: 45.0, Circuits.SUPER_STUNT: 175.0,
	Circuits.LITTLE_RAMP: 95.0, Circuits.STEPPING_STONES: 105.0,
}
var best_races := {
	Circuits.PWNED: 0.0, Circuits.HARD_DRIVIN: 0.0, Circuits.AUTOCROSS: 0.0, Circuits.SUPER_STUNT: 0.0,
	Circuits.LITTLE_RAMP: 0.0, Circuits.STEPPING_STONES: 0.0,
}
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
	frame_rate = clampi(file.get_value("options", "frame_rate", frame_rate), 0, FRAME_RATES.size() - 1)
	player_name = Network.clean_name(str(file.get_value("network", "player_name", player_name)))
	car_color = clampi(file.get_value("network", "car_color", car_color), 0, VehicleModels.CAR_COLORS.size() - 1)
	net_race = file.get_value("network", "net_race", net_race)
	net_minutes = clampi(file.get_value("network", "net_minutes", net_minutes), 1, 60)
	net_bots = clampi(file.get_value("network", "net_bots", net_bots), 0, Network.MAX_CARS - 2)
	net_address = str(file.get_value("network", "net_address", net_address))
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
	for key: String in ["automatic", "metric", "force_feedback", "wheel_rotation", "volume", "chase_camera", "frame_rate", "circuit"]:
		file.set_value("options", key, get(key))
	for key: String in ["player_name", "car_color", "net_race", "net_minutes", "net_bots", "net_address"]:
		file.set_value("network", key, get(key))
	for id in Circuits.IDS:
		file.set_value("records", _record_key(id, "best_lap"), best_laps[id])
		file.set_value("records", _record_key(id, "best_race"), best_races[id])
	file.save(PATH)


## The original circuit keeps the names used when it was the only one.
static func _record_key(id: String, record: String) -> String:
	return record if id == Circuits.PWNED else "%s_%s" % [id, record]
