extends SceneTree
## Checks steering direction, force feedback direction and pedal handling
## through the same path as a human driver.
## Run: godot --headless --fixed-fps 60 --path . --script tests/steering_test.gd -- --no-wheel

var main: Main
var failures := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	root.add_child(main)
	_run()


func _run() -> void:
	await process_frame
	main.settings.automatic = true
	main.start_race()
	for vehicle in main.traffic.vehicles:
		vehicle.solid = false
	var controls := main.controls
	var car := main.car
	controls.set_physics_process(false)
	controls.analog_wheel = true
	while main.state != Main.State.RACING:
		await physics_frame
	for direction: float in [1.0, -1.0]:
		car.place(main.track.frame_at(30.0), 0.0)
		car.engine_on = true
		await physics_frame
		car.linear_velocity = -car.global_basis.z * 20.0
		controls.throttle = 0.3
		controls.steer = 0.3 * direction
		var right := car.global_basis.x
		var start := car.global_position
		await _ticks(60)
		_check("steering %+.0f moves the car that way" % direction, (car.global_position - start).dot(right) * direction > 0.3)
		_check("force feedback pushes back to centre (%.2f)" % car.wheel_force, car.wheel_force * direction < -0.15)
	# Sideways slide with the wheel straight: the force must ask for counter-steer.
	car.place(main.track.frame_at(30.0), 0.0)
	await physics_frame
	controls.steer = 0.0
	car.linear_velocity = -car.global_basis.z * 20.0 + car.global_basis.x * 4.0
	await _ticks(12)
	_check("slide to the right pulls the wheel right (%.2f)" % car.wheel_force, car.wheel_force > 0.1)
	# Vibrations follow what the tyres do.
	_check("asphalt is almost smooth", car.wheel_vibrations[Car.Vibration.SURFACE].y < 0.03)
	car.place(main.track.frame_at(30.0), 0.0)
	await physics_frame
	car.linear_velocity = -car.global_basis.z * 25.0
	controls.throttle = 0.0
	await _ticks(20)
	_check("straight line: calm wheel (%.2f)" % car.wheel_force, absf(car.wheel_force) < 0.05)
	_check("no tyre vibration when rolling", car.wheel_vibrations[Car.Vibration.TYRES].y == 0.0)
	controls.brake = 1.0
	await _ticks(20)
	_check("brakes at the limit are felt", car.wheel_vibrations[Car.Vibration.TYRES].y > 0.0)
	controls.brake = 0.0
	# Understeer: past peak grip the wheel must go lighter.
	var forces: Array[float] = []
	for lock: float in [0.25, 1.0]:
		car.place(main.track.frame_at(30.0), 0.0)
		await physics_frame
		car.linear_velocity = -car.global_basis.z * 20.0
		controls.steer = lock
		await _ticks(12)
		forces.append(absf(car.wheel_force))
	_check("sliding front tyres are felt", car.wheel_vibrations[Car.Vibration.TYRES].y > 0.0)
	_check("the wheel goes light in understeer (%.2f, then %.2f)" % forces, forces[1] < forces[0] * 0.8)
	controls.steer = 0.0
	# Acceleration, braking and automatic reverse.
	car.place(main.track.frame_at(30.0), 0.0)
	controls.throttle = 1.0
	var ticks := 0
	while car.speed < 27.8 and ticks < 2400:
		ticks += 1
		await physics_frame
	print("0-100 km/h in %.1f s, gear %d" % [ticks / 120.0, car.gear])
	_check("0-100 km/h is plausible", ticks > 360 and ticks < 960)
	controls.throttle = 0.0
	controls.brake = 1.0
	var from := car.global_position
	while car.speed > 0.5:
		await physics_frame
	print("100-0 km/h in %.0f m" % from.distance_to(car.global_position))
	await _ticks(240)
	_check("holding the brake engages reverse", car.gear == -1 and car.speed < -1.0)
	print("FAILURES: %d" % failures)
	quit(failures)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
