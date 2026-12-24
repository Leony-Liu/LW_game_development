## 定义基地仓库、分解预览与提交结果的数据包。
## 所有快照、列表与字典均为独立副本，UI 不持有业务模型的可写引用。
extends RefCounted

class WarehouseItemView:
	extends RefCounted
	var content_id: StringName
	var display_name: String
	var icon: Texture2D
	var quantity: int
	var weight_grams: int
	var total_weight_grams: int
	var yields: Dictionary[StringName, int] = {}

	# 由 Manager 的计算组件创建，之后只读展示。
	func _init(
		id: StringName = &"",
		label: String = "",
		item_icon: Texture2D = null,
		count: int = 0,
		unit_grams: int = 0,
		sum_grams: int = 0,
		unit_yields: Dictionary[StringName, int] = {}
	) -> void:
		content_id = id
		display_name = label
		icon = item_icon
		quantity = count
		weight_grams = unit_grams
		total_weight_grams = sum_grams
		yields = unit_yields.duplicate()

class MaterialView:
	extends RefCounted
	var content_id: StringName
	var display_name: String
	var balance: int

	# 材料余额展示项，不包含非正式原型货币。
	func _init(id: StringName = &"", label: String = "", amount: int = 0) -> void:
		content_id = id
		display_name = label
		balance = amount

class WarehouseSnapshot:
	extends RefCounted
	var items: Array[WarehouseItemView] = []
	var materials: Array[MaterialView] = []
	var soul: int = 0
	var total_weight_grams: int = 0
	var limit_grams: int = 0
	var overweight_grams: int = 0
	var revision: int = 0

# 请求数量保留原始 Variant 值，由业务层拒绝非整数与越界值。
class DismantleRequest:
	extends RefCounted
	var quantities: Dictionary = {}
	var revision: int = 0

	# 复制外部选择字典，避免提交后界面修改影响请求。
	func _init(item_quantities: Dictionary = {}, item_revision: int = 0) -> void:
		quantities = item_quantities.duplicate()
		revision = item_revision

class DismantlePreview:
	extends RefCounted
	var valid: bool = false
	var consumed: Dictionary[StringName, int] = {}
	var yields: Dictionary[StringName, int] = {}
	var released_weight_grams: int = 0
	var remaining_weight_grams: int = 0
	var error: String = ""

	# 仅由预览计算结果构造，不触发写盘。
	func _init(
		is_valid: bool = false,
		consumed_items: Dictionary[StringName, int] = {},
		gains: Dictionary[StringName, int] = {},
		released_grams: int = 0,
		remaining_grams: int = 0,
		reason: String = ""
	) -> void:
		valid = is_valid
		consumed = consumed_items.duplicate()
		yields = gains.duplicate()
		released_weight_grams = released_grams
		remaining_weight_grams = remaining_grams
		error = reason

class DismantleResult:
	extends RefCounted
	var success: bool = false
	var error: String = ""
	var snapshot: WarehouseSnapshot

	# success 为 true 时 snapshot 对应已提交的新 revision。
	func _init(is_success: bool = false, reason: String = "", latest: WarehouseSnapshot = null) -> void:
		success = is_success
		error = reason
		snapshot = latest
