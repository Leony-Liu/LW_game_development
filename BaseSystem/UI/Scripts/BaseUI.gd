## 管理基地交互提示、远征准备确认、武器架、仓库/分解台、医疗台和玩家菜单的显示。
## 向 Base 上报用户意图，不访问玩家数据、内部 Manager 或应用流程。
extends CanvasLayer

const InkStyle = preload("res://UI/InkTextStyle.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")
const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const RackContracts = preload("res://PlayerLoadoutSystem/weapon_rack_contracts.gd")
const BaseCraftSnapshot = ConsumableContracts.BaseCraftSnapshot
const BaseCraftPreview = ConsumableContracts.BaseCraftPreview
const BaseCraftResult = ConsumableContracts.BaseCraftResult
const BaseCraftRequest = ConsumableContracts.BaseCraftRequest
const WeaponRackSnapshot = RackContracts.WeaponRackSnapshot
const ExpeditionPreparationSnapshot = RackContracts.ExpeditionPreparationSnapshot

signal expedition_confirmed
signal modal_close_requested
signal card_transfer_requested(weapon_uid: String, source_id: String, card_uid: String)
signal weapon_selected_requested(weapon_uid: String)
signal weapon_equip_requested(target_weapon_uid: String)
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
		and get_node_or_null("%WeaponRackPanel") != null and %WeaponRackPanel.validate_configuration()
		and get_node_or_null("%PlayerMenu") != null and %PlayerMenu.validate_configuration()
		and get_node_or_null("%MaterialBalances") != null
		and get_node_or_null("%WarehousePanel") != null and %WarehousePanel.validate_configuration()
		and get_node_or_null("%MedicalStationPanel") != null and %MedicalStationPanel.validate_configuration()
	)

# 连接独立 UI 模块，按钮不直接调用 GameManager 或玩家 Entry。
func _ready() -> void:
	%ExpeditionConfirmation.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	InkStyle.apply_label(%ExpeditionConfirmation.get_label(), &"body")
	InkStyle.apply_button(%ExpeditionConfirmation.get_ok_button(), &"button")
	InkStyle.apply_button(%ExpeditionConfirmation.get_cancel_button(), &"button")
	BrassSkin.apply_button(%ExpeditionConfirmation.get_ok_button())
	BrassSkin.apply_button(%ExpeditionConfirmation.get_cancel_button())
	%ExpeditionConfirmation.confirmed.connect(expedition_confirmed.emit)
	%ExpeditionConfirmation.canceled.connect(modal_close_requested.emit)
	%ExpeditionConfirmation.close_requested.connect(modal_close_requested.emit)
	%WeaponRackPanel.close_requested.connect(modal_close_requested.emit)
	%WeaponRackPanel.weapon_selected.connect(weapon_selected_requested.emit)
	%WeaponRackPanel.equip_requested.connect(weapon_equip_requested.emit)
	%WeaponRackPanel.transfer_requested.connect(card_transfer_requested.emit)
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

# F 已由 Base 消费；出征确认只展示同一份准备摘要快照，确认按钮仅表达确认意图。
func show_confirmation(snapshot: ExpeditionPreparationSnapshot = null) -> void:
	show_prompt("")
	hide_modals()
	_apply_confirmation_state("", snapshot)
	%ExpeditionConfirmation.popup_centered(Vector2i(560, 420))

# 保存、初始化失败或资格阻止时保留确认窗口，显示具体原因并允许可恢复失败重试。
func show_entry_failure(reason: String = "", snapshot: ExpeditionPreparationSnapshot = null) -> void:
	var message := reason if not reason.is_empty() else "远征未启动：玩家数据或保存失败。请重试或取消。"
	_apply_confirmation_state(message, snapshot)
	if not %ExpeditionConfirmation.visible:
		%ExpeditionConfirmation.popup_centered(Vector2i(560, 420))

# 根据快照与可选失败原因刷新确认窗正文与确认按钮禁用态。
func _apply_confirmation_state(reason: String, snapshot: ExpeditionPreparationSnapshot) -> void:
	var lines: Array[String] = []
	if snapshot != null:
		var weapon_text := snapshot.weapon_display_label if not snapshot.weapon_display_label.is_empty() else "（无装备武器）"
		lines.append("当前武器：%s" % weapon_text)
		lines.append("实战牌组：%d / %d" % [snapshot.combat_count, snapshot.combat_capacity])
		lines.append("备用牌组：%d" % snapshot.reserve_count)
		lines.append("携带消耗品：%d / %d" % [snapshot.consumable_count, snapshot.consumable_capacity])
		lines.append("随身承重上限：%s kg" % _format_kg(snapshot.carried_limit_grams))
		lines.append("转化箱上限：%s kg" % _format_kg(snapshot.storage_limit_grams))
	else:
		lines.append("出征准备摘要不可用。")
	if reason != "":
		lines.append("")
		lines.append(reason)
	elif snapshot != null and not snapshot.can_depart:
		lines.append("")
		lines.append(snapshot.block_reason if not snapshot.block_reason.is_empty() else "当前无法开始新远征。")
	var can_confirm := snapshot.can_depart if snapshot != null else false
	lines.append("")
	lines.append("是否确认进入远征？" if can_confirm else "请处理上述原因后重试，或取消返回基地。")
	%ExpeditionConfirmation.dialog_text = "\n".join(lines)
	%ExpeditionConfirmation.get_ok_button().disabled = not can_confirm
	InkStyle.refresh_button_style(%ExpeditionConfirmation.get_ok_button())
	BrassSkin.refresh_button(%ExpeditionConfirmation.get_ok_button())
	BrassSkin.refresh_button(%ExpeditionConfirmation.get_cancel_button())

# 与项目统一千克显示规范一致：内部整数克，显示最多三位小数并去掉尾部 .0。
func _format_kg(grams: int) -> String:
	return String.num(grams / 1000.0, 3).trim_suffix(".0")

# 打开武器架双栏面板并传入最新独立快照与选中武器副本。
func show_weapon_rack(snapshot: WeaponRackSnapshot, selected_weapon: WeaponInstance) -> void:
	show_prompt("")
	hide_modals()
	%MaterialBalances.visible = false
	%WeaponRackPanel.open_panel(snapshot, selected_weapon)

# 打开基地牌组/武器架编辑视图，复用武器架面板。
func show_editor(snapshot: WeaponRackSnapshot, selected_weapon: WeaponInstance) -> void:
	show_weapon_rack(snapshot, selected_weapon)

# 用最新武器架快照与选中武器副本刷新已打开的武器架面板。
func refresh_weapon_rack(snapshot: WeaponRackSnapshot, selected_weapon: WeaponInstance) -> void:
	%WeaponRackPanel.refresh_panel(snapshot, selected_weapon)

# 兼容牌组编辑器刷新入口：刷新武器架面板中的同一双牌组视图。
func refresh_editor(snapshot: WeaponRackSnapshot, selected_weapon: WeaponInstance) -> void:
	refresh_weapon_rack(snapshot, selected_weapon)

# 容量或无效请求的反馈在武器架窗口内展示。
func show_editor_status(message: String) -> void:
	%WeaponRackPanel.show_status(message)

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

# 基地菜单显示消耗品与四槽管理，武器页接收基地当前实战牌组。
func show_player_menu(cards: Array[CardInstance], consumable_snapshot: ConsumableContracts.ConsumableSnapshot = null) -> void:
	show_prompt("")
	hide_modals()
	%PlayerMenu.open_base_menu(cards, consumable_snapshot)

# 关闭所有模态表现，控制恢复仍由 Base 负责。
func hide_modals() -> void:
	%ExpeditionConfirmation.hide()
	%WeaponRackPanel.close_panel()
	%PlayerMenu.close_menu()
	%WarehousePanel.close_panel()
	%MedicalStationPanel.close_panel()
	%MaterialBalances.visible = true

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
