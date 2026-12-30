## 在透明物体之后、二维界面之前合成漫画画面。
## 主线程只提交参数快照，渲染线程独立持有计算管线。
extends CompositorEffect

const SOURCE := "res://Arts/Shader/Toon/ComicPost.glsl"
var _lock := Mutex.new()
var _params := PackedFloat32Array()
var _rd: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _sampler := RID()
var _failed := false

# 依赖 Forward+ 的深度、法线和已解析颜色。
func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_normal_roughness = true
	access_resolved_color = true
	access_resolved_depth = true

# 对齐八组 vec4，投影参数由当前视图补入。
func configure(values: Dictionary) -> void:
	var ink: Color = values.post_ink.srgb_to_linear()
	var dark: Color = values.post_dark.srgb_to_linear()
	var mid: Color = values.post_mid.srgb_to_linear()
	var light: Color = values.post_light.srgb_to_linear()
	var snapshot := PackedFloat32Array([
		ink.r, ink.g, ink.b, values.post_opacity if values.post_outline else 0.0,
		values.post_width, values.post_depth, values.post_normal, values.post_luma,
		values.post_distance, values.post_wobble, 0.0, 0.0,
		values.post_steps, values.post_mix if values.post_bands else 0.0, values.post_soft, values.post_rgb,
		values.post_black, values.post_white, values.post_amount if values.post_grade else 0.0, values.post_saturation,
		dark.r, dark.g, dark.b, values.post_exposure,
		light.r, light.g, light.b, values.post_contrast,
		mid.r, mid.g, mid.b, values.post_balance,
	])
	_lock.lock()
	_params = snapshot
	_lock.unlock()
	enabled = snapshot[3] > 0 or snapshot[13] > 0 or snapshot[18] > 0

# 只在首次渲染加载，源码工作区允许编辑器尚未完成导入。
func _prepare() -> bool:
	_rd = RenderingServer.get_rendering_device()
	if not _rd:
		return false
	var spirv: RDShaderSPIRV
	if FileAccess.file_exists(SOURCE):
		var source := RDShaderSource.new()
		source.source_compute = FileAccess.get_file_as_string(SOURCE).replace("#[compute]", "")
		spirv = _rd.shader_compile_spirv_from_source(source)
	elif ResourceLoader.exists(SOURCE):
		var file := load(SOURCE) as RDShaderFile
		if file:
			spirv = file.get_spirv()
	if not spirv or not spirv.compile_error_compute.is_empty():
		push_error("[ComicPostEffect] " + (spirv.compile_error_compute if spirv else "缺少计算着色器"))
		return false
	_shader = _rd.shader_create_from_spirv(spirv)
	if not _shader.is_valid():
		return false
	_pipeline = _rd.compute_pipeline_create(_shader)
	_sampler = _rd.sampler_create(RDSamplerState.new())
	return _pipeline.is_valid() and _sampler.is_valid()

# 颜色输出是可写图像，其余绑定都只读。
func _binding(slot: int, texture: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.binding = slot
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE if slot == 0 else RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	if slot != 0:
		uniform.add_id(_sampler)
	uniform.add_id(texture)
	return uniform

# 每个视口自带等尺寸副本，避免相邻像素读到同一帧已写入的颜色。
func _render_callback(kind: int, data: RenderData) -> void:
	if _failed or kind != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT:
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers:
		return
	var size := buffers.get_internal_size()
	if size.x < 1 or size.y < 1:
		return
	if (not _pipeline.is_valid() and not _prepare()) or not buffers.has_texture(&"forward_clustered", &"normal_roughness"):
		_failed = true
		push_warning("[ComicPostEffect] 漫画后处理不可用，保留原画面")
		return
	_lock.lock()
	var params := _params.duplicate()
	_lock.unlock()
	var projection := data.get_render_scene_data().get_cam_projection()
	params[10] = projection.z.z
	params[11] = projection.w.z
	var bytes := params.to_byte_array()
	# 场景颜色不支持 texture_copy，先由同一管线执行一次逐像素复制。
	params[4] = -1.0
	var copy_bytes := params.to_byte_array()
	if not buffers.has_texture(&"comic_post", &"snapshot"):
		var usage := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		buffers.create_texture(&"comic_post", &"snapshot", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, usage, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, false, false)
	var copy := buffers.get_texture(&"comic_post", &"snapshot")
	for view: int in buffers.get_view_count():
		var color := buffers.get_color_layer(view)
		var normals := buffers.get_texture_slice(&"forward_clustered", &"normal_roughness", view, 0, 1, 1)
		var depth := buffers.get_depth_layer(view)
		if not copy.is_valid() or not depth.is_valid() or not normals.is_valid():
			_failed = true
			push_warning("[ComicPostEffect] 视口附件不可用，保留原画面")
			return
		var inputs: Array[RDUniform] = [_binding(0, copy), _binding(1, color), _binding(2, depth), _binding(3, normals)]
		var outputs: Array[RDUniform] = [_binding(0, color), _binding(1, copy), inputs[2], inputs[3]]
		var first := UniformSetCacheRD.get_cache(_shader, 0, inputs)
		var second := UniformSetCacheRD.get_cache(_shader, 0, outputs)
		if not first.is_valid() or not second.is_valid():
			_failed = true
			push_warning("[ComicPostEffect] 绑定失败，保留原画面")
			return
		var list := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(list, _pipeline)
		_rd.compute_list_bind_uniform_set(list, first, 0)
		_rd.compute_list_set_push_constant(list, copy_bytes, copy_bytes.size())
		_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
		_rd.compute_list_add_barrier(list)
		_rd.compute_list_bind_uniform_set(list, second, 0)
		_rd.compute_list_set_push_constant(list, bytes, bytes.size())
		_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
		_rd.compute_list_end()

# 管线随着色器释放，视口负责回收其临时颜色附件。
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_rd):
		if _shader.is_valid():
			_rd.free_rid(_shader)
		if _sampler.is_valid():
			_rd.free_rid(_sampler)
