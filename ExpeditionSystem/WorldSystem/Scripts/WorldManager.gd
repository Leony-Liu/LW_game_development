## 管理地图、房间与探索交互，并向远征协调器上报遇敌和交互意图。
## 不直接启动战斗，也不组装玩家或牌组数据。
class_name WorldManager
extends Node

const LootPickup = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd")
const LootPickupScene = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Prefab/LootPickup.tscn")
const ConversionStorage = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/ConversionStorageFacility.gd")
const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")

signal encounter_requested(room_data: RoomData, enemy_id: int)
signal world_state_changed(previous_state: int, current_state: int)
signal extraction_requested(room_data: RoomData, facility: Node3D)
signal workbench_requested(room_data: RoomData, facility: Node3D)
signal loot_pickup_requested(pickup: LootPickup)
signal conversion_storage_requested(facility: ConversionStorage)
signal expedition_map_updated(snapshot: Dictionary)
signal initial_room_assembled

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
var current_room_coords: Vector2 = Vector2.ZERO
var explored_room_coords: Array[Vector2] = []
var player_room_coords: Vector2 = Vector2.INF
var initial_room_coords: Vector2 = Vector2.INF
var _pending_encounter_room: RoomData = null
var _preparation_transition_id: int = 0
var _preparation_room: RoomData = null
var _preparation_target: Node3D = null
var _presented_extraction_facility: Node3D = null
var _exploration_modal_active := false
var _modal_previous_mode: String = "explore"
var _modal_previous_mouse_mode: int = Input.MOUSE_MODE_CAPTURED
var _interaction_allowed := false
var _active_interaction_ref: WeakRef
var _active_loot_pickup: LootPickup


# 初始化门事件监听并生成默认地图。
func _ready() -> void:
	if room_set:
		room_set.extraction_requested.connect(_on_extraction_requested)
		room_set.workbench_requested.connect(_on_workbench_requested)
		room_set.player_entered_room.connect(register_player_entered_room)
	# 监听 DoorSet 的开门中继信号
	if door_set:
		door_set.door_opened_relay.connect(_on_door_opened)
	if player_visual and not player_visual.encounter_approach_finished.is_connected(
		_on_encounter_approach_finished
	):
		player_visual.encounter_approach_finished.connect(_on_encounter_approach_finished)

	# 启动时执行初始化生成，失败时保持 INIT。
	if not init_map(default_blueprint):
		return

# 只登记当前真实触发器确认的入室，不改开门/遇敌使用的 current_room_coords。
func register_player_entered_room(room_coords: Vector2) -> bool:
	var room_data: RoomData = mapdata.get("rooms", {}).get(room_coords)
	if room_data == null or not is_instance_valid(room_set):
		return false
	var room := room_set.get_room_instance(room_data)
	if room == null or not room.is_player_inside_entry():
		return false
	var changed := player_room_coords != room_coords or room_coords not in explored_room_coords
	player_room_coords = room_coords
	if room_coords not in explored_room_coords:
		explored_room_coords.append(room_coords)
	if changed:
		expedition_map_updated.emit(get_expedition_map_snapshot())
	return true

# 输出发现坐标副本，绘制层永远收不到未发现房间列表。
func get_expedition_map_snapshot() -> Dictionary:
	return {
		"explored_room_coords": explored_room_coords.duplicate(),
		"player_room_coords": player_room_coords,
		"initial_room_coords": initial_room_coords,
		"room_spacing": WorldGenerator.ROOM_SIZE,
	}

# 重建或失败时清空本次远征状态，并通知显示层撤下旧地图。
func _reset_exploration_map() -> void:
	explored_room_coords.clear()
	player_room_coords = Vector2.INF
	initial_room_coords = Vector2.INF
	expedition_map_updated.emit(get_expedition_map_snapshot())

# 等物理系统同步后检查真实初始占用；旧地图的延迟任务直接失效。
func _check_initial_room_occupancy(initial_room: RoomData) -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if mapdata.get("rooms", {}).get(initial_room.room_position) == initial_room and is_instance_valid(room_set):
		room_set.refresh_player_room_occupancy()

# 地图叠层只挂起探索输入，不改变 PlayerVisual 的生命周期模式。
func begin_expedition_map() -> bool:
	if not can_interact_in_exploration() or not player_visual.suspend_exploration_input():
		return false
	update_extraction_interaction(false)
	return true

# 独立于牌组模态查询地图输入锁是否仍属于有效探索。
func is_expedition_map_valid() -> bool:
	return (
		current_state == WorldState.EXPLORE and _pending_encounter_room == null
		and _preparation_room == null and is_instance_valid(player_visual)
		and player_visual.current_mode == "explore" and player_visual.is_exploration_input_suspended()
	)

# World 已离开探索时只释放挂起标志，由新模式持有最终控制状态。
func end_expedition_map(restore_controls: bool) -> void:
	if is_instance_valid(player_visual):
		player_visual.resume_exploration_input(restore_controls and is_expedition_map_valid())


# 只允许没有待处理遭遇或运镜的真实探索交互。
func can_interact_in_exploration() -> bool:
	return (
		current_state == WorldState.EXPLORE and _pending_encounter_room == null
		and _preparation_room == null and not _exploration_modal_active
		and is_instance_valid(player_visual) and is_instance_valid(player_visual.player)
		and player_visual.current_mode == "explore" and player_visual.player.is_active
	)

# 由 World 锁住玩家表现，UI 不直接访问 PlayerController。
func begin_exploration_modal() -> bool:
	if not can_interact_in_exploration():
		return false
	_modal_previous_mode = player_visual.current_mode
	_modal_previous_mouse_mode = Input.mouse_mode
	if not player_visual.change_mode("modal"):
		push_error("[WorldManager] 探索模态未打开：玩家控制锁定失败。")
		return false
	_exploration_modal_active = true
	update_extraction_interaction(false)
	return true

# 仅查询本次模态仍处于无冲突探索阶段，不重建远征状态机。
func is_exploration_modal_valid() -> bool:
	return (
		_exploration_modal_active and current_state == WorldState.EXPLORE
		and _pending_encounter_room == null and _preparation_room == null
		and is_instance_valid(player_visual) and player_visual.current_mode == "modal"
	)

# 自动关闭只释放模态归属；手动关闭才允许恢复仍有效的探索控制。
func end_exploration_modal(restore_controls: bool) -> void:
	var may_restore := restore_controls and is_exploration_modal_valid()
	_exploration_modal_active = false
	if not may_restore:
		return
	if not player_visual.change_mode(_modal_previous_mode):
		push_error("[WorldManager] 探索模态关闭后无法恢复玩家控制。")
		return
	Input.mouse_mode = _modal_previous_mouse_mode


# 当前房间必须有 INITIAL 标记，设施必须仍属于本次装配。
func get_current_extraction_facility() -> Node3D:
	var room: RoomData = mapdata.get("rooms", {}).get(current_room_coords)
	if room == null or room.room_type != RoomData.RoomType.INITIAL or not is_instance_valid(room_set):
		return null
	return room_set.get_extraction_facility(room)


# 在转发意图前复核当前房间、设施实例和玩家真实范围。
func is_extraction_context_valid(room: RoomData, facility: Node3D) -> bool:
	return (
		can_interact_in_exploration() and room != null
		and room == mapdata.get("rooms", {}).get(current_room_coords)
		and is_instance_valid(facility) and facility == get_current_extraction_facility()
		and facility.is_player_in_range(player_visual.player)
	)


# 检查本次初始房箱子的归属与玩家实际范围，模态期间仍可复核。
func is_conversion_storage_in_range(storage: ConversionStorage) -> bool:
	if not is_instance_valid(storage) or not is_instance_valid(player_visual):
		return false
	var lift := get_current_extraction_facility()
	if not is_instance_valid(lift) or lift.conversion_storage != storage or storage.get_parent() != lift:
		return false
	var data: RoomData = mapdata.get("rooms", {}).get(player_room_coords)
	var room := room_set.get_room_instance(data)
	return room != null and room.is_player_inside_entry() and storage.is_player_in_range(player_visual.player)


# 保留撤离旧入口，统一进入 World 的目标仲裁。
func update_extraction_interaction(allowed: bool) -> void:
	update_interaction_targets(allowed)

# 上层下发资格，World 对现有门与设施选择唯一最近目标。
func update_interaction_targets(allowed: bool) -> void:
	_interaction_allowed = allowed
	_clear_interaction_target()
	_update_loot_pickup_target()
	var facility := get_current_extraction_facility()
	if is_instance_valid(_presented_extraction_facility) and _presented_extraction_facility != facility:
		_presented_extraction_facility.configure_interaction(null, false)
	_presented_extraction_facility = facility
	var player: CharacterBody3D = player_visual.player if is_instance_valid(player_visual) else null
	if facility != null:
		facility.set_external_interaction_dispatch(true)
		facility.configure_interaction(player, false)
	if not is_instance_valid(room_set) or not is_instance_valid(player_visual) or not is_instance_valid(player_visual.player):
		return
	for data in room_set.get_workbench_rooms():
		var workbench_facility := room_set.get_workbench_facility(data)
		if workbench_facility.is_inside_tree():
			workbench_facility.configure_interaction(player, false)
	if not allowed or not can_interact_in_exploration():
		return
	var candidates: Array[Node3D] = []
	if is_instance_valid(door_set):
		for door in door_set.get_interaction_candidates(player):
			candidates.append(door)
	if facility != null and facility.is_player_in_range(player):
		candidates.append(facility)
	var storage := facility.conversion_storage as ConversionStorage if facility != null else null
	if is_conversion_storage_in_range(storage):
		candidates.append(storage)
	var data: RoomData = mapdata.get("rooms", {}).get(player_room_coords)
	var workbench := room_set.get_workbench_facility(data)
	if _is_workbench_location_valid(data, workbench):
		candidates.append(workbench)
	var selected: Node3D
	var distance := INF
	for target in candidates:
		var candidate_distance := target.global_position.distance_squared_to(player.global_position)
		if selected == null or candidate_distance < distance or (is_equal_approx(candidate_distance, distance) and str(target.get_path()) < str(selected.get_path())):
			selected = target
			distance = candidate_distance
	if selected != null:
		_active_interaction_ref = weakref(selected)
		if selected.has_method("configure_interaction"):
			selected.configure_interaction(player, true)

# 同一 World 为门和设施选择唯一目标，不另建注册表。
func get_active_interaction_target() -> Node3D:
	var target: Node3D = _active_interaction_ref.get_ref() if _active_interaction_ref != null else null
	if not _interaction_allowed or not can_interact_in_exploration() or not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion():
		return null
	if target is Door:
		return target if target.can_interact(player_visual.player) else null
	return target if target.is_player_in_range(player_visual.player) else null

# 切换目标或生命周期结束时立即撤掉旧设施提示与资格。
func _clear_interaction_target() -> void:
	var previous: Node3D = _active_interaction_ref.get_ref() if _active_interaction_ref != null else null
	_active_interaction_ref = null
	if is_instance_valid(previous) and previous.is_inside_tree() and previous.has_method("configure_interaction"):
		var player: CharacterBody3D = player_visual.player if is_instance_valid(player_visual) else null
		previous.configure_interaction(player, false)

# 按探索动作分别派发 E 与 F，战斗期间保留 F 给战斗输入。
func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	if event.is_action_pressed("pickup_loot", true) and _interaction_allowed and can_interact_in_exploration():
		get_viewport().set_input_as_handled()
		if not event.echo:
			_update_loot_pickup_target()
			if is_pickup_context_valid(_active_loot_pickup):
				_active_loot_pickup.request_interaction()
		return
	if not event.is_action_pressed("interact", true):
		return
	get_viewport().set_input_as_handled()
	if event.echo:
		return
	update_interaction_targets(_interaction_allowed)
	var target := get_active_interaction_target()
	if target is Door:
		target.request_interaction(player_visual.player)
	elif target is ConversionStorage:
		if is_conversion_storage_in_range(target):
			conversion_storage_requested.emit(target)
	elif target != null:
		target.request_interaction()

# 将正式掉落点挂到本地图的真实房间下，场景树负责随房清理。
func place_loot_pickup(
	room: RoomData, request: Contracts.ExpeditionLootPlacementRequest
) -> LootPickup:
	if room == null or not is_instance_valid(room_set) or mapdata.get("rooms", {}).get(room.room_position) != room:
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
	var room: RoomData = mapdata.get("rooms", {}).get(initial_room_coords)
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


# 只接受仍在房间有效范围内的有限局部坐标，避免把掉落点摆到墙外。
func _is_valid_loot_position(room_instance: BattleRoom, local_position: Vector3) -> bool:
	if not local_position.is_finite() or not is_instance_valid(room_instance.room_entry_shape):
		return false
	var shape := room_instance.room_entry_shape.shape as BoxShape3D
	if shape == null or not room_instance.room_entry_shape.is_inside_tree():
		return false
	var local_in_shape := room_instance.room_entry_shape.to_local(room_instance.to_global(local_position))
	var half_size := shape.size * 0.5
	return (
		absf(local_in_shape.x) <= half_size.x and absf(local_in_shape.y) <= half_size.y
		and absf(local_in_shape.z) <= half_size.z
	)


# 回滚本批已加入场景树的节点，立即撤下所有权再延迟释放。
func _remove_placed_loot(placed: Array[LootPickup]) -> void:
	for pickup in placed:
		if not is_instance_valid(pickup):
			continue
		var parent := pickup.get_parent()
		if parent != null:
			parent.remove_child(pickup)
		pickup.queue_free()


# 使用物理入室状态找掉落点归属，避免穿门拾取相邻房间物品。
func _get_occupied_pickup_room() -> BattleRoom:
	if not _interaction_allowed or not can_interact_in_exploration() or not is_instance_valid(room_set):
		return null
	var data: RoomData = mapdata.get("rooms", {}).get(player_room_coords)
	var room := room_set.get_room_instance(data)
	return room if room != null and room.is_player_inside_entry() else null


# F 独立选择最近掉落点；同一目标保留上次拾取失败提示。
func _update_loot_pickup_target() -> void:
	var room := _get_occupied_pickup_room()
	var selected: LootPickup
	var distance := INF
	if room != null:
		var player := player_visual.player
		for child in room.get_children():
			var pickup := child as LootPickup
			if pickup == null or not pickup.is_player_in_range(player):
				continue
			var candidate_distance := pickup.global_position.distance_squared_to(player.global_position)
			if candidate_distance < distance:
				distance = candidate_distance
				selected = pickup
	_set_loot_pickup_target(selected)


# 离开时撤下提示；首次选中时连接掉落点，无论它如何放进房间。
func _set_loot_pickup_target(pickup: LootPickup) -> void:
	if is_instance_valid(_active_loot_pickup) and _active_loot_pickup == pickup:
		pickup.configure_interaction(player_visual.player, true)
		return
	if is_instance_valid(_active_loot_pickup) and _active_loot_pickup.is_inside_tree():
		_active_loot_pickup.configure_interaction(null, false)
	_active_loot_pickup = pickup
	if pickup != null:
		var handler := _on_loot_pickup_requested.bind(pickup)
		if not pickup.interaction_requested.is_connected(handler):
			pickup.interaction_requested.connect(handler)
		pickup.configure_interaction(player_visual.player, true)


# 复核 F 目标、房间归属及真实玩家范围后才允许业务处理。
func is_pickup_context_valid(pickup: LootPickup) -> bool:
	if not is_instance_valid(pickup) or pickup != _active_loot_pickup:
		return false
	var room := _get_occupied_pickup_room()
	return room != null and pickup.get_parent() == room and pickup.is_player_in_range(player_visual.player)


# 只向协调器提供当前最近且仍有效的 F 目标，不参与 E 设施仲裁。
func get_active_loot_pickup() -> LootPickup:
	return _active_loot_pickup if is_pickup_context_valid(_active_loot_pickup) else null


# 将有效拾取意图上报给远征，不在 World 中改库存。
func _on_loot_pickup_requested(pickup: LootPickup) -> void:
	if is_pickup_context_valid(pickup):
		loot_pickup_requested.emit(pickup)

# 工作台由物理占用房间和原房间索引校验，不使用开门预测坐标。
func _is_workbench_location_valid(room: RoomData, facility: Node3D) -> bool:
	if not can_interact_in_exploration() or room == null or room.room_type == RoomData.RoomType.INITIAL or room.has_enemies:
		return false
	var instance := room_set.get_room_instance(room)
	return room == mapdata.get("rooms", {}).get(player_room_coords) and instance != null and instance.is_player_inside_entry() and is_instance_valid(facility) and not facility.is_queued_for_deletion() and facility.is_inside_tree() and room_set.get_workbench_facility(room) == facility and facility.is_player_in_range(player_visual.player)

# 上层在打开前复核当前目标，旧地图或伪造通知不能打开 UI。
func is_workbench_context_valid(room: RoomData, facility: Node3D) -> bool:
	return get_active_interaction_target() == facility and _is_workbench_location_valid(room, facility)

# 设施意图沿既有房间归属链上报，由远征拥有者决定打开。
func _on_workbench_requested(room: RoomData, facility: Node3D) -> void:
	if is_workbench_context_valid(room, facility):
		workbench_requested.emit(room, facility)

# 退出或换图前清除目标引用，设施随房间生命周期销毁。
func _exit_tree() -> void:
	_interaction_allowed = false
	_clear_interaction_target()
	_set_loot_pickup_target(null)


# 不把旧地图或越界设施的通知当作当前撤离请求。
func _on_extraction_requested(room: RoomData, facility: Node3D) -> void:
	if is_extraction_context_valid(room, facility):
		extraction_requested.emit(room, facility)


# 失败提示沿既有房间归属下发，不由设施查询应用或存档。
func show_extraction_status(message: String) -> void:
	var facility := get_current_extraction_facility()
	if facility != null:
		facility.show_status(message)


# 校验并上报待处理遭遇；返回值只表示已通知，不读取监听者的处理结果。
func report_encounter(room_data: RoomData) -> bool:
	if current_state != WorldState.EXPLORE:
		push_warning("[WorldManager] 仅在 EXPLORE 接受遭遇上报。")
		return false
	if _pending_encounter_room != null:
		push_warning("[WorldManager] 已有待处理的遭遇请求，忽略重复上报。")
		return false
	if room_data == null:
		push_error("[WorldManager] 无法上报遭遇：RoomData 为空。")
		return false
	if not room_data.has_enemies:
		push_error("[WorldManager] 无法上报遭遇：目标房间没有敌人。")
		return false
	if not encounter_requested.has_connections():
		push_warning("[WorldManager] 遭遇请求没有消费者，保持探索状态。")
		return false

	_pending_encounter_room = room_data
	encounter_requested.emit(room_data, room_data.enemy_id)
	return true


# 由远征协调器结束当前请求；只有明确接受后才进入战斗准备状态。
func resolve_encounter_request(room_data: RoomData, should_prepare_battle: bool) -> bool:
	if _pending_encounter_room == null:
		push_warning("[WorldManager] 没有可结束的遭遇请求。")
		return false
	if room_data != _pending_encounter_room:
		push_error("[WorldManager] 遭遇请求房间不匹配，拒绝结束请求。")
		return false

	var resolution_succeeded := true
	if should_prepare_battle:
		resolution_succeeded = enter_preparing_battle_mode(room_data)
		if not resolution_succeeded:
			push_error("[WorldManager] 遭遇无法进入战斗准备状态，已释放 pending 请求。")

	# 匹配请求无论接受或拒绝都必须结束，避免失败后永久阻塞重试。
	_pending_encounter_room = null
	return resolution_succeeded


# 查询指定房间是否仍是当前唯一的待处理遭遇。
func is_encounter_pending(room_data: RoomData) -> bool:
	return room_data != null and _pending_encounter_room == room_data


# 校验原房间、敌人身份和表现依赖均能启动接近运镜。
func has_valid_encounter_approach(room_data: RoomData, enemy_id: int) -> bool:
	if room_data == null or room_data.enemy_id != enemy_id:
		return false
	if room_set == null or player_visual == null:
		return false
	var target := room_set.get_encounter_approach_target(room_data)
	return player_visual.can_present_battle() and (target == null or player_visual.can_start_encounter_approach(target))


## 生成并装配地图；只有全部必需阶段成功后才进入探索。
func init_map(blueprint: MapBlueprint = null) -> bool:
	_interaction_allowed = false
	_clear_interaction_target()
	_set_loot_pickup_target(null)
	print("WorldManager ： 地图初始化开始。")
	_set_world_state(WorldState.INIT)
	_reset_exploration_map()
	mapdata = {}
	current_room_coords = Vector2.ZERO
	_pending_encounter_room = null
	_preparation_transition_id += 1
	_preparation_room = null
	_preparation_target = null

	if not is_instance_valid(world_generator) or not is_instance_valid(room_set) or not is_instance_valid(door_set) or not is_instance_valid(player_visual):
		return _abort_map_initialization("缺少必需的生成器、RoomSet、DoorSet 或 PlayerVisualManager。")
	room_set.clear_rooms()
	door_set.clear_doors()

	# 蓝图优先级判定：传参 > 检查器绑定的默认资源 > 纯代码新实例兜底
	var target_blueprint: MapBlueprint = blueprint
	if not target_blueprint:
		target_blueprint = default_blueprint if default_blueprint else MapBlueprint.new()

	# 1. 驱动算法生成地图蓝本数据
	var generated_map := world_generator.generate(target_blueprint)
	var rooms_value: Variant = generated_map.get("rooms")
	var doors_value: Variant = generated_map.get("doors")
	if not rooms_value is Dictionary or not doors_value is Dictionary:
		return _abort_map_initialization("地图生成结果缺少 rooms 或 doors 字典。")
	var rooms: Dictionary = rooms_value
	var doors: Dictionary = doors_value
	if rooms.is_empty() or not rooms.get(Vector2.ZERO) is RoomData:
		return _abort_map_initialization("地图生成结果缺少初始房间。")
	print("WorldManager ： 地图数据生成完成，房间：%d，门：%d。" % [rooms.size(), doors.size()])

	# 2. 分发数据给两个 Set 节点进行实体装配
	if not room_set.configure_entry_player(player_visual.player):
		return _abort_map_initialization("入室检测缺少真实玩家物理体。")
	if not room_set.build_rooms(generated_map):
		return _abort_map_initialization("房间组装失败。")
	if not door_set.configure_interaction_player(player_visual.player) or not door_set.build_doors(generated_map):
		return _abort_map_initialization("门组装失败。")
	if room_set.generate_workbench_facilities(1) != 1:
		return _abort_map_initialization("工作台生成失败：本次远征必须有且仅有一个设施。")

	# 3. 设置初始房间与状态
	mapdata = generated_map
	initial_room_coords = rooms[Vector2.ZERO].room_position
	if not enter_explore_mode():
		return _abort_map_initialization("探索表现状态切换失败。")
	_check_initial_room_occupancy(rooms[Vector2.ZERO])
	initial_room_assembled.emit()
	print("WorldManager ： 地图初始化完成，已进入 EXPLORE。")
	return true


# 装配失败时撤下本次实例并保留 INIT，供调用者读取失败结果。
func _abort_map_initialization(reason: String) -> bool:
	if is_instance_valid(room_set):
		room_set.clear_rooms()
	if is_instance_valid(door_set):
		door_set.clear_doors()
	if is_instance_valid(player_visual):
		player_visual.suspend_after_world_initialization_failure()
	mapdata = {}
	_reset_exploration_map()
	current_room_coords = Vector2.ZERO
	current_state = WorldState.INIT
	push_error("WorldManager ： 地图初始化中止：%s" % reason)
	return false


## 世界阶段切换
# 进入探索模式
func enter_explore_mode() -> bool:
	_preparation_transition_id += 1
	_preparation_room = null
	_preparation_target = null
	if player_visual == null or not player_visual.change_mode("explore"):
		push_error("[WorldManager] 无法进入 EXPLORE：PlayerVisualManager 不可用。")
		return false
	_set_world_state(WorldState.EXPLORE)
	print("[WorldManager] 进入探索模式")
	return true


# 进入战斗准备模式（运镜、锁定玩家控制、播入场动效）
func enter_preparing_battle_mode(target_room: RoomData) -> bool:
	if current_state != WorldState.EXPLORE:
		push_error("[WorldManager] 仅能从 EXPLORE 进入 PREPARING_BATTLE。")
		return false
	var current_room: RoomData = mapdata.get("rooms", {}).get(current_room_coords)
	if target_room == null or target_room != current_room:
		push_error("[WorldManager] 准备战斗的房间不是当前有效房间。")
		return false
	if room_set == null or player_visual == null:
		push_error("[WorldManager] 准备战斗前缺少 RoomSet 或 PlayerVisualManager。")
		return false
	var approach_target := room_set.get_encounter_approach_target(target_room)
	if not player_visual.change_mode("preparing_battle"):
		push_error("[WorldManager] 无法切换到战斗准备表现状态。")
		return false
	if approach_target == null:
		push_warning("[WorldManager] 缺少可选敌人接近目标；跳过运镜并进入已启动的战斗。")
		if not player_visual.change_mode("battle"):
			return false
		_set_world_state(WorldState.BATTLE)
		return true
	if not player_visual.can_start_encounter_approach(approach_target):
		push_error("[WorldManager] 玩家接近运镜依赖无效。")
		return false

	_preparation_transition_id += 1
	var transition_id := _preparation_transition_id
	_preparation_room = target_room
	_preparation_target = approach_target
	if not player_visual.start_encounter_approach(approach_target, transition_id):
		_preparation_room = null
		_preparation_target = null
		player_visual.change_mode("explore")
		push_error("[WorldManager] 遇敌接近运镜启动失败。")
		return false
	_set_world_state(WorldState.PREPARING_BATTLE)
	print("[WorldManager] 进入准备战斗模式: 房间 ", target_room.room_position)
	return true


# 进入正式战斗模式
func enter_battle_mode(transition_id: int = -1, target_room: RoomData = null) -> bool:
	if current_state != WorldState.PREPARING_BATTLE:
		push_error("[WorldManager] 仅能从 PREPARING_BATTLE 进入 BATTLE。")
		return false
	if transition_id != _preparation_transition_id or target_room != _preparation_room:
		push_warning("[WorldManager] 已忽略失效的战斗准备回调。")
		return false
	var current_room: RoomData = mapdata.get("rooms", {}).get(current_room_coords)
	if target_room == null or target_room != current_room:
		push_error("[WorldManager] 战斗准备完成时目标房间已失效。")
		return false
	var current_target := room_set.get_encounter_approach_target(target_room)
	if not is_instance_valid(_preparation_target) or current_target != _preparation_target:
		push_error("[WorldManager] 战斗准备完成时敌人接近目标已失效。")
		return false
	if player_visual == null or not player_visual.change_mode("battle"):
		push_error("[WorldManager] 无法切换到战斗表现状态。")
		return false

	_preparation_room = null
	_preparation_target = null
	_set_world_state(WorldState.BATTLE)
	print("[WorldManager] 镜头就绪，进入正式战斗模式！")
	return true


# 校验运镜完成身份；失败时明确降级进入已启动的 Battle，避免永久锁定。
func _on_encounter_approach_finished(transition_id: int, succeeded: bool) -> void:
	if current_state != WorldState.PREPARING_BATTLE:
		push_warning("[WorldManager] 已忽略非准备状态的遇敌运镜回调。")
		return
	if transition_id != _preparation_transition_id or _preparation_room == null:
		push_warning("[WorldManager] 已忽略失效的遇敌运镜回调。")
		return
	var target_room := _preparation_room
	if succeeded:
		enter_battle_mode(transition_id, target_room)
		return
	_recover_from_approach_failure(transition_id, target_room)


# 运镜运行失败时保持 World/Battle 一致，显式跳过表现而不伪造成功。
func _recover_from_approach_failure(transition_id: int, target_room: RoomData) -> void:
	var current_room: RoomData = mapdata.get("rooms", {}).get(current_room_coords)
	if transition_id != _preparation_transition_id or target_room != current_room:
		push_error("[WorldManager] 遇敌运镜失败且房间上下文已失效，无法安全恢复。")
		return
	push_error("[WorldManager] 遇敌运镜失败；Battle 已启动，为避免永久锁定将直接进入 BATTLE。")
	if player_visual == null or not player_visual.change_mode("battle"):
		push_error("[WorldManager] 运镜失败后无法切换到 Battle 表现状态。")
		return
	_preparation_room = null
	_preparation_target = null
	_set_world_state(WorldState.BATTLE)


# 统一更新世界状态并广播一次变化。
func _set_world_state(next_state: WorldState) -> void:
	if current_state == next_state:
		return
	var previous_state := current_state
	current_state = next_state
	if next_state != WorldState.EXPLORE:
		update_extraction_interaction(false)
	world_state_changed.emit(previous_state, current_state)


# 清理当前房间的敌人，并在成功后回到探索模式。
func finish_battle() -> bool:
	var room_data: RoomData = mapdata.get("rooms", {}).get(current_room_coords)
	var room_instance: BattleRoom = room_set.get_room_instance(room_data) if room_set else null
	if room_instance == null or not room_data.has_enemies:
		push_error("[WorldManager] 无法结束战斗：当前房间或敌人已失效。")
		return false
	room_instance.clear_enemies()
	if not enter_explore_mode():
		return false
	print("[WorldManager] 战斗胜利！")
	return true


# 将已执行的敌方攻击交给当前房间的模型表现节点。
func show_enemy_attack_feedback(source_id: String, on_completed: Callable = Callable()) -> bool:
	var visual := _get_current_enemy_visual(source_id)
	if visual != null and is_instance_valid(player_visual) and is_instance_valid(player_visual.player):
		return visual.play_attack_lunge(player_visual.player.global_position, on_completed)
	return false


# 仅在实际敌方扣血后调用房间模型的受击接口。
func show_enemy_hit_feedback(target_id: String, on_completed: Callable = Callable()) -> bool:
	var visual := _get_current_enemy_visual(target_id)
	if visual != null:
		return visual.play_hit_reaction(on_completed)
	return false


# 玩家受伤表现由 PlayerVisualManager 持有相机与覆盖层。
func show_player_damage_feedback(on_completed: Callable = Callable()) -> bool:
	if is_instance_valid(player_visual) and current_state == WorldState.BATTLE:
		return player_visual.show_damage_feedback(on_completed)
	return false


# 取消本房间与玩家在途的战斗占位效果，不修改战斗实体。
func cancel_combat_feedback() -> void:
	if is_instance_valid(player_visual):
		player_visual.cancel_damage_feedback()
	if room_set == null:
		return
	var room_data: RoomData = mapdata.get("rooms", {}).get(current_room_coords)
	var room_instance := room_set.get_room_instance(room_data)
	if room_instance != null:
		var visual := room_instance.get_enemy_visual()
		if visual != null:
			visual.cancel_feedback()


# 根据当前 RoomData 和敌人 ID 定位其可选视觉模型。
func _get_current_enemy_visual(entity_id: String) -> EnemyVisual:
	if current_state != WorldState.BATTLE or room_set == null:
		return null
	var room_data: RoomData = mapdata.get("rooms", {}).get(current_room_coords)
	if room_data == null or not room_data.has_enemies or entity_id != "enemy_%d" % room_data.enemy_id:
		return null
	var room_instance := room_set.get_room_instance(room_data)
	return room_instance.get_enemy_visual() if room_instance != null else null


# 入门判断
func _on_door_opened(door_node: Node3D) -> void:
	# 仅在非战斗状态下响应进房判定
	if current_state != WorldState.EXPLORE:
		return

	if not player_visual or not player_visual.player:
		return

	var player_pos_3d := player_visual.player.global_position
	# 动画完成时玩家可能已经穿门，优先使用本次开门的发起位置。
	var opened_door := door_node as Door
	if opened_door != null:
		var opening_position := opened_door.get_opening_player_position()
		if opening_position.is_finite():
			player_pos_3d = opening_position
	var door_pos_2d := Vector2(door_node.global_position.x, door_node.global_position.z)
	var player_pos_2d := Vector2(player_pos_3d.x, player_pos_3d.z)

	# 门轴决定相邻两格，沿开门发起侧的反方向选择目标。
	var doors: Dictionary = mapdata.get("doors", {})
	if not doors.has(door_pos_2d):
		return
	var axis := Vector2.RIGHT if doors[door_pos_2d] == "horizontal" else Vector2.DOWN
	var side := (door_pos_2d - player_pos_2d).dot(axis)
	if is_zero_approx(side):
		side = (door_pos_2d - player_room_coords).dot(axis) if player_room_coords.is_finite() else 0.0
	if is_zero_approx(side):
		return
	var door_cell := door_pos_2d / WorldGenerator.ROOM_SIZE
	var target_cell := (door_cell + axis * signf(side) * 0.5).round()
	var target_room_pos := target_cell * WorldGenerator.ROOM_SIZE

	var rooms: Dictionary = mapdata.get("rooms", {})
	if rooms.has(target_room_pos):
		var target_room: RoomData = rooms[target_room_pos]
		current_room_coords = target_room_pos

		# 检查该房间是否有怪
		if target_room.has_enemies:
			report_encounter(target_room)
