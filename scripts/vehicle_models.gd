class_name VehicleModels
extends RefCounted
## Procedural low-poly vehicles. Front is -Z and the origin sits 0.55 m above
## the ground for the sports car, on the ground for traffic.

const GLASS := Color("20242c")
const TYRE := Color("141414")
const RIM := Color("b8b8bc")
## Colours a player can choose, the first one by default. The computer takes the next ones.
const CAR_COLORS := [
	["RED", "d01818"], ["BLUE", "2060d8"], ["YELLOW", "f0d020"], ["GREEN", "20a048"], ["ORANGE", "f07818"],
	["WHITE", "f0f0f0"], ["PURPLE", "8038b0"], ["CYAN", "20b8c8"], ["PINK", "f070b0"], ["BLACK", "2c2c34"],
]


static func car_color(index: int) -> Color:
	return Color(CAR_COLORS[index][1])


## The first `amount` colours nobody has taken.
static func free_colors(taken: Array[int], amount: int) -> Array[int]:
	var out: Array[int] = []
	for i in CAR_COLORS.size():
		if i not in taken and out.size() < amount:
			out.append(i)
	return out


static func sports_car(color: Color) -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = sports_body(color)
	root.add_child(body)
	for z: float in [Car.FRONT_Z, Car.REAR_Z]:
		for x: float in [-Car.WHEEL_X, Car.WHEEL_X]:
			root.add_child(_wheel_node(Vector3(x, -0.23, z), Car.WHEEL_RADIUS, 0.24))
	return root


## Body of the sports car, without its wheels.
static func sports_body(color: Color) -> ArrayMesh:
	var body := MeshBuilder.new()
	_sports_body(body, color)
	return body.build_mesh()


static func _sports_body(m: MeshBuilder, color: Color) -> void:
	var dark := color.darkened(0.35)
	m.box(Vector3(0, -0.14, 0), Vector3(1.76, 0.26, 4.2), dark)
	m.box(Vector3(0, 0.09, -1.25), Vector3(1.76, 0.2, 1.7), color, Vector4(0.08, 0.08, 0.5, 0.0)) # nose
	m.box(Vector3(0, 0.12, 0.85), Vector3(1.76, 0.26, 2.5), color, Vector4(0.06, 0.06, 0.0, 0.12)) # tail
	m.box(Vector3(0, 0.44, 0.35), Vector3(1.5, 0.38, 2.0), GLASS, Vector4(0.2, 0.2, 0.75, 0.55), color) # cabin
	m.box(Vector3(0, 0.33, 1.92), Vector3(1.7, 0.05, 0.3), color) # spoiler
	for x: float in [-0.65, 0.65]:
		m.box(Vector3(x, 0.28, 1.92), Vector3(0.08, 0.12, 0.2), dark)
		m.box(Vector3(x, -0.05, -2.09), Vector3(0.32, 0.1, 0.06), Color("fff3b0"))
		m.box(Vector3(x, 0.1, 2.09), Vector3(0.36, 0.12, 0.06), Color("ff5030"))
	m.box(Vector3(0, -0.13, 2.1), Vector3(0.5, 0.12, 0.04), Color("e8e8e8"))


static func _wheel_node(at: Vector3, radius: float, width: float) -> Node3D:
	var m := MeshBuilder.new()
	_add_wheel(m, Vector3.ZERO, radius, width)
	var node := m.build_instance()
	node.position = at
	node.set_meta(&"wheel", true)
	return node


static func _add_wheel(m: MeshBuilder, at: Vector3, radius: float, width: float) -> void:
	var saved := m.xform
	# Lay a vertical cylinder on its side.
	m.xform = saved * Transform3D(Basis(Vector3.BACK, PI * 0.5), at)
	m.cylinder(Vector3(0, -width * 0.5, 0), radius, radius, width, 10, TYRE)
	m.cylinder(Vector3(0, -width * 0.5 - 0.01, 0), radius * 0.55, radius * 0.55, width + 0.02, 5, RIM)
	m.xform = saved


## Builds a traffic vehicle. Returns {node, size}.
static func traffic(kind: String, color: Color) -> Dictionary:
	var m := MeshBuilder.new()
	var size := Vector3(1.8, 1.4, 4.4)
	match kind:
		"sedan":
			_sedan(m, color)
		"van":
			size = Vector3(2.0, 2.2, 5.0)
			_van(m, color)
		"sports":
			m.xform = Transform3D(Basis.IDENTITY, Vector3(0, 0.55, 0))
			_sports_body(m, color)
			for z: float in [-1.3, 1.25]:
				for x: float in [-0.78, 0.78]:
					_add_wheel(m, Vector3(x, -0.23, z), 0.32, 0.24)
			size = Vector3(1.8, 1.2, 4.2)
		"truck":
			size = Vector3(2.5, 3.5, 9.0)
			_truck(m, color)
		"dumper":
			size = Vector3(2.5, 3.0, 7.0)
			_dumper(m, color)
	return { node = m.build_instance(), size = size }


static func _lights(m: MeshBuilder, x: float, y: float, front: float, back: float) -> void:
	for side: float in [-x, x]:
		m.box(Vector3(side, y, front), Vector3(0.3, 0.16, 0.06), Color("fff3b0"))
		m.box(Vector3(side, y, back), Vector3(0.3, 0.16, 0.06), Color("e02818"))


static func _wheels(m: MeshBuilder, x: float, radius: float, axles: Array[float]) -> void:
	for z in axles:
		for side: float in [-x, x]:
			_add_wheel(m, Vector3(side, radius, z), radius, 0.28)


static func _sedan(m: MeshBuilder, color: Color) -> void:
	m.box(Vector3(0, 0.6, 0), Vector3(1.8, 0.6, 4.4), color, Vector4(0.06, 0.06, 0.1, 0.06))
	m.box(Vector3(0, 1.15, 0.2), Vector3(1.6, 0.5, 2.4), GLASS, Vector4(0.18, 0.18, 0.6, 0.4), color)
	_lights(m, 0.65, 0.65, -2.2, 2.2)
	_wheels(m, 0.8, 0.34, [-1.35, 1.35])


static func _van(m: MeshBuilder, color: Color) -> void:
	m.box(Vector3(0, 0.75, 0), Vector3(2.0, 0.8, 5.0), color)
	m.box(Vector3(0, 1.65, 0.35), Vector3(2.0, 1.0, 4.3), color, Vector4(0.12, 0.12, 0.7, 0.05))
	m.box(Vector3(0, 1.5, 0.15), Vector3(2.03, 0.5, 2.2), GLASS, Vector4(0.08, 0.08, 0.3, 0.0))
	m.box(Vector3(0, 1.45, -1.5), Vector3(1.7, 0.5, 0.75), GLASS, Vector4(0.08, 0.08, 0.35, 0.0))
	_lights(m, 0.75, 0.75, -2.5, 2.5)
	_wheels(m, 0.9, 0.36, [-1.6, 1.6])


## Orange cab pulling a red box, straight from the inspiration screenshot.
static func _truck(m: MeshBuilder, color: Color) -> void:
	var cab := Color("e88a28")
	m.box(Vector3(0, 0.75, 0), Vector3(1.4, 0.3, 8.8), Color("303034"))
	m.box(Vector3(0, 2.3, 1.3), Vector3(2.5, 2.4, 6.2), color, Vector4.ZERO, color.darkened(0.2))
	m.box(Vector3(0, 1.35, -3.75), Vector3(1.9, 1.0, 1.5), cab, Vector4(0.1, 0.1, 0.15, 0.0)) # hood
	m.box(Vector3(0, 1.75, -2.45), Vector3(2.3, 1.8, 1.2), cab)
	m.box(Vector3(0, 2.2, -2.72), Vector3(2.0, 0.65, 0.7), Color("a8b4bc"))
	m.box(Vector3(0, 0.85, -4.5), Vector3(2.2, 0.3, 0.12), RIM)
	_lights(m, 0.8, 1.2, -4.5, 4.42)
	_wheels(m, 1.05, 0.5, [-3.5, 1.9, 3.1])


static func _dumper(m: MeshBuilder, color: Color) -> void:
	m.box(Vector3(0, 0.8, 0), Vector3(1.4, 0.3, 6.8), Color("303034"))
	m.box(Vector3(0, 1.6, -2.55), Vector3(2.3, 1.7, 1.6), color, Vector4(0.1, 0.1, 0.35, 0.0))
	m.box(Vector3(0, 2.0, -2.75), Vector3(2.0, 0.6, 1.3), GLASS, Vector4(0.05, 0.05, 0.12, 0.0))
	# Skip that widens upwards.
	m.box(Vector3(0, 1.95, 1.0), Vector3(2.0, 1.7, 4.4), Color("c02020"), Vector4(-0.25, -0.25, -0.4, -0.2), Color("7a5a30"))
	_lights(m, 0.85, 1.1, -3.4, 3.42)
	_wheels(m, 1.05, 0.5, [-2.4, 1.1, 2.3])
