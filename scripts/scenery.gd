class_name Scenery
extends Node3D
## Decoration around the circuit: house, gas station, signs, trees, cows, hills.

const FONT := preload("res://assets/fonts/LiberationSerif-Regular.ttf")
const WALL := Color("d8d0b8")
const RED := Color("c01810")
const GREY := Color("a0a0a4")
const DARK := Color("26262a")

var track: Track
var _mesh := MeshBuilder.new()
var _body := StaticBody3D.new()
var _rng := RandomNumberGenerator.new()


func _init(on_track: Track) -> void:
	name = "Scenery"
	track = on_track
	_rng.seed = 1989 # Same landscape every time.


func _ready() -> void:
	_body.set_meta(&"surface", &"structure")
	add_child(_body)
	_house(Transform3D(Basis(Vector3.UP, PI), Vector3(-95, 0, 27)))
	_gas_station(Transform3D(Basis.IDENTITY, Vector3(-105, 0, -30)))
	_barn(Transform3D(Basis(Vector3.UP, 0.5), Vector3(190, 0, -230)))
	_street_lamps()
	_gates()
	_signs()
	_trees()
	_cows()
	_hills()
	add_child(_mesh.build_instance())


func _solid(at: Transform3D, center: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.transform = at * Transform3D(Basis.IDENTITY, center)
	_body.add_child(shape)


func _text(at: Transform3D, text: String, height: float, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.font = FONT
	label.font_size = 96
	label.pixel_size = height / 96.0
	label.modulate = color
	label.outline_size = 0
	label.double_sided = false
	label.transform = at
	add_child(label)


## Gable roof with its ridge along X, overhanging a box of `size` at `y`.
func _gable(center: Vector3, size: Vector3, color: Color, wall: Color) -> void:
	var x := size.x * 0.5
	var z := size.z * 0.5
	var base := center.y
	var ridge := base + size.y
	var a := Vector3(center.x - x, base, center.z + z)
	var b := Vector3(center.x + x, base, center.z + z)
	var c := Vector3(center.x + x, base, center.z - z)
	var d := Vector3(center.x - x, base, center.z - z)
	var r0 := Vector3(center.x - x, ridge, center.z)
	var r1 := Vector3(center.x + x, ridge, center.z)
	_mesh.quad(a, b, r1, r0, color)
	_mesh.quad(c, d, r0, r1, color)
	_mesh.tri(b, c, r1, wall)
	_mesh.tri(d, a, r0, wall)
	_mesh.quad(d, c, b, a, wall)


## The front of the house is +Z.
func _house(at: Transform3D) -> void:
	_mesh.xform = at
	_mesh.box(Vector3(0, 2.0, 0), Vector3(13, 4.0, 9), WALL)
	_gable(Vector3(0, 4.0, 0), Vector3(14.4, 3.2, 10.6), RED, WALL)
	_mesh.box(Vector3(3.8, 6.4, -1.8), Vector3(1.1, 2.8, 1.1), Color("8a4030")) # chimney
	_mesh.box(Vector3(0, 1.15, 4.53), Vector3(1.3, 2.3, 0.1), Color("6a3818"))
	for x: float in [-4.2, 4.2]:
		_mesh.box(Vector3(x, 2.1, 4.52), Vector3(2.2, 1.6, 0.08), Color.WHITE)
		_mesh.box(Vector3(x, 2.1, 4.55), Vector3(1.9, 1.3, 0.08), Color("4870a8"))
	_mesh.box(Vector3(0, 0.08, 7.5), Vector3(1.8, 0.1, 6.0), GREY)
	# Garage.
	_mesh.box(Vector3(9.6, 1.5, 0.5), Vector3(6, 3.0, 7), WALL)
	_gable(Vector3(9.6, 3.0, 0.5), Vector3(6.8, 1.8, 8.0), RED, WALL)
	_mesh.box(Vector3(9.6, 1.2, 4.03), Vector3(4, 2.3, 0.1), Color("e8e8e8"))
	for i in 9:
		_mesh.box(Vector3(-16 + i * 1.6, 0.5, 9.5), Vector3(0.14, 1.0, 0.1), Color.WHITE)
	_mesh.box(Vector3(-9.6, 0.65, 9.5), Vector3(13, 0.12, 0.06), Color.WHITE)
	_solid(at, Vector3(0, 3, 0), Vector3(13, 6, 9))
	_solid(at, Vector3(9.6, 2, 0.5), Vector3(6, 4, 7))


## The pumps face +Z, towards the road.
func _gas_station(at: Transform3D) -> void:
	_mesh.xform = at
	_mesh.box(Vector3(0, 0.0, 9), Vector3(44, 0.02, 28), Color("55555c"))
	# Shop with the slanted red fascia of the inspiration screenshot.
	_mesh.box(Vector3(0, 2.0, -2), Vector3(18, 4.0, 8), GREY)
	_mesh.box(Vector3(0, 4.4, -1.6), Vector3(19.5, 0.9, 10), RED, Vector4(0.7, 0.7, 0.7, 0.7), Color("d0d0d0"))
	_mesh.box(Vector3(-4.5, 1.7, 2.03), Vector3(7, 2.4, 0.1), DARK)
	_mesh.box(Vector3(2.6, 1.4, 2.03), Vector3(1.6, 2.8, 0.1), DARK)
	_mesh.box(Vector3(6.3, 1.6, 2.03), Vector3(3.6, 3.0, 0.1), Color("d8d8d8"))
	_solid(at, Vector3(0, 2.5, -2), Vector3(18, 5, 8))
	# Canopy and pumps.
	_mesh.box(Vector3(0, 5.2, 10), Vector3(15, 0.7, 8), RED, Vector4.ZERO, Color.WHITE)
	for x: float in [-5.5, 5.5]:
		_mesh.box(Vector3(x, 2.45, 10), Vector3(0.4, 4.9, 0.4), Color.WHITE)
		_solid(at, Vector3(x, 2.5, 10), Vector3(0.5, 5, 0.5))
	for x: float in [-2.5, 2.5]:
		_mesh.box(Vector3(x, 0.15, 10), Vector3(2.6, 0.3, 1.4), Color("c8c8c8"))
		_mesh.box(Vector3(x, 1.15, 10), Vector3(1.0, 1.8, 0.7), RED)
		_mesh.box(Vector3(x, 1.6, 10), Vector3(0.7, 0.5, 0.74), Color.WHITE)
		_solid(at, Vector3(x, 1.0, 10), Vector3(1.2, 2, 0.9))
	_text(at * Transform3D(Basis.IDENTITY, Vector3(0, 5.2, 14.05)), "GAS", 0.62, Color.WHITE)
	# Tall roadside billboard.
	_mesh.box(Vector3(-17, 3.5, 16), Vector3(0.45, 7, 0.45), GREY)
	_mesh.box(Vector3(-17, 8.4, 16), Vector3(0.3, 2.8, 7.5), Color("f4f4f4"))
	_solid(at, Vector3(-17, 3.5, 16), Vector3(0.6, 7, 0.6))
	for side: float in [-1.0, 1.0]:
		_text(at * Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3(-17 + side * 0.17, 8.4, 16)), "PWNED OIL", 1.15, RED)


func _barn(at: Transform3D) -> void:
	_mesh.xform = at
	_mesh.box(Vector3(0, 3, 0), Vector3(16, 6, 11), Color("9a3020"))
	_gable(Vector3(0, 6, 0), Vector3(17, 4, 12.5), Color("6a6a72"), Color("9a3020"))
	_mesh.box(Vector3(0, 2.2, 5.53), Vector3(4.4, 4.4, 0.1), Color("e8e0d0"))
	_mesh.cylinder(Vector3(-13, 0, 0), 2.6, 2.6, 11, 8, Color("b8b8c0"))
	_mesh.cylinder(Vector3(-13, 11, 0), 2.7, 0.0, 2.2, 8, Color("70707a"))
	_solid(at, Vector3(0, 5, 0), Vector3(16, 10, 11))
	_solid(at, Vector3(-13, 5, 0), Vector3(4.4, 10, 4.4))


func _street_lamps() -> void:
	for s: float in [30.0, 80.0, 130.0, 230.0, 280.0]:
		var frame := track.frame_at(s)
		_mesh.xform = frame.translated_local(Vector3(-8.6, 0, 0))
		_mesh.box(Vector3(0, 3.6, 0), Vector3(0.2, 7.2, 0.2), GREY)
		_mesh.box(Vector3(1.4, 7.2, 0), Vector3(2.8, 0.14, 0.14), GREY)
		_mesh.box(Vector3(3.2, 7.2, 0), Vector3(1.5, 0.16, 0.4), Color("f4f4f0"))
		_solid(_mesh.xform, Vector3(0, 3.6, 0), Vector3(0.3, 7.2, 0.3))


func _gates() -> void:
	_gate(0.0, "START / FINISH", Color("202024"))
	for s in track.checkpoints:
		_gate(s, "CHECKPOINT", Color("1848b0"))


func _gate(s: float, text: String, color: Color) -> void:
	var frame := track.frame_at(s)
	var reach := track.half_widths[track.index_at(s)] + 1.7
	_mesh.xform = frame
	for x: float in [-reach, reach]:
		_mesh.box(Vector3(x, 3.4, 0), Vector3(0.4, 6.8, 0.4), Color("e8e8e8"))
		_solid(frame, Vector3(x, 3.4, 0), Vector3(0.5, 6.8, 0.5))
	_mesh.box(Vector3(0, 6.6, 0), Vector3(reach * 2.0 + 0.4, 1.5, 0.3), color)
	_text(frame.translated_local(Vector3(0, 6.6, 0.17)), text, 1.15, Color("ffd820"))


func _signs() -> void:
	_warning(track.jump_start - 70.0, "JUMP\nSLOW 35", Color("f0b010"), Color.BLACK)
	_warning(track.bank_start - 6.0, "BANKED\nTURN", Color("f0b010"), Color.BLACK)
	_warning(track.loop_start - 105.0, "LOOP\n70 MPH +", RED, Color.WHITE)
	_warning(track.loop_start - 70.0, "TRAFFIC\nKEEP RIGHT", Color("1848b0"), Color.WHITE)
	# Chevrons on the outside of the tight, unbanked corners.
	for s in range(0, int(track.length), 14):
		if s > track.bank_start and s < track.bank_end or s > track.loop_start - 40.0 and s < track.loop_end + 40.0:
			continue
		var bend := track.curvature_at(s)
		if absf(bend) < 0.012 or track.positions[track.index_at(s)].y > 0.2:
			continue
		var frame := track.frame_at(s)
		_mesh.xform = frame.translated_local(Vector3(-signf(bend) * 9.0, 0, 0)).rotated_local(Vector3.UP, signf(bend) * 0.5)
		_mesh.box(Vector3(0, 0.5, 0), Vector3(0.12, 1.0, 0.12), GREY)
		_mesh.box(Vector3(0, 1.4, 0), Vector3(1.6, 1.0, 0.1), RED)
		var tip := signf(bend) * 0.45
		for dy: float in [-0.35, 0.35]:
			var points := [Vector3(-tip, 1.4 + dy, 0.06), Vector3(-tip * 0.2, 1.4 + dy, 0.06), Vector3(tip, 1.4, 0.06), Vector3(tip * 0.2, 1.4, 0.06)]
			if (dy > 0.0) == (tip > 0.0):
				points.reverse()
			_mesh.quad(points[0], points[1], points[2], points[3], Color.WHITE)


func _warning(s: float, text: String, color: Color, ink: Color) -> void:
	var frame := track.frame_at(s).translated_local(Vector3(9.0, 0, 0))
	_mesh.xform = frame
	_mesh.box(Vector3(0, 1.2, 0), Vector3(0.16, 2.4, 0.16), GREY)
	_mesh.box(Vector3(0, 3.1, 0), Vector3(3.8, 1.9, 0.1), color)
	_text(frame.translated_local(Vector3(0, 3.1, 0.07)), text, 0.62, ink)


func _trees() -> void:
	_mesh.xform = Transform3D.IDENTITY
	var planted := 0
	while planted < 170:
		var at := Vector3(_rng.randf_range(-600, 420), 0, _rng.randf_range(-540, 440))
		if not _is_free(at, 15.0):
			continue
		planted += 1
		var size := _rng.randf_range(0.8, 1.5)
		var green := Color("1c4a1c").lerp(Color("3c7a28"), _rng.randf())
		_mesh.cylinder(at, 0.3 * size, 0.25 * size, 1.8 * size, 5, Color("5a3a1c"))
		if _rng.randf() < 0.6:
			_mesh.cylinder(at + Vector3(0, 1.4 * size, 0), 2.1 * size, 0.0, 3.6 * size, 6, green)
			_mesh.cylinder(at + Vector3(0, 3.4 * size, 0), 1.5 * size, 0.0, 3.0 * size, 6, green.lightened(0.06))
		else:
			_mesh.cylinder(at + Vector3(0, 1.6 * size, 0), 1.2 * size, 2.0 * size, 1.4 * size, 6, green)
			_mesh.cylinder(at + Vector3(0, 3.0 * size, 0), 2.0 * size, 0.7 * size, 1.7 * size, 6, green.lightened(0.05))
		_solid(Transform3D(Basis.IDENTITY, at), Vector3(0, 1.5, 0), Vector3(0.7, 3.0, 0.7) * size)


func _is_free(at: Vector3, margin: float) -> bool:
	for reserved: Vector3 in [Vector3(-95, 0, 27), Vector3(-105, 0, -25), Vector3(190, 0, -230)]:
		if at.distance_to(reserved) < 34.0:
			return false
	return track.distance_to_road(at) > margin


func _cows() -> void:
	for i in 12:
		var herd := Vector3(60, 0, -110) if i < 7 else Vector3(-330, 0, 180)
		var at := herd + Vector3(_rng.randf_range(-22, 22), 0, _rng.randf_range(-22, 22))
		if not _is_free(at, 9.0):
			continue
		_mesh.xform = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), at)
		_mesh.box(Vector3(0, 1.05, 0), Vector3(0.8, 0.8, 1.8), Color("f0f0ec"))
		_mesh.box(Vector3(0, 1.2, 0.3), Vector3(0.84, 0.52, 0.6), DARK)
		_mesh.box(Vector3(0, 1.4, -1.15), Vector3(0.45, 0.45, 0.7), DARK)
		_mesh.box(Vector3(0, 1.3, -1.5), Vector3(0.36, 0.26, 0.12), Color("e8a0a0"))
		for x: float in [-0.28, 0.28]:
			for z: float in [-0.7, 0.7]:
				_mesh.box(Vector3(x, 0.33, z), Vector3(0.18, 0.66, 0.18), Color("e0e0dc"))


func _hills() -> void:
	_mesh.xform = Transform3D.IDENTITY
	for i in 34:
		var angle := TAU * i / 34.0 + _rng.randf_range(-0.05, 0.05)
		var distance := _rng.randf_range(1250, 1600)
		var at := Vector3(cos(angle) * distance - 80, -2, sin(angle) * distance)
		var color := Color("48704a").lerp(Color("7a86a0"), _rng.randf())
		_mesh.cylinder(at, _rng.randf_range(180, 300), _rng.randf_range(0, 40), _rng.randf_range(50, 170), 7, color)
