## 协调一次远征内的 World 与 Battle 边界。
## 持有独立 ExpeditionPlayerData，并上报死亡确认。
class_name ExpeditionManager
extends Node

const ExpeditionPlayerData = preload("res://Scripts/RefCounted/ExpeditionPlayerData.gd")
const CardWorkbenchSession = preload("res://Scripts/RefCounted/CardWorkbenchSession.gd")
const BattleEndedEvent = preload("res://ExpeditionSystem/BattleSystem/Scripts/BattleEndedEvent.gd")
const LootPickup = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd")
const LootCargo = preload("res://Scripts/RefCounted/ExpeditionLootCargo.gd")
const ConversionStorage = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/ConversionStorageFacility.gd")
const ExtractionSettlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")
const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")
const TEST_LOOT_PLACED_META: StringName = &"_expedition_test_loot_placed"
const TEST_LOOT_Y: float = 0.1
const TEST_LOOT_TOP_Z: float = 2.6
const TEST_LOOT_ROW_SPACING: float = 1.05
const TEST_LOOT_COLUMN_SPACING: float = 1.8
const TEST_LOOT_INNER_X: float = 2.4

signal death_confirmed
signal return_to_base_requested
signal extraction_requested(operation_id: int)
signal extraction_return_retry_requested(operation_id: int)
signal soul_balance_changed(current_balance: int)

enum TerminalState { ACTIVE, EXTRACTING, DEAD, EXTRACTED }
var _terminal_state := TerminalState.ACTIVE
var _extraction_operation_id := 0

@export var world_manager: WorldManager
@export var battle_manager: BattleManager
@export var result_ui: ExpeditionResultUI
@export var player_menu: Control
@export var conversion_storage_panel: Control
@export var expedition_map: Control
@export var card_workbench: Control
@export var enable_test_loot_layout: bool = false

@export_category("玩家战斗属性")
@export var player_attributes_configured: bool = false
@export var player_entity_id: String = ""
@export var player_entity_name: String = ""
@export var player_max_hp: float = 0.0
@export var player_current_hp: float = 0.0
@export var player_shield: float = 0.0
@export var player_max_stamina: float = 0.0
@export var player_current_stamina: float = 0.0
@export var player_stamina_regen_rate: float = 0.0
@export var player_max_mana: float = 0.0
@export var player_current_mana: float = 0.0
@export var player_mana_regen_rate: float = 0.0
@export var player_custom_properties: Dictionary = {}

var _is_starting_battle := false
var _result_pending := false
var _deck_initialized := false
var _expedition_player_data: ExpeditionPlayerData
var _loot_definitions: Dictionary[StringName, LootDefinition] = {}
var _material_definitions: Dictionary[StringName, MaterialDefinition] = {}
var _material_order: Array[StringName] = []
var _player_menu_open := false
var _storage_panel_open := false
var _storage_facility: ConversionStorage
var _map_open := false
var _workbench_open := false
var _encounter_accepted := false
var _encounter_reward_active := false
var _encounter_soul_reward: int = 0
var _encounter_reward_claimed := false
var _preview_pickup: LootPickup
var _preview_cargo_version: int = -1
var _cargo_version: int = 0


# 当前远征的唯一终局门闩，同时拒绝战斗、结果和世界转换冲突。
func _can_begin_terminal_operation() -> bool:
	return (
		is_inside_tree() and owner != null and get_tree().current_scene == owner
		and _deck_initialized and _terminal_state == TerminalState.ACTIVE
		and is_instance_valid(world_manager) and is_instance_valid(battle_manager)
		and world_manager.can_interact_in_exploration()
		and not _is_starting_battle and not _result_pending
		and not battle_manager.is_battle_active and not battle_manager.is_starting_battle()
	)


# L 只供开发调试，不能作为发布版的撤离或结算路径。
func can_return_to_base() -> bool:
	return OS.is_debug_build() and _can_begin_terminal_operation()


# 上层持有终局状态，设施只接收当前交互是否可用。
func _process(_delta: float) -> void:
	if _workbench_open and (not _can_keep_workbench_open() or not is_instance_valid(card_workbench) or not card_workbench.has_valid_context()):
		close_workbench(false)
	if _encounter_accepted and is_instance_valid(battle_manager) and not battle_manager.is_battle_active and battle_manager.battle_result == BattleManager.BattleResult.NONE:
		_clear_encounter_state()
	if _map_open and not _can_keep_map_open():
		_close_expedition_map(false)
	if _player_menu_open and not _can_keep_exploration_modal():
		_close_player_menu(false)
	if _storage_panel_open and not _can_keep_storage_panel_open():
		_close_storage_panel(_can_keep_exploration_modal())
	if is_instance_valid(world_manager):
		world_manager.update_interaction_targets(_can_begin_terminal_operation())
	_refresh_loot_preview()


# 接受只代表已锁定操作并上报，应用层仍须验证结算及保存。
func request_extraction(room: RoomData, facility: Node3D) -> bool:
	if not _can_begin_terminal_operation() or not world_manager.is_extraction_context_valid(room, facility):
		return false
	if not extraction_requested.has_connections():
		world_manager.show_extraction_status("撤离不可用：应用处理入口未连接。")
		push_error("[ExpeditionManager] 撤离请求失败：应用处理入口未连接；保留远征。")
		return false
	_terminal_state = TerminalState.EXTRACTING
	_close_expedition_map(false)
	_close_player_menu(false)
	_close_storage_panel(false)
	_extraction_operation_id += 1
	world_manager.update_interaction_targets(false)
	print("[ExpeditionManager] 撤离请求已接受，开始校验结算依赖。")
	extraction_requested.emit(_extraction_operation_id)
	return true


# 失败只释放匹配操作，死亡或旧请求回调不能重新打开远征。
func reject_extraction(operation_id: int, reason: String) -> bool:
	if _terminal_state != TerminalState.EXTRACTING or operation_id != _extraction_operation_id:
		return false
	_terminal_state = TerminalState.ACTIVE
	world_manager.show_extraction_status(reason)
	world_manager.update_interaction_targets(_can_begin_terminal_operation())
	return true


# 上层在处理通知时校验操作身份，避免旧场景通知提交终局。
func is_extraction_pending(operation_id: int) -> bool:
	return _terminal_state == TerminalState.EXTRACTING and operation_id == _extraction_operation_id


# 只按箱内完整物品件数生成候选结果，不转换材料或新增黄金。
func build_extraction_settlement(operation_id: int) -> ExtractionSettlement:
	if not is_extraction_pending(operation_id) or _expedition_player_data == null:
		return ExtractionSettlement.new(operation_id, "撤离未完成：远征操作已失效。")
	var cargo := _expedition_player_data.get_loot_cargo()
	if cargo == null or _loot_definitions.is_empty():
		return ExtractionSettlement.new(operation_id, "撤离未完成：缺少储物箱或正式战利品定义。")
	var quantities: Dictionary = cargo.get_storage_snapshot().get("quantities", {})
	var candidates: Dictionary = {}
	for raw_id in quantities:
		if not (raw_id is String or raw_id is StringName):
			return ExtractionSettlement.new(operation_id, "撤离未完成：箱内物品引用类型无效。")
		var content_id := StringName(raw_id)
		if not _loot_definitions.has(content_id):
			return ExtractionSettlement.new(operation_id, "撤离未完成：箱内物品 %s 缺少定义。" % content_id)
		var quantity: Variant = quantities[raw_id]
		if not quantity is int or quantity <= 0:
			return ExtractionSettlement.new(operation_id, "撤离未完成：箱内物品 %s 的数量无效。" % content_id)
		candidates[content_id] = quantity
	return ExtractionSettlement.new(operation_id, "", candidates)


# 存档提交后锁定终局，当前实例只允许完成返回。
func confirm_extraction_committed(operation_id: int) -> bool:
	if not is_extraction_pending(operation_id):
		return false
	_terminal_state = TerminalState.EXTRACTED
	return true


# 查询同一操作是否已经结算、仍待切场。
func is_extraction_return_pending(operation_id: int) -> bool:
	return _terminal_state == TerminalState.EXTRACTED and operation_id == _extraction_operation_id


# 切场失败时锁住探索输入，并显示只重试返回的按钮。
func show_extraction_return_retry(operation_id: int) -> void:
	if not is_extraction_return_pending(operation_id):
		return
	if not world_manager.is_exploration_modal_valid():
		if not world_manager.begin_exploration_modal():
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	result_ui.show_extraction_return_retry()


# 重试意图携带原撤离身份，由应用层重新准备基地。
func _on_extraction_return_retry_pressed() -> void:
	if is_extraction_return_pending(_extraction_operation_id):
		extraction_return_retry_requested.emit(_extraction_operation_id)

# 在焦点遍历前消费 Tab；关闭时不拦截其他系统的 Esc。
func _input(event: InputEvent) -> void:
	if owner == null or get_tree().current_scene != owner or (event is InputEventKey and event.echo):
		return
	if (_workbench_open or _storage_panel_open) and (event.is_action_pressed("toggle_expedition_map") or event.is_action_pressed("toggle_weapon_deck_viewer")):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_expedition_map"):
		get_viewport().set_input_as_handled()
		if _map_open:
			_close_expedition_map(true)
		else:
			_open_expedition_map()
	elif event.is_action_pressed("toggle_weapon_deck_viewer"):
		get_viewport().set_input_as_handled()
		if _player_menu_open:
			_close_player_menu(true)
		elif _can_begin_terminal_operation() and not GameManager.is_scene_transition_pending():
			_open_player_menu()
	elif _player_menu_open and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close_player_menu(true)
	elif _storage_panel_open and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close_storage_panel(true)

# M 只在既有探索资格满足且没有牌组模态时打开地图。
func _open_expedition_map() -> void:
	if _workbench_open or _map_open or _player_menu_open or not _can_begin_terminal_operation() or GameManager.is_scene_transition_pending():
		return
	if not is_instance_valid(expedition_map):
		push_error("[ExpeditionManager] 地图未打开：缺少 ExpeditionMap 场景引用。")
		return
	if not world_manager.begin_expedition_map():
		return
	_map_open = true
	_on_expedition_map_updated(world_manager.get_expedition_map_snapshot())
	expedition_map.show()

# 地图期间不要求移动仍启用，而是核验 World 持有的输入挂起状态。
func _can_keep_map_open() -> bool:
	return (
		is_inside_tree() and owner != null and get_tree().current_scene == owner
		and not GameManager.is_scene_transition_pending()
		and _terminal_state == TerminalState.ACTIVE and not _is_starting_battle and not _result_pending
		and is_instance_valid(battle_manager) and not battle_manager.is_battle_active
		and not battle_manager.is_starting_battle() and is_instance_valid(world_manager)
		and world_manager.is_expedition_map_valid()
	)

# 手动关闭恢复正常探索输入；自动关闭不覆盖新世界阶段的控制状态。
func _close_expedition_map(manual: bool) -> void:
	if not _map_open:
		return
	var restore_controls := manual and _can_keep_map_open()
	_map_open = false
	if is_instance_valid(expedition_map):
		expedition_map.hide()
	if is_instance_valid(world_manager):
		world_manager.end_expedition_map(restore_controls)

# 显示层只接收 World 提供的发现快照，不自行重建探索状态。
func _on_expedition_map_updated(snapshot: Dictionary) -> void:
	if is_instance_valid(expedition_map):
		expedition_map.display_map(snapshot)

# 未来设施复用此入口；不新增快捷键或实例。
func open_workbench() -> bool:
	if _workbench_open:
		return _can_keep_workbench_open() and is_instance_valid(card_workbench) and card_workbench.has_valid_context()
	if _map_open or _player_menu_open or not _can_begin_terminal_operation() or GameManager.is_scene_transition_pending():
		return false
	if not is_instance_valid(card_workbench) or get_workbench_session() == null:
		push_error("[ExpeditionManager] 工作台未打开：缺少界面或业务会话。")
		return false
	if not world_manager.begin_exploration_modal():
		return false
	_workbench_open = true
	if not card_workbench.open_workbench(self):
		close_workbench(true)
		return false
	return true

# 只公开当前模态归属，界面不能绕过协调器自行打开。
func is_workbench_open() -> bool:
	return _workbench_open

# World 校验当前设施后上报，再通过原工作台打开门闩。
func _on_workbench_requested(room: RoomData, facility: Node3D) -> void:
	if not world_manager.is_workbench_context_valid(room, facility):
		return
	if not open_workbench():
		push_warning("[ExpeditionManager] 工作台请求未打开：当前远征或模态状态不允许。")

# 入包成功才消耗地上批次；失败保留原位并提示玩家。
func _on_loot_pickup_requested(pickup: LootPickup) -> void:
	if not _can_begin_terminal_operation() or not world_manager.is_pickup_context_valid(pickup) or not pickup.is_claim_pending():
		return
	var cargo := _expedition_player_data.get_loot_cargo() if _expedition_player_data != null else null
	if cargo == null:
		pickup.show_status("随身容器不可用")
		return
	var result := cargo.try_add_loot(pickup.item_id, pickup.quantity)
	match result:
		LootCargo.Result.OK:
			_cargo_version += 1
			_preview_pickup = null
			pickup.mark_claimed()
		LootCargo.Result.CAPACITY_EXCEEDED:
			pickup.show_status("随身承重不足")
		LootCargo.Result.UNKNOWN_ITEM:
			pickup.show_status("未知远征物品")
		LootCargo.Result.INVALID_QUANTITY:
			pickup.show_status("物品数量无效")
		_:
			pickup.show_status("当前无法拾取")

# 共用现有探索模态有效性及战斗/场景门闩。
func _can_keep_workbench_open() -> bool:
	return _deck_initialized and _can_keep_exploration_modal()

# 手动关闭恢复打开前状态，自动关闭不覆盖新世界阶段的控制。
func close_workbench(manual: bool = true) -> void:
	if not _workbench_open:
		return
	var restore_controls := manual and _can_keep_workbench_open()
	_workbench_open = false
	if is_instance_valid(card_workbench):
		card_workbench.clear_context()
	if is_instance_valid(world_manager):
		world_manager.end_exploration_modal(restore_controls)

# 在探索中打开统一菜单，提供随身快照和只读实战牌组。
func _open_player_menu() -> void:
	if _player_menu_open or _map_open or not _can_begin_terminal_operation() or GameManager.is_scene_transition_pending():
		return
	var cargo := _expedition_player_data.get_loot_cargo()
	if not is_instance_valid(player_menu) or not player_menu.validate_configuration() or cargo == null:
		push_error("[ExpeditionManager] 玩家菜单未打开：界面或随身容器配置缺失。")
		return
	if not world_manager.begin_exploration_modal():
		return
	_player_menu_open = true
	player_menu.open_menu(get_player_deck(), _cargo_display(cargo.get_carried_snapshot(), true))

# 模态期间允许维持窗口，但任何世界、战斗或场景冲突都会使其失效。
func _can_keep_exploration_modal() -> bool:
	return (
		is_inside_tree() and owner != null and get_tree().current_scene == owner
		and not GameManager.is_scene_transition_pending()
		and _terminal_state == TerminalState.ACTIVE and not _is_starting_battle and not _result_pending
		and is_instance_valid(battle_manager) and not battle_manager.is_battle_active
		and not battle_manager.is_starting_battle() and is_instance_valid(world_manager)
		and world_manager.is_exploration_modal_valid()
	)

# 恢复资格必须在清理前确认；自动关闭绝不回写旧探索模式。
func _close_player_menu(manual: bool = true) -> void:
	if not _player_menu_open:
		return
	var restore_controls := manual and _can_keep_exploration_modal()
	_player_menu_open = false
	if is_instance_valid(player_menu):
		player_menu.close_menu()
	if is_instance_valid(world_manager):
		world_manager.end_exploration_modal(restore_controls)

# 仅由已选中的 E 目标打开，协调器提供两边的库存快照。
func _on_conversion_storage_requested(facility: ConversionStorage) -> void:
	if not _can_begin_terminal_operation() or GameManager.is_scene_transition_pending():
		return
	if world_manager.get_active_interaction_target() != facility or not world_manager.is_conversion_storage_in_range(facility):
		return
	var cargo := _expedition_player_data.get_loot_cargo()
	if not is_instance_valid(conversion_storage_panel) or cargo == null:
		push_error("[ExpeditionManager] 转化储物箱未打开：界面或远征容器缺失。")
		return
	if not world_manager.begin_exploration_modal():
		return
	_storage_facility = facility
	_storage_panel_open = true
	conversion_storage_panel.open_panel(
		_cargo_display(cargo.get_carried_snapshot(), false), _cargo_display(cargo.get_storage_snapshot(), false)
	)


# 模态有效且玩家仍在同一初始房箱体范围内才可提交。
func _can_keep_storage_panel_open() -> bool:
	return (
		_storage_panel_open and is_instance_valid(conversion_storage_panel)
		and _can_keep_exploration_modal() and world_manager.is_conversion_storage_in_range(_storage_facility)
	)


# 清除实体和面板会话；只有仍可恢复的探索模态才交还控制。
func _close_storage_panel(restore_requested: bool = true) -> void:
	if not _storage_panel_open:
		return
	var restore_controls := restore_requested and _can_keep_exploration_modal()
	_storage_panel_open = false
	_storage_facility = null
	if is_instance_valid(conversion_storage_panel):
		conversion_storage_panel.close_panel()
	if is_instance_valid(world_manager):
		world_manager.end_exploration_modal(restore_controls)


# 处理单件放下意图，身份由远征容器再次校验。
func _on_deposit_instance_requested(instance_id: int) -> void:
	if not _can_keep_storage_panel_open():
		return
	var cargo := _expedition_player_data.get_loot_cargo()
	var result := cargo.try_deposit_instance(instance_id)
	if result == LootCargo.Result.OK:
		_cargo_version += 1
	var message := "储物箱剩余承重不足。" if result == LootCargo.Result.CAPACITY_EXCEEDED else ""
	_refresh_storage_panel(cargo, result, message)


# 整批移动；空间不足时按原快照计算缺少的承重。
func _on_deposit_all_requested() -> void:
	if not _can_keep_storage_panel_open():
		return
	var cargo := _expedition_player_data.get_loot_cargo()
	var result := cargo.try_deposit_all()
	if result == LootCargo.Result.OK:
		_cargo_version += 1
	var message := ""
	if result == LootCargo.Result.CAPACITY_EXCEEDED:
		var carried := cargo.get_carried_snapshot()
		var storage := cargo.get_storage_snapshot()
		var shortage: int = carried["weight_grams"] - (storage["limit_grams"] - storage["weight_grams"])
		message = "储物箱还差 %s kg 承重，未转移任何物品。" % String.num(shortage / 1000.0, 3).trim_suffix(".0")
	_refresh_storage_panel(cargo, result, message)


# 提交成功或失败后均以真实库存刷新面板。
func _refresh_storage_panel(cargo: LootCargo, result: LootCargo.Result, message: String) -> void:
	if result != LootCargo.Result.OK and message.is_empty():
		message = "当前无法转移，请核对随身物品。"
	conversion_storage_panel.refresh(
		_cargo_display(cargo.get_carried_snapshot(), false), _cargo_display(cargo.get_storage_snapshot(), false), message
	)


# 由远征补齐正式定义，背包按种类汇总，储物箱保留逐件实例身份。
func _cargo_display(snapshot: Dictionary, grouped: bool) -> Contracts.ExpeditionLootContainerView:
	var rows: Array[Contracts.ExpeditionLootView] = []
	if grouped:
		var quantities: Dictionary = snapshot.get("quantities", {})
		for raw_id in quantities:
			var view := _make_loot_view(StringName(raw_id), int(quantities[raw_id]), 0)
			if view != null:
				rows.append(view)
	else:
		var instances: Dictionary = snapshot.get("instances", {})
		for raw_instance_id in instances:
			var view := _make_loot_view(
				StringName(instances[raw_instance_id]), 1, int(raw_instance_id)
			)
			if view != null:
				rows.append(view)
	return Contracts.ExpeditionLootContainerView.new(
		rows, int(snapshot.get("weight_grams", 0)), int(snapshot.get("limit_grams", 0))
	)


# 从只读定义构造独立展示项，材料按配置顺序列出全部单件产出。
func _make_loot_view(
	content_id: StringName, quantity: int, instance_id: int = 0
) -> Contracts.ExpeditionLootView:
	var definition: LootDefinition = _loot_definitions.get(content_id)
	if definition == null:
		push_error("[ExpeditionManager] 无法展示战利品 %s：缺少正式定义。" % content_id)
		return null
	var yield_views: Array[Contracts.ExpeditionLootYieldView] = []
	var yields: Dictionary[StringName, int] = definition.get_yields()
	for material_id in _material_order:
		if not yields.has(material_id):
			continue
		var material: MaterialDefinition = _material_definitions.get(material_id)
		var material_name: String = material.get_display_name() if material != null else String(material_id)
		yield_views.append(Contracts.ExpeditionLootYieldView.new(
			material_id, material_name, int(yields[material_id])
		))
	return Contracts.ExpeditionLootView.new(
		content_id, definition.get_display_name(), definition.get_icon(), quantity,
		definition.get_weight_grams(), instance_id, yield_views
	)


# 只为 World 当前选中的掉落点刷新正式预览与随身承重，不改变目标选择。
func _refresh_loot_preview() -> void:
	var pickup: LootPickup = null
	if is_instance_valid(world_manager):
		pickup = world_manager.get_active_loot_pickup()
	if pickup == null:
		_preview_pickup = null
		return
	if pickup == _preview_pickup and _preview_cargo_version == _cargo_version:
		return
	if _expedition_player_data == null:
		return
	var cargo := _expedition_player_data.get_loot_cargo()
	if cargo == null:
		return
	var snapshot := cargo.get_carried_snapshot()
	var loot_view := pickup.get_loot_view()
	if loot_view == null:
		loot_view = _make_loot_view(pickup.item_id, pickup.quantity)
	if loot_view == null:
		return
	var player: CharacterBody3D = null
	if is_instance_valid(world_manager) and is_instance_valid(world_manager.player_visual):
		player = world_manager.player_visual.player
	pickup.configure_interaction(
		player, true,
		Contracts.ExpeditionLootPickupPreview.new(
			loot_view, int(snapshot.get("weight_grams", 0)), int(snapshot.get("limit_grams", 0))
		)
	)
	_preview_pickup = pickup
	_preview_cargo_version = _cargo_version


# 离开场景时只清理会话，不重新启用即将退出的玩家。
func _exit_tree() -> void:
	close_workbench(false)
	_close_expedition_map(false)
	_close_player_menu(false)
	_close_storage_panel(false)
	clear_player_data()


# 开发快捷键仍只上报意图；应用层另做 debug 与场景校验。
func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if event is InputEventKey and event.echo:
		return
	if event.is_action_pressed("return_to_base") and can_return_to_base():
		get_viewport().set_input_as_handled()
		return_to_base_requested.emit()


# 校验正式定义后创建武器、空容器和独立上限；只发布完整的本次远征数据。
func initialize_player_data(
	source: WeaponInstance, carried_limit_grams: int, storage_limit_grams: int,
	loot_definitions: Dictionary, material_definitions: Dictionary, initial_soul: int = 0
) -> bool:
	if source == null or carried_limit_grams <= 0 or storage_limit_grams <= 0:
		push_error("[ExpeditionManager] 玩家数据初始化失败：来源武器或承重上限无效。")
		return false
	var normalized_materials := _normalize_material_definitions(material_definitions)
	if normalized_materials.is_empty():
		push_error("[ExpeditionManager] 玩家数据初始化失败：正式材料定义无效。")
		return false
	var normalized_loot := _normalize_loot_definitions(loot_definitions, normalized_materials)
	if normalized_loot.is_empty():
		push_error("[ExpeditionManager] 玩家数据初始化失败：正式战利品定义无效。")
		return false
	var data := ExpeditionPlayerData.new()
	if not data.initialize_from_weapon(
		source, initial_soul, Callable(AllCardData, "get_card_pool"),
		player_max_hp, player_current_hp, normalized_loot, carried_limit_grams, storage_limit_grams
	):
		push_error("[ExpeditionManager] 玩家数据初始化失败。")
		return false
	# 新数据完整创建后才清理旧会话并发布，失败不改变现有状态。
	clear_player_data()
	_loot_definitions = normalized_loot
	_material_definitions = normalized_materials
	_material_order = _sorted_material_order(normalized_materials)
	_expedition_player_data = data
	data.get_wallet().balance_changed.connect(_on_soul_balance_changed)
	_deck_initialized = true
	if is_node_ready():
		_try_place_test_loot_layout()
	var cards := get_player_deck()
	var content_state := "CONFIGURED_EMPTY" if cards.is_empty() else "READY"
	print(
		"[ExpeditionManager] 玩家数据初始化完成：独立武器副本、%d 种战利品定义，内容状态 %s，战斗牌数量 %d。"
		% [normalized_loot.size(), content_state, cards.size()]
	)
	return true


# 规范化材料定义副本，拒绝缺失字段、重复键或非法排序值。
func _normalize_material_definitions(
	raw_definitions: Dictionary
) -> Dictionary[StringName, MaterialDefinition]:
	var checked: Dictionary[StringName, MaterialDefinition] = {}
	for raw_id in raw_definitions:
		if not (raw_id is String or raw_id is StringName):
			return {}
		var content_id := StringName(raw_id)
		var definition := raw_definitions[raw_id] as MaterialDefinition
		if (
			content_id == &"" or checked.has(content_id) or definition == null
			or definition.get_content_id() != content_id
			or definition.get_display_name().strip_edges().is_empty()
		):
			return {}
		checked[content_id] = definition
	return checked


# 规范化战利品定义并确认全部产出引用已注册材料。
func _normalize_loot_definitions(
	raw_definitions: Dictionary, material_definitions: Dictionary[StringName, MaterialDefinition]
) -> Dictionary[StringName, LootDefinition]:
	var checked: Dictionary[StringName, LootDefinition] = {}
	for raw_id in raw_definitions:
		if not (raw_id is String or raw_id is StringName):
			return {}
		var content_id := StringName(raw_id)
		var definition := raw_definitions[raw_id] as LootDefinition
		if (
			content_id == &"" or checked.has(content_id) or definition == null
			or definition.get_content_id() != content_id
			or definition.get_display_name().strip_edges().is_empty()
			or definition.get_weight_grams() <= 0
		):
			return {}
		var yields := definition.get_yields()
		if yields.is_empty():
			return {}
		for material_id in yields:
			var amount: Variant = yields[material_id]
			if not material_definitions.has(material_id):
				return {}
			if not amount is int or amount <= 0:
				return {}
		checked[content_id] = definition
	return checked


# 材料顺序沿用配置排序值，用于预览与分解提示的一致展示。
func _sorted_material_order(
	material_definitions: Dictionary[StringName, MaterialDefinition]
) -> Array[StringName]:
	var ids: Array[StringName] = []
	for id in material_definitions:
		ids.append(id)
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var first := material_definitions[a].get_sort_order()
		var second := material_definitions[b].get_sort_order()
		return String(a) < String(b) if first == second else first < second
	)
	return ids


# 新地图挂载了新的初始房，只在开发构建且开关启用时尝试摆放一次。
func _on_initial_room_assembled() -> void:
	_try_place_test_loot_layout()


# 兼容应用切场前注入和直接运行场景后的注入；每张新地图至多摆放一次。
func _try_place_test_loot_layout() -> void:
	if not enable_test_loot_layout or not OS.is_debug_build():
		return
	if not _deck_initialized or _loot_definitions.is_empty():
		return
	if (
		not is_instance_valid(world_manager) or not is_instance_valid(world_manager.room_set)
		or not is_instance_valid(world_manager.player_visual)
	):
		return
	var rooms: Dictionary = world_manager.mapdata.get("rooms", {})
	var initial_room: RoomData = rooms.get(world_manager.initial_room_coords)
	if initial_room == null:
		return
	var room_instance := world_manager.room_set.get_room_instance(initial_room)
	if room_instance == null or not room_instance.is_inside_tree():
		return
	if room_instance.has_meta(TEST_LOOT_PLACED_META):
		return
	# 先记下本次地图已处理，避免任何重复信号再次生成第二组测试物品。
	room_instance.set_meta(TEST_LOOT_PLACED_META, true)
	var requests := _build_test_loot_layout()
	if requests.is_empty():
		push_warning("[ExpeditionManager] 开发战利品布局为空，未摆放测试物品。")
		return
	if not world_manager.place_initial_room_loot(requests):
		push_warning("[ExpeditionManager] 开发战利品布局未完成摆放，本张地图不重试。")
		return
	print("[ExpeditionManager] 开发战利品摆放完成：%d 种，每种一件。" % requests.size())


# 按材料展示顺序生成单列分组，混合产出列置末；仅用于开发验证。
func _build_test_loot_layout() -> Array[Contracts.ExpeditionLootPlacementRequest]:
	var requests: Array[Contracts.ExpeditionLootPlacementRequest] = []
	var single_groups: Dictionary = {}
	for material_id in _material_order:
		single_groups[material_id] = []
	var mixed_group: Array[StringName] = []
	for content_id in _loot_definitions:
		var definition := _loot_definitions[content_id]
		var yields := definition.get_yields()
		if yields.size() == 1 and single_groups.has(yields.keys()[0]):
			single_groups[yields.keys()[0]].append(content_id)
		else:
			mixed_group.append(content_id)
	var active_groups: Array = []
	for material_id in _material_order:
		if not single_groups[material_id].is_empty():
			active_groups.append(single_groups[material_id])
	if not mixed_group.is_empty():
		active_groups.append(mixed_group)
	var column_count := active_groups.size()
	if column_count == 0:
		return requests
	var left_count := ceili(column_count / 2.0)
	var column_positions: Array[float] = []
	for index in left_count:
		column_positions.append(
			-TEST_LOOT_INNER_X - float(left_count - 1 - index) * TEST_LOOT_COLUMN_SPACING
		)
	for index in column_count - left_count:
		column_positions.append(TEST_LOOT_INNER_X + float(index) * TEST_LOOT_COLUMN_SPACING)
	for column_index in column_count:
		var group: Array = active_groups[column_index]
		for row_index in group.size():
			var content_id: StringName = group[row_index]
			var view := _make_loot_view(content_id, 1)
			if view == null:
				continue
			var local_position := Vector3(
				column_positions[column_index], TEST_LOOT_Y,
				TEST_LOOT_TOP_Z + float(row_index) * TEST_LOOT_ROW_SPACING
			)
			requests.append(Contracts.ExpeditionLootPlacementRequest.new(view, local_position))
	return requests


# 清理仅释放本次远征数据，不写入持久武器或存档。
func clear_player_data() -> void:
	if is_instance_valid(world_manager):
		world_manager.update_interaction_targets(false)
	close_workbench(false)
	_close_storage_panel(false)
	_clear_encounter_state()
	_deck_initialized = false
	_loot_definitions.clear()
	_material_definitions.clear()
	_material_order.clear()
	_preview_pickup = null
	_preview_cargo_version = -1
	_cargo_version = 0
	if _expedition_player_data != null:
		var wallet := _expedition_player_data.get_wallet()
		if wallet != null and wallet.balance_changed.is_connected(_on_soul_balance_changed):
			wallet.balance_changed.disconnect(_on_soul_balance_changed)
		_expedition_player_data.clear()
	_expedition_player_data = null


# 直接运行场景的启动失败由远征内部清理并停用探索控制。
func abort_failed_initialization() -> void:
	clear_player_data()
	if is_instance_valid(world_manager) and is_instance_valid(world_manager.player_visual):
		world_manager.player_visual.suspend_after_world_initialization_failure()


# 未初始化时只返回安全默认值，不创建钱包。
func get_soul_balance() -> int:
	var wallet: RefCounted = _expedition_player_data.get_wallet() if _expedition_player_data != null else null
	return wallet.get_soul_balance() if wallet != null else 0


# 将收入交给远征钱包，不维护第二份余额。
func add_soul(amount: int) -> bool:
	var wallet: RefCounted = _expedition_player_data.get_wallet() if _expedition_player_data != null else null
	return wallet.add_soul(amount) if wallet != null else false


# 将支出交给远征钱包，余额不足时保留原值。
func try_spend_soul(amount: int) -> bool:
	var wallet: RefCounted = _expedition_player_data.get_wallet() if _expedition_player_data != null else null
	return wallet.try_spend_soul(amount) if wallet != null else false


# 向上转发已提交的余额变化。
func _on_soul_balance_changed(current_balance: int) -> void:
	soul_balance_changed.emit(current_balance)


# 暴露远征副本的完整武器，绝不返回 Base 来源武器。
func get_expedition_weapon() -> WeaponInstance:
	return _expedition_player_data.get_weapon_instance() if _expedition_player_data != null else null


# 不复制待选状态，未来 UI 通过同一会话执行业务操作。
func get_workbench_session() -> CardWorkbenchSession:
	return _expedition_player_data.get_workbench_session() if _expedition_player_data != null else null


# 保留容器访问入口，来源改为远征独立武器。
func get_player_combat_container() -> CardContainer:
	var weapon := get_expedition_weapon()
	return weapon.combat_deck if weapon != null else null


# 每场战斗与查看都从远征数据取得最新顺序副本。
func get_player_deck() -> Array[CardInstance]:
	if _expedition_player_data == null:
		push_error("[ExpeditionManager] 读取牌组失败：尚未初始化远征玩家数据。")
		return []
	return _expedition_player_data.get_combat_deck()


# 备用牌组同样按需读取，不缓存数组作为权威状态。
func get_player_reserve_deck() -> Array[CardInstance]:
	if _expedition_player_data == null:
		push_error("[ExpeditionManager] 读取备用牌组失败：尚未初始化远征玩家数据。")
		return []
	return _expedition_player_data.get_reserve_deck()


# 沿用原场景已配置的玩家属性，本次不持久化或新增数值。
func _create_player_data() -> EntityData:
	if not player_attributes_configured or player_entity_id.strip_edges().is_empty() or player_entity_name.strip_edges().is_empty():
		push_error("[ExpeditionManager] 玩家战斗属性未配置。")
		return null
	if _expedition_player_data == null or _expedition_player_data.get_current_hp() <= 0.0:
		push_error("[ExpeditionManager] 缺少可开战的远征生命值。")
		return null
	if player_custom_properties.has("hp") or player_custom_properties.has("max_hp"):
		push_error("[ExpeditionManager] 自定义战斗属性不能覆盖远征生命值。")
		return null
	var data := EntityData.new(player_entity_id, player_entity_name)
	data.max_hp = _expedition_player_data.get_max_hp()
	data.current_hp = _expedition_player_data.get_current_hp()
	data.shield = player_shield
	data.max_stamina = player_max_stamina
	data.current_stamina = player_current_stamina
	data.stamina_regen_rate = player_stamina_regen_rate
	data.max_mana = player_max_mana
	data.current_mana = player_current_mana
	data.mana_regen_rate = player_mana_regen_rate
	data.custom_properties = player_custom_properties.duplicate(true)
	return data


# 校验依赖并接收 World 的遭遇请求。
func _ready() -> void:
	if is_instance_valid(card_workbench):
		card_workbench.close_requested.connect(close_workbench)
	else:
		push_error("[ExpeditionManager] 工作台不可用：缺少 CardWorkbench 场景引用。")
	assert(world_manager != null, "ExpeditionManager: 缺少必需的 world_manager 引用。")
	assert(battle_manager != null, "ExpeditionManager: 缺少必需的 battle_manager 引用。")
	assert(result_ui != null, "ExpeditionManager: 缺少必需的 result_ui 引用。")
	if not is_instance_valid(expedition_map):
		push_error("[ExpeditionManager] 地图不可用：缺少 ExpeditionMap 引用。")
	world_manager.expedition_map_updated.connect(_on_expedition_map_updated)
	world_manager.initial_room_assembled.connect(_on_initial_room_assembled)
	_on_expedition_map_updated(world_manager.get_expedition_map_snapshot())
	if is_instance_valid(player_menu):
		player_menu.close_requested.connect(_close_player_menu)
	else:
		push_error("[ExpeditionManager] 玩家菜单不可用：缺少 PlayerMenu 引用。")
	if is_instance_valid(conversion_storage_panel):
		conversion_storage_panel.close_requested.connect(_close_storage_panel)
		conversion_storage_panel.deposit_instance_requested.connect(_on_deposit_instance_requested)
		conversion_storage_panel.deposit_all_requested.connect(_on_deposit_all_requested)
	else:
		push_error("[ExpeditionManager] 转化储物箱不可用：缺少 ConversionStoragePanel 引用。")
	if not world_manager.encounter_requested.is_connected(_on_world_encounter_requested):
		world_manager.encounter_requested.connect(_on_world_encounter_requested)
	if not world_manager.world_state_changed.is_connected(_on_world_state_changed):
		world_manager.world_state_changed.connect(_on_world_state_changed)
	world_manager.extraction_requested.connect(request_extraction)
	world_manager.workbench_requested.connect(_on_workbench_requested)
	world_manager.loot_pickup_requested.connect(_on_loot_pickup_requested)
	world_manager.conversion_storage_requested.connect(_on_conversion_storage_requested)
	if not battle_manager.battle_ended.is_connected(_on_battle_ended):
		battle_manager.battle_ended.connect(_on_battle_ended)
	battle_manager.enemy_attack_started.connect(_on_enemy_attack_started)
	battle_manager.health_damage_applied.connect(_on_health_damage_applied)
	battle_manager.action_presentation_cancelled.connect(_on_action_presentation_cancelled)
	battle_manager.battle_started.connect(_on_battle_started)
	result_ui.victory_confirmed.connect(_on_victory_confirmed)
	result_ui.restart_requested.connect(_on_restart_requested)
	result_ui.extraction_return_retry_pressed.connect(_on_extraction_return_retry_pressed)
	battle_manager.set_presentation_ready(false)
	# 兼容地图在玩家数据之后入树的顺序；尚无初始房时只会安全跳过。
	_try_place_test_loot_layout()


# 接收有效遭遇事实，并在启动成功后接受原请求。
func _on_world_encounter_requested(room_data: RoomData, enemy_id: int) -> void:
	var interrupted_viewer := _player_menu_open or _map_open or _workbench_open or _storage_panel_open
	close_workbench(false)
	_close_expedition_map(false)
	_close_player_menu(false)
	_close_storage_panel(false)
	if _terminal_state != TerminalState.ACTIVE:
		_reject_encounter(room_data, "远征正在撤离或已进入死亡终局。")
		return
	if _result_pending:
		_reject_encounter(room_data, "战斗结果尚未确认。")
		return
	if _is_starting_battle:
		push_warning("ExpeditionManager: 已有 Battle 启动正在处理，拒绝重入调用。")
		return
	if battle_manager.is_battle_active:
		_reject_encounter(room_data, "Battle 已处于激活状态。")
		return
	if not _is_encounter_context_valid(room_data, enemy_id):
		_reject_encounter(room_data, "遭遇上下文已失效。", interrupted_viewer)
		return
	if not _deck_initialized:
		_reject_encounter(room_data, "尚未初始化远征玩家数据；请通过 GameManager.start_expedition() 启动。", interrupted_viewer)
		return

	_is_starting_battle = true
	var player_data := _create_player_data()
	var player_deck := get_player_deck()
	if not _are_battle_inputs_valid(player_data, player_deck):
		_reject_encounter(room_data, "未生成有效的玩家属性或远征牌组输入。", interrupted_viewer)
		return
	if not _is_encounter_context_valid(room_data, enemy_id):
		_reject_encounter(room_data, "构造 Battle 输入后遭遇上下文已失效。", interrupted_viewer)
		return

	# 与 EntityManager 使用同一敌人索引，启动前截取数值而非保留房间引用。
	var enemy_data := AllEnemyData.get_enemy(enemy_id)
	var reward := enemy_data.soul_reward if enemy_data != null else -1
	_clear_encounter_state()
	if not battle_manager.start_battle(player_deck, player_data, enemy_id):
		_reject_encounter(room_data, "BattleManager 拒绝或未完成启动。", interrupted_viewer)
		return

	_is_starting_battle = false
	if not world_manager.resolve_encounter_request(room_data, true):
		_clear_encounter_state()
		push_error("ExpeditionManager: Battle 已启动，但原 encounter request 接受失败。")
		return
	_encounter_accepted = true
	if reward < 0:
		push_error("[ExpeditionManager] 遭遇奖励无效：敌人模板缺失或 soul_reward 为负数；本场不发放 Soul。")
	else:
		_encounter_soul_reward = reward
		_encounter_reward_active = true
	print(
		"[ExpeditionManager] Battle 启动交接完成：房间 %s，敌人 ID %d。"
		% [room_data.room_position, enemy_id]
	)


# 校验请求仍指向 World 当前持有的原房间与敌人。
func _is_encounter_context_valid(room_data: RoomData, enemy_id: int) -> bool:
	if room_data == null or not room_data.has_enemies:
		return false
	if not world_manager.is_encounter_pending(room_data):
		return false
	if room_data.enemy_id != enemy_id:
		return false
	if world_manager.current_state != WorldManager.WorldState.EXPLORE:
		return false
	var current_room: RoomData = world_manager.mapdata.get("rooms", {}).get(
		world_manager.current_room_coords
	)
	if current_room != room_data:
		return false
	return world_manager.has_valid_encounter_approach(room_data, enemy_id)


# 玩家属性是必需输入；缺失卡牌模板由 Battle 转换时跳过。
func _are_battle_inputs_valid(
	player_data: EntityData,
	player_deck: Array[CardInstance]
) -> bool:
	if player_data == null:
		return false
	return true


# 将世界阶段转换为 Battle 的表现门闩，不干预 Battle 内部输入锁。
func _on_world_state_changed(_previous_state: int, current_state: int) -> void:
	if current_state == WorldManager.WorldState.INIT:
		_clear_encounter_state()
	if current_state != WorldManager.WorldState.EXPLORE:
		close_workbench(false)
		_close_expedition_map(false)
		_close_player_menu(false)
		_close_storage_panel(false)
	var presentation_ready := current_state == WorldManager.WorldState.BATTLE
	if not battle_manager.set_presentation_ready(presentation_ready):
		push_error("ExpeditionManager: World 已进入 BATTLE，但 Battle 尚未激活。")


# 只消费已接受的遭遇结果，提交 HP 后才结算奖励与恢复探索。
func _on_battle_ended(event: BattleEndedEvent) -> void:
	if not _encounter_accepted or event == null or battle_manager.is_battle_active:
		return
	var expected_result := BattleManager.BattleResult.VICTORY if event.is_player_victory else BattleManager.BattleResult.DEFEAT
	if battle_manager.battle_result != expected_result:
		return
	_encounter_accepted = false
	world_manager.update_interaction_targets(false)
	close_workbench(false)
	_close_expedition_map(false)
	_close_player_menu(false)
	_close_storage_panel(false)
	var health_is_valid := event.player_current_hp > 0.0 if event.is_player_victory else event.player_current_hp == 0.0
	if not health_is_valid or _expedition_player_data == null or not _expedition_player_data.commit_battle_health(event.player_current_hp):
		push_error("[ExpeditionManager] 战后生命值提交失败：战斗结果缺少有效 HP 或远征数据。")
		if event.is_player_victory:
			_clear_encounter_state()
			return
	if not event.is_player_victory:
		_clear_encounter_state()
		_terminal_state = TerminalState.DEAD
	else:
		settle_active_encounter_reward()
	_result_pending = true
	result_ui.show_result(event.is_player_victory)


# 仅在本场权威胜利后结算，先锁定领取状态以防信号重入。
func settle_active_encounter_reward() -> bool:
	if not _encounter_reward_active or _encounter_reward_claimed:
		return false
	if not is_instance_valid(battle_manager) or battle_manager.is_battle_active or battle_manager.battle_result != BattleManager.BattleResult.VICTORY:
		if is_instance_valid(battle_manager) and not battle_manager.is_battle_active and battle_manager.battle_result == BattleManager.BattleResult.NONE:
			_clear_encounter_state()
		return false
	if _expedition_player_data == null or _expedition_player_data.get_wallet() == null or _encounter_soul_reward < 0:
		push_error("[ExpeditionManager] 遭遇奖励结算失败：缺少远征钱包或奖励无效。")
		return false
	_encounter_reward_claimed = true
	if _encounter_soul_reward == 0:
		return true
	if not add_soul(_encounter_soul_reward):
		_encounter_reward_claimed = false
		push_error("[ExpeditionManager] 遭遇奖励入账失败：钱包拒绝收入；奖励未发放。")
		return false
	return true


# 初始化失败、场景清理或新战斗启动时失效旧上下文。
func _clear_encounter_state() -> void:
	_encounter_accepted = false
	_encounter_reward_active = false
	_encounter_soul_reward = 0
	_encounter_reward_claimed = false


# 战斗发出执行事件，World 决定当前房间是否有可用模型。
func _on_enemy_attack_started(source_id: String, execution_id: int, effect_id: int) -> void:
	var completion := _on_presentation_effect_completed.bind(execution_id, effect_id)
	if not world_manager.show_enemy_attack_feedback(source_id, completion):
		_on_presentation_effect_completed(execution_id, effect_id)


# 只将实际生命损失映射为对应阵营的表现请求。
func _on_health_damage_applied(target_id: String, source_id: String, _amount: float, execution_id: int, effect_id: int) -> void:
	var completion := _on_presentation_effect_completed.bind(execution_id, effect_id)
	if target_id == "player":
		if world_manager.show_player_damage_feedback(completion):
			return
	elif source_id == "player":
		if world_manager.show_enemy_hit_feedback(target_id, completion):
			return
	_on_presentation_effect_completed(execution_id, effect_id)


# 仅将当前效果的完成凭据归还给 BattleManager。
func _on_presentation_effect_completed(execution_id: int, effect_id: int) -> void:
	if effect_id > 0:
		battle_manager.notify_visual_completed(execution_id, effect_id)


# 已取消行动的模型与镜头效果不应延续至下一次执行。
func _on_action_presentation_cancelled(_execution_id: int) -> void:
	world_manager.cancel_combat_feedback()


# 复用 BattleSystem 时清除上场结算后仍在播放的占位效果。
func _on_battle_started() -> void:
	world_manager.update_interaction_targets(false)
	close_workbench(false)
	_clear_encounter_state()
	_close_expedition_map(false)
	_close_player_menu(false)
	_close_storage_panel(false)
	world_manager.cancel_combat_feedback()


# 胜利确认后通过 World API 清敌并恢复探索。
func _on_victory_confirmed() -> void:
	if not _result_pending or battle_manager.battle_result != BattleManager.BattleResult.VICTORY:
		return
	if not world_manager.finish_battle():
		push_error("ExpeditionManager: 胜利确认后无法恢复探索。")
		return
	_result_pending = false
	result_ui.hide_result()


# 沿用失败确认入口，将保存与返回基地交给应用级拥有者。
func _on_restart_requested() -> void:
	if not _result_pending or battle_manager.battle_result != BattleManager.BattleResult.DEFEAT:
		return
	death_confirmed.emit()


# 释放失败请求并恢复启动门闩，使 World 可以安全重试。
func _reject_encounter(room_data: RoomData, reason: String, interrupted_viewer: bool = false) -> void:
	_is_starting_battle = false
	push_warning("ExpeditionManager: %s" % reason)
	if not world_manager.is_encounter_pending(room_data):
		return
	if not world_manager.resolve_encounter_request(room_data, false):
		push_error("ExpeditionManager: 无法释放对应的 encounter request。")
		return
	# 遭遇失败后由 World 重新进入有效探索，不能遗留已关闭窗口的控制锁。
	if interrupted_viewer and _terminal_state == TerminalState.ACTIVE and not _result_pending and not battle_manager.is_battle_active and world_manager.current_state == WorldManager.WorldState.EXPLORE:
		world_manager.enter_explore_mode()
