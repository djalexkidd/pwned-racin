extends SceneTree
## Drives the autopilot around and saves screenshots of the landmarks, then
## crashes on purpose to capture the instant replay.
## Run: godot --fixed-fps 60 --path . --script tests/screenshots.gd -- --no-wheel --out=/some/dir [--crash]

var main: Main
var out := "user://"


func _initialize() -> void:
	seed(4)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			out = argument.trim_prefix("--out=")
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	root.add_child(main)
	_run()


func _run() -> void:
	await _wait(2.0)
	_shot("title")
	if OS.get_cmdline_user_args().has("--crash"):
		_crash()
	else:
		_tour()


func _tour() -> void:
	main.autopilot_race = true
	main.settings.chase_camera = false
	main.start_race()
	main.autopilot.skill = 0.85
	await _wait(1.5)
	_shot("countdown")
	var t := main.track
	var stops := [
		[40.0, "driver_start", false], [110.0, "chase_station", true], [t.jump_start - 35.0, "driver_jump", false],
		[t.jump_start + 20.0, "chase_jump", true], [t.bank_start + 100.0, "driver_bank", false],
		[t.bank_start + 170.0, "chase_bank", true], [t.bridge_start + 60.0, "chase_bridge", true],
		[t.loop_start - 70.0, "driver_loop", false], [t.loop_start + 25.0, "chase_loop", true],
		[t.loop_start + 45.0, "driver_loop_top", false], [t.loop_end + 20.0, "chase_after_loop", true],
	]
	for stop: Array in stops:
		main.time_left = 60.0
		main.settings.chase_camera = stop[2]
		if main.progress > stop[0]:
			continue
		while main.progress < stop[0]:
			main.time_left = 60.0
			await process_frame
		await _wait(0.05)
		_shot(stop[1])
	print("tour done")
	quit()


func _crash() -> void:
	var t := main.track
	main.autopilot_race = true
	main.start_race()
	await _wait(4.0)
	# Fly off the jump at full speed.
	main._place_car(t.jump_start - 170.0)
	main.progress = t.jump_start - 170.0
	main.autopilot.respect_jump = false
	main.settings.chase_camera = false
	while main.state == Main.State.RACING:
		await process_frame
		if main.progress > t.bank_end:
			print("no crash?")
			break
	await _wait(0.5)
	_shot("crash")
	while main.state == Main.State.CRASHED:
		await process_frame
	var begun := Engine.get_physics_frames()
	await _wait(4.0)
	_shot("replay")
	await _wait(1.9)
	_shot("replay_late")
	await _wait(1.0)
	_shot("replay_pwned")
	while main.state == Main.State.REPLAY:
		await process_frame
	print("replay lasted %.1f s, reason %s, respawn s=%.0f" % [(Engine.get_physics_frames() - begun) / 120.0, main.crash_reason, main.progress])
	quit()


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _shot(label: String) -> void:
	root.get_texture().get_image().save_png(out.path_join(label + ".png"))
