class_name Settings
extends RefCounted
## Player options and records, saved between sessions.

const PATH := "user://settings.cfg"
const WHEEL_ROTATIONS: Array[int] = [270, 360, 450, 540, 720, 900]
## Pictures per second of each choice, 0 for no limit. The old machines have no documented figure:
## these are estimates, the Mega Drive being much slower than the arcade cabinet.
const FRAME_RATES: Array[int] = [0, 15, 6]
## Lowest and highest stick_sensitivity.
const STICK_RANGE := Vector2(0.5, 2.0)
const TILT_RANGES: Array[int] = [15, 20, 25, 30, 35, 40, 45, 50, 60]
const FRAME_RATE_NAMES: Array[String] = ["MODERN", "ARCADE 1989", "MEGA DRIVE"]

var automatic := true
## Circuit chosen for the last race, one of Circuits.all().
var circuit := Circuits.PWNED
var metric := true
## Force feedback strength, 0 to 1.
var force_feedback := 0.7
## Degrees of wheel rotation, lock to lock, that give full steering.
var wheel_rotation := 360
## How fast the gamepad stick steers around its centre: 1 is the usual curve, 2 a straight line.
var stick_sensitivity := 1.0
## Strength of the gamepad motors, 0 to 1.
var pad_vibration := 1.0
## Phones only: steering by tilting instead of sliding a finger, degrees of tilt that give full steering,
## and strength of the motor of the phone, 0 to 1.
var tilt_steering := false
var tilt_range := 35
var phone_vibration := 0.7
var volume := 0.8
## Share of the engine and of the wind in it, 0 to 1.
var engine_volume := 1.0
var wind_volume := 0.0
## Level of the rivals in a race, 1 to Rivals.LEVELS.
var bot_difficulty := Rivals.NORMAL
## How many they are, 1 to Rivals.COUNT.
var bot_count := Rivals.COUNT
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
var net_difficulty := Rivals.NORMAL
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


func _init() -> void:
	for id in Circuits.IDS: # The same times to beat in the reverse direction.
		best_laps[Circuits.turned(id)] = best_laps[id]
		best_races[Circuits.turned(id)] = 0.0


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
	stick_sensitivity = clampf(file.get_value("options", "stick_sensitivity", stick_sensitivity), STICK_RANGE.x, STICK_RANGE.y)
	pad_vibration = clampf(file.get_value("options", "pad_vibration", pad_vibration), 0.0, 1.0)
	tilt_steering = file.get_value("options", "tilt_steering", tilt_steering)
	tilt_range = clampi(file.get_value("options", "tilt_range", tilt_range), TILT_RANGES[0], TILT_RANGES[-1])
	phone_vibration = clampf(file.get_value("options", "phone_vibration", phone_vibration), 0.0, 1.0)
	volume = clampf(file.get_value("options", "volume", volume), 0.0, 1.0)
	engine_volume = clampf(file.get_value("options", "engine_volume", engine_volume), 0.0, 1.0)
	wind_volume = clampf(file.get_value("options", "wind_volume", wind_volume), 0.0, 1.0)
	bot_difficulty = clampi(file.get_value("options", "bot_difficulty", bot_difficulty), 1, Rivals.LEVELS)
	bot_count = clampi(file.get_value("options", "bot_count", bot_count), 1, Rivals.COUNT)
	chase_camera = file.get_value("options", "chase_camera", chase_camera)
	frame_rate = clampi(file.get_value("options", "frame_rate", frame_rate), 0, FRAME_RATES.size() - 1)
	player_name = Network.clean_name(str(file.get_value("network", "player_name", player_name)))
	car_color = clampi(file.get_value("network", "car_color", car_color), 0, VehicleModels.CAR_COLORS.size() - 1)
	net_race = file.get_value("network", "net_race", net_race)
	net_minutes = clampi(file.get_value("network", "net_minutes", net_minutes), 1, 60)
	net_bots = clampi(file.get_value("network", "net_bots", net_bots), 0, Network.MAX_CARS - 2)
	net_difficulty = clampi(file.get_value("network", "net_difficulty", net_difficulty), 1, Rivals.LEVELS)
	net_address = str(file.get_value("network", "net_address", net_address))
	circuit = str(file.get_value("options", "circuit", circuit))
	if not Circuits.exists(circuit):
		circuit = Circuits.PWNED
	for id in Circuits.all():
		best_laps[id] = float(file.get_value("records", _record_key(id, "best_lap"), best_laps[id]))
		best_races[id] = float(file.get_value("records", _record_key(id, "best_race"), best_races[id]))


func save_to_disk() -> void:
	if not persistent:
		return
	var file := ConfigFile.new()
	for key: String in ["automatic", "metric", "force_feedback", "wheel_rotation", "stick_sensitivity", "pad_vibration",
			"tilt_steering", "tilt_range", "phone_vibration", "volume", "engine_volume", "wind_volume", "bot_difficulty", "bot_count", "chase_camera", "frame_rate", "circuit"]:
		file.set_value("options", key, get(key))
	for key: String in ["player_name", "car_color", "net_race", "net_minutes", "net_bots", "net_difficulty", "net_address"]:
		file.set_value("network", key, get(key))
	for id in Circuits.all():
		file.set_value("records", _record_key(id, "best_lap"), best_laps[id])
		file.set_value("records", _record_key(id, "best_race"), best_races[id])
	file.save(PATH)


## The original circuit keeps the names used when it was the only one.
static func _record_key(id: String, record: String) -> String:
	return record if id == Circuits.PWNED else "%s_%s" % [id, record]
