extends SceneTree
## Checks LITTLE RAMP: selection screen, dimensions against the original, solid road and gaps,
## gravity, respawn far enough to take each jump from a standstill, falling off the road.
## Run: godot --headless --fixed-fps 60 --path . --script tests/little_ramp_test.gd -- --no-wheel

var main: Main
var track: StuntCarTrack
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
	await _press(KEY_ENTER)
	for i in Circuits.IDS.size() - Circuits.IDS.find(_circuit()):
		await _press(KEY_UP)
	_check("up picks it", main.transmission.circuit == _circuit())
	await _press(KEY_ENTER)
	_check("the race starts on it", main.state == Main.State.COUNTDOWN and main.track.id == _circuit())
	track = main.track
	_dimensions()
	await _surface()
	await _jumps()
	await _falls()
	main.settings.circuit = Circuits.PWNED
	main.start_race()
	await _ticks(5)
	_check("normal gravity and traffic on the first circuit", main.car.air_gravity == 1.0 and main.car.air_steadiness == 0.0 and main.traffic.vehicles.size() == 14)
	print("FAILURES: %d" % failures)
	quit(failures)


func _circuit() -> String:
	return Circuits.LITTLE_RAMP


## Height of the bottom of each gap.
func _pits() -> Array[float]:
	return [10.67, 5.33]


func _dimensions() -> void:
	var low := INF
	var high := -INF
	for p in track.positions:
		low = minf(low, p.y)
		high = maxf(high, p.y)
	_check("lap of %.0f m" % track.length, absf(track.length - 3446.0) < 10.0)
	_check("road from %.1f to %.1f m high" % [low, high], absf(low - 10.67) < 0.1 and absf(high - 62.4) < 0.1)
	var ramp := track.gaps[0]
	var step := track.gaps[1]
	_check("ramp %.1f m high, gap of %.0f m" % [track.frame_at(ramp.x).origin.y, ramp.y - ramp.x],
			absf(track.frame_at(ramp.x).origin.y - 32.0) < 0.1 and absf(ramp.y - ramp.x - 140.0) < 1.0)
	_check("step from %.1f to %.1f m" % [track.frame_at(step.x).origin.y, track.frame_at(step.y).origin.y],
			absf(track.frame_at(step.x).origin.y - 13.6) < 0.1 and absf(track.frame_at(step.y).origin.y - 16.0) < 0.1)


## Looks for the road under both lanes, and for anything standing on it.
func _surface() -> void:
	await _ticks(4)
	var space := main.get_world_3d().direct_space_state
	var holes := PackedStringArray()
	var obstacles := PackedStringArray()
	for i in track.count:
		var s := track.distances[i]
		var gap := track.gaps.any(func(g: Vector2) -> bool: return s > g.x - 1.0 and s < g.y)
		var j := (i + 1) % track.count
		for lateral: float in [-4.5, -2.75, 0.0, 2.75, 4.5]:
			var up := track.ups[i]
			var a := (track.positions[i] + track.positions[j]) * 0.5 + track.rights[i] * lateral
			var query := PhysicsRayQueryParameters3D.create(a + up * 1.5, a - up * 0.5, 1, [main.car.get_rid()])
			var hit := space.intersect_ray(query)
			if not gap and (hit.is_empty() or hit.collider.get_meta(&"surface", &"") != &"road"):
				holes.append("%.0f/%.1f" % [s, lateral])
			var b := track.positions[j] + track.rights[j] * lateral
			query = PhysicsRayQueryParameters3D.create(track.positions[i] + track.rights[i] * lateral + up, b + track.ups[j], 1, [main.car.get_rid()])
			if not space.intersect_ray(query).is_empty():
				obstacles.append("%.0f/%.1f" % [s, lateral])
	_check("road everywhere %s" % ", ".join(holes.slice(0, 12)), holes.is_empty())
	_check("nothing in the way %s" % ", ".join(obstacles.slice(0, 12)), obstacles.is_empty())
	for i in track.gaps.size():
		var bottom := _pits()[i]
		var middle := track.frame_at((track.gaps[i].x + track.gaps[i].y) * 0.5).origin
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(middle, middle + Vector3.DOWN * 40.0, 1))
		_check("bottom of the gap at %.1f m" % bottom, not hit.is_empty() and absf(hit.position.y - bottom) < 0.1)


func _jumps() -> void:
	var good := true
	for zone in track.respawn_zones:
		for s in range(int(zone.x), int(zone.y), 5):
			var back := track.respawn_distance(s)
			for other in track.respawn_zones:
				good = good and not (back > other.x + 0.1 and back < other.y - 0.1)
	_check("never put back inside a stunt", good)
	_check("full gravity on the road", main.car.gravity_scale == 1.0)
	for gap: Vector2 in track.gaps:
		_restart(track.respawn_distance(gap.y))
		main.autopilot_race = true
		var from := main.progress
		var floated := false
		var lost := false
		var ticks := 0
		while main.state == Main.State.RACING and main.progress < gap.y + 150.0 and ticks < 6000:
			floated = floated or is_equal_approx(main.car.gravity_scale, track.air_gravity)
			lost = lost or main._off_road > 0.0
			ticks += 1
			await physics_frame
		_check("gap at %.0f m cleared from a standstill at %.0f m" % [gap.x, from], main.state == Main.State.RACING and main.progress >= gap.y + 150.0)
		_check("gravity is lighter in the air, nobody is told to come back", floated and not lost)
	main.autopilot_race = false


## Off the side of the wall, and at its foot.
func _falls() -> void:
	_restart(300.0)
	main.car.place(track.frame_at(300.0), 9.0)
	var ticks := 0
	while main.state == Main.State.RACING and main.progress > 200.0 and ticks < 1200:
		ticks += 1
		await physics_frame
	_check("falling off wrecks the car (%s)" % main.crash_reason, main.state == Main.State.CRASHED)
	_restart(300.0)
	var foot := track.frame_at(300.0)
	foot.origin.y = Track.GROUND_Y
	main.car.place(foot, 10.0)
	var before := main.car.global_position
	main.car.driver_override = { steer = 0.0, throttle = 0.5, brake = 0.0 }
	await _ticks(60)
	_check("no progress at the foot of the wall", main.progress < 301.0)
	await _ticks(840)
	_check("the car is put back on the road", main.car.global_position.y > track.frame_at(main.progress).origin.y - 1.0 and main.car.global_position.distance_to(before) > 5.0 and main.state == Main.State.RACING)


func _restart(s: float) -> void:
	main.start_race()
	main._set_state(Main.State.RACING)
	main.car.engine_on = true
	main._place_car(s)
	main.progress = s
	main.time_left = 500.0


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
