extends SceneTree
## Checks the stick transmission: clutch required, stalling, ignition, launch.
## Run: godot --headless --fixed-fps 60 --path . --script tests/clutch_test.gd -- --no-wheel

var main: Main
var c: Controls
var car: Car
var failures := 0
var grinds := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	root.add_child(main)
	_run()


func _run() -> void:
	await physics_frame
	c = main.controls
	car = main.car
	c.set_physics_process(false)
	main.settings.automatic = false
	for vehicle in main.traffic.vehicles:
		vehicle.solid = false
	car.gears_ground.connect(func() -> void: grinds += 1)
	main.start_race()
	while main.state != Main.State.RACING:
		await physics_frame
	await _ticks(60)
	_check("starts in neutral, idling (%.0f rpm)" % car.rpm, car.gear == 0 and not car.stalled and car.rpm > 800.0)
	await _shift(&"shift_up")
	_check("first gear refused without clutch", car.gear == 0 and grinds == 1)
	c.clutch = 1.0
	await _shift(&"shift_up")
	_check("first gear goes in with the clutch", car.gear == 1 and grinds == 1)
	await _ticks(120)
	_check("clutch down: no drive", absf(car.speed) < 0.1 and not car.stalled)

	c.clutch = 0.0
	await _ticks(60)
	_check("dumping the clutch at idle stalls", car.stalled and car.rpm < 420.0)
	_check("key refused in gear with the clutch up", not car.start_engine())
	c.clutch = 1.0
	await physics_frame
	main._turn_key()
	await _ticks(120)
	_check("engine restarts with the clutch down", not car.stalled and car.rpm > 800.0)

	await _release(2.5)
	await _ticks(120)
	_check("slow release at idle creeps (%.1f km/h)" % (car.speed * 3.6), car.speed > 0.5 and not car.stalled)
	c.brake = 1.0
	await _ticks(240)
	_check("braking to a stop in gear stalls", car.stalled)
	c.brake = 0.0

	c.clutch = 1.0
	await physics_frame
	main._turn_key()
	await _ticks(120)
	c.throttle = 0.6
	await _ticks(60)
	c.throttle = 1.0
	await _release(0.4)
	var ticks := 0
	while car.speed < 27.8 and ticks < 2400 and not car.stalled:
		if car.gear < 3 and car.rpm > 6700.0 and car.speed > 19.0 * car.gear * 0.9 / (1.0 if car.gear == 1 else 1.2):
			c.clutch = 1.0
			c.throttle = 0.0
			await _shift(&"shift_up")
			await _ticks(12)
			c.throttle = 1.0
			await _release(0.15)
		ticks += 1
		await physics_frame
	_check("launch and upshifts work (gear %d, %.0f km/h, %.0f rpm)" % [car.gear, car.speed * 3.6, car.rpm], car.speed >= 27.8 and car.gear >= 2)
	await _ticks(60)
	_check("engine locked to the wheels", absf(car.rpm - car._rpm_in(car.gear)) < 60.0)
	grinds = 0
	var before := car.gear
	await _shift(&"shift_up")
	_check("moving shift refused without clutch", car.gear == before and grinds == 1)

	# H-pattern lever.
	c.has_shifter = true
	c.shifter_gear = 4
	await _ticks(10)
	_check("lever without clutch: grinds once, neutral", car.gear == 0 and grinds == 2)
	c.clutch = 1.0
	await _ticks(3)
	_check("lever goes in once the clutch is down", car.gear == 4)
	main.settings.automatic = true
	c.clutch = 0.0
	await _ticks(120)
	_check("automatic: lever in any gear is D", car.gear in [2, 3] and not car.stalled)
	c.throttle = 0.0
	c.shifter_gear = 0
	await _ticks(5)
	_check("automatic: lever in N is neutral, no message off the throttle", car.gear == 0 and main.hud.prompt == "")
	c.throttle = 1.0
	await _ticks(5)
	_check("automatic: throttle in N shows the message", main.hud.prompt == "PUT STICK ON D")
	c.shifter_gear = 1
	await _ticks(5)
	_check("automatic: back in D without clutch, in a gear that suits the speed", car.gear > 0 and car._rpm_in(car.gear) < 7200.0 and main.hud.prompt == "")
	c.throttle = 0.0
	c.brake = 1.0
	while car.speed > 0.3:
		await physics_frame
	c.shifter_gear = 0
	await _ticks(120)
	c.brake = 0.0
	c.throttle = 1.0
	await _ticks(120)
	_check("automatic: does not pull away in N", car.gear == 0 and absf(car.speed) < 1.0)
	for lever: int in [1, 2, 3, 4]:
		c.shifter_gear = 0
		await _ticks(5)
		c.shifter_gear = lever
		await _ticks(60)
		_check("automatic: lever in %d drives" % lever, car.gear > 0 and car.speed > 1.0)
	# After a crash the engine is off, in automatic too.
	for automatic: bool in [true, false]:
		main.settings.automatic = automatic
		c.has_shifter = false
		c.shifter_gear = 0
		c.throttle = 0.0
		car._crash("TEST")
		while main.state != Main.State.REPLAY:
			await physics_frame
		main._end_replay()
		c.throttle = 1.0
		await _ticks(60)
		var label := "auto" if automatic else "stick"
		_check(label + ": engine off after a crash, key prompt shown", car.stalled and absf(car.speed) < 0.1 and main.hud.prompt == "TURN KEY TO START")
		c._pressed[&"ignition"] = true
		await _ticks(180)
		_check(label + ": key starts the engine", not car.stalled and car.rpm > 800.0 and main.hud.prompt == "")
		_check(label + ": drives only in gear", car.speed > 3.0 if automatic else car.speed < 0.1)
	print("FAILURES: %d" % failures)
	quit(failures)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _shift(action: StringName) -> void:
	c._pressed[action] = true
	await _ticks(3)


func _release(seconds: float) -> void:
	var count := int(seconds * 120.0)
	for i in count:
		c.clutch = 1.0 - float(i + 1) / count
		await physics_frame


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
