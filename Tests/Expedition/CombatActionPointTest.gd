## R02 单一行动力（AP）、统一分类/费用、主动行动结算、HUD/恢复条/悬停预览与修改器调参专项回归测试。
## 严格使用 godot_cli.ps1 隔离 user://、PID 独占测试槽与隔离预设路径；启动前与结束前校验默认存档/预设哈希未变。
extends SceneTree

const CombatTuningScript = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatTuning.gd")

const Storage = preload("res://Scripts/SaveManager.gd")
const LoadoutManager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const CONFIG = preload("res://Scripts/NewGame.tres")

const BATTLE_SCENE := "res://ExpeditionSystem/BattleSystem/BattleSystem.tscn"

var _checks = 0
var _failures = 0
var _section = "init"
var _section_stats: Dictionary = {}
var _guarded: Array[Dictionary] = []
var _temp_files: Array[String] = []
var _temp_dirs: Array[String] = []
var _temp_bms: Array[Node] = []

# 真实远征链测试字段
var _storage: Storage
var _player: LoadoutManager
var _slot = ""
var _entry: Node
var _original_manager: Variant
var _gm: Node
var _em_script: GDScript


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
		push_error("[CombatActionPointTest] [" + _section + "] " + label)


func _begin_section(name: String) -> void:
	_section = name
	print("[CombatActionPointTest] 开始 " + name)


func _sha256(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var ctx = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(path))
	return ctx.finish().hex_encode()


func _is_guarded_unchanged(entry: Dictionary) -> bool:
	var path = String(entry.path)
	if not FileAccess.file_exists(path):
		return not bool(entry.existed)
	if not bool(entry.existed):
		return false
	return _sha256(path) == String(entry.hash)


# 验证当前 OS.get_user_data_dir() 位于仓库 .ai/runtime 下（禁止真实玩家环境写入）。
func _user_dir_isolated() -> bool:
	var expected_root = ProjectSettings.globalize_path("res://.ai/runtime/").replace("\\", "/").to_lower()
	var actual = OS.get_user_data_dir().replace("\\", "/").to_lower()
	return actual.begins_with(expected_root.trim_suffix("/") + "/")


func _track_file(path: String) -> String:
	if not _temp_files.has(path):
		_temp_files.append(path)
	return path


func _track_dir(path: String) -> String:
	if not _temp_dirs.has(path):
		_temp_dirs.append(path)
	return path


func _run() -> void:
	_em_script = load("res://ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd") as GDScript
	if not _user_dir_isolated():
		push_error("[CombatActionPointTest] 禁止在非隔离 user:// 环境运行：" + OS.get_user_data_dir())
		quit(1)
		return
	for guard_path in [
		"user://saves/player_profile.json",
		"user://saves/player_profile.json.bak",
		"user://saves/player_cards.json",
		"user://saves/save_meta.cfg",
		"user://debug/combat_ui_tuning.cfg",
		"user://debug/render_tuning.cfg",
		"user://debug/base_render_tuning.cfg",
		"user://movement_tuning.cfg",
		"user://ink_text_tuning.cfg",
		"user://combat_tuning.cfg",
	]:
		_guarded.append({"path": guard_path, "existed": FileAccess.file_exists(guard_path), "hash": _sha256(guard_path)})

	await _test_a_initialization_and_tuning_contract()
	await _test_b_unified_ap_costs()
	await _test_c_natural_recovery()
	await _test_d_active_draw()
	await _test_e_active_discard()
	await _test_f_active_wait()
	await _test_g_hand_limits()
	await _test_h_tuning_backend()
	await _test_i_hover_preview_and_hud()
	await _test_h2_runtime_tuner_integration()

	await _cleanup_all()

	_begin_section("存档与隔离守卫")
	for entry in _guarded:
		_check(_is_guarded_unchanged(entry), "受保护默认存档/预设未变化：" + String(entry.path))
	_check(_entry == null or _entry._manager == _original_manager, "PlayerLoadoutSystem 原 Manager 已恢复")
	_check(current_scene == null or not is_instance_valid(current_scene), "测试场景已释放")
	_check(_user_dir_isolated(), "全程 OS.get_user_data_dir() 位于隔离环境")
	_check(paused == false, "测试结束时 SceneTree 未暂停")

	print("COMBAT_AP_RESULT checks=%d failures=%d" % [_checks, _failures])
	for key: String in _section_stats:
		var pair: Array = _section_stats[key]
		print("COMBAT_AP_SECTION section=%s checks=%d failures=%d" % [key, int(pair[0]), int(pair[1])])
	quit(0 if _failures == 0 else 1)


func _cleanup_all() -> void:
	paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for node in _temp_bms:
		if is_instance_valid(node):
			node.queue_free()
	_temp_bms.clear()
	for f_path in _temp_files:
		var global_path = ProjectSettings.globalize_path(f_path) if f_path.begins_with("user://") else f_path
		if FileAccess.file_exists(global_path):
			DirAccess.remove_absolute(global_path)
	for i in range(_temp_dirs.size() - 1, -1, -1):
		var d_path: String = _temp_dirs[i]
		var global_d = ProjectSettings.globalize_path(d_path) if d_path.begins_with("user://") else d_path
		if DirAccess.dir_exists_absolute(global_d):
			DirAccess.remove_absolute(global_d)
	await process_frame
	await process_frame

	if current_scene != null and is_instance_valid(current_scene):
		var old = current_scene
		current_scene = null
		old.queue_free()
	for i in 5:
		await process_frame
	if _entry != null and _original_manager != null:
		_entry._manager = _original_manager
	if _storage != null:
		_storage.unload_current_save()
		if _slot != "":
			_storage.delete_save(_slot)
		_storage.free()
		_storage = null
		_player = null
	_entry = null
	_gm = null


# ---------------------------------------------------------------------------
# 战斗实例与输入辅助
# ---------------------------------------------------------------------------
func _templates() -> Dictionary:
	return root.get_node("AllCardData").get_cards()


func _make_card_data(id_value: int, category_value: int, cost: int, dmg: int, time_value: int, prio: int = 3) -> CardData:
	var c = CardData.new()
	c.id = id_value
	c.content_key = "test_%d" % id_value
	c.name_key = "card.test_%d.name" % id_value
	c.description_key = "card.test_%d.description" % id_value
	c.name = "测试牌%d" % id_value
	c.description = "测试描述"
	c.category = category_value as CardData.CardType
	c.action_cost = cost
	c.damage = dmg
	c.time_cost = time_value
	c.priority = prio
	var fx_empty: Array[CardEffect] = []
	c.effects = fx_empty
	var tags_empty: Array[StringName] = []
	c.tags = tags_empty
	return c


# 创建独立 BattleSystem 实例并启动战斗；默认清空敌方排期便于精确数学断言（敌方实体本身仍在）。
func _make_bm(
	deck_ids: Array = [],
	tuning: CombatTuningScript = null,
	enemy_id: int = 1001,
	auto_ready: bool = true,
	clear_enemy_schedule: bool = true,
	extra_templates: Dictionary = {},
	player_hp: float = 100.0
) -> Dictionary:
	# 同步清理上一场测试残留实例，确保任意时刻只有一个可交互/可接收键鼠输入的 BattleManager
	while not _temp_bms.is_empty():
		var old_bm: Node = _temp_bms[_temp_bms.size() - 1]
		_temp_bms.remove_at(_temp_bms.size() - 1)
		if is_instance_valid(old_bm):
			if old_bm.get("timeline") != null and old_bm.timeline.is_advancing:
				old_bm.timeline.cancel_advancement()
			if old_bm.is_inside_tree():
				root.remove_child(old_bm)
			old_bm.free()
	var packed = load(BATTLE_SCENE) as PackedScene
	var bm = packed.instantiate()
	root.add_child(bm)
	bm.action_transition_delay = 0.0
	if tuning != null:
		bm.apply_combat_tuning(tuning)
	var ids = deck_ids if not deck_ids.is_empty() else [1004, 1004, 1005, 1005, 1003, 2001, 2002, 1001, 1004, 1005, 1002, 1004]
	var tpls = _templates()
	var deck: Array[CardInstance] = []
	for index in ids.size():
		var cid = int(ids[index])
		var tpl: CardData = extra_templates[cid] if extra_templates.has(cid) else tpls.get(cid, null)
		if tpl == null:
			continue
		deck.append(CardInstance.new(cid, tpl, "aptest_%d_%d_%d" % [OS.get_process_id(), index, cid]))
	var ed = EntityData.new("player", "测试玩家")
	ed.max_hp = maxf(player_hp, 100.0)
	ed.current_hp = ed.max_hp
	var started = bm.start_battle(deck, ed, enemy_id)
	if clear_enemy_schedule and is_instance_valid(bm.timeline):
		bm.timeline.action_line.clear()
		bm.entity_manager.has_enemy_actions = false
	if auto_ready and started:
		bm.set_presentation_ready(true)
	_temp_bms.append(bm)
	return {"bm": bm, "started": started, "deck_instances": deck}


func _free_bm(bm) -> void:
	if is_instance_valid(bm):
		_temp_bms.erase(bm)
		if bm.get("timeline") != null and bm.timeline.is_advancing:
			bm.timeline.cancel_advancement()
		bm.is_battle_active = false
		if bm.get("battle_ui") != null and is_instance_valid(bm.battle_ui):
			bm.battle_ui.visible = false
		if bm.is_inside_tree():
			root.remove_child(bm)
		bm.free()
	await process_frame
	await process_frame


func _wait_until(predicate: Callable, max_frames: int = 600, use_physics: bool = false) -> bool:
	for i in max_frames:
		if predicate.call():
			return true
		if use_physics:
			await physics_frame
		else:
			await process_frame
	return bool(predicate.call())


func _hand_idle(bm) -> bool:
	if not is_instance_valid(bm) or not bm.card_manager or not bm.card_manager.player_hand_deck:
		return false
	var count = 0
	for child in bm.card_manager.player_hand_deck.get_children():
		if child is CardLogic and not child.is_queued_for_deletion():
			count += 1
			if child.state != CardLogic.CardState.IDLE:
				return false
	return count == bm.card_manager.hand_pile.size() and bm._can_accept_player_control()


func _wait_hand_idle(bm, max_frames: int = 900) -> bool:
	return await _wait_until(func() -> bool: return _hand_idle(bm), max_frames)


func _battle_idle(bm) -> bool:
	return is_instance_valid(bm) and bm.is_battle_active and not bm.timeline.is_advancing and not bm.is_battle_input_locked() and bm._active_action == null and not bm.timeline.has_pending_action()


func _await_battle_idle(bm, max_frames: int = 1800) -> bool:
	var ok = await _wait_until(func() -> bool: return _battle_idle(bm), max_frames)
	if not ok and is_instance_valid(bm):
		print("[DIAG _await_battle_idle timeout] active=", bm.is_battle_active, " time=", bm.timeline.current_time, " is_adv=", bm.timeline.is_advancing, " input_lock=", bm.is_battle_input_locked(), " active_action=", bm._active_action != null, " pending=", bm.timeline.has_pending_action(), " effects=", bm._pending_presentation_effects.size(), " dispatch_open=", bm._presentation_dispatch_open, " victory_exec=", bm._pending_victory_execution_id, " pending_exit=", bm._pending_card_exit != null, " hand=", bm.card_manager.hand_pile.size(), " discard=", bm.card_manager.discard_pile.size(), " line=", bm.timeline.action_line.size())
	return ok


func _push_mouse_motion(pos: Vector2) -> void:
	var ev = InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev, true)


func _click_at_point(pos: Vector2, button_index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var ev = InputEventMouseButton.new()
		ev.position = pos
		ev.global_position = pos
		ev.button_index = button_index
		ev.pressed = down
		root.push_input(ev, true)


func _click_control(ctrl: Control, button_index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	if ctrl == null:
		return
	_click_at_point(ctrl.get_global_rect().get_center(), button_index)


func _click_runtime_card(bm, rc: RuntimeCard, button_index: MouseButton = MOUSE_BUTTON_LEFT) -> bool:
	if not is_instance_valid(bm) or bm.card_manager == null or bm.card_manager.player_hand_deck == null:
		return false
	for child in bm.card_manager.player_hand_deck.get_children():
		if child is CardLogic and child.runtime_card == rc and not child.is_queued_for_deletion():
			_click_at_point((child as Control).get_global_rect().get_center(), button_index)
			return true
	return false


func _find_hand_rc(bm, card_id: int) -> RuntimeCard:
	for rc in bm.card_manager.hand_pile:
		if rc.card_id == card_id:
			return rc
	return null


func _find_card_ui(bm, rc: RuntimeCard) -> CardLogic:
	return bm.card_manager.player_hand_deck.find_card_ui(rc)


func _set_ap(bm, value: int) -> void:
	bm.entity_manager.set_player_action_points(value)


func _ap(bm) -> int:
	return bm.entity_manager.get_player_action_points()


func _prog(bm) -> float:
	return bm.entity_manager.get_action_recovery_progress()


func _press_key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event = InputEventKey.new()
		event.device = 16
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		root.push_input(event, true)


func _bflags(d: Dictionary) -> Dictionary[String, bool]:
	var out: Dictionary[String, bool] = {}
	for k in d:
		out[String(k)] = bool(d[k])
	return out


# ---------------------------------------------------------------------------
# A. 初始化与 CombatTuning 校验/序列化
# ---------------------------------------------------------------------------
func _test_a_initialization_and_tuning_contract():
	_begin_section("A_初始化与配置校验")
	var def = CombatTuningScript.create_defaults()
	_check(def.validate().ok and def.to_dictionary() == {
		"initial_action_points": 5, "max_action_points": 5, "recovery_interval": 40, "recovery_amount": 1,
		"draw_cost": 1, "discard_cost": 0, "wait_cost": 0, "wait_time": 10, "initial_hand_size": 5, "hand_limit": 5,
	}, "CombatTuning 默认十项参数与批准首轮值完全一致")

	var expected_bounds = {
		"initial_action_points": Vector2(0, 30), "max_action_points": Vector2(1, 30), "recovery_interval": Vector2(1, 200), "recovery_amount": Vector2(0, 30),
		"draw_cost": Vector2(0, 30), "discard_cost": Vector2(0, 30), "wait_cost": Vector2(0, 30), "wait_time": Vector2(1, 100),
		"initial_hand_size": Vector2(1, 20), "hand_limit": Vector2(1, 20),
	}
	var ranges_ok = true
	for key: String in expected_bounds:
		var d: Dictionary = CombatTuningScript.PARAM_DEFS[key]
		var b: Vector2 = expected_bounds[key]
		if int(d.low) != int(b.x) or int(d.high) != int(b.y):
			ranges_ok = false
	_check(ranges_ok and CombatTuningScript.get_definitions().size() == 10, "全部 10 项参数范围与修改器范围一致")

	var cl = def.clone()
	cl.max_action_points = 12
	cl.draw_cost = 4
	_check(def.max_action_points == 5 and def.draw_cost == 1, "clone() 返回独立副本，修改副本不影响原对象")
	var defs_a = CombatTuningScript.get_definitions()
	defs_a[0]["low"] = 999
	_check(int(CombatTuningScript.get_definitions()[0]["low"]) == 0, "get_definitions 返回只读独立数据副本")

	# 合法边界与跨字段边界
	var edge = def.to_dictionary()
	edge["initial_action_points"] = 0
	edge["max_action_points"] = 1
	edge["recovery_interval"] = 1
	edge["recovery_amount"] = 30
	edge["draw_cost"] = 0
	edge["discard_cost"] = 30
	edge["wait_cost"] = 30
	edge["wait_time"] = 100
	edge["initial_hand_size"] = 1
	edge["hand_limit"] = 1
	_check(CombatTuningScript.from_dictionary(edge).ok, "合法极值组合（initial=0、max=1、interval=1、amount=30、hand 1/1）通过校验")
	edge["max_action_points"] = 30
	edge["initial_action_points"] = 30
	edge["initial_hand_size"] = 20
	edge["hand_limit"] = 20
	_check(CombatTuningScript.from_dictionary(edge).ok, "合法极值组合（initial=max=30、hand 20/20）通过校验")

	# 非法组合与类型拒绝
	var bad_dicts: Array[Dictionary] = []
	var add_bad = func(mutator: Callable) -> void:
		var d: Dictionary = def.to_dictionary()
		mutator.call(d)
		bad_dicts.append(d)
	add_bad.call(func(d): d["initial_action_points"] = 6) # initial > max(5)
	add_bad.call(func(d): d["max_action_points"] = 0)
	add_bad.call(func(d): d["recovery_interval"] = 0)
	add_bad.call(func(d): d["wait_time"] = 0)
	add_bad.call(func(d): d["draw_cost"] = -1)
	add_bad.call(func(d): d["discard_cost"] = -1)
	add_bad.call(func(d): d["wait_cost"] = -1)
	add_bad.call(func(d): d["initial_hand_size"] = 6) # > hand_limit 5
	add_bad.call(func(d): d["hand_limit"] = 0)
	add_bad.call(func(d): d["hand_limit"] = 21)
	add_bad.call(func(d): d["initial_action_points"] = 31)
	add_bad.call(func(d): d["recovery_interval"] = 201)
	add_bad.call(func(d): d["recovery_amount"] = 31)
	add_bad.call(func(d): d["initial_action_points"] = 1.5)
	add_bad.call(func(d): d["max_action_points"] = 5.0)
	add_bad.call(func(d): d["draw_cost"] = "1")
	add_bad.call(func(d): d["wait_cost"] = true)
	add_bad.call(func(d): d["wait_time"] = NAN)
	add_bad.call(func(d): d["recovery_amount"] = INF)
	add_bad.call(func(d): d["hand_limit"] = 9999999999999999999)
	add_bad.call(func(d): d["extra_key"] = 1)
	var missing_d: Dictionary = def.to_dictionary()
	missing_d.erase("wait_cost")
	bad_dicts.append(missing_d)
	var all_bad_rejected = true
	for bd in bad_dicts:
		var r: Dictionary = CombatTuningScript.from_dictionary(bd)
		if bool(r.ok) or r.tuning != null:
			all_bad_rejected = false
	_check(all_bad_rejected and bad_dicts.size() == 22, "全部 22 类范围/跨字段/严格整数/NaN/Inf/溢出/多缺键非法配置均被整份拒绝且不产候选")
	_check(not CombatTuningScript.from_dictionary("not_dict").ok and not CombatTuningScript.from_dictionary(null).ok, "非字典候选 from_dictionary 拒绝")

	# 默认实战初始化
	var ctx = _make_bm()
	var bm = ctx.bm
	_check(bool(ctx["started"]) and bm.is_battle_active and _ap(bm) == 5 and bm.entity_manager.get_player_max_action_points() == 5, "默认战斗启动 AP 5/5")
	_check(is_zero_approx(_prog(bm)) and bm.card_manager.hand_pile.size() == 5 and bm.card_manager.initial_hand_size == 5 and bm.card_manager.hand_limit == 5, "默认恢复进度 0、起手 5 张、初始与上限默认均为 5")
	await _wait_hand_idle(bm)
	var hud = bm.combat_hud
	_check(hud.get_action_point_pip_states() == [true, true, true, true, true] and hud.action_point_value_label.text == "5 / 5" and not hud.recovery_bar.visible, "默认 HUD 5 个实心菱形、5 / 5 文本、满额隐藏恢复条")
	_check(hud.find_child("StaminaPips", true, false) == null and hud.find_child("ManaPips", true, false) == null and hud.find_child("StaminaDiamond", true, false) == null, "HUD 不再存在 StaminaPips 或 ManaPips 节点")

	var bad_tune = def.clone()
	bad_tune.initial_action_points = 10 # > max 5
	var values_before: Dictionary = bm.get_combat_tuning_snapshot()["values"]
	var res_bad: Dictionary = bm.apply_combat_tuning(bad_tune)
	_check(not res_bad.ok and bm.get_combat_tuning_snapshot()["values"] == values_before, "非法候选 apply_combat_tuning 整份拒绝且不改变当前有效配置")
	await _free_bm(bm)

	# 初始化失败不残留状态：坏玩家数据启动失败后再正常启动成功（单独实例）
	var bm_fail_host = (load(BATTLE_SCENE) as PackedScene).instantiate()
	root.add_child(bm_fail_host)
	bm_fail_host.action_transition_delay = 0.0
	_temp_bms.append(bm_fail_host)
	var bad_ed = EntityData.new("player", "bad")
	bad_ed.custom_properties = {"action_points": 99}
	_check(not bm_fail_host.start_battle(ctx.deck_instances.duplicate(), bad_ed, 1001), "custom_properties 覆盖 action_points 的非法输入被拒绝启动")
	_check(not bm_fail_host.is_battle_active and not bm_fail_host.battle_ui.visible and not bm_fail_host._action_settlement_active, "初始化失败后战斗未激活、UI 隐藏且无结算锁残留")
	_check(not bool(bm_fail_host.entity_manager.get_action_point_snapshot().session_active) and is_zero_approx(bm_fail_host.entity_manager.get_action_recovery_progress()), "初始化失败不残留活动 AP 会话或恢复进度")
	_check(not bm_fail_host.start_battle(ctx.deck_instances.duplicate(), null, 1001), "null EntityData 启动失败")
	var recover_deck: Array[CardInstance] = []
	var prod_tpls = _templates()
	for i in 8:
		recover_deck.append(CardInstance.new(1004, prod_tpls[1004], "recover_%d_%d" % [OS.get_process_id(), i]))
	_check(bm_fail_host.start_battle(recover_deck, EntityData.new("player", "ok"), 1001) and bm_fail_host.is_battle_active and _ap(bm_fail_host) == 5 and bm_fail_host.card_manager.hand_pile.size() == 5, "连续初始化失败后同实例下一次正常启动不受影响，AP 与起手独立重新初始化")
	await _free_bm(bm_fail_host)

	# 初始 AP 小于上限、初始 AP=0、起手小于上限、牌组不足按实际抽取
	var t_low = def.clone()
	t_low.initial_action_points = 2
	t_low.max_action_points = 8
	t_low.initial_hand_size = 3
	t_low.hand_limit = 6
	var c1 = _make_bm([1004, 1004, 1004, 1004, 1004, 1004, 1004, 1004], t_low)
	_check(c1["started"] and _ap(c1.bm) == 2 and c1.bm.entity_manager.get_player_max_action_points() == 8 and c1.bm.card_manager.hand_pile.size() == 3, "初始 AP=2/上限8、起手3/上限6 正确初始化")
	await _free_bm(c1.bm)

	var t_zero = def.clone()
	t_zero.initial_action_points = 0
	t_zero.max_action_points = 5
	var c0 = _make_bm([], t_zero)
	_check(_ap(c0.bm) == 0 and not c0.bm.entity_manager.can_player_afford(1) and c0.bm.entity_manager.can_player_afford(0), "初始 AP=0 时余额为 0、1 费不可支付、0 费可支付")
	await _free_bm(c0.bm)

	var c_small = _make_bm([1004, 1005], def) # 2 张牌组，起手目标 5
	_check(c_small["started"] and c_small.bm.card_manager.hand_pile.size() == 2 and c_small.bm.card_manager.draw_pile.is_empty(), "初始牌组不足时按实际可抽数量发牌（2 张），不自动补造缺失牌")
	await _free_bm(c_small.bm)


# ---------------------------------------------------------------------------
# B. 统一费用（三分类共享同一 AP）
# ---------------------------------------------------------------------------
func _test_b_unified_ap_costs():
	_begin_section("B_统一费用支付")
	var atk = _make_card_data(9101, CardData.CardType.ATTACK, 2, 15, 5)
	var def_c = _make_card_data(9102, CardData.CardType.DEFENSE, 2, 0, 5)
	var util = _make_card_data(9103, CardData.CardType.UTILITY, 1, 0, 5)
	var zero_c = _make_card_data(9104, CardData.CardType.DEFENSE, 0, 0, 5)
	var extra = {9101: atk, 9102: def_c, 9103: util, 9104: zero_c}

	var tuning = CombatTuningScript.create_defaults()
	tuning.initial_action_points = 5
	tuning.max_action_points = 5
	# 攻击(2)、防御(2)、功能(1) 依次支付同一余额，time_cost=5 小于 interval 40 不产生恢复，余额精确递减
	var ctx = _make_bm([9101, 9102, 9103, 9104], tuning, 1001, true, true, extra)
	var bm = ctx.bm
	_check(bm.is_battle_active and _ap(bm) == 5 and bm.card_manager.hand_pile.size() == 4, "含攻击/防御/功能/0费隔离牌的四张牌起手进入同一战斗")
	await _wait_hand_idle(bm)
	var commit_box = {"n": 0}
	bm.player_card_committed.connect(func() -> void: commit_box["n"] = int(commit_box["n"]) + 1)

	_check((RuntimeCard.new(9101, atk)).get_resource_type() == "action_points" and (RuntimeCard.new(9102, def_c)).get_resource_type() == "action_points", "RuntimeCard.get_resource_type 对全部分类统一返回 action_points")
	_check(RuntimeCard.new(9101, atk).create_action("player", "enemy", 0).is_player_attack and not RuntimeCard.new(9102, def_c).create_action("player", "enemy", 0).is_player_attack and not RuntimeCard.new(9103, util).create_action("player", "enemy", 0).is_player_attack, "is_player_attack 只由主分类 ATTACK 决定，与费用无关")

	# 攻击牌支付 2
	var rc_atk = _find_hand_rc(bm, 9101)
	_click_runtime_card(bm, rc_atk, MOUSE_BUTTON_LEFT)
	_check(_ap(bm) == 3, "攻击牌先支付 AP（5-2=3）")
	_check(await _await_battle_idle(bm) and _ap(bm) == 3, "攻击牌结算完成后 AP 仍为 3（耗时 5 未跨恢复间隔）且未卡输入锁")
	await _wait_hand_idle(bm)
	# 防御牌支付 2 -> 1
	_click_runtime_card(bm, _find_hand_rc(bm, 9102), MOUSE_BUTTON_LEFT)
	_check(await _await_battle_idle(bm) and _ap(bm) == 1, "防御牌共用同一 AP 余额支付 2（3-2=1）")
	await _wait_hand_idle(bm)

	# 功能牌费用 1：正好支付到 0（把 AP 设为 1 验证正好到 0）
	_set_ap(bm, 1)
	var discard_before = bm.card_manager.discard_pile.size()
	_click_runtime_card(bm, _find_hand_rc(bm, 9103), MOUSE_BUTTON_LEFT)
	_check(_ap(bm) == 0, "功能牌支付 1 后正好到 0，不出现负数")
	_check(await _await_battle_idle(bm) and int(commit_box["n"]) == 3 and bm.card_manager.discard_pile.size() == discard_before + 1, "三次分类出牌各提交一次并各入一次弃牌堆（committed=%d）" % int(commit_box["n"]))

	# AP=0 时 0 费用牌正常使用
	await _wait_hand_idle(bm)
	_set_ap(bm, 0)
	var rc_zero = _find_hand_rc(bm, 9104)
	_click_runtime_card(bm, rc_zero, MOUSE_BUTTON_LEFT)
	_check(await _await_battle_idle(bm) and _ap(bm) == 0 and not bm.card_manager.hand_pile.has(rc_zero) and bm.card_manager.discard_pile.has(rc_zero), "AP=0 时 0 费用牌正常打出且不产生负 AP")
	await _free_bm(bm)

	# AP 不足拒绝：费用、牌堆、时间、下一击增伤、计数全部不变，卡面恢复 IDLE，其他可支付牌不受禁用
	var ctx2 = _make_bm([1004, 1004, 1001, 2001, 1005], CombatTuningScript.create_defaults())
	var b2 = ctx2.bm
	await _wait_hand_idle(b2)
	# 先打蓄力获得下一击增伤（AP 5-1=4，耗时5）
	var rc_charge = _find_hand_rc(b2, 2001)
	b2._on_card_play_requested(rc_charge)
	await _await_battle_idle(b2)
	await _wait_hand_idle(b2)
	_check(b2._pending_next_attack_buffs.size() == 1 and b2._pending_next_attack_buffs[0].value_modifier == 25.0, "蓄力结算后持有 1 层下一次攻击增伤")

	_set_ap(b2, 1)
	var heavy = _find_hand_rc(b2, 1001) # 重劈费用 2
	var buffs_before = b2._pending_next_attack_buffs.duplicate()
	var hand_before = b2.card_manager.hand_pile.duplicate()
	var discard_before2 = b2.card_manager.discard_pile.size()
	var draw_before = b2.card_manager.draw_pile.size()
	var t_before = b2.timeline.current_time
	var cb2_box = {"n": 0}
	var cb2 = func() -> void: cb2_box["n"] = int(cb2_box["n"]) + 1
	b2.player_card_committed.connect(cb2)
	_click_runtime_card(b2, heavy, MOUSE_BUTTON_LEFT)
	await process_frame
	var heavy_ui = _find_card_ui(b2, heavy)
	_check(b2.card_manager.hand_pile.size() == hand_before.size() and b2.card_manager.discard_pile.size() == discard_before2 and b2.card_manager.draw_pile.size() == draw_before, "AP 不足出牌被拒绝：手牌/弃牌/抽牌堆完全不变")
	_check(_ap(b2) == 1 and b2.timeline.current_time == t_before and b2._pending_next_attack_buffs.size() == buffs_before.size() and int(cb2_box["n"]) == 0, "AP 不足拒绝：不扣 AP、不推进时间、不消耗下一击增伤、不发 player_card_committed")
	_check(heavy_ui != null and heavy_ui.state == CardLogic.CardState.IDLE and not b2.is_battle_input_locked() and heavy_ui.interaction.get("is_enabled") == true, "拒绝后卡面恢复 IDLE 可操作状态、不遗留输入锁")
	_check(b2.combat_hud.get_action_point_preview_text().contains("行动力不足"), "费用不足触发 HUD 短暂明确提示文本")

	# 其他仍可支付的低费牌未被错误禁用，仍可正常打出（快砍 cost 1）
	var quick = _find_hand_rc(b2, 1004)
	_click_runtime_card(b2, quick, MOUSE_BUTTON_LEFT)
	_check(_ap(b2) == 0 and not b2.card_manager.hand_pile.has(quick), "费用不足提示后其他仍可支付的手牌（1费快砍）照常可用并恰好支付至 0")
	await _await_battle_idle(b2)
	b2.player_card_committed.disconnect(cb2)

	# 负费用拒绝且不修改余额
	var neg_afford = b2.entity_manager.can_player_afford(-1)
	var neg_pay = b2.entity_manager.consume_player_resource(-1)
	_check(not neg_afford and not neg_pay.success and neg_pay.paid_amount == 0 and _ap(b2) == 0, "负费用 can_player_afford 与 consume_player_resource 均拒绝且不改余额")

	# 费用 Buff 修正：减费、增费与非负夹紧
	var rc_mod = _find_hand_rc(b2, 1005)
	var base_cost = rc_mod.get_resource_cost()
	rc_mod.add_buff(CardBuff.new("b_cost_down", "resource_cost", CardBuff.ModifierType.ADD, -1.0, -1, -1))
	_check(rc_mod.get_resource_cost() == maxi(0, base_cost - 1), "RuntimeCard 费用 Buff（resource_cost）生效于 get_resource_cost")
	var digit_lbl: Label = _find_card_ui(b2, rc_mod).get("cost_digits").get_node("Digit")
	_check(digit_lbl.text == str(rc_mod.get_resource_cost()) and digit_lbl.get_theme_color("font_color").is_equal_approx(Color(1, 1, 1, 1)), "卡面费用数字显示修正后 AP 费用且保持白色清晰样式")

	# 重复提交同一张牌只生效一次；两个不同请求同帧提交第二张被锁拒绝
	_set_ap(b2, 5)
	await _wait_hand_idle(b2)
	var target = _find_hand_rc(b2, 1004)
	if target == null:
		target = b2.card_manager.hand_pile[0]
	var other: RuntimeCard = null
	for cand in b2.card_manager.hand_pile:
		if cand != target:
			other = cand
			break
	var played_box = {"n": 0}
	var cb_played_count = func(_r) -> void: played_box["n"] = int(played_box["n"]) + 1
	b2.card_manager.card_played.connect(cb_played_count)
	var ap_pre = _ap(b2)
	var prog_pre = _prog(b2)
	var t_pre = b2.timeline.current_time
	# 在第一次出牌提交的同步信号窗口（结算锁持有期间）重入重复提交本张/他张、补牌、弃牌与等待，验证全部被门闩拒绝
	var reenter_box = {"done": false}
	var cb_reenter = func(_r) -> void:
		if bool(reenter_box["done"]):
			return
		reenter_box["done"] = true
		b2._on_card_play_requested(target)
		if other != null:
			b2._on_card_play_requested(other)
		b2.request_draw_to_full()
		if other != null:
			b2.request_discard_card(other)
		b2.request_advance_time()
	b2.card_manager.card_played.connect(cb_reenter, CONNECT_ONE_SHOT)
	b2._on_card_play_requested(target)
	b2.card_manager.card_played.disconnect(cb_played_count)
	_check(bool(reenter_box["done"]), "重入测试回调在首次提交锁内实际触发")
	_check(await _await_battle_idle(b2), "重复提交测试时间轴正常结算完成")
	_check(int(played_box["n"]) == 1 and not b2.card_manager.hand_pile.has(target) and (other == null or b2.card_manager.hand_pile.has(other)), "重入重复提交本张/他张与补弃等请求全部拒绝，仅首次提交生效（played=%d has_target=%s has_other=%s）" % [int(played_box["n"]), str(b2.card_manager.hand_pile.has(target)), str(b2.card_manager.hand_pile.has(other)) if other != null else "null"])
	var pay_info: Dictionary = _em_script.compute_action_recovery(ap_pre - target.get_resource_cost(), b2.entity_manager.get_player_max_action_points(), prog_pre, float(b2.timeline.current_time - t_pre), float(b2._combat_tuning.recovery_interval), b2._combat_tuning.recovery_amount)
	_check(_ap(b2) == int(pay_info.action_points), "重复提交只按单张有效费用扣费一次，无多次扣费")
	await _free_bm(b2)

	# 无限行动力：AP=0 也可进行合法付费行动，实付为 0 且不修改真实余额，关闭后余额原样保留
	var t_noreg = CombatTuningScript.create_defaults()
	t_noreg.recovery_amount = 0 # 隔离自然恢复以便精确核对余额完全不被无限开关改动
	var c_inf = _make_bm([1004, 1004, 1004], t_noreg)
	var b_inf = c_inf.bm
	await _wait_hand_idle(b_inf)
	_set_ap(b_inf, 0)
	b_inf.set_debug_modifiers(_bflags({"action_points": true}))
	_check(b_inf.entity_manager.can_player_afford(5) and _ap(b_inf) == 0, "无限行动力开启时允许超额费用校验且不自动回满余额")
	var pay_res = b_inf.entity_manager.consume_player_resource(3)
	_check(pay_res.success and pay_res.paid_amount == 0 and _ap(b_inf) == 0, "无限行动力 consume 成功但 paid_amount=0 且真实余额不变")
	var rc_free_play = _find_hand_rc(b_inf, 1004)
	b_inf._on_card_play_requested(rc_free_play)
	_check(await _await_battle_idle(b_inf) and _ap(b_inf) == 0 and not b_inf.card_manager.hand_pile.has(rc_free_play), "AP=0 无限行动力下可正常打出 1 费卡且余额仍为 0（实付语义为 0）")
	b_inf.set_debug_modifiers(_bflags({"action_points": false}))
	_check(not b_inf.entity_manager.is_infinite_action_points() and not b_inf.entity_manager.can_player_afford(1) and _ap(b_inf) == 0, "关闭无限行动力后保留真实余额且不遗留费用豁免")
	await _free_bm(b_inf)


# ---------------------------------------------------------------------------
# C. 自然恢复（纯公式、分段一致、算例 6.7、边界、暂停/现实时间、敌方插入、跨场独立）
# ---------------------------------------------------------------------------
func _test_c_natural_recovery():
	_begin_section("C_自然恢复")
	# 纯函数基础算例表（current, max, progress, dt, interval, amount -> ap, progress, restored）
	var pure_cases = [
		[5, 5, 0.0, 0.0, 40.0, 1, 5, 0.0, 0],
		[5, 5, 0.0, 39.0, 40.0, 1, 5, 0.0, 0],   # 满额不积蓄进度
		[3, 5, 10.0, 0.0, 40.0, 1, 3, 10.0, 0],    # 时间推进 0
		[3, 5, 0.0, 39.0, 40.0, 1, 3, 39.0, 0],    # 39 边界
		[3, 5, 0.0, 40.0, 40.0, 1, 4, 0.0, 1],     # 40 边界
		[3, 5, 0.0, 41.0, 40.0, 1, 4, 1.0, 1],     # 41 边界
		[3, 5, 0.0, 80.0, 40.0, 1, 5, 0.0, 2],     # 80 达上限清空进度
		[3, 5, 10.0, 120.0, 40.0, 1, 5, 0.0, 2],   # 120 跨满上限后多余时间丢弃进度
		[0, 5, 0.0, 80.0, 40.0, 1, 2, 0.0, 2],     # 当前为 0 跨两间隔
		[0, 5, 0.0, 120.0, 40.0, 1, 3, 0.0, 3],    # 跨三间隔未满
		[3, 5, 35.0, 5.0, 40.0, 1, 4, 0.0, 1],     # 恰跨过阈值且不满上限后续进度为 0
		[4, 5, 35.0, 20.0, 40.0, 1, 5, 0.0, 1],    # 中途达满，进度清零而非保留余量 15
		[2, 5, 20.0, 30.0, 40.0, 3, 5, 0.0, 3],    # 单次恢复量大于 1 且溢出舍弃
		[2, 8, 0.0, 80.0, 40.0, 3, 8, 0.0, 6],     # 单次恢复量 3，两间隔 +6 恰好到 8 但未满前余量 0
		[1, 8, 10.0, 50.0, 40.0, 2, 3, 20.0, 2],   # 单次恢复量 2 未满保留余量
		[2, 5, 15.0, 100.0, 40.0, 0, 2, 35.0, 0],  # 恢复量为 0 不创造 AP
	]
	var pure_ok = true
	for pc in pure_cases:
		var r = _em_script.compute_action_recovery(int(pc[0]), int(pc[1]), float(pc[2]), float(pc[3]), float(pc[4]), int(pc[5]))
		if int(r.action_points) != int(pc[6]) or absf(float(r.progress) - float(pc[7])) > 0.0001 or int(r.restored) != int(pc[8]):
			pure_ok = false
			push_error("[C] 纯公式不符 input=%s got=%s" % [str(pc), str(r)])
	_check(pure_ok, "16 组纯恢复公式边界/跨多间隔/满额清零/溢出/0量/多量算例全部精确通过")

	# 分段推进与统一推进结果一致（纯函数与真实 EntityManager 双验证）
	var seg_ok = true
	var total_states = [
		[0, 10, 0.0, 7, 1], [2, 9, 15.0, 13, 1], [3, 10, 33.0, 5, 1], [4, 10, 5.0, 7, 2], [1, 6, 50.0, 11, 1],
	]
	for st in total_states:
		var cur = int(st[0]); var mx = int(st[1]); var p0 = float(st[2]); var dt_total = int(st[3]) * 20; var amt = int(st[4])
		var one_shot = _em_script.compute_action_recovery(cur, mx, p0, float(dt_total), 40.0, amt)
		var step_cur = cur
		var step_prog = p0
		# 非均匀分段：7, 13, 5, 25, ... 总和 dt_total
		var chunks = [7, 13, 5, 25, 3, 17, 40, 90]
		var remaining = dt_total
		var ci = 0
		while remaining > 0:
			var step: int = mini(remaining, int(chunks[ci % chunks.size()]))
			remaining -= step
			ci += 1
			var part = _em_script.compute_action_recovery(step_cur, mx, step_prog, float(step), 40.0, amt)
			step_cur = int(part.action_points)
			step_prog = float(part.progress)
		if step_cur != int(one_shot.action_points) or absf(step_prog - float(one_shot.progress)) > 0.0001:
			seg_ok = false
	_check(seg_ok, "非均匀分段推进与一次推进结果完全一致（含满额截断与溢出资况）")

	# 真实 EntityManager.advance_player_resource_regeneration 分段一致性
	var em_probe = _em_script.new()
	# 不入树节点手动装配 CombatEntity 用于纯 AP 单元测试
	var ce = CombatEntity.new()
	var aset = AttributeSet.new()
	ce.add_child(aset)
	ce.attribute_set = aset
	em_probe.player_entity = ce
	em_probe._action_session_active = true
	aset.register_attribute("max_action_points", 10.0)
	aset.register_attribute("action_points", 2.0)
	aset.register_attribute("action_recovery_interval", 40.0)
	aset.register_attribute("action_recovery_amount", 2.0)
	em_probe.advance_player_resource_regeneration(17)
	em_probe.advance_player_resource_regeneration(23)
	em_probe.advance_player_resource_regeneration(40)
	_check(em_probe.get_player_action_points() == 6 and is_equal_approx(em_probe.get_action_recovery_progress(), 0.0), "真实 EntityManager 分段恢复（17+23+40 累计 80 时间跨两间隔，+2×2 到 AP 6 余量 0）")
	# 再验证达上限与溢出舍弃（max 10）
	em_probe.advance_player_resource_regeneration(200)
	_check(em_probe.get_player_action_points() == 10 and is_zero_approx(em_probe.get_action_recovery_progress()), "真实 EntityManager 达上限后溢出舍弃并清空恢复进度（6+10->上限 10）")
	em_probe.clear_player_action_points_state()
	_check(em_probe.get_player_action_points() == 0 and not bool(em_probe.get_action_point_snapshot().session_active), "clear_player_action_points_state 清理余额与会话标记")
	ce.free()
	em_probe.free()

	# 规范 6.7 完整算例（真实 BattleManager + Timeline + 真实结算路径）
	var t_67 = CombatTuningScript.create_defaults()
	t_67.initial_action_points = 5
	t_67.max_action_points = 5
	t_67.initial_hand_size = 4
	t_67.hand_limit = 4
	var c67 = _make_bm([1004, 2001, 1005, 1001], t_67)
	var b67 = c67.bm
	b67.set_debug_modifiers(_bflags({"enemy_invincible": true})) # 6.7 纯 AP 算例隔离敌人血量，避免四张真实伤害牌提前击杀敌人结束战斗
	_check(c67["started"] and _ap(b67) == 5 and is_zero_approx(_prog(b67)), "6.7 算例初始 5/5 进度 0")
	await _wait_hand_idle(b67)
	var steps_67 = [
		[1004, 1, 10, 4, 10.0],  # 快砍
		[2001, 1, 5, 3, 15.0],   # 蓄力
		[1005, 1, 30, 3, 5.0],   # 劈砍
		[1001, 2, 60, 2, 25.0],  # 重劈
	]
	for st in steps_67:
		var rc = _find_hand_rc(b67, int(st[0]))
		_check(rc != null and _click_runtime_card(b67, rc, MOUSE_BUTTON_LEFT), "6.7 点击手牌 ID %d" % int(st[0]))
		_check(await _await_battle_idle(b67), "6.7 行动 ID %d 时间轴结算完成" % int(st[0]))
		_check(_ap(b67) == int(st[3]) and absf(_prog(b67) - float(st[4])) < 0.001, "6.7 算例行：打完 ID %d 后 AP=%d 进度=%s（实际 AP=%d 进度=%s）" % [int(st[0]), int(st[3]), str(st[4]), _ap(b67), str(_prog(b67))])
		await _wait_hand_idle(b67)
	# 两次等待 10
	for expected in [[2, 35.0], [3, 5.0]]:
		_check(b67.request_advance_time(), "6.7 请求等待 10 被受理")
		_check(await _await_battle_idle(b67), "6.7 等待时间轴结算完成")
		_check(_ap(b67) == int(expected[0]) and absf(_prog(b67) - float(expected[1])) < 0.001, "6.7 算例等待行：AP=%d 进度=%s（实际 AP=%d 进度=%s）" % [int(expected[0]), str(expected[1]), _ap(b67), str(_prog(b67))])

	# 真实时间轴分段 vs 一次推进（清空行动队列同步推进）
	b67.entity_manager.set_player_action_points(1)
	var target_calc = _em_script.compute_action_recovery(1, 5, _prog(b67), 120.0, 40.0, 1)
	var t_before_sync = b67.timeline.current_time
	b67.timeline.advance_timeline_to(t_before_sync + 120)
	_check(_ap(b67) == int(target_calc.action_points) and absf(_prog(b67) - float(target_calc.progress)) < 0.001, "一次推进 120 逻辑时间与公式一致")

	# 暂停时间与现实动画等待均不参与恢复
	var ap_pause = _ap(b67)
	var prog_pause = _prog(b67)
	var time_pause = b67.timeline.current_time
	paused = true
	await create_timer(0.25, true, false, true).timeout
	_check(paused and b67.timeline.current_time == time_pause and _ap(b67) == ap_pause and is_equal_approx(_prog(b67), prog_pause), "SceneTree 暂停期间逻辑时间与 AP 恢复进度完全不变")
	paused = false
	await create_timer(0.2, true, false, true).timeout
	_check(b67.timeline.current_time == time_pause and _ap(b67) == ap_pause and is_equal_approx(_prog(b67), prog_pause), "战斗空闲时真实动画/现实时间流逝不触发恢复")
	await _free_bm(b67)

	# 敌方插入行动不重复恢复：推进 60 中在 +20 插入一个敌方行动，总推进恰好 60，恢复按总实际推进 60 结算一次
	var c_en = _make_bm([1001], CombatTuningScript.create_defaults(), 1001, true, false)
	var b_en = c_en.bm
	await _wait_hand_idle(b_en)
	b_en.timeline.action_line.clear()
	b_en.entity_manager.has_enemy_actions = true
	_set_ap(b_en, 5) # 满 5 先支付重劈 2 -> 3，再推进 60 恢复
	var rc_heavy = _find_hand_rc(b_en, 1001)
	if rc_heavy == null:
		rc_heavy = b_en.card_manager.hand_pile[0]
	var t0_en = b_en.timeline.current_time
	var enemy_act = CombatAction.new()
	enemy_act.action_name = "插入测试行动"
	enemy_act.action_type = "buff"
	enemy_act.source_id = b_en.entity_manager.enemy_entity.entity_id
	enemy_act.target_id = "enemy"
	enemy_act.is_player = false
	enemy_act.trigger_time = t0_en + 20
	enemy_act.priority = 1
	enemy_act.add_attribute_impact("shield", 1.0)
	b_en.timeline.add_action(enemy_act)
	var expected_en = _em_script.compute_action_recovery(_ap(b_en) - rc_heavy.get_resource_cost(), 5, _prog(b_en), 60.0, 40.0, 1)
	var triggered_ids: Array[int] = []
	var cb_trig = func(a: CombatAction) -> void: triggered_ids.append(a.get_instance_id())
	b_en.timeline.action_triggered.connect(cb_trig)
	b_en._on_card_play_requested(rc_heavy)
	_check(await _await_battle_idle(b_en, 2400), "含敌方插入行动的时间轴推进正常完成且解锁")
	b_en.timeline.action_triggered.disconnect(cb_trig)
	_check(b_en.timeline.current_time == t0_en + 60 and triggered_ids.has(enemy_act.get_instance_id()), "重劈耗时 60 跨过 +20 敌方插入行动并执行该行动、逻辑时间到 t0+60")
	_check(_ap(b_en) == int(expected_en.action_points) and absf(_prog(b_en) - float(expected_en.progress)) < 0.001, "敌方插入行动不重复也不漏算恢复（分段 20+40=60 与公式一致）")

	# 战斗结束清理 AP 与进度，下一场独立初始化且不沿用上场余额
	_set_ap(b_en, 1)
	b_en._finalize_battle_end(true)
	await process_frame
	await process_frame
	_check(not b_en.is_battle_active and is_zero_approx(_prog(b_en)) and not bool(b_en.entity_manager.get_action_point_snapshot().session_active), "战斗结束清理活动 AP 会话与恢复进度")
	var deck_next: Array[CardInstance] = []
	for i in 6:
		deck_next.append(CardInstance.new(1004, _templates()[1004], "next_%d_%d" % [OS.get_process_id(), i]))
	_check(b_en.start_battle(deck_next, EntityData.new("player", "next"), 1001), "同 BattleManager 实例下一场战斗重新启动成功")
	_check(_ap(b_en) == 5 and is_zero_approx(_prog(b_en)) and b_en.card_manager.hand_pile.size() == 5, "下一场战斗 AP 独立恢复为初始 5/5 且进度归零（不带入上场 AP=1）")
	await _free_bm(b_en)

	# 时间推进 0（内部推进到当前时间）不改变余额
	var c_dt0 = _make_bm([1004, 1004, 1004], CombatTuningScript.create_defaults())
	var b_dt0 = c_dt0.bm
	_set_ap(b_dt0, 2)
	b_dt0.entity_manager.advance_player_resource_regeneration(0)
	_check(_ap(b_dt0) == 2 and is_zero_approx(_prog(b_dt0)), "advance_player_resource_regeneration(0) 不恢复也不累积进度")
	await _free_bm(b_dt0)


# ---------------------------------------------------------------------------
# D. 主动补牌
# ---------------------------------------------------------------------------
func _test_d_active_draw():
	_begin_section("D_主动补牌")
	# 起手 initial_hand_size 与 hand_limit 解耦，开局发牌免费
	var t = CombatTuningScript.create_defaults()
	t.initial_hand_size = 2
	t.hand_limit = 5
	t.draw_cost = 1
	var c = _make_bm([1004, 1004, 1004, 1004, 1004, 1004, 1004, 1004, 1004, 1004], t)
	var bm = c.bm
	_check(bm.card_manager.hand_pile.size() == 2 and bm.card_manager.hand_limit == 5 and _ap(bm) == 5 and is_zero_approx(_prog(bm)), "初始手牌抽 initial_hand_size=2（非上限 5），起手发牌 0 费用不推进时间")
	await _wait_hand_idle(bm)

	# 主动补牌补到 hand_limit 而非 initial_hand_size，多张一次只扣一次费用，不推进时间
	var draw_box = {"n": 0}
	bm.card_manager.card_drawn.connect(func(_r) -> void: draw_box["n"] = int(draw_box["n"]) + 1)
	_check(bm.request_draw_to_full(), "AP 足够且手牌未满时主动补牌成功")
	_check(bm.card_manager.hand_pile.size() == 5 and int(draw_box["n"]) == 3 and _ap(bm) == 4 and is_zero_approx(_prog(bm)) and bm.timeline.current_time == 0, "补牌补到 hand_limit=5（3 张），只扣一次 1 AP，不推进逻辑时间")
	_check(await _wait_hand_idle(bm), "补牌后手牌正常进入 IDLE")

	# 手牌已满不扣费
	_check(not bm.request_draw_to_full() and _ap(bm) == 4 and bm.card_manager.hand_pile.size() == 5, "手牌已满主动补牌拒绝且不扣费")
	await _free_bm(bm)

	# 干净牌堆守恒下的失败用例与特殊牌堆状态
	var c2 = _make_bm([1004, 1004, 1004, 1004], t) # 4 张牌，起手 2，抽牌堆剩 2，手牌上限 5
	var b2 = c2.bm
	await _wait_hand_idle(b2)
	# 抽牌堆足够 -> 只抽到 2 张（少于空位 3），仍只扣一次
	_set_ap(b2, 5)
	var draw0 = b2.card_manager.draw_pile.size()
	_check(b2.request_draw_to_full() and b2.card_manager.hand_pile.size() == 4 and b2.card_manager.draw_pile.is_empty() and _ap(b2) == 4, "抽牌堆不足只补 2 张仍只扣一次补牌费用（AP 5->4）")
	await _wait_hand_idle(b2)

	# AP 不足时补牌：抽牌堆为空且弃牌堆也为空（两堆皆空），手牌未满也不扣费不改牌堆
	var ap_b2 = _ap(b2)
	var h_b2: Array = b2.card_manager.hand_pile.duplicate()
	var d_b2: Array = b2.card_manager.draw_pile.duplicate()
	var disc_b2: Array = b2.card_manager.discard_pile.duplicate()
	_check(not b2.request_draw_to_full() and b2.card_manager.hand_pile == h_b2 and b2.card_manager.draw_pile == d_b2 and b2.card_manager.discard_pile == disc_b2 and _ap(b2) == ap_b2, "两堆皆空时手牌未满也不补牌、不扣费、牌堆完全不变")

	# 抽牌堆为空但弃牌堆可洗回：弃一张再补回，验证洗牌补牌与一次收费
	_set_ap(b2, 2) # draw_cost=1 足够
	var rc_disc = b2.card_manager.hand_pile[0]
	_check(b2.request_discard_card(rc_disc), "先主动弃一张腾出空位（默认弃牌费 0）")
	await _wait_hand_idle(b2)
	# 手牌 3、上限 5、抽牌堆空、弃牌堆 1：可抽 1 张，收费一次
	_set_ap(b2, 2)
	_check(b2.card_manager.draw_pile.is_empty() and b2.card_manager.discard_pile.size() == 1 and b2.card_manager.hand_pile.size() == 3, "前置：抽牌堆空、弃牌堆 1 张、手牌未满")
	_check(b2.request_draw_to_full() and b2.card_manager.hand_pile.size() == 4 and b2.card_manager.draw_pile.is_empty() and b2.card_manager.discard_pile.is_empty() and _ap(b2) == 1, "抽牌堆空时洗回弃牌堆补 1 张并只扣一次费用")
	await _wait_hand_idle(b2)

	# AP 不足时主动补牌失败且牌堆/费用不变
	_set_ap(b2, 0)
	b2.request_discard_card(b2.card_manager.hand_pile[0]) # discard_cost 默认 0，免费弃牌腾位
	await _wait_hand_idle(b2)
	_set_ap(b2, 0)
	# 此时手牌 3、弃牌堆 1、抽牌堆 0 -> 有牌可补但 AP=0 < draw_cost 1
	var h_before_fail: Array = b2.card_manager.hand_pile.duplicate()
	var disc_before_fail: Array = b2.card_manager.discard_pile.duplicate()
	_check(b2.card_manager.hand_pile.size() < b2.card_manager.hand_limit and b2.card_manager.preview_player_draw_count() > 0, "前置：有可补牌牌堆来源但 AP 不足")
	_check(not b2.request_draw_to_full() and b2.card_manager.hand_pile == h_before_fail and b2.card_manager.discard_pile == disc_before_fail and _ap(b2) == 0 and b2.card_manager.draw_pile.is_empty(), "AP 不足主动补牌失败：不洗牌、不动手牌/牌堆、不扣费")

	await _free_bm(b2)

	# 键盘 F（combat_draw_to_full）走统一 draw_cost 与 hand_limit：干净战斗按 F 补到上限且只扣一次
	var t_key = CombatTuningScript.create_defaults()
	t_key.initial_hand_size = 3
	t_key.hand_limit = 5
	t_key.draw_cost = 2
	var c_key = _make_bm([1004, 1004, 1004, 1004, 1004, 1004, 1004, 1004], t_key)
	var b_key = c_key.bm
	await _wait_hand_idle(b_key)
	_press_key(KEY_F)
	_check(b_key.card_manager.hand_pile.size() == 5 and _ap(b_key) == 3, "键盘 F 主动补牌补到上限 5 并只扣 draw_cost=2（AP 5->3）")
	await process_frame
	_press_key(KEY_F)
	_check(b_key.card_manager.hand_pile.size() == 5 and _ap(b_key) == 3, "补满后再次按键盘 F 拒绝且不扣费")
	await _free_bm(b_key)


# ---------------------------------------------------------------------------
# E. 主动弃牌
# ---------------------------------------------------------------------------
func _test_e_active_discard():
	_begin_section("E_主动弃牌")
	# 默认免费弃牌（右键真实点击 + 直接接口）
	var c = _make_bm([1004, 1004, 1005, 1005, 1003])
	var bm = c.bm
	await _wait_hand_idle(bm)
	var rc0 = bm.card_manager.hand_pile[0]
	_click_runtime_card(bm, rc0, MOUSE_BUTTON_RIGHT)
	_check(bm.card_manager.discard_pile.has(rc0) and not bm.card_manager.hand_pile.has(rc0) and _ap(bm) == 5 and bm.timeline.current_time == 0, "默认费用 0 右键主动弃牌成功、不扣 AP、不推进时间")
	await _wait_hand_idle(bm)

	# 收费弃牌（discard_cost=2）：按成功张数逐张收费
	var t2 = CombatTuningScript.create_defaults()
	t2.discard_cost = 2
	bm.apply_combat_tuning(t2)
	var r1 = bm.card_manager.hand_pile[0]
	_check(bm.request_discard_card(r1) and _ap(bm) == 3, "收费弃牌第 1 张扣 2 AP（5->3）")
	await _wait_hand_idle(bm)
	var r2 = bm.card_manager.hand_pile[0]
	_check(bm.request_discard_card(r2) and _ap(bm) == 1, "收费弃牌第 2 张再扣 2 AP（3->1）")
	await _wait_hand_idle(bm)

	# AP 不足拒绝：不移动牌、不扣费、恢复卡面可交互、不遗留弃牌模式死锁
	_set_ap(bm, 1)
	bm.card_manager.player_hand_deck.set_discard_mode(true)
	await process_frame
	var target = bm.card_manager.hand_pile[0]
	var h_before = bm.card_manager.hand_pile.size()
	var d_before = bm.card_manager.discard_pile.size()
	_click_runtime_card(bm, target, MOUSE_BUTTON_LEFT) # 弃牌模式内左键点击目标牌
	var ui_t = _find_card_ui(bm, target)
	_check(bm.card_manager.hand_pile.size() == h_before and bm.card_manager.discard_pile.size() == d_before and _ap(bm) == 1, "AP 不足主动弃牌（含真实点击）不移动卡牌也不扣费")
	_check(ui_t != null and ui_t.state == CardLogic.CardState.IDLE and not bm.card_manager.player_hand_deck.is_input_locked and not bm.is_battle_input_locked(), "AP 不足弃牌后卡牌恢复 IDLE、手牌与战斗输入锁无卡死残留")
	_check(not bm.card_manager.player_hand_deck.is_discard_mode_active, "AP 不足弃牌失败后退出无牌可弃的弃牌模式避免无响应交互状态")

	# 重复弃牌请求与已离手卡牌拒绝：只扣一次
	_set_ap(bm, 5)
	var target2 = bm.card_manager.hand_pile[0]
	_check(bm.request_discard_card(target2) and _ap(bm) == 3, "弃牌请求成功扣费一次")
	_check(not bm.request_discard_card(target2) and _ap(bm) == 3 and not bm.card_manager.hand_pile.has(target2), "重复请求同一张已离手牌拒绝且不再扣费")

	# 取消弃牌模式与点击空白退出均不扣费
	bm.card_manager.player_hand_deck.set_discard_mode(true)
	_check(bm.card_manager.player_hand_deck.is_discard_mode_active, "进入弃牌模式")
	bm.card_manager.player_hand_deck.set_discard_mode(false)
	_check(_ap(bm) == 3, "取消弃牌模式不扣 AP")
	bm.card_manager.player_hand_deck.set_discard_mode(true)
	bm._on_discard_empty_area_clicked()
	_check(not bm.card_manager.player_hand_deck.is_discard_mode_active and _ap(bm) == 3, "空白点击退出路径不扣 AP")

	# 真实空白区域点击退出弃牌模式不扣费
	bm.card_manager.player_hand_deck.set_discard_mode(true)
	await process_frame
	var disc_before_blank: int = bm.card_manager.discard_pile.size()
	var blank_pt = _find_blank_point(bm)
	_check(blank_pt.x >= 0.0, "找到手牌区空白点击坐标")
	if blank_pt.x >= 0.0:
		_click_at_point(blank_pt)
		await process_frame
	_check(not bm.card_manager.player_hand_deck.is_discard_mode_active and _ap(bm) == 3 and bm.card_manager.discard_pile.size() == disc_before_blank, "真实鼠标点击空白退出弃牌模式且牌堆/AP 不变")

	# 正常出牌进入弃牌堆不重复收取弃牌费（discard_cost=3，打出 1004 快砍 cost 1 -> 只扣 1）
	var c_play = _make_bm([1004, 1004, 1004, 1004], t2) # discard_cost 来自 t2=2
	var bp = c_play.bm
	bp.apply_combat_tuning(t2)
	await _wait_hand_idle(bp)
	_set_ap(bp, 5)
	# t2 time interval 40 amount 1，快砍 time_cost 10 不跨恢复 -> AP 精确从 5 变 4
	var rc_fast = _find_hand_rc(bp, 1004)
	var disc_n = bp.card_manager.discard_pile.size()
	_click_runtime_card(bp, rc_fast, MOUSE_BUTTON_LEFT)
	_check(_ap(bp) == 4, "正常出牌进入弃牌堆只支付卡牌 AP 费用（1），不额外收弃牌费")
	_check(await _await_battle_idle(bp) and _ap(bp) == 4 and bp.card_manager.discard_pile.size() == disc_n + 1, "出牌完成后弃牌堆仅 +1 且 AP 保持 4（无重复扣费）")

	# 战斗结束清理手牌不收费（discard_all_hand_pile 与结束流程）
	_set_ap(bp, 5)
	var hand_before_clear = bp.card_manager.hand_pile.size()
	bp.card_manager.discard_all_hand_pile()
	_check(hand_before_clear > 0 and bp.card_manager.hand_pile.is_empty() and _ap(bp) == 5, "清理全部手牌（含战斗结束清理路径）不收主动弃牌费用")

	# 未来卡牌效果驱动的 CardManager.discard_card 直接调用不经过 BattleManager 扣费（卡本身不收费）
	await _free_bm(bp)
	await _free_bm(bm)

	# 费用 0 时 AP=0 也保持免费弃牌手感
	var c_free0 = _make_bm([1004, 1004, 1004])
	var b0 = c_free0.bm
	await _wait_hand_idle(b0)
	_set_ap(b0, 0)
	_check(b0.request_discard_card(b0.card_manager.hand_pile[0]) and _ap(b0) == 0, "discard_cost=0 且 AP=0 时主动弃牌照常免费成功")
	await _free_bm(b0)


func _find_blank_point(bm) -> Vector2:
	var hand = bm.card_manager.player_hand_deck
	if hand == null:
		return Vector2(-1, -1)
	var hand_top = hand.get_global_rect().position.y
	var view_h = root.get_visible_rect().size.y
	var y_max = maxf(hand_top - 40.0, view_h - 40.0)
	for y_try in [hand_top + 20.0, hand_top - 40.0, view_h - 30.0]:
		if y_try < 0.0 or y_try > view_h - 4.0 or y_try < hand_top - 75.0:
			continue
		for x in range(40, 1600, 60):
			var pt = Vector2(float(x), y_try)
			if pt.y < hand_top - 80.0:
				continue
			var over_card = false
			for child in hand.get_children():
				if child is Control and (child as Control).visible and (child as Control).get_global_rect().has_point(pt):
					over_card = true
					break
			if over_card:
				continue
			var hud = bm.combat_hud
			if hud != null:
				if (hud.draw_button as Control).get_global_rect().has_point(pt) or (hud.discard_button as Control).get_global_rect().has_point(pt) or (hud.advance_button as Control).get_global_rect().has_point(pt):
					continue
				if (hud.quick_slot_bar as Control).get_global_rect().has_point(pt):
					continue
			return pt
	return Vector2(-1, -1)


# ---------------------------------------------------------------------------
# F. 主动等待
# ---------------------------------------------------------------------------
func _test_f_active_wait():
	_begin_section("F_主动等待")
	# 默认免费等待推进 10、推动恢复、不触发补牌/弃牌/出牌计数
	var t = CombatTuningScript.create_defaults()
	t.initial_hand_size = 3
	t.hand_limit = 5
	var c = _make_bm([1004, 1004, 1004, 1004, 1004, 1004], t)
	var bm = c.bm
	bm.timeline.action_line.clear()
	_set_ap(bm, 3) # 从 3 开始，跨阈值恢复 +1 后为 4（未满上限，余量进度保留）
	bm.entity_manager.advance_player_resource_regeneration(35) # 进度 35/40
	var t0 = bm.timeline.current_time
	var disc0 = bm.card_manager.discard_pile.size()
	var f_commit_box = {"n": 0}
	bm.player_card_committed.connect(func() -> void: f_commit_box["n"] = int(f_commit_box["n"]) + 1)
	_check(bm.request_advance_time() and await _await_battle_idle(bm), "默认等待请求受理并完成")
	_check(bm.timeline.current_time == t0 + 10 and _ap(bm) == 4 and absf(_prog(bm) - 5.0) < 0.001, "默认免费等待推进 10：进度 35+10=45 跨阈值恢复 1 AP（3->4）且余量进度 5（实际 t=%d ap=%d prog=%s）" % [bm.timeline.current_time, _ap(bm), str(_prog(bm))])
	_check(int(f_commit_box["n"]) == 0 and bm.card_manager.discard_pile.size() == disc0 and bm.card_manager.hand_pile.size() == 3, "等待不算出牌（player_card_committed=0）、不入弃牌堆、不额外自动补牌")

	# 等待不消耗下一击增伤（先打 2001 蓄力获得增伤再等待）
	bm.set_current_action_points(5)
	# 直接给 _pending_next_attack_buffs 放入一个已知 CardBuff 模拟已授予待用增伤，检查等待不消耗
	var buff = CardBuff.new("next_attack_damage", "damage", CardBuff.ModifierType.ADD, 25.0, -1, 1)
	bm._pending_next_attack_buffs.append(buff)
	_check(bm.request_advance_time() and await _await_battle_idle(bm), "带待用增伤时等待正常完成")
	_check(bm._pending_next_attack_buffs.size() == 1 and bm._pending_next_attack_buffs[0] == buff, "等待不消耗下一次攻击增伤")

	# 自定义等待费用与耗时（wait_cost=2, wait_time=25）
	var t2 = t.clone()
	t2.wait_cost = 2
	t2.wait_time = 25
	bm.apply_combat_tuning(t2)
	bm.timeline.action_line.clear()
	bm.set_current_action_points(5)
	var t1 = bm.timeline.current_time
	# 当前满额（或支付后 3<5），interval 40 amount 1：进度起始记当前进度
	var p_start = _prog(bm)
	_check(bm.request_advance_time() and await _await_battle_idle(bm), "自定义等待费用/耗时受理并完成")
	_check(bm.timeline.current_time == t1 + 25, "自定义等待耗时 25 生效（替换固定常量 10）")
	var exp_wait = _em_script.compute_action_recovery(3, 5, p_start, 25.0, 40.0, 1)
	_check(_ap(bm) == int(exp_wait.action_points) and absf(_prog(bm) - float(exp_wait.progress)) < 0.001, "自定义等待先扣 2 AP（5->3）再按推进 25 时间计算恢复")

	# 防死锁：wait_cost 非零但 AP 不足时免费基础等待，实付 0、仍推进耗时与恢复
	t2.wait_cost = 5
	t2.wait_time = 20
	bm.apply_combat_tuning(t2)
	bm.timeline.action_line.clear()
	bm.set_current_action_points(1) # AP 1 < wait_cost 5
	var t3 = t2.clone()
	t3.recovery_interval = 15
	bm.apply_combat_tuning(t3)
	var prog_scaled = _prog(bm) # progress 经 40->15 比例折算
	var t_before_fw: int = bm.timeline.current_time
	_check(bm.request_advance_time() and await _await_battle_idle(bm), "AP 不足支付 wait_cost=5 时仍允许执行免费基础等待")
	_check(bm.timeline.current_time == t_before_fw + 20, "免费基础等待仍推进有效等待耗时 20")
	# 期间恢复应触发（计算期望：起始 AP 1，起始进度 prog_scaled，推进 20 时间，interval 15）
	var exp_fw = _em_script.compute_action_recovery(1, 5, prog_scaled, 20.0, 15.0, 1)
	_check(_ap(bm) == int(exp_fw.action_points) and absf(_prog(bm) - float(exp_fw.progress)) < 0.001 and int(exp_fw.restored) >= 0, "免费基础等待实付 0 且正常触发自然恢复")

	# 恢复量为 0 时不误创造 AP，且该调试参数保持有效
	var t4 = t3.clone()
	t4.recovery_amount = 0
	t4.wait_cost = 10
	t4.wait_time = 30
	_check(bm.apply_combat_tuning(t4).ok and bm._combat_tuning.recovery_amount == 0, "恢复量 0 配置保持合法有效不被自动改写")
	bm.timeline.action_line.clear()
	bm.set_current_action_points(2)
	_check(bm.request_advance_time() and await _await_battle_idle(bm), "恢复量 0 时免费基础等待仍可执行")
	_check(_ap(bm) == 2 and bm._combat_tuning.recovery_amount == 0, "恢复量 0 时免费基础等待不凭空创造任何 AP（实付 0、恢复 0，余额仍为 2）")

	# 输入锁期间拒绝等待，不推进时间
	bm._set_internal_input_locked(true)
	var t_locked = bm.timeline.current_time
	_check(not bm.request_advance_time() and bm.timeline.current_time == t_locked, "战斗内部输入锁期间拒绝等待且不推进时间")
	bm._set_internal_input_locked(false)
	await _free_bm(bm)

	# 等待触发敌方行动（真实敌方攻击在 +5 时点被等待跨过，扣玩家 HP 且推进玩家恢复）
	var c_en = _make_bm([1004, 1004], CombatTuningScript.create_defaults(), 1001, true, false)
	var be = c_en.bm
	be.timeline.action_line.clear()
	be.entity_manager.has_enemy_actions = true
	var hp_attr = be.entity_manager.player_entity.attribute_set.get_attribute("hp")
	var shield_attr = be.entity_manager.player_entity.attribute_set.get_attribute("shield")
	shield_attr.set("computed_value", 0.0)
	shield_attr.set("base_value", 0.0)
	var hp0: float = hp_attr.get_value()
	var ea = CombatAction.new()
	ea.action_name = "测试敌方打击"
	ea.action_type = "attack"
	ea.source_id = be.entity_manager.enemy_entity.entity_id
	ea.target_id = "player"
	ea.is_player = false
	ea.trigger_time = be.timeline.current_time + 5
	ea.priority = 1
	ea.add_attribute_impact("hp", -7.0)
	be.timeline.add_action(ea)
	be.set_current_action_points(3)
	var prog_before_en_wait = _prog(be)
	_check(be.request_advance_time(), "等待推进跨过敌方 +5 行动请求已发出")
	_check(await _await_battle_idle(be, 2400), "敌方插入行动结算完成并返回选牌窗口")
	_check(is_equal_approx(hp_attr.get_value(), hp0 - 7.0) and not be.timeline.action_line.has(ea), "等待期间敌人正常行动并对玩家造成预期伤害（HP -7）")
	var exp_en_wait = _em_script.compute_action_recovery(3, 5, prog_before_en_wait, 10.0, 40.0, 1)
	_check(be.entity_manager.get_player_action_points() == int(exp_en_wait.action_points) and absf(_prog(be) - float(exp_en_wait.progress)) < 0.001 and be.timeline.current_time == 10, "等待跨过敌方行动时逻辑时间仍精确到 10 且 AP/恢复进度与纯公式一致（不重复恢复）")
	await _free_bm(be)


# ---------------------------------------------------------------------------
# G. 手牌上限与起手数量独立、实例身份完整
# ---------------------------------------------------------------------------
func _test_g_hand_limits():
	_begin_section("G_手牌上限与起手")
	# 初始 5 上限 5、初始 3 上限 5 已在 A/D 验证；补充手牌不足、提高/降低上限、不自动发/删牌、上限 1/20
	var t = CombatTuningScript.create_defaults()
	t.initial_hand_size = 5
	t.hand_limit = 5
	var source_deck: Array[CardInstance] = []
	var tpls = _templates()
	for i in 30:
		source_deck.append(CardInstance.new(1004, tpls[1004], "g_uid_%d_%d" % [OS.get_process_id(), i]))
	# 用 source_deck 深拷贝快照比对测试后源实例完全不变（无新增/改 modifier/改 UID）
	var snapshot_before: Array = []
	for ci in source_deck:
		snapshot_before.append(ci.to_dictionary())

	var packed = load(BATTLE_SCENE) as PackedScene
	var bm = packed.instantiate()
	root.add_child(bm)
	bm.action_transition_delay = 0.0
	bm.apply_combat_tuning(t)
	_check(bm.start_battle(source_deck, EntityData.new("player", "p"), 1001), "上限专项战斗启动成功")
	bm.set_presentation_ready(true)
	bm.timeline.action_line.clear()
	bm.entity_manager.has_enemy_actions = false
	_temp_bms.append(bm)
	_check(bm.card_manager.hand_pile.size() == 5 and bm.card_manager.hand_pile.size() <= bm.card_manager.hand_limit, "起手 5 不超过上限 5")
	await _wait_hand_idle(bm)

	# 提高上限不自动补牌，可主动补到 12
	var nt = t.clone()
	nt.hand_limit = 12
	bm.apply_combat_tuning(nt)
	_check(bm.card_manager.hand_limit == 12 and bm.card_manager.hand_pile.size() == 5, "调高手牌上限到 12 立即生效且不自动补牌")
	_set_ap(bm, 10)
	_check(bm.request_draw_to_full() and bm.card_manager.hand_pile.size() == 12, "提高上限后可主动补牌到 12")
	await _wait_hand_idle(bm)

	# 降低上限不删除已有手牌、高于新上限禁止主动补牌且不扣费（严格后端组合需 initial<=limit，修改器联动另在 H2 验证）
	var nt_bad_link = nt.to_dictionary()
	nt_bad_link["hand_limit"] = 3 # initial_hand_size 仍 5 -> 严格校验整份拒绝
	_check(not bool(bm.apply_combat_tuning(nt_bad_link).ok) and bm.card_manager.hand_limit == 12, "仅降 hand_limit 使 initial>limit 的候选被严格拒绝")
	nt.hand_limit = 3
	nt.initial_hand_size = 3
	_check(bm.apply_combat_tuning(nt).ok and bm.card_manager.hand_limit == 3 and bm.card_manager.hand_pile.size() == 12, "调低手牌上限到 3 不删除已持有的 12 张手牌")
	var ap_hi = _ap(bm)
	_check(not bm.request_draw_to_full() and _ap(bm) == ap_hi and bm.card_manager.hand_pile.size() == 12, "当前手牌高于新上限时禁止主动补牌且不扣 AP")

	# 自然减少（出牌/弃牌）后恢复到低于上限时恢复补牌资格
	while bm.card_manager.hand_pile.size() > 2:
		bm.request_discard_card(bm.card_manager.hand_pile[0])
		await process_frame
	_check(bm.card_manager.hand_pile.size() == 2 and not bm.is_battle_input_locked(), "通过合法主动弃牌将超出上限手牌自然减至 2 张")
	_check(await _wait_hand_idle(bm), "弃牌后手牌交互恢复 IDLE")
	_set_ap(bm, 10)
	_check(bm.request_draw_to_full() and bm.card_manager.hand_pile.size() == 3, "手牌自然低于上限后恢复主动补牌资格并补到新上限 3")
	await _free_bm(bm)

	# 源 CardInstance 集合与实例身份完全未被战斗修改（数量、UID、顺序、modifiers 一致）
	var unchanged = source_deck.size() == 30
	for i in 30:
		if source_deck[i].to_dictionary() != snapshot_before[i] or source_deck[i].unique_id != String(snapshot_before[i]["unique_id"]):
			unchanged = false
	_check(unchanged, "起手/补牌/出牌/弃牌全过程不修改源 CardInstance 数量、UID、顺序与 modifiers")

	# 上限 1 与上限 20 边界及高数量布局自适应与可操作性
	var big_ids: Array = []
	for i in 30:
		big_ids.append(1004)
	for cfg_pair in [[1, 1], [20, 20]]:
		var tc = CombatTuningScript.create_defaults()
		tc.initial_hand_size = int(cfg_pair[0])
		tc.hand_limit = int(cfg_pair[1])
		var ctx = _make_bm(big_ids, tc)
		var bc = ctx.bm
		_check(bc.card_manager.hand_pile.size() == int(cfg_pair[0]) and bc.card_manager.hand_limit == int(cfg_pair[1]), "上限/起手边界组合 %s 精确生效" % str(cfg_pair))
		await _wait_hand_idle(bc)
		var metrics: Dictionary = bc.card_manager.get_hand_layout_metrics()
		_check(is_finite(float(metrics.get("actual_scale", 0.0))) and float(metrics.get("actual_scale", 0.0)) > 0.05 and float(metrics.get("fit_scale", 0.0)) > 0.0, "手牌 %d 张自适应缩放有效且无异常（scale=%.3f）" % [int(cfg_pair[0]), float(metrics.get("actual_scale", 0.0))])
		if int(cfg_pair[1]) == 20:
			# 20 张时正常打出与弃牌均可用，无卡死
			var rc20 = bc.card_manager.hand_pile[0]
			_click_runtime_card(bc, rc20, MOUSE_BUTTON_LEFT)
			_check(await _await_battle_idle(bc) and bc.card_manager.hand_pile.size() == 19 and not bc.is_battle_input_locked(), "20 张手牌下正常点击出牌恢复控制且不溢出输入锁")
		await _free_bm(bc)


# ---------------------------------------------------------------------------
# H. 修改器后端（BattleManager 快照/应用/命令与下一战生效规则）
# ---------------------------------------------------------------------------
func _test_h_tuning_backend():
	_begin_section("H_修改器后端规则")
	var c = _make_bm([1004, 1004, 1004, 1004, 1004, 1004, 1004, 1004, 1004, 1004])
	var bm = c.bm
	_check(c["started"] and _ap(bm) == 5, "修改器测试战斗初始 AP 5")
	await _wait_hand_idle(bm)

	# 负值当前 AP 命令拒绝
	_check(not bool(bm.set_current_action_points(-3).ok) and _ap(bm) == 5, "set_current_action_points 负值拒绝且不改余额")

	# 当前 AP 实时设置 / 清零 / 回满
	_check(bool(bm.set_current_action_points(2).ok) and _ap(bm) == 2, "set_current_action_points(2) 立即生效")
	_check(bool(bm.clear_action_points().ok) and _ap(bm) == 0, "clear_action_points 清零立即生效")
	bm.entity_manager.advance_player_resource_regeneration(15)
	_check(is_equal_approx(_prog(bm), 15.0), "AP 未满时推进 15 累积进度 15")
	_check(bool(bm.refill_action_points().ok) and _ap(bm) == 5 and is_zero_approx(_prog(bm)), "refill_action_points 回满 5/5 且清空恢复进度")

	# 最大 AP 缩小截断与提高不自动回满
	_set_ap(bm, 5)
	bm.entity_manager.advance_player_resource_regeneration(10) # 满额不累积
	_set_ap(bm, 4)
	bm.entity_manager.advance_player_resource_regeneration(20) # 进度 20/40
	var t_max3 = CombatTuningScript.create_defaults()
	t_max3.max_action_points = 3
	t_max3.initial_action_points = 2 # 保持 initial(2)<=max(3) 跨字段合法
	_check(bm.apply_combat_tuning(t_max3).ok and bm.entity_manager.get_player_max_action_points() == 3 and _ap(bm) == 3 and is_zero_approx(_prog(bm)), "最大 AP 从 5 缩到 3：当前 AP 截断为 3 且满额进度清零")
	_check(bm.entity_manager.get_action_point_snapshot().max == 3 and bm.combat_hud.action_point_pips.get_child_count() == 3, "最大 AP 调小后 EntityManager 与 HUD 菱形数一致")

	var t_max9 = t_max3.clone()
	t_max9.max_action_points = 9
	_check(bm.apply_combat_tuning(t_max9).ok and bm.entity_manager.get_player_max_action_points() == 9 and _ap(bm) == 3, "提高最大 AP 到 9 不自动增加当前 AP（仍为 3）")
	await _free_bm(bm)

	var t_ratio = CombatTuningScript.create_defaults()
	t_ratio.initial_action_points = 4
	t_ratio.max_action_points = 5
	t_ratio.recovery_interval = 40
	var cr = _make_bm([], t_ratio)
	var br = cr.bm
	br.entity_manager.set_player_action_points(4)
	br.entity_manager.advance_player_resource_regeneration(20) # 20/40
	var tr60 = t_ratio.clone()
	tr60.recovery_interval = 60
	_check(br.apply_combat_tuning(tr60).ok and is_equal_approx(_prog(br), 30.0) and _ap(br) == 4, "恢复间隔 40->60 时进度 20/40 精确变为 30/60 且不触发恢复（AP 仍 4）")
	await _free_bm(br)

	var t_amt = CombatTuningScript.create_defaults()
	t_amt.max_action_points = 15
	t_amt.initial_action_points = 2
	var ca = _make_bm([], t_amt)
	var ba = ca.bm
	_check(_ap(ba) == 2 and ba.entity_manager.get_player_max_action_points() == 15, "开局 initial=2/max=15 初始化精确")
	ba.entity_manager.advance_player_resource_regeneration(40) # +1 -> AP 3, 进度 0
	var t_amt3 = t_amt.clone()
	t_amt3.recovery_amount = 3
	ba.apply_combat_tuning(t_amt3)
	_check(_ap(ba) == 3 and is_zero_approx(_prog(ba)), "修改单次恢复量不立即触发恢复")
	ba.entity_manager.advance_player_resource_regeneration(40)
	_check(_ap(ba) == 6 and is_zero_approx(_prog(ba)), "单次恢复量改为 3 后下一次自然恢复 +3（3->6）")

	# 初始 AP 与初始手牌下一战生效，当前战斗不受影响；补/弃/等费用下一次行动生效
	var t_next = t_amt3.clone()
	t_next.initial_action_points = 7
	t_next.initial_hand_size = 3
	t_next.draw_cost = 4
	ba.apply_combat_tuning(t_next)
	_check(_ap(ba) == 6 and ba.card_manager.hand_pile.size() == 5, "修改 initial_action_points=7 与 initial_hand_size=3 不修改当前战斗 AP 与当前手牌")
	# draw_cost=4 下一次补牌生效：手牌当前满（initial 默认 5 起手 -> hand_limit 5）-> 先弃一张再补
	_check(await _wait_hand_idle(ba), "调参补牌测试前手牌进入 IDLE")
	_set_ap(ba, 10)
	ba.request_discard_card(ba.card_manager.hand_pile[0]) # discard_cost 当前 0 -> AP 仍 10
	await _wait_hand_idle(ba)
	_check(ba.request_draw_to_full() and _ap(ba) == 6, "draw_cost 改为 4 后下一次主动补牌扣 4 AP（10->6）")

	# 补牌/弃牌/等待/耗时参数在快照中回传独立副本
	var snap1 = ba.get_combat_tuning_snapshot()
	snap1["values"]["draw_cost"] = 999
	_check(ba.get_combat_tuning_snapshot()["values"]["draw_cost"] == 4, "get_combat_tuning_snapshot 返回独立副本，外部改字典不影响内部配置")
	var detached = (load(BATTLE_SCENE) as PackedScene).instantiate()
	root.add_child(detached)
	_check(detached.apply_combat_tuning(CombatTuningScript.create_defaults()).ok, "在树内且就绪的 BattleManager 允许调参")
	root.remove_child(detached)
	_check(not detached.apply_combat_tuning(CombatTuningScript.create_defaults()).ok, "BattleManager 离树后 apply_combat_tuning 明确拒绝")
	detached.free()

	# 不可追溯重扣：已支付行动结算完成后修改费用不改动已发生扣费
	var ap_settled = _ap(ba)
	var t_after_settle = t_next.clone()
	t_after_settle.draw_cost = 25
	t_after_settle.discard_cost = 9
	t_after_settle.wait_cost = 7
	t_after_settle.wait_time = 33
	ba.apply_combat_tuning(t_after_settle)
	_check(_ap(ba) == ap_settled, "修改补/弃/等参数不追溯重扣已结算行动的 AP")
	_set_ap(ba, 10)
	ba.timeline.action_line.clear()
	ba.entity_manager.has_enemy_actions = false
	var t_before_w = ba.timeline.current_time
	ba.request_advance_time()
	_check(await _await_battle_idle(ba) and ba.timeline.current_time == t_before_w + 33, "wait_time=33 下一次等待精确推进 33 逻辑时间（替换固定 10）")
	await _free_bm(ba)
	var c_end = _make_bm([1004, 1004, 1004], CombatTuningScript.create_defaults())
	var b_end = c_end.bm
	b_end._finalize_battle_end(true)
	await process_frame
	_check(not b_end.set_current_action_points(3).ok and not b_end.refill_action_points().ok and not b_end.clear_action_points().ok, "战斗结束后（无活动战斗）当前 AP 设置/回满/清空命令全部明确拒绝")
	_check(b_end.apply_combat_tuning(CombatTuningScript.create_defaults()).ok, "非战斗安全状态仍允许调整后续战斗配置参数")
	await _free_bm(b_end)

	# 不自动读取调试预设文件：隔离路径放置非默认预设文件后新建 BattleManager 仍用默认参数
	var iso_preset = "user://r02_ap_no_autoload_%d.cfg" % OS.get_process_id()
	_track_file(iso_preset)
	var ct_file = CombatTuningScript.create_defaults()
	ct_file.max_action_points = 19
	var cfg_write = ConfigFile.new()
	cfg_write.set_value("meta", "version", 1)
	for k in ct_file.to_dictionary():
		cfg_write.set_value("values", k, ct_file.to_dictionary()[k])
	cfg_write.save(iso_preset)
	_check(FileAccess.file_exists(iso_preset), "写入隔离测试预设文件用于验证不自动加载")
	var c_noauto = _make_bm([], CombatTuningScript.create_defaults())
	_check(c_noauto.bm._combat_tuning.max_action_points == 5, "BattleManager 默认构造不自动加载磁盘 combat_tuning 文件（默认 5 生效）")
	await _free_bm(c_noauto.bm)


# ---------------------------------------------------------------------------
# H2. 真实 RuntimeTuner ↔ ExpeditionManager ↔ BattleManager 链与独立预设
# ---------------------------------------------------------------------------
func _test_h2_runtime_tuner_integration():
	_begin_section("H2_修改器集成与预设文件")
	var stamp = "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_slot = "r02_ap_test_" + stamp
	var iso_ct_preset = "user://debug/r02_ap_ct_" + stamp + ".cfg"
	_track_file(iso_ct_preset)
	_track_file(iso_ct_preset + ".tmp")

	var cat: Node = root.get_node("ContentCatalog")
	var loot_defs = {}; var mat_defs = {}; var con_defs = {}; var rec_defs = {}
	for id in cat.get_loot_ids(): loot_defs[id] = cat.get_loot(id)
	for id in cat.get_material_ids(): mat_defs[id] = cat.get_material(id)
	for id in cat.get_consumable_ids(): con_defs[id] = cat.get_consumable(id)
	for id in cat.get_base_recipe_ids(): rec_defs[id] = cat.get_base_recipe(id)
	_storage = Storage.new()
	root.add_child(_storage)
	_player = LoadoutManager.new(_storage, _templates(), root.get_node("AllWeaponData").get_weapons(), loot_defs, mat_defs, CONFIG.initial_warehouse_limit_grams, con_defs, rec_defs)
	_player._slot_id = _slot
	_entry = root.get_node("PlayerLoadoutSystem")
	_original_manager = _entry._manager
	_entry._manager = _player
	_gm = root.get_node("GameManager")
	_check(_player.open_profile(CONFIG), "创建隔离玩家档（独立槽与 SaveManager）")
	# 槽文件路径记录，哈希在出征保存完成并进入 EXPLORE 后再采集，验证调参不写玩家档
	var slot_file = Storage.SAVE_DIR + _slot + ".json"
	_check(bool(_gm.call("start_expedition")), "GameManager.start_expedition 启动真实远征")

	var exp_scene: Node = null
	for i in 900:
		await process_frame
		var sc = current_scene
		if sc != null and sc.get("_expedition_manager") != null:
			var em_test = sc.get("_expedition_manager")
			if bool(em_test.get("_deck_initialized")) and em_test.get("world_manager") != null and int(em_test.get("world_manager").get("current_state")) == 1 and not bool(_gm.get("_transition_in_progress")):
				exp_scene = sc
				break
	_check(exp_scene != null, "真实远征进入空闲 EXPLORE")
	if exp_scene == null:
		return
	var slot_hash_before = _sha256(slot_file)
	var em = exp_scene.get("_expedition_manager")
	var bm = em.get("battle_manager")
	var tuner = em.get("runtime_tuner")
	var player_profile_before = _sha256("user://saves/player_profile.json")

	# 基地 visual_only 修改器已在 ExplorationStaminaTest 验证；这里验证远征修改器双下拉与无横向标签搜索
	_check(not tuner.get("_combat_tuning").tabs_visible, "战斗调参页隐藏横向 TabBar（无双下拉之外的标签搜索）")
	tuner._set_panel_open(true)
	_check(tuner.visible and paused, "打开修改器进入暂停")
	var combat_group_idx = -1
	for gi in tuner.get("_group").item_count:
		if tuner.get("_group").get_item_text(gi) == "战斗":
			combat_group_idx = gi
	_check(combat_group_idx >= 0, "一级下拉含「战斗」分类")
	tuner._select_group(combat_group_idx)
	tuner._select_page(1) # 行动力
	_check(tuner.call("_is_combat_tuning_page_active") and tuner.get("_ap_refill_button").disabled and tuner.get("_ap_clear_button").disabled and not tuner.get("_ap_current_row").get_node("Slider").editable, "空闲探索中当前 AP 控件禁用、配置控件可用且显示未战斗提示")
	_check(tuner.get("_ap_progress_label").text.contains("当前未进入战斗"), "无活动战斗时明确标注「当前未进入战斗」")

	# 探索态调整后续战斗配置：max=12、initial=8、draw_cost=2
	(tuner.get("_ap_rows")["max_action_points"].get_node("Slider") as HSlider).value = 12.0
	(tuner.get("_ap_rows")["initial_action_points"].get_node("Slider") as HSlider).value = 8.0
	(tuner.get("_hand_action_rows")["draw_cost"].get_node("Header/Number") as SpinBox).value = 2.0
	_check(int(bm._combat_tuning.max_action_points) == 12 and int(bm._combat_tuning.initial_action_points) == 8 and int(bm._combat_tuning.draw_cost) == 2, "探索态调整的最大/初始 AP 与补牌费用经修改器全链写入 BattleManager 配置")

	# 联动：把 max_action_points 降到 4 -> initial_action_points 自动联动到 4 并在 UI 回显 4
	(tuner.get("_ap_rows")["max_action_points"].get_node("Slider") as HSlider).value = 4.0
	_check(int(bm._combat_tuning.initial_action_points) == 4 and int(bm._combat_tuning.max_action_points) == 4, "max 降到 4 低于 initial 8 时联动 initial=4")
	_check(int(tuner.get("_ap_rows")["initial_action_points"].get_node("Header/Number").value) == 4 and String(tuner.get("_status").text).contains("联动"), "联动后修改器数字框与状态栏回显实际生效值与说明")

	# 调参不写玩家档、不写正式 combat_tuning.cfg 默认文件
	_check(_sha256(slot_file) == slot_hash_before, "修改器调参过程不写入玩家档案文件（隔离槽哈希未变）")
	_check(_sha256("user://saves/player_profile.json") == player_profile_before, "默认 player_profile.json 哈希不受任何调参影响")

	# 独立预设保存/读取/默认文件保护（使用 tuner 隔离路径）
	tuner.set("combat_tuning_preset_path", iso_ct_preset)
	tuner._save_combat_tuning_preset()
	_check(FileAccess.file_exists(iso_ct_preset), "隔离 combat_tuning 预设写入成功")
	var saved_cfg = ConfigFile.new()
	saved_cfg.load(iso_ct_preset)
	var val_keys: Array = saved_cfg.get_section_keys("values")
	_check(val_keys.size() == 10 and not saved_cfg.has_section_key("values", "current_ap") and not saved_cfg.has_section_key("values", "progress") and not saved_cfg.has_section_key("values", "infinite_ap") and not saved_cfg.has_section_key("values", "max_ap"), "combat_tuning.cfg 精确只保存 10 个配置参数，不含当前 AP/进度/无限开关")
	_check(not FileAccess.file_exists("user://combat_tuning.cfg"), "测试未创建默认 user://combat_tuning.cfg")

	# 写失败保护原文件：预占 .tmp 为目录 -> 保存失败且原预设哈希不变
	var ct_hash_before = _sha256(iso_ct_preset)
	var tmp_abs = ProjectSettings.globalize_path(iso_ct_preset + ".tmp")
	DirAccess.make_dir_recursive_absolute(tmp_abs)
	(tuner.get("_ap_rows")["max_action_points"].get_node("Slider") as HSlider).value = 9.0
	var save_err: Error = tuner._save_combat_tuning_preset()
	_check(save_err != OK and _sha256(iso_ct_preset) == ct_hash_before, "临时文件写入失败时返回错误码且原预设文件哈希完全不变")
	DirAccess.remove_absolute(tmp_abs)
	(tuner.get("_ap_rows")["max_action_points"].get_node("Slider") as HSlider).value = 4.0

	# 非法预设整份拒绝（不部分套用，如合法 max=20 但非法 initial=29）
	var bad_preset = ConfigFile.new()
	bad_preset.load(iso_ct_preset)
	bad_preset.set_value("values", "max_action_points", 20)
	bad_preset.set_value("values", "initial_action_points", 29) # 29 > 20 跨字段非法
	bad_preset.set_value("values", "draw_cost", 6)
	bad_preset.save(iso_ct_preset)
	_check(tuner._load_combat_tuning_preset() == false, "含跨字段非法组合的预设读取返回 false")
	_check(int(bm._combat_tuning.max_action_points) == 4 and int(bm._combat_tuning.draw_cost) == 2, "非法预设整份拒绝：未部分套用合法字段（max 仍 4、draw_cost 仍 2）")
	_check(int(tuner.get("_hand_action_rows")["draw_cost"].get_node("Header/Number").value) == 2, "非法预设失败后控件回显当前生效值")

	# 合法预设读取 -> 先写入合法预设再改当前值再读回
	(tuner.get("_ap_rows")["max_action_points"].get_node("Slider") as HSlider).value = 12.0
	(tuner.get("_ap_rows")["initial_action_points"].get_node("Slider") as HSlider).value = 7.0
	(tuner.get("_hand_action_rows")["draw_cost"].get_node("Slider") as HSlider).value = 5.0
	tuner._save_combat_tuning_preset()
	(tuner.get("_hand_action_rows")["draw_cost"].get_node("Slider") as HSlider).value = 0.0
	_check(tuner._load_combat_tuning_preset() and int(bm._combat_tuning.draw_cost) == 5, "手动读取合法 combat_tuning 预设经正式链恢复 draw_cost=5")

	# 恢复默认不改写磁盘预设
	tuner._reset_combat_tuning_defaults()
	_check(bm._combat_tuning.to_dictionary() == CombatTuningScript.create_defaults().to_dictionary(), "修改器恢复默认提交统一默认参数")
	var reloaded_cfg = ConfigFile.new()
	reloaded_cfg.load(iso_ct_preset)
	_check(int(reloaded_cfg.get_value("values", "draw_cost", -1)) == 5, "恢复默认不覆盖磁盘已保存预设")

	# 无限行动力合并开关（战斗修改页只有「无限行动力」，不再有体力/法力开关）
	_check(tuner.get("_switches").has("action_points") and not tuner.get("_switches").has("stamina") and not tuner.get("_switches").has("mana"), "战斗修改页无限开关合并为唯一无限行动力（无 stamina/mana 开关）")
	(tuner.get("_switches")["action_points"] as CheckButton).button_pressed = true
	_check(bm.entity_manager.is_infinite_action_points() and (tuner.get("_ap_infinite_switch") as CheckButton).button_pressed, "战斗修改页无限行动力开关生效并同步到行动力页开关")
	tuner._clear.pressed.emit() # 关闭全部战斗修改
	_check(not bm.entity_manager.is_infinite_action_points() and not (tuner.get("_ap_infinite_switch") as CheckButton).button_pressed, "一键关闭全部战斗修改同时关闭无限行动力")

	# 关闭修改器恢复暂停/鼠标/战斗许可
	tuner._set_panel_open(false)
	_check(not tuner.visible and not paused, "关闭修改器恢复未暂停状态")

	# 进入真实战斗（直接用远征当前牌组与数据启动 bm 并开放表现，供 tuner 活动战斗控件测试）
	var deck_for_battle: Array[CardInstance] = em.get_player_deck()
	var ed_b = em.call("_create_player_data")
	_check(bm.start_battle(deck_for_battle, ed_b, 1001), "远征内启动一场真实战斗用于当前 AP 命令测试")
	bm.set_presentation_ready(true)
	tuner._set_panel_open(true)
	tuner._select_group(combat_group_idx)
	tuner._select_page(1)
	_check(not tuner.get("_ap_refill_button").disabled and not tuner.get("_ap_clear_button").disabled, "活动战斗中立即回满与清空按钮启用")
	(tuner.get("_ap_current_row").get_node("Slider") as HSlider).value = 2.0
	_check(_ap(bm) == 2, "活动战斗中修改器当前 AP 滑块设为 2 生效")
	tuner.get("_ap_clear_button").pressed.emit()
	_check(_ap(bm) == 0, "活动战斗中修改器清空按钮设为 0")
	tuner.get("_ap_refill_button").pressed.emit()
	_check(_ap(bm) == int(bm._combat_tuning.max_action_points), "活动战斗中修改器立即回满按钮恢复至最大 AP")
	tuner._set_panel_open(false)
	_check(not tuner.visible and not paused and bm.is_battle_active, "战斗中打开再关闭修改器后恢复暂停前状态、战斗仍激活且未错误解除战斗内部锁")

	# 结束战斗并清理远征，恢复全局 Entry Manager 由 _cleanup_all 完成
	bm._finalize_battle_end(true)
	for i in 3:
		await process_frame
	if current_scene != null and is_instance_valid(current_scene):
		current_scene.queue_free()
		current_scene = null
	for i in 5:
		await process_frame


# ---------------------------------------------------------------------------
# I. 悬停 AP 预览与 HUD 细节规则（纯净无外部干预下预览与实际结算一致）
# ---------------------------------------------------------------------------
func _test_i_hover_preview_and_hud():
	_begin_section("I_悬停预览与HUD细节")
	# 受控手牌：1003 致命斩击（cost 2, time 30）、1004 快砍（cost 1, time 10）、0 费测试牌（cost 0, time 20）
	var zero_c = _make_card_data(9201, CardData.CardType.UTILITY, 0, 0, 20)
	var extra = {9201: zero_c}
	var t = CombatTuningScript.create_defaults()
	t.initial_hand_size = 3
	t.hand_limit = 3
	t.max_action_points = 5
	t.initial_action_points = 5
	var ctx = _make_bm([1003, 1004, 9201], t, 1001, true, true, extra)
	var bm = ctx.bm
	await _wait_hand_idle(bm)
	var hud = bm.combat_hud

	# 场景结构：无 Stamina/Mana 节点，ActionPointPips 唯一
	_check(hud.get_node_or_null("PlayerInformation/StaminaPips") == null and hud.get_node_or_null("PlayerInformation/ManaPips") == null and hud.action_point_pips != null, "HUD 场景单一 ActionPointPips 区域且无残留体力/法力节点")

	# 设当前 AP=3、进度 30/40（直接由权威 EntityManager 设置余额并推进 30 逻辑时间）
	_set_ap(bm, 3)
	bm.entity_manager.advance_player_resource_regeneration(30)
	bm._refresh_hud()
	_check(_ap(bm) == 3 and is_equal_approx(_prog(bm), 30.0), "前置状态 AP=3/5、进度=30/40")

	# 真实鼠标悬停致命斩击（cost 2, time 30）：预期支付 2 -> 1，推进 30 进度 30+30=60 跨 40 -> +1 恢复，余量进度 20 -> 剩余 AP 2
	var rc_1003 = _find_hand_rc(bm, 1003)
	var ui_1003 = _find_card_ui(bm, rc_1003)
	_push_mouse_motion(ui_1003.get_global_rect().get_center())
	_check(await _wait_until(func() -> bool: return bm._hovered_runtime_card == rc_1003, 60), "真实鼠标移入手牌触发悬停并进入预览")
	await process_frame
	var pv: Dictionary = bm.get_action_point_preview()
	_check(bool(pv.active) and pv.card_id == 1003 and int(pv.current_ap) == 3 and int(pv.cost) == 2 and int(pv.time_cost) == 30 and int(pv.paid) == 2 and int(pv.restored) == 1 and int(pv.remaining) == 2 and absf(float(pv.remaining_progress) - 20.0) < 0.001 and bool(pv.can_afford), "悬停 AP 预览精确计算费用/实际支付/预计恢复/预计剩余/余量进度：%s" % str(pv))
	_check(hud.get_action_point_preview_text().contains("3 -> 2") and hud.get_action_point_preview_text().contains("+1") and hud.action_point_value_label.text == "3 / 5", "HUD 悬停预览文本显示 3 -> 2 与 +1，当前数值标签仍显示真实 3 / 5（未误改当前值）")
	_check(bm.combat_hud.recovery_bar.visible and is_equal_approx(float(bm.combat_hud.recovery_bar.max_value), 40.0) and is_equal_approx(float(bm.combat_hud.recovery_bar.value), 30.0), "AP 未满且恢复量 >0 时恢复条显示 30/40 比例")

	# 预览完全不修改任何游戏状态
	var hand_before_hover = bm.card_manager.hand_pile.duplicate()
	var draw_before_hover = bm.card_manager.draw_pile.duplicate()
	var disc_before_hover = bm.card_manager.discard_pile.duplicate()
	var ap_before_hover = _ap(bm)
	var prog_before_hover = _prog(bm)
	var time_before_hover = bm.timeline.current_time
	var buffs_before_hover = rc_1003.active_buffs.size()
	for i in 5:
		bm._on_card_hover_changed(rc_1003)
		var _tmp = bm.get_action_point_preview()
	_check(_ap(bm) == ap_before_hover and is_equal_approx(_prog(bm), prog_before_hover) and bm.timeline.current_time == time_before_hover and bm.card_manager.hand_pile == hand_before_hover and bm.card_manager.draw_pile == draw_before_hover and bm.card_manager.discard_pile == disc_before_hover and rc_1003.active_buffs.size() == buffs_before_hover, "重复读取悬停预览不修改 AP、进度、时间、牌堆或 Buff")

	# 预览与实际结算一致（无外部干预：行动队列为空）：真实点击刚悬停的牌
	_click_runtime_card(bm, rc_1003, MOUSE_BUTTON_LEFT)
	_check(await _await_battle_idle(bm), "悬停后实际打出致命斩击结算完成")
	_check(_ap(bm) == int(pv.remaining) and absf(_prog(bm) - float(pv.remaining_progress)) < 0.001, "无外部干预时实际结算 AP 与恢复进度与悬停预览完全一致（AP=%d 进度=%.2f）" % [_ap(bm), _prog(bm)])
	_check(bm.get_action_point_preview().active == false and not hud.get_action_point_preview_text().contains("->"), "出牌后悬停预览立即清除")

	# 费用不足预览与不足状态显示，点击实际拒绝，其他牌不禁用
	bm._on_card_hover_changed(null)
	_set_ap(bm, 1)
	# 手牌剩 1004(cost 1) 和 9201(cost 0)，再补一张 1001(cost 2)？用手牌中无 1001，改用给 1004 加 +2 费用 Buff 变 cost 3 > AP 1
	var rc_1004 = _find_hand_rc(bm, 1004)
	rc_1004.add_buff(CardBuff.new("test_raise_cost", "resource_cost", CardBuff.ModifierType.ADD, 2.0, -1, -1))
	bm._on_card_hover_changed(rc_1004)
	await process_frame
	var pv_ins: Dictionary = bm.get_action_point_preview()
	_check(bool(pv_ins.active) and not bool(pv_ins.can_afford) and int(pv_ins.cost) == 3 and int(pv_ins.paid) == 0 and hud.get_action_point_preview_text().contains("行动力不足"), "AP=1 悬停费用 3 的牌显示不足预览与 insufficient 文本")
	_check(hud.action_point_preview_label.has_theme_color_override("font_color"), "费用不足预览使用受控警示色覆盖，正常文字仍走 Ink 白字")

	# 费用 Buff 变化时预览同步更新（把 +2 移除 -> 恢复 cost 1 可支付）
	rc_1004.consume_action_event() # count_left=-1 不移除；用时间/直接移除 buff 验证费用刷新
	rc_1004.active_buffs.clear()
	rc_1004.stats_updated.emit()
	bm._on_card_hover_changed(rc_1004)
	await process_frame
	_check(int(bm.get_action_point_preview().cost) == 1 and bool(bm.get_action_point_preview().can_afford), "费用 Buff 变化后悬停预览费用与可支付状态立即更新")

	# 切换悬停与离开清理：悬停 A(1004) -> 悬停 B(9201) -> 离开(null)
	var rc_9201 = _find_hand_rc(bm, 9201)
	bm._on_card_hover_changed(rc_9201)
	var pv_b: Dictionary = bm.get_action_point_preview()
	_check(pv_b.card_id == 9201 and int(pv_b.cost) == 0, "快速切换悬停对象立即更新为新手牌预览")
	bm._on_card_hover_changed(null)
	_check(not bool(bm.get_action_point_preview().active) and not hud.get_action_point_preview_text().contains("->"), "悬停离开立即清除卡牌预览且不留上一张牌数据")

	# 满额上限截断预览：当前 AP=4, 进度 35/40，打出 0 费耗时 20 牌 -> 扣 0，进度 35+20=55 跨 40 -> 到 5 满额，进度清零而非保留 15
	bm.refill_action_points() # 先回满清空旧恢复进度归零
	bm.set_current_action_points(3)
	bm.entity_manager.advance_player_resource_regeneration(35)
	bm.set_current_action_points(4)
	_check(_ap(bm) == 4 and is_equal_approx(_prog(bm), 35.0), "满额预览前置 AP=4/5、进度=35/40")
	bm._on_card_hover_changed(rc_9201)
	var pv_cap: Dictionary = bm.get_action_point_preview()
	_check(int(pv_cap.remaining) == 5 and int(pv_cap.restored) == 1 and is_zero_approx(float(pv_cap.remaining_progress)), "预览正确处理达到上限后清空进度、溢出舍弃（剩余 5、恢复 +1、余量进度 0）")
	bm._on_card_hover_changed(null)

	# 无限 AP 预览实际支付为 0：当前 AP=1、开启无限 AP 悬停 cost 1 快砍 -> paid=0，恢复按未扣费计算
	_set_ap(bm, 1)
	bm.set_debug_modifiers(_bflags({"action_points": true}))
	bm._on_card_hover_changed(rc_1004)
	var pv_inf: Dictionary = bm.get_action_point_preview()
	_check(bool(pv_inf.active) and int(pv_inf.paid) == 0 and bool(pv_inf.can_afford) and bool(pv_inf.infinite), "无限 AP 下预览实际支付 paid=0 且可支付")
	bm.set_debug_modifiers(_bflags({"action_points": false}))
	bm._on_card_hover_changed(null)

	# 进入弃牌模式清除预览
	_set_ap(bm, 3)
	bm._on_card_hover_changed(rc_1004)
	bm.card_manager.player_hand_deck.set_discard_mode(true)
	await process_frame
	_check(not bool(bm.get_action_point_preview().active), "进入弃牌模式时悬停预览立即失效")
	bm.card_manager.player_hand_deck.set_discard_mode(false)

	# 修改器改变参数与 AP 改变时预览更新/清除且 HUD 同步
	bm._on_card_hover_changed(rc_1004)
	var nt = t.clone()
	nt.max_action_points = 7
	bm.apply_combat_tuning(nt)
	_check(not bool(bm.get_action_point_preview().active) and hud.action_point_pips.get_child_count() == 7, "修改器调参清除旧悬停预览并立即刷新 HUD 最大菱形数")

	# 高 AP 上限自适应（1、10、20、30 与回落）不越界、不重叠周边控件
	var btn_rects = [hud.draw_button.get_global_rect(), hud.discard_button.get_global_rect(), hud.advance_button.get_global_rect()]
	var hp_rect: Rect2 = hud.player_hp_bar.get_global_rect()
	for mx_test in [1, 10, 20, 30]:
		bm.set_current_action_points(mini(3, mx_test))
		var th = t.clone()
		th.max_action_points = mx_test
		th.initial_action_points = mini(3, mx_test)
		bm.apply_combat_tuning(th)
		await process_frame
		await process_frame
		bm._refresh_hud()
		var states: Array = hud.get_action_point_pip_states()
		_check(hud.action_point_pips.get_child_count() == mx_test and states.size() == mx_test, "最大 AP=%d 时动态菱形节点数精确等于 %d（非固定 5 个）" % [mx_test, mx_test])
		# 检查可视菱形变换后包围点落在 ActionPointPips 基准区域内且不与按钮/血条重叠
		var overlap = false
		for child in hud.action_point_pips.get_children():
			var diamond: Control = (child as Control).get_node_or_null("Diamond") as Control
			if diamond == null:
				continue
			var center: Vector2 = diamond.get_global_transform_with_canvas().origin
			for br in btn_rects:
				if br.has_point(center):
					overlap = true
			if hp_rect.has_point(center):
				overlap = true
			if center.x < 0.0 or center.x > root.get_visible_rect().size.x or center.y < 0.0 or center.y > root.get_visible_rect().size.y:
				overlap = true
		_check(not overlap, "最大 AP=%d 时所有菱形中心均在窗口内且不遮挡血量或三个行动按钮" % mx_test)

	# 恢复进度条：满额隐藏并清零、amount=0 隐藏、真实时间流逝不自行增长
	var th0 = t.clone()
	th0.max_action_points = 5
	th0.recovery_amount = 1
	th0.recovery_interval = 40
	bm.apply_combat_tuning(th0)
	_set_ap(bm, 5)
	bm._refresh_hud()
	_check(not hud.recovery_bar.visible and is_zero_approx(float(hud.recovery_bar.value)), "AP 满额时恢复条隐藏且 value 清零无虚假进度")
	_set_ap(bm, 2)
	bm.entity_manager.advance_player_resource_regeneration(10)
	bm._refresh_hud()
	var bar_v = float(hud.recovery_bar.value)
	await create_timer(0.15, true, false, true).timeout
	_check(hud.recovery_bar.visible and is_equal_approx(bar_v, 10.0) and is_equal_approx(float(hud.recovery_bar.value), 10.0), "恢复条只随逻辑时间更新，现实时间流逝不自行增长")

	th0.recovery_amount = 0
	bm.apply_combat_tuning(th0)
	bm._refresh_hud()
	_check(not hud.recovery_bar.visible and is_zero_approx(float(hud.recovery_bar.value)), "AP 未满但单次恢复量为 0 时恢复条隐藏不误导玩家")

	# 费用不足短暂提示自动消退（不反复刷屏）
	hud.ap_feedback_duration = 0.2
	bm._notify_ap_insufficient()
	_check(hud.get_action_point_preview_text().contains("行动力不足"), "触发 AP 不足提示立即显示")
	await create_timer(0.35, true, false, true).timeout
	_check(not hud.get_action_point_preview_text().contains("行动力不足"), "AP 不足提示在短暂持续时间后自动消退")

	# 卡牌离开手牌时预览清除（主动弃掉正在预览的卡）
	_set_ap(bm, 5)
	var rc_leave = bm.card_manager.hand_pile[0]
	bm._on_card_hover_changed(rc_leave)
	bm.request_discard_card(rc_leave)
	bm._refresh_hud()
	_check(not bool(bm.get_action_point_preview().active) and bm._hovered_runtime_card == null, "卡牌离开手牌后预览清除且悬停引用清空")

	# 战斗结束清除预览与进度条
	bm.set_presentation_ready(true)
	_set_ap(bm, 3)
	bm._refresh_hud()
	bm._finalize_battle_end(true)
	await process_frame
	_check(not bool(bm.get_action_point_preview().active) and not hud.recovery_bar.visible and not hud.is_visible_in_tree(), "战斗结束后预览清除、恢复条隐藏且战斗 UI 整体关闭")
	await _free_bm(bm)

	# 战斗中止（未开放表现阶段 abort_pending_battle）清理预览与活动 AP（独立单独实例）
	var abort_host = (load(BATTLE_SCENE) as PackedScene).instantiate()
	root.add_child(abort_host)
	_temp_bms.append(abort_host)
	var deck_abort: Array[CardInstance] = []
	for i in 8:
		deck_abort.append(CardInstance.new(1004, _templates()[1004], "ab_%d_%d" % [OS.get_process_id(), i]))
	_check(abort_host.start_battle(deck_abort, EntityData.new("player", "p"), 1001) and abort_host.is_battle_active and not abort_host.is_presentation_ready(), "准备阶段战斗已启动但未开放表现")
	_check(abort_host.abort_pending_battle() and not abort_host.is_battle_active and not bool(abort_host.entity_manager.get_action_point_snapshot().session_active), "abort_pending_battle 中止准备战斗并清理活动 AP 状态")
	await _free_bm(abort_host)

	# 两个 BattleManager 实例各自拥有独立 combat.csv Translation 注册，释放其中一个不影响另一个与基线计数
	var base_tr = TranslationServer.get_translations().size()
	var host_a = (load(BATTLE_SCENE) as PackedScene).instantiate()
	var host_b = (load(BATTLE_SCENE) as PackedScene).instantiate()
	root.add_child(host_a)
	root.add_child(host_b)
	_check(TranslationServer.get_translations().size() == base_tr + 4, "两个独立 BattleManager 各注册自身 combat.csv 翻译（共 2×2=4 个 Translation）")
	_check(String(TranslationServer.translate(StringName("combat.ap.name"))) == "行动力", "combat.csv 中文行动力翻译经原生 TranslationServer 生效")
	host_a.queue_free()
	await process_frame
	_check(TranslationServer.get_translations().size() == base_tr + 2 and String(TranslationServer.translate(StringName("combat.ap.name"))) == "行动力", "释放其中一个 BattleManager 只注销其自身翻译，另一个仍正常提供 combat 翻译")
	host_b.queue_free()
	await process_frame
	_check(TranslationServer.get_translations().size() == base_tr, "两个 BattleManager 全部释放后 combat 翻译精确注销、回到基线且无残留")
