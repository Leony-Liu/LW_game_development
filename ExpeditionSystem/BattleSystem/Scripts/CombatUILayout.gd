## 战斗 UI 调试布局参数快照契约：51 个固定字段（含单一行动力菱形与恢复进度条布局参数）及范围。
## 纯数据对象：不查询游戏状态、不操作节点、不访问修改器或管理器。
class_name CombatUILayout
extends RefCounted

const ORDERED_IDS := [
	"player_group_x", "player_group_y", "player_group_scale",
	"player_hp_x", "player_hp_y", "player_hp_scale", "player_hp_text_x", "player_hp_text_y",
	"action_points_x", "action_points_y", "action_points_scale", "action_points_gap",
	"recovery_bar_x", "recovery_bar_y", "recovery_bar_width", "recovery_bar_height",
	"enemy_hp_x", "enemy_hp_y", "enemy_hp_scale", "enemy_hp_text_x", "enemy_hp_text_y",
	"intent_x", "intent_y", "intent_scale", "intent_gap",
	"hand_x", "hand_y", "hand_scale", "hand_gap", "hand_left", "hand_right", "hand_bottom",
	"draw_x", "draw_y", "draw_scale", "discard_x", "discard_y", "discard_scale",
	"advance_x", "advance_y", "advance_scale",
	"quickbar_x", "quickbar_y", "quickbar_scale", "quickbar_gap",
	"intent_tip_x", "intent_tip_y", "intent_tip_width",
	"slot_tip_x", "slot_tip_y", "slot_tip_width",
]

const SCALE_IDS := [
	"player_group_scale", "player_hp_scale", "action_points_scale",
	"enemy_hp_scale", "intent_scale", "hand_scale",
	"draw_scale", "discard_scale", "advance_scale", "quickbar_scale",
]

const HAND_IDS := ["hand_x", "hand_y", "hand_scale", "hand_gap", "hand_left", "hand_right", "hand_bottom"]

const ACTION_POINT_IDS := ["action_points_x", "action_points_y", "action_points_scale", "action_points_gap"]
const RECOVERY_BAR_IDS := ["recovery_bar_x", "recovery_bar_y", "recovery_bar_width", "recovery_bar_height"]

# 旧战斗 UI 布局预设中 stamina 字段到新 AP 字段的显式映射；旧 mana 字段直接忽略。
const LEGACY_STAMINA_TO_AP := {
	"action_points_x": "stamina_x",
	"action_points_y": "stamina_y",
	"action_points_scale": "stamina_scale",
	"action_points_gap": "stamina_gap",
}
const LEGACY_IGNORED_IDS := ["mana_x", "mana_y", "mana_scale", "mana_gap"]

const RANGES := {
	"player_group_x": Vector2(-1000.0, 1000.0), "player_group_y": Vector2(-600.0, 600.0), "player_group_scale": Vector2(0.25, 2.0),
	"player_hp_x": Vector2(-1000.0, 1000.0), "player_hp_y": Vector2(-600.0, 600.0), "player_hp_scale": Vector2(0.25, 2.0),
	"player_hp_text_x": Vector2(-300.0, 300.0), "player_hp_text_y": Vector2(-200.0, 200.0),
	"action_points_x": Vector2(-1000.0, 1000.0), "action_points_y": Vector2(-600.0, 600.0), "action_points_scale": Vector2(0.25, 2.5), "action_points_gap": Vector2(0.0, 100.0),
	"recovery_bar_x": Vector2(-500.0, 500.0), "recovery_bar_y": Vector2(-500.0, 500.0), "recovery_bar_width": Vector2(40.0, 1200.0), "recovery_bar_height": Vector2(2.0, 40.0),
	"enemy_hp_x": Vector2(-1000.0, 1000.0), "enemy_hp_y": Vector2(-600.0, 600.0), "enemy_hp_scale": Vector2(0.25, 2.0),
	"enemy_hp_text_x": Vector2(-300.0, 300.0), "enemy_hp_text_y": Vector2(-200.0, 200.0),
	"intent_x": Vector2(-1000.0, 1000.0), "intent_y": Vector2(-600.0, 600.0), "intent_scale": Vector2(0.25, 2.5), "intent_gap": Vector2(0.0, 100.0),
	"hand_x": Vector2(-1000.0, 1000.0), "hand_y": Vector2(-600.0, 600.0), "hand_scale": Vector2(0.3, 1.5), "hand_gap": Vector2(-100.0, 100.0),
	"hand_left": Vector2(0.0, 1000.0), "hand_right": Vector2(0.0, 1000.0), "hand_bottom": Vector2(0.0, 500.0),
	"draw_x": Vector2(-1000.0, 1000.0), "draw_y": Vector2(-600.0, 600.0), "draw_scale": Vector2(0.25, 2.0),
	"discard_x": Vector2(-1000.0, 1000.0), "discard_y": Vector2(-600.0, 600.0), "discard_scale": Vector2(0.25, 2.0),
	"advance_x": Vector2(-1000.0, 1000.0), "advance_y": Vector2(-600.0, 600.0), "advance_scale": Vector2(0.25, 2.0),
	"quickbar_x": Vector2(-1000.0, 1000.0), "quickbar_y": Vector2(-600.0, 600.0), "quickbar_scale": Vector2(0.25, 2.0), "quickbar_gap": Vector2(0.0, 100.0),
	"intent_tip_x": Vector2(-500.0, 500.0), "intent_tip_y": Vector2(-500.0, 500.0), "intent_tip_width": Vector2(120.0, 1000.0),
	"slot_tip_x": Vector2(-500.0, 500.0), "slot_tip_y": Vector2(-500.0, 500.0), "slot_tip_width": Vector2(120.0, 1000.0),
}

var player_group_x: float = 0.0
var player_group_y: float = 0.0
var player_group_scale: float = 1.0
var player_hp_x: float = 0.0
var player_hp_y: float = 0.0
var player_hp_scale: float = 1.0
var player_hp_text_x: float = 0.0
var player_hp_text_y: float = 0.0
var action_points_x: float = 0.0
var action_points_y: float = 0.0
var action_points_scale: float = 1.0
var action_points_gap: float = 10.0
var recovery_bar_x: float = 0.0
var recovery_bar_y: float = 0.0
var recovery_bar_width: float = 360.0
var recovery_bar_height: float = 6.0
var enemy_hp_x: float = 0.0
var enemy_hp_y: float = 0.0
var enemy_hp_scale: float = 1.0
var enemy_hp_text_x: float = 0.0
var enemy_hp_text_y: float = 0.0
var intent_x: float = 0.0
var intent_y: float = 0.0
var intent_scale: float = 1.0
var intent_gap: float = 16.0
var hand_x: float = 0.0
var hand_y: float = 0.0
var hand_scale: float = 0.9
var hand_gap: float = 1.0
var hand_left: float = 0.0
var hand_right: float = 0.0
var hand_bottom: float = 0.0
var draw_x: float = 0.0
var draw_y: float = 0.0
var draw_scale: float = 1.0
var discard_x: float = 0.0
var discard_y: float = 0.0
var discard_scale: float = 1.0
var advance_x: float = 0.0
var advance_y: float = 0.0
var advance_scale: float = 1.0
var quickbar_x: float = 0.0
var quickbar_y: float = 0.0
var quickbar_scale: float = 1.0
var quickbar_gap: float = 8.0
var intent_tip_x: float = 0.0
var intent_tip_y: float = 0.0
var intent_tip_width: float = 190.0
var slot_tip_x: float = 0.0
var slot_tip_y: float = 0.0
var slot_tip_width: float = 276.0


# 返回按清单顺序排列的全部参数 ID 独立副本。
static func field_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(ORDERED_IDS)
	return ids


# 返回独立布局副本，不共享可变引用。
func duplicate_layout() -> CombatUILayout:
	var copy := CombatUILayout.new()
	for id: String in ORDERED_IDS:
		copy.set(id, get(id))
	return copy


# 校验全部字段有限、处于批准调试范围且步进参数为整数值。
func is_valid() -> bool:
	for id: String in ORDERED_IDS:
		if not is_valid_field_value(id, get(id)):
			return false
	return true


# 单字段有效性校验，供布局和调参模型共用同一范围边界。
static func is_valid_field_value(id: String, raw: Variant) -> bool:
	if not RANGES.has(id) or typeof(raw) not in [TYPE_INT, TYPE_FLOAT]:
		return false
	var value := float(raw)
	if not is_finite(value):
		return false
	var bounds: Vector2 = RANGES[id]
	if value < bounds.x - 0.00001 or value > bounds.y + 0.00001:
		return false
	if not SCALE_IDS.has(id) and absf(value - roundf(value)) > 0.0001:
		return false
	return true


# 转换为独立的基础数值字典，键为固定参数 ID。
func to_values() -> Dictionary:
	var values := {}
	for id: String in ORDERED_IDS:
		values[id] = float(get(id))
	return values


# 将已校验的基础数值字典转换为布局对象；缺字段、未知字段或非法值返回 null。
static func from_values(values: Dictionary) -> CombatUILayout:
	if values == null or values.size() != ORDERED_IDS.size():
		return null
	var layout := CombatUILayout.new()
	for id: String in ORDERED_IDS:
		if not values.has(id) or not is_valid_field_value(id, values[id]):
			return null
		layout.set(id, float(values[id]))
	return layout


# 将手牌分组字段从另一布局快照复制到本对象。
func copy_hand_from(other: CombatUILayout) -> void:
	if other == null:
		return
	for id: String in HAND_IDS:
		set(id, other.get(id))
