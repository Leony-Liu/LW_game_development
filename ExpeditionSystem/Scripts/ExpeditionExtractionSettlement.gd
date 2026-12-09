## 传递一次撤离的材料结算结果和操作身份。
## 只携带数值与失败原因，不借出箱内物品或存档对象。
class_name ExpeditionExtractionSettlement
extends RefCounted

const MAX_MATERIAL_COUNT: int = 9007199254740991

var operation_id: int
var succeeded: bool
var failure_reason: String
var wood: int
var iron: int
var steel: int
var gold: int


# 保存一次结算的独立结果；失败时只传递原因。
func _init(
	id: int, reason: String = "", wood_gain: int = 0, iron_gain: int = 0, steel_gain: int = 0, gold_gain: int = 0
) -> void:
	operation_id = id
	failure_reason = reason
	succeeded = reason.is_empty()
	wood = wood_gain
	iron = iron_gain
	steel = steel_gain
	gold = gold_gain
