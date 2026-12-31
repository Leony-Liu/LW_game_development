## 基地武器架面板：左侧装备/架位列表与换装入口，右侧嵌入共享双牌组编辑器。
## 只持有展示快照副本与本地选中/会话状态，不访问 PlayerProfile、Manager 或 PlayerLoadoutSystem。
extends Control

const RackContracts = preload("res://PlayerLoadoutSystem/weapon_rack_contracts.gd")
const WeaponRackSnapshot = RackContracts.WeaponRackSnapshot
const WeaponInfoView = RackContracts.WeaponInfoView
const InkStyle = preload("res://UI/InkTextStyle.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")
const INK_STROKE = preload("res://Arts/UI/Ink/InkStroke.svg")
const INK_LINE = preload("res://Arts/UI/Ink/InkLine.svg")

const TEXT_BRIGHT := Color(1.0, 1.0, 1.0, 1.0)
const BADGE_GOLD := Color(1.0, 0.80, 0.36, 1.0)
const MUTED_TEXT := Color(0.66, 0.65, 0.61, 1.0)
const STATUS_COLOR := Color(1.0, 0.84, 0.62, 1.0)

signal close_requested
signal weapon_selected(weapon_uid: String)
signal equip_requested(target_weapon_uid: String)
signal transfer_requested(weapon_uid: String, source_id: String, card_uid: String)

var _snapshot: WeaponRackSnapshot = null
var _selected_uid: String = ""
var _deck_session_uid: String = ""
var _deck_session_open: bool = false
var _ui_session_id: int = 0
var _status_text: String = ""
var _weapon_group := ButtonGroup.new()
var _row_buttons: Dictionary = {}
var _bare_style := StyleBoxEmpty.new()
var _disabled_style := StyleBoxFlat.new()

# 检查面板全部必需控件与嵌入编辑器卡牌场景配置。
func validate_configuration() -> bool:
	for node_name in [
		"Title", "CapacityLabel", "CloseButton", "OwnedSummaryLabel", "EquippedList",
		"WeaponScroll", "RackList", "EquipButton", "StatusLabel", "DeckEditor", "EmptyStateLabel"
	]:
		if get_node_or_null("%" + node_name) == null:
			return false
	return %DeckEditor.card_scene != null and %DeckEditor.has_method("open_embedded_edit")

# 连接固定按钮与内嵌编辑器意图信号；行按钮在每次构建时绑定新会话回调。
func _ready() -> void:
	%CloseButton.pressed.connect(close_requested.emit)
	%EquipButton.pressed.connect(_on_equip_pressed)
	%DeckEditor.transfer_requested.connect(_on_deck_transfer_requested)
	InkStyle.apply_button(%CloseButton, &"button")
	InkStyle.apply_button(%EquipButton, &"action")
	_disabled_style.bg_color = Color(0.16, 0.16, 0.15, 0.95)
	_disabled_style.set_corner_radius_all(4)
	%EquipButton.add_theme_stylebox_override("disabled", _disabled_style)
	BrassSkin.apply_button(%CloseButton)
	BrassSkin.apply_button(%EquipButton)
	BrassSkin.apply_panel(get_node("Window") as Control, BrassSkin.PANEL_VARIANT_STANDARD)
	BrassSkin.apply_panel(get_node("Window/Margin/Content/Body/LeftPanel") as Control, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.tint_dimmer(get_node("Dimmer") as ColorRect)
	%StatusLabel.add_theme_color_override("font_color", STATUS_COLOR)
	%DeckEditor.set_embedded_mode(true)
	hide()

# 打开新界面会话并默认选中当前装备武器（或由调用方明确给定的 selected_weapon）。
func open_panel(snapshot: WeaponRackSnapshot, selected_weapon: WeaponInstance = null) -> void:
	_clear_session_state()
	_ui_session_id += 1
	_snapshot = snapshot
	_selected_uid = _initial_selected_uid(snapshot, selected_weapon)
	var initial_copy: WeaponInstance = selected_weapon if (selected_weapon != null and selected_weapon.unique_id == _selected_uid) else null
	_apply_display(initial_copy)
	show()

# 用协调者提供的最新快照与当前选中武器副本刷新；不修改任何正式数据。
func refresh_panel(snapshot: WeaponRackSnapshot, selected_weapon: WeaponInstance = null) -> void:
	_snapshot = snapshot
	if not _contains_weapon(_snapshot, _selected_uid):
		_selected_uid = _fallback_selected_uid(_snapshot)
	var matching_copy: WeaponInstance = selected_weapon if (selected_weapon != null and selected_weapon.unique_id == _selected_uid) else null
	_apply_display(matching_copy)

# 清理当前选中、行控件、拖拽会话与旧界面引用，不发出关闭或业务信号。
func close_panel() -> void:
	_ui_session_id += 1
	_clear_session_state()
	hide()

# 显示业务层返回的成功或失败原因；固定底部状态栏不产生重复文字。
func show_status(message: String) -> void:
	_status_text = message
	_apply_status_text()

# 供协调者读取当前界面选中武器 UID（仅显示用途）。
func get_selected_weapon_uid() -> String:
	return _selected_uid

# 当前内嵌编辑器会话编号，供测试核对旧会话失效。
func get_editor_session_id() -> int:
	return %DeckEditor.session_id

# 清空会话级本地引用并关闭嵌入编辑器会话。
func _clear_session_state() -> void:
	_snapshot = null
	_selected_uid = ""
	_deck_session_uid = ""
	_deck_session_open = false
	_status_text = ""
	_row_buttons.clear()
	_weapon_group = ButtonGroup.new()
	_clear_children(%EquippedList)
	_clear_children(%RackList)
	if is_node_ready():
		%DeckEditor.close_editor()
		%DeckEditor.hide()
		%EmptyStateLabel.hide()
		%StatusLabel.text = ""

# 计算本次打开的初始选中武器 UID：优先当前装备，缺失时回退第一把架上武器。
func _initial_selected_uid(snapshot: WeaponRackSnapshot, selected_weapon: WeaponInstance) -> String:
	if selected_weapon != null and _contains_weapon(snapshot, selected_weapon.unique_id):
		return selected_weapon.unique_id
	return _fallback_selected_uid(snapshot)

# 默认回退顺序：当前装备 -> 第一把架上武器 -> 空字符串。
func _fallback_selected_uid(snapshot: WeaponRackSnapshot) -> String:
	if snapshot == null:
		return ""
	if not snapshot.current_weapon_uid.is_empty() and _contains_weapon(snapshot, snapshot.current_weapon_uid):
		return snapshot.current_weapon_uid
	for info in snapshot.rack_weapons:
		if info != null and not info.weapon_uid.is_empty():
			return info.weapon_uid
	return ""

# 判断快照中是否存在指定实例 UID 的武器。
func _contains_weapon(snapshot: WeaponRackSnapshot, weapon_uid_value: String) -> bool:
	if snapshot == null or weapon_uid_value.is_empty():
		return false
	return snapshot.find_weapon_info(weapon_uid_value) != null

# 按当前快照与选中武器副本统一重绘列表、容量、按钮与右栏编辑器。
func _apply_display(selected_weapon_copy: WeaponInstance) -> void:
	_render_capacity_and_rows()
	var selected_info: WeaponInfoView = _snapshot.find_weapon_info(_selected_uid) if _snapshot != null else null
	_render_equip_button(selected_info)
	_render_right_deck(selected_info, selected_weapon_copy)
	_apply_status_text()

# 渲染架位用量与左右列表；空位占位不计入任何业务数量。
func _render_capacity_and_rows() -> void:
	_clear_children(%EquippedList)
	_clear_children(%RackList)
	_row_buttons.clear()
	if _snapshot == null:
		%CapacityLabel.text = "架位 --/--"
		%OwnedSummaryLabel.text = "持有武器：读取失败"
		_add_placeholder_label(%EquippedList, "（武器架不可用）")
		return
	%CapacityLabel.text = "架位 %d/%d" % [_snapshot.rack_used, _snapshot.rack_capacity]
	%OwnedSummaryLabel.text = "持有武器：%d / %d 把" % [_snapshot.total_owned, _snapshot.max_owned]

	if _snapshot.equipped_weapon != null:
		_add_weapon_row(%EquippedList, _snapshot.equipped_weapon)
	else:
		_add_placeholder_label(%EquippedList, "（当前无装备武器）")

	for info in _snapshot.rack_weapons:
		if info != null:
			_add_weapon_row(%RackList, info)
	var empty_slots: int = maxi(0, _snapshot.rack_capacity - _snapshot.rack_weapons.size())
	for slot_index in empty_slots:
		_add_empty_slot_row(%RackList, slot_index + 1)

# 创建单行武器按钮：白墨笔触反显表示当前选中，右侧文字标识「已装备」。
func _add_weapon_row(parent: VBoxContainer, info: WeaponInfoView) -> void:
	var uid_value := info.weapon_uid
	var row := Button.new()
	row.name = ("EquippedRow_" if info.is_equipped else "RackRow_") + uid_value.left(8)
	row.custom_minimum_size = Vector2(0, 56)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.toggle_mode = true
	row.button_group = _weapon_group
	row.focus_mode = Control.FOCUS_NONE
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.set_meta("weapon_uid", uid_value)
	row.tooltip_text = "实战 %d/%d  ·  备用 %d" % [info.combat_count, info.combat_capacity, info.reserve_count]
	for style_name in ["normal", "pressed", "hover", "focus", "hover_pressed", "disabled"]:
		row.add_theme_stylebox_override(style_name, _bare_style)

	var selection := TextureRect.new()
	selection.name = "SelectionInk"
	selection.set_anchors_preset(Control.PRESET_FULL_RECT)
	selection.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selection.texture = INK_STROKE
	selection.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	selection.stretch_mode = TextureRect.STRETCH_SCALE
	selection.visible = false
	row.add_child(selection)

	var line := TextureRect.new()
	line.name = "HoverInk"
	line.anchor_top = 1.0
	line.anchor_bottom = 1.0
	line.anchor_right = 1.0
	line.offset_top = -2.0
	line.offset_bottom = 3.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.texture = INK_LINE
	line.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	line.modulate.a = 0.0
	row.add_child(line)
	BrassSkin.apply_selection(selection, line)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)

	var content := HBoxContainer.new()
	content.name = "Content"
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 8)
	margin.add_child(content)

	var name_label := Label.new()
	name_label.name = "NameLabel"
	name_label.text = info.display_label
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_font_size_override("font_size", 21)
	InkStyle.apply_label(name_label, &"body")
	content.add_child(name_label)

	var state_label := Label.new()
	state_label.name = "StateLabel"
	state_label.text = "已装备" if info.is_equipped else ""
	state_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	state_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	state_label.add_theme_font_size_override("font_size", 18)
	InkStyle.apply_label(state_label, &"body")
	content.add_child(state_label)

	row.add_child(margin)
	row.pressed.connect(_on_row_pressed.bind(uid_value))
	row.mouse_entered.connect(_style_row.bind(row))
	row.mouse_exited.connect(_style_row.bind(row))
	parent.add_child(row)
	row.set_pressed_no_signal(uid_value == _selected_uid)
	_style_row(row)
	_row_buttons[uid_value] = row

# 空架位提示行，不可点击、不参与选中组。
func _add_empty_slot_row(parent: VBoxContainer, slot_number: int) -> void:
	var margin := MarginContainer.new()
	margin.name = "EmptySlot_%d" % slot_number
	margin.custom_minimum_size = Vector2(0, 48)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 6)
	var label := Label.new()
	label.text = "空位"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 20)
	InkStyle.apply_label(label, &"body")
	label.add_theme_color_override("font_color", MUTED_TEXT)
	margin.add_child(label)
	parent.add_child(margin)

# 列表内文字占位项。
func _add_placeholder_label(parent: VBoxContainer, text_value: String) -> void:
	var label := Label.new()
	label.text = text_value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.custom_minimum_size = Vector2(0, 44)
	label.add_theme_font_size_override("font_size", 20)
	InkStyle.apply_label(label, &"body")
	label.add_theme_color_override("font_color", MUTED_TEXT)
	parent.add_child(label)

# 同步单行的白墨反显、悬停墨线与文字颜色。
func _style_row(row: Button) -> void:
	if row == null or not is_instance_valid(row) or not row.is_inside_tree():
		return
	var selected := row.button_pressed
	(row.get_node("SelectionInk") as Control).visible = selected
	(row.get_node("HoverInk") as TextureRect).modulate.a = 1.0 if row.is_hovered() and not selected else 0.0
	var name_label: Label = row.get_node("Margin/Content/NameLabel")
	var state_label: Label = row.get_node("Margin/Content/StateLabel")
	InkStyle.set_inverse_text(name_label, selected, TEXT_BRIGHT)
	InkStyle.set_inverse_text(state_label, selected, BADGE_GOLD)

# 装备按钮状态：已装备禁用并显示「已装备」；未装备可点或按业务门禁禁用。
func _render_equip_button(selected_info: WeaponInfoView) -> void:
	if selected_info != null and selected_info.is_equipped:
		%EquipButton.text = "已装备"
		%EquipButton.disabled = true
	else:
		%EquipButton.text = "装备所选武器"
		%EquipButton.disabled = selected_info == null or _snapshot == null or not _snapshot.can_equip
	InkStyle.refresh_button_style(%EquipButton)
	BrassSkin.refresh_button(%EquipButton)

# 右侧嵌入编辑器：有选中武器副本时打开/刷新，无武器时显示诚实空状态与后续获取途径说明。
func _render_right_deck(selected_info: WeaponInfoView, selected_weapon_copy: WeaponInstance) -> void:
	if selected_info == null or _selected_uid.is_empty():
		_close_deck_session()
		%DeckEditor.hide()
		%EmptyStateLabel.show()
		if _snapshot == null:
			%EmptyStateLabel.text = "武器架数据不可用。\n请关闭武器架后重试。"
		elif _snapshot.total_owned == 0:
			%EmptyStateLabel.text = "当前没有持有武器。\n独立装备位与武器架均为空，不会自动补发武器。\n后续可在基地商店免费领取武器；当前商店尚未接入，暂无法在此领取。"
		else:
			%EmptyStateLabel.text = "未选中可查看的武器。"
		return
	if selected_weapon_copy != null and selected_weapon_copy.unique_id == _selected_uid:
		%EmptyStateLabel.hide()
		%DeckEditor.show()
		if _deck_session_uid != _selected_uid or not _deck_session_open:
			%DeckEditor.open_embedded_edit(selected_weapon_copy, selected_info.display_label)
			_deck_session_uid = _selected_uid
			_deck_session_open = true
		else:
			%DeckEditor.refresh_embedded(selected_weapon_copy, selected_info.display_label)
		return
	# 协调者尚未送达匹配副本时不伪造牌组，保留已打开的同武器会话或提示读取中。
	if _deck_session_open and _deck_session_uid == _selected_uid and %DeckEditor.visible:
		return
	_close_deck_session()
	%EmptyStateLabel.text = "正在读取所选武器数据..."
	%EmptyStateLabel.show()

# 关闭并复位嵌入编辑器会话引用。
func _close_deck_session() -> void:
	_deck_session_uid = ""
	_deck_session_open = false
	%DeckEditor.close_editor()

# 底部唯一状态栏显示本次操作结果；未手动写消息时显示当前业务禁止换装原因。
func _apply_status_text() -> void:
	if not is_node_ready():
		return
	var text_value := _status_text
	var selected_info: WeaponInfoView = _snapshot.find_weapon_info(_selected_uid) if _snapshot != null else null
	if text_value.is_empty() and selected_info != null and selected_info.combat_count == 0:
		text_value = "实战牌组为空；新出征前请至少放入 1 张实战牌。"
	if text_value.is_empty() and _snapshot != null and not _snapshot.can_equip and _snapshot.block_reason != "":
		text_value = _snapshot.block_reason
	%StatusLabel.text = text_value

# 行点击仅上报选择意图，不触发换装或保存。
func _on_row_pressed(weapon_uid_value: String) -> void:
	if _snapshot == null or not _contains_weapon(_snapshot, weapon_uid_value):
		return
	_selected_uid = weapon_uid_value
	_refresh_row_selection_states()
	weapon_selected.emit(weapon_uid_value)

# 本地高亮立即与 _selected_uid 对齐（协调者随后以快照刷新右侧牌组）。
func _refresh_row_selection_states() -> void:
	for key in _row_buttons:
		var row: Button = _row_buttons[key]
		if row != null and is_instance_valid(row):
			row.set_pressed_no_signal(String(key) == _selected_uid)
			_style_row(row)

# 装备按钮点击只上报目标 UID，由 Base 走正式 Entry 复核并保存。
func _on_equip_pressed() -> void:
	if _snapshot == null or _selected_uid.is_empty() or %EquipButton.disabled:
		return
	var info := _snapshot.find_weapon_info(_selected_uid)
	if info == null or info.is_equipped:
		return
	equip_requested.emit(_selected_uid)

# 内嵌编辑器转发移牌意图：必须属于当前内嵌会话对应的选中武器。
func _on_deck_transfer_requested(source_id: String, card_uid: String) -> void:
	if _snapshot == null or _selected_uid.is_empty() or not %DeckEditor.visible:
		return
	if _deck_session_uid != _selected_uid:
		return
	if source_id not in ["combat_deck", "reserve_deck"]:
		return
	transfer_requested.emit(_selected_uid, source_id, card_uid)

# 移除旧动态行节点并立即脱离父节点，防止当帧重复点击。
func _clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
