class_name WebPhone
extends RefCounted
## The game in the browser of a phone or a tablet: web_phone.js gives what Godot does not.

const SCRIPT_PATH := "res://scripts/web_phone.js"

var _js: JavaScriptObject


## A finger is the main pointer: false on a laptop with a touch screen.
static func present() -> bool:
	return OS.has_feature("web") and bool(JavaScriptBridge.eval("matchMedia('(pointer: coarse)').matches", true))


func _init() -> void:
	JavaScriptBridge.eval(FileAccess.get_file_as_string(SCRIPT_PATH), true)
	_js = JavaScriptBridge.get_interface("webPhone")


## Zero until the sensor is allowed and answers.
func gravity() -> Vector3:
	_js.watch()
	return Vector3(float(_js.x), float(_js.y), float(_js.z))
