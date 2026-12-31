## 卡牌 CSV 候选数据集加载器：读取基础表、效果表与语言表，完整校验后在内存构建 CardData。
## 不修改全局数据库、不注册翻译、不创建玩家卡牌实例，也不回退扫描旧 .tres。
extends RefCounted


const CsvReader = preload("res://Scripts/Content/CsvTableReader.gd")
const EffectFactory = preload("res://Scripts/CardData/CardEffectFactory.gd")
const Localization = preload("res://Scripts/Content/ContentLocalization.gd")
const TextFormatter = preload("res://Scripts/CardData/CardTextFormatter.gd")

const CARDS_REL_PATH := "Cards/cards.csv"
const EFFECTS_REL_PATH := "Cards/card_effects.csv"
const LOCALIZATION_REL_PATH := "Localization/cards.csv"
const MAX_INT32 := 2147483647

# R02 正式基础表字段；editor_name_zh 仅作表格维护备注。
const REQUIRED_CARD_COLUMNS := [
	"id", "key", "editor_name_zh", "category", "tags", "action_cost",
	"damage", "time_cost", "priority",
]
# 后续批次接入的预留字段名位置：允许出现在表头，R02 不读取也不填生产默认值。
const RESERVED_CARD_COLUMNS := [
	"damage_multiplier", "pool_type", "weapon_category", "weapon_id", "art_id", "enabled",
]
# R01 已废弃的旧双资源表头：一律明确拒绝，提示升级字段。
const LEGACY_CARD_COLUMNS := ["card_type", "stamina_cost", "mana_cost"]

const REQUIRED_EFFECT_COLUMNS := [
	"card_id", "order", "effect_type", "operation", "value",
]
# R04 效果扩展预留字段位置，R02 仅允许出现在表头而不解释其语义。
const RESERVED_EFFECT_COLUMNS := [
	"trigger", "condition", "target", "aux_value", "duration", "count", "chance", "filter_tags",
]


class LoadResult:
	extends RefCounted
	var succeeded: bool = false
	var cards: Dictionary = {}
	var localization: RefCounted = null
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var source_root: String = ""
	var source_files: Dictionary = {}


# 从指定数据根目录加载完整卡牌数据集（root 下须含 Cards/ 与 Localization/），返回独立候选 LoadResult。
func load_dataset(root: String) -> LoadResult:
	var result := LoadResult.new()
	result.source_root = root
	if root.strip_edges().is_empty():
		result.errors.append("<空根目录> 第 1 行，字段 root：数据根目录不能为空。")
		return result

	var cards_path := root.path_join(CARDS_REL_PATH)
	var effects_path := root.path_join(EFFECTS_REL_PATH)
	var loc_path := root.path_join(LOCALIZATION_REL_PATH)
	result.source_files = {
		"cards": cards_path,
		"effects": effects_path,
		"localization": loc_path,
	}

	var cards_csv := CsvReader.read_file(cards_path)
	var effects_csv := CsvReader.read_file(effects_path)
	_merge_errors(result.errors, cards_csv.errors)
	_merge_errors(result.errors, effects_csv.errors)
	_validate_table_header(cards_csv.headers, REQUIRED_CARD_COLUMNS, RESERVED_CARD_COLUMNS, cards_path, result.errors)
	_validate_table_header(effects_csv.headers, REQUIRED_EFFECT_COLUMNS, RESERVED_EFFECT_COLUMNS, effects_path, result.errors)
	if cards_csv.succeeded and cards_csv.rows.is_empty():
		result.errors.append("%s 第 1 行，字段 id：基础表只有表头，缺少必要卡牌数据。" % cards_path)

	var localization = Localization.new()
	var loc_errors: Array[String] = localization.load_from_csv(loc_path)
	_merge_errors(result.errors, loc_errors)
	if not result.errors.is_empty():
		return result

	var card_entries := _parse_cards(cards_csv.rows, cards_path, result.errors)
	if result.errors.is_empty():
		_parse_effects(effects_csv.rows, effects_path, card_entries, result.errors)
	if result.errors.is_empty():
		_validate_references(card_entries, localization, cards_path, result.errors)
	if not result.errors.is_empty():
		return result

	# 全部校验通过后才逐张构建候选 CardData Resource；不在此处发布到任何全局对象。
	var built_cards := {}
	for card_id in card_entries.keys():
		var card := _build_card_resource(card_entries[card_id], localization)
		if card == null:
			result.errors.append("%s 第 %d 行，卡牌 id=%d，字段 id：构建 CardData 失败。" % [cards_path, int(card_entries[card_id]["line"]), int(card_id)])
			continue
		built_cards[int(card_id)] = card
	if built_cards.is_empty() or built_cards.size() != card_entries.size():
		result.errors.append("%s 第 1 行，卡牌 id=summary，字段 id：候选卡牌构建数量不完整（期望 %d，实际 %d）。" % [cards_path, card_entries.size(), built_cards.size()])
		return result

	result.cards = built_cards
	result.localization = localization
	result.succeeded = true
	return result


# 严格校验表头：必需列齐全、拒绝旧双资源列与新旧混用冲突、只允许已知或明确预留的列名。
func _validate_table_header(headers: PackedStringArray, required: Array, reserved: Array, path: String, errors: Array[String]) -> void:
	if required == REQUIRED_CARD_COLUMNS:
		var found_legacy: Array[String] = []
		for legacy_col in LEGACY_CARD_COLUMNS:
			if headers.has(legacy_col):
				found_legacy.append(legacy_col)
		if not found_legacy.is_empty():
			var has_new := headers.has("category") or headers.has("action_cost") or headers.has("tags")
			if has_new:
				errors.append("%s 第 1 行，字段 %s：新旧字段冲突（同时存在旧双资源列 %s 与 category/tags/action_cost），请仅保留新表头。" % [path, String(found_legacy[0]), ",".join(found_legacy)])
			else:
				errors.append("%s 第 1 行，字段 %s：不兼容的旧版双资源表头（%s），请升级字段为 category,tags,action_cost。" % [path, String(found_legacy[0]), ",".join(found_legacy)])
	for column in required:
		if not headers.has(column):
			errors.append("%s 第 1 行，字段 %s：缺失必需列。" % [path, column])
	for header in headers:
		var name := String(header)
		if not required.has(name) and not reserved.has(name):
			if required == REQUIRED_CARD_COLUMNS and LEGACY_CARD_COLUMNS.has(name):
				continue
			errors.append("%s 第 1 行，字段 %s：未知或不允许的列名。" % [path, name])


# 将基础表行解析为按 ID 索引的候选字典，拒绝非法 ID、key、分类与原型数值。
func _parse_cards(rows: Array, path: String, errors: Array[String]) -> Dictionary:
	var entries := {}
	var seen_keys: Dictionary = {}
	for raw_row in rows:
		var row: CsvReader.Row = raw_row
		var id_raw := String(row.fields["id"])
		var card_ref := "id原文=%s" % id_raw
		var parsed_id := _parse_int_strict(id_raw, 1, MAX_INT32)
		if not bool(parsed_id["ok"]):
			_add_card_error(errors, path, row.line, card_ref, "id", "卡牌 ID 必须为合法正整数（1..%d，禁止溢出/小数/文本）：%s" % [MAX_INT32, String(parsed_id["error"])])
			continue
		var id_value := int(parsed_id["value"])
		card_ref = "id=%d" % id_value
		if entries.has(id_value):
			_add_card_error(errors, path, row.line, card_ref, "id", "重复卡牌 ID（首次出现于第 %d 行）" % int(entries[id_value]["line"]))
			continue

		var content_key := String(row.fields["key"])
		if not _is_valid_content_key(content_key):
			_add_card_error(errors, path, row.line, card_ref, "key", "content_key 必须为小写字母开头的 snake_case 稳定标识（a-z、0-9、_）")
			continue
		if seen_keys.has(content_key):
			_add_card_error(errors, path, row.line, card_ref, "key", "重复内容 key（content_key）：%s" % content_key)
			continue

		var category_raw := String(row.fields["category"])
		var category_value := CardData.normalize_category(category_raw)
		if category_value < 0:
			_add_card_error(errors, path, row.line, card_ref, "category", "未知主分类（仅支持 ATTACK/DEFENSE/UTILITY 或 攻击/防御/功能）：%s" % category_raw)
			continue

		var tags_result := CardData.parse_tags_csv(String(row.fields["tags"]))
		if not bool(tags_result["ok"]):
			_add_card_error(errors, path, row.line, card_ref, "tags", String(tags_result["error"]))
			continue
		var parsed_tags: Array[StringName] = []
		parsed_tags.assign(tags_result["tags"])

		var action_cost := _require_int_field(row, path, "action_cost", 0, MAX_INT32, card_ref, errors)
		var damage := _require_int_field(row, path, "damage", 0, MAX_INT32, card_ref, errors)
		var time_cost := _require_int_field(row, path, "time_cost", 1, MAX_INT32, card_ref, errors)
		var priority := _require_int_field(row, path, "priority", 0, MAX_INT32, card_ref, errors)
		if action_cost < 0 or damage < 0 or time_cost < 0 or priority < 0:
			continue

		seen_keys[content_key] = true
		entries[id_value] = {
			"id": id_value,
			"key": content_key,
			"name_key": TextFormatter.name_key_for(content_key),
			"description_key": TextFormatter.description_key_for(content_key),
			"category": category_value,
			"tags": parsed_tags,
			"action_cost": action_cost,
			"damage": damage,
			"time_cost": time_cost,
			"priority": priority,
			"line": row.line,
			"effect_rows": [],
			"orders": {},
			"has_add": false,
			"has_mult": false,
		}
	return entries


# 解析效果表行并通过白名单工厂构建效果配置；校验孤立引用、order 重复及参数唯一来源。
func _parse_effects(rows: Array, path: String, entries: Dictionary, errors: Array[String]) -> void:
	for raw_row in rows:
		var row: CsvReader.Row = raw_row
		var id_raw := String(row.fields["card_id"])
		var parsed_id := _parse_int_strict(id_raw, 1, MAX_INT32)
		if not bool(parsed_id["ok"]):
			_add_card_error(errors, path, row.line, "card_id原文=%s" % id_raw, "card_id", "关联卡牌 ID 必须为合法正整数：" + String(parsed_id["error"]))
			continue
		var card_id := int(parsed_id["value"])
		var card_ref := "id=%d" % card_id
		if not entries.has(card_id):
			_add_card_error(errors, path, row.line, card_ref, "card_id", "孤立效果：基础表中不存在卡牌 ID %d" % card_id)
			continue
		var entry: Dictionary = entries[card_id]

		var order_raw := String(row.fields["order"])
		var parsed_order := _parse_int_strict(order_raw, 0, MAX_INT32)
		if not bool(parsed_order["ok"]):
			_add_card_error(errors, path, row.line, card_ref, "order", "效果顺序必须为非负整数：" + String(parsed_order["error"]))
			continue
		var order_value := int(parsed_order["value"])
		var orders: Dictionary = entry["orders"]
		if orders.has(order_value):
			_add_card_error(errors, path, row.line, card_ref, "order", "同一卡牌效果 order 重复：%d（首次出现于第 %d 行）" % [order_value, int(orders[order_value])])
			continue
		orders[order_value] = row.line

		var effect_type_raw := String(row.fields["effect_type"])
		var built = EffectFactory.create_effect(effect_type_raw, String(row.fields["operation"]), String(row.fields["value"]))
		if not built.succeeded:
			_add_card_error(errors, path, row.line, card_ref, built.error_field, built.error_reason)
			continue

		if built.operation == CardBuff.ModifierType.ADD:
			if bool(entry["has_add"]):
				_add_card_error(errors, path, row.line, card_ref, "effect_type", "同一卡牌存在多条 ADD 效果，无法唯一确定 {bonus_damage} 参数来源")
				continue
			entry["has_add"] = true
		elif built.operation == CardBuff.ModifierType.MULTIPLY:
			if bool(entry["has_mult"]):
				_add_card_error(errors, path, row.line, card_ref, "effect_type", "同一卡牌存在多条 MULTIPLY 效果，无法唯一确定 {percent}/{multiplier} 参数来源")
				continue
			entry["has_mult"] = true

		var effect_rows: Array = entry["effect_rows"]
		effect_rows.append({"order": order_value, "effect": built.effect})


# 校验跨表引用：名称/描述翻译键、简体中文非空以及每个占位符在当前卡牌上的真实数值来源。
func _validate_references(entries: Dictionary, localization, cards_path: String, errors: Array[String]) -> void:
	for card_id in entries.keys():
		var entry: Dictionary = entries[card_id]
		var id_value := int(card_id)
		var card_ref := "id=%d（key=%s）" % [id_value, String(entry["key"])]
		var line := int(entry["line"])
		var name_key := String(entry["name_key"])
		var description_key := String(entry["description_key"])

		if not localization.has_key(name_key):
			_add_card_error(errors, cards_path, line, card_ref, "name_key", "语言表 %s 缺失卡牌名称翻译键 %s" % [localization.get_source_file(), name_key])
		elif localization.get_zh_cn(name_key).strip_edges().is_empty():
			_add_card_error(errors, localization.get_source_file(), localization.get_row_line(name_key), card_ref, "zh_CN", "卡牌名称缺少必需简体中文（key=%s）" % name_key)

		if not localization.has_key(description_key):
			_add_card_error(errors, cards_path, line, card_ref, "description_key", "语言表 %s 缺失卡牌描述翻译键 %s" % [localization.get_source_file(), description_key])
		elif localization.get_zh_cn(description_key).strip_edges().is_empty():
			_add_card_error(errors, localization.get_source_file(), localization.get_row_line(description_key), card_ref, "zh_CN", "卡牌描述缺少必需简体中文（key=%s）" % description_key)

		var available := {
			"damage": true,
			"cost": true,
			"time": true,
		}
		if bool(entry["has_add"]):
			available["bonus_damage"] = true
		if bool(entry["has_mult"]):
			available["percent"] = true
			available["multiplier"] = true

		if localization.has_key(name_key):
			_validate_param_sources(localization.get_zh_cn(name_key), available, "name", name_key, card_ref, localization, errors)
		if localization.has_key(description_key):
			_validate_param_sources(localization.get_zh_cn(description_key), available, "description", description_key, card_ref, localization, errors)


# 用已验证字段和排序后的效果显式构建新 CardData；禁止对任意 CSV 字段直接调用 set()。
func _build_card_resource(entry: Dictionary, localization) -> CardData:
	var card := CardData.new()
	card.id = int(entry["id"])
	card.content_key = String(entry["key"])
	card.name_key = String(entry["name_key"])
	card.description_key = String(entry["description_key"])
	card.category = int(entry["category"]) as CardData.CardType
	var card_tags: Array[StringName] = []
	card_tags.assign(entry["tags"])
	card.tags = card_tags
	card.action_cost = int(entry["action_cost"])
	card.damage = int(entry["damage"])
	card.time_cost = int(entry["time_cost"])
	card.priority = int(entry["priority"])

	var sorted_rows: Array = (entry["effect_rows"] as Array).duplicate()
	sorted_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["order"]) < int(b["order"])
	)
	var effects: Array[CardEffect] = []
	for item in sorted_rows:
		effects.append(item["effect"] as CardEffect)
	card.effects = effects

	# 历史兼容字段由正式语言表简体中文派生：name 为中文名，description 为代入参数后的完整中文描述。
	card.name = localization.get_zh_cn(card.name_key)
	card.description = TextFormatter.format_template(localization.get_zh_cn(card.description_key), TextFormatter.build_static_params(card))
	return card


# 检查单段翻译文本中的占位符是否都在当前卡牌可用参数集合内。
func _validate_param_sources(text: String, available: Dictionary, field: String, trans_key: String, card_ref: String, localization, errors: Array[String]) -> void:
	var check := TextFormatter.extract_placeholders(text)
	if not bool(check["ok"]):
		_add_card_error(errors, localization.get_source_file(), localization.get_row_line(trans_key), card_ref, field, "占位符语法错误：" + String(check["error"]))
		return
	for name_value in check["names"]:
		var param_name := String(name_value)
		if available.has(param_name):
			continue
		var reason := ""
		if param_name in TextFormatter.SUPPORTED_PARAMS or param_name in TextFormatter.RESERVED_FUTURE_PARAMS:
			reason = "占位符 {%s} 缺少当前卡牌/效果所需数值来源" % param_name
		else:
			reason = "未知占位符 {%s}" % param_name
		_add_card_error(errors, localization.get_source_file(), localization.get_row_line(trans_key), card_ref, field, reason + "（key=%s）" % trans_key)


# 解析并校验单个整数字段范围；失败时写入结构化错误并返回 -1（所有调用范围均 >= 0）。
func _require_int_field(row: CsvReader.Row, path: String, field: String, min_value: int, max_value: int, card_ref: String, errors: Array[String]) -> int:
	var raw := String(row.fields[field])
	var parsed := _parse_int_strict(raw, min_value, max_value)
	if not bool(parsed["ok"]):
		_add_card_error(errors, path, row.line, card_ref, field, "必须为范围 %d..%d 内的合法整数（原值：%s；%s）" % [min_value, max_value, raw, String(parsed["error"])])
		return -1
	return int(parsed["value"])


# 严格十进制非负整数解析：只允许数字字符、禁符号/空白/小数/科学计数，并在 to_int 前按位数与字典序防溢出。
static func _parse_int_strict(raw: String, min_value: int, max_value: int) -> Dictionary:
	if raw.is_empty() or raw != raw.strip_edges():
		return {"ok": false, "error": "不能为空或含首尾空白"}
	for i in raw.length():
		var code := raw.unicode_at(i)
		if code < 48 or code > 57:
			return {"ok": false, "error": "只允许十进制数字字符（禁止负号、正号、小数点、指数或非数字文本）"}
	var digits := raw.lstrip("0")
	if digits.is_empty():
		digits = "0"
	if digits.length() > 10 or (digits.length() == 10 and digits > "2147483647"):
		return {"ok": false, "error": "整数溢出，超出 int32 上限 2147483647"}
	var value := digits.to_int()
	if value < min_value or value > max_value:
		return {"ok": false, "error": "数值越界（允许范围 %d..%d）" % [min_value, max_value]}
	return {"ok": true, "value": value}


# 校验稳定 content_key 语法：小写字母开头，后接小写字母、数字或下划线，最长 64 字符。
static func _is_valid_content_key(key: String) -> bool:
	if key.is_empty() or key.length() > 64:
		return false
	for i in key.length():
		var code := key.unicode_at(i)
		var is_lower := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if i == 0 and not is_lower:
			return false
		if not (is_lower or is_digit or code == 95):
			return false
	return true


# 合并子组件错误数组到结果数组。
static func _merge_errors(target: Array[String], source: Array) -> void:
	for item in source:
		target.append(String(item))


# 统一卡牌基础/效果表错误格式：文件路径、行号、卡牌 ID/key、字段、原因。
static func _add_card_error(errors: Array[String], path: String, line: int, card_ref: String, field: String, reason: String) -> void:
	errors.append("%s 第 %d 行，卡牌 %s，字段 %s：%s" % [path, line, card_ref, field, reason])
