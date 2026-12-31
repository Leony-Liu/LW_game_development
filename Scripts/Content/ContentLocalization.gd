## 领域语言表读取、校验与 Godot 原生 Translation 资源注册管理。
## 先构建独立候选表，验证全部通过后才注册；只注销本实例拥有的 Translation，不影响其他模块。
extends RefCounted


const CsvReader = preload("res://Scripts/Content/CsvTableReader.gd")
const TextFormatter = preload("res://Scripts/CardData/CardTextFormatter.gd")

const BASE_LOCALE := "zh_CN"
const KEY_COLUMN := "key"
const REQUIRED_COLUMNS := ["key", "zh_CN", "en"]

var _entries: Dictionary = {}
var _row_lines: Dictionary = {}
var _locales: PackedStringArray = PackedStringArray(["zh_CN", "en"])
var _source_file: String = ""
var _registered: Array[Translation] = []
var _is_registered: bool = false


# 读取并严格校验语言表 CSV 到本实例候选区；只改内存候选数据，不触碰 TranslationServer。
# 返回错误字符串数组（为空表示校验成功）。
func load_from_csv(path: String) -> Array[String]:
	var errors: Array[String] = []
	_entries = {}
	_row_lines = {}
	_locales = PackedStringArray(["zh_CN", "en"])
	_source_file = path

	var csv := CsvReader.read_file(path)
	for message in csv.errors:
		errors.append(message)
	if csv.headers.is_empty():
		return errors

	for required in REQUIRED_COLUMNS:
		if not csv.headers.has(required):
			errors.append("%s 第 1 行，字段 %s：缺失必需语言列。" % [path, required])
	var col_map: Dictionary = {"zh_CN": "zh_CN", "en": "en"}
	var seen_locales: Dictionary = {"zh_CN": true, "en": true}
	var locales: Array[String] = ["zh_CN", "en"]
	for header in csv.headers:
		var col := String(header)
		if col == KEY_COLUMN or col == "zh_CN" or col == "en":
			continue
		var normalized := normalize_locale(col)
		if normalized.is_empty():
			errors.append("%s 第 1 行，字段 %s：非法语言列标识（应为如 en、ja、zh_TW 的语言代码）。" % [path, col])
			continue
		if seen_locales.has(normalized):
			errors.append("%s 第 1 行，字段 %s：语言列归一后与已有列重复（%s）。" % [path, col, normalized])
			continue
		seen_locales[normalized] = true
		col_map[col] = normalized
		locales.append(normalized)
	if not errors.is_empty():
		return errors
	if csv.rows.is_empty():
		errors.append("%s 第 1 行，字段 key：语言表只有表头，缺少必要翻译行。" % path)
		return errors
	_locales = PackedStringArray(locales)

	for row in csv.rows:
		var key := String(row.fields[KEY_COLUMN])
		if key.is_empty() or key != key.strip_edges() or _contains_whitespace(key):
			_add_loc_error(errors, path, row.line, key, "key", "翻译键不能为空、含空白字符或首尾空格")
			continue
		if _entries.has(key):
			_add_loc_error(errors, path, row.line, key, "key", "重复翻译键（首次出现于第 %d 行）" % int(_row_lines[key]))
			continue
		var zh_text := String(row.fields["zh_CN"])
		if zh_text.strip_edges().is_empty():
			_add_loc_error(errors, path, row.line, key, "zh_CN", "简体中文文本不能为空或全为空白")
			continue

		var zh_check := TextFormatter.extract_placeholders(zh_text)
		if not bool(zh_check["ok"]):
			_add_loc_error(errors, path, row.line, key, "zh_CN", "占位符语法错误：" + String(zh_check["error"]))
			continue
		var zh_names: Array = (zh_check["names"] as Array).duplicate()
		zh_names.sort()
		var row_has_error := false
		for header in col_map.keys():
			var col_header := String(header)
			if col_header == "zh_CN":
				continue
			var text := String(row.fields[col_header])
			if text.strip_edges().is_empty():
				continue
			var check := TextFormatter.extract_placeholders(text)
			var loc := String(col_map[header])
			if not bool(check["ok"]):
				_add_loc_error(errors, path, row.line, key, col_header, "占位符语法错误：" + String(check["error"]))
				row_has_error = true
				continue
			var names: Array = (check["names"] as Array).duplicate()
			names.sort()
			if names != zh_names:
				_add_loc_error(
					errors, path, row.line, key, col_header,
					"多语言占位符参数集合与 zh_CN 不一致：%s 使用 %s，zh_CN 使用 %s" % [loc, str(names), str(zh_names)]
				)
				row_has_error = true
		if row_has_error:
			continue

		var entry := {}
		for header in col_map.keys():
			entry[col_map[header]] = String(row.fields[header])
		_entries[key] = entry
		_row_lines[key] = row.line
	return errors


# 判断语言表是否包含指定翻译键。
func has_key(key: String) -> bool:
	return _entries.has(key)


# 判断指定语言列在该键上是否有非空文本。
func has_text(key: String, locale: String = BASE_LOCALE) -> bool:
	return _entries.has(key) and not String(_entries[key].get(locale, "")).strip_edges().is_empty()


# 读取指定语言列原始文本（未填写返回空字符串，由原生回退处理）。
func get_text(key: String, locale: String = BASE_LOCALE) -> String:
	if not _entries.has(key):
		return ""
	return String(_entries[key].get(locale, ""))


# 读取简体中文原文（供 CardData.name/description 兼容字段派生）。
func get_zh_cn(key: String) -> String:
	return get_text(key, BASE_LOCALE)


# 返回本语言表包含的语言列 locale 列表副本。
func get_locales() -> PackedStringArray:
	return _locales.duplicate()


# 返回指定翻译键在语言表中的起始行号（供跨表错误定位）。
func get_row_line(key: String) -> int:
	return int(_row_lines.get(key, 0))


# 返回本语言表来源文件路径。
func get_source_file() -> String:
	return _source_file


# 使用 Godot 原生翻译解析当前 locale 下的文本；未知键返回空字符串而不回显原始键。
func translate(key: String) -> String:
	var translated := String(TranslationServer.translate(StringName(key)))
	if translated == key or translated.is_empty():
		return get_zh_cn(key)
	return translated


# 将已校验候选表构建为 Translation 并注册到 TranslationServer；重复调用幂等，失败完整回滚本轮资源。
func register_translations() -> Dictionary:
	if _is_registered and not _registered.is_empty():
		var loaded := TranslationServer.get_translations()
		var still_registered := true
		for item in _registered:
			if not loaded.has(item):
				still_registered = false
				break
		if still_registered:
			return {"ok": true, "error": ""}

	var built: Array[Translation] = []
	var domain_name := _source_file.get_file().get_basename()
	if domain_name.is_empty():
		domain_name = "domain"
	for locale in _locales:
		var loc := String(locale)
		var translation := Translation.new()
		translation.locale = loc
		translation.resource_name = domain_name + "_localization_" + loc
		for key in _entries.keys():
			var text := get_text(String(key), loc)
			if not text.strip_edges().is_empty():
				translation.add_message(String(key), text)
		built.append(translation)

	for translation in built:
		TranslationServer.add_translation(translation)
	var after_register := TranslationServer.get_translations()
	var all_added := true
	for translation in built:
		if not after_register.has(translation):
			all_added = false
			break
	if not all_added:
		for translation in built:
			if TranslationServer.get_translations().has(translation):
				TranslationServer.remove_translation(translation)
		return {"ok": false, "error": "TranslationServer 注册结果校验失败，已回滚本轮全部翻译资源"}

	_registered = built
	_is_registered = true
	return {"ok": true, "error": ""}


# 仅移除本实例创建并注册的 Translation 对象，不触碰其他模块或负责人的翻译资源。
func unregister_translations() -> void:
	var current := TranslationServer.get_translations()
	for translation in _registered:
		if translation != null and current.has(translation):
			TranslationServer.remove_translation(translation)
	_registered.clear()
	_is_registered = false


# 将语言列标识归一化为标准 locale（如 en -> en，zh-tw -> zh_TW，zh_Hans_cn -> zh_Hans_CN）；非法返回空。
static func normalize_locale(raw: String) -> String:
	var text := raw.strip_edges().replace("-", "_")
	if text.is_empty() or text.length() > 24:
		return ""
	var parts := text.split("_", false)
	if parts.is_empty() or parts.size() > 3:
		return ""
	var lang := String(parts[0]).to_lower()
	if lang.length() < 2 or lang.length() > 3 or not lang.is_valid_identifier() or not lang.is_valid_ascii_identifier():
		return ""
	for i in lang.length():
		var code := lang.unicode_at(i)
		if code < 97 or code > 122:
			return ""
	var normalized_parts := PackedStringArray([lang])
	for index in range(1, parts.size()):
		var part := String(parts[index])
		if part.length() == 2:
			var upper := part.to_upper()
			for i in upper.length():
				var code := upper.unicode_at(i)
				if code < 65 or code > 90:
					return ""
			normalized_parts.append(upper)
		elif part.length() == 4 and part.is_valid_identifier():
			var title := part.capitalize()
			for i in title.length():
				var code := title.unicode_at(i)
				var ok_char := (code >= 65 and code <= 90 and i == 0) or (code >= 97 and code <= 122 and i > 0)
				if not ok_char:
					return ""
			normalized_parts.append(title)
		else:
			return ""
	return "_".join(normalized_parts)


# 检查字符串内部是否含空白字符。
static func _contains_whitespace(text: String) -> bool:
	for i in text.length():
		if text.unicode_at(i) in [9, 10, 13, 32]:
			return true
	return false


# 统一语言表错误格式：文件路径、行号、翻译键、字段、原因。
static func _add_loc_error(errors: Array[String], path: String, line: int, key: String, field: String, reason: String) -> void:
	errors.append("%s 第 %d 行，翻译键 %s，字段 %s：%s" % [path, line, key if not key.is_empty() else "<空>", field, reason])
