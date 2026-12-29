extends "res://tests/little_ramp_test.gd"
## The checks of little_ramp_test on STEPPING STONES, whose four last gaps follow each other.
## Run: godot --headless --fixed-fps 60 --path . --script tests/stepping_stones_test.gd -- --no-wheel


func _circuit() -> String:
	return Circuits.STEPPING_STONES


func _pits() -> Array[float]:
	return [25.6, 66.93, 9.6, 9.6, 9.6, 9.6]


func _dimensions() -> void:
	var low := INF
	var high := -INF
	for p in track.positions:
		low = minf(low, p.y)
		high = maxf(high, p.y)
	_check("lap of %.0f m" % track.length, absf(track.length - 3937.0) < 10.0)
	_check("road from %.1f to %.1f m high" % [low, high], absf(low - 29.8) < 0.3 and absf(high - 98.4) < 0.3)
	for i in range(2, 6):
		var gap := track.gaps[i]
		_check("stone gap of %.0f m, level" % (gap.y - gap.x), absf(gap.y - gap.x - 68.3) < 0.2
				and absf(track.frame_at(gap.x).origin.y - 31.47) < 0.1 and absf(track.frame_at(gap.y).origin.y - 31.47) < 0.1)
