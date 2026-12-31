## 管理 Battle 实体、属性装配与行动执行边界，并作为玩家行动力（AP）余额与恢复进度的唯一权威所有者。
## 初始化或扣费失败会显式返回结果，不产生负 AP、半完成扣费或双资源残留。
class_name EntityManager
extends Node

# 视觉效果向上汇报（受击、飘字、UI刷新等）
signal visual_effect_generated(visual_type: String, data: Dictionary)
# AI 行动生成信号（敌人决策生成 CombatAction 后层层上报给 BattleManager 转交 Timeline）
signal enemy_action_generated(action: CombatAction)
# 某方实体阵亡报告
signal entity_died(entity: CombatEntity)
signal enemy_hit_blocked(target_id: String)
signal health_damage_applied(target_id: String, source_id: String, amount: float)

@export var player_entity: CombatEntity
@export var enemy_entity: CombatEntity
@export var enemy_ai: EnemyAI

const CombatTuningType = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatTuning.gd")

# 统一 AP 支付结果：区分业务拒绝与成功实付（无限 AP 时 paid_amount 恒为 0）。
class PaymentResult extends RefCounted:
	var success: bool = false
	var requested_cost: int = 0
	var paid_amount: int = 0
	var reason: String = ""

	func _init(p_success: bool = false, p_cost: int = 0, p_paid: int = 0, p_reason: String = "") -> void:
		success = p_success
		requested_cost = p_cost
		paid_amount = p_paid
		reason = p_reason

var _action_recovery_progress: float = 0.0
var _action_session_active: bool = false
var _debug_flags: Dictionary[String, bool] = {}
var has_active_enemy: bool = false
var has_enemy_actions: bool = false

# 校验依赖并连接实体与 EnemyAI 信号。
func _ready() -> void:
	if not validate_configuration():
		return
	player_entity.visual_requested.connect(_on_entity_visual_requested)
	player_entity.entity_died.connect(_on_entity_died)
	enemy_entity.visual_requested.connect(_on_entity_visual_requested)
	enemy_entity.entity_died.connect(_on_entity_died)
	enemy_ai.action_planned.connect(_on_enemy_action_planned)


# 校验场景保存的必需实体与属性引用。
func validate_configuration() -> bool:
	if player_entity == null or enemy_entity == null or enemy_ai == null:
		push_error("EntityManager: 缺少必需的 player_entity、enemy_entity 或 enemy_ai 引用。")
		return false
	if player_entity.attribute_set == null or enemy_entity.attribute_set == null:
		push_error("EntityManager: 实体缺少必需的 attribute_set 引用。")
		return false
	return true


#region 初始化装配

# 在不修改实体、AI 或 Timeline 的前提下校验初始化输入（含可选 CombatTuning 与 AP 参数合法性）。
func can_initialize(player_data: EntityData, enemy_id: int, tuning: CombatTuningType = null) -> bool:
	if player_data == null:
		push_error("EntityManager: 缺少必需的 player_data。")
		return false
	if not validate_configuration():
		return false
	for reserved_key in ["action_points", "max_action_points"]:
		if player_data.custom_properties.has(reserved_key):
			push_error("EntityManager: custom_properties 不能覆盖权威行动力属性 %s。" % reserved_key)
			return false
	if tuning != null:
		var tune_check := tuning.validate()
		if not bool(tune_check["ok"]):
			push_error("EntityManager: CombatTuning 参数非法：%s" % String(tune_check["error"]))
			return false
	elif player_data.max_action_points <= 0 or player_data.action_recovery_interval <= 0 or player_data.action_recovery_amount < 0 or player_data.current_action_points < 0:
		push_error("EntityManager: EntityData 行动力或恢复参数非法。")
		return false

	var enemy_res: EnemyData = AllEnemyData.get_enemy(enemy_id)
	if not enemy_res:
		return true
	for action in enemy_res.action_pool:
		if action == null:
			continue
		if action.time_cost <= 0 or action.cooldown < 0:
			push_error("EntityManager ： Enemy %d has an action with invalid time or cooldown" % enemy_id)
			return false
	return true


# 接收玩家与敌人输入及可选 CombatTuning，全部前置校验通过后装配实体并激活 AI。
func initialize(player_data: EntityData, enemy_id: int, tuning: CombatTuningType = null) -> bool:
	if not can_initialize(player_data, enemy_id, tuning):
		return false

	var max_ap := player_data.max_action_points
	var cur_ap := clampi(player_data.current_action_points, 0, max_ap)
	var interval := player_data.action_recovery_interval
	var amount := player_data.action_recovery_amount
	if tuning != null:
		max_ap = tuning.max_action_points
		cur_ap = mini(tuning.initial_action_points, max_ap)
		interval = tuning.recovery_interval
		amount = tuning.recovery_amount

	var enemy_res: EnemyData = AllEnemyData.get_enemy(enemy_id)
	_action_recovery_progress = 0.0
	_action_session_active = false
	player_entity.attribute_set.clear_attributes()
	enemy_entity.attribute_set.clear_attributes()

	# 1. 玩家数据装载（AP 四属性统一按有效配置注册）
	player_entity.initialize_from_data(player_data)
	player_entity.entity_id = "player"
	player_entity.attribute_set.register_attribute("max_action_points", float(max_ap))
	player_entity.attribute_set.register_attribute("action_points", float(cur_ap))
	player_entity.attribute_set.register_attribute("action_recovery_interval", float(interval))
	player_entity.attribute_set.register_attribute("action_recovery_amount", float(amount))
	_action_session_active = true
	has_active_enemy = enemy_res != null
	has_enemy_actions = false
	if not has_active_enemy:
		enemy_entity.entity_id = ""
		enemy_ai.setup_ai([], "")
		push_warning("[EntityManager] 缺少 EnemyData ID %d；省略敌人及 AI，仍启动战斗。" % enemy_id)
		return true

	# 2. 将敌人静态属性装配到运行时实体。
	enemy_entity.entity_id = "enemy_%d" % enemy_id
	for attr_name in enemy_res.attributes.keys():
		var initial_val = float(enemy_res.attributes[attr_name])
		enemy_entity.attribute_set.register_attribute(attr_name, initial_val)

	# 3. 激活敌人 AI 并下发行动池，规划首轮行动
	var available_actions: Array[EnemyAction] = []
	for action in enemy_res.action_pool:
		if action != null:
			available_actions.append(action)
	if available_actions.size() != enemy_res.action_pool.size():
		push_warning("[EntityManager] 敌人行动池含缺失引用；已跳过不可用行动。")
	enemy_ai.setup_ai(available_actions, enemy_entity.entity_id)
	has_enemy_actions = not available_actions.is_empty()
	if not has_enemy_actions:
		push_warning("[EntityManager] 敌人没有可用行动；保留敌人，跳过 AI 排期并继续进入战斗。")
		return true
	return enemy_ai.plan_initial_actions()


# 中止尚未开放的战斗时清理敌方实体、AI 排期与本场 AP 状态；保留跨战斗 _debug_flags 与玩家 HP 属性。
func clear_active_encounter() -> void:
	has_active_enemy = false
	has_enemy_actions = false
	clear_player_action_points_state()
	if is_instance_valid(enemy_entity) and enemy_entity.attribute_set != null:
		enemy_entity.attribute_set.clear_attributes()
		enemy_entity.entity_id = ""
	if is_instance_valid(enemy_ai):
		enemy_ai.setup_ai([], "")


# 仅在当前敌人仍存活时请求下一次行动，规划结果交给 BattleManager 检查。
func plan_next_enemy_action(current_timeline_time: int, source_id: String) -> bool:
	if not has_active_enemy or not has_enemy_actions or enemy_entity == null or enemy_entity.entity_id != source_id:
		return false
	var hp := enemy_entity.attribute_set.get_attribute("hp")
	if hp == null or hp.get_value() <= 0.0:
		return false
	return enemy_ai.plan_next_action(current_timeline_time)

#endregion


#region 行动力查询、支付与自然恢复（唯一 AP 权威）

# 开关跨战斗保留，只复制当前远征下发的值。
func set_debug_modifiers(flags: Dictionary[String, bool]) -> void:
	if OS.is_debug_build():
		_debug_flags = flags.duplicate()


# 无限行动力开关仅在调试构建生效，不写入 CombatTuning 或存档。
func is_infinite_action_points() -> bool:
	return OS.is_debug_build() and bool(_debug_flags.get("action_points", false))


# 判断玩家是否可支付指定 AP 费用：0 合法、负费用拒绝，无限 AP 免支付但不改余额。
func can_player_afford(cost: int) -> bool:
	if cost < 0 or not is_instance_valid(player_entity) or player_entity.attribute_set == null:
		return false
	var ap_attr := player_entity.attribute_set.get_attribute("action_points")
	if ap_attr == null or not is_finite(ap_attr.get_value()):
		return false
	if is_infinite_action_points():
		return true
	return ap_attr.get_value() >= float(cost)


# 校验并一次性扣除实际 AP，返回结构化支付结果；余额不足或非法输入零修改，无限 AP 实付为 0。
func consume_player_resource(cost: int) -> PaymentResult:
	if cost < 0:
		return PaymentResult.new(false, cost, 0, "AP 费用不能为负")
	if not is_instance_valid(player_entity) or player_entity.attribute_set == null:
		return PaymentResult.new(false, cost, 0, "玩家实体未初始化")
	var ap_attr := player_entity.attribute_set.get_attribute("action_points")
	if ap_attr == null:
		return PaymentResult.new(false, cost, 0, "行动力属性未注册")
	if is_infinite_action_points():
		return PaymentResult.new(true, cost, 0, "")
	var current := ap_attr.get_value()
	if not is_finite(current) or current < float(cost):
		return PaymentResult.new(false, cost, 0, "行动力不足")
	ap_attr.sub_base(float(cost))
	if ap_attr.computed_value < 0.0 and ap_attr.computed_value > -0.001:
		ap_attr.computed_value = 0.0
	return PaymentResult.new(true, cost, cost, "")


# 读取当前玩家 AP（整数），未初始化返回 0。
func get_player_action_points() -> int:
	if not is_instance_valid(player_entity) or player_entity.attribute_set == null:
		return 0
	return maxi(0, int(roundf(player_entity.attribute_set.get_value("action_points"))))


# 读取当前 AP 上限。
func get_player_max_action_points() -> int:
	if not is_instance_valid(player_entity) or player_entity.attribute_set == null:
		return 0
	return maxi(0, int(roundf(player_entity.attribute_set.get_value("max_action_points"))))


# 读取当前自然恢复进度（浮点）。
func get_action_recovery_progress() -> float:
	return maxf(0.0, _action_recovery_progress)


# 返回当前 AP 与恢复参数的只读快照副本。
func get_action_point_snapshot() -> Dictionary:
	var attrs := player_entity.attribute_set if (is_instance_valid(player_entity) and player_entity.attribute_set != null) else null
	var interval := int(roundf(attrs.get_value("action_recovery_interval"))) if attrs != null and attrs.get_attribute("action_recovery_interval") != null else 0
	var amount := int(roundf(attrs.get_value("action_recovery_amount"))) if attrs != null and attrs.get_attribute("action_recovery_amount") != null else 0
	return {
		"current": get_player_action_points(),
		"max": get_player_max_action_points(),
		"progress": maxf(0.0, _action_recovery_progress),
		"interval": interval,
		"amount": amount,
		"infinite": is_infinite_action_points(),
		"session_active": _action_session_active,
	}


# 纯计算辅助：按先扣费后随逻辑时间恢复的同一公式预测 AP 与进度，不修改任何实体状态。
# 满额时不积蓄且清空进度；未满跨间隔恢复、溢出舍弃；达到上限后剩余时间不再积蓄。
static func compute_action_recovery(
	current_ap: int,
	max_ap: int,
	progress: float,
	delta_time: float,
	interval: float,
	amount: int
) -> Dictionary:
	var cur := maxi(0, current_ap)
	var mx := maxi(0, max_ap)
	var safe_progress := maxf(0.0, progress) if is_finite(progress) else 0.0
	if mx <= 0:
		return {"action_points": 0, "progress": 0.0, "restored": 0}
	if cur >= mx:
		return {"action_points": mx, "progress": 0.0, "restored": 0}
	if delta_time <= 0.0 or not is_finite(delta_time) or interval <= 0.0 or not is_finite(interval):
		return {"action_points": cur, "progress": safe_progress, "restored": 0}
	var total_progress := safe_progress + delta_time
	if amount <= 0:
		return {"action_points": cur, "progress": fposmod(total_progress, interval), "restored": 0}
	var intervals_by_time := int(floor(total_progress / interval))
	var missing := mx - cur
	var intervals_to_full := int((missing + amount - 1) / amount)
	if intervals_by_time >= intervals_to_full:
		return {"action_points": mx, "progress": 0.0, "restored": mx - cur}
	var restored := intervals_by_time * amount
	var rem_progress := maxf(0.0, total_progress - float(intervals_by_time) * interval)
	if rem_progress >= interval:
		rem_progress = fposmod(total_progress, interval)
	return {"action_points": mini(mx, cur + restored), "progress": rem_progress, "restored": restored}


# 按实际推进的逻辑时间累计并结算 AP 自然恢复；只允许由时间轴实际推进驱动。
func advance_player_resource_regeneration(delta_time: int) -> void:
	if delta_time <= 0 or not _action_session_active or player_entity == null or player_entity.attribute_set == null:
		return
	var attrs := player_entity.attribute_set
	if attrs.get_attribute("action_points") == null or attrs.get_attribute("max_action_points") == null:
		return
	var interval := attrs.get_value("action_recovery_interval")
	var amount := int(roundf(attrs.get_value("action_recovery_amount")))
	if interval <= 0.0 or not is_finite(interval):
		return
	var cur_ap := get_player_action_points()
	var max_ap := get_player_max_action_points()
	var result := compute_action_recovery(cur_ap, max_ap, _action_recovery_progress, float(delta_time), interval, amount)
	_action_recovery_progress = float(result["progress"])
	var new_ap := int(result["action_points"])
	if new_ap != cur_ap:
		attrs.get_attribute("action_points").add_base(float(new_ap - cur_ap))


# 调参应用：最大 AP 截断、满额清进度、恢复间隔按比例折算进度且不触发额外恢复。
func apply_action_point_tuning(old_tuning: CombatTuningType, new_tuning: CombatTuningType) -> void:
	if old_tuning == null or new_tuning == null or not is_instance_valid(player_entity) or player_entity.attribute_set == null:
		return
	var attrs := player_entity.attribute_set
	if attrs.get_attribute("action_points") == null or attrs.get_attribute("max_action_points") == null:
		return
	if attrs.get_attribute("action_recovery_interval") == null or attrs.get_attribute("action_recovery_amount") == null:
		return
	var new_max := new_tuning.max_action_points
	attrs.get_attribute("max_action_points").add_base(float(new_max) - attrs.get_value("max_action_points"))
	attrs.get_attribute("action_recovery_interval").add_base(float(new_tuning.recovery_interval) - attrs.get_value("action_recovery_interval"))
	attrs.get_attribute("action_recovery_amount").add_base(float(new_tuning.recovery_amount) - attrs.get_value("action_recovery_amount"))
	var cur_ap := get_player_action_points()
	var next_ap := mini(cur_ap, new_max)
	if next_ap != cur_ap:
		attrs.get_attribute("action_points").add_base(float(next_ap - cur_ap))
	if next_ap >= new_max:
		_action_recovery_progress = 0.0
	elif new_tuning.recovery_interval != old_tuning.recovery_interval and old_tuning.recovery_interval > 0:
		var scaled := _action_recovery_progress * float(new_tuning.recovery_interval) / float(old_tuning.recovery_interval)
		_action_recovery_progress = clampf(scaled, 0.0, maxf(0.0, float(new_tuning.recovery_interval) - 0.0001))


# 调试命令设置当前 AP：截断到 0..max，达到满额清空进度；不触发自然恢复。
func set_player_action_points(value: int) -> bool:
	if not _action_session_active or not is_instance_valid(player_entity) or player_entity.attribute_set == null:
		return false
	var ap_attr := player_entity.attribute_set.get_attribute("action_points")
	var max_attr := player_entity.attribute_set.get_attribute("max_action_points")
	if ap_attr == null or max_attr == null:
		return false
	var max_ap := maxi(0, int(roundf(max_attr.get_value())))
	var next_ap := clampi(value, 0, max_ap)
	ap_attr.add_base(float(next_ap) - ap_attr.get_value())
	if next_ap >= max_ap:
		_action_recovery_progress = 0.0
	return true


# 仅供出牌提交失败回滚已扣 AP 使用：加回原实付金额并截断到上限，不产生进度或恢复。
func restore_player_action_points(amount: int) -> void:
	if amount <= 0 or not is_instance_valid(player_entity) or player_entity.attribute_set == null:
		return
	var ap_attr := player_entity.attribute_set.get_attribute("action_points")
	var max_attr := player_entity.attribute_set.get_attribute("max_action_points")
	if ap_attr == null or max_attr == null:
		return
	var room := maxf(0.0, max_attr.get_value() - ap_attr.get_value())
	if room > 0.0:
		ap_attr.add_base(minf(room, float(amount)))


# 战斗结束、失败或中止时清理本场 AP 余额与恢复进度，不带入下一场战斗。
func clear_player_action_points_state() -> void:
	_action_recovery_progress = 0.0
	_action_session_active = false
	if is_instance_valid(player_entity) and player_entity.attribute_set != null:
		var ap_attr := player_entity.attribute_set.get_attribute("action_points")
		if ap_attr != null and ap_attr.get_value() != 0.0:
			ap_attr.add_base(-ap_attr.get_value())


# 只读预计算玩家实际可恢复 HP：满血、死亡或非有限输入返回 0，不修改属性。
func preview_player_heal(heal_amount: float) -> float:
	if not is_instance_valid(player_entity) or player_entity.attribute_set == null:
		return 0.0
	var attributes := player_entity.attribute_set
	var hp_attr := attributes.get_attribute("hp")
	if hp_attr == null or attributes.get_attribute("max_hp") == null:
		return 0.0
	var current_hp := hp_attr.get_value()
	var max_hp := attributes.get_value("max_hp")
	if not is_finite(heal_amount) or not is_finite(current_hp) or not is_finite(max_hp):
		return 0.0
	if heal_amount <= 0.0 or current_hp <= 0.0 or max_hp <= 0.0 or current_hp >= max_hp:
		return 0.0
	var actual := minf(max_hp, current_hp + heal_amount) - current_hp
	if not is_finite(actual) or actual <= 0.0:
		return 0.0
	return actual


# 按上限截断对玩家 hp 属性执行 add_base 治疗并返回真实恢复量；不发伤害或死亡信号。
func apply_player_heal(heal_amount: float) -> float:
	var actual := preview_player_heal(heal_amount)
	if actual <= 0.0:
		return 0.0
	var hp_attr := player_entity.attribute_set.get_attribute("hp")
	hp_attr.add_base(actual)
	return actual

#endregion


#region 结算与行动执行

# 返回当前场景树中的全部敌方实体，只提供只读枚举入口。
func get_enemy_entities() -> Array[CombatEntity]:
	var enemies: Array[CombatEntity] = []
	if not has_active_enemy:
		return enemies
	for node in find_children("*", "CombatEntity", true, false):
		var entity := node as CombatEntity
		if entity != null and not entity.is_player:
			enemies.append(entity)
	return enemies

# 执行到达时间刻度的 CombatAction，根据目标 ID 精准更新属性
func execute_action(action: CombatAction) -> void:
	var target_entity := _get_entity_by_id(action.target_id)
	if not target_entity:
		push_warning("EntityManager: 未找到目标实体 ID -> %s" % action.target_id)
		return

	# 1. 执行对实体属性的直接数值变更（如 HP 扣减、Shield 累加）
	for impact in action.attribute_impacts:
		var previous_hp: float = target_entity.attribute_set.get_value("hp") if impact.attribute_name == "hp" else 0.0
		var applied := impact
		if impact.attribute_name == "hp" and impact.value < 0.0:
			if target_entity == player_entity and _debug_flags.get("invincible", false):
				continue
			if target_entity == enemy_entity and _debug_flags.get("enemy_invincible", false):
				if action.is_player and previous_hp > 0.0:
					enemy_hit_blocked.emit(target_entity.entity_id)
				continue
			if action.is_player and target_entity != player_entity and previous_hp > 0.0 and _debug_flags.get("lethal", false):
				# 用独立冲击穿过护盾，保留原有阵亡、反馈和奖励链。
				var shield := maxf(0.0, target_entity.attribute_set.get_value("shield"))
				applied = CombatAction.AttributeImpact.new("hp", -(previous_hp + shield))
		target_entity.apply_attribute_impact(applied)
		if impact.attribute_name == "hp":
			var actual_damage: float = previous_hp - target_entity.attribute_set.get_value("hp")
			if actual_damage > 0.0:
				health_damage_applied.emit(target_entity.entity_id, action.source_id, actual_damage)

	# 2. 挂载状态 Buff（实体 AttributeBuff）
	for buff in action.entity_buffs:
		target_entity.apply_entity_buff("hp", buff)

	# 卡牌 Buff 由 BattleManager 单独派发给 CardManager，避免重复结算。

# 根据 ID 检索实体节点
func _get_entity_by_id(id: String) -> CombatEntity:
	if player_entity and (player_entity.entity_id == id or id == "player"):
		return player_entity
	if has_active_enemy and enemy_entity and (enemy_entity.entity_id == id or id == "enemy" or id.begins_with("enemy_")):
		return enemy_entity
	return null

#endregion


#region 信号中继转发

func _on_entity_visual_requested(visual_type: String, data: Dictionary) -> void:
	visual_effect_generated.emit(visual_type, data)

func _on_entity_died(entity: CombatEntity) -> void:
	entity_died.emit(entity)

func _on_enemy_action_planned(action: CombatAction) -> void:
	enemy_action_generated.emit(action)

#endregion
