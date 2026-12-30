## 独立保存调试预设，不接触玩家档案。
## 整体验证版本、参数和范围后才允许应用。
extends RefCounted

const PATH := "user://debug/render_tuning.cfg"
const VERSION := 3

# 同目录临时写入，失败时保留已有预设。
func save_preset(values: Dictionary) -> Error:
	var path := ProjectSettings.globalize_path(PATH)
	var error := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if error != OK:
		return error
	var config := ConfigFile.new()
	config.set_value("render", "version", VERSION)
	config.set_value("render", "values", values)
	var temp := path + ".tmp"
	error = config.save(temp)
	if error == OK:
		error = DirAccess.rename_absolute(temp, path)
	if error != OK and FileAccess.file_exists(temp):
		DirAccess.remove_absolute(temp)
	return error

# 缺失和损坏分别返回，调用者保留当前参数。
func load_preset(definitions: Dictionary) -> Dictionary:
	var config := ConfigFile.new()
	var error := config.load(PATH)
	if error != OK:
		return {"error": error}
	var values: Variant = config.get_value("render", "values", null)
	var version: Variant = config.get_value("render", "version", -1)
	if not values is Dictionary or version not in [1, 2, VERSION]:
		return {"error": ERR_INVALID_DATA}
	# 旧版只能缺少本次新增的参数，不允许损坏预设被静默修复。
	if version < VERSION:
		values = values.duplicate()
		for id: String in definitions:
			if id.begins_with("hand_") or (version == 1 and id.begins_with("post_")):
				if values.has(id):
					return {"error": ERR_INVALID_DATA}
				values[id] = definitions[id].initial
	if not validate_values(values, definitions):
		return {"error": ERR_INVALID_DATA}
	return {"error": OK, "values": values}

# 拒绝缺少参数、非有限数和非整数色阶。
static func validate_values(values: Dictionary, definitions: Dictionary) -> bool:
	if values.size() != definitions.size():
		return false
	for id: String in definitions:
		if not values.has(id) or not valid_value(values[id], definitions[id]):
			return false
	return true

# 实时调节与批量载入使用同一校验。
static func valid_value(value: Variant, definition: Dictionary) -> bool:
	if definition.initial is bool:
		return value is bool
	if definition.initial is Color:
		return value is Color and value == value.clamp() and value.a == 1.0
	return (value is float or value is int) and is_finite(value) and value >= definition.low and value <= definition.high and (definition.step != 1 or value == round(value))
