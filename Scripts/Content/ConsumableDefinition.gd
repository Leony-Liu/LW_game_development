## 保存已校验的消耗品定义，供内容目录共享查询。
## 只保存静态效果与逻辑时间冷却参数，不持有运行时冷却状态或玩家背包规则。
class_name ConsumableDefinition
extends Resource

var _content_id: StringName
var _display_name: String
var _icon: Texture2D
var _heal_amount: int
var _cooldown_group: StringName
var _cooldown_duration: int

# 从加载器验证过的字段创建只读定义。
static func create(
	content_id: StringName,
	display_name: String,
	icon: Texture2D,
	heal_amount: int,
	cooldown_group: StringName,
	cooldown_duration: int
) -> ConsumableDefinition:
	var definition: ConsumableDefinition = load("res://Scripts/Content/ConsumableDefinition.gd").new()
	definition._content_id = content_id
	definition._display_name = display_name
	definition._icon = icon
	definition._heal_amount = heal_amount
	definition._cooldown_group = cooldown_group
	definition._cooldown_duration = cooldown_duration
	return definition

# 返回完整内容 ID。
func get_content_id() -> StringName:
	return _content_id

# 返回显示名称。
func get_display_name() -> String:
	return _display_name

# 返回可选的共享图标。
func get_icon() -> Texture2D:
	return _icon

# 返回固定恢复生命值。
func get_heal_amount() -> int:
	return _heal_amount

# 返回共享冷却组标签。
func get_cooldown_group() -> StringName:
	return _cooldown_group

# 返回战斗逻辑时间冷却时长（非现实秒）。
func get_cooldown_duration() -> int:
	return _cooldown_duration
