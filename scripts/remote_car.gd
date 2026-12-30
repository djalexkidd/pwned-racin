class_name RemoteCar
extends Car
## Car driven on another machine: another player, or a bot of the host. It has no physics of its own
## but follows the last state received, carried forward to the present: what is shown is where the car
## is now, not where it was when the message left.

## Bytes of one car in a message, see encode().
const STATE_SIZE := 81
## Without news for longer than this, the car stops.
const AGE_LIMIT := 0.3
## Further than this from where it should be, the car is moved at once.
const JUMP := 6.0
## How fast an error is corrected, per second.
const PULL := 10.0
## Seen by the cars driven on this machine, but not by the other remote ones.
const LAYER := 4
const GHOST_TINT := Color(1, 1, 1, 0.35)
const NAME_HEIGHT := 1.5
const NAME_RANGE := 220.0

enum Flag { GHOST = 1, WRECK = 2 }

static var _ghost_material: StandardMaterial3D

var net: Network
var driver_name := ""
## See-through and without collisions, for the time trials.
var transparent := false
## Metres right of the centre of the road, and length of the route followed, for the bots.
var lateral := 0.0
var route_length := 0.0
var distance := 0.0

var _stamp := -INF
var _at := Transform3D.IDENTITY
var _velocity := Vector3.ZERO
var _spin := Vector3.ZERO


func _ready() -> void:
	super()
	collision_layer = 0
	collision_mask = 0
	gravity_scale = 0.0
	angular_damp = 0.0
	crash_enabled = false
	contact_monitor = false
	visual.visible = false # Until the first state.
	if transparent:
		for part: MeshInstance3D in visual.get_children():
			part.material_override = ghost_material()
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if driver_name != "":
		_add_name()


static func ghost_material() -> StandardMaterial3D:
	if _ghost_material == null:
		_ghost_material = MeshBuilder.material().duplicate()
		_ghost_material.albedo_color = GHOST_TINT
		_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return _ghost_material


func _add_name() -> void:
	var label := Label3D.new()
	label.text = driver_name
	label.font = Hud.PIXEL
	label.font_size = 32
	label.outline_size = 10
	label.pixel_size = 0.0007
	label.fixed_size = true
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = NAME_HEIGHT
	label.visibility_range_end = NAME_RANGE
	visual.add_child(label)


# ----------------------------------------------------------------- messages

## State of a car driven on this machine, at the time `stamp` of the shared clock.
static func encode(car: Car, id: int, stamp: float, race_distance: float, from_centre: float, route: float, flags: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(STATE_SIZE)
	var turn := car.global_basis.get_rotation_quaternion()
	var at := car.global_position
	var velocity := car.linear_velocity
	var rotation_speed := car.angular_velocity
	out.encode_s32(0, id)
	out.encode_double(4, stamp)
	var values: Array[float] = [
		at.x, at.y, at.z, turn.x, turn.y, turn.z, turn.w, velocity.x, velocity.y, velocity.z,
		rotation_speed.x, rotation_speed.y, rotation_speed.z, race_distance, from_centre, route,
	]
	for i in values.size():
		out.encode_float(12 + i * 4, values[i])
	out.encode_s8(76, clampi(roundi(car.steer_angle * 200.0), -127, 127))
	out.encode_u8(77, flags)
	out.encode_u8(78, clampi(roundi((car.compression[0] + car.compression[1]) * 400.0), 0, 255))
	out.encode_u8(79, clampi(roundi((car.compression[2] + car.compression[3]) * 400.0), 0, 255))
	out.encode_u8(80, 0)
	return out


static func id_of(data: PackedByteArray, offset: int) -> int:
	return data.decode_s32(offset)


## Takes a state in. Returns false for one that is late or makes no sense.
func take_state(data: PackedByteArray, offset: int) -> bool:
	var stamp := data.decode_double(offset + 4)
	var values: Array[float] = []
	for i in 16:
		values.append(data.decode_float(offset + 12 + i * 4))
		if not is_finite(values[i]):
			return false
	if not is_finite(stamp) or stamp <= _stamp or stamp > net.clock + 1.0:
		return false
	var turn := Quaternion(values[3], values[4], values[5], values[6])
	if turn.length_squared() < 0.5:
		return false
	var first := _stamp == -INF
	_stamp = stamp
	_at = Transform3D(Basis(turn.normalized()), Vector3(values[0], values[1], values[2]))
	_velocity = Vector3(values[7], values[8], values[9]).limit_length(150.0)
	_spin = Vector3(values[10], values[11], values[12]).limit_length(30.0)
	distance = values[13]
	lateral = values[14]
	route_length = values[15]
	steer_angle = data.decode_s8(offset + 76) / 200.0
	var flags := data.decode_u8(offset + 77)
	has_crashed = flags & Flag.WRECK != 0
	var solid := not transparent and flags & Flag.GHOST == 0
	collision_layer = LAYER if solid else 0
	collision_mask = 2 if solid else 0
	for i in 4:
		compression[i] = data.decode_u8(offset + (78 if i < 2 else 79)) / 800.0
	if first:
		_jump_to(predicted(net.clock))
		visual.visible = true
	return true


## Where the car should be at a time of the shared clock.
func predicted(time: float) -> Transform3D:
	var age := clampf(time - _stamp, 0.0, AGE_LIMIT)
	var turned := _spin * age
	var angle := turned.length()
	var out := _at
	var velocity := _velocity
	if angle > 0.0001:
		out.basis = Basis(turned / angle, angle) * _at.basis
		if grounded_like():
			velocity = velocity.rotated(turned / angle, angle * 0.5) # Along the turn.
	out.origin += velocity * age
	return out


## False for a tumbling car, whose path does not turn with it.
func grounded_like() -> bool:
	return _spin.length_squared() < 9.0 and not has_crashed


func _physics_process(delta: float) -> void:
	_previous_transform = _current_transform
	_current_transform = global_transform
	if _stamp == -INF:
		return
	var target := predicted(net.clock)
	var error := target.origin - global_position
	if error.length() > JUMP:
		_jump_to(target)
		return
	var alive := net.clock - _stamp < AGE_LIMIT
	tick_velocity = _velocity if alive else Vector3.ZERO
	speed = tick_velocity.dot(-target.basis.z)
	wheel_spin = fposmod(wheel_spin + speed / WHEEL_RADIUS * delta, TAU)
	# Steered through its speed, never moved, so that the cars it touches are pushed properly.
	linear_velocity = linear_velocity.lerp(tick_velocity + error * PULL, 0.5)
	var turn := (target.basis * global_basis.inverse()).get_rotation_quaternion()
	var axis := turn.get_axis()
	var correction := axis * wrapf(turn.get_angle(), -PI, PI) if axis.is_normalized() else Vector3.ZERO
	angular_velocity = angular_velocity.lerp((_spin if alive else Vector3.ZERO) + correction * PULL, 0.5)


## Its machine decides about its crashes.
func _integrate_forces(_state: PhysicsDirectBodyState3D) -> void:
	pass


func _jump_to(target: Transform3D) -> void:
	global_transform = target
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	linear_velocity = _velocity
	angular_velocity = _spin
	_previous_transform = target
	_current_transform = target
