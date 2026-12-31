## 独立保存调试预设，不接触玩家档案。
## 整体验证版本、参数和范围后才允许应用。
extends RefCounted

const PATH := "user://debug/render_tuning.cfg"
const VERSION := 3
const BASE_PATH := "user://debug/base_render_tuning.cfg"
const BASE_VERSION := 1
const PROFILE_EXPEDITION := 0
const PROFILE_BASE := 1

# 实例级路径字段便于隔离测试替换，默认仍指向正式调试预设。
var expedition_path: String = PATH
var base_path: String = BASE_PATH

# 返回对应场景类型的预设路径。
func get_preset_path(profile: int = PROFILE_EXPEDITION) -> String:
	return base_path if profile == PROFILE_BASE else expedition_path

# 返回对应场景类型的预设版本号。
func get_preset_version(profile: int = PROFILE_EXPEDITION) -> int:
	return BASE_VERSION if profile == PROFILE_BASE else VERSION

# 同目录临时写入远征预设，保持 v3 既有文件结构。
func save_preset(values: Dictionary) -> Error:
	return _save_values(expedition_path, VERSION, "", values)

# 保存基地独立预设（Version 1，profile="base"）。
func save_base_preset(values: Dictionary) -> Error:
	return _save_values(base_path, BASE_VERSION, "base", values)

# 读取远征预设并兼容 v1/v2；缺失和损坏分别返回。
func load_preset(definitions: Dictionary) -> Dictionary:
	var config := ConfigFile.new()
	var error := config.load(expedition_path)
	if error != OK:
		return {"error": error}
	if not config.has_section_key("render", "values") or not config.has_section_key("render", "version"):
		return {"error": ERR_INVALID_DATA}
	var values: Variant = config.get_value("render", "values", {})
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

# 读取基地 v1 预设：严格校验版本、profile、完整字段与范围，不套用远征迁移。
func load_base_preset(definitions: Dictionary) -> Dictionary:
	var config := ConfigFile.new()
	var error := config.load(base_path)
	if error != OK:
		return {"error": error}
	if not config.has_section_key("render", "values") or not config.has_section_key("render", "version"):
		return {"error": ERR_INVALID_DATA}
	var values: Variant = config.get_value("render", "values", {})
	var version: Variant = config.get_value("render", "version", -1)
	var profile: Variant = config.get_value("render", "profile", "")
	if not (version is int) or version != BASE_VERSION or profile != "base":
		return {"error": ERR_INVALID_DATA}
	if not values is Dictionary or not validate_values(values, definitions):
		return {"error": ERR_INVALID_DATA}
	return {"error": OK, "values": values}

func _save_values(file_path: String, version: int, profile_name: String, values: Dictionary) -> Error:
	if not file_path.begins_with("user://"):
		return ERR_INVALID_PARAMETER
	var path := ProjectSettings.globalize_path(file_path)
	var error := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if error != OK:
		return error
	var config := ConfigFile.new()
	config.set_value("render", "version", version)
	if not profile_name.is_empty():
		config.set_value("render", "profile", profile_name)
	config.set_value("render", "values", values)
	var temp := path + ".tmp"
	error = config.save(temp)
	if error == OK:
		error = DirAccess.rename_absolute(temp, path)
	if error != OK and FileAccess.file_exists(temp):
		DirAccess.remove_absolute(temp)
	return error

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
