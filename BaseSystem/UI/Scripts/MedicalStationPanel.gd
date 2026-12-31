## 基地医疗台制作面板，只展示权威快照与预览并提交玩家意图。
## 本地仅保留临时配方与数量选择；关闭或快照失效时不提交，不访问业务系统或内容目录。
extends Control

const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const BaseCraftSnapshot = ConsumableContracts.BaseCraftSnapshot
const BaseCraftRecipeView = ConsumableContracts.BaseCraftRecipeView
const BaseCraftMaterialView = ConsumableContracts.BaseCraftMaterialView
const BaseCraftPreview = ConsumableContracts.BaseCraftPreview
const BaseCraftResult = ConsumableContracts.BaseCraftResult
const BaseCraftRequest = ConsumableContracts.BaseCraftRequest

const InkStyle = preload("res://UI/InkTextStyle.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")
const INK_STROKE = preload("res://Arts/UI/Ink/InkStroke.svg")
const INK_LINE = preload("res://Arts/UI/Ink/InkLine.svg")

signal preview_requested(request: BaseCraftRequest)
signal craft_requested(request: BaseCraftRequest)
signal close_requested

const WARN_COLOR := Color(1.0, 0.68, 0.56)
const WARN_DARK_COLOR := Color(0.5, 0.13, 0.1)
const TEXT_BRIGHT := Color(1.0, 1.0, 1.0, 1.0)

var _snapshot: BaseCraftSnapshot
var _current_preview: BaseCraftPreview
var _selected_id: StringName = &""
var _quantity: int = 1
var _submitting: bool = false
var _updating_input: bool = false
var _last_preview_key: String = ""
var _recipe_group := ButtonGroup.new()
var _row_buttons: Dictionary = {}
var _row_order: Array[StringName] = []
var _bare_style := StyleBoxEmpty.new()

# 场景挂载后检查全部必需控件存在。
func validate_configuration() -> bool:
	for node_name in [
		"Title", "CloseButton", "MaterialsSummaryLabel", "ListHeader", "RecipeScroll", "RecipeList",
		"EmptyListLabel", "DetailScroll", "DetailIcon", "DetailIconPlaceholder", "DetailNameLabel",
		"WarehouseStockLabel", "UsageLabel", "EffectLabel", "CooldownNoteLabel", "MaterialsBox",
		"MaxLabel", "ProduceLabel", "MinusButton", "QuantitySpin", "PlusButton", "MaxButton",
		"CraftButton", "WarehouseHintLabel", "FeedbackLabel"
	]:
		if get_node_or_null("%" + node_name) == null:
			return false
	return true

# 连接固定控件与数量输入信号；行按钮在构建行时单独连接。
func _ready() -> void:
	%CloseButton.pressed.connect(close_requested.emit)
	%MinusButton.pressed.connect(_on_minus_pressed)
	%PlusButton.pressed.connect(_on_plus_pressed)
	%MaxButton.pressed.connect(_on_max_pressed)
	%CraftButton.pressed.connect(_request_craft)
	%QuantitySpin.value_changed.connect(_on_spin_value_changed)
	%QuantitySpin.get_line_edit().text_changed.connect(_on_quantity_text_changed)
	%QuantitySpin.get_line_edit().focus_exited.connect(_on_quantity_editing_exited)
	InkStyle.apply_button(%CloseButton, &"button")
	InkStyle.apply_button(%MinusButton, &"button")
	InkStyle.apply_button(%PlusButton, &"button")
	InkStyle.apply_button(%MaxButton, &"button")
	InkStyle.apply_button(%CraftButton, &"action")
	InkStyle.apply_spin_box(%QuantitySpin)
	BrassSkin.apply_button(%CloseButton)
	BrassSkin.apply_button(%MinusButton)
	BrassSkin.apply_button(%PlusButton)
	BrassSkin.apply_button(%MaxButton)
	BrassSkin.apply_button(%CraftButton)
	BrassSkin.apply_panel(get_node("Window") as Control, BrassSkin.PANEL_VARIANT_STANDARD)
	BrassSkin.apply_panel(get_node("Window/Margin/Content/Body/LeftPanel") as Control, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.apply_panel(get_node("Window/Margin/Content/Body/RightPanel") as Control, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.tint_dimmer(get_node("Dimmer") as ColorRect)

# 打开面板并展示快照；默认选第一档与数量 1，再经意图信号请求实时预览。
func open_panel(snapshot: BaseCraftSnapshot) -> void:
	_submitting = false
	_quantity = 1
	_selected_id = &""
	_current_preview = null
	_set_feedback("", false)
	_apply_snapshot(snapshot, false)
	show()
	if _snapshot != null and not _snapshot.recipes.is_empty():
		_request_preview()
		_grab_selected_row_focus()

# 只读预览回调：刷新材料需求、缺少量与按钮可用状态，不回写正在输入的文本。
func display_preview(preview: BaseCraftPreview) -> void:
	if preview == null:
		_current_preview = null
		_render_material_lines([])
		_refresh_quantity_controls()
		_set_feedback("制作预览数据不可用。", true)
		return
	_current_preview = preview
	%MaxLabel.text = "最多可制作：%d 支" % maxi(0, preview.max_craftable)
	%ProduceLabel.text = ("本次计划产出：%d 支" % preview.quantity) if preview.quantity >= 1 else "本次计划产出：无效数量"
	if _snapshot != null and _selected_id != &"":
		%WarehouseStockLabel.text = "当前仓库库存：%d 支（不计入仓库承重）" % maxi(0, preview.warehouse_quantity)
		var row: Button = _row_buttons.get(_selected_id)
		if row != null and is_instance_valid(row):
			var max_label: Label = row.get_node("Margin/Content/Stats/MaxLabel")
			max_label.text = _row_max_text_from_preview(preview)
			_style_row(row)
	_render_material_lines(preview.materials)
	_refresh_quantity_controls()
	if not preview.valid:
		_set_feedback(preview.error if preview.error != "" else "当前无法按该数量整批制作。", true)
	else:
		_set_feedback("", false)

# 提交结果回调：成功与失败均用返回的最新快照恢复列表与版本，保留当前配方与数量选择。
func display_result(result: BaseCraftResult) -> void:
	_submitting = false
	if result == null:
		_request_preview()
		_set_feedback("操作失败：未收到制作结果。", true)
		return
	if result.snapshot != null:
		_apply_snapshot(result.snapshot, true)
	_request_preview()
	if result.success:
		var label := String(result.content_id)
		if _snapshot != null and _snapshot.get_recipe(result.content_id) != null:
			label = _snapshot.get_recipe(result.content_id).display_name
		_set_feedback("制作成功：%s ×%d，已存入基地仓库。" % [label, result.crafted_quantity], false)
	else:
		_set_feedback(result.error if result.error != "" else "制作失败，原库存未变更。", true)

# 关闭并清理本地快照、焦点与动态行，不发出任何提交请求。
func close_panel() -> void:
	_snapshot = null
	_current_preview = null
	_selected_id = &""
	_quantity = 1
	_submitting = false
	_updating_input = false
	_last_preview_key = ""
	hide()
	if is_inside_tree():
		get_viewport().gui_release_focus()
	_clear_rows()
	_clear_material_rows()
	%EmptyListLabel.visible = false
	%MaterialsSummaryLabel.text = "材料读取中..."
	%DetailNameLabel.text = ""
	%WarehouseStockLabel.text = "当前仓库库存：0 支（不计入仓库承重）"
	%UsageLabel.text = ""
	%EffectLabel.text = ""
	%CooldownNoteLabel.text = ""
	%MaxLabel.text = "最多可制作：0 支"
	%ProduceLabel.text = "本次计划产出：1 支"
	%DetailIcon.visible = false
	%DetailIconPlaceholder.visible = true
	%CraftButton.text = "制作"
	_sync_spin_display(1)
	_set_feedback("", false)
	_refresh_quantity_controls()

# 应用快照并原位或重建左侧行，保留有效选择与本地数量。
func _apply_snapshot(snapshot: BaseCraftSnapshot, preserve_selection: bool) -> void:
	var prev_id := _selected_id
	_snapshot = snapshot
	_last_preview_key = ""
	if snapshot == null or snapshot.recipes.is_empty():
		_selected_id = &""
		_current_preview = null
		if not preserve_selection:
			_quantity = 1
		_clear_rows()
		%EmptyListLabel.visible = true
		%MaterialsSummaryLabel.text = "材料数据不可用" if snapshot == null or snapshot.materials.is_empty() else _format_material_summary(snapshot.materials)
		_render_material_lines([])
		%DetailNameLabel.text = "数据不可用"
		%WarehouseStockLabel.text = "当前仓库库存：不可用"
		%UsageLabel.text = "医疗制作快照为空或尚未初始化。"
		%EffectLabel.text = "恢复 HP：-    冷却：-"
		%CooldownNoteLabel.text = ""
		%MaxLabel.text = "最多可制作：0 支"
		%ProduceLabel.text = "本次计划产出：—"
		%DetailIcon.visible = false
		%DetailIconPlaceholder.visible = true
		_refresh_quantity_controls()
		_set_feedback("医疗制作数据不可用，请关闭面板后重试。", true)
		return
	%EmptyListLabel.visible = false
	%MaterialsSummaryLabel.text = _format_material_summary(snapshot.materials)
	var still_valid := false
	for item in snapshot.recipes:
		if item != null and item.content_id == prev_id:
			still_valid = true
			break
	if not preserve_selection or not still_valid:
		_selected_id = snapshot.recipes[0].content_id if snapshot.recipes[0] != null else &""
		_quantity = 1
	var limit := maxi(1, snapshot.max_quantity_limit)
	_updating_input = true
	%QuantitySpin.min_value = 0.0
	%QuantitySpin.max_value = float(limit)
	_updating_input = false
	if _quantity >= 1 and _quantity <= limit:
		_sync_spin_display(_quantity)
	_refresh_rows()
	_update_static_detail(snapshot.get_recipe(_selected_id))
	_refresh_quantity_controls()

# 按当前快照配方集合创建或原位更新行按钮。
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
	_refresh_all_row_styles()

# 释放旧行并按快照重建白墨配方行。
func _rebuild_rows() -> void:
	_clear_rows()
	_recipe_group = ButtonGroup.new()
	_row_order.clear()
	if _snapshot == null:
		return
	for item in _snapshot.recipes:
		if item == null:
			continue
		var id := item.content_id
		var row := Button.new()
		row.name = "Row_" + String(id).get_slice("/", 1)
		row.custom_minimum_size = Vector2(0, 108)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.toggle_mode = true
		row.button_group = _recipe_group
		row.focus_mode = Control.FOCUS_ALL
		row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		row.set_meta("consumable_id", id)
		for style_name in ["normal", "pressed", "hover", "focus", "hover_pressed", "disabled"]:
			row.add_theme_stylebox_override(style_name, _bare_style)
		_build_row_children(row)
		row.pressed.connect(_on_recipe_row_pressed.bind(id))
		row.mouse_entered.connect(_on_row_visual_refresh.bind(row))
		row.mouse_exited.connect(_on_row_visual_refresh.bind(row))
		row.focus_entered.connect(_on_row_visual_refresh.bind(row))
		row.focus_exited.connect(_on_row_visual_refresh.bind(row))
		%RecipeList.add_child(row)
		_row_buttons[id] = row
		_row_order.append(id)

# 在行按钮下构建选中墨层、悬停墨线与三栏文本，子节点不拦截鼠标。
func _build_row_children(row: Button) -> void:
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
	line.offset_bottom = 4.0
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
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 46)
	margin.add_theme_constant_override("margin_bottom", 10)
	row.add_child(margin)
	var content := HBoxContainer.new()
	content.name = "Content"
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 12)
	margin.add_child(content)

	var icon := TextureRect.new()
	icon.name = "IconView"
	icon.custom_minimum_size = Vector2(46, 46)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	content.add_child(icon)
	var placeholder := Label.new()
	placeholder.name = "IconPlaceholder"
	placeholder.custom_minimum_size = Vector2(78, 0)
	placeholder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	placeholder.add_theme_font_size_override("font_size", 17)
	InkStyle.apply_label(placeholder, &"compact")
	placeholder.text = "[消耗品]"
	content.add_child(placeholder)

	var info := VBoxContainer.new()
	info.name = "Info"
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 2)
	content.add_child(info)
	var name_label := Label.new()
	name_label.name = "NameLabel"
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_font_size_override("font_size", 23)
	InkStyle.apply_label(name_label, &"body")
	info.add_child(name_label)
	var heal_label := Label.new()
	heal_label.name = "HealLabel"
	heal_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heal_label.add_theme_font_size_override("font_size", 18)
	InkStyle.apply_label(heal_label, &"body")
	info.add_child(heal_label)

	var stats := VBoxContainer.new()
	stats.name = "Stats"
	stats.custom_minimum_size = Vector2(178, 0)
	stats.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats.add_theme_constant_override("separation", 2)
	content.add_child(stats)
	var stock_label := Label.new()
	stock_label.name = "StockLabel"
	stock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stock_label.add_theme_font_size_override("font_size", 19)
	InkStyle.apply_label(stock_label, &"body")
	stats.add_child(stock_label)
	var max_label := Label.new()
	max_label.name = "MaxLabel"
	max_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	max_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	max_label.add_theme_font_size_override("font_size", 18)
	InkStyle.apply_label(max_label, &"body")
	stats.add_child(max_label)

# 向既有行写入最新快照字段。
func _fill_row(row: Button, item: BaseCraftRecipeView) -> void:
	var icon: TextureRect = row.get_node("Margin/Content/IconView")
	var placeholder: Label = row.get_node("Margin/Content/IconPlaceholder")
	icon.texture = item.icon
	icon.visible = item.icon != null
	placeholder.visible = item.icon == null
	row.get_node("Margin/Content/Info/NameLabel").text = item.display_name
	row.get_node("Margin/Content/Info/HealLabel").text = "恢复 %d HP" % item.heal_amount
	row.get_node("Margin/Content/Stats/StockLabel").text = "仓库 %d" % item.warehouse_quantity
	var max_text := "配方不可用"
	if item.recipe_valid:
		max_text = ("最多 %d" % item.max_craftable) if item.max_craftable > 0 else "最多 0 · 材料不足"
	row.get_node("Margin/Content/Stats/MaxLabel").text = max_text

# 同步各行选中态与字色/墨线，选中为白墨底深字。
func _refresh_all_row_styles() -> void:
	for id in _row_buttons:
		var row: Button = _row_buttons[id]
		if row == null or not is_instance_valid(row):
			continue
		row.set_pressed_no_signal(id == _selected_id and _snapshot != null)
		_style_row(row)

# 更新单行白墨选中底、悬停细线与字色；左下硬阴影由 Ink Variation 提供。
func _style_row(row: Button) -> void:
	var selected := row.button_pressed
	var pointed := row.is_hovered() or row.has_focus()
	row.get_node("SelectionInk").visible = selected
	var hover: TextureRect = row.get_node("HoverInk")
	hover.modulate.a = 1.0 if pointed and not selected else 0.0
	var max_label: Label = row.get_node("Margin/Content/Stats/MaxLabel")
	var short := max_label.text.contains("材料不足") or max_label.text.contains("不可用")
	for label: Label in [
		row.get_node("Margin/Content/IconPlaceholder"),
		row.get_node("Margin/Content/Info/NameLabel"),
		row.get_node("Margin/Content/Info/HealLabel"),
		row.get_node("Margin/Content/Stats/StockLabel"),
		max_label
	]:
		InkStyle.set_inverse_text(label, selected, TEXT_BRIGHT)
	if short:
		InkStyle.set_inverse_text(max_label, selected, WARN_COLOR, WARN_DARK_COLOR)

# 按预览最大可制数生成左侧行状态短文本。
func _row_max_text_from_preview(preview: BaseCraftPreview) -> String:
	if _snapshot != null and _snapshot.get_recipe(_selected_id) != null and not _snapshot.get_recipe(_selected_id).recipe_valid:
		return "配方不可用"
	return ("最多 %d" % preview.max_craftable) if preview.max_craftable > 0 else "最多 0 · 材料不足"

# 刷新右侧静态说明字段与图标。
func _update_static_detail(recipe: BaseCraftRecipeView) -> void:
	if recipe == null:
		return
	%DetailNameLabel.text = recipe.display_name
	%DetailIcon.texture = recipe.icon
	%DetailIcon.visible = recipe.icon != null
	%DetailIconPlaceholder.visible = recipe.icon == null
	%WarehouseStockLabel.text = "当前仓库库存：%d 支（不计入仓库承重）" % recipe.warehouse_quantity
	%UsageLabel.text = _format_usage(recipe)
	%EffectLabel.text = "恢复 HP：%d    冷却：%d 逻辑时间" % [recipe.heal_amount, recipe.cooldown_duration]
	%CooldownNoteLabel.text = _format_cooldown_note(recipe)

# 由恢复量与确认使用规则组合用途说明（定义无描述字段）。
func _format_usage(recipe: BaseCraftRecipeView) -> String:
	return "用途：单次治疗消耗品，使用后恢复 %d HP（上限截断、溢出损失，满血拒绝使用）。需从基地仓库取出并装备到快捷槽后带入远征。" % recipe.heal_amount

# 由冷却组与时长生成共享逻辑冷却说明。
func _format_cooldown_note(recipe: BaseCraftRecipeView) -> String:
	return "共享治疗冷却：冷却组 %s，冷却 %d 逻辑时间（非现实秒）。战斗中同组血针共享冷却、时长取本次使用道具；逻辑时间推进才减冷却，探索用药不触发战斗冷却。" % [String(recipe.cooldown_group), recipe.cooldown_duration]

# 拼接顶部五种材料余额摘要。
func _format_material_summary(materials: Array) -> String:
	var parts: Array[String] = []
	for material in materials:
		if material != null:
			parts.append("%s %d" % [material.display_name, material.balance])
	return "    ".join(parts) if not parts.is_empty() else "材料数据不可用"

# 按预览材料行重建右侧明细表，缺少与溢出单独着色。
func _render_material_lines(lines: Array[BaseCraftMaterialView]) -> void:
	_clear_material_rows()
	if lines.is_empty():
		var empty_label := Label.new()
		empty_label.name = "MaterialEmptyLabel"
		empty_label.text = "无可用材料明细"
		empty_label.add_theme_font_size_override("font_size", 18)
		InkStyle.apply_label(empty_label, &"body")
		%MaterialsBox.add_child(empty_label)
		return
	for line in lines:
		if line == null:
			continue
		var row := HBoxContainer.new()
		row.name = "MaterialRow_" + String(line.material_id).get_slice("/", 1)
		row.set_meta("material_id", line.material_id)
		row.add_theme_constant_override("separation", 8)
		_add_mat_cell(row, "MatName", line.display_name, 110, 1.4, HORIZONTAL_ALIGNMENT_LEFT, TEXT_BRIGHT)
		_add_mat_cell(row, "UnitQty", str(line.unit_quantity), 72, 1.0, HORIZONTAL_ALIGNMENT_RIGHT, TEXT_BRIGHT)
		_add_mat_cell(row, "OwnedQty", str(line.owned_quantity), 104, 1.2, HORIZONTAL_ALIGNMENT_RIGHT, TEXT_BRIGHT)
		var total_text := str(line.total_quantity) if line.total_quantity >= 0 else "超出上限"
		_add_mat_cell(row, "TotalQty", total_text, 120, 1.4, HORIZONTAL_ALIGNMENT_RIGHT, WARN_COLOR if line.total_quantity < 0 else TEXT_BRIGHT)
		var miss_text := str(line.missing_quantity) if line.missing_quantity >= 0 else "-"
		var miss_color := WARN_COLOR if (line.missing_quantity != 0) else TEXT_BRIGHT
		_add_mat_cell(row, "MissingQty", miss_text, 96, 1.2, HORIZONTAL_ALIGNMENT_RIGHT, miss_color)
		%MaterialsBox.add_child(row)

# 向材料行添加一个对齐方式的数值单元格。
func _add_mat_cell(row: HBoxContainer, cell_name: String, text: String, min_w: float, ratio: float, align: HorizontalAlignment, color: Color) -> void:
	var label := Label.new()
	label.name = cell_name
	label.custom_minimum_size = Vector2(min_w, 0)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_stretch_ratio = ratio
	label.horizontal_alignment = align
	label.text = text
	label.add_theme_font_size_override("font_size", 19)
	label.add_theme_color_override("font_color", color)
	InkStyle.apply_label(label, &"body")
	row.add_child(label)

# 立即移除材料明细动态行，保证同帧子节点计数准确。
func _clear_material_rows() -> void:
	if %MaterialsBox == null:
		return
	for child in %MaterialsBox.get_children():
		%MaterialsBox.remove_child(child)
		child.queue_free()

# 立即移除左侧配方行并清空行引用表。
func _clear_rows() -> void:
	_row_order.clear()
	_row_buttons.clear()
	if %RecipeList == null:
		return
	for child in %RecipeList.get_children():
		%RecipeList.remove_child(child)
		child.queue_free()

# 依据快照可用性、本地数量与最新预览刷新数量控件与提交按钮状态。
func _refresh_quantity_controls() -> void:
	var can_edit := _snapshot != null and _snapshot.can_operate and _selected_id != &""
	%MinusButton.disabled = not can_edit or _quantity <= 1
	%PlusButton.disabled = not can_edit
	%MaxButton.disabled = not can_edit or _max_for_selected() < 1
	%QuantitySpin.editable = can_edit
	%CraftButton.disabled = not can_edit or _submitting or _current_preview == null or not _current_preview.valid or not _can_craft_valid_quantity()
	%CraftButton.text = ("制作（%d 支）" % _quantity) if _quantity >= 1 else "制作"
	InkStyle.refresh_button_style(%CraftButton)
	InkStyle.refresh_line_edit(%QuantitySpin.get_line_edit())
	BrassSkin.refresh_button(%MinusButton)
	BrassSkin.refresh_button(%PlusButton)
	BrassSkin.refresh_button(%MaxButton)
	BrassSkin.refresh_button(%CraftButton)

# 核对当前输入文本与本地数量一致且为正整数。
func _can_craft_valid_quantity() -> bool:
	var edit: LineEdit = %QuantitySpin.get_line_edit()
	if edit == null:
		return _quantity >= 1
	var raw: String = edit.text.strip_edges()
	if raw == str(_quantity):
		return _quantity >= 1
	return raw.is_valid_int() and not raw.begins_with("-") and raw.lstrip("0").length() <= 16 and raw.to_int() == _quantity and _quantity >= 1

# 局部输入辅助：当前数量上限取自快照，避免引用业务模型常量。
func _limit() -> int:
	return maxi(1, _snapshot.max_quantity_limit) if _snapshot != null else 1

# 读取当前配方的最新最大可制数供最大按钮与控件状态使用。
func _max_for_selected() -> int:
	if _current_preview != null and _current_preview.content_id == _selected_id:
		return maxi(0, _current_preview.max_craftable)
	if _snapshot != null and _snapshot.get_recipe(_selected_id) != null:
		return maxi(0, _snapshot.get_recipe(_selected_id).max_craftable)
	return 0

# 设置底部反馈文本并按成功/失败切换颜色。
func _set_feedback(text: String, is_error: bool) -> void:
	%FeedbackLabel.add_theme_color_override("font_color", Color(1.0, 0.68, 0.58) if is_error else TEXT_BRIGHT)
	%FeedbackLabel.text = text

# 在窗口内把键盘焦点放到当前选中行供方向键导航。
func _grab_selected_row_focus() -> void:
	if not is_inside_tree():
		return
	var row: Button = _row_buttons.get(_selected_id)
	if row != null and is_instance_valid(row):
		row.grab_focus()

# 点击或键盘激活配方行时切换选中并请求新预览。
func _on_recipe_row_pressed(id: StringName) -> void:
	if _snapshot == null or _snapshot.get_recipe(id) == null:
		return
	if id != _selected_id:
		_selected_id = id
		_quantity = 1
		_sync_spin_display(1)
		_last_preview_key = ""
	_refresh_all_row_styles()
	_update_static_detail(_snapshot.get_recipe(_selected_id))
	_request_preview()
	_refresh_quantity_controls()

# 悬停或焦点进出时只刷新该行笔触，不移动选择状态。
func _on_row_visual_refresh(row: Button) -> void:
	if row != null and is_instance_valid(row):
		_style_row(row)

# 减一调整本地数量。
func _on_minus_pressed() -> void:
	_set_quantity_value(maxi(1, _effective_number_for_step() - 1))

# 加一调整本地数量（允许超过当前可制数以预览缺口）。
func _on_plus_pressed() -> void:
	_set_quantity_value(mini(_limit(), maxi(0, _effective_number_for_step()) + 1))

# 一键设为当前最大可制数量。
func _on_max_pressed() -> void:
	if _snapshot == null or _max_for_selected() < 1:
		_set_feedback("当前材料或库存上限不足，无法批量制作。", true)
		_refresh_quantity_controls()
		return
	_set_quantity_value(maxi(1, mini(_max_for_selected(), _limit())))

# 读取加减步进的基准数值。
func _effective_number_for_step() -> int:
	var edit: LineEdit = %QuantitySpin.get_line_edit()
	if edit != null and edit.is_editing() and edit.text.strip_edges().is_valid_int():
		var parsed: int = edit.text.strip_edges().to_int()
		if parsed >= 1 and parsed <= _limit():
			return parsed
	return maxi(0, _quantity)

# 设置有效正整数本地数量、同步输入控件并请求预览。
func _set_quantity_value(value: int) -> void:
	_quantity = clampi(value, 1, _limit())
	_sync_spin_display(_quantity)
	_request_preview()
	_refresh_quantity_controls()

# 以无信号方式回写 SpinBox 与文本，避免回环触发 value_changed。
func _sync_spin_display(value: int) -> void:
	var spin: SpinBox = %QuantitySpin
	_updating_input = true
	spin.set_value_no_signal(clampf(float(value), spin.min_value, spin.max_value))
	var edit: LineEdit = spin.get_line_edit()
	if edit != null and edit.text != str(value):
		edit.text = str(value)
	_updating_input = false

# SpinBox 值变化回调：编辑中按原文本解析以免被最小值夹取掩盖非法输入。
func _on_spin_value_changed(value: float) -> void:
	if _updating_input or not is_node_ready():
		return
	var edit: LineEdit = %QuantitySpin.get_line_edit()
	if edit != null and edit.is_editing():
		_apply_quantity_text(edit.text)
	else:
		_set_quantity_value(clampi(int(value), 1, _limit()))

# LineEdit 每次击键都直接刷新预览（覆盖夹取值未变时的 0 输入）。
func _on_quantity_text_changed(new_text: String) -> void:
	if _updating_input:
		return
	_apply_quantity_text(new_text)

# 输入框失去焦点时规范显示，不触发提交。
func _on_quantity_editing_exited() -> void:
	if _updating_input or _snapshot == null:
		return
	# 离开焦点编辑时把非法/0 数量恢复为 1，不提交制作。
	if _quantity >= 1:
		_sync_spin_display(_quantity)
		_request_preview()
	else:
		_set_quantity_value(1)
		_set_feedback("数量不能为 0 或非法值，已恢复为 1。", true)

# 直接解析输入文本：非法或非正整数映射为拒绝请求，超上限映射为上限加一供权威报错。
func _apply_quantity_text(text: String) -> void:
	if _snapshot == null:
		return
	var raw := text.strip_edges()
	var qty := 0
	if raw.is_valid_int() and not raw.begins_with("-"):
		if raw.lstrip("0").length() > 16:
			qty = _limit() + 1
		else:
			var parsed := raw.to_int()
			if parsed >= 1 and parsed <= _limit():
				qty = parsed
			elif parsed > _limit():
				qty = _limit() + 1
			else:
				qty = 0
	_quantity = qty
	_request_preview()
	_refresh_quantity_controls()

# 向 Base 请求只读预览；相同 ID/数量/revision 去重避免一次击键重复计算。
func _request_preview() -> void:
	if _snapshot == null or _selected_id == &"" or _submitting:
		_refresh_quantity_controls()
		return
	var key := "%s|%d|%d" % [String(_selected_id), _quantity, _snapshot.revision]
	if _current_preview != null and key == _last_preview_key:
		_refresh_quantity_controls()
		return
	_last_preview_key = key
	preview_requested.emit(BaseCraftRequest.new(_selected_id, _quantity, _snapshot.revision))

# 正式提交制作意图：仅在快照可用、输入合法且预览有效时发出一次。
func _request_craft() -> void:
	if _submitting or _snapshot == null or not _snapshot.can_operate or _selected_id == &"":
		_set_feedback("当前医疗制作数据不可用，无法提交。", true)
		_refresh_quantity_controls()
		return
	var edit: LineEdit = %QuantitySpin.get_line_edit()
	if edit != null and not _can_craft_valid_quantity():
		_apply_quantity_text(edit.text)
		_set_feedback("请输入至少 1 的有效整数数量，已拒绝提交。", true)
		_refresh_quantity_controls()
		return
	if _current_preview == null or not _current_preview.valid:
		_set_feedback(_current_preview.error if _current_preview != null and _current_preview.error != "" else "材料或数量不满足整批制作条件。", true)
		_refresh_quantity_controls()
		return
	_submitting = true
	_refresh_quantity_controls()
	craft_requested.emit(BaseCraftRequest.new(_selected_id, _quantity, _snapshot.revision))
	if _submitting:
		# 无同步接收方时解除本地提交锁，避免按钮永久禁用。
		_submitting = false
		_refresh_quantity_controls()
