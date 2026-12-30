## 远征开发修改器，负责两级分类、暂停、拖动与视觉预设。
## 玩家页与战斗 UI 页只提交操作意图并展示协调链返回的结果。
extends CanvasLayer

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

@export var world_root: Node
@export var world_environment: WorldEnvironment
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

# 发布构建直接移除工具，调试启动仅加载有效预设。
func _ready() -> void:
	hide()
	if not OS.is_debug_build():
		queue_free()
		return
	_render = RenderTuning.new()
	if not _render.initialize(world_root, world_environment):
		push_error("[RuntimeTuner] 缺少远征环境、世界根节点或提灯，无法启动调试面板")
		_render = null
		queue_free()
		return
	_combat_ui = CombatUITuningScript.new()
	for title in ["渲染调整", "手部调整", "玩家数据", "战斗 UI 调整"]:
		_category.add_tab(title)
	for tabs: TabContainer in [_tabs, _hands, _player, _combat_tuning]:
		tabs.get_tab_bar().add_theme_font_size_override("font_size", 18)
	_build_tabs(_render.get_definitions())
	_build_player_controls()
	_build_combat_pages_shell()
	_category.tab_changed.connect(_select_category)
	_player.tab_changed.connect(func(_index: int) -> void: debug_refresh_requested.emit())
	_combat_tuning.tab_changed.connect(func(_index: int) -> void: _on_combat_page_selected())
	_body.get_node("Top/Close").pressed.connect(_set_panel_open.bind(false))
	_body.get_node("Top/Title").gui_input.connect(_drag_title)
	_body.get_node("Actions/Save").pressed.connect(_save_preset)
	_body.get_node("Actions/Load").pressed.connect(_load_preset)
	_body.get_node("Actions/Reset").pressed.connect(_reset_defaults)
	get_viewport().size_changed.connect(_fit_frame)
	_fit_frame()
	if FileAccess.file_exists(TuningPreset.PATH):
		_load_preset()
	combat_layout_refresh_requested.emit()
	if not _combat_layout_ready:
		combat_layout_refresh_requested.emit.call_deferred()

# 物理键兼容不同布局，输入框有焦点时也能关闭。
func _input(event: InputEvent) -> void:
	if not _render or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_QUOTELEFT or event.keycode == KEY_QUOTELEFT or (visible and event.keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		_set_panel_open(not visible)

# 仅在打开期间持有暂停与鼠标，保留其他界面的原状态。
func _set_panel_open(opened: bool) -> void:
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
		_select_category(_category.current_tab)
		_fit_frame()
	else:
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
			var section := VBoxContainer.new()
			section.add_theme_constant_override("separation", 12)
			pages[tab].add_child(section)
			header.toggled.connect(func(expanded: bool) -> void:
				section.visible = expanded
				header.text = ("−  " if expanded else "+  ") + definition.section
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
	_distance_summary.add_theme_color_override("font_color", Color("a9bbc9"))
	encounter.add_child(_distance_summary)
	_distance_reset = _button(encounter, "恢复默认距离", debug_value_requested.emit.bind("reset_encounter", ""))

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
	var description := Label.new()
	description.text = hint
	description.add_theme_font_size_override("font_size", 16)
	description.add_theme_color_override("font_color", Color("a9bbc9"))
	page.add_child(description)

# 用独立快照刷新控件，静默设置开关防止重复提交。
func refresh_player_debug(snapshot: Dictionary) -> void:
	_delay_row.set_value_silent(snapshot.delay)
	_delay_row.get_node("Header/Number").editable = snapshot.enabled
	_delay_row.get_node("Slider").editable = snapshot.enabled
	_delay_reset.disabled = not snapshot.enabled
	_refresh_distances(snapshot.encounter, snapshot.editable)
	_labels.hp.text = "生命值   %s / %s" % [snapshot.hp, snapshot.max_hp] if snapshot.editable else "生命值   —"
	_labels.soul.text = "随身魂   %s" % snapshot.soul
	for id in _fields:
		_fields[id].editable = snapshot.editable
		_fields[id].text = str(snapshot[id]) if snapshot.editable else ""
	for button in _edits:
		button.disabled = not snapshot.editable
	var count := 0
	for id in _switches:
		_switches[id].disabled = not snapshot.enabled
		_switches[id].set_pressed_no_signal(snapshot.flags[id])
		if snapshot.flags[id]:
			count += 1
	_clear.disabled = not snapshot.enabled or count == 0
	_status.text = "本次远征   ·   已启用 %d 项战斗修改" % count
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
	if _render.apply_value(id, value):
		_status.text = "实时预览   ·   保存后下次远征沿用"
	else:
		_rows[id].set_value_silent(_render.get_values()[id])
		_status.text = "调整失败，请检查目标是否可用"

# 按当前分类路由预设保存，战斗 UI 与视觉预设完全隔离。
func _save_preset() -> void:
	if _category.current_tab == Category.COMBAT_UI:
		_save_combat_preset()
		return
	var error := _preset.save_preset(_render.get_values())
	_status.text = "已保存   ·   下次远征自动读取" if error == OK else "保存失败：" + error_string(error)

# 按当前分类路由预设读取，读取失败不改变当前画面。
func _load_preset() -> void:
	if _category.current_tab == Category.COMBAT_UI:
		_load_combat_preset()
		return
	var result := _preset.load_preset(_render.get_definitions())
	if result.error == ERR_FILE_NOT_FOUND:
		_status.text = "暂无预设，请先保存"
	elif result.error != OK or not _render.apply_preset(result.values):
		_status.text = "读取失败，已保留当前设置"
	else:
		_refresh_rows()
		_status.text = "已读取保存的预设"

# 按当前分类路由恢复默认；恢复运行时基准不覆盖磁盘预设。
func _reset_defaults() -> void:
	if _category.current_tab == Category.COMBAT_UI:
		_reset_combat_defaults()
		return
	if _render.reset_defaults():
		_refresh_rows()
		_status.text = "已恢复默认   ·   已保存预设未更改"
	else:
		_status.text = "恢复失败，已保留当前设置"

# 切换分类时隔离各分类页面、底部按钮与状态文本。
func _select_category(index: int) -> void:
	if not _player.visible and not _combat_tuning.visible:
		_visual_status = _status.text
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
		_combat_reset_buttons[key] = reset_group
	_combat_status = Label.new()
	_combat_status.name = "HandLayoutMetrics"
	_combat_status.add_theme_font_size_override("font_size", 16)
	_combat_status.add_theme_color_override("font_color", Color("a9bbc9"))
	_combat_status.add_theme_constant_override("line_spacing", 4)
	_combat_status.text = "手牌实际布局数据待更新"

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

# 切场时即使面板仍打开也必须归还输入。
func _exit_tree() -> void:
	if visible:
		_set_panel_open(false)
	if _render:
		_render.dispose()
		_render = null
	_combat_rows.clear()
	_combat_pages.clear()
	_combat_reset_buttons.clear()
	_combat_layout_ready = false
	_combat_ui = null
