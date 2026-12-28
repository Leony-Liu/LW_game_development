## 展示单个快捷装备槽的固定白墨卡片，维护选中反显、空槽底线与悬停笔触。
## 只接收快照展示值，不读取业务系统或修改槽位配置。
extends Button

@export var enter_duration: float = 0.10
@export var leave_duration: float = 0.15

@onready var _selection: Panel = %SelectionBox
@onready var _line: TextureRect = %HoverInk
@onready var _index_label: Label = %SlotIndexLabel
@onready var _name_label: Label = %SlotNameLabel
@onready var _detail_label: Label = %SlotDetailLabel

var slot_index: int = 0
var _hovered := false
var _selected := false
var _has_item := false
var _animation: Tween


# 绑定悬停反馈，初始化静态白墨状态。
func _ready() -> void:
	mouse_entered.connect(_on_hover_changed.bind(true))
	mouse_exited.connect(_on_hover_changed.bind(false))
	_refresh_visual(false)


# 按快照槽位视图刷新卡片；view 为 null 表示空槽。
func setup_slot(index: int, view, selected: bool) -> void:
	slot_index = index
	_has_item = view != null
	_index_label.text = "槽位 %d" % (index + 1)
	if view != null:
		_name_label.text = view.display_name
		_detail_label.text = "恢复 %d HP · 冷却 %d" % [view.heal_amount, view.cooldown_duration]
		tooltip_text = "%s：恢复 %d HP，冷却 %d 逻辑时间" % [view.display_name, view.heal_amount, view.cooldown_duration]
	else:
		_name_label.text = "空槽"
		_detail_label.text = "可放置"
		tooltip_text = "槽位 %d 为空，可拖入或点击选择消耗品" % (index + 1)
	_selected = selected
	_refresh_visual(false)


# 快照不可用时明确标记读取失败，避免伪装成空槽。
func setup_unavailable(index: int) -> void:
	slot_index = index
	_has_item = false
	_index_label.text = "槽位 %d" % (index + 1)
	_name_label.text = "不可用"
	_detail_label.text = "读取失败"
	tooltip_text = "消耗品数据不可用"
	_selected = false
	_refresh_visual(false)


# 更新选中高亮，文字本身不播透明度动画，随时读取都完整可见。
func set_selected_state(selected: bool) -> void:
	_selected = selected
	_refresh_visual(true)


func _on_hover_changed(active: bool) -> void:
	_hovered = active
	_refresh_visual(true)


func _refresh_visual(animate: bool) -> void:
	_stop_animation()
	if _selection == null:
		return
	_selection.visible = _selected
	var text_color := Color("191917") if _selected else Color.WHITE
	_index_label.add_theme_color_override("font_color", Color("2b2b28") if _selected else Color(0.84, 0.83, 0.8, 1))
	_name_label.add_theme_color_override("font_color", text_color if (_has_item or _selected) else Color(0.82, 0.81, 0.78))
	_detail_label.add_theme_color_override("font_color", Color("262624") if _selected else Color(0.84, 0.83, 0.8, 1))
	for label: Label in [_index_label, _name_label, _detail_label]:
		label.add_theme_constant_override("outline_size", 0 if _selected else 5)
	_selection.scale.x = 1.0
	var target_alpha := 0.0
	if not _selected:
		if _hovered:
			target_alpha = 1.0
		elif not _has_item:
			target_alpha = 0.35
	if not animate or is_equal_approx(_line.modulate.a, target_alpha):
		_line.modulate.a = target_alpha
		return
	_animation = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_animation.tween_property(_line, "modulate:a", target_alpha, enter_duration if target_alpha > _line.modulate.a else leave_duration)


func _stop_animation() -> void:
	if _animation != null:
		_animation.kill()
		_animation = null


func _exit_tree() -> void:
	_stop_animation()
