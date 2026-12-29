extends SceneTree
## Hits a traffic vehicle around the start/finish line, then checks that the
## race goes on after the replay, and that a crash on the very first tick after
## a respawn still gets its replay.
## Run: godot --headless --fixed-fps 60 --path . --script tests/finish_crash_test.gd -- --no-wheel

var main: Main
var failures := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	main.hall.persistent = false
	root.add_child(main)
	_run()


func _run() -> void:
	await physics_frame
	for lane: float in [1.0, -1.0]:
		for offset: float in [-25.0, -8.0, -2.0, 4.0, 12.0, 25.0]:
			await _crash_at(offset, lane)
	await _wrecks_on_the_spot()
	_traffic_clearance()
	main.replay.clear()
	main.car._crash("FIRST TICK")
	await _until_replay()
	_check("crash with nothing recorded still reaches the replay", main.state == Main.State.REPLAY)
	main._end_replay()
	print("FAILURES: %d" % failures)
	quit(failures)


func _crash_at(offset: float, lane: float) -> void:
	var track := main.track
	main.start_race()
	main._set_state(Main.State.RACING)
	main.settings.automatic = true
	main.car.engine_on = true
	main.next_checkpoint = track.checkpoints.size()
	main.progress = track.length + offset - 45.0
	main._place_car(main.progress)
	var vehicle := main.traffic.vehicles[0]
	vehicle.lane = lane
	vehicle.cruise = 8.0
	vehicle.travelled = fposmod(offset - 8.0 * lane, main.traffic._length)
	main.traffic._restore(vehicle)
	main.car.place(track.frame_at(main.progress), 2.75 * lane)
	await physics_frame
	main.car.linear_velocity = -main.car.global_basis.z * 32.0
	var ticks := 0
	while main.state == Main.State.RACING and ticks < 400:
		ticks += 1
		await physics_frame
	var first := main.crash_reason if main.state == Main.State.CRASHED else "none"
	var where := main.progress
	await _until_replay()
	if main.state == Main.State.REPLAY:
		main._end_replay()
	var steady := main.state == Main.State.RACING
	var moved := 0.0
	var from := main.car.global_position
	for i in 240:
		await physics_frame
		steady = steady and main.state == Main.State.RACING
		moved = maxf(moved, from.distance_to(main.car.global_position))
	_check("lane %+.0f line %+.0f m: %s at s=%.0f, then state %s, moved %.2f m, lap %d" % [lane, offset, first, where,
			Main.State.keys()[main.state], moved, main.lap], first != "none" and steady and moved < 0.5 and main.lap <= 2)


## Wrecks lying exactly where the car comes back must not hit it.
func _wrecks_on_the_spot() -> void:
	var hits := 0
	for attempt in 12:
		main.start_race()
		main._set_state(Main.State.RACING)
		main.car.engine_on = true
		await _ticks(20)
		main.car._crash("TEST")
		await _until_replay()
		var spot := main.track.frame_at(main.track.length - 8.0)
		for i in 3:
			var wreck := main.traffic.vehicles[(attempt + i) % 14]
			wreck.knocked = true
			wreck.freeze = false
			wreck.global_transform = spot.translated_local(Vector3(2.75, 0.1, -4.0 + i * 4.0))
			wreck.linear_velocity = Vector3(3, 0, 1)
		await _ticks(6)
		main._end_replay()
		var from := main.car.global_position
		await _ticks(120)
		if main.state != Main.State.RACING or from.distance_to(main.car.global_position) > 0.5:
			hits += 1
	_check("wrecks at the respawn point: %d of 12 respawns hit" % hits, hits == 0)


func _traffic_clearance() -> void:
	var spot := main.track.frame_at(main.track.length - 8.0).origin
	var bad := 0
	for attempt in 300:
		for vehicle in main.traffic.vehicles:
			vehicle.travelled = fposmod(randf_range(-300.0, 300.0), main.traffic._length)
		main.traffic.clear_around(spot)
		for vehicle in main.traffic.vehicles:
			if main.traffic._pose(vehicle).origin.distance_to(spot) < 60.0:
				bad += 1
	_check("respawn area cleared of traffic (%d vehicles left in 300 tries)" % bad, bad == 0)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _until_replay() -> void:
	for i in 500:
		if main.state == Main.State.REPLAY:
			return
		await physics_frame


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
