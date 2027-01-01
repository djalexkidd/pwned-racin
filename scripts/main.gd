class_name Main
extends Node3D
## Game flow: title, transmission choice, countdown, three laps against the clock or against
## computer-driven rivals, crashes and instant replays, results. The same against other players, see Network.

enum State { TITLE, TRANSMISSION, COUNTDOWN, RACING, CRASHED, REPLAY, GAME_OVER, FINISHED, NAME_ENTRY, HALL, TEXT_ENTRY }
## TIME_TRIAL has a clock, traffic and the hall of fame. RACE has rivals instead. On the network, a
## TIME_TRIAL is about the best lap in a given time, without traffic, among see-through cars.
enum Mode { TIME_TRIAL, RACE }

const LAPS := 3
## Throttle that counts as trying to drive with the lever in N.
const TOUCH_MENU_LINE := 50.0 # Height of the lines of the menus on a phone.
const DRIVE_ATTEMPT := 0.1
const CHOICE_TIME := 10.0
const LANE := 2.75
const OFF_ROAD_LIMIT := 6.0
const VIEW_FOV := 62.0
## Title screen: tilted aerial view of the whole circuit.
const AERIAL_TILT := deg_to_rad(48.0)
const AERIAL_FOV := 48.0
const SHADOW_DISTANCE := 160.0
## Game loops per second while pictures are skipped: nothing else paces the loop then.
const RETRO_LOOP_RATE := 120
## Physics ticks between two messages about our car.
const SEND_EVERY := 4
## Entered on TIME TRIAL in the main menu, the last press selecting it: a race without time limit.
const KONAMI_CODE: Array[StringName] = [
	&"up", &"up", &"down", &"down", &"left", &"right", &"left", &"right", &"back", &"accept",
]

var settings := Settings.new()
var controls := Controls.new()
var sfx := Sfx.new()
var hud := Hud.new()
var hall := HallOfFame.new()
var hall_screen := HallScreen.new()
var windshield := Windshield.new()
var sun := DirectionalLight3D.new()
var transmission := TransmissionScreen.new()
var text_entry := TextEntry.new()
var net := Network.new()
var remote_cars := RemoteCars.new()
var track: Track
var scenery: Scenery
var car := Car.new()
var traffic: Traffic
var rivals: Rivals # In the tree during races only.
var replay := Replay.new()
var autopilot: Autopilot
var camera := Camera3D.new()

var state := State.TITLE
var mode := Mode.TIME_TRIAL
var paused := false
## Lets the computer drive a real race, for automated tests.
var autopilot_race := false
var time_left := 0.0
## Until the return to the title screen, thanks to KONAMI_CODE.
var infinite_time := false
var race_time := 0.0
var lap_time := 0.0
var lap := 1
var score := 0.0
var next_checkpoint := 0
var progress := 0.0 # Furthest distance reached in the lap.
var hint := 0
var crash_count := 0
var crash_reason := ""

## Buttons on the screen of a phone, null on a computer.
var touch: TouchControls

var _world := Node3D.new()
var _circuits := {} # Id to [track, scenery, traffic], built when first needed.
var _state_time := 0.0
var _trail: Array[Transform3D] = []
var _off_road := 0.0
var _fell_from_loop := false # Left the road inside the loop: let the accident happen.
var _wrong_way := 0.0
var _last_second := 0
var _menu_page := "" # "", "main", "pause", "options", "over"
var _menu_back := ""
var _net_menu := NetworkMenu.new()
var _race_began := -1.0 # On the clock of the network game, negative before the start is known.
var _lap_began := 0.0 # Same, counted from the start of the race.
var _timed_out := false # The network time trial is over.
var _menu_index := 0
var _menu_presses: Array[StringName] = [] # The last ones, to recognise KONAMI_CODE.
var _orbit := 0.0
var _steer_side := 0
var _retro := false # Pictures are being skipped, see _pace_picture().
var _picture_age := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	settings.load_from_disk()
	hall.persistent = settings.persistent
	hall.load_from_disk()
	randomize()
	_world.name = "World"
	_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_world)

	controls.settings = settings
	add_child(controls)
	add_child(sfx)
	_apply_volumes()
	_add_sky()
	car.controls = controls
	car.settings = settings
	_world.add_child(car)
	car.set_paint(VehicleModels.car_color(settings.car_color))
	rivals = Rivals.new(car, controls)
	_add_network()
	camera.near = 0.1
	add_child(camera)
	replay.car = car
	replay.camera = camera
	replay.rivals = rivals
	load_circuit(settings.circuit)
	add_child(replay)
	replay.voice_cue.connect(sfx.play_pwned)
	replay.impact.connect(_on_replay_impact)
	replay.finished.connect(_end_replay)
	car.crashed.connect(_on_crash)
	car.stalled_out.connect(sfx.play.bind("stall"))
	car.gears_ground.connect(_on_gears_ground)
	car.cow_hit.connect(_on_cow_hit)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud.settings = settings
	hud.controls = controls
	hud.laps = LAPS
	hud.field_size = Rivals.COUNT + 1
	layer.add_child(windshield)
	layer.add_child(transmission)
	hall_screen.hall = hall
	hall_screen.controls = controls
	layer.add_child(hall_screen)
	text_entry.controls = controls
	layer.add_child(text_entry)
	layer.add_child(hud)
	if Controls.wants_touch():
		_add_touch(layer)
	go_to_title()


func _add_touch(layer: CanvasLayer) -> void:
	get_tree().quit_on_go_back = false # See _notification().
	touch = TouchControls.new()
	touch.settings = settings
	touch.hud = hud
	touch.menu_tapped.connect(_on_menu_tapped)
	touch.key_tapped.connect(_on_key_tapped)
	controls.touch = touch
	hud.menu_line = TOUCH_MENU_LINE
	layer.add_child(touch)


func _add_network() -> void:
	net.settings = settings
	add_child(net)
	net.joined.connect(_open_lobby)
	net.lobby_opened.connect(_open_lobby)
	net.lost.connect(_on_net_lost)
	net.race_prepared.connect(_on_race_prepared)
	net.states_received.connect(_on_net_states)
	net.player_arrived.connect(_on_player_arrived)
	net.player_left.connect(_on_player_left)
	remote_cars.net = net
	remote_cars.rivals = rivals
	remote_cars.controls = controls
	remote_cars.settings = settings
	_world.add_child(remote_cars)
	_net_menu.net = net
	_net_menu.settings = settings


## Swaps the track, its scenery and its traffic. Each is only built once.
func load_circuit(id: String) -> void:
	if track != null and track.id == id:
		return
	if track != null:
		for node: Node in _circuits[track.id]:
			_world.remove_child(node)
	if not _circuits.has(id):
		var built := Circuits.create(id)
		_circuits[id] = [built, Scenery.new(built), Traffic.new(built)]
	track = _circuits[id][0]
	scenery = _circuits[id][1]
	scenery.metric = settings.metric
	traffic = _circuits[id][2]
	traffic.player = car
	track.set_flight(car, 0.0)
	for node: Node in _circuits[id]:
		_world.add_child(node)
	autopilot = Autopilot.new(track, car, traffic)
	replay.clear()
	replay.traffic = traffic
	camera.far = track.view_distance
	hint = 0


## Replaces the traffic by the rivals, or the other way round.
func _set_rivals(present: bool) -> void:
	traffic.set_present(not present)
	if present == rivals.is_inside_tree():
		return
	if present:
		_world.add_child(rivals)
	else:
		_world.remove_child(rivals)
		autopilot = Autopilot.new(track, car, traffic)
		hud.place = 0
		hud.show_place = false


func _exit_tree() -> void:
	_set_retro(false)
	if not rivals.is_inside_tree():
		rivals.free()
	for id: String in _circuits:
		for node: Node in _circuits[id]:
			if not node.is_inside_tree():
				node.free()


func _add_sky() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("5c8ad0")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c8d4f0")
	environment.ambient_light_energy = 0.55
	var holder := WorldEnvironment.new()
	holder.environment = environment
	add_child(holder)
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.light_energy = 0.95
	sun.light_color = Color("fff6e4")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = SHADOW_DISTANCE
	add_child(sun)


# --------------------------------------------------------------- transitions

func go_to_title() -> void:
	net.leave()
	remote_cars.clear()
	car.hands_off = false
	hud.board = []
	hud.laps = LAPS
	_set_state(State.TITLE)
	_set_paused(false)
	_set_rivals(false)
	track.use_route(0) # The one with traffic.
	traffic.reset()
	traffic.active = true
	_place_car(track.length - 60.0)
	car.engine_on = true
	car.crash_enabled = false
	autopilot.skill = 0.75
	autopilot.restart(track.length - 60.0)
	sfx.silence_car()
	infinite_time = false
	hud.show_time = false
	hud.show_dash = false
	hud.title = "PWNED RACIN'"
	hud.title_color = Hud.YELLOW
	_open_menu("main")


## Asks for AUTO or STICK and for the circuit. The ignition key starts the race.
func choose_transmission(cheating := false) -> void:
	sfx.play_credit(cheating)
	_close_menu()
	_set_paused(false)
	remote_cars.clear()
	_set_rivals(false)
	hud.board = []
	car.hands_off = false
	car.crash_enabled = false
	_place_car(track.start_distance - 8.0)
	hud.show_dash = true
	hud.show_time = false
	hud.title = ""
	hud.subtitle = ""
	hud.clear_message()
	score = 0.0
	lap = 1
	lap_time = 0.0
	sfx.silence_car()
	transmission.stick = not settings.automatic
	transmission.circuit = settings.circuit
	transmission.reset_network()
	transmission.time_left = CHOICE_TIME
	transmission.key_name = _key_name()
	transmission.reverse_name = _reset_name()
	_steer_side = 0 # A wheel already turned chooses at once, as the arrow shows.
	transmission.snap_steer(controls.steer)
	transmission.lever_gear = controls.shifter_gear
	transmission.has_lever = controls.has_shifter
	_set_state(State.TRANSMISSION)


func _side_of(steer: float) -> int:
	return 0 if absf(steer) < 0.2 else int(signf(steer))


## AUTO or STICK, by steering or with the arrows.
func _choose_gearbox() -> void:
	var chosen := int(controls.take(&"right")) - int(controls.take(&"left"))
	# React to turning the wheel: once centred again, the choice stays.
	var side := _side_of(controls.steer)
	if side != _steer_side:
		_steer_side = side
		if side != 0:
			chosen = side
	if chosen != 0 and transmission.stick != (chosen > 0):
		transmission.stick = chosen > 0
		sfx.play("tick")


func _update_transmission(delta: float) -> void:
	transmission.steer = controls.steer
	transmission.lever_gear = controls.shifter_gear
	transmission.has_lever = controls.has_shifter
	if net.active():
		_update_lobby(delta)
		return
	_choose_gearbox()
	var move := int(controls.take(&"down")) - int(controls.take(&"up"))
	if move != 0:
		transmission.circuit = Circuits.next(transmission.circuit, move)
		sfx.play("tick")
	if _take_reverse():
		transmission.circuit = Circuits.turned(transmission.circuit)
	if controls.focused:
		transmission.time_left -= delta
	if controls.take(&"back") or controls.take(&"pause"):
		go_to_title()
	elif controls.take(&"ignition") or transmission.time_left <= 0.0:
		settings.automatic = not transmission.stick
		settings.circuit = transmission.circuit
		settings.save_to_disk()
		start_race()
		sfx.play("starter")


## REVERSE is on the button that puts the car back on the road, which has no other use in these screens.
func _take_reverse() -> bool:
	if not controls.take(&"reset"):
		return false
	controls.take(&"back") # The same button on the SideWinder.
	sfx.play("tick")
	return true


func start_race() -> void:
	var race := mode == Mode.RACE
	remote_cars.clear()
	_set_rivals(false) # Each circuit gets its own traffic back.
	load_circuit(net.circuit if net.active() else settings.circuit)
	_set_rivals(race)
	if net.active():
		traffic.set_present(false)
	hud.laps = 0 if net.active() and not race else LAPS
	hud.field_size = Rivals.COUNT + 1
	hud.board = []
	_race_began = -1.0
	_lap_began = 0.0
	_timed_out = false
	_close_menu()
	_set_paused(false)
	replay.clear()
	traffic.reset()
	traffic.active = true
	time_left = track.start_time
	race_time = 0.0
	lap_time = 0.0
	lap = 1
	score = 0.0
	next_checkpoint = 0
	crash_count = 0
	hud.show_dash = true
	hud.show_time = not race
	hud.show_place = race
	hud.title = ""
	hud.subtitle = ""
	hud.clear_message()
	car.crash_enabled = true
	car.engine_on = false
	car.driver_override = {}
	if race:
		rivals.player_track = track
		rivals.difficulty = settings.net_difficulty if net.active() else settings.bot_difficulty
		rivals.line_up(track.id, _rival_colors())
		if not net.active():
			hud.field_size = rivals.field.size() + 1
		autopilot = rivals.player_driver(track)
	progress = _grid_distance()
	_place_car(progress, Rivals.grid_lateral(_grid_place()) if race else LANE)
	if race:
		_update_place()
	_last_second = 4
	_set_state(State.COUNTDOWN)


func _set_state(next: State) -> void:
	controls.release_wheel() # Never carry a force over into the next screen.
	state = next
	_state_time = 0.0
	hud.headline = ""
	transmission.visible = next == State.TRANSMISSION
	if next != State.CRASHED:
		windshield.visible = false
	var aerial := next == State.TITLE
	sun.directional_shadow_max_distance = track.aerial_distance * 2.0 if aerial else SHADOW_DISTANCE
	camera.near = 5.0 if aerial else 0.1
	text_entry.visible = next == State.TEXT_ENTRY
	controls.mute_keyboard(next == State.TEXT_ENTRY)
	hall_screen.visible = next in [State.NAME_ENTRY, State.HALL]
	controls.flush()


## Where the player starts from: the last place of the grid in a race.
func _grid_distance() -> float:
	return Rivals.grid_distance(track, _grid_place()) if mode == Mode.RACE else _first_line() - 8.0


## Place on the grid of a race, from 0. In a network game, the players stand behind the bots.
func _grid_place() -> int:
	if not net.active():
		return rivals.field.size() # Not the option, which may change during the race.
	var ids := net.roster.keys()
	ids.sort()
	return ids.find(net.my_id())


## Where the first lap starts. A network time trial starts from the finish line, to make every lap a full one.
func _first_line() -> float:
	return 0.0 if net.active() and mode == Mode.TIME_TRIAL else track.start_distance


## Colours of the cars driven by this machine, besides ours.
func _rival_colors() -> Array[int]:
	if not net.active():
		return VehicleModels.free_colors([settings.car_color], settings.bot_count)
	var out: Array[int] = []
	while net.hosting() and net.roster.has(-1 - out.size()):
		out.append(net.roster[-1 - out.size()].color)
	return out


func _update_place() -> void:
	rivals.player_distance = rivals.race_distance(track, lap, progress)
	if net.active():
		net.distances[net.my_id()] = rivals.player_distance
	hud.place = net.my_place() if net.active() else rivals.player_place()


func _place_car(s: float, lateral := LANE) -> void:
	hint = track.index_at(s)
	car.place(track.place_frame(s, lateral), lateral)
	traffic.clear_around(car.global_position)
	autopilot.restart(s)
	_trail.clear()
	_off_road = 0.0
	_fell_from_loop = false
	_wrong_way = 0.0


## Puts the car back on the road after a crash or on request, waiting for the ignition key.
func respawn() -> void:
	replay.clear()
	# Never before the start line in the first lap, nor before the finish line in others.
	var line := _first_line() if lap == 1 else 0.0
	if progress <= line + 20.0:
		progress = _grid_distance() if lap == 1 else line - 8.0
	else:
		progress = track.respawn_distance(track.wrap_distance(progress))
	_place_car(progress)
	car.engine_on = true
	car.cut_engine()
	if mode == Mode.RACE:
		rivals.ghost_player()
	_set_state(State.RACING)


func _on_crash(reason: String) -> void:
	if state != State.RACING:
		car.has_crashed = false # Bumped on the start line: not a crash.
		return
	crash_count += 1
	crash_reason = reason
	replay.mark_crash()
	sfx.play("crash")
	hud.flash = 1.0
	hud.clear_message()
	_set_state(State.CRASHED)
	hud.title = ""
	hud.subtitle = ""
	windshield.shatter()


## Live only: the replay stays silent about the cow.
func _on_cow_hit() -> void:
	if state != State.REPLAY:
		sfx.play_moo()


func _on_gears_ground() -> void:
	sfx.play("grind")
	hud.notify("USE THE CLUTCH", Color.WHITE, 1.2)


func _key_name() -> String:
	if touch:
		if not touch.shown:
			return "BUTTON A"
		return "START BUTTON" if state != State.RACING else "KEY BUTTON"
	return str(controls.layout.key_name) if controls.analog_wheel else "ENTER"


func _reset_name() -> String:
	if touch:
		return "BUTTON" if touch.shown else "SELECT"
	return str(controls.layout.reset_name) if controls.analog_wheel else "R/SELECT"


func _turn_key() -> void:
	if not car.stalled:
		return
	if car.start_engine():
		sfx.play("starter")
	else:
		hud.notify("CLUTCH DOWN TO START", Color.WHITE, 1.2)


func _start_replay() -> void:
	_set_state(State.REPLAY)
	hud.title = ""
	hud.headline = "INSTANT REPLAY"
	car.freeze = true
	traffic.active = false
	rivals.hold(true)
	sfx.silence_car()
	sfx.stop_moo() # It may outlast the crash.
	sfx.start_replay_jingle()
	controls.release_wheel()
	controls.set_leds(0)
	replay.start(sfx.choose_pwned())


## The announcer, started earlier by `voice_cue`, says "PWNED" right now.
func _on_replay_impact() -> void:
	sfx.play("crash", -8.0) # Quieter than the live crash, to hear the word.
	sfx.play_explosion()
	hud.flash = 0.8
	hud.title = "PWNED!"
	hud.title_color = Hud.RED


func _end_replay() -> void:
	replay.stop()
	sfx.stop_replay()
	hud.title = ""
	hud.flash = 0.0
	traffic.active = true
	rivals.hold(false)
	respawn()


func _finish_race() -> void:
	_set_state(State.FINISHED)
	if net.active():
		_close_menu()
		net.report_finish(race_time)
	if mode == Mode.RACE:
		_show_result()
	else:
		_show_record()
	hud.title_color = Hud.YELLOW
	sfx.play("lap")
	car.crash_enabled = false
	track.use_route(0)
	hint = track.index_at(progress)
	autopilot.restart(progress)
	autopilot.skill = 0.7


func _show_result() -> void:
	_update_place()
	hud.show_place = false
	hud.title = _result_title()
	hud.subtitle = "Total %s" % Hud.format_time(race_time)


func _result_title() -> String:
	return "YOU WIN!" if hud.place == 1 else "FINISHED %s" % Hud.ordinal(hud.place)


func _show_record() -> void:
	var bonus := 0.0 if infinite_time else time_left * 100.0
	score += bonus
	var best: float = settings.best_races[track.id]
	var record := best <= 0.0 or race_time < best
	if record:
		settings.best_races[track.id] = race_time
	settings.save_to_disk()
	hud.show_time = false
	hud.title = "FINISH!"
	hud.subtitle = "Total %s%s   Time bonus %d" % [Hud.format_time(race_time), "  NEW RECORD!" if record else "", bonus]


## After the finish of a time trial: initials on their own screen if it is good enough.
func _enter_hall() -> void:
	if mode == Mode.RACE or net.active():
		_open_menu("over")
		return
	var final_score := _shown_score()
	var rank := hall.rank_of(track.id, settings.automatic, race_time, final_score)
	if rank < 0:
		_open_menu("over")
		return
	_hide_race()
	_set_state(State.NAME_ENTRY)
	hall_screen.start_entry(track.id, settings.automatic, race_time, final_score, rank)
	if touch and touch.shown:
		hall_screen.footer = ""
		return
	hall_screen.footer = "TURN THE WHEEL: LETTER   GAS OR %s: OK" % _key_name() if controls.analog_wheel else "LEFT / RIGHT: LETTER   ENTER OR GAS: OK"


func show_hall() -> void:
	_close_menu()
	_hide_race()
	_set_state(State.HALL)
	hall_screen.show_tables() # The last race entered stays highlighted.
	hall_screen.circuit = settings.circuit
	if touch and touch.shown:
		hall_screen.footer = ""
		return
	hall_screen.footer = "LEFT / RIGHT: CIRCUIT   %s: REVERSE   %s: BACK" % [_reset_name(), _key_name()]


func _hide_race() -> void:
	hud.title = ""
	hud.subtitle = ""
	hud.show_dash = false
	hud.show_time = false
	hud.clear_message()
	sfx.silence_car()


func _shown_score() -> int:
	return int(score / 10.0) * 10


func _update_name_entry(delta: float) -> void:
	match hall_screen.update_entry(delta):
		"move":
			sfx.play("tick")
		"letter", "erase":
			sfx.play("select")
		"done":
			hall_screen.rank = hall.add(track.id, settings.automatic, hall_screen.letters, race_time, _shown_score())
			sfx.play("lap")
			show_hall()


func _update_hall() -> void:
	var change := int(controls.take(&"right")) - int(controls.take(&"left"))
	if change != 0:
		hall_screen.circuit = Circuits.next(hall_screen.circuit, change)
		sfx.play("tick")
	if _take_reverse():
		hall_screen.circuit = Circuits.turned(hall_screen.circuit)
	var accept := controls.take(&"accept")
	accept = controls.take(&"ignition") or accept
	var back := controls.take(&"back") or controls.take(&"pause")
	if accept or back:
		go_to_title()


func _game_over() -> void:
	_set_state(State.GAME_OVER)
	sfx.play("over")
	settings.save_to_disk()
	hud.title = "TIME UP"
	hud.title_color = Hud.RED
	hud.subtitle = "Lap %d of %d" % [lap, LAPS]
	car.crash_enabled = false
	controls.release_wheel()


# ------------------------------------------------------------- network games

func _on_net_lost(reason: String) -> void:
	go_to_title()
	_open_notice(reason)


func _open_notice(text: String) -> void:
	_net_menu.notice = text
	_open_menu("notice")


func _host_game() -> void:
	net.mode = Mode.RACE if settings.net_race else Mode.TIME_TRIAL
	net.circuit = settings.circuit
	net.minutes = settings.net_minutes
	net.bots = settings.net_bots
	settings.save_to_disk()
	if net.host():
		_open_lobby()
	else:
		_open_notice("PORT %d IS TAKEN" % Network.PORT)


func _connect_to(address: String) -> void:
	net.search(false)
	if net.join(address):
		_net_menu.notice = "CALLING %s" % address
		_open_menu("connecting")
	else:
		_open_notice("NO ANSWER")


func _open_text_entry(address: bool) -> void:
	_close_menu()
	hud.title = ""
	hud.subtitle = ""
	text_entry.start(address, settings.net_address if address else ("" if settings.player_name == Network.DEFAULT_NAME else settings.player_name))
	_set_state(State.TEXT_ENTRY)


func _update_text_entry(delta: float) -> void:
	var outcome := text_entry.update(delta)
	match outcome:
		"move", "letter":
			sfx.play("tick")
		"done", "cancel":
			sfx.play("select")
			var address := text_entry.for_address
			if outcome == "done":
				if address:
					settings.net_address = text_entry.text
				else:
					settings.player_name = Network.clean_name(text_entry.text)
				settings.save_to_disk()
			go_to_title()
			_open_menu("join" if address else "network")
			if address and outcome == "done":
				_connect_to(settings.net_address)


## The transmission screen, where players wait for each other.
func _open_lobby() -> void:
	mode = net.mode
	infinite_time = false
	choose_transmission()


func _update_lobby(_delta: float) -> void:
	var ready: bool = net.me().get("ready", false)
	var over := net.late and mode == Mode.TIME_TRIAL and net.end_at > 0.0 and net.clock > net.end_at
	transmission.can_start = not ready and not over and (net.late or not net.alone())
	transmission.title = TransmissionScreen.TITLE
	if over:
		transmission.title = "WAITING FOR THE HOST..."
	elif ready or net.alone():
		transmission.title = "WAITING FOR PLAYERS..."
	transmission.circuit_locked = not net.hosting()
	transmission.circuit = net.circuit
	transmission.address = Network.local_address() if net.hosting() else ""
	transmission.time_left = (net.end_at if net.late else net.choice_end) - net.clock
	transmission.details = "RACE - %d LAPS - %d BOTS" % [LAPS, net.bots] if mode == Mode.RACE else "BEST LAP IN %d MIN" % net.minutes
	transmission.players = []
	for id: int in net.roster:
		var entry: Dictionary = net.roster[id]
		if id > 0:
			transmission.players.append({ name = entry.name, color = VehicleModels.car_color(entry.color), ready = entry.ready })
	if net.hosting() and _take_reverse():
		net.set_circuit(Circuits.turned(net.circuit))
	if controls.take(&"back") or controls.take(&"pause"):
		go_to_title()
		_open_menu("network")
		return
	if not ready:
		_choose_gearbox()
	var move := int(controls.take(&"down")) - int(controls.take(&"up"))
	if move != 0 and net.hosting():
		net.set_circuit(Circuits.next(net.circuit, move))
		sfx.play("tick")
	if controls.take(&"ignition") and transmission.can_start:
		if net.late:
			_on_race_prepared()
		else:
			net.report_ready()
			sfx.play("select")


## Everybody lines up, including those who had not turned their key yet.
func _on_race_prepared() -> void:
	settings.automatic = not transmission.stick
	if net.hosting():
		settings.circuit = net.circuit
	settings.save_to_disk()
	start_race()
	sfx.play("starter")
	net.report_loaded()


## Seconds before the start, INF while someone is still loading.
func _countdown_left() -> float:
	if not net.active():
		return Network.COUNTDOWN - _state_time
	if _race_began < 0.0 and net.phase == Network.Phase.PLAYING:
		_race_began = net.clock + Network.COUNTDOWN if net.late else net.go_at
	return _race_began - net.clock if _race_began >= 0.0 else INF


## Every physics tick of a network game: its clocks, and news of our cars for the others.
func _update_net_race() -> void:
	# The game goes on behind the menus.
	car.hands_off = state == State.RACING and _menu_page != ""
	if state not in [State.COUNTDOWN, State.RACING, State.CRASHED, State.FINISHED]:
		return
	if mode == Mode.TIME_TRIAL:
		time_left = clampf(net.end_at - net.clock, 0.0, net.minutes * 60.0) if net.end_at > 0.0 else net.minutes * 60.0
	if state in [State.RACING, State.CRASHED]:
		race_time = net.clock - _race_began
		lap_time = race_time - _lap_began
		if mode == Mode.TIME_TRIAL:
			_check_clock()
	_send_cars()


func _send_cars() -> void:
	var race := mode == Mode.RACE
	var here := track.locate(car.global_position, hint)
	if race:
		_update_place()
	var send := Engine.get_physics_frames() % SEND_EVERY == 0
	var flags := (RemoteCar.Flag.GHOST if race and rivals.is_ghost(car) else 0) | (RemoteCar.Flag.WRECK if car.has_crashed else 0)
	var data := RemoteCar.encode(car, net.my_id(), net.clock, rivals.player_distance if race else progress, here.lateral, track.length, flags) if send else PackedByteArray()
	for i in rivals.field.size() if race else 0:
		var id := -1 - i
		var rival := rivals.field[i]
		net.distances[id] = rivals.distance_of(i)
		if rival.finished and net.roster[id].finish <= 0.0:
			net.bot_finished(id, net.clock - _race_began)
		if send:
			flags = (RemoteCar.Flag.GHOST if rivals.is_ghost(rival.car) else 0) | (RemoteCar.Flag.WRECK if rival.car.has_crashed else 0)
			data.append_array(RemoteCar.encode(rival.car, id, net.clock, net.distances[id], rivals.lateral_of(rival.car), rival.driver.track.length, flags))
	if send:
		net.send_states(data)


func _on_net_states(sender: int, data: PackedByteArray) -> void:
	if state in [State.COUNTDOWN, State.RACING, State.CRASHED, State.FINISHED]:
		remote_cars.receive(sender, data)


func _on_player_arrived(id: int) -> void:
	if state == State.TRANSMISSION:
		sfx.play("checkpoint")
	else:
		hud.notify("%s JOINED" % net.roster[id].name, Color.WHITE)


func _on_player_left(id: int, player_name: String) -> void:
	remote_cars.remove(id)
	hud.notify("%s LEFT" % player_name, Color.WHITE)


## Time up in a network time trial: the best lap wins.
func _finish_net_trial() -> void:
	_timed_out = true
	_set_state(State.FINISHED)
	_close_menu()
	windshield.visible = false
	hud.show_time = false
	hud.title_color = Hud.YELLOW
	hud.subtitle = ""
	sfx.play("lap")
	car.crash_enabled = false


## Straight to the start line for a new lap, in a network time trial.
func _restart_lap() -> void:
	_resume()
	lap_time = 0.0
	_lap_began = race_time
	next_checkpoint = 0
	progress = -8.0
	_place_car(progress)
	car.engine_on = true


func _update_net_hud() -> void:
	var race := mode == Mode.RACE
	hud.best_lap = net.me().get("best", 0.0)
	hud.field_size = net.roster.size()
	hud.board = []
	if state in [State.COUNTDOWN, State.RACING, State.CRASHED, State.FINISHED]:
		var ids := net.standings()
		for i in ids.size():
			var entry: Dictionary = net.roster[ids[i]]
			var time: float = entry.finish if race else entry.best
			hud.board.append({
				text = "%d %-12s %s" % [i + 1, entry.name, Hud.format_time(time) if time > 0.0 else "-:--:--"],
				color = VehicleModels.car_color(entry.color), mine = ids[i] == net.my_id(),
			})
		if state == State.FINISHED and not ids.is_empty(): # A result may still arrive.
			if race:
				hud.title = _result_title()
			elif net.roster[ids[0]].best <= 0.0:
				hud.title = "NO LAP COMPLETED"
			else:
				hud.title = "YOU WIN!" if ids[0] == net.my_id() else "%s WINS" % net.roster[ids[0]].name
	if state == State.COUNTDOWN and _race_began < 0.0:
		hud.subtitle = "WAITING FOR PLAYERS..."
	if state == State.FINISHED and _menu_page == "over" and not net.hosting():
		hud.footer = "WAITING FOR THE HOST TO RACE AGAIN"


# --------------------------------------------------------------- main loops

func _physics_process(delta: float) -> void:
	if paused:
		return
	if net.active():
		_update_net_race()
	match state:
		State.TITLE, State.TEXT_ENTRY:
			car.driver_override = autopilot.drive(delta)
		State.TRANSMISSION:
			# Parked. The wheel is only gently pulled back to its centre.
			car.driver_override = { steer = controls.steer, throttle = 0.0, brake = 1.0 }
			controls.set_force(clampf(-controls.steer * 0.3 - controls.wheel_speed * 0.07, -0.4, 0.4))
		State.RACING:
			if autopilot_race:
				car.driver_override = autopilot.drive(delta)
			_update_race(delta)
			if state == State.RACING and not net.active():
				replay.record()
		State.CRASHED when net.active():
			if _state_time > Replay.AFTER:
				respawn() # No replay: the others do not wait.
		State.CRASHED:
			replay.record()
			if replay.has_enough_after():
				_start_replay()
		State.FINISHED when _timed_out:
			car.driver_override = { steer = controls.steer, throttle = 0.0, brake = 0.35 }
		State.FINISHED, State.HALL:
			car.driver_override = autopilot.drive(delta)
		State.NAME_ENTRY:
			car.driver_override = autopilot.drive(delta)
			controls.set_force(hall_screen.notch_force())
		State.GAME_OVER:
			car.driver_override = { steer = controls.steer, throttle = 0.0, brake = 0.35 }
	if state != State.REPLAY:
		_trail.append(car.global_transform)
		if _trail.size() > 600:
			_trail.pop_front()


func _update_race(delta: float) -> void:
	if _has_clock():
		time_left -= delta
	if not net.active():
		race_time += delta
		lap_time += delta
	track.follow(car.global_position, hint)
	var here := track.locate(car.global_position, hint)
	hint = here.index
	# Jumps float where the circuit says so, falling off the road never does.
	var fallen: bool = here.height < -track.fall_limit
	track.set_flight(car, here.s)
	if fallen:
		car.air_gravity = 1.0
		car.air_steadiness = 0.0
	# Shortest signed step from the last known progress, across the line if needed.
	var step := fposmod(here.s - track.wrap_distance(progress) + track.length * 0.5, track.length) - track.length * 0.5
	var on_course: bool = absf(here.lateral) < track.half_widths[hint] + 7.0 and here.gap < 22.0 and here.height > -track.fall_limit
	if on_course and step > 0.0:
		progress += step
		score += step
	rivals.player_lateral = here.lateral

	_check_gates()
	if state != State.RACING:
		return
	if mode == Mode.RACE:
		_update_place()
	_check_course(here, step, on_course, delta)
	hud.next_turn = 0.0
	for ahead: float in [25.0, 45.0, 65.0]:
		var bend := track.curvature_at(here.s + ahead)
		if absf(bend) > 0.008 and not (here.s + ahead > track.loop_start and here.s + ahead < track.loop_end):
			hud.next_turn = signf(bend)
			break
	if _has_clock():
		_check_clock()


func _has_clock() -> bool:
	return mode == Mode.TIME_TRIAL and not infinite_time and not net.active()


func _check_clock() -> void:
	var second := ceili(time_left)
	if second != _last_second:
		_last_second = second
		if second <= 5 and second > 0:
			sfx.play("tick")
	if time_left <= 0.0:
		time_left = 0.0
		if net.active():
			_finish_net_trial()
		else:
			_game_over()


func _check_gates() -> void:
	if next_checkpoint < track.checkpoints.size():
		if progress >= track.checkpoints[next_checkpoint]:
			_extend_time(next_checkpoint)
			next_checkpoint += 1
	elif progress >= track.length:
		progress -= track.length
		next_checkpoint = 0
		# Records belong to the time trial.
		var record: bool = mode == Mode.TIME_TRIAL and not net.active() and lap_time < settings.best_laps[track.id]
		if record:
			settings.best_laps[track.id] = lap_time
		if net.active() and mode == Mode.TIME_TRIAL:
			record = net.report_lap(lap_time)
		var text := "LAP %s%s" % [Hud.format_time(lap_time), "  BEST LAP!" if record else ""]
		lap_time = 0.0
		_lap_began = race_time
		score += 2000.0
		lap += 1
		if lap > LAPS and (mode == Mode.RACE or not net.active()):
			_finish_race()
			return
		_extend_time(track.checkpoints.size())
		if _has_clock():
			text += "   +%d SECONDS" % track.extensions[-1]
		hud.notify(text, Hud.YELLOW, 3.0)
		sfx.play("lap")


func _extend_time(index: int) -> void:
	score += 500.0
	if _has_clock():
		time_left += track.extensions[index]
		hud.notify("CHECKPOINT   +%d SECONDS" % track.extensions[index], Hud.YELLOW)
	else:
		hud.notify("CHECKPOINT", Hud.YELLOW)
	sfx.play("checkpoint")


## Handles leaving the road, skipping the loop and driving backwards.
func _check_course(here: Dictionary, step: float, on_course: bool, delta: float) -> void:
	var missed_loop: bool = here.s > track.loop_start - 80.0 and here.s < track.loop_end and here.gap > 14.0
	missed_loop = missed_loop and not _fell_from_loop
	if car.grounded_wheels > 0 and on_course and absf(here.height) < 2.0:
		# Only once the road climbs: the foot of the loop can be reached from the grass.
		_fell_from_loop = here.s > track.loop_start and here.s < track.loop_end and (_fell_from_loop or track.ups[hint].y < 0.9)
	if _fell_from_loop and car.grounded_wheels == 0 and car.linear_velocity.length() > 1.0:
		_off_road = 0.0 # Still falling or tumbling.
	elif not on_course and here.gap > 12.0:
		_off_road += delta * (2.0 if missed_loop else 1.0)
		var remaining := ceili((OFF_ROAD_LIMIT - _off_road) / (2.0 if missed_loop else 1.0))
		hud.notify("%s  %d" % ["TAKE THE LOOP!" if missed_loop else "GET BACK ON THE ROAD", maxi(remaining, 0)], Color.WHITE, 0.2)
		if _off_road > OFF_ROAD_LIMIT:
			respawn()
			return
	else:
		_off_road = 0.0
	if step < -12.0 and car.speed > 3.0 and -car.global_basis.z.dot(track.tangents[hint]) < -0.3:
		_wrong_way += delta
		if _wrong_way > 1.0:
			hud.notify("WRONG WAY", Hud.RED, 0.2)
	else:
		_wrong_way = 0.0


func _process(delta: float) -> void:
	_state_time += delta
	if touch:
		_update_touch()
	_handle_input()
	if not paused:
		_update_state(delta)
	_update_camera(delta)
	_update_sound()
	_update_hud()
	_pace_picture(delta)


## Imitates the frame rate of the old machines by keeping the last picture on screen. Only the
## rendering is skipped: physics, controls, force feedback and sound keep their full rate.
func _pace_picture(delta: float) -> void:
	var rate := Settings.FRAME_RATES[settings.frame_rate]
	var on_road := state not in [State.TITLE, State.TRANSMISSION, State.NAME_ENTRY, State.HALL, State.TEXT_ENTRY]
	_set_retro(rate > 0 and on_road and _menu_page == "")
	if not _retro:
		return
	var period := 1.0 / rate
	_picture_age += delta
	var due := _picture_age >= period - 0.0001
	if due:
		_picture_age = maxf(fmod(_picture_age - period, period), 0.0)
	_show_picture(due)


func _set_retro(value: bool) -> void:
	if value == _retro:
		return
	_retro = value
	_picture_age = 0.0
	_show_picture(true)
	Engine.max_fps = RETRO_LOOP_RATE if value else 0


## Without the render loop nothing reaches the screen, but Godot may still draw the view: stop that too.
func _show_picture(value: bool) -> void:
	RenderingServer.render_loop_enabled = value
	RenderingServer.viewport_set_update_mode(get_viewport().get_viewport_rid(),
		RenderingServer.VIEWPORT_UPDATE_WHEN_VISIBLE if value else RenderingServer.VIEWPORT_UPDATE_DISABLED)


func _update_state(delta: float) -> void:
	match state:
		State.TRANSMISSION:
			_update_transmission(delta)
		State.COUNTDOWN:
			var remaining := _countdown_left()
			var left := ceili(minf(remaining, 9.0))
			if left < _last_second and left > 0 and left <= 3:
				_last_second = left
				sfx.play("beep")
				hud.title = str(left)
				hud.title_color = Hud.YELLOW
			if remaining <= 0.0:
				hud.title = ""
				hud.notify("GO!", Color("60ff60"), 1.2)
				sfx.play("go")
				car.engine_on = true
				rivals.go()
				_last_second = 0
				_set_state(State.RACING)
		State.TEXT_ENTRY:
			_update_text_entry(delta)
		State.REPLAY:
			if replay.playing:
				# Sound and picture run on different clocks: while the announcer
				# speaks, ease the replay towards the impact he is about to call.
				var drift := replay.time_to_impact() - sfx.time_to_pwned()
				if is_finite(drift) and replay.time_to_impact() > 0.0:
					delta += clampf(drift * 0.08, -delta * 0.3, delta * 0.3)
				replay.advance(delta)
		State.NAME_ENTRY:
			_update_name_entry(delta)
		State.HALL:
			_update_hall()
		State.FINISHED:
			if _state_time > 4.0 and _menu_page == "":
				_enter_hall()
		State.GAME_OVER:
			if _state_time > 4.0 and _menu_page == "":
				_open_menu("over")
	if state != State.REPLAY:
		car.render()
		for vehicle in traffic.vehicles:
			vehicle.visual.global_transform = vehicle.render_transform()
		if rivals.is_inside_tree():
			rivals.render()
		remote_cars.render()


func _handle_input() -> void:
	if state in [State.TRANSMISSION, State.NAME_ENTRY, State.HALL, State.TEXT_ENTRY]:
		return # These screens read the controls themselves.
	if _menu_page != "":
		_menu_input()
		return
	if controls.take(&"camera"):
		settings.chase_camera = not settings.chase_camera
	var skip := controls.take(&"accept")
	if state in [State.RACING, State.COUNTDOWN] and controls.take(&"ignition"):
		_turn_key()
	match state:
		State.REPLAY:
			if (skip or controls.take(&"pause") or controls.take(&"back")) and _state_time > 0.8:
				_end_replay()
		State.RACING:
			if controls.take(&"reset"):
				respawn()
			elif controls.take(&"pause"):
				_set_paused(not net.active()) # The others go on.
				_open_menu("pause")
		State.COUNTDOWN:
			if controls.take(&"pause"):
				_set_paused(not net.active())
				_open_menu("pause")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and touch: # Back gesture of Android.
		if _menu_page == "main":
			get_tree().quit()
		else:
			controls.press(&"pause")
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and state == State.RACING and not autopilot_race and not paused and not net.active():
		_set_paused(true)
		_open_menu("pause")


func _set_paused(value: bool) -> void:
	paused = value
	get_tree().paused = value
	if value:
		controls.release_wheel()
		sfx.silence_car()


# ------------------------------------------------------------- touch screen

func _update_touch() -> void:
	var screen := TouchControls.Screen.NONE
	match state:
		_ when _menu_page != "":
			screen = TouchControls.Screen.MENU
		State.TRANSMISSION:
			screen = TouchControls.Screen.CHOICE
			touch.can_start = transmission.can_start
			touch.can_choose = not transmission.circuit_locked
		State.COUNTDOWN, State.RACING:
			screen = TouchControls.Screen.DRIVE
		State.REPLAY:
			screen = TouchControls.Screen.SKIP
		State.HALL:
			screen = TouchControls.Screen.HALL
		State.NAME_ENTRY:
			screen = TouchControls.Screen.KEYS
			touch.keys.assign(HallScreen.ALPHABET.split("") + PackedStringArray([TextEntry.ERASE]))
			touch.key_columns = 9
		State.TEXT_ENTRY:
			screen = TouchControls.Screen.KEYS
			touch.keys = text_entry.characters()
			touch.key_columns = 10
	touch.screen = screen
	touch.stick = not settings.automatic
	touch.stalled = car.stalled


## The arrows of an option are on its two sides, the rest of the menu only has one action.
func _on_menu_tapped(index: int, side: int) -> void:
	var items := _menu_items()
	if index >= items.size():
		return
	_menu_index = index
	if items[index].begins_with("<"):
		controls.press(&"left" if side < 0 else &"right")
	else:
		controls.press(&"accept")


func _on_key_tapped(index: int) -> void:
	if state == State.TEXT_ENTRY:
		text_entry.pick(index)
	elif index < HallScreen.ALPHABET.length():
		hall_screen.pick(index)
	else:
		controls.press(&"back")
		return
	controls.press(&"accept")


# -------------------------------------------------------------------- menus

func _open_menu(page: String) -> void:
	_menu_page = page
	_menu_index = 0
	_menu_presses.clear()
	hud.menu_title = { "pause": "PAUSED", "options": "OPTIONS", "controls": "CONTROLS" }.get(page, "")
	if _net_menu.has(page):
		hud.menu_title = _net_menu.title(page)
	if page == "main":
		hud.subtitle = ""
	if (page == "join") != net.searching():
		net.search(page == "join")
	controls.flush()


func _close_menu() -> void:
	_menu_page = ""
	net.search(false)
	hud.menu = []
	hud.menu_title = ""
	controls.flush()


func _menu_items() -> Array[String]:
	match _menu_page:
		"main":
			if OS.has_feature("web"): # Browsers have neither ENet nor anything to quit.
				return ["TIME TRIAL", "RACE", "HALL OF FAME", "OPTIONS"]
			return ["TIME TRIAL", "RACE", "NETWORK GAME", "HALL OF FAME", "OPTIONS", "QUIT"]
		"pause" when net.active():
			if mode == Mode.TIME_TRIAL:
				return ["RESUME", "RESTART LAP", "OPTIONS", "LEAVE GAME"]
			return ["RESUME", "OPTIONS", "LEAVE GAME"]
		"over" when net.active():
			if net.hosting():
				return ["RACE AGAIN", "LEAVE GAME"]
			return ["LEAVE GAME"]
		"pause":
			return ["RESUME", "RESTART RACE", "OPTIONS", "QUIT TO TITLE"]
		"over":
			return ["RACE AGAIN", "QUIT TO TITLE"]
		"options", "controls":
			var lines: Array[String] = []
			for option in _options():
				lines.append(_option_text(option))
			lines.append("BACK")
			return lines
	return _net_menu.items(_menu_page) if _net_menu.has(_menu_page) else ([] as Array[String])


## Lines of the options page. On a phone, those about driving have their own page and none is about the wheel.
func _options() -> Array[StringName]:
	if _menu_page == "controls":
		return [&"tilt_steering", &"tilt_range", &"stick", &"pad_vibration", &"phone_vibration"]
	if touch:
		return [&"view", &"speed", &"bots", &"difficulty", &"controls", &"volume", &"engine_volume", &"wind_volume", &"frame_rate"]
	if not Controls.wheels_supported():
		return [&"view", &"speed", &"bots", &"difficulty", &"stick", &"pad_vibration", &"volume", &"engine_volume", &"wind_volume", &"frame_rate"]
	return [&"view", &"speed", &"bots", &"difficulty", &"force_feedback", &"wheel_rotation", &"stick", &"pad_vibration",
			&"volume", &"engine_volume", &"wind_volume", &"frame_rate"]


func _option_text(option: StringName) -> String:
	match option:
		&"view":
			return "< VIEW: %s >" % ("CHASE" if settings.chase_camera else "DRIVER")
		&"speed":
			return "< SPEED: %s >" % ("KM/H" if settings.metric else "MPH")
		&"bots":
			return "< BOTS: %d >" % settings.bot_count
		&"difficulty":
			return "< BOT DIFFICULTY: %d / %d >" % [settings.bot_difficulty, Rivals.LEVELS]
		&"force_feedback":
			return "< FORCE FEEDBACK: %d%% >" % roundi(settings.force_feedback * 100.0)
		&"wheel_rotation":
			return ("< WHEEL ROTATION: %d° >" if controls.wheel_travel > Settings.WHEEL_ROTATIONS[0] else "WHEEL ROTATION: %d°") % roundi(controls.steering_range())
		&"controls":
			return "CONTROLS"
		&"tilt_steering":
			return "< STEERING: %s >" % ("TILT THE PHONE" if settings.tilt_steering else "FINGER")
		&"tilt_range":
			return "< TILT FOR FULL LOCK: %d° >" % settings.tilt_range
		&"stick":
			return ("< FINGER / STICK SENSITIVITY: %d%% >" if touch else "< STICK SENSITIVITY: %d%% >") % roundi(settings.stick_sensitivity * 100.0)
		&"pad_vibration":
			return "< GAMEPAD VIBRATION: %d%% >" % roundi(settings.pad_vibration * 100.0)
		&"phone_vibration":
			return "< PHONE VIBRATION: %d%% >" % roundi(settings.phone_vibration * 100.0)
		&"volume":
			return "< VOLUME: %d%% >" % roundi(settings.volume * 100.0)
		&"engine_volume":
			return "< ENGINE VOLUME: %d%% >" % roundi(settings.engine_volume * 100.0)
		&"wind_volume":
			return "< WIND VOLUME: %d%% >" % roundi(settings.wind_volume * 100.0)
	return "< FRAME RATE: %s >" % Settings.FRAME_RATE_NAMES[settings.frame_rate]


func _menu_input() -> void:
	var items := _menu_items()
	if _menu_page == "join" and items != hud.menu and _menu_index < hud.menu.size():
		# Games come and go: stay on the same line. Not hud.menu_index, which is one move late.
		var line := items.find(hud.menu[_menu_index])
		_menu_index = line if line >= 0 else _menu_index
	_menu_index = mini(_menu_index, items.size() - 1)
	hud.menu = items
	hud.menu_index = _menu_index
	hud.menu_samples = _net_menu.samples(_menu_page)
	if _menu_page == "main":
		hud.subtitle = {
			"TIME TRIAL": "%d laps against the clock" % LAPS,
			"RACE": "%d laps against %d %s" % [LAPS, settings.bot_count, "rival" if settings.bot_count == 1 else "rivals"],
			"NETWORK GAME": "Against other players",
		}.get(items[_menu_index], "")
	var move := int(controls.take(&"down")) - int(controls.take(&"up"))
	if move != 0:
		_menu_index = posmod(_menu_index + move, items.size())
		sfx.play("tick")
	var change := int(controls.take(&"right")) - int(controls.take(&"left"))
	var accept := controls.take(&"accept")
	var circle := controls.take(&"back")
	var back := circle or controls.take(&"pause")
	_note_press(&"up", move < 0)
	_note_press(&"down", move > 0)
	_note_press(&"left", change < 0)
	_note_press(&"right", change > 0)
	_note_press(&"back", circle)
	_note_press(&"accept", accept)
	if _net_menu.has(_menu_page):
		_network_input(change, accept, back)
		return
	if _menu_page in ["options", "controls"]:
		if accept and items[_menu_index] == "CONTROLS":
			sfx.play("select")
			_open_menu("controls")
			return
		if accept and _menu_index < items.size() - 1:
			change = 1
		if change != 0 and _menu_index < items.size() - 1:
			_change_option(_options()[_menu_index], change)
			sfx.play("tick")
		if back or accept and _menu_index == items.size() - 1:
			settings.save_to_disk()
			_open_menu("options" if _menu_page == "controls" else _menu_back)
		return
	if back and _menu_page == "pause":
		_resume()
	elif accept:
		if items[_menu_index] not in ["TIME TRIAL", "RACE", "RACE AGAIN"]:
			sfx.play("select") # Those three have the credit sound.
		_activate(items[_menu_index])


func _network_input(change: int, accept: bool, back: bool) -> void:
	if change == 0 and accept:
		change = 1 # The options also react to the button.
	if change != 0 and _net_menu.change(_menu_page, _menu_index, change):
		car.set_paint(VehicleModels.car_color(settings.car_color))
		sfx.play("tick")
		return
	var next := ""
	if back:
		next = _net_menu.back(_menu_page)
	elif accept:
		next = _net_menu.accept(_menu_page, _menu_index)
	if next == "":
		return
	if _menu_page == "connecting":
		net.leave()
	sfx.play("select")
	settings.save_to_disk()
	match next:
		"name", "address":
			_open_text_entry(next == "address")
		"open":
			_host_game()
		"connect":
			_connect_to(_net_menu.target)
		_:
			_open_menu(next)


func _note_press(action: StringName, pressed: bool) -> void:
	if pressed:
		_menu_presses.append(action)
		_menu_presses = _menu_presses.slice(-KONAMI_CODE.size())


func _activate(item: String) -> void:
	match item:
		"TIME TRIAL", "RACE":
			mode = Mode.RACE if item == "RACE" else Mode.TIME_TRIAL
			infinite_time = item == "TIME TRIAL" and _menu_presses == KONAMI_CODE
			choose_transmission(infinite_time)
		"RACE AGAIN" when net.active():
			net.open_lobby()
		"RACE AGAIN":
			choose_transmission()
		"NETWORK GAME":
			_open_menu("network")
		"RESTART LAP":
			_restart_lap()
		"HALL OF FAME":
			show_hall()
		"RESTART RACE":
			start_race()
		"RESUME":
			_resume()
		"OPTIONS":
			_menu_back = _menu_page
			_open_menu("options")
		"QUIT TO TITLE", "LEAVE GAME":
			go_to_title()
		"QUIT":
			get_tree().quit()


func _resume() -> void:
	_close_menu()
	_set_paused(false)


func _change_option(option: StringName, change: int) -> void:
	match option:
		&"view":
			settings.chase_camera = not settings.chase_camera
		&"speed":
			settings.metric = not settings.metric
			scenery.metric = settings.metric
		&"bots":
			settings.bot_count = wrapi(settings.bot_count + change, 1, Rivals.COUNT + 1)
		&"difficulty":
			settings.bot_difficulty = wrapi(settings.bot_difficulty + change, 1, Rivals.LEVELS + 1)
		&"force_feedback":
			settings.force_feedback = _step(settings.force_feedback, change)
		&"wheel_rotation":
			var values := Settings.WHEEL_ROTATIONS
			if controls.wheel_travel <= values[0]:
				return # Always the whole travel of a short wheel.
			var at := maxi(values.find(settings.wheel_rotation), 0)
			settings.wheel_rotation = values[posmod(at + change, values.size())]
		&"stick":
			settings.stick_sensitivity = _step(settings.stick_sensitivity, change, Settings.STICK_RANGE)
		&"pad_vibration":
			settings.pad_vibration = _step(settings.pad_vibration, change)
		&"volume":
			settings.volume = _step(settings.volume, change)
		&"engine_volume":
			settings.engine_volume = _step(settings.engine_volume, change)
		&"wind_volume":
			settings.wind_volume = _step(settings.wind_volume, change)
		&"frame_rate":
			settings.frame_rate = posmod(settings.frame_rate + change, Settings.FRAME_RATES.size())
		&"tilt_steering":
			settings.tilt_steering = not settings.tilt_steering
		&"tilt_range":
			var ranges := Settings.TILT_RANGES
			settings.tilt_range = ranges[clampi(ranges.find(settings.tilt_range) + change, 0, ranges.size() - 1)]
		&"phone_vibration":
			settings.phone_vibration = _step(settings.phone_vibration, change)
			Controls.vibrate_phone(150, settings.phone_vibration) # To feel it.
	_apply_volumes()


## Next value of an option shown as a percentage.
func _step(value: float, change: int, limits := Vector2(0.0, 1.0)) -> float:
	return clampf(snappedf(value + change * 0.1, 0.1), limits.x, limits.y)


func _apply_volumes() -> void:
	sfx.set_volume(settings.volume)
	sfx.engine_volume = settings.engine_volume
	sfx.wind_volume = settings.wind_volume


# ----------------------------------------------------------- view and sound

func _update_camera(delta: float) -> void:
	var driver_view := false
	if state in [State.TITLE, State.TEXT_ENTRY]:
		# Sway slowly around the circuit rather than turn: it stays well framed.
		_orbit += delta * 0.15
		var direction := Vector3(0, sin(AERIAL_TILT), cos(AERIAL_TILT)).rotated(Vector3.UP, 0.42 + sin(_orbit) * 0.12)
		camera.global_position = track.aerial_center + direction * track.aerial_distance
		camera.look_at(track.aerial_center)
	elif state == State.REPLAY:
		pass # Driven by the replay itself.
	elif state == State.FINISHED:
		_chase_camera(delta)
	elif settings.chase_camera and state != State.CRASHED:
		_chase_camera(delta)
	else:
		driver_view = true # Always for a crash, seen through the windshield.
		camera.global_transform = car.render_transform() * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-1.5)), Vector3(0, 0.62, -0.45))
	car.visual.visible = not driver_view
	var fov := VIEW_FOV
	if state == State.REPLAY:
		fov = 48.0
	elif state == State.TITLE:
		fov = AERIAL_FOV
	_set_lens(fov)


## Follows the path the car actually took, so the camera stays inside the loop.
func _chase_camera(delta: float) -> void:
	var now := car.render_transform()
	var behind := now
	var distance := 0.0
	var previous := now.origin
	for i in range(_trail.size() - 1, -1, -1):
		distance += previous.distance_to(_trail[i].origin)
		previous = _trail[i].origin
		if distance >= 6.2:
			behind = _trail[i]
			break
	var origin := behind.origin
	if distance < 6.2:
		origin = previous + now.basis.z * (6.2 - distance)
	var up := (behind.basis.y + now.basis.y).normalized()
	if up.length_squared() < 0.5:
		up = Vector3.UP
	var target := origin + up * 1.9
	var blend := 1.0 - exp(-14.0 * delta)
	if camera.global_position.distance_to(target) > 25.0:
		blend = 1.0
	camera.global_position = camera.global_position.lerp(target, blend)
	camera.look_at(now.origin + up * 0.9, up)


## Shifts the projection up so that the view is centred above the dashboard.
func _set_lens(fov: float) -> void:
	var covered := Hud.HEIGHT_RATIO if hud.show_dash else 0.0
	var view_height := 2.0 * camera.near * tan(deg_to_rad(fov) * 0.5)
	var full := view_height / (1.0 - covered)
	camera.set_frustum(full, Vector2(0, -full * covered * 0.5), camera.near, camera.far)


func _update_sound() -> void:
	if paused or state in [State.TITLE, State.TRANSMISSION, State.REPLAY, State.NAME_ENTRY, State.HALL, State.TEXT_ENTRY]:
		return
	var throttle: float = controls.throttle if car.driver_override.is_empty() else car.driver_override.throttle
	sfx.update_car(car.rpm, 0.0 if car.has_crashed else throttle, car.slip, car.speed, car.on_grass)


func _update_hud() -> void:
	var source: Variant = replay.shown if state == State.REPLAY and not replay.shown.is_empty() else car
	hud.speed = source.speed
	hud.rpm = source.rpm
	hud.gear = source.gear
	hud.automatic = settings.automatic
	if state == State.TRANSMISSION:
		hud.automatic = not transmission.stick
		hud.gear = transmission.lever_gear if transmission.stick else int(transmission.lit_slot() != TransmissionScreen.NEUTRAL_SLOT)
		hud.rpm = 0.0
	hud.time_left = time_left
	hud.infinite_time = infinite_time
	hud.score = _shown_score()
	hud.lap = lap
	hud.best_lap = settings.best_laps[settings.circuit]
	hud.lap_time = lap_time
	hud.warning_crash = state in [State.CRASHED, State.REPLAY]
	hud.prompt = ""
	if car.stalled and not paused and state in [State.COUNTDOWN, State.RACING]:
		hud.prompt = "TURN KEY TO START"
		hud.prompt_hint = ("CLUTCH DOWN + " if car.needs_clutch_to_start() else "") + _key_name()
	elif state == State.RACING and not paused and car.lever_out_of_drive() and controls.throttle > DRIVE_ATTEMPT:
		hud.prompt = "PUT STICK ON D"
		hud.prompt_hint = ""
	hud.warning_belt = state == State.COUNTDOWN
	hud.warning_stall = car.stalled and state in [State.COUNTDOWN, State.RACING]
	if state in [State.COUNTDOWN, State.RACING]:
		hud.subtitle = ""
		if not car.stalled and car.uses_stick() and car.gear == 0 and absf(car.speed) < 1.0:
			hud.subtitle = "CLUTCH DOWN, FIRST GEAR"
	hud.footer = ""
	hud.show_credit = state == State.TITLE
	if net.active():
		_update_net_hud()
	if state == State.TITLE:
		hud.footer = "Wheel connected: %s" % controls.layout.menu_help if controls.wheel_connected else ("No wheel found: arrow keys + Enter, or gamepad" if Controls.wheels_supported() else "Arrow keys + Enter, or gamepad")
		if touch:
			hud.footer = "Touch a line, or use a gamepad"
