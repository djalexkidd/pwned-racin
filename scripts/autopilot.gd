class_name Autopilot
extends RefCounted
## Simple driver used by the title screen demo and by the automated tests.

## How far ahead to aim over a series of jumps. Any closer, each landing amplifies the corrections made
## before the last flight, until the car leaves the road.
const HOP_REACH := 80.0

var track: Track
var car: Car
var traffic: Traffic
## Scales cornering speed; above 1 it starts driving recklessly.
var skill := 0.85
var top_speed := 45.0
var respect_jump := true
var jump_factor := 1.0
## Last result of `Track.locate()` for the car.
var here := {}

var _lateral := 2.75
var _hint := 0
var _pace := 45.0 # Top speed where the car is.


func _init(on_track: Track, with_car: Car, among: Traffic) -> void:
	track = on_track
	car = with_car
	traffic = among


func restart(s: float, lateral := 2.75) -> void:
	relocate(s)
	_lateral = lateral


func relocate(s: float) -> void:
	_hint = track.index_at(s)


func drive(delta: float) -> Dictionary:
	here = track.locate(car.global_position, _hint)
	_hint = here.index
	var speed := maxf(car.speed, 0.0)
	var in_loop: bool = here.s > track.loop_start - 25.0 and here.s < track.loop_end + 10.0

	_pace = track.pace_at(here.s, top_speed)
	var choice := _choose_lane(speed, in_loop)
	var limit := choice.y
	_lateral = move_toward(_lateral, choice.x, 4.5 * delta)

	# Look at the road ahead for curves and stunts.
	var d := 0.0
	while d < 25.0 + speed * 2.2:
		var s := track.wrap_distance(here.s + d)
		var pace := track.pace_at(s, 0.0)
		var allowed := pace if pace > 0.0 else top_speed
		if s > track.loop_start - 20.0 and s < track.loop_end + 5.0:
			allowed = pace if pace > 0.0 else track.loop_speed
		elif respect_jump and s > track.jump_start - 4.0 and s < track.jump_end:
			allowed = track.jump_speed * jump_factor
		elif s > track.bank_start and s < track.bank_end:
			allowed = 32.0
		elif pace == 0.0:
			allowed = minf(top_speed, track.corner_speed(s, skill))
		for zone in track.speed_zones:
			if s > zone.x and s < zone.y:
				allowed = minf(allowed, zone.z)
		limit = minf(limit, sqrt(allowed * allowed + 2.0 * 6.0 * d))
		d += 8.0

	# Pure pursuit steering.
	var reach := clampf(5.0 + speed * 0.42, 6.0, 26.0)
	if in_loop or track.is_twisted(here.s):
		reach = 7.0
	elif track.is_hopping(here.s):
		reach = HOP_REACH
	var local := car.global_transform.affine_inverse() * track.lane_point(here.s + reach, _lateral)
	var angle := atan2(2.0 * local.x * 2.55, local.x * local.x + local.z * local.z)
	var lock := deg_to_rad(lerpf(32.0, 15.0, sqrt(clampf(speed / 50.0, 0.0, 1.0))))
	return {
		steer = clampf(angle * 1.15 / lock, -1.0, 1.0),
		throttle = clampf((limit - speed) * 0.5, 0.0, 1.0),
		brake = clampf((speed - limit - 0.7) * 0.3, 0.0, 1.0),
	}


## Where to drive among the others, as (metres right of the centre, speed limit).
## Traffic: changes lanes when that is safe, otherwise follows.
func _choose_lane(speed: float, in_loop: bool) -> Vector2:
	var lane := 2.75
	var limit := _pace
	if not in_loop:
		var blocked := _nearest(1.0, speed, 4.0 + speed * 1.7)
		if blocked.gap < INF:
			# In the reverse direction, most of the lap comes after the loop.
			var clear_of_loop: bool = track.loop_start < 0.0 or here.s < track.loop_start - 160.0 or (track.reversed and here.s > track.loop_end + 20.0)
			if clear_of_loop and _nearest(-1.0, speed, 45.0 + speed * 3.0).gap == INF:
				lane = -2.75
			else:
				limit = minf(limit, blocked.speed + maxf(blocked.gap - 9.0, -4.0) * 0.6)
	else:
		lane = 0.0
	if here.s > track.loop_start - 100.0 and here.s < track.loop_end:
		lane = 0.0
	var imposed := track.lane_at(here.s)
	if imposed >= 0.0:
		lane = imposed
	return Vector2(lane, limit)


## Closest vehicle of a lane within `distance` ahead of the car.
func _nearest(lane: float, _speed: float, distance: float) -> Dictionary:
	var best := { gap = INF, speed = 0.0 }
	var inverse := car.global_transform.affine_inverse()
	for vehicle in traffic.vehicles:
		var local := inverse * vehicle.global_position
		if vehicle.lane != lane or local.z > 3.0 or -local.z > distance or absf(local.x) > 14.0:
			continue
		var gap := -local.z - vehicle.size.z * 0.5
		if gap < best.gap:
			best = { gap = gap, speed = vehicle.current_speed }
	return best
