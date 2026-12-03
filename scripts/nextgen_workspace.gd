extends Control
# New four-tab workspace, backed by the existing offline GameState.
var owner_workspace: Control
var tab := 0
var lang := 0
var page := 0
var bank_page := 0
var selected := -1
var stored := -1
var gear := ""
var fashion := false
var stat := 0
var frame: Control
var body: Control
var money: LineEdit
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_viewport().size_changed.connect(_resize)
	rebuild()
func _resize() -> void:
	if not is_instance_valid(frame): return
	var v := get_viewport().get_visible_rect().size
	var s := minf(v.x / 960.0, v.y / 540.0)
	frame.scale = Vector2.ONE * s
	frame.position = Vector2(5*s, (v.y-393*s)/2)
func t(a: String,b: String,c: String) -> String:
	return [a,b,c][lang]
func style(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.border_color = Color("#777777")
	s.set_border_width_all(1)
	return s
func panel(parent: Control, p: Vector2, sz: Vector2) -> Panel:
	var n := Panel.new()
	n.position=p
	n.size=sz
	n.add_theme_stylebox_override("panel",style(Color(0.91,0.86,0.75,0.8)))
	n.set_meta("leo_fantasy_skin",true)
	parent.add_child(n)
	return n
func button(parent: Control, title: String, p: Vector2, sz: Vector2, action: Callable, color := Color("#e5d9be")) -> Button:
	var b := Button.new()
	b.text=title
	b.position=p
	b.size=sz
	b.add_theme_font_size_override("font_size",11)
	for state in ["normal","hover","pressed","focus","disabled"]:
		b.add_theme_stylebox_override(state,style(color))
	for state in ["font_color","font_hover_color","font_pressed_color","font_focus_color","font_disabled_color"]:
		b.add_theme_color_override(state,Color("#222222") if color != Color("#b83d3d") else Color.WHITE)
	b.set_meta("leo_fantasy_skin",true)
	parent.add_child(b)
	b.pressed.connect(action)
	return b
func label(parent: Control, title: String, p: Vector2, sz: Vector2) -> Label:
	var l := Label.new()
	l.text=title
	l.position=p
	l.size=sz
	l.add_theme_font_size_override("font_size",12)
	l.add_theme_color_override("font_color",Color("#222222"))
	parent.add_child(l)
	return l
func refresh() -> void:
	call_deferred("rebuild")
func rebuild() -> void:
	if is_instance_valid(frame):
		remove_child(frame)
		frame.queue_free()
	frame=panel(self,Vector2.ZERO,Vector2(710,393))
	_resize()
	var titles := [t("กระเป๋า","Inventory","背包"),t("คลังเก็บของ","Storage","仓库"),t("ข้อมูลตัวละคร","Character","角色"),t("สกิล","Skills","技能")]
	for i in range(4):
		button(frame,titles[i],Vector2(7+i*153,7),Vector2(149,28),func(): tab=i; selected=-1; refresh(),Color("#999999") if tab==i else Color("#e5d9be"))
	button(frame,["TH","EN","中文"][lang],Vector2(622,7),Vector2(42,28),func(): lang=(lang+1)%3; refresh())
	button(frame,"X",Vector2(670,7),Vector2(32,28),func(): owner_workspace.close_workspace(),Color("#b83d3d"))
	body=panel(frame,Vector2(7,41),Vector2(696,345))
	match tab:
		0: bag_view()
		1: storage_view()
		2: status_view()
		3: skills_view()
func slot(parent: Control,title: String,p: Vector2,sz: Vector2,action: Callable,locked := false) -> Button:
	return button(parent,title,p,sz,action,Color("#777777") if locked else Color.WHITE)
func item_grid(parent: Control,items: Array,pg: int,is_bank: bool) -> void:
	for i in range(100):
		var index := pg*100+i
		var caption := ""
		var locked := is_bank and pg>=2
		if locked: caption="🔒"
		elif index<items.size():
			var entry: Dictionary=items[index]
			caption=str(GameState.balance.items.get(entry.id,{}).get("icon","◆"))
		var b:=slot(parent,caption,Vector2(7+i%10*33,7+floori(i/10.0)*28),Vector2(29,25),func():
			if not locked:
				if is_bank: stored=index
				else: selected=index
				refresh()
		,locked)
		b.name = ("StorageSlot" if is_bank else "InventorySlot") + str(index)
		b.disabled = locked
		if index<items.size(): b.tooltip_text=str(GameState.balance.items.get(items[index].id,{}).get("name",""))
		if (stored if is_bank else selected)==index and not locked: b.add_theme_stylebox_override("normal",style(Color("#999999")))
	for i in range(4):
		var page_button := button(parent,str(i+1) if not is_bank or i<2 else "🔒",Vector2(7+i*34,290),Vector2(30,22),func():
			if is_bank: bank_page=i
			else: page=i
			refresh()
		,Color("#999999") if pg==i else Color("#e5d9be"))
		page_button.name = ("StoragePage" if is_bank else "InventoryPage") + str(i+1)
		page_button.disabled = is_bank and i>=2
	label(parent,"%d/%d"%[items.size(),200 if is_bank else 400],Vector2(250,290),Vector2(80,22))
func bag_view() -> void:
	var left:=panel(body,Vector2(0,0),Vector2(343,345))
	var right:=panel(body,Vector2(351,0),Vector2(345,345))
	button(left,t("อุปกรณ์","Equipment","装备"),Vector2(7,7),Vector2(160,22),func(): fashion=false; refresh())
	button(left,t("แฟชั่น","Fashion","时装"),Vector2(174,7),Vector2(160,22),func(): fashion=true; refresh())
	var keys:=["weapon","weapon_left","mask","cloak","loot_pet","hat","shirt","gloves","pants","shoes"]
	for i in range(10):
		var key: String=keys[i]
		if fashion: key="fashion_"+key
		gear_slot(left,key,Vector2(7 if i<5 else 305,35+i%5*33))
	for i in range(3): gear_slot(left,["buff_pet","mount","buff_other"][i],Vector2(120+i*34,205))
	if not fashion:
		for i in range(5): gear_slot(left,"buff_"+str(i),Vector2(86+i*34,274))
	button(left,t("ถอดอุปกรณ์ที่เลือก","Unequip selected","卸下装备"),Vector2(7,307),Vector2(327,19),func():
		if offline() and GameState.unequip(gear): GameState.save_game(); refresh()
	)
	label(left,"Cash: %d   Bonus Cash: —"%GameState.cash,Vector2(7,327),Vector2(320,17))
	item_grid(right,GameState.inventory,page,false)
	label(right,"Gold: %d G"%GameState.gold,Vector2(7,318),Vector2(160,22))
	button(right,t("สวมใส่","Equip","装备"),Vector2(180,316),Vector2(70,24),func():
		if offline() and selected>=0 and selected<GameState.inventory.size(): GameState.use_item(selected); GameState.save_game(); refresh()
	)
	button(right,t("จัดเรียง","Sort","整理"),Vector2(255,316),Vector2(80,24),func():
		if offline(): GameState.inventory.sort_custom(func(a,b): return str(a.id)<str(b.id)); selected=-1; GameState.save_game(); refresh()
	)
func gear_slot(parent: Control,key: String,p: Vector2) -> void:
	var entry: Dictionary=GameState.equipped.get(key,{})
	var b:=slot(parent,str(GameState.balance.items.get(entry.get("id",""),{}).get("icon","")),p,Vector2(30,30),func(): gear=key; refresh())
	b.tooltip_text=key
	if gear==key: b.add_theme_stylebox_override("normal",style(Color("#999999")))
func offline() -> bool:
	return not owner_workspace.game.network.active and not owner_workspace.game.network.connecting
func bank_items() -> Array:
	if not GameState.settings.has("nextgen_storage"): GameState.settings["nextgen_storage"]=[]
	return GameState.settings["nextgen_storage"]
func storage_view() -> void:
	var left:=panel(body,Vector2(0,0),Vector2(343,345))
	var right:=panel(body,Vector2(351,0),Vector2(345,345))
	item_grid(left,bank_items(),bank_page,true)
	item_grid(right,GameState.inventory,page,false)
	label(left,"Gold: %d G"%int(GameState.settings.get("nextgen_bank_gold",0)),Vector2(7,314),Vector2(150,20))
	button(left,t("จัดการเงิน","Manage Gold","管理金币"),Vector2(230,312),Vector2(105,20),money_popup)
	label(right,"Gold: %d G"%GameState.gold,Vector2(7,314),Vector2(150,20))
	button(left,t("ฝากไอเทม","Deposit","存入"),Vector2(7,332),Vector2(327,13),func():
		if offline() and selected>=0 and selected<GameState.inventory.size() and bank_items().size()<200:
			bank_items().append(GameState.inventory.pop_at(selected)); selected=-1; GameState.inventory_changed.emit(); GameState.save_game(); refresh()
	)
	button(right,t("ถอนไอเทม","Withdraw","取出"),Vector2(7,332),Vector2(327,13),func():
		if offline() and stored>=0 and stored<bank_items().size() and GameState.inventory.size()<400:
			GameState.inventory.append(bank_items().pop_at(stored)); stored=-1; GameState.inventory_changed.emit(); GameState.save_game(); refresh()
	)
func money_popup() -> void:
	var p:=panel(frame,Vector2(210,110),Vector2(290,160))
	label(p,t("จัดการเงิน","Manage Gold","管理金币"),Vector2(10,8),Vector2(220,22))
	button(p,"X",Vector2(255,5),Vector2(28,24),func(): p.queue_free(),Color("#b83d3d"))
	label(p,"Bag: %d   Storage: %d"%[GameState.gold,int(GameState.settings.get("nextgen_bank_gold",0))],Vector2(10,40),Vector2(270,22))
	money=LineEdit.new()
	money.position=Vector2(10,70)
	money.size=Vector2(270,28)
	p.add_child(money)
	for i in range(2):
		button(p,t("ฝาก","Deposit","存入") if i==0 else t("ถอน","Withdraw","取出"),Vector2(10+i*138,112),Vector2(132,30),func():
			if not offline() or not money.text.is_valid_int(): return
			var n:=money.text.to_int()
			var bank:=int(GameState.settings.get("nextgen_bank_gold",0))
			if n<=0 or n>(GameState.gold if i==0 else bank): return
			GameState.gold+=-n if i==0 else n
			GameState.settings["nextgen_bank_gold"]=bank+(n if i==0 else -n)
			GameState.save_game()
			refresh()
		)
func status_view() -> void:
	var left:=panel(body,Vector2(0,0),Vector2(343,345))
	var right:=panel(body,Vector2(351,0),Vector2(345,345))
	label(left,t("ตัวละคร 3D","3D Character","3D角色"),Vector2(110,90),Vector2(150,25))
	label(left,"Lv. %d\nClass: %s\nGender: %s"%[GameState.level,GameState.selected_job,GameState.gender],Vector2(15,220),Vector2(310,110))
	for i in range(3):
		button(right,[t("พื้นฐาน","Base","基础"),"PvE","PvP"][i],Vector2(7+i*110,7),Vector2(105,25),func(): stat=i; refresh())
	var rows: Array=["HP: %d / %d"%[GameState.hp,GameState.max_hp],"ATK: %d"%GameState.attack_power(),"DEF: %d"%GameState.defense(),"RUN: %d"%int(GameState.stamina)] if stat!=2 else ["PvP / PP — pending"]
	for i in range(rows.size()): label(right,rows[i],Vector2(12,48+i*32),Vector2(320,25))
func skills_view() -> void:
	var left:=panel(body,Vector2(0,0),Vector2(273,345))
	var right:=panel(body,Vector2(280,0),Vector2(416,345))
	label(left,t("ตัวอย่างอนิเมชัน","Animation preview","动画预览"),Vector2(55,100),Vector2(200,25))
	label(left,"3 / 7",Vector2(210,276),Vector2(60,20))
	var catalog:=GameState.skill_catalog()
	for i in range(7):
		var source:=GameState.skill_source(i)
		var caption:=str(i+1) if i<3 else "🔒"
		var b:=slot(left,caption,Vector2(7+i*37,300),Vector2(32,32),func(): 
			if i<3 and source>=0 and source<catalog.size(): skill_detail(source)
		,i>=3)
		if source>=0 and source<catalog.size(): b.tooltip_text=str(catalog[source].get("name",""))
	label(right,"SP: %d"%GameState.skill_points,Vector2(8,7),Vector2(200,20))
	var active:=0
	var passive:=0
	for i in range(catalog.size()):
		var skill: Dictionary=catalog[i]
		var is_passive:=str(skill.get("role","")).begins_with("passive_")
		var p:=Vector2(8+active%10*39,30+floori(active/10.0)*34)
		if is_passive:
			p=Vector2(8+passive%8*45,116+floori(passive/8.0)*34)
			passive+=1
		else: active+=1
		var b:=slot(right,str(i+1),p,Vector2(32,30),func(): skill_detail(i))
		b.tooltip_text=str(skill.get("name",""))
	label(right,"DMG / DEF",Vector2(8,92),Vector2(200,20))
	label(right,"PP — PvP (pending)",Vector2(8,205),Vector2(300,20))
	for i in range(12): slot(right,"",Vector2(8+i*33,230),Vector2(28,28),func(): pass,true)
	label(right,t("บัฟส่วนตัว","Self buffs","自身增益"),Vector2(8,278),Vector2(200,20))
	for i in range(3): slot(right,"",Vector2(8+i*35,300),Vector2(30,30),func(): pass,true)
func skill_detail(index: int) -> void:
	var skill: Dictionary=GameState.skill_catalog()[index]
	var p:=panel(frame,Vector2(190,95),Vector2(330,200))
	label(p,str(skill.get("name","")),Vector2(10,10),Vector2(270,25))
	button(p,"X",Vector2(295,5),Vector2(28,24),func(): p.queue_free(),Color("#b83d3d"))
	label(p,"Rank %d   CD %s s"%[GameState.skill_level(index),str(skill.get("cooldown",0))],Vector2(10,45),Vector2(300,25))
	button(p,t("อัปสกิล","Upgrade","升级"),Vector2(10,85),Vector2(310,30),func():
		if offline() and GameState.upgrade_skill(index): GameState.save_game(); refresh()
	)
	for i in range(3):
		button(p,str(i+1),Vector2(10+i*104,135),Vector2(100,35),func():
			if offline() and GameState.set_skill_slot(i,index): GameState.save_game(); refresh()
		)
