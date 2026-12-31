## 统一文字表现静态辅助工具：集中选择 Ink Variation、配置 LabelSettings 及适配非 Label 文字控件。
## 无静态节点引用、无每帧循环；局部覆盖层挂在目标控件内部，随父控件显隐、缩放、透明度与释放同步。
class_name InkTextStyle
extends RefCounted

const GLOBAL_THEME_PATH := "res://Arts/Theme/GlobalTheme.tres"

const VARIATION_HEAVY_LARGE: StringName = &"InkHeavyLarge"
const VARIATION_HEAVY_MEDIUM: StringName = &"InkHeavyMedium"
const VARIATION_HEAVY_SMALL: StringName = &"InkHeavySmall"
const VARIATION_BOLD_MEDIUM: StringName = &"InkBoldMedium"
const VARIATION_BOLD_BODY: StringName = &"InkBoldBody"
const VARIATION_BOLD_SMALL: StringName = &"InkBoldSmall"
const VARIATION_COMPACT: StringName = &"InkCompact"

const _BUTTON_OVERLAY_NAME := "InkButtonTextOverlay"
const _LE_OVERLAY_NAME := "InkLineEditOverlay"
const _TAB_OVERLAY_NAME := "InkTabBarOverlay"
const _SYNC_GUARD_META := &"_ink_style_syncing"

const _META_BUTTON_BACKUP := &"_ink_button_style_backup"
const _META_LE_BACKUP := &"_ink_le_style_backup"
const _META_TAB_BACKUP := &"_ink_tab_style_backup"

const _BUTTON_HIDE_COLORS := [
	"font_color", "font_hover_color", "font_pressed_color",
	"font_hover_pressed_color", "font_focus_color", "font_disabled_color",
	"font_outline_color",
]
const _BUTTON_STATE_COLORS := [
	"font_color", "font_hover_color", "font_pressed_color",
	"font_hover_pressed_color", "font_focus_color", "font_disabled_color",
]
const _LE_HIDE_COLORS := [
	"font_color", "font_uneditable_color", "font_placeholder_color", "font_outline_color",
]
const _TAB_HIDE_COLORS := [
	"font_selected_color", "font_hovered_color", "font_unselected_color",
	"font_disabled_color", "font_outline_color",
]


# 只保存运行时参数和主题基线，不持有场景节点。
static var _text := text_defaults()
static var _original := {}
static var _settings_refs := {}
const TEXT_TYPES := [&"Label", VARIATION_HEAVY_LARGE, VARIATION_HEAVY_MEDIUM, VARIATION_HEAVY_SMALL,
	VARIATION_BOLD_MEDIUM, VARIATION_BOLD_BODY, VARIATION_BOLD_SMALL, VARIATION_COMPACT]


# 零表示保留各字号的原字重或阴影偏移。
static func text_defaults() -> Dictionary:
	return {"weight": 0, "shadow": true, "distance": 0, "opacity": 1.0, "ink": Color("191917")}


# 调节页读取副本，避免预览请求直接改动已应用的参数。
static func text_style() -> Dictionary:
	return _text.duplicate()


# 整组校验通过后更新运行时主题；重置从首次调节前的各级样式恢复。
static func apply_text_style(values: Dictionary) -> bool:
	if values.size() != _text.size() or not values.get("shadow") is bool or not values.get("ink") is Color:
		return false
	var ink: Color = values.ink
	if ink != ink.clamp() or ink.a != 1.0 or _text_luma(ink) > 0.45:
		return false
	var limits := {"weight": 3, "distance": 8, "opacity": 1}
	for key in limits:
		var value: Variant = values.get(key)
		if not (value is float or value is int) or not is_finite(value) or value < 0 or value > limits[key]:
			return false
		if key != "opacity" and value != int(value):
			return false
	var theme := _global_theme()
	if theme == null:
		return false
	if _original.is_empty():
		for kind in TEXT_TYPES:
			_original[kind] = [theme.get_font("font", kind), theme.get_constant("shadow_offset_x", kind), theme.get_constant("shadow_offset_y", kind)]
	_text = values.duplicate()
	var weights := [null, _original[VARIATION_COMPACT][0], _original[VARIATION_BOLD_BODY][0], _original[VARIATION_HEAVY_SMALL][0]]
	var d := int(values.distance)
	for kind in TEXT_TYPES:
		var base: Array = _original[kind]
		theme.set_font("font", kind, base[0] if values.weight == 0 else weights[int(values.weight)])
		theme.set_color("font_shadow_color", kind, _shadow_for(Color.WHITE))
		theme.set_constant("shadow_offset_x", kind, base[1] if d == 0 else -d)
		theme.set_constant("shadow_offset_y", kind, base[2] if d == 0 else d)
	for id in _settings_refs.keys():
		var item: Array = _settings_refs[id]
		var settings: LabelSettings = item[0].get_ref()
		if settings != null:
			apply_label_settings(settings, item[1])
		else:
			_settings_refs.erase(id)
	return true


# 反白选中行移除阴影与描边；取消选中时重新继承当前主题。
static func set_inverse_text(label: Label, selected: bool, normal: Color, warning: Color = Color.TRANSPARENT) -> void:
	var dark: Color = _text.ink if warning.a == 0.0 else warning
	_set_color_ov(label, "font_color", dark if selected else normal)
	if selected:
		_set_color_ov(label, "font_shadow_color", Color.TRANSPARENT)
		_set_const_ov(label, "outline_size", 0)
	elif label.has_theme_color_override("font_shadow_color"):
		label.remove_theme_color_override("font_shadow_color")


# 控件覆盖层按实际文字颜色处理，深字不再叠第二层黑影。
static func _shadow_for(color: Color) -> Color:
	var alpha: float = color.a * _text.opacity if _text.shadow and _text_luma(color) > 0.3 else 0.0
	return Color(0, 0, 0, alpha)


# 按 V05-B1 字号分级返回左下实体硬阴影偏移。
static func get_shadow_offset(font_size: int) -> Vector2i:
	if font_size < 18:
		return Vector2i(-1, 1)
	if font_size <= 25:
		return Vector2i(-2, 2)
	if font_size <= 35:
		return Vector2i(-3, 3)
	if font_size <= 47:
		return Vector2i(-4, 4)
	if font_size <= 59:
		return Vector2i(-5, 5)
	if font_size <= 71:
		return Vector2i(-6, 6)
	if font_size <= 89:
		return Vector2i(-7, 7)
	var amount := maxi(1, roundi(float(font_size) * 0.085))
	return Vector2i(-amount, amount)


# 按字号与文字用途选择已有 Ink Variation，不写死字号覆盖。
static func get_label_variation(font_size: int, usage: StringName = &"body") -> StringName:
	if usage in [
		VARIATION_HEAVY_LARGE, VARIATION_HEAVY_MEDIUM, VARIATION_HEAVY_SMALL,
		VARIATION_BOLD_MEDIUM, VARIATION_BOLD_BODY, VARIATION_BOLD_SMALL, VARIATION_COMPACT,
	]:
		return usage
	var size := maxi(font_size, 1)
	match usage:
		&"compact", &"dense", &"hint":
			return VARIATION_COMPACT
		&"key":
			return VARIATION_HEAVY_SMALL
		&"title_large", &"display", &"card_name":
			return VARIATION_HEAVY_LARGE if size >= 36 else _heavy_variation_for_size(size)
		&"title", &"heading", &"heavy", &"value", &"important":
			return _heavy_variation_for_size(size)
		&"action", &"button_primary", &"main_button":
			if size >= 36:
				return VARIATION_HEAVY_LARGE
			if size >= 26:
				return VARIATION_BOLD_MEDIUM
			return VARIATION_BOLD_BODY if size >= 18 else VARIATION_BOLD_SMALL
		_:
			if size >= 26:
				return VARIATION_BOLD_MEDIUM
			return VARIATION_BOLD_BODY if size >= 18 else VARIATION_BOLD_SMALL


# 为动态 Label 应用 Ink Variation；保留实际字号、功能颜色、对齐与换行。
static func apply_label(label: Label, usage: StringName = &"body") -> void:
	if label == null or not is_instance_valid(label):
		return
	var size := label.get_theme_font_size("font_size")
	label.remove_theme_font_override("font")
	label.remove_theme_color_override("font_shadow_color")
	label.remove_theme_color_override("font_outline_color")
	label.remove_theme_constant_override("outline_size")
	label.remove_theme_constant_override("shadow_outline_size")
	label.remove_theme_constant_override("shadow_offset_x")
	label.remove_theme_constant_override("shadow_offset_y")
	label.theme_type_variation = get_label_variation(size, usage)


# 配置 LabelSettings 的字重、白色主体与左下硬阴影，保留行距；字号显式传入时更新。
static func apply_label_settings(settings: LabelSettings, usage: StringName = &"body", font_size: int = -1) -> void:
	if settings == null or not is_instance_valid(settings):
		return
	if font_size > 0:
		settings.font_size = font_size
	if not _settings_refs.has(settings.get_instance_id()):
		for id in _settings_refs.keys():
			if _settings_refs[id][0].get_ref() == null:
				_settings_refs.erase(id)
	_settings_refs[settings.get_instance_id()] = [weakref(settings), usage]
	var size := maxi(settings.font_size, 1)
	var is_compact := usage in [&"compact", &"dense", &"hint", VARIATION_COMPACT]
	var font_variation := VARIATION_COMPACT if is_compact else get_label_variation(size, usage)
	var font := _label_variation_font(font_variation)
	if font != null:
		settings.font = font
	var offset := Vector2i(-1, 1) if is_compact else get_shadow_offset(size)
	settings.font_color = Color(1.0, 1.0, 1.0, 1.0)
	settings.shadow_color = _shadow_for(Color.WHITE)
	settings.shadow_offset = Vector2(offset) if _text.distance == 0 else Vector2(-_text.distance, _text.distance)
	settings.shadow_size = 0
	settings.outline_size = 0
	settings.stacked_shadow_count = 0
	settings.stacked_outline_count = 0


# 为原生 Button/CheckButton 建立文字覆盖 Label；原生文字透明保留尺寸与交互，支持重复调用幂等。
static func apply_button(button: Button, usage: StringName = &"button") -> void:
	if button == null or not is_instance_valid(button):
		return
	if not button.has_meta(_META_BUTTON_BACKUP):
		if button.text.is_empty():
			return
		var backup := _capture_button_backup(button)
		button.set_meta(_META_BUTTON_BACKUP, backup)
		_connect_button_signals(button, backup)
	button.set_meta("_ink_button_usage", usage)
	_ensure_button_overlay(button)
	_sync_button(button)


# 刷新已适配按钮的文本、几何和状态颜色；未适配且文字非空时自动补齐适配。
static func refresh_button_style(button: Button) -> void:
	if button == null or not is_instance_valid(button):
		return
	if not button.has_meta(_META_BUTTON_BACKUP):
		if not button.text.is_empty():
			apply_button(button)
		return
	_sync_button(button)


# 为非编辑态 LineEdit 显示同内容 Ink Label；编辑态恢复原生文字、选区、光标与输入法绘制。
static func apply_line_edit(line_edit: LineEdit, usage: StringName = &"compact") -> void:
	if line_edit == null or not is_instance_valid(line_edit):
		return
	if not line_edit.has_meta(_META_LE_BACKUP):
		var backup := _capture_line_edit_backup(line_edit)
		line_edit.set_meta(_META_LE_BACKUP, backup)
		_connect_line_edit_signals(line_edit, backup)
	line_edit.set_meta("_ink_line_edit_usage", usage)
	_ensure_line_edit_overlay(line_edit)
	_sync_line_edit(line_edit)


# 通过 SpinBox 内部 LineEdit 适配文字；显示字符串始终取 SpinBox 已格式化文本。
static func apply_spin_box(spin_box: SpinBox, usage: StringName = &"compact") -> void:
	if spin_box == null or not is_instance_valid(spin_box):
		return
	var le := spin_box.get_line_edit()
	apply_line_edit(le, usage)
	if le != null and le.has_meta(_META_LE_BACKUP) and not bool(spin_box.get_meta("_ink_spin_draw_hook", false)):
		var backup: Dictionary = le.get_meta(_META_LE_BACKUP)
		for entry: Dictionary in backup["callbacks"]:
			if entry["signal"] == "draw" and (entry.get("source", le) == le):
				var cb: Callable = entry["cb"]
				if not spin_box.is_connected("draw", cb):
					spin_box.connect("draw", cb)
					(backup["callbacks"] as Array).append({"signal": "draw", "cb": cb, "source": spin_box})
					spin_box.set_meta("_ink_spin_draw_hook", true)
				break


# 为 TabBar 提供非交互标签文字覆盖层，保留原生标签宽度、标题、滚动与选中状态。
static func apply_tab_bar(tab_bar: TabBar, variation: StringName = &"InkBoldSmall") -> void:
	if tab_bar == null or not is_instance_valid(tab_bar):
		return
	if not tab_bar.has_meta(_META_TAB_BACKUP):
		var backup := _capture_tab_backup(tab_bar)
		tab_bar.set_meta(_META_TAB_BACKUP, backup)
		_connect_tab_signals(tab_bar, backup)
	tab_bar.set_meta("_ink_tab_variation", variation)
	_ensure_tab_overlay(tab_bar)
	_sync_tab_bar(tab_bar)


# 释放指定控件的文字适配、断开局部信号并恢复原生 Theme 覆盖；对未适配控件安全无操作。
static func remove_style_adapter(control: Control) -> void:
	if control == null or not is_instance_valid(control):
		return
	if control is SpinBox:
		remove_style_adapter((control as SpinBox).get_line_edit())
	if control is TabContainer:
		remove_style_adapter((control as TabContainer).get_tab_bar())
	if control is Button:
		_remove_button_adapter(control as Button)
	elif control is LineEdit:
		_remove_line_edit_adapter(control as LineEdit)
	elif control is TabBar:
		_remove_tab_adapter(control as TabBar)


# 刷新 TabBar 覆盖层标签的位置、显隐与颜色。
static func refresh_tab_bar(tab_bar: TabBar) -> void:
	if tab_bar == null or not is_instance_valid(tab_bar):
		return
	if not tab_bar.has_meta(_META_TAB_BACKUP):
		apply_tab_bar(tab_bar)
		return
	_sync_tab_bar(tab_bar)


# 刷新 LineEdit 覆盖层文本与显隐状态。
static func refresh_line_edit(line_edit: LineEdit) -> void:
	if line_edit == null or not is_instance_valid(line_edit):
		return
	if not line_edit.has_meta(_META_LE_BACKUP):
		apply_line_edit(line_edit)
		return
	_sync_line_edit(line_edit)


static func _global_theme() -> Theme:
	var project_theme := ThemeDB.get_project_theme()
	if project_theme != null:
		return project_theme
	return load(GLOBAL_THEME_PATH) as Theme


static func _heavy_variation_for_size(size: int) -> StringName:
	if size >= 36:
		return VARIATION_HEAVY_LARGE
	if size >= 26:
		return VARIATION_HEAVY_MEDIUM
	return VARIATION_HEAVY_SMALL


static func _label_variation_font(variation: StringName) -> Font:
	var theme := _global_theme()
	if theme != null and theme.has_font("font", variation):
		return theme.get_font("font", variation)
	return null


static func _set_color_ov(target: Control, cname: String, color: Color) -> void:
	if target.has_theme_color_override(cname) and target.get_theme_color(cname).is_equal_approx(color):
		return
	target.add_theme_color_override(cname, color)


static func _set_const_ov(target: Control, name: String, value: int) -> void:
	if target.has_theme_constant_override(name) and target.get_theme_constant(name) == value:
		return
	target.add_theme_constant_override(name, value)


static func _set_font_ov(target: Control, name: String, font: Font) -> void:
	if target.has_theme_font_override(name) and target.get_theme_font(name) == font:
		return
	target.add_theme_font_override(name, font)


static func _restore_color_overrides(target: Control, saved_colors: Dictionary) -> void:
	for cname: String in saved_colors.keys():
		var info: Dictionary = saved_colors[cname]
		if bool(info["has"]):
			_set_color_ov(target, cname, info["value"])
		elif target.has_theme_color_override(cname):
			target.remove_theme_color_override(cname)


static func _restore_outline(target: Control, backup: Dictionary) -> void:
	if bool(backup["outline_has"]):
		_set_const_ov(target, "outline_size", int(backup["outline_value"]))
	elif target.has_theme_constant_override("outline_size"):
		target.remove_theme_constant_override("outline_size")


static func _disconnect_saved(target: Object, backup: Dictionary) -> void:
	for entry: Dictionary in backup["callbacks"]:
		var sig_name: String = entry["signal"]
		var cb: Callable = entry["cb"]
		var source_obj: Object = entry.get("source", target) as Object
		if source_obj != null and is_instance_valid(source_obj) and source_obj.has_signal(sig_name) and source_obj.is_connected(sig_name, cb):
			source_obj.disconnect(sig_name, cb)


# 捕获按钮适配前的全部原生文字覆盖与有效状态颜色，供颜色同步与卸载恢复使用。
static func _capture_button_backup(button: Button) -> Dictionary:
	var colors := {}
	for cname: String in _BUTTON_HIDE_COLORS:
		var has_local := button.has_theme_color_override(cname)
		colors[cname] = {
			"has": has_local,
			"value": button.get_theme_color(cname) if has_local else Color(),
			"resolved": button.get_theme_color(cname),
		}
	var has_outline := button.has_theme_constant_override("outline_size")
	return {
		"colors": colors,
		"outline_has": has_outline,
		"outline_value": button.get_theme_constant("outline_size") if has_outline else 0,
		"callbacks": [],
	}


static func _connect_button_signals(button: Button, backup: Dictionary) -> void:
	var cb := InkTextStyle._on_button_changed.bind(button)
	for sig_name: String in ["draw", "resized", "minimum_size_changed", "theme_changed"]:
		if button.has_signal(sig_name) and not button.is_connected(sig_name, cb):
			button.connect(sig_name, cb)
			(backup["callbacks"] as Array).append({"signal": sig_name, "cb": cb})
	var toggle_cb := InkTextStyle._on_button_toggled.bind(button)
	if button.has_signal("toggled") and not button.is_connected("toggled", toggle_cb):
		button.connect("toggled", toggle_cb)
		(backup["callbacks"] as Array).append({"signal": "toggled", "cb": toggle_cb})


static func _on_button_changed(button: Button) -> void:
	_sync_button(button)


static func _on_button_toggled(_pressed_on: bool, button: Button) -> void:
	_sync_button(button)


static func _ensure_button_overlay(button: Button) -> Label:
	var overlay := button.get_node_or_null(_BUTTON_OVERLAY_NAME) as Label
	if overlay == null:
		overlay = Label.new()
		overlay.name = _BUTTON_OVERLAY_NAME
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.focus_mode = Control.FOCUS_NONE
		overlay.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		overlay.autowrap_mode = TextServer.AUTOWRAP_OFF
		overlay.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		overlay.clip_text = false
		button.add_child(overlay)
	return overlay


# 采集外部在适配后写入的非透明颜色覆盖（如交换态金色），避免被透明覆盖吞掉。
static func _harvest_button_colors(button: Button, backup: Dictionary) -> void:
	var colors: Dictionary = backup["colors"]
	for cname: String in _BUTTON_STATE_COLORS:
		if button.has_theme_color_override(cname):
			var current: Color = button.get_theme_color(cname)
			if current.a > 0.001:
				colors[cname]["has"] = true
				colors[cname]["value"] = current
				colors[cname]["resolved"] = current


static func _apply_hidden_button_overrides(button: Button) -> void:
	for cname: String in _BUTTON_HIDE_COLORS:
		_set_color_ov(button, cname, Color(0.0, 0.0, 0.0, 0.0))
	_set_const_ov(button, "outline_size", 0)


static func _button_state_color(button: Button, backup: Dictionary) -> Color:
	var colors: Dictionary = backup["colors"]
	var mode := button.get_draw_mode()
	match mode:
		BaseButton.DRAW_DISABLED:
			var dis_c: Color = (colors["font_disabled_color"] as Dictionary)["resolved"]
			return dis_c if dis_c.a < 0.99 or _text_luma(dis_c) >= 0.45 else Color(1.0, 1.0, 1.0, 0.55)
		BaseButton.DRAW_HOVER_PRESSED:
			return _map_accent_color((colors["font_hover_pressed_color"] as Dictionary)["resolved"])
		BaseButton.DRAW_PRESSED:
			return _map_accent_color((colors["font_pressed_color"] as Dictionary)["resolved"])
		BaseButton.DRAW_HOVER:
			return _map_accent_color((colors["font_hover_color"] as Dictionary)["resolved"])
	if button.has_focus() and button.focus_mode != Control.FOCUS_NONE:
		return _map_accent_color((colors["font_focus_color"] as Dictionary)["resolved"])
	# 默认主体纯白；亮色语义局部颜色（如反白标签灰白、交换金）保留，旧深字色转为白字以配黑影。
	var normal: Dictionary = colors["font_color"]
	if normal["has"]:
		var nc: Color = normal["resolved"]
		if _text_luma(nc) >= 0.45 or nc.a < 0.99:
			return nc
	return Color(1.0, 1.0, 1.0, 1.0)


# 感知亮度估计，用于识别叠在黑硬阴影上发脏的旧暗色。
static func _text_luma(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


# 亮色悬浮/焦点/按下主题色原样保留；旧暗橄榄色映射为同系亮暖金以维持高对比状态区分。
static func _map_accent_color(orig: Color) -> Color:
	if _text_luma(orig) >= 0.55 or orig.a < 0.99:
		return orig
	return Color(1.0, 0.86, 0.42, orig.a)


static func _button_stylebox(button: Button) -> StyleBox:
	var rtl := button.is_layout_rtl()
	var style_name := "normal"
	match button.get_draw_mode():
		BaseButton.DRAW_HOVER_PRESSED:
			style_name = "hover_pressed" if button.has_theme_stylebox("hover_pressed") else "pressed"
		BaseButton.DRAW_PRESSED:
			style_name = "pressed"
		BaseButton.DRAW_HOVER:
			style_name = "hover"
		BaseButton.DRAW_DISABLED:
			style_name = "disabled"
	var resolved_name := style_name + "_mirrored" if rtl and button.has_theme_stylebox(style_name + "_mirrored") else style_name
	return button.get_theme_stylebox(resolved_name)


# 按 Button/CheckButton 原生文字矩形算法计算覆盖 Label 区域，保证图标与开关空间不被覆盖。
static func _button_text_rect(button: Button) -> Rect2:
	var style := _button_stylebox(button)
	var size := button.size
	var ml := style.get_margin(SIDE_LEFT)
	var mr := style.get_margin(SIDE_RIGHT)
	var mt := style.get_margin(SIDE_TOP)
	var mb := style.get_margin(SIDE_BOTTOM)
	var h_sep := maxf(0.0, float(button.get_theme_constant("h_separation")))

	var left_internal := 0.0
	var right_internal := 0.0
	if button is CheckButton:
		var icon_w: float = _check_icon_size(button).x
		if button.is_layout_rtl():
			left_internal = icon_w
		else:
			right_internal = icon_w
	var left_ihs := left_internal + (h_sep if left_internal > 0.0 else 0.0)
	var right_ihs := right_internal + (h_sep if right_internal > 0.0 else 0.0)

	var drawable_w := size.x - ml - mr - left_ihs - right_ihs
	var drawable_h := size.y - mt - mb
	var text_left := ml + left_ihs
	var area_top := mt

	var icon := button.icon
	if icon == null and button.has_theme_icon("icon"):
		icon = button.get_theme_icon("icon")
	if icon != null:
		var icon_size := _fit_button_icon(button, icon.get_size())
		if button.icon_alignment != HORIZONTAL_ALIGNMENT_CENTER:
			drawable_w -= icon_size.x + h_sep
			if button.icon_alignment == HORIZONTAL_ALIGNMENT_LEFT:
				text_left += icon_size.x + h_sep
		if button.vertical_icon_alignment != VERTICAL_ALIGNMENT_CENTER:
			drawable_h -= icon_size.y
			if button.vertical_icon_alignment == VERTICAL_ALIGNMENT_TOP:
				area_top += icon_size.y
	return Rect2(text_left, area_top, maxf(1.0, drawable_w), maxf(1.0, drawable_h))


static func _check_icon_size(button: CheckButton) -> Vector2:
	var on_tex := button.get_theme_icon("checked_disabled" if button.disabled else "checked")
	var off_tex := button.get_theme_icon("unchecked_disabled" if button.disabled else "unchecked")
	var size := Vector2.ZERO
	if on_tex != null:
		size = on_tex.get_size()
	if off_tex != null:
		size = size.max(off_tex.get_size())
	var max_width := button.get_theme_constant("icon_max_width")
	if max_width > 0 and size.x > float(max_width) and size.x > 0.0:
		size.y = size.y * float(max_width) / size.x
		size.x = float(max_width)
	return size


static func _fit_button_icon(button: Button, icon_size: Vector2) -> Vector2:
	var max_width := button.get_theme_constant("icon_max_width")
	if max_width > 0 and icon_size.x > float(max_width) and icon_size.x > 0.0:
		icon_size.y = icon_size.y * float(max_width) / icon_size.x
		icon_size.x = float(max_width)
	return icon_size.round()


static func _sync_button(button: Button) -> void:
	if button == null or not is_instance_valid(button):
		return
	if button.get_meta(_SYNC_GUARD_META, false):
		return
	button.set_meta(_SYNC_GUARD_META, true)
	_sync_button_inner(button)
	button.set_meta(_SYNC_GUARD_META, false)


static func _sync_button_inner(button: Button) -> void:
	if not button.has_meta(_META_BUTTON_BACKUP):
		return
	var overlay := button.get_node_or_null(_BUTTON_OVERLAY_NAME) as Label
	if overlay == null or not is_instance_valid(overlay):
		return
	var backup: Dictionary = button.get_meta(_META_BUTTON_BACKUP)
	_harvest_button_colors(button, backup)
	_apply_hidden_button_overrides(button)

	var usage: StringName = button.get_meta("_ink_button_usage", &"button")
	var font_size := button.get_theme_font_size("font_size")
	var variation := get_label_variation(font_size, usage)
	if overlay.theme_type_variation != variation:
		overlay.theme_type_variation = variation
	_set_const_ov(overlay, "outline_size", 0)
	_set_const_ov(overlay, "shadow_outline_size", 0)
	_set_color_ov(overlay, "font_outline_color", Color(0.0, 0.0, 0.0, 0.0))
	if overlay.has_theme_font_size_override("font_size") == false or overlay.get_theme_font_size("font_size") != font_size:
		overlay.add_theme_font_size_override("font_size", font_size)

	if overlay.text != button.text:
		overlay.text = button.text
	var align := button.alignment if button.alignment != HORIZONTAL_ALIGNMENT_FILL else HORIZONTAL_ALIGNMENT_LEFT
	if overlay.horizontal_alignment != align:
		overlay.horizontal_alignment = align
	if overlay.vertical_alignment != VERTICAL_ALIGNMENT_CENTER:
		overlay.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var color := _button_state_color(button, backup)
	_set_color_ov(overlay, "font_color", color)
	_set_color_ov(overlay, "font_shadow_color", _shadow_for(color))
	if not overlay.visible:
		overlay.visible = true

	var rect := _button_text_rect(button)
	if overlay.position != rect.position:
		overlay.position = rect.position
	if overlay.size != rect.size:
		overlay.size = rect.size
	if overlay.get_index() != button.get_child_count() - 1:
		button.move_child(overlay, button.get_child_count() - 1)


static func _remove_button_adapter(button: Button) -> void:
	if not button.has_meta(_META_BUTTON_BACKUP):
		return
	var backup: Dictionary = button.get_meta(_META_BUTTON_BACKUP)
	_disconnect_saved(button, backup)
	_restore_color_overrides(button, backup["colors"] as Dictionary)
	_restore_outline(button, backup)
	var overlay := button.get_node_or_null(_BUTTON_OVERLAY_NAME)
	if overlay != null:
		button.remove_child(overlay)
		overlay.queue_free()
	button.remove_meta(_META_BUTTON_BACKUP)
	button.remove_meta("_ink_button_usage")


# 捕获 LineEdit 原生文字样式覆盖与有效颜色。
static func _capture_line_edit_backup(line_edit: LineEdit) -> Dictionary:
	var colors := {}
	for cname: String in _LE_HIDE_COLORS:
		var has_local := line_edit.has_theme_color_override(cname)
		colors[cname] = {
			"has": has_local,
			"value": line_edit.get_theme_color(cname) if has_local else Color(),
			"resolved": line_edit.get_theme_color(cname),
		}
	var has_outline := line_edit.has_theme_constant_override("outline_size")
	var has_font := line_edit.has_theme_font_override("font")
	return {
		"colors": colors,
		"outline_has": has_outline,
		"outline_value": line_edit.get_theme_constant("outline_size") if has_outline else 0,
		"font_has": has_font,
		"font_value": line_edit.get_theme_font("font") if has_font else null,
		"callbacks": [],
	}


static func _connect_line_edit_signals(line_edit: LineEdit, backup: Dictionary) -> void:
	var refresh_cb := InkTextStyle._on_line_edit_refresh.bind(line_edit)
	for sig_name: String in ["draw", "resized", "focus_exited", "focus_entered", "theme_changed"]:
		if line_edit.has_signal(sig_name) and not line_edit.is_connected(sig_name, refresh_cb):
			line_edit.connect(sig_name, refresh_cb)
			(backup["callbacks"] as Array).append({"signal": sig_name, "cb": refresh_cb})
	var text_cb := InkTextStyle._on_line_edit_text_changed.bind(line_edit)
	for sig_name: String in ["text_changed", "text_submitted"]:
		if line_edit.has_signal(sig_name) and not line_edit.is_connected(sig_name, text_cb):
			line_edit.connect(sig_name, text_cb)
			(backup["callbacks"] as Array).append({"signal": sig_name, "cb": text_cb})
	var edit_cb := InkTextStyle._on_line_edit_editing_toggled.bind(line_edit)
	if line_edit.has_signal("editing_toggled") and not line_edit.is_connected("editing_toggled", edit_cb):
		line_edit.connect("editing_toggled", edit_cb)
		(backup["callbacks"] as Array).append({"signal": "editing_toggled", "cb": edit_cb})


static func _on_line_edit_refresh(line_edit: LineEdit) -> void:
	_sync_line_edit(line_edit)


static func _on_line_edit_text_changed(_new_text: String, line_edit: LineEdit) -> void:
	_sync_line_edit(line_edit)


static func _on_line_edit_editing_toggled(_toggled_on: bool, line_edit: LineEdit) -> void:
	_sync_line_edit(line_edit)


static func _ensure_line_edit_overlay(line_edit: LineEdit) -> Control:
	var wrapper := line_edit.get_node_or_null(_LE_OVERLAY_NAME) as Control
	if wrapper == null:
		wrapper = Control.new()
		wrapper.name = _LE_OVERLAY_NAME
		wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrapper.focus_mode = Control.FOCUS_NONE
		wrapper.clip_contents = true
		line_edit.add_child(wrapper)
		var label := Label.new()
		label.name = "InkText"
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.focus_mode = Control.FOCUS_NONE
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.clip_text = false
		wrapper.add_child(label)
	return wrapper


# 非编辑态隐藏原生字形但保留原生节点与选区/光标状态；编辑态恢复原生文字绘制。
static func _set_line_edit_native_text_visible(line_edit: LineEdit, visible_text: bool, backup: Dictionary) -> void:
	if visible_text:
		_restore_color_overrides(line_edit, backup["colors"] as Dictionary)
		_restore_outline(line_edit, backup)
	else:
		for cname: String in _LE_HIDE_COLORS:
			_set_color_ov(line_edit, cname, Color(0.0, 0.0, 0.0, 0.0))
		_set_const_ov(line_edit, "outline_size", 0)


static func _sync_line_edit(line_edit: LineEdit) -> void:
	if line_edit == null or not is_instance_valid(line_edit):
		return
	if line_edit.get_meta(_SYNC_GUARD_META, false):
		return
	line_edit.set_meta(_SYNC_GUARD_META, true)
	_sync_line_edit_inner(line_edit)
	line_edit.set_meta(_SYNC_GUARD_META, false)


static func _sync_line_edit_inner(line_edit: LineEdit) -> void:
	if not line_edit.has_meta(_META_LE_BACKUP):
		return
	var backup: Dictionary = line_edit.get_meta(_META_LE_BACKUP)
	var wrapper := _ensure_line_edit_overlay(line_edit)
	var label := wrapper.get_node("InkText") as Label
	var editing := line_edit.is_editing()

	# 输入文字字体与覆盖层一致，保证点击定位光标时字形宽度不跳变。
	var usage: StringName = line_edit.get_meta("_ink_line_edit_usage", &"compact")
	var font_size := line_edit.get_theme_font_size("font_size")
	var variation := get_label_variation(font_size, usage)
	var font := _label_variation_font(variation)
	if font != null:
		_set_font_ov(line_edit, "font", font)
	if label.theme_type_variation != variation:
		label.theme_type_variation = variation
	if label.get_theme_font_size("font_size") != font_size or not label.has_theme_font_size_override("font_size"):
		label.add_theme_font_size_override("font_size", font_size)

	_set_line_edit_native_text_visible(line_edit, editing, backup)
	wrapper.visible = not editing
	var showing_placeholder := line_edit.text.is_empty() and not line_edit.placeholder_text.is_empty()
	var display_text := line_edit.placeholder_text if showing_placeholder else line_edit.text
	if label.text != display_text:
		label.text = display_text
	var align := line_edit.alignment if line_edit.alignment != HORIZONTAL_ALIGNMENT_FILL else HORIZONTAL_ALIGNMENT_LEFT
	if label.horizontal_alignment != align:
		label.horizontal_alignment = align
	var colors: Dictionary = backup["colors"]
	var color: Color = (colors["font_color"] as Dictionary)["resolved"]
	if showing_placeholder:
		color = (colors["font_placeholder_color"] as Dictionary)["resolved"]
	elif not line_edit.editable:
		color = (colors["font_uneditable_color"] as Dictionary)["resolved"]
	_set_color_ov(label, "font_color", color)
	_set_color_ov(label, "font_shadow_color", _shadow_for(color))

	var style := line_edit.get_theme_stylebox("normal") if line_edit.editable else line_edit.get_theme_stylebox("read_only")
	var ml := style.get_margin(SIDE_LEFT)
	var mr := style.get_margin(SIDE_RIGHT)
	var y_offset := style.get_offset().y
	var y_area := maxf(1.0, line_edit.size.y - style.get_minimum_size().y)
	var label_size := Vector2(maxf(1.0, line_edit.size.x - ml - mr), y_area)
	if wrapper.size != line_edit.size:
		wrapper.size = line_edit.size
	if label.position != Vector2(ml, y_offset):
		label.position = Vector2(ml, y_offset)
	if label.size != label_size:
		label.size = label_size
	if wrapper.get_index() != line_edit.get_child_count() - 1:
		line_edit.move_child(wrapper, line_edit.get_child_count() - 1)


static func _remove_line_edit_adapter(line_edit: LineEdit) -> void:
	if not line_edit.has_meta(_META_LE_BACKUP):
		return
	var backup: Dictionary = line_edit.get_meta(_META_LE_BACKUP)
	_disconnect_saved(line_edit, backup)
	_set_line_edit_native_text_visible(line_edit, true, backup)
	if bool(backup["font_has"]):
		_set_font_ov(line_edit, "font", backup["font_value"])
	elif line_edit.has_theme_font_override("font"):
		line_edit.remove_theme_font_override("font")
	var wrapper := line_edit.get_node_or_null(_LE_OVERLAY_NAME)
	if wrapper != null:
		line_edit.remove_child(wrapper)
		wrapper.queue_free()
	line_edit.remove_meta(_META_LE_BACKUP)
	line_edit.remove_meta("_ink_line_edit_usage")
	if line_edit.get_parent() is SpinBox and is_instance_valid(line_edit.get_parent()):
		(line_edit.get_parent() as SpinBox).remove_meta("_ink_spin_draw_hook")


static func _capture_tab_backup(tab_bar: TabBar) -> Dictionary:
	var colors := {}
	for cname: String in _TAB_HIDE_COLORS:
		var has_local := tab_bar.has_theme_color_override(cname)
		colors[cname] = {
			"has": has_local,
			"value": tab_bar.get_theme_color(cname) if has_local else Color(),
			"resolved": tab_bar.get_theme_color(cname),
		}
	var has_outline := tab_bar.has_theme_constant_override("outline_size")
	return {
		"colors": colors,
		"outline_has": has_outline,
		"outline_value": tab_bar.get_theme_constant("outline_size") if has_outline else 0,
		"callbacks": [],
	}


static func _connect_tab_signals(tab_bar: TabBar, backup: Dictionary) -> void:
	var cb := InkTextStyle._on_tab_bar_changed.bind(tab_bar)
	for sig_name: String in ["draw", "resized", "theme_changed"]:
		if tab_bar.has_signal(sig_name) and not tab_bar.is_connected(sig_name, cb):
			tab_bar.connect(sig_name, cb)
			(backup["callbacks"] as Array).append({"signal": sig_name, "cb": cb})
	var exit_cb := InkTextStyle._on_tab_bar_mouse_exited.bind(tab_bar)
	if tab_bar.has_signal("mouse_exited") and not tab_bar.is_connected("mouse_exited", exit_cb):
		tab_bar.connect("mouse_exited", exit_cb)
		(backup["callbacks"] as Array).append({"signal": "mouse_exited", "cb": exit_cb})
	var gui_cb := InkTextStyle._on_tab_bar_gui_input.bind(tab_bar)
	if tab_bar.has_signal("gui_input") and not tab_bar.is_connected("gui_input", gui_cb):
		tab_bar.connect("gui_input", gui_cb)
		(backup["callbacks"] as Array).append({"signal": "gui_input", "cb": gui_cb})
	var index_cb := InkTextStyle._on_tab_bar_index_changed.bind(tab_bar)
	for sig_name: String in ["tab_changed", "tab_clicked"]:
		if tab_bar.has_signal(sig_name) and not tab_bar.is_connected(sig_name, index_cb):
			tab_bar.connect(sig_name, index_cb)
			(backup["callbacks"] as Array).append({"signal": sig_name, "cb": index_cb})


static func _on_tab_bar_changed(tab_bar: TabBar) -> void:
	_sync_tab_bar(tab_bar)


static func _on_tab_bar_mouse_exited(tab_bar: TabBar) -> void:
	if tab_bar.has_meta("_ink_local_mouse"):
		tab_bar.remove_meta("_ink_local_mouse")
	_sync_tab_bar(tab_bar)


static func _on_tab_bar_gui_input(event: InputEvent, tab_bar: TabBar) -> void:
	if event is InputEventMouse:
		tab_bar.set_meta("_ink_local_mouse", (event as InputEventMouse).position)
		_sync_tab_bar(tab_bar)


static func _on_tab_bar_index_changed(_index: int, tab_bar: TabBar) -> void:
	_sync_tab_bar(tab_bar)


static func _ensure_tab_overlay(tab_bar: TabBar) -> Control:
	var wrapper := tab_bar.get_node_or_null(_TAB_OVERLAY_NAME) as Control
	if wrapper == null:
		wrapper = Control.new()
		wrapper.name = _TAB_OVERLAY_NAME
		wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrapper.focus_mode = Control.FOCUS_NONE
		wrapper.clip_contents = true
		tab_bar.add_child(wrapper)
	return wrapper


static func _tab_is_hovered(tab_bar: TabBar, index: int) -> bool:
	if not tab_bar.is_visible_in_tree() or not tab_bar.has_meta("_ink_local_mouse"):
		return false
	var mpos: Vector2 = tab_bar.get_meta("_ink_local_mouse")
	if not Rect2(Vector2.ZERO, tab_bar.size).has_point(mpos):
		return false
	return tab_bar.get_tab_idx_at_point(mpos) == index


static func _tab_state_color(tab_bar: TabBar, index: int, backup: Dictionary) -> Color:
	var colors: Dictionary = backup["colors"]
	if tab_bar.is_tab_disabled(index):
		return (colors["font_disabled_color"] as Dictionary)["resolved"]
	if index == tab_bar.current_tab:
		return (colors["font_selected_color"] as Dictionary)["resolved"]
	if _tab_is_hovered(tab_bar, index):
		return (colors["font_hovered_color"] as Dictionary)["resolved"]
	return (colors["font_unselected_color"] as Dictionary)["resolved"]


static func _tab_stylebox(tab_bar: TabBar, index: int) -> StyleBox:
	var sb_name := "tab_unselected"
	if tab_bar.is_tab_disabled(index):
		sb_name = "tab_disabled"
	elif index == tab_bar.current_tab:
		sb_name = "tab_selected"
	elif _tab_is_hovered(tab_bar, index):
		sb_name = "tab_hovered"
	return tab_bar.get_theme_stylebox(sb_name, &"TabBar")


static func _sync_tab_bar(tab_bar: TabBar) -> void:
	if tab_bar == null or not is_instance_valid(tab_bar):
		return
	if tab_bar.get_meta(_SYNC_GUARD_META, false):
		return
	tab_bar.set_meta(_SYNC_GUARD_META, true)
	_sync_tab_bar_inner(tab_bar)
	tab_bar.set_meta(_SYNC_GUARD_META, false)


# 同步标签覆盖文字：仅复用按标签索引排列的子 Label，不修改原生标题或选中状态。
static func _sync_tab_bar_inner(tab_bar: TabBar) -> void:
	if not tab_bar.has_meta(_META_TAB_BACKUP):
		return
	var backup: Dictionary = tab_bar.get_meta(_META_TAB_BACKUP)
	var colors: Dictionary = backup["colors"]
	# 采集 TabContainer 或外部重新写入的非透明标签颜色。
	for cname: String in _TAB_HIDE_COLORS:
		if tab_bar.has_theme_color_override(cname):
			var cur: Color = tab_bar.get_theme_color(cname)
			if cur.a > 0.001:
				colors[cname]["resolved"] = cur
				colors[cname]["has"] = true
				colors[cname]["value"] = cur

	for cname: String in _TAB_HIDE_COLORS:
		_set_color_ov(tab_bar, cname, Color(0.0, 0.0, 0.0, 0.0))
	_set_const_ov(tab_bar, "outline_size", 0)

	var wrapper := _ensure_tab_overlay(tab_bar)
	wrapper.clip_contents = tab_bar.clip_tabs
	if wrapper.size != tab_bar.size:
		wrapper.size = tab_bar.size
	var count := tab_bar.tab_count
	while wrapper.get_child_count() > count:
		var extra := wrapper.get_child(wrapper.get_child_count() - 1)
		wrapper.remove_child(extra)
		extra.queue_free()
	while wrapper.get_child_count() < count:
		var label := Label.new()
		label.name = "TabText%d" % wrapper.get_child_count()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.focus_mode = Control.FOCUS_NONE
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		label.clip_text = false
		wrapper.add_child(label)

	var variation: StringName = tab_bar.get_meta("_ink_tab_variation", VARIATION_BOLD_SMALL)
	var font_size := tab_bar.get_theme_font_size("font_size")
	var resolved_var := get_label_variation(font_size, variation)
	var h_sep := maxf(0.0, float(tab_bar.get_theme_constant("h_separation")))
	var start_offset := tab_bar.get_tab_offset()
	var right_limit := tab_bar.size.x
	if tab_bar.get_offset_buttons_visible():
		var inc_icon := tab_bar.get_theme_icon("increment")
		if inc_icon != null:
			right_limit -= inc_icon.get_width()
	var close_policy := tab_bar.get_tab_close_display_policy()

	for i in range(count):
		var label := wrapper.get_child(i) as Label
		var rect := tab_bar.get_tab_rect(i)
		var tab_in_range := i >= start_offset and (i == start_offset or rect.position.x > 0.0)
		var show_label := (
			not tab_bar.is_tab_hidden(i) and tab_in_range and rect.size.x > 0.0
			and rect.position.x < tab_bar.size.x
		)
		label.visible = show_label
		if label.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
			label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		if label.theme_type_variation != resolved_var:
			label.theme_type_variation = resolved_var
		if not label.has_theme_font_size_override("font_size") or label.get_theme_font_size("font_size") != font_size:
			label.add_theme_font_size_override("font_size", font_size)
		var tab_title_now := tab_bar.get_tab_title(i)
		if label.text != tab_title_now:
			label.text = tab_title_now
		if not show_label:
			continue
		var sb := _tab_stylebox(tab_bar, i)
		var ml := sb.get_margin(SIDE_LEFT)
		var mr := sb.get_margin(SIDE_RIGHT)
		var mt := sb.get_margin(SIDE_TOP)
		var mb := sb.get_margin(SIDE_BOTTOM)
		var left_x := rect.position.x + ml
		var avail_w := rect.size.x - ml - mr
		var icon := tab_bar.get_tab_icon(i)
		if icon != null:
			var iw := float(icon.get_width())
			left_x += iw + h_sep
			avail_w -= iw + h_sep
		var close_visible := close_policy == TabBar.CLOSE_BUTTON_SHOW_ALWAYS or (
			close_policy == TabBar.CLOSE_BUTTON_SHOW_ACTIVE_ONLY and i == tab_bar.current_tab
		)
		if close_visible:
			var close_icon := tab_bar.get_theme_icon("close")
			var cw: float = float(close_icon.get_width()) if close_icon != null else 0.0
			avail_w -= cw + h_sep
		if tab_bar.get_tab_button_icon(i) != null:
			avail_w -= float(tab_bar.get_tab_button_icon(i).get_width()) + h_sep

		if label.theme_type_variation != resolved_var:
			label.theme_type_variation = resolved_var
		if label.get_theme_font_size("font_size") != font_size or not label.has_theme_font_size_override("font_size"):
			label.add_theme_font_size_override("font_size", font_size)
		var title := tab_bar.get_tab_title(i)
		if label.text != title:
			label.text = title
		var color := _tab_state_color(tab_bar, i, backup)
		_set_color_ov(label, "font_color", color)
		_set_color_ov(label, "font_shadow_color", _shadow_for(color))
		var label_w := avail_w
		if tab_bar.clip_tabs and tab_bar.get_offset_buttons_visible():
			label_w = minf(avail_w, right_limit - left_x)
		var pos := Vector2(left_x, mt)
		var sz := Vector2(maxf(1.0, label_w), maxf(1.0, tab_bar.size.y - mt - mb))
		if label.position != pos:
			label.position = pos
		if label.size != sz:
			label.size = sz
	if wrapper.get_index() != tab_bar.get_child_count() - 1:
		tab_bar.move_child(wrapper, tab_bar.get_child_count() - 1)


static func _remove_tab_adapter(tab_bar: TabBar) -> void:
	if not tab_bar.has_meta(_META_TAB_BACKUP):
		return
	var backup: Dictionary = tab_bar.get_meta(_META_TAB_BACKUP)
	_disconnect_saved(tab_bar, backup)
	_restore_color_overrides(tab_bar, backup["colors"] as Dictionary)
	_restore_outline(tab_bar, backup)
	var wrapper := tab_bar.get_node_or_null(_TAB_OVERLAY_NAME)
	if wrapper != null:
		tab_bar.remove_child(wrapper)
		wrapper.queue_free()
	tab_bar.remove_meta(_META_TAB_BACKUP)
	tab_bar.remove_meta("_ink_tab_variation")
	if tab_bar.has_meta("_ink_local_mouse"):
		tab_bar.remove_meta("_ink_local_mouse")
