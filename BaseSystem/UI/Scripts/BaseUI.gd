## 管理基地交互提示、远征确认、仓库/分解台、医疗台、牌组编辑和玩家菜单的显示。
## 向 Base 上报用户意图，不访问玩家数据或应用流程。
extends CanvasLayer

const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const BaseCraftSnapshot = ConsumableContracts.BaseCraftSnapshot
const BaseCraftPreview = ConsumableContracts.BaseCraftPreview
const BaseCraftResult = ConsumableContracts.BaseCraftResult
const BaseCraftRequest = ConsumableContracts.BaseCraftRequest

signal expedition_confirmed
signal modal_close_requested
signal card_transfer_requested(source_id: String, uid: String)
signal dismantle_preview_requested(request: Contracts.DismantleRequest)
signal dismantle_requested(request: Contracts.DismantleRequest)
signal consumable_withdraw_requested(request: ConsumableContracts.ConsumableTransferRequest)
signal consumable_deposit_requested(request: ConsumableContracts.ConsumableTransferRequest)
signal consumable_equip_requested(request: ConsumableContracts.ConsumableEquipRequest)
signal consumable_unequip_requested(request: ConsumableContracts.ConsumableUnequipRequest)
signal consumable_swap_requested(request: ConsumableContracts.ConsumableSwapRequest)
signal base_craft_preview_requested(request: BaseCraftRequest)
signal base_craft_requested(request: BaseCraftRequest)

# 在 Base 接收交互前检查动态视图与各设施面板场景配置。
func validate_configuration() -> bool:
	return (
		get_node_or_null("%Prompt") != null and get_node_or_null("%ExpeditionConfirmation") != null
		and get_node_or_null("%DeckEditor") != null and %DeckEditor.card_scene != null
		and get_node_or_null("%PlayerMenu") != null and %PlayerMenu.validate_configuration()
		and get_node_or_null("%MaterialBalances") != null
		and get_node_or_null("%WarehousePanel") != null and %WarehousePanel.validate_configuration()
		and get_node_or_null("%MedicalStationPanel") != null and %MedicalStationPanel.validate_configuration()
	)

# 连接独立 UI 模块，按钮不直接调用 GameManager 或玩家 Entry。
func _ready() -> void:
	%ExpeditionConfirmation.confirmed.connect(expedition_confirmed.emit)
	%ExpeditionConfirmation.canceled.connect(modal_close_requested.emit)
	%ExpeditionConfirmation.close_requested.connect(modal_close_requested.emit)
	%DeckEditor.close_requested.connect(modal_close_requested.emit)
	%DeckEditor.transfer_requested.connect(card_transfer_requested.emit)
	%PlayerMenu.close_requested.connect(modal_close_requested.emit)
	%WarehousePanel.close_requested.connect(modal_close_requested.emit)
	%WarehousePanel.preview_requested.connect(dismantle_preview_requested.emit)
	%WarehousePanel.dismantle_requested.connect(dismantle_requested.emit)
	%WarehousePanel.consumable_withdraw_requested.connect(consumable_withdraw_requested.emit)
	%WarehousePanel.consumable_deposit_requested.connect(consumable_deposit_requested.emit)
	%PlayerMenu.consumable_equip_requested.connect(consumable_equip_requested.emit)
	%PlayerMenu.consumable_unequip_requested.connect(consumable_unequip_requested.emit)
	%PlayerMenu.consumable_swap_requested.connect(consumable_swap_requested.emit)
	%MedicalStationPanel.close_requested.connect(modal_close_requested.emit)
	%MedicalStationPanel.preview_requested.connect(base_craft_preview_requested.emit)
	%MedicalStationPanel.craft_requested.connect(base_craft_requested.emit)

# 提示只有一个，由 Base 决定最近交互目标。
func show_prompt(message: String) -> void:
	%Prompt.show_action(message)

# 按正式仓库快照显示五种基础材料与魂，原型黄金不混入正式材料显示。
func show_material_balances(snapshot: Contracts.WarehouseSnapshot) -> void:
	if snapshot == null:
		%MaterialBalances.text = "基地材料读取失败"
		return
	var parts: Array[String] = []
	for material in snapshot.materials:
		parts.append("%s %d" % [material.display_name, material.balance])
	parts.append("魂 %d" % snapshot.soul)
	%MaterialBalances.text = "    ".join(parts)

# F 已由 Base 消费；确认只由独立按钮触发。
func show_confirmation() -> void:
	show_prompt("")
	hide_modals()
	%ExpeditionConfirmation.dialog_text = "是否进入远征？"
	%ExpeditionConfirmation.popup_centered(Vector2i(440, 180))

# 打开仓库只读模式或分解台模式，同时传入当前消耗品快照。
func show_warehouse(
	snapshot: Contracts.WarehouseSnapshot,
	mode: int,
	consumable_snapshot: ConsumableContracts.ConsumableSnapshot = null
) -> void:
	show_prompt("")
	hide_modals()
	%WarehousePanel.open_panel(snapshot, mode, consumable_snapshot)

# 将消耗品取出/存回结果交给仓库面板展示。
func show_warehouse_consumable_result(result: ConsumableContracts.ConsumableActionResult, action_kind: String = "") -> void:
	%WarehousePanel.display_consumable_result(result, action_kind)

# 将快捷槽操作结果交给玩家菜单展示。
func show_menu_consumable_result(result: ConsumableContracts.ConsumableActionResult, action_kind: String = "") -> void:
	%PlayerMenu.display_consumable_result(result, action_kind)

# 将实时分解预览转发给共用面板。
func show_dismantle_preview(preview: Contracts.DismantlePreview) -> void:
	%WarehousePanel.display_preview(preview)

# 显示整批分解结果并同步仓库用量和材料余额。
func show_dismantle_result(result: Contracts.DismantleResult) -> void:
	if result == null:
		return
	%WarehousePanel.display_result(result)
	show_material_balances(result.snapshot)

# 将当前武器传给牌组视图，不初始化任何玩家数据。
func show_editor(weapon: WeaponInstance) -> void:
	show_prompt("")
	hide_modals()
	%DeckEditor.open_for_edit(weapon)

# 基地菜单显示消耗品与四槽管理，武器页接收基地当前实战牌组。
func show_player_menu(cards: Array[CardInstance], consumable_snapshot: ConsumableContracts.ConsumableSnapshot = null) -> void:
	show_prompt("")
	hide_modals()
	%PlayerMenu.open_base_menu(cards, consumable_snapshot)

# 关闭所有模态表现，控制恢复仍由 Base 负责。
func hide_modals() -> void:
	%ExpeditionConfirmation.hide()
	%DeckEditor.close_editor()
	%PlayerMenu.close_menu()
	%WarehousePanel.close_panel()
	%MedicalStationPanel.close_panel()
	%MaterialBalances.visible = true

# 保存、初始化失败或超重阻止时保留确认窗口，显示具体原因。
func show_entry_failure(reason: String = "") -> void:
	%ExpeditionConfirmation.dialog_text = reason if not reason.is_empty() else "远征未启动：玩家数据或保存失败。请查看日志，修复后重试或取消。"

# 更新同一武器的现有容器显示。
func refresh_editor(weapon: WeaponInstance) -> void:
	%DeckEditor.display_weapon(weapon)

# 容量或无效请求的反馈在窗口内展示。
func show_editor_status(message: String) -> void:
	%DeckEditor.show_status(message)

# 打开医疗台制作面板并传入当前独立快照；隐藏右上角重复材料栏避免叠字。
func show_base_craft(snapshot: BaseCraftSnapshot) -> void:
	show_prompt("")
	hide_modals()
	%MaterialBalances.visible = false
	%MedicalStationPanel.open_panel(snapshot)

# 将实时医疗制作预览转发给面板。
func show_base_craft_preview(preview: BaseCraftPreview) -> void:
	%MedicalStationPanel.display_preview(preview)

# 将整批制作结果转发给面板刷新库存与反馈。
func show_base_craft_result(result: BaseCraftResult) -> void:
	%MedicalStationPanel.display_result(result)
