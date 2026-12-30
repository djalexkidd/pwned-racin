class_name Rivals
extends Node3D
## The computer-driven cars of the RACE mode: seven, or as many as wanted in a network game. They are
## real `Car`s, with the same physics and crash rules as the player's, driven by `RivalDriver`.

const COUNT := 7
## Starting grid: two staggered columns, the player on the last place, on the right.
const GRID_FIRST := 8.0
const GRID_STEP := 4.5
const GRID_LANE := 2.75
## Pace from the front of the grid to the back.
const TOP_SPEEDS := Vector2(54.0, 46.0)
const SKILLS := Vector2(0.92, 0.8)
const SKILL_MAX := 0.94 # Beyond this they slide off in the fast corners.
const JUMP_FACTOR := 1.25
## Rivals ease off when far ahead of the player and push when far behind.
const ELASTIC := 0.0003 # Per metre.
const ELASTIC_MAX := 0.07
const COOL_DOWN_SPEED := 25.0 # After the finish.
const WRECK_TIME := 2.5
const STUCK_TIME := 4.0
## A car put back on the road goes through the others until it has this speed and
## this much space around it.
const GHOST_SPEED := 8.0
const GHOST_SPACE := 7.0
## Physics ticks between two decisions of a driver.
const THINK_EVERY := 2


class Rival:
	var car := Car.new()
	var driver: RivalDriver
	var lap := 1
	var progress := 0.0
	var top_speed := 0.0
	var skill := 0.0
	var finished := false
	var lost := 0.0 # Time spent wrecked, or without moving forward.
	var velocity := Vector3.ZERO # Kept while held.
	var spin := Vector3.ZERO


var player: Car
## Where the player is, pushed by Main on every tick.
var player_lateral := 0.0
var player_distance := 0.0
var player_track: Track
## Those taking part in the race.
var field: Array[Rival] = []
## Every car of the race: the player's, those of the field, then the guests.
var cars: Array[Car] = []
## Cars of a network race driven on other machines.
var guests: Array[RemoteCar] = []

var _garage: Array[Rival] = [] # Out of the tree while they do not take part.
var _tracks: Array[Track] = [] # One per route, never in the tree: only for their centrelines.
var _tracks_of := "" # Circuit they belong to.
var _ghosts: Array[Car] = []
var _held := false
var _tick := 0


func _init(against: Car, controls: Controls) -> void:
	name = "Rivals"
	player = against
	cars.append(player)
	var settings := Settings.new() # Not the player's: they are always in automatic.
	for i in COUNT:
		var rival := Rival.new()
		rival.car.name = "Rival%d" % (i + 1)
		rival.car.controls = controls
		rival.car.settings = settings
		_garage.append(rival)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_free_tracks()
		for rival in _garage:
			rival.car.free()


func _free_tracks() -> void:
	for track in _tracks:
		track.free()
	_tracks.clear()


## Distance of a place of the grid along the lap, 0 being the pole position.
static func grid_distance(track: Track, place: int) -> float:
	return track.start_distance - GRID_FIRST - GRID_STEP * place


static func grid_lateral(place: int) -> float:
	return -GRID_LANE if place % 2 == 0 else GRID_LANE


## Lines everybody up, engines off, with one rival per colour (see VehicleModels.CAR_COLORS). Must be in the tree.
func line_up(circuit: String, colors: Array[int]) -> void:
	if _tracks_of != circuit:
		_free_tracks()
		_tracks_of = circuit
		_tracks.append(Circuits.create(circuit))
		for route in range(1, _tracks[0].route_count()):
			_tracks.append(Circuits.create(circuit))
			_tracks[route].use_route(route)
	_held = false
	for car in _ghosts.duplicate():
		_make_solid(car)
	_set_field(colors.size())
	for i in field.size():
		var rival := field[i]
		var rank := float(i) / (field.size() - 1) if field.size() > 1 else 0.5
		rival.car.set_paint(VehicleModels.car_color(colors[i]))
		rival.top_speed = lerpf(TOP_SPEEDS.x, TOP_SPEEDS.y, rank)
		rival.skill = lerpf(SKILLS.x, SKILLS.y, rank)
		rival.lap = 1
		rival.finished = false
		rival.lost = 0.0
		rival.driver = RivalDriver.new(_tracks.pick_random(), rival.car, null)
		rival.driver.rivals = self
		rival.driver.jump_factor = JUMP_FACTOR
		rival.driver.line = grid_lateral(i) * randf_range(0.4, 1.0)
		rival.car.engine_on = false
		_tracks[0].set_flight(rival.car, 0.0)
		rival.car.driver_override = { steer = 0.0, throttle = 0.0, brake = 1.0 }
		_put(rival, grid_distance(rival.driver.track, i), grid_lateral(i))


func _set_field(amount: int) -> void:
	while field.size() > amount:
		_garage.push_front(field.pop_back())
		remove_child(_garage[0].car)
	while field.size() < amount:
		field.append(_garage.pop_front())
		add_child(field[-1].car)
	cars = [player]
	for rival in field:
		cars.append(rival.car)
	cars.append_array(guests)


func add_guest(car: RemoteCar) -> void:
	guests.append(car)
	cars.append(car)
	for ghost in _ghosts:
		ghost.add_collision_exception_with(car)


func remove_guest(car: RemoteCar) -> void:
	if car not in guests:
		return
	guests.erase(car)
	cars.erase(car)
	for other in cars:
		other.remove_collision_exception_with(car)


func go() -> void:
	for rival in field:
		rival.car.engine_on = true


## Drives the player's car among the others, after the finish or in tests.
func player_driver(track: Track) -> RivalDriver:
	var driver := RivalDriver.new(track, player, null)
	driver.rivals = self
	return driver


## Stops time for the rivals during the replay, then lets them go on.
func hold(held: bool) -> void:
	if held == _held:
		return
	_held = held
	for rival in field:
		if held:
			rival.velocity = rival.car.linear_velocity
			rival.spin = rival.car.angular_velocity
		rival.car.freeze = held
		if not held:
			rival.car.linear_velocity = rival.velocity
			rival.car.angular_velocity = rival.spin


# ------------------------------------------------------------------ ranking

## Distance covered since the first finish line. Routes of different lengths count
## the same from the fork to the end of the lap.
func race_distance(track: Track, lap: int, s: float) -> float:
	var full := _tracks[0].length
	if s > track.fork:
		s = track.fork + (s - track.fork) * (full - track.fork) / (track.length - track.fork)
	return (lap - 1) * full + s


## Place of the player, from 1.
func player_place() -> int:
	var place := 1
	for rival in field:
		if rival.finished or _distance_of(rival) > player_distance:
			place += 1
	return place


func _distance_of(rival: Rival) -> float:
	return race_distance(rival.driver.track, rival.lap, rival.progress)


func distance_of(index: int) -> float:
	return _distance_of(field[index])


## Distance of the player the rivals adapt their pace to: the first one.
func _leading_distance() -> float:
	var out := player_distance
	for guest in guests:
		out = maxf(out, guest.distance)
	return out


func lateral_of(car: Car) -> float:
	if car == player:
		return player_lateral
	if car is RemoteCar:
		return car.lateral
	return field[cars.find(car) - 1].driver.here.get("lateral", 0.0)


## True when `car` follows the same branches as `track`.
func same_route(track: Track, car: Car) -> bool:
	if car is RemoteCar:
		return absf(car.route_length - track.length) < 0.1
	var other := player_track if car == player else field[cars.find(car) - 1].driver.track
	return is_equal_approx(other.length, track.length)


# ------------------------------------------------------------------ driving

func _physics_process(delta: float) -> void:
	if _held:
		return
	_tick += 1
	_update_ghosts()
	for i in field.size():
		var rival := field[i]
		if not rival.car.engine_on:
			continue
		if rival.car.has_crashed:
			rival.lost += delta
			if rival.lost > WRECK_TIME:
				_recover(rival)
		elif (_tick + i) % THINK_EVERY == 0:
			_drive(rival, delta * THINK_EVERY)


func _drive(rival: Rival, delta: float) -> void:
	var driver := rival.driver
	var pace := 1.0 + clampf((_leading_distance() - _distance_of(rival)) * ELASTIC, -ELASTIC_MAX, ELASTIC_MAX)
	driver.top_speed = COOL_DOWN_SPEED if rival.finished else rival.top_speed * pace
	driver.skill = minf(rival.skill * pace, SKILL_MAX)
	rival.car.driver_override = driver.drive(delta)
	var track := driver.track
	var here := driver.here
	track.set_flight(rival.car, here.s)
	var step := fposmod(here.s - track.wrap_distance(rival.progress) + track.length * 0.5, track.length) - track.length * 0.5
	if step > 0.0 and here.gap < 22.0 and here.height > -track.fall_limit and absf(here.lateral) < track.half_widths[here.index] + 7.0:
		rival.progress += step
		rival.lost = 0.0
	else:
		rival.lost += delta
		if rival.lost > STUCK_TIME:
			_recover(rival)
			return
	if rival.progress >= track.length:
		rival.progress -= track.length
		rival.lap += 1
		rival.finished = rival.finished or rival.lap > Main.LAPS
		# Another branch for this lap: routes only differ after the fork.
		driver.track = _tracks.pick_random()
		driver.relocate(rival.progress)


## Puts a wrecked or lost car back on the road, as for the player.
func _recover(rival: Rival) -> void:
	var track := rival.driver.track
	var line := track.start_distance if rival.lap == 1 else 0.0
	var s := line - GRID_FIRST
	if rival.progress > line + 20.0:
		s = track.respawn_distance(rival.progress)
	_make_ghost(rival.car)
	_put(rival, s, rival.driver.line)


func _put(rival: Rival, s: float, lateral: float) -> void:
	rival.progress = s
	rival.lost = 0.0
	rival.driver.restart(s, lateral)
	rival.driver.here = { index = rival.driver.track.index_at(s), s = s, lateral = lateral, height = 0.0, gap = 0.0 }
	rival.car.place(rival.driver.track.place_frame(s, lateral), lateral)


# ------------------------------------------------------------------- ghosts

## The player comes back at a standstill, engine off, in the middle of the race.
func ghost_player() -> void:
	_make_ghost(player)


func is_ghost(car: Car) -> bool:
	return car in _ghosts


func _make_ghost(car: Car) -> void:
	if car in _ghosts:
		return
	_ghosts.append(car)
	for other in cars:
		if other != car:
			car.add_collision_exception_with(other)


func _make_solid(car: Car) -> void:
	_ghosts.erase(car)
	for other in cars:
		if other != car and other not in _ghosts:
			car.remove_collision_exception_with(other)
			other.remove_collision_exception_with(car)


func _update_ghosts() -> void:
	for car: Car in _ghosts.duplicate():
		if car.stalled or car.has_crashed or car.speed < GHOST_SPEED:
			continue
		var clear := true
		for other in cars:
			clear = clear and (other == car or other.global_position.distance_to(car.global_position) > GHOST_SPACE)
		if clear:
			_make_solid(car)


# ------------------------------------------------------------------ display

func render() -> void:
	for rival in field:
		rival.car.render()


## What the replay needs to show the rivals later.
func snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for rival in field:
		var car := rival.car
		out.append({ at = car.global_transform, steer = car.steer_angle, spin = car.wheel_spin, travel = car.compression.duplicate() })
	return out


## Shows the rivals between two snapshots.
func pose(from: Array[Dictionary], to: Array[Dictionary], t: float) -> void:
	for i in from.size():
		var a := from[i]
		var b := to[i]
		# Do not smear a car that was put back on the road between two frames.
		var jumped: bool = a.at.origin.distance_squared_to(b.at.origin) > 25.0
		var at: Transform3D = b.at if jumped else a.at.interpolate_with(b.at, t)
		field[i].car.pose_visual(at, lerpf(a.steer, b.steer, t), lerp_angle(a.spin, b.spin, t), b.travel)
