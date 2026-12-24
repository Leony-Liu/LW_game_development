## 展示单个正式掉落点的广告牌、完整拾取预览与范围提示，向 World 上报意图。
## 掉落点只记录待领取批次与只读展示数据，随身库存由远征协调器修改。
extends Node3D

signal interaction_requested

const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")

@export var item_id: StringName
@export var quantity: int = 1
@export var visual_texture: Texture2D:
	set(value):
		visual_texture = value
		if is_node_ready():
			_refresh_visual()
var loot_view: Contracts.ExpeditionLootView:
	set(value):
		loot_view = value
		if value != null:
			item_id = value.content_id
			quantity = value.quantity
			visual_texture = value.icon
		if is_node_ready():
			_refresh_visual()

@onready var _sprite: Sprite3D = $Visual
@onready var _area: Area3D = $InteractionArea
@onready var _prompt: Label3D = $Prompt

var _placeholder_texture: Texture2D
var _placeholder_pixel_size: float
var _player: CharacterBody3D
var _request_pending := false
var _claimed := false
var _preview: Contracts.ExpeditionLootPickupPreview
var _status_message := ""


# 保存占位贴图，允许同一场景实例替换显示素材。
func _ready() -> void:
	_placeholder_texture = _sprite.texture
	_placeholder_pixel_size = _sprite.pixel_size
	_refresh_visual()


# 更新显示贴图，图标缺失时继续使用占位图。
func _refresh_visual() -> void:
	_sprite.texture = visual_texture if visual_texture != null else _placeholder_texture
	# 按占位图尺寸缩放，替换高分辨率贴图时保持掉落物的场景大小。
	if _sprite.texture != null and _placeholder_texture != null:
		var natural_size := maxf(_sprite.texture.get_width(), _sprite.texture.get_height())
		var reference_size := maxf(_placeholder_texture.get_width(), _placeholder_texture.get_height())
		_sprite.pixel_size = _placeholder_pixel_size * reference_size / maxf(natural_size, 1.0)


# 返回本掉落点携带的正式展示数据，供协调器构造拾取预览。
func get_loot_view() -> Contracts.ExpeditionLootView:
	return loot_view


# 由 World 指定 F 键当前目标；失焦时清除上次失败提示。
func configure_interaction(
	player: CharacterBody3D, enabled: bool,
	preview: Contracts.ExpeditionLootPickupPreview = null
) -> void:
	_player = player if enabled else null
	if not enabled:
		_prompt.visible = false
		_status_message = ""
		_prompt.text = "F - 拾取"
		return
	if preview != null:
		_preview = preview
	_prompt.visible = true
	_refresh_prompt()


# 当前目标必须仍有正式物品、未领取且与真实玩家物理重叠。
func is_player_in_range(player: CharacterBody3D) -> bool:
	return (
		item_id != &"" and quantity > 0 and not _claimed
		and not is_queued_for_deletion() and is_inside_tree()
		and is_instance_valid(player) and _area.overlaps_body(player)
	)


# 在同步处理期间锁住同一掉落点，避免重复发出请求。
func request_interaction() -> void:
	if _request_pending or not is_player_in_range(_player):
		return
	_request_pending = true
	interaction_requested.emit()
	_request_pending = false


# 只允许在本次有效 F 请求处理期间提交拾取结果。
func is_claim_pending() -> bool:
	return _request_pending and not _claimed


# 入包成功后立即撤销交互，再安排节点移除。
func mark_claimed() -> void:
	if not is_claim_pending():
		return
	_claimed = true
	configure_interaction(null, false)
	hide()
	queue_free()


# 在当前目标提示里反馈拒绝原因，保留地上的物品。
func show_status(message: String) -> void:
	_status_message = message
	_refresh_prompt()


# 提示同时展示名称、单重、全部单件产出、随身承重与 F 操作。
func _refresh_prompt() -> void:
	var lines := PackedStringArray()
	if not _status_message.is_empty():
		lines.append(_status_message)
	if _preview != null and _preview.loot != null:
		var view := _preview.loot
		lines.append(view.display_name)
		lines.append("单件重量：%s kg" % _kg(view.weight_grams))
		lines.append("单件分解：%s" % view.get_yield_summary())
		lines.append("随身承重：%s / %s kg" % [
			_kg(_preview.carried_weight_grams), _kg(_preview.carried_limit_grams)
		])
	elif loot_view != null:
		lines.append(loot_view.display_name)
		lines.append("单件重量：%s kg" % _kg(loot_view.weight_grams))
		lines.append("单件分解：%s" % loot_view.get_yield_summary())
	lines.append("F - 拾取")
	_prompt.text = "\n".join(lines)


# 使用千克显示重量，内部仍使用整数克并省略无意义尾零。
func _kg(grams: int) -> String:
	return String.num(grams / 1000.0, 3).trim_suffix(".0")
