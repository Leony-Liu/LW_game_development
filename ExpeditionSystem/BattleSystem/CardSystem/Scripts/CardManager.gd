## 管理 Battle 内抽牌堆、手牌与弃牌堆。
## 负责初始化、流转与 Buff，并向 BattleManager 返回启动结果。
class_name CardManager
extends Control

const CombatUILayoutType = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatUILayout.gd")

# 绑定手牌展示节点
@export var player_hand_deck: PlayerHandDeck
# 手牌上限（主动补牌补到此上限）
@export var hand_limit: int = 5
# 战斗开始起手抽牌数量（与主动补牌目标解耦）
@export var initial_hand_size: int = 5

#region 向上汇报信号
signal deck_initialized(deck_size: int)
signal card_drawn(runtime_card: RuntimeCard)
signal card_play_requested(runtime_card: RuntimeCard)
signal card_played(runtime_card: RuntimeCard)
signal card_play_presentation_completed(runtime_card: RuntimeCard)
# 主动弃牌意图向上提交 BattleManager 仲裁费用，不直接本地扣费
signal card_discard_requested(runtime_card: RuntimeCard)
# 卡牌已进入弃牌堆的通知（正常出牌、主动弃牌均会发出，不用于扣费）
signal card_discarded(runtime_card: RuntimeCard)
signal discard_shuffled_into_draw(shuffled_amount: int)
signal hand_pile_cleared()
signal discard_empty_area_clicked
signal card_hover_changed(runtime_card: RuntimeCard)
signal hand_layout_metrics_changed(metrics: Dictionary)
#endregion

var draw_pile: Array[RuntimeCard] = []
var hand_pile: Array[RuntimeCard] = []
var discard_pile: Array[RuntimeCard] = []

# 校验必需手牌节点并连接信号。
func _ready() -> void:
	if not validate_configuration():
		return
	player_hand_deck.card_play_requested.connect(_on_hand_deck_card_play_requested)
	player_hand_deck.card_play_exit_finished.connect(_on_card_play_exit_finished)
	player_hand_deck.card_discard_requested.connect(_on_hand_deck_card_discard_requested)
	player_hand_deck.card_hover_changed.connect(card_hover_changed.emit)
	if not player_hand_deck.hand_layout_metrics_changed.is_connected(_on_hand_layout_metrics_changed):
		player_hand_deck.hand_layout_metrics_changed.connect(_on_hand_layout_metrics_changed)


# 以下调试手牌布局方法只转发给手牌组件，不改动牌堆或卡牌逻辑。
func get_hand_layout_defaults() -> CombatUILayoutType:
	if not OS.is_debug_build() or not is_instance_valid(player_hand_deck):
		return null
	return player_hand_deck.get_hand_layout_defaults()


func can_apply_hand_layout(layout: CombatUILayoutType) -> bool:
	if not OS.is_debug_build() or not is_instance_valid(player_hand_deck):
		return false
	return player_hand_deck.can_apply_hand_layout(layout)


func apply_hand_layout(layout: CombatUILayoutType) -> bool:
	if not OS.is_debug_build() or not is_instance_valid(player_hand_deck):
		return false
	return player_hand_deck.apply_hand_layout(layout)


func get_hand_layout_metrics() -> Dictionary:
	if not is_instance_valid(player_hand_deck):
		return {}
	return player_hand_deck.get_hand_layout_metrics()


func _on_hand_layout_metrics_changed(metrics: Dictionary) -> void:
	hand_layout_metrics_changed.emit(metrics.duplicate())


# 仅将下方手牌区的空白左键点击上报给战斗协调器。
func _gui_input(event: InputEvent) -> void:
	if not player_hand_deck.is_discard_mode_active:
		return
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	var hand_top := player_hand_deck.get_global_rect().position.y
	if click.global_position.y < maxf(0.0, hand_top - 80.0):
		return
	for child in player_hand_deck.get_children():
		if child is CardLogic and child.get_global_rect().has_point(click.global_position):
			return
	discard_empty_area_clicked.emit()
	accept_event()


# 校验必需手牌视图及卡牌场景，失败时不继续装配。
func validate_configuration() -> bool:
	if not player_hand_deck is PlayerHandDeck:
		push_error("CardManager: 缺少必需的 PlayerHandDeck 引用。")
		return false
	var hand_deck := player_hand_deck as PlayerHandDeck
	if hand_deck.card_scene == null:
		push_error("CardManager: PlayerHandDeck 缺少必需的 card_scene。")
		return false
	if not _is_card_scene_valid(hand_deck.card_scene):
		push_error("CardManager: card_scene 根节点必须使用 CardLogic。")
		return false
	return true


# 在不修改牌堆或 UI 的前提下校验初始化输入。
func can_initialize(player_deck: Array[RuntimeCard]) -> bool:
	if not validate_configuration():
		return false
	for runtime_card in player_deck:
		if runtime_card == null:
			push_error("CardManager: 玩家运行时牌组包含空卡牌。")
			return false
	return true


# 接收协调器的输入锁指令，再下发给自有手牌视图。
func set_input_locked(is_locked: bool) -> void:
	if player_hand_deck == null:
		push_error("CardManager: 缺少必需的 PlayerHandDeck，无法设置输入锁。")
		return
	player_hand_deck.set_input_locked(is_locked)


# 无需入树即可校验卡牌场景根节点类型。
func _is_card_scene_valid(card_scene: PackedScene) -> bool:
	if card_scene == null:
		return false
	var preview := card_scene.instantiate()
	var is_valid := preview is CardLogic
	preview.free()
	return is_valid


# 初始化牌堆并补齐手牌，成功完成时返回 true。
func initialize(player_deck: Array[RuntimeCard]) -> bool:
	if not can_initialize(player_deck):
		return false

	# 清空三个牌堆
	draw_pile.clear()
	hand_pile.clear()
	discard_pile.clear()
	# 旧卡牌表现必须先移除，再生成新战斗的起手牌。
	(player_hand_deck as PlayerHandDeck).clear_hand_visuals()
	
	# 直接接收外界生成好的 RuntimeCard 实例数组作为抽牌堆
	draw_pile = player_deck.duplicate()
			
	draw_pile.shuffle()                 
	deck_initialized.emit(draw_pile.size())
	print("已成功初始化卡牌系统，牌堆数量：", draw_pile.size())
	draw_initial_hand()
	return true

# 开战起手抽 initial_hand_size（不超过 hand_limit），不收取主动补牌费用。
func draw_initial_hand() -> int:
	return draw_cards(mini(initial_hand_size, hand_limit))

# 预计算当前可抽入手牌的数量（考虑空位与抽牌堆+可洗回弃牌堆总量，纯只读）。
func preview_player_draw_count() -> int:
	var space := maxi(0, hand_limit - hand_pile.size())
	if space == 0:
		return 0
	return mini(space, draw_pile.size() + discard_pile.size())


# 补齐手牌并返回实际抽到的数量，供上层决定是否支付资源。
func execute_player_draw_action() -> int:
	var draw_amount = hand_limit - hand_pile.size()
	if draw_amount > 0:
		print("玩家发起抽牌，补齐数量：", draw_amount)
		return draw_cards(draw_amount)
	else:
		print("手牌已达上限，无法抽牌")
	return 0

#region 卡牌Buff
# 接收打包好的 CardBuff 实例
func apply_buff_to_card(target_card: RuntimeCard, buff: CardBuff) -> void:
	if not target_card:
		push_warning("CardManager: 施加 Buff 失败，目标 RuntimeCard 为空。")
		return
	target_card.add_buff(buff)

# AOE 给所有手牌施加 Buff
func apply_buff_to_all_hand_cards(buff: CardBuff) -> void:
	for card in hand_pile:
		card.add_buff(buff)

# 随时间轴推进扣减手牌限时 Buff
func advance_hand_buffs_time(delta_time: int) -> void:
	for card in hand_pile:
		card.advance_time(delta_time)
#endregion

#region 卡牌操作方法
# 抽取指定数量并返回实际进入手牌的数量。
func draw_cards(amount: int) -> int:
	# 计算当前手牌堆距离上限还有多少空位
	var space_left = hand_limit - hand_pile.size()
	# 实际能抽的数量，取“请求数量”与“剩余空位”中的最小值
	var actual_draw = mini(amount, space_left)
	
	if actual_draw <= 0:
		print("手牌已达上限 (", hand_limit, ")，指令被拦截！")
		return 0
		
	var drawn_count := 0
	for i in range(actual_draw):
		if not _draw_single_card():
			break
		drawn_count += 1
	return drawn_count

# 出牌预检：卡牌在手牌中且对应卡面允许进入确认状态。
func can_play_card(runtime_card: RuntimeCard) -> bool:
	if runtime_card == null or not hand_pile.has(runtime_card) or player_hand_deck == null:
		return false
	var card_ui := player_hand_deck.find_card_ui(runtime_card)
	if card_ui != null and card_ui.state not in [CardLogic.CardState.IDLE, CardLogic.CardState.REQUESTING_PLAY]:
		return false
	return true


# 出牌
func _on_hand_deck_card_play_requested(runtime_card: RuntimeCard) -> void:
	if not hand_pile.has(runtime_card):
		push_warning("出牌失败：手牌堆中找不到该卡牌实例")
		return
	card_play_requested.emit(runtime_card)


# 确认出牌业务提交：移出手牌进入弃牌堆；无离场动画或缺卡面节点也保证离场通知闭环，不当作业务失败。
func confirm_play_card(runtime_card: RuntimeCard) -> bool:
	if not can_play_card(runtime_card):
		return false
	var current_index := hand_pile.find(runtime_card)
	hand_pile.remove_at(current_index)
	card_played.emit(runtime_card)

	var presentation_started := player_hand_deck.confirm_play(runtime_card)
	runtime_card.consume_action_event()
	discard_pile.append(runtime_card)
	card_discarded.emit(runtime_card)
	if not presentation_started:
		push_warning("[CardManager] Card %d 无可用卡面节点，牌堆已提交并延后补发离场完成。" % runtime_card.card_id)
		card_play_presentation_completed.emit.call_deferred(runtime_card)
	return true


# 手牌子场景报告已确认出牌的离场表现完成。
func _on_card_play_exit_finished(runtime_card: RuntimeCard) -> void:
	card_play_presentation_completed.emit(runtime_card)

func cancel_play_card(runtime_card: RuntimeCard) -> void:
	# 通知手牌节点触发 CardLogic 的飘红与回弹动画
	player_hand_deck.reject_action(runtime_card)


# 主动弃牌预检：只校验手牌归属、输入锁与卡面状态，不扣费。
func can_discard_card(runtime_card: RuntimeCard) -> bool:
	if runtime_card == null or player_hand_deck == null or player_hand_deck.is_input_locked:
		return false
	var current_index := hand_pile.find(runtime_card)
	if current_index == -1:
		return false
	var card_ui := player_hand_deck.find_card_ui(runtime_card)
	if card_ui != null and card_ui.state not in [CardLogic.CardState.IDLE, CardLogic.CardState.REQUESTING_DISCARD]:
		return false
	return true


# 执行一次已获上层批准的主动弃牌：只移动手牌到弃牌堆并发通知，本身绝不扣 AP。
func discard_card(runtime_card: RuntimeCard) -> bool:
	if not can_discard_card(runtime_card):
		player_hand_deck.reject_action(runtime_card)
		return false

	if not player_hand_deck.confirm_discard(runtime_card):
		player_hand_deck.reject_action(runtime_card)
		return false
	var current_index := hand_pile.find(runtime_card)
	if current_index >= 0:
		hand_pile.remove_at(current_index)
	discard_pile.append(runtime_card)
	card_discarded.emit(runtime_card)
	return true

# 弃全部手牌
func discard_all_hand_pile() -> void:
	while hand_pile.size() > 0:
		var card = hand_pile.pop_back()
		discard_pile.append(card)
		card_discarded.emit(card)
	hand_pile_cleared.emit()

# 补满至当前 hand_limit 并返回实际抽牌数（供兼容调用；开局请用 draw_initial_hand）。
func draw_cards_to_limit() -> int:
	var draw_amount = hand_limit - hand_pile.size()
	if draw_amount > 0:
		return draw_cards(draw_amount)
	return 0


# 手牌容器向上转发的主动弃牌意图，转发给 BattleManager 统一仲裁。
func _on_hand_deck_card_discard_requested(runtime_card: RuntimeCard) -> void:
	if not hand_pile.has(runtime_card):
		player_hand_deck.reject_action(runtime_card)
		return
	card_discard_requested.emit(runtime_card)
#endregion

#region 内部方法
# 抽取一张卡并报告是否成功。
func _draw_single_card() -> bool:
	if draw_pile.is_empty():
		if discard_pile.is_empty():
			return false
		_reshuffle_discard_to_draw()
		
	var drawn_card = draw_pile.pop_back()
	hand_pile.append(drawn_card)
	print("抽了一张牌")
	# 直接下发实体对象给 UI，不传 index
	player_hand_deck.add_card_to_hand(drawn_card)
	
	card_drawn.emit(drawn_card)
	return true

# 重置弃牌堆
func _reshuffle_discard_to_draw() -> void:
	var amount = discard_pile.size()
	draw_pile = discard_pile.duplicate()
	discard_pile.clear()
	draw_pile.shuffle() 
	
	discard_shuffled_into_draw.emit(amount)
#endregion
