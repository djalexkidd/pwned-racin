class_name Traffic
extends Node3D
## Two-way traffic. Vehicles follow lanes offset from the road's centreline,
## keep their distance, and brake when the player blocks their lane.

const FLEET := [
	["sedan", "e8a020"], ["truck", "b83038"], ["van", "e8e8e8"], ["sedan", "3060c0"],
	["sports", "f0d020"], ["dumper", "e88a28"], ["sedan", "30a060"], ["van", "4090d0"],
	["sedan", "f07818"], ["truck", "a02830"], ["sports", "ffffff"], ["sedan", "8040a0"],
	["dumper", "d8a020"], ["sedan", "c8c8d0"],
]

## The loop starts to bend the road ahead of a vehicle this far from it.
const LOOP_APPROACH := 15.0

var track: Track
var player: Car
var vehicles: Array[TrafficVehicle] = []
var active := true

var _garage: Array[TrafficVehicle] = [] # Out of the tree while there is no traffic.
var _distances := PackedFloat32Array()
var _length := 0.0


func _init(on_track: Track) -> void:
	name = "Traffic"
	track = on_track
	var frames := track.traffic_frames
	for i in frames.size():
		_distances.append(_length)
		_length += frames[i].origin.distance_to(frames[(i + 1) % frames.size()].origin)


func _ready() -> void:
	for i in track.traffic_count:
		var model: Array = FLEET[i % FLEET.size()]
		var vehicle := TrafficVehicle.new()
		vehicle.setup(model[0], Color(model[1]))
		vehicle.lane = 1.0 if i % 2 == 0 else -1.0
		vehicle.cruise = randf_range(13.0, 18.0)
		add_child(vehicle)
		vehicles.append(vehicle)
	reset()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for vehicle in _garage:
			vehicle.free()


## Takes every vehicle off the circuit, for the races against rivals, or brings them back.
func set_present(present: bool) -> void:
	if present:
		for vehicle in _garage:
			add_child(vehicle)
		vehicles.append_array(_garage)
		_garage.clear()
	else:
		for vehicle in vehicles:
			remove_child(vehicle)
		_garage.append_array(vehicles)
		vehicles.clear()


## Spreads the vehicles evenly, keeping the start line clear.
func reset() -> void:
	for i in vehicles.size():
		var vehicle := vehicles[i]
		vehicle.travelled = fposmod(90.0 + _length * i / vehicles.size(), _length)
		_restore(vehicle)


## Moves vehicles out of the way of a respawn, and repairs the wrecked ones.
func clear_around(point: Vector3, radius := 70.0) -> void:
	for vehicle in vehicles:
		var attempts := 0
		while attempts < 8 and (_pose(vehicle).origin.distance_to(point) < radius or _is_crowded(vehicle)):
			vehicle.travelled = fposmod(vehicle.travelled + _length * 0.137, _length)
			attempts += 1
		_restore(vehicle)


func _physics_process(delta: float) -> void:
	for vehicle in vehicles:
		if vehicle.knocked:
			vehicle.track_physics()
			continue
		if not active:
			vehicle.move_to(vehicle.global_transform, delta)
			continue
		var wanted := vehicle.cruise
		var pose := _pose(vehicle)
		wanted = minf(wanted, _corner_speed(vehicle))
		var gap := _gap_ahead(vehicle)
		var player_gap := _player_gap(vehicle, pose)
		gap = minf(gap, player_gap)
		if gap < 26.0:
			wanted = minf(wanted, maxf(gap - 7.0, 0.0) * 0.8)
		vehicle.current_speed = move_toward(vehicle.current_speed, wanted, (9.0 if wanted < vehicle.current_speed else 3.0) * delta)
		vehicle.travelled = fposmod(vehicle.travelled + vehicle.current_speed * vehicle.lane * delta, _length)
		vehicle.move_to(_pose(vehicle), delta)


func _restore(vehicle: TrafficVehicle) -> void:
	vehicle.knocked = false
	vehicle.freeze = true
	vehicle.current_speed = vehicle.cruise * 0.8
	vehicle.move_to(_pose(vehicle), 1.0, true)


func _index(distance: float) -> int:
	return clampi(_distances.bsearch(distance, false) - 1, 0, _distances.size() - 1)


func _pose(vehicle: TrafficVehicle) -> Transform3D:
	# Rest the vehicle on both axles rather than on a single point.
	var reach := vehicle.size.z * 0.35
	var front := _lane_point(vehicle, vehicle.travelled + reach * vehicle.lane)
	var back := _lane_point(vehicle, vehicle.travelled - reach * vehicle.lane)
	var up := (front.basis.y + back.basis.y).normalized()
	var forward := (front.origin - back.origin).normalized()
	var right := forward.cross(up).normalized()
	return Transform3D(Basis(right, right.cross(forward), -forward), (front.origin + back.origin) * 0.5)


func _lane_point(vehicle: TrafficVehicle, distance: float) -> Transform3D:
	distance = fposmod(distance, _length)
	var frames := track.traffic_frames
	var i := _index(distance)
	var j := (i + 1) % frames.size()
	var span := (_length if j == 0 else _distances[j]) - _distances[i]
	var t := clampf((distance - _distances[i]) / maxf(span, 0.001), 0.0, 1.0)
	var up := frames[i].basis.y.lerp(frames[j].basis.y, t).normalized()
	var right := frames[i].basis.x.lerp(frames[j].basis.x, t).normalized()
	var offset := lerpf(track.traffic_half_widths[i], track.traffic_half_widths[j], t) * 0.5 * vehicle.lane
	return Transform3D(Basis(right, up, right.cross(up)), frames[i].origin.lerp(frames[j].origin, t) + right * offset)


## Slows down for curves and for the crest of the jump, but not in the loop.
func _corner_speed(vehicle: TrafficVehicle) -> float:
	if vehicle.travelled > track.traffic_loop.x - LOOP_APPROACH and vehicle.travelled < track.traffic_loop.y + LOOP_APPROACH:
		return vehicle.cruise
	var here := _lane_point(vehicle, vehicle.travelled)
	var ahead := _lane_point(vehicle, vehicle.travelled + 14.0 * vehicle.lane)
	var bend := here.basis.z.angle_to(ahead.basis.z)
	return clampf(20.0 - bend * 45.0, 9.0, 20.0)


func _gap_ahead(vehicle: TrafficVehicle) -> float:
	var best := INF
	for other in vehicles:
		if other == vehicle or other.lane != vehicle.lane or other.knocked:
			continue
		var gap := fposmod((other.travelled - vehicle.travelled) * vehicle.lane, _length)
		best = minf(best, gap - (other.size.z + vehicle.size.z) * 0.5 + 4.0)
	return best


func _player_gap(vehicle: TrafficVehicle, pose: Transform3D) -> float:
	if player == null:
		return INF
	var local := pose.affine_inverse() * player.global_position
	if local.z > 0.0 or absf(local.x) > 2.0 or absf(local.y) > 3.0:
		return INF
	return -local.z - vehicle.size.z * 0.5


func _is_crowded(vehicle: TrafficVehicle) -> bool:
	for other in vehicles:
		if other != vehicle and other.lane == vehicle.lane:
			var gap := absf(other.travelled - vehicle.travelled)
			if minf(gap, _length - gap) < 25.0:
				return true
	return false
