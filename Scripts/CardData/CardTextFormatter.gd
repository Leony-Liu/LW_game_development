## 统一解析卡牌名称/描述翻译键并替换具名动态参数。
## 静态模板与战斗 RuntimeCard 共用一套占位符规则，不做额外伤害计算或战斗结算。
extends RefCounted


# R01 有真实数据来源的基础参数与效果参数。
const SUPPORTED_PARAMS := ["damage", "cost", "time", "bonus_damage", "percent", "multiplier"]
# 后续阶段接入真实效果后才允许提供数值的扩展参数名（R01 仅占位名识别，不填默认值）。
const RESERVED_FUTURE_PARAMS := [
	"duration", "count", "chance", "block", "dodge", "value", "draw", "recovery",
]


# 由稳定 content_key 统一推导名称翻译键（唯一权威映射）。
static func name_key_for(content_key: String) -> String:
	return "card.%s.name" % content_key


# 由稳定 content_key 统一推导描述翻译键（唯一权威映射）。
static func description_key_for(content_key: String) -> String:
	return "card.%s.description" % content_key


# 提取文本中所有具名占位符并校验语法；names 为去重后的占位符名称数组。
static func extract_placeholders(text: String) -> Dictionary:
	var names: Array[String] = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "{":
			var close_index := text.find("}", i + 1)
			if close_index < 0:
				return {"ok": false, "names": names, "error": "存在未闭合的左花括号 {"}
			var inner := text.substr(i + 1, close_index - i - 1)
			if inner.is_empty():
				return {"ok": false, "names": names, "error": "占位符不能为空 {}"}
			if inner.find("{") >= 0:
				return {"ok": false, "names": names, "error": "占位符内部不允许嵌套 {（%s）" % inner}
			if not _is_valid_param_name(inner):
				return {"ok": false, "names": names, "error": "非法占位符 {%s}（仅允许小写字母开头的小写字母/数字/下划线）" % inner}
			if not names.has(inner):
				names.append(inner)
			i = close_index + 1
			continue
		if ch == "}":
			return {"ok": false, "names": names, "error": "存在未配对或多余的右花括号 }"}
		i += 1
	return {"ok": true, "names": names, "error": ""}


# 对完整翻译句子单次扫描替换 {name} 参数，缺失参数以 missing_replacement 填充且不二次展开替换值。
static func format_template(template: String, params: Dictionary, missing_replacement: String = "") -> String:
	var out := ""
	var i := 0
	var n := template.length()
	while i < n:
		var ch := template[i]
		if ch == "{":
			var close_index := template.find("}", i + 1)
			if close_index < 0:
				out += template.substr(i)
				break
			var param_name := template.substr(i + 1, close_index - i - 1)
			if params.has(param_name):
				out += format_value(params[param_name])
			else:
				out += missing_replacement
			i = close_index + 1
			continue
		out += ch
		i += 1
	return out


# 格式化单个参数值：整数值浮点去掉 .0，小数最多保留 4 位并去除多余尾零。
static func format_value(value: Variant) -> String:
	if value is int:
		return str(value)
	if value is float:
		var number := float(value)
		if not is_finite(number):
			return "0"
		var rounded := roundf(number * 10000.0) / 10000.0
		if absf(rounded - roundf(rounded)) < 0.00001:
			return str(int(roundf(rounded)))
		return String.num(rounded, 4)
	return str(value)


# 收集静态 CardData 展示参数：基础字段 + 已验证 CardEffect 的实际参数。
static func build_static_params(data: CardData) -> Dictionary:
	var params := {
		"damage": data.damage,
		"cost": _static_cost(data),
		"time": data.time_cost,
	}
	_append_effect_params(data.effects, params)
	return params


# 收集战斗 RuntimeCard 展示参数：复用 RuntimeCard 公开有效值接口与实际效果参数。
static func build_runtime_params(runtime_card) -> Dictionary:
	var data: Dictionary = runtime_card.get("card_data") if runtime_card != null else {}
	var params := {
		"damage": runtime_card.get_damage() if runtime_card.has_method("get_damage") else int(data.get("damage", 0)),
		"cost": runtime_card.get_resource_cost() if runtime_card.has_method("get_resource_cost") else 0,
		"time": runtime_card.get_time_cost() if runtime_card.has_method("get_time_cost") else int(data.get("time_cost", 0)),
	}
	var effects: Variant = data.get("effects", [])
	if effects is Array:
		_append_effect_params(effects, params)
	return params


# 返回静态模板当前语言下的名称与格式化描述。
static func format_static_card(data: CardData) -> Dictionary:
	if data == null:
		return {"name": "", "description": ""}
	var params := build_static_params(data)
	return {
		"name": format_template(_lookup(data.name_key, data.name), params),
		"description": format_template(_lookup(data.description_key, data.description), params),
	}


# 返回战斗 RuntimeCard 当前语言下的名称与格式化描述（不消耗 Buff、不改战斗状态）。
static func format_runtime_card(runtime_card) -> Dictionary:
	if runtime_card == null:
		return {"name": "", "description": ""}
	var params := build_runtime_params(runtime_card)
	return {
		"name": format_template(_runtime_lookup(runtime_card, "name_key", "name", "Unknown Action"), params),
		"description": format_template(_runtime_lookup(runtime_card, "description_key", "description", ""), params),
	}


# 获取静态模板本地化名称。
static func get_card_name(data: CardData) -> String:
	return str(format_static_card(data)["name"])


# 获取静态模板本地化并填充参数后的描述。
static func get_card_description(data: CardData) -> String:
	return str(format_static_card(data)["description"])


# 获取 RuntimeCard 本地化行动名称（供战斗行动与来源名展示）。
static func get_runtime_name(runtime_card) -> String:
	return str(format_runtime_card(runtime_card)["name"])


# 通过 Godot 原生 TranslationServer 查询当前语言文本，缺失或返回原键时回退简体中文兼容文本。
static func _lookup(key: String, fallback_zh: String) -> String:
	if key.is_empty():
		return fallback_zh
	var translated := String(TranslationServer.translate(StringName(key)))
	if translated.is_empty() or translated == key:
		return fallback_zh
	return translated


# 对 RuntimeCard 字典快照中的翻译键做原生查询与中文回退。
static func _runtime_lookup(runtime_card, key_field: String, fallback_field: String, default_text: String) -> String:
	var data: Dictionary = runtime_card.get("card_data")
	var fallback_text := String(data.get(fallback_field, default_text))
	return _lookup(String(data.get(key_field, "")), fallback_text)


# 静态展示费用统一取基础 action_cost，与主分类无关。
static func _static_cost(data: CardData) -> int:
	return maxi(data.action_cost, 0)


# 从 E_NextAttackDamage 提取固定增伤数值与倍率展示参数；倍率 1.5 的 percent 为 50。
static func _append_effect_params(effects: Variant, params: Dictionary) -> void:
	if not (effects is Array):
		return
	for effect in effects:
		if effect is E_NextAttackDamage:
			var amount: float = effect.amount
			if effect.operation == CardBuff.ModifierType.ADD and not params.has("bonus_damage"):
				params["bonus_damage"] = amount
			elif effect.operation == CardBuff.ModifierType.MULTIPLY and not params.has("percent"):
				params["percent"] = (amount - 1.0) * 100.0
				params["multiplier"] = amount


# 占位符名称语法：小写字母开头，仅含小写字母、数字、下划线。
static func _is_valid_param_name(name: String) -> bool:
	if name.is_empty() or name.length() > 32:
		return false
	for i in name.length():
		var code := name.unicode_at(i)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		var is_under := code == 95
		if i == 0 and not is_lower:
			return false
		if not (is_lower or is_digit or is_under):
			return false
	return true
