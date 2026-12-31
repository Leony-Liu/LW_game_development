## 保存一次远征中一个独立逻辑房间的占格、边状态、敌人实例集合与医疗补给运行状态。
## 每个实例只表示当前房间运行数据，不作为静态内容模板共享或落盘。
class_name RoomData
extends Resource

const Chest = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/LootChestData.gd")
var _chests: Array[Chest] = []

const Grid = preload("res://ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd")
const EnemyInstanceData = preload("res://ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/EnemyInstanceData.gd")

# 医疗设施免费补给档位 ID 与首轮整数概率区间（0～39 无、40～84 小、85～99 中）
const FREE_SUPPLY_SMALL_ID: StringName = &"core:consumable/small_syringe"
const FREE_SUPPLY_MEDIUM_ID: StringName = &"core:consumable/medium_syringe"

# 房间类型（枚举值保持稳定）
enum RoomType {
	INITIAL,
	NORMAL
}

enum Direction {
	NONE,
	NORTH, # 对应 -Z
	SOUTH, # 对应 +Z
	EAST,  # 对应 +X
	WEST   # 对应 -X
}

# 单格某一条边的装配类型：完整墙、外部门墙或同房内部开放边
enum EdgeType {
	SOLID_WALL = 0,
	DOOR_WALL = 1,
	INTERNAL_OPEN = 2,
}

var room_id: int = -1
# 锚定格中心世界 XZ（兼容字段，完整占格见 occupied_cells）
var room_position: Vector2 = Vector2.ZERO
var anchor_cell: Vector2i = Vector2i.ZERO
var room_type: RoomType = RoomType.NORMAL

var _occupied_cells: Array[Vector2i] = []
var _cell_set: Dictionary = {}
var _edge_states: Dictionary = {}
var _enemy_instances: Array[EnemyInstanceData] = []

# 医疗运行状态私有字段；_medical_state_initialized 区分尚未建立状态与无补给结果
var _medical_state_initialized: bool = false
var _has_medical_facility: bool = false
var _medical_supply_id: StringName = &""
var _medical_supply_claimed: bool = false

# 派生只读属性：当前是否仍有存活敌人（含战斗中实例）
var has_enemies: bool:
	get:
		return get_alive_enemy_count() > 0

# 本房是否已挂载并建立医疗设施（外部只读）
var has_medical_facility: bool:
	get:
		return _has_medical_facility

# 本处医疗设施确定的免费补给内容 ID（空字符串表示无免费补给或尚无设施）
var medical_supply_id: StringName:
	get:
		return _medical_supply_id

# 本处免费补给是否已成功领取
var medical_supply_claimed: bool:
	get:
		return _medical_supply_claimed


# 初始化逻辑房身份与占格集合；校验无重复格且锚点属于占格，成功后重置附属集合。
func configure_identity(p_room_id: int, p_anchor_cell: Vector2i, p_type: int, p_cells: Array[Vector2i]) -> bool:
	if p_room_id < 0 or p_cells.is_empty() or not p_cells.has(p_anchor_cell):
		return false
	if p_type != RoomType.INITIAL and p_type != RoomType.NORMAL:
		return false
	var seen := {}
	for c in p_cells:
		if seen.has(c):
			return false
		seen[c] = true
	_occupied_cells = p_cells.duplicate()
	_occupied_cells.sort_custom(_sort_cell)
	_cell_set = seen
	anchor_cell = p_anchor_cell
	room_id = p_room_id
	room_type = p_type
	room_position = Grid.cell_to_world_xz(p_anchor_cell)
	_edge_states.clear()
	_enemy_instances.clear()
	_chests.clear()
	_reset_medical_state()
	return true


# 整批检查身份、合法墙段和槽位，拒绝覆盖或重复位置。
func set_loot_chests(entries: Array[Chest]) -> bool:
	if not _chests.is_empty() or (room_type != RoomType.NORMAL and not entries.is_empty()):
		return false
	var seen := {}
	for entry in entries:
		if entry == null or entry.room_id != room_id or not has_cell(entry.cell) or not entry.local_transform.is_finite():
			return false
		var edge := get_edge_type(entry.cell, entry.direction)
		if edge not in [EdgeType.DOOR_WALL, EdgeType.SOLID_WALL] or entry.slot not in [-1, 0, 1]:
			return false
		if (edge == EdgeType.DOOR_WALL and entry.slot == 0) or seen.has(entry.get_id()):
			return false
		seen[entry.get_id()] = true
	_chests.assign(entries)
	return true


# 返回独立集合供表现装配。
func get_loot_chests() -> Array[Chest]:
	return _chests.duplicate()


# 写入一个已占格的四向边状态字典（需包含 N/S/E/W 四个合法 EdgeType）。
func set_cell_edges(p_cell: Vector2i, states: Dictionary) -> bool:
	if not has_cell(p_cell):
		return false
	var cleaned := {}
	for dir in [Direction.NORTH, Direction.EAST, Direction.SOUTH, Direction.WEST]:
		if not states.has(dir):
			return false
		var value: Variant = states[dir]
		if not (value is int) or int(value) < int(EdgeType.SOLID_WALL) or int(value) > int(EdgeType.INTERNAL_OPEN):
			return false
		cleaned[dir] = int(value)
	_edge_states[p_cell] = cleaned
	return true


# 查询指定格某方向的边状态（未配置或格不属于本房返回 -1）。
func get_edge_type(cell: Vector2i, dir: int) -> int:
	var row: Variant = _edge_states.get(cell)
	if not (row is Dictionary):
		return -1
	return int(row.get(dir, -1))


# 检查本房全部占格的四向边状态是否均已合法配置。
func is_edge_map_complete() -> bool:
	for cell in _occupied_cells:
		for dir in [Direction.NORTH, Direction.EAST, Direction.SOUTH, Direction.WEST]:
			var value := get_edge_type(cell, dir)
			if value < int(EdgeType.SOLID_WALL) or value > int(EdgeType.INTERNAL_OPEN):
				return false
	return true


# 返回独立占格数组副本。
func get_occupied_cells() -> Array[Vector2i]:
	return _occupied_cells.duplicate()


# 返回房间占格数量。
func get_cell_count() -> int:
	return _occupied_cells.size()


# 判断某网格是否属于本逻辑房间。
func has_cell(cell: Vector2i) -> bool:
	return _cell_set.has(cell)


# 添加一个属于本房且格子未被其他实例占用的敌人实例（每格最多一名）。
func add_enemy_instance(instance: EnemyInstanceData) -> bool:
	if instance == null or instance.instance_id <= 0 or instance.room_id != room_id:
		return false
	if not has_cell(instance.cell) or instance.enemy_id <= 0:
		return false
	for existing in _enemy_instances:
		if existing.instance_id == instance.instance_id or existing.cell == instance.cell:
			return false
	_enemy_instances.append(instance)
	return true


# 按实例 ID 查询本房实例记录（含 DEAD 历史记录供身份核对），找不到返回 null。
func get_enemy_instance(instance_id: int) -> EnemyInstanceData:
	for instance in _enemy_instances:
		if instance.instance_id == instance_id:
			return instance
	return null


# 查询指定格配置的敌人实例记录，未配置返回 null。
func get_enemy_at_cell(cell: Vector2i) -> EnemyInstanceData:
	for instance in _enemy_instances:
		if instance.cell == cell:
			return instance
	return null


# 返回实例数组的独立外层副本（元素修改须通过本类迁移方法）。
func get_enemy_instances() -> Array[EnemyInstanceData]:
	return _enemy_instances.duplicate()


# 返回仍存活的实例数组副本。
func get_alive_enemy_instances() -> Array[EnemyInstanceData]:
	var result: Array[EnemyInstanceData] = []
	for instance in _enemy_instances:
		if instance.is_alive():
			result.append(instance)
	return result


# 返回生成时配置的敌人实例总数（不随击杀减少）。
func get_configured_enemy_count() -> int:
	return _enemy_instances.size()


# 返回当前存活实例数量。
func get_alive_enemy_count() -> int:
	var count := 0
	for instance in _enemy_instances:
		if instance.is_alive():
			count += 1
	return count


# 将本房 ALIVE 实例锁定为 ENGAGED。
func try_engage_enemy(instance_id: int) -> bool:
	var instance := get_enemy_instance(instance_id)
	return instance != null and instance._mark_engaged()


# 将本房 ENGAGED 实例在未开放战斗的准备失败时恢复为 ALIVE（幂等）。
func release_enemy_engagement(instance_id: int) -> bool:
	var instance := get_enemy_instance(instance_id)
	return instance != null and instance._release_to_alive()


# 胜利结算后将本房 ENGAGED 实例标记为 DEAD（幂等，不接受 ALIVE 直接标死）。
func mark_enemy_defeated(instance_id: int) -> bool:
	var instance := get_enemy_instance(instance_id)
	return instance != null and instance._mark_dead()


# 将 0～99 整数抽取映射为免费补给内容 ID；非法区间值返回空补给。
static func medical_supply_for_roll(roll: int) -> StringName:
	if roll >= 0 and roll <= 39:
		return &""
	if roll >= 40 and roll <= 84:
		return FREE_SUPPLY_SMALL_ID
	if roll >= 85 and roll <= 99:
		return FREE_SUPPLY_MEDIUM_ID
	return &""


# 首次生成时建立本房医疗与免费补给状态；拒绝重复初始化导致的重抽或覆盖。
func initialize_medical_supply(content_id: Variant) -> bool:
	if _medical_state_initialized:
		return false
	if content_id != null and not (content_id is String or content_id is StringName):
		return false
	var id := StringName(content_id) if content_id != null else &""
	_has_medical_facility = true
	_medical_supply_id = id
	_medical_supply_claimed = false
	_medical_state_initialized = true
	return true


# 查询医疗状态是否已在本房建立（与无免费补给结果区分）。
func is_medical_state_initialized() -> bool:
	return _medical_state_initialized


# 是否存在可领取且尚未领取的免费补给。
func can_claim_medical_supply() -> bool:
	return (
		_medical_state_initialized and _has_medical_facility
		and _medical_supply_id != &"" and not _medical_supply_claimed
	)


# 在已验证领取流程内一次性标记已领取；无补给或已领取时拒绝且不改状态。
func mark_medical_supply_claimed() -> bool:
	if not can_claim_medical_supply():
		return false
	_medical_supply_claimed = true
	return true


# 仅由本房身份重建或 RoomSet 失败回滚调用，清空本房医疗运行状态。
func _reset_medical_state() -> void:
	_medical_state_initialized = false
	_has_medical_facility = false
	_medical_supply_id = &""
	_medical_supply_claimed = false


# 规范化占格排序函数：先 y 后 x 升序。
static func _sort_cell(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y if a.y != b.y else a.x < b.x
