extends SceneTree
## Checks the pedals, buttons and rotation of each wheel layout with a simulated wheel.
## Run: godot --headless --fixed-fps 60 --path . --script tests/wheel_layout_test.gd -- --no-wheel

## Stands for the RacingWheel extension.
class FakeWheel extends RefCounted:
	var product := 0
	var travel := 900.0
	var axes := { 0: 0.5 }
	var buttons := {}
	func open() -> bool: return true
	func close() -> void: pass
	func poll() -> bool: return true
	func has_report() -> bool: return true
	func get_axis(axis: int) -> float: return axes.get(axis, 1.0)
	func get_hat(_axis: int) -> int: return 0
	func get_button(index: int) -> bool: return buttons.has(index)
	func get_product() -> int: return product
	func get_travel() -> float: return travel
	func release() -> void: pass

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var wheel := FakeWheel.new()
	var g29 := await _controls(wheel, 0x046dc24f, 900.0)
	_check("G29: full lock at the chosen rotation", is_equal_approx(g29.steering_range(), 360.0))
	_check("G29: assumes a lever", g29.has_shifter)
	await _pedals(g29, wheel, "G29", 2, 5)
	wheel.axes[1] = 0.0
	await _ticks()
	_check("G29: clutch pedal", g29.clutch > 0.95)
	wheel.axes.erase(1)
	await _button(g29, wheel, "G29", 23, [&"accept", &"ignition"])
	await _button(g29, wheel, "G29", 4, [&"shift_up"])
	wheel.buttons = { 13: true }
	await _ticks()
	_check("G29: second gear", g29.shifter_gear == 2)
	wheel.buttons = {}
	g29.free()

	var sidewinder := await _controls(wheel, 0x045e0034, 240.0)
	_check("SideWinder: full lock at the end of its travel", is_equal_approx(sidewinder.steering_range(), 240.0))
	_check("SideWinder: no lever", not sidewinder.has_shifter)
	wheel.axes[0] = 1.0
	await _ticks()
	_check("SideWinder: turned right", is_equal_approx(sidewinder.steer, 1.0) and is_equal_approx(sidewinder.wheel_degrees, 120.0) and is_zero_approx(sidewinder.overturn))
	wheel.axes[0] = 0.5
	await _pedals(sidewinder, wheel, "SideWinder", 1, 5)
	_check("SideWinder: clutch up", is_zero_approx(sidewinder.clutch))
	await _button(sidewinder, wheel, "SideWinder", 0, [&"accept", &"ignition"])
	await _button(sidewinder, wheel, "SideWinder", 3, [&"camera", &"up"])
	await _button(sidewinder, wheel, "SideWinder", 7, [&"shift_up", &"right"])
	wheel.buttons = { 4: true }
	await _ticks(30)
	_check("SideWinder: clutch button", sidewinder.clutch > 0.95)
	sidewinder.free()
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func _controls(wheel: FakeWheel, product: int, travel: float) -> Controls:
	wheel.product = product
	wheel.travel = travel
	var controls := Controls.new()
	controls.settings = Settings.new()
	controls.settings.persistent = false
	root.add_child(controls)
	controls._wheel = wheel
	controls._connect_wheel()
	await _ticks()
	return controls


func _pedals(controls: Controls, wheel: FakeWheel, label: String, gas: int, brake: int) -> void:
	_check(label + ": pedals at rest", is_zero_approx(controls.throttle) and is_zero_approx(controls.brake))
	wheel.axes[gas] = 0.0
	await _ticks()
	_check(label + ": gas", controls.throttle > 0.95 and is_zero_approx(controls.brake))
	wheel.axes.erase(gas)
	wheel.axes[brake] = 0.0
	await _ticks()
	_check(label + ": brake", controls.brake > 0.95 and is_zero_approx(controls.throttle))
	wheel.axes.erase(brake)
	await _ticks()


func _button(controls: Controls, wheel: FakeWheel, label: String, button: int, actions: Array) -> void:
	controls.flush()
	wheel.buttons = { button: true }
	await _ticks()
	wheel.buttons = {}
	_check("%s: button %d" % [label, button], actions.all(controls.take) and controls._pressed.is_empty())
	await _ticks()


func _ticks(count := 3) -> void:
	for i in count:
		await physics_frame


func _check(label: String, passed: bool) -> void:
	print("%s  %s" % ["ok  " if passed else "FAIL", label])
	if not passed:
		failures += 1
