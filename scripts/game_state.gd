extends Node
## Offline sandbox state. Never accepted as multiplayer authority.
signal progression_changed
signal inventory_changed
signal appearance_changed
const MAX_CLASS := 10
const MAX_LEVEL := 100
const SKILL_MAX_LEVEL := 10
const ELEMENTS := ["Earth", "Water", "Wind", "Fire", "Lightning", "Wood"]
const RARITIES := ["Common", "Uncommon", "Rare", "Epic", "Legendary"]
const SAVE_PATH := "user://character_v1.json"
# Cosmetic fashion and companions are display-only and must not grant combat stats.
const COMBAT_EQUIPMENT_SLOTS := ["weapon", "weapon_left", "hat", "shirt", "gloves", "pants", "shoes", "ring", "bracelet_left", "accessory", "bracelet_right", "ring_right"]
# Separate from 19 character/mount/fashion slots: pet gear never alters player combat.
const PET_ACCESSORY_SLOTS := ["pet_necklace", "pet_ring", "pet_collar", "pet_armor", "pet_wings", "pet_charm"]
var balance: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/balance.json"))
var class_rank := 0
var level := 1
var exp := 0
var gold := 150
var cash := 30
var selected_element := ""
var selected_path := ""
var selected_job := ""
var faction := ""
var gender := "Male"
var hp := 100
var max_hp := 100
var stamina := 100.0
var max_stamina := 100
var inventory: Array[Dictionary] = []
var equipped: Dictionary = {}
var pet_equipped: Dictionary = {}
var pet_level := 1
var pet_exp := 0
var pet_stage := 1
var pet_enabled := true
var quest_state := "available"
var quest_kills := 0
var advancement_ready := false
var map_index := 0
var location := [0.0, 1.0, 0.0]
var buffs: Dictionary = {}
var settings := {"quality":"Medium", "ui_scale":1.0, "button_offsets":{}}
var skill_mode := "Target"
var skill_loadout := [0, 1, 2]
var job_skill_loadout := [0, 1, 2]
var skill_points := 0
var skill_levels: Dictionary = {}
const LAB_PATH := "user://skill_lab_v1.json"
var lab_overrides: Dictionary = {}

func _ready() -> void:
	_load_lab()
	if not load_game():
		add_item("potion", 5)
		add_item("sword")
		add_item("shirt")
		add_item("ore", 3)
	_recalculate_stats(false)

func exp_required() -> int:
	return int(balance.exp_base) + (level - 1) * int(balance.exp_per_level) + class_rank * int(balance.exp_per_class)

func add_exp(amount: int) -> void:
	if amount <= 0 or (class_rank == MAX_CLASS and level == MAX_LEVEL):
		return
	exp += amount * (2 if buff_active("exp") else 1)
	while level < MAX_LEVEL and exp >= exp_required():
		exp -= exp_required()
		level += 1
		skill_points += 1
		_recalculate_stats()
	if level == MAX_LEVEL:
		exp = 0
	progression_changed.emit()

func can_advance_class() -> bool:
	return level == MAX_LEVEL and class_rank < MAX_CLASS and (class_rank > 2 or advancement_ready)

func advance_class() -> bool:
	if not can_advance_class():
		return false
	class_rank += 1
	level = 1
	exp = 0
	advancement_ready = false
	if class_rank <= 2:
		quest_state = "available"
		quest_kills = 0
	_recalculate_stats()
	progression_changed.emit()
	appearance_changed.emit()
	return true

func select_element(element: String) -> bool:
	if not selected_job.is_empty() and element != selected_element:
		return false
	if class_rank < 3 or not ELEMENTS.has(element):
		return false
	if selected_element != element:
		selected_job = ""
	selected_element = element
	selected_path = element
	progression_changed.emit()
	return true

func select_path(value: String) -> bool:
	if class_rank < 3 or value not in balance.paths:
		return false
	selected_path = value
	appearance_changed.emit()
	return true

func select_job(job: String) -> bool:
	if not selected_job.is_empty():
		return selected_job == job
	var definition := job_definition(job)
	if class_rank < 5 or definition.is_empty():
		return false
	var old_slots: Array = []
	for slot in ["weapon","weapon_left"]:
		if equipped.has(slot): old_slots.append(slot)
	if inventory.size() + old_slots.size() > 400: return false
	for slot in old_slots:
		inventory.append(equipped[slot])
		equipped.erase(slot)
	selected_job = job
	selected_element = ""
	selected_path = ""
	job_skill_loadout = [0, 1, 2]
	equipped["weapon"] = {"id":definition.weapon,"count":1,"enhancement":0}
	appearance_changed.emit()
	progression_changed.emit()
	return true

# Offline development entry point. The future in-world NPC can call the same
# transaction after validating its own progression rules.
func choose_test_character(new_gender: String, job: String) -> bool:
	var definition := job_definition(job)
	if new_gender not in ["Male","Female"] or definition.is_empty(): return false
	var main: Dictionary = equipped.get("weapon", {})
	var item: Dictionary = balance.items.get(main.get("id", ""), {})
	if selected_job != job or item.get("profession", "") != job:
		var to_return: Array[String] = []
		for slot in ["weapon","weapon_left"]:
			if equipped.has(slot):
				var entry: Dictionary = equipped[slot]
				if not entry.get("selection_starter", false) or int(entry.get("enhancement",0)) > 0:
					to_return.append(slot)
		var starter_index := -1
		for i in range(inventory.size()):
			if inventory[i].id == definition.weapon:
				starter_index = i
				break
		if inventory.size() + to_return.size() - (1 if starter_index >= 0 else 0) > 400:
			return false
		var starter := {"id":definition.weapon,"count":1,"enhancement":0,"selection_starter":true}
		if starter_index >= 0:
			starter = inventory[starter_index].duplicate(true)
			inventory.remove_at(starter_index)
		for slot in to_return:
			inventory.append(equipped[slot])
		equipped.erase("weapon")
		equipped.erase("weapon_left")
		equipped.weapon = starter
	if selected_job != job:
		job_skill_loadout = [0,1,2]
	gender = new_gender
	selected_job = job
	selected_element = ""
	selected_path = ""
	_recalculate_stats(false)
	inventory_changed.emit()
	appearance_changed.emit()
	progression_changed.emit()
	return true

func select_faction(value: String) -> bool:
	if class_rank < 7 or value not in ["Light", "Dark"]:
		return false
	faction = value
	progression_changed.emit()
	return true

func height_meters() -> float:
	var ceiling: float = balance.height_male_max if gender == "Male" else balance.height_female_max
	return lerpf(float(balance.height_min), ceiling, float(class_rank * 100 + level - 1) / 1099.0)

func buff_active(id: String) -> bool:
	return float(buffs.get(id, 0)) > Time.get_unix_time_from_system()

func attack_power() -> int:
	var enhancement := 0
	for slot_id in equipped:
		if str(slot_id) in COMBAT_EQUIPMENT_SLOTS and (slot_id != "weapon_left" or can_equip_weapon(equipped[slot_id].id)):
			var item: Dictionary = equipped[slot_id]
			enhancement += int(item.get("enhancement", 0))
	return int((int(balance.attack_base) + level * int(balance.attack_per_level) + class_rank * int(balance.attack_per_class) + enhancement * 2) * (1.2 if buff_active("attack") else 1.0) * (1.0 + passive_bonus("attack")))

func defense() -> int:
	var armor_count := 0
	for slot_id in equipped:
		if str(slot_id) in COMBAT_EQUIPMENT_SLOTS and (slot_id != "weapon_left" or can_equip_weapon(equipped[slot_id].id)):
			armor_count += 1
	return int((int(balance.defense_base) + level + armor_count * 2) * (1.2 if buff_active("defense") else 1.0) * (1.0 + passive_bonus("defense")))

func add_item(id: String, count: int = 1) -> bool:
	if id not in balance.items or count <= 0:
		return false
	var limit: int = balance.items[id].stack
	var free := (400 - inventory.size()) * limit
	for slot in inventory:
		if slot.id == id:
			free += limit - int(slot.count)
	if free < count:
		return false # Transactional: never partially grant on failure.
	for slot in inventory:
		if slot.id == id and int(slot.count) < limit:
			var n := mini(count, limit - int(slot.count))
			slot.count = int(slot.count) + n
			count -= n
	while count > 0:
		var n := mini(count, limit)
		inventory.append({"id":id,"count":n,"enhancement":0})
		count -= n
	inventory_changed.emit()
	return true

func remove_item(index: int, count: int = 1) -> bool:
	if index < 0 or index >= inventory.size() or count <= 0 or int(inventory[index].count) < count:
		return false
	inventory[index].count = int(inventory[index].count) - count
	if int(inventory[index].count) == 0:
		inventory.remove_at(index)
	inventory_changed.emit()
	return true

func buy(id: String, count: int = 1) -> bool:
	if id not in balance.items or count < 1 or count > 99:
		return false
	var item: Dictionary = balance.items[id]
	if item.get("retired",false): return false
	var cost := int(item.price) * count
	var is_cash := bool(item.get("cash", false))
	if (cash if is_cash else gold) < cost or not add_item(id, count):
		return false
	if is_cash:
		cash -= cost
	else:
		gold -= cost
	return true

func sell(index: int, count: int) -> bool:
	if index < 0 or index >= inventory.size() or count < 1 or count > int(inventory[index].count):
		return false
	var value := int(balance.items[inventory[index].id].sell) * count
	if not remove_item(index, count):
		return false
	gold += value
	return true

# Transactional multi-select sale. Validates every quantity and slot before changing
# the player's inventory or currency, then removes items from highest index down.
# This function is offline-only; authoritative multiplayer sales remain server-owned.
func sell_many(selections: Dictionary) -> int:
	if selections.is_empty() or selections.size() > 400:
		return -1
	var sales: Array[Dictionary] = []
	var total := 0
	for raw_index in selections:
		if typeof(raw_index) != TYPE_INT:
			return -1
		var index: int = int(raw_index)
		if index < 0 or index >= inventory.size():
			return -1
		if typeof(selections[raw_index]) != TYPE_INT:
			return -1
		var amount: int = int(selections[raw_index])
		var slot: Dictionary = inventory[index]
		if amount <= 0 or amount > int(slot.get("count", 0)):
			return -1
		var id: String = str(slot.get("id", ""))
		if not balance.items.has(id):
			return -1
		var value: int = int(balance.items[id].get("sell", 0))
		if value <= 0 or value * amount > 1000000000 or total > 1000000000 - value * amount:
			return -1
		total += value * amount
		sales.append({"index":index,"amount":amount})
	sales.sort_custom(func(a,b): return int(a.index) > int(b.index))
	for sale in sales:
		var index: int = int(sale.index)
		inventory[index].count = int(inventory[index].count) - int(sale.amount)
		if int(inventory[index].count) == 0:
			inventory.remove_at(index)
	gold += total
	inventory_changed.emit()
	return total

func equip_pet_item(index: int) -> bool:
	if index < 0 or index >= inventory.size():
		return false
	var saved: Dictionary = inventory[index].duplicate(true)
	var definition: Dictionary = balance.items.get(str(saved.get("id", "")), {})
	var slot_id: String = str(definition.get("slot", ""))
	if str(definition.get("kind", "")) != "pet_equipment" or slot_id not in PET_ACCESSORY_SLOTS or int(saved.get("count", 0)) != 1:
		return false
	if not remove_item(index):
		return false
	if pet_equipped.has(slot_id):
		inventory.append(pet_equipped[slot_id])
	pet_equipped[slot_id] = saved
	inventory_changed.emit()
	return true

func unequip_pet_item(slot_id: String) -> bool:
	if slot_id not in PET_ACCESSORY_SLOTS or not pet_equipped.has(slot_id) or inventory.size() >= 400:
		return false
	inventory.append(pet_equipped[slot_id])
	pet_equipped.erase(slot_id)
	inventory_changed.emit()
	return true

func pet_bonus() -> Dictionary:
	var totals := {"power":0, "defense":0, "loot_radius":0.0}
	for slot_id in PET_ACCESSORY_SLOTS:
		if not pet_equipped.has(slot_id):
			continue
		var entry: Dictionary = pet_equipped[slot_id]
		var definition: Dictionary = balance.items.get(str(entry.get("id", "")), {})
		if str(definition.get("slot", "")) != slot_id or str(definition.get("kind", "")) != "pet_equipment":
			continue
		totals.power += int(definition.get("pet_power", 0))
		totals.defense += int(definition.get("pet_defense", 0))
		totals.loot_radius += float(definition.get("pet_loot_radius", 0.0))
	return totals

func pet_pickup_radius() -> float:
	# The pet's pickup bonus applies only when a loot pet is actually equipped.
	if not equipped.has("loot_pet"):
		return 4.0
	return clampf(4.0 + float(pet_bonus().loot_radius), 4.0, 8.0)

func use_item(index: int) -> String:
	if index < 0 or index >= inventory.size():
		return "Invalid item"
	var saved: Dictionary = inventory[index].duplicate(true)
	var item: Dictionary = balance.items[saved.id]
	if hp <= 0 and item.kind not in ["revive", "warp"]:
		return "Revive first"
	match str(item.kind):
		"pet_equipment":
			if not equip_pet_item(index):
				return "Pet equipment cannot be equipped"
		"equipment":
			var slot: String = item.slot
			if slot in ["weapon","weapon_left"] and not can_equip_weapon(saved.id):
				return "อาวุธไม่ตรงสายหรือไม่เข้าคู่"
			if slot == "weapon" and equipped.has("weapon_left") and not item.get("compatible", []).has(equipped.weapon_left.id):
				if inventory.size() >= 400 and equipped.has("weapon"): return "Bag full"
				inventory.append(equipped.weapon_left)
				equipped.erase("weapon_left")
			remove_item(index)
			if slot in equipped:
				inventory.append(equipped[slot])
			equipped[slot] = saved
			appearance_changed.emit()
		"heal":
			hp = mini(max_hp, hp + int(item.value))
			remove_item(index)
		"stamina":
			stamina = minf(max_stamina, stamina + float(item.value))
			remove_item(index)
		"buff":
			buffs[item.buff] = maxf(Time.get_unix_time_from_system(), float(buffs.get(item.buff, 0))) + float(item.duration)
			remove_item(index)
			_recalculate_stats(false)
		"revive":
			if hp > 0:
				return "Already alive"
			hp = max_hp
			remove_item(index)
		"warp":
			remove_item(index)
			return "warp"
		_:
			return "Crafting material"
	inventory_changed.emit()
	return "Used " + str(item.name)

func unequip(slot: String) -> bool:
	if slot not in equipped or inventory.size() >= 400:
		return false
	if slot == "weapon" and equipped.has("weapon_left"):
		if inventory.size() >= 199: return false
		inventory.append(equipped.weapon_left)
		equipped.erase("weapon_left")
	inventory.append(equipped[slot])
	equipped.erase(slot)
	appearance_changed.emit()
	inventory_changed.emit()
	return true

func enhance(slot: String) -> bool:
	if slot not in equipped or int(equipped[slot].enhancement) >= 10 or gold < 50:
		return false
	for i in range(inventory.size()):
		if inventory[i].id == "ore":
			remove_item(i)
			gold -= 50
			equipped[slot].enhancement = int(equipped[slot].enhancement) + 1
			return true
	return false

func record_kill() -> void:
	if quest_state == "active":
		quest_kills = mini(5, quest_kills + 1)
	pet_exp += 20
	while pet_exp >= pet_level * 50 and pet_level < 100:
		pet_exp -= pet_level * 50
		pet_level += 1
	pet_stage = mini(5, 1 + int((pet_level - 1) / 20.0))

func interact_quest() -> String:
	if quest_state == "available":
		quest_state = "active"
		return "Starter Hunt accepted: defeat 5 monsters"
	if quest_state == "active" and quest_kills >= 5:
		quest_state = "complete"
		gold += 100
		add_exp(300)
		advancement_ready = true
		return "Quest complete: +300 EXP, +100 Gold; advancement unlocked"
	return "Starter Hunt: %d / 5" % quest_kills

func _recalculate_stats(heal: bool = true) -> void:
	max_hp = int((int(balance.hp_base) + (level - 1) * int(balance.hp_per_level) + class_rank * int(balance.hp_per_class)) * (1.2 if buff_active("hp") else 1.0) * (1.0 + passive_bonus("hp")))
	max_stamina = int((int(balance.stamina_base) + (level - 1) * int(balance.stamina_per_level) + class_rank * int(balance.stamina_per_class)) * (1.0 + passive_bonus("stamina")))
	hp = max_hp if heal else clampi(hp, 0, max_hp)
	stamina = max_stamina if heal else clampf(stamina, 0, max_stamina)

func save_game() -> bool:
	var data := {"version":1}
	for key in _save_keys():
		data[key] = get(key)
	var file := FileAccess.open(SAVE_PATH + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data))
	file.close()
	return DirAccess.rename_absolute(SAVE_PATH + ".tmp", SAVE_PATH) == OK

func _save_keys() -> Array:
	return ["class_rank","level","exp","gold","cash","selected_element","selected_path","selected_job","faction","gender","hp","stamina","inventory","equipped","pet_equipped","pet_level","pet_exp","pet_stage","pet_enabled","quest_state","quest_kills","advancement_ready","map_index","location","settings","buffs","skill_mode","skill_loadout","job_skill_loadout","skill_points","skill_levels"]

func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not data is Dictionary or data.get("version") != 1:
		return false
	# Offline data only; clamp corrupt saves, never upload as online truth.
	for key in _save_keys():
		if key in data and key != "inventory":
			set(key, data[key])
	inventory.clear()
	for item in data.get("inventory", []):
		if item is Dictionary and item.get("id", "") in balance.items and inventory.size() < 400:
			item.count = clampi(int(item.get("count", 1)), 1, int(balance.items[item.id].stack))
			inventory.append(item)
	# Legacy saves have no pet slots. Validate any new entries on load so a
	# corrupted offline save cannot masquerade as a character equipment slot.
	if not pet_equipped is Dictionary:
		pet_equipped = {}
	for slot_id in pet_equipped.keys():
		var entry: Variant = pet_equipped[slot_id]
		if slot_id not in PET_ACCESSORY_SLOTS or not entry is Dictionary:
			pet_equipped.erase(slot_id)
			continue
		var definition: Dictionary = balance.items.get(str(entry.get("id", "")), {})
		if definition.get("kind", "") != "pet_equipment" or definition.get("slot", "") != slot_id:
			pet_equipped.erase(slot_id)
	class_rank = clampi(class_rank, 0, 10)
	level = clampi(level, 1, 100)
	map_index = clampi(map_index, 0, 4)
	# Pre-skill-system saves receive earned points for past levels/classes.
	if not data.has("skill_points"):
		skill_points = maxi(0, class_rank * (MAX_LEVEL - 1) + level - 1)
	skill_points = clampi(int(skill_points), 0, 1100)
	if not skill_levels is Dictionary:
		skill_levels = {}
	var safe_levels: Dictionary = {}
	for key in skill_levels:
		if str(key).length() <= 90 and typeof(skill_levels[key]) in [TYPE_INT, TYPE_FLOAT]:
			safe_levels[str(key)] = clampi(int(skill_levels[key]), 0, SKILL_MAX_LEVEL)
	skill_levels = safe_levels
	if not job_skill_loadout is Array or job_skill_loadout.size() != 3:
		job_skill_loadout = [0, 1, 2]
	for i in range(3):
		job_skill_loadout[i] = clampi(int(job_skill_loadout[i]), 0, 9)
	_migrate_profession()
	return true

func _migrate_profession() -> void:
	if not balance.legacy_jobs.has(selected_job): return
	var old_job := selected_job
	selected_job = str(balance.legacy_jobs[old_job])
	selected_element = ""
	selected_path = ""
	var old_weapon: String = str(equipped.get("weapon", {}).get("id", ""))
	var replacement: String = str(balance.legacy_weapons.get(old_weapon, old_weapon))
	if equipped.has("weapon"):
		if balance.items.get(replacement, {}).get("profession", "") != selected_job:
			replacement = str(job_definition().weapon)
		equipped.weapon.id = replacement
	if equipped.has("weapon_left") and not balance.items.get(replacement, {}).get("compatible", []).has(equipped.weapon_left.id) and inventory.size() < 400:
		inventory.append(equipped.weapon_left)
		equipped.erase("weapon_left")
	for key in skill_levels.keys():
		var prefix := "job:%s:" % old_job
		if str(key).begins_with(prefix):
			var source := int(str(key).trim_prefix(prefix))
			var new_key := skill_key(source)
			skill_levels[new_key] = maxi(int(skill_levels.get(new_key, 0)), int(skill_levels[key]))

func weapon_type() -> int:
	return int(balance.items.get(equipped.get("weapon", {}).get("id", ""), {}).get("weapon_type", 1))

func attack_range() -> float:
	return float(job_definition().get("range", balance.skills[0].range))

func can_equip_weapon(id: String) -> bool:
	var item: Dictionary = balance.items.get(id, {})
	if item.is_empty() or item.get("retired", false): return false
	if selected_job.is_empty(): return id == "sword"
	if item.get("profession", "") != selected_job: return false
	if item.slot == "weapon_left":
		var main: Dictionary = balance.items.get(equipped.get("weapon", {}).get("id", ""), {})
		return main.get("compatible", []).has(id)
	return item.slot == "weapon"

func job_definition(id: String = selected_job) -> Dictionary:
	for job in balance.professions:
		if job.id == id:
			return job
	return {}

# Each class owns its own skills; the 3 hotbar slots reference this catalog.
# Profession catalogs have 10 active + 4 passive skills (14 total).
func lab_skill(job: String, mode: int, source: int, include_override := true) -> Dictionary:
	var catalog: Array = balance.profession_skills.get("%s:%d" % [job,mode],[])
	if source < 0 or source >= catalog.size(): return {}
	var skill: Dictionary = catalog[source].duplicate(true)
	if include_override and not OS.has_feature("web"):
		var patch: Dictionary = lab_overrides.get("%s:%d:%d" % [job,mode,source],{})
		skill.merge(patch,true)
	return skill

func set_lab_skill(job: String, mode: int, source: int, patch: Dictionary) -> bool:
	if OS.has_feature("web"): return false
	var original := lab_skill(job,mode,source,false)
	if original.is_empty() or float(original.get("power",0)) <= 0 or source >= 10: return false
	var sanitized := {
		"range":clampf(float(patch.get("range",original.range)),0.5,20.0),
		"radius":clampf(float(patch.get("radius",original.radius)),0.5,10.0) if mode == 1 else 0.0,
		"shape":str(patch.get("shape","circle")) if str(patch.get("shape","circle")) in ["circle","cone","line"] and mode == 1 else "circle",
		"center":"self" if patch.get("center","target") == "self" and mode == 1 else "target",
		"angle":clampf(float(patch.get("angle",90)),15.0,180.0),
		"power":clampf(float(patch.get("power",original.power)),0.1,10.0),
		"cooldown":clampf(float(patch.get("cooldown",original.cooldown)),0.1,60.0),
		"hits":clampi(int(patch.get("hits",1)),1,10)}
	lab_overrides["%s:%d:%d" % [job,mode,source]] = sanitized
	return true

func save_lab() -> bool:
	if OS.has_feature("web"): return false
	var file := FileAccess.open(LAB_PATH,FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify(lab_overrides))
	file.close()
	return true

func _load_lab() -> void:
	if OS.has_feature("web"): return
	if not FileAccess.file_exists(LAB_PATH): return
	var loaded: Variant = JSON.parse_string(FileAccess.get_file_as_string(LAB_PATH))
	if not loaded is Dictionary: return
	for key in loaded:
		var parts := str(key).split(":")
		if parts.size() == 3 and loaded[key] is Dictionary:
			set_lab_skill(parts[0],int(parts[1]),int(parts[2]),loaded[key])

func lab_export() -> String:
	var catalogs: Dictionary = balance.profession_skills.duplicate(true)
	for job in ["Red","Blue","Purple"]:
		for mode in [1,2]:
			var key := "%s:%d" % [job,mode]
			for source in range(catalogs[key].size()):
				catalogs[key][source] = lab_skill(job,mode,source)
	return JSON.stringify({"profession_skills":catalogs}, "\t")

func skill_catalog() -> Array:
	var catalog_key := "%s:%d" % [selected_job, weapon_type()]
	if balance.profession_skills.has(catalog_key):
		var result: Array = []
		for source in range(balance.profession_skills[catalog_key].size()):
			result.append(lab_skill(selected_job,weapon_type(),source))
		return result
	if class_rank >= 3 and not selected_element.is_empty() and balance.element_skills.has(selected_element):
		return balance.element_skills[selected_element]
	return balance.skills.slice(1, 4)

func skill_source(slot: int) -> int:
	if slot < 0 or slot >= 3:
		return -1
	if not selected_job.is_empty():
		return int(job_skill_loadout[slot])
	if class_rank >= 3 and not selected_element.is_empty():
		return int(skill_loadout[slot])
	return slot

func skill_key(source: int) -> String:
	if not selected_job.is_empty():
		return "job:%s:%d" % [selected_job, source]
	if class_rank >= 3 and not selected_element.is_empty():
		return "element:%s:%d" % [selected_element, source]
	return "novice:%d" % source

func skill_level(source: int) -> int:
	var catalog := skill_catalog()
	if source < 0 or source >= catalog.size():
		return 0
	var base: int = 0 if str(catalog[source].get("role", "")).begins_with("passive_") else 1
	return clampi(int(skill_levels.get(skill_key(source), base)), base, SKILL_MAX_LEVEL)

func skill_gold_cost(source: int) -> int:
	if source < 0 or source >= skill_catalog().size():
		return -1
	var current := skill_level(source)
	if current >= SKILL_MAX_LEVEL:
		return -1
	# Test values: 1 skill point + gold for every upgrade.
	return 40 + 25 * current + 10 * current * current

func can_upgrade_skill(source: int) -> bool:
	var cost := skill_gold_cost(source)
	return cost > 0 and skill_points >= 1 and gold >= cost

func upgrade_skill(source: int) -> bool:
	if not can_upgrade_skill(source):
		return false
	var cost := skill_gold_cost(source)
	gold -= cost
	skill_points -= 1
	skill_levels[skill_key(source)] = skill_level(source) + 1
	_recalculate_stats(false)
	progression_changed.emit()
	inventory_changed.emit()
	return true

func passive_bonus(stat: String) -> float:
	if selected_job.is_empty():
		return 0.0
	var catalog := skill_catalog()
	var bonus := 0.0
	for i in range(catalog.size()):
		if str(catalog[i].get("role", "")) == "passive_" + stat:
			bonus += float(skill_level(i)) * (0.04 if stat == "hp" else 0.03)
	return bonus

func can_equip_skill(slot: int, source: int) -> bool:
	var catalog := skill_catalog()
	if slot < 0 or slot > 2 or source < 0 or source >= catalog.size():
		return false
	if str(catalog[source].get("role", "")).begins_with("passive_"):
		return false
	if not selected_job.is_empty():
		return true
	return class_rank >= 3 and not selected_element.is_empty()

func set_skill_slot(slot: int, source: int) -> bool:
	if not can_equip_skill(slot, source):
		return false
	var slots: Array = job_skill_loadout if not selected_job.is_empty() else skill_loadout
	var other: int = slots.find(source)
	if other >= 0 and other != slot:
		slots[other] = slots[slot] # Swap instead of creating duplicate hotbar skills.
	slots[slot] = source
	progression_changed.emit()
	return true

func skill_definition(index: int) -> Dictionary:
	if index == 0 or index < 0 or index > 3:
		var basic: Dictionary = balance.skills[0].duplicate(true)
		basic.range = attack_range()
		return basic
	var catalog := skill_catalog()
	var source := skill_source(index - 1)
	if source < 0 or source >= catalog.size():
		return balance.skills[index]
	var definition: Dictionary = catalog[source].duplicate(true)
	var level_value := skill_level(source)
	definition["level"] = level_value
	if not str(definition.get("role", "")).begins_with("passive_"):
		definition["power"] = float(definition.get("power", 1.0)) * (1.0 + 0.12 * float(maxi(0, level_value - 1)))
	return definition
