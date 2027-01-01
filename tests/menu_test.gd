extends SceneTree
## Walks through the menus with simulated key presses, then checks pausing,
## skipping a replay, missing the loop, running out of time and the wheel state.
## Run: godot --headless --fixed-fps 60 --path . --script tests/menu_test.gd [-- --no-wheel]

var main: Main
var failures := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	root.add_child(main)
	_run()


func _run() -> void:
	await _ticks(30)
	var c := main.controls
	print("wheel connected=%s analog=%s steer=%.2f gas=%.2f brake=%.2f clutch=%.2f" % [c.wheel_connected, c.analog_wheel, c.steer, c.throttle, c.brake, c.clutch])
	_check("pedals idle", c.throttle == 0.0 and c.brake == 0.0 and c.clutch == 0.0)
	# From here on the wheel must neither interfere nor move.
	if c.wheel_connected:
		c._wheel.close()
		c._wheel = null
		c.wheel_connected = false
	main.settings.automatic = true
	_check("title menu", main._menu_page == "main")
	await _press(KEY_DOWN)
	await _press(KEY_DOWN)
	await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	_check("hall of fame opens from the title", main.state == Main.State.HALL and main.hall_screen.visible)
	await _press(KEY_ENTER)
	_check("and closes", main._menu_page == "main" and not main.hall_screen.visible)
	for i in 4:
		await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	_check("options open", main._menu_page == "options")
	var chase := main.settings.chase_camera
	await _press(KEY_RIGHT)
	_check("view toggles", main.settings.chase_camera != chase)
	await _press(KEY_UP)
	await _press(KEY_UP)
	await _press(KEY_RIGHT)
	_check("frame rate changes", main.settings.frame_rate == 1)
	_check("menus stay smooth", await _pictures(60) == 60)
	await _options()
	await _press(KEY_BACKSPACE)
	_check("back to title menu", main._menu_page == "main")
	main._open_menu("join")
	await _ticks(2)
	main.net.search(false) # Only the games below, not those of the real network.
	await _press(KEY_DOWN)
	_check("the address can be reached while searching", main._menu_items()[main._menu_index] == "ENTER IP ADDRESS")
	var game := { "name": "A", "race": false, "circuit": Circuits.PWNED, "players": 1, "open": true, "address": "", "seen": 0 }
	main.net.games = { 1: game, 2: game.duplicate() }
	await _ticks(5)
	_check("and stays selected when games appear", main._menu_items()[main._menu_index] == "ENTER IP ADDRESS")
	await _press(KEY_UP)
	await _press(KEY_UP)
	_check("two games that look the same can both be selected", main._menu_index == 0)
	await _press(KEY_DOWN)
	_check("going down too", main._menu_index == 1)
	main.net.games.clear()
	main._open_menu("main")
	await _press(KEY_ENTER)
	_check("credit sound plays", main.sfx._credit.playing)
	_check("transmission screen", main.state == Main.State.TRANSMISSION and main.transmission.visible and not main.transmission.stick)
	var screen := main.transmission
	var middle := (TransmissionScreen.AUTO_X + TransmissionScreen.STICK_X) * 0.5
	_check("arrow starts in the middle", absf(screen.arrow_x() - middle) < 1.0)
	_key(KEY_RIGHT, true)
	var last := screen.arrow_x()
	var step := 0.0
	for i in 60:
		await process_frame
		step = maxf(step, absf(screen.arrow_x() - last))
		last = screen.arrow_x()
	_key(KEY_RIGHT, false)
	_check("arrow glides to stick (largest step %.0f)" % step, step < 40.0 and absf(last - TransmissionScreen.STICK_X) < 1.0)
	_check("right selects stick", screen.stick)
	await _ticks(120)
	_check("choice stays once the wheel is centred", screen.stick and absf(screen.arrow_x() - middle) < 1.0)
	_check("neutral lit", screen.lit_slot() == TransmissionScreen.NEUTRAL_SLOT)
	for gear: int in [1, 2, 3, 4]:
		screen.lever_gear = gear
		_check("gear %d lit" % gear, screen.lit_slot() == gear - 1)
	await _press(KEY_ESCAPE)
	_check("escape returns to the title", main.state == Main.State.TITLE and not main.transmission.visible)
	await _press(KEY_ENTER)
	await _press(KEY_RIGHT)
	await _press(KEY_ENTER)
	_check("race starts with stick", main.state == Main.State.COUNTDOWN and not main.settings.automatic and main.car.gear == 0)
	await process_frame
	var shown := await _pictures(120) # Two seconds with --fixed-fps 60.
	_check("arcade frame rate (%d pictures in 2 s)" % shown, absi(shown - 30) <= 1)
	main.settings.frame_rate = 0
	await process_frame
	_check("modern frame rate", await _pictures(60) == 60)
	main.go_to_title()
	await _press(KEY_ENTER)
	await _press(KEY_LEFT)
	_check("left selects auto", not main.transmission.stick)
	_check("auto without a lever: D lit", screen.lit_slot() == 0)
	screen.has_lever = true
	screen.lever_gear = 0
	_check("auto, lever in N: N lit", screen.lit_slot() == TransmissionScreen.NEUTRAL_SLOT)
	screen.lever_gear = 3
	_check("auto, lever in third: that D lit", screen.lit_slot() == 2)
	await _ticks(1260)
	_check("race starts", main.state == Main.State.COUNTDOWN)
	await _ticks(480)
	_check("countdown ends", main.state == Main.State.RACING)
	await _press(KEY_ESCAPE)
	var frozen := main.time_left
	await _ticks(60)
	_check("paused clock", main.paused and is_equal_approx(main.time_left, frozen))
	await _press(KEY_ENTER)
	_check("resumed", not main.paused and main.state == Main.State.RACING)
	_key(KEY_UP, true)
	await _ticks(240)
	_key(KEY_UP, false)
	_check("throttle key drives (%.0f km/h)" % (main.car.speed * 3.6), main.car.speed > 10.0)

	await _press(KEY_R)
	_check("a reset waits for the key", main.car.stalled and main.hud.prompt == "TURN KEY TO START")
	await _press(KEY_ENTER)
	await _ticks(120)
	_check("the key starts the engine", not main.car.stalled)

	main.car._crash("TEST")
	await _ticks(2)
	_check("a crash shakes the gamepad", main.controls.rumble.y > 0.8)
	_check("crash cracks the windshield, without text", main.state == Main.State.CRASHED and main.windshield.visible and main.hud.title == "" and main.hud.subtitle == "")
	await _ticks(400)
	_check("replay runs, jingle plays", main.state == Main.State.REPLAY and main.sfx._jingle.playing and not main.windshield.visible)
	_check("a pwned sound plays", main.sfx._pwned.playing and main.sfx._pwned.stream in Sfx.PWNED)
	main.replay.start(1.0) # Again, to watch the impact itself.
	var early := main.replay.explosion.active
	for i in 1200:
		if main.replay.explosion.active:
			break
		await _ticks(1)
	_check("the car explodes at the impact, not before", not early and main.replay._impact_sent and main.replay.explosion.active and main.car.visual.get_child(0).material_override != null)
	await _press(KEY_ENTER)
	_check("fire is out after the replay", not main.replay.explosion.visible and main.car.visual.get_child(0).material_override == null and not main.sfx._blast.playing)
	_check("replay skipped, back in the race", main.state == Main.State.RACING and not main.car.has_crashed and not main.sfx._jingle.playing)

	# Sit on the grass next to the loop.
	main.progress = main.track.loop_start - 10.0
	main._place_car(main.progress)
	var beside := main.track.frame_at(main.track.loop_start) * Vector3(30, 0.6, 0)
	main.car.place(Transform3D(Basis.IDENTITY, beside), 0.0)
	await _ticks(60)
	_check("missing the loop is reported", main.hud._message.begins_with("TAKE THE LOOP!"))
	await _ticks(640)
	_check("missing the loop puts the car back before it", main.progress < main.track.loop_start - 100.0)

	# Drive off the side of the loop: the accident must be seen, not cut short by a countdown.
	main.time_left = 60.0
	main.progress = main.track.loop_start - 5.0
	main._place_car(main.progress)
	main.car.linear_velocity = -main.car.global_basis.z * 28.0
	main.car.driver_override = { steer = 0.0, throttle = 1.0, brake = 0.0 }
	main.hud.notify("", Color.WHITE)
	var nagged := false
	var fell := false
	for i in 1200:
		if main.state != Main.State.RACING:
			break
		if main.progress > main.track.loop_start + 22.0:
			main.car.driver_override = { steer = 1.0, throttle = 1.0, brake = 0.0 }
		fell = fell or main._fell_from_loop and main.car.grounded_wheels == 0
		nagged = nagged or main.hud._message.begins_with("TAKE THE LOOP!")
		await _ticks(1)
	_check("falling from the loop ends in a crash, without a countdown", fell and not nagged and main.state == Main.State.CRASHED)
	main.car.driver_override = {}
	main.respawn()

	main.time_left = 0.3
	await _ticks(120)
	_check("time up", main.state == Main.State.GAME_OVER)
	await _ticks(600)
	_check("game over menu", main._menu_page == "over")
	await _konami()
	print("FAILURES: %d" % failures)
	quit(failures)


## Each line changes its own setting, and stops at its limits.
func _options() -> void:
	var settings := main.settings
	settings.wind_volume = 1.0 # Muted by default: it could not go down.
	var labels := {
		"BOTS": "bot_count", "BOT DIFFICULTY": "bot_difficulty", "STICK SENSITIVITY": "stick_sensitivity", "GAMEPAD VIBRATION": "pad_vibration",
		"ENGINE VOLUME": "engine_volume", "WIND VOLUME": "wind_volume",
	}
	for label: String in labels:
		var line := -1
		for i in main._menu_items().size():
			line = i if main._menu_items()[i].contains(label) else line
		main._menu_index = line
		var before: float = settings.get(labels[label])
		await _press(KEY_LEFT)
		_check("%s goes down" % label, line >= 0 and settings.get(labels[label]) < before)
		await _press(KEY_RIGHT)
		_check("%s comes back" % label, is_equal_approx(settings.get(labels[label]), before))
	settings.bot_difficulty = Rivals.LEVELS
	main._change_option(&"difficulty", 1)
	_check("difficulty goes round", settings.bot_difficulty == 1)
	settings.bot_difficulty = Rivals.NORMAL
	main._change_option(&"bots", 1)
	_check("number of bots goes round", settings.bot_count == 1)
	settings.bot_count = Rivals.COUNT
	for i in 30:
		main._change_option(&"stick", 1)
	_check("sensitivity stops at its limit", settings.stick_sensitivity == Settings.STICK_RANGE.y)
	var controls := main.controls
	_check("stick: half way steers half way, full gives full lock", is_equal_approx(controls.stick_curve(0.5), 0.5) and is_equal_approx(controls.stick_curve(-1.0), -1.0))
	settings.stick_sensitivity = 1.0
	_check("stick: usual curve at 100%", is_equal_approx(controls.stick_curve(-0.5), -0.25))
	settings.engine_volume = 0.0
	settings.wind_volume = 0.0
	main._apply_volumes()
	main.sfx.update_car(5000.0, 1.0, 0.0, 50.0, false)
	_check("engine and wind can be muted", main.sfx._engine.volume_db < -70.0 and main.sfx._wind.volume_db < -70.0)
	settings.engine_volume = 1.0
	settings.wind_volume = 1.0
	main._apply_volumes()
	main.sfx.update_car(5000.0, 1.0, 0.0, 50.0, false)
	_check("and are as loud as before at 100%", is_equal_approx(main.sfx._engine.volume_db, -11.0) and main.sfx._wind.volume_db > -8.0)
	main.sfx.silence_car()
	main._menu_index = 0


func _konami() -> void:
	var code: Array[Key] = [KEY_UP, KEY_UP, KEY_DOWN, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_LEFT, KEY_RIGHT, KEY_BACKSPACE, KEY_ENTER]
	main.go_to_title()
	for key in code.slice(2): # Without the first two.
		await _press(key)
	_check("half the code gives nothing", not main.infinite_time)
	main.go_to_title()
	await _press(KEY_DOWN)
	for key in code:
		await _press(key)
	_check("nor does the code on RACE", main.mode == Main.Mode.RACE and not main.infinite_time)
	main.go_to_title()
	await _press(KEY_UP) # A press too many before it does not matter.
	await _press(KEY_DOWN)
	for key in code:
		await _press(key)
	_check("the Konami code opens a time trial without limit", main.state == Main.State.TRANSMISSION and main.mode == Main.Mode.TIME_TRIAL and main.infinite_time)
	_check("with the tune instead of the credit sound", main.sfx._credit.playing and main.sfx._credit.stream == main.sfx._credit_tune)
	main.start_race()
	main._set_state(Main.State.RACING)
	main.car.engine_on = true
	main.time_left = 0.1
	await _ticks(120)
	_check("time never runs out", main.state == Main.State.RACING and main.hud.infinite_time and main.race_time > 0.5)
	main.start_race()
	_check("kept when racing again", main.infinite_time)
	_check("the font has the infinity sign", Hud.SERIF.has_char("∞".unicode_at(0)))
	main.go_to_title()
	await _press(KEY_ENTER)
	_check("forgotten at the title screen", main.state == Main.State.TRANSMISSION and not main.infinite_time and main.sfx._credit.stream == Sfx.CREDIT)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)


func _press(key: Key) -> void:
	_key(key, true)
	await _ticks(6)
	_key(key, false)
	await _ticks(6)


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1


## Number of loops, out of `loops`, that draw a picture.
func _pictures(loops: int) -> int:
	var count := 0
	for i in loops:
		await process_frame
		count += int(RenderingServer.render_loop_enabled)
	return count
