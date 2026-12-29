extends SceneTree
## Hardware check: prints the wheel state, then applies one short, gentle push
## to the right and reports which way the wheel moved.
## Run: godot --headless --path . --script tests/wheel_check.gd


func _init() -> void:
	if not ClassDB.class_exists(&"RacingWheel"):
		print("extension not loaded")
		quit(1)
		return
	var wheel: RefCounted = ClassDB.instantiate(&"RacingWheel")
	if not wheel.open():
		print("no wheel found")
		quit(1)
		return
	_dump(wheel, "initial")
	var before: float = wheel.get_axis(0)
	for i in 25:
		wheel.set_force(0.22)
		OS.delay_msec(10)
	wheel.set_force(0.0)
	wheel.poll()
	var after: float = wheel.get_axis(0)
	OS.delay_msec(300)
	_dump(wheel, "after push")
	print("moved %+.4f (positive = right)" % (after - before))
	wheel.close()
	quit()


func _dump(wheel: RefCounted, label: String) -> void:
	wheel.poll()
	print("%s: report=%s steer=%.4f clutch=%.2f gas=%.2f brake=%.2f" % [label, wheel.has_report(),
			wheel.get_axis(0), wheel.get_axis(1), wheel.get_axis(2), wheel.get_axis(5)])
