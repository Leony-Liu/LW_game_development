## 全局只读的官方静态内容目录，不持有玩家数据。
## 启动时同步校验，成功后一次性发布整包。
extends Node

const Loader = preload("res://Scripts/Content/ContentLoader.gd")
const MaterialDef = preload("res://Scripts/Content/MaterialDefinition.gd")
const LootDef = preload("res://Scripts/Content/LootDefinition.gd")

var _initialization_succeeded := false
var _materials: Dictionary[StringName, MaterialDef] = {}
var _loot: Dictionary[StringName, LootDef] = {}

# 在玩家数据服务前准备定义。
func _ready() -> void:
	_initialize_core()

# 仅允许加载官方目录，失败时保留不可用状态。
func _initialize_core() -> void:
	if _initialization_succeeded:
		return
	var result := Loader.new().load_pack("res://Content/Core", "core")
	for warning in result.warnings:
		push_warning("[ContentLoader] " + warning)
	if not result.succeeded:
		for message in result.errors:
			push_error("[ContentLoader] " + message)
		return
	_publish_catalog(result)

# 所有定义就绪后才公开成功状态。
func _publish_catalog(result: Loader.LoadResult) -> void:
	_materials = result.materials
	_loot = result.loot
	_initialization_succeeded = true
	print("[ContentCatalog] Loaded %d materials and %d loot definitions" % [_materials.size(), _loot.size()])

# 查询是否成功加载。
func is_initialized() -> bool:
	return _initialization_succeeded

# 判断材料定义是否存在。
func has_material(id: StringName) -> bool:
	return _materials.has(id)

# 判断战利品定义是否存在。
func has_loot(id: StringName) -> bool:
	return _loot.has(id)

# 查询只读材料，未知 ID 返回空引用。
func get_material(id: StringName) -> MaterialDef:
	return _materials.get(id)

# 查询只读战利品，未知 ID 返回空引用。
func get_loot(id: StringName) -> LootDef:
	return _loot.get(id)

# 按配置顺序排序，同序时按完整 ID 排序。
func get_material_ids() -> Array[StringName]:
	var ids := _materials.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var first := _materials[a].get_sort_order()
		var second := _materials[b].get_sort_order()
		return String(a) < String(b) if first == second else first < second
	)
	return ids

# 保留 CSV 的展示顺序，返回独立数组。
func get_loot_ids() -> Array[StringName]:
	return _loot.keys()

# 未知战利品返回空表，调用方不能修改原产出。
func get_loot_yields(id: StringName) -> Dictionary[StringName, int]:
	var item := get_loot(id)
	if item == null:
		return {}
	return item.get_yields()
