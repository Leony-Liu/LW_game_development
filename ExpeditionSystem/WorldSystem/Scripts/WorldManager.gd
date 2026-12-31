## 管理多格逻辑房地图、网格级玩家占用与发现、距离遇敌和头顶预警，并协调探索/战斗上下文。
## 不直接启动卡牌战斗；通过结构化遭遇请求上报给父协调器 ExpeditionManager。
class_name WorldManager
extends Node

const LootPickup = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd")
const LootPickupScene = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Prefab/LootPickup.tscn")
const ConversionStorage = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/ConversionStorageFacility.gd")
const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")
const MapContracts = preload("res://ExpeditionSystem/Scripts/WorldMapContracts.gd")
const Grid = preload("res://ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd")
const EnemyInstanceData = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/EnemyInstanceData.gd")

signal encounter_requested(request: MapContracts.EncounterRequest)
signal encounter_preparation_failed(request: MapContracts.EncounterRequest)
signal logical_room_entered(room_id: int, cell: Vector2i)
signal world_state_changed(previous_state: int, current_state: int)
signal extraction_requested(room: RoomData, facility: Node3D)
signal workbench_requested(room: RoomData, facility: Node3D)
signal medical_requested(room: RoomData, facility: Node3D)
signal loot_pickup_requested(pickup: LootPickup)
signal conversion_storage_requested(facility: ConversionStorage)
signal chest_requested(body: StaticBody3D, chest: RoomData.Chest)

@export_range(0.1, 5.0, 0.1) var chest_range: float = 2.0
signal expedition_map_updated(snapshot: MapContracts.ExpeditionMapSnapshot)
signal initial_room_assembled
signal exploration_stamina_changed(snapshot: Dictionary)

const Stamina = preload("res://ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/ExplorationStamina.gd")
var _stamina := Stamina.new()

enum WorldState {
	INIT,             # 初始化生成阶段
	EXPLORE,          # 探索模式
	PREPARING_BATTLE, # 准备战斗模式
	BATTLE            # 正式战斗模式
}

@export_group("子节点绑定")
@export var world_generator: WorldGenerator
@export var room_set: RoomSet
@export var door_set: DoorSet
@export var player_visual: PlayerVisualManager

@export_group("关卡配置")
## 默认地图蓝图配置（可拖入配置好的 .tres 资源）
@export var default_blueprint: MapBlueprint

var current_state: WorldState = WorldState.INIT
var mapdata: Dictionary = {}
var current_map_seed: int = 0
## 当前实际占用的网格坐标（Vector2i；无有效占用见 has/get 查询）
var player_cell: Vector2i = Grid.INVALID_CELL
## 当前玩家所在逻辑房 ID（-1 表示不在任何房间）
var player_room_id: int = -1

# 兼容只读派生属性：当前所在逻辑房锚点世界坐标（不作为占用权威）
var player_room_coords: Vector2:
	get:
		var room := get_player_room()
		return room.room_position if room != null else Vector2.INF

# 兼容只读派生属性：初始房锚点世界坐标（固定 Vector2.ZERO，重置后恢复 Vector2.INF）
var initial_room_coords: Vector2:
	get:
		var room := get_initial_room()
		return room.room_position if room != null else Vector2.INF

# 兼容只读派生属性：优先返回当前绑定准备/战斗房锚点，否则返回玩家当前房锚点
var current_room_coords: Vector2:
	get:
		if _preparation_room != null and get_room_by_id(_preparation_room.room_id) == _preparation_room:
			return _preparation_room.room_position
		if _battle_room_id >= 0:
			var br := get_room_by_id(_battle_room_id)
			if br != null:
				return br.room_position
		var pr := get_player_room()
		return pr.room_position if pr != null else Vector2.ZERO

var _room_id_by_cell: Dictionary = {}
var _discovered_room_ids: Dictionary = {}
var _initial_room_id: int = -1
var _active_blueprint: MapBlueprint = null
var _debug_warning_radius := 0.0
var _debug_trigger_radius := 0.0

var _pending_encounter_request: MapContracts.EncounterRequest = null
var _next_encounter_request_id: int = 0
var _active_encounter_request: MapContracts.EncounterRequest = null
var _preparation_transition_id: int = 0
var _preparation_room: RoomData = null
var _preparation_target: Node3D = null
var _preparation_instance_id: int = 0
var _preparation_request: MapContracts.EncounterRequest = null
var _battle_room_id: int = -1
var _battle_enemy_instance_id: int = 0

# 遭遇被拒/准备失败后的实例再触发闩锁：instance_id -> 敌人格心 XZ（玩家走出触发半径后解除）
var _encounter_retrigger_blocked: Dictionary = {}
var _warning_room_ids: Dictionary = {}
var _prev_sample_xz := Vector2.ZERO
var _prev_sample_room_id := -1
var _has_prev_sample := false

var _exploration_modal_active := false
var _modal_previous_mode: String = "explore"
var _modal_previous_mouse_mode: int = Input.MOUSE_MODE_CAPTURED
var _interaction_allowed := false
var _active_interaction_ref: WeakRef
var _active_loot_pickup: LootPickup


# 初始化信号监听并生成默认地图；不再监听门打开信号做遇敌或占用推算。
func _ready() -> void:
	set_physics_process(true)
	if is_instance_valid(room_set):
		if not room_set.extraction_requested.is_connected(_on_extraction_requested):
			room_set.extraction_requested.connect(_on_extraction_requested)
		if not room_set.workbench_requested.is_connected(_on_workbench_requested):
			room_set.workbench_requested.connect(_on_workbench_requested)
		if not room_set.medical_requested.is_connected(_on_medical_requested):
			room_set.medical_requested.connect(_on_medical_requested)
	if is_instance_valid(player_visual) and not player_visual.encounter_approach_finished.is_connected(_on_encounter_approach_finished):
		player_visual.encounter_approach_finished.connect(_on_encounter_approach_finished)
	if is_instance_valid(player_visual):
		player_visual.movement_resolved.connect(_on_movement_resolved)
	if not init_map(default_blueprint):
		return


# 每物理帧同步真实玩家网格占用，再在有效探索中执行距离触发与头顶预警更新。
func _physics_process(_delta: float) -> void:
	if mapdata.is_empty() or not is_instance_valid(player_visual) or not is_instance_valid(player_visual.player):
		return
	_update_player_occupancy()
	var player_pos := player_visual.player.global_position
	var current_xz := Vector2(player_pos.x, player_pos.z)
	if not _is_idle_exploration_active():
		_clear_all_warnings()
		_prev_sample_xz = current_xz
		_prev_sample_room_id = player_room_id
		_has_prev_sample = true
		return

	_update_retrigger_blocks()
	var triggered := _try_trigger_proximity_encounter()
	_prev_sample_xz = current_xz
	_prev_sample_room_id = player_room_id
	_has_prev_sample = true
	if triggered or current_state != WorldState.EXPLORE or _pending_encounter_request != null or _preparation_room != null:
		_clear_all_warnings()
		return
	_update_enemy_warnings()


# 按玩家真实位置的世界→格映射更新所在格与逻辑房；同房换格只发地图快照，跨逻辑房才发入房事实。
func _update_player_occupancy() -> void:
	if not is_instance_valid(player_visual) or not is_instance_valid(player_visual.player):
		return
	var cell := Grid.world_to_cell(player_visual.player.global_position)
	var room_id := int(_room_id_by_cell.get(cell, -1))
	if room_id >= 0:
		var rd := get_room_by_id(room_id)
		if rd == null or not rd.has_cell(cell):
			room_id = -1
	var old_room := player_room_id
	var old_cell := player_cell
	player_room_id = room_id
	player_cell = cell if room_id >= 0 else Grid.INVALID_CELL

	var room_changed := room_id != old_room
	if room_changed and room_id >= 0:
		_discovered_room_ids[room_id] = true
		logical_room_entered.emit(room_id, cell)
	if room_changed or old_cell != player_cell:
		expedition_map_updated.emit(get_expedition_map_snapshot())


# 从 RoomData.occupied_cells 重建派生缓存 _room_id_by_cell；发现重叠返回 false。
func _rebuild_cell_owner_cache() -> bool:
	_room_id_by_cell.clear()
	var rooms_val: Variant = mapdata.get("rooms")
	if not (rooms_val is Dictionary):
		return false
	for value: Variant in (rooms_val as Dictionary).values():
		if not (value is RoomData):
			return false
		var rd: RoomData = value
		for c in rd.get_occupied_cells():
			if _room_id_by_cell.has(c):
				return false
			_room_id_by_cell[c] = rd.room_id
	return true


# 输出仅含已发现逻辑房完整占格与玩家实际占用格的独立快照。
func get_expedition_map_snapshot() -> MapContracts.ExpeditionMapSnapshot:
	var snapshot_rooms: Array = []
	for room_id in get_explored_room_ids():
		var rd := get_room_by_id(room_id)
		if rd != null:
			snapshot_rooms.append(MapContracts.MapRoomSnapshot.new(
				room_id, rd.get_occupied_cells(), rd.anchor_cell, rd.room_type == RoomData.RoomType.INITIAL
			))
	var p_room := get_player_room()
	var p_cell := get_player_cell()
	var has_p := p_room != null and p_cell != Grid.INVALID_CELL
	var init_room := get_initial_room()
	return MapContracts.ExpeditionMapSnapshot.new(
		snapshot_rooms,
		p_cell,
		has_p,
		init_room.anchor_cell if init_room != null else Grid.INVALID_CELL,
		init_room != null,
		Grid.CELL_SIZE
	)


# 返回当前初始逻辑房 RoomData（无地图返回 null）。
func get_initial_room() -> RoomData:
	if _initial_room_id >= 0:
		var by_id := get_room_by_id(_initial_room_id)
		if by_id != null:
			return by_id
	var rooms_val: Variant = mapdata.get("rooms")
	if rooms_val is Dictionary:
		for value: Variant in (rooms_val as Dictionary).values():
			if value is RoomData and (value as RoomData).room_type == RoomData.RoomType.INITIAL:
				return value
	return null


# 返回当前全部逻辑房 RoomData 的独立排序数组（按 room_id 升序）。
func get_logical_rooms() -> Array[RoomData]:
	var result: Array[RoomData] = []
	var rooms_val: Variant = mapdata.get("rooms")
	if rooms_val is Dictionary:
		for value: Variant in (rooms_val as Dictionary).values():
			if value is RoomData:
				result.append(value)
	result.sort_custom(_sort_rooms_by_id)
	return result


# 按逻辑房 ID 查询当前地图中的 RoomData。
func get_room_by_id(room_id: int) -> RoomData:
	var rooms_val: Variant = mapdata.get("rooms")
	if not (rooms_val is Dictionary):
		return null
	var value: Variant = (rooms_val as Dictionary).get(room_id)
	return value if value is RoomData else null


# 通过任意占格查询所属逻辑房 ID（不属于地图返回 -1）。
func get_room_id_at_cell(cell: Vector2i) -> int:
	return int(_room_id_by_cell.get(cell, -1))


# 通过任意占格定位所属逻辑房 RoomData（不属于地图返回 null）。
func get_room_at_cell(cell: Vector2i) -> RoomData:
	return get_room_by_id(get_room_id_at_cell(cell))


# 查询玩家当前逻辑房（核对 player_cell 确属该房，不一致返回 null）。
func get_player_room() -> RoomData:
	if player_room_id < 0:
		return null
	var rd := get_room_by_id(player_room_id)
	if rd == null or not rd.has_cell(player_cell):
		return null
	return rd


# 返回玩家当前逻辑房 ID（无有效房间返回 -1）。
func get_player_room_id() -> int:
	return player_room_id if get_player_room() != null else -1


# 返回玩家当前实际占用网格坐标（不在地图房间格内返回 Grid.INVALID_CELL）。
func get_player_cell() -> Vector2i:
	return player_cell if get_player_room() != null else Grid.INVALID_CELL


# 返回已发现逻辑房 ID 的独立升序数组。
func get_explored_room_ids() -> Array[int]:
	var ids: Array[int] = []
	for key: Variant in _discovered_room_ids.keys():
		ids.append(int(key))
	ids.sort()
	return ids


# 返回当前绑定战斗的敌人实例 ID（无绑定返回 0）。
func get_active_battle_instance_id() -> int:
	return _battle_enemy_instance_id


# 返回当前待处理的遭遇请求引用（只读查看）。
func get_pending_encounter_request() -> MapContracts.EncounterRequest:
	return _pending_encounter_request


# 成对提交临时半径，暂停期间只刷新标识，恢复物理帧后再判定遭遇。
func set_debug_encounter_radii(warning: float, trigger: float) -> bool:
	if not OS.is_debug_build() or _active_blueprint == null or current_state != WorldState.EXPLORE:
		return false
	if not is_finite(warning) or not is_finite(trigger) or trigger < 0.1 or warning > 50.0 or warning < trigger:
		return false
	_debug_warning_radius = warning
	_debug_trigger_radius = trigger
	_update_enemy_warnings()
	return true


# 取消覆盖，恢复当前蓝图而不修改共享资源。
func reset_debug_encounter_radii() -> void:
	if _debug_trigger_radius > 0.0:
		_debug_warning_radius = 0.0
		_debug_trigger_radius = 0.0
		if is_inside_tree() and current_state == WorldState.EXPLORE:
			_update_enemy_warnings()


# 将当前半径和直线匀速估算打包，避免界面依赖玩家节点。
func get_debug_encounter_snapshot() -> Dictionary:
	if not OS.is_debug_build() or not is_instance_valid(player_visual) or not is_instance_valid(player_visual.player):
		return {}
	var player := player_visual.player
	var warning := get_encounter_warning_radius()
	var trigger := get_encounter_trigger_radius()
	var gap := warning - trigger
	return {
		"warning": warning, "trigger": trigger, "gap": gap,
		"walk": gap / player.walk_speed if player.walk_speed > 0.0 else -1.0,
		"sprint": gap / player.sprint_speed if player.sprint_speed > 0.0 else -1.0,
	}


# 触发、连续移动检测和重入保护共用当前半径。
func get_encounter_trigger_radius() -> float:
	if _debug_trigger_radius > 0.0:
		return _debug_trigger_radius
	if _active_blueprint != null:
		return _active_blueprint.encounter_trigger_radius
	if default_blueprint != null:
		return default_blueprint.encounter_trigger_radius
	return 7.5


# 返回当前生效蓝图的预警半径配置（未就绪返回蓝图默认 9.0）。
func get_encounter_warning_radius() -> float:
	if _debug_warning_radius > 0.0:
		return _debug_warning_radius
	if _active_blueprint != null:
		return _active_blueprint.encounter_warning_radius
	if default_blueprint != null:
		return default_blueprint.encounter_warning_radius
	return 9.0


# 地图叠层只挂起探索输入并收起预警，不改变 PlayerVisual 生命周期模式。
func begin_expedition_map() -> bool:
	if not can_interact_in_exploration() or not player_visual.suspend_exploration_input():
		return false
	_clear_all_warnings()
	update_extraction_interaction(false)
	return true


# 查询地图输入挂起是否仍属于有效空闲探索。
func is_expedition_map_valid() -> bool:
	return (
		current_state == WorldState.EXPLORE and _pending_encounter_request == null
		and _preparation_room == null and is_instance_valid(player_visual)
		and player_visual.current_mode == "explore" and player_visual.is_exploration_input_suspended()
	)


# 释放地图挂起；仅当地图仍有效且 restore_controls 为真时恢复控制。
func end_expedition_map(restore_controls: bool) -> void:
	if is_instance_valid(player_visual):
		player_visual.resume_exploration_input(restore_controls and is_expedition_map_valid())


# 当前是否允许普通探索 F 交互（无遭遇 pending、无准备、无模态且玩家激活）。
func can_interact_in_exploration() -> bool:
	return (
		current_state == WorldState.EXPLORE and _pending_encounter_request == null
		and _preparation_room == null and not _exploration_modal_active
		and is_instance_valid(player_visual) and is_instance_valid(player_visual.player)
		and player_visual.current_mode == "explore" and player_visual.player.is_active
	)


# 当前是否处于无冲突、无菜单/地图挂起的有效空闲探索（用于距离触发判定）。
func _is_idle_exploration_active() -> bool:
	return (
		current_state == WorldState.EXPLORE
		and _pending_encounter_request == null
		and _preparation_room == null
		and not _exploration_modal_active
		and is_instance_valid(player_visual) and is_instance_valid(player_visual.player)
		and player_visual.current_mode == "explore"
		and player_visual.player.is_active
		and not player_visual.is_exploration_input_suspended()
	)


# 打开探索模态并锁定玩家表现，UI 不直接访问 PlayerController。
func begin_exploration_modal() -> bool:
	if not can_interact_in_exploration():
		return false
	_modal_previous_mode = player_visual.current_mode
	_modal_previous_mouse_mode = Input.mouse_mode
	if not player_visual.change_mode("modal"):
		push_error("[WorldManager] 探索模态打开失败：玩家控制锁定失败。")
		return false
	_exploration_modal_active = true
	_clear_all_warnings()
	update_extraction_interaction(false)
	return true


# 查询模态是否仍处于无冲突 EXPLORE 阶段。
func is_exploration_modal_valid() -> bool:
	return (
		_exploration_modal_active and current_state == WorldState.EXPLORE
		and _pending_encounter_request == null and _preparation_room == null
		and is_instance_valid(player_visual) and player_visual.current_mode == "modal"
	)


# 关闭模态归属；仅在仍有效且 restore_controls 时恢复旧探索控制与鼠标。
func end_exploration_modal(restore_controls: bool) -> void:
	var may_restore := restore_controls and is_exploration_modal_valid()
	_exploration_modal_active = false
	if not may_restore:
		return
	if not player_visual.change_mode(_modal_previous_mode):
		push_error("[WorldManager] 探索模态关闭后无法恢复玩家控制。")
		return
	Input.mouse_mode = _modal_previous_mouse_mode


# 当前玩家所在 INITIAL 房拥有的撤离设施（不在初始房返回 null）。
func get_current_extraction_facility() -> Node3D:
	var room := get_player_room()
	if room == null or room.room_type != RoomData.RoomType.INITIAL or not is_instance_valid(room_set):
		return null
	return room_set.get_extraction_facility(room)


# 复核玩家当前确实位于目标 INITIAL 房、设施属于当前装配且在交互范围内。
func is_extraction_context_valid(room: RoomData, facility: Node3D) -> bool:
	return (
		can_interact_in_exploration() and room != null
		and room == get_player_room()
		and room.room_type == RoomData.RoomType.INITIAL
		and is_instance_valid(facility) and facility == get_current_extraction_facility()
		and facility.is_player_in_range(player_visual.player)
	)


# 检查储物箱属于当前初始升降梯且玩家在真实范围内。
func is_conversion_storage_in_range(storage: ConversionStorage) -> bool:
	if not is_instance_valid(storage) or not is_instance_valid(player_visual):
		return false
	var lift := get_current_extraction_facility()
	if not is_instance_valid(lift) or lift.conversion_storage != storage or storage.get_parent() != lift:
		return false
	return storage.is_player_in_range(player_visual.player)


# 保留撤离旧入口，统一进入 World 的目标仲裁。
func update_extraction_interaction(allowed: bool) -> void:
	update_interaction_targets(allowed)


# 门、设施和当前所在逻辑房可见掉落物共享唯一最近 F 目标（同距按节点路径稳定排序）。
func update_interaction_targets(allowed: bool) -> void:
	_interaction_allowed = allowed
	var facility := get_current_extraction_facility()
	if facility != null:
		facility.set_external_interaction_dispatch(true)
	if not allowed or not can_interact_in_exploration() or not is_instance_valid(room_set):
		_clear_interaction_target()
		return
	var player := player_visual.player
	var candidates: Array[Node3D] = []
	_update_loot_pickup_target(candidates)
	if is_instance_valid(door_set):
		for door in door_set.get_interaction_candidates(player):
			candidates.append(door)
	if facility != null and facility.is_player_in_range(player):
		candidates.append(facility)
	var storage := facility.conversion_storage as ConversionStorage if facility != null else null
	if is_conversion_storage_in_range(storage):
		candidates.append(storage)
	var data := get_player_room()
	var workbench := room_set.get_workbench_facility(data) if data != null else null
	if _is_workbench_location_valid(data, workbench):
		candidates.append(workbench)
	var medical := room_set.get_medical_facility(data) if data != null else null
	if is_medical_location_valid(data, medical):
		candidates.append(medical)
	var room := room_set.get_room_instance(data)
	if room != null and is_instance_valid(room.chest_root):
		for body in room.chest_root.get_children():
			if body is StaticBody3D and is_chest_location_valid(body):
				candidates.append(body)
	var selected: Node3D
	var distance := INF
	for target in candidates:
		var candidate_distance := target.global_position.distance_squared_to(player.global_position)
		if selected == null or candidate_distance < distance or (
			candidate_distance == distance and str(target.get_path()) < str(selected.get_path())
		):
			selected = target
			distance = candidate_distance
	var previous: Node3D = _active_interaction_ref.get_ref() if _active_interaction_ref != null else null
	if selected != null and previous == selected:
		return
	_clear_interaction_target()
	if selected != null:
		_active_interaction_ref = weakref(selected)
		if selected is LootPickup:
			_set_loot_pickup_target(selected)
		elif selected.has_method("configure_interaction"):
			selected.configure_interaction(player, true)


# 探索和模态共用同房、距离、视线检查，射线允许命中箱体自身。
func is_chest_location_valid(body: StaticBody3D, expected: RoomData.Chest = null) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion():
		return false
	var room := room_set.get_room_instance(get_player_room())
	var entry := room.get_chest_data(body) if room != null else null
	if entry == null or (expected != null and entry != expected):
		return false
	var player := player_visual.player
	var mount := body.get_node_or_null("InteractionMount") as Marker3D
	if mount == null or player.global_position.distance_squared_to(body.global_position) > chest_range * chest_range:
		return false
	var query := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP * 1.2, mount.global_position, 1, [player.get_rid()])
	var hit := _get_space_state().intersect_ray(query)
	return hit.is_empty() or hit.collider == body


# 只返回仍在有效范围内的当前目标。
func get_active_interaction_target() -> Node3D:
	var target: Node3D = _active_interaction_ref.get_ref() if _active_interaction_ref != null else null
	if not _interaction_allowed or not can_interact_in_exploration() or not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion():
		return null
	if target is LootPickup:
		return get_active_loot_pickup()
	if target is StaticBody3D:
		return target if is_chest_location_valid(target) else null
	if target is Door:
		return target if target.can_interact(player_visual.player) else null
	return target if target.is_player_in_range(player_visual.player) else null


# 切换目标或生命周期结束时立即撤掉旧设施提示与资格。
func _clear_interaction_target() -> void:
	var previous: Node3D = _active_interaction_ref.get_ref() if _active_interaction_ref != null else null
	_active_interaction_ref = null
	_set_loot_pickup_target(null)
	if is_instance_valid(previous) and not previous is LootPickup and previous.has_method("configure_interaction"):
		previous.configure_interaction(null, false)


# 探索按键只派发给按下前后均有效的同一最近目标。
func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.is_action_pressed("interact", true):
		return
	if not _interaction_allowed or not can_interact_in_exploration():
		return
	get_viewport().set_input_as_handled()
	if event.echo:
		return
	var shown := get_active_interaction_target()
	update_interaction_targets(_interaction_allowed)
	var target := get_active_interaction_target()
	if target != shown:
		_clear_interaction_target()
		return
	if target is Door:
		target.request_interaction(player_visual.player)
	elif target is ConversionStorage:
		if is_conversion_storage_in_range(target):
			conversion_storage_requested.emit(target)
	elif target is StaticBody3D:
		chest_requested.emit(target, room_set.get_room_instance(get_player_room()).get_chest_data(target))
	elif target != null:
		target.request_interaction()


# 将正式掉落点挂到所属逻辑房实例下（局部坐标相对房间锚定格）。
func place_loot_pickup(room: RoomData, request: Contracts.ExpeditionLootPlacementRequest) -> LootPickup:
	if room == null or not is_instance_valid(room_set) or get_room_by_id(room.room_id) != room:
		return null
	var room_instance := room_set.get_room_instance(room)
	if room_instance == null or not room_instance.is_assembled or not room_instance.is_inside_tree():
		return null
	if (
		request == null or request.loot == null or request.loot.content_id == &""
		or request.loot.quantity <= 0 or not _is_valid_loot_position(room_instance, request.local_position)
	):
		return null
	var pickup := LootPickupScene.instantiate() as LootPickup
	pickup.item_id = request.loot.content_id
	pickup.quantity = request.loot.quantity
	pickup.loot_view = request.loot
	pickup.position = request.local_position
	pickup.visual_texture = request.loot.icon
	room_instance.add_child(pickup)
	return pickup


# 在初始房一次摆放多个正式拾取点，任一项失败时撤下本批已摆节点。
func place_initial_room_loot(requests: Array) -> bool:
	var room := get_initial_room()
	if room == null or not is_instance_valid(room_set):
		return false
	var placed: Array[LootPickup] = []
	for raw_request in requests:
		var request := raw_request as Contracts.ExpeditionLootPlacementRequest
		if request == null:
			_remove_placed_loot(placed)
			return false
		var pickup := place_loot_pickup(room, request)
		if pickup == null:
			_remove_placed_loot(placed)
			return false
		placed.append(pickup)
	return true


# 只接受落在该逻辑房任一占格内容边界内的有限局部坐标。
func _is_valid_loot_position(room_instance: BattleRoom, local_position: Vector3) -> bool:
	return is_instance_valid(room_instance) and room_instance.is_local_position_in_room_cells(local_position)


# 回滚本批已加入场景树的节点。
func _remove_placed_loot(placed: Array[LootPickup]) -> void:
	for pickup in placed:
		if not is_instance_valid(pickup):
			continue
		var parent := pickup.get_parent()
		if parent != null:
			parent.remove_child(pickup)
		pickup.queue_free()


# 使用网格级物理占用返回玩家当前所在逻辑房实例（避免穿门拾取）。
func _get_occupied_pickup_room() -> BattleRoom:
	if not _interaction_allowed or not can_interact_in_exploration() or not is_instance_valid(room_set):
		return null
	var data := get_player_room()
	if data == null or get_player_cell() == Grid.INVALID_CELL:
		return null
	return room_set.get_room_instance(data)


# 收集当前逻辑房内可拾取物品供统一最近目标比较（最终由拾取自身 Area 范围过滤）。
func _update_loot_pickup_target(candidates: Array[Node3D]) -> void:
	var room := _get_occupied_pickup_room()
	if room == null:
		return
	for child in room.get_children():
		var pickup := child as LootPickup
		if pickup != null and pickup.is_player_in_range(player_visual.player):
			candidates.append(pickup)


# 绑定或解绑当前选中掉落物的交互与信号。
func _set_loot_pickup_target(pickup: LootPickup) -> void:
	if is_instance_valid(_active_loot_pickup) and _active_loot_pickup.is_inside_tree():
		_active_loot_pickup.configure_interaction(null, false)
	_active_loot_pickup = pickup
	if pickup != null:
		var handler := _on_loot_pickup_requested.bind(pickup)
		if not pickup.interaction_requested.is_connected(handler):
			pickup.interaction_requested.connect(handler)
		pickup.configure_interaction(player_visual.player, true)


# 复核当前选中掉落物、归属逻辑房与玩家范围。
func is_pickup_context_valid(pickup: LootPickup) -> bool:
	if not is_instance_valid(pickup) or pickup != _active_loot_pickup:
		return false
	var room := _get_occupied_pickup_room()
	return room != null and pickup.get_parent() == room and pickup.is_player_in_range(player_visual.player)


# 只返回有效选中的掉落物。
func get_active_loot_pickup() -> LootPickup:
	return _active_loot_pickup if is_pickup_context_valid(_active_loot_pickup) else null


# 将有效拾取意图上报给远征，不在 World 改库存。
func _on_loot_pickup_requested(pickup: LootPickup) -> void:
	if is_pickup_context_valid(pickup):
		loot_pickup_requested.emit(pickup)


# 工作台位置复核：玩家在当前逻辑房内、房间从未配置敌人、设施有效且在范围。
func _is_workbench_location_valid(room: RoomData, facility: Node3D) -> bool:
	if not can_interact_in_exploration() or room == null or room.room_type == RoomData.RoomType.INITIAL or room.get_configured_enemy_count() != 0:
		return false
	var instance := room_set.get_room_instance(room) if is_instance_valid(room_set) else null
	return (
		get_player_room() == room and get_player_cell() != Grid.INVALID_CELL
		and instance != null and is_instance_valid(facility) and not facility.is_queued_for_deletion()
		and facility.is_inside_tree() and room_set.get_workbench_facility(room) == facility
		and facility.is_player_in_range(player_visual.player)
	)


# 工作台请求上下文公开复核。
func is_workbench_context_valid(room: RoomData, facility: Node3D) -> bool:
	return get_active_interaction_target() == facility and _is_workbench_location_valid(room, facility)


# 工作台意图沿归属链中继。
func _on_workbench_requested(room: RoomData, facility: Node3D) -> void:
	if is_workbench_context_valid(room, facility):
		workbench_requested.emit(room, facility)


# 医疗设施位置与实例有效性复核（面板打开期间 F 目标清空后仍可调用，不强依赖交互目标引用）。
func is_medical_location_valid(room: RoomData, facility: Node3D) -> bool:
	if room == null or not is_instance_valid(facility) or facility.is_queued_for_deletion() or not facility.is_inside_tree():
		return false
	if not is_instance_valid(room_set) or not is_instance_valid(player_visual) or not is_instance_valid(player_visual.player):
		return false
	if current_state != WorldState.EXPLORE or _pending_encounter_request != null or _preparation_room != null:
		return false
	if get_room_by_id(room.room_id) != room or room.room_type != RoomData.RoomType.NORMAL:
		return false
	if room.get_cell_count() != 1 or room.get_configured_enemy_count() != 0 or not room.has_medical_facility:
		return false
	var instance := room_set.get_room_instance(room)
	if instance == null or not instance.is_assembled or instance.room_data != room or not instance.is_inside_tree():
		return false
	if room_set.get_medical_facility(room) != facility or get_player_room() != room or get_player_cell() == Grid.INVALID_CELL:
		return false
	var player := player_visual.player
	if not facility.is_player_in_range(player):
		return false
	# 物理重叠之外再用实时几何距离兜底，防止传送离开后的首帧物理重叠缓存滞后。
	var area := facility.get("interaction_area") as Area3D
	var radius := 1.5
	if is_instance_valid(area):
		var shape_node := area.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if shape_node != null and shape_node.shape is SphereShape3D:
			radius = (shape_node.shape as SphereShape3D).radius
	var fac_xz := Vector2(facility.global_position.x, facility.global_position.z)
	var player_xz := Vector2(player.global_position.x, player.global_position.z)
	return fac_xz.distance_to(player_xz) <= radius + 2.0 and is_finite(fac_xz.x) and is_finite(fac_xz.y)


# 医疗设施当前 F 交互上下文复核（要求确为当前选中目标且处于允许交互的探索态）。
func is_medical_context_valid(room: RoomData, facility: Node3D) -> bool:
	return (
		get_active_interaction_target() == facility
		and can_interact_in_exploration()
		and is_medical_location_valid(room, facility)
	)


# 查询指定逻辑房当前拥有的医疗设施实例（供提示文本与面板上下文核对）。
func get_medical_facility_for_room(room: RoomData) -> Node3D:
	if room == null or not is_instance_valid(room_set):
		return null
	return room_set.get_medical_facility(room)


# 已验证免费领取流程内，经 World 位置与实例复核后提交 RoomData 一次性已领取标记。
func mark_medical_supply_claimed(room: RoomData, facility: Node3D) -> bool:
	if not is_medical_location_valid(room, facility):
		return false
	return room.mark_medical_supply_claimed()


# 医疗意图沿房间归属链复核后上报远征协调器。
func _on_medical_requested(room: RoomData, facility: Node3D) -> void:
	if is_medical_context_valid(room, facility):
		medical_requested.emit(room, facility)


# 撤离设施意图经上下文复核后向上中继。
func _on_extraction_requested(room: RoomData, facility: Node3D) -> void:
	if is_extraction_context_valid(room, facility):
		extraction_requested.emit(room, facility)


# 显示撤离拒绝原因到当前初始房设施。
func show_extraction_status(message: String) -> void:
	var facility := get_current_extraction_facility()
	if facility != null:
		facility.show_status(message)


# 退出树时停用交互并清理表现预警。
func _exit_tree() -> void:
	_interaction_allowed = false
	_clear_interaction_target()
	_clear_all_warnings()


# 上报指定逻辑房内具体敌人实例的遭遇请求；复核全部触发条件，返回仅表示已发出通知并登记 pending。
func report_encounter(room_data: RoomData, enemy_instance_id: int) -> bool:
	if not _is_idle_exploration_active() or _pending_encounter_request != null:
		return false
	if room_data == null or get_room_by_id(room_data.room_id) != room_data or get_player_room() != room_data:
		return false
	var instance := room_data.get_enemy_instance(enemy_instance_id)
	if instance == null or not instance.is_available_for_encounter() or instance.enemy_id <= 0:
		return false
	if _encounter_retrigger_blocked.has(enemy_instance_id) or not is_instance_valid(player_visual.player):
		return false
	if not _is_player_distance_valid_for_instance(instance, player_visual.player.global_position):
		return false
	if not encounter_requested.has_connections():
		push_warning("[WorldManager] 遭遇请求没有消费者，保持探索状态。")
		return false

	_next_encounter_request_id += 1
	var request := MapContracts.EncounterRequest.new(
		_next_encounter_request_id, room_data.room_id, instance.instance_id, instance.enemy_id, instance.cell
	)
	_pending_encounter_request = request
	encounter_requested.emit(request)
	return true


# 由远征协调器结束当前匹配请求：拒绝时释放并加再触发闩锁，接受时进入绑定实例的战斗准备。
func resolve_encounter_request(request: MapContracts.EncounterRequest, should_prepare_battle: bool) -> bool:
	if _pending_encounter_request == null:
		push_warning("[WorldManager] 没有可结束的遭遇请求。")
		return false
	if request == null or request != _pending_encounter_request:
		push_error("[WorldManager] 遭遇请求身份不匹配，拒绝结束其他请求。")
		return false

	var matched := _pending_encounter_request
	_pending_encounter_request = null
	if not should_prepare_battle:
		_encounter_retrigger_blocked[matched.enemy_instance_id] = Grid.cell_to_world_xz(matched.cell)
		return true

	var room := get_room_by_id(matched.room_id)
	if room == null or not _is_enemy_encounter_still_valid(matched) or not room.try_engage_enemy(matched.enemy_instance_id):
		_abort_preparation_to_explore_with_context(room, matched.enemy_instance_id, matched, "接受遭遇时目标实例或房间上下文已失效")
		return false
	_active_encounter_request = matched
	if not enter_preparing_battle_mode(room, matched.enemy_instance_id):
		_abort_preparation_to_explore_with_context(room, matched.enemy_instance_id, matched, "进入 PREPARING_BATTLE 失败")
		return false
	return true


# 查询指定请求是否仍是当前唯一 pending 对象。
func is_encounter_pending(request: MapContracts.EncounterRequest) -> bool:
	return request != null and _pending_encounter_request == request


# 查询请求在 pending 状态下是否仍满足同房、存活实例、距离与 LOS 上下文。
func is_encounter_request_valid(request: MapContracts.EncounterRequest) -> bool:
	return is_encounter_pending(request) and _is_enemy_encounter_still_valid(request)


# 校验绑定实例的接近锚点与玩家战斗表现依赖均可启动。
func has_valid_encounter_approach(request: MapContracts.EncounterRequest) -> bool:
	if request == null or not is_instance_valid(room_set) or not is_instance_valid(player_visual):
		return false
	var room := get_room_by_id(request.room_id)
	if room == null:
		return false
	var target := room_set.get_encounter_approach_target(room, request.enemy_instance_id)
	return (
		player_visual.can_present_battle() and target != null
		and player_visual.can_start_encounter_approach(target)
	)


# 生成并装配地图；支持可选固定布局覆盖与固定种子；只有全部阶段成功后才进入 EXPLORE。
func init_map(blueprint: MapBlueprint = null, placement_override: Array = [], seed_value: int = 0) -> bool:
	_interaction_allowed = false
	_clear_interaction_target()
	_preparation_transition_id += 1
	_set_world_state(WorldState.INIT)
	mapdata = {}
	_clear_map_state()
	if is_instance_valid(room_set):
		room_set.clear_rooms()
	if is_instance_valid(door_set):
		door_set.clear_doors()
	print("[WorldManager] Map initialization started.")

	if not is_instance_valid(world_generator) or not is_instance_valid(room_set) or not is_instance_valid(door_set) or not is_instance_valid(player_visual):
		return _abort_map_initialization("缺少必需的生成器、RoomSet、DoorSet 或 PlayerVisualManager。")
	if not is_instance_valid(player_visual.player):
		return _abort_map_initialization("PlayerVisualManager 缺少真实玩家物理体。")

	var target_blueprint: MapBlueprint = blueprint
	if target_blueprint == null:
		target_blueprint = default_blueprint if default_blueprint != null else MapBlueprint.new()

	var generated: Dictionary = (
		world_generator.generate(target_blueprint, seed_value)
		if placement_override.is_empty()
		else world_generator.generate_from_layout(target_blueprint, placement_override, seed_value)
	)
	if not bool(generated.get("ok", false)) or str(generated.get("error", "")) != "":
		return _abort_map_initialization("地图数据生成失败：" + str(generated.get("error", "未知原因")))
	var verr := world_generator.validate_map_data(generated, target_blueprint, placement_override.is_empty())
	if verr != "":
		return _abort_map_initialization("地图数据装配前校验失败：" + verr)

	if not room_set.configure_entry_player(player_visual.player) or not room_set.build_rooms(generated):
		return _abort_map_initialization("逻辑房组装失败。")
	if not door_set.configure_interaction_player(player_visual.player) or not door_set.build_doors(generated):
		return _abort_map_initialization("门组装失败。")

	var workbench_rng := RandomNumberGenerator.new()
	workbench_rng.seed = int(generated.get("seed", 0)) ^ 0x5bd1e995
	if room_set.generate_workbench_facilities(1, workbench_rng) != 1:
		return _abort_map_initialization("工作台生成失败：本次远征必须有且仅有一个工作台。")

	# 医疗位置与免费补给使用独立派生随机流，不消耗工作台或其他系统随机数。
	var medical_rng := RandomNumberGenerator.new()
	medical_rng.seed = int(generated.get("seed", 0)) ^ 0x3c6ef372
	if room_set.generate_medical_facilities(1, medical_rng) != 1:
		return _abort_map_initialization("医疗设施生成失败：本次远征必须恰好有一个独立医疗设施。")
	var wb_rooms := room_set.get_workbench_rooms()
	var med_rooms := room_set.get_medical_rooms()
	if (
		wb_rooms.size() != 1 or med_rooms.size() != 1
		or wb_rooms[0] == med_rooms[0]
		or room_set.get_workbench_facility_count() != 1 or room_set.get_medical_facility_count() != 1
	):
		return _abort_map_initialization("工作台与医疗设施未分别落在不同有效房间。")
	var med_room: RoomData = med_rooms[0]
	var wb_room: RoomData = wb_rooms[0]
	if (
		med_room.room_type != RoomData.RoomType.NORMAL or med_room.get_cell_count() != 1 or med_room.get_configured_enemy_count() != 0
		or wb_room.room_type != RoomData.RoomType.NORMAL or wb_room.get_cell_count() != 1 or wb_room.get_configured_enemy_count() != 0
		or not med_room.is_medical_state_initialized() or not is_instance_valid(room_set.get_medical_facility(med_room))
	):
		return _abort_map_initialization("医疗或工作台安全房状态不合法。")

	if not room_set.generate_loot_chests(int(generated.seed)):
		return _abort_map_initialization("沿墙宝箱生成或装配失败。")
	mapdata = generated
	_active_blueprint = target_blueprint
	current_map_seed = int(generated.get("seed", 0))
	var initial_room := get_initial_room()
	if initial_room == null:
		return _abort_map_initialization("生成结果缺少 INITIAL 初始房。")
	_initial_room_id = initial_room.room_id
	if not _rebuild_cell_owner_cache():
		return _abort_map_initialization("派生格房索引缓存构建失败（存在重叠格）。")
	if not enter_explore_mode():
		return _abort_map_initialization("探索表现状态切换失败。")
	_update_player_occupancy()
	_stamina.restore_full()
	_publish_stamina()
	initial_room_assembled.emit()
	print("[WorldManager] Map initialization completed, entered EXPLORE.")
	return true


# 只消费来自正常探索的移动时间，模态、遇敌接近和战斗均不推进。
func _on_movement_resolved(delta: float, sprinting: bool, moved: bool) -> void:
	if _is_idle_exploration_active() and _stamina.advance(delta, sprinting, moved):
		_publish_stamina()


# 在下个物理帧之前同步起跑资格，界面只接收独立快照。
func _publish_stamina() -> void:
	player_visual.set_sprint_allowed(_stamina.can_sprint())
	exploration_stamina_changed.emit(get_stamina_snapshot())


# 为初次连接的界面提供当前状态。
func get_stamina_snapshot() -> Dictionary:
	var snapshot := _stamina.build_snapshot()
	snapshot.restart = _stamina.get_config().restart
	return snapshot


# 调试页展示参数与实测值来自同一份运行数据。
func get_debug_stamina() -> Dictionary:
	var snapshot := get_stamina_snapshot()
	snapshot.config = _stamina.get_config()
	return snapshot


# 启动加载预设时初始化满值，游玩中调整参数不自动补充体力。
func set_debug_stamina(config: Dictionary, startup: bool = false) -> bool:
	if not OS.is_debug_build() or not is_instance_valid(player_visual):
		return false
	if not startup and not _is_idle_exploration_active():
		return false
	var ok := _stamina.initialize(config) if startup else _stamina.apply_config(config)
	if ok:
		_publish_stamina()
	return ok


# 仅允许开发构建在空闲探索阶段回满。
func restore_debug_stamina() -> bool:
	if not OS.is_debug_build() or not _is_idle_exploration_active():
		return false
	_stamina.restore_full()
	_publish_stamina()
	return true


# 装配失败时撤下本次实例、清理状态并挂起玩家输入，保持明确 INIT。
func _abort_map_initialization(reason: String) -> bool:
	_preparation_transition_id += 1
	_interaction_allowed = false
	_clear_interaction_target()
	if is_instance_valid(room_set):
		room_set.clear_rooms()
		room_set.clear_all_warnings()
	if is_instance_valid(door_set):
		door_set.clear_doors()
	if is_instance_valid(player_visual):
		player_visual.suspend_after_world_initialization_failure()
	mapdata = {}
	_clear_map_state()
	_set_world_state(WorldState.INIT)
	push_error("[WorldManager] 地图初始化中止：" + reason)
	return false


# 清空地图相关的全部运行时缓存、占用、发现与遭遇绑定（要求 mapdata 已由调用方处理）。
func _clear_map_state() -> void:
	_clear_all_warnings()
	_room_id_by_cell.clear()
	_discovered_room_ids.clear()
	_initial_room_id = -1
	player_room_id = -1
	player_cell = Grid.INVALID_CELL
	current_map_seed = 0
	_active_blueprint = null
	_pending_encounter_request = null
	_active_encounter_request = null
	_preparation_room = null
	_preparation_target = null
	_preparation_instance_id = 0
	_preparation_request = null
	_battle_room_id = -1
	_battle_enemy_instance_id = 0
	_encounter_retrigger_blocked.clear()
	_warning_room_ids.clear()
	_has_prev_sample = false
	_prev_sample_xz = Vector2.ZERO
	_prev_sample_room_id = -1
	_exploration_modal_active = false
	expedition_map_updated.emit(get_expedition_map_snapshot())


# 进入探索模式并恢复玩家/视角表现。
func enter_explore_mode() -> bool:
	_preparation_transition_id += 1
	_preparation_room = null
	_preparation_target = null
	_preparation_instance_id = 0
	_preparation_request = null
	if not is_instance_valid(player_visual) or not player_visual.change_mode("explore"):
		push_error("[WorldManager] 无法进入 EXPLORE：PlayerVisualManager 不可用。")
		return false
	_set_world_state(WorldState.EXPLORE)
	print("[WorldManager] 进入探索模式")
	return true


# 为已锁定的具体敌人实例进入准备模式：优先碰撞安全且不出逻辑房的接近，否则原地转身面向敌人。
func enter_preparing_battle_mode(target_room: RoomData, enemy_instance_id: int) -> bool:
	if current_state != WorldState.EXPLORE:
		push_error("[WorldManager] 仅能从 EXPLORE 进入 PREPARING_BATTLE。")
		return false
	if target_room == null or get_room_by_id(target_room.room_id) != target_room or get_player_room() != target_room:
		push_error("[WorldManager] 准备战斗的目标不是玩家当前所在逻辑房。")
		return false
	var instance := target_room.get_enemy_instance(enemy_instance_id)
	if instance == null or not instance.is_alive() or instance.get_state() != EnemyInstanceData.State.ENGAGED:
		push_error("[WorldManager] 准备战斗的目标敌人实例未锁定或已失效。")
		return false
	if not is_instance_valid(room_set) or not is_instance_valid(player_visual) or not player_visual.can_present_battle():
		push_error("[WorldManager] 准备战斗前缺少 RoomSet 或有效玩家表现依赖。")
		return false
	var approach_target := room_set.get_encounter_approach_target(target_room, enemy_instance_id)
	if approach_target == null:
		push_error("[WorldManager] 缺少绑定敌人实例的接近目标。")
		return false

	var allow_movement := _is_approach_path_clear(
		player_visual.player.global_position, approach_target.global_position, target_room
	)
	if not player_visual.change_mode("preparing_battle"):
		push_error("[WorldManager] 无法切换到战斗准备表现状态。")
		return false
	if not player_visual.can_start_encounter_approach(approach_target):
		push_error("[WorldManager] 玩家接近运镜依赖无效。")
		return false

	_preparation_transition_id += 1
	var transition_id := _preparation_transition_id
	_preparation_room = target_room
	_preparation_target = approach_target
	_preparation_instance_id = enemy_instance_id
	_preparation_request = _active_encounter_request
	if not player_visual.start_encounter_approach(approach_target, transition_id, allow_movement):
		_preparation_room = null
		_preparation_target = null
		_preparation_instance_id = 0
		_preparation_request = null
		player_visual.change_mode("explore")
		push_error("[WorldManager] 遇敌接近运镜启动失败。")
		return false
	_set_world_state(WorldState.PREPARING_BATTLE)
	print("[WorldManager] 进入战斗准备，实例 %d，位移接近=%s" % [enemy_instance_id, str(allow_movement)])
	return true


# 核对运镜完成身份与目标实例后进入正式 BATTLE 并绑定本场实例上下文。
func enter_battle_mode(transition_id: int = -1, target_room: RoomData = null, enemy_instance_id: int = 0) -> bool:
	if current_state != WorldState.PREPARING_BATTLE:
		push_error("[WorldManager] 仅能从 PREPARING_BATTLE 进入 BATTLE。")
		return false
	if (
		transition_id != _preparation_transition_id or target_room != _preparation_room
		or enemy_instance_id != _preparation_instance_id or enemy_instance_id <= 0
	):
		push_warning("[WorldManager] 已忽略失效的战斗准备回调。")
		return false
	if target_room == null or get_room_by_id(target_room.room_id) != target_room or get_player_room() != target_room:
		push_error("[WorldManager] 战斗准备完成时玩家不在目标逻辑房内。")
		return false
	var instance := target_room.get_enemy_instance(enemy_instance_id)
	if instance == null or not instance.is_alive():
		push_error("[WorldManager] 战斗准备完成时目标敌人已失效。")
		return false
	var current_target := room_set.get_encounter_approach_target(target_room, enemy_instance_id) if is_instance_valid(room_set) else null
	if not is_instance_valid(_preparation_target) or current_target != _preparation_target:
		push_error("[WorldManager] 战斗准备完成时敌人接近目标已失效。")
		return false
	if not is_instance_valid(player_visual) or not player_visual.change_mode("battle"):
		push_error("[WorldManager] 无法切换到战斗表现状态。")
		return false

	_battle_room_id = target_room.room_id
	_battle_enemy_instance_id = enemy_instance_id
	_preparation_room = null
	_preparation_target = null
	_preparation_instance_id = 0
	_preparation_request = null
	_set_world_state(WorldState.BATTLE)
	print("[WorldManager] 镜头就绪，进入正式战斗，绑定实例 %d" % _battle_enemy_instance_id)
	return true


# 只接纳当前准备 transition_id 的回调：成功进 BATTLE，失败走安全中止恢复 EXPLORE。
func _on_encounter_approach_finished(transition_id: int, succeeded: bool) -> void:
	if current_state != WorldState.PREPARING_BATTLE:
		push_warning("[WorldManager] 已忽略非准备状态的遇敌运镜回调。")
		return
	if transition_id != _preparation_transition_id or _preparation_room == null or _preparation_instance_id <= 0:
		push_warning("[WorldManager] 已忽略失效的遇敌运镜回调。")
		return
	var target_room := _preparation_room
	var instance_id := _preparation_instance_id
	if succeeded and enter_battle_mode(transition_id, target_room, instance_id):
		return
	_abort_preparation_to_explore_with_context(
		target_room, instance_id,
		_preparation_request if _preparation_request != null else _active_encounter_request,
		"接近运镜未成功完成或战斗进入校验失败"
	)


# 准备阶段统一安全出口：回滚敌人 ALIVE、先通知父协调器中止未开放 Battle，再恢复探索或安全停机。
func _abort_preparation_to_explore_with_context(
	room: RoomData, instance_id: int, request: MapContracts.EncounterRequest, reason: String
) -> void:
	push_warning("[WorldManager] 战斗准备中止：" + reason)
	_preparation_room = null
	_preparation_target = null
	_preparation_instance_id = 0
	_preparation_request = null
	_preparation_transition_id += 1
	_active_encounter_request = null
	_pending_encounter_request = null
	_battle_room_id = -1
	_battle_enemy_instance_id = 0

	if room != null and instance_id > 0:
		room.release_enemy_engagement(instance_id)
		var target_xz := Grid.cell_to_world_xz(room.get_enemy_instance(instance_id).cell) if room.get_enemy_instance(instance_id) != null else Vector2.ZERO
		_encounter_retrigger_blocked[instance_id] = target_xz
	_clear_all_warnings()

	if request != null and request.is_valid() and encounter_preparation_failed.has_connections():
		encounter_preparation_failed.emit(request)

	if not enter_explore_mode():
		if is_instance_valid(player_visual):
			player_visual.suspend_after_world_initialization_failure()
		_set_world_state(WorldState.INIT)
		push_error("[WorldManager] 准备失败后无法恢复探索表现，已挂起输入并进入安全 INIT。")


# 统一更新世界状态：离开探索立即关闭交互并收起全部预警，再广播状态变化。
func _set_world_state(next_state: WorldState) -> void:
	if current_state == next_state:
		return
	var previous_state := current_state
	current_state = next_state
	if next_state != WorldState.EXPLORE:
		update_extraction_interaction(false)
		_clear_all_warnings()
	world_state_changed.emit(previous_state, current_state)


# 胜利确认后只清除本场绑定的敌人实例（模型 DEAD + 移除其实例视图），恢复探索；幂等可重试。
func finish_battle() -> bool:
	if _battle_room_id < 0 or _battle_enemy_instance_id <= 0 or not is_instance_valid(room_set):
		push_error("[WorldManager] 无法结束战斗：缺少绑定的房间或敌人实例上下文。")
		return false
	var room_data := get_room_by_id(_battle_room_id)
	var instance := room_data.get_enemy_instance(_battle_enemy_instance_id) if room_data != null else null
	var room_instance: BattleRoom = room_set.get_room_instance(room_data) if room_data != null else null
	if room_data == null or instance == null or room_instance == null:
		push_error("[WorldManager] 无法结束战斗：绑定房间或实例记录已失效。")
		return false
	if not room_data.mark_enemy_defeated(_battle_enemy_instance_id):
		push_error("[WorldManager] 无法将目标实例标记为胜利死亡。")
		return false
	if not room_instance.remove_enemy_instance_view(_battle_enemy_instance_id):
		push_error("[WorldManager] 移除目标敌人实例视图失败。")
		return false

	_battle_room_id = -1
	_battle_enemy_instance_id = 0
	_active_encounter_request = null
	_encounter_retrigger_blocked.clear()
	cancel_combat_feedback()
	if not enter_explore_mode():
		return false
	print("[WorldManager] 目标敌人实例已清除，恢复探索。")
	return true


# 将已执行的敌方攻击交给本场绑定实例的模型表现节点。
func show_enemy_attack_feedback(source_id: String, on_completed: Callable = Callable()) -> bool:
	var visual := _get_bound_battle_visual(source_id)
	if visual != null and is_instance_valid(player_visual) and is_instance_valid(player_visual.player):
		return visual.play_attack_lunge(player_visual.player.global_position, on_completed)
	return false


# 只在已建立战斗视角时播放第一人称攻击。
func show_player_attack_feedback(execution_id: int, wait_recovery: bool, completion: Callable) -> bool:
	if current_state != WorldState.BATTLE or not is_instance_valid(player_visual):
		return false
	return player_visual.show_attack_feedback(execution_id, wait_recovery, completion)


# 新牌确认后立即让出右手表现。
func interrupt_attack_recovery() -> void:
	if is_instance_valid(player_visual):
		player_visual.interrupt_attack_recovery()


# 敌人扣血或调试免伤接触时，调用本场绑定实例的受击接口。
func show_enemy_hit_feedback(target_id: String, on_completed: Callable = Callable()) -> bool:
	var visual := _get_bound_battle_visual(target_id)
	if visual != null:
		return visual.play_hit_reaction(on_completed)
	return false


# 玩家受伤表现由 PlayerVisualManager 持有。
func show_player_damage_feedback(on_completed: Callable = Callable()) -> bool:
	if is_instance_valid(player_visual) and current_state == WorldState.BATTLE:
		return player_visual.show_damage_feedback(on_completed)
	return false


# 取消绑定房间敌人与玩家在途的战斗占位效果，不修改战斗实体。
func cancel_combat_feedback() -> void:
	if is_instance_valid(player_visual):
		player_visual.cancel_attack_feedback()
		player_visual.cancel_damage_feedback()
	if not is_instance_valid(room_set):
		return
	var room_data := get_room_by_id(_battle_room_id) if _battle_room_id >= 0 else null
	if room_data == null:
		return
	var room_instance := room_set.get_room_instance(room_data)
	if room_instance == null:
		return
	for instance in room_data.get_enemy_instances():
		var visual := room_instance.get_enemy_visual(instance.instance_id)
		if visual != null:
			visual.cancel_feedback()


# 只解析当前 BATTLE 绑定实例的视觉，并用模板 ID 字符串做一致性核对。
func _get_bound_battle_visual(entity_signal_id: String) -> EnemyVisual:
	if current_state != WorldState.BATTLE or not is_instance_valid(room_set):
		return null
	if _battle_room_id < 0 or _battle_enemy_instance_id <= 0:
		return null
	var room_data := get_room_by_id(_battle_room_id)
	if room_data == null:
		return null
	var instance := room_data.get_enemy_instance(_battle_enemy_instance_id)
	if instance == null or not instance.is_alive():
		return null
	if entity_signal_id != "enemy_%d" % instance.enemy_id:
		return null
	var room_instance := room_set.get_room_instance(room_data)
	return room_instance.get_enemy_visual(_battle_enemy_instance_id) if room_instance != null else null


# 释放触发再触发闩锁：当玩家距该实例格心 XZ 超出当前触发半径时解除。
func _update_retrigger_blocks() -> void:
	if _encounter_retrigger_blocked.is_empty() or not is_instance_valid(player_visual) or not is_instance_valid(player_visual.player):
		return
	var p := player_visual.player.global_position
	var p_xz := Vector2(p.x, p.z)
	var trigger_r := get_encounter_trigger_radius()
	var release_ids: Array = []
	for key: Variant in _encounter_retrigger_blocked.keys():
		var center: Vector2 = _encounter_retrigger_blocked[key]
		if p_xz.distance_to(center) > trigger_r:
			release_ids.append(key)
	for key: Variant in release_ids:
		_encounter_retrigger_blocked.erase(key)


# 在当前玩家逻辑房内收集有效存活候选并选唯一一名上报；只接受一个请求。
func _try_trigger_proximity_encounter() -> bool:
	var room := get_player_room()
	if room == null or not is_instance_valid(player_visual) or not is_instance_valid(player_visual.player):
		return false
	var player_pos := player_visual.player.global_position
	var p_xz := Vector2(player_pos.x, player_pos.z)
	var candidates: Array = []
	for instance in room.get_enemy_instances():
		if not instance.is_available_for_encounter() or _encounter_retrigger_blocked.has(instance.instance_id) or instance.enemy_id <= 0:
			continue
		var enemy_xz := Grid.cell_to_world_xz(instance.cell)
		var d_now := p_xz.distance_to(enemy_xz)
		if not _is_player_distance_valid_for_instance(instance, player_pos):
			continue
		candidates.append({"instance": instance, "distance": d_now})
	var best := _select_encounter_candidate(candidates)
	if best == null:
		return false
	return report_encounter(room, best.instance_id)


# 纯候选选择：最近优先，等距（1e-4 容差）按 (cell.y, cell.x) 再按 instance_id 稳定排序；不修改输入数组。
func _select_encounter_candidate(candidates: Array) -> EnemyInstanceData:
	if candidates.is_empty():
		return null
	var sorted_list := candidates.duplicate()
	sorted_list.sort_custom(_compare_encounter_candidates)
	var first: Dictionary = sorted_list[0]
	return first["instance"] as EnemyInstanceData


# 比较候选优先级（供 sort_custom 使用）。
static func _compare_encounter_candidates(a: Dictionary, b: Dictionary) -> bool:
	var da := float(a["distance"])
	var db := float(b["distance"])
	if absf(da - db) > 0.0001:
		return da < db
	var ia: EnemyInstanceData = a["instance"]
	var ib: EnemyInstanceData = b["instance"]
	if ia.cell.y != ib.cell.y:
		return ia.cell.y < ib.cell.y
	if ia.cell.x != ib.cell.x:
		return ia.cell.x < ib.cell.x
	return ia.instance_id < ib.instance_id


# 距离触发判定：当前点 XZ 距离或满足同房/LOS 条件的跨帧线段距离 <= trigger_radius。
func _is_player_distance_valid_for_instance(instance: EnemyInstanceData, player_pos: Vector3) -> bool:
	if instance == null:
		return false
	var trigger_r := get_encounter_trigger_radius()
	var cur_xz := Vector2(player_pos.x, player_pos.z)
	var enemy_xz := Grid.cell_to_world_xz(instance.cell)
	if cur_xz.distance_to(enemy_xz) <= trigger_r:
		return _enemy_los_clear(cur_xz, enemy_xz)
	# 跨帧线段扫掠仅在同房连续采样的前提下启用，防止传送或跨墙线段误触发。
	if (
		_has_prev_sample and player_room_id >= 0 and instance.room_id == player_room_id
		and _prev_sample_room_id == player_room_id
	):
		var closest := _closest_point_on_segment(enemy_xz, _prev_sample_xz, cur_xz)
		if closest.distance_to(enemy_xz) <= trigger_r and _enemy_los_clear(closest, enemy_xz):
			return true
	return false


# 未带 pending 上下文检查的遭遇持续有效性（供 pending 复核与 resolve 前复核共用）。
func _is_enemy_encounter_still_valid(request: MapContracts.EncounterRequest) -> bool:
	if request == null or not request.is_valid() or current_state != WorldState.EXPLORE or _exploration_modal_active:
		return false
	if not is_instance_valid(player_visual) or not is_instance_valid(player_visual.player) or player_visual.current_mode != "explore":
		return false
	var room := get_room_by_id(request.room_id)
	if room == null or get_player_room() != room or get_player_cell() == Grid.INVALID_CELL:
		return false
	var instance := room.get_enemy_instance(request.enemy_instance_id)
	if instance == null or not instance.is_available_for_encounter():
		return false
	if instance.enemy_id != request.enemy_id or instance.cell != request.cell or instance.room_id != request.room_id:
		return false
	return _is_player_distance_valid_for_instance(instance, player_visual.player.global_position)


# 点 P 到线段 [A, B] 的最近点（XZ 平面纯几何）。
func _closest_point_on_segment(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	var denom := ab.length_squared()
	if denom < 0.00000001:
		return a
	var t := clampf((p - a).dot(ab) / denom, 0.0, 1.0)
	return a + ab * t


# 获取当前 3D 物理空间查询接口。
func _get_space_state() -> PhysicsDirectSpaceState3D:
	if is_instance_valid(player_visual):
		return player_visual.get_world_3d().direct_space_state
	return null


# 物理环境射线检查：只碰碰撞体层 1，不碰 Area3D（避免门 InteractionArea 阻挡），排除玩家自身。
func _ray_clear_between(a: Vector3, b: Vector3) -> bool:
	var space := _get_space_state()
	if space == null:
		return false
	var query := PhysicsRayQueryParameters3D.create(a, b, 1)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var excluded: Array[RID] = []
	if is_instance_valid(player_visual) and is_instance_valid(player_visual.player):
		excluded.append(player_visual.player.get_rid())
	query.exclude = excluded
	var result := space.intersect_ray(query)
	return result.is_empty()


# 触发用水平 LOS：两点胸部高度 y=1.2 的连线不被墙或关闭门扇遮挡。
func _enemy_los_clear(from_xz: Vector2, to_xz: Vector2) -> bool:
	return _ray_clear_between(Vector3(from_xz.x, 1.2, from_xz.y), Vector3(to_xz.x, 1.2, to_xz.y))


# 判断从当前位置到目标敌人的直线接近（停在 stop_distance 处）是否需要且能安全位移。
func _is_approach_path_clear(player_pos: Vector3, target_pos: Vector3, room_data: RoomData) -> bool:
	if room_data == null or not is_instance_valid(player_visual) or not is_instance_valid(player_visual.player):
		return false
	var stop_dist: float = float(player_visual.approach_stop_distance)
	var p_xz := Vector2(player_pos.x, player_pos.z)
	var t_xz := Vector2(target_pos.x, target_pos.z)
	var offset := t_xz - p_xz
	var dist := offset.length()
	if dist <= stop_dist + 0.05 or dist < 0.0001:
		return false
	var move_dir := offset / dist
	var end_xz := p_xz + move_dir * (dist - stop_dist)

	# 线段采样点必须全部落在目标逻辑房占格内，防止 L/S/Z 凹角抄近路出房。
	var travel := dist - stop_dist
	var sample_count := maxi(1, ceili(travel / 1.0))
	for i in sample_count + 1:
		var p := p_xz.lerp(end_xz, float(i) / float(sample_count))
		var cell := Grid.world_to_cell(Vector3(p.x, 0.0, p.y))
		if not room_data.has_cell(cell):
			return false

	var shape_node := player_visual.player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	var space := _get_space_state()
	if shape_node == null or shape_node.shape == null or space == null:
		return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape_node.shape
	query.transform = shape_node.global_transform
	query.motion = Vector3(end_xz.x - p_xz.x, 0.0, end_xz.y - p_xz.y)
	query.collision_mask = 1
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var excluded: Array[RID] = [player_visual.player.get_rid()]
	query.exclude = excluded
	var fractions := space.cast_motion(query)
	if fractions.is_empty() or fractions[0] < 0.999:
		return false
	return true


# 预警显示允许条件：仅在未挂起的活跃探索中显示。
func _warnings_allowed() -> bool:
	return (
		current_state == WorldState.EXPLORE
		and is_instance_valid(player_visual) and is_instance_valid(player_visual.player)
		and player_visual.current_mode == "explore"
		and player_visual.player.is_active
		and not player_visual.is_exploration_input_suspended()
		and not _exploration_modal_active
	)


# 计算每个可见存活敌人的独立预警强度并交给所属 BattleRoom 应用，收起其余旧预警房间。
func _update_enemy_warnings() -> void:
	if not _warnings_allowed() or not is_instance_valid(room_set):
		_clear_all_warnings()
		return
	var cam: Camera3D = player_visual.player_camera
	if not is_instance_valid(cam):
		_clear_all_warnings()
		return
	var p := player_visual.player.global_position
	var warning_r := get_encounter_warning_radius()
	var trigger_r := get_encounter_trigger_radius()
	var span := maxf(warning_r - trigger_r, 0.01)
	var max_d_sq := warning_r * warning_r
	var cam_pos := cam.global_position
	var levels_by_room := {}
	var next_warning_rooms := {}
	var rooms_dict: Dictionary = mapdata.get("rooms", {})

	for rd_value: Variant in rooms_dict.values():
		var rd: RoomData = rd_value
		for instance in rd.get_enemy_instances():
			# 只给 ALIVE 且未进入交战的实例显示探索预警
			if instance.get_state() != EnemyInstanceData.State.ALIVE:
				continue
			var enemy_xz := Grid.cell_to_world_xz(instance.cell)
			var dx := p.x - enemy_xz.x
			var dz := p.z - enemy_xz.y
			var d_sq := dx * dx + dz * dz
			if d_sq > max_d_sq:
				continue
			var label_world := Vector3(enemy_xz.x, BattleRoom.WARNING_LABEL_LOCAL_Y, enemy_xz.y)
			# 相机到头顶标签的视线不被墙或关闭门遮挡；渲染层另有深度测试兜底
			if not _ray_clear_between(cam_pos, label_world):
				continue
			var d := sqrt(d_sq)
			var t := 1.0 if warning_r == trigger_r else clampf((warning_r - d) / span, 0.0, 1.0)
			var room_id := rd.room_id
			if not levels_by_room.has(room_id):
				levels_by_room[room_id] = {}
			(levels_by_room[room_id] as Dictionary)[instance.instance_id] = t
			next_warning_rooms[room_id] = true

	var apply_ids := {}
	for key: Variant in _warning_room_ids.keys():
		apply_ids[int(key)] = true
	for key: Variant in next_warning_rooms.keys():
		apply_ids[int(key)] = true
	for key: Variant in apply_ids.keys():
		var room_id := int(key)
		var rd := get_room_by_id(room_id)
		var room_instance := room_set.get_room_instance(rd) if rd != null else null
		if room_instance != null:
			room_instance.apply_warning_levels(levels_by_room.get(room_id, {}))
	_warning_room_ids = next_warning_rooms


# 立即收起上一帧所有显示过预警的房间标签并清空跟踪集合。
func _clear_all_warnings() -> void:
	if _warning_room_ids.is_empty():
		return
	var ids: Array = _warning_room_ids.keys()
	_warning_room_ids.clear()
	if not is_instance_valid(room_set):
		return
	for key: Variant in ids:
		var rd := get_room_by_id(int(key))
		var room_instance := room_set.get_room_instance(rd) if rd != null else null
		if room_instance != null:
			room_instance.apply_warning_levels({})


# 按 room_id 排序逻辑房数组。
static func _sort_rooms_by_id(a: RoomData, b: RoomData) -> bool:
	return a.room_id < b.room_id


# 开发设置仅作用于手动移动，拒绝无效或越界的速度对。
func set_debug_movement_speeds(walk: float, sprint: float) -> bool:
	if not OS.is_debug_build() or not is_instance_valid(player_visual):
		return false
	if not (walk >= 0.5 and walk <= 10.0 and sprint >= 0.5 and sprint <= 20.0):
		return false
	return player_visual.set_debug_movement_speeds(walk, sprint)


# 返回独立快照，不暴露控制器。
func get_debug_movement_speeds() -> Dictionary:
	if not OS.is_debug_build() or not is_instance_valid(player_visual):
		return {}
	return player_visual.get_debug_movement_speeds()
