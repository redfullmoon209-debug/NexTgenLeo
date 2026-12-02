extends Control
## Temporary offline development lobby. No world, combat or network starts
## until the player confirms. Keep this scene independently replaceable.
const ContentRegistry = preload("res://scripts/content_registry.gd")
var chosen_gender := "Male"
var chosen_job := "Red"
var gender_buttons: Dictionary = {}
var job_buttons: Dictionary = {}
var enter_button: Button
var heading: Label
var subtitle: Label
var hint: Label
var preview: SubViewportContainer
var stage: Node3D
var model: Node3D
var selected_title: Label
var selected_detail: Label
var dragging := false
var touch_id := -1
var entering := false
var lab_button: Button
var lab: Control
var colors := {"Red":Color("d95757"),"Blue":Color("4a8df4"),"Purple":Color("ad77ed")}

func _ready() -> void:
	theme = LocaleUI.shared_theme
	chosen_gender = GameState.gender if GameState.gender in ["Male","Female"] else "Male"
	chosen_job = GameState.selected_job if not GameState.job_definition().is_empty() else "Red"
	var background := ColorRect.new()
	background.color = Color("101b2a")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heading = _label("N E X T G E N L E O", 28)
	subtitle = _label("เลือกตัวละคร", 17)
	for id in ["Male","Female"]:
		var button := _button("ชาย" if id == "Male" else "หญิง",Color("879bb3"))
		gender_buttons[id] = button
		button.pressed.connect(_choose_gender.bind(id))
	for job in GameState.balance.professions:
		var id: String = job.id
		var button := _button("%s  ·  %d ม." % [job.name,job.range], colors[id])
		job_buttons[id] = button
		button.pressed.connect(_choose_job.bind(id))
	preview = SubViewportContainer.new()
	preview.stretch = true
	preview.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(preview)
	preview.gui_input.connect(_preview_input)
	var view := SubViewport.new()
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	preview.add_child(view)
	stage = Node3D.new()
	view.add_child(stage)
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("202e40")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("d6e0ef")
	environment.ambient_light_energy = 0.85
	env.environment = environment
	stage.add_child(env)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-38,-35,0)
	stage.add_child(light)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.position = Vector3(0,1.0,4.0)
	camera.look_at(Vector3(0,0.89,0))
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.5
	camera.current = true
	_piece(stage,Vector3(0,-0.10,0),Vector3(2.0,0.12,2.0),Color("53677d"),false,true)
	selected_title = _label("",21)
	selected_detail = _label("",15)
	hint = _label("ลากตัวละครเพื่อหมุนดู 360°",14)
	enter_button = _button("เข้าเกม",Color("c9ae72"))
	enter_button.pressed.connect(_enter)
	lab_button = _button("ห้องทดสอบสกิล",Color("6ca5c8"))
	lab_button.pressed.connect(_open_lab)
	resized.connect(_layout)
	LocaleUI.changed.connect(_refresh_language)
	_refresh()
	_layout()
	_publish()

func _label(value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",Color("e0e9f4"))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label

func _button(value: String, tint: Color) -> Button:
	var button := Button.new()
	button.text = value
	button.toggle_mode = true
	button.add_theme_font_size_override("font_size",18)
	for state in ["normal","hover","pressed","focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("26364a") if state == "normal" else tint.darkened(0.63)
		style.border_color = tint
		style.set_border_width_all(2)
		style.set_corner_radius_all(7)
		button.add_theme_stylebox_override(state,style)
	add_child(button)
	return button

func _layout() -> void:
	var w := size.x
	var h := size.y
	var portrait := h > w
	var side := minf(250.0,w*0.23)
	var margin := maxf(12.0,w*0.025)
	var button_h := clampf(h*0.073,42.0,64.0)
	heading.position = Vector2(0,8)
	heading.size = Vector2(w,42)
	subtitle.position = Vector2(0,50)
	subtitle.size = Vector2(w,32)
	if portrait:
		var bw := (w-3*margin)*0.5
		gender_buttons.Male.position = Vector2(margin,90)
		gender_buttons.Female.position = Vector2(2*margin+bw,90)
		for button in gender_buttons.values(): button.size = Vector2(bw,button_h)
		var jw := (w-4*margin)/3.0
		var i := 0
		for id in ["Red","Blue","Purple"]:
			job_buttons[id].position = Vector2(margin+i*(jw+margin),98+button_h)
			job_buttons[id].size = Vector2(jw,button_h)
			job_buttons[id].add_theme_font_size_override("font_size",14)
			i += 1
		preview.position = Vector2(margin,108+2*button_h)
		preview.size = Vector2(w-2*margin,maxf(120,h-preview.position.y-170))
	else:
		for id in ["Male","Female"]:
			gender_buttons[id].position = Vector2(margin, h*0.28 + (0 if id == "Male" else button_h+14))
			gender_buttons[id].size = Vector2(side,button_h)
		var i := 0
		for id in ["Red","Blue","Purple"]:
			job_buttons[id].position = Vector2(w-margin-side,h*0.24+i*(button_h+14))
			job_buttons[id].size = Vector2(side,button_h)
			job_buttons[id].add_theme_font_size_override("font_size",18)
			i += 1
		preview.position = Vector2(side+margin*2,90)
		preview.size = Vector2(w-2*(side+margin*2),maxf(120,h-248))
	selected_title.position = Vector2(0,h-150)
	selected_title.size = Vector2(w,32)
	selected_detail.position = Vector2(0,h-118)
	selected_detail.size = Vector2(w,25)
	hint.position = Vector2(0,h-92)
	hint.size = Vector2(w,24)
	enter_button.position = Vector2(w*0.08,h-62)
	enter_button.size = Vector2(w*0.40,48)
	lab_button.position = Vector2(w*0.52,h-62)
	lab_button.size = Vector2(w*0.40,48)
	_publish()

func _choose_gender(id: String) -> void:
	chosen_gender = id
	_refresh()

func _choose_job(id: String) -> void:
	chosen_job = id
	_refresh()

func _refresh_language() -> void:
	for job in GameState.balance.professions:
		job_buttons[job.id].text = tr("%s  ·  %d ม.") % [tr(str(job.name)),job.range]
	var job := GameState.job_definition(chosen_job)
	selected_title.text = tr("%s  ·  %s") % [tr("ชาย" if chosen_gender == "Male" else "หญิง"),tr(str(job.name))]
	selected_detail.text = tr("ระยะ %d เมตร  ·  อาวุธเริ่มต้นชนิด 1") % job.range
	_publish()

func _refresh() -> void:
	for id in gender_buttons: gender_buttons[id].set_pressed_no_signal(id == chosen_gender)
	for id in job_buttons: job_buttons[id].set_pressed_no_signal(id == chosen_job)
	_refresh_language()
	selected_title.add_theme_color_override("font_color",colors[chosen_job])
	_build_preview()
	_publish()

func _piece(parent: Node3D, pos: Vector3, dims: Vector3, color: Color, sphere := false, cylinder := false) -> void:
	var node := MeshInstance3D.new()
	if sphere:
		var mesh := SphereMesh.new()
		mesh.radius = 0.5
		mesh.height = 1.0
		node.mesh = mesh
	elif cylinder:
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.5
		mesh.bottom_radius = 0.5
		mesh.height = 1
		node.mesh = mesh
	else:
		var mesh := BoxMesh.new()
		node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	node.material_override = mat
	node.position = pos
	node.scale = dims
	parent.add_child(node)

func _build_preview() -> void:
	if is_instance_valid(model):
		stage.remove_child(model)
		model.queue_free()
	model = Node3D.new()
	stage.add_child(model)
	model.rotation.y = PI
	var source := ContentRegistry.character_scene(chosen_gender)
	if source != null:
		var art := source.instantiate()
		model.add_child(art)
		if art.get("visual_loaded") == true:
			return
		model.remove_child(art)
		art.queue_free()
	var skin := Color("d9ac83")
	var cloth: Color = colors[chosen_job].darkened(0.3)
	_piece(model,Vector3(0,1.15,0),Vector3(0.52,0.58,0.28),cloth)
	_piece(model,Vector3(0,0.82,0),Vector3(0.38,0.2,0.25),skin)
	_piece(model,Vector3(0,1.64,0),Vector3(0.38,0.4,0.36),skin,true)
	_piece(model,Vector3(0,1.74,0.03),Vector3(0.4,0.2,0.36),Color("342b32"),true)
	for x in [-0.09,0.09]:
		_piece(model,Vector3(x,1.65,-0.175),Vector3(0.045,0.055,0.03),Color("1a2635"))
	for x in [-0.19,0.19]:
		_piece(model,Vector3(x,0.46,0),Vector3(0.21,0.6,0.23),Color("3c4657"))
		_piece(model,Vector3(x,0.11,-0.06),Vector3(0.23,0.17,0.34),Color("3c2f2b"))
	for x in [-0.36,0.36]:
		_piece(model,Vector3(x,1.13,0),Vector3(0.17,0.49,0.2),cloth)
		_piece(model,Vector3(x,0.83,0),Vector3(0.17,0.18,0.18),skin)

func _preview_input(event: InputEvent) -> void:
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION: return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed
	elif event is InputEventMouseMotion and dragging:
		model.rotate_y(event.relative.x * 0.012)
	elif event is InputEventScreenTouch:
		if event.pressed and touch_id == -1: touch_id = event.index
		elif not event.pressed and touch_id == event.index: touch_id = -1
	elif event is InputEventScreenDrag and event.index == touch_id:
		model.rotate_y(event.relative.x * 0.012)
	_publish()

func _open_lab() -> void:
	if is_instance_valid(lab): return
	for child in get_children():
		if child is Control: child.hide()
	lab = load("res://scripts/skill_lab.gd").new()
	lab.job = chosen_job
	lab.closed.connect(_close_lab)
	add_child(lab)

func _close_lab() -> void:
	if is_instance_valid(lab):
		remove_child(lab)
		lab.queue_free()
		lab = null
	for child in get_children():
		if child is Control: child.show()
	lab_button.set_pressed_no_signal(false)
	_refresh()
	_layout()

func _enter() -> void:
	if entering: return
	if not GameState.choose_test_character(chosen_gender,chosen_job):
		hint.text = "กระเป๋าเต็ม กรุณาเลือกสายเดิมเพื่อจัดการไอเทม"
		enter_button.set_pressed_no_signal(false)
		return
	entering = true
	enter_button.disabled = true
	GameState.save_game()
	get_tree().change_scene_to_file("res://scenes/main.tscn")

func _center(control: Control) -> Array:
	var point := control.get_global_rect().get_center()
	return [point.x,point.y]

func _publish() -> void:
	if not OS.has_feature("web") or not is_instance_valid(enter_button): return
	var data := {"gender":chosen_gender,"job":chosen_job,"enter":_center(enter_button),"lab":_center(lab_button),"gender_buttons":{},"job_buttons":{},"viewport":[size.x,size.y],"rotation":model.rotation.y if is_instance_valid(model) else 0.0,"preview":_center(preview)}
	for id in gender_buttons: data.gender_buttons[id] = _center(gender_buttons[id])
	for id in job_buttons: data.job_buttons[id] = _center(job_buttons[id])
	JavaScriptBridge.eval("window.leoCharacterSelect="+JSON.stringify(data),true)
