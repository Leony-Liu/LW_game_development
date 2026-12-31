## 仓库与分解台共用的面板，只展示快照并提交玩家选择意图。
## 仓库模式含战利品与消耗品两个分类；临时数量选择在关闭或刷新时清理，不直接访问业务系统。
extends Control

const InkStyle = preload("res://UI/InkTextStyle.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")
const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")

enum Mode { VIEW, DISMANTLE }
enum Category { LOOT, CONSUMABLE }

signal preview_requested(request: Contracts.DismantleRequest)
signal dismantle_requested(request: Contracts.DismantleRequest)
signal consumable_withdraw_requested(request: ConsumableContracts.ConsumableTransferRequest)
signal consumable_deposit_requested(request: ConsumableContracts.ConsumableTransferRequest)
signal close_requested

var _snapshot: Contracts.WarehouseSnapshot
var _mode: int = Mode.VIEW
var _selection: Dictionary[StringName, int] = {}
var _spinboxes: Dictionary[StringName, SpinBox] = {}
var _consumable_snapshot: ConsumableContracts.ConsumableSnapshot
var _category: int = Category.LOOT
var _take_selection: Dictionary[StringName, int] = {}
var _return_selection: Dictionary[StringName, int] = {}
var _take_spinboxes: Dictionary[StringName, SpinBox] = {}
var _return_spinboxes: Dictionary[StringName, SpinBox] = {}
var _consumable_feedback_tween: Tween
var _consume_row_style: StyleBoxFlat

# 场景挂载后检查全部必需控件。
func validate_configuration() -> bool:
	for node_name in [
		"Title", "CloseButton", "WeightLabel", "SoulLabel", "MaterialsLabel", "ListHeader",
		"ItemsScroll", "ItemsBox", "EmptyLabel", "PreviewPanel", "YieldLabel", "ReleaseLabel",
		"RemainingLabel", "SelectAllButton", "ClearButton", "SubmitButton", "FeedbackLabel",
		"CategoryBar", "LootCategoryButton", "ConsumableCategoryButton", "ConsumableSummaryLabel",
		"TakeBar", "TakeSelectedButton", "TakeClearButton", "ConsumableSidePanel",
		"BagItemsScroll", "BagItemsBox", "SlotOverviewLabel", "ReturnBar",
		"DepositSelectedButton", "ReturnClearButton", "ConsumableFeedback"
	]:
		if get_node_or_null("%" + node_name) == null:
			return false
	return true

# 连接关闭、分类、消耗品操作与分解按钮，行内数量控件在行构建时连接。
func _ready() -> void:
	%CloseButton.pressed.connect(close_requested.emit)
	%SelectAllButton.pressed.connect(_select_all)
	%ClearButton.pressed.connect(_clear_selection)
	%SubmitButton.pressed.connect(_request_dismantle)
	%LootCategoryButton.pressed.connect(_show_category.bind(Category.LOOT))
	%ConsumableCategoryButton.pressed.connect(_show_category.bind(Category.CONSUMABLE))
	%TakeSelectedButton.pressed.connect(_request_consume_transfer.bind(true))
	%TakeClearButton.pressed.connect(_on_clear_consume_pressed.bind(true))
	%DepositSelectedButton.pressed.connect(_request_consume_transfer.bind(false))
	%ReturnClearButton.pressed.connect(_on_clear_consume_pressed.bind(false))
	for button: Button in [
		%CloseButton, %LootCategoryButton, %ConsumableCategoryButton,
		%SelectAllButton, %ClearButton, %SubmitButton,
		%TakeSelectedButton, %TakeClearButton, %DepositSelectedButton, %ReturnClearButton,
	]:
		InkStyle.apply_button(button, &"button")
		BrassSkin.apply_button(button)
	BrassSkin.apply_panel(get_node("Window") as Control, BrassSkin.PANEL_VARIANT_STANDARD)
	BrassSkin.apply_panel(get_node("Window/Margin/Content/SummaryPanel") as Control, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.apply_panel(get_node("Window/Margin/Content/Body/ListPanel") as Control, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.apply_panel(%PreviewPanel, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.apply_panel(%ConsumableSidePanel, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.tint_dimmer(get_node("Dimmer") as ColorRect)
	for cat_btn: Button in [%LootCategoryButton, %ConsumableCategoryButton]:
		var ink_line := cat_btn.get_node_or_null("InkLine") as TextureRect
		if ink_line != null:
			BrassSkin.apply_divider(ink_line, false)

# 初始化指定模式并展示快照副本；仓库模式默认落在战利品分类。
func open_panel(
	snapshot: Contracts.WarehouseSnapshot,
	mode: int,
	consumable_snapshot: ConsumableContracts.ConsumableSnapshot = null
) -> void:
	if snapshot == null:
		return
	_mode = mode
	_category = Category.LOOT
	_consumable_snapshot = consumable_snapshot
	_clear_consume_selection(true)
	_clear_consume_selection(false)
	_set_consumable_feedback("", false)
	%Title.text = "仓库" if _mode == Mode.VIEW else "分解台"
	refresh(snapshot)
	show()

# 按最新快照重建战利品列表、重量与材料余额，并重置旧临时选择。
func refresh(snapshot: Contracts.WarehouseSnapshot) -> void:
	_selection.clear()
	_clear_rows()
	_snapshot = snapshot
	if snapshot == null:
		_apply_category_visibility()
		return
	%WeightLabel.text = "仓库用量：%d / %d g    超重值：%d g" % [
		snapshot.total_weight_grams, snapshot.limit_grams, snapshot.overweight_grams
	]
	%WeightLabel.modulate = Color(1.0, 0.55, 0.45) if snapshot.overweight_grams > 0 else Color.WHITE
	%SoulLabel.text = "魂：%d（不占仓库承重）" % snapshot.soul
	var material_parts: Array[String] = []
	for material in snapshot.materials:
		material_parts.append("%s %d" % [material.display_name, material.balance])
	%MaterialsLabel.text = "   ".join(material_parts)
	if _category == Category.LOOT or _mode != Mode.VIEW:
		%ListHeader.text = "完整战利品（只读）" if _mode == Mode.VIEW else "选择分解战利品与件数"
		%EmptyLabel.text = "仓库暂无完整战利品"
		%EmptyLabel.visible = snapshot.items.is_empty()
		%ItemsScroll.visible = not snapshot.items.is_empty()
		for item in snapshot.items:
			_build_item_row(item)
	%ItemsScroll.scroll_vertical = 0
	_reset_preview_labels()
	_apply_category_visibility()

# 显示实时预览结果；仅修改面板反馈控件。
func display_preview(preview: Contracts.DismantlePreview) -> void:
	if preview == null or _snapshot == null:
		return
	var gains: Array[String] = []
	for material in _snapshot.materials:
		gains.append("%s +%d" % [material.display_name, preview.yields.get(material.content_id, 0)])
	%YieldLabel.text = "材料总收益：\n" + "   ".join(gains)
	%ReleaseLabel.text = "释放重量：%d g" % preview.released_weight_grams
	%RemainingLabel.text = "分解后重量：%d g" % preview.remaining_weight_grams
	%FeedbackLabel.text = "" if preview.valid else preview.error
	%SubmitButton.disabled = not preview.valid or _selection.is_empty()
	BrassSkin.refresh_button(%SubmitButton)

# 显示整批提交结果，并用最新快照同步列表与 revision。
func display_result(result: Contracts.DismantleResult) -> void:
	if result == null:
		return
	var message := result.error if not result.success else "分解成功，材料已入账。"
	if result.snapshot != null:
		refresh(result.snapshot)
		%RemainingLabel.text = "当前仓库重量：%d g" % result.snapshot.total_weight_grams
	%FeedbackLabel.text = message
	%SubmitButton.disabled = true
	BrassSkin.refresh_button(%SubmitButton)

# 关闭窗口并释放快照、选择和动态行引用，不写盘。
func close_panel() -> void:
	hide()
	_snapshot = null
	_selection.clear()
	_clear_rows()
	_clear_bag_rows()
	_clear_consume_state()
	_reset_preview_labels()
	_category = Category.LOOT
	_consumable_snapshot = null
	_set_consumable_feedback("", false)
	_apply_category_visibility()

# 选中某一项全部库存（行内“全部”按钮）。
func _select_item(id: StringName) -> void:
	if _snapshot == null:
		return
	for item in _snapshot.items:
		if item.content_id == id:
			_set_quantity(id, item.quantity)
			return

# 设置单项临时件数并同步 SpinBox 与预览。
func _set_quantity(id: StringName, quantity: int) -> void:
	if _snapshot == null:
		return
	var owned := 0
	for item in _snapshot.items:
		if item.content_id == id:
			owned = item.quantity
			break
	if owned <= 0 and not _spinboxes.has(id):
		return
	var clamped := clampi(quantity, 0, owned)
	if clamped == 0:
		_selection.erase(id)
	else:
		_selection[id] = clamped
	if _spinboxes.has(id):
		_spinboxes[id].set_value_no_signal(clamped)
	_notify_preview()

# 清空本次所有临时选择，不提交任何请求。
func _clear_selection() -> void:
	_selection.clear()
	for id in _spinboxes:
		_spinboxes[id].set_value_no_signal(0)
	_reset_preview_labels()
	BrassSkin.refresh_button(%SubmitButton)

# 全选当前全部战利品并请求一次整批预览。
func _select_all() -> void:
	if _snapshot == null or _mode != Mode.DISMANTLE:
		return
	_selection.clear()
	for item in _snapshot.items:
		_selection[item.content_id] = item.quantity
		if _spinboxes.has(item.content_id):
			_spinboxes[item.content_id].set_value_no_signal(item.quantity)
	_notify_preview()

# 提交整批请求，等待 Base 经 Entry 返回结果。
func _request_dismantle() -> void:
	if _mode != Mode.DISMANTLE or _snapshot == null or _selection.is_empty():
		return
	# 未完成或越界的编辑不能沿用旧预览提交。
	for id in _spinboxes:
		var edit := _spinboxes[id].get_line_edit()
		if not edit.is_editing():
			continue
		var text := edit.text.strip_edges()
		if not text.is_valid_int() or text.to_int() != _get_quantity(id):
			%FeedbackLabel.text = "请核对分解件数与预览后重新确认。"
			return
	%SubmitButton.disabled = true
	BrassSkin.refresh_button(%SubmitButton)
	dismantle_requested.emit(Contracts.DismantleRequest.new(_selection, _snapshot.revision))

# 选择变化时向 Base 发出预览请求；空选择只重置本地预览显示。
func _notify_preview() -> void:
	if _snapshot == null or _selection.is_empty():
		_reset_preview_labels()
		return
	%SubmitButton.disabled = true
	preview_requested.emit(Contracts.DismantleRequest.new(_selection, _snapshot.revision))

# SpinBox 直接输入回调，统一走整数件数接口。
func _on_spinbox_value_changed(value: float, id: StringName) -> void:
	_set_quantity(id, int(value))

# 构建单个战利品行及可选数量控件。
func _build_item_row(item: Contracts.WarehouseItemView) -> void:
	var row := PanelContainer.new()
	row.custom_minimum_size = Vector2(0, 78)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	row.add_child(line)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(info)
	var name_label := Label.new()
	name_label.text = "%s  ×%d" % [item.display_name, item.quantity]
	name_label.add_theme_font_size_override("font_size", 19)
	InkStyle.apply_label(name_label, &"body")
	info.add_child(name_label)
	var detail := Label.new()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.text = "单重 %d g   总重 %d g\n单件产出：%s" % [
		item.weight_grams, item.total_weight_grams, _format_yields(item.yields)
	]
	detail.add_theme_font_size_override("font_size", 15)
	InkStyle.apply_label(detail, &"compact")
	info.add_child(detail)
	if _mode == Mode.DISMANTLE:
		var controls := HBoxContainer.new()
		controls.alignment = BoxContainer.ALIGNMENT_CENTER
		controls.add_theme_constant_override("separation", 6)
		line.add_child(controls)
		var minus := Button.new()
		minus.text = "-"
		minus.custom_minimum_size = Vector2(36, 38)
		InkStyle.apply_button(minus, &"button")
		BrassSkin.apply_button(minus)
		minus.pressed.connect(func() -> void: _set_quantity(item.content_id, _get_quantity(item.content_id) - 1))
		controls.add_child(minus)
		var spin := SpinBox.new()
		spin.custom_minimum_size = Vector2(88, 38)
		spin.min_value = 0
		spin.max_value = item.quantity
		spin.step = 1
		spin.update_on_text_changed = true
		spin.value = 0
		InkStyle.apply_spin_box(spin)
		spin.value_changed.connect(_on_spinbox_value_changed.bind(item.content_id))
		controls.add_child(spin)
		_spinboxes[item.content_id] = spin
		var plus := Button.new()
		plus.text = "+"
		plus.custom_minimum_size = Vector2(36, 38)
		InkStyle.apply_button(plus, &"button")
		BrassSkin.apply_button(plus)
		plus.pressed.connect(func() -> void: _set_quantity(item.content_id, _get_quantity(item.content_id) + 1))
		controls.add_child(plus)
		var all := Button.new()
		all.text = "全部"
		all.custom_minimum_size = Vector2(56, 38)
		InkStyle.apply_button(all, &"button")
		BrassSkin.apply_button(all)
		all.pressed.connect(_select_item.bind(item.content_id))
		controls.add_child(all)
	BrassSkin.apply_panel(row, BrassSkin.PANEL_VARIANT_SECONDARY)
	%ItemsBox.add_child(row)

# 读取当前临时数量。
func _get_quantity(id: StringName) -> int:
	return _selection.get(id, 0)

# 释放旧动态行节点及其信号绑定。
func _clear_rows() -> void:
	for child in %ItemsBox.get_children():
		%ItemsBox.remove_child(child)
		child.queue_free()
	_spinboxes.clear()

# 重置预览收益、重量与反馈文案。
func _reset_preview_labels() -> void:
	%YieldLabel.text = "材料总收益：\n选择战利品后显示各项收益"
	%ReleaseLabel.text = "释放重量：0 g"
	%RemainingLabel.text = "分解后重量：%d g" % (_snapshot.total_weight_grams if _snapshot != null else 0)
	%FeedbackLabel.text = ""
	%SubmitButton.disabled = true

# 按材料目录顺序格式化非零单件产出。
func _format_yields(yields: Dictionary) -> String:
	var parts: Array[String] = []
	if _snapshot != null:
		for material in _snapshot.materials:
			var amount: int = yields.get(material.content_id, 0)
			if amount > 0:
				parts.append("%s+%d" % [material.display_name, amount])
	return "  ".join(parts) if not parts.is_empty() else "无"

# 用权威消耗品快照刷新消耗品显示（关闭或切换前由 Base 传入）。
func display_consumables(snapshot: ConsumableContracts.ConsumableSnapshot, message: String = "") -> void:
	_consumable_snapshot = snapshot
	if _mode == Mode.VIEW and _category == Category.CONSUMABLE:
		_build_consumable_lists()
	_set_consumable_feedback(message, false)

# 处理取出/存回结果：失败同样采用返回的最新快照恢复显示并展示真实原因。
func display_consumable_result(result: ConsumableContracts.ConsumableActionResult, action_kind: String = "") -> void:
	_stop_consumable_feedback_tween()
	if result == null:
		if _consumable_snapshot != null and _mode == Mode.VIEW and _category == Category.CONSUMABLE:
			_build_consumable_lists()
		_set_consumable_feedback("操作失败：未收到结果。", true)
		return
	_consumable_snapshot = result.snapshot
	if _mode == Mode.VIEW and _category == Category.CONSUMABLE:
		_build_consumable_lists()
	if not result.success:
		_set_consumable_feedback(result.error if result.error != "" else "操作被拒绝，已按最新数据恢复显示。", true)
		return
	var text := "操作已完成。"
	if action_kind == "withdraw":
		text = "已取出消耗品。"
	elif action_kind == "deposit":
		text = "已存回仓库。"
	_set_consumable_feedback(text, false)

# 切换仓库内的战利品/消耗品分类，只改展示与本地临时选择。
func _show_category(category: int) -> void:
	if _mode != Mode.VIEW or (category != Category.LOOT and category != Category.CONSUMABLE):
		return
	if _category == category:
		return
	_category = category
	_take_selection.clear()
	_return_selection.clear()
	_set_consumable_feedback("", false)
	if _category == Category.LOOT:
		_clear_bag_rows()
		_clear_consume_state()
		refresh(_snapshot)
	else:
		_build_consumable_lists()
	_apply_category_visibility()

func _apply_category_visibility() -> void:
	var consumable_mode := _mode == Mode.VIEW and _category == Category.CONSUMABLE
	%CategoryBar.visible = _mode == Mode.VIEW
	%LootCategoryButton.set_pressed_no_signal(_mode == Mode.VIEW and _category == Category.LOOT)
	%ConsumableCategoryButton.set_pressed_no_signal(consumable_mode)
	%ConsumableSummaryLabel.visible = consumable_mode
	%TakeBar.visible = consumable_mode
	%ConsumableSidePanel.visible = consumable_mode
	%ConsumableFeedback.visible = consumable_mode
	%PreviewPanel.visible = _mode == Mode.DISMANTLE
	%TakeSelectedButton.disabled = _consumable_snapshot == null
	%DepositSelectedButton.disabled = _consumable_snapshot == null
	(%LootCategoryButton.get_node("InkLine") as Control).visible = _mode == Mode.VIEW and _category == Category.LOOT
	(%ConsumableCategoryButton.get_node("InkLine") as Control).visible = consumable_mode
	for btn: Button in [%LootCategoryButton, %ConsumableCategoryButton, %TakeSelectedButton, %DepositSelectedButton, %SelectAllButton, %ClearButton]:
		BrassSkin.refresh_button(btn)

func _build_consumable_lists() -> void:
	_clear_rows()
	_clear_bag_rows()
	_clear_consume_state()
	%ListHeader.text = "仓库消耗品（只读库存）"
	if _consumable_snapshot == null:
		%ConsumableSummaryLabel.text = "背包消耗品：数据不可用"
		%SlotOverviewLabel.text = "快捷槽：数据不可用"
		%EmptyLabel.text = "消耗品数据不可用"
		%EmptyLabel.visible = true
		%ItemsScroll.visible = false
		_add_bag_hint("消耗品数据不可用")
		_apply_category_visibility()
		return
	%ConsumableSummaryLabel.text = "背包消耗品：%d / %d 件（含快捷槽物品）\n仓库消耗品不占战利品承重" % [
		_consumable_snapshot.total_carried_count, _consumable_snapshot.capacity
	]
	for item in _consumable_snapshot.warehouse_items:
		_build_consumable_row(item, true)
	%EmptyLabel.text = "仓库暂无消耗品"
	%EmptyLabel.visible = _consumable_snapshot.warehouse_items.is_empty()
	%ItemsScroll.visible = not _consumable_snapshot.warehouse_items.is_empty()
	%ItemsScroll.scroll_vertical = 0
	for item in _consumable_snapshot.backpack_unequipped_items:
		_build_consumable_row(item, false)
	if _consumable_snapshot.backpack_unequipped_items.is_empty():
		_add_bag_hint("背包暂无未装备消耗品")
	%BagItemsScroll.scroll_vertical = 0
	var slot_parts: Array[String] = []
	for i in 4:
		var slot_view := _consumable_snapshot.get_slot_view(i)
		slot_parts.append("%d %s" % [i + 1, slot_view.display_name] if slot_view != null else "%d 空槽" % (i + 1))
	%SlotOverviewLabel.text = "快捷槽：" + "｜".join(slot_parts)
	_apply_category_visibility()

func _build_consumable_row(item: ConsumableContracts.ConsumableItemView, is_warehouse: bool) -> void:
	var row := PanelContainer.new()
	row.custom_minimum_size = Vector2(0, 112)
	if _consume_row_style == null:
		_consume_row_style = StyleBoxFlat.new()
		_consume_row_style.bg_color = Color(0.07, 0.07, 0.07, 0.88)
		_consume_row_style.set_border_width_all(1)
		_consume_row_style.border_color = Color(0.5, 0.5, 0.47, 0.38)
		_consume_row_style.set_corner_radius_all(3)
	row.add_theme_stylebox_override("panel", _consume_row_style)
	BrassSkin.apply_panel(row, BrassSkin.PANEL_VARIANT_SECONDARY)
	row.set_meta("consumable_id", item.content_id)
	row.set_meta("is_warehouse", is_warehouse)
	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	row.add_child(margin)
	var line := HBoxContainer.new()
	line.name = "RowLine"
	line.add_theme_constant_override("separation", 8)
	margin.add_child(line)
	if item.icon != null:
		var icon_rect := TextureRect.new()
		icon_rect.name = "IconView"
		icon_rect.custom_minimum_size = Vector2(46, 46)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture = item.icon
		icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(icon_rect)
	else:
		var placeholder := Label.new()
		placeholder.name = "IconPlaceholder"
		placeholder.custom_minimum_size = Vector2(76, 0)
		placeholder.text = "[消耗品]"
		placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		placeholder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		placeholder.add_theme_font_size_override("font_size", 15)
		InkStyle.apply_label(placeholder, &"compact")
		line.add_child(placeholder)
	var info := VBoxContainer.new()
	info.name = "Info"
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_theme_constant_override("separation", 2)
	line.add_child(info)
	var name_label := Label.new()
	name_label.name = "NameLabel"
	name_label.text = "%s  ×%d" % [item.display_name, item.quantity] if is_warehouse else "%s  未装备×%d" % [item.display_name, item.quantity]
	name_label.add_theme_font_size_override("font_size", 20)
	InkStyle.apply_label(name_label, &"body")
	info.add_child(name_label)
	var detail_label := Label.new()
	detail_label.name = "DetailLabel"
	detail_label.text = "恢复 %d HP   冷却 %d 逻辑时间" % [item.heal_amount, item.cooldown_duration]
	detail_label.add_theme_font_size_override("font_size", 17)
	InkStyle.apply_label(detail_label, &"body")
	info.add_child(detail_label)
	var note_label := Label.new()
	note_label.name = "NoteLabel"
	if is_warehouse:
		note_label.text = "仓库库存，不占战利品承重"
	elif _consumable_snapshot != null and _consumable_snapshot.get_equipped_count(item.content_id) > 0:
		note_label.text = "快捷槽已装备 %d 件（需先卸下才能存回）" % _consumable_snapshot.get_equipped_count(item.content_id)
	else:
		note_label.text = "当前均未装备，可直接存回"
	note_label.add_theme_font_size_override("font_size", 15)
	InkStyle.apply_label(note_label, &"compact")
	info.add_child(note_label)
	var controls := HBoxContainer.new()
	controls.name = "Controls"
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	controls.add_theme_constant_override("separation", 5)
	line.add_child(controls)
	var minus := Button.new()
	minus.text = "-"
	minus.custom_minimum_size = Vector2(32, 34)
	InkStyle.apply_button(minus, &"button")
	BrassSkin.apply_button(minus)
	minus.pressed.connect(func() -> void: _set_consume_qty(is_warehouse, item.content_id, _get_consume_qty(is_warehouse, item.content_id) - 1))
	controls.add_child(minus)
	var spin := SpinBox.new()
	spin.custom_minimum_size = Vector2(64, 34)
	spin.min_value = 0
	spin.max_value = item.quantity
	spin.step = 1
	spin.update_on_text_changed = true
	spin.value = 0
	spin.value_changed.connect(_on_consume_spin_changed.bind(is_warehouse, item.content_id))
	InkStyle.apply_spin_box(spin)
	controls.add_child(spin)
	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(32, 34)
	InkStyle.apply_button(plus, &"button")
	BrassSkin.apply_button(plus)
	plus.pressed.connect(func() -> void: _set_consume_qty(is_warehouse, item.content_id, _get_consume_qty(is_warehouse, item.content_id) + 1))
	controls.add_child(plus)
	var quick := Button.new()
	quick.name = "QuickButton"
	quick.text = "取 1" if is_warehouse else "存 1"
	quick.custom_minimum_size = Vector2(56, 34)
	InkStyle.apply_button(quick, &"button")
	BrassSkin.apply_button(quick)
	quick.pressed.connect(_quick_consume_transfer.bind(is_warehouse, item.content_id))
	controls.add_child(quick)
	if is_warehouse:
		%ItemsBox.add_child(row)
		_take_spinboxes[item.content_id] = spin
	else:
		%BagItemsBox.add_child(row)
		_return_spinboxes[item.content_id] = spin

func _add_bag_hint(text: String) -> void:
	var hint := Label.new()
	hint.text = text
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	InkStyle.apply_label(hint, &"body")
	%BagItemsBox.add_child(hint)

func _clear_bag_rows() -> void:
	if %BagItemsBox == null:
		return
	for child in %BagItemsBox.get_children():
		%BagItemsBox.remove_child(child)
		child.queue_free()
	_return_spinboxes.clear()

func _clear_consume_state() -> void:
	_take_selection.clear()
	_return_selection.clear()
	_take_spinboxes.clear()
	_return_spinboxes.clear()

func _get_consume_qty(is_withdraw: bool, id: StringName) -> int:
	if is_withdraw:
		return int(_take_selection.get(id, 0))
	return int(_return_selection.get(id, 0))

func _set_consume_qty(is_withdraw: bool, id: StringName, value: int) -> void:
	if _consumable_snapshot == null:
		return
	var owned := _consumable_snapshot.get_warehouse_quantity(id) if is_withdraw else _consumable_snapshot.get_backpack_unequipped_quantity(id)
	var clamped := clampi(value, 0, owned)
	var selection := _take_selection if is_withdraw else _return_selection
	var spin_map := _take_spinboxes if is_withdraw else _return_spinboxes
	if clamped == 0:
		selection.erase(id)
	else:
		selection[id] = clamped
	if spin_map.has(id) and is_instance_valid(spin_map[id]):
		spin_map[id].set_value_no_signal(clamped)

func _on_consume_spin_changed(value: float, is_withdraw: bool, id: StringName) -> void:
	_set_consume_qty(is_withdraw, id, int(value))

func _clear_consume_selection(is_withdraw: bool) -> void:
	var spin_map := _take_spinboxes if is_withdraw else _return_spinboxes
	if is_withdraw:
		_take_selection.clear()
	else:
		_return_selection.clear()
	for id in spin_map:
		if is_instance_valid(spin_map[id]):
			spin_map[id].set_value_no_signal(0)

func _on_clear_consume_pressed(is_withdraw: bool) -> void:
	_clear_consume_selection(is_withdraw)
	_set_consumable_feedback("已清空临时数量选择，未提交操作。", false)

func _request_consume_transfer(is_withdraw: bool) -> void:
	if _consumable_snapshot == null:
		_set_consumable_feedback("消耗品数据不可用，无法提交。", true)
		return
	var source_map := _take_selection if is_withdraw else _return_selection
	if source_map.is_empty():
		_set_consumable_feedback("请先选择要操作的消耗品数量。", true)
		return
	var request := ConsumableContracts.ConsumableTransferRequest.new(source_map.duplicate(), _consumable_snapshot.revision)
	if is_withdraw:
		consumable_withdraw_requested.emit(request)
	else:
		consumable_deposit_requested.emit(request)

func _quick_consume_transfer(is_withdraw: bool, id: StringName) -> void:
	if _consumable_snapshot == null:
		_set_consumable_feedback("消耗品数据不可用，无法提交。", true)
		return
	var request := ConsumableContracts.ConsumableTransferRequest.new({id: 1}, _consumable_snapshot.revision)
	if is_withdraw:
		consumable_withdraw_requested.emit(request)
	else:
		consumable_deposit_requested.emit(request)

func _set_consumable_feedback(text: String, is_error: bool) -> void:
	_stop_consumable_feedback_tween()
	if %ConsumableFeedback == null:
		return
	%ConsumableFeedback.add_theme_color_override("font_color", Color(1.0, 0.62, 0.52) if is_error else Color(1.0, 1.0, 1.0))
	%ConsumableFeedback.text = text
	%ConsumableFeedback.modulate.a = 1.0
	if text != "" and not is_error and is_inside_tree():
		_consumable_feedback_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_consumable_feedback_tween.tween_property(%ConsumableFeedback, "modulate:a", 1.0, 0.2).from(0.65)

func _stop_consumable_feedback_tween() -> void:
	if _consumable_feedback_tween != null:
		_consumable_feedback_tween.kill()
		_consumable_feedback_tween = null
