class_name Network
extends Node
## Network games: hosting, joining, finding the games of the local network, the list of the players and
## a clock shared by everybody. The host decides about all that, but every player drives their own car
## on their own machine: nobody ever waits for the network to steer.

## The host accepted us.
signal joined
## The game is over for us: refused, unreachable, or the host left.
signal lost(reason: String)
## The host takes everybody back to the transmission screen.
signal lobby_opened
## Time to load the circuit and to line up, then to call `report_loaded()`.
signal race_prepared
signal states_received(sender: int, data: PackedByteArray)
signal player_arrived(id: int)
signal player_left(id: int, player_name: String)

enum Phase { OFF, CONNECTING, LOBBY, LOADING, PLAYING }

## To be raised whenever the messages change: only games of the same version see each other.
const PROTOCOL := 2
## Both UDP.
const PORT := 19890
const SEARCH_PORT := 19891
const HOST_ID := 1
## Cars in a race, bots included.
const MAX_CARS := 8
## Time to choose a transmission, from the arrival of the last player.
const CHOICE_TIME := 30.0
const COUNTDOWN := 3.6
const LOADING_LIMIT := 15.0
const CONNECTION_LIMIT := 6.0
## Shorter lap or race times are not believed.
const SHORTEST := 5.0
const NAME_LENGTH := 12
const NAME_CHARACTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_. "
const DEFAULT_NAME := "PLAYER"

const SEARCH_EVERY := 1.0
## A game that no longer answers leaves the list.
const GAME_LIFE := 3.5
const QUESTION := "PWNED RACIN' ANYBODY?"
const ANSWER_LIMIT := 1024

## Clock: number of measures kept, the quickest round trip being the most accurate.
const MEASURES := 12
const PING_EVERY := 0.5
## Beyond this error the clock jumps instead of drifting back.
const CLOCK_JUMP := 0.25

var settings: Settings

# The session, decided by the host and sent to everybody.
var phase := Phase.OFF
var mode := Main.Mode.TIME_TRIAL
var circuit := Circuits.PWNED
var minutes := 5
var bots := 0
## Moments on the shared clock, negative when not set.
var choice_end := -1.0
var go_at := -1.0
var end_at := -1.0
## Everybody in the game by id: {name, color, ready, loaded, best, finish}. Bots have negative ids.
var roster := {}

## Seconds, the same for everybody. Moves smoothly with the physics ticks.
var clock := 0.0
## Joined a time trial that had already started.
var late := false
## Distance covered in the race by each car, for the ranking.
var distances := {}
## Games found on the local network, by session: {address, name, mode, circuit, players, open, seen}.
var games := {}

var _offset := 0.0 # From our own time to the clock.
var _measures: Array[Vector2] = [] # Round trip and offset.
var _next_ping := 0.0
var _greeted := false
var _deadline := 0.0 # Of the connection or of the loading, in our own time.
var _session := 0
var _answering := PacketPeerUDP.new()
var _searching := PacketPeerUDP.new()
var _next_search := 0.0


func _init() -> void:
	name = "Network"
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -20 # The clock moves before the cars.


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_give_up.bind("NO ANSWER"))
	multiplayer.server_disconnected.connect(_give_up.bind("THE HOST LEFT"))


func _exit_tree() -> void:
	leave()
	search(false)


## In a game, as the host or not.
func active() -> bool:
	return phase >= Phase.LOBBY


func hosting() -> bool:
	return active() and multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id()


## Our own entry of the roster.
func me() -> Dictionary:
	return roster.get(my_id(), {})


## Number of players, without the bots.
func players() -> int:
	return roster.keys().filter(func(id: int) -> bool: return id > 0).size()


func alone() -> bool:
	return players() < 2


## Name fit to be shown, whatever another machine sent.
static func clean_name(text: String) -> String:
	var out := ""
	for letter in text.to_upper():
		if letter in NAME_CHARACTERS:
			out += letter
	out = out.strip_edges().left(NAME_LENGTH).strip_edges()
	return out if out != "" else DEFAULT_NAME


## The address other players of the local network can type.
static func local_address() -> String:
	var best := ""
	for prefix: String in ["192.168.", "10.", "172."]:
		for address in IP.get_local_addresses():
			if best == "" and address.begins_with(prefix):
				best = address
	return best


# ---------------------------------------------------------- opening, leaving

## Opens a game. Returns false when the port is taken.
func host() -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, MAX_CARS + 2) != OK: # Some room to tell the others that it is full.
		return false
	multiplayer.multiplayer_peer = peer
	_session = randi()
	_offset = 0.0
	clock = _own_time()
	phase = Phase.LOBBY
	late = false
	roster = { HOST_ID: _entry(settings.player_name, settings.car_color) }
	choice_end = -1.0
	go_at = -1.0
	end_at = -1.0
	if _answering.bind(SEARCH_PORT, "0.0.0.0") != OK:
		push_warning("UDP port %d is taken: this game can only be joined by its address." % SEARCH_PORT)
	return true


## `joined` or `lost` follows.
func join(address: String) -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, PORT) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	phase = Phase.CONNECTING
	_measures.clear()
	_greeted = false
	_deadline = _own_time() + CONNECTION_LIMIT
	return true


func leave() -> void:
	_answering.close()
	roster = {}
	distances.clear()
	if phase == Phase.OFF:
		return
	phase = Phase.OFF
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


## Never at once: the connection may be the one calling.
func _give_up(reason: String) -> void:
	_lose.call_deferred(reason)


func _lose(reason: String) -> void:
	if phase == Phase.OFF:
		return
	leave()
	lost.emit(reason)


func _entry(player_name: String, color: int) -> Dictionary:
	return {
		name = clean_name(player_name), color = clampi(color, 0, VehicleModels.CAR_COLORS.size() - 1),
		ready = false, loaded = false, best = 0.0, finish = 0.0,
	}


# -------------------------------------------------------------------- clock

func _own_time() -> float:
	return Time.get_ticks_usec() / 1000000.0


## Ticks run in bursts, once per picture: the clock counts them, and only leans towards real time.
func _physics_process(delta: float) -> void:
	clock += delta
	var error := _own_time() + _offset - clock
	clock += error if absf(error) > CLOCK_JUMP else error * 0.02


@rpc("any_peer", "call_remote", "unreliable")
func _ping(sent: float) -> void:
	if hosting():
		_pong.rpc_id(multiplayer.get_remote_sender_id(), sent, _own_time())


@rpc("authority", "call_remote", "unreliable")
func _pong(sent: float, host_time: float) -> void:
	var now := _own_time()
	if now < sent or not is_finite(host_time):
		return
	_measures.append(Vector2(now - sent, host_time + (now - sent) * 0.5 - now))
	if _measures.size() > MEASURES:
		_measures.pop_front()
	var best := _measures[0]
	for measure in _measures:
		if measure.x < best.x:
			best = measure
	_offset = best.y
	if not _greeted: # The clock must be right before anything else happens.
		_greeted = true
		clock = now + _offset
		_hello.rpc_id(HOST_ID, PROTOCOL, settings.player_name, settings.car_color)


# ------------------------------------------------------------------ players

func _on_connected() -> void:
	_next_ping = 0.0


@rpc("any_peer", "call_remote", "reliable")
func _hello(version: int, player_name: String, color: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not hosting() or roster.has(id):
		return
	var problem := ""
	if version != PROTOCOL:
		problem = "NOT THE SAME VERSION"
	elif players() >= MAX_CARS:
		problem = "THIS GAME IS FULL"
	elif not _open():
		problem = "THE RACE HAS STARTED"
	if problem != "":
		_refuse.rpc_id(id, problem)
		return
	var entry := _entry(player_name, color)
	entry.name = _unique(entry.name)
	entry.loaded = true # Only asked from those present at the start.
	roster[id] = entry
	if phase == Phase.LOBBY:
		choice_end = clock + CHOICE_TIME
	_publish()
	player_arrived.emit(id)


@rpc("authority", "call_remote", "reliable")
func _refuse(reason: String) -> void:
	_give_up(reason.left(40))


## A time trial can be joined at any time, a race only before its start.
func _open() -> bool:
	return players() < MAX_CARS and (phase == Phase.LOBBY or mode == Main.Mode.TIME_TRIAL)


func _unique(wanted: String) -> String:
	var taken := roster.values().map(func(entry: Dictionary) -> String: return entry.name)
	var out := wanted
	var number := 2
	while out in taken:
		out = "%s %d" % [wanted.left(NAME_LENGTH - 2), number]
		number += 1
	return out


func _on_peer_disconnected(id: int) -> void:
	if not hosting() or not roster.has(id):
		return
	var gone: String = roster[id].name
	roster.erase(id)
	distances.erase(id)
	if phase == Phase.LOBBY and alone():
		choice_end = -1.0
		roster[HOST_ID].ready = false
	_publish()
	player_left.emit(id, gone)


# ------------------------------------------------------------- session state

## Host: sends the whole session, which is small and rarely changes.
func _publish() -> void:
	_sync.rpc({
		phase = phase, mode = mode, circuit = circuit, minutes = minutes, bots = bots,
		choice_end = choice_end, go_at = go_at, end_at = end_at,
	}, roster)


@rpc("authority", "call_remote", "reliable")
func _sync(session: Dictionary, entries: Dictionary) -> void:
	if phase == Phase.OFF:
		return
	var before := phase
	var known := roster
	mode = clampi(int(session.get("mode", 0)), 0, Main.Mode.size() - 1) as Main.Mode
	circuit = str(session.get("circuit", ""))
	if not Circuits.exists(circuit):
		circuit = Circuits.PWNED
	minutes = int(session.get("minutes", 5))
	bots = int(session.get("bots", 0))
	choice_end = float(session.get("choice_end", -1.0))
	go_at = float(session.get("go_at", -1.0))
	end_at = float(session.get("end_at", -1.0))
	phase = clampi(int(session.get("phase", Phase.LOBBY)), Phase.LOBBY, Phase.PLAYING) as Phase
	roster = {}
	for id: int in entries:
		var from: Dictionary = entries[id]
		var entry := _entry(str(from.get("name", "")), int(from.get("color", 0)))
		entry.ready = bool(from.get("ready", false))
		entry.best = float(from.get("best", 0.0))
		entry.finish = float(from.get("finish", 0.0))
		roster[id] = entry
	if phase == Phase.PLAYING and before == Phase.PLAYING and known.has(my_id()) and roster.has(my_id()):
		# Our last time may still be on its way to the host.
		var mine: Dictionary = known[my_id()]
		if mine.best > 0.0 and (me().best <= 0.0 or mine.best < me().best):
			me().best = mine.best
		me().finish = maxf(me().finish, mine.finish)

	if before == Phase.CONNECTING:
		late = phase != Phase.LOBBY
		joined.emit()
		return
	for id: int in known:
		if id > 0 and not roster.has(id):
			distances.erase(id)
			player_left.emit(id, known[id].name)
	for id: int in roster:
		if id > 0 and not known.has(id):
			player_arrived.emit(id)
	if phase == Phase.LOBBY and before != Phase.LOBBY:
		late = false
		lobby_opened.emit()
	elif phase == Phase.LOADING and before == Phase.LOBBY:
		distances.clear()
		race_prepared.emit()


## Host only.
func set_circuit(id: String) -> void:
	circuit = id
	_publish()


## Host only: everybody back to the transmission screen.
func open_lobby() -> void:
	for id: int in roster.keys():
		if id < 0:
			roster.erase(id)
			continue
		roster[id].merge({ ready = false, loaded = false, best = 0.0, finish = 0.0 }, true)
	late = false
	phase = Phase.LOBBY
	choice_end = -1.0 if alone() else clock + CHOICE_TIME
	go_at = -1.0
	end_at = -1.0
	_publish()
	lobby_opened.emit()


## Host: everybody loads the circuit. Bots fill the grid, as far as there is room.
func _begin() -> void:
	phase = Phase.LOADING
	distances.clear()
	var taken: Array[int] = []
	for id: int in roster:
		roster[id].loaded = false
		taken.append(roster[id].color)
	if mode == Main.Mode.RACE:
		var colors := VehicleModels.free_colors(taken, mini(bots, MAX_CARS - players()))
		for i in colors.size():
			roster[-1 - i] = _entry("BOT %d" % (i + 1), colors[i])
			roster[-1 - i].loaded = true
	_deadline = _own_time() + LOADING_LIMIT
	_publish()
	race_prepared.emit()


func _go() -> void:
	phase = Phase.PLAYING
	go_at = clock + COUNTDOWN + 0.2
	end_at = go_at + minutes * 60.0 if mode == Main.Mode.TIME_TRIAL else -1.0
	_publish()


## The transmission is chosen and the key turned.
func report_ready() -> void:
	_ready_up.rpc_id(HOST_ID)


@rpc("any_peer", "call_local", "reliable")
func _ready_up() -> void:
	var entry := _sender()
	if phase == Phase.LOBBY and not entry.is_empty() and not alone():
		entry.ready = true
		_publish()


func report_loaded() -> void:
	_loaded.rpc_id(HOST_ID)


@rpc("any_peer", "call_local", "reliable")
func _loaded() -> void:
	var entry := _sender()
	if not entry.is_empty():
		entry.loaded = true


## Returns true when nobody did better.
func report_lap(time: float) -> bool:
	if me().is_empty():
		return false
	if me().best <= 0.0 or time < me().best:
		me().best = time
	_lap.rpc_id(HOST_ID, time)
	return standings()[0] == my_id() and is_equal_approx(me().best, time)


@rpc("any_peer", "call_local", "reliable")
func _lap(time: float) -> void:
	var entry := _sender()
	if entry.is_empty() or phase != Phase.PLAYING or not is_finite(time) or time < SHORTEST:
		return
	if entry.best <= 0.0 or time <= entry.best:
		entry.best = time
		_publish()


func report_finish(time: float) -> void:
	if not me().is_empty():
		me().finish = time
	_finished.rpc_id(HOST_ID, time)


@rpc("any_peer", "call_local", "reliable")
func _finished(time: float) -> void:
	var entry := _sender()
	if not entry.is_empty() and phase == Phase.PLAYING and is_finite(time) and time > SHORTEST:
		entry.finish = time
		_publish()


## Host only: a bot crossed the line.
func bot_finished(id: int, time: float) -> void:
	roster[id].finish = time
	_publish()


## Host: entry of the player whose message is being handled.
func _sender() -> Dictionary:
	return roster.get(multiplayer.get_remote_sender_id(), {}) if hosting() else {}


# ------------------------------------------------------------------ ranking

## Ids from the first to the last: best lap in a time trial, finish time then distance in a race.
func standings() -> Array:
	var ids := roster.keys()
	ids.sort_custom(_is_ahead)
	return ids


func my_place() -> int:
	return standings().find(my_id()) + 1


func _is_ahead(a: int, b: int) -> bool:
	var key := "finish" if mode == Main.Mode.RACE else "best"
	var first: float = roster[a][key]
	var second: float = roster[b][key]
	if first > 0.0 and second > 0.0 and first != second:
		return first < second
	if (first > 0.0) != (second > 0.0):
		return first > 0.0
	if mode == Main.Mode.RACE and first <= 0.0:
		var distance: float = distances.get(a, -INF)
		var other: float = distances.get(b, -INF)
		if distance != other:
			return distance > other
	return a > b # Always the same order.


# --------------------------------------------------------------------- cars

## Sends the cars this machine drives, encoded by RemoteCar. A lost message is not sent again.
func send_states(data: PackedByteArray) -> void:
	if not alone():
		_states.rpc(data)


@rpc("any_peer", "call_remote", "unreliable")
func _states(data: PackedByteArray) -> void:
	if active():
		states_received.emit(multiplayer.get_remote_sender_id(), data)


# ------------------------------------------------------------------- search

## Looks for games on the local network, until told otherwise.
func search(on: bool) -> void:
	games.clear()
	_searching.close()
	_next_search = 0.0
	if on:
		_searching.bind(0, "0.0.0.0")
		_searching.set_broadcast_enabled(true)


func searching() -> bool:
	return _searching.is_bound()


func _process(_delta: float) -> void:
	var now := _own_time()
	if _searching.is_bound():
		_search(now)
	if _answering.is_bound():
		_answer()
	if phase == Phase.CONNECTING and now > _deadline:
		_lose("NO ANSWER")
	if phase != Phase.OFF and not multiplayer.is_server() and now > _next_ping \
			and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_next_ping = now + (PING_EVERY if _measures.size() >= MEASURES else 0.1)
		_ping.rpc_id(HOST_ID, now)
	if hosting():
		_run_session(now)


func _run_session(now: float) -> void:
	var entries := roster.values()
	if phase == Phase.LOBBY and not alone():
		if clock > choice_end or entries.all(func(entry: Dictionary) -> bool: return entry.ready):
			_begin()
	elif phase == Phase.LOADING:
		if now > _deadline or entries.all(func(entry: Dictionary) -> bool: return entry.loaded):
			_go()


func _search(now: float) -> void:
	if now > _next_search:
		_next_search = now + SEARCH_EVERY
		for address in _search_addresses():
			_searching.set_dest_address(address, SEARCH_PORT)
			_searching.put_packet(QUESTION.to_utf8_buffer())
	while _searching.get_available_packet_count() > 0:
		var packet := _searching.get_packet()
		_note_game(packet, _searching.get_packet_ip(), now)
	for key: int in games.keys():
		if now - games[key].seen > GAME_LIFE:
			games.erase(key)


## Broadcast on every network this machine is on, assumed to be /24, and this machine itself.
func _search_addresses() -> Array[String]:
	var out: Array[String] = ["127.0.0.1", "255.255.255.255"]
	for address in IP.get_local_addresses():
		if address.count(".") == 3 and not address.begins_with("127."):
			var everybody := address.get_basename() + ".255"
			if everybody not in out:
				out.append(everybody)
	return out


func _note_game(packet: PackedByteArray, address: String, now: float) -> void:
	if packet.size() > ANSWER_LIMIT:
		return
	var json := JSON.new()
	if json.parse(packet.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return
	var game: Dictionary = json.data
	if game.get("protocol") != PROTOCOL or not Circuits.exists(game.get("circuit")):
		return
	var key := int(game.get("session", 0))
	if games.has(key):
		address = games[key].address # The first way found is as good as another.
	games[key] = {
		address = address, name = clean_name(str(game.get("name", ""))), race = bool(game.get("race", false)),
		circuit = game.circuit, players = int(game.get("players", 1)), open = bool(game.get("open", false)), seen = now,
	}


func _answer() -> void:
	while _answering.get_available_packet_count() > 0:
		if _answering.get_packet().get_string_from_utf8() != QUESTION:
			continue
		_answering.set_dest_address(_answering.get_packet_ip(), _answering.get_packet_port())
		_answering.put_packet(JSON.stringify({
			protocol = PROTOCOL, session = _session, name = roster[HOST_ID].name, race = mode == Main.Mode.RACE,
			circuit = circuit, players = players(), open = _open(),
		}).to_utf8_buffer())
