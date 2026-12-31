## 展示远征战斗结果和战利品入库后的返回重试，并上报按钮意图。
## 不修改世界、战斗或场景状态。
class_name ExpeditionResultUI
extends CanvasLayer

const InkStyle = preload("res://UI/InkTextStyle.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")

signal victory_confirmed
signal restart_requested
signal extraction_return_retry_pressed

@export var victory_panel: Control
@export var game_over_panel: Control
@export var confirm_button: Button
@export var restart_button: Button
@export var extraction_retry_panel: Control
@export var extraction_retry_button: Button


# 校验场景引用并连接结果按钮。
func _ready() -> void:
	assert(victory_panel != null and game_over_panel != null, "ExpeditionResultUI: 缺少结果面板。")
	assert(confirm_button != null and restart_button != null, "ExpeditionResultUI: 缺少结果按钮。")
	assert(extraction_retry_panel != null and extraction_retry_button != null, "ExpeditionResultUI: 缺少撤离重试面板或按钮。")
	victory_panel.hide()
	game_over_panel.hide()
	extraction_retry_panel.hide()
	confirm_button.pressed.connect(_on_confirm_pressed)
	restart_button.pressed.connect(_on_restart_pressed)
	extraction_retry_button.pressed.connect(extraction_return_retry_pressed.emit)
	InkStyle.apply_button(confirm_button, &"action")
	InkStyle.apply_button(restart_button, &"action")
	InkStyle.apply_button(extraction_retry_button, &"action")
	BrassSkin.apply_button(confirm_button)
	BrassSkin.apply_button(restart_button)
	BrassSkin.apply_button(extraction_retry_button)
	if victory_panel is ColorRect:
		BrassSkin.tint_dimmer(victory_panel as ColorRect)
	if game_over_panel is ColorRect:
		BrassSkin.tint_dimmer(game_over_panel as ColorRect)
	if extraction_retry_panel is ColorRect:
		BrassSkin.tint_dimmer(extraction_retry_panel as ColorRect)
	var v_inner := victory_panel.get_node_or_null("CenterContainer/PanelContainer") as Control if victory_panel != null else null
	var g_inner := game_over_panel.get_node_or_null("CenterContainer/PanelContainer") as Control if game_over_panel != null else null
	var r_inner := extraction_retry_panel.get_node_or_null("Center/Panel") as Control if extraction_retry_panel != null else null
	if v_inner != null:
		BrassSkin.apply_panel(v_inner, BrassSkin.PANEL_VARIANT_STANDARD)
	if g_inner != null:
		BrassSkin.apply_panel(g_inner, BrassSkin.PANEL_VARIANT_STANDARD)
	if r_inner != null:
		BrassSkin.apply_panel(r_inner, BrassSkin.PANEL_VARIANT_STANDARD)


# 展示对应结果，并将键盘焦点交给唯一操作按钮。
func show_result(is_player_victory: bool, progress: Dictionary = {}) -> void:
	%VictoryProgress.visible = is_player_victory and not progress.is_empty()
	if %VictoryProgress.visible:
		var detail := "撤离进度  %d / %d" % [progress.earned, progress.required]
		if progress.unlocked:
			detail = "升降梯已解锁" if progress.just_unlocked else "可使用升降梯撤离"
		%VictoryProgress.text = "获得魂  +%d\n%s" % [progress.reward, detail]
	extraction_retry_panel.hide()
	_clear_game_over_status()
	victory_panel.visible = is_player_victory
	game_over_panel.visible = not is_player_victory
	if is_player_victory:
		confirm_button.grab_focus()
	else:
		restart_button.grab_focus()
	BrassSkin.refresh_button(confirm_button)
	BrassSkin.refresh_button(restart_button)


# 结果处理成功后隐藏面板。
func hide_result() -> void:
	_clear_game_over_status()
	victory_panel.hide()
	game_over_panel.hide()
	extraction_retry_panel.hide()


# 战利品已入账，只提供返回基地的重试按钮。
func show_extraction_return_retry() -> void:
	show_return_retry("战利品已入库", "暂时无法切换场景，请重试返回基地。")


# 已提交终局共用返回重试面板，仅替换标题与说明，不触发任何保存。
func show_return_retry(title_text: String, message_text: String) -> void:
	hide_result()
	var title_label := extraction_retry_panel.get_node_or_null("Center/Panel/Content/Title") as Label
	var message_label := extraction_retry_panel.get_node_or_null("Center/Panel/Content/Message") as Label
	if title_label != null:
		title_label.text = title_text
	if message_label != null:
		message_label.text = message_text
	extraction_retry_panel.show()
	extraction_retry_button.grab_focus()
	BrassSkin.refresh_button(extraction_retry_button)


# 死亡损失保存失败时保留失败面板并显示可重试原因。
func show_death_return_status(message_text: String) -> void:
	hide_result()
	game_over_panel.show()
	var status_label := game_over_panel.get_node_or_null("CenterContainer/PanelContainer/VBoxContainer/StatusLabel") as Label
	if status_label != null:
		status_label.text = message_text
		status_label.show()
	restart_button.disabled = false
	InkStyle.refresh_button_style(restart_button)
	BrassSkin.refresh_button(restart_button)
	restart_button.grab_focus()


func _clear_game_over_status() -> void:
	var status_label := game_over_panel.get_node_or_null("CenterContainer/PanelContainer/VBoxContainer/StatusLabel") as Label
	if status_label != null:
		status_label.text = ""
		status_label.hide()


# 将胜利确认上报给 ExpeditionManager。
func _on_confirm_pressed() -> void:
	victory_confirmed.emit()


# 沿用现有信号接口，上报失败后的返回基地确认。
func _on_restart_pressed() -> void:
	restart_requested.emit()
