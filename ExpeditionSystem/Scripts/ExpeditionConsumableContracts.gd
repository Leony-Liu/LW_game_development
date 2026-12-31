## 定义远征消耗品探索/战斗使用请求、展示快照与操作结果数据包。
## 所有快照均为独立副本，UI 只读取并提交意图，不持有运行时库存可写引用。
extends RefCounted

const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")

class ExpeditionConsumableUseRequest:
	extends RefCounted
	var from_quick_slot: bool = false
	var content_id: Variant = null
	var slot_index: Variant = null
	var revision: int = 0

	# 私有通用构造；外部用 for_unequipped 或 for_slot 创建明确来源的请求。
	func _init(from_slot_value: bool, id_value: Variant, slot_value: Variant, item_revision: int) -> void:
		from_quick_slot = from_slot_value
		content_id = id_value
		slot_index = slot_value
		revision = item_revision

	# 使用背包未装备池中的指定消耗品。
	static func for_unequipped(id_value: Variant, item_revision: int) -> ExpeditionConsumableUseRequest:
		return ExpeditionConsumableUseRequest.new(false, id_value, null, item_revision)

	# 使用指定快捷槽中的消耗品。
	static func for_slot(slot_value: Variant, item_revision: int) -> ExpeditionConsumableUseRequest:
		return ExpeditionConsumableUseRequest.new(true, null, slot_value, item_revision)

class ExpeditionConsumableSnapshot:
	extends RefCounted
	var consumables: ConsumableContracts.ConsumableSnapshot
	var current_hp: float = 0.0
	var max_hp: float = 0.0
	var can_operate: bool = false

	# 由协调器组装一次只读展示快照，不自行修改原模型。
	func _init(items: ConsumableContracts.ConsumableSnapshot = null, hp_now: float = 0.0, hp_max: float = 0.0, operable: bool = false) -> void:
		consumables = items
		current_hp = hp_now
		max_hp = hp_max
		can_operate = operable

class ExpeditionConsumableResult:
	extends RefCounted
	var success: bool = false
	var error: String = ""
	var message: String = ""
	var healed_amount: float = 0.0
	var snapshot: ExpeditionConsumableSnapshot

	# success 与快照解耦：失败时也携带当前最新快照供 UI 恢复显示。
	func _init(
		is_success: bool = false,
		reason: String = "",
		feedback: String = "",
		healed: float = 0.0,
		latest: ExpeditionConsumableSnapshot = null
	) -> void:
		success = is_success
		error = reason
		message = feedback
		healed_amount = healed
		snapshot = latest

class BattleConsumableUseRequest:
	extends RefCounted
	var slot_index: Variant = 0

	# 以槽位索引创建战斗用药请求，具体类型与范围由接收方统一校验。
	func _init(slot_value: Variant = 0) -> void:
		slot_index = slot_value

	static func for_slot(slot_value: Variant) -> BattleConsumableUseRequest:
		return BattleConsumableUseRequest.new(slot_value)

class BattleConsumableUseResult:
	extends RefCounted
	var success: bool = false
	var error: String = ""
	var message: String = ""
	var healed_amount: float = 0.0
	var slot_index: int = -1
	var content_id: StringName = &""
	var cooldown_group: StringName = &""
	var cooldown_end_time: int = -1
	var current_time: int = -1

	# 记录一次战斗用药请求的成败、真实恢复量、逻辑时间与冷却结束时刻。
	func _init(
		is_success: bool = false,
		reason: String = "",
		feedback: String = "",
		healed: float = 0.0,
		used_slot: int = -1,
		logic_time: int = -1
	) -> void:
		success = is_success
		error = reason
		message = feedback
		healed_amount = healed
		slot_index = used_slot
		current_time = logic_time

# 远征医疗设施单条可制作配方展示视图，每次快照独立创建。
class MedicalRecipeView:
	extends RefCounted
	var content_id: StringName = &""
	var display_name: String = ""
	var icon: Texture2D = null
	var heal_amount: int = 0
	var cooldown_duration: int = 0
	var cooldown_group: StringName = &""
	var unit_soul_cost: int = 0
	var max_craftable: int = 0
	var recipe_valid: bool = false
	var error: String = ""

	# 由快照构建器写入已校验的静态定义与权威单价，不暴露可变业务容器。
	func _init(
		id_value: StringName = &"",
		label_value: String = "",
		item_icon: Texture2D = null,
		heal_value: int = 0,
		cooldown_value: int = 0,
		group_value: StringName = &"",
		cost_value: int = 0,
		max_value: int = 0,
		is_valid: bool = false,
		reason: String = ""
	) -> void:
		content_id = id_value
		display_name = label_value
		icon = item_icon
		heal_amount = heal_value
		cooldown_duration = cooldown_value
		cooldown_group = group_value
		unit_soul_cost = cost_value
		max_craftable = max_value
		recipe_valid = is_valid
		error = reason

# 医疗付费制作请求：保留原始 Variant 供严格校验，不携带 UI 计算的总费用。
class MedicalCraftRequest:
	extends RefCounted
	var content_id: Variant = null
	var quantity: Variant = null
	var expected_revision: Variant = 0
	var context_id: int = 0

	# context_id 由 ExpeditionManager 分配，用于拒绝旧面板或跨设施过期请求。
	func _init(
		id_value: Variant = null,
		amount_value: Variant = null,
		revision_value: Variant = 0,
		p_context_id: int = 0
	) -> void:
		content_id = id_value
		quantity = amount_value
		expected_revision = revision_value
		context_id = p_context_id

# 医疗付费制作只读预览结果（total_soul_cost 为 -1 表示费用乘法溢出）。
class MedicalCraftPreview:
	extends RefCounted
	var content_id: StringName = &""
	var display_name: String = ""
	var unit_soul_cost: int = 0
	var quantity: int = 0
	var total_soul_cost: int = 0
	var max_craftable: int = 0
	var can_craft: bool = false
	var error: String = ""
	var revision: int = 0

	# 兼容 valid 命名的只读别名。
	var valid: bool:
		get:
			return can_craft

	# 记录一次预览计算结果，不持有或修改任何玩家业务状态。
	func _init(
		id_value: StringName = &"",
		label_value: String = "",
		cost_value: int = 0,
		qty_value: int = 0,
		total_value: int = 0,
		max_value: int = 0,
		is_valid: bool = false,
		reason: String = "",
		rev_value: int = 0
	) -> void:
		content_id = id_value
		display_name = label_value
		unit_soul_cost = cost_value
		quantity = qty_value
		total_soul_cost = total_value
		max_craftable = max_value
		can_craft = is_valid
		error = reason
		revision = rev_value

# 医疗设施面板独立展示快照：只含基础类型与每次新建的配方视图列表。
class MedicalFacilitySnapshot:
	extends RefCounted
	var current_hp: float = 0.0
	var max_hp: float = 0.0
	var soul_balance: int = 0
	var carried_count: int = 0
	var capacity: int = 0
	var recipes: Array[MedicalRecipeView] = []
	var free_supply_id: StringName = &""
	var free_supply_display_name: String = ""
	var free_supply_quantity: int = 0
	var free_supply_claimed: bool = false
	var free_supply_can_claim: bool = false
	var free_supply_state: StringName = &"none"
	var free_supply_status: String = ""
	var can_operate: bool = false
	var operation_status: String = ""
	var revision: int = 0
	var context_id: int = 0

	# 由模型与协调器共同组装，recipes 仅复制外层数组引用（元素本身每次新建）。
	func _init(recipe_views: Array[MedicalRecipeView] = []) -> void:
		recipes = recipe_views.duplicate()

	# 按完整消耗品 ID 查询本快照中的配方视图，不存在返回 null。
	func get_recipe(id: StringName) -> MedicalRecipeView:
		for item in recipes:
			if item != null and item.content_id == id:
				return item
		return null

# 医疗设施操作结果：成败、原因/反馈、操作类型、实际数量、实际扣魂与最新快照。
class MedicalOperationResult:
	extends RefCounted
	var success: bool = false
	var error: String = ""
	var message: String = ""
	var operation_type: StringName = &""
	var content_id: StringName = &""
	var actual_quantity: int = 0
	var soul_spent: int = 0
	var snapshot: MedicalFacilitySnapshot

	# 制作语义的只读别名。
	var crafted_quantity: int:
		get:
			return actual_quantity

	# 失败时 actual_quantity 与 soul_spent 恒为 0，snapshot 尽量携带最新展示数据。
	func _init(
		is_success: bool = false,
		reason: String = "",
		feedback: String = "",
		op_type: StringName = &"",
		id_value: StringName = &"",
		count_value: int = 0,
		soul_value: int = 0,
		latest: MedicalFacilitySnapshot = null
	) -> void:
		success = is_success
		error = reason
		message = feedback
		operation_type = op_type
		content_id = id_value
		actual_quantity = count_value
		soul_spent = soul_value
		snapshot = latest
