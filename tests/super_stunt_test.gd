extends "res://tests/autocross_test.gd"
## The checks of autocross_test on the SUPER STUNT TRACK, and each stunt from its respawn point.
## Run: godot --headless --fixed-fps 60 --path . --script tests/super_stunt_test.gd -- --no-wheel


func _circuit() -> String:
	return Circuits.SUPER_STUNT


func _dimensions() -> void:
	var t := track as SuperStuntTrack
	var high := 0.0
	for p in t.positions:
		high = maxf(high, p.y)
	print("     length %.0f gap %s loop %.0f-%.0f split %s corkscrew %s launch %s tube %s" % [t.length, t.gap, t.loop_start, t.loop_end, t.split, t.corkscrew, t.launch, t.tube])
	_check("highest point at %.1f m" % high, absf(high - 94.2) < 1.0)
	_check("checkpoint at %.1f m, on the mountain" % t.frame_at(t.checkpoints[0]).origin.y, absf(t.frame_at(t.checkpoints[0]).origin.y - 60.96) < 0.5)
	_check("jump of %.1f m" % (t.gap.y - t.gap.x), absf(t.gap.y - t.gap.x - 38.2) < 0.5)
	_check("start %.0f m after the finish" % t.start_distance, absf(t.start_distance - 97.8) < 3.0)
	var crossing := t.frame_at(t.gap.y).origin
	var inside := absf(crossing.x - t.frame_at((t.split.x + t.split.y) * 0.5).origin.x) < 45.0
	_check("the jump goes through the loop", inside)


func _skipped(s: float) -> bool:
	var t := track as SuperStuntTrack
	return s > t.gap.x - 2.1 and s < t.gap.y or s > t.split.x - 3.0 and s < t.split.y or t._is_hollow(s + 2.0) or t._is_hollow(s)


func _more() -> void:
	var t := track as SuperStuntTrack
	var goals := {
		"jump": t.gap.y + 100.0, "loop": t.loop_end + 20.0, "corkscrew": t.corkscrew.y + 20.0,
		"launch hill": t.launch.y + 20.0, "tunnel": t.tube.y + 30.0,
	}
	for label: String in goals:
		var from := track.respawn_distance(goals[label] - 60.0)
		_check("%s from a standstill at %.0f m" % [label, from], await _drive(from, goals[label]))
	main.settings.circuit = Circuits.PWNED
	main.start_race()
	await _ticks(5)
	_check("normal flight on the first circuit", main.car.air_gravity == 1.0 and main.car.flight_up == Vector3.UP)
