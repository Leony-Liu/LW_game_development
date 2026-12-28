## 将玩家长期模型映射为 PROFILE v3 数据，文件读写由 SaveManager 负责。
## 支持合法 v1、v2 副本迁移（消耗品三字段补空且不补赠品）；恢复在临时模型完成，失败不覆盖现有数据。
class_name PlayerProfileSaveModule
extends SaveModule

const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const Calculator = preload("res://PlayerLoadoutSystem/warehouse_calculator.gd")
const ConsumableCalc = preload("res://PlayerLoadoutSystem/consumable_calculator.gd")
const Weapon = preload("res://Scripts/RefCounted/WeaponInstance.gd")

var current: Profile
var staged: Profile
var _cards: Dictionary
var _weapons: Dictionary
var _loot_definitions: Dictionary
var _material_ids: Array[StringName] = []
var _initial_warehouse_limit_grams: int
var _calculator: Calculator
var _consumable_calc: ConsumableCalc

# 注入只读模板、仓库与消耗品定义及迁移补值依赖，不依赖全局加载顺序。
func _init(
	cards: Dictionary,
	weapons: Dictionary,
	loot_definitions: Dictionary,
	material_definitions: Dictionary,
	initial_warehouse_limit_grams: int,
	consumable_definitions: Dictionary = {}
) -> void:
	_cards = cards
	_weapons = weapons
	_loot_definitions = loot_definitions.duplicate()
	for key in material_definitions:
		_material_ids.append(StringName(key))
	_initial_warehouse_limit_grams = initial_warehouse_limit_grams
	_calculator = Calculator.new(loot_definitions, material_definitions)
	_consumable_calc = ConsumableCalc.new(consumable_definitions)

# 新档使用独立且稳定的模块键。
func get_module_key() -> String:
	return "player_profile"

# 活动标记不构成关卡检查点。
func supports_scope(scope: StringName) -> bool:
	return scope == &"PROFILE"

# PROFILE 当前为 v3，v1、v2 通过 migrate_save_data 迁移。
func get_schema_version(scope: StringName) -> int:
	return 3 if supports_scope(scope) else 0

# 将合法 v1 或 v2 副本转换为 v3，不修改原字典，由下次正常保存写回。
func migrate_save_data(scope: StringName, data: Variant) -> Dictionary:
	if scope != &"PROFILE" or not data is Dictionary:
		return {}
	var raw_version: Variant = data.get("schema_version")
	if not (raw_version is int or raw_version is float) or int(raw_version) != raw_version:
		return {}
	var version := int(raw_version)
	if version == 3:
		return data
	var migrated: Dictionary = data.duplicate(true)
	if version == 1:
		# v1 不含仓库字段，拒绝混合版本，避免补默认值时覆盖已有库存。
		if data.has("warehouse_loot") or data.has("warehouse_limit_grams") or _has_consumable_fields(data):
			return {}
		if _decode_v1(data) == null:
			return {}
		if _initial_warehouse_limit_grams < 1 or _initial_warehouse_limit_grams > Profile.MAX_COUNT:
			return {}
		migrated["warehouse_loot"] = {}
		migrated["warehouse_limit_grams"] = _initial_warehouse_limit_grams
	elif version == 2:
		if not data.has("warehouse_loot") or not data.has("warehouse_limit_grams") or _has_consumable_fields(data):
			return {}
		if _decode_v2(data) == null:
			return {}
	else:
		return {}
	# 旧档迁移只补空消耗品字段，绝不发放新档赠品。
	migrated["schema_version"] = 3
	migrated["warehouse_consumables"] = {}
	migrated["backpack_consumables"] = {}
	migrated["quick_slots"] = ["", "", "", ""]
	return migrated if validate_save_data(migrated) else {}

# 判断输入是否混入 v3 消耗品字段。
func _has_consumable_fields(data: Dictionary) -> bool:
	return data.has("warehouse_consumables") or data.has("backpack_consumables") or data.has("quick_slots")

# 仅读取即将提交的状态。
func can_save() -> bool:
	var data := staged if staged != null else current
	return data != null and _valid_warehouse(data.warehouse_loot) and _consumable_calc.validate_profile(data)

# 将实例转为有序字典，将仓库、消耗品与材料标识显式转换为 JSON 字符串键。
func get_save_data() -> Dictionary:
	var data := staged if staged != null else current
	if data == null:
		return {}
	var weapons: Array[Dictionary] = []
	for weapon in data.owned_weapons:
		weapons.append(weapon.to_dictionary())
	var balances := {}
	for id in data.materials:
		balances[String(id)] = data.materials[id]
	var warehouse := {}
	for id in data.warehouse_loot:
		warehouse[String(id)] = data.warehouse_loot[id]
	var consumables := {}
	for id in data.warehouse_consumables:
		consumables[String(id)] = data.warehouse_consumables[id]
	var backpack_consumables := {}
	for id in data.backpack_consumables:
		backpack_consumables[String(id)] = data.backpack_consumables[id]
	var slots: Array[String] = []
	for slot_id in data.quick_slots:
		slots.append(String(slot_id))
	return {
		"schema_version": get_schema_version(&"PROFILE"),
		"owned_weapons": weapons,
		"current_weapon_uid": data.current_weapon_uid,
		"expedition_was_active": data.expedition_was_active,
		"carried_limit_grams": data.carried_limit_grams,
		"storage_limit_grams": data.storage_limit_grams,
		"materials": balances,
		"warehouse_loot": warehouse,
		"warehouse_consumables": consumables,
		"backpack_consumables": backpack_consumables,
		"quick_slots": slots,
		"warehouse_limit_grams": data.warehouse_limit_grams,
		"soul": data.soul,
		"prototype_gold": data.prototype_gold,
	}

# JSON 数字只接受可以精确表示的非负整数。
func _count(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= Profile.MAX_COUNT and int(value) == value

# 校验战利品引用、正整数件数与可表示的总重量。
func _valid_warehouse(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var typed: Dictionary[StringName, int] = {}
	for key in raw:
		if not (key is String or key is StringName):
			return false
		var id := StringName(key)
		if typed.has(id) or not _count(raw[key]) or not _loot_definitions.has(id):
			return false
		typed[id] = int(raw[key])
	return _calculator.validate_inventory(typed) and _calculator.calculate_weight(typed) >= 0

# 新档必须保留原卡牌身份，不允许旧反序列化逻辑自动补 UID。
func _valid_weapon(raw: Variant) -> bool:
	if not raw is Dictionary or not _count(raw.get("weapon_id")) or not _weapons.has(int(raw.weapon_id)):
		return false
	for key in ["combat_deck", "reserve_deck"]:
		var deck: Variant = raw.get(key)
		if not deck is Dictionary or deck.get("container_id") != key or not deck.get("cards") is Array:
			return false
		for card in deck.cards:
			if not card is Dictionary or not card.get("unique_id") is String or card.unique_id.strip_edges().is_empty():
				return false
			if not _count(card.get("card_id")) or not _cards.has(int(card.card_id)) or not card.get("modifiers") is Array:
				return false
	return true

# 验证完整 v3 数据后再还原玩家模型。
func _decode(raw: Variant) -> Profile:
	return _decode_version(raw, 3)

# 仅供迁移预检 v1 数据。
func _decode_v1(raw: Variant) -> Profile:
	return _decode_version(raw, 1)

# 仅供迁移预检 v2 数据。
func _decode_v2(raw: Variant) -> Profile:
	return _decode_version(raw, 2)

# 按指定 schema 版本还原到独立模型。
func _decode_version(raw: Variant, version: int) -> Profile:
	if not raw is Dictionary:
		return null
	var raw_schema: Variant = raw.get("schema_version")
	if not (raw_schema is int or raw_schema is float) or int(raw_schema) != version or int(raw_schema) != raw_schema:
		return null
	if not raw.get("owned_weapons") is Array or not raw.get("current_weapon_uid") is String:
		return null
	if not raw.get("expedition_was_active") is bool or not raw.get("materials") is Dictionary:
		return null
	for key in ["carried_limit_grams", "storage_limit_grams", "soul", "prototype_gold"]:
		if not _count(raw.get(key)):
			return null
	if version >= 2:
		if not _count(raw.get("warehouse_limit_grams")) or int(raw.warehouse_limit_grams) < 1:
			return null
		if not _valid_warehouse(raw.get("warehouse_loot")):
			return null
	if version >= 3:
		if not _consumable_calc.validate_raw_map(raw.get("warehouse_consumables")):
			return null
		if not _consumable_calc.validate_raw_map(raw.get("backpack_consumables")):
			return null
		if not _consumable_calc.validate_raw_slots(raw.get("quick_slots")):
			return null
	var profile := Profile.new()
	profile.current_weapon_uid = raw.current_weapon_uid
	profile.expedition_was_active = raw.expedition_was_active
	profile.carried_limit_grams = int(raw.carried_limit_grams)
	profile.storage_limit_grams = int(raw.storage_limit_grams)
	profile.soul = int(raw.soul)
	profile.prototype_gold = int(raw.prototype_gold)
	if version >= 2:
		profile.warehouse_limit_grams = int(raw.warehouse_limit_grams)
		for key in raw.warehouse_loot:
			profile.warehouse_loot[StringName(key)] = int(raw.warehouse_loot[key])
	elif _initial_warehouse_limit_grams >= 1:
		# v1 尚无仓库字段，预检时借用注入的批准容量以满足模型正数约束。
		profile.warehouse_limit_grams = _initial_warehouse_limit_grams
	if version >= 3:
		for key in raw.warehouse_consumables:
			profile.warehouse_consumables[StringName(key)] = int(raw.warehouse_consumables[key])
		for key in raw.backpack_consumables:
			profile.backpack_consumables[StringName(key)] = int(raw.backpack_consumables[key])
		for index in Profile.QUICK_SLOT_COUNT:
			profile.quick_slots[index] = StringName(raw.quick_slots[index])
	for key in raw.materials:
		if not key is String or not _material_ids.has(StringName(key)) or not _count(raw.materials[key]):
			return null
		profile.materials[StringName(key)] = int(raw.materials[key])
	for entry in raw.owned_weapons:
		if not _valid_weapon(entry):
			return null
		var weapon := Weapon.from_dictionary(entry, _cards, _weapons)
		if weapon == null:
			return null
		profile.owned_weapons.append(weapon)
	return profile if _consumable_calc.validate_profile(profile) else null

# 预检不替换运行时模型。
func validate_save_data(data: Variant) -> bool:
	return _decode(data) != null

# 保留旧模块适配接口，协调器使用有返回值的恢复入口。
func load_save_data(data: Variant) -> void:
	if not try_load_save_data(data):
		push_error("[PlayerProfileSaveModule] 玩家档恢复失败。")

# 仅在完整恢复成功时替换长期状态。
func try_load_save_data(data: Variant) -> bool:
	if staged != null:
		return false
	var restored := _decode(data)
	if restored == null:
		return false
	current = restored
	return true

# 卸载时同时放弃未提交的候选，不删除文件。
func clear_data() -> void:
	current = null
	staged = null
