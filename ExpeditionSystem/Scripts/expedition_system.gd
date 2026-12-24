## ExpeditionSystem 对应用层的唯一业务入口。
## 验证边界请求、委托内部 Manager，并转发已发生的通知。
class_name ExpeditionSystem
extends Node

const ExtractionSettlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")
const LootDefinition = preload("res://Scripts/Content/LootDefinition.gd")
const MaterialDefinition = preload("res://Scripts/Content/MaterialDefinition.gd")

signal death_confirmed
signal return_to_base_requested
signal extraction_requested(event: ExpeditionExtractionRequestedEvent)
signal extraction_return_retry_requested(event: ExpeditionExtractionRequestedEvent)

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
	return ExpeditionInitializationResult.new(_expedition_manager.initialize_player_data(
		request.source_weapon, request.carried_limit_grams, request.storage_limit_grams,
		loot_definitions, material_definitions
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
