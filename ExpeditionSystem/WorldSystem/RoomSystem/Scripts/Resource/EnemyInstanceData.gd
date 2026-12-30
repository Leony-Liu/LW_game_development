## 表示一次远征中某个网格中心的具体敌人实例及其生命周期状态。
## 实例身份与模板 enemy_id 分离，状态只经所属 RoomData 的方法迁移。
extends RefCounted

enum State {
	ALIVE = 0,
	ENGAGED = 1,
	DEAD = 2,
}

var instance_id: int = 0
var room_id: int = -1
var cell: Vector2i = Vector2i.ZERO
var enemy_id: int = -1
var _state: int = State.ALIVE


# 构造独立敌人实例，初始状态为 ALIVE。
func _init(p_instance_id: int = 0, p_room_id: int = -1, p_cell: Vector2i = Vector2i.ZERO, p_enemy_id: int = -1) -> void:
	instance_id = p_instance_id
	room_id = p_room_id
	cell = p_cell
	enemy_id = p_enemy_id
	_state = State.ALIVE


# 返回当前生命周期状态枚举值。
func get_state() -> int:
	return _state


# 敌人是否仍存活（未进入 DEAD，ENGAGED 战斗中也视为存活）。
func is_alive() -> bool:
	return _state != State.DEAD


# 敌人当前是否可被新的探索遭遇选择（仅 ALIVE）。
func is_available_for_encounter() -> bool:
	return _state == State.ALIVE


# 由所属 RoomData 调用：将可用敌人锁定为交战状态。
func _mark_engaged() -> bool:
	if _state != State.ALIVE:
		return false
	_state = State.ENGAGED
	return true


# 由所属 RoomData 调用：在未开放战斗的准备失败时恢复为可遭遇存活状态（幂等）。
func _release_to_alive() -> bool:
	if _state == State.ALIVE:
		return true
	if _state != State.ENGAGED:
		return false
	_state = State.ALIVE
	return true


# 由所属 RoomData 调用：权威胜利后将交战敌人标记为死亡（幂等）。
func _mark_dead() -> bool:
	if _state == State.DEAD:
		return true
	if _state != State.ENGAGED:
		return false
	_state = State.DEAD
	return true
