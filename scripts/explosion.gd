class_name Explosion
extends Node3D
## Blows up a vehicle in the replay: a low-poly fireball, flying wreckage, then
## flames and smoke that keep rising from the wreck. The replay drives it by
## hand, so that it always follows the picture.

enum Kind { BLAST, FLAME, SMOKE, DEBRIS }

const MAX_BLOBS := 260
const BLAST_BLOBS := 42
const BLAST_SMOKE := 16
const DEBRIS_COUNT := 38
const FLAME_RATE := 70.0 # Per second.
const SMOKE_RATE := 11.0
const FLAME_CARRY := 0.75 # Share of the wreck's speed given to its flames.
const GRAVITY := 7.0 # Lighter than real: the replay is in slow motion.
const LIGHT_ENERGY := 9.0
const FIRE_LIGHT_ENERGY := 2.2
const SMOKE_COLOR := Color("37332f")
const DEBRIS_COLORS: Array[Color] = [Color("d01818"), Color("881010"), Color("20242c"), Color("141414"), Color("b8b8bc")]

class Particle:
	var kind: Kind
	var position: Vector3
	var velocity: Vector3
	var axis: Vector3
	var angle: float
	var spin: float
	var size: float
	var age := 0.0
	var life: float
	var color: Color

var active := false

var _particles: Array[Particle] = []
var _blobs: MultiMeshInstance3D
var _shards: MultiMeshInstance3D
var _light := OmniLight3D.new()
var _heat := Gradient.new()
var _time := 0.0
var _flames_due := 0.0
var _smoke_due := 0.0
var _wreck_at := Vector3.ZERO
var _wreck_velocity := Vector3.ZERO
var _ground := Plane(Vector3.UP, 0.0)


func _init() -> void:
	name = "Explosion"
	visible = false
	_heat.offsets = PackedFloat32Array([0.0, 0.15, 0.4, 0.7, 1.0])
	_heat.colors = PackedColorArray([Color("fffbd0"), Color("ffdc3c"), Color("ff8a14"), Color("d83208"), Color("4a1c10")])
	var fire := StandardMaterial3D.new()
	fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire.vertex_color_use_as_albedo = true
	fire.vertex_color_is_srgb = true
	_blobs = _add_multimesh(_blob_mesh(), MAX_BLOBS)
	_blobs.material_override = fire
	_blobs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shard := MeshBuilder.new()
	shard.box(Vector3.ZERO, Vector3(1.0, 0.22, 0.7), Color.WHITE, Vector4(0.3, 0.0, 0.0, 0.35))
	_shards = _add_multimesh(shard.build_mesh(), DEBRIS_COUNT)
	_light.light_color = Color("ff9a3c")
	_light.omni_range = 28.0
	add_child(_light)


func _add_multimesh(mesh: Mesh, count: int) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = count
	multimesh.visible_instance_count = 0
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	# The particles roam freely around the node.
	instance.custom_aabb = AABB(Vector3.ONE * -80.0, Vector3.ONE * 160.0)
	add_child(instance)
	return instance


## Icosahedron with slightly different facets, readable without any lighting.
static func _blob_mesh() -> Mesh:
	var m := MeshBuilder.new()
	var top := Vector3.UP
	var bottom := Vector3.DOWN
	var y := 1.0 / sqrt(5.0)
	var r := 2.0 * y
	for i in 5:
		var a := Vector3(r, y, 0).rotated(Vector3.UP, TAU * i / 5.0)
		var b := Vector3(r, y, 0).rotated(Vector3.UP, TAU * (i + 1) / 5.0)
		var c := Vector3(r, -y, 0).rotated(Vector3.UP, TAU * (i + 0.5) / 5.0)
		var d := Vector3(r, -y, 0).rotated(Vector3.UP, TAU * (i + 1.5) / 5.0)
		m.tri(top, a, b, _facet(i))
		m.tri(a, c, b, _facet(i + 2))
		m.tri(b, c, d, _facet(i + 4))
		m.tri(bottom, d, c, _facet(i + 1))
	return m.build_mesh()


static func _facet(i: int) -> Color:
	var shade: float = [1.0, 0.86, 0.94, 0.78, 0.9][i % 5]
	return Color(shade, shade, shade)


## `drift` is the speed the wreck gives to the fireball, `ground` where wreckage lands.
func start(at: Transform3D, drift: Vector3, ground: Plane) -> void:
	reset()
	active = true
	visible = true
	global_position = at.origin
	_ground = ground
	_wreck_at = at.origin
	_wreck_velocity = drift
	for i in BLAST_BLOBS:
		var direction := _random_direction()
		var p := _spawn(Kind.BLAST, at.origin + direction * randf_range(0.2, 1.2), randf_range(0.7, 1.7), randf_range(0.7, 1.6))
		p.velocity = direction * randf_range(2.0, 9.0) + drift * 0.6
	for i in BLAST_SMOKE:
		var direction := _random_direction()
		var p := _spawn(Kind.SMOKE, at.origin + direction * 1.2, randf_range(0.9, 1.7), randf_range(2.2, 3.6))
		p.velocity = direction * randf_range(1.5, 4.0) + Vector3.UP * 2.0 + drift * 0.5
	for i in DEBRIS_COUNT:
		var direction := _random_direction()
		var p := _spawn(Kind.DEBRIS, at.origin + direction * 0.8, randf_range(0.2, 0.75), INF)
		p.velocity = direction * randf_range(4.0, 12.0) + Vector3.UP * randf_range(1.0, 5.0) + drift * 0.8
		p.spin = randf_range(-14.0, 14.0)
		p.color = DEBRIS_COLORS[i % DEBRIS_COLORS.size()]


func reset() -> void:
	active = false
	visible = false
	_particles.clear()
	_time = 0.0
	_flames_due = 0.0
	_smoke_due = 0.0


## `wreck` is where the burning vehicle is now.
func advance(delta: float, wreck: Transform3D) -> void:
	if not active:
		return
	_time += delta
	if delta > 0.0:
		_wreck_velocity = (wreck.origin - _wreck_at) / delta
	_wreck_at = wreck.origin
	_burn(delta, wreck)
	for i in range(_particles.size() - 1, -1, -1):
		var p := _particles[i]
		p.age += delta
		if p.age >= p.life:
			_particles.remove_at(i)
		else:
			_move(p, delta)
	_draw_particles()
	_light.global_position = wreck.origin + Vector3.UP * 2.0
	_light.light_energy = LIGHT_ENERGY * exp(-_time * 3.0) + FIRE_LIGHT_ENERGY * randf_range(0.75, 1.0)


func _burn(delta: float, wreck: Transform3D) -> void:
	_flames_due += delta * FLAME_RATE
	while _flames_due >= 1.0:
		_flames_due -= 1.0
		var p := _spawn(Kind.FLAME, _on_wreck(wreck), randf_range(0.45, 1.0), randf_range(0.45, 0.95))
		p.velocity = Vector3(randf_range(-0.5, 0.5), randf_range(1.8, 3.8), randf_range(-0.5, 0.5)) + _wreck_velocity * FLAME_CARRY
	_smoke_due += delta * SMOKE_RATE
	while _smoke_due >= 1.0:
		_smoke_due -= 1.0
		var p := _spawn(Kind.SMOKE, _on_wreck(wreck) + Vector3.UP * 1.3, randf_range(0.5, 1.0), randf_range(1.8, 3.0))
		p.velocity = Vector3(randf_range(-0.4, 0.4), randf_range(2.4, 3.8), randf_range(-0.4, 0.4)) + _wreck_velocity * FLAME_CARRY


func _on_wreck(wreck: Transform3D) -> Vector3:
	return wreck * Vector3(randf_range(-0.7, 0.7), randf_range(0.1, 0.5), randf_range(-1.8, 1.7))


func _spawn(kind: Kind, at: Vector3, size: float, life: float) -> Particle:
	var p := Particle.new()
	p.kind = kind
	p.position = at
	p.size = size
	p.life = life
	p.axis = _random_direction()
	p.angle = randf() * TAU
	p.spin = randf_range(-2.0, 2.0)
	p.color = SMOKE_COLOR.lightened(randf_range(0.0, 0.16))
	_particles.append(p)
	return p


func _move(p: Particle, delta: float) -> void:
	p.angle += p.spin * delta
	if p.kind == Kind.DEBRIS:
		p.velocity.y -= GRAVITY * delta
	elif p.kind != Kind.FLAME:
		# The blast is braked by the air, then hot gas rises.
		p.velocity = p.velocity.lerp(Vector3.UP * 2.2, 1.0 - exp(-2.6 * delta))
	p.position += p.velocity * delta
	if p.kind == Kind.DEBRIS and _ground.distance_to(p.position) < 0.08:
		p.position = _ground.project(p.position) + _ground.normal * 0.08
		if p.velocity.dot(_ground.normal) < 0.0:
			p.velocity = p.velocity.bounce(_ground.normal) * 0.4
			p.spin *= 0.4


func _draw_particles() -> void:
	var blobs := 0
	var shards := 0
	for p in _particles:
		var u := p.age / p.life
		var scale_now := p.size
		var color := p.color
		match p.kind:
			Kind.BLAST:
				scale_now *= minf(0.35 + p.age * 7.0, 1.0) * sqrt(1.0 - u)
				color = _heat.sample(u)
			Kind.FLAME:
				scale_now *= minf(0.4 + u * 4.0, 1.0) * (1.0 - u)
				color = _heat.sample(0.12 + u * 0.75)
			Kind.SMOKE:
				scale_now *= (0.4 + u * 1.3) * minf((1.0 - u) * 3.0, 1.0)
		var pose := Basis(p.axis, p.angle).scaled(Vector3.ONE * maxf(scale_now, 0.001))
		var at := Transform3D(pose, p.position - global_position)
		if p.kind == Kind.DEBRIS:
			_shards.multimesh.set_instance_transform(shards, at)
			_shards.multimesh.set_instance_color(shards, color)
			shards += 1
		elif blobs < MAX_BLOBS:
			_blobs.multimesh.set_instance_transform(blobs, at)
			_blobs.multimesh.set_instance_color(blobs, color)
			blobs += 1
	_blobs.multimesh.visible_instance_count = blobs
	_shards.multimesh.visible_instance_count = shards


## Anywhere in the upper half: the ground is right below.
static func _random_direction() -> Vector3:
	var direction := Vector3(randfn(0.0, 1.0), absf(randfn(0.0, 1.0)), randfn(0.0, 1.0))
	return direction.normalized() if direction.length_squared() > 0.0001 else Vector3.UP
