## 持有单次远征的随身容器与转化储物箱，负责承重校验和物品转移。
## 每件物品有远征内唯一实例 ID；两个容器共享静态物品定义。
class_name ExpeditionLootCargo
extends RefCounted

const ItemCatalog = preload("res://Scripts/ExpeditionItemData/ExpeditionItemCatalog.gd")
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

var _catalog: ItemCatalog
var _last_instance_id: int = 0
var _carried_instances: Dictionary[int, int] = {}
var _storage_instances: Dictionary[int, int] = {}
var _carried_limit_grams: int = 0
var _storage_limit_grams: int = 0
var _carried_weight_grams: int = 0
var _storage_weight_grams: int = 0


# 校验目录和上限后初始化一次；每趟远征使用新实例。
func initialize(catalog: ItemCatalog, carried_limit_grams: int, storage_limit_grams: int) -> Result:
	if _catalog != null:
		return Result.ALREADY_INITIALIZED
	if carried_limit_grams <= 0 or storage_limit_grams <= 0:
		return Result.INVALID_CAPACITY
	if catalog == null or catalog.build_index() != OK:
		return Result.INVALID_CATALOG
	_catalog = catalog
	_carried_limit_grams = carried_limit_grams
	_storage_limit_grams = storage_limit_grams
	return Result.OK


# 预检成功后为每件拾取物品分配独立实例 ID。
func try_add_loot(item_id: int, quantity: int) -> Result:
	if _catalog == null:
		return Result.NOT_INITIALIZED
	if quantity <= 0:
		return Result.INVALID_QUANTITY
	var item := _catalog.get_item(item_id)
	if item == null:
		return Result.UNKNOWN_ITEM
	if not _fits(quantity, item.weight_grams, _carried_limit_grams - _carried_weight_grams):
		return Result.CAPACITY_EXCEEDED
	if quantity > MAX_INSTANCE_ID - _last_instance_id:
		return Result.INSTANCE_ID_EXHAUSTED

	for index in quantity:
		_last_instance_id += 1
		_carried_instances[_last_instance_id] = item_id
	_carried_weight_grams += quantity * item.weight_grams
	return Result.OK


# 按拾取顺序选取同类实例，校验通过后保留原 ID 转入储物箱。
func try_deposit(item_id: int, quantity: int) -> Result:
	if _catalog == null:
		return Result.NOT_INITIALIZED
	if quantity <= 0:
		return Result.INVALID_QUANTITY
	if _catalog.get_item(item_id) == null:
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
	if _catalog == null:
		return Result.NOT_INITIALIZED
	if selected_ids.is_empty():
		return Result.INSUFFICIENT_QUANTITY

	var remaining_weight := _storage_limit_grams - _storage_weight_grams
	var transferred_weight := 0
	for instance_id in selected_ids:
		if not _carried_instances.has(instance_id):
			return Result.INSUFFICIENT_QUANTITY
		var item := _catalog.get_item(_carried_instances[instance_id])
		if item == null or item.weight_grams <= 0:
			return Result.UNKNOWN_ITEM
		if item.weight_grams > remaining_weight - transferred_weight:
			return Result.CAPACITY_EXCEEDED
		transferred_weight += item.weight_grams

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


# 用整除预检数量，避免先乘出超过整数上限的重量。
func _fits(quantity: int, unit_weight: int, remaining_weight: int) -> bool:
	if unit_weight <= 0:
		return false
	@warning_ignore("integer_division")
	var maximum_quantity := remaining_weight / unit_weight
	return quantity <= maximum_quantity


# 从实例汇总件数；只向调用方提供可独立修改的字典。
func _make_snapshot(instances: Dictionary[int, int], weight_grams: int, limit_grams: int) -> Dictionary:
	var quantities: Dictionary[int, int] = {}
	for item_id in instances.values():
		quantities[item_id] = quantities.get(item_id, 0) + 1
	return {
		"instances": instances.duplicate(),
		"quantities": quantities,
		"weight_grams": weight_grams,
		"limit_grams": limit_grams,
	}
