## 表示一个本地玩家的长期状态，不访问文件或场景树。
## 牌组编辑与结算先操作独立副本，持久化成功才替换当前状态。
class_name PlayerProfile
extends RefCounted

const Weapon = preload("res://Scripts/RefCounted/WeaponInstance.gd")
const MAX_COUNT := 9007199254740991
const CONSUMABLE_CAPACITY := 8
const QUICK_SLOT_COUNT := 4
# 武器架容量集中配置：独立装备位 1 + 架位 4 = 初始最大持有 5；第 11 批扩容在此接入。
const WEAPON_EQUIP_SLOTS := 1
const WEAPON_RACK_CAPACITY := 4
const MAX_OWNED_WEAPONS := WEAPON_EQUIP_SLOTS + WEAPON_RACK_CAPACITY

var owned_weapons: Array[Weapon] = []
var current_weapon_uid := ""
var expedition_was_active := false
var carried_limit_grams := 2000
var storage_limit_grams := 5000
var materials: Dictionary[StringName, int] = {}
var warehouse_loot: Dictionary[StringName, int] = {}
# 三个互斥消耗品容器：仓库、背包未装备池、四槽各自持有的物品。
var warehouse_consumables: Dictionary[StringName, int] = {}
var backpack_consumables: Dictionary[StringName, int] = {}
var quick_slots: Array[StringName] = [&"", &"", &"", &""]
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

# 按实例 UID 查找持有武器；仅供内部业务层使用，外部须通过 Entry 获取副本。
func get_weapon_by_uid(uid: String) -> Weapon:
	if uid.strip_edges().is_empty():
		return null
	for weapon in owned_weapons:
		if weapon != null and weapon.unique_id == uid:
			return weapon
	return null

# 已占架位只计未装备武器，不使用任何 UI 列表计数。
func get_weapon_rack_used() -> int:
	var used := 0
	for weapon in owned_weapons:
		if weapon != null and weapon.unique_id != current_weapon_uid:
			used += 1
	return used

# 当前武器架最大架位数，后续扩容不改变调用接口。
func get_weapon_rack_capacity() -> int:
	return WEAPON_RACK_CAPACITY

# 判断容量上能否再接收武器：独立装备位空时可装入装备位，否则须有空架位；不截断超容量旧档。
func can_accept_weapon() -> bool:
	if get_current_weapon() == null:
		return owned_weapons.size() < MAX_OWNED_WEAPONS
	return get_weapon_rack_used() < get_weapon_rack_capacity() and owned_weapons.size() < MAX_OWNED_WEAPONS

# 统计快捷槽中指定消耗品件数，空槽不计。
func get_equipped_count(id: StringName) -> int:
	if id == &"":
		return 0
	var count := 0
	for slot_id in quick_slots:
		if slot_id == id:
			count += 1
	return count

# 返回背包内指定消耗品总持有量（未装备加槽内）。
func get_backpack_total(id: StringName) -> int:
	return int(backpack_consumables.get(id, 0)) + get_equipped_count(id)

# 返回背包总携带件数；超过容量即短路返回上限加一，避免累加溢出。
func get_backpack_total_count() -> int:
	var total := 0
	for id in backpack_consumables:
		var value: Variant = backpack_consumables[id]
		if not (value is int) or value < 0 or value > CONSUMABLE_CAPACITY - total:
			return CONSUMABLE_CAPACITY + 1
		total += value
	for slot_id in quick_slots:
		if slot_id != &"":
			total += 1
	return total

# 完整复制可变实例和余额，只共享静态模板。
func clone() -> PlayerProfile:
	var copy: PlayerProfile = load("res://PlayerLoadoutSystem/player_profile.gd").new()
	copy.current_weapon_uid = current_weapon_uid
	copy.expedition_was_active = expedition_was_active
	copy.carried_limit_grams = carried_limit_grams
	copy.storage_limit_grams = storage_limit_grams
	copy.materials = materials.duplicate()
	copy.warehouse_loot = warehouse_loot.duplicate()
	copy.warehouse_consumables = warehouse_consumables.duplicate()
	copy.backpack_consumables = backpack_consumables.duplicate()
	copy.quick_slots = quick_slots.duplicate()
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
	if quick_slots.size() != QUICK_SLOT_COUNT or get_backpack_total_count() > CONSUMABLE_CAPACITY:
		return false
	for id in warehouse_consumables:
		if not (id is StringName) or id == &"" or warehouse_consumables[id] < 1 or warehouse_consumables[id] > MAX_COUNT:
			return false
	for id in backpack_consumables:
		if not (id is StringName) or id == &"" or backpack_consumables[id] < 1 or backpack_consumables[id] > MAX_COUNT:
			return false
	for slot_id in quick_slots:
		if not (slot_id is StringName):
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
