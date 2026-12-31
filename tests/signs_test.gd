extends SceneTree
## Checks that the speeds on the road signs of every circuit follow the unit chosen in the options.
## Run: godot --headless --fixed-fps 60 --path . --script tests/signs_test.gd -- --no-wheel

const EXPECTED := {
	"JUMP\nSLOW 35": "JUMP\nSLOW 55", "LOOP\n70 MPH +": "LOOP\n115 KM/H +", "OPEN BRIDGE\n50 MPH": "OPEN BRIDGE\n80 KM/H",
	"LAUNCH HILL\n65-105 MPH": "LAUNCH HILL\n105-170 KM/H", "4 JUMPS\n110 MPH": "4 JUMPS\n175 KM/H",
	"JUMP UP\n110 MPH +": "JUMP UP\n180 KM/H +", "BANKED\nTURN": "BANKED\nTURN",
}

var main: Main
var failures := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	main.settings.metric = false
	main.hall.persistent = false
	root.add_child(main)
	_run()


func _run() -> void:
	await physics_frame
	var seen := {}
	for id in Circuits.all():
		main.load_circuit(id) # In the unit left by the previous circuit.
		for i in 2:
			var boards := main.scenery._boards
			var right := true
			for label: Label3D in boards:
				var text: String = boards[label]
				seen[text] = true
				right = right and label.text.contains("KM/H") == (main.settings.metric and text.contains("MPH"))
				right = right and label.text.contains("MPH") == (not main.settings.metric and text.contains("MPH"))
				if EXPECTED.has(text):
					right = right and label.text == (EXPECTED[text] if main.settings.metric else text)
				var width := label.pixel_size * Scenery.FONT.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, label.font_size).x
				right = right and width > 0.5 and width < 3.8 # Of the board.
				print("     %s (%.2f m wide, %.2f high)" % [label.text.replace("\n", " / "), width, label.pixel_size * label.font_size])
			_check("%s: signs in %s" % [id, "km/h" if main.settings.metric else "mph"], right)
			if i == 0:
				main._change_option(&"speed", 1)
	_check("all the expected signs were met", seen.has_all(EXPECTED.keys()))
	print("FAILURES: %d" % failures)
	quit(failures)


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	failures += 0 if ok else 1
