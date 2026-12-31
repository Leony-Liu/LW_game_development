## 将 BattleManager 的显示快照绘制为战斗界面。
## 只更新本场景控件，不持有玩法状态或查询其他系统。
class_name CombatHUD
extends Control

const QUICK_SLOT_COUNT := 4
const CombatUILayoutType = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatUILayout.gd")
const InkStyle = preload("res://UI/InkTextStyle.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")
const BrassVisual = preload("res://UI/InkBrass/ink_brass_visual.gd")
const TextFormatter = preload("res://Scripts/CardData/CardTextFormatter.gd")

@export_group("Player Status")
@export var player_hp_bar: ProgressBar
@export var player_hp_label: Label
@export var resource_values_label: Label
@export var action_point_pips: Control
@export var action_point_value_label: Label
@export var action_point_title_label: Label
@export var recovery_bar: ProgressBar
@export var action_point_preview_label: Label
@export_range(0.2, 10.0, 0.1) var ap_feedback_duration: float = 1.6
@export_group("Enemy Status")
@export var enemy_hp_bar: TextureProgressBar
@export var enemy_hp_label: Label
@export var intent_row: HBoxContainer
@export var intent_template: Panel
@export_group("Actions")
@export var draw_button: Button
@export var discard_button: Button
@export var advance_button: Button
@export_group("Intent Preview")
@export var intent_tooltip: PanelContainer
@export var intent_tooltip_label: Label
@export_range(1.0, 1.3, 0.01) var intent_preview_scale: float = 1.12
@export_range(0.0, 0.3, 0.01) var intent_preview_duration: float = 0.12
@export_group("Quick Slots")
@export var quick_slot_bar: Control
@export var slot_tooltip: PanelContainer
@export var slot_tooltip_label: Label
@export_group("Layout")
@export var player_information: Control
@export var health_panel: Control
@export var enemy_health_group: Control

signal draw_requested
signal discard_mode_toggle_requested
signal advance_requested
signal consumable_slot_requested(slot_index: int)

var _input_allowed: bool = false
var _discard_mode_active: bool = false
var _hovered_intent: Panel = null
var _hovered_action_id: int = -1
var _mouse_viewport_position: Vector2 = Vector2.INF
var _last_mouse_position: Vector2 = Vector2.INF
var _preview_action_ids: Array[int] = []
var _slot_styles: Dictionary = {}
var _slot_flash_tweens: Dictionary = {}
var _slot_tooltip_texts: Array[String] = ["", "", "", ""]
var _hovered_slot_index: int = -1
var _layout_baseline: Dictionary = {}
var _applied_layout: CombatUILayoutType = null
var _layout_baseline_ready: bool = false
var _last_snapshot: Dictionary = {}
var _ap_filled_style: StyleBoxFlat = null
var _ap_empty_style: StyleBoxFlat = null
var _ap_feedback_text: String = ""
var _ap_feedback_serial: int = 0
var _player_hp_visual: BrassVisual = null
var _recovery_visual: BrassVisual = null
var _slot_visuals: Array = []
var _last_health_visual_target: String = ""
var _health_visual_initialized: bool = false
var _ink_brass_installed: bool = false
var _enemy_hp_stroke_mat: ShaderMaterial = null
var _enemy_hp_orig_material: Material = null
var _enemy_hp_buf_tween: Tween = null
var _enemy_hp_prog_target: float = -1.0
var _health_immediate_reset: bool = false
var _last_player_hp_max: float = -1.0
var _enemy_hp_buf_prop: float = 0.0:
	set(v):
		_enemy_hp_buf_prop = v
		if is_instance_valid(_enemy_hp_fill):
			_enemy_hp_fill.set_instance_shader_parameter("buffered_progress", v)

@onready var _enemy_hp_fill: TextureRect = get_node_or_null("%EnemyHealthFill")

# 校验场景引用，未收到快照时显示编辑器占位值。
func _ready() -> void:
	if not validate_configuration():
		return
	_ensure_ap_styles()
	enemy_hp_bar.changed.connect(_update_enemy_hp_fill)
	enemy_hp_bar.value_changed.connect(_update_enemy_hp_fill.unbind(1))
	_update_enemy_hp_fill()
	draw_button.pressed.connect(draw_requested.emit)
	discard_button.pressed.connect(discard_mode_toggle_requested.emit)
	advance_button.pressed.connect(advance_requested.emit)
	InkStyle.apply_button(draw_button, &"action")
	InkStyle.apply_button(discard_button, &"action")
	InkStyle.apply_button(advance_button, &"action")
	_update_action_button_labels()
	_update_ap_static_labels()
	_sync_ap_pips(5, 5)
	for i in range(QUICK_SLOT_COUNT):
		var slot_button := quick_slot_bar.get_child(i) as Button
		slot_button.focus_mode = Control.FOCUS_NONE
		if not slot_button.pressed.is_connected(_on_quick_slot_pressed.bind(i)):
			slot_button.pressed.connect(_on_quick_slot_pressed.bind(i))
		if not slot_button.mouse_entered.is_connected(_on_quick_slot_hover.bind(i, true)):
			slot_button.mouse_entered.connect(_on_quick_slot_hover.bind(i, true))
		if not slot_button.mouse_exited.is_connected(_on_quick_slot_hover.bind(i, false)):
			slot_button.mouse_exited.connect(_on_quick_slot_hover.bind(i, false))
	intent_tooltip.resized.connect(_position_intent_tooltip)
	if slot_tooltip != null and not slot_tooltip.resized.is_connected(_position_slot_tooltip):
		slot_tooltip.resized.connect(_position_slot_tooltip)
	_capture_layout_baseline()
	if _layout_baseline_ready:
		_applied_layout = get_layout_defaults()
		_sync_button_wrappers()
		for button: Button in [draw_button, discard_button, advance_button]:
			if not button.minimum_size_changed.is_connected(_sync_button_wrappers):
				button.minimum_size_changed.connect(_sync_button_wrappers)
		if not resized.is_connected(_on_layout_resized):
			resized.connect(_on_layout_resized)
	_install_ink_brass_visuals()
	visibility_changed.connect(_on_hud_visibility_changed)
	set_process(false)
	_update_buttons()


# 必需控件缺失时阻止依赖此界面继续启动。
func validate_configuration() -> bool:
	if player_hp_bar == null or player_hp_label == null or resource_values_label == null or action_point_pips == null:
		push_error("[CombatHUD] 玩家状态控件引用缺失。")
		return false
	if action_point_value_label == null or action_point_title_label == null or recovery_bar == null or action_point_preview_label == null:
		push_error("[CombatHUD] 行动力数值、标题、恢复条或预览控件引用缺失。")
		return false
	if enemy_hp_bar == null or enemy_hp_label == null or _enemy_hp_fill == null or not _enemy_hp_fill.material is ShaderMaterial:
		push_error("[CombatHUD] 敌人血量控件引用缺失。")
		return false
	if intent_row == null or intent_template == null:
		push_error("[CombatHUD] 敌方行动图标控件引用缺失。")
		return false
	if draw_button == null or discard_button == null or advance_button == null:
		push_error("[CombatHUD] 战斗按钮引用缺失。")
		return false
	if intent_tooltip == null or intent_tooltip_label == null:
		push_error("[CombatHUD] 敌方行动提示框引用缺失。")
		return false
	if quick_slot_bar == null or quick_slot_bar.get_child_count() != QUICK_SLOT_COUNT:
		push_error("[CombatHUD] 战斗快捷栏容器或槽位数量缺失。")
		return false
	for i in range(QUICK_SLOT_COUNT):
		var slot_button := quick_slot_bar.get_child(i) as Button
		if not _has_slot_nodes(slot_button):
			push_error("[CombatHUD] 战斗快捷槽 %d 控件不完整。" % (i + 1))
			return false
	if slot_tooltip == null or slot_tooltip_label == null:
		push_error("[CombatHUD] 战斗快捷栏提示框引用缺失。")
		return false
	return true


# 在初始化后捕获一次原始布局基准；已捕获后绝不覆盖，避免把调整结果当默认值。
func _capture_layout_baseline() -> bool:
	if _layout_baseline_ready:
		return true
	_layout_baseline.clear()
	if not _has_layout_nodes():
		return false
	var controls := {
		"player_information": player_information,
		"health_panel": health_panel,
		"player_hp_text": player_hp_label,
		"enemy_health_group": enemy_health_group,
		"enemy_hp_text": enemy_hp_label,
		"action_point_pips": action_point_pips,
		"action_point_value_label": action_point_value_label,
		"action_point_preview_label": action_point_preview_label,
		"recovery_bar": recovery_bar,
		"intent_row": intent_row,
		"intent_template": intent_template,
		"quickbar": quick_slot_bar,
		"draw_button": draw_button,
		"discard_button": discard_button,
		"advance_button": advance_button,
		"intent_tooltip": intent_tooltip,
		"intent_tooltip_label": intent_tooltip_label,
		"slot_tooltip": slot_tooltip,
		"slot_tooltip_label": slot_tooltip_label,
	}
	for key: String in controls:
		_layout_baseline[key] = _capture_node_baseline(controls[key])
	for pair in [["ap_sep", action_point_pips], ["intent_sep", intent_row], ["quickbar_sep", quick_slot_bar]]:
		var c: Control = pair[1]
		_layout_baseline[pair[0]] = {
			"has_override": c.has_theme_constant_override("separation"),
			"value": c.get_theme_constant("separation"),
		}
	_layout_baseline_ready = true
	return true


func _capture_node_baseline(node: Control) -> Dictionary:
	return {
		"anchor_left": node.anchor_left, "anchor_top": node.anchor_top,
		"anchor_right": node.anchor_right, "anchor_bottom": node.anchor_bottom,
		"offset_left": node.offset_left, "offset_top": node.offset_top,
		"offset_right": node.offset_right, "offset_bottom": node.offset_bottom,
		"position": node.position, "size": node.size,
		"scale": node.scale, "pivot": node.pivot_offset,
		"min_size": node.custom_minimum_size,
	}


func _has_layout_nodes() -> bool:
	if not is_inside_tree():
		return false
	for node: Control in [
		player_information, health_panel, player_hp_label, enemy_health_group, enemy_hp_label,
		action_point_pips, action_point_value_label, action_point_preview_label, recovery_bar,
		intent_row, intent_template, quick_slot_bar,
		draw_button, discard_button, advance_button,
		intent_tooltip, intent_tooltip_label, slot_tooltip, slot_tooltip_label,
	]:
		if not is_instance_valid(node):
			return false
	return quick_slot_bar.get_child_count() == QUICK_SLOT_COUNT


# 返回 HUD 负责的原始默认布局参数（不含手牌字段，由 BattleManager 合并）。
func get_layout_defaults() -> CombatUILayoutType:
	if not _layout_baseline_ready:
		return null
	var layout := CombatUILayoutType.new()
	layout.action_points_gap = float(_layout_baseline.ap_sep.value)
	var bar_base: Dictionary = _layout_baseline.recovery_bar
	layout.recovery_bar_width = maxf(float((bar_base.min_size as Vector2).x), float(bar_base.offset_right) - float(bar_base.offset_left))
	layout.recovery_bar_height = maxf(float((bar_base.min_size as Vector2).y), float(bar_base.offset_bottom) - float(bar_base.offset_top))
	layout.intent_gap = float(_layout_baseline.intent_sep.value)
	layout.quickbar_gap = float(_layout_baseline.quickbar_sep.value)
	layout.intent_tip_width = float(_layout_baseline.intent_tooltip.min_size.x)
	layout.slot_tip_width = float(_layout_baseline.slot_tooltip.min_size.x)
	return layout


# 返回当前已应用的 HUD 布局独立副本，供失败回滚与重放使用。
func get_applied_layout() -> CombatUILayoutType:
	if _applied_layout != null:
		return _applied_layout.duplicate_layout()
	return get_layout_defaults()


func is_layout_baseline_ready() -> bool:
	return _layout_baseline_ready


# 静默校验布局快照、调试构建、HUD 目标节点与组件状态。
func can_apply_layout(layout: CombatUILayoutType) -> bool:
	if not OS.is_debug_build() or layout == null or not layout.is_valid():
		return false
	if not _layout_baseline_ready or not _has_layout_nodes():
		return false
	return true


# 全量校验通过后按固定分组应用 HUD 布局；始终基于原始基准计算不累加。
func apply_layout(layout: CombatUILayoutType) -> bool:
	if not can_apply_layout(layout):
		return false
	_apply_player_layout(layout)
	_applied_layout = layout.duplicate_layout()
	_apply_resource_layout(layout)
	_apply_enemy_layout(layout)
	_apply_intent_layout(layout)
	_apply_action_layout(layout)
	_apply_quickbar_layout(layout)
	_apply_tooltip_layout(layout)
	return true


# 对自由布局 Control 恢复基准锚点并写入基准偏移+偏移量、基准缩放×倍率与稳定缩放中心。
func _apply_control_layout(control: Control, baseline: Dictionary, offset: Vector2, mult: float, pivot_mode: String = "center") -> void:
	if control == null or baseline.is_empty():
		return
	control.anchor_left = float(baseline.anchor_left)
	control.anchor_top = float(baseline.anchor_top)
	control.anchor_right = float(baseline.anchor_right)
	control.anchor_bottom = float(baseline.anchor_bottom)
	control.offset_left = float(baseline.offset_left) + offset.x
	control.offset_right = float(baseline.offset_right) + offset.x
	control.offset_top = float(baseline.offset_top) + offset.y
	control.offset_bottom = float(baseline.offset_bottom) + offset.y
	control.scale = (baseline.scale as Vector2) * mult
	var current_size := control.size
	if current_size == Vector2.ZERO:
		current_size = baseline.size
	if pivot_mode == "bottom_center":
		control.pivot_offset = Vector2(current_size.x * 0.5, current_size.y)
	else:
		control.pivot_offset = current_size * 0.5


func _apply_player_layout(layout: CombatUILayoutType) -> void:
	_apply_control_layout(player_information, _layout_baseline.player_information, Vector2(layout.player_group_x, layout.player_group_y), layout.player_group_scale, "bottom_center")
	_apply_control_layout(health_panel, _layout_baseline.health_panel, Vector2(layout.player_hp_x, layout.player_hp_y), layout.player_hp_scale, "center")
	_apply_control_layout(player_hp_label, _layout_baseline.player_hp_text, Vector2(layout.player_hp_text_x, layout.player_hp_text_y), 1.0, "center")


func _apply_resource_layout(layout: CombatUILayoutType) -> void:
	_apply_control_layout(action_point_pips, _layout_baseline.action_point_pips, Vector2(layout.action_points_x, layout.action_points_y), 1.0, "center")
	_apply_separation(action_point_pips, _layout_baseline.ap_sep, layout.action_points_gap)
	_apply_control_layout(recovery_bar, _layout_baseline.recovery_bar, Vector2.ZERO, 1.0, "center")
	_fit_action_point_pips(layout)


# 在普通 Control 容器内按基准可用宽度左对齐排布槽位，并让数值、预览与恢复条跟随实际菱形行位置。
func _fit_action_point_pips(layout: CombatUILayoutType) -> void:
	if not is_instance_valid(action_point_pips) or layout == null:
		return
	var count := 0
	for child in action_point_pips.get_children():
		if child is Control and (child as Control).visible:
			count += 1
	var max_w := 600.0
	var avail_h := 32.0
	if _layout_baseline.has("action_point_pips"):
		var b: Dictionary = _layout_baseline.action_point_pips
		max_w = maxf(60.0, float(b.offset_right) - float(b.offset_left))
		avail_h = maxf(24.0, float(b.offset_bottom) - float(b.offset_top))
		action_point_pips.scale = b.scale as Vector2
	var gap := maxf(0.0, float(layout.action_points_gap))
	var natural_w := maxf(1.0, float(count) * 22.0 + float(maxi(0, count - 1)) * gap)
	var total_scale := maxf(0.01, minf(float(layout.action_points_scale), max_w / natural_w))
	var row_w := natural_w * total_scale if count > 0 else 0.0
	var slot_y := maxf(0.0, (avail_h - 24.0 * total_scale) * 0.5)
	var vis_idx := 0
	for child in action_point_pips.get_children():
		if child is Control and (child as Control).visible:
			var slot := child as Control
			slot.custom_minimum_size = Vector2.ZERO
			slot.pivot_offset = Vector2.ZERO
			slot.scale = Vector2.ONE
			slot.size = Vector2(22, 24)
			slot.position = Vector2(float(vis_idx) * (22.0 + gap) * total_scale, slot_y)
			slot.scale = Vector2.ONE * total_scale
			vis_idx += 1
	action_point_pips.size = Vector2(row_w, avail_h)
	action_point_pips.pivot_offset = Vector2(row_w * 0.5, avail_h * 0.5)
	_position_ap_companions(layout, row_w, avail_h)


# 数值紧跟菱形右缘、预览文本紧跟数值、恢复条居中于菱形行正下方，避免固定宽间距造成的重叠或脱节。
func _position_ap_companions(layout: CombatUILayoutType, row_w: float, row_h: float) -> void:
	if is_instance_valid(action_point_value_label):
		action_point_value_label.position = Vector2(action_point_pips.position.x + row_w + 16.0, action_point_pips.position.y)
		action_point_value_label.size = Vector2(96.0, row_h)
	if is_instance_valid(action_point_preview_label):
		var preview_x := action_point_pips.position.x + row_w + 126.0 if is_instance_valid(action_point_value_label) else action_point_pips.position.x + row_w + 16.0
		action_point_preview_label.position = Vector2(preview_x, action_point_pips.position.y)
		action_point_preview_label.size = Vector2(360.0, row_h)
	if is_instance_valid(recovery_bar):
		var bar_w := clampf(float(layout.recovery_bar_width), 40.0, 1200.0)
		var bar_h := clampf(float(layout.recovery_bar_height), 2.0, 40.0)
		var bar_left := action_point_pips.position.x + (row_w - bar_w) * 0.5 + float(layout.recovery_bar_x)
		var bar_top := action_point_pips.position.y + row_h + 6.0 + float(layout.recovery_bar_y)
		recovery_bar.position = Vector2(bar_left, bar_top)
		recovery_bar.custom_minimum_size = Vector2(bar_w, bar_h)
		recovery_bar.size = Vector2(bar_w, bar_h)


func _apply_separation(control: Control, sep_baseline: Dictionary, gap_value: float) -> void:
	if not is_instance_valid(control) or sep_baseline.is_empty():
		return
	var default_gap := float(sep_baseline.value)
	if is_equal_approx(gap_value, default_gap):
		if bool(sep_baseline.has_override):
			control.add_theme_constant_override("separation", int(default_gap))
		else:
			control.remove_theme_constant_override("separation")
	else:
		control.add_theme_constant_override("separation", int(roundf(gap_value)))


func _apply_enemy_layout(layout: CombatUILayoutType) -> void:
	_apply_control_layout(enemy_health_group, _layout_baseline.enemy_health_group, Vector2(layout.enemy_hp_x, layout.enemy_hp_y), layout.enemy_hp_scale, "center")
	_apply_control_layout(enemy_hp_label, _layout_baseline.enemy_hp_text, Vector2(layout.enemy_hp_text_x, layout.enemy_hp_text_y), 1.0, "center")


func _apply_intent_layout(layout: CombatUILayoutType) -> void:
	_apply_control_layout(intent_row, _layout_baseline.intent_row, Vector2(layout.intent_x, layout.intent_y), 1.0, "center")
	_apply_separation(intent_row, _layout_baseline.intent_sep, layout.intent_gap)
	var template_min: Vector2 = (_layout_baseline.intent_template.min_size as Vector2) * layout.intent_scale
	intent_template.custom_minimum_size = template_min
	_apply_intent_icons_size(layout.intent_scale)
	intent_template.pivot_offset = template_min * 0.5


func _apply_intent_icons_size(icon_scale: float) -> void:
	if not is_instance_valid(intent_row) or not _layout_baseline_ready:
		return
	var base_min: Vector2 = _layout_baseline.intent_template.min_size
	for child in intent_row.get_children():
		if child is Control:
			var icon := child as Control
			icon.custom_minimum_size = base_min * icon_scale
			icon.pivot_offset = icon.custom_minimum_size * 0.5


func _apply_action_layout(layout: CombatUILayoutType) -> void:
	_sync_button_wrappers()
	_apply_control_layout(draw_button, _layout_baseline.draw_button, Vector2(layout.draw_x, layout.draw_y), layout.draw_scale, "center")
	_apply_control_layout(discard_button, _layout_baseline.discard_button, Vector2(layout.discard_x, layout.discard_y), layout.discard_scale, "center")
	_apply_control_layout(advance_button, _layout_baseline.advance_button, Vector2(layout.advance_x, layout.advance_y), layout.advance_scale, "center")


# 让包装节点承担按钮真实最小尺寸占位，防止按钮最小尺寸变化时被挤压或裁切。
func _sync_button_wrappers() -> void:
	for button: Button in [draw_button, discard_button, advance_button]:
		if is_instance_valid(button):
			var wrapper := button.get_parent() as Control
			if wrapper != null:
				wrapper.custom_minimum_size = button.get_combined_minimum_size()


func _apply_quickbar_layout(layout: CombatUILayoutType) -> void:
	_apply_control_layout(quick_slot_bar, _layout_baseline.quickbar, Vector2(layout.quickbar_x, layout.quickbar_y), layout.quickbar_scale, "center")
	_apply_separation(quick_slot_bar, _layout_baseline.quickbar_sep, layout.quickbar_gap)


func _apply_tooltip_layout(layout: CombatUILayoutType) -> void:
	_apply_tooltip_width(intent_tooltip, intent_tooltip_label, _layout_baseline.intent_tooltip, _layout_baseline.intent_tooltip_label, layout.intent_tip_width)
	_apply_tooltip_width(slot_tooltip, slot_tooltip_label, _layout_baseline.slot_tooltip, _layout_baseline.slot_tooltip_label, layout.slot_tip_width)
	if intent_tooltip.visible:
		_position_intent_tooltip()
	if slot_tooltip.visible:
		_position_slot_tooltip()


# 同步调整外层 PanelContainer、内部 Label 可用宽度并触发布局与换行高度重算。
func _apply_tooltip_width(panel: PanelContainer, label: Label, panel_base: Dictionary, label_base: Dictionary, width: float) -> void:
	if panel == null or label == null:
		return
	panel.custom_minimum_size = Vector2(width, (panel_base.min_size as Vector2).y)
	var label_width := maxf(1.0, (label_base.min_size as Vector2).x + (width - (panel_base.min_size as Vector2).x))
	label.custom_minimum_size = Vector2(label_width, (label_base.min_size as Vector2).y)
	if panel.visible:
		panel.reset_size()


func _on_layout_resized() -> void:
	if _layout_baseline_ready and _applied_layout != null:
		apply_layout(_applied_layout)


# 读取快照显示值，仅绘制本场景控件，不访问任何战斗实体或管理器。
func display_state(snapshot: Dictionary) -> void:
	if not validate_configuration():
		return
	if not snapshot.has_all(["player", "enemies", "piles", "current_time", "future_actions", "preview_action_ids", "scheduled_actions", "input_allowed", "is_advancing", "has_pending_action", "battle_ended"]):
		push_error("[CombatHUD] 显示快照缺少必需字段。")
		return
	_last_snapshot = snapshot.duplicate()
	_update_ap_static_labels()
	_update_action_button_labels()
	var player: Dictionary = snapshot.player
	var enemies: Array = snapshot.enemies
	_input_allowed = bool(snapshot.input_allowed)
	_update_buttons()
	if bool(snapshot.battle_ended):
		hide_intent_tooltip()
	if player.is_empty():
		player_hp_bar.max_value = 1.0
		player_hp_bar.value = 0.0
		player_hp_label.text = "—"
	else:
		player_hp_bar.max_value = maxf(float(player.max_hp), 1.0)
		player_hp_bar.value = clampf(float(player.hp), 0.0, player_hp_bar.max_value)
		player_hp_label.text = "%s/%s" % [_format_number(player.hp), _format_number(player.max_hp)]
	_render_action_points(snapshot)
	if enemies.is_empty():
		enemy_hp_label.text = "—/—"
		enemy_hp_bar.max_value = 1.0
		enemy_hp_bar.value = 0.0
	else:
		var enemy: Dictionary = enemies[0]
		enemy_hp_label.text = "%s/%s" % [_format_number(enemy.hp), _format_number(enemy.max_hp)]
		enemy_hp_bar.max_value = maxf(float(enemy.max_hp), 1.0)
		enemy_hp_bar.value = clampf(float(enemy.hp), 0.0, enemy_hp_bar.max_value)
	_refresh_intents(snapshot.future_actions, enemies)
	_set_intent_preview(snapshot.preview_action_ids)
	var hp_full := not player.is_empty() and float(player.get("hp", 0.0)) >= float(player.get("max_hp", 0.0))
	_display_quick_slots(snapshot.get("quick_slots", []), bool(snapshot.get("consumable_window_open", false)), hp_full)
	_sync_health_visuals(snapshot)


# 将敌人血量比例写入共享 stroke_hp 实例参数并提供 0.25 秒骨白损失缓冲，不写共享材质。
func _update_enemy_hp_fill() -> void:
	if not is_instance_valid(_enemy_hp_fill):
		return
	if _enemy_hp_stroke_mat != null and _enemy_hp_fill.material == _enemy_hp_stroke_mat:
		var ratio := clampf(enemy_hp_bar.ratio if enemy_hp_bar != null else 0.0, 0.0, 1.0)
		_enemy_hp_fill.set_instance_shader_parameter("control_size", _enemy_hp_fill.size)
		_enemy_hp_fill.set_instance_shader_parameter("progress", ratio)
		var raw_buf: Variant = _enemy_hp_fill.get_instance_shader_parameter("buffered_progress")
		var cur_buf := float(raw_buf) if (raw_buf is float or raw_buf is int) else ratio
		if _health_immediate_reset or _enemy_hp_prog_target < 0.0 or ratio >= cur_buf - 0.0001:
			if _enemy_hp_buf_tween != null and _enemy_hp_buf_tween.is_valid():
				_enemy_hp_buf_tween.kill()
			_enemy_hp_buf_tween = null
			_enemy_hp_buf_prop = ratio
		elif not is_equal_approx(ratio, _enemy_hp_prog_target):
			if _enemy_hp_buf_tween != null and _enemy_hp_buf_tween.is_valid():
				_enemy_hp_buf_tween.kill()
			_enemy_hp_buf_tween = null
			if is_inside_tree():
				_enemy_hp_buf_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				_enemy_hp_buf_tween.tween_property(self, "_enemy_hp_buf_prop", ratio, 0.25)
			else:
				_enemy_hp_buf_prop = ratio
		_enemy_hp_prog_target = ratio
		return
	if _enemy_hp_fill.material is ShaderMaterial and _enemy_hp_fill.material == _enemy_hp_orig_material:
		(_enemy_hp_fill.material as ShaderMaterial).set_shader_parameter("health_ratio", enemy_hp_bar.ratio)


# 只保存按钮的呈现状态；弃牌模式由手牌视图持有。
func set_discard_mode(active: bool) -> void:
	_discard_mode_active = active
	if active:
		clear_intent_preview()
	_update_buttons()


# 弃牌模式期间只保留弃牌按钮可用。
func _update_buttons() -> void:
	if draw_button == null or discard_button == null or advance_button == null:
		return
	draw_button.disabled = not _input_allowed or _discard_mode_active
	discard_button.disabled = not _input_allowed
	advance_button.disabled = not _input_allowed or _discard_mode_active
	InkStyle.refresh_button_style(draw_button)
	InkStyle.refresh_button_style(discard_button)
	InkStyle.refresh_button_style(advance_button)
	BrassSkin.refresh_button(draw_button)
	BrassSkin.refresh_button(discard_button)
	BrassSkin.refresh_button(advance_button)


# 查询当前菱形实心/空心状态数组副本（true 为实心已拥有，false 为低亮度空心），供只读验证。
func get_action_point_pip_states() -> Array:
	var states: Array = []
	if not is_instance_valid(action_point_pips):
		return states
	for child in action_point_pips.get_children():
		if child is Control and child.visible:
			states.append(bool(child.get_meta("filled", false)))
	return states


# 查询当前 AP 区域预览/状态标签文本。
func get_action_point_preview_text() -> String:
	return action_point_preview_label.text if is_instance_valid(action_point_preview_label) else ""


# 显示短暂明确的行动力不足提示（暗红色低干扰白墨，自动按真实时间消退且不刷屏）。
func show_ap_feedback(text: String) -> void:
	_ap_feedback_text = text
	_ap_feedback_serial += 1
	var serial := _ap_feedback_serial
	if not _last_snapshot.is_empty():
		_render_action_points(_last_snapshot)
	elif is_instance_valid(action_point_preview_label):
		action_point_preview_label.text = text
		action_point_preview_label.add_theme_color_override("font_color", Color(1.0, 0.52, 0.46))
	if is_inside_tree():
		get_tree().create_timer(ap_feedback_duration, true, false, true).timeout.connect(_on_ap_feedback_timeout.bind(serial))


# 立即清除行动力不足提示并使在途计时回调失效。
func clear_ap_feedback() -> void:
	_ap_feedback_serial += 1
	_ap_feedback_text = ""
	if is_instance_valid(action_point_preview_label) and not _last_snapshot.is_empty():
		_render_action_points(_last_snapshot)


func _on_ap_feedback_timeout(serial: int) -> void:
	if serial != _ap_feedback_serial:
		return
	_ap_feedback_text = ""
	if is_instance_valid(action_point_preview_label) and not _last_snapshot.is_empty():
		_render_action_points(_last_snapshot)


# 语言切换时重绘本地化标签与当前快照文本，不创建或修改玩法状态。
func _notification(what: int) -> void:
	if what != NOTIFICATION_TRANSLATION_CHANGED or not is_node_ready() or not validate_configuration():
		return
	_update_action_button_labels()
	_update_ap_static_labels()
	if not _last_snapshot.is_empty():
		_render_action_points(_last_snapshot)


func _ctext(key: String, fallback_zh: String, params: Dictionary = {}) -> String:
	var text := String(TranslationServer.translate(StringName(key)))
	if text.is_empty() or text == key:
		text = fallback_zh
	return TextFormatter.format_template(text, params)


func _update_action_button_labels() -> void:
	if not is_instance_valid(draw_button) or not is_instance_valid(discard_button) or not is_instance_valid(advance_button):
		return
	var draw_text := _ctext("combat.action.draw", "补牌")
	var discard_text := _ctext("combat.action.discard", "弃牌")
	var wait_text := _ctext("combat.action.wait", "等待")
	if draw_button.text != draw_text:
		draw_button.text = draw_text
	if discard_button.text != discard_text:
		discard_button.text = discard_text
	if advance_button.text != wait_text:
		advance_button.text = wait_text
	_sync_button_wrappers()


func _update_ap_static_labels() -> void:
	if is_instance_valid(action_point_title_label):
		var title := _ctext("combat.ap.name", "行动力")
		if action_point_title_label.text != title:
			action_point_title_label.text = title


# 确保实心骨白暗金边/空心黑墨暗金边两种菱形样式各只创建一次并原地更新色值。
func _ensure_ap_styles() -> void:
	if _ap_filled_style == null:
		_ap_filled_style = StyleBoxFlat.new()
	if _ap_empty_style == null:
		_ap_empty_style = StyleBoxFlat.new()
	_ap_filled_style.bg_color = Color(0.894118, 0.913725, 0.847059, 1.0)
	_ap_filled_style.border_color = BrassSkin.BRASS
	_ap_filled_style.set_border_width_all(1)
	_ap_filled_style.set_corner_radius_all(0)
	_ap_empty_style.bg_color = Color(0.031373, 0.039216, 0.047059, 0.78)
	_ap_empty_style.border_color = Color(BrassSkin.BRASS.r, BrassSkin.BRASS.g, BrassSkin.BRASS.b, 0.45)
	_ap_empty_style.set_border_width_all(1)
	_ap_empty_style.set_corner_radius_all(0)


# 维护与最大 AP 一致数量的几何菱形节点（旋转 45 度 Panel），立即增删使子节点数精确对应。
func _sync_ap_pips(current: float, maximum: float) -> void:
	if not is_instance_valid(action_point_pips):
		return
	_ensure_ap_styles()
	var total := maxi(0, int(roundf(maximum)))
	var cur := clampi(int(roundf(current)), 0, total)
	while action_point_pips.get_child_count() > total:
		var extra := action_point_pips.get_child(action_point_pips.get_child_count() - 1)
		action_point_pips.remove_child(extra)
		extra.queue_free()
	while action_point_pips.get_child_count() < total:
		var slot := _create_ap_pip_slot(action_point_pips.get_child_count() + 1)
		action_point_pips.add_child(slot)
	for index in range(total):
		var slot := action_point_pips.get_child(index) as Control
		if slot == null:
			continue
		slot.visible = true
		slot.custom_minimum_size = Vector2.ZERO
		slot.set_meta("filled", index < cur)
		slot.set_meta("pip_index", index)
		slot.modulate = Color(1, 1, 1, 1.0) if index < cur else Color(1, 1, 1, 0.85)
		var diamond := slot.get_node_or_null("Diamond") as Panel
		if diamond == null:
			diamond = _make_ap_diamond_panel()
			slot.add_child(diamond)
		diamond.add_theme_stylebox_override("panel", _ap_filled_style if index < cur else _ap_empty_style)
		diamond.pivot_offset = Vector2(7, 7)
	var layout := _applied_layout if _applied_layout != null else get_layout_defaults()
	_fit_action_point_pips(layout)


func _create_ap_pip_slot(index: int) -> Control:
	var slot := Control.new()
	slot.name = "Pip%d" % index
	slot.custom_minimum_size = Vector2.ZERO
	slot.size = Vector2(22, 24)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(_make_ap_diamond_panel())
	return slot


func _make_ap_diamond_panel() -> Panel:
	var diamond := Panel.new()
	diamond.name = "Diamond"
	diamond.anchor_left = 0.5
	diamond.anchor_top = 0.5
	diamond.anchor_right = 0.5
	diamond.anchor_bottom = 0.5
	diamond.offset_left = -7.0
	diamond.offset_top = -7.0
	diamond.offset_right = 7.0
	diamond.offset_bottom = 7.0
	diamond.rotation_degrees = 45.0
	diamond.pivot_offset = Vector2(7, 7)
	diamond.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return diamond


# 根据 AP 快照与悬停预览字典绘制菱形、数值、恢复进度条与预览文本；满额或恢复量为 0 时隐藏并清空恢复条。
func _render_action_points(snap: Dictionary) -> void:
	var player: Dictionary = snap.get("player", {})
	var player_empty := player.is_empty()
	var battle_ended := bool(snap.get("battle_ended", false))
	var ap: Dictionary = snap.get("action_points", {})
	var cur := maxi(0, int(roundf(float(ap.get("current", 0)))))
	var mx := maxi(0, int(roundf(float(ap.get("max", 0)))))
	var progress := maxf(0.0, float(ap.get("progress", 0.0)))
	var interval := maxf(0.0, float(ap.get("interval", 0)))
	var amount := maxf(0.0, float(ap.get("amount", 0)))
	if player_empty:
		_sync_ap_pips(0, 0)
	else:
		# 非战斗隐藏态（如探索初始化前 AP 属性尚未注册）仍保留默认 5 槽位供布局基准使用
		var display_max = mx if mx > 0 else 5
		_sync_ap_pips(cur, display_max)
		action_point_value_label.text = "%d / %d" % [cur, mx]
	if player_empty:
		action_point_value_label.text = "—"

	var is_full := mx > 0 and cur >= mx
	var show_bar := (not player_empty) and (not battle_ended) and mx > 0 and not is_full and amount > 0.0 and interval > 0.0
	if show_bar:
		recovery_bar.max_value = interval
		recovery_bar.value = clampf(progress, 0.0, interval)
		recovery_bar.show()
	else:
		recovery_bar.hide()
		recovery_bar.value = 0.0

	var preview: Dictionary = snap.get("ap_preview", {})
	var text := ""
	var insufficient := false
	if not _ap_feedback_text.is_empty():
		text = _ap_feedback_text
		insufficient = true
	elif bool(preview.get("active", false)) and not player_empty and not battle_ended:
		if not bool(preview.get("can_afford", true)):
			insufficient = true
			text = _ctext("combat.ap.preview_insufficient", "行动力不足 · 需 {cost}", {"cost": int(preview.get("cost", 0))})
		else:
			text = _ctext("combat.ap.preview_compact", "{current} -> {remaining}  [-{paid}/+{restored}]", {
				"current": int(preview.get("current_ap", cur)),
				"remaining": int(preview.get("remaining", cur)),
				"paid": int(preview.get("paid", 0)),
				"restored": int(preview.get("restored", 0)),
			})
		resource_values_label.text = _ctext("combat.ap.hover_detail", "费用 {cost} · 恢复 +{restored} · 余 {remaining}/{maximum}", {
			"cost": int(preview.get("cost", 0)),
			"restored": int(preview.get("restored", 0)),
			"remaining": int(preview.get("remaining", cur)),
			"maximum": int(preview.get("max_ap", mx)),
		})
	else:
		if player_empty:
			text = ""
		elif is_full:
			text = _ctext("combat.ap.progress_full", "行动力已满")
		elif amount <= 0.0 or interval <= 0.0:
			text = _ctext("combat.ap.progress_disabled", "自然恢复未启用")
		else:
			text = _ctext("combat.ap.progress_line", "恢复 {progress} / {interval}", {"progress": _format_number(progress), "interval": int(roundf(interval))})

	if not (bool(preview.get("active", false)) and not player_empty and not battle_ended):
		resource_values_label.text = _ctext("combat.ap.summary", "行动力 {current}/{maximum}", {"current": cur, "maximum": mx}) if not player_empty else "—"

	if action_point_preview_label.text != text:
		action_point_preview_label.text = text
	if insufficient:
		action_point_preview_label.add_theme_color_override("font_color", Color(1.0, 0.52, 0.46))
	else:
		action_point_preview_label.remove_theme_color_override("font_color")


# 仅显示血条对应敌人在现有未来窗口内的行动，并保留每个行动实例的身份。
func _refresh_intents(future_actions: Array, enemies: Array) -> void:
	var visible_actions: Array[Dictionary] = []
	if not enemies.is_empty():
		var enemy: Dictionary = enemies[0]
		if float(enemy.hp) > 0.0:
			for entry in future_actions:
				if entry is Dictionary and entry.get("source_id", "") == enemy.entity_id:
					visible_actions.append(entry)
	var existing: Dictionary = {}
	for child in intent_row.get_children():
		existing[child.get_meta("action_instance_id", -1)] = child
	for index in range(visible_actions.size()):
		var action: Dictionary = visible_actions[index]
		if not action.has_all(["action_instance_id", "source_id", "action_name", "trigger_time"]):
			push_error("[CombatHUD] 敌方行动快照缺少必需字段。")
			continue
		var identity: int = int(action.action_instance_id)
		var icon: Panel = existing.get(identity) as Panel
		if icon == null:
			icon = intent_template.duplicate() as Panel
			icon.show()
			intent_row.add_child(icon)
			icon.pivot_offset = icon.custom_minimum_size * 0.5
			icon.mouse_entered.connect(_on_intent_mouse_entered.bind(icon))
			icon.mouse_exited.connect(_on_intent_mouse_exited.bind(icon))
			icon.modulate = Color(1.0, 1.0, 1.0, 1.0)
			BrassSkin.apply_panel(icon, BrassSkin.PANEL_VARIANT_SECONDARY)
		icon.set_meta("action_instance_id", identity)
		icon.set_meta("action_display", action.duplicate())
		intent_row.move_child(icon, index)
		existing.erase(identity)
	_apply_intent_icons_size(_applied_layout.intent_scale if _applied_layout != null else 1.0)
	for icon in existing.values():
		_stop_intent_scale_tween(icon)
		if icon == _hovered_intent:
			hide_intent_tooltip()
		intent_row.remove_child(icon)
		icon.queue_free()
	if _hovered_intent != null:
		if not is_instance_valid(_hovered_intent) or _hovered_intent.get_meta("action_instance_id", -1) != _hovered_action_id:
			hide_intent_tooltip()
		else:
			_show_intent_data(_hovered_intent.get_meta("action_display", {}))


# 只按行动实例身份缩放已有图标，不改变容器布局或行动数据。
func _set_intent_preview(action_ids: Array) -> void:
	_preview_action_ids.clear()
	for identity in action_ids:
		_preview_action_ids.append(int(identity))
	for icon in intent_row.get_children():
		var active := _preview_action_ids.has(int(icon.get_meta("action_instance_id", -1)))
		if bool(icon.get_meta("preview_active", false)) == active:
			continue
		icon.set_meta("preview_active", active)
		_stop_intent_scale_tween(icon)
		var target := Vector2.ONE * (intent_preview_scale if active else 1.0)
		if intent_preview_duration <= 0.0:
			icon.scale = target
		else:
			var tween := icon.create_tween()
			icon.set_meta("preview_tween", tween)
			tween.tween_property(icon, "scale", target, intent_preview_duration)


# 图标切换状态或移除前停止旧动画。
func _stop_intent_scale_tween(icon: Control) -> void:
	if not icon.has_meta("preview_tween"):
		return
	var tween := icon.get_meta("preview_tween") as Tween
	if tween != null and tween.is_running():
		tween.kill()
	icon.remove_meta("preview_tween")


# 输入锁、弃牌模式与战斗关闭时立即清空全部高亮身份。
func clear_intent_preview() -> void:
	_set_intent_preview([])


# 进入行动方块时只读取该节点保存的显示快照。
func _on_intent_mouse_entered(icon: Panel) -> void:
	if not is_visible_in_tree() or not is_instance_valid(icon):
		return
	var action: Dictionary = icon.get_meta("action_display", {})
	if not action.has_all(["action_instance_id", "action_name", "trigger_time", "relative_time"]):
		hide_intent_tooltip()
		return
	_hovered_intent = icon
	_hovered_action_id = int(action.action_instance_id)
	_show_intent_data(action)


# 只允许当前图标的离开事件关闭提示，避免相邻图标交接时误关。
func _on_intent_mouse_exited(icon: Panel) -> void:
	if icon == _hovered_intent:
		hide_intent_tooltip()


# 记录视口输入坐标，供悬停提示和逐帧有效性检查共用。
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_viewport_position = event.position


# 从明确的快照字段组装简短文本，不展示内部实例标识。
func _show_intent_data(action: Dictionary) -> void:
	if action.is_empty() or not action.has_all(["action_instance_id", "trigger_time", "relative_time"]):
		hide_intent_tooltip()
		return
	var action_name := String(action.get("action_name", "")).strip_edges()
	var lines: PackedStringArray = [action_name if not action_name.is_empty() else "未命名行动"]
	var action_type := String(action.get("action_type", ""))
	if not action_type.is_empty():
		var type_name: String = {"attack": "攻击", "buff": "增益", "skill": "技能"}.get(action_type, action_type)
		lines.append("类型：%s" % type_name)
	lines.append("触发：T=%d（剩余 %d）" % [int(action.trigger_time), int(action.relative_time)])
	if action.has("base_damage"):
		lines.append("基础伤害：%s" % _format_number(float(action.base_damage)))
	if action.has("shield_gain"):
		lines.append("护盾增加：%s" % _format_number(float(action.shield_gain)))
	intent_tooltip_label.text = "\n".join(lines)
	intent_tooltip.show()
	intent_tooltip.reset_size()
	set_process(true)
	_last_mouse_position = Vector2.INF
	_position_intent_tooltip.call_deferred()


# 控件位于 CanvasLayer 内，将视口鼠标位置转到 HUD 局部坐标并翻转越界方向。
func _position_intent_tooltip() -> void:
	if not intent_tooltip.visible or not is_visible_in_tree():
		return
	var viewport_rect := get_viewport().get_visible_rect()
	var inverse := get_global_transform_with_canvas().affine_inverse()
	var mouse_viewport := _mouse_viewport_position
	if mouse_viewport == Vector2.INF:
		mouse_viewport = get_viewport().get_mouse_position()
	var mouse_local := inverse * mouse_viewport
	var offset := inverse * (mouse_viewport + Vector2(16.0, 20.0)) - mouse_local
	var left_top := inverse * viewport_rect.position
	var right_bottom := inverse * viewport_rect.end
	var tip_size := intent_tooltip.size
	var target := mouse_local + offset
	if target.x + tip_size.x > right_bottom.x:
		target.x = mouse_local.x - offset.x - tip_size.x
	if target.y + tip_size.y > right_bottom.y:
		target.y = mouse_local.y - offset.y - tip_size.y
	if _applied_layout != null:
		target += Vector2(_applied_layout.intent_tip_x, _applied_layout.intent_tip_y)
	target.x = clampf(target.x, left_top.x, maxf(left_top.x, right_bottom.x - tip_size.x))
	target.y = clampf(target.y, left_top.y, maxf(left_top.y, right_bottom.y - tip_size.y))
	intent_tooltip.position = target
	_last_mouse_position = mouse_viewport


# 提示可见时才跟踪鼠标，并防止图标或战斗界面失效后残留。
func _process(_delta: float) -> void:
	if _hovered_intent == null or not is_instance_valid(_hovered_intent) or not is_visible_in_tree():
		hide_intent_tooltip()
		return
	var mouse_viewport := _mouse_viewport_position
	if mouse_viewport == Vector2.INF:
		mouse_viewport = get_viewport().get_mouse_position()
	var local_mouse := _hovered_intent.get_global_transform_with_canvas().affine_inverse() * mouse_viewport
	if not Rect2(Vector2.ZERO, _hovered_intent.size).has_point(local_mouse):
		hide_intent_tooltip()
		return
	if mouse_viewport != _last_mouse_position:
		_position_intent_tooltip()


# 隐藏时同步清理图标身份和逐帧跟踪。
func hide_intent_tooltip() -> void:
	_hovered_intent = null
	_hovered_action_id = -1
	intent_tooltip.hide()
	set_process(false)


func _on_hud_visibility_changed() -> void:
	if not is_visible_in_tree():
		hide_intent_tooltip()
		clear_intent_preview()
		clear_ap_feedback()
		_hovered_slot_index = -1
		if slot_tooltip != null:
			slot_tooltip.hide()
		for i in range(QUICK_SLOT_COUNT):
			_stop_slot_flash(i)
			var slot_button := _get_slot_button(i)
			if slot_button == null:
				continue
			var hover_ink := slot_button.get_node_or_null("HoverInk") as CanvasItem
			if hover_ink != null:
				hover_ink.visible = false
			var flash := slot_button.get_node_or_null("FlashOverlay") as ColorRect
			if flash != null:
				flash.modulate.a = 0.0
		_reset_ink_brass_visuals()


# 整数省略小数位，其余显示一位小数。
func _format_number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return "%.1f" % value


# 校验单个战斗槽按钮的固定子节点完整，供启动依赖检查使用。
func _has_slot_nodes(button: Button) -> bool:
	if button == null:
		return false
	for path in [
		"BaseBox", "Margin/Row/IconBox", "Margin/Row/IconBox/IconTexture",
		"Margin/Row/IconBox/IconPlaceholder", "Margin/Row/TextCol/TopRow/KeyLabel",
		"Margin/Row/TextCol/TopRow/NameLabel", "Margin/Row/TextCol/DetailLabel",
		"CooldownBar", "HoverInk", "FlashOverlay",
	]:
		if button.get_node_or_null(path) == null:
			return false
	return true


# 构建空槽、可用、冷却中、操作锁定四种白墨底框样式（惰性缓存一次）。
func _ensure_slot_styles() -> void:
	if not _slot_styles.is_empty():
		return
	_slot_styles["usable"] = _make_slot_box(Color(0.07, 0.07, 0.06, 0.88), Color(0.95, 0.94, 0.88, 0.95), 2)
	_slot_styles["cooling"] = _make_slot_box(Color(0.09, 0.08, 0.06, 0.84), Color(0.91, 0.76, 0.45, 0.92), 1)
	_slot_styles["locked"] = _make_slot_box(Color(0.05, 0.05, 0.05, 0.8), Color(0.64, 0.63, 0.58, 0.68), 1)
	_slot_styles["empty"] = _make_slot_box(Color(0.04, 0.04, 0.04, 0.56), Color(0.55, 0.54, 0.5, 0.32), 1)


func _make_slot_box(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(4)
	return box


func _get_slot_button(index: int) -> Button:
	if not is_instance_valid(quick_slot_bar) or index < 0 or index >= quick_slot_bar.get_child_count():
		return null
	return quick_slot_bar.get_child(index) as Button


# 槽按钮只上报槽位索引意图并收起当前悬停提示，不读取或修改玩法状态。
func _on_quick_slot_pressed(slot_index: int) -> void:
	_hovered_slot_index = -1
	if slot_tooltip != null:
		slot_tooltip.hide()
	consumable_slot_requested.emit(slot_index)


# 悬停切换底部细墨线与白墨提示框，移出或隐藏时清理。
func _on_quick_slot_hover(slot_index: int, entered: bool) -> void:
	var slot_button := _get_slot_button(slot_index)
	if slot_button == null:
		return
	var hover_ink := slot_button.get_node_or_null("HoverInk") as CanvasItem
	if hover_ink != null:
		hover_ink.visible = entered and is_visible_in_tree()
	if entered:
		_hovered_slot_index = slot_index
		_show_slot_tooltip(slot_index)
	elif _hovered_slot_index == slot_index:
		_hovered_slot_index = -1
		if slot_tooltip != null:
			slot_tooltip.hide()
	if slot_index >= 0 and slot_index < _slot_visuals.size():
		var sv := _slot_visuals[slot_index] as BrassVisual
		if sv != null and is_instance_valid(sv):
			sv.set_hovered(entered and is_visible_in_tree(), true)


# 按 BattleManager 下发的 4 槽展示字典更新文本、冷却覆盖与悬停提示；不改动 disabled。
func _display_quick_slots(raw_slots: Variant, window_open: bool, hp_full: bool) -> void:
	if quick_slot_bar == null or quick_slot_bar.get_child_count() != QUICK_SLOT_COUNT:
		return
	_ensure_slot_styles()
	for i in range(QUICK_SLOT_COUNT):
		var slot_button := _get_slot_button(i)
		if slot_button == null:
			continue
		var data: Dictionary = {}
		if raw_slots is Array and i < raw_slots.size() and raw_slots[i] is Dictionary:
			data = raw_slots[i]
		var has_item := bool(data.get("has_item", false)) and String(data.get("content_id", "")) != ""
		var remaining := maxi(0, int(data.get("remaining_cooldown", 0)))
		var duration := maxi(1, int(data.get("cooldown_duration", 1)))
		var heal := int(data.get("heal_amount", 0))
		var display_name := String(data.get("display_name", ""))
		if display_name.is_empty():
			display_name = "消耗品"
		var state_key := "usable"
		if not has_item:
			state_key = "empty"
		elif not window_open:
			state_key = "locked"
		elif remaining > 0:
			state_key = "cooling"

		var box := slot_button.get_node_or_null("BaseBox") as Panel
		if box != null and not _ink_brass_installed:
			box.add_theme_stylebox_override("panel", _slot_styles[state_key])
		var icon_box := slot_button.get_node_or_null("Margin/Row/IconBox") as Control
		var icon_tex := slot_button.get_node_or_null("Margin/Row/IconBox/IconTexture") as TextureRect
		var icon_ph := slot_button.get_node_or_null("Margin/Row/IconBox/IconPlaceholder") as Label
		if icon_box != null:
			icon_box.modulate.a = 1.0 if (_ink_brass_installed or has_item) else 0.55
		var tex: Texture2D = data.get("icon", null) as Texture2D
		if icon_tex != null and icon_ph != null:
			var show_icon := has_item and tex != null
			icon_tex.texture = tex if show_icon else null
			icon_tex.visible = show_icon and not _ink_brass_installed
			icon_ph.visible = not show_icon
			icon_ph.text = "针" if has_item else "—"
		var key_lbl := slot_button.get_node_or_null("Margin/Row/TextCol/TopRow/KeyLabel") as Label
		var name_lbl := slot_button.get_node_or_null("Margin/Row/TextCol/TopRow/NameLabel") as Label
		var detail_lbl := slot_button.get_node_or_null("Margin/Row/TextCol/DetailLabel") as Label
		if key_lbl != null:
			key_lbl.text = str(i + 1)
			key_lbl.add_theme_color_override("font_color", Color(0.88, 0.87, 0.82) if window_open and has_item else Color(0.68, 0.67, 0.64))
		if name_lbl != null:
			name_lbl.text = display_name if has_item else "空槽"
			var name_color := Color(0.98, 0.97, 0.91)
			match state_key:
				"cooling":
					name_color = Color(0.96, 0.9, 0.76)
				"locked":
					name_color = Color(0.82, 0.81, 0.78)
				"empty":
					name_color = Color(0.68, 0.67, 0.64)
			name_lbl.add_theme_color_override("font_color", name_color)
		var detail_text := "未装备"
		var detail_color := Color(0.56, 0.55, 0.52)
		if has_item and not window_open:
			detail_text = ("锁定 · 冷却 %d" % remaining) if remaining > 0 else "操作锁定"
			detail_color = Color(0.8, 0.79, 0.75)
		elif has_item and remaining > 0:
			detail_text = "冷却 %d 逻辑时间" % remaining
			detail_color = Color(0.96, 0.82, 0.52)
		elif has_item:
			detail_text = ("恢复 %d · 满血" % heal) if hp_full else ("恢复 %d HP" % heal)
			detail_color = Color(0.94, 0.94, 0.9)
		if detail_lbl != null:
			detail_lbl.text = detail_text
			detail_lbl.add_theme_color_override("font_color", detail_color)

		var cd_bar := slot_button.get_node_or_null("CooldownBar") as ProgressBar
		if cd_bar != null:
			var cd_total := maxi(remaining, int(data.get("cooldown_total", duration)))
			cd_bar.visible = has_item and remaining > 0
			cd_bar.modulate.a = 0.55 if not window_open else 1.0
			cd_bar.max_value = float(cd_total)
			cd_bar.value = float(remaining)
		slot_button.disabled = false
		slot_button.tooltip_text = ""
		_sync_slot_visual(i, data, window_open)
		if i < _slot_tooltip_texts.size():
			_slot_tooltip_texts[i] = _build_slot_tooltip(i, has_item, display_name, heal, duration, remaining, window_open, hp_full)
	if _hovered_slot_index >= 0 and _hovered_slot_index < QUICK_SLOT_COUNT and slot_tooltip != null and slot_tooltip.visible:
		_show_slot_tooltip(_hovered_slot_index)


# 组装含名称、恢复量、冷却时长、剩余冷却与当前状态的悬停说明。
func _build_slot_tooltip(index: int, has_item: bool, display_name: String, heal: int, duration: int, remaining: int, window_open: bool, hp_full: bool) -> String:
	if not has_item:
		return "槽位 %d：空槽\n战斗中不可装备或补充" % (index + 1)
	var state_reason := "可使用"
	if not window_open and remaining > 0:
		state_reason = "锁定且冷却中"
	elif not window_open:
		state_reason = "操作锁定"
	elif remaining > 0:
		state_reason = "冷却中"
	elif hp_full:
		state_reason = "生命值已满"
	return "\n".join(PackedStringArray([
		"槽位 %d · %s" % [index + 1, display_name],
		"恢复量：%d HP" % heal,
		"冷却时长：%d 逻辑时间" % duration,
		"剩余冷却：%d 逻辑时间" % remaining,
		"状态：%s" % state_reason,
	]))


# 返回指定槽位当前组装的悬停说明文本（只读副本字符串，供外部/测试核对）。
func get_slot_tooltip_text(slot_index: int) -> String:
	if slot_index < 0 or slot_index >= _slot_tooltip_texts.size():
		return ""
	return _slot_tooltip_texts[slot_index]


# 显示指定槽位的白墨提示框并定位在快捷栏正上方，不遮挡槽位与血条。
func _show_slot_tooltip(slot_index: int) -> void:
	if slot_tooltip == null or slot_tooltip_label == null or not is_visible_in_tree():
		return
	if slot_index < 0 or slot_index >= _slot_tooltip_texts.size():
		return
	slot_tooltip_label.text = _slot_tooltip_texts[slot_index]
	slot_tooltip.show()
	slot_tooltip.reset_size()
	_position_slot_tooltip()


func _position_slot_tooltip() -> void:
	if slot_tooltip == null or not slot_tooltip.visible or not is_instance_valid(quick_slot_bar):
		return
	var inverse := get_global_transform_with_canvas().affine_inverse()
	var bar_origin_local := inverse * quick_slot_bar.get_global_rect().position
	var target := Vector2(bar_origin_local.x, bar_origin_local.y - slot_tooltip.size.y - 10.0)
	if _applied_layout != null:
		target += Vector2(_applied_layout.slot_tip_x, _applied_layout.slot_tip_y)
	target.x = maxf(0.0, target.x)
	target.y = maxf(0.0, target.y)
	var bounds_local := inverse * get_viewport().get_visible_rect()
	target.x = minf(target.x, maxf(0.0, bounds_local.end.x - slot_tooltip.size.x))
	target.y = minf(target.y, maxf(0.0, bounds_local.end.y - slot_tooltip.size.y))
	slot_tooltip.position = target


# 播放槽位短暂覆盖闪示；纯视觉 Tween，不阻塞也不影响业务结果。
func play_consumable_feedback(slot_index: int, is_success: bool) -> void:
	if not is_visible_in_tree() or quick_slot_bar == null:
		return
	var slot_button := _get_slot_button(slot_index)
	if slot_button == null:
		return
	var flash := slot_button.get_node_or_null("FlashOverlay") as ColorRect
	if flash == null:
		return
	_stop_slot_flash(slot_index)
	flash.color = Color(BrassSkin.BONE.r, BrassSkin.BONE.g, BrassSkin.BONE.b, 0.42) if is_success else Color(BrassSkin.RUST.r, BrassSkin.RUST.g, BrassSkin.RUST.b, 0.50)
	flash.modulate.a = 1.0
	var tween := create_tween()
	_slot_flash_tweens[slot_index] = tween
	tween.tween_property(flash, "modulate:a", 0.0, 0.2)


# 停止并清理指定槽位仍在运行的闪示 Tween。
func _stop_slot_flash(slot_index: int) -> void:
	if not _slot_flash_tweens.has(slot_index):
		return
	var tween := _slot_flash_tweens[slot_index] as Tween
	_slot_flash_tweens.erase(slot_index)
	if tween != null and tween.is_running():
		tween.kill()


# 在原布局基准捕获完成后安装共享枯笔暗金表现层，不修改布局锚点与 minimum_size。
func _install_ink_brass_visuals() -> bool:
	if _ink_brass_installed:
		return true
	if not validate_configuration():
		return false
	var hp_mat := BrassSkin.load_preset(BrassSkin.PATH_STROKE_HP)
	var res_mat := BrassSkin.load_preset(BrassSkin.PATH_STROKE_RESOURCE)
	var slot_mat := BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD)
	if hp_mat == null or res_mat == null or slot_mat == null:
		push_error("[CombatHUD] 枯笔暗金共享材质缺失，保留原战斗 HUD 视觉。")
		return false

	var pv := BrassSkin.apply_progress(player_hp_bar, hp_mat, true)
	if pv == null:
		return false
	_player_hp_visual = pv
	_recovery_visual = BrassSkin.apply_progress(recovery_bar, res_mat, false)

	_enemy_hp_stroke_mat = hp_mat
	if _enemy_hp_orig_material == null:
		_enemy_hp_orig_material = _enemy_hp_fill.material
	_enemy_hp_fill.material = hp_mat
	_enemy_hp_fill.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_enemy_hp_fill.stretch_mode = TextureRect.STRETCH_SCALE
	var en_panel_art := enemy_health_group.get_node_or_null("PanelArt") as CanvasItem
	if en_panel_art != null:
		en_panel_art.visible = false
	var en_frame_art := enemy_hp_bar.get_node_or_null("FrameArt") as CanvasItem
	if en_frame_art != null:
		en_frame_art.visible = false
	if not _enemy_hp_fill.resized.is_connected(_update_enemy_hp_fill):
		_enemy_hp_fill.resized.connect(_update_enemy_hp_fill)
	_enemy_hp_prog_target = -1.0
	_update_enemy_hp_fill()

	BrassSkin.apply_button(draw_button)
	BrassSkin.apply_button(discard_button)
	BrassSkin.apply_button(advance_button)
	for b: Button in [draw_button, discard_button, advance_button]:
		var frame_art := b.get_node_or_null("FrameArt") as CanvasItem
		if frame_art != null:
			frame_art.visible = false
	_update_buttons()

	BrassSkin.apply_panel(intent_tooltip, BrassSkin.PANEL_VARIANT_TOOLTIP)
	if slot_tooltip != null:
		BrassSkin.apply_panel(slot_tooltip, BrassSkin.PANEL_VARIANT_TOOLTIP)
	_ensure_ap_styles()

	_slot_visuals.clear()
	for i in range(QUICK_SLOT_COUNT):
		var slot_button := _get_slot_button(i)
		if slot_button == null:
			continue
		var base_box := slot_button.get_node_or_null("BaseBox") as Control
		if base_box != null:
			BrassSkin.apply_panel(base_box, BrassSkin.PANEL_VARIANT_SECONDARY)
		var icon_box := slot_button.get_node_or_null("Margin/Row/IconBox") as Control
		if icon_box != null:
			BrassSkin.make_panel_transparent(icon_box)
			var sv := BrassVisual.new()
			sv.name = "InkBrassSlotVisual"
			if sv.configure(slot_mat):
				icon_box.add_child(sv, false, Node.INTERNAL_MODE_FRONT)
				sv.anchor_left = 0.0
				sv.anchor_top = 0.0
				sv.anchor_right = 1.0
				sv.anchor_bottom = 1.0
				sv.offset_left = 0.0
				sv.offset_top = 0.0
				sv.offset_right = 0.0
				sv.offset_bottom = 0.0
				sv.set_slot_visual(false, false, 0.0, false, null)
				_slot_visuals.append(sv)
		var hover_ink := slot_button.get_node_or_null("HoverInk") as TextureRect
		if hover_ink != null:
			BrassSkin.apply_divider(hover_ink, false)
		var cd_bar := slot_button.get_node_or_null("CooldownBar") as ProgressBar
		if cd_bar != null:
			BrassSkin.apply_progress(cd_bar, res_mat, false)

	_ink_brass_installed = true
	return true


# 同步玩家/敌人血条最终比例与缓冲状态；首次、换目标、最大生命变化或战斗结束立即同步。
func _sync_health_visuals(snapshot: Dictionary) -> void:
	if not _ink_brass_installed:
		return
	var player: Dictionary = snapshot.get("player", {})
	var enemies_arr: Array = snapshot.get("enemies", []) if snapshot.get("enemies", []) is Array else []
	var enemy: Dictionary = enemies_arr[0] if (not enemies_arr.is_empty() and enemies_arr[0] is Dictionary) else {}
	var e_id := str(enemy.get("entity_id", enemy.get("enemy_id", "")))
	var e_max := float(enemy.get("max_hp", enemy_hp_bar.max_value))
	var p_max := float(player.get("max_hp", player_hp_bar.max_value))
	var was_init := _health_visual_initialized
	var e_target := "%s:%s:%d" % [e_id, str(enemy.get("room_id", "")), int(e_max)]
	var battle_end := bool(snapshot.get("battle_ended", false)) or player.is_empty()
	var e_immediate := (not was_init) or e_target != _last_health_visual_target or battle_end or (not enemy.is_empty() and e_id.is_empty())
	var p_immediate := (not was_init) or int(p_max) != int(_last_player_hp_max) or battle_end

	_last_health_visual_target = e_target
	_last_player_hp_max = p_max
	_health_visual_initialized = true

	if _player_hp_visual != null and is_instance_valid(_player_hp_visual):
		_player_hp_visual.set_progress(clampf(player_hp_bar.ratio, 0.0, 1.0), not p_immediate)
	_health_immediate_reset = e_immediate
	if e_immediate:
		_enemy_hp_prog_target = -1.0
	_update_enemy_hp_fill()
	_health_immediate_reset = false


# 按当前快捷槽展示快照写入图标、锁定、冷却与选中实例参数；不查询 Timeline 或判断可用性。
func _sync_slot_visual(index: int, data: Dictionary, window_open: bool) -> void:
	if not _ink_brass_installed or index < 0 or index >= _slot_visuals.size():
		return
	var vis := _slot_visuals[index] as BrassVisual
	if vis == null or not is_instance_valid(vis):
		return
	var has_item := bool(data.get("has_item", false)) and String(data.get("content_id", "")) != ""
	var remaining := maxf(0.0, float(data.get("remaining_cooldown", 0)))
	var duration := maxf(1.0, float(data.get("cooldown_duration", 1)))
	var total := maxf(1.0, float(data.get("cooldown_total", duration)))
	var cd_ratio := clampf(remaining / total, 0.0, 1.0)
	var locked := has_item and not window_open
	var tex: Texture2D = data.get("icon", null) as Texture2D
	vis.set_slot_visual(has_item, locked, cd_ratio, false, tex)


# 清除旧战斗的视觉缓冲、悬停与临时动效，不改变业务数据。
func _reset_ink_brass_visuals() -> void:
	if _enemy_hp_buf_tween != null and _enemy_hp_buf_tween.is_valid():
		_enemy_hp_buf_tween.kill()
	_enemy_hp_buf_tween = null
	_health_visual_initialized = false
	_health_immediate_reset = false
	_enemy_hp_prog_target = -1.0
	if _player_hp_visual != null and is_instance_valid(_player_hp_visual):
		_player_hp_visual.reset_visual()
		if is_instance_valid(player_hp_bar):
			_player_hp_visual.set_progress(clampf(player_hp_bar.ratio, 0.0, 1.0), false)
	if is_instance_valid(_enemy_hp_fill):
		var r := clampf(enemy_hp_bar.ratio if is_instance_valid(enemy_hp_bar) else 0.0, 0.0, 1.0)
		_enemy_hp_fill.set_instance_shader_parameter("progress", r)
		_enemy_hp_buf_prop = r
	if _recovery_visual != null and is_instance_valid(_recovery_visual) and is_instance_valid(recovery_bar):
		_recovery_visual.reset_visual()
		_recovery_visual.set_progress(clampf(recovery_bar.ratio, 0.0, 1.0), false)
	for item: Variant in _slot_visuals:
		if item is BrassVisual and is_instance_valid(item):
			var sv := item as BrassVisual
			sv.reset_visual()
			sv.set_hovered(false, false)


# 离树时终止本次新增的表现缓冲 Tween。
func _exit_tree() -> void:
	if _enemy_hp_buf_tween != null and _enemy_hp_buf_tween.is_valid():
		_enemy_hp_buf_tween.kill()
	_enemy_hp_buf_tween = null
