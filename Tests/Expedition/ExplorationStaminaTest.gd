## E01 探索体力专项：验证跨帧时间、耗尽锁、移动输入与远征界面集成。
## 仅在隔离 CLI 环境运行，使用内存武器和本轮独占的移动预设。
extends SceneTree

const Stamina = preload("res://ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/ExplorationStamina.gd")
var _preset := "user://e01_movement_%d_%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
var _checks := 0
var _failed := 0


# 等待 Autoload 完成启动后再建立独立场景。
func _initialize() -> void:
	_run.call_deferred()


# 汇总断言并保留失败上下文。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failed += 1
		push_error("[ExplorationStaminaTest] " + label)


# 使用不同物理帧率核对消耗、普通恢复、耗尽锁及再次起跑时间。
func _test_timing(hz: int) -> void:
	var model := Stamina.new()
	var dt := 1.0 / hz
	var config := Stamina.defaults()
	_check(model.initialize(config), "初始化")
	for i in 6 * hz:
		model.advance(dt, true, true)
	_check(not model.can_sprint() and model.build_snapshot().flashing, "耗尽 %d" % hz)
	for i in 3 * hz:
		model.advance(dt, false, true)
	_check(not model.build_snapshot().flashing and is_zero_approx(model.build_snapshot().current), "耗尽等待 %d" % hz)
	for i in ceili(1.25 * hz) - 1:
		model.advance(dt, false, true)
	_check(not model.can_sprint(), "不足半格禁止起跑")
	model.advance(dt, false, true)
	_check(model.can_sprint(), "达到半格后解锁")
	model.advance(0.5, true, true)
	_check(model.can_sprint() and model.build_snapshot().current < 25, "连续奔跑可低于起跑门槛")
	var before: float = model.build_snapshot().current
	model.advance(1.5, true, false)
	_check(not model.can_sprint() and not model.build_snapshot().flashing, "停跑后不足门槛不能重启且不闪红")
	_check(is_equal_approx(model.build_snapshot().current, before), "原地按键不扣体力")
	model.advance(0.75, false, true)
	_check(is_equal_approx(model.build_snapshot().current, before + 5.0), "扣除跨帧等待后按剩余时间恢复")
	model.advance((25.0 - model.build_snapshot().current) / config.regen, true, true)
	_check(model.can_sprint() and is_equal_approx(model.build_snapshot().current, 25.0), "低于门槛时按住仍恢复，到门槛解锁")
	model.advance(99.0, false, false)
	_check(model.build_snapshot().current == 150.0, "站立恢复上限")
	config.segments = 5
	_check(model.initialize(config), "初始化五格")
	for i in 10 * hz:
		model.advance(dt, true, true)
	_check(not model.can_sprint(), "五格持续奔跑十秒")
	model.restore_full()
	_check(model.can_sprint() and model.build_snapshot().current == 250.0, "回满解除耗尽")
	for invalid in [0, 6, 3.5, INF, NAN, "5", null]:
		config.segments = invalid
		_check(not model.apply_config(config) and model.get_config().segments == 5, "拒绝非法配置")
	config = Stamina.defaults()
	config.empty_delay = 0.0
	_check(model.apply_config(config) and model.build_snapshot().current == 150.0, "缩减格数截断")
	model.advance(6.0, true, true)
	model.advance(0.1, false, true)
	_check(is_equal_approx(model.build_snapshot().current, 2.0), "零延迟直接恢复")


# 投递控制器读取的物理按键。
func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


# 场景使用正式移动信号、控制器和修改器，不加载玩家档。
func _run() -> void:
	await process_frame
	var runtime := ProjectSettings.globalize_path("res://.ai/runtime/").replace("\\", "/").to_lower()
	if not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(runtime.trim_suffix("/") + "/"):
		push_error("[ExplorationStaminaTest] 要求隔离 CLI 环境")
		quit(1)
		return
	print("[ExplorationStaminaTest] PID=", OS.get_process_id())
	for hz in [30, 60, 120]:
		_test_timing(hz)
	var exp = load("res://ExpeditionSystem/ExpeditionSystem.tscn").instantiate()
	var em = exp.get_node("ExpeditionManager")
	em.enable_test_loot_layout = false
	exp.get_node("RuntimeTuner").set("_movement_path", _preset)
	var world = exp.get_node("WorldSystem")
	var bp := MapBlueprint.new()
	bp.use_legacy_room_count = true
	bp.base_room_count = 3
	bp.count_variance = 0.0
	bp.min_total_cells = -1
	bp.max_total_cells = -1
	bp.enemy_spawn_chance = 0.0
	world.default_blueprint = bp
	var weapons: Dictionary = root.get_node("AllWeaponData").get_weapons()
	var weapon := WeaponInstance.create_starting(weapons.values()[0], root.get_node("AllCardData").get_cards())
	var request := ExpeditionInitializationRequest.new(weapon, 2000, 5000)
	_check(exp.initialize_player_data(request).succeeded, "玩家初始化")
	root.add_child(exp)
	current_scene = exp
	for i in 5:
		await physics_frame
	var bar: Control = em.stamina_bar
	_check(bar.visible and bar.mouse_filter == Control.MOUSE_FILTER_IGNORE, "探索条可见且不拦截鼠标")
	_check(world.set_debug_stamina(Stamina.defaults(), true), "采用标准配置")
	_key(KEY_SHIFT, true)
	_key(KEY_W, true)
	for i in 12:
		await physics_frame
	_key(KEY_W, false)
	_key(KEY_SHIFT, false)
	var current: float = world.get_stamina_snapshot().current
	_check(current < 150 and current > 135, "真实 Shift+W 扣除体力")
	_check(world.begin_exploration_modal(), "开启模态")
	world.player_visual.movement_resolved.emit(4.0, false, false)
	await process_frame
	await process_frame
	_check(not bar.visible and world.get_stamina_snapshot().current == current, "模态冻结并隐藏")
	world.end_exploration_modal(true)
	_check(world.begin_expedition_map(), "打开地图")
	world.player_visual.movement_resolved.emit(5.0, false, false)
	_check(world.get_stamina_snapshot().current == current, "地图冻结")
	world.end_expedition_map(true)
	for mode: String in ["preparing_battle", "battle"]:
		_check(world.player_visual.change_mode(mode), "进入" + mode)
		world.player_visual.movement_resolved.emit(5.0, false, false)
		_check(world.get_stamina_snapshot().current == current, "遇敌和战斗不推进")
	_check(world.player_visual.change_mode("explore"), "回到探索")
	world.player_visual.movement_resolved.emit(7.0, true, true)
	_check(bar.get("_flashing") and not world.player_visual.player.get("_sprint_allowed"), "耗尽同步控制与警示")
	world.player_visual.movement_resolved.emit(3.5, false, true)
	_check(not bar.get("_flashing") and not world.player_visual.player.get("_sprint_allowed"), "恢复时停止闪烁，起跑锁保持")
	world.player_visual.movement_resolved.emit(0.75, false, true)
	_check(world.player_visual.player.get("_sprint_allowed"), "起跑资格恢复")
	# 持续按键下从耗尽到行走恢复，再由控制器自动切回奔跑。
	world.player_visual.movement_resolved.emit(3.0, true, true)
	_key(KEY_SHIFT, true)
	_key(KEY_W, true)
	await physics_frame
	_check(world.get_stamina_snapshot().current == 0.0, "耗尽强制行走")
	world.player_visual.movement_resolved.emit(4.25, false, true)
	var resumed: float = world.get_stamina_snapshot().current
	await physics_frame
	_check(world.get_stamina_snapshot().current < resumed, "保持 Shift 自动起跑")
	_key(KEY_SHIFT, false)
	await physics_frame
	var stopped_at: float = world.get_stamina_snapshot().current
	_check(not world.player_visual.player.get("_sprint_allowed"), "低于门槛松开 Shift 立即撤销起跑许可")
	_key(KEY_SHIFT, true)
	await physics_frame
	_check(world.get_stamina_snapshot().current == stopped_at, "立即重按 Shift 无法绕过门槛")
	var adjusted := Stamina.defaults()
	adjusted.restart = 10
	_check(world.set_debug_stamina(adjusted) and world.player_visual.player.get("_sprint_allowed"), "调低门槛立即生效")
	_check(world.set_debug_stamina(Stamina.defaults()) and not world.player_visual.player.get("_sprint_allowed"), "调高门槛立即生效")
	_key(KEY_SHIFT, false)
	_key(KEY_W, false)
	await _test_wall(world)
	_test_tuner(em, world)
	await _test_ap_stamina_isolation(em, world)
	current_scene = null
	exp.queue_free()
	await process_frame
	await process_frame
	print("EXPLORATION_STAMINA_RESULT checks=%d failures=%d" % [_checks, _failed])
	quit(1 if _failed else 0)


# 用独立碰撞墙截停真实角色，持续按住前进和 Shift 不能继续扣体力。
func _test_wall(world) -> void:
	var player: CharacterBody3D = world.player_visual.player
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(4.0, 4.0, 0.25)
	collision.shape = shape
	wall.add_child(collision)
	world.add_child(wall)
	wall.global_transform = player.global_transform.translated_local(Vector3(0, 1, -1.0))
	world.restore_debug_stamina()
	_key(KEY_SHIFT, true)
	_key(KEY_W, true)
	for i in 25:
		await physics_frame
	var left: float = world.get_stamina_snapshot().current
	var pos := player.global_position
	for i in 10:
		await physics_frame
	_key(KEY_W, false)
	_key(KEY_SHIFT, false)
	_check(left < 150 and player.global_position.distance_to(pos) < 0.001, "已被真实碰撞墙截停")
	_check(world.get_stamina_snapshot().current == left, "顶墙不再扣除体力")
	wall.queue_free()


# 验证修改器输入、回满、恢复默认与两代移动预设，已有预设原样保护。
func _test_tuner(em, world) -> void:
	var tuner = em.runtime_tuner
	tuner._set_panel_open(true)
	tuner._select_category(2)
	_check(paused and tuner.visible, "打开修改器")
	var rows: Dictionary = tuner._movement_rows
	for key: String in Stamina.LIMITS:
		_check(rows.has(key) and rows[key].get_node("Slider").editable, key)
	rows.segments.get_node("Slider").value = 5
	rows.drain.get_node("Header/Number").value = 30
	tuner.stamina_restore_requested.emit()
	_check(world.get_stamina_snapshot().current == 250.0 and world.get_debug_stamina().config.drain == 30, "修改器五格及回满")
	_check(tuner._stamina_summary.text.contains("8.33"), "试算时间")
	var bar = em.stamina_bar
	var original: Dictionary = bar.get_style()
	_check(bar._split == 0.5 and bar._segments == 5, "五格保留左侧 25+25")
	for threshold in [1, 15, 50, 25]:
		rows.restart.get_node("Slider").value = threshold
		_check(is_equal_approx(bar._split, threshold / 50.0), "分隔跟随门槛 %d" % threshold)
	var controls: Dictionary = tuner._bar_rows
	tuner._group.item_selected.emit(3)
	_check(tuner._player.current_tab == 4 and tuner._player.visible, "探索下拉进入移动与体力")
	tuner._group.item_selected.emit(5)
	tuner._page.item_selected.emit(1)
	_check(tuner._player.current_tab == tuner._player.get_tab_count() - 1 and tuner._player.visible, "界面下拉进入体力条")
	controls.width.get_node("Slider").value = 100
	controls.height.get_node("Slider").value = 16
	controls.bottom.get_node("Slider").value = 80
	controls.fill.get_node("Header/Color").color_changed.emit(Color.RED)
	_check(bar.offset_bottom == -80 and bar.offset_top == -96 and bar.get_style().width == 100
		and bar.get_style().fill == Color.RED, "体力条实时调整尺寸与颜色")
	var bad: Dictionary = bar.get_style()
	bad.width = INF
	_check(not bar.apply_style(bad) and bar.get_style().width == 100, "非法样式不覆盖")
	var base = load("res://addons/runtime_tuner/RuntimeTuner.tscn").instantiate()
	base.visual_only = true
	base.world_visual = tuner.world_visual
	root.add_child(base)
	_check(base._visual_controls_ready and base._bar_rows.is_empty() and base._player.get_tab_count() == 0
		and not base._navigation.has("战斗") and not base._navigation.has("行动力") and base._ap_tab_index == -1 and base._hand_tab_index == -1, "基地 visual_only 模式不创建玩家调节项也不开放战斗/行动力调参导航")
	base.queue_free()
	if not FileAccess.file_exists(_preset):
		var legacy := ConfigFile.new()
		legacy.set_value("movement", "walk", 3.5)
		legacy.set_value("movement", "sprint", 6.5)
		_check(legacy.save(_preset) == OK, "写入隔离旧预设")
		_check(tuner.load_movement_settings() == {"walk": 3.5, "sprint": 6.5}, "旧预设兼容")
		tuner._save_movement_settings()
		var saved: Dictionary = tuner.load_movement_settings()
		var speeds: Dictionary = world.get_debug_movement_speeds()
		_check(saved.get("stamina_bar") == bar.get_style(), "体力条样式预设往返")
		_check(saved.get("stamina") == world.get_debug_stamina().config
			and saved.walk == speeds.walk and saved.sprint == speeds.sprint, "移动预设往返")
		_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(_preset)) == OK, "清理独占预设")
	tuner._edits.back().pressed.emit()
	_check(bar.get_style() == original and bar.offset_bottom == -50 and bar.offset_top == -60, "恢复默认样式")
	tuner._reset_movement()
	_check(world.get_debug_stamina().config == Stamina.defaults(), "恢复默认值")
	tuner._set_panel_open(false)
	_check(not paused, "关闭修改器")


# R02 战斗 AP 与探索体力严格双向隔离：消耗/恢复/调参互不改写对方余额、进度、上限或样式。
func _test_ap_stamina_isolation(em, world) -> void:
	var bar = em.stamina_bar
	world.restore_debug_stamina()
	world.set_debug_stamina(Stamina.defaults(), true)
	for i in 8:
		world.player_visual.movement_resolved.emit(4.0, false, false)
	var exp_before: Dictionary = world.get_stamina_snapshot().duplicate(true)
	var bar_style_before: Dictionary = bar.get_style()
	var bar_split_before: float = bar._split

	var bm = em.battle_manager
	bm.action_transition_delay = 0.0
	var cards: Dictionary = root.get_node("AllCardData").get_cards()
	var deck: Array[CardInstance] = []
	for i in 10:
		deck.append(CardInstance.new(1004, cards[1004], "iso_ap_%d_%d" % [OS.get_process_id(), i]))
	var ed := EntityData.new("player", "player")
	ed.max_hp = 100.0
	ed.current_hp = 100.0
	_check(bm.start_battle(deck, ed, 1001), "隔离 AP 战斗正常启动")
	bm.set_presentation_ready(true)
	bm.timeline.action_line.clear()
	bm.entity_manager.has_enemy_actions = false
	var ap_start: int = bm.entity_manager.get_player_action_points()

	# 战斗内等待推进 AP 恢复（探索体力应完全不动）
	bm.request_advance_time()
	for i in 10:
		await process_frame
		if not bm.timeline.is_advancing:
			break
	bm.apply_combat_tuning(CombatTuning.create_defaults())
	bm.set_current_action_points(0)
	bm.refill_action_points()
	var exp_after: Dictionary = world.get_stamina_snapshot()
	_check(is_equal_approx(float(exp_after.current), float(exp_before.current)) and int(exp_after.maximum) == int(exp_before.maximum) and int(exp_after.segments) == int(exp_before.segments) and bar.get_style() == bar_style_before and bar._split == bar_split_before, "战斗 AP 消耗/等待恢复/调参/清空/回满均不改变探索体力与体力条")
	_check(ap_start == 5, "战斗 AP 初始独立为 5")

	# 探索体力变化也不影响战斗 AP（直接在探索侧推进体力模型快照对照战斗 AP 前后）
	bm.set_current_action_points(2)
	var ap_before_exp: int = bm.entity_manager.get_player_action_points()
	world.set_debug_stamina({"segments": 4, "drain": 30.0, "regen": 20.0, "rest_delay": 1.0, "empty_delay": 2.0, "restart": 20.0}, true)
	_check(bm.entity_manager.get_player_action_points() == ap_before_exp, "调整探索体力参数与当前值不改变战斗 AP 余额")

	bm._finalize_battle_end(true)
	await process_frame
	world.set_debug_stamina(Stamina.defaults(), true)
	world.restore_debug_stamina()
