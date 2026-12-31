## 单行调试控件，根据定义选择颜色、开关或数值。
## 同步滑块和输入框，只发送一次用户操作。
extends VBoxContainer

const InkStyle = preload("res://UI/InkTextStyle.gd")

signal value_changed(id: String, value: Variant)
signal reset_requested(id: String)

var _id: String
var _reset_button: Button
@onready var _number: SpinBox = $Header/Number
@onready var _slider: HSlider = $Slider
@onready var _switch: CheckButton = $Header/Switch
@onready var _color: ColorPickerButton = $Header/Color

# 根据默认值确定输入类型，数值控件共享边界。
func configure(definition: Dictionary) -> void:
	_id = definition.id
	$Header/Caption.text = definition.label
	_switch.visible = definition.initial is bool
	_color.visible = definition.initial is Color
	_slider.visible = not (_switch.visible or _color.visible)
	_number.visible = _slider.visible
	InkStyle.apply_label($Header/Caption as Label, &"compact")
	InkStyle.apply_spin_box(_number, &"compact")
	if _slider.visible:
		for control: Range in [_slider, _number]:
			control.min_value = definition.low
			control.max_value = definition.high
			control.step = definition.step
			control.value_changed.connect(_on_control_changed)
	_switch.toggled.connect(_on_control_changed)
	_color.color_changed.connect(_on_control_changed)
	set_value_silent(definition.initial)

# 读取预设或重置时禁止回传。
func set_value_silent(value: Variant) -> void:
	if _switch.visible:
		_switch.set_pressed_no_signal(value)
	elif _color.visible:
		_color.color = value
	else:
		_number.set_value_no_signal(value)
		_slider.set_value_no_signal(value)
		InkStyle.refresh_line_edit(_number.get_line_edit())

# 为需要的数值行动态追加单项恢复按钮；已有调用方不启用则完全不变。
func enable_reset_button() -> void:
	if is_instance_valid(_reset_button):
		return
	_reset_button = Button.new()
	_reset_button.name = "ResetOne"
	_reset_button.text = "↺"
	_reset_button.tooltip_text = "恢复此项默认值"
	_reset_button.custom_minimum_size = Vector2(34, 34)
	_reset_button.focus_mode = Control.FOCUS_NONE
	$Header.add_child(_reset_button)
	_reset_button.pressed.connect(func() -> void: reset_requested.emit(_id))
	InkStyle.apply_button(_reset_button, &"compact")

func set_reset_enabled(enabled: bool) -> void:
	if is_instance_valid(_reset_button):
		_reset_button.disabled = not enabled
		InkStyle.refresh_button_style(_reset_button)

# 数值统一从两个输入源同步到同一参数。
func _on_control_changed(value: Variant) -> void:
	set_value_silent(value)
	value_changed.emit(_id, value)
