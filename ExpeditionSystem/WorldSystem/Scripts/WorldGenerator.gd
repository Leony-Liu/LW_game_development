## 生成带双重规模预算的多格逻辑房、保证全图连通的随机门连接与按格敌人实例配置。
## 全部随机决策使用本地 RandomNumberGenerator；配置不可满足时明确失败且不返回半张地图。
class_name WorldGenerator
extends Node

const Grid = preload("res://ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd")
const Shapes = preload("res://ExpeditionSystem/WorldSystem/Scripts/RoomShapeCatalog.gd")
const Contracts = preload("res://ExpeditionSystem/Scripts/WorldMapContracts.gd")
const EnemyInstanceData = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/EnemyInstanceData.gd")

const ROOM_SIZE: float = Grid.CELL_SIZE
const PLACEMENT_SAMPLE_TRIES: int = 32

# 兼容旧外部引用的方向步向量（内部计算统一走 Grid.dir_step）
const CELL_STEPS: Dictionary = {
	RoomData.Direction.EAST: Vector2.RIGHT,
	RoomData.Direction.WEST: Vector2.LEFT,
	RoomData.Direction.SOUTH: Vector2.DOWN,
	RoomData.Direction.NORTH: Vector2.UP
}

const _DIRS: Array[int] = [1, 2, 3, 4]
const _CARDINAL_STEPS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]


# 按蓝图生成随机地图数据；seed_value 非 0 时固定种子，为 0 时随机化并把实际种子写入结果。
func generate(blueprint: MapBlueprint, seed_value: int = 0) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	return _generate_internal(blueprint, rng, [])


# 按显式房间放置规格生成固定布局地图；门连接与边状态与随机图共用同一尾管线。
func generate_from_layout(blueprint: MapBlueprint, placements: Array, seed_value: int = 0) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	return _generate_internal(blueprint, rng, placements)


# 生成纯数据 mapdata 字典：成功 ok=true，任何失败返回空 rooms/doors 与具体 error。
func _generate_internal(blueprint: MapBlueprint, rng: RandomNumberGenerator, placements: Array) -> Dictionary:
	if blueprint == null:
		return _failure("传入的 MapBlueprint 为空。", rng)
	var cfg_err := blueprint.validate_config()
	if cfg_err != "":
		return _failure("地图配置无效：" + cfg_err, rng)
	var pool_err := _validate_enemy_sources(blueprint)
	if pool_err != "":
		return _failure(pool_err, rng)

	var check_budgets := placements.is_empty()
	var rooms: Array[RoomData] = []
	var plan_res: Dictionary = {}
	var ordered_specs: Array = []
	var forced_roles: Dictionary = {}

	if check_budgets:
		var count_range := _resolve_room_count_range(blueprint)
		# 强制单格预算：初始房 + 工作台安全房 + 医疗安全房 + Boss 单格配额
		var forced_total := 3 + blueprint.boss_count
		var budget := _pick_target_budget(blueprint, rng, count_range.x, count_range.y, forced_total)
		if not bool(budget.get("ok", false)):
			return _failure(str(budget.get("error", "预算无解。")), rng)
		var target_r: int = int(budget["room_count"])
		var target_c: int = int(budget["total_cells"])
		forced_roles = _select_forced_single_roles(target_r, blueprint.boss_count, rng)
		if forced_roles.size() != forced_total:
			return _failure("内部强制单格槽数量不一致。", rng)
		var placed := _place_rooms(blueprint, target_r, target_c, forced_roles, rng)
		if not bool(placed.get("ok", false)):
			return _failure(str(placed.get("error", "房间放置失败。")), rng)
		rooms = placed["rooms"]
	else:
		var fixed := _build_fixed_layout_rooms(placements)
		if not bool(fixed.get("ok", false)):
			return _failure(str(fixed.get("error", "固定布局无效。")), rng)
		rooms = fixed["rooms"]
		ordered_specs = fixed["ordered_specs"]

	var rooms_by_id: Dictionary = {}
	var owner_by_cell: Dictionary = {}
	for rd in rooms:
		rooms_by_id[rd.room_id] = rd
		for c in rd.get_occupied_cells():
			owner_by_cell[c] = rd.room_id

	var topo := _build_doors_and_edges(rooms, owner_by_cell, blueprint, rng)
	if not bool(topo.get("ok", false)):
		return _failure(str(topo.get("error", "门连接生成失败。")), rng)

	if check_budgets:
		var w_slot_id := _role_index_by_name(forced_roles, "workbench")
		var m_slot_id := _role_index_by_name(forced_roles, "medical")
		if w_slot_id <= 0 or m_slot_id <= 0 or w_slot_id == m_slot_id:
			return _failure("内部工作台或医疗安全单格预留槽无效。", rng)
		plan_res = _plan_random_enemies(blueprint, rooms, w_slot_id, m_slot_id, topo["adjacency"], rng)
	else:
		plan_res = _plan_fixed_enemies(blueprint, rooms, ordered_specs, rng)

	if not bool(plan_res.get("ok", false)):
		return _failure(str(plan_res.get("error", "敌人或房型分配失败。")), rng)
	var commit_err := _commit_enemy_plan(rooms_by_id, plan_res["planned"])
	if commit_err != "":
		return _failure(commit_err, rng)

	var rooms_dict := {}
	for rd in rooms:
		rooms_dict[rd.room_id] = rd
	var mapdata := {
		"ok": true,
		"error": "",
		"seed": int(rng.seed),
		"rooms": rooms_dict,
		"doors": topo["doors"],
	}
	var verr := validate_map_data(mapdata, blueprint, check_budgets)
	if verr != "":
		return _failure("生成结果未通过完整校验：" + verr, rng)
	return mapdata


# 构造失败结果：rooms 与 doors 恒为空字典并 push_error 报告具体原因。
func _failure(reason: String, rng: RandomNumberGenerator) -> Dictionary:
	push_error("[WorldGenerator] 地图生成失败：" + reason)
	return {
		"ok": false,
		"error": reason,
		"seed": int(rng.seed) if rng != null else 0,
		"rooms": {},
		"doors": {},
	}


# 解析蓝图逻辑房数的最小/最大范围（新双预算或旧 base/variance）。
func _resolve_room_count_range(bp: MapBlueprint) -> Vector2i:
	if bp.use_legacy_room_count:
		var lo := int(round(bp.base_room_count * (1.0 - bp.count_variance)))
		var hi := int(round(bp.base_room_count * (1.0 + bp.count_variance)))
		return Vector2i(maxi(1, lo), maxi(1, hi))
	return Vector2i(bp.min_room_count, bp.max_room_count)


# 返回权重大于 0 的房型尺寸升序数组。
func _allowed_sizes(bp: MapBlueprint) -> Array[int]:
	var result: Array[int] = []
	if bp.single_cell_ratio > 0.0:
		result.append(1)
	if bp.double_cell_ratio > 0.0:
		result.append(2)
	if bp.triple_cell_ratio > 0.0:
		result.append(3)
	if bp.quad_cell_ratio > 0.0:
		result.append(4)
	return result


# 返回指定房型尺寸的比例权重。
func _size_weight(bp: MapBlueprint, size: int) -> float:
	match size:
		1:
			return bp.single_cell_ratio
		2:
			return bp.double_cell_ratio
		3:
			return bp.triple_cell_ratio
		4:
			return bp.quad_cell_ratio
	return 0.0


# 返回允许尺寸的加权平均格数。
func _weighted_avg_size(bp: MapBlueprint) -> float:
	var sum_w := 0.0
	var sum_ws := 0.0
	for s in [1, 2, 3, 4]:
		var w := _size_weight(bp, s)
		sum_w += w
		sum_ws += w * float(s)
	return sum_ws / maxf(sum_w, 0.0001)


# 计算指定总房数 r 在强制单格数与可用尺寸下与蓝图格预算交集后的 [最低总格, 最高总格]。
func _composition_bounds(r: int, forced_total: int, min_s: int, max_s: int, bp: MapBlueprint) -> Vector2i:
	var flex := maxi(0, r - forced_total)
	var min_comp := forced_total + flex * min_s
	var max_comp := forced_total + flex * max_s
	var low_c := maxi(min_comp, r)
	if bp.min_total_cells >= 0:
		low_c = maxi(low_c, bp.min_total_cells)
	var high_c := max_comp
	if bp.max_total_cells >= 0:
		high_c = mini(high_c, bp.max_total_cells)
	return Vector2i(low_c, high_c)


# 预选可行逻辑房数 R 与可达目标总格数 C_target；纯区间求交无重试。
func _pick_target_budget(bp: MapBlueprint, rng: RandomNumberGenerator, min_r: int, max_r: int, forced_total: int) -> Dictionary:
	var allowed := _allowed_sizes(bp)
	if allowed.is_empty():
		return {"ok": false, "error": "没有任何房型比例权重为正。"}
	var s_min: int = allowed[0]
	var s_max: int = allowed[allowed.size() - 1]
	var avg := _weighted_avg_size(bp)
	var feasible_r: Array[int] = []
	var bounds_by_r := {}
	for r in range(min_r, max_r + 1):
		var room_count := int(r)
		if room_count < forced_total:
			continue
		var b := _composition_bounds(room_count, forced_total, s_min, s_max, bp)
		if b.x <= b.y:
			feasible_r.append(room_count)
			bounds_by_r[room_count] = b
	if feasible_r.is_empty():
		return {
			"ok": false,
			"error": "逻辑房数预算、总占格预算与房型比例尺寸范围无可行交集（强制单格数=%d，允许尺寸=%s）。" % [forced_total, str(allowed)],
		}
	var r_target: int = feasible_r[rng.randi_range(0, feasible_r.size() - 1)]
	var b: Vector2i = bounds_by_r[r_target]
	var c_target := clampi(roundi(float(r_target) * avg) + rng.randi_range(-2, 2), b.x, b.y)
	return {"ok": true, "room_count": r_target, "total_cells": c_target, "error": ""}


# 为非初始房随机挑选互不重叠的工作台、医疗安全单格槽与 boss_count 个预留单格槽，并附第 0 房初始槽。
func _select_forced_single_roles(target_r: int, boss_count: int, rng: RandomNumberGenerator) -> Dictionary:
	var candidates: Array[int] = []
	for i in range(1, target_r):
		candidates.append(i)
	_shuffle_ints(candidates, rng)
	var result := {0: "initial"}
	var pool_needed := 2 + boss_count
	for i in mini(pool_needed, candidates.size()):
		var role := "workbench"
		if i == 1:
			role = "medical"
		elif i >= 2:
			role = "reserve_single"
		result[int(candidates[i])] = role
	return result


# 按精确预算放置 target_r 个互不重叠且边相连的逻辑房间（初始房固定格 (0,0)）。
func _place_rooms(bp: MapBlueprint, target_r: int, target_c: int, forced_roles: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var allowed := _allowed_sizes(bp)
	var s_min: int = allowed[0]
	var s_max: int = allowed[allowed.size() - 1]
	var rooms: Array[RoomData] = []
	var occupied_owner := {}
	var frontier_cells := {}
	var prev_cells: Array[Vector2i] = []
	var placed_cells_total := 0

	for i in target_r:
		var is_forced := forced_roles.has(i)
		var s := 1
		if not is_forced:
			var rem_forced_after := 0
			for j in range(i + 1, target_r):
				if forced_roles.has(j):
					rem_forced_after += 1
			var rem_flex_after := (target_r - 1 - i) - rem_forced_after
			var candidates: Array[int] = []
			for size_candidate in allowed:
				var rem_c := target_c - placed_cells_total - size_candidate
				var min_need := rem_forced_after + rem_flex_after * s_min
				var max_need := rem_forced_after + rem_flex_after * s_max
				if rem_c >= min_need and rem_c <= max_need:
					candidates.append(size_candidate)
			if candidates.is_empty():
				return {"ok": false, "error": "第 %d 步剩余格预算无可行房型尺寸（理论区间已保证不发生，属内部异常）。" % i}
			s = _weighted_pick_size(bp, candidates, rng)

		var orients: Array = Shapes.get_orientations_for_size(s)
		var abs_cells: Array[Vector2i] = []
		if i == 0:
			abs_cells = [Vector2i.ZERO]
		else:
			abs_cells = _find_placement_for_size(orients, occupied_owner, frontier_cells, prev_cells, bp.corridor_bias, rng)
		if abs_cells.is_empty():
			return {"ok": false, "error": "房间尺寸 %d 在生成槽位 %d 未找到合法不重叠拼接位置。" % [s, i]}
		abs_cells.sort_custom(_sort_vec2i)
		var anchor: Vector2i = abs_cells[0]
		if i == 0:
			anchor = Vector2i.ZERO
		var rd := RoomData.new()
		var type_value := RoomData.RoomType.INITIAL if i == 0 else RoomData.RoomType.NORMAL
		if not rd.configure_identity(i, anchor, type_value, abs_cells):
			return {"ok": false, "error": "RoomData 身份初始化失败，槽位 %d。" % i}
		rooms.append(rd)
		_register_room_cells(abs_cells, i, occupied_owner, frontier_cells)
		prev_cells = abs_cells
		placed_cells_total += abs_cells.size()

	if placed_cells_total != target_c or rooms.size() != target_r:
		return {"ok": false, "error": "放置完成后房数或总格数与目标不一致（内部预算不变量破坏）。"}
	return {"ok": true, "error": "", "rooms": rooms}


# 按候选权重从预算可行的尺寸列表中抽取一个尺寸。
func _weighted_pick_size(bp: MapBlueprint, candidates: Array[int], rng: RandomNumberGenerator) -> int:
	var total_w := 0.0
	for s in candidates:
		total_w += _size_weight(bp, s)
	var roll := rng.randf() * total_w
	var acc := 0.0
	for s in candidates:
		acc += _size_weight(bp, s)
		if roll <= acc:
			return s
	return candidates[candidates.size() - 1]


# 随机尝试 frontier 锚点拼接；超过固定样本上限后使用确定性滑入兜底，保证有界成功。
func _find_placement_for_size(
	orients: Array,
	occupied_owner: Dictionary,
	frontier_cells: Dictionary,
	prev_cells: Array[Vector2i],
	corridor_bias: float,
	rng: RandomNumberGenerator
) -> Array[Vector2i]:
	var frontier_sorted: Array[Vector2i] = []
	for key: Vector2i in frontier_cells.keys():
		frontier_sorted.append(key)
	frontier_sorted.sort_custom(_sort_vec2i)

	var corridor_pool: Array[Vector2i] = []
	if corridor_bias > 0.0 and not prev_cells.is_empty():
		var prev_set := {}
		for pc in prev_cells:
			prev_set[pc] = true
		for fc in frontier_sorted:
			for step in _CARDINAL_STEPS:
				if prev_set.has(fc + step):
					corridor_pool.append(fc)
					break

	for _try_idx in PLACEMENT_SAMPLE_TRIES:
		var pool := corridor_pool if (rng.randf() < corridor_bias and not corridor_pool.is_empty()) else frontier_sorted
		if pool.is_empty() or orients.is_empty():
			break
		var orient: Array[Vector2i] = orients[rng.randi_range(0, orients.size() - 1)]
		var anchor_cell: Vector2i = pool[rng.randi_range(0, pool.size() - 1)]
		var local_anchor: Vector2i = orient[rng.randi_range(0, orient.size() - 1)]
		var origin := anchor_cell - local_anchor
		var candidate: Array[Vector2i] = []
		for c in orient:
			candidate.append(origin + c)
		if not _overlaps_occupied(candidate, occupied_owner):
			return candidate

	return _slide_in_fallback(orients, occupied_owner)


# 构造性兜底：把形状从包围盒外沿四向逐格滑向已占簇，首个接触位置必不相交且边相邻。
func _slide_in_fallback(orients: Array, occupied_owner: Dictionary) -> Array[Vector2i]:
	if occupied_owner.is_empty() or orients.is_empty():
		return []
	var keys: Array = occupied_owner.keys()
	var min_x: int = keys[0].x
	var max_x: int = keys[0].x
	var min_y: int = keys[0].y
	var max_y: int = keys[0].y
	for key: Vector2i in keys:
		min_x = mini(min_x, key.x)
		max_x = maxi(max_x, key.x)
		min_y = mini(min_y, key.y)
		max_y = maxi(max_y, key.y)
	var center_x := (min_x + max_x) / 2
	var center_y := (min_y + max_y) / 2
	var span_x := max_x - min_x + 1
	var span_y := max_y - min_y + 1
	var max_steps := maxi(span_x, span_y) + 16
	var move_steps: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var lateral_offsets: Array[int] = [0, -1, 1, -2, 2, -3, 3, -5, 5, -8, 8, -12, 12]

	for step in move_steps:
		for lat in lateral_offsets:
			for orient_raw: Array in orients:
				var orient: Array[Vector2i] = []
				orient.assign(orient_raw)
				var max_local_x := orient[0].x
				var min_local_x := orient[0].x
				var max_local_y := orient[0].y
				var min_local_y := orient[0].y
				for c in orient:
					max_local_x = maxi(max_local_x, c.x)
					min_local_x = mini(min_local_x, c.x)
					max_local_y = maxi(max_local_y, c.y)
					min_local_y = mini(min_local_y, c.y)
				var origin := Vector2i.ZERO
				if step.x > 0:
					origin = Vector2i(min_x - 3 - max_local_x, center_y - min_local_y + lat)
				elif step.x < 0:
					origin = Vector2i(max_x + 3 - min_local_x, center_y - min_local_y + lat)
				elif step.y > 0:
					origin = Vector2i(center_x - min_local_x + lat, min_y - 3 - max_local_y)
				else:
					origin = Vector2i(center_x - min_local_x + lat, max_y + 3 - min_local_y)

				var cursor := origin
				for _step_i in max_steps:
					var cells_now: Array[Vector2i] = []
					for c in orient:
						cells_now.append(cursor + c)
					if _overlaps_occupied(cells_now, occupied_owner):
						break
					if _touches_occupied(cells_now, occupied_owner):
						return cells_now
					cursor += step
	return []


# 判断候选格集中是否有任一坐标已被占用。
func _overlaps_occupied(cells: Array[Vector2i], occupied: Dictionary) -> bool:
	for c in cells:
		if occupied.has(c):
			return true
	return false


# 判断候选格集是否与已占格簇存在至少一条正交共边。
func _touches_occupied(cells: Array[Vector2i], occupied: Dictionary) -> bool:
	var own := {}
	for c in cells:
		own[c] = true
	for c in cells:
		for step in _CARDINAL_STEPS:
			var n: Vector2i = c + step
			if occupied.has(n) and not own.has(n):
				return true
	return false


# 将新房间格写入占用表并增量维护 frontier 空格集合。
func _register_room_cells(cells: Array[Vector2i], room_id: int, occupied: Dictionary, frontier: Dictionary) -> void:
	for c in cells:
		occupied[c] = room_id
		frontier.erase(c)
	for c in cells:
		for step in _CARDINAL_STEPS:
			var n: Vector2i = c + step
			if not occupied.has(n):
				frontier[n] = true


# 枚举所有不同逻辑房共享的候选格边，按无序房对分组。
func _build_boundary_groups(owner_by_cell: Dictionary) -> Dictionary:
	var groups := {}
	var cells: Array[Vector2i] = []
	for key: Vector2i in owner_by_cell.keys():
		cells.append(key)
	cells.sort_custom(_sort_vec2i)
	for c in cells:
		var room_a: int = int(owner_by_cell[c])
		for step in [Vector2i(1, 0), Vector2i(0, 1)]:
			var n: Vector2i = c + step
			if not owner_by_cell.has(n):
				continue
			var room_b: int = int(owner_by_cell[n])
			if room_a == room_b:
				continue
			var low_r := mini(room_a, room_b)
			var high_r := maxi(room_a, room_b)
			var pair_key := Vector2i(low_r, high_r)
			if not groups.has(pair_key):
				groups[pair_key] = []
			groups[pair_key].append({"cell_a": c, "cell_b": n, "room_low": low_r, "room_high": high_r})
	return groups


# 每个房对最多选一条边，先 Kruskal 生成树保底连通再按概率加额外连接，并推导每格四向边状态。
func _build_doors_and_edges(rooms: Array[RoomData], owner_by_cell: Dictionary, bp: MapBlueprint, rng: RandomNumberGenerator) -> Dictionary:
	var groups := _build_boundary_groups(owner_by_cell)
	var pair_keys: Array = groups.keys()
	pair_keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x if a.x != b.x else a.y < b.y)

	var candidates: Array = []
	for pk: Vector2i in pair_keys:
		var options: Array = groups[pk]
		var chosen: Dictionary = options[rng.randi_range(0, options.size() - 1)]
		candidates.append({"pair_key": pk, "cell_a": chosen["cell_a"], "cell_b": chosen["cell_b"]})
	_shuffle_dicts(candidates, rng)

	var parents := {}
	for rd in rooms:
		parents[rd.room_id] = rd.room_id
	var tree_links: Array = []
	var extra_links: Array = []
	for item: Dictionary in candidates:
		var pk: Vector2i = item["pair_key"]
		var ra := _dsu_find(parents, pk.x)
		var rb := _dsu_find(parents, pk.y)
		if ra != rb:
			parents[rb] = ra
			tree_links.append(item)
		else:
			extra_links.append(item)

	if tree_links.size() != maxi(0, rooms.size() - 1):
		return {"ok": false, "error": "候选房间邻接图未能生成覆盖全部逻辑房的生成树（内部异常）。"}

	extra_links.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: Vector2i = a["pair_key"]
		var pb: Vector2i = b["pair_key"]
		return pa.x < pb.x if pa.x != pb.x else pa.y < pb.y
	)
	var selected: Array = tree_links.duplicate()
	for item: Dictionary in extra_links:
		if rng.randf() < bp.extra_connection_chance:
			selected.append(item)
	selected.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: Vector2i = a["pair_key"]
		var pb: Vector2i = b["pair_key"]
		return pa.x < pb.x if pa.x != pb.x else pa.y < pb.y
	)

	var doors := {}
	var adjacency := {}
	for rd in rooms:
		adjacency[rd.room_id] = []
	for i in selected.size():
		var item: Dictionary = selected[i]
		var pk: Vector2i = item["pair_key"]
		var room_low: int = pk.x
		var room_high: int = pk.y
		var cell_low: Vector2i = item["cell_a"] if int(owner_by_cell.get(item["cell_a"], -1)) == room_low else item["cell_b"]
		var cell_high: Vector2i = item["cell_b"] if cell_low == item["cell_a"] else item["cell_a"]
		var world_pos := Grid.door_world_position(cell_low, cell_high)
		if doors.has(world_pos):
			return {"ok": false, "error": "门世界位置重复（内部异常）。"}
		var orientation := Grid.door_orientation(cell_low, cell_high)
		var link := Contracts.DoorLinkData.new(i, cell_low, cell_high, room_low, room_high, world_pos, orientation)
		if not link.is_valid():
			return {"ok": false, "error": "生成的 DoorLinkData 未通过自身校验。"}
		doors[world_pos] = link
		adjacency[room_low].append(room_high)
		adjacency[room_high].append(room_low)

	for room_id: int in adjacency.keys():
		(adjacency[room_id] as Array).sort()

	var edge_err := _derive_cell_edges(rooms, owner_by_cell, doors)
	if edge_err != "":
		return {"ok": false, "error": edge_err}
	return {"ok": true, "error": "", "doors": doors, "adjacency": adjacency}


# 根据占用归属和已选门写入每个逻辑房每一格的四向 EdgeType。
func _derive_cell_edges(rooms: Array[RoomData], owner_by_cell: Dictionary, doors: Dictionary) -> String:
	var door_edges := {}
	for value: Variant in doors.values():
		var link := value as Contracts.DoorLinkData
		if link == null:
			return "门字典中存在非 DoorLinkData 值。"
		door_edges[_cell_edge_key(link.cell_a, link.cell_b)] = true

	for rd in rooms:
		for cell in rd.get_occupied_cells():
			var states := {}
			for dir in _DIRS:
				var n := cell + Grid.dir_step(dir)
				var edge := int(RoomData.EdgeType.SOLID_WALL)
				if owner_by_cell.has(n) and int(owner_by_cell[n]) == rd.room_id:
					edge = int(RoomData.EdgeType.INTERNAL_OPEN)
				elif door_edges.has(_cell_edge_key(cell, n)):
					edge = int(RoomData.EdgeType.DOOR_WALL)
				states[dir] = edge
			if not rd.set_cell_edges(cell, states):
				return "写入格四向边状态失败。"
	return ""


# 在逻辑门图上做 BFS 深度、死胡同与跨分支打分，从单格非初始非工作台/医疗安全候选中选 Boss 房。
func _pick_boss_room_ids(rooms: Array[RoomData], adjacency: Dictionary, w_slot_room_id: int, m_slot_room_id: int, boss_count: int) -> Array[int]:
	var result: Array[int] = []
	if boss_count <= 0:
		return result
	var start_id := 0
	var depth_map := {start_id: 0}
	var branch_map := {start_id: start_id}
	var queue: Array[int] = [start_id]
	var head := 0
	while head < queue.size():
		var curr: int = queue[head]
		head += 1
		var curr_depth: int = int(depth_map[curr])
		var neighbors: Array = adjacency.get(curr, [])
		for nb_value: Variant in neighbors:
			var nb := int(nb_value)
			if not depth_map.has(nb):
				depth_map[nb] = curr_depth + 1
				branch_map[nb] = nb if curr == start_id else branch_map[curr]
				queue.append(nb)

	var candidates: Array = []
	for rd in rooms:
		if rd.room_id == start_id or rd.room_id == w_slot_room_id or rd.room_id == m_slot_room_id or rd.get_cell_count() != 1:
			continue
		if rd.room_type == RoomData.RoomType.INITIAL:
			continue
		var degree: int = (adjacency.get(rd.room_id, []) as Array).size()
		var is_dead_end := degree == 1
		var score: int = int(depth_map.get(rd.room_id, 0)) * 10 + (60 if is_dead_end else 0)
		candidates.append({
			"id": rd.room_id,
			"score": score,
			"branch": int(branch_map.get(rd.room_id, rd.room_id)),
		})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["score"]) != int(b["score"]):
			return int(a["score"]) > int(b["score"])
		return int(a["id"]) < int(b["id"])
	)

	var take_target := mini(boss_count, candidates.size())
	var used_branches := {}
	for item: Dictionary in candidates:
		if result.size() >= take_target:
			break
		if not used_branches.has(item["branch"]):
			result.append(int(item["id"]))
			used_branches[item["branch"]] = true
	if result.size() < take_target:
		for item: Dictionary in candidates:
			if result.size() >= take_target:
				break
			if not result.has(int(item["id"])):
				result.append(int(item["id"]))
	return result


# 随机布局的房型与按格敌人计划（返回未提交的 planned 列表，统一排序后提交实例 ID）；工作台与医疗安全房保持无敌。
func _plan_random_enemies(bp: MapBlueprint, rooms: Array[RoomData], w_slot_room_id: int, m_slot_room_id: int, adjacency: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var boss_ids := _pick_boss_room_ids(rooms, adjacency, w_slot_room_id, m_slot_room_id, bp.boss_count)
	if boss_ids.size() != bp.boss_count:
		return {"ok": false, "error": "单格 Boss 候选池不足，无法满足 boss_count=%d。" % bp.boss_count}
	var boss_set := {}
	for bid in boss_ids:
		boss_set[bid] = true
	var planned: Array = []
	for rd in rooms:
		if rd.room_id == 0:
			continue
		if rd.room_id == w_slot_room_id or rd.room_id == m_slot_room_id:
			rd.room_type = RoomData.RoomType.NORMAL
			continue
		if boss_set.has(rd.room_id):
			rd.room_type = RoomData.RoomType.NORMAL
			var boss_enemy := _fetch_enemy_id_by_level(2, rng)
			if boss_enemy <= 0:
				return {"ok": false, "error": "缺少 level=2 Boss 敌人模板。"}
			planned.append({"room_id": rd.room_id, "cell": rd.get_occupied_cells()[0], "enemy_id": boss_enemy})
			continue
		rd.room_type = _roll_room_type(bp.room_type_weights, rng)
		for cell in rd.get_occupied_cells():
			if rng.randf() >= bp.enemy_spawn_chance:
				continue
			var level := 1 if rng.randf() < bp.elite_chance else 0
			var enemy_id := _fetch_enemy_id_by_level(level, rng)
			if enemy_id <= 0:
				return {"ok": false, "error": "普通/精英抽取命中空等级池 level=%d。" % level}
			planned.append({"room_id": rd.room_id, "cell": cell, "enemy_id": enemy_id})
	return {"ok": true, "error": "", "planned": planned}


# 固定布局的显式/随机敌人计划（INITIAL 永不刷敌；显式 -1 跳过、正整数指定模板、缺键随机）。
func _plan_fixed_enemies(bp: MapBlueprint, rooms: Array[RoomData], ordered_specs: Array, rng: RandomNumberGenerator) -> Dictionary:
	var planned: Array = []
	for i in rooms.size():
		var rd := rooms[i]
		if rd.room_id == 0 or rd.room_type == RoomData.RoomType.INITIAL:
			continue
		var spec: Contracts.RoomPlacementSpec = ordered_specs[i]
		for cell in rd.get_occupied_cells():
			if spec.enemy_ids_by_cell.has(cell):
				var explicit_id := int(spec.enemy_ids_by_cell[cell])
				if explicit_id == -1:
					continue
				if AllEnemyData.get_enemy(explicit_id) == null:
					return {"ok": false, "error": "固定布局指定了不存在的敌人模板 ID %d（房 %d 格 %s）。" % [explicit_id, rd.room_id, str(cell)]}
				planned.append({"room_id": rd.room_id, "cell": cell, "enemy_id": explicit_id})
			else:
				if rng.randf() >= bp.enemy_spawn_chance:
					continue
				var level := 1 if rng.randf() < bp.elite_chance else 0
				var enemy_id := _fetch_enemy_id_by_level(level, rng)
				if enemy_id <= 0:
					return {"ok": false, "error": "固定布局随机格命中空等级池 level=%d。" % level}
				planned.append({"room_id": rd.room_id, "cell": cell, "enemy_id": enemy_id})
	return {"ok": true, "error": "", "planned": planned}


# 将敌人计划按 (room_id, cell.y, cell.x) 排序后统一分配连续唯一 instance_id 并提交到各 RoomData。
func _commit_enemy_plan(rooms_by_id: Dictionary, planned: Array) -> String:
	var sorted_plan := planned.duplicate()
	sorted_plan.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["room_id"]) != int(b["room_id"]):
			return int(a["room_id"]) < int(b["room_id"])
		var ca: Vector2i = a["cell"]
		var cb: Vector2i = b["cell"]
		return ca.y < cb.y if ca.y != cb.y else ca.x < cb.x
	)
	var next_instance_id := 1
	for item: Dictionary in sorted_plan:
		var room_id := int(item["room_id"])
		var rd: RoomData = rooms_by_id.get(room_id)
		if rd == null:
			return "敌人计划引用了不存在的逻辑房 ID %d。" % room_id
		var instance := EnemyInstanceData.new(next_instance_id, room_id, item["cell"], int(item["enemy_id"]))
		if not rd.add_enemy_instance(instance):
			return "添加敌人实例失败：房 %d 格 %s 可能重复或实例参数非法。" % [room_id, str(item["cell"])]
		next_instance_id += 1
	return ""


# 构建固定布局的 RoomData 列表（初始房固定 room_id=0 且格为 (0,0)，其余按 spec 顺序排号）。
func _build_fixed_layout_rooms(placements: Array) -> Dictionary:
	if placements.is_empty():
		return {"ok": false, "error": "固定布局规格为空。"}
	var initial_specs: Array = []
	for raw: Variant in placements:
		if not (raw is Contracts.RoomPlacementSpec):
			return {"ok": false, "error": "固定布局数组包含非 RoomPlacementSpec 元素。"}
		var spec: Contracts.RoomPlacementSpec = raw
		if not spec.is_valid():
			return {"ok": false, "error": "固定布局存在无效的 RoomPlacementSpec（锚点或敌配置非法）。"}
		if spec.room_type not in [int(RoomData.RoomType.INITIAL), int(RoomData.RoomType.NORMAL)]:
			return {"ok": false, "error": "固定布局包含不支持的 room_type=%d。" % spec.room_type}
		if not Shapes.are_edge_connected(spec.cells) or not Shapes.is_supported_shape(spec.cells):
			return {"ok": false, "error": "固定布局包含非边相连或不支持的拼块形状：%s。" % Shapes.cells_key(spec.cells)}
		if spec.room_type == int(RoomData.RoomType.INITIAL):
			initial_specs.append(spec)
	if initial_specs.size() != 1:
		return {"ok": false, "error": "固定布局必须恰好包含 1 个 INITIAL 房（实际 %d）。" % initial_specs.size()}
	var init_spec: Contracts.RoomPlacementSpec = initial_specs[0]
	if init_spec.cells.size() != 1 or init_spec.cells[0] != Vector2i.ZERO or init_spec.anchor_cell != Vector2i.ZERO:
		return {"ok": false, "error": "为保证玩家出生点有效，固定布局初始房必须是位于 (0,0) 的单格房。"}

	var ordered_specs: Array = [init_spec]
	for raw: Variant in placements:
		var spec: Contracts.RoomPlacementSpec = raw
		if spec != init_spec and int(spec.room_type) != int(RoomData.RoomType.INITIAL):
			ordered_specs.append(spec)

	var seen_cells := {}
	var rooms: Array[RoomData] = []
	for i in ordered_specs.size():
		var spec: Contracts.RoomPlacementSpec = ordered_specs[i]
		for c in spec.cells:
			if seen_cells.has(c):
				return {"ok": false, "error": "固定布局存在重叠占格 %s。" % str(c)}
			seen_cells[c] = true
		var type_value := RoomData.RoomType.INITIAL if i == 0 else RoomData.RoomType.NORMAL
		var rd := RoomData.new()
		if not rd.configure_identity(i, spec.anchor_cell, type_value, spec.cells):
			return {"ok": false, "error": "固定布局 RoomData 初始化失败。"}
		rooms.append(rd)
	return {"ok": true, "error": "", "rooms": rooms, "ordered_specs": ordered_specs}


# 返回正交房邻接图上的房间类型加权抽取（当前配置仅允许 NORMAL）。
func _roll_room_type(weights: Dictionary, rng: RandomNumberGenerator) -> int:
	var keys: Array = weights.keys()
	keys.sort()
	var total := 0
	for k: Variant in keys:
		total += int(weights[k])
	if total <= 0:
		return int(RoomData.RoomType.NORMAL)
	var roll := rng.randi_range(1, total)
	var acc := 0
	for k: Variant in keys:
		acc += int(weights[k])
		if roll <= acc:
			return int(k)
	return int(keys[0])


# 从 AllEnemyData 中按等级收集排序后的模板 ID 并用本地 RNG 抽取；空池返回 -1。
func _fetch_enemy_id_by_level(target_level: int, rng: RandomNumberGenerator) -> int:
	var enemy_dict: Dictionary = AllEnemyData.get_all_enemy_data()
	var matching_ids: Array[int] = []
	for key: Variant in enemy_dict.keys():
		var enemy: EnemyData = enemy_dict[key]
		if enemy != null and enemy.enemy_level == target_level:
			matching_ids.append(int(key))
	matching_ids.sort()
	if matching_ids.is_empty():
		return -1
	return matching_ids[rng.randi_range(0, matching_ids.size() - 1)]


# 预检本次配置可能抽到的敌人等级池是否非空，避免生成中途出现 -1 模板。
func _validate_enemy_sources(bp: MapBlueprint) -> String:
	var enemy_dict: Dictionary = AllEnemyData.get_all_enemy_data()
	var counts := {0: 0, 1: 0, 2: 0}
	for key: Variant in enemy_dict.keys():
		var enemy: EnemyData = enemy_dict[key]
		if enemy != null and counts.has(enemy.enemy_level):
			counts[enemy.enemy_level] = int(counts[enemy.enemy_level]) + 1
	if bp.boss_count > 0 and int(counts[2]) == 0:
		return "缺少 level=2 的 Boss 敌人模板，无法满足 boss_count=%d。" % bp.boss_count
	if bp.enemy_spawn_chance > 0.0:
		if bp.elite_chance < 1.0 and int(counts[0]) == 0:
			return "缺少 level=0 的普通敌人模板，无法满足当前普通遇敌配置。"
		if bp.elite_chance > 0.0 and int(counts[1]) == 0:
			return "缺少 level=1 的精英敌人模板，无法满足当前 elite_chance 配置。"
	return ""


# 对纯数据 mapdata 做完整不变量校验；返回空字符串表示通过，否则返回具体错误描述。
func validate_map_data(mapdata: Dictionary, blueprint: MapBlueprint = null, check_budgets: bool = true) -> String:
	var rooms_val: Variant = mapdata.get("rooms")
	var doors_val: Variant = mapdata.get("doors")
	if not (rooms_val is Dictionary) or not (doors_val is Dictionary):
		return "mapdata 缺少 rooms 或 doors 字典。"
	var rooms_dict: Dictionary = rooms_val
	var doors_dict: Dictionary = doors_val
	if rooms_dict.is_empty():
		return "逻辑房间字典为空。"

	var keys: Array = rooms_dict.keys()
	keys.sort()
	var rooms_list: Array[RoomData] = []
	var owner_by_cell := {}
	var initial_rooms: Array[RoomData] = []
	for k: Variant in keys:
		if not (k is int):
			return "rooms 键必须是 int room_id。"
		var room_id := int(k)
		var rd_val: Variant = rooms_dict[k]
		if not (rd_val is RoomData):
			return "rooms 中存在非 RoomData 值。"
		var rd: RoomData = rd_val
		if rd.room_id != room_id:
			return "rooms 键与 RoomData.room_id 不一致。"
		if rd.room_type not in [int(RoomData.RoomType.INITIAL), int(RoomData.RoomType.NORMAL)]:
			return "RoomData 包含非法 room_type。"
		var cells := rd.get_occupied_cells()
		if rd.get_cell_count() != cells.size() or cells.is_empty() or cells.size() > 4:
			return "逻辑房 %d 占格数量不在 1～4。" % room_id
		if not rd.has_cell(rd.anchor_cell) or not cells.has(rd.anchor_cell):
			return "逻辑房 %d 的 anchor_cell 不在占格内。" % room_id
		if not Shapes.is_supported_shape(cells) or not Shapes.are_edge_connected(cells):
			return "逻辑房 %d 占格不是合法边相连拼块：%s。" % [room_id, Shapes.cells_key(cells)]
		var expected_anchor_pos := Grid.cell_to_world_xz(rd.anchor_cell)
		if absf(rd.room_position.x - expected_anchor_pos.x) > 0.001 or absf(rd.room_position.y - expected_anchor_pos.y) > 0.001:
			return "逻辑房 %d 的 room_position 与锚定格不一致。" % room_id
		if not rd.is_edge_map_complete():
			return "逻辑房 %d 存在未配置的格边状态。" % room_id
		for c in cells:
			if owner_by_cell.has(c):
				return "网格 %s 被多个逻辑房重叠占用。" % str(c)
			owner_by_cell[c] = room_id
		if rd.room_type == RoomData.RoomType.INITIAL:
			initial_rooms.append(rd)

	if initial_rooms.size() != 1:
		return "INITIAL 初始房数量必须恰好为 1（实际 %d）。" % initial_rooms.size()
	var initial_room: RoomData = initial_rooms[0]
	if initial_room.room_id != 0 or initial_room.get_cell_count() != 1 or initial_room.get_occupied_cells()[0] != Vector2i.ZERO:
		return "初始房必须为 room_id=0 且位于 (0,0) 的单格房。"
	if initial_room.get_configured_enemy_count() != 0:
		return "初始房配置了敌人，违反安全约束。"

	if check_budgets and blueprint != null:
		var count_range := _resolve_room_count_range(blueprint)
		if rooms_dict.size() < count_range.x or rooms_dict.size() > count_range.y:
			return "逻辑房数量 %d 不在预算范围 [%d, %d]。" % [rooms_dict.size(), count_range.x, count_range.y]
		var total_cells := owner_by_cell.size()
		if blueprint.min_total_cells >= 0 and total_cells < blueprint.min_total_cells:
			return "总占格数 %d 低于预算下限 %d。" % [total_cells, blueprint.min_total_cells]
		if blueprint.max_total_cells >= 0 and total_cells > blueprint.max_total_cells:
			return "总占格数 %d 高于预算上限 %d。" % [total_cells, blueprint.max_total_cells]

	# 门字典与无向房对唯一性、两侧格归属检查。
	var door_ids_seen := {}
	var pair_keys_seen := {}
	var door_edge_map := {}
	for dk: Variant in doors_dict.keys():
		if not (dk is Vector2):
			return "doors 键必须为 Vector2 世界 XZ 坐标。"
		var link_val: Variant = doors_dict[dk]
		if not (link_val is Contracts.DoorLinkData):
			return "doors 值不是 DoorLinkData。"
		var link: Contracts.DoorLinkData = link_val
		if not link.is_valid() or link.world_position != dk:
			return "门连接数据无效或与字典键位置不一致。"
		if door_ids_seen.has(link.door_id):
			return "门 door_id 重复：%d。" % link.door_id
		door_ids_seen[link.door_id] = true
		var pair_key := Vector2i(mini(link.room_id_a, link.room_id_b), maxi(link.room_id_a, link.room_id_b))
		if pair_keys_seen.has(pair_key):
			return "同一逻辑房对生成了超过一扇门：%s。" % str(pair_key)
		pair_keys_seen[pair_key] = true
		if int(owner_by_cell.get(link.cell_a, -1)) != link.room_id_a or int(owner_by_cell.get(link.cell_b, -1)) != link.room_id_b:
			return "门引用的 cell_a/cell_b 未被占用或与 room_id_a/b 不匹配（可能悬空门或朝图外门）。"
		if link.room_id_a == link.room_id_b:
			return "门两侧属于同一逻辑房间。"
		door_edge_map[_cell_edge_key(link.cell_a, link.cell_b)] = link

	# 逐格逐向核对边状态与格归属/门数据严格等价。
	var door_wall_edge_pairs := 0
	var owner_cells: Array[Vector2i] = []
	for key: Vector2i in owner_by_cell.keys():
		owner_cells.append(key)
	owner_cells.sort_custom(_sort_vec2i)
	for cell in owner_cells:
		var room_id: int = int(owner_by_cell[cell])
		var rd: RoomData = rooms_dict[room_id]
		for dir in _DIRS:
			var n := cell + Grid.dir_step(dir)
			var edge := rd.get_edge_type(cell, dir)
			var has_n := owner_by_cell.has(n)
			var same_room := has_n and int(owner_by_cell[n]) == room_id
			var edge_key := _cell_edge_key(cell, n)
			var has_door := door_edge_map.has(edge_key)
			if edge == int(RoomData.EdgeType.INTERNAL_OPEN):
				if not same_room:
					return "INTERNAL_OPEN 边位于地图外或跨异房边界（格 %s 方向 %d）。" % [str(cell), dir]
			elif edge == int(RoomData.EdgeType.DOOR_WALL):
				if not has_n or same_room or not has_door:
					return "DOOR_WALL 边缺少合法跨异房 DoorLinkData（格 %s 方向 %d）。" % [str(cell), dir]
			elif edge == int(RoomData.EdgeType.SOLID_WALL):
				if same_room or (has_n and not same_room and has_door):
					return "SOLID_WALL 与同房间相邻格或已选门格边冲突（格 %s 方向 %d）。" % [str(cell), dir]
			else:
				return "格 %s 存在非法 EdgeType 值 %d。" % [str(cell), edge]
			if dir == 3 or dir == 2: # 东、南方向统计无向边一次
				if edge == int(RoomData.EdgeType.DOOR_WALL):
					door_wall_edge_pairs += 1

	if door_wall_edge_pairs != doors_dict.size():
		return "DOOR_WALL 无向格边数量与 DoorLinkData 数量不一致（存在孤儿门或孤儿门墙）。"

	# 门图 BFS 验证全图逻辑房可达。
	var adj := {}
	for rd_value: Variant in rooms_dict.values():
		var r: RoomData = rd_value
		adj[r.room_id] = []
	for value: Variant in doors_dict.values():
		var link: Contracts.DoorLinkData = value
		(adj[link.room_id_a] as Array).append(link.room_id_b)
		(adj[link.room_id_b] as Array).append(link.room_id_a)
	var visited_rooms := {0: true}
	var room_queue: Array[int] = [0]
	var r_head := 0
	while r_head < room_queue.size():
		var cur_id: int = room_queue[r_head]
		r_head += 1
		for nb_val: Variant in (adj.get(cur_id, []) as Array):
			var nb := int(nb_val)
			if not visited_rooms.has(nb):
				visited_rooms[nb] = true
				room_queue.append(nb)
	if visited_rooms.size() != rooms_dict.size():
		return "门连接图不连通：从初始房只能到达 %d/%d 个逻辑房。" % [visited_rooms.size(), rooms_dict.size()]

	# 房内沿 INTERNAL_OPEN 边 BFS 验证内部全部占格连通。
	for rd_value: Variant in rooms_dict.values():
		var rd: RoomData = rd_value
		var cells := rd.get_occupied_cells()
		var cell_set := {}
		for c in cells:
			cell_set[c] = true
		var vis := {rd.anchor_cell: true}
		var queue: Array[Vector2i] = [rd.anchor_cell]
		var q_head := 0
		while q_head < queue.size():
			var cur: Vector2i = queue[q_head]
			q_head += 1
			for dir in _DIRS:
				var n := cur + Grid.dir_step(dir)
				if cell_set.has(n) and not vis.has(n) and rd.get_edge_type(cur, dir) == int(RoomData.EdgeType.INTERNAL_OPEN):
					vis[n] = true
					queue.append(n)
		if vis.size() != cells.size():
			return "逻辑房 %d 内部存在未通过内部开放边连通的格子。" % rd.room_id

	# 敌人实例身份、格唯一、模板与 Boss 数与工作台候选检查。
	var instance_ids_seen := {}
	var enemy_cells_seen := {}
	var level2_count := 0
	for rd_value: Variant in rooms_dict.values():
		var rd: RoomData = rd_value
		for instance in rd.get_enemy_instances():
			if instance == null:
				return "存在 null 敌人实例记录。"
			if instance.instance_id <= 0 or instance_ids_seen.has(instance.instance_id):
				return "敌人 instance_id 无效或重复：%d。" % instance.instance_id
			instance_ids_seen[instance.instance_id] = true
			if instance.room_id != rd.room_id or not rd.has_cell(instance.cell):
				return "敌人实例所属房间或所在格不匹配。"
			if enemy_cells_seen.has(instance.cell):
				return "同一网格生成了超过一名敌人：%s。" % str(instance.cell)
			enemy_cells_seen[instance.cell] = true
			if instance.enemy_id <= 0:
				return "敌人实例模板 enemy_id 无效（<=0）。"
			var template: EnemyData = AllEnemyData.get_enemy(instance.enemy_id)
			if template == null:
				return "敌人实例引用了未注册模板 ID %d。" % instance.enemy_id
			if template.enemy_level == 2:
				level2_count += 1
			if rd.room_type == RoomData.RoomType.INITIAL:
				return "初始房内存在敌人实例。"
			if instance.get_state() < int(EnemyInstanceData.State.ALIVE) or instance.get_state() > int(EnemyInstanceData.State.DEAD):
				return "敌人实例状态枚举非法。"

	if check_budgets and blueprint != null and level2_count != blueprint.boss_count:
		return "level 2 Boss 敌人数量 %d 与 boss_count=%d 不一致。" % [level2_count, blueprint.boss_count]

	# 候选均已通过上方全图连通与敌人归属检查；正式随机图须有两个独立单格安全房供工作台与医疗分房。
	var workbench_candidates := 0
	for rd_value: Variant in rooms_dict.values():
		var rd: RoomData = rd_value
		if rd.room_type == RoomData.RoomType.NORMAL and rd.get_cell_count() == 1 and rd.get_configured_enemy_count() == 0 and visited_rooms.has(rd.room_id):
			workbench_candidates += 1
	if check_budgets:
		if workbench_candidates < 2:
			return "正式随机地图缺少两个独立且可达的单格、无配置敌人 NORMAL 安全房（工作台与医疗各需一间，实际 %d）。" % workbench_candidates
	elif workbench_candidates < 1:
		return "缺少可放置工作台的单格、无配置敌人 NORMAL 房间。"
	return ""


# 无向相邻格对的稳定键。
static func _cell_edge_key(cell_a: Vector2i, cell_b: Vector2i) -> Vector4i:
	if _sort_cell_first(cell_a, cell_b):
		return Vector4i(cell_a.x, cell_a.y, cell_b.x, cell_b.y)
	return Vector4i(cell_b.x, cell_b.y, cell_a.x, cell_a.y)


# 比较两个格在规范排序中的先后。
static func _sort_cell_first(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y if a.y != b.y else a.x < b.x


# 规范化格排序函数。
static func _sort_vec2i(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y if a.y != b.y else a.x < b.x


# 并查集查找根（迭代路径压缩）。
static func _dsu_find(parents: Dictionary, x: int) -> int:
	var cur := x
	while int(parents.get(cur, cur)) != cur:
		cur = int(parents[cur])
	var root := cur
	var walk := x
	while int(parents.get(walk, walk)) != walk:
		var nxt := int(parents[walk])
		parents[walk] = root
		walk = nxt
	return root


# 本地 RNG 的 Fisher-Yates 洗牌（int 数组）。
static func _shuffle_ints(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


# 本地 RNG 的 Fisher-Yates 洗牌（字典项数组）。
static func _shuffle_dicts(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


# 根据角色名返回放置索引（初始=0、工作台或预留单格）。
static func _role_index_by_name(forced_roles: Dictionary, role_name: String) -> int:
	for key: Variant in forced_roles.keys():
		if str(forced_roles[key]) == role_name:
			return int(key)
	return -1
