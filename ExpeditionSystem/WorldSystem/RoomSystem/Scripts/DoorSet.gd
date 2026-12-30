## 根据地图门连接数据装配唯一 Door 实例，并向 World 中继门打开通知。
## 本层只负责门节点生命周期与位置/朝向，不决定战斗遭遇。
class_name DoorSet
extends Node3D

signal door_opened_relay(door: Node3D)

const MapContracts = preload("res://ExpeditionSystem/Scripts/WorldMapContracts.gd")

@export_group("场景预制体")
@export var door_scene: PackedScene
var _interaction_player_ref: WeakRef


# 由 World 注入真实玩家，新建门只使用共享派发入口。
func configure_interaction_player(player: CharacterBody3D) -> bool:
	if not is_instance_valid(player):
		push_error("[DoorSet] 交互配置失败：缺少真实玩家。")
		return false
	_interaction_player_ref = weakref(player)
	return true


# 查询现有门节点中可对指定玩家交互的候选，不维护第二份注册表。
func get_interaction_candidates(player: CharacterBody3D) -> Array[Door]:
	var candidates: Array[Door] = []
	for child in get_children():
		if child is Door and child.can_interact(player):
			candidates.append(child)
	return candidates


# 接收地图门字典（Vector2 世界位置 → DoorLinkData）并装配门；任一失败撤回本批。
func build_doors(blueprint: Dictionary) -> bool:
	clear_doors()
	var doors_value: Variant = blueprint.get("doors")
	if not doors_value is Dictionary:
		push_error("DoorSet ： 门组装失败：地图缺少有效门数据。")
		return false
	var doors: Dictionary = doors_value
	if not doors.is_empty() and door_scene == null:
		push_error("DoorSet ： 门组装失败：缺少 door_scene。")
		return false
	print("DoorSet ： 开始组装门，数量：%d。" % doors.size())
	for door_key: Variant in doors.keys():
		if not (door_key is Vector2):
			return _fail_build("门字典键不是 Vector2 世界位置。")
		var link := doors[door_key] as MapContracts.DoorLinkData
		if link == null or not link.is_valid() or link.world_position != door_key:
			return _fail_build("门连接 DoorLinkData 无效或与键坐标不一致。")
		var candidate := door_scene.instantiate()
		var door_instance: Door = candidate as Door
		if door_instance == null:
			if candidate != null:
				candidate.free()
			return _fail_build("door_scene 根节点不是 Door。")
		if not is_instance_valid(door_instance.door_body) or not is_instance_valid(door_instance.interaction_area):
			door_instance.free()
			return _fail_build("Door 缺少门体或交互区域引用。")
		add_child(door_instance)
		if _interaction_player_ref != null:
			door_instance.configure_interaction_dispatch(_interaction_player_ref.get_ref())
		door_instance.position = Vector3(link.world_position.x, 0.0, link.world_position.y)
		door_instance.rotation.y = deg_to_rad(90.0) if link.orientation == "horizontal" else 0.0
		door_instance.door_opened.connect(func(d): door_opened_relay.emit(d))
	print("DoorSet ： 门组装完成，数量：%d。" % get_child_count())
	return true


# 报告失败并撤下本批全部门。
func _fail_build(reason: String) -> bool:
	push_error("DoorSet ： 门组装失败：" + reason)
	clear_doors()
	return false


# 清空全部已装配门（立即移出树，排队释放）。
func clear_doors() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
