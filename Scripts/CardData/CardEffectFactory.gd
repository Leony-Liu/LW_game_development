## 将 CSV 白名单效果类型与参数映射为合法 CardEffect Resource。
## 只实例化已批准效果并校验其参数；拒绝脚本路径、动态代码及未知操作。
extends RefCounted


const TYPE_NEXT_ATTACK_DAMAGE := "next_attack_damage"

# 集中维护效果类型英文标识与已批准中文枚举映射，键统一为小写去空白形式。
const EFFECT_TYPE_ALIASES := {
	"next_attack_damage": TYPE_NEXT_ATTACK_DAMAGE,
	"e_nextattackdamage": TYPE_NEXT_ATTACK_DAMAGE,
	"下一次攻击增伤": TYPE_NEXT_ATTACK_DAMAGE,
}

# 集中维护 CardBuff.ModifierType 的英文及中文枚举映射。
const OPERATION_ALIASES := {
	"add": CardBuff.ModifierType.ADD,
	"固定增伤": CardBuff.ModifierType.ADD,
	"multiply": CardBuff.ModifierType.MULTIPLY,
	"倍率增伤": CardBuff.ModifierType.MULTIPLY,
}


class BuildResult:
	extends RefCounted
	var succeeded: bool = false
	var effect: CardEffect = null
	var canonical_type: String = ""
	var operation: int = -1
	var value: float = 0.0
	var error_field: String = ""
	var error_reason: String = ""


# 将 CSV effect_type 原文归一为内部稳定效果标识；未在白名单返回空字符串。
static func normalize_effect_type(raw: String) -> String:
	var key := raw.strip_edges().to_lower()
	return String(EFFECT_TYPE_ALIASES.get(key, ""))


# 按白名单创建单个效果资源；输入为原始 CSV 字符串，失败时返回具体字段与原因。
static func create_effect(effect_type: String, operation: String, value: String) -> BuildResult:
	var result := BuildResult.new()
	var canonical := normalize_effect_type(effect_type)
	result.canonical_type = canonical
	if canonical.is_empty():
		result.error_field = "effect_type"
		result.error_reason = "未知或不允许的效果类型：%s" % effect_type
		return result

	var op_variant: Variant = OPERATION_ALIASES.get(operation.strip_edges().to_lower(), null)
	if op_variant == null:
		result.error_field = "operation"
		result.error_reason = "不支持的操作类型（next_attack_damage 仅支持 ADD/固定增伤 或 MULTIPLY/倍率增伤）：%s" % operation
		return result
	var op := int(op_variant)
	result.operation = op

	var parsed := _parse_float_strict(value)
	if not bool(parsed["ok"]):
		result.error_field = "value"
		result.error_reason = String(parsed["error"]) + "（原值：%s）" % value
		return result
	var amount := float(parsed["value"])
	result.value = amount

	if canonical == TYPE_NEXT_ATTACK_DAMAGE:
		# 与 E_NextAttackDamage.append_to_action 的运行时约束保持一致。
		if op == CardBuff.ModifierType.ADD:
			if not (amount > 0.0):
				result.error_field = "value"
				result.error_reason = "固定增伤 ADD 的 value 必须大于 0（原值：%s）" % value
				return result
		elif op == CardBuff.ModifierType.MULTIPLY:
			if not (amount > 1.0):
				result.error_field = "value"
				result.error_reason = "倍率增伤 MULTIPLY 的 value 必须大于 1.0（1.5 表示 1.5 倍，原值：%s）" % value
				return result
		var effect := E_NextAttackDamage.new()
		effect.operation = op
		effect.amount = amount
		result.effect = effect
		result.succeeded = true
		return result

	result.error_field = "effect_type"
	result.error_reason = "效果类型尚未接入工厂：%s" % canonical
	return result


# 严格解析有限浮点数，预检指数范围避免引擎层 strtod 溢出警告。
static func _parse_float_strict(raw_value: String) -> Dictionary:
	var raw := raw_value
	if raw.is_empty() or raw != raw.strip_edges():
		return {"ok": false, "error": "数值字段不能为空或包含首尾空白"}
	var lower := raw.to_lower()
	if lower.contains("nan") or lower.contains("inf"):
		return {"ok": false, "error": "不接受 NaN、Infinity 或非有限浮点数"}
	if raw.length() > 64 or not raw.is_valid_float():
		return {"ok": false, "error": "必须为合法十进制数值"}
	var exp_index := maxi(raw.find("e"), raw.find("E"))
	if exp_index >= 0:
		var exp_part := raw.substr(exp_index + 1).trim_prefix("+")
		if exp_part.begins_with("-"):
			exp_part = exp_part.substr(1)
		if exp_part.is_empty() or exp_part.length() > 3:
			return {"ok": false, "error": "浮点数指数超出可表示范围"}
		for i in exp_part.length():
			var code := exp_part.unicode_at(i)
			if code < 48 or code > 57:
				return {"ok": false, "error": "浮点数指数必须为十进制整数"}
		if exp_part.to_int() > 308:
			return {"ok": false, "error": "浮点数指数超出可表示范围（绝对值不得超过 308）"}
	var number := raw.to_float()
	if not is_finite(number):
		return {"ok": false, "error": "数值超出有限浮点表示范围"}
	return {"ok": true, "value": number}
