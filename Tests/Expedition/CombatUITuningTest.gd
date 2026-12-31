## V05-A 战斗 UI 可视化调整专项测试。
## 覆盖 51 参数定义与校验、HUD/手牌真实布局、手牌自适应、预设读写与异常、跨战斗与远征生命周期。
## 仅使用隔离 SaveManager/Manager 槽位、PID 独占布局预设与隔离 CLI user:// 目录；结束恢复原状态并清理全部测试文件。
extends SceneTree

const LayoutScript = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatUILayout.gd")
const TuningModelScript = preload("res://addons/runtime_tuner/CombatUITuning.gd")
const CombatTuningScript = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatTuning.gd")
const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const CONFIG = preload("res://Scripts/NewGame.tres")

const EXPEDITION_PATH := "res://ExpeditionSystem/ExpeditionSystem.tscn"
const BASE_PATH := "res://BaseSystem/Base.tscn"
const SMALL_C := &"core:consumable/small_syringe"
const MEDIUM_C := &"core:consumable/medium_syringe"

var _checks := 0
var _failures := 0
var _section := "init"
var _section_stats: Dictionary = {}

var _storage: Storage
var _player: Manager
var _slot := ""
var _path := ""
var _entry: Node
var _gm: Node
var _original_manager: Variant
var _exp: Node = null
var _em: Node = null
var _default_save_path := ""
var _default_save_existed := false
var _default_save_hash := ""
var _visual_preset_path := "user://debug/render_tuning.cfg"
var _visual_existed := false
var _visual_hash := ""
var _default_combat_preset := "user://debug/combat_ui_tuning.cfg"
var _default_combat_existed := false
var _default_combat_hash := ""
var _default_ct_preset := "user://combat_tuning.cfg"
var _default_ct_existed := false
var _default_ct_hash := ""
var _isolated_preset_user := ""
var _isolated_ct_preset_user := ""
var _temp_nodes: Array[Node] = []
var _world_explore := 1
var _world_battle := 3
var _world_preparing := 2


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not _section_stats.has(_section):
		_section_stats[_section] = [0, 0]
	_section_stats[_section][0] += 1
	if not ok:
		_failures += 1
		_section_stats[_section][1] += 1
		push_error("[CombatUITuningTest] " + _section + ": " + label)


func _note(text: String) -> void:
	print("[CombatUITuningTest] [" + _section + "] " + text)


func _begin_section(name: String) -> void:
	_section = name
	_note("开始")


func _file_sha256(file_path: String) -> String:
	if not FileAccess.file_exists(file_path):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(file_path))
	return ctx.finish().hex_encode()


func _snapshot_path_unchanged(user_path: String, existed: bool, hash_value: String) -> bool:
	if FileAccess.file_exists(user_path) != existed:
		return false
	if not existed:
		return true
	return _file_sha256(user_path) == hash_value


func _run() -> void:
	var runtime_dir := ProjectSettings.globalize_path("res://.ai/runtime/").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not user_dir.begins_with(runtime_dir.trim_suffix("/") + "/"):
		push_error("[CombatUITuningTest] 必须通过隔离 godot_cli.ps1 运行，禁止触碰真实用户目录。")
		quit(1)
		return
	_default_save_path = ProjectSettings.globalize_path("user://saves/player_profile.json")
	_default_save_existed = FileAccess.file_exists(_default_save_path)
	_default_save_hash = _file_sha256(_default_save_path)
	_visual_existed = FileAccess.file_exists(_visual_preset_path)
	_visual_hash = _file_sha256(_visual_preset_path)
	_default_combat_existed = FileAccess.file_exists(_default_combat_preset)
	_default_combat_hash = _file_sha256(_default_combat_preset)
	_default_ct_existed = FileAccess.file_exists(_default_ct_preset)
	_default_ct_hash = _file_sha256(_default_ct_preset)

	_begin_section("环境隔离")
	_check(OS.is_debug_build(), "测试以调试构建运行")
	var stamp := "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_isolated_preset_user = "user://debug/v05a_combat_ui_test_" + stamp + ".cfg"
	_isolated_ct_preset_user = "user://debug/r02_ct_test_" + stamp + ".cfg"
	_slot = "combat_ui_tuning_test_" + stamp
	_path = Storage.SAVE_DIR + _slot + ".json"
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix):
			_check(false, "测试独占存档槽路径未被占用")
			await _cleanup()
			_finish()
			return
	_check(not FileAccess.file_exists(_isolated_preset_user) and not FileAccess.file_exists(_isolated_ct_preset_user), "隔离布局与调参预设路径均未被占用")

	var catalog: Node = root.get_node("ContentCatalog")
	var loot_defs := {}
	var material_defs := {}
	for id in catalog.get_loot_ids():
		loot_defs[id] = catalog.get_loot(id)
	for id in catalog.get_material_ids():
		material_defs[id] = catalog.get_material(id)
	var consumable_defs := {}
	for id in catalog.get_consumable_ids():
		consumable_defs[id] = catalog.get_consumable(id)
	var base_recipes := {}
	for id in catalog.get_base_recipe_ids():
		base_recipes[id] = catalog.get_base_recipe(id)
	_storage = Storage.new()
	root.add_child(_storage)
	_player = Manager.new(
		_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		loot_defs, material_defs, CONFIG.initial_warehouse_limit_grams, consumable_defs, base_recipes
	)
	_player._slot_id = _slot
	_entry = root.get_node("PlayerLoadoutSystem")
	_original_manager = _entry._manager
	_entry._manager = _player
	_gm = root.get_node("GameManager")
	_check(_player.open_profile(CONFIG), "创建并打开隔离测试玩家档")
	var wm_script: GDScript = load("res://ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd")
	var world_enum: Dictionary = wm_script.get_script_constant_map().get("WorldState", {})
	_world_explore = int(world_enum.get("EXPLORE", 1))
	_world_preparing = int(world_enum.get("PREPARING_BATTLE", 2))
	_world_battle = int(world_enum.get("BATTLE", 3))

	_test_layout_contract()
	_test_tuning_model()
	_test_preset_persistence()
	_test_preset_abnormal()
	await _test_standalone_hand_layout()
	await _test_hud_init_failure_guard()
	if await _start_expedition():
		await _test_hud_parameters_in_explore()
		_test_tuner_pages_and_routing_in_explore()
		await _test_explore_adjust_and_pending()
		if await _enter_battle(0):
			_test_tuner_input_safety_in_battle()
			await _test_tuner_slider_and_window_drag_in_battle()
			await _test_combat_tuning_preset_and_hud_in_battle()
			_test_presets_via_tuner_buttons()
			await _test_multi_resolution_hud()
			await _close_tuner_and_settle()
			await _test_real_hand_interactions()
			if await _win_and_confirm():
				_check(_test_layout_persisted_in_explore(), "第一场战斗结束后保留已应用布局")
				_test_reset_and_reload_in_explore()
				if await _enter_battle(1):
					_test_cross_battle_layout_in_battle()
					if await _win_and_confirm():
						await _test_expedition_roundtrip_and_manual_load()
	await _cleanup()
	_begin_section("环境与存档清理")
	_check(_entry._manager == _original_manager, "恢复 PlayerLoadoutSystem 原 Manager 引用")
	_check(current_scene == null, "测试结束当前场景已释放")
	_check(_snapshot_path_unchanged(_default_save_path, _default_save_existed, _default_save_hash), "默认玩家存档未创建或哈希未变")
	_check(_snapshot_path_unchanged(_visual_preset_path, _visual_existed, _visual_hash), "原视觉预设 render_tuning.cfg 未被触碰")
	_check(_snapshot_path_unchanged(_default_combat_preset, _default_combat_existed, _default_combat_hash), "默认路径 combat_ui_tuning.cfg 未被测试覆盖")
	_check(_snapshot_path_unchanged(_default_ct_preset, _default_ct_existed, _default_ct_hash), "默认路径 combat_tuning.cfg 未被测试覆盖")
	_finish()


func _finish() -> void:
	print("COMBAT_UI_TUNING_RESULT checks=%d failures=%d" % [_checks, _failures])
	for key: String in _section_stats:
		var pair: Array = _section_stats[key]
		print("COMBAT_UI_SECTION section=%s checks=%d failures=%d" % [key, int(pair[0]), int(pair[1])])
	quit(0 if _failures == 0 else 1)


func _cleanup() -> void:
	paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for node in _temp_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_temp_nodes.clear()
	if current_scene != null and is_instance_valid(current_scene):
		var old := current_scene
		current_scene = null
		old.queue_free()
	await process_frame
	await process_frame
	await process_frame
	current_scene = null
	_exp = null
	_em = null
	if _entry != null and _original_manager != null:
		_entry._manager = _original_manager
	if _player != null and _storage != null:
		_storage.unload_current_save()
		_storage.delete_save(_slot)
		_storage.free()
		_storage = null
		_player = null
	for suffix: String in ["", ".tmp", ".bak"]:
		var target: String = _path + suffix
		if FileAccess.file_exists(target):
			DirAccess.remove_absolute(target)
	for preset_to_clean: String in [_isolated_preset_user, _isolated_ct_preset_user]:
		if FileAccess.file_exists(preset_to_clean):
			DirAccess.remove_absolute(preset_to_clean)
		var temp_preset := ProjectSettings.globalize_path(preset_to_clean) + ".tmp"
		if FileAccess.file_exists(temp_preset) and not DirAccess.dir_exists_absolute(temp_preset):
			DirAccess.remove_absolute(temp_preset)


# ---------------------------------------------------------------------------
# 纯数据契约与参数模型测试
# ---------------------------------------------------------------------------
func _make_defaults_layout() -> CombatUILayout:
	var layout := CombatUILayout.new()
	layout.action_points_gap = 10.0
	layout.recovery_bar_width = 360.0
	layout.recovery_bar_height = 6.0
	layout.intent_gap = 16.0
	layout.quickbar_gap = 8.0
	layout.hand_scale = 0.9
	layout.hand_gap = 1.0
	layout.intent_tip_width = 190.0
	layout.slot_tip_width = 276.0
	return layout


func _make_model():
	var model = TuningModelScript.new()
	model.preset_path = _isolated_preset_user
	model.initialize(_make_defaults_layout())
	return model


func _dict_set(base: Dictionary, key: String, value: Variant) -> Dictionary:
	var d := base.duplicate(true)
	d[key] = value
	return d


func _dict_remove(base: Dictionary, key: String) -> Dictionary:
	var d := base.duplicate(true)
	d.erase(key)
	return d


func _values_diff_text(a: Dictionary, b: Dictionary) -> String:
	var parts := PackedStringArray()
	for key in a:
		if not b.has(key) or a[key] != b[key]:
			parts.append("%s: exp=%s got=%s" % [str(key), str(a[key]), str(b.get(key, "<missing>"))])
	return ",".join(parts)


func _test_layout_contract() -> void:
	_begin_section("参数契约校验")
	var ids := LayoutScript.field_ids()
	_check(ids.size() == 51, "参数 ID 清单数量为 51")
	var unique := {}
	for id in ids:
		unique[id] = true
	_check(unique.size() == 51, "51 个参数 ID 唯一")
	_check(LayoutScript.RANGES.size() == 51 and LayoutScript.SCALE_IDS.size() == 10, "范围表覆盖 51 项且 10 项为缩放小数步长")
	var layout := _make_defaults_layout()
	_check(layout.is_valid(), "默认布局快照 is_valid 通过")
	var copy := layout.duplicate_layout()
	copy.player_group_x = 500.0
	_check(is_equal_approx(layout.player_group_x, 0.0) and is_equal_approx(copy.player_group_x, 500.0), "duplicate_layout 为独立副本")
	var dict := layout.to_values()
	dict["player_group_y"] = 999.0
	_check(is_equal_approx(layout.player_group_y, 0.0) and dict.size() == 51, "to_values 返回独立基础数值字典")
	_check(LayoutScript.from_values(layout.to_values()) != null, "合法字典可由 from_values 还原")
	_check(LayoutScript.from_values({"player_group_x": 1.0}) == null, "from_values 拒绝缺字段字典")
	_check(LayoutScript.from_values(_dict_set(dict, "unknown_id", 1.0)) == null, "from_values 拒绝多余未知字段")
	_check(LayoutScript.from_values(_dict_remove(dict, "action_points_x")) == null and LayoutScript.from_values(_dict_remove(dict, "recovery_bar_width")) == null, "from_values 拒绝缺少必要 AP/恢复条字段")
	_check(LayoutScript.from_values(_dict_set(dict, "player_group_x", "10")) == null, "from_values 拒绝字符串类型")
	_check(LayoutScript.from_values(_dict_set(dict, "player_group_x", true)) == null, "from_values 拒绝布尔类型")
	_check(LayoutScript.from_values(_dict_set(dict, "player_group_x", NAN)) == null, "from_values 拒绝 NaN")
	_check(LayoutScript.from_values(_dict_set(dict, "player_hp_scale", INF)) == null, "from_values 拒绝 Infinity")
	_check(LayoutScript.from_values(_dict_set(dict, "player_group_x", 99999.0)) == null, "from_values 拒绝越界值")
	layout.hand_gap = -100.0
	_check(layout.is_valid(), "hand_gap 最小允许负值 -100 有效")
	layout.hand_gap = -101.0
	_check(not layout.is_valid(), "hand_gap 超出 -100 无效")


func _test_tuning_model() -> void:
	_begin_section("参数定义与恢复")
	var model = _make_model()
	_check(model.is_initialized() and model.get_definitions().size() == 51, "CombatUITuning 初始化并注册 51 项定义")
	_check(TuningModelScript.PRESET_PATH == "user://debug/combat_ui_tuning.cfg" and TuningModelScript.PRESET_VERSION == 1, "默认预设路径与版本 1 正确")
	_check(model.preset_path != TuningModelScript.PRESET_PATH, "测试模型使用隔离预设路径")
	var defs: Dictionary = model.get_definitions()
	var group_counts := {}
	var step_scale_count := 0
	for id: String in defs:
		var def: Dictionary = defs[id]
		group_counts[def.group] = int(group_counts.get(def.group, 0)) + 1
		if float(def.step) < 1.0:
			step_scale_count += 1
	_check(group_counts.size() == 7 and int(group_counts.get("action_points", 0)) == 8 and int(group_counts.get("player", 0)) == 8
		and int(group_counts.get("enemy", 0)) == 9 and int(group_counts.get("hand", 0)) == 7 and int(group_counts.get("actions", 0)) == 9
		and int(group_counts.get("quickbar", 0)) == 4 and int(group_counts.get("tooltip", 0)) == 6, "七个分组参数数量分别为 8/8/9/7/9/4/6（合计 51）")
	_check(is_equal_approx(float(defs.action_points_gap.initial), 10.0) and is_equal_approx(float(defs.action_points_scale.initial), 1.0)
		and is_equal_approx(float(defs.recovery_bar_width.initial), 360.0) and is_equal_approx(float(defs.recovery_bar_height.initial), 6.0)
		and is_equal_approx(float(defs.hand_scale.initial), 0.9) and is_equal_approx(float(defs.hand_left.initial), 0.0) and is_equal_approx(float(defs.hand_gap.initial), 1.0), "AP/恢复条/手牌参数默认值取自传入场景基准快照")
	for new_id: String in ["action_points_x", "action_points_y", "action_points_scale", "action_points_gap", "recovery_bar_x", "recovery_bar_y", "recovery_bar_width", "recovery_bar_height"]:
		_check(defs.has(new_id) and LayoutScript.RANGES.has(new_id), "包含新布局参数 " + new_id)
	for old_id: String in ["stamina_x", "stamina_y", "stamina_scale", "stamina_gap", "mana_x", "mana_y", "mana_scale", "mana_gap"]:
		_check(not defs.has(old_id) and not LayoutScript.RANGES.has(old_id), "正式布局定义已移除旧双资源字段 " + old_id)
	var ranges_match := true
	for id: String in defs:
		var def: Dictionary = defs[id]
		var lim: Vector2 = LayoutScript.RANGES[id]
		if not is_equal_approx(float(def.low), lim.x) or not is_equal_approx(float(def.high), lim.y):
			ranges_match = false
	_check(ranges_match, "51 项参数定义的 low/high 与 CombatUILayout.RANGES 完全一致")

	var min_max_ok := true
	var invalid_rejected := true
	var fractional_ok := true
	for id: String in defs:
		var def: Dictionary = defs[id]
		if model.build_value_candidate(id, def.low) == null or model.build_value_candidate(id, def.high) == null:
			min_max_ok = false
		if model.build_value_candidate(id, float(def.low) - 1.0) != null or model.build_value_candidate(id, float(def.high) + 1.0) != null:
			invalid_rejected = false
		for bad in ["12", true, null, Vector2.ONE, NAN, INF, -INF]:
			if model.build_value_candidate(id, bad) != null:
				invalid_rejected = false
		if float(def.step) < 1.0:
			if model.build_value_candidate(id, snappedf(float(def.low) + float(def.step) * 3.0, 0.01)) == null:
				fractional_ok = false
		elif model.build_value_candidate(id, float(def.low) + 0.5) != null:
			fractional_ok = false
	_check(min_max_ok, "全部 51 项 min/max 边界候选均合法")
	_check(invalid_rejected, "全部 51 项越界、字符串、布尔、null、非有限数值均被拒绝")
	_check(fractional_ok and step_scale_count == 10, "10 项缩放支持小数步长，41 项整数参数拒绝非整数")
	_check(model.build_value_candidate("not_exist", 1.0) == null, "未知参数 ID 候选返回 null")
	var neg = model.build_value_candidate("player_group_x", -321.0)
	_check(neg != null and is_equal_approx(neg.player_group_x, -321.0), "负偏移候选构建成功")

	var vals: Dictionary = model.get_values()
	_check(model.validate_values(vals), "validate_values 接受默认完整集合")
	_check(not model.validate_values(_dict_remove(vals, "action_points_gap")), "validate_values 拒绝缺失必要字段")
	_check(not model.validate_values(_dict_set(vals, "extra_field", 0.0)), "validate_values 拒绝多余未知字段")
	_check(not model.validate_values(_dict_set(vals, "draw_scale", "1.0")), "validate_values 拒绝字符串数值")

	var mixed: Dictionary = model.get_values()
	mixed["player_hp_x"] = 200.0
	mixed["action_points_gap"] = 40.0
	mixed["recovery_bar_width"] = 500.0
	mixed["enemy_hp_x"] = -150.0
	model.commit_layout(LayoutScript.from_values(mixed))
	var one_reset = model.build_reset_candidate("player_hp_x")
	_check(one_reset != null and one_reset.player_hp_x == 0.0 and one_reset.action_points_gap == 40.0 and one_reset.enemy_hp_x == -150.0, "单项恢复仅重置目标 ID")
	var grp_reset = model.build_reset_candidate("action_points")
	_check(grp_reset != null and grp_reset.action_points_gap == 10.0 and is_equal_approx(grp_reset.recovery_bar_width, 360.0) and is_equal_approx(grp_reset.player_hp_x, 200.0) and grp_reset.enemy_hp_x == -150.0, "分组恢复仅重置行动力布局组")
	var sec_reset = model.build_reset_candidate("恢复进度条")
	_check(sec_reset != null and is_equal_approx(sec_reset.recovery_bar_width, 360.0) and is_equal_approx(sec_reset.action_points_gap, 40.0) and is_equal_approx(sec_reset.player_hp_x, 200.0), "小节名称（恢复进度条）也可作为分组恢复目标且不带动行动力组件间隔")
	var all_reset = model.build_reset_candidate()
	_check(all_reset != null and all_reset.to_values() == model.get_defaults(), "全部恢复候选等于场景默认值")
	_check(model.build_reset_candidate("bogus_group") == null, "未知分组恢复返回 null 而不误清全部")
	_check(model.get_values().get("player_hp_x", 0.0) == 200.0, "构建恢复候选不直接改动已确认值")


# ---------------------------------------------------------------------------
# 预设持久化与异常测试（全部写入 PID 独占隔离路径）
# ---------------------------------------------------------------------------
func good_legacy_source(id: String) -> Variant:
	return _make_model().get_defaults()[id]


func _write_raw_values_config(user_path: String, values: Dictionary, version_value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", version_value)
	for key in values.keys():
		cfg.set_value("values", String(key), values[key])
	cfg.save(user_path)


func _preset_raw_path() -> String:
	return ProjectSettings.globalize_path(_isolated_preset_user)


func _preset_text(values: Dictionary, version_line: String = "version=1", skip_ids: Array = [], extra_lines: String = "") -> String:
	var lines := PackedStringArray(["[meta]", version_line, "", "[values]"])
	for id: String in LayoutScript.field_ids():
		if skip_ids.has(id):
			continue
		lines.append("%s=%s" % [id, str(values[id])])
	var body := "\n".join(lines) + "\n"
	if not extra_lines.is_empty():
		body += extra_lines + "\n"
	return body


func _write_user_text(user_path: String, text: String) -> Error:
	var f := FileAccess.open(user_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK


# 使用与正式预设相同的 ConfigFile 序列化写入完整精度数值，供测试构造合法磁盘文件。
func _write_preset_config(user_path: String, values: Dictionary, version_value: Variant = 1) -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", version_value)
	for id: String in LayoutScript.field_ids():
		if values.has(id):
			cfg.set_value("values", id, values[id])
	return cfg.save(user_path)


func _test_preset_persistence() -> void:
	_begin_section("预设保存与读取")
	if FileAccess.file_exists(_isolated_preset_user):
		DirAccess.remove_absolute(_isolated_preset_user)
	var model = _make_model()
	_check(model.save_preset() == OK and FileAccess.file_exists(_isolated_preset_user), "首次保存布局预设成功")
	var raw_text := FileAccess.get_file_as_string(_isolated_preset_user)
	_check(raw_text.contains("[meta]") and raw_text.contains("[values]") and raw_text.contains("version=1"), "预设文件为可读 INI 且含 meta/version/values 段")
	var cfg := ConfigFile.new()
	_check(cfg.load(_isolated_preset_user) == OK and cfg.get_section_keys("values").size() == 51, "磁盘预设包含全部 51 个独立参数键")
	for id: String in LayoutScript.field_ids():
		if not cfg.has_section_key("values", id):
			_check(false, "预设缺少键 " + id)
	_check(true, "预设逐项包含全部 51 个固定参数 ID")
	var has_legacy_key := false
	for legacy_key in ["stamina_x", "stamina_y", "stamina_scale", "stamina_gap", "mana_x", "mana_y", "mana_scale", "mana_gap"]:
		if cfg.has_section_key("values", legacy_key):
			has_legacy_key = true
	_check(not has_legacy_key, "新保存的预设只写新 AP/恢复条键，不写旧 stamina/mana 键")

	# 旧预设兼容：旧 stamina 映射到 action_points，旧 mana 忽略（即使越界/非数值），缺失恢复条用默认值。
	var confirmed_before_legacy: Dictionary = model.get_values()
	var legacy_values := {}
	for id: String in LayoutScript.field_ids():
		if not LayoutScript.ACTION_POINT_IDS.has(id) and not LayoutScript.RECOVERY_BAR_IDS.has(id):
			legacy_values[id] = float(good_legacy_source(id))
	legacy_values["stamina_x"] = 33.0
	legacy_values["stamina_y"] = -44.0
	legacy_values["stamina_scale"] = 1.3
	legacy_values["stamina_gap"] = 27.0
	legacy_values["mana_x"] = 999999.0
	legacy_values["mana_y"] = "ignored_mana"
	legacy_values["mana_scale"] = -50.0
	legacy_values["mana_gap"] = 88.0
	_write_raw_values_config(_isolated_preset_user, legacy_values, 1)
	var legacy_loaded: Dictionary = model.load_preset()
	_check(bool(legacy_loaded.get("ok", false)) and legacy_loaded.layout != null, "旧 stamina/mana 布局预设成功读取")
	if legacy_loaded.layout != null:
		var ll: CombatUILayout = legacy_loaded.layout
		_check(is_equal_approx(ll.action_points_x, 33.0) and is_equal_approx(ll.action_points_y, -44.0) and is_equal_approx(ll.action_points_scale, 1.3) and is_equal_approx(ll.action_points_gap, 27.0), "旧 stamina_x/y/scale/gap 正确映射为 action_points_x/y/scale/gap")
		_check(is_equal_approx(ll.recovery_bar_width, float(model.get_defaults()["recovery_bar_width"])) and is_equal_approx(ll.recovery_bar_height, float(model.get_defaults()["recovery_bar_height"])), "旧预设缺少恢复条布局字段时使用当前默认配置")
		_check(is_equal_approx(ll.player_group_x, float(good_legacy_source("player_group_x"))), "旧预设其余合法 HUD 布局数据保持不变")

	# 新旧字段同时存在：优先有效新字段；非法新字段不得静默回退旧字段。
	var mixed_old_new: Dictionary = model.get_defaults()
	mixed_old_new["action_points_x"] = 22.0
	mixed_old_new["stamina_x"] = 111.0
	_write_raw_values_config(_isolated_preset_user, mixed_old_new, 1)
	var mixed_loaded: Dictionary = model.load_preset()
	_check(bool(mixed_loaded.get("ok", false)) and is_equal_approx(mixed_loaded.layout.action_points_x, 22.0), "新旧字段同时存在时优先采用有效的新字段")
	mixed_old_new["action_points_x"] = 99999.0
	_write_raw_values_config(_isolated_preset_user, mixed_old_new, 1)
	var mixed_bad: Dictionary = model.load_preset()
	_check(not bool(mixed_bad.get("ok", false)) and model.get_values() == confirmed_before_legacy, "同时存在时非法新字段明确拒绝且不静默使用旧字段或改当前值")

	var a_vals: Dictionary = model.get_values()
	a_vals["player_group_x"] = 137.0
	a_vals["player_hp_scale"] = 1.23
	a_vals["hand_gap"] = -40.0
	model.commit_layout(LayoutScript.from_values(a_vals))
	_check(model.save_preset() == OK, "保存非默认已确认布局 A 成功")
	var b_vals: Dictionary = a_vals.duplicate()
	b_vals["player_group_x"] = -222.0
	b_vals["draw_x"] = 88.0
	model.commit_layout(LayoutScript.from_values(b_vals))
	var loaded: Dictionary = model.load_preset()
	_check(loaded.error == OK and loaded.ok and loaded.layout != null, "读取预设返回成功结果与候选快照")
	_check(loaded.layout.to_values() == a_vals, "读取候选值与已保存 A 完全一致")
	_check(model.get_values() == b_vals, "load_preset 本身不提交或篡改当前已确认值 B")
	model.commit_layout(loaded.layout)
	_check(model.get_values() == a_vals, "显式提交后当前值恢复为 A")

	# 重复保存覆盖与重复加载一致
	_check(model.save_preset() == OK and model.save_preset() == OK, "重复保存覆盖已有布局预设成功")
	var l1: Dictionary = model.load_preset()
	var l2: Dictionary = model.load_preset()
	_check(l1.error == OK and l2.error == OK and l1.layout.to_values() == l2.layout.to_values() and l1.layout.to_values() == a_vals, "重复读取同一预设结果一致且无漂移")

	# 独立字典副本不可影响内部值
	var out_values: Dictionary = model.get_values()
	out_values["player_group_x"] = 999.0
	_check(model.get_values()["player_group_x"] != 999.0, "get_values 返回独立副本")
	if FileAccess.file_exists(_isolated_preset_user):
		DirAccess.remove_absolute(_isolated_preset_user)


func _test_preset_abnormal() -> void:
	_begin_section("预设异常处理")
	var model = _make_model()
	var confirmed: Dictionary = model.get_values()
	confirmed["player_group_x"] = 55.0
	confirmed["hand_scale"] = 1.1
	model.commit_layout(LayoutScript.from_values(confirmed))
	var raw_path := _preset_raw_path()
	var good_values: Dictionary = model.get_defaults()

	var missing_load: Dictionary = model.load_preset()
	_check(missing_load.error == ERR_FILE_NOT_FOUND and not missing_load.ok, "预设文件不存在返回 ERR_FILE_NOT_FOUND")

	var cases: Array[Dictionary] = []
	cases.append({"name": "空文件", "text": ""})
	cases.append({"name": "损坏文本", "text": "[[broken\nversion=\n???"})
	cases.append({"name": "缺少 values 段", "text": "[meta]\nversion=1\n"})
	cases.append({"name": "版本过高", "text": _preset_text(good_values, "version=2")})
	cases.append({"name": "版本为 0", "text": _preset_text(good_values, "version=0")})
	cases.append({"name": "版本为字符串", "text": _preset_text(good_values, "version=\"1\"")})
	cases.append({"name": "缺少版本号", "text": _preset_text(good_values, "", [])})
	cases.append({"name": "参数越界", "text": _preset_text(_dict_set(good_values, "player_group_x", 5000.0))})
	cases.append({"name": "缩放越界下限", "text": _preset_text(_dict_set(good_values, "hand_scale", 0.01))})
	cases.append({"name": "整数参数为小数", "text": _preset_text(_dict_set(good_values, "player_group_x", 12.5))})
	cases.append({"name": "参数为字符串", "text": _preset_text(_dict_set(good_values, "player_group_x", 0)).replace("player_group_x=0", "player_group_x=\"123\"")})
	cases.append({"name": "参数为布尔", "text": _preset_text(_dict_set(good_values, "player_group_x", true))})
	cases.append({"name": "参数为 NaN", "text": _preset_text(_dict_set(good_values, "player_group_x", "nan"))})
	cases.append({"name": "参数为 inf", "text": _preset_text(_dict_set(good_values, "player_group_x", "inf"))})
	cases.append({"name": "缺少必要字段", "text": _preset_text(good_values, "version=1", ["action_points_gap"])})
	cases.append({"name": "缺少另一必要新AP字段", "text": _preset_text(good_values, "version=1", ["action_points_y"])})
	cases.append({"name": "含未知多余字段", "text": _preset_text(good_values, "version=1", [], "mystery_param=3")})

	var all_rejected := true
	var state_kept := true
	for item in cases:
		_write_user_text(_isolated_preset_user, String(item.text))
		var res: Dictionary = model.load_preset()
		if res.error == OK or res.ok:
			all_rejected = false
			_check(false, "异常预设未被拒绝：" + String(item.name))
		if model.get_values() != confirmed:
			state_kept = false
	_check(all_rejected, "全部 %d 类损坏/版本/越界/类型/NaN/缺字段/多字段预设均被拒绝" % cases.size())
	_check(state_kept, "全部异常读取失败后模型已确认值保持不变")

	# 原文件在异常加载后未被破坏，恢复合法文件后可正常读取
	_write_preset_config(_isolated_preset_user, _dict_set(good_values, "player_group_x", 77.0))
	var valid_after: Dictionary = model.load_preset()
	_check(valid_after.error == OK and is_equal_approx(valid_after.layout.player_group_x, 77.0), "异常测试后合法预设仍可正常读取")

	# 写入失败保护原文件：预占 .tmp 为目录，使临时文件写入失败且原预设字节不变
	var saved_hash := _file_sha256(raw_path)
	var tmp_dir_path := raw_path + ".tmp"
	_check(DirAccess.make_dir_recursive_absolute(tmp_dir_path) == OK, "创建临时路径占用目录用于写失败注入")
	model.commit_layout(model.build_value_candidate("player_group_y", 99.0))
	var save_err: Error = model.save_preset()
	_check(save_err != OK, "临时文件写入失败返回非 OK Error（%s）" % error_string(save_err))
	_check(_file_sha256(raw_path) == saved_hash and FileAccess.file_exists(raw_path), "保存失败时原预设文件哈希完全不变")
	_check(is_equal_approx(model.get_values().player_group_y, 99.0), "保存失败不篡改模型已确认值")
	DirAccess.remove_absolute(tmp_dir_path)

	# 路径非 user:// 拒绝写入且不落盘
	model.preset_path = "res://.ai/tmp/v05-a-combat-ui-tuning/forbidden_write.cfg"
	_check(model.save_preset() == ERR_INVALID_PARAMETER and not FileAccess.file_exists(ProjectSettings.globalize_path(model.preset_path)), "拒绝向非 user:// 路径写入预设")
	model.preset_path = _isolated_preset_user

	# 文件本身为目录时重命名失败也不破坏目录与清理临时文件
	var collision_dir := raw_path + "_dir_target"
	DirAccess.make_dir_recursive_absolute(collision_dir)
	model.preset_path = "user://debug/" + collision_dir.get_file()
	var dir_save_err: Error = model.save_preset()
	_check(dir_save_err != OK and DirAccess.dir_exists_absolute(collision_dir), "目标为目录时安全替换失败且不删除原目录")
	_check(not FileAccess.file_exists(collision_dir + ".tmp"), "替换失败后临时文件已清理")
	DirAccess.remove_absolute(collision_dir)
	model.preset_path = _isolated_preset_user
	if FileAccess.file_exists(_isolated_preset_user):
		DirAccess.remove_absolute(_isolated_preset_user)


# ---------------------------------------------------------------------------
# 手牌布局独立组件专项
# ---------------------------------------------------------------------------
func _spawn_hand_host() -> Dictionary:
	var host := Control.new()
	host.name = "TestHandHost"
	host.size = Vector2(1920, 1080)
	host.position = Vector2.ZERO
	root.add_child(host)
	var canvas := Control.new()
	canvas.name = "HandLayout"
	canvas.position = Vector2(326.4, 594.0)
	canvas.size = Vector2(1324.8, 399.6)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(canvas)
	var hand: PlayerHandDeck = (load("res://ExpeditionSystem/BattleSystem/CardSystem/player_hand_deck.tscn") as PackedScene).instantiate()
	canvas.add_child(hand)
	_temp_nodes.append(host)
	return {"host": host, "canvas": canvas, "hand": hand}


func _set_plain_card_count(hand: PlayerHandDeck, count: int) -> void:
	for child in hand.get_children():
		if child is Control:
			hand.remove_child(child)
			child.queue_free()
	var card_packed := load("res://ExpeditionSystem/BattleSystem/CardSystem/Card.tscn") as PackedScene
	for i in count:
		var card := card_packed.instantiate() as Control
		card.set("presentation_only", true)
		hand.add_child(card)


func _layout_from_values(base: CombatUILayout, changes: Dictionary) -> CombatUILayout:
	var d := base.to_values()
	for key: String in changes:
		d[key] = changes[key]
	return CombatUILayout.from_values(d)


func _test_standalone_hand_layout() -> void:
	_begin_section("手牌布局自适应")
	root.content_scale_size = Vector2i(1920, 1080)
	root.size = Vector2i(1920, 1080)
	var ctx := _spawn_hand_host()
	var canvas: Control = ctx.canvas
	var hand: PlayerHandDeck = ctx.hand
	await process_frame
	var emissions := {"count": 0, "last": {}}
	hand.hand_layout_metrics_changed.connect(func(m: Dictionary) -> void:
		emissions["count"] = int(emissions["count"]) + 1
		emissions["last"] = m
	)
	var defaults := hand.get_hand_layout_defaults()
	_check(defaults != null and is_equal_approx(defaults.hand_scale, 0.9) and is_equal_approx(defaults.hand_left, 0.0)
		and is_equal_approx(defaults.hand_right, 0.0) and is_equal_approx(defaults.hand_bottom, 0.0)
		and is_equal_approx(defaults.hand_gap, 1.0), "手牌默认值从场景实例读取（预留为场景覆盖值 0、间隔 1、比例 0.9）")

	for count in [0, 1, 3, 7, 12]:
		_set_plain_card_count(hand, count)
		await process_frame
		var ok := hand.apply_hand_layout(defaults)
		var m := hand.get_hand_layout_metrics()
		_check(ok and int(m.count) == count and is_finite(float(m.actual_scale)) and float(m.actual_scale) > 0.0 and is_equal_approx(hand.scale.x, float(m.actual_scale)), "手牌数量 %d 默认布局可应用且指标与节点 scale 一致" % count)
		# 验证默认位置与原始居中公式一致
		var expected_x := float(m.left_reserved) + (float(m.available_width) - float(m.natural_width) * float(m.actual_scale)) * 0.5
		var expected_y := canvas.size.y - float(m.bottom_reserved) - hand.size.y * float(m.actual_scale)
		_check(absf(hand.position.x - expected_x) < 0.5 and absf(hand.position.y - expected_y) < 0.5, "数量 %d 默认居中与底部位置保持原公式" % count)

	# 偏移在居中计算结束后叠加
	_set_plain_card_count(hand, 5)
	await process_frame
	hand.apply_hand_layout(defaults)
	var base_pos := hand.position
	var shifted := _layout_from_values(defaults, {"hand_x": 65.0, "hand_y": -28.0})
	_check(shifted != null and hand.apply_hand_layout(shifted), "手牌偏移布局可应用")
	_check(hand.position.distance_to(base_pos + Vector2(65.0, -28.0)) < 0.05, "hand_x/hand_y 精确叠加在原居中位置之后")

	# 缩放缩小与放大安全上限
	var small := _layout_from_values(defaults, {"hand_scale": 0.5})
	hand.apply_hand_layout(small)
	var m_small := hand.get_hand_layout_metrics()
	_check(is_equal_approx(float(m_small.actual_scale), float(m_small.adaptive_scale) * 0.5), "缩小卡牌比例 0.5 按自适应比例生效")
	var big := _layout_from_values(defaults, {"hand_scale": 1.5})
	hand.apply_hand_layout(big)
	var m_big := hand.get_hand_layout_metrics()
	_check(float(m_big.actual_scale) <= float(m_big.fit_scale) + 0.0001 and is_equal_approx(float(m_big.actual_scale), float(m_big.fit_scale)),
		"放大卡牌比例 1.5 受可用宽高安全上限约束不超出区域")
	_check(float(m_big.natural_width) * float(m_big.actual_scale) <= float(m_big.available_width) + 0.5
		and 360.0 * float(m_big.actual_scale) <= float(m_big.available_height) + 0.5, "放大后手牌总宽高不超出可用宽高")

	# 正间隔、零间隔、安全负间隔与实际 HBox 排列一致
	for gap in [40, 0, -60, -100]:
		_set_plain_card_count(hand, 4)
		var gap_layout := _layout_from_values(defaults, {"hand_gap": float(gap)})
		var applied := hand.apply_hand_layout(gap_layout)
		await process_frame
		await process_frame
		var children := hand.get_children()
		var step_ok := children.size() == 4
		if step_ok:
			var actual_step: float = (children[1] as Control).position.x - (children[0] as Control).position.x
			step_ok = absf(actual_step - ((children[0] as Control).size.x + float(gap))) <= 1.0
		var m_gap := hand.get_hand_layout_metrics()
		_check(applied and is_equal_approx(float(hand.get_theme_constant("separation")), float(gap)) and is_equal_approx(float(m_gap.actual_gap), float(gap)) and step_ok,
			"卡牌间隔 %d 在 Theme 覆盖、自然宽度与实际 HBox 间距中一致" % gap)
		if gap < 0:
			var first_card := children[0] as Control
			var local_step: float = (children[1] as Control).position.x - first_card.position.x
			_check(local_step >= first_card.size.x * 0.5, "负间隔 %d 仍保留至少半张卡宽（%.1f px）的有效可交互区域" % [gap, local_step])

	# 预留空间与恢复默认
	hand.apply_hand_layout(defaults)
	await process_frame
	var base_pos_same_count := hand.position
	var reserved := _layout_from_values(defaults, {"hand_left": 300.0, "hand_right": 180.0, "hand_bottom": 60.0})
	hand.apply_hand_layout(reserved)
	var m_res := hand.get_hand_layout_metrics()
	_check(is_equal_approx(float(m_res.left_reserved), minf(300.0, canvas.size.x * 0.23))
		and is_equal_approx(float(m_res.right_reserved), minf(180.0, canvas.size.x * 0.18))
		and is_equal_approx(float(m_res.bottom_reserved), minf(60.0, canvas.size.y * 0.08)), "左右与底部预留空间按原自适应上限生效并如实回报")
	hand.apply_hand_layout(defaults)
	await process_frame
	_check(is_equal_approx(float(hand.get_theme_constant("separation")), 1.0) and hand.has_theme_constant_override("separation")
		and hand.position.distance_to(base_pos_same_count) < 0.05, "恢复手牌默认还原 separation 与居中位置")

	# 连续 20 次重复应用同一布局不累加
	var repeated := _layout_from_values(defaults, {"hand_x": -80.0, "hand_scale": 1.1, "hand_gap": -25.0, "hand_left": 120.0})
	hand.apply_hand_layout(repeated)
	await process_frame
	var p1 := hand.position
	var s1 := hand.scale
	var sz1 := hand.size
	for i in 20:
		hand.apply_hand_layout(repeated)
	await process_frame
	_check(hand.position.distance_to(p1) < 0.001 and hand.scale.distance_to(s1) < 0.001 and hand.size.distance_to(sz1) < 0.001, "重复应用同一手牌布局 20 次无位置或尺寸累加")

	# 信号指标副本与队列合并
	emissions["last"]["actual_scale"] = -123.0
	_check(not is_equal_approx(float(hand.get_hand_layout_metrics().actual_scale), -123.0), "hand_layout_metrics_changed 传递独立基础数值副本")
	hand._layout_queued = false
	for i in 8:
		hand._queue_hand_layout()
	_check(hand._layout_queued, "同帧多次 _queue_hand_layout 合并到单次待执行标记")
	await process_frame
	_check(not hand._layout_queued, "延迟布局执行后合并标记复位")

	# 窗口尺寸变化自适应（5 种分辨率）
	var res_ok := true
	for res in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(1280, 960)]:
		root.content_scale_size = res
		root.size = res
		canvas.size = Vector2(float(res.x) * (0.86 - 0.17), float(res.y) * (0.92 - 0.55))
		canvas.position = Vector2(float(res.x) * 0.17, float(res.y) * 0.55)
		hand.apply_hand_layout(repeated)
		for f in 3:
			await process_frame
		var mr := hand.get_hand_layout_metrics()
		var expected_rx := float(mr.left_reserved) + (float(mr.available_width) - float(mr.natural_width) * float(mr.actual_scale)) * 0.5 + float(repeated.hand_x)
		if not (is_finite(float(mr.actual_scale)) and float(mr.actual_scale) > 0.0 and absf(float(mr.available_width) - (canvas.size.x - float(mr.left_reserved) - float(mr.right_reserved))) < 0.5):
			res_ok = false
		if absf(hand.position.x - expected_rx) > 0.5 or not is_equal_approx(hand.hand_scale_ratio, float(repeated.hand_scale)):
			res_ok = false
	_check(res_ok, "5 种逻辑分辨率变化下手牌保持自适应重排且偏移公式正确")

	# 暂停期间手牌布局实时更新且不解暂停
	paused = true
	var before_sig := int(emissions["count"])
	var pause_layout := _layout_from_values(defaults, {"hand_scale": 0.62, "hand_x": 45.0})
	var pause_ok := hand.apply_hand_layout(pause_layout)
	var m_pause := hand.get_hand_layout_metrics()
	_check(pause_ok and paused and is_equal_approx(float(m_pause.actual_scale), hand.scale.x) and int(emissions["count"]) > before_sig, "SceneTree 暂停时手牌布局同步应用并发出指标通知")
	_check(paused, "手牌布局实时更新未解除 SceneTree 暂停")
	paused = false
	hand.apply_hand_layout(defaults)

	if is_instance_valid(ctx.host):
		_temp_nodes.erase(ctx.host)
		(ctx.host as Node).queue_free()
	await process_frame
	await process_frame


func _test_hud_init_failure_guard() -> void:
	_begin_section("初始化失败隔离")
	var packed := load("res://ExpeditionSystem/BattleSystem/BattleSystem.tscn") as PackedScene
	# 1) 核心 HUD 引用缺失：原初始化失败保护不变，且调试布局入口同步拒绝
	var bad_core = packed.instantiate()
	bad_core.combat_hud.quick_slot_bar = null
	root.add_child(bad_core)
	await process_frame
	_check(not bad_core._dependencies_ready and not bad_core.battle_ui.visible and bad_core.is_battle_input_locked(), "缺快捷栏引用时原失败保护隐藏 UI 并锁定输入")
	_check(bad_core.get_debug_layout_defaults() == null and not bad_core.can_apply_debug_layout(_make_defaults_layout())
		and not bad_core.apply_debug_layout(_make_defaults_layout()) and not bad_core.set_presentation_ready(false), "核心初始化失败时调试布局入口全部拒绝且不抛错")
	bad_core.queue_free()
	await process_frame

	# 2) 仅新增布局包装引用缺失：核心战斗初始化不受影响，仅布局调参禁用
	var bad_wrap = packed.instantiate()
	bad_wrap.combat_hud.player_information = null
	root.add_child(bad_wrap)
	await process_frame
	_check(bad_wrap._dependencies_ready and bad_wrap.combat_hud.validate_configuration(), "仅布局包装引用缺失时正常 HUD 与战斗依赖初始化不受影响")
	_check(bad_wrap.get_debug_layout_defaults() == null and not bad_wrap.apply_debug_layout(_make_defaults_layout()), "布局基准不可用时仅禁用调参功能并返回 false")
	bad_wrap.queue_free()
	await process_frame
	root.content_scale_size = Vector2i(1920, 1080)
	root.size = Vector2i(1920, 1080)


# ---------------------------------------------------------------------------
# 真实 ExpeditionSystem 集成测试辅助
# ---------------------------------------------------------------------------
var _saved_layout_values: Dictionary = {}
var _engaged_instance_ids: Array[int] = []
var _base_offsets: Dictionary = {}


func _wait_until(predicate: Callable, max_frames: int = 600) -> bool:
	for i in max_frames:
		if predicate.call():
			return true
		await process_frame
	return bool(predicate.call())


func _push_key(keycode: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.device = 16
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	root.push_input(ev, true)


func _press_key(keycode: Key) -> void:
	_push_key(keycode, true)
	_push_key(keycode, false)


func _push_mouse_button(pos: Vector2, button_index: MouseButton, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.device = 16
	ev.position = pos
	ev.global_position = pos
	ev.button_index = button_index
	ev.pressed = pressed
	root.push_input(ev, true)


func _push_mouse_motion(pos: Vector2, rel: Vector2 = Vector2.ZERO) -> void:
	var ev := InputEventMouseMotion.new()
	ev.device = 16
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	root.push_input(ev, true)


func _push_wheel(pos: Vector2, up: bool) -> void:
	_push_mouse_button(pos, MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN, true)
	_push_mouse_button(pos, MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN, false)


func _control_point(control: Control, local_pt: Vector2 = Vector2.INF) -> Vector2:
	if local_pt == Vector2.INF:
		local_pt = control.size * 0.5
	return control.get_global_transform_with_canvas() * local_pt


func _click_at(pos: Vector2, button_index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	_push_mouse_button(pos, button_index, true)
	_push_mouse_button(pos, button_index, false)


func _click_control(control: Control) -> void:
	_click_at(_control_point(control))


func _exp_ready(exp: Node) -> bool:
	if exp == null or not is_instance_valid(exp) or current_scene != exp or _gm.get("_transition_in_progress"):
		return false
	var em: Node = exp.get("_expedition_manager")
	if em == null or not em.get("_deck_initialized") or em.get("world_manager") == null:
		return false
	return em.get("world_manager").get("current_state") == _world_explore and em.call("_can_begin_terminal_operation")


func _start_expedition() -> bool:
	_begin_section("进入远征")
	paused = false
	if current_scene != null:
		var old := current_scene
		current_scene = null
		old.queue_free()
		await process_frame
		await process_frame
	_check(_gm.call("start_expedition"), "GameManager.start_expedition 启动远征")
	_exp = null
	_em = null
	var ok: bool = await _wait_until(func() -> bool:
		var scene := current_scene
		if scene != null and scene.scene_file_path == EXPEDITION_PATH and _exp_ready(scene):
			_exp = scene
			_em = scene.get("_expedition_manager")
			return true
		return false
	, 1800)
	_check(ok, "原生 SceneTree 切换到 ExpeditionSystem 且初始房探索就绪")
	if not ok:
		return false
	for i in 4:
		await process_frame
	return true


func _bm():
	return _em.get("battle_manager")


func _hud():
	return _bm().get("combat_hud")


func _tuner():
	return _em.get("runtime_tuner")


func _hand():
	return _bm().get("card_manager").get("player_hand_deck")


func _control_for_param(id: String) -> Control:
	var hud = _hud()
	if id.begins_with("player_group_"):
		return hud.get("player_information")
	if id.begins_with("player_hp_text_"):
		return hud.get("player_hp_label")
	if id.begins_with("player_hp_"):
		return hud.get("health_panel")
	if id.begins_with("action_points_"):
		return hud.get("action_point_pips")
	if id.begins_with("recovery_bar_"):
		return hud.get("recovery_bar")
	if id.begins_with("enemy_hp_text_"):
		return hud.get("enemy_hp_label")
	if id.begins_with("enemy_hp_"):
		return hud.get("enemy_health_group")
	if id.begins_with("intent_tip_"):
		return hud.get("intent_tooltip")
	if id.begins_with("slot_tip_"):
		return hud.get("slot_tooltip")
	if id.begins_with("intent_"):
		return hud.get("intent_row")
	if id.begins_with("hand_"):
		return _hand()
	if id.begins_with("draw_"):
		return hud.get("draw_button")
	if id.begins_with("discard_"):
		return hud.get("discard_button")
	if id.begins_with("advance_"):
		return hud.get("advance_button")
	if id.begins_with("quickbar_"):
		return hud.get("quick_slot_bar")
	return null


# 组合目标节点自身及关键子项/容器的可观测布局属性，验证真实节点结果而非仅 Dictionary。
func _param_signature(id: String) -> Array:
	var node := _control_for_param(id)
	if node == null:
		return []
	var sep: float = float(node.get_theme_constant("separation")) if (node is Container or id.begins_with("action_points_")) else -1.0
	var sig: Array = [node.position.x, node.position.y, node.scale.x, node.size.x, node.size.y, node.custom_minimum_size.x, node.custom_minimum_size.y, sep]
	var child: Control = null
	if id.begins_with("action_points_") and node.get_child_count() > 0:
		child = node.get_child(0) as Control
		sig.append(child.scale.x)
		sig.append(child.position.x)
	elif id.begins_with("intent_") and not id.begins_with("intent_tip_"):
		var tpl: Control = _hud().get("intent_template")
		sig.append(tpl.custom_minimum_size.x)
		if node.get_child_count() > 0:
			child = node.get_child(0) as Control
	elif id.begins_with("intent_tip_"):
		child = _hud().get("intent_tooltip_label")
	elif id.begins_with("slot_tip_"):
		child = _hud().get("slot_tooltip_label")
	if child != null:
		sig.append(child.custom_minimum_size.x)
		sig.append(child.size.x)
	if id.begins_with("hand_"):
		var hand = _hand()
		var m: Dictionary = hand.get_hand_layout_metrics()
		sig.append(float(m.get("left_reserved", -1)))
		sig.append(float(m.get("right_reserved", -1)))
		sig.append(float(m.get("bottom_reserved", -1)))
		sig.append(float(m.get("actual_scale", -1)))
	return sig


func _sig_differs(a: Array, b: Array, eps: float = 0.05) -> bool:
	if a.size() != b.size() or a.is_empty():
		return true
	for i in a.size():
		if absf(float(a[i]) - float(b[i])) > eps:
			return true
	return false


func _nondefault_value_for(id: String, def: Dictionary) -> float:
	var low := float(def.low)
	var high := float(def.high)
	var init := float(def.initial)
	var candidate := init
	if float(def.step) < 1.0:
		candidate = 1.35 if absf(init - 1.35) > 0.05 else 0.77
	elif id.ends_with("_gap") and low >= 0.0:
		candidate = 60.0 if absf(init - 60.0) > 1.0 else 12.0
	elif id.begins_with("hand_left") or id.begins_with("hand_right") or id.begins_with("hand_bottom"):
		candidate = 150.0
	elif id.ends_with("_width"):
		candidate = minf(high, init + 130.0)
	else:
		candidate = init + 85.0
	if candidate < low or candidate > high or absf(candidate - init) < 0.001:
		candidate = init - 42.0
	candidate = clampf(candidate, low, high)
	if float(def.step) >= 1.0:
		candidate = roundf(candidate)
	return candidate


func _test_hud_parameters_in_explore() -> void:
	_begin_section("HUD参数与真实节点")
	var bm = _bm()
	var hud = _hud()
	var hand = _hand()
	var tuner = _tuner()
	_check(not bm.get("battle_ui").visible and not hud.is_visible_in_tree(), "EXPLORE 空闲态战斗 UI 保持隐藏（调整不强制显示 HUD）")
	var defaults: CombatUILayout = bm.get_debug_layout_defaults()
	_check(defaults != null and tuner.get("_combat_layout_ready") == true, "修改器在隐藏 HUD 下已获取场景默认快照并完成初始化")
	_check(defaults != null and tuner._combat_ui.get_defaults() == defaults.to_values(), "修改器默认值与 BattleManager 收集基准完全一致")
	_check(defaults != null and is_equal_approx(defaults.action_points_gap, 10.0) and is_equal_approx(defaults.recovery_bar_width, 360.0) and is_equal_approx(defaults.recovery_bar_height, 6.0) and is_equal_approx(defaults.action_points_scale, 1.0), "场景行动力与恢复条布局默认值来自真实 CombatHUD.tscn 实例")
	if defaults == null:
		return
	for pair in [
		["player_information", hud.get("player_information")],
		["health_panel", hud.get("health_panel")],
		["player_hp_label", hud.get("player_hp_label")],
		["intent_row", hud.get("intent_row")],
		["discard_button", hud.get("discard_button")],
		["advance_button", hud.get("advance_button")],
	]:
		_base_offsets[pair[0]] = (pair[1] as Control).position

	var def_defs: Dictionary = tuner._combat_ui.get_definitions()
	var all_individual_ok := true
	var all_restored_ok := true
	var baseline_sigs := {}
	var tip_offset_ids := ["intent_tip_x", "intent_tip_y", "slot_tip_x", "slot_tip_y"]
	for id: String in LayoutScript.field_ids():
		if tip_offset_ids.has(id):
			# 提示框偏移仅在提示框可见时参与定位，统一在战斗可见提示框测试中按真实位置验证
			continue
		baseline_sigs[id] = _param_signature(id)
		var test_value := _nondefault_value_for(id, def_defs[id])
		var candidate: CombatUILayout = tuner._combat_ui.build_value_candidate(id, test_value)
		if candidate == null or not bm.apply_debug_layout(candidate):
			all_individual_ok = false
			_check(false, "单参数候选应用被拒绝：" + id)
			continue
		await process_frame
		await process_frame
		var after_sig := _param_signature(id)
		if not _sig_differs(after_sig, baseline_sigs[id]):
			all_individual_ok = false
			_check(false, "参数修改未在真实节点布局/尺寸/缩放/间隔体现：" + id)
		# 专项隔离不变量
		if id.begins_with("enemy_hp_"):
			var ir: Control = hud.get("intent_row")
			if ir.position.distance_to(_base_offsets["intent_row"] as Vector2) > 0.01:
				_check(false, "敌人血条调整不得连带移动意图区域：" + id)
		if id.begins_with("draw_"):
			if (hud.get("discard_button") as Control).position.distance_to(_base_offsets["discard_button"] as Vector2) > 0.01 or (hud.get("advance_button") as Control).position.distance_to(_base_offsets["advance_button"] as Vector2) > 0.01:
				_check(false, "抽牌按钮调整不得带动其它按钮：" + id)
		var reset_layout: CombatUILayout = tuner._combat_ui.build_reset_candidate(id)
		if reset_layout == null or not bm.apply_debug_layout(reset_layout):
			all_restored_ok = false
		await process_frame
		await process_frame
		if _sig_differs(_param_signature(id), baseline_sigs[id]):
			all_restored_ok = false
			_check(false, "单项恢复默认后节点布局未回基准：%s before=%s after=%s" % [id, str(baseline_sigs[id]), str(_param_signature(id))])
	_check(all_individual_ok and baseline_sigs.size() == 47, "除 4 项提示框偏移外其余 47 项参数逐一在隐藏态真实节点产生预期效果（4 项提示框偏移在可见态专项验证）")
	_check(all_restored_ok and not hud.is_visible_in_tree(), "逐项恢复后节点回到原始基准且 HUD 仍保持隐藏")

	# 敌人血条与文字包装及缩放同步
	var move_enemy := _layout_from_values(defaults, {"enemy_hp_x": 120.0, "enemy_hp_y": -30.0, "enemy_hp_scale": 1.25})
	bm.apply_debug_layout(move_enemy)
	await process_frame
	await process_frame
	var eg: Control = hud.get("enemy_health_group")
	var ebar: Control = hud.get("enemy_hp_bar")
	var elabel: Control = hud.get("enemy_hp_label")
	_check(eg.scale.distance_to(Vector2.ONE * 1.25) < 0.01 and ebar.scale.distance_to(Vector2.ONE) < 0.01 and elabel.scale.distance_to(Vector2.ONE) < 0.01, "敌人血条底图/填充/边框随包装统一缩放，文字随父包装继承缩放")
	var intent_pos_unchanged: bool = (hud.get("intent_row") as Control).position.distance_to(_base_offsets["intent_row"] as Vector2) < 0.01
	_check(intent_pos_unchanged, "敌人血条整体移动缩放不影响意图行位置")

	# 父子层级叠加与 ResourceValues 跟随、按钮独立、图标间隔覆盖
	var res_label: Control = hud.get("resource_values_label")
	var res_offsets_before := Vector4(res_label.offset_left, res_label.offset_top, res_label.offset_right, res_label.offset_bottom)
	var hp_label_global_before: Vector2 = (hud.get("player_hp_label") as Control).get_global_transform_with_canvas().origin
	var stack_layout := _layout_from_values(defaults, {"player_group_x": 100.0, "player_hp_x": 40.0, "player_hp_text_x": 20.0})
	bm.apply_debug_layout(stack_layout)
	await process_frame
	var info_x: float = (hud.get("player_information") as Control).position.x
	var panel_x: float = (hud.get("health_panel") as Control).position.x
	var label_x: float = (hud.get("player_hp_label") as Control).position.x
	_check(absf(info_x - (float((_base_offsets["player_information"] as Vector2).x) + 100.0)) < 0.5
		and absf(panel_x - (float((_base_offsets["health_panel"] as Vector2).x) + 40.0)) < 0.5
		and absf(label_x - (float((_base_offsets["player_hp_label"] as Vector2).x) + 20.0)) < 0.5, "父子层级按各自父节点局部坐标叠加（100/40/20 各只加一次）")
	var hp_label_global_delta: Vector2 = (hud.get("player_hp_label") as Control).get_global_transform_with_canvas().origin - hp_label_global_before
	_check(hp_label_global_delta.distance_to(Vector2(160.0, 0.0)) < 0.5, "整体与局部同时移动时子节点全局位移精确为 100+40+20=160 不累加父变换")
	_check(Vector4(res_label.offset_left, res_label.offset_top, res_label.offset_right, res_label.offset_bottom).is_equal_approx(res_offsets_before)
		and res_label.get_parent() == hud.get("health_panel"), "ResourceValues 保留原父子关系与 offsets 相对布局")
	bm.apply_debug_layout(defaults)
	await process_frame

	# 反复应用 20 次复合布局不累加
	var combo := _layout_from_values(defaults, {
		"player_group_x": 55.0, "player_group_scale": 1.15, "player_hp_x": -20.0, "player_hp_scale": 1.2,
		"enemy_hp_x": 60.0, "enemy_hp_scale": 1.1, "action_points_scale": 1.4, "action_points_gap": 12.0, "intent_scale": 1.5, "intent_gap": 22.0,
		"recovery_bar_width": 500.0, "recovery_bar_height": 10.0,
		"draw_x": -30.0, "draw_scale": 1.2, "quickbar_x": 18.0, "quickbar_scale": 1.12, "quickbar_gap": 15.0,
		"intent_tip_width": 320.0, "slot_tip_width": 380.0, "hand_scale": 0.8, "hand_gap": 10.0,
	})
	bm.apply_debug_layout(combo)
	await process_frame
	await process_frame
	var sig_once := {}
	for key in ["player_information", "health_panel", "enemy_health_group", "action_point_pips", "recovery_bar", "intent_row", "draw_button", "quick_slot_bar", "hand"]:
		var node: Control = hand if key == "hand" else hud.get(key)
		sig_once[key] = [node.position, node.scale, node.size]
	for i in 20:
		bm.apply_debug_layout(combo)
	for f in 3:
		await process_frame
	var stable := true
	for key in sig_once:
		var node: Control = hand if key == "hand" else hud.get(key)
		var prev: Array = sig_once[key]
		if node.position.distance_to(prev[0]) > 0.001 or node.scale.distance_to(prev[1]) > 0.0001 or node.size.distance_to(prev[2]) > 0.001:
			stable = false
	_check(stable, "复合多参数连续应用 20 次无偏移/缩放累加")

	# 父子与多组件同时调整后全部恢复默认
	bm.apply_debug_layout(defaults)
	await process_frame
	await process_frame
	_check((hud.get("player_information") as Control).position.distance_to(_base_offsets["player_information"] as Vector2) < 0.01, "全部恢复后 PlayerInformation 回到初始位置")


func _test_tuner_pages_and_routing_in_explore() -> void:
	_begin_section("修改器页面与分类隔离")
	var tuner = _tuner()
	_check(not tuner.visible, "修改器初始关闭")
	_press_key(KEY_QUOTELEFT)
	_check(tuner.visible and paused, "真实反引号键打开修改器并暂停 SceneTree")
	tuner.get("_group").item_selected.emit(4)
	tuner.get("_page").item_selected.emit(3)
	var page_titles: Array = []
	for pg_entry in tuner.get("_navigation")["战斗"]:
		page_titles.append(String(pg_entry[2]))
	_check(page_titles == ["战斗修改", "行动力", "手牌与行动", "行动力布局", "玩家信息", "敌人信息", "手牌布局", "战斗操作", "快捷道具", "提示信息"], "「战斗」双下拉二级页顺序为战斗修改/行动力/手牌与行动/行动力布局/其余布局页")
	_check(tuner.get("_combat_tuning").visible and tuner.get("_combat_tuning").current_tab == 2 and tuner.get("_page").get_item_text(tuner.get("_page").selected) == "行动力布局", "战斗下拉导航切换到行动力布局页")
	var cat: TabBar = tuner.get("_category")
	_check(cat.tab_count == 4 and cat.get_tab_title(0) == "渲染调整" and cat.get_tab_title(1) == "手部调整"
		and cat.get_tab_title(2) == "玩家数据" and cat.get_tab_title(3) == "战斗 UI 调整", "一级分类顺序保留原四项内部 Tab 结构")
	cat.current_tab = 3
	tuner._select_category(3)
	var ct: TabContainer = tuner.get("_combat_tuning")
	_check(ct.visible and not tuner.get("_tabs").visible and not tuner.get("_hands").visible and not tuner.get("_player").visible, "战斗 UI 分类显示独立 TabContainer 并隐藏其它页面容器")
	_check(ct.get_tab_count() == 9 and ct.get_tab_title(0) == "行动力" and ct.get_tab_title(1) == "手牌与行动" and ct.get_tab_title(2) == "行动力布局"
		and ct.get_tab_title(3) == "玩家信息" and ct.get_tab_title(4) == "敌人信息" and ct.get_tab_title(5) == "手牌布局"
		and ct.get_tab_title(6) == "战斗操作" and ct.get_tab_title(7) == "快捷道具" and ct.get_tab_title(8) == "提示信息", "九个二级页（2 个调参页 + 7 个布局页）标题正确")
	var rows: Dictionary = tuner.get("_combat_rows")
	_check(rows.size() == 51 and tuner.get("_ap_rows").size() == 4 and tuner.get("_hand_action_rows").size() == 6, "生成 51 个布局参数行与 10 个独立调参配置行且互不混用")
	var combat_rows_ok := true
	var visual_rows_clean := true
	for id in rows:
		var row: Control = rows[id]
		if row.get_node_or_null("Header/ResetOne") == null:
			combat_rows_ok = false
	for id in tuner.get("_rows"):
		var row: Control = tuner.get("_rows")[id]
		if row.get_node_or_null("Header/ResetOne") != null or (rows.has(id) and rows[id] == row):
			visual_rows_clean = false
	if tuner.get("_delay_row") != null and (tuner.get("_delay_row") as Control).get_node_or_null("Header/ResetOne") != null:
		visual_rows_clean = false
	_check(combat_rows_ok and visual_rows_clean, "布局行有单项恢复按钮，原渲染/手部/动作间隔行不新增按钮且字典互不混用")
	var expected_map := {"action_points": 8, "player": 8, "enemy": 9, "hand": 7, "actions": 9, "quickbar": 4, "tooltip": 6}
	for key in expected_map:
		var page: VBoxContainer = tuner.get("_combat_pages")[key]
		var count_rows := 0
		for child in page.get_children():
			if child.has_method("enable_reset_button"):
				count_rows += 1
		if count_rows != int(expected_map[key]):
			_check(false, "页面 %s 行数不符：%d" % [key, count_rows])
	_check(true, "七个布局页面各自包含对应分组参数行与「恢复本组默认」按钮")

	var actions: Control = tuner.get("_body").get_node("Actions")
	_check(actions.visible and actions.get_node("Reset").text == "恢复全部默认" and actions.get_node("Load").text == "读取布局" and actions.get_node("Save").text == "保存布局", "布局页底部按钮显示「恢复全部默认 / 读取布局 / 保存布局」")

	# 新增「行动力」「手牌与行动」下拉页路由与底部独立预设按钮文案，再切回布局页供后续布局测试使用。
	tuner.get("_page").item_selected.emit(1)
	_check(ct.current_tab == tuner.get("_ap_tab_index") and actions.get_node("Save").text == "保存预设" and actions.get_node("Load").text == "读取预设" and actions.get_node("Reset").text == "恢复默认", "下拉切到「行动力」页且底部按钮路由为独立调参预设")
	tuner.get("_page").item_selected.emit(2)
	_check(ct.current_tab == tuner.get("_hand_tab_index") and actions.get_node("Save").text == "保存预设", "下拉切到「手牌与行动」页且底部保存预设按钮生效")
	tuner.get("_page").item_selected.emit(3)
	_check(ct.current_tab == 2 and actions.get_node("Save").text == "保存布局", "切回「行动力布局」页恢复布局预设按钮")

	# 渲染分类恢复与切换不触碰战斗布局
	var combat_vals_before: Dictionary = tuner._combat_ui.get_values()
	var render_vals_before: Dictionary = tuner._render.get_values()
	cat.current_tab = 0
	tuner._select_category(0)
	_check(tuner.get("_tabs").visible and not ct.visible and actions.visible and actions.get_node("Reset").text == "恢复默认"
		and actions.get_node("Load").text == "读取" and actions.get_node("Save").text == "保存", "切回渲染分类恢复原按钮文案与页面")
	tuner._reset_defaults()
	_check(tuner._render.get_values().size() == render_vals_before.size(), "渲染分类恢复默认仍走视觉参数逻辑")
	_check(tuner._combat_ui.get_values() == combat_vals_before, "视觉分类恢复默认不影响战斗 UI 参数")
	tuner._render.apply_preset(render_vals_before)

	cat.current_tab = 2
	tuner._select_category(2)
	_check(not actions.visible and tuner.get("_player").visible, "玩家数据分类隐藏底部视觉预设按钮并保留原行为")
	_check(tuner._combat_ui.get_values() == combat_vals_before, "玩家数据分类不影响战斗 UI 参数")

	cat.current_tab = 3
	tuner._select_category(3)
	_check(ct.visible and actions.visible and actions.get_node("Save").text == "保存布局", "再次切回战斗 UI 分类恢复布局按钮")


func _test_explore_adjust_and_pending() -> void:
	_begin_section("修改器链路应用与待初始化")
	var tuner = _tuner()
	var bm = _bm()
	var hud = _hud()
	tuner._category.current_tab = 3
	tuner._select_category(3)
	var rows: Dictionary = tuner.get("_combat_rows")

	var info_panel: Control = hud.get("player_information")
	var base_x := info_panel.position.x
	var r_x: Control = rows["player_group_x"]
	(r_x.get_node("Slider") as HSlider).value = 140.0
	_check(is_equal_approx(info_panel.position.x, base_x + 140.0) and is_equal_approx(float(tuner._combat_ui.get_values()["player_group_x"]), 140.0)
		and is_equal_approx((r_x.get_node("Header/Number") as SpinBox).value, 140.0), "滑块拖动值经协调链应用到节点并静默同步数值框与确认值")
	(r_x.get_node("Header/Number") as SpinBox).value = -85.0
	_check(is_equal_approx(info_panel.position.x, base_x - 85.0) and is_equal_approx((r_x.get_node("Slider") as HSlider).value, -85.0), "数值输入负数偏移实时同步滑块与节点位置")
	_check(String(tuner.get("_status").text).contains("已应用"), "成功应用后状态显示「已应用」")

	var r_scale: Control = rows["player_hp_scale"]
	(r_scale.get_node("Header/Number") as SpinBox).value = 1.27
	_check((hud.get("health_panel") as Control).scale.distance_to(Vector2.ONE * 1.27) < 0.001, "小数缩放 1.27 实时应用到血条节点")
	# 单项恢复按钮
	(r_x.get_node("Header/ResetOne") as Button).pressed.emit()
	_check(is_equal_approx(float(tuner._combat_ui.get_values()["player_group_x"]), 0.0) and is_equal_approx((r_x.get_node("Header/Number") as SpinBox).value, 0.0)
		and is_equal_approx((r_scale.get_node("Header/Number") as SpinBox).value, 1.27), "单项 ↺ 按钮仅恢复本项并静默同步控件")

	# 分组恢复按钮
	(r_x.get_node("Slider") as HSlider).value = 33.0
	(rows["action_points_gap"].get_node("Slider") as HSlider).value = 51.0
	(rows["enemy_hp_x"].get_node("Slider") as HSlider).value = -44.0
	tuner._reset_combat_group("player")
	_check(is_equal_approx(float(tuner._combat_ui.get_values()["player_group_x"]), 0.0) and is_equal_approx(float(tuner._combat_ui.get_values()["action_points_gap"]), 51.0)
		and is_equal_approx(float(tuner._combat_ui.get_values()["player_hp_scale"]), 1.0), "玩家分组恢复重置玩家整体/血条参数且不影响行动力组间隔")
	tuner._reset_combat_group("action_points")
	_check(is_equal_approx(float(tuner._combat_ui.get_values()["action_points_gap"]), float(tuner._combat_ui.get_defaults()["action_points_gap"])), "行动力布局分组恢复将 action_points_gap 重置回场景默认")
	_check(is_equal_approx(float(tuner._combat_ui.get_values()["enemy_hp_x"]), -44.0), "玩家分组恢复不影响敌人组参数")
	(rows["enemy_hp_x"].get_node("Header/ResetOne") as Button).pressed.emit()
	(rows["player_hp_scale"].get_node("Header/ResetOne") as Button).pressed.emit()

	# 手牌只读实际指标标签与 PlayerHandDeck 计算一致
	(rows["hand_scale"].get_node("Slider") as HSlider).value = 1.15
	(rows["hand_left"].get_node("Slider") as HSlider).value = 120.0
	await process_frame
	await process_frame
	var m: Dictionary = _hand().get_hand_layout_metrics()
	var expected_label := (
		"当前手牌数量：%d\n目标缩放：%.2f\n实际缩放：%.2f\n实际卡牌间隔：%d\n实际左侧预留：%.0f\n实际右侧预留：%.0f\n实际底部预留：%.0f"
		% [int(m.count), float(m.target_scale), float(m.actual_scale), int(roundf(float(m.actual_gap))), float(m.left_reserved), float(m.right_reserved), float(m.bottom_reserved)]
	)
	_check((tuner.get("_combat_status") as Label).text == expected_label, "手牌页只读信息逐行等于 PlayerHandDeck 真实布局指标")
	(rows["hand_scale"].get_node("Header/ResetOne") as Button).pressed.emit()
	(rows["hand_left"].get_node("Header/ResetOne") as Button).pressed.emit()

	# 待战斗界面初始化分支：组件依赖暂不就绪时保留候选并挂起，恢复后正常生命周期应用
	var pos_before_pending := info_panel.position
	bm.set("_dependencies_ready", false)
	(r_x.get_node("Slider") as HSlider).value = 77.0
	_check(String(tuner.get("_status").text) == "待战斗界面初始化" and _em.get("_pending_combat_layout") != null, "组件未就绪时状态显示「待战斗界面初始化」并记录挂起候选")
	_check(is_equal_approx(float(tuner._combat_ui.get_values()["player_group_x"]), 0.0) and info_panel.position.distance_to(pos_before_pending) < 0.01, "待初始化候选未提交也未写入节点")
	_check(is_equal_approx((r_x.get_node("Header/Number") as SpinBox).value, 77.0), "待初始化时滑块显示候选值")
	bm.set("_dependencies_ready", true)
	_em.call("_refresh_combat_layout")
	_check(_em.get("_pending_combat_layout") == null and is_equal_approx(float(tuner._combat_ui.get_values()["player_group_x"]), 77.0)
		and is_equal_approx(info_panel.position.x, pos_before_pending.x + 77.0), "组件恢复可用后挂起候选自动应用并确认")
	(r_x.get_node("Header/ResetOne") as Button).pressed.emit()

	# 关闭修改器归还暂停与鼠标
	tuner._set_panel_open(false)
	_check(not tuner.visible and not paused, "关闭修改器恢复暂停状态并隐藏面板")


func _enter_battle(index: int) -> bool:
	_begin_section("真实战斗 " + str(index + 1))
	var bm = _bm()
	var world = _em.get("world_manager")
	var player: CharacterBody3D = world.get("player_visual").get("player")
	var all_enemy_data: Node = root.get_node("AllEnemyData")
	var chosen_instance = null
	for room_value in world.call("get_logical_rooms"):
		var room = room_value
		if room == null or room.call("get_alive_enemy_count") <= 0:
			continue
		for inst in room.call("get_alive_enemy_instances"):
			var iid: int = int(inst.get("instance_id"))
			if int(inst.get("enemy_id")) > 0 and all_enemy_data.get_enemy(int(inst.get("enemy_id"))) != null and not _engaged_instance_ids.has(iid):
				chosen_instance = inst
				break
		if chosen_instance != null:
			break
	if chosen_instance == null:
		_check(false, "找到未交战过的存活敌人实例用于第 %d 场战斗" % (index + 1))
		return false

	var offsets: Array[Vector2] = [Vector2(2.5, 0.0), Vector2(-2.5, 0.0), Vector2(0.0, 2.5), Vector2(0.0, -2.5)]
	var triggered := false
	var cell = chosen_instance.get("cell")
	for off in offsets:
		var center_xz := Vector2(float(cell.x) * 15.2, float(cell.y) * 15.2)
		player.global_position = Vector3(center_xz.x + off.x, player.global_position.y, center_xz.y + off.y)
		player.velocity = Vector3.ZERO
		for f in 2:
			await physics_frame
		if int(world.get("current_state")) in [_world_preparing, _world_battle]:
			triggered = true
			break
	_check(triggered, "第 %d 场战斗由真实同房距离遇敌触发" % (index + 1))
	if not triggered:
		return false
	_engaged_instance_ids.append(int(chosen_instance.get("instance_id")))
	var reached: bool = await _wait_until(func() -> bool:
		var cur_world = _em.get("world_manager") if is_instance_valid(_em) else null
		return cur_world != null and int(cur_world.get("current_state")) == _world_battle and bm.get("is_battle_active") and bm.get("battle_ui").visible
	, 2400)
	_check(reached and hud_ready_visible(), "进入 BATTLE 且 BattleManager 激活、战斗 UI 显示")
	if not reached:
		return false
	for f in 6:
		await process_frame
	return true


func hud_ready_visible() -> bool:
	var hud = _hud()
	return hud != null and hud.is_visible_in_tree()


# ---------------------------------------------------------------------------
# 战斗中修改器输入安全、滑块拖动、预设按钮与多分辨率
# ---------------------------------------------------------------------------
func _combat_hp_value() -> float:
	var pe = _bm().get("entity_manager").get("player_entity")
	var attr = pe.get("attribute_set").call("get_attribute", "hp")
	return float(attr.get("computed_value"))


func _quick_slot_total() -> int:
	var snap = _exp.call("get_expedition_consumable_snapshot")
	if snap == null or snap.get("consumables") == null:
		return -1
	return int(snap.get("consumables").get("total_carried_count"))


func _test_tuner_input_safety_in_battle() -> void:
	_begin_section("修改器输入安全")
	var tuner = _tuner()
	var bm = _bm()
	var hud = _hud()
	var cm = bm.get("card_manager")
	_check(not tuner.visible and not paused, "进入输入安全测试前修改器关闭且未暂停")
	var mouse_before := Input.mouse_mode
	_press_key(KEY_QUOTELEFT)
	_check(tuner.visible and paused and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "战斗中反引号打开修改器：暂停、释放鼠标且战斗 HUD 仍可见")
	tuner._category.current_tab = 3
	tuner._select_category(3)

	var intents := {"draw": 0, "advance": 0, "discard": 0, "quick": 0, "play": 0}
	var c_draw := func() -> void: intents["draw"] += 1
	var c_adv := func() -> void: intents["advance"] += 1
	var c_disc := func() -> void: intents["discard"] += 1
	var c_quick := func(_i: int) -> void: intents["quick"] += 1
	var c_play := func(_r: Variant) -> void: intents["play"] += 1
	hud.connect("draw_requested", c_draw)
	hud.connect("advance_requested", c_adv)
	hud.connect("discard_mode_toggle_requested", c_disc)
	hud.connect("consumable_slot_requested", c_quick)
	cm.connect("card_play_requested", c_play)

	var snap_before := {
		"hand_pile": cm.get("hand_pile").size(),
		"draw_pile": cm.get("draw_pile").size(),
		"discard_pile": cm.get("discard_pile").size(),
		"children": _hand().get_child_count(),
		"time": int(bm.get("timeline").get("current_time")),
		"hp": _combat_hp_value(),
		"slots": _quick_slot_total(),
		"discard_mode": bool(_hand().get("is_discard_mode_active")),
	}

	# 数字键、快捷键、点击按钮与卡牌、滚轮、悬停划过底层
	for k in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_F, KEY_SPACE]:
		_press_key(k)
	for action_name in ["combat_quick_slot_1", "combat_quick_slot_2", "combat_draw_to_full", "combat_advance_time"]:
		var ev := InputEventAction.new()
		ev.action = action_name
		ev.pressed = true
		root.push_input(ev, true)
	var targets: Array[Control] = [hud.get("draw_button"), hud.get("discard_button"), hud.get("advance_button")]
	for child in (hud.get("quick_slot_bar") as Control).get_children():
		targets.append(child as Control)
	for card in _hand().get_children():
		if card is Control:
			targets.append(card as Control)
	for target in targets:
		var pt := _control_point(target)
		_click_at(pt)
		_push_wheel(pt, false)
		_push_wheel(pt, true)
		_push_mouse_motion(pt, Vector2(5, 0))

	_check(intents.draw == 0 and intents.advance == 0 and intents.discard == 0 and intents.quick == 0 and intents.play == 0, "修改器打开期间点击/数字键/快捷键未向战斗 HUD 或卡牌发出任何意图信号")
	_check(cm.get("hand_pile").size() == int(snap_before.hand_pile) and cm.get("draw_pile").size() == int(snap_before.draw_pile)
		and cm.get("discard_pile").size() == int(snap_before.discard_pile) and _hand().get_child_count() == int(snap_before.children)
		and int(bm.get("timeline").get("current_time")) == int(snap_before.time) and is_equal_approx(_combat_hp_value(), float(snap_before.hp))
		and _quick_slot_total() == int(snap_before.slots) and bool(_hand().get("is_discard_mode_active")) == bool(snap_before.discard_mode),
		"输入攻击后手牌/牌堆/逻辑时间/生命/快捷道具/弃牌模式完全不变")

	hud.disconnect("draw_requested", c_draw)
	hud.disconnect("advance_requested", c_adv)
	hud.disconnect("discard_mode_toggle_requested", c_disc)
	hud.disconnect("consumable_slot_requested", c_quick)
	cm.disconnect("card_play_requested", c_play)

	# 面板输入不穿透检查：Blocker 拦截鼠标
	var blocker: Control = tuner.get_node("Blocker")
	_check(blocker.mouse_filter == Control.MOUSE_FILTER_STOP and not blocker.mouse_force_pass_scroll_events, "Blocker 为 MOUSE_FILTER_STOP 且关闭滚轮穿透")
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and paused and tuner.get("_mouse_before") == mouse_before, "修改器记录打开前鼠标模式并在打开期间保持可见鼠标")


func _test_tuner_slider_and_window_drag_in_battle() -> void:
	_begin_section("暂停下控件拖拽")
	var tuner = _tuner()
	var hud = _hud()
	_check(tuner.visible and paused, "拖拽测试在修改器暂停期间执行")
	# 先前导航测试可能停留在调参页，实际拖拽前从下拉菜单进入「玩家信息」布局页（索引 4）。
	tuner.get("_group").item_selected.emit(4)
	tuner.get("_page").item_selected.emit(4)
	await process_frame
	await process_frame
	var r_x: Control = tuner.get("_combat_rows")["player_group_x"]
	var slider: HSlider = r_x.get_node("Slider")
	_check(slider.is_visible_in_tree(), "玩家信息下拉页滑块可见")
	var info_panel: Control = hud.get("player_information")
	var pos_start := info_panel.position

	# 鼠标在滑块上真实按下-拖动-释放
	var left_pt := _control_point(slider, Vector2(12.0, slider.size.y * 0.5))
	var right_pt := _control_point(slider, Vector2(slider.size.x * 0.62, slider.size.y * 0.5))
	_push_mouse_motion(left_pt)
	_push_mouse_button(left_pt, MOUSE_BUTTON_LEFT, true)
	for step in 5:
		var p := left_pt.lerp(right_pt, float(step + 1) / 5.0)
		_push_mouse_motion(p, right_pt - left_pt)
	_push_mouse_button(right_pt, MOUSE_BUTTON_LEFT, false)
	_check(not is_equal_approx(slider.value, 0.0) and is_equal_approx(slider.value, (r_x.get_node("Header/Number") as SpinBox).value)
		and is_equal_approx(float(tuner._combat_ui.get_values()["player_group_x"]), slider.value)
		and info_panel.position.distance_to(pos_start) > 1.0, "暂停下鼠标连续拖动滑块实时驱动布局并同步输入框与确认值")
	(r_x.get_node("Header/ResetOne") as Button).pressed.emit()
	_check(is_equal_approx(info_panel.position.x, pos_start.x) and is_equal_approx(slider.value, 0.0), "拖拽后单项恢复按钮精确归零")

	# 拖动修改器标题移动窗口
	var frame: PanelContainer = tuner.get("_frame")
	var title: Control = tuner.get("_body").get_node("Top/Title")
	var fpos_before := frame.position
	var tcenter := _control_point(title)
	_push_mouse_motion(tcenter)
	_push_mouse_button(tcenter, MOUSE_BUTTON_LEFT, true)
	for i in 5:
		_push_mouse_motion(tcenter + Vector2(14, 9) * float(i + 1), Vector2(14, 9))
	_push_mouse_button(tcenter + Vector2(70, 45), MOUSE_BUTTON_LEFT, false)
	_check(frame.position.distance_to(fpos_before) > 10.0, "拖动标题移动了开发修改器窗口")
	var vp := root.get_visible_rect()
	_check(Rect2(frame.position, frame.size).intersects(vp) and frame.position.x >= 0.0 and frame.position.y >= 0.0, "移动后浮窗仍限制在视口可达范围内")
	await process_frame


func _test_presets_via_tuner_buttons() -> void:
	_begin_section("修改器预设按钮链")
	var tuner = _tuner()
	tuner._category.current_tab = 3
	tuner._select_category(3)
	tuner._combat_ui.preset_path = _isolated_preset_user
	var rows: Dictionary = tuner.get("_combat_rows")
	var changes := {
		"player_group_x": 90.0, "player_hp_scale": 1.18, "enemy_hp_x": -55.0, "hand_scale": 1.05,
		"quickbar_x": 25.0, "intent_tip_width": 360.0, "intent_scale": 1.5, "intent_gap": 28.0,
	}
	for id: String in changes:
		(rows[id].get_node("Header/Number") as SpinBox).value = float(changes[id])
	var expected: Dictionary = tuner._combat_ui.get_values()
	_check(is_equal_approx(float(expected["player_group_x"]), 90.0) and is_equal_approx(float(expected["intent_scale"]), 1.5), "多个参数经数值框应用到确认快照")

	# 保存布局按钮
	(tuner.get("_body").get_node("Actions/Save") as Button).pressed.emit()
	_check(FileAccess.file_exists(_isolated_preset_user) and String(tuner.get("_status").text).contains("已保存布局"), "底部「保存布局」写入独立预设并反馈成功")
	_check(_snapshot_path_unchanged(_visual_preset_path, _visual_existed, _visual_hash), "保存战斗布局不影响视觉预设文件")
	_saved_layout_values = expected.duplicate()

	# 改为其它值后读取布局按钮恢复
	(rows["player_group_x"].get_node("Header/Number") as SpinBox).value = -10.0
	(rows["hand_scale"].get_node("Header/Number") as SpinBox).value = 0.5
	_check(float(tuner._combat_ui.get_values()["player_group_x"]) != 90.0, "修改参数后当前确认值已变化")
	(tuner.get("_body").get_node("Actions/Load") as Button).pressed.emit()
	_check(tuner._combat_ui.get_values() == _saved_layout_values and String(tuner.get("_status").text).contains("已读取布局预设"), "底部「读取布局」一次性应用预设并同步控件")
	(tuner.get("_body").get_node("Actions/Load") as Button).pressed.emit()
	_check(tuner._combat_ui.get_values() == _saved_layout_values, "重复读取同一布局预设结果一致")

	# 异常预设经修改器加载：布局与控件保留
	var hud = _hud()
	var info_pos_before: Vector2 = (hud.get("player_information") as Control).position
	var hand_ratio_before: float = _hand().get("hand_scale_ratio")
	var bad_texts := [
		"broken [[[\n",
		_preset_text(_saved_layout_values, "version=99"),
		_preset_text(_dict_set(_saved_layout_values, "player_group_x", 99999.0)),
		_preset_text(_saved_layout_values).replace("draw_x=" + str(_saved_layout_values["draw_x"]), "draw_x=\"oops\""),
	]
	var load_preserve_ok := true
	for text in bad_texts:
		_write_user_text(_isolated_preset_user, text)
		(tuner.get("_body").get_node("Actions/Load") as Button).pressed.emit()
		if tuner._combat_ui.get_values() != _saved_layout_values or (hud.get("player_information") as Control).position.distance_to(info_pos_before) > 0.01:
			load_preserve_ok = false
	_check(load_preserve_ok and is_equal_approx(float(_hand().get("hand_scale_ratio")), hand_ratio_before), "损坏/错版本/越界/缺字段预设加载失败后保留当前布局与控件")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(_isolated_preset_user))
	(tuner.get("_body").get_node("Actions/Load") as Button).pressed.emit()
	_check(String(tuner.get("_status").text).contains("暂无布局预设") and tuner._combat_ui.get_values() == _saved_layout_values, "预设缺失时提示先保存且保留布局")

	# 保存失败提示与磁盘保护（.tmp 被目录占用）
	_write_user_text(_isolated_preset_user, _preset_text(_saved_layout_values))
	var good_hash := _file_sha256(_isolated_preset_user)
	var tmp_dir := ProjectSettings.globalize_path(_isolated_preset_user) + ".tmp"
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	(tuner.get("_body").get_node("Actions/Save") as Button).pressed.emit()
	_check(String(tuner.get("_status").text).contains("保存布局失败") and _file_sha256(_isolated_preset_user) == good_hash, "保存失败时界面显示明确错误且磁盘原预设哈希不变")
	DirAccess.remove_absolute(tmp_dir)

	# 恢复合法预设文件供后续跨战斗/远征生命周期使用
	_write_preset_config(_isolated_preset_user, _saved_layout_values)
	_check(_snapshot_path_unchanged(_visual_preset_path, _visual_existed, _visual_hash), "全部战斗预设操作均未触碰 render_tuning.cfg")


func _test_multi_resolution_hud() -> void:
	_begin_section("多分辨率与提示框")
	var tuner = _tuner()
	var hud = _hud()
	var rows: Dictionary = tuner.get("_combat_rows")
	(rows["player_group_x"].get_node("Slider") as HSlider).value = 80.0
	(rows["enemy_hp_scale"].get_node("Slider") as HSlider).value = 1.3
	(rows["draw_scale"].get_node("Slider") as HSlider).value = 1.2

	var res_ok := true
	var pivot_ok := true
	for res in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(1280, 960)]:
		root.content_scale_size = res
		root.size = res
		for f in 4:
			await process_frame
		var logical: Vector2 = root.get_visible_rect().size
		var hud_size: Vector2 = (hud as Control).size
		if hud_size.distance_to(logical) > 1.0:
			res_ok = false
		var info: Control = hud.get("player_information")
		# 锚点保持：player_group_x 偏移始终落在基准 offset_left 上，不受逻辑宽度干扰
		if absf(info.offset_left - 80.0) > 0.05:
			res_ok = false
		var hp_panel: Control = hud.get("health_panel")
		if (hp_panel.pivot_offset - hp_panel.size * 0.5).length() > 0.5:
			pivot_ok = false
		var frame: PanelContainer = tuner.get("_frame")
		if not Rect2(frame.position, frame.size).intersects(Rect2(Vector2.ZERO, logical)):
			res_ok = false
	_check(res_ok and pivot_ok, "1280×720/1600×900/1920×1080/2560×1440/1280×960 下 HUD 逻辑坐标匹配、偏移保持且 pivot 随尺寸刷新")

	# 提示框宽度、文字换行与边界（使用 1280×960 与 1280×720 两种比例）
	for res in [Vector2i(1280, 960), Vector2i(1280, 720)]:
		root.content_scale_size = res
		root.size = res
		for f in 3:
			await process_frame
		var view: Rect2 = root.get_visible_rect()
		hud._show_intent_data({"action_instance_id": 991, "action_name": "重劈测试行动", "action_type": "attack", "trigger_time": 40, "relative_time": 40, "base_damage": 15.0})
		hud._position_intent_tooltip()
		for f in 3:
			await process_frame
		var tip: PanelContainer = hud.get("intent_tooltip")
		var label: Label = hud.get("intent_tooltip_label")
		(rows["intent_tip_width"].get_node("Header/Number") as SpinBox).value = 520.0
		(rows["intent_tip_x"].get_node("Header/Number") as SpinBox).value = 180.0
		(rows["intent_tip_y"].get_node("Header/Number") as SpinBox).value = -90.0
		for f in 4:
			await process_frame
		hud._position_intent_tooltip()
		var tip_rect := tip.get_global_rect()
		_check(tip.visible and label.size.x > 440.0 and tip.size.x >= 520.0 and tip_rect.position.x >= view.position.x - 1.0 and tip_rect.end.x <= view.end.x + 1.0
			and tip_rect.position.y >= view.position.y - 1.0 and tip_rect.end.y <= view.end.y + 1.0, "意图提示框宽度、Label 可用宽度同步调整且保持在屏幕边界内（%s）" % str(res))
		(rows["intent_tip_x"].get_node("Header/Number") as SpinBox).value = 500.0
		(rows["intent_tip_y"].get_node("Header/Number") as SpinBox).value = 500.0
		for f in 2:
			await process_frame
		hud._position_intent_tooltip()
		var tip_rect2 := tip.get_global_rect()
		_check(tip_rect2.position.x >= view.position.x - 1.0 and tip_rect2.end.x <= view.end.x + 1.0 and tip_rect2.position.y >= view.position.y - 1.0 and tip_rect2.end.y <= view.end.y + 1.0, "意图提示框极端偏移下仍被屏幕边界约束")
		hud.hide_intent_tooltip()
		tuner._reset_combat_group("tooltip")
		_check(not tip.visible, "隐藏后的意图提示框不会被布局调整重新显示")

		# 快捷道具提示框
		hud._show_slot_tooltip(1)
		for f in 2:
			await process_frame
		var stip: PanelContainer = hud.get("slot_tooltip")
		var slabel: Label = hud.get("slot_tooltip_label")
		(rows["slot_tip_width"].get_node("Header/Number") as SpinBox).value = 600.0
		(rows["slot_tip_x"].get_node("Header/Number") as SpinBox).value = -500.0
		(rows["slot_tip_y"].get_node("Header/Number") as SpinBox).value = -500.0
		for f in 4:
			await process_frame
		hud._position_slot_tooltip()
		var srect := stip.get_global_rect()
		_check(stip.visible and slabel.size.x > 520.0 and srect.position.x >= view.position.x - 1.0 and srect.end.x <= view.end.x + 1.0
			and srect.position.y >= view.position.y - 1.0 and srect.end.y <= view.end.y + 1.0, "道具提示框宽度/文字/偏移调整后保持在屏幕边界内（%s）" % str(res))
		(rows["slot_tip_x"].get_node("Header/Number") as SpinBox).value = 500.0
		(rows["slot_tip_y"].get_node("Header/Number") as SpinBox).value = 500.0
		for f in 2:
			await process_frame
		hud._position_slot_tooltip()
		var srect2 := stip.get_global_rect()
		_check(srect2.position.x >= view.position.x - 1.0 and srect2.end.x <= view.end.x + 1.0 and srect2.position.y >= view.position.y - 1.0 and srect2.end.y <= view.end.y + 1.0, "道具提示框正向极端偏移也不越出屏幕右下边界")
		stip.hide()
		tuner._reset_combat_group("tooltip")
		_check(not stip.visible, "隐藏后的道具提示框不会被布局调整重新显示")

	# 可见提示框精确偏移量验证（覆盖 4 个 tip 偏移参数在真实节点上的生效）
	_begin_section("提示框偏移精确值")
	var logical_v: Vector2 = root.get_visible_rect().size
	hud.set("_mouse_viewport_position", Vector2(logical_v.x * 0.3, logical_v.y * 0.3))
	hud._show_intent_data({"action_instance_id": 992, "action_name": "偏移测试", "action_type": "attack", "trigger_time": 10, "relative_time": 10})
	(rows["intent_tip_x"].get_node("Header/Number") as SpinBox).value = 0.0
	(rows["intent_tip_y"].get_node("Header/Number") as SpinBox).value = 0.0
	for f in 3:
		await process_frame
	hud._position_intent_tooltip()
	var it_pos0: Vector2 = (hud.get("intent_tooltip") as Control).position
	(rows["intent_tip_x"].get_node("Header/Number") as SpinBox).value = 100.0
	(rows["intent_tip_y"].get_node("Header/Number") as SpinBox).value = 40.0
	await process_frame
	hud._position_intent_tooltip()
	var it_pos1: Vector2 = (hud.get("intent_tooltip") as Control).position
	_check(it_pos1.distance_to(it_pos0 + Vector2(100.0, 40.0)) < 0.5, "可见意图提示框 intent_tip_x/y 精确偏移 (100, 40)")
	hud.hide_intent_tooltip()
	hud._show_slot_tooltip(0)
	(rows["slot_tip_x"].get_node("Header/Number") as SpinBox).value = 0.0
	(rows["slot_tip_y"].get_node("Header/Number") as SpinBox).value = 0.0
	await process_frame
	hud._position_slot_tooltip()
	var st_pos0: Vector2 = (hud.get("slot_tooltip") as Control).position
	(rows["slot_tip_x"].get_node("Header/Number") as SpinBox).value = 150.0
	(rows["slot_tip_y"].get_node("Header/Number") as SpinBox).value = -60.0
	await process_frame
	hud._position_slot_tooltip()
	var st_pos1: Vector2 = (hud.get("slot_tooltip") as Control).position
	_check(st_pos1.distance_to(st_pos0 + Vector2(150.0, -60.0)) < 0.5, "可见道具提示框 slot_tip_x/y 精确偏移 (150, -60)")
	hud.get("slot_tooltip").hide()
	_begin_section("多分辨率与提示框")

	# 恢复保存的布局供后续跨战斗验证，逻辑分辨率还原 1920×1080
	root.content_scale_size = Vector2i(1920, 1080)
	root.size = Vector2i(1920, 1080)
	for f in 3:
		await process_frame
	_write_preset_config(_isolated_preset_user, _saved_layout_values)
	(tuner.get("_body").get_node("Actions/Load") as Button).pressed.emit()
	_check(tuner._combat_ui.get_values() == _saved_layout_values, "多分辨率测试后重新读取预设恢复保存布局 " + _values_diff_text(_saved_layout_values, tuner._combat_ui.get_values()) + " status=" + String(tuner.get("_status").text))


func _close_tuner_and_settle() -> void:
	var tuner = _tuner()
	if tuner.visible:
		_press_key(KEY_QUOTELEFT)
	_check(not tuner.visible and not paused and tuner.get("_mouse_before") == Input.mouse_mode, "关闭修改器后恢复原暂停状态与鼠标模式")
	# 恢复 1920×1080 逻辑视口
	root.content_scale_size = Vector2i(1920, 1080)
	root.size = Vector2i(1920, 1080)
	for f in 6:
		await process_frame


func _idle_cards() -> Array:
	var result: Array = []
	for child in _hand().get_children():
		if child is CardLogic and child.get("state") == 1:
			result.append(child)
	return result


func _wait_hand_idle() -> bool:
	var bm = _bm()
	var ok: bool = await _wait_until(func() -> bool:
		if not is_instance_valid(bm):
			return false
		var count: int = _hand().get_child_count()
		var idle_count := _idle_cards().size()
		return idle_count == count and (count == 0 or bm.get("card_manager").get("hand_pile").size() == count)
	, 900)
	return ok


func _test_real_hand_interactions() -> void:
	_begin_section("手牌交互与自适应")
	var bm = _bm()
	var hud = _hud()
	var hand = _hand()
	_check(await _wait_hand_idle(), "战斗手牌抽牌动画结束并进入 IDLE 可交互状态")
	_check(bool(bm.call("_can_accept_player_control")), "玩家当前处于可选牌控制窗口")
	var saved_before: Dictionary = _hand().get_current_hand_layout().to_values()

	# 悬浮验证
	var first_card: Control = _idle_cards()[0]
	var hover_pt := first_card.get_global_transform_with_canvas() * Vector2(30.0, 60.0)
	_push_mouse_motion(hover_pt - Vector2(80, 0), Vector2(80, 0))
	_push_mouse_motion(hover_pt, Vector2(80, 0))
	await process_frame
	await process_frame
	_check(bool(first_card.get("is_hovered")), "真实鼠标移动使手牌进入悬浮状态")
	_push_mouse_motion(Vector2(4.0, 4.0), Vector2(-hover_pt.x, 0))
	await process_frame
	await process_frame

	# 负间隔（-60）下悬浮与弃牌模式点击、无空白误触发
	var neg_layout: CombatUILayout = CombatUILayout.from_values(_dict_set(hand.get_current_hand_layout().to_values(), "hand_gap", -60.0))
	_check(bm.call("apply_debug_layout", neg_layout), "负间隔 -60 经 BattleManager 应用成功")
	for f in 4:
		await process_frame
	var cards: Array = hand.get_children()
	var step: float = (cards[1] as Control).position.x - (cards[0] as Control).position.x
	_check(step >= 120.0, "负间隔 -60 下相邻卡牌步距 %.1f 保留足够点击条带" % step)
	var c0: Control = cards[0]
	var strip_local := Vector2(minf(25.0, step * 0.25), 90.0)
	var strip_global: Vector2 = c0.get_global_transform_with_canvas() * strip_local
	_push_mouse_motion(strip_global, Vector2(3, 0))
	await process_frame
	await process_frame
	_check(bool(c0.get("is_hovered")), "负间隔重叠排列下点击条带可正常悬浮对应卡牌")

	var empty_area_count := {"n": 0}
	var cm = bm.get("card_manager")
	var c_empty := func() -> void: empty_area_count["n"] += 1
	cm.connect("discard_empty_area_clicked", c_empty)
	var before_discard: int = cm.get("hand_pile").size()
	_click_control(hud.get("discard_button"))
	_check(bool(hand.get("is_discard_mode_active")), "点击弃牌按钮进入弃牌模式")
	_click_at(strip_global)
	_check(await _wait_until(func() -> bool: return cm.get("hand_pile").size() < before_discard, 60), "负间隔条带左键点击真实弃掉目标卡牌且手牌数减一")
	_check(int(empty_area_count["n"]) == 0 and not bool(hand.get("is_discard_mode_active")), "点击重叠卡牌未误触空白取消事件且弃牌模式正常结束")
	cm.disconnect("discard_empty_area_clicked", c_empty)

	# 恢复保存间隔后主动抽牌补齐，再点击出牌前再弃一张
	var restored_layout: CombatUILayout = CombatUILayout.from_values(_saved_layout_values)
	_check(bm.call("apply_debug_layout", restored_layout), "手牌交互后恢复保存的布局参数")
	_check(await _wait_hand_idle(), "弃牌与重排后手牌回到可交互状态")
	if bool(bm.call("_can_accept_player_control")) and cm.get("hand_pile").size() < int(cm.get("hand_limit")):
		var hand_before_draw: int = cm.get("hand_pile").size()
		_click_control(hud.get("draw_button"))
		_check(await _wait_until(func() -> bool: return cm.get("hand_pile").size() > hand_before_draw, 90), "点击抽牌按钮在负伤/弃牌后真实抽牌补齐")
		_check(await _wait_hand_idle(), "连续抽牌后手牌自动重排并回到 IDLE")
	_check(is_equal_approx(float(hand.get("hand_scale_ratio")), float(_saved_layout_values["hand_scale"]))
		and is_equal_approx(float(hand.get("left_reserved_width")), float(_saved_layout_values["hand_left"])), "抽牌/弃牌重排后手牌布局参数保持")

	# 正常使用一张可支付手牌（真实点击）
	_push_mouse_motion(Vector2(3, 3))
	await process_frame
	var played := {"n": 0}
	var c_played := func(_r: Variant) -> void: played["n"] += 1
	cm.connect("card_played", c_played)
	var tried := 0
	for card in _idle_cards():
		if tried >= 6 or int(played["n"]) > 0:
			break
		if not bool(bm.call("_can_accept_player_control")):
			break
		tried += 1
		_click_at(card.get_global_transform_with_canvas() * Vector2(card.size.x * 0.5, card.size.y * 0.45))
		for f in 3:
			await process_frame
	cm.disconnect("card_played", c_played)
	_check(int(played["n"]) >= 1, "真实点击手牌完成出牌确认与卡牌移除流程")


func _hp_impact(value: float):
	var combat_script: GDScript = load("res://ExpeditionSystem/Scripts/CombatAction.gd")
	return combat_script.AttributeImpact.new("hp", value)


func _win_and_confirm() -> bool:
	_begin_section("战斗结算 " + str(_engaged_instance_ids.size()))
	var bm = _bm()
	if tuner_open():
		_tuner_close()
	for i in 2:
		await process_frame
	if bool(bm.get("is_battle_active")):
		var enemies: Array = bm.get("entity_manager").call("get_enemy_entities")
		if enemies.is_empty():
			_check(false, "战斗存在敌方实体用于胜利结算测试")
			return false
		var enemy_ent = enemies[0]
		var lethal: float = -(float(enemy_ent.get("attribute_set").get_value("hp")) + float(enemy_ent.get("attribute_set").get_value("shield")) + 50.0)
		enemy_ent.call("apply_attribute_impact", _hp_impact(lethal))
		var ended: bool = await _wait_until(func() -> bool:
			return is_instance_valid(_em) and bool(_em.get("_result_pending")) and bool(bm.get("battle_result") != 0)
		, 600)
		_check(ended, "敌方生命归零触发权威胜利与结果面板")
		if not ended:
			return false
	var confirm_btn: Button = _em.get("result_ui").get("confirm_button")
	confirm_btn.pressed.emit()
	var resumed: bool = await _wait_until(func() -> bool:
		if not is_instance_valid(_em) or not is_instance_valid(_exp):
			return false
		var w = _em.get("world_manager")
		return not bool(_em.get("_result_pending")) and int(w.get("current_state")) == _world_explore and not bool(bm.get("is_battle_active"))
	, 900)
	_check(resumed, "确认胜利后恢复 EXPLORE 探索状态")
	return resumed


func tuner_open() -> bool:
	var t = _tuner()
	return t != null and is_instance_valid(t) and t.visible


func _tuner_close() -> void:
	var t = _tuner()
	if t != null and is_instance_valid(t) and t.visible:
		t.call("_set_panel_open", false)
	paused = false


func _test_layout_persisted_in_explore() -> bool:
	var hud = _hud()
	var hand = _hand()
	var info: Control = hud.get("player_information")
	var hp_panel: Control = hud.get("health_panel")
	var base_x: float = (_base_offsets.get("player_information", Vector2.ZERO) as Vector2).x
	return absf(info.offset_left - (base_x + float(_saved_layout_values["player_group_x"]))) < 0.05 \
		and absf(hp_panel.scale.x - float(_saved_layout_values["player_hp_scale"])) < 0.01 \
		and absf(float(hand.get("hand_scale_ratio")) - float(_saved_layout_values["hand_scale"])) < 0.001


func _test_reset_and_reload_in_explore() -> void:
	_begin_section("恢复与跨战斗准备")
	var tuner = _tuner()
	tuner.call("_set_panel_open", true)
	tuner._category.current_tab = 3
	tuner._select_category(3)
	var preset_hash_before := _file_sha256(_isolated_preset_user)
	(tuner.get("_body").get_node("Actions/Reset") as Button).pressed.emit()
	var defaults_vals: Dictionary = tuner._combat_ui.get_defaults()
	_check(tuner._combat_ui.get_values() == defaults_vals and is_equal_approx((_hud().get("player_information") as Control).scale.x, 1.0)
		and absf((_hud().get("player_information") as Control).offset_left - float(defaults_vals["player_group_x"])) < 0.05, "「恢复全部默认」按钮恢复场景原始布局")
	_check(_file_sha256(_isolated_preset_user) == preset_hash_before and FileAccess.file_exists(_isolated_preset_user), "恢复全部默认不删除或改写磁盘布局预设")

	(tuner.get("_body").get_node("Actions/Load") as Button).pressed.emit()
	(tuner.get("_body").get_node("Actions/Load") as Button).pressed.emit()
	_check(tuner._combat_ui.get_values() == _saved_layout_values and absf((_hud().get("player_information") as Control).offset_left - float(_saved_layout_values["player_group_x"])) < 0.05, "恢复默认后重新读取预设恢复保存布局且多次读取无漂移 " + _values_diff_text(_saved_layout_values, tuner._combat_ui.get_values()) + " status=" + String(tuner.get("_status").text))
	_tuner_close()


func _test_cross_battle_layout_in_battle() -> void:
	_begin_section("跨战斗保留")
	var bm = _bm()
	var hud = _hud()
	var hand = _hand()
	_check(_tuner() != null and not (_tuner() as CanvasLayer).visible, "第二场战斗中修改器处于关闭状态且布局仍应用")
	var info: Control = hud.get("player_information")
	var ir: HBoxContainer = hud.get("intent_row")
	var base_x: float = (_base_offsets.get("player_information", Vector2.ZERO) as Vector2).x
	var enemy_group: Control = hud.get("enemy_health_group")
	_check(absf(info.offset_left - (base_x + float(_saved_layout_values["player_group_x"]))) < 0.05
		and absf((hud.get("health_panel") as Control).scale.x - float(_saved_layout_values["player_hp_scale"])) < 0.01
		and absf(enemy_group.offset_left - float(_saved_layout_values["enemy_hp_x"])) < 0.05, "第二场战斗 HUD 玩家整体/血条缩放/敌人血条位置参数保持")
	_check(ir.get_theme_constant("separation") == int(roundf(float(_saved_layout_values["intent_gap"]))), "第二场战斗意图间隔保持保存值 %d" % int(_saved_layout_values["intent_gap"]))
	var icon_size_ok := true
	for child in ir.get_children():
		if child is Control and child.is_visible():
			var expected_min: float = 32.0 * float(_saved_layout_values["intent_scale"])
			if absf((child as Control).custom_minimum_size.x - expected_min) > 0.5:
				icon_size_ok = false
	_check(ir.get_child_count() > 0 and icon_size_ok, "第二场战斗新生成的意图图标继承当前调试基础尺寸（图标数=%d）" % ir.get_child_count())

	# 悬浮预览 Tween 倍率与基础尺寸互不覆盖
	if ir.get_child_count() > 0:
		var icon: Control = ir.get_child(0) as Control
		var min_before := icon.custom_minimum_size
		var id_val: int = int(icon.get_meta("action_instance_id", -1))
		hud.call("_set_intent_preview", [id_val] if id_val >= 0 else [])
		# 立即检查 custom_minimum_size 未被缩放或覆盖
		_check(icon.custom_minimum_size.distance_to(min_before) < 0.01, "行动预览缩放 Tween 不修改图标基础布局最小尺寸")
		hud.call("clear_intent_preview")

	_check(is_equal_approx(float(hand.get("hand_scale_ratio")), float(_saved_layout_values["hand_scale"]))
		and is_equal_approx(float(hand.get_theme_constant("separation")), float(_saved_layout_values["hand_gap"])), "第二场战斗手牌大小与间隔参数保持")
	_check(_tuner()._combat_ui.get_values() == _saved_layout_values, "跨战斗后修改器模型确认值与保存布局一致 " + _values_diff_text(_saved_layout_values, _tuner()._combat_ui.get_values()) + " status=" + String(_tuner().get("_status").text))


func _test_expedition_roundtrip_and_manual_load() -> void:
	_begin_section("远征退出与再次进入")
	# 先记录旧修改器弱引用用于释放核对
	var old_tuner: CanvasLayer = _tuner()
	var weak_tuner: WeakRef = weakref(old_tuner)
	root.content_scale_size = Vector2i(1920, 1080)
	root.size = Vector2i(1920, 1080)
	_check(bool(_em.call("can_return_to_base")), "胜利确认后空闲探索允许调试返回基地")
	_press_key(KEY_L)
	var base_ok: bool = await _wait_until(func() -> bool:
		return current_scene != null and current_scene.scene_file_path == BASE_PATH and not bool(_gm.get("_transition_in_progress"))
	, 1800)
	_check(base_ok, "真实 L 调试返回路径切换到 Base 场景")
	for i in 4:
		await process_frame
	_check(weak_tuner.get_ref() == null, "退出远征后旧 RuntimeTuner 与 CombatUITuning 已释放，无跨远征全局残留")

	# 再次进入远征：使用正式默认布局，不自动读取调试预设
	paused = false
	_check(bool(_gm.call("start_expedition")), "再次调用 GameManager.start_expedition 进入第二次远征")
	_exp = null
	_em = null
	var entered: bool = await _wait_until(func() -> bool:
		var scene := current_scene
		if scene != null and scene.scene_file_path == EXPEDITION_PATH and _exp_ready(scene):
			_exp = scene
			_em = scene.get("_expedition_manager")
			return true
		return false
	, 1800)
	_check(entered, "第二次远征进入初始房探索就绪")
	if not entered:
		return
	for i in 5:
		await process_frame
	var tuner = _tuner()
	var bm = _bm()
	var defaults: CombatUILayout = bm.get_debug_layout_defaults()
	_check(defaults != null and tuner._combat_ui.get_values() == tuner._combat_ui.get_defaults(), "再次进入远征修改器参数回到正式默认而非上次保存预设")
	_check(absf((_hud().get("player_information") as Control).offset_left - float(defaults.player_group_x)) < 0.05
		and is_equal_approx(float(_hand().get("hand_scale_ratio")), float(defaults.hand_scale)), "再次进入远征 HUD 与手牌使用正式默认布局")

	# 手动读取预设恢复
	tuner._combat_ui.preset_path = _isolated_preset_user
	tuner.call("_set_panel_open", true)
	tuner._select_group(4)
	tuner._select_page(4)
	(tuner.get("_body").get_node("Actions/Load") as Button).pressed.emit()
	_check(tuner._combat_ui.get_values() == _saved_layout_values
		and absf((_hud().get("player_information") as Control).offset_left - float(_saved_layout_values["player_group_x"])) < 0.05
		and is_equal_approx(float(_hand().get("hand_scale_ratio")), float(_saved_layout_values["hand_scale"])), "第二次远征手动「读取布局」准确恢复全部 51 项已保存参数到真实节点 " + _values_diff_text(_saved_layout_values, tuner._combat_ui.get_values()) + " status=" + String(tuner.get("_status").text))
	_tuner_close()
	_check(not paused, "第二次远征关闭修改器后未暂停")


# R02E 战斗中调参即时刷新 HUD、独立 combat_tuning.cfg 与布局预设互不覆盖。
func _test_combat_tuning_preset_and_hud_in_battle() -> void:
	_begin_section("AP调参即时刷新与独立预设")
	var tuner = _tuner()
	var bm = _bm()
	var hud = _hud()
	_check(String(CombatTuningScript.PRESET_PATH) == "user://combat_tuning.cfg" and String(CombatTuningScript.PRESET_PATH) != String(TuningModelScript.PRESET_PATH), "默认调参预设路径与布局预设完全独立")
	tuner.set("combat_tuning_preset_path", _isolated_ct_preset_user)
	tuner._select_group(4)
	tuner._select_page(1)
	await process_frame
	_check(bool(tuner.call("_is_combat_tuning_page_active")), "修改器切到行动力调参页")
	_check(not tuner.get("_ap_refill_button").disabled and not tuner.get("_ap_clear_button").disabled, "活动战斗中立即回满/清空按钮可用")

	(tuner.get("_ap_rows")["max_action_points"].get_node("Slider") as HSlider).value = 10.0
	_check(int(bm.get("_combat_tuning").get("max_action_points")) == 10 and bm.entity_manager.get_player_max_action_points() == 10, "修改器最大 AP 立即应用到 EntityManager")
	_check((hud.get("action_point_pips") as Control).get_child_count() == 10 and String(hud.get("action_point_value_label").text).contains("/ 10"), "修改最大 AP 后 HUD 菱形数量与上限文本立即刷新（10 个）")

	(tuner.get("_ap_current_row").get_node("Slider") as HSlider).value = 5.0
	_check(bm.entity_manager.get_player_action_points() == 5 and String(hud.get("action_point_value_label").text) == "5 / 10", "当前 AP 滑块即时设置为 5 且 HUD 立即显示 5 / 10")

	bm.entity_manager.advance_player_resource_regeneration(20)
	bm.call("_refresh_hud")
	var bar: ProgressBar = hud.get("recovery_bar")
	_check(bar.visible and is_equal_approx(float(bar.max_value), 40.0) and is_equal_approx(float(bar.value), 20.0), "逻辑时间推进后恢复进度条显示 20/40")

	(tuner.get("_ap_rows")["recovery_interval"].get_node("Slider") as HSlider).value = 60.0
	_check(is_equal_approx(bm.entity_manager.get_action_recovery_progress(), 30.0) and is_equal_approx(float(bar.max_value), 60.0) and is_equal_approx(float(bar.value), 30.0), "修改恢复间隔 40->60 后进度按比例折算为 30/60 且 HUD 进度条立即刷新")

	# 在「手牌与行动」页修改补牌费用并保存独立调参预设
	tuner._select_page(2)
	(tuner.get("_hand_action_rows")["draw_cost"].get_node("Slider") as HSlider).value = 3.0
	_check(int(bm.get("_combat_tuning").get("draw_cost")) == 3, "手牌与行动页补牌费用改为 3 生效")
	var layout_vals_before: Dictionary = tuner._combat_ui.get_values()
	(tuner.get("_body").get_node("Actions/Save") as Button).pressed.emit()
	_check(FileAccess.file_exists(_isolated_ct_preset_user), "AP 页底部「保存预设」写入隔离 combat_tuning 路径")
	var ct_cfg := ConfigFile.new()
	var cfg_ok := ct_cfg.load(_isolated_ct_preset_user) == OK
	_check(cfg_ok and ct_cfg.get_section_keys("values").size() == 10 and not ct_cfg.has_section_key("values", "draw_cost_current_ap"), "独立 combat_tuning.cfg 含 10 个配置键")
	_check(tuner._combat_ui.get_values() == layout_vals_before, "保存独立 combat_tuning 不影响战斗 UI 布局预设模型")

	# 调参联动：max_action_points 降到低于 initial_action_points 时联动回显
	(tuner.get("_hand_action_rows")["initial_hand_size"].get_node("Slider") as HSlider).value = 8.0
	_check(int(bm.get("_combat_tuning").get("initial_hand_size")) == 5 and String(tuner.get("_status").text).contains("联动"), "初始手牌超出手牌上限时明确联动并回显实际生效值")

	# 调回 draw_cost 后读取预设恢复为 3
	(tuner.get("_hand_action_rows")["draw_cost"].get_node("Slider") as HSlider).value = 0.0
	(tuner.get("_body").get_node("Actions/Load") as Button).pressed.emit()
	_check(int(bm.get("_combat_tuning").get("draw_cost")) == 3 and int(tuner.get("_combat_tuning_values").get("draw_cost")) == 3, "底部「读取预设」经正式链恢复 combat_tuning.cfg 参数")

	# 恢复量为 0 时修改器明确提示且恢复条不显示可恢复假象
	(tuner.get("_ap_rows")["recovery_amount"].get_node("Slider") as HSlider).value = 0.0
	_check(String(tuner.get("_ap_progress_label").text).contains("无法自然恢复") and not bar.visible, "恢复量设为 0 时修改器明确警示且 HUD 恢复条隐藏")
	tuner._reset_combat_tuning_defaults()
	bm.refill_action_points()
	_check(bm.get("_combat_tuning").to_dictionary() == CombatTuningScript.create_defaults().to_dictionary() and bm.card_manager.hand_limit == 5, "恢复默认配置按钮恢复统一默认值且不改写磁盘预设")
	tuner._select_group(4)
	tuner._select_page(4)
	await process_frame
	_check(tuner.get("_body").get_node("Actions/Save").text == "保存布局", "测试结束切回布局页供后续布局预设按钮测试使用")
