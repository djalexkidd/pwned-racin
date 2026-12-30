extends SceneTree
## Lets the autopilot drive a whole race and prints what happened.
## Run: godot --headless --fixed-fps 60 --path . --script tests/race_test.gd -- --no-wheel [--no-traffic] [--speed | --stunt | --littleramp | --steppingstones | --autocross | --superstunt] [--reverse]
## --speed and --stunt run that route of the Hard Drivin' circuit.

const MAX_SECONDS := 600.0

var main: Main
var elapsed := 0.0
var last_lap := 1
var last_gate := 0
var crashes := 0
var started := false
var top := 0.0
var stunt := false


func _initialize() -> void:
	seed(4)
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	var arguments := OS.get_cmdline_user_args()
	stunt = arguments.has("--stunt")
	main.settings.circuit = Circuits.HARD_DRIVIN if stunt or arguments.has("--speed") else Circuits.PWNED
	if arguments.has("--littleramp"):
		main.settings.circuit = Circuits.LITTLE_RAMP
	if arguments.has("--steppingstones"):
		main.settings.circuit = Circuits.STEPPING_STONES
	if arguments.has("--autocross"):
		main.settings.circuit = Circuits.AUTOCROSS
	if arguments.has("--superstunt"):
		main.settings.circuit = Circuits.SUPER_STUNT
	if OS.get_cmdline_user_args().has("--reverse"):
		main.settings.circuit = Circuits.turned(main.settings.circuit)
	root.add_child(main)
	main.autopilot_race = true


func _process(delta: float) -> bool:
	elapsed += delta
	if not started:
		var t := main.track
		t.use_route(int(stunt))
		print("length %.0f jump %.0f-%.0f bank %.0f-%.0f bridge %.0f-%.0f loop %.0f-%.0f cp %s" % [t.length,
				t.jump_start, t.jump_end, t.bank_start, t.bank_end, t.bridge_start, t.bridge_end, t.loop_start, t.loop_end, t.checkpoints])
		started = true
		main.start_race()
		main.autopilot.skill = 0.85
		if OS.get_cmdline_user_args().has("--no-traffic"):
			for vehicle in main.traffic.vehicles:
				vehicle.queue_free()
			main.traffic.vehicles.clear()
		return false
	top = maxf(top, main.car.speed)
	if main.next_checkpoint != last_gate or main.lap != last_lap:
		print("t=%.1f lap %d gate %d left %.1f score %d lap_time %.1f" % [main.race_time, main.lap, main.next_checkpoint, main.time_left, main.score, main.lap_time])
		last_gate = main.next_checkpoint
		last_lap = main.lap
	if main.crash_count != crashes:
		crashes = main.crash_count
		print("CRASH %s at s=%.0f speed=%.1f t=%.1f" % [main.crash_reason, main.progress, main.car.speed, main.race_time])
	if main.state in [Main.State.GAME_OVER, Main.State.FINISHED] or elapsed > MAX_SECONDS:
		print("END %s race=%.1f left=%.1f crashes=%d top=%.0f km/h s=%.0f" % [Main.State.keys()[main.state], main.race_time, main.time_left, crashes, top * 3.6, main.progress])
		quit(0 if main.state == Main.State.FINISHED else 1)
	return false
