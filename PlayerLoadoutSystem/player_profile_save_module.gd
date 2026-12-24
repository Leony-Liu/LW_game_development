## 将玩家长期模型映射为 PROFILE v2 数据，文件读写由 SaveManager 负责。
## 支持合法 v1 副本补空库存与初始承重迁移；恢复在临时模型完成，失败不覆盖现有数据。
class_name PlayerProfileSaveModule
extends SaveModule

const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const Calculator = preload("res://PlayerLoadoutSystem/warehouse_calculator.gd")
const Weapon = preload("res://Scripts/RefCounted/WeaponInstance.gd")

var current: Profile
var staged: Profile
var _cards: Dictionary
var _weapons: Dictionary
var _loot_definitions: Dictionary
var _material_ids: Array[StringName] = []
var _initial_warehouse_limit_grams: int
var _calculator: Calculator

# 注入只读模板、仓库定义与迁移补值依赖，不依赖全局加载顺序。
func _init(
	cards: Dictionary,
	weapons: Dictionary,
	loot_definitions: Dictionary,
	material_definitions: Dictionary,
	initial_warehouse_limit_grams: int
) -> void:
	_cards = cards
	_weapons = weapons
	_loot_definitions = loot_definitions.duplicate()
	for key in material_definitions:
		_material_ids.append(StringName(key))
	_initial_warehouse_limit_grams = initial_warehouse_limit_grams
	_calculator = Calculator.new(loot_definitions, material_definitions)

# 新档使用独立且稳定的模块键。
func get_module_key() -> String:
	return "player_profile"

# 活动标记不构成关卡检查点。
func supports_scope(scope: StringName) -> bool:
	return scope == &"PROFILE"

# PROFILE 当前为 v2，v1 通过 migrate_save_data 迁移。
func get_schema_version(scope: StringName) -> int:
	return 2 if supports_scope(scope) else 0

# 仅将 v1 合法副本转换为 v2，不修改原字典，由下次正常保存写回。
func migrate_save_data(scope: StringName, data: Variant) -> Dictionary:
	if scope != &"PROFILE" or not data is Dictionary:
		return {}
	var version: Variant = data.get("schema_version")
	if version == 2:
		return data
	# v1 不含仓库字段，拒绝混合版本，避免补默认值时覆盖已有库存。
	if version != 1 or data.has("warehouse_loot") or data.has("warehouse_limit_grams"):
		return {}
	if _decode_v1(data) == null:
		return {}
	if _initial_warehouse_limit_grams < 1 or _initial_warehouse_limit_grams > Profile.MAX_COUNT:
		return {}
	var migrated: Dictionary = data.duplicate(true)
	migrated["schema_version"] = 2
	migrated["warehouse_loot"] = {}
	migrated["warehouse_limit_grams"] = _initial_warehouse_limit_grams
	return migrated if validate_save_data(migrated) else {}

# 仅读取即将提交的状态。
func can_save() -> bool:
	var data := staged if staged != null else current
	return data != null and data.validate() and _valid_warehouse(data.warehouse_loot)

# 将实例转为有序字典，将仓库与材料标识显式转换为 JSON 字符串键。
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
	return {
		"schema_version": get_schema_version(&"PROFILE"),
		"owned_weapons": weapons,
		"current_weapon_uid": data.current_weapon_uid,
		"expedition_was_active": data.expedition_was_active,
		"carried_limit_grams": data.carried_limit_grams,
		"storage_limit_grams": data.storage_limit_grams,
		"materials": balances,
		"warehouse_loot": warehouse,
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

# 验证完整 v2 数据后再还原玩家模型。
func _decode(raw: Variant) -> Profile:
	return _decode_version(raw, 2)

# 仅供迁移预检 v1 数据。
func _decode_v1(raw: Variant) -> Profile:
	return _decode_version(raw, 1)

# 按指定 schema 版本还原到独立模型。
func _decode_version(raw: Variant, version: int) -> Profile:
	if not raw is Dictionary or raw.get("schema_version") != version:
		return null
	if not raw.get("owned_weapons") is Array or not raw.get("current_weapon_uid") is String:
		return null
	if not raw.get("expedition_was_active") is bool or not raw.get("materials") is Dictionary:
		return null
	for key in ["carried_limit_grams", "storage_limit_grams", "soul", "prototype_gold"]:
		if not _count(raw.get(key)):
			return null
	if version == 2:
		if not _count(raw.get("warehouse_limit_grams")) or int(raw.warehouse_limit_grams) < 1:
			return null
		if not _valid_warehouse(raw.get("warehouse_loot")):
			return null
	var profile := Profile.new()
	profile.current_weapon_uid = raw.current_weapon_uid
	profile.expedition_was_active = raw.expedition_was_active
	profile.carried_limit_grams = int(raw.carried_limit_grams)
	profile.storage_limit_grams = int(raw.storage_limit_grams)
	profile.soul = int(raw.soul)
	profile.prototype_gold = int(raw.prototype_gold)
	if version == 2:
		profile.warehouse_limit_grams = int(raw.warehouse_limit_grams)
		for key in raw.warehouse_loot:
			profile.warehouse_loot[StringName(key)] = int(raw.warehouse_loot[key])
	elif _initial_warehouse_limit_grams >= 1:
		# v1 尚无仓库字段，预检时借用注入的批准容量以满足模型正数约束。
		profile.warehouse_limit_grams = _initial_warehouse_limit_grams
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
	return profile if profile.validate() else null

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
