extends SceneTree
## Network games between two real processes: this one hosts, and starts another one that joins. A time
## trial found by the search, then a race with bots joined by its address. In real time (the clock is
## shared): no --fixed-fps.
## Run: godot --headless --path . --script tests/network_test.gd -- --no-wheel

const WAIT := 25.0

var main: Main
var net: Network
var guest := false
var failures := 0
var other := -1 # Process id of the other player.


func _initialize() -> void:
	guest = OS.get_cmdline_user_args().has("--guest")
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.automatic = true
	# The guest has another circuit: that of the host must win.
	main.settings.circuit = Circuits.STEPPING_STONES if guest else Circuits.PWNED
	main.settings.player_name = "GUEST" if guest else "HOST"
	main.settings.car_color = 3 if guest else 0
	root.add_child(main)
	net = main.net
	if guest:
		_run_guest()
	else:
		_run_host()


# --------------------------------------------------------------------- host

func _run_host() -> void:
	await _ticks(30)
	_unit_checks()
	await _name_and_color()
	await _trial_host()
	await _race_host()
	var code := 0
	await _until("guest quits", func() -> bool: return not OS.is_process_running(other))
	code = OS.get_process_exit_code(other)
	_check("the guest had no failure (%d)" % code, code == 0)
	_end()


func _unit_checks() -> void:
	_check("names are cleaned", Network.clean_name(" alex<b>\n ") == "ALEXB" and Network.clean_name("é") == "PLAYER"
			and Network.clean_name("ABCDEFGHIJKLMNOP").length() == Network.NAME_LENGTH)
	var colors := VehicleModels.free_colors([0, 3, 3], 6)
	_check("bots avoid the colours of the players", colors.size() == 6 and 0 not in colors and 3 not in colors)


func _name_and_color() -> void:
	for i in 2:
		await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	_check("network page", main._menu_page == "network")
	await _press(KEY_ENTER)
	_check("name entry", main.state == Main.State.TEXT_ENTRY and main.text_entry.visible)
	while main.text_entry.text != "":
		await _press(KEY_BACKSPACE)
	for letter in "Cléo-2":
		await _press(KEY_X, letter)
	await _press(KEY_ENTER)
	await _ticks(30)
	_check("typed name (%s), nothing else activated" % main.settings.player_name, main.settings.player_name == "CLO-2" and main._menu_page == "network" and main._menu_index == 0)
	main.settings.player_name = "HOST"
	await _press(KEY_DOWN)
	await _press(KEY_RIGHT)
	_check("car repainted", main.settings.car_color == 1 and main.car.paint == VehicleModels.car_color(1))
	main.text_entry.start(true, "")
	main.text_entry.visible = true
	for letter in "10,0.0;7":
		await _press(KEY_X, letter)
	_check("address typed without Shift", main.text_entry.text == "10.0.0.7" and main.text_entry.valid())
	main.text_entry.visible = false


func _trial_host() -> void:
	await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	_check("host page", main._menu_page == "host")
	main.settings.net_race = false
	main.settings.net_minutes = 2
	await _press(KEY_DOWN)
	await _press(KEY_RIGHT)
	_check("duration changes", main.settings.net_minutes == 3)
	await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	var screen := main.transmission
	_check("waiting for players, no key", main.state == Main.State.TRANSMISSION and screen.title == "WAITING FOR PLAYERS..." and not screen.can_start)
	await _press(KEY_ENTER)
	await _ticks(60)
	_check("the key does nothing alone", main.state == Main.State.TRANSMISSION and net.phase == Network.Phase.LOBBY and not net.me().ready)

	other = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "tests/network_test.gd", "--", "--no-wheel", "--guest"])
	await _until("a guest joins", func() -> bool: return net.players() == 2)
	await _ticks(10)
	_check("back to the usual screen", screen.title == TransmissionScreen.TITLE and screen.can_start and screen.time_left > 20.0 and screen.players.size() == 2)
	await _press(KEY_DOWN)
	await _press(KEY_UP)
	await _press(KEY_UP)
	await _press(KEY_UP)
	await _press(KEY_UP)
	_check("host chooses the circuit", net.circuit == Circuits.IDS[-3])
	await _press(KEY_R)
	_check("and its direction", net.circuit == Circuits.turned(Circuits.IDS[-3]) and screen.circuit == net.circuit)
	net.set_circuit(Circuits.HARD_DRIVIN)
	await _press(KEY_ENTER)
	await _ticks(10)
	_check("ready, waiting for the guest", net.me().ready and not screen.can_start)
	await _until("the trial starts", func() -> bool: return main.state == Main.State.RACING)
	_check("host circuit, no traffic, full clock", main.track.id == Circuits.HARD_DRIVIN and main.traffic.vehicles.is_empty() and absf(main.time_left - 180.0) < 1.0)
	_check("every lap is a full one", main.progress < 0.0)
	await _until("the guest is seen", func() -> bool: return main.remote_cars.cars.size() == 1)
	var ghost: RemoteCar = main.remote_cars.cars.values()[0]
	_check("see-through, no collisions", ghost.transparent and ghost.collision_layer == 0 and ghost.visual.get_child(0).material_override == RemoteCar.ghost_material())
	_check("same place on the grid as us", ghost.global_position.distance_to(main.car.global_position) < 8.0 and not main.car.has_crashed)

	# The guest drives: how far is what we show from the truth received a moment later?
	var worst := 0.0
	var total := 0.0
	var count := 0
	var before := ghost.global_position
	var step := 0.0
	var speed := 0.0
	var stamp := ghost._stamp
	for i in 1200:
		await physics_frame
		if ghost._stamp != stamp:
			stamp = ghost._stamp
			var gap := ghost.predicted(net.clock).origin.distance_to(ghost.global_position)
			worst = maxf(worst, gap)
			total += gap
			count += 1
		step = maxf(step, before.distance_to(ghost.global_position))
		before = ghost.global_position
		speed = maxf(speed, ghost.speed)
	_check("ghost drives (%.0f km/h) close to the truth: %.2f m, %.2f at worst, from %d messages" % [speed * 3.6, total / maxi(count, 1), worst, count], speed > 15.0 and total / maxi(count, 1) < 0.3 and worst < 1.5 and count > 200)
	_check("and smoothly (%.2f m per tick)" % step, step < 1.0)

	main.car._crash("TEST")
	await _ticks(10)
	_check("crash", main.state == Main.State.CRASHED)
	var clock := main.lap_time
	await _ticks(60)
	_check("the clock goes on", main.lap_time > clock + 0.3)
	var replay := false
	for i in 180:
		await physics_frame
		replay = replay or main.state == Main.State.REPLAY
	_check("no replay, back on the road, engine off", not replay and main.state == Main.State.RACING and main.car.stalled)

	await _press(KEY_ESCAPE)
	clock = main.race_time
	await _ticks(60)
	_check("the menu does not stop the game", main._menu_page == "pause" and not main.paused and main.race_time > clock + 0.3 and main.car.hands_off)
	await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	_check("restart lap", main._menu_page == "" and main.lap_time < 0.3 and main.progress < 0.0 and not main.car.stalled)

	await _until("the guest makes a lap", func() -> bool: return net.standings()[0] != net.my_id() and net.roster[net.standings()[0]].best > 0.0)
	_check("seen again after leaving and coming back", main.remote_cars.cars.size() == 1 and net.players() == 2)
	net.end_at = net.clock + 2.0
	net._publish()
	await _until("time up", func() -> bool: return main.state == Main.State.FINISHED)
	await _ticks(20)
	_check("winner shown (%s)" % main.hud.title, main.hud.title == "GUEST WINS")
	await _until("menu", func() -> bool: return main._menu_page == "over")
	await _press(KEY_ENTER)
	_check("lobby again", main.state == Main.State.TRANSMISSION and net.phase == Network.Phase.LOBBY and net.me().best == 0.0)
	await _ticks(120)
	main.go_to_title()


func _race_host() -> void:
	main._open_menu("host")
	main.settings.net_race = true
	main.settings.net_bots = 2
	main.settings.circuit = Circuits.turned(Circuits.PWNED)
	await _press(KEY_DOWN)
	await _press(KEY_DOWN)
	await _press(KEY_RIGHT)
	_check("bot difficulty changes", main.settings.net_difficulty == Rivals.NORMAL + 1)
	await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	_check("race hosted", net.hosting() and net.mode == Main.Mode.RACE)
	await _until("the guest joins", func() -> bool: return net.players() == 2)
	await _ticks(10)
	await _press(KEY_ENTER)
	await _until("countdown", func() -> bool: return main.state == Main.State.COUNTDOWN and main.remote_cars.cars.size() == 1)
	await _ticks(30)
	var guest_car: RemoteCar = main.remote_cars.cars.values()[0]
	_check("two bots here, one solid guest", main.rivals.field.size() == 2 and net.roster.size() == 4 and not guest_car.transparent and guest_car.collision_layer == RemoteCar.LAYER)
	var closest := INF
	for a in main.rivals.cars:
		for b in main.rivals.cars:
			if a != b:
				closest = minf(closest, a.global_position.distance_to(b.global_position))
	_check("grid well spaced (%.1f m)" % closest, main.rivals.cars.size() == 4 and closest > 5.0)
	await _until("go", func() -> bool: return main.state == Main.State.RACING)
	await _ticks(600)
	_check("bots left, last places for us (%d)" % main.hud.place, main.rivals.field[0].car.speed > 8.0 and main.hud.place >= 3 and main.hud.field_size == 4)

	# Into the back of the guest, who waits: gently, then hard.
	for bump: float in [6.0, 25.0]:
		main.respawn()
		main.car.stalled = false
		main.rivals._make_solid(main.car)
		main.car.crash_enabled = true
		var behind := Transform3D(guest_car.global_basis, guest_car.global_position + guest_car.global_basis.z * 7.0)
		main.car.place(behind.translated_local(Vector3(0, -Car.RIDE_HEIGHT, 0)), 0.0)
		await _ticks(5)
		var from := guest_car.global_position
		main.car.linear_velocity = -main.car.global_basis.z * bump
		await _ticks(150)
		_check("bump at %.0f m/s: %s, guest pushed %.1f m" % [bump, Main.State.keys()[main.state], guest_car.global_position.distance_to(from)],
				(main.state == Main.State.CRASHED) == (bump > 10.0) and guest_car.global_position.distance_to(from) > 0.2)
	await _until("the guest finishes", func() -> bool: return net.roster[net.standings()[0]].finish > 0.0)
	_check("guest first, us not last thing to win", net.roster[net.standings()[0]].name == "GUEST" and main.hud.place > 1)
	main._set_state(Main.State.RACING)
	main.lap = Main.LAPS
	main.progress = main.track.length + 1.0
	main._check_gates()
	await _ticks(60)
	_check("our result: %s" % main.hud.title, main.state == Main.State.FINISHED and main.hud.title == "FINISHED 2ND")
	await _until("guest gone", func() -> bool: return net.players() == 1)
	_check("its car too", main.remote_cars.cars.is_empty())
	await _ticks(300)
	main.go_to_title()
	_check("nothing left of the game", main.remote_cars.cars.is_empty() and not net.active() and not main.traffic.vehicles.is_empty())
	main.mode = Main.Mode.RACE
	main.start_race()
	_check("seven rivals again offline", main.rivals.field.size() == 7 and main.rivals.cars.size() == 8 and main.hud.field_size == 8)


# -------------------------------------------------------------------- guest

func _run_guest() -> void:
	await _ticks(30)
	main._open_menu("join")
	await _until("game found", func() -> bool: return not net.games.is_empty())
	await _ticks(5)
	print("guest: ", main._menu_items())
	main._menu_index = 0
	await _press(KEY_ENTER)
	await _until("joined", func() -> bool: return main.state == Main.State.TRANSMISSION)
	await _ticks(10)
	var screen := main.transmission
	_check("choice for the guest, circuit locked", screen.title == TransmissionScreen.TITLE and screen.can_start and screen.circuit_locked and screen.circuit == net.circuit)
	await _until("circuit of the host shown", func() -> bool: return screen.circuit == Circuits.HARD_DRIVIN and net.roster[Network.HOST_ID].ready)
	await _press(KEY_DOWN)
	await _press(KEY_R)
	_check("the guest cannot change it", screen.circuit == Circuits.HARD_DRIVIN)
	await _press(KEY_RIGHT)
	_check("stick chosen", screen.stick)
	await _press(KEY_LEFT)
	main.autopilot_race = true
	await _press(KEY_ENTER)
	await _until("trial starts", func() -> bool: return main.state == Main.State.RACING)
	_check("host circuit loaded, our own choice kept", main.track.id == Circuits.HARD_DRIVIN and main.settings.circuit == Circuits.STEPPING_STONES)
	_check("started on time (%.2f s)" % (net.clock - net.go_at), absf(net.clock - net.go_at) < 0.1)
	await _until("host seen", func() -> bool: return main.remote_cars.cars.size() == 1)
	await _ticks(1500)
	main.go_to_title()
	await _ticks(60)
	main._connect_to("127.0.0.1")
	await _until("joined a trial already started", func() -> bool: return main.state == Main.State.TRANSMISSION and net.late)
	await _ticks(10)
	_check("time left shown (%.0f s)" % screen.time_left, screen.can_start and screen.time_left > 60.0 and screen.time_left < 178.0)
	await _press(KEY_ENTER)
	await _until("racing again", func() -> bool: return main.state == Main.State.RACING)
	await _ticks(700)
	main.next_checkpoint = main.track.checkpoints.size()
	main.progress = main.track.length + 1.0
	await _ticks(30)
	_check("lap counted, no limit of laps", net.me().best > 5.0 and main.lap == 2 and main.hud.laps == 0)
	await _until("time up", func() -> bool: return main.state == Main.State.FINISHED)
	await _ticks(20)
	_check("we win", main.hud.title == "YOU WIN!")
	await _until("back to the lobby", func() -> bool: return main.state == Main.State.TRANSMISSION)
	await _until("told that the host left", func() -> bool: return main._menu_page == "notice")
	_check("reason shown", main.state == Main.State.TITLE and main.hud.menu_title == "THE HOST LEFT")

	main._connect_to("127.0.0.1")
	await _until("joined by address, or no answer", func() -> bool: return main.state == Main.State.TRANSMISSION or main._menu_page == "notice")
	while main.state != Main.State.TRANSMISSION: # The host may not be there yet.
		main._connect_to("127.0.0.1")
		await _until("again", func() -> bool: return main.state == Main.State.TRANSMISSION or main._menu_page == "notice")
	main.autopilot_race = false
	await _ticks(30)
	await _press(KEY_ENTER)
	await _until("race starts", func() -> bool: return main.state == Main.State.RACING)
	await _ticks(60)
	_check("reverse circuit of the host", main.track.id == Circuits.turned(Circuits.PWNED))
	_check("host and bots are all remote", main.rivals.field.is_empty() and main.remote_cars.cars.size() == 3 and main.hud.field_size == 4)
	var parked := main.car.global_position
	await _until("bumped by the host", func() -> bool: return main.car.global_position.distance_to(parked) > 0.2)
	await _until("wrecked by the host", func() -> bool: return main.state == Main.State.CRASHED)
	await _until("back", func() -> bool: return main.state == Main.State.RACING)
	main.lap = Main.LAPS
	main.progress = main.track.length + 1.0
	main._check_gates()
	await _ticks(60)
	_check("winner", main.state == Main.State.FINISHED and main.hud.title == "YOU WIN!")
	await _until("host finishes", func() -> bool: return net.roster[Network.HOST_ID].finish > 0.0)
	await _ticks(60)
	main.go_to_title()
	await _ticks(30)
	main._connect_to("127.0.0.1")
	await _until("refused", func() -> bool: return main._menu_page == "notice")
	_check("a race cannot be joined once started (%s)" % main.hud.menu_title, main.hud.menu_title == "THE RACE HAS STARTED")
	_end()


# ------------------------------------------------------------------- common

func _end() -> void:
	print("%sFAILURES: %d" % ["guest: " if guest else "", failures])
	quit(failures)


func _until(label: String, condition: Callable) -> void:
	var limit := Time.get_ticks_msec() + WAIT * 1000.0
	while not condition.call():
		await physics_frame
		if Time.get_ticks_msec() > limit:
			_check(label, false)
			print("%s state %s page '%s'" % ["guest" if guest else "host", Main.State.keys()[main.state], main._menu_page])
			if other > 0 and OS.is_process_running(other):
				OS.kill(other)
			_end()
			await create_timer(100.0).timeout
	_check(label, true)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _press(key: Key, letter := "") -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.keycode = key
		event.unicode = letter.unicode_at(0) if letter != "" else 0
		event.pressed = pressed
		Input.parse_input_event(event)
		await _ticks(6)


func _check(label: String, ok: bool) -> void:
	print("%s%s %s" % ["guest: " if guest else "", "ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
