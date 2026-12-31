## 随身物品行负责文字对齐与枯笔暗金选中/悬停反馈。
## 选中状态由 ButtonGroup 维护，悬停和焦点只改变笔触。
extends Button

const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")

@export var enter_duration: float = 0.10
@export var leave_duration: float = 0.15
@onready var _selection: TextureRect = %SelectionInk
@onready var _line: TextureRect = %HoverInk
var _hovered := false
var _focused := false
var _animation: Tween


# 绑定原生按钮通知，初始化为无指向状态。
func _ready() -> void:
	mouse_entered.connect(_on_hover_changed.bind(true))
	mouse_exited.connect(_on_hover_changed.bind(false))
	focus_entered.connect(_on_focus_changed.bind(true))
	focus_exited.connect(_on_focus_changed.bind(false))
	toggled.connect(_on_toggled)
	BrassSkin.apply_selection(_selection, _line)
	_refresh_visual_state(false)


# 只接收展示值，数量与重量分列对齐。
func setup(item: Contracts.ExpeditionLootView, total_weight: String) -> void:
	%ItemName.text = item.display_name
	%Quantity.text = "×%d" % item.quantity
	%TotalWeight.text = total_weight
	accessibility_name = "%s，%s，%s" % [item.display_name, %Quantity.text, total_weight]


# 鼠标移出后仍保留键盘焦点反馈。
func _on_hover_changed(active: bool) -> void:
	_hovered = active
	_refresh_visual_state(true)


# 键盘导航到行时显示细线。
func _on_focus_changed(active: bool) -> void:
	_focused = active
	_refresh_visual_state(true)


# 组内选择变化时立即反色。
func _on_toggled(_active: bool) -> void:
	_refresh_visual_state(true)


# 字下墨层立即就位，仅让笔锋向外延伸。
func _refresh_visual_state(animate: bool) -> void:
	_stop_animation()
	var selected := button_pressed
	var pointed := _hovered or _focused
	var changed := _selection.visible != selected
	_selection.visible = selected
	for label: Label in [%ItemName, %Quantity, %TotalWeight]:
		InkTextStyle.set_inverse_text(label, selected, Color.WHITE)
	_selection.scale.x = 1.0
	if selected or not animate:
		_line.modulate.a = 0.0
		if selected and changed and animate:
			_animation = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_animation.tween_property(_selection, "scale:x", 1.0, enter_duration).from(0.985)
		return
	_animation = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if pointed:
		if _line.modulate.a <= 0.01:
			_line.scale.x = 0.0
		_line.modulate.a = 1.0
		_animation.tween_property(_line, "scale:x", 1.0, enter_duration)
	else:
		_animation.tween_property(_line, "modulate:a", 0.0, leave_duration)


# 快速切换时终止过期的笔触动画。
func _stop_animation() -> void:
	if _animation != null:
		_animation.kill()
		_animation = null


# 物品行移除时不继续播放。
func _exit_tree() -> void:
	_stop_animation()
