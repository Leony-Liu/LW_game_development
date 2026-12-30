## 提供远征地图统一的网格尺寸、坐标换算与方向步向量。
## 纯静态数学工具，不依赖 RoomData、场景树或 Autoload。
extends RefCounted

const CELL_SIZE: float = 15.2
const INVALID_CELL: Vector2i = Vector2i(2147483647, 2147483647)


# 方向枚举值对应 NORTH=1(-Z)、SOUTH=2(+Z)、EAST=3(+X)、WEST=4(-X)。
static func dir_step(dir: int) -> Vector2i:
	match dir:
		1:
			return Vector2i(0, -1)
		2:
			return Vector2i(0, 1)
		3:
			return Vector2i(1, 0)
		4:
			return Vector2i(-1, 0)
	return Vector2i.ZERO


# 由单位格步向量反查方向枚举值。
static func dir_from_step(step: Vector2i) -> int:
	if step == Vector2i(0, -1):
		return 1
	if step == Vector2i(0, 1):
		return 2
	if step == Vector2i(1, 0):
		return 3
	if step == Vector2i(-1, 0):
		return 4
	return 0


# 返回正交方向的反方向枚举值。
static func opposite_dir(dir: int) -> int:
	match dir:
		1:
			return 2
		2:
			return 1
		3:
			return 4
		4:
			return 3
	return 0


# 判断是否为四个基本正交方向之一。
static func is_cardinal_dir(dir: int) -> bool:
	return dir >= 1 and dir <= 4


# 由世界位置换算所属网格坐标，格中心覆盖半开区间 [中心-半格, 中心+半格)。
static func world_to_cell(world_pos: Vector3) -> Vector2i:
	return Vector2i(
		floori(world_pos.x / CELL_SIZE + 0.5),
		floori(world_pos.z / CELL_SIZE + 0.5)
	)


# 返回格心的世界水平坐标 (X, Z)。
static func cell_to_world_xz(cell: Vector2i) -> Vector2:
	return Vector2(float(cell.x) * CELL_SIZE, float(cell.y) * CELL_SIZE)


# 返回格心的三维世界原点坐标（地面基准 y=0）。
static func cell_to_world_origin(cell: Vector2i) -> Vector3:
	return Vector3(float(cell.x) * CELL_SIZE, 0.0, float(cell.y) * CELL_SIZE)


# 返回指定格相对于房间锚定格的局部原点偏移。
static func cell_to_room_local_origin(cell: Vector2i, anchor_cell: Vector2i) -> Vector3:
	return Vector3(
		float(cell.x - anchor_cell.x) * CELL_SIZE,
		0.0,
		float(cell.y - anchor_cell.y) * CELL_SIZE
	)


# 返回两个四邻格共享边的中点世界 XZ 坐标。
static func door_world_position(cell_a: Vector2i, cell_b: Vector2i) -> Vector2:
	return (cell_to_world_xz(cell_a) + cell_to_world_xz(cell_b)) * 0.5


# 返回门朝向字符串：东西边界为 horizontal（门绕 Y 转 90°），南北边界为 vertical。
static func door_orientation(cell_a: Vector2i, cell_b: Vector2i) -> String:
	return "horizontal" if cell_a.x != cell_b.x else "vertical"
