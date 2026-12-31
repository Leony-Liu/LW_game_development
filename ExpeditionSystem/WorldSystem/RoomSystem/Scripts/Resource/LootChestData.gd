## 单个沿墙宝箱的稳定身份和房间局部变换。
## 仅在本局使用，场景重建时不依赖节点序号。
extends RefCounted

var room_id: int
var cell: Vector2i
var direction: int
var slot: int
var local_transform: Transform3D

# 首开时绑定本局货物容器，空箱也保留归属，重开不补货。
var cargo_id := 0
var instances: Dictionary[int, StringName] = {}
var supply_pending := false


# 位置编号 -1、0、1 对应沿墙负向偏移、中央与正向偏移。
func _init(room: int, occupied: Vector2i, wall: int, index: int, placement: Transform3D) -> void:
	room_id = room
	cell = occupied
	direction = wall
	slot = index
	local_transform = placement


# 逻辑房、格坐标、墙朝向和位置共同构成稳定标识。
func get_id() -> String:
	return "Chest_%d_%d_%d_%d_%d" % [room_id, cell.x, cell.y, direction, slot]
