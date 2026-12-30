extends SceneTree
## Drives with real key presses, all or nothing: first on a skid pad, then for a lap of a circuit.
## The car must neither spin nor plough on, and the wheel and the gamepad must not get any help.
## Run: godot --headless --fixed-fps 60 --path . --script tests/keyboard_test.gd -- --no-wheel [--harddrivin | --autocross] [--skip-lap | --lap-only] [--skill=0.9]

const PAD_HEIGHT := 500.0
const MAX_DRIFT := 12.0 # Degrees between where the car points and where it goes.
const REACTION := 14 # Ticks between two decisions of the driver.
const LAP_TICKS := 15000

var main: Main
var failures := 0
var held := {}
var skill := 0.9 # Cornering speed of the driver, see Autopilot.


func _initialize() -> void:
	seed(4)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--skill="):
			skill = float(argument.trim_prefix("--skill="))
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	if OS.get_cmdline_user_args().has("--harddrivin"):
		main.settings.circuit = Circuits.HARD_DRIVIN
	if OS.get_cmdline_user_args().has("--autocross"):
		main.settings.circuit = Circuits.AUTOCROSS
	root.add_child(main)
	_run()


func _run() -> void:
	await _ticks(30)
	if not OS.get_cmdline_user_args().has("--lap-only"):
		await _skid_pad()
	if not OS.get_cmdline_user_args().has("--skip-lap"):
		await _lap()
	print("FAILURES: %d" % failures)
	quit(failures)


func _skid_pad() -> void:
	var pad := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(4000, 2, 4000)
	pad.add_child(shape)
	pad.position.y = PAD_HEIGHT - 1.0
	main._world.add_child(pad)
	main.settings.automatic = true
	main.start_race()
	main._set_state(Main.State.TITLE) # Out of the reach of the race rules.
	main.set_physics_process(false)
	main._close_menu()
	var car := main.car
	car.driver_override = {}
	car.crash_enabled = false
	for speed: float in [8.0, 15.0, 25.0, 35.0, 50.0]:
		for pedal: Key in [KEY_UP, KEY_NONE, KEY_DOWN]:
			var label := "%.0f km/h, %s" % [speed * 3.6, { KEY_UP: "flat out", KEY_NONE: "coasting", KEY_DOWN: "braking" }[pedal]]
			await _launch(speed)
			_hold({ KEY_RIGHT: true, pedal: true })
			var before := -car.global_basis.z
			var turned := 0.0
			var drift := 0.0
			for i in 240:
				await physics_frame
				turned += before.signed_angle_to(-car.global_basis.z, Vector3.DOWN)
				before = -car.global_basis.z
				drift = maxf(drift, _drift())
				if car.speed < 4.0:
					break
			_check("%s: turns %.0f deg, drifts %.0f deg" % [label, rad_to_deg(turned), drift], drift < MAX_DRIFT and turned > 0.1)
			# Swerve the other way, the usual way to lose the car, then let go.
			_hold({ KEY_LEFT: true, pedal: true })
			drift = 0.0
			for i in 200:
				if i == 120:
					_hold({ pedal: true })
				await physics_frame
				drift = maxf(drift, _drift() if car.speed > 4.0 else 0.0)
			_check("%s: swerve, drifts %.0f deg" % [label, drift], drift < MAX_DRIFT)
	# A slide already begun is caught without touching the arrows.
	await _launch(25.0)
	car.linear_velocity += car.global_basis.x * 9.0
	await _ticks(180)
	_check("a slide is caught (%.0f deg left)" % _drift(), _drift() < 3.0)
	_hold({})
	# The same as above without the keyboard: untouched, it still slides.
	var controls := main.controls
	await _launch(15.0)
	controls.set_physics_process(false)
	controls.keyboard_driving = false
	controls.steer = 1.0
	controls.throttle = 1.0
	var drift := 0.0
	for i in 240:
		await physics_frame
		drift = maxf(drift, _drift())
	_check("a gamepad gets no help (%.0f deg)" % drift, drift > MAX_DRIFT * 1.5 and not car._key_help)
	controls.set_physics_process(true)
	pad.queue_free()
	main.set_physics_process(true)
	main.go_to_title()


func _launch(speed: float) -> void:
	_hold({})
	await _ticks(60)
	main.car.place(Transform3D(Basis.IDENTITY, Vector3(0, PAD_HEIGHT, 0)), 0.0)
	main.car.engine_on = true
	await _ticks(20)
	main.car.linear_velocity = -main.car.global_basis.z * speed
	await _ticks(20)


## One lap, without a clock: the driver sees the road and taps the keys.
func _lap() -> void:
	main.mode = Main.Mode.TIME_TRIAL
	main.start_race()
	main.traffic.set_present(false)
	main.infinite_time = true
	while main.state != Main.State.RACING:
		await physics_frame
	var car := main.car
	var guide := Autopilot.new(main.track, car, main.traffic)
	guide.skill = skill
	guide.restart(main.progress)
	var ticks := 0
	var crashes := 0
	var worst := 0.0
	var sliding := 0
	var was_sliding := false
	while main.lap == 1 and ticks < LAP_TICKS:
		if ticks % REACTION == 0:
			_drive(guide, car)
		await physics_frame
		ticks += 1
		if main.state == Main.State.CRASHED or main.state == Main.State.REPLAY:
			print("crash: %s at s=%.0f" % [main.crash_reason, main.progress])
			crashes += 1
			main._set_state(Main.State.REPLAY)
			main._end_replay()
			guide.restart(main.progress)
		if car.stalled:
			car.start_engine()
		if car.grounded_wheels == 4 and car.speed > 8.0:
			worst = maxf(worst, _drift())
			sliding += int(_drift() > MAX_DRIFT)
			if _drift() > MAX_DRIFT and not was_sliding:
				print("slide at s=%.0f, lateral %.1f, %.0f km/h%s" % [main.progress, main.rivals.player_lateral, car.speed * 3.6, ", on the grass" if car.on_grass else ""])
			was_sliding = _drift() > MAX_DRIFT
	_hold({})
	print("lap in %.1f s, %d crashes, worst drift %.0f deg, %.1f s of slides" % [ticks / 120.0, crashes, worst, sliding / 120.0])
	_check("a lap with the keys, without crashing nor sliding", main.lap == 2 and crashes == 0 and sliding < 60)


func _drive(guide: Autopilot, car: Car) -> void:
	var wish := guide.drive(REACTION / 120.0)
	var reach := clampf(6.0 + car.speed * 0.5, 7.0, 30.0)
	var track := main.track
	var in_loop: bool = guide.here.s > track.loop_start - 80.0 and guide.here.s < track.loop_end + 5.0
	var target := car.global_transform.affine_inverse() * track.lane_point(guide.here.s + reach, 0.0 if in_loop else 1.5)
	var angle := atan2(target.x, -target.z)
	if guide.here.s > track.loop_start and in_loop:
		# Straight through, as the player is told to, with a tap when the car strays.
		var way := track.frame_at(guide.here.s).basis.inverse() * -car.global_basis.z
		angle = -atan2(way.x, -way.z) - guide.here.lateral * 0.04
	_hold({
		(KEY_RIGHT if angle > 0.0 else KEY_LEFT): absf(angle) > 0.035,
		KEY_UP: wish.throttle > 0.3, KEY_DOWN: wish.brake > 0.3,
	})


## Angle between the heading and the path, in degrees.
func _drift() -> float:
	var velocity := main.car.global_basis.inverse() * main.car.linear_velocity
	return rad_to_deg(absf(atan2(velocity.x, -velocity.z)))


## Presses exactly these keys.
func _hold(keys: Dictionary) -> void:
	for key: Key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		var pressed: bool = keys.get(key, false)
		if pressed == held.get(key, false):
			continue
		held[key] = pressed
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
