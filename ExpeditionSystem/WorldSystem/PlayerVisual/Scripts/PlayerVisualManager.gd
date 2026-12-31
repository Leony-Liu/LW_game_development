## 管理探索、战斗准备、战斗与调试模式的玩家控制及相机归属。
## 世界状态只通过此入口切换表现，不直接分散修改子节点。
class_name PlayerVisualManager
extends Node3D

signal encounter_approach_finished(transition_id: int, succeeded: bool)
signal movement_resolved(delta: float, sprinting: bool, moved: bool)

@export_group("子节点引用")
@export var player: PlayerController
@export var head: HeadController
# 可选：缺失时只停用行走晃动。
@export var bob_mount: Node3D
@export var player_camera: Camera3D
# 可选：缺失时停用提灯的俯仰补偿与次级晃动。
@export var lantern_controller: LanternController
# 可选：缺失时只停用调试模式。
@export var debug_free_camera: Camera3D
# 可选：玩家受伤时的独立镜头与屏幕反馈。
@export var damage_feedback: PlayerDamageFeedback

@export_group("遇敌接近运镜")
## 在此组调整原型运镜速度、停距、转向与到位停顿。
@export_range(0.1, 10.0, 0.1) var approach_speed: float = 2.2
@export_range(0.5, 5.0, 0.1) var approach_stop_distance: float = 2.0
@export_range(0.1, 12.0, 0.1) var approach_turn_speed: float = 5.0
@export_range(0.0, 2.0, 0.05) var approach_settle_time: float = 0.15
@export_range(1.0, 30.0, 0.5) var approach_max_duration: float = 8.0

var current_mode: String = "explore"
@export var use_hand_overlay := false
@export var use_sword_overlay: bool = true
@export var hide_hands_in_modal: bool = false
const HandOverlay = preload("res://ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/FirstPersonHands.gd")
const AttackFeedback = preload("res://ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerAttackFeedback.gd")
@onready var _attack := get_node_or_null("PlayerAttackFeedback") as AttackFeedback
var _hands: HandOverlay
var _last_view := Vector2.ZERO
var _active_approach_id: int = -1
var _exploration_input_suspended := false

# 地图只暂时停用输入，不切换模式、相机、反馈或接近生命周期。
func suspend_exploration_input() -> bool:
	if not _validate_required_dependencies() or current_mode != "explore" or _exploration_input_suspended or not player.is_active:
		return false
	_exploration_input_suspended = true
	_set_exploration_controls_active(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true

# 仅释放本次输入挂起；世界转换后不重新激活探索。
func resume_exploration_input(restore_controls: bool) -> void:
	if not _exploration_input_suspended:
		return
	_exploration_input_suspended = false
	if restore_controls and current_mode == "explore" and _validate_required_dependencies():
		_set_exploration_controls_active(true)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# World 通过此查询校验临时输入锁的归属。
func is_exploration_input_suspended() -> bool:
	return _exploration_input_suspended

# 将真实头部俯仰角转交给提灯表现，不读取当前活动相机。
func _process(_delta: float) -> void:
	if is_instance_valid(head) and is_instance_valid(lantern_controller):
		lantern_controller.set_head_pitch(head.rotation.x)
		if _hands:
			var view := Vector2(player.rotation.y, head.rotation.x)
			_hands.update_view(angle_difference(_last_view.x, view.x), view.y - _last_view.y)
			_last_view = view
			var state := lantern_controller.get_light_visual_state()
			_hands.set_lantern_state(state.lit, state.intensity)

# 初始化运动中继并进入探索表现模式。
func _ready() -> void:
	if not _validate_required_dependencies():
		return
	if use_hand_overlay:
		_hands = get_node_or_null("FirstPersonHands") as HandOverlay
		if not _hands or not is_instance_valid(lantern_controller) or not _hands.setup(lantern_controller, use_sword_overlay, hide_hands_in_modal):
			_hands = null
			push_warning("[PlayerVisualManager] 二维前景不可用，沿用三维提灯")
	# 监听 Player 的运动信号
	player.movement_state_changed.connect(_on_player_movement_changed)
	player.movement_resolved.connect(movement_resolved.emit)
	player.approach_progress_changed.connect(_on_approach_progress_changed)
	if not player.cinematic_approach_finished.is_connected(
		_on_cinematic_approach_finished
	):
		player.cinematic_approach_finished.connect(_on_cinematic_approach_finished)
	change_mode("explore")


# 玩家、视角和主相机是所有正式模式的必需依赖。
func _validate_required_dependencies() -> bool:
	if not is_instance_valid(player) or not is_instance_valid(head) or not is_instance_valid(player_camera):
		push_error("PlayerVisualManager: 缺少必需的 player、head 或 player_camera 引用。")
		return false
	return true

## 切换控制、相机与鼠标模式；未知模式会明确失败。
func change_mode(mode: String) -> bool:
	if not _validate_required_dependencies():
		return false
	var next_mode := mode.to_lower()
	if next_mode in ["debug", "调试"] and (
		not is_instance_valid(debug_free_camera) or not debug_free_camera.has_method("set_active")
	):
		push_warning("PlayerVisualManager: 未配置可用调试相机，保持当前模式。")
		return false
	if (
		next_mode in ["explore", "探索", "preparing_battle", "modal", "debug", "调试"]
		and is_instance_valid(damage_feedback)
	):
		damage_feedback.cancel_feedback()

	match next_mode:
		"explore", "探索":
			cancel_encounter_approach()
			_set_exploration_controls_active(true)
			_set_player_camera_active(true)
			_set_debug_active(false)
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			next_mode = "explore"

		"preparing_battle", "battle", "modal":
			if next_mode in ["battle", "modal"]:
				cancel_encounter_approach()
			_set_exploration_controls_active(false)
			_set_player_camera_active(true)
			_set_debug_active(false)
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

		"debug", "调试":
			cancel_encounter_approach()
			# 同步自由相机的世界坐标与视角至当前玩家眼睛所在位置
			if player_camera and debug_free_camera:
				debug_free_camera.global_transform = player_camera.global_transform

			_set_exploration_controls_active(false)
			_set_player_camera_active(false)
			_set_debug_active(true)
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			next_mode = "debug"

		_:
			push_error("PlayerVisualManager: 未知控制模式 '%s'。" % mode)
			return false

	if next_mode != "battle":
		cancel_attack_feedback()
	current_mode = next_mode
	if _hands:
		_hands.set_mode(current_mode)
	_exploration_input_suspended = false
	return true


# 转发攻击动作，缺少可选表现时由调用方立即完成。
func show_attack_feedback(execution_id: int, wait_recovery: bool, completion: Callable) -> bool:
	if current_mode != "battle" or not is_instance_valid(_attack) or not _hands:
		return false
	return _attack.play_attack(execution_id, wait_recovery, completion)


# 快速连打只收回姿势，不截断仍在衰减的命中声。
func interrupt_attack_recovery() -> void:
	if is_instance_valid(_attack):
		_attack.interrupt_recovery()


# 离开战斗时复位攻击镜头并停声。
func cancel_attack_feedback() -> void:
	if is_instance_valid(_attack):
		_attack.cancel_feedback()


# 战斗事件只调用表现接口，不修改玩家运动或属性。
func show_damage_feedback(on_completed: Callable = Callable()) -> bool:
	if is_instance_valid(damage_feedback) and current_mode == "battle":
		return damage_feedback.play_damage(on_completed)
	return false


# 战斗取消或重开时撤销独立镜头和屏幕反馈。
func cancel_damage_feedback() -> void:
	if is_instance_valid(damage_feedback):
		damage_feedback.cancel_feedback()


# World 初始化失败时停用探索输入；下次进入 explore 会按原路径恢复。
func suspend_after_world_initialization_failure() -> void:
	_exploration_input_suspended = false
	cancel_encounter_approach()
	if is_instance_valid(player):
		player.set_active(false)
	if is_instance_valid(head):
		head.set_active(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# 预检正式战斗表现的必需角色与相机依赖。
func can_present_battle() -> bool:
	return _validate_required_dependencies()


# 预检当前玩家、相机与目标能否启动遇敌接近。
func can_start_encounter_approach(target: Node3D) -> bool:
	if not is_instance_valid(player) or not is_instance_valid(head):
		return false
	if not is_instance_valid(player_camera) or not player_camera.is_inside_tree():
		return false
	if not is_instance_valid(target) or not target.is_inside_tree():
		return false
	return not player.is_cinematic_approach_active()


# 用真实玩家与当前第一人称相机启动一次带身份的自动接近。
func start_encounter_approach(target: Node3D, transition_id: int, allow_movement: bool = true) -> bool:
	if current_mode != "preparing_battle":
		return false
	if not can_start_encounter_approach(target) or not player_camera.current:
		return false
	if not player.start_cinematic_approach(
		target,
		head,
		transition_id,
		approach_speed,
		approach_stop_distance,
		approach_turn_speed,
		approach_settle_time,
		approach_max_duration,
		allow_movement
	):
		return false
	_active_approach_id = transition_id
	_on_approach_progress_changed(transition_id, 0.0)
	return true


# 取消当前运镜并使后续旧回调失效。
func cancel_encounter_approach(transition_id: int = -1) -> bool:
	if transition_id >= 0 and transition_id != _active_approach_id:
		return false
	var cancelled := false
	if is_instance_valid(player):
		cancelled = player.cancel_cinematic_approach(transition_id)
	if _hands and _active_approach_id >= 0:
		_hands.set_approach_progress(0.0)
	_active_approach_id = -1
	return cancelled

# 统一启停探索移动和视角输入。
func _set_exploration_controls_active(active: bool) -> void:
	player.set_active(active)
	head.set_active(active)


# 切换玩家相机的当前状态。
func _set_player_camera_active(active: bool) -> void:
	if player_camera:
		player_camera.current = active


# 切换调试自由相机。
func _set_debug_active(active: bool) -> void:
	if debug_free_camera:
		debug_free_camera.current = active
		if debug_free_camera.has_method("set_active"):
			debug_free_camera.set_active(active)

# 将世界层的奔跑资格应用于实际移动，不改变运镜速度。
func set_sprint_allowed(allowed: bool) -> void:
	if is_instance_valid(player):
		player.set_sprint_allowed(allowed)


## 运动中继：把物理层的数值传递给表现层。
func _on_player_movement_changed(delta: float, speed: float, is_on_floor: bool, is_sprinting: bool) -> void:
	if bob_mount and bob_mount.has_method("apply_bob"):
		bob_mount.apply_bob(delta, speed, is_on_floor, is_sprinting)
	if is_instance_valid(lantern_controller):
		lantern_controller.update_movement(delta, speed, is_on_floor, is_sprinting)
	if _hands:
		_hands.update_movement(speed, is_on_floor, is_sprinting)


# 只中继当前运镜的完成结果，旧身份不会推进 World。
func _on_cinematic_approach_finished(approach_id: int, succeeded: bool) -> void:
	if approach_id != _active_approach_id:
		return
	_on_approach_progress_changed(approach_id, 1.0 if succeeded else 0.0)
	_active_approach_id = -1
	encounter_approach_finished.emit(approach_id, succeeded)


# 旧运镜不能覆盖本次换手。
func _on_approach_progress_changed(transition_id: int, progress: float) -> void:
	if transition_id == _active_approach_id and _hands:
		_hands.set_approach_progress(progress)


# 成对更新控制器，不修改自动接近速度。
func set_debug_movement_speeds(walk: float, sprint: float) -> bool:
	if not is_instance_valid(player):
		return false
	player.walk_speed = walk
	player.sprint_speed = sprint
	return true


# 读取当前角色的实际速度。
func get_debug_movement_speeds() -> Dictionary:
	if not is_instance_valid(player):
		return {}
	return {"walk": player.walk_speed, "sprint": player.sprint_speed}
