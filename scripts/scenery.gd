class_name Scenery
extends Node3D
## Decoration around the circuits: houses, gas station, signs, trees, cows, hills.

const FONT := preload("res://assets/fonts/LiberationSerif-Regular.ttf")
const WALL := Color("d8d0b8")
const RED := Color("c01810")
const GREY := Color("a0a0a4")
const DARK := Color("26262a")
const YELLOW := Color("f0b010")
const BLUE := Color("1848b0")
## Where the cow of a farm stands, in front of the barn door.
const FARM_COW := Vector3(1.5, 0, 10.5)
## The same at the front corner, for the barn of the SUPER STUNT TRACK whose door is 3 m from the road.
const FARM_COW_CORNER := Vector3(11, 0, 4)
const KMH_PER_MPH := 1.609344
## Speeds in km/h on the road signs are multiples of this.
const KMH_STEP := 5.0
const BOARD_TEXT_HEIGHT := 0.62
const BOARD_TEXT_WIDTH := 3.6

# Objects of the Hard Drivin' circuit at their place in the arcade game, as x, z.
const HD_BARNS: Array[Vector2] = [Vector2(859, -93), Vector2(-660, -630), Vector2(-564, 72)]
const HD_HOUSES: Array[Vector2] = [Vector2(812, -89), Vector2(-892, -286), Vector2(-613, 33)]
const HD_STORES: Array[Vector2] = [Vector2(218, 552), Vector2(-803, -395), Vector2(-867, -390)]
const HD_HUT := Vector2(-922, -289)
const HD_COWS: Array[Vector2] = [Vector2(-640, -655), Vector2(-440, -60), Vector2(-200, 180)]
## The barn and the cow standing level with the top of the hill.
const HD_KNOLL := Vector3(434, 12.19, -71)
const HD_TRAIN: Array[Vector2] = [Vector2(-102, -178), Vector2(-163.5, -253.6)]
## Curve signs: x, height, z.
const HD_RIGHT_CURVES: Array[Vector3] = [
	Vector3(379, 12.19, -114.4), Vector3(308.5, 0, 433.6), Vector3(-231.8, 0, -87.6), Vector3(-163.8, 0, -300.9),
	Vector3(851, 0, 195.7), Vector3(768.9, 0, -73.8), Vector3(591.5, 0, -145.2), Vector3(519.2, 6.1, -146.4),
	Vector3(-297, 0, -2.1), Vector3(-347.2, 0, 184),
]
const HD_LEFT_CURVES: Array[Vector3] = [
	Vector3(-789.4, 0, -506.8), Vector3(-566, 0, -627.8), Vector3(-839, 0, -406.8), Vector3(-293.3, 0, -562.9),
	Vector3(-803, 0, -83.3), Vector3(-171.5, 0, 363.4), Vector3(-496.5, 0, 9), Vector3(-591.4, 0, 476.2),
]
## Bend from which a road counts as a curve for its signs, and how far before it they stand.
const CURVE := 0.004
const CURVE_NOTICE := 30.0

# Objects of the AUTOCROSS TRACK: x, z and heading in degrees.
const AX_BALES: Array[Vector3] = [
	Vector3(111.1, -155, 11.9), Vector3(80.2, -50, 15.3), Vector3(73.3, -55, 10.7), Vector3(70.6, 120, 9.1),
	Vector3(61.4, 125, 4), Vector3(59, -55, 2.4), Vector3(-77.8, 0, 129.5), Vector3(-77.9, 0, 125.3), Vector3(-78, 0, 121.5),
]
const AX_BARRIERS: Array[Vector3] = [
	Vector3(77.9, -150, 13.4), Vector3(66, -148, 7), Vector3(-77.6, -90, 137.5), Vector3(54.7, -150, 0),
	Vector3(-78.5, -90, 113.7), Vector3(-4.7, 120, -126.2), Vector3(-19.4, 65, -137.5), Vector3(-12.3, 125, -115.8),
]
## Where to turn in (red), to clip the inside (white) and to accelerate (blue).
const AX_CONES := {
	Color("d82818"): [Vector2(5.3, -143.9), Vector2(-114.1, 105.2)],
	Color("f4f4f4"): [Vector2(100.7, -3), Vector2(-13.3, 105.2), Vector2(-65, 152.5), Vector2(-73.6, -152.4)],
	Color("2858d8"): [Vector2(92.2, -57.6), Vector2(-114.1, -111.3)],
}

# Objects of the SUPER STUNT TRACK.
const SS_COWS: Array[Vector2] = [Vector2(-40, 116.6), Vector2(-8, 127.9), Vector2(-15.6, 120.6)]
const SS_HIGH_COWS: Array[Vector2] = [Vector2(403.6, -301.8), Vector2(398.7, -306.9)]

var track: Track
## The cows in front of the barns: unlike those of the herds, they are solid and moo when hit.
var farm_cows: Array[StaticBody3D] = []
## Unit of the speeds on the road signs: km/h or mph.
var metric := false:
	set(value):
		metric = value
		for label: Label3D in _boards:
			_write_board(label)
var _boards := {} # Label3D of each road sign to its text in mph.
var _mesh := MeshBuilder.new()
var _body := StaticBody3D.new()
var _rng := RandomNumberGenerator.new()
var _reserved: Array[Vector2] = [] # Kept free of trees.
var _woods := Rect2(-600, -540, 1020, 980)
var _tree_count := 170


func _init(on_track: Track) -> void:
	name = "Scenery"
	track = on_track
	_rng.seed = 1989 # Same landscape every time.


func _ready() -> void:
	_body.set_meta(&"surface", &"structure")
	add_child(_body)
	match Circuits.base(track.id):
		Circuits.HARD_DRIVIN:
			_hard_drivin()
		Circuits.LITTLE_RAMP, Circuits.STEPPING_STONES:
			_stunt_car()
		Circuits.AUTOCROSS:
			_autocross()
		Circuits.SUPER_STUNT:
			_super_stunt()
		_:
			_pwned()
	add_child(_mesh.build_instance())


func _pwned() -> void:
	_reserved = [Vector2(-95, 27), Vector2(-105, -25), Vector2(190, -230)]
	_house(Transform3D(Basis(Vector3.UP, PI), Vector3(-95, 0, 27)))
	_gas_station(Transform3D(Basis.IDENTITY, Vector3(-105, 0, -30)))
	_barn(Transform3D(Basis(Vector3.UP, 0.5), Vector3(190, 0, -230)))
	_street_lamps([30.0, 80.0, 130.0, 230.0, 280.0])
	_gate(0.0, "START / FINISH", Color("202024"))
	_signs()
	_trees()
	for i in 12:
		var herd := Vector3(60, 0, -110) if i < 7 else Vector3(-330, 0, 180)
		_cow(herd + Vector3(_rng.randf_range(-22, 22), 0, _rng.randf_range(-22, 22)))
	_hills(1250.0, 1600.0, -80.0)


func _hard_drivin() -> void:
	_woods = Rect2(-1000, -735, 2000, 1480)
	_tree_count = 420
	for at in HD_BARNS:
		_barn(_beside_road(at, 20.0))
	for at in HD_HOUSES:
		_house(_beside_road(at, 22.0))
	for at in HD_STORES:
		_store(_beside_road(at, 19.0))
	_hut(_beside_road(HD_HUT, 14.0))
	_mesh.xform = Transform3D.IDENTITY
	var knoll := Vector3(HD_KNOLL.x, 0, HD_KNOLL.z)
	_mesh.cylinder(knoll, 25.0, 16.0, HD_KNOLL.y, 9, Color("2f6b22").lightened(0.05))
	_solid(Transform3D.IDENTITY, knoll + Vector3(0, 6, 0), Vector3(32, 12, 32))
	_barn(Transform3D(Basis(Vector3.UP, -PI * 0.5), HD_KNOLL + Vector3(4, 0, 4)))
	_reserved.append(Vector2(knoll.x, knoll.z))
	for at in HD_COWS:
		_cow(Vector3(at.x, 0, at.y))
		_cow(Vector3(at.x - 4.0, 0, at.y + 7.0))
	_railway()
	# The speed track flies over the finish line: its sign stands before the bridge.
	_street_lamps([45.0, 95.0, 145.0, 220.0])
	var fork: float = (track as HardDrivinTrack).fork
	if track.reversed:
		_gate(0.0, "FINISH", Color("202024"))
		_gate(track.start_distance + 24.0, "START", Color("202024"))
		# The fork is right after the start line: signs before it are too late, for the first lap.
		_board(fork + 12.0, 1.0, "SPEED TRACK\nKEEP RIGHT", BLUE, Color.WHITE)
		_board(fork + 12.0, -1.0, "STUNT TRACK\nKEEP LEFT", RED, Color.WHITE)
	else:
		_gate(track.length - 24.0, "FINISH", Color("202024"))
		_gate(track.start_distance, "START", Color("202024"))
		_board(fork - 60.0, -1.0, "SPEED TRACK\nSTRAIGHT ON", BLUE, Color.WHITE)
		_board(fork - 60.0, 1.0, "STUNT TRACK\nTURN RIGHT", RED, Color.WHITE)
	for route in track.route_count():
		track.use_route(route)
		_signs()
		_curve_signs()
	track.use_route(0)
	_trees()
	_hills(1500.0, 1900.0, 0.0)


func _autocross() -> void:
	_woods = Rect2(-330, -350, 660, 700)
	_tree_count = 130
	_gate(0.0, "FINISH", Color("202024"))
	_gate(track.start_distance, "START", Color("202024"))
	_gate(track.checkpoints[0], "CHECKPOINT", BLUE)
	_house(_beside_road(Vector2(-126.9, 18.6), 24.0))
	_store(_beside_road(Vector2(-88.5, -59.1), 20.0))
	for at in AX_BALES:
		_bales(_off_road(Vector2(at.x, at.z), 9.5, at.y))
	for at in AX_BARRIERS:
		_barrier(_off_road(Vector2(at.x, at.z), 10.5, at.y))
	for color: Color in AX_CONES:
		for at: Vector2 in AX_CONES[color]:
			_cone(_off_road(at, 8.2, 0.0).origin, color)
	_trees()
	_hills(900.0, 1250.0, 0.0)


func _super_stunt() -> void:
	var t := track as SuperStuntTrack
	_woods = Rect2(-880, -780, 1760, 1640)
	_tree_count = 420
	_gate(0.0, "FINISH", Color("202024"))
	_gate(track.start_distance, "START", Color("202024"))
	_signs()
	for s: float in t.signs:
		_board(s, 1.0, t.signs[s], RED, Color.WHITE)
	_store(_beside_road(Vector2(-762.7, 452.4), 24.0), "SAM'S", Color("5a28c0"))
	_store(_beside_road(Vector2(-712.8, 471.6), 20.0))
	_hut(_beside_road(Vector2(-512, 61), 18.0))
	_house(Transform3D(Basis.IDENTITY, Vector3(9.1, 0, 108.1)))
	_barn(Transform3D(Basis.IDENTITY, Vector3(-30.2, 0, 145)))
	_reserved.append_array([Vector2(9, 108), Vector2(-30, 145)])
	_barn(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(446, SuperStuntTrack.LOW_HEIGHT, -319)), FARM_COW_CORNER)
	for at in SS_COWS:
		_cow(Vector3(at.x, 0, at.y))
	for at in SS_HIGH_COWS:
		_cow(Vector3(at.x, SuperStuntTrack.HIGH_HEIGHT, at.y), true)
	_wreck(Transform3D(Basis.IDENTITY, Vector3(SuperStuntTrack.TUBE_X, 0, SuperStuntTrack.WRECK_Z)))
	_trees()
	_hills(1500.0, 1900.0, 0.0)


## The train and the truck it ran into, in the middle of the tunnel. There is room to pass on both sides.
func _wreck(at: Transform3D) -> void:
	_mesh.xform = at
	_mesh.box(Vector3(0, 0.7, -5), Vector3(2.4, 0.8, 11), DARK)
	_mesh.box(Vector3(0, 2.7, -5.5), Vector3(2.8, 3.2, 10), Color("8a7a68"), Vector4(0.3, 0.3, 0.2, 0.2))
	_mesh.box(Vector3(0, 1.6, 0.5), Vector3(2.2, 1.6, 1.2), Color("5a5048"))
	_mesh.box(Vector3(0, 3.7, -0.35), Vector3(1.8, 0.8, 0.1), DARK)
	_mesh.xform = at * Transform3D(Basis(Vector3.UP, deg_to_rad(70.0)), Vector3(0.6, 0, 3.4))
	_mesh.box(Vector3(0, 0.7, 0.4), Vector3(1.8, 0.4, 5), DARK)
	_mesh.box(Vector3(0, 1.6, 1.2), Vector3(2.0, 1.4, 3), RED)
	_mesh.xform = at * Transform3D(Basis(Vector3.UP, deg_to_rad(50.0)) * Basis(Vector3.RIGHT, -0.35), Vector3(-1.8, 0.5, 3.6))
	_mesh.box(Vector3(0, 1.2, 0), Vector3(1.9, 1.7, 1.7), YELLOW)
	_mesh.box(Vector3(0, 1.5, 0.87), Vector3(1.6, 0.7, 0.05), DARK)
	_solid(at, Vector3(0, 2.2, -5), Vector3(2.8, 4.4, 12))
	_solid(at, Vector3(0, 1.4, 3.4), Vector3(5.6, 2.8, 3.2))


## Frame of an object kept at least `clearance` metres from the centre of the road.
func _off_road(at: Vector2, clearance: float, degrees: float) -> Transform3D:
	var nearest := Vector2.ZERO
	for p in track.positions:
		var flat := Vector2(p.x, p.z)
		if flat.distance_squared_to(at) < nearest.distance_squared_to(at) or nearest == Vector2.ZERO:
			nearest = flat
	var away := (at - nearest).normalized()
	var place := nearest + away * maxf(clearance, at.distance_to(nearest))
	return Transform3D(Basis(Vector3.UP, deg_to_rad(degrees)), Vector3(place.x, 0, place.y))


func _bales(at: Transform3D) -> void:
	_mesh.xform = at
	_mesh.box(Vector3(0, 0.4, 0), Vector3(2.8, 0.8, 1.0), Color("d8b040"))
	_mesh.box(Vector3(0.2, 1.1, 0), Vector3(1.6, 0.7, 0.9), Color("c89c34"))
	_solid(at, Vector3(0, 0.6, 0), Vector3(2.8, 1.2, 1.0))


func _barrier(at: Transform3D) -> void:
	_mesh.xform = at
	for x: float in [-1.5, 1.5]:
		_mesh.box(Vector3(x, 0.55, 0), Vector3(0.12, 1.1, 0.5), GREY)
	for i in 6:
		_mesh.box(Vector3(-1.75 + i * 0.7, 0.85, 0), Vector3(0.7, 0.35, 0.1), Color("30c030") if i % 2 == 0 else Color.WHITE)
	_solid(at, Vector3(0, 0.6, 0), Vector3(4.2, 1.2, 0.4))


func _cone(at: Vector3, color: Color) -> void:
	_mesh.xform = Transform3D(Basis.IDENTITY, at)
	_mesh.box(Vector3(0, 0.05, 0), Vector3(1.0, 0.1, 1.0), DARK)
	_mesh.cylinder(Vector3(0, 0.1, 0), 0.4, 0.05, 1.5, 8, color)


## Fields and hills, as in the original, where nothing stands beside the road.
func _stunt_car() -> void:
	var t := track as StuntCarTrack
	_woods = Rect2(-620, -620, 1240, 1240)
	_tree_count = 260
	_gate(0.0, "START / FINISH", Color("202024"))
	_signs()
	for s: float in t.signs:
		_board(s, 1.0, t.signs[s], RED, Color.WHITE)
	_house(_beside_road(Vector2(60, 455), 34.0))
	_barn(_beside_road(Vector2(-200, 330), 34.0))
	for i in 14:
		var herd := Vector3(-80, 0, 380) if i < 8 else Vector3(330, 0, 100)
		_cow(herd + Vector3(_rng.randf_range(-26, 26), 0, _rng.randf_range(-26, 26)))
	_trees()
	_hills(1150.0, 1500.0, 0.0)


## Frame of a building facing the nearest road, moved away from it if too close.
func _beside_road(at: Vector2, clearance: float) -> Transform3D:
	var from := Vector3(at.x, 0, at.y)
	var away := Vector3.ZERO
	var best := INF
	for route in track.route_count():
		track.use_route(route)
		for p in track.positions:
			var offset := Vector3(from.x - p.x, 0, from.z - p.z)
			if offset.length_squared() < best:
				best = offset.length_squared()
				away = offset
	track.use_route(0)
	away = away.normalized()
	from += away * maxf(clearance - sqrt(best), 0.0)
	_reserved.append(Vector2(from.x, from.z))
	return Transform3D(Basis(Vector3.UP.cross(-away), Vector3.UP, -away), from)


func _solid(at: Transform3D, center: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.transform = at * Transform3D(Basis.IDENTITY, center)
	_body.add_child(shape)


func _text(at: Transform3D, text: String, height: float, color: Color) -> Label3D:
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
	return label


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


func _barn(at: Transform3D, cow_at := FARM_COW) -> void:
	_mesh.xform = at
	_mesh.box(Vector3(0, 3, 0), Vector3(16, 6, 11), Color("9a3020"))
	_gable(Vector3(0, 6, 0), Vector3(17, 4, 12.5), Color("6a6a72"), Color("9a3020"))
	_mesh.box(Vector3(0, 2.2, 5.53), Vector3(4.4, 4.4, 0.1), Color("e8e0d0"))
	_mesh.cylinder(Vector3(-13, 0, 0), 2.6, 2.6, 11, 8, Color("b8b8c0"))
	_mesh.cylinder(Vector3(-13, 11, 0), 2.7, 0.0, 2.2, 8, Color("70707a"))
	_solid(at, Vector3(0, 5, 0), Vector3(16, 10, 11))
	_solid(at, Vector3(-13, 5, 0), Vector3(4.4, 10, 4.4))
	_farm_cow(at * Transform3D(Basis(Vector3.UP, 1.2), cow_at))


## Small shop with a coloured fascia, facing +Z.
func _store(at: Transform3D, sign_text := "STORE", color := RED) -> void:
	_mesh.xform = at
	_mesh.box(Vector3(0, 1.9, 0), Vector3(14, 3.8, 8), WALL)
	_mesh.box(Vector3(0, 4.3, 0.4), Vector3(15, 1.0, 9.4), color, Vector4(0.6, 0.6, 0.6, 0.6), Color("d0d0d0"))
	_mesh.box(Vector3(-3.2, 1.7, 4.03), Vector3(5.5, 2.2, 0.1), Color("4870a8"))
	_mesh.box(Vector3(3.4, 1.4, 4.03), Vector3(1.6, 2.8, 0.1), DARK)
	_text(at * Transform3D(Basis.IDENTITY, Vector3(0, 4.25, 5.14)), sign_text, 0.8, Color.WHITE)
	_solid(at, Vector3(0, 2.4, 0), Vector3(14, 4.8, 8))


func _hut(at: Transform3D) -> void:
	_mesh.xform = at
	_mesh.box(Vector3(0, 1.3, 0), Vector3(5, 2.6, 4), Color("a98b5d"))
	_gable(Vector3(0, 2.6, 0), Vector3(6, 1.7, 5), Color("6a4a28"), Color("a98b5d"))
	_mesh.box(Vector3(0, 1.0, 2.03), Vector3(1.1, 2.0, 0.1), DARK)
	_solid(at, Vector3(0, 2, 0), Vector3(5, 4, 4))


## Rails over the speed track's underpass, and the train parked by the overpass.
func _railway() -> void:
	var along := HardDrivinTrack.RAILWAY_ALONG
	_rails(HardDrivinTrack.RAILWAY, along, 95.0)
	var line := (HD_TRAIN[1] - HD_TRAIN[0]).normalized()
	var frame := _rails((HD_TRAIN[0] + HD_TRAIN[1]) * 0.5, line, 62.0)
	_mesh.xform = frame
	# Locomotive at the front (-Z), then the cars.
	_mesh.box(Vector3(0, 1.0, 49), Vector3(2.8, 0.8, 16), DARK)
	_mesh.box(Vector3(0, 2.6, 50), Vector3(2.4, 2.4, 12), Color("c02020"))
	_mesh.box(Vector3(0, 3.1, 44), Vector3(2.8, 3.4, 4), Color("c02020"), Vector4(0.2, 0.2, 0.2, 0.2), DARK)
	_solid(frame, Vector3(0, 2.4, 49), Vector3(3, 4.8, 16))
	for i in 4:
		var z := 31.0 - i * 18.0
		_mesh.box(Vector3(0, 0.9, z), Vector3(2.6, 0.6, 16), DARK)
		_mesh.box(Vector3(0, 2.7, z), Vector3(3.0, 3.0, 15), Color("d9c98f") if i % 2 == 0 else Color("8a5a38"))
		_solid(frame, Vector3(0, 2.2, z), Vector3(3, 4.4, 16))


## Straight railway of `reach` metres on each side. -Z of the frame goes `along`.
func _rails(center: Vector2, along: Vector2, reach: float) -> Transform3D:
	var forward := Vector3(along.x, 0, along.y)
	var frame := Transform3D(Basis(forward.cross(Vector3.UP), Vector3.UP, -forward), Vector3(center.x, 0, center.y))
	_mesh.xform = frame
	for i in range(int(-reach / 1.5), int(reach / 1.5) + 1):
		_mesh.box(Vector3(0, 0.02, i * 1.5), Vector3(2.6, 0.12, 0.5), Color("5a3a1c"))
	for x: float in [-0.75, 0.75]:
		_mesh.box(Vector3(x, 0.14, 0), Vector3(0.1, 0.14, reach * 2.0), Color("a8a8b0"))
	for i in range(int(-reach / 12.0), int(reach / 12.0) + 1):
		var at := frame * Vector3(0, 0, i * 12.0)
		_reserved.append(Vector2(at.x, at.z))
	return frame


## Distances are those of the normal direction: the lamps stay where they are in the other one.
func _street_lamps(distances: Array[float]) -> void:
	for s in distances:
		var frame := track.frame_at(track.other_way(s) if track.reversed else s)
		if track.reversed:
			frame = frame.rotated_local(Vector3.UP, PI)
		_mesh.xform = frame.translated_local(Vector3(-8.6, 0, 0))
		_mesh.box(Vector3(0, 3.6, 0), Vector3(0.2, 7.2, 0.2), GREY)
		_mesh.box(Vector3(1.4, 7.2, 0), Vector3(2.8, 0.14, 0.14), GREY)
		_mesh.box(Vector3(3.2, 7.2, 0), Vector3(1.5, 0.16, 0.4), Color("f4f4f0"))
		_solid(_mesh.xform, Vector3(0, 3.6, 0), Vector3(0.3, 7.2, 0.3))


func _gate(s: float, text: String, color: Color) -> void:
	var frame := track.frame_at(s)
	var reach := track.half_widths[track.index_at(s)] + 1.7
	_mesh.xform = frame
	for x: float in [-reach, reach]:
		_mesh.box(Vector3(x, 3.4, 0), Vector3(0.4, 6.8, 0.4), Color("e8e8e8"))
		_stand(x, frame.origin.y, 0.4, Color("e8e8e8"))
		_solid(frame, Vector3(x, 3.4, 0), Vector3(0.5, 6.8, 0.5))
	_mesh.box(Vector3(0, 6.6, 0), Vector3(reach * 2.0 + 0.4, 1.5, 0.3), color)
	_text(frame.translated_local(Vector3(0, 6.6, 0.17)), text, 1.15, Color("ffd820"))


func _signs() -> void:
	for s in track.checkpoints:
		_gate(s, "CHECKPOINT", BLUE)
	if track.jump_start >= 0.0:
		_board(track.jump_start - 70.0, 1.0, track.jump_advice, YELLOW, Color.BLACK)
	if track.bank_start >= 0.0:
		_board(track.bank_start - 6.0, 1.0, "BANKED\nTURN", YELLOW, Color.BLACK)
	if track.loop_start >= 0.0:
		_board(track.loop_start - 105.0, 1.0, track.loop_advice, RED, Color.WHITE)
	var arcade := track as HardDrivinTrack
	if arcade != null and arcade.dropoff_start >= 0.0:
		_board(arcade.dropoff_start - 45.0, 1.0, "BLIND CREST\nSLOW 40" if track.reversed else "DROP-OFF\nSLOW 30", YELLOW, Color.BLACK)
		_board(track.bridge_start - 60.0, 1.0, "OPEN BRIDGE\n50 MPH", RED, Color.WHITE)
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


## Yellow signs of the arcade game, on the side of the road nearest to them.
func _curve_signs() -> void:
	for right: bool in [true, false]:
		for at in HD_RIGHT_CURVES if right else HD_LEFT_CURVES:
			var best := INF
			var found := 0
			for i in track.count:
				var d := track.positions[i].distance_squared_to(at)
				if d < best:
					best = d
					found = i
			var reach := track.half_widths[found] + 2.2
			var side := signf((at - track.positions[found]).dot(track.rights[found]))
			# Signs of the shared road are placed once, with the first route.
			if best > 400.0 or track.flags[found] & Track.NO_ROAD:
				continue
			if track.reversed:
				_reverse_curve_sign(track.distances[found])
				continue
			_curve_sign(track.frame_at(track.distances[found]).translated_local(Vector3(side * reach, 0, 0)), right)


func _curve_sign(frame: Transform3D, right: bool) -> void:
	_mesh.xform = frame
	_mesh.box(Vector3(0, 0.9, 0), Vector3(0.12, 1.8, 0.12), GREY)
	_mesh.xform = frame.translated_local(Vector3(0, 2.6, 0)).rotated_local(Vector3.BACK, PI * 0.25)
	_mesh.box(Vector3.ZERO, Vector3(1.5, 1.5, 0.08), YELLOW)
	_mesh.xform = frame.translated_local(Vector3(0, 2.6, 0.05))
	var turn := 1.0 if right else -1.0
	_mesh.box(Vector3(-turn * 0.25, -0.2, 0), Vector3(0.18, 0.8, 0.02), Color.BLACK)
	_mesh.box(Vector3(0, 0.2, 0), Vector3(0.6, 0.18, 0.02), Color.BLACK)
	var tip := [Vector3(turn * 0.6, 0.2, 0.01), Vector3(turn * 0.25, 0.5, 0.01), Vector3(turn * 0.25, -0.1, 0.01)]
	if not right:
		tip.reverse()
	_mesh.tri(tip[0], tip[1], tip[2], Color.BLACK)


## A sign stands before its curve: in the reverse direction, at the other end of it. The curve is the
## first one met going back from where the sign is in the normal direction.
func _reverse_curve_sign(from: float) -> void:
	var s := from
	while absf(track.curvature_at(s)) < CURVE:
		s -= 4.0
		if from - s > 250.0:
			return
	var right := track.curvature_at(s) > 0.0
	while absf(track.curvature_at(s)) >= CURVE and from - s < 900.0:
		s -= 4.0
	s -= CURVE_NOTICE
	var best := Transform3D.IDENTITY
	var clearance := 0.0
	for side: float in [1.0, -1.0]: # Not on another road.
		var frame := track.frame_at(s).translated_local(Vector3(side * (track.half_widths[track.index_at(s)] + 2.2), 0, 0))
		var free := track.distance_to_road(frame.origin)
		if free > clearance + 0.5:
			clearance = free
			best = frame
	_curve_sign(best, right)


## Carries a post beside a raised road down to the ground.
func _stand(x: float, height: float, width: float, color: Color) -> void:
	if height > 0.5:
		_mesh.box(Vector3(x, -height * 0.5, 0), Vector3(width, height, width), color)


## Road sign on the right (side 1) or the left (-1). Speeds are given in mph, see `_in_kmh`.
func _board(s: float, side: float, text: String, color: Color, ink: Color) -> void:
	var frame := track.frame_at(s).translated_local(Vector3(side * (track.half_widths[track.index_at(s)] + 3.5), 0, 0))
	_mesh.xform = frame
	_mesh.box(Vector3(0, 1.2, 0), Vector3(0.16, 2.4, 0.16), GREY)
	_stand(0.0, frame.origin.y, 0.16, GREY)
	_mesh.box(Vector3(0, 3.1, 0), Vector3(3.8, 1.9, 0.1), color)
	var label := _text(frame.translated_local(Vector3(0, 3.1, 0.07)), text, BOARD_TEXT_HEIGHT, ink)
	_boards[label] = text
	_write_board(label)


## Writes a sign in the current unit, smaller if it would not fit on the board.
func _write_board(label: Label3D) -> void:
	label.text = _in_kmh(_boards[label]) if metric else _boards[label]
	var width := FONT.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, label.font_size).x
	label.pixel_size = minf(BOARD_TEXT_HEIGHT / label.font_size, BOARD_TEXT_WIDTH / width)


## Converts the lines "50 MPH", "65-105 MPH", "70 MPH +" and "SLOW 35" of a sign, not the other
## numbers. A minimum speed ("+") is rounded up, so that obeying the sign is always enough.
static func _in_kmh(text: String) -> String:
	var number := RegEx.create_from_string("\\d+")
	var lines := text.split("\n")
	for i in lines.size():
		var line := lines[i]
		if not line.contains("MPH") and not line.begins_with("SLOW "):
			continue
		var found := number.search_all(line)
		found.reverse() # From the end, to keep the positions valid.
		for speed in found:
			var kmh := speed.get_string().to_int() * KMH_PER_MPH
			kmh = ceilf(kmh / KMH_STEP) * KMH_STEP if line.ends_with("+") else snappedf(kmh, KMH_STEP)
			line = line.substr(0, speed.get_start()) + str(int(kmh)) + line.substr(speed.get_end())
		lines[i] = line.replace("MPH", "KM/H")
	return "\n".join(lines)


func _trees() -> void:
	_mesh.xform = Transform3D.IDENTITY
	var planted := 0
	while planted < _tree_count:
		var at := Vector3(_rng.randf_range(_woods.position.x, _woods.end.x), 0, _rng.randf_range(_woods.position.y, _woods.end.y))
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
	for reserved in _reserved:
		if Vector2(at.x, at.z).distance_to(reserved) < 34.0:
			return false
	return track.distance_to_road(at) > margin


func _cow(at: Vector3, anywhere := false) -> void:
	if not anywhere and not _is_free(at, 9.0):
		return
	_cow_model(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), at))


## Has its own body, for `Car` to recognise it.
func _farm_cow(at: Transform3D) -> void:
	_cow_model(at)
	var cow := StaticBody3D.new()
	cow.set_meta(&"surface", &"structure")
	cow.set_meta(&"cow", true)
	cow.transform = at
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.84, 1.6, 2.5)
	shape.shape = box
	shape.position = Vector3(0, 0.8, -0.3)
	cow.add_child(shape)
	add_child(cow)
	farm_cows.append(cow)


## The head is at -Z.
func _cow_model(at: Transform3D) -> void:
	_mesh.xform = at
	_mesh.box(Vector3(0, 1.05, 0), Vector3(0.8, 0.8, 1.8), Color("f0f0ec"))
	_mesh.box(Vector3(0, 1.2, 0.3), Vector3(0.84, 0.52, 0.6), DARK)
	_mesh.box(Vector3(0, 1.4, -1.15), Vector3(0.45, 0.45, 0.7), DARK)
	_mesh.box(Vector3(0, 1.3, -1.5), Vector3(0.36, 0.26, 0.12), Color("e8a0a0"))
	for x: float in [-0.28, 0.28]:
		for z: float in [-0.7, 0.7]:
			_mesh.box(Vector3(x, 0.33, z), Vector3(0.18, 0.66, 0.18), Color("e0e0dc"))


func _hills(from: float, to: float, center_x: float) -> void:
	_mesh.xform = Transform3D.IDENTITY
	for i in 34:
		var angle := TAU * i / 34.0 + _rng.randf_range(-0.05, 0.05)
		var distance := _rng.randf_range(from, to)
		var at := Vector3(cos(angle) * distance + center_x, -2, sin(angle) * distance)
		var color := Color("48704a").lerp(Color("7a86a0"), _rng.randf())
		_mesh.cylinder(at, _rng.randf_range(180, 300), _rng.randf_range(0, 40), _rng.randf_range(50, 170), 7, color)
