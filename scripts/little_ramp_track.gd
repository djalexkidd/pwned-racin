class_name LittleRampTrack
extends StuntCarTrack
## The first circuit of Stunt Car Racer. In lap order: long straight, banked turn, the ramp and its
## 140 m gap, banked turn, a step to jump up to, the hill, and a banked turn going down.

const RAMP_PACE := 45.5
const STEP_PACE := 54.0

var ramp := Vector2.ZERO
var step := Vector2.ZERO


func _init() -> void:
	super()
	id = Circuits.LITTLE_RAMP
	start_time = 70.0


func _joints() -> Array[float]:
	return LittleRampData.JOINTS


func _gap_joints() -> Array[Vector2i]:
	return [LittleRampData.RAMP, LittleRampData.STEP]


func _set_landmarks() -> void:
	ramp = gaps[0]
	step = gaps[1]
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
	signs = { ramp.x - 190.0: "BIG JUMP\n100 MPH", step.x - 60.0: "JUMP UP\n110 MPH +" }
