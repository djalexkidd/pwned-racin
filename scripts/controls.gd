class_name Controls
extends Node
## Merges the force feedback wheel, a gamepad and the keyboard into one state.
## The wheel is read directly through the RacingWheel extension.

# Linux evdev axes of the G29.
const AXIS_STEER := 0
const AXIS_CLUTCH := 1
const AXIS_GAS := 2
const AXIS_BRAKE := 5
const HAT_X := 16
const HAT_Y := 17

const WHEEL_BUTTONS := {
	0: &"accept", # Cross
	1: &"handbrake", # Square
	2: &"back", # Circle
	3: &"camera", # Triangle
	4: &"shift_up", # Right paddle
	5: &"shift_down", # Left paddle
	8: &"reset", # Share
	9: &"pause", # Options
	23: &"accept", # Red dial press
}
## Ignition key: the Enter button in the middle of the red dial. It is number 24
## when counting from 1; number 24 counting from 0 is accepted as well.
const KEY_BUTTONS: Array[int] = [23, 24]
## H-pattern shifter: button to gear, -1 is reverse.
const SHIFTER_GEARS := { 12: 1, 13: 2, 14: 3, 15: 4, 16: 4, 17: 4, 18: -1 }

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
## Steering speed of the physical wheel, in full steering ranges per second.
var wheel_speed := 0.0
## How far the wheel is turned past full lock, signed.
var overturn := 0.0
## Real angle of the wheel, in degrees from its centre.
var wheel_degrees := 0.0
## Gamepad stick only, -1 to 1.
var pad_steer := 0.0

var _wheel: RefCounted
var _wheel_enabled := true
var _wheel_seen := false
var _raw_steer := 0.0
var _held := {}
var _previous := {}
var _pressed := {}
var _key_steer := 0.0
var _key_clutch := 0.0
## False while another window has the keyboard.
var focused := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -10
	_wheel_enabled = not OS.get_cmdline_user_args().has("--no-wheel")
	if _wheel_enabled and ClassDB.class_exists(&"RacingWheel"):
		_wheel = ClassDB.instantiate(&"RacingWheel")
	elif _wheel_enabled:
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


## Only called at startup: a wheel plugged in later needs a restart of the game.
func _connect_wheel() -> void:
	wheel_connected = _wheel != null and _wheel.open()


func _physics_process(delta: float) -> void:
	_held.clear()
	analog_wheel = false
	shifter_gear = 0
	var clutch_held := Input.is_physical_key_pressed(KEY_SHIFT)
	overturn = 0.0
	pad_steer = 0.0
	wheel_speed = wheel_speed if wheel_connected else 0.0
	var gas := 0.0
	var stop := 0.0

	_read_keyboard(delta)
	steer = _key_steer
	if Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W):
		gas = 1.0
	if Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S):
		stop = 1.0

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
		if absf(x) > 0.12:
			x = signf(x) * (absf(x) - 0.12) / 0.88
			steer = x * absf(x)
			pad_steer = x
		gas = maxf(gas, Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT))
		stop = maxf(stop, Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT))

	# A button goes down at once but comes up gently, so that pulling away is possible.
	_key_clutch = move_toward(_key_clutch, float(clutch_held), (12.0 if clutch_held else 1.8) * delta)
	clutch = _key_clutch

	if wheel_connected:
		wheel_connected = _wheel.poll()
		if not wheel_connected:
			has_shifter = false # Unplugged: do not stay stuck in neutral.
	if wheel_connected and _wheel.has_report() and focused:
		analog_wheel = true
		_read_wheel(delta)
		gas = maxf(gas, _pedal(AXIS_GAS))
		stop = maxf(stop, _pedal(AXIS_BRAKE))
		clutch = maxf(clutch, _pedal(AXIS_CLUTCH))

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


## Drops the force, the vibrations and the damping.
func release_wheel() -> void:
	if wheel_connected:
		_wheel.release()


## Lights the wheel's shift LEDs, 0 to 5.
func set_leds(amount: int) -> void:
	if wheel_connected:
		_wheel.set_leds(amount)


func _read_keyboard(delta: float) -> void:
	for key: Key in KEYS:
		if Input.is_physical_key_pressed(key):
			_held[KEYS[key]] = true
	var target := 0.0
	if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A):
		target -= 1.0
	if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D):
		target += 1.0
	var rate := 2.6 if target != 0.0 and target * _key_steer >= 0.0 else 5.0
	_key_steer = move_toward(_key_steer, target, rate * delta)


func _read_wheel(delta: float) -> void:
	var full_range := 900.0 / settings.wheel_rotation
	var raw: float = (_wheel.get_axis(AXIS_STEER) * 2.0 - 1.0) * full_range
	wheel_speed = lerpf(wheel_speed, (raw - _raw_steer) / delta, 0.25)
	_raw_steer = raw
	steer = clampf(raw, -1.0, 1.0)
	wheel_degrees = raw * settings.wheel_rotation * 0.5
	overturn = raw - steer
	for button: int in WHEEL_BUTTONS:
		if _wheel.get_button(button):
			_held[WHEEL_BUTTONS[button]] = true
	for button in KEY_BUTTONS:
		if _wheel.get_button(button):
			_held[&"ignition"] = true
	if not _wheel_seen:
		_wheel_seen = true
		has_shifter = true
	for button: int in SHIFTER_GEARS:
		if _wheel.get_button(button):
			shifter_gear = SHIFTER_GEARS[button]
			has_shifter = true
	if _held.has(&"shift_up") or _held.has(&"shift_down"):
		has_shifter = false
	var hat := Vector2i(_wheel.get_hat(HAT_X), _wheel.get_hat(HAT_Y))
	if hat.x != 0:
		_held[&"left" if hat.x < 0 else &"right"] = true
	if hat.y != 0:
		_held[&"up" if hat.y < 0 else &"down"] = true


## Pedals read 1 when released. A small dead zone hides sensor noise.
func _pedal(axis: int) -> float:
	return clampf((1.0 - _wheel.get_axis(axis) - 0.03) / 0.92, 0.0, 1.0)


func _is_wheel_name(joy_name: String) -> bool:
	return joy_name.contains("G29") or joy_name.contains("G920") or joy_name.contains("G923") or joy_name.contains("Wheel")
