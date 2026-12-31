## 在探索画面底部居中绘制体力分段和耗尽提示。
## 只接收展示快照，闪烁不会改变实际恢复时间。
extends Control

const LIMITS := {
	"width": [80, 40, 160, 1], "height": [10, 6, 40, 1], "gap": [5, 2, 24, 1],
	"bottom": [50, 8, 300, 1], "outline": [2, 0, 3, 1], "frequency": [2.0, 0.5, 6.0, 0.1],
}
var _style := defaults()
var _split := 0.5
var _segments := 0
var _filled := 0.0
var _flashing := false
var _phase := 0.0


# 返回独立的默认样式，供面板重置和首次绘制使用。
static func defaults() -> Dictionary:
	var values := {"fill": Color.WHITE, "empty": Color("#b8b8b8"), "alert": Color("#8b2028")}
	for key in LIMITS:
		values[key] = LIMITS[key][0]
	return values


# 面板只能读取已生效的副本。
func get_style() -> Dictionary:
	return _style.duplicate()


# 整组校验后再调整底部锚点偏移，错误预设不部分生效。
func apply_style(settings: Dictionary) -> bool:
	if settings.size() != _style.size():
		return false
	for key in _style:
		var value: Variant = settings.get(key)
		if LIMITS.has(key):
			if not (value is float or value is int) or not is_finite(value):
				return false
			if value < LIMITS[key][1] or value > LIMITS[key][2]:
				return false
		elif not value is Color or value != value.clamp():
			return false
	_style = settings.duplicate()
	offset_top = -_style.bottom - _style.height
	offset_bottom = -_style.bottom
	queue_redraw()
	return true


# 首次快照到达前不处理动画。
func _ready() -> void:
	set_process(false)


# 将当前体力换算为可见格数，只有切入耗尽时从暗红开始。
func refresh(snapshot: Dictionary) -> void:
	_segments = snapshot.segments
	_split = clampf(float(snapshot.restart) * _segments / snapshot.maximum, 0.0, 1.0)
	_filled = float(snapshot.current) / snapshot.maximum * _segments
	if _flashing != snapshot.flashing:
		_flashing = snapshot.flashing
		_phase = 0.0
		set_process(_flashing)
	queue_redraw()


# 按样式频率闪烁，暂停或隐藏时不推进。
func _process(delta: float) -> void:
	if is_visible_in_tree():
		_phase = fmod(_phase + delta * TAU * _style.frequency, TAU)
		queue_redraw()


# 整条固定下缘，各格从左向右填充并保留暗色轮廓。
func _draw() -> void:
	var stride: float = _style.width + _style.gap
	var start: float = (size.x - (_segments * stride - _style.gap)) * 0.5
	var background: Color = _style.empty
	if _flashing:
		background = background.lerp(_style.alert, 0.5 + 0.5 * cos(_phase))
	for index in _segments:
		var rect := Rect2(start + index * stride, 0, _style.width, size.y)
		var border := Color("#141414")
		if _style.outline > 0:
			draw_rect(rect.grow(_style.outline), border)
		draw_rect(rect, background)
		var fill := rect
		fill.size.x *= clampf(_filled - index, 0.0, 1.0)
		if fill.size.x > 0.0:
			draw_rect(fill, _style.fill)
		# 只切分最后耗尽的格，保留连续填充比例和总宽。整格门槛复用格边。
		if index == 0 and _split > 0.0 and _split < 1.0:
			var cut := rect.size.x * _split
			var half := minf(1.5, minf(cut, rect.size.x - cut) * 0.5)
			draw_rect(Rect2(start + cut - half, 0, half * 2, size.y), border)
