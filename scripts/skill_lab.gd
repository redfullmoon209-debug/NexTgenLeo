extends Control
signal closed
var job := "Red"
var mode := 1
var source := 0
var canvas: Control
var left: VBoxContainer
var controls: VBoxContainer
var scroll: ScrollContainer
var layout: BoxContainer
var job_select: OptionButton
var type_select: OptionButton
var skill_select: OptionButton
var shape: OptionButton
var center: OptionButton
var sliders: Dictionary = {}
var values: Dictionary = {}
var status: Label
var cast_button: Button
var back_button: Button
var loading := false
var cooldown_left := 0.0
var dirty := false
var read_only := true
var details: Label
var skill_tiles: Dictionary = {}
var class_tiles: Dictionary = {}
var type_tiles: Dictionary = {}
var catalog_heading: Label
var tile_grids: Array[GridContainer] = []
var publish_timer := 0.0
var tint := {"Red":Color("d95757"),"Blue":Color("4a8df4"),"Purple":Color("ad77ed")}
func _ready() -> void:
	read_only = not (OS.has_feature("editor") and "--skill-lab" in OS.get_cmdline_user_args())
	theme = LocaleUI.shared_theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("101b2a")
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 12
	root.offset_right = -12
	root.offset_top = 10
	root.offset_bottom = -10
	var header := HBoxContainer.new()
	root.add_child(header)
	back_button = _button(header,"กลับ",_back)
	var title := Label.new()
	title.text = "ข้อมูลสกิลอาชีพ" if read_only else "ห้องทดสอบสกิล"
	title.add_theme_font_size_override("font_size",22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	if not read_only:
		_button(header,"บันทึก",_save)
		_button(header,"ส่งออก JSON",_export)
	var language_space := Control.new()
	language_space.custom_minimum_size.x = 92
	header.add_child(language_space)
	layout = BoxContainer.new()
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(layout)
	left = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(left)
	canvas = load("res://scripts/skill_lab_map.gd").new()
	canvas.read_only = read_only
	canvas.clip_contents = true
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.custom_minimum_size = Vector2(220,180)
	left.add_child(canvas)
	canvas.target_changed.connect(_refresh_status)
	var actions := HBoxContainer.new()
	left.add_child(actions)
	_button(actions,"1 เป้าหมาย",func(): canvas.reset_dummies(true); _refresh_status())
	_button(actions,"6 เป้าหมาย",func(): canvas.reset_dummies(); _refresh_status())
	cast_button = _button(actions,"ทดสอบสกิล",_cast)
	cast_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if read_only: actions.hide()
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y = 35
	left.add_child(status)
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size.x = 280
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if read_only: scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	controls = VBoxContainer.new()
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(controls)
	if read_only:
		_build_skill_tiles()
		resized.connect(_layout)
		LocaleUI.changed.connect(_load_fields)
		_layout()
		_load_fields()
		return
	_label("สายอาชีพ")
	job_select = _options(["แดง · 3 ม.","น้ำเงิน · 7 ม.","ม่วง · 12 ม."])
	job_select.select(["Red","Blue","Purple"].find(job))
	job_select.item_selected.connect(func(i): job=["Red","Blue","Purple"][i]; _load_fields())
	_label("ชนิดอาวุธ")
	type_select = _options(["1 · โจมตีหมู่ (AoE)","2 · โจมตีเดี่ยว"])
	type_select.item_selected.connect(func(i): mode=i+1; _load_fields())
	_label("สกิลโจมตี")
	var skill_names: Array = []
	for i in range(7): skill_names.append(str(i+1))
	skill_select = _options(skill_names)
	skill_select.item_selected.connect(func(i): source=i; _load_fields())
	_label("รูปทรง")
	shape = _options(["วงกลม","พัด","เส้นตรง"])
	shape.item_selected.connect(func(_i): _change())
	_label("จุดศูนย์กลางวงกลม")
	center = _options(["รอบเป้าหมาย","รอบตัวละคร"])
	center.item_selected.connect(func(_i): _change())
	_slider("range","ระยะสกิล (เมตร)",0.5,20,0.5)
	_slider("radius","รัศมี / ครึ่งความกว้าง (เมตร)",0.5,10,0.5)
	_slider("angle","มุมพัด (องศา)",15,180,5)
	_slider("power","ตัวคูณความเสียหาย",0.1,10,0.1)
	_slider("cooldown","เวลารอใช้ซ้ำ (วินาที)",0.1,60,0.1)
	_slider("hits","จำนวนครั้งที่โจมตี",1,10,1)
	_button(controls,"คืนค่าเริ่มต้นของสกิล",_reset)
	_label("อนิเมชันและเอฟเฟกต์: ยังไม่ได้นำเข้า\nบันทึกค่าทดลองเฉพาะโหมดออฟไลน์")
	resized.connect(_layout)
	LocaleUI.changed.connect(_load_fields)
	_layout()
	_load_fields()
func _build_skill_tiles() -> void:
	controls.add_theme_constant_override("separation",3)
	_label("สายอาชีพ")
	var class_row := GridContainer.new()
	class_row.columns = 3
	controls.add_child(class_row)
	for id in ["Red","Blue","Purple"]:
		var tile := _tile(class_row, _select_class.bind(id), 32)
		class_tiles[id] = tile
	_label("ชนิดอาวุธ")
	var type_row := GridContainer.new()
	type_row.columns = 2
	controls.add_child(type_row)
	for value in [1,2]:
		type_tiles[value] = _tile(type_row,_select_type.bind(value),32)
	catalog_heading = _label("")
	catalog_heading.add_theme_font_size_override("font_size",15)
	for group in range(3):
		var heading := _label(["สกิลโจมตี","สกิลเสริมพลัง","สกิลติดตัว"][group])
		heading.add_theme_color_override("font_color",Color("bdcde2"))
		heading.add_theme_font_size_override("font_size",16)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation",6)
		grid.add_theme_constant_override("v_separation",3)
		controls.add_child(grid)
		tile_grids.append(grid)
		var starts := [0,7,10]
		var ends := [7,10,14]
		for i in range(starts[group],ends[group]):
			skill_tiles[i] = _tile(grid,_select_skill.bind(i),32)
	_label("หน้านี้ใช้ดูข้อมูลเท่านั้น ไม่สามารถแก้ไขค่าสกิลได้")
	details = Label.new()
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_theme_font_size_override("font_size",16)
	left.add_child(details)

func _tile(parent: Control, callback: Callable, height: float) -> Button:
	var button := _button(parent,"",callback)
	button.custom_minimum_size = Vector2(0,height)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.toggle_mode = true
	button.add_theme_font_size_override("font_size",15)
	return button

func _select_class(id: String) -> void:
	job = id
	source = 0
	_load_fields()

func _select_type(value: int) -> void:
	mode = value
	source = 0
	_load_fields()

func _select_skill(value: int) -> void:
	source = value
	_load_fields()

func _tile_style(button: Button, selected: bool, color: Color) -> void:
	button.set_pressed_no_signal(selected)
	for state in ["normal","hover","pressed","hover_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = color.darkened(0.73) if selected else Color("233346")
		if state == "hover": style.bg_color = style.bg_color.lightened(0.12)
		style.border_color = color if selected else Color("43566b")
		style.set_border_width_all(2 if selected else 1)
		style.set_corner_radius_all(4)
		style.content_margin_left = 7
		style.content_margin_right = 7
		button.add_theme_stylebox_override(state,style)

func _refresh_tiles() -> void:
	catalog_heading.text = tr("ชุดสกิล AoE เท่านั้น" if mode == 1 else "ชุดสกิล Single Target เท่านั้น")
	for id in class_tiles:
		var definition := GameState.job_definition(id)
		var button: Button = class_tiles[id]
		button.text = tr(str(definition.name))
		button.tooltip_text = "%s - %d m" % [button.text,int(definition.range)]
		_tile_style(button,job == id,tint[id])
	for value in type_tiles:
		var button: Button = type_tiles[value]
		button.text = tr("AoE - โจมตีหมู่" if value==1 else "Single Target - โจมตีเดี่ยว")
		_tile_style(button,mode==value,tint[job])
	for i in skill_tiles:
		var skill := GameState.lab_skill(job,mode,i,false)
		var button: Button = skill_tiles[i]
		var full_name := tr(str(skill.name))
		var short_name := full_name.get_slice(" · ",1) if full_name.contains(" · ") else full_name
		button.text = "%02d  %s" % [i+1,short_name]
		button.tooltip_text = full_name.replace(" · "," - ")
		_tile_style(button,i==source,tint[job])

func _button(parent: Control, caption: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.custom_minimum_size.y = 42
	parent.add_child(b)
	b.pressed.connect(cb)
	return b
func _label(caption: String) -> Label:
	var l := Label.new()
	l.text = caption
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.add_child(l)
	return l
func _options(names: Array) -> OptionButton:
	var o := OptionButton.new()
	o.custom_minimum_size.y = 38
	for n in names: o.add_item(n)
	controls.add_child(o)
	return o
func _slider(key: String, caption: String, low: float, high: float, step: float) -> void:
	var l := _label(caption)
	values[key] = l
	l.set_meta("caption",caption)
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = step
	s.custom_minimum_size.y = 34
	controls.add_child(s)
	sliders[key] = s
	s.value_changed.connect(func(_v): _change())
func _layout() -> void:
	layout.vertical = size.y > size.x
	for grid in tile_grids:
		grid.columns = 2 if layout.vertical else (3 if size.y < 820 else 2)
	scroll.custom_minimum_size = Vector2(0,0) if layout.vertical else Vector2(clampf(size.x*0.36,270,460),0)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL if layout.vertical else Control.SIZE_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
func _load_fields() -> void:
	loading = true
	var skill := GameState.lab_skill(job,mode,source,not read_only)
	if read_only:
		_refresh_tiles()
		loading = false
		_show_read_only(skill)
		call_deferred("_publish")
		return
	for i in range(skill_select.item_count):
		skill_select.set_item_text(i,"%d. %s" % [i+1,tr(str(GameState.lab_skill(job,mode,i,not read_only).name))])
	for k in sliders:
		sliders[k].set_value_no_signal(float(skill.get(k,90 if k=="angle" else (1 if k=="hits" else 0))))
	shape.select(maxi(0,["circle","cone","line"].find(skill.get("shape","circle"))))
	center.select(1 if skill.get("center","target")=="self" else 0)
	loading = false
	_update_preview(skill)
func _change() -> void:
	if loading or read_only: return
	var patch := {"shape":["circle","cone","line"][shape.selected],"center":["target","self"][center.selected]}
	for k in sliders: patch[k] = sliders[k].value
	if GameState.set_lab_skill(job,mode,source,patch):
		dirty = true
	_update_preview(GameState.lab_skill(job,mode,source))
func _update_preview(skill: Dictionary) -> void:
	shape.disabled = mode==2
	center.disabled = mode==2 or shape.selected!=0
	sliders.radius.editable = mode==1 and shape.selected!=1
	sliders.angle.editable = mode==1 and shape.selected==1
	for k in sliders:
		values[k].text = "%s: %s" % [tr(str(values[k].get_meta("caption"))),str(snappedf(float(skill.get(k,90 if k=="angle" else 1)),0.1))]
	canvas.skill = skill
	canvas.tint = tint[job]
	canvas.queue_redraw()
	_refresh_status()
	_publish()
func _refresh_status() -> void:
	if read_only: return
	status.text = tr("ระยะถึงเป้าหมาย %.1f ม. / ระยะสกิล %.1f ม. · HP หุ่น 1000 · ATK จำลอง 100") % [canvas.origin.distance_to(canvas.target),float(canvas.skill.get("range",0))]
func _cast() -> void:
	if read_only: return
	if cooldown_left > 0: return
	var count: int = canvas.cast()
	if count < 0:
		status.text = "เป้าหมายอยู่นอกระยะ"
	else:
		cooldown_left = float(canvas.skill.cooldown)
		status.text = tr("โดน %d เป้าหมาย · %d ฮิต × %.0f ดาเมจ (จำลอง)") % [count,int(canvas.skill.get("hits",1)),100*float(canvas.skill.power)]
	_publish()
func _process(delta: float) -> void:
	if read_only:
		publish_timer += delta
		if publish_timer >= 0.2:
			publish_timer = 0.0
			_publish()
		return
	cooldown_left = maxf(0,cooldown_left-delta)
	cast_button.disabled = cooldown_left>0
	cast_button.text = tr("รอ %.1f วินาที") % cooldown_left if cooldown_left>0 else "ทดสอบสกิล"
func _save() -> void:
	if read_only: return
	if GameState.save_lab():
		dirty = false
		status.text = "บันทึกแล้ว · ใช้ในเกมออฟไลน์ทันที"
	else: status.text = "บันทึกไม่สำเร็จ"
func _reset() -> void:
	if read_only: return
	GameState.lab_overrides.erase("%s:%d:%d" % [job,mode,source])
	dirty = true
	_load_fields()
func _export() -> void:
	if read_only: return
	var payload := GameState.lab_export()
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(payload.to_utf8_buffer(),"profession_skills.json","application/json")
	else:
		var file := FileAccess.open("user://profession_skills.json",FileAccess.WRITE)
		if file != null:
			file.store_string(payload)
			file.close()
	status.text = "ส่งออกข้อมูลสกิล (สำหรับรวมเข้าข้อมูลเกม)"
func _back() -> void:
	if dirty: _save()
	closed.emit()
func _show_read_only(skill: Dictionary) -> void:
	var attack := float(skill.get("power",0)) > 0
	var reach := float(skill.get("range",0))
	var radius := float(skill.get("radius",0))
	var role := str(skill.get("role",""))
	canvas.skill = skill if attack else {}
	canvas.tint = tint[job]
	canvas.origin = Vector2(-reach*0.5,0)
	canvas.reset_dummies(mode==2)
	for i in range(canvas.dummies.size()): canvas.dummies[i] += Vector2(reach*0.5,0)
	canvas.target = canvas.dummies[0]
	canvas.queue_redraw()
	var lines := PackedStringArray([tr(str(skill.name)).replace(" · "," - ")])
	if attack:
		lines.append(tr("ระยะสกิล: %.1f เมตร") % reach)
		if mode == 1:
			var area := str(skill.get("shape","circle"))
			lines.append(tr("รูปทรง: %s") % tr("พัด" if area=="cone" else ("เส้นตรง" if area=="line" else "วงกลม")))
			if area=="cone": lines.append(tr("มุมพัด: %.0f องศา") % float(skill.get("angle",90)))
			else: lines.append(tr("รัศมี / ครึ่งความกว้าง: %.1f เมตร") % radius)
			if area=="circle": lines.append(tr("จุดศูนย์กลาง: %s") % tr("รอบตัวละคร" if skill.get("center","target")=="self" else "รอบเป้าหมาย"))
		else: lines.append(tr("โจมตีเดี่ยว"))
		lines.append(tr("ตัวคูณความเสียหาย: %.2f") % float(skill.power))
		lines.append(tr("จำนวนครั้งที่โจมตี: %d") % int(skill.get("hits",1)))
		status.text = "วงสีอาชีพ = ระยะสกิล · สีส้ม = พื้นที่โจมตี · จุดแดง = เป้าหมายที่โดน"
	else:
		lines.append(tr("สกิลติดตัว" if role.begins_with("passive_") else "สกิลเสริมพลัง"))
		status.text = "สกิลนี้ไม่มีพื้นที่โจมตี"
	if not role.begins_with("passive_"):
		lines.append(tr("พลังงานที่ใช้: %d") % int(skill.get("cost",0)))
		lines.append(tr("เวลารอใช้ซ้ำ: %.1f วินาที") % float(skill.get("cooldown",0)))
	details.text = "  |  ".join(lines)
	_publish()
func _publish() -> void:
	if not OS.has_feature("web"): return
	var b := back_button.get_global_rect().get_center()
	var points: Dictionary = {}
	var catalog: Array = []
	for i in skill_tiles:
		catalog.append(GameState.lab_skill(job,mode,i,false))
		var pos: Vector2 = skill_tiles[i].get_global_rect().get_center()
		points[str(i)] = [pos.x,pos.y]
	var type_points: Dictionary = {}
	for i in type_tiles:
		var pos: Vector2 = type_tiles[i].get_global_rect().get_center()
		type_points[str(i)] = [pos.x,pos.y]
	JavaScriptBridge.eval("window.leoSkillLab="+JSON.stringify({"job":job,"mode":mode,"source":source,"skill":GameState.lab_skill(job,mode,source,not read_only),"read_only":read_only,"skill_count":skill_tiles.size() if read_only else skill_select.item_count,"editor_controls":sliders.size(),"skill_buttons":points,"type_buttons":type_points,"catalog_key":"%s:%d" % [job,mode],"catalog":catalog,"scroll_rect":[scroll.get_global_rect().position.x,scroll.get_global_rect().position.y,scroll.size.x,scroll.size.y],"back":[b.x,b.y],"viewport":[size.x,size.y]}),true)

