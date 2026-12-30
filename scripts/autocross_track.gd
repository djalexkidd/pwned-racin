class_name AutocrossTrack
extends Track
## The AUTOCROSS TRACK of Race Drivin' at full scale, from the joints of AutocrossData: a short, flat and
## twisty lap, without traffic.

## Reach of the smoothing, in samples on each side, applied twice. The turns are tight: not too much.
const PLAN_REACH := 4
const WIDTH_REACH := 2

const START := Vector2(-107.4, 65.5)
const CHECKPOINT := Vector2(37.3, -103.6)


func _init(backwards := false) -> void:
	super(backwards)
	id = Circuits.AUTOCROSS
	start_time = 38.0
	aerial_center = Vector3(0, 0, 10)
	aerial_distance = 480.0
	traffic_count = 0


func _build_centreline() -> void:
	var stride := AutocrossData.STRIDE
	var samples: Array[PackedFloat32Array] = [[], [], [], [], []] # x, height, z, half width, banking.
	_sample_joints(samples, AutocrossData.JOINTS + AutocrossData.JOINTS.slice(0, stride), stride)
	for channel: int in [0, 2]:
		samples[channel] = _smooth(samples[channel], PLAN_REACH, [])
	samples[3] = _smooth(samples[3], WIDTH_REACH, [])
	count = samples[0].size()
	for i in count:
		var before := posmod(i - 1, count)
		var after := (i + 1) % count
		var tangent := Vector3(samples[0][after] - samples[0][before], 0, samples[2][after] - samples[2][before]).normalized()
		_add_frame(Vector3(samples[0][i], 0, samples[2][i]), tangent, Vector3.UP, samples[3][i])
	for i in count:
		distances.append(length)
		length += positions[i].distance_to(positions[(i + 1) % count])
	start_distance = _distance_of(START)
	checkpoints = [_distance_of(CHECKPOINT)]
	extensions = [16.0, 22.0]


func _set_reverse_landmarks() -> void:
	checkpoints = [other_way(checkpoints[0])]
	extensions = [22.0, 16.0]


func _mark_structure() -> void:
	flags.resize(count)


func _build_traffic_path() -> void:
	pass


func _build_roads(mesh: MeshBuilder) -> void:
	for i in count:
		_road_segment(mesh, i, (i + 1) % count)
	_start_line(mesh, 0.0)
	_start_line(mesh, start_distance)
