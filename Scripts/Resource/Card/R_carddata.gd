## 卡牌静态模板 Resource：保存共享的主分类、行为标签、AP 费用、基础数值、翻译键与效果配置。
## 只作为静态定义使用，不写入玩家实例 UID、临时 Buff 或战斗内状态；非导出旧字段仅供历史 .tres 对照。
extends Resource
class_name CardData

# 正式主分类：攻击 / 防御 / 功能。费用支付与本枚举完全解耦。
enum CardType {
	ATTACK,
	DEFENSE,
	UTILITY,
}

# 主分类中英文输入到正式枚举的集中映射（键为小写英文或中文原文）。
const CATEGORY_ALIASES := {
	"attack": CardType.ATTACK,
	"攻击": CardType.ATTACK,
	"defense": CardType.DEFENSE,
	"防御": CardType.DEFENSE,
	"utility": CardType.UTILITY,
	"功能": CardType.UTILITY,
}

# 14 个已批准行为标签：中文或英文标识归一为唯一内部 StringName。
const TAG_ALIASES := {
	"武器攻击": &"WEAPON_ATTACK",
	"weapon_attack": &"WEAPON_ATTACK",
	"快速": &"FAST",
	"fast": &"FAST",
	"重型": &"HEAVY",
	"heavy": &"HEAVY",
	"多段": &"MULTI_HIT",
	"multi_hit": &"MULTI_HIT",
	"格挡": &"BLOCK",
	"block": &"BLOCK",
	"闪避": &"DODGE",
	"dodge": &"DODGE",
	"反击": &"COUNTER",
	"counter": &"COUNTER",
	"增伤": &"DAMAGE_BOOST",
	"damage_boost": &"DAMAGE_BOOST",
	"下一击": &"NEXT_ATTACK",
	"next_attack": &"NEXT_ATTACK",
	"减费": &"COST_REDUCTION",
	"cost_reduction": &"COST_REDUCTION",
	"减时": &"TIME_REDUCTION",
	"time_reduction": &"TIME_REDUCTION",
	"抽牌": &"DRAW",
	"draw": &"DRAW",
	"弃牌": &"DISCARD",
	"discard": &"DISCARD",
	"姿态": &"STANCE",
	"stance": &"STANCE",
}

@export_category("基本信息")
## 永久模板 ID
@export var id : int
## 名称（历史兼容字段：由正式语言表简体中文派生，展示优先走 name_key）
@export var name : String
## 统一行动力（AP）费用
@export var action_cost : int = 0
## 唯一主分类（攻击 / 防御 / 功能）
@export var category: CardType = CardType.ATTACK
## 行为标签集合（内部稳定 StringName，元素间独立数组）
@export var tags: Array[StringName] = []
## 造成的伤害
@export var damage : int
## 推进的时间
@export var time_cost : int
## 执行优先级
@export var priority : int
## 描述（历史兼容字段：由正式语言表派生并代入参数后的中文文本，展示优先走 description_key）
@export_multiline var description: String
## 稳定内容标识（来自 cards.csv 的 key，不随显示名称或语言变化）
@export var content_key: String = ""
## 名称翻译键（由 content_key 统一推导为 card.<key>.name）
@export var name_key: String = ""
## 描述翻译键（由 content_key 统一推导为 card.<key>.description）
@export var description_key: String = ""
## 这张卡拥有的效果
@export var effects: Array[CardEffect] = []

# 以下非导出字段仅供旧 .tres 资源反序列化与迁移对照测试读取；CSV 与正式战斗路径绝不读写。
var card_type: int = 0
var stamina_cost: int = 0
var mana_cost: int = 0


# 将中英文主分类输入归一为正式 CardType；未知返回 -1。
static func normalize_category(raw: String) -> int:
	var key := raw.strip_edges().to_lower()
	if key.is_empty():
		return -1
	return int(CATEGORY_ALIASES.get(key, -1))


# 将中文或英文标签输入归一为内部稳定 StringName；未知返回 &""。
static func normalize_tag(raw: String) -> StringName:
	var key := raw.strip_edges().to_lower()
	if key.is_empty() or not TAG_ALIASES.has(key):
		return &""
	return TAG_ALIASES[key]


# 解析竖线分隔的标签字段：空字段合法，去外围空白，拒绝未知标签、重复标签与空片段。
static func parse_tags_csv(raw: String) -> Dictionary:
	if raw.strip_edges().is_empty():
		return {"ok": true, "tags": ([] as Array[StringName]), "error": ""}
	var parsed_tags: Array[StringName] = []
	var seen: Dictionary = {}
	for segment in raw.split("|", true):
		var part := segment.strip_edges()
		if part.is_empty():
			return {"ok": false, "tags": ([] as Array[StringName]), "error": "标签列表含空白片段（不允许 || 或首尾多余 |）"}
		var canonical := normalize_tag(part)
		if canonical == &"":
			return {"ok": false, "tags": ([] as Array[StringName]), "error": "未知行为标签：%s" % part}
		if seen.has(canonical):
			return {"ok": false, "tags": ([] as Array[StringName]), "error": "标签归一化后重复：%s（%s）" % [part, String(canonical)]}
		seen[canonical] = true
		parsed_tags.append(canonical)
	return {"ok": true, "tags": parsed_tags, "error": ""}


# 查询是否拥有指定行为标签（兼容中英文标签名输入，内部比对稳定 StringName）。
func has_tag(tag: StringName) -> bool:
	var canonical := normalize_tag(String(tag))
	return canonical != &"" and tags.has(canonical)


# 仅供旧 .tres 对照的显式语义映射：原 Attack(0)→ATTACK，原 Skill(1)/Power(2)→UTILITY，绝不直接强转新枚举。
static func legacy_category_from_old_type(old_type: int) -> int:
	return CardType.ATTACK if old_type == 0 else CardType.UTILITY


# 仅供旧 .tres 对照读取原型实际支付费用：旧 Attack 取 stamina，旧 Skill/Power 取 mana。
static func legacy_cost_from_old_fields(old_type: int, old_stamina: int, old_mana: int) -> int:
	return old_stamina if old_type == 0 else old_mana


# 执行效果数组内的所有卡牌效果脚本
func play(source, target):
	for effect in effects:
		effect.execute(source, target)
