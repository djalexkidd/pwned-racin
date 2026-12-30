class_name Replay
extends Node
## Keeps the last seconds of the race in memory and plays them back from a
## trackside camera, with slow motion at the moment of the crash. The car then
## explodes and burns until the end.

## Sent `voice_lead` seconds before the impact, in real time.
signal voice_cue
signal impact
signal finished

const FRAME := 1.0 / 60.0
## Footage kept before the crash: enough for the longest announcement.
const BEFORE := 5.0
## What is shown before the announcer starts, in real time.
const LEAD_IN := 1.0
const AFTER := 1.3
const SLOW_FROM := 0.3
const SLOW_RATE := 0.35
const HOLD := 0.5 # On the last picture, once the car no longer moves.

var car: Car
var traffic: Traffic
var rivals: Rivals
var camera: Camera3D
var playing := false
var explosion := Explosion.new()
## Values for the dashboard while the replay runs.
var shown := {}

var _frames: Array[Dictionary] = []
var _tick := 0
var _crash_index := -1
var _time := 0.0
var _crash_time := 0.0
var _hold := 0.0
var _voice_lead := 0.0
var _voice_sent := false
var _freeze := 0.0 # Time left on the first frame.
var _impact_sent := false
var _side := Vector3.RIGHT
var _focus := Vector3.ZERO


func _ready() -> void:
	add_child(explosion)


func clear() -> void:
	_frames.clear()
	_crash_index = -1
	stop()


## Called on every physics tick while the race or the crash is live.
func record() -> void:
	_tick += 1
	if _tick % 2 != 0:
		return
	_add_frame()
	if _crash_index < 0 and _frames.size() > int(BEFORE / FRAME):
		_frames.pop_front()


func _add_frame() -> void:
	var others: Array[Transform3D] = []
	for vehicle in traffic.vehicles:
		others.append(vehicle.global_transform)
	_frames.append({
		car = car.global_transform, steer = car.steer_angle, spin = car.wheel_spin,
		travel = car.compression.duplicate(), speed = car.speed, rpm = car.rpm, gear = car.gear,
		traffic = others, rivals = rivals.snapshot() if rivals.is_inside_tree() else ([] as Array[Dictionary]),
	})


func mark_crash() -> void:
	if _frames.is_empty():
		# Crashed before anything was recorded: the replay still needs a frame.
		_add_frame()
	_crash_index = _frames.size() - 1


func has_enough_after() -> bool:
	return _crash_index >= 0 and _frames.size() - _crash_index > int(AFTER / FRAME)


## `voice_lead` is how long the announcer speaks before the word "PWNED". The
## replay starts `LEAD_IN` earlier, in real time.
func start(voice_lead := 0.0) -> void:
	_put_out()
	playing = not _frames.is_empty()
	_hold = 0.0
	_impact_sent = false
	_voice_sent = false
	_voice_lead = voice_lead
	_crash_time = maxi(_crash_index, 0) * FRAME
	# The end of the announcement plays over the slow motion.
	var shown_before := voice_lead + LEAD_IN
	var slow_part := minf(shown_before * SLOW_RATE, SLOW_FROM)
	_time = maxf(_crash_time - slow_part - (shown_before - slow_part / SLOW_RATE), 0.0)
	# A crash right after a respawn leaves little to show before the impact:
	# hold the first frame for as long as the announcer needs.
	_freeze = 0.0
	_freeze = maxf(voice_lead - time_to_impact(), 0.0)
	if not playing:
		finished.emit()
		return
	_choose_side()
	_focus = _frames[_first_shown()].car.origin
	advance(0.0)


func stop() -> void:
	playing = false
	_put_out()


func _put_out() -> void:
	explosion.reset()
	car.set_burnt(false)


func _explode() -> void:
	var at: Transform3D = _frames[maxi(_crash_index, 0)].car
	var next: Transform3D = _frames[mini(maxi(_crash_index, 0) + 1, _frames.size() - 1)].car
	var ground := Plane(Vector3.UP, at.origin.y - Car.RIDE_HEIGHT)
	var query := PhysicsRayQueryParameters3D.create(at.origin + Vector3.UP, at.origin + Vector3.DOWN * 30.0, 1, [car.get_rid()])
	var hit := car.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit.normal.y > 0.5:
		ground = Plane(hit.normal, hit.position)
	explosion.start(at, (next.origin - at.origin) / FRAME * SLOW_RATE, ground)
	car.set_burnt(true)


## Real time left before the impact, slow motion included.
func time_to_impact() -> float:
	var remaining := _crash_time - _time
	var slow_part := minf(remaining, SLOW_FROM)
	return _freeze + remaining - slow_part + slow_part / SLOW_RATE


func advance(delta: float) -> void:
	_step_time(delta)
	if not _voice_sent and time_to_impact() <= _voice_lead:
		_voice_sent = true
		voice_cue.emit()
	if not _impact_sent and _time >= _crash_time:
		_impact_sent = true
		_explode()
		impact.emit()
	var last := _frames.size() - 1
	var position := minf(_time / FRAME, last)
	var i := int(position)
	var j := mini(i + 1, last)
	var t := position - i
	var a := _frames[i]
	var b := _frames[j]
	var at: Transform3D = a.car.interpolate_with(b.car, t)
	car.pose_visual(at, lerpf(a.steer, b.steer, t), lerp_angle(a.spin, b.spin, t), b.travel)
	for k in traffic.vehicles.size():
		var from: Transform3D = a.traffic[k]
		var to: Transform3D = b.traffic[k]
		# Do not smear a vehicle that was teleported between two frames.
		var jumped := from.origin.distance_squared_to(to.origin) > 25.0
		traffic.vehicles[k].visual.global_transform = to if jumped else from.interpolate_with(to, t)
	rivals.pose(a.rivals, b.rivals, t)
	explosion.advance(delta, at)
	shown = { speed = a.speed, rpm = a.rpm, gear = a.gear }
	_move_camera(at, delta)
	if position >= last:
		_hold += delta
		if _hold >= HOLD:
			playing = false
			finished.emit()


## Moves the playback position, splitting the step where the speed changes.
func _step_time(delta: float) -> void:
	var frozen := minf(delta, _freeze)
	_freeze -= frozen
	delta -= frozen
	var normal := clampf(_crash_time - SLOW_FROM - _time, 0.0, delta)
	_time += normal + (delta - normal) * SLOW_RATE


## Frame at the current position, the first one of the replay when it starts.
func _first_shown() -> int:
	return mini(int(_time / FRAME), _frames.size() - 1)


## Films from the side with the clearest view of the crash.
func _choose_side() -> void:
	var crash: Vector3 = _frames[maxi(_crash_index, 0)].car.origin
	var first: Transform3D = _frames[_first_shown()].car
	var travel: Vector3 = crash - first.origin
	travel.y = 0.0
	if travel.length() < 8.0:
		travel = -first.basis.z
		travel.y = 0.0
	_side = travel.normalized().cross(Vector3.UP)
	if _side.length_squared() < 0.5:
		_side = Vector3.RIGHT
	if _clearance(crash, -_side) > _clearance(crash, _side):
		_side = -_side


func _clearance(crash: Vector3, side: Vector3) -> float:
	var space := car.get_world_3d().direct_space_state
	var total := 0.0
	var last := maxi(_crash_index, 0)
	var first := mini(_first_shown(), last)
	for index: int in [first, (first + last) / 2, last]:
		var from: Vector3 = _frames[index].car.origin + Vector3.UP * 1.5
		var query := PhysicsRayQueryParameters3D.create(from, from + _camera_offset(side), 1, [car.get_rid()])
		var hit := space.intersect_ray(query)
		var weight := 2.0 if from.distance_to(crash) < 3.0 else 1.0
		total += weight * (1.0 if hit.is_empty() else from.distance_to(hit.position) / 25.0)
	return total


func _camera_offset(side: Vector3) -> Vector3:
	return side * 21.0 + Vector3.UP * 7.5


func _move_camera(at: Transform3D, delta: float) -> void:
	_focus = at.origin if delta <= 0.0 else _focus.lerp(at.origin, 1.0 - exp(-9.0 * delta))
	var wanted := _focus + _camera_offset(_side)
	wanted.y = maxf(wanted.y, 3.0)
	# Come closer when a wall or a hill hides the car.
	var space := car.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(_focus + Vector3.UP * 1.5, wanted, 1, [car.get_rid()])
	var hit := space.intersect_ray(query)
	if not hit.is_empty() and _focus.distance_to(hit.position) > 7.0:
		wanted = hit.position + (_focus - hit.position).normalized() * 0.8
	camera.global_position = wanted if delta <= 0.0 else camera.global_position.lerp(wanted, 1.0 - exp(-10.0 * delta))
	camera.look_at(_focus + Vector3.UP * 0.4)
