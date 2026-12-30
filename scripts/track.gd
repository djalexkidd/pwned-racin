class_name Track
extends Node3D
## A circuit. This class is also the original one: a closed figure-eight with a
## bridge, a trapezoid jump, a banked turn and a loop. The centreline is generated
## as a list of frames, from which the road mesh, its collision and the traffic
## lanes are all derived. HardDrivinTrack, StuntCarTrack, AutocrossTrack and SuperStuntTrack replace
## the centreline.

const GROUND_Y := -0.06
const ROAD_HALF_WIDTH := 5.5
const BANK_HALF_WIDTH := 8.0
const SHOULDER := 0.9
const PLAN_STEP := 2.0

const LOOP_ENTRY := Vector2(-290, 300)
const LOOP_SHIFT := 13.5 # Sideways gap between the entry and exit of the loop.
const LOOP_TOP_RADIUS := 9.0
const LOOP_BOTTOM_RADIUS := 20.0
const BRIDGE_HEIGHT := 7.5
const BRIDGE_DECK := 18.0
const BRIDGE_RAMP := 95.0
const BRIDGE_OPENING := 24.0
const JUMP_HEIGHT := 4.4
const JUMP_RAMP := 16.0
const JUMP_TOP := 14.0
const BANK_ANGLE := deg_to_rad(35.0)
## Long enough for the road not to throw the car into the air at 130 km/h.
const BANK_BLEND := 85.0

const ASPHALT_A := Color("3c3f46")
const ASPHALT_B := Color("33363d")
const SHOULDER_COLOR := Color("a8560c")
const LINE_COLOR := Color("f09018")
const CONCRETE := Color("85858c")
const CONCRETE_DARK := Color("5d5d66")
const RAIL_COLOR := Color("d8d8dc")
const LOOP_BACK := Color("b02a20")

## Position of a landmark the circuit, or its current route, does not have.
const ABSENT := -1000.0
## What to build around a centreline sample, see `flags`.
enum {
	OPEN = 1, ## A slab with something passing underneath, instead of an embankment.
	RAIL_LEFT = 2,
	RAIL_RIGHT = 4,
	NO_ROAD = 8,
	NO_LEFT = 16, ## No side wall nor rail on the left: another road joins there.
	NO_RIGHT = 32,
}

## Everything that depends on the direction of the lap, see turn_around().
const LAP_FIELDS: Array[StringName] = [
	&"positions", &"tangents", &"ups", &"rights", &"half_widths", &"flags", &"distances", &"length", &"count",
	&"start_distance", &"fork", &"fork_side", &"jump_start", &"jump_end", &"bank_start", &"bank_end",
	&"bridge_start", &"bridge_end", &"bridge_center", &"loop_start", &"loop_end", &"checkpoints", &"extensions",
	&"respawn_zones", &"speed_zones", &"pace_zones", &"lane_zones", &"twisted_zones", &"hop_zones",
	&"traffic_frames", &"traffic_half_widths", &"traffic_loop",
]

## Fixed by each circuit.
var id := Circuits.PWNED
## Driven the other way round. The road is the same, but for what makes its stunts possible that way.
var reversed := false
## Where the start line is. Laps are counted at the finish line, at 0.
var start_distance := 0.0
var start_time := 60.0
## Camera of the title screen.
var aerial_center := Vector3(-85, 0, -60)
var aerial_distance := 800.0
## Far enough to see the hills around the circuit from anywhere.
var view_distance := 2600.0
var traffic_count := 14
## Speed at which the autopilot takes the jump, and what the sign before it says.
var jump_speed := 13.0
var jump_advice := "JUMP\nSLOW 35"
## Speed at which the autopilot enters the loop, and what the sign before it says.
var loop_speed := 36.0
var loop_advice := "LOOP\n70 MPH +"
## Share of gravity left while no wheel touches the ground, for the circuits made of long jumps.
var air_gravity := 1.0
## How quickly a flying car lines up with its path, in radians per second. 0 leaves it alone.
var air_steadiness := 0.0
## How far below the road a car still counts as being on it.
var fall_limit := INF
## Side walls under the road.
var wall_color := CONCRETE

## Centreline samples. Index 0 is the start/finish line.
var positions := PackedVector3Array()
var tangents := PackedVector3Array()
var ups := PackedVector3Array()
var rights := PackedVector3Array()
var half_widths := PackedFloat32Array()
var flags := PackedInt32Array()
var distances := PackedFloat32Array()
var length := 0.0
var count := 0

## Distance of the fork, the same on every route. Unused with a single route.
var fork := 0.0
## Side of the road the current route takes at the fork: -1 left, 1 right.
var fork_side := 0.0
## Distances of the landmarks along the lap.
var jump_start := ABSENT
var jump_end := ABSENT
var bank_start := ABSENT
var bank_end := ABSENT
var bridge_start := ABSENT
var bridge_end := ABSENT
var bridge_center := ABSENT
var loop_start := ABSENT
var loop_end := ABSENT
var checkpoints: Array[float] = []
## Seconds granted by each checkpoint, the last one being the finish line.
var extensions: Array[float] = []
## Stretches where the car is never put back: it goes before them instead.
var respawn_zones: Array[Vector2] = []
## Other speed limits for the autopilot, as (from, to, m/s).
var speed_zones: Array[Vector3] = []
## Where the computer has to hold a given speed, neither less nor more, as (from, to, m/s).
var pace_zones: Array[Vector3] = []
## Where the computer keeps to a line, as (from, to, metres from the centre). It may pick either side.
var lane_zones: Array[Vector3] = []
## Where the autopilot must steer by the road just ahead, as in the loop.
var twisted_zones: Array[Vector2] = []
## Series of jumps, where the autopilot must only steer gently.
var hop_zones: Array[Vector2] = []

## Road centreline used by traffic, loop included.
var traffic_frames: Array[Transform3D] = []
var traffic_half_widths := PackedFloat32Array()
## Where that path goes through a loop. Unlike `loop_start`, does not depend on the current route.
var traffic_loop := Vector2(ABSENT, ABSENT)

var _corners: Array[Vector2] = [] # Chain distance range of each rounded corner.
var _road_faces := PackedVector3Array()
var _structure_faces := PackedVector3Array()
var _other_way := {} # Values of the fields of the lap in the other direction, empty if not `reversed`.


## `backwards` announces a call to turn_around(), once the circuit is complete.
func _init(backwards := false) -> void:
	name = "Track"
	reversed = backwards
	_build_centreline()
	_mark_structure()
	_build_traffic_path()


func _ready() -> void:
	_swap_ways() # The road is always built in its normal direction.
	_build_road_mesh()
	_build_ground()
	_swap_ways()


# ---------------------------------------------------------------- direction

## Makes this the reverse circuit: the lap starts where the start line was and goes back.
func turn_around() -> void:
	id = Circuits.turned(id)
	for field in LAP_FIELDS + _own_fields():
		_other_way[field] = get(field)
	_turn_laps()
	traffic_frames = []
	traffic_half_widths = PackedFloat32Array()
	_build_traffic_path()


## What a circuit adds to LAP_FIELDS.
func _own_fields() -> Array[StringName]:
	return []


## Place on the lap of a distance measured in the other direction.
func other_way(s: float) -> float:
	return fposmod(start_distance - s, length)


func _turn_laps() -> void:
	_flip_lap()
	_set_reverse_landmarks()


## Turns the centreline and the landmarks around. The start and finish lines trade places.
## Only assigns new arrays: `_other_way` keeps the old ones.
func _flip_lap() -> void:
	var first := distances.bsearch(start_distance)
	var old := { positions = positions, tangents = tangents, ups = ups, rights = rights, half_widths = half_widths, flags = flags }
	var old_distances := distances
	positions = PackedVector3Array()
	tangents = PackedVector3Array()
	ups = PackedVector3Array()
	rights = PackedVector3Array()
	half_widths = PackedFloat32Array()
	flags = PackedInt32Array()
	distances = PackedFloat32Array()
	for k in count:
		var i := posmod(first - k, count)
		_add_frame(old.positions[i], -old.tangents[i], old.ups[i], old.half_widths[i])
		distances.append(fposmod(old_distances[first] - old_distances[i], length))
		# Flags belong to the piece of road that follows a sample.
		var mark: int = old.flags[posmod(i - 1, count)]
		flags.append(mark & (OPEN | NO_ROAD) | _swap_flags(mark, RAIL_LEFT, RAIL_RIGHT) | _swap_flags(mark, NO_LEFT, NO_RIGHT))
	fork_side = -fork_side
	for pair: Array in [[&"jump_start", &"jump_end"], [&"bank_start", &"bank_end"], [&"bridge_start", &"bridge_end"], [&"loop_start", &"loop_end"]]:
		_flip_pair(pair[0], pair[1])
	if bridge_center >= 0.0:
		bridge_center = other_way(bridge_center)
	var zones: Array[Vector2] = []
	for zone in twisted_zones:
		zones.push_front(_flip_span(zone))
	twisted_zones = zones


static func _swap_flags(mark: int, left: int, right: int) -> int:
	return (right if mark & left else 0) | (left if mark & right else 0)


func _flip_span(span: Vector2) -> Vector2:
	return Vector2(other_way(span.y), other_way(span.x))


func _flip_pair(from: StringName, to: StringName) -> void:
	if get(from) >= 0.0:
		var span := _flip_span(Vector2(get(from), get(to)))
		set(from, span.x)
		set(to, span.y)


## Fills what cannot be mirrored: checkpoints, zones, signs. The landmarks are already turned around.
func _set_reverse_landmarks() -> void:
	checkpoints = [loop_end + 55.0, bridge_end + 15.0, jump_end + 40.0]
	extensions = [22.0, 26.0, 20.0, 24.0]
	respawn_zones = _stunt_zones()


func _swap_ways() -> void:
	for field: StringName in _other_way:
		var value: Variant = get(field)
		set(field, _other_way[field])
		_other_way[field] = value


# ------------------------------------------------------------------- routes

## Circuits with a fork have one route per branch. Everything above describes
## the current one; routes are identical before the fork.
func route_count() -> int:
	return 1


func use_route(_index: int) -> void:
	pass


## Takes the branch the car is on, when it is near the fork.
func follow(_pos: Vector3, _hint: int) -> void:
	pass


# ------------------------------------------------------------------ queries

func wrap_distance(s: float) -> float:
	return fposmod(s, length)


func index_at(s: float) -> int:
	return clampi(distances.bsearch(wrap_distance(s), false) - 1, 0, count - 1)


## Road frame at a distance: X is right, Y is up, -Z is the driving direction.
func frame_at(s: float) -> Transform3D:
	s = wrap_distance(s)
	var i := index_at(s)
	var j := (i + 1) % count
	var span := (length if j == 0 else distances[j]) - distances[i]
	var t := (s - distances[i]) / maxf(span, 0.001)
	var tangent := tangents[i].lerp(tangents[j], t).normalized()
	var up := ups[i].lerp(ups[j], t)
	var right := tangent.cross(up).normalized()
	return Transform3D(Basis(right, right.cross(tangent), -tangent), positions[i].lerp(positions[j], t))


## Finds the closest sample near `hint`. Searching only locally keeps the bridge
## and the loop unambiguous. Returns {index, s, lateral, height, gap}.
func locate(pos: Vector3, hint: int, window := 22) -> Dictionary:
	var best := hint
	var best_d := INF
	for k in range(-window, window + 1):
		var i := posmod(hint + k, count)
		var d := positions[i].distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best = i
	var offset := pos - positions[best]
	return {
		index = best,
		s = wrap_distance(distances[best] + offset.dot(tangents[best])),
		lateral = offset.dot(rights[best]),
		height = offset.dot(ups[best]),
		gap = sqrt(best_d),
	}


## Horizontal curvature at a distance, signed (positive turns right).
func curvature_at(s: float) -> float:
	var a := -frame_at(s - 6.0).basis.z
	var b := -frame_at(s + 6.0).basis.z
	# Seen from above, so that slopes do not count as turns.
	return Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z)) / 12.0


## Speed at which the computer takes the road at a distance, INF when it is straight.
## `skill` scales the grip it dares to use.
func corner_speed(s: float, skill: float) -> float:
	var bend := absf(curvature_at(s))
	return sqrt(9.8 * 1.05 * skill / bend) if bend > 0.002 else INF


## Speed imposed by `pace_zones` at a distance, or `otherwise`.
func pace_at(s: float, otherwise: float) -> float:
	for zone in pace_zones:
		if s > zone.x and s < zone.y:
			return zone.z
	return otherwise


## Same for a road leaning into its turns, which carries most of the load. `grip` is the share used.
func _banked_speed(s: float, grip: float) -> float:
	var bend := curvature_at(s)
	if absf(bend) < 0.002:
		return INF
	var lean := clampf(-rights[index_at(s)].y * signf(bend), 0.0, 0.75)
	lean /= sqrt(1.0 - lean * lean)
	return sqrt(9.8 * (grip + lean) / (1.0 - grip * lean) / absf(bend))


## Distance from the centre the computer must keep at a distance, or -1 when it is free.
func lane_at(s: float) -> float:
	for zone in lane_zones:
		if s > zone.x and s < zone.y:
			return zone.z
	return -1.0


func is_twisted(s: float) -> bool:
	return twisted_zones.any(func(zone: Vector2) -> bool: return s > zone.x and s < zone.y)


func is_hopping(s: float) -> bool:
	return hop_zones.any(func(zone: Vector2) -> bool: return s > zone.x and s < zone.y)


## Point of the road surface at a distance, `lateral` metres right of the centre.
func lane_point(s: float, lateral: float) -> Vector3:
	var frame := frame_at(s)
	return frame.origin + frame.basis.x * lateral


## Where to put a car down, `lateral` metres from the centre.
func place_frame(s: float, _lateral: float) -> Transform3D:
	return frame_at(s)


## Sets how a car at a distance behaves once in the air.
func set_flight(car: Car, _s: float) -> void:
	car.air_gravity = air_gravity
	car.air_steadiness = air_steadiness
	car.flight_up = Vector3.UP
	car.road_pull = Vector3.ZERO


## Horizontal distance from a point to the road.
func distance_to_road(pos: Vector3) -> float:
	var best := INF
	for p in positions:
		best = minf(best, Vector2(p.x - pos.x, p.z - pos.z).length_squared())
	return sqrt(best)


## Last safe place to put the car back on the road, with run-up before stunts.
func respawn_distance(s: float) -> float:
	s -= 15.0
	for zone in respawn_zones:
		if s > zone.x and s < zone.y:
			s = zone.x
	return wrap_distance(s)


# --------------------------------------------------------------- centreline

func _build_centreline() -> void:
	var loop := _loop_profile(Vector3(-1, 0, 0), Vector3(0, 0, 1), LOOP_SHIFT, LOOP_TOP_RADIUS, LOOP_BOTTOM_RADIUS)
	var exit := LOOP_ENTRY + Vector2(-loop.forward, LOOP_SHIFT)
	# Corners of the lap as (x, z, radius), driven from the loop exit to its entry.
	var corners: Array[Vector3] = [
		Vector3(-460, exit.y, 60),
		Vector3(-460, 70, 60),
		Vector3(-300, 0, 90),
		Vector3(100, 0, 140),
		Vector3(293, -50, 55),
		Vector3(285, -460, 62), # First half of the banked turn.
		Vector3(167, -460, 62), # Second half.
		Vector3(-109, 300, 55),
	]
	var plan := _round_corners(exit, corners, LOOP_ENTRY)

	var cumulative := PackedFloat32Array([0.0])
	for i in range(1, plan.size()):
		cumulative.append(cumulative[i - 1] + plan[i].distance_to(plan[i - 1]))

	var jump_s := _corners[4].y + 85.0
	var bank := Vector2(_corners[5].x, _corners[6].y)
	var bridge_s := 0.0
	var closest := INF
	for i in plan.size():
		if cumulative[i] > bank.y and plan[i].length() < closest:
			closest = plan[i].length()
			bridge_s = cumulative[i]

	# Lift the plan into 3D.
	var banks := PackedFloat32Array()
	for i in plan.size():
		var s := cumulative[i]
		var blend := smoothstep(bank.x - BANK_BLEND, bank.x, s) * (1.0 - smoothstep(bank.y, bank.y + BANK_BLEND, s))
		var angle := BANK_ANGLE * blend
		var half := lerpf(ROAD_HALF_WIDTH, BANK_HALF_WIDTH, blend)
		var y := _bridge_height(s - bridge_s) + _jump_height(s - jump_s)
		# The inner edge of the banked turn stays on the ground.
		y += (half + SHOULDER) * sin(angle)
		positions.append(Vector3(plan[i].x, y, plan[i].y))
		half_widths.append(half)
		banks.append(angle)
	for i in positions.size():
		var tangent := (positions[mini(i + 1, positions.size() - 1)] - positions[maxi(i - 1, 0)]).normalized()
		# Both bank turns go left, so the right-hand side rises.
		var right := tangent.cross(Vector3.UP).normalized().rotated(tangent, -banks[i])
		tangents.append(tangent)
		rights.append(right)
		ups.append(right.cross(tangent))

	# Append the loop, whose first and last frames match the straights exactly.
	var loop_index := positions.size() - 1
	var origin := positions[loop_index]
	for i in range(1, loop.points.size() - 1):
		positions.append(origin + loop.points[i])
		tangents.append(loop.tangents[i])
		ups.append(loop.ups[i])
		rights.append(loop.tangents[i].cross(loop.ups[i]))
		half_widths.append(ROAD_HALF_WIDTH)
	count = positions.size()

	# Rotate the arrays so the start line becomes sample 0.
	var start := 0
	closest = INF
	for i in plan.size():
		var d := plan[i].distance_to(Vector2(-180, 0))
		if d < closest:
			closest = d
			start = i
	positions = positions.slice(start) + positions.slice(0, start)
	tangents = tangents.slice(start) + tangents.slice(0, start)
	ups = ups.slice(start) + ups.slice(0, start)
	rights = rights.slice(start) + rights.slice(0, start)
	half_widths = half_widths.slice(start) + half_widths.slice(0, start)
	for i in count:
		distances.append(length)
		length += positions[i].distance_to(positions[(i + 1) % count])

	var to_lap := func(chain_s: float) -> float:
		var i := clampi(cumulative.bsearch(chain_s), 0, cumulative.size() - 1)
		return distances[posmod(i - start, count)]
	jump_start = to_lap.call(jump_s)
	jump_end = to_lap.call(jump_s + JUMP_RAMP * 2.0 + JUMP_TOP)
	bank_start = to_lap.call(bank.x - BANK_BLEND)
	bank_end = to_lap.call(bank.y + BANK_BLEND)
	bridge_center = to_lap.call(bridge_s)
	bridge_start = to_lap.call(bridge_s - BRIDGE_DECK - BRIDGE_RAMP)
	bridge_end = to_lap.call(bridge_s + BRIDGE_DECK + BRIDGE_RAMP)
	loop_start = distances[posmod(loop_index - start, count)]
	loop_end = distances[posmod(-start, count)]
	checkpoints = [bank_start - 25.0, bridge_end + 15.0, loop_end + 55.0]
	extensions = [22.0, 26.0, 20.0, 24.0]
	respawn_zones = _stunt_zones()


## `respawn_zones`, with the run-up of each stunt.
func _stunt_zones() -> Array[Vector2]:
	return [
		Vector2(jump_start - 75.0, jump_end + 25.0),
		Vector2(bank_start - 15.0, bank_end + 5.0),
		Vector2(bridge_start - 10.0, bridge_end + 5.0),
		Vector2(loop_start - 120.0, loop_end + 15.0),
	]


## Fills `flags`.
func _mark_structure() -> void:
	flags.resize(count)
	for i in count:
		var s := distances[i]
		var mark := OPEN if absf(s - bridge_center) < BRIDGE_OPENING else 0
		# Guard rails on the bridge and along the top of the banked turn.
		if s > bridge_start + 45.0 and s < bridge_end - 45.0:
			mark |= RAIL_LEFT | RAIL_RIGHT
		elif s > bank_start + 45.0 and s < bank_end - 45.0:
			mark |= RAIL_RIGHT
		flags[i] = mark


## Replaces the corners of a polyline by arcs and samples the result.
func _round_corners(from: Vector2, corners: Array[Vector3], to: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array([from])
	var travelled := 0.0
	var cursor := from
	for i in corners.size():
		var corner := Vector2(corners[i].x, corners[i].y)
		var next := to if i == corners.size() - 1 else Vector2(corners[i + 1].x, corners[i + 1].y)
		var dir_in := (corner - cursor).normalized()
		var dir_out := (next - corner).normalized()
		var angle := dir_in.angle_to(dir_out)
		var radius := corners[i].z
		var cut := radius * tan(absf(angle) * 0.5)
		var arc_start := corner - dir_in * cut
		travelled += _sample_line(out, cursor, arc_start)
		var center := arc_start + dir_in.orthogonal() * -signf(angle) * radius
		var steps := ceili(radius * absf(angle) / PLAN_STEP)
		for k in range(1, steps + 1):
			out.append(center + (arc_start - center).rotated(angle * k / steps))
		var arc_length := radius * absf(angle)
		_corners.append(Vector2(travelled, travelled + arc_length))
		travelled += arc_length
		cursor = corner + dir_out * cut
	_sample_line(out, cursor, to)
	return out


func _sample_line(out: PackedVector2Array, from: Vector2, to: Vector2) -> float:
	var distance := from.distance_to(to)
	var steps := ceili(distance / PLAN_STEP)
	for k in range(1, steps + 1):
		out.append(from.lerp(to, float(k) / steps))
	return distance


## Adds a polyline of joints, sampled about every PLAN_STEP, without its last point. A joint is
## `stride` numbers, x and z being the first and the third; `samples` has one array for each.
func _sample_joints(samples: Array[PackedFloat32Array], joints: Array[float], stride: int) -> void:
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


func _add_frame(at: Vector3, tangent: Vector3, up: Vector3, half: float) -> void:
	positions.append(at)
	tangents.append(tangent)
	ups.append(up)
	rights.append(tangent.cross(up))
	half_widths.append(half)


## Distance along the lap of the sample closest to a point, seen from above.
func _distance_of(point: Vector2) -> float:
	var best := INF
	var found := 0
	for i in count:
		var d := Vector2(positions[i].x, positions[i].z).distance_squared_to(point)
		if d < best:
			best = d
			found = i
	return distances[found]


func _bridge_height(ds: float) -> float:
	return BRIDGE_HEIGHT * (1.0 - smoothstep(BRIDGE_DECK, BRIDGE_DECK + BRIDGE_RAMP, absf(ds)))


## Trapezoid profile, with its corners barely rounded so the suspension survives.
func _jump_height(ds: float) -> float:
	var total := 0.0
	for k in range(-2, 3):
		var x := ds + k * 0.8
		var ramp := minf(x, JUMP_RAMP * 2.0 + JUMP_TOP - x) / JUMP_RAMP
		total += clampf(ramp, 0.0, 1.0)
	return JUMP_HEIGHT * total / 5.0


## Teardrop-shaped loop, tighter at the top. The road is a geodesic wound around
## the loop's axis, so a car entering straight needs no steering to come out.
## It enters along `heading` and comes out `shift` metres away towards `side`.
func _loop_profile(heading: Vector3, side: Vector3, shift: float, top_radius: float, bottom_radius: float) -> Dictionary:
	var steps := 1440
	var profile_length := 0.0
	var forward := 0.0
	var radius_at := func(phi: float) -> float:
		return lerpf(top_radius, bottom_radius, (1.0 + cos(phi)) * 0.5)
	for i in steps:
		var phi := TAU * (i + 0.5) / steps
		var dl: float = radius_at.call(phi) * TAU / steps
		profile_length += dl
		forward += dl * cos(phi)
	var slant := asin(shift / (profile_length - forward))

	var plane := heading * cos(slant) - side * sin(slant)
	var axis := heading * sin(slant) + side * cos(slant)
	var points: Array[Vector3] = [Vector3.ZERO]
	var tangent_list: Array[Vector3] = [heading]
	var up_list: Array[Vector3] = [Vector3.UP]
	var p := Vector3.ZERO
	for i in steps:
		var phi := TAU * (i + 0.5) / steps
		var dl: float = radius_at.call(phi) * TAU / steps
		p += (plane * cos(phi) + Vector3.UP * sin(phi)) * dl + axis * tan(slant) * dl
		if (i + 1) % 24 == 0:
			var a := TAU * (i + 1) / steps
			points.append(p)
			tangent_list.append((plane * cos(a) + Vector3.UP * sin(a)) * cos(slant) + axis * sin(slant))
			up_list.append(Vector3.UP * cos(a) - plane * sin(a))
	return { points = points, tangents = tangent_list, ups = up_list, forward = p.dot(heading) }


func _build_traffic_path() -> void:
	for i in count:
		_add_traffic_frame(positions[i], tangents[i], ups[i], half_widths[i])
	traffic_loop = Vector2(loop_start, loop_end)


func _add_traffic_frame(pos: Vector3, tangent: Vector3, up: Vector3, half: float) -> void:
	traffic_frames.append(Transform3D(Basis(tangent.cross(up), up, -tangent), pos))
	traffic_half_widths.append(half)


# ----------------------------------------------------------------- geometry

func _build_road_mesh() -> void:
	var mesh := MeshBuilder.new()
	_build_roads(mesh)
	add_child(mesh.build_instance())
	_add_collision(_road_faces, &"road")
	_add_collision(_structure_faces, &"structure")


func _build_roads(mesh: MeshBuilder) -> void:
	for i in count:
		_road_segment(mesh, i, (i + 1) % count)
	_bridge_details(mesh)
	_start_line(mesh, 0.0)


## `sink` and `shoulder_sink` lower the surface at both ends, where two roads overlap.
func _road_segment(mesh: MeshBuilder, i: int, j: int, sink := Vector2.ZERO, shoulder_sink := Vector2.ZERO) -> void:
	var mark := flags[i]
	if mark & NO_ROAD:
		return
	var s := distances[i]
	var in_loop := s >= loop_start - 0.1 and s < loop_end - 0.1
	var on_bridge := mark & OPEN != 0
	var asphalt := ASPHALT_A if int(s / 16.0) % 2 == 0 else ASPHALT_B
	var edge_i := rights[i] * half_widths[i]
	var edge_j := rights[j] * half_widths[j]
	var out_i := rights[i] * (half_widths[i] + SHOULDER)
	var out_j := rights[j] * (half_widths[j] + SHOULDER)
	var a := positions[i] + Vector3.DOWN * sink.x
	var b := positions[j] + Vector3.DOWN * sink.y
	var da := Vector3.DOWN * shoulder_sink.x
	var db := Vector3.DOWN * shoulder_sink.y
	_road_quad(mesh, a - edge_i, a + edge_i, b + edge_j, b - edge_j, asphalt)
	var shoulder := _shoulder_color(i)
	_road_quad(mesh, a - out_i + da, a - edge_i + da, b - edge_j + db, b - out_j + db, shoulder)
	_road_quad(mesh, a + edge_i + da, a + out_i + da, b + out_j + db, b + edge_j + db, shoulder)
	if fmod(s, 12.0) < 4.0 and sink == Vector2.ZERO:
		var lift_i := ups[i] * 0.02
		var lift_j := ups[j] * 0.02
		var w_i := rights[i] * 0.12
		var w_j := rights[j] * 0.12
		mesh.quad(a - w_i + lift_i, a + w_i + lift_i, b + w_j + lift_j, b - w_j + lift_j, LINE_COLOR)

	if in_loop or on_bridge:
		# A slab with visible thickness.
		var depth := 0.35 if in_loop else 0.8
		var color := _slab_color(i) if in_loop else CONCRETE_DARK
		var down_i := ups[i] * -depth
		var down_j := ups[j] * -depth
		_solid_quad(mesh, a + out_i + down_i, a - out_i + down_i, b - out_j + down_j, b + out_j + down_j, color)
		_solid_quad(mesh, a - out_i + down_i, a - out_i, b - out_j, b - out_j + down_j, CONCRETE)
		_solid_quad(mesh, a + out_i, a + out_i + down_i, b + out_j + down_j, b + out_j, CONCRETE)
	else:
		if not mark & NO_LEFT:
			_skirt(mesh, a - out_i, b - out_j, false)
		if not mark & NO_RIGHT:
			_skirt(mesh, a + out_i, b + out_j, true)
	if mark & RAIL_LEFT and not mark & NO_LEFT:
		_rail(mesh, a - out_i, b - out_j, i, j)
	if mark & RAIL_RIGHT and not mark & NO_RIGHT:
		_rail(mesh, a + out_i, b + out_j, i, j)


func _shoulder_color(_i: int) -> Color:
	return SHOULDER_COLOR


## Back of the loop.
func _slab_color(_i: int) -> Color:
	return LOOP_BACK


## Side wall from an elevated road edge down to the ground.
func _skirt(mesh: MeshBuilder, a: Vector3, b: Vector3, right_side: bool) -> void:
	if a.y < 0.1 and b.y < 0.1:
		return
	var ga := Vector3(a.x, _ground_under(a), a.z)
	var gb := Vector3(b.x, _ground_under(b), b.z)
	if right_side:
		_solid_quad(mesh, a, ga, gb, b, wall_color)
	else:
		_solid_quad(mesh, ga, a, b, gb, wall_color)


func _ground_under(_edge: Vector3) -> float:
	return GROUND_Y


func _rail(mesh: MeshBuilder, a: Vector3, b: Vector3, i: int, j: int) -> void:
	var low_i := ups[i] * 0.35
	var low_j := ups[j] * 0.35
	var high_i := ups[i] * 0.8
	var high_j := ups[j] * 0.8
	# Visible beam, from both sides.
	mesh.quad(a + low_i, b + low_j, b + high_j, a + high_i, RAIL_COLOR)
	mesh.quad(b + low_j, a + low_i, a + high_i, b + high_j, RAIL_COLOR)
	if i % 3 == 0:
		mesh.box(a + ups[i] * 0.3, Vector3(0.14, 0.7, 0.14), CONCRETE_DARK)
	for face: Array in [[a, b, b + high_j, a + high_i], [b, a, a + high_i, b + high_j]]:
		_append_quad(_structure_faces, face[0], face[1], face[2], face[3])


func _bridge_details(mesh: MeshBuilder) -> void:
	# Abutment walls closing the embankments on each side of the opening.
	for direction: float in [-1.0, 1.0]:
		var i := index_at(bridge_center + direction * BRIDGE_OPENING)
		if direction < 0.0:
			i += 1
		var out := rights[i] * (half_widths[i] + SHOULDER)
		var a := positions[i] - out
		var b := positions[i] + out
		var ga := Vector3(a.x, GROUND_Y, a.z)
		var gb := Vector3(b.x, GROUND_Y, b.z)
		if direction < 0.0:
			_solid_quad(mesh, gb, ga, a, b, CONCRETE_DARK)
		else:
			_solid_quad(mesh, ga, gb, b, a, CONCRETE_DARK)
		for side: float in [-4.6, 4.6]:
			var frame := frame_at(bridge_center + direction * 13.0)
			var top := frame.origin + frame.basis.x * side
			var pillar := MeshBuilder.new()
			pillar.box(Vector3(top.x, (top.y - 0.8) * 0.5, top.z), Vector3(1.2, top.y - 0.8, 1.2), CONCRETE)
			mesh.vertices.append_array(pillar.vertices)
			mesh.normals.append_array(pillar.normals)
			mesh.colors.append_array(pillar.colors)
			_structure_faces.append_array(pillar.vertices)


func _start_line(mesh: MeshBuilder, s: float) -> void:
	var frame := frame_at(s)
	var half := half_widths[index_at(s)]
	var cell := half * 2.0 / 12.0
	for row in 3:
		for column in 12:
			var corner := Vector3(-half + column * cell, 0.03, -row * cell)
			var color := Color.WHITE if (row + column) % 2 == 0 else Color(0.05, 0.05, 0.05)
			mesh.quad(frame * corner, frame * (corner + Vector3(cell, 0, 0)),
					frame * (corner + Vector3(cell, 0, -cell)), frame * (corner + Vector3(0, 0, -cell)), color)


func _build_ground() -> void:
	var mesh := MeshBuilder.new()
	var size := 2500.0
	mesh.quad(Vector3(-size, GROUND_Y, size), Vector3(size, GROUND_Y, size),
			Vector3(size, GROUND_Y, -size), Vector3(-size, GROUND_Y, -size), Color("2f6b22"))
	add_child(mesh.build_instance())
	var body := StaticBody3D.new()
	body.set_meta(&"surface", &"grass")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size * 2.0, 20.0, size * 2.0)
	shape.shape = box
	shape.position.y = GROUND_Y - 10.0
	body.add_child(shape)
	add_child(body)


func _road_quad(mesh: MeshBuilder, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	mesh.quad(a, b, c, d, color)
	_append_quad(_road_faces, a, b, c, d)


func _solid_quad(mesh: MeshBuilder, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	mesh.quad(a, b, c, d, color)
	_append_quad(_structure_faces, a, b, c, d)


func _append_quad(faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	faces.append_array([a, c, b, a, d, c])


func _add_collision(faces: PackedVector3Array, surface: StringName) -> void:
	var body := StaticBody3D.new()
	body.set_meta(&"surface", surface)
	var shape := CollisionShape3D.new()
	var polygon := ConcavePolygonShape3D.new()
	polygon.set_faces(faces)
	shape.shape = polygon
	body.add_child(shape)
	add_child(body)
