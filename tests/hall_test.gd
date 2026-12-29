extends SceneTree
## Checks the hall of fame: ranking, separate tables, saving, initials entry
## with a simulated wheel, throttle and keys. Uses its own save file.
## Run: godot --headless --fixed-fps 60 --path . --script tests/hall_test.gd -- --no-wheel

const TEST_PATH := "user://hall_test.cfg"

var main: Main
var c: Controls
var failures := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	main.hall.path = TEST_PATH
	root.add_child(main)
	_run()


func _run() -> void:
	await physics_frame
	c = main.controls
	c.set_physics_process(false)
	main.hall.persistent = true
	var hall := main.hall
	for i in 12:
		hall.add(Circuits.PWNED, true, "AAA", 300.0 + i, 1000 * i)
	_check("table keeps the ten best", hall.tables.auto.size() == 10 and hall.tables.auto[9].time == 309.0)
	_check("tables are separate", hall.tables.stick.is_empty())
	_check("circuits too", hall.tables.harddrivin_auto.is_empty() and hall.tables.harddrivin_stick.is_empty())
	_check("slow race does not qualify", hall.rank_of(Circuits.PWNED, true, 400.0, 99999) == -1 and hall.rank_of(Circuits.PWNED, false, 400.0, 0) == 0)
	_check("score breaks ties", hall.rank_of(Circuits.PWNED, true, 300.0, 5) == 0 and hall.rank_of(Circuits.PWNED, true, 301.0, 5) == 2)

	await _finish(true, 302.5)
	_check("initials screen stands alone", main._menu_page == "" and main.hud.menu.is_empty() and not main.hud.show_dash and main.hud.title == "")
	_check("good race asks for initials", main.state == Main.State.NAME_ENTRY and main.hall_screen.rank == 3)
	# Wheel resting far from its centre, throttle still down from the race.
	c.analog_wheel = true
	c.wheel_degrees = 170.0
	c.throttle = 1.0
	main.hall_screen.start_entry(Circuits.PWNED, true, main.race_time, main._shown_score(), 3)
	await _ticks(10)
	_check("throttle held since the race does nothing", main.hall_screen.letters == "")
	c.throttle = 0.0
	await _ticks(4)
	await _turn(HallScreen.NOTCH * 15.0) # A to P.
	await _gas()
	_check("wheel and throttle enter P", main.hall_screen.letters == "P")
	await _turn(HallScreen.NOTCH * 7.0) # P to W.
	c._pressed[&"ignition"] = true
	await _ticks(4)
	_check("wheel and key enter W", main.hall_screen.letters == "PW")
	c._pressed[&"back"] = true
	await _ticks(4)
	_check("back erases", main.hall_screen.letters == "P" and main.hall_screen.current == 22)
	await _gas()
	await _turn(-HallScreen.NOTCH * 23.0) # W back past A to Z.
	_check("letters wrap around", HallScreen.ALPHABET[main.hall_screen.current] == "Z")
	c.wheel_degrees += HallScreen.NOTCH * 0.4
	await _ticks(4)
	_check("notch force resists (%.2f)" % main.hall_screen.notch_force(), main.hall_screen.notch_force() < -0.05 and HallScreen.ALPHABET[main.hall_screen.current] == "Z")
	await _gas()
	_check("hall of fame shown after the initials", main.state == Main.State.HALL and main.hall_screen.visible and not main.hall_screen.entering and main.hall_screen.rank == 3)
	await _ticks(60)
	_check("it stays until a button is pressed", main.state == Main.State.HALL)
	c._pressed[&"accept"] = true
	await _ticks(4)
	_check("then back to the main menu", main.state == Main.State.TITLE and main._menu_page == "main" and not main.hall_screen.visible)
	_check("race is in the table", hall.tables.auto[3].name == "PWZ")
	_check("time and score saved", is_equal_approx(hall.tables.auto[3].time, 302.5) and hall.tables.auto[3].score == main._shown_score())

	c.analog_wheel = false
	await _finish(false, 280.0)
	c._held[&"right"] = true
	await _ticks(2)
	c._held.clear()
	await _ticks(4)
	_check("one tap moves one letter", main.hall_screen.current == 1)
	for i in 3:
		await _gas()
	_check("stick table filled", hall.tables.stick.size() == 1 and hall.tables.stick[0].name == "BBB")

	await _finish(true, 500.0)
	_check("race out of the top ten goes to the end menu", main.state == Main.State.FINISHED and main._menu_page == "over")

	main.settings.circuit = Circuits.HARD_DRIVIN
	await _finish(true, 500.0)
	_check("the other circuit has its own ranking", main.state == Main.State.NAME_ENTRY and main.hall_screen.rank == 0)
	for i in 3:
		await _gas()
	_check("and its own table", hall.tables.harddrivin_auto.size() == 1 and hall.tables.auto.size() == 10 and hall.tables.stick.size() == 1)
	_check("which is shown", main.state == Main.State.HALL and main.hall_screen.circuit == Circuits.HARD_DRIVIN)
	c._pressed[&"right"] = true
	await _ticks(4)
	_check("right shows the next circuit", main.hall_screen.circuit == Circuits.AUTOCROSS)
	for circuit in Circuits.IDS.size() - 2:
		c._pressed[&"right"] = true
		await _ticks(4)
	_check("and then the first one again", main.hall_screen.circuit == Circuits.PWNED)

	var reloaded := HallOfFame.new()
	reloaded.path = TEST_PATH
	reloaded.load_from_disk()
	_check("survives a restart", reloaded.tables == hall.tables)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	print("FAILURES: %d" % failures)
	quit(failures)


func _finish(automatic: bool, time: float) -> void:
	main.start_race()
	main.settings.automatic = automatic
	main.race_time = time
	main.score = 25187.0
	main.time_left = 10.0
	main._finish_race()
	await _ticks(520)


func _turn(degrees: float) -> void:
	for i in 60:
		c.wheel_degrees += degrees / 60.0
		await physics_frame
	await _ticks(4)


func _gas() -> void:
	c.throttle = 1.0
	await _ticks(4)
	c.throttle = 0.0
	await _ticks(4)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
