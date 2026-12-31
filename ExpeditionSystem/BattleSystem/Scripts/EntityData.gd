## 单场战斗实体初始化输入数据：统一使用行动力 AP，不再包含战斗体力/法力双资源。
class_name EntityData
extends RefCounted

# 实体唯一标识
var entity_id: String = ""
var entity_name: String = ""

# 核心生命与防御属性
var max_hp: float = 100.0
var current_hp: float = 100.0
var shield: float = 0.0

# 统一行动力（AP）及自然恢复参数
var current_action_points: int = 5
var max_action_points: int = 5
var action_recovery_interval: int = 40
var action_recovery_amount: int = 1
var action_recovery_progress: float = 0.0

# 预留自定义拓展属性字典（仅用于特殊被动、特殊抗性等非标准字段）
var custom_properties: Dictionary = {}

func _init(id: String = "default_entity", name: String = "Unknown") -> void:
	entity_id = id
	entity_name = name

# 将定义好的标准属性解包为键值对，供 AttributeSet 统一批量注册
func export_to_attribute_map() -> Dictionary:
	var map: Dictionary = {
		"max_hp": max_hp,
		"hp": current_hp,
		"shield": shield,
		"max_action_points": max_action_points,
		"action_points": current_action_points,
		"action_recovery_interval": action_recovery_interval,
		"action_recovery_amount": action_recovery_amount,
	}
	for key in custom_properties.keys():
		map[key] = custom_properties[key]
	return map
