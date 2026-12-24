## 保存已校验的材料定义，供内容目录共享查询。
## 显示信息与玩家持有数量分离。
class_name MaterialDefinition
extends Resource

var _content_id: StringName
var _display_name: String
var _icon: Texture2D
var _sort_order: int

# 从加载器验证过的字段创建只读定义。
static func create(
	content_id: StringName,
	display_name: String,
	icon: Texture2D,
	sort_order: int
) -> MaterialDefinition:
	var definition: MaterialDefinition = load("res://Scripts/Content/MaterialDefinition.gd").new()
	definition._content_id = content_id
	definition._display_name = display_name
	definition._icon = icon
	definition._sort_order = sort_order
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

# 返回界面排序值。
func get_sort_order() -> int:
	return _sort_order
