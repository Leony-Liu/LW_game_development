## 持有随身容器与转化储物箱，并负责普通箱和随身之间的实例转移。
## 每件物品有远征内唯一实例 ID；两个容器共享注入的正式只读定义。
class_name ExpeditionLootCargo
extends RefCounted

const Chest = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/LootChestData.gd")
const MAX_INSTANCE_ID: int = 9223372036854775807

enum Result {
	OK,
	ALREADY_INITIALIZED,
	INVALID_CATALOG,
	INVALID_CAPACITY,
	NOT_INITIALIZED,
	UNKNOWN_ITEM,
	INVALID_QUANTITY,
	CAPACITY_EXCEEDED,
	INSUFFICIENT_QUANTITY,
	INSTANCE_ID_EXHAUSTED,
}

var _loot_definitions: Dictionary[StringName, LootDefinition] = {}
var _last_instance_id: int = 0
var _carried_instances: Dictionary[int, StringName] = {}
var _storage_instances: Dictionary[int, StringName] = {}
var _carried_limit_grams: int = 0
var _storage_limit_grams: int = 0
var _carried_weight_grams: int = 0
var _storage_weight_grams: int = 0


# 校验完整定义集合与独立上限后初始化一次；每趟远征使用新实例。
func initialize(loot_definitions: Dictionary, carried_limit_grams: int, storage_limit_grams: int) -> Result:
	if not _loot_definitions.is_empty():
		return Result.ALREADY_INITIALIZED
	if carried_limit_grams <= 0 or storage_limit_grams <= 0:
		return Result.INVALID_CAPACITY
	var checked := _validated_definitions(loot_definitions)
	if checked.is_empty():
		return Result.INVALID_CATALOG
	_loot_definitions = checked
	_carried_limit_grams = carried_limit_grams
	_storage_limit_grams = storage_limit_grams
	return Result.OK


# 预检成功后按完整内容 ID 为每件拾取物品分配远征内唯一实例 ID。
func try_add_loot(item_id: StringName, quantity: int = 1) -> Result:
	if _loot_definitions.is_empty():
		return Result.NOT_INITIALIZED
	if quantity <= 0:
		return Result.INVALID_QUANTITY
	var definition: LootDefinition = _loot_definitions.get(item_id)
	if definition == null:
		return Result.UNKNOWN_ITEM
	if not _fits(quantity, definition.get_weight_grams(), _carried_limit_grams - _carried_weight_grams):
		return Result.CAPACITY_EXCEEDED
	if quantity > MAX_INSTANCE_ID - _last_instance_id:
		return Result.INSTANCE_ID_EXHAUSTED

	for index in quantity:
		_last_instance_id += 1
		_carried_instances[_last_instance_id] = item_id
	_carried_weight_grams += quantity * definition.get_weight_grams()
	return Result.OK


# 首开整批校验后一次分配全局局内编号，不占用随身承重。
func initialize_chest(chest: Chest, items: Array[StringName], supply: bool) -> Result:
	if chest == null or _loot_definitions.is_empty():
		return Result.NOT_INITIALIZED
	if chest.cargo_id != 0 or not chest.instances.is_empty():
		return Result.ALREADY_INITIALIZED
	if items.is_empty():
		return Result.INVALID_QUANTITY
	if items.size() > MAX_INSTANCE_ID - _last_instance_id:
		return Result.INSTANCE_ID_EXHAUSTED
	for id in items:
		if not _loot_definitions.has(id):
			return Result.UNKNOWN_ITEM
	for id in items:
		_last_instance_id += 1
		chest.instances[_last_instance_id] = id
	chest.supply_pending = supply
	chest.cargo_id = get_instance_id()
	return Result.OK


# 按实例领取，空间不足时原箱和背包保持不变。
func take_from_chest(chest: Chest, instance_id: int) -> Result:
	if chest == null or chest.cargo_id != get_instance_id():
		return Result.NOT_INITIALIZED
	if not chest.instances.has(instance_id) or _carried_instances.has(instance_id) or _storage_instances.has(instance_id):
		return Result.INSUFFICIENT_QUANTITY
	var id := chest.instances[instance_id]
	if not _loot_definitions.has(id):
		return Result.UNKNOWN_ITEM
	var weight := _loot_definitions[id].get_weight_grams()
	if weight > _carried_limit_grams - _carried_weight_grams:
		return Result.CAPACITY_EXCEEDED
	_carried_instances[instance_id] = id
	chest.instances.erase(instance_id)
	_carried_weight_grams += weight
	return Result.OK


# 普通箱仅接收随身战利品，不写入转化箱或撤离收益。
func store_in_chest(chest: Chest, instance_id: int) -> Result:
	if chest == null or chest.cargo_id != get_instance_id():
		return Result.NOT_INITIALIZED
	if not _carried_instances.has(instance_id) or chest.instances.has(instance_id):
		return Result.INSUFFICIENT_QUANTITY
	var id := _carried_instances[instance_id]
	chest.instances[instance_id] = id
	_carried_instances.erase(instance_id)
	_carried_weight_grams -= _loot_definitions[id].get_weight_grams()
	return Result.OK


# 按拾取顺序选取同类实例，校验通过后保留原 ID 转入储物箱。
func try_deposit(item_id: StringName, quantity: int = 1) -> Result:
	if _loot_definitions.is_empty():
		return Result.NOT_INITIALIZED
	if quantity <= 0:
		return Result.INVALID_QUANTITY
	if not _loot_definitions.has(item_id):
		return Result.UNKNOWN_ITEM

	var selected_ids: Array[int] = []
	for instance_id in _carried_instances:
		if _carried_instances[instance_id] == item_id:
			selected_ids.append(instance_id)
			if selected_ids.size() == quantity:
				break
	if selected_ids.size() != quantity:
		return Result.INSUFFICIENT_QUANTITY
	return _deposit_instances(selected_ids)


# 只移动拖拽指定的实例，同定义的其他物品保持原位。
func try_deposit_instance(instance_id: int) -> Result:
	return _deposit_instances([instance_id])


# 快照化本次随身实例集合，整批校验与提交。
func try_deposit_all() -> Result:
	var selected_ids: Array[int] = []
	selected_ids.assign(_carried_instances.keys())
	return _deposit_instances(selected_ids)


# 两边库存只在全部实例有效且总重放得下时同时更新。
func _deposit_instances(selected_ids: Array[int]) -> Result:
	if _loot_definitions.is_empty():
		return Result.NOT_INITIALIZED
	if selected_ids.is_empty():
		return Result.INSUFFICIENT_QUANTITY

	var seen := {}
	var remaining_weight := _storage_limit_grams - _storage_weight_grams
	var transferred_weight := 0
	for instance_id in selected_ids:
		if seen.has(instance_id) or not _carried_instances.has(instance_id):
			return Result.INSUFFICIENT_QUANTITY
		seen[instance_id] = true
		var definition: LootDefinition = _loot_definitions.get(_carried_instances[instance_id])
		if definition == null or definition.get_weight_grams() <= 0:
			return Result.UNKNOWN_ITEM
		if definition.get_weight_grams() > remaining_weight - transferred_weight:
			return Result.CAPACITY_EXCEEDED
		transferred_weight += definition.get_weight_grams()

	for instance_id in selected_ids:
		_storage_instances[instance_id] = _carried_instances[instance_id]
		_carried_instances.erase(instance_id)
	_carried_weight_grams -= transferred_weight
	_storage_weight_grams += transferred_weight
	return Result.OK


# 返回随身物品与承重信息的独立快照。
func get_carried_snapshot() -> Dictionary:
	return _make_snapshot(_carried_instances, _carried_weight_grams, _carried_limit_grams)


# 返回储物箱物品与承重信息的独立快照。
func get_storage_snapshot() -> Dictionary:
	return _make_snapshot(_storage_instances, _storage_weight_grams, _storage_limit_grams)


# 复制并校验注入集合，任一记录无效时整批拒绝。
func _validated_definitions(loot_definitions: Dictionary) -> Dictionary[StringName, LootDefinition]:
	var checked: Dictionary[StringName, LootDefinition] = {}
	if loot_definitions.is_empty():
		return checked
	for raw_id in loot_definitions:
		if not (raw_id is String or raw_id is StringName):
			return {}
		var content_id := StringName(raw_id)
		var definition := loot_definitions[raw_id] as LootDefinition
		if (
			content_id == &"" or checked.has(content_id) or definition == null
			or definition.get_content_id() != content_id or definition.get_weight_grams() <= 0
		):
			return {}
		var yields := definition.get_yields()
		if yields.is_empty():
			return {}
		for material_id in yields:
			var amount: Variant = yields[material_id]
			if material_id == &"":
				return {}
			if not amount is int or amount <= 0:
				return {}
		checked[content_id] = definition
	return checked


# 用整除预检数量，避免先乘出超过整数上限的重量。
func _fits(quantity: int, unit_weight: int, remaining_weight: int) -> bool:
	if unit_weight <= 0 or remaining_weight < 0:
		return false
	@warning_ignore("integer_division")
	var maximum_quantity := remaining_weight / unit_weight
	return quantity <= maximum_quantity


# 从实例汇总件数；只向调用方提供可独立修改的字典。
func _make_snapshot(
	instances: Dictionary[int, StringName], weight_grams: int, limit_grams: int
) -> Dictionary:
	var quantities: Dictionary[StringName, int] = {}
	for item_id in instances.values():
		quantities[item_id] = quantities.get(item_id, 0) + 1
	return {
		"instances": instances.duplicate(),
		"quantities": quantities,
		"weight_grams": weight_grams,
		"limit_grams": limit_grams,
	}
