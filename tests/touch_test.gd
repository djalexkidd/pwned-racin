extends SceneTree
## Plays with fingers on the screen: menus, transmission, pedals, steering, tilt, stick gearbox, initials,
## and the buttons hidden while a gamepad is connected.
## Run: godot --headless --fixed-fps 60 --path . --script tests/touch_test.gd -- --no-wheel --touch [--out=DIR]
## With --out (needs a display), saves a picture of each screen.

var main: Main
var touch: TouchControls
var failures := 0
var out := ""


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			out = argument.trim_prefix("--out=")
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	root.add_child(main)
	_run()


func _run() -> void:
	if out == "":
		root.size = Vector2i(1600, 720) # Square without a display.
	await _ticks(20)
	touch = main.touch
	var c := main.controls
	if Input.get_connected_joypads().any(c._is_gamepad):
		print("Unplug the gamepad first.")
		quit(1)
		return
	_check("buttons shown without a gamepad", touch.shown)
	await _picture("title")
	await _tap_line("OPTIONS")
	_check("options", main._menu_page == "options")
	_check("nothing about the wheel", not "".join(main._menu_items()).contains("WHEEL") and not "".join(main._menu_items()).contains("FORCE"))
	var volume := main.settings.volume
	await _tap_line("< VOLUME", -1)
	_check("left half lowers", main.settings.volume < volume)
	await _tap_line("< VOLUME", 1)
	_check("right half raises", is_equal_approx(main.settings.volume, volume))
	await _picture("options")
	await _tap_line("CONTROLS")
	await _tap_line("< PHONE VIBRATION", -1)
	_check("phone vibration", is_equal_approx(main.settings.phone_vibration, 0.6))
	await _picture("controls")
	await _tap_line("BACK")
	_check("back to the options", main._menu_page == "options")
	await _tap_line("BACK")
	await _tap_line("HALL OF FAME")
	var circuit := main.hall_screen.circuit
	await _tap(&"right")
	_check("hall: next circuit", main.hall_screen.circuit != circuit)
	await _picture("hall")
	await _tap(&"back")
	_check("hall: back", main._menu_page == "main")

	await _tap_line("TIME TRIAL")
	_check("transmission", main.state == Main.State.TRANSMISSION)
	await _tap(&"right")
	_check("STICK", main.transmission.stick)
	await _tap(&"left")
	_check("AUTO", not main.transmission.stick)
	await _tap(&"down")
	_check("another circuit", main.transmission.circuit != Circuits.PWNED)
	await _tap(&"up")
	await _tap(&"reset")
	_check("reverse", Circuits.is_reverse(main.transmission.circuit))
	await _tap(&"reset")
	await _picture("choice")
	await _tap(&"ignition")
	_check("start", main.state == Main.State.COUNTDOWN)
	await _until_racing()

	var gas := touch._pedal(TouchControls.GAS)
	_finger(0, gas.position + Vector2(60, 30))
	await _ticks(180)
	_check("gas (%d km/h)" % (main.car.speed * 3.6), c.throttle == 1.0 and main.car.speed > 7.0)
	_finger(1, Vector2(300, 500))
	_drag(1, Vector2(300 + TouchControls.SLIDE, 500))
	await _ticks(2)
	_check("full lock to the right", is_equal_approx(c.steer, 1.0) and c.throttle == 1.0)
	_drag(1, Vector2(600, 500))
	_drag(1, Vector2(600 - TouchControls.SLIDE, 500))
	await _ticks(2)
	_check("centred again without a dead travel", absf(c.steer) < 0.01)
	_drag(1, Vector2(600 - TouchControls.SLIDE * 1.5, 500))
	await _ticks(2)
	_check("half to the left", c.steer < -0.2 and c.steer > -0.6)
	await _picture("race")
	_lift(1)
	_drag(0, touch._pedal(TouchControls.BRAKE).get_center())
	await _ticks(2)
	_check("the thumb slides to the brake", c.brake > 0.5 and c.throttle == 0.0 and c.steer == 0.0)
	_lift(0)
	await _ticks(2)
	_check("released", c.brake == 0.0)
	c.set_rumble(0.0, 1.0)
	_check("a jolt shakes the phone", c.phone_shake > 0.5)
	main.settings.phone_vibration = 0.0
	main.car.linear_velocity = Vector3.ZERO
	await _ticks(20)
	c.set_rumble(0.0, 1.0)
	_check("not when turned off", c.phone_shake == 0.0)
	await _tap(&"pause")
	_check("pause", main.paused)
	await _picture("pause")
	await _tap_line("RESUME")
	_check("resume", not main.paused)

	await _tap(&"reset")
	await _ticks(20)
	_check("reset stops the engine", main.car.stalled)
	await _picture("key")
	await _tap(&"ignition")
	await _ticks(200)
	_check("key", not main.car.stalled)

	main.settings.tilt_steering = true
	await _ticks(2)
	_check("brake under the left thumb", touch._pedal(TouchControls.BRAKE).position.x < 100.0)
	_check("tilt: level", TouchControls.tilt_steer(Vector3(0, -9.8, 0), 35.0) == 0.0)
	_check("tilt: right side down", TouchControls.tilt_steer(Vector3(0, -9.8, 0).rotated(Vector3.BACK, deg_to_rad(20)), 40.0) > 0.45)
	_check("tilt: laid back", TouchControls.tilt_steer(Vector3(0, -6.9, -6.9), 35.0) == 0.0)
	_check("tilt: no sensor", TouchControls.tilt_steer(Vector3.ZERO, 35.0) == 0.0)
	await _picture("tilt")
	main.settings.tilt_steering = false

	# Stick: the buttons work the clutch.
	main.settings.automatic = false
	main.start_race()
	await _until_racing()
	await _tap(&"shift_up")
	await _ticks(30)
	_check("first gear without grinding", main.car.gear == 1)
	_finger(0, touch._pedal(TouchControls.GAS).position + Vector2(60, 30))
	await _ticks(300)
	_check("pulls away (%d km/h)" % (main.car.speed * 3.6), main.car.speed > 8.0 and not main.car.stalled)
	await _picture("stick")
	await _tap(&"shift_up")
	await _ticks(30)
	_check("second gear", main.car.gear == 2)
	_lift(0)
	main.settings.automatic = true

	main._set_state(Main.State.NAME_ENTRY)
	main.hall_screen.start_entry(Circuits.PWNED, true, 200.0, 1000, 0)
	await _ticks(4)
	await _picture("initials")
	for index: int in [1, 26, 25, 0]: # B, DEL, Z, A
		await _tap_key(index)
	_check("initials", main.hall_screen.letters == "ZA")
	main._open_text_entry(false)
	await _ticks(4)
	for letter in "A1 B":
		await _tap_key(touch.keys.find(letter))
	_check("name", main.text_entry.text == "A1 B")
	await _picture("name")
	await _tap(&"back")
	_check("delete", main.text_entry.text == "A1 ")
	await _tap(&"pause")
	_check("cancel", main._menu_page == "network")

	touch.shown = false
	_finger(0, Vector2(300, 500))
	_check("no button reacts behind a gamepad", not touch.is_down(TouchControls.STEER))
	_lift(0)
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _until_racing() -> void:
	while main.state != Main.State.RACING:
		await _ticks(5)


func _tap_line(text: String, side := 1) -> void:
	await _ticks(4)
	await process_frame
	for i in main.hud.menu.size():
		if main.hud.menu[i].begins_with(text):
			var box := main.hud._menu_box
			await _tap_at(Vector2(box.get_center().x + side * 100.0, box.position.y + box.size.y * (i + 0.5) / main.hud.menu.size()))
			return
	_check("line " + text, false)


func _tap(id: StringName) -> void:
	await _ticks(2)
	await _tap_at(touch._buttons()[id].get_center())


func _tap_key(index: int) -> void:
	await _tap_at(touch._key_area(index).get_center())


func _tap_at(at: Vector2) -> void:
	_finger(5, at)
	await _ticks(2)
	_lift(5)
	await _ticks(24)


func _finger(index: int, at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = true
	touch._input(event)


func _drag(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	touch._input(event)


func _lift(index: int) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	touch._input(event)


func _picture(label: String) -> void:
	if out == "":
		return
	await _ticks(4)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [out, label])


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _check(what: String, passed: bool) -> void:
	print("%s   %s" % ["ok" if passed else "FAIL", what])
	failures += int(not passed)
