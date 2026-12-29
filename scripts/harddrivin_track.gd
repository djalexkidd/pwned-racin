class_name HardDrivinTrack
extends Track
## The circuit of the arcade game, at full scale, from the joints of
## HardDrivinData. See harddrivin_circuit.md.
##
## Two routes share the start, a hill and the finish. They part at the top of the
## hill: SPEED goes straight on, STUNT turns right. Laps are counted at the finish
## line, 194 m before the start line.

enum Route { SPEED, STUNT }

## What changes from one route to the other.
const ROUTE_FIELDS: Array[StringName] = [
	&"positions", &"tangents", &"ups", &"rights", &"half_widths", &"flags", &"distances", &"length", &"count",
	&"jump_start", &"jump_end", &"bank_start", &"bank_end", &"bridge_start", &"bridge_end", &"bridge_center",
	&"loop_start", &"loop_end", &"dropoff_start", &"dropoff_end",
	&"checkpoints", &"extensions", &"respawn_zones", &"speed_zones", &"fork_side",
]

## Reach of the smoothing, in samples on each side, applied twice.
const PLAN_REACH := 7
const HEIGHT_REACH := 3
const WIDTH_REACH := 2

# Ends of the loop's ramps in the arcade game, and direction of the road there.
const LOOP_RAMP_IN := Vector2(104.16, 481.85)
const LOOP_RAMP_OUT := Vector2(61.93, 453.64)
const LOOP_HEADING := deg_to_rad(20.0)
## 38 m high in all, as the original, but tighter at the top than at the bottom.
const HD_LOOP_TOP := 15.0
const HD_LOOP_BOTTOM := 23.0
## The road narrows so that the entry and the exit fit side by side.
const HD_LOOP_SHIFT := 12.9
const HD_LOOP_HALF_WIDTH := 5.3

const START := Vector2(134.86, -154.0)
const FORK := Vector2(328.7, -154.1)
const SPEED_CHECKPOINT := Vector2(-569.4, -618.0)
const STUNT_CHECKPOINT := Vector2(-208.7, 366.0)

## Horizontal distance under which a road passing below needs an opening.
const OPENING := 12.0
const HEADROOM := 3.0
const PARAPET := 0.8
## Separation of the routes from which the closest one is the one being driven.
## Any earlier, going straight on in the right-hand lane looks like turning.
const DECISION := 8.0
const OVERLAP := 16.0 # Separation at which two joining roads are independent.

## Railway bridge over the speed track's underpass, square to the road.
const RAILWAY := Vector2(88.64, 15.1)
const RAILWAY_ALONG := Vector2(0.7617, -0.6480)
const RAILWAY_WIDTH := 7.0

## Test pad and the road leading to it, outside both routes.
const SPUR := Rect2(1.05, -745.0, 12.2, 584.0)
const PADS: Array[Rect2] = [Rect2(-68, -894, 150, 72), Rect2(-68, -815, 149, 70)]

var dropoff_start := ABSENT
var dropoff_end := ABSENT
var route := Route.SPEED

var _routes: Array[Dictionary] = []
var _stunt_gap := Vector2i.ZERO # Samples on each side of the opening in the bridge.
var _sinks: Array[PackedFloat32Array] = []
var _overlaps: Array[PackedFloat32Array] = []
var _road_points := PackedVector2Array()


func _init() -> void:
	super()
	id = Circuits.HARD_DRIVIN
	start_time = 95.0
	aerial_center = Vector3(0, 0, 40)
	aerial_distance = 1700.0
	view_distance = 4200.0
	traffic_count = 20
	jump_speed = 22.0
	jump_advice = "JUMP\n50 MPH"


# ------------------------------------------------------------------- routes

func route_count() -> int:
	return Route.size()


func use_route(index: int) -> void:
	route = index as Route
	var fields := _routes[index]
	for field: StringName in fields:
		set(field, fields[field])


func follow(pos: Vector3, hint: int) -> void:
	if distances[hint] < fork - 20.0 or distances[hint] > fork + 120.0:
		return
	var other := 1 - route
	# Sample numbers match closely around the fork.
	if _gap(_routes[other].positions, positions[hint], hint) < DECISION:
		return
	if _gap(_routes[other].positions, pos, hint) < _gap(positions, pos, hint) - 1.0:
		use_route(other)


func _gap(points: PackedVector3Array, pos: Vector3, hint: int) -> float:
	var best := INF
	for i in range(maxi(hint - 22, 0), hint + 23):
		best = minf(best, points[i].distance_squared_to(pos))
	return sqrt(best)


func distance_to_road(pos: Vector3) -> float:
	var at := Vector2(pos.x, pos.z)
	var best := INF
	for p in _road_points:
		best = minf(best, p.distance_squared_to(at))
	best = sqrt(best)
	for paved: Rect2 in PADS + [SPUR]:
		best = minf(best, at.distance_to(at.clamp(paved.position, paved.end)))
	return best


# --------------------------------------------------------------- centreline

func _build_centreline() -> void:
	for which: Route in [Route.SPEED, Route.STUNT]:
		_build_lap(which)
		_set_landmarks(which)
		_routes.append({})
		_store_route(which)
	use_route(Route.SPEED)


func _store_route(which: int) -> void:
	for field in ROUTE_FIELDS:
		var value: Variant = get(field)
		_routes[which][field] = value.duplicate() if value is Array else value


func _build_lap(which: Route) -> void:
	var finish := HardDrivinData.FINISH
	var samples: Array[PackedFloat32Array] = [[], [], [], [], []] # x, height, z, half width, banking.
	var loop := {}
	var before_loop := -1
	if which == Route.SPEED:
		_sample(samples, finish + HardDrivinData.SPEED + finish)
	else:
		var before := finish + HardDrivinData.STUNT_BEFORE_LOOP
		var lip := (HardDrivinData.BRIDGE_LIP + 1) * HardDrivinData.STRIDE
		var far := lip + HardDrivinData.STRIDE
		var heading := Vector2(-cos(LOOP_HEADING), -sin(LOOP_HEADING))
		var side := Vector2(-heading.y, heading.x) # The exit is on the right.
		loop = _loop_profile(Vector3(heading.x, 0, heading.y), Vector3(side.x, 0, side.y), HD_LOOP_SHIFT, HD_LOOP_TOP, HD_LOOP_BOTTOM)
		var ramps := ((LOOP_RAMP_OUT - LOOP_RAMP_IN).dot(heading) - loop.forward as float) * 0.5
		var entry := LOOP_RAMP_IN + heading * ramps
		var exit: Vector2 = entry + heading * loop.forward + side * HD_LOOP_SHIFT
		_sample(samples, before.slice(0, far))
		_stunt_gap.x = samples[0].size()
		_sample(samples, before.slice(lip, far + HardDrivinData.STRIDE))
		_stunt_gap.y = samples[0].size()
		var narrow: Array[float] = [entry.x, 0.0, entry.y, HD_LOOP_HALF_WIDTH, 0.0]
		_sample(samples, before.slice(far) + narrow)
		before_loop = samples[0].size()
		for channel in samples.size():
			samples[channel].append(narrow[channel])
		narrow[0] = exit.x
		narrow[2] = exit.y
		_sample(samples, narrow + HardDrivinData.STUNT_AFTER_LOOP + finish)

	var fixed := PackedInt32Array()
	if before_loop >= 0:
		fixed = [before_loop, before_loop + 1]
	for channel: int in [0, 2, 4]:
		samples[channel] = _smooth(samples[channel], PLAN_REACH, fixed)
	samples[3] = _smooth(samples[3], WIDTH_REACH, fixed)
	if before_loop >= 0:
		fixed.append_array([_stunt_gap.x, _stunt_gap.y])
	samples[1] = _smooth(samples[1], HEIGHT_REACH, fixed)
	_lift(samples, loop, before_loop)


## Adds a polyline of joints, sampled about every PLAN_STEP, without its last point.
func _sample(samples: Array[PackedFloat32Array], joints: Array[float]) -> void:
	var stride := HardDrivinData.STRIDE
	var total := 0.0
	var ends := PackedFloat32Array([0.0])
	for at in range(stride, joints.size(), stride):
		total += Vector2(joints[at] - joints[at - stride], joints[at + 2] - joints[at + 2 - stride]).length()
		ends.append(total)
	var steps := maxi(roundi(total / PLAN_STEP), 1)
	var joint := 0
	for k in steps:
		var travelled := total * k / steps
		while ends[joint + 1] < travelled:
			joint += 1
		var t := (travelled - ends[joint]) / (ends[joint + 1] - ends[joint])
		for channel in stride:
			samples[channel].append(lerpf(joints[joint * stride + channel], joints[(joint + 1) * stride + channel], t))


## Moving average around the lap, run twice. Samples in `fixed` stay as they are
## and are never averaged across.
func _smooth(values: PackedFloat32Array, reach: int, fixed: PackedInt32Array) -> PackedFloat32Array:
	var size := values.size()
	for run in 2:
		var out := PackedFloat32Array()
		out.resize(size)
		for i in size:
			var width := reach
			for at in fixed:
				width = mini(width, absi(i - at))
			var total := 0.0
			for k in range(i - width, i + width + 1):
				total += values[posmod(k, size)]
			out[i] = total / (width * 2 + 1)
		values = out
	return values


## Turns the smoothed samples into frames, with the loop inserted after `before_loop`.
func _lift(samples: Array[PackedFloat32Array], loop: Dictionary, before_loop: int) -> void:
	positions = PackedVector3Array()
	tangents = PackedVector3Array()
	ups = PackedVector3Array()
	rights = PackedVector3Array()
	half_widths = PackedFloat32Array()
	distances = PackedFloat32Array()
	var size := samples[0].size()
	var points := PackedVector3Array()
	for i in size:
		var banking := samples[4][i]
		var y := samples[1][i]
		if banking > 0.005:
			y = (samples[3][i] + SHOULDER) * banking # The inner edge stays on the ground.
		points.append(Vector3(samples[0][i], y, samples[2][i]))
	for i in size:
		var from := i if i == before_loop + 1 and before_loop >= 0 else posmod(i - 1, size)
		var to := i if i == before_loop else (i + 1) % size
		var tangent := (points[to] - points[from]).normalized()
		if i == before_loop:
			tangent = loop.tangents[0]
		elif before_loop >= 0 and i == before_loop + 1:
			tangent = loop.tangents[0] # It comes out the way it went in.
		var right := tangent.cross(Vector3.UP).normalized().rotated(tangent, -asin(samples[4][i]))
		_add_frame(points[i], tangent, right.cross(tangent), samples[3][i])
		if i == before_loop:
			for k in range(1, loop.points.size() - 1):
				_add_frame(points[i] + loop.points[k], loop.tangents[k], loop.ups[k], HD_LOOP_HALF_WIDTH)
	count = positions.size()
	length = 0.0
	for i in count:
		distances.append(length)
		length += positions[i].distance_to(positions[(i + 1) % count])
	if before_loop >= 0:
		loop_start = distances[before_loop]
		loop_end = distances[before_loop + loop.points.size() - 1]


func _add_frame(at: Vector3, tangent: Vector3, up: Vector3, half: float) -> void:
	positions.append(at)
	tangents.append(tangent)
	ups.append(up)
	rights.append(tangent.cross(up))
	half_widths.append(half)


func _set_landmarks(which: Route) -> void:
	start_distance = _distance_of(START)
	fork = _distance_of(FORK)
	fork_side = -1.0 if which == Route.SPEED else 1.0
	if which == Route.SPEED:
		checkpoints = [_distance_of(SPEED_CHECKPOINT)]
		extensions = [50.0, 68.0]
		return
	dropoff_start = _distance_of(Vector2(409.49, -44.29))
	dropoff_end = _distance_of(Vector2(409.49, 4.5))
	bridge_start = _distance_of(Vector2(382.72, 243.79))
	bridge_end = _distance_of(Vector2(334.72, 387.96))
	bridge_center = (distances[_stunt_gap.x] + distances[_stunt_gap.y]) * 0.5
	jump_start = _distance_of(Vector2(-9.96, 426.15))
	jump_end = _distance_of(Vector2(-120.21, 386.91))
	bank_start = _distance_of(Vector2(-611.1, 505.1))
	bank_end = _distance_of(Vector2(-514.65, 615.12))
	checkpoints = [_distance_of(STUNT_CHECKPOINT)]
	extensions = [55.0, 50.0]
	respawn_zones = [
		Vector2(dropoff_start - 60.0, dropoff_end + 10.0),
		Vector2(bridge_start - 90.0, bridge_end + 10.0),
		Vector2(loop_start - 100.0, loop_end + 15.0),
		Vector2(jump_start - 55.0, jump_end + 20.0),
		Vector2(bank_start - 15.0, bank_end + 5.0),
	]
	speed_zones = [
		Vector3(fork, fork + 60.0, 25.0), # Turns right over the crest of the hill.
		Vector3(dropoff_start - 5.0, dropoff_end - 15.0, 14.0),
		Vector3(bridge_start, bridge_center + 45.0, 22.0),
	]


func _distance_of(point: Vector2) -> float:
	var best := INF
	var found := 0
	for i in count:
		var d := Vector2(positions[i].x, positions[i].z).distance_squared_to(point)
		if d < best:
			best = d
			found = i
	return distances[found]


## Only the speed track has traffic: nothing on rails could cross the open bridge.
func _build_traffic_path() -> void:
	for i in count:
		_add_traffic_frame(positions[i], tangents[i], ups[i], half_widths[i])


# --------------------------------------------------------------- structure

func _mark_structure() -> void:
	for which in Route.size():
		use_route(which)
		flags = PackedInt32Array()
		flags.resize(count)
		var sinks := PackedFloat32Array()
		sinks.resize(count)
		_sinks.append(sinks)
		_overlaps.append(sinks.duplicate())
		for i in count:
			if positions[i].y > 2.0 and not _in_loop(i):
				flags[i] = RAIL_LEFT | RAIL_RIGHT
			if distances[i] > jump_start and distances[i] < jump_end:
				flags[i] = 0
			if distances[i] > bank_start and distances[i] < bank_end:
				flags[i] = flags[i] & RAIL_RIGHT
			if i % 3 == 0:
				_road_points.append(Vector2(positions[i].x, positions[i].z))
		if which == Route.STUNT:
			for i in range(_stunt_gap.x, _stunt_gap.y):
				flags[i] = NO_ROAD
		_store_route(which)
	_mark_overlaps()
	_mark_openings()
	use_route(Route.SPEED)


func _in_loop(i: int) -> bool:
	return distances[i] >= loop_start - 0.1 and distances[i] < loop_end - 0.1


## Where the routes part and merge, builds the shared road once and leaves out
## the walls and rails that would stand across the other road.
func _mark_overlaps() -> void:
	var speed := _routes[Route.SPEED]
	var stunt := _routes[Route.STUNT]
	var from: int = stunt.distances.bsearch(fork - 30.0)
	for i in from:
		stunt.flags[i] = NO_ROAD
	var i := from
	while _mark_overlap(speed, stunt, i, i):
		i += 1
	i = stunt.count - 1
	while _mark_overlap(speed, stunt, i, i - stunt.count + speed.count):
		i -= 1


## Returns false once the two roads are clear of each other.
func _mark_overlap(speed: Dictionary, stunt: Dictionary, i: int, near: int) -> bool:
	var j := _closest(speed, stunt.positions[i], near)
	var apart := absf((stunt.positions[i] - speed.positions[j]).dot(speed.rights[j]))
	if apart > OVERLAP:
		return false
	if apart < 0.3:
		stunt.flags[i] = NO_ROAD
		return true
	var blend := 1.0 - smoothstep(OVERLAP - 2.0, OVERLAP, apart)
	_sinks[Route.STUNT][i] = 0.02 * blend
	_overlaps[Route.STUNT][i] = 0.03 * blend
	_overlaps[Route.SPEED][j] = 0.03 * blend
	# Stunt is always on the right of speed.
	if _covered(speed, _edge(stunt, i, -1.0), j):
		stunt.flags[i] |= NO_LEFT
	if _covered(stunt, _edge(speed, j, 1.0), i):
		for k in range(maxi(j - 1, 0), mini(j + 2, speed.count)):
			speed.flags[k] |= NO_RIGHT
	return true


func _closest(on: Dictionary, pos: Vector3, near: int) -> int:
	var best := INF
	var found := near
	for k in range(maxi(near - 40, 0), mini(near + 41, on.count)):
		var d: float = on.positions[k].distance_squared_to(pos)
		if d < best:
			best = d
			found = k
	return found


func _edge(on: Dictionary, i: int, side: float) -> Vector3:
	return on.positions[i] + on.rights[i] * side * (on.half_widths[i] + SHOULDER)


func _covered(on: Dictionary, pos: Vector3, near: int) -> bool:
	var k := _closest(on, pos, near)
	return absf((pos - on.positions[k]).dot(on.rights[k])) < on.half_widths[k] + SHOULDER


## Opens the embankments where another road passes underneath.
func _mark_openings() -> void:
	var low := PackedVector3Array()
	for which in Route.size():
		use_route(which)
		for i in range(0, count, 3):
			if positions[i].y < 1.0:
				low.append(positions[i])
	var trenches := PackedVector3Array()
	for p in low:
		if p.y < -HEADROOM:
			trenches.append(p)
	for which in Route.size():
		use_route(which)
		for i in count:
			var p := positions[i]
			if p.y < -0.1 or _in_loop(i) or flags[i] & NO_ROAD:
				continue
			for q in (low if p.y > HEADROOM - 0.1 else trenches):
				if p.y - q.y > HEADROOM and Vector2(p.x - q.x, p.z - q.z).length_squared() < OPENING * OPENING:
					flags[i] |= OPEN | RAIL_LEFT | RAIL_RIGHT
					break
		_routes[which].flags = flags


# ----------------------------------------------------------------- geometry

func _build_roads(mesh: MeshBuilder) -> void:
	for which in Route.size():
		use_route(which)
		var sinks := _sinks[which]
		var overlaps := _overlaps[which]
		for i in count:
			var j := (i + 1) % count
			_road_segment(mesh, i, j, Vector2(sinks[i], sinks[j]), Vector2(overlaps[i], overlaps[j]))
			_trench_walls(mesh, i, j)
			_end_wall(mesh, posmod(i - 1, count), i)
	use_route(Route.SPEED)
	_start_line(mesh, 0.0)
	_start_line(mesh, start_distance)
	_railway_bridge(mesh)
	for paved: Rect2 in PADS + [SPUR]:
		var y := -0.03
		_road_quad(mesh, Vector3(paved.position.x, y, paved.end.y), Vector3(paved.end.x, y, paved.end.y),
				Vector3(paved.end.x, y, paved.position.y), Vector3(paved.position.x, y, paved.position.y), ASPHALT_B)


## Closes an embankment where it opens for a road, and the ends of the bridge.
func _end_wall(mesh: MeshBuilder, before: int, i: int) -> void:
	var a := flags[before]
	var b := flags[i]
	var up_to := positions[i].y
	if up_to < 0.3 or (a & (OPEN | NO_ROAD)) == (b & (OPEN | NO_ROAD)) or _in_loop(i) or _overlaps[route][i] > 0.0:
		return
	var left := positions[i] - rights[i] * (half_widths[i] + SHOULDER)
	var right := positions[i] + rights[i] * (half_widths[i] + SHOULDER)
	var bottom := up_to - 0.8 if (a | b) & NO_ROAD else GROUND_Y
	var low_left := Vector3(left.x, bottom, left.z)
	var low_right := Vector3(right.x, bottom, right.z)
	_solid_quad(mesh, low_left, low_right, right, left, CONCRETE_DARK)
	_solid_quad(mesh, low_right, low_left, left, right, CONCRETE_DARK)


## Retaining walls of the underpasses, with a parapet at ground level.
func _trench_walls(mesh: MeshBuilder, i: int, j: int) -> void:
	if minf(positions[i].y, positions[j].y) > GROUND_Y or flags[i] & NO_ROAD:
		return
	for side: float in [-1.0, 1.0]:
		var a := positions[i] + rights[i] * side * (half_widths[i] + SHOULDER)
		var b := positions[j] + rights[j] * side * (half_widths[j] + SHOULDER)
		var top_a := Vector3(a.x, GROUND_Y + _parapet(positions[i]), a.z)
		var top_b := Vector3(b.x, GROUND_Y + _parapet(positions[j]), b.z)
		_solid_quad(mesh, a, b, top_b, top_a, CONCRETE)
		_solid_quad(mesh, b, a, top_a, top_b, CONCRETE)


func _parapet(at: Vector3) -> float:
	var plan := Vector2(at.x, at.z)
	if plan.distance_to(RAILWAY) < RAILWAY_WIDTH * 0.5 + 1.0:
		return 0.0
	# None under the road crossing the stunt track's underpass.
	for k in range(0, _routes[Route.STUNT].count, 2):
		if _routes[Route.STUNT].flags[k] & OPEN:
			var deck: Vector3 = _routes[Route.STUNT].positions[k]
			if absf(deck.y) < 0.5 and plan.distance_to(Vector2(deck.x, deck.z)) < 9.0:
				return 0.0
	return clampf(-at.y - 0.3, 0.0, PARAPET)


func _railway_bridge(mesh: MeshBuilder) -> void:
	var along := Vector3(RAILWAY_ALONG.x, 0, RAILWAY_ALONG.y)
	var center := Vector3(RAILWAY.x, 0, RAILWAY.y)
	var deck := MeshBuilder.new()
	deck.xform = Transform3D(Basis(along, Vector3.UP, along.cross(Vector3.UP)), center)
	deck.box(Vector3(0, -0.42, 0), Vector3(16.0, 0.8, RAILWAY_WIDTH), CONCRETE_DARK)
	mesh.vertices.append_array(deck.vertices)
	mesh.normals.append_array(deck.normals)
	mesh.colors.append_array(deck.colors)
	_structure_faces.append_array(deck.vertices)


## The ground, cut open along the underpasses.
func _build_ground() -> void:
	var size := 3000.0
	var pieces: Array[PackedVector2Array] = [[Vector2(-size, -size), Vector2(size, -size), Vector2(size, size), Vector2(-size, size)]]
	for which in Route.size():
		use_route(which)
		var from := -1
		for i in count:
			var below := positions[i].y < GROUND_Y and not flags[i] & NO_ROAD
			if below and from < 0:
				from = i
			elif not below and from >= 0:
				pieces = _cut(pieces, from - 1, i)
				from = -1
	use_route(Route.SPEED)
	var mesh := MeshBuilder.new()
	for piece in pieces:
		var corners := Geometry2D.triangulate_polygon(piece)
		for k in range(0, corners.size(), 3):
			var a := piece[corners[k]]
			var b := piece[corners[k + 1]]
			var c := piece[corners[k + 2]]
			if (b - a).cross(c - a) > 0.0:
				var swap := b
				b = c
				c = swap
			mesh.tri(Vector3(a.x, GROUND_Y, a.y), Vector3(b.x, GROUND_Y, b.y), Vector3(c.x, GROUND_Y, c.y), Color("2f6b22"))
	add_child(mesh.build_instance())
	_add_collision(mesh.vertices, &"grass")


## Removes the road between two samples from the ground. The ground is first
## split across the middle of the hole, so that no piece ends up with a hole.
func _cut(pieces: Array[PackedVector2Array], from: int, to: int) -> Array[PackedVector2Array]:
	var hole := PackedVector2Array()
	for i in range(from, to + 1):
		var p := positions[i] - rights[i] * (half_widths[i] + SHOULDER)
		hole.append(Vector2(p.x, p.z))
	for i in range(to, from - 1, -1):
		var p := positions[i] + rights[i] * (half_widths[i] + SHOULDER)
		hole.append(Vector2(p.x, p.z))
	var middle := (from + to) / 2
	var center := Vector2(positions[middle].x, positions[middle].z)
	var ahead := Vector2(tangents[middle].x, tangents[middle].z).normalized() * 9000.0
	var out: Array[PackedVector2Array] = []
	for way: float in [-1.0, 1.0]:
		var across := ahead.orthogonal()
		var half: PackedVector2Array = [center - across, center + across, center + across + ahead * way, center - across + ahead * way]
		for piece in pieces:
			for part in Geometry2D.intersect_polygons(piece, half):
				out.append_array(Geometry2D.clip_polygons(part, hole))
	return out
