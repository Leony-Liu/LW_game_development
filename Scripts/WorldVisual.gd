## 场景局部视觉生命周期组件，持有当前世界唯一的 RenderTuning 实例。
## 独立于调试修改器界面运行，在场景退出时恢复环境与渲染资源。
class_name WorldVisual
extends Node

signal visual_initialized(success: bool)

enum VisualProfile {
	EXPEDITION,
	BASE,
}

const RenderTuning = preload("res://addons/runtime_tuner/RenderTuning.gd")
const OWNER_META: StringName = &"_world_visual_owner_id"

@export var world_root: Node
@export var world_environment: WorldEnvironment
@export var visual_profile: VisualProfile = VisualProfile.EXPEDITION

var _render: RenderTuning
var _initialized := false
var _disposed := false
var _initializing := false
var _initialization_complete := false
var _initialization_error := ""


# 在子节点与 WorldEnvironment 就绪后同步初始化一次。
func _ready() -> void:
	if not _initialized and not _disposed:
		initialize()


# 创建并初始化当前世界唯一的渲染适配器，重复成功调用直接返回。
func initialize() -> bool:
	if _initialized:
		return true
	if _disposed:
		_initialization_error = "视觉组件已释放"
		return false
	if _initializing:
		return false
	_initializing = true
	_initialization_error = ""

	if not is_instance_valid(world_root) or not world_root.is_inside_tree():
		return _fail_initialization("缺少有效世界根节点")
	if not is_instance_valid(world_environment) or world_environment.environment == null:
		return _fail_initialization("缺少 WorldEnvironment 或 Environment 资源")
	if world_environment.has_meta(OWNER_META) and int(world_environment.get_meta(OWNER_META)) != get_instance_id():
		return _fail_initialization("该 WorldEnvironment 已由其他 WorldVisual 管理")

	world_environment.set_meta(OWNER_META, get_instance_id())
	var candidate: RenderTuning = RenderTuning.new()
	if not candidate.initialize(world_root, world_environment, int(visual_profile)):
		candidate.dispose()
		_clear_owner_meta()
		_render = null
		return _fail_initialization("RenderTuning 初始化失败")

	_render = candidate
	_initializing = false
	_initialized = true
	_initialization_complete = true
	print("[WorldVisual] 视觉初始化完成 profile=%d" % int(visual_profile))
	visual_initialized.emit(true)
	return true


# 返回当前视觉能力是否有效。
func is_initialized() -> bool:
	return _initialized and _render != null


# 返回本次初始化流程是否已结束（含失败），供修改器判断是否需要等待信号。
func is_initialization_complete() -> bool:
	return _initialization_complete or _disposed


# 返回最近一次初始化失败原因，未失败为空串。
func get_initialization_error() -> String:
	return _initialization_error


# 返回当前场景视觉配置类型。
func get_visual_profile() -> VisualProfile:
	return visual_profile


# 返回视觉参数定义副本。
func get_visual_definitions() -> Dictionary:
	return _render.get_definitions() if is_initialized() else {}


# 返回当前视觉参数副本。
func get_visual_values() -> Dictionary:
	return _render.get_values() if is_initialized() else {}


# 校验并应用单项视觉参数。
func apply_visual_value(id: String, value: Variant) -> bool:
	return is_initialized() and _render.apply_value(id, value)


# 整套应用已校验的视觉预设，失败自动回滚。
func apply_visual_preset(values: Dictionary) -> bool:
	return is_initialized() and _render.apply_preset(values)


# 恢复当前场景正式视觉默认值，不写磁盘预设。
func reset_visual_defaults() -> bool:
	return is_initialized() and _render.reset_defaults()


# 返回当前场景实际支持的视觉能力与计数快照。
func get_visual_capabilities() -> Dictionary:
	return _render.get_capabilities() if _render != null else {"initialized": false, "post_process": false}


# 仅向调试修改器共享内部渲染实例引用，调用方不得释放其生命周期。
func get_render_tuning() -> RenderTuning:
	return _render


# 幂等释放渲染实例并清理本组件持有的环境归属标记。
func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	_initialized = false
	_initializing = false
	_initialization_complete = true
	if _render != null:
		_render.dispose()
		_render = null
	_clear_owner_meta()


# 场景退出时释放视觉资源。
func _exit_tree() -> void:
	dispose()


func _fail_initialization(reason: String) -> bool:
	_initializing = false
	_initialized = false
	_initialization_complete = true
	_initialization_error = reason
	# 环境归属标记只在失败时由当前实例清理。
	_clear_owner_meta()
	push_error("[WorldVisual] 视觉初始化失败：" + reason)
	visual_initialized.emit(false)
	return false


func _clear_owner_meta() -> void:
	if is_instance_valid(world_environment) and world_environment.has_meta(OWNER_META):
		if int(world_environment.get_meta(OWNER_META)) == get_instance_id():
			world_environment.remove_meta(OWNER_META)
