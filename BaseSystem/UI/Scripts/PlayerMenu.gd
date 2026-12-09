## 在基地和远征复用背包与只读武器牌组布局。
## 只使用协调器传入的快照，不读取或修改游戏数据。
extends Control

signal close_requested

@onready var _backpack_page: HBoxContainer = %BackpackPage
@onready var _weapon_view: Control = %WeaponView
@onready var _loot_grid: GridContainer = %LootGrid
@onready var _items_scroll: ScrollContainer = %ItemsScroll
@onready var _backpack_tab: Button = %BackpackTab
@onready var _weapon_tab: Button = %WeaponTab

var _combat_cards: Array[CardInstance] = []
var _item_selection := ButtonGroup.new()


# 供场景协调器在切入模态前检查嵌入的卡牌视图。
func validate_configuration() -> bool:
	return is_instance_valid(_weapon_view) and _weapon_view.card_scene != null


# 连接页签、关闭和列表自适应布局。
func _ready() -> void:
	%CloseButton.pressed.connect(close_requested.emit)
	_backpack_tab.pressed.connect(_show_backpack)
	_weapon_tab.pressed.connect(_show_weapon)
	_items_scroll.resized.connect(_update_columns)


# 每次打开均从背包页开始，基地传入空快照。
func open_menu(combat_cards: Array[CardInstance], backpack: Dictionary) -> void:
	_combat_cards.assign(combat_cards)
	_build_inventory(backpack)
	show()
	_show_backpack()
	_backpack_tab.grab_focus()


# 释放本次快照及嵌入牌组，关闭状态由所属场景管理。
func close_menu() -> void:
	hide()
	_weapon_view.close_editor()
	_combat_cards.clear()
	_clear_items()


# 切回背包时清理旧牌组展示，保留本次背包选中项。
func _show_backpack() -> void:
	_weapon_view.close_editor()
	_backpack_page.show()
	_backpack_tab.set_pressed_no_signal(true)
	_weapon_tab.set_pressed_no_signal(false)


# 顶部页签下复用只读实战牌组，不开启编辑会话。
func _show_weapon() -> void:
	_backpack_page.hide()
	_backpack_tab.set_pressed_no_signal(false)
	_weapon_tab.set_pressed_no_signal(true)
	_weapon_view.open_combat_view(_combat_cards, true)


# 构建当前随身物品卡片，克数只在显示时转成千克。
func _build_inventory(backpack: Dictionary) -> void:
	_clear_items()
	var items: Array = backpack.get("items", [])
	%EmptyState.visible = items.is_empty()
	_items_scroll.visible = not items.is_empty()
	%Capacity.visible = not backpack.is_empty()
	if not backpack.is_empty():
		%Weight.text = "%s / %s kg" % [
			_kg(backpack["weight_grams"]), _kg(backpack["limit_grams"])
		]
		%WeightBar.max_value = backpack["limit_grams"]
		%WeightBar.value = backpack["weight_grams"]
	%DetailPrompt.text = "选择物品查看详情"
	%ItemDetails.hide()
	for item in items:
		var card := Button.new()
		card.custom_minimum_size = Vector2(140, 112)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.text = "%s\n×%d" % [item["name"], item["quantity"]]
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.icon = _item_icon(item)
		card.expand_icon = true
		card.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		card.toggle_mode = true
		card.button_group = _item_selection
		card.pressed.connect(_show_item.bind(item))
		_loot_grid.add_child(card)
	_items_scroll.scroll_vertical = 0
	_update_columns()


# 选中卡片后展示单件重量与单件材料产出。
func _show_item(item: Dictionary) -> void:
	%DetailPrompt.hide()
	%ItemDetails.show()
	%ItemName.text = item["name"]
	%ItemFacts.text = "数量  %d\n单件重量  %s kg" % [item["quantity"], _kg(item["weight_grams"])]
	%ItemIcon.texture = _item_icon(item)
	%ItemYield.text = "单件转化\n木材 %d   铁 %d   精钢 %d\n黄金 %d" % [
		item["wood_yield"], item["iron_yield"], item["steel_yield"], item["gold_yield"]
	]


# 供图标卡片与详情共用素材，缺图时使用原占位图。
func _item_icon(item: Dictionary) -> Texture2D:
	var icon := item.get("icon") as Texture2D
	return icon if icon != null else %Placeholder.texture


# 清除旧列表及其绑定的快照，新的打开操作从空选择开始。
func _clear_items() -> void:
	for child in _loot_grid.get_children():
		_loot_grid.remove_child(child)
		child.queue_free()
	%DetailPrompt.show()
	%ItemDetails.hide()


# 以最小卡片宽度安排列数，较窄视口可继续纵向滚动。
func _update_columns() -> void:
	_loot_grid.columns = maxi(1, int(_items_scroll.size.x / 156.0))


# 保留克级精度并省略末尾无意义的零。
func _kg(grams: int) -> String:
	return String.num(grams / 1000.0, 3).trim_suffix(".0")
