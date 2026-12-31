## 远征开发修改器，负责两级分类、暂停、拖动与视觉预设。
## 玩家页与战斗 UI 页只提交操作意图并展示协调链返回的结果。
extends CanvasLayer

signal movement_speed_requested(walk: float, sprint: float)
signal stamina_settings_requested(settings: Dictionary)
signal stamina_restore_requested
signal stamina_style_requested(settings: Dictionary)
signal debug_refresh_requested
signal debug_value_requested(id: String, raw: String)
signal debug_toggle_requested(id: String, enabled: bool)
signal combat_layout_refresh_requested
signal combat_layout_change_requested(layout: CombatUILayoutType)

enum Category { RENDER, HANDS, PLAYER, COMBAT_UI }

const RenderTuning = preload("res://addons/runtime_tuner/RenderTuning.gd")
const TuningPreset = preload("res://addons/runtime_tuner/TuningPreset.gd")
const CombatUITuningScript = preload("res://addons/runtime_tuner/CombatUITuning.gd")
const CombatUILayoutType = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatUILayout.gd")
const ROW = preload("res://addons/runtime_tuner/TuningRow.tscn")
const InkStyle = preload("res://UI/InkTextStyle.gd")

@export var world_root: Node
@export var world_environment: WorldEnvironment
@export var world_visual: WorldVisual
@export var visual_only: bool = false
# 测试隔离专用路径覆盖；为空时使用正式预设路径。
var visual_preset_path_override: String = ""
const MOVEMENT_PATH := "user://movement_tuning.cfg"
var _movement_path := MOVEMENT_PATH
var _movement_rows := {}
var _movement_values := {}
const Stamina = preload("res://ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/ExplorationStamina.gd")
var _stamina_config := {}
var _stamina_summary: Label
const StaminaBar = preload("res://ExpeditionSystem/UISystem/Scripts/ExplorationStaminaBar.gd")
var _bar_rows := {}
var _bar_style := {}

@onready var _group: OptionButton = $Blocker/Frame/Body/Navigation/Group
@onready var _page: OptionButton = $Blocker/Frame/Body/Navigation/Page
@onready var _text_tabs: TabContainer = $Blocker/Frame/Body/Text
var _navigation := {}
var _last_page := {}
var _text_path := "user://ink_text_tuning.cfg"
var _text_rows := {}
var _weight: OptionButton
var _dark_example: Label

@onready var _frame: PanelContainer = $Blocker/Frame
@onready var _body: VBoxContainer = $Blocker/Frame/Body
@onready var _tabs: TabContainer = $Blocker/Frame/Body/Tabs
@onready var _category: TabBar = $Blocker/Frame/Body/Category
@onready var _hands: TabContainer = $Blocker/Frame/Body/Hands
@onready var _player: TabContainer = $Blocker/Frame/Body/Player
@onready var _combat_tuning: TabContainer = $Blocker/Frame/Body/CombatUI
@onready var _status: Label = $Blocker/Frame/Body/Status

var _render: RenderTuning
var _preset := TuningPreset.new()
var _rows: Dictionary = {}
var _delay_row: Control
var _delay_reset: Button
var _paused_before: bool
var _mouse_before: Input.MouseMode
var _focus_before: Control
var _dragging := false
var _placed_for_hands := false
var _fields: Dictionary[String, LineEdit] = {}
var _labels: Dictionary[String, Label] = {}
var _edits: Array[Button] = []
var _switches: Dictionary[String, CheckButton] = {}
var _clear: Button
var _visual_status := ""
var _distance_rows: Dictionary[String, VBoxContainer] = {}
var _distance_summary: Label
var _distance_reset: Button
var _combat_ui: CombatUITuningScript
var _combat_rows: Dictionary = {}
var _combat_status: Label
var _combat_layout_ready := false
var _combat_pages: Dictionary = {}
var _combat_reset_buttons: Dictionary = {}
var _combat_pending_message := ""
var _combat_result_serial := 0
var _open_allowed := true
var _visual_controls_ready := false

# 发布构建移除调试界面；正式视觉由场景 WorldVisual 独立持有。
func _ready() -> void:
	hide()
	if not OS.is_debug_build():
		queue_free()
		return
	if not is_instance_valid(world_visual):
		push_error("[RuntimeTuner] 缺少场景 WorldVisual 引用，无法启动调试面板")
		queue_free()
		return
	if world_visual.is_initialized():
		_initialize_visual_controls()
	elif world_visual.is_initialization_complete():
		push_error("[RuntimeTuner] 场景视觉初始化失败，调试面板不可用：" + world_visual.get_initialization_error())
		queue_free()
		return
	elif not world_visual.visual_initialized.is_connected(_on_world_visual_initialized):
		world_visual.visual_initialized.connect(_on_world_visual_initialized, CONNECT_ONE_SHOT)

# WorldVisual 晚于本节点完成初始化时复用其结果；失败时不创建第二套渲染实例。
func _on_world_visual_initialized(success: bool) -> void:
	if not is_inside_tree() or _visual_controls_ready:
		return
	if not success or not is_instance_valid(world_visual) or not world_visual.is_initialized():
		push_error("[RuntimeTuner] 场景视觉初始化未完成，调试面板不可用")
		queue_free()
		return
	_initialize_visual_controls()

# 根据当前 WorldVisual 的有效参数构建调试控件；不拥有也不释放渲染实例。
func _initialize_visual_controls() -> void:
	if _visual_controls_ready or not is_inside_tree() or not OS.is_debug_build():
		return
	if not is_instance_valid(world_visual) or not world_visual.is_initialized():
		return
	_render = world_visual.get_render_tuning()
	if _render == null:
		push_error("[RuntimeTuner] WorldVisual 未提供有效渲染实例")
		queue_free()
		return
	_visual_controls_ready = true
	_combat_ui = CombatUITuningScript.new()
	var categories: Array[String] = ["渲染调整", "手部调整"]
	if not visual_only:
		categories = ["渲染调整", "手部调整", "玩家数据", "战斗 UI 调整"]
	for title: String in categories:
		_category.add_tab(title)
	for tabs: TabContainer in [_tabs, _hands, _player, _combat_tuning]:
		tabs.tabs_visible = false
	_build_tabs(_render.get_definitions())
	if not visual_only:
		_build_player_controls()
		_build_combat_pages_shell()
	else:
		_player.visible = false
		_combat_tuning.visible = false
	for tabs: TabContainer in [_tabs, _hands, _player, _combat_tuning]:
		InkStyle.apply_tab_bar(tabs.get_tab_bar(), &"InkBoldSmall")
	InkStyle.apply_tab_bar(_category, &"InkBoldSmall")
	_build_text_controls()
	_build_navigation()
	InkStyle.apply_button(_body.get_node("Top/Close") as Button, &"button")
	for action_name: String in ["Reset", "Load", "Save"]:
		InkStyle.apply_button(_body.get_node("Actions/" + action_name) as Button, &"button")
	_category.tab_changed.connect(_select_category)
	if not visual_only:
		_player.tab_changed.connect(func(_index: int) -> void: debug_refresh_requested.emit())
		_combat_tuning.tab_changed.connect(func(_index: int) -> void: _on_combat_page_selected())
	_body.get_node("Top/Close").pressed.connect(_set_panel_open.bind(false))
	_body.get_node("Top/Title").gui_input.connect(_drag_title)
	_body.get_node("Actions/Save").pressed.connect(_save_preset)
	_body.get_node("Actions/Load").pressed.connect(_load_preset)
	_body.get_node("Actions/Reset").pressed.connect(_reset_defaults)
	if not get_viewport().size_changed.is_connected(_fit_frame):
		get_viewport().size_changed.connect(_fit_frame)
	_fit_frame()
	if not visual_preset_path_override.is_empty():
		if _is_base_visual_profile():
			_preset.base_path = visual_preset_path_override
		else:
			_preset.expedition_path = visual_preset_path_override
	if FileAccess.file_exists(_preset.get_preset_path(_preset_profile())):
		_load_preset()
	if not visual_only:
		combat_layout_refresh_requested.emit()
		if not _combat_layout_ready:
			combat_layout_refresh_requested.emit.call_deferred()

func _is_base_visual_profile() -> bool:
	return is_instance_valid(world_visual) and int(world_visual.get_visual_profile()) == 1

func _preset_profile() -> int:
	return 1 if _is_base_visual_profile() else 0

# 同步模态所有者授予的打开许可；关闭许可时立即收起已打开面板。
func set_open_allowed(allowed: bool) -> void:
	_open_allowed = allowed
	if not allowed and is_inside_tree() and visible:
		_set_panel_open(false)

# 返回调试面板当前是否打开。
func is_panel_open() -> bool:
	return is_inside_tree() and visible

# 物理键兼容不同布局，输入框有焦点时也能关闭；无许可时不能打开。
func _input(event: InputEvent) -> void:
	if not OS.is_debug_build() or not _visual_controls_ready or _render == null:
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_QUOTELEFT or event.keycode == KEY_QUOTELEFT or (visible and event.keycode == KEY_ESCAPE):
		if not visible and not _open_allowed:
			return
		get_viewport().set_input_as_handled()
		_set_panel_open(not visible)

# 仅在打开期间持有暂停与鼠标，保留其他界面的原状态。
func _set_panel_open(opened: bool) -> void:
	if not _visual_controls_ready or not is_inside_tree():
		return
	if opened and not _open_allowed:
		return
	if visible == opened:
		return
	if opened:
		_paused_before = get_tree().paused
		_mouse_before = Input.mouse_mode
		_focus_before = get_viewport().gui_get_focus_owner()
		if _focus_before:
			_focus_before.release_focus()
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		show()
		_select_page(_page.selected)
		_fit_frame()
	else:
		for picker: OptionButton in [_group, _page, _weight]:
			picker.get_popup().hide()
		_dragging = false
		hide()
		get_tree().paused = _paused_before
		Input.mouse_mode = _mouse_before
		if is_instance_valid(_focus_before) and _focus_before.is_visible_in_tree():
			_focus_before.grab_focus()
		_focus_before = null

# 使用控件局部位移，兼容视口缩放与嵌入式调试窗口。
func _drag_title(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
	elif _dragging and event is InputEventMouseMotion:
		_frame.position += event.relative
		_fit_frame()

# 保证浮窗始终能拖回，按逻辑分辨率计算四分之一宽度。
func _fit_frame() -> void:
	var area := get_viewport().get_visible_rect().size
	_frame.size = Vector2(minf(maxf(area.x * 0.25, 410.0), area.x), area.y * 0.9)
	_frame.position = _frame.position.clamp(Vector2.ZERO, (area - _frame.size).max(Vector2.ZERO))

# 下拉导航只引用已有页面，预设与业务仍由原分类处理。
func _build_navigation() -> void:
	_navigation = {"场景渲染": [], "第一人称": []}
	for tabs: TabContainer in [_tabs, _hands]:
		var group := "场景渲染" if tabs == _tabs else "第一人称"
		for index in tabs.get_tab_count():
			var title := tabs.get_tab_title(index)
			_navigation[group].append([tabs, index, "卡通着色" if title == "Shader" else title])
	if not visual_only:
		_navigation["玩家"] = [[_player, 0, "基础属性"], [_player, 1, "随身资源"]]
		_navigation["探索"] = [[_player, 4, "移动与体力"], [_player, 3, "遇敌距离"]]
		_navigation["战斗"] = [[_player, 2, "战斗修改"]]
		for index in _combat_tuning.get_tab_count():
			_navigation["战斗"].append([_combat_tuning, index, _combat_tuning.get_tab_title(index)])
	_navigation["界面"] = [[_text_tabs, 0, "文字样式"]]
	if not visual_only:
		_navigation["界面"].append([_player, 5, "体力条外观"])
	for group in _navigation:
		_group.add_item(group)
	_group.item_selected.connect(_select_group)
	_page.item_selected.connect(_select_page)
	_select_group(0)


# 各分类记住上次页面，切换分类不重建参数行。
func _select_group(index: int) -> void:
	_group.select(index)
	var group := _group.get_item_text(index)
	_page.clear()
	for entry in _navigation[group]:
		_page.add_item(entry[2])
	_select_page(_last_page.get(group, 0))


# 映射到原分类和真实页，文字页单独路由底部操作。
func _select_page(index: int) -> void:
	var group := _group.get_item_text(_group.selected)
	var entry: Array = _navigation[group][index]
	_page.select(index)
	_last_page[group] = index
	var tabs: TabContainer = entry[0]
	if tabs == _text_tabs:
		if _tabs.visible or _hands.visible:
			_visual_status = _status.text
		for section: TabContainer in [_tabs, _hands, _player, _combat_tuning]:
			section.hide()
		_text_tabs.show()
		_body.get_node("Actions").show()
		for button_name in ["Reset", "Load", "Save"]:
			var button := _body.get_node("Actions/" + button_name) as Button
			button.text = {"Reset": "恢复默认", "Load": "读取字体", "Save": "保存字体"}[button_name]
			InkStyle.refresh_button_style(button)
		_status.text = "文字实时预览   ·   基地与远征共用"
		return
	var category := [_tabs, _hands, _player, _combat_tuning].find(tabs)
	tabs.current_tab = entry[1]
	if _category.current_tab == category:
		_select_category(category)
	else:
		_category.current_tab = category


# 使用实际 Ink 样式预览暗底亮字及白底单层反显。
func _build_text_controls() -> void:
	var page := _make_page(_text_tabs, "文字样式")
	for inverse in [false, true]:
		var strip := ColorRect.new()
		strip.color = Color.WHITE if inverse else Color("191917")
		strip.custom_minimum_size.y = 44
		page.add_child(strip)
		var sample := Label.new()
		strip.add_child(sample)
		sample.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		sample.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sample.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		sample.text = "已选中　·　武器架  3/4" if inverse else "预览　·　实战牌组  20/20"
		InkStyle.apply_label(sample)
		if inverse:
			_dark_example = sample
	_weight = OptionButton.new()
	page.add_child(_weight)
	for name_text in ["字重  ·  按原样式", "字重  ·  中等", "字重  ·  粗体", "字重  ·  特粗"]:
		_weight.add_item(name_text)
	_weight.item_selected.connect(func(index: int) -> void: _change_text("weight", index))
	var labels := {"shadow": "亮字阴影", "distance": "阴影偏移（0 自动）", "opacity": "阴影不透明度", "ink": "反白字色（深色）"}
	var defaults := InkStyle.text_defaults()
	for key in labels:
		var row := ROW.instantiate()
		page.add_child(row)
		row.configure({"id": key, "label": labels[key], "initial": defaults[key], "low": 0,
			"high": 8 if key == "distance" else 1, "step": 1.0 if key == "distance" else 0.05})
		row.value_changed.connect(_change_text)
		_text_rows[key] = row
	_refresh_text()
	if FileAccess.file_exists(_text_path):
		_load_text_style()


# 仅提交完整候选值。
func _change_text(key: String, value: Variant) -> void:
	var next := InkStyle.text_style()
	next[key] = value
	_apply_text(next)


# 校验失败时回显最后有效值。
func _apply_text(values: Dictionary) -> void:
	_status.text = "已应用文字样式" if InkStyle.apply_text_style(values) else "参数无效，请使用深色反白字"
	_refresh_text()


# 同步预览与静默控件，不反向触发调参。
func _refresh_text() -> void:
	var values := InkStyle.text_style()
	_weight.select(int(values.weight))
	for key in _text_rows:
		_text_rows[key].set_value_silent(values[key])
	InkStyle.set_inverse_text(_dark_example, true, Color.WHITE)


# 字体独立保存，不覆盖场景或战斗预设。
func _save_text_style() -> void:
	var config := ConfigFile.new()
	config.set_value("ink", "style", InkStyle.text_style())
	_status.text = "文字样式已保存" if config.save(_text_path) == OK else "文字样式保存失败"


# 文件缺失或格式异常不改变当前预览。
func _load_text_style() -> void:
	var config := ConfigFile.new()
	if config.load(_text_path) != OK:
		_status.text = "未读取到文字预设"
		return
	var values: Variant = config.get_value("ink", "style", {})
	_apply_text(values if values is Dictionary else {})


# 按参数定义生成可滚动的标签与折叠分组。
func _build_tabs(definitions: Dictionary) -> void:
	var pages := {}
	var hand_pages := {}
	var sections := {}
	for definition: Dictionary in definitions.values():
		if definition.tab == "手部":
			var group: String = definition.section
			if not hand_pages.has(group):
				hand_pages[group] = _make_page(_hands, group)
			_add_row(hand_pages[group], definition)
			continue
		var tab: String = definition.tab
		if not pages.has(tab):
			pages[tab] = _make_page(_tabs, tab)
		var key: String = tab + "/" + definition.section
		if not sections.has(key):
			var header := Button.new()
			header.flat = true
			header.alignment = HORIZONTAL_ALIGNMENT_LEFT
			header.toggle_mode = true
			header.button_pressed = true
			header.text = "−  " + definition.section
			header.add_theme_color_override("font_pressed_color", Color("83daca"))
			pages[tab].add_child(header)
			InkStyle.apply_button(header, &"button")
			var section := VBoxContainer.new()
			section.add_theme_constant_override("separation", 12)
			pages[tab].add_child(section)
			header.toggled.connect(func(expanded: bool) -> void:
				section.visible = expanded
				header.text = ("−  " if expanded else "+  ") + definition.section
				InkStyle.refresh_button_style(header)
			)
			sections[key] = section
		_add_row(sections[key], definition)

# 仅渲染与手部参数进入视觉预设。
func _add_row(parent: VBoxContainer, definition: Dictionary) -> void:
	var row := ROW.instantiate()
	parent.add_child(row)
	row.configure(definition)
	row.value_changed.connect(_on_value_changed)
	_rows[definition.id] = row

# 各分类有独立的滚动位置与已选子页。
func _make_page(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	scroll.add_child(margin)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	margin.add_child(page)
	return page

# 统一操作按钮尺寸，收到第一次有效快照前禁用。
func _button(parent: Control, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.disabled = true
	button.custom_minimum_size = Vector2(84, 44)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)
	InkStyle.apply_button(button, &"button")
	return button

# 玩家输入保持文本，魂数量不经浮点控件取整。
# 复用战斗页与数值行，动作间隔不写入渲染预设。
func _build_player_controls() -> void:
	var health := _make_page(_player, "基础属性")
	var resources := _make_page(_player, "资源调整")
	var battle := _make_page(_player, "战斗修改")
	_add_field(health, "hp", "输入生命值")
	_edits.append(_button(health, "恢复全部生命", debug_value_requested.emit.bind("heal", "")))
	_add_field(resources, "soul", "输入魂数量")
	var quick := HBoxContainer.new()
	quick.add_theme_constant_override("separation", 8)
	resources.add_child(quick)
	for amount in ["100", "1000", "10000"]:
		_edits.append(_button(quick, "+" + amount, debug_value_requested.emit.bind("add", amount)))
	_add_switch(battle, "enemy_invincible", "敌人无敌", "保留受击反馈，与秒杀互斥")
	_add_switch(battle, "invincible", "玩家无敌", "免疫直接伤害，保留护盾")
	_add_switch(battle, "lethal", "秒杀", "玩家命中时击穿护盾并击杀目标")
	_add_switch(battle, "stamina", "无限体力", "出牌与补牌免体力费用")
	_add_switch(battle, "mana", "无限法力", "出牌免法力费用")
	_delay_row = ROW.instantiate()
	battle.add_child(_delay_row)
	_delay_row.configure({"id": "action_delay", "label": "动作间隔（秒）", "initial": 0.5, "low": 0.0, "high": 1.0, "step": 0.01})
	_delay_row.get_node("Slider").step = 0.05
	_delay_row.value_changed.connect(func(key: String, value: float) -> void:
		debug_value_requested.emit(key, str(value)))
	_delay_reset = _button(battle, "恢复默认间隔", debug_value_requested.emit.bind("action_delay", "0.5"))
	_clear = _button(battle, "关闭全部战斗修改", debug_toggle_requested.emit.bind("clear", false))
	var encounter := _make_page(_player, "遇敌调整")
	_add_distance_row(encounter, "warning", "敌人预警距离（米）")
	_add_distance_row(encounter, "trigger", "战斗触发距离（米）")
	_distance_summary = Label.new()
	_distance_summary.add_theme_constant_override("line_spacing", 10)
	encounter.add_child(_distance_summary)
	InkStyle.apply_label(_distance_summary, &"compact")
	_distance_reset = _button(encounter, "恢复默认距离", debug_value_requested.emit.bind("reset_encounter", ""))

	var movement := _make_page(_player, "移动调整")
	for key: String in ["walk", "sprint"]:
		var row := ROW.instantiate()
		movement.add_child(row)
		row.configure({"id": key, "label": "行走速度（米/秒）" if key == "walk" else "跑步速度（米/秒）",
			"initial": 3.5 if key == "walk" else 6.5, "low": 0.5, "high": 10.0 if key == "walk" else 20.0, "step": 0.1})
		_movement_rows[key] = row
		row.value_changed.connect(func(id: String, value: float) -> void:
			if not _movement_values.is_empty():
				movement_speed_requested.emit(value if id == "walk" else _movement_values.walk,
					value if id == "sprint" else _movement_values.sprint))
	_build_stamina_controls(movement)
	_edits.append(_button(movement, "保存移动设置", _save_movement_settings))
	_edits.append(_button(movement, "恢复默认", _reset_movement))
	_build_bar_controls(_make_page(_player, "体力条调整"))


# 仅远征玩家页创建样式控件，和移动参数共用手动保存入口。
func _build_bar_controls(page: VBoxContainer) -> void:
	var labels := {
		"width": "单格宽度", "height": "单格高度", "gap": "格间距", "bottom": "距屏幕底部",
		"outline": "描边宽度", "fill": "剩余体力", "empty": "空槽底色", "alert": "耗尽警示",
		"frequency": "闪烁频率（次/秒）",
	}
	var defaults := StaminaBar.defaults()
	for key: String in labels:
		var row := ROW.instantiate()
		page.add_child(row)
		var spec := {"id": key, "label": labels[key], "initial": defaults[key]}
		if StaminaBar.LIMITS.has(key):
			var limits: Array = StaminaBar.LIMITS[key]
			spec.merge({"low": limits[1], "high": limits[2], "step": limits[3]})
		row.configure(spec)
		_bar_rows[key] = row
		row.value_changed.connect(_on_bar_changed)
	_edits.append(_button(page, "保存移动与体力条设置", _save_movement_settings))
	_edits.append(_button(page, "恢复体力条默认样式", stamina_style_requested.emit.bind(defaults)))


# 发出完整样式请求，快照回传前不覆盖已确认值。
func _on_bar_changed(key: String, value: Variant) -> void:
	if _bar_style.has(key):
		var next := _bar_style.duplicate()
		next[key] = value
		stamina_style_requested.emit(next)


# 复用移动页的数值行，显示范围与业务校验采用同一组边界。
func _build_stamina_controls(page: VBoxContainer) -> void:
	_stamina_summary = Label.new()
	page.add_child(_stamina_summary)
	InkStyle.apply_label(_stamina_summary, &"compact")
	_edits.append(_button(page, "恢复全部探索体力", stamina_restore_requested.emit))
	var labels := {
		"segments": "体力格数", "drain": "奔跑消耗（点/秒）", "regen": "体力恢复（点/秒）",
		"rest_delay": "停跑恢复延迟（秒）", "empty_delay": "耗尽恢复延迟（秒）", "restart": "起跑门槛（点）",
	}
	for key: String in labels:
		var limits: Array = Stamina.LIMITS[key]
		var row := ROW.instantiate()
		page.add_child(row)
		row.configure({"id": key, "label": labels[key], "initial": limits[0],
			"low": limits[1], "high": limits[2], "step": limits[3]})
		_movement_rows[key] = row
		row.value_changed.connect(_on_stamina_changed)


# 提交副本，只有协调者返回的新快照可进入保存流程。
func _on_stamina_changed(key: String, value: float) -> void:
	if _stamina_config.has(key):
		var next := _stamina_config.duplicate()
		next[key] = value
		stamina_settings_requested.emit(next)


# 恢复移动页参数，不回满当前体力。
func _reset_movement() -> void:
	movement_speed_requested.emit(3.5, 6.5)
	stamina_settings_requested.emit(Stamina.defaults())

# 复用数值行，独立于渲染预设集合。
func _add_distance_row(page: VBoxContainer, id: String, title: String) -> void:
	var row := ROW.instantiate()
	page.add_child(row)
	row.configure({"id": id, "label": title, "initial": 0.1, "low": 0.1, "high": 50.0, "step": 0.05})
	row.value_changed.connect(func(key: String, value: float) -> void:
		debug_value_requested.emit(key, str(value)))
	_distance_rows[id] = row

# 只展示已生效的距离，拒绝越界组合时将两个控件一起还原。
func _refresh_distances(data: Dictionary, editable: bool) -> void:
	var active := editable and not data.is_empty()
	_distance_reset.disabled = not active
	InkStyle.refresh_button_style(_distance_reset)
	for key in _distance_rows:
		var row := _distance_rows[key]
		row.get_node("Header/Number").editable = active
		row.get_node("Slider").editable = active
		if not data.is_empty():
			row.set_value_silent(data[key])
	if data.is_empty():
		_distance_summary.text = "遇敌参数暂不可用"
		return
	_distance_summary.text = "预警缓冲距离    %.2f 米\n步行反应时间    %s\n冲刺反应时间    %s\n按直线匀速接近估算" % [
		data.gap, "%.2f 秒" % data.walk if data.walk >= 0 else "—",
		"%.2f 秒" % data.sprint if data.sprint >= 0 else "—"]

# 应用和回车只发出单项意图，切换页面放弃未提交文本。
func _add_field(page: VBoxContainer, id: String, hint: String) -> void:
	var label := Label.new()
	page.add_child(label)
	_labels[id] = label
	InkStyle.apply_label(label, &"body")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	page.add_child(row)
	var field := LineEdit.new()
	field.add_theme_stylebox_override("normal", _body.get_theme_stylebox("normal", "Button"))
	field.add_theme_stylebox_override("focus", _body.get_theme_stylebox("hover", "Button"))
	field.select_all_on_focus = true
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.placeholder_text = hint
	field.editable = false
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.text_submitted.connect(func(raw: String) -> void: debug_value_requested.emit(id, raw))
	row.add_child(field)
	InkStyle.apply_line_edit(field, &"compact")
	_fields[id] = field
	var apply := _button(row, "应用", func() -> void: debug_value_requested.emit(id, field.text))
	apply.size_flags_horizontal = Control.SIZE_FILL
	_edits.append(apply)

# 开关只提交期望值，显示结果由远征侧回读。
func _add_switch(page: VBoxContainer, id: String, title: String, hint: String) -> void:
	var toggle := CheckButton.new()
	toggle.text = title
	toggle.disabled = true
	toggle.custom_minimum_size.y = 40
	toggle.toggled.connect(func(active: bool) -> void: debug_toggle_requested.emit(id, active))
	page.add_child(toggle)
	_switches[id] = toggle
	InkStyle.apply_button(toggle, &"button")
	var description := Label.new()
	description.text = hint
	description.add_theme_font_size_override("font_size", 16)
	page.add_child(description)
	InkStyle.apply_label(description, &"compact")

# 用独立快照刷新控件，静默设置开关防止重复提交。
func refresh_player_debug(snapshot: Dictionary) -> void:
	_movement_values = snapshot.get("movement", {}).duplicate()
	var stamina: Dictionary = snapshot.get("exploration_stamina", {})
	_stamina_config = stamina.get("config", {})
	_movement_values.merge(_stamina_config)
	_bar_style = snapshot.get("stamina_bar", {})
	for key in _bar_rows:
		var row: Node = _bar_rows[key]
		var editable: bool = snapshot.editable and _bar_style.has(key)
		if _bar_style.has(key):
			row.set_value_silent(_bar_style[key])
		row.get_node("Slider").editable = editable
		row.get_node("Header/Number").editable = editable
		row.get_node("Header/Color").disabled = not editable
	_stamina_summary.text = "探索体力   —"
	if not _stamina_config.is_empty():
		var cfg := _stamina_config
		_stamina_summary.text = "探索体力   %.1f / %d\n满体力奔跑   %.2f 秒\n耗尽后最早起跑   %.2f 秒" % [
			stamina.current, stamina.maximum, float(stamina.maximum) / cfg.drain,
			cfg.empty_delay + float(cfg.restart) / cfg.regen]
	for key: String in _movement_rows:
		var row: Node = _movement_rows[key]
		if _movement_values.has(key):
			row.set_value_silent(_movement_values[key])
		row.get_node("Slider").editable = snapshot.editable and _movement_values.has(key)
		row.get_node("Header/Number").editable = snapshot.editable and _movement_values.has(key)
	_delay_row.set_value_silent(snapshot.delay)
	_delay_row.get_node("Header/Number").editable = snapshot.enabled
	_delay_row.get_node("Slider").editable = snapshot.enabled
	_delay_reset.disabled = not snapshot.enabled
	InkStyle.refresh_button_style(_delay_reset)
	_refresh_distances(snapshot.encounter, snapshot.editable)
	_labels.hp.text = "生命值   %s / %s" % [snapshot.hp, snapshot.max_hp] if snapshot.editable else "生命值   —"
	_labels.soul.text = "随身魂   %s" % snapshot.soul
	for id in _fields:
		_fields[id].editable = snapshot.editable
		_fields[id].text = str(snapshot[id]) if snapshot.editable else ""
		InkStyle.refresh_line_edit(_fields[id])
	for button in _edits:
		button.disabled = not snapshot.editable
		InkStyle.refresh_button_style(button)
	var count := 0
	for id in _switches:
		_switches[id].disabled = not snapshot.enabled
		_switches[id].set_pressed_no_signal(snapshot.flags[id])
		InkStyle.refresh_button_style(_switches[id])
		if snapshot.flags[id]:
			count += 1
	_clear.disabled = not snapshot.enabled or count == 0
	InkStyle.refresh_button_style(_clear)
	_status.text = "本次远征   ·   已启用 %d 项战斗修改" % count
	if _player.current_tab in [4, 5]:
		_status.text = "实时预览   ·   保存后下次远征自动加载"
	if _player.current_tab == 3:
		_status.text = "仅本次远征有效   ·   恢复探索后判定战斗"
	if not snapshot.enabled:
		_status.text = "当前阶段不可修改"
	elif not snapshot.editable and _player.current_tab != 2:
		_status.text = "仅空闲探索时可修改数值"
	if not snapshot.message.is_empty():
		_status.text = snapshot.message

# 单项失败时回读真实参数，避免显示与场景分离。
func _on_value_changed(id: String, value: Variant) -> void:
	if _render == null or not _render.apply_value(id, value):
		if _render != null and _rows.has(id):
			_rows[id].set_value_silent(_render.get_values()[id])
		_status.text = "调整失败，请检查目标是否可用"
		return
	_status.text = "实时预览   ·   保存后下次进入沿用" if _is_base_visual_profile() else "实时预览   ·   保存后下次远征沿用"

# 按当前分类路由预设保存，战斗 UI 与视觉预设完全隔离。
func _save_preset() -> void:
	if _text_tabs.visible:
		_save_text_style()
		return
	if _render == null:
		return
	if not visual_only and _category.current_tab == Category.COMBAT_UI:
		_save_combat_preset()
		return
	var error: Error = _preset.save_base_preset(_render.get_values()) if _is_base_visual_profile() else _preset.save_preset(_render.get_values())
	if error == OK:
		_status.text = "已保存   ·   下次进入基地自动读取" if _is_base_visual_profile() else "已保存   ·   下次远征自动读取"
	else:
		_status.text = "保存失败：" + error_string(error)

# 按当前分类路由预设读取，读取失败回滚并保持当前画面与控件一致。
func _load_preset() -> void:
	if _text_tabs.visible:
		_load_text_style()
		return
	if _render == null:
		return
	if not visual_only and _category.current_tab == Category.COMBAT_UI:
		_load_combat_preset()
		return
	var result: Dictionary = _preset.load_base_preset(_render.get_definitions()) if _is_base_visual_profile() else _preset.load_preset(_render.get_definitions())
	if result.error == ERR_FILE_NOT_FOUND:
		_status.text = "暂无预设，请先保存"
	elif result.error != OK or not _render.apply_preset(result.values):
		_refresh_rows()
		_status.text = "读取失败，已保留当前设置"
	else:
		_refresh_rows()
		_status.text = "已读取保存的预设"

# 按当前分类路由恢复默认；恢复运行时基准不覆盖磁盘预设。
func _reset_defaults() -> void:
	if _text_tabs.visible:
		_apply_text(InkStyle.text_defaults())
		return
	if _render == null:
		return
	if not visual_only and _category.current_tab == Category.COMBAT_UI:
		_reset_combat_defaults()
		return
	if _render.reset_defaults():
		_refresh_rows()
		_status.text = "已恢复默认   ·   已保存预设未更改"
	else:
		_status.text = "恢复失败，已保留当前设置"

# 切换分类时隔离各分类页面、底部按钮与状态文本。
func _select_category(index: int) -> void:
	if visual_only and index not in [Category.RENDER, Category.HANDS]:
		index = Category.RENDER
		_category.current_tab = index
	if not _text_tabs.visible and not _player.visible and not _combat_tuning.visible:
		_visual_status = _status.text
	_text_tabs.visible = false
	_tabs.visible = index == Category.RENDER
	_hands.visible = index == Category.HANDS
	_player.visible = index == Category.PLAYER
	_combat_tuning.visible = index == Category.COMBAT_UI
	_body.get_node("Actions").visible = not _player.visible
	_body.get_node("Actions/Reset").text = "恢复默认"
	_body.get_node("Actions/Load").text = "读取"
	_body.get_node("Actions/Save").text = "保存"
	_status.text = _visual_status
	if _player.visible:
		_status.text = "玩家数据未连接"
		debug_refresh_requested.emit()
	elif _combat_tuning.visible:
		_body.get_node("Actions/Reset").text = "恢复全部默认"
		_body.get_node("Actions/Load").text = "读取布局"
		_body.get_node("Actions/Save").text = "保存布局"
		_status.text = "已应用   ·   战斗 UI 实时预览" if _combat_layout_ready else "待战斗界面初始化"
		combat_layout_refresh_requested.emit()
	for action_name: String in ["Reset", "Load", "Save"]:
		InkStyle.refresh_button_style(_body.get_node("Actions/" + action_name) as Button)
	if not _placed_for_hands and _hands.visible:
		_placed_for_hands = true
		_frame.position.x = maxf(0.0, get_viewport().get_visible_rect().size.x - _frame.size.x - 24.0)

# 批量操作后同步全部视觉控件。
func _refresh_rows() -> void:
	var values := _render.get_values()
	for id: String in _rows:
		_rows[id].set_value_silent(values[id])

# 建立六个战斗 UI 页面骨架与分组恢复按钮；参数行在收到真实默认快照后生成一次。
func _build_combat_pages_shell() -> void:
	for group: Dictionary in CombatUITuningScript.GROUPS:
		var key: String = group.key
		var page := _make_page(_combat_tuning, group.title)
		_combat_pages[key] = page
		var reset_group := Button.new()
		reset_group.name = "ResetGroup"
		reset_group.text = "恢复本组默认"
		reset_group.custom_minimum_size = Vector2(0, 38)
		reset_group.disabled = true
		reset_group.pressed.connect(_reset_combat_group.bind(key))
		page.add_child(reset_group)
		InkStyle.apply_button(reset_group, &"button")
		_combat_reset_buttons[key] = reset_group
	_combat_status = Label.new()
	_combat_status.name = "HandLayoutMetrics"
	_combat_status.add_theme_font_size_override("font_size", 16)
	_combat_status.add_theme_constant_override("line_spacing", 4)
	_combat_status.text = "手牌实际布局数据待更新"
	InkStyle.apply_label(_combat_status, &"compact")

# 按参数定义生成 51 个战斗 UI 参数行，每行带可选单项恢复按钮。
func _build_combat_tabs(definitions: Dictionary) -> void:
	if _combat_layout_ready:
		return
	for group: Dictionary in CombatUITuningScript.GROUPS:
		var page: VBoxContainer = _combat_pages.get(group.key)
		if page == null:
			continue
		var last_section := ""
		for definition: Dictionary in definitions.values():
			if definition.group != group.key:
				continue
			var parent: VBoxContainer = page
			if String(definition.section) != last_section and group.key not in ["hand", "quickbar"]:
				var header := Label.new()
				header.text = definition.section
				header.add_theme_font_size_override("font_size", 18)
				header.add_theme_color_override("font_color", Color("83daca"))
				InkStyle.apply_label(header, &"body")
				page.add_child(header)
				last_section = String(definition.section)
			_add_combat_row(parent, definition)
	if is_instance_valid(_combat_status):
		if _combat_status.get_parent() != null:
			_combat_status.get_parent().remove_child(_combat_status)
		_combat_pages["hand"].add_child(_combat_status)
	_combat_layout_ready = _combat_ui != null and _combat_ui.is_initialized()
	_set_combat_controls_enabled(_combat_layout_ready)
	_refresh_combat_rows()

func _add_combat_row(page: VBoxContainer, definition: Dictionary) -> void:
	var row := ROW.instantiate()
	page.add_child(row)
	row.configure(definition)
	row.value_changed.connect(_on_combat_value_changed)
	row.reset_requested.connect(_reset_combat_value)
	row.enable_reset_button()
	_combat_rows[definition.id] = row

func _set_combat_controls_enabled(enabled: bool) -> void:
	for id: String in _combat_rows:
		var row: Control = _combat_rows[id]
		row.get_node("Header/Number").editable = enabled
		row.get_node("Slider").editable = enabled
		if row.has_method("set_reset_enabled"):
			row.set_reset_enabled(enabled)
	for key: String in _combat_reset_buttons:
		_combat_reset_buttons[key].disabled = not enabled

func _on_combat_page_selected() -> void:
	if _combat_tuning.visible and _combat_layout_ready:
		combat_layout_refresh_requested.emit()

# 单参数变化构建候选快照并发出请求；未接入协调器时还原显示。
func _on_combat_value_changed(id: String, value: Variant) -> void:
	if _combat_ui == null or not _combat_layout_ready:
		return
	var candidate: CombatUILayoutType = _combat_ui.build_value_candidate(id, value)
	if candidate == null:
		_refresh_combat_rows()
		_status.text = "参数无效或超出范围，已恢复当前值"
		return
	_submit_combat_layout(candidate, "")

func _reset_combat_value(id: String) -> void:
	if _combat_ui == null or not _combat_layout_ready:
		return
	var candidate: CombatUILayoutType = _combat_ui.build_reset_candidate(id)
	if candidate == null:
		_status.text = "未知参数，无法恢复默认"
		return
	_submit_combat_layout(candidate, "已恢复单项默认   ·   磁盘预设未更改")

func _reset_combat_group(group: String) -> void:
	if _combat_ui == null or not _combat_layout_ready:
		return
	var candidate: CombatUILayoutType = _combat_ui.build_reset_candidate(group)
	if candidate == null:
		_status.text = "未知分组，无法恢复默认"
		return
	_submit_combat_layout(candidate, "已恢复分组默认   ·   磁盘预设未更改")

func _reset_combat_defaults() -> void:
	if _combat_ui == null or not _combat_layout_ready:
		_status.text = "待战斗界面初始化"
		return
	var candidate: CombatUILayoutType = _combat_ui.build_reset_candidate()
	if candidate != null:
		_submit_combat_layout(candidate, "已恢复全部战斗 UI 默认   ·   磁盘预设未更改")

func _submit_combat_layout(candidate: CombatUILayoutType, success_message: String) -> void:
	_combat_pending_message = success_message
	var serial := _combat_result_serial
	combat_layout_change_requested.emit(candidate)
	if _combat_result_serial == serial:
		_combat_pending_message = ""
		_refresh_combat_rows()
		_status.text = "布局调整未连接协调器，已保留当前设置"

func _refresh_combat_rows() -> void:
	if _combat_ui == null or not _combat_ui.is_initialized():
		return
	var values := _combat_ui.get_values()
	for id: String in _combat_rows:
		if _combat_rows[id] != null:
			_combat_rows[id].set_value_silent(values[id])

func _save_combat_preset() -> void:
	if _combat_ui == null or not _combat_ui.is_initialized():
		_status.text = "待战斗界面初始化"
		return
	var error := _combat_ui.save_preset()
	_status.text = "已保存布局   ·   包含全部 51 项参数" if error == OK else "保存布局失败：" + error_string(error)

func _load_combat_preset() -> void:
	if _combat_ui == null or not _combat_ui.is_initialized():
		_status.text = "待战斗界面初始化"
		return
	var result := _combat_ui.load_preset()
	var error: Error = result.get("error", ERR_INVALID_DATA)
	if error != OK:
		_refresh_combat_rows()
		_status.text = String(result.get("message", "读取布局失败")) + ("，已保留当前设置" if error != ERR_FILE_NOT_FOUND else "")
		return
	var candidate: CombatUILayoutType = result.get("layout") as CombatUILayoutType
	if candidate == null:
		_status.text = "读取布局失败：候选快照无效，已保留当前设置"
		return
	_submit_combat_layout(candidate, "已读取布局预设   ·   全部 51 项已应用")

# 接收远征协调链提供的原始默认布局，建立定义和控件且只初始化一次。
func initialize_combat_layout(default_layout: CombatUILayoutType) -> void:
	if not OS.is_debug_build() or default_layout == null:
		return
	if _combat_ui == null:
		_combat_ui = CombatUITuningScript.new()
	if not _combat_ui.is_initialized() and not _combat_ui.initialize(default_layout):
		push_error("[RuntimeTuner] 战斗 UI 默认布局快照校验失败")
		_combat_layout_ready = false
		_status.text = "布局不可用"
		return
	_build_combat_tabs(_combat_ui.get_definitions())
	_set_combat_controls_enabled(_combat_layout_ready)
	_refresh_combat_rows()
	if _status.text == "待战斗界面初始化" or _status.text.is_empty():
		_status.text = "已应用   ·   战斗 UI 实时预览"

# 处理应用结果：成功确认目标值并同步控件；待初始化保留候选显示；失败回退上次确认值。
func display_combat_layout_result(success: bool, layout: CombatUILayoutType, message: String) -> void:
	_combat_result_serial += 1
	var pending_message := _combat_pending_message
	_combat_pending_message = ""
	if success and layout != null and _combat_ui != null:
		_combat_ui.commit_layout(layout)
		_refresh_combat_rows()
		_status.text = pending_message if not pending_message.is_empty() else (message if not message.is_empty() else "已应用   ·   实时预览")
		return
	if layout != null and message.begins_with("待战斗界面初始化"):
		var pending_values := layout.to_values()
		for id: String in _combat_rows:
			if pending_values.has(id):
				_combat_rows[id].set_value_silent(pending_values[id])
		_status.text = "待战斗界面初始化"
		return
	_refresh_combat_rows()
	_status.text = message if not message.is_empty() else "布局不可用，已保留上次布局"

# 返回最后一次成功确认的战斗 UI 布局独立快照，供跨战斗生命周期重放。
func get_confirmed_combat_layout() -> CombatUILayoutType:
	if _combat_ui == null or not _combat_ui.is_initialized():
		return null
	return CombatUILayoutType.from_values(_combat_ui.get_values())

# 显示 PlayerHandDeck 计算并逐级转发来的真实手牌布局指标（只读展示）。
func display_hand_layout_metrics(metrics: Dictionary) -> void:
	if not is_instance_valid(_combat_status):
		return
	if metrics.is_empty() or not metrics.has("count") or not metrics.has("actual_scale"):
		_combat_status.text = "手牌实际布局数据暂不可用"
		return
	_combat_status.text = (
		"当前手牌数量：%d\n目标缩放：%.2f\n实际缩放：%.2f\n实际卡牌间隔：%d\n实际左侧预留：%.0f\n实际右侧预留：%.0f\n实际底部预留：%.0f"
		% [
			int(metrics.get("count", 0)),
			float(metrics.get("target_scale", 0.0)),
			float(metrics.get("actual_scale", 0.0)),
			int(roundf(float(metrics.get("actual_gap", 0.0)))),
			float(metrics.get("left_reserved", 0.0)),
			float(metrics.get("right_reserved", 0.0)),
			float(metrics.get("bottom_reserved", 0.0)),
		]
	)

# 切场时归还自己接管的暂停/鼠标/焦点；共享渲染实例由 WorldVisual 释放。
func _exit_tree() -> void:
	if visible:
		_set_panel_open(false)
	if is_instance_valid(world_visual) and world_visual.visual_initialized.is_connected(_on_world_visual_initialized):
		world_visual.visual_initialized.disconnect(_on_world_visual_initialized)
	_render = null
	_visual_controls_ready = false
	_combat_rows.clear()
	_combat_pages.clear()
	_combat_reset_buttons.clear()
	_combat_layout_ready = false
	_combat_ui = null


# 旧版只读速度对；新版整组体力参数由世界层校验，缺项不拼接。
func load_movement_settings() -> Dictionary:
	if not FileAccess.file_exists(_movement_path):
		return {}
	var config := ConfigFile.new()
	if config.load(_movement_path) == OK:
		var walk: Variant = config.get_value("movement", "walk", null)
		var sprint: Variant = config.get_value("movement", "sprint", null)
		if (walk is float or walk is int) and (sprint is float or sprint is int):
			var result := {"walk": float(walk), "sprint": float(sprint)}
			for section in ["stamina", "stamina_bar"]:
				if config.has_section(section):
					var settings := {}
					for key: String in config.get_section_keys(section):
						settings[key] = config.get_value(section, key)
					result[section] = settings
			return result
	push_warning("[RuntimeTuner] 移动设置损坏，保留场景默认值")
	return {}


# 只保存世界层已经确认的值，不写渲染预设或玩家存档。
func _save_movement_settings() -> void:
	if _movement_values.is_empty():
		_status.text = "移动设置不可用"
		return
	var config := ConfigFile.new()
	for key: String in ["walk", "sprint"]:
		config.set_value("movement", key, _movement_values[key])
	for key: String in _stamina_config:
		config.set_value("stamina", key, _stamina_config[key])
	for key: String in _bar_style:
		config.set_value("stamina_bar", key, _bar_style[key])
	var result := config.save(_movement_path)
	_status.text = "移动设置已保存" if result == OK else "移动设置保存失败：" + error_string(result)
