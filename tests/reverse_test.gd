extends "res://tests/autocross_test.gd"
## Checks a circuit in the REVERSE direction: centreline, solid road, lines and checkpoints, each stunt from its
## respawn point, then a whole lap. Without a circuit: the original one, and the choice on the screens as well.
## Run: godot --headless --fixed-fps 60 --path . --script tests/reverse_test.gd -- --no-wheel [--harddrivin | --littleramp | --steppingstones | --autocross | --superstunt]

const NAMES := {
	"--harddrivin": Circuits.HARD_DRIVIN, "--littleramp": Circuits.LITTLE_RAMP, "--steppingstones": Circuits.STEPPING_STONES,
	"--autocross": Circuits.AUTOCROSS, "--superstunt": Circuits.SUPER_STUNT,
}

var route := 0


func _circuit() -> String:
	for name: String in NAMES:
		if OS.get_cmdline_user_args().has(name):
			return Circuits.turned(NAMES[name])
	return Circuits.turned(Circuits.PWNED)


func _run() -> void:
	await _ticks(30)
	if Circuits.base(_circuit()) == Circuits.PWNED:
		await _screens()
	main.settings.circuit = _circuit()
	main.start_race()
	track = main.track
	_check("the circuit is loaded", track.id == _circuit() and track.reversed)
	_check("it has its own records", main.settings.best_laps.has(track.id) and main.settings.best_races.has(track.id))
	_check("traffic in time trial as in the normal direction", main.traffic.vehicles.size() == track.traffic_count)
	await _ticks(4)
	for way in track.route_count():
		route = way
		track.use_route(route)
		if track.route_count() > 1:
			print("     route %d" % route)
		_centreline()
		_order()
		_surface()
		_respawn()
	if track is HardDrivinTrack:
		_fork()
	for way in track.route_count():
		route = way
		track.use_route(route)
		for zone: Vector2 in track.respawn_zones.duplicate():
			var from := track.respawn_distance(zone.y - 1.0)
			_check("stunt up to %.0f m from a standstill at %.0f m" % [zone.y, from], await _drive(from, zone.y + 60.0))
		_check("whole lap on route %d" % route, await _drive(5.0, track.length - 5.0))
	print("FAILURES: %d" % failures)
	quit(failures)


func _screens() -> void:
	main.settings.circuit = Circuits.PWNED
	await _press(KEY_ENTER)
	_check("normal direction by default", main.transmission.circuit == Circuits.PWNED)
	await _press(KEY_R)
	_check("R chooses REVERSE", main.transmission.circuit == Circuits.turned(Circuits.PWNED) and main.state == Main.State.TRANSMISSION)
	await _press(KEY_DOWN)
	_check("it stays for the next circuit", main.transmission.circuit == Circuits.turned(Circuits.HARD_DRIVIN))
	await _press(KEY_R)
	_check("R again goes back", main.transmission.circuit == Circuits.HARD_DRIVIN)
	await _press(KEY_UP)
	await _press(KEY_R)
	await _press(KEY_ENTER)
	_check("the race starts in reverse", main.state == Main.State.COUNTDOWN and main.track.id == Circuits.turned(Circuits.PWNED))
	_check("this choice is kept", main.settings.circuit == main.track.id)
	var normal: int = main.hall.tables[HallOfFame.key_for(Circuits.PWNED, true)].size()
	main.hall.tables[HallOfFame.key_for(main.track.id, true)].clear()
	main.hall.tables[HallOfFame.key_for(main.track.id, false)].clear()
	main.hall.add(main.track.id, true, "REV", 200.0, 0)
	_check("separate halls of fame", main.hall.tables[HallOfFame.key_for(main.track.id, true)].size() == 1 and main.hall.tables[HallOfFame.key_for(Circuits.PWNED, true)].size() == normal
			and main.hall.tables[HallOfFame.key_for(main.track.id, false)].is_empty())
	main.go_to_title()
	main.show_hall()
	_check("its tables are shown", main.hall_screen.circuit == Circuits.turned(Circuits.PWNED))
	await _press(KEY_R)
	_check("R shows those of the normal direction", main.hall_screen.circuit == Circuits.PWNED and main.state == Main.State.HALL)
	main.settings.circuit = Circuits.PWNED
	main.start_race()
	_check("the normal circuit is still there", main.track.id == Circuits.PWNED and not main.track.reversed)
	main.controls.layout = Controls.SIDEWINDER
	main.choose_transmission()
	main.controls._pressed[&"reset"] = true # Both actions of its button B.
	main.controls._pressed[&"back"] = true
	main._update_transmission(0.0)
	_check("button B of the SideWinder does not leave the screen", main.state == Main.State.TRANSMISSION and Circuits.is_reverse(main.transmission.circuit))
	main.controls.layout = Controls.LOGITECH


## The same road as in the normal direction, met the other way.
func _centreline() -> void:
	var normal := Circuits.create(Circuits.base(_circuit()))
	normal.use_route(route)
	_check("lap of %.0f m, as in the normal direction" % track.length, absf(track.length - normal.length) < 1.0 and track.distances[0] == 0.0)
	var wrong := 0
	var away := 0.0
	for i in track.count:
		var ahead := track.positions[(i + 1) % track.count] - track.positions[i]
		wrong += int(ahead.length() > 4.0 or ahead.normalized().dot(track.tangents[i]) < 0.85 or track.tangents[i].cross(track.ups[i]).distance_to(track.rights[i]) > 0.01)
		var there := normal.frame_at(track.other_way(track.distances[i]))
		wrong += int((-there.basis.z).dot(track.tangents[i]) > -0.95)
		away = maxf(away, there.origin.distance_to(track.positions[i]))
	_check("continuous and turned around (%d wrong)" % wrong, wrong == 0)
	# Ramps and edges are raised by less than a metre.
	_check("at most %.2f m away" % away, away < (1.0 if normal is StuntCarTrack or normal is SuperStuntTrack else 0.3))
	_check("start and finish lines exchanged", is_equal_approx(track.start_distance, normal.start_distance))
	normal.free()


func _skipped(s: float) -> bool:
	return track.flags[track.index_at(s + 0.01)] & Track.NO_ROAD != 0


func _fork() -> void:
	for way in 2:
		var points: PackedVector3Array = track._routes[way].positions
		track.use_route(1 - way)
		for i in track.index_at(track.fork + 119.0):
			track.follow(points[i], i)
		_check("the fork leads to route %d" % way, (track as HardDrivinTrack).route == way)


func _drive(from: float, to: float) -> bool:
	main.start_race()
	main.traffic.set_present(false)
	track.use_route(route)
	main._set_state(Main.State.RACING)
	main.car.engine_on = true
	main._place_car(from)
	main.progress = from
	main.lap = 2
	main.next_checkpoint = 0
	main.time_left = 500.0
	main.autopilot_race = true
	var ticks := 0
	while main.state == Main.State.RACING and main.progress < to and ticks < 28800:
		ticks += 1
		await physics_frame
	main.autopilot_race = false
	if main.progress < to:
		print("     stopped at %.0f m: %s" % [main.progress, main.crash_reason])
	return main.state == Main.State.RACING and main.progress >= to


func _press(key: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)
		await _ticks(6)
