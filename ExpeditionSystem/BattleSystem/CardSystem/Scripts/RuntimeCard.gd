## 保存单场战斗卡牌数据与临时 Buff，生成 CombatAction。
## 可选保留来源实例身份，不创建长期卡牌身份。
class_name RuntimeCard
extends RefCounted

const TextFormatter = preload("res://Scripts/CardData/CardTextFormatter.gd")

signal stats_updated 

var card_id: int
var card_data: Dictionary
var source_instance_uid: String = "" # 无 CardInstance 来源时为空。
var active_buffs: Array[CardBuff] = []

# 初始化
func _init(id: int, raw_data: Variant, instance_uid: String = "") -> void:
	card_id = id
	source_instance_uid = instance_uid
	card_data = {}
	
	if typeof(raw_data) == TYPE_DICTIONARY:
		card_data = raw_data.duplicate(true)
	elif raw_data != null and raw_data.has_method("get_property_list"):
		for prop in raw_data.get_property_list():
			var prop_name := String(prop["name"])
			if prop_name in ["stamina_cost", "mana_cost", "card_type"]:
				continue
			var value = raw_data.get(prop_name)
			if typeof(value) in [TYPE_DICTIONARY, TYPE_ARRAY]:
				card_data[prop_name] = value.duplicate(true)
			else:
				card_data[prop_name] = value

# 打包存数据方法（供 BattleSaveModule 持久化保存使用）
func to_dictionary() -> Dictionary:
	return {
		"card_id": card_id,
		"card_data": card_data,
		"source_instance_uid": source_instance_uid
	}

# 从字典快速反序列化生成实例的静态方法
static func from_dictionary(dict: Dictionary) -> RuntimeCard:
	var c_id = dict.get("card_id", 0)
	var c_data = dict.get("card_data", {})
	if c_id == 0:
		return null
	var saved_uid: Variant = dict.get("source_instance_uid", "")
	return RuntimeCard.new(c_id, c_data, saved_uid if saved_uid is String else "")

#region CardBuff的添加与消耗
# 添加单个 buff
func add_buff(buff: CardBuff) -> void:
	active_buffs.append(buff)
	stats_updated.emit()

# 消耗计时类 buff 的时间
func advance_time(delta: int) -> void:
	var needs_update = false
	for i in range(active_buffs.size() - 1, -1, -1):
		if active_buffs[i].tick_time(delta):
			active_buffs.remove_at(i)
			needs_update = true
	if needs_update:
		stats_updated.emit()

# 消耗一次计数类 buff 的次数
func consume_action_event() -> void:
	var needs_update = false
	for i in range(active_buffs.size() - 1, -1, -1):
		if active_buffs[i].tick_count():
			active_buffs.remove_at(i)
			needs_update = true
	if needs_update:
		stats_updated.emit()
#endregion

#region 让外部脚本读取数据
# 统一支付资源键恒为 action_points，与主分类无关。
func get_resource_type() -> String:
	return "action_points"

# 获取当前实际生效的 AP 费用（读取 action_cost 并应用合法费用 Buff，结果非负）。
func get_resource_cost() -> int:
	var base_res_cost := float(card_data.get("action_cost", 0.0))
	return maxi(0, _calculate_property("resource_cost", base_res_cost))

# 统一行动力费用的显式只读别名。
func get_action_cost() -> int:
	return get_resource_cost()

# 获取唯一主分类（ATTACK / DEFENSE / UTILITY）。
func get_category() -> int:
	return int(card_data.get("category", CardData.CardType.UTILITY))

# 查询是否拥有指定行为标签（比对内部稳定 StringName，兼容中英文输入归一）。
func has_tag(tag: StringName) -> bool:
	var canonical := CardData.normalize_tag(String(tag))
	if canonical == &"":
		return false
	var raw_tags: Variant = card_data.get("tags", [])
	if raw_tags is Array:
		for item in raw_tags:
			if StringName(String(item)) == canonical:
				return true
	return false

# 获取时间消耗
func get_time_cost() -> int:
	var base_time_cost = float(card_data.get("time_cost", 0.0))
	return _calculate_property("time_cost", base_time_cost)

# 获取伤害有效值（供行动生成与动态描述展示共用同一计算依据）
func get_damage() -> int:
	var base_damage := float(card_data.get("damage", 0.0))
	return _calculate_property("damage", base_damage)

# 获取行动名称（经统一格式化入口按当前语言解析，业务身份仍只使用 card_id）
func get_action_name() -> String:
	return TextFormatter.get_runtime_name(self)

# 获取优先级
func get_priority() -> int:
	var base_priority = float(card_data.get("priority", 1.0))
	return _calculate_property("priority", base_priority)
#endregion

# 让目标属性经历所有 buff 的计算并返回最终结果
func _calculate_property(
	property_name: String, # 要修改的属性
	base_value: float # 原本的数值
	) -> int:
	var relevant_buffs: Array[CardBuff] = []
	# 遍历所有已挂载的 buff
	for buff in active_buffs:
		if buff.target_property == property_name:
			relevant_buffs.append(buff)
	# 保底返回一个四舍五入的值
	if relevant_buffs.is_empty():
		return maxi(0, int(round(base_value)))
	# buff 排序：先设定，后加减，再乘除
	relevant_buffs.sort_custom(func(a, b): return a.mod_type < b.mod_type)
	# 按排好的 buff 进行调整
	var final_value = base_value
	for buff in relevant_buffs:
		final_value = buff.apply_modifier(final_value)
		
	# 返回运算结果
	return maxi(0, int(round(final_value)))

# 根据当前卡牌数据与 Buff 状态，生成提交给时间轴的 CombatAction
func create_action(source_id: String, target_id: String, current_timeline: int) -> CombatAction:
	var action = CombatAction.new()
	action.action_name = get_action_name()
	action.source_id = source_id
	action.target_id = target_id
	action.is_player = true
	action.is_player_attack = get_category() == CardData.CardType.ATTACK
	action.priority = get_priority()
	action.trigger_time = current_timeline + get_time_cost()

	# 1. 计算伤害效果并装配为负向 HP 变更（与展示共用 get_damage 计算依据）
	var final_damage := get_damage()
	if final_damage > 0:
		action.add_attribute_impact("hp", -float(final_damage))

	# 2. 计算护盾效果（若有）
	var base_shield = float(card_data.get("shield", 0))
	var final_shield = _calculate_property("shield", base_shield)
	if final_shield > 0:
		action.add_attribute_impact("shield", float(final_shield))

	# 效果资源只构造载荷，实际生效时机由 Timeline 和 Battle 决定。
	var effects: Variant = card_data.get("effects", [])
	if effects is Array:
		for effect in effects:
			if effect is CardEffect:
				effect.append_to_action(action)
			else:
				push_error("[RuntimeCard] 卡牌 %d 含无效效果，已跳过。" % card_id)
	else:
		push_error("[RuntimeCard] 卡牌 %d 的效果配置必须为数组。" % card_id)

	return action
