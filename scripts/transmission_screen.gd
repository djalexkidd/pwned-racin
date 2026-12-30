class_name TransmissionScreen
extends Control
## "Choose transmission type" screen shown before a race, after the original
## arcade screen. Steering picks AUTO or STICK, up and down pick the circuit, one button its direction.
## Sits behind the dashboard.

const SERIF := Hud.SERIF
const PIXEL := Hud.PIXEL
## Layout units, taken from the inspiration screenshot above its dashboard.
const LAYOUT := Vector2(648, 320)
const AUTO_X := 146.0
const STICK_X := 530.0
const NEUTRAL_SLOT := 4
const TITLE := "CHOOSE TRANSMISSION TYPE"
const PIVOT := Vector2(330, 330)
## Share of the full steering at which the arrow is right under a choice.
const ARROW_REACH := 0.6

const IDLE := Color("1c6b2c")
const YELLOW := Color("ffff20")
const CYAN := Color("20f0f0")
const RED := Color("ff4030")
const LINK := Color("209890")
const LETTER := Color("2030e0")
const RIM := Color("4a28c8")
const RIM_DARK := Color("281070")
const SKIN := Color("a8704c")
const SKIN_DARK := Color("7c4c30")

var stick := false
## One of Circuits.all().
var circuit := Circuits.PWNED
var steer := 0.0
## Gear the H-pattern lever is in, 0 for neutral, -1 for reverse.
var lever_gear := 0
## False when there is no lever: the automatic gearbox is then always in D.
var has_lever := false
var time_left := 0.0
var key_name := "ENTER"
## Button that turns the circuit around.
var reverse_name := "R"

# Network games only.
var title := TITLE
## Call to turn the key, with the time left. Hidden while there is nobody to race against.
var can_start := true
## Someone else chooses the circuit.
var circuit_locked := false
var details := "" # Rules of the game, under the circuit.
var address := "" # For the others to join.
var players: Array[Dictionary] = [] # {name, color, ready}

var _ratio := 1.0
var _origin := Vector2.ZERO
var _steer_shown := 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## Back to what a game against the computer shows.
func reset_network() -> void:
	title = TITLE
	can_start = true
	circuit_locked = false
	details = ""
	address = ""
	players = []


## Shows the wheel where it is when the screen opens, without catching up.
func snap_steer(to: float) -> void:
	steer = to
	_steer_shown = to


## Follows the wheel, straight ahead being halfway between the two choices.
func arrow_x() -> float:
	return lerpf(AUTO_X, STICK_X, clampf(_steer_shown / ARROW_REACH, -1.0, 1.0) * 0.5 + 0.5)


## Slot of the gate shown in red: the lever's. Reverse has no slot: it counts as
## N in automatic, and gives -1 (none) with the stick gearbox.
func lit_slot() -> int:
	if not stick:
		if not has_lever:
			return 0
		return lever_gear - 1 if lever_gear > 0 else NEUTRAL_SLOT
	return NEUTRAL_SLOT if lever_gear == 0 else (lever_gear - 1 if lever_gear > 0 else -1)


func _process(delta: float) -> void:
	_steer_shown = lerpf(_steer_shown, steer, 1.0 - exp(-14.0 * delta))
	if visible:
		queue_redraw()


func _draw() -> void:
	var height := size.y * (1.0 - Hud.HEIGHT_RATIO)
	_ratio = minf(height / LAYOUT.y, size.x / LAYOUT.x)
	_origin = Vector2((size.x - LAYOUT.x * _ratio) * 0.5, height - LAYOUT.y * _ratio)
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	_text(SERIF, Vector2(324, 27), title, 27, Color.WHITE)
	if can_start:
		_text(SERIF, Vector2(324, 51), "TURN KEY TO START", 25, YELLOW)
		_text(PIXEL, Vector2((AUTO_X + STICK_X) * 0.5, 104), str(maxi(ceili(time_left), 0)), 10, Color("ff2020"))

	_option(AUTO_X, "AUTO", "NO CLUTCH", not stick)
	_option(STICK_X, "STICK", "MUST USE CLUTCH", stick)
	draw_set_transform(_origin, 0.0, Vector2(_ratio, _ratio))
	var arrow := PackedVector2Array()
	for p: Vector2 in [Vector2(-11, 55), Vector2(11, 55), Vector2(11, 66), Vector2(20, 66), Vector2(0, 83), Vector2(-20, 66), Vector2(-11, 66), Vector2(-11, 55)]:
		arrow.append(p + Vector2(arrow_x(), 0))
	draw_polyline(arrow, Color.WHITE, 1.6)
	_gate(STICK_X if stick else AUTO_X)
	_circuit()
	_steering_wheel()
	if not circuit_locked:
		_text(PIXEL, Vector2(330, 261), reverse_name + ": REVERSE", 8, CYAN)
	_text(PIXEL, Vector2(330, 274), "STEER TO CHOOSE", 8, CYAN)
	_text(PIXEL, Vector2(330, 287), "KEY: " + key_name, 8, CYAN)
	if address != "":
		_text(PIXEL, Vector2(330, 301), "IP: " + address, 8, YELLOW)
	_players()


## Everybody in the network game, down the left side. A yellow name has turned the key.
func _players() -> void:
	for i in players.size():
		var y := 142.0 + i * 15.0
		var player := players[i]
		draw_set_transform(_origin, 0.0, Vector2(_ratio, _ratio))
		draw_rect(Rect2(-54, y - 9, 10, 10), player.color)
		draw_rect(Rect2(-54, y - 9, 10, 10), Color.WHITE, false, 0.8)
		var pixels := roundi(8 * _ratio)
		draw_set_transform(Vector2.ZERO)
		draw_string(PIXEL, (_origin + Vector2(-40, y) * _ratio).round(), player.name, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, YELLOW if player.ready else Color.WHITE)


func _circuit() -> void:
	var x := (AUTO_X + STICK_X) * 0.5
	draw_set_transform(_origin, 0.0, Vector2(_ratio, _ratio))
	var backwards := Circuits.is_reverse(circuit)
	draw_rect(Rect2(x - 104, 136, 208, 28), RED if backwards else Color.WHITE, false, 1.2)
	for side: float in ([] if circuit_locked else [-1.0, 1.0]): # Up and down arrows.
		var tip := Vector2(x, 150 + side * 25)
		draw_colored_polygon([tip, tip + Vector2(-8, -side * 7), tip + Vector2(8, -side * 7)], YELLOW)
	var label := "REVERSE" if backwards else "CIRCUIT"
	if circuit_locked:
		label = "REVERSE CIRCUIT OF THE HOST" if backwards else "CIRCUIT OF THE HOST"
	_text(PIXEL, Vector2(x, 119), label, 8, RED if backwards else CYAN)
	_text(PIXEL, Vector2(x, 186), details, 7, CYAN)
	_text(SERIF, Vector2(x, 157), Circuits.TITLES[Circuits.base(circuit)], 20, Color.WHITE)


func _text(font: Font, at: Vector2, text: String, font_size: float, color: Color) -> void:
	var pixels := roundi(font_size * _ratio)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_set_transform(Vector2.ZERO)
	draw_string(font, (_origin + at * _ratio - Vector2(width * 0.5, 0)).round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)


func _option(x: float, label: String, detail: String, selected: bool) -> void:
	var color := Color.WHITE if selected else IDLE
	_text(SERIF, Vector2(x, 104.5), label, 24, color)
	_text(PIXEL, Vector2(x, 115.5), detail, 8, color)
	if selected:
		draw_set_transform(_origin, 0.0, Vector2(_ratio, _ratio))
		draw_rect(Rect2(x - 81, 85, 162, 33), Color.WHITE, false, 1.2)


## Gear pattern of the selected gearbox, the gear the lever is in shown in red.
func _gate(x: float) -> void:
	var slots: Array[Vector2] = [Vector2(-30, 138), Vector2(-30, 228), Vector2(30, 138), Vector2(30, 228), Vector2(0, 183)]
	var letters := ["1", "2", "3", "4", "N"] if stick else ["D", "D", "D", "D", "N"]
	var lit := lit_slot()
	draw_line(Vector2(x - 30, 138), Vector2(x - 30, 228), LINK, 1.6)
	draw_line(Vector2(x + 30, 138), Vector2(x + 30, 228), LINK, 1.6)
	draw_line(Vector2(x - 30, 183), Vector2(x + 30, 183), LINK, 1.6)
	for i in slots.size():
		draw_rect(Rect2(slots[i] + Vector2(x - 15, -15), Vector2(30, 30)), Color("701010") if i == lit else Color("2c8038"))
	for i in slots.size():
		_text(SERIF, slots[i] + Vector2(x, 9), letters[i], 27, Color("ff8080") if i == lit else LETTER)


func _steering_wheel() -> void:
	draw_set_transform(_origin, 0.0, Vector2(_ratio, _ratio))
	# Curved arrows, the one being steered towards lights up.
	for side: float in [-1.0, 1.0]:
		var color := YELLOW if _steer_shown * side > -0.15 else YELLOW.darkened(0.55)
		var from := -PI * 0.5 + side * 0.03
		var to := -PI * 0.5 + side * 0.36
		draw_arc(PIVOT, 132, from, to, 14, color, 9.0)
		var end := Vector2.from_angle(to)
		var along := end.orthogonal() * -side
		if along.x * side < 0.0:
			along = -along
		draw_colored_polygon([PIVOT + end * 143, PIVOT + end * 121, PIVOT + end * 131 + along * 25], color)
	# Wheel and hands turn with the driver.
	var turn := _steer_shown * 0.45
	var frame := Transform2D(0.0, Vector2(_ratio, _ratio), 0.0, _origin) * Transform2D(turn, PIVOT)
	draw_set_transform_matrix(frame)
	draw_colored_polygon([Vector2(-84, -26), Vector2(84, -26), Vector2(98, 14), Vector2(-98, 14)], Color("60a8f0"))
	draw_colored_polygon([Vector2(-66, -14), Vector2(66, -14), Vector2(80, 14), Vector2(-80, 14)], Color("3878c8"))
	draw_arc(Vector2.ZERO, 111, 0, TAU, 72, RIM_DARK, 17.0)
	draw_arc(Vector2.ZERO, 111, 0, TAU, 72, RIM, 11.0)
	draw_arc(Vector2.ZERO, 114, 0, TAU, 72, Color("9078ff"), 2.0)
	for side: float in [-1.0, 1.0]:
		_hand(frame * Transform2D(0.0, Vector2(side, 1), 0.0, Vector2(side * 103, -44)))
	draw_set_transform(Vector2.ZERO)


## Right hand gripping the rim, drawn around the grip. Mirrored for the left.
func _hand(at: Transform2D) -> void:
	draw_set_transform_matrix(at)
	draw_colored_polygon([Vector2(12, 18), Vector2(42, 4), Vector2(74, 70), Vector2(34, 84)], SKIN_DARK) # Forearm.
	draw_colored_polygon([Vector2(-6, -24), Vector2(14, -34), Vector2(36, -26), Vector2(48, 2), Vector2(38, 26), Vector2(10, 30), Vector2(-4, 14)], SKIN)
	for i in 4: # Fingers wrapped over the rim.
		var y := -24.0 + i * 12.0
		draw_colored_polygon([Vector2(-20, y + 3), Vector2(-14, y - 3), Vector2(12, y - 5), Vector2(14, y + 5), Vector2(-14, y + 8)], SKIN if i % 2 == 0 else SKIN.darkened(0.12))
		draw_line(Vector2(-16, y + 8), Vector2(13, y + 6), SKIN_DARK, 1.4)
	draw_colored_polygon([Vector2(2, -26), Vector2(-14, -42), Vector2(-7, -48), Vector2(16, -33)], SKIN.lightened(0.08)) # Thumb.
