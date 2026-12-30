class_name StuntCarTrack
extends Track
## Base of the circuits of Stunt Car Racer, at full scale: a road on top of a wall, without rails,
## with gaps to fly over. Each circuit gives the joints of the original and where its gaps are.
##
## Nothing is adapted but the gravity: see AIR_GRAVITY. The originals have no traffic.

## With 9.8 m/s² the jumps of LITTLE RAMP would take 260 and 220 km/h: more than this car can do. In
## the original they take 158 and 132 mph out of a dial of 240. With this share of gravity in the air
## they take 175 and 150 km/h, and a car starting from the respawn points gets there.
const AIR_GRAVITY := 0.35

## Each joint is x, height of the left edge, height of the right edge, z.
const STRIDE := 4
## Width of the road seen from above, edge to edge.
const WIDTH := 12.8
const SUBDIVISIONS := 4 # Samples per joint: one every 2.1 m.
## Reach of the smoothing, in samples on each side, applied twice.
const REACH := 3
## Length of a piece of the original, which alternates the colours of the walls.
const PIECE := 68.3
const WALLS: Array[Color] = [Color("e4e4e4"), Color("a03434")]
const DROP := Color("141418") ## The steep faces of the gaps, black as in the original.
## Share of the grip the computer uses in the banked turns.
const BANK_GRIP := 0.55
## Length of the ramps of the reverse direction, in samples.
const RAMP_SAMPLES := 12

## Distances along the lap where the car takes off and where the road starts again.
var gaps: Array[Vector2] = []
## Texts beside the road, by distance.
var signs := {}


func _init(backwards := false) -> void:
	super(backwards)
	aerial_center = Vector3(0, 0, 90)
	aerial_distance = 1500.0
	view_distance = 3200.0
	traffic_count = 0
	air_gravity = AIR_GRAVITY
	fall_limit = 4.0


func _joints() -> Array[float]:
	return []


## Joints on both sides of each gap: the edge the car leaves from, the one it lands on.
func _gap_joints() -> Array[Vector2i]:
	return []


## Edges to raise in the reverse direction, as gap number to metres: the car would take off from a flat road
## there, and never reach the other side.
func _reverse_ramps() -> Dictionary:
	return {}


func _own_fields() -> Array[StringName]:
	return [&"gaps", &"signs"]


func _turn_laps() -> void:
	_flip_lap()
	var turned: Array[Vector2] = []
	for gap in gaps:
		turned.push_front(_flip_span(gap))
	gaps = turned
	_set_reverse_landmarks()


func corner_speed(s: float, skill: float) -> float:
	return _banked_speed(s, BANK_GRIP * skill)


# --------------------------------------------------------------- centreline

## The gaps are crossed by a straight line from edge to edge, the way the car flies. The road at
## the bottom of them is only built, see _pit().
func _build_centreline() -> void:
	var joints := _joints()
	var stride := STRIDE
	var total := joints.size() / stride
	var channels: Array[PackedFloat32Array] = [[], [], [], []] # x, left height, right height, z.
	for i in total:
		for k in SUBDIVISIONS:
			for channel in stride:
				var a := _crossing(joints, i, channel)
				var b := _crossing(joints, (i + 1) % total, channel)
				channels[channel].append(lerpf(a, b, float(k) / SUBDIVISIONS))
	var lips := PackedInt32Array()
	var landings := PackedInt32Array()
	for gap in _gap_joints():
		lips.append(gap.x * SUBDIVISIONS)
		landings.append(gap.y * SUBDIVISIONS)
	for channel in stride:
		channels[channel] = _smooth(channels[channel], REACH, lips + landings if channel in [1, 2] else PackedInt32Array())
	if reversed:
		var raised := _reverse_ramps()
		for gap: int in raised:
			for k in RAMP_SAMPLES:
				var share := 1.0 - float(k) / RAMP_SAMPLES
				for channel: int in [1, 2]:
					channels[channel][landings[gap] + k] += raised[gap] * share * share

	count = channels[0].size()
	var points := PackedVector3Array()
	for i in count:
		points.append(Vector3(channels[0][i], (channels[1][i] + channels[2][i]) * 0.5, channels[3][i]))
	for i in count:
		# The slope breaks at the edges of the gaps: keep the one of the road.
		var before := i if i in landings else posmod(i - 1, count)
		var after := i if i in lips else (i + 1) % count
		var tangent := (points[after] - points[before]).normalized()
		# The width is the one seen from above, so the banked road is wider.
		var across := tangent.cross(Vector3.UP).normalized() * WIDTH
		across.y = channels[2][i] - channels[1][i]
		var up := across.cross(tangent).normalized()
		_add_frame(points[i], tangent, up, across.length() * 0.5 - SHOULDER)
	for i in count:
		distances.append(length)
		length += positions[i].distance_to(positions[(i + 1) % count])
	for gap in _gap_joints():
		gaps.append(Vector2(_at_joint(gap.x), _at_joint(gap.y)))
	_set_landmarks()


## Height or place of a joint, on the line that crosses the gap if it is inside one.
func _crossing(joints: Array[float], i: int, channel: int) -> float:
	var stride := STRIDE
	for gap in _gap_joints():
		if i > gap.x and i < gap.y:
			return lerpf(joints[gap.x * stride + channel], joints[gap.y * stride + channel], float(i - gap.x) / (gap.y - gap.x))
	return joints[i * stride + channel]


func _at_joint(joint: int) -> float:
	return distances[joint * SUBDIVISIONS]


## Fills the checkpoints, the respawn zones, the paces and the signs. `gaps` is known.
func _set_landmarks() -> void:
	pass


## Nothing drives on rails over the gaps.
func _build_traffic_path() -> void:
	pass


# ----------------------------------------------------------------- geometry

func _mark_structure() -> void:
	flags.resize(count)
	for gap in _gap_joints():
		for i in range(gap.x * SUBDIVISIONS, gap.y * SUBDIVISIONS):
			flags[i] = NO_ROAD


func _build_roads(mesh: MeshBuilder) -> void:
	for i in count:
		wall_color = _wall_at(i)
		_road_segment(mesh, i, (i + 1) % count)
	for gap in _gap_joints():
		_pit(mesh, gap)
	_start_line(mesh, 0.0)


func _wall_at(i: int) -> Color:
	return WALLS[int(distances[i] / PIECE) % 2]


## The road at the bottom of a gap, with the steep faces that lead to it.
func _pit(mesh: MeshBuilder, gap: Vector2i) -> void:
	for joint in range(gap.x, gap.y):
		wall_color = _wall_at(joint * SUBDIVISIONS)
		var a := _pit_edges(joint)
		var b := _pit_edges(joint + 1)
		if joint + 1 == gap.y and reversed: # Up to the edge, which may be raised.
			var i := gap.y * SUBDIVISIONS
			var out := rights[i] * (half_widths[i] + SHOULDER)
			b = PackedVector3Array([positions[i] - out, positions[i] + out])
		_skirt(mesh, a[0], b[0], false)
		_skirt(mesh, a[1], b[1], true)
		if absf(a[0].y - b[0].y) > 5.0:
			_solid_quad(mesh, a[0], a[1], b[1], b[0], DROP)
		else:
			_road_quad(mesh, a[0], a[1], b[1], b[0], ASPHALT_B)


## Left and right edges of the road at a joint, at the heights of the original.
func _pit_edges(joint: int) -> PackedVector3Array:
	var i := joint * SUBDIVISIONS
	var out := rights[i] * (half_widths[i] + SHOULDER)
	var edges := PackedVector3Array([positions[i] - out, positions[i] + out])
	edges[0].y = _joints()[joint * STRIDE + 1]
	edges[1].y = _joints()[joint * STRIDE + 2]
	return edges
