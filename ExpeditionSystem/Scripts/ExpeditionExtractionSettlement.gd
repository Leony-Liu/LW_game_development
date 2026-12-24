## 传递一次撤离的箱内战利品候选结果和操作身份。
## 只携带独立件数副本与失败原因，不借出箱内实例或存档对象。
class_name ExpeditionExtractionSettlement
extends RefCounted

var operation_id: int
var succeeded: bool
var failure_reason: String
var loot_quantities: Dictionary = {}


# 保存一次结算的独立结果；失败结果不携带任何收益。
func _init(id: int, reason: String = "", loot_counts: Dictionary = {}) -> void:
	operation_id = id
	failure_reason = reason
	succeeded = reason.is_empty()
	if succeeded:
		loot_quantities = loot_counts.duplicate(true)
