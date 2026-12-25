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
var _world_explore := 1
var _placed_meta: StringName = &"_expedition_test_loot_placed"
var _loot_y := 0.1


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
	_check(_catalog.is_initialized() and _loot_defs.size() == 20 and _material_defs.size() == 5, "正式内容目录含 20 种战利品与 5 种材料")
	_storage = Storage.new()
	root.add_child(_storage)
	_player = Manager.new(
		_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		_loot_defs, _material_defs, CONFIG.initial_warehouse_limit_grams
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
	_placed_meta = manager_consts.get("TEST_LOOT_PLACED_META", &"_expedition_test_loot_placed")
	_loot_y = float(manager_consts.get("TEST_LOOT_Y", 0.1))
	var world_consts: Dictionary = _world_script.get_script_constant_map()
	var world_enum: Dictionary = world_consts.get("WorldState", {})
	_world_explore = int(world_enum.get("EXPLORE", 1))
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
	if world.player_room_coords != Vector2.ZERO:
		world.register_player_entered_room(Vector2.ZERO)
		await process_frame
	return world.player_room_coords == Vector2.ZERO and exp._expedition_manager._can_begin_terminal_operation()


# 当前初始房 RoomData。
func _initial_room(em):
	if not is_instance_valid(em) or em.world_manager == null:
		return null
	return em.world_manager.mapdata.get("rooms", {}).get(em.world_manager.initial_room_coords)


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
	var prompt: Label3D = pickup.get_node("Prompt")
	var text: String = prompt.text
	_check(prompt.visible, label + "：预览提示可见")
	_check(text.contains(definition.get_display_name()), label + "：提示含正式名称")
	_check(text.contains("单件重量：%s kg" % _kg(definition.get_weight_grams())), label + "：提示含单件重量")
	_check(text.contains("单件分解：%s" % "、".join(summary_parts)), label + "：提示含全部材料名与单件产量")
	_check(text.contains("随身承重：%s / %s kg" % [_kg(carried_grams), _kg(2000)]), label + "：提示含当前随身承重")
	_check(text.contains("F - 拾取"), label + "：提示含 F 操作")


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


# 走到储物箱按真实 E 打开面板，返回面板节点。
func _open_storage_panel():
	await _move_to_storage()
	var world = _exp_manager.world_manager
	var facility = world.get_current_extraction_facility()
	var storage = facility.conversion_storage if facility != null else null
	_check(storage != null and world.is_conversion_storage_in_range(storage), "抵达转化储物箱交互范围")
	_check(storage != null and world.get_active_interaction_target() == storage, "储物箱成为当前 E 目标")
	_press_key(KEY_E)
	await process_frame
	await process_frame
	var panel = _exp_manager.conversion_storage_panel
	_check(panel != null and panel.visible and _exp_manager._storage_panel_open, "真实 E 打开转化储物箱面板")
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
	# 真实 E 撤离：空箱必须成功切回 Base，且不改变仓库、材料与黄金。
	await _move_to_extraction()
	var world = _exp_manager.world_manager
	var facility: Node3D = world.get_current_extraction_facility()
	_check(facility != null and world.get_active_interaction_target() == facility, "撤离设施成为当前 E 目标")
	_press_key(KEY_E)
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "空箱真实 E 撤离成功切回 Base")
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
	_check(world.get_active_interaction_target() != shield, "E 目标仲裁不包含掉落点")
	_check(world.get_active_interaction_target() == null, "掉落点附近无 E 设施/门目标")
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
	var hammer_prompt: String = hammer.get_node("Prompt").text
	_check(hammer_prompt.contains("废弃铁锤") and hammer_prompt.contains("随身承重：1.2 / 2 kg"), "拾取后预览按新承重刷新")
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
	var bowl_prompt: String = bowl.get_node("Prompt").text
	_check(bowl_prompt.contains("随身承重：1.95 / 2 kg"), "失败前预览显示 1.95 / 2 kg")
	_press_key(KEY_F)
	await process_frame
	await process_frame
	await process_frame
	var after_fail := _carried()
	_check(after_fail["weight_grams"] == 1950 and after_fail["instances"].size() == 2 and after_fail["quantities"].get(BOWL, 0) == 0, "随身 2 kg 上限拒绝木碗（仍 1950 g）")
	_check(is_instance_valid(bowl) and bowl.is_inside_tree() and not bowl.is_queued_for_deletion(), "承重不足时木碗仍留在地上")
	_check(bowl.get("_claimed") == false, "承重不足时木碗未被标记领取")
	var refuse_prompt: String = bowl.get_node("Prompt").text
	_check(refuse_prompt.contains("随身承重不足") and refuse_prompt.contains("F - 拾取"), "拒绝提示含随身承重不足与 F 操作")
	_check(refuse_prompt.contains("随身承重：1.95 / 2 kg") and refuse_prompt.contains("木碗"), "拒绝提示保留正式预览与真实承重")
	await process_frame
	await process_frame
	_check(bowl.get_node("Prompt").text.contains("随身承重不足"), "失败提示持续到下一次操作")
	_check(world.get_active_loot_pickup() == bowl, "拒绝后 F 目标仍为木碗")

	# 4) 真实 E 打开储物箱面板，单件拖放路径转存镶铁木盾（保留原实例 ID）。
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
	_check(facility != null and world.get_active_interaction_target() == facility, "失败用例前撤离设施成为 E 目标")
	_press_key(KEY_E)
	var failed_op: int = int(_exp_manager._extraction_operation_id)
	var failed_recovered: bool = await _wait_until(func() -> bool:
		return (_exp_manager._terminal_state == _terminal_active
			and _gm.get("_transition_in_progress") == false
			and is_instance_valid(facility) and facility.prompt_label.visible
			and facility.prompt_label.text.contains("保存失败"))
	, 90)
	_check(failed_recovered, "写盘失败后撤回 EXTRACTING 并显示失败原因")
	_check(failed_op > 0 and current_scene == _exp and current_scene.scene_file_path == EXPEDITION_PATH, "保存失败后仍停留在远征场景")
	_check(_exp_manager._terminal_state == _terminal_active and not _exp.is_extraction_pending(failed_op), "失败操作已释放，可原地重试")
	if is_instance_valid(facility):
		_check(facility.prompt_label.text.contains("撤离未完成") and facility.prompt_label.text.contains("战利品入库保存失败"), "撤离设施提示显示具体失败原因")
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
	_check(facility_ready_again, "恢复写盘后撤离设施重新成为 E 目标")
	_press_key(KEY_E)
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "移除故障后重新 E 撤离成功切回 Base")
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
	_check(_base.get("_modal") == _base_script.Modal.DISMANTLE, "Base 分解台 E 打开分解模式")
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


# 从 Base 的真实入口 E 确认框启动一次远征。
func _start_expedition_from_base() -> bool:
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "当前场景为 Base")
		return false
	var ui = _base.get("base_ui")
	if ui == null:
		_check(false, "BaseUI 可用")
		return false
	await _move_base_player_to(_base.get("entrance_area"))
	_check(_base.get("_selected_area") == _base.get("entrance_area"), "Base 入口 Area 与真实玩家重叠")
	_base_press("interact")
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION, "基地入口 E 打开出征确认")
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

	# 临时断开 GameManager 的撤离处理，让真实 E 请求只进入远征 EXTRACTING。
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
	_check(facility != null and world.get_active_interaction_target() == facility, "撤离设施成为 E 目标")
	_press_key(KEY_E)
	await process_frame
	var op: int = int(_exp_manager._extraction_operation_id)
	_check(op > 0 and _exp_manager._terminal_state == _terminal_extracting, "真实 E 让远征进入 EXTRACTING 并取得 operation_id")
	_check(_exp.is_extraction_pending(op) and not _exp.is_extraction_return_pending(op), "Entry 查询：操作进行中且尚未待返回")
	_check(current_scene == _exp and _gm.get("_transition_in_progress") == false, "仅进入 EXTRACTING，未触发应用切场")
	_check(world.get_active_interaction_target() == null and not world._interaction_allowed, "EXTRACTING 期间撤销 E 交互资格")
	var saved_before := FileAccess.get_file_as_string(_path)
	_press_key(KEY_E)
	await process_frame
	await process_frame
	_check(_exp_manager._terminal_state == _terminal_extracting and int(_exp_manager._extraction_operation_id) == op, "EXTRACTING 期间重复 E 不会追加操作")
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
	_check(world.get_active_interaction_target() == null and _exp_manager._terminal_state == _terminal_extracted, "已提交终局不再提供 E 交互")

	# 重复请求与旧事件：不得二次入库、不得切场。
	_press_key(KEY_E)
	await process_frame
	await process_frame
	_check(_exp_manager._terminal_state == _terminal_extracted and int(_exp_manager._extraction_operation_id) == op, "EXTRACTED 后按 E 不产生新操作")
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
	_check(facility != null and world.get_active_interaction_target() == facility, "撤离设施成为 E 目标")
	_press_key(KEY_E)
	var reached_base: bool = await _wait_scene(BASE_PATH)
	_check(reached_base, "超重前的正常 GameManager E 撤离切回 Base")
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
	_base_press("interact")
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION, "超重时 Base 入口仍可打开确认窗")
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
	_check(_base.get("_modal") == _base_script.Modal.DISMANTLE, "Base 分解台 E 打开分解模式")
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


# 场景 5：死亡确认返回（应用返回路径）不带回箱内与随身战利品。
func _scenario_death_return_discards_loot() -> bool:
	_note("场景 5：死亡确认返回不带回战利品")
	if _base == null or not is_instance_valid(_base) or current_scene != _base:
		_check(false, "场景 5 从 Base 开始")
		return false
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
	_check(current_scene == _exp and _exp.can_return_to_base() and _exp_manager._terminal_state == _terminal_active, "当前处于探索态，满足返回前置条件")
	_check(not _gm.get("_transition_in_progress") and _entry.was_expedition_active(), "死亡确认前无切场且 active=true")
	# 仅调用应用死亡确认回调；不启动完整战斗，也不伪造 DEAD 战斗终局。
	_gm._on_expedition_death_confirmed()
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
	return true
