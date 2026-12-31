## 验证 M01 多格房间生成、拼接装配、地图轮廓与 M01-B 距离遇敌、预警、多实例生命周期。
## 使用 PID+微秒独占测试槽与独立 SaveManager/Manager；结束时恢复入口并清理全部测试文件与输入状态。
extends SceneTree

const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const CONFIG = preload("res://Scripts/NewGame.tres")
const MapContracts = preload("res://ExpeditionSystem/Scripts/WorldMapContracts.gd")
const Grid = preload("res://ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd")
const Shapes = preload("res://ExpeditionSystem/WorldSystem/Scripts/RoomShapeCatalog.gd")
const EnemyInstData = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/EnemyInstanceData.gd")
const LootContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")
const ExpConsumableContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")

const EXPEDITION_PATH = "res://ExpeditionSystem/ExpeditionSystem.tscn"
const BP_PATH = "res://ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres"
const SMALL_C = &"core:consumable/small_syringe"
const MEDIUM_C = &"core:consumable/medium_syringe"
const LARGE_C = &"core:consumable/large_syringe"
const EXPECTED_STAGES = 8
const ChestPlacement = preload("res://ExpeditionSystem/WorldSystem/Scripts/LootChestPlacement.gd")

var _checks = 0
var _failures = 0
var _stages_done: Array[String] = []

var _storage: Storage
var _player: Manager
var _entry: Node
var _original_manager
var _gm: Node
var _slot = ""
var _path = ""
var _default_save_path = ""
var _default_existed = false
var _default_hash = ""

var _loot_defs = {}
var _material_defs = {}
var _consumable_defs = {}
var _source_weapon: WeaponInstance
var _exp = null
var _em = null
var _world = null
var _world_state_explore = 1
var _world_state_preparing = 2
var _world_state_battle = 3
var _world_state_init = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		if _failures <= 80:
			push_error("[M01Test] " + label)


func _note(text: String) -> void:
	print("[M01Test] " + text)


func _mark_stage(id: String) -> void:
	_stages_done.append(id)
	_note("完成阶段 " + id + "，当前累计 checks=%d failures=%d" % [_checks, _failures])


# 主流程：隔离准备 -> S1～S8 依序执行 -> 统一清理并输出最终结果标记。
func _run() -> void:
	var runtime = ProjectSettings.globalize_path("res://.ai/runtime/").replace("\\", "/").to_lower()
	var user = OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not user.begins_with(runtime.trim_suffix("/") + "/"):
		push_error("[M01Test] 必须通过隔离 CLI wrapper 运行（user:// 不在 .ai/runtime 下）。")
		quit(1)
		return

	_slot = "m01_map_enc_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_path = Storage.SAVE_DIR + _slot + ".json"
	_default_save_path = Storage.SAVE_DIR + "player_profile.json"
	_default_existed = FileAccess.file_exists(_default_save_path)
	_default_hash = _file_sha256(_default_save_path) if _default_existed else ""
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix):
			push_error("[M01Test] 独占测试槽已存在，拒绝覆盖。")
			quit(1)
			return

	_storage = Storage.new()
	root.add_child(_storage)
	var catalog: Node = root.get_node("ContentCatalog")
	for id in catalog.get_loot_ids():
		_loot_defs[id] = catalog.get_loot(id)
	for id in catalog.get_material_ids():
		_material_defs[id] = catalog.get_material(id)
	for id in catalog.get_consumable_ids():
		_consumable_defs[id] = catalog.get_consumable(id)
	_player = Manager.new(
		_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		_loot_defs, _material_defs, CONFIG.initial_warehouse_limit_grams, _consumable_defs, {}
	)
	_player._slot_id = _slot
	_entry = root.get_node("PlayerLoadoutSystem")
	_original_manager = _entry._manager
	_entry._manager = _player
	_gm = root.get_node("GameManager")
	_check(_player.open_profile(CONFIG), "隔离玩家档创建成功")
	_source_weapon = _player.get_weapon_snapshot()
	_check(_source_weapon != null and _source_weapon.get("combat_deck") != null, "隔离起始武器可用")

	_world_script_init()
	var stage_results: Array = []
	stage_results.append(_stage_shape_algebra())
	stage_results.append(await _stage_pure_generation_500())
	stage_results.append(await _stage_s3_config_and_validator())
	stage_results.append(await _stage_s4_scene_assembly_and_walk())
	stage_results.append(await _stage_s5_map_ui_and_discovery())
	stage_results.append(await _stage_s6_distance_warning_and_trigger())
	stage_results.append(await _stage_s7_multi_enemy_and_consumables())
	stage_results.append(await _stage_s8_failure_and_attribute_reset())
	for i in stage_results.size():
		if bool(stage_results[i]):
			_mark_stage("S%d" % (i + 1))
		else:
			_check(false, "S%d 阶段未完整执行至末尾" % (i + 1))

	await _cleanup()
	_check(_entry._manager == _original_manager, "结束时恢复 PlayerLoadoutSystem 原 Manager")
	_check(current_scene == null, "结束时 current_scene 已清空")
	_check(_default_save_hash_ok(), "共享默认 player_profile.json 未被创建或修改")
	for suffix in ["", ".tmp", ".bak"]:
		_check(not FileAccess.file_exists(_path + suffix), "独占测试槽无残留文件 " + suffix)
	_check(_stages_done.size() == EXPECTED_STAGES, "S1～S8 全部完整执行，实际完成 %d" % _stages_done.size())
	print("M01_MAP_ENCOUNTER_RESULT checks=%d failures=%d stages=%d" % [_checks, _failures, _stages_done.size()])
	quit(0 if _failures == 0 and _stages_done.size() == EXPECTED_STAGES else 1)


var _world_script
var _gen_script
var _map_script



func _world_script_init() -> void:
	_world_script = load("res://ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd") as GDScript
	_gen_script = load("res://ExpeditionSystem/WorldSystem/Scripts/WorldGenerator.gd") as GDScript
	_map_script = load("res://ExpeditionSystem/UISystem/Scripts/ExpeditionMap.gd") as GDScript
	var ws_map: Dictionary = _world_script.get_script_constant_map()
	var w_enum: Dictionary = ws_map.get("WorldState", {})
	_world_state_init = int(w_enum.get("INIT", 0))
	_world_state_explore = int(w_enum.get("EXPLORE", 1))
	_world_state_preparing = int(w_enum.get("PREPARING_BATTLE", 2))
	_world_state_battle = int(w_enum.get("BATTLE", 3))


# 计算文件 SHA-256 十六进制串（用于共享默认存档前后比对）。
func _file_sha256(file_path: String) -> String:
	if not FileAccess.file_exists(file_path):
		return ""
	var bytes = FileAccess.get_file_as_bytes(file_path)
	var ctx = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


func _default_save_hash_ok() -> bool:
	var now_exists = FileAccess.file_exists(_default_save_path)
	if now_exists != _default_existed:
		return false
	if not now_exists:
		return true
	return _file_sha256(_default_save_path) == _default_hash


# 统一清理场景、按键、独占存档与恢复 Autoload Manager（失败路径也安全可重入）。
func _cleanup() -> void:
	_release_move_keys()
	await _free_exp()
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
	await process_frame
	if _entry != null:
		_entry._manager = _original_manager
	if _player != null and _storage != null:
		_storage.unload_current_save()
		_storage.delete_save(_slot)
	for suffix in ["", ".tmp", ".bak"]:
		var target: String = _path + suffix
		if FileAccess.file_exists(target):
			DirAccess.remove_absolute(target)
		elif DirAccess.dir_exists_absolute(target):
			DirAccess.remove_absolute(target)
	if _storage != null:
		_storage.free()
		_storage = null
	_player = null


# 释放当前远征场景并停用可能残留的 Battle/Tween，避免跨场景污染。
func _free_exp() -> void:
	_release_move_keys()
	if is_instance_valid(_exp):
		var bm = _exp.get_node_or_null("BattleSystem")
		if bm != null and bm.get("is_battle_active") == true:
			bm.call("_secure_failed_startup_state")
		if current_scene == _exp:
			current_scene = null
		_exp.queue_free()
	_exp = null
	_em = null
	_world = null
	await process_frame
	await process_frame


# 创建全新隔离远征场景，初始化玩家副本并构建指定固定/随机地图，等待进入可交互 EXPLORE。
func _setup_exp(bp: MapBlueprint, placements: Array = [], seed_value: int = 12345, bag: Dictionary = {}, slots: Array = []) -> bool:
	if slots.is_empty():
		slots = [&"", &"", &"", &""]
	await _free_exp()
	_release_move_keys()
	var packed = load(EXPEDITION_PATH) as PackedScene
	var exp: Node = packed.instantiate()
	exp.get_node("ExpeditionManager").set("enable_test_loot_layout", false)
	# 入树引导默认图用 3 房最小双安全房配置减少场景搭建开销，随后立即按测试参数 init_map
	var boot_bp := MapBlueprint.new()
	boot_bp.use_legacy_room_count = true
	boot_bp.base_room_count = 3
	boot_bp.count_variance = 0.0
	boot_bp.min_total_cells = -1
	boot_bp.max_total_cells = -1
	boot_bp.enemy_spawn_chance = 0.0
	exp.get_node("WorldSystem").set("default_blueprint", boot_bp)
	root.add_child(exp)
	current_scene = exp
	_exp = exp
	_em = exp.get_node("ExpeditionManager")
	_world = _em.get("world_manager")
	var init_ok: bool = _em.initialize_player_data(
		_source_weapon, 2000, 5000, _loot_defs, _material_defs, 0, _consumable_defs, bag, slots
	)
	_check(init_ok, "场景内初始化独立远征玩家数据")
	if not init_ok:
		return false
	var map_ok: bool = _world.init_map(bp, placements, seed_value)
	_check(map_ok, "init_map 成功（placements=%d，seed=%d）%s" % [placements.size(), seed_value, "" if map_ok else " failed"])
	await _settle_physics(5)
	return map_ok and int(_world.get("current_state")) == _world_state_explore


# 创建纯生成器节点（不入树也可运行纯函数；挂在 root 下便于生命周期一致）。
func _new_generator() -> Node:
	var gen: Node = _gen_script.new()
	root.add_child(gen)
	return gen


func _make_fixed_bp(extra_chance: float = 1.0) -> MapBlueprint:
	var bp = MapBlueprint.new()
	bp.enemy_spawn_chance = 0.0
	bp.extra_connection_chance = extra_chance
	return bp


# 构造单房间格集合占位规格（快捷封装）。
func _spec(room_type: int, cells: Array, anchor: Vector2i, enemy_map: Dictionary = {}) -> MapContracts.RoomPlacementSpec:
	var typed_cells: Array[Vector2i] = []
	for c in cells:
		typed_cells.append(c)
	return MapContracts.RoomPlacementSpec.new(room_type, typed_cells, anchor, enemy_map)


# 构造 S4/S5 使用的一组多房型组合固定布局（含初始、2 个单格安全房与 5 个多格异形房，共 8 个逻辑房 20 格）。
# 返回 room_id 含义：0 初始、1 安全单格、2 双格横厅、3 三格转角、4 四格 O、5 四格 I、6 四格 S、7 追加医疗候选安全单格。
func _gallery_specs() -> Array:
	return [
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {Vector2i.ZERO: -1}),
		_spec(1, [Vector2i(0, -1)], Vector2i(0, -1), {Vector2i(0, -1): -1}),
		_spec(1, [Vector2i(1, 0), Vector2i(2, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1, Vector2i(2, 0): -1}),
		_spec(1, [Vector2i(1, -1), Vector2i(2, -1), Vector2i(2, -2)], Vector2i(1, -1), {}),
		_spec(1, [Vector2i(1, 1), Vector2i(2, 1), Vector2i(1, 2), Vector2i(2, 2)], Vector2i(1, 1), {}),
		_spec(1, [Vector2i(3, 1), Vector2i(4, 1), Vector2i(5, 1), Vector2i(6, 1)], Vector2i(3, 1), {}),
		_spec(1, [Vector2i(3, 2), Vector2i(4, 2), Vector2i(2, 3), Vector2i(3, 3)], Vector2i(3, 2), {}),
		_spec(1, [Vector2i(0, -2)], Vector2i(0, -2), {Vector2i(0, -2): -1}),
	]


# 等待指定物理帧数并跟进一帧 idle，让 F 目标与 HUD 刷新。
func _settle_physics(frames: int) -> void:
	for i in maxi(0, frames):
		await physics_frame
	await process_frame


# 按键注入（对齐既有测试的 root.push_input 路径）。
func _press_key(keycode: Key) -> void:
	for down in [true, false]:
		var event = InputEventKey.new()
		event.device = 16
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = down
		root.push_input(event, true)


# 持续按住/松开物理键（驱动 PlayerController 的 Input.is_key_pressed）。
func _hold_key(keycode: Key, pressed: bool) -> void:
	var event = InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _release_move_keys() -> void:
	for key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SHIFT]:
		_hold_key(key, false)


# 等待条件成立（逐物理帧或 idle 帧），返回最终条件结果。
func _wait_until(pred: Callable, max_frames: int = 600, use_physics: bool = true) -> bool:
	for i in max_frames:
		if pred.call():
			return true
		if use_physics:
			await physics_frame
		else:
			await process_frame
	return bool(pred.call())


# 放置玩家角色到世界 XZ（保留当前 y、清零速度、可选朝向）并做有限状态同步。
func _place_player_xz(x: float, z: float, yaw: float = 999.0, pitch: float = 0.0) -> void:
	if _world == null or not is_instance_valid(_world):
		return
	var player: CharacterBody3D = _world.player_visual.player
	player.global_position = Vector3(x, player.global_position.y, z)
	player.velocity = Vector3.ZERO
	if yaw < 900.0:
		player.rotation.y = yaw
	if is_instance_valid(_world.player_visual.head):
		_world.player_visual.head.rotation.x = pitch


# 检查玩家当前胶囊位置没有与环境碰撞体重叠（验证测试站位本身物理合法）。
func _player_capsule_free() -> bool:
	var player: CharacterBody3D = _world.player_visual.player
	var col = player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null or col.shape == null:
		return false
	var query = PhysicsShapeQueryParameters3D.new()
	query.shape = col.shape
	var qtf: Transform3D = col.global_transform
	qtf.origin += Vector3(0.0, 0.1, 0.0)
	query.transform = qtf
	query.margin = 0.0
	query.collision_mask = 1
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var excluded: Array[RID] = [player.get_rid()]
	query.exclude = excluded
	var overlaps: Array = _world.player_visual.get_world_3d().direct_space_state.intersect_shape(query, 8)
	return overlaps.is_empty()


# 从战斗层 1 发射只碰碰撞体的射线，返回是否命中（collide_with_areas=false 忽略门检测 Area）。
func _ray_hit(a: Vector3, b: Vector3) -> bool:
	var q = PhysicsRayQueryParameters3D.create(a, b, 1)
	q.collide_with_bodies = true
	q.collide_with_areas = false
	return not _world.player_visual.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# 查询指定两个逻辑房之间的唯一 DoorLinkData。
func _link_between(room_a: int, room_b: int):
	var lo = mini(room_a, room_b)
	var hi = maxi(room_a, room_b)
	var doors: Dictionary = _world.mapdata.get("doors", {})
	for v in doors.values():
		if v != null and int(v.room_id_a) == lo and int(v.room_id_b) == hi:
			return v
	return null


# 查询 DoorLinkData 对应的真实 Door 节点。
func _door_node_for_link(link) -> Node3D:
	if link == null or not is_instance_valid(_world.door_set):
		return null
	for child in _world.door_set.get_children():
		if child is Door and Vector2(child.global_position.x, child.global_position.z).distance_to(link.world_position) < 0.05:
			return child
	return null


# 门从 room_id_a 指向 room_id_b 的水平单位法向量。
func _door_axis(link) -> Vector2:
	var delta: Vector2i = link.cell_b - link.cell_a
	return Vector2(float(delta.x), float(delta.y)).normalized()


# 玩家站于指定房一侧的门口，真实 F 按键开门并等动画完成，返回 Door 节点。
func _open_door_via_f(link, on_room_a_side: bool = true) -> Node3D:
	var door = _door_node_for_link(link)
	if door == null:
		return null
	if door.get("is_open") == true:
		return door
	var normal = _door_axis(link)
	# link.cell_a 位于 boundary_mid 的 -normal 侧、cell_b 位于 +normal 侧
	var side = -normal if on_room_a_side else normal
	var px: float = link.world_position.x + side.x * 1.0
	var pz: float = link.world_position.y + side.y * 1.0
	_place_player_xz(px, pz)
	await _settle_physics(10)
	var target = _world.get_active_interaction_target()
	_check(target == door, "F 最近目标为预期门（实际 %s）" % str(target))
	_press_key(KEY_F)
	await _wait_until(func() -> bool: return is_instance_valid(door) and bool(door.get("is_open")), 180, true)
	return door


# 通过键盘事件把角色转向世界 XZ 方向并按住 W（可选 Shift 冲刺），逐帧向目标点行走，记录触发/到达结果。
func _walk_toward(target_xz: Vector2, max_frames: int, sprint: bool = false, stop_dist: float = 0.35, track_point: Vector2 = Vector2(100000.0, 100000.0)) -> Dictionary:
	var player: CharacterBody3D = _world.player_visual.player
	_hold_key(KEY_W, true)
	if sprint:
		_hold_key(KEY_SHIFT, true)
	var reached = false
	var left_explore = false
	var min_d_to_track = INF
	var frames_used = 0
	var min_room_id_set = {}
	for i in max_frames:
		frames_used = i + 1
		if not is_instance_valid(player):
			break
		var p_xz = Vector2(player.global_position.x, player.global_position.z)
		min_d_to_track = minf(min_d_to_track, p_xz.distance_to(track_point))
		min_room_id_set[int(_world.get("player_room_id"))] = true
		var to_t = target_xz - p_xz
		if to_t.length() <= stop_dist:
			reached = true
			break
		if int(_world.get("current_state")) != _world_state_explore:
			left_explore = true
			break
		var dir = to_t.normalized()
		player.rotation.y = atan2(-dir.x, -dir.y)
		await physics_frame
	_hold_key(KEY_W, false)
	_hold_key(KEY_SHIFT, false)
	await physics_frame
	var p_end = Vector2(player.global_position.x, player.global_position.z)
	min_d_to_track = minf(min_d_to_track, p_end.distance_to(track_point))
	reached = reached or p_end.distance_to(target_xz) <= maxf(stop_dist, 0.5)
	left_explore = left_explore or int(_world.get("current_state")) != _world_state_explore
	return {
		"reached": reached,
		"left_explore": left_explore,
		"frames": frames_used,
		"end_pos": p_end,
		"end_room_id": int(_world.get("player_room_id")),
		"min_d_to_track": min_d_to_track,
		"rooms_visited_count": min_room_id_set.size(),
	}


# 查询指定房某实例的 WarningLabel 节点（不存在返回 null）。
func _warning_label(room_id: int, instance_id: int) -> Label3D:
	var rd: RoomData = _world.get_room_by_id(room_id)
	if rd == null or _world.room_set == null:
		return null
	var ri: BattleRoom = _world.room_set.get_room_instance(rd)
	if ri == null or not is_instance_valid(ri.enemy_root):
		return null
	var node = ri.enemy_root.get_node_or_null("EnemyInstance_%d" % instance_id)
	if node == null:
		return null
	return node.get_node_or_null("WarningLabel") as Label3D


# 击杀当前战斗敌方（权威属性扣减路径），等待胜利面板与 HP 写回。
func _win_current_battle_real() -> bool:
	var bm = _em.battle_manager
	var pe = bm.entity_manager.player_entity
	var expected_hp: float = pe.attribute_set.get_attribute("hp").computed_value
	var enemies: Array = bm.entity_manager.get_enemy_entities()
	if enemies.is_empty():
		return false
	var enemy_ent = enemies[0]
	var lethal: float = -(enemy_ent.attribute_set.get_value("hp") + enemy_ent.attribute_set.get_value("shield") + 50.0)
	enemy_ent.apply_attribute_impact(_hp_impact(lethal))
	await _wait_until(func() -> bool: return bool(_em.get("_result_pending")), 60, false)
	var won: bool = (
		not bool(bm.get("is_battle_active")) and bool(_em.get("_result_pending"))
		and int(bm.get("battle_result")) == 1
		and is_equal_approx(_em.get("_expedition_player_data").call("get_current_hp"), expected_hp)
	)
	_check(won, "真实胜利触发结果面板并写回当前 HP")
	if not won:
		return false
	var btn: Button = _em.get("result_ui").get("confirm_button")
	btn.pressed.emit()
	await _wait_until(func() -> bool:
		return not bool(_em.get("_result_pending")) and int(_world.get("current_state")) == _world_state_explore
	, 600, true)
	_check(int(_world.get("current_state")) == _world_state_explore, "胜利确认后恢复 EXPLORE")
	return int(_world.get("current_state")) == _world_state_explore


func _hp_impact(value: float):
	var combat_script: GDScript = load("res://ExpeditionSystem/Scripts/CombatAction.gd")
	return combat_script.AttributeImpact.new("hp", value)


# ---------------------------------------------------------------------------
# S1 形状代数、旋转与镜像闭包
# ---------------------------------------------------------------------------
func _stage_shape_algebra() -> bool:
	var expected_counts = {1: 1, 2: 2, 3: 6, 4: 19}
	var all_bases: Dictionary = Shapes.get_base_templates()
	for base_name in ["I", "O", "T", "L", "J", "S", "Z"]:
		_check(all_bases.has(base_name) and (all_bases[base_name] as Array).size() == 4, "四格基础拼块存在：" + base_name)
	var total_fixed = 0
	for size in [1, 2, 3, 4]:
		var orientations: Array = Shapes.get_orientations_for_size(size)
		_check(orientations.size() == int(expected_counts[size]), "尺寸 %d 去重固定朝向数=%d（期望 %d）" % [size, orientations.size(), int(expected_counts[size])])
		total_fixed += orientations.size()
		var keys_seen = {}
		for o_val in orientations:
			var o: Array[Vector2i] = o_val
			_check(Shapes.is_supported_shape(o) and Shapes.are_edge_connected(o), "目录朝向合法且边相连 size=%d" % size)
			_check(Shapes.normalize_cells(Shapes.normalize_cells(o)) == Shapes.normalize_cells(o), "规范化幂等")
			var r = o
			for k in 4:
				r = Shapes.rotate_cells_90(r)
			_check(Shapes.cells_key(r) == Shapes.cells_key(o), "连续四次 90° 旋转还原原形状")
			var m = Shapes.mirror_cells(o)
			_check(Shapes.is_supported_shape(m), "每个朝向的镜像仍在支持目录内（镜像闭包）")
			var key = Shapes.cells_key(o)
			_check(not keys_seen.has(key), "同尺寸朝向键不重复")
			keys_seen[key] = true
	_check(total_fixed == 28, "四种尺寸固定朝向总数为 28（1+2+6+19）")

	# 手性对与固定朝向互异证明：L/J 轨道不交、S/Z 轨道不交
	var bases: Dictionary = Shapes.get_base_templates()
	for pair in [["L", "J"], ["S", "Z"]]:
		var keys_a = {}
		var cur_a: Array[Vector2i] = bases[pair[0]]
		for k in 4:
			keys_a[Shapes.cells_key(cur_a)] = true
			cur_a = Shapes.rotate_cells_90(cur_a)
		var overlap = false
		var cur_b: Array[Vector2i] = bases[pair[1]]
		for k in 4:
			if keys_a.has(Shapes.cells_key(cur_b)):
				overlap = true
			cur_b = Shapes.rotate_cells_90(cur_b)
		_check(not overlap, pair[0] + " 与 " + pair[1] + " 旋转轨道不交且合并后覆盖镜像")

	# 负例：对角孤立、重复坐标、0/5 格均拒绝
	_check(not Shapes.are_edge_connected([Vector2i(0, 0), Vector2i(1, 1)]), "仅对角两格不算边相连")
	_check(not Shapes.is_supported_shape([Vector2i(0, 0), Vector2i(1, 1)]), "对角两格不属于目录形状")
	_check(not Shapes.are_edge_connected([Vector2i(0, 0), Vector2i(0, 0), Vector2i(1, 0)]), "含重复坐标的格集拒绝")
	_check(not Shapes.is_supported_shape([Vector2i(0, 0), Vector2i(0, 0), Vector2i(1, 0)]), "含重复格坐标的不被误判为双格")
	_check(not Shapes.is_supported_shape([Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0)]), "五格超出支持尺寸")
	_check(Shapes.is_supported_shape([Vector2i(5, -3), Vector2i(5, -4)]), "带偏移与负坐标的标准朝向规范化后识别为双格")
	return true


# ---------------------------------------------------------------------------
# S2 ≥500 次纯地图生成、全形状覆盖、种子复现、小图与固定布局
# ---------------------------------------------------------------------------
func _stage_pure_generation_500() -> bool:
	var gen = _new_generator()
	var bp: MapBlueprint = load(BP_PATH)
	_check(bp != null and bp.validate_config() == "", "默认蓝图 validate_config 通过")
	var seen_sizes = {1: 0, 2: 0, 3: 0, 4: 0}
	var seen_orients = {1: {}, 2: {}, 3: {}, 4: {}}
	var loops_maps = 0
	var dead_end_maps = 0
	var multi_enemy_rooms = 0
	var partial_enemy_rooms = 0
	var empty_normal_rooms = 0
	var chest_count := 0
	var wall_count := 0
	var groups := 0
	var empty_rooms := 0
	var normal_rooms := 0
	var r_min = 999
	var r_max = 0
	var c_min = 999
	var c_max = 0
	var t0 = Time.get_ticks_usec()

	for seed_i in range(1, 501):
		var res: Dictionary = gen.generate(bp, seed_i)
		_check(bool(res.get("ok", false)) and str(res.get("error", "")) == "", "seed %d generate ok" % seed_i)
		if not bool(res.get("ok", false)):
			continue
		var verr: String = gen.validate_map_data(res, bp, true)
		_check(verr == "", "seed %d validate_map_data 通过（%s）" % [seed_i, verr])
		var rooms: Dictionary = res["rooms"]
		var doors: Dictionary = res["doors"]
		r_min = mini(r_min, rooms.size())
		r_max = maxi(r_max, rooms.size())
		_check(rooms.size() >= 25 and rooms.size() <= 35, "seed %d 逻辑房数在 25～35（%d）" % [seed_i, rooms.size()])

		var independent_cells = {}
		var total_cells = 0
		var adj = {}
		for rk: Variant in rooms.keys():
			adj[int(rk)] = []
		for lk_v in doors.values():
			adj[int(lk_v.room_id_a)].append(lk_v.room_id_b)
			adj[int(lk_v.room_id_b)].append(lk_v.room_id_a)

		var initial_count = 0
		var has_workbench_safe = false
		for rk: Variant in rooms.keys():
			var rd: RoomData = rooms[rk]
			_check(rd.room_id == int(rk), "rooms 键与 room_id 一致")
			var chests := ChestPlacement.generate_for_room(rd, seed_i)
			var replay := ChestPlacement.generate_for_room(rd, seed_i)
			_check(chests.size() == replay.size(), "同种子宝箱数量")
			if rd.room_type == RoomData.RoomType.INITIAL:
				_check(chests.is_empty(), "初始房不生成宝箱")
			else:
				normal_rooms += 1
				if chests.is_empty():
					empty_rooms += 1
				for cell in rd.get_occupied_cells():
					for direction in range(1, 5):
						if rd.get_edge_type(cell, direction) != RoomData.EdgeType.INTERNAL_OPEN:
							wall_count += 1
			var occupied := {}
			var walls := {}
			for index in chests.size():
				var chest = chests[index]
				var edge := rd.get_edge_type(chest.cell, chest.direction)
				_check(edge != RoomData.EdgeType.INTERNAL_OPEN and rd.has_cell(chest.cell), "排除内部连接边")
				_check(edge != RoomData.EdgeType.DOOR_WALL or chest.slot != 0, "门洞留空")
				_check(chest.slot in [-1, 0, 1] and not occupied.has(chest.get_id()), "合法槽位无重复")
				_check(chest.get_id() == replay[index].get_id() and chest.local_transform == replay[index].local_transform, "稳定身份与变换")
				occupied[chest.get_id()] = true
				walls[Vector3i(chest.cell.x, chest.cell.y, chest.direction)] = true
				var step := Grid.dir_step(chest.direction)
				var normal := Vector3(step.x, 0, step.y)
				var local: Vector3 = chest.local_transform.origin - Grid.cell_to_room_local_origin(chest.cell, rd.anchor_cell)
				_check(chest.local_transform.basis.z == -normal and is_equal_approx(local.dot(normal), 6.25)
					and is_equal_approx(absf(local.dot(chest.local_transform.basis.x)), absf(chest.slot * 3.5)), "朝向与贴墙偏移")
			chest_count += chests.size()
			groups += walls.size()
			var cells = rd.get_occupied_cells()
			_check(cells.size() == rd.get_cell_count() and Shapes.is_supported_shape(cells), "房 %d 形状合法且占格数组无重复" % rd.room_id)
			for c in cells:
				_check(not independent_cells.has(c), "seed %d 格 %s 不重叠" % [seed_i, str(c)])
				independent_cells[c] = rd.room_id
				# 每条 INTERNAL_OPEN 边在相邻格反向同样 INTERNAL_OPEN（对称性）
				for dir in [1, 2, 3, 4]:
					if rd.get_edge_type(c, dir) == int(RoomData.EdgeType.INTERNAL_OPEN):
						var n: Vector2i = c + Grid.dir_step(dir)
						var n_rd = _room_at_cells(rooms, n)
						_check(n_rd != null and n_rd.room_id == rd.room_id and n_rd.get_edge_type(n, Grid.opposite_dir(dir)) == int(RoomData.EdgeType.INTERNAL_OPEN), "相邻两格内部开放边双向一致且同属一逻辑房")
			total_cells += cells.size()
			var sz = cells.size()
			seen_sizes[sz] = int(seen_sizes[sz]) + 1
			seen_orients[sz][Shapes.cells_key(cells)] = true

			if rd.room_type == RoomData.RoomType.INITIAL:
				initial_count += 1
				_check(rd.get_enemy_instances().is_empty(), "初始房无敌人")
			elif rd.room_type == RoomData.RoomType.NORMAL:
				var alive_cfg = rd.get_configured_enemy_count()
				if rd.get_cell_count() == 1 and alive_cfg == 0:
					has_workbench_safe = true
				if alive_cfg == 0:
					empty_normal_rooms += 1
				elif alive_cfg > 1:
					multi_enemy_rooms += 1
					if alive_cfg < rd.get_cell_count():
						partial_enemy_rooms += 1

			# 门图 BFS 独立连通检查与门边一对一核对
		var bfs_vis = {0: true}
		var q: Array = [0]
		var qh = 0
		while qh < q.size():
			var cur: int = q[qh]
			qh += 1
			for nb_v in adj.get(cur, []):
				var nb = int(nb_v)
				if not bfs_vis.has(nb):
					bfs_vis[nb] = true
					q.append(nb)
		_check(bfs_vis.size() == rooms.size(), "seed %d 门图 BFS 全图可达" % seed_i)
		_check(doors.size() >= rooms.size() - 1, "门数不少于生成树 R-1")
		if doors.size() > rooms.size() - 1:
			loops_maps += 1
		var has_dead_end = false
		for rk: Variant in adj.keys():
			if (adj[rk] as Array).size() == 1:
				has_dead_end = true
		if has_dead_end:
			dead_end_maps += 1
		_check(initial_count == 1, "每图恰好一个初始房")
		_check(has_workbench_safe, "每图存在可达的单格安全工作台候选房")
		c_min = mini(c_min, total_cells)
		c_max = maxi(c_max, total_cells)
		_check(total_cells >= 40 and total_cells <= 55 and total_cells == independent_cells.size(), "seed %d 独立统计总占格在 40～55 且无重复（%d）" % [seed_i, total_cells])

	var t1 = Time.get_ticks_usec()
	var ms_total = float(t1 - t0) / 1000.0
	_note("500 次纯生成+完整校验耗时 %.1f ms（均值 %.3f ms/图），R∈[%d,%d] C∈[%d,%d]，含环路图=%d，含死胡同图=%d，多敌房计数=%d，部分有敌多格计数=%d，无敌普通房计数=%d" % [
		ms_total, ms_total / 500.0, r_min, r_max, c_min, c_max, loops_maps, dead_end_maps, multi_enemy_rooms, partial_enemy_rooms, empty_normal_rooms
	])
	_note("E03 箱=%d 命中墙=%d/%d 无箱普通房=%d/%d" % [chest_count, groups, wall_count, empty_rooms, normal_rooms])
	_check(groups > 0 and chest_count > groups and empty_rooms > 0, "包含多箱墙与空房")
	_check(r_min >= 25 and r_max <= 35 and c_min >= 40 and c_max <= 55, "500 图极值均在双重预算内")
	_check(loops_maps > 0 and dead_end_maps > 0, "500 图中同时存在带环路与带死胡同的地图")
	_check(multi_enemy_rooms > 0 and partial_enemy_rooms > 0 and empty_normal_rooms > 0, "生成包含多敌房、部分格有敌多格房与无敌普通房")

	var total_rooms_seen = 0
	for s in [1, 2, 3, 4]:
		total_rooms_seen += int(seen_sizes[s])
	var expected_size_counts = {1: 1, 2: 2, 3: 6, 4: 19}
	for s in [1, 2, 3, 4]:
		_check(int(seen_orients[s].size()) == int(expected_size_counts[s]), "500 次真实 generate 覆盖尺寸 %d 的全部 %d 种朝向" % [s, int(expected_size_counts[s])])
	var target_ratios = {1: 0.60, 2: 0.25, 3: 0.10, 4: 0.05}
	for s in [1, 2, 3, 4]:
		var ratio = float(int(seen_sizes[s])) / maxf(1.0, float(total_rooms_seen))
		_check(absf(ratio - float(target_ratios[s])) <= 0.05, "尺寸 %d 汇总比例 %.4f 接近目标 %.2f（±5%% 倾向区间）" % [s, ratio, float(target_ratios[s])])
		_note("房型尺寸 %d 占比 %.2f%%（目标 %.0f%%）" % [s, ratio * 100.0, float(target_ratios[s]) * 100.0])

	# 种子复现与全局 RNG 无关
	var a: Dictionary = gen.generate(bp, 777)
	seed(424242)
	randf()
	randi_range(1, 1000)
	var b: Dictionary = gen.generate(bp, 777)
	_check(_serialize_pure_map(a) == _serialize_pure_map(b), "相同 seed 与不同全局 RNG 状态下生成完全一致")
	var rand_res: Dictionary = gen.generate(bp, 0)
	var repro: Dictionary = gen.generate(bp, int(rand_res["seed"]))
	_check(_serialize_pure_map(rand_res) == _serialize_pure_map(repro), "seed=0 记录的实际 seed 可精确复现")

	# 四种单一尺寸倾向生成（8 房含 3 个强制单格：初始+工作台+医疗，其余 5 房按目标尺寸）
	for target_s in [1, 2, 3, 4]:
		var sbp = bp.duplicate() as MapBlueprint
		sbp.single_cell_ratio = 1.0 if target_s == 1 else 0.0
		sbp.double_cell_ratio = 1.0 if target_s == 2 else 0.0
		sbp.triple_cell_ratio = 1.0 if target_s == 3 else 0.0
		sbp.quad_cell_ratio = 1.0 if target_s == 4 else 0.0
		sbp.min_room_count = 8
		sbp.max_room_count = 8
		var exact_c: int = 3 + 5 * int(target_s)
		sbp.min_total_cells = exact_c
		sbp.max_total_cells = exact_c
		for s_seed in range(1, 6):
			var r: Dictionary = gen.generate(sbp, s_seed * 17 + int(target_s))
			_check(bool(r.get("ok", false)) and gen.validate_map_data(r, sbp, true) == "", "强制单一尺寸 %d 生成合法" % int(target_s))

	# 小图调试资源与 2 房极小旧配置
	var small_tres: MapBlueprint = load("res://ExpeditionSystem/WorldSystem/Scripts/debug_small_mapblueprint.tres")
	_check(small_tres != null and small_tres.validate_config() == "", "debug_small_mapblueprint.tres 可加载且配置合法")
	for i in range(1, 31):
		var r: Dictionary = gen.generate(small_tres, i * 31)
		_check(bool(r.get("ok", false)) and (r["rooms"] as Dictionary).size() == 8, "小图蓝图固定 8 房生成成功")
	var tiny = bp.duplicate() as MapBlueprint
	tiny.use_legacy_room_count = true
	tiny.base_room_count = 2
	tiny.count_variance = 0.0
	tiny.min_total_cells = -1
	tiny.max_total_cells = -1
	for i in range(1, 11):
		var rt: Dictionary = gen.generate(tiny, i)
		_check(not bool(rt.get("ok", true)) and str(rt.get("error", "")) != "" and (rt["rooms"] as Dictionary).is_empty() and (rt["doors"] as Dictionary).is_empty(), "2 房极小随机布局无法满足工作台+医疗双安全房保底而明确失败且 rooms/doors 为空")
	var tiny3 = tiny.duplicate() as MapBlueprint
	tiny3.base_room_count = 3
	for i in range(1, 11):
		var rt3: Dictionary = gen.generate(tiny3, i)
		_check(bool(rt3.get("ok", false)) and (rt3["rooms"] as Dictionary).size() == 3 and gen.validate_map_data(rt3, tiny3, true) == "", "3 房最小合法随机布局满足双安全房保底并通过 validate_map_data")

	# 固定布局包含全部 19 个四格固定朝向 + 初始 + 2 个独立安全单格
	var specs: Array = [
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {Vector2i.ZERO: -1}),
		_spec(1, [Vector2i(0, 1)], Vector2i(0, 1), {Vector2i(0, 1): -1}),
		_spec(1, [Vector2i(0, -1)], Vector2i(0, -1), {Vector2i(0, -1): -1}),
	]
	var occ = {Vector2i.ZERO: true, Vector2i(0, 1): true, Vector2i(0, -1): true}
	var quads: Array = Shapes.get_orientations_for_size(4)
	for o_val in quads:
		var orient: Array[Vector2i] = o_val
		var placed: Array[Vector2i] = []
		for ox in range(-16, 32):
			for oy in range(-16, 32):
				var cand: Array[Vector2i] = []
				var overlap = false
				for lc in orient:
					var c: Vector2i = Vector2i(ox, oy) + lc
					if occ.has(c):
						overlap = true
						break
					cand.append(c)
				if overlap:
					continue
				var touches = false
				for c in cand:
					for st in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						if occ.has(c + st):
							touches = true
				if touches:
					placed = cand
					break
			if not placed.is_empty():
				break
		_check(placed.size() == 4, "全 19 朝向链式固定布局：每个朝向均找到不重叠边邻接位置")
		var emap = {}
		for c in placed:
			occ[c] = true
			emap[c] = -1
		specs.append(_spec(1, placed, placed[0], emap))
	var fixed_res: Dictionary = gen.generate_from_layout(bp, specs, 123)
	_check(bool(fixed_res.get("ok", false)) and gen.validate_map_data(fixed_res, bp, false) == "", "含全部 19 个四格朝向的双安全房固定布局地图通过完整校验")
	_check((fixed_res["rooms"] as Dictionary).size() == 22, "固定布局逻辑房数为 22（初始+2 安全单格+19 四格）")

	_check(await _verify_medical_map_generation_and_placement(gen), "05D 500 种子与多强度地图医疗/工作台保底与复现检查执行完成")

	gen.queue_free()
	return true


func _room_at_cells(rooms: Dictionary, cell: Vector2i) -> RoomData:
	for v in rooms.values():
		var rd: RoomData = v
		if rd.has_cell(cell):
			return rd
	return null




# 纯生成结果的规范化字符串表示（用于复现一致性比较）。
func _serialize_pure_map(data: Dictionary) -> String:
	var parts: Array[String] = []
	var rooms: Dictionary = data["rooms"]
	var keys: Array = rooms.keys()
	keys.sort()
	for k in keys:
		var rd: RoomData = rooms[k]
		var cs = PackedStringArray()
		for c in rd.get_occupied_cells():
			cs.append("%d,%d" % [c.x, c.y])
		var es = PackedStringArray()
		for cell in rd.get_occupied_cells():
			for d in [1, 2, 3, 4]:
				es.append(str(rd.get_edge_type(cell, d)))
		var ens = PackedStringArray()
		for inst in rd.get_enemy_instances():
			ens.append("%d@%d,%d:%d:%d" % [inst.instance_id, inst.cell.x, inst.cell.y, inst.enemy_id, inst.get_state()])
		parts.append("%d|%d|%s|%s|%s" % [rd.room_id, int(rd.room_type), ",".join(cs), ",".join(es), ",".join(ens)])
	var doors: Dictionary = data["doors"]
	var dpos: Array = doors.keys()
	dpos.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x if a.x != b.x else a.y < b.y)
	for p in dpos:
		var lk = doors[p]
		parts.append("D%d@%s->%s:%d,%d" % [lk.door_id, str(p), str(lk.orientation), lk.room_id_a, lk.room_id_b])
	return ";".join(parts)


# ---------------------------------------------------------------------------
# S3 异常配置矩阵、验证器反作弊、场景级 init_map 失败回滚与恢复
# ---------------------------------------------------------------------------
func _stage_s3_config_and_validator() -> bool:
	var gen = _new_generator()
	var base_bp: MapBlueprint = load(BP_PATH)
	var bad_bps: Array = []

	var b1 = base_bp.duplicate() as MapBlueprint; b1.min_room_count = 40; b1.max_room_count = 20; bad_bps.append(b1)
	var b2 = base_bp.duplicate() as MapBlueprint; b2.min_total_cells = 50; b2.max_total_cells = 40; bad_bps.append(b2)
	var b3 = base_bp.duplicate() as MapBlueprint; b3.boss_count = 30; bad_bps.append(b3)
	var b4 = base_bp.duplicate() as MapBlueprint
	b4.quad_cell_ratio = 1.0; b4.single_cell_ratio = 0.0; b4.double_cell_ratio = 0.0; b4.triple_cell_ratio = 0.0
	b4.min_room_count = 30; b4.max_room_count = 30; b4.min_total_cells = 40; b4.max_total_cells = 55; bad_bps.append(b4)
	var b5 = base_bp.duplicate() as MapBlueprint
	b5.single_cell_ratio = 0.0; b5.double_cell_ratio = 0.0; b5.triple_cell_ratio = 0.0; b5.quad_cell_ratio = 0.0; bad_bps.append(b5)
	var b6 = base_bp.duplicate() as MapBlueprint; b6.encounter_warning_radius = 6.0; b6.encounter_trigger_radius = 7.5; bad_bps.append(b6)
	var b7 = base_bp.duplicate() as MapBlueprint; b7.room_type_weights = {0: 100}; bad_bps.append(b7)
	var b8 = base_bp.duplicate() as MapBlueprint; b8.room_type_weights = {999: 100}; bad_bps.append(b8)
	var b9 = base_bp.duplicate() as MapBlueprint; b9.room_type_weights = {1: 0}; bad_bps.append(b9)
	var b10 = base_bp.duplicate() as MapBlueprint; b10.boss_count = 1; bad_bps.append(b10) # 缺 level 2 模板明确报错
	var b11 = base_bp.duplicate() as MapBlueprint; b11.extra_connection_chance = -0.1; bad_bps.append(b11)
	var b12 = base_bp.duplicate() as MapBlueprint; b12.enemy_spawn_chance = 1.2; bad_bps.append(b12)
	var b13 = base_bp.duplicate() as MapBlueprint; b13.use_legacy_room_count = true; b13.base_room_count = 0; bad_bps.append(b13)
	var b14 = base_bp.duplicate() as MapBlueprint; b14.encounter_trigger_radius = 0.0; bad_bps.append(b14)

	for i in bad_bps.size():
		var bp_bad: MapBlueprint = bad_bps[i]
		var bt0 = Time.get_ticks_usec()
		var r: Dictionary = gen.generate(bp_bad, 500 + i)
		var elapsed_ms = float(Time.get_ticks_usec() - bt0) / 1000.0
		_check(
			not bool(r.get("ok", true)) and str(r.get("error", "")) != "" and (r["rooms"] as Dictionary).is_empty() and (r["doors"] as Dictionary).is_empty(),
			"不可满足配置 #%d 明确失败且 rooms/doors 为空（原因：%s）" % [i, str(r.get("error", ""))]
		)
		_check(elapsed_ms < 1000.0, "不可满足配置 #%d 有界快速失败（%.1f ms < 1000 ms）" % [i, elapsed_ms])

	# 固定布局非法 spec 负例
	var bad_fixed_cases: Array = []
	bad_fixed_cases.append([
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {}),
		_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1}),
		_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1}),
	]) # 两房重叠
	bad_fixed_cases.append([
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {}),
		_spec(1, [Vector2i(2, 0), Vector2i(3, 1)], Vector2i(2, 0), {Vector2i(2, 0): -1}),
	]) # 房占格仅对角连接
	bad_fixed_cases.append([
		_spec(1, [Vector2i.ZERO], Vector2i.ZERO, {}),
	]) # 缺 INITIAL
	bad_fixed_cases.append([
		_spec(0, [Vector2i(1, 0)], Vector2i(1, 0), {}),
		_spec(1, [Vector2i(2, 0)], Vector2i(2, 0), {Vector2i(2, 0): -1}),
	]) # INITIAL 不在 (0,0)
	bad_fixed_cases.append([
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {}),
		_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1, Vector2i(2, 0): 1001}),
	]) # 敌配置键不属于该 spec 占格（is_valid 拒绝）
	bad_fixed_cases.append([
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {}),
		_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1}),
		_spec(1, [Vector2i(2, 0)], Vector2i(2, 0), {Vector2i(2, 0): 999999}),
	]) # 不存在敌人模板 ID
	for i in bad_fixed_cases.size():
		var placements: Array = bad_fixed_cases[i]
		var r: Dictionary = gen.generate_from_layout(base_bp, placements, 99)
		_check(not bool(r.get("ok", true)) and str(r.get("error", "")) != "" and (r["rooms"] as Dictionary).is_empty(), "固定布局负例 #%d 明确失败" % i)

	# 验证器反作弊：篡改内部边或注入悬空门后必须报错
	var good: Dictionary = gen.generate(base_bp, 321)
	_check(bool(good.get("ok", false)) and gen.validate_map_data(good, base_bp, true) == "", "反作弊基线图合法")
	# 找一个 INTERNAL_OPEN 边改为 SOLID_WALL
	var tampered = false
	for rd_v in (good["rooms"] as Dictionary).values():
		var rd: RoomData = rd_v
		for cell in rd.get_occupied_cells():
			for dir in [1, 2, 3, 4]:
				if rd.get_edge_type(cell, dir) == int(RoomData.EdgeType.INTERNAL_OPEN) and not tampered:
					var states = {}
					for d in [1, 2, 3, 4]:
						states[d] = rd.get_edge_type(cell, d)
					states[dir] = int(RoomData.EdgeType.SOLID_WALL)
					rd.set_cell_edges(cell, states)
					tampered = true
	_check(tampered and gen.validate_map_data(good, base_bp, true) != "", "篡改内部开放边为墙后 validate_map_data 报错")

	# 伪造一扇朝图外/不存在邻格的悬空门
	var good2: Dictionary = gen.generate(base_bp, 322)
	var fake_pos = Vector2(99999.0, 99999.0)
	var fake_link = MapContracts.DoorLinkData.new(9999, Vector2i(5000, 5000), Vector2i(5001, 5000), 0, 1, fake_pos, "horizontal")
	(good2["doors"] as Dictionary)[fake_pos] = fake_link
	_check(gen.validate_map_data(good2, base_bp, true) != "", "注入悬空/朝外伪造门后 validate_map_data 报错")

	# 场景级 init_map 失败回滚与随后恢复（真实 ExpeditionSystem 场景）
	var ok_boot = await _setup_exp(base_bp, [], 1234)
	_check(ok_boot, "场景初始标准地图装配成功")
	if ok_boot:
		var bad_scene_bp = base_bp.duplicate() as MapBlueprint
		bad_scene_bp.min_room_count = 50
		bad_scene_bp.max_room_count = 40
		var before_enter_signal_count: int = _world.logical_room_entered.get_connections().size()
		var fail_res: bool = _world.init_map(bad_scene_bp, [], 555)
		_check(not fail_res, "init_map 对非法蓝图返回 false")
		_check(int(_world.get("current_state")) == _world_state_init and (_world.get("mapdata") as Dictionary).is_empty(), "失败后 World 保持 INIT 且 mapdata 为空")
		_check(_world.room_set.get_child_count() == 0 and _world.door_set.get_child_count() == 0, "失败回滚后 RoomSet/DoorSet 子节点全为 0（无半张地图）")
		var p: CharacterBody3D = _world.player_visual.player
		_check(not p.is_active and not bool(_world.player_visual.head.get("is_active")) and int(_world.get("current_state")) == _world_state_init, "失败后探索移动与视角输入均被挂起且保持 INIT")
		_check(_world.logical_room_entered.get_connections().size() == before_enter_signal_count, "多次 init_map 后 logical_room_entered 连接数无增长")

		# 仅 1 个单格安全房的运行时固定布局必须明确失败且不残留设施，随后可用双安全房固定布局恢复
		var one_safe_placements: Array = [
			_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {Vector2i.ZERO: -1}),
			_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1}),
		]
		var one_safe_ok: bool = _world.init_map(base_bp, one_safe_placements, 5551)
		_check(not one_safe_ok, "运行时 init_map 仅有 1 个单格安全房时明确失败（工作台与医疗不能共用挂点）")
		_check(int(_world.get("current_state")) == _world_state_init and (_world.get("mapdata") as Dictionary).is_empty(), "单安全房失败后 World 保持 INIT 且 mapdata 为空")
		_check(_world.room_set.get_child_count() == 0 and _world.door_set.get_child_count() == 0 and _world.room_set.get_medical_facility_count() == 0 and _world.room_set.get_workbench_facility_count() == 0, "单安全房失败后房间、门、工作台与医疗设施全部清理无残留")

		# 恢复到合法双安全房小固定布局
		var placements: Array = [
			_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {Vector2i.ZERO: -1}),
			_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1}),
			_spec(1, [Vector2i(0, 1)], Vector2i(0, 1), {Vector2i(0, 1): -1}),
		]
		var rec_ok: bool = _world.init_map(base_bp, placements, 556)
		_check(rec_ok, "失败中止后同一 World 可用合法双安全房固定布局恢复 init_map")
		await _settle_physics(5)
		_check(int(_world.get("current_state")) == _world_state_explore and bool(p.is_active), "恢复后重新进入 EXPLORE 并恢复移动控制")
		_check(_world.get_player_room() != null and _world.get_player_room().room_id == 0, "恢复后玩家在初始房内")
		_check(_world.room_set.get_workbench_facility_count() == 1 and _world.room_set.get_medical_facility_count() == 1 and _world.room_set.get_workbench_rooms()[0] != _world.room_set.get_medical_rooms()[0], "恢复后恰好 1 工作台 + 1 医疗且分房")

	_verify_medical_room_data_and_room_guards()
	await _verify_battle_room_medical_mount_guards()

	await _free_exp()
	gen.queue_free()
	return true


# ---------------------------------------------------------------------------
# S4 真实多格场景装配、三态墙、物理射线与按键行走
# ---------------------------------------------------------------------------
func _stage_s4_scene_assembly_and_walk() -> bool:
	var bp = _make_fixed_bp(1.0)
	var ok = await _setup_exp(bp, _gallery_specs(), 2026)
	_check(ok, "S4 多房型组合固定地图装配进入 EXPLORE")
	if not ok:
		return false

	# 逻辑房与场景实例一对一（8 个逻辑房 20 个占格）
	_check((_world.mapdata["rooms"] as Dictionary).size() == 8, "mapdata.rooms 逻辑房数为 8")
	_check(_world.room_set.get_child_count() == 8, "RoomSet 下 BattleRoom 实例数为 8（非格数 20）")
	var total_cells_count = 0
	for rd in _world.get_logical_rooms():
		total_cells_count += rd.get_cell_count()
	_check(total_cells_count == 20, "8 个逻辑房总占格为 20")
	var boxes := 0
	for data in _world.get_logical_rooms():
		var view: BattleRoom = _world.room_set.get_room_instance(data)
		for cell_view in view.cells_root.get_children():
			_check(not cell_view.has_node("Rubble"), "已移除四角石堆")
		_check(view.chest_root.get_child_count() == data.get_loot_chests().size(), "数据和实体数量一致")
		for entry in data.get_loot_chests():
			var body := view.chest_root.get_node(entry.get_id()) as StaticBody3D
			_check(body.transform == entry.local_transform and body.get_node("BodyShape").shape is BoxShape3D, "实体碰撞与局部变换")
			boxes += 1
	_check(boxes > 0, "真实场景生成宝箱")
	_check(_world.get_room_id_at_cell(Vector2i(6, 1)) == 5 and _world.get_room_at_cell(Vector2i(2, 3)) != null and _world.get_room_at_cell(Vector2i(2, 3)).room_id == 6, "任意非锚点占格可定位所属逻辑房")

	# 工作台与医疗各占一个单格安全普通房（房 1 或追加的房 7），不共房；两者全局各 1 个
	_check(_world.room_set.get_workbench_facility_count() == 1, "全图恰好 1 个工作台")
	_check(_world.room_set.get_medical_facility_count() == 1, "全图恰好 1 个医疗设施")
	var wb_rooms: Array = _world.room_set.get_workbench_rooms()
	_check(wb_rooms.size() == 1 and [1, 7].has((wb_rooms[0] as RoomData).room_id), "工作台位于预留的单格安全普通房候选（房 1 或房 7，多格无敌房不入选）")
	_check((wb_rooms[0] as RoomData).get_cell_count() == 1 and (wb_rooms[0] as RoomData).get_configured_enemy_count() == 0, "工作台房确为单格零配置敌人")
	var med_rooms: Array = _world.room_set.get_medical_rooms()
	_check(med_rooms.size() == 1 and wb_rooms.size() == 1 and med_rooms[0] != wb_rooms[0] and [1, 7].has((med_rooms[0] as RoomData).room_id), "医疗设施位于另一个独立安全单格普通房且不与工作台共房")
	_check((med_rooms[0] as RoomData).get_cell_count() == 1 and (med_rooms[0] as RoomData).get_configured_enemy_count() == 0 and (med_rooms[0] as RoomData).room_type == RoomData.RoomType.NORMAL, "医疗房为单格零配置敌人 NORMAL 房")
	var init_rd: RoomData = _world.get_initial_room()
	_check(_world.room_set.get_extraction_facility(init_rd) != null, "初始房撤离升降梯存在")
	_check(_world.get_player_room() != null and _world.get_player_room().room_id == 0, "玩家初始位置网格占用解析为初始房 0")

	# 门节点数量与字典一致且无重复位置
	var doors: Dictionary = _world.mapdata.get("doors", {})
	_check(_world.door_set.get_child_count() == doors.size(), "DoorSet 门节点数等于 DoorLinkData 数（%d）" % doors.size())
	_check(doors.size() >= 7, "7 个连通逻辑房至少有 6 扇门（实际 %d）" % doors.size())

	var owner_by_cell = {}
	for rd in _world.get_logical_rooms():
		for c in rd.get_occupied_cells():
			owner_by_cell[c] = rd.room_id

	# 三态墙节点、内部射线穿透、未连接实心墙拦截、地板与天花连续
	for rd in _world.get_logical_rooms():
		var ri: BattleRoom = _world.room_set.get_room_instance(rd)
		_check(ri != null and ri.cells_root.get_child_count() == rd.get_cell_count(), "每个逻辑房仅 1 个 BattleRoom 且每占格恰有 1 个单元结构")
		for cell in rd.get_occupied_cells():
			var cell_node = ri.cells_root.get_node_or_null("Cell_%d_%d" % [cell.x, cell.y]) as Node3D
			_check(cell_node != null, "存在单元节点 Cell_%d_%d" % [cell.x, cell.y])
			if cell_node == null:
				continue
			_check(cell_node.get_node("FloorRoot").get_child_count() == 1 and cell_node.get_node("CeilingRoot").get_child_count() == 1, "每格恰有 1 个地板与 1 个天花实例")
			var center3 = Grid.cell_to_world_origin(cell)
			# 地板/天花碰撞射线（偏移避开初始升降梯平台）
			var f_from = center3 + Vector3(4.0, 3.0, 4.0)
			var f_to = center3 + Vector3(4.0, -1.0, 4.0)
			var fq = PhysicsRayQueryParameters3D.create(f_from, f_to, 1)
			fq.collide_with_areas = false
			var fhit: Dictionary = _world.player_visual.get_world_3d().direct_space_state.intersect_ray(fq)
			_check(not fhit.is_empty() and absf(float(fhit["position"].y) - 0.04) < 0.03, "格内地板碰撞面连续 y≈0.04（cell %s）" % str(cell))
			var cq = PhysicsRayQueryParameters3D.create(center3 + Vector3(4.0, 1.0, 4.0), center3 + Vector3(4.0, 11.0, 4.0), 1)
			cq.collide_with_areas = false
			var chit: Dictionary = _world.player_visual.get_world_3d().direct_space_state.intersect_ray(cq)
			_check(not chit.is_empty() and absf(float(chit["position"].y) - 9.85) < 0.05, "格内天花碰撞面连续（cell %s）" % str(cell))

			for dir in [1, 2, 3, 4]:
				var step: Vector2i = Grid.dir_step(dir)
				var mount_name: String = ri._wall_mount_name(dir)
				var mount: Node = cell_node.get_node(mount_name)
				var edge = rd.get_edge_type(cell, dir)
				if edge == int(RoomData.EdgeType.INTERNAL_OPEN):
					_check(mount.get_child_count() == 0, "同房内部开放边不挂载任何墙/门墙节点")
					var ncell: Vector2i = cell + step
					var perp = Vector2(float(-step.y), float(step.x))
					for off in [-2.0, 0.0, 2.0]:
						for h in [0.5, 1.2, 2.0]:
							var a2: Vector2 = Grid.cell_to_world_xz(cell) + perp * float(off)
							var b2: Vector2 = Grid.cell_to_world_xz(ncell) + perp * float(off)
							_check(not _ray_hit(Vector3(a2.x, float(h), a2.y), Vector3(b2.x, float(h), b2.y)), "内部开放边物理射线无残留碰撞（off=%s h=%s）" % [str(off), str(h)])
				elif edge == int(RoomData.EdgeType.DOOR_WALL):
					_check(mount.get_child_count() == 1, "外部门墙边挂 DoorWall 实例")
				elif edge == int(RoomData.EdgeType.SOLID_WALL):
					_check(mount.get_child_count() == 1, "外部完整墙边挂 Wall 实例")
					if owner_by_cell.has(cell + step) and int(owner_by_cell[cell + step]) != rd.room_id:
						var a2s = Grid.cell_to_world_xz(cell)
						var b2s = Grid.cell_to_world_xz(cell + step)
						_check(_ray_hit(Vector3(a2s.x, 1.0, a2s.y), Vector3(b2s.x, 1.0, b2s.y)), "相邻异房未选中连接的共享边生成完整墙并阻挡射线")

	# 1) 同房内部跨格真实按键行走：不重复逻辑入房、不重复发现、位置格更新
	var entered_ids: Array = []
	var on_enter = func(rid: int, _cell: Vector2i) -> void: entered_ids.append(rid)
	_world.logical_room_entered.connect(on_enter)

	_place_player_xz(15.2, 0.0, 0.0)
	await _settle_physics(4)
	_check(_world.get_player_room_id() == 2 and _world.get_player_cell() == Vector2i(1, 0), "双格房起点定位在房 2 的格 (1,0)")
	var discovered_before_walk: Array[int] = _world.get_explored_room_ids()
	entered_ids.clear()
	var w1: Dictionary = await _walk_toward(Vector2(30.4, 0.0), 650, false, 0.4)
	_check(bool(w1["reached"]) and int(_world.get("current_state")) == _world_state_explore, "真实按键从格 (1,0) 走到同房格 (2,0)")
	_check(int(_world.get("player_room_id")) == 2 and _world.get_player_cell() == Vector2i(2, 0), "跨格后仍在逻辑房 2，player_cell 更新为 (2,0)")
	_check(entered_ids.is_empty(), "同房内部跨格未触发任何 logical_room_entered 信号")
	_check(_world.get_explored_room_ids() == discovered_before_walk, "同房内部跨格不增加逻辑房发现记录")
	var snap_after: MapContracts.ExpeditionMapSnapshot = _world.get_expedition_map_snapshot()
	_check(snap_after.player_cell == Vector2i(2, 0) and snap_after.has_player_cell, "地图快照绿点位置携带实际占用格 (2,0)")
	var room2_in_snap = 0
	for rs in snap_after.rooms:
		if int(rs.room_id) == 2:
			room2_in_snap += 1
			_check(rs.cells.size() == 2, "已发现双格房快照携带完整 2 格")
	_check(room2_in_snap == 1, "快照中逻辑房 2 只出现一次")

	# 2) 2×2 O 房斜穿四格拼角顶点（从 (1,1) 中心到 (2,2) 中心）
	_place_player_xz(15.2, 15.2, 0.0)
	await _settle_physics(4)
	entered_ids.clear()
	var w2: Dictionary = await _walk_toward(Vector2(30.4, 30.4), 650, false, 0.4)
	_check(bool(w2["reached"]) and _world.get_player_cell() == Vector2i(2, 2), "四格 2×2 大厅斜穿内部拼角顶点真实通行")
	_check(int(_world.get("player_room_id")) == 4 and entered_ids.is_empty(), "斜穿拼角顶点仍属同一逻辑房 4 且无重复逻辑入房")
	_check(_player_capsule_free(), "行走结束后玩家胶囊无环境重叠")

	# 3) 三格转角沿内部格连线行走
	_place_player_xz(15.2, -15.2, 0.0)
	await _settle_physics(4)
	entered_ids.clear()
	var wl1: Dictionary = await _walk_toward(Vector2(30.4, -15.2), 600, false, 0.4)
	var wl2: Dictionary = await _walk_toward(Vector2(30.4, -30.4), 600, false, 0.4)
	_check(bool(wl1["reached"]) and bool(wl2["reached"]) and _world.get_player_cell() == Vector2i(2, -2), "三格 L 转角经内部边依次走遍拐角两格")
	_check(entered_ids.is_empty() and int(_world.get("player_room_id")) == 3, "三格转角跨格不重复逻辑入房")

	# 4) 四格长厅冲刺贯穿 4 格
	_place_player_xz(45.6, 15.2, 0.0)
	await _settle_physics(4)
	var wi: Dictionary = await _walk_toward(Vector2(91.2, 15.2), 1200, true, 0.5)
	_check(bool(wi["reached"]) and _world.get_player_cell() == Vector2i(6, 1), "四格长厅冲刺贯穿到达末端格 (6,1)")

	# 5) 开门不算发现、真实走入跨门只记 1 次逻辑入房、远离后自动关门不封路
	_world.logical_room_entered.disconnect(on_enter)
	_check(not _world.get_explored_room_ids().has(1), "开门前工作台房 1 尚未被发现")
	var link_0_1 = _link_between(0, 1)
	_check(link_0_1 != null, "初始房 0 与安全房 1 间存在门连接")
	var door_01: Node3D = await _open_door_via_f(link_0_1, true)
	_check(door_01 != null and bool(door_01.get("is_open")), "F 打开初始房到房 1 的门")
	_check(not _world.get_explored_room_ids().has(1), "仅开门后邻房 1 仍未被发现（不提前揭露）")
	_check(int(_world.get("current_state")) == _world_state_explore and not bool(_em.battle_manager.get("is_battle_active")), "仅开门不触发战斗准备或战斗")

	var enter_count = [0]
	var on_enter2 = func(_rid: int, _cell: Vector2i) -> void: enter_count[0] += 1
	_world.logical_room_entered.connect(on_enter2)
	var target_room1_xz = Grid.cell_to_world_xz(Vector2i(0, -1))
	var w_cross: Dictionary = await _walk_toward(target_room1_xz, 900, false, 0.5)
	_check(bool(w_cross["reached"]) and int(_world.get("player_room_id")) == 1, "真实步行穿过开启的门进入逻辑房 1")
	_check(enter_count[0] == 1 and _world.get_explored_room_ids().has(1), "实际入房仅触发 1 次 logical_room_entered 并记录发现")
	_world.logical_room_entered.disconnect(on_enter2)
	# 玩家已深入房 1（距门远超 2 米），等门自动关闭
	await _settle_physics(70)
	_check(door_01 != null and is_instance_valid(door_01) and not bool(door_01.get("is_open")), "远离超过 2 米后房门按原规则自动关闭且不改变探索状态")
	_check(int(_world.get("current_state")) == _world_state_explore and bool(_world.player_visual.player.get("is_active")), "关门后玩家保持自由探索控制")

	await _free_exp()
	return true


# ---------------------------------------------------------------------------
# S5 地图发现快照、外轮廓几何、标记与 M 键控制
# ---------------------------------------------------------------------------
func _stage_s5_map_ui_and_discovery() -> bool:
	# 纯几何验证（独立 Control 实例，不入树）
	var helper: Control = _map_script.new()
	helper.size = Vector2(1920, 1080)
	helper.outline_width = 2.0

	var shape_cases = [
		{"cells": [Vector2i(0, 0)], "perim": 4.0},
		{"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)], "perim": 10.0},
		{"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)], "perim": 8.0},
		{"cells": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 2)], "perim": 10.0},
		{"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1)], "perim": 10.0},
		{"cells": [Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1)], "perim": 10.0},
	]
	for case_v in shape_cases:
		var typed_cells: Array[Vector2i] = []
		typed_cells.assign(case_v["cells"])
		var loops: Array = helper._build_outline_loops_cells(typed_cells)
		_check(loops.size() == 1, "单连通房间只生成 1 个外轮廓闭环（实际 %d）" % loops.size())
		var perim = 0.0
		var internal_seg_count = 0
		var cell_set = {}
		for c in typed_cells:
			cell_set[c] = true
		for loop_v in loops:
			var poly: PackedVector2Array = loop_v
			_check(poly.size() >= 4 and poly[0] == poly[poly.size() - 1], "轮廓多边形闭合")
			for i in range(poly.size() - 1):
				var a: Vector2 = poly[i]
				var b: Vector2 = poly[i + 1]
				perim += a.distance_to(b)
				# 每段线段两侧采样点必须恰好一侧属于本房 -> 证明绝不在内部画分隔线
				var mid = (a + b) * 0.5
				var dir = (b - a).normalized()
				var normal = Vector2(-dir.y, dir.x)
				var s1 = Vector2i(roundi((mid + normal * 0.25).x), roundi((mid + normal * 0.25).y))
				var s2 = Vector2i(roundi((mid - normal * 0.25).x), roundi((mid - normal * 0.25).y))
				var in1 = cell_set.has(s1)
				var in2 = cell_set.has(s2)
				if in1 == in2:
					internal_seg_count += 1
		_check(is_equal_approx(perim, float(case_v["perim"])), "外轮廓周长精确匹配并集周长（%.2f 期望 %.2f）" % [perim, float(case_v["perim"])])
		_check(internal_seg_count == 0, "轮廓线段中无任何同房内部边（违规段数 %d）" % internal_seg_count)

	# 玩家绿点使用实际占用格而非房间中心 + 长条在两种分辨率下完整适配
	for res in [Vector2(1280, 720), Vector2(1920, 1080)]:
		helper.size = res
		var long_cells: Array[Vector2i] = []
		for i in 8:
			long_cells.append(Vector2i(i, 0))
		var l_room = MapContracts.MapRoomSnapshot.new(5, long_cells, Vector2i.ZERO, false)
		# 玩家实际位于第 6 格 (5,0) 而非锚点 (0,0)
		var snap = MapContracts.ExpeditionMapSnapshot.new([l_room], Vector2i(5, 0), true, Vector2i.ZERO, true, 15.2)
		helper.display_map(snap)
		_check(helper.get("_snapshot") == snap, "ExpeditionMap 只缓存快照副本用于绘制")
		var layout: Dictionary = helper._get_map_layout(long_cells)
		_check(not layout.is_empty(), "长条多格房布局计算非空")
		var gc: Vector2 = layout["grid_center"]
		var pitch: float = layout["pitch"]
		var origin_s = helper.size * 0.5
		var loops_l: Array = helper._build_outline_loops_cells(long_cells)
		var all_inside = true
		for lp in loops_l:
			for pt in lp:
				var sp: Vector2 = origin_s + (pt - gc) * pitch
				if sp.x < 10.0 or sp.y < 10.0 or sp.x > res.x - 10.0 or sp.y > res.y - 10.0:
					all_inside = false
		_check(all_inside and pitch > 0.0 and pitch <= helper.preferred_room_size + 0.01, "8 格长条在 %s 下居中、等比且完整落在可视范围内（pitch=%.2f）" % [str(res), pitch])
		var p_player: Vector2 = origin_s + (Vector2(snap.player_cell) - gc) * pitch
		var p_anchor: Vector2 = origin_s + (Vector2(l_room.anchor_cell) - gc) * pitch
		_check(p_player.distance_to(p_anchor) > pitch * 4.0, "非锚点格的玩家标记位置与实际格一致而非房间锚点中心")
	helper.free()

	# 场景内快照保密与 M/Esc 控制恢复
	var bp = _make_fixed_bp(1.0)
	var ok = await _setup_exp(bp, _gallery_specs(), 2027)
	_check(ok, "S5 场景地图初始化成功")
	if not ok:
		return false

	var emap: Control = _em.get("expedition_map")
	_check(emap != null and not emap.visible, "运行时初始 M 地图隐藏")
	_place_player_xz(0.0, 2.2, 0.0)
	await _settle_physics(5)
	_check(_world.get_explored_room_ids() == [0], "初始只发现初始房逻辑 ID（快照不含未发现房）")
	var snap0: MapContracts.ExpeditionMapSnapshot = _world.get_expedition_map_snapshot()
	_check(snap0.rooms.size() == 1 and int(snap0.rooms[0].room_id) == 0, "初始快照仅包含初始房")

	_press_key(KEY_M)
	await _settle_physics(2)
	_check(bool(_em.get("_map_open")) and emap.visible, "按 M 打开地图")
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not bool(_world.player_visual.player.get("is_active")), "地图打开显示鼠标并挂起探索移动")
	_check(_world.player_visual.is_exploration_input_suspended(), "地图挂起标志生效")

	_press_key(KEY_ESCAPE)
	await _settle_physics(2)
	_check(bool(_em.get("_map_open")) and emap.visible, "按 Esc 不关闭远征地图（沿用原设计）")

	_press_key(KEY_M)
	await _settle_physics(3)
	_check(not bool(_em.get("_map_open")) and not emap.visible, "再按 M 关闭地图")
	_check(bool(_world.player_visual.player.get("is_active")) and not _world.player_visual.is_exploration_input_suspended(), "关闭地图恢复探索移动控制")
	_check(DisplayServer.get_name() == "headless" or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "非 headless 驱动下关闭地图恢复鼠标捕获（headless 不支持鼠标捕获）")

	# 同房内部移动只移动绿点快照（发现列表不变）且跨逻辑房触发逻辑入房通知
	_place_player_xz(15.2, 0.0)
	await _settle_physics(4)
	_check(_world.get_explored_room_ids().has(2), "实际进入双格房 2 后发现该逻辑房")
	var enter_sig: Array = []
	var cb = func(rid: int, c: Vector2i) -> void: enter_sig.append(Vector2i(rid, c.x))
	_world.logical_room_entered.connect(cb)
	_place_player_xz(30.4, 0.0)
	await _settle_physics(5)
	_check(enter_sig.is_empty() and _world.get_player_cell() == Vector2i(2, 0), "同房内换格只更新 player_cell 不重复发逻辑入房信号")
	_world.logical_room_entered.disconnect(cb)

	await _free_exp()
	return true


# ---------------------------------------------------------------------------
# S6 距离预警、遮挡、门外观察、触发边界、绕敌与防跳圈、模态门闩
# ---------------------------------------------------------------------------
# 标准四房遭遇测试布局：0 初始(0,0)、1 安全单格(0,1)、2 观察走廊(1,0)、3 敌人单格(2,0) 含 1 名 1001。
func _one_enemy_door_specs() -> Array:
	return [
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {Vector2i.ZERO: -1}),
		_spec(1, [Vector2i(0, 1)], Vector2i(0, 1), {Vector2i(0, 1): -1}),
		_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1}),
		_spec(1, [Vector2i(2, 0)], Vector2i(2, 0), {Vector2i(2, 0): 1001}),
	]


# 固定朝向直线移动（不走 pursuit 曲线）直到离开 EXPLORE 或到达 goal_xz。
func _move_fixed_dir_until(dir_vec: Vector2, max_frames: int, sprint: bool, goal_xz: Vector2, enemy_xz: Vector2) -> Dictionary:
	var dir = dir_vec.normalized()
	var player: CharacterBody3D = _world.player_visual.player
	_hold_key(KEY_W, true)
	if sprint:
		_hold_key(KEY_SHIFT, true)
	var triggered = false
	var goal_reached_in_explore = false
	var min_d = INF
	var frames_used = 0
	var pos_at_event = Vector2(player.global_position.x, player.global_position.z)
	for i in max_frames:
		frames_used = i + 1
		if not is_instance_valid(player):
			break
		var p_xz = Vector2(player.global_position.x, player.global_position.z)
		min_d = minf(min_d, p_xz.distance_to(enemy_xz))
		if int(_world.get("current_state")) != _world_state_explore:
			triggered = true
			pos_at_event = p_xz
			break
		if p_xz.distance_to(goal_xz) <= 0.45:
			goal_reached_in_explore = true
			pos_at_event = p_xz
			break
		player.rotation.y = atan2(-dir.x, -dir.y)
		await physics_frame
	_hold_key(KEY_W, false)
	_hold_key(KEY_SHIFT, false)
	await physics_frame
	var end_p = Vector2(player.global_position.x, player.global_position.z)
	min_d = minf(min_d, end_p.distance_to(enemy_xz))
	if int(_world.get("current_state")) != _world_state_explore:
		triggered = true
	return {
		"triggered": triggered,
		"goal_reached_in_explore": goal_reached_in_explore,
		"min_d": min_d,
		"frames": frames_used,
		"pos": end_p,
		"pos_at_event": pos_at_event,
		"state": int(_world.get("current_state")),
	}


# 将玩家放到敌人格心沿指定方向距离 d 的位置（与格心精确保持 d 的 XZ 距离）。
func _place_at_distance(enemy_xz: Vector2, dir_from_enemy: Vector2, d: float) -> float:
	_place_player_xz(enemy_xz.x + dir_from_enemy.x * d, enemy_xz.y + dir_from_enemy.y * d)
	return d


func _player_dist_to(enemy_xz: Vector2) -> float:
	var p: CharacterBody3D = _world.player_visual.player
	return Vector2(p.global_position.x - enemy_xz.x, p.global_position.z - enemy_xz.y).length()


func _stage_s6_distance_warning_and_trigger() -> bool:
	var bp = _make_fixed_bp(1.0)
	# ---- S6-A 门口视线距离、距离填充、门外不触发/不发现、关开门遮挡与恢复 ----
	var ok = await _setup_exp(bp, _one_enemy_door_specs(), 301)
	_check(ok, "S6-A 单人房遇敌布局就绪")
	if not ok:
		return false
	var room_a_id = 2
	var room_b_id = 3
	var rd_a: RoomData = _world.get_room_by_id(room_a_id)
	var rd_b: RoomData = _world.get_room_by_id(room_b_id)
	var instances_b: Array = rd_b.get_enemy_instances()
	_check(instances_b.size() == 1, "目标房 B 只配置 1 名敌人")
	var inst_b = instances_b[0]
	var enemy_xz: Vector2 = Grid.cell_to_world_xz(inst_b.cell)
	_check(enemy_xz.distance_to(Vector2(30.4, 0.0)) < 0.01, "敌人在格 (2,0) 精确格心 (30.4, 0)")
	_place_player_xz(0.0, 2.2)
	await _settle_physics(5)
	_check(_player_dist_to(enemy_xz) > 9.0, "初始站位距敌 >9 米")

	var link_ab = _link_between(room_a_id, room_b_id)
	_check(link_ab != null, "房 A 与房 B 相邻门连接存在")
	var door_ab: Node3D = await _open_door_via_f(link_ab, true)
	_check(door_ab != null and bool(door_ab.get("is_open")), "A→B 门已开启")
	_check(not _world.get_explored_room_ids().has(room_b_id), "仅开门后房 B 仍未发现")

	var axis_ab: Vector2 = _door_axis(link_ab) # cell_a 在房 A -> 指向房 B 的方向
	var dir_from_enemy_to_a = -axis_ab
	var label_b = _warning_label(room_b_id, inst_b.instance_id)
	_check(label_b != null, "目标敌人的 WarningLabel 节点存在")
	if label_b == null:
		return false
	var icon := label_b.get_node_or_null("Fill") as MeshInstance3D
	var material := icon.material_override as ShaderMaterial if icon != null else null
	_check(material != null and material.shader != null and icon.mesh is QuadMesh, "预警感叹号具有独立填充材质")
	if material == null or material.shader == null:
		return false
	_check(
		material.shader.resource_path == "res://Arts/Shader/EncounterWarning.gdshader"
		and not material.shader.code.contains("depth_test_disabled"),
		"预警使用遇敌着色器并保留深度测试"
	)

	# 门外观察点 d=7.65（位于房 A 侧门洞内）：有预警、无战斗、未入房不发现
	_place_at_distance(enemy_xz, dir_from_enemy_to_a, 7.65)
	await _settle_physics(5)
	_check(absf(_player_dist_to(enemy_xz) - 7.65) < 0.02, "门外观察点距离精确约 7.65")
	_check(_world.get_player_room_id() == room_a_id and _player_capsule_free(), "玩家在房 A 侧门洞内且胶囊无碰撞重叠")
	_check(label_b.visible and icon.is_visible_in_tree(), "门外开门后可见敌人显示预警标识")
	_check(int(_world.get("current_state")) == _world_state_explore and not bool(_em.battle_manager.get("is_battle_active")), "门外 7.65 米仅显示预警不触发战斗")
	_check(not _world.get_explored_room_ids().has(room_b_id), "门外观看不触发逻辑入房与地图发现")

	# 离开到 >9 米：预警隐藏
	_place_at_distance(enemy_xz, dir_from_enemy_to_a, 9.2)
	await _settle_physics(5)
	_check(not label_b.visible and int(_world.get("current_state")) == _world_state_explore, "距离大于 9 米（9.2）预警隐藏且正常探索")

	# 距离阈值与红色填充采样（全部在房 A 侧、开门直线无遮挡）
	var samples = [9.2, 9.01, 9.0, 8.8, 8.5, 8.25, 8.0, 7.7]
	var fills: Array[float] = []
	for d_v in samples:
		var dt = float(d_v)
		_place_at_distance(enemy_xz, dir_from_enemy_to_a, dt)
		await _settle_physics(4)
		var d_act = _player_dist_to(enemy_xz)
		_check(absf(d_act - dt) < 0.015, "采样距离准确（目标 %.2f 实测 %.3f）" % [dt, d_act])
		_check(_player_capsule_free(), "采样位置胶囊无环境重叠（d=%.2f）" % dt)
		_check(int(_world.get("current_state")) == _world_state_explore and not bool(_em.battle_manager.get("is_battle_active")), "距离 %.2f > 7.5 不触发战斗" % dt)
		if dt > 9.0:
			_check(not label_b.visible, "d=%.2f > 9 米不显示预警" % dt)
		else:
			_check(label_b.visible, "d=%.2f 位于预警区间显示标识" % dt)
			var fill := float(material.get_shader_parameter("fill_progress"))
			var expected := clampf((9.0 - d_act) / (9.0 - 7.5), 0.0, 1.0)
			_check(absf(fill - expected) < 0.015, "距离 %.2f 米红色填充与预期一致" % dt)
			fills.append(fill)
	_check(fills.size() == 6, "采集到 6 个预警带填充样本")
	for i in range(1, fills.size()):
		_check(fills[i] > fills[i - 1], "接近敌人时红色填充严格增加")
	_place_at_distance(enemy_xz, dir_from_enemy_to_a, 8.5)
	await _settle_physics(5)
	_check(absf(float(material.get_shader_parameter("fill_progress")) - 1.0 / 3.0) < 0.015, "远离敌人时红色填充下降")
	_check(not _world.get_explored_room_ids().has(room_b_id), "全部房 A 侧观察后房 B 仍未被揭露")

	# 关闭门阻隔（d=8.4 在预警距离内，关门后隐藏；重开 F 后恢复显示）
	_place_at_distance(enemy_xz, dir_from_enemy_to_a, 8.4)
	await _settle_physics(4)
	_check(label_b.visible and _player_capsule_free(), "关门前 d=8.4 预警可见且站位无重叠")
	door_ab.call("close_door")
	await _wait_until(func() -> bool: return not bool(door_ab.get("is_animating")) and not bool(door_ab.get("is_open")), 150, true)
	await _settle_physics(4)
	_check(not bool(door_ab.get("is_open")) and not label_b.visible, "关闭门后 d=8.4 距离虽小于 9 但预警被关闭的门遮挡隐藏")
	_check(int(_world.get("current_state")) == _world_state_explore, "关门状态不触发战斗")
	# 玩家距门 0.8 米（boundary 距敌 7.6 -> d=8.4 距门 0.8）仍在 F 交互范围内，真实 F 重开
	_press_key(KEY_F)
	await _wait_until(func() -> bool: return bool(door_ab.get("is_open")), 180, true)
	await _settle_physics(4)
	_check(bool(door_ab.get("is_open")) and label_b.visible, "F 重新开门后实际可见敌人的预警恢复显示")
	_check(not _world.get_explored_room_ids().has(room_b_id), "反复开关门观察始终不算发现邻房")

	# 已进入房 B 但距离仍 >7.5（d=7.55）：同房入房后发现且不触发；再跨到 d=7.499 触发
	_place_at_distance(enemy_xz, dir_from_enemy_to_a, 7.55)
	await _settle_physics(5)
	_check(_world.get_player_room_id() == room_b_id and _player_dist_to(enemy_xz) > 7.5, "玩家已进入房 B 但 XZ 距离 7.55 仍大于 7.5")
	_check(_world.get_explored_room_ids().has(room_b_id), "玩家真实进入房 B 后记录发现")
	_check(label_b.visible and int(_world.get("current_state")) == _world_state_explore, "同房内 7.5～9 米带内只显示近亮预警不触发")

	_place_at_distance(enemy_xz, dir_from_enemy_to_a, 7.499)
	await _settle_physics(2)
	_check(_player_dist_to(enemy_xz) <= 7.55, "已到达 7.5 米边界以内位置")
	var started: bool = await _wait_until(func() -> bool:
		return int(_world.get("current_state")) != _world_state_explore or bool(_em.battle_manager.get("is_battle_active"))
	, 30, true)
	_check(started, "距离 <= 7.5 米后自动发起战斗")
	_check(not label_b.visible, "进入战斗准备后探索预警立即隐藏")
	var in_battle: bool = await _wait_until(func() -> bool:
		return int(_world.get("current_state")) == _world_state_battle and bool(_em.battle_manager.get("is_battle_active"))
	, 2400, true)
	_check(in_battle and bool(_em.battle_manager.call("is_presentation_ready")), "准备运镜完成后进入 BATTLE 并开放表现")
	_check(int(_world.call("get_active_battle_instance_id")) == int(inst_b.instance_id), "战斗绑定到触发它的具体敌人实例 ID")

	# ---- S6-B 实心墙遮挡：距离 <9 米但隔墙不显示标识 ----
	var wall_specs: Array = [
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {Vector2i.ZERO: -1}),
		_spec(1, [Vector2i(0, 1)], Vector2i(0, 1), {Vector2i(0, 1): -1}),
		_spec(1, [Vector2i(1, 0), Vector2i(1, 1)], Vector2i(1, 0), {}),
		_spec(1, [Vector2i(2, 0), Vector2i(2, 1)], Vector2i(2, 0), {Vector2i(2, 0): 1001, Vector2i(2, 1): 1001}),
		_spec(1, [Vector2i(0, 2)], Vector2i(0, 2), {Vector2i(0, 2): -1}),
	]
	var bp_solid = _make_fixed_bp(0.0) # 只走生成树 -> 两房共享 2 条边只开 1 门，另一条必为 SOLID_WALL
	var ok_wall = await _setup_exp(bp_solid, wall_specs, 302)
	_check(ok_wall, "S6-B 实心墙遮挡场景就绪")
	if ok_wall:
		var r_a_id = 2
		var r_b_id = 3
		var rd_wa: RoomData = _world.get_room_by_id(r_a_id)
		var rd_wb: RoomData = _world.get_room_by_id(r_b_id)
		# 找一条跨 A/B 的 SOLID_WALL 格边
		var found_wall_pair = false
		var solid_ca = Vector2i.ZERO
		var solid_cb = Vector2i.ZERO
		for c in rd_wa.get_occupied_cells():
			for dir in [1, 2, 3, 4]:
				var n = c + Grid.dir_step(dir)
				if rd_wb.has_cell(n) and rd_wa.get_edge_type(c, dir) == int(RoomData.EdgeType.SOLID_WALL):
					solid_ca = c
					solid_cb = n
					found_wall_pair = true
		_check(found_wall_pair, "找到相邻异房之间的 SOLID_WALL 共享边（门未选在该边）")
		if found_wall_pair:
			var enemy_wall = rd_wb.get_enemy_at_cell(solid_cb)
			_check(enemy_wall != null, "实心墙后 B 侧格存在目标敌人实例")
			var e_wxz: Vector2 = Grid.cell_to_world_xz(solid_cb)
			var dir_b_to_a = Vector2(float(solid_ca.x - solid_cb.x), float(solid_ca.y - solid_cb.y)).normalized()
			# d=8.9：小于 9 米预警距离、大于 7.5 触发半径，且在 A 侧内墙外可自由站立（不嵌墙）
			_place_at_distance(e_wxz, dir_b_to_a, 8.9)
			await _settle_physics(6)
			_check(Grid.world_to_cell(_world.player_visual.player.global_position) == solid_ca, "隔墙站位属于 A 侧格")
			_check(_player_dist_to(e_wxz) < 9.0 and _player_dist_to(e_wxz) > 7.5 and _player_capsule_free(), "隔墙站位距敌 %.2f（<9、>7.5）且物理不嵌墙" % _player_dist_to(e_wxz))
			var lbl_w = _warning_label(r_b_id, enemy_wall.instance_id)
			_check(lbl_w != null and not lbl_w.visible, "隔墙距离虽 <9 米，预警标签仍隐藏（不隔墙泄露）")
			_check(int(_world.get("current_state")) == _world_state_explore and not bool(_em.battle_manager.get("is_battle_active")), "隔墙不触发战斗")

	# ---- S6-C 线段防跳圈正例与跨房负例（同房 I3 内部） ----
	var seg_specs: Array = [
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {Vector2i.ZERO: -1}),
		_spec(1, [Vector2i(0, 1)], Vector2i(0, 1), {Vector2i(0, 1): -1}),
		_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1}),
		_spec(1, [Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0)], Vector2i(3, 0), {Vector2i(2, 0): -1, Vector2i(3, 0): 1001, Vector2i(4, 0): -1}),
	]
	var ok_seg = await _setup_exp(bp, seg_specs, 303)
	_check(ok_seg, "S6-C I3 线段防跳圈场景就绪")
	if ok_seg:
		var i3_id = 3
		var conn_id = 2
		var rd_i3: RoomData = _world.get_room_by_id(i3_id)
		var seg_enemy = rd_i3.get_enemy_at_cell(Vector2i(3, 0))
		var seg_exz: Vector2 = Grid.cell_to_world_xz(Vector2i(3, 0))
		# 负例：从连接房 (1,0) 内 x=22.4 单帧跨到 I3 右格 x=53.8（落点 d=8.2>7.5，前次采样属另一房）
		_place_player_xz(22.4, 0.0)
		await _settle_physics(5)
		_check(_world.get_player_room_id() == conn_id, "负例起点属于连接房")
		_place_player_xz(53.8, 0.0)
		await _settle_physics(6)
		_check(_world.get_player_room_id() == i3_id and absf(_player_dist_to(seg_exz) - 8.2) < 0.05, "负例终点在 I3 内但距敌 8.2 米在圈外")
		_check(int(_world.get("current_state")) == _world_state_explore and not bool(_em.battle_manager.get("is_battle_active")), "跨房单帧位移线段不触发穿房战斗")
		# 正例：先回初始房重置跨帧采样基准（不同房，不触发线段），再落到同房 x=37.4（d=8.2 圈外）采样，随后单步跳到 x=53.8
		_place_player_xz(0.0, 2.2)
		await _settle_physics(4)
		_place_player_xz(37.4, 0.0)
		await _settle_physics(5)
		_check(int(_world.get("current_state")) == _world_state_explore and _player_dist_to(seg_exz) > 7.5, "正例起点在同房圈外（d=8.2）未触发")
		_place_player_xz(53.8, 0.0)
		await _settle_physics(4)
		_check(int(_world.get("current_state")) != _world_state_explore or bool(_em.battle_manager.get("is_battle_active")), "同房单帧大步跨过触发圆被跨帧线段复核捕获并触发战斗")

	# ---- S6-D 步行/冲刺/斜向/贴墙/四角绕行不可绕过单格中央敌人 ----
	# 1) 正常步行直穿
	var walk_res = await _run_bypass_attempt("walk", 0)
	_check(bool(walk_res["triggered"]) and not bool(walk_res["goal_reached_in_explore"]), "正常步行穿过单格敌房触发战斗且无法无战斗穿过")
	# 2) 冲刺直穿
	var sprint_res = await _run_bypass_attempt("sprint", 0)
	_check(bool(sprint_res["triggered"]) and not bool(sprint_res["goal_reached_in_explore"]), "冲刺穿过单格敌房触发战斗且无法跳过触发圈")
	# 3) 斜向进入
	var diag_res = await _run_bypass_attempt("diagonal", 0)
	_check(bool(diag_res["triggered"]) and not bool(diag_res["goal_reached_in_explore"]), "斜向进入穿过单格敌房触发战斗")
	# 4) 贴墙移动（沿内墙外侧 6.2 米偏距从圈外起点出发，触发时仍贴墙）
	var wall_hug = await _run_bypass_attempt("wall_hug", -1)
	_check(bool(wall_hug["start_stayed_explore"]), "贴墙起点在 7.5 米圈外（d≈8.29）放置后未提前触发")
	_check(bool(wall_hug["triggered"]) and float(wall_hug["lateral_at_trigger"]) < -5.0, "贴墙移动在距侧墙约 6.2 米处仍触发中央敌人（触发时横向偏距 %.2f 米）" % float(wall_hug["lateral_at_trigger"]))
	# 5) 同房内从一侧墙边角落口袋沿墙穿向对侧角落口袋（弦距圆心恒为 6.1 米 < 7.5）均不能绕过
	for signs in [Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1)]:
		var corner_res = await _run_bypass_attempt("corner", signs)
		_check(bool(corner_res["start_stayed_explore"]), "墙边角落起点 %s 在圈外且物理无嵌墙" % str(signs))
		_check(bool(corner_res["triggered"]) and not bool(corner_res["goal_reached_in_explore"]), "尝试贴墙从一角落口袋穿到对侧 %s 在到达前触发战斗、无法绕过" % str(signs))

	# ---- S6-E 菜单/地图/工作台/通用模态/切场门闩阻止触发且不破坏控制 ----
	var ok_latch = await _setup_exp(bp, _one_enemy_door_specs(), 304)
	_check(ok_latch, "S6-E 门闩场景就绪")
	if ok_latch:
		var rd_e: RoomData = _world.get_room_by_id(3)
		var e_inst = rd_e.get_enemy_instances()[0]
		var exz: Vector2 = Grid.cell_to_world_xz(e_inst.cell)
		_place_player_xz(0.0, 2.2)
		await _settle_physics(5)
		for mode_name in ["menu", "map", "workbench", "modal", "transition"]:
			_place_player_xz(0.0, 2.2)
			await _settle_physics(4)
			var opened_ok = true
			match mode_name:
				"menu":
					_em.call("_open_player_menu")
					opened_ok = bool(_em.get("_player_menu_open"))
				"map":
					_em.call("_open_expedition_map")
					opened_ok = bool(_em.get("_map_open"))
				"workbench":
					opened_ok = bool(_em.call("open_workbench"))
				"modal":
					opened_ok = bool(_world.call("begin_exploration_modal"))
				"transition":
					_gm.set("_transition_in_progress", true)
					opened_ok = bool(_gm.get("_transition_in_progress"))
			_check(opened_ok, "门闩场景已建立：" + mode_name)
			# 模态开启后将玩家置于同房距敌 5.0 米（已深入 7.5 触发圈）
			_place_at_distance(exz, Vector2(-1.0, 0.0), 5.0)
			await _settle_physics(12)
			_check(int(_world.get("current_state")) == _world_state_explore and not bool(_em.battle_manager.get("is_battle_active")), "处于 %s 门闩时即使同房距敌 5 米也不触发战斗" % mode_name)
			match mode_name:
				"menu":
					_check(bool(_em.get("_player_menu_open")), "遭遇未强行关闭 Tab 背包菜单")
				"map":
					_check(bool(_em.get("_map_open")), "遭遇未强行关闭地图")
				"workbench":
					_check(bool(_em.get("_workbench_open")), "遭遇未强行关闭工作台")
			# 先移出触发圈再恢复门闩 -> 控制完整恢复且保持 EXPLORE
			_place_player_xz(0.0, 2.2)
			await _settle_physics(4)
			match mode_name:
				"menu":
					_em.call("_close_player_menu", true)
				"map":
					_em.call("_close_expedition_map", true)
				"workbench":
					_em.call("close_workbench", true)
				"modal":
					_world.call("end_exploration_modal", true)
				"transition":
					_gm.set("_transition_in_progress", false)
			await _settle_physics(5)
			_check(int(_world.get("current_state")) == _world_state_explore and bool(_world.player_visual.player.get("is_active")), "关闭 %s 门闩后恢复自由探索控制" % mode_name)
		_check(not _gm.get("_transition_in_progress"), "测试结束时应用切场锁已恢复 false")

	await _free_exp()
	return true


# 在标准单人房布局中执行一种绕行/穿越尝试；返回触发与目标到达证据。
func _run_bypass_attempt(kind: String, sign_v: Variant) -> Dictionary:
	var bp = _make_fixed_bp(1.0)
	var ok = await _setup_exp(bp, _one_enemy_door_specs(), 400 + int(_checks % 50))
	if not ok:
		return {"triggered": false, "goal_reached_in_explore": true, "start_stayed_explore": false, "lateral_at_trigger": 0.0}
	var rd_en: RoomData = _world.get_room_by_id(3)
	var inst = rd_en.get_enemy_instances()[0]
	var enemy_xz: Vector2 = Grid.cell_to_world_xz(inst.cell)
	var link = _link_between(2, 3)
	if link == null:
		return {"triggered": false, "goal_reached_in_explore": true, "start_stayed_explore": false, "lateral_at_trigger": 0.0}
	var door_node: Node3D = await _open_door_via_f(link, true)
	_check(door_node != null and bool(door_node.get("is_open")), "绕行尝试前入口门已真实打开（" + kind + "）")

	var u = (enemy_xz - link.world_position).normalized() # 从门口指向敌格心的方向
	var v = Vector2(-u.y, u.x)
	var start_ok = true
	var out: Dictionary = {}

	if kind == "walk" or kind == "sprint":
		var start_xz: Vector2 = link.world_position - u * 1.2
		_place_player_xz(start_xz.x, start_xz.y)
		await _settle_physics(5)
		start_ok = int(_world.get("current_state")) == _world_state_explore and _player_dist_to(enemy_xz) > 7.5 and _player_capsule_free()
		var goal = enemy_xz + u * 4.0
		out = await _move_fixed_dir_until(u, 500, kind == "sprint", goal, enemy_xz)
	elif kind == "diagonal":
		var start_d: Vector2 = link.world_position - u * 1.2 + v * 0.35
		_place_player_xz(start_d.x, start_d.y)
		await _settle_physics(5)
		start_ok = int(_world.get("current_state")) == _world_state_explore and _player_capsule_free() and _player_dist_to(enemy_xz) > 7.5
		var goal_d = enemy_xz + u * 3.0 + v * 2.6
		var move_dir = (goal_d - start_d).normalized()
		out = await _move_fixed_dir_until(move_dir, 500, false, goal_d, enemy_xz)
	elif kind == "wall_hug":
		var start_w = enemy_xz - u * 5.5 - v * 6.2
		_place_player_xz(start_w.x, start_w.y)
		await _settle_physics(6)
		start_ok = int(_world.get("current_state")) == _world_state_explore and _player_capsule_free() and _player_dist_to(enemy_xz) > 7.5
		var goal_w = enemy_xz + u * 6.0 - v * 6.2
		out = await _move_fixed_dir_until(u, 600, false, goal_w, enemy_xz)
		var end_rel: Vector2 = Vector2(float(out["pos"].x) - enemy_xz.x, float(out["pos"].y) - enemy_xz.y)
		out["lateral_at_trigger"] = end_rel.dot(v)
	elif kind == "corner":
		var sv = sign_v as Vector2i
		# 起点在房内侧墙角落口袋 (sx*6.1, sy*6.1)（d≈8.63 圈外），目标为对侧同墙角落 (-sx*6.1, sy*6.1)
		var start_c: Vector2 = enemy_xz + u * (float(sv.x) * 6.1) + v * (float(sv.y) * 6.1)
		_place_player_xz(start_c.x, start_c.y)
		await _settle_physics(5)
		start_ok = int(_world.get("current_state")) == _world_state_explore and _player_capsule_free() and _player_dist_to(enemy_xz) > 7.5
		var goal_c: Vector2 = enemy_xz - u * (float(sv.x) * 6.1) + v * (float(sv.y) * 6.1)
		var w: Dictionary = await _walk_toward(goal_c, 700, false, 0.35, enemy_xz)
		out = {
			"triggered": bool(w["left_explore"]),
			"goal_reached_in_explore": bool(w["reached"]) and not bool(w["left_explore"]),
			"pos": w["end_pos"],
		}
	out["start_stayed_explore"] = start_ok
	out["enemy_instance_id"] = inst.instance_id
	out["bound_or_prep_instance"] = int(_world.get("_battle_enemy_instance_id")) if int(_world.get("_battle_enemy_instance_id")) > 0 else int(_world.get("_preparation_instance_id"))
	return out


# ---------------------------------------------------------------------------
# S7 多敌实例身份、同模板独立生死、部分清敌离开重访、消耗品冷却与并发锁
# ---------------------------------------------------------------------------
# 四格 2×2 O 房规格生成器：cells (2,0),(3,0),(2,1),(3,1)，敌方模板按格传入（-1 无敌）。
func _quad_room_specs(e00: int, e10: int, e01: int, e11: int) -> Array:
	return [
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {Vector2i.ZERO: -1}),
		_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): -1}),
		_spec(1, [Vector2i(2, 0), Vector2i(3, 0), Vector2i(2, 1), Vector2i(3, 1)], Vector2i(2, 0), {
			Vector2i(2, 0): e00, Vector2i(3, 0): e10, Vector2i(2, 1): e01, Vector2i(3, 1): e11,
		}),
		_spec(1, [Vector2i(1, -1)], Vector2i(1, -1), {Vector2i(1, -1): -1}),
	]


func _approach_instance_and_wait_battle(rd: RoomData, instance_id: int) -> bool:
	var inst = rd.get_enemy_instance(instance_id)
	if inst == null:
		return false
	var exz: Vector2 = Grid.cell_to_world_xz(inst.cell)
	# 放到距敌 4.0 米（同房内、无遮挡直线）触发，随后等待真实运镜进入 BATTLE
	_place_at_distance(exz, Vector2(0.0, 1.0), 4.0)
	await _settle_physics(4)
	var reached: bool = await _wait_until(func() -> bool:
		return int(_world.get("current_state")) == _world_state_battle and bool(_em.battle_manager.get("is_battle_active")) and bool(_em.battle_manager.call("is_presentation_ready"))
	, 2400, true)
	_check(reached, "接近实例 %d 后进入真实 BATTLE 且表现开放" % instance_id)
	return reached


func _stage_s7_multi_enemy_and_consumables() -> bool:
	var bp = _make_fixed_bp(1.0)
	# 四格三敌：E_A=(2,0) 1001、E_B=(3,0) 1001（同模板！）、E_C=(2,1) 1002，空格 E_empty=(3,1)
	var slots_seed = [SMALL_C, MEDIUM_C, LARGE_C, &""]
	var ok = await _setup_exp(bp, _quad_room_specs(1001, 1001, 1002, -1), 701, {SMALL_C: 2}, slots_seed)
	_check(ok, "S7 四格三敌场景初始化成功")
	if not ok:
		return false

	var rd4: RoomData = _world.get_room_by_id(2)
	_check(rd4 != null and rd4.get_cell_count() == 4, "四格房是一个 4 格逻辑房间")
	_check(rd4.get_configured_enemy_count() == 3 and rd4.get_alive_enemy_count() == 3, "四格三敌配置与存活数均为 3")
	var ri4: BattleRoom = _world.room_set.get_room_instance(rd4)
	_check(ri4 != null, "四格房有且只有一个 BattleRoom 实例")

	var e_a = rd4.get_enemy_at_cell(Vector2i(2, 0))
	var e_b = rd4.get_enemy_at_cell(Vector2i(3, 0))
	var e_c = rd4.get_enemy_at_cell(Vector2i(2, 1))
	_check(e_a != null and e_b != null and e_c != null, "三个指定格各生成一名敌人实例")
	_check(e_a.instance_id != e_b.instance_id and e_b.instance_id != e_c.instance_id and e_a.instance_id != e_c.instance_id, "同模板与跨格实例 instance_id 全互不相同")
	_check(e_a.enemy_id == 1001 and e_b.enemy_id == 1001 and e_c.enemy_id == 1002, "模板 ID 记录正确（两名 1001 实例由 instance_id 区分）")
	var seen_ids = {}
	var view_nodes_ok = true
	for inst in rd4.get_enemy_instances():
		if seen_ids.has(inst.instance_id):
			view_nodes_ok = false
		seen_ids[inst.instance_id] = true
		var expected_node = ri4.enemy_root.get_node_or_null("EnemyInstance_%d" % inst.instance_id) as Node3D
		if expected_node == null or Vector2(expected_node.global_position.x, expected_node.global_position.z).distance_to(Grid.cell_to_world_xz(inst.cell)) > 0.02:
			view_nodes_ok = false
	_check(view_nodes_ok, "每个敌人实例都有独立节点且精确位于所属格中心")

	# 1) 空格探索：在无敌格 (3,1) 格心及周围活动，距三敌均 ≥13 米 -> 无预警无战斗、逻辑房状态正常
	var empty_center = Grid.cell_to_world_xz(Vector2i(3, 1))
	_place_player_xz(empty_center.x, empty_center.y)
	await _settle_physics(8)
	_check(_world.get_player_room_id() == rd4.room_id and _world.get_player_cell() == Vector2i(3, 1), "玩家已进入四格房的无敌空格 (3,1)")
	_check(_world.get_explored_room_ids().has(rd4.room_id), "进入多格房空格即发现该逻辑房一次")
	for offset in [Vector2(-1.5, -1.5), Vector2(1.5, 0.0), Vector2(0.0, -1.5)]:
		_place_player_xz(empty_center.x + offset.x, empty_center.y + offset.y)
		await _settle_physics(6)
		_check(int(_world.get("current_state")) == _world_state_explore and not bool(_em.battle_manager.get("is_battle_active")), "多格房空格区域自由探索不触发战斗")
		for inst in [e_a, e_b, e_c]:
			var lbl = _warning_label(rd4.room_id, inst.instance_id)
			_check(lbl != null and not lbl.visible, "距各敌均 >9 米时对应预警全部隐藏")

	# 2) 独立预警：站在距 E_B=(3,0) 8.5 米（仍在同房内）处，只有 E_B 图标亮，E_A/E_C 因 >9 米不显示
	_place_player_xz(45.6, 8.5)
	await _settle_physics(5)
	_check(int(_world.get("player_room_id")) == rd4.room_id and _world.get_player_cell() == Vector2i(3, 1), "预警独立性观察点仍属四格房内部格 (3,1)")
	var lbl_b = _warning_label(rd4.room_id, e_b.instance_id)
	var lbl_a = _warning_label(rd4.room_id, e_a.instance_id)
	var lbl_c = _warning_label(rd4.room_id, e_c.instance_id)
	_check(lbl_b != null and lbl_b.visible, "接近 E_B 至 8.5 米时 E_B 预警独立显示")
	_check(lbl_a != null and not lbl_a.visible and lbl_c != null and not lbl_c.visible, "同房间其他两名敌人超过各自预警范围时标识独立保持隐藏")
	_check(int(_world.get("current_state")) == _world_state_explore, "8.5 米观察不触发战斗")

	# 3) 选择性接敌 E_B（模板 1001）：走近至 7.5 米内触发绑定 E_B 实例
	var bag_count_before: int = int(_em.get("_expedition_player_data").call("get_backpack_consumables_snapshot").get(SMALL_C, 0))
	_place_at_distance(Grid.cell_to_world_xz(e_b.cell), Vector2(0.0, 1.0), 6.5)
	await _settle_physics(4)
	var in_battle: bool = await _wait_until(func() -> bool:
		return int(_world.get("current_state")) == _world_state_battle and bool(_em.battle_manager.get("is_battle_active"))
	, 2400, true)
	_check(in_battle, "主动接近 E_B 进入 BATTLE")
	_check(int(_world.call("get_active_battle_instance_id")) == int(e_b.instance_id), "战斗绑定到具体选择的 E_B 实例而非同房其他敌人")
	_check(e_a.get_state() == int(EnemyInstData.State.ALIVE) and e_c.get_state() == int(EnemyInstData.State.ALIVE), "战斗期间同房其他敌人保持 ALIVE 探索状态")

	var bm = _em.battle_manager
	_check(str(bm.entity_manager.get("enemy_entity").get("entity_id")) == "enemy_1001", "Battle 敌方实体模板 ID 对应 1001")
	var pool: Array = bm.entity_manager.get("enemy_ai").get("_action_pool")
	_check(pool.size() > 0 and str(pool[0].get("action_id")) == "10011", "EnemyAI 行动池加载自目标模板 1001（action_id 10011）")

	# 相机朝向目标敌人 & 站位在可用空间（胶囊不嵌墙、位置在逻辑房占格内）
	var p: CharacterBody3D = _world.player_visual.player
	var fwd = Vector2(-p.global_transform.basis.z.x, -p.global_transform.basis.z.z).normalized()
	var to_enemy_xz = (Grid.cell_to_world_xz(e_b.cell) - Vector2(p.global_position.x, p.global_position.z)).normalized()
	var facing_angle = absf(fwd.angle_to(to_enemy_xz))
	_check(facing_angle < 0.08, "战斗镜头水平朝向正确对准目标敌人（夹角 %.4f rad）" % facing_angle)
	_check(_player_capsule_free() and _world.get_player_room_id() == rd4.room_id, "战斗站位在逻辑房可用空间内且胶囊不穿墙")

	# 同房同模板其他敌人表现隔离：对绑定 1001 受击反馈，只有 E_B 的模型动，同模板 E_A(1001) 不动
	var vis_b: EnemyVisual = ri4.get_enemy_visual(e_b.instance_id)
	var vis_a: EnemyVisual = ri4.get_enemy_visual(e_a.instance_id)
	_check(vis_b != null and vis_a != null and vis_b != vis_a, "E_B 与 E_A 各自拥有独立的 EnemyVisual 节点")
	var base_a_pos: Vector3 = vis_a.model.position if vis_a != null else Vector3.ZERO
	var base_b_pos: Vector3 = vis_b.model.position if vis_b != null else Vector3.ZERO
	_world.call("show_enemy_hit_feedback", "enemy_1001", Callable())
	for i in 4:
		await process_frame
	var a_moved = vis_a != null and vis_a.model.position.distance_to(base_a_pos) > 0.001
	var b_moved = vis_b != null and vis_b.model.position.distance_to(base_b_pos) > 0.001
	_check(b_moved and not a_moved, "受击表现只驱动本场绑定的 E_B 模型，同模板同房 E_A 模型完全不动")
	# 清理该次反馈并归还凭据由 cancel_combat_feedback 兜底，随后直接继续战斗结算测试
	_world.call("cancel_combat_feedback")
	# 清理当前行动表现凭据防止阻塞后续胜利（直接调用 battle_manager.notify 若已登记，或直接胜利时 _clear_action_presentation 清空）
	for i in 20:
		await process_frame

	# 4) 05B-2 战斗内用药：先扣 40 HP -> 用槽 0 SMALL 恢复 15 并清槽、触发共享冷却；槽 1 冷却中拒绝且不扣槽
	var pe = bm.entity_manager.get("player_entity")
	pe.call("apply_attribute_impact", _hp_impact(-40.0))
	await _wait_until(func() -> bool: return bool(bm.call("is_battle_consumable_window_open")), 120, false)
	_check(bool(bm.call("is_battle_consumable_window_open")), "战斗中选牌窗口开放、快捷栏用药窗口可用")
	var req0 = ExpConsumableContracts.BattleConsumableUseRequest.for_slot(0)
	var use0 = bm.call("request_battle_consumable_use", req0)
	_check(bool(use0.get("success")) and int(use0.get("slot_index")) == 0, "战斗中槽 0 血针使用成功")
	var quick_after_use: Array = _em.get("_expedition_player_data").call("get_quick_slots_snapshot")
	_check(str(quick_after_use[0]) == "" and str(quick_after_use[1]) == String(MEDIUM_C) and str(quick_after_use[2]) == String(LARGE_C), "战斗中只清空已用槽 0，其余槽位保留")
	var cd_after_use: int = bm.call("get_battle_cooldown_remaining", &"healing")
	_check(cd_after_use > 0 and cd_after_use == int(use0.get("cooldown_end_time")) - int(bm.get("timeline").get("current_time")), "治疗共享冷却按逻辑时间记录且当前逻辑时间未因用药推进")
	var hp_after_heal: float = pe.get("attribute_set").get_value("hp")
	_check(hp_after_heal > 60.0 and hp_after_heal <= 75.01, "槽 0 小型血针恢复 15 HP 生效（当前 %.2f）" % hp_after_heal)
	var use1 = bm.call("request_battle_consumable_use", ExpConsumableContracts.BattleConsumableUseRequest.for_slot(1))
	var quick_after_reject: Array = _em.get("_expedition_player_data").call("get_quick_slots_snapshot")
	_check(not bool(use1.get("success")) and str(quick_after_reject[1]) == String(MEDIUM_C), "共享冷却期间槽 1 被拒绝且不扣槽、不刷新冷却")

	# 5) 胜利只清 E_B：HP 写回、剩余消耗品保留、战斗冷却清除、魂只结算一次、同房 E_A/E_C 保留
	var soul_before: int = int(_em.call("get_soul_balance"))
	var b_reward_cfg: int = int(root.get_node("AllEnemyData").get_enemy(int(e_b.enemy_id)).get("soul_reward"))
	_check(await _win_current_battle_real(), "击杀 E_B 完成胜利与恢复探索")
	_check(e_b.get_state() == int(EnemyInstData.State.DEAD) and not e_b.is_alive(), "E_B 模型权威标记为 DEAD")
	_check(e_b.enemy_id == e_a.enemy_id and e_a.is_alive() and e_c.is_alive(), "同模板 1001 的 E_A 与异模板 E_C 在 E_B 死后仍独立存活")
	_check(rd4.get_alive_enemy_count() == 2, "四格房胜利后仍剩 2 名存活敌人（逻辑房未被整房清敌）")
	_check(ri4.enemy_root.get_node_or_null("EnemyInstance_%d" % e_b.instance_id) == null, "E_B 的场景表现节点已移除")
	_check(ri4.enemy_root.get_node_or_null("EnemyInstance_%d" % e_a.instance_id) != null and ri4.enemy_root.get_node_or_null("EnemyInstance_%d" % e_c.instance_id) != null, "E_A 与 E_C 的场景表现节点保留")

	var epd = _em.get("_expedition_player_data")
	_check(is_equal_approx(float(epd.call("get_current_hp")), hp_after_heal), "战后 HP 写回等于战斗中实际剩余生命（%.2f）" % hp_after_heal)
	var bag_after_battle: Dictionary = epd.call("get_backpack_consumables_snapshot")
	var quick_after_battle: Array = epd.call("get_quick_slots_snapshot")
	_check(int(bag_after_battle.get(SMALL_C, 0)) == bag_count_before and str(quick_after_battle[0]) == "" and str(quick_after_battle[1]) == String(MEDIUM_C), "战后消耗品库存与槽位精确保留战斗中消耗结果、未自动补位")
	_check(int(bm.call("get_battle_cooldown_remaining", &"healing")) == 0, "本场共享冷却在战斗结束后清零")
	var post_use = bm.call("request_battle_consumable_use", ExpConsumableContracts.BattleConsumableUseRequest.for_slot(1))
	_check(not bool(post_use.get("success")) and str(epd.call("get_quick_slots_snapshot")[1]) == String(MEDIUM_C), "战斗结束后桥已解绑，外部战斗用药请求不再扣槽")

	var soul_after: int = int(_em.call("get_soul_balance"))
	_check(soul_after == soul_before + b_reward_cfg, "胜利魂奖励按目标模板精确入账一次（%d -> %d）" % [soul_before, soul_after])
	_check(not bool(_em.call("settle_active_encounter_reward")) and int(_em.call("get_soul_balance")) == soul_after, "重复调用本场奖励结算被拒绝不重复发魂")
	_check(bool(_world.player_visual.player.get("is_active")) and not bool(bm.get("is_battle_active")) and not bool(bm.get("battle_ui").get("visible")), "战后探索控制权恢复、战斗 HUD 隐藏")

	# 原地复核（规则 5）：其他敌人圆不相交，不自动接战；探索用药不受上一场冷却影响
	await _settle_physics(50)
	_check(int(_world.get("current_state")) == _world_state_explore, "战后原地恢复探索后复核不会自动串接下一场战斗")
	var cs_live = epd.call("build_consumable_snapshot")
	var rev: int = int(cs_live.get("revision"))
	var ex_use = _em.call("use_exploration_consumable", ExpConsumableContracts.ExpeditionConsumableUseRequest.for_unequipped(SMALL_C, rev))
	_check(bool(ex_use.get("success")), "探索阶段使用未装备血针不受战斗冷却残留影响")

	# 站在已死 E_B 的原格中心也不复活、不预警、不触发
	var eb_center = Grid.cell_to_world_xz(e_b.cell)
	_place_player_xz(eb_center.x, eb_center.y)
	await _settle_physics(12)
	_check(int(_world.get("current_state")) == _world_state_explore and _warning_label(rd4.room_id, e_b.instance_id) == null, "站在已击败敌人格心也不复活、无预警、不触发战斗")

	# 6) 部分清敌离开与重访：离开逻辑房再进入，死者不复活、生者保留原实例身份
	_place_player_xz(15.2, 0.0) # 房 1 单格安全走廊
	await _settle_physics(6)
	_check(_world.get_player_room_id() == 1 and int(_world.get("current_state")) == _world_state_explore, "未清空整个逻辑房即可自由离开到外部房")
	_check(rd4.get_alive_enemy_count() == 2 and not e_b.is_alive(), "离开后房内仍保留 2 名存活敌人且 E_B 保持死亡")
	# 重访回四格房的空格
	_place_player_xz(empty_center.x, empty_center.y)
	await _settle_physics(8)
	_check(_world.get_player_room_id() == rd4.room_id and int(_world.get("current_state")) == _world_state_explore, "重访回到四格房空格自由探索")
	_check(not e_b.is_alive() and ri4.enemy_root.get_node_or_null("EnemyInstance_%d" % e_b.instance_id) == null and ri4.get_enemy_visual(e_b.instance_id) == null, "重访时已击败 E_B 不复活且无表现节点")
	_check(e_a.is_alive() and e_c.is_alive() and ri4.get_enemy_visual(e_a.instance_id) != null and ri4.get_enemy_visual(e_c.instance_id) != null, "重访时未击败的 E_A/E_C 原实例继续存在")

	# 7) 同模板另一实例 E_A（也是 1001）仍可正常触发战斗并独立死亡，剩余 E_C 继续保留
	_check(await _approach_instance_and_wait_battle(rd4, e_a.instance_id), "击败 E_B(1001) 后同模板另一实例 E_A(1001) 仍可独立触发战斗")
	_check(int(_world.call("get_active_battle_instance_id")) == int(e_a.instance_id), "第二场战斗绑定到 E_A 而非已死 E_B")
	_check(await _win_current_battle_real(), "第二场击杀 E_A 胜利恢复探索")
	_check(e_a.get_state() == int(EnemyInstData.State.DEAD) and e_b.get_state() == int(EnemyInstData.State.DEAD), "两名同模板敌人分别拥有独立死亡状态")
	_check(e_c.is_alive() and rd4.get_alive_enemy_count() == 1 and ri4.get_enemy_visual(e_c.instance_id) != null, "最后一名敌人 E_C 仍未受影响地存活")

	await _free_exp()

	# ---- S7-B 四格全敌：同帧重入、重复请求、候选优先级纯函数与信号连接稳定性 ----
	var ok4 = await _setup_exp(bp, _quad_room_specs(1001, 1002, 1001, 1002), 702)
	_check(ok4, "四格四敌场景初始化成功")
	if ok4:
		var r4b: RoomData = _world.get_room_by_id(2)
		_check(r4b.get_enemy_instances().size() == 4, "四格四敌全部生成独立实例")
		var ri4b: BattleRoom = _world.room_set.get_room_instance(r4b)
		_check(ri4b.enemy_root.get_child_count() == 4, "四格四敌场景下创建 4 个独立表现子节点")

		# 纯候选选择函数测试（合成重叠候选）
		var cand_list: Array = [
			{"instance": r4b.get_enemy_at_cell(Vector2i(3, 1)), "distance": 5.0}, # cell.y=1 最远格序 -> 等距时靠后
			{"instance": r4b.get_enemy_at_cell(Vector2i(3, 0)), "distance": 5.0}, # cell.y=0, x=3
			{"instance": r4b.get_enemy_at_cell(Vector2i(2, 0)), "distance": 5.0}, # cell.y=0, x=2 -> 等距格序最前
			{"instance": r4b.get_enemy_at_cell(Vector2i(2, 1)), "distance": 4.0}, # 距离最近 -> 直接优先
		]
		_check(_world.call("_select_encounter_candidate", cand_list) == r4b.get_enemy_at_cell(Vector2i(2, 1)), "多候选同帧优先选择距离最近者")
		cand_list.remove_at(3)
		_check(_world.call("_select_encounter_candidate", cand_list) == r4b.get_enemy_at_cell(Vector2i(2, 0)), "等距候选按稳定格坐标 (y, x) 选择")
		cand_list[1]["distance"] = 5.00002
		_check(_world.call("_select_encounter_candidate", cand_list) == r4b.get_enemy_at_cell(Vector2i(2, 0)), "微差距离容差内仍按稳定格序决胜")

		# 信号重入与请求次数、战斗启动次数核对
		var enc_count = [0]
		var start_count = [0]
		var reentrant_result = [true]
		var other_inst = r4b.get_enemy_at_cell(Vector2i(3, 1))
		var reenter_cb = func(_req) -> void:
			enc_count[0] += 1
			if enc_count[0] == 1:
				reentrant_result[0] = bool(_world.call("report_encounter", r4b, int(other_inst.instance_id)))
		_world.encounter_requested.connect(reenter_cb)
		var bm4 = _em.battle_manager
		var on_bstart = func() -> void: start_count[0] += 1
		bm4.connect("battle_started", on_bstart)
		var conn_before: int = _world.encounter_requested.get_connections().size()
		_check(conn_before >= 2, "遭遇信号已连接协调器与重入测试监听")

		var target_first = r4b.get_enemy_at_cell(Vector2i(2, 0))
		_place_at_distance(Grid.cell_to_world_xz(target_first.cell), Vector2(1.0, 0.0), 3.0)
		await _wait_until(func() -> bool: return int(_world.get("current_state")) == _world_state_battle, 2400, true)
		_check(int(_world.get("current_state")) == _world_state_battle and int(enc_count[0]) == 1 and int(start_count[0]) == 1, "四格四敌同房只发出 1 次遭遇请求且只启动 1 场战斗")
		_check(reentrant_result[0] == false, "信号回调内的重入 report_encounter 被 pending 门闩拒绝")
		# 战斗期间再次手动上报其他实例也被拒
		_check(not bool(_world.call("report_encounter", r4b, int(other_inst.instance_id))) and int(enc_count[0]) == 1, "BATTLE 期间重复请求被直接拒绝、计数不增加")

		_world.encounter_requested.disconnect(reenter_cb)
		bm4.disconnect("battle_started", on_bstart)

		# 多次 init_map 重建地图后信号连接数不增长、旧地图节点清理
		var rebuild_conn: int = _world.logical_room_entered.get_connections().size()
		for k in 3:
			_check(bool(_world.init_map(bp, _quad_room_specs(1001, 1002, 1001, 1002), 710 + k)), "重复 init_map 重建第 %d 次成功" % (k + 1))
			await _settle_physics(3)
		_check(_world.logical_room_entered.get_connections().size() == rebuild_conn, "多次换图后 World 信号连接数无增长")

	await _free_exp()
	return true


# ---------------------------------------------------------------------------
# S8 准备失败/取消恢复、陈旧回调、跨场属性清理与调试开关保留
# ---------------------------------------------------------------------------
func _stage_s8_failure_and_attribute_reset() -> bool:
	var bp = _make_fixed_bp(1.0)
	# ---- S8-A 运镜运行失败（succeeded=false 信号）-> 无结算安全恢复、出圈后再入正常重试 ----
	var bag_seed = {SMALL_C: 2}
	var slots_seed = [SMALL_C, MEDIUM_C, &"", &""]
	var ok = await _setup_exp(bp, _one_enemy_door_specs(), 801, bag_seed, slots_seed)
	_check(ok, "S8-A 准备失败测试场景就绪")
	if ok:
		var rd: RoomData = _world.get_room_by_id(3)
		var inst = rd.get_enemy_instances()[0]
		var exz: Vector2 = Grid.cell_to_world_xz(inst.cell)
		var epd = _em.get("_expedition_player_data")
		var hp_before: float = float(epd.call("get_current_hp"))
		var soul_before: int = int(_em.call("get_soul_balance"))
		var prep_fail_count = [0]
		var on_pf = func(_req) -> void: prep_fail_count[0] += 1
		_world.encounter_preparation_failed.connect(on_pf)
		var start_count = [0]
		var bm = _em.battle_manager
		var on_bs = func() -> void: start_count[0] += 1
		bm.connect("battle_started", on_bs)

		_place_at_distance(exz, Vector2(-1.0, 0.0), 5.0)
		await _settle_physics(4)
		var reached_prep: bool = await _wait_until(func() -> bool: return int(_world.get("current_state")) == _world_state_preparing, 60, true)
		_check(reached_prep and bool(bm.get("is_battle_active")) and not bool(bm.call("is_presentation_ready")), "触发后进入 PREPARING_BATTLE：Battle 已启动但未开放表现")
		_check(inst.get_state() == int(EnemyInstData.State.ENGAGED), "准备期间目标实例锁定为 ENGAGED")
		# PREPARING 阶段战斗用药与探索用药均不可用且不扣槽
		var prep_use = bm.call("request_battle_consumable_use", ExpConsumableContracts.BattleConsumableUseRequest.for_slot(0))
		_check(not bool(prep_use.get("success")) and str(epd.call("get_quick_slots_snapshot")[0]) == String(SMALL_C), "PREPARING_BATTLE 阶段战斗用药被拒且不扣槽")

		# 通过真实 PlayerController 信号路径发出本次接近失败
		var player_c = _world.player_visual.player
		player_c.emit_signal("cinematic_approach_finished", int(player_c.get("_approach_id")), false)

		_check(int(prep_fail_count[0]) == 1, "运镜失败只发出 1 次 encounter_preparation_failed 关联通知")
		_check(not bool(bm.get("is_battle_active")) and int(bm.get("battle_result")) == 0 and not bool(bm.call("is_presentation_ready")), "中止后 Battle 未激活、battle_result=NONE、表现未开放")
		_check(not bool(bm.get("battle_ui").get("visible")), "中止后战斗 UI 隐藏")
		_check(inst.get_state() == int(EnemyInstData.State.ALIVE) and inst.is_available_for_encounter(), "中止后目标实例回滚为 ALIVE 可再次遭遇")
		_check(ri_has_instance_node(rd, inst.instance_id), "中止后目标实例表现节点保留未删除")
		_check(int(_world.get("current_state")) == _world_state_explore and _world.player_visual.current_mode == "explore" and bool(player_c.get("is_active")), "中止后 World 回到 EXPLORE 且玩家移动控制恢复")
		_check(not bool(_em.get("_result_pending")), "中止未进入战斗结果待确认状态")
		var rui = _em.get("result_ui")
		_check(not bool(rui.get("victory_panel").get("visible")) and not bool(rui.get("game_over_panel").get("visible")), "中止不弹出胜利或失败结算面板")
		_check(is_equal_approx(float(epd.call("get_current_hp")), hp_before) and int(_em.call("get_soul_balance")) == soul_before, "中止不改写远征 HP 与魂余额")
		_check(str(epd.call("get_quick_slots_snapshot")[0]) == String(SMALL_C) and int(epd.call("get_backpack_consumables_snapshot").get(SMALL_C, 0)) == 2, "中止不消耗任何携带血针")
		var post_abort_use = bm.call("request_battle_consumable_use", ExpConsumableContracts.BattleConsumableUseRequest.for_slot(0))
		_check(not bool(post_abort_use.get("success")), "中止后消耗品桥已解绑、战斗用药入口关闭")
		_check(_world.get_pending_encounter_request() == null and _world.get("_preparation_room") == null, "中止后 pending 与 preparation 上下文均已清空")

		# 再触发闩锁：仍在 7.5 米内不立即重开；走出半径解除后再次进入正常触发并打赢
		await _settle_physics(15)
		_check(int(start_count[0]) == 1 and int(_world.get("current_state")) == _world_state_explore, "失败后原地留在圈内不会每帧自动重试战斗")
		var far_xz = exz + Vector2(6.1, -6.1)
		_place_player_xz(far_xz.x, far_xz.y)
		await _settle_physics(6)
		_check(_world.get_player_room_id() == 3 and _player_dist_to(exz) > 7.5 and (_world.get("_encounter_retrigger_blocked") as Dictionary).is_empty(), "玩家仍在同房但走出 7.5 米后闩锁解除")
		_place_at_distance(exz, Vector2(-1.0, 0.0), 4.0)
		await _wait_until(func() -> bool: return int(start_count[0]) >= 2, 60, true)
		_check(int(start_count[0]) == 2, "出圈再入后正常发起第 2 次战斗")
		await _wait_until(func() -> bool: return int(_world.get("current_state")) == _world_state_battle, 2400, true)
		_check(await _win_current_battle_real(), "失败重试后的战斗可正常胜利并只清除目标实例")
		_check(inst.get_state() == int(EnemyInstData.State.DEAD) and not e_node_exists(rd, inst.instance_id), "重试胜利后目标实例 DEAD 且视图移除")

		_world.encounter_preparation_failed.disconnect(on_pf)
		bm.disconnect("battle_started", on_bs)

	# ---- S8-B start_battle 成功后 resolve/enter_preparing 失败（approach_speed=0 注入）与缺依赖拒绝 ----
	var ok_b = await _setup_exp(bp, _one_enemy_door_specs(), 802, bag_seed, slots_seed)
	_check(ok_b, "S8-B 场景就绪")
	if ok_b:
		var rd: RoomData = _world.get_room_by_id(3)
		var inst = rd.get_enemy_instances()[0]
		var exz: Vector2 = Grid.cell_to_world_xz(inst.cell)
		var bm = _em.battle_manager
		bm.call("set_debug_modifiers", _make_debug_flags(true))
		var end_count = [0]
		var on_end = func(_ev) -> void: end_count[0] += 1
		bm.connect("battle_ended", on_end)
		var hp_before: float = float(_em.get("_expedition_player_data").call("get_current_hp"))

		# 先在房内圈外角落站位并稳定采样，随后同一帧内放入触发位置立即手动 report_encounter（不给自动循环抢先触发）
		var corner_start := exz + Vector2(6.1, -6.1)
		_place_player_xz(corner_start.x, corner_start.y)
		await _settle_physics(6)
		_check(int(_world.get("current_state")) == _world_state_explore, "S8-B 手动测试前玩家在圈内角落未提前触发")
		_place_at_distance(exz, Vector2(-1.0, 0.0), 4.5)
		var saved_speed: float = float(_world.player_visual.approach_speed)
		_world.player_visual.approach_speed = 0.0
		var reported: bool = _world.report_encounter(rd, inst.instance_id)
		_world.player_visual.approach_speed = saved_speed

		_check(reported, "S8-B 初始 report_encounter 已发出并进入同步处理")
		_check(int(end_count[0]) == 0, "准备失败中止全程不发出 battle_ended 结算事件")
		_check(not bool(bm.get("is_battle_active")) and int(bm.get("battle_result")) == 0 and not bool(bm.get("battle_ui").get("visible")), "start_battle 成功后准备失败也能中止激活中的未开放 Battle")
		_check(inst.is_available_for_encounter(), "准备失败后目标实例恢复 ALIVE")
		_check(int(_world.get("current_state")) == _world_state_explore and bool(_world.player_visual.player.get("is_active")) and not bool(_em.get("_is_starting_battle")), "准备失败后恢复 EXPLORE 与启动门闩")
		_check(bool(bm.get("entity_manager").get("_debug_flags").get("action_points")), "中止与属性清理后并行的调试 _debug_flags（action_points）跨场保留未被清除")
		_check(is_equal_approx(float(_em.get("_expedition_player_data").call("get_current_hp")), hp_before), "准备中止后 HP 未变")

		# 缺接近依赖预检拒绝：临时置 head=null -> can_present_battle false -> 不启动 Battle 且 pending 释放
		var head_node = _world.player_visual.head
		# 先把玩家移出圈解除上一拒绝的再触发闩锁，再放到圈内测试拒绝路径
		var far2 = exz + Vector2(6.1, -6.1)
		_place_player_xz(far2.x, far2.y)
		await _settle_physics(5)
		_place_at_distance(exz, Vector2(-1.0, 0.0), 4.0)
		_world.player_visual.head = null
		var rep2: bool = _world.report_encounter(rd, inst.instance_id)
		_world.player_visual.head = head_node
		_check(rep2, "缺依赖用例 report_encounter 通知已发出")
		_check(_world.get_pending_encounter_request() == null and not bool(bm.get("is_battle_active")), "接近依赖无效时协调器拒绝请求、释放 pending 且不启动 Battle")

	# ---- S8-C 陈旧 transition_id 回调忽略 + 已开放表现战斗不可走中止接口 ----
	var ok_c = await _setup_exp(bp, _one_enemy_door_specs(), 803)
	_check(ok_c, "S8-C 陈旧回调场景就绪")
	if ok_c:
		var rd: RoomData = _world.get_room_by_id(3)
		var inst = rd.get_enemy_instances()[0]
		var exz: Vector2 = Grid.cell_to_world_xz(inst.cell)
		_place_at_distance(exz, Vector2(-1.0, 0.0), 4.0)
		await _wait_until(func() -> bool: return int(_world.get("current_state")) == _world_state_preparing, 60, true)
		var tid_a: int = int(_world.get("_preparation_transition_id"))
		var pc = _world.player_visual.player
		pc.emit_signal("cinematic_approach_finished", int(pc.get("_approach_id")), false)
		await _settle_physics(3)
		# 出圈解除闩锁再触发 B
		_place_player_xz(exz.x + 6.1, exz.y - 6.1)
		await _settle_physics(6)
		_place_at_distance(exz, Vector2(-1.0, 0.0), 4.0)
		await _wait_until(func() -> bool: return int(_world.get("current_state")) == _world_state_preparing, 120, true)
		var tid_b: int = int(_world.get("_preparation_transition_id"))
		_check(tid_b != tid_a and int(_world.get("current_state")) == _world_state_preparing, "第二次进入新的 PREPARING_BATTLE 且 transition_id 已更新")

		_world.call("_on_encounter_approach_finished", tid_a, true)
		_world.call("_on_encounter_approach_finished", tid_a, false)
		_check(int(_world.get("current_state")) == _world_state_preparing and int(_world.get("_preparation_transition_id")) == tid_b and bool(_em.battle_manager.get("is_battle_active")), "陈旧 transition_id 的成功/失败回调均被忽略、不影响当前准备")

		var reached_b: bool = await _wait_until(func() -> bool: return int(_world.get("current_state")) == _world_state_battle and bool(_em.battle_manager.call("is_presentation_ready")), 2400, true)
		_check(reached_b, "当前准备正常完成进入已开放表现的 BATTLE")
		_check(not bool(_em.battle_manager.call("abort_pending_battle")) and bool(_em.battle_manager.get("is_battle_active")), "已开放表现/输入的战斗拒绝通过 abort_pending_battle 绕过结算")

	# ---- S8-D 跨场敌人模板切换属性/Buff 不残留 + 玩家 HP 继承 + _debug_flags 保留 ----
	var two_enemy_specs: Array = [
		_spec(0, [Vector2i.ZERO], Vector2i.ZERO, {Vector2i.ZERO: -1}),
		_spec(1, [Vector2i(0, 1)], Vector2i(0, 1), {Vector2i(0, 1): -1}),
		_spec(1, [Vector2i(1, 0)], Vector2i(1, 0), {Vector2i(1, 0): 1001}),
		_spec(1, [Vector2i(2, 0)], Vector2i(2, 0), {Vector2i(2, 0): 1002}),
		_spec(1, [Vector2i(0, 2)], Vector2i(0, 2), {Vector2i(0, 2): -1}),
	]
	var ok_d = await _setup_exp(bp, two_enemy_specs, 804)
	_check(ok_d, "S8-D 双敌模板场景就绪")
	if ok_d:
		var bm = _em.battle_manager
		bm.call("set_debug_modifiers", _make_debug_flags(true))
		var r1: RoomData = _world.get_room_by_id(2)
		var r2: RoomData = _world.get_room_by_id(3)
		var inst1 = r1.get_enemy_instances()[0]
		var inst2 = r2.get_enemy_instances()[0]
		_check(int(inst1.enemy_id) == 1001 and int(inst2.enemy_id) == 1002, "两个不同模板敌人实例已就位")
		_check(await _approach_instance_and_wait_battle(r1, int(inst1.instance_id)), "第 1 场（1001）进入 BATTLE")

		var enemy_ent = bm.entity_manager.get("enemy_entity")
		var aset = enemy_ent.get("attribute_set")
		aset.call("register_attribute", "m01_stale_only", 77.0)
		var hp_attr = aset.call("get_attribute", "hp")
		hp_attr.call("add_buff", AttributeBuff.new(25.0))
		_check(aset.call("get_attribute", "m01_stale_only") != null and (hp_attr.get("buffs") as Array).size() == 1, "第 1 场人为注入独有属性与 Buff 生效用于残留对照")
		# 让第 1 场损失一点玩家 HP 以验证跨场 HP 继承
		var pe = bm.entity_manager.get("player_entity")
		pe.call("apply_attribute_impact", _hp_impact(-12.0))
		await process_frame
		_check(await _win_current_battle_real(), "第 1 场胜利完成")

		_check(await _approach_instance_and_wait_battle(r2, int(inst2.instance_id)), "第 2 场不同模板（1002）进入 BATTLE")
		_check(aset.call("get_attribute", "m01_stale_only") == null, "第 2 场 Enemy 实体不再残留第 1 场独有属性键")
		var hp2 = aset.call("get_attribute", "hp")
		_check(hp2 != null and (hp2.get("buffs") as Array).is_empty() and is_equal_approx(float(hp2.get("computed_value")), 100.0), "第 2 场敌人 HP 属性无旧 Buff 残留且为新模板初值")
		_check(str(enemy_ent.get("entity_id")) == "enemy_1002", "第 2 场 enemy_entity.entity_id 切换到 enemy_1002")
		var pool2: Array = bm.entity_manager.get("enemy_ai").get("_action_pool")
		_check(pool2.size() > 0 and str(pool2[0].get("action_id")) == "10021", "第 2 场 EnemyAI 行动池切换到 1002 模板（action_id 10021）")
		var player_hp_combat: float = pe.get("attribute_set").get_value("hp")
		var exp_hp_after1: float = float(_em.get("_expedition_player_data").call("get_current_hp"))
		_check(is_equal_approx(player_hp_combat, exp_hp_after1) and exp_hp_after1 < 100.0, "第 2 场继承远征上一场战后 HP（当前 %.2f）" % exp_hp_after1)
		_check(bool(bm.get("entity_manager").get("_debug_flags").get("action_points")), "连续正常战斗后并行调试 _debug_flags 仍保留")
		_check(await _win_current_battle_real(), "第 2 场胜利恢复探索")

	await _free_exp()
	return true


# 构造类型化 Dictionary[String, bool] 供并行调试接口 set_debug_modifiers 使用。
func _make_debug_flags(stamina_on: bool) -> Dictionary[String, bool]:
	return {"invincible": false, "lethal": false, "action_points": stamina_on}


func ri_has_instance_node(rd: RoomData, instance_id: int) -> bool:
	return e_node_exists(rd, instance_id)


func e_node_exists(rd: RoomData, instance_id: int) -> bool:
	if _world == null or rd == null:
		return false
	var ri: BattleRoom = _world.room_set.get_room_instance(rd)
	return ri != null and ri.enemy_root.get_node_or_null("EnemyInstance_%d" % instance_id) != null


# ---------------------------------------------------------------------------
# 05D 临时医疗设施地图保底、随机流隔离、房间状态与挂点互斥专项（供 S1/S3 调用）
# ---------------------------------------------------------------------------

# 测试用轻量 BattleRoom：跳过墙/地板/天花网格构建，仅保留中央挂点与真实设施挂载逻辑供 500 种子快速验证。
class FastMedicalRoom:
	extends BattleRoom

	func build_room() -> bool:
		_clear_partial_assembly()
		workbench_facility_mount.position = Vector3(0.0, 0.05, 0.0)
		extraction_facility_mount.position = Vector3.ZERO
		is_assembled = true
		return true


# 构建内存 PackedScene，根脚本为 FastMedicalRoom，设施场景引用与正式 BattleRoom 完全一致。
func _make_fast_medical_room_scene() -> PackedScene:
	var root_n := FastMedicalRoom.new()
	root_n.name = "BattleRoom"
	var field := Node3D.new()
	field.name = "Field"
	root_n.add_child(field)
	field.owner = root_n
	var eroot := Node3D.new()
	eroot.name = "EnemyRoot"
	root_n.add_child(eroot)
	eroot.owner = root_n
	var wb_m := Marker3D.new()
	wb_m.name = "WorkbenchFacilityMount"
	root_n.add_child(wb_m)
	wb_m.owner = root_n
	var ex_m := Node3D.new()
	ex_m.name = "ExtractionFacilityMount"
	root_n.add_child(ex_m)
	ex_m.owner = root_n
	root_n.cells_root = field
	root_n.enemy_root = eroot
	root_n.workbench_facility_mount = wb_m
	root_n.extraction_facility_mount = ex_m
	root_n.workbench_facility_scene = load("res://ExpeditionSystem/WorldSystem/RoomSystem/Prefab/CardWorkbenchFacility.tscn")
	root_n.medical_facility_scene = load("res://ExpeditionSystem/WorldSystem/RoomSystem/Prefab/MedicalFacility.tscn")
	var ps := PackedScene.new()
	ps.pack(root_n)
	root_n.free()
	return ps


# 从 mapdata.doors 构建逻辑房门图邻接表。
func _door_adjacency_of(mapdata: Dictionary) -> Dictionary:
	var adj := {}
	for key: Variant in (mapdata["rooms"] as Dictionary).keys():
		adj[int(key)] = []
	for lk: Variant in (mapdata["doors"] as Dictionary).values():
		(adj[int(lk.room_id_a)] as Array).append(int(lk.room_id_b))
		(adj[int(lk.room_id_b)] as Array).append(int(lk.room_id_a))
	return adj


# 从初始房 room_id=0 沿门图做 BFS 返回可达 room_id 字典。
func _reachable_from_initial_door_graph(mapdata: Dictionary) -> Dictionary:
	var adj := _door_adjacency_of(mapdata)
	var visited := {0: true}
	var queue: Array[int] = [0]
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		for nb: Variant in (adj.get(cur, []) as Array):
			if not visited.has(int(nb)):
				visited[int(nb)] = true
				queue.append(int(nb))
	return visited


# 在已 build_rooms 的 RoomSet 上放置 1 工作台 + 1 医疗并校验数量、分房、安全房规则与可达性；返回医疗 RoomData 或 null。
func _place_and_check_two_facilities(rs: Node, mapdata: Dictionary, map_seed: int, tag: String) -> RoomData:
	var wb_rng := RandomNumberGenerator.new()
	wb_rng.seed = map_seed ^ 0x5bd1e995
	var w_cnt: int = rs.generate_workbench_facilities(1, wb_rng)
	var med_rng := RandomNumberGenerator.new()
	med_rng.seed = map_seed ^ 0x3c6ef372
	var m_cnt: int = rs.generate_medical_facilities(1, med_rng)
	_check(w_cnt == 1 and m_cnt == 1, "%s 工作台与医疗 generate 返回值均为 1（%d/%d）" % [tag, w_cnt, m_cnt])
	_check(rs.get_workbench_facility_count() == 1 and rs.get_medical_facility_count() == 1, "%s 实际存活工作台与医疗实例各恰好 1" % tag)
	var wb_rooms: Array = rs.get_workbench_rooms()
	var med_rooms: Array = rs.get_medical_rooms()
	if wb_rooms.size() != 1 or med_rooms.size() != 1:
		_check(false, "%s get_workbench_rooms/get_medical_rooms 数量均为 1" % tag)
		return null
	var wb_rd: RoomData = wb_rooms[0]
	var med_rd: RoomData = med_rooms[0]
	_check(wb_rd != med_rd and wb_rd.room_id != med_rd.room_id, "%s 工作台与医疗位于不同逻辑房" % tag)
	_check(
		med_rd.room_type == RoomData.RoomType.NORMAL and med_rd.room_id != 0
		and med_rd.get_cell_count() == 1 and med_rd.get_configured_enemy_count() == 0
		and med_rd.get_enemy_instances().is_empty() and not med_rd.has_enemies,
		"%s 医疗房为非初始单格 NORMAL 安全房且从未配置任何敌人（非 Boss/物资/工作台房）" % tag
	)
	_check(
		wb_rd.room_type == RoomData.RoomType.NORMAL and wb_rd.get_cell_count() == 1 and wb_rd.get_configured_enemy_count() == 0,
		"%s 工作台原有单格零配置敌人安全规则保持" % tag
	)
	var reachable := _reachable_from_initial_door_graph(mapdata)
	_check(reachable.has(med_rd.room_id) and reachable.has(wb_rd.room_id), "%s 医疗房与工作台房均可从初始房正常连接到达" % tag)
	_check(
		med_rd.has_medical_facility and med_rd.is_medical_state_initialized() and not med_rd.medical_supply_claimed
		and not wb_rd.has_medical_facility and not wb_rd.is_medical_state_initialized(),
		"%s 仅医疗房建立 RoomData 医疗状态，工作台房未误标" % tag
	)
	_check(
		med_rd.medical_supply_id in [&"", RoomData.FREE_SUPPLY_SMALL_ID, RoomData.FREE_SUPPLY_MEDIUM_ID]
		and med_rd.can_claim_medical_supply() == (med_rd.medical_supply_id != &""),
		"%s 免费补给内容属于首轮三种合法结果且可领取标记一致（%s）" % [tag, String(med_rd.medical_supply_id)]
	)
	var med_fac: Node3D = rs.get_medical_facility(med_rd)
	var wb_fac: Node3D = rs.get_workbench_facility(wb_rd)
	_check(med_fac != null and is_instance_valid(med_fac) and med_fac.is_inside_tree() and wb_fac != null, "%s 医疗与工作台物理实例均存活入树" % tag)
	_check(rs.get_medical_facility(wb_rd) == null and rs.get_workbench_facility(med_rd) == null, "%s 不存在跨房串挂或同房双设施" % tag)
	if med_fac != null:
		var med_ri: BattleRoom = rs.get_room_instance(med_rd)
		_check(
			med_fac.validate_configuration() and med_fac.get_parent() == med_ri.workbench_facility_mount
			and med_fac.global_position.is_finite() and med_fac.global_position.distance_to(med_ri.workbench_facility_mount.global_position) < 0.2,
			"%s 医疗设施挂在所属房合法中央挂点且变换有效" % tag
		)
	return med_rd


# 500 种子标准蓝图 + 小图蓝图 + 多强度参数变体的真实 RoomSet 放置、精确随机映射、复现与随机流隔离。
func _verify_medical_map_generation_and_placement(gen: Node) -> bool:
	var gen_bp: MapBlueprint = load(BP_PATH)
	var rs_script: GDScript = load("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/RoomSet.gd") as GDScript
	var fast_scene := _make_fast_medical_room_scene()
	_check(fast_scene != null and fast_scene.can_instantiate(), "05D 轻量房间 PackedScene 可实例化")
	if fast_scene == null:
		return false

	var holder := Node3D.new()
	holder.name = "MedicalMapTestHolder"
	root.add_child(holder)
	var dummy_player := CharacterBody3D.new()
	dummy_player.name = "MedicalDummyPlayer"
	holder.add_child(dummy_player)
	var rs: Node = rs_script.new()
	rs.set("battle_room_scene", fast_scene)
	holder.add_child(rs)
	rs.configure_entry_player(dummy_player)

	# 1) 500 种子正式标准蓝图全量放置校验 + 概率区间分布记录 + 重复生成幂等检查
	var supply_counts := {&"none": 0, &"small": 0, &"medium": 0}
	var room_counts_ok := true
	for seed_i in range(1, 501):
		var data: Dictionary = gen.generate(gen_bp, seed_i)
		_check(bool(data.get("ok", false)), "05D 种子 %d 随机地图生成成功" % seed_i)
		if not bool(data.get("ok", false)):
			continue
		_check(gen.validate_map_data(data, gen_bp, true) == "", "05D 种子 %d validate_map_data 含双安全房校验通过" % seed_i)
		var rooms_d: Dictionary = data["rooms"]
		var total_c := 0
		for rv: Variant in rooms_d.values():
			total_c += (rv as RoomData).get_cell_count()
		if rooms_d.size() < 25 or rooms_d.size() > 35 or total_c < 40 or total_c > 55:
			room_counts_ok = false
		_check(rs.build_rooms(data) == true, "05D 种子 %d RoomSet.build_rooms 成功" % seed_i)
		var med_rd := _place_and_check_two_facilities(rs, data, int(data["seed"]), "seed=%d" % seed_i)
		if med_rd != null:
			match med_rd.medical_supply_id:
				&"":
					supply_counts[&"none"] = int(supply_counts[&"none"]) + 1
				RoomData.FREE_SUPPLY_SMALL_ID:
					supply_counts[&"small"] = int(supply_counts[&"small"]) + 1
				RoomData.FREE_SUPPLY_MEDIUM_ID:
					supply_counts[&"medium"] = int(supply_counts[&"medium"]) + 1
			var fac_before: Node3D = rs.get_medical_facility(med_rd)
			var supply_before := med_rd.medical_supply_id
			var extra_m: int = rs.generate_medical_facilities(1, RandomNumberGenerator.new())
			_check(extra_m == 1 and rs.get_medical_facility_count() == 1 and rs.get_medical_facility(med_rd) == fac_before and med_rd.medical_supply_id == supply_before, "05D 种子 %d 重复 generate_medical_facilities 幂等且不重抽不叠加" % seed_i)
			if seed_i % 20 == 0:
				_check(med_rd.initialize_medical_supply(RoomData.FREE_SUPPLY_SMALL_ID) == false and med_rd.medical_supply_id == supply_before, "05D 种子 %d 重复 initialize_medical_supply 被拒且不覆盖" % seed_i)
				if supply_before != &"":
					_check(med_rd.mark_medical_supply_claimed() and med_rd.medical_supply_claimed and not med_rd.can_claim_medical_supply(), "05D 种子 %d 首次标记已领取生效且不可重复标记" % seed_i)
					_check(not med_rd.mark_medical_supply_claimed(), "05D 种子 %d 重复 mark_medical_supply_claimed 被拒" % seed_i)
		rs.clear_rooms()
		_check(rs.get_child_count() == 0 and rs.get_medical_facility_count() == 0 and rs.get_workbench_facility_count() == 0, "05D 种子 %d clear_rooms 后无残留房间或设施" % seed_i)
		if seed_i % 50 == 0:
			await process_frame

	_check(room_counts_ok, "05D 500 种子逻辑房数 25～35 与占格 40～55 预算全部保持")
	var n_none := int(supply_counts[&"none"])
	var n_small := int(supply_counts[&"small"])
	var n_medium := int(supply_counts[&"medium"])
	_note("05D 500 种子免费补给分布：无=%d（%.1f%%），小=%d（%.1f%%），中=%d（%.1f%%）" % [n_none, n_none / 5.0, n_small, n_small / 5.0, n_medium, n_medium / 5.0])
	_check(n_none + n_small + n_medium == 500 and n_none > 140 and n_small > 170 and n_medium > 35, "05D 500 固定种子免费补给三种结果均出现且落在宽统计边界内")

	# 2) 精确区间边界映射与受控 RNG 序列确定性核对（确定性证据，不依赖随机统计）
	_check(
		RoomData.medical_supply_for_roll(0) == &"" and RoomData.medical_supply_for_roll(39) == &""
		and RoomData.medical_supply_for_roll(-1) == &"" and RoomData.medical_supply_for_roll(-100) == &"",
		"免费补给 0～39（及负值）映射为无补给"
	)
	_check(
		RoomData.medical_supply_for_roll(40) == RoomData.FREE_SUPPLY_SMALL_ID and RoomData.medical_supply_for_roll(62) == RoomData.FREE_SUPPLY_SMALL_ID
		and RoomData.medical_supply_for_roll(84) == RoomData.FREE_SUPPLY_SMALL_ID,
		"免费补给 40～84 映射为小型血针"
	)
	_check(
		RoomData.medical_supply_for_roll(85) == RoomData.FREE_SUPPLY_MEDIUM_ID and RoomData.medical_supply_for_roll(92) == RoomData.FREE_SUPPLY_MEDIUM_ID
		and RoomData.medical_supply_for_roll(99) == RoomData.FREE_SUPPLY_MEDIUM_ID,
		"免费补给 85～99 映射为中型血针"
	)
	_check(RoomData.medical_supply_for_roll(100) == &"" and RoomData.medical_supply_for_roll(9999) == &"", "免费补给 >99 越界值安全回退为无补给")

	for s in [3, 19, 77, 314, 2026]:
		var data: Dictionary = gen.generate(gen_bp, s)
		rs.build_rooms(data)
		var init_wb_count: int = rs.get_eligible_workbench_rooms().size()
		var ctrl_wb := RandomNumberGenerator.new()
		ctrl_wb.seed = int(data["seed"]) ^ 0x5bd1e995
		ctrl_wb.randi_range(0, init_wb_count - 1)
		var wb_rng2 := RandomNumberGenerator.new()
		wb_rng2.seed = int(data["seed"]) ^ 0x5bd1e995
		rs.generate_workbench_facilities(1, wb_rng2)
		var med_pool_after_wb: Array[RoomData] = rs.get_eligible_medical_rooms()
		med_pool_after_wb.sort_custom(func(a: RoomData, b: RoomData) -> bool: return a.room_id < b.room_id)
		var replay_med := RandomNumberGenerator.new()
		replay_med.seed = int(data["seed"]) ^ 0x3c6ef372
		var exact_pick := replay_med.randi_range(0, med_pool_after_wb.size() - 1)
		var exact_roll := replay_med.randi_range(0, 99)
		var med_rng3 := RandomNumberGenerator.new()
		med_rng3.seed = int(data["seed"]) ^ 0x3c6ef372
		var actual_med_count: int = rs.generate_medical_facilities(1, med_rng3)
		var actual_med_rooms: Array = rs.get_medical_rooms()
		_check(actual_med_count == 1 and actual_med_rooms.size() == 1 and actual_med_rooms[0] == med_pool_after_wb[exact_pick], "种子 %d 医疗选址完全由独立派生 RNG 精确决定" % s)
		_check(actual_med_rooms.size() == 1 and (actual_med_rooms[0] as RoomData).medical_supply_id == RoomData.medical_supply_for_roll(exact_roll), "种子 %d 免费补给内容由该随机流下一次 0～99 抽取精确映射" % s)
		_check(wb_rng2.randi() == ctrl_wb.randi(), "种子 %d 工作台随机流在放置后未受医疗流程干扰" % s)
		rs.clear_rooms()
		await process_frame

	# 3) 多地图强度与小图正式蓝图、生成顺序无关性与 Boss 排除
	var strengths: Array = []
	var small_bp: MapBlueprint = load("res://ExpeditionSystem/WorldSystem/Scripts/debug_small_mapblueprint.tres")
	strengths.append({"bp": small_bp, "seeds": 50, "label": "debug_small 8 房"})
	var low_str = gen_bp.duplicate() as MapBlueprint
	low_str.enemy_spawn_chance = 0.15
	low_str.elite_chance = 0.0
	strengths.append({"bp": low_str, "seeds": 50, "label": "低遇敌强度 0.15/0.0"})
	var high_str = gen_bp.duplicate() as MapBlueprint
	high_str.enemy_spawn_chance = 1.0
	high_str.elite_chance = 0.6
	strengths.append({"bp": high_str, "seeds": 50, "label": "高遇敌强度 1.0/0.6"})
	for item: Dictionary in strengths:
		var bp_use: MapBlueprint = item["bp"]
		var all_ok := true
		for k in range(1, int(item["seeds"]) + 1):
			var sd := k * 37 + 11
			var data: Dictionary = gen.generate(bp_use, sd)
			if not bool(data.get("ok", false)) or rs.build_rooms(data) != true:
				all_ok = false
				_check(false, "强度用例 %s seed=%d 生成/建实例失败" % [str(item["label"]), sd])
				continue
			# 先医疗后工作台逆序放置也绝不能共房
			var mrng := RandomNumberGenerator.new()
			mrng.seed = int(data["seed"]) ^ 0x3c6ef372
			var m_first: int = rs.generate_medical_facilities(1, mrng)
			var wrng := RandomNumberGenerator.new()
			wrng.seed = int(data["seed"]) ^ 0x5bd1e995
			var w_second: int = rs.generate_workbench_facilities(1, wrng)
			var mrs: Array = rs.get_medical_rooms()
			var wrs: Array = rs.get_workbench_rooms()
			if not (m_first == 1 and w_second == 1 and mrs.size() == 1 and wrs.size() == 1 and mrs[0] != wrs[0]):
				all_ok = false
			if mrs.size() == 1:
				var med_ri: BattleRoom = rs.get_room_instance(mrs[0])
				if med_ri == null or med_ri.can_host_workbench() or med_ri.place_workbench_facility(dummy_player):
					all_ok = false
			if wrs.size() == 1:
				var wb_ri: BattleRoom = rs.get_room_instance(wrs[0])
				if wb_ri == null or wb_ri.can_host_medical_facility() or wb_ri.place_medical_facility(dummy_player):
					all_ok = false
			rs.clear_rooms()
			if k % 25 == 0:
				await process_frame
		_check(all_ok, "05D 强度变体 %s 全部种子（含医疗先放置逆序）均生成 1+1 且不共房、双向互斥" % str(item["label"]))

	# 4) 相同种子可复现 + 不污染全局 RNG
	for s in [7, 42, 1234, 9999]:
		var snapshots: Array = []
		for run_i in 2:
			var data: Dictionary = gen.generate(gen_bp, s)
			rs.build_rooms(data)
			_place_and_check_two_facilities(rs, data, int(data["seed"]), "repro-%d-%d" % [s, run_i])
			var mr: Array = rs.get_medical_rooms()
			var wr: Array = rs.get_workbench_rooms()
			snapshots.append("%d|%d|%s|%s" % [
				(wr[0] as RoomData).room_id if wr.size() == 1 else -1,
				(mr[0] as RoomData).room_id if mr.size() == 1 else -1,
				String(mr[0].medical_supply_id) if mr.size() == 1 else "ERR",
				_serialize_pure_map(data)
			])
			rs.clear_rooms()
		_check(snapshots[0] == snapshots[1], "05D 种子 %d 两次完整设施放置的位置、免费补给与地图序列化完全一致" % s)
		await process_frame

	seed(1357911)
	var global_expected := randi_range(1, 100000000)
	seed(1357911)
	var r_first: Dictionary = gen.generate(gen_bp, 555)
	rs.build_rooms(r_first)
	_place_and_check_two_facilities(rs, r_first, int(r_first["seed"]), "global-rng-isolation")
	rs.clear_rooms()
	var global_actual := randi_range(1, 100000000)
	_check(global_expected == global_actual, "05D 地图与医疗/工作台/免费补给生成全程不消耗全局随机数流")

	# Boss 候选筛选纯函数：显式排除初始、工作台与医疗槽，且候选充足时不减少数量
	var boss_data: Dictionary = gen.generate(gen_bp, 8888)
	var boss_rooms: Dictionary = boss_data["rooms"]
	var typed_rooms: Array[RoomData] = []
	for rv: Variant in boss_rooms.values():
		typed_rooms.append(rv as RoomData)
	var boss_adj := _door_adjacency_of(boss_data)
	var w_slot := -1
	var m_slot := -1
	for rd in typed_rooms:
		if rd.get_cell_count() == 1 and rd.room_type == RoomData.RoomType.NORMAL and rd.get_configured_enemy_count() == 0:
			w_slot = rd.room_id
			break
	for rd in typed_rooms:
		if rd.room_id != w_slot and rd.get_cell_count() == 1 and rd.room_type == RoomData.RoomType.NORMAL and rd.get_configured_enemy_count() == 0:
			m_slot = rd.room_id
			break
	var boss_picks: Array = gen.call("_pick_boss_room_ids", typed_rooms, boss_adj, w_slot, m_slot, 2)
	_check(boss_picks.size() == 2 and not boss_picks.has(w_slot) and not boss_picks.has(m_slot) and not boss_picks.has(0), "05D Boss 候选排除初始/工作台/医疗安全槽且候选充足时不减少数量")

	# validate_map_data 反作弊：正式随机图把安全单格塞入敌人导致只剩 1 个安全候选时必须报错
	var cheat_map: Dictionary = gen.generate(gen_bp, 4321)
	var cheat_rooms: Dictionary = cheat_map["rooms"]
	var next_fake_id := 90000
	for rv: Variant in cheat_rooms.values():
		var rd_c: RoomData = rv
		if rd_c.room_type == RoomData.RoomType.NORMAL and rd_c.get_cell_count() == 1 and rd_c.get_configured_enemy_count() == 0:
			if next_fake_id == 90000:
				next_fake_id += 1
				continue
			rd_c.add_enemy_instance(EnemyInstData.new(next_fake_id, rd_c.room_id, rd_c.get_occupied_cells()[0], 1001))
			next_fake_id += 1
	_check(gen.validate_map_data(cheat_map, gen_bp, true) != "", "validate_map_data 在正式随机图只剩 1 个单格安全房候选时明确报错")

	holder.remove_child(rs)
	rs.free()
	holder.queue_free()
	await process_frame
	return true


# 纯 RoomData 医疗补给状态机：未建立、无设施、无免费补给、待领取、已领取五态严格区分。
func _verify_medical_room_data_and_room_guards() -> void:
	var rd := RoomData.new()
	_check(rd.configure_identity(5, Vector2i.ZERO, RoomData.RoomType.NORMAL, [Vector2i.ZERO]), "05D 纯 RoomData 身份初始化成功")
	_check(not rd.is_medical_state_initialized() and not rd.has_medical_facility and rd.medical_supply_id == &"" and not rd.medical_supply_claimed and not rd.can_claim_medical_supply(), "未建立医疗状态与无补给状态可区分且不可领取")
	_check(not rd.mark_medical_supply_claimed() and not rd.medical_supply_claimed, "无设施时不能标记已领取")
	_check(not rd.initialize_medical_supply(12345) and not rd.is_medical_state_initialized(), "非法非字符串补给 ID 初始化拒绝且保持未建立")

	var none_rd := RoomData.new()
	none_rd.configure_identity(6, Vector2i.ZERO, RoomData.RoomType.NORMAL, [Vector2i.ZERO])
	_check(none_rd.initialize_medical_supply(&""), "无免费补给初始化成功")
	_check(none_rd.is_medical_state_initialized() and none_rd.has_medical_facility and none_rd.medical_supply_id == &"" and not none_rd.can_claim_medical_supply(), "本房有医疗设施但无免费补给与未建立状态可区分")
	_check(not none_rd.mark_medical_supply_claimed(), "无免费补给时标记领取被拒绝")
	_check(not none_rd.initialize_medical_supply(RoomData.FREE_SUPPLY_SMALL_ID) and none_rd.medical_supply_id == &"", "已建立的无补给状态拒绝二次初始化重抽")

	var sup_rd := RoomData.new()
	sup_rd.configure_identity(7, Vector2i.ZERO, RoomData.RoomType.NORMAL, [Vector2i.ZERO])
	_check(sup_rd.initialize_medical_supply(RoomData.FREE_SUPPLY_MEDIUM_ID), "中型免费补给首次初始化成功")
	_check(not sup_rd.initialize_medical_supply(RoomData.FREE_SUPPLY_SMALL_ID) and sup_rd.medical_supply_id == RoomData.FREE_SUPPLY_MEDIUM_ID and not sup_rd.medical_supply_claimed, "重复初始化不能改写成小型或重置已领取状态")
	_check(sup_rd.can_claim_medical_supply() and sup_rd.mark_medical_supply_claimed() and sup_rd.medical_supply_claimed, "首次领取标记提交成功且状态只读可查")
	_check(not sup_rd.mark_medical_supply_claimed() and not sup_rd.can_claim_medical_supply(), "已领取后再次领取标记被拒")
	_check(not sup_rd.initialize_medical_supply(RoomData.FREE_SUPPLY_MEDIUM_ID) and sup_rd.medical_supply_claimed, "领取后重复初始化也不能重置已领取标记")
	sup_rd.configure_identity(8, Vector2i.ZERO, RoomData.RoomType.NORMAL, [Vector2i.ZERO])
	_check(not sup_rd.has_medical_facility and not sup_rd.is_medical_state_initialized() and sup_rd.medical_supply_id == &"", "RoomData 身份重建清理旧医疗补给状态")


# 真实 BattleRoom.tscn 上验证 can_host/place/clear 的失败注入、挂点互斥与信号归属过滤。
func _verify_battle_room_medical_mount_guards() -> void:
	var packed: PackedScene = load("res://ExpeditionSystem/WorldSystem/RoomSystem/BattleRoom.tscn") as PackedScene
	var player := CharacterBody3D.new()
	root.add_child(player)
	var player_body: CharacterBody3D = _world.player_visual.player if _world != null and is_instance_valid(_world) else player

	var make_room := func(rid: int, cell: Vector2i) -> BattleRoom:
		var data := RoomData.new()
		data.configure_identity(rid, cell, RoomData.RoomType.NORMAL, [cell])
		for c in data.get_occupied_cells():
			var states := {}
			for d in [1, 2, 3, 4]:
				states[d] = int(RoomData.EdgeType.SOLID_WALL)
			data.set_cell_edges(c, states)
		var br: BattleRoom = packed.instantiate() as BattleRoom
		br.room_data = data
		root.add_child(br)
		br.position = Grid.cell_to_world_origin(cell)
		br.build_room()
		return br

	# 1) 有效单格安全房放置与信号过滤、重复 clear 安全
	var br_a := make_room.call(101, Vector2i(10, 10)) as BattleRoom
	_check(br_a != null and br_a.is_assembled and br_a.can_host_medical_facility(), "有效单格安全 BattleRoom 满足 can_host_medical_facility")
	var sig_got: Array = []
	br_a.medical_requested.connect(func(r: RoomData, f: Node3D) -> void: sig_got.append(Vector2i(r.room_id, f.get_instance_id())))
	var fake_node := Node3D.new()
	root.add_child(fake_node)
	br_a.call("_on_medical_requested", fake_node)
	_check(sig_got.is_empty(), "非当前设施发出的伪造请求被 _on_medical_requested 拒绝")
	_check(br_a.place_medical_facility(player_body) and br_a.get_medical_facility() != null, "有效房间 place_medical_facility 成功")
	var med_inst: Node3D = br_a.get_medical_facility()
	br_a.call("_on_medical_requested", fake_node)
	_check(sig_got.is_empty(), "非本房持有实例不向上发出 medical_requested")
	br_a.call("_on_medical_requested", med_inst)
	_check(sig_got.size() == 1 and int((sig_got[0] as Vector2i).x) == 101, "本房真实医疗设施请求经房间中继一次且携带正确 RoomData")
	_check(not br_a.place_medical_facility(player_body) and br_a.get_medical_facility() == med_inst, "已有医疗设施时重复 place 拒绝且不替换原实例")
	_check(not br_a.can_host_workbench() and not br_a.place_workbench_facility(player_body) and br_a.get_workbench_facility() == null, "医疗存在时工作台候选与放置均被拒（顺序：医疗先放）")
	br_a.clear_medical_facility()
	_check(br_a.get_medical_facility() == null and br_a.medical_facility_scene != null, "clear_medical_facility 清空实例引用且保留场景配置")
	br_a.clear_medical_facility()
	_check(br_a.get_medical_facility() == null, "重复 clear_medical_facility 安全无报错")
	br_a.call("_on_medical_requested", med_inst)
	_check(sig_got.size() == 1, "设施清理后旧实例迟到回调被丢弃")

	# 2) 反向顺序：工作台先放 -> 医疗不可放；clear 医疗不影响工作台
	var br_b := make_room.call(102, Vector2i(12, 10)) as BattleRoom
	_check(br_b.place_workbench_facility(player_body) and br_b.get_workbench_facility() != null, "房间 B 先放置工作台成功")
	_check(not br_b.can_host_medical_facility() and not br_b.place_medical_facility(player_body), "工作台存在时医疗放置被拒（顺序：工作台先放）")
	br_b.clear_medical_facility()
	_check(br_b.get_workbench_facility() != null, "清理不存在的医疗不影响已存在工作台")
	br_b.queue_free()

	# 3) 失效场景引用、非设施场景、缺挂点、有配置敌人（含已击败）、多格逐一拒绝且不留子节点
	var mount_ref: Node3D = br_a.workbench_facility_mount
	var scene_ref: PackedScene = br_a.medical_facility_scene
	br_a.medical_facility_scene = null
	_check(not br_a.can_host_medical_facility() and not br_a.place_medical_facility(player_body) and mount_ref.get_child_count() == 0, "medical_facility_scene 为空时安全失败且挂点无残留子节点")
	br_a.medical_facility_scene = load("res://ExpeditionSystem/WorldSystem/RoomSystem/Prefab/Wall.tscn") as PackedScene
	_check(not br_a.place_medical_facility(player_body) and br_a.get_medical_facility() == null and mount_ref.get_child_count() == 0, "错误场景类型（非医疗脚本根节点）放置失败并释放临时实例")
	br_a.medical_facility_scene = scene_ref
	_check(not br_a.place_medical_facility(null), "玩家参数为 null 时医疗放置拒绝")
	br_a.workbench_facility_mount = null
	_check(not br_a.can_host_medical_facility(), "中央挂点引用失效时 can_host_medical_facility 为 false")
	br_a.workbench_facility_mount = mount_ref

	var enemy_data := RoomData.new()
	enemy_data.configure_identity(103, Vector2i(14, 10), RoomData.RoomType.NORMAL, [Vector2i(14, 10)])
	var inst := EnemyInstData.new(99001, 103, Vector2i(14, 10), 1001)
	enemy_data.add_enemy_instance(inst)
	enemy_data.try_engage_enemy(99001)
	enemy_data.mark_enemy_defeated(99001)
	var br_dead: BattleRoom = packed.instantiate() as BattleRoom
	br_dead.room_data = enemy_data
	root.add_child(br_dead)
	br_dead.build_room()
	_check(enemy_data.get_configured_enemy_count() == 1 and not br_dead.can_host_medical_facility() and not br_dead.place_medical_facility(player_body), "曾配置敌人（即便已击败 DEAD）的房间仍不可转为医疗房")

	var multi_data := RoomData.new()
	var pair_cells: Array[Vector2i] = [Vector2i(16, 10), Vector2i(17, 10)]
	multi_data.configure_identity(104, Vector2i(16, 10), RoomData.RoomType.NORMAL, pair_cells)
	for c in pair_cells:
		var st := {1: 0, 2: 0, 3: 0, 4: 0}
		if c == Vector2i(16, 10):
			st[3] = int(RoomData.EdgeType.INTERNAL_OPEN)
		else:
			st[4] = int(RoomData.EdgeType.INTERNAL_OPEN)
		multi_data.set_cell_edges(c, st)
	var br_multi: BattleRoom = packed.instantiate() as BattleRoom
	br_multi.room_data = multi_data
	root.add_child(br_multi)
	br_multi.build_room()
	_check(br_multi.is_assembled and not br_multi.can_host_medical_facility(), "多格普通房（即便无敌）本批不分配医疗设施")

	br_a.queue_free()
	br_dead.queue_free()
	br_multi.queue_free()
	fake_node.queue_free()
	if is_instance_valid(player):
		player.queue_free()
	await process_frame
