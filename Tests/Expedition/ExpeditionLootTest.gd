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
const ExpConsumableContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")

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
	if not flow_ok:
		_note("关键流程失败，后续场景未执行（详见上方失败断言）。")
	await _cleanup()
	_check(_entry._manager == _original_manager, "测试结束恢复 PlayerLoadoutSystem 原 Manager 引用")
	_check(current_scene == null, "测试结束已释放当前场景")
	_check(not FileAccess.file_exists(_path) and not FileAccess.file_exists(_path + ".tmp") and not FileAccess.file_exists(_path + ".bak")
		and not DirAccess.dir_exists_absolute(_path + ".tmp") and not DirAccess.dir_exists_absolute(_path + ".bak"), "清理独占测试槽位与临时/备份路径")
	print("EXPEDITION_LOOT_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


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
	await _move_player_to_xz(0.0, 2.2)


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
	data.max_stamina = 5.0
	data.current_stamina = 5.0
	data.stamina_regen_rate = 40.0
	data.max_mana = 5.0
	data.current_mana = 5.0
	data.mana_regen_rate = 80.0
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
		var stamina0: float = bm.entity_manager.player_entity.attribute_set.get_value("stamina")
		var mana0: float = bm.entity_manager.player_entity.attribute_set.get_value("mana")
		var shield0: float = bm.entity_manager.player_entity.attribute_set.get_value("shield")
		var hand0: int = bm.card_manager.hand_pile.size()
		var draw0: int = bm.card_manager.draw_pile.size()
		var discard0: int = bm.card_manager.discard_pile.size()
		var regen0: Dictionary = bm.entity_manager._player_resource_regen_progress.duplicate()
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
			bm.entity_manager.player_entity.attribute_set.get_value("stamina") == stamina0
			and bm.entity_manager.player_entity.attribute_set.get_value("mana") == mana0
			and bm.entity_manager.player_entity.attribute_set.get_value("shield") == shield0
			and bm.card_manager.hand_pile.size() == hand0 and bm.card_manager.draw_pile.size() == draw0 and bm.card_manager.discard_pile.size() == discard0
			and bm.entity_manager._player_resource_regen_progress == regen0 and bm._pending_next_attack_buffs.is_empty()
			and bm.timeline.action_line.size() == action_line0.size(),
			"槽 %d 使用前后体力/法力/护盾/牌堆/恢复进度/待用增益/排期完全不变" % k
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
	var flags: Dictionary[String, bool] = {"enemy_invincible": true, "stamina": true}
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
			var rtype: String = child.runtime_card.get_resource_type()
			if bm.entity_manager.can_player_afford(cost, rtype):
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

	var picked_card = null
	for i in 600:
		picked_card = _find_idle_affordable_card_ui(bm)
		if picked_card != null:
			break
		await process_frame
	_check(picked_card != null, "第二场找到处于 IDLE 且可支付的手牌用于真实点击出牌")
	if picked_card != null:
		var t_pre_card: int = bm.timeline.current_time
		var cd_end_pre_card: int = int(bm._cooldown_ready_at.get(&"healing", 0))
		var discard_pre_card: int = bm.card_manager.discard_pile.size()
		_click_control(picked_card)
		var card_lock_on_click: bool = not bm.is_battle_consumable_window_open()
		var card_idle_ok: bool = await _await_battle_idle(bm, 15000)
		_check(
			card_lock_on_click and card_idle_ok and bm.timeline.current_time > t_pre_card
			and bm.card_manager.discard_pile.size() == discard_pre_card + 1
			and bm.get_battle_cooldown_remaining(&"healing") == maxi(0, cd_end_pre_card - bm.timeline.current_time),
			"真实左键点击手牌出牌：出牌即锁窗口、逻辑时间推进、仅 1 张入弃牌堆且冷却按时间减少"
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
