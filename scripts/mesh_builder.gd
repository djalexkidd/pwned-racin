class_name MeshBuilder
extends RefCounted
## Accumulates flat-shaded, single-colour polygons into one low-poly mesh.

static var _material: StandardMaterial3D

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
## Applied to everything added from now on.
var xform := Transform3D.IDENTITY


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.vertex_color_is_srgb = true
		_material.roughness = 1.0
		_material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return _material


## Adds a triangle, counter-clockwise when seen from its visible side.
func tri(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	a = xform * a
	b = xform * b
	c = xform * c
	var normal := (b - a).cross(c - a).normalized()
	# Godot's front faces are clockwise, so swap the last two vertices.
	vertices.append_array([a, c, b])
	normals.append_array([normal, normal, normal])
	colors.append_array([color, color, color])


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	tri(a, b, c, color)
	tri(a, c, d, color)


## Axis-aligned box whose top face may be shrunk or shifted to make wedges and cabins.
## `inset` is (left, right, front, back), front being -Z.
func box(center: Vector3, size: Vector3, color: Color, inset := Vector4.ZERO, top_color := Color.TRANSPARENT) -> void:
	var lo := center - size * 0.5
	var hi := center + size * 0.5
	var b0 := Vector3(lo.x, lo.y, lo.z)
	var b1 := Vector3(hi.x, lo.y, lo.z)
	var b2 := Vector3(hi.x, lo.y, hi.z)
	var b3 := Vector3(lo.x, lo.y, hi.z)
	var t0 := Vector3(lo.x + inset.x, hi.y, lo.z + inset.z)
	var t1 := Vector3(hi.x - inset.y, hi.y, lo.z + inset.z)
	var t2 := Vector3(hi.x - inset.y, hi.y, hi.z - inset.w)
	var t3 := Vector3(lo.x + inset.x, hi.y, hi.z - inset.w)
	quad(t3, t2, t1, t0, top_color if top_color.a > 0.0 else color)
	quad(b0, b1, b2, b3, color)
	quad(b1, b0, t0, t1, color) # front
	quad(b3, b2, t2, t3, color) # back
	quad(b0, b3, t3, t0, color) # left
	quad(b2, b1, t1, t2, color) # right


## Vertical cylinder or cone frustum standing on `base`.
func cylinder(base: Vector3, bottom_radius: float, top_radius: float, height: float, sides: int, color: Color) -> void:
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := Vector3(cos(a0), 0, -sin(a0))
		var d1 := Vector3(cos(a1), 0, -sin(a1))
		var top := base + Vector3.UP * height
		if top_radius > 0.0:
			quad(base + d0 * bottom_radius, base + d1 * bottom_radius, top + d1 * top_radius, top + d0 * top_radius, color)
			tri(top, top + d0 * top_radius, top + d1 * top_radius, color)
		else:
			tri(base + d0 * bottom_radius, base + d1 * bottom_radius, top, color)
		tri(base, base + d1 * bottom_radius, base + d0 * bottom_radius, color)


func build_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material())
	return mesh


func build_instance() -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = build_mesh()
	return instance
