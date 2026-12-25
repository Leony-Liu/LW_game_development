## 在基地和远征复用随身物品列表与只读武器牌组。
## 只从协调器快照生成展示内容，管理当前选择和可中断的白墨动效。
extends Control

signal close_requested

const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")
const ItemRow = preload("res://BaseSystem/UI/Scripts/BackpackItemRow.gd")

@export var item_row_scene: PackedScene
@export var open_duration: float = 0.18
@export var page_duration: float = 0.15
@export var detail_duration: float = 0.12

@onready var _backpack_page: HBoxContainer = %BackpackPage
@onready var _weapon_view: Control = %WeaponView
@onready var _loot_list: VBoxContainer = %LootList
@onready var _items_scroll: ScrollContainer = %ItemsScroll
@onready var _backpack_tab: Button = %BackpackTab
@onready var _weapon_tab: Button = %WeaponTab

var _combat_cards: Array[CardInstance] = []
var _item_selection := ButtonGroup.new()
var _open_tween: Tween
var _page_tween: Tween
var _detail_tween: Tween


# 进入模态前检查嵌入页面、列表和笔触资源。
func validate_configuration() -> bool:
	return is_instance_valid(_weapon_view) and _weapon_view.card_scene != null \
		and item_row_scene != null and item_row_scene.can_instantiate() \
		and is_instance_valid(_loot_list) and is_instance_valid(_items_scroll) \
		and %InkDivider.texture != null and %WeightBar.texture_progress != null


# 绑定原生按钮，Tab 和 Esc 仍交给场景协调器。
func _ready() -> void:
	%CloseButton.pressed.connect(close_requested.emit)
	_backpack_tab.pressed.connect(_show_backpack)
	_weapon_tab.pressed.connect(_show_weapon)


# 基地空字典不显示承重，远征使用当前快照。
func open_menu(combat_cards: Array[CardInstance], backpack: Variant = {}) -> void:
	_stop_animations()
	_combat_cards.assign(combat_cards)
	_build_inventory(backpack)
	_show_backpack()
	show()
	_backpack_tab.grab_focus()
	_play_open_animation()


# 同步撤下界面并释放本次展示数据，避免阻塞探索。
func close_menu() -> void:
	hide()
	_stop_animations()
	_weapon_view.close_editor()
	_combat_cards.clear()
	_clear_items()


# 保留本次列表的选择与滚动位置。
func _show_backpack() -> void:
	var switching := _weapon_view.visible
	_weapon_view.close_editor()
	_backpack_page.show()
	%Footer.show()
	%EmptyState.visible = _loot_list.get_child_count() == 0
	_backpack_tab.set_pressed_no_signal(true)
	_weapon_tab.set_pressed_no_signal(false)
	%BackpackTabInk.show()
	%WeaponTabInk.hide()
	if switching:
		_play_page_animation(_backpack_page)


# 武器页沿用只读牌组，重复点击页签不重建卡牌。
func _show_weapon() -> void:
	_weapon_tab.set_pressed_no_signal(true)
	if _weapon_view.visible:
		return
	_backpack_page.hide()
	%EmptyState.hide()
	%Footer.hide()
	_backpack_tab.set_pressed_no_signal(false)
	%BackpackTabInk.hide()
	%WeaponTabInk.show()
	_weapon_view.open_combat_view(_combat_cards, true)
	_play_page_animation(_weapon_view)


# 按快照顺序生成物品行，首行即默认选择。
func _build_inventory(backpack: Variant) -> void:
	_clear_items()
	var container: Contracts.ExpeditionLootContainerView = null
	if backpack is Contracts.ExpeditionLootContainerView:
		container = backpack
	var has_items := container != null and not container.items.is_empty()
	%Inventory.visible = has_items or container != null
	%ListHeader.visible = has_items
	%InkDivider.visible = has_items
	%Detail.visible = has_items
	%Action.visible = has_items
	%Capacity.visible = container != null
	if container == null:
		return
	%Weight.text = "%s / %s kg" % [_kg(container.weight_grams), _kg(container.limit_grams)]
	%WeightBar.max_value = maxf(float(container.limit_grams), 1.0)
	%WeightBar.value = container.weight_grams
	%Full.visible = container.weight_grams >= container.limit_grams
	for item in container.items:
		var row: ItemRow = item_row_scene.instantiate()
		row.button_group = _item_selection
		_loot_list.add_child(row)
		row.setup(item, _kg(item.get_total_weight_grams()) + " kg")
		row.pressed.connect(_show_item.bind(item))
		if row.get_index() == 0:
			row.button_pressed = true
			_show_item(item)
	_items_scroll.scroll_vertical = 0


# 选中与详情同步切换，按快照原序逐行显示单件产出。
func _show_item(item: Contracts.ExpeditionLootView) -> void:
	%ItemName.text = item.display_name
	%ItemIcon.texture = item.icon
	%ItemIcon.visible = item.icon != null
	%FactValues.text = "%d\n%s kg\n%s kg" % [item.quantity, _kg(item.weight_grams), _kg(item.get_total_weight_grams())]
	for child in %ItemYield.get_children():
		%ItemYield.remove_child(child)
		child.queue_free()
	for entry in item.yields:
		var line := HBoxContainer.new()
		var material := Label.new()
		var count := Label.new()
		material.text = entry.display_name
		material.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		material.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		count.text = "×%d" % entry.quantity
		for label: Label in [material, count]:
			label.label_settings = %FactLabels.label_settings
			line.add_child(label)
		%ItemYield.add_child(line)
	%YieldHeading.text = "单件分解产出" if not item.yields.is_empty() else "单件分解产出    无"
	%Detail.scroll_vertical = 0
	if visible:
		_play_detail_animation()


# 清除动态项及图标引用，不保留前一次远征的快照。
func _clear_items() -> void:
	for parent: Control in [_loot_list, %ItemYield]:
		for child in parent.get_children():
			parent.remove_child(child)
			child.queue_free()
	%ItemIcon.texture = null


# 标题先出现，分隔线与页签笔锋并行展开。
func _play_open_animation() -> void:
	_open_tween = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_open_tween.tween_property(%Header, "modulate:a", 1.0, 0.10).from(0.0)
	_open_tween.tween_property(%Pages, "modulate:a", 1.0, page_duration).from(0.0)
	_open_tween.tween_property(%Footer, "modulate:a", 1.0, page_duration).from(0.0)
	for line: Control in [%InkDivider, %DetailDivider, %BackpackTabInk]:
		_open_tween.tween_property(line, "scale:x", 1.0, open_duration).from(0.0)


# 打断旧过渡，避免连续切页后留下半透明控件。
func _play_page_animation(page: Control) -> void:
	_stop_animations()
	var ink: TextureRect = %BackpackTabInk if page == _backpack_page else %WeaponTabInk
	_page_tween = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_page_tween.tween_property(page, "modulate:a", 1.0, page_duration).from(0.0)
	_page_tween.tween_property(ink, "scale:x", 1.0, page_duration).from(0.0)


# 快速换行时只强调当前详情。
func _play_detail_animation() -> void:
	if _detail_tween != null:
		_detail_tween.kill()
	_detail_tween = create_tween()
	_detail_tween.tween_property(%ItemDetails, "modulate:a", 1.0, detail_duration).from(0.45)


# 重置本组件控制的透明度与笔触缩放。
func _stop_animations() -> void:
	for tween: Tween in [_open_tween, _page_tween, _detail_tween]:
		if tween != null:
			tween.kill()
	for target: Control in [%Header, %Pages, %Footer, _weapon_view, _backpack_page, %ItemDetails]:
		target.modulate.a = 1.0
	for ink: Control in [%InkDivider, %DetailDivider, %BackpackTabInk, %WeaponTabInk]:
		ink.scale.x = 1.0


# 保留克级精度并省略末尾无意义的零。
func _kg(grams: int) -> String:
	return String.num(grams / 1000.0, 3).trim_suffix(".0")
