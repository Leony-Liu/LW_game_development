## 交接本次远征的承重上限、同步借用的玩家武器与出征消耗品快照。
## 接收方复制武器、背包未装备池与四槽配置，仓库消耗品不在交接范围内。
class_name ExpeditionInitializationRequest
extends RefCounted

var source_weapon: WeaponInstance
var carried_limit_grams: int
var storage_limit_grams: int
var backpack_consumables: Variant = {}
var quick_slots: Variant = [&"", &"", &"", &""]


# 保存来源武器引用、两项承重与独立消耗品副本；语义校验与深拷贝由远征负责。
func _init(
	weapon: WeaponInstance,
	carried_limit: int,
	storage_limit: int,
	initial_backpack: Variant = null,
	initial_slots: Variant = null
) -> void:
	source_weapon = weapon
	carried_limit_grams = carried_limit
	storage_limit_grams = storage_limit
	if initial_backpack is Dictionary:
		backpack_consumables = initial_backpack.duplicate(true)
	elif initial_backpack != null:
		backpack_consumables = initial_backpack
	if initial_slots is Array:
		quick_slots = initial_slots.duplicate(true)
	elif initial_slots != null:
		quick_slots = initial_slots
