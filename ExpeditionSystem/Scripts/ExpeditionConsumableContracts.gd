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
