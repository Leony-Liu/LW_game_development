## 远征调试渲染适配器，管理独立环境副本和指定模型的表面覆盖。
## 只订阅标记对象的生命周期，不在每帧遍历房间。
extends RefCounted

const Preset = preload("res://addons/runtime_tuner/TuningPreset.gd")
const ComicPost = preload("res://addons/runtime_tuner/ComicPostEffect.gd")
const HandOverlay = preload("res://ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/FirstPersonHands.gd")
var _hands: HandOverlay
const TOON = preload("res://Arts/Shader/Toon/StylizedToon.gdshader")
const GROUPS := [&"tuner_geometry", &"tuner_shaft", &"tuner_lantern"]

var _world: Node
var _host: WorldEnvironment
var _original: Environment
var _env: Environment
var _original_compositor: Compositor
var _post: ComicPost
var _lantern: OmniLight3D
var _controller: LanternController
var _definitions: Dictionary = {}
var _values: Dictionary = {}
var _materials: Dictionary = {}
var _surfaces: Dictionary = {}
var _shafts: Dictionary = {}

# 在首次闪烁前记录提灯，后续只通过控制器更新闪烁基准。
func initialize(world_root: Node, world_environment: WorldEnvironment) -> bool:
	if not world_root or not world_environment or not world_environment.environment:
		return false
	_world = world_root
	_host = world_environment
	for node: Node in _world.get_tree().get_nodes_in_group("tuner_lantern"):
		if _world.is_ancestor_of(node):
			_lantern = node as OmniLight3D
			_controller = node.get_parent() as LanternController
			break
	if not _lantern or not _controller or _controller.lantern_light != _lantern:
		return false
	_original = _host.environment
	_env = _original.duplicate()
	_host.environment = _env
	for target: Node in _world.get_tree().get_nodes_in_group("tuner_hands"):
		if _world.is_ancestor_of(target):
			_hands = target as HandOverlay
			break
	_define_parameters()
	_original_compositor = _host.compositor
	if RenderingServer.get_rendering_device() and RenderingServer.get_current_rendering_method() == "forward_plus":
		_post = ComicPost.new()
		_post.configure(_values)
		var compositor := Compositor.new()
		var effects: Array[CompositorEffect] = []
		if _original_compositor:
			effects.append_array(_original_compositor.compositor_effects)
		effects.append(_post)
		compositor.compositor_effects = effects
		_host.compositor = compositor
	elif DisplayServer.get_name() != "headless":
		push_warning("[RenderTuning] 漫画后处理需要 Forward+，已保留原画面")
	for group: StringName in GROUPS:
		for node: Node in _world.get_tree().get_nodes_in_group(group):
			_register_target(node)
	_world.get_tree().node_added.connect(_register_target)
	return true

# 所有标签共用同一份显示、校验和重置定义。
func _define_parameters() -> void:
	_add("Shader", "明暗分阶", "enabled", "启用卡通渲染", true)
	_add("Shader", "明暗分阶", "levels", "色阶数量", 5, 2, 12, 1)
	_add("Shader", "明暗分阶", "softness", "边界柔和度", 0.15)
	_add("Shader", "明暗分阶", "blend_amount", "分阶混合强度", 0.85)
	_add("Shader", "明暗分阶", "offset_light", "受光阈值偏移", 0.0, -1)
	_add("Shader", "明暗分阶", "shadow_strength", "阴影强度", 0.65)
	_add("Shader", "明暗分阶", "shadow_tint", "阴影颜色", Color(0.48, 0.56, 0.72))
	_add("Shader", "材质表现", "shine", "高光强度", 0.3, 0, 2)
	_add("Shader", "材质表现", "highlight_width", "高光范围", 0.25)
	_add("Shader", "材质表现", "texture_weight", "纹理强度", 1.0)
	_add("Shader", "材质表现", "saturation", "饱和度", 1.0, 0, 2)
	_add("光照", "环境", "ambient_light_color", "环境光颜色", _env.ambient_light_color)
	_add("光照", "环境", "ambient_light_energy", "环境光强度", _env.ambient_light_energy, 0, 2)
	_add("光照", "随身提灯", "lamp_color", "提灯颜色", _lantern.light_color)
	_add("光照", "随身提灯", "lamp_energy", "提灯亮度", _lantern.light_energy, 0, 10)
	_add("光照", "随身提灯", "lamp_range", "提灯范围", _lantern.omni_range, 0.1, 30)
	_add("光照", "随身提灯", "lamp_falloff", "提灯衰减", _lantern.omni_attenuation, 0.1, 5)
	# 设施可能晚于面板生成，使用初始房场景的参考值。
	_add("光照", "初始房井道", "shaft_energy", "井道灯亮度", 10.0, 0, 30)
	_add("光照", "初始房井道", "shaft_color", "井道灯颜色", Color("b0d9ff"))
	_add("雾效", "空间雾", "fog_enabled", "启用雾效", _env.fog_enabled)
	_add("雾效", "空间雾", "fog_light_color", "雾气颜色", _env.fog_light_color)
	_add("雾效", "空间雾", "fog_density", "雾气密度", _env.fog_density, 0, 0.15, 0.001)
	_add("雾效", "空间雾", "fog_light_energy", "雾气亮度", _env.fog_light_energy, 0, 2)
	_add("雾效", "空间雾", "fog_aerial_perspective", "空中透视", _env.fog_aerial_perspective)
	_add("描边", "墨线", "post_outline", "启用描边", true)
	_add("描边", "墨线", "post_ink", "线条颜色", Color("170f25"))
	_add("描边", "墨线", "post_width", "宽度（像素）", 2, 1, 6, 1)
	_add("描边", "墨线", "post_opacity", "不透明度", 0.92)
	_add("描边", "边缘检测", "post_depth", "深度灵敏度", 0.69)
	_add("描边", "边缘检测", "post_normal", "法线灵敏度", 0.18)
	_add("描边", "边缘检测", "post_luma", "明暗灵敏度", 0.49)
	_add("描边", "边缘检测", "post_distance", "淡出距离（米）", 20, 1, 100, 1)
	_add("描边", "边缘检测", "post_wobble", "笔触扰动", 0.27)
	_add("色阶", "全画面分阶", "post_bands", "启用色阶", true)
	_add("色阶", "全画面分阶", "post_steps", "亮度阶数", 9, 2, 32, 1)
	_add("色阶", "全画面分阶", "post_rgb", "颜色阶数", 12, 2, 64, 1)
	_add("色阶", "全画面分阶", "post_mix", "分阶强度", 0.78)
	_add("色阶", "全画面分阶", "post_soft", "边界柔和度", 0.11)
	_add("色阶", "细节保护", "post_black", "暗部保护", 0.65)
	_add("色阶", "细节保护", "post_white", "高亮保护", 0.92)
	_add("色彩", "冷暖分区", "post_grade", "启用调色", true)
	_add("色彩", "冷暖分区", "post_dark", "暗部颜色", Color("595181"))
	_add("色彩", "冷暖分区", "post_mid", "中间调颜色", Color("e5c49c"))
	_add("色彩", "冷暖分区", "post_light", "亮部颜色", Color("ffce73"))
	_add("色彩", "冷暖分区", "post_balance", "冷暖平衡", 0.0, -0.4, 0.4)
	_add("色彩", "整体调整", "post_amount", "调色强度", 0.82)
	_add("色彩", "整体调整", "post_saturation", "饱和度", 1.45, 0, 3)
	_add("色彩", "整体调整", "post_exposure", "曝光补偿", 0.48, -2, 2)
	_add("色彩", "整体调整", "post_contrast", "对比度", 1.04, 0.5, 1.6)
	for item: Array in HandOverlay.SETTINGS:
		_add("手部", item[0], item[1], item[2], item[3], item[4], item[5], item[6])

# 记录一项原始值与数值边界。
func _add(tab: String, section: String, id: String, label: String, initial: Variant, low := 0.0, high := 1.0, step := 0.01) -> void:
	_definitions[id] = {"id": id, "tab": tab, "section": section, "label": label, "initial": initial, "low": low, "high": high, "step": step}
	_values[id] = initial

# 提供面板构建所需的定义副本。
func get_definitions() -> Dictionary:
	return _definitions.duplicate(true)

# 提供当前参数的独立快照。
func get_values() -> Dictionary:
	return _values.duplicate()

# 只向目标材质或灯光写入变化的字段。
func apply_value(id: String, value: Variant) -> bool:
	if not _definitions.has(id) or not Preset.valid_value(value, _definitions[id]):
		return false
	if _definitions[id].step == 1 and not value is bool:
		value = int(value)
	if _values[id] == value:
		return true
	if id.begins_with("hand_"):
		var candidate := get_values()
		candidate[id] = value
		if not is_instance_valid(_hands) or not _hands.apply_tuning(candidate):
			return false
		_values[id] = value
		return true
	if id.begins_with("post_"):
		_values[id] = value
		if _post:
			_post.configure(_values)
		return true
	match id:
		"enabled":
			_set_toon_enabled(value)
		"lamp_energy", "lamp_range":
			var energy: float = value if id == "lamp_energy" else _values.lamp_energy
			var radius: float = value if id == "lamp_range" else _values.lamp_range
			if not is_instance_valid(_controller) or not _controller.set_debug_light_baseline(energy, radius):
				return false
		"lamp_color":
			_lantern.light_color = value
		"lamp_falloff":
			_lantern.omni_attenuation = value
		"shaft_energy", "shaft_color":
			for light: SpotLight3D in _shafts:
				light.set("light_energy" if id == "shaft_energy" else "light_color", value)
		_:
			if _definitions[id].tab == "Shader":
				for material: ShaderMaterial in _materials.values():
					material.set_shader_parameter(id, value)
			else:
				_env.set(id, value)
	_values[id] = value
	return true

# 预检全部字段；应用中发生失败时回退已修改项。
func apply_preset(values: Dictionary) -> bool:
	if not Preset.validate_values(values, _definitions):
		return false
	var before := get_values()
	for id: String in _definitions:
		if not apply_value(id, values[id]):
			for key: String in before:
				apply_value(key, before[key])
			return false
	return true

# 重置仅改变本次预览，不写磁盘。
func reset_defaults() -> bool:
	var defaults := {}
	for id: String in _definitions:
		defaults[id] = _definitions[id].initial
	return apply_preset(defaults)

# 只处理当前远征下明确标记的模型和井道灯。
func _register_target(node: Node) -> void:
	if not node.is_in_group("tuner_geometry") and not node.is_in_group("tuner_shaft"):
		return
	if not _world.is_ancestor_of(node):
		return
	if node is SpotLight3D:
		_shafts[node] = [node.light_energy, node.light_color]
		node.light_energy = _values.shaft_energy
		node.light_color = _values.shaft_color
	elif node is Node3D:
		var entries: Array = []
		for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			if not mesh.mesh or mesh.material_override:
				continue
			for index: int in mesh.mesh.get_surface_count():
				var source := mesh.get_active_material(index) as StandardMaterial3D
				if not source or source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or source.emission_enabled:
					push_warning("[RenderTuning] 跳过特殊材质 %s" % mesh.name)
					continue
				if not _materials.has(source):
					_materials[source] = _create_toon_material(source)
				var toon: ShaderMaterial = _materials[source]
				entries.append([mesh, index, mesh.get_surface_override_material(index), toon])
				if _values.enabled:
					mesh.set_surface_override_material(index, toon)
		_surfaces[node] = entries
	else:
		return
	node.tree_exiting.connect(_release_target.bind(node), CONNECT_ONE_SHOT)

# 从源材质提取纹理和表面属性，复用同一份运行时材质。
func _create_toon_material(source: StandardMaterial3D) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = TOON
	material.set_shader_parameter("base_map", source.albedo_texture)
	material.set_shader_parameter("tint", source.albedo_color)
	material.set_shader_parameter("metalness", source.metallic)
	material.set_shader_parameter("roughness", source.roughness)
	for id: String in _definitions:
		if _definitions[id].tab == "Shader" and id != "enabled":
			material.set_shader_parameter(id, _values[id])
	return material

# 仅切换实例表面的覆盖引用，不修改 GLB 或共享材质。
func _set_toon_enabled(enabled: bool) -> void:
	for entries: Array in _surfaces.values():
		_switch_surfaces(entries, enabled)

# 恢复时允许子网格已经随场景释放。
func _switch_surfaces(entries: Array, enabled: bool) -> void:
	for entry: Array in entries:
		var mesh: MeshInstance3D = entry[0]
		if is_instance_valid(mesh):
			mesh.set_surface_override_material(entry[1], entry[3] if enabled else entry[2])

# 目标脱离场景树时还原并移除索引，允许重复入树。
func _release_target(node: Node) -> void:
	if _surfaces.has(node):
		_switch_surfaces(_surfaces[node], false)
		_surfaces.erase(node)
	if _shafts.has(node):
		node.set("light_energy", _shafts[node][0])
		node.set("light_color", _shafts[node][1])
		_shafts.erase(node)

# 工具先于世界退出，解除订阅并恢复场景持有的原始资源。
func dispose() -> void:
	var tree := _world.get_tree()
	if tree and tree.node_added.is_connected(_register_target):
		tree.node_added.disconnect(_register_target)
	for node: Node in _surfaces.keys() + _shafts.keys():
		node.tree_exiting.disconnect(_release_target.bind(node))
		_release_target(node)
	if is_instance_valid(_lantern) and is_instance_valid(_controller):
		_controller.set_debug_light_baseline(_definitions.lamp_energy.initial, _definitions.lamp_range.initial)
		_lantern.light_color = _definitions.lamp_color.initial
		_lantern.omni_attenuation = _definitions.lamp_falloff.initial
	_host.environment = _original
	_hands = null
	if _post:
		_host.compositor = _original_compositor
		_post = null
	_materials.clear()
