## 按逻辑房内的实体墙段生成普通宝箱，只负责位置与朝向。
## 使用独立随机流，不修改地图拓扑、敌人、设施或物资内容。
extends RefCounted

const Grid = preload("res://ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd")
const Chest = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/LootChestData.gd")
const WALL_CHANCE := 10
const SLOT_OFFSET := 3.5
# 墙内面 6.88，箱深半径 0.44，留 0.19 米；地板碰撞顶面为 0.04。
const WALL_DISTANCE := 6.25


# 按已排序占格及固定方向枚举，每个墙段只判定一次。
static func generate_for_room(room: RoomData, map_seed: int) -> Array[Chest]:
	var entries: Array[Chest] = []
	if room.room_type != RoomData.RoomType.NORMAL:
		return entries
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed ^ 0x45ac1773 ^ (room.room_id * 0x9e3779b1)
	for cell in room.get_occupied_cells():
		for direction in range(RoomData.Direction.NORTH, RoomData.Direction.WEST + 1):
			var edge := room.get_edge_type(cell, direction)
			if edge != RoomData.EdgeType.SOLID_WALL and edge != RoomData.EdgeType.DOOR_WALL:
				continue
			var count := _roll_count(edge, rng)
			if count == 0:
				continue
			for slot in _select_slots(edge, count, rng):
				var origin := Grid.cell_to_room_local_origin(cell, room.anchor_cell)
				entries.append(Chest.new(room.room_id, cell, direction, slot, _build_transform(origin, direction, slot)))
	return entries


# 先决定是否生成，再按门墙 70/30、实墙 60/30/10 决定数量。
static func _roll_count(edge: int, rng: RandomNumberGenerator) -> int:
	if rng.randi_range(0, 99) >= WALL_CHANCE:
		return 0
	var roll := rng.randi_range(0, 99)
	if edge == RoomData.EdgeType.DOOR_WALL:
		return 1 if roll < 70 else 2
	return 1 if roll < 60 else (2 if roll < 90 else 3)


# 无放回抽取，门墙永久排除中央通道。
static func _select_slots(edge: int, count: int, rng: RandomNumberGenerator) -> Array[int]:
	var slots: Array[int] = [-1, 1]
	if edge == RoomData.EdgeType.SOLID_WALL:
		slots.append(0)
	while slots.size() > count:
		slots.remove_at(rng.randi_range(0, slots.size() - 1))
	return slots


# 模型锁扣在局部 +Z，旋转后始终面向所在格内部。
static func _build_transform(origin: Vector3, direction: int, slot: int) -> Transform3D:
	var step := Grid.dir_step(direction)
	var inward := -Vector3(step.x, 0, step.y)
	var basis := Basis(Vector3.UP.cross(inward), Vector3.UP, inward)
	return Transform3D(basis, origin + basis * Vector3(slot * SLOT_OFFSET, 0.04, -WALL_DISTANCE))
