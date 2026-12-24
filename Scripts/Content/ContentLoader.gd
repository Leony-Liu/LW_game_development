## 按包读取材料、战利品和分解关系，先验证再构建定义。
## 每次加载使用独立候选数据，失败时不发布部分结果。
class_name ContentLoader
extends RefCounted

const ID = preload("res://Scripts/Content/ContentID.gd")
const MaterialDef = preload("res://Scripts/Content/MaterialDefinition.gd")
const LootDef = preload("res://Scripts/Content/LootDefinition.gd")

class LoadResult:
	extends RefCounted
	var succeeded: bool = false
	var materials: Dictionary[StringName, MaterialDef] = {}
	var loot: Dictionary[StringName, LootDef] = {}
	var errors: PackedStringArray = []
	var warnings: PackedStringArray = []

class Row:
	extends RefCounted
	var file: String
	var line: int
	var fields: Dictionary[String, String] = {}

# 仅由受信入口选择根目录；不扫描第三方目录。
func load_pack(root: String, pack: String) -> LoadResult:
	var result := LoadResult.new()
	if not ID.is_valid_segment(pack):
		result.errors.append("Invalid namespace: " + pack)
		return result
	var materials := _read_csv(root, "materials.csv", ["id", "name_zh", "icon", "sort_order"], result)
	var loot := _read_csv(root, "loot.csv", ["id", "name_zh", "weight_grams", "icon"], result)
	var yields := _read_csv(root, "loot_yields.csv", ["loot_id", "material_id", "quantity"], result)
	var material_rows := _parse_materials(materials, pack, root, result)
	var loot_rows := _parse_loot(loot, pack, root, result)
	_parse_yields(yields, pack, loot_rows, material_rows, result)
	_validate_references(loot_rows, result)
	if result.errors.is_empty():
		_build_definitions(material_rows, loot_rows, result)
		result.succeeded = result.materials.size() == material_rows.size() and result.loot.size() == loot_rows.size()
		if not result.succeeded:
			result.materials.clear()
			result.loot.clear()
			result.errors.append("Incomplete content definitions")
	return result

# 按列名读入，允许重排表头和空行，保留记录起始行号。
func _read_csv(root: String, file: String, expected: PackedStringArray, result: LoadResult) -> Array[Row]:
	var rows: Array[Row] = []
	var stream := FileAccess.open(root.path_join(file), FileAccess.READ)
	if stream == null:
		result.errors.append("%s | open failed: %s" % [file, error_string(FileAccess.get_open_error())])
		return rows
	if stream.get_length() >= 3 and stream.get_buffer(3) != PackedByteArray([239, 187, 191]):
		stream.seek(0)
	var header := stream.get_csv_line()
	var previous_errors := result.errors.size()
	for key in expected:
		if header.count(key) != 1:
			result.errors.append("%s:1 | %s | missing or duplicate column" % [file, key])
	for key in header:
		if not expected.has(key):
			result.errors.append("%s:1 | %s | unknown column" % [file, key])
	if result.errors.size() != previous_errors:
		stream.close()
		return rows
	var line := 2
	while stream.get_position() < stream.get_length():
		var row := Row.new()
		row.file = file
		row.line = line
		var values := stream.get_csv_line()
		line += 1
		for value in values:
			line += value.count("\n")
		if values.size() == 1 and values[0].is_empty():
			continue
		if values.size() != header.size():
			_add_error(result, row, "columns", "expected %d, got %d" % [header.size(), values.size()])
			continue
		for column in header.size():
			row.fields[header[column]] = values[column]
		rows.append(row)
	stream.close()
	if rows.is_empty():
		result.errors.append(file + " | no records")
	return rows

# 检查本包局部标识和名称，重复记录不能覆盖前项。
func _definition_id(row: Row, pack: String, kind: String, index: Dictionary, result: LoadResult) -> StringName:
	var id := ID.build_id(pack, kind, row.fields["id"])
	if row.fields["name_zh"].strip_edges().is_empty():
		_add_error(result, row, "name_zh", "empty name")
	if id == &"" or index.has(id):
		_add_error(result, row, "id", "invalid or duplicate ID")
		return &""
	return id

# 建立材料候选索引，排序值允许为零。
func _parse_materials(rows: Array[Row], pack: String, root: String, result: LoadResult) -> Dictionary:
	var index := {}
	for row in rows:
		var id := _definition_id(row, pack, "material", index, result)
		if id != &"":
			index[id] = {
				"name": row.fields["name_zh"], "icon": _resolve_icon(root, row, result),
				"order": _parse_integer(row, "sort_order", 0, result),
			}
	return index

# 先收集战利品，产出关系在所有标识可用后解析。
func _parse_loot(rows: Array[Row], pack: String, root: String, result: LoadResult) -> Dictionary:
	var index := {}
	for row in rows:
		var id := _definition_id(row, pack, "loot", index, result)
		if id != &"":
			var yields: Dictionary[StringName, int] = {}
			index[id] = {
				"row": row, "name": row.fields["name_zh"], "icon": _resolve_icon(root, row, result),
				"weight": _parse_integer(row, "weight_grams", 1, result), "yields": yields,
			}
	return index

# 使用解析后的完整 ID 去重，短引用和完整引用不能重复计入。
func _parse_yields(rows: Array[Row], pack: String, loot: Dictionary, materials: Dictionary, result: LoadResult) -> void:
	for row in rows:
		var item := ID.resolve_reference(row.fields["loot_id"], pack, "loot")
		var material := ID.resolve_reference(row.fields["material_id"], pack, "material")
		var quantity := _parse_integer(row, "quantity", 1, result)
		if not loot.has(item):
			_add_error(result, row, "loot_id", "unknown loot")
		if not materials.has(material):
			_add_error(result, row, "material_id", "unknown material")
		if not loot.has(item) or not materials.has(material):
			continue
		var yields: Dictionary[StringName, int] = loot[item]["yields"]
		if yields.has(material):
			_add_error(result, row, "material_id", "duplicate yield for " + String(item))
			continue
		yields[material] = quantity

# 每个正式战利品都必须能在拾取前展示产出。
func _validate_references(loot: Dictionary, result: LoadResult) -> void:
	for id in loot:
		if loot[id]["yields"].is_empty():
			_add_error(result, loot[id]["row"], "id", "missing yield")

# 仅接受非负十进制整数，转换前检查溢出。
func _parse_integer(row: Row, field: String, minimum: int, result: LoadResult) -> int:
	var raw := row.fields[field]
	if raw.is_valid_int() and not raw.begins_with("+") and not raw.begins_with("-"):
		var digits := raw.lstrip("0")
		if digits.length() < 19 or (digits.length() == 19 and digits <= "9223372036854775807"):
			var number := digits.to_int()
			if number >= minimum:
				return number
	_add_error(result, row, field, "expected integer >= %d" % minimum)
	return -1

# 图标可留空，非空时只允许包内的已导入图片。
func _resolve_icon(root: String, row: Row, result: LoadResult) -> Texture2D:
	var path := row.fields["icon"]
	if path.is_empty():
		return null
	if (
		path.is_absolute_path() or path.contains(":") or path.contains("\\")
		or path.split("/").has("..")
		or path.get_extension().to_lower() not in ["png", "webp", "jpg", "jpeg", "svg"]
	):
		_add_error(result, row, "icon", "invalid relative image path")
		return null
	var full_path := root.path_join(path)
	if ResourceLoader.exists(full_path, "Texture2D"):
		var icon := ResourceLoader.load(full_path, "Texture2D") as Texture2D
		if icon != null:
			return icon
	result.warnings.append("%s:%d | icon | unavailable: %s" % [row.file, row.line, path])
	return null

# 校验完成后再生成共享的内存资源。
func _build_definitions(materials: Dictionary, loot: Dictionary, result: LoadResult) -> void:
	for id in materials:
		var entry: Dictionary = materials[id]
		result.materials[id] = MaterialDef.create(id, entry.name, entry.icon, entry.order)
	for id in loot:
		var entry: Dictionary = loot[id]
		result.loot[id] = LootDef.create(id, entry.name, entry.icon, entry.weight, entry.yields)

# 记录源文件、行、字段、原因和原值，不写额外日志文件。
func _add_error(result: LoadResult, row: Row, field: String, reason: String) -> void:
	result.errors.append("%s:%d | %s | %s [%s]" % [row.file, row.line, field, reason, row.fields.get(field, "")])
