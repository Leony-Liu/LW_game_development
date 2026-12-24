## 管理存档槽和模块 JSON I/O，不持有玩法状态。
## 写入使用临时文件提交，关键操作向调用者返回成功结果。
extends Node

const SAVE_DIR = "user://saves/"
const PROFILE := &"PROFILE"
const FORMAT_VERSION := 1
var _busy := false
# 保留已读文件的原文，用于拒绝覆盖意外变化的槽位。
var _committed_text := ""

# 保存输入的存档模块
var _modules: Dictionary = {}
var _retained_module_data: Dictionary = {}

# 当前读取的存档文件
var current_slot_id: String = ""
# 存放当前存档的所有数据
var current_metadata: Dictionary = {}

# 进程信号
signal save_started
signal save_finished(success: bool)
signal load_started
signal load_finished(success: bool)

# 引擎启动时，确保本地存在 saves 文件夹
func _ready():
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		DirAccess.make_dir_absolute(SAVE_DIR)
	print("[SaveManager] 存档系统就绪。等待业务模块注册...")

# 供外部系统输入存档模块
func register_module(module: SaveModule) -> bool:
	if _busy or module == null or not module.supports_scope(PROFILE) or module.get_schema_version(PROFILE) <= 0:
		return false
	var key := module.get_module_key()
	if key.is_empty():
		return false
	if _modules.has(key):
		if _modules[key] == module:
			return true
		push_error("[SaveManager] 模块注册失败：键名 %s 已被其他模块使用。" % key)
		return false
	_modules[key] = module
	print("[SaveManager] 成功注册存档模块: ", key)
	return true

# 供主菜单 UI 使用：扫描文件夹，返回所有存档信息（目前为存档名称）
func get_save_summaries() -> Array[Dictionary]:
	var summaries: Array[Dictionary] = []
	var dir = DirAccess.open(SAVE_DIR)
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		while file_name != "":
			if not dir.current_is_dir() and file_name.ends_with(".json"):
				var slot_id = file_name.replace(".json", "")
				var file = FileAccess.open(SAVE_DIR + file_name, FileAccess.READ)
				if file:
					var json_string = file.get_as_text()
					var json = JSON.new()
					if json.parse(json_string) == OK and json.data is Dictionary and json.data.get("metadata") is Dictionary:
						# 仅提取元数据，附加 slot_id 以便 UI 知道这是哪个文件
						var summary = json.data["metadata"]
						summary["slot_id"] = slot_id
						summaries.append(summary)
					file.close()
			file_name = dir.get_next()
		dir.list_dir_end()
	return summaries

# 仅显式删除已卸载的槽位，避免固定副本在下次启动时复活已删档案。
func delete_save(slot_id: String):
	if _busy or not _is_slot_id_valid(slot_id) or current_slot_id == slot_id:
		return
	var path := SAVE_DIR + slot_id + ".json"
	for target in [path + ".bak", path]:
		if FileAccess.file_exists(target) and DirAccess.remove_absolute(target) != OK:
			push_error("[SaveManager] 删除失败：" + target)
			return

# 创建新的存档文件
func create_new_save(slot_id: String, save_name: String, save_immediately: bool = true) -> bool:
	if _busy or not current_slot_id.is_empty() or not _is_slot_id_valid(slot_id):
		return false
	var path := SAVE_DIR + slot_id + ".json"
	if FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak"):
		push_error("[SaveManager] 创建失败：槽位无效或已存在，拒绝覆盖。")
		return false
	current_slot_id = slot_id
	current_metadata = {
		"save_name": save_name,
		"creation_time": Time.get_datetime_string_from_system()
	}
	# 让所有模块清空数据，以纯净状态开始
	_clear_all_modules()
	_retained_module_data.clear()
	print("[SaveManager] 创建并锁定了新存档槽位: ", slot_id)
	# 创建后立即保存一次，生成物理文件
	if save_immediately and not save_game():
		unload_current_save()
		return false
	return true

# 持有锁直至通知结束，避免回调再次读写或卸载。
func load_slot(slot_id: String) -> bool:
	if _busy:
		return false
	_busy = true
	load_started.emit()
	var ok := _load_slot(slot_id)
	_busy = false
	return ok

# 解析统一信封，在应用任何模块之前先迁移并验证所有注册模块。
# allow_migration 仅供读档开启，写后回读只接受当前 schema_version。
func _parse_envelope(text: String, allow_migration: bool = false) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	var root: Dictionary = json.data
	if root.get("format_version") != FORMAT_VERSION or root.get("scope") != String(PROFILE):
		return {}
	if not root.get("metadata") is Dictionary or not root.get("modules_data") is Dictionary:
		return {}
	var modules_data: Dictionary = root.modules_data.duplicate(true)
	for key in _modules:
		var module: SaveModule = _modules[key]
		var raw: Variant = modules_data.get(key)
		if not raw is Dictionary:
			return {}
		var migrated: Dictionary
		if allow_migration:
			migrated = module.migrate_save_data(PROFILE, raw)
		elif raw.get("schema_version") == module.get_schema_version(PROFILE):
			migrated = raw
		else:
			return {}
		if migrated.is_empty() or migrated.get("schema_version") != module.get_schema_version(PROFILE):
			return {}
		if not module.validate_save_data(migrated):
			return {}
		modules_data[key] = migrated
	root["modules_data"] = modules_data
	return root

# 只有主文件缺失时才允许从固定副本恢复，坏档不自动回退。
func _load_slot(slot_id: String) -> bool:
	if not _is_slot_id_valid(slot_id) or _modules.is_empty():
		return _load_failed("槽位无效或模块尚未就绪。")
	var path := SAVE_DIR + slot_id + ".json"
	var recovering := not FileAccess.file_exists(path)
	var text := FileAccess.get_file_as_string(path + ".bak" if recovering else path)
	var root := _parse_envelope(text, true)
	if root.is_empty():
		return _load_failed("存档格式、版本、内容引用或实例身份无效；保留原文件。")
	var previous := {}
	for key in _modules:
		previous[key] = _modules[key].get_save_data()
	for key in _modules:
		if not _modules[key].try_load_save_data(root.modules_data[key]):
			for rollback_key in previous:
				if previous[rollback_key].is_empty():
					_modules[rollback_key].clear_data()
				elif not _modules[rollback_key].try_load_save_data(previous[rollback_key]):
					push_error("[SaveManager] 模块 %s 回滚失败。" % rollback_key)
			return _load_failed("模块 %s 恢复失败。" % key)
	current_slot_id = slot_id
	current_metadata = root.metadata.duplicate(true)
	_retained_module_data = root.modules_data.duplicate(true)
	_committed_text = "" if recovering else text
	if recovering:
		push_warning("[SaveManager] 主档缺失，已从上一次有效副本恢复。")
	load_finished.emit(true)
	return true

# 文件事务期间拒绝回调重入。
func save_game() -> bool:
	if _busy:
		return false
	_busy = true
	save_started.emit()
	var ok := _save_game()
	_busy = false
	return ok

# 每个模块都通过只读预检后才收集同一时刻的快照。
func _save_game() -> bool:
	if not _is_slot_id_valid(current_slot_id) or _modules.is_empty():
		return _save_failed("未锁定有效存档或缺少模块。")
	for key in _modules:
		if not _modules[key].can_save():
			return _save_failed("模块 %s 拒绝提交。" % key)
	var modules_data := _retained_module_data.duplicate(true)
	for key in _modules:
		modules_data[key] = _modules[key].get_save_data()
	var metadata := current_metadata.duplicate(true)
	metadata["last_played"] = Time.get_datetime_string_from_system()
	var text := JSON.stringify({
		"format_version": FORMAT_VERSION, "scope": PROFILE,
		"metadata": metadata, "modules_data": modules_data,
	}, "", true, true)
	var path := SAVE_DIR + current_slot_id + ".json"
	if not _write_verified(path, text):
		return _save_failed("提交或校验失败，未发布候选数据。")
	current_metadata = metadata
	_retained_module_data = modules_data
	_committed_text = text
	save_finished.emit(true)
	return true

# 回读临时文件校验，固定副本只保留已提交过的上一版。
func _write_verified(path: String, text: String) -> bool:
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	if ok:
		var written := FileAccess.get_file_as_string(temp)
		ok = written == text and not _parse_envelope(written).is_empty()
	if ok and FileAccess.file_exists(path):
		var backup := path + ".bak"
		ok = not _committed_text.is_empty() and FileAccess.get_file_as_string(path) == _committed_text
		if ok:
			ok = DirAccess.copy_absolute(path, backup) == OK and FileAccess.get_file_as_string(backup) == _committed_text
	elif ok:
		ok = _committed_text.is_empty()
	if ok and DirAccess.rename_absolute(temp, path) == OK:
		return true
	DirAccess.remove_absolute(temp)
	return false

# 限制为当前 saves 目录内的单一文件名。
func _is_slot_id_valid(slot_id: String) -> bool:
	return not slot_id.is_empty() and slot_id.is_valid_filename() and slot_id not in [".", ".."]


# 所有保存失败都向调用方与监听者返回相同结果。
func _save_failed(reason: String) -> bool:
	push_error("[SaveManager] 保存失败：%s" % reason)
	save_finished.emit(false)
	return false


# 读取失败不改变当前槽位，也不改写原文件。
func _load_failed(reason: String) -> bool:
	push_error("[SaveManager] 读取失败：%s" % reason)
	load_finished.emit(false)
	return false

# 玩家退出当前游戏，返回主菜单时调用
func unload_current_save():
	if _busy:
		return
	_committed_text = ""
	print("[SaveManager] 正在卸载当前存档，重置状态...")
	current_slot_id = ""
	current_metadata.clear()
	_retained_module_data.clear()
	_clear_all_modules()
	print("[SaveManager] 已退回无存档锁定状态。")

# 内部辅助函数：命令所有注册的模块清理自身内存
func _clear_all_modules():
	for key in _modules:
		_modules[key].clear_data()
