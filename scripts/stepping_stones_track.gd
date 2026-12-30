class_name SteppingStonesTrack
extends StuntCarTrack
## The second circuit of Stunt Car Racer, 30 to 100 m above the ground. In lap order: a small jump,
## banked turn, a climb with a pit at its top, a banked turn going down to the stepping stones (four
## gaps of 68 m between dips in the road), a banked turn going up, the high hill, and a banked turn.

## The stones come one after the other, without room to settle or to gain speed: with a little less
## gravity than on LITTLE RAMP and a car that flies straight, 160 to 190 km/h clears them all.
const STONES_GRAVITY := 0.3
const STEADINESS := 4.0

const HOP_PACE := 45.0
const SUMMIT_PACE := 44.0
const STONES_PACE := 48.5
const REVERSE_SUMMIT_PACE := 47.0

## The gaps, as (piece, joint) of the original on both sides.
const EDGES: Array[Vector4i] = [
	Vector4i(46, 6, 47, 4), Vector4i(5, 2, 5, 5),
	Vector4i(16, 0, 16, 8), Vector4i(18, 0, 18, 8), Vector4i(20, 0, 20, 8), Vector4i(22, 0, 22, 8),
]


func _init(backwards := false) -> void:
	super(backwards)
	id = Circuits.STEPPING_STONES
	start_time = 80.0
	air_gravity = STONES_GRAVITY
	air_steadiness = STEADINESS
	aerial_distance = 1750.0


func _joints() -> Array[float]:
	return SteppingStonesData.JOINTS


func _gap_joints() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for edge in EDGES:
		out.append(Vector2i(SteppingStonesData.PIECES[edge.x] + edge.y, SteppingStonesData.PIECES[edge.z] + edge.w))
	return out


func _at_piece(piece: int) -> float:
	return _at_joint(SteppingStonesData.PIECES[piece])


func _set_landmarks() -> void:
	checkpoints = [_at_piece(8), _at_piece(23) + 30.0]
	extensions = [25.0, 25.0, 35.0]
	respawn_zones = [
		Vector2(5.0, _at_piece(48)),
		Vector2(_at_piece(52) - 20.0, _at_piece(8)),
		Vector2(_at_piece(10) - 10.0, _at_piece(24) - 20.0),
		Vector2(_at_piece(24) - 20.0, _at_piece(28)),
		Vector2(_at_piece(38) - 20.0, _at_piece(42)),
	]
	pace_zones = [
		Vector3(gaps[0].x - 60.0, gaps[0].y, HOP_PACE),
		Vector3(_at_piece(3), gaps[1].y, SUMMIT_PACE),
		Vector3(_at_piece(14), gaps[5].y, STONES_PACE),
	]
	signs = {
		gaps[0].x - 110.0: "JUMP\n85 MPH +", _at_piece(2): "PIT AHEAD\n100 MPH",
		_at_piece(14): "4 JUMPS\n110 MPH",
	}


func _reverse_ramps() -> Dictionary:
	return { 0: 0.9, 1: 0.9, 5: 0.65 }


## The high hill, the four stones, the summit, then the small jump just before the finish.
func _set_reverse_landmarks() -> void:
	checkpoints = [gaps[3].y + 130.0, gaps[4].y + 500.0]
	extensions = [29.0, 18.0, 38.0]
	respawn_zones = [
		Vector2(gaps[0].x - 420.0, gaps[3].y + 100.0),
		Vector2(gaps[4].x - 420.0, gaps[4].y + 400.0),
		Vector2(gaps[5].x - 420.0, gaps[5].y + 60.0),
	]
	pace_zones = [
		Vector3(gaps[0].x - 250.0, gaps[3].y + 70.0, STONES_PACE),
		Vector3(gaps[4].x - 300.0, gaps[4].y, REVERSE_SUMMIT_PACE),
		Vector3(gaps[5].x - 200.0, gaps[5].y, REVERSE_SUMMIT_PACE),
	]
	hop_zones = [Vector2(gaps[0].x - 60.0, gaps[3].y + 30.0)]
	speed_zones = [Vector3(gaps[4].y + 20.0, gaps[4].y + 420.0, 34.0)]
	signs = {
		gaps[0].x - 190.0: "4 JUMPS\n110 MPH", gaps[4].x - 150.0: "PIT AHEAD\n100 MPH",
		gaps[5].x - 150.0: "JUMP\n100 MPH +",
	}
