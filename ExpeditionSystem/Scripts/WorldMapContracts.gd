## 定义 M01 多格地图、门连接、遭遇请求与发现地图快照的结构化契约。
## 纯数据包与校验，不持有场景节点、管理器引用或共享可变容器。
extends RefCounted

const Grid = preload("res://ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd")


# 一扇外部连接门的静态装配数据，绑定唯一一条相邻格边与两侧逻辑房。
class DoorLinkData:
	extends RefCounted
	var door_id: int
	var cell_a: Vector2i
	var cell_b: Vector2i
	var room_id_a: int
	var room_id_b: int
	var world_position: Vector2
	var orientation: String

	# 写入完整门连接字段；两侧约定 room_id_a < room_id_b 且 cell_a 属于 room_id_a。
	func _init(
		p_door_id: int,
		p_cell_a: Vector2i,
		p_cell_b: Vector2i,
		p_room_a: int,
		p_room_b: int,
		p_world_pos: Vector2,
		p_orientation: String
	) -> void:
		door_id = p_door_id
		cell_a = p_cell_a
		cell_b = p_cell_b
		room_id_a = p_room_a
		room_id_b = p_room_b
		world_position = p_world_pos
		orientation = p_orientation

	# 校验门身份、相邻格关系、房序与位置/朝向一致性。
	func is_valid() -> bool:
		if door_id < 0 or room_id_a < 0 or room_id_b <= room_id_a:
			return false
		if cell_a == cell_b:
			return false
		if absi(cell_b.x - cell_a.x) + absi(cell_b.y - cell_a.y) != 1:
			return false
		if not world_position.is_finite():
			return false
		if orientation not in ["horizontal", "vertical"]:
			return false
		return orientation == Grid.door_orientation(cell_a, cell_b) and world_position == Grid.door_world_position(cell_a, cell_b)


# 一次具体敌人实例遭遇的请求/关联包，含单调请求身份与房间/实例/模板/格信息。
class EncounterRequest:
	extends RefCounted
	var request_id: int
	var room_id: int
	var enemy_instance_id: int
	var enemy_id: int
	var cell: Vector2i

	# 构造遭遇请求包；字段在创建后不修改。
	func _init(
		p_request_id: int = 0,
		p_room_id: int = -1,
		p_enemy_instance_id: int = 0,
		p_enemy_id: int = -1,
		p_cell: Vector2i = Vector2i.ZERO
	) -> void:
		request_id = p_request_id
		room_id = p_room_id
		enemy_instance_id = p_enemy_instance_id
		enemy_id = p_enemy_id
		cell = p_cell

	# 校验必填标识均为正且房 ID 非负。
	func is_valid() -> bool:
		return request_id > 0 and room_id >= 0 and enemy_instance_id > 0 and enemy_id > 0


# 固定调试/测试布局中一个逻辑房的放置规格（深拷贝输入容器）。
class RoomPlacementSpec:
	extends RefCounted
	var room_type: int
	var cells: Array[Vector2i]
	var anchor_cell: Vector2i
	var enemy_ids_by_cell: Dictionary

	# enemy_ids_by_cell 值为 -1 表示该格明确无敌、正整数为指定模板 ID、缺键为按蓝图随机。
	func _init(
		p_type: int = 1,
		p_cells: Array[Vector2i] = [],
		p_anchor: Vector2i = Vector2i.ZERO,
		p_enemy_map: Dictionary = {}
	) -> void:
		room_type = p_type
		cells = p_cells.duplicate()
		anchor_cell = p_anchor
		enemy_ids_by_cell = p_enemy_map.duplicate(true)

	# 校验占格非空、锚点在占格内且显式敌配置键值合法。
	func is_valid() -> bool:
		if room_type < 0 or cells.is_empty() or not cells.has(anchor_cell):
			return false
		for key: Variant in enemy_ids_by_cell.keys():
			if not (key is Vector2i) or not cells.has(key):
				return false
			var value: Variant = enemy_ids_by_cell[key]
			if not (value is int) or (int(value) != -1 and int(value) <= 0):
				return false
		return true


# 单个已发现房间在地图 UI 中的独立快照视图。
class MapRoomSnapshot:
	extends RefCounted
	var room_id: int
	var cells: Array[Vector2i]
	var anchor_cell: Vector2i
	var is_initial: bool

	# 复制占格数组，确保与 World 内部数组不共享引用。
	func _init(p_room_id: int, p_cells: Array[Vector2i], p_anchor: Vector2i, p_is_initial: bool) -> void:
		room_id = p_room_id
		cells = p_cells.duplicate()
		anchor_cell = p_anchor
		is_initial = p_is_initial


# 远征地图完整只读展示快照：只包含已发现房间格集与实际占用格。
class ExpeditionMapSnapshot:
	extends RefCounted
	var rooms: Array
	var player_cell: Vector2i
	var has_player_cell: bool
	var initial_cell: Vector2i
	var has_initial: bool
	var cell_size_meters: float

	# 构造快照并复制外层房间数组（各 MapRoomSnapshot 已各自持有独立 cells）。
	func _init(
		p_rooms: Array = [],
		p_player_cell: Vector2i = Vector2i(2147483647, 2147483647),
		p_has_player_cell: bool = false,
		p_initial_cell: Vector2i = Vector2i(2147483647, 2147483647),
		p_has_initial: bool = false,
		p_cell_size_meters: float = 15.2
	) -> void:
		rooms = p_rooms.duplicate()
		player_cell = p_player_cell
		has_player_cell = p_has_player_cell
		initial_cell = p_initial_cell
		has_initial = p_has_initial
		cell_size_meters = p_cell_size_meters
