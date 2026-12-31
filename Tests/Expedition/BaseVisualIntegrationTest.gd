## V05-C + V05-D 基地漫画渲染与二维第一人称手部接入专项测试。
## 覆盖 WorldVisual 生命周期、Toon 材质、后处理降级/合成、基地主光、二维左手与模态显隐、
## 修改器隔离与输入互斥、基地/远征独立预设、三次以上场景往返与无 RuntimeTuner 独立运行。
## 仅使用隔离 SaveManager/Manager 槽位、PID 独占 user:// 预设路径与默认文件哈希守卫。
extends SceneTree

const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const CONFIG = preload("res://Scripts/NewGame.tres")
const WorldVisualScript = preload("res://Scripts/WorldVisual.gd")
const RenderTuningScript = preload("res://addons/runtime_tuner/RenderTuning.gd")
const TuningPresetScript = preload("res://addons/runtime_tuner/TuningPreset.gd")
const HandsScript = preload("res://ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/FirstPersonHands.gd")
const TOON_SHADER = preload("res://Arts/Shader/Toon/StylizedToon.gdshader")

const EXPEDITION_PATH := "res://ExpeditionSystem/ExpeditionSystem.tscn"
const BASE_PATH := "res://BaseSystem/Base.tscn"

var _checks := 0
var _failures := 0
var _section := "init"
var _section_stats: Dictionary = {}

var _storage: Storage
var _player: Manager
var _slot := ""
var _path := ""
var _entry: Node
var _gm: Node
var _original_manager: Variant

var _base_preset_path := ""
var _exp_preset_path := ""
var _unused_preset_path := ""
var _guarded_files: Array[Dictionary] = []
var _temp_nodes: Array[Node] = []
var _base_script: GDScript
var _modal_enum: Dictionary = {}


func _m(modal_name: String) -> int:
	return int(_modal_enum.get(modal_name, -1))


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not _section_stats.has(_section):
		_section_stats[_section] = [0, 0]
	_section_stats[_section][0] += 1
	if not ok:
		_failures += 1
		_section_stats[_section][1] += 1
		push_error("[BaseVisualIntegrationTest] " + _section + ": " + label)


func _begin_section(name: String) -> void:
	_section = name
	print("[BaseVisualIntegrationTest] [" + _section + "] 开始")


func _file_sha256(file_path: String) -> String:
	if not FileAccess.file_exists(file_path):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(file_path))
	return ctx.finish().hex_encode()


func _snapshot_path_unchanged(user_path: String, existed: bool, hash_value: String) -> bool:
	if FileAccess.file_exists(user_path) != existed:
		return false
	return not existed or _file_sha256(user_path) == hash_value


func _guard_default_file(user_path: String) -> void:
	_guarded_files.append({
		"path": user_path,
		"existed": FileAccess.file_exists(user_path),
		"hash": _file_sha256(user_path),
	})


func _values_approx_equal(a: Dictionary, b: Dictionary, eps: float = 0.001) -> bool:
	if a.size() != b.size():
		return false
	for k: Variant in a:
		if not b.has(k):
			return false
		var va: Variant = a[k]
		var vb: Variant = b[k]
		if va is Color and vb is Color:
			if absf(va.r - vb.r) > eps or absf(va.g - vb.g) > eps or absf(va.b - vb.b) > eps or absf(va.a - vb.a) > eps:
				return false
		elif (va is float or va is int) and (vb is float or vb is int) and not (va is bool or vb is bool):
			if absf(float(va) - float(vb)) > eps:
				return false
		elif va != vb:
			return false
	return true


func _wait_until(pred: Callable, max_frames: int = 900) -> bool:
	for i in max_frames:
		if pred.call():
			return true
		await process_frame
	return bool(pred.call())


func _push_key(keycode: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.device = 16
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	root.push_input(ev, true)


func _press_key(keycode: Key) -> void:
	_push_key(keycode, true)
	_push_key(keycode, false)


func _hold_key(keycode: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.device = 16
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _press_action(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = StringName(action)
	ev.pressed = true
	root.push_input(ev, true)


func _release_action(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = StringName(action)
	ev.pressed = false
	root.push_input(ev, true)


func _find_hands(root_node: Node) -> Node:
	if not is_instance_valid(root_node):
		return null
	return root_node.find_child("FirstPersonHands", true, false)


func _count_hands_layers(root_node: Node) -> int:
	if not is_instance_valid(root_node):
		return 0
	var count := 0
	if root_node is CanvasLayer and root_node.is_in_group("tuner_hands"):
		count += 1
	for child: Node in root_node.get_children():
		count += _count_hands_layers(child)
	return count


func _count_overridden_surfaces(node: Node) -> int:
	if not is_instance_valid(node):
		return 0
	var count := 0
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for index in mi.mesh.get_surface_count():
				var mat := mi.get_surface_override_material(index)
				if mat is ShaderMaterial and mat.shader == TOON_SHADER:
					count += 1
	for child: Node in node.get_children():
		count += _count_overridden_surfaces(child)
	return count


func _mesh_by_name(root_node: Node, target_name: String) -> MeshInstance3D:
	if not is_instance_valid(root_node):
		return null
	for child: Node in root_node.find_children(target_name, "MeshInstance3D", true, false):
		return child as MeshInstance3D
	if root_node is MeshInstance3D and root_node.name == target_name:
		return root_node as MeshInstance3D
	return null


func _make_env_host(parent: Node, env: Environment = null, with_original_comp: bool = false) -> WorldEnvironment:
	var host := WorldEnvironment.new()
	var resource := env if env != null else Environment.new()
	resource.ambient_light_color = Color(0.3, 0.4, 0.5, 1)
	resource.ambient_light_energy = 0.8
	resource.fog_enabled = true
	resource.fog_density = 0.02
	if with_original_comp:
		var comp := Compositor.new()
		var effect := CompositorEffect.new()
		effect.effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
		comp.compositor_effects = [effect]
		host.compositor = comp
	host.environment = resource
	if parent != null:
		parent.add_child(host)
	return host


func _cleanup_scene_only() -> void:
	paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if current_scene != null and is_instance_valid(current_scene):
		var old := current_scene
		current_scene = null
		old.queue_free()
	await process_frame
	await process_frame
	await process_frame
	current_scene = null


func _cleanup_all() -> void:
	await _cleanup_scene_only()
	for node: Node in _temp_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_temp_nodes.clear()
	await process_frame
	await process_frame
	await process_frame
	if _entry != null and _original_manager != null:
		_entry._manager = _original_manager
	if _player != null and _storage != null:
		_storage.unload_current_save()
		_storage.delete_save(_slot)
		_storage.free()
		_storage = null
		_player = null
	for suffix: String in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)
	for preset_user: String in [_base_preset_path, _exp_preset_path, _unused_preset_path]:
		for suffix: String in ["", ".tmp", ".bak"]:
			var full := ProjectSettings.globalize_path(preset_user) + suffix
			if FileAccess.file_exists(full):
				DirAccess.remove_absolute(full)


func _finish() -> void:
	print("BASE_VISUAL_RESULT checks=%d failures=%d" % [_checks, _failures])
	for key: String in _section_stats:
		var pair: Array = _section_stats[key]
		print("BASE_VISUAL_SECTION section=%s checks=%d failures=%d" % [key, int(pair[0]), int(pair[1])])
	quit(0 if _failures == 0 else 1)


func _run() -> void:
	var runtime_dir := ProjectSettings.globalize_path("res://.ai/runtime/").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not user_dir.begins_with(runtime_dir.trim_suffix("/") + "/"):
		push_error("[BaseVisualIntegrationTest] 必须通过隔离 godot_cli.ps1 运行，禁止触碰真实用户目录。")
		quit(1)
		return
	_guard_default_file("user://saves/player_profile.json")
	_guard_default_file("user://debug/render_tuning.cfg")
	_guard_default_file("user://debug/base_render_tuning.cfg")
	_guard_default_file("user://debug/combat_ui_tuning.cfg")
	_guard_default_file("user://movement_tuning.cfg")

	var stamp := "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_base_preset_path = "user://debug/v05cd_base_" + stamp + ".cfg"
	_exp_preset_path = "user://debug/v05cd_exp_" + stamp + ".cfg"
	_unused_preset_path = "user://debug/v05cd_unused_" + stamp + ".cfg"
	_slot = "base_visual_test_" + stamp
	_path = Storage.SAVE_DIR + _slot + ".json"
	_base_script = load("res://BaseSystem/Scripts/Base.gd") as GDScript
	_modal_enum = _base_script.get_script_constant_map().get("Modal", {}) as Dictionary
	_gm = root.get_node("GameManager")

	_begin_section("环境隔离")
	_check(OS.is_debug_build(), "当前进程为调试构建")
	_check(not FileAccess.file_exists(_base_preset_path) and not FileAccess.file_exists(_exp_preset_path), "隔离预设路径未被占用")

	var catalog: Node = root.get_node("ContentCatalog")
	var loot_defs := {}
	var material_defs := {}
	var consumable_defs := {}
	var base_recipes := {}
	for id in catalog.get_loot_ids():
		loot_defs[id] = catalog.get_loot(id)
	for id in catalog.get_material_ids():
		material_defs[id] = catalog.get_material(id)
	for id in catalog.get_consumable_ids():
		consumable_defs[id] = catalog.get_consumable(id)
	for id in catalog.get_base_recipe_ids():
		base_recipes[id] = catalog.get_base_recipe(id)
	_storage = Storage.new()
	root.add_child(_storage)
	_player = Manager.new(
		_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		loot_defs, material_defs, CONFIG.initial_warehouse_limit_grams, consumable_defs, base_recipes
	)
	_player._slot_id = _slot
	_entry = root.get_node("PlayerLoadoutSystem")
	_original_manager = _entry._manager
	_entry._manager = _player
	_check(_player.open_profile(CONFIG), "打开隔离测试玩家档")

	# 记录共享原始环境资源基线（在场景进入前读取，避免被运行时副本污染）。
	var base_shared_env: Environment = load("res://Arts/Theme/BaseEnvironment.tres") as Environment
	var exp_shared_env: Environment = load("res://Arts/Theme/ExpeditionEnvironment.tres") as Environment
	var base_orig_fog := base_shared_env.fog_enabled
	var base_orig_ambient := base_shared_env.ambient_light_color
	var exp_orig_fog_density := exp_shared_env.fog_density

	await _test_world_visual_contract()
	await _test_real_base_initialization(base_shared_env, base_orig_fog, base_orig_ambient)
	await _test_hands_and_lantern()
	await _test_modal_matrix()
	await _test_base_tuner_and_input()
	await _test_preset_contracts_and_isolation()
	await _test_preset_auto_load_and_without_tuner()
	await _test_expedition_tuner_and_hands()
	await _test_roundtrips(3)

	await _cleanup_all()
	_begin_section("清理与默认文件保护")
	_check(current_scene == null, "测试结束当前场景已释放")
	_check(_entry._manager == _original_manager, "PlayerLoadoutSystem 原 Manager 已恢复")
	var all_unchanged := true
	for entry: Dictionary in _guarded_files:
		if not _snapshot_path_unchanged(String(entry.path), bool(entry.existed), String(entry.hash)):
			all_unchanged = false
	_check(all_unchanged, "默认存档与全部正式/调试预设路径未被创建或修改")
	_check(FileAccess.file_exists("res://Arts/Theme/BaseEnvironment.tres"), "BaseEnvironment.tres 仍存在")
	_check(base_shared_env.fog_enabled == base_orig_fog
		and base_shared_env.ambient_light_color == base_orig_ambient, "BaseEnvironment 共享原始参数未被运行时修改")
	_check(is_equal_approx(exp_shared_env.fog_density, exp_orig_fog_density),
		"ExpeditionEnvironment 共享原始参数未被运行时修改")
	_finish()


# ---------------------------------------------------------------------------
# WorldVisual 生命周期、异常降级与世界边界
# ---------------------------------------------------------------------------
func _test_world_visual_contract() -> void:
	_begin_section("WorldVisual生命周期")
	# 未入树实例直接测试显式初始化失败路径。
	var missing_root: WorldVisual = WorldVisualScript.new()
	_check(not missing_root.initialize() and not missing_root.is_initialized() and missing_root.is_initialization_complete(),
		"缺失世界根时 initialize 明确失败")
	_check(not missing_root.get_initialization_error().is_empty(), "缺失世界根记录失败原因")
	missing_root.dispose()
	missing_root.dispose()
	_check(not missing_root.apply_visual_value("enabled", false), "释放后拒绝参数写入")
	missing_root.free()

	var missing_env: WorldVisual = WorldVisualScript.new()
	var bare_world := Node3D.new()
	root.add_child(bare_world)
	missing_env.world_root = bare_world
	_check(not missing_env.initialize() and missing_env.get_initialization_error() == "缺少 WorldEnvironment 或 Environment 资源",
		"缺失 WorldEnvironment 时初始化失败并返回准确原因")
	missing_env.dispose()
	missing_env.free()
	root.remove_child(bare_world)
	bare_world.free()

	var missing_env_res: WorldVisual = WorldVisualScript.new()
	var no_env_root := Node3D.new()
	root.add_child(no_env_root)
	var no_env_host := WorldEnvironment.new()
	no_env_root.add_child(no_env_host)
	no_env_host.environment = null
	missing_env_res.world_root = no_env_root
	missing_env_res.world_environment = no_env_host
	no_env_host.environment = null
	_check(not missing_env_res.initialize(), "Environment Resource 缺失时初始化失败")
	missing_env_res.dispose()
	missing_env_res.free()
	no_env_root.free()

	# 正常合成世界：不依赖 RuntimeTuner，无提灯/主光等可选目标也可降级运行。
	var world := Node3D.new()
	world.name = "SyntheticWorld"
	root.add_child(world)
	_temp_nodes.append(world)
	var host := _make_env_host(world, null, true)
	var original_env := host.environment
	var original_comp := host.compositor
	var original_effects: Array[CompositorEffect] = host.compositor.compositor_effects.duplicate()

	var outside_mesh := _make_test_box_mesh(Color(0.4, 0.5, 0.6, 1))
	outside_mesh.name = "OutsideTaggedMesh"
	outside_mesh.add_to_group("tuner_geometry")
	root.add_child(outside_mesh)
	_temp_nodes.append(outside_mesh)

	var special_parent := Node3D.new()
	special_parent.add_to_group("tuner_geometry")
	world.add_child(special_parent)
	var transparent_mi := _make_test_box_mesh(Color(1, 1, 1, 0.4))
	transparent_mi.mesh.material = null
	var transparent_mat := StandardMaterial3D.new()
	transparent_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	transparent_mat.albedo_color = Color(1, 0, 0, 0.5)
	transparent_mi.material_override = null
	transparent_mi.mesh = _make_box_with_material(transparent_mat)
	special_parent.add_child(transparent_mi)
	var override_mi := _make_test_box_mesh(Color(0.2, 0.8, 0.3, 1))
	var custom_override := StandardMaterial3D.new()
	custom_override.albedo_color = Color(0.9, 0.1, 0.1, 1)
	override_mi.material_override = custom_override
	special_parent.add_child(override_mi)

	# 自身即 MeshInstance3D 且嵌套在另一个 tuner_geometry 父节点下，只能注册一次。
	var nested_root := Node3D.new()
	nested_root.add_to_group("tuner_geometry")
	world.add_child(nested_root)
	var self_mi := _make_test_box_mesh(Color(0.9, 0.2, 0.2, 1))
	self_mi.name = "SelfMarkedBox"
	self_mi.add_to_group("tuner_geometry")
	nested_root.add_child(self_mi)
	var sibling_mi := _make_test_box_mesh(Color(0.2, 0.2, 0.9, 1))
	nested_root.add_child(sibling_mi)
	var orig_self_override := self_mi.get_surface_override_material(0)

	var wv: WorldVisual = WorldVisualScript.new()
	wv.world_root = world
	wv.world_environment = host
	wv.visual_profile = WorldVisualScript.VisualProfile.BASE
	wv.name = "WorldVisual"
	root.add_child(wv)
	_temp_nodes.append(wv)
	_check(wv.is_initialized() and wv.get_visual_profile() == WorldVisualScript.VisualProfile.BASE, "无提灯无手部无基地主光时合成世界仍可初始化视觉")
	_check(_find_hands(world) == null, "WorldVisual 不创建也不依赖 FirstPersonHands")
	var render_ref: RefCounted = wv.get_render_tuning()
	_check(render_ref != null and wv.get_render_tuning() == render_ref, "WorldVisual 持有唯一 RenderTuning 实例")
	_check(wv.initialize() and wv.get_render_tuning() == render_ref, "重复 initialize 幂等返回且不重建实例")
	_check(host.environment != original_env and host.environment != null, "运行时使用独立 Environment 副本")
	_check(original_env.ambient_light_color == Color(0.3, 0.4, 0.5, 1), "原始 Environment 资源未被写入")

	# 第二个 WorldVisual 试图管理同一 WorldEnvironment 被拒绝。
	var wv_second: WorldVisual = WorldVisualScript.new()
	wv_second.world_root = world
	wv_second.world_environment = host
	_check(not wv_second.initialize(), "第二个 WorldVisual 不能接管同一 WorldEnvironment")
	wv_second.dispose()
	wv_second.free()
	_check(wv.is_initialized() and host.environment != original_env, "拒绝第二实例后原视觉实例继续有效")

	# outside_mesh 在 world 之外，不应被替换 Toon。
	_check(outside_mesh.get_surface_override_material(0) == null, "不处理当前世界根之外的标记模型")
	_check(self_mi.get_surface_override_material(0) is ShaderMaterial and (self_mi.get_surface_override_material(0) as ShaderMaterial).shader == TOON_SHADER,
		"目标自身为 MeshInstance3D 时也能转换 Toon")
	_check(sibling_mi.get_surface_override_material(0) is ShaderMaterial, "后代 MeshInstance3D 同步转换 Toon")
	var self_toon := self_mi.get_surface_override_material(0)
	# 手动再次调用内部注册确认实例级去重。
	render_ref.call("_register_target", nested_root)
	render_ref.call("_register_target", self_mi)
	_check(self_mi.get_surface_override_material(0) == self_toon and (render_ref.get("_mesh_targets") as Dictionary).size() == 2,
		"重复注册不会叠加或重复替换同一模型")
	_check(transparent_mi.get_surface_override_material(0) == null, "半透明材质保持原覆盖不被 Toon 替换")
	_check(override_mi.get_surface_override_material(0) == null and override_mi.material_override == custom_override,
		"自定义 material_override 保持不被替换")

	# 新加入当前世界的动态标记模型可注册，世界外不注册。
	var dynamic_box := _make_test_box_mesh(Color(0.5, 0.7, 0.2, 1))
	dynamic_box.add_to_group("tuner_geometry")
	world.add_child(dynamic_box)
	_check(dynamic_box.get_surface_override_material(0) is ShaderMaterial, "运行中动态加入的标记模型自动注册")

	var caps: Dictionary = wv.get_visual_capabilities()
	_check(not bool(caps.post_process) if DisplayServer.get_name() == "headless" else bool(caps.post_process),
		"能力快照如实反映当前环境是否支持漫画后处理")
	if DisplayServer.get_name() == "headless":
		_check(host.compositor == original_comp, "Headless 不伪造漫画后处理 Compositor")
	else:
		_check(host.compositor != original_comp and host.compositor.compositor_effects.size() == original_effects.size() + 1
			and (original_effects.is_empty() or host.compositor.compositor_effects[0] == original_effects[0]),
			"Forward+ 下后处理只追加一次且保留原 Compositor 效果")

	# dispose 后恢复原资源并解除订阅，重复 dispose 安全。
	wv.dispose()
	wv.dispose()
	_check(host.environment == original_env and host.compositor == original_comp, "dispose 恢复原始 Environment 与 Compositor 引用")
	_check(self_mi.get_surface_override_material(0) == orig_self_override and dynamic_box.get_surface_override_material(0) == null,
		"dispose 恢复全部已覆盖材质的原始 Surface Override")
	var late_box := _make_test_box_mesh(Color(0.7, 0.7, 0.1, 1))
	late_box.add_to_group("tuner_geometry")
	world.add_child(late_box)
	_check(late_box.get_surface_override_material(0) == null, "dispose 后 node_added 订阅已解除不再注册新模型")


func _make_box_with_material(mat: StandardMaterial3D) -> BoxMesh:
	var box := BoxMesh.new()
	box.material = mat
	return box


func _make_test_box_mesh(color: Color) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	var mi := MeshInstance3D.new()
	mi.mesh = _make_box_with_material(mat)
	return mi


# ---------------------------------------------------------------------------
# 真实基地场景初始化、Toon 材质与基地主光
# ---------------------------------------------------------------------------
func _test_real_base_initialization(base_shared_env: Environment, base_orig_fog: bool, base_orig_ambient: Color) -> void:
	_begin_section("基地漫画渲染与环境")
	paused = false
	_check(bool(_gm.call("start_game")), "GameManager.start_game 进入基地")
	var ready_ok: bool = await _wait_until(func() -> bool:
		var s := current_scene
		return s != null and s.scene_file_path == BASE_PATH and bool(s.get("_base_initialized")) and not bool(_gm.get("_transition_in_progress"))
	, 1800)
	_check(ready_ok, "基地真实场景初始化完成")
	if not ready_ok:
		return
	for i in 5:
		await process_frame

	var b := current_scene
	var wv := b.get_node_or_null("WorldVisual") as WorldVisual
	var rt := b.get_node_or_null("RuntimeTuner")
	var env_host := b.get_node("WorldEnvironment") as WorldEnvironment
	var light := b.get_node("Lights/AreaLight3D") as AreaLight3D
	_check(wv != null and wv.is_initialized(), "Base 场景 WorldVisual 独立初始化成功")
	_check(wv != null and wv.world_root == b and int(wv.visual_profile) == 1, "WorldVisual world_root 指向 Base 且 visual_profile=BASE")
	_check(rt != null and is_instance_valid(rt) and rt.get("world_visual") == wv, "基地 RuntimeTuner 指向当前场景 WorldVisual")
	if rt != null:
		_check(rt.get("_render") == wv.get_render_tuning(), "RuntimeTuner._render 兼容引用复用 WorldVisual 的渲染实例")
		_check(rt.get("visual_only") == true, "基地修改器 visual_only 已启用")
		_check(bool(rt.get("_open_allowed")), "切场完成后未打开任何模态时修改器许可立即为 true")
		_press_key(KEY_QUOTELEFT)
		await process_frame
		await process_frame
		_check(bool(rt.call("is_panel_open")) and paused, "刚进入基地未开模态即可用反引号打开修改器")
		_press_key(KEY_QUOTELEFT)
		await process_frame
		await process_frame
		_check(not bool(rt.call("is_panel_open")) and not paused, "刚进入基地反引号再次按下正常关闭修改器")

	_check(env_host.environment != base_shared_env and env_host.environment != null,
		"基地运行时 Environment 为独立副本")
	_check(base_shared_env.fog_enabled == base_orig_fog and base_shared_env.ambient_light_color == base_orig_ambient,
		"BaseEnvironment.tres 原始共享资源未被改写")
	var exp_shared := load("res://Arts/Theme/ExpeditionEnvironment.tres") as Environment
	_check(env_host.environment != exp_shared, "基地未使用远征 Environment 资源")
	_check(is_equal_approx(env_host.environment.ambient_light_energy, base_orig_ambient_energy()),
		"基地初始环境光强度保留 BaseEnvironment 原值")
	_check(env_host.environment.fog_enabled == base_orig_fog, "基地初始雾效启用状态保留 BaseEnvironment 原值")

	var toon_surfaces := _count_overridden_surfaces(b)
	_check(toon_surfaces > 20, "基地地面/墙体/设施已应用 Toon 表面覆盖（表面数 %d）" % toon_surfaces)
	# 自身为 MeshInstance3D 的两个测试设施与父节点标记的三个设施均被识别。
	for path in ["Facility/testentrance", "Facility/testcardeditor", "Facility/Warehouse/Visual", "Facility/DismantleStation/Visual", "Facility/MedicalStation/Visual"]:
		var mi := b.get_node_or_null(path) as MeshInstance3D
		var mat: ShaderMaterial = (mi.get_surface_override_material(0) as ShaderMaterial) if mi != null else null
		_check(mat != null and mat.shader == TOON_SHADER, "设施模型已转 Toon：" + path)
	# 墙体与地面（Floor/Wall 内 Model 根）表面已转换。
	var floor_model := b.get_node("Field/Floor/Model")
	_check(_count_overridden_surfaces(floor_model) > 0, "基地地板模型识别并转 Toon")
	var wall_model := b.get_node("Field/Wall/Model")
	_check(_count_overridden_surfaces(wall_model) > 0, "基地墙体模型识别并转 Toon")

	# 非 Toon 对象保护：提灯材质覆盖、灯光节点、UI 控件不被材质替换。
	var wick := _mesh_by_name(b.get_node("PlayerVisual"), "Wick")
	_check(wick != null and wick.material_override != null and wick.get_surface_override_material(0) == null,
		"提灯自带材质覆盖未被 Toon 替换")

	var defs := wv.get_visual_definitions()
	var values := wv.get_visual_values()
	_check(defs.size() == 69 and values.size() == 69, "基地视觉定义共 69 项（66 - 2 井道 + 5 基地主光），实际 %d" % defs.size())
	var hand_count := 0
	for id: String in defs:
		if id.begins_with("hand_"):
			hand_count += 1
	_check(hand_count == 17, "基地复用全部 17 项手部参数")
	_check(not defs.has("shaft_energy") and not defs.has("shaft_color"), "基地不定义远征井道灯参数")
	for key in ["base_light_energy", "base_light_color", "base_light_range", "base_light_indirect", "base_light_fog"]:
		_check(defs.has(key) and values.has(key), "基地主光参数存在：" + key)
	_check(is_equal_approx(light.light_energy, float(defs.base_light_energy.initial)) and is_equal_approx(light.light_energy, 8.662),
		"基地主光亮度默认值取场景原值 8.662")
	_check(is_equal_approx(float(defs.base_light_range.initial), 18.14) and is_equal_approx(float(defs.base_light_indirect.initial), 3.254)
		and is_equal_approx(float(defs.base_light_fog.initial), 3.028), "基地主光范围/间接光/体积雾默认值取场景原值")

	# 参数应用与恢复默认。
	_check(wv.apply_visual_value("base_light_energy", 4.5) and is_equal_approx(light.light_energy, 4.5), "基地主光亮度实时调整生效")
	_check(wv.apply_visual_value("base_light_color", Color(0.8, 0.9, 1.0, 1)) and light.light_color.is_equal_approx(Color(0.8, 0.9, 1.0, 1)), "基地主光颜色调整生效")
	_check(wv.apply_visual_value("base_light_range", 12.5) and is_equal_approx(light.area_range, 12.5), "基地主光范围调整生效")
	_check(wv.apply_visual_value("base_light_indirect", 1.25) and is_equal_approx(light.light_indirect_energy, 1.25), "基地间接光强度调整生效")
	_check(wv.apply_visual_value("base_light_fog", 2.5) and is_equal_approx(light.light_volumetric_fog_energy, 2.5), "基地体积雾光照强度调整生效")
	_check(not wv.apply_visual_value("base_light_energy", 99.0) and is_equal_approx(light.light_energy, 4.5), "越界基地主光参数被拒绝且保留原值")
	_check(not wv.apply_visual_value("levels", 99) and not wv.apply_visual_value("unknown_id", 1.0), "越界色阶与未知参数被拒绝")
	_check(wv.reset_visual_defaults(), "基地 reset_visual_defaults 返回成功")
	_check(is_equal_approx(light.light_energy, 8.662) and is_equal_approx(light.area_range, 18.14) and light.light_color.is_equal_approx(Color(1, 1, 1, 1)),
		"恢复默认还原基地主光全部属性")

	# Toon 开关关闭恢复原覆盖，再开启恢复 Toon。
	_check(wv.apply_visual_value("enabled", false), "关闭 Toon 开关成功")
	_check(_count_overridden_surfaces(b) == 0 and (b.get_node("Facility/testentrance") as MeshInstance3D).get_surface_override_material(0) == null,
		"关闭 Toon 后实例表面恢复原覆盖引用")
	_check(wv.apply_visual_value("enabled", true) and _count_overridden_surfaces(b) == toon_surfaces, "重新开启 Toon 后表面恢复")

	# 整预设回滚：合法字典中混入不合法值直接拒绝且不改当前值，运行时失败也回滚。
	var preset_candidate := wv.get_visual_values()
	preset_candidate["hand_scale"] = 0.71
	preset_candidate["base_light_energy"] = 7.7
	_check(wv.apply_visual_preset(preset_candidate), "基地整套预设应用成功")
	var invalid_preset := preset_candidate.duplicate()
	invalid_preset["post_steps"] = -5
	_check(not wv.apply_visual_preset(invalid_preset), "非法预设整体拒绝")
	_check(is_equal_approx(light.light_energy, 7.7) and is_equal_approx(float(wv.get_visual_values()["hand_scale"]), 0.71),
		"非法预设未造成部分应用")
	_check(wv.reset_visual_defaults(), "清理回默认视觉参数")


func base_orig_ambient_energy() -> float:
	var env: Environment = load("res://Arts/Theme/BaseEnvironment.tres") as Environment
	return env.ambient_light_energy


# ---------------------------------------------------------------------------
# 二维左手素材、运动、提灯同步与窗口布局
# ---------------------------------------------------------------------------
func _test_hands_and_lantern() -> void:
	_begin_section("基地二维手部与提灯")
	var b := current_scene
	var pv := b.get("player_visual") as PlayerVisualManager
	var wv := b.get_node("WorldVisual") as WorldVisual
	_check(pv.use_hand_overlay and not pv.use_sword_overlay and pv.hide_hands_in_modal, "基地 PlayerVisual 三项手部配置正确")
	_check(pv.current_mode == "explore", "基地处于自由探索模式")
	_check(_count_hands_layers(b) == 1, "基地只存在一个 FirstPersonHands 实例")
	var hands := _find_hands(b) as CanvasLayer
	_check(hands != null and hands.visible and bool(hands.get("_motion").visible), "自由探索显示二维左手")
	var right_node := hands.get("_right") as Node2D
	_check(not right_node.visible and hands.get("_idle") == null and hands.get("_strike") == null and (hands.get("_weapon") as Sprite2D).texture == null,
		"基地未加载右手持剑素材且右手始终不显示")
	_check(hands.get("_hand") is Sprite2D and (hands.get("_hand") as Sprite2D).texture != null
		and hands.get("_fire") is Sprite2D and (hands.get("_fire") as Sprite2D).texture != null, "左手与火焰贴图已加载")
	_check(not hands.get("_sword_enabled") and hands.get("_hide_in_modal") and bool(hands.get("_setup_complete")), "手部实例配置记录正确")
	_check(not hands.call("set_sword_pose", true) and (hands.get("_weapon") as Sprite2D).texture == null, "set_sword_pose 在基地安全拒绝右手表现")
	hands.call("set_mode", "battle")
	_check(not right_node.visible, "即使传入 battle 模式基地也不显示右手")
	hands.call("set_mode", pv.current_mode)

	var lantern := pv.lantern_controller
	var motion_pivot := lantern.motion_pivot as Node3D
	var light_node := lantern.lantern_light as OmniLight3D
	_check(not motion_pivot.visible and light_node != null, "二维手部启用时三维灯体模型隐藏而真实 OmniLight3D 节点保留")

	# 提灯真实状态同步：熄灯 -> 火焰隐藏、模型仍隐藏；点亮 -> 火焰恢复。
	var initial_lit := bool(lantern.get_light_visual_state().lit)
	lantern.set_lit(false)
	pv._process(0.016)
	_check(not (hands.get("_fire") as Sprite2D).visible and not motion_pivot.visible and not light_node.visible,
		"真实提灯熄灭时二维火焰隐藏、三维模型仍隐藏、真实灯关闭")
	lantern.set_lit(true)
	pv._process(0.016)
	_check((hands.get("_fire") as Sprite2D).visible and not motion_pivot.visible and light_node.visible,
		"真实提灯点亮时二维火焰显示、三维模型隐藏、真实灯开启")

	# 运动与转向算法：速度驱动步态、冲刺标记、视角惯性均复用。
	hands.call("update_movement", 4.0, true, false)
	hands.call("_process", 0.12)
	_check(float(hands.get("_amplitude")) > 0.0 and not bool(hands.get("_running")), "行走速度驱动手部摆动")
	var walk_amp := float(hands.get("_amplitude"))
	hands.call("update_movement", 6.5, true, true)
	hands.call("_process", 0.05)
	_check(bool(hands.get("_running")) and float(hands.get("_amplitude")) >= walk_amp * 0.5, "冲刺状态进入冲刺摆动计算")
	hands.call("update_view", 0.25, -0.15)
	_check((hands.get("_lag") as Vector2) != Vector2.ZERO, "转向输入产生手部惯性偏移")
	hands.call("update_movement", 0.0, true, false)
	# 模态后自动清理残留，避免关闭设施后突然跳动。
	pv.change_mode("modal")
	_check(float(hands.get("_amplitude")) == 0.0 and (hands.get("_lag") as Vector2) == Vector2.ZERO, "进入模态清理运动残留")
	pv.change_mode("explore")

	# 参数调整：缩放、火焰位置与 motion 父级关系。
	var motion := hands.get("_motion") as Node2D
	var fire := hands.get("_fire") as Sprite2D
	_check(fire.get_parent() == motion, "火焰与左手共用 Motion 父级运动坐标系")
	_check(wv.apply_visual_value("hand_scale", 0.75), "手部整体缩放参数应用成功")
	var vp := root.get_visible_rect().size
	var expected_scale := minf(vp.y / 1080.0, vp.x / 1920.0) * 0.75
	_check(absf(motion.scale.x - expected_scale) < 0.01 and is_equal_approx(motion.scale.x, motion.scale.y), "手部缩放保持贴图等比且与视口尺寸匹配")
	var motion_scale := motion.scale
	_check(wv.apply_visual_value("hand_x", 30) and motion.position != Vector2.ZERO and motion.scale == motion_scale, "手部位置偏移实时生效")
	_check(wv.apply_visual_value("hand_fx", 12) and wv.apply_visual_value("hand_fy", -8), "火焰灯芯偏移参数应用成功")
	_check(wv.apply_visual_value("hand_breath", 8) and wv.apply_visual_value("hand_walk", 15) and wv.apply_visual_value("hand_run", 24)
		and wv.apply_visual_value("hand_lag", 0.4) and wv.apply_visual_value("hand_return", 10), "运动幅度参数全部可实时调整")
	_check(wv.reset_visual_defaults(), "手部参数恢复默认")

	# 二维关闭与重开恢复三维模型与火焰规则。
	_check(wv.apply_visual_value("hand_enabled", false), "关闭二维手部参数成功")
	_check(not hands.visible and not fire.visible and motion_pivot.visible, "关闭二维手部后隐藏左手与火焰并恢复三维灯体模型")
	_check(wv.apply_visual_value("hand_enabled", true) and hands.visible and not motion_pivot.visible, "重新开启二维手部后恢复左手并隐藏三维模型")

	# 窗口尺寸变化适配（逻辑尺寸与纵横比）。
	_check(_hands_window_connections(hands) == 1, "窗口 size_changed 对手部布局仅绑定一次")
	var original_root_size := root.size
	root.size = Vector2i(1280, 960)
	for i in 3:
		await process_frame
	var motion_4_3 := (hands.get("_motion") as Node2D).scale
	_check(is_equal_approx(motion_4_3.x, motion_4_3.y) and motion_4_3.x > 0.0 and (hands.get("_motion") as Node2D).position.is_finite(),
		"非 16:9 尺寸变化后手部等比缩放且位置有效")
	root.size = original_root_size
	_check(wv.reset_visual_defaults(), "恢复默认手部参数后保持启用")

	# 熄灯状态进入模态再关闭：不强制点亮提灯。稍后模态矩阵会覆盖点亮态。
	lantern.set_lit(false)
	pv._process(0.016)
	pv.change_mode("modal")
	pv.change_mode("explore")
	pv._process(0.016)
	_check(not bool(lantern.get_light_visual_state().lit) and not fire.visible and hands.visible, "提灯原本熄灭时模态开关后仍保持熄灭且手部显示无火焰")
	lantern.set_lit(initial_lit)
	pv._process(0.016)


func _hands_window_connections(hands: Node) -> int:
	var count := 0
	for c: Dictionary in root.size_changed.get_connections():
		var cb: Callable = c.get("callable", Callable())
		if cb.is_valid() and cb.get_object() == hands and String(cb.get_method()) == "_update_layout":
			count += 1
	return count


func _move_player_to(area: Area3D) -> bool:
	var b := current_scene
	var pv := b.get("player_visual") as PlayerVisualManager
	pv.player.global_position = area.global_position + Vector3(0, -0.8, 0)
	pv.player.velocity = Vector3.ZERO
	for i in 8:
		await physics_frame
		if area.overlaps_body(pv.player):
			b.call("_update_interaction_target")
			return true
	b.call("_update_interaction_target")
	return false


# ---------------------------------------------------------------------------
# 基地模态与手部显隐矩阵、修改器互斥
# ---------------------------------------------------------------------------
func _test_modal_matrix() -> void:
	_begin_section("基地模态与显隐")
	var b := current_scene
	var wv := b.get_node("WorldVisual") as WorldVisual
	var pv := b.get("player_visual") as PlayerVisualManager
	var rt := b.get("runtime_tuner") as Node
	var hands := _find_hands(b) as CanvasLayer
	var motion_pivot := pv.lantern_controller.motion_pivot as Node3D
	var lantern := pv.lantern_controller as LanternController
	_check(rt != null and not bool(rt.call("is_panel_open")), "进入模态矩阵前修改器关闭")
	wv.reset_visual_defaults()
	pv.change_mode("explore")
	lantern.set_lit(true)
	pv._process(0.016)

	# 先验证 F 提示在探索中可见且不被手部隐藏影响。
	_check(hands.visible and motion_pivot.visible == false, "自由探索左手显示、三维模型隐藏")
	var cases: Array = [
		{"kind": "menu", "modal": _m("PLAYER_MENU")},
		{"kind": "facility", "area": b.get("entrance_area"), "modal": _m("EXPEDITION"), "name": "远征确认"},
		{"kind": "facility", "area": b.get("editor_area"), "modal": _m("DECK_EDITOR"), "name": "牌组编辑"},
		{"kind": "facility", "area": b.get("warehouse_area"), "modal": _m("WAREHOUSE"), "name": "仓库"},
		{"kind": "facility", "area": b.get("dismantle_area"), "modal": _m("DISMANTLE"), "name": "分解台"},
		{"kind": "facility", "area": b.get("medical_station_area"), "modal": _m("MEDICAL_STATION"), "name": "医疗台"},
	]
	var modal_values := 0
	for item: Dictionary in cases:
		modal_values += 1
		if String(item.kind) == "menu":
			_press_action("toggle_weapon_deck_viewer")
			_release_action("toggle_weapon_deck_viewer")
			await process_frame
		else:
			var area := item.area as Area3D
			var overlapped: bool = await _move_player_to(area)
			_check(overlapped and b.get("_selected_area") == area, "接近%s后选中唯一交互目标并显示提示" % String(item.get("name", "")))
			_press_action("interact")
			_release_action("interact")
			await process_frame
		_check(int(b.get("_modal")) == int(item.modal) and pv.current_mode == "modal", "进入模态 %d 并切换玩家模式" % int(item.modal))
		_check(not hands.visible and not (hands.get("_motion") as Node2D).visible and not (hands.get("_fire") as Sprite2D).visible,
			"模态打开时二维左手与二维火焰隐藏 modal=%d" % int(item.modal))
		_check(not motion_pivot.visible, "模态隐藏二维手部时不恢复三维灯体模型 modal=%d" % int(item.modal))
		_check(bool((hands.get("_settings") as Dictionary).get("hand_enabled", false)), "模态隐藏不覆盖用户 hand_enabled 设置 modal=%d" % int(item.modal))
		_check(bool(lantern.get_light_visual_state().lit), "模态打开不熄灭真实提灯 modal=%d" % int(item.modal))
		_check(not bool(rt.get("_open_allowed")), "模态期间修改器打开许可关闭 modal=%d" % int(item.modal))
		_press_key(KEY_QUOTELEFT)
		await process_frame
		_check(not bool(rt.call("is_panel_open")) and not paused, "模态期间按反引号不能打开修改器 modal=%d" % int(item.modal))

		if int(item.modal) == _m("PLAYER_MENU"):
			# 覆盖消耗品页面（玩家菜单内消耗品视图）仍保持手部隐藏与模态隔离。
			_press_key(KEY_QUOTELEFT)
			_check(not hands.visible and int(b.get("_modal")) == _m("PLAYER_MENU"), "菜单内切换/按键后手部仍隐藏")

		if int(item.modal) == _m("DECK_EDITOR"):
			var ui_open: Node = b.get("base_ui")
			var rack_open: Control = ui_open.get_node("%WeaponRackPanel") as Control
			var embedded_de: Control = rack_open.get_node("%DeckEditor") as Control
			_check(rack_open.visible and ui_open.get_node_or_null("%DeckEditor") == null, "武器架打开时独立面板可见且 BaseUI 无第二编辑器")
			_check(rack_open.get_node("Dimmer").visible and not embedded_de.get_node("Dimmer").visible and rack_open.get_node("%CloseButton").visible and not embedded_de.get_node("%CloseButton").visible, "武器架只有一层遮罩与一个关闭按钮")
		elif int(item.modal) == _m("EXPEDITION"):
			var conf_dialog: ConfirmationDialog = (b.get("base_ui") as Node).get_node("%ExpeditionConfirmation") as ConfirmationDialog
			_check(conf_dialog.visible and conf_dialog.dialog_text.contains("当前武器：") and conf_dialog.dialog_text.contains("实战牌组：") and conf_dialog.dialog_text.contains("随身承重上限") and conf_dialog.dialog_text.contains("转化箱上限"), "远征确认窗展示当前武器、牌组与 kg 承重摘要")

		# 关闭路径：菜单用真实 ui_cancel 路由，确认弹窗直接走关闭接口避免原生窗口模态差异。
		if int(item.modal) == _m("EXPEDITION"):
			b.call("_close_modal")
		elif int(item.modal) == _m("PLAYER_MENU"):
			_press_action("ui_cancel")
			_release_action("ui_cancel")
			await process_frame
		else:
			_press_action("ui_cancel")
			_release_action("ui_cancel")
			await process_frame
			if int(b.get("_modal")) != _m("NONE"):
				b.call("_close_modal")
			await process_frame
		_check(int(b.get("_modal")) == _m("NONE") and pv.current_mode == "explore", "模态关闭后恢复 NONE 与 explore 模式 modal=%d" % int(item.modal))
		_check(hands.visible and (hands.get("_motion") as Node2D).visible and not motion_pivot.visible, "关闭模态后按 hand_enabled 恢复左手 modal=%d" % int(item.modal))
		_check((hands.get("_fire") as Sprite2D).visible and bool(lantern.get_light_visual_state().lit), "关闭模态后火焰按真实提灯状态恢复 modal=%d" % int(item.modal))
		_check(bool(rt.get("_open_allowed")), "关闭模态后恢复修改器打开许可 modal=%d" % int(item.modal))
		_check(_count_hands_layers(b) == 1, "模态往返不重复实例化手部 modal=%d" % int(item.modal))
		if int(item.modal) == _m("DECK_EDITOR"):
			var rack_closed: Control = (b.get("base_ui") as Node).get_node("%WeaponRackPanel") as Control
			_check(not rack_closed.visible and not bool(rack_closed.get("_deck_session_open")), "武器架关闭后嵌入编辑器会话已清理")
	_check(modal_values == 6, "已覆盖全部六种基地模态")

	# 手部原本关闭时进入/退出模态仍保持关闭，三维模型不被误隐藏。
	_check(wv.apply_visual_value("hand_enabled", false) and not hands.visible and motion_pivot.visible, "用户主动关闭二维手部后显示三维模型")
	var warehouse_area := b.get("warehouse_area") as Area3D
	var w_over: bool = await _move_player_to(warehouse_area)
	_check(w_over, "移动到仓库区域")
	_press_action("interact")
	_release_action("interact")
	await process_frame
	_check(int(b.get("_modal")) == _m("WAREHOUSE"), "通过真实 F 输入打开仓库模态")
	_check(wv.apply_visual_value("hand_scale", 0.7) and not hands.visible and not (hands.get("_motion") as Node2D).visible,
		"模态期间调整手部参数保留设置但继续隐藏")
	# hand_enabled=false 时三维模型保持可见（模态不改变模型）。
	_check(motion_pivot.visible, "用户关闭二维手部期间三维灯体模型保持可见")
	b.call("_close_modal")
	_check(int(b.get("_modal")) == _m("NONE") and not hands.visible and motion_pivot.visible and bool((hands.get("_settings") as Dictionary).get("hand_enabled", true)) == false,
		"关闭设施后用户 hand_enabled=false 不被覆盖，手部仍隐藏且三维模型保留")
	_check(wv.apply_visual_value("hand_enabled", true) and hands.visible and not motion_pivot.visible and is_equal_approx(float((hands.get("_settings") as Dictionary).get("hand_scale", 0.0)), 0.7),
		"重新开启二维手部后恢复模态期间调整的参数")
	wv.reset_visual_defaults()

	# 设施打开失败恢复路径：把玩家放到仓库外，直接 _open_facility 应拒绝且不改变模态与手部。
	pv.player.global_position = Vector3(0, pv.player.global_position.y, 0)
	pv.player.velocity = Vector3.ZERO
	for i in 5:
		await physics_frame
	b.call("_update_interaction_target")
	var far_area: Area3D = warehouse_area
	if not far_area.overlaps_body(pv.player):
		b.call("_open_facility", far_area)
		_check(int(b.get("_modal")) == _m("NONE") and hands.visible and bool(rt.get("_open_allowed")), "超出范围设施打开被拒绝后手部与修改器许可正常")


func _test_base_tuner_and_input() -> void:
	_begin_section("基地修改器与输入")
	var b := current_scene
	var wv := b.get_node("WorldVisual") as WorldVisual
	var pv := b.get("player_visual") as PlayerVisualManager
	var rt := b.get("runtime_tuner") as Node
	# 隔离场景修改器实例的预设路径，避免测试误写共享默认文件。
	var preset_model: RefCounted = rt.get("_preset")
	preset_model.set("base_path", _base_preset_path)
	preset_model.set("expedition_path", _exp_preset_path)

	_check(rt.get("_category") is TabBar, "基地修改器分类 TabBar 存在")
	var cat := rt.get("_category") as TabBar
	_check(not cat.visible and cat.tab_count == 2 and cat.get_tab_title(0) == "渲染调整" and cat.get_tab_title(1) == "手部调整", "基地原渲染与手部路由保留且隐藏横向标签")
	var group := rt.get("_group") as OptionButton
	_check(group.item_count == 3 and group.get_item_text(2) == "界面", "基地仅提供渲染、第一人称、界面")
	group.item_selected.emit(2)
	_check(rt.get("_text_tabs").visible and rt.get("_page").item_count == 1, "基地界面只有文字样式")
	group.item_selected.emit(0)
	_check((rt.get("_combat_rows") as Dictionary).is_empty() and (rt.get("_combat_tuning") as TabContainer).get_tab_count() == 0
		and (rt.get("_player") as TabContainer).get_tab_count() == 0, "基地修改器不创建战斗 UI 或玩家数据页面与参数行")
	_check(cat.get_node_or_null("InkTabBarOverlay") != null, "基地修改器一级分类保留 V05-B2 Ink 文字适配")
	var rows: Dictionary = rt.get("_rows")
	_check(rows.size() == wv.get_visual_definitions().size(), "基地修改器为每个有效视觉参数生成一行")
	var sample_row := rows.get("hand_scale") as Control
	_check(sample_row != null and sample_row.get_node("Header/Caption").get("theme_type_variation") == &"InkCompact", "基地手部参数行继承 InkCompact 文字样式")

	# 真实打开：反引号键、暂停、保留手部显示。
	pv.change_mode("explore")
	_check(not rt.call("is_panel_open") and not paused, "打开前修改器关闭且未暂停")
	_press_key(KEY_QUOTELEFT)
	await process_frame
	await process_frame
	_check(bool(rt.call("is_panel_open")) and paused and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "反引号键打开基地修改器并暂停、释放鼠标")
	var hands := _find_hands(b) as CanvasLayer
	_check(hands.visible, "打开基地开发修改器时保留二维手部用于观察")

	# 分类切换隔离：尝试切到不存在的玩家/战斗分类索引回落到渲染页。
	rt.call("_select_category", 2)
	_check((rt.get("_tabs") as Control).visible and not (rt.get("_hands") as Control).visible and not (rt.get("_player") as Control).visible,
		"基地修改器拒绝无效玩家分类并保持渲染页")
	rt.call("_select_category", 1)
	_check((rt.get("_hands") as Control).visible and not (rt.get("_tabs") as Control).visible, "切到手部调整页正常")

	# 滑块、数值输入与颜色输入真实控件信号路径。
	rt.call("_select_category", 0)
	var scale_row := rows.get("hand_scale") as Node
	var slider := scale_row.get_node("Slider") as HSlider
	slider.value = 0.66
	_check(is_equal_approx(float(wv.get_visual_values()["hand_scale"]), float(slider.value)), "拖动/设置滑块实时应用到 WorldVisual")
	var energy_row := rows.get("base_light_energy") as Node
	var num := energy_row.get_node("Header/Number") as SpinBox
	num.value = 6.4
	_check(is_equal_approx((b.get_node("Lights/AreaLight3D") as AreaLight3D).light_energy, 6.4), "数值输入控件实时调整基地主光亮度")
	var color_row := rows.get("base_light_color") as Node
	var color_btn := color_row.get_node("Header/Color") as ColorPickerButton
	var chosen := Color(0.95, 0.82, 0.65, 1)
	color_btn.color = chosen
	color_btn.color_changed.emit(chosen)
	_check((b.get_node("Lights/AreaLight3D") as AreaLight3D).light_color.is_equal_approx(chosen), "颜色选择控件实时调整基地主光颜色")

	# 标题栏拖动。
	var frame := rt.get("_frame") as Control
	var before_pos := frame.position
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	rt.call("_drag_title", down)
	var motion_ev := InputEventMouseMotion.new()
	motion_ev.relative = Vector2(24, -18)
	rt.call("_drag_title", motion_ev)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	rt.call("_drag_title", up)
	_check(frame.position != before_pos and frame.position.x >= 0.0 and frame.position.y >= 0.0, "修改器标题栏拖动改变位置且不拖出视口")

	# 面板打开期间 F、Tab、WASD、点击不穿透到基地玩法。
	var pos_before := pv.player.global_position
	_press_action("interact")
	_release_action("interact")
	_press_key(KEY_TAB)
	_press_key(KEY_F)
	_hold_key(KEY_W, true)
	for i in 5:
		await process_frame
	_hold_key(KEY_W, false)
	_press_action("toggle_weapon_deck_viewer")
	_release_action("toggle_weapon_deck_viewer")
	var click := InputEventMouseButton.new()
	click.position = Vector2(4, 4)
	click.global_position = Vector2(4, 4)
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	root.push_input(click, true)
	click.pressed = false
	root.push_input(click, true)
	_check(int(b.get("_modal")) == _m("NONE"), "修改器打开期间 F、Tab、点击均不打开基地设施或背包")
	_check(pv.player.global_position.distance_to(pos_before) < 0.01, "修改器暂停期间玩家不移动")

	# 快捷键在设施模态中互斥：直接请求打开面板也被许可门闩拒绝。
	rt.call("_set_panel_open", false)
	_check(not paused and not bool(rt.call("is_panel_open")), "关闭修改器后恢复非暂停状态")

	# 保存/读取/恢复默认按钮路径（使用隔离路径）。
	(wv as WorldVisual).apply_visual_value("hand_scale", 0.69)
	rt.call("_select_category", 0)
	rt.call("_save_preset")
	_check(FileAccess.file_exists(_base_preset_path), "修改器「保存」写入隔离基地预设文件")
	wv.apply_visual_value("hand_scale", 0.45)
	rt.call("_load_preset")
	_check(is_equal_approx(float(wv.get_visual_values()["hand_scale"]), 0.69), "修改器「读取」恢复已保存基地预设")
	rt.call("_reset_defaults")
	_check(is_equal_approx(float(wv.get_visual_values()["hand_scale"]), 0.6), "修改器「恢复默认」恢复基地正式默认值")
	var saved_hash := _file_sha256(_base_preset_path)
	rt.call("_reset_defaults")
	_check(_file_sha256(_base_preset_path) == saved_hash, "恢复默认不删除也不改写磁盘预设")

	# 玩家打开背包/仓库时不能打开修改器（含直接 _set_panel_open 尝试）。
	var menu_before := int(b.get("_modal"))
	b.call("_open_player_menu")
	_press_key(KEY_QUOTELEFT)
	rt.call("_set_panel_open", true)
	_check(not bool(rt.call("is_panel_open")) and int(b.get("_modal")) == _m("PLAYER_MENU") and int(menu_before) == _m("NONE"),
		"玩家背包模态期间快捷键与直接调用均不能打开修改器")
	b.call("_close_modal")

	# 修改器已打开时设施直接请求也被阻止。
	rt.call("_set_panel_open", true)
	b.call("_open_facility", b.get("warehouse_area"))
	b.call("_open_player_menu")
	_check(int(b.get("_modal")) == _m("NONE") and bool(rt.call("is_panel_open")), "修改器打开期间直接请求设施与背包均被拒绝")
	# 模态所有者主动撤销许可时立即关闭已打开面板并归还暂停。
	rt.call("set_open_allowed", false)
	_check(not bool(rt.call("is_panel_open")) and not paused, "撤销打开许可会收起已打开修改器并恢复暂停状态")

	# 原已暂停状态下开关修改器恢复进入前 paused=true。
	b.call("_refresh_visual_tuner_access")
	paused = true
	rt.call("_set_panel_open", true)
	_check(bool(rt.call("is_panel_open")) and paused, "原暂停状态可打开修改器")
	rt.call("_set_panel_open", false)
	_check(not bool(rt.call("is_panel_open")) and paused, "关闭修改器恢复原 paused=true 而非强制 false")
	paused = false
	_check(is_instance_valid(b.get("runtime_tuner")), "基地修改器实例在测试中未被释放")
	_check(b.get("_base_initialized") != null, "基地初始化状态字段有效")
	b.set("_base_initialized", false)
	b.call("_refresh_visual_tuner_access")
	_press_key(KEY_QUOTELEFT)
	_check(not bool(rt.call("is_panel_open")), "基地初始化失败/未完成时不允许打开修改器")
	b.set("_base_initialized", true)
	b.call("_refresh_visual_tuner_access")
	_check(bool(rt.get("_open_allowed")), "恢复初始化状态后重新授予修改器许可")


# ---------------------------------------------------------------------------
# 基地独立预设格式、校验、回滚与隔离
# ---------------------------------------------------------------------------
func _write_raw_cfg(path_user: String, version: Variant, profile: Variant, values: Variant, write_version: bool = true, write_profile: bool = true, write_values: bool = true) -> Error:
	var cfg := ConfigFile.new()
	if write_version:
		cfg.set_value("render", "version", version)
	if write_profile:
		cfg.set_value("render", "profile", profile)
	if write_values:
		cfg.set_value("render", "values", values)
	return cfg.save(path_user)


func _test_preset_contracts_and_isolation() -> void:
	_begin_section("独立预设与回滚")
	var b := current_scene
	var wv := b.get_node("WorldVisual") as WorldVisual
	var rt := b.get("runtime_tuner") as Node
	wv.reset_visual_defaults()

	var preset: RefCounted = TuningPresetScript.new()
	preset.set("base_path", _base_preset_path)
	preset.set("expedition_path", _exp_preset_path)
	_check(String(preset.call("get_preset_path", 0)) == _exp_preset_path and String(preset.call("get_preset_path", 1)) == _base_preset_path,
		"get_preset_path 按场景类型返回隔离路径")
	_check(int(preset.call("get_preset_version", 0)) == 3 and int(preset.call("get_preset_version", 1)) == 1,
		"get_preset_version 返回远征 3、基地 1")
	_check(String(TuningPresetScript.PATH) == "user://debug/render_tuning.cfg" and String(TuningPresetScript.BASE_PATH) == "user://debug/base_render_tuning.cfg",
		"正式常量 PATH 与 BASE_PATH 指向各自独立默认文件")

	var values := wv.get_visual_values()
	values["hand_scale"] = 0.77
	values["base_light_energy"] = 5.25
	values["lamp_energy"] = 2.6
	_check(int(preset.call("save_base_preset", values)) == OK, "save_base_preset 保存基地预设成功")
	_check(int(preset.call("save_base_preset", values)) == OK, "已存在预设文件时重复保存覆盖成功")
	var cfg_check := ConfigFile.new()
	_check(cfg_check.load(_base_preset_path) == OK and int(cfg_check.get_value("render", "version", -1)) == 1
		and String(cfg_check.get_value("render", "profile", "")) == "base"
		and (cfg_check.get_value("render", "values", {}) as Dictionary).size() == 69, "基地预设文件包含 version=1、profile=base 和 69 项 values")

	var loaded: Dictionary = preset.call("load_base_preset", wv.get_visual_definitions())
	var loaded_vals: Dictionary = loaded.get("values", {}) as Dictionary
	var load_diff := "err=" + str(loaded.get("error", -1)) + " size=" + str(loaded_vals.size())
	for k: String in values:
		if not loaded_vals.has(k) or loaded_vals[k] != values[k]:
			load_diff += " key=" + k + " orig=" + str(values[k]) + " loaded=" + str(loaded_vals.get(k)) + " t=" + type_string(typeof(loaded_vals.get(k)))
			break
	_check(int(loaded.get("error", -1)) == OK and _values_approx_equal(loaded_vals, values), "load_base_preset 完整读取并校验基地预设 " + load_diff)

	# 与远征预设互不影响：写入另一文件并核对哈希。
	var base_file_hash := _file_sha256(_base_preset_path)
	var exp_preset: RefCounted = TuningPresetScript.new()
	exp_preset.set("expedition_path", _exp_preset_path)
	exp_preset.set("base_path", _base_preset_path)
	# 构造远征默认 66 项测试字典：基地 69 项减去 5 项 base_light，加上 2 项 shaft_*。
	var exp_like_values := wv.get_visual_values()
	for k in ["base_light_energy", "base_light_color", "base_light_range", "base_light_indirect", "base_light_fog"]:
		exp_like_values.erase(k)
	exp_like_values["shaft_energy"] = 10.0
	exp_like_values["shaft_color"] = Color("b0d9ff")
	_check(int(exp_preset.call("save_preset", exp_like_values)) == OK and _file_sha256(_base_preset_path) == base_file_hash,
		"保存模拟远征预设不修改基地预设文件")
	var exp_file_hash := _file_sha256(_exp_preset_path)
	_check(int(preset.call("save_base_preset", values)) == OK and _file_sha256(_exp_preset_path) == exp_file_hash,
		"保存基地预设不修改远征预设文件")
	_check(int(preset.call("save_preset", exp_like_values)) == OK and _file_sha256(_base_preset_path) == base_file_hash,
		"实例同一预设器 save_preset 仍只写远征路径")

	# 非法预设样本：版本、profile、缺字段、多字段、越界、类型、非有限数、截断文件。
	var bad_cases: Array[Dictionary] = []
	bad_cases.append({"label": "缺少 version", "custom": true})
	bad_cases.append({"label": "版本为 2", "v": 2})
	bad_cases.append({"label": "版本为 3（远征版本）", "v": 3})
	bad_cases.append({"label": "版本为字符串", "v": "1"})
	bad_cases.append({"label": "缺少 profile", "custom": true, "kind": "no_profile"})
	bad_cases.append({"label": "profile 为 expedition", "profile": "expedition"})
	bad_cases.append({"label": "缺少 values", "custom": true, "kind": "no_values"})
	var no_hand := values.duplicate()
	no_hand.erase("hand_scale")
	bad_cases.append({"label": "缺少关键 hand_scale 字段", "vals": no_hand})
	var extra_key := values.duplicate()
	extra_key["unexpected"] = 1.0
	bad_cases.append({"label": "多出未定义字段", "vals": extra_key})
	var oob_low := values.duplicate()
	oob_low["base_light_energy"] = -0.5
	bad_cases.append({"label": "base_light_energy 小于下限", "vals": oob_low})
	var oob_high := values.duplicate()
	oob_high["post_steps"] = 99
	bad_cases.append({"label": "post_steps 越界或破坏整数", "vals": oob_high})
	var frac_step := values.duplicate()
	frac_step["post_steps"] = 9.5
	bad_cases.append({"label": "整数步长参数传入小数", "vals": frac_step})
	var bad_str := values.duplicate()
	bad_str["hand_scale"] = "0.6"
	bad_cases.append({"label": "数值参数传入字符串", "vals": bad_str})
	var bad_bool := values.duplicate()
	bad_bool["hand_enabled"] = 1
	bad_cases.append({"label": "布尔参数传入整数", "vals": bad_bool})
	var bad_alpha := values.duplicate()
	bad_alpha["post_ink"] = Color(0.1, 0.1, 0.1, 0.5)
	bad_cases.append({"label": "颜色参数 alpha 非 1", "vals": bad_alpha})
	var bad_inf := values.duplicate()
	bad_inf["hand_scale"] = INF
	bad_cases.append({"label": "非有限浮点数 INF", "vals": bad_inf})
	bad_cases.append({"label": "非有限浮点数 NAN", "vals": _nan_values(values)})

	var defs := wv.get_visual_definitions()
	# 先应用一份已知有效基准。
	_check(wv.apply_visual_preset(values), "写入异常样本前先应用合法基准")
	var baseline_runtime := wv.get_visual_values()
	var rejected := 0
	for sample: Dictionary in bad_cases:
		var write_err := OK
		if sample.has("vals"):
			write_err = _write_raw_cfg(_base_preset_path, 1, "base", sample["vals"])
		elif sample.get("kind", "") == "no_profile":
			write_err = _write_raw_cfg(_base_preset_path, 1, "base", values, true, false, true)
		elif sample.get("kind", "") == "no_values":
			write_err = _write_raw_cfg(_base_preset_path, 1, "base", values, true, true, false)
		elif sample.get("custom", false) and String(sample.get("label", "")) == "缺少 version":
			write_err = _write_raw_cfg(_base_preset_path, 1, "base", values, false, true, true)
		else:
			var ver: Variant = sample.get("v", 1)
			var prof: Variant = sample.get("profile", "base")
			write_err = _write_raw_cfg(_base_preset_path, ver, prof, values)
		var result: Dictionary = preset.call("load_base_preset", defs) if write_err == OK else {"error": write_err}
		if int(result.get("error", 0)) != OK and not result.has("values"):
			rejected += 1
	_check(rejected == bad_cases.size(), "全部 %d 类损坏/越界/版本错误基地预设均被拒绝且不返回 values" % bad_cases.size())
	_check(wv.get_visual_values() == baseline_runtime, "全部异常预设读取后当前运行参数完全未变")

	# 截断损坏文本。
	var corrupt_file := FileAccess.open(_base_preset_path, FileAccess.WRITE)
	corrupt_file.store_string("[render\nversion=1\nvalues={broken")
	corrupt_file.close()
	var corrupt_result: Dictionary = preset.call("load_base_preset", defs)
	_check(int(corrupt_result.get("error", 0)) != OK, "截断语法损坏的基地预设文件被拒绝")

	# 通过场景修改器 _load_preset 实测失败保留当前画面与控件同步。
	var scene_preset: RefCounted = rt.get("_preset")
	scene_preset.set("base_path", _base_preset_path)
	_check(wv.apply_visual_value("hand_scale", 0.62), "应用当前有效参数 0.62")
	var before_failed_load := wv.get_visual_values()
	_write_raw_cfg(_base_preset_path, 1, "base", _missing_key_dict(wv.get_visual_values()))
	rt.call("_load_preset")
	_check(wv.get_visual_values() == before_failed_load and float(wv.get_visual_values()["hand_scale"]) == 0.62,
		"损坏预设经修改器读取失败后完整保留当前参数")
	var row_after := (rt.get("_rows") as Dictionary)["hand_scale"] as Node
	_check(is_equal_approx(float((row_after.get_node("Header/Number") as SpinBox).value), 0.62), "读取失败后控件显示同步回当前有效值")
	# 再写入合法预设并读取，验证恢复与保存。
	_check(int(scene_preset.call("save_base_preset", values)) == OK, "保存合法预设供修改器读取")
	rt.call("_load_preset")
	_check(is_equal_approx(float(wv.get_visual_values()["hand_scale"]), 0.77) and is_equal_approx(float(wv.get_visual_values()["base_light_energy"]), 5.25),
		"写入合法预设后修改器读取成功并应用")
	_check(wv.reset_visual_defaults(), "预设测试后恢复基地默认参数")


func _nan_values(base_values: Dictionary) -> Dictionary:
	var d := base_values.duplicate()
	d["hand_scale"] = NAN
	return d


func _missing_key_dict(source: Dictionary) -> Dictionary:
	var d := source.duplicate()
	d.erase("hand_scale")
	return d


# ---------------------------------------------------------------------------
# 预设自动加载隔离与「无 RuntimeTuner」独立运行
# ---------------------------------------------------------------------------
func _test_preset_auto_load_and_without_tuner() -> void:
	_begin_section("预设自动加载与无修改器")
	await _cleanup_scene_only()
	paused = false

	# 直接读取上一分区已保存的合法基地预设文件作为完整合法 69 项模板。
	var seed_preset: RefCounted = TuningPresetScript.new()
	seed_preset.set("base_path", _base_preset_path)
	var template_cfg := ConfigFile.new()
	_check(template_cfg.load(_base_preset_path) == OK, "读取已有合法基地预设文件作为模板")
	var base_values: Dictionary = (template_cfg.get_value("render", "values", {}) as Dictionary).duplicate(true)
	base_values["hand_scale"] = 0.82
	base_values["base_light_energy"] = 5.75
	base_values["hand_x"] = 33.0
	_check(base_values.size() == 69 and int(seed_preset.call("save_base_preset", base_values)) == OK, "自动加载测试预设写入隔离路径成功")
	var preset_hash_before := _file_sha256(_base_preset_path)

	var b2: Node = (load(BASE_PATH) as PackedScene).instantiate()
	(b2.get_node("RuntimeTuner") as Node).set("visual_preset_path_override", _base_preset_path)
	root.add_child(b2)
	current_scene = b2
	for i in 6:
		await process_frame
	var wv2 := b2.get_node("WorldVisual") as WorldVisual
	_check(wv2.is_initialized() and is_equal_approx(float(wv2.get_visual_values()["hand_scale"]), 0.82)
		and is_equal_approx(float(wv2.get_visual_values()["base_light_energy"]), 5.75), "调试场景入树时自动加载合法基地视觉预设")
	_check(_file_sha256(_base_preset_path) == preset_hash_before, "自动加载预设只读内存应用不修改磁盘文件")
	# 损坏预设自动加载时保留正式默认值且场景正常进入。
	_write_raw_cfg(_base_preset_path, 99, "base", _missing_key_dict(base_values))
	var b2b: Node = (load(BASE_PATH) as PackedScene).instantiate()
	(b2b.get_node("RuntimeTuner") as Node).set("visual_preset_path_override", _base_preset_path)
	# 替换 current_scene 前移除 b2。
	current_scene = null
	b2.queue_free()
	await process_frame
	await process_frame
	root.add_child(b2b)
	current_scene = b2b
	for i in 5:
		await process_frame
	_check(is_equal_approx(float((b2b.get_node("WorldVisual") as WorldVisual).get_visual_values()["hand_scale"]), 0.6),
		"基地预设版本/字段损坏时自动加载保留正式默认值")

	# 无 RuntimeTuner 实例运行 Base：漫画渲染、二维手部、模态显隐全部照常工作，且不读取调试预设。
	current_scene = null
	b2b.queue_free()
	await process_frame
	await process_frame
	var b3: Node = (load(BASE_PATH) as PackedScene).instantiate()
	var rt_to_remove := b3.get_node_or_null("RuntimeTuner")
	if rt_to_remove != null:
		b3.remove_child(rt_to_remove)
		rt_to_remove.free()
	b3.set("runtime_tuner", null)
	root.add_child(b3)
	current_scene = b3
	for i in 5:
		await process_frame
	var wv3 := b3.get_node("WorldVisual") as WorldVisual
	_check(b3.get_node_or_null("RuntimeTuner") == null and wv3.is_initialized(), "移除 RuntimeTuner 后基地仍正常启动且 WorldVisual 初始化成功")
	_check(_count_overridden_surfaces(b3) > 20 and is_equal_approx(float(wv3.get_visual_values()["hand_scale"]), 0.6),
		"无修改器时 Toon 材质生效且使用正式默认参数而非调试预设")
	var hands3 := _find_hands(b3) as CanvasLayer
	_check(hands3 != null and hands3.visible and not (b3.get("player_visual") as PlayerVisualManager).lantern_controller.motion_pivot.visible,
		"无 RuntimeTuner 时二维左手仍初始化并隐藏三维模型")
	b3.call("_open_player_menu")
	_check(int(b3.get("_modal")) == _m("PLAYER_MENU") and not hands3.visible, "无修改器时基地背包模态正常打开并隐藏手部")
	b3.call("_close_modal")
	_check(int(b3.get("_modal")) == _m("NONE") and hands3.visible, "无修改器时关闭模态正常恢复手部")

	# 延迟初始化兼容：WorldVisual 尚未初始化时 RuntimeTuner 等待信号并复用结果。
	var late_world := Node3D.new()
	root.add_child(late_world)
	_temp_nodes.append(late_world)
	var late_env := _make_env_host(late_world)
	var late_env_original := late_env.environment
	var wv_late: WorldVisual = WorldVisualScript.new()
	wv_late.world_root = late_world
	wv_late.world_environment = late_env
	wv_late.visual_profile = WorldVisualScript.VisualProfile.BASE
	var tuner_scene: PackedScene = load("res://addons/runtime_tuner/RuntimeTuner.tscn") as PackedScene
	var tuner_late: Node = tuner_scene.instantiate()
	tuner_late.set("world_visual", wv_late)
	tuner_late.set("visual_only", true)
	tuner_late.set("visual_preset_path_override", _unused_preset_path)
	root.add_child(tuner_late)
	await process_frame
	_check(is_instance_valid(tuner_late) and not bool(tuner_late.get("_visual_controls_ready")), "WorldVisual 尚未完成初始化时 RuntimeTuner 等待而不误释放")
	root.add_child(wv_late)
	_check(wv_late.is_initialized() and bool(tuner_late.get("_visual_controls_ready")) and tuner_late.get("_render") == wv_late.get_render_tuning(),
		"WorldVisual 后续初始化成功后通过信号完成 RuntimeTuner 初始化且共享实例")
	tuner_late.queue_free()
	await process_frame
	await process_frame
	_check(wv_late.is_initialized() and late_env.environment != late_env_original, "RuntimeTuner 退出不会释放 WorldVisual 的共享渲染与环境副本")
	wv_late.dispose()
	_check(late_env.environment == late_env_original, "WorldVisual 退出后恢复合成世界原始 Environment")
	# RuntimeTuner 在缺失 WorldVisual 引用时安全释放自身。
	var orphan_tuner: Node = tuner_scene.instantiate()
	orphan_tuner.set("visual_preset_path_override", _unused_preset_path)
	root.add_child(orphan_tuner)
	var orphan_ref: WeakRef = weakref(orphan_tuner)
	await process_frame
	await process_frame
	_check(orphan_ref.get_ref() == null, "缺失 WorldVisual 的 RuntimeTuner 在调试构建中安全释放")

	# 清理临时场景并恢复干净 current_scene，供后续场景切换测试使用。
	current_scene = null
	b3.queue_free()
	await process_frame
	await process_frame
	_temp_nodes.erase(late_world)
	if is_instance_valid(late_world):
		late_world.queue_free()
	await process_frame





# ---------------------------------------------------------------------------
# 远征视觉接入、四类修改器与 v1/v2/v3 预设兼容
# ---------------------------------------------------------------------------
func _enter_expedition_via_game() -> bool:
	paused = false
	if current_scene == null or current_scene.scene_file_path != EXPEDITION_PATH:
		_check(bool(_gm.call("start_expedition")), "GameManager.start_expedition 请求进入远征")
	return await _wait_until(func() -> bool:
		var s := current_scene
		if s == null or s.scene_file_path != EXPEDITION_PATH or bool(_gm.get("_transition_in_progress")):
			return false
		var em: Node = s.get("_expedition_manager")
		if em == null or not bool(em.get("_deck_initialized")):
			return false
		var wm: Node = em.get("world_manager")
		return wm != null and int(wm.get("current_state")) == 1
	, 2400)


func _test_expedition_tuner_and_hands() -> void:
	_begin_section("远征视觉与预设兼容")
	# 由真实入口从当前空场景进入远征。
	await _cleanup_scene_only()
	_check(await _enter_expedition_via_game(), "进入远征并处于探索状态")
	for i in 6:
		await process_frame
	var exp := current_scene
	var wv := exp.get_node_or_null("WorldVisual") as WorldVisual
	var rt := exp.get_node("ExpeditionManager").get("runtime_tuner") as Node
	var em: Node = exp.get("_expedition_manager")
	var pv := em.get("world_manager").get("player_visual") as PlayerVisualManager
	_check(wv != null and wv.is_initialized() and wv.world_root == exp and int(wv.visual_profile) == 0, "远征 WorldVisual 绑定场景根并使用 EXPEDITION 配置")
	_check(rt != null and is_instance_valid(rt) and rt.get("_render") == wv.get_render_tuning(), "远征 RuntimeTuner 复用远征 WorldVisual 实例")
	_check(pv.use_hand_overlay and pv.use_sword_overlay and not pv.hide_hands_in_modal, "远征手部三项配置保持原行为默认值")

	var hands := _find_hands(exp) as CanvasLayer
	_check(hands != null and hands.visible and (hands.get("_motion") as Node2D).visible and not (hands.get("_right") as Node2D).visible,
		"远征探索显示左手且不显示右手")
	_check(hands.get("_idle") != null and hands.get("_strike") != null, "远征加载右手持剑双帧素材")
	_check(pv.lantern_controller.motion_pivot.visible == false, "远征探索三维提灯模型隐藏")

	# 四类一级分类与 51 项战斗 UI 参数完整保留。
	var cat := rt.get("_category") as TabBar
	_check(cat.tab_count == 4 and cat.get_tab_title(0) == "渲染调整" and cat.get_tab_title(1) == "手部调整"
		and cat.get_tab_title(2) == "玩家数据" and cat.get_tab_title(3) == "战斗 UI 调整", "远征保留四个一级分类及标题")
	_check((rt.get("_combat_rows") as Dictionary).size() == 51 and (rt.get("_tabs") as TabContainer).get_tab_count() == 6
		and (rt.get("_hands") as TabContainer).get_tab_count() == 4, "远征 51 项战斗 UI 参数与渲染六页/手部四页完整保留")

	# 隔离远征修改器视觉预设路径后测试保存/读取，不触碰默认 render_tuning.cfg。
	(rt.get("_preset") as RefCounted).set("expedition_path", _exp_preset_path)
	_check(rt.call("is_panel_open") == false, "远征修改器初始关闭")

	# 远征视觉参数总数与基地区分：66 项、含井道灯参数、不含 base_light 参数。
	var exp_defs := wv.get_visual_definitions()
	_check(exp_defs.size() == 66 and exp_defs.has("shaft_energy") and not exp_defs.has("base_light_energy"), "远征定义保持 66 项且含井道灯参数")
	# 远征后处理测试（Headless 跳过，Forward+ 由同一脚本验证）。
	if DisplayServer.get_name() != "headless":
		_check(bool(wv.get_visual_capabilities().get("post_process", false)), "Forward+ 下远征漫画后处理实例存在")

	# 遇敌与战斗模式切换（本地表现模式验证后恢复 explore）。
	var lantern := pv.lantern_controller as LanternController
	lantern.set_lit(true)
	pv._process(0.016)
	pv.change_mode("preparing_battle")
	_check((hands.get("_right") as Node2D).visible and (hands.get("_motion") as Node2D).visible, "preparing_battle 显示左手与右手持剑")
	hands.call("set_approach_progress", 0.5)
	pv.change_mode("battle")
	_check((hands.get("_right") as Node2D).visible and not (hands.get("_motion") as Node2D).visible, "battle 模式显示右手并隐藏左手")
	_check(bool(hands.call("set_sword_pose", true, Vector2(10, 20))) and (hands.get("_weapon") as Sprite2D).texture == hands.get("_strike"),
		"远征持剑攻击帧切换正常")
	hands.call("set_sword_pose", false)
	pv.change_mode("explore")
	_check(hands.visible and (hands.get("_motion") as Node2D).visible and not (hands.get("_right") as Node2D).visible, "远征恢复 explore 左手")

	# 远征 v1/v2/v3 预设兼容（使用真实远征 66 项定义）。
	var preset: RefCounted = TuningPresetScript.new()
	preset.set("expedition_path", _exp_preset_path)
	preset.set("base_path", _base_preset_path)
	var exp_values := wv.get_visual_values()
	_check(int(preset.call("save_preset", exp_values)) == OK, "保存远征 v3 视觉预设成功")
	var loaded_v3: Dictionary = preset.call("load_preset", exp_defs)
	_check(int(loaded_v3.get("error", -1)) == OK and _values_approx_equal(loaded_v3.get("values", {}) as Dictionary, exp_values), "读取远征 v3 预设完整匹配")

	# 构造 v2（缺全部 hand_ 字段，含 post_ 字段）与 v1（缺 hand_ 与 post_ 字段）。
	var v2_vals := exp_values.duplicate()
	for id: String in exp_defs:
		if id.begins_with("hand_"):
			v2_vals.erase(id)
	_write_exp_raw_cfg(_exp_preset_path, 2, v2_vals)
	var loaded_v2: Dictionary = preset.call("load_preset", exp_defs)
	_check(int(loaded_v2.get("error", -1)) == OK and (loaded_v2.get("values", {}) as Dictionary).size() == 66,
		"兼容远征 v2 预设并补齐 17 项手部默认值")
	var v2_bad := v2_vals.duplicate()
	v2_bad["hand_scale"] = 0.6
	_write_exp_raw_cfg(_exp_preset_path, 2, v2_bad)
	_check(int((preset.call("load_preset", exp_defs) as Dictionary).get("error", OK)) == ERR_INVALID_DATA,
		"v2 预设若已混入 hand_ 字段则按原契约拒绝")

	var v1_vals := v2_vals.duplicate()
	for id: String in exp_defs:
		if id.begins_with("post_"):
			v1_vals.erase(id)
	_write_exp_raw_cfg(_exp_preset_path, 1, v1_vals)
	var loaded_v1: Dictionary = preset.call("load_preset", exp_defs)
	_check(int(loaded_v1.get("error", -1)) == OK and _values_approx_equal(loaded_v1.get("values", {}) as Dictionary, exp_values),
		"兼容远征 v1 预设并补齐手部与后处理默认值")
	_write_exp_raw_cfg(_exp_preset_path, 4, exp_values)
	_check(int((preset.call("load_preset", exp_defs) as Dictionary).get("error", OK)) != OK, "未知未来远征预设版本被拒绝")

	# 远征场景修改器视觉保存不触碰基地预设文件。
	(rt.get("_preset") as RefCounted).set("expedition_path", _exp_preset_path)
	rt.call("_select_category", 0)
	rt.call("_save_preset")
	_check(FileAccess.file_exists(_exp_preset_path), "远征修改器保存写入隔离远征预设路径")
	rt.call("_reset_defaults")
	_check(is_equal_approx(float(wv.get_visual_values()["hand_scale"]), 0.6), "远征修改器恢复默认手部参数")

	await _cleanup_scene_only()


func _write_exp_raw_cfg(path_user: String, version: int, values: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("render", "version", version)
	cfg.set_value("render", "values", values)
	cfg.save(path_user)


# ---------------------------------------------------------------------------
# 完整往返与一次真实玩法切换（Base→确认出征→遇敌战斗胜利→L 返回 Base，再往返两次）
# ---------------------------------------------------------------------------
func _test_roundtrips(cycles: int) -> void:
	_begin_section("场景往返与释放")
	# 清理上一测试分区残留场景并清除隔离档出征标记后进入 Base 开始第 1 轮。
	await _cleanup_scene_only()
	paused = false
	_entry.call("save_with_expedition_marker", false)
	_check(bool(_gm.call("start_game")), "第 1 轮前 GameManager.start_game 进入基地")
	var first_ok: bool = await _wait_until(func() -> bool:
		return current_scene != null and current_scene.scene_file_path == BASE_PATH and not bool(_gm.get("_transition_in_progress"))
	, 1200)
	_check(first_ok, "第 1 轮基地场景就绪")
	for i in 4:
		await process_frame

	var base_env_first_id := (current_scene.get_node("WorldEnvironment") as WorldEnvironment).environment.get_instance_id()
	var exp_env_prev_id := 0
	var roundtrips_done := 0

	for cycle in range(cycles):
		var base := current_scene
		if base == null or base.scene_file_path != BASE_PATH:
			break
		var wv_base := base.get_node("WorldVisual") as WorldVisual
		var hands_base := _find_hands(base) as CanvasLayer
		_check(wv_base.is_initialized() and hands_base.visible and hands_base.get("_sword_enabled") == false,
			"第 %d 次进入基地：漫画渲染有效、仅左手持灯" % (cycle + 1))
		# 改变基地运行时参数但不保存：验证下次回来不继承远征或上次基地临时值。
		if cycle == 0:
			wv_base.apply_visual_value("base_light_energy", 9.9)
			wv_base.apply_visual_value("hand_scale", 0.7)
		var old_wv_ref: WeakRef = weakref(wv_base)
		var old_render_ref: WeakRef = weakref(wv_base.get_render_tuning())
		var old_rt_ref: WeakRef = weakref(base.get("runtime_tuner"))
		var old_hands_ref: WeakRef = weakref(hands_base)

		# 进入远征：第 1 轮走真实入口确认弹窗信号链，其余轮走 GameManager 入口。
		if cycle == 0:
			var entrance := base.get("entrance_area") as Area3D
			var overlapped: bool = await _move_player_to(entrance)
			_check(overlapped, "第 1 轮玩家移动到远征入口并重叠")
			_press_action("interact")
			_release_action("interact")
			await process_frame
			_check(int(base.get("_modal")) == _m("EXPEDITION") and not hands_base.visible, "真实 F 打开展望远征确认窗口且基地手部隐藏")
			# 确认前基地修改器许可已关闭。
			_check(not bool((base.get("runtime_tuner") as Node).get("_open_allowed")), "出征确认窗口打开期间修改器许可关闭")
			(base.get("base_ui") as Node).get_node("ExpeditionConfirmation").confirmed.emit()
		else:
			_check(bool(_gm.call("start_expedition")), "第 %d 轮 GameManager.start_expedition" % (cycle + 1))

		var exp_ready: bool = await _wait_until(func() -> bool:
			var s := current_scene
			if s == null or s.scene_file_path != EXPEDITION_PATH or bool(_gm.get("_transition_in_progress")):
				return false
			var em: Node = s.get("_expedition_manager")
			if em == null or not bool(em.get("_deck_initialized")):
				return false
			var wm: Node = em.get("world_manager")
			return wm != null and int(wm.get("current_state")) == 1
		, 2400)
		_check(exp_ready, "第 %d 轮切换到远征并进入探索就绪" % (cycle + 1))
		if not exp_ready:
			break
		for i in 5:
			await process_frame
		_check(old_wv_ref.get_ref() == null and old_render_ref.get_ref() == null and old_rt_ref.get_ref() == null and old_hands_ref.get_ref() == null,
			"第 %d 轮离开后旧基地 WorldVisual/RenderTuning/RuntimeTuner/Hands 全部释放" % (cycle + 1))

		var exp := current_scene
		var wv_exp := exp.get_node("WorldVisual") as WorldVisual
		var exp_env_host := exp.get_node("WorldEnvironment") as WorldEnvironment
		var exp_env_id := exp_env_host.environment.get_instance_id()
		if cycle > 0:
			_check(exp_env_id != exp_env_prev_id, "每次重新进入远征均创建新的运行时 Environment 副本")
		exp_env_prev_id = exp_env_id
		_check(wv_exp.is_initialized() and exp_env_host.environment != load("res://Arts/Theme/ExpeditionEnvironment.tres"),
			"第 %d 轮远征 WorldVisual 与独立 Environment 有效" % (cycle + 1))
		var exp_hands := _find_hands(exp) as CanvasLayer
		_check(exp_hands != null and exp_hands.get("_sword_enabled") and _count_hands_layers(exp) == 1,
			"第 %d 轮远征手部实例唯一且启用持剑能力" % (cycle + 1))
		if DisplayServer.get_name() != "headless":
			_check(bool(wv_exp.get_visual_capabilities().get("post_process", false)), "远征 Forward+ 漫画后处理已挂载")
		else:
			_check(not bool(wv_exp.get_visual_capabilities().get("post_process", true)), "远征 Headless 如实报告后处理未运行")

		if cycle == 0:
			# 真实遇敌触发 -> 接近与战斗换手 -> 战斗攻击表现 -> 真实胜利结算 -> 恢复探索。
			await _run_real_encounter_cycle(exp)
			# 胜利恢复探索后通过真实 L 键调试返回基地。
			_press_key(KEY_L)
		else:
			_check(bool(_gm.call("return_to_base")), "第 %d 轮 GameManager.return_to_base 返回基地" % (cycle + 1))

		var back_base_ok: bool = await _wait_until(func() -> bool:
			var s := current_scene
			return s != null and s.scene_file_path == BASE_PATH and not bool(_gm.get("_transition_in_progress")) and bool(s.get("_base_initialized"))
		, 2400)
		_check(back_base_ok, "第 %d 轮返回基地并初始化完成" % (cycle + 1))
		if not back_base_ok:
			break
		for i in 5:
			await process_frame
		var new_base := current_scene
		var wv_back := new_base.get_node("WorldVisual") as WorldVisual
		var env_back := (new_base.get_node("WorldEnvironment") as WorldEnvironment).environment
		_check(env_back.get_instance_id() != base_env_first_id and env_back != load("res://Arts/Theme/BaseEnvironment.tres"),
			"第 %d 轮返回基地创建全新独立 Environment 副本" % (cycle + 1))
		base_env_first_id = env_back.get_instance_id()
		_check(wv_back.is_initialized() and is_equal_approx(float(wv_back.get_visual_values()["base_light_energy"]), 8.662)
			and is_equal_approx(float(wv_back.get_visual_values()["hand_scale"]), 0.6),
			"第 %d 轮返回基地使用正式默认参数，不继承前次临时调整" % (cycle + 1))
		var hb := _find_hands(new_base) as CanvasLayer
		_check(hb != null and hb.visible and hb.get("_sword_enabled") == false and hb.get("_idle") == null and not (hb.get("_right") as Node2D).visible,
			"第 %d 轮返回基地恢复左手且无右手剑" % (cycle + 1))
		_check(_count_hands_layers(new_base) == 1 and new_base.get("runtime_tuner") != null and (new_base.get("runtime_tuner") as Node).get("world_visual") == wv_back,
			"第 %d 轮返回基地手部与修改器实例各唯一且无重复连接" % (cycle + 1))
		_check(paused == false, "第 %d 轮往返结束后 SceneTree 未残留暂停" % (cycle + 1))
		var rt_back := new_base.get("runtime_tuner") as Node
		_check(bool(rt_back.get("_open_allowed")), "第 %d 轮返回基地未经模态时修改器许可即为 true" % (cycle + 1))
		_press_key(KEY_QUOTELEFT)
		await process_frame
		_check(bool(rt_back.call("is_panel_open")), "第 %d 轮返回基地后立即可用反引号打开修改器" % (cycle + 1))
		_press_key(KEY_QUOTELEFT)
		await process_frame
		_check(not bool(rt_back.call("is_panel_open")) and not paused, "第 %d 轮返回基地修改器可正常关闭" % (cycle + 1))
		roundtrips_done += 1

	_check(roundtrips_done >= cycles and roundtrips_done >= 3, "完成至少 %d 次基地与远征往返生命周期验证" % roundtrips_done)


func _run_real_encounter_cycle(exp: Node) -> void:
	var em: Node = exp.get("_expedition_manager")
	var world: Node = em.get("world_manager")
	var bm: Node = em.get("battle_manager")
	var player: CharacterBody3D = world.get("player_visual").get("player")
	var pv := world.get("player_visual") as PlayerVisualManager
	var all_enemy_data: Node = root.get_node("AllEnemyData")
	var chosen_instance: Variant = null
	for room_value: Variant in world.call("get_logical_rooms"):
		if room_value == null or int(room_value.call("get_alive_enemy_count")) <= 0:
			continue
		for inst: Variant in room_value.call("get_alive_enemy_instances"):
			var iid := int(inst.get("enemy_id"))
			if iid > 0 and all_enemy_data.get_enemy(iid) != null:
				chosen_instance = inst
				break
		if chosen_instance != null:
			break
	_check(chosen_instance != null, "找到可用于真实遇敌的存活敌人实例")
	if chosen_instance == null:
		return

	var cell: Variant = chosen_instance.get("cell")
	var center_x := float(cell.x) * 15.2
	var center_z := float(cell.y) * 15.2
	var triggered := false
	for off: Vector2 in [Vector2(2.0, 0.0), Vector2(-2.0, 0.0), Vector2(0.0, 2.0), Vector2(0.0, -2.0)]:
		player.global_position = Vector3(center_x + off.x, player.global_position.y, center_z + off.y)
		player.velocity = Vector3.ZERO
		for f in 4:
			await physics_frame
		if int(world.get("current_state")) in [2, 3]:
			triggered = true
			break
	_check(triggered, "通过真实同房距离触发遇敌并进入准备阶段")
	if not triggered:
		return
	var hands := _find_hands(exp) as CanvasLayer
	var saw_right_in_prepare := false
	for i in 120:
		if (hands.get("_right") as Node2D).visible:
			saw_right_in_prepare = true
		if int(world.get("current_state")) == 3:
			break
		await process_frame
	_check(saw_right_in_prepare, "遇敌接近/换手过程中显示右手持剑")

	var reached_battle: bool = await _wait_until(func() -> bool:
		return is_instance_valid(exp) and int(world.get("current_state")) == 3 and bool(bm.get("is_battle_active"))
	, 2400)
	_check(reached_battle, "真实遇敌进入 BATTLE 且 BattleManager 激活")
	if not reached_battle:
		return
	for i in 6:
		await process_frame
	_check(pv.current_mode == "battle" and (hands.get("_right") as Node2D).visible and not (hands.get("_motion") as Node2D).visible and hands.visible,
		"正式战斗显示右手并隐藏探索左手")
	var attacked := false
	var completed_cb := func() -> void: pass
	attacked = pv.show_attack_feedback(778899, false, completed_cb)
	_check(attacked, "战斗模式下真实攻击表现接口播放成功")
	for i in 40:
		await process_frame
		if not hands.visible:
			break
	pv.cancel_attack_feedback()

	# 权威属性扣血使敌人生命归零触发真实胜利结算。
	var enemies: Array = bm.get("entity_manager").call("get_enemy_entities")
	if not enemies.is_empty():
		var enemy_ent: Variant = enemies[0]
		var lethal: float = -(float(enemy_ent.get("attribute_set").get_value("hp")) + float(enemy_ent.get("attribute_set").get_value("shield")) + 50.0)
		var combat_script: GDScript = load("res://ExpeditionSystem/Scripts/CombatAction.gd") as GDScript
		enemy_ent.call("apply_attribute_impact", combat_script.AttributeImpact.new("hp", lethal))
	var ended: bool = await _wait_until(func() -> bool:
		return is_instance_valid(em) and bool(em.get("_result_pending")) and int(bm.get("battle_result")) != 0
	, 900)
	_check(ended, "敌方生命归零触发权威胜利与结算状态")
	if ended:
		((em.get("result_ui") as Node).get("confirm_button") as Button).pressed.emit()
	var resumed: bool = await _wait_until(func() -> bool:
		if not is_instance_valid(em) or not is_instance_valid(exp):
			return false
		return not bool(em.get("_result_pending")) and int(world.get("current_state")) == 1 and not bool(bm.get("is_battle_active"))
	, 1200)
	_check(resumed, "确认胜利后恢复 EXPLORE 探索状态")
	_check(pv.current_mode == "explore" and hands.visible and (hands.get("_motion") as Node2D).visible and not (hands.get("_right") as Node2D).visible,
		"战斗胜利返回探索后恢复左手并隐藏右手剑")
