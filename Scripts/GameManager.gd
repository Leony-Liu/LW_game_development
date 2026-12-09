## 协调主菜单、基地与新远征之间的应用级流程。
## 先完成玩家数据保存，再提交场景切换；不保存远征运行时状态。
extends Node

const WeaponInstance = preload("res://Scripts/RefCounted/WeaponInstance.gd")
const BASE_SCENE_PATH: String = "res://BaseSystem/Base.tscn"
const EXPEDITION_SCENE_PATH: String = "res://ExpeditionSystem/ExpeditionSystem.tscn"
@export var new_game_config: Resource = preload("res://Scripts/NewGame.tres")

var _transition_in_progress: bool = false

# 供场景内临时 UI 避开应用已经提交的场景切换。
func is_scene_transition_pending() -> bool:
	return _transition_in_progress


# Editor 直接运行远征也完成同一存档交接，不再留下未注入的场景。
func _ready() -> void:
	_bootstrap_direct_expedition.call_deferred()


# 等主场景入树后，只处理没有应用层注入的直接远征入口。
func _bootstrap_direct_expedition() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path != EXPEDITION_SCENE_PATH:
		return
	if not _ensure_player_weapon() or not _prepare_expedition(scene) or not PlayerSaveManager.save_with_expedition_marker(true):
		push_error("[GameManager] 直接远征初始化失败；保留原存档并停用探索。")
		var expedition := scene as ExpeditionSystem
		if expedition != null:
			expedition.abort_failed_initialization()


# 新游戏选择属于应用配置，既有武器绝不按起始数组重置。
func _ensure_player_weapon() -> bool:
	if not PlayerSaveManager.ensure_loaded():
		return false
	if PlayerSaveManager.get_current_weapon() != null:
		return true
	if new_game_config == null:
		push_error("[GameManager] 缺少必需的新游戏配置。")
		return false
	var weapon := AllWeaponData.get_weapon(new_game_config.initial_weapon_id)
	if weapon == null:
		push_error("[GameManager] 新游戏武器 ID %d 无法解析。" % new_game_config.initial_weapon_id)
		return false
	return PlayerSaveManager.initialize_new_weapon(WeaponInstance.create_starting(weapon, AllCardData.get_cards()))


# 正常进入基地，中断恢复则直接进入全新远征。
func start_game() -> bool:
	if _transition_in_progress or not _ensure_player_weapon():
		return false
	if PlayerSaveManager.was_expedition_active():
		return start_expedition()
	var scene := _instantiate_scene(BASE_SCENE_PATH)
	return scene != null and _commit_transition(scene)


# 基地设施确认与中断恢复共用保存感知的远征入口。
func start_expedition() -> bool:
	if _transition_in_progress or not _ensure_player_weapon():
		return false
	var scene := _instantiate_scene(EXPEDITION_SCENE_PATH)
	if scene == null:
		return false
	if not _prepare_expedition(scene):
		scene.free()
		return false
	return _save_and_transition(scene, true)


# 交接玩家武器和承重快照；远征负责创建独立运行时数据。
func _prepare_expedition(scene: Node) -> bool:
	var expedition := scene as ExpeditionSystem
	if expedition == null:
		push_error("[GameManager] 远征准备失败：场景根节点缺少 ExpeditionSystem Entry。")
		return false
	var limits := PlayerSaveManager.get_expedition_cargo_limits()
	if limits.is_empty():
		push_error("[GameManager] 远征准备失败：无法读取玩家承重上限。")
		return false
	var request := ExpeditionInitializationRequest.new(
		PlayerSaveManager.get_current_weapon(), limits["carried_limit_grams"], limits["storage_limit_grams"]
	)
	var result := expedition.initialize_player_data(request)
	if not result.succeeded:
		push_error("[GameManager] 远征准备失败：远征玩家数据初始化失败。")
		return false
	if not expedition.death_confirmed.is_connected(_on_expedition_death_confirmed):
		expedition.death_confirmed.connect(_on_expedition_death_confirmed)
	if not expedition.return_to_base_requested.is_connected(_on_expedition_return_requested):
		expedition.return_to_base_requested.connect(_on_expedition_return_requested)
	var extraction_handler := _on_extraction_requested.bind(expedition)
	if not expedition.extraction_requested.is_connected(extraction_handler):
		expedition.extraction_requested.connect(extraction_handler)
	var retry_handler := _on_extraction_return_retry_requested.bind(expedition)
	if not expedition.extraction_return_retry_requested.is_connected(retry_handler):
		expedition.extraction_return_retry_requested.connect(retry_handler)
	return true


# 只接受当前远征处于探索阶段的请求，不允许从其他场景调用。
func return_to_base() -> bool:
	if not OS.is_debug_build() or _transition_in_progress:
		return false
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path != EXPEDITION_SCENE_PATH:
		return false
	var expedition := scene as ExpeditionSystem
	if expedition == null or not expedition.can_return_to_base():
		return false
	print("[GameManager] 开发调试返回：不执行撤离奖励结算。")
	return _return_to_base()


# 校验、准备基地、提交材料；保存成功后仅剩切场。
func _on_extraction_requested(event: ExpeditionExtractionRequestedEvent, expedition: ExpeditionSystem) -> void:
	if event == null or not _can_process_extraction_event(expedition) or not expedition.is_extraction_pending(event.operation_id):
		return
	_transition_in_progress = true
	var settlement := expedition.build_extraction_settlement(event.operation_id)
	if not settlement.succeeded:
		_reject_extraction_before_save(expedition, event.operation_id, settlement.failure_reason)
		return
	var base := _instantiate_scene(BASE_SCENE_PATH)
	if base == null:
		_reject_extraction_before_save(expedition, event.operation_id, "撤离未完成：无法准备基地场景，请重试。")
		return
	if not PlayerSaveManager.commit_extraction_materials(settlement.wood, settlement.iron, settlement.steel, settlement.gold):
		base.free()
		_reject_extraction_before_save(expedition, event.operation_id, "撤离未完成：材料结算保存失败，请重试。")
		return
	if not expedition.confirm_extraction_committed(event.operation_id):
		push_error("[GameManager] 材料已保存，但远征终局确认失败。")
	_return_after_extraction(expedition, event.operation_id, base)


# 只处理当前远征；正在保存或切场的重入通知直接忽略。
func _can_process_extraction_event(expedition: ExpeditionSystem) -> bool:
	return (
		not _transition_in_progress and is_instance_valid(expedition)
		and get_tree().current_scene == expedition and expedition.scene_file_path == EXPEDITION_SCENE_PATH
	)


# 持久化之前拒绝时释放应用和远征门闩，保留箱内物品。
func _reject_extraction_before_save(expedition: ExpeditionSystem, operation_id: int, reason: String) -> void:
	_transition_in_progress = false
	if not expedition.reject_extraction(ExpeditionExtractionRejectionRequest.new(operation_id, reason)):
		push_warning("[GameManager] 撤离失败通知已失效，保留当前终局状态。")
		return
	push_warning("[GameManager] %s 随身与箱内物品均保留。" % reason)


# 已提交的撤离只重新准备基地并切场，不走保存入口。
func _on_extraction_return_retry_requested(event: ExpeditionExtractionRequestedEvent, expedition: ExpeditionSystem) -> void:
	if event == null or not _can_process_extraction_event(expedition) or not expedition.is_extraction_return_pending(event.operation_id):
		return
	_return_after_extraction(expedition, event.operation_id, _instantiate_scene(BASE_SCENE_PATH))


# 场景切换失败保留已入账状态，仅提供返回重试。
func _return_after_extraction(expedition: ExpeditionSystem, operation_id: int, base: Node) -> void:
	if base != null and _commit_transition(base):
		return
	_transition_in_progress = false
	expedition.show_extraction_return_retry(operation_id)


# 监听者处理返回请求并检查结果，失败时保留当前远征供恢复或重试。
func _on_expedition_return_requested() -> void:
	if not return_to_base():
		push_error("[GameManager] 主动返回基地未提交；保留当前场景及可恢复的玩家数据。")


# 仅处理远征协调器发出的死亡确认通知，胜利仍由远征内部处理。
func _on_expedition_death_confirmed() -> void:
	if _transition_in_progress:
		return
	if not _return_to_base():
		push_error("[GameManager] 死亡确认后的返回未提交；保留当前场景供重试。")


# 主动返回与死亡确认复用同一保存、清标记和场景切换路径。
func _return_to_base() -> bool:
	var scene := _instantiate_scene(BASE_SCENE_PATH)
	return scene != null and _save_and_transition(scene, false)


# 准备场景先于保存，加载失败不会更改恢复标记。
func _instantiate_scene(path: String) -> Node:
	var packed := ResourceLoader.load(path) as PackedScene
	if packed == null or not packed.can_instantiate():
		push_error("[GameManager] 无法加载场景 %s；保留当前场景与恢复标记。" % path)
		return null
	return packed.instantiate()


# 只在保存成功后提交；切换失败则持久化回滚原标记。
func _save_and_transition(scene: Node, active: bool) -> bool:
	var previous := PlayerSaveManager.was_expedition_active()
	if not PlayerSaveManager.save_with_expedition_marker(active):
		push_error("[GameManager] 场景切换取消：玩家数据保存失败。")
		scene.free()
		return false
	if _commit_transition(scene):
		return true
	if not PlayerSaveManager.save_with_expedition_marker(previous):
		push_error("[GameManager] 场景未切换且恢复标记回滚写入失败；停止流程，请修复存储后重试。")
	return false


# 使用已配置但尚未入树的实例，保留原生 SceneTree 切换生命周期。
func _commit_transition(scene: Node) -> bool:
	_transition_in_progress = true
	var result := get_tree().change_scene_to_node(scene)
	if result != OK:
		_transition_in_progress = false
		push_error("[GameManager] 场景切换失败：%s。" % error_string(result))
		scene.free()
		return false
	get_tree().scene_changed.connect(_on_scene_changed, CONNECT_ONE_SHOT)
	return true


# 场景真正入树后再报告完成；鼠标由玩家表现组件管理。
func _on_scene_changed() -> void:
	_transition_in_progress = false
	if get_tree().current_scene != null:
		print("[GameManager] 场景切换完成：%s。" % get_tree().current_scene.scene_file_path)
