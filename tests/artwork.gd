extends SceneTree
## Draws the icons of the game and the cover of its page, with the models of the game. Needs a display.
## Run: godot --path . --script tests/artwork.gd -- --no-wheel --out=/some/dir

const SKY := Color("5c8ad0")
const GRASS := Color("3f9a2c")
const HILL := Color("5f8f62")
const HILL_FAR := Color("8fa6c4")
const ASPHALT := Color("4a4a50")
const EDGE := Color("e07818")
const LINE := Color("ffa020")
const HORIZON := -5.5
const COVER := Vector2i(630, 500)

var out := "user://"


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			out = argument.trim_prefix("--out=")
	_run()


func _run() -> void:
	await process_frame
	await _icons()
	await _cover()
	quit()


## Everything is drawn larger, then reduced: smoother than MSAA alone.
func _view(size: Vector2i, world: World3D = null) -> SubViewport:
	var view := SubViewport.new()
	view.size = size
	view.msaa_3d = Viewport.MSAA_8X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if world:
		view.world_3d = world
	else:
		view.own_world_3d = true
	root.add_child(view)
	return view


func _picture(view: SubViewport, size: Vector2i) -> Image:
	for i in 4:
		await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	image.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	return image


# -------------------------------------------------------------------- icons

func _icons() -> void:
	var view := _view(Vector2i(2048, 2048))
	view.transparent_bg = true
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c8d4f0")
	environment.ambient_light_energy = 0.6
	var holder := WorldEnvironment.new()
	holder.environment = environment
	view.add_child(holder)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 60, 0)
	sun.light_energy = 1.0
	view.add_child(sun)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(30, 7.0, 0)
	view.add_child(camera)
	camera.look_at(Vector3(0, 0.72, 0))
	camera.far = 200.0
	var car := VehicleModels.sports_car(VehicleModels.car_color(0))
	car.position.y = 0.23 + Car.WHEEL_RADIUS
	view.add_child(car)
	var ground := _ground()
	view.add_child(ground)

	# Plain icon: the car fills the width.
	camera.size = 4.9
	var icon := await _picture(view, Vector2i(512, 512))
	_round(icon, 0.18)
	icon.save_png(out.path_join("icon.png"))
	# Android cuts a circle of 66 % out of two layers.
	camera.size = 8.2
	car.visible = false
	(await _picture(view, Vector2i(432, 432))).save_png(out.path_join("icon_background.png"))
	car.visible = true
	ground.visible = false
	var layer := await _picture(view, Vector2i(432, 432))
	layer.save_png(out.path_join("icon_foreground.png"))
	# Themed icons only keep the opacity: the windows and the tyres are what is dark.
	for y in layer.get_height():
		for x in layer.get_width():
			var color := layer.get_pixel(x, y)
			layer.set_pixel(x, y, Color(1, 1, 1, color.a * smoothstep(0.2, 0.5, maxf(color.r, color.b))))
	layer.save_png(out.path_join("icon_monochrome.png"))
	view.queue_free()


func _ground() -> MeshInstance3D:
	var m := MeshBuilder.new()
	var strip := func(from: float, to: float, y: float, color: Color) -> void:
		m.quad(Vector3(from, y, 20), Vector3(from, y, -20), Vector3(to, y, -20), Vector3(to, y, 20), color)
	strip.call(3.0, HORIZON, -0.03, GRASS)
	strip.call(30.0, -2.7, -0.02, EDGE)
	strip.call(30.0, -2.2, -0.01, ASPHALT)
	for i in range(-5, 6): # Dashes of the middle of the road, in front of the car.
		m.quad(Vector3(4.6, 0, i * 2.6 + 1.6), Vector3(4.6, 0, i * 2.6 + 0.1), Vector3(3.3, 0, i * 2.6 + 0.1), Vector3(3.3, 0, i * 2.6 + 1.6), LINE)
	# Sky, then the hills in front of it, all facing the camera.
	m.quad(Vector3(-20, -30, 40), Vector3(-20, -30, -40), Vector3(-20, 60, -40), Vector3(-20, 60, 40), SKY)
	for hill: Array in [[1.4, 1.75, 2.3, HILL_FAR], [-1.9, 1.35, 2.0, HILL_FAR], [3.6, 1.2, 1.7, HILL], [-0.2, 0.75, 1.5, HILL], [-3.4, 1.0, 1.6, HILL]]:
		var x := HORIZON - (0.2 if hill[3] == HILL else 0.4)
		m.tri(Vector3(x, -0.2, hill[0] + hill[2]), Vector3(x, -0.2, hill[0] - hill[2]), Vector3(x, hill[1], hill[0]), hill[3])
	var instance := m.build_instance()
	# Flat colours, without the light.
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	instance.material_override = material
	return instance


func _round(image: Image, share: float) -> void:
	var size := image.get_width()
	var radius := size * share
	for y in size:
		for x in size:
			var at := Vector2(x + 0.5, y + 0.5)
			var corner := at.clamp(Vector2.ONE * radius, Vector2.ONE * (size - radius))
			var alpha := clampf(radius - at.distance_to(corner) + 0.5, 0.0, 1.0)
			if alpha < 1.0:
				var color := image.get_pixel(x, y)
				color.a *= alpha
				image.set_pixel(x, y, color)


# -------------------------------------------------------------------- cover

func _cover() -> void:
	var main: Main = load("res://scenes/main.tscn").instantiate()
	main.settings.persistent = false
	main.settings.circuit = Circuits.PWNED
	main.settings.chase_camera = true
	root.add_child(main)
	main.start_race()
	main.car.set_paint(VehicleModels.car_color(0))
	main.traffic.set_present(false)
	for i in 20:
		await physics_frame
	var t := main.track
	main._place_car(t.loop_start - 24.0)
	for i in 30:
		await physics_frame
	main._process(0.0)
	main.process_mode = Node.PROCESS_MODE_DISABLED
	main.car.visual.visible = true
	var car := main.car.render_transform()
	var forward := -car.basis.z
	var right := car.basis.x
	var view := _view(COVER * 3, root.world_3d)
	var camera := Camera3D.new()
	view.add_child(camera)
	camera.far = 3000.0
	# From behind, on the left of the car: the loop on one side, the car on the other.
	camera.fov = 64.0
	camera.position = car.origin - forward * 8.7 - right * 4.2 + Vector3.UP * 3.0
	camera.look_at(car.origin + forward * 24.0 + right * 1.6 + Vector3.UP * 6.0)
	(await _picture(view, COVER)).save_png(out.path_join("cover.png"))
	var layer := CanvasLayer.new()
	view.add_child(layer)
	var lines := ["PWNED", "RACIN'"]
	for i in lines.size():
		var label := Label.new()
		label.text = lines[i]
		label.add_theme_font_override("font", Hud.SERIF)
		label.add_theme_font_size_override("font_size", 72 * 3)
		label.add_theme_color_override("font_color", Hud.YELLOW)
		label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		label.add_theme_constant_override("shadow_offset_x", 9)
		label.add_theme_constant_override("shadow_offset_y", 9)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.position = Vector2(345, 28 + i * 68) * 3
		label.size = Vector2(275 * 3, 0)
		layer.add_child(label)
	(await _picture(view, COVER)).save_png(out.path_join("cover_title.png"))
