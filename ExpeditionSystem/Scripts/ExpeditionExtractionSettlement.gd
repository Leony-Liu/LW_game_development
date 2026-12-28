## 传递一次撤离的箱内战利品与最终随身消耗品候选结果及操作身份。
## 只携带独立件数副本与失败原因，不借出运行时容器或存档对象。
class_name ExpeditionExtractionSettlement
extends RefCounted

var operation_id: int
var succeeded: bool
var failure_reason: String
var loot_quantities: Dictionary = {}
var backpack_consumables: Variant = {}
var quick_slots: Variant = [&"", &"", &"", &""]


# 保存一次结算的独立结果；失败结果不携带任何收益。
func _init(
	id: int,
	reason: String = "",
	loot_counts: Dictionary = {},
	carried_consumables: Variant = null,
	slot_config: Variant = null
) -> void:
	operation_id = id
	failure_reason = reason
	succeeded = reason.is_empty()
	if succeeded:
		loot_quantities = loot_counts.duplicate(true)
		if carried_consumables is Dictionary:
			backpack_consumables = carried_consumables.duplicate(true)
		elif carried_consumables != null:
			backpack_consumables = carried_consumables
		if slot_config is Array:
			quick_slots = slot_config.duplicate(true)
		elif slot_config != null:
			quick_slots = slot_config
