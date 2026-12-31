## 管理单张卡牌的展示、交互状态与请求生命周期。
## 系统锁独立于动画状态保存，动画完成不能擅自恢复交互。
extends Control
class_name CardLogic

const TextFormatter = preload("res://Scripts/CardData/CardTextFormatter.gd")

# 定义卡牌 UI 当前所处的交互状态。
enum CardState {
	DRAWING,
	IDLE,
	REQUESTING_PLAY,
	REQUESTING_DISCARD,
	EXITING
}

#region 节点引用
# 左上角费用容器，所有牌共用白色数字。
@export var cost_digits: Control
# 保存名称文本节点。
@export var name_label: Label
# 保存描述文本节点。
@export var description: Label
# 可选类型文本，精简卡面默认隐藏。
@export var type_label: Label
# 静态展示复用卡面，不启用战斗输入或抽牌动画。
@export var presentation_only: bool = false
# 保存输入组件。
@export var interaction: Node
# 保存动画组件。
@export var animation: Node
#endregion

# 请求上层判断当前卡牌能否出牌。
signal card_played_request(runtime_card: RuntimeCard)
# 请求上层判断当前卡牌能否弃牌。
signal card_discarded_request(runtime_card: RuntimeCard)
# 卡牌离场动画完成后通知手牌容器删除节点。
signal exit_finished(runtime_card: RuntimeCard)
signal hover_changed(runtime_card: RuntimeCard, hovered: bool)
signal hovered_stats_updated(runtime_card: RuntimeCard)

# 保存当前 UI 对应的 RuntimeCard。
var runtime_card: RuntimeCard
# 保存静态展示模板引用，供语言切换通知直接重算文本，不创建实例。
var _displayed_card_data: CardData = null
# 保存当前卡牌 UI 状态。
var state: CardState = CardState.DRAWING
# 保存鼠标当前是否位于卡牌范围。
var is_hovered: bool = false
var _is_system_locked: bool = false
var _discard_mode_active: bool = false
@onready var _cost_label: Label = cost_digits.get_node("Digit")
@onready var _name_size := name_label.get_theme_font_size("font_size")
@onready var _description_size := description.get_theme_font_size("font_size")
# 保留兼容属性并通过状态判断是否锁定。
var is_locked: bool:
	get:
		return state != CardState.IDLE

# 初始化组件并准备抽牌动画。
func _ready() -> void:
	animation.setup(self, %Visuals)
	resized.connect(_fit_card_text)
	if presentation_only:
		return
	animation.prepare_draw()
	
	interaction.setup(self)
	interaction.set_enabled(false)
	
	interaction.hover_started.connect(_on_hover_started)
	interaction.hover_ended.connect(_on_hover_ended)
	interaction.left_clicked.connect(_on_left_clicked)
	interaction.right_clicked.connect(_on_right_clicked)
	
	animation.draw_finished.connect(_on_draw_finished)
	animation.exit_finished.connect(_on_exit_animation_finished)

# 注入 RuntimeCard 并在布局完成后播放抽牌动画。
func setup(in_runtime_card: RuntimeCard) -> void:
	runtime_card = in_runtime_card
	_displayed_card_data = null
	if not runtime_card.stats_updated.is_connected(_update_visuals):
		runtime_card.stats_updated.connect(_update_visuals)
	_update_visuals()
	
	# 等待 HBoxContainer 完成 Card 的最终尺寸和排版。
	await get_tree().process_frame
	
	if not is_instance_valid(self):
		return
	
	animation.initialize_transform()
	animation.play_draw()

# 直接展示持久实例的模板，不创建 RuntimeCard 或改写实例数据。
func display_instance(card: CardInstance) -> void:
	if not presentation_only:
		push_error("[CardLogic] 静态展示失败：必须启用 presentation_only。")
		return
	if card.card_data == null:
		_displayed_card_data = null
		name_label.text = "模板不可用（ID %d）" % card.card_id
		description.text = ""
		cost_digits.hide()
		if type_label != null:
			type_label.text = ""
		return
	display_card_data(card.card_data)

# 候选仅展示静态模板，不创建 CardInstance 或 RuntimeCard。
func display_card_data(data: CardData) -> void:
	if not presentation_only or data == null:
		push_error("[CardLogic] 模板展示失败：需要静态展示模式和有效 CardData。")
		return
	_displayed_card_data = data
	var cost := maxi(data.action_cost, 0)
	var text_data := TextFormatter.format_static_card(data)
	_display_data(str(text_data["name"]), str(text_data["description"]), cost, data.category)

# 静态和战斗卡面共用名称、效果和白色费用；换行交给 Label 自动换行与翻译文本显式换行。
func _display_data(card_name: String, card_description: String, cost: int, card_type: int) -> void:
	name_label.text = card_name
	description.text = card_description
	if type_label != null:
		type_label.text = CardData.CardType.find_key(card_type)
	_cost_label.text = str(cost)
	cost_digits.show()
	_fit_card_text()

# 按卡面逻辑尺寸分配空间，避免多语言切换或动态数值改变后沿用缩小的字号。
func _fit_card_text() -> void:
	var title := name_label.get_parent() as MarginContainer
	var body := description.get_parent() as MarginContainer
	var cost := cost_digits.get_parent() as MarginContainer
	_fit_label(name_label, _name_size, title.custom_minimum_size.y)
	var available := size.y - cost.get_combined_minimum_size().y - title.custom_minimum_size.y
	if type_label != null and type_label.get_parent().visible:
		available -= type_label.get_parent().get_combined_minimum_size().y
	_fit_label(description, _description_size, available)

# 使用 Label 实际换行和字体度量，二分寻找满足行数与高度限制的最大字号。
func _fit_label(label: Label, original: int, height: float) -> void:
	var margin := label.get_parent() as MarginContainer
	var width := size.x - margin.get_theme_constant("margin_left") - margin.get_theme_constant("margin_right")
	height -= margin.get_theme_constant("margin_top") + margin.get_theme_constant("margin_bottom")
	if width <= 0 or height <= 0:
		return
	label.size.x = width
	var low := 1
	var high := original
	var candidate := original
	while low <= high:
		label.add_theme_font_size_override("font_size", candidate)
		var fits_lines := label.max_lines_visible < 0 or label.get_line_count() <= label.max_lines_visible
		if fits_lines and label.get_minimum_size().y <= height:
			if candidate == original:
				return
			low = candidate + 1
		else:
			high = candidate - 1
		candidate = (low + high) >> 1
	label.add_theme_font_size_override("font_size", maxi(1, high))

# 按战斗实例刷新当前有效数值与本地化文本，保留悬停预告通知。
func _update_visuals() -> void:
	if not runtime_card:
		return
	var text_data := TextFormatter.format_runtime_card(runtime_card)
	_display_data(
		str(text_data["name"]),
		str(text_data["description"]),
		runtime_card.get_resource_cost(),
		runtime_card.get_category()
	)
	if is_hovered and state == CardState.IDLE:
		hovered_stats_updated.emit(runtime_card)

# 语言切换时 Godot 原生广播该通知，直接按原模板/RuntimeCard 重算文本而不重建实例或重复连信号。
func _notification(what: int) -> void:
	if what != NOTIFICATION_TRANSLATION_CHANGED:
		return
	if not is_node_ready() or not is_instance_valid(name_label) or not is_instance_valid(description):
		return
	if runtime_card != null:
		_update_visuals()
	elif _displayed_card_data != null and presentation_only:
		display_card_data(_displayed_card_data)

#region 交互触发
# 左键按当前手牌模式发送请求并等待上层确认。
func _on_left_clicked() -> void:
	if state != CardState.IDLE:
		return
	if _discard_mode_active:
		_on_right_clicked()
		return
	state = CardState.REQUESTING_PLAY
	_clear_hover_for_action()
	interaction.set_enabled(false)
	
	card_played_request.emit(runtime_card)

# 右键只发送弃牌请求并等待上层确认。
func _on_right_clicked() -> void:
	if state != CardState.IDLE:
		return
	
	state = CardState.REQUESTING_DISCARD
	_clear_hover_for_action()
	interaction.set_enabled(false)
	
	card_discarded_request.emit(runtime_card)

# 鼠标进入时开始播放 Visuals 悬浮动画。
func _on_hover_started() -> void:
	if state != CardState.IDLE:
		return
	
	is_hovered = true
	animation.play_hover_enter()
	hover_changed.emit(runtime_card, true)
	if _discard_mode_active:
		animation.set_discard_target(true)

# 鼠标离开时恢复 Visuals 默认状态。
func _on_hover_ended() -> void:
	if state != CardState.IDLE:
		return
	
	is_hovered = false
	animation.set_discard_target(false)
	animation.play_hover_exit()
	hover_changed.emit(runtime_card, false)


# 卡牌进入操作流程时立即撤销悬停预览。
func _clear_hover_for_action() -> void:
	if is_hovered:
		is_hovered = false
		hover_changed.emit(runtime_card, false)
#endregion

#region 动画触发
# 上层确认出牌成功后进入离场态；即使无离场动画也补发离场通知，保证节点与状态收口。
func confirm_play() -> bool:
	if state != CardState.REQUESTING_PLAY and state != CardState.IDLE:
		return false

	state = CardState.EXITING
	_clear_hover_for_action()
	if not animation.play_card_played():
		exit_finished.emit.call_deferred(runtime_card)
	return true

# 上层确认弃牌成功后进入离场态；支持直接业务调用与卡面点击，缺动画时补发离场通知。
func confirm_discard() -> bool:
	if state != CardState.REQUESTING_DISCARD and state != CardState.IDLE:
		return false

	state = CardState.EXITING
	_clear_hover_for_action()
	animation.set_discard_target(false)
	animation.play_discard()
	if not bool(animation.get("is_transform_initialized")):
		exit_finished.emit.call_deferred(runtime_card)
	return true

# 上层拒绝请求后恢复交互并播放错误反馈。
func reject_action() -> void:
	if state != CardState.REQUESTING_PLAY and state != CardState.REQUESTING_DISCARD:
		return
	
	animation.cancel_action_and_restore()
	
	state = CardState.IDLE
	interaction.set_enabled(not _is_system_locked)
	
	is_hovered = get_global_rect().has_point(
		get_global_mouse_position()
	)
	
	if _discard_mode_active:
		animation.set_discard_target(is_hovered)
	else:
		animation.play_error_feedback()
	
	if is_hovered:
		animation.play_hover_enter()
		if _discard_mode_active:
			animation.set_discard_target(true)
		hover_changed.emit(runtime_card, true)
	else:
		animation.play_hover_exit()

# 抽牌完成后进入正常交互状态。
func _on_draw_finished() -> void:
	if state != CardState.DRAWING:
		return
	
	state = CardState.IDLE
	interaction.set_enabled(not _is_system_locked)
	
	is_hovered = get_global_rect().has_point(
		get_global_mouse_position()
	)
	
	if is_hovered:
		animation.play_hover_enter()
		hover_changed.emit(runtime_card, true)

# 离场动画完成后通知 PlayerHandDeck 删除卡牌。
func _on_exit_animation_finished() -> void:
	if state != CardState.EXITING:
		return
	
	exit_finished.emit(runtime_card)

# Hover 状态下使用 Card 本地坐标计算鼠标旋转。
func _process(delta: float) -> void:
	if state != CardState.IDLE or not is_hovered:
		return
	
	if size.x <= 0.0:
		return
	
	var local_mouse_x := get_local_mouse_position().x
	var offset_x := local_mouse_x - size.x * 0.5
	
	animation.update_dynamic_rotation(
		delta,
		offset_x,
		size.x
	)
#endregion

# 接收系统锁并保留状态，避免动画结束时错误解锁。
func set_system_lock(locked: bool) -> void:
	_is_system_locked = locked
	if locked and is_hovered:
		is_hovered = false
		hover_changed.emit(runtime_card, false)
	if state == CardState.IDLE:
		interaction.set_enabled(not locked)


# 手牌视图下发模式时只切换本卡的显示与左键含义。
func set_discard_mode(active: bool) -> void:
	_discard_mode_active = active
	animation.set_discard_target(active and state == CardState.IDLE and is_hovered)
