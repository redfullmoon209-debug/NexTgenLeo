extends Node3D

const SPEED := 5.0
const RUN_SPEED := 8.0
const JUMP_SPEED := 6.5
const GRAVITY := 18.0

var player: CharacterBody3D
var camera_pivot: Node3D
var camera: Camera3D
var joystick_vector := Vector2.ZERO
var joystick_finger := -1
var look_finger := -1
var joystick_origin := Vector2.ZERO
var look_previous := Vector2.ZERO
var jump_requested := false
var run_enabled := false
var yaw := 0.0
var pitch := -0.28
var hud: Control
var joystick_base: ColorRect
var joystick_knob: ColorRect
var jump_button: Button
var run_button: Button
var gameplay: Node
var auto_destination := Vector3.INF
var touches: Dictionary = {}
var pinch_distance := 0.0
var visual: Node3D
var dash_time := 0.0
var fly_enabled := false
var mouse_look_button := 0
var mouse_joystick := false
var held_keys: Dictionary = {}
var click_destination := Vector3.INF
var mouse_click_start := Vector2.INF
var mouse_click_double := false
var last_mob_click := -1
var last_mob_click_time := -1000

func _ready() -> void:
	_make_world()
	_make_player()
	_make_hud()
	get_viewport().size_changed.connect(_layout_touch_ui)
	gameplay = load("res://scripts/gameplay.gd").new()
	gameplay.world = self
	add_child(gameplay)
	var fantasy_skin: Node = load("res://scripts/fantasy_ui_theme.gd").new()
	add_child(fantasy_skin)
	# Isolated Settings Rich Menu; other HUD and gameplay systems remain unchanged.
	var settings_menu: Node = load("res://scripts/settings_rich_menu.gd").new()
	settings_menu.set("gameplay", gameplay)
	add_child(settings_menu)
	# Buttons 3-8: reusable isolated gold menus; GM and Settings retain their original systems.
	var primary_navigation: Node = load("res://scripts/main_rich_navigation.gd").new()
	primary_navigation.gameplay = gameplay
	add_child(primary_navigation)

func _make_world() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -35, 0)
	light.shadow_enabled = GameState.settings.quality == "High"
	add_child(light)
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.42, 0.66, 0.85)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.9)
	env.ambient_light_energy = 0.7
	environment.environment = env
	add_child(environment)
	_add_box(Vector3(0, -0.5, 0), Vector3(80, 1, 80), Color(0.24, 0.48, 0.28), true)
	for i in range(28):
		var angle := float(i) * TAU / 28.0
		var radius := 12.0 + float(i % 4) * 3.5
		var pos := Vector3(cos(angle) * radius, 0, sin(angle) * radius)
		_add_box(pos + Vector3(0, 1.2, 0), Vector3(0.55, 2.4, 0.55), Color(0.38, 0.25, 0.14), false)
		_add_sphere(pos + Vector3(0, 3, 0), 1.5, Color(0.12, 0.37 + 0.03 * float(i % 3), 0.17))

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	return material

func _add_box(pos: Vector3, size: Vector3, color: Color, solid: bool) -> void:
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = _material(color)
	mesh_instance.position = pos
	add_child(mesh_instance)
	if solid:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.position = pos
		body.add_child(shape)
		add_child(body)

func _add_sphere(pos: Vector3, radius: float, color: Color) -> void:
	var mesh_instance := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.radial_segments = 16
	mesh.rings = 8
	mesh.height = radius * 2.0
	mesh_instance.mesh = mesh
	mesh_instance.material_override = _material(color)
	mesh_instance.position = pos
	add_child(mesh_instance)

func _make_player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0, 1.2, 0)
	add_child(player)
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.8
	collider.shape = capsule
	player.add_child(collider)
	var body := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.38
	body_mesh.height = 1.8
	body.mesh = body_mesh
	body.material_override = _material(Color(0.25, 0.48, 0.95))
	player.add_child(body)
	var face := MeshInstance3D.new()
	var face_mesh := BoxMesh.new()
	face_mesh.size = Vector3(0.28, 0.16, 0.12)
	face.mesh = face_mesh
	face.position = Vector3(0, 0.35, -0.37)
	face.material_override = _material(Color(0.95, 0.85, 0.55))
	player.add_child(face)
	camera_pivot = Node3D.new()
	add_child(camera_pivot)
	camera = Camera3D.new()
	camera.position = Vector3(0, 0, 6.5)
	camera.current = true
	camera_pivot.add_child(camera)

func _make_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Control.new()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud)
	# In-game HUD now owns the top-left area. Keep keyboard help in README,
	# not overlapping the 3D player status and quest panels.
	joystick_base = ColorRect.new()
	joystick_base.color = Color(0.08, 0.12, 0.18, 0.0)
	joystick_base.size = Vector2(128, 128)
	joystick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var base_shader := Shader.new()
	base_shader.code = "shader_type canvas_item;\nvoid fragment() { vec2 p = UV * 2.0 - vec2(1.0); float r = length(p); float ring = smoothstep(0.74, 0.82, r) * (1.0 - smoothstep(0.92, 1.0, r)); COLOR = vec4(COLOR.rgb, COLOR.a * ring); }"
	var base_material := ShaderMaterial.new()
	base_material.shader = base_shader
	joystick_base.material = base_material
	hud.add_child(joystick_base)
	joystick_knob = ColorRect.new()
	joystick_knob.color = Color(0.6, 0.8, 1.0, 0.7)
	joystick_knob.size = Vector2(52, 52)
	joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var thumb_shader := Shader.new()
	thumb_shader.code = "shader_type canvas_item;\nvoid fragment() { vec2 p = UV * 2.0 - vec2(1.0); float r = length(p); float alpha = 1.0 - smoothstep(0.84, 1.0, r); vec3 tint = mix(vec3(0.20, 0.42, 0.68), vec3(0.84, 0.94, 1.0), 1.0 - UV.y); float rim = smoothstep(0.63, 0.82, r) * (1.0 - smoothstep(0.92, 0.99, r)); COLOR = vec4(tint + vec3(rim * 0.12), alpha * 0.94); }"
	var thumb_material := ShaderMaterial.new()
	thumb_material.shader = thumb_shader
	joystick_knob.material = thumb_material
	hud.add_child(joystick_knob)
	jump_button = Button.new()
	jump_button.text = "กระโดด"
	jump_button.size = Vector2(100, 72)
	jump_button.button_down.connect(func(): jump_requested = true)
	hud.add_child(jump_button)
	run_button = Button.new()
	run_button.text = "วิ่ง: ปิด"
	run_button.size = Vector2(100, 55)
	run_button.pressed.connect(_toggle_run)
	hud.add_child(run_button)
	var steel = load("res://scripts/celestial_steel.gd")
	for item in [[jump_button, "jump"], [run_button, "run"]]:
		var button: Button = item[0]
		var kind: String = item[1]
		button.set_meta("leo_fantasy_skin", true)
		for state in ["normal", "hover", "pressed", "focus"]:
			button.add_theme_stylebox_override(state, steel.movement_style(kind, state))
		button.add_theme_color_override("font_color", Color("#F1F7FF"))
		button.add_theme_font_size_override("font_size", 14)
	_layout_touch_ui()

func _layout_touch_ui() -> void:
	if hud == null:
		return
	_cancel_pointer_input()
	var responsive = load("res://scripts/responsive_ui.gd")
	var bounds: Rect2 = responsive.safe_bounds(get_viewport())
	var portrait: bool = responsive.is_portrait(bounds.size)
	var scale: float = responsive.input_scale(bounds, float(GameState.settings.get("ui_scale", 1.0)))
	joystick_base.size = Vector2.ONE * (128.0 * scale)
	joystick_knob.size = Vector2.ONE * (52.0 * scale)
	joystick_origin = Vector2(bounds.position.x + 78.0 * scale, bounds.end.y - 98.0 * scale)
	joystick_base.position = joystick_origin - joystick_base.size / 2.0
	_update_knob()
	jump_button.size = (Vector2(88.0, 66.0) if portrait else Vector2(100.0, 72.0)) * scale
	run_button.size = (Vector2(84.0, 50.0) if portrait else Vector2(100.0, 55.0)) * scale
	if portrait:
		jump_button.position = Vector2(bounds.end.x - jump_button.size.x, bounds.end.y - 330.0 * scale)
		run_button.position = Vector2(bounds.position.x + 145.0 * scale, bounds.end.y - run_button.size.y)
	else:
		jump_button.position = Vector2(bounds.end.x - jump_button.size.x - 13.0 * scale, bounds.end.y - jump_button.size.y - 1.0 * scale)
		run_button.position = Vector2(bounds.position.x + 163.0 * scale, bounds.end.y - run_button.size.y - 3.0 * scale)
	jump_button.position = responsive.keep_inside(Rect2(jump_button.position, jump_button.size), bounds).position
	run_button.position = responsive.keep_inside(Rect2(run_button.position, run_button.size), bounds).position

func _update_knob() -> void:
	joystick_knob.position = joystick_origin + joystick_vector * joystick_base.size.x * 0.33 - joystick_knob.size / 2.0

func _toggle_run() -> void:
	run_enabled = not run_enabled
	run_button.text = "วิ่ง: เปิด" if run_enabled else "วิ่ง: ปิด"

# A pointer owns exactly one control from press to release.
# Only camera-owned fingers are stored in touches; joystick/UI fingers never pinch.
func _joystick_hit(point: Vector2) -> bool:
	return joystick_origin.distance_to(point) <= joystick_base.size.x * 0.65

func _world_pointer_allowed(point: Vector2) -> bool:
	if not is_instance_valid(gameplay):
		return false
	return not gameplay.layout_edit and not gameplay.pointer_over_ui(point)

func _camera_blocked() -> bool:
	return is_instance_valid(gameplay) and (gameplay.panel.visible or (is_instance_valid(gameplay.silver_workspace) and gameplay.silver_workspace.visible) or gameplay.layout_edit)

func _cancel_pointer_input() -> void:
	mouse_look_button = 0
	mouse_joystick = false
	mouse_click_start = Vector2.INF
	mouse_click_double = false
	joystick_finger = -1
	look_finger = -1
	joystick_vector = Vector2.ZERO
	touches.clear()
	pinch_distance = 0.0
	if is_instance_valid(joystick_knob):
		_update_knob()

func _reset_camera_gesture() -> void:
	look_finger = -1
	pinch_distance = 0.0
	if touches.size() == 1:
		look_finger = int(touches.keys()[0])
		look_previous = touches[look_finger]
	elif touches.size() == 2:
		var points := touches.values()
		pinch_distance = points[0].distance_to(points[1])

func _handle_touch(event: InputEventScreenTouch) -> void:
	if not event.pressed or event.canceled:
		if event.index == joystick_finger:
			joystick_finger = -1
			joystick_vector = Vector2.ZERO
			_update_knob()
			get_viewport().set_input_as_handled()
		elif touches.has(event.index):
			touches.erase(event.index)
			_reset_camera_gesture()
			get_viewport().set_input_as_handled()
		return
	if _camera_blocked() or not _world_pointer_allowed(event.position):
		return
	mouse_look_button = 0
	if _joystick_hit(event.position):
		if joystick_finger == -1 and not mouse_joystick:
			joystick_finger = event.index
			_set_joystick(event.position)
		# Never turn an extra finger on the joystick into a camera finger.
		get_viewport().set_input_as_handled()
		return
	if touches.size() < 2:
		touches[event.index] = event.position
		_reset_camera_gesture()
		get_viewport().set_input_as_handled()

func _handle_touch_drag(event: InputEventScreenDrag) -> void:
	if event.index == joystick_finger:
		_set_joystick(event.position)
		get_viewport().set_input_as_handled()
		return
	# Ignore drags without an accepted camera press (e.g. a button or popup).
	if not touches.has(event.index):
		return
	var previous: Vector2 = touches[event.index]
	touches[event.index] = event.position
	if touches.size() == 2:
		var points := touches.values()
		var distance: float = points[0].distance_to(points[1])
		if pinch_distance > 0.0:
			camera.position.z = clampf(camera.position.z - (distance - pinch_distance) * 0.025, 2.5, 16.0)
		pinch_distance = distance
	elif touches.size() == 1:
		_rotate_camera(event.position - previous)
		look_previous = event.position
	get_viewport().set_input_as_handled()

# Ray-pick the visible monster body before the flat prototype ground.
# Monster nodes have no physics collider in the existing RPG scene.
func _pick_monster(origin: Vector3, ray: Vector3, max_distance: float) -> int:
	var picked := -1
	var nearest := max_distance
	for i in range(gameplay.mobs.size()):
		var mob: Dictionary = gameplay.mobs[i]
		var node: Node3D = mob.node
		if int(mob.hp) <= 0 or not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		var size_factor := 1.0 if mob.kind == "Normal" else (1.4 if mob.kind == "Elite" else 2.0)
		var center: Vector3 = node.global_position + Vector3.UP * 0.6 * size_factor
		var offset := center - origin
		var along := offset.dot(ray)
		var radius := 0.7 * size_factor
		var discriminant := radius * radius - (offset.length_squared() - along * along)
		if discriminant < 0.0 or along < 0.0:
			continue
		var hit := maxf(0.0, along - sqrt(discriminant))
		if hit < nearest:
			nearest = hit
			picked = i
	return picked

func _world_click(point: Vector2, double_click: bool) -> void:
	if _camera_blocked() or not _world_pointer_allowed(point) or GameState.hp <= 0:
		return
	var origin := camera.project_ray_origin(point)
	var ray := camera.project_ray_normal(point)
	var ground_hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(origin, ray)
	var distance := 100.0
	if ground_hit != null:
		distance = origin.distance_to(ground_hit)
	var picked := _pick_monster(origin, ray, distance)
	if picked >= 0:
		var now := Time.get_ticks_msec()
		var same_target: bool = gameplay.target == picked and last_mob_click == picked
		var repeated: bool = same_target and (double_click or now - last_mob_click_time <= 450)
		last_mob_click = picked
		last_mob_click_time = now
		click_destination = Vector3.INF
		auto_destination = Vector3.INF
		gameplay.npc_navigation = false
		gameplay.auto_hunt = false
		gameplay.auto_attack = false
		gameplay.target = picked
		if repeated:
			gameplay.pending_skill = 0
			gameplay.auto_attack = true
		return
	last_mob_click = -1
	if ground_hit == null:
		return
	var destination: Vector3 = ground_hit
	if absf(destination.x) > 38.0 or absf(destination.z) > 38.0:
		return
	gameplay.npc_navigation = false
	gameplay.auto_attack = false
	gameplay.auto_hunt = false
	auto_destination = Vector3.INF
	click_destination = destination

func _key_down(key: Key) -> bool:
	# Physical keys work with Thai keyboard layouts as well as English.
	return held_keys.has(key) or Input.is_physical_key_pressed(key) or Input.is_key_pressed(key)

func _keyboard_movement() -> Vector2:
	var focused := get_viewport().gui_get_focus_owner()
	if is_instance_valid(focused) and focused.is_visible_in_tree() and (focused is LineEdit or focused is TextEdit):
		return Vector2.ZERO
	return Vector2(
		float(_key_down(KEY_D) or _key_down(KEY_RIGHT)) - float(_key_down(KEY_A) or _key_down(KEY_LEFT)),
		float(_key_down(KEY_S) or _key_down(KEY_DOWN)) - float(_key_down(KEY_W) or _key_down(KEY_UP))
	).normalized()

func _set_joystick(position: Vector2) -> void:
	joystick_vector = ((position - joystick_origin) / maxf(32.0, joystick_base.size.x * 0.43)).limit_length(1.0)
	_update_knob()

func _rotate_camera(delta: Vector2) -> void:
	yaw -= delta.x * 0.005
	pitch = clampf(pitch - delta.y * 0.004, -0.85, -0.08)

func _physics_process(delta: float) -> void:
	if _camera_blocked() and (joystick_finger != -1 or mouse_joystick or not touches.is_empty() or mouse_look_button != 0):
		_cancel_pointer_input()
	var keyboard := _keyboard_movement()
	var movement := joystick_vector if joystick_vector.length_squared() > 0.001 else keyboard
	camera_pivot.rotation = Vector3(pitch, yaw, 0)
	var forward := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var direction := (right * movement.x + forward * -movement.y).normalized()
	if movement.length() > 0.05:
		click_destination = Vector3.INF
		auto_destination = Vector3.INF
		# Cancel automation even when a pointer event was consumed before gameplay._input.
		if is_instance_valid(gameplay):
			gameplay.npc_navigation = false
			gameplay.auto_attack = false
			gameplay.auto_hunt = false
	if is_instance_valid(gameplay) and (gameplay.auto_attack or gameplay.auto_hunt or gameplay.npc_navigation or dash_time > 0.0):
		click_destination = Vector3.INF
	if click_destination != Vector3.INF:
		var click_offset := click_destination - player.position
		click_offset.y = 0.0
		if click_offset.length() <= 0.18:
			click_destination = Vector3.INF
		else:
			direction = click_offset.normalized()
	if auto_destination != Vector3.INF:
		var offset := auto_destination - player.position
		offset.y = 0
		direction = offset.normalized() if offset.length() > 1.8 else Vector3.ZERO
	if GameState.hp <= 0:
		click_destination = Vector3.INF
		direction = Vector3.ZERO
	dash_time = maxf(0, dash_time - delta)
	var speed := RUN_SPEED if run_enabled or _key_down(KEY_SHIFT) else SPEED
	if GameState.buff_active("speed"):
		speed *= 1.25
	if dash_time > 0:
		speed = 20.0
		if direction.is_zero_approx():
			direction = -player.basis.z
	player.velocity.x = direction.x * speed
	player.velocity.z = direction.z * speed
	if not player.is_on_floor():
		player.velocity.y -= GRAVITY * delta
	elif jump_requested or _key_down(KEY_SPACE):
		player.velocity.y = JUMP_SPEED
	jump_requested = false
	if fly_enabled:
		player.velocity.y = 5.0 if _key_down(KEY_SPACE) or jump_requested else -1.0
	player.move_and_slide()
	player.position.x = clampf(player.position.x, -38, 38)
	player.position.z = clampf(player.position.z, -38, 38)
	if player.position.y < -10:
		player.position = Vector3(0, 2, 0)
	if direction.length_squared() > 0.001:
		player.rotation.y = atan2(-direction.x, -direction.z)
	camera_pivot.global_position = player.global_position

func _input(event: InputEvent) -> void:
	if not is_instance_valid(joystick_base):
		return
	if event is InputEventKey:
		var code: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if code == KEY_ESCAPE and event.pressed:
			click_destination = Vector3.INF
		if code in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SHIFT, KEY_SPACE]:
			if event.pressed:
				held_keys[code] = true
			else:
				held_keys.erase(code)
		return
	if event is InputEventScreenTouch:
		_handle_touch(event)
		return
	if event is InputEventScreenDrag:
		_handle_touch_drag(event)
		return
	# Godot can emit mouse events from the same mobile touch. Keep GUI
	# emulation enabled for buttons, but NEVER use it for world movement/look.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if not event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT and mouse_joystick:
				mouse_joystick = false
				joystick_vector = Vector2.ZERO
				_update_knob()
				get_viewport().set_input_as_handled()
			if event.button_index == mouse_look_button:
				mouse_look_button = 0
			if event.button_index == MOUSE_BUTTON_LEFT and mouse_click_start != Vector2.INF:
				var is_click := mouse_click_start.distance_to(event.position) <= 10.0
				var was_double := mouse_click_double
				mouse_click_start = Vector2.INF
				mouse_click_double = false
				if is_click:
					_world_click(event.position, was_double)
				get_viewport().set_input_as_handled()
			return
		if _camera_blocked() or not _world_pointer_allowed(event.position):
			return
		if joystick_finger != -1 or not touches.is_empty():
			return
		if event.button_index == MOUSE_BUTTON_LEFT and _joystick_hit(event.position):
			mouse_joystick = true
			_set_joystick(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			mouse_click_start = Vector2.INF
			mouse_look_button = MOUSE_BUTTON_RIGHT
		else:
			mouse_click_start = event.position
			mouse_click_double = event.double_click
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		if joystick_finger != -1 or not touches.is_empty():
			return
		if _camera_blocked():
			_cancel_pointer_input()
			return
		if mouse_click_start != Vector2.INF and mouse_click_start.distance_to(event.position) > 10.0:
			mouse_click_start = Vector2.INF
			mouse_click_double = false
		if mouse_joystick:
			_set_joystick(event.position)
			get_viewport().set_input_as_handled()
		elif mouse_look_button != 0:
			_rotate_camera(event.relative)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if not _camera_blocked() and _world_pointer_allowed(event.position):
			camera.position.z = clampf(camera.position.z + (-0.6 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.6), 2.5, 16.0)
			get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		held_keys.clear()
		click_destination = Vector3.INF
		_cancel_pointer_input()
