extends SceneTree
## Drives the autopilot around and saves screenshots of the landmarks, then
## crashes on purpose to capture the instant replay.
## Run: godot --fixed-fps 60 --path . --script tests/screenshots.gd -- --no-wheel --out=/some/dir [--crash | --harddrivin | --littleramp | --steppingstones | --autocross | --superstunt | --race] [--reverse]

var main: Main
var out := "user://"


func _initialize() -> void:
	seed(4)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			out = argument.trim_prefix("--out=")
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	var arcade := OS.get_cmdline_user_args().has("--harddrivin")
	main.settings.circuit = Circuits.HARD_DRIVIN if arcade else Circuits.PWNED
	if OS.get_cmdline_user_args().has("--littleramp"):
		main.settings.circuit = Circuits.LITTLE_RAMP
	if OS.get_cmdline_user_args().has("--steppingstones"):
		main.settings.circuit = Circuits.STEPPING_STONES
	if OS.get_cmdline_user_args().has("--autocross"):
		main.settings.circuit = Circuits.AUTOCROSS
	if OS.get_cmdline_user_args().has("--superstunt"):
		main.settings.circuit = Circuits.SUPER_STUNT
	if OS.get_cmdline_user_args().has("--reverse"):
		main.settings.circuit = Circuits.turned(main.settings.circuit)
	root.add_child(main)
	_run()


func _run() -> void:
	await _wait(2.0)
	_shot("title")
	if OS.get_cmdline_user_args().has("--race"):
		_race()
	elif OS.get_cmdline_user_args().has("--crash"):
		_crash()
	elif Circuits.base(main.track.id) == Circuits.HARD_DRIVIN:
		_hard_drivin()
	elif Circuits.base(main.track.id) == Circuits.LITTLE_RAMP:
		_little_ramp()
	elif Circuits.base(main.track.id) == Circuits.STEPPING_STONES:
		_stepping_stones()
	elif Circuits.base(main.track.id) == Circuits.AUTOCROSS:
		_autocross()
	elif Circuits.base(main.track.id) == Circuits.SUPER_STUNT:
		_super_stunt()
	else:
		_tour()


func _tour() -> void:
	main.autopilot_race = true
	main.settings.chase_camera = false
	main.start_race()
	main.autopilot.skill = 0.85
	await _wait(1.5)
	_shot("countdown")
	var t := main.track
	var stops := [
		[40.0, "driver_start", false], [110.0, "chase_station", true], [t.jump_start - 35.0, "driver_jump", false],
		[t.jump_start + 20.0, "chase_jump", true], [t.bank_start + 100.0, "driver_bank", false],
		[t.bank_start + 170.0, "chase_bank", true], [t.bridge_start + 60.0, "chase_bridge", true],
		[t.loop_start - 70.0, "driver_loop", false], [t.loop_start + 25.0, "chase_loop", true],
		[t.loop_start + 45.0, "driver_loop_top", false], [t.loop_end + 20.0, "chase_after_loop", true],
	]
	for stop: Array in stops:
		main.time_left = 60.0
		main.settings.chase_camera = stop[2]
		if main.progress > stop[0]:
			continue
		while main.progress < stop[0]:
			main.time_left = 60.0
			await process_frame
		await _wait(0.05)
		_shot(stop[1])
	print("tour done")
	quit()


## Places the car before each landmark instead of driving two whole laps.
func _hard_drivin() -> void:
	main.choose_transmission()
	await _wait(0.5)
	_shot("transmission")
	main.show_hall()
	await _wait(0.3)
	_shot("hall")
	main.autopilot_race = true
	main.start_race()
	await _wait(1.5)
	_shot("countdown")
	var t := main.track as HardDrivinTrack
	var speed := HardDrivinTrack.Route.SPEED
	var stunt := HardDrivinTrack.Route.STUNT
	var stops := [
		[speed, t.fork - 80.0, "driver_fork", false], [speed, t.fork + 45.0, "chase_fork_speed", true],
		[speed, 1810.0, "driver_underpass", false], [speed, 1850.0, "chase_underpass", true],
		[speed, 2100.0, "driver_overpass", false], [speed, 2175.0, "chase_overpass", true],
		[speed, t.length - 90.0, "driver_finish", false],
		[stunt, 0.0, "chase_dropoff", true], [stunt, 1.0, "driver_bridge", false], [stunt, 2.0, "chase_bridge", true],
		[stunt, 3.0, "driver_loop", false], [stunt, 4.0, "chase_loop", true], [stunt, 5.0, "driver_jump", false],
		[stunt, 6.0, "driver_crossing", false], [stunt, 7.0, "chase_bank", true], [stunt, 8.0, "chase_crossing", true],
	]
	t.use_route(stunt)
	var places := [t.dropoff_start - 3.0, t.bridge_start - 50.0, t.bridge_center - 14.0, t.loop_start - 60.0,
			t.loop_start + 30.0, t.jump_start - 50.0, 1840.0, t.bank_start + 110.0, 2670.0]
	for stop: Array in stops:
		t.use_route(stop[0])
		var s: float = places[int(stop[1])] if stop[0] == stunt else stop[1]
		main.settings.chase_camera = stop[3]
		main._set_state(Main.State.RACING)
		main.car.engine_on = true
		main.hud.title = "" # Of the countdown, cut short.
		main._place_car(s - 14.0)
		main.progress = s - 14.0
		main.next_checkpoint = 1
		main.time_left = 60.0
		main.car.linear_velocity = -main.car.global_basis.z * 21.0
		await _wait(0.65)
		_shot(stop[2])
	print("tour done")
	quit()


## As above, then a crash on the far side of the ramp.
func _little_ramp() -> void:
	main.choose_transmission()
	await _wait(0.5)
	_shot("transmission")
	main.autopilot_race = true
	main.start_race()
	await _wait(1.5)
	_shot("countdown")
	var t := main.track as LittleRampTrack
	await _visit([
		[600.0, "driver_bank", false], [760.0, "chase_bank", true], [t.ramp.x - 212.0, "driver_ramp", false],
		[t.ramp.x + 25.0, "chase_flight", true], [t.ramp.x + 45.0, "driver_flight", false],
		[t.step.x - 80.0, "driver_step", false], [t.step.x + 15.0, "chase_step", true],
		[t.step.y + 250.0, "driver_hill", false], [3080.0, "chase_descent", true],
	])
	main._set_state(Main.State.RACING)
	main._place_car(t.ramp.x - 60.0)
	main.progress = t.ramp.x - 60.0
	main.autopilot_race = false
	main.car.driver_override = { steer = 0.0, throttle = 0.6, brake = 0.0 }
	main.car.linear_velocity = -main.car.global_basis.z * 30.0
	while main.state != Main.State.REPLAY:
		await process_frame
	await _wait(1.0)
	_shot("replay")
	await main.replay.impact
	await _wait(0.6)
	_shot("replay_fire")
	print("tour done")
	quit()


func _stepping_stones() -> void:
	main.choose_transmission()
	await _wait(0.5)
	_shot("transmission")
	main.autopilot_race = true
	main.start_race()
	await _wait(1.5)
	_shot("countdown")
	var t := main.track as SteppingStonesTrack
	await _visit([
		[t.gaps[0].x - 40.0, "driver_hop", false], [t.gaps[1].x - 260.0, "driver_climb", false],
		[t.gaps[1].x + 5.0, "chase_summit", true], [t.gaps[2].x - 130.0, "driver_stones", false],
		[t.gaps[3].x + 20.0, "chase_stones", true], [t._at_piece(25), "chase_bank", true],
		[t._at_piece(29), "driver_hill", false], [t._at_piece(32), "driver_top", false],
	])
	print("tour done")
	quit()


func _autocross() -> void:
	main.choose_transmission()
	await _wait(0.5)
	_shot("transmission")
	main.autopilot_race = true
	main.start_race()
	await _wait(1.5)
	_shot("countdown")
	await _visit([
		[220.0, "driver_turn", false], [330.0, "chase_turn", true], [500.0, "driver_chicane", false],
		[main.track.checkpoints[0] - 30.0, "driver_checkpoint", false], [720.0, "chase_last", true],
	])
	print("tour done")
	quit()


func _super_stunt() -> void:
	main.choose_transmission()
	await _wait(0.5)
	_shot("transmission")
	main.autopilot_race = true
	main.start_race()
	await _wait(1.5)
	_shot("countdown")
	var t := main.track as SuperStuntTrack
	await _visit([
		[530.0, "chase_bank", true], [850.0, "driver_mountain", false], [t.checkpoints[0] - 40.0, "driver_top", false],
		[1450.0, "chase_descent", true], [t.gap.x - 60.0, "driver_jump", false], [t.gap.x + 12.0, "chase_jump", true],
		[t.gap.y + 380.0, "chase_wall", true], [t.loop_start - 60.0, "driver_loop", false],
		[t.loop_start + 40.0, "chase_loop", true], [t.split.x + 10.0, "driver_split", false],
		[t.corkscrew.x - 60.0, "driver_corkscrew", false], [t.corkscrew.x + 70.0, "chase_corkscrew", true],
		[t.corkscrew.x + 120.0, "driver_corkscrew_top", false], [t.launch.x - 70.0, "driver_launch", false],
		[t.launch_top + 20.0, "driver_launch_top", false], [t.tube.x - 45.0, "driver_tunnel", false],
		[t.wreck - 30.0, "driver_wreck", false], [t.tube.y + 60.0, "chase_exit", true],
	])
	print("tour done")
	quit()


## Pictures taken along the way, as [distance, name, seen from behind].
func _visit(stops: Array) -> void:
	var t := main.track
	for stop: Array in stops:
		main.settings.chase_camera = stop[2]
		main._set_state(Main.State.RACING)
		main.car.engine_on = true
		main.hud.title = "" # Of the countdown, cut short.
		var from: float = stop[0] - 60.0
		main._place_car(from)
		main.progress = from
		main.time_left = 60.0
		main.car.linear_velocity = -main.car.global_basis.z * minf(t.pace_at(from, 45.0), t.corner_speed(t.wrap_distance(from + 30.0), 0.85))
		while main.progress < stop[0] and main.state == Main.State.RACING:
			await process_frame
		_shot(stop[1])


## The race against the rivals, from the grid to the result.
func _race() -> void:
	main.mode = Main.Mode.RACE
	main.autopilot_race = true
	main.settings.chase_camera = false
	main.start_race()
	await _wait(1.5)
	_shot("race_grid")
	main.settings.chase_camera = true
	await _wait(6.0)
	_shot("race_start")
	await _wait(8.0)
	_shot("race_pack")
	main.car._crash("TEST")
	while main.state != Main.State.REPLAY:
		await process_frame
	await _wait(3.0)
	_shot("race_replay")
	main._end_replay()
	await _wait(0.5)
	_shot("race_key")
	main.lap = Main.LAPS
	main.progress = main.track.length - 1.0
	main._finish_race()
	await _wait(1.0)
	_shot("race_result")
	quit()


func _crash() -> void:
	var t := main.track
	main.autopilot_race = true
	main.start_race()
	await _wait(4.0)
	# Fly off the jump at full speed.
	main._place_car(t.jump_start - 170.0)
	main.progress = t.jump_start - 170.0
	main.autopilot.respect_jump = false
	main.settings.chase_camera = false
	while main.state == Main.State.RACING:
		await process_frame
		if main.progress > t.bank_end:
			print("no crash?")
			break
	await _wait(0.5)
	_shot("crash")
	while main.state == Main.State.CRASHED:
		await process_frame
	var begun := Engine.get_physics_frames()
	await _wait(1.0)
	_shot("replay")
	await main.replay.impact
	for moment: Array in [[0.1, "blast"], [0.4, "fireball"], [1.0, "fire"], [2.0, "fire_late"]]:
		await _wait(moment[0])
		_shot("replay_" + moment[1])
	while main.state == Main.State.REPLAY:
		await process_frame
	print("replay lasted %.1f s, reason %s, respawn s=%.0f" % [(Engine.get_physics_frames() - begun) / 120.0, main.crash_reason, main.progress])
	quit()


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _shot(label: String) -> void:
	root.get_texture().get_image().save_png(out.path_join(label + ".png"))
