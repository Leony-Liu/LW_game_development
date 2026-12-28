## 管理门体动画和范围交互，并在开门完成时上报事件。
## 保留开门发起位置，避免动画期间穿门导致进入方向反转。
class_name Door
extends Node3D

signal door_opened(door:Node3D)

@export_group("节点引用")
## 包含 Mesh 和碰撞箱的门体实体
@export var door_body: StaticBody3D
## 固定的检测区域
@export var interaction_area: Area3D

@export_group("开门参数")
## 自动关门的距离阈值（单位：米）
@export var auto_close_distance: float = 2.0

# 状态变量
var is_open: bool = false
var is_animating: bool = false
var current_player: CharacterBody3D = null
var _opening_player_position: Vector3 = Vector3.INF
var _external_dispatch := false
var _interaction_player_ref: WeakRef

@onready var _animation_player: AnimationPlayer = $AnimationPlayer

# World 通过 DoorSet 下发唯一玩家；独立场景保留原按键路径。
func configure_interaction_dispatch(player: CharacterBody3D) -> void:
	_external_dispatch = true
	_interaction_player_ref = weakref(player) if is_instance_valid(player) else null
	current_player = null

# 仲裁使用真实重叠，不接受其他物理体或动画中的门。
func can_interact(player: CharacterBody3D) -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and not is_open and not is_animating and is_instance_valid(player) and is_instance_valid(interaction_area) and (not _external_dispatch or (_interaction_player_ref != null and _interaction_player_ref.get_ref() == player)) and interaction_area.overlaps_body(player)

# 记录交互玩家并启动开门。
func request_interaction(player: CharacterBody3D) -> bool:
	if not can_interact(player):
		return false
	current_player = player
	open_door()
	return true


# 连接动画完成通知与固定区域的进入、退出信号。
func _ready() -> void:
	if not door_body:
		door_body = $StaticBody3D
	if not interaction_area:
		interaction_area = $InteractionArea

	_animation_player.animation_finished.connect(_on_animation_finished)

	# 动态连接检测区域信号
	if interaction_area:
		interaction_area.body_entered.connect(_on_interaction_area_body_entered)
		interaction_area.body_exited.connect(_on_interaction_area_body_exited)


func _unhandled_input(event: InputEvent) -> void:
	if _external_dispatch:
		return
	# 门处于关闭状态、玩家在交互范围内、按 F 键触发开门
	if not is_open and not is_animating and is_instance_valid(current_player):
		if event is InputEventKey and not event.echo and event.is_action_pressed("interact"):
			open_door()
			get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	# 门打开后持续检测：当玩家与门的水平距离超过 2m 时自动关门
	if is_open and not is_animating:
		if is_instance_valid(current_player):
			var door_pos_2d := Vector2(global_position.x, global_position.z)
			var player_pos_2d := Vector2(current_player.global_position.x, current_player.global_position.z)
			var distance := door_pos_2d.distance_to(player_pos_2d)

			if distance > auto_close_distance:
				close_door()
		else:
			# 玩家已完全离开检测体且指针为空，直接关门
			close_door()


# 记录交互发起位置，播放沿门局部 X 轴展开的动画。
func open_door() -> void:
	_opening_player_position = current_player.global_position if is_instance_valid(current_player) else Vector3.INF
	is_animating = true
	_animation_player.play(&"open")


# 提供本次交互的发起位置；无交互者的程序调用不提供位置。
func get_opening_player_position() -> Vector3:
	return _opening_player_position


# 播放闭门动画，结束前继续锁定交互。
func close_door() -> void:
	is_animating = true
	is_open = false
	_animation_player.play(&"close")


# 门扇和碰撞到达终点后解除动画锁，开门时通知 World。
func _on_animation_finished(animation_name: StringName) -> void:
	if animation_name != &"open" and animation_name != &"close":
		return
	is_animating = false
	if animation_name == &"open":
		is_open = true
		door_opened.emit(self)


# ==============================================================================
# 检测区域触发逻辑
# ==============================================================================

func _on_interaction_area_body_entered(body: Node3D) -> void:
	if _external_dispatch and (_interaction_player_ref == null or _interaction_player_ref.get_ref() != body):
		return
	if body is CharacterBody3D:
		current_player = body


func _on_interaction_area_body_exited(body: Node3D) -> void:
	if body == current_player:
		# 玩家走出检测区，清空引用；若门开着，_process 会立即将其关闭
		current_player = null
