## 维护单次远征的探索体力、恢复等待和耗尽锁定。
## 只处理有效移动时间，不依赖场景、战斗资源或界面。
extends RefCounted

const PER_SEGMENT := 50
# 每项依次为默认值、最小值、最大值、调节步长。修改器与配置校验共用。
const LIMITS := {
	"segments": [3, 3, 5, 1],
	"drain": [25, 1, 100, 1],
	"regen": [20, 1, 100, 1],
	"rest_delay": [2.0, 0.0, 10.0, 0.1],
	"empty_delay": [3.0, 0.0, 10.0, 0.1],
	"restart": [25, 1, 50, 1],
}

var _config := defaults()
var _current := float(_config.segments * PER_SEGMENT)
var _waiting := 0.0
var _exhausted := false
var _running := false


# 生成独立的初始配置，旧版速度预设也使用此默认值。
static func defaults() -> Dictionary:
	var values := {}
	for key: String in LIMITS:
		values[key] = LIMITS[key][0]
	return values


# 新远征从满体力开始。
func initialize(config: Dictionary) -> bool:
	if not apply_config(config):
		return false
	restore_full()
	return true


# 整组验证后再替换；调整格数保留已有点数，降低上限时截断。
func apply_config(config: Dictionary) -> bool:
	if config.size() != LIMITS.size():
		return false
	for key: String in LIMITS:
		var value: Variant = config.get(key)
		if not (value is int or value is float) or not is_finite(float(value)):
			return false
		var bounds: Array = LIMITS[key]
		if value < bounds[1] or value > bounds[2] or not is_equal_approx(float(value), snappedf(value, bounds[3])):
			return false
	_config = config.duplicate()
	_current = minf(_current, _config.segments * PER_SEGMENT)
	_waiting = minf(_waiting, _config.empty_delay if _exhausted else _config.rest_delay)
	if _current >= _config.restart:
		_exhausted = false
	return true


# 每次起跑都需达到门槛，连续奔跑可以消耗到零。
func can_sprint() -> bool:
	return _running or _current >= _config.restart


# 以物理秒推进，等待跨帧结束时仅将剩余时间计入恢复。返回显示是否变化。
func advance(delta: float, sprinting: bool, moved: bool) -> bool:
	if delta <= 0.0 or not is_finite(delta):
		return false
	if sprinting and moved and can_sprint():
		_current = maxf(0.0, _current - _config.drain * delta)
		_exhausted = is_zero_approx(_current)
		_running = not _exhausted
		if _exhausted:
			_current = 0.0
		_waiting = _config.empty_delay if _exhausted else _config.rest_delay
		return true
	# 即使仍在等待恢复，也要立即撤销低体力时的连续奔跑资格。
	var stopped := _running
	_running = false
	var maximum := float(_config.segments * PER_SEGMENT)
	if _current >= maximum:
		return false
	var rest := maxf(0.0, delta - _waiting)
	_waiting = maxf(0.0, _waiting - delta)
	if is_zero_approx(_waiting):
		_waiting = 0.0
	if rest > 0.0:
		_current = minf(maximum, _current + rest * _config.regen)
		if _current >= _config.restart or is_equal_approx(_current, _config.restart):
			_current = maxf(_current, _config.restart)
			_exhausted = false
	return stopped or rest > 0.0 or (_exhausted and _waiting == 0.0)


# 回满时同时清除起跑限制和恢复等待。
func restore_full() -> void:
	_running = false
	_current = _config.segments * PER_SEGMENT
	_waiting = 0.0
	_exhausted = false


# 提供显示所需的分段、点数与耗尽警示状态，配置另供调试页查询。
func build_snapshot() -> Dictionary:
	return {
		"current": _current, "maximum": _config.segments * PER_SEGMENT,
		"segments": int(_config.segments), "flashing": _exhausted and _waiting > 0.0,
	}


# 返回独立的调试配置副本，避免界面操作直接改写运行状态。
func get_config() -> Dictionary:
	return _config.duplicate()
