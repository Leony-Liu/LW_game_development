## 验证远征正式战利品从初始房预览、拾取、转存、撤离入库到基地分解的完整链路。
## 覆盖空箱、写盘失败重试、切场重试防重复、储物箱满载、仓库超重、调试与死亡返回。
## 仅使用 PID 独占测试槽与独立 SaveManager/Manager；结束时恢复入口、清理场景和全部测试文件。
extends SceneTree

const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const LootContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")
const Settlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")
const ExtractionEvent = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionRequestedEvent.gd")
const RejectionRequest = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionRejectionRequest.gd")
const LootPickupScript = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd")
const CONFIG = preload("res://Scripts/NewGame.tres")

const EXPEDITION_PATH := "res://ExpeditionSystem/ExpeditionSystem.tscn"
const BASE_PATH := "res://BaseSystem/Base.tscn"

const SHIELD := &"core:loot/iron_bound_shield"
const HAMMER := &"core:loot/discarded_hammer"
const BOWL := &"core:loot/wooden_bowl"
const HELMET := &"core:loot/damaged_knight_helmet"
const BACKPACK := &"core:loot/damaged_travel_backpack"
const CLOAK := &"core:loot/old_cloak"
const STATUE := &"core:loot/wooden_statue"
const CANDLESTICK := &"core:loot/iron_candlestick"
const WOOD := &"core:material/wood"
const IRON := &"core:material/iron"
const STEEL := &"core:material/steel"
const LEATHER := &"core:material/leather"
const CLOTH := &"core:material/cloth"
const SMALL_C := &"core:consumable/small_syringe"
const MEDIUM_C := &"core:consumable/medium_syringe"
const LARGE_C := &"core:consumable/large_syringe"
const SPECIAL_C := &"core:consumable/special_syringe"
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const RackContracts06 = preload("res://PlayerLoadoutSystem/weapon_rack_contracts.gd")
const ExpConsumableContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")
const MapContracts = preload("res://ExpeditionSystem/Scripts/WorldMapContracts.gd")
const ConsumableCalcScript = preload("res://PlayerLoadoutSystem/consumable_calculator.gd")

const BASELINE_MATERIALS := {WOOD: 3, IRON: 5, STEEL: 7, LEATHER: 11, CLOTH: 13}
const BASELINE_GOLD := 42
const MATERIALS_AFTER_DISMANTLE := {WOOD: 17, IRON: 17, STEEL: 7, LEATHER: 11, CLOTH: 13}
const MATERIALS_AFTER_RELIEF := {WOOD: 23, IRON: 21, STEEL: 7, LEATHER: 11, CLOTH: 13}
const OLD_ITEM_NAMES := ["黄金高脚杯", "测试用混合零件包"]

var _checks := 0
var _failures := 0
var _storage: Storage
var _player: Manager
var _slot := ""
var _path := ""
var _entry: Node
var _gm: Node
var _original_manager
var _catalog
var _loot_defs := {}
var _material_defs := {}
var _loot_ids: Array[StringName] = []
var _material_ids: Array[StringName] = []
var _exp
var _exp_manager
var _base: Node3D
var _base_script: GDScript
var _manager_script: GDScript
var _world_script: GDScript
var _terminal_active := 0
var _terminal_extracting := 1
var _terminal_extracted := 3
var _terminal_dead := 2
var _world_explore := 1
var _world_preparing := 2
var _world_battle := 3
var _placed_meta: StringName = &"_expedition_test_loot_placed"
var _loot_y := 0.1
var _base_recipes: Dictionary = {}
var _med_loop_completed := false
var _med_05d_done := false
var _w06_completed := false


func _initialize() -> void:
	_run.call_deferred()


# 记录断言，预期业务拒绝不写 push_error；失败后继续统计其余检查。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[ExpeditionLootTest] " + label)


# 输出场景里程碑，便于从真实运行日志定位失败所处阶段。
func _note(text: String) -> void:
	print("[ExpeditionLootTest] " + text)


# 隔离环境准备、场景执行与结果输出。
func _run() -> void:
	var runtime := ProjectSettings.globalize_path("res://.ai/runtime/").replace("\\", "/").to_lower()
	var user := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not user.begins_with(runtime.trim_suffix("/") + "/"):
		push_error("[ExpeditionLootTest] 必须通过隔离 CLI 运行。")
		quit(1)
		return
	_slot = "expedition_loot_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_path = Storage.SAVE_DIR + _slot + ".json"
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix) or DirAccess.dir_exists_absolute(_path + suffix):
			push_error("[ExpeditionLootTest] 测试槽位路径已被占用。")
			quit(1)
			return
	_check(OS.is_debug_build(), "以调试构建运行（开发测试布局需要）")
	_catalog = root.get_node("ContentCatalog")
	_loot_ids = _catalog.get_loot_ids()
	_material_ids = _catalog.get_material_ids()
	for id in _loot_ids:
		_loot_defs[id] = _catalog.get_loot(id)
	for id in _material_ids:
		_material_defs[id] = _catalog.get_material(id)
	var consumable_defs := {}
	for id in _catalog.get_consumable_ids():
		consumable_defs[id] = _catalog.get_consumable(id)
	for id in _catalog.get_base_recipe_ids():
		_base_recipes[id] = _catalog.get_base_recipe(id)
	_check(_catalog.is_initialized() and _loot_defs.size() == 20 and _material_defs.size() == 5, "正式内容目录含 20 种战利品与 5 种材料")
	_storage = Storage.new()
	root.add_child(_storage)
	_player = Manager.new(
		_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		_loot_defs, _material_defs, CONFIG.initial_warehouse_limit_grams, consumable_defs, _base_recipes
	)
	_player._slot_id = _slot
	_entry = root.get_node("PlayerLoadoutSystem")
	_original_manager = _entry._manager
	_entry._manager = _player
	_gm = root.get_node("GameManager")
	_base_script = load("res://BaseSystem/Scripts/Base.gd") as GDScript
	# 运行时再加载依赖 Autoload 标识符的脚本，避免 --script 早期编译失败。
	_manager_script = load("res://ExpeditionSystem/Scripts/ExpeditionManager.gd") as GDScript
	_world_script = load("res://ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd") as GDScript
	var manager_consts: Dictionary = _manager_script.get_script_constant_map()
	var terminal_enum: Dictionary = manager_consts.get("TerminalState", {})
	_terminal_active = int(terminal_enum.get("ACTIVE", 0))
	_terminal_extracting = int(terminal_enum.get("EXTRACTING", 1))
	_terminal_extracted = int(terminal_enum.get("EXTRACTED", 3))
	_terminal_dead = int(terminal_enum.get("DEAD", 2))
	_placed_meta = manager_consts.get("TEST_LOOT_PLACED_META", &"_expedition_test_loot_placed")
	_loot_y = float(manager_consts.get("TEST_LOOT_Y", 0.1))
	var world_consts: Dictionary = _world_script.get_script_constant_map()
	var world_enum: Dictionary = world_consts.get("WorldState", {})
	_world_explore = int(world_enum.get("EXPLORE", 1))
	_world_preparing = int(world_enum.get("PREPARING_BATTLE", 2))
	_world_battle = int(world_enum.get("BATTLE", 3))
	if not _player.open_profile(CONFIG):
		_check(false, "创建隔离玩家档")
		await _cleanup()
		print("EXPEDITION_LOOT_RESULT checks=%d failures=%d" % [_checks, _failures])
		quit(1)
		return
	_check(_seed_materials_and_gold(), "写入隔离基线材料与原型黄金")
	_test_pure_contracts()
	var flow_ok: bool = await _scenario_empty_box_extraction()
	if flow_ok:
		flow_ok = await _scenario_core_loot_cycle()
	if flow_ok:
		flow_ok = await _scenario_storage_capacity_and_debug_return()
	if flow_ok:
		flow_ok = await _scenario_return_retry_and_duplicate_protection()
	if flow_ok:
		flow_ok = await _scenario_overweight_extraction_and_relief()
	if flow_ok:
		flow_ok = await _scenario_death_return_discards_loot()
	if flow_ok:
		flow_ok = await _scenario_consumable_carry_use_extract()
	if flow_ok:
		flow_ok = await _scenario_consumable_death_and_debug_paths()
	if flow_ok:
		flow_ok = await _scenario_consumable_edge_and_recovery()
	if flow_ok:
		flow_ok = await _scenario_battle_consumable_direct()
	if flow_ok:
		flow_ok = await _scenario_battle_consumables_e2e()
	if flow_ok:
		flow_ok = await _scenario_medical_station_loop()
		_check(_med_loop_completed, "05C 医疗制作全链路场景完整执行至末尾未被脚本错误中断")
	if flow_ok:
		flow_ok = await _scenario_medical_facility_05d()
		_check(_med_05d_done, "05D 远征医疗设施专项场景完整执行至末尾未被脚本错误中断")
	if flow_ok:
		flow_ok = await _scenario_chests()
		_check(flow_ok, "E04 物资箱流程执行完整")
	if flow_ok:
		_w06_completed = false
		flow_ok = await _scenario_weapon_rack_expedition_06()
		_check(flow_ok and _w06_completed, "06 武器架与远征入口全链路场景执行完整至末尾")
	if not flow_ok:
		_note("关键流程失败，后续场景未执行（详见上方失败断言）。")
	await _cleanup()
	_check(_entry._manager == _original_manager, "测试结束恢复 PlayerLoadoutSystem 原 Manager 引用")
	_check(current_scene == null, "测试结束已释放当前场景")
	_check(not FileAccess.file_exists(_path) and not FileAccess.file_exists(_path + ".tmp") and not FileAccess.file_exists(_path + ".bak")
		and not DirAccess.dir_exists_absolute(_path + ".tmp") and not DirAccess.dir_exists_absolute(_path + ".bak"), "清理独占测试槽位与临时/备份路径")
	print("EXPEDITION_LOOT_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


# 在无敌人的格内靠近实体，走真实提示、按键与模态路径。
func _open_chest(body: StaticBody3D) -> bool:
	var pos := body.to_global(Vector3(0, 0, 1.5))
	await _move_player_to_xz(pos.x, pos.z)
	_check(_exp_manager.world_manager.get_active_interaction_target() == body and _prompt_text().contains("打开物资箱"), "E04 F 提示定位箱体")
	_press_key(KEY_F)
	await process_frame
	return _exp_manager._chest_body == body and _exp_manager.conversion_storage_panel.visible


# 隔离地图强制两档掉落边界，检查重开、跨箱、部分取出、满包与实际撤离。
func _scenario_chests() -> bool:
	_note("E04 普通物资箱")
	if not await _seed_and_start_med_expedition({}, {SMALL_C: 8}, []):
		return false
	var em = _exp_manager
	var world = em.world_manager
	var boxes: Array[StaticBody3D] = []
	for seed_id in range(1, 21):
		if not world.init_map(_med_fixed_bp(), _med_fixed_placements(), seed_id):
			return false
		boxes.clear()
		for data in world.get_logical_rooms():
			if data.get_enemy_instances().is_empty():
				var room: BattleRoom = world.room_set.get_room_instance(data)
				for body in room.chest_root.get_children():
					boxes.append(body)
		if boxes.size() >= 2:
			break
	if boxes.size() < 2:
		return false
	_check(em.chest_second_percent == 20 and em.chest_supply_percent == 5 and em.chest_loot_pool.size() == 20, "E04 首轮场景参数")
	for id in _loot_ids:
		_check(em.chest_loot_pool.has(id), "E04 正式池 " + str(id))
	em.chest_loot_pool.assign([SHIELD])
	em.chest_second_percent = 100
	em.chest_supply_percent = 100
	var position := boxes[0].to_global(Vector3(0, 0, 1.65))
	await _move_player_to_xz(position.x, position.z)
	var foreign := boxes[1].get_parent().get_parent().get_chest_data(boxes[1]) as RoomData.Chest
	world.chest_requested.emit(boxes[0], foreign)
	_check(em._chest == null and foreign.cargo_id == 0, "E04 拒绝箱体与逻辑记录不匹配的请求")
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2, 3, 0.1)
	collision.shape = shape
	wall.add_child(collision)
	world.add_child(wall)
	wall.global_transform = boxes[0].global_transform.translated_local(Vector3(0, 1, 0.85))
	for i in 4:
		await physics_frame
	_check(not world.is_chest_location_valid(boxes[0]) and world.get_active_interaction_target() != boxes[0], "E04 实体遮挡阻止交互")
	wall.queue_free()
	await process_frame
	if not await _open_chest(boxes[0]):
		return false
	var chest: RoomData.Chest = em._chest
	var ids := chest.instances.keys()
	var panel: Control = em.conversion_storage_panel
	var rows := panel.get_node("%StorageRows")
	var carried := panel.get_node("%CarriedRows")
	var all_button := panel.get_node("%DepositAll") as Button
	_check(ids.size() == 2 and chest.supply_pending and rows.get_child_count() == 3, "E04 两件独立实例和额外血针")
	_check(panel.get_node("%CarriedSide/Body/Caption/Title").text == "容器"
		and panel.get_node("%StorageSide/Body/Caption/Title").text == "箱子"
		and panel.get_node("%CarriedSide").position.x < panel.get_node("%StorageSide").position.x, "E04 左容器右箱子")
	var version: int = em._chest_version
	rows.get_child(0).pressed.emit()
	_check(_carried().instances.has(ids[0]) and chest.instances.size() == 1, "E04 指定实例领取")
	panel.chest_transfer_requested.emit(LootContracts.ChestAction.STORE, ids[0], version)
	panel.deposit_all_requested.emit()
	_check(_carried().instances.has(ids[0]) and _storage_box().instances.is_empty(), "E04 旧按钮和转化箱请求无效")
	carried.get_child(0).pressed.emit()
	_check(chest.instances.has(ids[0]) and _carried().weight_grams == 0, "E04 存回释放承重且保持编号")
	_press_key(KEY_ESCAPE)
	await process_frame
	_check(not panel.visible and world.can_interact_in_exploration(), "E04 关闭恢复探索")
	em.chest_loot_pool.assign([BOWL])
	em.chest_second_percent = 0
	em.chest_supply_percent = 0
	if not await _open_chest(boxes[1]):
		return false
	var other: RoomData.Chest = em._chest
	_check(other.instances.size() == 1 and not other.supply_pending, "E04 第二箱独立生成")
	var bowl: int = other.instances.keys()[0]
	all_button.pressed.emit()
	_press_key(KEY_ESCAPE)
	await process_frame
	if not await _open_chest(boxes[0]):
		return false
	_check(em._chest == chest and chest.instances.size() == 2 and chest.supply_pending, "E04 重开不重抽")
	carried.get_child(0).pressed.emit()
	_check(chest.instances.get(bowl) == BOWL and other.instances.is_empty(), "E04 跨箱保留同一实例")
	all_button.pressed.emit()
	_check(_carried().instances.has(ids[1]) and _carried().instances.has(bowl) and chest.instances.has(ids[0])
		and chest.supply_pending and panel.get_node("%Status").text.contains("承重"), "E04 依序跳过超重再取轻物，满包保留血针")
	_press_key(KEY_ESCAPE)
	await process_frame
	await _ensure_runtime_free_slots(1)
	if not await _open_chest(boxes[0]):
		return false
	rows.get_child(1).pressed.emit()
	_check(not chest.supply_pending and em.get_expedition_consumable_snapshot().consumables.total_carried_count == 8, "E04 血针腾空后成功入包")
	var revision: int = em._expedition_player_data.get_consumable_revision()
	panel.chest_transfer_requested.emit(LootContracts.ChestAction.CLAIM, 0, em._chest_version)
	_check(revision == em._expedition_player_data.get_consumable_revision(), "E04 拒绝重复领取")
	world.player_visual.player.global_position = Vector3(0, 0.1, 2.2)
	carried.get_child(0).pressed.emit()
	_check(_carried().instances.size() == 2, "E04 离开范围后拒绝存入")
	await _reset_player_to_initial_room()
	_check(not panel.visible and world.can_interact_in_exploration(), "E04 自动关闭")
	if not await _open_chest(boxes[1]):
		return false
	_check(other.instances.is_empty() and all_button.disabled, "E04 空箱不刷新")
	_press_key(KEY_ESCAPE)
	await _reset_player_to_initial_room()
	await _move_to_extraction()
	_press_key(KEY_F)
	if not await _wait_scene(BASE_PATH):
		return false
	_base = current_scene as Node3D
	_exp_manager = null
	_exp = null
	_check(_warehouse().items.is_empty() and _entry.get_consumable_snapshot().total_carried_count == 8, "E04 普通箱和随身物品不带回，血针按消耗品结算")
	return true


# 纯契约检查：空箱成功、失败不带收益与独立副本。
func _test_pure_contracts() -> void:
	var empty := Settlement.new(7, "", {})
	_check(empty.succeeded and empty.operation_id == 7 and empty.failure_reason.is_empty() and empty.loot_quantities.is_empty(), "空箱结算 succeeded 且无收益")
	var failed := Settlement.new(8, "写盘失败", {SHIELD: 2})
	_check(not failed.succeeded and failed.failure_reason == "写盘失败", "失败结算保留原因")
	_check(failed.loot_quantities.is_empty(), "失败结算不携带收益")
	var source := {SHIELD: 2}
	var copied := Settlement.new(9, "", source)
	source[SHIELD] = 99
	_check(copied.loot_quantities.get(SHIELD, 0) == 2, "结算收益为独立副本")
	var yields: Array[LootContracts.ExpeditionLootYieldView] = [
		LootContracts.ExpeditionLootYieldView.new(WOOD, "木材", 6),
		LootContracts.ExpeditionLootYieldView.new(IRON, "铁", 4),
	]
	var view := LootContracts.ExpeditionLootView.new(SHIELD, "镶铁木盾", null, 1, 1200, 0, yields)
	_check(view.get_yield_summary() == "木材 ×6、铁 ×4" and view.get_total_weight_grams() == 1200, "战利品展示契约汇总全部产出")
	var pickup_preview := LootContracts.ExpeditionLootPickupPreview.new(view, 1950, 2000)
	_check(pickup_preview.loot == view and pickup_preview.carried_weight_grams == 1950 and pickup_preview.carried_limit_grams == 2000, "拾取预览契约继续携带完整承重与上限数据")


# 将隔离档材料与原型黄金写成非零基线，供“入库不变”断言对照。
func _seed_materials_and_gold() -> bool:
	var candidate: Profile = _player._module.current.clone()
	if candidate == null:
		return false
	candidate.materials.clear()
	for id in BASELINE_MATERIALS:
		candidate.materials[StringName(id)] = int(BASELINE_MATERIALS[id])
	candidate.prototype_gold = BASELINE_GOLD
	candidate.expedition_was_active = false
	return _player._commit(candidate)


# 仅替换隔离档仓库库存并清除活动标记，其他字段保留。
func _seed_warehouse(loot_map: Dictionary) -> bool:
	var candidate: Profile = _player._module.current.clone()
	if candidate == null:
		return false
	candidate.warehouse_loot.clear()
	for key in loot_map:
		candidate.warehouse_loot[StringName(key)] = int(loot_map[key])
	candidate.expedition_was_active = false
	return _player._commit(candidate)


# 清理本次独占槽位、备份、临时目录与场景，并恢复全局 Entry 的管理器引用。
func _cleanup() -> void:
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	_exp = null
	_exp_manager = null
	_base = null
	await process_frame
	if _entry != null:
		_entry._manager = _original_manager
	if _player != null and _storage != null:
		_storage.unload_current_save()
		_storage.delete_save(_slot)
		_storage.free()
		_storage = null
		_player = null
	for suffix in ["", ".tmp", ".bak"]:
		var target: String = _path + String(suffix)
		if FileAccess.file_exists(target):
			DirAccess.remove_absolute(target)
		elif DirAccess.dir_exists_absolute(target):
			DirAccess.remove_absolute(target)
	# 不触碰同目录其它测试或玩家文件；仅核对本槽位已彻底清理。
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix) or DirAccess.dir_exists_absolute(_path + suffix):
			push_error("[ExpeditionLootTest] 测试槽位残留：" + _path + suffix)


# 从磁盘重新载入隔离槽位，验证存档结果。
func _reload() -> bool:
	_storage.unload_current_save()
	return _player.open_profile(CONFIG)


# 读取当前隔离存档信封内的 player_profile 模块；失败返回空字典。
func _saved_module() -> Dictionary:
	if not FileAccess.file_exists(_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path))
	if not parsed is Dictionary:
		return {}
	var modules: Variant = parsed.get("modules_data")
	if not modules is Dictionary:
		return {}
	var module: Variant = modules.get("player_profile")
	return module if module is Dictionary else {}


# 逐帧等待条件成立，用于场景切换与物理状态同步。
func _wait_until(predicate: Callable, max_frames: int = 600, use_physics: bool = false) -> bool:
	for i in max_frames:
		if predicate.call():
			return true
		if use_physics:
			await physics_frame
		else:
			await process_frame
	return bool(predicate.call())


# 等待游戏完成原生场景切换并释放应用层切场锁。
func _wait_scene(path: String, max_frames: int = 1800) -> bool:
	var ok: bool = await _wait_until(func() -> bool:
		var scene := current_scene
		return scene != null and scene.scene_file_path == path and _gm.get("_transition_in_progress") == false
	, max_frames)
	if ok:
		await process_frame
	return ok


# 等待远征初始房、玩家入室、20 件布局与探索交互都就绪。
func _wait_expedition_ready(exp, max_physics_frames: int = 900) -> bool:
	var ok: bool = await _wait_until(func() -> bool:
		if not is_instance_valid(exp) or current_scene != exp:
			return false
		var em = exp._expedition_manager
		if em == null or not em._deck_initialized or em.world_manager == null:
			return false
		var world = em.world_manager
		if world.current_state != _world_explore:
			return false
		if world.initial_room_coords != Vector2.ZERO:
			return false
		if _pickups(em).size() != 20:
			return false
		return em._can_begin_terminal_operation()
	, max_physics_frames, true)
	if not ok:
		return false
	var world = exp._expedition_manager.world_manager
	if world.get_player_room() != world.get_initial_room():
		await physics_frame
	var current_room = world.get_player_room()
	return current_room != null and current_room == world.get_initial_room() and exp._expedition_manager._can_begin_terminal_operation()


# 当前初始房 RoomData。
func _initial_room(em):
	if not is_instance_valid(em) or em.world_manager == null:
		return null
	return em.world_manager.get_initial_room()


# 初始房中的真实 LootPickup 子节点。
func _pickups(em, room = null) -> Array:
	var result: Array = []
	if not is_instance_valid(em) or em.world_manager == null:
		return result
	if room == null:
		room = _initial_room(em)
	if room == null:
		return result
	var room_instance = em.world_manager.room_set.get_room_instance(room)
	if room_instance == null:
		return result
	for child in room_instance.get_children():
		if child.get_script() == LootPickupScript:
			result.append(child)
	return result


# 按正式 ID 查找初始房内未领取的掉落点。
func _pickup_by_id(id: StringName) -> Node3D:
	for pickup in _pickups(_exp_manager):
		if is_instance_valid(pickup) and pickup.item_id == id and not pickup.is_queued_for_deletion():
			return pickup
	return null


# 当前远征的随身/储物箱组件。
func _cargo():
	if not is_instance_valid(_exp_manager) or _exp_manager._expedition_player_data == null:
		return null
	return _exp_manager._expedition_player_data.get_loot_cargo()


func _carried() -> Dictionary:
	var cargo = _cargo()
	return cargo.get_carried_snapshot() if cargo != null else {}


func _storage_box() -> Dictionary:
	var cargo = _cargo()
	return cargo.get_storage_snapshot() if cargo != null else {}


# 当前隔离仓库快照。
func _warehouse():
	return _entry.get_warehouse_snapshot()


# 仓库内某种战利品件数。
func _item_count(snapshot, id: StringName) -> int:
	if snapshot == null:
		return -1
	for item in snapshot.items:
		if item.content_id == id:
			return item.quantity
	return 0


# 将仓库五种材料余额收成字典，便于整组对照。
func _material_map(snapshot) -> Dictionary:
	var result := {}
	if snapshot == null:
		return result
	for material in snapshot.materials:
		result[material.content_id] = material.balance
	return result


func _gold() -> int:
	return int(_player._module.current.prototype_gold)


# 在快照 instances 中找出某种物品的实例 ID 列表。
func _instance_ids(snapshot: Dictionary, id: StringName) -> Array[int]:
	var result: Array[int] = []
	for instance_id in snapshot.get("instances", {}):
		if snapshot["instances"][instance_id] == id:
			result.append(int(instance_id))
	return result


# 将千克文本格式化成与界面一致的形式。
func _kg(grams: int) -> String:
	return String.num(grams / 1000.0, 3).trim_suffix(".0")


func _same_id_set(actual: Array, expected: Array) -> bool:
	if actual.size() != expected.size():
		return false
	var bag := {}
	for id in expected:
		bag[StringName(id)] = true
	for id in actual:
		if not bag.has(StringName(id)):
			return false
	return true


# 校验初始房 20 件正式布局、分组与防重复生成。
func _check_initial_layout(prefix: String) -> bool:
	var em = _exp_manager
	var world = em.world_manager
	var room = _initial_room(em)
	var room_instance = world.room_set.get_room_instance(room) if room != null else null
	if room == null or room_instance == null:
		_check(false, prefix + "初始房实例可用")
		return false
	_check(em.enable_test_loot_layout and OS.is_debug_build(), prefix + "调试布局开关启用")
	var pickups: Array = _pickups(em, room)
	_check(pickups.size() == 20, prefix + "初始房正好 20 个 LootPickup（实际 %d）" % pickups.size())
	var seen := {}
	var by_id := {}
	var ids: Array[StringName] = []
	var duplicates := 0
	var field_ok := true
	var old_hits := 0
	for pickup in pickups:
		var id: StringName = pickup.item_id
		ids.append(id)
		if seen.has(id):
			duplicates += 1
		seen[id] = true
		by_id[id] = pickup
		if typeof(pickup.item_id) != TYPE_STRING_NAME:
			field_ok = false
		var view = pickup.get_loot_view()
		if pickup.quantity != 1 or not (view is LootContracts.ExpeditionLootView):
			field_ok = false
		else:
			if view.content_id != id or view.quantity != 1 or view.instance_id != 0:
				field_ok = false
			if String(view.display_name) in OLD_ITEM_NAMES:
				old_hits += 1
	_check(duplicates == 0 and _same_id_set(ids, _loot_ids), prefix + "ID 集合等于 ContentCatalog 的 20 个正式 ID 且每种一件")
	_check(field_ok, prefix + "每个掉落点使用 StringName ID/单件数量与正式展示视图")
	_check(old_hits == 0, prefix + "不存在旧黄金高脚杯/测试用混合零件包等旧测试展示物品")
	_check(by_id.has(SHIELD) and by_id.has(HAMMER) and by_id.has(BOWL), prefix + "包含核心算例所需正式战利品")
	_check(room_instance.has_meta(_placed_meta), prefix + "房间记录测试布局已摆放")

	# 位置与分组：统一高度、在房间有效盒内、按 x 分列且左右分布。
	var columns := {}
	var finite_ok := true
	var bounds_ok := true
	var flat_ok := true
	var seen_positions := {}
	var dup_positions := 0
	for pickup in pickups:
		var pos: Vector3 = pickup.position
		if not pos.is_finite():
			finite_ok = false
		if not world._is_valid_loot_position(room_instance, pos):
			bounds_ok = false
		if not is_equal_approx(pos.y, _loot_y):
			flat_ok = false
		var pos_key := "%.2f:%.2f" % [pos.x, pos.z]
		if seen_positions.has(pos_key):
			dup_positions += 1
		seen_positions[pos_key] = true
		var key := snappedf(pos.x, 0.01)
		if not columns.has(key):
			columns[key] = []
		columns[key].append(pickup)
	_check(finite_ok and bounds_ok and flat_ok, prefix + "掉落点均为有限合法局部坐标并统一贴地")
	_check(dup_positions == 0, prefix + "每个掉落点位置唯一")
	var xs: Array[float] = []
	for raw_x in columns.keys():
		xs.append(float(raw_x))
	xs.sort()
	var columns_ok := xs.size() == 6 and xs[0] < -2.0 and xs[-1] > 2.0
	for x in xs:
		if absf(x) < 2.0:
			columns_ok = false
	_check(columns_ok, prefix + "按左右列分组摆放（6 列，均离中线 2 m 以上）")
	var single_columns := 0
	var mixed_columns := 0
	var group_ok := true
	var group_materials := {}
	var rows_ok := true
	for x in xs:
		var group: Array = columns[x]
		var group_material := &""
		var has_multi := false
		var zs: Array[float] = []
		for pickup in group:
			var yields: Dictionary = _catalog.get_loot_yields(pickup.item_id)
			zs.append(pickup.position.z)
			if yields.size() == 1:
				var material_id: StringName = yields.keys()[0]
				if group_material == &"":
					group_material = material_id
				elif group_material != material_id:
					group_ok = false
			else:
				has_multi = true
		if has_multi:
			mixed_columns += 1
		else:
			single_columns += 1
			group_materials[group_material] = true
		zs.sort()
		for i in range(1, zs.size()):
			if zs[i] - zs[i - 1] < 0.5:
				rows_ok = false
	_check(group_ok and single_columns == 5 and mixed_columns == 1, prefix + "5 列单材料 + 1 列混合产出分组合理")
	_check(group_materials.size() == 5 and group_materials.has(WOOD) and group_materials.has(IRON)
		and group_materials.has(STEEL) and group_materials.has(LEATHER) and group_materials.has(CLOTH),
		prefix + "单材料列覆盖木材/铁/精钢/皮革/布料")
	_check(rows_ok, prefix + "同列行距均匀（≥0.5 m）")
	# 再次触发布局以及等待若干物理帧后，数量都保持 20。
	em._try_place_test_loot_layout()
	for i in 6:
		await physics_frame
	_check(_pickups(em, room).size() == 20, prefix + "重复触发布局不会重复生成（仍 20 件）")
	return true


# 对照 ContentCatalog 检查当前选中的掉落点预览文本与占位图标。
func _check_preview(pickup: Node3D, expected_id: StringName, carried_grams: int, label: String) -> void:
	var view = pickup.get_loot_view()
	var definition = _loot_defs.get(expected_id)
	if view == null or definition == null:
		_check(false, label + "：展示数据与正式定义可用")
		return
	_check(view.content_id == expected_id and pickup.item_id == expected_id and typeof(pickup.item_id) == TYPE_STRING_NAME, label + "：完整 StringName ID")
	_check(view.display_name == definition.get_display_name(), label + "：使用正式名称")
	_check(view.weight_grams == definition.get_weight_grams() and view.quantity == 1 and view.instance_id == 0, label + "：单件重量、数量与汇总实例身份")
	_check(view.icon == null and pickup.visual_texture == null, label + "：CSV 未提供图标")
	var sprite: Sprite3D = pickup.get_node("Visual")
	var placeholder = pickup.get("_placeholder_texture")
	_check(sprite.texture != null and placeholder != null and sprite.texture == placeholder, label + "：图标缺失使用占位贴图")
	var expected_yields: Dictionary = _catalog.get_loot_yields(expected_id)
	var actual_yields := {}
	for yield_view in view.yields:
		actual_yields[yield_view.material_id] = [yield_view.display_name, yield_view.quantity]
	var yields_ok := actual_yields.size() == expected_yields.size()
	var summary_parts: Array[String] = []
	for material_id in _material_ids:
		if not expected_yields.has(material_id):
			continue
		var material = _material_defs[material_id]
		var amount: int = int(expected_yields[material_id])
		summary_parts.append("%s ×%d" % [material.get_display_name(), amount])
		if not actual_yields.has(material_id):
			yields_ok = false
		elif actual_yields[material_id][0] != material.get_display_name() or actual_yields[material_id][1] != amount:
			yields_ok = false
	_check(yields_ok, label + "：全部单件产出与 ContentCatalog.get_loot_yields 一致")
	_check(view.get_yield_summary() == "、".join(summary_parts), label + "：展示契约保留完整单件分解汇总")
	_check(int(_carried().get("weight_grams", -1)) == carried_grams and int(_carried().get("limit_grams", 0)) == 2000, label + "：底层随身承重与上限保持正确")
	var prompt: Control = _exp_manager.interaction_prompt
	var text := _prompt_text()
	_check(not pickup.has_node("Prompt"), label + "：无头顶提示")
	_check(prompt.visible, label + "：预览提示可见")
	_check(prompt.get_node_or_null("Details") == null, label + "：提示已移除 Details 节点")
	_check(prompt.get_node("%ItemName").text == definition.get_display_name() and prompt.get_node("%ItemName").visible, label + "：提示名称行为正式名称")
	_check(text.strip_edges() == "%s\n%s" % [definition.get_display_name(), "[F]  拾取"], label + "：提示仅含正式名称与 F 操作")
	_check(not text.contains("kg") and not text.contains("单件") and not text.contains("随身承重"), label + "：提示不显示单重、随身承重与分解产出")


# 从当前可见的屏幕提示读取展示文本，不把隐藏行计入结果。
func _prompt_text() -> String:
	var prompt: Control = _exp_manager.interaction_prompt
	var lines := PackedStringArray()
	for child in prompt.get_children():
		if child is Label and child.is_visible_in_tree():
			lines.append(child.text)
	return "\n".join(lines)


# 真实键盘动作路由：向视口投递按下/松开，覆盖 WorldManager._unhandled_key_input。
func _press_key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.device = 16
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		root.push_input(event, true)


# 向视口投递 InputEventAction，覆盖 Base 与远征模态的 _input/_unhandled_input 路径。
func _press_action(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	root.push_input(event)


# Base 输入沿用 WarehouseTest：非独占弹窗走 Viewport，独占确认窗直接进未处理输入入口。
func _base_press(action: String) -> void:
	var event := InputEventAction.new()
	event.action = StringName(action)
	event.pressed = true
	if action == "ui_cancel" and _base != null and _base.get("_modal") == _base_script.Modal.EXPEDITION:
		_base._unhandled_input(event)
	else:
		root.push_input(event)


# 传送真实玩家到初始房局部 x/z 并等待物理重叠同步。
func _move_player_to_xz(x: float, z: float) -> void:
	if not is_instance_valid(_exp_manager):
		return
	var world = _exp_manager.world_manager
	var player: CharacterBody3D = world.player_visual.player
	player.global_position = Vector3(x, player.global_position.y, z)
	player.velocity = Vector3.ZERO
	# physics_frame 在物理步进前发出，需跨过若干完整物理步让 Area 重叠稳定，不能只等一帧。
	for i in 8:
		await physics_frame
	player.velocity = Vector3.ZERO
	world.update_interaction_targets(_exp_manager._can_begin_terminal_operation())
	await process_frame
	await process_frame


# 移动到某个真实掉落点，等待 Area 重叠与 F 目标/预览刷新。
func _move_player_to_loot(pickup: Node3D) -> void:
	if not is_instance_valid(pickup) or not is_instance_valid(_exp_manager):
		return
	var world = _exp_manager.world_manager
	var player: CharacterBody3D = world.player_visual.player
	var target: Vector3 = pickup.global_position
	player.global_position = Vector3(target.x, player.global_position.y, target.z)
	player.velocity = Vector3.ZERO
	for i in 12:
		await physics_frame
		if is_instance_valid(pickup) and pickup.is_player_in_range(player):
			break
	player.velocity = Vector3.ZERO
	world.update_interaction_targets(_exp_manager._can_begin_terminal_operation())
	await process_frame
	await process_frame


# 走到撤离设施交互范围（避开储物箱与平台实体）。
func _move_to_extraction() -> void:
	# 旧撤离用例补足胜利奖励并花掉等额魂，保留原有钱包和物资断言。
	var data = _exp_manager._expedition_player_data
	var remaining: int = _exp_manager.extraction_soul_requirement - data.get_earned_soul()
	if remaining > 0:
		_check(data.grant_encounter_soul(remaining) and _exp_manager.try_spend_soul(remaining), "补足撤离资格且不改变随身余额")
	_check(data.is_extraction_unlocked(), "撤离夹具已解锁")
	await _move_player_to_xz(0.0, 2.2)


# 独立验证正式地图奖励池、锁定时的真实 F、支出与退款及解锁后的零余额。
func _test_extraction_gate() -> void:
	var world = _exp_manager.world_manager
	var data = _exp_manager._expedition_player_data
	var enemies := root.get_node("AllEnemyData")
	var minimum := 9223372036854775807
	for seed_id in range(1, 501):
		var generated: Dictionary = world.world_generator.generate(world.default_blueprint, seed_id)
		if not generated.get("ok", false):
			_check(false, "正式地图生成失败 seed=%d" % seed_id)
			continue
		var total := 0
		for room in generated.rooms.values():
			for instance in room.get_enemy_instances():
				total += int(enemies.get_enemy(instance.enemy_id).soul_reward)
		minimum = mini(minimum, total)
		_check(generated.ok and total >= _exp_manager.extraction_soul_requirement, "正式地图可达撤离门槛 seed=%d" % seed_id)
	_note("E02 正式地图 500 种子最低总魂 %d" % minimum)
	_check(data.get_earned_soul() == 0 and _exp_manager.get_soul_balance() == 0, "初始无魂且无撤离进度")
	_check(_exp_manager.add_soul(15) and _exp_manager.try_spend_soul(15) and data.get_earned_soul() == 0, "调试和退款共用的钱包收入不计入进度")
	_check(_exp_manager.add_soul(9223372036854775807), "钱包上限夹具")
	_check(not data.grant_encounter_soul(1) and data.get_earned_soul() == 0, "钱包拒绝入账时不累计")
	_check(_exp_manager.try_spend_soul(9223372036854775807), "恢复测试钱包")
	_check(data.grant_encounter_soul(9) and _exp_manager.try_spend_soul(9), "消费不退回进度")
	_check(not data.grant_encounter_soul(9223372036854775807) and data.get_earned_soul() == 9, "累计溢出时拒绝入账")
	await _move_player_to_xz(0.0, 2.2)
	_check(_prompt_text().contains("9 / 10"), "未解锁升降梯显示进度")
	var op: int = _exp_manager._extraction_operation_id
	_press_key(KEY_F)
	await process_frame
	_check(_exp_manager._terminal_state == _terminal_active and _exp_manager._extraction_operation_id == op, "差一魂不发起撤离")
	_exp_manager._open_player_menu()
	_check(_exp_manager.player_menu.get_node("%ExtractionProgress").is_visible_in_tree()
		and _exp_manager.player_menu.get_node("%ExtractionProgress").text.contains("9 / 10"), "背包显示实际撤离进度")
	_exp_manager._close_player_menu(true)
	_check(data.grant_encounter_soul(1) and data.is_extraction_unlocked(), "恰好十魂解锁")
	_check(_exp_manager.try_spend_soul(1) and data.is_extraction_unlocked() and _exp_manager.get_soul_balance() == 0, "花光仍可撤离")


# 走到转化储物箱交互范围。
func _move_to_storage() -> void:
	var world = _exp_manager.world_manager
	var facility: Node3D = world.get_current_extraction_facility()
	if facility == null:
		return
	var storage: Node3D = facility.conversion_storage
	await _move_player_to_xz(storage.global_position.x, storage.global_position.z)


# 按正式 ID 拾取一件（期望成功），返回是否已被领取。
func _pick_loot(id: StringName) -> bool:
	var pickup := _pickup_by_id(id)
	if pickup == null:
		_check(false, "找到未领取的 " + String(id))
		return false
	await _move_player_to_loot(pickup)
	var world = _exp_manager.world_manager
	if world.get_active_loot_pickup() != pickup:
		_check(false, "F 目标选中 " + String(id))
		return false
	_press_key(KEY_F)
	await process_frame
	await process_frame
	var pickup_ref: WeakRef = weakref(pickup)
	var removed: bool = await _wait_until(func() -> bool:
		return pickup_ref.get_ref() == null
	, 30)
	if not removed:
		_check(false, "F 拾取后掉落点移除 " + String(id))
	return removed


# Base 场景中把玩家移动到指定设施 Area 并刷新交互目标（沿用 WarehouseTest）。
func _move_base_player_to(area: Area3D) -> void:
	if _base == null or area == null:
		return
	var visual = _base.get("player_visual")
	if visual == null or visual.player == null:
		return
	visual.player.global_position = area.global_position + Vector3(0, -0.8, 0)
	visual.player.velocity = Vector3.ZERO
	for i in 8:
		await physics_frame
		if area.overlaps_body(visual.player):
			break
	_base._update_interaction_target()


# 读取面板某个列表容器的可见行文本（Button 与 Label 都算一行）。
func _row_texts(container: Node) -> Array[String]:
	var texts: Array[String] = []
	for child in container.get_children():
		if child is Label or child is Button:
			texts.append(String(child.text))
	return texts


# 读取储物箱面板某一侧的重量文本。
func _panel_weight(panel, side: String) -> String:
	return String(panel.get_node("%CarriedWeight" if side == "carried" else "%StorageWeight").text)


# 走到储物箱按真实 F 打开面板，返回面板节点。
func _open_storage_panel():
	await _move_to_storage()
	var world = _exp_manager.world_manager
	var facility = world.get_current_extraction_facility()
	var storage = facility.conversion_storage if facility != null else null
	_check(storage != null and world.is_conversion_storage_in_range(storage), "抵达转化储物箱交互范围")
	_check(storage != null and world.get_active_interaction_target() == storage, "储物箱成为当前 F 目标")
	_press_key(KEY_F)
	await process_frame
	await process_frame
	var panel = _exp_manager.conversion_storage_panel
	_check(_prompt_text().is_empty(), "转存界面隐藏 F 提示")
	_check(panel != null and panel.visible and _exp_manager._storage_panel_open, "真实 F 打开转化储物箱面板")
	_check(world.player_visual.current_mode == "modal" and not world.can_interact_in_exploration(), "面板打开时锁定探索输入")
	return panel


# 用 ESC 关闭面板并核对探索控制恢复。
func _close_storage_panel(panel) -> void:
	_press_action(&"ui_cancel")
	await process_frame
	await process_frame
	var world = _exp_manager.world_manager
	_check(not _exp_manager._storage_panel_open and not panel.visible, "ESC 关闭储物箱面板")
	_check(world.player_visual.current_mode == "explore" and world.player_visual.player.is_active and world.can_interact_in_exploration(), "关闭面板恢复探索控制")


# 通过正式 World 摆放接口补充算例所需的额外测试掉落（不进入发布内容）。
func _place_extra_loot(id: StringName, position: Vector3):
	var room = _initial_room(_exp_manager)
	var view = _exp_manager._make_loot_view(id, 1)
	if view == null or room == null:
		_check(false, "构建额外测试掉落 " + String(id))
		return null
	var request = LootContracts.ExpeditionLootPlacementRequest.new(view, position)
	var pickup = _exp_manager.world_manager.place_loot_pickup(room, request)
	_check(pickup != null and pickup.item_id == id and pickup.quantity == 1, "通过正式放置接口补充 " + String(id))
	return pickup


# 面板拖放载荷：绑定面板实例、会话号与当前随身实例。
func _drag_payload(panel, instance_id: int, session_offset: int = 0) -> Dictionary:
	return {"panel": panel.get_instance_id(), "session": int(panel._session_id) + session_offset, "instance_id": instance_id}


# 将任意数组中的整数排序，用于实例 ID 集合对照。
func _sorted_ints(values: Array) -> Array[int]:
	var result: Array[int] = []
	for value in values:
		result.append(int(value))
	result.sort()
	return result


# 比较两份仓库快照的库存、承重、材料与魂是否一致（忽略运行期 revision）。
func _same_warehouse(a, b) -> bool:
	if a == null or b == null:
		return false
	if a.total_weight_grams != b.total_weight_grams or a.limit_grams != b.limit_grams or a.overweight_grams != b.overweight_grams or a.soul != b.soul:
		return false
	if _material_map(a) != _material_map(b):
		return false
	var counts_a := {}
	var counts_b := {}
	for item in a.items:
		counts_a[item.content_id] = item.quantity
	for item in b.items:
		counts_b[item.content_id] = item.quantity
	return counts_a == counts_b


# Base 玩家是否回到探索控制且激活。
func _base_controls_restored() -> bool:
	if _base == null:
		return false
	var visual = _base.get("player_visual")
	return visual != null and visual.current_mode == "explore" and visual.player.is_active


# 场景 0：从 GameManager 启动远征，校验 20 件正式布局并空箱撤离成功。
func _scenario_empty_box_extraction() -> bool:
	_note("场景 0：初始房 20 件正式布局 + 空箱撤离")
	_check(_entry.get_expedition_block_reason().is_empty(), "初始空仓库允许新出征")
	_check(_entry.prepare_expedition() != null, "初始空仓库可准备出征请求")
	_check(_gm.start_expedition(), "GameManager.start_expedition 接受启动")
	var loaded: bool = await _wait_scene(EXPEDITION_PATH)
	_check(loaded, "真实场景切换至 ExpeditionSystem")
	if not loaded:
		return false
	_exp = current_scene
	_exp_manager = _exp._expedition_manager if _exp != null else null
	_check(_exp != null and _exp_manager != null, "ExpeditionSystem Entry/Manager 就绪")
	if _exp == null or _exp_manager == null:
		return false
	var ready: bool = await _wait_expedition_ready(_exp)
	_check(ready, "初始房完成组装、玩家入室与 20 件布局")
	if not ready:
		return false
	_check(_entry.was_expedition_active(), "出征保存 active=true")
	_check(_saved_module().get("expedition_was_active") == true, "磁盘存档 active=true")
	_check(_exp_manager._loot_definitions.size() == 20 and _exp_manager._material_order == _material_ids, "Entry 注入 20 种战利品与材料顺序")
	var layout_ok: bool = await _check_initial_layout("首次进入：")
	if not layout_ok:
		return false
	_check(_warehouse().items.is_empty() and _warehouse().total_weight_grams == 0, "空箱撤离前仓库为空")
	await _test_extraction_gate()
	# 真实 F 撤离：空箱必须成功切回 Base，且不改变仓库、材料与黄金。
	await _move_to_extraction()
	var world = _exp_manager.world_manager
	var facility: Node3D = world.get_current_extraction_facility()
	_check(facility != null and world.get_active_interaction_target() == facility, "撤离设施成为当前 F 目标")
	_check(_prompt_text().contains("撤离"), "屏幕显示撤离操作")
	_press_key(KEY_E)
	_check(_exp_manager._terminal_state == _terminal_active, "旧 E 不撤离")
	var extra = _place_extra_loot(BOWL, Vector3(0.0, 0.1, 2.2))
	if extra == null:
		return false
	await _move_player_to_loot(extra)
	_check(facility.is_player_in_range(world.player_visual.player) and world.get_active_interaction_target() == extra, "撤离与物品重叠时选择较近的物品")
	_check(_prompt_text().contains("木碗") and not _prompt_text().contains("撤离"), "只显示一个操作")
	# 同坐标两个目标保持稳定；单次操作只处理屏幕上的那一件。
	var twin = _place_extra_loot(BOWL, extra.position)
	if twin == null:
		return false
	for i in 4:
		await physics_frame
	var first: Node3D = world.get_active_loot_pickup()
	_check(first in [extra, twin] and twin.is_player_in_range(world.player_visual.player), "两个等距目标均在范围")
	if first == null:
		return false
	for i in 3:
		await process_frame
		_check(world.get_active_interaction_target() == first, "等距目标跨帧保持稳定")
	_press_key(KEY_F)
	_check(first.is_queued_for_deletion() and _carried()["weight_grams"] == _loot_defs[BOWL].get_weight_grams(), "一次 F 只领取一件")
	extra = twin if first == extra else extra
	await process_frame
	await process_frame
	var held: int = _carried()["weight_grams"]
	var repeat := InputEventKey.new()
	repeat.physical_keycode = KEY_F
	repeat.pressed = true
	repeat.echo = true
	root.push_input(repeat, true)
	_check(not extra.is_queued_for_deletion() and _carried()["weight_grams"] == held, "长按 F 不连续领取")
	_press_key(KEY_M)
	await process_frame
	await process_frame
	_check(_exp_manager._map_open and _prompt_text().is_empty(), "地图收起探索提示")
	_press_key(KEY_F)
	_check(_carried()["weight_grams"] == held, "地图期间 F 不触发拾取")
	_press_key(KEY_M)
	await process_frame
	await process_frame
	_check(_prompt_text().contains("木碗"), "关闭地图后恢复当前提示")
	# 目标在显示后、按键前失效，即使仍在撤离范围也不能改为撤离。
	extra.queue_free()
	_press_key(KEY_F)
	_check(_exp_manager._terminal_state == _terminal_active, "失效目标不回退到撤离")
	await process_frame
	await process_frame
	_check(_prompt_text().contains("撤离"), "移除掉落后才提示撤离")
	_press_key(KEY_F)
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "空箱真实 F 撤离成功切回 Base")
	if not reached_base:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	_base_script = load("res://BaseSystem/Scripts/Base.gd") as GDScript
	var ws = _warehouse()
	_check(ws != null and ws.items.is_empty() and ws.total_weight_grams == 0, "空箱撤离后仓库仍为空")
	_check(_material_map(ws) == BASELINE_MATERIALS, "空箱撤离后五种材料不变")
	_check(_gold() == BASELINE_GOLD, "空箱撤离后 prototype_gold 不变")
	_check(not _entry.was_expedition_active() and _saved_module().get("expedition_was_active") == false, "空箱撤离成功清除活动标记")
	_check(_gm.get("_transition_in_progress") == false, "切场完成后应用层锁释放")
	return true


# 场景 1：预览、F 拾取、随身/储物箱承重、README 算例、失败重试与 Base 手动分解。
func _scenario_core_loot_cycle() -> bool:
	_note("场景 1：核心战利品循环")
	if not await _start_expedition_from_base():
		return false
	if not await _wait_expedition_ready(_exp):
		_check(false, "第二次进入初始房就绪")
		return false
	_check(_exp_manager._expedition_player_data.get_earned_soul() == 0
		and not _exp_manager._expedition_player_data.is_extraction_unlocked(), "再次出征清空上局累计和资格")
	_check(_pickups(_exp_manager).size() == 20, "新地图重新摆放 20 件正式战利品")
	var world = _exp_manager.world_manager
	var cargo = _cargo()
	if cargo == null:
		_check(false, "远征战利品容器可用")
		return false

	# 预览混合产出物（镶铁木盾）与单产出物（木碗），均在拾取前读取。
	var shield := _pickup_by_id(SHIELD)
	var bowl := _pickup_by_id(BOWL)
	var hammer := _pickup_by_id(HAMMER)
	if shield == null or bowl == null or hammer == null:
		_check(false, "核心三件掉落点存在")
		return false
	await _move_player_to_loot(shield)
	_check(world.get_active_loot_pickup() == shield, "F 选中镶铁木盾（get_active_loot_pickup）")
	_check(world.get_active_interaction_target() == shield, "拾取与屏幕提示使用同一个 F 目标")
	_press_key(KEY_E)
	_check(is_instance_valid(shield) and not shield.is_queued_for_deletion(), "旧 E 不拾取")
	_check(cargo.get_carried_snapshot()["weight_grams"] == 0, "拾取前随身承重 0")
	_check_preview(shield, SHIELD, 0, "镶铁木盾预览")
	await _move_player_to_loot(bowl)
	_check(world.get_active_loot_pickup() == bowl, "F 选中木碗（单材料产出）")
	_check_preview(bowl, BOWL, 0, "木碗预览")

	# 1) F 拾取镶铁木盾：真实键盘事件经 WorldManager 路由到远征协调器。
	await _move_player_to_loot(shield)
	_check(world.get_active_loot_pickup() == shield, "F 目标切回镶铁木盾")
	var shield_ref: WeakRef = weakref(shield)
	_press_key(KEY_F)
	_check(not is_instance_valid(shield) or shield.is_queued_for_deletion() or not shield.visible, "拾取成功后掉落点立即撤下")
	var shield_gone: bool = await _wait_until(func() -> bool:
		return shield_ref.get_ref() == null
	, 30)
	_check(shield_gone, "拾取后镶铁木盾节点移除")
	var after_shield := _carried()
	_check(after_shield["weight_grams"] == 1200 and after_shield["instances"].size() == 1 and after_shield["quantities"].get(SHIELD, 0) == 1, "F 拾取镶铁木盾后随身 1200 g / 1 件")
	var hammer_focus: bool = await _wait_until(func() -> bool:
		return is_instance_valid(hammer) and world.get_active_loot_pickup() == hammer
	, 60)
	_check(hammer_focus, "拾取木盾后 F 目标切到最近的废弃铁锤")
	await process_frame
	await process_frame
	var hammer_prompt: String = _prompt_text()
	_check(hammer_prompt.strip_edges() == "废弃铁锤\n[F]  拾取", "拾取后提示切换为新目标名称与 F 拾取")
	_check(int(_carried()["weight_grams"]) == 1200 and int(_carried()["limit_grams"]) == 2000, "拾取后底层随身承重已刷新为 1.2 / 2 kg")
	# 2) 第二次 F 拾取废弃铁锤，达到 1950 g。
	var hammer_ref: WeakRef = weakref(hammer)
	_press_key(KEY_F)
	var hammer_gone: bool = await _wait_until(func() -> bool:
		return hammer_ref.get_ref() == null
	, 30)
	_check(hammer_gone, "第二次 F 拾取废弃铁锤并移除节点")
	var after_hammer := _carried()
	_check(after_hammer["weight_grams"] == 1950 and after_hammer["instances"].size() == 2 and after_hammer["quantities"].get(HAMMER, 0) == 1, "盾+锤随身 1950 g / 2 件")
	var shield_ids := _instance_ids(after_hammer, SHIELD)
	var shield_1_id: int = shield_ids[0] if shield_ids.size() == 1 else -1
	var hammer_ids := _instance_ids(after_hammer, HAMMER)
	var hammer_id: int = hammer_ids[0] if hammer_ids.size() == 1 else -1
	_check(shield_1_id > 0 and hammer_id > 0, "远征内实例 ID 已分配")
	var active_after_hammer = world.get_active_loot_pickup()
	_check(active_after_hammer == null or (is_instance_valid(active_after_hammer) and active_after_hammer.item_id != HAMMER), "已领取的废弃铁锤不再作为 F 目标")

	# Tab 共享玩家菜单：真实 Tab 键打开，随身按种类汇总并展示正式详情；再按 Tab 关闭。
	var menu = _exp_manager.player_menu
	var rows: VBoxContainer = menu.get_node("%LootList") if menu != null else null
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	_check(_prompt_text().is_empty(), "背包隐藏 F 提示")
	_check(_exp_manager._player_menu_open and menu != null and menu.visible and rows != null, "真实 Tab 打开远征玩家菜单")
	_check(world.player_visual.current_mode == "modal" and not world.can_interact_in_exploration(), "玩家菜单打开时锁定探索输入")
	_check(String(menu.get_node("%Weight").text) == "1.95 / 2 kg" and menu.get_node("%Capacity").visible, "Tab 背包显示随身承重 1.95 / 2 kg")
	_check(rows != null and rows.get_child_count() == 2, "背包按种类生成两行")
	if rows != null and rows.get_child_count() == 2:
		var first := rows.get_child(0) as Button
		var second := rows.get_child(1) as Button
		_check(first.button_pressed and menu.get_node("%ItemName").text == first.get_node("%ItemName").text, "首行默认选中且详情同步")
		_check(not menu.get_node("%ItemIcon").visible, "无图标时收起图标区域")
		var weights := {"镶铁木盾": "1.2 kg", "废弃铁锤": "0.75 kg"}
		for row: Button in [second, first]:
			var title: String = row.get_node("%ItemName").text
			_check(weights.has(title) and row.get_node("%Quantity").text == "×1" and row.get_node("%TotalWeight").text == weights.get(title), "物品行名称、件数与总重")
			row.grab_focus()
			_press_key(KEY_ENTER)
			await process_frame
			_check(row.button_pressed and row.get_node("%SelectionInk").visible and menu.get_node("%ItemName").text == title, "键盘选择与白墨反显同步")
			_check(menu.get_node("%FactValues").text == "1\n%s\n%s" % [weights.get(title), weights.get(title)], "数量、单重与总重")
			var gains := {}
			for line in menu.get_node("%ItemYield").get_children():
				gains[line.get_child(0).text] = line.get_child(1).text
			_check(gains == {"木材": "×6" if title == "镶铁木盾" else "×2", "铁": "×4"}, "全部单件产出按材料分行")
			weights.erase(title)
		menu.get_node("%WeaponTab").pressed.emit()
		_check(menu.get_node("%WeaponView").visible and not menu.get_node("%BackpackPage").visible, "切换到只读武器页")
		menu.get_node("%BackpackTab").pressed.emit()
		_check(first.button_pressed and menu.get_node("%BackpackPage").visible, "快速切页保留背包选择")
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	_check(not _exp_manager._player_menu_open and menu != null and not menu.visible, "再次 Tab 关闭玩家菜单")
	_check(world.player_visual.current_mode == "explore" and world.player_visual.player.is_active and world.can_interact_in_exploration(), "关闭玩家菜单恢复探索控制")

	# 3) 随身 2 kg 上限：盾 1200 g + 锤 750 g 后再拾木碗 150 g 必须失败并保留原物品。
	await _move_player_to_loot(bowl)
	_check(world.get_active_loot_pickup() == bowl, "F 目标切到木碗")
	var bowl_prompt: String = _prompt_text()
	_check(bowl_prompt.strip_edges() == "木碗\n[F]  拾取", "失败前预览仅显示木碗与 F 拾取")
	_check(int(_carried()["weight_grams"]) == 1950 and int(_carried()["limit_grams"]) == 2000, "失败前底层随身承重为 1.95 / 2 kg")
	_press_key(KEY_F)
	await process_frame
	await process_frame
	await process_frame
	var after_fail := _carried()
	_check(after_fail["weight_grams"] == 1950 and after_fail["instances"].size() == 2 and after_fail["quantities"].get(BOWL, 0) == 0, "随身 2 kg 上限拒绝木碗（仍 1950 g）")
	_check(is_instance_valid(bowl) and bowl.is_inside_tree() and not bowl.is_queued_for_deletion(), "承重不足时木碗仍留在地上")
	_check(bowl.get("_claimed") == false, "承重不足时木碗未被标记领取")
	var refuse_prompt: String = _prompt_text()
	_check(refuse_prompt.contains("随身承重不足") and refuse_prompt.contains("[F]  拾取"), "拒绝提示含随身承重不足与 F 操作")
	_check(refuse_prompt.contains("木碗") and not refuse_prompt.contains("kg") and not refuse_prompt.contains("单件分解"), "拒绝提示保留名称与简短原因且不显示详细属性")
	await process_frame
	await process_frame
	_check(_prompt_text().contains("随身承重不足"), "失败提示持续到下一次操作")
	_check(world.get_active_loot_pickup() == bowl, "拒绝后 F 目标仍为木碗")

	# 4) 真实 F 打开储物箱面板，单件拖放路径转存镶铁木盾（保留原实例 ID）。
	var panel = await _open_storage_panel()
	if panel == null:
		return false
	_check(panel.get_node("%CarriedRows").get_child_count() == 2, "面板左侧按实例列出 2 件随身物品")
	_check(_row_texts(panel.get_node("%StorageRows")) == ["空"], "空储物箱显示空状态")
	_check(_panel_weight(panel, "carried") == "1.95 / 2 kg" and _panel_weight(panel, "storage") == "0 / 5 kg", "面板两侧承重与容器快照一致")
	_check(not panel.get_node("%DepositAll").disabled, "有随身物品时转移全部可用")
	_check(String(panel.get_node("%Status").text).is_empty(), "打开面板时无残留状态")
	var carried_rows := _row_texts(panel.get_node("%CarriedRows"))
	_check(carried_rows.size() == 2 and carried_rows[0].contains("镶铁木盾") and carried_rows[0].contains("1.2 kg")
		and carried_rows[1].contains("废弃铁锤") and carried_rows[1].contains("0.75 kg"), "随身行显示正式名称与单重")
	var session_id: int = panel._session_id
	var payload := _drag_payload(panel, shield_1_id)
	_check(panel._can_accept_drop(Vector2.ZERO, payload), "面板拖放校验接受合法随身实例载荷")
	var forged := payload.duplicate()
	forged["session"] = session_id + 1
	_check(not panel._can_accept_drop(Vector2.ZERO, forged), "面板拒绝旧会话拖放载荷")
	panel._receive_drop(Vector2.ZERO, forged)
	_check(_carried()["weight_grams"] == 1950 and _storage_box()["weight_grams"] == 0, "被拒绝载荷不改变两侧库存")
	panel._receive_drop(Vector2.ZERO, payload)
	var after_drop_carried := _carried()
	var after_drop_storage := _storage_box()
	_check(after_drop_storage["instances"].get(shield_1_id, &"") == SHIELD and not after_drop_carried["instances"].has(shield_1_id), "单件转存保留原实例 ID 并移入储物箱")
	_check(after_drop_carried["weight_grams"] == 750 and after_drop_storage["weight_grams"] == 1200, "单件转存后两侧重量 0.75 kg / 1.2 kg")
	_check(after_drop_carried["quantities"].get(HAMMER, 0) == 1 and after_drop_storage["quantities"].get(SHIELD, 0) == 1, "单件转存只移动指定实例")
	_check(_panel_weight(panel, "carried") == "0.75 / 2 kg" and _panel_weight(panel, "storage") == "1.2 / 5 kg", "单件转存后重量文本刷新")
	var carried_after_drop := _row_texts(panel.get_node("%CarriedRows"))
	var storage_after_drop := _row_texts(panel.get_node("%StorageRows"))
	_check(carried_after_drop.size() == 1 and carried_after_drop[0].contains("废弃铁锤"), "面板随身行刷新为废弃铁锤")
	_check(storage_after_drop.size() == 1 and storage_after_drop[0].contains("镶铁木盾") and storage_after_drop[0].contains("1.2 kg"), "面板储物箱行刷新为镶铁木盾")
	_check(String(panel.get_node("%Status").text).is_empty(), "成功转存无错误提示")
	_check(not panel.get_node("%DepositAll").disabled, "仍有随身物品时可整批转存")
	_check(not panel._can_accept_drop(Vector2.ZERO, payload), "已转存实例的旧拖放载荷失效")
	panel._receive_drop(Vector2.ZERO, payload)
	_check(_carried()["instances"].size() == 1 and _storage_box()["instances"].size() == 1, "重放旧拖放载荷不会重复转移")

	# 5) %DepositAll 整批转存剩余废弃铁锤。
	panel.get_node("%DepositAll").pressed.emit()
	await process_frame
	var after_all_carried := _carried()
	var after_all_storage := _storage_box()
	_check(after_all_carried["instances"].is_empty() and after_all_carried["weight_grams"] == 0, "转移全部后随身清空")
	_check(after_all_storage["weight_grams"] == 1950 and after_all_storage["quantities"].get(SHIELD, 0) == 1 and after_all_storage["quantities"].get(HAMMER, 0) == 1, "转移全部后箱内 1950 g（盾 1 + 锤 1）")
	_check(after_all_storage["instances"].get(shield_1_id, &"") == SHIELD and after_all_storage["instances"].get(hammer_id, &"") == HAMMER, "整批转存保留两件原实例 ID")
	_check(_panel_weight(panel, "carried") == "0 / 2 kg" and _panel_weight(panel, "storage") == "1.95 / 5 kg", "转移全部后重量文本刷新")
	_check(_row_texts(panel.get_node("%CarriedRows")) == ["空"] and _row_texts(panel.get_node("%StorageRows")).size() == 2, "转移全部后左侧空、右侧两行")
	_check(panel.get_node("%DepositAll").disabled, "无随身物品时转移全部禁用")
	_check(_warehouse().items.is_empty() and _entry.was_expedition_active(), "转存阶段尚未写回基地仓库")
	await _close_storage_panel(panel)

	# 6) 按 README 算例补足数量：通过正式放置接口补 1 盾 + 2 碗，只用于本次开发验证。
	var extra_shield = _place_extra_loot(SHIELD, Vector3(0.0, 0.1, 5.1))
	var extra_bowl_a = _place_extra_loot(BOWL, Vector3(1.7, 0.1, 5.1))
	var extra_bowl_b = _place_extra_loot(BOWL, Vector3(-1.7, 0.1, 5.1))
	if extra_shield == null or extra_bowl_a == null or extra_bowl_b == null:
		return false
	_check(_pickups(_exp_manager).size() == 21, "补充测试掉落点后初始房 21 件（20 - 2 已拾 + 3 补充）")
	if not await _pick_loot(SHIELD):
		return false
	_check(_carried()["weight_grams"] == 1200 and _carried()["quantities"].get(SHIELD, 0) == 1, "拾取第二件镶铁木盾 1200 g")
	panel = await _open_storage_panel()
	if panel == null:
		return false
	_check(_panel_weight(panel, "carried") == "1.2 / 2 kg" and _panel_weight(panel, "storage") == "1.95 / 5 kg", "第二次搬运两侧承重正确")
	var shield_2_ids := _instance_ids(_carried(), SHIELD)
	var shield_2_id: int = shield_2_ids[0] if shield_2_ids.size() == 1 else -1
	_check(shield_2_id > 0 and shield_2_id != shield_1_id, "第二件木盾取得新的远征实例 ID")
	panel._receive_drop(Vector2.ZERO, _drag_payload(panel, shield_2_id))
	var after_second_drop_storage := _storage_box()
	_check(after_second_drop_storage["weight_grams"] == 3150 and after_second_drop_storage["quantities"].get(SHIELD, 0) == 2 and after_second_drop_storage["quantities"].get(HAMMER, 0) == 1, "第二件木盾拖放后箱内 3150 g / 盾 2 锤 1")
	_check(after_second_drop_storage["instances"].get(shield_1_id, &"") == SHIELD and after_second_drop_storage["instances"].get(shield_2_id, &"") == SHIELD, "两件木盾保留各自原实例 ID")
	_check(_storage_box()["quantities"].get(HAMMER, 0) == 1 and _carried()["instances"].is_empty(), "箱内保留铁锤，随身清空")
	_check(_row_texts(panel.get_node("%StorageRows")).size() == 3 and panel.get_node("%DepositAll").disabled, "面板右侧三行且整批按钮禁用")
	_check(_panel_weight(panel, "storage") == "3.15 / 5 kg", "箱内重量刷新为 3.15 / 5 kg")
	await _close_storage_panel(panel)

	# 7) 另留木碗 3 件在身上（原木碗 + 2 件补充），箱内保持 2 盾 + 1 锤 = 3150 g。
	for index in 3:
		if not await _pick_loot(BOWL):
			return false
	var before_extract_storage := _storage_box()
	var before_extract_carried := _carried()
	var bowl_ids := _sorted_ints(_instance_ids(before_extract_carried, BOWL))
	_check(before_extract_storage["weight_grams"] == 3150 and _instance_ids(before_extract_storage, SHIELD).size() == 2
		and _instance_ids(before_extract_storage, HAMMER).size() == 1 and _instance_ids(before_extract_storage, BOWL).is_empty(), "入箱 2 盾 + 1 锤 3150 g，箱内无木碗")
	_check(before_extract_carried["weight_grams"] == 450 and bowl_ids.size() == 3 and bowl_ids.size() == _carried()["instances"].size(), "随身仅 3 件木碗共 450 g")
	_check(_warehouse().items.is_empty() and _entry.was_expedition_active(), "撤离前仓库未变、活动标记仍在")

	# 8) 写盘失败重试：在隔离槽位创建 .tmp 目录让保存失败，物品/仓库/标记必须全部保留。
	var before_fail_ws = _warehouse()
	var before_fail_saved := FileAccess.get_file_as_string(_path)
	_check(DirAccess.make_dir_absolute(_path + ".tmp") == OK, "创建 .tmp 目录模拟写盘失败")
	await _move_to_extraction()
	var facility = world.get_current_extraction_facility()
	_check(facility != null and world.get_active_interaction_target() == facility, "失败用例前撤离设施成为 F 目标")
	_press_key(KEY_F)
	var failed_op: int = int(_exp_manager._extraction_operation_id)
	var failed_recovered: bool = await _wait_until(func() -> bool:
		return (_exp_manager._terminal_state == _terminal_active
			and _gm.get("_transition_in_progress") == false
			and is_instance_valid(facility) and _exp_manager.interaction_prompt.visible
			and _prompt_text().contains("保存失败"))
	, 90)
	_check(failed_recovered, "写盘失败后撤回 EXTRACTING 并显示失败原因")
	_check(_exp_manager._expedition_player_data.is_extraction_unlocked(), "撤离写盘失败保留解锁资格")
	_check(failed_op > 0 and current_scene == _exp and current_scene.scene_file_path == EXPEDITION_PATH, "保存失败后仍停留在远征场景")
	_check(_exp_manager._terminal_state == _terminal_active and not _exp.is_extraction_pending(failed_op), "失败操作已释放，可原地重试")
	if is_instance_valid(facility):
		_check(_prompt_text().contains("撤离未完成") and _prompt_text().contains("战利品入库保存失败"), "撤离设施提示显示具体失败原因")
	_check(_same_warehouse(_warehouse(), before_fail_ws) and _warehouse().revision == before_fail_ws.revision, "保存失败后仓库快照完全不变")
	_check(FileAccess.get_file_as_string(_path) == before_fail_saved, "保存失败后磁盘存档字节不变")
	_check(_entry.was_expedition_active() and _saved_module().get("expedition_was_active") == true, "保存失败后 active 标记保留")
	var after_fail_storage := _storage_box()
	var after_fail_carried := _carried()
	_check(after_fail_storage["weight_grams"] == 3150 and _sorted_ints(_instance_ids(after_fail_storage, SHIELD)) == _sorted_ints([shield_1_id, shield_2_id])
		and _sorted_ints(_instance_ids(after_fail_storage, HAMMER)) == [hammer_id], "保存失败后箱内实例与重量不变")
	_check(after_fail_carried["weight_grams"] == 450 and _sorted_ints(_instance_ids(after_fail_carried, BOWL)) == bowl_ids, "保存失败后随身 3 碗实例与重量不变")
	_check(DirAccess.dir_exists_absolute(_path + ".tmp"), "失败后 .tmp 故障仍存在")
	var stale_settlement = _exp.build_extraction_settlement(failed_op)
	_check(not stale_settlement.succeeded and stale_settlement.loot_quantities.is_empty(), "失败操作结算无效且不带收益")
	_check(not _entry.commit_extraction(stale_settlement), "失败操作不能入库")
	_check(not _exp.reject_extraction(RejectionRequest.new(failed_op, "迟到拒绝")), "已失败操作不能再次拒绝")
	_check(DirAccess.remove_absolute(_path + ".tmp") == OK and not DirAccess.dir_exists_absolute(_path + ".tmp"), "移除 .tmp 故障目录")
	var facility_ready_again: bool = await _wait_until(func() -> bool:
		return is_instance_valid(facility) and world.get_active_interaction_target() == facility
	, 90)
	_check(facility_ready_again, "恢复写盘后撤离设施重新成为 F 目标")
	_press_key(KEY_F)
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "移除故障后重新 F 撤离成功切回 Base")
	if not reached_base:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var ws = _warehouse()
	_check(ws.items.size() == 2 and _item_count(ws, SHIELD) == 2 and _item_count(ws, HAMMER) == 1 and _item_count(ws, BOWL) == 0, "成功撤离仅箱内 2 盾 + 1 锤入库，随身 3 碗不带回")
	_check(ws.total_weight_grams == 3150 and ws.overweight_grams == 0 and ws.limit_grams == 10000, "仓库总增 3150 g，未超重")
	_check(_material_map(ws) == BASELINE_MATERIALS and _gold() == BASELINE_GOLD, "撤离入库不改五种材料与 prototype_gold")
	_check(not _entry.was_expedition_active(), "成功入库清除活动标记")
	var saved := _saved_module()
	_check(saved.get("expedition_was_active") == false and saved.get("prototype_gold") == BASELINE_GOLD, "磁盘 active=false 且黄金不变")
	var saved_loot: Variant = saved.get("warehouse_loot")
	_check(saved_loot is Dictionary and int(saved_loot.get(String(SHIELD), 0)) == 2 and int(saved_loot.get(String(HAMMER), 0)) == 1 and not saved_loot.has(String(BOWL)), "磁盘仓库只含 2 盾 + 1 锤")
	var saved_materials: Variant = saved.get("materials")
	_check(saved_materials is Dictionary and int(saved_materials.get(String(WOOD), -1)) == 3 and int(saved_materials.get(String(IRON), -1)) == 5 and int(saved_materials.get(String(STEEL), -1)) == 7 and int(saved_materials.get(String(LEATHER), -1)) == 11 and int(saved_materials.get(String(CLOTH), -1)) == 13, "磁盘材料保持基线")
	_check(_reload(), "撤离后重载隔离档")
	var ws_reloaded = _warehouse()
	_check(_same_warehouse(ws_reloaded, ws) and ws_reloaded.total_weight_grams == 3150, "重载后仓库仍为 2 盾 + 1 锤 3150 g")
	_check(_material_map(ws_reloaded) == BASELINE_MATERIALS and _gold() == BASELINE_GOLD, "重载后材料与黄金不变")
	_check(not _entry.was_expedition_active() and _entry.get_expedition_block_reason().is_empty(), "重载后 active=false 且可再次出征")
	_check(_entry.prepare_expedition() != null, "重载后可准备下一次出征")

	# 9) Base 真实分解台：手动分解 2 盾 + 1 锤，释放 3150 g，木材 +14、铁 +12。
	var ui = _base.get("base_ui")
	_check(ui != null and _base_script != null, "Base 场景与脚本可用")
	await _move_base_player_to(_base.get("dismantle_area"))
	_base_press("interact")
	_check(_base.get("_modal") == _base_script.Modal.DISMANTLE, "Base 分解台 F 打开分解模式")
	var base_panel = ui.get_node("%WarehousePanel")
	_check(base_panel.visible and String(base_panel.get_node("%Title").text) == "分解台", "仓库面板进入分解台模式")
	var saved_before_preview := FileAccess.get_file_as_string(_path)
	base_panel._set_quantity(SHIELD, 2)
	base_panel._set_quantity(HAMMER, 1)
	var yield_text := String(base_panel.get_node("%YieldLabel").text)
	_check(yield_text.contains("木材 +14") and yield_text.contains("铁 +12"), "分解预览显示 2 盾 + 1 锤 = 木材 +14 / 铁 +12")
	_check(String(base_panel.get_node("%ReleaseLabel").text).contains("3150") and String(base_panel.get_node("%RemainingLabel").text).contains("0 g"), "分解预览释放 3150 g 并归零")
	_check(not base_panel.get_node("%SubmitButton").disabled, "预览有效后确认按钮可用")
	_check(FileAccess.get_file_as_string(_path) == saved_before_preview, "分解预览不写盘")
	base_panel.get_node("%SubmitButton").pressed.emit()
	await process_frame
	var after_dismantle = _warehouse()
	_check(after_dismantle.items.is_empty() and after_dismantle.total_weight_grams == 0 and after_dismantle.overweight_grams == 0, "真实分解后仓库清空并释放 3150 g")
	_check(_material_map(after_dismantle) == {WOOD: 17, IRON: 17, STEEL: 7, LEATHER: 11, CLOTH: 13}, "分解后相对基线木材 +14、铁 +12，其余材料不变")
	_check(_gold() == BASELINE_GOLD and not _entry.was_expedition_active(), "分解不改 prototype_gold 且 active=false")
	var saved_after_dismantle := _saved_module()
	var saved_loot_after: Variant = saved_after_dismantle.get("warehouse_loot")
	_check(saved_loot_after is Dictionary and saved_loot_after.is_empty(), "分解结果已写入隔离档")
	_check(String(base_panel.get_node("%FeedbackLabel").text).contains("分解成功"), "分解面板显示成功反馈")
	_check(String(base_panel.get_node("%WeightLabel").text).contains("0 / 10000 g") and String(base_panel.get_node("%WeightLabel").text).contains("超重值：0 g"), "分解后面板仓库重量刷新")
	_check(String(base_panel.get_node("%MaterialsLabel").text).contains("木材 17") and String(base_panel.get_node("%MaterialsLabel").text).contains("铁 17"), "分解后面板材料刷新")
	_check(String(ui.get_node("%MaterialBalances").text).contains("木材 17") and String(ui.get_node("%MaterialBalances").text).contains("铁 17"), "Base 顶部材料栏刷新")
	_check(base_panel.get_node("%EmptyLabel").visible and base_panel.get_node("%ItemsBox").get_child_count() == 0, "分解后列表显示空状态")
	_base_press("ui_cancel")
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and not base_panel.visible and _base_controls_restored(), "ESC 关闭分解台并恢复探索控制")
	_check(_reload(), "分解后重载隔离档")
	var final_ws = _warehouse()
	_check(final_ws.items.is_empty() and final_ws.total_weight_grams == 0 and _material_map(final_ws) == {WOOD: 17, IRON: 17, STEEL: 7, LEATHER: 11, CLOTH: 13}, "重载后分解结果保留")
	_check(_entry.get_expedition_block_reason().is_empty() and _entry.prepare_expedition() != null, "分解减轻后可再次从 Base 出征")
	_check(FileAccess.get_file_as_string(_path) != saved_before_preview, "分解成功后磁盘存档已更新")
	return true


# 从 Base 的真实入口 F 确认框启动一次远征。
func _start_expedition_from_base() -> bool:
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "当前场景为 Base")
		return false
	var ui = _base.get("base_ui")
	if ui == null:
		_check(false, "BaseUI 可用")
		return false
	await _move_base_player_to(_base.get("entrance_area"))
	_check(ui.get_node("Prompt/Action").text.contains("进入远征") and ui.get_node("Prompt").visible, "基地入口显示屏幕提示")
	_check(_base.get("_selected_area") == _base.get("entrance_area"), "Base 入口 Area 与真实玩家重叠")
	_press_key(KEY_E)
	_check(_base.get("_modal") == _base_script.Modal.NONE, "旧 E 不触发出征")
	_press_key(KEY_F)
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION, "基地入口 F 打开出征确认")
	_check(not ui.get_node("Prompt").visible, "出征确认隐藏 F 提示")
	var dialog: ConfirmationDialog = ui.get_node("%ExpeditionConfirmation")
	dialog.get_ok_button().pressed.emit()
	var loaded: bool = await _wait_scene(EXPEDITION_PATH)
	_check(loaded, "基地确认出征后切到 ExpeditionSystem")
	if not loaded:
		return false
	_exp = current_scene
	_exp_manager = _exp._expedition_manager if _exp != null else null
	_base = null
	if _exp == null or _exp_manager == null:
		_check(false, "出征场景 Entry/Manager 就绪")
		return false
	return true


# 直接由应用入口启动一次远征（不经过 Base 入口 UI），用于保存后切场失败重试场景。
func _start_expedition_direct() -> bool:
	_check(_gm.start_expedition(), "GameManager.start_expedition 直接接受启动")
	var loaded: bool = await _wait_scene(EXPEDITION_PATH)
	_check(loaded, "应用层切到 ExpeditionSystem")
	if not loaded:
		return false
	_exp = current_scene
	_exp_manager = _exp._expedition_manager if _exp != null else null
	_base = null
	if _exp == null or _exp_manager == null:
		_check(false, "出征场景 Entry/Manager 就绪")
		return false
	return true


# 按 CSV 定义汇总一组战利品的总克重。
func _expected_weight(ids: Array) -> int:
	var total := 0
	for id in ids:
		total += int(_loot_defs[StringName(id)].get_weight_grams())
	return total


# 场景 2：真实三轮搬运装满 5 kg 储物箱，验证单件/整批容量拒绝，随后调试返回。
func _scenario_storage_capacity_and_debug_return() -> bool:
	_note("场景 2：储物箱 5 kg 满载拒绝 + 调试返回")
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "场景 2 从 Base 开始")
		return false
	if not await _start_expedition_from_base():
		return false
	if not await _wait_expedition_ready(_exp):
		_check(false, "第三次进入初始房就绪")
		return false
	_check(_pickups(_exp_manager).size() == 20, "新地图重新摆放 20 件正式战利品（不继承上次补充）")
	var world = _exp_manager.world_manager
	var cargo = _cargo()
	if cargo == null:
		_check(false, "远征战利品容器可用")
		return false
	_check(cargo.get_carried_snapshot()["limit_grams"] == 2000 and cargo.get_storage_snapshot()["limit_grams"] == 5000, "本次远征随身 2 kg / 储物箱 5 kg 上限")
	var trips := [[SHIELD, HAMMER], [HELMET, BACKPACK], [CLOAK, STATUE, CANDLESTICK]]
	var expected_after := [1950, 3600, 5000]
	for trip_index in range(trips.size()):
		var trip: Array = trips[trip_index]
		for id in trip:
			if not await _pick_loot(id):
				return false
		_check(_carried()["weight_grams"] == _expected_weight(trip), "第 %d 轮随身负重符合 CSV 克重" % (trip_index + 1))
		var panel = await _open_storage_panel()
		if panel == null:
			return false
		panel.get_node("%DepositAll").pressed.emit()
		await process_frame
		_check(_storage_box()["weight_grams"] == expected_after[trip_index], "第 %d 轮 DepositAll 后箱内 %d g" % [trip_index + 1, expected_after[trip_index]])
		_check(_carried()["instances"].is_empty() and _panel_weight(panel, "carried") == "0 / 2 kg", "第 %d 轮转存后随身清空" % (trip_index + 1))
		_check(_panel_weight(panel, "storage") == "%s / 5 kg" % _kg(expected_after[trip_index]), "第 %d 轮面板箱重刷新" % (trip_index + 1))
		_check(panel.get_node("%DepositAll").disabled, "第 %d 轮转存后整批按钮禁用" % (trip_index + 1))
		await _close_storage_panel(panel)
	var full_storage := _storage_box()
	_check(full_storage["weight_grams"] == 5000 and full_storage["instances"].size() == 7, "储物箱恰好装满 5000 g / 7 件")
	_check(full_storage["quantities"].get(SHIELD, 0) == 1 and full_storage["quantities"].get(HAMMER, 0) == 1 and full_storage["quantities"].get(HELMET, 0) == 1
		and full_storage["quantities"].get(BACKPACK, 0) == 1 and full_storage["quantities"].get(CLOAK, 0) == 1
		and full_storage["quantities"].get(STATUE, 0) == 1 and full_storage["quantities"].get(CANDLESTICK, 0) == 1, "满箱为 7 种各一件")
	_check(_warehouse().items.is_empty() and _entry.was_expedition_active(), "容量测试期间基地仓库仍为空、活动标记在")

	# 再拾木碗 150 g，对已满的 5 kg 储物箱分别尝试单件拖放与整批转移。
	if not await _pick_loot(BOWL):
		return false
	_check(_carried()["weight_grams"] == 150 and _carried()["quantities"].get(BOWL, 0) == 1, "随身带入待转存木碗 150 g")
	var panel = await _open_storage_panel()
	if panel == null:
		return false
	_check(_panel_weight(panel, "carried") == "0.15 / 2 kg" and _panel_weight(panel, "storage") == "5 / 5 kg", "满载面板显示 0.15 / 2 kg 与 5 / 5 kg")
	_check(_row_texts(panel.get_node("%CarriedRows")).size() == 1 and _row_texts(panel.get_node("%StorageRows")).size() == 7, "满载面板 1 件随身 / 7 件箱内")
	var bowl_ids_now := _instance_ids(_carried(), BOWL)
	var bowl_id: int = bowl_ids_now[0] if bowl_ids_now.size() == 1 else -1
	var full_ids := _sorted_ints(full_storage["instances"].keys())
	var drag := _drag_payload(panel, bowl_id)
	_check(bowl_id > 0 and panel._can_accept_drop(Vector2.ZERO, drag), "面板接受当前木碗实例拖放载荷")
	panel._receive_drop(Vector2.ZERO, drag)
	await process_frame
	var after_single_full := _storage_box()
	_check(after_single_full["weight_grams"] == 5000 and _sorted_ints(after_single_full["instances"].keys()) == full_ids, "单件转存被 5 kg 上限拒绝：箱内 7 件仍为 5000 g")
	_check(_carried()["weight_grams"] == 150 and _sorted_ints(_instance_ids(_carried(), BOWL)) == [bowl_id], "单件拒绝后木碗仍在随身且实例 ID 不变")
	_check(String(panel.get_node("%Status").text).contains("储物箱剩余承重不足"), "单件满载拒绝提示含储物箱剩余承重不足")
	_check(_panel_weight(panel, "carried") == "0.15 / 2 kg" and _panel_weight(panel, "storage") == "5 / 5 kg", "单件拒绝后面板重量保持不变")
	_check(_row_texts(panel.get_node("%CarriedRows")).size() == 1 and _row_texts(panel.get_node("%StorageRows")).size() == 7, "单件拒绝后两侧行数不变")
	panel.get_node("%DepositAll").pressed.emit()
	await process_frame
	var after_all_full := _storage_box()
	_check(after_all_full["weight_grams"] == 5000 and _sorted_ints(after_all_full["instances"].keys()) == full_ids and after_all_full["instances"].size() == 7, "整批转移被 5 kg 上限拒绝：箱内 7 件一件未动")
	_check(_carried()["weight_grams"] == 150 and _sorted_ints(_instance_ids(_carried(), BOWL)) == [bowl_id], "整批拒绝后随身木碗不变")
	var full_status := String(panel.get_node("%Status").text)
	_check(full_status.contains("储物箱还差") and full_status.contains("0.15") and full_status.contains("未转移任何物品"), "整批满载提示显示还差 0.15 kg 且未转移任何物品")
	_check(not panel.get_node("%DepositAll").disabled, "满载拒绝后仍有随身物品，整批按钮保持可用")
	_check(_warehouse().items.is_empty() and _entry.was_expedition_active(), "容量拒绝不写回仓库也不清除活动标记")
	await _close_storage_panel(panel)

	# 调试返回：箱内 7 件 + 随身木碗不得带回，active 清除。
	var before_return_ws = _warehouse()
	var before_return_saved := FileAccess.get_file_as_string(_path)
	_check(before_return_ws.items.is_empty() and _material_map(before_return_ws) == MATERIALS_AFTER_DISMANTLE and _gold() == BASELINE_GOLD, "调试返回前仓库为空且材料保持分解后基线")
	_check(_entry.was_expedition_active() and _saved_module().get("expedition_was_active") == true, "调试返回前 active=true")
	_check(current_scene == _exp and _exp.can_return_to_base(), "当前探索态满足调试返回条件")
	_check(OS.is_debug_build(), "调试构建允许 return_to_base")
	var returned: bool = _gm.return_to_base()
	_check(returned, "GameManager.return_to_base() 接受调试返回")
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "调试返回切回 Base")
	if not reached_base:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	_check(_same_warehouse(_warehouse(), before_return_ws) and _warehouse().items.is_empty() and _warehouse().total_weight_grams == 0, "调试返回后仓库不变（箱内 7 件与随身木碗均未入库）")
	_check(_material_map(_warehouse()) == MATERIALS_AFTER_DISMANTLE and _gold() == BASELINE_GOLD, "调试返回后材料与 prototype_gold 不变")
	_check(not _entry.was_expedition_active() and _saved_module().get("expedition_was_active") == false, "调试返回清除 active 并落盘")
	_check(FileAccess.get_file_as_string(_path) != before_return_saved, "调试返回写入新的非活动存档")
	_check(_gm.get("_transition_in_progress") == false, "调试返回切场锁释放")
	_check(_entry.get_expedition_block_reason().is_empty() and _entry.prepare_expedition() != null, "调试返回后 Base 可直接再次出征")
	return true


# 场景 3：保存成功后切场失败只允许重试返回，重复结算/旧事件不重复入账。
func _scenario_return_retry_and_duplicate_protection() -> bool:
	_note("场景 3：切场失败重试与重复撤离保护")
	if not await _start_expedition_direct():
		return false
	if not await _wait_expedition_ready(_exp):
		_check(false, "第四次进入初始房就绪")
		return false
	_check(_pickups(_exp_manager).size() == 20, "新地图重新摆放 20 件正式战利品")
	var world = _exp_manager.world_manager
	_check(_warehouse().items.is_empty() and _material_map(_warehouse()) == MATERIALS_AFTER_DISMANTLE, "重试场景前仓库为空、材料保持基线")

	# 临时断开 GameManager 的撤离处理，让真实 F 请求只进入远征 EXTRACTING。
	var handler := Callable(_gm, "_on_extraction_requested").bind(_exp)
	var was_connected: bool = _exp.extraction_requested.is_connected(handler)
	_check(was_connected, "GameManager 已连接本次远征的 extraction_requested")
	if was_connected:
		_exp.extraction_requested.disconnect(handler)
	_check(not _exp.extraction_requested.is_connected(handler), "临时断开 GameManager 撤离处理")
	if not await _pick_loot(SHIELD):
		return false
	if not await _pick_loot(HAMMER):
		return false
	_check(_carried()["weight_grams"] == 1950 and _storage_box()["weight_grams"] == 0, "待撤离：随身盾 1 + 锤 1，箱内为空")
	# 撤离只结算箱内物品：先把真实拾取的 1 盾 + 1 锤经面板整批转存。
	var panel = await _open_storage_panel()
	if panel == null:
		return false
	panel.get_node("%DepositAll").pressed.emit()
	await process_frame
	_check(_storage_box()["weight_grams"] == 1950 and _carried()["weight_grams"] == 0, "整批转存后箱内 1 盾 + 1 锤 1950 g，随身清空")
	_check(_storage_box()["instances"].size() == 2 and _storage_box()["quantities"].get(SHIELD, 0) == 1 and _storage_box()["quantities"].get(HAMMER, 0) == 1, "待撤离箱内快照为 1 盾 + 1 锤")
	await _close_storage_panel(panel)
	await _move_to_extraction()
	var facility = world.get_current_extraction_facility()
	_check(facility != null and world.get_active_interaction_target() == facility, "撤离设施成为 F 目标")
	_press_key(KEY_F)
	await process_frame
	var op: int = int(_exp_manager._extraction_operation_id)
	_check(op > 0 and _exp_manager._terminal_state == _terminal_extracting, "真实 F 让远征进入 EXTRACTING 并取得 operation_id")
	_check(_exp.is_extraction_pending(op) and not _exp.is_extraction_return_pending(op), "Entry 查询：操作进行中且尚未待返回")
	_check(current_scene == _exp and _gm.get("_transition_in_progress") == false, "仅进入 EXTRACTING，未触发应用切场")
	_check(world.get_active_interaction_target() == null and not world._interaction_allowed, "EXTRACTING 期间撤销 F 交互资格")
	var saved_before := FileAccess.get_file_as_string(_path)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(_exp_manager._terminal_state == _terminal_extracting and int(_exp_manager._extraction_operation_id) == op, "EXTRACTING 期间重复 F 不会追加操作")
	_check(FileAccess.get_file_as_string(_path) == saved_before and _entry.was_expedition_active(), "EXTRACTING 期间未写盘且 active=true")

	# 结算契约：错误操作号/失败结果/非法操作号均不改变任何状态。
	var invalid = _exp.build_extraction_settlement(op + 99)
	_check(not invalid.succeeded and invalid.operation_id == op + 99 and invalid.loot_quantities.is_empty() and not invalid.failure_reason.is_empty(), "错误 operation_id 的结算失败且不带收益")
	var settlement = _exp.build_extraction_settlement(op)
	_check(settlement.succeeded and settlement.operation_id == op and settlement.failure_reason.is_empty(), "当前操作生成成功结算")
	_check(settlement.loot_quantities.size() == 2 and settlement.loot_quantities.get(SHIELD, 0) == 1 and settlement.loot_quantities.get(HAMMER, 0) == 1, "结算只含箱内 1 盾 + 1 锤（随身不计）")
	var failed_result := Settlement.new(op, "模拟失败", {SHIELD: 5})
	_check(not failed_result.succeeded and failed_result.loot_quantities.is_empty(), "失败结算不携带收益")
	_check(not _entry.commit_extraction(failed_result), "失败结算被 commit_extraction 拒绝")
	_check(not _entry.commit_extraction(Settlement.new(0, "", {SHIELD: 1})), "operation_id=0 的结算被拒绝")
	_check(_entry.was_expedition_active() and _warehouse().items.is_empty() and _exp_manager._terminal_state == _terminal_extracting, "被拒绝结算不改变活动标记、仓库或 EXTRACTING 状态")

	# 手工走真实提交链：commit_extraction → confirm_extraction_committed → 模拟切场失败。
	_check(_entry.commit_extraction(settlement), "手工提交有效结算成功")
	var after_commit_ws = _warehouse()
	_check(after_commit_ws.total_weight_grams == 1950 and _item_count(after_commit_ws, SHIELD) == 1 and _item_count(after_commit_ws, HAMMER) == 1, "手工提交后仓库入库 1950 g")
	_check(_material_map(after_commit_ws) == MATERIALS_AFTER_DISMANTLE and _gold() == BASELINE_GOLD, "入库不改材料与 prototype_gold")
	_check(not _entry.was_expedition_active() and _saved_module().get("expedition_was_active") == false, "提交清除 active 并落盘")
	var after_commit_text := FileAccess.get_file_as_string(_path)
	_check(_exp.confirm_extraction_committed(op), "远征确认该操作已提交")
	_check(_exp_manager._terminal_state == _terminal_extracted and _exp.is_extraction_return_pending(op), "终局进入 EXTRACTED 并保持待返回身份")
	_check(not _exp.is_extraction_pending(op), "已提交操作不再是 EXTRACTING")
	_check(not _exp.confirm_extraction_committed(op), "重复 confirm 被拒绝")

	# 模拟保存成功后切场失败：只显示返回重试界面。
	_gm._return_after_extraction(_exp, op, null)
	await process_frame
	await process_frame
	var result_ui = _exp_manager.result_ui
	var retry_panel: Control = result_ui.get("extraction_retry_panel")
	var retry_button: Button = result_ui.get("extraction_retry_button")
	_check(retry_panel != null and retry_panel.visible and retry_button != null and retry_button.visible, "切场失败后显示返回重试界面与按钮")
	_check(not result_ui.get("victory_panel").visible and not result_ui.get("game_over_panel").visible, "返回重试不混用战斗结果面板")
	_check(_gm.get("_transition_in_progress") == false and current_scene == _exp, "切场失败后仍停留远征且应用锁已释放")
	_check(world.player_visual.current_mode == "modal" and not world.can_interact_in_exploration(), "返回重试期间锁定探索输入")
	_check(world.get_active_interaction_target() == null and _exp_manager._terminal_state == _terminal_extracted, "已提交终局不再提供 F 交互")

	# 重复请求与旧事件：不得二次入库、不得切场。
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(_exp_manager._terminal_state == _terminal_extracted and int(_exp_manager._extraction_operation_id) == op, "EXTRACTED 后按 F 不产生新操作")
	_check(not _entry.commit_extraction(settlement), "同一结算重复 commit_extraction 被拒绝")
	_check(not _entry.commit_extraction(Settlement.new(op, "", {HAMMER: 3})), "同操作新构造的结算同样被活动标记拒绝")
	_check(_same_warehouse(_warehouse(), after_commit_ws) and FileAccess.get_file_as_string(_path) == after_commit_text, "重复结算后仓库与存档保持不变")
	_exp.extraction_requested.connect(handler)
	_check(_exp.extraction_requested.is_connected(handler), "重新接回 GameManager 撤离处理以重放旧事件")
	_exp.extraction_requested.emit(ExtractionEvent.new(op))
	await process_frame
	await process_frame
	_check(current_scene == _exp and retry_panel.visible and _gm.get("_transition_in_progress") == false, "重放旧撤离事件不切场、不关闭重试界面")
	_check(_same_warehouse(_warehouse(), after_commit_ws) and FileAccess.get_file_as_string(_path) == after_commit_text, "重放旧撤离事件不重复入账、不写盘")
	_check(_exp_manager._terminal_state == _terminal_extracted, "旧撤离事件不改变已提交终局")
	_exp.extraction_return_retry_requested.emit(ExtractionEvent.new(op + 7))
	await process_frame
	_check(current_scene == _exp and retry_panel.visible and _gm.get("_transition_in_progress") == false, "错误操作号的返回重试事件被忽略")
	_check(not _exp.reject_extraction(RejectionRequest.new(op, "迟到拒绝")), "已提交操作拒绝迟到 reject")
	_check(_exp_manager._terminal_state == _terminal_extracted and _same_warehouse(_warehouse(), after_commit_ws), "迟到 reject 不改变终局与仓库")

	# 从结果 UI 重试按钮返回 Base：只切场，不再结算。
	retry_button.pressed.emit()
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "结果 UI 重试按钮切回 Base")
	if not reached_base:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	_check(_same_warehouse(_warehouse(), after_commit_ws) and _warehouse().total_weight_grams == 1950, "重试返回后仓库仍为 1950 g（未重复入账）")
	_check(_item_count(_warehouse(), SHIELD) == 1 and _item_count(_warehouse(), HAMMER) == 1 and _item_count(_warehouse(), BOWL) == 0, "重试返回后仅 1 盾 + 1 锤，无额外物品")
	_check(_material_map(_warehouse()) == MATERIALS_AFTER_DISMANTLE and _gold() == BASELINE_GOLD, "重试返回后材料与黄金不变")
	_check(not _entry.was_expedition_active() and _saved_module().get("expedition_was_active") == false, "重试返回后 active=false")
	_check(FileAccess.get_file_as_string(_path) == after_commit_text, "重试返回不再写盘，存档保持已提交结果")
	_check(_gm.get("_transition_in_progress") == false, "重试切场后应用层锁释放")
	return true


# 场景 4：接近上限仓库出征并合法超重入库；分解减轻后恢复可出征。
func _scenario_overweight_extraction_and_relief() -> bool:
	_note("场景 4：仓库超重入库与分解减轻恢复")
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "场景 4 从 Base 开始")
		return false
	_check(_seed_warehouse({SHIELD: 7, HAMMER: 1}), "注入接近上限库存：7 盾 + 1 锤 = 9150 g")
	var seeded = _warehouse()
	_check(seeded.total_weight_grams == 9150 and seeded.overweight_grams == 0 and _item_count(seeded, SHIELD) == 7 and _item_count(seeded, HAMMER) == 1, "接近上限库存快照 9150 / 10000 g")
	_check(_material_map(seeded) == MATERIALS_AFTER_DISMANTLE and _gold() == BASELINE_GOLD, "注入库存不改变材料与黄金")
	_check(_entry.get_expedition_block_reason().is_empty() and _entry.prepare_expedition() != null, "未超重时允许 prepare_expedition 与出征")
	if not await _start_expedition_from_base():
		return false
	if not await _wait_expedition_ready(_exp):
		_check(false, "第五次进入初始房就绪")
		return false
	_check(_pickups(_exp_manager).size() == 20, "新地图重新摆放 20 件正式战利品")
	if not await _pick_loot(SHIELD):
		return false
	_check(_carried()["weight_grams"] == 1200, "仅拾取 1 盾准备入库")
	var panel = await _open_storage_panel()
	if panel == null:
		return false
	panel.get_node("%DepositAll").pressed.emit()
	await process_frame
	_check(_storage_box()["weight_grams"] == 1200 and _storage_box()["quantities"].get(SHIELD, 0) == 1 and _carried()["instances"].is_empty(), "入箱 1 盾 1200 g 后待撤离")
	await _close_storage_panel(panel)
	await _move_to_extraction()
	var world = _exp_manager.world_manager
	var facility = world.get_current_extraction_facility()
	_check(facility != null and world.get_active_interaction_target() == facility, "撤离设施成为 F 目标")
	_press_key(KEY_F)
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "超重前的正常 GameManager F 撤离切回 Base")
	if not reached_base:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var ws = _warehouse()
	_check(ws.total_weight_grams == 10350 and ws.overweight_grams == 350 and _item_count(ws, SHIELD) == 8 and _item_count(ws, HAMMER) == 1, "合法超重入库：8 盾 + 1 锤 = 10350 g / 超重 350 g")
	_check(_material_map(ws) == MATERIALS_AFTER_DISMANTLE and _gold() == BASELINE_GOLD, "超重入库不改材料与黄金")
	_check(not _entry.was_expedition_active() and _saved_module().get("expedition_was_active") == false, "超重入库后 active=false")
	var saved_ws: Variant = _saved_module().get("warehouse_loot")
	_check(saved_ws is Dictionary and int(saved_ws.get(String(SHIELD), 0)) == 8 and int(saved_ws.get(String(HAMMER), 0)) == 1, "超重库存已落盘")
	var block_reason: String = _entry.get_expedition_block_reason()
	_check(not block_reason.is_empty() and block_reason.contains("350") and block_reason.contains("10350") and block_reason.contains("10000") and block_reason.contains("分解台"), "超重阻止原因含超重克数与分解台指引")
	_check(_entry.prepare_expedition() == null, "超重时 prepare_expedition 返回 null")
	_check(not _entry.save_with_expedition_marker(true) and not _entry.was_expedition_active(), "超重时拒绝新置 active 标记")

	# Base 入口确认也会被超重阻止，不切场。
	var ui = _base.get("base_ui")
	await _move_base_player_to(_base.get("entrance_area"))
	_press_key(KEY_E)
	_check(_base.get("_modal") == _base_script.Modal.NONE, "旧 E 不触发出征")
	_press_key(KEY_F)
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION, "超重时 Base 入口仍可打开确认窗")
	_check(not ui.get_node("Prompt").visible, "出征确认隐藏 F 提示")
	var dialog: ConfirmationDialog = ui.get_node("%ExpeditionConfirmation")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	_check(dialog.dialog_text.contains("350") and dialog.dialog_text.contains("分解台"), "确认出征显示超重提示与分解台位置")
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION and not _base.get("_entry_requested") and current_scene == _base and _gm.get("_transition_in_progress") == false, "超重确认不启动远征或切场")
	_base_press("ui_cancel")
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _base_controls_restored(), "超重确认窗 ESC 关闭并恢复控制")

	# Base 真实分解台分解 1 盾，减至 9150 g 后解除超重。
	await _move_base_player_to(_base.get("dismantle_area"))
	_base_press("interact")
	_check(_base.get("_modal") == _base_script.Modal.DISMANTLE, "Base 分解台 F 打开分解模式")
	var base_panel = ui.get_node("%WarehousePanel")
	base_panel._set_quantity(SHIELD, 1)
	_check(String(base_panel.get_node("%YieldLabel").text).contains("木材 +6") and String(base_panel.get_node("%YieldLabel").text).contains("铁 +4"), "分解 1 盾预览 木材 +6 / 铁 +4")
	_check(String(base_panel.get_node("%ReleaseLabel").text).contains("1200") and String(base_panel.get_node("%RemainingLabel").text).contains("9150"), "分解 1 盾预览释放 1200 g、剩余 9150 g")
	base_panel.get_node("%SubmitButton").pressed.emit()
	await process_frame
	var relieved = _warehouse()
	_check(relieved.total_weight_grams == 9150 and relieved.overweight_grams == 0 and _item_count(relieved, SHIELD) == 7 and _item_count(relieved, HAMMER) == 1, "分解 1 盾后仓库 7 盾 + 1 锤 = 9150 g，不再超重")
	_check(_material_map(relieved) == MATERIALS_AFTER_RELIEF and _gold() == BASELINE_GOLD, "分解后木材 23 / 铁 21，其余材料与黄金不变")
	_check(String(base_panel.get_node("%FeedbackLabel").text).contains("分解成功"), "超重分解面板显示成功")
	_check(String(base_panel.get_node("%WeightLabel").text).contains("9150 / 10000 g") and String(base_panel.get_node("%WeightLabel").text).contains("超重值：0 g"), "超重分解后面板重量刷新")
	_check(String(ui.get_node("%MaterialBalances").text).contains("木材 23") and String(ui.get_node("%MaterialBalances").text).contains("铁 21"), "Base 顶部材料栏刷新到 23 / 21")
	_base_press("ui_cancel")
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _base_controls_restored(), "关闭分解台恢复控制")
	_check(_entry.get_expedition_block_reason().is_empty() and _entry.prepare_expedition() != null, "分解减轻后解除出征阻止")
	_check(_reload(), "超重解除后重载隔离档")
	_check(_warehouse().total_weight_grams == 9150 and _item_count(_warehouse(), SHIELD) == 7 and _item_count(_warehouse(), HAMMER) == 1, "重载后超重解除结果保留")
	_check(_material_map(_warehouse()) == MATERIALS_AFTER_RELIEF and _gold() == BASELINE_GOLD, "重载后材料 23 / 21 与黄金不变")
	_check(_entry.get_expedition_block_reason().is_empty() and _entry.prepare_expedition() != null, "重载后仍可再次出征")
	return true


# 场景 5：死亡确认经真实 RestartButton 信号链清空携带消耗品、不带回战利品且保留仓库消耗品。
func _scenario_death_return_discards_loot() -> bool:
	_note("场景 5：死亡确认返回不带回战利品且清空随身消耗品")
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "场景 5 从 Base 开始")
		return false
	_check(_seed_exp_consumables({SMALL_C: 5, MEDIUM_C: 3}, {SMALL_C: 2, MEDIUM_C: 1}, [MEDIUM_C, &"", &"", &""]), "场景 5 预置仓库与背包消耗品")
	_check(_entry.get_expedition_block_reason().is_empty() and _entry.prepare_expedition() != null, "超重解除后可再次从 Base 出征")
	if not await _start_expedition_from_base():
		return false
	if not await _wait_expedition_ready(_exp):
		_check(false, "第六次进入初始房就绪")
		return false
	_check(_pickups(_exp_manager).size() == 20, "新地图重新摆放 20 件正式战利品")
	var world = _exp_manager.world_manager
	if not await _pick_loot(SHIELD):
		return false
	var panel = await _open_storage_panel()
	if panel == null:
		return false
	panel.get_node("%DepositAll").pressed.emit()
	await process_frame
	await _close_storage_panel(panel)
	if not await _pick_loot(HAMMER):
		return false
	if not await _pick_loot(BOWL):
		return false
	_check(_storage_box()["weight_grams"] == 1200 and _instance_ids(_storage_box(), SHIELD).size() == 1 and _storage_box()["instances"].size() == 1, "死亡返回前箱内有 1 件镶铁木盾 1200 g")
	_check(_carried()["weight_grams"] == 900 and _carried()["quantities"].get(HAMMER, 0) == 1 and _carried()["quantities"].get(BOWL, 0) == 1, "死亡返回前随身有铁锤 + 木碗 900 g")
	var before_ws = _warehouse()
	var before_saved := FileAccess.get_file_as_string(_path)
	_check(before_ws.total_weight_grams == 9150 and _item_count(before_ws, SHIELD) == 7 and _item_count(before_ws, HAMMER) == 1 and _item_count(before_ws, BOWL) == 0, "死亡返回前仓库 9150 g")
	var pre_c = _exp.get_expedition_consumable_snapshot().consumables
	_check(pre_c != null and pre_c.get_backpack_unequipped_quantity(SMALL_C) == 2 and pre_c.slots == [MEDIUM_C, &"", &"", &""] and pre_c.total_carried_count == 4, "死亡前远征持有出征消耗品副本")
	# 在当前地图的普通箱保留一件战利品，后续死亡回基地核对仓库未增加。
	var pending: RoomData.Chest
	for room in world.get_logical_rooms():
		if not room.get_loot_chests().is_empty():
			pending = room.get_loot_chests()[0]
			break
	if pending != null:
		var loot: Array[StringName] = [BOWL]
		_check(_cargo().initialize_chest(pending, loot, true) == 0, "E04 死亡前普通箱另有木碗和未领取血针")
	# 构造与真实战斗失败一致的结果终局（DEAD + 战斗结果 DEFEAT + HP=0），再点真实 RestartButton 走完整信号链。
	var bm = _exp_manager.battle_manager
	bm.battle_result = bm.BattleResult.DEFEAT
	_exp_manager._result_pending = true
	_exp_manager._terminal_state = _terminal_dead
	_exp_manager._death_return_committed = false
	_exp_manager._death_operation_id = 0
	_exp_manager._expedition_player_data.commit_battle_health(0.0)
	_exp_manager.result_ui.show_result(false)
	await process_frame
	_check(current_scene == _exp and _exp_manager._terminal_state == _terminal_dead and _exp.can_commit_death_return(), "失败终局满足死亡损失提交条件")
	_check(not _exp.can_return_to_base(), "DEAD 终局禁止 L 调试返回")
	_check(not _gm.get("_transition_in_progress") and _entry.was_expedition_active(), "死亡确认前无切场且 active=true")
	var restart_btn: Button = _exp_manager.result_ui.get("restart_button")
	_check(restart_btn != null and restart_btn.visible and _exp_manager.result_ui.get("game_over_panel").visible, "GameOverPanel 与返回基地按钮可见")
	restart_btn.pressed.emit()
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "死亡确认应用返回路径切回 Base")
	if not reached_base:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var after_ws = _warehouse()
	_check(_same_warehouse(after_ws, before_ws) and after_ws.total_weight_grams == 9150, "死亡返回后仓库完全不变（9150 g）")
	_check(_item_count(after_ws, SHIELD) == 7 and _item_count(after_ws, HAMMER) == 1 and _item_count(after_ws, BOWL) == 0, "死亡返回未带入箱内木盾、随身铁锤与木碗")
	_check(_material_map(after_ws) == MATERIALS_AFTER_RELIEF and _gold() == BASELINE_GOLD, "死亡返回后材料与黄金不变")
	_check(not _entry.was_expedition_active() and _saved_module().get("expedition_was_active") == false, "死亡返回清除 active 并落盘")
	_check(FileAccess.get_file_as_string(_path) != before_saved, "死亡返回写入新的非活动存档")
	_check(_gm.get("_transition_in_progress") == false, "死亡返回切场锁释放")
	_check(_entry.get_expedition_block_reason().is_empty() and _entry.prepare_expedition() != null, "死亡返回后 Base 可再次出征")
	var death_cs = _entry.get_consumable_snapshot()
	_check(
		death_cs != null and death_cs.backpack_unequipped_items.is_empty()
		and death_cs.slots == [&"", &"", &"", &""] and death_cs.total_carried_count == 0
		and death_cs.get_warehouse_quantity(SMALL_C) == 5 and death_cs.get_warehouse_quantity(MEDIUM_C) == 3,
		"死亡返回清空背包未装备与四槽且保留仓库消耗品 5/3"
	)
	_check(_saved_module().get("backpack_consumables") == {} and _saved_module().get("quick_slots") == ["", "", "", ""], "死亡清空结果已落盘为 v3 空容器")
	_check(_reload() and _entry.get_consumable_snapshot().total_carried_count == 0 and _entry.get_consumable_snapshot().get_warehouse_quantity(SMALL_C) == 5, "死亡损失重载后保持且不补赠品")
	return true



# ---------------------------------------------------------------------------
# 05B-1 场景 6：基地准备携带 -> 满血拒绝 -> 战斗扣血与阶段拒绝 -> 探索使用与调槽 ->
# 下一场战斗 HP 继承 -> 战利品并存 -> 成功撤离写回剩余消耗品与槽位。
# ---------------------------------------------------------------------------
func _scenario_consumable_carry_use_extract() -> bool:
	_note("场景 6：05B-1 远征携带、探索使用、HP 继承与成功撤离写回")
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "场景 6 从 Base 开始")
		return false
	var wh_seed := {SMALL_C: 5, MEDIUM_C: 4, LARGE_C: 2, SPECIAL_C: 3}
	var bag_seed := {SMALL_C: 2, MEDIUM_C: 2, LARGE_C: 1}
	var slots_seed: Array = [SMALL_C, MEDIUM_C, LARGE_C, &""]
	if not _seed_exp_consumables(wh_seed, bag_seed, slots_seed):
		_check(false, "场景 6 消耗品种子提交失败")
		return false
	_check(_seed_only_warehouse_loot({SHIELD: 7, HAMMER: 1}), "场景 6 战利品仓库固定为 7 盾 + 1 锤（9150 g）")
	var profile_before = _entry.get_consumable_snapshot()
	_check(profile_before.total_carried_count == 8, "基地准备携带满载 8 件（未装备 5 + 槽内 3）")
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		_check(false, "场景 6 从基地入口真实出征并进入探索")
		return false
	var exp_file_before := FileAccess.get_file_as_string(_path)
	var wh_loot_before = _warehouse()

	# 携带隔离与仓库未携带物品不进入远征。
	var snap0 = _exp.get_expedition_consumable_snapshot()
	_check(
		snap0 != null and snap0.consumables != null and snap0.consumables.warehouse_items.is_empty()
		and snap0.consumables.total_carried_count == 8 and snap0.consumables.capacity == 8
		and snap0.consumables.get_backpack_unequipped_quantity(SMALL_C) == 2
		and _slots_equal(snap0.consumables.slots, slots_seed) and snap0.current_hp == 100.0 and snap0.max_hp == 100.0 and snap0.can_operate,
		"真实远征携带 8 件副本、不含仓库物品且 HP 满"
	)
	_check(snap0.consumables.get_backpack_total(SPECIAL_C) == 0 and snap0.consumables.get_backpack_total(LARGE_C) == 2, "仓库独有 SPECIAL 不入远征且 LARGE 只按未装备+槽内计")
	snap0.consumables.slots[0] = SPECIAL_C
	snap0.consumables.backpack_unequipped_items[0].quantity = 99
	snap0.consumables.slot_views[0].quantity = 42
	var snap_re = _exp.get_expedition_consumable_snapshot()
	_check(_slots_equal(snap_re.consumables.slots, slots_seed) and snap_re.consumables.get_backpack_unequipped_quantity(SMALL_C) == 2 and snap_re.consumables.get_slot_view(0).quantity == 1, "修改返回展示快照不影响远征内部模型")

	# 满血通过 Entry API 拒绝（未装备与槽内均拒绝且不扣道具）。
	var full_use_1 = _exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(SMALL_C, snap_re.consumables.revision))
	var full_use_2 = _exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_slot(0, snap_re.consumables.revision))
	_check(not full_use_1.success and not full_use_2.success and full_use_1.error.contains("满") and full_use_2.error.contains("满"), "满血时 Entry 拒绝未装备与槽内血针并给出原因")
	_check(full_use_1.snapshot.consumables.total_carried_count == 8 and full_use_1.snapshot.current_hp == 100.0 and _slots_equal(full_use_1.snapshot.consumables.slots, slots_seed), "满血拒绝后数量、槽位与 HP 不变")

	# Entry 边界拒绝非法初始化交接（独立未入树实例，不污染运行中场景）。
	_check(_test_invalid_init_requests(), "Entry 拒绝非法消耗品交接请求且不发布半初始化")

	# 拾取一件木碗验证战利品承重与消耗品携带件数互不挤占。
	_check(await _pick_loot(BOWL), "场景 6 拾取 1 件木碗 150 g")
	_check(int(_carried()["weight_grams"]) == 150 and int(_carried()["limit_grams"]) == 2000, "携带 8 件血针后随身战利品承重仍独立为 0.15 / 2 kg")

	# 第一场真实战斗：扣血 50、BATTLE 期间拒绝探索接口、胜利写回 HP 并在结算窗口拒绝。
	var room1 = _find_enemy_room([])
	_check(room1 != null, "地图存在可用于第一场真实战斗的敌人房")
	if room1 == null or not await _enter_real_battle(room1):
		return false
	_check_exp_ops_blocked("真实战斗执行 BATTLE")
	var bm = _exp_manager.battle_manager
	var pe = bm.entity_manager.player_entity
	_check(is_equal_approx(pe.attribute_set.get_value("hp"), 100.0), "首战战前 HP 为初始 100")
	pe.apply_attribute_impact(_hp_impact(-50.0))
	await process_frame
	var hp_after_hit: float = pe.attribute_set.get_value("hp")
	_check(is_equal_approx(hp_after_hit, 50.0), "真实属性冲击使战斗内玩家 HP 降至 50")
	_check_exp_ops_blocked("战斗扣血后 BATTLE")
	if not await _win_current_battle():
		return false
	_check(is_equal_approx(_exp_manager._expedition_player_data.get_current_hp(), hp_after_hit), "战斗胜利后 HP 写回远征模型")

	# Tab 背包 UI：默认战利品分类，切消耗品分类后点击使用未装备/已装备血针、溢出、连用以验证无冷却、满血拒绝。
	var menu = _exp_manager.player_menu
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	_check(_exp_manager._player_menu_open and menu.visible and menu.get_node("%LootCategoryButton").button_pressed and not menu.get_node("%ConsumableCategoryButton").button_pressed, "Tab 打开远征菜单且默认选中战利品分类")
	_check(String(menu.get_node("%Weight").text) == "0.15 / 2 kg" and menu.get_node("%LootList").get_child_count() == 1 and not menu.get_node("%QuickBarPanel").visible, "战利品分类保留原列表、重量与详情布局")

	_click_control(menu.get_node("%ConsumableCategoryButton"))
	await process_frame
	_check(menu.get_node("%ConsumableCategoryButton").button_pressed and menu.get_node("%QuickBarPanel").visible and menu.get_node("%UseConsumableButton").visible, "真实点击切换到消耗品分类并显示四槽与使用按钮")
	_check(String(menu.get_node("%Weight").text) == "8 / 8 件" and menu.get_node("%Full").visible and String(menu.get_node("%ExpeditionHpLabel").text) == "HP 50 / 100", "消耗品分类显示 8/8 件与当前 HP 50/100")

	# 切回战利品再切回消耗品：两类内容清晰区分且互不串行。
	_click_control(menu.get_node("%LootCategoryButton"))
	await process_frame
	_check(menu.get_node("%LootList").get_child_count() == 1 and String(menu.get_node("%Weight").text) == "0.15 / 2 kg" and String(menu.get_node("%ItemName").text) == "木碗", "切回战利品分类仍显示木碗与分解详情")
	_click_control(menu.get_node("%ConsumableCategoryButton"))
	await process_frame

	# 1) 使用未装备小型血针（50 -> 65），槽位完全不变。
	var row_small := _find_menu_row(menu, SMALL_C)
	_check(row_small != null, "未装备列表存在小型血针行")
	if row_small != null:
		_click_control(row_small)
		await process_frame
		_check(String(menu.get_node("%FactValues").text).contains("15 HP") and String(menu.get_node("%FactValues").text).contains("50 / 100 HP"), "选中未装备血针详情显示恢复量 15 与当前 HP")
		_click_control(menu.get_node("%UseConsumableButton"))
		# 不做帧等待立即断言：使用成功后同帧已刷新 HP、数量与槽位显示。
		_check(String(menu.get_node("%ExpeditionHpLabel").text) == "HP 65 / 100" and String(menu.get_node("%Weight").text) == "7 / 8 件", "点击使用后同帧刷新 HP 65 与携带 7/8")
		await process_frame
		var s1 = _exp.get_expedition_consumable_snapshot()
		_check(is_equal_approx(s1.current_hp, 65.0) and s1.consumables.get_backpack_unequipped_quantity(SMALL_C) == 1 and _slots_equal(s1.consumables.slots, slots_seed), "未装备用药只减未装备堆叠且四槽不变")

	# 2) 使用槽 0 已装备血针（65 -> 80）：清该槽、不往未装备池补、不自动用未装备 SMALL 补位。
	_click_control(menu.get_node("%Slot1"))
	await process_frame
	_click_control(menu.get_node("%UseConsumableButton"))
	_check(String(menu.get_node("%ExpeditionHpLabel").text) == "HP 80 / 100", "槽内用药后同帧刷新 HP 80")
	await process_frame
	var s2 = _exp.get_expedition_consumable_snapshot()
	_check(
		is_equal_approx(s2.current_hp, 80.0) and s2.consumables.slots[0] == &"" and s2.consumables.slots[1] == MEDIUM_C
		and s2.consumables.get_backpack_unequipped_quantity(SMALL_C) == 1 and s2.consumables.total_carried_count == 6,
		"已装备血针用后清空槽 0、未装备 SMALL 仍 1 且不自动补位"
	)

	# 3) 紧接再用最后一支未装备 SMALL（无战斗冷却连续治疗，80 -> 95），再验证槽 2 LARGE 溢出恢复（95 -> 100 截断）。
	_click_control(_find_menu_row(menu, SMALL_C))
	await process_frame
	_click_control(menu.get_node("%UseConsumableButton"))
	await process_frame
	_check(is_equal_approx(_exp.get_expedition_consumable_snapshot().current_hp, 95.0) and _exp.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(SMALL_C) == 0, "探索连续用药无冷却，HP 连续升至 95")
	_click_control(menu.get_node("%Slot3"))
	await process_frame
	_click_control(menu.get_node("%UseConsumableButton"))
	await process_frame
	var s_over = _exp.get_expedition_consumable_snapshot()
	_check(is_equal_approx(s_over.current_hp, 100.0) and s_over.consumables.slots[2] == &"", "溢出恢复被上限 100 截断且槽 2 清空")
	_check(String(menu.get_node("%ExpeditionHpLabel").text) == "HP 100 / 100" and String(menu.get_node("%ConsumableFeedback").text).contains("恢复 5 HP"), "溢出时 UI 显示真实恢复量 5 HP 与 HP 100/100")

	# 4) 满血通过 UI 按钮使用被拒且不扣道具、不改 revision。
	var rev_before_full: int = s_over.consumables.revision
	_click_control(_find_menu_row(menu, MEDIUM_C))
	await process_frame
	_check(not menu.get_node("%UseConsumableButton").disabled, "满血时有货状态下使用按钮仍可点击以展示原因")
	_click_control(menu.get_node("%UseConsumableButton"))
	await process_frame
	var s_full_after = _exp.get_expedition_consumable_snapshot()
	_check(String(menu.get_node("%ConsumableFeedback").text).contains("满") and s_full_after.current_hp == 100.0 and s_full_after.consumables.total_carried_count == 4 and s_full_after.consumables.revision == rev_before_full, "满血 UI 点击拒绝并保留 4 件道具与原 revision")

	# 5) 数字键 1–4 本批不开放：菜单内按下不产生用药或槽位变化。
	for k in [KEY_1, KEY_2, KEY_3, KEY_4]:
		_press_key(k)
	await process_frame
	_check(_exp.get_expedition_consumable_snapshot().consumables.total_carried_count == 4 and _exp.get_expedition_consumable_snapshot().current_hp == 100.0, "数字键 1–4 在远征背包中不使用消耗品")

	# 6) 点击与拖放调槽守恒测试。当前未装备 {MEDIUM: 2, LARGE: 1}，四槽 [空, MEDIUM, 空, 空]，总 4。
	var totals_before_adjust := _totals_map(_exp.get_expedition_consumable_snapshot().consumables)
	# 点击装备：选 LARGE 未装备行 -> 选槽 3（索引 2）-> 点装备/替换按钮。
	_click_control(_find_menu_row(menu, LARGE_C))
	await process_frame
	_click_control(menu.get_node("%Slot3"))
	await process_frame
	_click_control(menu.get_node("%EquipSlotButton"))
	await process_frame
	var s_eq = _exp.get_expedition_consumable_snapshot().consumables
	_check(s_eq.slots[2] == LARGE_C and s_eq.get_backpack_unequipped_quantity(LARGE_C) == 0 and _totals_map(s_eq) == totals_before_adjust, "点击装备 LARGE 到槽 3 且各 ID 总量守恒")

	# 点击交换选取取消再完成：槽 1（索引 1）与空槽 0（索引 0）交换。
	_click_control(menu.get_node("%Slot2"))
	await process_frame
	_click_control(menu.get_node("%SwapSlotButton"))
	_check(menu._swap_source_slot == 1, "点击交换按钮进入选取态")
	_click_control(menu.get_node("%SwapSlotButton"))
	_check(menu._swap_source_slot == -1, "再次点击取消交换")
	_click_control(menu.get_node("%SwapSlotButton"))
	_click_control(menu.get_node("%Slot1"))
	await process_frame
	var s_sw = _exp.get_expedition_consumable_snapshot().consumables
	_check(s_sw.slots[0] == MEDIUM_C and s_sw.slots[1] == &"" and _totals_map(s_sw) == totals_before_adjust, "点击完成槽 1 与空槽 0 交换且总量守恒")

	# 拖放替换：未装备 MEDIUM 拖到占用槽 2（当前槽 2 是 LARGE，交换后槽 2 仍是 LARGE，因交换的是 1 和 0）。
	var bag_drop: Dictionary = menu._make_unequipped_payload(MEDIUM_C)
	_check(menu._can_slot_drop(Vector2.ZERO, bag_drop, 2), "拖放校验允许未装备 MEDIUM 拖到占用槽 2")
	menu._receive_slot_drop(Vector2.ZERO, bag_drop, 2)
	await process_frame
	var s_drop = _exp.get_expedition_consumable_snapshot().consumables
	_check(s_drop.slots[2] == MEDIUM_C and _totals_map(s_drop) == totals_before_adjust, "未装备 MEDIUM 拖入占用槽执行原子替换且原槽物品退回未装备池")

	# 拖回未装备区卸下 + 过期/伪造载荷拒绝。
	var slot2_payload: Dictionary = menu._make_slot_payload(2)
	_check(menu._can_backpack_drop(Vector2.ZERO, slot2_payload), "拖放校验允许槽 2 拖回背包区卸下")
	menu._receive_backpack_drop(Vector2.ZERO, slot2_payload)
	await process_frame
	_check(_exp.get_expedition_consumable_snapshot().consumables.slots[2] == &"" and _totals_map(_exp.get_expedition_consumable_snapshot().consumables) == totals_before_adjust, "槽 2 拖回未装备区卸下且总量守恒")
	var forged: Dictionary = menu._make_slot_payload(0)
	forged["session"] = int(forged["session"]) + 99
	_check(not menu._can_slot_drop(Vector2.ZERO, forged, 3) and not menu._can_backpack_drop(Vector2.ZERO, forged), "旧 session 槽位载荷被拒绝")
	var stale_rev: int = _exp.get_expedition_consumable_snapshot().consumables.revision
	_check(_exp.swap_exploration_consumables(ConsumableContracts.ConsumableSwapRequest.new(0, 3, stale_rev)).success, "执行一次合法交换推进 revision")
	var stale_res = _exp.unequip_exploration_consumable(ConsumableContracts.ConsumableUnequipRequest.new(0, stale_rev))
	_check(not stale_res.success and stale_res.error.contains("请求过期") and stale_res.snapshot.consumables.revision == stale_rev + 1, "过期 revision 卸下请求被拒绝并回传最新 revision")
	_check(_exp.get_expedition_consumable_snapshot().consumables.get_backpack_total(MEDIUM_C) == 3 and _exp.get_expedition_consumable_snapshot().consumables.get_backpack_total(LARGE_C) == 1, "全部调槽后 MEDIUM 总 3 / LARGE 总 1 与消耗后守恒")

	# 7) 确认途中所有使用/调槽零写盘且未改长期档。
	_check(FileAccess.get_file_as_string(_path) == exp_file_before and _entry.get_consumable_snapshot().total_carried_count == 8 and _entry.get_consumable_snapshot().slots == [SMALL_C, MEDIUM_C, LARGE_C, &""], "探索全程使用与调槽不写盘、不改长期 PlayerProfile 携带库存")

	# 8) 关闭菜单 -> 第二场战斗验证继承当前 HP（60） -> 战后探索治疗到 90 -> 第三场战斗验证非满 HP 继承（90）。
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	_check(not _exp_manager._player_menu_open and _exp_manager.world_manager.player_visual.current_mode == "explore", "Tab 关闭菜单恢复探索控制")

	var room2 = _find_enemy_room([room1.room_position])
	_check(room2 != null and await _enter_real_battle(room2), "第二场真实战斗进入 BATTLE")
	_check(is_equal_approx(bm.entity_manager.player_entity.attribute_set.get_value("hp"), 100.0), "第二场战斗继承第一次战后 HP 100")
	bm.entity_manager.player_entity.apply_attribute_impact(_hp_impact(-40.0))
	await process_frame
	if not await _win_current_battle():
		return false
	_check(is_equal_approx(_exp.get_expedition_consumable_snapshot().current_hp, 60.0), "第二场胜利后 HP 60 写回远征")

	# 在探索中（直接经 Entry 验证非模态探索也可用药，以及 Tab 打开时也可用药）用未装备 MEDIUM 恢复 +30 到 90。
	var heal_to_90 = _exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(MEDIUM_C, _exp.get_expedition_consumable_snapshot().consumables.revision))
	_check(heal_to_90.success and is_equal_approx(heal_to_90.healed_amount, 30.0) and is_equal_approx(heal_to_90.snapshot.current_hp, 90.0), "探索 API 使用未装备中型血针恢复到非满 HP 90")
	var room3 = _find_enemy_room([room1.room_position, room2.room_position])
	_check(room3 != null and await _enter_real_battle(room3), "第三场真实战斗进入 BATTLE")
	_check(is_equal_approx(bm.entity_manager.player_entity.attribute_set.get_value("hp"), 90.0), "第三场战斗真实实体继承探索治疗后的非满 HP 90")

	# 第三场胜利后，把随身木碗转入箱内并验证消耗品与战利品互不干扰。
	if not await _win_current_battle():
		return false
	await _reset_player_to_initial_room()
	var panel = await _open_storage_panel()
	if panel == null:
		return false
	panel.get_node("%DepositAll").pressed.emit()
	await process_frame
	_check(int(_storage_box()["weight_grams"]) == 150 and int(_carried()["weight_grams"]) == 0, "场景 6 箱内转入木碗 150 g 且随身战利品清空")
	_check(_exp.get_expedition_consumable_snapshot().current_hp == _exp_manager._expedition_player_data.get_current_hp(), "转存战利品不改变消耗品与 HP 状态")
	await _close_storage_panel(panel)
	var before_box_consumables = _exp.get_expedition_consumable_snapshot()
	var final_bag: Dictionary = _uneq_dict(before_box_consumables.consumables)
	var final_slots: Array = before_box_consumables.consumables.slots.duplicate()
	var final_total: int = before_box_consumables.consumables.total_carried_count
	_check(final_total == 3 and _uneq_dict(before_box_consumables.consumables) == {MEDIUM_C: 1, LARGE_C: 1} and _slots_equal(final_slots, [&"", &"", &"", MEDIUM_C]), "场景 6 撤离前运行时剩余为 3 件（未装备 MEDIUM/LARGE 各 1 + 槽 3 MEDIUM）")

	# 真实 F 撤离：原子写回剩余携带消耗品与最终四槽、保留仓库消耗品、只入库箱内战利品。
	await _reset_player_to_initial_room()
	await _move_to_extraction()
	var world = _exp_manager.world_manager
	_check(world.get_active_interaction_target() == world.get_current_extraction_facility(), "撤离前真实 F 目标为初始房撤离设施")
	_press_key(KEY_F)
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "场景 6 真实 F 成功撤离切回 Base")
	if not reached_base:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	_check(not _entry.was_expedition_active() and _entry.get_consumable_snapshot() != null, "撤离后活动标记已清除")
	var cs_after = _entry.get_consumable_snapshot()
	_check(_uneq_dict(cs_after) == final_bag and _slots_equal(cs_after.slots, final_slots) and cs_after.total_carried_count == final_total, "撤离后长期携带消耗品与四槽精确等于远征最终剩余值")
	_check(
		cs_after.get_warehouse_quantity(SMALL_C) == int(wh_seed[SMALL_C]) and cs_after.get_warehouse_quantity(MEDIUM_C) == int(wh_seed[MEDIUM_C])
		and cs_after.get_warehouse_quantity(LARGE_C) == int(wh_seed[LARGE_C]) and cs_after.get_warehouse_quantity(SPECIAL_C) == int(wh_seed[SPECIAL_C]),
		"成功撤离不影响基地仓库中的消耗品"
	)
	var ws_after = _warehouse()
	_check(_item_count(ws_after, SHIELD) == 7 and _item_count(ws_after, HAMMER) == 1 and _item_count(ws_after, BOWL) == _item_count(wh_loot_before, BOWL) + 1 and ws_after.total_weight_grams == wh_loot_before.total_weight_grams + 150, "撤离只额外入库箱内 1 件木碗且战利品克重不含消耗品")
	var saved_mod := _saved_module()
	_check(saved_mod.get("quick_slots") == _string_slot_array(final_slots) and saved_mod.get("expedition_was_active") == false, "撤离最终槽位与 active=false 已写入 v3 存档")
	_check(_reload() and _uneq_dict(_entry.get_consumable_snapshot()) == final_bag and _slots_equal(_entry.get_consumable_snapshot().slots, final_slots), "撤离后重载保留剩余消耗品与槽位")

	# 基地 Tab 仍不能直接使用血针：无使用按钮、无分类切换条、数字键无效。
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	var base_ui: CanvasLayer = _base.get("base_ui")
	var base_menu: Control = base_ui.get_node("%PlayerMenu")
	_check(_base.get("_modal") == _base_script.Modal.PLAYER_MENU and base_menu.visible and not base_menu.get_node("%UseConsumableButton").visible and not base_menu.get_node("%CategoryBar").visible and base_menu.get_node("%QuickBarPanel").visible, "基地 Tab 菜单保持 05A-3 视图且不显示使用按钮")
	var base_total_before: int = _entry.get_consumable_snapshot().total_carried_count
	for k in [KEY_1, KEY_2, KEY_3, KEY_4]:
		_press_key(k)
	await process_frame
	_check(_entry.get_consumable_snapshot().total_carried_count == base_total_before and _entry.get_consumable_snapshot().slots == cs_after.slots, "基地 Tab 中数字键 1–4 不使用也不改消耗品")
	_base_press("ui_cancel")
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _base_controls_restored(), "基地菜单 Esc 关闭恢复控制")
	return true


# ---------------------------------------------------------------------------
# 05B-1 场景 7：调试 L 独立语义、真实战斗败北保存失败重试、提交后切场失败只重试返回、
# 撤离携带消耗品写盘失败重试与过期事件拒绝。
# ---------------------------------------------------------------------------
func _scenario_consumable_death_and_debug_paths() -> bool:
	_note("场景 7A：调试 L 返回不清除也不套用局内消耗品变更")
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "场景 7A 从 Base 开始")
		return false
	var wh_a := {SMALL_C: 4, MEDIUM_C: 2}
	var bag_a := {SMALL_C: 2, MEDIUM_C: 1}
	var slots_a: Array = [SMALL_C, MEDIUM_C, &"", &""]
	_check(_seed_exp_consumables(wh_a, bag_a, slots_a), "7A 预置消耗品")
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	_exp_manager._expedition_player_data.commit_battle_health(40.0)
	var use_a = _exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(SMALL_C, _exp.get_expedition_consumable_snapshot().consumables.revision))
	_check(use_a.success and is_equal_approx(use_a.snapshot.current_hp, 55.0), "7A 局内先用 1 支未装备血针使运行时区别于出征快照")
	var sw_a = _exp.swap_exploration_consumables(ConsumableContracts.ConsumableSwapRequest.new(0, 2, _exp.get_expedition_consumable_snapshot().consumables.revision))
	_check(sw_a.success and _exp.get_expedition_consumable_snapshot().consumables.slots[2] == SMALL_C, "7A 局内调槽使运行时槽位区别于出征配置")
	_check(_exp.get_expedition_consumable_snapshot().consumables.total_carried_count == 4 and _entry.get_consumable_snapshot().total_carried_count == 5, "7A 局内消耗只改运行时，长期档仍保留出征 5 件")
	_press_key(KEY_L)
	var reached_base_a: bool = await _wait_scene(BASE_PATH)
	_check(reached_base_a, "7A 真实按 L 键调试返回 Base")
	if not reached_base_a:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var cs_a = _entry.get_consumable_snapshot()
	_check(_uneq_dict(cs_a) == bag_a and _slots_equal(cs_a.slots, slots_a) and not _entry.was_expedition_active(), "L 调试返回保留出征背包与四槽且清空 active（不按死亡清空、不结算局内消耗）")
	_check(cs_a.get_warehouse_quantity(SMALL_C) == 4 and cs_a.get_warehouse_quantity(MEDIUM_C) == 2 and _reload(), "L 调试返回仓库消耗品不变且重载一致")

	_note("场景 7B：真实战斗败北 + 写盘失败保留 GameOverPanel 原地重试")
	_check(_seed_exp_consumables({SMALL_C: 4, MEDIUM_C: 2, LARGE_C: 1}, {SMALL_C: 2}, [SMALL_C, MEDIUM_C, &"", &""]), "7B 预置消耗品")
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	_exp_manager._expedition_player_data.commit_battle_health(50.0)
	_exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(SMALL_C, _exp.get_expedition_consumable_snapshot().consumables.revision))
	_check(_exp.get_expedition_consumable_snapshot().consumables.total_carried_count == 3, "7B 局内用掉 1 支后运行时剩 3 件（长期档仍 4 件）")
	var room_b = _find_enemy_room([])
	_check(room_b != null and await _enter_real_battle(room_b), "7B 真实进入战斗")
	_press_key(KEY_L)
	for i in 3:
		await process_frame
	_check(current_scene == _exp and not _gm.get("_transition_in_progress") and _entry.was_expedition_active(), "BATTLE 中按 L 调试返回被拒绝")
	if not _lose_current_battle():
		return false
	var before_loss_file := FileAccess.get_file_as_string(_path)
	var before_loss_ws = _warehouse()
	_check(DirAccess.make_dir_absolute(_path + ".tmp") == OK, "7B 创建 .tmp 目录模拟死亡写盘失败")
	var restart_b: Button = _exp_manager.result_ui.get("restart_button")
	_click_control(restart_b)
	for i in 4:
		await process_frame
	_check(current_scene == _exp and _gm.get("_transition_in_progress") == false, "写盘失败后点击返回按钮仍停留远征且切场锁释放")
	var status_label: Label = _exp_manager.result_ui.get("game_over_panel").get_node_or_null("CenterContainer/PanelContainer/VBoxContainer/StatusLabel")
	_check(
		_entry.was_expedition_active() and _saved_module().get("expedition_was_active") == true
		and FileAccess.get_file_as_string(_path) == before_loss_file
		and _exp_manager.result_ui.get("game_over_panel").visible and status_label != null and status_label.visible and String(status_label.text).contains("保存失败")
		and not restart_b.disabled and not _exp_manager._death_return_committed and _exp.can_commit_death_return(),
		"死亡保存失败保留 active=true、原文件字节、GameOverPanel 与明确失败原因及重试按钮"
	)
	_check(
		_uneq_dict(_entry.get_consumable_snapshot()) == {SMALL_C: 2}
		and _slots_equal(_entry.get_consumable_snapshot().slots, [SMALL_C, MEDIUM_C, &"", &""])
		and _exp.get_expedition_consumable_snapshot().consumables.total_carried_count == 3,
		"死亡保存失败长期背包/槽与运行时库存均无部分扣除"
	)
	_check_exp_ops_blocked("死亡保存失败仍处 DEAD 终局")
	_check(DirAccess.remove_absolute(_path + ".tmp") == OK, "7B 移除 .tmp 故障目录")
	_click_control(restart_b)
	var reached_base_b: bool = await _wait_scene(BASE_PATH)
	_check(reached_base_b, "解除故障后原地点击返回基地重试成功")
	if not reached_base_b:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var cs_b = _entry.get_consumable_snapshot()
	_check(cs_b.total_carried_count == 0 and cs_b.backpack_unequipped_items.is_empty() and _slots_equal(cs_b.slots, [&"", &"", &"", &""]) and not _entry.was_expedition_active(), "死亡重试成功后清空全部随身消耗品并落盘")
	_check(cs_b.get_warehouse_quantity(SMALL_C) == 4 and cs_b.get_warehouse_quantity(MEDIUM_C) == 2 and cs_b.get_warehouse_quantity(LARGE_C) == 1 and _same_warehouse(_warehouse(), before_loss_ws), "死亡后仓库消耗品与仓库战利品均不变")
	_check(_reload() and _entry.get_consumable_snapshot().total_carried_count == 0, "7B 死亡损失重载确认")

	_note("场景 7C-1：死亡保存成功后切场失败只重试返回且不重复结算")
	_check(_seed_exp_consumables({SMALL_C: 3, LARGE_C: 2}, {MEDIUM_C: 2}, [SMALL_C, &"", &"", &""]), "7C-1 预置消耗品")
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	var room_c = _find_enemy_room([])
	_check(room_c != null and await _enter_real_battle(room_c) and _lose_current_battle(), "7C-1 进入真实战斗并败北")
	var op_death: int = _exp.get_death_return_operation_id()
	_check(op_death > 0 and _exp.can_commit_death_return(), "7C-1 获取有效死亡操作号")
	# 沿用场景 3 手工提交链方式，在保存成功后注入切场失败（base=null）。
	_check(_entry.commit_expedition_loss(), "7C-1 死亡损失提交成功")
	var after_death_commit_text := FileAccess.get_file_as_string(_path)
	_check(_exp.confirm_death_return_committed(op_death), "7C-1 远征确认死亡已提交进入待返回终局")
	_gm._return_after_death(_exp, op_death, null)
	await process_frame
	await process_frame
	var result_ui = _exp_manager.result_ui
	var retry_panel: Control = result_ui.get("extraction_retry_panel")
	_check(
		retry_panel != null and retry_panel.visible and not result_ui.get("game_over_panel").visible
		and String(retry_panel.get_node("Center/Panel/Content/Title").text).contains("死亡")
		and _gm.get("_transition_in_progress") == false and current_scene == _exp and _exp.is_death_return_pending(op_death)
		and not _exp.can_commit_death_return(),
		"死亡保存后切场失败展示死亡专属返回重试面板且锁定终局"
	)
	_check(not _entry.commit_expedition_loss() and _exp.death_return_retry_requested != null, "7C-1 已提交后重复死亡提交被拒")
	_exp.death_confirmed.emit()
	_exp.death_return_retry_requested.emit(op_death + 99)
	await process_frame
	await process_frame
	_check(current_scene == _exp and retry_panel.visible and FileAccess.get_file_as_string(_path) == after_death_commit_text, "重放死亡信号与错误操作号重试均不写盘、不切场")
	var retry_btn: Button = result_ui.get("extraction_retry_button")
	_check(retry_btn.visible, "返回重试按钮可见")
	retry_btn.pressed.emit()
	var reached_base_c1: bool = await _wait_scene(BASE_PATH)
	_check(reached_base_c1 and FileAccess.get_file_as_string(_path) == after_death_commit_text, "死亡重试按钮切回 Base 且未发生第二次写盘")
	if not reached_base_c1:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	_check(_entry.get_consumable_snapshot().total_carried_count == 0 and _entry.get_consumable_snapshot().get_warehouse_quantity(SMALL_C) == 3 and not _entry.was_expedition_active(), "死亡重试返回后结果仍为单次提交值")

	_note("场景 7C-2：撤离携带消耗品写盘失败退回 ACTIVE 并可 F 重试；旧撤离事件被拒")
	_check(_seed_exp_consumables({SMALL_C: 5}, {SMALL_C: 2, MEDIUM_C: 1}, [SMALL_C, &"", &"", &""]), "7C-2 预置消耗品")
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	_exp_manager._expedition_player_data.commit_battle_health(40.0)
	_exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(SMALL_C, _exp.get_expedition_consumable_snapshot().consumables.revision))
	_check(_exp.get_expedition_consumable_snapshot().consumables.total_carried_count == 3 and is_equal_approx(_exp.get_expedition_consumable_snapshot().current_hp, 55.0), "7C-2 局内使用 1 支后剩余 3 件 HP 55")
	await _reset_player_to_initial_room()
	await _move_to_extraction()
	_check(DirAccess.make_dir_absolute(_path + ".tmp") == OK, "7C-2 创建 .tmp 模拟撤离写盘失败")
	var fail_file_before := FileAccess.get_file_as_string(_path)
	_press_key(KEY_F)
	for i in 4:
		await process_frame
	var failed_op: int = int(_exp_manager._extraction_operation_id)
	_check(
		current_scene == _exp and _exp_manager._terminal_state == _terminal_active and not _exp.is_extraction_pending(failed_op)
		and _entry.was_expedition_active() and FileAccess.get_file_as_string(_path) == fail_file_before
		and _exp.get_expedition_consumable_snapshot().consumables.total_carried_count == 3
		and _entry.get_consumable_snapshot().get_backpack_unequipped_quantity(SMALL_C) == 2,
		"撤离含消耗品写盘失败退回 ACTIVE、运行时与长期档均未变"
	)
	_exp.extraction_requested.emit(ExtractionEvent.new(failed_op))
	await process_frame
	await process_frame
	_check(current_scene == _exp and _exp_manager._terminal_state == _terminal_active and FileAccess.get_file_as_string(_path) == fail_file_before, "被拒绝后的旧 operation 撤离事件重放被忽略")
	_check(DirAccess.remove_absolute(_path + ".tmp") == OK, "7C-2 移除 .tmp 故障目录")
	var facility = _exp_manager.world_manager.get_current_extraction_facility()
	var ready_again: bool = await _wait_until(func() -> bool:
		return is_instance_valid(facility) and _exp_manager.world_manager.get_active_interaction_target() == facility
	, 90)
	_check(ready_again, "解除故障后撤离设施重新成为 F 目标")
	var expect_extraction_c = _exp.get_expedition_consumable_snapshot().consumables
	var expect_bag_c := _uneq_dict(expect_extraction_c)
	var expect_slots_c: Array = expect_extraction_c.slots.duplicate()
	_press_key(KEY_F)
	var reached_base_c2: bool = await _wait_scene(BASE_PATH)
	_check(reached_base_c2, "解除写盘故障后真实 F 重试撤离成功")
	if not reached_base_c2:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	_check(_uneq_dict(_entry.get_consumable_snapshot()) == expect_bag_c and _slots_equal(_entry.get_consumable_snapshot().slots, expect_slots_c) and _entry.get_consumable_snapshot().get_warehouse_quantity(SMALL_C) == 5 and not _entry.was_expedition_active(), "重试撤离写回最终剩余 2 件血针且仓库消耗品 5 支不变")
	return true


# ---------------------------------------------------------------------------
# 05B-1 场景 8：空库存、四槽全满边界、非法/过期请求、特殊状态门闩、最小中断恢复边界。
# ---------------------------------------------------------------------------
func _scenario_consumable_edge_and_recovery() -> bool:
	_note("场景 8A：空消耗品库存与空四槽探索表现")
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "场景 8A 从 Base 开始")
		return false
	_check(_seed_exp_consumables({SMALL_C: 3}, {}, []), "8A 预置空携带、仓库 3 支")
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	var empty_snap = _exp.get_expedition_consumable_snapshot().consumables
	_check(empty_snap.total_carried_count == 0 and empty_snap.backpack_unequipped_items.is_empty() and empty_snap.capacity == 8 and _slots_equal(empty_snap.slots, [&"", &"", &"", &""]), "空携带快照计数 0/8、四槽全空")
	var menu = _exp_manager.player_menu
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	_click_control(menu.get_node("%ConsumableCategoryButton"))
	await process_frame
	_check(menu.get_node("%ConsumableEmptyHint").visible and menu.get_node("%UseConsumableButton").disabled and menu.get_node("%EquipSlotButton").disabled and String(menu.get_node("%Slot1").get_node("%SlotNameLabel").text) == "空槽" and empty_snap.get_slot_view(0) == null, "空携带 UI 显示空提示、空槽与禁用操作按钮")
	var empty_use = _exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(SMALL_C, 0))
	var empty_use_slot = _exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_slot(0, 0))
	_check(not empty_use.success and not empty_use_slot.success and _exp.get_expedition_consumable_snapshot().consumables.total_carried_count == 0, "空库存使用请求安全拒绝且不产生物品")
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	_check(_gm.return_to_base(), "8A 调试返回调用成功")
	_check(await _wait_scene(BASE_PATH), "8A 返回 Base")
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D

	_note("场景 8B：8/8 四槽全满、非法参数与过期请求全拒、INIT/切场/地图门闩")
	_check(_seed_exp_consumables({SMALL_C: 6}, {SMALL_C: 4}, [SMALL_C, MEDIUM_C, LARGE_C, MEDIUM_C]), "8B 预置 4 未装备 + 4 槽满 = 8/8")
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	var s8 = _exp.get_expedition_consumable_snapshot()
	_check(s8.consumables.total_carried_count == 8 and s8.consumables.get_slot_view(0) != null and s8.consumables.get_slot_view(3) != null and s8.can_operate, "8/8 且四槽全装备快照就绪")
	var base_slots: Array = s8.consumables.slots.duplicate()
	var rev: int = s8.consumables.revision
	var invalid_results: Array = []
	invalid_results.append(_exp.use_exploration_consumable(null))
	invalid_results.append(_exp.equip_exploration_consumable(null))
	invalid_results.append(_exp.unequip_exploration_consumable(null))
	invalid_results.append(_exp.swap_exploration_consumables(null))
	for bad_slot in [-1, 4, 1.5, "0", true, null]:
		invalid_results.append(_exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_slot(bad_slot, rev)))
		invalid_results.append(_exp.equip_exploration_consumable(ConsumableContracts.ConsumableEquipRequest.new(SMALL_C, bad_slot, rev)))
		invalid_results.append(_exp.unequip_exploration_consumable(ConsumableContracts.ConsumableUnequipRequest.new(bad_slot, rev)))
		invalid_results.append(_exp.swap_exploration_consumables(ConsumableContracts.ConsumableSwapRequest.new(0, bad_slot, rev)))
	for bad_id in [&"core:consumable/nope", SHIELD, &"core:material/iron", 123, "", null]:
		invalid_results.append(_exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(bad_id, rev)))
		invalid_results.append(_exp.equip_exploration_consumable(ConsumableContracts.ConsumableEquipRequest.new(bad_id, 0, rev)))
	invalid_results.append(_exp.swap_exploration_consumables(ConsumableContracts.ConsumableSwapRequest.new(2, 2, rev)))
	for stale in [rev - 1, rev + 1]:
		invalid_results.append(_exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_slot(0, stale)))
		invalid_results.append(_exp.equip_exploration_consumable(ConsumableContracts.ConsumableEquipRequest.new(SMALL_C, 0, stale)))
		invalid_results.append(_exp.unequip_exploration_consumable(ConsumableContracts.ConsumableUnequipRequest.new(0, stale)))
		invalid_results.append(_exp.swap_exploration_consumables(ConsumableContracts.ConsumableSwapRequest.new(0, 1, stale)))
	var all_rejected := true
	for r in invalid_results:
		if r == null or r.success or r.error.is_empty():
			all_rejected = false
	_check(all_rejected, "全部 %d 个非法/空/过期请求均被明确拒绝" % invalid_results.size())
	var after_invalid = _exp.get_expedition_consumable_snapshot()
	_check(after_invalid.consumables.total_carried_count == 8 and _slots_equal(after_invalid.consumables.slots, base_slots) and after_invalid.consumables.revision == rev and is_equal_approx(after_invalid.current_hp, 100.0), "所有被拒绝请求均未改动数量、槽位、revision 或 HP")

	var first_swap = _exp.swap_exploration_consumables(ConsumableContracts.ConsumableSwapRequest.new(0, 1, rev))
	var dup_swap = _exp.swap_exploration_consumables(ConsumableContracts.ConsumableSwapRequest.new(0, 1, rev))
	_check(first_swap.success and not dup_swap.success and dup_swap.error.contains("请求过期") and dup_swap.snapshot.consumables.revision == rev + 1, "成功变更推进 revision 后同一请求立即重放被拒绝")

	# 应用切场门闩。
	_gm.set("_transition_in_progress", true)
	_check(not _exp.get_expedition_consumable_snapshot().can_operate, "应用切场 pending 时快照 can_operate=false")
	_check_exp_ops_blocked("应用切场 pending")
	_gm.set("_transition_in_progress", false)
	_check(_exp.get_expedition_consumable_snapshot().can_operate, "解除切场门闩后恢复探索操作资格")

	# INIT 世界状态门闩。
	var world = _exp_manager.world_manager
	var saved_world_state: int = world.current_state
	world.current_state = 0 # WorldManager.WorldState.INIT
	_check(not _exp.get_expedition_consumable_snapshot().can_operate, "INIT 状态 can_operate=false")
	_check_exp_ops_blocked("INIT 非探索阶段")
	world.current_state = saved_world_state

	# 地图模态（非 Tab 背包）下 API 也拒绝。
	_exp_manager._open_expedition_map()
	_check(_exp_manager._map_open and not _exp.get_expedition_consumable_snapshot().can_operate, "地图模态打开时 can_operate=false")
	_check_exp_ops_blocked("地图模态期间")
	_exp_manager._close_expedition_map(true)
	await process_frame
	_check(_exp.get_expedition_consumable_snapshot().can_operate, "关闭地图后恢复探索操作资格")

	_check(_gm.return_to_base() and await _wait_scene(BASE_PATH), "8B 完成后调试返回 Base")
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D

	_note("场景 8C：四槽全满未装备空 + 最小活动标记中断恢复精确边界")
	# 在仓库放 SPECIAL（不进槽），四槽装满 SMALL/MEDIUM，未装备池为空。
	_check(_seed_exp_consumables({SMALL_C: 5, SPECIAL_C: 3}, {}, [SMALL_C, MEDIUM_C, SMALL_C, MEDIUM_C]), "8C 预置四槽全满且未装备池为空")
	var slots_dep: Array = [SMALL_C, MEDIUM_C, SMALL_C, MEDIUM_C]
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	var rec0 = _exp.get_expedition_consumable_snapshot()
	_check(rec0.consumables.backpack_unequipped_items.is_empty() and _slots_equal(rec0.consumables.slots, slots_dep) and rec0.consumables.total_carried_count == 4 and rec0.consumables.get_backpack_total(SPECIAL_C) == 0, "四槽全满未装备空进入远征且不含仓库 SPECIAL")

	# 局内消耗槽 0 并交换槽 1/3、HP 降至 75（均不写盘）。
	_exp_manager._expedition_player_data.commit_battle_health(60.0)
	var rec_use = _exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_slot(0, rec0.consumables.revision))
	_check(rec_use.success and is_equal_approx(rec_use.snapshot.current_hp, 75.0) and rec_use.snapshot.consumables.slots[0] == &"", "局内使用槽 0 后 HP 75 且槽 0 清空")
	var rec_sw = _exp.swap_exploration_consumables(ConsumableContracts.ConsumableSwapRequest.new(1, 3, _exp.get_expedition_consumable_snapshot().consumables.revision))
	_check(rec_sw.success, "局内交换槽 1 与槽 3 成功")
	_check(_entry.get_consumable_snapshot().total_carried_count == 4 and _slots_equal(_entry.get_consumable_snapshot().slots, slots_dep), "局内消耗/调槽后长期档仍保留出征快照")

	# 模拟进程关闭后重新打开档案：active=true 从磁盘恢复，背包/槽为出征值而非崩溃前内存值。
	_check(_reload(), "模拟中断后 unload 并重新从磁盘 open_profile")
	_check(
		_entry.was_expedition_active() and _slots_equal(_entry.get_consumable_snapshot().slots, slots_dep)
		and _entry.get_consumable_snapshot().backpack_unequipped_items.is_empty()
		and _entry.get_consumable_snapshot().get_warehouse_quantity(SMALL_C) == 5 and _entry.get_consumable_snapshot().get_warehouse_quantity(SPECIAL_C) == 3,
		"中断重载后 active=true 且长期消耗品为出征快照、无赠品重发、不按死亡清空"
	)

	# 主菜单开始游戏走真实恢复路径：直接进入全新远征（不经 Base），恢复出征快照与初始 HP 100。
	_check(_gm.start_game(), "有 active 标记时 start_game 接受恢复出征")
	_check(await _wait_scene(EXPEDITION_PATH), "中断恢复直接切入新 ExpeditionSystem（不经 Base）")
	_exp = current_scene
	_exp_manager = _exp._expedition_manager if _exp != null else null
	if _exp == null or _exp_manager == null or not await _wait_expedition_ready(_exp):
		_check(false, "中断恢复的新远征就绪")
		return false
	var rec_new = _exp.get_expedition_consumable_snapshot()
	_check(
		_slots_equal(rec_new.consumables.slots, slots_dep) and rec_new.consumables.backpack_unequipped_items.is_empty()
		and rec_new.consumables.total_carried_count == 4 and is_equal_approx(rec_new.current_hp, 100.0),
		"最小中断恢复生成全新远征：消耗品回退出征配置、HP 回初始 100（回滚未落盘的局内用药/调槽）"
	)
	_check(_entry.get_consumable_snapshot().get_warehouse_quantity(SMALL_C) == 5 and _entry.get_consumable_snapshot().get_warehouse_quantity(SPECIAL_C) == 3 and _entry.was_expedition_active(), "恢复后仓库消耗品仍不变且 active 保持 true")

	_check(_gm.return_to_base() and await _wait_scene(BASE_PATH), "恢复远征后调试返回 Base 清理现场")
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	_check(not _entry.was_expedition_active() and _slots_equal(_entry.get_consumable_snapshot().slots, slots_dep), "恢复后再调试返回只清 active 且保留四槽配置")
	return true


# ---------------------------------------------------------------------------
# 05B-1 辅助函数：隔离种子、快照比较、真实鼠标点击、真实遭遇/胜负与门闩断言。
# ---------------------------------------------------------------------------
func _seed_only_warehouse_loot(loot_map: Dictionary) -> bool:
	var candidate: Profile = _player._module.current.clone()
	if candidate == null:
		return false
	candidate.warehouse_loot.clear()
	for key in loot_map:
		candidate.warehouse_loot[StringName(key)] = int(loot_map[key])
	candidate.expedition_was_active = false
	return _player._commit(candidate)


func _seed_exp_consumables(wh_map: Dictionary, bag_map: Dictionary, slots_arr: Array) -> bool:
	var candidate: Profile = _player._module.current.clone()
	if candidate == null:
		return false
	candidate.warehouse_consumables.clear()
	for key in wh_map:
		candidate.warehouse_consumables[StringName(key)] = int(wh_map[key])
	candidate.backpack_consumables.clear()
	for key in bag_map:
		candidate.backpack_consumables[StringName(key)] = int(bag_map[key])
	candidate.quick_slots = [&"", &"", &"", &""]
	for i in mini(slots_arr.size(), 4):
		candidate.quick_slots[i] = StringName(slots_arr[i])
	candidate.expedition_was_active = false
	return _player._commit(candidate)


func _uneq_dict(snap) -> Dictionary:
	var out := {}
	if snap == null:
		return out
	for item in snap.backpack_unequipped_items:
		out[item.content_id] = item.quantity
	return out


func _totals_map(snap) -> Dictionary:
	var out := {}
	if snap == null:
		return out
	for id in [SMALL_C, MEDIUM_C, LARGE_C, SPECIAL_C]:
		out[id] = snap.get_backpack_total(id)
	return out


func _slots_equal(actual: Array, expected: Array) -> bool:
	if actual.size() != expected.size():
		return false
	for i in actual.size():
		if StringName(actual[i]) != StringName(expected[i]):
			return false
	return true


func _string_slot_array(slots_arr: Array) -> Array:
	var out: Array = []
	for s in slots_arr:
		out.append(String(s))
	return out


# 通过 Viewport 投递真实左键按下/松开，走 GUI 命中与按钮 pressed 分发。
func _click_control(control: Control) -> void:
	if control == null:
		return
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = control.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)


func _find_menu_row(menu, id: StringName) -> Button:
	if menu == null:
		return null
	var list: Node = menu.get_node_or_null("%LootList")
	if list == null:
		return null
	for child in list.get_children():
		if child is Button and child.has_meta("consumable_id") and child.get_meta("consumable_id") == id:
			return child
	return null


func _hp_impact(value: float):
	var combat_script: GDScript = load("res://ExpeditionSystem/Scripts/CombatAction.gd")
	return combat_script.AttributeImpact.new("hp", value)


# 在独立未入树实例上验证 Entry 初始化边界拒绝与深拷贝隔离。
func _test_invalid_init_requests() -> bool:
	var packed := load(EXPEDITION_PATH) as PackedScene
	if packed == null:
		_check(false, "加载 ExpeditionSystem PackedScene 用于边界测试")
		return false
	var weapon: WeaponInstance = _entry.get_weapon_snapshot()
	var bad_requests: Array = [
		ExpeditionInitializationRequest.new(weapon, 2000, 5000, {SMALL_C: 8}, [SMALL_C, &"", &"", &""]),
		ExpeditionInitializationRequest.new(weapon, 2000, 5000, {&"core:consumable/nope": 1}, [&"", &"", &"", &""]),
		ExpeditionInitializationRequest.new(weapon, 2000, 5000, {SMALL_C: 1.5}, [&"", &"", &"", &""]),
		ExpeditionInitializationRequest.new(weapon, 2000, 5000, {SMALL_C: 1}, [&"", &""]),
		ExpeditionInitializationRequest.new(weapon, 2000, 5000, {SHIELD: 1}, [&"", &"", &"", &""]),
	]
	var all_ok := true
	for req in bad_requests:
		var inst: Node = packed.instantiate()
		var res = inst.initialize_player_data(req)
		if res.succeeded or inst.get_expedition_consumable_snapshot().consumables != null:
			all_ok = false
		inst.free()
	var ok_inst: Node = packed.instantiate()
	var good_req := ExpeditionInitializationRequest.new(weapon, 2000, 5000, {SMALL_C: 1}, [SMALL_C, &"", &"", &""])
	var good_res = ok_inst.initialize_player_data(good_req)
	good_req.backpack_consumables[SMALL_C] = 99
	good_req.quick_slots[0] = &""
	var ok_copy: bool = (
		good_res.succeeded and ok_inst.get_expedition_consumable_snapshot().consumables != null
		and ok_inst.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(SMALL_C) == 1
		and ok_inst.get_expedition_consumable_snapshot().consumables.slots[0] == SMALL_C
	)
	ok_inst.free()
	_check(all_ok, "Entry 在独立实例上拒绝超 8/未知 ID/浮点件数/非四槽/战利品 ID 交接请求且不发布半初始化")
	_check(ok_copy, "合法初始化后修改请求字典/槽数组不影响远征内部副本")
	return all_ok and ok_copy


func _find_enemy_room(exclude_positions: Array) -> RoomData:
	if not is_instance_valid(_exp_manager) or _exp_manager.world_manager == null:
		return null
	var enemy_db = root.get_node("AllEnemyData")
	var rooms: Array = _exp_manager.world_manager.get_logical_rooms()
	for room_value in rooms:
		var room: RoomData = room_value
		if room == null or room.room_type == RoomData.RoomType.INITIAL or room.get_alive_enemy_count() <= 0:
			continue
		if exclude_positions.has(room.room_position):
			continue
		for instance in room.get_alive_enemy_instances():
			if instance.enemy_id > 0 and enemy_db.get_enemy(instance.enemy_id) != null:
				return room
	return null


# 将玩家放入目标房存活敌人同格的触发距离内，由真实距离自动遇敌进入 BATTLE 并核对准备期门闩。
func _enter_real_battle(room: RoomData) -> bool:
	var em = _exp_manager
	var world = em.world_manager
	if em._player_menu_open:
		em._close_player_menu(true)
		await process_frame
	var chosen_instance = null
	for inst in room.get_alive_enemy_instances():
		if inst.enemy_id > 0 and root.get_node("AllEnemyData").get_enemy(inst.enemy_id) != null:
			chosen_instance = inst
			break
	if chosen_instance == null:
		_check(false, "目标房间存在可战斗的存活敌人实例")
		return false
	var player: CharacterBody3D = world.player_visual.player
	var offsets: Array[Vector2] = [Vector2(2.5, 0.0), Vector2(-2.5, 0.0), Vector2(0.0, 2.5), Vector2(0.0, -2.5)]
	var triggered := false
	for off in offsets:
		var center_xz := Vector2(float(chosen_instance.cell.x) * 15.2, float(chosen_instance.cell.y) * 15.2)
		player.global_position = Vector3(center_xz.x + off.x, player.global_position.y, center_xz.y + off.y)
		player.velocity = Vector3.ZERO
		for i in 2:
			await physics_frame
		if world.current_state == _world_preparing or world.current_state == _world_battle:
			triggered = true
			break
	_check(triggered, "同房近敌由真实距离判定自动触发 PREPARING/BATTLE")
	if not triggered:
		return false
	if world.current_state == _world_preparing:
		_check_exp_ops_blocked("战斗准备 PREPARING_BATTLE")
	var reached: bool = await _wait_until(func() -> bool:
		return is_instance_valid(em) and is_instance_valid(world) and world.current_state == _world_battle and em.battle_manager.is_battle_active
	, 2400, true)
	_check(reached, "真实遭遇进入 BATTLE 且 BattleManager 激活")
	if not reached:
		return false
	await process_frame
	return true


func _win_current_battle() -> bool:
	var data = _exp_manager._expedition_player_data
	var earned: int = data.get_earned_soul()
	var reward: int = _exp_manager._encounter_soul_reward
	var bm = _exp_manager.battle_manager
	var pe = bm.entity_manager.player_entity
	var expected_hp: float = pe.attribute_set.get_attribute("hp").computed_value
	var enemies: Array = bm.entity_manager.get_enemy_entities()
	if enemies.is_empty():
		_check(false, "胜利测试存在敌方实体")
		return false
	var enemy_ent = enemies[0]
	var lethal: float = -(enemy_ent.attribute_set.get_value("hp") + enemy_ent.attribute_set.get_value("shield") + 50.0)
	enemy_ent.apply_attribute_impact(_hp_impact(lethal))
	await process_frame
	_check(
		not bm.is_battle_active and _exp_manager._result_pending
		and _exp_manager.result_ui.get("victory_panel").visible
		and is_equal_approx(_exp_manager._expedition_player_data.get_current_hp(), expected_hp),
		"真实击杀敌方触发胜利结算并写回当前 HP"
	)
	_check(reward > 0 and data.get_earned_soul() == earned + reward, "胜利累计本场模板奖励")
	_check(not _exp_manager.settle_active_encounter_reward() and data.get_earned_soul() == earned + reward, "重复胜利请求不累计")
	_check(_exp_manager.result_ui.get_node("%VictoryProgress").text.contains("+%d" % reward), "胜利界面展示实际获魂")
	_check_exp_ops_blocked("胜利结算面板未确认")
	var confirm_btn: Button = _exp_manager.result_ui.get("confirm_button")
	confirm_btn.pressed.emit()
	var resumed: bool = await _wait_until(func() -> bool:
		if not is_instance_valid(_exp_manager):
			return false
		var w = _exp_manager.world_manager
		return _exp_manager._terminal_state == _terminal_active and not _exp_manager._result_pending and w.current_state == _world_explore and w.player_visual.current_mode == "explore"
	, 600, true)
	_check(resumed, "确认胜利后恢复 EXPLORE 探索控制")
	return resumed


func _lose_current_battle() -> bool:
	var bm = _exp_manager.battle_manager
	var pe = bm.entity_manager.player_entity
	var lethal: float = -(pe.attribute_set.get_value("hp") + pe.attribute_set.get_value("shield") + 50.0)
	pe.apply_attribute_impact(_hp_impact(lethal))
	var ok: bool = (
		not bm.is_battle_active and _exp_manager._terminal_state == _terminal_dead
		and _exp_manager._result_pending and is_equal_approx(_exp_manager._expedition_player_data.get_current_hp(), 0.0)
		and _exp_manager.result_ui.get("game_over_panel").visible
	)
	_check(ok, "真实玩家 HP 归零触发战斗败北与 GameOverPanel")
	_check_exp_ops_blocked("真实死亡终局")
	return ok


# 断言 4 个探索消耗品 Entry 接口在当前状态下全部拒绝且不改变任何运行时数据。
func _check_exp_ops_blocked(label: String) -> void:
	var before_snap = _exp.get_expedition_consumable_snapshot()
	if before_snap == null or before_snap.consumables == null:
		_check(false, label + "：快照可用以做拒绝前基线")
		return
	var rev: int = before_snap.consumables.revision
	var total_before: int = before_snap.consumables.total_carried_count
	var slots_before: Array = before_snap.consumables.slots.duplicate()
	var hp_before: float = before_snap.current_hp
	var r1 = _exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(SMALL_C, rev))
	var r2 = _exp.equip_exploration_consumable(ConsumableContracts.ConsumableEquipRequest.new(MEDIUM_C, 0, rev))
	var r3 = _exp.unequip_exploration_consumable(ConsumableContracts.ConsumableUnequipRequest.new(0, rev))
	var r4 = _exp.swap_exploration_consumables(ConsumableContracts.ConsumableSwapRequest.new(0, 1, rev))
	var after_snap = _exp.get_expedition_consumable_snapshot()
	_check(
		not r1.success and not r2.success and not r3.success and not r4.success
		and r1.error != "" and r2.error != "" and r3.error != "" and r4.error != ""
		and after_snap.consumables != null and after_snap.consumables.total_carried_count == total_before
		and _slots_equal(after_snap.consumables.slots, slots_before) and is_equal_approx(after_snap.current_hp, hp_before),
		label + "：使用/装备/卸下/交换全部被拒且数量、槽位与 HP 不变"
	)


func _reset_player_to_initial_room() -> void:
	if not is_instance_valid(_exp_manager) or _exp_manager.world_manager == null:
		return
	var world = _exp_manager.world_manager
	var player: CharacterBody3D = world.player_visual.player
	player.global_position = Vector3(0.0, player.global_position.y, 2.2)
	player.velocity = Vector3.ZERO
	for i in 12:
		await physics_frame
	player.velocity = Vector3.ZERO
	world.update_interaction_targets(_exp_manager._can_begin_terminal_operation())
	await process_frame
	await process_frame


# ---------------------------------------------------------------------------
# 05B-2 战斗消耗品直接方法测试：独立 BattleSystem + 真实 ExpeditionPlayerData 桥。
# ---------------------------------------------------------------------------
func _make_battle_card_deck(card_ids: Array) -> Array[CardInstance]:
	var templates := {}
	for data in root.get_node("AllCardData").get_card_pool():
		if data != null:
			templates[int(data.id)] = data
	var deck: Array[CardInstance] = []
	for raw_id in card_ids:
		var cid := int(raw_id)
		if templates.has(cid):
			deck.append(CardInstance.new(cid, templates[cid], "battle-test-%d-%d" % [cid, deck.size()]))
	return deck


func _make_battle_entity_data(hp_now: float = 50.0) -> EntityData:
	var script: GDScript = load("res://ExpeditionSystem/BattleSystem/Scripts/EntityData.gd") as GDScript
	var data = script.new("player", "player")
	data.max_hp = 100.0
	data.current_hp = hp_now
	data.shield = 12.0
	data.max_action_points = 5
	data.current_action_points = 5
	data.action_recovery_interval = 40
	data.action_recovery_amount = 1
	return data


func _spawn_direct_battle(slots_arr: Array, hp_now: float, bag_map: Dictionary = {}, enemy_id: int = 1001, deck_ids: Array = []) -> Dictionary:
	var defs := {}
	for id in _catalog.get_consumable_ids():
		defs[id] = _catalog.get_consumable(id)
	var epd_script: GDScript = load("res://Scripts/RefCounted/ExpeditionPlayerData.gd") as GDScript
	var epd = epd_script.new()
	var weapon: WeaponInstance = _player.get_weapon_snapshot()
	var init_ok: bool = epd.initialize_from_weapon(
		weapon, 0, Callable(root.get_node("AllCardData"), "get_card_pool"), 100.0, 100.0,
		_loot_defs, 2000, 5000, defs, bag_map, slots_arr
	)
	var packed := load("res://ExpeditionSystem/BattleSystem/BattleSystem.tscn") as PackedScene
	var bm = packed.instantiate()
	root.add_child(bm)
	var ids: Array = deck_ids if not deck_ids.is_empty() else [1004, 1004, 1004, 1005, 1005]
	var deck := _make_battle_card_deck(ids)
	var started: bool = bm.start_battle(deck, _make_battle_entity_data(hp_now), enemy_id)
	if started:
		bm.set_battle_consumable_bridge(Callable(epd, "build_consumable_snapshot"), Callable(epd, "consume_battle_quick_slot"))
		bm.set_presentation_ready(true)
	return {"bm": bm, "epd": epd, "init_ok": init_ok, "started": started}


func _free_direct_battle(ctx: Dictionary) -> void:
	var bm = ctx.get("bm", null)
	if is_instance_valid(bm):
		bm.queue_free()
	await process_frame
	ctx.clear()


func _battle_use_req(slot_value) -> Variant:
	return ExpConsumableContracts.BattleConsumableUseRequest.for_slot(slot_value)


func _set_combat_hp_direct(pe, target: float) -> void:
	var attr = pe.attribute_set.get_attribute("hp")
	attr.sub_base(attr.get_value() - target)


# 向指定 RuntimeCard 对应手牌控件投递真实鼠标左/右键按下与松开，走完整卡面请求状态机。
func _click_runtime_card(bm, rc, button_index: MouseButton) -> bool:
	if not is_instance_valid(bm) or bm.card_manager == null or bm.card_manager.player_hand_deck == null:
		return false
	for child in bm.card_manager.player_hand_deck.get_children():
		if child is CardLogic and child.runtime_card == rc and not child.is_queued_for_deletion():
			for down in [true, false]:
				var ev := InputEventMouseButton.new()
				ev.position = child.get_global_rect().get_center()
				ev.button_index = button_index
				ev.pressed = down
				root.push_input(ev, true)
			return true
	return false


func _combat_hp(bm) -> float:
	return float(bm.entity_manager.player_entity.attribute_set.get_value("hp"))


func _hand_visuals_idle(bm) -> bool:
	if not is_instance_valid(bm) or bm.card_manager == null or bm.card_manager.player_hand_deck == null:
		return false
	var count := 0
	for child in bm.card_manager.player_hand_deck.get_children():
		if child is CardLogic and not child.is_queued_for_deletion():
			count += 1
			if child.state != CardLogic.CardState.IDLE:
				return false
	return count > 0


func _await_battle_idle(bm, max_ms: int = 15000) -> bool:
	var deadline := Time.get_ticks_msec() + max_ms
	while Time.get_ticks_msec() < deadline:
		if is_instance_valid(bm) and not bm.timeline.is_advancing and not bm.is_battle_input_locked() and bm._active_action == null and not bm.timeline.has_pending_action():
			return true
		await process_frame
	return false


# 等场景内逐帧真实运行预算：验证窗口布尔在整个等待中持续闭合。
func _wait_with_window_watch(bm, max_ms: int = 15000) -> bool:
	var deadline := Time.get_ticks_msec() + max_ms
	var stayed_closed := true
	while Time.get_ticks_msec() < deadline:
		if not is_instance_valid(bm):
			return false
		if bm.timeline.is_advancing or bm._internal_input_locked or bm.is_battle_input_locked():
			if bm.is_battle_consumable_window_open():
				stayed_closed = false
		elif not bm.timeline.is_advancing and bm._active_action == null and not bm.timeline.has_pending_action():
			return stayed_closed and bm.is_battle_consumable_window_open()
		await process_frame
	return false


func _scenario_battle_consumable_direct() -> bool:
	_note("05B-2 A 段：战斗消耗品直接方法测试（槽位、四种血针、共享冷却、窗口、失败与生命周期）")
	# D1：空槽、满槽四槽、四种血针真实恢复量与冷却配置、使用前后非目标状态完全不变。
	var empty_ctx := _spawn_direct_battle([&"", &"", &"", &""], 50.0)
	_check(bool(empty_ctx["init_ok"] and empty_ctx["started"]), "D1 空槽战斗启动并绑定桥成功")
	var ebm = empty_ctx["bm"]
	_check(bool(ebm.is_battle_consumable_window_open() and ebm.battle_ui.visible and ebm.combat_hud.quick_slot_bar.is_visible_in_tree()), "D1 独立战斗 BATTLE 表现开放后快捷栏可见且窗口开放")
	var empty_all_rejected := true
	for i in 4:
		var r_empty = ebm.request_battle_consumable_use(_battle_use_req(i))
		empty_all_rejected = empty_all_rejected and (not r_empty.success and r_empty.error != "" and r_empty.healed_amount == 0.0)
	_check(empty_all_rejected and _combat_hp(ebm) == 50.0 and ebm.get_battle_cooldown_remaining(&"healing") == 0, "D1 空槽使用全部拒绝且不治疗、不触发冷却")
	_free_direct_battle(empty_ctx)

	var expected_cfg := [[15, 20], [30, 40], [50, 60], [80, 90]]
	var all_ids := [SMALL_C, MEDIUM_C, LARGE_C, SPECIAL_C]
	var full_slots: Array = [SMALL_C, MEDIUM_C, LARGE_C, SPECIAL_C]
	for k in 4:
		var ctx := _spawn_direct_battle(full_slots, 20.0, {SMALL_C: 3}, 1001)
		var bm = ctx["bm"]
		var epd = ctx["epd"]
		var def = _catalog.get_consumable(all_ids[k])
		_check(int(def.get_heal_amount()) == expected_cfg[k][0] and int(def.get_cooldown_duration()) == expected_cfg[k][1], "D1 第 %d 档血针 CSV 配置为 %d/%d" % [k, expected_cfg[k][0], expected_cfg[k][1]])
		var t0: int = bm.timeline.current_time
		var ap0: float = bm.entity_manager.player_entity.attribute_set.get_value("action_points")
		var shield0: float = bm.entity_manager.player_entity.attribute_set.get_value("shield")
		var hand0: int = bm.card_manager.hand_pile.size()
		var draw0: int = bm.card_manager.draw_pile.size()
		var discard0: int = bm.card_manager.discard_pile.size()
		var regen0: float = bm.entity_manager.get_action_recovery_progress()
		var action_line0: Array = bm.timeline.action_line.duplicate()
		var slots_before: Array = epd.get_quick_slots_snapshot()
		var res = bm.request_battle_consumable_use(_battle_use_req(k))
		var slots_after: Array = epd.get_quick_slots_snapshot()
		var other_slots_same := true
		for j in 4:
			if j != k and slots_after[j] != slots_before[j]:
				other_slots_same = false
		_check(
			res.success and is_equal_approx(float(res.healed_amount), float(expected_cfg[k][0])) and is_equal_approx(_combat_hp(bm), 20.0 + float(expected_cfg[k][0]))
			and slots_after[k] == &"" and other_slots_same and int(epd.get_backpack_consumables_snapshot().get(SMALL_C, 0)) == 3,
			"槽 %d 使用对应血针恢复真实配置量、只清本槽且背包同 ID 不补位（kind=%d）" % [k, k]
		)
		_check(
			bm.timeline.current_time == t0 and int(res.current_time) == t0 and int(res.cooldown_end_time) == t0 + int(expected_cfg[k][1])
			and bm.get_battle_cooldown_remaining(&"healing") == int(expected_cfg[k][1]) and String(def.get_cooldown_group()) == String(res.cooldown_group),
			"槽 %d 使用后逻辑时间不变且冷却结束时刻=当前+该针配置时长" % k
		)
		_check(
			bm.entity_manager.player_entity.attribute_set.get_value("action_points") == ap0
			and bm.entity_manager.player_entity.attribute_set.get_value("shield") == shield0
			and bm.card_manager.hand_pile.size() == hand0 and bm.card_manager.draw_pile.size() == draw0 and bm.card_manager.discard_pile.size() == discard0
			and bm.entity_manager.get_action_recovery_progress() == regen0 and bm._pending_next_attack_buffs.is_empty()
			and bm.timeline.action_line.size() == action_line0.size(),
			"槽 %d 使用前后 AP/护盾/牌堆/恢复进度/待用增益/排期完全不变" % k
		)
		var other_slot := (k + 1) % 4
		var other_btn = bm.combat_hud.quick_slot_bar.get_child(other_slot)
		_check(
			String(other_btn.get_node("Margin/Row/TextCol/DetailLabel").text).contains("冷却") and other_btn.get_node("CooldownBar").visible
			and int(other_btn.get_node("CooldownBar").value) == int(expected_cfg[k][1]) and bm.combat_hud.get_slot_tooltip_text(other_slot).contains("剩余冷却：%d 逻辑时间" % int(expected_cfg[k][1]))
			and bm.combat_hud.player_hp_label.text == "%d/%d" % [20 + int(expected_cfg[k][0]), 100],
			"槽 %d 使用后其他槽显示共享冷却逻辑时间/覆盖条/tooltip 且血条 HP 文本同帧刷新" % k
		)
		_free_direct_battle(ctx)

	# 满血拒绝与接近满血截断。
	var full_ctx := _spawn_direct_battle([SMALL_C, MEDIUM_C, LARGE_C, SPECIAL_C], 100.0)
	var fbm = full_ctx["bm"]
	var fepd = full_ctx["epd"]
	var fr_full = fbm.request_battle_consumable_use(_battle_use_req(0))
	var hp_after_full_reject: float = _combat_hp(fbm)
	var cd_after_full_reject: int = fbm.get_battle_cooldown_remaining(&"healing")
	_set_combat_hp_direct(fbm.entity_manager.player_entity, 95.0)
	var fr_cap = fbm.request_battle_consumable_use(_battle_use_req(1))
	_check(not fr_full.success and fr_full.error.contains("满") and fepd.get_quick_slots_snapshot()[0] == SMALL_C and cd_after_full_reject == 0 and hp_after_full_reject == 100.0, "D1 满血拒绝且不扣槽、不触发冷却")
	_check(fr_cap.success and is_equal_approx(fr_cap.healed_amount, 5.0) and is_equal_approx(_combat_hp(fbm), 100.0) and fepd.get_quick_slots_snapshot()[1] == &"" and fbm.get_battle_cooldown_remaining(&"healing") == 40, "D1 接近满血 95+30 截断为恢复 5 且清槽并触发 40 冷却")
	_free_direct_battle(full_ctx)

	# D2：逻辑时间 30 中型血针算例、同帧竞争、冷却前后边界与反向规格切换。
	var d2 := _spawn_direct_battle([MEDIUM_C, SMALL_C, SMALL_C, SPECIAL_C], 20.0)
	var d2bm = d2["bm"]
	var d2epd = d2["epd"]
	d2bm.timeline.action_line.clear()
	d2bm.timeline.current_time = 30
	var r_med = d2bm.request_battle_consumable_use(_battle_use_req(0))
	_check(r_med.success and r_med.cooldown_end_time == 70 and d2bm.timeline.current_time == 30 and _combat_hp(d2bm) == 50.0, "D2 算例：t=30 用中型血针 HP 20→50，时间仍 30，结束时刻 70")
	var race_hp_before: float = _combat_hp(d2bm)
	var r_race_a = d2bm.request_battle_consumable_use(_battle_use_req(1))
	d2bm._on_hud_consumable_slot_requested(3)
	d2bm._on_hud_consumable_slot_requested(0)
	var r_race_b = d2bm.request_battle_consumable_use(_battle_use_req(2))
	_check(
		not r_race_a.success and not r_race_b.success and _combat_hp(d2bm) == race_hp_before
		and d2epd.get_quick_slots_snapshot() == [&"", SMALL_C, SMALL_C, SPECIAL_C]
		and d2bm.get_battle_cooldown_remaining(&"healing") == 40 and d2bm.timeline.current_time == 30,
		"D2 同帧多槽/重复请求竞争：只有第一件生效，其余全部被拒且不刷新冷却"
	)
	d2bm.timeline.advance_timeline_to(50)
	var rem50: int = d2bm.get_battle_cooldown_remaining(&"healing")
	var r_t50 = d2bm.request_battle_consumable_use(_battle_use_req(1))
	_check(d2bm.timeline.current_time == 50 and not d2bm.timeline.is_advancing and rem50 == 20 and not r_t50.success and d2bm.get_battle_cooldown_remaining(&"healing") == 20, "D2 推进到 50 剩余冷却 20，尝试用小型被拒且不刷新冷却")
	d2bm.timeline.advance_timeline_to(69)
	var rem69: int = d2bm.get_battle_cooldown_remaining(&"healing")
	var r_t69 = d2bm.request_battle_consumable_use(_battle_use_req(1))
	_check(rem69 == 1 and not r_t69.success and d2bm.get_battle_cooldown_remaining(&"healing") == 1, "D2 冷却结束前一刻 t=69 剩余 1 拒绝且不延长")
	d2bm.timeline.advance_timeline_to(70)
	var rem70: int = d2bm.get_battle_cooldown_remaining(&"healing")
	var r_t70 = d2bm.request_battle_consumable_use(_battle_use_req(1))
	_check(rem70 == 0 and r_t70.success and r_t70.cooldown_end_time == 90 and d2bm.timeline.current_time == 70 and is_equal_approx(_combat_hp(d2bm), 65.0), "D2 t=70 冷却恰好结束可使用另一规格小型并新开 20 冷却至 90")
	d2bm.timeline.advance_timeline_to(95)
	_check(d2bm.get_battle_cooldown_remaining(&"healing") == 0, "D2 超过冷却结束时刻后剩余冷却最低为 0")
	_free_direct_battle(d2)

	var rev_dir := _spawn_direct_battle([SMALL_C, LARGE_C, &"", &""], 20.0)
	var rbm = rev_dir["bm"]
	rbm.timeline.action_line.clear()
	var rr1 = rbm.request_battle_consumable_use(_battle_use_req(0))
	rbm.timeline.advance_timeline_to(10)
	var rr_blocked = rbm.request_battle_consumable_use(_battle_use_req(1))
	rbm.timeline.advance_timeline_to(20)
	var rr2 = rbm.request_battle_consumable_use(_battle_use_req(1))
	_check(rr1.success and rr1.cooldown_end_time == 20 and not rr_blocked.success and rr2.success and rr2.cooldown_end_time == 80 and rbm.timeline.current_time == 20, "D2 反向验证：小型冷却 20 期间大型被拒，t=20 用大型后冷却 60 至 80")
	_free_direct_battle(rev_dir)

	# D3：现实时间/补牌/弃牌/弃牌模式不减少冷却，主动等待推进冷却，出牌推进逻辑时间并在提交后立刻关闭窗口。
	var d3 := _spawn_direct_battle([MEDIUM_C, SMALL_C, SMALL_C, SMALL_C], 20.0, {}, 1001, [1004, 1004, 1004, 1004, 1004])
	var d3bm = d3["bm"]
	d3bm.timeline.action_line.clear()
	var r_d3 = d3bm.request_battle_consumable_use(_battle_use_req(0))
	await create_timer(0.35, false).timeout
	var rem_real_wait: int = d3bm.get_battle_cooldown_remaining(&"healing")
	# 等初始手牌抽牌动画结束进入 IDLE，再先弃 1 张再补满（均不推进逻辑时间）。
	var hand_idle_ok: bool = await _wait_until(func() -> bool: return _hand_visuals_idle(d3bm), 300, true)
	_check(hand_idle_ok, "D3 初始手牌已进入 IDLE 以测试真实弃牌/补牌")
	var hand_card = d3bm.card_manager.hand_pile[0]
	var discard_click_ok: bool = _click_runtime_card(d3bm, hand_card, MOUSE_BUTTON_RIGHT)
	var rem_after_discard: int = d3bm.get_battle_cooldown_remaining(&"healing")
	var draw_ok: bool = d3bm.request_draw_to_full()
	var rem_after_draw: int = d3bm.get_battle_cooldown_remaining(&"healing")
	d3bm.card_manager.player_hand_deck.set_discard_mode(true)
	var discard_mode_window: bool = d3bm.is_battle_consumable_window_open()
	var r_in_discard_mode = d3bm.request_battle_consumable_use(_battle_use_req(1))
	d3bm.card_manager.player_hand_deck.set_discard_mode(false)
	_check(
		r_d3.success and discard_click_ok and d3bm.timeline.current_time == 0 and rem_real_wait == 40 and rem_after_discard == 40 and draw_ok and rem_after_draw == 40
		and not discard_mode_window and not r_in_discard_mode.success and d3bm.get_battle_cooldown_remaining(&"healing") == 40 and d3bm.is_battle_consumable_window_open(),
		"D3 现实 0.35s 等待、补牌、弃牌与弃牌选牌模式均不推进冷却（模式内拒绝、退出恢复）"
	)
	d3bm.timeline.advance_timeline_to(10)
	var rem_t10: int = d3bm.get_battle_cooldown_remaining(&"healing")
	_check(rem_t10 == 30 and d3bm.timeline.current_time == 10 and not d3bm.timeline.is_advancing, "D3 逻辑时间推进到 10 时剩余冷却精确变为 30")
	_free_direct_battle(d3)

	# 用主动等待走真实 10 步长接口另起干净冷却验证。
	var w_adv := _spawn_direct_battle([MEDIUM_C, SMALL_C, &"", &""], 20.0)
	var wbm = w_adv["bm"]
	wbm.timeline.action_line.clear()
	wbm.request_battle_consumable_use(_battle_use_req(0))
	wbm.request_advance_time()
	var after_wait1_t: int = wbm.timeline.current_time
	var after_wait1_rem: int = wbm.get_battle_cooldown_remaining(&"healing")
	wbm.request_advance_time()
	wbm.request_advance_time()
	wbm.request_advance_time()
	var after_wait4_t: int = wbm.timeline.current_time
	var after_wait4_rem: int = wbm.get_battle_cooldown_remaining(&"healing")
	_check(after_wait1_t == 10 and after_wait1_rem == 30 and after_wait4_t == 40 and after_wait4_rem == 0 and wbm.is_battle_consumable_window_open(), "D3 主动等待每次推进 10 逻辑时间并使 40 冷却在 t=40 归零")
	_free_direct_battle(w_adv)

	# 出牌推进冷却：出牌提交瞬间与推进全过程窗口关闭，完成后冷却按逻辑时间减少。
	var play_ctx := _spawn_direct_battle([MEDIUM_C, SMALL_C, &"", &""], 20.0, {}, 1001, [1004, 1004, 1004, 1004, 1004])
	var pbm = play_ctx["bm"]
	# 直接战斗也接入真实双帧组件，观察命中放行与下一张打断。
	var visual: PlayerVisualManager = load("res://ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn").instantiate()
	visual.use_hand_overlay = true
	root.add_child(visual)
	visual.change_mode("battle")
	var feedback = visual.get_node("PlayerAttackFeedback")
	var impacts: Array[int] = []
	var blocked: Array[String] = []
	feedback.impact_reached.connect(func(id: int) -> void: impacts.append(id))
	pbm.enemy_hit_blocked.connect(func(target: String, id: int, effect: int) -> void:
		blocked.append(target)
		if effect > 0:
			pbm.notify_visual_completed(id, effect))
	pbm.player_card_committed.connect(visual.cancel_attack_feedback)
	pbm.player_attack_started.connect(func(id: int, effect: int, wait: bool) -> void:
		var done: Callable = pbm.notify_visual_completed.bind(id, effect)
		if not visual.show_attack_feedback(id, wait, done):
			done.call())
	var flags: Dictionary[String, bool] = {"enemy_invincible": true, "action_points": true}
	var enemy_hp: float = pbm.entity_manager.enemy_entity.attribute_set.get_value("hp")
	_check(pbm.set_debug_modifiers(flags) and pbm.set_debug_action_delay(0.85) and not pbm.set_debug_action_delay(-1.0), "双帧测试启用敌人无敌、拒绝越界间隔")
	pbm.timeline.action_line.clear()
	pbm.request_battle_consumable_use(_battle_use_req(0))
	var p_cd_end: int = pbm._cooldown_ready_at[&"healing"]
	var t_play0: int = pbm.timeline.current_time
	var pbm_hand_ready: bool = await _wait_until(func() -> bool: return _hand_visuals_idle(pbm), 300, true)
	var rc_play = pbm.card_manager.hand_pile[0]
	var rc_time_cost: int = rc_play.get_time_cost()
	var play_click_ok: bool = pbm_hand_ready and _click_runtime_card(pbm, rc_play, MOUSE_BUTTON_LEFT)
	var locked_immediately: bool = not pbm.is_battle_consumable_window_open()
	var r_after_submit = pbm.request_battle_consumable_use(_battle_use_req(1))
	var stayed_closed_during_card: bool = await _wait_with_window_watch(pbm, 15000)
	_check(
		play_click_ok and locked_immediately and not r_after_submit.success and stayed_closed_during_card
		and pbm.timeline.current_time == t_play0 + rc_time_cost
		and pbm.get_battle_cooldown_remaining(&"healing") == maxi(0, p_cd_end - pbm.timeline.current_time)
		and pbm.card_manager.discard_pile.size() == 1 and pbm.card_manager.hand_pile.size() == 4,
		"D3 出牌提交即拒绝用药，核心命中前锁闭，完成后冷却按逻辑时间减少且仅 1 张牌入弃牌堆"
	)
	_check(impacts.size() == 1 and feedback.is_processing() and feedback._elapsed < 0.15 and blocked.size() == 1, "无敌命中一次，放行时仍处于后摇且未等动作间隔")
	var second = pbm.card_manager.hand_pile.back()
	_check(_click_runtime_card(pbm, second, MOUSE_BUTTON_LEFT) and pbm.is_battle_input_locked(), "后摇中第二次真实点击被受理")
	await _await_battle_idle(pbm)
	_check(impacts.size() == 2 and blocked.size() == 2 and pbm.card_manager.discard_pile.size() == 2 and pbm.timeline.current_time == t_play0 + 2 * rc_time_cost and is_equal_approx(pbm.entity_manager.enemy_entity.attribute_set.get_value("hp"), enemy_hp), "连续两次快砍无重复扣血、出牌或推进")
	_check(await _wait_until(func() -> bool: return not feedback.is_processing(), 120, true) and feedback.pivot.position == Vector3.ZERO, "完整后摇结束镜头归零")
	# 预先安排一名敌人，验证优先级零的牌先打，收剑后才进入可调间隔。
	var counter := CombatAction.new()
	counter.action_type = "attack"
	counter.source_id = pbm.entity_manager.enemy_entity.entity_id
	counter.target_id = "player"
	counter.is_player = false
	counter.trigger_time = pbm.timeline.current_time + 1
	counter.add_attribute_impact("hp", -14.0)  # 穿过夹具的 12 点护盾。
	var prior_hp := _combat_hp(pbm)
	var quick = pbm.card_manager.hand_pile[0]
	quick.card_data["priority"] = 0
	_check(pbm.timeline.add_action(counter) and quick.get_priority() == 0, "装配玩家先手与敌人反击")
	_click_runtime_card(pbm, quick, MOUSE_BUTTON_LEFT)
	var waiting := await _wait_until(func() -> bool: return pbm._transition_wait_execution_id != 0, 120, true)
	_check(waiting and not feedback.is_processing() and impacts.size() == 3 and _combat_hp(pbm) == prior_hp and pbm.is_battle_input_locked(), "完整收剑后仍锁定，反击未提前结算")
	paused = true
	pbm.set_debug_action_delay(0.0)
	await process_frame
	await process_frame
	_check(_combat_hp(pbm) == prior_hp, "暂停调整间隔不会提前派发敌方攻击")
	paused = false
	_check(await _wait_until(func() -> bool: return not pbm.timeline.is_advancing, 10, true) and _combat_hp(pbm) == prior_hp - 2.0, "缩短当前间隔为零后立即完成敌人反击")
	pbm.timeline.action_line.clear()
	flags.enemy_invincible = false
	pbm.set_debug_modifiers(flags)
	pbm.set_debug_action_delay(0.0)
	_click_runtime_card(pbm, pbm.card_manager.hand_pile[0], MOUSE_BUTTON_LEFT)
	await _await_battle_idle(pbm)
	_check(pbm.entity_manager.enemy_entity.attribute_set.get_value("hp") < enemy_hp, "关闭敌人无敌后恢复实际伤害")
	visual.change_mode("explore")
	_check(not feedback.is_processing() and feedback.pivot.position == Vector3.ZERO, "离开战斗清理后摇")
	visual.queue_free()
	await _free_direct_battle(play_ctx)

	# D4：敌人连续/同刻行动、0.5s 间隔、无 pending 瞬间、冷却已归零但锁未解均拒绝；解锁后恢复可用。
	var d4 := _spawn_direct_battle([SMALL_C, SMALL_C, SMALL_C, SMALL_C], 60.0, {}, 1001, [1005, 1005, 1005, 1005, 1005])
	var b4 = d4["bm"]
	b4.timeline.action_line.clear()
	var enemy_id_str: String = b4.entity_manager.enemy_entity.entity_id
	var t_start_d4: int = b4.timeline.current_time
	var action_times := [t_start_d4 + 5, t_start_d4 + 25, t_start_d4 + 25]
	for trig in action_times:
		var synth = CombatAction.new()
		synth.action_name = "05B-2 合成敌方攻击"
		synth.action_type = "attack"
		synth.source_id = enemy_id_str
		synth.target_id = "player"
		synth.is_player = false
		synth.trigger_time = int(trig)
		synth.priority = 1
		synth.add_attribute_impact("hp", -2.0)
		b4.timeline.add_action(synth)
	var r_open = b4.request_battle_consumable_use(_battle_use_req(0))
	var hp_after_slot0: float = _combat_hp(b4)
	var slots_after_slot0: Array = d4["epd"].get_quick_slots_snapshot()
	var b4_hand_ready: bool = await _wait_until(func() -> bool: return _hand_visuals_idle(b4), 300, true)
	var slash_rc = b4.card_manager.hand_pile[0]
	var slash_click_ok: bool = b4_hand_ready and _click_runtime_card(b4, slash_rc, MOUSE_BUTTON_LEFT)
	var closed_at_card_submit: bool = not b4.is_battle_consumable_window_open()
	var sample_window_reject = b4.request_battle_consumable_use(_battle_use_req(1))

	var deadline4 := Time.get_ticks_msec() + 20000
	var saw_pending := false
	var saw_transition_wait := false
	var saw_cd_zero_locked := false
	var saw_same_tick_no_pending_gap := false
	var sampled_cd_zero_pending := false
	var sampled_same_tick_gap_reject := true
	var all_busy_window_closed := true
	while Time.get_ticks_msec() < deadline4 and is_instance_valid(b4):
		if not b4.timeline.is_advancing and not b4.is_battle_input_locked() and b4._active_action == null and not b4.timeline.has_pending_action():
			break
		if b4.timeline.is_advancing or b4._internal_input_locked or b4.is_battle_input_locked():
			if b4.is_battle_consumable_window_open():
				all_busy_window_closed = false
		if b4.timeline.has_pending_action():
			saw_pending = true
		if b4._transition_wait_execution_id != 0:
			saw_transition_wait = true
		if b4.get_battle_cooldown_remaining(&"healing") == 0 and (b4.timeline.is_advancing or b4._internal_input_locked):
			saw_cd_zero_locked = true
			if b4.timeline.has_pending_action() and not sampled_cd_zero_pending:
				sampled_cd_zero_pending = true
				var r_z = b4.request_battle_consumable_use(_battle_use_req(2))
				sampled_same_tick_gap_reject = sampled_same_tick_gap_reject and (not r_z.success and r_z.error != "")
		if b4.timeline.is_advancing and b4.timeline.current_time == t_start_d4 + 25 and not b4.timeline.has_pending_action():
			saw_same_tick_no_pending_gap = true
			var r_gap = b4.request_battle_consumable_use(_battle_use_req(3))
			sampled_same_tick_gap_reject = sampled_same_tick_gap_reject and (not r_gap.success and b4.get_battle_cooldown_remaining(&"healing") == 0)
		await process_frame
	var finished_in_time: bool = is_instance_valid(b4) and not b4.timeline.is_advancing and not b4.is_battle_input_locked()
	var slots_after_lock_attempts: Array = d4["epd"].get_quick_slots_snapshot()
	_check(
		r_open.success and slash_click_ok and closed_at_card_submit and not sample_window_reject.success and all_busy_window_closed
		and saw_pending and saw_transition_wait and saw_cd_zero_locked and saw_same_tick_no_pending_gap
		and sampled_cd_zero_pending and sampled_same_tick_gap_reject and finished_in_time,
		"D4 敌人连续/同刻/0.5s 间隔/无 pending 帧/冷却已归零仍锁闭全程拒绝且窗口全程未偷开"
	)
	_check(slots_after_lock_attempts == slots_after_slot0, "D4 全部锁定阶段拒绝后槽位剩余与首次用药后完全一致（未扣槽）")
	var r_after_unlock = b4.request_battle_consumable_use(_battle_use_req(1))
	_check(b4.is_battle_consumable_window_open() and r_after_unlock.success and slots_after_slot0[1] == SMALL_C and d4["epd"].get_quick_slots_snapshot()[1] == &"" and _combat_hp(b4) > 0.0, "D4 最后行动结算且输入恢复后窗口开放并可正常用药")
	_free_direct_battle(d4)

	# D5：初始化失败（缺快捷栏/少槽按钮）保持 UI 隐藏锁定且拒绝启动和用药；启动失败/解绑/节点释放清理。
	var deck_ok := _make_battle_card_deck([1004, 1004, 1004, 1004])
	var ed_ok := _make_battle_entity_data(50.0)
	for mode in ["null_bar", "missing_slot"]:
		var packed_fail := load("res://ExpeditionSystem/BattleSystem/BattleSystem.tscn") as PackedScene
		var fbm_node = packed_fail.instantiate()
		if mode == "null_bar":
			fbm_node.combat_hud.quick_slot_bar = null
		else:
			var bar = fbm_node.combat_hud.quick_slot_bar
			var removed = bar.get_child(2)
			bar.remove_child(removed)
			removed.free()
		root.add_child(fbm_node)
		var start_failed: bool = not fbm_node.start_battle(deck_ok, ed_ok, 1001)
		var pres_failed: bool = not fbm_node.set_presentation_ready(true)
		var use_failed: bool = not fbm_node.request_battle_consumable_use(_battle_use_req(0)).success
		_check(
			not fbm_node._dependencies_ready and not fbm_node.battle_ui.visible and fbm_node.is_battle_input_locked()
			and start_failed and pres_failed and use_failed and not fbm_node.is_battle_consumable_window_open(),
			"05B-2 初始化失败（%s）：UI 隐藏、输入锁定、拒绝 set_presentation_ready/start_battle/用药" % mode
		)
		fbm_node.free()
		await process_frame

	var bad_start := _spawn_direct_battle([SMALL_C, &"", &"", &""], 50.0)
	var bsbm = bad_start["bm"]
	# 在未入树启动前先验证正常实例上运行时启动失败分支：新实例直接以 null EntityData 启动。
	var packed_bad := load("res://ExpeditionSystem/BattleSystem/BattleSystem.tscn") as PackedScene
	var bsbad = packed_bad.instantiate()
	root.add_child(bsbad)
	var bs_ret: bool = bsbad.start_battle(deck_ok, null, 1001)
	_check(not bs_ret and not bsbad.is_battle_active and not bsbad.battle_ui.visible and bsbad.is_battle_input_locked() and not bsbad.request_battle_consumable_use(_battle_use_req(0)).success, "05B-2 启动输入无效导致 start_battle 失败：UI 隐藏锁定且用药拒绝")
	bsbad.free()
	# 桥已绑定且战斗激活但表现门闩未开放（准备/切场表现未就绪）：UI 隐藏且用药拒绝。
	bsbm.set_presentation_ready(false)
	var pres_gate_closed_ok: bool = not bsbm.is_battle_consumable_window_open() and not bsbm.battle_ui.visible and not bsbm.request_battle_consumable_use(_battle_use_req(0)).success
	bsbm.set_presentation_ready(true)
	_check(pres_gate_closed_ok and bsbm.is_battle_consumable_window_open(), "05B-2 战斗激活但表现门闩未开放（准备/切场）时 UI 隐藏、用药拒绝，恢复表现后窗口开放")

	# 桥解绑（含空 Callable）立即关闭窗口并清冷却。
	bsbm.request_battle_consumable_use(_battle_use_req(0))
	bsbm.set_battle_consumable_bridge(Callable(), Callable())
	var unbound_window: bool = bsbm.is_battle_consumable_window_open()
	var unbound_use = bsbm.request_battle_consumable_use(_battle_use_req(1))
	_check(not unbound_window and not unbound_use.success and bsbm.get_battle_cooldown_remaining(&"healing") == 0 and not bsbm._consumable_snapshot_query.is_valid(), "05B-2 桥解绑/无效 Callable 后窗口关闭、冷却清空且旧库存不再被访问")
	_free_direct_battle(bad_start)

	# 推进与过渡等待中移出场景树触发 _exit_tree，再释放节点；另验证 queue_free 无残留报错。
	var rel_ctx := _spawn_direct_battle([SMALL_C, &"", &"", &""], 50.0)
	var rbm2 = rel_ctx["bm"]
	var synth2 = CombatAction.new()
	synth2.action_name = "释放测试敌方行动"
	synth2.action_type = "attack"
	synth2.source_id = rbm2.entity_manager.enemy_entity.entity_id
	synth2.target_id = "player"
	synth2.is_player = false
	synth2.trigger_time = rbm2.timeline.current_time + 5
	synth2.priority = 1
	synth2.add_attribute_impact("hp", -2.0)
	rbm2.timeline.add_action(synth2)
	rbm2.request_advance_time()
	await process_frame
	root.remove_child(rbm2)
	var exit_cleared: bool = (not rbm2._consumable_snapshot_query.is_valid()) and rbm2._cooldown_ready_at.is_empty() and not rbm2.is_battle_consumable_window_open()
	rbm2.free()
	rel_ctx.clear()
	await process_frame
	await process_frame
	_check(exit_cleared and is_instance_valid(_base) and current_scene == _base, "05B-2 推进与过渡等待中移出树/释放节点：桥与冷却清空且无残留报错，远征 Base 场景未受影响")

	return _failures == 0


# ---------------------------------------------------------------------------
# 05B-2 真实 Base ↔ Expedition 端到端：真实键盘/鼠标事件 + 胜利写回 + 撤离/死亡结算。
# ---------------------------------------------------------------------------
func _push_mouse_motion(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev, true)


func _find_idle_affordable_card_ui(bm):
	if not is_instance_valid(bm) or bm.card_manager == null or bm.card_manager.player_hand_deck == null:
		return null
	for child in bm.card_manager.player_hand_deck.get_children():
		if child is CardLogic and child.state == CardLogic.CardState.IDLE and child.runtime_card != null:
			var cost: int = child.runtime_card.get_resource_cost()
			if bm.entity_manager.can_player_afford(cost):
				return child
	return null


func _slot_detail_text(bar, index: int) -> String:
	return String(bar.get_child(index).get_node("Margin/Row/TextCol/DetailLabel").text)


func _scenario_battle_consumables_e2e() -> bool:
	_note("05B-2 B 段：真实 Base→远征→战斗键鼠使用→共享冷却→战后补充→二战胜负/撤离/死亡链路")
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "05B-2 B 段从有效 Base 开始")
		return false

	# 基地经正式 Entry 从仓库取出血针并配置四槽（基地内不使用，背包另留 4 件同/异种血针）。
	_check(_seed_exp_consumables({SMALL_C: 5, MEDIUM_C: 4, LARGE_C: 3, SPECIAL_C: 2}, {}, [&"", &"", &"", &""]), "B 段预置基地仓库四种血针")
	var ws = _entry.get_consumable_snapshot()
	var w_res = _entry.withdraw_consumables(ConsumableContracts.ConsumableTransferRequest.new({SMALL_C: 2, MEDIUM_C: 2, LARGE_C: 2, SPECIAL_C: 2}, ws.revision))
	_check(w_res.success, "基地仓库取出 4 档血针各 2 件到背包未装备池")
	for i in 4:
		var ids := [SMALL_C, MEDIUM_C, LARGE_C, SPECIAL_C]
		var cur_rev: int = _entry.get_consumable_snapshot().revision
		var eq_res = _entry.equip_consumable(ConsumableContracts.ConsumableEquipRequest.new(ids[i], i, cur_rev))
		_check(eq_res.success, "基地配置快捷槽 %d" % (i + 1))
	var dep_after = _entry.get_consumable_snapshot()
	_check(dep_after.total_carried_count == 8 and _slots_equal(dep_after.slots, [SMALL_C, MEDIUM_C, LARGE_C, SPECIAL_C]) and dep_after.get_warehouse_quantity(SMALL_C) == 3 and dep_after.get_warehouse_quantity(MEDIUM_C) == 2 and dep_after.get_warehouse_quantity(LARGE_C) == 1 and dep_after.get_warehouse_quantity(SPECIAL_C) == 0, "基地仓库剩余 {3,2,1,0} 与背包 8 件（未装备 4 + 四槽 4）核对一致")

	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		_check(false, "B 段从基地真实入口出征进入探索")
		return false
	var bm = _exp_manager.battle_manager
	var hud = bm.combat_hud
	var bar = hud.quick_slot_bar
	_check(not bar.is_visible_in_tree() and not bm.is_battle_consumable_window_open(), "探索阶段战斗快捷栏隐藏且战斗用药窗口关闭")
	for k in [KEY_1, KEY_2, KEY_3, KEY_4]:
		_press_key(k)
	await process_frame
	_check(_exp.get_expedition_consumable_snapshot().consumables.total_carried_count == 8 and _slots_equal(_exp.get_expedition_consumable_snapshot().consumables.slots, [SMALL_C, MEDIUM_C, LARGE_C, SPECIAL_C]), "探索空闲态按数字键 1～4 不使用也不改变四槽库存")

	# 第一场真实战斗：真实鼠标点槽、键盘 1～4、长按 echo、共享冷却、UI 门闩与探索接口拒绝。
	var room1 = _find_enemy_room([])
	_check(room1 != null and await _enter_real_battle(room1), "05B-2 第一场真实战斗进入 BATTLE")
	if not is_instance_valid(bm) or not bm.is_battle_active:
		return false
	# 使用真实远征面板验证开关互斥、实时调节及清空，不影响后续场景。
	var tuner = _exp_manager.runtime_tuner
	tuner._set_panel_open(true)
	tuner._category.current_tab = 2
	tuner._player.current_tab = 2
	tuner._switches.lethal.button_pressed = true
	tuner._switches.enemy_invincible.button_pressed = true
	tuner._delay_row.get_node("Slider").value = 0.25
	_check(is_equal_approx(bm.action_transition_delay, 0.25), "动作间隔滑块更新到 0.25 秒")
	tuner._delay_row.get_node("Header/Number").value = 0.23
	_check(_exp_manager._debug_flags.enemy_invincible and not _exp_manager._debug_flags.lethal and is_equal_approx(bm.action_transition_delay, 0.23), "战斗面板敌人无敌覆盖秒杀，数字输入实时生效")
	tuner._switches.lethal.button_pressed = true
	_check(not _exp_manager._debug_flags.enemy_invincible and _exp_manager._debug_flags.lethal, "秒杀反向覆盖敌人无敌")
	tuner._clear.pressed.emit()
	tuner._delay_reset.pressed.emit()
	tuner._set_panel_open(false)
	_check(not _exp_manager._debug_flags.values().has(true) and is_equal_approx(bm.action_transition_delay, 0.5), "一键清空战斗开关并恢复默认间隔")
	_check(bar.is_visible_in_tree() and hud.is_visible_in_tree() and bm.battle_ui.visible, "BATTLE 中战斗快捷栏随战斗 HUD 正确显示")
	var key_labels_ok := true
	var placeholder_ok := true
	var focus_ok := true
	for i in 4:
		var btn = bar.get_child(i)
		key_labels_ok = key_labels_ok and String(btn.get_node("Margin/Row/TextCol/TopRow/KeyLabel").text) == str(i + 1)
		placeholder_ok = placeholder_ok and btn.get_node("Margin/Row/IconBox/IconPlaceholder").visible and String(btn.get_node("Margin/Row/IconBox/IconPlaceholder").text) != ""
		focus_ok = focus_ok and btn.focus_mode == Control.FOCUS_NONE and not btn.disabled
	_check(key_labels_ok and placeholder_ok and focus_ok, "四槽固定显示数字 1～4、空图标文字占位可见且不抢占焦点（focus_mode=NONE）")
	_check(bm.is_battle_consumable_window_open(), "玩家获得选牌控制权时战斗用药窗口开放")
	_check_exp_ops_blocked("05B-2 真实 BATTLE 拒绝探索用药/装备/卸下/交换")

	_set_combat_hp_direct(bm.entity_manager.player_entity, 60.0)
	await process_frame
	var t_b1: int = bm.timeline.current_time
	# 真实鼠标点击槽 2（中型血针恢复 30，冷却 40）。
	_click_control(bar.get_node("Slot2"))
	var snap_after_click = _exp.get_expedition_consumable_snapshot()
	_check(
		is_equal_approx(_combat_hp(bm), 90.0) and is_equal_approx(float(hud.player_hp_bar.value), 90.0) and String(hud.player_hp_label.text) == "90/100"
		and snap_after_click.current_hp == _exp_manager._expedition_player_data.get_current_hp() and bm.timeline.current_time == t_b1,
		"真实鼠标点击槽 2：同帧治疗 60→90 并刷新血条/HP 文本，逻辑时间不变且不改远征 HP 副本"
	)
	_check(
		_slots_equal(snap_after_click.consumables.slots, [SMALL_C, &"", LARGE_C, SPECIAL_C])
		and snap_after_click.consumables.get_backpack_unequipped_quantity(MEDIUM_C) == 1 and snap_after_click.consumables.total_carried_count == 7
		and bm.get_battle_cooldown_remaining(&"healing") == 40 and _slot_detail_text(bar, 1).contains("未装备") and not bar.get_node("Slot2/CooldownBar").visible
		and _slot_detail_text(bar, 0).contains("冷却") and bar.get_node("Slot1/CooldownBar").visible,
		"中型血针用后槽 2 显示空槽、背包 MEDIUM 不补位且其余槽显示共享冷却 40 与冷却覆盖条"
	)

	# 同帧真实鼠标+多键竞争 + 长按 echo：全部拒绝，槽位、HP、冷却结束时刻不变。
	_click_control(bar.get_node("Slot3"))
	_press_key(KEY_4)
	_press_key(KEY_1)
	_press_key(KEY_2)
	var echo_ev := InputEventKey.new()
	echo_ev.device = 16
	echo_ev.keycode = KEY_1
	echo_ev.physical_keycode = KEY_1
	echo_ev.pressed = true
	echo_ev.echo = true
	root.push_input(echo_ev, true)
	_check(
		is_equal_approx(_combat_hp(bm), 90.0) and _slots_equal(_exp.get_expedition_consumable_snapshot().consumables.slots, [SMALL_C, &"", LARGE_C, SPECIAL_C])
		and bm.get_battle_cooldown_remaining(&"healing") == 40 and bm.timeline.current_time == t_b1,
		"同帧真实鼠标点击与其他数字键及长按 echo 竞争全部被共享冷却/空槽拒绝"
	)

	# tooltip 与悬停墨线检查（先移出到空白处再移入，模拟真实重新悬停）。
	_push_mouse_motion(Vector2(360.0, 300.0))
	await process_frame
	_push_mouse_motion(bar.get_node("Slot3").get_global_rect().get_center())
	await process_frame
	var slot3_btn = bar.get_node("Slot3")
	_check(
		hud.get_slot_tooltip_text(2).contains("大型血针") and hud.get_slot_tooltip_text(2).contains("恢复量：50 HP")
		and hud.get_slot_tooltip_text(2).contains("剩余冷却：40 逻辑时间") and slot3_btn.get_node("HoverInk").visible
		and hud.slot_tooltip.visible and String(hud.slot_tooltip_label.text).contains("大型血针"),
		"冷却中槽位真实悬停弹出白墨提示框显示名称/恢复量/剩余逻辑冷却且悬停墨线出现"
	)
	_push_mouse_motion(Vector2(4.0, 4.0))
	await process_frame
	_check(not hud.slot_tooltip.visible and not slot3_btn.get_node("HoverInk").visible, "鼠标移出槽位后悬停提示框与悬停墨线隐藏")

	# 弃牌选牌模式锁定与原有弃牌按钮共存：点弃牌按钮进入/退出，模式内数字键拒绝。
	_click_control(hud.discard_button)
	await process_frame
	var discard_mode_on: bool = bm.card_manager.player_hand_deck.is_discard_mode_active and not bm.is_battle_consumable_window_open()
	_press_key(KEY_1)
	var still_has_small: bool = _exp.get_expedition_consumable_snapshot().consumables.slots[0] == SMALL_C
	_click_control(hud.discard_button)
	await process_frame
	_check(discard_mode_on and still_has_small and not bm.card_manager.player_hand_deck.is_discard_mode_active and bm.is_battle_consumable_window_open(), "弃牌选牌模式内数字键拒绝且不影响弃牌开关，退出模式后窗口恢复")

	# 主动等待（Space）与原 HUD 推进按钮：推进逻辑时间减少冷却；锁定期间按键不生效。
	var expected_cd_end: int = t_b1 + 40
	var t_space0: int = bm.timeline.current_time
	_press_key(KEY_SPACE)
	var space_idle_ok: bool = await _await_battle_idle(bm, 15000)
	_check(
		space_idle_ok and bm.timeline.current_time > t_space0
		and bm.get_battle_cooldown_remaining(&"healing") == maxi(0, expected_cd_end - bm.timeline.current_time),
		"真实按 Space 主动等待推进逻辑时间并精确减少共享冷却"
	)
	# 用一次原 HUD 推进按钮验证按钮未受影响。
	if bm.get_battle_cooldown_remaining(&"healing") > 0 and bm.is_battle_consumable_window_open():
		var t_btn0: int = bm.timeline.current_time
		_click_control(hud.advance_button)
		var btn_idle_ok: bool = await _await_battle_idle(bm, 15000)
		_check(btn_idle_ok and bm.timeline.current_time > t_btn0 and bm.get_battle_cooldown_remaining(&"healing") == maxi(0, expected_cd_end - bm.timeline.current_time), "原 HUD 推进按钮正常推进逻辑时间与冷却")

	var lock_leak := false
	var pre_lock_key_used := false
	for step in 25:
		if bm.get_battle_cooldown_remaining(&"healing") <= 0:
			break
		if not bm.is_battle_consumable_window_open():
			var r_locked_probe = bm.request_battle_consumable_use(_battle_use_req(2))
			if r_locked_probe.success:
				lock_leak = true
			var slots_pre_key: Array = _exp.get_expedition_consumable_snapshot().consumables.slots.duplicate()
			_press_key(KEY_3)
			if _exp.get_expedition_consumable_snapshot().consumables.slots != slots_pre_key:
				pre_lock_key_used = true
		if _combat_hp(bm) < 30.0:
			_set_combat_hp_direct(bm.entity_manager.player_entity, 60.0)
		_press_key(KEY_SPACE)
		await _await_battle_idle(bm, 15000)
	_check(bm.get_battle_cooldown_remaining(&"healing") == 0 and not lock_leak and not pre_lock_key_used, "冷却推进至归零；推进/锁定阶段直接请求与真实按键均不提前使用")

	# 冷却结束后：满血真实按键拒绝不触发新冷却；接近满血真实按键截断；空槽点击拒绝不补位。
	_set_combat_hp_direct(bm.entity_manager.player_entity, 100.0)
	_press_key(KEY_1)
	_check(_combat_hp(bm) == 100.0 and _exp.get_expedition_consumable_snapshot().consumables.slots[0] == SMALL_C and bm.get_battle_cooldown_remaining(&"healing") == 0, "真实按 1 满血拒绝且槽 0 保留、不触发新冷却")
	var t_small_use: int = bm.timeline.current_time
	_set_combat_hp_direct(bm.entity_manager.player_entity, 88.0)
	_press_key(KEY_1)
	_check(is_equal_approx(_combat_hp(bm), 100.0) and _exp.get_expedition_consumable_snapshot().consumables.slots[0] == &"" and bm.get_battle_cooldown_remaining(&"healing") == 20 and bm.timeline.current_time == t_small_use, "真实按 1 在 88 HP 截断恢复 12 到 100、清槽并按当前时间开 20 冷却")
	_click_control(bar.get_node("Slot2"))
	_click_control(bar.get_node("Slot1"))
	_check(is_equal_approx(_combat_hp(bm), 100.0) and _exp.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(MEDIUM_C) == 1 and _slots_equal(_exp.get_expedition_consumable_snapshot().consumables.slots, [&"", &"", LARGE_C, SPECIAL_C]), "连续点击已用/空槽拒绝且不消耗背包备用血针、不刷新冷却")

	# 胜利写回：HP 含战中治疗，槽位与背包与战斗实际剩余一致；快捷栏隐藏；探索立即用药无冷却。
	var expected_win_hp: float = bm.entity_manager.player_entity.attribute_set.get_attribute("hp").computed_value
	var slots_pre_win: Array = _exp.get_expedition_consumable_snapshot().consumables.slots.duplicate()
	var bag_pre_win: Dictionary = _uneq_dict(_exp.get_expedition_consumable_snapshot().consumables)
	if not await _win_current_battle():
		return false
	var exp_after_b1 = _exp.get_expedition_consumable_snapshot()
	_check(
		is_equal_approx(exp_after_b1.current_hp, expected_win_hp) and _slots_equal(exp_after_b1.consumables.slots, slots_pre_win)
		and _uneq_dict(exp_after_b1.consumables) == bag_pre_win and not bar.is_visible_in_tree() and not bm.is_battle_consumable_window_open(),
		"战斗胜利后 HP（含治疗）与剩余槽位/背包精确写回探索且战斗快捷栏隐藏"
	)
	# 恢复探索后验证探索用药不受战斗冷却影响。
	if exp_after_b1.current_hp >= exp_after_b1.max_hp:
		_exp_manager._expedition_player_data.commit_battle_health(80.0)
	var rev_explore: int = _exp.get_expedition_consumable_snapshot().consumables.revision
	var ex_use = _exp.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(MEDIUM_C, rev_explore))
	_check(ex_use.success and ex_use.snapshot.consumables.slots == exp_after_b1.consumables.slots, "战斗结束后探索阶段立即用血针不受上一场战斗冷却影响")

	# 探索 Tab 消耗品分类通过真实 UI 点击把未装备道具补入空槽 0。
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	var menu = _exp_manager.player_menu
	_check(_exp_manager._player_menu_open and menu.visible, "05B-2 战后 Tab 打开探索背包")
	_click_control(menu.get_node("%ConsumableCategoryButton"))
	await process_frame
	var bag_items: Array = _exp.get_expedition_consumable_snapshot().consumables.backpack_unequipped_items
	_check(not bag_items.is_empty(), "战后背包仍有可补充未装备血针")
	if bag_items.is_empty():
		_press_key(KEY_TAB)
		await process_frame
		return false
	var bag_pick_id: StringName = bag_items[0].content_id
	var bag_pick_before: int = bag_items[0].quantity
	_click_control(_find_menu_row(menu, bag_pick_id))
	await process_frame
	_click_control(menu.get_node("%Slot1"))
	await process_frame
	_click_control(menu.get_node("%EquipSlotButton"))
	await process_frame
	var after_equip_snap = _exp.get_expedition_consumable_snapshot().consumables
	_check(after_equip_snap.slots[0] == bag_pick_id and after_equip_snap.get_backpack_unequipped_quantity(bag_pick_id) == bag_pick_before - 1, "探索 Tab 真实点击将未装备血针补入槽 1 并减未装备池")
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	_check(not _exp_manager._player_menu_open and _exp_manager.world_manager.current_state == _world_explore, "Tab 关闭后恢复探索")

	# 第二场真实战斗：冷却重置、新补槽位可点击使用、真实点击手牌出牌推进逻辑时间与冷却。
	var room2 = _find_enemy_room([room1.room_position])
	if room2 == null:
		room2 = room1
	_check(await _enter_real_battle(room2), "05B-2 第二场真实战斗进入 BATTLE")
	_check(bm.get_battle_cooldown_remaining(&"healing") == 0 and bm.is_battle_consumable_window_open() and bar.is_visible_in_tree(), "新一场战斗冷却重置且选牌窗口正常开放")
	_check(_exp.get_expedition_consumable_snapshot().consumables.get_slot_view(0) != null and _exp.get_expedition_consumable_snapshot().consumables.get_slot_view(0).content_id == bag_pick_id, "第二场战斗快捷槽读取到探索补充后的最新配置")
	_check_exp_ops_blocked("05B-2 第二场 BATTLE 拒绝探索消耗品接口")

	_set_combat_hp_direct(bm.entity_manager.player_entity, 50.0)
	await process_frame
	var view0 = _exp.get_expedition_consumable_snapshot().consumables.get_slot_view(0)
	var exp_hp_after_slot0 := minf(_exp.get_expedition_consumable_snapshot().max_hp, 50.0 + float(view0.heal_amount))
	var t_before_s0: int = bm.timeline.current_time
	var discard_before_s0: int = bm.card_manager.discard_pile.size()
	_click_control(bar.get_node("Slot1"))
	_check(
		is_equal_approx(_combat_hp(bm), exp_hp_after_slot0) and _exp.get_expedition_consumable_snapshot().consumables.slots[0] == &""
		and bm.get_battle_cooldown_remaining(&"healing") == int(view0.cooldown_duration) and bm.timeline.current_time == t_before_s0
		and bm.card_manager.discard_pile.size() == discard_before_s0,
		"第二场真实点击槽 1 使用新补血针：精确恢复/清槽/冷却且不计入出牌或弃牌、不推进时间"
	)

	# R02 可控选牌：明确优先选 1004 快砍（time_cost=10 确定大于 0）的 IDLE 卡面，并用正式调试入口备好足够 AP，消除随机牌型偶发；真实点击与全部严格断言不变。
	await _wait_until(func() -> bool: return _hand_visuals_idle(bm), 600, true)
	var picked_card = null
	for child in bm.card_manager.player_hand_deck.get_children():
		if child is CardLogic and child.state == CardLogic.CardState.IDLE and child.runtime_card != null and child.runtime_card.card_id == 1004:
			picked_card = child
			break
	if picked_card == null:
		picked_card = _find_idle_affordable_card_ui(bm)
	_check(picked_card != null, "第二场找到处于 IDLE 的明确目标手牌用于真实点击出牌")
	if picked_card != null:
		var picked_cost: int = maxi(0, int(picked_card.runtime_card.get_resource_cost()))
		bm.set_current_action_points(picked_cost + 1)
		var t_pre_card: int = bm.timeline.current_time
		var expected_time_cost: int = int(picked_card.runtime_card.get_time_cost())
		var cd_end_pre_card: int = int(bm._cooldown_ready_at.get(&"healing", 0))
		var discard_pre_card: int = bm.card_manager.discard_pile.size()
		_click_control(picked_card)
		var card_lock_on_click: bool = not bm.is_battle_consumable_window_open()
		var card_idle_ok: bool = await _await_battle_idle(bm, 15000)
		_check(
			card_lock_on_click and card_idle_ok and expected_time_cost > 0 and bm.timeline.current_time == t_pre_card + expected_time_cost
			and bm.card_manager.discard_pile.size() == discard_pre_card + 1
			and bm.get_battle_cooldown_remaining(&"healing") == maxi(0, cd_end_pre_card - bm.timeline.current_time),
			"真实左键点击手牌出牌：出牌即锁窗口、按卡牌逻辑耗时精确推进、仅 1 张入弃牌堆且冷却按时间减少"
		)

	if not await _win_current_battle():
		return false
	var final_exp = _exp.get_expedition_consumable_snapshot()
	var final_bag: Dictionary = _uneq_dict(final_exp.consumables)
	var final_slots: Array = final_exp.consumables.slots.duplicate()
	var final_total: int = final_exp.consumables.total_carried_count
	await _reset_player_to_initial_room()
	await _move_to_extraction()
	_press_key(KEY_F)
	var reached_base_after_b2: bool = await _wait_scene(BASE_PATH)
	_check(reached_base_after_b2, "05B-2 第二场胜利后真实 F 撤离切回 Base")
	if not reached_base_after_b2:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var cs_b2 = _entry.get_consumable_snapshot()
	_check(
		not _entry.was_expedition_active() and _uneq_dict(cs_b2) == final_bag and _slots_equal(cs_b2.slots, final_slots)
		and cs_b2.total_carried_count == final_total and final_total < 8,
		"成功撤离将战斗实际剩余消耗品与四槽原子写入长期档（已用不恢复、未用全保留）"
	)
	_check(
		cs_b2.get_warehouse_quantity(SMALL_C) == 3 and cs_b2.get_warehouse_quantity(MEDIUM_C) == 2 and cs_b2.get_warehouse_quantity(LARGE_C) == 1 and cs_b2.get_warehouse_quantity(SPECIAL_C) == 0
		and _slots_equal(_saved_module().get("quick_slots", []), final_slots) and _reload() and _slots_equal(_entry.get_consumable_snapshot().slots, final_slots) and _uneq_dict(_entry.get_consumable_snapshot()) == final_bag,
		"撤离不影响仓库消耗品且 v3 存档写盘后重载保持一致"
	)

	# 真实败北段：战中用血针治疗后死亡，不复活且沿用 05B-1 清空随身消耗品规则。
	_check(_seed_exp_consumables({SMALL_C: 4, MEDIUM_C: 3}, {SMALL_C: 2}, [SMALL_C, MEDIUM_C, &"", &""]), "05B-2 死亡段重新预置消耗品")
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	var room_d = _find_enemy_room([])
	_check(room_d != null and await _enter_real_battle(room_d), "05B-2 死亡测试战斗进入 BATTLE")
	bm = _exp_manager.battle_manager
	bar = bm.combat_hud.quick_slot_bar
	_set_combat_hp_direct(bm.entity_manager.player_entity, 50.0)
	_press_key(KEY_1)
	_check(is_equal_approx(_combat_hp(bm), 65.0) and _exp.get_expedition_consumable_snapshot().consumables.slots[0] == &"", "死亡测试：战中按 1 血针恢复 50→65 并清槽")
	if not await _lose_current_battle():
		return false
	_check(not bar.is_visible_in_tree() and bm.get_battle_cooldown_remaining(&"healing") == 0 and not bm.is_battle_consumable_window_open(), "死亡后立即清除冷却并隐藏快捷栏、关闭用药窗口")
	_click_control(_exp_manager.result_ui.get("restart_button"))
	var reached_base_death: bool = await _wait_scene(BASE_PATH)
	_check(reached_base_death, "死亡确认按钮真实点击后完成损失提交并切回 Base")
	if not reached_base_death:
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var cs_dead = _entry.get_consumable_snapshot()
	_check(
		not _entry.was_expedition_active() and cs_dead.total_carried_count == 0 and cs_dead.backpack_unequipped_items.is_empty()
		and _slots_equal(cs_dead.slots, [&"", &"", &"", &""]),
		"死亡后沿用 05B-1 规则清空背包未装备与四槽（战中已用不恢复）且保留 active=false"
	)
	_check(cs_dead.get_warehouse_quantity(SMALL_C) == 4 and cs_dead.get_warehouse_quantity(MEDIUM_C) == 3 and _reload() and _entry.get_consumable_snapshot().total_carried_count == 0, "死亡清空只针对随身消耗品、仓库血针不变且重载一致")
	return _failures == 0


# 05C 场景：远征拾取 → 储物箱转存 → 撤离入库 → 基地分解 → 医疗台制作入仓 → 仓库取出 → Tab 装备
# → 再读档 → 再次出征 → 真实战斗使用新制血针治疗与冷却 → 胜利与撤离写回核对（验收 24）。
func _scenario_medical_station_loop() -> bool:
	_note("05C 全链路：带回、分解、医疗台制作、取出装备、再次出征与战斗治疗")
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "05C 全链路从有效 Base 开始")
		return false
	var linen_loot := &"core:loot/linen_roll"
	var large_def = _catalog.get_consumable(LARGE_C)
	var large_heal: int = large_def.get_heal_amount()
	var large_cd: int = large_def.get_cooldown_duration()

	# 1) 清零长期资产基线但保留武器与初始承重配置，材料将完全来自本次真实分解。
	var candidate: Profile = _player._module.current.clone()
	candidate.warehouse_loot.clear()
	candidate.materials.clear()
	candidate.warehouse_consumables.clear()
	candidate.backpack_consumables.clear()
	candidate.quick_slots = [&"", &"", &"", &""]
	candidate.soul = 7
	candidate.prototype_gold = 13
	candidate.expedition_was_active = false
	_check(_player._commit(candidate), "05C 写入干净隔离基线（材料/血针/战利品归零，魂 7 黄金 13）")
	_check(_entry.get_expedition_block_reason().is_empty(), "基线仓库无超重可正常出征")

	# 2) 第一次远征：真实入口出征，F 拾取背包/布卷/烛台共 1450g，储物箱整批转存并真实 F 撤离。
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	for loot_id in [BACKPACK, linen_loot, CANDLESTICK]:
		if not await _pick_loot(loot_id):
			return false
	_check(_carried()["weight_grams"] == 1450 and _carried()["instances"].size() == 3, "三件战利品随身共 1450 g（不超过 2000 g 随身限）")
	var spanel = await _open_storage_panel()
	if spanel == null:
		return false
	spanel.get_node("%DepositAll").pressed.emit()
	await process_frame
	await process_frame
	var box_snap := _storage_box()
	_check(box_snap["weight_grams"] == 1450 and box_snap["quantities"].get(BACKPACK, 0) == 1 and box_snap["quantities"].get(linen_loot, 0) == 1 and box_snap["quantities"].get(CANDLESTICK, 0) == 1 and _carried()["instances"].is_empty(), "真实点击全部转存后三件战利品全部进入储物箱")
	await _close_storage_panel(spanel)
	var world = _exp_manager.world_manager
	await _move_to_extraction()
	var ex_fac = world.get_current_extraction_facility()
	_check(ex_fac != null and world.get_active_interaction_target() == ex_fac, "撤离设施成为当前 F 目标")
	_press_key(KEY_F)
	if not await _wait_scene(BASE_PATH):
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	_check(_base != null and _base_controls_restored(), "首次成功撤离切回 Base 并恢复探索控制")

	var ws1 = _warehouse()
	_check(ws1.items.size() == 3 and _item_count(ws1, BACKPACK) == 1 and _item_count(ws1, linen_loot) == 1 and _item_count(ws1, CANDLESTICK) == 1 and ws1.total_weight_grams == 1450 and ws1.overweight_grams == 0, "箱内三件战利品精确入库共 1450 g 且未超重")
	_check(_material_map(ws1) == {WOOD: 0, IRON: 0, STEEL: 0, LEATHER: 0, CLOTH: 0} and ws1.soul == 7 and _gold() == 13, "撤离入库只入完整战利品，材料/魂/黄金未变")

	# 3) 真实基地分解台 UI 分解三件战利品，产出布 10、铁 3、皮 3。
	var ui = _base.get("base_ui")
	await _move_base_player_to(_base.get("dismantle_area"))
	_press_key(KEY_F)
	var wpanel = ui.get_node("%WarehousePanel")
	_check(_base.get("_modal") == _base_script.Modal.DISMANTLE and wpanel.visible, "真实 F 打开分解台面板")
	wpanel._set_quantity(BACKPACK, 1)
	wpanel._set_quantity(linen_loot, 1)
	wpanel._set_quantity(CANDLESTICK, 1)
	_check(not wpanel.get_node("%SubmitButton").disabled, "三件战利品分解预览有效可提交")
	wpanel.get_node("%SubmitButton").pressed.emit()
	await process_frame
	await process_frame
	var ws2 = _warehouse()
	_check(ws2.items.is_empty() and ws2.total_weight_grams == 0, "分解后仓库战利品清空并释放全部克重")
	_check(_material_map(ws2) == {WOOD: 0, IRON: 3, STEEL: 0, LEATHER: 3, CLOTH: 10} and ws2.soul == 7 and _gold() == 13, "分解精确入账布 10、铁 3、皮 3，魂与黄金不变")
	_press_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _base_controls_restored(), "Esc 关闭分解台恢复探索控制")

	# 4) 真实医疗台 F 打开、核对四档可制状态、点击大型血针行与制作按钮入仓。
	var med_area: Area3D = _base.get_node("Facility/MedicalStation/InteractionArea")
	await _move_base_player_to(med_area)
	_check(ui.get_node("Prompt").visible and String(ui.get_node("Prompt/Action").text).contains("使用医疗台"), "医疗台真实 F 提示出现")
	_press_key(KEY_F)
	await process_frame
	await process_frame
	var med_panel: Control = ui.get_node("%MedicalStationPanel")
	_check(_base.get("_modal") == _base_script.Modal.MEDICAL_STATION and med_panel.visible, "真实 F 打开基地医疗台面板")
	var small_row := _med_panel_row(med_panel, SMALL_C)
	var medium_row := _med_panel_row(med_panel, MEDIUM_C)
	var large_row := _med_panel_row(med_panel, LARGE_C)
	var special_row := _med_panel_row(med_panel, SPECIAL_C)
	_check(
		small_row != null and String(small_row.get_node("Margin/Content/Stats/MaxLabel").text) == "最多 3"
		and String(medium_row.get_node("Margin/Content/Stats/MaxLabel").text) == "最多 1"
		and String(large_row.get_node("Margin/Content/Stats/MaxLabel").text) == "最多 1"
		and String(special_row.get_node("Margin/Content/Stats/MaxLabel").text).contains("材料不足"),
		"医疗台按真实分解所得材料计算四档可制状态：小 3 / 中 1 / 大 1 / 特不足"
	)
	large_row.pressed.emit()
	await process_frame
	med_panel.get_node("%MaxButton").pressed.emit()
	await process_frame
	_check(med_panel.get("_selected_id") == LARGE_C and int(med_panel.get("_quantity")) == 1 and not med_panel.get_node("%CraftButton").disabled, "选中大型血针且最大数量按钮给出 1 支可制")
	med_panel.get_node("%CraftButton").pressed.emit()
	await process_frame
	await process_frame
	_check(_entry.get_consumable_snapshot().get_warehouse_quantity(LARGE_C) == 1, "大型血针制作 1 支直接进入仓库消耗品")
	_check(_material_map(_warehouse()) == {WOOD: 0, IRON: 0, STEEL: 0, LEATHER: 1, CLOTH: 4} and _warehouse().soul == 7 and _gold() == 13, "制作大型血针精确消耗布 6 铁 3 皮 2（余布 4 铁 0 皮 1）且不耗魂")
	_check(_entry.get_consumable_snapshot().total_carried_count == 0 and med_panel.get("_selected_id") == LARGE_C, "制作不直接进背包或四槽，且保留当前选中配方")
	_check(String(med_panel.get_node("%FeedbackLabel").text).contains("已存入基地仓库") and String(ui.get_node("%MaterialBalances").text).contains("布料 4"), "面板与顶部材料栏同步显示入仓结果与材料变化")
	_press_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _base_controls_restored() and _base.get("player_visual").head.is_active, "医疗台 Esc 关闭恢复移动、视角与鼠标")

	# 5) 仓库消耗品页点击“取 1”取出新制血针，Tab 背包点击装备到槽 1。
	await _move_base_player_to(_base.get("warehouse_area"))
	_press_key(KEY_F)
	await process_frame
	await process_frame
	var wview: Control = ui.get_node("%WarehousePanel")
	wview.get_node("%ConsumableCategoryButton").pressed.emit()
	await process_frame
	await process_frame
	var w_large_row := _find_wh_consumable_row(wview.get_node("%ItemsBox"), LARGE_C)
	_check(w_large_row != null, "仓库消耗品分类显示刚制作的大型血针")
	if w_large_row != null:
		w_large_row.get_node("Margin/RowLine/Controls/QuickButton").pressed.emit()
		await process_frame
		await process_frame
	_check(_entry.get_consumable_snapshot().get_warehouse_quantity(LARGE_C) == 0 and _entry.get_consumable_snapshot().get_backpack_unequipped_quantity(LARGE_C) == 1, "经现有仓库 UI 取出新制大型血针到背包未装备池")
	_press_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _base_controls_restored(), "关闭仓库恢复探索控制")

	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	var menu = ui.get_node("%PlayerMenu")
	_check(_base.get("_modal") == _base_script.Modal.PLAYER_MENU and menu.visible, "Tab 打开基地背包装备菜单")
	var menu_row := _find_menu_row(menu, LARGE_C)
	if menu_row != null:
		_click_control(menu_row)
		await process_frame
	_click_control(menu.get_node("%Slot1"))
	await process_frame
	_click_control(menu.get_node("%EquipSlotButton"))
	await process_frame
	_check(_entry.get_consumable_snapshot().slots[0] == LARGE_C and _entry.get_consumable_snapshot().total_carried_count == 1, "新制大型血针装备到快捷槽 1")
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _base_controls_restored(), "Tab 关闭菜单恢复探索控制")

	# 6) 再读档确认入档持久化与未使用仓库血针不变，再经真实入口第二次出征。
	_check(_reload(), "再次出征前从磁盘重读隔离档")
	_check(_entry.get_consumable_snapshot().slots[0] == LARGE_C and _material_map(_warehouse()).get(CLOTH, -1) == 4 and _warehouse().soul == 7, "重读后槽 1 血针、余料与魂持久一致")
	_check(_entry.get_base_craft_snapshot().get_recipe(LARGE_C).warehouse_quantity == 0 and _entry.get_base_craft_snapshot().recipes.size() == 4, "Entry 制作快照随库存同步显示大型血针库存为 0 且四档可查")
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		return false
	_check(_exp.get_expedition_consumable_snapshot().consumables.slots[0] == LARGE_C, "再次出征将新制大型血针带入远征槽 1")

	# 7) 真实战斗选牌窗口点击战斗快捷栏 Slot1：恢复 50（40→90）、清槽、60 逻辑冷却且不推进时间。
	var bm = _exp_manager.battle_manager
	var room = _find_enemy_room([])
	_check(room != null and await _enter_real_battle(room), "第二次远征进入真实战斗 BATTLE")
	_check(bm.is_battle_consumable_window_open() and bm.combat_hud.quick_slot_bar.is_visible_in_tree(), "战斗用药窗口开放且快捷栏可见")
	_set_combat_hp_direct(bm.entity_manager.player_entity, 40.0)
	await process_frame
	_check(is_equal_approx(_combat_hp(bm), 40.0), "治疗前战斗 HP 置为 40")
	var t_before_heal: int = bm.timeline.current_time
	_click_control(bm.combat_hud.quick_slot_bar.get_node("Slot1"))
	await process_frame
	_check(
		is_equal_approx(_combat_hp(bm), 40.0 + float(large_heal)) and String(bm.combat_hud.player_hp_label.text) == "90/100"
		and bm.timeline.current_time == t_before_heal,
		"使用新制大型血针战斗 HP 40→90 且不推进逻辑时间"
	)
	_check(
		_exp.get_expedition_consumable_snapshot().consumables.slots[0] == &""
		and bm.get_battle_cooldown_remaining(&"healing") == large_cd,
		"使用大型血针后槽 1 清空且共享冷却等于定义冷却时长"
	)
	if not await _win_current_battle():
		return false
	_check(is_equal_approx(_exp.get_expedition_consumable_snapshot().current_hp, 40.0 + float(large_heal)), "胜利结算将含战斗治疗的 HP 写回远征当前生命")
	await _reset_player_to_initial_room()
	await _move_to_extraction()
	_press_key(KEY_F)
	if not await _wait_scene(BASE_PATH):
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	_check(_base != null and _base_controls_restored() and not _entry.was_expedition_active(), "第二次远征胜利后真实撤离返回 Base")
	_check(_entry.get_consumable_snapshot().total_carried_count == 0 and _entry.get_consumable_snapshot().get_warehouse_quantity(LARGE_C) == 0 and _warehouse().soul == 7 and _gold() == 13, "已制作并使用的血针不回填仓库，最终携带清零且魂与黄金始终未变")
	_med_loop_completed = true
	return _failures == 0


func _med_panel_row(panel: Control, id: StringName) -> Button:
	if panel == null:
		return null
	for child in panel.get_node("%RecipeList").get_children():
		if child is Button and child.has_meta("consumable_id") and StringName(child.get_meta("consumable_id")) == id:
			return child as Button
	return null


func _find_wh_consumable_row(container: Node, id: StringName) -> Control:
	if container == null:
		return null
	for child in container.get_children():
		if child.has_meta("consumable_id") and StringName(child.get_meta("consumable_id")) == id:
			return child as Control
	return null


# ---------------------------------------------------------------------------
# 05D 远征医疗设施与补给专项：纯计算/模型/Entry、免费补给、批量制作、UI 模态、战斗与结算联动。
# ---------------------------------------------------------------------------

const MED_SMALL := &"core:consumable/small_syringe"
const MED_MEDIUM := &"core:consumable/medium_syringe"
const MED_LARGE := &"core:consumable/large_syringe"
const MED_SPECIAL := &"core:consumable/special_syringe"


# 从正式 ContentCatalog 读取远征配方副本（测试不硬编码单价用于交易构造，只读取权威目录）。
func _med_official_recipes() -> Dictionary:
	var recipes := {}
	for id: StringName in _catalog.get_expedition_recipe_ids():
		recipes[StringName(id)] = int(_catalog.get_expedition_soul_cost(StringName(id)))
	return recipes


func _med_official_defs() -> Dictionary:
	var defs := {}
	for id: StringName in _catalog.get_consumable_ids():
		defs[StringName(id)] = _catalog.get_consumable(StringName(id))
	return defs


# 构造已初始化的独立纯 ExpeditionPlayerData（默认注入正式配方与定义）。
func _make_pure_med_epd(soul: int, hp_now: float, bag: Dictionary, slots: Array, custom_recipes: Variant = "default") -> Variant:
	var epd_script: GDScript = load("res://Scripts/RefCounted/ExpeditionPlayerData.gd") as GDScript
	var epd = epd_script.new()
	var weapon: WeaponInstance = _player.get_weapon_snapshot()
	var is_default: bool = custom_recipes is String and String(custom_recipes) == "default"
	var rec: Variant = _med_official_recipes() if is_default else custom_recipes
	var ok: bool = epd.initialize_from_weapon(
		weapon, soul, Callable(root.get_node("AllCardData"), "get_card_pool"),
		100.0, hp_now, _loot_defs, 2000, 5000, _med_official_defs(), bag, slots, rec
	)
	_check(ok, "纯模型远征玩家数据初始化成功（bag=%s，soul=%d）" % [str(bag), soul])
	return epd if ok else null


# 设置运行中远征钱包余额（通过钱包正式收入/支出方法，不触碰长期存档）。
func _set_runtime_med_soul(target: int) -> void:
	if not is_instance_valid(_exp_manager):
		return
	var cur: int = int(_exp_manager.get_soul_balance())
	if cur < target:
		_exp_manager.add_soul(target - cur)
	elif cur > target:
		_exp_manager.try_spend_soul(cur - target)


# 纯计算器 apply_add_carried 与纯 ExpeditionPlayerData 交易/容量/溢出/重入测试（不依赖场景切换）。
func _test_05d_calculator_and_pure_model() -> void:
	_note("05D 纯计算：apply_add_carried、配方预览、原子制作与免费领取边界")
	var calc: Variant = ConsumableCalcScript.new(_med_official_defs())
	var s1: Dictionary[StringName, int] = {}
	var sl1: Array[StringName] = [&"", &"", &"", &""]
	_check(calc.apply_add_carried(s1, sl1, SMALL_C, 2) == "" and s1.get(SMALL_C, 0) == 2 and sl1 == [&"", &"", &"", &""], "apply_add_carried 空包新增 2 件入未装备池且不动四槽")

	# 4 槽全装备 + 未装备 3 = 7，最多再装 1 件
	var s2: Dictionary[StringName, int] = {SMALL_C: 3}
	var sl2: Array[StringName] = [SMALL_C, MEDIUM_C, LARGE_C, SMALL_C]
	_check(calc.apply_add_carried(s2, sl2, MEDIUM_C, 1) == "" and s2.get(MEDIUM_C, 0) == 1, "apply_add_carried 混合计数 7/8 时允许再装 1 件")
	var bag2_before := s2.duplicate()
	var slots2_before := sl2.duplicate()
	_check(calc.apply_add_carried(s2, sl2, SMALL_C, 1) != "" and s2 == bag2_before and sl2 == slots2_before, "apply_add_carried 8/8 满容量拒绝且容器零变化")
	s2.erase(MEDIUM_C) # 回到 7/8
	var s2b: Dictionary[StringName, int] = s2.duplicate()
	_check(calc.apply_add_carried(s2, sl2, SMALL_C, 2) != "" and s2 == s2b, "apply_add_carried 剩 1 容量请求 2 件整批拒绝不部分添加")
	s2 = s2b

	# 非法 ID / 非法数量 / 异常容器原状态不变
	for bad_id: Variant in [&"core:consumable/nope", &"core:loot/iron_bound_shield", 123, "", null, &""]:
		var b0: Dictionary[StringName, int] = {SMALL_C: 1}
		var sl0: Array[StringName] = [SMALL_C, &"", &"", &""]
		_check(calc.apply_add_carried(b0, sl0, bad_id, 1) != "" and b0 == {SMALL_C: 1} and sl0 == [SMALL_C, &"", &"", &""], "apply_add_carried 拒绝非法 ID %s 且零写入" % str(bad_id))
	for bad_qty: Variant in [0, -1, -50, 1.5, 2.0, "2", true, null, 9223372036854775807]:
		var b0: Dictionary[StringName, int] = {SMALL_C: 1}
		var sl0: Array[StringName] = [&"", &"", &"", &""]
		_check(calc.apply_add_carried(b0, sl0, SMALL_C, bad_qty) != "" and b0 == {SMALL_C: 1}, "apply_add_carried 拒绝非法数量 %s 且零写入" % str(bad_qty))
	var bad_bag: Dictionary[StringName, int] = {SMALL_C: 8}
	var bad_slots: Array[StringName] = [SMALL_C, &"", &"", &""] # 合计 9 超上限的异常输入
	_check(calc.apply_add_carried(bad_bag, bad_slots, SMALL_C, 1) != "" and bad_bag == {SMALL_C: 8}, "apply_add_carried 拒绝已违规的容器且不改原容器")
	var short_slots: Array[StringName] = [&"", &""]
	_check(calc.apply_add_carried(bad_bag, short_slots, SMALL_C, 1) != "", "apply_add_carried 拒绝非四槽容器")

	# 正式配方与目录约束核对
	_check(_catalog.get_expedition_recipe_ids().size() == 3 and _catalog.has_expedition_recipe(SMALL_C) and _catalog.has_expedition_recipe(MEDIUM_C) and _catalog.has_expedition_recipe(LARGE_C), "正式远征配方恰有前三档血针")
	_check(not _catalog.has_expedition_recipe(SPECIAL_C) and _catalog.get_expedition_soul_cost(SPECIAL_C) == -1, "特制血针不在远征配方目录中且查询费用为 -1")
	_check(int(_catalog.get_expedition_soul_cost(SMALL_C)) == 2 and int(_catalog.get_expedition_soul_cost(MEDIUM_C)) == 5 and int(_catalog.get_expedition_soul_cost(LARGE_C)) == 9, "正式远征单价为小 2 / 中 5 / 大 9")

	# 负责人指定算例：魂 14、携带 5/8 -> 小 max 3、中 max 2、大 max 1
	var epd = _make_pure_med_epd(14, 60.0, {SMALL_C: 3, MEDIUM_C: 2}, [&"", &"", &"", &""])
	_check(epd != null, "算例模型非空")
	if epd != null:
		var p_small = epd.preview_medical_craft(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, epd.get_consumable_revision()))
		var p_med = epd.preview_medical_craft(ExpConsumableContracts.MedicalCraftRequest.new(MEDIUM_C, 1, epd.get_consumable_revision()))
		var p_large = epd.preview_medical_craft(ExpConsumableContracts.MedicalCraftRequest.new(LARGE_C, 1, epd.get_consumable_revision()))
		_check(p_small.max_craftable == 3 and p_small.unit_soul_cost == 2, "魂14/携带5/8 小型最大可制作 3")
		_check(p_med.max_craftable == 2 and p_med.unit_soul_cost == 5, "魂14/携带5/8 中型最大可制作 2")
		_check(p_large.max_craftable == 1 and p_large.unit_soul_cost == 9, "魂14/携带5/8 大型最大可制作 1")

	# 重新用干净实例跑完整制作矩阵（不共享上面 preview 之外的任何状态）
	epd = _make_pure_med_epd(14, 60.0, {MEDIUM_C: 1}, [SMALL_C, LARGE_C, &"", &""]) # 携带 3（1 未装备 + 2 槽内）
	if epd == null:
		return
	var rev0: int = epd.get_consumable_revision()
	var slots0: Array = epd.get_quick_slots_snapshot()
	var hp0: float = epd.get_current_hp()
	# 单件小型制作：扣 2 魂、未装备 +1、槽位与 HP 不变、revision +1
	var err: String = epd.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, rev0))
	_check(err == "" and epd.get_wallet().get_soul_balance() == 12 and epd.get_backpack_consumables_snapshot().get(SMALL_C, 0) == 1 and epd.get_consumable_revision() == rev0 + 1, "小型单件制作成功：扣 2 魂、未装备 +1、revision +1")
	_check(epd.get_quick_slots_snapshot() == slots0 and is_equal_approx(epd.get_current_hp(), hp0), "小型制作后四槽原样保留且不自动使用/治疗")
	# 单件中型 5 魂、单件大型 9 魂（分开精确核对扣费）
	var epd_m = _make_pure_med_epd(5, 50.0, {}, [&"", &"", &"", &""])
	_check(epd_m != null and epd_m.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(MEDIUM_C, 1, 0)) == "" and epd_m.get_wallet().get_soul_balance() == 0 and epd_m.get_backpack_consumables_snapshot().get(MEDIUM_C, 0) == 1, "中型单件恰好扣 5 魂至 0 余额且入未装备池")
	var epd_l = _make_pure_med_epd(9, 50.0, {}, [&"", &"", &"", &""])
	_check(epd_l != null and epd_l.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(LARGE_C, 1, 0)) == "" and epd_l.get_wallet().get_soul_balance() == 0 and epd_l.get_backpack_consumables_snapshot().get(LARGE_C, 0) == 1, "大型单件恰好扣 9 魂至 0 余额且入未装备池")

	# 批量制作恰好用完魂 & 恰好填满背包
	var epd_batch = _make_pure_med_epd(20, 80.0, {SMALL_C: 4}, [&"", &"", &"", &""]) # 携带 4，剩 4 容量，20 魂最多买 4 中（20 魂）或 4 小（8 魂）
	if epd_batch != null:
		_check(epd_batch.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(MEDIUM_C, 4, epd_batch.get_consumable_revision())) == "", "批量制作 4 支中型血针成功")
		_check(epd_batch.get_wallet().get_soul_balance() == 0 and epd_batch.get_backpack_consumables_snapshot().get(MEDIUM_C, 0) == 4 and epd_batch.build_consumable_snapshot().total_carried_count == 8, "批量 4 支中型恰好扣 20 魂且恰好填满 8/8 背包")
	# 批量部分不足不自动减量：魂 14 携带 5，请求中型 3 支（需 15 魂）整批失败不降为 2 支
	var epd_no_down = _make_pure_med_epd(14, 100.0, {SMALL_C: 5}, [&"", &"", &"", &""])
	if epd_no_down != null:
		var b_before: Dictionary = epd_no_down.get_backpack_consumables_snapshot()
		var r_before: int = epd_no_down.get_consumable_revision()
		var r_soul: String = epd_no_down.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(MEDIUM_C, 3, r_before))
		_check(r_soul != "" and r_soul.contains("魂不足") and epd_no_down.get_wallet().get_soul_balance() == 14 and epd_no_down.get_backpack_consumables_snapshot() == b_before and epd_no_down.get_consumable_revision() == r_before, "魂不足批量 3 支（需 15 有 14）整批拒绝不自动减量且零变更")
		# 背包满拒绝：4 槽全装备 + 4 未装备 = 8
		var epd_full = _make_pure_med_epd(50, 100.0, {SMALL_C: 4}, [SMALL_C, MEDIUM_C, LARGE_C, SMALL_C])
		if epd_full != null:
			var fb: Dictionary = epd_full.get_backpack_consumables_snapshot()
			var fslots: Array = epd_full.get_quick_slots_snapshot()
			var ferr: String = epd_full.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, epd_full.get_consumable_revision()))
			_check(ferr != "" and ferr.contains("随身消耗品已满") and epd_full.get_wallet().get_soul_balance() == 50 and epd_full.get_backpack_consumables_snapshot() == fb and epd_full.get_quick_slots_snapshot() == fslots, "四槽全满+未装备满 8/8 时制作拒绝且不扣魂、不改槽")

	# 特制血针 / 未知 ID / 非法 ID / 非法数量 / 非法请求对象类型 / 过期版本 / 重复请求
	var epd_inv = _make_pure_med_epd(50, 70.0, {SMALL_C: 1}, [&"", &"", &"", &""])
	if epd_inv != null:
		var base_bag: Dictionary = epd_inv.get_backpack_consumables_snapshot()
		var base_rev: int = epd_inv.get_consumable_revision()
		var bad_ids: Array = [SPECIAL_C, &"core:consumable/unknown", SHIELD, WOOD, 123, "", &"", null, true, 2.5]
		var all_bad_rejected := true
		for bid in bad_ids:
			var e1: String = epd_inv.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(bid, 1, base_rev))
			if e1 == "":
				all_bad_rejected = false
		_check(all_bad_rejected and epd_inv.get_wallet().get_soul_balance() == 50 and epd_inv.get_backpack_consumables_snapshot() == base_bag and epd_inv.get_consumable_revision() == base_rev, "特制/未知/战利品/材料/错类型 ID 制作全部拒绝且库存魂不变")
		var bad_qs: Array = [0, -1, -999, 1.5, 2.0, "1", "2", true, false, null, 9223372036854775807, 9007199254740992]
		all_bad_rejected = true
		for bq in bad_qs:
			var e2: String = epd_inv.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, bq, base_rev))
			if e2 == "":
				all_bad_rejected = false
		_check(all_bad_rejected and epd_inv.get_wallet().get_soul_balance() == 50 and epd_inv.get_backpack_consumables_snapshot() == base_bag, "数量 0/负/浮点/字符串/布尔/null/超上限制作全部拒绝")
		for bad_req in [null, 5, "request", {}, [1], RefCounted.new()]:
			var er: String = epd_inv.craft_medical_consumable(bad_req)
			_check(er != "", "非法请求对象类型 %s 被安全拒绝而不抛脚本错误" % str(bad_req))
			_check(epd_inv.preview_medical_craft(bad_req).can_craft == false and epd_inv.preview_medical_craft(bad_req).error != "", "非法请求对象预览返回 can_craft=false 与原因")
		for bad_rev in [base_rev - 1, base_rev + 1, "0", 1.0, null]:
			var eb: String = epd_inv.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, bad_rev))
			_check(eb != "" and (eb.contains("请求过期") or eb.contains("当前数据已变化")), "过期/非整数 expected_revision %s 制作拒绝" % str(bad_rev))
		_check(epd_inv.get_backpack_consumables_snapshot() == base_bag and epd_inv.get_consumable_revision() == base_rev, "全部非法与过期请求后库存与 revision 完全不变")
		# 重复请求：首次成功推进 revision，同一请求对象第二次提交失败
		var dup_req = ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 2, base_rev)
		var first_e: String = epd_inv.craft_medical_consumable(dup_req)
		var second_e: String = epd_inv.craft_medical_consumable(dup_req)
		_check(first_e == "" and second_e != "" and epd_inv.get_wallet().get_soul_balance() == 46 and epd_inv.get_backpack_consumables_snapshot().get(SMALL_C, 0) == 3, "同一请求对象重放第二次被 revision 拒绝、只扣一次魂只入一次货")

	# 单价异常与溢出（通过运行时注入副本注入异常，验证事务内复核）
	var epd_cost = _make_pure_med_epd(9223372036854775807, 100.0, {}, [&"", &"", &"", &""])
	if epd_cost != null:
		for bad_cost in [0, -5, 1.5, "2", null, 9223372036854775807]:
			epd_cost._medical_recipes[SMALL_C] = bad_cost
			var ec: String = epd_cost.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, epd_cost.get_consumable_revision()))
			_check(ec != "", "运行时单价异常 %s 被拒绝" % str(bad_cost))
		# 单价 MAX_COUNT * qty 2 -> int64 乘法溢出保护
		epd_cost._medical_recipes[SMALL_C] = 9007199254740991
		var ov_prev = epd_cost.preview_medical_craft(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 2000000000000000, epd_cost.get_consumable_revision()))
		_check(not ov_prev.can_craft and ov_prev.total_soul_cost == -1, "超大数量×单价导致费用溢出时预览拦截且 total_soul_cost=-1")
		epd_cost._medical_recipes.erase(SMALL_C)
		_check(epd_cost.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, epd_cost.get_consumable_revision())) != "", "配方被移除后制作明确拒绝（无默认费用）")

	# 同步信号回调一致性与重入保护：balance_changed 回调内观察背包/revision/余额已是最终态，且重入 craft 被拒
	var epd_re = _make_pure_med_epd(20, 65.0, {}, [&"", &"", &"", &""])
	if epd_re != null:
		var observed: Array = []
		var reenter_err := [""]
		var wallet: Variant = epd_re.get_wallet()
		var cb := func(new_balance: int) -> void:
			observed.append({
				"balance": new_balance, "wallet_now": epd_re.get_wallet().get_soul_balance(),
				"bag_small": epd_re.get_backpack_consumables_snapshot().get(SMALL_C, 0),
				"rev": epd_re.get_consumable_revision(),
			})
			reenter_err[0] = epd_re.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, epd_re.get_consumable_revision()))
		wallet.balance_changed.connect(cb)
		var main_err: String = epd_re.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 3, epd_re.get_consumable_revision()))
		wallet.balance_changed.disconnect(cb)
		_check(main_err == "" and observed.size() == 1, "付费制作仅触发一次钱包余额通知")
		if observed.size() == 1:
			var row_o: Dictionary = observed[0]
			_check(int(row_o["balance"]) == 14 and int(row_o["wallet_now"]) == 14 and int(row_o["bag_small"]) == 3 and int(row_o["rev"]) == 1, "balance_changed 同步回调中观察到余额、背包、revision 均已是提交后完整状态（无半完成态）")
		_check(reenter_err[0] != "" and epd_re.get_wallet().get_soul_balance() == 14 and epd_re.get_backpack_consumables_snapshot().get(SMALL_C, 0) == 3 and epd_re.get_consumable_revision() == 1, "balance_changed 回调内重入制作被交易锁拒绝且未二次扣费")

	# 纯模型免费领取：入未装备、不扣魂、不装备、不治 HP、满包拒绝保留
	var epd_rc = _make_pure_med_epd(14, 40.0, {SMALL_C: 2}, [SMALL_C, MEDIUM_C, &"", &""]) # 携带 4
	if epd_rc != null:
		var rc_rev: int = epd_rc.get_consumable_revision()
		var rc_slots: Array = epd_rc.get_quick_slots_snapshot()
		_check(epd_rc.receive_medical_supply(SMALL_C, rc_rev) == "" and epd_rc.get_backpack_consumables_snapshot().get(SMALL_C, 0) == 3, "receive_medical_supply 成功向未装备池 +1 小型血针")
		_check(epd_rc.get_wallet().get_soul_balance() == 14 and is_equal_approx(epd_rc.get_current_hp(), 40.0) and epd_rc.get_quick_slots_snapshot() == rc_slots and epd_rc.get_consumable_revision() == rc_rev + 1, "免费领取不扣魂、不恢复 HP、不自动装备四槽且 revision 递增")
		_check(epd_rc.receive_medical_supply(SMALL_C, rc_rev) != "" and epd_rc.get_backpack_consumables_snapshot().get(SMALL_C, 0) == 3, "领取后使用旧 revision 重放被拒")
		# 满包领取拒绝：填到 8 件
		epd_rc = _make_pure_med_epd(14, 40.0, {SMALL_C: 3, MEDIUM_C: 1}, [SMALL_C, MEDIUM_C, LARGE_C, SMALL_C]) # 4 + 4 = 8
		if epd_rc != null:
			var fb0: Dictionary = epd_rc.get_backpack_consumables_snapshot()
			var frv: int = epd_rc.get_consumable_revision()
			var ferr2: String = epd_rc.receive_medical_supply(MEDIUM_C, frv)
			_check(ferr2 != "" and ferr2.contains("随身消耗品已满") and epd_rc.get_backpack_consumables_snapshot() == fb0 and epd_rc.get_consumable_revision() == frv and epd_rc.get_wallet().get_soul_balance() == 14, "满包免费领取失败且背包、revision、魂全部不变")
		# 非法补给 ID 拒绝
		var frv_clean: int = epd_rc.get_consumable_revision()
		_check(epd_rc.receive_medical_supply(SHIELD, frv_clean) != "" and epd_rc.receive_medical_supply(null, frv_clean) != "" and epd_rc.receive_medical_supply(123, frv_clean) != "", "免费领取拒绝战利品/空/非字符串非法道具 ID")

	# 配方副本隔离与清理：修改注入字典或外部改结果快照不影响内部；clear 后配方清空；再初始化无残留
	var external_rec := {SMALL_C: 2}
	var epd_iso = _make_pure_med_epd(10, 50.0, {}, [&"", &"", &"", &""], external_rec)
	if epd_iso != null:
		external_rec[SMALL_C] = 999
		_check(epd_iso.preview_medical_craft(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, 0)).unit_soul_cost == 2, "注入配方字典被外部修改不影响内部独立副本")
		var snap_a = epd_iso.build_medical_snapshot(true, "", 1)
		snap_a.recipes[0].unit_soul_cost = 888
		snap_a.recipes.clear()
		var snap_b = epd_iso.build_medical_snapshot(true, "", 2)
		_check(snap_b.recipes.size() == 1 and snap_b.get_recipe(SMALL_C) != null and snap_b.get_recipe(SMALL_C).unit_soul_cost == 2, "修改返回快照配方数组或元素不影响下一次快照（每次新建视图）")
		epd_iso.clear()
		_check(epd_iso._medical_recipes.is_empty() and epd_iso.get_wallet() == null and epd_iso.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, 0)) != "", "EPD.clear 清空配方副本与钱包并拒绝后续交易")
		# 失败初始化不残留旧配方：再次初始化传入非法配方应失败且不覆盖旧完整数据？initialize_from_weapon 先 clear 再校验 -> 失败后内部保持清空
		var ok_bad_init: bool = epd_iso.initialize_from_weapon(
			_player.get_weapon_snapshot(), 10, Callable(root.get_node("AllCardData"), "get_card_pool"),
			100.0, 100.0, _loot_defs, 2000, 5000, _med_official_defs(), {}, [&"", &"", &"", &""], {SPECIAL_C: -1}
		)
		_check(not ok_bad_init and epd_iso._medical_recipes.is_empty() and epd_iso._wallet == null, "非法配方初始化明确失败且不发布旧配方或半初始化状态")


# Entry 配方注入与异常失败边界（在独立未入树实例与临时只读目录覆盖下同步执行并立即恢复目录）。
func _test_05d_entry_recipe_boundaries() -> void:
	_note("05D Entry：正式配方注入、特制拒绝与异常配方初始化明确失败")
	var packed: PackedScene = load(EXPEDITION_PATH) as PackedScene
	var weapon: WeaponInstance = _entry.get_weapon_snapshot()
	var ok_inst: Node = packed.instantiate()
	var req := ExpeditionInitializationRequest.new(weapon, 2000, 5000, {SMALL_C: 1}, [MEDIUM_C, &"", &"", &""])
	var res = ok_inst.initialize_player_data(req)
	_check(res != null and res.succeeded, "Entry 正常请求注入正式远征配方成功")
	if res.succeeded and res != null:
		var em = ok_inst._expedition_manager
		var epd = em.get("_expedition_player_data")
		var snap = epd.build_medical_snapshot(true, "", 0)
		_check(snap.recipes.size() == 3 and snap.get_recipe(SPECIAL_C) == null, "远征快照仅含小/中/大三档，特制血针不在列表")
		var r0 = snap.get_recipe(SMALL_C)
		var r1 = snap.get_recipe(MEDIUM_C)
		var r2 = snap.get_recipe(LARGE_C)
		_check(
			r0 != null and r1 != null and r2 != null
			and r0.unit_soul_cost == 2 and r0.heal_amount == 15 and r0.cooldown_duration == 20 and r0.display_name == "小型血针"
			and r1.unit_soul_cost == 5 and r1.heal_amount == 30 and r1.cooldown_duration == 40 and r1.display_name == "中型血针"
			and r2.unit_soul_cost == 9 and r2.heal_amount == 50 and r2.cooldown_duration == 60 and r2.display_name == "大型血针",
			"远征配方展示数据（名称/恢复/冷却/单价）全部来自正式定义与正式 CSV"
		)
		_check(String(snap.recipes[0].content_id) == String(SMALL_C) and String(snap.recipes[1].content_id) == String(MEDIUM_C) and String(snap.recipes[2].content_id) == String(LARGE_C), "远征配方顺序与 CSV 一致（小→中→大）")
	ok_inst.free()

	# 临时覆盖 ContentCatalog 内存配方字典（同步无 await，立即恢复原字典）
	var cc: Node = root.get_node("ContentCatalog")
	var original: Dictionary = cc.get("_expedition_recipes")
	var orig_copy: Dictionary = original.duplicate()
	var fail_cases: Array = []
	var c_empty: Dictionary[StringName, int] = {}
	fail_cases.append(c_empty)
	var c_zero: Dictionary[StringName, int] = {SMALL_C: 0, MEDIUM_C: 5, LARGE_C: 9}
	fail_cases.append(c_zero)
	var c_neg: Dictionary[StringName, int] = {SMALL_C: -2, MEDIUM_C: 5, LARGE_C: 9}
	fail_cases.append(c_neg)
	var c_unknown: Dictionary[StringName, int] = {&"core:consumable/not_exist": 2, MEDIUM_C: 5, LARGE_C: 9}
	fail_cases.append(c_unknown)
	for idx in fail_cases.size():
		var ov: Dictionary[StringName, int] = fail_cases[idx]
		cc.set("_expedition_recipes", ov)
		var inst: Node = packed.instantiate()
		var r = inst.initialize_player_data(req)
		var pub_snap = inst.get_expedition_consumable_snapshot()
		inst.free()
		cc.set("_expedition_recipes", orig_copy.duplicate())
		_check(r != null and not r.succeeded and pub_snap.consumables == null, "Entry 异常配方用例 #%d 明确失败且不发布玩家数据" % idx)
	# 恢复后立即验证目录未受影响且再次初始化成功
	_check(cc.get_expedition_soul_cost(SMALL_C) == 2 and cc.get_expedition_soul_cost(MEDIUM_C) == 5 and cc.get_expedition_soul_cost(LARGE_C) == 9 and cc.get_expedition_recipe_ids().size() == 3, "临时异常覆盖已精确恢复 ContentCatalog 原配方表")
	var verify_inst: Node = packed.instantiate()
	var verify_res = verify_inst.initialize_player_data(req)
	verify_inst.free()
	_check(verify_res != null and verify_res.succeeded, "恢复目录后 Entry 初始化恢复成功")


# 5 房固定布局：0 初始(0,0)、1 安全单格(0,1)、2 安全单格(1,0)、3 单敌房(2,0 敌 1001)、4 安全单格(2,1)。
# 已用公式预算并将在测试中运行断言核对：seed 1 医疗房 2 无补给（工作台房 4）；seed 5 医疗房 2 小型补给（工作台房 1）；seed 2 医疗房 1 中型补给（工作台房 4）。
func _med_fixed_placements() -> Array:
	var raw := [
		[0, Vector2i.ZERO, -1],
		[1, Vector2i(0, 1), -1],
		[1, Vector2i(1, 0), -1],
		[1, Vector2i(2, 0), 1001],
		[1, Vector2i(2, 1), -1],
	]
	var specs: Array = []
	for entry: Array in raw:
		var cells: Array[Vector2i] = [entry[1] as Vector2i]
		specs.append(MapContracts.RoomPlacementSpec.new(int(entry[0]), cells, entry[1], {(entry[1] as Vector2i): int(entry[2])}))
	return specs


func _med_fixed_bp() -> MapBlueprint:
	var bp: MapBlueprint = (load("res://ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres") as MapBlueprint).duplicate() as MapBlueprint
	bp.enemy_spawn_chance = 0.0
	bp.extra_connection_chance = 1.0
	return bp


# 在当前已初始化玩家数据的远征场景内重建固定医疗测试地图并把玩家放回初始房安全点。
func _setup_med_fixed_map(seed_value: int, expected_supply: StringName, expected_med_room_id: int, label: String, expected_wb_room_id: int = -1) -> bool:
	var em = _exp_manager
	if not is_instance_valid(em):
		_check(false, label + "：远征 Manager 无效")
		return false
	if bool(em.get("_medical_open")):
		em._close_medical_panel(false)
	var world = em.world_manager
	var ok: bool = world.init_map(_med_fixed_bp(), _med_fixed_placements(), seed_value)
	_check(ok, label + "：固定布局 init_map 成功（seed=%d）" % seed_value)
	if not ok:
		return false
	# 玩家放到初始房远离升降梯与储物箱的位置
	var player: CharacterBody3D = world.player_visual.player
	player.global_position = Vector3(-2.5, player.global_position.y, -2.5)
	player.velocity = Vector3.ZERO
	for i in 10:
		await physics_frame
	player.velocity = Vector3.ZERO
	var med_rooms: Array = world.room_set.get_medical_rooms()
	var wb_rooms: Array = world.room_set.get_workbench_rooms()
	_check(
		med_rooms.size() == 1 and wb_rooms.size() == 1
		and (med_rooms[0] as RoomData).room_id == expected_med_room_id
		and med_rooms[0] != wb_rooms[0]
		and (expected_wb_room_id < 0 or (wb_rooms[0] as RoomData).room_id == expected_wb_room_id)
		and (med_rooms[0] as RoomData).medical_supply_id == expected_supply,
		label + "：固定种子实际生成期望的医疗房 ID、工作台房 ID 与免费补给结果"
	)
	return med_rooms.size() == 1 and (med_rooms[0] as RoomData).room_id == expected_med_room_id and (med_rooms[0] as RoomData).medical_supply_id == expected_supply


# 把玩家传送到指定设施交互范围内并等待物理重叠与最近目标刷新。
func _move_to_med_facility(facility: Node3D, offset_x: float = 0.6) -> void:
	if not is_instance_valid(facility) or not is_instance_valid(_exp_manager):
		return
	var world = _exp_manager.world_manager
	var player: CharacterBody3D = world.player_visual.player
	var fp: Vector3 = facility.global_position
	player.global_position = Vector3(fp.x + offset_x, player.global_position.y, fp.z)
	player.velocity = Vector3.ZERO
	for i in 20:
		await physics_frame
		if facility.is_player_in_range(player) and world.get_player_room() != null:
			break
	for i in 4:
		await physics_frame
	player.velocity = Vector3.ZERO
	world.update_interaction_targets(_exp_manager._can_begin_terminal_operation())
	for i in 3:
		await process_frame


func _med_05d_row(panel: Control, id: StringName) -> Button:
	if panel == null:
		return null
	for child in panel.get_node("%RecipeList").get_children():
		if child is Button and child.has_meta("consumable_id") and StringName(child.get_meta("consumable_id")) == id:
			return child as Button
	return null


# 干净重置隔离档并返回 Base（供各 05D 子场景之间切换）。
func _seed_clean_med_base(wh_map: Dictionary, bag_map: Dictionary, slots_arr: Array) -> bool:
	var candidate: Profile = _player._module.current.clone()
	if candidate == null:
		return false
	candidate.warehouse_consumables.clear()
	for k in wh_map:
		candidate.warehouse_consumables[StringName(k)] = int(wh_map[k])
	candidate.backpack_consumables.clear()
	for k in bag_map:
		candidate.backpack_consumables[StringName(k)] = int(bag_map[k])
	candidate.quick_slots = [&"", &"", &"", &""]
	for i in mini(4, slots_arr.size()):
		candidate.quick_slots[i] = StringName(slots_arr[i])
	candidate.warehouse_loot.clear()
	candidate.materials = {WOOD: 7, IRON: 9, STEEL: 5, LEATHER: 6, CLOTH: 11}
	candidate.soul = 0
	candidate.prototype_gold = 0
	candidate.expedition_was_active = false
	return _player._commit(candidate)


# 结束当前远征并回到有效 Base 供下一次出征（只走既有调试/切场路径，不伪造成主动放弃结算）。
func _return_clean_to_base() -> bool:
	if current_scene != null and current_scene.scene_file_path == BASE_PATH:
		_base = current_scene as Node3D
		_exp = null
		_exp_manager = null
		return true
	if not is_instance_valid(_exp_manager):
		_check(_gm.start_game(), "无有效远征 Manager 时通过 start_game 回基地/恢复")
		await _wait_scene(BASE_PATH)
		_exp = null
		_exp_manager = null
		_base = current_scene as Node3D
		return _base != null
	var world = _exp_manager.world_manager
	if _exp_manager.get("_medical_open"):
		_exp_manager._close_medical_panel(false)
	if is_instance_valid(world) and int(world.current_state) != _world_explore and not _exp_manager.battle_manager.is_battle_active:
		world.enter_explore_mode()
		for i in 4:
			await physics_frame
	if _gm.get("_transition_in_progress"):
		await _wait_until(func() -> bool: return not bool(_gm.get("_transition_in_progress")), 180, true)
	_check(_gm.return_to_base(), "子场景结束调试返回调用成功")
	if not await _wait_scene(BASE_PATH):
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	return _base != null


# 05D 场景 A：真实远征固定双安全房地图上的 F 提示、模态、免费补给三态、领取保留与 UI 批量制作。
func _scenario_05d_facility_and_free_supply() -> bool:
	_note("05D 场景 A：真实设施 F 交互、面板制作、免费补给与模态生命周期")
	if not await _seed_and_start_med_expedition({SMALL_C: 5, MEDIUM_C: 4, LARGE_C: 3, SPECIAL_C: 2}, {SMALL_C: 2, MEDIUM_C: 2}, [LARGE_C, &"", &"", &""]):
		return false

	# seed 5：医疗在房 2（格 (1,0)，世界 (15.2, 0)），工作台在房 1
	if not await _setup_med_fixed_map(5, SMALL_C, 2, "seed5-small", 1):
		return false
	var em = _exp_manager
	var world = em.world_manager
	_set_runtime_med_soul(14)
	_check(em.get_soul_balance() == 14 and em.get_expedition_consumable_snapshot().consumables.total_carried_count == 5, "场景 A 初始准备：魂 14、携带 5/8")
	var med_rd: RoomData = world.room_set.get_medical_rooms()[0]
	var wb_rd: RoomData = world.room_set.get_workbench_rooms()[0]
	var med_fac: Node3D = world.get_medical_facility_for_room(med_rd)
	_check(med_fac != null and med_rd != wb_rd and med_rd.get_configured_enemy_count() == 0 and med_rd.room_type == RoomData.RoomType.NORMAL and med_rd.get_cell_count() == 1, "场景 A 医疗房与工作台分房且医疗房为单格无敌普通房")

	await _move_to_med_facility(med_fac)
	_check(world.get_active_interaction_target() == med_fac, "靠近医疗设施后统一 F 最近目标为医疗设施")
	var prompt_ctrl: Control = em.interaction_prompt
	_check(
		prompt_ctrl.visible and prompt_ctrl.get_node("%Action").text == "[F]  使用临时医疗设施"
		and not prompt_ctrl.get_node("%ItemName").visible and _prompt_text().contains("使用临时医疗设施") and not _prompt_text().contains("使用卡牌工作台"),
		"医疗设施屏幕提示精确显示 [F]  使用临时医疗设施 且不显示为工作台"
	)

	# 最近目标不被医疗抢占：同范围更近的掉落物优先，移除后回到医疗设施
	var med_ri: BattleRoom = world.room_set.get_room_instance(med_rd)
	var player_body: CharacterBody3D = world.player_visual.player
	var loot_local: Vector3 = med_ri.to_local(player_body.global_position)
	loot_local.y = 0.1
	var lview = em._make_loot_view(SHIELD, 1)
	var overlap_loot: Node3D = world.place_loot_pickup(med_rd, LootContracts.ExpeditionLootPlacementRequest.new(lview, loot_local))
	_check(overlap_loot != null, "在医疗房玩家脚边放置测试战利品用于最近目标仲裁")
	if overlap_loot != null:
		for i in 10:
			await physics_frame
		world.update_interaction_targets(em._can_begin_terminal_operation())
		await process_frame
		_check(world.get_active_interaction_target() == overlap_loot, "更近掉落物与医疗范围重叠时仍按最近目标优先选中掉落物")
		med_ri.remove_child(overlap_loot)
		overlap_loot.queue_free()
		await _move_to_med_facility(med_fac)
		_check(world.get_active_interaction_target() == med_fac and prompt_ctrl.get_node("%Action").text == "[F]  使用临时医疗设施", "更近掉落物移除后恢复选中医疗设施")

	# F 打开面板：模态、鼠标、移动/视角锁、提示隐藏、半透明遮罩、左手持灯保留
	var lantern_ctrl = world.player_visual.lantern_controller
	var lit_before: bool = lantern_ctrl.get_light_visual_state().lit
	_press_key(KEY_F)
	await process_frame
	await process_frame
	var med_panel: Control = em.medical_panel
	_check(em._medical_open and med_panel.visible and med_panel.is_visible_in_tree() and med_panel.validate_configuration(), "真实 F 打开医疗面板且配置校验通过")
	_check(
		not player_body.is_active and not world.player_visual.head.is_active
		and world.player_visual.current_mode == "modal" and not world.can_interact_in_exploration()
		and not world.call("_is_idle_exploration_active") and not em._can_accept_encounter_now(),
		"面板打开后玩家移动与视角停用、普通探索与距离遇敌门闩关闭"
	)
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not prompt_ctrl.visible and em.page_dimmer.visible and is_equal_approx(em.page_dimmer.color.a, 0.5), "面板打开显示鼠标、隐藏探索 F 提示并启用现有 0.5 透明度遮罩")
	var hands: Node = world.player_visual.get_node_or_null("FirstPersonHands")
	_check(
		hands != null and hands.get_node("Motion").visible and not hands.get_node("RightMotion").visible
		and bool(lantern_ctrl.get_light_visual_state().lit) == lit_before,
		"医疗模态保留左手持灯与火焰、右手剑不显示且真实提灯点灭状态未变"
	)
	_check(
		String(med_panel.get_node("%CarryLabel").text).contains("5 / 8")
		and String(med_panel.get_node("%SoulLabel").text).contains("14")
		and String(med_panel.get_node("%HpLabel").text).contains("100"),
		"面板顶部正确显示当前 HP、持有魂 14 与携带 5 / 8"
	)

	# 初始免费补给为小型血针 ×1 可领取状态（此时尚未领取）
	_check(med_panel.get("_snapshot").free_supply_state == &"available" and med_panel.get("_snapshot").free_supply_id == SMALL_C and not med_panel.get_node("%ClaimButton").disabled, "小型免费补给初始为可领取状态")

	# 重复 F 不叠加面板、不重置当前选择与上下文
	_click_control(_med_05d_row(med_panel, MEDIUM_C))
	await process_frame
	var ctx_after_open: int = int(em.get("_medical_context_id"))
	_press_key(KEY_F)
	_press_key(KEY_TAB)
	_press_key(KEY_M)
	_press_key(KEY_QUOTELEFT)
	for i in 3:
		await process_frame
	var panel_count := 0
	for child in med_panel.get_parent().get_children():
		if child.name == &"ExpeditionMedicalPanel":
			panel_count += 1
	_check(panel_count == 1 and em._medical_open and med_panel.visible, "重复 F 不产生多层面板且面板保持打开")
	_check(int(em.get("_medical_context_id")) == ctx_after_open and StringName(med_panel.get("_selected_id")) == MEDIUM_C, "重复 F 不重建上下文也不重置当前选中配方")
	_check(not em._player_menu_open and not em._map_open and not em._workbench_open and not em._storage_panel_open and not em.runtime_tuner.visible and not paused, "医疗模态期间 Tab/M/反引号/直接工作台菜单地图转存均被阻止且不暂停 SceneTree")

	# 直接方法调用其他模态入口也拒绝（不依赖按键路由）
	_check(not em.open_workbench(), "医疗期间 open_workbench 直接调用返回 false")
	em._open_player_menu()
	em._open_expedition_map()
	em._on_conversion_storage_requested(world.room_set.get_extraction_facility(world.get_initial_room()).conversion_storage)
	_check(not em._player_menu_open and not em._map_open and not em._storage_panel_open, "医疗期间直接调用菜单/地图/转存入口均不打开其他模态")

	# 移动与视角输入不产生位移或转向
	var xz_before := Vector2(player_body.global_position.x, player_body.global_position.z)
	var yaw_before := player_body.rotation.y
	for down in [true, false]:
		if not down:
			continue
		var ev := InputEventKey.new()
		ev.keycode = KEY_W
		ev.physical_keycode = KEY_W
		ev.pressed = true
		root.push_input(ev, true)
	var mev := InputEventMouseMotion.new()
	mev.relative = Vector2(35.0, 12.0)
	root.push_input(mev, true)
	for i in 10:
		await physics_frame
	var up_ev := InputEventKey.new()
	up_ev.keycode = KEY_W
	up_ev.physical_keycode = KEY_W
	up_ev.pressed = false
	root.push_input(up_ev, true)
	var xz_after := Vector2(player_body.global_position.x, player_body.global_position.z)
	_check(xz_before.distance_to(xz_after) < 0.05 and absf(angle_difference(yaw_before, player_body.rotation.y)) < 0.001, "面板打开后投递 W 与鼠标移动均未移动位置或转动视角")

	# 最大数量算例与加减按钮：小 3、中 2、大 1；加减禁用边界正确
	_click_control(_med_05d_row(med_panel, SMALL_C))
	await process_frame
	_click_control(med_panel.get_node("%MaxButton"))
	_check(int(med_panel.get("_quantity")) == 3 and String(med_panel.get_node("%MaxLabel").text).contains("3") and String(med_panel.get_node("%TotalCostLabel").text).contains("6"), "小型点击最大 -> 数量 3 合计 6 魂")
	_click_control(_med_05d_row(med_panel, MEDIUM_C))
	await process_frame
	_check(int(med_panel.get("_quantity")) == 1 and med_panel.get_node("%MinusButton").disabled, "切换配方默认数量重置为 1 且减号禁用")
	_click_control(med_panel.get_node("%MaxButton"))
	_check(int(med_panel.get("_quantity")) == 2 and String(med_panel.get_node("%TotalCostLabel").text) == "合计费用  10 魂", "中型点击最大 -> 数量 2 合计 10 魂")
	_click_control(_med_05d_row(med_panel, LARGE_C))
	await process_frame
	_click_control(med_panel.get_node("%MaxButton"))
	_check(int(med_panel.get("_quantity")) == 1 and String(med_panel.get_node("%TotalCostLabel").text).contains("9") and String(med_panel.get_node("%HealLabel").text).contains("50") and String(med_panel.get_node("%CooldownLabel").text).contains("60"), "大型点击最大 -> 数量 1 合计 9 魂且详情显示恢复 50 HP、冷却 60")

	# 数量加减：中型最大 2，+ 到 2 后加号禁用，- 回到 1
	_click_control(_med_05d_row(med_panel, MEDIUM_C))
	await process_frame
	_click_control(med_panel.get_node("%PlusButton"))
	_check(int(med_panel.get("_quantity")) == 2 and med_panel.get_node("%PlusButton").disabled, "数量 + 按钮加到 2 后加号在最大值处禁用")
	_click_control(med_panel.get_node("%MinusButton"))
	_check(int(med_panel.get("_quantity")) == 1 and not med_panel.get_node("%PlusButton").disabled, "数量 - 按钮减回 1 且加号恢复可用")

	# 0 数量输入预览拒绝、禁用制作按钮（模型层拒绝已在纯模型测试中覆盖）
	med_panel._apply_quantity_text("0")
	_check(med_panel.get_node("%CraftButton").disabled and String(med_panel.get_node("%PreviewHintLabel").text).contains("制作数量无效"), "面板输入数量 0 时预览给出制作数量无效且禁用制作按钮")
	_click_control(_med_05d_row(med_panel, MEDIUM_C))
	await process_frame

	# 真实鼠标点击制作中型 ×2：无二次确认、面板保持打开、扣 10 魂、入未装备、不占槽、不治疗、刷新反馈与版本
	var rev_pre_craft: int = em.get_expedition_consumable_snapshot().consumables.revision
	_click_control(med_panel.get_node("%MaxButton"))
	_check(int(med_panel.get("_quantity")) == 2 and not med_panel.get_node("%CraftButton").disabled, "制作前预览有效且制作按钮可用")
	_click_control(med_panel.get_node("%CraftButton"))
	await process_frame
	await process_frame
	var cs_after_craft = em.get_expedition_consumable_snapshot()
	_check(em._medical_open and med_panel.visible and not _has_visible_confirmation_dialog(), "点击制作后面板保持打开且没有额外二次确认弹窗")
	_check(
		em.get_soul_balance() == 4 and cs_after_craft.consumables.get_backpack_unequipped_quantity(MEDIUM_C) == 4
		and cs_after_craft.consumables.total_carried_count == 7 and cs_after_craft.consumables.revision == rev_pre_craft + 1
		and _slots_equal(cs_after_craft.consumables.slots, [LARGE_C, &"", &"", &""]) and is_equal_approx(cs_after_craft.current_hp, 100.0),
		"UI 点击制作中型 ×2 精确扣 10 魂（14→4）、未装备 2→4、携带 5→7、槽位不变、HP 不变、revision +1"
	)
	_check(String(med_panel.get_node("%FeedbackLabel").text) == "已制作中型血针 ×2，消耗 10 魂。" and String(med_panel.get_node("%SoulLabel").text).contains("4") and String(med_panel.get_node("%CarryLabel").text).contains("7 / 8"), "面板反馈精确显示已制作中型血针 ×2，消耗 10 魂 并刷新魂与携带文本")

	# 魂不足时按钮禁用，直接绕过按钮提交也被权威拒绝且零变更
	_click_control(_med_05d_row(med_panel, MEDIUM_C))
	await process_frame
	if int(med_panel.get("_quantity")) > 1:
		_click_control(med_panel.get_node("%MinusButton"))
		await process_frame
	_check(int(med_panel.get("_quantity")) == 1 and med_panel.get_node("%CraftButton").disabled and String(med_panel.get_node("%PreviewHintLabel").text).contains("魂不足"), "魂 4 选中型（数量 1）时预览提示魂不足并禁用制作按钮")
	var bag_before_reject: Dictionary = _uneq_dict(em.get_expedition_consumable_snapshot().consumables)
	em._on_medical_craft_requested(ExpConsumableContracts.MedicalCraftRequest.new(MEDIUM_C, 1, med_panel.get("_snapshot").revision, em.get("_medical_context_id")))
	await process_frame
	_check(em.get_soul_balance() == 4 and _uneq_dict(em.get_expedition_consumable_snapshot().consumables) == bag_before_reject and String(med_panel.get_node("%FeedbackLabel").text).contains("魂不足"), "按钮禁用下直接提交魂不足请求仍被权威拒绝且零扣费零入包")

	# 用小型血针填满最后 1 容量（魂 4 -> 2，携带 7 -> 8），满包后免费补给保留待领取
	_click_control(_med_05d_row(med_panel, SMALL_C))
	await process_frame
	_click_control(med_panel.get_node("%MaxButton"))
	_click_control(med_panel.get_node("%CraftButton"))
	await process_frame
	_check(em.get_soul_balance() == 2 and em.get_expedition_consumable_snapshot().consumables.total_carried_count == 8, "再制作小型 ×1 后魂剩 2、携带满 8/8")
	_check(med_panel.get("_snapshot").free_supply_state == &"full" and med_panel.get_node("%ClaimButton").disabled and String(med_panel.get_node("%SupplyTextLabel").text).contains("背包已满"), "满包时面板显示免费补给与背包已满并禁用领取按钮")
	var rev_full: int = med_panel.get("_snapshot").revision
	em._on_medical_claim_requested(rev_full)
	await process_frame
	_check(not med_rd.medical_supply_claimed and em.get_expedition_consumable_snapshot().consumables.total_carried_count == 8 and em.get_soul_balance() == 2 and med_rd.medical_supply_id == SMALL_C, "满包直接提交领取仍失败且领取资格完整保留、魂与库存未变")

	# Esc 关闭恢复探索、提示与鼠标；再用探索 API 消耗 1 支刚制作的小型血针腾出 1 格并验证恢复 15 HP
	_press_key(KEY_ESCAPE)
	for i in 4:
		await process_frame
	_check(not em._medical_open and not med_panel.visible and not em.page_dimmer.visible, "Esc 关闭医疗面板并隐藏遮罩")
	_check(
		player_body.is_active and world.player_visual.head.is_active and world.player_visual.current_mode == "explore"
		and world.can_interact_in_exploration() and world.get_active_interaction_target() == med_fac
		and prompt_ctrl.get_node("%Action").text == "[F]  使用临时医疗设施",
		"Esc 正常关闭后恢复移动、视角、鼠标探索交互、F 目标与提示"
	)
	if DisplayServer.get_name() != "headless":
		_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "非 headless 下 Esc 关闭恢复鼠标捕获")
	em._expedition_player_data.commit_battle_health(50.0)
	var use_after = em.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(SMALL_C, em.get_expedition_consumable_snapshot().consumables.revision))
	_check(use_after.success and is_equal_approx(use_after.snapshot.current_hp, 65.0) and use_after.snapshot.consumables.total_carried_count == 7, "探索使用刚制作的小型血针恢复 50→65 HP 并使携带回到 7/8")

	# 重开同一设施：免费补给未被重抽仍为小型未领取；外部增加魂后空闲面板自动刷新 SoulLabel
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(em._medical_open and med_panel.get("_snapshot").free_supply_id == SMALL_C and not med_rd.medical_supply_claimed and med_panel.get("_snapshot").free_supply_state == &"available", "满包失败并腾位后重开同一设施，免费补给仍是原小型血针且可领取（未重抽）")
	_set_runtime_med_soul(7) # 触发 balance_changed -> Manager 空闲刷新医疗面板
	await process_frame
	_check(em.get_soul_balance() == 7 and String(med_panel.get_node("%SoulLabel").text).contains("7"), "外部魂变化时打开中的医疗面板自动同步最新魂余额")
	# 记录领取前权威数量、仓库与 HP，执行真实鼠标点击领取
	var small_before_claim: int = em.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(SMALL_C)
	var wh_small_before: int = _entry.get_consumable_snapshot().get_warehouse_quantity(SMALL_C)
	var wh_all_before = _entry.get_consumable_snapshot()
	_click_control(med_panel.get_node("%ClaimButton"))
	await process_frame
	await process_frame
	var cs_after_claim = em.get_expedition_consumable_snapshot()
	_check(
		cs_after_claim.consumables.get_backpack_unequipped_quantity(SMALL_C) == small_before_claim + 1
		and cs_after_claim.consumables.total_carried_count == 8
		and med_rd.medical_supply_claimed and med_rd.medical_supply_id == SMALL_C
		and em.get_soul_balance() == 7 and is_equal_approx(cs_after_claim.current_hp, 65.0)
		and _slots_equal(cs_after_claim.consumables.slots, [LARGE_C, &"", &"", &""]),
		"鼠标点击领取小型免费补给：未装备 +1、携带回 8/8、房间标记已领取，魂仍 7、HP 仍 65、四槽不变"
	)
	_check(String(med_panel.get_node("%SupplyTextLabel").text).contains("已领取") and med_panel.get_node("%ClaimButton").disabled and String(med_panel.get_node("%FeedbackLabel").text).contains("已领取小型血针"), "领取成功后面板显示已领取并禁用领取按钮")
	var cs_wh_now = _entry.get_consumable_snapshot()
	_check(cs_wh_now.get_warehouse_quantity(SMALL_C) == wh_small_before and cs_wh_now.get_warehouse_quantity(MEDIUM_C) == wh_all_before.get_warehouse_quantity(MEDIUM_C) and cs_wh_now.get_warehouse_quantity(LARGE_C) == wh_all_before.get_warehouse_quantity(LARGE_C) and _material_map(_warehouse()) == _material_map(_warehouse()), "免费领取不修改基地仓库消耗品与材料")

	# 快速重复领取与已领取后携带新 revision 重复提交均不能复制
	var small_after_once: int = cs_after_claim.consumables.get_backpack_unequipped_quantity(SMALL_C)
	em._on_medical_claim_requested(em.get_expedition_consumable_snapshot().consumables.revision)
	em._on_medical_claim_requested(med_panel.get("_snapshot").revision)
	await process_frame
	_check(em.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(SMALL_C) == small_after_once and em.get_expedition_consumable_snapshot().consumables.total_carried_count == 8 and em.get_soul_balance() == 7 and String(med_panel.get_node("%FeedbackLabel").text).contains("免费补给已领取"), "快速重复/新 revision 重复提交领取均拒绝且不复制补给、提示免费补给已领取")

	# 关闭离开房间再重访不重抽：补给内容与已领取标记保持
	_press_key(KEY_ESCAPE)
	await process_frame
	await _move_player_to_xz(-2.5, -2.5) # 初始房内远离设施处（房 0）
	_check(world.get_player_room() == world.get_initial_room() and med_rd.medical_supply_id == SMALL_C and med_rd.medical_supply_claimed, "离开医疗房到初始房后补给内容与已领取标记不变")
	await _move_to_med_facility(med_fac)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(em._medical_open and med_rd.medical_supply_id == SMALL_C and med_rd.medical_supply_claimed and med_panel.get_node("%ClaimButton").disabled and med_panel.get("_snapshot").free_supply_state == &"claimed", "离开重访重开面板仍显示已领取且不重新生成免费补给")
	# 关闭按钮真实鼠标点击关闭
	_click_control(med_panel.get_node("%CloseButton"))
	for i in 3:
		await process_frame
	_check(not em._medical_open and not med_panel.visible and player_body.is_active and world.player_visual.current_mode == "explore", "鼠标点击关闭按钮关闭面板并恢复探索控制")

	# SpinBox 输入框聚焦时按 Esc 也只关闭本面板且不穿透
	_press_key(KEY_F)
	await process_frame
	await process_frame
	var spin_edit: LineEdit = (med_panel.get_node("%QuantitySpin") as SpinBox).get_line_edit()
	spin_edit.grab_focus()
	_press_key(KEY_ESCAPE)
	for i in 3:
		await process_frame
	_check(not em._medical_open and not med_panel.visible and player_body.is_active and world.can_interact_in_exploration() and not em._player_menu_open, "数量输入框聚焦时 Esc 关闭面板恢复探索且不穿透打开其他界面")

	# medium 与 none 免费种子地图验证（同一场 Expedition 内 init_map 重建，同时验证设施数不叠加）
	if not await _setup_med_fixed_map(2, MEDIUM_C, 1, "seed2-medium", 4):
		return false
	_check(world.room_set.get_medical_facility_count() == 1 and world.room_set.get_workbench_facility_count() == 1, "多次 init_map 重建后医疗与工作台实例仍各恰好 1（未成倍增加）")
	med_rd = world.room_set.get_medical_rooms()[0]
	med_fac = world.get_medical_facility_for_room(med_rd)
	_ensure_runtime_free_slots(2) # 腾出背包容量供领取中型
	await _move_to_med_facility(med_fac)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(med_panel.get("_snapshot").free_supply_id == MEDIUM_C and String(med_panel.get_node("%SupplyTextLabel").text).contains("中型血针") and not med_panel.get_node("%ClaimButton").disabled, "seed 2 免费补给显示中型血针且可领取")
	var med_bag_before: int = em.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(MEDIUM_C)
	var soul_before_med_claim: int = em.get_soul_balance()
	_click_control(med_panel.get_node("%ClaimButton"))
	await process_frame
	_check(em.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(MEDIUM_C) == med_bag_before + 1 and med_rd.medical_supply_claimed and em.get_soul_balance() == soul_before_med_claim, "中型免费补给领取 +1 中型到未装备且不消耗魂")
	_press_key(KEY_ESCAPE)
	await process_frame

	if not await _setup_med_fixed_map(1, &"", 2, "seed1-none", 4):
		return false
	med_rd = world.room_set.get_medical_rooms()[0]
	med_fac = world.get_medical_facility_for_room(med_rd)
	await _move_to_med_facility(med_fac)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(med_panel.get("_snapshot").free_supply_state == &"none" and String(med_panel.get_node("%SupplyTextLabel").text) == "此处没有免费补给" and med_panel.get_node("%ClaimButton").disabled, "seed 1 无免费补给状态显示此处没有免费补给并禁用领取")
	em._on_medical_claim_requested(med_panel.get("_snapshot").revision)
	await process_frame
	_check(not med_rd.medical_supply_claimed and String(med_panel.get_node("%FeedbackLabel").text).contains("没有免费补给"), "无免费补给时直接提交领取被拒且不标记已领取")
	_press_key(KEY_ESCAPE)
	await process_frame

	# 上下文与身份复核：过期 revision、旧面板 context_id、错房间/错实例窄接口、玩家离开范围同帧提交
	if not await _setup_med_fixed_map(5, SMALL_C, 2, "context-checks", 1):
		return false
	med_rd = world.room_set.get_medical_rooms()[0]
	med_fac = world.get_medical_facility_for_room(med_rd)
	wb_rd = world.room_set.get_workbench_rooms()[0]
	_ensure_runtime_free_slots(2)
	await _move_to_med_facility(med_fac)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(em._medical_open, "上下文复核用例打开医疗面板")
	var rev_ctx: int = med_panel.get("_snapshot").revision
	var bag_ctx_before: Dictionary = _uneq_dict(em.get_expedition_consumable_snapshot().consumables)
	em._on_medical_claim_requested(rev_ctx + 5)
	em._on_medical_claim_requested("bad-rev")
	await process_frame
	_check(not med_rd.medical_supply_claimed and _uneq_dict(em.get_expedition_consumable_snapshot().consumables) == bag_ctx_before, "过期或错类型 expected_revision 免费领取被拒且领取资格保留")

	var ctx_old: int = int(em.get("_medical_context_id"))
	var old_ctx_req := ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, em.get_expedition_consumable_snapshot().consumables.revision, ctx_old)
	_press_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(em._medical_open and int(em.get("_medical_context_id")) != ctx_old, "关闭重开后分配新的上下文 ID")
	var soul_ctx_before: int = em.get_soul_balance()
	em._on_medical_craft_requested(old_ctx_req)
	await process_frame
	_check(em.get_soul_balance() == soul_ctx_before and String(med_panel.get_node("%FeedbackLabel").text).contains("已切换"), "旧面板 context_id 的制作请求在新面板中被拒且不扣魂")

	# 玩家同帧离开设施范围（不先等 _process 自动关窗）：提交时复核立即拒绝
	var rev_leave: int = em.get_expedition_consumable_snapshot().consumables.revision
	player_body.global_position = Vector3(-2.5, player_body.global_position.y, -2.5)
	player_body.velocity = Vector3.ZERO
	em._on_medical_claim_requested(rev_leave)
	em._on_medical_craft_requested(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, rev_leave, int(em.get("_medical_context_id"))))
	# 同一同步帧立即确认提交已被拒且标记未变；随后跨完整帧让 _process 自动关窗并恢复控制
	_check(not med_rd.medical_supply_claimed and em.get_soul_balance() == soul_ctx_before, "离开有效范围同帧领取与制作均被权威拒绝且领取资格与魂未变")
	for i in 3:
		await process_frame
	_check(not em._medical_open and player_body.is_active, "离开范围后自动关闭面板并恢复有效探索控制（未卡输入锁）")
	# WorldManager 窄领取接口对错误房间或错误设施实例均拒绝
	_check(not world.mark_medical_supply_claimed(wb_rd, med_fac) and not med_rd.medical_supply_claimed, "用其他房间配对本医疗设施调用窄标记接口被拒且不污染本房领取状态")
	_check(not world.mark_medical_supply_claimed(med_rd, world.room_set.get_workbench_facility(wb_rd)) and not med_rd.medical_supply_claimed, "给本医疗房传工作台设施实例调用窄标记接口被拒")

	# 设施实例在面板打开期间被释放：自动安全关闭、旧请求不能再交易、重新 init_map 后干净恢复恰 1 设施
	if em._medical_open:
		em._close_medical_panel(true)
		await process_frame
	await _move_to_med_facility(med_fac)
	_check(world.get_active_interaction_target() == med_fac and not em._medical_open, "重新靠近医疗设施后 F 最近目标为医疗设施且面板处于关闭态")
	_press_key(KEY_F)
	for i in 3:
		await process_frame
	await process_frame
	await process_frame
	_check(em._medical_open, "重新靠近后打开面板用于设施释放测试")
	var stale_fac_req := ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, em.get_expedition_consumable_snapshot().consumables.revision, int(em.get("_medical_context_id")))
	world.room_set.get_room_instance(med_rd).clear_medical_facility()
	for i in 3:
		await process_frame
	_check(not em._medical_open and not med_panel.visible and em.get("_medical_facility") == null and em.get("_medical_room") == null, "医疗设施实例释放后自动关闭面板并清空房间/设施引用")
	var soul_before_stale: int = em.get_soul_balance()
	em._on_medical_craft_requested(stale_fac_req)
	_check(em.get_soul_balance() == soul_before_stale and not med_rd.medical_supply_claimed, "已释放设施的旧面板请求无法继续交易或领取")
	_check(await _setup_med_fixed_map(5, SMALL_C, 2, "after-free-rebuild", 1), "设施释放后重新 init_map 恢复干净唯一医疗设施与免费补给")

	# 切场门闩与 INIT 阶段强制关闭不恢复探索控制且禁止交易
	med_rd = world.room_set.get_medical_rooms()[0]
	med_fac = world.get_medical_facility_for_room(med_rd)
	await _move_to_med_facility(med_fac)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(em._medical_open, "切场强制关闭测试前面板已打开")
	_gm.set("_transition_in_progress", true)
	for i in 3:
		await process_frame
	_check(not em._medical_open and not med_panel.visible and not player_body.is_active and not world.player_visual.head.is_active, "切场门闩生效时医疗面板被强制关闭且不错误恢复移动/视角控制")
	_gm.set("_transition_in_progress", false)
	world.enter_explore_mode()
	for i in 6:
		await physics_frame
	_check(player_body.is_active and world.current_state == _world_explore, "解除切场并进入 explore 后探索控制正常恢复")

	# INIT 世界阶段下提交制作被拒且不扣魂
	world.set("current_state", 0)
	_press_key(KEY_F)
	await process_frame
	# INIT 下 F 不能打开（can_interact_in_exploration=false）
	_check(not em._medical_open, "World INIT 状态下按 F 不能打开医疗面板")
	world.enter_explore_mode()
	for i in 6:
		await physics_frame
	_check(world.current_state == _world_explore and player_body.is_active, "INIT 测试后恢复 EXPLORE 探索")

	_check(await _return_clean_to_base(), "05D 场景 A 结束后干净返回 Base")
	return true


# 场景 A 辅助修正：场景 B 与编排入口。
func _scenario_medical_facility_05d() -> bool:
	_test_05d_calculator_and_pure_model()
	_test_05d_entry_recipe_boundaries()
	if not await _scenario_05d_facility_and_free_supply():
		return false
	if not await _scenario_05d_battle_and_settlement():
		return false
	_med_05d_done = true
	return _failures == 0


# 确保从 Base 用隔离长期档出征并进入有效探索。
func _seed_and_start_med_expedition(wh_map: Dictionary, bag_map: Dictionary, slots_arr: Array) -> bool:
	if not await _return_clean_to_base():
		return false
	if not _seed_clean_med_base(wh_map, bag_map, slots_arr):
		_check(false, "预置医疗测试长期档失败")
		return false
	if not await _start_expedition_from_base() or not await _wait_expedition_ready(_exp):
		_check(false, "从 Base 真实出征并进入探索就绪失败")
		return false
	return true


# 通过真实 Entry 探索用药腾出指定数量的随身容量（每轮把 HP 置为非满再使用未装备血针，绝不改仓库或四槽数量以外字段）。
func _ensure_runtime_free_slots(free_count: int) -> void:
	var em = _exp_manager
	if not is_instance_valid(em):
		return
	var target_max: int = maxi(0, 8 - free_count)
	for _guard in 20:
		var cs = em.get_expedition_consumable_snapshot().consumables
		if cs == null or cs.total_carried_count <= target_max:
			return
		var items: Array = cs.backpack_unequipped_items
		if items.is_empty():
			# 未装备为空时先卸下一件到未装备池（总携带不变），下轮再使用
			for idx in 4:
				if cs.slots[idx] != &"":
					em.unequip_exploration_consumable(ConsumableContracts.ConsumableUnequipRequest.new(idx, cs.revision))
					break
			continue
		em._expedition_player_data.commit_battle_health(20.0)
		em.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(items[0].content_id, cs.revision))


func _has_visible_confirmation_dialog() -> bool:
	var stack: Array = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is ConfirmationDialog and (node as ConfirmationDialog).visible:
			return true
		for child in node.get_children():
			stack.append(child)
	return false


# 05D 场景 B：探索背包展示/装备/用药、战斗窗口用药与共享冷却、战斗中禁补、撤离/死亡/底层损失/调试 L 边界。
func _scenario_05d_battle_and_settlement() -> bool:
	_note("05D 场景 B：血针装备、探索与战斗使用、撤离与死亡结算联动")
	# 初始携带：未装备 MEDIUM 1 + 槽 0 SMALL 1 = 2；仓库备 4/3/2/2 作不变对照
	if not await _seed_and_start_med_expedition({SMALL_C: 4, MEDIUM_C: 3, LARGE_C: 2, SPECIAL_C: 2}, {MEDIUM_C: 1}, [SMALL_C, &"", &"", &""]):
		return false
	if not await _setup_med_fixed_map(5, SMALL_C, 2, "scenarioB-seed5", 1):
		return false
	var em = _exp_manager
	var world = em.world_manager
	var med_rd: RoomData = world.room_set.get_medical_rooms()[0]
	var med_fac: Node3D = world.get_medical_facility_for_room(med_rd)
	var med_panel: Control = em.medical_panel

	await _move_to_med_facility(med_fac)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(em._medical_open, "场景 B F 打开医疗设施面板")
	_set_runtime_med_soul(20)
	await process_frame
	_click_control(_med_05d_row(med_panel, MEDIUM_C))
	await process_frame
	_click_control(med_panel.get_node("%PlusButton")) # 数量 1 -> 2
	_check(int(med_panel.get("_quantity")) == 2, "场景 B 选择中型后加号调到 2 支")
	_click_control(med_panel.get_node("%CraftButton"))
	await process_frame
	_click_control(med_panel.get_node("%ClaimButton")) # 领取免费小型 1 支
	await process_frame
	_check(
		em.get_soul_balance() == 10
		and em.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(MEDIUM_C) == 3
		and em.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(SMALL_C) == 1
		and em.get_expedition_consumable_snapshot().consumables.total_carried_count == 5
		and med_rd.medical_supply_claimed,
		"场景 B 制作中型 ×2（20→10 魂）并领取免费小型 ×1 后运行时未装备计数正确"
	)
	_press_key(KEY_ESCAPE)
	for i in 3:
		await process_frame

	# Tab 探索背包展示新制作与领取血针，手动装备到空快捷槽 2，原槽 1 不被自动覆盖
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	var menu = em.player_menu
	_check(em._player_menu_open and menu.visible, "场景 B Tab 打开探索菜单")
	_click_control(menu.get_node("%ConsumableCategoryButton"))
	await process_frame
	_check(
		_find_menu_row(menu, MEDIUM_C) != null and _find_menu_row(menu, SMALL_C) != null
		and String(menu.get_node("%Weight").text) == "5 / 8 件",
		"新制作的中型与新领取的小型血针均在探索消耗品背包列表展示且计数为 5/8"
	)
	_click_control(_find_menu_row(menu, MEDIUM_C))
	await process_frame
	_click_control(menu.get_node("%Slot2"))
	await process_frame
	_click_control(menu.get_node("%EquipSlotButton"))
	await process_frame
	var cs_eq = em.get_expedition_consumable_snapshot().consumables
	_check(cs_eq.slots[1] == MEDIUM_C and cs_eq.slots[0] == SMALL_C and cs_eq.get_backpack_unequipped_quantity(MEDIUM_C) == 2 and cs_eq.total_carried_count == 5, "手动装备新制中型到空槽 2：槽 1 不变、总携带不变、未装备 MEDIUM 3→2")
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	_check(not em._player_menu_open and world.player_visual.current_mode == "explore", "Tab 关闭探索背包恢复探索")

	# 探索受伤后使用未装备新制血针恢复正确 HP（40 + 30 = 70）
	em._expedition_player_data.commit_battle_health(40.0)
	var ex_heal = em.use_exploration_consumable(ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(MEDIUM_C, em.get_expedition_consumable_snapshot().consumables.revision))
	_check(ex_heal.success and is_equal_approx(ex_heal.snapshot.current_hp, 70.0) and ex_heal.snapshot.consumables.total_carried_count == 4, "探索使用新制中型血针恢复 40→70 HP（+30）")

	# 真实战斗：选牌窗口点击 Slot2 使用装备的新血针、共享冷却 40、战斗中不能经医疗补充、冷却不被制作重置
	var room_b: RoomData = _find_enemy_room([])
	_check(room_b != null and room_b.get_cell_count() == 1 and room_b.get_configured_enemy_count() == 1, "场景 B 找到独立单敌房进入真实战斗")
	if room_b == null or not await _enter_real_battle(room_b):
		return false
	var bm = em.battle_manager
	_check(not em._medical_open and not med_panel.visible and world.get_active_interaction_target() == null, "战斗中医疗面板关闭且无探索交互目标")
	_check(await _wait_until(func() -> bool: return bm.is_battle_consumable_window_open(), 600, false), "战斗选牌窗口开放可用药")

	# 战斗中直接调用医疗交易与领取（绕过按钮）均拒绝且零变更
	var bag_battle_before: Dictionary = _uneq_dict(em.get_expedition_consumable_snapshot().consumables)
	var slots_battle_before: Array = em.get_expedition_consumable_snapshot().consumables.slots.duplicate()
	var soul_battle_before: int = em.get_soul_balance()
	var rev_battle: int = em.get_expedition_consumable_snapshot().consumables.revision
	em._on_medical_craft_requested(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, rev_battle, 0))
	em._on_medical_claim_requested(rev_battle)
	_check(_uneq_dict(em.get_expedition_consumable_snapshot().consumables) == bag_battle_before and em.get_expedition_consumable_snapshot().consumables.slots == slots_battle_before and em.get_soul_balance() == soul_battle_before and not em._medical_open, "战斗中提交医疗制作与领取均被拒且库存/魂/槽位完全不变")
	_check_exp_ops_blocked("05D 场景 B 战斗中禁止快捷栏补装备与探索用药")

	_set_combat_hp_direct(bm.entity_manager.player_entity, 40.0)
	await process_frame
	var medium_def = _catalog.get_consumable(MEDIUM_C)
	var medium_cd: int = medium_def.get_cooldown_duration()
	var t_before_slot: int = bm.timeline.current_time
	_click_control(bm.combat_hud.quick_slot_bar.get_node("Slot2"))
	_check(
		is_equal_approx(_combat_hp(bm), 70.0)
		and em.get_expedition_consumable_snapshot().consumables.slots[1] == &""
		and em.get_expedition_consumable_snapshot().consumables.slots[0] == SMALL_C
		and bm.get_battle_cooldown_remaining(&"healing") == medium_cd and medium_cd == 40
		and bm.timeline.current_time == t_before_slot,
		"战斗中点击 Slot2 使用新装备中型血针：40→70 HP、清槽 1、共享冷却 40、不推进逻辑时间"
	)
	# 共享冷却期间其他槽拒绝；尝试医疗制作失败也不重置或刷新冷却
	em._on_medical_craft_requested(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, em.get_expedition_consumable_snapshot().consumables.revision, 0))
	var cd_after_reject: int = bm.get_battle_cooldown_remaining(&"healing")
	_check(cd_after_reject == medium_cd and em.get_soul_balance() == soul_battle_before, "战斗中医疗制作失败不重置/刷新共享治疗冷却且不扣魂")
	var use_slot0_cd = bm.request_battle_consumable_use(ExpConsumableContracts.BattleConsumableUseRequest.for_slot(0))
	_check(not use_slot0_cd.success and em.get_expedition_consumable_snapshot().consumables.slots[0] == SMALL_C and bm.get_battle_cooldown_remaining(&"healing") == medium_cd, "共享冷却中槽 0 小型血针不能使用且槽位保留")

	if not await _win_current_battle():
		return false
	var hp_post_battle: float = em.get_expedition_consumable_snapshot().current_hp
	_check(is_equal_approx(hp_post_battle, 70.0), "场景 B 战斗胜利将治疗后 HP 70 写回远征模型（实际 %.2f）" % hp_post_battle)

	# 战后重访同一医疗设施：免费补给不重抽仍为已领取；HP 快照显示 70/100；可继续消耗剩余魂制作
	await _move_to_med_facility(med_fac)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(em._medical_open and String(med_panel.get_node("%HpLabel").text).contains("70 / 100") and med_panel.get("_snapshot").free_supply_state == &"claimed" and med_rd.medical_supply_id == SMALL_C, "战后重访同一医疗设施：HP 显示 70/100 且免费补给仍为已领取不重抽")
	# 剩余 10 魂全用于小型批量制作（当前携带 3/8，小 max = min(5 容量, 5 魂数) = 5）
	_click_control(_med_05d_row(med_panel, SMALL_C))
	await process_frame
	_click_control(med_panel.get_node("%MaxButton"))
	_check(int(med_panel.get("_quantity")) == 5, "战后剩余 10 魂、携带 3/8 时小型最大可制作 5 支")
	var soul_before_post_craft: int = em.get_soul_balance()
	_click_control(med_panel.get_node("%CraftButton"))
	await process_frame
	_check(em.get_soul_balance() == soul_before_post_craft - 10 and em.get_expedition_consumable_snapshot().consumables.total_carried_count == 8 and em.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(SMALL_C) == 6, "战后继续用剩余魂批量制作 5 支小型：精确扣除 10 魂、携带满 8/8、未装备小型达 6（魂 %d→%d）" % [soul_before_post_craft, em.get_soul_balance()])
	_press_key(KEY_ESCAPE)
	for i in 3:
		await process_frame

	# 成功撤离：新制与领取且未使用的血针随背包带回，无需放入转化储物箱；仓库不增发；重复结算不重复发放
	var cs_pre_ext = em.get_expedition_consumable_snapshot().consumables
	var exp_bag: Dictionary = _uneq_dict(cs_pre_ext)
	var exp_slots: Array = cs_pre_ext.slots.duplicate()
	_check(cs_pre_ext.total_carried_count == 8 and int(_storage_box()["quantities"].get(SMALL_C, 0)) == 0 and int(_storage_box()["quantities"].get(MEDIUM_C, 0)) == 0, "撤离前最终携带 8 件且转化储物箱内没有任何血针（无需转存）")
	await _reset_player_to_initial_room()
	await _move_to_extraction()
	_check(world.get_active_interaction_target() == world.get_current_extraction_facility(), "撤离设施成为当前 F 目标")
	_press_key(KEY_F)
	if not await _wait_scene(BASE_PATH):
		_check(false, "05D 成功撤离切回 Base")
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var cs_ext = _entry.get_consumable_snapshot()
	_check(not _entry.was_expedition_active() and _uneq_dict(cs_ext) == exp_bag and _slots_equal(cs_ext.slots, exp_slots) and cs_ext.total_carried_count == 8, "成功撤离把包含远征新制作与领取血针的最终背包和四槽写回长期档（槽 1 已用不恢复）")
	_check(cs_ext.get_warehouse_quantity(SMALL_C) == 4 and cs_ext.get_warehouse_quantity(MEDIUM_C) == 3 and cs_ext.get_warehouse_quantity(LARGE_C) == 2 and cs_ext.get_warehouse_quantity(SPECIAL_C) == 2, "成功撤离不额外增加基地仓库消耗品库存")
	_check(_material_map(_warehouse()) == {WOOD: 7, IRON: 9, STEEL: 5, LEATHER: 6, CLOTH: 11}, "成功撤离不改动基地仓库材料")
	var dup_s = Settlement.new(777777, "", {}, exp_bag, exp_slots)
	_check(not _entry.commit_extraction(dup_s) and _uneq_dict(_entry.get_consumable_snapshot()) == exp_bag, "撤离提交完成后重复 commit_extraction 被拒且不重复发放血针")
	_check(_reload() and _uneq_dict(_entry.get_consumable_snapshot()) == exp_bag and _slots_equal(_entry.get_consumable_snapshot().slots, exp_slots), "成功撤离结果写盘后重读保持一致")

	# 死亡：本次新制作与领取且剩余的随身血针按既有规则全部失去，已使用不返还，仓库不变
	_check(await _seed_and_start_med_expedition({SMALL_C: 4, MEDIUM_C: 3, LARGE_C: 2, SPECIAL_C: 2}, {SMALL_C: 1}, [MEDIUM_C, &"", &"", &""]), "死亡用例重新预置并出征")
	if not await _setup_med_fixed_map(5, SMALL_C, 2, "death-seed5", 1):
		return false
	em = _exp_manager
	world = em.world_manager
	med_rd = world.room_set.get_medical_rooms()[0]
	med_fac = world.get_medical_facility_for_room(med_rd)
	med_panel = em.medical_panel
	_set_runtime_med_soul(12)
	await _move_to_med_facility(med_fac)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_click_control(_med_05d_row(med_panel, LARGE_C))
	await process_frame
	_click_control(med_panel.get_node("%CraftButton"))
	await process_frame
	_click_control(med_panel.get_node("%ClaimButton"))
	await process_frame
	_check(
		em.get_soul_balance() == 3 and em.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(LARGE_C) == 1
		and em.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(SMALL_C) == 2
		and med_rd.medical_supply_claimed,
		"死亡用例在远征内制作 1 支大型并领取 1 支小型备用（总携带 4/8）"
	)
	_press_key(KEY_ESCAPE)
	for i in 3:
		await process_frame
	var room_d: RoomData = _find_enemy_room([])
	_check(room_d != null and await _enter_real_battle(room_d), "死亡用例真实进入战斗")
	if not await _lose_current_battle():
		return false
	_click_control(em.result_ui.get("restart_button"))
	if not await _wait_scene(BASE_PATH):
		_check(false, "死亡确认后切回 Base")
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var cs_dead = _entry.get_consumable_snapshot()
	_check(
		not _entry.was_expedition_active() and cs_dead.total_carried_count == 0 and cs_dead.backpack_unequipped_items.is_empty()
		and _slots_equal(cs_dead.slots, [&"", &"", &"", &""]),
		"死亡结算清空全部随身消耗品（本次制作大型与领取小型及出征余针均不带回、已用不返还）"
	)
	_check(cs_dead.get_warehouse_quantity(SMALL_C) == 4 and cs_dead.get_warehouse_quantity(MEDIUM_C) == 3 and cs_dead.get_warehouse_quantity(LARGE_C) == 2 and cs_dead.get_warehouse_quantity(SPECIAL_C) == 2 and _material_map(_warehouse()) == {WOOD: 7, IRON: 9, STEEL: 5, LEATHER: 6, CLOTH: 11}, "死亡只清空随身消耗品，基地仓库血针与材料完全不变")
	_check(not _entry.commit_expedition_loss() and _reload() and _entry.get_consumable_snapshot().total_carried_count == 0, "死亡损失落盘后重复 commit_expedition_loss 被拒且重读一致")

	# 主动放弃边界：当前工程尚无正式主动放弃玩家入口；分别验证底层共享损失提交与既有开发调试 L（不混同）
	# 1) 底层 PlayerLoadoutSystem.commit_expedition_loss()（死亡与未来正式放弃共用的底层结算）：
	#    在含本次新制血针的运行中直接提交，清空长期档出征背包/槽并清 active，仓库与材料不变且不可重复提交。
	_check(await _seed_and_start_med_expedition({SMALL_C: 6, MEDIUM_C: 2}, {SMALL_C: 2}, [SMALL_C, &"", &"", &""]), "底层损失边界用例预置并出征")
	_check(await _setup_med_fixed_map(5, SMALL_C, 2, "loss-layer-seed5", 1), "底层损失边界用例地图就绪")
	var soul_saved_loss: int = _warehouse().soul
	# 在局内用掉/制作部分消耗品使运行时不同于出征值
	_exp_manager.add_soul(4)
	_exp_manager._expedition_player_data.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, _exp_manager._expedition_player_data.get_consumable_revision()))
	_check(_entry.was_expedition_active(), "底层损失提交前 active=true")
	_check(_entry.commit_expedition_loss(), "底层 commit_expedition_loss 首次提交成功（正式放弃未来复用此规则）")
	_check(not _entry.was_expedition_active() and _entry.get_consumable_snapshot().total_carried_count == 0 and _entry.get_consumable_snapshot().slots == [&"", &"", &"", &""], "底层损失提交清空长期随身背包与四槽并清 active")
	_check(not _entry.commit_expedition_loss() and _entry.get_consumable_snapshot().get_warehouse_quantity(SMALL_C) == 6 and _entry.get_consumable_snapshot().get_warehouse_quantity(MEDIUM_C) == 2 and _warehouse().soul == soul_saved_loss, "重复底层损失提交被拒且仓库血针与魂不变")
	_check(await _return_clean_to_base(), "底层损失用例调试返回 Base 清理场景")

	# 2) 既有开发调试 L（明确非正式主动放弃）：保留出征背包/槽快照、仅清 active、不带入局内新制血针、不结算战利品。
	_check(await _seed_and_start_med_expedition({SMALL_C: 4, MEDIUM_C: 2}, {SMALL_C: 2}, [MEDIUM_C, &"", &"", &""]), "调试 L 用例预置并出征")
	var dep_bag_l: Dictionary = {SMALL_C: 2}
	var dep_slots_l: Array = [MEDIUM_C, &"", &"", &""]
	_check(await _setup_med_fixed_map(5, SMALL_C, 2, "debugL-seed5", 1), "调试 L 用例地图就绪")
	_exp_manager.add_soul(4)
	_exp_manager._expedition_player_data.craft_medical_consumable(ExpConsumableContracts.MedicalCraftRequest.new(SMALL_C, 1, _exp_manager._expedition_player_data.get_consumable_revision()))
	_check(_exp_manager.get_expedition_consumable_snapshot().consumables.get_backpack_unequipped_quantity(SMALL_C) == 3, "调试 L 前局内新制 1 支小型使运行时未装备小型为 3（区别于出征 2）")
	_press_key(KEY_L)
	if not await _wait_scene(BASE_PATH):
		_check(false, "调试 L 切回 Base")
		return false
	_exp = null
	_exp_manager = null
	_base = current_scene as Node3D
	var cs_debug_l = _entry.get_consumable_snapshot()
	_check(
		not _entry.was_expedition_active() and _uneq_dict(cs_debug_l) == dep_bag_l and _slots_equal(cs_debug_l.slots, dep_slots_l)
		and cs_debug_l.get_warehouse_quantity(SMALL_C) == 4 and cs_debug_l.get_warehouse_quantity(MEDIUM_C) == 2,
		"调试 L（开发调试路径，非正式主动放弃）只清 active 并保留出征快照，不带入局内新增血针、不改仓库"
	)
	return true


# ---------------------------------------------------------------------------
# 第 06 批 06C：多武器武器架整备 -> 出征配置摘要 -> 正式确认 -> 真实战斗牌组来源 -> 返回基地保留
# 以及新出征门禁、确认期间变更复核、写盘失败重试和活动标记恢复兼容。
# ---------------------------------------------------------------------------

func _make_ordered_weapon06(combat_ids: Array, reserve_ids: Array) -> WeaponInstance:
	var tpl: WeaponData = root.get_node("AllWeaponData").get_weapon(3001)
	var cards_db: Dictionary = root.get_node("AllCardData").get_cards()
	var w := WeaponInstance.new(3001, tpl)
	for id_value in combat_ids:
		w.combat_deck.add_card(CardInstance.new(int(id_value), cards_db[int(id_value)]))
	for id_value in reserve_ids:
		w.reserve_deck.add_card(CardInstance.new(int(id_value), cards_db[int(id_value)]))
	return w


func _weapon_deck_uids06(weapon: WeaponInstance, combat: bool) -> Array[String]:
	var out: Array[String] = []
	if weapon == null:
		return out
	var deck: CardContainer = weapon.combat_deck if combat else weapon.reserve_deck
	for c in deck.get_cards():
		out.append(c.unique_id)
	return out


func _saved_weapon_entry06(weapon_uid: String) -> Dictionary:
	for entry in _saved_module().get("owned_weapons", []):
		if entry is Dictionary and String(entry.get("unique_id", "")) == weapon_uid:
			return entry
	return {}


func _saved_deck_uids06(weapon_uid: String, deck_key: String) -> Array:
	var raw_w := _saved_weapon_entry06(weapon_uid)
	var out: Array = []
	if raw_w.is_empty():
		return out
	var deck: Dictionary = raw_w.get(deck_key, {})
	for entry in deck.get("cards", []):
		out.append(String(entry.get("unique_id", "")))
	return out


func _commit_06_profile(
	weapons_list: Array, current_uid: String, loot_map: Dictionary = {},
	bag_map: Dictionary = {}, slots_arr: Array = [&"", &"", &"", &""], active_flag: bool = false
) -> bool:
	var candidate := Profile.new()
	candidate.warehouse_limit_grams = CONFIG.initial_warehouse_limit_grams
	candidate.carried_limit_grams = 2000
	candidate.storage_limit_grams = 5000
	candidate.current_weapon_uid = current_uid
	candidate.expedition_was_active = active_flag
	for w in weapons_list:
		candidate.owned_weapons.append(w.clone())
	for k in loot_map:
		candidate.warehouse_loot[StringName(k)] = int(loot_map[k])
	for k in bag_map:
		candidate.backpack_consumables[StringName(k)] = int(bag_map[k])
	candidate.quick_slots = [&"", &"", &"", &""]
	for i in mini(slots_arr.size(), 4):
		candidate.quick_slots[i] = StringName(slots_arr[i])
	return _player._commit(candidate)


func _enter_base_for_06() -> bool:
	if current_scene != null and current_scene.scene_file_path == BASE_PATH:
		_base = current_scene as Node3D
		_exp = null
		_exp_manager = null
		return true
	var ok := await _return_clean_to_base()
	if not ok:
		_check(_gm.start_game(), "06 经 GameManager.start_game 进入基地")
		ok = await _wait_scene(BASE_PATH)
		_base = current_scene as Node3D
		_exp = null
		_exp_manager = null
	return ok and _base != null


func _rack_find_row06(panel: Control, list_name: String, weapon_uid: String) -> Button:
	var container: Node = panel.get_node(list_name)
	for child in container.get_children():
		if child.has_meta("weapon_uid") and String(child.get_meta("weapon_uid")) == weapon_uid:
			return child as Button
	return null


func _right_click06(view: Control) -> void:
	if view == null or not is_instance_valid(view):
		_check(false, "06 右键卡牌目标无效")
		return
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.device = 16
		event.position = view.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = down
		root.push_input(event, true)
	await process_frame


func _wait_exp_data_ready06() -> bool:
	var ok: bool = await _wait_until(func() -> bool:
		if not is_instance_valid(_exp) or current_scene != _exp or _exp.scene_file_path != EXPEDITION_PATH:
			return false
		var em = _exp.get("_expedition_manager")
		return em != null and em.get("_expedition_player_data") != null and bool(em.get("_deck_initialized")) and em.get("world_manager") != null and int(em.get("world_manager").get("current_state")) == _world_explore
	, 2400, true)
	if ok:
		_exp_manager = _exp.get("_expedition_manager")
		await process_frame
	return ok


func _wait_base_ready06() -> bool:
	var ok := await _wait_scene(BASE_PATH)
	_base = current_scene as Node3D if ok else null
	_exp = null
	_exp_manager = null
	if ok:
		await process_frame
		await process_frame
	return ok


func _scenario_weapon_rack_expedition_06() -> bool:
	_note("第 06 批：武器架整备与真实出征战斗链路")
	var p1 := await _part06_rack_to_battle()
	if not p1:
		return false
	var p2 := await _part06_departure_gates()
	if not p2:
		return false
	var p3 := await _part06_confirmation_recheck_and_retry()
	if not p3:
		return false
	_w06_completed = true
	return true


func _part06_rack_to_battle() -> bool:
	var w_a := _make_ordered_weapon06([1001, 1002, 1003, 1004, 1005], [2001, 2002])
	var w_b := _make_ordered_weapon06([1005, 1003, 1001, 2001, 2002, 1002], [2001, 2002, 1004])
	var w_c := _make_ordered_weapon06([1002, 1002, 1001], [1005])
	_check(w_a.unique_id != w_b.unique_id and w_b.unique_id != w_c.unique_id, "06 同型号多把武器实例 UID 互不相同")
	_check(_commit_06_profile([w_a, w_b, w_c], w_a.unique_id, {}, {SMALL_C: 2}, [SMALL_C, &"", &"", &""], false), "06 写入含 3 把独立武器的隔离档")
	_check(await _enter_base_for_06(), "06 主链路从 Base 开始")

	var a_before: Dictionary = w_a.to_dictionary()
	var c_before: Dictionary = w_c.to_dictionary()
	var b_orig_combat := _weapon_deck_uids06(w_b, true)
	var b_orig_reserve := _weapon_deck_uids06(w_b, false)
	var ui = _base.get("base_ui")
	var editor_area: Area3D = _base.get("editor_area")
	await _move_base_player_to(editor_area)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	var panel: Control = ui.get_node("%WeaponRackPanel")
	_check(_base.get("_modal") == _base_script.Modal.DECK_EDITOR and panel.visible, "06-1 基地武器架 F 打开武器架面板")
	_check(panel.get_selected_weapon_uid() == w_a.unique_id and String(panel.get_node("%CapacityLabel").text) == "架位 2/4", "06-1 默认选中当前装备 A 且架位 2/4")

	# 选择 B 仅查看，随后在 B 上调整双牌组（备用->实战、实战->备用）。
	var row_b := _rack_find_row06(panel, "%RackList", w_b.unique_id)
	_check(row_b != null, "06-1 架上列表存在武器 B 行")
	_click_control(row_b)
	await process_frame
	_check(panel.get_selected_weapon_uid() == w_b.unique_id and String(_player._module.current.current_weapon_uid) == w_a.unique_id, "06-1 单击选择 B 未自动装备（装备仍为 A）")

	var deck_ed: Control = panel.get_node("%DeckEditor")
	_check(deck_ed.get_weapon_instance() != null and deck_ed.get_weapon_instance().unique_id == w_b.unique_id and deck_ed.get_node("%CombatGrid").get_child_count() == 6 and deck_ed.get_node("%ReserveRow").get_child_count() == 3, "06-1 右侧显示 B 的双牌组 6/3")

	var first_reserve_view: Control = deck_ed.get_node("%ReserveRow").get_child(0)
	var moved_res_to_combat: String = b_orig_reserve[0]
	await _right_click06(first_reserve_view)
	var expected_b_combat_1: Array[String] = b_orig_combat.duplicate()
	expected_b_combat_1.append(moved_res_to_combat)
	var expected_b_reserve_1: Array[String] = [b_orig_reserve[1], b_orig_reserve[2]]
	_check(_weapon_deck_uids06(_player.get_owned_weapon_snapshot(w_b.unique_id), true) == expected_b_combat_1 and _weapon_deck_uids06(_player.get_owned_weapon_snapshot(w_b.unique_id), false) == expected_b_reserve_1, "06-1 B 备用移入实战成功且追加到末尾")

	await _right_click06(deck_ed.get_node("%CombatGrid").get_child(0))
	var expected_b_combat: Array[String] = []
	for i in range(1, b_orig_combat.size()):
		expected_b_combat.append(b_orig_combat[i])
	expected_b_combat.append(moved_res_to_combat)
	var expected_b_reserve: Array[String] = [b_orig_reserve[1], b_orig_reserve[2], b_orig_combat[0]]
	var b_after_edit: WeaponInstance = _player.get_owned_weapon_snapshot(w_b.unique_id)
	_check(_weapon_deck_uids06(b_after_edit, true) == expected_b_combat and _weapon_deck_uids06(b_after_edit, false) == expected_b_reserve, "06-1 B 实战移回备用成功且顺序精确符合预期")
	_check(String(_player._module.current.current_weapon_uid) == w_a.unique_id and _player.get_owned_weapon_snapshot(w_a.unique_id).to_dictionary() == a_before and _player.get_owned_weapon_snapshot(w_c.unique_id).to_dictionary() == c_before, "06-1 编辑 B 不改变装备 A，也不改 A/C 牌组")
	_check(_saved_deck_uids06(w_b.unique_id, "combat_deck") == expected_b_combat and _saved_deck_uids06(w_b.unique_id, "reserve_deck") == expected_b_reserve and String(_saved_module().get("current_weapon_uid")) == w_a.unique_id, "06-1 B 的双牌组修改与顺序已立即写盘而装备仍指向 A")

	# 点击「装备所选武器」正式换装 B 并关闭武器架。
	_click_control(panel.get_node("%EquipButton"))
	await process_frame
	var b_committed: Dictionary = b_after_edit.to_dictionary()
	_check(_player.get_weapon_snapshot() != null and _player.get_weapon_snapshot().unique_id == w_b.unique_id and String(_saved_module().get("current_weapon_uid")) == w_b.unique_id, "06-1 点击装备后当前装备与存档均为 B")
	_check(_player.get_owned_weapon_snapshot(w_b.unique_id).to_dictionary() == b_committed and _ui_owned_count06() == 3, "06-1 换装后 B 牌组与卡牌 UID 完全未重置且持有总数仍为 3")
	_press_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and not panel.visible and _base_controls_restored(), "06-1 武器架 Esc 关闭并恢复基地探索控制")

	# 真实远征入口打开确认窗并核对摘要。
	await _move_base_player_to(_base.get("entrance_area"))
	_press_key(KEY_F)
	await process_frame
	await process_frame
	var dialog: ConfirmationDialog = ui.get_node("%ExpeditionConfirmation")
	_check(_base.get("_modal") == _modal_from_base06("EXPEDITION") and dialog.visible, "06-2 F 打开远征入口确认窗")
	var prep = _entry.get_expedition_preparation_snapshot()
	_check(prep != null and prep.current_weapon_uid == w_b.unique_id and prep.weapon_display_label == "testweapon 02", "06-2 出征摘要装备武器为 B 且稳定编号 02")
	_check(
		dialog.dialog_text.contains(prep.weapon_display_label)
		and dialog.dialog_text.contains("实战牌组：6 / 20") and dialog.dialog_text.contains("备用牌组：3")
		and dialog.dialog_text.contains("携带消耗品：3 / 8") and dialog.dialog_text.contains("随身承重上限：2 kg")
		and dialog.dialog_text.contains("转化箱上限：5 kg") and dialog.dialog_text.contains("是否确认进入远征？")
		and not dialog.get_ok_button().disabled and prep.can_depart,
		"06-2 出征确认摘要的武器、牌组、消耗品与 kg 上限全部来自真实快照"
	)

	dialog.get_ok_button().pressed.emit()
	var departed := await _wait_scene(EXPEDITION_PATH)
	_check(departed, "06-3 确认出征正式切换到 ExpeditionSystem")
	if not departed:
		return false
	_exp = current_scene
	_exp_manager = _exp.get("_expedition_manager")
	if not await _wait_exp_data_ready06():
		_check(false, "06-3 远征玩家数据初始化就绪")
		return false

	var exp_weapon: WeaponInstance = _exp_manager.get_expedition_weapon()
	_check(exp_weapon != null and exp_weapon.unique_id == w_b.unique_id and exp_weapon != _player._module.current.get_current_weapon(), "06-3 远征持有 B 的武器实例 UID 且为独立副本对象")
	_check(_weapon_deck_uids06(exp_weapon, true) == expected_b_combat and _weapon_deck_uids06(exp_weapon, false) == expected_b_reserve, "06-3 远征双牌组实例 UID 与顺序和基地调整结果完全一致")
	var expected_card_ids: Array = []
	for uid_value in expected_b_combat:
		expected_card_ids.append(int(_card_id_of_uid06(b_committed, uid_value)))
	var actual_card_ids: Array = []
	for c in exp_weapon.combat_deck.get_cards():
		actual_card_ids.append(c.card_id)
	_check(actual_card_ids == expected_card_ids, "06-3 远征实战牌组 card_id 序列顺序一致")
	var a_all_uids := _weapon_deck_uids06(w_a, true) + _weapon_deck_uids06(w_a, false)
	var c_all_uids := _weapon_deck_uids06(w_c, true) + _weapon_deck_uids06(w_c, false)
	var b_all_uids := expected_b_combat + expected_b_reserve
	var foreign_in_exp := 0
	for u in (_weapon_deck_uids06(exp_weapon, true) + _weapon_deck_uids06(exp_weapon, false)):
		if not b_all_uids.has(u) or a_all_uids.has(u) or c_all_uids.has(u):
			foreign_in_exp += 1
	_check(foreign_in_exp == 0, "06-3 远征武器中没有任何 A/C 或其他来源卡牌 UID 混入")
	_check(_player.get_owned_weapon_snapshot(w_b.unique_id).to_dictionary() == b_committed, "06-3 出征副本独立于基地长期 B 数据")

	var epd = _exp_manager.get("_expedition_player_data")
	_check(epd.get_wallet().get_soul_balance() == 0 and epd.get_earned_soul() == 0, "06-3 初始随身魂与本局累计魂均为 0")
	var slots_now: Array = epd.get_quick_slots_snapshot()
	_check(String(slots_now[0]) == String(SMALL_C) and int(epd.get_backpack_consumables_snapshot().get(SMALL_C, 0)) == 2, "06-3 消耗品背包与四槽副本按出征状态保留传递")

	# 进入真实战斗并核对抽牌/手牌/弃牌堆全部来自 B 的实战牌组，不含备用或其他武器。
	var room := _find_enemy_room([])
	_check(room != null, "06-4 找到真实可战敌人房")
	if room == null:
		return false
	var entered := await _enter_real_battle(room)
	_check(entered, "06-4 进入真实战斗 BATTLE")
	if not entered:
		return false
	var cm = _exp_manager.battle_manager.card_manager
	var all_rc: Array = []
	all_rc.append_array(cm.hand_pile)
	all_rc.append_array(cm.draw_pile)
	all_rc.append_array(cm.discard_pile)
	var battle_src_uids: Array = []
	for rc in all_rc:
		battle_src_uids.append(String(rc.source_instance_uid))
	var expected_sorted := expected_b_combat.duplicate()
	expected_sorted.sort()
	battle_src_uids.sort()
	_check(battle_src_uids == expected_sorted and battle_src_uids.size() == expected_b_combat.size(), "06-4 战斗手牌+抽牌堆+弃牌堆精确等于 B 的实战牌组实例集合（无备用/无其他武器）")
	var reserve_in_battle := 0
	for u in expected_b_reserve:
		if battle_src_uids.has(u):
			reserve_in_battle += 1
	_check(reserve_in_battle == 0, "06-4 备用牌组实例没有直接进入战斗抽牌池")

	_check(await _win_current_battle(), "06-4 真实战斗胜利并返回探索")

	# 远征工作台共享编辑器回归：调整仅写远征副本，会话校验不放松；Tab 只读页同步。
	await _test_workbench_and_tab_in_exp06()

	# 返回基地后核对非出征武器完整、B 基地长期牌组不被本批写回。
	_check(await _return_clean_to_base(), "06-5 从远征返回基地")
	if _base == null or current_scene != _base:
		_check(await _wait_base_ready06(), "06-5 返回基地场景就绪")
	_check(_ui_owned_count06() == 3 and String(_player._module.current.current_weapon_uid) == w_b.unique_id and not _player.was_expedition_active(), "06-5 回基地后 3 把武器全部保留且装备仍为 B、活动标记已清")
	_check(_player.get_owned_weapon_snapshot(w_a.unique_id).to_dictionary() == a_before and _player.get_owned_weapon_snapshot(w_c.unique_id).to_dictionary() == c_before, "06-5 非出征武器 A/C 实例与双牌组完整保留未变")
	_check(_player.get_owned_weapon_snapshot(w_b.unique_id).to_dictionary() == b_committed, "06-5 B 在基地的长期牌组未被远征战斗/工作台直接写回（第 08 批边界）")
	_check(_reload(), "06-5 回基地后重读隔离档成功")
	_check(_ui_owned_count06() == 3 and String(_player._module.current.current_weapon_uid) == w_b.unique_id and _weapon_deck_uids06(_player.get_owned_weapon_snapshot(w_b.unique_id), true) == expected_b_combat, "06-5 重读档后多武器实例与 B 牌组顺序完整")
	return true


func _modal_from_base06(modal_name: String) -> int:
	return int(_base_script.Modal[modal_name])


func _ui_owned_count06() -> int:
	return int(_player._module.current.owned_weapons.size())


func _card_id_of_uid06(raw_w: Dictionary, card_uid: String) -> int:
	for key in ["combat_deck", "reserve_deck"]:
		for entry in raw_w.get(key, {}).get("cards", []):
			if String(entry.get("unique_id", "")) == card_uid:
				return int(entry.get("card_id", 0))
	return 0


func _test_workbench_and_tab_in_exp06() -> void:
	var em = _exp_manager
	var opened_wb: bool = em.open_workbench()
	_check(opened_wb and em.is_workbench_open() and em.card_workbench.visible, "06-工作台 正式工作台可正常打开")
	if not opened_wb:
		return
	var wb = em.card_workbench
	wb.get_node("%Adjust").pressed.emit()
	var editor = wb.get_node("%DeckEditor")
	_check(int(wb.get("screen")) == int(wb.Screen.ADJUST_EDITOR) and editor.visible and int(editor.get("display_mode")) == 2, "06-工作台 ADJUST_EDITOR 使用共享编辑器 EXPEDITION_EDIT 模式")
	var exp_combat_before := int(em.get_player_deck().size())
	if editor.get_node("%CombatGrid").get_child_count() > 0 and exp_combat_before > 0:
		# 工作台内部直接调用容器转移（不经 Base 右键路径），验证原 EXPEDITION_EDIT 回调分支。
		editor._on_transfer_requested("combat_deck", String(editor.get_node("%CombatGrid").get_child(0).get("card_uid")), int(editor.get("session_id")))
		_check(int(em.get_player_deck().size()) == exp_combat_before - 1 and int(em.get_player_reserve_deck().size()) >= 1 and editor.get_node("%CombatGrid").get_child_count() == exp_combat_before - 1, "06-工作台 EXPEDITION_EDIT 容器转移与界面刷新正常")

	# 不匹配会话的武器传入 setup_editor 必须拒绝（会话校验未削弱）。
	var wrong_weapon: WeaponInstance = _player.get_weapon_snapshot().clone()
	_check(wrong_weapon != em.get_workbench_session().get_weapon_instance(), "06-工作台 确认测试传入不同对象引用")
	_check(not editor.setup_editor(wrong_weapon, 2, em.get_workbench_session()) and not editor.visible, "06-工作台 setup_editor 拒绝与当前会话不匹配的对象引用")
	wb._back_to_menu()
	wb.get_node("%Delete").pressed.emit()
	_check(int(wb.get("screen")) == int(wb.Screen.DELETE_EDITOR) and editor.visible and int(editor.get("display_mode")) == 3 and editor.get_node("%CombatGrid").get_child_count() == em.get_player_deck().size(), "06-工作台 DELETE_SELECT 模式正常填充")
	wb._back_to_menu()
	em.close_workbench()
	_check(not em.is_workbench_open() and not wb.visible and wb.has_valid_context() == false and em.world_manager.player_visual.current_mode == "explore", "06-工作台 关闭后释放上下文并恢复探索控制")

	# 远征 Tab 菜单武器只读页显示当前远征实战牌组（工作台移牌后的 5 张）。
	_press_key(KEY_TAB)
	await process_frame
	await process_frame
	var pm_open: bool = bool(em.get("_player_menu_open"))
	_check(pm_open and em.player_menu.visible, "06-远征 Tab 打开远征玩家菜单")
	var menu = em.player_menu
	menu._show_weapon()
	await process_frame
	await process_frame
	var view_grid: Control = menu.get_node("%WeaponView").get_node("%CombatGrid")
	var tab_uids: Array = []
	for child in view_grid.get_children():
		tab_uids.append(String(child.get("card_uid")))
	_check(tab_uids == _weapon_deck_uids06(em.get_expedition_weapon(), true) and tab_uids.size() == em.get_player_deck().size(), "06-远征 Tab 只读页与远征实战牌组完全一致")
	_press_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	if bool(em.get("_player_menu_open")):
		em._close_player_menu(true)
		await process_frame
	_check(not bool(em.get("_player_menu_open")), "06-远征 Tab 菜单关闭")


func _part06_departure_gates() -> bool:
	_check(await _enter_base_for_06(), "06-门禁 从 Base 开始")
	var ui = _base.get("base_ui")
	var entrance_area: Area3D = _base.get("entrance_area")

	# 1) 无武器禁止新出征，UI 禁用确认且按钮请求也不出征。
	var w_tmp := _make_ordered_weapon06([1001, 1002], [1003])
	_check(_commit_06_profile([], "", {}, {}, [&"", &"", &"", &""], false) and _reload(), "06-门禁 零武器档读档成功")
	_check(_entry.get_expedition_block_reason().contains("没有可用武器") and _entry.prepare_expedition() == null and not _entry.get_expedition_preparation_snapshot().can_depart, "06-门禁 无武器业务层禁止新出征")
	await _open_entrance_f06()
	var dialog: ConfirmationDialog = ui.get_node("%ExpeditionConfirmation")
	_check(dialog.get_ok_button().disabled and String(dialog.dialog_text).contains("没有可用武器"), "06-门禁 无武器确认窗禁用确认按钮并显示原因")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	_check(current_scene == _base and not bool(_gm.get("_transition_in_progress")) and not bool(_base.get("_entry_requested")), "06-门禁 无武器即使发出确认信号也不启动远征")
	_base_press("ui_cancel")
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _base_controls_restored(), "06-门禁 无武器确认窗 Esc 正常返回探索")

	# 2) 实战牌组 0 张禁止新出征；允许在基地调整为空并保存；活动标记恢复不受阻。
	_check(_commit_06_profile([w_tmp], w_tmp.unique_id, {}, {}, [&"", &"", &"", &""], false), "06-门禁 写入临时武器")
	var empty_c := _make_ordered_weapon06([], [1001, 1002, 1003])
	_check(_commit_06_profile([empty_c], empty_c.unique_id, {}, {}, [&"", &"", &"", &""], false), "06-门禁 写入 0 张实战牌档")
	_check(_entry.get_expedition_block_reason().contains("实战牌组为空") and _entry.prepare_expedition() == null and _player.get_expedition_block_reason().contains("武器架"), "06-门禁 0 张实战牌给出武器架引导提示且 prepare 拒绝")
	await _open_entrance_f06()
	_check(dialog.get_ok_button().disabled and String(dialog.dialog_text).contains("实战牌组为空"), "06-门禁 0 张实战牌 UI 确认禁用并提示原因")
	_base_press("ui_cancel")
	await process_frame

	# 恢复标记存在且实战牌组 0 张时，prepare 与标记保存不拦截（中断恢复兼容）。
	_check(_commit_06_profile([empty_c], empty_c.unique_id, {}, {}, [&"", &"", &"", &""], true), "06-门禁 写入带活动标记且空实战牌组状态")
	_check(_entry.prepare_expedition() != null and _entry.prepare_expedition().source_weapon.combat_deck.get_cards().is_empty() and _entry.save_with_expedition_marker(true), "06-门禁 活动标记下 0 张实战牌恢复路径不被新出征限制拦截")
	_check(_reload() and _player.was_expedition_active() and _player.get_weapon_snapshot().combat_deck.get_cards().is_empty(), "06-门禁 活动空牌组重读不补卡、不清标记")

	# 3) 1 张实战牌允许、备用为空允许、未携带消耗品允许。
	var one_c := _make_ordered_weapon06([1001], [])
	_check(_commit_06_profile([one_c], one_c.unique_id, {}, {}, [&"", &"", &"", &""], false), "06-门禁 写入 1 张实战 + 0 备用 + 0 消耗品档")
	var prep1 = _entry.get_expedition_preparation_snapshot()
	_check(_entry.get_expedition_block_reason() == "" and _entry.prepare_expedition() != null and prep1.can_depart and prep1.combat_count == 1 and prep1.reserve_count == 0 and prep1.consumable_count == 0, "06-门禁 1 实战 + 空备用 + 无消耗品允许出征")
	_check(_entry.prepare_expedition().source_weapon.combat_deck.get_cards().size() == 1 and _entry.prepare_expedition().source_weapon.reserve_deck.get_cards().is_empty(), "06-门禁 prepare 副本准确携带 1 实战 0 备用且不自动补牌")

	# 4) 仓库超重仍阻止新出征并显示克数与分解台。
	var valid_w := _make_ordered_weapon06([1001, 1002], [])
	_check(_commit_06_profile([valid_w], valid_w.unique_id, {SHIELD: 10}, {}, [&"", &"", &"", &""], false), "06-门禁 写入超重仓库样本")
	_check(_entry.get_expedition_block_reason().contains("超重") and _entry.get_expedition_block_reason().contains("分解台") and _entry.prepare_expedition() == null and not _entry.get_expedition_preparation_snapshot().can_depart, "06-门禁 超重业务层阻止新出征")
	await _open_entrance_f06()
	_check(dialog.get_ok_button().disabled and String(dialog.dialog_text).contains("超重") and String(dialog.dialog_text).contains("分解台"), "06-门禁 超重 UI 确认禁用并显示超重与分解台")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	_check(current_scene == _base and _base.get("_modal") == _base_script.Modal.EXPEDITION, "06-门禁 超重确认不离开基地")
	_base_press("ui_cancel")
	await process_frame

	# 5) 取消出征不修改武器与存档；打开确认也不保存；长按 F 不直接确认。
	_check(_commit_06_profile([valid_w], valid_w.unique_id, {}, {SMALL_C: 1}, [&"", &"", &"", &""], false), "06-门禁 恢复可出征干净样本")
	var file_before_cancel := FileAccess.get_file_as_string(_path)
	var w_before_cancel: Dictionary = _player.get_weapon_snapshot().to_dictionary()
	await _move_base_player_to(entrance_area)
	_press_key(KEY_F)
	await process_frame
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION and FileAccess.get_file_as_string(_path) == file_before_cancel, "06-门禁 打开出征确认不写盘")
	for i in 3:
		var echo_ev := InputEventKey.new()
		echo_ev.keycode = KEY_F
		echo_ev.physical_keycode = KEY_F
		echo_ev.pressed = true
		echo_ev.echo = true
		root.push_input(echo_ev, true)
	_press_key(KEY_F)
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION and current_scene == _base and not bool(_gm.get("_transition_in_progress")) and not _player.was_expedition_active(), "06-门禁 长按 F echo 与普通重复 F 均不会在确认窗直接出征")
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _base_controls_restored(), "06-门禁 点击取消按钮关闭确认窗并恢复探索控制")
	_check(FileAccess.get_file_as_string(_path) == file_before_cancel and _player.get_weapon_snapshot().to_dictionary() == w_before_cancel and not _player.was_expedition_active(), "06-门禁 取消出征不修改武器与磁盘存档")
	return true


func _confirm_dialog06() -> ConfirmationDialog:
	return (_base.get("base_ui") as CanvasLayer).get_node("%ExpeditionConfirmation") as ConfirmationDialog


func _open_entrance_f06() -> void:
	if _base.get("_modal") != _base_script.Modal.NONE:
		_base_press("ui_cancel")
		await process_frame
	await _move_base_player_to(_base.get("entrance_area"))
	_press_key(KEY_F)
	await process_frame
	await process_frame


func _part06_confirmation_recheck_and_retry() -> bool:
	_check(await _enter_base_for_06(), "06-复核 从 Base 开始")
	var w_a := _make_ordered_weapon06([1001, 1002, 1003], [1005])
	var w_b := _make_ordered_weapon06([1005, 1004], [1002])
	_check(_commit_06_profile([w_a, w_b], w_a.unique_id, {}, {}, [&"", &"", &"", &""], false), "06-复核 准备 A/B 双武器样本")
	var dialog: ConfirmationDialog = _confirm_dialog06()

	# 1) 打开确认窗后装备变化 -> 确认时复核刷新摘要并要求重新确认，第二次确认才真正出征新武器。
	await _open_entrance_f06()
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION and String(dialog.dialog_text).contains("testweapon 01"), "06-复核 初始确认摘要显示武器 A (01)")
	# 外部通过正式 Entry 换装到 B（绕开当前确认窗 UI，模拟数据版本变化）。
	var eq_res = _entry.equip_weapon(RackContracts06.WeaponEquipRequest.new(w_b.unique_id, w_a.unique_id, int(_player._revision)))
	_check(eq_res.success and _entry.get_expedition_preparation_snapshot().revision != int(_base.get("_confirmation_revision")), "06-复核 外部换装使正式 revision 改变")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	await process_frame
	_check(current_scene == _base and not bool(_gm.get("_transition_in_progress")) and not bool(_base.get("_entry_requested")) and dialog.visible, "06-复核 首次点击发现版本变化不直接切场")
	_check(String(dialog.dialog_text).contains("testweapon 02") and String(dialog.dialog_text).contains("重新确认") and not dialog.get_ok_button().disabled, "06-复核 确认窗摘要已刷新为 B 并提示重新确认")
	dialog.get_ok_button().pressed.emit()
	var departed_recheck := await _wait_scene(EXPEDITION_PATH)
	_check(departed_recheck, "06-复核 第二次确认后按刷新后的 B 出征")
	if departed_recheck:
		_exp = current_scene
		_exp_manager = _exp.get("_expedition_manager")
		await _wait_exp_data_ready06()
		_check(_exp_manager.get_expedition_weapon() != null and _exp_manager.get_expedition_weapon().unique_id == w_b.unique_id, "06-复核 实际出征武器与刷新后摘要武器一致")
		_check(await _return_clean_to_base(), "06-复核 返回基地")

	# 2) 保存失败保留基地状态、允许重试；解除故障后原地再次确认成功。
	_check(_commit_06_profile([w_a, w_b], w_a.unique_id, {}, {}, [&"", &"", &"", &""], false), "06-重试 重置可出征样本")
	_check(await _enter_base_for_06(), "06-重试 回到基地")
	dialog = _confirm_dialog06()
	await _open_entrance_f06()
	var file_before_fail := FileAccess.get_file_as_string(_path)
	_check(DirAccess.make_dir_absolute(_path + ".tmp") == OK, "06-重试 创建 .tmp 目录模拟写盘失败")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	await process_frame
	_check(current_scene == _base and _base.get("_modal") == _base_script.Modal.EXPEDITION and dialog.visible and not bool(_base.get("_entry_requested")) and not bool(_gm.get("_transition_in_progress")), "06-重试 写盘失败不切场且确认窗保留")
	_check(not dialog.get_ok_button().disabled and String(dialog.dialog_text).contains("重试") and not _player.was_expedition_active(), "06-重试 保存失败后按钮可重试且活动标记未残留")
	_check(FileAccess.get_file_as_string(_path) == file_before_fail and _player.get_weapon_snapshot().unique_id == w_a.unique_id, "06-重试 保存失败时磁盘文件与装备未变")
	_check(DirAccess.remove_absolute(_path + ".tmp") == OK, "06-重试 移除 .tmp 写盘故障")
	dialog.get_ok_button().pressed.emit()
	var departed_retry := await _wait_scene(EXPEDITION_PATH)
	_check(departed_retry, "06-重试 解除写盘故障后原地重试确认成功出征")
	if departed_retry:
		_exp = current_scene
		_exp_manager = _exp.get("_expedition_manager")
		await _wait_exp_data_ready06()
		_check(_player.was_expedition_active() and _exp_manager.get_expedition_weapon().unique_id == w_a.unique_id, "06-重试 重试出征活动标记与武器正确")
		_check(await _return_clean_to_base(), "06-重试 调试返回基地清理活动标记")

	# 3) 真实应用层中断恢复：active=true 且 0 实战牌 -> start_game 直接进入恢复远征且不自动补卡。
	_check(await _enter_base_for_06(), "06-恢复 恢复测试前回到基地")
	var empty_w := _make_ordered_weapon06([], [1001, 2001])
	_check(_commit_06_profile([empty_w], empty_w.unique_id, {}, {}, [&"", &"", &"", &""], true) and _reload(), "06-恢复 写入 active=true + 0 实战牌存档并重读")
	_check(_player.was_expedition_active() and _player.get_weapon_snapshot().combat_deck.get_cards().is_empty(), "06-恢复 重读后活动标记保留且未补牌")
	_check(_gm.start_game(), "06-恢复 GameManager.start_game 走中断恢复分支启动远征")
	var recovered := await _wait_scene(EXPEDITION_PATH)
	_check(recovered, "06-恢复 中断恢复成功进入真实 ExpeditionSystem（未被新出征限制破坏）")
	if recovered:
		_exp = current_scene
		_exp_manager = _exp.get("_expedition_manager")
		await _wait_exp_data_ready06()
		_check(_exp_manager.get_expedition_weapon() != null and _exp_manager.get_expedition_weapon().unique_id == empty_w.unique_id and _exp_manager.get_player_deck().is_empty() and _player.get_weapon_snapshot().combat_deck.get_cards().is_empty(), "06-恢复 远征读取原武器且实战牌组保持 0 不自动补牌")
		# 恢复验证后清理：直接经正式接口清除标记并切回基地（空牌组不适合再打战斗）。
		_check(_entry.save_with_expedition_marker(false), "06-恢复 清理恢复验证的活动标记")
		_check(_gm.return_to_base() or _gm.start_game(), "06-恢复 返回基地场景")
		if not await _wait_scene(BASE_PATH):
			# 调试 L 若因状态门禁未切场，直接由 GameManager 内部切场准备收尾。
			_check(_gm.call("_return_debug_to_base"), "06-恢复 备用调试返回切场")
			await _wait_scene(BASE_PATH)
		_base = current_scene as Node3D
		_exp = null
		_exp_manager = null
	# 归位干净的单武器非活动档案，保证后续清理与状态一致。
	_commit_06_profile([w_a], w_a.unique_id, {}, {}, [&"", &"", &"", &""], false)
	_check(not _player.was_expedition_active(), "06-恢复 收尾隔离档 active=false")
	return true
