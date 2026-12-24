## 显示随身容器和转化储物箱，并上报单件或整批转移意图。
## 局内数据由远征协调器提供；关闭窗口即使本次拖拽载荷失效。
extends Control

signal close_requested
signal deposit_instance_requested(instance_id: int)
signal deposit_all_requested

const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")

var _session_id: int = 0
var _carried_ids: Dictionary[int, bool] = {}


# 绑定按钮和储物箱面板的拖放接收区。
func _ready() -> void:
	%CloseButton.pressed.connect(close_requested.emit)
	%DepositAll.pressed.connect(deposit_all_requested.emit)
	for drop_zone in [%StorageSide, %StorageScroll, %StorageRows]:
		drop_zone.set_drag_forwarding(Callable(), _can_accept_drop, _receive_drop)


# 开启独立会话并显示两边的最新库存。
func open_panel(
	carried: Contracts.ExpeditionLootContainerView,
	storage: Contracts.ExpeditionLootContainerView
) -> void:
	_session_id += 1
	refresh(carried, storage)
	show()
	%DepositAll.grab_focus()


# 清除实例与拖放会话，旧载荷不能在重开后提交。
func close_panel() -> void:
	_session_id += 1
	_carried_ids.clear()
	_clear_rows(%CarriedRows)
	_clear_rows(%StorageRows)
	%Status.text = ""
	hide()


# 用两份快照重画列表；右侧只展示，左侧每件可单独拖动。
func refresh(
	carried: Contracts.ExpeditionLootContainerView,
	storage: Contracts.ExpeditionLootContainerView,
	message: String = ""
) -> void:
	_carried_ids.clear()
	_clear_rows(%CarriedRows)
	_clear_rows(%StorageRows)
	_rebuild_rows(%CarriedRows, carried.items, true)
	_rebuild_rows(%StorageRows, storage.items, false)
	%CarriedWeight.text = _weight_label(carried)
	%StorageWeight.text = _weight_label(storage)
	%DepositAll.disabled = _carried_ids.is_empty()
	%Status.text = message


# 每一行对应一个实例，即使多个实例共用同一个物品定义。
func _rebuild_rows(
	container: VBoxContainer, items: Array[Contracts.ExpeditionLootView], draggable: bool
) -> void:
	if items.is_empty():
		var empty := Label.new()
		empty.text = "空"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		container.add_child(empty)
		return
	for item in items:
		var label := "%s  ·  %s kg" % [item.display_name, _kg(item.weight_grams)]
		if item.quantity > 1:
			label = "%s ×%d  ·  %s kg" % [item.display_name, item.quantity, _kg(item.weight_grams)]
		if draggable:
			var row := Button.new()
			row.text = label
			row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.tooltip_text = label
			row.custom_minimum_size.y = 42.0
			var instance_id := item.instance_id
			_carried_ids[instance_id] = true
			row.set_drag_forwarding(_begin_drag.bind(row, instance_id, label), Callable(), Callable())
			container.add_child(row)
		else:
			var row := Label.new()
			row.text = label
			row.custom_minimum_size.y = 42.0
			row.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			container.add_child(row)


# 载荷记录界面与本次会话身份，物品仍留在原容器。
func _begin_drag(_position: Vector2, source: Control, instance_id: int, label: String) -> Variant:
	if not is_visible_in_tree() or not _carried_ids.has(instance_id):
		return null
	var preview := Label.new()
	preview.text = label
	preview.add_theme_color_override("font_outline_color", Color.BLACK)
	preview.add_theme_constant_override("outline_size", 6)
	source.set_drag_preview(preview)
	return {"panel": get_instance_id(), "session": _session_id, "instance_id": instance_id}


# 只接收本面板当前会话中仍存在的随身实例。
func _can_accept_drop(_position: Vector2, payload: Variant) -> bool:
	return (
		is_visible_in_tree() and payload is Dictionary and payload.get("panel") == get_instance_id()
		and payload.get("session") == _session_id and payload.get("instance_id") is int
		and _carried_ids.has(payload["instance_id"])
	)


# 放下只传递意图，远征再次校验并执行实际转移。
func _receive_drop(position: Vector2, payload: Variant) -> void:
	if _can_accept_drop(position, payload):
		deposit_instance_requested.emit(payload["instance_id"])


# 数据快照刷新时移除旧行及其拖拽回调。
func _clear_rows(container: VBoxContainer) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


# 承重显示保留克级精度，内部状态仍使用整数克。
func _weight_label(snapshot: Contracts.ExpeditionLootContainerView) -> String:
	return "%s / %s kg" % [
		_kg(snapshot.weight_grams), _kg(snapshot.limit_grams)
	]


# 使用千克显示重量，整数重量省略小数位。
func _kg(grams: int) -> String:
	return String.num(grams / 1000.0, 3).trim_suffix(".0")
