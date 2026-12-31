class_name TouchControls
extends Control
## Everything done with the fingers on a phone: steering, pedals, buttons over the race, and the menus.
## Main says which screen is shown, Controls reads the state on each physics tick.

## A line of the menu was touched, on its left (-1) or right (1) half.
signal menu_tapped(index: int, side: int)
## A character of the on-screen keyboard was touched.
signal key_tapped(index: int)

enum Screen { NONE, SKIP, DRIVE, MENU, CHOICE, HALL, KEYS }

const PIXEL := Hud.PIXEL
## Finger travel from where it landed to full lock, in canvas units.
const SLIDE := 150.0
## Share of the width where a finger steers, and height above which it does not.
const STEER_ZONE := 0.45
const STEER_TOP := 110.0
## Fingers are less precise than the drawings.
const MARGIN := 14.0
## Part of a pedal, from its foot, where the pressure goes from PEDAL_LEAST to full.
const PEDAL_FULL := 0.6
const PEDAL_LEAST := 0.3
## Below this part of gravity (m/s²) the sensor is considered missing.
const LEAST_GRAVITY := 1.0

const FACE := Color(0.05, 0.05, 0.1, 0.4)
const FACE_DOWN := Color(0.85, 0.15, 0.1, 0.65)
const EDGE := Color(1, 1, 1, 0.6)
const GAS := &"gas"
const BRAKE := &"brake"
const STEER := &"steer"

var settings: Settings
var hud: Hud
var screen := Screen.NONE: set = _set_screen
## Gearbox buttons, for the STICK gearbox.
var stick := false
## The engine is off: shows the ignition key.
var stalled := false
## Transmission screen of a network game: what this player may do.
var can_start := true
var can_choose := true
## Characters of the on-screen keyboard.
var keys: Array[String] = []
var key_columns := 10
## False while a gamepad is connected: nothing is drawn and only the menus react.
var shown := true

var steer := 0.0
var gas := 0.0
var brake := 0.0

var _web: WebPhone # In a browser only.
var _fingers := {} # Index to {at, id, from}.
var _presses: Array[StringName] = [] # Buttons gone down since the last tick.


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.has_feature("web"):
		_web = WebPhone.new()


## Actions of the buttons that went down since the last call, however short the touch.
func take_presses() -> Array[StringName]:
	var out := _presses
	_presses = []
	return out


func is_down(id: StringName) -> bool:
	return _fingers.values().any(func(finger: Dictionary) -> bool: return finger.id == id)


## Forgets the fingers, when the system takes the screen away without telling that they left.
func release() -> void:
	_fingers.clear()
	_presses.clear()


## Updates steer, gas and brake. Called on each physics tick.
func read() -> void:
	steer = 0.0
	gas = 0.0
	brake = 0.0
	# Even in the menus: an iPhone asks for the permission at the next touch, better there than in a race.
	var tilt := tilt_steer(_gravity(), settings.tilt_range) if settings.tilt_steering else 0.0
	if screen != Screen.DRIVE:
		return
	steer = tilt
	for finger: Dictionary in _fingers.values():
		match finger.id:
			STEER:
				steer = clampf((finger.at.x - finger.from) / SLIDE, -1.0, 1.0)
			GAS:
				gas = maxf(gas, _pressure(GAS, finger.at))
			BRAKE:
				brake = maxf(brake, _pressure(BRAKE, finger.at))


## Steering of a phone held like a wheel: `gravity` in the axes of the screen, `lock` in degrees.
## Measured against the horizon, it does not drift, and works with the phone upright or laid back.
static func tilt_steer(gravity: Vector3, lock: float) -> float:
	if gravity.length() < LEAST_GRAVITY:
		return 0.0
	return clampf(rad_to_deg(atan2(gravity.x, Vector2(gravity.y, gravity.z).length())) / lock, -1.0, 1.0)


## Android works this sensor out from the gyroscope and the accelerometer.
func _gravity() -> Vector3:
	if _web:
		return _web.gravity()
	var gravity := Input.get_gravity()
	return gravity if gravity.length() >= LEAST_GRAVITY else Input.get_accelerometer()


func _pressure(id: StringName, at: Vector2) -> float:
	var pedal := _pedal(id)
	var height := (pedal.end.y - at.y) / (pedal.size.y * PEDAL_FULL)
	return lerpf(PEDAL_LEAST, 1.0, clampf(height, 0.0, 1.0))


# ------------------------------------------------------------------- layout

## The brake goes to the left hand when it does not steer.
func _pedal(id: StringName) -> Rect2:
	if id == GAS:
		return Rect2(size.x - 150, size.y - 285, 120, 255)
	return Rect2(30 if settings.tilt_steering else size.x - 275, size.y - 225, 110, 195)


## Buttons of the current screen: id to area. The id is the action, or what the comments say.
func _buttons() -> Dictionary:
	var w := size.x
	var h := size.y
	match screen:
		Screen.DRIVE:
			var out := {
				GAS: _pedal(GAS), BRAKE: _pedal(BRAKE),
				&"pause": _square(w - 55, 52, 36), &"camera": _square(w - 150, 52, 36), &"reset": _square(w - 245, 52, 36),
				&"handbrake": _square(w - 102, h - 345, 44),
			}
			if stick:
				out[&"shift_up"] = _square(w - 220, h - 325, 44)
				out[&"shift_down"] = _square(w - 330, h - 285, 44)
			if stalled:
				out[&"ignition"] = _square(w * 0.5, h * 0.5, 62)
			return out
		Screen.CHOICE:
			var view := h * (1.0 - Hud.HEIGHT_RATIO)
			var unit := minf(view / TransmissionScreen.LAYOUT.y, w / TransmissionScreen.LAYOUT.x)
			var top := view - TransmissionScreen.LAYOUT.y * unit
			var out := { &"back": Rect2(30, h - 160, 190, 120) }
			if can_choose:
				out[&"up"] = _square(w - 85, 70, 48)
				out[&"down"] = _square(w - 85, 185, 48)
				out[&"reset"] = Rect2(w - 215, 255, 185, 80)
			if can_start:
				out[&"ignition"] = Rect2(w - 220, h - 160, 190, 120)
			# On the words AUTO and STICK, and the gate below. Last: the other buttons win where they overlap.
			for id: StringName in [&"left", &"right"]:
				var x := (TransmissionScreen.AUTO_X if id == &"left" else TransmissionScreen.STICK_X) - TransmissionScreen.LAYOUT.x * 0.5
				out[id] = Rect2(w * 0.5 + (x - 81) * unit, top + 80 * unit, 162 * unit, 165 * unit)
			return out
		Screen.HALL:
			return {
				&"left": _square(62, h * 0.5, 46), &"right": _square(w - 62, h * 0.5, 46),
				&"back": Rect2(20, 20, 170, 84), &"reset": Rect2(w - 205, 20, 185, 84),
			}
		Screen.KEYS:
			return { &"back": Rect2(20, 20, 170, 84), &"pause": Rect2(w - 205, 20, 185, 84) } if keys.size() > 27 else {}
	return {}


func _square(x: float, y: float, half: float) -> Rect2:
	return Rect2(x - half, y - half, half * 2.0, half * 2.0)


func _label(id: StringName) -> String:
	match id:
		&"handbrake": return "HAND\nBRAKE"
		&"ignition": return "START" if screen == Screen.CHOICE else "KEY"
		&"reset": return "RESET" if screen == Screen.DRIVE else "REVERSE"
		&"camera": return "VIEW"
		&"pause": return "II" if screen == Screen.DRIVE else "CANCEL"
		&"back": return "DELETE" if screen == Screen.KEYS else "BACK"
	return str(id).to_upper()


func _key_area(index: int) -> Rect2:
	var rows := ceili(float(keys.size()) / key_columns)
	var cell := Vector2(minf(118.0, (size.x - 40.0) / key_columns), minf(78.0, (size.y - 440.0) / rows))
	var corner := Vector2((size.x - cell.x * key_columns) * 0.5, size.y - 15.0 - cell.y * rows)
	return Rect2(corner + Vector2(index % key_columns, index / key_columns) * cell, cell).grow(-4.0)


# ------------------------------------------------------------------ fingers

func _set_screen(value: Screen) -> void:
	if value == screen:
		return
	screen = value
	_presses.clear()
	for finger: Dictionary in _fingers.values():
		# A finger never presses a button that comes under it, except the pedals.
		finger.id = _pedal_at(finger.at) if screen == Screen.DRIVE else &""


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if not event.pressed or event.canceled:
			_fingers.erase(event.index)
		elif not shown:
			_fingers[event.index] = { at = event.position, id = &"", from = 0.0 }
			if screen in [Screen.MENU, Screen.SKIP]:
				_touch(event.index, event.position)
		else:
			_touch(event.index, event.position)
	elif event is InputEventScreenDrag and _fingers.has(event.index):
		var finger: Dictionary = _fingers[event.index]
		finger.at = event.position
		if finger.id == STEER: # Coming back works at once, even from far beyond full lock.
			finger.from = clampf(finger.from, finger.at.x - SLIDE, finger.at.x + SLIDE)
		elif finger.id in [GAS, BRAKE, &""] and screen == Screen.DRIVE:
			var pedal := _pedal_at(finger.at)
			finger.id = pedal if pedal != &"" else finger.id


func _touch(index: int, at: Vector2) -> void:
	var id := _button_at(at)
	_fingers[index] = { at = at, id = id, from = at.x }
	match screen:
		Screen.SKIP:
			_presses.append(&"accept")
		Screen.MENU:
			var line := hud.menu_line_at(at)
			if line >= 0:
				menu_tapped.emit(line, -1 if at.x < size.x * 0.5 else 1)
		Screen.KEYS when id == &"":
			for i in keys.size():
				if _key_area(i).grow(4.0).has_point(at):
					key_tapped.emit(i)
		_:
			if id not in [&"", STEER, GAS, BRAKE]:
				_presses.append(id)


func _button_at(at: Vector2) -> StringName:
	var buttons := _buttons()
	var best := &""
	var nearest := INF
	for id: StringName in buttons:
		var area: Rect2 = buttons[id]
		var distance := at.distance_to(at.clamp(area.position, area.end))
		if distance <= MARGIN and distance < nearest:
			nearest = distance
			best = id
	if best == &"" and screen == Screen.DRIVE and not settings.tilt_steering and at.x < size.x * STEER_ZONE and at.y > STEER_TOP:
		return STEER
	return best


func _pedal_at(at: Vector2) -> StringName:
	for id: StringName in [GAS, BRAKE]:
		if _pedal(id).grow(MARGIN).has_point(at):
			return id
	return &""


# ------------------------------------------------------------------ drawing

func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if not shown:
		return
	var buttons := _buttons()
	for id: StringName in buttons:
		# The words of the transmission screen are their own buttons.
		if screen == Screen.CHOICE and id in [&"left", &"right"]:
			continue
		_draw_button(buttons[id], id)
	if screen == Screen.DRIVE and not settings.tilt_steering:
		_draw_slider()
	if screen == Screen.KEYS:
		for i in keys.size():
			var area := _key_area(i)
			draw_rect(area, FACE.lightened(0.15))
			draw_rect(area, EDGE, false, 2.0)
			_write("SPACE" if keys[i] == " " else keys[i], area, 24 if keys[i].length() == 1 and keys[i] != " " else 16)


func _draw_button(area: Rect2, id: StringName) -> void:
	draw_rect(area, FACE_DOWN if is_down(id) else FACE)
	if id in [GAS, BRAKE]:
		var amount := gas if id == GAS else brake
		draw_rect(Rect2(area.position.x, area.end.y - area.size.y * amount, area.size.x, area.size.y * amount), Color(1, 1, 1, 0.18))
	draw_rect(area, EDGE, false, 3.0)
	var direction: Vector2 = {
		&"up": Vector2.UP, &"down": Vector2.DOWN, &"left": Vector2.LEFT, &"right": Vector2.RIGHT,
		&"shift_up": Vector2.UP, &"shift_down": Vector2.DOWN,
	}.get(id, Vector2.ZERO)
	if direction == Vector2.ZERO:
		_write(_label(id), area, 14 if area.size.x < 100.0 else 18)
		return
	var middle := area.get_center()
	var across := direction.orthogonal() * 22.0
	draw_colored_polygon([middle + direction * 20.0, middle - direction * 14.0 + across, middle - direction * 14.0 - across], Hud.YELLOW)


func _draw_slider() -> void:
	var middle := Vector2(SLIDE + 40.0, size.y * (1.0 - Hud.HEIGHT_RATIO) - 60.0)
	for finger: Dictionary in _fingers.values():
		if finger.id == STEER:
			middle = Vector2(finger.from, finger.at.y)
	draw_rect(Rect2(middle.x - SLIDE, middle.y - 14, SLIDE * 2.0, 28), FACE)
	draw_rect(Rect2(middle.x - SLIDE, middle.y - 14, SLIDE * 2.0, 28), EDGE, false, 3.0)
	draw_circle(middle + Vector2(steer * SLIDE, 0), 44, FACE_DOWN if is_down(STEER) else FACE)
	draw_arc(middle + Vector2(steer * SLIDE, 0), 44, 0, TAU, 40, EDGE, 3.0)


func _write(text: String, area: Rect2, font_size: int) -> void:
	var lines := text.split("\n")
	for i in lines.size():
		var width := PIXEL.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var middle := area.get_center()
		draw_string(PIXEL, Vector2(middle.x - width * 0.5, middle.y + font_size * (0.5 + (i - (lines.size() - 1) * 0.5) * 1.4)).round(),
				lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
