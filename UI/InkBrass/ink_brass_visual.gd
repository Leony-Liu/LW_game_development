## 枯笔暗金非文字装饰层，负责共享材质绑定、实例参数、局部动效与尺寸同步。
## 不拥有业务状态，不修改共享材质，不参与鼠标输入或容器外业务逻辑。
class_name InkBrassVisual
extends TextureRect

const HOVER_IN_DURATION := 0.10
const HOVER_OUT_DURATION := 0.15
const PRESS_RELEASE_DURATION := 0.10
const DAMAGE_BUFFER_DURATION := 0.25

static var _shared_white_tex: ImageTexture = null

var _kind: String = ""
var _hover_tween: Tween
var _reveal_tween: Tween
var _buffer_tween: Tween
var _press_tween: Tween
var _progress: float = 1.0
var _progress_target: float = 1.0
var _prev_progress: float = 1.0
var _disabled: bool = false
var _last_size: Vector2 = Vector2(-1.0, -1.0)


# 返回共享的 1×1 白色绘制输入纹理，仅延迟创建一次供全部装饰层复用。
static func white_texture() -> Texture2D:
	if _shared_white_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 1.0, 1.0, 1.0))
		_shared_white_tex = ImageTexture.create_from_image(img)
	return _shared_white_tex


# 初始化非交互装饰层属性，绑定尺寸变化同步。
func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE


# 进入场景树时确保尺寸信号已连接。
func _ready() -> void:
	if not resized.is_connected(_sync_size):
		resized.connect(_sync_size)
	_sync_size()


# 校验并绑定共享材质与源纹理，初始化实例参数而不修改共享材质。
func configure(preset: ShaderMaterial, source: Texture2D = null) -> bool:
	if preset == null or not is_instance_valid(preset) or preset.shader == null:
		push_error("[InkBrassVisual] configure 失败：共享材质为空或 Shader 缺失。")
		return false
	var kind := _shader_kind(preset)
	if kind.is_empty():
		push_error("[InkBrassVisual] configure 失败：材质未使用批准的 UI01 Shader。")
		return false
	_stop_tweens()
	_kind = kind
	material = preset
	texture = source if source != null else white_texture()
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	_progress = 1.0
	_progress_target = 1.0
	_prev_progress = 1.0
	_disabled = false
	var sd_val := float(posmod(get_instance_id(), 997)) * 0.137
	if not resized.is_connected(_sync_size):
		resized.connect(_sync_size)

	set_instance_shader_parameter("seed_offset", sd_val)
	match _kind:
		"stroke":
			_set_f("progress", 1.0)
			_set_f("buffered_progress", 0.0)
			_set_f("reveal", 1.0)
			_set_f("hover_amount", 0.0)
			_set_f("alert_amount", 0.0)
			_set_f("split_ratio", 0.0)
			_set_f("outline_px", 0.0)
		"slot":
			_set_f("has_icon", 1.0 if source != null else 0.0)
			_set_f("is_empty", 0.0)
			_set_f("is_locked", 0.0)
			_set_f("is_selected", 0.0)
			_set_f("hover_amount", 0.0)
			_set_f("cooldown_ratio", 0.0)
			_set_f("show_ring", 1.0)
			_set_f("show_silhouette", 1.0)
		"panel":
			_set_f("hover_amount", 0.0)
			_set_f("pressed_amount", 0.0)
			_set_f("selected_amount", 0.0)
			_set_f("disabled_amount", 0.0)
	_last_size = Vector2(-1.0, -1.0)
	_sync_size()
	return true


# 更新主填充比例；buffered 为 true 时提供 0.25 秒受损缓冲且治疗立即取消缓冲。
func set_progress(value: float, buffered: bool = false) -> void:
	if _kind != "stroke" or material == null:
		return
	var v := clampf(value, 0.0, 1.0)
	if buffered:
		if is_equal_approx(v, _progress_target):
			return
		var cur_buf := _num(get_instance_shader_parameter("buffered_progress"), v)
		_progress = v
		_progress_target = v
		_set_f("progress", v)
		_stop_tween(_buffer_tween)
		_buffer_tween = null
		if v >= _prev_progress - 0.0001 or cur_buf <= v + 0.0005:
			_set_f("buffered_progress", v)
		elif is_inside_tree():
			_buffer_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_buffer_tween.tween_method(Callable(self, "_set_buffer_param"), cur_buf, v, DAMAGE_BUFFER_DURATION)
		else:
			_set_f("buffered_progress", v)
		_prev_progress = v
	else:
		if is_equal_approx(v, _progress) and not _disabled:
			_set_f("progress", v)
			return
		_stop_tween(_buffer_tween)
		_buffer_tween = null
		_progress = v
		_progress_target = v
		_prev_progress = v
		_set_f("progress", v)
		_set_f("buffered_progress", v)


# 同步悬停或键盘焦点表现，进入 0.10 秒、退出 0.15 秒，旧 Tween 先终止。
func set_hovered(active: bool, animate: bool = true) -> void:
	if material == null:
		return
	var on := active and not _disabled
	_stop_tween(_hover_tween)
	_stop_tween(_reveal_tween)
	_hover_tween = null
	_reveal_tween = null
	var target_h := 1.0 if on else 0.0
	var uses_reveal := _kind == "stroke" and _material_mode() == 2
	var cur_h := _num(get_instance_shader_parameter("hover_amount"), target_h)
	if uses_reveal:
		var cur_r := _num(get_instance_shader_parameter("reveal"), 1.0)
		var target_r := 1.0 if on else 0.0
		if not animate or not is_inside_tree():
			_set_f("hover_amount", target_h)
			_set_f("reveal", target_r)
			return
		var dur := HOVER_IN_DURATION if on else HOVER_OUT_DURATION
		_hover_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_hover_tween.tween_method(Callable(self, "_set_hover_param"), cur_h, target_h, dur)
		_reveal_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_reveal_tween.tween_method(Callable(self, "_set_reveal_param"), cur_r, target_r, dur)
	else:
		if not animate or not is_inside_tree():
			_set_f("hover_amount", target_h)
		elif absf(cur_h - target_h) > 0.001:
			var dur2 := HOVER_IN_DURATION if on else HOVER_OUT_DURATION
			_hover_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_hover_tween.tween_method(Callable(self, "_set_hover_param"), cur_h, target_h, dur2)
		else:
			_set_f("hover_amount", target_h)


# 立即同步按压视觉，释放恢复 0.10 秒；不发射 pressed 或调用业务回调。
func set_pressed_visual(active: bool) -> void:
	if _kind != "panel" or material == null:
		return
	_stop_tween(_press_tween)
	_press_tween = null
	var target_p := 1.0 if active and not _disabled else 0.0
	var cur_p := _num(get_instance_shader_parameter("pressed_amount"), target_p)
	if target_p > 0.5 or not is_inside_tree():
		_set_f("pressed_amount", target_p)
	elif absf(cur_p - target_p) > 0.001:
		_press_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_press_tween.tween_method(Callable(self, "_set_pressed_param"), cur_p, target_p, PRESS_RELEASE_DURATION)
	else:
		_set_f("pressed_amount", target_p)


# 同步选中表现实例参数，不修改 button_pressed 或选择数据。
func set_selected_visual(active: bool) -> void:
	if material == null:
		return
	if _kind == "panel":
		_set_f("selected_amount", 1.0 if active else 0.0)
	elif _kind == "slot":
		_set_f("is_selected", 1.0 if active else 0.0)


# 同步禁用视觉，取消悬停与按压残留，不修改真实 disabled 属性。
func set_disabled_visual(active: bool) -> void:
	_disabled = active
	if material == null:
		return
	if _kind == "panel":
		_set_f("disabled_amount", 1.0 if active else 0.0)
	if active:
		_stop_tween(_hover_tween)
		_stop_tween(_reveal_tween)
		_stop_tween(_press_tween)
		_hover_tween = null
		_reveal_tween = null
		_press_tween = null
		_set_f("hover_amount", 0.0)
		if _kind == "stroke" and _material_mode() == 2:
			_set_f("reveal", 0.0)
		elif _kind == "panel":
			_set_f("pressed_amount", 0.0)


# 同步槽位图标、锁定、冷却、选中与源纹理实例参数；空槽不显示伪冷却。
func set_slot_visual(has_item: bool, locked: bool, cooldown_ratio: float, selected: bool, source: Texture2D = null) -> void:
	if _kind != "slot" or material == null:
		return
	var show_icon := has_item and source != null
	var next_tex := source if source != null else white_texture()
	if texture != next_tex:
		texture = next_tex
	_set_f("has_icon", 1.0 if show_icon else 0.0)
	_set_f("is_empty", 0.0 if has_item else 1.0)
	_set_f("is_locked", 1.0 if locked and has_item else 0.0)
	_set_f("cooldown_ratio", clampf(cooldown_ratio, 0.0, 1.0) if has_item else 0.0)
	_set_f("is_selected", 1.0 if selected else 0.0)


# 同步探索体力单格比例、起跑门槛、颜色与轮廓参数。
func set_stamina_visual(fill_ratio: float, split_ratio: float, fill_color: Color, empty_color: Color, outline: float) -> void:
	if _kind != "stroke" or material == null:
		return
	_set_f("progress", clampf(fill_ratio, 0.0, 1.0))
	_set_f("split_ratio", clampf(split_ratio, 0.0, 1.0))
	_set_vec4("fill_tint", Vector4(fill_color.r, fill_color.g, fill_color.b, 1.0))
	_set_vec4("empty_tint", Vector4(empty_color.r, empty_color.g, empty_color.b, 1.0))
	_set_f("outline_px", maxf(0.0, outline))


# 终止本节点全部 Tween 并恢复可重新同步的中性视觉参数。
func reset_visual() -> void:
	_stop_tweens()
	_disabled = false
	_progress = 1.0
	_progress_target = 1.0
	_prev_progress = 1.0
	if material == null:
		return
	_set_f("hover_amount", 0.0)
	match _kind:
		"stroke":
			_set_f("progress", 1.0)
			_set_f("buffered_progress", 0.0)
			_set_f("reveal", 0.0 if _material_mode() == 2 else 1.0)
			_set_f("alert_amount", 0.0)
		"slot":
			_set_f("is_locked", 0.0)
			_set_f("cooldown_ratio", 0.0)
		"panel":
			_set_f("pressed_amount", 0.0)
			_set_f("selected_amount", 0.0)
			_set_f("disabled_amount", 0.0)


# 将控件尺寸传给实例参数，零或负尺寸安全跳过，不使用轮询。
func _sync_size() -> void:
	if material == null or _kind.is_empty():
		return
	if size.is_equal_approx(_last_size):
		return
	_last_size = size
	if size.x > 0.0 and size.y > 0.0:
		set_instance_shader_parameter("control_size", size)


# 离树时终止全部局部动效。
func _exit_tree() -> void:
	_stop_tweens()


# 停止本组件四类表现 Tween 并清空引用。
func _stop_tweens() -> void:
	_stop_tween(_hover_tween)
	_stop_tween(_reveal_tween)
	_stop_tween(_buffer_tween)
	_stop_tween(_press_tween)
	_hover_tween = null
	_reveal_tween = null
	_buffer_tween = null
	_press_tween = null


static func _stop_tween(tw: Tween) -> void:
	if tw != null and tw.is_valid() and tw.is_running():
		tw.kill()


func _material_mode() -> int:
	if material is ShaderMaterial:
		var m: Variant = (material as ShaderMaterial).get_shader_parameter("mode")
		if m != null:
			return int(m)
	return -1


func _set_f(param: String, value: float) -> void:
	set_instance_shader_parameter(param, value)


func _set_vec4(param: String, value: Vector4) -> void:
	set_instance_shader_parameter(param, value)


func _set_hover_param(v: float) -> void:
	_set_f("hover_amount", v)


func _set_reveal_param(v: float) -> void:
	_set_f("reveal", v)


func _set_buffer_param(v: float) -> void:
	_set_f("buffered_progress", v)


func _set_pressed_param(v: float) -> void:
	_set_f("pressed_amount", v)


static func _num(value: Variant, fallback: float) -> float:
	if value is float or value is int:
		return float(value)
	return fallback


static func _shader_kind(mat: ShaderMaterial) -> String:
	if mat.shader == null:
		return ""
	var p := mat.shader.resource_path
	if p.ends_with("ui_ink_stroke.gdshader"):
		return "stroke"
	if p.ends_with("ui_ink_slot.gdshader"):
		return "slot"
	if p.ends_with("ui_ink_panel.gdshader"):
		return "panel"
	return ""
