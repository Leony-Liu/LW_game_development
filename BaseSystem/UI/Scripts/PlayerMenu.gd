## 在基地和远征复用随身物品列表、基地消耗品四槽管理与只读武器牌组。
## 只从协调器快照生成展示内容并上报意图，管理当前选择和可中断的白墨动效。
extends Control

signal close_requested
signal consumable_equip_requested(request: ConsumableContracts.ConsumableEquipRequest)
signal consumable_unequip_requested(request: ConsumableContracts.ConsumableUnequipRequest)
signal consumable_swap_requested(request: ConsumableContracts.ConsumableSwapRequest)
signal consumable_use_requested(request: ExpeditionConsumableContracts.ExpeditionConsumableUseRequest)

const InkStyle = preload("res://UI/InkTextStyle.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")
const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const ExpeditionConsumableContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")
const ItemRow = preload("res://BaseSystem/UI/Scripts/BackpackItemRow.gd")

enum ExpeditionCategory { LOOT, CONSUMABLE }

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
var _base_consumable_mode := false
var _expedition_mode := false
var _expedition_category: int = ExpeditionCategory.LOOT
var _expedition_loot: Contracts.ExpeditionLootContainerView
var _exp_hp_current := 0.0
var _exp_hp_max := 0.0
var _exp_can_operate := false
var _consumable_snapshot: ConsumableContracts.ConsumableSnapshot
var _session_id := 0
var _selected_unequipped_id: StringName = &""
var _selected_slot_index := 0
var _detail_slot_index := -1
var _swap_source_slot := -1
var _slot_views: Array = []
var _last_detail_key := ""
var _orig_fact_settings: LabelSettings
var _compact_fact_settings: LabelSettings
var _compact_hint_settings: LabelSettings
var _orig_detail_sep := 20
var _orig_content_sep := 42
var _content_vbox: VBoxContainer


# 进入模态前检查嵌入页面、列表、快捷槽和白墨笔触资源。
func validate_configuration() -> bool:
	return is_instance_valid(_weapon_view) and _weapon_view.card_scene != null \
		and item_row_scene != null and item_row_scene.can_instantiate() \
		and is_instance_valid(_loot_list) and is_instance_valid(_items_scroll) \
		and is_instance_valid(get_node_or_null("%QuickBarPanel")) \
		and _has_all_slot_nodes() \
		and is_instance_valid(get_node_or_null("%ConsumableIconPlaceholder")) \
		and is_instance_valid(get_node_or_null("%CategoryBar")) \
		and is_instance_valid(get_node_or_null("%LootCategoryButton")) \
		and is_instance_valid(get_node_or_null("%ConsumableCategoryButton")) \
		and is_instance_valid(get_node_or_null("%ExpeditionHpLabel")) \
		and is_instance_valid(get_node_or_null("%UseConsumableButton")) \
		and %InkDivider.texture != null and %WeightBar.texture_progress != null


# 绑定原生按钮与四槽拖放转发；Tab 和 Esc 仍交给场景协调器。
func _ready() -> void:
	%CloseButton.pressed.connect(close_requested.emit)
	_backpack_tab.pressed.connect(_show_backpack)
	_weapon_tab.pressed.connect(_show_weapon)
	_slot_views = [get_node("%Slot1"), get_node("%Slot2"), get_node("%Slot3"), get_node("%Slot4")]
	for i in _slot_views.size():
		var slot_node: Control = _slot_views[i]
		slot_node.pressed.connect(_on_slot_pressed.bind(i))
		slot_node.set_drag_forwarding(
			Callable(self, "_begin_slot_drag").bind(i, slot_node),
			Callable(self, "_can_slot_drop").bind(i),
			Callable(self, "_receive_slot_drop").bind(i)
		)
	_items_scroll.set_drag_forwarding(Callable(), _can_backpack_drop, _receive_backpack_drop)
	%EquipSlotButton.pressed.connect(_on_equip_button_pressed)
	%UnequipSlotButton.pressed.connect(_on_unequip_button_pressed)
	%SwapSlotButton.pressed.connect(_on_swap_button_pressed)
	%UseConsumableButton.pressed.connect(_on_use_consumable_button_pressed)
	%UseConsumableButton.tooltip_text = "使用当前详情选中的血针（满血时不可用）"
	%LootCategoryButton.pressed.connect(_show_expedition_loot_category)
	%ConsumableCategoryButton.pressed.connect(_show_expedition_consumable_category)
	_orig_fact_settings = %FactLabels.label_settings
	_orig_detail_sep = %ItemDetails.get_theme_constant("separation")
	_content_vbox = %QuickBarPanel.get_parent() as VBoxContainer
	_orig_content_sep = _content_vbox.get_theme_constant("separation")
	InkStyle.apply_label_settings(_orig_fact_settings, &"body")
	if _orig_fact_settings != null:
		_compact_fact_settings = LabelSettings.new()
		_compact_fact_settings.font_size = 21
		_compact_fact_settings.line_spacing = 3
		InkStyle.apply_label_settings(_compact_fact_settings, &"compact")
		_compact_hint_settings = LabelSettings.new()
		_compact_hint_settings.font_size = 18
		_compact_hint_settings.line_spacing = 2
		InkStyle.apply_label_settings(_compact_hint_settings, &"compact")
	for button: Button in [
		%BackpackTab, %WeaponTab, %CloseButton,
		%LootCategoryButton, %ConsumableCategoryButton,
		%EquipSlotButton, %UnequipSlotButton, %SwapSlotButton, %UseConsumableButton,
	]:
		InkStyle.apply_button(button, &"button")
		BrassSkin.apply_button(button)
	BrassSkin.apply_panel(get_node("Frame") as Control, BrassSkin.PANEL_VARIANT_STANDARD)
	BrassSkin.apply_divider(%BackpackTabInk, false)
	BrassSkin.apply_divider(%WeaponTabInk, false)
	BrassSkin.apply_divider(%InkDivider, true)
	BrassSkin.apply_divider(%DetailDivider, false)
	BrassSkin.apply_divider(%YieldDivider, false)
	for cat_btn: Button in [%LootCategoryButton, %ConsumableCategoryButton]:
		var ink_line := cat_btn.get_node_or_null("InkLine") as TextureRect
		if ink_line != null:
			BrassSkin.apply_divider(ink_line, false)
	BrassSkin.apply_progress(%WeightBar, BrassSkin.load_preset(BrassSkin.PATH_STROKE_RESOURCE), false)


# 旧兼容入口：只展示战利品列表，隐藏全部消耗品控件；基地请用 open_base_menu。
func open_menu(combat_cards: Array[CardInstance], backpack: Variant = {}) -> void:
	_session_id += 1
	_base_consumable_mode = false
	_expedition_mode = false
	_expedition_loot = null
	_exp_can_operate = false
	_consumable_snapshot = null
	_swap_source_slot = -1
	_last_detail_key = ""
	_reset_shared_labels()
	_hide_consumable_controls()
	_stop_animations()
	_combat_cards.assign(combat_cards)
	_build_inventory(backpack)
	_show_backpack()
	show()
	_backpack_tab.grab_focus()
	_play_open_animation()


# 基地模式：展示消耗品未装备池、容量与固定四槽，武器页仍沿用只读牌组。
func open_base_menu(combat_cards: Array[CardInstance], consumable_snapshot: ConsumableContracts.ConsumableSnapshot) -> void:
	_session_id += 1
	_base_consumable_mode = true
	_expedition_mode = false
	_expedition_loot = null
	_exp_can_operate = false
	_consumable_snapshot = consumable_snapshot
	_selected_unequipped_id = &""
	_selected_slot_index = 0
	_detail_slot_index = -1
	_swap_source_slot = -1
	_last_detail_key = ""
	_reset_shared_labels()
	_hide_consumable_controls()
	_stop_animations()
	_set_menu_feedback("", false)
	_combat_cards.assign(combat_cards)
	_refresh_consumable_view(true)
	_show_backpack()
	show()
	_backpack_tab.grab_focus()
	_play_open_animation()


# 远征模式：默认战利品分类保留原承重与产出详情，可切到消耗品分类使用与调整四槽。
func open_expedition_menu(
	combat_cards: Array[CardInstance],
	backpack: Contracts.ExpeditionLootContainerView,
	consumable_view: ExpeditionConsumableContracts.ExpeditionConsumableSnapshot,
	progress: Dictionary = {}
) -> void:
	_session_id += 1
	_base_consumable_mode = false
	_expedition_mode = true
	_expedition_category = ExpeditionCategory.LOOT
	_expedition_loot = backpack
	_consumable_snapshot = consumable_view.consumables if consumable_view != null else null
	_exp_hp_current = consumable_view.current_hp if consumable_view != null else 0.0
	_exp_hp_max = consumable_view.max_hp if consumable_view != null else 0.0
	_exp_can_operate = consumable_view.can_operate if consumable_view != null else false
	_selected_unequipped_id = &""
	_selected_slot_index = 0
	_detail_slot_index = -1
	_swap_source_slot = -1
	_last_detail_key = ""
	_reset_shared_labels()
	_hide_consumable_controls()
	_stop_animations()
	_set_menu_feedback("", false)
	_combat_cards.assign(combat_cards)
	_build_inventory(_expedition_loot)
	if not progress.is_empty():
		var detail := "撤离进度  %d / %d" % [progress.earned, progress.required]
		if progress.unlocked:
			detail = "升降梯已解锁"
		%ExtractionProgress.text = "随身魂  %d    %s" % [progress.balance, detail]
		%ExtractionProgress.show()
	_apply_expedition_category_state(false)
	_show_backpack()
	show()
	_backpack_tab.grab_focus()
	_play_open_animation()


# 同步撤下界面并释放本次展示数据与拖拽会话，避免阻塞探索或残留拖拽提交。
func close_menu() -> void:
	_session_id += 1
	_base_consumable_mode = false
	_expedition_mode = false
	_expedition_loot = null
	_exp_can_operate = false
	_consumable_snapshot = null
	_swap_source_slot = -1
	_last_detail_key = ""
	_hide_consumable_controls()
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
	_backpack_tab.set_pressed_no_signal(true)
	_weapon_tab.set_pressed_no_signal(false)
	%BackpackTabInk.show()
	%WeaponTabInk.hide()
	BrassSkin.refresh_button(_backpack_tab)
	BrassSkin.refresh_button(_weapon_tab)
	BrassSkin.refresh_button(%CloseButton)
	if _base_consumable_mode:
		%CategoryBar.hide()
		%UseConsumableButton.hide()
		%EmptyState.hide()
		%QuickBarPanel.show()
		_refresh_consumable_view(false)
	elif _expedition_mode:
		_apply_expedition_category_state(false)
	else:
		%CategoryBar.hide()
		%UseConsumableButton.hide()
		%QuickBarPanel.hide()
		%EmptyState.visible = _loot_list.get_child_count() == 0
	if switching:
		_play_page_animation(_backpack_page)


# 武器页沿用只读牌组，重复点击页签不重建卡牌。
func _show_weapon() -> void:
	_weapon_tab.set_pressed_no_signal(true)
	%QuickBarPanel.hide()
	%CategoryBar.hide()
	%UseConsumableButton.hide()
	%ConsumableEmptyHint.hide()
	if _weapon_view.visible:
		return
	_backpack_page.hide()
	%EmptyState.hide()
	%Footer.hide()
	_backpack_tab.set_pressed_no_signal(false)
	%BackpackTabInk.hide()
	%WeaponTabInk.show()
	BrassSkin.refresh_button(_backpack_tab)
	BrassSkin.refresh_button(_weapon_tab)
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


# 处理快捷槽操作结果：无论成败均用权威快照恢复显示，失败显示真实原因。
func display_consumable_result(result: ConsumableContracts.ConsumableActionResult, action_kind: String = "") -> void:
	_swap_source_slot = -1
	if result == null:
		_set_menu_feedback("操作失败：未收到结果。", true)
		return
	if result.snapshot == null:
		_consumable_snapshot = null
		if _base_consumable_mode:
			_refresh_consumable_view(false)
		_set_menu_feedback(result.error if result.error != "" else "消耗品数据不可用。", true)
		return
	_consumable_snapshot = result.snapshot
	if _base_consumable_mode:
		_refresh_consumable_view(false)
	if not result.success:
		_set_menu_feedback(result.error if result.error != "" else "操作被拒绝，已按最新数据恢复显示。", true)
		return
	var text := "操作已完成。"
	match action_kind:
		"equip":
			text = "快捷槽装备已更新。"
		"unequip":
			text = "已卸下消耗品。"
		"swap":
			text = "已交换快捷槽。"
	_set_menu_feedback(text, false)


# 远征消耗品操作结果：同步最新快照、HP 与反馈文案；失败同样按返回快照恢复显示。
func display_expedition_consumable_result(
	result: ExpeditionConsumableContracts.ExpeditionConsumableResult, _action_kind: String = ""
) -> void:
	_swap_source_slot = -1
	if result == null or result.snapshot == null or result.snapshot.consumables == null:
		_consumable_snapshot = null
		_exp_can_operate = false
		if _is_consumable_view_active():
			_refresh_consumable_view(false)
		_set_menu_feedback("操作失败：消耗品数据不可用。", true)
		return
	_consumable_snapshot = result.snapshot.consumables
	_exp_hp_current = result.snapshot.current_hp
	_exp_hp_max = result.snapshot.max_hp
	_exp_can_operate = result.snapshot.can_operate
	_refresh_hp_label()
	if _expedition_mode and _is_consumable_view_active() and _backpack_page.visible:
		_refresh_consumable_view(false)
	if not result.success:
		_set_menu_feedback(result.error if result.error != "" else "操作被拒绝，已按最新数据恢复显示。", true)
		return
	_set_menu_feedback(result.message if result.message != "" else "操作已完成。", false)


func _is_consumable_view_active() -> bool:
	return _base_consumable_mode or (_expedition_mode and _expedition_category == ExpeditionCategory.CONSUMABLE)


func _show_expedition_loot_category() -> void:
	_show_expedition_category(ExpeditionCategory.LOOT)


func _show_expedition_consumable_category() -> void:
	_show_expedition_category(ExpeditionCategory.CONSUMABLE)


func _show_expedition_category(category: int) -> void:
	if not _expedition_mode:
		return
	if _expedition_category == category:
		# 重复点击同分类只恢复页签状态，不重建列表。
		_apply_expedition_category_state(false)
		return
	_expedition_category = category
	_detail_slot_index = -1
	_swap_source_slot = -1
	_last_detail_key = ""
	_apply_expedition_category_state(true)


func _apply_expedition_category_state(category_changed: bool) -> void:
	if not _expedition_mode:
		return
	%CategoryBar.show()
	var consumable_cat := _expedition_category == ExpeditionCategory.CONSUMABLE
	%LootCategoryButton.set_pressed_no_signal(not consumable_cat)
	%ConsumableCategoryButton.set_pressed_no_signal(consumable_cat)
	(%LootCategoryButton.get_node("InkLine") as Control).visible = not consumable_cat
	(%ConsumableCategoryButton.get_node("InkLine") as Control).visible = consumable_cat
	BrassSkin.refresh_button(%LootCategoryButton)
	BrassSkin.refresh_button(%ConsumableCategoryButton)
	BrassSkin.refresh_button(%CloseButton)
	_refresh_hp_label()
	if consumable_cat:
		_refresh_consumable_view(false)
		%UseConsumableButton.show()
		_refresh_expedition_use_button()
		return
	_reset_shared_labels()
	if category_changed:
		_build_inventory(_expedition_loot)
	%Inventory.visible = _expedition_loot != null or _loot_list.get_child_count() > 0
	%ListHeader.visible = _loot_list.get_child_count() > 0
	%InkDivider.visible = _loot_list.get_child_count() > 0
	%Capacity.visible = _expedition_loot != null
	%Detail.visible = _loot_list.get_child_count() > 0
	%Action.visible = _loot_list.get_child_count() > 0
	%EmptyState.visible = _loot_list.get_child_count() == 0
	%QuickBarPanel.hide()
	%UseConsumableButton.hide()
	%ConsumableEmptyHint.hide()
	%ConsumableIconPlaceholder.hide()


func _refresh_hp_label() -> void:
	var label := get_node_or_null("%ExpeditionHpLabel") as Label
	if label != null:
		label.text = "HP %s / %s" % [_hp_text(_exp_hp_current), _hp_text(_exp_hp_max)]


func _hp_text(value: float) -> String:
	return String.num(value, 1).trim_suffix(".0")


func _has_all_slot_nodes() -> bool:
	for node_name in ["%Slot1", "%Slot2", "%Slot3", "%Slot4"]:
		var node := get_node_or_null(node_name)
		if node == null or not node.has_method("setup_slot") or not node.has_method("setup_unavailable"):
			return false
	return true


func _reset_shared_labels() -> void:
	if not _expedition_mode:
		%ExtractionProgress.hide()
	%ListHeader.get_node("Label").text = "随身物品"
	%ListHeader.get_node("WeightHeading").text = "总重量"
	%Weight.get_parent().get_node("WeightTitle").text = "随身承重"
	%FactLabels.text = "数量\n单件重量\n总重量"
	%Action.text = "鼠标左键   查看详情"
	if _orig_fact_settings != null:
		%FactLabels.label_settings = _orig_fact_settings
		%FactValues.label_settings = _orig_fact_settings
	%ItemDetails.add_theme_constant_override("separation", _orig_detail_sep)
	if _content_vbox != null:
		_content_vbox.add_theme_constant_override("separation", _orig_content_sep)
	%ConsumableIconPlaceholder.custom_minimum_size = Vector2(0, 110)
	var quick_header := get_node_or_null("%QuickBarPanel/HeaderLabel") as Label
	if quick_header != null:
		quick_header.text = "快捷装备槽（槽位 1–4 · 基地内仅管理不可使用）"


func _hide_consumable_controls() -> void:
	if is_inside_tree() or %QuickBarPanel != null:
		%QuickBarPanel.hide()
		%CategoryBar.hide()
		%UseConsumableButton.hide()
		%ConsumableIconPlaceholder.hide()
		%ConsumableEmptyHint.hide()


func _refresh_consumable_view(reset_scroll: bool = false) -> void:
	if not _is_consumable_view_active():
		return
	_ensure_valid_selection()
	%Inventory.show()
	%ListHeader.show()
	%InkDivider.show()
	%Capacity.show()
	%Detail.show()
	%Action.show()
	%EmptyState.hide()
	%QuickBarPanel.show()
	%CategoryBar.visible = _expedition_mode
	%UseConsumableButton.visible = _expedition_mode
	var quick_header := get_node_or_null("%QuickBarPanel/HeaderLabel") as Label
	if quick_header != null:
		quick_header.text = (
			"快捷装备槽（槽位 1–4 · 探索可用，用后清槽不自动补位）"
			if _expedition_mode else "快捷装备槽（槽位 1–4 · 基地内仅管理不可使用）"
		)
	%ListHeader.get_node("Label").text = "背包未装备消耗品"
	%ListHeader.get_node("QuantityTitle").text = "数量"
	%ListHeader.get_node("WeightHeading").text = "治疗"
	%Weight.get_parent().get_node("WeightTitle").text = "消耗品容量"
	if _compact_fact_settings != null:
		%FactLabels.label_settings = _compact_fact_settings
		%FactValues.label_settings = _compact_fact_settings
	%ItemDetails.add_theme_constant_override("separation", 8 if _expedition_mode else 12)
	if _content_vbox != null:
		_content_vbox.add_theme_constant_override("separation", 28)
	%ConsumableIconPlaceholder.custom_minimum_size = Vector2(0, 44 if _expedition_mode else 64)
	if _consumable_snapshot != null:
		%Weight.text = "%d / %d 件" % [_consumable_snapshot.total_carried_count, _consumable_snapshot.capacity]
		%WeightBar.max_value = maxf(float(_consumable_snapshot.capacity), 1.0)
		%WeightBar.value = _consumable_snapshot.total_carried_count
		%Full.visible = _consumable_snapshot.total_carried_count >= _consumable_snapshot.capacity
	else:
		%Weight.text = "不可用"
		%WeightBar.value = 0
		%Full.visible = false
	var prev_scroll := _items_scroll.scroll_vertical
	_clear_items()
	_item_selection = ButtonGroup.new()
	var items: Array = _consumable_snapshot.backpack_unequipped_items if _consumable_snapshot != null else []
	var selected_row: ItemRow = null
	for item in items:
		var row: ItemRow = item_row_scene.instantiate()
		row.button_group = _item_selection
		row.set_meta("consumable_id", item.content_id)
		_loot_list.add_child(row)
		row.get_node("Content/ItemName").text = item.display_name
		row.get_node("Content/Quantity").text = "×%d" % item.quantity
		row.get_node("Content/TotalWeight").text = "%d HP" % item.heal_amount
		row.accessibility_name = "%s，未装备 %d 件，恢复 %d HP" % [item.display_name, item.quantity, item.heal_amount]
		row.tooltip_text = "恢复 %d HP，冷却 %d 逻辑时间" % [item.heal_amount, item.cooldown_duration]
		row.set_drag_forwarding(
			Callable(self, "_begin_unequipped_drag").bind(item.content_id, row),
			_can_backpack_drop,
			_receive_backpack_drop
		)
		row.pressed.connect(_on_unequipped_row_pressed.bind(item.content_id))
		if _detail_slot_index == -1 and item.content_id == _selected_unequipped_id:
			selected_row = row
	if selected_row != null and _detail_slot_index == -1:
		selected_row.button_pressed = true
	elif selected_row == null and _detail_slot_index == -1 and _loot_list.get_child_count() > 0:
		var first_row := _loot_list.get_child(0) as ItemRow
		first_row.button_pressed = true
	%ConsumableEmptyHint.text = (
		"背包暂无未装备消耗品（已装备物品见下方快捷槽）" if _has_any_slot_item()
		else "背包暂无未装备消耗品"
	)
	%ConsumableEmptyHint.visible = _consumable_snapshot != null and items.is_empty()
	_update_slot_views()
	_refresh_consumable_detail()
	_refresh_slot_action_buttons()
	if reset_scroll:
		_items_scroll.scroll_vertical = 0
	else:
		call_deferred("_restore_items_scroll", prev_scroll)


func _restore_items_scroll(value: int) -> void:
	if is_instance_valid(_items_scroll) and is_inside_tree():
		_items_scroll.scroll_vertical = value


func _has_any_slot_item() -> bool:
	if _consumable_snapshot == null:
		return false
	for i in 4:
		if _consumable_snapshot.get_slot_view(i) != null:
			return true
	return false


func _ensure_valid_selection() -> void:
	_selected_slot_index = clampi(_selected_slot_index, 0, 3)
	if _consumable_snapshot == null:
		_selected_unequipped_id = &""
		_detail_slot_index = -1
		return
	var items := _consumable_snapshot.backpack_unequipped_items
	var has_selected_unequipped := _selected_unequipped_id != &"" and _consumable_snapshot.get_backpack_unequipped_quantity(_selected_unequipped_id) > 0
	if not has_selected_unequipped:
		_selected_unequipped_id = items[0].content_id if not items.is_empty() else &""
	if _detail_slot_index >= 0 and _detail_slot_index < 4:
		return
	_detail_slot_index = -1
	if _selected_unequipped_id != &"":
		return
	for i in 4:
		if _consumable_snapshot.get_slot_view(i) != null:
			_detail_slot_index = i
			_selected_slot_index = i
			break


func _update_slot_views() -> void:
	for i in _slot_views.size():
		var slot_node = _slot_views[i]
		if _consumable_snapshot == null:
			slot_node.setup_unavailable(i)
		else:
			slot_node.setup_slot(i, _consumable_snapshot.get_slot_view(i), i == _selected_slot_index)


func _refresh_consumable_detail() -> void:
	_clear_yield_children()
	%Detail.show()
	if _consumable_snapshot == null:
		%ItemName.text = "消耗品数据不可用"
		%ItemIcon.hide()
		%ItemIcon.texture = null
		%ConsumableIconPlaceholder.text = "[读取失败]"
		%ConsumableIconPlaceholder.show()
		%FactLabels.text = "状态"
		%FactValues.text = "读取失败"
		%YieldHeading.text = "说明"
		_add_detail_hint("请关闭菜单后重试，或切换武器页查看牌组。")
		return
	if _detail_slot_index >= 0 and _detail_slot_index < 4:
		var slot_view := _consumable_snapshot.get_slot_view(_detail_slot_index)
		if slot_view == null:
			%ItemName.text = "槽位 %d（空）" % (_detail_slot_index + 1)
			%ItemIcon.hide()
			%ItemIcon.texture = null
			%ConsumableIconPlaceholder.text = "[空槽]"
			%ConsumableIconPlaceholder.show()
			%FactLabels.text = "位置\n状态"
			%FactValues.text = "快捷槽 %d\n空" % (_detail_slot_index + 1)
			%YieldHeading.text = "槽位提示"
			_add_detail_hint(
				"空槽不可使用；可拖入未装备道具。" if _expedition_mode
				else "从左侧选中未装备消耗品后点「装备/替换」，或直接把物品拖入该槽。"
			)
			_play_detail_if_changed("slot_empty:%d" % _detail_slot_index)
			return
		var slot_hint := (
			"点「使用血针」用后清槽，或拖回左侧卸下。"
			if _expedition_mode else "可拖回左侧未装备区卸下，或点下方「卸下」。"
		)
		_fill_item_detail(slot_view, "快捷槽 %d" % (_detail_slot_index + 1), slot_hint)
		_play_detail_if_changed("slot:%d:%s" % [_detail_slot_index, String(slot_view.content_id)])
		return
	var item_view: ConsumableContracts.ConsumableItemView = null
	for item in _consumable_snapshot.backpack_unequipped_items:
		if item.content_id == _selected_unequipped_id:
			item_view = item
			break
	if item_view == null:
		%ItemName.text = "背包暂无消耗品"
		%ItemIcon.hide()
		%ItemIcon.texture = null
		%ConsumableIconPlaceholder.text = "[空]"
		%ConsumableIconPlaceholder.show()
		%FactLabels.text = "背包持有"
		%FactValues.text = "0 件"
		%YieldHeading.text = "消耗品说明"
		_add_detail_hint(
			"当前无未装备血针，可选槽内使用。"
			if _expedition_mode else "基地内不可使用治疗道具；请前往基地仓库取出消耗品。"
		)
		_play_detail_if_changed("empty_all")
		return
	var item_hint := (
		"点「使用血针」使用，或拖入下方槽位。"
		if _expedition_mode else "选中目标槽后点「装备/替换」，或直接拖入下方槽位。"
	)
	_fill_item_detail(item_view, "背包（未装备）", item_hint)
	_play_detail_if_changed("item:%s" % String(item_view.content_id))


func _fill_item_detail(view: ConsumableContracts.ConsumableItemView, position_text: String, hint: String) -> void:
	%ItemName.text = view.display_name
	if view.icon != null:
		%ItemIcon.texture = view.icon
		%ItemIcon.show()
		%ConsumableIconPlaceholder.hide()
	else:
		%ItemIcon.texture = null
		%ItemIcon.hide()
		%ConsumableIconPlaceholder.text = "[消耗品]"
		%ConsumableIconPlaceholder.show()
	%FactLabels.text = "位置\n背包持有\n未装备\n恢复生命\n冷却时长"
	%FactValues.text = "%s\n%d 件\n%d 件\n%d HP\n%d 逻辑时间" % [
		position_text,
		_consumable_snapshot.get_backpack_total(view.content_id),
		_consumable_snapshot.get_backpack_unequipped_quantity(view.content_id),
		view.heal_amount,
		view.cooldown_duration,
	]
	if _expedition_mode:
		%FactLabels.text += "\n当前生命"
		%FactValues.text += "\n%s / %s HP" % [_hp_text(_exp_hp_current), _hp_text(_exp_hp_max)]
	%YieldHeading.text = "消耗品说明"
	_add_detail_hint(
		"探索用药无冷却，满血拒绝不扣道具。"
		if _expedition_mode else "固定恢复治疗道具，基地内仅管理、不可在此使用。"
	)
	_add_detail_hint(hint)


func _clear_yield_children() -> void:
	for child in %ItemYield.get_children():
		%ItemYield.remove_child(child)
		child.queue_free()


func _add_detail_hint(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.label_settings = _compact_hint_settings if _is_consumable_view_active() and _compact_hint_settings != null else %FactLabels.label_settings
	%ItemYield.add_child(label)


func _play_detail_if_changed(key: String) -> void:
	if key != _last_detail_key:
		_last_detail_key = key
		%Detail.scroll_vertical = 0
		if is_visible_in_tree():
			_play_detail_animation()


func _refresh_slot_action_buttons() -> void:
	var has_snap := _consumable_snapshot != null
	%EquipSlotButton.text = "装备/替换到槽 %d" % (_selected_slot_index + 1)
	%UnequipSlotButton.text = "卸下槽 %d" % (_selected_slot_index + 1)
	%SwapSlotButton.text = "取消交换" if _swap_source_slot >= 0 else "交换选中槽"
	%SwapSlotButton.add_theme_color_override("font_color", Color(1.0, 0.9, 0.62) if _swap_source_slot >= 0 else Color.WHITE)
	%EquipSlotButton.disabled = (
		not has_snap or _selected_slot_index < 0 or _selected_slot_index > 3
		or _selected_unequipped_id == &""
		or (has_snap and _consumable_snapshot.get_backpack_unequipped_quantity(_selected_unequipped_id) < 1)
	)
	%UnequipSlotButton.disabled = not has_snap or (has_snap and _consumable_snapshot.get_slot_view(_selected_slot_index) == null)
	%SwapSlotButton.disabled = not has_snap
	if _expedition_mode:
		%EquipSlotButton.disabled = %EquipSlotButton.disabled or not _exp_can_operate
		%UnequipSlotButton.disabled = %UnequipSlotButton.disabled or not _exp_can_operate
		%SwapSlotButton.disabled = %SwapSlotButton.disabled or not _exp_can_operate
	if _expedition_mode and _is_consumable_view_active() and _backpack_page.visible:
		%UseConsumableButton.show()
		_refresh_expedition_use_button()
	else:
		%UseConsumableButton.hide()
	var source_text := String(_selected_unequipped_id.get_slice("/", 1)) if _selected_unequipped_id != &"" else "无"
	if _consumable_snapshot != null and _selected_unequipped_id != &"":
		for item in _consumable_snapshot.backpack_unequipped_items:
			if item.content_id == _selected_unequipped_id:
				source_text = item.display_name
				break
	%Action.text = "未装备源：%s   目标槽：%d" % [source_text, _selected_slot_index + 1]
	for button: Button in [%EquipSlotButton, %UnequipSlotButton, %SwapSlotButton, %UseConsumableButton]:
		InkStyle.refresh_button_style(button)
		BrassSkin.refresh_button(button)


# 使用按钮按当前详情目标启用；满血不禁用以让玩家看到明确拒绝原因。
func _refresh_expedition_use_button() -> void:
	var has_target := false
	if _consumable_snapshot != null:
		if _detail_slot_index >= 0 and _detail_slot_index < 4 and _consumable_snapshot.get_slot_view(_detail_slot_index) != null:
			has_target = true
		elif _selected_unequipped_id != &"" and _consumable_snapshot.get_backpack_unequipped_quantity(_selected_unequipped_id) >= 1:
			has_target = true
	%UseConsumableButton.disabled = _consumable_snapshot == null or not _exp_can_operate or not has_target
	InkStyle.refresh_button_style(%UseConsumableButton)
	BrassSkin.refresh_button(%UseConsumableButton)


func _on_use_consumable_button_pressed() -> void:
	if _consumable_snapshot == null:
		_set_menu_feedback("消耗品数据不可用。", true)
		return
	var rev := _consumable_snapshot.revision
	if _detail_slot_index >= 0 and _detail_slot_index < 4 and _consumable_snapshot.get_slot_view(_detail_slot_index) != null:
		consumable_use_requested.emit(ExpeditionConsumableContracts.ExpeditionConsumableUseRequest.for_slot(_detail_slot_index, rev))
		return
	if _selected_unequipped_id != &"" and _consumable_snapshot.get_backpack_unequipped_quantity(_selected_unequipped_id) >= 1:
		consumable_use_requested.emit(
			ExpeditionConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(_selected_unequipped_id, rev)
		)
		return
	_set_menu_feedback("请先选择要使用的血针或快捷槽。", true)


func _set_menu_feedback(text: String, is_error: bool) -> void:
	%ConsumableFeedback.add_theme_color_override("font_color", Color(1.0, 0.62, 0.52) if is_error else Color(1.0, 1.0, 1.0))
	%ConsumableFeedback.text = text
	%ConsumableFeedback.modulate.a = 1.0


func _on_unequipped_row_pressed(id: StringName) -> void:
	if _consumable_snapshot == null:
		return
	_selected_unequipped_id = id
	_detail_slot_index = -1
	_swap_source_slot = -1
	_refresh_consumable_detail()
	_refresh_slot_action_buttons()


func _on_slot_pressed(slot_index: int) -> void:
	if _consumable_snapshot == null or slot_index < 0 or slot_index > 3:
		return
	if _swap_source_slot >= 0:
		var source := _swap_source_slot
		_swap_source_slot = -1
		if slot_index != source:
			consumable_swap_requested.emit(
				ConsumableContracts.ConsumableSwapRequest.new(source, slot_index, _consumable_snapshot.revision)
			)
		else:
			_set_menu_feedback("已取消交换，槽位未改变。", false)
		_update_slot_views()
		_refresh_slot_action_buttons()
		return
	_selected_slot_index = slot_index
	_detail_slot_index = slot_index
	_update_slot_views()
	_refresh_consumable_detail()
	_refresh_slot_action_buttons()


func _on_equip_button_pressed() -> void:
	if _consumable_snapshot == null or _selected_unequipped_id == &"" or _selected_slot_index < 0 or _selected_slot_index > 3:
		_set_menu_feedback("请先选择未装备消耗品与目标槽位。", true)
		return
	if _consumable_snapshot.get_backpack_unequipped_quantity(_selected_unequipped_id) < 1:
		_set_menu_feedback("所选消耗品未装备数量不足。", true)
		return
	consumable_equip_requested.emit(
		ConsumableContracts.ConsumableEquipRequest.new(_selected_unequipped_id, _selected_slot_index, _consumable_snapshot.revision)
	)


func _on_unequip_button_pressed() -> void:
	if _consumable_snapshot == null or _consumable_snapshot.get_slot_view(_selected_slot_index) == null:
		_set_menu_feedback("所选槽位为空或数据不可用。", true)
		return
	consumable_unequip_requested.emit(
		ConsumableContracts.ConsumableUnequipRequest.new(_selected_slot_index, _consumable_snapshot.revision)
	)


func _on_swap_button_pressed() -> void:
	if _consumable_snapshot == null:
		return
	if _swap_source_slot >= 0:
		_swap_source_slot = -1
		_refresh_slot_action_buttons()
		_set_menu_feedback("已取消交换，槽位未改变。", false)
		return
	_swap_source_slot = _selected_slot_index
	_detail_slot_index = _swap_source_slot
	_refresh_consumable_detail()
	_refresh_slot_action_buttons()
	_set_menu_feedback("交换选取中：请点击另一槽位完成交换，再点本按钮取消。", false)


func _make_unequipped_payload(id: StringName) -> Dictionary:
	if _consumable_snapshot == null or _consumable_snapshot.get_backpack_unequipped_quantity(id) < 1:
		return {}
	var label := String(id)
	for item in _consumable_snapshot.backpack_unequipped_items:
		if item.content_id == id:
			label = item.display_name
			break
	return {"kind": "consumable_unequipped", "panel": get_instance_id(), "session": _session_id, "item_id": id, "label": label}


func _make_slot_payload(slot_index: int) -> Dictionary:
	if _consumable_snapshot == null:
		return {}
	var view := _consumable_snapshot.get_slot_view(slot_index)
	if view == null:
		return {}
	return {"kind": "consumable_slot", "panel": get_instance_id(), "session": _session_id, "slot": slot_index, "item_id": view.content_id, "label": view.display_name}


func _begin_unequipped_drag(_pos: Vector2, id: StringName, row: Control) -> Variant:
	var payload := _make_unequipped_payload(id)
	if payload.is_empty() or not is_visible_in_tree() or not _backpack_page.visible:
		return null
	_attach_drag_preview(row, String(payload["label"]))
	return payload


func _begin_slot_drag(_pos: Vector2, slot_index: int, slot_node: Control) -> Variant:
	var payload := _make_slot_payload(slot_index)
	if payload.is_empty() or not is_visible_in_tree() or not _backpack_page.visible:
		return null
	_attach_drag_preview(slot_node, String(payload["label"]))
	return payload


func _attach_drag_preview(source: Control, text: String) -> void:
	var preview := Label.new()
	preview.text = text
	preview.add_theme_font_size_override("font_size", 22)
	preview.add_theme_color_override("font_color", Color.WHITE)
	InkStyle.apply_label(preview, &"body")
	source.set_drag_preview(preview)


func _can_slot_drop(_pos: Vector2, data: Variant, slot_index: int) -> bool:
	if not _drag_context_valid(data) or slot_index < 0 or slot_index > 3:
		return false
	var kind = data.get("kind")
	if kind == "consumable_unequipped":
		var raw_id = data.get("item_id")
		if not (raw_id is String or raw_id is StringName):
			return false
		return _consumable_snapshot.get_backpack_unequipped_quantity(StringName(raw_id)) > 0
	if kind == "consumable_slot":
		var raw_slot = data.get("slot")
		if not (raw_slot is int) or raw_slot < 0 or raw_slot >= 4 or raw_slot == slot_index:
			return false
		return _consumable_snapshot.get_slot_view(raw_slot) != null
	return false


func _receive_slot_drop(_pos: Vector2, data: Variant, slot_index: int) -> void:
	if not _can_slot_drop(_pos, data, slot_index) or _consumable_snapshot == null:
		return
	var rev := _consumable_snapshot.revision
	if data.get("kind") == "consumable_unequipped":
		consumable_equip_requested.emit(ConsumableContracts.ConsumableEquipRequest.new(data["item_id"], slot_index, rev))
	elif data.get("kind") == "consumable_slot":
		consumable_swap_requested.emit(ConsumableContracts.ConsumableSwapRequest.new(int(data["slot"]), slot_index, rev))


func _can_backpack_drop(_pos: Vector2, data: Variant) -> bool:
	if not (is_visible_in_tree() and _is_consumable_view_active() and _backpack_page.visible and _consumable_snapshot != null and data is Dictionary):
		return false
	if _expedition_mode and not _exp_can_operate:
		return false
	if data.get("kind") != "consumable_slot" or data.get("panel") != get_instance_id():
		return false
	var ses = data.get("session")
	if not (ses is int) or ses != _session_id:
		return false
	var raw_slot = data.get("slot")
	if not (raw_slot is int) or raw_slot < 0 or raw_slot >= 4:
		return false
	return _consumable_snapshot.get_slot_view(raw_slot) != null


func _receive_backpack_drop(_pos: Vector2, data: Variant) -> void:
	if not _can_backpack_drop(_pos, data) or _consumable_snapshot == null:
		return
	consumable_unequip_requested.emit(
		ConsumableContracts.ConsumableUnequipRequest.new(int(data["slot"]), _consumable_snapshot.revision)
	)


func _drag_context_valid(data: Variant) -> bool:
	if not (is_visible_in_tree() and _is_consumable_view_active() and _backpack_page.visible and _consumable_snapshot != null and data is Dictionary):
		return false
	if _expedition_mode and not _exp_can_operate:
		return false
	if data.get("panel") != get_instance_id():
		return false
	var ses = data.get("session")
	return ses is int and ses == _session_id
