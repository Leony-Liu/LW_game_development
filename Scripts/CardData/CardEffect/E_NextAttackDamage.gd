## 配置下一次玩家攻击的一次性伤害增幅。
## 每次构造行动时生成独立 Buff，供 BattleManager 结算。
class_name E_NextAttackDamage
extends CardEffect

@export var operation: CardBuff.ModifierType = CardBuff.ModifierType.ADD
@export var amount: float = 0.0


# 校验增伤配置，将本行动结算后授予的 Buff 写入载荷。
func append_to_action(action: CombatAction) -> void:
	var is_valid_add := operation == CardBuff.ModifierType.ADD and amount > 0.0
	var is_valid_multiplier := operation == CardBuff.ModifierType.MULTIPLY and amount > 1.0
	if not is_finite(amount) or not (is_valid_add or is_valid_multiplier):
		push_error("[E_NextAttackDamage] 卡牌 %s 的下一次攻击增伤配置无效。" % action.action_name)
		return
	var buff := CardBuff.new("next_attack_damage", "damage", operation, amount, -1, 1)
	buff.source_name = action.action_name
	action.next_attack_buffs.append(buff)
