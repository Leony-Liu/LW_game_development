## 显示随身容器与普通箱或转化箱，只上报当前面板的操作意图。
## 局内数据由远征协调器提供；关闭窗口即使本次拖拽载荷失效。
extends Control

const InkStyle = preload("res://UI/InkTextStyle.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")

signal close_requested
signal deposit_instance_requested(instance_id: int)
signal deposit_all_requested
signal chest_transfer_requested(action: int, instance_id: int, version: int)

const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")

var _chest: Contracts.ChestView
var _session_id: int = 0
var _carried_ids: Dictionary[int, bool] = {}


# 绑定按钮和储物箱面板的拖放接收区。
func _ready() -> void:
	%CloseButton.pressed.connect(close_requested.emit)
	%DepositAll.pressed.connect(func() -> void:
		if _chest != null:
			chest_transfer_requested.emit(Contracts.ChestAction.TAKE_ALL, 0, _chest.version)
		else:
			deposit_all_requested.emit())
	for drop_zone in [%StorageSide, %StorageScroll, %StorageRows]:
		drop_zone.set_drag_forwarding(Callable(), _can_accept_drop, _receive_drop)
	InkStyle.apply_button(%CloseButton, &"button")
	InkStyle.apply_button(%DepositAll, &"button")
	BrassSkin.apply_button(%CloseButton)
	BrassSkin.apply_button(%DepositAll)
	BrassSkin.apply_panel(get_node("Frame") as Control, BrassSkin.PANEL_VARIANT_STANDARD)
	BrassSkin.apply_panel(%CarriedSide, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.apply_panel(%StorageSide, BrassSkin.PANEL_VARIANT_SECONDARY)
	BrassSkin.tint_dimmer(get_node("Dimmer") as ColorRect)
	for side: Control in [%CarriedSide, %StorageSide]:
		var div_ctrl := side.get_node_or_null("Body/Divider") as Control
		if div_ctrl != null:
			BrassSkin.apply_hseparator(div_ctrl, false)


# 开启独立会话并显示两边的最新库存。
func open_panel(
	carried: Contracts.ExpeditionLootContainerView,
	storage: Contracts.ExpeditionLootContainerView
) -> void:
	_session_id += 1
	refresh(carried, storage)
	show()
	if not %DepositAll.disabled:
		%DepositAll.grab_focus()


# 清除实例与拖放会话，旧载荷不能在重开后提交。
func close_panel() -> void:
	_chest = null
	_session_id += 1
	_carried_ids.clear()
	_clear_rows(%CarriedRows)
	_clear_rows(%StorageRows)
	%Status.text = ""
	hide()


# 两种箱子共用布局，普通箱允许双向点选，转化箱沿用单向拖放。
func refresh(
	carried: Contracts.ExpeditionLootContainerView,
	storage: Contracts.ExpeditionLootContainerView,
	message: String = ""
) -> void:
	_carried_ids.clear()
	_clear_rows(%CarriedRows)
	_clear_rows(%StorageRows)
	_chest = storage as Contracts.ChestView
	$Frame/Content/Header/Title.text = "普通物资箱" if _chest else "转化储物箱"
	%CarriedSide.get_node("Body/Caption/Title").text = "容器" if _chest else "随身容器"
	%StorageSide.get_node("Body/Caption/Title").text = "箱子" if _chest else "储物箱"
	%DepositAll.text = "全部取出" if _chest else "转移全部"
	_rebuild_rows(%CarriedRows, carried.items, true)
	_rebuild_rows(%StorageRows, storage.items, false)
	%CarriedWeight.text = _weight_label(carried)
	%StorageWeight.text = _weight_label(storage)
	%DepositAll.disabled = _carried_ids.is_empty()
	if _chest:
		%StorageWeight.text = "仅本局暂存"
		%DepositAll.disabled = storage.items.is_empty() and _chest.supply_name.is_empty()
		if not _chest.supply_name.is_empty():
			var supply := Button.new()
			supply.text = "领取  ·  %s ×1" % _chest.supply_name
			supply.custom_minimum_size.y = 42
			supply.pressed.connect(chest_transfer_requested.emit.bind(Contracts.ChestAction.CLAIM, 0, _chest.version))
			InkStyle.apply_button(supply, &"body")
			BrassSkin.apply_button(supply)
			%StorageRows.add_child(supply)
	%Status.text = message
	BrassSkin.refresh_button(%DepositAll)
	BrassSkin.refresh_button(%CloseButton)


# 每一行对应一个实例，即使多个实例共用同一个物品定义。
func _rebuild_rows(
	container: VBoxContainer, items: Array[Contracts.ExpeditionLootView], draggable: bool
) -> void:
	if items.is_empty() and not draggable and _chest and not _chest.supply_name.is_empty():
		return
	if items.is_empty():
		var empty := Label.new()
		empty.text = "空"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		InkStyle.apply_label(empty, &"body")
		container.add_child(empty)
		return
	for item in items:
		var label := "%s  ·  %s kg" % [item.display_name, _kg(item.weight_grams)]
		if item.quantity > 1:
			label = "%s ×%d  ·  %s kg" % [item.display_name, item.quantity, _kg(item.weight_grams)]
		if draggable or _chest != null:
			var row := Button.new()
			row.text = label
			row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.tooltip_text = label
			row.custom_minimum_size.y = 42.0
			var instance_id := item.instance_id
			if _chest:
				var action := Contracts.ChestAction.STORE if draggable else Contracts.ChestAction.TAKE
				row.text = ("存入  ·  " if draggable else "取出  ·  ") + label
				row.pressed.connect(chest_transfer_requested.emit.bind(action, instance_id, _chest.version))
			else:
				_carried_ids[instance_id] = true
				row.set_drag_forwarding(_begin_drag.bind(row, instance_id, label), Callable(), Callable())
			InkStyle.apply_button(row, &"body")
			BrassSkin.apply_button(row)
			container.add_child(row)
		else:
			var row := Label.new()
			row.text = label
			row.custom_minimum_size.y = 42.0
			row.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			InkStyle.apply_label(row, &"body")
			container.add_child(row)


# 载荷记录界面与本次会话身份，物品仍留在原容器。
func _begin_drag(_position: Vector2, source: Control, instance_id: int, label: String) -> Variant:
	if not is_visible_in_tree() or not _carried_ids.has(instance_id):
		return null
	var preview := Label.new()
	preview.text = label
	InkStyle.apply_label(preview, &"body")
	source.set_drag_preview(preview)
	return {"panel": get_instance_id(), "session": _session_id, "instance_id": instance_id}


# 只接收本面板当前会话中仍存在的随身实例。
func _can_accept_drop(_position: Vector2, payload: Variant) -> bool:
	return (
		_chest == null and is_visible_in_tree() and payload is Dictionary and payload.get("panel") == get_instance_id()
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
