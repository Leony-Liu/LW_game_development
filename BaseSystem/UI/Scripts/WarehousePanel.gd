## 仓库与分解台共用的双模式面板，只展示快照并提交玩家选择意图。
## 临时数量选择与预览文案在关闭或刷新时清理，不直接访问业务系统。
extends Control

const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")

enum Mode { VIEW, DISMANTLE }

signal preview_requested(request: Contracts.DismantleRequest)
signal dismantle_requested(request: Contracts.DismantleRequest)
signal close_requested

var _snapshot: Contracts.WarehouseSnapshot
var _mode: int = Mode.VIEW
var _selection: Dictionary[StringName, int] = {}
var _spinboxes: Dictionary[StringName, SpinBox] = {}

# 场景挂载后检查全部必需控件。
func validate_configuration() -> bool:
	for node_name in [
		"Title", "CloseButton", "WeightLabel", "SoulLabel", "MaterialsLabel", "ListHeader",
		"ItemsScroll", "ItemsBox", "EmptyLabel", "PreviewPanel", "YieldLabel", "ReleaseLabel",
		"RemainingLabel", "SelectAllButton", "ClearButton", "SubmitButton", "FeedbackLabel"
	]:
		if get_node_or_null("%" + node_name) == null:
			return false
	return true

# 连接关闭、全选、清空与确认按钮，分解数量控件在行构建时连接。
func _ready() -> void:
	%CloseButton.pressed.connect(close_requested.emit)
	%SelectAllButton.pressed.connect(_select_all)
	%ClearButton.pressed.connect(_clear_selection)
	%SubmitButton.pressed.connect(_request_dismantle)

# 初始化指定模式并展示快照副本。
func open_panel(snapshot: Contracts.WarehouseSnapshot, mode: int) -> void:
	if snapshot == null:
		return
	_mode = mode
	%Title.text = "仓库" if _mode == Mode.VIEW else "分解台"
	%ListHeader.text = "完整战利品（只读）" if _mode == Mode.VIEW else "选择分解战利品与件数"
	%PreviewPanel.visible = _mode == Mode.DISMANTLE
	refresh(snapshot)
	show()

# 按最新快照重建列表、重量与材料余额，并重置旧临时选择。
func refresh(snapshot: Contracts.WarehouseSnapshot) -> void:
	_selection.clear()
	_clear_rows()
	_snapshot = snapshot
	if snapshot == null:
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
	%EmptyLabel.visible = snapshot.items.is_empty()
	%ItemsScroll.visible = not snapshot.items.is_empty()
	for item in snapshot.items:
		_build_item_row(item)
	%ItemsScroll.scroll_vertical = 0
	_reset_preview_labels()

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

# 关闭窗口并释放快照、选择和动态行引用，不写盘。
func close_panel() -> void:
	hide()
	_snapshot = null
	_selection.clear()
	_clear_rows()
	_reset_preview_labels()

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
	info.add_child(name_label)
	var detail := Label.new()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.text = "单重 %d g   总重 %d g\n单件产出：%s" % [
		item.weight_grams, item.total_weight_grams, _format_yields(item.yields)
	]
	detail.add_theme_font_size_override("font_size", 15)
	info.add_child(detail)
	if _mode == Mode.DISMANTLE:
		var controls := HBoxContainer.new()
		controls.alignment = BoxContainer.ALIGNMENT_CENTER
		controls.add_theme_constant_override("separation", 6)
		line.add_child(controls)
		var minus := Button.new()
		minus.text = "-"
		minus.custom_minimum_size = Vector2(36, 38)
		minus.pressed.connect(func() -> void: _set_quantity(item.content_id, _get_quantity(item.content_id) - 1))
		controls.add_child(minus)
		var spin := SpinBox.new()
		spin.custom_minimum_size = Vector2(88, 38)
		spin.min_value = 0
		spin.max_value = item.quantity
		spin.step = 1
		spin.update_on_text_changed = true
		spin.value = 0
		spin.value_changed.connect(_on_spinbox_value_changed.bind(item.content_id))
		controls.add_child(spin)
		_spinboxes[item.content_id] = spin
		var plus := Button.new()
		plus.text = "+"
		plus.custom_minimum_size = Vector2(36, 38)
		plus.pressed.connect(func() -> void: _set_quantity(item.content_id, _get_quantity(item.content_id) + 1))
		controls.add_child(plus)
		var all := Button.new()
		all.text = "全部"
		all.custom_minimum_size = Vector2(56, 38)
		all.pressed.connect(_select_item.bind(item.content_id))
		controls.add_child(all)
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
