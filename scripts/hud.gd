class_name Hud
extends Control
## Dashboard and on-screen messages, drawn with vector primitives after the
## instrument panel of the inspiration screenshots.

const SERIF := preload("res://assets/fonts/LiberationSerif-Regular.ttf")
## Arcade pixel font of the dashboard. Every character is a full em wide.
const PIXEL := preload("res://assets/fonts/PressStart.ttf")
## Panel size in its own units; it is scaled to HEIGHT_RATIO of the screen.
const CREDIT := "2026 - DJALEXKIDD"
const CREDIT_SIZE := 12
const CREDIT_LINE := 18.0
const PANEL := Vector2(640, 126)
const HEIGHT_RATIO := 0.29

const TRIM := Color("8a4a1c")
const TRIM_LIGHT := Color("d08848")
const STEEL := Color("6e6e74")
const STEEL_LIGHT := Color("a4a4aa")
const STEEL_DARK := Color("3a3a40")
const RED := Color("e02020")
const GREEN := Color("30d040")
const WARNING_OFF := Color("7c2018")
const WARNING_ON := Color("ff4828")
const YELLOW := Color("ffe020")

var settings: Settings
var controls: Controls

# Race state pushed by Main on every frame.
var show_dash := true
var speed := 0.0
var rpm := 0.0
var gear := 1
var automatic := true
var time_left := 0.0
var infinite_time := false
var show_time := false
var place := 0 # Rank in the race against rivals, 0 in time trial.
var best_lap := 0.0
var field_size := 0
var show_place := false
var score := 0
var lap := 1
var laps := 3
var lap_time := 0.0
var warning_crash := false
var warning_belt := false
var warning_stall := false
var next_turn := 0.0

var title := ""
var title_color := Color.WHITE
var subtitle := ""
var prompt := "" # Yellow call to action, with a hint below.
var prompt_hint := ""
var headline := "" # Line at the very top, used by INSTANT REPLAY.
var menu: Array[String] = []
var menu_index := 0
## Height of the lines of the menus, when there is room. Fingers need more.
var menu_line := 38.0
var menu_title := ""
## Colour sample at the end of some lines of the menu, by index.
var menu_samples := {}
## Standings of a network game, from the first: {text, color, mine}.
var board: Array[Dictionary] = []
var footer := ""
var show_credit := false # Signature in the bottom right corner, on the title screen.
var flash := 0.0 # White flash on impact.

var _menu_box := Rect2() # Lines of the menu drawn last.
var _message := ""
var _message_color := Color.WHITE
var _message_time := 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func notify(text: String, color: Color, duration := 2.0) -> void:
	_message = text
	_message_color = color
	_message_time = duration


func clear_message() -> void:
	_message_time = 0.0


func _process(delta: float) -> void:
	_message_time = maxf(_message_time - delta, 0.0)
	flash = maxf(flash - delta * 2.5, 0.0)
	queue_redraw()


func _draw() -> void:
	var dash_height := size.y * HEIGHT_RATIO if show_dash else 0.0
	var view := Rect2(0, 0, size.x, size.y - dash_height)
	if flash > 0.0:
		draw_rect(view, Color(1, 1, 1, flash * 0.8))
	if show_dash:
		_draw_dash(view.size.y, dash_height)
	if show_time:
		var color := YELLOW if time_left > 10.0 or fmod(time_left, 0.5) > 0.2 else RED
		_centered("∞" if infinite_time else format_countdown(time_left), view.end.y - 14.0, 46, color)
	if place > 0 and show_place:
		_centered("%s / %d" % [ordinal(place), field_size], view.end.y - 14.0, 46, YELLOW)
	if not board.is_empty():
		_draw_board()
	if headline != "":
		_centered(headline, 56.0, 46, Color.WHITE)
	if menu_title == "": # A titled menu page takes the place of these texts.
		if title != "":
			_centered(title, view.size.y * 0.33, 84, title_color)
		if subtitle != "":
			_centered(subtitle, view.size.y * 0.33 + 46.0, 30, Color.WHITE)
		if prompt != "":
			_centered(prompt, view.size.y * 0.42, 56, YELLOW)
			_centered(prompt_hint, view.size.y * 0.42 + 38.0, 26, Color.WHITE)
		if _message_time > 0.0:
			_centered(_message, view.size.y * 0.22, 44, _message_color)
	if not menu.is_empty():
		_draw_menu(view)
	if footer != "":
		_centered(footer, size.y - 18.0, 20, Color(1, 1, 1, 0.9))
	if show_credit:
		_draw_credit()


func _draw_menu(view: Rect2) -> void:
	var line := menu_line
	var top := view.size.y * 0.47 if not show_dash else view.size.y * 0.3
	if show_dash and menu_title == "" and title != "":
		top = view.size.y * 0.54 # Below the result of the race.
	if menu_title != "" and not show_dash:
		top = view.size.y * 0.3
	line = minf(line, (size.y - 50.0 - top) / menu.size()) # Long pages are tightened, down to the footer.
	var width := 580.0
	for item in menu:
		width = maxf(width, SERIF.get_string_size(item, HORIZONTAL_ALIGNMENT_LEFT, -1, 27).x + 60.0)
	var box := Rect2((size.x - width) * 0.5, top - 42, width, menu.size() * line + 26)
	if menu_title != "":
		_centered(menu_title, top - 62, 48, YELLOW)
	draw_rect(box, Color(0, 0, 0, 0.6))
	draw_rect(box, TRIM_LIGHT, false, 3.0)
	_menu_box = Rect2(box.position.x, top - 8 - line * 0.6, box.size.x, line * menu.size())
	for i in menu.size():
		var selected := i == menu_index
		if selected:
			draw_rect(Rect2(box.position.x + 6, top - 8 - line * 0.6 + i * line, box.size.x - 12, line), Color(0.8, 0.1, 0.08, 0.85))
		_centered(menu[i], top - 4 + i * line, 27, YELLOW if selected else Color.WHITE)
		if menu_samples.has(i):
			var sample := Rect2(box.end.x - 62, top - 25 + i * line, 44, 26)
			draw_rect(sample, menu_samples[i])
			draw_rect(sample, Color.WHITE, false, 2.0)


## Line of the menu under a finger, or -1.
func menu_line_at(at: Vector2) -> int:
	if menu.is_empty() or not _menu_box.grow_individual(0, 8, 0, 8).has_point(at):
		return -1
	return clampi(int((at.y - _menu_box.position.y) / _menu_box.size.y * menu.size()), 0, menu.size() - 1)


func _draw_board() -> void:
	var line := 24.0
	var width := 0.0
	for row in board:
		width = maxf(width, PIXEL.get_string_size(row.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
	draw_rect(Rect2(14, 14, width + 48, board.size() * line + 12), Color(0, 0, 0, 0.5))
	for i in board.size():
		var y := 40.0 + i * line
		draw_rect(Rect2(24, y - 15, 14, 14), board[i].color)
		draw_string(PIXEL, Vector2(48, y), board[i].text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, YELLOW if board[i].mine else Color.WHITE)


## Credit, then the version and "FFB": green when the library of the wheel extension is loaded, red when it is missing.
func _draw_credit() -> void:
	var right := size.x - 18.0
	var bottom := size.y - 18.0
	var version := "v%s " % ProjectSettings.get_setting("application/config/version")
	var wheels := Controls.wheels_supported() and not controls.touch
	var ffb_width := _credit_width("FFB") if wheels else 0.0
	_credit_text(CREDIT, Vector2(right - _credit_width(CREDIT), bottom - CREDIT_LINE), Color.WHITE)
	_credit_text(version, Vector2(right - ffb_width - _credit_width(version), bottom), Color.WHITE)
	if wheels:
		_credit_text("FFB", Vector2(right - ffb_width, bottom), GREEN if ClassDB.class_exists(&"RacingWheel") else RED)


func _credit_width(text: String) -> float:
	return PIXEL.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, CREDIT_SIZE).x


func _credit_text(text: String, at: Vector2, color: Color) -> void:
	draw_string(PIXEL, at + Vector2(2, 2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, CREDIT_SIZE, Color(0, 0, 0, 0.75))
	draw_string(PIXEL, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, CREDIT_SIZE, color)


func _centered(text: String, baseline: float, font_size: int, color: Color) -> void:
	var width := SERIF.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var at := Vector2((size.x - width) * 0.5, baseline)
	draw_string(SERIF, at + Vector2(2, 2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0, 0, 0, 0.75))
	draw_string(SERIF, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


static func ordinal(rank: int) -> String:
	return str(rank) + { 1: "ST", 2: "ND", 3: "RD" }.get(rank, "TH")


static func format_time(seconds: float) -> String:
	var hundredths := int(seconds * 100.0)
	return "%d:%02d:%02d" % [hundredths / 6000, hundredths / 100 % 60, hundredths % 100]


static func format_countdown(seconds: float) -> String:
	var whole := ceili(maxf(seconds, 0.0))
	return "%d:%02d" % [whole / 60, whole % 60]


# ---------------------------------------------------------------- dashboard

func _draw_dash(top: float, height: float) -> void:
	draw_rect(Rect2(0, top, size.x, height), STEEL_DARK)
	var ratio := minf(height / PANEL.y, size.x / PANEL.x)
	var offset := Vector2((size.x - PANEL.x * ratio) * 0.5, top)
	draw_set_transform(offset, 0.0, Vector2(ratio, ratio))
	var margin := offset.x / ratio
	draw_rect(Rect2(-margin, 0, PANEL.x + margin * 2.0, 5), TRIM)
	draw_rect(Rect2(-margin, 1.2, PANEL.x + margin * 2.0, 1.4), TRIM_LIGHT)

	# Scores.
	_plate(Rect2(5, 9, 142, 112))
	_readout(Rect2(11, 15, 130, 31), "SCORE", str(score))
	_readout(Rect2(11, 50, 130, 31), "LAP %d/%d TIME" % [mini(lap, laps), laps] if laps > 0 else "LAP %d TIME" % lap, format_time(lap_time))
	if place > 0:
		_readout(Rect2(11, 85, 130, 31), "POSITION", "%d/%d" % [place, field_size])
	else:
		_readout(Rect2(11, 85, 130, 31), "BEST LAP", format_time(best_lap) if best_lap > 0.0 else "-:--:--")

	# Small gauges.
	var strain := clampf(rpm / Car.REDLINE, 0.0, 1.0)
	_small_gauge(Vector2(177, 37), "AMP", 0.45 + strain * 0.25)
	_small_gauge(Vector2(177, 93), "TMP", 0.35 + strain * 0.2)
	_small_gauge(Vector2(463, 37), "OIL", 0.4 + strain * 0.35)
	_small_gauge(Vector2(463, 93), "GAS", clampf(0.95 - 0.2 * (lap - 1), 0.1, 1.0))

	# Tachometer and speedometer.
	_plate(Rect2(207, 9, 226, 112))
	_big_gauge(Vector2(262, 68), "RPM", 8, 1.0, rpm / 1000.0, 7.0, 1)
	if settings.metric:
		_big_gauge(Vector2(378, 68), "KM/H", 240, 20.0, absf(speed) * 3.6, INF, 2)
	else:
		_big_gauge(Vector2(378, 68), "MPH", 150, 10.0, absf(speed) * 2.23694, INF, 2)

	# Steering position and upcoming turn, between the dials.
	var on := Color("4890ff")
	var off := Color("182848")
	draw_colored_polygon([Vector2(298, 18), Vector2(308, 12), Vector2(308, 24)], on if next_turn < 0.0 else off)
	draw_colored_polygon([Vector2(342, 18), Vector2(332, 12), Vector2(332, 24)], on if next_turn > 0.0 else off)
	draw_line(Vector2(310, 18), Vector2(330, 18), STEEL_DARK, 3.0)
	var needle := 320.0 + controls.steer * 10.0
	draw_line(Vector2(needle, 13), Vector2(needle, 23), RED, 2.0)
	draw_rect(Rect2(302, 107, 36, 12), Color("2050d0"))
	_label(Vector2(320, 116.5), "BEAM", 7, Color.WHITE)

	# Warning lights.
	_plate(Rect2(493, 9, 66, 112))
	var lights := {
		"FUEL": show_time and time_left < 10.0, "OIL": rpm > 6900.0 or warning_stall, "AMP": warning_stall,
		"TEMP": rpm > 7100.0, "BELT": warning_belt, "HZRD": warning_crash,
	}
	var y := 15.0
	for key: String in lights:
		draw_rect(Rect2(504, y, 44, 14), WARNING_ON if lights[key] else WARNING_OFF)
		_label(Vector2(526, y + 10.5), key, 8, Color.WHITE if lights[key] else Color("e07040"))
		y += 17.0

	# Gate of the gearbox.
	_plate(Rect2(565, 9, 70, 112))
	_label(Vector2(600, 26), "AUTO" if automatic else "STICK", 8, Color.WHITE)
	var gate := { 1: Vector2(584, 45), 2: Vector2(584, 91), 3: Vector2(616, 45), 4: Vector2(616, 91), 0: Vector2(600, 68) }
	draw_line(gate[1], gate[2], STEEL_LIGHT, 2.0)
	draw_line(gate[3], gate[4], STEEL_LIGHT, 2.0)
	draw_line(Vector2(584, 68), Vector2(616, 68), STEEL_LIGHT, 2.0)
	for key: int in gate:
		var active := key == gear
		draw_circle(gate[key], 9.5, Color("ff8c18") if active else Color("184818"))
		var text := "N" if key == 0 else str(key)
		if key == 0 and gear < 0:
			text = "R"
			draw_circle(gate[key], 9.5, RED)
		_label(gate[key] + Vector2(0.5, 4.2), text, 9, Color.WHITE if active or text == "R" else Color("70d070"))
	draw_set_transform(Vector2.ZERO)


func _plate(rect: Rect2) -> void:
	draw_rect(rect, STEEL)
	draw_rect(rect, STEEL_LIGHT, false, 1.5)
	draw_line(Vector2(rect.position.x, rect.end.y), rect.end, STEEL_DARK, 1.5)
	draw_line(Vector2(rect.end.x, rect.position.y), rect.end, STEEL_DARK, 1.5)
	for x: float in [rect.position.x + 4, rect.end.x - 4]:
		for y: float in [rect.position.y + 4, rect.end.y - 4]:
			draw_circle(Vector2(x, y), 1.6, STEEL_DARK)


func _readout(rect: Rect2, first: String, second: String) -> void:
	draw_rect(rect, Color.BLACK)
	draw_rect(rect, STEEL_LIGHT, false, 1.0)
	_label(rect.position + Vector2(rect.size.x * 0.5, 13), first, 9, Color.WHITE)
	_label(rect.position + Vector2(rect.size.x * 0.5, 26.5), second, 9, Color.WHITE)


## Centred text, drawn at its final size so that the pixel font stays crisp.
func _label(at: Vector2, text: String, font_size: float, color: Color) -> void:
	var ratio := minf(size.y * HEIGHT_RATIO / PANEL.y, size.x / PANEL.x)
	var origin := Vector2((size.x - PANEL.x * ratio) * 0.5, size.y * (1.0 - HEIGHT_RATIO))
	var pixels := roundi(font_size * ratio)
	var width := PIXEL.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_set_transform(Vector2.ZERO)
	draw_string(PIXEL, (origin + at * ratio - Vector2(width * 0.5, 0)).round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)
	draw_set_transform(origin, 0.0, Vector2(ratio, ratio))


func _small_gauge(center: Vector2, text: String, value: float) -> void:
	_plate(Rect2(center - Vector2(26, 27), Vector2(52, 54)))
	draw_circle(center, 20, STEEL_LIGHT)
	draw_circle(center, 18.5, Color.BLACK)
	draw_arc(center, 14, deg_to_rad(200), deg_to_rad(250), 8, RED, 3.0)
	draw_arc(center, 14, deg_to_rad(250), deg_to_rad(340), 12, Color.WHITE, 2.0)
	var angle := deg_to_rad(lerpf(200, 340, value))
	draw_line(center, center + Vector2.from_angle(angle) * 15, YELLOW, 2.0)
	_label(center + Vector2(0, 13), text, 7, Color.WHITE)


func _big_gauge(center: Vector2, text: String, maximum: int, step: float, value: float, red_from: float, label_every: int) -> void:
	var radius := 50.0
	var from := 140.0
	var to := 400.0
	draw_circle(center, radius + 2.0, STEEL_LIGHT)
	draw_circle(center, radius, Color.BLACK)
	draw_arc(center, radius - 5, deg_to_rad(from), deg_to_rad(to), 48, Color.WHITE, 1.5)
	if red_from < maximum:
		draw_arc(center, radius - 5, deg_to_rad(lerpf(from, to, red_from / maximum)), deg_to_rad(to), 12, RED, 4.0)
	var steps := int(maximum / step)
	for i in steps + 1:
		var direction := Vector2.from_angle(deg_to_rad(lerpf(from, to, float(i) / steps)))
		var color := RED if i * step >= red_from else Color.WHITE
		draw_line(center + direction * (radius - 10), center + direction * (radius - 4), color, 1.6)
		if i % label_every == 0:
			_label(center + direction * (radius - 18) + Vector2(0, 3), str(int(i * step)), 6, color)
	_label(center + Vector2(0, 32), text, 7, Color.WHITE)
	var angle := deg_to_rad(lerpf(from, to, clampf(value / maximum, 0.0, 1.02)))
	var tip := Vector2.from_angle(angle)
	draw_colored_polygon([center + tip * 36, center + tip.orthogonal() * 3.5, center - tip * 8, center - tip.orthogonal() * 3.5], RED)
	draw_circle(center, 4.5, Color("a01010"))
