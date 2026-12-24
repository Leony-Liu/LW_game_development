## 保存已校验的战利品定义，供内容目录共享查询。
## 单件分解产出与局内物品实例分离。
class_name LootDefinition
extends Resource

var _content_id: StringName
var _display_name: String
var _icon: Texture2D
var _weight_grams: int
var _yields: Dictionary[StringName, int]

# 从加载器验证过的字段创建只读定义。
static func create(
	content_id: StringName,
	display_name: String,
	icon: Texture2D,
	weight_grams: int,
	yields: Dictionary[StringName, int]
) -> LootDefinition:
	var definition: LootDefinition = load("res://Scripts/Content/LootDefinition.gd").new()
	definition._content_id = content_id
	definition._display_name = display_name
	definition._icon = icon
	definition._weight_grams = weight_grams
	definition._yields = yields.duplicate()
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

# 返回单件重量（克）。
func get_weight_grams() -> int:
	return _weight_grams

# 复制产出表，避免修改目录中的原始数据。
func get_yields() -> Dictionary[StringName, int]:
	return _yields.duplicate()
