class_name LittleRampTrack
extends Track
## The first circuit of Stunt Car Racer, at full scale, from the joints of LittleRampData: a road
## on top of a wall, 11 m high, without rails. In lap order: long straight, banked turn, the ramp
## and its 140 m gap, banked turn, a step to jump up to, the hill, and a banked turn going down.
##
## Nothing is adapted but the gravity: see AIR_GRAVITY. The original has no traffic.

## With 9.8 m/s² the step would take 260 km/h and the ramp 220: more than this car can do. In the
## original they take 158 and 132 mph out of a dial of 240. With this share of gravity in the air
## the step takes 175 km/h and the ramp 150, and a car starting from the respawn points gets there.
const AIR_GRAVITY := 0.35

const SUBDIVISIONS := 4 # Samples per joint: one every 2.1 m.
## Reach of the smoothing, in samples on each side, applied twice.
const REACH := 3
## Length of a piece of the original, which alternates the colours of the walls.
const PIECE := 68.3
const WALLS: Array[Color] = [Color("e4e4e4"), Color("a03434")]
const DROP := Color("141418") ## The steep faces of the gaps, black as in the original.

## Share of the grip the computer uses in the banked turns.
const BANK_GRIP := 0.55
const RAMP_PACE := 45.5
const STEP_PACE := 54.0
## What the signs say.
const RAMP_ADVICE := "100 MPH"
const STEP_ADVICE := "110 MPH +"

## Distances along the lap where the car takes off and where the road starts again.
var ramp := Vector2.ZERO
var step := Vector2.ZERO


func _init() -> void:
	super()
	id = Circuits.LITTLE_RAMP
	start_time = 70.0
	aerial_center = Vector3(0, 0, 90)
	aerial_distance = 1500.0
	view_distance = 3200.0
	traffic_count = 0
	air_gravity = AIR_GRAVITY
	fall_limit = 4.0


func corner_speed(s: float, skill: float) -> float:
	var bend := curvature_at(s)
	if absf(bend) < 0.002:
		return INF
	# The road leaning into the turn carries most of the load.
	var lean := clampf(-rights[index_at(s)].y * signf(bend), 0.0, 0.7)
	lean /= sqrt(1.0 - lean * lean)
	var grip := BANK_GRIP * skill
	return sqrt(9.8 * (grip + lean) / (1.0 - grip * lean) / absf(bend))


# --------------------------------------------------------------- centreline

## The gaps are crossed by a straight line from edge to edge, the way the car flies. The road at
## the bottom of them is only built, see _pit().
func _build_centreline() -> void:
	var joints := LittleRampData.JOINTS
	var stride := LittleRampData.STRIDE
	var total := joints.size() / stride
	var channels: Array[PackedFloat32Array] = [[], [], [], []] # x, left height, right height, z.
	for i in total:
		for k in SUBDIVISIONS:
			for channel in stride:
				var a := _crossing(joints, i, channel)
				var b := _crossing(joints, (i + 1) % total, channel)
				channels[channel].append(lerpf(a, b, float(k) / SUBDIVISIONS))
	var edges := PackedInt32Array()
	for gap: Vector2i in [LittleRampData.RAMP, LittleRampData.STEP]:
		edges.append_array([gap.x * SUBDIVISIONS, gap.y * SUBDIVISIONS])
	for channel in stride:
		channels[channel] = _smooth(channels[channel], REACH, edges if channel in [1, 2] else PackedInt32Array())

	count = channels[0].size()
	var points := PackedVector3Array()
	for i in count:
		points.append(Vector3(channels[0][i], (channels[1][i] + channels[2][i]) * 0.5, channels[3][i]))
	for i in count:
		# The slope breaks at the edges of the gaps: keep the one of the road.
		var before := i if i == edges[1] or i == edges[3] else posmod(i - 1, count)
		var after := i if i == edges[0] or i == edges[2] else (i + 1) % count
		var tangent := (points[after] - points[before]).normalized()
		# The width is the one seen from above, so the banked road is wider.
		var across := tangent.cross(Vector3.UP).normalized() * LittleRampData.WIDTH
		across.y = channels[2][i] - channels[1][i]
		var up := across.cross(tangent).normalized()
		_add_frame(points[i], tangent, up, across.length() * 0.5 - SHOULDER)
	for i in count:
		distances.append(length)
		length += positions[i].distance_to(positions[(i + 1) % count])
	_set_landmarks()


## Height or place of a joint, on the line that crosses the gap if it is inside one.
func _crossing(joints: Array[float], i: int, channel: int) -> float:
	var stride := LittleRampData.STRIDE
	for gap: Vector2i in [LittleRampData.RAMP, LittleRampData.STEP]:
		if i > gap.x and i < gap.y:
			return lerpf(joints[gap.x * stride + channel], joints[gap.y * stride + channel], float(i - gap.x) / (gap.y - gap.x))
	return joints[i * stride + channel]


func _at_joint(joint: int) -> float:
	return distances[joint * SUBDIVISIONS]


func _set_landmarks() -> void:
	ramp = Vector2(_at_joint(LittleRampData.RAMP.x), _at_joint(LittleRampData.RAMP.y))
	step = Vector2(_at_joint(LittleRampData.STEP.x), _at_joint(LittleRampData.STEP.y))
	var bank := _at_joint(LittleRampData.FIRST_BANK)
	var landing := _at_joint(LittleRampData.AFTER_RAMP)
	var second_bank := _at_joint(LittleRampData.SECOND_BANK)
	var hill := _at_joint(LittleRampData.HILL)
	var descent := _at_joint(LittleRampData.DESCENT)
	var last := _at_joint(LittleRampData.LAST_STRAIGHT)
	checkpoints = [landing, hill]
	extensions = [26.0, 18.0, 34.0]
	# Before a gap the car goes back far enough to reach the speed it takes.
	respawn_zones = [
		Vector2(bank - 10.0, landing),
		Vector2(second_bank - 20.0, hill),
		Vector2(descent - 10.0, last),
	]
	pace_zones = [
		Vector3(ramp.x - 130.0, ramp.y, RAMP_PACE),
		Vector3(step.x - 300.0, step.y, STEP_PACE),
	]


## Nothing drives on rails over the gaps.
func _build_traffic_path() -> void:
	pass


# ----------------------------------------------------------------- geometry

func _mark_structure() -> void:
	flags.resize(count)
	for gap: Vector2i in [LittleRampData.RAMP, LittleRampData.STEP]:
		for i in range(gap.x * SUBDIVISIONS, gap.y * SUBDIVISIONS):
			flags[i] = NO_ROAD


func _build_roads(mesh: MeshBuilder) -> void:
	for i in count:
		wall_color = _wall_at(i)
		_road_segment(mesh, i, (i + 1) % count)
	_pit(mesh, LittleRampData.RAMP)
	_pit(mesh, LittleRampData.STEP)
	_start_line(mesh, 0.0)


func _wall_at(i: int) -> Color:
	return WALLS[int(distances[i] / PIECE) % 2]


## The road at the bottom of a gap, with the steep faces that lead to it.
func _pit(mesh: MeshBuilder, gap: Vector2i) -> void:
	for joint in range(gap.x, gap.y):
		wall_color = _wall_at(joint * SUBDIVISIONS)
		var a := _pit_edges(joint)
		var b := _pit_edges(joint + 1)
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
	edges[0].y = LittleRampData.JOINTS[joint * LittleRampData.STRIDE + 1]
	edges[1].y = LittleRampData.JOINTS[joint * LittleRampData.STRIDE + 2]
	return edges
