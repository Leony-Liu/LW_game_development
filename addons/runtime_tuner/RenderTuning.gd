## 场景视觉渲染适配器，管理独立环境副本、Toon 表面覆盖、漫画后处理与灯光参数。
## 只订阅所属世界标记对象的生命周期，不在每帧遍历场景树。
extends RefCounted

const Preset = preload("res://addons/runtime_tuner/TuningPreset.gd")
const ComicPost = preload("res://addons/runtime_tuner/ComicPostEffect.gd")
const HandOverlay = preload("res://ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/FirstPersonHands.gd")
const TOON = preload("res://Arts/Shader/Toon/StylizedToon.gdshader")
const PROFILE_EXPEDITION := 0
const PROFILE_BASE := 1
const GROUPS := [&"tuner_geometry", &"tuner_shaft"]
const BASE_LIGHT_GROUP := &"tuner_base_light"

var _hands: HandOverlay
var _world: Node
var _host: WorldEnvironment
var _tree: SceneTree
var _original: Environment
var _env: Environment
var _original_compositor: Compositor
var _runtime_compositor: Compositor
var _post: ComicPost
var _lantern: OmniLight3D
var _controller: LanternController
var _lantern_original: Dictionary = {}
var _definitions: Dictionary = {}
var _values: Dictionary = {}
var _materials: Dictionary = {}
var _surfaces: Dictionary = {}
var _mesh_targets: Dictionary = {}
var _shafts: Dictionary = {}
var _base_lights: Dictionary = {}
var _default_source_material: StandardMaterial3D
var _visual_profile := PROFILE_EXPEDITION
var _initialized := false
var _disposed := false

# 复制原始 Environment，注册当前世界模型、提灯、手部及基地主光后追加漫画后处理。
func initialize(world_root: Node, world_environment: WorldEnvironment, visual_profile: int = PROFILE_EXPEDITION) -> bool:
	if _initialized:
		return true
	if _disposed:
		return false
	if not is_instance_valid(world_root) or not world_root.is_inside_tree() or not is_instance_valid(world_environment) or not world_environment.environment:
		return false
	_world = world_root
	_host = world_environment
	_tree = _world.get_tree()
	_visual_profile = visual_profile if visual_profile in [PROFILE_EXPEDITION, PROFILE_BASE] else PROFILE_EXPEDITION
	if not _tree:
		return false
	for node: Node in _tree.get_nodes_in_group("tuner_lantern"):
		if is_instance_valid(node) and (_world == node or _world.is_ancestor_of(node)):
			var candidate_light := node as OmniLight3D
			var candidate_controller := node.get_parent() as LanternController if node.get_parent() else null
			if candidate_light and candidate_controller and candidate_controller.lantern_light == candidate_light:
				_lantern = candidate_light
				_controller = candidate_controller
				break
	if is_instance_valid(_lantern):
		_lantern_original = {
			"energy": _lantern.light_energy,
			"range": _lantern.omni_range,
			"color": _lantern.light_color,
			"attenuation": _lantern.omni_attenuation,
		}
	_hands = null
	for target: Node in _tree.get_nodes_in_group("tuner_hands"):
		if is_instance_valid(target) and (_world == target or _world.is_ancestor_of(target)) and target is HandOverlay:
			_hands = target as HandOverlay
			break
	_original = _host.environment
	_env = _original.duplicate() as Environment
	if not _env:
		return false
	_host.environment = _env
	if _visual_profile == PROFILE_BASE:
		for node: Node in _tree.get_nodes_in_group(BASE_LIGHT_GROUP):
			_register_base_light(node)
	_define_parameters()
	_original_compositor = _host.compositor
	var capabilities_ok := RenderingServer.get_rendering_device() != null and RenderingServer.get_current_rendering_method() == "forward_plus"
	if capabilities_ok:
		_post = ComicPost.new()
		_post.configure(_values)
		var compositor := Compositor.new()
		var effects: Array[CompositorEffect] = []
		if _original_compositor:
			effects.append_array(_original_compositor.compositor_effects)
		effects.append(_post)
		compositor.compositor_effects = effects
		_runtime_compositor = compositor
		_host.compositor = _runtime_compositor
	elif DisplayServer.get_name() != "headless":
		push_warning("[RenderTuning] 漫画后处理需要 Forward+，已保留原画面")
	for group: StringName in GROUPS:
		for node: Node in _tree.get_nodes_in_group(group):
			_register_target(node)
	if not _tree.node_added.is_connected(_register_target):
		_tree.node_added.connect(_register_target)
	_initialized = true
	return true

# 所有标签共用同一份显示、校验和重置定义；按配置省略不存在的井道灯。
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
	if is_instance_valid(_lantern):
		_add("光照", "随身提灯", "lamp_color", "提灯颜色", _lantern.light_color)
		_add("光照", "随身提灯", "lamp_energy", "提灯亮度", _lantern.light_energy, 0, 10)
		_add("光照", "随身提灯", "lamp_range", "提灯范围", _lantern.omni_range, 0.1, 30)
		_add("光照", "随身提灯", "lamp_falloff", "提灯衰减", _lantern.omni_attenuation, 0.1, 5)
	if _visual_profile != PROFILE_BASE:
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
	if _visual_profile == PROFILE_BASE and not _base_lights.is_empty():
		_define_base_parameters()

# 注册基地专属主光参数；缺少标记灯光时不生成无效参数。
func _define_base_parameters() -> void:
	var light := _base_lights.keys()[0] as Light3D
	var energy := float(light.light_energy)
	var color: Color = light.light_color
	var range_value := float(light.get("area_range")) if light.get("area_range") != null else 18.0
	var indirect := float(light.light_indirect_energy)
	var fog_energy := float(light.light_volumetric_fog_energy)
	_add("基地灯光", "基地主光", "base_light_energy", "基地主光亮度", energy, 0, 30, 0.05)
	_add("基地灯光", "基地主光", "base_light_color", "基地主光颜色", color)
	_add("基地灯光", "基地主光", "base_light_range", "基地主光范围", range_value, 0.5, 60, 0.1)
	_add("基地灯光", "基地主光", "base_light_indirect", "间接光强度", indirect, 0, 10, 0.05)
	_add("基地灯光", "基地主光", "base_light_fog", "体积雾光照强度", fog_energy, 0, 10, 0.05)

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

# 只向当前世界目标材质、灯光或手部写入变化的字段；释放后拒绝写入。
func apply_value(id: String, value: Variant) -> bool:
	if _disposed or not _definitions.has(id) or not Preset.valid_value(value, _definitions[id]):
		return false
	if _definitions[id].step == 1 and not value is bool:
		value = int(value)
	if _values[id] == value:
		return true
	if id.begins_with("hand_"):
		var candidate := get_values()
		candidate[id] = value
		if is_instance_valid(_hands) and not _hands.apply_tuning(candidate):
			return false
		_values[id] = value
		return true
	if id.begins_with("base_light_"):
		if not _apply_base_light_value(id, value):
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
			var energy: float = value if id == "lamp_energy" else float(_values.lamp_energy)
			var radius: float = value if id == "lamp_range" else float(_values.lamp_range)
			var via_controller := is_instance_valid(_controller) and _controller.set_debug_light_baseline(energy, radius)
			if not via_controller:
				if not is_instance_valid(_lantern):
					return false
				_lantern.light_energy = energy
				_lantern.omni_range = radius
		"lamp_color":
			if not is_instance_valid(_lantern):
				return false
			_lantern.light_color = value
		"lamp_falloff":
			if not is_instance_valid(_lantern):
				return false
			_lantern.omni_attenuation = value
		"shaft_energy", "shaft_color":
			for light: Variant in _shafts.keys():
				if is_instance_valid(light):
					light.set("light_energy" if id == "shaft_energy" else "light_color", value)
		_:
			if _definitions[id].tab == "Shader":
				for material: ShaderMaterial in _materials.values():
					material.set_shader_parameter(id, value)
			elif is_instance_valid(_env):
				_env.set(id, value)
	_values[id] = value
	return true

# 将基地主光参数映射到 AreaLight3D 实际支持的属性。
func _apply_base_light_value(id: String, value: Variant) -> bool:
	var applied := false
	for light: Variant in _base_lights.keys():
		if not is_instance_valid(light):
			continue
		match id:
			"base_light_energy":
				light.light_energy = value
			"base_light_color":
				light.light_color = value
			"base_light_range":
				if light.get("area_range") != null:
					light.set("area_range", value)
			"base_light_indirect":
				light.light_indirect_energy = value
			"base_light_fog":
				light.light_volumetric_fog_energy = value
		applied = true
	return applied

# 预检全部字段；应用中发生失败时回退已修改项。
func apply_preset(values: Dictionary) -> bool:
	if _disposed or not Preset.validate_values(values, _definitions):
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

# 返回当前配置与渲染能力的纯数据快照，Headless 下如实报告无后处理。
func get_capabilities() -> Dictionary:
	var surface_count := 0
	for entries: Array in _surfaces.values():
		surface_count += entries.size()
	var has_compositor := is_instance_valid(_host) and _host.compositor != null
	var model_hidden := is_instance_valid(_controller) and is_instance_valid(_controller.motion_pivot) and not _controller.motion_pivot.visible
	return {
		"initialized": _initialized and not _disposed,
		"profile": _visual_profile,
		"forward_plus": RenderingServer.get_rendering_device() != null and RenderingServer.get_current_rendering_method() == "forward_plus",
		"post_process": _post != null,
		"toon_surfaces": surface_count,
		"geometry_targets": _surfaces.size(),
		"base_lights": _base_lights.size(),
		"shaft_lights": _shafts.size(),
		"has_shaft_tuning": _definitions.has("shaft_energy"),
		"has_base_light_tuning": _definitions.has("base_light_energy"),
		"lantern": is_instance_valid(_lantern),
		"lantern_model_hidden": model_hidden,
		"hands": is_instance_valid(_hands),
		"environment_is_copy": is_instance_valid(_host) and _env != null and _host.environment == _env and _env != _original,
		"compositor_effect_count": _host.compositor.compositor_effects.size() if has_compositor else 0,
	}

# 只注册当前世界内明确标记的模型与井道灯；节点本身或后代 MeshInstance3D 均去重处理。
func _register_target(node: Node) -> void:
	if _disposed or not is_instance_valid(node) or not is_instance_valid(_world):
		return
	if not (node == _world or _world.is_ancestor_of(node)):
		return
	var is_geometry := node.is_in_group("tuner_geometry")
	var is_shaft := node.is_in_group("tuner_shaft")
	if not is_geometry and not is_shaft:
		return
	if is_shaft and node is SpotLight3D and _values.has("shaft_energy") and not _shafts.has(node):
		_shafts[node] = [node.light_energy, node.light_color]
		node.light_energy = _values.shaft_energy
		node.light_color = _values.shaft_color
	if is_geometry and node is Node3D and not _surfaces.has(node):
		var meshes: Array[MeshInstance3D] = []
		if node is MeshInstance3D:
			meshes.append(node as MeshInstance3D)
		for child: Node in node.find_children("*", "MeshInstance3D", true, false):
			if child is MeshInstance3D and not meshes.has(child):
				meshes.append(child as MeshInstance3D)
		var entries: Array = []
		for mesh: MeshInstance3D in meshes:
			if not is_instance_valid(mesh) or not mesh.mesh or mesh.material_override != null or _mesh_targets.has(mesh):
				continue
			var added := false
			for index: int in mesh.mesh.get_surface_count():
				var source := mesh.get_active_material(index) as StandardMaterial3D
				if source == null and mesh.mesh.surface_get_material(index) == null:
					if _default_source_material == null:
						_default_source_material = StandardMaterial3D.new()
					source = _default_source_material
				if source == null or source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or source.emission_enabled:
					push_warning("[RenderTuning] 跳过特殊材质 %s" % mesh.name)
					continue
				if not _materials.has(source):
					_materials[source] = _create_toon_material(source)
				var toon: ShaderMaterial = _materials[source]
				entries.append([mesh, index, mesh.get_surface_override_material(index), toon])
				if _values.enabled:
					mesh.set_surface_override_material(index, toon)
				added = true
			if added:
				_mesh_targets[mesh] = node
		_surfaces[node] = entries
	if (_surfaces.has(node) or _shafts.has(node)) and is_instance_valid(node):
		var callback := _release_target.bind(node)
		if not node.tree_exiting.is_connected(callback):
			node.tree_exiting.connect(callback, CONNECT_ONE_SHOT)

# 保存基地主光原始属性，用于参数初值与退出恢复。
func _register_base_light(node: Node) -> void:
	if not is_instance_valid(node) or not (node is Light3D) or not is_instance_valid(_world) or _base_lights.has(node):
		return
	if node != _world and not _world.is_ancestor_of(node):
		return
	var light := node as Light3D
	_base_lights[light] = {
		"energy": light.light_energy,
		"color": light.light_color,
		"range": light.get("area_range"),
		"indirect": light.light_indirect_energy,
		"fog": light.light_volumetric_fog_energy,
	}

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

# 目标脱离场景树时还原材质、灯光并移除索引，允许重复入树。
func _release_target(node: Node) -> void:
	if not is_instance_valid(node):
		_surfaces.erase(node)
		_shafts.erase(node)
		return
	if _surfaces.has(node):
		for entry: Array in _surfaces[node]:
			var mesh: MeshInstance3D = entry[0]
			if is_instance_valid(mesh):
				mesh.set_surface_override_material(entry[1], entry[2])
			_mesh_targets.erase(mesh)
		_surfaces.erase(node)
	if _shafts.has(node):
		node.set("light_energy", _shafts[node][0])
		node.set("light_color", _shafts[node][1])
		_shafts.erase(node)

# 幂等释放：解除信号、恢复覆盖材质/灯光/环境/合成器并清理缓存。
func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	_initialized = false
	if _tree != null and _tree.node_added.is_connected(_register_target):
		_tree.node_added.disconnect(_register_target)
	for key: Variant in _surfaces.keys() + _shafts.keys():
		if is_instance_valid(key):
			var callback := _release_target.bind(key)
			if key.tree_exiting.is_connected(callback):
				key.tree_exiting.disconnect(callback)
	for key: Variant in _surfaces.keys():
		_release_target(key)
	for key: Variant in _shafts.keys():
		_release_target(key)
	_mesh_targets.clear()
	if is_instance_valid(_controller) and not _lantern_original.is_empty() and OS.is_debug_build():
		_controller.set_debug_light_baseline(_lantern_original.energy, _lantern_original.range)
	if is_instance_valid(_lantern) and not _lantern_original.is_empty():
		_lantern.light_color = _lantern_original.color
		_lantern.omni_attenuation = _lantern_original.attenuation
		if not (is_instance_valid(_controller) and OS.is_debug_build()):
			_lantern.light_energy = _lantern_original.energy
			_lantern.omni_range = _lantern_original.range
	for light: Variant in _base_lights.keys():
		if is_instance_valid(light):
			var original: Dictionary = _base_lights[light]
			light.light_energy = original.energy
			light.light_color = original.color
			light.light_indirect_energy = original.indirect
			light.light_volumetric_fog_energy = original.fog
			if original.range != null and light.get("area_range") != null:
				light.set("area_range", original.range)
	_base_lights.clear()
	if is_instance_valid(_host):
		if _env != null and _host.environment == _env:
			_host.environment = _original
		if _post != null and _runtime_compositor != null and _host.compositor == _runtime_compositor:
			_host.compositor = _original_compositor
	if _post != null:
		_post.enabled = false
	_post = null
	_runtime_compositor = null
	_materials.clear()
	_default_source_material = null
	_definitions.clear()
	_values.clear()
	_lantern_original.clear()
	_hands = null
	_controller = null
	_lantern = null
	_env = null
	_original = null
	_host = null
	_world = null
	_tree = null
