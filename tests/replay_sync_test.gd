extends SceneTree
## Plays every "pwned" sound over a replay in real time and measures how far
## the shouted word is from the impact. Needs real time: do not use --fixed-fps.
## Run: godot --headless --path . --script tests/replay_sync_test.gd -- --no-wheel [--short]

const TOLERANCE := 0.06

var main: Main
var failures := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	root.add_child(main)
	_run()


func _run() -> void:
	await process_frame
	Engine.max_fps = 60
	main.start_race()
	main.autopilot_race = true
	while main.state != Main.State.RACING:
		await process_frame
	# --short leaves less footage than the announcer needs.
	await create_timer(1.0 if OS.get_cmdline_user_args().has("--short") else 6.0).timeout
	main.car._crash("TEST")
	while main.state != Main.State.REPLAY:
		await process_frame
	var sfx := main.sfx
	for i in Sfx.PWNED.size():
		sfx.stop_replay()
		sfx._pwned.stream = Sfx.PWNED[i]
		main.replay.start(Sfx.PWNED_WORD[i] + AudioServer.get_output_latency())
		await main.replay.impact
		var error := -sfx.time_to_pwned()
		var ok := sfx._pwned.playing and absf(error) < TOLERANCE
		failures += 0 if ok else 1
		print("%s pwned%d: word %+.0f ms from the impact" % ["ok  " if ok else "FAIL", i + 1, error * 1000.0])
	print("FAILURES: %d" % failures)
	quit(failures)
