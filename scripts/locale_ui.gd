extends Node
## Shared language preference and native translations for every scene.
signal changed
var font: Font
var shared_theme: Theme
var language := "th"
var selector: Button
var layer: CanvasLayer
var dictionaries: Dictionary = {}
var timer := 0.0
var templates: Dictionary = {}
func _ready() -> void:
	# Load after the editor has imported the font, never during project startup import.
	font = load("res://assets/fonts/NotoSansThai.ttf")
	shared_theme = Theme.new()
	shared_theme.default_font = font
	ThemeDB.get_default_theme().default_font = font
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui_locale.json"))
	if parsed is Dictionary: dictionaries = parsed
	for code in ["th","en"]:
		var translation := Translation.new()
		translation.locale = code
		var entries: Dictionary = dictionaries.get(code,{}).duplicate(true)
		# Explicit identity translations prevent fallback to the opposite language.
		var other: Dictionary = dictionaries.get("en" if code == "th" else "th",{})
		for key in other:
			if not entries.has(key): entries[key] = key
		for key in entries:
			translation.add_message(str(key),str(entries[key]))
		TranslationServer.add_translation(translation)
	language = str(GameState.settings.get("language","th"))
	if language not in ["th","en"]: language = "th"
	TranslationServer.set_locale(language)
	call_deferred("_create_selector")
func _create_selector() -> void:
	layer = CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	selector = Button.new()
	selector.name = "LanguageSelector"
	selector.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	selector.add_theme_font_override("font",font)
	selector.add_theme_font_size_override("font_size",15)
	selector.custom_minimum_size = Vector2(82,32)
	selector.size = Vector2(82,32)
	selector.focus_mode = Control.FOCUS_NONE
	selector.pressed.connect(func(): set_language("en" if language=="th" else "th"))
	layer.add_child(selector)
	get_viewport().size_changed.connect(_layout)
	_layout()
	_refresh_button()
func _layout() -> void:
	if not is_instance_valid(selector): return
	var bounds := get_viewport().get_visible_rect().size
	var current := get_tree().current_scene
	var in_world := is_instance_valid(current) and current.name == "Main"
	selector.position = Vector2(maxf(0,bounds.x*0.5-41) if in_world else maxf(0,bounds.x-94),4)
	_publish()
func set_language(code: String) -> void:
	if code not in ["th","en"]: return
	language = code
	GameState.settings["language"] = code
	TranslationServer.set_locale(code)
	GameState.save_game()
	_refresh_button()
	changed.emit()
	_publish()
func _refresh_button() -> void:
	if not is_instance_valid(selector): return
	selector.text = "ไทย / EN" if language=="th" else "EN / ไทย"
	selector.tooltip_text = "เปลี่ยนภาษา / Switch language"
func pointer_over_ui(point: Vector2) -> bool:
	return is_instance_valid(selector) and selector.get_global_rect().has_point(point)
func _process(delta: float) -> void:
	timer += delta
	if timer < 0.2: return
	timer = 0
	_layout()
	# Native translation renders exact labels automatically. Dynamic formatted
	# messages are translated by their format string at the source.
func _publish() -> void:
	if not OS.has_feature("web") or not is_instance_valid(selector): return
	var p := selector.get_global_rect().get_center()
	var s := get_viewport().get_visible_rect().size
	JavaScriptBridge.eval("window.leoLocale="+JSON.stringify({"language":language,"button":[p.x,p.y],"viewport":[s.x,s.y],"thai_font":font != null and font.has_char(0x0e01),"enter_label":tr("เข้าเกม"),"lab_label":tr("ห้องทดสอบสกิล")}),true)
