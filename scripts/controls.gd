class_name Controls
extends Node
## Merges the force feedback wheel, a gamepad and the keyboard into one state.
## The wheel is read directly through the RacingWheel extension, or WebWheel in a browser.

# Axes numbered like Linux evdev, on every system.
const AXIS_STEER := 0
const HAT_X := 16
const HAT_Y := 17

## Layout of the Logitech wheels, that of the G29. Buttons are counted from 0.
const LOGITECH := {
	gas = 2, brake = 5, clutch = 1,
	buttons = {
		0: [&"accept"], # Cross
		1: [&"handbrake"], # Square
		2: [&"back"], # Circle
		3: [&"camera"], # Triangle
		4: [&"shift_up"], # Right paddle
		5: [&"shift_down"], # Left paddle
		8: [&"reset"], # Share
		9: [&"pause"], # Options
		# Ignition key: the Enter button in the middle of the red dial. It is number 24
		# when counting from 1; number 24 counting from 0 is accepted as well.
		23: [&"accept", &"ignition"],
		24: [&"ignition"],
	},
	# H-pattern shifter: button to gear, -1 is reverse.
	gears = { 12: 1, 13: 2, 14: 3, 15: 4, 16: 4, 17: 4, 18: -1 },
	key_name = "RED DIAL", reset_name = "SHARE",
	menu_help = "D-pad + X",
}
## Microsoft SideWinder Force Feedback Wheel: two pedals, no D-pad, two columns of three buttons.
## A button that does something in the menus and something else on the road has two actions.
const SIDEWINDER := {
	gas = 1, brake = 5, clutch = -1,
	buttons = {
		0: [&"accept", &"ignition"], # A, right column from the top
		1: [&"reset", &"back"], # B
		2: [&"pause"], # C
		3: [&"camera", &"up"], # X, left column from the top
		4: [&"clutch"], # Y
		5: [&"handbrake", &"down"], # Z
		6: [&"shift_down", &"left"], # Left paddle
		7: [&"shift_up", &"right"], # Right paddle
	},
	gears = {},
	key_name = "BUTTON A", reset_name = "BUTTON B",
	menu_help = "X / Z, paddles, A",
}
## Layouts by USB ids (vendor << 16 | product), LOGITECH for the others.
const LAYOUTS := { 0x045e0034: SIDEWINDER }

const KEYS := {
	KEY_ENTER: &"accept", KEY_KP_ENTER: &"accept", KEY_SPACE: &"handbrake", KEY_ESCAPE: &"pause",
	KEY_BACKSPACE: &"back", KEY_C: &"camera", KEY_R: &"reset", KEY_E: &"shift_up", KEY_Q: &"shift_down",
	KEY_UP: &"up", KEY_DOWN: &"down", KEY_LEFT: &"left", KEY_RIGHT: &"right",
}
const PAD_BUTTONS := {
	JOY_BUTTON_A: &"accept", JOY_BUTTON_B: &"back", JOY_BUTTON_X: &"handbrake", JOY_BUTTON_Y: &"camera",
	JOY_BUTTON_START: &"pause", JOY_BUTTON_BACK: &"reset",
	JOY_BUTTON_RIGHT_SHOULDER: &"shift_up", JOY_BUTTON_LEFT_SHOULDER: &"shift_down",
	JOY_BUTTON_DPAD_UP: &"up", JOY_BUTTON_DPAD_DOWN: &"down",
	JOY_BUTTON_DPAD_LEFT: &"left", JOY_BUTTON_DPAD_RIGHT: &"right",
}

## Steering with the arrows, in full locks per second: turning in, then coming back to the centre.
const KEY_TURN_RATE := 3.5
const KEY_RETURN_RATE := 8.0
## Stick and trigger travel ignored, for worn gamepads.
const PAD_DEAD_ZONE := 0.12
## Physics ticks between two orders to the motors of the gamepad, and how long each lasts (seconds):
## the rumble dies by itself when nobody refreshes it.
const RUMBLE_EVERY := 6
const RUMBLE_TIME := 0.15

var settings: Settings
## -1 (left) to 1 (right).
var steer := 0.0
var throttle := 0.0
var brake := 0.0
var clutch := 0.0
var handbrake := false
## Gear held in the H-pattern shifter, 0 when none is.
var shifter_gear := 0
## The lever position decides the gear, its middle being neutral. True from the
## first report of the wheel, as a lever left in neutral cannot be told from a
## missing one. A paddle press turns it off, until the lever is used again.
var has_shifter := false
## True when steering comes from a real wheel, which needs no smoothing.
var analog_wheel := false
var wheel_connected := false
## Degrees the connected wheel can turn, lock to lock.
var wheel_travel := 900.0
## Where its pedals and buttons are: LOGITECH or SIDEWINDER.
var layout: Dictionary = LOGITECH
## Steering speed of the physical wheel, in full steering ranges per second.
var wheel_speed := 0.0
## How far the wheel is turned past full lock, signed.
var overturn := 0.0
## Real angle of the wheel, in degrees from its centre.
var wheel_degrees := 0.0
## Gamepad stick only, -1 to 1.
var pad_steer := 0.0
## True while the arrows drive, until the stick, a trigger or a wheel takes over.
var keyboard_driving := true
## Gamepad that drives, which is the one to shake, or -1.
var active_pad := -1
## Last strength asked of its light and heavy motors, 0 to 1, before the setting.
var rumble := Vector2.ZERO

var _rumbling := false
var _wheel: RefCounted
var _wheel_enabled := true
var _wheel_seen := false
var _raw_steer := 0.0
var _held := {}
var _previous := {}
var _pressed := {}
var _key_steer := 0.0
var _key_clutch := 0.0
var _keyboard_muted := false
var _keyboard_returning := false
## False while another window has the keyboard.
var focused := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -10
	_wheel_enabled = not OS.get_cmdline_user_args().has("--no-wheel")
	if _wheel_enabled and ClassDB.class_exists(&"RacingWheel"):
		_wheel = ClassDB.instantiate(&"RacingWheel")
	elif _wheel_enabled and WebWheel.supported():
		_wheel = WebWheel.new()
	elif _wheel_enabled and not OS.has_feature("web"):
		push_warning("RacingWheel extension missing: run addons/racing_wheel/build.sh to use a wheel.")
	_connect_wheel()


func _exit_tree() -> void:
	if _wheel:
		_wheel.close()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		focused = false
		release_wheel()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		focused = true


## True when the browser can give access to a wheel, but has not yet.
func can_request_wheel() -> bool:
	return _wheel is WebWheel and not wheel_connected


## Lets the player pick the wheel in the browser.
func request_wheel() -> void:
	_wheel.request()


## True when force feedback is possible here, with or without a wheel.
func has_force_feedback() -> bool:
	return _wheel != null or ClassDB.class_exists(&"RacingWheel")


## Only called at startup: a wheel plugged in later needs a restart of the game. Except in a browser,
## where it comes when the player allows it.
func _connect_wheel() -> void:
	wheel_connected = _wheel != null and _wheel.open()
	if wheel_connected:
		layout = LAYOUTS.get(_wheel.get_product(), LOGITECH)
		wheel_travel = _wheel.get_travel()


## Degrees that give full steering: the option, or less if the wheel cannot turn that far.
func steering_range() -> float:
	return minf(settings.wheel_rotation, wheel_travel)


func _physics_process(delta: float) -> void:
	_held.clear()
	analog_wheel = false
	shifter_gear = 0
	_check_keyboard()
	var clutch_held := not _keyboard_muted and Input.is_physical_key_pressed(KEY_SHIFT)
	overturn = 0.0
	pad_steer = 0.0
	wheel_speed = wheel_speed if wheel_connected else 0.0
	var gas := 0.0
	var stop := 0.0

	_read_keyboard(delta)
	steer = _key_steer
	if _key(KEY_UP) or _key(KEY_W):
		gas = 1.0
	if _key(KEY_DOWN) or _key(KEY_S):
		stop = 1.0
	if gas > 0.0 or stop > 0.0 or _key(KEY_LEFT) or _key(KEY_RIGHT) or _key(KEY_A) or _key(KEY_D):
		keyboard_driving = true
		active_pad = -1

	if _held.has(&"accept"):
		_held[&"ignition"] = true # Enter.

	for pad in Input.get_connected_joypads():
		if not Input.is_joy_known(pad) or _is_wheel_name(Input.get_joy_name(pad)):
			continue
		for button: int in PAD_BUTTONS:
			if Input.is_joy_button_pressed(pad, button):
				_held[PAD_BUTTONS[button]] = true
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_A):
			_held[&"ignition"] = true
		clutch_held = clutch_held or Input.is_joy_button_pressed(pad, JOY_BUTTON_A)
		var x := Input.get_joy_axis(pad, JOY_AXIS_LEFT_X)
		var right := Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT)
		var left := Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT)
		if absf(x) > PAD_DEAD_ZONE:
			pad_steer = signf(x) * (absf(x) - PAD_DEAD_ZONE) / (1.0 - PAD_DEAD_ZONE)
			steer = stick_curve(pad_steer)
		gas = maxf(gas, right)
		stop = maxf(stop, left)
		if maxf(absf(x), maxf(right, left)) > PAD_DEAD_ZONE:
			keyboard_driving = false
			active_pad = pad

	if can_request_wheel():
		_connect_wheel()
	if wheel_connected:
		wheel_connected = _wheel.poll()
		if not wheel_connected:
			has_shifter = false # Unplugged: do not stay stuck in neutral.
	if wheel_connected and _wheel.has_report() and focused:
		analog_wheel = true
		keyboard_driving = false
		active_pad = -1
		_read_wheel(delta)
		gas = maxf(gas, _pedal(layout.gas))
		stop = maxf(stop, _pedal(layout.brake))
		clutch_held = clutch_held or _held.has(&"clutch")

	# A button goes down at once but comes up gently, so that pulling away is possible.
	_key_clutch = move_toward(_key_clutch, float(clutch_held), (12.0 if clutch_held else 1.8) * delta)
	clutch = maxf(_key_clutch, _pedal(layout.clutch)) if analog_wheel else _key_clutch

	throttle = gas
	brake = stop
	handbrake = _held.has(&"handbrake")
	for action: StringName in _held:
		if not _previous.has(action):
			_pressed[action] = true
	_previous = _held.duplicate()


## True once per press of a button.
func take(action: StringName) -> bool:
	return _pressed.erase(action)


## True for as long as a button is down.
func is_held(action: StringName) -> bool:
	return _held.has(action)


## Forgets presses nobody was interested in.
func flush() -> void:
	_pressed.clear()


## Applies a force to the wheel, -1 (left) to 1 (right).
func set_force(force: float) -> void:
	if wheel_connected:
		_wheel.set_force(clampf(force, -1.0, 1.0) * settings.force_feedback if focused else 0.0)


## Adds a vibration to the force. Must be refreshed: it fades out by itself.
func set_vibration(channel: int, frequency: float, amplitude: float) -> void:
	if wheel_connected and focused:
		_wheel.set_vibration(channel, frequency, amplitude * settings.force_feedback)


## Force resisting each turn per second of wheel rotation. Must be refreshed too.
func set_damping(amount: float) -> void:
	if wheel_connected and focused:
		_wheel.set_damping(amount * settings.force_feedback)


## Steering for a position of the stick. The sensitivity bends the curve: the ends always give full lock.
func stick_curve(x: float) -> float:
	return signf(x) * pow(absf(x), 2.0 / settings.stick_sensitivity)


## Shakes the gamepad that drives, 0 to 1 for each motor. Must be refreshed on every tick.
func set_rumble(light: float, heavy: float) -> void:
	rumble = Vector2(clampf(light, 0.0, 1.0), clampf(heavy, 0.0, 1.0))
	if active_pad < 0 or not focused or Engine.get_physics_frames() % RUMBLE_EVERY != 0:
		return
	var felt := rumble * settings.pad_vibration
	if felt.length() > 0.02:
		_rumbling = true
		Input.start_joy_vibration(active_pad, felt.x, felt.y, RUMBLE_TIME)
	elif _rumbling:
		_stop_rumble()


func _stop_rumble() -> void:
	rumble = Vector2.ZERO
	if _rumbling:
		_rumbling = false
		for pad in Input.get_connected_joypads():
			Input.stop_joy_vibration(pad)


## Drops the force, the vibrations and the damping, those of the gamepad too.
func release_wheel() -> void:
	_stop_rumble()
	if wheel_connected:
		_wheel.release()


## Lights the wheel's shift LEDs, 0 to 5.
func set_leds(amount: int) -> void:
	if wheel_connected:
		_wheel.set_leds(amount)


## Leaves the keyboard to a text being typed. It comes back once its keys are released, so that the
## one that ended the text does nothing else.
func mute_keyboard(muted: bool) -> void:
	_keyboard_returning = _keyboard_muted and not muted
	_keyboard_muted = _keyboard_muted or muted


func _check_keyboard() -> void:
	if _keyboard_returning and not KEYS.keys().any(Input.is_physical_key_pressed):
		_keyboard_muted = false
		_keyboard_returning = false


func _key(key: Key) -> bool:
	return not _keyboard_muted and Input.is_physical_key_pressed(key)


func _read_keyboard(delta: float) -> void:
	for key: Key in KEYS:
		if _key(key):
			_held[KEYS[key]] = true
	var target := 0.0
	if _key(KEY_LEFT) or _key(KEY_A):
		target -= 1.0
	if _key(KEY_RIGHT) or _key(KEY_D):
		target += 1.0
	var rate := KEY_TURN_RATE if target != 0.0 and target * _key_steer >= 0.0 else KEY_RETURN_RATE
	_key_steer = move_toward(_key_steer, target, rate * delta)


func _read_wheel(delta: float) -> void:
	var full_range := wheel_travel / steering_range()
	var raw: float = (_wheel.get_axis(AXIS_STEER) * 2.0 - 1.0) * full_range
	wheel_speed = lerpf(wheel_speed, (raw - _raw_steer) / delta, 0.25)
	_raw_steer = raw
	steer = clampf(raw, -1.0, 1.0)
	wheel_degrees = raw * steering_range() * 0.5
	overturn = raw - steer
	for button: int in layout.buttons:
		if _wheel.get_button(button):
			for action: StringName in layout.buttons[button]:
				_held[action] = true
	if not _wheel_seen:
		_wheel_seen = true
		has_shifter = not layout.gears.is_empty()
	for button: int in layout.gears:
		if _wheel.get_button(button):
			shifter_gear = layout.gears[button]
			has_shifter = true
	if _held.has(&"shift_up") or _held.has(&"shift_down"):
		has_shifter = false
	var hat := Vector2i(_wheel.get_hat(HAT_X), _wheel.get_hat(HAT_Y))
	if hat.x != 0:
		_held[&"left" if hat.x < 0 else &"right"] = true
	if hat.y != 0:
		_held[&"up" if hat.y < 0 else &"down"] = true


## Pedals read 1 when released. A small dead zone hides sensor noise. An axis of -1 is a missing pedal.
func _pedal(axis: int) -> float:
	if axis < 0:
		return 0.0
	return clampf((1.0 - _wheel.get_axis(axis) - 0.03) / 0.92, 0.0, 1.0)


func _is_wheel_name(joy_name: String) -> bool:
	return joy_name.contains("G29") or joy_name.contains("G920") or joy_name.contains("G923") or joy_name.contains("Wheel")
