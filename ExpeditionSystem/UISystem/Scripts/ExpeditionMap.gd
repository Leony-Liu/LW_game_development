@tool
## 只绘制 World 快照提供的已发现房间合并外轮廓与格级标记。
## 编辑器样例与运行时快照分离；从不读取或持有 World 节点引用。
extends Control

const MapContracts = preload("res://ExpeditionSystem/Scripts/WorldMapContracts.gd")

@export_group("Map Colors")
@export var explored_room_color: Color = Color.WHITE:
	set(value):
		explored_room_color = value
		queue_redraw()
@export var player_marker_color: Color = Color.GREEN:
	set(value):
		player_marker_color = value
		queue_redraw()
@export var initial_room_marker_color: Color = Color.GOLD:
	set(value):
		initial_room_marker_color = value
		queue_redraw()

@export_group("Map Layout")
@export_range(16.0, 160.0, 1.0) var preferred_room_size: float = 72.0:
	set(value):
		preferred_room_size = value
		queue_redraw()
## 合并多格轮廓要求相邻格连续平铺；保留导出兼容，默认 0 不在同房内部制造缝隙。
@export_range(0.0, 80.0, 1.0) var room_gap: float = 0.0:
	set(value):
		room_gap = value
		queue_redraw()
@export_range(0.0, 160.0, 1.0) var map_padding: float = 48.0:
	set(value):
		map_padding = value
		queue_redraw()
@export_range(1.0, 6.0, 0.5) var outline_width: float = 2.0:
	set(value):
		outline_width = value
		queue_redraw()

var _snapshot: MapContracts.ExpeditionMapSnapshot = null


# 编辑器中保留可见预览，游戏中由 ExpeditionManager 显式打开。
func _ready() -> void:
	resized.connect(queue_redraw)
	if not Engine.is_editor_hint():
		hide()


# 接收独立展示快照并触发重绘（null 清空画布）。
func display_map(snapshot: MapContracts.ExpeditionMapSnapshot) -> void:
	_snapshot = snapshot
	queue_redraw()


# 绘制已发现房间外轮廓闭环、初始金菱形与实际占用格绿点（菱形先画、圆后画）。
func _draw() -> void:
	if Engine.is_editor_hint():
		_draw_snapshot(_make_editor_preview_snapshot())
		return
	_draw_snapshot(_snapshot)


# 按快照数据绘制全部轮廓与标记，不读取任何运行时节点。
func _draw_snapshot(snap: MapContracts.ExpeditionMapSnapshot) -> void:
	if snap == null or snap.rooms.is_empty():
		return
	var all_cells: Array[Vector2i] = []
	for room_value: Variant in snap.rooms:
		if room_value is MapContracts.MapRoomSnapshot:
			var room_snap: MapContracts.MapRoomSnapshot = room_value
			for c in room_snap.cells:
				all_cells.append(c)
	if all_cells.is_empty():
		return
	var layout := _get_map_layout(all_cells)
	if layout.is_empty():
		return
	var grid_center: Vector2 = layout["grid_center"]
	var pitch: float = layout["pitch"]
	var origin_screen := size * 0.5

	for room_value: Variant in snap.rooms:
		if not (room_value is MapContracts.MapRoomSnapshot):
			continue
		var room_snap: MapContracts.MapRoomSnapshot = room_value
		var loops: Array = _build_outline_loops_cells(room_snap.cells)
		for loop_raw: Variant in loops:
			var loop: PackedVector2Array = loop_raw
			if loop.size() < 2:
				continue
			var screen_pts := PackedVector2Array()
			for pt in loop:
				screen_pts.append(origin_screen + (pt - grid_center) * pitch)
			draw_polyline(screen_pts, explored_room_color, outline_width, true)

	if snap.has_initial:
		var initial_center := origin_screen + (Vector2(snap.initial_cell) - grid_center) * pitch
		var radius := pitch * 0.22
		draw_colored_polygon(PackedVector2Array([
			initial_center + Vector2(0.0, -radius),
			initial_center + Vector2(radius, 0.0),
			initial_center + Vector2(0.0, radius),
			initial_center + Vector2(-radius, 0.0),
		]), initial_room_marker_color)

	if snap.has_player_cell:
		var player_center := origin_screen + (Vector2(snap.player_cell) - grid_center) * pitch
		draw_circle(player_center, pitch * 0.12, player_marker_color, true, -1.0, true)


# 根据已发现格坐标求合并外接范围、连续平铺像素间距和居中点（格单位坐标系）。
func _get_map_layout(cells: Array[Vector2i]) -> Dictionary:
	if cells.is_empty() or size.x <= 0.0 or size.y <= 0.0:
		return {}
	var available := size - Vector2.ONE * (map_padding * 2.0 + outline_width)
	if available.x <= 0.0 or available.y <= 0.0:
		return {}
	var minimum := Vector2(cells[0])
	var maximum := minimum
	for c in cells:
		minimum = minimum.min(Vector2(c))
		maximum = maximum.max(Vector2(c))
	var span := maximum - minimum + Vector2.ONE
	var fit_pitch := minf(available.x / maxf(span.x, 1.0), available.y / maxf(span.y, 1.0))
	var pitch := minf(preferred_room_size, fit_pitch)
	if pitch <= 0.0 or not is_finite(pitch):
		return {}
	return {
		"grid_center": (minimum + maximum) * 0.5,
		"pitch": pitch,
	}


# 从单房格集合提取仅位于外边界（一侧在本房、一侧不在本房）的闭合轮廓环，单位是格坐标。
# 返回 Array[PackedVector2Array]，每个环末尾闭合回起点；绝不输出同房内部边或跨房连线。
func _build_outline_loops_cells(cells: Array[Vector2i]) -> Array:
	var result: Array = []
	if cells.is_empty():
		return result
	var cell_set := {}
	for c in cells:
		cell_set[c] = true

	var adj := {}
	for c in cells:
		var x := c.x
		var y := c.y
		var tl := Vector2i(2 * x - 1, 2 * y - 1)
		var tr := Vector2i(2 * x + 1, 2 * y - 1)
		var br := Vector2i(2 * x + 1, 2 * y + 1)
		var bl := Vector2i(2 * x - 1, 2 * y + 1)
		if not cell_set.has(c + Vector2i(0, -1)):
			_add_corner_edge(adj, tl, tr)
		if not cell_set.has(c + Vector2i(1, 0)):
			_add_corner_edge(adj, tr, br)
		if not cell_set.has(c + Vector2i(0, 1)):
			_add_corner_edge(adj, br, bl)
		if not cell_set.has(c + Vector2i(-1, 0)):
			_add_corner_edge(adj, bl, tl)

	var visited_segments := {}
	var corners: Array = adj.keys()
	corners.sort_custom(_sort_corner)
	for start_corner: Vector2i in corners:
		var neighbors: Array = adj[start_corner]
		for nb_value: Variant in neighbors:
			var nb: Vector2i = nb_value
			var seg_key := _segment_key(start_corner, nb)
			if visited_segments.has(seg_key):
				continue
			var poly := PackedVector2Array()
			var prev := start_corner
			var cur := nb
			visited_segments[seg_key] = true
			poly.append(_half_corner_to_cell_units(start_corner))
			poly.append(_half_corner_to_cell_units(cur))
			var guard := 0
			var max_guard := corners.size() + 4
			while cur != start_corner and guard < max_guard:
				guard += 1
				var next_candidates: Array = adj.get(cur, [])
				var next_corner := Vector2i(-2147483648, -2147483648)
				for cand_value: Variant in next_candidates:
					var cand: Vector2i = cand_value
					var k := _segment_key(cur, cand)
					if cand != prev and not visited_segments.has(k):
						next_corner = cand
						break
				if next_corner.x == -2147483648:
					# 允许沿最后一条未访问边闭合回起点
					for cand_value: Variant in next_candidates:
						var cand2: Vector2i = cand_value
						if cand2 == start_corner and not visited_segments.has(_segment_key(cur, cand2)):
							next_corner = cand2
							break
				if next_corner.x == -2147483648:
					break
				visited_segments[_segment_key(cur, next_corner)] = true
				prev = cur
				cur = next_corner
				poly.append(_half_corner_to_cell_units(cur))
			if poly.size() >= 4 and poly[poly.size() - 1] != poly[0]:
				poly.append(poly[0])
			if poly.size() >= 4:
				result.append(poly)
	return result


# 编辑器预览使用独立 L 形多格 + 相邻独立小格样例，不触碰运行时快照字段。
func _make_editor_preview_snapshot() -> MapContracts.ExpeditionMapSnapshot:
	var room_a: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]
	var room_b: Array[Vector2i] = [Vector2i(2, 0)]
	var list := [
		MapContracts.MapRoomSnapshot.new(0, room_a, Vector2i.ZERO, true),
		MapContracts.MapRoomSnapshot.new(1, room_b, Vector2i(2, 0), false),
	]
	return MapContracts.ExpeditionMapSnapshot.new(list, Vector2i(1, 0), true, Vector2i.ZERO, true, 15.2)


# 在角点邻接表中双向登记一条外边界线段端点。
static func _add_corner_edge(adj: Dictionary, a: Vector2i, b: Vector2i) -> void:
	if not adj.has(a):
		adj[a] = []
	if not adj.has(b):
		adj[b] = []
	if not (adj[a] as Array).has(b):
		(adj[a] as Array).append(b)
	if not (adj[b] as Array).has(a):
		(adj[b] as Array).append(a)


# 无向线段稳定键。
static func _segment_key(a: Vector2i, b: Vector2i) -> Vector4i:
	if _sort_corner(a, b):
		return Vector4i(a.x, a.y, b.x, b.y)
	return Vector4i(b.x, b.y, a.x, a.y)


# 角点排序比较。
static func _sort_corner(a: Vector2i, b: Vector2i) -> bool:
	return a.x < b.x if a.x != b.x else a.y < b.y


# 半格整数坐标换算为以格为单位的 Vector2（0.5 的倍数二进制精确）。
static func _half_corner_to_cell_units(corner: Vector2i) -> Vector2:
	return Vector2(float(corner.x) * 0.5, float(corner.y) * 0.5)
