class_name Main
extends Node3D
## Game flow: title, transmission choice, countdown, three laps against the clock or against
## seven rivals, crashes and instant replays, results.

enum State { TITLE, TRANSMISSION, COUNTDOWN, RACING, CRASHED, REPLAY, GAME_OVER, FINISHED, NAME_ENTRY, HALL }
## TIME_TRIAL has a clock, traffic and the hall of fame. RACE has rivals instead.
enum Mode { TIME_TRIAL, RACE }

const LAPS := 3
## Throttle that counts as trying to drive with the lever in N.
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

var _world := Node3D.new()
var _circuits := {} # Id to [track, scenery, traffic], built when first needed.
var _state_time := 0.0
var _trail: Array[Transform3D] = []
var _off_road := 0.0
var _wrong_way := 0.0
var _last_second := 0
var _menu_page := "" # "", "main", "pause", "options", "over"
var _menu_back := ""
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
	sfx.set_volume(settings.volume)
	_add_sky()
	car.controls = controls
	car.settings = settings
	_world.add_child(car)
	rivals = Rivals.new(car, controls)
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
	layer.add_child(hud)
	go_to_title()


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
	if present == rivals.is_inside_tree():
		return
	traffic.set_present(not present)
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
	_set_rivals(false)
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
	transmission.time_left = CHOICE_TIME
	transmission.key_name = _key_name()
	_steer_side = 0 # A wheel already turned chooses at once, as the arrow shows.
	transmission.snap_steer(controls.steer)
	transmission.lever_gear = controls.shifter_gear
	transmission.has_lever = controls.has_shifter
	_set_state(State.TRANSMISSION)


func _side_of(steer: float) -> int:
	return 0 if absf(steer) < 0.2 else int(signf(steer))


func _update_transmission(delta: float) -> void:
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
	var move := int(controls.take(&"down")) - int(controls.take(&"up"))
	if move != 0:
		transmission.circuit = Circuits.next(transmission.circuit, move)
		sfx.play("tick")
	transmission.steer = controls.steer
	transmission.lever_gear = controls.shifter_gear
	transmission.has_lever = controls.has_shifter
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


func start_race() -> void:
	var race := mode == Mode.RACE
	_set_rivals(false) # Each circuit gets its own traffic back.
	load_circuit(settings.circuit)
	_set_rivals(race)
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
		rivals.line_up(track.id)
		autopilot = rivals.player_driver(track)
	progress = _grid_distance()
	_place_car(progress)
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
	hall_screen.visible = next in [State.NAME_ENTRY, State.HALL]
	controls.flush()


## Where the player starts from: the last place of the grid in a race.
func _grid_distance() -> float:
	return Rivals.grid_distance(track, Rivals.COUNT) if mode == Mode.RACE else track.start_distance - 8.0


func _update_place() -> void:
	rivals.player_distance = rivals.race_distance(track, lap, progress)
	hud.place = rivals.player_place()


func _place_car(s: float) -> void:
	hint = track.index_at(s)
	car.place(track.place_frame(s, LANE), LANE)
	traffic.clear_around(car.global_position)
	autopilot.restart(s)
	_trail.clear()
	_off_road = 0.0
	_wrong_way = 0.0


## Puts the car back on the road after a crash or on request, waiting for the ignition key.
func respawn() -> void:
	replay.clear()
	# Never before the start line in the first lap, nor before the finish line in others.
	var line := track.start_distance if lap == 1 else 0.0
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
	return str(controls.layout.key_name) if controls.analog_wheel else "ENTER"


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
	hud.title = "YOU WIN!" if hud.place == 1 else "FINISHED %s" % Hud.ordinal(hud.place)
	hud.subtitle = "Total %s" % Hud.format_time(race_time)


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
	if mode == Mode.RACE:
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
	hall_screen.footer = "TURN THE WHEEL: LETTER   GAS OR %s: OK" % _key_name() if controls.analog_wheel else "LEFT / RIGHT: LETTER   ENTER OR GAS: OK"


func show_hall() -> void:
	_close_menu()
	_hide_race()
	_set_state(State.HALL)
	hall_screen.show_tables() # The last race entered stays highlighted.
	hall_screen.circuit = settings.circuit
	hall_screen.footer = "LEFT / RIGHT: CIRCUIT   %s: BACK" % _key_name()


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


# --------------------------------------------------------------- main loops

func _physics_process(delta: float) -> void:
	if paused:
		return
	match state:
		State.TITLE:
			car.driver_override = autopilot.drive(delta)
		State.TRANSMISSION:
			# Parked. The wheel is only gently pulled back to its centre.
			car.driver_override = { steer = controls.steer, throttle = 0.0, brake = 1.0 }
			controls.set_force(clampf(-controls.steer * 0.3 - controls.wheel_speed * 0.07, -0.4, 0.4))
		State.RACING:
			if autopilot_race:
				car.driver_override = autopilot.drive(delta)
			_update_race(delta)
			if state == State.RACING:
				replay.record()
		State.CRASHED:
			replay.record()
			if replay.has_enough_after():
				_start_replay()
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
	return mode == Mode.TIME_TRIAL and not infinite_time


func _check_clock() -> void:
	var second := ceili(time_left)
	if second != _last_second:
		_last_second = second
		if second <= 5 and second > 0:
			sfx.play("tick")
	if time_left <= 0.0:
		time_left = 0.0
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
		var record: bool = mode == Mode.TIME_TRIAL and lap_time < settings.best_laps[track.id]
		if record:
			settings.best_laps[track.id] = lap_time
		var text := "LAP %s%s" % [Hud.format_time(lap_time), "  BEST LAP!" if record else ""]
		lap_time = 0.0
		score += 2000.0
		lap += 1
		if lap > LAPS:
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
	if not on_course and here.gap > 12.0:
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
	var on_road := state not in [State.TITLE, State.TRANSMISSION, State.NAME_ENTRY, State.HALL]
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
			var left := ceili(3.6 - _state_time)
			if left < _last_second and left > 0 and left <= 3:
				_last_second = left
				sfx.play("beep")
				hud.title = str(left)
				hud.title_color = Hud.YELLOW
			if _state_time >= 3.6:
				hud.title = ""
				hud.notify("GO!", Color("60ff60"), 1.2)
				sfx.play("go")
				car.engine_on = true
				rivals.go()
				_last_second = 0
				_set_state(State.RACING)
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


func _handle_input() -> void:
	if state in [State.TRANSMISSION, State.NAME_ENTRY, State.HALL]:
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
				_set_paused(true)
				_open_menu("pause")
		State.COUNTDOWN:
			if controls.take(&"pause"):
				_set_paused(true)
				_open_menu("pause")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and state == State.RACING and not autopilot_race and not paused:
		_set_paused(true)
		_open_menu("pause")


func _set_paused(value: bool) -> void:
	paused = value
	get_tree().paused = value
	if value:
		controls.release_wheel()
		sfx.silence_car()


# -------------------------------------------------------------------- menus

func _open_menu(page: String) -> void:
	_menu_page = page
	_menu_index = 0
	_menu_presses.clear()
	hud.menu_title = { "pause": "PAUSED", "options": "OPTIONS" }.get(page, "")
	controls.flush()


func _close_menu() -> void:
	_menu_page = ""
	hud.menu = []
	hud.menu_title = ""
	controls.flush()


func _menu_items() -> Array[String]:
	match _menu_page:
		"main":
			return ["TIME TRIAL", "RACE", "HALL OF FAME", "OPTIONS", "QUIT"]
		"pause":
			return ["RESUME", "RESTART RACE", "OPTIONS", "QUIT TO TITLE"]
		"over":
			return ["RACE AGAIN", "QUIT TO TITLE"]
		"options":
			return [
				"< VIEW: %s >" % ("CHASE" if settings.chase_camera else "DRIVER"),
				"< SPEED: %s >" % ("KM/H" if settings.metric else "MPH"),
				"< FORCE FEEDBACK: %d%% >" % roundi(settings.force_feedback * 100.0),
				("< WHEEL ROTATION: %d° >" if controls.wheel_travel > Settings.WHEEL_ROTATIONS[0] else "WHEEL ROTATION: %d°") % roundi(controls.steering_range()),
				"< VOLUME: %d%% >" % roundi(settings.volume * 100.0),
				"< FRAME RATE: %s >" % Settings.FRAME_RATE_NAMES[settings.frame_rate],
				"BACK",
			]
	return []


func _menu_input() -> void:
	var items := _menu_items()
	hud.menu = items
	hud.menu_index = _menu_index
	if _menu_page == "main":
		hud.subtitle = {
			"TIME TRIAL": "%d laps against the clock" % LAPS,
			"RACE": "%d laps against %d rivals" % [LAPS, Rivals.COUNT],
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
	if _menu_page == "options":
		if accept and _menu_index < items.size() - 1:
			change = 1
		if change != 0 and _menu_index < items.size() - 1:
			_change_option(_menu_index, change)
			sfx.play("tick")
		if back or accept and _menu_index == items.size() - 1:
			settings.save_to_disk()
			_open_menu(_menu_back)
		return
	if back and _menu_page == "pause":
		_resume()
	elif accept:
		if items[_menu_index] not in ["TIME TRIAL", "RACE", "RACE AGAIN"]:
			sfx.play("select") # Those three have the credit sound.
		_activate(items[_menu_index])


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
		"RACE AGAIN":
			choose_transmission()
		"HALL OF FAME":
			show_hall()
		"RESTART RACE":
			start_race()
		"RESUME":
			_resume()
		"OPTIONS":
			_menu_back = _menu_page
			_open_menu("options")
		"QUIT TO TITLE":
			go_to_title()
		"QUIT":
			get_tree().quit()


func _resume() -> void:
	_close_menu()
	_set_paused(false)


func _change_option(index: int, change: int) -> void:
	match index:
		0:
			settings.chase_camera = not settings.chase_camera
		1:
			settings.metric = not settings.metric
			scenery.metric = settings.metric
		2:
			settings.force_feedback = clampf(snappedf(settings.force_feedback + change * 0.1, 0.1), 0.0, 1.0)
		3:
			var values := Settings.WHEEL_ROTATIONS
			if controls.wheel_travel <= values[0]:
				return # Always the whole travel of a short wheel.
			var at := maxi(values.find(settings.wheel_rotation), 0)
			settings.wheel_rotation = values[posmod(at + change, values.size())]
		4:
			settings.volume = clampf(snappedf(settings.volume + change * 0.1, 0.1), 0.0, 1.0)
			sfx.set_volume(settings.volume)
		5:
			settings.frame_rate = posmod(settings.frame_rate + change, Settings.FRAME_RATES.size())


# ----------------------------------------------------------- view and sound

func _update_camera(delta: float) -> void:
	var driver_view := false
	if state == State.TITLE:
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
	if paused or state in [State.TITLE, State.TRANSMISSION, State.REPLAY, State.NAME_ENTRY, State.HALL]:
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
	if state == State.TITLE:
		hud.footer = "Wheel connected: %s" % controls.layout.menu_help if controls.wheel_connected else "No wheel found: arrow keys + Enter, or gamepad"
