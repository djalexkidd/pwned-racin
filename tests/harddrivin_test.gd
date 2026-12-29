extends SceneTree
## Checks the Hard Drivin' circuit: selection screen, dimensions against
## harddrivin_circuit.md, solid road on both routes, fork, underpasses, respawn.
## Run: godot --headless --fixed-fps 60 --path . --script tests/harddrivin_test.gd -- --no-wheel

var main: Main
var track: HardDrivinTrack
var failures := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	main.hall.persistent = false
	root.add_child(main)
	_run()


func _run() -> void:
	await _ticks(30)
	await _selection()
	track = main.track
	_dimensions()
	await _surface()
	await _fork()
	await _course()
	main.settings.circuit = Circuits.PWNED
	main.start_race()
	_check("back to the first circuit", main.track.id == Circuits.PWNED and main._world.get_child_count() == 4 and main.traffic.vehicles.size() == 14)
	await _ticks(60)
	print("FAILURES: %d" % failures)
	quit(failures)


func _selection() -> void:
	await _press(KEY_ENTER)
	_check("selection shows the current circuit", main.state == Main.State.TRANSMISSION and main.transmission.circuit == Circuits.PWNED)
	await _press(KEY_DOWN)
	_check("down picks the other one", main.transmission.circuit == Circuits.HARD_DRIVIN and not main.transmission.stick)
	await _press(KEY_ESCAPE)
	_check("leaving keeps the previous choice", main.settings.circuit == Circuits.PWNED and main.track.id == Circuits.PWNED)
	await _press(KEY_ENTER)
	await _press(KEY_DOWN)
	var before := Time.get_ticks_msec()
	await _press(KEY_ENTER)
	print("race started in %d ms" % (Time.get_ticks_msec() - before))
	_check("the race starts on it", main.state == Main.State.COUNTDOWN and main.track.id == Circuits.HARD_DRIVIN and main.settings.circuit == Circuits.HARD_DRIVIN)


func _dimensions() -> void:
	var lengths := [4484.0, 3224.0]
	var checkpoints := [Vector2(2950, 3020), Vector2(1544, 1578)]
	var tops := [12.2, 38.0]
	for route in track.route_count():
		track.use_route(route)
		var driven := track.length - track.start_distance
		var checkpoint := track.checkpoints[0] - track.start_distance
		var low := INF
		var high := -INF
		for p in track.positions:
			low = minf(low, p.y)
			high = maxf(high, p.y)
		_check("route %d: %.0f m from start to finish" % [route, driven], absf(driven - lengths[route]) < lengths[route] * 0.01)
		_check("route %d: checkpoint at %.0f m" % [route, checkpoint], checkpoint > checkpoints[route].x - 10.0 and checkpoint < checkpoints[route].y + 10.0)
		_check("route %d: height from %.1f to %.1f m" % [route, low, high], absf(low + 5.5) < 0.2 and absf(high - tops[route]) < 0.3)


## Looks for the road under both lanes, everywhere but in the gap of the bridge,
## and for anything standing on it.
func _surface() -> void:
	for vehicle in main.traffic.vehicles:
		vehicle.solid = false
	await _ticks(4)
	var space := main.get_world_3d().direct_space_state
	for route in track.route_count():
		track.use_route(route)
		var holes := PackedStringArray()
		var obstacles := PackedStringArray()
		var gap := 0.0
		for i in track.count:
			var j := (i + 1) % track.count
			for lateral: float in [-4.5, -2.75, 0.0, 2.75, 4.5]:
				var up := track.ups[i]
				var a := (track.positions[i] + track.positions[j]) * 0.5 + track.rights[i] * lateral
				var query := PhysicsRayQueryParameters3D.create(a + up * 1.5, a - up * 0.5, 1, [main.car.get_rid()])
				var hit := space.intersect_ray(query)
				if hit.is_empty() or hit.collider.get_meta(&"surface", &"") != &"road":
					if route == HardDrivinTrack.Route.STUNT and absf(track.distances[i] - track.bridge_center) < 8.0:
						gap += 0.0 if lateral != 0.0 else track.distances[j] - track.distances[i]
					else:
						holes.append("%.0f/%.1f" % [track.distances[i], lateral])
				var b := track.positions[j] + track.rights[j] * lateral
				query = PhysicsRayQueryParameters3D.create(track.positions[i] + track.rights[i] * lateral + up * 1.0, b + track.ups[j] * 1.0, 1, [main.car.get_rid()])
				if not space.intersect_ray(query).is_empty():
					obstacles.append("%.0f/%.1f" % [track.distances[i], lateral])
		_check("route %d: road everywhere %s" % [route, ", ".join(holes.slice(0, 12))], holes.is_empty())
		_check("route %d: nothing in the way %s" % [route, ", ".join(obstacles.slice(0, 12))], obstacles.is_empty())
		if route == HardDrivinTrack.Route.STUNT:
			_check("bridge open over %.1f m" % gap, absf(gap - 9.0) < 1.5)


## Drives each branch in both lanes while the game believes the car is on the other.
func _fork() -> void:
	main.autopilot_race = true
	for wanted in track.route_count():
		for lane: float in [-2.75, 2.75]:
			track.use_route(wanted)
			_restart(track.fork - 40.0)
			main.car.driver_override = {}
			var points := track.positions
			var hint := main.hint
			main.autopilot_race = false
			track.use_route(1 - wanted)
			var ticks := 0
			while main.progress < track.fork + 130.0 and main.state == Main.State.RACING and ticks < 2400:
				# Pure pursuit on the wanted branch, whatever the current route is.
				while points[hint].distance_to(main.car.global_position) < 9.0:
					hint += 1
				var right := (points[hint + 1] - points[hint]).cross(Vector3.UP).normalized()
				var local := main.car.global_transform.affine_inverse() * (points[hint] + right * lane)
				main.car.driver_override = {
					steer = clampf(atan2(5.1 * local.x, local.x * local.x + local.z * local.z) / 0.35, -1.0, 1.0),
					throttle = clampf((17.0 - main.car.speed) * 0.5, 0.0, 1.0), brake = 0.0 }
				ticks += 1
				await physics_frame
			_check("branch %d, lane %.2f is recognised" % [wanted, lane], track.route == wanted and main.state == Main.State.RACING and main.progress >= track.fork + 130.0)


func _course() -> void:
	# Beside the loop.
	track.use_route(HardDrivinTrack.Route.STUNT)
	_restart(track.loop_start - 10.0)
	main.car.place(Transform3D(Basis.IDENTITY, track.frame_at(track.loop_start) * Vector3(-30, 0.6, 0) * Vector3(1, 0, 1)), 0.0)
	main.car.driver_override = { steer = 0.0, throttle = 0.0, brake = 1.0 }
	await _ticks(700)
	_check("missing the loop puts the car back before it", main.progress < track.loop_start - 90.0 and main.state == Main.State.RACING)
	# Every zone where the car must not be put back.
	var good := true
	for zone in track.respawn_zones:
		for s in range(int(zone.x), int(zone.y), 5):
			var back := track.respawn_distance(s)
			for other in track.respawn_zones:
				good = good and not (back > other.x + 0.1 and back < other.y - 0.1)
	_check("never put back inside a stunt", good)
	main.lap = 1
	main.progress = track.start_distance + 5.0
	main.respawn()
	_check("first lap: back to the start line", is_equal_approx(main.progress, track.start_distance - 8.0))
	# Crossing the finish line counts a lap.
	track.use_route(HardDrivinTrack.Route.SPEED)
	_restart(track.length - 40.0)
	main.next_checkpoint = 1
	main.car.linear_velocity = -main.car.global_basis.z * 20.0
	main.car.driver_override = { steer = 0.0, throttle = 0.3, brake = 0.0 }
	await _ticks(330)
	_check("lap counted at the finish line", main.lap == 2 and main.progress > 0.0 and main.progress < 60.0)


func _restart(s: float) -> void:
	main.start_race()
	main._set_state(Main.State.RACING)
	main.car.engine_on = true
	main._place_car(s)
	main.progress = s
	for vehicle in main.traffic.vehicles:
		vehicle.solid = false


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _press(key: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)
		await _ticks(6)


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
