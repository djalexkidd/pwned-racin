class_name RivalDriver
extends Autopilot
## Autopilot for a race among other cars: keeps to its own line, overtakes on the
## side with the most room, and brakes behind a car it cannot pass.

## Kept free along each edge: walls and rails stand just outside the road.
const EDGE := 2.4
## Half the width used on the loop and just before it.
const LOOP_ROOM := 1.6
const LOOP_APPROACH := 140.0
## Sideways distance under which two cars touch, with some margin.
const CLEARANCE := 2.4
## Where cars sort themselves by branch, and how far from the centre they stay.
const FORK_APPROACH := 150.0
const FORK_EXIT := 80.0
const FORK_MARGIN := 1.2
const FOLLOW_GAP := 6.5
const BRAKING := 7.0
## Room on each side of a line imposed by the circuit.
const LANE_ROOM := 0.8
## An obstacle matters this many seconds before reaching it.
const FORESIGHT := 4.0

var rivals: Rivals
## Preferred distance from the centre of the road.
var line := 0.0


func _choose_lane(speed: float, _in_loop: bool) -> Vector2:
	var room := track.half_widths[here.index] - EDGE
	if here.s > track.loop_start - LOOP_APPROACH and here.s < track.loop_end + 10.0:
		room = LOOP_ROOM
	var left := -room
	var right := room
	if track.fork_side != 0.0 and here.s > track.fork - FORK_APPROACH and here.s < track.fork + FORK_EXIT:
		# Everybody on the side of their branch, not to cross paths at the fork.
		if track.fork_side > 0.0:
			left = FORK_MARGIN
		else:
			right = -FORK_MARGIN
	var imposed := track.lane_at(here.s)
	if imposed >= 0.0:
		var middle := imposed if line >= 0.0 else -imposed
		left = middle - LANE_ROOM
		right = middle + LANE_ROOM
	var limit := _pace
	var threats: Array[Vector2] = [] # Lateral position and cost of each car in the way.
	var inverse := car.global_transform.affine_inverse()
	for other in rivals.cars:
		if other == car:
			continue
		var local := inverse * other.global_position
		var ahead := -local.z
		if ahead < -6.0 or ahead > 150.0 or absf(local.y) > 4.0:
			continue
		var lateral := rivals.lateral_of(other)
		if not rivals.same_route(track, other):
			lateral = here.lateral + local.x # Theirs is measured from another road.
		if ahead < 6.0:
			threats.append(Vector2(lateral, 20.0))
			if ahead < 3.0:
				continue
		var pace := other.linear_velocity.dot(-car.global_basis.z)
		var time := maxf(ahead - 5.0, 0.0) / maxf(speed - pace, 0.5)
		if time < FORESIGHT:
			threats.append(Vector2(lateral, 3.0 + 6.0 * (1.0 - time / FORESIGHT)))
		if absf(lateral - here.lateral) < CLEARANCE - 0.3:
			pace = maxf(pace, 0.0)
			limit = minf(limit, sqrt(pace * pace + 2.0 * BRAKING * maxf(ahead - FOLLOW_GAP, 0.0)))
	var best := 0.0
	var best_cost := INF
	for candidate: float in [clampf(line, left, right), left, lerpf(left, right, 0.25), (left + right) * 0.5, lerpf(left, right, 0.75), right]:
		var cost := absf(candidate - line) * 0.3 + absf(candidate - _lateral) * 0.5
		for threat in threats:
			if absf(threat.x - candidate) < CLEARANCE:
				cost += threat.y
		if cost < best_cost:
			best_cost = cost
			best = candidate
	return Vector2(best, limit)
