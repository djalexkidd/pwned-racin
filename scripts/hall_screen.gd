class_name HallScreen
extends Control
## Full-screen pages of the hall of fame: the initials entry after a good race,
## and the two tables of a circuit, AUTO on the left and STICK on the right.

const SERIF := Hud.SERIF
const PIXEL := Hud.PIXEL
const ALPHABET := "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const INITIALS := 3
## Wheel rotation between two letters, in degrees.
const NOTCH := 20.0
const REPEAT_DELAY := 0.4
const REPEAT_RATE := 0.09

const YELLOW := Hud.YELLOW
const CYAN := Color("20f0f0")
const GREEN := Color("40c050")
const DIM := Color("50505a")

var hall: HallOfFame
var controls: Controls
var entering := false
## Circuit whose tables are shown.
var circuit := Circuits.PWNED
## Race being entered, then highlighted in the tables.
var race_circuit := Circuits.PWNED
var automatic := true
var time := 0.0
var score := 0
var rank := -1
var footer := ""

var letters := "" # Validated so far.
var current := 0 # Index of the letter being chosen.

var _anchor := 0.0 # Wheel angle at which letter `_anchor_letter` sits.
var _anchor_letter := 0
var _relative := 0 # Notches turned since.
var _pedal_ready := false
var _held := 0
var _repeat := 0.0
var _blink := 0.0
var _unit := 1.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(delta: float) -> void:
	_blink += delta
	if visible:
		queue_redraw()


func start_entry(on_circuit: String, for_automatic: bool, race_time: float, race_score: int, race_rank: int) -> void:
	race_circuit = on_circuit
	circuit = on_circuit
	automatic = for_automatic
	time = race_time
	score = race_score
	rank = race_rank
	letters = ""
	current = 0
	entering = true
	_pedal_ready = false # The driver may still be flat out.
	_held = 0
	_drop_anchor()


func show_tables() -> void:
	entering = false


## Reads one frame of input. Returns "", "move", "letter", "erase" or "done".
func update_entry(delta: float) -> String:
	var before := current
	if controls.analog_wheel:
		var notches := (controls.wheel_degrees - _anchor) / NOTCH
		var shown := float(_relative)
		# Go well past half-way before switching, so letters do not flicker.
		if absf(notches - shown) > 0.6:
			_set_relative(roundi(notches))
	_step_with_buttons(delta)

	var pressed := controls.take(&"accept")
	pressed = controls.take(&"ignition") or pressed
	if controls.throttle < 0.2:
		_pedal_ready = true
	elif controls.throttle > 0.5 and _pedal_ready:
		_pedal_ready = false
		pressed = true
	if pressed:
		letters += ALPHABET[current]
		if letters.length() == INITIALS:
			return "done"
		_drop_anchor()
		return "letter"
	if controls.take(&"back") and letters != "":
		current = ALPHABET.find(letters[-1])
		letters = letters.left(-1)
		_drop_anchor()
		return "erase"
	return "move" if current != before else ""


## Chooses a letter directly, on a touch screen.
func pick(index: int) -> void:
	current = index
	_drop_anchor()


## Force that holds the wheel in the notch of the current letter.
func notch_force() -> float:
	var offset := (controls.wheel_degrees - _anchor) / NOTCH - _relative
	return clampf(-offset * 0.35, -0.2, 0.2) - clampf(controls.wheel_speed * 0.1, -0.2, 0.2)


func _set_relative(value: int) -> void:
	_relative = value
	current = posmod(_anchor_letter + value, ALPHABET.length())


func _drop_anchor() -> void:
	_anchor = controls.wheel_degrees
	_anchor_letter = current
	_relative = 0


func _step_with_buttons(delta: float) -> void:
	var direction := int(controls.is_held(&"right")) - int(controls.is_held(&"left"))
	if direction == 0:
		direction = 0 if absf(controls.pad_steer) < 0.35 else int(signf(controls.pad_steer))
	if direction != _held:
		_held = direction
		_repeat = REPEAT_DELAY
	elif direction != 0:
		_repeat -= delta
		if _repeat > 0.0:
			return
		_repeat = REPEAT_RATE
	if direction != 0:
		current = posmod(current + direction, ALPHABET.length())
		_drop_anchor()


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	_unit = minf(size.y / 720.0, size.x / 1280.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	if entering:
		_draw_entry()
	else:
		_draw_tables()
	_text(PIXEL, 640, 692, footer, 16, CYAN)


## Centred text, in a 1280x720 layout centred on the screen.
func _text(font: Font, x: float, y: float, text: String, font_size: float, color: Color) -> void:
	var pixels := roundi(font_size * _unit)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var at := _point(x, y) - Vector2(width * 0.5, 0)
	draw_string(font, at.round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


func _point(x: float, y: float) -> Vector2:
	return (size - Vector2(1280, 720) * _unit) * 0.5 + Vector2(x, y) * _unit


func _draw_entry() -> void:
	_text(SERIF, 640, 90, "ENTER YOUR INITIALS", 68, YELLOW)
	_text(PIXEL, 640, 150, "%s  %s  RANK %d" % [Circuits.title(circuit), "AUTO" if automatic else "STICK", rank + 1], 24, GREEN)
	_text(PIXEL, 640, 200, "TIME %s   SCORE %d" % [Hud.format_time(time), score], 24, Color.WHITE)
	for i in INITIALS:
		var x := 640.0 + (i - 1) * 170.0
		var active := i == letters.length()
		var box := Rect2(_point(x - 68, 262), Vector2(136, 156) * _unit)
		draw_rect(box, Color("701010") if active else Color("181820"))
		draw_rect(box, YELLOW if active else DIM, false, 3.0 * _unit)
		if i < letters.length():
			_text(PIXEL, x + 5, 392, letters[i], 100, Color.WHITE)
		elif active and fmod(_blink, 0.6) < 0.45:
			_text(PIXEL, x + 5, 392, ALPHABET[current], 100, YELLOW)
	if controls.touch and controls.touch.shown:
		return # The keys of the screen are there.
	# Strip of neighbouring letters, sliding under a marker.
	for offset in range(-6, 7):
		var letter := ALPHABET[posmod(current + offset, ALPHABET.length())]
		var color := YELLOW if offset == 0 else GREEN.darkened(absf(offset) * 0.12)
		_text(PIXEL, 642 + offset * 70.0, 540, letter, 44 if offset == 0 else 32, color)
	var tip := _point(640, 484)
	draw_colored_polygon([tip, tip + Vector2(-14, -20) * _unit, tip + Vector2(14, -20) * _unit], Color.WHITE)


func _draw_tables() -> void:
	_text(SERIF, 640, 66, "HALL OF FAME", 64, YELLOW)
	_text(PIXEL, 640, 100, "<  %s  >" % Circuits.title(circuit), 22, CYAN)
	_draw_table(330, "AUTO", "NO CLUTCH", true)
	_draw_table(950, "STICK", "MUST USE CLUTCH", false)
	draw_line(_point(640, 125), _point(640, 640), DIM, 2.0 * _unit)


func _draw_table(x: float, title: String, detail: String, for_automatic: bool) -> void:
	_text(SERIF, x, 150, title, 48, Color.WHITE)
	_text(PIXEL, x, 174, detail, 14, GREEN)
	_text(PIXEL, x, 214, "    NAME     TIME  SCORE", 22, CYAN)
	var table: Array = hall.tables[HallOfFame.key_for(circuit, for_automatic)]
	for i in HallOfFame.SIZE:
		var line := "%2d  ---   -:--:-- ------" % (i + 1)
		var color := DIM
		if i < table.size():
			var entry: Dictionary = table[i]
			line = "%2d  %-3s  %8s %6d" % [i + 1, entry.name, Hud.format_time(entry.time), entry.score]
			color = Color.WHITE
			if i == rank and for_automatic == automatic and circuit == race_circuit:
				color = YELLOW if fmod(_blink, 0.5) < 0.35 else Color("ff6020")
		_text(PIXEL, x, 256 + i * 39.0, line, 22, color)
