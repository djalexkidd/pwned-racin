extends SceneTree
## Checks the AUTOCROSS TRACK: dimensions against the original, solid road, clear roadside, respawn, flat ground.
## Run: godot --headless --fixed-fps 60 --path . --script tests/autocross_test.gd -- --no-wheel

const LATERALS: Array[float] = [-4.5, -2.75, 0.0, 2.75, 4.5]

var main: Main
var track: Track
var failures := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = _circuit()
	main.hall.persistent = false
	root.add_child(main)
	_run()


func _run() -> void:
	await _ticks(30)
	main.start_race()
	track = main.track
	_check("the circuit is loaded", track.id == _circuit() and main.traffic.vehicles.is_empty())
	_check("records are kept", main.settings.best_laps.has(_circuit()) and main.settings.best_races.has(_circuit()))
	await _ticks(4)
	_dimensions()
	_order()
	_surface()
	_respawn()
	await _more()
	print("FAILURES: %d" % failures)
	quit(failures)


func _circuit() -> String:
	return Circuits.AUTOCROSS


func _dimensions() -> void:
	_check("lap of %.0f m" % track.length, absf(track.length - 870.0) < 12.0)
	var flat := true
	for p in track.positions:
		flat = flat and p.y == 0.0
	_check("flat", flat)
	_check("start %.0f m after the finish" % track.start_distance, absf(track.start_distance - 83.2) < 3.0)


func _order() -> void:
	var last := track.start_distance
	var ordered := true
	for s in track.checkpoints:
		ordered = ordered and s > last
		last = s
	_check("checkpoints in order %s" % [track.checkpoints], ordered and last < track.length)
	_check("an extension for each, and for the line", track.extensions.size() == track.checkpoints.size() + 1)


## No road to look for here: it is in the air, or its floor is round.
func _skipped(_s: float) -> bool:
	return false


## Looks for the road under both lanes, and for anything standing on it.
func _surface() -> void:
	var space := main.get_world_3d().direct_space_state
	var holes := PackedStringArray()
	var obstacles := PackedStringArray()
	for i in track.count:
		var s := track.distances[i]
		if _skipped(s):
			continue
		var j := (i + 1) % track.count
		for share in LATERALS:
			var lateral := share * minf(1.0, track.half_widths[i] / 6.1)
			var up := track.ups[i]
			var a := (track.positions[i] + track.positions[j]) * 0.5 + track.rights[i] * lateral
			var query := PhysicsRayQueryParameters3D.create(a + up * 1.5, a - up * 0.5, 1, [main.car.get_rid()])
			var hit := space.intersect_ray(query)
			if hit.is_empty() or hit.collider.get_meta(&"surface", &"") != &"road":
				holes.append("%.0f/%.1f" % [s, lateral])
			var b := track.positions[j] + track.rights[j] * lateral
			query = PhysicsRayQueryParameters3D.create(track.positions[i] + track.rights[i] * lateral + up, b + track.ups[j], 1, [main.car.get_rid()])
			if not space.intersect_ray(query).is_empty():
				obstacles.append("%.0f/%.1f" % [s, lateral])
	_check("road everywhere %d %s" % [holes.size(), ", ".join(holes.slice(0, 12))], holes.is_empty())
	_check("nothing in the way %d %s" % [obstacles.size(), ", ".join(obstacles.slice(0, 12))], obstacles.is_empty())


func _respawn() -> void:
	var good := true
	for zone in track.respawn_zones:
		for s in range(int(zone.x), int(zone.y), 5):
			var back := track.respawn_distance(s)
			for other in track.respawn_zones:
				good = good and not (back > other.x + 0.1 and back < other.y - 0.1)
	_check("never put back inside a stunt", good)


func _more() -> void:
	pass


## Lets the autopilot drive from a standstill to a distance.
func _drive(from: float, to: float) -> bool:
	main.start_race()
	main._set_state(Main.State.RACING)
	main.car.engine_on = true
	main._place_car(from)
	main.progress = from
	main.time_left = 500.0
	main.autopilot_race = true
	var ticks := 0
	while main.state == Main.State.RACING and main.progress < to and ticks < 7200:
		ticks += 1
		await physics_frame
	main.autopilot_race = false
	if main.progress < to:
		print("     stopped at %.0f m: %s" % [main.progress, main.crash_reason])
	return main.state == Main.State.RACING and main.progress >= to


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
