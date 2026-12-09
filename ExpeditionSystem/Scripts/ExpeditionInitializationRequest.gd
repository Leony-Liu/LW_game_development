## 交接本次远征的承重上限和同步借用的玩家武器。
## 接收方复制武器与容器，承重数值按本次出发时的快照使用。
class_name ExpeditionInitializationRequest
extends RefCounted

var source_weapon: WeaponInstance
var carried_limit_grams: int
var storage_limit_grams: int


# 保存来源武器引用和两项承重；数据初始化由远征负责。
func _init(weapon: WeaponInstance, carried_limit: int, storage_limit: int) -> void:
	source_weapon = weapon
	carried_limit_grams = carried_limit
	storage_limit_grams = storage_limit
