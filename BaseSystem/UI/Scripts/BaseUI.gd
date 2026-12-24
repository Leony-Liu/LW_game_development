## 管理基地交互提示、远征确认、仓库/分解台、牌组编辑和玩家菜单的显示。
## 向 Base 上报用户意图，不访问玩家数据或应用流程。
extends CanvasLayer

const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")

signal expedition_confirmed
signal modal_close_requested
signal card_transfer_requested(source_id: String, uid: String)
signal dismantle_preview_requested(request: Contracts.DismantleRequest)
signal dismantle_requested(request: Contracts.DismantleRequest)

# 在 Base 接收交互前检查动态视图与仓库面板场景配置。
func validate_configuration() -> bool:
	return (
		get_node_or_null("%Prompt") != null and get_node_or_null("%ExpeditionConfirmation") != null
		and get_node_or_null("%DeckEditor") != null and %DeckEditor.card_scene != null
		and get_node_or_null("%PlayerMenu") != null and %PlayerMenu.validate_configuration()
		and get_node_or_null("%MaterialBalances") != null
		and get_node_or_null("%WarehousePanel") != null and %WarehousePanel.validate_configuration()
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

# 提示只有一个，由 Base 决定最近交互目标。
func show_prompt(message: String) -> void:
	%Prompt.text = message
	%Prompt.visible = not message.is_empty()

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

# E 已由 Base 消费；确认只由独立按钮触发。
func show_confirmation() -> void:
	show_prompt("")
	hide_modals()
	%ExpeditionConfirmation.dialog_text = "是否进入远征？"
	%ExpeditionConfirmation.popup_centered(Vector2i(440, 180))

# 打开仓库只读模式或分解台模式。
func show_warehouse(snapshot: Contracts.WarehouseSnapshot, mode: int) -> void:
	show_prompt("")
	hide_modals()
	%WarehousePanel.open_panel(snapshot, mode)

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

# 基地菜单的背包为空，武器页接收基地当前实战牌组。
func show_player_menu(cards: Array[CardInstance]) -> void:
	show_prompt("")
	hide_modals()
	%PlayerMenu.open_menu(cards, {})

# 关闭所有模态表现，控制恢复仍由 Base 负责。
func hide_modals() -> void:
	%ExpeditionConfirmation.hide()
	%DeckEditor.close_editor()
	%PlayerMenu.close_menu()
	%WarehousePanel.close_panel()

# 保存、初始化失败或超重阻止时保留确认窗口，显示具体原因。
func show_entry_failure(reason: String = "") -> void:
	%ExpeditionConfirmation.dialog_text = reason if not reason.is_empty() else "远征未启动：玩家数据或保存失败。请查看日志，修复后重试或取消。"

# 更新同一武器的现有容器显示。
func refresh_editor(weapon: WeaponInstance) -> void:
	%DeckEditor.display_weapon(weapon)

# 容量或无效请求的反馈在窗口内展示。
func show_editor_status(message: String) -> void:
	%DeckEditor.show_status(message)
