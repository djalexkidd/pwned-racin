extends SceneTree
## Sends the car over the jump and through the loop at fixed speeds with the
## wheel held straight, and prints whether it survives.
## Run: godot --headless --fixed-fps 60 --path . --script tests/stunt_test.gd -- --no-wheel

var main: Main
var hands_off := { steer = 0.0, throttle = 0.0, brake = 0.0 }


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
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
	for kmh: float in [40, 50, 60, 70, 80, 100, 130, 160]:
		await _attempt("jump", main.track.jump_start - 12.0, main.track.jump_end + 110.0, kmh, 2.75)
	for kmh: float in [70, 80, 90, 95, 100, 120, 150, 180, 210]:
		await _attempt("loop", main.track.loop_start - 12.0, main.track.loop_end + 25.0, kmh, 0.0)
	for kmh: float in [100, 150, 200]:
		await _attempt("bridge", main.track.bridge_start - 5.0, main.track.bridge_end, kmh, 2.75)
	quit()


func _attempt(label: String, from: float, to: float, kmh: float, lateral: float) -> void:
	main.replay.clear()
	main._place_car(from)
	main.car.place(main.track.frame_at(from), lateral)
	main.progress = from
	main.next_checkpoint = 3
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
	while main.state == Main.State.RACING and main.progress < to and ticks < 2400:
		# Cruise control, as a driver would do.
		hands_off.throttle = clampf((speed - car.speed) * 0.5, 0.0, 1.0)
		car.driver_override = hands_off
		air = maxf(air, car.airborne_time)
		worst = maxf(worst, car.compression.max())
		ticks += 1
		await physics_frame
	var here := main.track.locate(car.global_position, main.hint)
	print("%s %3.0f km/h: %s  air %.2fs  travel %.2f  exit %.0f km/h  lateral %.1f" % [label, kmh,
			main.crash_reason if main.state != Main.State.RACING else ("ok" if main.progress >= to else "STUCK"),
			air, worst, car.speed * 3.6, here.lateral])
