## 表示一个本地玩家的长期状态，不访问文件或场景树。
## 牌组编辑与结算先操作独立副本，持久化成功才替换当前状态。
class_name PlayerProfile
extends RefCounted

const Weapon = preload("res://Scripts/RefCounted/WeaponInstance.gd")
const MAX_COUNT := 9007199254740991

var owned_weapons: Array[Weapon] = []
var current_weapon_uid := ""
var expedition_was_active := false
var carried_limit_grams := 2000
var storage_limit_grams := 5000
var materials: Dictionary[StringName, int] = {}
var warehouse_loot: Dictionary[StringName, int] = {}
var warehouse_limit_grams := 0
var soul := 0
# 原型高脚杯独立计数，不属于正式材料。
var prototype_gold := 0

# 仅在本模型内部返回原对象。
func get_current_weapon() -> Weapon:
	for weapon in owned_weapons:
		if weapon != null and weapon.unique_id == current_weapon_uid:
			return weapon
	return null

# 完整复制可变实例和余额，只共享静态模板。
func clone() -> PlayerProfile:
	var copy: PlayerProfile = load("res://PlayerLoadoutSystem/player_profile.gd").new()
	copy.current_weapon_uid = current_weapon_uid
	copy.expedition_was_active = expedition_was_active
	copy.carried_limit_grams = carried_limit_grams
	copy.storage_limit_grams = storage_limit_grams
	copy.materials = materials.duplicate()
	copy.warehouse_loot = warehouse_loot.duplicate()
	copy.warehouse_limit_grams = warehouse_limit_grams
	copy.soul = soul
	copy.prototype_gold = prototype_gold
	for weapon in owned_weapons:
		var item := weapon.clone()
		if item == null:
			return null
		copy.owned_weapons.append(item)
	return copy

# 统一检查余额、承重、所有权、实例唯一性及装备约束。
func validate() -> bool:
	if carried_limit_grams < 1 or storage_limit_grams < 1:
		return false
	if carried_limit_grams > MAX_COUNT or storage_limit_grams > MAX_COUNT:
		return false
	if warehouse_limit_grams < 1 or warehouse_limit_grams > MAX_COUNT:
		return false
	for id in warehouse_loot:
		if id == &"" or warehouse_loot[id] < 1 or warehouse_loot[id] > MAX_COUNT:
			return false
	if soul < 0 or soul > MAX_COUNT or prototype_gold < 0 or prototype_gold > MAX_COUNT:
		return false
	for id in materials:
		if materials[id] < 0 or materials[id] > MAX_COUNT:
			return false
	if owned_weapons.is_empty():
		return current_weapon_uid.is_empty() and not expedition_was_active
	if get_current_weapon() == null:
		return false
	var seen_weapons := {}
	var seen_cards := {}
	for weapon in owned_weapons:
		if weapon == null or weapon.unique_id.strip_edges().is_empty() or seen_weapons.has(weapon.unique_id):
			return false
		seen_weapons[weapon.unique_id] = true
		if weapon.weapon_data == null or weapon.weapon_data.id != weapon.weapon_id:
			return false
		if weapon.combat_deck == null or weapon.reserve_deck == null:
			return false
		if weapon.combat_deck.container_id != "combat_deck" or weapon.reserve_deck.container_id != "reserve_deck":
			return false
		if weapon.combat_deck.capacity != Weapon.COMBAT_LIMIT or weapon.combat_deck.get_cards().size() > Weapon.COMBAT_LIMIT:
			return false
		for deck in [weapon.combat_deck, weapon.reserve_deck]:
			for card in deck.get_cards():
				if card == null or card.unique_id.strip_edges().is_empty() or seen_cards.has(card.unique_id):
					return false
				if card.container_ref == null or card.container_ref.get_ref() != deck:
					return false
				if card.card_data == null or card.card_data.id != card.card_id:
					return false
				seen_cards[card.unique_id] = true
	return true
