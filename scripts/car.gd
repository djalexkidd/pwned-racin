class_name Car
extends RigidBody3D
## The player's car, and its rivals in a race: four ray-cast wheels, slip-angle tyres sharing a friction
## circle, a four-speed gearbox, and a steering torque for force feedback.

signal crashed(reason: String)
signal stalled_out
## A gear was refused because the clutch pedal was not down.
signal gears_ground
signal cow_hit

const WHEEL_RADIUS := 0.32
const WHEEL_X := 0.78
const FRONT_Z := -1.3
const REAR_Z := 1.25
const HARDPOINT_Y := 0.05
const SUSPENSION_LENGTH := 0.35
const RAY_MARGIN := 0.5
const SPRING := 45000.0
const DAMPER := 4200.0
const BUMP_START := 0.17
const BUMP_SPRING := 420000.0
const RIDE_HEIGHT := 0.55
const BURNT_TINT := Color(0.16, 0.14, 0.13)

## Ground, cars and traffic, cars of the other players (RemoteCar.LAYER).
const COLLISIONS := 1 | 2 | 4

const FRONT_GRIP := 1.12
const REAR_GRIP := 1.24
const GRASS_GRIP := 0.55
const TYRE_STIFFNESS := 11.0
const TYRE_SHAPE := 1.5
const MAX_LOAD := 11000.0 # Grip stops growing with load beyond this.

const GEAR_RATIOS: Array[float] = [0.0, 11.0, 7.0, 5.0, 3.6]
const REVERSE_RATIO := 11.0
const IDLE_RPM := 900.0
const REDLINE := 7200.0
const PEAK_TORQUE := 430.0
const ENGINE_INERTIA := 0.25
const STALL_RPM := 420.0
const CLUTCH_TORQUE := 600.0
## Pedal travel over which the clutch bites: fully gripping below the first
## value, fully open above the second.
const CLUTCH_GRIPS := 0.25
const CLUTCH_OPEN := 0.7
## How far down the pedal must be to change gear.
const CLUTCH_SHIFT := 0.6
## Beyond this force the rear tyres spin instead of dragging the engine down.
const TRACTION := 9500.0
const STARTER_TIME := 0.7
const BRAKE_FORCE := 17000.0
const DRAG := 0.7
const ROLLING := 160.0

# Help given to the keyboard only, whose keys are all or nothing, see _update_steering().
## Slip angle (radians) the front tyres are held under, just before their peak grip.
const KEY_SLIP := 0.115
## The same at walking pace, where the direction of travel means little.
const KEY_SLIP_SLOW := 0.6
## Sideways acceleration, as a share of the load on the wheels, and drift (radians) beyond which it steers back.
const KEY_TURN := 1.15
const KEY_DRIFT := 0.14
## Share of the grip a pedal always gets, even when the turn wants it all.
const KEY_PEDAL_SHARE := 0.25

# Force feedback. Lever arms in metres, torques in N.m at the front wheels.
## Pneumatic trail of a tyre rolling straight. It vanishes at TRAIL_GONE (radians
## of slip), just past peak grip: the wheel going light announces understeer.
const PNEUMATIC_TRAIL := 0.045
const TRAIL_GONE := 0.2
## Trail from the steering geometry, which stays and asks for counter-steer.
const CASTER_TRAIL := 0.022
## Turns uneven drag (braking with one wheel on the grass) into a pull.
const SCRUB_RADIUS := 0.06
## Turns a bump under one front wheel into a kick.
const BUMP_ARM := 0.03
const BUMP_MAX := 0.35
const BUMP_MEMORY := 0.15
## Torque felt as full force.
const FULL_TORQUE := 480.0
## Force needed to overcome the friction inside a gear-driven wheel.
const GEAR_FRICTION := 0.05
## Channels of the wheel extension.
enum Vibration { SURFACE, TYRES, ENGINE, JOLT }

const LANDING_LIMIT := 9.0
const IMPACT_LIMIT := 7.5
const TRAFFIC_IMPACT_LIMIT := 4.0
## Between two racing cars, head-on speed only: rubbing is part of racing.
const CAR_IMPACT_LIMIT := 10.0
## Enough to make a cow moo, far below a crash. Leaning on it is not a hit.
const COW_IMPACT_LIMIT := 1.0

var controls: Controls
var settings: Settings
## When set, replaces the driver: {steer, throttle, brake}.
var driver_override := {}
## The driver is busy in a menu while the game goes on: the car coasts.
var hands_off := false
var engine_on := false
var crash_enabled := true
## Share of gravity left in the air, given by the circuit.
var air_gravity := 1.0
## Multiplies the grip and the engine of the best rivals, 1 for everybody else.
var tuning := 1.0
## Given by the circuit too, see Track.
var air_steadiness := 0.0
## Where the roof points in a steady flight: not at the sky at the top of the split loop.
var flight_up := Vector3.UP
## Extra acceleration given by the circuit to hold the car on a stunt, on the ground as in the air.
var road_pull := Vector3.ZERO
var paint := Color("d01818")
## Velocity before the current physics step, for the contacts it produces.
var tick_velocity := Vector3.ZERO

var speed := 0.0 # Signed, along the car.
var rpm := IDLE_RPM
var stalled := false # The engine is dead and needs the ignition key.
var gear := 1 # -1 is reverse, 0 neutral.
var steer_angle := 0.0
var grounded_wheels := 0
var on_grass := false
var slip := 0.0 # 0 to 1, for tyre noise.
var airborne_time := 0.0
var has_crashed := false
var compression: Array[float] = [0.0, 0.0, 0.0, 0.0]
var wheel_spin := 0.0
var visual: Node3D

var _key_help := false # A keyboard is driving, and gets the help above.
var _wheel_nodes: Array[Node3D] = []
var _burnt_material: StandardMaterial3D
var _previous_transform := Transform3D.IDENTITY
var _current_transform := Transform3D.IDENTITY
var _previous_velocity := Vector3.ZERO
var _previous_angular := Vector3.ZERO
var _shift_timer := 0.0
var _starter := 0.0
var _refused_gear := 99 # Lever position already reported as ground.
var _reverse_timer := 0.0
var _upside_down_time := 0.0
## Last force sent to the wheel, -1 (left) to 1 (right), before the strength setting.
var wheel_force := 0.0
## Frequency (Hz) and amplitude of each Vibration, before the strength setting.
var wheel_vibrations: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var _steering_torque := 0.0 # Positive turns the wheel right.
var _load := 9.8 # On the four wheels, per kilogram, smoothed.
var _load_difference := 0.0 # Front right minus front left.
var _steady_load := 0.0
var _front_scrub := 0.0
var _front_locking := false
var _jolt := 0.0
var _thump := 0.0 # Gear going in.
var _grind := 0.0 # Gear refused.
var _felt_gear := 1


func _init() -> void:
	name = "Car"
	mass = 1200.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.08, 0)
	inertia = Vector3(1900, 2100, 650)
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.25
	can_sleep = false
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 8
	collision_layer = 2 # Not 1: suspension rays must never land on another car.
	collision_mask = COLLISIONS
	var material := PhysicsMaterial.new()
	material.friction = 0.35
	material.bounce = 0.1
	physics_material_override = material
	_add_box(Vector3(0, -0.02, 0), Vector3(1.8, 0.56, 4.2))
	_add_box(Vector3(0, 0.42, 0.25), Vector3(1.4, 0.4, 1.8))


func _ready() -> void:
	visual = VehicleModels.sports_car(paint)
	visual.top_level = true
	add_child(visual)
	for child in visual.get_children():
		if child.has_meta(&"wheel"):
			_wheel_nodes.append(child)


func set_paint(color: Color) -> void:
	if color == paint:
		return
	paint = color
	if visual != null:
		(visual.get_child(0) as MeshInstance3D).mesh = VehicleModels.sports_body(color)


func _add_box(at: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	add_child(shape)


## Puts the car at rest on a road frame, `lateral` metres right of the centre.
func place(frame: Transform3D, lateral: float) -> void:
	var target := frame.translated_local(Vector3(lateral, RIDE_HEIGHT, 0))
	freeze = false
	global_transform = target
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	_previous_transform = target
	_current_transform = target
	_previous_velocity = Vector3.ZERO
	_previous_angular = Vector3.ZERO
	tick_velocity = Vector3.ZERO
	has_crashed = false
	airborne_time = 0.0
	_upside_down_time = 0.0
	gear = 1 if settings.automatic else 0
	stalled = false
	_starter = 0.0
	rpm = IDLE_RPM
	speed = 0.0
	wheel_force = 0.0
	_jolt = 0.0
	_thump = 0.0
	_grind = 0.0
	_felt_gear = gear
	_steady_load = 0.0


## Smooth transform for rendering between two physics ticks.
func render_transform() -> Transform3D:
	return _previous_transform.interpolate_with(_current_transform, Engine.get_physics_interpolation_fraction())


func render() -> void:
	pose_visual(render_transform(), steer_angle, wheel_spin, compression)


## Blackens the paint while the car burns in the replay.
func set_burnt(burnt: bool) -> void:
	if _burnt_material == null:
		_burnt_material = MeshBuilder.material().duplicate()
		_burnt_material.albedo_color = BURNT_TINT
	for child in visual.get_children():
		(child as MeshInstance3D).material_override = _burnt_material if burnt else null


## Also used by the replay to show recorded states.
func pose_visual(at: Transform3D, steering: float, spin: float, travel: Array[float]) -> void:
	visual.global_transform = at
	for i in _wheel_nodes.size():
		var wheel := _wheel_nodes[i]
		wheel.position.y = HARDPOINT_Y - SUSPENSION_LENGTH + clampf(travel[i], 0.0, 0.26)
		wheel.basis = Basis(Vector3.UP, -steering if i < 2 else 0.0) * Basis(Vector3.RIGHT, -spin)


func _physics_process(delta: float) -> void:
	_previous_transform = _current_transform
	_current_transform = global_transform
	tick_velocity = linear_velocity
	if freeze:
		return
	var steer_input := controls.steer
	var throttle := controls.throttle
	var brake := controls.brake
	var handbrake := controls.handbrake
	if not driver_override.is_empty():
		steer_input = driver_override.steer
		throttle = driver_override.throttle
		brake = driver_override.brake
		handbrake = false
	elif hands_off:
		steer_input = 0.0
		throttle = 0.0
		brake = 0.0
		handbrake = false
	if has_crashed:
		throttle = 0.0
		brake = 0.3
		handbrake = false
	elif not engine_on:
		# Revving on the start line is allowed, moving is not.
		brake = 1.0

	var basis := global_basis
	speed = linear_velocity.dot(-basis.z)
	_key_help = controls.keyboard_driving and not controls.analog_wheel and driver_override.is_empty() and not hands_off and not has_crashed and not handbrake
	_update_steering(steer_input)
	var stick := uses_stick()
	if not driver_override.is_empty():
		stalled = false
	if not stick and not has_crashed and driver_override.is_empty():
		_update_drive_lever()
	if stick and not has_crashed:
		_update_stick()
	elif engine_on and not has_crashed and not stalled and driver_override.is_empty():
		_update_gearbox(throttle, brake, delta)
	elif not driver_override.is_empty():
		_automatic_shift(delta)
	if gear < 0 and not stick:
		# In automatic reverse the pedals swap roles.
		var swapped := throttle
		throttle = brake
		brake = swapped
	var drive := 0.0
	if stalled and not has_crashed:
		drive = _dead_engine_force(delta)
	elif stick and not has_crashed:
		drive = _stick_force(throttle, delta)
	elif engine_on or has_crashed:
		drive = _engine_force(throttle, delta)
	else:
		drive = _idle_rev(throttle, delta)
	_update_wheels(drive, brake, handbrake, delta)
	gravity_scale = air_gravity if grounded_wheels == 0 else 1.0
	if grounded_wheels == 0 and air_steadiness > 0.0 and not has_crashed:
		_steady_flight()

	var v := linear_velocity
	apply_central_force(-v * v.length() * DRAG - v.limit_length(1.0) * ROLLING)
	if not has_crashed:
		apply_central_force(road_pull * mass)
	if grounded_wheels > 0:
		apply_central_force(-basis.y * minf(speed * speed, 3000.0) * 1.1)
	wheel_spin = fposmod(wheel_spin + speed / WHEEL_RADIUS * delta, TAU)
	_update_force_feedback(delta)


## Keeps the nose on the flight path and the wheels down, like an arrow. Yaw is left alone.
func _steady_flight() -> void:
	if linear_velocity.length() < 10.0:
		return
	var inverse := global_basis.inverse()
	var path := inverse * linear_velocity.normalized()
	var up := inverse * flight_up
	var spin := inverse * angular_velocity
	var pitch := atan2(path.y, -path.z)
	var roll := -atan2(up.x, up.y)
	var stiffness := air_steadiness * air_steadiness
	apply_torque(global_basis * Vector3(
			(pitch * stiffness - spin.x * 2.0 * air_steadiness) * inertia.x, 0.0,
			(roll * stiffness - spin.z * 2.0 * air_steadiness) * inertia.z))


func _update_steering(input: float) -> void:
	# Less lock at speed keeps the car driveable, more so for on/off devices.
	var fast := clampf(absf(speed) / 50.0, 0.0, 1.0)
	var lock := lerpf(32.0, 15.0, sqrt(fast))
	if not controls.analog_wheel and driver_override.is_empty():
		lock = lerpf(30.0, 5.0, sqrt(fast))
	steer_angle = deg_to_rad(lock) * input
	if _key_help and speed > 0.0 and grounded_wheels > 0:
		# As much lock as the front tyres can use, measured from where they are going: the
		# car does not plough on, and a slide is met with some opposite lock.
		var inverse := global_basis.inverse()
		var path := inverse * linear_velocity
		var yaw := (inverse * angular_velocity).y
		var travel := atan2(path.x + yaw * FRONT_Z, maxf(-path.z, 1.0))
		var most := lerpf(KEY_SLIP_SLOW, KEY_SLIP, smoothstep(3.0, 9.0, speed))
		var full := deg_to_rad(32.0)
		# Neither spinning faster than the road can bend, nor drifting: swerves would add up.
		var fastest := (_load * KEY_TURN + 9.8 * absf(global_basis.x.y)) / maxf(speed, 3.0)
		var drift := atan2(path.x, maxf(-path.z, 1.0))
		var right := minf(maxf((fastest + yaw) / (0.3 * fastest) + 0.5, 0.0), (KEY_DRIFT + drift) / (0.5 * KEY_DRIFT))
		var left := minf(maxf((fastest - yaw) / (0.3 * fastest) + 0.5, 0.0), (KEY_DRIFT - drift) / (0.5 * KEY_DRIFT))
		if speed < 6.0:
			right = 1.0
			left = 1.0
		steer_angle = clampf(steer_angle, travel - most * clampf(left, -1.0, 1.0), travel + most * clampf(right, -1.0, 1.0))
		steer_angle = clampf(steer_angle, -full, full)


# ------------------------------------------------------------------ gearbox

## True when the player shifts and works the clutch.
func uses_stick() -> bool:
	return not settings.automatic and driver_override.is_empty()


## Automatic: true when the lever is in none of the four gears, which all mean D.
## Without a lever (keyboard, gamepad, paddles) the car is always in D.
func lever_out_of_drive() -> bool:
	return settings.automatic and driver_override.is_empty() and controls.has_shifter and controls.shifter_gear < 1


func needs_clutch_to_start() -> bool:
	return uses_stick() and gear != 0 and controls.clutch < CLUTCH_SHIFT


## Leaves the car with its engine off, waiting for the ignition key.
func cut_engine() -> void:
	stalled = true
	_starter = 0.0
	rpm = 0.0


## Turns the ignition key. Returns false when the car is in gear with the clutch up.
func start_engine() -> bool:
	if not stalled or _starter > 0.0:
		return true
	if needs_clutch_to_start():
		return false
	_starter = STARTER_TIME
	return true


## Stick: every gear needs the clutch down, only neutral can be reached without.
func _update_stick() -> void:
	var wanted := gear
	if controls.has_shifter:
		wanted = controls.shifter_gear
	elif controls.take(&"shift_up"):
		wanted = mini(gear + 1, GEAR_RATIOS.size() - 1)
	elif controls.take(&"shift_down"):
		wanted = maxi(gear - 1, -1)
	if wanted == gear:
		_refused_gear = 99
		return
	if wanted == 0:
		gear = 0
	elif controls.clutch >= CLUTCH_SHIFT and (wanted > 0 or speed < 3.0):
		gear = wanted
		_refused_gear = 99
	else:
		# The lever left the old gear but the new one will not go in.
		if controls.has_shifter:
			gear = 0
		if _refused_gear != wanted:
			_refused_gear = wanted
			_grind = 1.0
			gears_ground.emit()
		if not controls.has_shifter:
			_refused_gear = 99


func _dead_engine_force(delta: float) -> float:
	if _starter > 0.0:
		_starter -= delta
		rpm = 250.0
		if _starter <= 0.0:
			stalled = false
			rpm = IDLE_RPM
		return 0.0
	rpm = move_toward(rpm, 0.0, 2500.0 * delta)
	if not uses_stick():
		return 0.0
	# A dead engine still holds the car back when it is left in gear.
	return -clampf(speed, -1.0, 1.0) * 60.0 * absf(_ratio(gear)) / WHEEL_RADIUS * _clutch_grip()


## Stick: the engine spins on its own and the clutch, slipping or locked, pulls
## it and the wheels to the same speed. Returns the force at the driven wheels.
func _stick_force(throttle: float, delta: float) -> float:
	var ratio := _ratio(gear) * signf(gear) / WHEEL_RADIUS
	var offset := (rpm - 5000.0) / 5500.0
	var torque := PEAK_TORQUE * (1.0 - offset * offset * 0.9) * throttle if rpm < REDLINE else 0.0
	torque -= 45.0 * (1.0 - throttle) * rpm / 3000.0
	torque += clampf((IDLE_RPM + 60.0 - rpm) * 0.6, 0.0, 120.0) # Idle control.
	var spin := rpm * TAU / 60.0 + torque / ENGINE_INERTIA * delta
	var transmitted := 0.0
	if gear != 0:
		var capacity := minf(CLUTCH_TORQUE, TRACTION / absf(ratio)) * _clutch_grip()
		transmitted = clampf((spin - speed * ratio) * ENGINE_INERTIA / delta, -capacity, capacity)
		spin -= transmitted / ENGINE_INERTIA * delta
	rpm = clampf(spin * 60.0 / TAU, 0.0, REDLINE + 800.0)
	if rpm < STALL_RPM:
		stalled = true
		stalled_out.emit()
	return transmitted * ratio


## Share of the clutch's strength available at the current pedal position.
func _clutch_grip() -> float:
	return 1.0 - smoothstep(CLUTCH_GRIPS, CLUTCH_OPEN, controls.clutch)


## Automatic: the lever goes between N and D at any time, without the clutch.
func _update_drive_lever() -> void:
	if lever_out_of_drive():
		gear = 0
		_reverse_timer = 0.0
	elif gear == 0:
		# Back in D, possibly at speed: take the gear that suits it.
		var wanted := 1
		while wanted < GEAR_RATIOS.size() - 1 and _rpm_in(wanted) > 6700.0:
			wanted += 1
		_set_gear(wanted)


func _update_gearbox(throttle: float, brake: float, delta: float) -> void:
	_shift_timer = maxf(_shift_timer - delta, 0.0)
	controls.take(&"shift_up")
	controls.take(&"shift_down")
	if gear == 0:
		return # The lever is in N.
	# Automatic: hold the brake at a standstill to reverse, throttle to leave it.
	if gear > 0:
		_reverse_timer = _reverse_timer + delta if brake > 0.3 and throttle < 0.1 and speed < 0.6 else 0.0
		if _reverse_timer > 0.45:
			_set_gear(-1)
			_reverse_timer = 0.0
		else:
			_automatic_shift(0.0)
	elif throttle > 0.1 and speed > -0.8:
		_set_gear(1)


func _automatic_shift(delta: float) -> void:
	_shift_timer = maxf(_shift_timer - delta, 0.0)
	if _shift_timer > 0.0 or grounded_wheels == 0:
		return
	if gear < 1:
		_set_gear(1)
	elif gear < GEAR_RATIOS.size() - 1 and _rpm_in(gear) > 6700.0:
		_set_gear(gear + 1)
	elif gear > 1 and _rpm_in(gear - 1) < 5400.0:
		_set_gear(gear - 1)


func _set_gear(value: int) -> void:
	if value != gear:
		gear = value
		_shift_timer = 0.22


func _rpm_in(which: int) -> float:
	return absf(speed) / WHEEL_RADIUS * _ratio(which) * 60.0 / TAU


func _ratio(which: int) -> float:
	return REVERSE_RATIO if which < 0 else GEAR_RATIOS[which]


## Updates the engine speed and returns the force available at the driven wheels.
func _engine_force(throttle: float, delta: float) -> float:
	if gear == 0:
		_idle_rev(throttle, delta)
		return 0.0
	var wheel_rpm := _rpm_in(gear)
	# A slipping clutch lets the engine rev when pulling away.
	var launch := IDLE_RPM + throttle * 2900.0
	rpm = lerpf(rpm, clampf(maxf(wheel_rpm, launch), IDLE_RPM, REDLINE + 300.0), 1.0 - exp(-18.0 * delta))
	if _shift_timer > 0.12:
		return 0.0
	var offset := (rpm - 5000.0) / 5500.0
	var torque := PEAK_TORQUE * (1.0 - offset * offset * 0.9) * throttle
	if wheel_rpm > REDLINE:
		torque = 0.0
	torque -= 45.0 * (1.0 - throttle) * clampf(wheel_rpm / 3000.0, 0.0, 1.5)
	if has_crashed:
		torque = 0.0
	return torque * tuning * _ratio(gear) / WHEEL_RADIUS * signf(gear)


func _idle_rev(throttle: float, delta: float) -> float:
	rpm = lerpf(rpm, lerpf(IDLE_RPM, REDLINE, throttle), 1.0 - exp(-6.0 * delta))
	return 0.0


# ------------------------------------------------------------------- wheels

func _update_wheels(drive: float, brake: float, handbrake: bool, delta: float) -> void:
	var space := get_world_3d().direct_space_state
	var basis := global_basis
	var up := basis.y
	var com := global_transform * center_of_mass
	var was_airborne := airborne_time
	var landing_speed := 0.0
	var steering_torque := 0.0
	var load_difference := 0.0
	var total_load := 0.0
	var front_slip := 0.0
	_front_locking = false
	var max_slip := 0.0
	grounded_wheels = 0
	on_grass = false
	for i in 4:
		var front := i < 2
		var local := Vector3(WHEEL_X if i % 2 == 1 else -WHEEL_X, HARDPOINT_Y, FRONT_Z if front else REAR_Z)
		var hardpoint := global_transform * local
		var query := PhysicsRayQueryParameters3D.create(hardpoint + up * RAY_MARGIN,
				hardpoint - up * (SUSPENSION_LENGTH + WHEEL_RADIUS), 1, [get_rid()])
		var hit := space.intersect_ray(query)
		if hit.is_empty() or hit.normal.dot(up) < 0.3:
			compression[i] = move_toward(compression[i], 0.0, delta * 3.0)
			continue
		grounded_wheels += 1
		var point: Vector3 = hit.position
		var normal: Vector3 = hit.normal
		var grass: bool = hit.collider.get_meta(&"surface", &"") == &"grass"
		on_grass = on_grass or grass
		var velocity := linear_velocity + angular_velocity.cross(point - com)
		landing_speed = maxf(landing_speed, -velocity.dot(normal))

		# Suspension.
		var travel := SUSPENSION_LENGTH + WHEEL_RADIUS + RAY_MARGIN - (hardpoint + up * RAY_MARGIN).distance_to(point)
		travel = maxf(travel, 0.0)
		var load := SPRING * travel - DAMPER * velocity.dot(normal)
		if travel > BUMP_START:
			load += BUMP_SPRING * (travel - BUMP_START)
		load = clampf(load, 0.0, 70000.0)
		compression[i] = travel

		# Anti-roll bar: shift load towards the more compressed side.
		var other := compression[i + 1 if i % 2 == 0 else i - 1]
		if other > 0.0:
			load = maxf(load + (travel - other) * 14000.0, 0.0)
		apply_force(normal * load, point - global_position)
		total_load += load

		# Tyre axes in the contact plane.
		var heading := -basis.z
		if front:
			heading = heading.rotated(up, -steer_angle)
		var side := heading.cross(normal).normalized()
		var forward := normal.cross(side)
		var v_long := velocity.dot(forward)
		var v_side := velocity.dot(side)
		var grip := (FRONT_GRIP if front else REAR_GRIP) * tuning
		if grass:
			grip *= GRASS_GRIP
		if handbrake and not front:
			grip *= 0.55
		var limit := grip * minf(load, MAX_LOAD)

		# Sideways force, never more than needed to stop the slide this tick.
		var slip_angle := atan2(v_side, absf(v_long) + 0.8)
		var lateral := -limit * sin(TYRE_SHAPE * atan(TYRE_STIFFNESS * slip_angle))
		var share := mass * 0.25 / delta * 0.6
		lateral = clampf(lateral, -absf(v_side) * share, absf(v_side) * share)

		# Drive goes to the rear, braking is biased to the front.
		var longitudinal := 0.0 if front else drive * 0.5
		var stopping := BRAKE_FORCE * brake * (0.31 if front else 0.19)
		if handbrake and not front:
			stopping = BRAKE_FORCE * 0.5
		if grass:
			stopping += load * 0.09
		longitudinal -= clampf(v_long * share, -stopping, stopping)
		longitudinal = clampf(longitudinal, -limit * 0.92, limit * 0.92)
		if _key_help:
			# Turning comes first: the pedals get what is left of the grip.
			var spare := maxf(sqrt(maxf(limit * limit - lateral * lateral, 0.0)) * 0.92, limit * KEY_PEDAL_SHARE)
			longitudinal = clampf(longitudinal, -spare, spare)

		var total := sqrt(longitudinal * longitudinal + lateral * lateral)
		if total > limit and total > 0.0:
			longitudinal *= limit / total
			lateral *= limit / total
		if absf(v_long) > 3.0:
			max_slip = maxf(max_slip, (absf(slip_angle) - 0.1) * 5.0)
			if handbrake and not front:
				max_slip = 1.0
		# Applied slightly above the ground to tame body roll.
		apply_force(forward * longitudinal + side * lateral, point + up * 0.2 - global_position)

		if front:
			var right := 1.0 if i % 2 == 1 else -1.0
			var trail := CASTER_TRAIL + PNEUMATIC_TRAIL * maxf(1.0 - absf(slip_angle) / TRAIL_GONE, 0.0)
			steering_torque -= lateral * trail + longitudinal * right * SCRUB_RADIUS
			load_difference += load * right
			if absf(v_long) > 3.0:
				front_slip = maxf(front_slip, absf(slip_angle))
				_front_locking = _front_locking or stopping > limit * 0.92

	slip = lerpf(slip, clampf(max_slip, 0.0, 1.0), 0.2)
	_steering_torque = steering_torque
	_load_difference = load_difference
	if grounded_wheels == 4: # Neither the hops nor the crests.
		_load = lerpf(_load, maxf(total_load / mass, 9.8 * 0.7), 1.0 - exp(-delta / 0.4))
	_front_scrub = smoothstep(0.16, 0.35, front_slip)
	if grounded_wheels == 0:
		airborne_time += delta
	else:
		if was_airborne > 0.2:
			_jolt = clampf(landing_speed / 8.0, 0.0, 1.0)
			if landing_speed > LANDING_LIMIT:
				_crash("HARD LANDING")
		airborne_time = 0.0
	_check_rollover(delta)


# ------------------------------------------------------------------ crashes

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	for i in state.get_contact_count():
		var collider := state.get_contact_collider_object(i)
		var normal := state.get_contact_local_normal(i)
		var arm := state.get_contact_collider_position(i) - state.transform.origin
		var velocity := _previous_velocity + _previous_angular.cross(arm)
		if collider is TrafficVehicle:
			var closing: float = (_previous_velocity - collider.velocity).length()
			if closing > TRAFFIC_IMPACT_LIMIT:
				collider.knock(_previous_velocity)
				_crash("TRAFFIC COLLISION")
			continue
		if collider is Car:
			var bump: float = absf((tick_velocity - collider.tick_velocity).dot(normal))
			_jolt = maxf(_jolt, clampf(bump / CAR_IMPACT_LIMIT, 0.0, 1.0))
			if bump > CAR_IMPACT_LIMIT:
				_crash("COLLISION")
			continue
		var impact := absf(velocity.dot(normal))
		if impact > COW_IMPACT_LIMIT and collider != null and collider.has_meta(&"cow"):
			cow_hit.emit()
		# Scraping the underbody on a bump or in the loop is not a crash.
		var limit := IMPACT_LIMIT if absf(normal.dot(state.transform.basis.y)) < 0.7 else LANDING_LIMIT + 3.0
		if impact > limit:
			_crash("CRASH")
	_previous_velocity = state.linear_velocity
	_previous_angular = state.angular_velocity


func _check_rollover(delta: float) -> void:
	if grounded_wheels == 0 and linear_velocity.length() < 12.0 and get_contact_count() > 0:
		_upside_down_time += delta
		if _upside_down_time > 0.7:
			_crash("ROLLOVER")
	else:
		_upside_down_time = 0.0


func _crash(reason: String) -> void:
	if has_crashed or not crash_enabled:
		return
	has_crashed = true
	_jolt = 1.0
	crashed.emit(reason)


# ----------------------------------------------------------- force feedback

## Builds the steering torque the way a rack would feel it, from the forces on the
## front tyres. Vibrations and damping are only described here: the wheel
## extension plays them, far faster than the game runs.
func _update_force_feedback(delta: float) -> void:
	_jolt = move_toward(_jolt, 0.0, delta * 2.5)
	_thump = move_toward(_thump, 0.0, delta * 8.0)
	_grind = move_toward(_grind, 0.0, delta * 3.0)
	if gear != _felt_gear:
		_felt_gear = gear
		_thump = 1.0
	# Only sudden changes in load count: body roll in a long turn is not a bump.
	_steady_load = lerpf(_steady_load, _load_difference, 1.0 - exp(-delta / BUMP_MEMORY))
	if not driver_override.is_empty():
		return
	var moving := clampf(absf(speed) / 8.0, 0.0, 1.0)
	var bump := clampf((_load_difference - _steady_load) * BUMP_ARM / FULL_TORQUE, -BUMP_MAX, BUMP_MAX)
	var target := (_steering_torque / FULL_TORQUE + bump) * moving
	# A light centring spring, strong enough to straighten the wheel when parked.
	target -= controls.steer * lerpf(0.14, 0.04, moving) * maxf(grounded_wheels / 4.0, 0.25)
	# Heavy loads are compressed instead of clipped, so that details still come through.
	target /= pow(1.0 + pow(absf(target), 3.0), 1.0 / 3.0)
	# Small forces would be lost in the friction of the wheel's gears.
	target += GEAR_FRICTION * tanh(target / 0.08)
	# Virtual end stop when the wheel is turned beyond the chosen rotation.
	target -= clampf(controls.overturn * 5.0, -0.45, 0.45)
	wheel_force = lerpf(wheel_force, clampf(target, -1.0, 1.0), 0.6)
	_update_vibrations(moving)
	_update_rumble(moving)

	controls.set_force(wheel_force)
	controls.set_damping(lerpf(0.12, 0.06, moving))
	for channel in wheel_vibrations.size():
		controls.set_vibration(channel, wheel_vibrations[channel].x, wheel_vibrations[channel].y)
	if Engine.get_physics_frames() % 2 == 0:
		controls.set_leds(0 if rpm < 4500.0 else clampi(1 + int((rpm - 4500.0) / 520.0), 0, 5))


func _update_vibrations(moving: float) -> void:
	# The surface is felt by distance travelled: the faster, the higher the pitch.
	var surface := Vector2.ZERO
	if grounded_wheels > 0:
		if on_grass:
			surface = Vector2(clampf(absf(speed) / 1.2, 3.0, 24.0), 0.16 * moving)
		else:
			surface = Vector2(clampf(absf(speed) / 1.0, 3.0, 38.0), 0.025 * moving)
	wheel_vibrations[Vibration.SURFACE] = surface

	# Front tyres scrubbing past their limit, or brakes at the edge of locking.
	var tyres := Vector2(30.0, 0.07 * _front_scrub)
	if _front_locking:
		tyres = Vector2(17.0, 0.1)
	wheel_vibrations[Vibration.TYRES] = tyres

	var engine := Vector2.ZERO
	if _grind > 0.0:
		engine = Vector2(34.0, 0.16)
	elif _starter > 0.0:
		engine = Vector2(11.0, 0.09)
	elif not stalled and rpm > REDLINE - 150.0:
		engine = Vector2(40.0, 0.06)
	elif not stalled and rpm > 0.0:
		# Shakes at idle, smooths out as the revs climb.
		engine = Vector2(clampf(rpm / 60.0, 5.0, 45.0), lerpf(0.035, 0.01, clampf((rpm - IDLE_RPM) / 1500.0, 0.0, 1.0)))
	wheel_vibrations[Vibration.ENGINE] = engine

	wheel_vibrations[Vibration.JOLT] = Vector2(13.0, maxf(_jolt * 0.8, _thump * 0.1))


## The two motors of a gamepad have a strength but no pitch: only what matters is kept, and
## nothing on a clean road, as a constant buzz would hide the rest.
func _update_rumble(moving: float) -> void:
	var light := 0.35 * _front_scrub * moving
	var heavy := 0.0
	if grounded_wheels > 0:
		light = maxf(light, 0.5 * slip * moving)
		if on_grass:
			heavy = 0.3 * moving
	if _front_locking:
		light = maxf(light, 0.45)
	if _grind > 0.0:
		light = maxf(light, 0.6)
	elif _starter > 0.0:
		light = maxf(light, 0.3)
	elif not stalled and rpm > REDLINE - 150.0:
		light = maxf(light, 0.2)
	light = maxf(light, _thump * 0.25)
	controls.set_rumble(maxf(light, _jolt * 0.7), maxf(heavy, _jolt))
