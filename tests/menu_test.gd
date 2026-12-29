extends SceneTree
## Walks through the menus with simulated key presses, then checks pausing,
## skipping a replay, missing the loop, running out of time and the wheel state.
## Run: godot --headless --fixed-fps 60 --path . --script tests/menu_test.gd [-- --no-wheel]

var main: Main
var failures := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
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
	await _press(KEY_ENTER)
	_check("hall of fame opens from the title", main.state == Main.State.HALL and main.hall_screen.visible)
	await _press(KEY_ENTER)
	_check("and closes", main._menu_page == "main" and not main.hall_screen.visible)
	await _press(KEY_DOWN)
	await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	_check("options open", main._menu_page == "options")
	var chase := main.settings.chase_camera
	await _press(KEY_RIGHT)
	_check("view toggles", main.settings.chase_camera != chase)
	await _press(KEY_BACKSPACE)
	_check("back to title menu", main._menu_page == "main")
	await _press(KEY_ENTER)
	_check("credit sound plays", main.sfx._credit.playing)
	_check("transmission screen", main.state == Main.State.TRANSMISSION and main.transmission.visible and not main.transmission.stick)
	await _press(KEY_RIGHT)
	_check("right selects stick", main.transmission.stick)
	await _ticks(120)
	_check("choice stays once the wheel is centred", main.transmission.stick)
	await _press(KEY_ESCAPE)
	_check("escape returns to the title", main.state == Main.State.TITLE and not main.transmission.visible)
	await _press(KEY_ENTER)
	await _press(KEY_RIGHT)
	await _press(KEY_ENTER)
	_check("race starts with stick", main.state == Main.State.COUNTDOWN and not main.settings.automatic and main.car.gear == 0)
	main.go_to_title()
	await _press(KEY_ENTER)
	await _press(KEY_LEFT)
	_check("left selects auto", not main.transmission.stick)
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

	main.car._crash("TEST")
	_check("crash cracks the windshield, without text", main.state == Main.State.CRASHED and main.windshield.visible and main.hud.title == "" and main.hud.subtitle == "")
	await _ticks(400)
	_check("replay runs, jingle plays", main.state == Main.State.REPLAY and main.sfx._jingle.playing and not main.windshield.visible)
	await _ticks(560)
	_check("a pwned sound plays", main.sfx._pwned.playing and main.sfx._pwned.stream in Sfx.PWNED)
	await _press(KEY_ENTER)
	_check("replay skipped, back in the race", main.state == Main.State.RACING and not main.car.has_crashed and not main.sfx._jingle.playing)

	# Sit on the detour next to the loop.
	main.progress = main.track.loop_start - 10.0
	main._place_car(main.progress)
	var beside := main.track.bypass_points[45] + Vector3(0, 0.6, 0)
	main.car.place(Transform3D(Basis.IDENTITY, beside), 0.0)
	await _ticks(700)
	_check("missing the loop puts the car back before it", main.progress < main.track.loop_start - 100.0)

	main.time_left = 0.3
	await _ticks(120)
	_check("time up", main.state == Main.State.GAME_OVER)
	await _ticks(600)
	_check("game over menu", main._menu_page == "over")
	print("FAILURES: %d" % failures)
	quit(failures)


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
