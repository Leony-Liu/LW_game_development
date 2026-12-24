## 将玩家长期模型映射为 PROFILE v1 数据，文件读写由 SaveManager 负责。
## 恢复在临时模型中完成，缺少内容或身份冲突时不覆盖现有数据。
class_name PlayerProfileSaveModule
extends SaveModule

const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const Weapon = preload("res://Scripts/RefCounted/WeaponInstance.gd")
var current: Profile
var staged: Profile
var _cards: Dictionary
var _weapons: Dictionary
var _material_ids: Array[StringName]

# 注入只读模板索引，不依赖全局加载顺序。
func _init(cards: Dictionary, weapons: Dictionary, material_ids: Array[StringName]) -> void:
	_cards = cards
	_weapons = weapons
	_material_ids = material_ids.duplicate()

# 新档使用独立且稳定的模块键。
func get_module_key() -> String:
	return "player_profile"

# 活动标记不构成关卡检查点。
func supports_scope(scope: StringName) -> bool:
	return scope == &"PROFILE"

# 不识别其他范围的版本。
func get_schema_version(scope: StringName) -> int:
	return 1 if supports_scope(scope) else 0

# 仅读取即将提交的状态。
func can_save() -> bool:
	var data := staged if staged != null else current
	return data != null and data.validate()

# 将实例转为有序字典，将材料标识显式转换为 JSON 字符串键。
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
	return {
		"schema_version": get_schema_version(&"PROFILE"),
		"owned_weapons": weapons,
		"current_weapon_uid": data.current_weapon_uid,
		"expedition_was_active": data.expedition_was_active,
		"carried_limit_grams": data.carried_limit_grams,
		"storage_limit_grams": data.storage_limit_grams,
		"materials": balances,
		"soul": data.soul,
		"prototype_gold": data.prototype_gold,
	}

# JSON 数字只接受可以精确表示的非负整数。
func _count(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= Profile.MAX_COUNT and int(value) == value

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

# 验证完整数据后再还原武器和卡牌容器。
func _decode(raw: Variant) -> Profile:
	if not raw is Dictionary or raw.get("schema_version") != 1:
		return null
	if not raw.get("owned_weapons") is Array or not raw.get("current_weapon_uid") is String:
		return null
	if not raw.get("expedition_was_active") is bool or not raw.get("materials") is Dictionary:
		return null
	for key in ["carried_limit_grams", "storage_limit_grams", "soul", "prototype_gold"]:
		if not _count(raw.get(key)):
			return null
	var profile := Profile.new()
	profile.current_weapon_uid = raw.current_weapon_uid
	profile.expedition_was_active = raw.expedition_was_active
	profile.carried_limit_grams = int(raw.carried_limit_grams)
	profile.storage_limit_grams = int(raw.storage_limit_grams)
	profile.soul = int(raw.soul)
	profile.prototype_gold = int(raw.prototype_gold)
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
