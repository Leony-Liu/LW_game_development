## 定义 M01 支持的 1～4 格房间基础拼块及其去重旋转朝向集合。
## 提供规范化、旋转、镜像、连通与目录成员判定，纯静态无场景依赖。
extends RefCounted

const STEPS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]

static var _cache_ready := false
static var _orientations_by_size: Dictionary = {}
static var _keys_by_size: Dictionary = {}


# 返回各基础拼块名称到基准格数组的字典（键与模板互不共享可变状态）。
static func get_base_templates() -> Dictionary:
	var raw := {
		"MONO": [Vector2i(0, 0)],
		"DOMINO": [Vector2i(0, 0), Vector2i(1, 0)],
		"I3": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)],
		"L3": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1)],
		"I": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)],
		"O": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)],
		"T": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1)],
		"L": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 2)],
		"J": [Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2), Vector2i(0, 2)],
		"S": [Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1)],
		"Z": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1)],
	}
	var result := {}
	for name: String in raw:
		var typed: Array[Vector2i] = []
		typed.assign(raw[name])
		result[name] = typed
	return result


# 将格集平移到非负最小角并按 (y, x) 排序，返回新数组。
static func normalize_cells(cells: Array[Vector2i]) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if cells.is_empty():
		return result
	var min_x: int = cells[0].x
	var min_y: int = cells[0].y
	for c in cells:
		min_x = mini(min_x, c.x)
		min_y = mini(min_y, c.y)
	for c in cells:
		result.append(Vector2i(c.x - min_x, c.y - min_y))
	result.sort_custom(_sort_cell)
	return result


# 顺时针旋转 90° 并规范化，返回新数组。
static func rotate_cells_90(cells: Array[Vector2i]) -> Array[Vector2i]:
	var rotated: Array[Vector2i] = []
	for c in cells:
		rotated.append(Vector2i(-c.y, c.x))
	return normalize_cells(rotated)


# 水平镜像并规范化，返回新数组。
static func mirror_cells(cells: Array[Vector2i]) -> Array[Vector2i]:
	var mirrored: Array[Vector2i] = []
	for c in cells:
		mirrored.append(Vector2i(-c.x, c.y))
	return normalize_cells(mirrored)


# 生成规范化排序后的稳定字符串键，用于去重与成员查找。
static func cells_key(cells: Array[Vector2i]) -> String:
	var norm := normalize_cells(cells)
	var parts := PackedStringArray()
	for c in norm:
		parts.append("%d,%d" % [c.x, c.y])
	return "|".join(parts)


# 检查格集非空、无重复坐标且四邻边连通（不允许仅对角连接）。
static func are_edge_connected(cells: Array[Vector2i]) -> bool:
	if cells.is_empty():
		return false
	var cell_set := {}
	for c in cells:
		if cell_set.has(c):
			return false
		cell_set[c] = true
	var visited := {cells[0]: true}
	var queue: Array[Vector2i] = [cells[0]]
	var head := 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for step in STEPS:
			var next: Vector2i = cur + step
			if cell_set.has(next) and not visited.has(next):
				visited[next] = true
				queue.append(next)
	return visited.size() == cells.size()


# 判断格集是否属于目录中该尺寸的合法去重旋转朝向。
static func is_supported_shape(cells: Array[Vector2i]) -> bool:
	var size := cells.size()
	if size < 1 or size > 4:
		return false
	_ensure_cache()
	return _keys_by_size[size].has(cells_key(cells))


# 返回指定尺寸的独立去重朝向数组副本，按稳定键排序。
static func get_orientations_for_size(size: int) -> Array:
	_ensure_cache()
	var result: Array = []
	if not _orientations_by_size.has(size):
		return result
	for orientation: Array[Vector2i] in _orientations_by_size[size]:
		result.append(orientation.duplicate())
	return result


# 排序比较函数：先 y 后 x 升序。
static func _sort_cell(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y if a.y != b.y else a.x < b.x


# 惰性构建各尺寸旋转去重朝向缓存（L/J、S/Z 为独立基形，四旋转轨道天然不交）。
static func _ensure_cache() -> void:
	if _cache_ready:
		return
	var bases := get_base_templates()
	var per_size: Dictionary = {1: {}, 2: {}, 3: {}, 4: {}}
	for name: String in bases:
		var current: Array[Vector2i] = bases[name]
		for _rot in 4:
			var norm := normalize_cells(current)
			var size := norm.size()
			per_size[size][cells_key(norm)] = norm
			current = rotate_cells_90(norm)
	for size in [1, 2, 3, 4]:
		var keys: Array = per_size[size].keys()
		keys.sort()
		var list: Array = []
		var key_set := {}
		for key: String in keys:
			list.append(per_size[size][key])
			key_set[key] = true
		_orientations_by_size[size] = list
		_keys_by_size[size] = key_set
	_cache_ready = true
