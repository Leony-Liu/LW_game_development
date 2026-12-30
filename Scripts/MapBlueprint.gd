## 定义远征地图规模、房型倾向、连接与距离遇敌的可编辑数据配置。
## 运行时只读，不在核心生成算法中硬编码玩法概率与预算。
class_name MapBlueprint
extends Resource

@export_group("房间规模浮动")
## 旧版基准房间数（仅 use_legacy_room_count=true 时使用）
@export var base_room_count: int = 10
## 旧版房间数上下浮动比率（仅 use_legacy_room_count=true 时使用）
@export_range(0.0, 1.0) var count_variance: float = 0.2

@export_group("M01 双重规模预算")
## 开启后按 base_room_count/count_variance 计算逻辑房数范围，兼容旧小图配置
@export var use_legacy_room_count: bool = false
## 标准地图最少独立逻辑房间数（含初始房）
@export var min_room_count: int = 25
## 标准地图最多独立逻辑房间数
@export var max_room_count: int = 35
## 最少总占用网格数（设为负数表示不施加额外下限，仅按可用房型尺寸约束）
@export var min_total_cells: int = 40
## 最多总占用网格数（设为负数表示不施加上限）
@export var max_total_cells: int = 55

@export_group("M01 房型倾向")
## 单格房间权重倾向
@export_range(0.0, 1.0, 0.01) var single_cell_ratio: float = 0.60
## 双格房间权重倾向
@export_range(0.0, 1.0, 0.01) var double_cell_ratio: float = 0.25
## 三格房间权重倾向
@export_range(0.0, 1.0, 0.01) var triple_cell_ratio: float = 0.10
## 四格房间权重倾向
@export_range(0.0, 1.0, 0.01) var quad_cell_ratio: float = 0.05

@export_group("M01 连接")
## 生成树之外，相邻逻辑房间对额外开门的概率
@export_range(0.0, 1.0, 0.01) var extra_connection_chance: float = 0.25
## 走廊延展倾向（越高越倾向贴着刚放置的房间继续扩展，0 为均匀 frontier 生长）
@export_range(0.0, 1.0, 0.01) var corridor_bias: float = 0.1

@export_group("Boss 配额 (计数)")
## 本局固定生成的 Boss 房间数（需要 level 2 敌人模板）
@export var boss_count: int = 0

@export_group("常规遇敌概率")
## 每个可刷敌普通网格的独立遇敌概率
@export_range(0.0, 1.0) var enemy_spawn_chance: float = 0.7
## 已生成普通/精英敌人中精英（level 1）占比
@export_range(0.0, 1.0) var elite_chance: float = 0.25

@export_group("M01 距离遇敌")
## 自动触发战斗的玩家中心到敌人格心 XZ 半径（米）
@export_range(0.1, 50.0, 0.05) var encounter_trigger_radius: float = 7.5
## 敌人头顶预警开始的玩家到敌人格心 XZ 半径（米）
@export_range(0.1, 50.0, 0.05) var encounter_warning_radius: float = 9.0

@export_group("房间类型权重")
## 非初始普通房功能类型权重池（当前仅支持 NORMAL；INITIAL 不可随机分配）
@export var room_type_weights: Dictionary = {
	RoomData.RoomType.NORMAL: 100
}


# 校验静态配置字段的合法范围与相互一致性；返回空字符串表示通过，不修改任何字段。
func validate_config() -> String:
	if use_legacy_room_count:
		if base_room_count < 1:
			return "base_room_count 必须大于等于 1。"
		if not is_finite(count_variance) or count_variance < 0.0 or count_variance > 1.0:
			return "count_variance 必须在 0 至 1 之间。"
		var legacy_min := int(round(base_room_count * (1.0 - count_variance)))
		var legacy_max := int(round(base_room_count * (1.0 + count_variance)))
		if legacy_min < 1 or legacy_max < legacy_min:
			return "旧版房数浮动换算后范围无效。"
	else:
		if min_room_count < 1 or max_room_count < min_room_count:
			return "逻辑房数预算必须满足 1 <= min_room_count <= max_room_count。"
		if min_total_cells >= 0 and max_total_cells >= 0 and min_total_cells > max_total_cells:
			return "总占格预算必须满足 min_total_cells <= max_total_cells。"
	if min_total_cells == 0 or max_total_cells == 0:
		return "显式总占格预算不能为 0（不限制格数请设为负数）。"
	if boss_count < 0:
		return "boss_count 不能为负数。"
	var ratios: Array[float] = [single_cell_ratio, double_cell_ratio, triple_cell_ratio, quad_cell_ratio]
	var ratio_sum := 0.0
	for r in ratios:
		if not is_finite(r) or r < 0.0 or r > 1.0:
			return "房型比例权重必须是 0 至 1 之间的有限数值。"
		ratio_sum += r
	if ratio_sum <= 0.0:
		return "至少一种房型比例权重必须大于 0。"
	if not is_finite(extra_connection_chance) or extra_connection_chance < 0.0 or extra_connection_chance > 1.0:
		return "extra_connection_chance 必须在 0 至 1 之间。"
	if not is_finite(corridor_bias) or corridor_bias < 0.0 or corridor_bias > 1.0:
		return "corridor_bias 必须在 0 至 1 之间。"
	if not is_finite(enemy_spawn_chance) or enemy_spawn_chance < 0.0 or enemy_spawn_chance > 1.0:
		return "enemy_spawn_chance 必须在 0 至 1 之间。"
	if not is_finite(elite_chance) or elite_chance < 0.0 or elite_chance > 1.0:
		return "elite_chance 必须在 0 至 1 之间。"
	if not is_finite(encounter_trigger_radius) or encounter_trigger_radius <= 0.0:
		return "encounter_trigger_radius 必须为有限正数。"
	if not is_finite(encounter_warning_radius) or encounter_warning_radius < encounter_trigger_radius:
		return "encounter_warning_radius 必须大于等于 encounter_trigger_radius。"
	if room_type_weights.is_empty():
		return "room_type_weights 不能为空。"
	var total_weight := 0
	for key: Variant in room_type_weights.keys():
		if not (key is int) or int(key) != int(RoomData.RoomType.NORMAL):
			return "room_type_weights 当前仅支持 NORMAL 类型且不能包含 INITIAL。"
		var weight: Variant = room_type_weights[key]
		if not (weight is int) or int(weight) < 0:
			return "room_type_weights 权重必须是非负整数。"
		total_weight += int(weight)
	if total_weight <= 0:
		return "room_type_weights 至少一个权重必须大于 0。"
	return ""
