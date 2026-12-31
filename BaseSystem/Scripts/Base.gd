## 协调基地设施的邻近交互、唯一模态窗口和仓库分解/牌组编辑/医疗制作意图。
## 玩家控制归 PlayerVisual，持久数据归 PlayerLoadoutSystem Entry，保存切换归 GameManager。
extends Node3D

const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const RackContracts = preload("res://PlayerLoadoutSystem/weapon_rack_contracts.gd")
const WarehousePanelScript = preload("res://BaseSystem/UI/Scripts/WarehousePanel.gd")

enum Modal { NONE, EXPEDITION, DECK_EDITOR, PLAYER_MENU, WAREHOUSE, DISMANTLE, MEDICAL_STATION }

@export var player_visual: PlayerVisualManager
@export var entrance_area: Area3D
@export var editor_area: Area3D
@export var warehouse_area: Area3D
@export var dismantle_area: Area3D
@export var medical_station_area: Area3D
@export var base_ui: CanvasLayer
@export var runtime_tuner: CanvasLayer

var _modal: Modal = Modal.NONE
var _selected_area: Area3D
var _editing_weapon: WeaponInstance
var _rack_snapshot: RackContracts.WeaponRackSnapshot = null
var _rack_selected_uid: String = ""
var _confirmation_revision: int = -1
var _confirmation_weapon_uid: String = ""
var _previous_mode: String = "explore"
var _previous_mouse_mode: int = Input.MOUSE_MODE_CAPTURED
var _entry_requested: bool = false
var _base_initialized: bool = false
var _last_transition_pending: bool = false

# 必需场景引用失败时停用本模块，不在损坏状态下接收交互。
func _ready() -> void:
	_refresh_visual_tuner_access()
	if (
		player_visual == null or entrance_area == null or editor_area == null
		or warehouse_area == null or dismantle_area == null or medical_station_area == null
		or base_ui == null or not base_ui.validate_configuration()
	):
		push_error("[Base] 初始化失败：缺少必需的玩家、设施检测区域或 UI 场景配置。")
		_base_initialized = false
		_refresh_visual_tuner_access()
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		return
	base_ui.expedition_confirmed.connect(_on_expedition_confirmed)
	base_ui.modal_close_requested.connect(_close_modal)
	base_ui.card_transfer_requested.connect(_on_card_transfer_requested)
	base_ui.weapon_selected_requested.connect(_on_weapon_selected)
	base_ui.weapon_equip_requested.connect(_on_weapon_equip_requested)
	base_ui.dismantle_preview_requested.connect(_on_dismantle_preview_requested)
	base_ui.dismantle_requested.connect(_on_dismantle_requested)
	base_ui.consumable_withdraw_requested.connect(_on_consumable_withdraw_requested)
	base_ui.consumable_deposit_requested.connect(_on_consumable_deposit_requested)
	base_ui.consumable_equip_requested.connect(_on_consumable_equip_requested)
	base_ui.consumable_unequip_requested.connect(_on_consumable_unequip_requested)
	base_ui.consumable_swap_requested.connect(_on_consumable_swap_requested)
	base_ui.base_craft_preview_requested.connect(_on_base_craft_preview_requested)
	base_ui.base_craft_requested.connect(_on_base_craft_requested)
	# 直接运行基地场景时也通过同一入口恢复档案。
	if not PlayerLoadoutSystem.open_profile(GameManager.new_game_config as NewGameConfig):
		push_error("[Base] 无法打开玩家档，已保留原数据。")
	base_ui.show_material_balances(PlayerLoadoutSystem.get_warehouse_snapshot())
	_base_initialized = true
	_last_transition_pending = GameManager.is_scene_transition_pending()
	_refresh_visual_tuner_access()
	_refresh_visual_tuner_access.call_deferred()

# 原生 Area3D 提供范围事实；切场锁释放后同步修改器许可并选择最近设施。
func _process(_delta: float) -> void:
	var pending := GameManager.is_scene_transition_pending()
	if pending != _last_transition_pending:
		_last_transition_pending = pending
		_refresh_visual_tuner_access()
	_update_interaction_target()

# 在 GUI 焦点遍历前消费 Tab 与仓库/菜单 Esc；调试面板打开时不响应基地快捷键。
func _input(event: InputEvent) -> void:
	if get_tree().current_scene != self or (event is InputEventKey and event.echo):
		return
	if _is_visual_tuner_open():
		return
	if event.is_action_pressed("toggle_weapon_deck_viewer"):
		get_viewport().set_input_as_handled()
		if _modal == Modal.PLAYER_MENU:
			_close_modal()
		elif _modal == Modal.NONE:
			_open_player_menu()
	elif _modal in [Modal.DECK_EDITOR, Modal.PLAYER_MENU, Modal.WAREHOUSE, Modal.DISMANTLE, Modal.MEDICAL_STATION] and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close_modal()

# Tab 打开共享菜单，从基地当前武器取得只读实战牌组。
func _open_player_menu() -> void:
	if _modal != Modal.NONE or _is_visual_tuner_open():
		return
	var weapon: WeaponInstance = PlayerLoadoutSystem.get_weapon_snapshot()
	_previous_mode = player_visual.current_mode
	_previous_mouse_mode = Input.mouse_mode
	if not player_visual.change_mode("modal"):
		push_error("[Base] 无法打开玩家菜单：玩家控制锁定失败。")
		_refresh_visual_tuner_access()
		return
	_modal = Modal.PLAYER_MENU
	_refresh_visual_tuner_access()
	_selected_area = null
	var cards: Array[CardInstance] = weapon.combat_deck.get_cards() if weapon != null else []
	base_ui.show_player_menu(cards, PlayerLoadoutSystem.get_consumable_snapshot())

# 所有设施共用一个 F 入口；模态或调试面板期间只处理允许的路径。
func _unhandled_input(event: InputEvent) -> void:
	if get_tree().current_scene != self or (event is InputEventKey and event.echo):
		return
	if _is_visual_tuner_open():
		return
	if _modal != Modal.NONE:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_close_modal()
		return
	if not event.is_action_pressed("interact"):
		return
	var shown := _selected_area
	_update_interaction_target()
	if _selected_area == null or _selected_area != shown:
		return
	get_viewport().set_input_as_handled()
	_open_facility(_selected_area)

# 每帧更新唯一提示；离开范围、打开模态或调试面板时隐藏提示。
func _update_interaction_target() -> void:
	if _modal != Modal.NONE or get_tree().current_scene != self or _is_visual_tuner_open():
		_selected_area = null
		base_ui.show_prompt("")
		return
	var nearest: Area3D = null
	var best_distance: float = INF
	for area in [entrance_area, editor_area, warehouse_area, dismantle_area, medical_station_area]:
		if area == null or not area.overlaps_body(player_visual.player):
			continue
		var distance: float = area.global_position.distance_squared_to(player_visual.player.global_position)
		if distance < best_distance:
			best_distance = distance
			nearest = area
	if nearest != _selected_area:
		_selected_area = nearest
		var text := ""
		if nearest == entrance_area:
			text = "进入远征"
		elif nearest == editor_area:
			text = "使用武器架"
		elif nearest == warehouse_area:
			text = "查看仓库"
		elif nearest == dismantle_area:
			text = "使用分解台"
		elif nearest == medical_station_area:
			text = "使用医疗台"
		base_ui.show_prompt(text)

# 复核范围后锁住共享玩家组件；打开窗口本身不创建武器或写存档。
func _open_facility(area: Area3D) -> void:
	if _modal != Modal.NONE or _is_visual_tuner_open() or area not in [entrance_area, editor_area, warehouse_area, dismantle_area, medical_station_area]:
		return
	if not area.overlaps_body(player_visual.player):
		return
	_previous_mode = player_visual.current_mode
	_previous_mouse_mode = Input.mouse_mode
	if not player_visual.change_mode("modal"):
		push_error("[Base] 无法停用玩家控制，设施窗口未打开。")
		_refresh_visual_tuner_access()
		return
	_selected_area = null
	base_ui.show_prompt("")
	if area == entrance_area:
		_modal = Modal.EXPEDITION
		var prep_snapshot := PlayerLoadoutSystem.get_expedition_preparation_snapshot()
		_confirmation_revision = prep_snapshot.revision if prep_snapshot != null else -1
		_confirmation_weapon_uid = prep_snapshot.current_weapon_uid if prep_snapshot != null else ""
		base_ui.show_confirmation(prep_snapshot)
	elif area == editor_area:
		_modal = Modal.DECK_EDITOR
		_open_weapon_rack()
	elif area == medical_station_area:
		_open_medical_station()
	else:
		var target_modal := Modal.WAREHOUSE if area == warehouse_area else Modal.DISMANTLE
		if not _open_warehouse(target_modal):
			_modal = Modal.NONE
			player_visual.change_mode(_previous_mode)
			Input.mouse_mode = _previous_mouse_mode
			push_error("[Base] 仓库快照读取失败，已恢复玩家控制。")
	_refresh_visual_tuner_access()

# 取独立仓库快照并打开指定模式。
func _open_warehouse(mode: Modal) -> bool:
	var snapshot := PlayerLoadoutSystem.get_warehouse_snapshot()
	if snapshot == null:
		return false
	_modal = mode
	_refresh_visual_tuner_access()
	var panel_mode: int = WarehousePanelScript.Mode.VIEW if mode == Modal.WAREHOUSE else WarehousePanelScript.Mode.DISMANTLE
	base_ui.show_warehouse(snapshot, panel_mode, PlayerLoadoutSystem.get_consumable_snapshot())
	base_ui.show_material_balances(snapshot)
	return true

# 仅按钮确认后调用保存感知入口；复核确认期间数据是否变化，所有资格由业务层重算。
func _on_expedition_confirmed() -> void:
	if _modal != Modal.EXPEDITION or _entry_requested or get_tree().current_scene != self:
		return
	var prep_snapshot := PlayerLoadoutSystem.get_expedition_preparation_snapshot()
	if prep_snapshot == null:
		base_ui.show_entry_failure("玩家数据不可用，无法开始远征。", null)
		return
	# 打开确认窗后装备或 revision 已变化时，先刷新摘要并要求重新确认，不直接出征。
	if prep_snapshot.revision != _confirmation_revision or prep_snapshot.current_weapon_uid != _confirmation_weapon_uid:
		_confirmation_revision = prep_snapshot.revision
		_confirmation_weapon_uid = prep_snapshot.current_weapon_uid
		base_ui.show_entry_failure("装备或牌组数据在确认期间已变化，摘要已刷新，请重新确认。", prep_snapshot)
		return
	var block_reason := PlayerLoadoutSystem.get_expedition_block_reason()
	if not block_reason.is_empty() or not prep_snapshot.can_depart:
		base_ui.show_entry_failure(block_reason if not block_reason.is_empty() else "当前无法开始新远征。", prep_snapshot)
		return
	_entry_requested = true
	_refresh_visual_tuner_access()
	if not GameManager.start_expedition():
		_entry_requested = false
		_refresh_visual_tuner_access()
		var retry_snapshot := PlayerLoadoutSystem.get_expedition_preparation_snapshot()
		if retry_snapshot != null:
			_confirmation_revision = retry_snapshot.revision
			_confirmation_weapon_uid = retry_snapshot.current_weapon_uid
		base_ui.show_entry_failure("远征未启动：玩家数据初始化、保存或场景准备失败。数据已保留，请重试或取消。", retry_snapshot)
		push_error("[Base] 远征确认未提交：玩家数据初始化、保存或场景准备失败。")

# 关闭不保存、不重建牌组；清理武器架会话并恢复打开前的玩家控制与鼠标状态。
func _close_modal() -> void:
	if _modal == Modal.NONE or _entry_requested or _is_visual_tuner_open():
		return
	base_ui.hide_modals()
	_editing_weapon = null
	_rack_snapshot = null
	_rack_selected_uid = ""
	_confirmation_revision = -1
	_confirmation_weapon_uid = ""
	_modal = Modal.NONE
	_refresh_visual_tuner_access()
	if not player_visual.change_mode(_previous_mode):
		push_error("[Base] 关闭设施窗口后无法恢复玩家控制。")
		return
	Input.mouse_mode = _previous_mouse_mode
	_update_interaction_target()


# 根据现有模态、切场与基地初始化状态向调试面板同步打开许可。
func _refresh_visual_tuner_access() -> void:
	if not is_instance_valid(runtime_tuner) or runtime_tuner.is_queued_for_deletion() or not runtime_tuner.has_method("set_open_allowed"):
		return
	var allowed := (
		_base_initialized
		and _modal == Modal.NONE
		and not _entry_requested
		and is_inside_tree()
		and not GameManager.is_scene_transition_pending()
	)
	runtime_tuner.set_open_allowed(allowed)


func _is_visual_tuner_open() -> bool:
	return (
		is_instance_valid(runtime_tuner)
		and not runtime_tuner.is_queued_for_deletion()
		and runtime_tuner.has_method("is_panel_open")
		and runtime_tuner.is_panel_open()
	)


# 退出场景树时关闭许可标记，不重复操作子节点。
func _exit_tree() -> void:
	_base_initialized = false

# 打开武器架并默认选中当前装备武器，不保存也不重建牌组。
func _open_weapon_rack() -> void:
	var snap := PlayerLoadoutSystem.get_weapon_rack_snapshot()
	_rack_snapshot = snap
	_rack_selected_uid = _default_rack_selection(snap)
	_editing_weapon = PlayerLoadoutSystem.get_owned_weapon_snapshot(_rack_selected_uid) if not _rack_selected_uid.is_empty() else null
	base_ui.show_editor(snap, _editing_weapon)

# 默认选中当前装备；若当前装备缺失但仍有架上武器则回退第一把架上武器，零武器返回空串。
func _default_rack_selection(snap: RackContracts.WeaponRackSnapshot) -> String:
	if snap == null:
		return ""
	if not snap.current_weapon_uid.is_empty() and snap.find_weapon_info(snap.current_weapon_uid) != null:
		return snap.current_weapon_uid
	for info in snap.rack_weapons:
		if info != null and not info.weapon_uid.is_empty():
			return info.weapon_uid
	return ""

# 以 Entry 最新武器架快照与选中武器独立副本刷新界面，不修改正式数据。
func _refresh_weapon_rack() -> void:
	var snap := PlayerLoadoutSystem.get_weapon_rack_snapshot()
	_rack_snapshot = snap
	if snap == null or snap.find_weapon_info(_rack_selected_uid) == null:
		_rack_selected_uid = _default_rack_selection(snap)
	_editing_weapon = PlayerLoadoutSystem.get_owned_weapon_snapshot(_rack_selected_uid) if not _rack_selected_uid.is_empty() else null
	base_ui.refresh_editor(snap, _editing_weapon)

# 选择武器只改变查看对象与右栏牌组副本，不自动换装也不写盘。
func _on_weapon_selected(weapon_uid: String) -> void:
	if _modal != Modal.DECK_EDITOR or get_tree().current_scene != self or _rack_snapshot == null:
		return
	if _rack_snapshot.find_weapon_info(weapon_uid) == null:
		base_ui.show_editor_status("所选武器不属于当前持有武器。")
		return
	_rack_selected_uid = weapon_uid
	_refresh_weapon_rack()
	base_ui.show_editor_status("")

# 装备所选武器：通过正式 Entry 校验、保存并返回最新快照后刷新；选中保持为刚装备武器。
func _on_weapon_equip_requested(target_weapon_uid: String) -> void:
	if _modal != Modal.DECK_EDITOR or _rack_snapshot == null or get_tree().current_scene != self:
		return
	var request := RackContracts.WeaponEquipRequest.new(
		target_weapon_uid, _rack_snapshot.current_weapon_uid, _rack_snapshot.revision
	)
	var result := PlayerLoadoutSystem.equip_weapon(request)
	if result.success and result.snapshot != null:
		_rack_snapshot = result.snapshot
		_rack_selected_uid = target_weapon_uid
		_editing_weapon = PlayerLoadoutSystem.get_owned_weapon_snapshot(_rack_selected_uid)
		base_ui.refresh_editor(_rack_snapshot, _editing_weapon)
		var label := _rack_snapshot.find_weapon_info(_rack_selected_uid)
		base_ui.show_editor_status("已装备并保存：%s。" % (label.display_label if label != null else target_weapon_uid))
		return
	if result.snapshot != null:
		_rack_snapshot = result.snapshot
	_editing_weapon = PlayerLoadoutSystem.get_owned_weapon_snapshot(_rack_selected_uid) if not _rack_selected_uid.is_empty() else null
	base_ui.refresh_editor(_rack_snapshot, _editing_weapon)
	base_ui.show_editor_status(result.error if not result.error.is_empty() else "换装失败，原装备已保留。")

# 移牌只针对当前选中的持有武器；携带展示快照 revision 提交，成功或失败均按最新结果刷新。
func _on_card_transfer_requested(weapon_uid: String, source_id: String, uid: String) -> void:
	if _modal != Modal.DECK_EDITOR or _rack_snapshot == null or get_tree().current_scene != self:
		return
	if weapon_uid != _rack_selected_uid or _rack_snapshot.find_weapon_info(weapon_uid) == null:
		base_ui.show_editor_status("只能调整当前选中武器的牌组，禁止跨武器转牌。")
		return
	var request := PlayerLoadoutSystem.TransferRequest.new(weapon_uid, source_id, uid, _rack_snapshot.revision)
	var result := PlayerLoadoutSystem.transfer_card(request)
	if result.success and result.weapon != null and result.weapon.unique_id == weapon_uid:
		_rack_snapshot = PlayerLoadoutSystem.get_weapon_rack_snapshot()
		_editing_weapon = result.weapon
		base_ui.refresh_editor(_rack_snapshot, _editing_weapon)
		base_ui.show_editor_status("已移动卡牌并保存。")
		return
	# 失败不改变正式数据；用最新快照同步版本供原地重试，同时显示失败原因。
	if PlayerLoadoutSystem.get_weapon_rack_snapshot() != null:
		_refresh_weapon_rack()
	base_ui.show_editor_status(result.error if not result.error.is_empty() else "移牌失败，原牌组已保留。")

# 分解预览只读复核并回传面板，不保存。
func _on_dismantle_preview_requested(request: Contracts.DismantleRequest) -> void:
	if _modal != Modal.DISMANTLE or request == null or get_tree().current_scene != self:
		return
	base_ui.show_dismantle_preview(PlayerLoadoutSystem.preview_dismantle(request))

# 整批分解确认后由 Entry 重算并落盘，再刷新面板与材料显示。
func _on_dismantle_requested(request: Contracts.DismantleRequest) -> void:
	if _modal != Modal.DISMANTLE or request == null or get_tree().current_scene != self:
		return
	base_ui.show_dismantle_result(PlayerLoadoutSystem.dismantle_loot(request))

# 仓库消耗品取出只经公开 Entry，结果（含失败快照）交回仓库面板。
func _on_consumable_withdraw_requested(request: ConsumableContracts.ConsumableTransferRequest) -> void:
	if _modal != Modal.WAREHOUSE or request == null or get_tree().current_scene != self:
		return
	base_ui.show_warehouse_consumable_result(PlayerLoadoutSystem.withdraw_consumables(request), "withdraw")

# 仓库消耗品存回只经公开 Entry，结果交回仓库面板。
func _on_consumable_deposit_requested(request: ConsumableContracts.ConsumableTransferRequest) -> void:
	if _modal != Modal.WAREHOUSE or request == null or get_tree().current_scene != self:
		return
	base_ui.show_warehouse_consumable_result(PlayerLoadoutSystem.deposit_consumables(request), "deposit")

# 快捷槽装备或替换由菜单在 PLAYER_MENU 模态下转发给 Entry。
func _on_consumable_equip_requested(request: ConsumableContracts.ConsumableEquipRequest) -> void:
	if _modal != Modal.PLAYER_MENU or request == null or get_tree().current_scene != self:
		return
	base_ui.show_menu_consumable_result(PlayerLoadoutSystem.equip_consumable(request), "equip")

# 快捷槽卸下由菜单转发给 Entry。
func _on_consumable_unequip_requested(request: ConsumableContracts.ConsumableUnequipRequest) -> void:
	if _modal != Modal.PLAYER_MENU or request == null or get_tree().current_scene != self:
		return
	base_ui.show_menu_consumable_result(PlayerLoadoutSystem.unequip_consumable(request), "unequip")

# 快捷槽交换由菜单转发给 Entry。
func _on_consumable_swap_requested(request: ConsumableContracts.ConsumableSwapRequest) -> void:
	if _modal != Modal.PLAYER_MENU or request == null or get_tree().current_scene != self:
		return
	base_ui.show_menu_consumable_result(PlayerLoadoutSystem.swap_quick_slots(request), "swap")

# 打开医疗台模态；快照不可用时由面板展示禁用态并保留 Esc 关闭。
func _open_medical_station() -> void:
	_modal = Modal.MEDICAL_STATION
	_refresh_visual_tuner_access()
	base_ui.show_base_craft(PlayerLoadoutSystem.get_base_craft_snapshot())
	base_ui.show_material_balances(PlayerLoadoutSystem.get_warehouse_snapshot())

# 医疗制作预览只读复核并回传面板，不写盘。
func _on_base_craft_preview_requested(request: ConsumableContracts.BaseCraftRequest) -> void:
	if _modal != Modal.MEDICAL_STATION or request == null or get_tree().current_scene != self:
		return
	base_ui.show_base_craft_preview(PlayerLoadoutSystem.preview_base_craft(request))

# 医疗制作确认由 Entry 重算并整批落盘，结果与顶部材料栏同步刷新。
func _on_base_craft_requested(request: ConsumableContracts.BaseCraftRequest) -> void:
	if _modal != Modal.MEDICAL_STATION or request == null or get_tree().current_scene != self:
		return
	var result := PlayerLoadoutSystem.craft_base_consumables(request)
	base_ui.show_base_craft_result(result)
	base_ui.show_material_balances(PlayerLoadoutSystem.get_warehouse_snapshot())
