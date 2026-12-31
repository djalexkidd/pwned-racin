class_name WebWheel
extends RefCounted
## Same methods as the RacingWheel extension, for the Web build: web_wheel.js talks to the wheel
## through WebHID. The browser only gives access to a wheel the user has picked once, see request().

const SCRIPT_PATH := "res://scripts/web_wheel.js"

var _js: JavaScriptObject
var _buttons := 0


## Only Chromium browsers have WebHID, and only on https or localhost.
static func supported() -> bool:
	# eval() turns a JavaScript boolean into an int.
	return OS.has_feature("web") and bool(JavaScriptBridge.eval("'hid' in navigator", true))


func _init() -> void:
	JavaScriptBridge.eval(FileAccess.get_file_as_string(SCRIPT_PATH), true)
	_js = JavaScriptBridge.get_interface("racingWheel")


## Opens the browser's list of wheels. Has to follow a key press or a click.
func request() -> void:
	_js.request()


## The wheel opens in the background: true once it is ready.
func open() -> bool:
	return _js != null and _js.connected


func close() -> void:
	_js.close()


func poll() -> bool:
	_buttons = int(_js.buttons)
	return _js.connected


func get_axis(code: int) -> float:
	return float(_js["axis%d" % code])


func get_hat(code: int) -> int:
	return int(_js.hatX if code == Controls.HAT_X else _js.hatY)


func get_button(index: int) -> bool:
	return _buttons >> index & 1 == 1


func has_report() -> bool:
	return _js.hasReport


func set_force(force: float) -> void:
	_js.setForce(force)


func set_vibration(channel: int, frequency: float, amplitude: float) -> void:
	_js.setVibration(channel, frequency, amplitude)


func set_damping(amount: float) -> void:
	_js.setDamping(amount)


func release() -> void:
	_js.release()


func set_leds(count: int) -> void:
	_js.setLeds(count)


func get_product() -> int:
	return int(_js.product)


func get_travel() -> float:
	return float(_js.travel)
