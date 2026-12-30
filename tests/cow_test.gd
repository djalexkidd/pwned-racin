extends SceneTree
## Checks the cow in front of each barn of every circuit, then hits them: they moo,
## gently hit or not, but never during the instant replay.
## Run: godot --headless --fixed-fps 60 --path . --script tests/cow_test.gd -- --no-wheel

const BARNS := {
	Circuits.PWNED: 1, Circuits.HARD_DRIVIN: 4, Circuits.AUTOCROSS: 0, Circuits.SUPER_STUNT: 2,
	Circuits.LITTLE_RAMP: 1, Circuits.STEPPING_STONES: 1,
}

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
	for id in Circuits.all():
		main.settings.circuit = id
		main.start_race()
		main._set_state(Main.State.RACING)
		await _ticks(5)
		var cows := main.scenery.farm_cows
		_check("%s: %d farm cows" % [id, cows.size()], main.track.id == id and cows.size() == BARNS[Circuits.base(id)])
		for cow in cows:
			_check_place(id, cow)
			await _hit(id, cow, 3.0, false)
			await _hit(id, cow, 20.0, true)
	print("FAILURES: %d" % failures)
	quit(failures)


func _check_place(id: String, cow: StaticBody3D) -> void:
	var at := cow.global_position
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3.0, at + Vector3.DOWN * 40.0, 1, [cow.get_rid()])
	var ground := cow.get_world_3d().direct_space_state.intersect_ray(query)
	var gap: float = INF if ground.is_empty() else at.y - ground.position.y
	var clearance := INF
	for route in main.track.route_count():
		main.track.use_route(route)
		# Not distance_to_road(), which is 0 all over the mountain of the Super Stunt.
		for p in main.track.positions:
			clearance = minf(clearance, Vector2(p.x - at.x, p.z - at.z).length())
	main.track.use_route(0)
	_check("%s: cow at %s, %.2f m above the ground, %.1f m from the road" % [id, at, gap, clearance], absf(gap) < 0.3 and clearance > 8.0)


## Drives into the side of the cow, from the side where no building stands.
func _hit(id: String, cow: StaticBody3D, speed: float, crash: bool) -> void:
	main.start_race()
	main._set_state(Main.State.RACING)
	main.car.engine_on = true
	main.car.crash_enabled = crash
	main.sfx.stop_moo()
	var side := cow.global_basis.x
	var from := cow.global_position + Vector3.UP
	var query := PhysicsRayQueryParameters3D.create(from, from + side * 9.0, 1, [cow.get_rid()])
	if not cow.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		side = -side
	main.car.place(Transform3D(Basis(Vector3.UP.cross(side), Vector3.UP, side), cow.global_position + side * 5.0), 0.0)
	await physics_frame
	main.car.linear_velocity = -side * speed
	var mooed := false
	for i in 150:
		await physics_frame
		mooed = mooed or main.sfx._moo.playing
		if main.state != Main.State.RACING:
			break
	if not crash:
		_check("%s: moo without a crash at %.0f m/s" % [id, speed], mooed and main.state == Main.State.RACING)
		main.car.crash_enabled = true
		return
	_check("%s: moo and crash at %.0f m/s" % [id, speed], mooed and main.state == Main.State.CRASHED)
	for i in 500:
		if main.state == Main.State.REPLAY:
			break
		await physics_frame
	var replayed := main.state == Main.State.REPLAY
	var silent := true
	for i in 3000:
		if main.state != Main.State.REPLAY:
			break
		silent = silent and not main.sfx._moo.playing
		await physics_frame
	_check("%s: no moo in the replay" % id, replayed and silent and main.state == Main.State.RACING)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
