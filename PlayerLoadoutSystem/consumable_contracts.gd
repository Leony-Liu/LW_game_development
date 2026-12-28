## 定义消耗品仓库、背包、快捷槽与基地制作的数据包。
## 所有快照、列表与字典均为独立副本，外部不持有业务模型的可写引用。
extends RefCounted

const WarehouseContracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")

class ConsumableItemView:
	extends RefCounted
	var content_id: StringName
	var display_name: String
	var icon: Texture2D
	var quantity: int
	var heal_amount: int = 0
	var cooldown_duration: int = 0
	var cooldown_group: StringName

	# 由快照构建器创建独立展示项。
	func _init(
		id: StringName = &"",
		label: String = "",
		item_icon: Texture2D = null,
		count: int = 0,
		heal_value: int = 0,
		cooldown_value: int = 0,
		cooldown_group_value: StringName = &""
	) -> void:
		content_id = id
		display_name = label
		icon = item_icon
		quantity = count
		heal_amount = heal_value
		cooldown_duration = cooldown_value
		cooldown_group = cooldown_group_value

class ConsumableSnapshot:
	extends RefCounted
	var warehouse_items: Array[ConsumableItemView] = []
	var backpack_unequipped_items: Array[ConsumableItemView] = []
	var slots: Array[StringName] = [&"", &"", &"", &""]
	var slot_views: Array[ConsumableItemView] = []
	var total_carried_count: int = 0
	var capacity: int = 0
	var revision: int = 0

	# 按槽位索引返回独立槽位展示视图，空槽或越界返回 null。
	func get_slot_view(slot_index: int) -> ConsumableItemView:
		if slot_index < 0 or slot_index >= slot_views.size():
			return null
		return slot_views[slot_index]

	# 查询基地仓库内指定消耗品件数。
	func get_warehouse_quantity(id: StringName) -> int:
		for item in warehouse_items:
			if item != null and item.content_id == id:
				return item.quantity
		return 0

	# 查询背包内未装备指定消耗品件数。
	func get_backpack_unequipped_quantity(id: StringName) -> int:
		for item in backpack_unequipped_items:
			if item != null and item.content_id == id:
				return item.quantity
		return 0

	# 统计快捷槽中指定消耗品件数，空槽不计。
	func get_equipped_count(id: StringName) -> int:
		if id == &"":
			return 0
		var count := 0
		for slot_id in slots:
			if slot_id == id:
				count += 1
		return count

	# 汇总背包内指定消耗品总持有量（未装备加槽内）。
	func get_backpack_total(id: StringName) -> int:
		return get_backpack_unequipped_quantity(id) + get_equipped_count(id)

# 请求数量保留原始 Variant 值，由业务层拒绝非整数与越界值。
class ConsumableTransferRequest:
	extends RefCounted
	var quantities: Dictionary = {}
	var revision: int = 0

	# 复制外部数量字典，避免提交后外部修改影响请求。
	func _init(item_quantities: Dictionary = {}, item_revision: int = 0) -> void:
		quantities = item_quantities.duplicate()
		revision = item_revision

class ConsumableEquipRequest:
	extends RefCounted
	var content_id: Variant
	var slot_index: Variant
	var revision: int = 0

	# 装备或替换指定槽位，参数先按 Variant 接收以便统一校验。
	func _init(id_value: Variant = null, slot_value: Variant = null, item_revision: int = 0) -> void:
		content_id = id_value
		slot_index = slot_value
		revision = item_revision

class ConsumableUnequipRequest:
	extends RefCounted
	var slot_index: Variant
	var revision: int = 0

	# 卸下指定槽位。
	func _init(slot_value: Variant = null, item_revision: int = 0) -> void:
		slot_index = slot_value
		revision = item_revision

class ConsumableSwapRequest:
	extends RefCounted
	var first_slot: Variant
	var second_slot: Variant
	var revision: int = 0

	# 交换两个不同槽位的物品。
	func _init(first: Variant = null, second: Variant = null, item_revision: int = 0) -> void:
		first_slot = first
		second_slot = second
		revision = item_revision

class ConsumableActionResult:
	extends RefCounted
	var success: bool = false
	var error: String = ""
	var snapshot: ConsumableSnapshot

	# success 为 true 时 snapshot 对应已提交的新 revision；失败时 snapshot 为当前未变快照。
	func _init(is_success: bool = false, reason: String = "", latest: ConsumableSnapshot = null) -> void:
		success = is_success
		error = reason
		snapshot = latest

class BaseCraftMaterialView:
	extends RefCounted
	var material_id: StringName
	var display_name: String
	var unit_quantity: int
	var total_quantity: int
	var owned_quantity: int
	var missing_quantity: int

	# 写入已校验的材料数量；total/missing 为 -1 表示数值溢出，仅供展示。
	func _init(
		id_value: StringName = &"",
		label_value: String = "",
		unit_value: int = 0,
		total_value: int = 0,
		owned_value: int = 0,
		missing_value: int = 0
	) -> void:
		material_id = id_value
		display_name = label_value
		unit_quantity = unit_value
		total_quantity = total_value
		owned_quantity = owned_value
		missing_quantity = missing_value

class BaseCraftRecipeView:
	extends RefCounted
	var content_id: StringName
	var display_name: String
	var icon: Texture2D
	var heal_amount: int = 0
	var cooldown_duration: int = 0
	var cooldown_group: StringName
	var warehouse_quantity: int = 0
	var max_craftable: int = 0
	var recipe_valid: bool = false
	var error: String = ""
	var materials: Array[BaseCraftMaterialView] = []

	# 由快照构建器创建独立配方展示项，材料列表复制容器。
	func _init(
		id_value: StringName = &"",
		label_value: String = "",
		item_icon: Texture2D = null,
		heal_value: int = 0,
		cooldown_value: int = 0,
		group_value: StringName = &"",
		stock_value: int = 0,
		max_value: int = 0,
		is_recipe_valid: bool = false,
		reason: String = "",
		unit_materials: Array[BaseCraftMaterialView] = []
	) -> void:
		content_id = id_value
		display_name = label_value
		icon = item_icon
		heal_amount = heal_value
		cooldown_duration = cooldown_value
		cooldown_group = group_value
		warehouse_quantity = stock_value
		max_craftable = max_value
		recipe_valid = is_recipe_valid
		error = reason
		materials = unit_materials.duplicate()

	# 按材料完整 ID 查找本视图中的材料项，缺失返回 null。
	func get_material(id: StringName) -> BaseCraftMaterialView:
		for item in materials:
			if item != null and item.material_id == id:
				return item
		return null

class BaseCraftSnapshot:
	extends RefCounted
	var recipes: Array[BaseCraftRecipeView] = []
	var materials: Array[WarehouseContracts.MaterialView] = []
	var can_operate: bool = false
	var max_quantity_limit: int = 0
	var revision: int = 0

	# 按消耗品完整 ID 查找配方展示视图，不存在返回 null。
	func get_recipe(id: StringName) -> BaseCraftRecipeView:
		for item in recipes:
			if item != null and item.content_id == id:
				return item
		return null

class BaseCraftRequest:
	extends RefCounted
	var consumable_id: Variant = null
	var quantity: Variant = null
	var revision: int = 0

	# 保留原始 Variant 值供业务层严格拒绝非整数与非法类型；不携带价格或产量。
	func _init(id_value: Variant = null, amount_value: Variant = null, item_revision: int = 0) -> void:
		consumable_id = id_value
		quantity = amount_value
		revision = item_revision

class BaseCraftPreview:
	extends RefCounted
	var valid: bool = false
	var error: String = ""
	var content_id: StringName = &""
	var quantity: int = 0
	var max_craftable: int = 0
	var warehouse_quantity: int = 0
	var materials: Array[BaseCraftMaterialView] = []
	var revision: int = 0

	# valid 表示当前可按指定数量整批制作；无效时 error 给出可展示原因。
	func _init(
		is_valid: bool = false,
		reason: String = "",
		id_value: StringName = &"",
		qty_value: int = 0,
		max_qty: int = 0,
		stock_qty: int = 0,
		material_lines: Array[BaseCraftMaterialView] = [],
		rev_value: int = 0
	) -> void:
		valid = is_valid
		error = reason
		content_id = id_value
		quantity = qty_value
		max_craftable = max_qty
		warehouse_quantity = stock_qty
		materials = material_lines.duplicate()
		revision = rev_value

class BaseCraftResult:
	extends RefCounted
	var success: bool = false
	var error: String = ""
	var content_id: StringName = &""
	var crafted_quantity: int = 0
	var snapshot: BaseCraftSnapshot

	# success 为 true 时 snapshot 对应新提交 revision；失败 crafted_quantity 恒为 0。
	func _init(
		is_success: bool = false,
		reason: String = "",
		id_value: StringName = &"",
		count_value: int = 0,
		latest: BaseCraftSnapshot = null
	) -> void:
		success = is_success
		error = reason
		content_id = id_value
		crafted_quantity = count_value
		snapshot = latest
