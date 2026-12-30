## 单行调试控件，根据定义选择颜色、开关或数值。
## 同步滑块和输入框，只发送一次用户操作。
extends VBoxContainer

signal value_changed(id: String, value: Variant)

var _id: String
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

# 数值统一从两个输入源同步到同一参数。
func _on_control_changed(value: Variant) -> void:
	set_value_silent(value)
	value_changed.emit(_id, value)
