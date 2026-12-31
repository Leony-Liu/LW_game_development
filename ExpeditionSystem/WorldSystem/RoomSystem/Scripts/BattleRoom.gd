## 按一个逻辑房间的占格与四向边状态装配多格建筑结构，并镜像该房敌人实例的表现。
## 纯表现装配层：存活与生死权威在 RoomData/EnemyInstanceData，本节点只按模型创建或移除视图。
class_name BattleRoom
extends Node3D

signal extraction_requested(room: RoomData, facility: Node3D)
signal workbench_requested(room: RoomData, facility: Node3D)
signal medical_requested(room: RoomData, facility: Node3D)
signal room_data_changed(updated_data: RoomData)

const Grid = preload("res://ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd")

# 保留原 14.9 米内部检测盒半宽作为格内内容合法边界
const CELL_CONTENT_HALF_EXTENT: float = 7.45
const _APPROACH_ANCHOR_Y: float = 1.3
const WARNING_LABEL_LOCAL_Y: float = 2.55
const WARNING_SHADER := preload("res://Arts/Shader/EncounterWarning.gdshader")

@export_group("挂载节点绑定")
@export var cells_root: Node3D
@export var chest_root: Node3D
@export var chest_scene: PackedScene
@export var enemy_root: Node3D
@export var extraction_facility_mount: Node3D
@export var workbench_facility_mount: Node3D

@export_group("场景预制体")
@export var wall_scene: PackedScene
@export var door_wall_scene: PackedScene
@export var floor_scene: PackedScene
@export var ceiling_scene: PackedScene
@export var cell_structure_scene: PackedScene
@export var enemy_visual_scene: PackedScene

@export_group("初始房设施")
@export var extraction_facility_scene: PackedScene

@export_group("工作台设施")
@export var workbench_facility_scene: PackedScene

@export_group("医疗设施")
@export var medical_facility_scene: PackedScene

var is_assembled: bool = false
var room_data: RoomData:
	set = set_room_data

var _extraction_facility: Node3D
var _workbench_facility: Node3D
var _medical_facility: Node3D


# 入树时构建已赋值的房间数据；占用检测统一由 WorldManager 按网格计算。
func _ready() -> void:
	set_physics_process(false)
	if room_data != null:
		build_room()


# 接收逻辑房数据并在节点就绪后重建表现。
func set_room_data(new_data: RoomData) -> void:
	room_data = new_data
	if is_node_ready() and room_data != null:
		build_room()


# 构建单格/多格结构、存活敌人实例视图与初始房设施；任一必需项失败撤回本批。
func build_room() -> bool:
	is_assembled = false
	_clear_partial_assembly()
	if not _validate_assembly():
		return false
	if not _setup_cell_structures() or not _setup_enemy_views() or not _setup_extraction_facility() or not build_loot_chests():
		_clear_partial_assembly()
		return false
	workbench_facility_mount.position = Vector3(0.0, 0.05, 0.0)
	extraction_facility_mount.position = Vector3.ZERO
	is_assembled = true
	return true


# 按已确定的数据重建本房宝箱，空房不要求额外场景依赖。
func build_loot_chests() -> bool:
	clear_loot_chests()
	for entry in room_data.get_loot_chests():
		if not is_instance_valid(chest_root) or chest_scene == null:
			return false
		var node := chest_scene.instantiate()
		if not node is StaticBody3D or not node.get_node_or_null("BodyShape") is CollisionShape3D:
			if node != null:
				node.free()
			clear_loot_chests()
			return false
		node.name = entry.get_id()
		node.transform = entry.local_transform
		chest_root.add_child(node)
	return true


# 重建房间或装配失败时同步撤下实体和碰撞。
func clear_loot_chests() -> void:
	_clear_children(chest_root)


# 只匹配当前装配的实体与本房逻辑记录，拒绝旧地图或已摘除节点。
func get_chest_data(body: Node3D) -> RoomData.Chest:
	if not is_instance_valid(body) or body.get_parent() != chest_root or room_data == null:
		return null
	for entry in room_data.get_loot_chests():
		if body.name == entry.get_id():
			return entry
	return null


# 校验必需挂载点、边状态完整性与预制体引用。
func _validate_assembly() -> bool:
	if room_data == null:
		push_error("[BattleRoom] 房间组装失败：缺少 RoomData。")
		return false
	if room_data.get_occupied_cells().is_empty() or not room_data.has_cell(room_data.anchor_cell):
		push_error("[BattleRoom] 房间组装失败：RoomData 占格为空或锚点不属于占格。")
		return false
	if not room_data.is_edge_map_complete():
		push_error("[BattleRoom] 房间组装失败：RoomData 格边状态不完整。")
		return false
	if not is_instance_valid(cells_root) or not is_instance_valid(enemy_root):
		push_error("[BattleRoom] 房间组装失败：缺少单元结构或敌人挂载根节点。")
		return false
	if not is_instance_valid(extraction_facility_mount) or not is_instance_valid(workbench_facility_mount):
		push_error("[BattleRoom] 房间组装失败：缺少设施挂载节点。")
		return false
	if wall_scene == null or door_wall_scene == null or floor_scene == null or ceiling_scene == null:
		push_error("[BattleRoom] 房间组装失败：缺少墙、门墙、地板或天花预制体。")
		return false
	if cell_structure_scene == null or enemy_visual_scene == null:
		push_error("[BattleRoom] 房间组装失败：缺少单元结构模板或敌人视觉场景。")
		return false
	if room_data.room_type == RoomData.RoomType.INITIAL and extraction_facility_scene == null:
		push_error("[BattleRoom] 初始房组装失败：缺少撤离设施场景。")
		return false
	return true


# 为每个占格实例化单元模板，并按 INTERNAL_OPEN/DOOR_WALL/SOLID_WALL 三态装配四条边。
func _setup_cell_structures() -> bool:
	_clear_children(cells_root)
	var cells := room_data.get_occupied_cells()
	for cell in cells:
		var raw: Node = cell_structure_scene.instantiate()
		if not (raw is Node3D):
			if raw != null:
				raw.free()
			push_error("[BattleRoom] 单元结构模板根节点不是 Node3D。")
			return false
		var cell_node: Node3D = raw
		cell_node.name = "Cell_%d_%d" % [cell.x, cell.y]
		cell_node.position = Grid.cell_to_room_local_origin(cell, room_data.anchor_cell)
		cells_root.add_child(cell_node)

		for dir in [RoomData.Direction.NORTH, RoomData.Direction.EAST, RoomData.Direction.SOUTH, RoomData.Direction.WEST]:
			var mount_node := cell_node.get_node_or_null(_wall_mount_name(dir)) as Node3D
			if not is_instance_valid(mount_node):
				push_error("[BattleRoom] 单元模板缺少墙体挂载节点：%s。" % _wall_mount_name(dir))
				return false
			var edge := room_data.get_edge_type(cell, dir)
			if edge == int(RoomData.EdgeType.INTERNAL_OPEN):
				# 同房内部开放边：两侧均不挂任何墙/门墙，不生成碰撞与门
				if mount_node.get_child_count() != 0:
					return false
			elif edge == int(RoomData.EdgeType.DOOR_WALL):
				if not _mount_scene(mount_node, door_wall_scene, "门墙"):
					return false
			elif edge == int(RoomData.EdgeType.SOLID_WALL):
				if not _mount_scene(mount_node, wall_scene, "实心墙"):
					return false
			else:
				push_error("[BattleRoom] 非法边类型 %d。" % edge)
				return false

		var floor_mount := cell_node.get_node_or_null("FloorRoot") as Node3D
		var ceiling_mount := cell_node.get_node_or_null("CeilingRoot") as Node3D
		if not is_instance_valid(floor_mount) or not is_instance_valid(ceiling_mount):
			return false
		if not _mount_scene(floor_mount, floor_scene, "地板") or not _mount_scene(ceiling_mount, ceiling_scene, "天花板"):
			return false
	return true


# 为当前仍存活的敌人实例创建独立表现节点、接近锚点与头顶预警标签。
func _setup_enemy_views() -> bool:
	_clear_children(enemy_root)
	enemy_root.visible = true
	for instance in room_data.get_enemy_instances():
		if not instance.is_alive():
			continue
		var node := Node3D.new()
		node.name = _enemy_node_name(instance.instance_id)
		node.position = Grid.cell_to_room_local_origin(instance.cell, room_data.anchor_cell)
		enemy_root.add_child(node)

		var vis_raw := enemy_visual_scene.instantiate()
		if not (vis_raw is EnemyVisual):
			if vis_raw != null:
				vis_raw.free()
			push_error("[BattleRoom] enemy_visual_scene 根节点不是 EnemyVisual。")
			return false
		var vis: EnemyVisual = vis_raw
		vis.name = "EnemyVisual"
		node.add_child(vis)

		var anchor := Marker3D.new()
		anchor.name = "ApproachAnchor"
		anchor.position = Vector3(0.0, _APPROACH_ANCHOR_Y, 0.0)
		node.add_child(anchor)

		var label := _create_warning_label()
		label.position = Vector3(0.0, WARNING_LABEL_LOCAL_Y, 0.0)
		node.add_child(label)
	return true


# 创建独立于 F 交互提示的 3D 感叹号预警标签（默认隐藏，开启深度测试与面向相机）。
func _create_warning_label() -> Label3D:
	var label := Label3D.new()
	label.name = "WarningLabel"
	# 保留标签锚点，独立四边形避免字体图集改变填充位置。
	var icon := MeshInstance3D.new()
	icon.name = "Fill"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.58, 1.15)
	icon.mesh = quad
	icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = WARNING_SHADER
	icon.material_override = material
	label.add_child(icon)
	label.visible = false
	return label


# 按 World 计算的预警等级表更新本房各实例标签（缺项或死亡实例一律隐藏，不改模型状态）。
func apply_warning_levels(levels: Dictionary) -> void:
	if room_data == null or not is_instance_valid(enemy_root):
		return
	for instance in room_data.get_enemy_instances():
		var node := enemy_root.get_node_or_null(_enemy_node_name(instance.instance_id))
		if node == null:
			continue
		var label := node.get_node_or_null("WarningLabel") as Label3D
		if not is_instance_valid(label):
			continue
		var id := instance.instance_id
		if not instance.is_alive() or not levels.has(id):
			label.visible = false
			continue
		var raw_value: Variant = levels[id]
		if not (raw_value is float or raw_value is int):
			label.visible = false
			continue
		var t := clampf(float(raw_value), 0.0, 1.0)
		var icon := label.get_node("Fill") as MeshInstance3D
		(icon.material_override as ShaderMaterial).set_shader_parameter("fill_progress", t)
		label.visible = true


# 立即隐藏本房全部头顶预警标签。
func hide_all_enemy_warnings() -> void:
	if not is_instance_valid(enemy_root):
		return
	for child in enemy_root.get_children():
		var label := child.get_node_or_null("WarningLabel") as Label3D
		if is_instance_valid(label):
			label.visible = false


# 只移除指定敌人实例的表现节点（先停反馈 Tween 再立即脱离场景树），幂等返回成功。
func remove_enemy_instance_view(instance_id: int) -> bool:
	if not is_instance_valid(enemy_root):
		return false
	var node := enemy_root.get_node_or_null(_enemy_node_name(instance_id)) as Node3D
	if node != null:
		var vis := node.get_node_or_null("EnemyVisual") as EnemyVisual
		if is_instance_valid(vis):
			vis.cancel_feedback()
		node.visible = false
		enemy_root.remove_child(node)
		node.queue_free()
	return true


# 返回仍存活指定实例的接近运镜锚点（锚点在该实例格心 XZ 上方）。
func get_encounter_approach_target(instance_id: int) -> Node3D:
	if not is_assembled or room_data == null or not is_instance_valid(enemy_root):
		return null
	var instance := room_data.get_enemy_instance(instance_id)
	if instance == null or not instance.is_alive():
		return null
	var node := enemy_root.get_node_or_null(_enemy_node_name(instance_id))
	if node == null:
		return null
	var target := node.get_node_or_null("ApproachAnchor") as Node3D
	return target if is_instance_valid(target) and target.is_inside_tree() else null


# 返回仍存活指定实例的 EnemyVisual 表现组件（不存在或已死亡返回 null）。
func get_enemy_visual(instance_id: int) -> EnemyVisual:
	if not is_assembled or room_data == null or not is_instance_valid(enemy_root):
		return null
	var instance := room_data.get_enemy_instance(instance_id)
	if instance == null or not instance.is_alive():
		return null
	var node := enemy_root.get_node_or_null(_enemy_node_name(instance_id))
	if node == null:
		return null
	return node.get_node_or_null("EnemyVisual") as EnemyVisual


# 计算指定格相对于本房锚点的局部原点 + 格内偏移（格不属于本房返回 Vector3.INF）。
func cell_local_position(cell: Vector2i, offset_in_cell: Vector3 = Vector3.ZERO) -> Vector3:
	if room_data == null or not room_data.has_cell(cell):
		return Vector3.INF
	return Grid.cell_to_room_local_origin(cell, room_data.anchor_cell) + offset_in_cell


# 判断房间局部坐标是否落在本房任一占格的合法内容边界内（供摆放与放置校验）。
func is_local_position_in_room_cells(local_position: Vector3) -> bool:
	if room_data == null or not local_position.is_finite() or not is_inside_tree():
		return false
	var world_point := to_global(local_position)
	var cell := Grid.world_to_cell(world_point)
	if not room_data.has_cell(cell):
		return false
	var cell_local_origin := Grid.cell_to_room_local_origin(cell, room_data.anchor_cell)
	var rel := local_position - cell_local_origin
	return (
		absf(rel.x) <= CELL_CONTENT_HALF_EXTENT
		and absf(rel.z) <= CELL_CONTENT_HALF_EXTENT
		and local_position.y >= 0.0
		and local_position.y <= 4.0
	)


# 依据生成数据与工作台单格、安全约束判定能否放置工作台（不看模型显隐，与医疗互斥）。
func can_host_workbench() -> bool:
	if not is_assembled or room_data == null or room_data.room_type != RoomData.RoomType.NORMAL:
		return false
	if room_data.get_configured_enemy_count() != 0 or room_data.get_cell_count() != 1:
		return false
	if room_data.has_medical_facility or get_medical_facility() != null:
		return false
	if not is_instance_valid(workbench_facility_mount) or not is_ancestor_of(workbench_facility_mount) or workbench_facility_scene == null:
		return false
	if not workbench_facility_mount.global_position.is_finite() or not workbench_facility_mount.global_basis.is_finite():
		return false
	if is_zero_approx(workbench_facility_mount.global_basis.determinant()):
		return false
	var local_mount := to_local(workbench_facility_mount.global_position)
	return (
		absf(local_mount.x) + 1.5 < CELL_CONTENT_HALF_EXTENT
		and absf(local_mount.z) + 1.5 < CELL_CONTENT_HALF_EXTENT
	)


# 在中央挂载点创建一次工作台设施并绑定真实玩家；失败完整回滚。
func place_workbench_facility(player: CharacterBody3D) -> bool:
	if not can_host_workbench() or is_instance_valid(_workbench_facility) or not is_instance_valid(player):
		push_error("[BattleRoom] 工作台放置失败：房间不符合条件、已有设施或缺少玩家。")
		return false
	var candidate := workbench_facility_scene.instantiate()
	if not candidate is Node3D or candidate.get_script() != preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/CardWorkbenchFacility.gd") or not candidate.validate_configuration():
		if candidate != null:
			candidate.free()
		push_error("[BattleRoom] 工作台放置失败：设施场景或配置无效。")
		return false
	workbench_facility_mount.add_child(candidate)
	if not candidate.configure_interaction(player, true):
		workbench_facility_mount.remove_child(candidate)
		candidate.queue_free()
		return false
	_workbench_facility = candidate
	candidate.interaction_requested.connect(_on_workbench_requested.bind(candidate))
	return true


# 只中继仍属于本房且当前装配有效的工作台请求。
func _on_workbench_requested(facility: Node3D) -> void:
	if facility == get_workbench_facility() and is_assembled:
		workbench_requested.emit(room_data, facility)


# 返回当前拥有的工作台实例，无则 null。
func get_workbench_facility() -> Node3D:
	return _workbench_facility if is_instance_valid(_workbench_facility) else null


# 立即脱离树并延迟释放工作台节点，供失败回滚使用。
func clear_workbench_facility() -> void:
	if is_instance_valid(_workbench_facility):
		var parent := _workbench_facility.get_parent()
		if parent != null:
			parent.remove_child(_workbench_facility)
		_workbench_facility.queue_free()
	_workbench_facility = null


# 检查本房是否具备放置独立医疗设施的全部物理条件（与工作台共用中央互斥挂点）。
func can_host_medical_facility() -> bool:
	if not is_assembled or not is_inside_tree() or room_data == null or room_data.room_type != RoomData.RoomType.NORMAL:
		return false
	if room_data.get_configured_enemy_count() != 0 or room_data.get_cell_count() != 1:
		return false
	if room_data.has_medical_facility or get_workbench_facility() != null or get_medical_facility() != null:
		return false
	if not is_instance_valid(workbench_facility_mount) or not is_ancestor_of(workbench_facility_mount):
		return false
	if workbench_facility_mount.get_child_count() != 0 or medical_facility_scene == null:
		return false
	if not workbench_facility_mount.global_position.is_finite() or not workbench_facility_mount.global_basis.is_finite():
		return false
	if is_zero_approx(workbench_facility_mount.global_basis.determinant()):
		return false
	var local_mount := to_local(workbench_facility_mount.global_position)
	return (
		absf(local_mount.x) + 1.5 < CELL_CONTENT_HALF_EXTENT
		and absf(local_mount.z) + 1.5 < CELL_CONTENT_HALF_EXTENT
	)


# 在中央互斥挂载点实例化医疗设施并绑定真实玩家；失败清理本次实例并返回 false。
func place_medical_facility(player: CharacterBody3D) -> bool:
	if not can_host_medical_facility() or is_instance_valid(_medical_facility) or not is_instance_valid(player):
		push_error("[BattleRoom] 医疗设施放置失败：房间不符合条件、已有设施或缺少玩家。")
		return false
	var candidate := medical_facility_scene.instantiate()
	if not candidate is Node3D or candidate.get_script() != preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/CardWorkbenchFacility.gd") or not candidate.validate_configuration():
		if candidate != null:
			candidate.free()
		push_error("[BattleRoom] 医疗设施放置失败：设施场景或配置无效。")
		return false
	workbench_facility_mount.add_child(candidate)
	if not candidate.configure_interaction(player, true):
		workbench_facility_mount.remove_child(candidate)
		candidate.queue_free()
		push_error("[BattleRoom] 医疗设施放置失败：玩家交互绑定失败。")
		return false
	_medical_facility = candidate
	candidate.interaction_requested.connect(_on_medical_requested.bind(candidate))
	return true


# 只中继仍属于本房且当前装配有效的医疗设施请求。
func _on_medical_requested(facility: Node3D) -> void:
	if is_instance_valid(facility) and facility == get_medical_facility() and is_assembled and room_data != null:
		medical_requested.emit(room_data, facility)


# 返回当前拥有的有效医疗设施实例，无有效实例返回 null。
func get_medical_facility() -> Node3D:
	return _medical_facility if is_instance_valid(_medical_facility) and not _medical_facility.is_queued_for_deletion() else null


# 断开信号并立即脱离树、排队释放医疗设施节点，不影响工作台等其他设施。
func clear_medical_facility() -> void:
	if is_instance_valid(_medical_facility):
		if _medical_facility.interaction_requested.is_connected(_on_medical_requested.bind(_medical_facility)):
			_medical_facility.interaction_requested.disconnect(_on_medical_requested.bind(_medical_facility))
		var parent := _medical_facility.get_parent()
		if parent != null:
			parent.remove_child(_medical_facility)
		_medical_facility.queue_free()
	_medical_facility = null


# 仅 INITIAL 房创建一次撤离升降梯设施；其余房型清理后返回成功。
func _setup_extraction_facility() -> bool:
	_clear_extraction_facility()
	if room_data.room_type != RoomData.RoomType.INITIAL:
		return true
	if not is_instance_valid(extraction_facility_mount) or extraction_facility_scene == null:
		push_error("[BattleRoom] 初始房组装失败：缺少撤离设施挂载点或场景。")
		return false
	var candidate := extraction_facility_scene.instantiate()
	if not candidate is Node3D or candidate.get_script() != preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/ExtractionFacility.gd") or not candidate.validate_configuration():
		if candidate != null:
			candidate.free()
		push_error("[BattleRoom] 初始房组装失败：撤离设施场景或交互配置无效。")
		return false
	_extraction_facility = candidate
	extraction_facility_mount.add_child(candidate)
	candidate.interaction_requested.connect(_on_extraction_requested.bind(candidate))
	return true


# 本房只上报自己当前拥有的撤离设施意图。
func _on_extraction_requested(facility: Node3D) -> void:
	if is_instance_valid(facility) and get_extraction_facility() == facility:
		extraction_requested.emit(room_data, facility)


# 查询当前 INITIAL 房拥有的有效撤离设施，非初始或未就绪返回 null。
func get_extraction_facility() -> Node3D:
	if not is_assembled or room_data == null or room_data.room_type != RoomData.RoomType.INITIAL:
		return null
	return _extraction_facility if is_instance_valid(_extraction_facility) else null


# 立即脱离树并释放撤离设施节点。
func _clear_extraction_facility() -> void:
	if is_instance_valid(_extraction_facility):
		var parent := _extraction_facility.get_parent()
		if parent != null:
			parent.remove_child(_extraction_facility)
		_extraction_facility.queue_free()
	_extraction_facility = null


# 实例化预制体到挂载点（先清空旧挂载子节点），失败返回 false 由上层回滚。
func _mount_scene(parent_node: Node3D, scene_to_instantiate: PackedScene, component_name: String) -> bool:
	if not is_instance_valid(parent_node) or scene_to_instantiate == null:
		push_error("[BattleRoom] %s组装失败：必需节点或场景缺失。" % component_name)
		return false
	var instance := scene_to_instantiate.instantiate()
	if not instance is Node3D:
		if instance != null:
			instance.free()
		push_error("[BattleRoom] %s组装失败：场景根节点不是 Node3D。" % component_name)
		return false
	_clear_children(parent_node)
	parent_node.add_child(instance)
	return true


# 失败回滚：清理设施、结构与敌视图节点，复位装配状态。
func _clear_partial_assembly() -> void:
	clear_workbench_facility()
	clear_medical_facility()
	_clear_extraction_facility()
	clear_loot_chests()
	if is_instance_valid(cells_root):
		_clear_children(cells_root)
	if is_instance_valid(enemy_root):
		_clear_children(enemy_root)
		enemy_root.visible = true
	is_assembled = false


# 立即把子节点移出场景树并排队释放，避免半帧残留碰撞或显示。
func _clear_children(parent_node: Node3D) -> void:
	if not is_instance_valid(parent_node):
		return
	for child in parent_node.get_children():
		parent_node.remove_child(child)
		child.queue_free()


# 方向枚举映射到单元结构模板的墙挂载节点名。
func _wall_mount_name(dir: int) -> String:
	match dir:
		RoomData.Direction.NORTH:
			return "NorthWall"
		RoomData.Direction.EAST:
			return "EastWall"
		RoomData.Direction.SOUTH:
			return "SouthWall"
		RoomData.Direction.WEST:
			return "WestWall"
	return ""


# 实例节点稳定命名（含唯一 instance_id）。
static func _enemy_node_name(instance_id: int) -> String:
	return "EnemyInstance_%d" % instance_id
