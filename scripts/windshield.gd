class_name Windshield
extends Control
## Cracked glass over the driver's view after a crash. A new random pattern
## spreads from an impact point: jagged rays, broken rings and frosted shards.

const RAYS := 17
const STEPS := 9
const SPREAD_TIME := 0.16
const GLASS := Color(0.93, 0.97, 1.0)

var _center := Vector2.ZERO # In fractions of the view.
var _rays: Array[PackedVector2Array] = [] # In view heights, from the centre.
var _rings: Array[Vector2i] = [] # (ray, step) of each cracked ring segment.
var _shards: Array[Vector3] = [] # (ray, step, opacity) of each frosted cell.
var _branches: Array[PackedVector2Array] = []
var _age := 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func shatter() -> void:
	_center = Vector2(randf_range(0.32, 0.68), randf_range(0.38, 0.6))
	_rays.clear()
	_rings.clear()
	_shards.clear()
	_branches.clear()
	_age = 0.0
	for i in RAYS:
		var angle := TAU * (i + randf_range(-0.32, 0.32)) / RAYS
		var ray := PackedVector2Array([Vector2.ZERO])
		var radius := 0.0
		for k in STEPS:
			# Cells grow away from the impact, reaching past the screen corners.
			radius += 0.028 * pow(1.55, k) * randf_range(0.8, 1.2)
			angle += randf_range(-0.07, 0.07)
			ray.append(Vector2.from_angle(angle) * radius)
			if k > 2 and randf() < 0.4:
				var tip := ray[-1] + Vector2.from_angle(angle + randf_range(0.35, 0.8) * [-1, 1].pick_random()) * radius * randf_range(0.2, 0.5)
				_branches.append(PackedVector2Array([ray[-1], ray[-1].lerp(tip, 0.5) + Vector2(randf_range(-0.01, 0.01), randf_range(-0.01, 0.01)), tip]))
		_rays.append(ray)
	for i in RAYS:
		for k in range(1, STEPS):
			if randf() < 0.85 - k * 0.09:
				_rings.append(Vector2i(i, k))
			if randf() < 0.6 - k * 0.055:
				_shards.append(Vector3(i, k, randf_range(0.05, 0.3)))
	visible = true


func _process(delta: float) -> void:
	if visible:
		_age += delta
		queue_redraw()


func _draw() -> void:
	var view := Vector2(size.x, size.y * (1.0 - Hud.HEIGHT_RATIO))
	var spread := clampf(_age / SPREAD_TIME, 0.0, 1.0)
	var reach := spread * STEPS
	draw_set_transform(_center * view, 0.0, Vector2.ONE * view.y)
	var pixel := 1.0 / view.y
	for shard in _shards:
		var i := int(shard.x)
		var k := int(shard.y)
		if k < reach:
			var next := _rays[(i + 1) % RAYS]
			# Plain triangles: jagged rays can make cells no polygon fill accepts.
			_triangle(_rays[i][k - 1], _rays[i][k], next[k], shard.z)
			if k > 1: # Both rays share the centre.
				_triangle(_rays[i][k - 1], next[k], next[k - 1], shard.z)
	for ring in _rings:
		if ring.y < reach:
			_crack(_rays[ring.x][ring.y], _rays[(ring.x + 1) % RAYS][ring.y], 1.6 * pixel)
	for branch in _branches:
		if spread >= 1.0:
			_crack(branch[0], branch[1], 1.5 * pixel)
			_crack(branch[1], branch[2], 1.1 * pixel)
	for ray in _rays:
		for k in mini(int(reach), STEPS):
			_crack(ray[k], ray[k + 1], lerpf(3.4, 1.4, float(k) / STEPS) * pixel)
	# Crushed glass at the point of impact.
	draw_circle(Vector2.ZERO, 0.02, Color(GLASS, 0.75))
	draw_circle(Vector2.ZERO, 0.009, Color(0.05, 0.06, 0.08))


func _triangle(a: Vector2, b: Vector2, c: Vector2, opacity: float) -> void:
	var color := Color(GLASS, opacity)
	draw_primitive(PackedVector2Array([a, b, c]), PackedColorArray([color, color, color]), PackedVector2Array())


## A bright edge with a dark one beside it, to be seen on sky and road alike.
func _crack(from: Vector2, to: Vector2, width: float) -> void:
	var shift := Vector2(width, width) * 0.9
	draw_line(from + shift, to + shift, Color(0.05, 0.07, 0.1, 0.55), width)
	draw_line(from, to, Color(GLASS, 0.9), width)
