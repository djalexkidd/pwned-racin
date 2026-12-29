class_name TrafficVehicle
extends RigidBody3D
## One vehicle of the traffic. Moves on rails until somebody hits it.

var visual: Node3D
var size := Vector3.ONE
var lane := 1.0 # 1 follows the lap, -1 comes the other way.
var travelled := 0.0 # Distance along the traffic path, in lap direction.
var cruise := 15.0
var current_speed := 0.0
var velocity := Vector3.ZERO
var knocked := false
## False makes the vehicle a ghost for good, used by tests.
var solid := true

## The physics engine sweeps a moved body along its path instead of teleporting
## it, so a vehicle stays intangible for a few ticks after being relocated.
const GHOST_TICKS := 4
var _ghost_ticks := 0

var _previous := Transform3D.IDENTITY
var _current := Transform3D.IDENTITY


func setup(kind: String, color: Color) -> void:
	var model := VehicleModels.traffic(kind, color)
	size = model.size
	visual = model.node
	visual.top_level = true
	add_child(visual)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size - Vector3(0, 0.3, 0)
	shape.shape = box
	shape.position.y = size.y * 0.5 + 0.15
	add_child(shape)
	collision_layer = 2
	collision_mask = 1 | 2
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	mass = 1300.0 if size.z < 6.0 else 6000.0


func move_to(at: Transform3D, delta: float, teleport := false) -> void:
	if teleport:
		_ghost_ticks = GHOST_TICKS
	_ghost_ticks = maxi(_ghost_ticks - 1, 0)
	var tangible := solid and _ghost_ticks == 0
	collision_layer = 2 if tangible else 0
	collision_mask = 1 | 2 if tangible else 0
	velocity = Vector3.ZERO if teleport else (at.origin - _current.origin) / delta
	_previous = at if teleport else _current
	_current = at
	global_transform = at


## Hands the vehicle over to the physics engine after a collision.
func knock(impact_velocity: Vector3) -> void:
	if knocked:
		return
	knocked = true
	set_deferred(&"freeze", false)
	var share := 1200.0 / (1200.0 + mass)
	var push := velocity.lerp(impact_velocity, share)
	set_deferred(&"linear_velocity", push + Vector3.UP * push.length() * 0.08)
	set_deferred(&"angular_velocity", Vector3(randf_range(-0.5, 0.5), randf_range(-1.5, 1.5), 0) * share * 2.0)


func track_physics() -> void:
	_previous = _current
	_current = global_transform


func render_transform() -> Transform3D:
	return _previous.interpolate_with(_current, Engine.get_physics_interpolation_fraction())
