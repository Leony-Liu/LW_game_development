## 协调一次远征内的 World 与 Battle 边界。
## 持有独立 ExpeditionPlayerData，并上报死亡确认。
class_name ExpeditionManager
extends Node

const ExpeditionPlayerData = preload("res://Scripts/RefCounted/ExpeditionPlayerData.gd")
const CardWorkbenchSession = preload("res://Scripts/RefCounted/CardWorkbenchSession.gd")
const BattleEndedEvent = preload("res://ExpeditionSystem/BattleSystem/Scripts/BattleEndedEvent.gd")
const Prompt = preload("res://UI/InteractionPrompt.gd")
const LootPickup = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd")
const LootCargo = preload("res://Scripts/RefCounted/ExpeditionLootCargo.gd")
const ConversionStorage = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/ConversionStorageFacility.gd")
const ExtractionSettlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")
const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const ConsumableCalc = preload("res://PlayerLoadoutSystem/consumable_calculator.gd")
const ExpeditionConsumableContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")
const MapContracts = preload("res://ExpeditionSystem/Scripts/WorldMapContracts.gd")
const CombatUILayoutType = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatUILayout.gd")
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
signal death_return_retry_requested(operation_id: int)
signal soul_balance_changed(current_balance: int)

enum TerminalState { ACTIVE, EXTRACTING, DEAD, EXTRACTED }
var _terminal_state := TerminalState.ACTIVE
var _extraction_operation_id := 0
var _death_return_committed := false
var _death_operation_id := 0
var _next_terminal_operation_id := 0

@export var world_manager: WorldManager
@export var battle_manager: BattleManager
@export var interaction_prompt: Prompt
@export var result_ui: ExpeditionResultUI
@export var player_menu: Control
@export var conversion_storage_panel: Control
@export var expedition_map: Control
@export var card_workbench: Control
@export var enable_test_loot_layout: bool = false
@export var runtime_tuner: CanvasLayer

var _debug_flags: Dictionary[String, bool] = {
	"enemy_invincible": false, "invincible": false, "lethal": false, "stamina": false, "mana": false,
}
var _pending_combat_layout: CombatUILayoutType = null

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
var _consumable_definitions: Dictionary = {}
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
var _accepted_encounter_request: MapContracts.EncounterRequest = null
var _preview_message := ""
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
		world_manager.update_interaction_targets(_can_begin_terminal_operation() and is_instance_valid(interaction_prompt))
	_refresh_interaction_prompt()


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
	var normalized_consumables := ConsumableCalc.new(_consumable_definitions).normalize_carried_containers(
		_expedition_player_data.get_backpack_consumables_snapshot(), _expedition_player_data.get_quick_slots_snapshot()
	)
	if normalized_consumables.is_empty():
		return ExtractionSettlement.new(operation_id, "撤离未完成：随身消耗品数据未通过校验。")
	var final_backpack: Dictionary[StringName, int] = normalized_consumables["unequipped"]
	var final_slots: Array[StringName] = normalized_consumables["slots"]
	return ExtractionSettlement.new(operation_id, "", candidates, final_backpack, final_slots)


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


# 重试意图携带已提交操作身份，由应用层只切场不重复结算。
func _on_extraction_return_retry_pressed() -> void:
	if is_extraction_return_pending(_extraction_operation_id):
		extraction_return_retry_requested.emit(_extraction_operation_id)
	elif _death_return_committed and _death_operation_id > 0:
		death_return_retry_requested.emit(_death_operation_id)


# 探索消耗品总门闩：仅允许有效 EXPLORE（Tab 背包模态或无冲突空闲探索）且无战斗/结算/切场。
func _can_operate_exploration_consumables() -> bool:
	if (
		not is_inside_tree() or owner == null or get_tree().current_scene != owner
		or not _deck_initialized or _expedition_player_data == null
		or _terminal_state != TerminalState.ACTIVE
		or _is_starting_battle or _result_pending or _encounter_accepted
		or not is_instance_valid(battle_manager) or battle_manager.is_battle_active or battle_manager.is_starting_battle()
		or not is_instance_valid(world_manager) or world_manager.current_state != WorldManager.WorldState.EXPLORE
		or GameManager.is_scene_transition_pending()
	):
		return false
	if _player_menu_open:
		return world_manager.is_exploration_modal_valid()
	return not _workbench_open and not _storage_panel_open and not _map_open and world_manager.can_interact_in_exploration()


# 组装独立探索消耗品展示快照（含当前 HP、上限与实时可操作标记）。
func get_expedition_consumable_snapshot() -> ExpeditionConsumableContracts.ExpeditionConsumableSnapshot:
	if _expedition_player_data == null:
		return ExpeditionConsumableContracts.ExpeditionConsumableSnapshot.new(null, 0.0, 0.0, false)
	return ExpeditionConsumableContracts.ExpeditionConsumableSnapshot.new(
		_expedition_player_data.build_consumable_snapshot(),
		_expedition_player_data.get_current_hp(), _expedition_player_data.get_max_hp(),
		_can_operate_exploration_consumables()
	)


# 探索阶段使用血针：状态门闩通过后委托 ExpeditionPlayerData 原子结算库存与 HP。
func use_exploration_consumable(request: ExpeditionConsumableContracts.ExpeditionConsumableUseRequest) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	if not _can_operate_exploration_consumables():
		return _consumable_rejected("当前处于战斗、准备、结算或切场阶段，无法操作探索消耗品。")
	var label := _use_target_label(request)
	var hp_before := _expedition_player_data.get_current_hp()
	var reason := _expedition_player_data.use_exploration_consumable(request)
	if reason != "":
		return _consumable_rejected(reason)
	var hp_after := _expedition_player_data.get_current_hp()
	var healed := maxf(0.0, hp_after - hp_before)
	var message := "使用%s，恢复 %s HP（当前 %s/%s）。" % [
		label, _fmt_hp(healed), _fmt_hp(hp_after), _fmt_hp(_expedition_player_data.get_max_hp())
	]
	return ExpeditionConsumableContracts.ExpeditionConsumableResult.new(
		true, "", message, healed, get_expedition_consumable_snapshot()
	)


# 探索阶段装备或替换快捷槽。
func equip_exploration_consumable(request: ConsumableContracts.ConsumableEquipRequest) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	if not _can_operate_exploration_consumables():
		return _consumable_rejected("当前状态不允许调整快捷槽。")
	if _expedition_player_data == null:
		return _consumable_rejected("远征消耗品数据不可用。")
	var reason := _expedition_player_data.equip_exploration_consumable(request)
	if reason != "":
		return _consumable_rejected(reason)
	return ExpeditionConsumableContracts.ExpeditionConsumableResult.new(
		true, "", "快捷槽装备已更新。", 0.0, get_expedition_consumable_snapshot()
	)


# 探索阶段卸下快捷槽到未装备池。
func unequip_exploration_consumable(request: ConsumableContracts.ConsumableUnequipRequest) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	if not _can_operate_exploration_consumables():
		return _consumable_rejected("当前状态不允许调整快捷槽。")
	if _expedition_player_data == null:
		return _consumable_rejected("远征消耗品数据不可用。")
	var reason := _expedition_player_data.unequip_exploration_consumable(request)
	if reason != "":
		return _consumable_rejected(reason)
	return ExpeditionConsumableContracts.ExpeditionConsumableResult.new(
		true, "", "已卸下消耗品。", 0.0, get_expedition_consumable_snapshot()
	)


# 探索阶段交换两个快捷槽。
func swap_exploration_consumables(request: ConsumableContracts.ConsumableSwapRequest) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	if not _can_operate_exploration_consumables():
		return _consumable_rejected("当前状态不允许调整快捷槽。")
	if _expedition_player_data == null:
		return _consumable_rejected("远征消耗品数据不可用。")
	var reason := _expedition_player_data.swap_exploration_consumables(request)
	if reason != "":
		return _consumable_rejected(reason)
	return ExpeditionConsumableContracts.ExpeditionConsumableResult.new(
		true, "", "已交换快捷槽。", 0.0, get_expedition_consumable_snapshot()
	)


func _consumable_rejected(reason: String) -> ExpeditionConsumableContracts.ExpeditionConsumableResult:
	return ExpeditionConsumableContracts.ExpeditionConsumableResult.new(false, reason, "", 0.0, get_expedition_consumable_snapshot())


func _fmt_hp(value: float) -> String:
	return String.num(value, 1).trim_suffix(".0")


func _use_target_label(request: ExpeditionConsumableContracts.ExpeditionConsumableUseRequest) -> String:
	if _expedition_player_data == null or request == null:
		return "血针"
	var snap := _expedition_player_data.build_consumable_snapshot()
	if snap == null:
		return "血针"
	if request.from_quick_slot:
		if request.slot_index is int and int(request.slot_index) >= 0 and int(request.slot_index) < 4:
			var slot_view := snap.get_slot_view(int(request.slot_index))
			if slot_view != null:
				return slot_view.display_name
	elif request.content_id is String or request.content_id is StringName:
		var id := StringName(request.content_id)
		for item in snap.backpack_unequipped_items:
			if item.content_id == id:
				return item.display_name
	return "血针"


# 仅处理当前已打开的 Tab 菜单意图，结果回推菜单刷新快照与反馈。
func _on_menu_consumable_use_requested(request: ExpeditionConsumableContracts.ExpeditionConsumableUseRequest) -> void:
	if _player_menu_open:
		_push_consumable_menu_result(use_exploration_consumable(request), "use")


func _on_menu_consumable_equip_requested(request: ConsumableContracts.ConsumableEquipRequest) -> void:
	if _player_menu_open:
		_push_consumable_menu_result(equip_exploration_consumable(request), "equip")


func _on_menu_consumable_unequip_requested(request: ConsumableContracts.ConsumableUnequipRequest) -> void:
	if _player_menu_open:
		_push_consumable_menu_result(unequip_exploration_consumable(request), "unequip")


func _on_menu_consumable_swap_requested(request: ConsumableContracts.ConsumableSwapRequest) -> void:
	if _player_menu_open:
		_push_consumable_menu_result(swap_exploration_consumables(request), "swap")


func _push_consumable_menu_result(result: ExpeditionConsumableContracts.ExpeditionConsumableResult, action_kind: String) -> void:
	if is_instance_valid(player_menu) and player_menu.has_method("display_expedition_consumable_result"):
		player_menu.display_expedition_consumable_result(result, action_kind)


# 死亡终局在失败确认按钮点击前保持未提交；外部查询额外要求应用未在切场。
func can_commit_death_return() -> bool:
	return _is_death_return_commit_ready() and not GameManager.is_scene_transition_pending()


# 内部损失就绪判定：不含应用切场锁，供 GameManager 加锁后完成终局确认。
func _is_death_return_commit_ready() -> bool:
	return (
		is_inside_tree() and owner != null and get_tree().current_scene == owner
		and _deck_initialized and _expedition_player_data != null
		and _terminal_state == TerminalState.DEAD and _result_pending and not _death_return_committed
		and is_instance_valid(battle_manager) and battle_manager.battle_result == BattleManager.BattleResult.DEFEAT
	)


func get_death_return_operation_id() -> int:
	if not can_commit_death_return():
		return -1
	if _death_operation_id <= 0:
		_next_terminal_operation_id += 1
		_death_operation_id = _next_terminal_operation_id
	return _death_operation_id


# 损失已落盘后锁定终局，禁止再次提交或恢复探索。
func confirm_death_return_committed(operation_id: int) -> bool:
	if not _is_death_return_commit_ready() or operation_id <= 0 or operation_id != _death_operation_id:
		return false
	_death_return_committed = true
	_result_pending = false
	close_workbench(false)
	_close_expedition_map(false)
	_close_player_menu(false)
	_close_storage_panel(false)
	if is_instance_valid(result_ui):
		result_ui.hide_result()
	if is_instance_valid(world_manager):
		world_manager.update_interaction_targets(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


func is_death_return_pending(operation_id: int) -> bool:
	return _death_return_committed and operation_id > 0 and operation_id == _death_operation_id


func show_death_return_failure(reason: String) -> void:
	if not can_commit_death_return():
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if is_instance_valid(result_ui):
		result_ui.show_death_return_status(reason)


func show_death_return_retry(operation_id: int) -> void:
	if not is_death_return_pending(operation_id):
		return
	if is_instance_valid(world_manager):
		world_manager.update_interaction_targets(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if is_instance_valid(result_ui):
		result_ui.show_return_retry("死亡消耗品结算已保存", "随身消耗品损失已记录。暂时无法切换场景，请重试返回基地。")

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
func _on_expedition_map_updated(snapshot: MapContracts.ExpeditionMapSnapshot) -> void:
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
			interaction_prompt.hide_prompt()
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
	player_menu.open_expedition_menu(
		get_player_deck(), _cargo_display(cargo.get_carried_snapshot(), true), get_expedition_consumable_snapshot()
	)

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

# 仅由已选中的 F 目标打开，协调器提供两边的库存快照。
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


# 在 World 完成仲裁后显示唯一目标，模态和战斗期间撤下提示。
func _refresh_interaction_prompt() -> void:
	if not is_instance_valid(interaction_prompt):
		return
	var target := world_manager.get_active_interaction_target() if is_instance_valid(world_manager) else null
	if target is LootPickup:
		_refresh_loot_preview(target)
		return
	_preview_pickup = null
	if target == null:
		interaction_prompt.hide_prompt()
	elif target is Door:
		interaction_prompt.show_action("开门")
	elif target is ConversionStorage:
		interaction_prompt.show_action("打开转化储物箱")
	elif target == world_manager.get_current_extraction_facility():
		var status: String = target.get_status()
		interaction_prompt.show_action("撤离" if status.is_empty() else "撤离  ·  " + status)
	else:
		interaction_prompt.show_action("使用卡牌工作台")


# 目标、背包或失败原因改变时重建预览，避免重复创建显示快照。
func _refresh_loot_preview(pickup: LootPickup) -> void:
	var message := pickup.get_status()
	if pickup == _preview_pickup and _preview_cargo_version == _cargo_version and message == _preview_message:
		return
	var cargo := _expedition_player_data.get_loot_cargo() if _expedition_player_data != null else null
	if cargo == null:
		interaction_prompt.show_action("拾取  ·  随身容器不可用")
		return
	var snapshot := cargo.get_carried_snapshot()
	var loot_view := pickup.get_loot_view()
	if loot_view == null:
		loot_view = _make_loot_view(pickup.item_id, pickup.quantity)
	if loot_view == null:
		interaction_prompt.show_action("拾取  ·  物品信息不可用")
		return
	var preview := Contracts.ExpeditionLootPickupPreview.new(
		loot_view, int(snapshot.get("weight_grams", 0)), int(snapshot.get("limit_grams", 0))
	)
	interaction_prompt.show_loot(preview, message)
	_preview_message = message
	_preview_pickup = pickup
	_preview_cargo_version = _cargo_version


# 离开场景时只清理会话，不重新启用即将退出的玩家。
func _exit_tree() -> void:
	if is_instance_valid(interaction_prompt):
		interaction_prompt.hide_prompt()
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


# 校验正式定义后创建武器、空容器、消耗品副本和独立上限；只发布完整的本次远征数据。
func initialize_player_data(
	source: WeaponInstance, carried_limit_grams: int, storage_limit_grams: int,
	loot_definitions: Dictionary, material_definitions: Dictionary, initial_soul: int = 0,
	consumable_definitions: Dictionary = {}, initial_backpack_consumables: Variant = null,
	initial_quick_slots: Variant = null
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
	var normalized_consumables := _normalize_consumable_definitions(consumable_definitions)
	if normalized_consumables.is_empty() and not consumable_definitions.is_empty():
		push_error("[ExpeditionManager] 玩家数据初始化失败：正式消耗品定义无效。")
		return false
	var data := ExpeditionPlayerData.new()
	if not data.initialize_from_weapon(
		source, initial_soul, Callable(AllCardData, "get_card_pool"),
		player_max_hp, player_current_hp, normalized_loot, carried_limit_grams, storage_limit_grams,
		normalized_consumables, initial_backpack_consumables, initial_quick_slots
	):
		push_error("[ExpeditionManager] 玩家数据初始化失败。")
		return false
	# 新数据完整创建后才清理旧会话并发布，失败不改变现有状态。
	clear_player_data()
	_loot_definitions = normalized_loot
	_material_definitions = normalized_materials
	_consumable_definitions = normalized_consumables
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


# 规范化只读消耗品定义引用，拒绝类型不符、ID 不一致或无恢复量的记录。
func _normalize_consumable_definitions(raw_definitions: Dictionary) -> Dictionary:
	var checked := {}
	for raw_id in raw_definitions:
		if not (raw_id is String or raw_id is StringName):
			return {}
		var content_id := StringName(raw_id)
		var definition := raw_definitions[raw_id] as ConsumableDefinition
		if (
			content_id == &"" or checked.has(content_id) or definition == null
			or definition.get_content_id() != content_id or definition.get_heal_amount() <= 0
		):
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
	var initial_room: RoomData = world_manager.get_initial_room()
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
	if OS.is_debug_build():
		_pending_combat_layout = null
		if is_instance_valid(world_manager):
			world_manager.reset_debug_encounter_radii()
		for key in _debug_flags:
			_debug_flags[key] = false
		if is_instance_valid(battle_manager):
			battle_manager.set_debug_modifiers(_debug_flags)
	if is_instance_valid(world_manager):
		world_manager.update_interaction_targets(false)
	close_workbench(false)
	_close_storage_panel(false)
	_clear_encounter_state()
	_deck_initialized = false
	_death_return_committed = false
	_death_operation_id = 0
	_loot_definitions.clear()
	_material_definitions.clear()
	_consumable_definitions.clear()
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


# 只接收当前远征浮窗的意图，终局和切场期间拒绝修改。
func _can_debug_player() -> bool:
	return (
		OS.is_debug_build() and is_inside_tree() and is_instance_valid(runtime_tuner)
		and runtime_tuner.visible and owner != null and get_tree().current_scene == owner
		and _deck_initialized and _expedition_player_data != null and is_instance_valid(battle_manager)
		and _terminal_state == TerminalState.ACTIVE and not _result_pending
		and not GameManager.is_scene_transition_pending()
	)


# 战斗有独立生命值，数值编辑仅开放给空闲探索。
func _can_debug_values() -> bool:
	return _can_debug_player() and not _player_menu_open and _can_operate_exploration_consumables()


# 传递只读展示副本，战斗期间不展示上一次探索生命。
func _refresh_debug_panel(message: String = "") -> void:
	if not OS.is_debug_build() or not is_instance_valid(runtime_tuner):
		return
	var editable := _can_debug_values()
	runtime_tuner.refresh_player_debug({
		"enabled": _can_debug_player(), "editable": editable, "flags": _debug_flags.duplicate(),
		"delay": battle_manager.action_transition_delay if is_instance_valid(battle_manager) else 0.5,
		"hp": _expedition_player_data.get_current_hp() if editable else 0.0,
		"max_hp": _expedition_player_data.get_max_hp() if editable else 0.0,
		"soul": get_soul_balance(), "message": message,
		"encounter": world_manager.get_debug_encounter_snapshot() if is_instance_valid(world_manager) else {},
	})


# 复核输入后逐项提交，余额用整数差额更新以保留原钱包通知。
func _on_debug_value_requested(id: String, raw: String) -> void:
	if id == "action_delay":
		var accepted := _can_debug_player() and raw.is_valid_float() and battle_manager.set_debug_action_delay(raw.to_float())
		_refresh_debug_panel("" if accepted else "动作间隔未应用")
		return
	if not _can_debug_values():
		_refresh_debug_panel("仅空闲探索时可修改数值")
		return
	var value := raw.strip_edges()
	var ok := false
	match id:
		"warning", "trigger", "reset_encounter":
			if id == "reset_encounter":
				world_manager.reset_debug_encounter_radii()
				_refresh_debug_panel("已恢复当前地图默认距离")
				return
			if value.is_valid_float():
				var warning := value.to_float() if id == "warning" else world_manager.get_encounter_warning_radius()
				var trigger := value.to_float() if id == "trigger" else world_manager.get_encounter_trigger_radius()
				ok = world_manager.set_debug_encounter_radii(warning, trigger)
			_refresh_debug_panel("" if ok else "预警距离须大于或等于触发距离")
			return
		"heal":
			ok = _expedition_player_data.debug_set_current_hp(_expedition_player_data.get_max_hp())
		"hp":
			if value.is_valid_float():
				ok = _expedition_player_data.debug_set_current_hp(value.to_float())
		"soul", "add":
			if value.is_valid_int() and str(value.to_int()) == value and value.to_int() >= 0:
				var amount := value.to_int()
				if id == "add":
					ok = amount in [100, 1000, 10000] and add_soul(amount)
				else:
					var delta := amount - get_soul_balance()
					ok = delta == 0 or (add_soul(delta) if delta > 0 else try_spend_soul(-delta))
	_refresh_debug_panel("已应用到本次远征" if ok else "输入无效或超出范围，已恢复当前值")


# 先下发副本，战斗模块不可用时保持原有开关。
func _on_debug_toggle_requested(id: String, enabled: bool) -> void:
	if not _can_debug_player():
		_refresh_debug_panel("当前阶段不可修改")
		return
	var next := _debug_flags.duplicate()
	if id == "clear" and not enabled:
		for key in next:
			next[key] = false
	elif next.has(id):
		next[id] = enabled
		if enabled and id in ["lethal", "enemy_invincible"]:
			next["lethal" if id == "enemy_invincible" else "enemy_invincible"] = false
	else:
		_refresh_debug_panel("未知战斗开关")
		return
	if not battle_manager.set_debug_modifiers(next):
		_refresh_debug_panel("战斗模块未就绪，请稍后重试")
		return
	_debug_flags = next
	_refresh_debug_panel()


# 布局调整独立于玩家数值修改：战斗与空闲探索均允许，但终局或切场期间拒绝。
func _can_debug_combat_layout() -> bool:
	return (
		OS.is_debug_build() and is_inside_tree() and is_instance_valid(runtime_tuner)
		and runtime_tuner.visible and owner != null and get_tree().current_scene == owner
		and is_instance_valid(battle_manager)
		and _terminal_state == TerminalState.ACTIVE
		and not GameManager.is_scene_transition_pending()
	)


# 查询 HUD/手牌原始基准与实际手牌指标并传给修改器；未就绪与不可用分别反馈。
func _refresh_combat_layout() -> void:
	if not OS.is_debug_build() or not is_instance_valid(runtime_tuner):
		return
	if not is_instance_valid(battle_manager):
		runtime_tuner.display_combat_layout_result(false, null, "布局不可用：缺少战斗协调器")
		return
	var defaults := battle_manager.get_debug_layout_defaults()
	if defaults == null:
		var reason := "待战斗界面初始化" if not battle_manager.is_node_ready() else "布局不可用"
		runtime_tuner.display_combat_layout_result(false, null, reason)
		return
	runtime_tuner.initialize_combat_layout(defaults)
	if _pending_combat_layout != null:
		_try_apply_pending_combat_layout()
	runtime_tuner.display_hand_layout_metrics(battle_manager.get_debug_hand_layout_metrics())


func _on_combat_layout_change_requested(layout: CombatUILayoutType) -> void:
	if not OS.is_debug_build() or not is_instance_valid(runtime_tuner):
		return
	if layout == null or not layout.is_valid():
		runtime_tuner.display_combat_layout_result(false, null, "布局参数无效，已恢复上次确认值")
		return
	if not _can_debug_combat_layout():
		runtime_tuner.display_combat_layout_result(false, null, "当前阶段不可调整战斗 UI 布局，已恢复当前设置")
		return
	if not battle_manager.can_apply_debug_layout(layout):
		if not battle_manager.is_debug_layout_ready():
			_pending_combat_layout = layout.duplicate_layout()
			runtime_tuner.display_combat_layout_result(false, layout, "待战斗界面初始化")
		else:
			_pending_combat_layout = null
			runtime_tuner.display_combat_layout_result(false, null, "布局不可用：组件拒绝调整，已恢复上次布局")
		return
	if battle_manager.apply_debug_layout(layout):
		_pending_combat_layout = null
		runtime_tuner.display_combat_layout_result(true, layout, "已应用   ·   实时预览")
		runtime_tuner.display_hand_layout_metrics(battle_manager.get_debug_hand_layout_metrics())
	else:
		runtime_tuner.display_combat_layout_result(false, null, "布局不可用：应用失败，已回滚上次布局")


func _on_hand_layout_metrics_changed(metrics: Dictionary) -> void:
	if not OS.is_debug_build() or not is_instance_valid(runtime_tuner):
		return
	runtime_tuner.display_hand_layout_metrics(metrics)


func _try_apply_pending_combat_layout() -> void:
	if _pending_combat_layout == null or not is_instance_valid(battle_manager):
		return
	if not battle_manager.apply_debug_layout(_pending_combat_layout):
		runtime_tuner.display_combat_layout_result(false, _pending_combat_layout, "待战斗界面初始化")
		return
	var applied := _pending_combat_layout
	_pending_combat_layout = null
	runtime_tuner.display_combat_layout_result(true, applied, "已应用   ·   待初始化布局已生效")
	runtime_tuner.display_hand_layout_metrics(battle_manager.get_debug_hand_layout_metrics())


# 每场战斗启动后重放本次远征已确认布局，保证跨战斗一致且不改变默认状态。
func _reapply_combat_layout_for_battle() -> void:
	if not OS.is_debug_build() or not is_instance_valid(runtime_tuner) or not is_instance_valid(battle_manager):
		return
	if _pending_combat_layout != null:
		_try_apply_pending_combat_layout()
		return
	if not runtime_tuner.has_method("get_confirmed_combat_layout"):
		return
	var confirmed: CombatUILayoutType = runtime_tuner.get_confirmed_combat_layout()
	if confirmed != null and battle_manager.apply_debug_layout(confirmed):
		runtime_tuner.display_hand_layout_metrics(battle_manager.get_debug_hand_layout_metrics())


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
	if OS.is_debug_build() and is_instance_valid(runtime_tuner):
		runtime_tuner.debug_refresh_requested.connect(_refresh_debug_panel)
		runtime_tuner.debug_value_requested.connect(_on_debug_value_requested)
		runtime_tuner.debug_toggle_requested.connect(_on_debug_toggle_requested)
		if not runtime_tuner.combat_layout_refresh_requested.is_connected(_refresh_combat_layout):
			runtime_tuner.combat_layout_refresh_requested.connect(_refresh_combat_layout)
		if not runtime_tuner.combat_layout_change_requested.is_connected(_on_combat_layout_change_requested):
			runtime_tuner.combat_layout_change_requested.connect(_on_combat_layout_change_requested)
		if is_instance_valid(battle_manager) and not battle_manager.hand_layout_metrics_changed.is_connected(_on_hand_layout_metrics_changed):
			battle_manager.hand_layout_metrics_changed.connect(_on_hand_layout_metrics_changed)
	if not is_instance_valid(interaction_prompt):
		push_error("[ExpeditionManager] 缺少交互提示，停用探索交互。")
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
		player_menu.consumable_equip_requested.connect(_on_menu_consumable_equip_requested)
		player_menu.consumable_unequip_requested.connect(_on_menu_consumable_unequip_requested)
		player_menu.consumable_swap_requested.connect(_on_menu_consumable_swap_requested)
		player_menu.consumable_use_requested.connect(_on_menu_consumable_use_requested)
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
	if not world_manager.encounter_preparation_failed.is_connected(_on_encounter_preparation_failed):
		world_manager.encounter_preparation_failed.connect(_on_encounter_preparation_failed)
	if not world_manager.world_state_changed.is_connected(_on_world_state_changed):
		world_manager.world_state_changed.connect(_on_world_state_changed)
	world_manager.extraction_requested.connect(request_extraction)
	world_manager.workbench_requested.connect(_on_workbench_requested)
	world_manager.loot_pickup_requested.connect(_on_loot_pickup_requested)
	world_manager.conversion_storage_requested.connect(_on_conversion_storage_requested)
	if not battle_manager.battle_ended.is_connected(_on_battle_ended):
		battle_manager.battle_ended.connect(_on_battle_ended)
	battle_manager.player_card_committed.connect(world_manager.interrupt_attack_recovery)
	battle_manager.player_attack_started.connect(_on_player_attack_started)
	battle_manager.enemy_hit_blocked.connect(_on_enemy_hit_blocked)
	battle_manager.enemy_attack_started.connect(_on_enemy_attack_started)
	battle_manager.health_damage_applied.connect(_on_health_damage_applied)
	battle_manager.action_presentation_cancelled.connect(_on_action_presentation_cancelled)
	battle_manager.battle_started.connect(_on_battle_started)
	result_ui.victory_confirmed.connect(_on_victory_confirmed)
	result_ui.restart_requested.connect(_on_restart_requested)
	result_ui.extraction_return_retry_pressed.connect(_on_extraction_return_retry_pressed)
	_sync_battle_presentation(world_manager.current_state, false)
	# 兼容地图在玩家数据之后入树的顺序；尚无初始房时只会安全跳过。
	_try_place_test_loot_layout()


# 校验当前是否允许接受新的探索遭遇（终局、结果、战斗、模态与切场门闩全集）。
func _can_accept_encounter_now() -> bool:
	return (
		is_inside_tree() and owner != null and get_tree().current_scene == owner
		and _deck_initialized and _expedition_player_data != null
		and _terminal_state == TerminalState.ACTIVE
		and not _result_pending and not _is_starting_battle and not _encounter_accepted
		and not _map_open and not _player_menu_open and not _workbench_open and not _storage_panel_open
		and not GameManager.is_scene_transition_pending()
		and is_instance_valid(battle_manager)
		and not battle_manager.is_battle_active and not battle_manager.is_starting_battle()
	)


# 接收 World 的具体敌人实例遭遇请求；任何失败路径释放匹配的 pending，不遗留卡死状态。
func _on_world_encounter_requested(request: MapContracts.EncounterRequest) -> void:
	if not is_instance_valid(world_manager) or not world_manager.is_encounter_pending(request):
		return
	if _terminal_state != TerminalState.ACTIVE:
		_reject_encounter(request, "远征正在撤离或已进入死亡终局。")
		return
	if _result_pending:
		_reject_encounter(request, "战斗结果尚未确认。")
		return
	if _is_starting_battle or _encounter_accepted:
		_reject_encounter(request, "已有遭遇请求或战斗正在处理，拒绝重入。")
		return
	if not _can_accept_encounter_now():
		_reject_encounter(request, "当前存在菜单、切场或战斗门闩，不接受遭遇。")
		return
	if not _is_encounter_context_valid(request):
		_reject_encounter(request, "遭遇上下文已失效。")
		return

	_is_starting_battle = true
	var player_data := _create_player_data()
	var player_deck := get_player_deck()
	if not _are_battle_inputs_valid(player_data, player_deck):
		_reject_encounter(request, "未生成有效的玩家属性或远征牌组输入。")
		return
	if not _is_encounter_context_valid(request):
		_reject_encounter(request, "构造 Battle 输入后遭遇上下文已失效。")
		return

	# 模板 ID 来自绑定实例并通过校验，启动前截取奖励快照。
	var enemy_id := request.enemy_id
	var enemy_data := AllEnemyData.get_enemy(enemy_id)
	var reward := enemy_data.soul_reward if enemy_data != null else -1
	_clear_encounter_state()
	if not battle_manager.start_battle(player_deck, player_data, enemy_id):
		_reject_encounter(request, "BattleManager 拒绝或未完成启动。")
		return

	_is_starting_battle = false
	if not world_manager.resolve_encounter_request(request, true):
		# World 内部已发射准备失败通知清理；此处为幂等兜底保护。
		if is_instance_valid(battle_manager) and battle_manager.is_battle_active and not battle_manager.is_presentation_ready():
			battle_manager.abort_pending_battle()
		_clear_encounter_state()
		push_error("[ExpeditionManager] Battle 已启动，但原 encounter request 接受失败。")
		return
	_encounter_accepted = true
	_accepted_encounter_request = request
	# 遭遇被 World 接受后再绑定本场消耗品桥；桥只引用远征 RefCounted 模型。
	if _expedition_player_data != null:
		battle_manager.set_battle_consumable_bridge(
			Callable(_expedition_player_data, "build_consumable_snapshot"),
			Callable(_expedition_player_data, "consume_battle_quick_slot")
		)
	if reward < 0:
		push_error("[ExpeditionManager] 遭遇奖励无效：敌人模板缺失或 soul_reward 为负数；本场不发放 Soul。")
	else:
		_encounter_soul_reward = reward
		_encounter_reward_active = true
	print(
		"[ExpeditionManager] 实例遭遇交接完成：逻辑房 %d，实例 %d，模板 %d。"
		% [request.room_id, request.enemy_instance_id, enemy_id]
	)


# 校验请求仍指向 World 当前持有的唯一 pending 请求与有效同房敌人实例。
func _is_encounter_context_valid(request: MapContracts.EncounterRequest) -> bool:
	return (
		request != null and request.is_valid()
		and is_instance_valid(world_manager)
		and world_manager.is_encounter_pending(request)
		and world_manager.current_state == WorldManager.WorldState.EXPLORE
		and world_manager.is_encounter_request_valid(request)
		and world_manager.has_valid_encounter_approach(request)
	)


# World 在未开放战斗的准备阶段失败时先发出本通知：中止未开放 Battle 并清理消耗品桥与遭遇门闩。
func _on_encounter_preparation_failed(request: MapContracts.EncounterRequest) -> void:
	if request != null and _accepted_encounter_request != null and request.request_id != _accepted_encounter_request.request_id:
		return
	_is_starting_battle = false
	if is_instance_valid(battle_manager) and battle_manager.is_battle_active and not battle_manager.is_presentation_ready():
		battle_manager.abort_pending_battle()
	_clear_encounter_state()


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
	_sync_battle_presentation(current_state, current_state == WorldManager.WorldState.BATTLE)


# 仅在 BattleManager 节点就绪后请求表现同步；未就绪的非战斗状态由其 _ready() 保持默认关闭。
func _sync_battle_presentation(current_state: int, presentation_ready: bool) -> void:
	if not is_instance_valid(battle_manager):
		push_error("[ExpeditionManager] 战斗表现状态同步失败：缺少必需的 BattleManager 引用（世界状态=%d，目标表现开放=%s）。" % [current_state, str(presentation_ready)])
		return
	if not battle_manager.is_node_ready():
		if presentation_ready:
			push_error("[ExpeditionManager] 进入战斗时 BattleManager 尚未完成初始化（世界状态=%d，目标表现开放=%s）。" % [current_state, str(presentation_ready)])
		return
	if battle_manager.set_presentation_ready(presentation_ready):
		return
	if presentation_ready and not battle_manager.is_battle_active:
		push_error("[ExpeditionManager] 进入战斗时 Battle 尚未激活（世界状态=%d，目标表现开放=%s）。" % [current_state, str(presentation_ready)])
		return
	push_error("[ExpeditionManager] 战斗表现状态同步失败（世界状态=%d，目标表现开放=%s）。" % [current_state, str(presentation_ready)])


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
		_death_return_committed = false
		_next_terminal_operation_id += 1
		_death_operation_id = _next_terminal_operation_id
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
	_accepted_encounter_request = null
	_encounter_accepted = false
	_encounter_reward_active = false
	_encounter_soul_reward = 0
	_encounter_reward_claimed = false
	if is_instance_valid(battle_manager):
		battle_manager.clear_battle_consumable_bridge()


# 战斗发出执行事件，World 决定当前房间是否有可用模型。
func _on_enemy_attack_started(source_id: String, execution_id: int, effect_id: int) -> void:
	var completion := _on_presentation_effect_completed.bind(execution_id, effect_id)
	if not world_manager.show_enemy_attack_feedback(source_id, completion):
		_on_presentation_effect_completed(execution_id, effect_id)


# 只在本次推进内还有敌方行动时要求完整收剑。
func _on_player_attack_started(execution_id: int, effect_id: int, wait_recovery: bool) -> void:
	var completion := _on_presentation_effect_completed.bind(execution_id, effect_id)
	if not world_manager.show_player_attack_feedback(execution_id, wait_recovery, completion):
		completion.call()


# 无敌仍有模型受击，不触发扣血或奖励。
func _on_enemy_hit_blocked(target_id: String, execution_id: int, effect_id: int) -> void:
	var completion := _on_presentation_effect_completed.bind(execution_id, effect_id)
	if not world_manager.show_enemy_hit_feedback(target_id, completion):
		completion.call()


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
	_reapply_combat_layout_for_battle()


# 胜利确认后通过 World API 清敌并恢复探索。
func _on_victory_confirmed() -> void:
	if not _result_pending or battle_manager.battle_result != BattleManager.BattleResult.VICTORY:
		return
	if not world_manager.finish_battle():
		push_error("ExpeditionManager: 胜利确认后无法恢复探索。")
		return
	_result_pending = false
	result_ui.hide_result()


# 沿用失败确认入口，将保存与返回基地交给应用级拥有者；已提交后不再重复发出。
func _on_restart_requested() -> void:
	if _death_return_committed or not _result_pending or battle_manager.battle_result != BattleManager.BattleResult.DEFEAT:
		return
	death_confirmed.emit()


# 释放失败请求并恢复启动门闩与桥清理，使 World 可以在出圈重入后安全再试。
func _reject_encounter(request: MapContracts.EncounterRequest, reason: String, interrupted_viewer: bool = false) -> void:
	_is_starting_battle = false
	push_warning("ExpeditionManager: %s" % reason)
	if not is_instance_valid(world_manager):
		return
	if not world_manager.is_encounter_pending(request):
		return
	if not world_manager.resolve_encounter_request(request, false):
		push_error("ExpeditionManager: 无法释放对应的 encounter request。")
		return
	_clear_encounter_state()
	# 仅在确实关闭过模态的防御场景恢复探索，不覆盖仍打开菜单的控制锁。
	if interrupted_viewer and _terminal_state == TerminalState.ACTIVE and not _result_pending and not battle_manager.is_battle_active and world_manager.current_state == WorldManager.WorldState.EXPLORE:
		world_manager.enter_explore_mode()
