## 通用 CSV 原始表格读取器，仅负责文件读取、RFC-4180 语法解析、表头与行号记录。
## 不包含任何卡牌、武器或战斗业务判断；语法或表头错误会明确拒绝整张表。
extends RefCounted


class Row:
	extends RefCounted
	var line: int = 1
	var end_line: int = 1
	var values: PackedStringArray = []
	var fields: Dictionary = {}


class Result:
	extends RefCounted
	var succeeded: bool = false
	var headers: PackedStringArray = []
	var rows: Array[Row] = []
	var errors: Array[String] = []


class _Parser:
	extends RefCounted

	var source_path: String = ""
	var line: int = 1
	var record_line: int = 1
	var in_header: bool = true
	var in_quotes: bool = false
	var after_quote: bool = false
	var record_touched: bool = false
	var field: String = ""
	var current_values: Array[String] = []
	var headers: Array[String] = []
	var seen_headers: Dictionary = {}
	var rows: Array[Row] = []
	var errors: Array[String] = []
	var header_invalid: bool = false

	# 解析已规范化换行符的完整文本，严格区分引号状态并保留记录起始行号。
	func run(text: String, path: String) -> Result:
		source_path = path
		if text.is_empty():
			errors.append("%s 第 1 行，字段 file：文件为空，缺少表头。" % source_path)
			return _finish()
		var i := 0
		var n := text.length()
		record_line = 1
		while i < n:
			var ch := text[i]
			if in_quotes:
				if ch == "\"":
					if i + 1 < n and text[i + 1] == "\"":
						field += "\""
						i += 2
						continue
					in_quotes = false
					after_quote = true
					i += 1
					continue
				field += ch
				if ch == "\n":
					line += 1
				i += 1
				continue

			if after_quote:
				if ch == ",":
					current_values.append(field)
					field = ""
					after_quote = false
					record_touched = true
					i += 1
					continue
				if ch == "\n":
					_append_record()
					field = ""
					after_quote = false
					record_touched = false
					current_values.clear()
					i += 1
					line += 1
					if header_invalid:
						return _finish()
					record_line = line
					continue
				errors.append("%s 第 %d 行，字段 csv_syntax：闭合引号后存在非法字符 \"%s\"。" % [source_path, line, ch])
				return _finish()

			if ch == "\"":
				if field.is_empty():
					in_quotes = true
					record_touched = true
					i += 1
					continue
				errors.append("%s 第 %d 行，字段 csv_syntax：未加引号的字段中出现非法双引号。" % [source_path, line])
				return _finish()
			if ch == ",":
				current_values.append(field)
				field = ""
				record_touched = true
				i += 1
				continue
			if ch == "\n":
				_append_record()
				field = ""
				record_touched = false
				current_values.clear()
				i += 1
				line += 1
				if header_invalid:
					return _finish()
				record_line = line
				continue

			field += ch
			record_touched = true
			i += 1

		if in_quotes:
			errors.append("%s 第 %d 行，字段 csv_syntax：引号字段未闭合（记录跨至第 %d 行）。" % [source_path, record_line, line])
			return _finish()
		if record_touched or not current_values.is_empty() or not field.is_empty():
			_append_record()
		return _finish()

	# 表头拒绝空列名和重复列名；数据行拒绝列数不符并跳过完全空白物理行。
	func _append_record() -> void:
		current_values.append(field)
		if in_header:
			in_header = false
			for value in current_values:
				var cell := String(value)
				if cell.strip_edges().is_empty():
					errors.append("%s 第 %d 行，字段 header：表头包含空列名。" % [source_path, record_line])
				elif seen_headers.has(cell):
					errors.append("%s 第 %d 行，字段 %s：表头列名重复。" % [source_path, record_line, cell])
				else:
					seen_headers[cell] = true
					headers.append(cell)
			if not errors.is_empty():
				header_invalid = true
			return
		if not record_touched and current_values.size() == 1 and current_values[0].is_empty():
			return
		if current_values.size() != headers.size():
			errors.append("%s 第 %d 行，字段 columns：列数应为 %d，实际为 %d。" % [source_path, record_line, headers.size(), current_values.size()])
			return
		var row := Row.new()
		row.line = record_line
		row.end_line = line
		row.values = PackedStringArray(current_values)
		for index in headers.size():
			row.fields[headers[index]] = current_values[index]
		rows.append(row)

	# 汇总当前解析状态为独立结果对象。
	func _finish() -> Result:
		var result := Result.new()
		result.headers = PackedStringArray(headers)
		result.rows = rows.duplicate()
		result.errors = errors.duplicate()
		result.succeeded = result.errors.is_empty()
		return result


# 从磁盘或 res:// 路径读取 UTF-8 CSV（支持 BOM、CRLF、LF），返回原始表格。
static func read_file(path: String) -> Result:
	if path.strip_edges().is_empty():
		var empty_path := Result.new()
		empty_path.errors.append("<空路径> 第 1 行，字段 file：文件路径为空。")
		return empty_path
	if not FileAccess.file_exists(path):
		var missing := Result.new()
		missing.errors.append("%s 第 1 行，字段 file：文件不存在。" % path)
		return missing
	var stream := FileAccess.open(path, FileAccess.READ)
	if stream == null:
		var failed := Result.new()
		failed.errors.append("%s 第 1 行，字段 file：无法打开文件（%s）。" % [path, error_string(FileAccess.get_open_error())])
		return failed
	var bytes := stream.get_buffer(stream.get_length())
	stream.close()
	return parse_bytes(bytes, path)


# 解析原始字节：去除 UTF-8 BOM、校验无 NUL 二进制内容、统一 CRLF/LF 后进入语法状态机。
static func parse_bytes(bytes: PackedByteArray, source_path: String) -> Result:
	var body := bytes
	if body.size() >= 3 and body[0] == 239 and body[1] == 187 and body[2] == 191:
		body = body.slice(3)
	for b in body:
		if b == 0:
			var nul_result := Result.new()
			nul_result.errors.append("%s 第 1 行，字段 file：包含非法 NUL 字符，非有效文本 CSV。" % source_path)
			return nul_result
	return parse_text(body.get_string_from_utf8(), source_path)


# 解析文本 CSV；同样支持开头带 U+FEFF 的字符串输入。
static func parse_text(raw_text: String, source_path: String = "<memory>") -> Result:
	var text := raw_text
	if not text.is_empty() and text.unicode_at(0) == 0xFEFF:
		text = text.substr(1)
	text = text.replace("\r\n", "\n").replace("\r", "\n")
	var result := _Parser.new().run(text, source_path)
	if result.headers.is_empty() and result.errors.is_empty():
		result.errors.append("%s 第 1 行，字段 header：缺少有效表头。" % source_path)
		result.succeeded = false
	return result
