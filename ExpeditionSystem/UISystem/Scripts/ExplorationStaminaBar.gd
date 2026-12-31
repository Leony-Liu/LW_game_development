## 在探索画面底部居中绘制体力分段和耗尽提示，优先使用共享枯笔暗金表现层。
## 只接收展示快照，闪烁只影响空槽底色且不改变实际体力；材质安装失败时回退原 _draw 路径。
extends Control

const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")
const BrassVisual = preload("res://UI/InkBrass/ink_brass_visual.gd")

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
var _segment_visuals: Array = []
var _ink_visuals_ready: bool = false


# 返回独立的默认样式，供面板重置和首次绘制使用。
static func defaults() -> Dictionary:
	var values := {"fill": Color("E4E9D8"), "empty": Color("14171A"), "alert": Color("7A2C26")}
	for key in LIMITS:
		values[key] = LIMITS[key][0]
	return values


# 面板只能读取已生效的副本。
func get_style() -> Dictionary:
	return _style.duplicate()


# 整组校验后再调整底部锚点偏移与格子实例参数，错误预设不部分生效。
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
	if _ink_visuals_ready:
		_layout_segments()
		_refresh_segment_visuals()
	queue_redraw()
	return true


# 首次快照到达前不处理动画，并安装共享 stroke_stamina 材质表现层。
func _ready() -> void:
	set_process(false)
	if not resized.is_connected(_layout_segments):
		resized.connect(_layout_segments)
	if BrassSkin.load_preset(BrassSkin.PATH_STROKE_STAMINA) != null:
		_ink_visuals_ready = true
		_sync_segment_count()
		_layout_segments()
		_refresh_segment_visuals()
	else:
		_ink_visuals_ready = false
		queue_redraw()


# 将当前体力换算为可见格数，只有切入耗尽时从暗红开始。
func refresh(snapshot: Dictionary) -> void:
	var old_count := _segment_visuals.size()
	_segments = snapshot.segments
	_split = clampf(float(snapshot.restart) * _segments / snapshot.maximum, 0.0, 1.0)
	_filled = float(snapshot.current) / snapshot.maximum * _segments
	if _flashing != snapshot.flashing:
		_flashing = snapshot.flashing
		_phase = 0.0
		set_process(_flashing)
	if _ink_visuals_ready:
		_sync_segment_count()
		if _segment_visuals.size() != old_count:
			_layout_segments()
		_refresh_segment_visuals()
	queue_redraw()


# 按样式频率闪烁，暂停或隐藏时不推进；只更新空槽底色不推进体力值。
func _process(delta: float) -> void:
	if is_visible_in_tree():
		_phase = fmod(_phase + delta * TAU * _style.frequency, TAU)
		if _ink_visuals_ready:
			_refresh_segment_visuals()
		queue_redraw()


# 新表现可用时不重复绘制旧矩形；安装失败时保留原回退绘制路径。
func _draw() -> void:
	if _ink_visuals_ready:
		return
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


# 仅在格数变化时增删表现节点，所有格子共享同一 stroke_stamina 材质。
func _sync_segment_count() -> void:
	if not _ink_visuals_ready:
		return
	var target := maxi(0, int(_segments))
	while _segment_visuals.size() > target:
		var extra: Node = _segment_visuals.pop_back() as Node
		if extra != null and is_instance_valid(extra):
			remove_child(extra)
			extra.queue_free()
	while _segment_visuals.size() < target:
		var mat := BrassSkin.load_preset(BrassSkin.PATH_STROKE_STAMINA)
		if mat == null:
			_ink_visuals_ready = false
			_clear_segment_visuals()
			return
		var v := BrassVisual.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not v.configure(mat):
			v.free()
			_ink_visuals_ready = false
			_clear_segment_visuals()
			return
		add_child(v)
		_segment_visuals.append(v)


# 复用原有底部锚点与几何公式摆放各格表现节点，不参与业务布局。
func _layout_segments() -> void:
	var stride: float = float(_style.width) + float(_style.gap)
	var start: float = (size.x - (_segments * stride - _style.gap)) * 0.5
	var seg_h: float = size.y if size.y > 0.0 else float(_style.height)
	for index in range(_segment_visuals.size()):
		var v := _segment_visuals[index] as Control
		if v == null or not is_instance_valid(v):
			continue
		v.position = Vector2(start + index * stride, 0.0)
		v.size = Vector2(float(_style.width), seg_h)


# 同步每格填充比例、第 0 格起跑门槛与耗尽闪烁空槽底色；自定义颜色原样传入实例。
func _refresh_segment_visuals() -> void:
	if not _ink_visuals_ready:
		return
	var background: Color = _style.empty
	if _flashing:
		background = background.lerp(_style.alert, 0.5 + 0.5 * cos(_phase))
	for index in range(_segment_visuals.size()):
		var v := _segment_visuals[index] as BrassVisual
		if v == null or not is_instance_valid(v):
			continue
		var fill_ratio := clampf(_filled - index, 0.0, 1.0)
		var seg_split := float(_split) if index == 0 else 0.0
		v.set_stamina_visual(fill_ratio, seg_split, _style.fill, background, float(_style.outline))


# 仅释放自身创建的表现节点并清空数组，用于失败回退或清理。
func _clear_segment_visuals() -> void:
	for item: Variant in _segment_visuals:
		if item is Node and is_instance_valid(item):
			var node := item as Node
			if node.get_parent() == self:
				remove_child(node)
			node.queue_free()
	_segment_visuals.clear()
