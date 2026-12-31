class_name TextEntry
extends Control
## Full-screen page to enter the name of the player or an IP address: typed on the keyboard, or
## picked in a strip of characters with left and right on a wheel or a gamepad.

const SERIF := Hud.SERIF
const PIXEL := Hud.PIXEL
const ERASE := "DEL"
const DONE := "OK"
const REPEAT_DELAY := 0.4
const REPEAT_RATE := 0.09
const ADDRESS_LENGTH := 15

var controls: Controls
var for_address := false
var text := ""

var _keys: Array[String] = []
var _current := 0
var _limit := 0
var _typed := "" # What the keyboard did since the last update.
var _held := 0
var _repeat := 0.0
var _blink := 0.0
var _unit := 1.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func start(address: bool, initial: String) -> void:
	for_address = address
	text = initial
	_limit = ADDRESS_LENGTH if address else Network.NAME_LENGTH
	_keys.assign(("0123456789." if address else Network.NAME_CHARACTERS).split(""))
	_keys.append_array([ERASE, DONE])
	_current = _keys.size() - 1 if text != "" else 0
	_typed = ""
	_held = 0


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not visible or key == null or not key.pressed:
		return
	match key.physical_keycode:
		KEY_ENTER, KEY_KP_ENTER:
			_typed = "done"
		KEY_ESCAPE:
			_typed = "cancel"
		KEY_BACKSPACE:
			text = text.left(-1)
			_typed = "letter"
		_:
			if key.keycode == KEY_V and key.is_command_or_control_pressed():
				for letter in DisplayServer.clipboard_get().left(_limit):
					_add(letter)
			elif key.unicode > 0:
				_add(_meant(key))
	accept_event()


## In an address, digits do not need Shift on the keyboards that ask for it, nor does the dot.
func _meant(key: InputEventKey) -> String:
	var letter := String.chr(key.unicode).to_upper()
	if for_address and letter not in _keys:
		if key.physical_keycode >= KEY_0 and key.physical_keycode <= KEY_9:
			return String.chr(key.physical_keycode)
		if letter in [",", ";", ":"]:
			return "."
	return letter


func _add(letter: String) -> void:
	letter = letter.to_upper()
	if letter.length() == 1 and letter in _keys and text.length() < _limit:
		text += letter
		_typed = "letter"


func valid() -> bool:
	return not for_address or text.is_valid_ip_address()


## Reads one frame of input. Returns "", "move", "letter", "done" or "cancel".
func update(delta: float) -> String:
	var out := _typed
	_typed = ""
	if _step(delta):
		out = "move"
	var pressed := controls.take(&"accept")
	pressed = controls.take(&"ignition") or pressed
	if pressed:
		match _keys[_current]:
			DONE:
				out = "done"
			ERASE:
				text = text.left(-1)
				out = "letter"
			_:
				_add(_keys[_current])
				_typed = ""
				out = "letter"
	if controls.take(&"back"):
		out = "letter" if text != "" else "cancel"
		text = text.left(-1)
	if controls.take(&"pause"):
		out = "cancel"
	return "" if out == "done" and not valid() else out


## Characters that can be picked, ERASE and DONE included.
func characters() -> Array[String]:
	return _keys


## Chooses a character directly, on a touch screen.
func pick(index: int) -> void:
	_current = index


func _step(delta: float) -> bool:
	var direction := int(controls.is_held(&"right")) - int(controls.is_held(&"left"))
	if direction == 0 and absf(controls.pad_steer) > 0.35:
		direction = int(signf(controls.pad_steer))
	if direction != _held:
		_held = direction
		_repeat = REPEAT_DELAY
	else:
		_repeat -= delta
		if direction == 0 or _repeat > 0.0:
			return false
		_repeat = REPEAT_RATE
	_current = posmod(_current + direction, _keys.size())
	return direction != 0


func _process(delta: float) -> void:
	_blink += delta
	if visible:
		queue_redraw()


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	_unit = minf(size.y / 720.0, size.x / 1280.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	_text(SERIF, 640, 130, "ENTER IP ADDRESS" if for_address else "ENTER YOUR NAME", 68, Hud.YELLOW)
	var box := Rect2(_point(270, 250), Vector2(740, 100) * _unit)
	draw_rect(box, Color("181820"))
	draw_rect(box, Hud.YELLOW, false, 3.0 * _unit)
	_text(PIXEL, 640, 324, text + ("_" if fmod(_blink, 0.6) < 0.35 else " "), 44, Color.WHITE)
	if for_address and text != "" and not valid():
		_text(PIXEL, 640, 390, "EXAMPLE: 192.168.1.20", 18, HallScreen.DIM.lightened(0.3))
	if controls.touch and controls.touch.shown:
		return # The keys of the screen are there.
	for offset in range(-6, 7):
		var key := _keys[posmod(_current + offset, _keys.size())]
		var color := Hud.YELLOW if offset == 0 else HallScreen.GREEN.darkened(absf(offset) * 0.12)
		_text(PIXEL, 640 + offset * 84.0, 510, "SPC" if key == " " else key, (34 if offset == 0 else 26) if key.length() == 1 and key != " " else 18, color)
	var tip := _point(640, 456)
	draw_colored_polygon([tip, tip + Vector2(-14, -20) * _unit, tip + Vector2(14, -20) * _unit], Color.WHITE)
	_text(PIXEL, 640, 620, "TYPE IT, THEN ENTER", 16, HallScreen.CYAN)
	_text(PIXEL, 640, 650, "OR LEFT / RIGHT AND OK BUTTON", 16, HallScreen.CYAN)


## Centred text, in a 1280x720 layout centred on the screen.
func _text(font: Font, x: float, y: float, line: String, font_size: float, color: Color) -> void:
	var pixels := roundi(font_size * _unit)
	var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_string(font, (_point(x, y) - Vector2(width * 0.5, 0)).round(), line, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


func _point(x: float, y: float) -> Vector2:
	return (size - Vector2(1280, 720) * _unit) * 0.5 + Vector2(x, y) * _unit
