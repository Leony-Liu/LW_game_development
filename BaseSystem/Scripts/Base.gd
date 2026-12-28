## 协调基地设施的邻近交互、唯一模态窗口和仓库分解/牌组编辑/医疗制作意图。
## 玩家控制归 PlayerVisual，持久数据归 PlayerLoadoutSystem Entry，保存切换归 GameManager。
extends Node3D

const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const WarehousePanelScript = preload("res://BaseSystem/UI/Scripts/WarehousePanel.gd")

enum Modal { NONE, EXPEDITION, DECK_EDITOR, PLAYER_MENU, WAREHOUSE, DISMANTLE, MEDICAL_STATION }

@export var player_visual: PlayerVisualManager
@export var entrance_area: Area3D
@export var editor_area: Area3D
@export var warehouse_area: Area3D
@export var dismantle_area: Area3D
@export var medical_station_area: Area3D
@export var base_ui: CanvasLayer

var _modal: Modal = Modal.NONE
var _selected_area: Area3D
var _editing_weapon: WeaponInstance
var _previous_mode: String = "explore"
var _previous_mouse_mode: int = Input.MOUSE_MODE_CAPTURED
var _entry_requested: bool = false

# 必需场景引用失败时停用本模块，不在损坏状态下接收交互。
func _ready() -> void:
	if (
		player_visual == null or entrance_area == null or editor_area == null
		or warehouse_area == null or dismantle_area == null or medical_station_area == null
		or base_ui == null or not base_ui.validate_configuration()
	):
		push_error("[Base] 初始化失败：缺少必需的玩家、设施检测区域或 UI 场景配置。")
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		return
	base_ui.expedition_confirmed.connect(_on_expedition_confirmed)
	base_ui.modal_close_requested.connect(_close_modal)
	base_ui.card_transfer_requested.connect(_on_card_transfer_requested)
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

# 原生 Area3D 提供范围事实；只选择与真实玩家碰撞体重叠的最近设施。
func _process(_delta: float) -> void:
	_update_interaction_target()

# 在 GUI 焦点遍历前消费 Tab 与仓库/菜单 Esc，保证放弃选择并恢复控制。
func _input(event: InputEvent) -> void:
	if get_tree().current_scene != self or (event is InputEventKey and event.echo):
		return
	if event.is_action_pressed("toggle_weapon_deck_viewer"):
		get_viewport().set_input_as_handled()
		if _modal == Modal.PLAYER_MENU:
			_close_modal()
		elif _modal == Modal.NONE:
			_open_player_menu()
	elif _modal in [Modal.PLAYER_MENU, Modal.WAREHOUSE, Modal.DISMANTLE, Modal.MEDICAL_STATION] and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close_modal()

# Tab 打开共享菜单，从基地当前武器取得只读实战牌组。
func _open_player_menu() -> void:
	if _modal != Modal.NONE:
		return
	var weapon: WeaponInstance = PlayerLoadoutSystem.get_weapon_snapshot()
	_previous_mode = player_visual.current_mode
	_previous_mouse_mode = Input.mouse_mode
	if not player_visual.change_mode("modal"):
		push_error("[Base] 无法打开玩家菜单：玩家控制锁定失败。")
		return
	_modal = Modal.PLAYER_MENU
	_selected_area = null
	var cards: Array[CardInstance] = weapon.combat_deck.get_cards() if weapon != null else []
	base_ui.show_player_menu(cards, PlayerLoadoutSystem.get_consumable_snapshot())

# 所有设施共用一个 F 入口；模态期间只处理关闭，不接收新设施交互。
func _unhandled_input(event: InputEvent) -> void:
	if get_tree().current_scene != self or (event is InputEventKey and event.echo):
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

# 每帧更新唯一提示；离开范围或打开模态立即隐藏。
func _update_interaction_target() -> void:
	if _modal != Modal.NONE or get_tree().current_scene != self:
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
			text = "编辑牌组"
		elif nearest == warehouse_area:
			text = "查看仓库"
		elif nearest == dismantle_area:
			text = "使用分解台"
		elif nearest == medical_station_area:
			text = "使用医疗台"
		base_ui.show_prompt(text)

# 复核范围后锁住共享玩家组件；打开窗口本身不创建武器或写存档。
func _open_facility(area: Area3D) -> void:
	if _modal != Modal.NONE or area not in [entrance_area, editor_area, warehouse_area, dismantle_area, medical_station_area]:
		return
	if not area.overlaps_body(player_visual.player):
		return
	_previous_mode = player_visual.current_mode
	_previous_mouse_mode = Input.mouse_mode
	if not player_visual.change_mode("modal"):
		push_error("[Base] 无法停用玩家控制，设施窗口未打开。")
		return
	_selected_area = null
	base_ui.show_prompt("")
	if area == entrance_area:
		_modal = Modal.EXPEDITION
		base_ui.show_confirmation()
	elif area == editor_area:
		_modal = Modal.DECK_EDITOR
		_editing_weapon = PlayerLoadoutSystem.get_weapon_snapshot()
		base_ui.show_editor(_editing_weapon)
	elif area == medical_station_area:
		_open_medical_station()
	else:
		var target_modal := Modal.WAREHOUSE if area == warehouse_area else Modal.DISMANTLE
		if not _open_warehouse(target_modal):
			_modal = Modal.NONE
			player_visual.change_mode(_previous_mode)
			Input.mouse_mode = _previous_mouse_mode
			push_error("[Base] 仓库快照读取失败，已恢复玩家控制。")

# 取独立仓库快照并打开指定模式。
func _open_warehouse(mode: Modal) -> bool:
	var snapshot := PlayerLoadoutSystem.get_warehouse_snapshot()
	if snapshot == null:
		return false
	_modal = mode
	var panel_mode: int = WarehousePanelScript.Mode.VIEW if mode == Modal.WAREHOUSE else WarehousePanelScript.Mode.DISMANTLE
	base_ui.show_warehouse(snapshot, panel_mode, PlayerLoadoutSystem.get_consumable_snapshot())
	base_ui.show_material_balances(snapshot)
	return true

# 仅按钮确认后调用保存感知入口；超重时显示阻止原因并保留确认窗。
func _on_expedition_confirmed() -> void:
	if _modal != Modal.EXPEDITION or _entry_requested or get_tree().current_scene != self:
		return
	var block_reason := PlayerLoadoutSystem.get_expedition_block_reason()
	if not block_reason.is_empty():
		base_ui.show_entry_failure(block_reason)
		return
	_entry_requested = true
	if not GameManager.start_expedition():
		_entry_requested = false
		base_ui.show_entry_failure()
		push_error("[Base] 远征确认未提交：玩家数据初始化、保存或场景准备失败。")

# 关闭不保存、不重建牌组；恢复打开前的玩家控制与鼠标状态。
func _close_modal() -> void:
	if _modal == Modal.NONE or _entry_requested:
		return
	base_ui.hide_modals()
	_editing_weapon = null
	_modal = Modal.NONE
	if not player_visual.change_mode(_previous_mode):
		push_error("[Base] 关闭设施窗口后无法恢复玩家控制。")
		return
	Input.mouse_mode = _previous_mouse_mode
	_update_interaction_target()

# 界面只保留副本，收到成功结果才刷新编辑器。
func _on_card_transfer_requested(source_id: String, uid: String) -> void:
	if _modal != Modal.DECK_EDITOR or _editing_weapon == null or get_tree().current_scene != self:
		return
	var request := PlayerLoadoutSystem.TransferRequest.new(_editing_weapon.unique_id, source_id, uid)
	var result := PlayerLoadoutSystem.transfer_card(request)
	if result.weapon == null:
		base_ui.show_editor_status(result.error)
		return
	_editing_weapon = result.weapon
	base_ui.refresh_editor(_editing_weapon)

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
