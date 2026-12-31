## 战斗基础可调参数模型：集中管理 AP、恢复、主动行动费用/耗时与手牌参数的默认值、范围和校验。
## 纯 RefCounted 配置对象：不保存当前 AP、恢复进度、当前手牌、Buff、战斗锁或无限 AP 等作弊开关。
class_name CombatTuning
extends RefCounted

const PRESET_PATH := "user://combat_tuning.cfg"
const PRESET_VERSION := 1
const MAX_SAFE_INT := 2147483647

const PARAM_ORDER := [
	"initial_action_points", "max_action_points", "recovery_interval", "recovery_amount",
	"draw_cost", "discard_cost", "wait_cost", "wait_time", "initial_hand_size", "hand_limit",
]

# 唯一默认值与范围来源：默认 5/5、40/1、补1/弃0/等0、等待10、起手5、上限5。
const PARAM_DEFS := {
	"initial_action_points": {
		"label": "初始行动力", "default": 5, "low": 0, "high": 30, "step": 1,
		"group": "action_points", "description": "下一场战斗开始时的行动力，不能超过最大行动力",
	},
	"max_action_points": {
		"label": "最大行动力", "default": 5, "low": 1, "high": 30, "step": 1,
		"group": "action_points", "description": "行动力上限，立即生效，超出上限的当前 AP 会被截断",
	},
	"recovery_interval": {
		"label": "自然恢复间隔", "default": 40, "low": 1, "high": 200, "step": 1,
		"group": "action_points", "description": "每经过多少逻辑时间恢复一次，修改时按比例折算进度",
	},
	"recovery_amount": {
		"label": "单次恢复量", "default": 1, "low": 0, "high": 30, "step": 1,
		"group": "action_points", "description": "每次跨过恢复间隔补充的 AP，0 表示不自然恢复",
	},
	"draw_cost": {
		"label": "主动补牌费用", "default": 1, "low": 0, "high": 30, "step": 1,
		"group": "hand_action", "description": "主动补牌实际抽到至少 1 张牌时收取一次 AP",
	},
	"discard_cost": {
		"label": "主动弃牌费用", "default": 0, "low": 0, "high": 30, "step": 1,
		"group": "hand_action", "description": "每成功主动弃掉一张手牌收取一次 AP",
	},
	"wait_cost": {
		"label": "主动等待费用", "default": 0, "low": 0, "high": 30, "step": 1,
		"group": "hand_action", "description": "主动等待费用，余额不足时自动执行免费基础等待",
	},
	"wait_time": {
		"label": "主动等待耗时", "default": 10, "low": 1, "high": 100, "step": 1,
		"group": "hand_action", "description": "主动等待推进的逻辑时间",
	},
	"initial_hand_size": {
		"label": "初始手牌数量", "default": 5, "low": 1, "high": 20, "step": 1,
		"group": "hand_action", "description": "下一场战斗起手抽牌数量，不能超过手牌上限",
	},
	"hand_limit": {
		"label": "手牌数量上限", "default": 5, "low": 1, "high": 20, "step": 1,
		"group": "hand_action", "description": "手牌上限立即生效，降低时不删除已持有手牌",
	},
}

var initial_action_points: int = 5
var max_action_points: int = 5
var recovery_interval: int = 40
var recovery_amount: int = 1
var draw_cost: int = 1
var discard_cost: int = 0
var wait_cost: int = 0
var wait_time: int = 10
var initial_hand_size: int = 5
var hand_limit: int = 5


# 创建统一默认参数对象。
static func create_defaults() -> CombatTuning:
	return CombatTuning.new()


# 返回完全独立的参数副本。
func clone() -> CombatTuning:
	var copy := CombatTuning.new()
	for key: String in PARAM_ORDER:
		copy.set(key, int(get(key)))
	return copy


# 校验当前全部字段的范围与跨字段约束；失败返回具体字段与原因，不修改自身。
func validate() -> Dictionary:
	for key: String in PARAM_ORDER:
		var def: Dictionary = PARAM_DEFS[key]
		var value := int(get(key))
		if value < int(def.low) or value > int(def.high):
			return {"ok": false, "field": key, "error": "%s 超出允许范围 %d～%d（当前 %d）" % [String(def.label), int(def.low), int(def.high), value]}
	if max_action_points <= 0:
		return {"ok": false, "field": "max_action_points", "error": "最大行动力必须大于 0"}
	if initial_action_points > max_action_points:
		return {"ok": false, "field": "initial_action_points", "error": "初始行动力不能超过最大行动力（%d > %d）" % [initial_action_points, max_action_points]}
	if recovery_interval <= 0:
		return {"ok": false, "field": "recovery_interval", "error": "恢复间隔必须大于 0"}
	if wait_time <= 0:
		return {"ok": false, "field": "wait_time", "error": "主动等待耗时必须大于 0"}
	if draw_cost < 0 or discard_cost < 0 or wait_cost < 0:
		return {"ok": false, "field": "draw_cost", "error": "行动费用不能为负"}
	if initial_hand_size > hand_limit:
		return {"ok": false, "field": "initial_hand_size", "error": "初始手牌数量不能超过手牌上限（%d > %d）" % [initial_hand_size, hand_limit]}
	if hand_limit < 1 or hand_limit > 20:
		return {"ok": false, "field": "hand_limit", "error": "手牌上限必须在 1～20 内"}
	return {"ok": true, "field": "", "error": ""}


# 仅输出可序列化的 10 个基础调试参数字典，不含任何运行时状态。
func to_dictionary() -> Dictionary:
	var data := {}
	for key: String in PARAM_ORDER:
		data[key] = int(get(key))
	return data


# 完整解析并校验参数字典：严格整数、键集合精确、范围与跨字段约束全部通过才返回独立候选，失败零部分套用。
static func from_dictionary(data: Variant) -> Dictionary:
	if not (data is Dictionary):
		return {"ok": false, "error": "参数预设必须是字典", "tuning": null}
	var raw: Dictionary = data
	if raw.size() != PARAM_ORDER.size():
		return {"ok": false, "error": "参数预设键数量不符（期望 %d，实际 %d）" % [PARAM_ORDER.size(), raw.size()], "tuning": null}
	var candidate := CombatTuning.new()
	for key: String in PARAM_ORDER:
		if not raw.has(key):
			return {"ok": false, "error": "参数预设缺少字段 %s" % key, "tuning": null}
		var value: Variant = raw[key]
		if typeof(value) != TYPE_INT:
			return {"ok": false, "error": "字段 %s 必须为严格整数（拒绝小数、字符串、布尔或 NaN/Infinity）" % key, "tuning": null}
		var int_val := int(value)
		if int_val < 0 or int_val > MAX_SAFE_INT:
			return {"ok": false, "error": "字段 %s 数值超出安全整数范围" % key, "tuning": null}
		candidate.set(key, int_val)
	for extra_key in raw.keys():
		if not PARAM_ORDER.has(String(extra_key)):
			return {"ok": false, "error": "参数预设包含未知字段 %s" % String(extra_key), "tuning": null}
	var check := candidate.validate()
	if not bool(check["ok"]):
		return {"ok": false, "error": String(check["error"]), "field": String(check["field"]), "tuning": null}
	return {"ok": true, "error": "", "field": "", "tuning": candidate}


# 向修改器提供只读参数定义列表副本（含 TuningRow 兼容的 initial 字段）。
static func get_definitions() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for key: String in PARAM_ORDER:
		var src: Dictionary = PARAM_DEFS[key]
		var entry := {
			"id": key,
			"label": String(src["label"]),
			"default": int(src["default"]),
			"initial": int(src["default"]),
			"low": float(src["low"]),
			"high": float(src["high"]),
			"step": float(src["step"]),
			"group": String(src["group"]),
			"description": String(src["description"]),
		}
		list.append(entry)
	return list
