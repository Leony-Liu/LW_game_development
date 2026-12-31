## 战斗 UI 调试参数定义、默认值、当前确认值、校验与独立预设读写。
## 轻量 RefCounted，由 RuntimeTuner 持有；不持有游戏节点或管理器引用。
extends RefCounted

const CombatUILayoutType = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatUILayout.gd")

const PRESET_PATH := "user://debug/combat_ui_tuning.cfg"
const PRESET_VERSION := 1

const GROUPS := [
	{"key": "action_points", "title": "行动力布局"},
	{"key": "player", "title": "玩家信息"},
	{"key": "enemy", "title": "敌人信息"},
	{"key": "hand", "title": "手牌布局"},
	{"key": "actions", "title": "战斗操作"},
	{"key": "quickbar", "title": "快捷道具"},
	{"key": "tooltip", "title": "提示信息"},
]

var preset_path: String = PRESET_PATH

var _definitions: Dictionary = {}
var _defaults: Dictionary = {}
var _values: Dictionary = {}
var _initialized: bool = false


# 使用场景原始布局快照初始化定义与当前值；重复调用不覆盖已有默认值。
func initialize(default_layout: CombatUILayoutType) -> bool:
	if _initialized:
		return true
	if default_layout == null or not default_layout.is_valid():
		return false
	_defaults = default_layout.to_values()
	_define_parameters()
	if not validate_values(_defaults):
		_definitions.clear()
		return false
	_values = _defaults.duplicate()
	_initialized = true
	return true


func is_initialized() -> bool:
	return _initialized


# 注册 51 个布局参数（单一行动力 + 恢复条取代旧体力/法力布局项），顺序固定用于页面与预设输出。
func _define_parameters() -> void:
	_definitions.clear()
	_add("player_group_x", "玩家信息水平位置", "player", "玩家信息整体", -1000.0, 1000.0, 1.0)
	_add("player_group_y", "玩家信息垂直位置", "player", "玩家信息整体", -600.0, 600.0, 1.0)
	_add("player_group_scale", "玩家信息整体缩放", "player", "玩家信息整体", 0.25, 2.0, 0.01)
	_add("player_hp_x", "玩家血条水平位置", "player", "玩家血条", -1000.0, 1000.0, 1.0)
	_add("player_hp_y", "玩家血条垂直位置", "player", "玩家血条", -600.0, 600.0, 1.0)
	_add("player_hp_scale", "玩家血条缩放", "player", "玩家血条", 0.25, 2.0, 0.01)
	_add("player_hp_text_x", "玩家血量文字水平位置", "player", "玩家血条", -300.0, 300.0, 1.0)
	_add("player_hp_text_y", "玩家血量文字垂直位置", "player", "玩家血条", -200.0, 200.0, 1.0)

	_add("action_points_x", "行动力水平位置", "action_points", "行动力组件", -1000.0, 1000.0, 1.0)
	_add("action_points_y", "行动力垂直位置", "action_points", "行动力组件", -600.0, 600.0, 1.0)
	_add("action_points_scale", "行动力菱形缩放", "action_points", "行动力组件", 0.25, 2.5, 0.01)
	_add("action_points_gap", "行动力菱形间隔", "action_points", "行动力组件", 0.0, 100.0, 1.0)
	_add("recovery_bar_x", "恢复条水平偏移", "action_points", "恢复进度条", -500.0, 500.0, 1.0)
	_add("recovery_bar_y", "恢复条垂直偏移", "action_points", "恢复进度条", -500.0, 500.0, 1.0)
	_add("recovery_bar_width", "恢复条宽度", "action_points", "恢复进度条", 40.0, 1200.0, 1.0)
	_add("recovery_bar_height", "恢复条高度", "action_points", "恢复进度条", 2.0, 40.0, 1.0)

	_add("enemy_hp_x", "敌人血条水平位置", "enemy", "敌人血条", -1000.0, 1000.0, 1.0)
	_add("enemy_hp_y", "敌人血条垂直位置", "enemy", "敌人血条", -600.0, 600.0, 1.0)
	_add("enemy_hp_scale", "敌人血条缩放", "enemy", "敌人血条", 0.25, 2.0, 0.01)
	_add("enemy_hp_text_x", "敌人血量文字水平位置", "enemy", "敌人血条", -300.0, 300.0, 1.0)
	_add("enemy_hp_text_y", "敌人血量文字垂直位置", "enemy", "敌人血条", -200.0, 200.0, 1.0)
	_add("intent_x", "敌人意图水平位置", "enemy", "敌人行动意图", -1000.0, 1000.0, 1.0)
	_add("intent_y", "敌人意图垂直位置", "enemy", "敌人行动意图", -600.0, 600.0, 1.0)
	_add("intent_scale", "敌人意图图标大小", "enemy", "敌人行动意图", 0.25, 2.5, 0.01)
	_add("intent_gap", "敌人意图图标间隔", "enemy", "敌人行动意图", 0.0, 100.0, 1.0)

	_add("hand_x", "手牌水平位置", "hand", "手牌布局", -1000.0, 1000.0, 1.0)
	_add("hand_y", "手牌垂直位置", "hand", "手牌布局", -600.0, 600.0, 1.0)
	_add("hand_scale", "卡牌大小", "hand", "手牌布局", 0.3, 1.5, 0.01)
	_add("hand_gap", "卡牌间隔", "hand", "手牌布局", -100.0, 100.0, 1.0)
	_add("hand_left", "左侧预留空间", "hand", "手牌布局", 0.0, 1000.0, 1.0)
	_add("hand_right", "右侧预留空间", "hand", "手牌布局", 0.0, 1000.0, 1.0)
	_add("hand_bottom", "底部预留空间", "hand", "手牌布局", 0.0, 500.0, 1.0)

	_add("draw_x", "补牌按钮水平位置", "actions", "补牌按钮", -1000.0, 1000.0, 1.0)
	_add("draw_y", "补牌按钮垂直位置", "actions", "补牌按钮", -600.0, 600.0, 1.0)
	_add("draw_scale", "补牌按钮缩放", "actions", "补牌按钮", 0.25, 2.0, 0.01)
	_add("discard_x", "弃牌按钮水平位置", "actions", "弃牌按钮", -1000.0, 1000.0, 1.0)
	_add("discard_y", "弃牌按钮垂直位置", "actions", "弃牌按钮", -600.0, 600.0, 1.0)
	_add("discard_scale", "弃牌按钮缩放", "actions", "弃牌按钮", 0.25, 2.0, 0.01)
	_add("advance_x", "行动按钮水平位置", "actions", "行动推进按钮", -1000.0, 1000.0, 1.0)
	_add("advance_y", "行动按钮垂直位置", "actions", "行动推进按钮", -600.0, 600.0, 1.0)
	_add("advance_scale", "行动按钮缩放", "actions", "行动推进按钮", 0.25, 2.0, 0.01)

	_add("quickbar_x", "快捷栏水平位置", "quickbar", "快捷道具", -1000.0, 1000.0, 1.0)
	_add("quickbar_y", "快捷栏垂直位置", "quickbar", "快捷道具", -600.0, 600.0, 1.0)
	_add("quickbar_scale", "快捷栏整体缩放", "quickbar", "快捷道具", 0.25, 2.0, 0.01)
	_add("quickbar_gap", "快捷栏格子间隔", "quickbar", "快捷道具", 0.0, 100.0, 1.0)

	_add("intent_tip_x", "意图提示水平偏移", "tooltip", "敌人意图提示框", -500.0, 500.0, 1.0)
	_add("intent_tip_y", "意图提示垂直偏移", "tooltip", "敌人意图提示框", -500.0, 500.0, 1.0)
	_add("intent_tip_width", "意图提示框宽度", "tooltip", "敌人意图提示框", 120.0, 1000.0, 1.0)
	_add("slot_tip_x", "道具提示水平偏移", "tooltip", "快捷道具提示框", -500.0, 500.0, 1.0)
	_add("slot_tip_y", "道具提示垂直偏移", "tooltip", "快捷道具提示框", -500.0, 500.0, 1.0)
	_add("slot_tip_width", "道具提示框宽度", "tooltip", "快捷道具提示框", 120.0, 1000.0, 1.0)


func _add(id: String, label: String, group: String, section: String, low: float, high: float, step: float, fallback: Variant = null) -> void:
	var default_value := float(_defaults.get(id, fallback if fallback != null else (1.0 if step < 1.0 else 0.0)))
	_definitions[id] = {
		"id": id,
		"label": label,
		"tab": group_title(group),
		"group": group,
		"section": section,
		"initial": default_value,
		"low": low,
		"high": high,
		"step": step,
	}


static func group_title(group_key: String) -> String:
	for entry: Dictionary in GROUPS:
		if entry.key == group_key:
			return String(entry.title)
	return group_key


func get_definitions() -> Dictionary:
	return _definitions.duplicate(true)


func get_values() -> Dictionary:
	return _values.duplicate()


func get_defaults() -> Dictionary:
	return _defaults.duplicate()


# 校验完整参数集合：数量、键名、数值类型、有限性、范围与整数步长。
func validate_values(values: Dictionary) -> bool:
	if not _initialized and _definitions.is_empty():
		return false
	if values == null or values.size() != _definitions.size():
		return false
	for id: String in _definitions:
		if not values.has(id) or not valid_value(values[id], _definitions[id]):
			return false
	return true


static func valid_value(value: Variant, definition: Dictionary) -> bool:
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT]:
		return false
	var number := float(value)
	if not is_finite(number):
		return false
	if number < float(definition.low) - 0.00001 or number > float(definition.high) + 0.00001:
		return false
	return float(definition.step) != 1.0 or is_equal_approx(number, roundf(number))


# 构建单参数修改候选快照，不修改当前已确认值。
func build_value_candidate(id: String, value: Variant) -> CombatUILayoutType:
	if not _initialized or not _definitions.has(id) or not valid_value(value, _definitions[id]):
		return null
	var next := _values.duplicate()
	next[id] = float(value)
	return CombatUILayoutType.from_values(next)


# 构建单项、分组（分组键/中文标题/小节标题）或全部（空字符串或 all）恢复候选。
func build_reset_candidate(target: String = "") -> CombatUILayoutType:
	if not _initialized:
		return null
	var next := _values.duplicate()
	if target.is_empty() or target == "all":
		next = _defaults.duplicate()
	elif _definitions.has(target):
		next[target] = _defaults[target]
	else:
		var matched: Array[String] = []
		for id: String in _definitions:
			var def: Dictionary = _definitions[id]
			if def.group == target or def.tab == target or def.section == target:
				matched.append(id)
		if matched.is_empty():
			return null
		for id: String in matched:
			next[id] = _defaults[id]
	return CombatUILayoutType.from_values(next)


# 仅在游戏协调链确认应用成功后提交当前值。
func commit_layout(layout: CombatUILayoutType) -> void:
	if not _initialized or layout == null or not layout.is_valid():
		return
	var values := layout.to_values()
	if validate_values(values):
		_values = values


# 将最后一次成功应用的完整布局安全写入独立预设。
func save_preset() -> Error:
	if not OS.is_debug_build() or not _initialized or not validate_values(_values):
		return ERR_INVALID_DATA
	if not preset_path.begins_with("user://"):
		return ERR_INVALID_PARAMETER
	var path := ProjectSettings.globalize_path(preset_path)
	var error := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if error != OK:
		return error
	var config := ConfigFile.new()
	config.set_value("meta", "version", PRESET_VERSION)
	for id: String in CombatUILayoutType.field_ids():
		config.set_value("values", id, float(_values[id]))
	var temp_path := path + ".tmp"
	error = config.save(temp_path)
	if error == OK:
		error = DirAccess.rename_absolute(temp_path, path)
	if error != OK and FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(temp_path)
	return error


# 读取并全量校验独立预设，返回结果与候选快照；不修改当前已确认参数或磁盘文件。
func load_preset() -> Dictionary:
	if not OS.is_debug_build():
		return _load_failure(ERR_UNAVAILABLE, "仅调试构建支持布局预设")
	if not _initialized:
		return _load_failure(ERR_UNCONFIGURED, "布局参数尚未初始化")
	if not preset_path.begins_with("user://"):
		return _load_failure(ERR_INVALID_PARAMETER, "预设路径无效")
	if not FileAccess.file_exists(preset_path):
		return _load_failure(ERR_FILE_NOT_FOUND, "暂无布局预设，请先保存布局")
	var config := ConfigFile.new()
	var error := config.load(preset_path)
	if error != OK:
		return _load_failure(error, "布局预设文件损坏或无法解析")
	var version: Variant = config.get_value("meta", "version", 0)
	if typeof(version) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(version)) or int(version) != PRESET_VERSION or float(version) != float(int(version)):
		return _load_failure(ERR_INVALID_DATA, "布局预设版本不受支持")
	if not config.has_section("values"):
		return _load_failure(ERR_INVALID_DATA, "布局预设缺少 values 段")
	var raw_values := {}
	for key: String in config.get_section_keys("values"):
		raw_values[key] = config.get_value("values", key, null)
	# 兼容读取旧 stamina/mana 布局预设：stamina 映射至 action_points，mana 忽略，新恢复条缺省用当前默认；新旧同存优先新字段。
	var migrated := _migrate_loaded_values(raw_values)
	if not bool(migrated.get("ok", false)):
		return _load_failure(ERR_INVALID_DATA, String(migrated.get("error", "布局预设参数无效")))
	var values: Dictionary = migrated["values"]
	if not validate_values(values):
		return _load_failure(ERR_INVALID_DATA, "布局预设参数缺失、多余、越界或类型无效")
	var candidate := CombatUILayoutType.from_values(values)
	if candidate == null:
		return _load_failure(ERR_INVALID_DATA, "布局预设无法构建有效快照")
	return {"error": OK, "ok": true, "message": "读取成功", "values": candidate.to_values(), "layout": candidate}


# 将磁盘原始键值迁移为新 51 键集合：显式键集合校验、非法新字段直接拒绝、不依赖遍历顺序、不修改磁盘文件。
func _migrate_loaded_values(raw: Dictionary) -> Dictionary:
	if raw == null:
		return {"ok": false, "error": "布局预设缺少 values"}
	var allowed: Dictionary = {}
	for id: String in CombatUILayoutType.field_ids():
		allowed[id] = true
	for legacy_id: String in CombatUILayoutType.LEGACY_STAMINA_TO_AP.values():
		allowed[legacy_id] = true
	for ignored_id: String in CombatUILayoutType.LEGACY_IGNORED_IDS:
		allowed[ignored_id] = true
	for key in raw.keys():
		if not allowed.has(String(key)):
			return {"ok": false, "error": "布局预设包含未知字段：" + String(key)}

	var migrated := {}
	for ap_id: String in CombatUILayoutType.ACTION_POINT_IDS:
		var legacy_id := String(CombatUILayoutType.LEGACY_STAMINA_TO_AP[ap_id])
		if raw.has(ap_id):
			if not CombatUILayoutType.is_valid_field_value(ap_id, raw[ap_id]):
				return {"ok": false, "error": "新布局字段 %s 非法，拒绝回退旧字段" % ap_id}
			migrated[ap_id] = float(raw[ap_id])
		elif raw.has(legacy_id):
			if not CombatUILayoutType.is_valid_field_value(ap_id, raw[legacy_id]):
				return {"ok": false, "error": "旧布局字段 %s 数值非法" % legacy_id}
			migrated[ap_id] = float(raw[legacy_id])
		else:
			return {"ok": false, "error": "布局预设缺少行动力布局字段：" + ap_id}

	for bar_id: String in CombatUILayoutType.RECOVERY_BAR_IDS:
		if raw.has(bar_id):
			if not CombatUILayoutType.is_valid_field_value(bar_id, raw[bar_id]):
				return {"ok": false, "error": "恢复条布局字段非法：" + bar_id}
			migrated[bar_id] = float(raw[bar_id])
		else:
			migrated[bar_id] = float(_defaults[bar_id])

	for id: String in CombatUILayoutType.field_ids():
		if CombatUILayoutType.ACTION_POINT_IDS.has(id) or CombatUILayoutType.RECOVERY_BAR_IDS.has(id):
			continue
		if not raw.has(id) or not CombatUILayoutType.is_valid_field_value(id, raw[id]):
			return {"ok": false, "error": "布局预设缺失或包含非法字段：" + id}
		migrated[id] = float(raw[id])
	return {"ok": true, "values": migrated}


func _load_failure(code: Error, message: String) -> Dictionary:
	return {"error": code, "ok": false, "message": message}
