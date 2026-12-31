## 根据 World 地图数据按逻辑房间创建、索引和清理 BattleRoom 实例。
## 保留 RoomData 到真实房间实例与设施挂载的查找关系；逻辑房发现与占用由 WorldManager 持有。
class_name RoomSet
extends Node3D

const ChestPlacement = preload("res://ExpeditionSystem/WorldSystem/Scripts/LootChestPlacement.gd")

signal extraction_requested(room: RoomData, facility: Node3D)
signal workbench_requested(room: RoomData, facility: Node3D)
signal medical_requested(room: RoomData, facility: Node3D)

const Grid = preload("res://ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd")

@export_group("场景预制体")
@export var battle_room_scene: PackedScene

var _room_instances_by_data: Dictionary = {}
var _entry_player: CharacterBody3D
var _workbench_generation_complete := false
var _medical_generation_complete := false


# World 提供真实玩家引用供设施放置绑定，非玩家占用检测来源。
func configure_entry_player(player_body: CharacterBody3D) -> bool:
	if not is_instance_valid(player_body):
		push_error("[RoomSet] 配置失败：缺少真实玩家物理体。")
		return false
	_entry_player = player_body
	return true


# 接收地图数据并按唯一逻辑房 ID 装配 BattleRoom；任一必需房失败时清除本批返回失败。
func build_rooms(mapdata: Dictionary) -> bool:
	clear_rooms()
	if not is_instance_valid(_entry_player):
		push_error("[RoomSet] 房间组装失败：尚未配置真实玩家物理体。")
		return false
	var rooms_value: Variant = mapdata.get("rooms")
	if not rooms_value is Dictionary or (rooms_value as Dictionary).is_empty():
		push_error("[RoomSet] 房间组装失败：地图缺少有效逻辑房间字典。")
		return false
	if battle_room_scene == null:
		push_error("[RoomSet] 房间组装失败：缺少 battle_room_scene。")
		return false
	var rooms: Dictionary = rooms_value
	var room_ids: Array = rooms.keys()
	room_ids.sort()
	for key: Variant in room_ids:
		if not (key is int):
			return _fail_build("逻辑房字典键不是 int room_id。")
		var room_id := int(key)
		var room_data: RoomData = rooms[key] as RoomData
		if room_data == null or room_data.room_id != room_id or not room_data.is_edge_map_complete() or room_data.get_cell_count() < 1:
			return _fail_build("RoomData 身份、占格或边状态无效（room_id=%d）。" % room_id)
		var room_instance_raw: Node = battle_room_scene.instantiate()
		if not (room_instance_raw is BattleRoom):
			if room_instance_raw != null:
				room_instance_raw.free()
			return _fail_build("battle_room_scene 根节点不是 BattleRoom。")
		var room_instance: BattleRoom = room_instance_raw
		room_instance.room_data = room_data
		add_child(room_instance)
		if not room_instance.is_assembled:
			return _fail_build("逻辑房 %d 的必需结构未完成。" % room_id)
		room_instance.position = Grid.cell_to_world_origin(room_data.anchor_cell)
		room_instance.name = "Room_%d" % room_id
		_room_instances_by_data[room_data] = room_instance
		room_instance.extraction_requested.connect(_on_extraction_requested)
		room_instance.workbench_requested.connect(_on_workbench_requested)
		room_instance.medical_requested.connect(_on_medical_requested)
	print("[RoomSet] 逻辑房间组装完成，数量：%d。" % _room_instances_by_data.size())
	return true


# 地图装配时仅执行一次；任一房失败交由世界层统一回收。
func generate_loot_chests(map_seed: int) -> bool:
	for data: RoomData in _room_instances_by_data:
		var room := get_room_instance(data)
		if room == null or not data.set_loot_chests(ChestPlacement.generate_for_room(data, map_seed)):
			return false
		if not room.build_loot_chests():
			return false
	return true


# 报告失败并撤下本批全部房间，避免留下半张地图。
func _fail_build(reason: String) -> bool:
	push_error("[RoomSet] 房间组装失败：" + reason)
	clear_rooms()
	return false


# 按 RoomData 对象身份查找对应的当前逻辑房实例。
func get_room_instance(room_data: RoomData) -> BattleRoom:
	if room_data == null:
		return null
	var room_instance: BattleRoom = _room_instances_by_data.get(room_data)
	if not is_instance_valid(room_instance):
		return null
	return room_instance


# 只中继仍由当前 RoomSet 索引持有的设施，拒绝旧地图回调。
func _on_extraction_requested(room_data: RoomData, facility: Node3D) -> void:
	if facility != null and get_extraction_facility(room_data) == facility:
		extraction_requested.emit(room_data, facility)


# 使用 RoomData 索引查询初始房撤离设施。
func get_extraction_facility(room_data: RoomData) -> Node3D:
	var room := get_room_instance(room_data)
	return room.get_extraction_facility() if room != null else null


# 查询指定逻辑房当前拥有的工作台设施。
func get_workbench_facility(room_data: RoomData) -> Node3D:
	var room := get_room_instance(room_data)
	return room.get_workbench_facility() if room != null else null


# 只中继当前装配工作台实例的通知。
func _on_workbench_requested(room_data: RoomData, facility: Node3D) -> void:
	if is_instance_valid(facility) and get_workbench_facility(room_data) == facility:
		workbench_requested.emit(room_data, facility)


# 返回当前实际放置了工作台的原 RoomData 列表（新数组）。
func get_workbench_rooms() -> Array[RoomData]:
	var rooms: Array[RoomData] = []
	for data: RoomData in _room_instances_by_data:
		if get_workbench_facility(data) != null:
			rooms.append(data)
	return rooms


# 返回指定逻辑房指定敌人实例的世界接近锚点。
func get_encounter_approach_target(room_data: RoomData, enemy_instance_id: int) -> Node3D:
	var room_instance := get_room_instance(room_data)
	if room_instance == null:
		return null
	return room_instance.get_encounter_approach_target(enemy_instance_id)


# 返回符合单格、非初始、无配置敌人条件的可放置工作台逻辑房列表。
func get_eligible_workbench_rooms() -> Array[RoomData]:
	var eligible: Array[RoomData] = []
	for data: RoomData in _room_instances_by_data:
		if not data.room_position.is_finite():
			continue
		var room := get_room_instance(data)
		if room == null or not room.is_inside_tree() or room.is_queued_for_deletion() or room.get_parent() != self or room.room_data != data:
			continue
		if not room.global_position.is_finite() or not room.global_basis.is_finite() or is_zero_approx(room.global_basis.determinant()):
			continue
		if room.can_host_workbench() and room.get_workbench_facility() == null:
			eligible.append(data)
	return eligible


# 一次批次均匀抽取且不放回放置工作台；超过可用数时夹取，失败撤回本批。
func generate_workbench_facilities(target_count: int = 1, rng: RandomNumberGenerator = null) -> int:
	if target_count < 1 or not is_instance_valid(_entry_player):
		push_error("[RoomSet] 工作台生成失败：数量必须为正且需要真实玩家。")
		return 0
	if _workbench_generation_complete:
		return get_workbench_facility_count()
	var eligible := get_eligible_workbench_rooms()
	if eligible.is_empty():
		push_error("[RoomSet] 工作台生成失败：没有非初始、单格、非敌人的有效房间。")
		return 0
	var count := mini(target_count, eligible.size())
	if count < target_count:
		push_warning("[RoomSet] 工作台目标数量超过可用房间；本次仅放置 %d 个。" % count)
	var placed: Array[BattleRoom] = []
	for i in count:
		var index := rng.randi_range(0, eligible.size() - 1) if rng != null else randi_range(0, eligible.size() - 1)
		var room := get_room_instance(eligible[index])
		eligible.remove_at(index)
		if not room.place_workbench_facility(_entry_player):
			for previous in placed:
				previous.clear_workbench_facility()
			push_error("[RoomSet] 工作台生成失败：放置失败，已撤回本批设施。")
			return 0
		placed.append(room)
	_workbench_generation_complete = true
	print("[RoomSet] 工作台设施生成完成，数量：%d。" % placed.size())
	return placed.size()


# 统计当前实际放置的工作台数量（从原房间实例索引查询，不另建注册表）。
func get_workbench_facility_count() -> int:
	var count := 0
	for data: RoomData in _room_instances_by_data:
		var room := get_room_instance(data)
		if room != null and room.get_workbench_facility() != null:
			count += 1
	return count


# 返回当前真实实例上符合独立单格、无敌、无工作台且自初始房可达条件的医疗候选房。
func get_eligible_medical_rooms() -> Array[RoomData]:
	var eligible: Array[RoomData] = []
	var reachable := _get_initial_reachable_room_ids()
	var data_list: Array[RoomData] = []
	for key: Variant in _room_instances_by_data.keys():
		if key is RoomData:
			data_list.append(key as RoomData)
	data_list.sort_custom(func(a: RoomData, b: RoomData) -> bool: return a.room_id < b.room_id)
	for data in data_list:
		if data.room_type != RoomData.RoomType.NORMAL or data.get_cell_count() != 1 or data.get_configured_enemy_count() != 0:
			continue
		if data.has_medical_facility or not reachable.has(data.room_id) or not data.room_position.is_finite():
			continue
		var room := get_room_instance(data)
		if room == null or not room.is_inside_tree() or room.is_queued_for_deletion() or room.get_parent() != self or room.room_data != data:
			continue
		if not room.global_position.is_finite() or not room.global_basis.is_finite() or is_zero_approx(room.global_basis.determinant()):
			continue
		if room.can_host_medical_facility() and room.get_medical_facility() == null and room.get_workbench_facility() == null:
			eligible.append(data)
	return eligible


# 按不放回随机位置生成医疗设施并用指定随机序列确定一次免费补给；失败撤回本批并清空本批医疗状态。
func generate_medical_facilities(target_count: int = 1, rng: RandomNumberGenerator = null) -> int:
	if _medical_generation_complete:
		return get_medical_facility_count()
	if target_count < 1 or not is_instance_valid(_entry_player):
		push_error("[RoomSet] 医疗设施生成失败：数量必须为正且需要真实玩家。")
		return 0
	var source_rng := rng
	if source_rng == null:
		source_rng = RandomNumberGenerator.new()
		source_rng.randomize()
	var eligible := get_eligible_medical_rooms()
	if eligible.size() < target_count:
		push_error("[RoomSet] 医疗设施生成失败：合法独立单格安全候选不足（需要 %d，可用 %d）。" % [target_count, eligible.size()])
		return 0
	var placed_rooms: Array[BattleRoom] = []
	for _i in target_count:
		var index := source_rng.randi_range(0, eligible.size() - 1)
		var data := eligible[index]
		eligible.remove_at(index)
		var room := get_room_instance(data)
		if room == null or not room.place_medical_facility(_entry_player):
			_rollback_medical_batch(placed_rooms)
			push_error("[RoomSet] 医疗设施生成失败：房间实例放置失败，已撤回本批设施。")
			return 0
		placed_rooms.append(room)
		var roll := source_rng.randi_range(0, 99)
		var supply_id := RoomData.medical_supply_for_roll(roll)
		if not data.initialize_medical_supply(supply_id):
			_rollback_medical_batch(placed_rooms)
			push_error("[RoomSet] 医疗设施生成失败：房间医疗状态重复或无效，已撤回本批设施。")
			return 0
	_medical_generation_complete = true
	print("[RoomSet] Medical facility initialization completed, count=%d。" % placed_rooms.size())
	return placed_rooms.size()


# 查询指定逻辑房当前拥有的医疗设施实例。
func get_medical_facility(room_data: RoomData) -> Node3D:
	var room := get_room_instance(room_data)
	return room.get_medical_facility() if room != null else null


# 返回当前存在有效医疗设施的逻辑房（按 room_id 升序）。
func get_medical_rooms() -> Array[RoomData]:
	var rooms: Array[RoomData] = []
	for data: RoomData in _room_instances_by_data:
		if get_medical_facility(data) != null:
			rooms.append(data)
	rooms.sort_custom(func(a: RoomData, b: RoomData) -> bool: return a.room_id < b.room_id)
	return rooms


# 统计当前实际存活且有效的医疗设施实例数量。
func get_medical_facility_count() -> int:
	var count := 0
	for data: RoomData in _room_instances_by_data:
		if get_medical_facility(data) != null:
			count += 1
	return count


# 只中继当前 RoomSet 索引内匹配的医疗设施意图。
func _on_medical_requested(room_data: RoomData, facility: Node3D) -> void:
	if is_instance_valid(facility) and get_medical_facility(room_data) == facility:
		medical_requested.emit(room_data, facility)


# 失败回滚：清理本批已放置的医疗实例并复位本批已写入的 RoomData 医疗状态。
func _rollback_medical_batch(rooms: Array[BattleRoom]) -> void:
	for room in rooms:
		if not is_instance_valid(room):
			continue
		room.clear_medical_facility()
		if room.room_data != null:
			room.room_data._reset_medical_state()
	_medical_generation_complete = false


# 从初始房沿跨房门边做 BFS，返回可达逻辑房 ID 集合（供无 WorldManager 状态下本地可达筛选）。
func _get_initial_reachable_room_ids() -> Dictionary:
	var cell_owner := {}
	var initial_cells: Array[Vector2i] = []
	for data: RoomData in _room_instances_by_data:
		for c in data.get_occupied_cells():
			cell_owner[c] = data
		if data.room_type == RoomData.RoomType.INITIAL:
			initial_cells.append_array(data.get_occupied_cells())
	var visited_rooms := {}
	var visited_cells := {}
	var queue: Array[Vector2i] = []
	for c in initial_cells:
		if not visited_cells.has(c):
			visited_cells[c] = true
			queue.append(c)
			var init_room: RoomData = cell_owner.get(c)
			if init_room != null:
				visited_rooms[init_room.room_id] = true
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var cur_room: RoomData = cell_owner.get(cur)
		if cur_room == null:
			continue
		for dir in [RoomData.Direction.NORTH, RoomData.Direction.EAST, RoomData.Direction.SOUTH, RoomData.Direction.WEST]:
			var next := cur + Grid.dir_step(dir)
			if visited_cells.has(next) or not cell_owner.has(next):
				continue
			# 同房内部先走 INTERNAL_OPEN 到其余格，再跨 DOOR_WALL 进入相邻逻辑房。
			var edge_type := cur_room.get_edge_type(cur, dir)
			if edge_type != int(RoomData.EdgeType.INTERNAL_OPEN) and edge_type != int(RoomData.EdgeType.DOOR_WALL):
				continue
			visited_cells[next] = true
			queue.append(next)
			var next_room: RoomData = cell_owner[next]
			visited_rooms[next_room.room_id] = true
	return visited_rooms


# 隐藏全部当前房间实例上的头顶预警标签。
func clear_all_warnings() -> void:
	for room_val: Variant in _room_instances_by_data.values():
		var room: BattleRoom = room_val
		if is_instance_valid(room):
			room.hide_all_enemy_warnings()


# 清空所有房间实例（立即移出树，排队释放）并复位设施批次标记。
func clear_rooms() -> void:
	_workbench_generation_complete = false
	_medical_generation_complete = false
	_room_instances_by_data.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()
