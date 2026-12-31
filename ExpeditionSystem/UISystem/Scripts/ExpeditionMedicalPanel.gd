## 远征临时医疗设施面板：展示权威快照与制作预览并提交玩家意图。
## 本地只保留临时配方、数量与反馈；不访问业务模型、钱包、房间状态或内容目录。
extends Control

const MedContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")
const MedicalSnapshot = MedContracts.MedicalFacilitySnapshot
const MedicalRecipeView = MedContracts.MedicalRecipeView
const MedicalCraftRequest = MedContracts.MedicalCraftRequest
const MedicalCraftPreview = MedContracts.MedicalCraftPreview
const MedicalOperationResult = MedContracts.MedicalOperationResult

const InkStyle = preload("res://UI/InkTextStyle.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")

signal close_requested
signal preview_requested(request: MedicalCraftRequest)
signal craft_requested(request: MedicalCraftRequest)
signal claim_requested(expected_revision: Variant)

const WARN_COLOR := Color(1.0, 0.68, 0.56)
const TEXT_BRIGHT := Color(1.0, 1.0, 1.0, 1.0)

var _snapshot: MedicalSnapshot = null
var _current_preview: MedicalCraftPreview = null
var _selected_id: StringName = &""
var _quantity: int = 1
var _submitting: bool = false
var _panel_active: bool = false
var _updating_input: bool = false
var _requesting_preview: bool = false
var _last_preview_key: String = ""
var _recipe_group := ButtonGroup.new()
var _row_buttons: Dictionary = {}
var _row_order: Array[StringName] = []


# 检查全部固定必需控件存在。
func validate_configuration() -> bool:
	for node_name in [
		"Title", "CloseButton", "HpLabel", "SoulLabel", "CarryLabel", "SupplyTextLabel", "ClaimButton",
		"RecipeList", "RecipeEmptyLabel", "DetailNameLabel", "HealLabel", "CooldownLabel", "UnitCostLabel",
		"MinusButton", "QuantitySpin", "PlusButton", "MaxButton", "MaxLabel", "TotalCostLabel",
		"CraftButton", "PreviewHintLabel", "FeedbackLabel"
	]:
		if get_node_or_null("%" + node_name) == null:
			return false
	return true


# 连接固定控件信号并接入全局 Ink 文字样式；动态配方行在创建时单独适配。
func _ready() -> void:
	hide()
	%CloseButton.pressed.connect(close_requested.emit)
	%MinusButton.pressed.connect(_on_minus_pressed)
	%PlusButton.pressed.connect(_on_plus_pressed)
	%MaxButton.pressed.connect(_on_max_pressed)
	%CraftButton.pressed.connect(_on_craft_pressed)
	%ClaimButton.pressed.connect(_on_claim_pressed)
	%QuantitySpin.value_changed.connect(_on_quantity_changed)
	var edit: LineEdit = (%QuantitySpin as SpinBox).get_line_edit()
	if edit != null:
		edit.focus_exited.connect(_on_quantity_editing_exited)
	InkStyle.apply_button(%CloseButton, &"button")
	InkStyle.apply_button(%MinusButton, &"button")
	InkStyle.apply_button(%PlusButton, &"button")
	InkStyle.apply_button(%MaxButton, &"button")
	InkStyle.apply_button(%ClaimButton, &"button")
	InkStyle.apply_button(%CraftButton, &"action")
	InkStyle.apply_spin_box(%QuantitySpin)
	BrassSkin.apply_button(%CloseButton)
	BrassSkin.apply_button(%ClaimButton)
	BrassSkin.apply_button(%MinusButton)
	BrassSkin.apply_button(%PlusButton)
	BrassSkin.apply_button(%MaxButton)
	BrassSkin.apply_button(%CraftButton)
	BrassSkin.apply_panel(get_node_or_null("Center/Window") as Control, BrassSkin.PANEL_VARIANT_STANDARD)
	BrassSkin.apply_panel(get_node_or_null("Center/Window/Margin/Content/SupplyPanel") as Control, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.apply_panel(get_node_or_null("Center/Window/Margin/Content/Body/RecipePanel") as Control, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.apply_panel(get_node_or_null("Center/Window/Margin/Content/Body/DetailPanel") as Control, BrassSkin.PANEL_VARIANT_SECONDARY)


# 协调器授予模态归属后打开面板，初始化首个有效配方并请求首次预览。
func open_panel(snapshot: MedicalSnapshot) -> bool:
	clear_context()
	if snapshot == null or not (snapshot is MedicalSnapshot) or not validate_configuration():
		return false
	_panel_active = true
	_quantity = 1
	_selected_id = &""
	_apply_snapshot(snapshot, false)
	show()
	_request_preview()
	if _selected_id == &"":
		_set_feedback("当前没有可远征制作的血针配方，仍可查看或领取免费补给。", true)
	_grab_selected_row_focus()
	return true


# 用最新权威快照刷新显示，保留仍合法的当前配方与数量并重新预览，不重抽免费内容。
func refresh(snapshot: MedicalSnapshot) -> void:
	if not _panel_active or snapshot == null or not (snapshot is MedicalSnapshot):
		return
	_apply_snapshot(snapshot, true)
	_request_preview()


# 展示一次制作或领取结果：先用最新快照与预览同步控件，再写入结果反馈避免被预览覆盖。
func show_result(result: MedicalOperationResult) -> void:
	if not _panel_active:
		return
	_submitting = false
	if result == null or not (result is MedicalOperationResult):
		_request_preview()
		_set_feedback("操作未完成：未收到有效结果数据。", true)
		return
	if result.snapshot != null:
		_apply_snapshot(result.snapshot, true)
	_request_preview()
	if result.success:
		_set_feedback(result.message if result.message != "" else "操作完成。", false)
	else:
		_set_feedback(result.error if result.error != "" else "操作失败，原数据未变更。", true)


# 清空快照、选择、反馈、动态行与焦点并隐藏面板；不发出任何意图信号。
func clear_context() -> void:
	_panel_active = false
	_submitting = false
	_snapshot = null
	_current_preview = null
	_selected_id = &""
	_quantity = 1
	_updating_input = false
	_requesting_preview = false
	_last_preview_key = ""
	if is_inside_tree():
		get_viewport().gui_release_focus()
	if not is_node_ready():
		hide()
		return
	_clear_rows()
	%HpLabel.text = ""
	%SoulLabel.text = ""
	%CarryLabel.text = ""
	%SupplyTextLabel.text = ""
	%ClaimButton.disabled = true
	%RecipeEmptyLabel.visible = false
	%DetailNameLabel.text = ""
	%HealLabel.text = ""
	%CooldownLabel.text = ""
	%UnitCostLabel.text = ""
	%MaxLabel.text = "最多可制作：0 支"
	%TotalCostLabel.text = "合计费用  0 魂"
	%PreviewHintLabel.text = ""
	%CraftButton.text = "制作"
	%CraftButton.disabled = true
	%ClaimButton.text = "领取补给"
	InkStyle.refresh_button_style(%ClaimButton)
	for btn: Button in [%ClaimButton, %CraftButton, %MinusButton, %PlusButton, %MaxButton]:
		BrassSkin.refresh_button(btn)
	_sync_spin_display(1)
	_set_feedback("", false)
	hide()


# 退出场景时释放快照引用与焦点，重复调用安全。
func _exit_tree() -> void:
	clear_context()


# 应用权威快照到固定控件、补给区与配方行，并按最新最大可制数收敛数量。
func _apply_snapshot(snapshot: MedicalSnapshot, preserve_selection: bool) -> void:
	var prev_id := _selected_id
	_snapshot = snapshot
	_last_preview_key = ""
	%HpLabel.text = "当前生命  %s / %s" % [_fmt_hp(snapshot.current_hp), _fmt_hp(snapshot.max_hp)]
	%SoulLabel.text = "持有魂  %d" % snapshot.soul_balance
	%CarryLabel.text = "携带  %d / %d" % [snapshot.carried_count, snapshot.capacity]
	_render_supply(snapshot)
	var still_valid := preserve_selection and prev_id != &"" and snapshot.get_recipe(prev_id) != null
	if not still_valid:
		_selected_id = _first_valid_recipe_id(snapshot)
		_quantity = 1
	var max_q := maxi(1, _max_for_selected())
	_quantity = clampi(_quantity, 1, max_q)
	_updating_input = true
	%QuantitySpin.min_value = 0.0
	%QuantitySpin.max_value = float(max_q)
	_updating_input = false
	_sync_spin_display(_quantity)
	_refresh_rows()
	_update_detail_static()
	_refresh_quantity_controls()


# 选取首个标记有效的配方，若无有效项则退回首个非空项，全空返回空 ID。
func _first_valid_recipe_id(snapshot: MedicalSnapshot) -> StringName:
	var fallback := &""
	for item in snapshot.recipes:
		if item == null:
			continue
		if fallback == &"":
			fallback = item.content_id
		if item.recipe_valid:
			return item.content_id
	return fallback


# 按快照免费补给状态枚举刷新文本与领取按钮可用态。
func _render_supply(snapshot: MedicalSnapshot) -> void:
	var label := snapshot.free_supply_display_name if snapshot.free_supply_display_name != "" else "免费补给"
	var count := maxi(1, snapshot.free_supply_quantity)
	%ClaimButton.text = "领取补给"
	match snapshot.free_supply_state:
		&"none":
			%SupplyTextLabel.text = snapshot.free_supply_status if snapshot.free_supply_status != "" else "此处没有免费补给"
			%ClaimButton.disabled = true
		&"claimed":
			%SupplyTextLabel.text = "%s ×%d（已领取）" % [label, count]
			%ClaimButton.disabled = true
		&"full":
			%SupplyTextLabel.text = "%s ×%d（背包已满，腾出空间后可领取）" % [label, count]
			%ClaimButton.disabled = true
		&"invalid":
			%SupplyTextLabel.text = snapshot.free_supply_status if snapshot.free_supply_status != "" else "免费补给配置异常"
			%ClaimButton.disabled = true
		_:
			var suffix := "（可免费领取）" if snapshot.free_supply_can_claim else ("（%s）" % snapshot.free_supply_status if snapshot.free_supply_status != "" else "")
			%SupplyTextLabel.text = "%s ×%d%s" % [label, count, suffix]
			%ClaimButton.disabled = not (snapshot.free_supply_can_claim and snapshot.can_operate and not _submitting)
	InkStyle.refresh_button_style(%ClaimButton)
	BrassSkin.refresh_button(%ClaimButton)


# 配方集合变化时重建行，否则原位刷新文本与选中状态。
func _refresh_rows() -> void:
	if _snapshot == null:
		return
	var expected: Array[StringName] = []
	for item in _snapshot.recipes:
		if item != null:
			expected.append(item.content_id)
	if expected != _row_order:
		_rebuild_rows()
	for item in _snapshot.recipes:
		if item == null or not _row_buttons.has(item.content_id):
			continue
		_fill_row(_row_buttons[item.content_id], item)
	%RecipeEmptyLabel.visible = _snapshot.recipes.is_empty()
	_refresh_all_row_styles()


# 按当前快照重建原生 Button 配方行并接入 Ink 按钮文字、ButtonGroup 与枯笔暗金选中底衬。
func _rebuild_rows() -> void:
	_clear_rows()
	_recipe_group = ButtonGroup.new()
	if _snapshot == null:
		return
	for item in _snapshot.recipes:
		if item == null:
			continue
		var id := item.content_id
		var row := Button.new()
		row.name = "RecipeRow_" + String(id).get_slice("/", 1)
		row.custom_minimum_size = Vector2(0, 64)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.toggle_mode = true
		row.button_group = _recipe_group
		row.focus_mode = Control.FOCUS_NONE
		row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		row.set_meta("consumable_id", id)
		row.text = item.display_name
		%RecipeList.add_child(row)
		InkStyle.apply_button(row, &"button")
		BrassSkin.apply_button(row)
		row.pressed.connect(_on_recipe_row_pressed.bind(id))
		_row_buttons[id] = row
		_row_order.append(id)


# 更新单行配方名称与魂单价文本并刷新 Ink 覆盖层。
func _fill_row(row: Button, item: MedicalRecipeView) -> void:
	row.text = ("%s  %d魂" % [item.display_name, item.unit_soul_cost]) if item.recipe_valid else ("%s  不可制作" % item.display_name)
	InkStyle.refresh_button_style(row)


# 同步各行选中反显状态并立即刷新 Ink 按钮覆盖色，不触发 pressed 信号。
func _refresh_all_row_styles() -> void:
	for id in _row_buttons:
		var row: Button = _row_buttons[id]
		if row != null and is_instance_valid(row):
			row.set_pressed_no_signal(id == _selected_id and _snapshot != null)
			InkStyle.refresh_button_style(row)
			BrassSkin.refresh_button(row)


# 立即移除动态行并清空行索引，确保同帧节点计数准确。
func _clear_rows() -> void:
	_row_order.clear()
	_row_buttons.clear()
	if not is_node_ready() or %RecipeList == null:
		return
	for child in %RecipeList.get_children():
		%RecipeList.remove_child(child)
		child.queue_free()


# 刷新右侧选中血针的静态参数文本。
func _update_detail_static() -> void:
	var item := _snapshot.get_recipe(_selected_id) if _snapshot != null else null
	if item == null:
		%DetailNameLabel.text = "无可用配方"
		%HealLabel.text = "恢复生命  —"
		%CooldownLabel.text = "冷却时间  —"
		%UnitCostLabel.text = "单支费用  —"
		return
	%DetailNameLabel.text = item.display_name
	%HealLabel.text = "恢复生命        %d HP" % item.heal_amount
	%CooldownLabel.text = "冷却时间        %d（逻辑时间）" % item.cooldown_duration
	%UnitCostLabel.text = "单支费用        %d 魂" % item.unit_soul_cost


# 只读预览回调：刷新最大可制数、合计费用、提示与按钮可用态，不触碰结果反馈或编辑中的文本。
func display_preview(preview: MedicalCraftPreview) -> void:
	if not _panel_active:
		return
	_current_preview = preview if preview is MedicalCraftPreview else null
	if _current_preview == null:
		%MaxLabel.text = "最多可制作：—"
		%TotalCostLabel.text = "合计费用  —"
		%PreviewHintLabel.text = "制作预览数据不可用。"
		%PreviewHintLabel.add_theme_color_override("font_color", WARN_COLOR)
	else:
		%MaxLabel.text = "最多可制作：%d 支" % maxi(0, _current_preview.max_craftable)
		%TotalCostLabel.text = ("合计费用  %d 魂" % _current_preview.total_soul_cost) if _current_preview.total_soul_cost >= 0 else "合计费用  超出安全上限"
		%PreviewHintLabel.text = "" if _current_preview.can_craft else _current_preview.error
		%PreviewHintLabel.add_theme_color_override("font_color", TEXT_BRIGHT if _current_preview.can_craft else WARN_COLOR)
	_refresh_quantity_controls()


# 按当前快照与预览状态同步数量及提交按钮可用性。
func _refresh_quantity_controls() -> void:
	var max_q := _max_for_selected()
	var row_ok := false
	if _snapshot != null and _selected_id != &"":
		var item := _snapshot.get_recipe(_selected_id)
		row_ok = item != null and item.recipe_valid
	var can_edit := _panel_active and _snapshot != null and _snapshot.can_operate and row_ok and not _submitting
	%MinusButton.disabled = not can_edit or _quantity <= 1
	%PlusButton.disabled = not can_edit or _quantity >= maxi(1, max_q)
	%MaxButton.disabled = not can_edit or max_q < 1
	%QuantitySpin.editable = can_edit
	var preview_ok := (
		_current_preview != null and _current_preview.can_craft
		and _current_preview.content_id == _selected_id and _can_craft_valid_quantity()
	)
	%CraftButton.disabled = not can_edit or not preview_ok
	%ClaimButton.disabled = not (
		_snapshot != null and _snapshot.free_supply_can_claim
		and _snapshot.can_operate and not _submitting and _panel_active
	)
	InkStyle.refresh_button_style(%MinusButton)
	InkStyle.refresh_button_style(%PlusButton)
	InkStyle.refresh_button_style(%MaxButton)
	InkStyle.refresh_button_style(%CraftButton)
	InkStyle.refresh_button_style(%ClaimButton)
	InkStyle.refresh_line_edit(%QuantitySpin.get_line_edit())
	for btn: Button in [%MinusButton, %PlusButton, %MaxButton, %CraftButton, %ClaimButton]:
		BrassSkin.refresh_button(btn)


# 核对输入框文本与本地整数数量一致且为正整数。
func _can_craft_valid_quantity() -> bool:
	var edit: LineEdit = %QuantitySpin.get_line_edit()
	if edit == null:
		return _quantity >= 1
	var raw: String = edit.text.strip_edges()
	if raw == str(_quantity):
		return _quantity >= 1
	return raw.is_valid_int() and not raw.begins_with("-") and raw.lstrip("0").length() <= 16 and raw.to_int() == _quantity and _quantity >= 1


# 读取当前选中配方最新最大可制作数（优先取选中配方对应预览，其次快照行）。
func _max_for_selected() -> int:
	if _current_preview != null and _current_preview.content_id == _selected_id and _selected_id != &"":
		return maxi(0, _current_preview.max_craftable)
	if _snapshot != null and _selected_id != &"":
		var item := _snapshot.get_recipe(_selected_id)
		if item != null:
			return maxi(0, item.max_craftable)
	return 0


# 向协调器请求当前选择与数量的只读预览；带上下文 ID 与 revision 并去重防递归。
func _request_preview() -> void:
	if not _panel_active or _snapshot == null or _selected_id == &"" or _submitting:
		_refresh_quantity_controls()
		return
	var key := "%s|%d|%d|%d" % [String(_selected_id), _quantity, _snapshot.revision, _snapshot.context_id]
	if _current_preview != null and key == _last_preview_key:
		_refresh_quantity_controls()
		return
	_last_preview_key = key
	_current_preview = null
	_requesting_preview = true
	preview_requested.emit(MedicalCraftRequest.new(_selected_id, _quantity, _snapshot.revision, _snapshot.context_id))
	_requesting_preview = false
	_refresh_quantity_controls()


# 点击或激活配方行：切换选中、重置为 1 支并请求新预览。
func _on_recipe_selected(content_id: StringName) -> void:
	if not _panel_active or _snapshot == null or _snapshot.get_recipe(content_id) == null:
		return
	if content_id != _selected_id:
		_selected_id = content_id
		_quantity = 1
		_sync_spin_display(1)
		_set_feedback("", false)
	_refresh_all_row_styles()
	_update_detail_static()
	_request_preview()
	_refresh_quantity_controls()


# 行按钮按下回调，委托选中入口。
func _on_recipe_row_pressed(id: StringName) -> void:
	_on_recipe_selected(id)


# 数量值变化入口：区分用户编辑与程序化刷新，向协调者请求新预览而不自行决定费用。
func _on_quantity_changed(value: Variant) -> void:
	if _updating_input or not _panel_active or _snapshot == null:
		return
	var edit: LineEdit = %QuantitySpin.get_line_edit()
	if edit != null and edit.is_editing():
		_apply_quantity_text(edit.text)
	elif value is int or value is float:
		_set_quantity_value(clampi(int(value), 1, maxi(1, _max_for_selected())))


# 直接解析数量文本：0、负数与非法值映射为非正数量交由权威预览拒绝并禁用提交。
func _apply_quantity_text(text: String) -> void:
	if _snapshot == null:
		return
	var raw := text.strip_edges()
	var qty := 0
	if raw.is_valid_int() and not raw.begins_with("-"):
		var digits := raw.lstrip("0")
		if digits.length() > 16:
			qty = maxi(1, _max_for_selected()) + 1
		else:
			qty = raw.to_int()
	_quantity = qty
	_request_preview()
	_refresh_quantity_controls()


# 离开输入焦点时把非法或 0 数量恢复为 1 并重新预览，不触发提交。
func _on_quantity_editing_exited() -> void:
	if _updating_input or not _panel_active or _snapshot == null:
		return
	if _quantity < 1 or _quantity > maxi(1, _max_for_selected()):
		_set_quantity_value(clampi(_quantity, 1, maxi(1, _max_for_selected())))


# 减号按钮：本地数量减一并提交预览请求，最小保持 1。
func _on_minus_pressed() -> void:
	_set_quantity_value(maxi(1, _quantity - 1))


# 加号按钮：本地数量加一并提交预览请求，不超过当前最大可制数（最大为 0 时保持 1 供预览说明原因）。
func _on_plus_pressed() -> void:
	_set_quantity_value(mini(maxi(1, _max_for_selected()), _quantity + 1))


# 最大按钮：把数量设为当前快照/预览给出的最大可制作数量；不可制时给出原因。
func _on_max_pressed() -> void:
	var max_q := _max_for_selected()
	if _snapshot == null or max_q < 1:
		_set_feedback("当前魂或随身容量不足，无法批量制作。", true)
		_refresh_quantity_controls()
		return
	_set_quantity_value(maxi(1, max_q))


# 写入合法正整数本地数量、无信号同步 SpinBox 并请求预览；用户改数量时清空旧结果反馈。
func _set_quantity_value(value: int) -> void:
	_quantity = clampi(value, 1, maxi(1, _max_for_selected()))
	_sync_spin_display(_quantity)
	_set_feedback("", false)
	_request_preview()
	_refresh_quantity_controls()


# 以无信号方式回写 SpinBox 与其 LineEdit 文本，避免回环触发 value_changed。
func _sync_spin_display(value: int) -> void:
	if not is_node_ready():
		return
	_updating_input = true
	var spin: SpinBox = %QuantitySpin
	spin.set_value_no_signal(clampf(float(value), spin.min_value, spin.max_value))
	var edit := spin.get_line_edit()
	if edit != null and edit.text != str(value):
		edit.text = str(value)
	_updating_input = false
	InkStyle.refresh_line_edit(spin.get_line_edit())


# 直接点击制作：本地只做基本可用性核对，最终交易由协调器与模型权威决定。
func _on_craft_pressed() -> void:
	if _submitting or not _panel_active or _snapshot == null or not _snapshot.can_operate or _selected_id == &"":
		_set_feedback("当前医疗设施不可用，无法提交制作。", true)
		_refresh_quantity_controls()
		return
	if not _can_craft_valid_quantity():
		_set_feedback("请输入至少 1 的有效整数数量，已拒绝提交。", true)
		_refresh_quantity_controls()
		return
	if _current_preview == null or not _current_preview.can_craft or _current_preview.content_id != _selected_id:
		_set_feedback(_current_preview.error if _current_preview != null and _current_preview.error != "" else "当前数量或条件不满足制作要求。", true)
		_refresh_quantity_controls()
		return
	_submitting = true
	_refresh_quantity_controls()
	craft_requested.emit(MedicalCraftRequest.new(_selected_id, _quantity, _snapshot.revision, _snapshot.context_id))
	if _submitting:
		_submitting = false
		_refresh_quantity_controls()


# 点击领取：只提交快照 revision，补给内容 ID 由协调器从权威房间读取。
func _on_claim_pressed() -> void:
	if not _panel_active or _snapshot == null or _submitting or not _snapshot.free_supply_can_claim or not _snapshot.can_operate:
		return
	claim_requested.emit(_snapshot.revision)


# 把键盘焦点放到当前选中行，便于方向键遍历。
func _grab_selected_row_focus() -> void:
	if not is_inside_tree():
		return
	var row: Button = _row_buttons.get(_selected_id)
	if row != null and is_instance_valid(row):
		row.grab_focus()


# 写入底部操作结果反馈并按功能色与白色切换。
func _set_feedback(text: String, is_error: bool) -> void:
	if not is_node_ready() or %FeedbackLabel == null:
		return
	%FeedbackLabel.add_theme_color_override("font_color", WARN_COLOR if is_error else TEXT_BRIGHT)
	%FeedbackLabel.text = text


# 格式化 HP 整数显示（非整数保留一位小数）。
func _fmt_hp(value: float) -> String:
	return String.num(value, 1).trim_suffix(".0")
