class_name SuperStuntTrack
extends Track
## The SUPER STUNT TRACK of Race Drivin' at full scale, from the joints of SuperStuntData.
## In lap order: banked turn, up and over a mountain 61 m high, a jump that goes
## through the split loop, steep banked turn, the loop itself (open at the top: the car flies upside down from
## one half to the other), two corkscrews, the launch hill (94 m high, 60° steep), the tunnel through the
## mountain with a wreck in the middle, and a last banked turn.

## Reach of the smoothing, in samples on each side, applied twice.
const PLAN_REACH := 4
const HEIGHT_REACH := 3
const WIDTH_REACH := 3
const BANK_REACH := 5

# The split loop: two arcs of a circle, and the opening between them.
const SPLIT_RADIUS := 18.29
const SPLIT_ANGLE := deg_to_rad(168.25) # Turned by each half.
const SPLIT_GAP := 44.06
const SPLIT_SHIFT := 14.93 # Sideways gap between the entry and the exit.
const SPLIT_STEADINESS := 18.0
## Share of gravity over the opening, which makes the flight reach the other half whatever the speed.
const SPLIT_GRAVITY := Vector2(0.3, 1.9)

## The start of the second half is this much further out than the circle, for the wheels to clear its edge.
const SPLIT_FLARE := 0.7
const SPLIT_FLARE_STEPS := 9
## The car is pressed on the road of the corkscrew and of the launch hill (m/s²), without which the first would
## need the wheel turned hard uphill, and the car would leave the second at any speed that reaches the top.
const ROAD_PULL := 8.0
const CORK_PULL := 10.0
## Above this height over the road, it is really flying.
const PULL_HEIGHT := 2.5
## Share of the gravity cancelled across the road of the corkscrew.
const CORK_HOLD := 0.75

const CORK_RADIUS := 12.19
const CORK_TURNS := 2
const CORK_DEPTH := 0.7
const CORK_STEPS := 264
## Strips across the road of the corkscrew: a twisted quad is a bump in its middle.
const CORK_STRIPS := 8

const TUBE_RADIUS := 11.83
const TUBE_SIDES := 48
const TUBE_ROAD := 6 # Sides painted as road, on each side of the bottom.
const TUBE_START := -179.8 # Positions along z.
const TUBE_END := -496.8
const TUBE_X := 234.7
## The road hollows out over this distance before the tunnel, and flattens after it.
const DISH := 22.0
const DISH_HALF := 7.0
## The wreck in the middle of the tunnel, and how far from the centre to pass it.
const WRECK_Z := -329.0
const WRECK_LANE := 6.8

const START := Vector2(441.96, -594.36)
const CHECKPOINTS: Array[Vector2] = [Vector2(275.84, -208.48), Vector2(-634.9, 684.89), Vector2(118.87, 592.84)]

const BANK_GRIP := 0.6
const LOOP_PACE := 41.0
const CORK_PACE := 38.0
const JUMP_PACE := 38.0
const LAUNCH_PACE := 48.0
const CREST_PACE := 25.0
## In the reverse direction the jump lands lower, and the hill is steeper at its foot.
const REVERSE_JUMP_PACE := 30.5
const REVERSE_LAUNCH_PACE := 36.0

## Outlines of the mountain, x and z: its lower step, where the road runs, and its upper one.
const LOW_TOP: Array[Vector2] = [
	Vector2(512.8, -186.7), Vector2(74.7, -186.7), Vector2(36.6, -232.4), Vector2(28, -268), Vector2(40, -449.6),
	Vector2(82.3, -489.9), Vector2(463.3, -489.9), Vector2(516.8, -434.5), Vector2(535.8, -411.6), Vector2(512.8, -381),
]
const LOW_FOOT: Array[Vector2] = [
	Vector2(531, -179.8), Vector2(64, -179.8), Vector2(20, -224), Vector2(-3, -262), Vector2(12, -462),
	Vector2(74, -496.8), Vector2(470, -496.8), Vector2(542, -456), Vector2(566, -423), Vector2(533, -372),
]
const HIGH_FOOT: Array[Vector2] = [
	Vector2(97.5, -222.5), Vector2(86.1, -226.3), Vector2(74.7, -237), Vector2(74.7, -254.5), Vector2(67.8, -275.1),
	Vector2(49.5, -293.4), Vector2(32.8, -298.7), Vector2(51.8, -411.5), Vector2(89.9, -476.3), Vector2(425.2, -476.3),
	Vector2(427.5, -301), Vector2(444.3, -289.6), Vector2(458, -278.1), Vector2(470.9, -264.4), Vector2(477.8, -246.1),
	Vector2(465.6, -230.1), Vector2(448.1, -221.7),
]
const LOW_HEIGHT := 30.3
const HIGH_HEIGHT := 79.25
const HIGH_INSET := 20.0
const MOUNTAIN := Color("235220")
const MOUNTAIN_TOP := Color("3a6a28")
const PORTAL := Color("8d6f58")
const TUBE_COLORS: Array[Color] = [Color("94500c"), Color("8a6a50")]
const LOOP_EDGES: Array[Color] = [Color("d8c020"), Color("9a7a58")]
const CORK_EDGES: Array[Color] = [Color("e8e8e8"), Color("c01818")]

## Distances where the car leaves the ramp and where the road starts again.
var gap := Vector2.ZERO
## The same for the opening of the loop.
var split := Vector2.ZERO
var corkscrew := Vector2.ZERO
## Foot of the launch hill on both sides, and its top.
var launch := Vector2.ZERO
var launch_top := 0.0
var tube := Vector2.ZERO
var wreck := 0.0
## Texts beside the road, by distance.
var signs := {}


func _init(backwards := false) -> void:
	super(backwards)
	id = Circuits.SUPER_STUNT
	start_time = 60.0
	aerial_center = Vector3(0, 0, 40)
	aerial_distance = 1650.0
	view_distance = 4200.0
	traffic_count = 0
	loop_speed = LOOP_PACE
	loop_advice = "SPLIT LOOP\n70 MPH +"


# ------------------------------------------------------------------ queries

func corner_speed(s: float, skill: float) -> float:
	return _banked_speed(s, BANK_GRIP * skill) if absf(rights[index_at(s)].y) > 0.1 else super(s, skill)


func lane_point(s: float, lateral: float) -> Vector3:
	var frame := frame_at(s)
	var point := frame.origin + frame.basis.x * lateral
	return point + frame.basis.y * _hollow(point.z, lateral) if _is_hollow(s) else point


## Over the opening of the loop the car is held upside down, along the curve it would follow from the first
## half to the second.
func set_flight(car: Car, s: float) -> void:
	super(car, s)
	if s > split.x - 3.0 and s < split.y + 6.0:
		var pace := Vector2(car.linear_velocity.x, car.linear_velocity.z).length()
		var needed := 2.0 * pace * pace * tan(PI - SPLIT_ANGLE) / SPLIT_GAP
		car.air_gravity = clampf(needed / 9.8, SPLIT_GRAVITY.x, SPLIT_GRAVITY.y)
		car.air_steadiness = SPLIT_STEADINESS
		car.flight_up = ups[index_at(s)]
		return
	var twisted := s > corkscrew.x - 5.0 and s < corkscrew.y + 5.0
	if not twisted and (s < launch.x or s > launch.y):
		return
	var frame := frame_at(s)
	var local := frame.affine_inverse() * car.global_position
	if absf(local.y) > PULL_HEIGHT or absf(local.x) > half_widths[index_at(s)] + SHOULDER + 0.5:
		return
	car.air_steadiness = SPLIT_STEADINESS
	car.flight_up = frame.basis.y
	car.road_pull = -frame.basis.y * (CORK_PULL if twisted else ROAD_PULL)
	if twisted:
		car.road_pull += frame.basis.x * 9.8 * frame.basis.x.y * CORK_HOLD


func distance_to_road(pos: Vector3) -> float:
	var at := Vector2(pos.x, pos.z)
	if Geometry2D.is_point_in_polygon(at, PackedVector2Array(LOW_FOOT)):
		return 0.0
	var best := super(pos)
	var side := SuperStuntData.SIDE_LANDING
	var stride := SuperStuntData.STRIDE
	for i in range(0, side.size() - stride, stride):
		var near := Geometry2D.get_closest_point_to_segment(at, Vector2(side[i], side[i + 2]), Vector2(side[i + stride], side[i + stride + 2]))
		best = minf(best, near.distance_to(at))
	return best


func place_frame(s: float, lateral: float) -> Transform3D:
	var frame := frame_at(s)
	if _is_hollow(s):
		# The car is wide: lifted a little more than the middle of its floor.
		frame.origin.y += _hollow(frame.origin.z, absf(lateral) + 0.9)
	return frame


func _is_hollow(s: float) -> bool:
	return s > tube.x - DISH and s < tube.y + DISH


## Height of the round floor in and around the tunnel, `lateral` metres from its centre.
func _hollow(z: float, lateral: float) -> float:
	var reach := clampf(absf(lateral), 0.0, TUBE_RADIUS - 0.1)
	var share := 1.0 - smoothstep(0.0, DISH, maxf(z - TUBE_START, TUBE_END - z))
	return (TUBE_RADIUS - sqrt(TUBE_RADIUS * TUBE_RADIUS - reach * reach)) * share


# --------------------------------------------------------------- centreline

func _build_centreline() -> void:
	var stride := SuperStuntData.STRIDE
	var samples: Array[PackedFloat32Array] = [[], [], [], [], []] # x, height, z, half width, banking.
	var to_jump := SuperStuntData.TO_JUMP
	_sample_joints(samples, to_jump, stride)
	var lip := samples[0].size()
	_sample_joints(samples, to_jump.slice(-stride) + SuperStuntData.TO_LOOP.slice(0, stride), stride)
	var landing := samples[0].size()
	var before_loop := _sample_up_to(samples, SuperStuntData.TO_LOOP)
	var entry := _joint(SuperStuntData.TO_LOOP.slice(-stride))
	var loop := _split_loop(Vector3.RIGHT, Vector3.BACK)
	# The exit is where the generated loop ends, a metre away from the original's.
	var exit: Vector3 = entry + loop.points[-1]
	var to_corkscrew: Array[float] = SuperStuntData.TO_CORKSCREW.duplicate()
	to_corkscrew[0] = exit.x
	to_corkscrew[1] = exit.y
	to_corkscrew[2] = exit.z
	to_corkscrew[-4] = _cork_lift(0.0)
	var before_cork := _sample_up_to(samples, to_corkscrew)
	var to_finish: Array[float] = SuperStuntData.TO_FINISH.duplicate()
	to_finish[1] = _cork_lift(0.0)
	_sample_joints(samples, to_finish + to_jump.slice(0, stride), stride)

	var fixed := PackedInt32Array([before_loop, before_loop + 1, before_cork, before_cork + 1])
	for channel: int in [0, 2]:
		samples[channel] = _smooth(samples[channel], PLAN_REACH, fixed)
	samples[3] = _smooth(samples[3], WIDTH_REACH, fixed)
	samples[4] = _smooth(samples[4], BANK_REACH, fixed)
	fixed.append_array([lip, landing])
	samples[1] = _smooth(samples[1], HEIGHT_REACH, fixed)
	var cork := _corkscrews(_point(samples, before_cork), _point(samples, before_cork + 1))

	var size := samples[0].size()
	var first_of := PackedInt32Array() # Frame of each sample.
	for i in size:
		var from := i if i == before_loop + 1 or i == before_cork + 1 or i == landing else posmod(i - 1, size)
		var to := i if i == before_loop or i == before_cork or i == lip else (i + 1) % size
		var tangent := (_point(samples, to) - _point(samples, from)).normalized()
		if i == before_loop or i == before_loop + 1:
			tangent = loop.tangents[0]
		elif i == before_cork or i == before_cork + 1:
			tangent = cork.tangents[0]
		var right := tangent.cross(Vector3.UP).normalized().rotated(tangent, -asin(samples[4][i]))
		first_of.append(positions.size())
		_add_frame(_point(samples, i), tangent, right.cross(tangent), samples[3][i])
		if i == before_loop or i == before_cork:
			var stunt := loop if i == before_loop else cork
			for k in range(1, stunt.points.size() - 1):
				_add_frame(positions[first_of[i]] + stunt.points[k], stunt.tangents[k], stunt.ups[k], samples[3][i])
	count = positions.size()
	for i in count:
		distances.append(length)
		length += positions[i].distance_to(positions[(i + 1) % count])
	gap = Vector2(distances[first_of[lip]], distances[first_of[landing]])
	loop_start = distances[first_of[before_loop]]
	loop_end = distances[first_of[before_loop + 1]]
	split = Vector2(distances[first_of[before_loop] + loop.split.x], distances[first_of[before_loop] + loop.split.y])
	corkscrew = Vector2(distances[first_of[before_cork]], distances[first_of[before_cork + 1]])
	_set_landmarks()


func _joint(values: Array[float]) -> Vector3:
	return Vector3(values[0], values[1], values[2])


## Centre of the road at a sample. The lower edge of a banked turn stays on the ground.
func _point(samples: Array[PackedFloat32Array], i: int) -> Vector3:
	var banking := absf(samples[4][i])
	var y := (samples[3][i] + SHOULDER) * banking if banking > 0.005 else samples[1][i]
	return Vector3(samples[0][i], y, samples[2][i])


## Samples joints up to the last one included, and returns its number.
func _sample_up_to(samples: Array[PackedFloat32Array], joints: Array[float]) -> int:
	_sample_joints(samples, joints, SuperStuntData.STRIDE)
	for channel in samples.size():
		samples[channel].append(joints[joints.size() - SuperStuntData.STRIDE + channel])
	return samples[0].size() - 1


## Both halves of the loop with the flight between them, wound around a slanted axis as in _loop_profile().
## `split` holds the numbers of the points where the first half ends and the second starts.
func _split_loop(heading: Vector3, side: Vector3) -> Dictionary:
	var arc_steps := 28
	var gap_steps := 22
	var slope := tan(PI - SPLIT_ANGLE)
	var flat := PackedVector3Array() # Forward, height, angle.
	for k in arc_steps + 1:
		var phi := SPLIT_ANGLE * k / arc_steps
		flat.append(Vector3(SPLIT_RADIUS * sin(phi), SPLIT_RADIUS * (1.0 - cos(phi)), phi))
	var edge := flat[-1]
	for k in range(1, gap_steps):
		var t := float(k) / gap_steps
		flat.append(Vector3(edge.x - SPLIT_GAP * t, edge.y + SPLIT_GAP * slope * t * (1.0 - t), PI - atan(slope * (1.0 - 2.0 * t))))
	for k in arc_steps + 1:
		var phi := TAU - SPLIT_ANGLE + SPLIT_ANGLE * k / arc_steps
		flat.append(Vector3(edge.x * 2.0 - SPLIT_GAP + SPLIT_RADIUS * sin(phi), SPLIT_RADIUS * (1.0 - cos(phi)), phi))
	var travelled := PackedFloat32Array([0.0])
	for k in range(1, flat.size()):
		travelled.append(travelled[-1] + Vector2(flat[k].x, flat[k].y).distance_to(Vector2(flat[k - 1].x, flat[k - 1].y)))
	var slant := asin(SPLIT_SHIFT / (travelled[-1] - flat[-1].x))
	var plane := heading * cos(slant) - side * sin(slant)
	var axis := heading * sin(slant) + side * cos(slant)
	var points: Array[Vector3] = []
	var tangent_list: Array[Vector3] = []
	var up_list: Array[Vector3] = []
	for k in flat.size():
		var phi := flat[k].z
		points.append(plane * flat[k].x + Vector3.UP * flat[k].y + axis * tan(slant) * travelled[k])
		tangent_list.append((plane * cos(phi) + Vector3.UP * sin(phi)) * cos(slant) + axis * sin(slant))
		up_list.append(Vector3.UP * cos(phi) - plane * sin(phi))
	# The edge to land on is the other one in the reverse direction.
	for k in SPLIT_FLARE_STEPS:
		var share := 1.0 - float(k) / SPLIT_FLARE_STEPS
		var at := arc_steps - k if reversed else arc_steps + gap_steps + k
		points[at] -= up_list[at] * SPLIT_FLARE * share * share
	return { points = points, tangents = tangent_list, ups = up_list, split = Vector2i(arc_steps, arc_steps + gap_steps) }


## The corkscrew is raised at the bottom of each turn, so that its lower edge stays out of the ground.
func _cork_lift(phi: float) -> float:
	var reach := SuperStuntData.TO_CORKSCREW[-2] + SHOULDER
	var deepest := atan(reach / CORK_RADIUS)
	var tilt := absf(wrapf(phi, -PI, PI))
	return (reach * sin(deepest) - CORK_RADIUS * (1.0 - cos(deepest)) + 0.05) * (1.0 - smoothstep(deepest, deepest * 3.0, tilt))


## The road wound around a level axis, climbing on the right. Driving straight on follows it.
func _corkscrews(from: Vector3, to: Vector3) -> Dictionary:
	var axis := to - from
	var side := axis.cross(Vector3.UP).normalized()
	var points: Array[Vector3] = []
	var tangent_list: Array[Vector3] = []
	var up_list: Array[Vector3] = []
	for k in CORK_STEPS + 1:
		var phi := TAU * CORK_TURNS * k / CORK_STEPS
		points.append(axis * k / CORK_STEPS + (side * sin(phi) + Vector3.UP * (1.0 - cos(phi))) * CORK_RADIUS)
		points[k].y += _cork_lift(phi) - _cork_lift(0.0)
	for k in CORK_STEPS + 1:
		var phi := TAU * CORK_TURNS * k / CORK_STEPS
		var tangent := axis / (TAU * CORK_TURNS) + (side * cos(phi) + Vector3.UP * sin(phi)) * CORK_RADIUS
		if k > 0 and k < CORK_STEPS:
			tangent = points[k + 1] - points[k - 1]
		tangent = tangent.normalized()
		var up := Vector3.UP * cos(phi) - side * sin(phi)
		tangent_list.append(tangent)
		up_list.append((up - tangent * up.dot(tangent)).normalized())
	return { points = points, tangents = tangent_list, ups = up_list }


func _set_landmarks() -> void:
	start_distance = _distance_of(START)
	for at in CHECKPOINTS:
		checkpoints.append(_distance_of(at))
	extensions = [45.0, 35.0, 45.0, 55.0]
	launch = Vector2(_distance_of(Vector2(274.7, 333.1)), _distance_of(Vector2(274.7, 40.5)))
	launch_top = _distance_of(Vector2(274.7, 184.1))
	tube = Vector2(_distance_of(Vector2(TUBE_X, TUBE_START)), _distance_of(Vector2(TUBE_X, TUBE_END)))
	wreck = _distance_of(Vector2(TUBE_X, WRECK_Z))
	respawn_zones = [
		Vector2(gap.x - 260.0, gap.y + 95.0),
		Vector2(loop_start - 230.0, loop_end + 15.0),
		Vector2(corkscrew.x - 190.0, corkscrew.y + 15.0),
		Vector2(launch.x - 330.0, launch.y + 15.0),
		Vector2(tube.x - 40.0, wreck + 25.0),
	]
	pace_zones = [
		Vector3(gap.x - 110.0, gap.y, JUMP_PACE),
		Vector3(loop_start - 95.0, loop_end, LOOP_PACE),
		Vector3(corkscrew.x - 130.0, corkscrew.y, CORK_PACE),
		Vector3(launch.x - 140.0, launch.x + 60.0, LAUNCH_PACE),
		Vector3(launch.x + 60.0, launch.y - 90.0, CREST_PACE),
	]
	lane_zones = [
		Vector3(gap.x - 140.0, gap.y + 60.0, 0.0),
		Vector3(corkscrew.x - 90.0, corkscrew.y + 10.0, 0.0),
		Vector3(launch.x - 60.0, launch.y + 20.0, 0.0),
		Vector3(tube.x + 25.0, wreck + 14.0, WRECK_LANE),
	]
	# The end of these turns comes on a crest and on the way down from the wall: no early acceleration.
	speed_zones = [
		Vector3(_distance_of(Vector2(55.5, -261.7)), _distance_of(Vector2(-10.0, -283.9)), 16.5),
		Vector3(length - 85.0, length - 35.0, 26.0),
	]
	twisted_zones = [Vector2(corkscrew.x - 12.0, corkscrew.y)]
	signs = {
		gap.x - 190.0: "JUMP\n85 MPH", corkscrew.x - 120.0: "CORKSCREW\n45 MPH +",
		launch.x - 90.0: "LAUNCH HILL\n65-105 MPH", tube.x - 70.0: "WRECK IN\nTUNNEL",
	}


func _own_fields() -> Array[StringName]:
	return [&"gap", &"split", &"corkscrew", &"launch", &"launch_top", &"tube", &"wreck", &"signs"]


func _set_reverse_landmarks() -> void:
	for span: StringName in [&"gap", &"split", &"corkscrew", &"launch", &"tube"]:
		set(span, _flip_span(get(span)))
	launch_top = other_way(launch_top)
	wreck = other_way(wreck)
	checkpoints = [launch.y + 60.0, loop_end + 120.0, gap.y + 800.0]
	extensions = [42.0, 52.0, 47.0, 45.0]
	respawn_zones = [
		Vector2(tube.x - 40.0, wreck + 25.0),
		Vector2(launch.x - 330.0, launch.y + 15.0),
		Vector2(corkscrew.x - 190.0, corkscrew.y + 15.0),
		Vector2(loop_start - 230.0, loop_end + 15.0),
		Vector2(gap.x - 260.0, gap.y + 95.0),
	]
	pace_zones = [
		Vector3(launch.x - 140.0, launch.x + 60.0, REVERSE_LAUNCH_PACE),
		Vector3(launch.x + 60.0, launch.y - 90.0, CREST_PACE),
		Vector3(corkscrew.x - 130.0, corkscrew.y, CORK_PACE),
		Vector3(loop_start - 95.0, loop_end, LOOP_PACE),
		Vector3(gap.x - 110.0, gap.y, REVERSE_JUMP_PACE),
	]
	lane_zones = [
		Vector3(tube.x - 70.0, wreck - 130.0, 2.0), # Its entrance is narrower than the road.
		Vector3(wreck - 130.0, wreck + 14.0, WRECK_LANE),
		Vector3(launch.x - 60.0, launch.y + 20.0, 0.0),
		Vector3(corkscrew.x - 90.0, corkscrew.y + 10.0, 0.0),
		Vector3(gap.x - 140.0, gap.y + 60.0, 0.0),
	]
	# Two tight turns in a row on the edge of the mountain, after a climb.
	var turns := _flip_span(Vector2(_other_way.speed_zones[0].x, _other_way.speed_zones[0].y))
	speed_zones = [
		Vector3(gap.x - 375.0, gap.x - 310.0, 23.0), # A tight banked turn, that throws faster cars over its edge.
		Vector3(turns.x + 20.0, turns.y + 80.0, 14.5),
	]
	signs = {
		tube.x - 70.0: "WRECK IN\nTUNNEL", launch.x - 90.0: "LAUNCH HILL\n65-85 MPH",
		corkscrew.x - 120.0: "CORKSCREW\n45 MPH +", gap.x - 190.0: "JUMP\n70 MPH",
	}


func _build_traffic_path() -> void:
	pass


# ----------------------------------------------------------------- geometry

func _mark_structure() -> void:
	flags.resize(count)
	for i in count:
		var s := distances[i]
		if s >= gap.x - 0.1 and s < gap.y - 0.1 or s >= split.x - 0.1 and s < split.y - 0.1:
			flags[i] = NO_ROAD
		elif _is_hollow(s) and _is_hollow(distances[(i + 1) % count]):
			flags[i] = NO_ROAD
		elif s >= corkscrew.x - 0.1 and s < corkscrew.y - 0.1 or s > launch.x and s < launch.y and positions[i].y > 2.0:
			flags[i] = OPEN
		elif s < gap.x - 200.0 and positions[i].y > 2.0 and absf(rights[i].y) < 0.02:
			flags[i] = RAIL_LEFT | RAIL_RIGHT


func _shoulder_color(i: int) -> Color:
	var s := distances[i]
	if s >= loop_start and s < loop_end:
		return LOOP_EDGES[i / 2 % 2]
	if s >= corkscrew.x and s < corkscrew.y:
		return CORK_EDGES[i / 6 % 2]
	return SHOULDER_COLOR


## The mountain is hollow where the tunnel runs: the embankments on it stop at its surface.
func _ground_under(edge: Vector3) -> float:
	var at := Vector2(edge.x, edge.z)
	return LOW_HEIGHT - 0.5 if edge.y > LOW_HEIGHT and Geometry2D.is_point_in_polygon(at, PackedVector2Array(LOW_TOP)) else GROUND_Y


func _slab_color(_i: int) -> Color:
	return Color("8a6e58")


func _build_roads(mesh: MeshBuilder) -> void:
	for i in count:
		var j := (i + 1) % count
		_road_segment(mesh, i, j)
		_apron(mesh, i, j)
		if _is_hollow(distances[i]) and _is_hollow(distances[j]):
			_hollow_road(mesh, i, j)
	_cap(mesh, positions[index_at(gap.x + 0.1)], rights[index_at(gap.x + 0.1)] * (half_widths[index_at(gap.x)] + SHOULDER))
	_cap(mesh, positions[index_at(gap.y + 0.1)], rights[index_at(gap.y + 0.1)] * (half_widths[index_at(gap.y)] + SHOULDER))
	_side_landing(mesh)
	_pillars(mesh)
	_tube(mesh)
	_start_line(mesh, 0.0)
	_start_line(mesh, start_distance)


func _road_segment(mesh: MeshBuilder, i: int, j: int, sink := Vector2.ZERO, shoulder_sink := Vector2.ZERO) -> void:
	if distances[i] < corkscrew.x - 0.1 or distances[i] > corkscrew.y - 0.1:
		super(mesh, i, j, sink, shoulder_sink)
		return
	var half_i := half_widths[i]
	var half_j := half_widths[j]
	var asphalt := ASPHALT_A if int(distances[i] / 16.0) % 2 == 0 else ASPHALT_B
	for c in CORK_STRIPS:
		var from := c * 2.0 / CORK_STRIPS - 1.0
		var to := (c + 1) * 2.0 / CORK_STRIPS - 1.0
		_twisted_quad(mesh, i, j, Vector2(from * half_i, to * half_i), Vector2(from * half_j, to * half_j), asphalt)
	if fmod(distances[i], 12.0) < 4.0:
		for side: float in [-0.12, 0.0]:
			var lift := 0.02
			var a := positions[i] + ups[i] * lift
			var b := positions[j] + ups[j] * lift
			mesh.quad(a + rights[i] * side, a + rights[i] * (side + 0.12), b + rights[j] * (side + 0.12), b + rights[j] * side, LINE_COLOR)
	var edge := _shoulder_color(i)
	for side: float in [-1.0, 1.0]:
		var inner := Vector2(half_i, half_j) * side
		var outer := Vector2(half_i + SHOULDER, half_j + SHOULDER) * side
		var a := Vector2(minf(inner.x, outer.x), maxf(inner.x, outer.x))
		var b := Vector2(minf(inner.y, outer.y), maxf(inner.y, outer.y))
		_twisted_quad(mesh, i, j, a, b, edge)
		var p := positions[i] + rights[i] * outer.x
		var q := positions[j] + rights[j] * outer.y
		if side < 0.0:
			_solid_quad(mesh, p - ups[i] * CORK_DEPTH, p, q, q - ups[j] * CORK_DEPTH, edge)
		else:
			_solid_quad(mesh, p, p - ups[i] * CORK_DEPTH, q - ups[j] * CORK_DEPTH, q, edge)
	var under_i := positions[i] - ups[i] * CORK_DEPTH
	var under_j := positions[j] - ups[j] * CORK_DEPTH
	var out_i := rights[i] * (half_i + SHOULDER)
	var out_j := rights[j] * (half_j + SHOULDER)
	_solid_quad(mesh, under_i + out_i, under_i - out_i, under_j - out_j, under_j + out_j, CONCRETE_DARK)


## Piece of road between two samples, from one distance to another right of the centre: `a` at i, `b` at j.
func _twisted_quad(mesh: MeshBuilder, i: int, j: int, a: Vector2, b: Vector2, color: Color) -> void:
	_road_quad(mesh, positions[i] + rights[i] * a.x, positions[i] + rights[i] * a.y,
			positions[j] + rights[j] * b.y, positions[j] + rights[j] * b.x, color)


## Upright end of an embankment, seen from both sides.
func _cap(mesh: MeshBuilder, at: Vector3, out: Vector3) -> void:
	var left := at - out
	var right := at + out
	var low_left := Vector3(left.x, GROUND_Y, left.z)
	var low_right := Vector3(right.x, GROUND_Y, right.z)
	_solid_quad(mesh, low_left, low_right, right, left, CONCRETE)
	_solid_quad(mesh, low_right, low_left, left, right, CONCRETE)


## Flat road inside the two steep banked turns, for those who would rather not climb.
func _apron(mesh: MeshBuilder, i: int, j: int) -> void:
	var s := distances[i]
	var stunt := s > loop_start - 1.0 and s < loop_end or s > corkscrew.x - 1.0 and s < corkscrew.y
	if s < gap.y or stunt or minf(rights[i].y, rights[j].y) < 0.05:
		return
	var points := PackedVector3Array()
	for k: int in [i, j]:
		var inward := Vector3(rights[k].x, 0, rights[k].z).normalized()
		var edge := positions[k] + rights[k] * (half_widths[k] + SHOULDER)
		edge.y = -0.01
		points.append(edge - inward * 0.3)
		points.append(edge + inward * 11.0)
	_road_quad(mesh, points[0], points[1], points[3], points[2], ASPHALT_B if int(s / 16.0) % 2 == 0 else ASPHALT_A)


## The second landing, on the right of the first and further.
func _side_landing(mesh: MeshBuilder) -> void:
	var data := SuperStuntData.SIDE_LANDING
	var stride := SuperStuntData.STRIDE
	var points := PackedVector3Array()
	var outs := PackedVector3Array()
	for i in range(stride, data.size(), stride):
		points.append(Vector3(data[i], data[i + 1] - 0.03, data[i + 2]))
	for i in points.size():
		var along := points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]
		outs.append(along.cross(Vector3.UP).normalized() * 6.1)
	_cap(mesh, points[0], outs[0])
	for i in points.size() - 1:
		_road_quad(mesh, points[i] - outs[i], points[i] + outs[i], points[i + 1] + outs[i + 1], points[i + 1] - outs[i + 1], ASPHALT_A)
		_skirt(mesh, points[i] - outs[i], points[i + 1] - outs[i + 1], false)
		_skirt(mesh, points[i] + outs[i], points[i + 1] + outs[i + 1], true)


## Posts under the launch hill and beside the loop.
func _pillars(mesh: MeshBuilder) -> void:
	var s := launch.x + 12.0
	while s < launch.y - 10.0:
		var frame := frame_at(s)
		if frame.origin.y > 6.0:
			for side: float in [-5.0, 5.0]:
				_post(mesh, frame.origin + frame.basis.x * side, 1.0, frame.origin.y - 2.5, CONCRETE)
		s += 13.0
	for i in count:
		if distances[i] > loop_start + 22.0 and distances[i] < split.x and i % 5 == 0:
			# On the left, clear of the road below. Those of the second half would stand beside the entry.
			_post(mesh, positions[i] - ups[i] * 1.2 - rights[i] * (half_widths[i] + 1.6), 0.5, positions[i].y - 1.0, Color("b0b0b4"))


func _post(mesh: MeshBuilder, top: Vector3, width: float, height: float, color: Color) -> void:
	if height <= 0.5:
		return
	var post := MeshBuilder.new()
	post.box(Vector3(top.x, height * 0.5, top.z), Vector3(width, height, width), color)
	mesh.vertices.append_array(post.vertices)
	mesh.normals.append_array(post.normals)
	mesh.colors.append_array(post.colors)
	_structure_faces.append_array(post.vertices)


## Road with a round floor, from flat to the shape of the tunnel. Inside, the sides of the tunnel go on.
func _hollow_road(mesh: MeshBuilder, i: int, j: int) -> void:
	var s := distances[i]
	if s >= tube.x - 0.1 and s < tube.y - 0.1:
		return
	var columns := 10
	var previous := PackedVector3Array()
	for c in columns + 1:
		var lateral := lerpf(-DISH_HALF, DISH_HALF, float(c) / columns)
		var row := PackedVector3Array()
		for k: int in [i, j]:
			row.append(positions[k] + rights[k] * lateral + ups[k] * _hollow(positions[k].z, lateral))
		if c > 0:
			_road_quad(mesh, previous[0], row[0], row[1], previous[1], SHOULDER_COLOR if c == 1 or c == columns else ASPHALT_A)
		if c == 0:
			_skirt(mesh, row[0], row[1], false)
		elif c == columns:
			_skirt(mesh, row[0], row[1], true)
		previous = row


func _tube(mesh: MeshBuilder) -> void:
	var from := index_at(tube.x + 0.1)
	var to := index_at(tube.y + 0.1)
	var rings: Array[int] = []
	for i in range(from, to, 10):
		rings.append(i)
	rings.append(to)
	for r in rings.size() - 1:
		var a := positions[rings[r]]
		var b := positions[rings[r + 1]]
		for k in TUBE_SIDES:
			var edge := _on_ring(k)
			var next := _on_ring(k + 1)
			var road := k < TUBE_ROAD / 2 or k >= TUBE_SIDES - TUBE_ROAD / 2
			var color := TUBE_COLORS[k / 2 % 2].darkened(clampf(edge.y / TUBE_RADIUS * 0.32, 0.0, 0.6))
			if road:
				color = ASPHALT_A if r % 2 == 0 else ASPHALT_B
			_road_quad(mesh, a + edge, a + next, b + next, b + edge, color)
		var up := Vector3.UP * 0.03
		mesh.quad(a + Vector3(-0.12, 0, 0) + up, a + Vector3(0.12, 0, 0) + up, a + Vector3(0.12, 0, -6) + up, a + Vector3(-0.12, 0, -6) + up, LINE_COLOR)
	for way: float in [1.0, -1.0]:
		_portal(mesh, positions[from] if way > 0.0 else positions[to], way)


## Corner of the tunnel's section, counted from the bottom towards the right (driving along -Z).
func _on_ring(k: int) -> Vector3:
	var angle := TAU * k / TUBE_SIDES
	return Vector3(sin(angle), 1.0 - cos(angle), 0) * TUBE_RADIUS


## Square front of the tunnel, facing `way` along Z, standing out of the mountain.
func _portal(mesh: MeshBuilder, at: Vector3, way: float) -> void:
	var half := 15.2
	var height := LOW_HEIGHT
	var center := at + Vector3.UP * TUBE_RADIUS
	for k in TUBE_SIDES:
		var a := at + _on_ring(k)
		var b := at + _on_ring(k + 1)
		var c := _to_frame(center, b, at.x, half, height)
		var d := _to_frame(center, a, at.x, half, height)
		if way > 0.0:
			_solid_quad(mesh, a, d, c, b, PORTAL)
		else:
			_solid_quad(mesh, b, c, d, a, PORTAL)
	var deep := Vector3(0, 0, -way * 9.0)
	for side: float in [-1.0, 1.0]:
		var low := Vector3(at.x + side * half, GROUND_Y, at.z)
		var high := Vector3(at.x + side * half, height, at.z)
		_solid_quad(mesh, low, low + deep, high + deep, high, PORTAL.darkened(0.15))
		_solid_quad(mesh, low + deep, low, high, high + deep, PORTAL.darkened(0.15))
	var left := Vector3(at.x - half, height, at.z)
	var right := Vector3(at.x + half, height, at.z)
	_solid_quad(mesh, left, right, right + deep, left + deep, PORTAL)
	_solid_quad(mesh, right, left, left + deep, right + deep, PORTAL)


## Where the line from the centre of the tunnel through `point` meets the frame of the portal.
func _to_frame(center: Vector3, point: Vector3, middle: float, half: float, height: float) -> Vector3:
	var way := (point - center).normalized()
	var reach := INF
	if absf(way.x) > 0.001:
		reach = minf(reach, half / absf(way.x))
	if absf(way.y) > 0.001:
		reach = minf(reach, (height - center.y if way.y > 0.0 else center.y - GROUND_Y) / absf(way.y))
	return Vector3(middle + way.x * reach, center.y + way.y * reach, center.z)


# ----------------------------------------------------------------- mountain

func _build_ground() -> void:
	super()
	var mesh := MeshBuilder.new()
	var middle := Vector2.ZERO
	for p in HIGH_FOOT:
		middle += p / HIGH_FOOT.size()
	var high_top: Array[Vector2] = []
	for p in HIGH_FOOT:
		high_top.append(p.move_toward(middle, HIGH_INSET))
	_step(mesh, LOW_FOOT, LOW_TOP, GROUND_Y - 0.5, LOW_HEIGHT, true)
	_step(mesh, HIGH_FOOT, high_top, LOW_HEIGHT - 0.2, HIGH_HEIGHT, false)
	add_child(mesh.build_instance())
	_add_collision(mesh.vertices, &"grass")


## One step of the mountain. `tunnel` leaves room for the portals in the sides they stand in.
func _step(mesh: MeshBuilder, foot: Array[Vector2], top: Array[Vector2], low: float, high: float, tunnel: bool) -> void:
	var turning := 0.0
	for i in top.size():
		turning += top[i].cross(top[(i + 1) % top.size()])
	for i in foot.size():
		var j := (i + 1) % foot.size()
		var spans: Array[Vector2] = [Vector2(0, 1)]
		if tunnel and is_equal_approx(foot[i].y, foot[j].y):
			var a := (TUBE_X - 15.2 - foot[i].x) / (foot[j].x - foot[i].x)
			var b := (TUBE_X + 15.2 - foot[i].x) / (foot[j].x - foot[i].x)
			spans = [Vector2(0, minf(a, b)), Vector2(maxf(a, b), 1)]
		for span in spans:
			var corners := PackedVector3Array()
			for t: float in [span.x, span.y]:
				var below := foot[i].lerp(foot[j], t)
				var above := top[i].lerp(top[j], t)
				if tunnel and t > 0.0 and t < 1.0:
					above.x = below.x # Flush with the portal.
				corners.append(Vector3(below.x, low, below.y))
				corners.append(Vector3(above.x, high, above.y))
			var shade := MOUNTAIN.darkened(0.12 * (i % 3))
			if turning < 0.0:
				mesh.quad(corners[0], corners[2], corners[3], corners[1], shade)
			else:
				mesh.quad(corners[2], corners[0], corners[1], corners[3], shade)
	var plan := PackedVector2Array(top)
	var order := Geometry2D.triangulate_polygon(plan)
	for k in range(0, order.size(), 3):
		var a := plan[order[k]]
		var b := plan[order[k + 1]]
		var c := plan[order[k + 2]]
		if (b - a).cross(c - a) > 0.0:
			var swap := b
			b = c
			c = swap
		mesh.tri(Vector3(a.x, high, a.y), Vector3(b.x, high, b.y), Vector3(c.x, high, c.y), MOUNTAIN_TOP)
