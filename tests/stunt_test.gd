extends SceneTree
## Sends the car over the jump and through the loop at fixed speeds with the
## wheel held straight (steered in the corkscrew and the tunnel), and prints whether it survives.
## Run: godot --headless --fixed-fps 60 --path . --script tests/stunt_test.gd -- --no-wheel [--harddrivin | --littleramp | --steppingstones | --autocross | --superstunt] [--reverse]

var main: Main
var hands_off := { steer = 0.0, throttle = 0.0, brake = 0.0 }


func _initialize() -> void:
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
	await process_frame
	main.start_race()
	main.autopilot_race = false
	for vehicle in main.traffic.vehicles:
		vehicle.lane = 1.0
		vehicle.cruise = 0.0
		vehicle.solid = false
	if Circuits.base(main.track.id) == Circuits.HARD_DRIVIN:
		await _hard_drivin()
		quit()
		return
	if Circuits.base(main.track.id) == Circuits.LITTLE_RAMP:
		await _little_ramp()
		quit()
		return
	if Circuits.base(main.track.id) == Circuits.STEPPING_STONES:
		await _stepping_stones()
		quit()
		return
	if Circuits.base(main.track.id) == Circuits.SUPER_STUNT:
		await _super_stunt()
		quit()
		return
	for kmh: float in [40, 50, 60, 70, 80, 100, 130, 160]:
		await _attempt("jump", main.track.jump_start - 12.0, main.track.jump_end + 110.0, kmh, 2.75)
	for kmh: float in [70, 80, 90, 95, 100, 120, 150, 180, 210]:
		await _attempt("loop", main.track.loop_start - 12.0, main.track.loop_end + 25.0, kmh, 0.0)
	for kmh: float in [100, 150, 200]:
		await _attempt("bridge", main.track.bridge_start - 5.0, main.track.bridge_end, kmh, 2.75)
	quit()


func _hard_drivin() -> void:
	var track := main.track as HardDrivinTrack
	for kmh: float in [80, 140, 200]:
		await _attempt("hill", track.start_distance + 5.0, track.fork + 330.0, kmh, 2.75)
	track.use_route(HardDrivinTrack.Route.STUNT)
	for kmh: float in [30, 40, 50, 60, 70, 80, 100, 120]:
		await _attempt("drop-off", track.dropoff_start - 12.0, track.dropoff_end + 60.0, kmh, 2.75)
	for kmh: float in [40, 50, 60, 70, 80, 90, 100, 110, 130]:
		await _attempt("bridge", track.bridge_start - 12.0, track.bridge_end + 40.0, kmh, 2.75)
	for kmh: float in [80, 90, 100, 110, 130, 160]:
		await _attempt("loop", track.loop_start - 12.0, track.loop_end + 25.0, kmh, 0.0)
	for kmh: float in [40, 60, 80, 100, 110, 120, 140]:
		await _attempt("jump", track.jump_start - 12.0, track.jump_end + 60.0, kmh, 2.75)


func _little_ramp() -> void:
	var track := main.track as LittleRampTrack
	for kmh: float in [130, 140, 150, 155, 160, 165, 170, 180, 190, 200, 220]:
		await _attempt("ramp", track.ramp.x - 90.0, track.ramp.y + 160.0, kmh, 2.75)
	for kmh: float in [150, 160, 170, 175, 180, 185, 190, 200, 220, 240]:
		await _attempt("step", track.step.x - 60.0, track.step.y + 200.0, kmh, 2.75)


func _stepping_stones() -> void:
	var gaps := (main.track as SteppingStonesTrack).gaps
	for kmh: float in [80, 100, 120, 140, 160, 180, 200, 220]:
		await _attempt("hop", gaps[0].x - 50.0, gaps[0].y + 90.0, kmh, 2.75)
	for kmh: float in [60, 80, 100, 120, 140, 150, 160, 170, 180, 200, 220]:
		await _attempt("summit", gaps[1].x - 200.0, gaps[1].y + 260.0, kmh, 2.75)
	for kmh: float in [140, 150, 155, 160, 165, 170, 180, 190, 200, 220]:
		await _attempt("stones", gaps[2].x - 80.0, gaps[5].y + 60.0, kmh, 2.75)
	var foot := (main.track as SteppingStonesTrack)._at_piece(29)
	for kmh: float in [120, 150, 180, 200, 220]:
		await _attempt("hill", foot, foot + 560.0, kmh, 2.75)


func _super_stunt() -> void:
	var track := main.track as SuperStuntTrack
	for kmh: float in [110, 120, 130, 140, 150, 160, 180, 200]:
		await _attempt("jump", track.gap.x - 90.0, track.gap.y + 200.0, kmh, 0.0)
	for kmh: float in [110, 120, 130, 140, 150, 160, 180, 200]:
		await _attempt("loop", track.loop_start - 12.0, track.loop_end + 25.0, kmh, 0.0)
	for kmh: float in [70, 80, 90, 100, 120, 140, 160, 180]:
		await _attempt("corkscrew", track.corkscrew.x - 12.0, track.corkscrew.y + 20.0, kmh, 0.0, true)
	for kmh: float in [100, 130, 150, 170, 190, 210, 230]:
		await _attempt("launch hill", track.launch.x - 12.0, track.launch.y + 20.0, kmh, 0.0)
	for kmh: float in [80, 120, 160]:
		await _attempt("tunnel", track.tube.x - 40.0, track.tube.y + 25.0, kmh, 0.0, true)


func _attempt(label: String, from: float, to: float, kmh: float, lateral: float, steered := false) -> void:
	main.replay.clear()
	main._place_car(from)
	main.car.place(main.track.place_frame(from, lateral), lateral)
	main.autopilot.restart(from, lateral)
	main.progress = from
	main.next_checkpoint = main.track.checkpoints.size()
	main.time_left = 100.0
	main.car.engine_on = true
	main._set_state(Main.State.RACING)
	var car := main.car
	await physics_frame
	var speed := kmh / 3.6
	var air := 0.0
	var worst := 0.0
	var ticks := 0
	car.linear_velocity = -car.global_basis.z * speed
	while main.state == Main.State.RACING and main.progress < to and ticks < 3600:
		# Cruise control, as a driver would do.
		hands_off.throttle = clampf((speed - car.speed) * 0.5, 0.0, 1.0)
		hands_off.steer = main.autopilot.drive(1.0 / 120.0).steer if steered else 0.0
		car.driver_override = hands_off
		air = maxf(air, car.airborne_time)
		worst = maxf(worst, car.compression.max())
		ticks += 1
		await physics_frame
	var here := main.track.locate(car.global_position, main.hint)
	print("%s %3.0f km/h: %s  air %.2fs  travel %.2f  exit %.0f km/h  lateral %.1f" % [label, kmh,
			main.crash_reason if main.state != Main.State.RACING else ("ok" if main.progress >= to else "STUCK"),
			air, worst, car.speed * 3.6, here.lateral])
