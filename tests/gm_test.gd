extends SceneTree
var checks := 0
var failures := 0
func check(value: bool, name: String) -> void:
	checks += 1
	if not value:
		failures += 1
		printerr("FAIL: " + name)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	root.size = Vector2i(1280, 720)
	var state = root.get_node("GameState")
	state.class_rank = 0
	state.level = 1
	state.selected_job = ""
	state.faction = ""
	state.inventory.clear()
	state.equipped = {"weapon":{"id":"sword","count":1,"enhancement":4}}
	var scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var game = scene.gameplay
	# Test the world input handler directly; browser QA exercises actual viewport dispatch.
	game._close_panel()
	game._close_player_dropdown()
	scene._cancel_pointer_input()
	var origin: Vector2 = scene.joystick_origin
	var world_point: Vector2 = root.get_visible_rect().size * Vector2(0.5, 0.6)
	var yaw_before: float = scene.yaw
	var zoom_before: float = scene.camera.position.z
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.position = origin
	press.pressed = true
	scene._input(press)
	check(scene.joystick_finger == 0, "joystick owns starting finger")
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = origin + Vector2(45, -30)
	drag.relative = Vector2(45, -30)
	scene._input(drag)
	check(scene.joystick_vector.length() > 0.1 and is_equal_approx(scene.yaw, yaw_before), "joystick moves without rotating camera")
	var emulated := InputEventMouseButton.new()
	emulated.device = InputEvent.DEVICE_ID_EMULATION
	emulated.button_index = MOUSE_BUTTON_LEFT
	emulated.position = world_point
	emulated.pressed = true
	scene._input(emulated)
	var mouse_drag := InputEventMouseMotion.new()
	mouse_drag.device = InputEvent.DEVICE_ID_EMULATION
	mouse_drag.position = world_point + Vector2(50, 0)
	mouse_drag.relative = Vector2(50, 0)
	scene._input(mouse_drag)
	check(is_equal_approx(scene.yaw, yaw_before) and scene.mouse_look_button == 0, "emulated mouse never rotates world camera")
	var camera_press := InputEventScreenTouch.new()
	camera_press.index = 2
	camera_press.position = world_point
	camera_press.pressed = true
	scene._input(camera_press)
	var camera_drag := InputEventScreenDrag.new()
	camera_drag.index = 2
	camera_drag.position = world_point + Vector2(40, 0)
	camera_drag.relative = Vector2(40, 0)
	scene._input(camera_drag)
	check(not is_equal_approx(scene.yaw, yaw_before) and is_equal_approx(scene.camera.position.z, zoom_before), "second finger rotates camera without joystick pinch")
	var movement_before: Vector2 = scene.joystick_vector
	var orphan := InputEventScreenDrag.new()
	orphan.index = 4
	orphan.position = world_point
	orphan.relative = Vector2(100, 0)
	var yaw_after: float = scene.yaw
	scene._input(orphan)
	check(is_equal_approx(scene.yaw, yaw_after) and scene.joystick_vector == movement_before, "drag without owned press cannot steal controls")
	press = InputEventScreenTouch.new()
	press.index = 0
	press.position = world_point
	press.pressed = false
	scene._input(press)
	check(scene.joystick_finger == -1 and scene.joystick_vector == Vector2.ZERO, "release outside joystick stops movement")
	scene._cancel_pointer_input()
	check(scene.touches.is_empty() and scene.pinch_distance == 0.0, "gesture cancellation clears all fingers")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_W
	key.pressed = true
	scene._input(key)
	check(scene._keyboard_movement().y < -0.9, "physical W moves forward")
	key = InputEventKey.new()
	key.physical_keycode = KEY_W
	key.pressed = false
	scene._input(key)
	check(scene._keyboard_movement() == Vector2.ZERO, "physical W release stops keyboard movement")
	# PC world clicks: use real camera projection against a known visible mob.
	scene.yaw = 0.0
	scene.camera_pivot.rotation = Vector3(scene.pitch, 0, 0)
	scene.camera_pivot.global_position = scene.player.global_position
	scene.camera.force_update_transform()
	var mob: Dictionary = game.mobs[0]
	var original_mob_position: Vector3 = mob.node.position
	var original_visible: bool = mob.node.visible
	mob.node.position = Vector3(scene.player.position.x, 0.0, scene.player.position.z - 3.0)
	mob.node.visible = true
	var mob_point: Vector2 = scene.camera.unproject_position(mob.node.position + Vector3.UP * 0.6)
	game.target = -1
	scene._world_click(mob_point, false)
	check(game.target == 0 and not game.auto_attack, "single mouse click selects visible monster without attacking")
	scene._world_click(mob_point, true)
	check(game.target == 0 and game.auto_attack and game.pending_skill == 0, "double click requests normal attack")
	game.auto_attack = false
	var attack_key := InputEventKey.new()
	attack_key.physical_keycode = KEY_F
	attack_key.pressed = true
	game._input(attack_key)
	check(game.auto_attack and game.pending_skill == 0, "physical F requests basic attack on selected monster")
	game.auto_attack = false
	mob.node.position = original_mob_position
	mob.node.visible = original_visible
	var ground: Vector3 = Vector3(scene.player.position.x + 2.5, 0.0, scene.player.position.z)
	var ground_point: Vector2 = scene.camera.unproject_position(ground)
	scene._world_click(ground_point, false)
	check(scene.click_destination != Vector3.INF and scene.click_destination.distance_to(ground) < 0.1, "ground click sets precise walking destination")
	var escape := InputEventKey.new()
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	scene._input(escape)
	check(scene.click_destination == Vector3.INF, "Escape cancels click movement")
	game.target = -1
	check(game.owner_gm_button.visible, "Offline Sandbox restores red GM button for local testing")
	check(game._can_use_gm(), "local offline GM is enabled without an online owner role")
	game._show_panel("GM")
	check(game.panel.visible, "Offline Sandbox GM panel is accessible")
	check(not game.network.is_gm, "offline GM does not imply online/server GM privilege")
	check(game.gm_choosers.size() == 3,"GM exposes all three selectors")
	check(game.gm_choosers.job.item_count == 4,"Novice plus three professions")
	check(not game.pointer_over_ui(Vector2(650,680)),"world space outside panel remains available")
	game.gm_choosers.job.get_popup().show()
	check(game.pointer_over_ui(Vector2(650,680)),"open dropdown reserves pointer outside parent panel")
	game.gm_choosers.job.get_popup().hide()
	check(game._gm_select("gender","Female",false) and state.gender == "Female","select Female")
	check(game._gm_select("gender","Male",false) and state.gender == "Male","select Male")
	for definition in state.balance.professions:
		check(game._gm_select("job",definition.id,false),"GM selects " + str(definition.id))
		check(state.selected_element == "" and state.equipped.weapon.id == definition.weapon and state.attack_range() == float(definition.range),"matching profession, weapon and fixed range")
	check(state.class_rank == 5,"profession test raises class minimum to five")
	check(state.inventory.size() == 1 and state.inventory[0].enhancement == 4,"original weapon preserved exactly once")
	check(game._gm_select("faction","Dark",false) and state.class_rank == 7,"Dark unlocked for GM")
	check(game._gm_select("faction","Light",false) and state.faction == "Light","switch Light")
	check(game._gm_select("faction","",false) and state.faction == "" and scene.joystick_base.color.a == 0,"clear faction removes faction ring")
	check(game._gm_select("job","",false) and state.selected_job == "" and state.equipped.weapon.id == "sword","Novice restores starter test weapon")
	check(not game._gm_select("gender","invalid",false),"invalid gender rejected")
	check(not game._gm_select("job","invalid",false),"invalid job rejected")
	check(not game._gm_select("faction","invalid",false),"invalid faction rejected")
	game.network.active = true
	game._set_gm_authorized(false)
	check(not game.owner_gm_button.visible and not game.panel.visible, "unverified online client cannot see or open GM")
	check(not game._gm_select("gender","Female",false) and state.gender == "Male","online GM mutations blocked")
	game.network.active = false
	game._set_gm_authorized(false)
	check(game.owner_gm_button.visible, "disconnect restores local GM button for sandbox testing")
	check(not game.network.is_gm, "disconnect does not grant server privilege")
	scene.queue_free()
	await process_frame
	print("GM TESTS: %d checks; %d failures" % [checks,failures])
	quit(1 if failures else 0)
