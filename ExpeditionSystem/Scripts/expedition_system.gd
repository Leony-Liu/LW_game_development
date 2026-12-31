## ExpeditionSystem 对应用层的唯一业务入口。
## 验证边界请求、委托内部 Manager，并转发已发生的通知。
class_name ExpeditionSystem
extends Node

const ExtractionSettlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")
const LootDefinition = preload("res://Scripts/Content/LootDefinition.gd")
const MaterialDefinition = preload("res://Scripts/Content/MaterialDefinition.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const ExpeditionConsumableContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")
const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")

signal death_confirmed
signal return_to_base_requested
signal extraction_requested(event: ExpeditionExtractionRequestedEvent)
signal extraction_return_retry_requested(event: ExpeditionExtractionRequestedEvent)
signal death_return_retry_requested(operation_id: int)

var _expedition_manager: ExpeditionManager


# 首次调用可发生在入树前，只在本场景内解析并缓存 Manager。
func _ensure_manager() -> bool:
	if not is_instance_valid(_expedition_manager):
		_expedition_manager = get_node_or_null("ExpeditionManager") as ExpeditionManager
	return is_instance_valid(_expedition_manager)


# 场景装配时只连接一次内部通知。
func _ready() -> void:
	if not _ensure_manager():
		push_error("[ExpeditionSystem] 初始化失败：缺少必需的 ExpeditionManager。")
		return
	if not _expedition_manager.death_confirmed.is_connected(_on_death_confirmed):
		_expedition_manager.death_confirmed.connect(_on_death_confirmed)
	if not _expedition_manager.return_to_base_requested.is_connected(_on_return_to_base_requested):
		_expedition_manager.return_to_base_requested.connect(_on_return_to_base_requested)
	if not _expedition_manager.extraction_requested.is_connected(_on_extraction_requested):
		_expedition_manager.extraction_requested.connect(_on_extraction_requested)
	if not _expedition_manager.extraction_return_retry_requested.is_connected(_on_extraction_return_retry_requested):
		_expedition_manager.extraction_return_retry_requested.connect(_on_extraction_return_retry_requested)
	if not _expedition_manager.death_return_retry_requested.is_connected(_on_death_return_retry_requested):
		_expedition_manager.death_return_retry_requested.connect(_on_death_return_retry_requested)


# 释放缓存，不跨场景生命周期持有内部节点。
func _exit_tree() -> void:
	_expedition_manager = null


# 验证请求与正式目录后注入只读定义，委托 Manager 初始化本次远征。
func initialize_player_data(request: ExpeditionInitializationRequest) -> ExpeditionInitializationResult:
	if request == null or request.source_weapon == null or request.carried_limit_grams <= 0 or request.storage_limit_grams <= 0 or not _ensure_manager():
		push_error("[ExpeditionSystem] 玩家数据初始化失败：请求或内部 Manager 无效。")
		return ExpeditionInitializationResult.new(false)
	if not ContentCatalog.is_initialized():
		push_error("[ExpeditionSystem] 玩家数据初始化失败：正式内容目录尚未就绪。")
		return ExpeditionInitializationResult.new(false)
	var loot_definitions: Dictionary[StringName, LootDefinition] = {}
	for id in ContentCatalog.get_loot_ids():
		var loot := ContentCatalog.get_loot(id) as LootDefinition
		if loot == null:
			push_error("[ExpeditionSystem] 玩家数据初始化失败：战利品定义缺失 %s。" % id)
			return ExpeditionInitializationResult.new(false)
		loot_definitions[id] = loot
	var material_definitions: Dictionary[StringName, MaterialDefinition] = {}
	for id in ContentCatalog.get_material_ids():
		var material := ContentCatalog.get_material(id) as MaterialDefinition
		if material == null:
			push_error("[ExpeditionSystem] 玩家数据初始化失败：材料定义缺失 %s。" % id)
			return ExpeditionInitializationResult.new(false)
		material_definitions[id] = material
	if loot_definitions.is_empty() or material_definitions.is_empty():
		push_error("[ExpeditionSystem] 玩家数据初始化失败：正式战利品或材料目录为空。")
		return ExpeditionInitializationResult.new(false)
	if not (request.backpack_consumables is Dictionary) or not (request.quick_slots is Array):
		push_error("[ExpeditionSystem] 玩家数据初始化失败：消耗品交接容器类型无效。")
		return ExpeditionInitializationResult.new(false)
	var consumable_definitions: Dictionary[StringName, ConsumableDefinition] = {}
	for id in ContentCatalog.get_consumable_ids():
		var consumable := ContentCatalog.get_consumable(id) as ConsumableDefinition
		if consumable == null:
			push_error("[ExpeditionSystem] 玩家数据初始化失败：消耗品定义缺失 %s。" % id)
			return ExpeditionInitializationResult.new(false)
		consumable_definitions[id] = consumable
	var medical_recipes: Dictionary = {}
	var recipe_ids: Array[StringName] = ContentCatalog.get_expedition_recipe_ids()
	for raw_recipe_id in recipe_ids:
		var recipe_id := StringName(raw_recipe_id)
		var soul_cost := ContentCatalog.get_expedition_soul_cost(recipe_id)
		var recipe_consumable := consumable_definitions.get(recipe_id) as ConsumableDefinition
		if (
			recipe_id == &"" or not ContentCatalog.has_expedition_recipe(recipe_id)
			or recipe_consumable == null or recipe_consumable.get_content_id() != recipe_id
			or recipe_consumable.get_heal_amount() <= 0 or soul_cost < 1 or soul_cost > Profile.MAX_COUNT
		):
			push_error("[ExpeditionSystem] 玩家数据初始化失败：远征制作配方数据异常 %s。" % String(recipe_id))
			return ExpeditionInitializationResult.new(false)
		medical_recipes[recipe_id] = soul_cost
	if recipe_ids.is_empty() or medical_recipes.is_empty():
		push_error("[ExpeditionSystem] 玩家数据初始化失败：正式远征制作配方为空。")
		return ExpeditionInitializationResult.new(false)
	return ExpeditionInitializationResult.new(_expedition_manager.initialize_player_data(
		request.source_weapon, request.carried_limit_grams, request.storage_limit_grams,
		loot_definitions, material_definitions, 0, consumable_definitions,
		request.backpack_consumables, request.quick_slots, medical_recipes
	))


# 保持原有调试与探索门闩由 Manager 判定。
func can_return_to_base() -> bool:
	return _ensure_manager() and _expedition_manager.can_return_to_base()


# 查询当前操作身份，拒绝过期的撤离通知。
func is_extraction_pending(operation_id: int) -> bool:
	return _ensure_manager() and _expedition_manager.is_extraction_pending(operation_id)


# 将拒绝请求交给 Manager 的原有终局门闩。
func reject_extraction(request: ExpeditionExtractionRejectionRequest) -> bool:
	return request != null and _ensure_manager() and _expedition_manager.reject_extraction(request.operation_id, request.reason)


# 提供箱内结算结果，应用层无需读取远征内部容器。
func build_extraction_settlement(operation_id: int) -> ExtractionSettlement:
	if not _ensure_manager():
		return ExtractionSettlement.new(operation_id, "撤离未完成：远征数据不可用。")
	return _expedition_manager.build_extraction_settlement(operation_id)


# 通知远征该撤离操作已完成文件提交。
func confirm_extraction_committed(operation_id: int) -> bool:
	return _ensure_manager() and _expedition_manager.confirm_extraction_committed(operation_id)


# 应用只允许已提交的撤离操作进入返回重试。
func is_extraction_return_pending(operation_id: int) -> bool:
	return _ensure_manager() and _expedition_manager.is_extraction_return_pending(operation_id)


# 委托远征展示返回重试，无需应用持有 UI 引用。
func show_extraction_return_retry(operation_id: int) -> void:
	if _ensure_manager():
		_expedition_manager.show_extraction_return_retry(operation_id)


# 查询远征探索消耗品与生命值的独立展示快照。
func get_expedition_consumable_snapshot() -> ExpeditionConsumableContracts.ExpeditionConsumableSnapshot:
	if not _ensure_manager():
		return ExpeditionConsumableContracts.ExpeditionConsumableSnapshot.new(null, 0.0, 0.0, false)
	return _expedition_manager.get_expedition_consumable_snapshot()


# 提交探索阶段使用消耗品意图，业务规则与状态门禁由内部 Manager 决定。
func use_exploration_consumable(request: ExpeditionConsumableContracts.ExpeditionConsumableUseRequest) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	if not _ensure_manager():
		return ExpeditionConsumableContracts.ExpeditionConsumableResult.new(false, "远征消耗品数据不可用。", "", 0.0, ExpeditionConsumableContracts.ExpeditionConsumableSnapshot.new(null, 0.0, 0.0, false))
	return _expedition_manager.use_exploration_consumable(request)


# 提交探索阶段装备或替换快捷槽意图。
func equip_exploration_consumable(request: ConsumableContracts.ConsumableEquipRequest) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	if not _ensure_manager():
		return _unavailable_consumable_result("远征消耗品数据不可用。")
	return _expedition_manager.equip_exploration_consumable(request)


# 提交探索阶段卸下快捷槽意图。
func unequip_exploration_consumable(request: ConsumableContracts.ConsumableUnequipRequest) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	if not _ensure_manager():
		return _unavailable_consumable_result("远征消耗品数据不可用。")
	return _expedition_manager.unequip_exploration_consumable(request)


# 提交探索阶段交换快捷槽意图。
func swap_exploration_consumables(request: ConsumableContracts.ConsumableSwapRequest) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	if not _ensure_manager():
		return _unavailable_consumable_result("远征消耗品数据不可用。")
	return _expedition_manager.swap_exploration_consumables(request)


# 查询当前是否允许提交死亡损失结算。
func can_commit_death_return() -> bool:
	return _ensure_manager() and _expedition_manager.can_commit_death_return()


# 返回当前死亡返回操作身份，未就绪返回 -1。
func get_death_return_operation_id() -> int:
	return _expedition_manager.get_death_return_operation_id() if _ensure_manager() else -1


# 通知远征死亡消耗品结算已完成文件提交。
func confirm_death_return_committed(operation_id: int) -> bool:
	return _ensure_manager() and _expedition_manager.confirm_death_return_committed(operation_id)


# 查询指定死亡操作是否处于已提交、仅待切场状态。
func is_death_return_pending(operation_id: int) -> bool:
	return _ensure_manager() and _expedition_manager.is_death_return_pending(operation_id)


# 保存失败时在既有失败面板显示原因并保留重试入口。
func show_death_return_failure(reason: String) -> void:
	if _ensure_manager():
		_expedition_manager.show_death_return_failure(reason)


# 已提交后的切场失败只展示返回重试。
func show_death_return_retry(operation_id: int) -> void:
	if _ensure_manager():
		_expedition_manager.show_death_return_retry(operation_id)


func _unavailable_consumable_result(reason: String) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	return ExpeditionConsumableContracts.ExpeditionConsumableResult.new(
		false, reason, "", 0.0, ExpeditionConsumableContracts.ExpeditionConsumableSnapshot.new(null, 0.0, 0.0, false)
	)


# 直接 Editor 初始化失败时停止探索并清理远征数据；可重复调用。
func abort_failed_initialization() -> void:
	if _ensure_manager():
		_expedition_manager.abort_failed_initialization()


# 转发死亡确认，不改变业务事实。
func _on_death_confirmed() -> void:
	death_confirmed.emit()


# 转发调试返回请求，应用层仍需自行校验。
func _on_return_to_base_requested() -> void:
	return_to_base_requested.emit()


# 保留撤离操作身份并包装为公开 Event。
func _on_extraction_requested(operation_id: int) -> void:
	extraction_requested.emit(ExpeditionExtractionRequestedEvent.new(operation_id))


# 转发已入库操作的返回意图，不触发新的战利品入库。
func _on_extraction_return_retry_requested(operation_id: int) -> void:
	extraction_return_retry_requested.emit(ExpeditionExtractionRequestedEvent.new(operation_id))


# 转发已保存死亡的返回重试意图，不触发新的损失提交。
func _on_death_return_retry_requested(operation_id: int) -> void:
	death_return_retry_requested.emit(operation_id)
