extends SceneTree
## RACE mode: menu, grid, no clock nor traffic, crash and reset among the rivals, then a whole
## race driven by the autopilot. Prints the lap times and the troubles of every car.
## Run: godot --headless --fixed-fps 60 --path . --script tests/rival_test.gd -- --no-wheel [--harddrivin | --littleramp | --steppingstones | --autocross | --superstunt] [--reverse] [--skip-race | --race-only] [--seed=N] [--difficulty=1..5] [--bots=1..7]

const MAX_TICKS := 90000

var main: Main
var failures := 0
var race_bots := Rivals.COUNT


func _initialize() -> void:
	seed(4)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			seed(int(argument.trim_prefix("--seed=")))
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--difficulty="):
			main.settings.bot_difficulty = int(argument.trim_prefix("--difficulty="))
		if argument.begins_with("--bots="): # For the whole race: the rules are checked with all of them.
			race_bots = int(argument.trim_prefix("--bots="))
	var arcade := OS.get_cmdline_user_args().has("--harddrivin")
	main.settings.circuit = Circuits.HARD_DRIVIN if arcade else Circuits.PWNED
	if OS.get_cmdline_user_args().has("--littleramp"):
		main.settings.circuit = Circuits.LITTLE_RAMP
	if OS.get_cmdline_user_args().has("--steppingstones"):
		main.settings.circuit = Circuits.STEPPING_STONES
	if OS.get_cmdline_user_args().has("--autocross"):
		main.settings.circuit = Circuits.AUTOCROSS
	if OS.get_cmdline_user_args().has("--superstunt"):
		main.settings.circuit = Circuits.SUPER_STUNT
	if OS.get_cmdline_user_args().has("--reverse"):
		main.settings.circuit = Circuits.turned(main.settings.circuit)
	root.add_child(main)
	_run()


func _run() -> void:
	await _ticks(30)
	if not OS.get_cmdline_user_args().has("--race-only"):
		await _rules()
	if not OS.get_cmdline_user_args().has("--skip-race"):
		await _whole_race()
	print("FAILURES: %d" % failures)
	quit(failures)


func _rules() -> void:
	var traffic := main.traffic.vehicles.size()
	_check("menu offers both modes", main._menu_items()[0] == "TIME TRIAL" and main._menu_items()[1] == "RACE")
	await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	_check("RACE opens the transmission screen", main.state == Main.State.TRANSMISSION and main.mode == Main.Mode.RACE)
	await _press(KEY_ENTER)
	_check("countdown among the rivals, without traffic", main.state == Main.State.COUNTDOWN and main.rivals.is_inside_tree()
			and main.traffic.vehicles.is_empty() and main.hud.place == 8 and not main.hud.show_time)
	var grid: Array[Vector3] = []
	for car in main.rivals.cars:
		grid.append(car.global_position)
	var closest := INF
	for i in grid.size():
		for j in i:
			closest = minf(closest, grid[i].distance_to(grid[j]))
	_check("grid well spaced (%.1f m)" % closest, closest > 5.0)
	await _ticks(300)
	var moved := 0.0
	for i in grid.size():
		moved = maxf(moved, grid[i].distance_to(main.rivals.cars[i].global_position))
	_check("nobody jumps the start (%.2f m)" % moved, moved < 0.6)
	await _ticks(700)
	var rolling := 0
	for rival in main.rivals.field:
		rolling += int(rival.car.speed > 10.0)
	_check("rivals leave (%d of 7)" % rolling, rolling == 7 and main.state == Main.State.RACING)
	var clock := main.time_left
	await _ticks(60)
	_check("no clock", is_equal_approx(main.time_left, clock))

	await _press(KEY_R)
	_check("reset cuts the engine", main.car.stalled and main.hud.prompt == "TURN KEY TO START" and main.state == Main.State.RACING)
	await _press(KEY_ENTER)
	await _ticks(120)
	_check("the key starts it", not main.car.stalled)

	main.car._crash("TEST")
	while main.state != Main.State.REPLAY:
		await physics_frame
	var held := main.rivals.field[0].car.global_position
	var speed := main.rivals.field[0].car.linear_velocity.length()
	await _ticks(200)
	_check("rivals wait during the replay", main.rivals.field[0].car.global_position.distance_to(held) < 0.01)
	await _press(KEY_ENTER)
	var after := main.rivals.field[0].car.linear_velocity.length()
	_check("and go on at the same speed (%.0f, %.0f m/s)" % [speed, after], main.state == Main.State.RACING and absf(speed - after) < 4.0)

	# A rival driven through the player, who waits with the engine off.
	var rival := main.rivals.field[6]
	rival.lap = 1
	main.rivals._put(rival, main.progress - 30.0, main.LANE)
	var parked := main.car.global_position
	await _ticks(5)
	rival.car.linear_velocity = -rival.car.global_basis.z * 30.0
	await _ticks(240)
	_check("a stopped player is not run over", main.state == Main.State.RACING and main.car.global_position.distance_to(parked) < 0.5)

	# Rubbing is allowed, hitting hard is not.
	for bump: float in [5.0, 20.0]:
		main.start_race()
		main._set_state(Main.State.RACING)
		main.car.engine_on = true
		main.progress = main.track.start_distance + 40.0
		main._place_car(main.progress)
		main.rivals._put(rival, main.progress + 7.0, main.LANE)
		await _ticks(5)
		main.car.linear_velocity = -main.car.global_basis.z * bump
		await _ticks(110)
		_check("bump at %.0f m/s: %s" % [bump, Main.State.keys()[main.state]], (main.state == Main.State.CRASHED) == (bump > 10.0))
	for bots: int in [1, 4]:
		main.settings.bot_count = bots
		main.start_race()
		_check("%d bots, the player behind them" % bots, main.rivals.field.size() == bots and main.hud.place == bots + 1 and main.hud.field_size == bots + 1)
		var place := main.car.global_position
		main.settings.bot_count = Rivals.COUNT # From the pause menu: only counts from the next start on.
		main._set_state(Main.State.RACING)
		main.respawn()
		_check("same place on the grid after a reset", main._grid_place() == bots and main.rivals.field.size() == bots
				and absf((main.car.global_position - place).dot(main.car.global_basis.z)) < 0.5)
	main.go_to_title()
	_check("traffic is back on the title screen", main.traffic.vehicles.size() == traffic and not main.rivals.is_inside_tree())
	main.mode = Main.Mode.TIME_TRIAL
	main.start_race()
	_check("time trial keeps its clock and traffic", main.hud.show_time and main.hud.place == 0 and main.traffic.vehicles.size() == traffic)


func _whole_race() -> void:
	var best_race: float = main.settings.best_races[main.track.id]
	main.mode = Main.Mode.RACE
	main.settings.bot_count = race_bots
	main.autopilot_race = true
	main.start_race()
	main.autopilot.skill = 0.9
	var begun := Time.get_ticks_msec()
	var wrecks := PackedInt32Array()
	var laps := PackedInt32Array()
	var times: Array[String] = []
	var reasons := {}
	for i in main.rivals.field.size():
		main.rivals.field[i].car.crashed.connect(func(reason: String) -> void: reasons[i] = reason)
		wrecks.append(0)
		laps.append(1)
		times.append("")
	var crashed := {}
	var player_crashes := 0
	var ticks := 0
	while main.state != Main.State.FINISHED and ticks < MAX_TICKS:
		ticks += 1
		await physics_frame
		if main.state == Main.State.REPLAY:
			player_crashes += 1
			print("player: %s at s=%.0f" % [main.crash_reason, main.progress])
			main._end_replay()
		for i in wrecks.size():
			var rival := main.rivals.field[i]
			if rival.car.has_crashed and not crashed.get(i, false):
				wrecks[i] += 1
				print("rival %d: %s at s=%.0f of %.0f, lateral %.1f, lap %d, %.0f km/h" % [i, reasons[i], rival.progress, rival.driver.track.length, rival.driver.here.lateral, rival.lap, rival.car.tick_velocity.length() * 3.6])
			crashed[i] = rival.car.has_crashed
			if rival.lap != laps[i]:
				laps[i] = rival.lap
				times[i] += " %.0f" % main.race_time
	print("%.0f s of race computed in %.0f s" % [main.race_time, (Time.get_ticks_msec() - begun) / 1000.0])
	var total := 0
	for i in wrecks.size():
		total += wrecks[i]
		print("rival %d: lap ends%s, %d wrecks" % [i, times[i], wrecks[i]])
	print("player: %.0f s, %s, %d crashes" % [main.race_time, main.hud.title, player_crashes])
	_check("the race ends", main.state == Main.State.FINISHED and main.hud.place >= 1)
	_check("rivals mostly stay on the road (%d wrecks)" % total, total <= 7)
	await _ticks(600)
	_check("no initials, back to the menu", main.state == Main.State.FINISHED and main._menu_page == "over")
	_check("no record from a race", main.settings.best_races[main.track.id] == best_race)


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
