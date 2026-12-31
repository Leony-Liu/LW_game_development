## 管理单场 Battle 的启动、子系统协调与结束信号。
## 只在全部启动步骤成功后进入激活状态。
class_name BattleManager
extends Node

const CombatTuningType = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatTuning.gd")
const LocalizationType = preload("res://Scripts/Content/ContentLocalization.gd")
const TextFormatter = preload("res://Scripts/CardData/CardTextFormatter.gd")
const COMBAT_LOC_PATH := "res://Data/Localization/combat.csv"
const BattleEndedEvent = preload("res://ExpeditionSystem/BattleSystem/Scripts/BattleEndedEvent.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const ExpConsumableContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")
const CombatUILayoutType = preload("res://ExpeditionSystem/BattleSystem/Scripts/CombatUILayout.gd")
const QUICK_SLOT_ACTIONS: Array[StringName] = [
	&"combat_quick_slot_1", &"combat_quick_slot_2", &"combat_quick_slot_3", &"combat_quick_slot_4"
]

enum BattleResult { NONE, VICTORY, DEFEAT }

# 核心子系统挂载
@export var timeline: Timeline
@export var entity_manager: EntityManager
@export var card_manager: CardManager
@export var battle_ui: CanvasLayer
@export var combat_hud: CombatHUD # 必需：只接收显示快照。
@export var battle_save_module: Node # 可选：挂载 BattleSaveModules

@export_category("Combat Timing")
@export_range(0.0, 1.0, 0.01) var action_transition_delay: float = 0.5

#region 外部与中介通信信号
signal battle_started
signal battle_ended(event: BattleEndedEvent)
signal input_lock_changed(is_locked: bool)
signal visual_effect_requested(visual_type: String, data: Dictionary)
signal player_attack_started(execution_id: int, effect_id: int, wait_recovery: bool)
signal player_card_committed
signal enemy_hit_blocked(target_id: String, execution_id: int, effect_id: int)
signal enemy_attack_started(source_id: String, execution_id: int, effect_id: int)
signal health_damage_applied(target_id: String, source_id: String, amount: float, execution_id: int, effect_id: int)
signal action_presentation_cancelled(execution_id: int)
signal hand_layout_metrics_changed(metrics: Dictionary)
signal combat_tuning_changed
#endregion

# 内部状态
var is_battle_active: bool = false
var battle_result: BattleResult = BattleResult.NONE
var _is_starting_battle: bool = false
var _internal_input_locked: bool = true
var _presentation_input_ready: bool = false
var _effective_input_locked: bool = false
var _dependencies_ready: bool = false
var _hud_refresh_queued: bool = false
var _enemy_action_schedule_succeeded: bool = false
var _last_replenished_enemy_action: CombatAction = null
var _next_execution_id: int = 0
var _active_execution_id: int = 0
var _pending_victory_execution_id := 0
var _active_action: CombatAction = null
var _transition_wait_execution_id: int = 0
var _next_effect_id: int = 0
var _pending_presentation_effects: Dictionary = {}
var _presentation_dispatch_open: bool = false
var _pending_card_exit: RuntimeCard = null
var _card_exit_execution_id: int = 0
var _card_exit_effect_id: int = 0
var _hovered_runtime_card: RuntimeCard = null
var _pending_next_attack_buffs: Array[CardBuff] = []
var _cooldown_ready_at: Dictionary = {}
var _cooldown_total_by_group: Dictionary = {}
var _consumable_snapshot_query: Callable = Callable()
var _consumable_slot_consume: Callable = Callable()
# 当前有效战斗基础调参配置（唯一配置实例；不含当前 AP、进度或作弊开关）
var _combat_tuning: CombatTuningType = CombatTuningType.create_defaults()
# 同步结算重入保护：扣费、抽牌、弃牌提交期间阻止重入或重复扣费
var _action_settlement_active: bool = false
var _combat_localization: RefCounted = null
var _last_ap_feedback: String = ""


# 远征调试开关只交给已初始化的实体系统，不改战斗配置。
func set_debug_modifiers(flags: Dictionary[String, bool]) -> bool:
	if not OS.is_debug_build() or not _dependencies_ready or not is_instance_valid(entity_manager):
		return false
	entity_manager.set_debug_modifiers(flags)
	return true


# 连接各个子系统的中介信号
func _ready() -> void:
	_setup_combat_localization()
	if not _validate_dependencies():
		_apply_initialization_failure_state()
		return
	_connect_hud_updates()
	_setup_connections()
	_dependencies_ready = true
	_apply_battle_presentation()
	_apply_effective_input_lock()
	_refresh_hud()


func _exit_tree() -> void:
	clear_battle_consumable_bridge()
	if _combat_localization != null:
		_combat_localization.unregister_translations()
		_combat_localization = null


# 由战斗生命周期持有 combat.csv 语言表：独立注册，不影响卡牌语言表或外部三表数据包。
func _setup_combat_localization() -> void:
	if _combat_localization != null:
		return
	if not FileAccess.file_exists(COMBAT_LOC_PATH):
		push_error("[BattleManager] 缺少战斗语言表：" + COMBAT_LOC_PATH)
		return
	var loc = LocalizationType.new()
	var errors: Array = loc.load_from_csv(COMBAT_LOC_PATH)
	if not errors.is_empty():
		push_error("[BattleManager] 战斗语言表校验失败：" + "; ".join(errors))
		return
	var reg: Dictionary = loc.register_translations()
	if not bool(reg.get("ok", false)):
		push_error("[BattleManager] 战斗语言表注册失败：" + String(reg.get("error", "")))
		return
	_combat_localization = loc


# 查询战斗领域本地化文本并填入具名参数；缺键时回退简体中文原文，不显示原始 key。
func get_combat_text(key: String, fallback_zh: String, params: Dictionary = {}) -> String:
	var text := String(TranslationServer.translate(StringName(key)))
	if text.is_empty() or text == key:
		text = fallback_zh
	return TextFormatter.format_template(text, params)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _dependencies_ready and is_inside_tree():
		_queue_hud_refresh()


# 通过 InputMap 动作接收战斗键盘输入，物理按键可在运行时重绑。
func _unhandled_input(event: InputEvent) -> void:
	if not is_battle_active:
		return
	if event is InputEventKey and event.echo:
		return
	if event.is_action_pressed("combat_draw_to_full"):
		request_draw_to_full()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("combat_advance_time"):
		request_advance_time()
		get_viewport().set_input_as_handled()
	else:
		for i in QUICK_SLOT_ACTIONS.size():
			if event.is_action_pressed(QUICK_SLOT_ACTIONS[i]):
				request_battle_consumable_use(ExpConsumableContracts.BattleConsumableUseRequest.for_slot(i))
				get_viewport().set_input_as_handled()
				break


# 校验场景保存的必需子系统引用。
func _validate_dependencies() -> bool:
	if timeline == null or entity_manager == null or card_manager == null:
		push_error("[BattleManager]  缺少必需的 Timeline、EntityManager 或 CardManager 引用。")
		return false
	if battle_ui == null or combat_hud == null:
		push_error("BattleManager: 缺少必需的 battle_ui 或 combat_hud 引用。")
		return false
	return entity_manager.validate_configuration() and card_manager.validate_configuration() and combat_hud.validate_configuration()


# 初始化依赖校验失败时隐藏战斗 UI 并锁定输入，不访问可能损坏的 HUD 内部控件。
func _apply_initialization_failure_state() -> void:
	var should_notify_lock := not _effective_input_locked
	_dependencies_ready = false
	is_battle_active = false
	_is_starting_battle = false
	battle_result = BattleResult.NONE
	_presentation_input_ready = false
	_internal_input_locked = true
	_effective_input_locked = true
	_hovered_runtime_card = null
	clear_battle_consumable_bridge()
	set_process_unhandled_input(false)
	if is_instance_valid(battle_ui):
		battle_ui.visible = false
	if should_notify_lock:
		input_lock_changed.emit(true)
	if is_instance_valid(card_manager) and is_instance_valid(card_manager.player_hand_deck):
		card_manager.set_input_locked(true)


# 汇总 HUD 与手牌原始布局基准，供修改器初始化默认值；失败返回 null。
func get_debug_layout_defaults() -> CombatUILayoutType:
	if not OS.is_debug_build() or not is_inside_tree():
		return null
	if not is_instance_valid(combat_hud) or not is_instance_valid(card_manager):
		return null
	var hud_defaults := combat_hud.get_layout_defaults()
	if hud_defaults == null:
		return null
	var hand_defaults := card_manager.get_hand_layout_defaults()
	if hand_defaults == null:
		return null
	hud_defaults.copy_hand_from(hand_defaults)
	return hud_defaults


# 布局组件与基准是否已就绪；未就绪时候选值可由上层挂起等待生命周期应用。
func is_debug_layout_ready() -> bool:
	if not OS.is_debug_build() or not is_node_ready() or not _dependencies_ready or not is_inside_tree():
		return false
	return is_instance_valid(combat_hud) and combat_hud.is_layout_baseline_ready() and card_manager.get_hand_layout_defaults() != null


# 校验调试布局入口、快照参数、HUD 状态及手牌组件是否可安全应用。
func can_apply_debug_layout(layout: CombatUILayoutType) -> bool:
	if not OS.is_debug_build() or layout == null or not layout.is_valid():
		return false
	if not _dependencies_ready or not is_inside_tree() or is_queued_for_deletion():
		return false
	if not is_instance_valid(combat_hud) or not is_instance_valid(card_manager):
		return false
	return combat_hud.can_apply_layout(layout) and card_manager.can_apply_hand_layout(layout)


# 协调 HUD 与手牌原子应用；任一步失败回滚到上一次成功布局，不触碰战斗逻辑。
func apply_debug_layout(layout: CombatUILayoutType) -> bool:
	if not can_apply_debug_layout(layout):
		return false
	var prev_hud := combat_hud.get_applied_layout()
	var prev_hand := card_manager.player_hand_deck.get_current_hand_layout()
	var hud_ok := combat_hud.apply_layout(layout)
	var hand_ok := false
	if hud_ok:
		hand_ok = card_manager.apply_hand_layout(layout)
	if hud_ok and hand_ok:
		return true
	combat_hud.apply_layout(prev_hud)
	card_manager.apply_hand_layout(prev_hand)
	push_warning("[BattleManager] 调试布局应用失败，已回滚到上一次成功布局。")
	return false


func get_debug_hand_layout_metrics() -> Dictionary:
	if not OS.is_debug_build() or not is_instance_valid(card_manager):
		return {}
	return card_manager.get_hand_layout_metrics()


func _on_hand_layout_metrics_changed(metrics: Dictionary) -> void:
	hand_layout_metrics_changed.emit(metrics.duplicate())


# 连接 Card、Timeline 与 Entity 子系统信号。
func _setup_connections() -> void:
	# 1. 监听 CardManager 信号
	card_manager.card_play_requested.connect(_on_card_play_requested)
	card_manager.card_play_presentation_completed.connect(_on_card_play_presentation_completed)
	if not card_manager.hand_layout_metrics_changed.is_connected(_on_hand_layout_metrics_changed):
		card_manager.hand_layout_metrics_changed.connect(_on_hand_layout_metrics_changed)
	combat_hud.draw_requested.connect(_on_hud_draw_requested)
	combat_hud.discard_mode_toggle_requested.connect(_on_hud_discard_toggle_requested)
	combat_hud.advance_requested.connect(_on_hud_advance_requested)
	combat_hud.consumable_slot_requested.connect(_on_hud_consumable_slot_requested)
	card_manager.discard_empty_area_clicked.connect(_on_discard_empty_area_clicked)
	card_manager.card_discarded.connect(_on_hud_card_discarded.unbind(1))
	card_manager.card_discard_requested.connect(request_discard_card)
	card_manager.player_hand_deck.discard_mode_changed.connect(combat_hud.set_discard_mode)
	card_manager.player_hand_deck.discard_mode_changed.connect(_on_preview_discard_mode_changed)
	card_manager.card_hover_changed.connect(_on_card_hover_changed)

	# 2. 监听 Timeline 信号
	timeline.action_triggered.connect(_on_timeline_action_triggered)
	timeline.time_advanced.connect(_on_timeline_time_advanced)
	timeline.timeline_advancement_finished.connect(_on_timeline_advancement_finished)
	timeline.pending_action_changed.connect(_on_timeline_pending_action_changed)

	# 3. 监听 EntityManager 信号
	entity_manager.enemy_action_generated.connect(_on_enemy_action_generated)
	entity_manager.visual_effect_generated.connect(_on_visual_effect_generated)
	entity_manager.entity_died.connect(_on_entity_died)
	entity_manager.enemy_hit_blocked.connect(_on_enemy_hit_blocked)
	entity_manager.health_damage_applied.connect(_on_health_damage_applied)


#region 战斗生命周期与初始化

# 供远征协调器只读校验启动阶段，避免其读取内部启动门闩。
func is_starting_battle() -> bool:
	return _is_starting_battle


# 外部系统调用入口：输入卡牌实例数组、玩家实体数据与敌人ID启动战斗
func start_battle(
	external_deck: Array[CardInstance],
	external_player_data: EntityData,
	enemy_id: int
) -> bool:
	if not _dependencies_ready or not _validate_dependencies():
		push_error("BattleManager: 必需依赖未完成装配，拒绝启动战斗。")
		return false
	if is_battle_active:
		push_warning("BattleManager: 战斗已处于激活状态！")
		return false
	if _is_starting_battle:
		push_warning("BattleManager: 战斗启动已在处理中！")
		return false
	if not _validate_startup_inputs(external_deck, external_player_data, enemy_id):
		_secure_failed_startup_state()
		return false

	# 转换本身不修改 Battle 子系统状态。
	var runtime_deck: Array[RuntimeCard] = _convert_deck_to_runtime(external_deck)
	if not entity_manager.can_initialize(external_player_data, enemy_id, _combat_tuning):
		_secure_failed_startup_state()
		return false
	if not card_manager.can_initialize(runtime_deck):
		_secure_failed_startup_state()
		return false

	_is_starting_battle = true
	_action_settlement_active = false
	_pending_next_attack_buffs.clear()
	clear_battle_consumable_bridge()
	_hovered_runtime_card = null
	_clear_ap_feedback()
	combat_hud.clear_intent_preview()
	battle_result = BattleResult.NONE
	_presentation_input_ready = false
	_internal_input_locked = true
	_apply_battle_presentation()
	_apply_effective_input_lock()
	print("[BattleManager] 战斗初始化启动...")

	# 所有可恢复校验已通过，再按实体、卡牌顺序写入状态。
	if not timeline.reset_for_battle():
		_secure_failed_startup_state()
		return false
	_clear_action_presentation()
	_reset_card_exit_tracking()
	_enemy_action_schedule_succeeded = false
	_last_replenished_enemy_action = null
	if not entity_manager.initialize(external_player_data, enemy_id, _combat_tuning) or (entity_manager.has_enemy_actions and not _enemy_action_schedule_succeeded):
		push_error("BattleManager: EntityManager 初始化失败。")
		_secure_failed_startup_state()
		return false
	card_manager.hand_limit = _combat_tuning.hand_limit
	card_manager.initial_hand_size = _combat_tuning.initial_hand_size
	if not card_manager.initialize(runtime_deck):
		push_error("BattleManager: CardManager 初始化失败。")
		_secure_failed_startup_state()
		return false

	# 3. 若存在存档模块，在成功装配后写入初始快照。
	if battle_save_module and battle_save_module.has_method("save_initial_state"):
		battle_save_module.save_initial_state(runtime_deck, external_player_data, enemy_id)
	elif battle_save_module:
		push_warning("BattleManager: 可选存档模块未提供 save_initial_state，跳过战前快照。")

	is_battle_active = true
	_is_starting_battle = false
	_internal_input_locked = false
	_apply_battle_presentation()
	_apply_effective_input_lock()
	_refresh_hud()
	battle_started.emit()
	print("[BattleManager] 战斗系统已激活，各子系统装配完毕")
	return true


# 接收远征层的表现就绪门闩，不覆盖时间轴等战斗内部锁。
func set_presentation_ready(is_ready: bool) -> bool:
	if not _dependencies_ready:
		return false
	if not _validate_dependencies():
		return false
	if is_ready and not is_battle_active:
		push_error("BattleManager: Battle 未激活，不能开放战斗表现与输入。")
		return false
	_presentation_input_ready = is_ready
	_apply_battle_presentation()
	_apply_effective_input_lock()
	return true


# 返回远征层是否已允许战斗表现。
func is_presentation_ready() -> bool:
	return _presentation_input_ready


# 返回合并内部锁与表现门闩后的最终输入状态。
func is_battle_input_locked() -> bool:
	return _effective_input_locked


# 在修改任何 Battle 状态前校验启动输入与必需引用。
func _validate_startup_inputs(
	external_deck: Array[CardInstance],
	external_player_data: EntityData,
	enemy_id: int
) -> bool:
	if timeline == null or entity_manager == null or card_manager == null:
		push_error("BattleManager: 启动所需子系统引用不完整。")
		return false
	if card_manager.player_hand_deck == null:
		push_error("BattleManager: 缺少必需的 PlayerHandDeck 引用。")
		return false
	if external_player_data == null:
		push_error("BattleManager: external_player_data 为空。")
		return false
	if _combat_tuning == null or not bool(_combat_tuning.validate().get("ok", false)):
		push_error("BattleManager: 当前 CombatTuning 参数非法，拒绝启动战斗。")
		return false
	return true


# 将失败后的 Battle 保持为未激活、隐藏且锁定状态，并清理本场活动 AP 状态。
func _secure_failed_startup_state() -> void:
	_action_settlement_active = false
	_hovered_runtime_card = null
	_pending_next_attack_buffs.clear()
	if is_instance_valid(entity_manager):
		entity_manager.clear_player_action_points_state()
	if is_instance_valid(combat_hud):
		combat_hud.clear_ap_feedback()
	clear_battle_consumable_bridge()
	_clear_action_presentation(true)
	_reset_card_exit_tracking()
	if timeline != null:
		timeline.cancel_advancement()
	_is_starting_battle = false
	is_battle_active = false
	battle_result = BattleResult.NONE
	_presentation_input_ready = false
	_internal_input_locked = true
	_apply_battle_presentation()
	_apply_effective_input_lock()


# 仅中止已启动但尚未向玩家开放表现/输入的战斗：清锁与消耗品桥、不发 battle_ended、不结算奖励或 HP。
func abort_pending_battle() -> bool:
	if not is_battle_active or _presentation_input_ready:
		return false
	_secure_failed_startup_state()
	if is_instance_valid(entity_manager):
		entity_manager.clear_active_encounter()
	return true


# 将 CardInstance 数组转译为战斗内专用的 RuntimeCard 数组
func _convert_deck_to_runtime(deck: Array[CardInstance]) -> Array[RuntimeCard]:
	var runtime_deck: Array[RuntimeCard] = []
	for instance in deck:
		if instance == null or instance.card_data == null or instance.card_data.id != instance.card_id:
			push_warning("[BattleManager] 跳过缺少有效模板的 CardInstance：%s。" % (instance.unique_id if instance != null else "null"))
			continue
		# 利用 RuntimeCard 构造函数解析 CardData 对象或其字典属性
		var runtime_card = RuntimeCard.new(instance.card_id, instance.card_data, instance.unique_id)
		runtime_deck.append(runtime_card)
	if runtime_deck.is_empty():
		push_warning("[BattleManager] 战斗牌组为空或无可用模板；仍进入战斗，不生成替代卡牌。")
	return runtime_deck

#endregion


#region 出牌与资源仲裁流

# 校验 Battle 当前是否允许玩家发起新操作。
func _can_accept_player_control() -> bool:
	return _dependencies_ready and is_battle_active and not _effective_input_locked and not timeline.is_advancing


# 主动补牌请求：满手、两堆皆空、AP 不足或结算中均零扣费拒绝；实际抽到至少 1 张只收一次补牌费用。
func request_draw_to_full() -> bool:
	if not _can_accept_player_control() or _action_settlement_active:
		return false
	if card_manager.player_hand_deck.is_discard_mode_active:
		return false
	if card_manager.hand_pile.size() >= card_manager.hand_limit:
		return false
	if card_manager.preview_player_draw_count() <= 0:
		return false
	var cost := _combat_tuning.draw_cost
	if not entity_manager.can_player_afford(cost):
		_notify_ap_insufficient()
		_refresh_hud()
		return false

	_action_settlement_active = true
	var drawn_count := card_manager.execute_player_draw_action()
	if drawn_count <= 0:
		_action_settlement_active = false
		_refresh_hud()
		return false
	var pay := entity_manager.consume_player_resource(cost)
	if not pay.success:
		_rollback_drawn_cards(drawn_count)
		_action_settlement_active = false
		_notify_ap_insufficient()
		_refresh_hud()
		return false
	_action_settlement_active = false
	_clear_ap_feedback()
	_refresh_hud()
	return true


# 主动弃牌唯一业务入口：BattleManager 仲裁许可与 AP 费用，CardManager 只执行合法移动。
func request_discard_card(runtime_card: RuntimeCard) -> bool:
	if not _can_accept_player_control() or _action_settlement_active:
		if runtime_card != null and is_instance_valid(card_manager):
			card_manager.cancel_play_card(runtime_card)
		return false
	if not card_manager.can_discard_card(runtime_card):
		card_manager.cancel_play_card(runtime_card)
		return false
	var cost := _combat_tuning.discard_cost
	if not entity_manager.can_player_afford(cost):
		_notify_ap_insufficient()
		card_manager.cancel_play_card(runtime_card)
		card_manager.player_hand_deck.set_discard_mode(false)
		_refresh_hud()
		return false

	_action_settlement_active = true
	var moved := card_manager.discard_card(runtime_card)
	if moved:
		entity_manager.consume_player_resource(cost)
	_action_settlement_active = false
	if not moved:
		card_manager.cancel_play_card(runtime_card)
		_refresh_hud()
		return false

	_clear_ap_feedback()
	_hovered_runtime_card = null
	combat_hud.clear_intent_preview()
	card_manager.player_hand_deck.set_discard_mode(false)
	_refresh_hud()
	return true


# 请求主动等待：读取 CombatTuning 的 wait_cost/wait_time；费用不足时执行免费基础等待（实付 0）。
func request_advance_time() -> bool:
	if not _can_accept_player_control() or _action_settlement_active:
		return false
	if card_manager.player_hand_deck.is_discard_mode_active:
		return false
	var wait_cost := _combat_tuning.wait_cost
	var wait_time := _combat_tuning.wait_time
	# 防死锁规则：配置了非零等待费用但 AP 不足时，允许免费基础等待，仍推进有效等待耗时。
	var actual_cost := wait_cost if entity_manager.can_player_afford(wait_cost) else 0

	_action_settlement_active = true
	var pay := entity_manager.consume_player_resource(actual_cost)
	if not pay.success:
		_action_settlement_active = false
		return false
	_set_internal_input_locked(true)
	_hovered_runtime_card = null
	combat_hud.clear_intent_preview()
	_clear_ap_feedback()
	timeline.advance_timeline_to(timeline.current_time + wait_time)
	_action_settlement_active = false
	_refresh_hud()
	return true


# 主动补牌扣费异常时的防御性回滚：把刚抽入的尾牌按原顺序放回抽牌堆并移除对应卡面节点。
func _rollback_drawn_cards(count: int) -> void:
	for i in range(count):
		if card_manager.hand_pile.is_empty():
			break
		var rc: RuntimeCard = card_manager.hand_pile[card_manager.hand_pile.size() - 1]
		card_manager.hand_pile.remove_at(card_manager.hand_pile.size() - 1)
		card_manager.draw_pile.append(rc)
		var ui := card_manager.player_hand_deck.find_card_ui(rc)
		if ui != null:
			card_manager.player_hand_deck.remove_child(ui)
			ui.queue_free()


func _notify_ap_insufficient() -> void:
	_last_ap_feedback = get_combat_text("combat.ap.insufficient", "行动力不足")
	if is_instance_valid(combat_hud):
		combat_hud.show_ap_feedback(_last_ap_feedback)


func _clear_ap_feedback() -> void:
	_last_ap_feedback = ""
	if is_instance_valid(combat_hud):
		combat_hud.clear_ap_feedback()


# HUD 按钮仍调用现有 Battle 入口，弃牌模式时不接收这两类请求。
func _on_hud_draw_requested() -> void:
	if not card_manager.player_hand_deck.is_discard_mode_active:
		request_draw_to_full()


func _on_hud_advance_requested() -> void:
	if not card_manager.player_hand_deck.is_discard_mode_active:
		request_advance_time()


# 弃牌按钮只切换手牌模式，不直接修改牌堆。
func _on_hud_discard_toggle_requested() -> void:
	var hand := card_manager.player_hand_deck
	if hand.is_discard_mode_active:
		hand.set_discard_mode(false)
	elif _can_accept_player_control():
		hand.set_discard_mode(true)


# 空白点击与成功弃牌均结束手牌模式。
func _on_discard_empty_area_clicked() -> void:
	card_manager.player_hand_deck.set_discard_mode(false)


func _on_hud_card_discarded() -> void:
	card_manager.player_hand_deck.set_discard_mode(false)


# 手牌悬停只保存当前运行时卡牌，立即重算意图命中与 AP 悬停预览。
func _on_card_hover_changed(runtime_card: RuntimeCard) -> void:
	_hovered_runtime_card = runtime_card
	if runtime_card == null:
		combat_hud.clear_intent_preview()
	_refresh_hud()


# 弃牌模式抢占悬停表现；退出后读取仍在悬停的卡牌。
func _on_preview_discard_mode_changed(active: bool) -> void:
	if active:
		_hovered_runtime_card = null
		combat_hud.clear_intent_preview()
	else:
		_hovered_runtime_card = card_manager.player_hand_deck.get_hovered_runtime_card()
	_refresh_hud()

# 响应玩家手牌出牌请求：全量预检通过后在结算锁内一次性扣 AP 并提交卡牌与时间轴，失败完整回滚或零副作用。
func _on_card_play_requested(runtime_card: RuntimeCard) -> void:
	if runtime_card == null or not _can_accept_player_control() or _action_settlement_active or card_manager.player_hand_deck.is_discard_mode_active:
		card_manager.cancel_play_card(runtime_card)
		return
	if not card_manager.can_play_card(runtime_card):
		card_manager.cancel_play_card(runtime_card)
		return

	var cost := runtime_card.get_resource_cost()
	if cost < 0 or not entity_manager.can_player_afford(cost):
		_notify_ap_insufficient()
		card_manager.cancel_play_card(runtime_card)
		_refresh_hud()
		return

	# 1. 结算锁内扣费并提交手牌；任何重入或重复提交都会被门闩拒绝。
	_action_settlement_active = true
	var pay := entity_manager.consume_player_resource(cost)
	if not pay.success:
		_action_settlement_active = false
		_notify_ap_insufficient()
		card_manager.cancel_play_card(runtime_card)
		_refresh_hud()
		return

	_set_internal_input_locked(true)
	_hovered_runtime_card = null
	combat_hud.clear_intent_preview()
	_clear_ap_feedback()
	var committed := card_manager.confirm_play_card(runtime_card)
	if not committed:
		entity_manager.restore_player_action_points(pay.paid_amount)
		_action_settlement_active = false
		_set_internal_input_locked(false)
		card_manager.cancel_play_card(runtime_card)
		_refresh_hud()
		return

	_pending_card_exit = runtime_card
	_card_exit_execution_id = 0
	_card_exit_effect_id = 0
	player_card_committed.emit()
	_action_settlement_active = false

	# 2. 将 RuntimeCard 提交给 Timeline，按原优先级与时间轴规则推进并触发效果
	timeline.receive_card(runtime_card, "player", "enemy")
	_refresh_hud()


# 已确认出牌的离场完成；玩家行动归还凭据，暂缓的敌方行动转入行动前等待。
func _on_card_play_presentation_completed(runtime_card: RuntimeCard) -> void:
	if runtime_card != _pending_card_exit:
		return
	_pending_card_exit = null
	var execution_id := _card_exit_execution_id
	var effect_id := _card_exit_effect_id
	_card_exit_execution_id = 0
	_card_exit_effect_id = 0
	if effect_id > 0:
		notify_visual_completed(execution_id, effect_id)
	elif execution_id > 0 and _active_action != null and not _active_action.is_player and _active_execution_id == execution_id:
		_wait_before_enemy_action(_active_action, execution_id)

#endregion


#region 战斗消耗品与逻辑冷却

# 父 Manager 在新一场战斗遭遇接受后注入库存快照查询与槽消费；重绑即清空旧冷却。
func set_battle_consumable_bridge(snapshot_query: Callable, slot_consume: Callable) -> void:
	_reset_cooldowns()
	if snapshot_query.is_valid() and slot_consume.is_valid():
		_consumable_snapshot_query = snapshot_query
		_consumable_slot_consume = slot_consume
	else:
		_consumable_snapshot_query = Callable()
		_consumable_slot_consume = Callable()


# 解除库存桥并清空本场冷却；字段级幂等清理，不访问其他节点。
func clear_battle_consumable_bridge() -> void:
	_consumable_snapshot_query = Callable()
	_consumable_slot_consume = Callable()
	_reset_cooldowns()


func _reset_cooldowns() -> void:
	_cooldown_ready_at.clear()
	_cooldown_total_by_group.clear()


# 查询指定冷却组剩余战斗逻辑时间，最低为 0。
func get_battle_cooldown_remaining(cooldown_group: StringName) -> int:
	if cooldown_group == &"" or not is_instance_valid(timeline) or not _cooldown_ready_at.has(cooldown_group):
		return 0
	return maxi(0, int(_cooldown_ready_at[cooldown_group]) - timeline.current_time)


# 复用 _can_accept_player_control 选牌控制权限，叠加 HUD、桥接、实体与弃牌模式条件。
func is_battle_consumable_window_open() -> bool:
	if not is_instance_valid(timeline) or not timeline.is_inside_tree() or not is_inside_tree():
		return false
	if not _can_accept_player_control():
		return false
	if not is_instance_valid(battle_ui) or not battle_ui.visible or not is_instance_valid(combat_hud):
		return false
	if not is_instance_valid(entity_manager) or not is_instance_valid(entity_manager.player_entity) or entity_manager.player_entity.attribute_set == null:
		return false
	if not is_instance_valid(card_manager) or not is_instance_valid(card_manager.player_hand_deck):
		return false
	if card_manager.player_hand_deck.is_discard_mode_active:
		return false
	return _consumable_snapshot_query.is_valid() and _consumable_slot_consume.is_valid()


# 键盘与鼠标共用的战斗用药唯一入口：全量预检后同步清槽、治疗与写逻辑冷却。
func request_battle_consumable_use(request: ExpConsumableContracts.BattleConsumableUseRequest) -> ExpConsumableContracts.BattleConsumableUseResult:
	var logic_now := timeline.current_time if is_instance_valid(timeline) else -1
	if request == null or not (request.slot_index is int) or int(request.slot_index) < 0 or int(request.slot_index) >= QUICK_SLOT_ACTIONS.size():
		return ExpConsumableContracts.BattleConsumableUseResult.new(false, "槽位索引无效。", "", 0.0, -1, logic_now)
	var index := int(request.slot_index)
	if not is_battle_consumable_window_open():
		return _reject_battle_consumable(index, "当前战斗阶段不可使用消耗品（需等待选牌控制权）。", logic_now)
	var snap := _read_consumable_snapshot()
	if snap == null or snap.slots.size() != QUICK_SLOT_ACTIONS.size() or snap.slot_views.size() != QUICK_SLOT_ACTIONS.size():
		return _reject_battle_consumable(index, "远征消耗品快照不可用。", logic_now)
	var view := snap.get_slot_view(index)
	if view == null or view.content_id == &"":
		return _reject_battle_consumable(index, "槽位为空，无法使用。", logic_now)
	if view.heal_amount <= 0 or view.cooldown_duration <= 0 or view.cooldown_group == &"":
		return _reject_battle_consumable(index, "消耗品缺少有效治疗效果或逻辑冷却配置。", logic_now)
	var remaining := get_battle_cooldown_remaining(view.cooldown_group)
	if remaining > 0:
		return _reject_battle_consumable(index, "治疗冷却中，剩余 %d 逻辑时间。" % remaining, logic_now)
	var planned_heal := entity_manager.preview_player_heal(float(view.heal_amount))
	if planned_heal <= 0.0 or not is_finite(planned_heal):
		var attributes := entity_manager.player_entity.attribute_set
		var hp_now := attributes.get_value("hp")
		var hp_max := attributes.get_value("max_hp")
		var reason := "当前生命值已满，无需使用血针。" if hp_now >= hp_max else "当前生命状态不可用。"
		return _reject_battle_consumable(index, reason, logic_now)

	# 清槽内部先校验后写且不发信号；随后对同一 hp 属性加血并记录冷却结束时刻。
	var consume_error := String(_consumable_slot_consume.call(index, view.content_id, snap.revision))
	if consume_error != "":
		return _reject_battle_consumable(index, consume_error, logic_now)
	var healed := entity_manager.apply_player_heal(float(view.heal_amount))
	logic_now = timeline.current_time
	var end_time := logic_now + view.cooldown_duration
	_cooldown_ready_at[view.cooldown_group] = end_time
	_cooldown_total_by_group[view.cooldown_group] = view.cooldown_duration
	_refresh_hud()
	if is_instance_valid(combat_hud):
		combat_hud.play_consumable_feedback(index, true)
	var hp_attr_now := entity_manager.player_entity.attribute_set.get_value("hp")
	var hp_attr_max := entity_manager.player_entity.attribute_set.get_value("max_hp")
	var message := "使用%s，恢复 %s HP（当前 %s/%s）。" % [
		view.display_name, _format_battle_number(healed), _format_battle_number(hp_attr_now), _format_battle_number(hp_attr_max)
	]
	var result := ExpConsumableContracts.BattleConsumableUseResult.new(true, "", message, healed, index, logic_now)
	result.content_id = view.content_id
	result.cooldown_group = view.cooldown_group
	result.cooldown_end_time = end_time
	return result


# HUD 槽位按钮意图转发到统一战斗用药入口。
func _on_hud_consumable_slot_requested(slot_index: int) -> void:
	request_battle_consumable_use(ExpConsumableContracts.BattleConsumableUseRequest.for_slot(slot_index))


# 组装 4 个独立槽位展示字典供 CombatHUD 显示，不暴露内部库存引用。
func _build_quick_slot_hud_data() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var snap := _read_consumable_snapshot()
	var valid_snap := snap != null and snap.slot_views.size() == QUICK_SLOT_ACTIONS.size()
	for i in QUICK_SLOT_ACTIONS.size():
		var view: ConsumableContracts.ConsumableItemView = snap.get_slot_view(i) if valid_snap else null
		var group: StringName = view.cooldown_group if view != null else &""
		var own_duration: int = view.cooldown_duration if view != null else 1
		var rem_cd := get_battle_cooldown_remaining(group) if view != null else 0
		var cd_total := int(_cooldown_total_by_group.get(group, own_duration)) if rem_cd > 0 else own_duration
		items.append({
			"slot_index": i,
			"has_item": view != null and view.content_id != &"",
			"content_id": view.content_id if view != null else &"",
			"display_name": view.display_name if view != null else "",
			"icon": view.icon if view != null else null,
			"heal_amount": view.heal_amount if view != null else 0,
			"cooldown_duration": view.cooldown_duration if view != null else 0,
			"cooldown_group": group,
			"cooldown_total": maxi(1, cd_total),
			"remaining_cooldown": rem_cd,
		})
	return items


# 每次从注入的只读查询 Callable 读取最新快照副本，不缓存库存。
func _read_consumable_snapshot() -> ConsumableContracts.ConsumableSnapshot:
	if not _consumable_snapshot_query.is_valid():
		return null
	var raw: Variant = _consumable_snapshot_query.call()
	if raw is ConsumableContracts.ConsumableSnapshot:
		return raw as ConsumableContracts.ConsumableSnapshot
	return null


# 预期业务拒绝：不刷新冷却、不改库存 HP，只排队刷新显示并给轻量失败闪示。
func _reject_battle_consumable(index: int, reason: String, logic_now: int) -> ExpConsumableContracts.BattleConsumableUseResult:
	_queue_hud_refresh()
	if is_instance_valid(combat_hud):
		combat_hud.play_consumable_feedback(index, false)
	return ExpConsumableContracts.BattleConsumableUseResult.new(false, reason, "", 0.0, index, logic_now)


func _format_battle_number(value: float) -> String:
	return String.num(value, 1).trim_suffix(".0")

#endregion


# 在现有协调器收集更新事件，HUD 不连接玩法系统。
func _connect_hud_updates() -> void:
	battle_started.connect(_on_hud_battle_started)
	battle_ended.connect(_queue_hud_refresh.unbind(1))
	input_lock_changed.connect(_queue_hud_refresh.unbind(1))
	timeline.timeline_data_updated.connect(_queue_hud_refresh.unbind(2))
	timeline.pending_action_changed.connect(_queue_hud_refresh.unbind(1))
	card_manager.deck_initialized.connect(_queue_hud_refresh.unbind(1))
	card_manager.card_drawn.connect(_queue_hud_refresh.unbind(1))
	card_manager.card_played.connect(_queue_hud_refresh.unbind(1))
	card_manager.card_discarded.connect(_queue_hud_refresh.unbind(1))
	card_manager.discard_shuffled_into_draw.connect(_queue_hud_refresh.unbind(1))
	card_manager.hand_pile_cleared.connect(_queue_hud_refresh)
	_bind_hud_entity_signals()


# 初始化完成后重新绑定当前实体，保持原有刷新时机。
func _on_hud_battle_started() -> void:
	_bind_hud_entity_signals()
	_queue_hud_refresh()


# 属性仍由实体持有，协调器仅监听变动。
func _bind_hud_entity_signals() -> void:
	var entities := entity_manager.get_enemy_entities()
	if entity_manager.player_entity != null:
		entities.append(entity_manager.player_entity)
	var callback := _queue_hud_refresh.unbind(3)
	for entity in entities:
		if entity.attribute_set != null and not entity.attribute_set.attribute_updated.is_connected(callback):
			entity.attribute_set.attribute_updated.connect(callback)


# 合并同一帧内的更新，避免读取结算中的中间状态。
func _queue_hud_refresh() -> void:
	if _hud_refresh_queued:
		return
	_hud_refresh_queued = true
	_refresh_hud.call_deferred()


# 汇总值快照并向 HUD 下发，文本与布局仍由 HUD 决定；HUD 只读快照不接触实体。
func _refresh_hud() -> void:
	_hud_refresh_queued = false
	if not _dependencies_ready or not is_inside_tree():
		return
	if _hovered_runtime_card != null and not card_manager.hand_pile.has(_hovered_runtime_card):
		_hovered_runtime_card = null
	var enemies: Array[Dictionary] = []
	for entity in entity_manager.get_enemy_entities():
		enemies.append(_get_entity_display_data(entity))
	var player_buffs: Array[Dictionary] = []
	for buff in _pending_next_attack_buffs:
		player_buffs.append({
			"buff_id": buff.buff_id,
			"source_name": buff.source_name,
			"operation": buff.mod_type,
			"amount": buff.value_modifier,
			"remaining_uses": buff.count_left,
		})
	var future_actions := timeline.get_scheduled_enemy_action_snapshots(100)
	combat_hud.display_state({
		"player": _get_entity_display_data(entity_manager.player_entity),
		"player_buffs": player_buffs,
		"enemies": enemies,
		"piles": {"hand": card_manager.hand_pile.size(), "limit": card_manager.hand_limit,
			"draw": card_manager.draw_pile.size(), "discard": card_manager.discard_pile.size()},
		"action_points": entity_manager.get_action_point_snapshot(),
		"ap_preview": get_action_point_preview(),
		"current_time": timeline.current_time,
		"future_actions": future_actions,
		"preview_action_ids": _get_card_preview_action_ids(future_actions),
		"scheduled_actions": timeline.get_scheduled_enemy_action_snapshots(1000000),
		"input_allowed": is_battle_active and not is_battle_input_locked(),
		"is_advancing": timeline.is_advancing,
		"has_pending_action": timeline.has_pending_action(),
		"battle_ended": battle_result != BattleResult.NONE,
		"quick_slots": _build_quick_slot_hud_data(),
		"consumable_window_open": is_battle_consumable_window_open(),
	})


# Timeline 的推进含目标时刻；同刻 priority 只影响结算先后，不改变已排期行动的可达性。
func _get_card_preview_action_ids(future_actions: Array[Dictionary]) -> Array[int]:
	var ids: Array[int] = []
	if _hovered_runtime_card == null or not _can_accept_player_control() or not battle_ui.visible:
		return ids
	if card_manager.player_hand_deck.is_discard_mode_active or not card_manager.hand_pile.has(_hovered_runtime_card):
		return ids
	var target_time := timeline.current_time + _hovered_runtime_card.get_time_cost()
	var card_trigger_time := timeline.current_time if _hovered_runtime_card.get_priority() == 0 else target_time
	var reached_time := maxi(target_time, card_trigger_time)
	for action in future_actions:
		if int(action.trigger_time) <= reached_time:
			ids.append(int(action.action_instance_id))
	return ids


# 复制显示所需属性；没有显式上限时沿用初始化值。
func _get_entity_display_data(entity: CombatEntity) -> Dictionary:
	if entity == null:
		return {}
	var data := {"entity_id": entity.entity_id if not entity.entity_id.is_empty() else String(entity.name),
		"name": String(entity.name)}
	var attributes := entity.attribute_set
	for attribute_name in ["hp"]:
		var max_name: String = "max_" + attribute_name
		data[attribute_name] = attributes.get_value(attribute_name) if attributes != null else 0.0
		data[max_name] = 0.0
		if attributes != null:
			data[max_name] = attributes.get_value(max_name) if attributes.get_attribute(max_name) != null else attributes.get_initial_value(attribute_name)
	return data


#region 行动力悬停预览与战斗调参接口

# 悬停 AP 预览纯查询：与正式结算共用 EntityManager.compute_action_recovery，不修改任何游戏状态。
func get_action_point_preview() -> Dictionary:
	var ap_snap := entity_manager.get_action_point_snapshot() if is_instance_valid(entity_manager) else {}
	var cur_ap := int(ap_snap.get("current", 0))
	var max_ap := int(ap_snap.get("max", 0))
	var progress := float(ap_snap.get("progress", 0.0))
	var interval := int(ap_snap.get("interval", _combat_tuning.recovery_interval))
	var amount := int(ap_snap.get("amount", _combat_tuning.recovery_amount))
	var result := {
		"active": false,
		"card_id": 0,
		"current_ap": cur_ap,
		"max_ap": max_ap,
		"progress": progress,
		"interval": interval,
		"amount": amount,
		"cost": 0,
		"time_cost": 0,
		"paid": 0,
		"restored": 0,
		"remaining": cur_ap,
		"remaining_progress": progress,
		"can_afford": true,
		"infinite": bool(ap_snap.get("infinite", false)),
	}
	if not _is_ap_preview_available():
		return result
	var rc := _hovered_runtime_card
	var cost := maxi(0, rc.get_resource_cost())
	var time_cost := maxi(0, rc.get_time_cost())
	var infinite := entity_manager.is_infinite_action_points()
	var can_afford := entity_manager.can_player_afford(cost)
	result["active"] = true
	result["card_id"] = rc.card_id
	result["cost"] = cost
	result["time_cost"] = time_cost
	result["can_afford"] = can_afford
	if not can_afford:
		# 费用不足时行动会被拒绝：实际不扣费也不推进时间，剩余仍为当前 AP。
		result["paid"] = 0
		result["restored"] = 0
		result["remaining"] = cur_ap
		result["remaining_progress"] = progress
		return result

	var paid := 0 if infinite else cost
	result["paid"] = paid
	var after_pay := maxi(0, cur_ap - paid)
	var regen := EntityManager.compute_action_recovery(after_pay, max_ap, progress, float(time_cost), float(interval), amount)
	result["restored"] = int(regen["restored"])
	result["remaining"] = int(regen["action_points"])
	result["remaining_progress"] = float(regen["progress"])
	return result


func _is_ap_preview_available() -> bool:
	if _hovered_runtime_card == null or not is_instance_valid(card_manager) or not is_instance_valid(timeline):
		return false
	if not is_battle_active or battle_result != BattleResult.NONE or not _can_accept_player_control():
		return false
	if not is_instance_valid(battle_ui) or not battle_ui.visible:
		return false
	if not is_instance_valid(card_manager.player_hand_deck) or card_manager.player_hand_deck.is_discard_mode_active:
		return false
	return card_manager.hand_pile.has(_hovered_runtime_card)


# 返回独立配置与当前运行状态快照（深拷贝字典，不暴露内部 CombatTuning 实例）。
func get_combat_tuning_snapshot() -> Dictionary:
	var values := _combat_tuning.to_dictionary()
	var ap_snap := entity_manager.get_action_point_snapshot() if is_instance_valid(entity_manager) else {}
	var has_ap_attr := (
		is_instance_valid(entity_manager) and is_instance_valid(entity_manager.player_entity)
		and entity_manager.player_entity.attribute_set != null
		and entity_manager.player_entity.attribute_set.get_attribute("action_points") != null
	)
	var in_battle := is_battle_active and has_ap_attr and bool(ap_snap.get("session_active", false))
	return {
		"values": values.duplicate(),
		"current_ap": int(ap_snap.get("current", 0)),
		"max_ap": int(ap_snap.get("max", values["max_action_points"])),
		"progress": float(ap_snap.get("progress", 0.0)),
		"interval": int(ap_snap.get("interval", values["recovery_interval"])),
		"amount": int(ap_snap.get("amount", values["recovery_amount"])),
		"infinite_ap": bool(ap_snap.get("infinite", false)),
		"in_battle": in_battle,
		"hand_size": card_manager.hand_pile.size() if is_instance_valid(card_manager) else 0,
		"hand_limit": card_manager.hand_limit if is_instance_valid(card_manager) else int(values["hand_limit"]),
		"can_edit_config": _can_edit_combat_tuning_config(),
		"can_modify_current_ap": in_battle and _can_edit_combat_tuning_config(),
	}


func _can_edit_combat_tuning_config() -> bool:
	return (
		OS.is_debug_build() and _dependencies_ready and is_inside_tree()
		and not is_queued_for_deletion() and not _is_starting_battle
		and not _action_settlement_active
	)


# 一次性应用候选 CombatTuning（或字典）：全量校验与生命周期检查通过后才写入，失败整份拒绝零部分生效。
func apply_combat_tuning(candidate: Variant) -> Dictionary:
	var new_tuning: CombatTuningType = null
	if candidate is CombatTuningType:
		new_tuning = (candidate as CombatTuningType).clone()
		var vr := new_tuning.validate()
		if not bool(vr.get("ok", false)):
			return _tuning_result(false, String(vr.get("error", "参数校验失败")))
	elif candidate is Dictionary:
		var parsed := CombatTuningType.from_dictionary(candidate)
		if not bool(parsed.get("ok", false)) or parsed.get("tuning") == null:
			return _tuning_result(false, String(parsed.get("error", "参数解析失败")))
		new_tuning = parsed["tuning"] as CombatTuningType
	else:
		return _tuning_result(false, "候选配置类型无效（须为 CombatTuning 或完整参数字典）")

	if not _can_edit_combat_tuning_config() or not is_instance_valid(card_manager) or not is_instance_valid(entity_manager):
		return _tuning_result(false, "当前生命周期或战斗窗口不允许修改战斗调参配置")

	var old_tuning := _combat_tuning.clone()
	_combat_tuning = new_tuning.clone()
	card_manager.hand_limit = new_tuning.hand_limit
	card_manager.initial_hand_size = new_tuning.initial_hand_size
	entity_manager.apply_action_point_tuning(old_tuning, new_tuning)
	_hovered_runtime_card = null
	combat_hud.clear_intent_preview()
	_clear_ap_feedback()
	_refresh_hud()
	combat_tuning_changed.emit()
	return {
		"ok": true, "success": true, "error": "", "message": "战斗参数已生效",
		"tuning": _combat_tuning.clone(), "snapshot": get_combat_tuning_snapshot(),
	}


# 调参命令：直接设置当前 AP（仅活动战斗安全窗口可用，由 EntityManager 写入并截断）。
func set_current_action_points(value: int) -> Dictionary:
	if value < 0 or not _can_modify_live_ap():
		return _tuning_result(false, "当前非活动战斗或不安全结算窗口，不能设置当前行动力")
	if not entity_manager.set_player_action_points(value):
		return _tuning_result(false, "行动力实体状态不可用")
	_refresh_hud()
	combat_tuning_changed.emit()
	return {"ok": true, "success": true, "error": "", "message": "当前行动力已更新", "snapshot": get_combat_tuning_snapshot()}


# 调参命令：立即回满当前 AP（回满后清空恢复进度）。
func refill_action_points() -> Dictionary:
	return _apply_ap_fill_command(0, true)


# 调参命令：清空当前 AP 为 0。
func clear_action_points() -> Dictionary:
	return _apply_ap_fill_command(0, false)


func _apply_ap_fill_command(_unused: int, fill_to_max: bool) -> Dictionary:
	if not _can_modify_live_ap():
		return _tuning_result(false, "当前未进入活动战斗，不能修改当前行动力")
	var target := entity_manager.get_player_max_action_points() if fill_to_max else 0
	if not entity_manager.set_player_action_points(target):
		return _tuning_result(false, "行动力实体状态不可用")
	_refresh_hud()
	combat_tuning_changed.emit()
	return {"ok": true, "success": true, "error": "", "message": "当前行动力已调整", "snapshot": get_combat_tuning_snapshot()}


func _can_modify_live_ap() -> bool:
	if not _can_edit_combat_tuning_config() or not is_battle_active or battle_result != BattleResult.NONE:
		return false
	if not is_instance_valid(entity_manager) or not is_instance_valid(entity_manager.player_entity) or entity_manager.player_entity.attribute_set == null:
		return false
	return entity_manager.player_entity.attribute_set.get_attribute("action_points") != null


func _tuning_result(ok_flag: bool, error_text: String) -> Dictionary:
	return {
		"ok": ok_flag, "success": ok_flag, "error": error_text, "message": error_text,
		"tuning": _combat_tuning.clone(), "snapshot": get_combat_tuning_snapshot(),
	}

#endregion


#region 时间轴调度与行动结算

# 时间轴推进经过特定刻度，初始化执行状态；敌方行动遇在途飞牌时暂缓派发并保留时间轴等待。
func _on_timeline_action_triggered(action: CombatAction) -> void:
	if not is_battle_active or action == null or not timeline.is_pending_action(action):
		return
	_next_execution_id += 1
	_active_execution_id = _next_execution_id
	_active_action = action
	_transition_wait_execution_id = 0
	_next_effect_id = 0
	_pending_presentation_effects.clear()
	_presentation_dispatch_open = true
	if action.is_player and _pending_card_exit != null:
		_card_exit_execution_id = _active_execution_id
		if timeline.has_enemy_action_in_current_advance():
			_card_exit_effect_id = _register_presentation_effect()
		else:
			# 飞牌可继续播放，不占用下一张牌的操作窗口。
			_reset_card_exit_tracking()
	elif not action.is_player and _pending_card_exit != null:
		_card_exit_execution_id = _active_execution_id
		_card_exit_effect_id = 0
		return
	_dispatch_action(action, _active_execution_id)


# 执行实际行动派发：敌方攻击通知、属性结算、增伤与卡牌增益，随后收口表现凭据。
func _dispatch_action(action: CombatAction, execution_id: int) -> void:
	if not _is_action_presentation_current(action, execution_id):
		return
	if not action.is_player and action.action_type == "attack":
		var effect_id := _register_presentation_effect() if enemy_attack_started.has_connections() else 0
		enemy_attack_started.emit(action.source_id, execution_id, effect_id)
	# 1. 实体数值结算：交由 EntityManager 结算护盾、生命等属性冲击与实体 Buff
	_apply_next_attack_buffs(action)
	entity_manager.execute_action(action)
	# 同帧结算后才知道是否致死，普通攻击仍使用原来的命中回调。
	if is_battle_active and action.is_player and action.is_player_attack and player_attack_started.has_connections():
		var wait_recovery := _pending_victory_execution_id == execution_id or timeline.has_enemy_action_in_current_advance()
		player_attack_started.emit(execution_id, _register_presentation_effect(), wait_recovery)
	if _pending_victory_execution_id == execution_id:
		_presentation_dispatch_open = false
		_try_finish_action_presentation()
		return

	# 当前攻击先使用旧增伤，战斗仍在进行时再登记它授予的新效果。
	if is_battle_active and action.is_player and not action.next_attack_buffs.is_empty():
		_pending_next_attack_buffs.append_array(action.next_attack_buffs)
		_queue_hud_refresh()

	# 2. 卡牌增益结算：若该行动包含对卡牌的修改，转发给 CardManager
	for card_buff in action.card_buffs:
		card_manager.apply_buff_to_all_hand_cards(card_buff)

	# 派发窗口关闭后，只有全部实际启动的表现均完成才确认原行动。
	_presentation_dispatch_open = false
	_try_finish_action_presentation()


# 在玩家 Attack 的伤害进入护盾与 HP 结算前，按先加后乘消费待用增伤。
func _apply_next_attack_buffs(action: CombatAction) -> void:
	if _pending_next_attack_buffs.is_empty() or not action.is_player or not action.is_player_attack:
		return
	if not entity_manager.has_active_enemy or (action.target_id != "enemy" and action.target_id != entity_manager.enemy_entity.entity_id):
		return
	for impact in action.attribute_impacts:
		if impact.attribute_name != "hp" or impact.value >= 0.0:
			continue
		_pending_next_attack_buffs.sort_custom(func(a: CardBuff, b: CardBuff): return a.mod_type < b.mod_type)
		var damage := -impact.value
		for buff in _pending_next_attack_buffs:
			damage = buff.apply_modifier(damage)
		if is_finite(damage):
			impact.value = -roundf(damage)
		else:
			push_error("[BattleManager] 下一次攻击增伤计算超出可表示范围，使用原始伤害。")
		_pending_next_attack_buffs.clear()
		_queue_hud_refresh()
		return


# 为本次行动登记一个视觉完成凭据；同步失败也须归还该凭据。
func _register_presentation_effect() -> int:
	if not _presentation_dispatch_open or not is_battle_active or _active_action == null:
		return 0
	_next_effect_id += 1
	_pending_presentation_effects[_next_effect_id] = true
	return _next_effect_id


# 只接受当前行动尚未完成的效果，旧回调无法放行新行动。
func notify_visual_completed(execution_id: int, effect_id: int) -> bool:
	if execution_id <= 0 or execution_id != _active_execution_id:
		return false
	if not _pending_presentation_effects.has(effect_id):
		return false
	_pending_presentation_effects.erase(effect_id)
	_try_finish_action_presentation()
	return true


# 调试面板仅能在调试版修改本次远征表现间隔。
func set_debug_action_delay(seconds: float) -> bool:
	if not OS.is_debug_build() or not is_finite(seconds) or seconds < 0.0 or seconds > 1.0:
		return false
	action_transition_delay = snappedf(seconds, 0.01)
	return true


# 每帧读取间隔，调整时扣除已等待时间，暂停期间不累计。
func _wait_transition(execution_id: int) -> void:
	var elapsed := 0.0
	while _transition_wait_execution_id == execution_id and (get_tree().paused or elapsed < action_transition_delay):
		await get_tree().process_frame
		if not is_inside_tree() or _transition_wait_execution_id != execution_id:
			return
		if not get_tree().paused:
			elapsed += get_process_delta_time()


# 飞牌结束后等待统一行动间隔；等待令牌或行动失效时安全退出，不重复派发。
func _wait_before_enemy_action(action: CombatAction, execution_id: int) -> void:
	if not _is_action_presentation_current(action, execution_id) or not _presentation_dispatch_open:
		return
	if action_transition_delay > 0.0:
		if _transition_wait_execution_id == execution_id:
			return
		_transition_wait_execution_id = execution_id
		await _wait_transition(execution_id)
		if _transition_wait_execution_id != execution_id:
			return
		_transition_wait_execution_id = 0
	if not _is_action_presentation_current(action, execution_id) or not _presentation_dispatch_open:
		if _active_action == action and _active_execution_id == execution_id:
			_clear_action_presentation(true)
		return
	_dispatch_action(action, execution_id)


# 先补排敌方，再判断本次推进是否还有下一行动需要间隔。
func _try_finish_action_presentation() -> void:
	if _presentation_dispatch_open or not _pending_presentation_effects.is_empty():
		return
	if _pending_victory_execution_id > 0 and _pending_victory_execution_id == _active_execution_id:
		_finalize_battle_end(true)
		return
	var action := _active_action
	if action == null:
		return
	if not _is_action_presentation_current(action, _active_execution_id):
		_clear_action_presentation(true)
		return
	if not action.is_player and action != _last_replenished_enemy_action:
		_enemy_action_schedule_succeeded = false
		if entity_manager.plan_next_enemy_action(timeline.current_time, action.source_id):
			if _enemy_action_schedule_succeeded:
				_last_replenished_enemy_action = action
			else:
				push_error("BattleManager ： Enemy action replenishment failed: Timeline rejected the action")
		else:
			push_error("BattleManager ： Enemy action replenishment failed: actor is unavailable or planning failed")
	if timeline.has_next_action_in_current_advance() and action_transition_delay > 0.0:
		var execution_id := _active_execution_id
		if _transition_wait_execution_id == execution_id:
			return
		_transition_wait_execution_id = execution_id
		_wait_for_action_transition_delay(action, execution_id)
		return
	_complete_action_presentation(action, _active_execution_id)


# 等待期间用执行身份令牌隔离已取消或已替换的行动。
func _wait_for_action_transition_delay(action: CombatAction, execution_id: int) -> void:
	await _wait_transition(execution_id)
	if _transition_wait_execution_id != execution_id:
		return
	_transition_wait_execution_id = 0
	if not _is_action_presentation_current(action, execution_id):
		if _active_action == action and _active_execution_id == execution_id:
			_clear_action_presentation(true)
		return
	_complete_action_presentation(action, execution_id)


# 仅在等待结束且原行动仍有效时确认完成。
func _complete_action_presentation(action: CombatAction, execution_id: int) -> void:
	if _presentation_dispatch_open or not _pending_presentation_effects.is_empty():
		return
	if not _is_action_presentation_current(action, execution_id):
		if _active_action == action and _active_execution_id == execution_id:
			_clear_action_presentation(true)
		return
	_clear_action_presentation()
	timeline.notify_action_finished(action)


# 校验行动身份、执行身份与 Timeline 门闩仍然匹配。
func _is_action_presentation_current(action: CombatAction, execution_id: int) -> bool:
	return (
		is_battle_active
		and action != null
		and _active_action == action
		and _active_execution_id == execution_id
		and timeline.is_pending_action(action)
	)


# 战斗结束或重启时丢弃旧行动的全部视觉完成凭据。
func _clear_action_presentation(cancel_effects: bool = false) -> void:
	_pending_victory_execution_id = 0
	var cancelled_execution_id := _active_execution_id if cancel_effects else 0
	_active_action = null
	_active_execution_id = 0
	_transition_wait_execution_id = 0
	_next_effect_id = 0
	_pending_presentation_effects.clear()
	_presentation_dispatch_open = false
	if cancelled_execution_id > 0:
		_reset_card_exit_tracking()
		action_presentation_cancelled.emit(cancelled_execution_id)


# 清除上一张已确认出牌卡牌的离场身份。
func _reset_card_exit_tracking() -> void:
	_pending_card_exit = null
	_card_exit_execution_id = 0
	_card_exit_effect_id = 0


# 时间轴流动过程中分段广播流逝时间：推进手牌限时 Buff
func _on_timeline_time_advanced(delta_time: int) -> void:
	card_manager.advance_hand_buffs_time(delta_time)
	entity_manager.advance_player_resource_regeneration(delta_time)
	_queue_hud_refresh()


# 单次出牌导致的时间推移与沿途动作全部结算完成
func _on_timeline_advancement_finished() -> void:
	if is_battle_active:
		_set_internal_input_locked(false)


# 外部取消原行动时立即撤销表现凭据和在途效果。
func _on_timeline_pending_action_changed(is_pending: bool) -> void:
	if not is_pending and _active_action != null and not timeline.is_pending_action(_active_action):
		_clear_action_presentation(true)

#endregion


#region 子系统事件中继与转发

# 敌人 AI 决策完毕，将生成的行动压入时间轴排期
func _on_enemy_action_generated(action: CombatAction) -> void:
	_enemy_action_schedule_succeeded = false
	if not _is_starting_battle and not is_battle_active:
		push_error("BattleManager ： Enemy action scheduling failed: battle is inactive")
		return
	_enemy_action_schedule_succeeded = timeline.add_action(action)
	if _enemy_action_schedule_succeeded:
		print("BattleManager ： Enemy action scheduled at time %d for %s" % [action.trigger_time, action.source_id])
	else:
		push_error("BattleManager ： Enemy action scheduling failed for %s" % action.source_id)


# 转发实体/卡牌系统的视觉请求给外部展示层
func _on_visual_effect_generated(visual_type: String, data: Dictionary) -> void:
	visual_effect_requested.emit(visual_type, data)


# 玩家最后一个行动的受击余波独立播放，敌方仍有排期时等待完整反馈。
func _hit_effect_id() -> int:
	if _active_action != null and _active_action.is_player and not timeline.has_enemy_action_in_current_advance():
		return 0
	return _register_presentation_effect()


# 无敌接触不伪造生命损失事件。
func _on_enemy_hit_blocked(target_id: String) -> void:
	if enemy_hit_blocked.has_connections():
		enemy_hit_blocked.emit(target_id, _active_execution_id, _hit_effect_id())


# 将已经发生的生命损失向远征层报告，不让实体依赖世界表现节点。
func _on_health_damage_applied(target_id: String, source_id: String, amount: float) -> void:
	var effect_id := _hit_effect_id() if health_damage_applied.has_connections() else 0
	health_damage_applied.emit(target_id, source_id, amount, _active_execution_id, effect_id)


# 实体阵亡时截取玩家战后 HP，再清理本场战斗。
func _on_entity_died(entity: CombatEntity) -> void:
	if not is_battle_active:
		return
	if _pending_victory_execution_id > 0:
		return
	if not entity.is_player and _presentation_dispatch_open and _active_action != null and _active_action.is_player_attack and _active_action.is_player:
		_pending_victory_execution_id = _active_execution_id
		_internal_input_locked = true
		_apply_effective_input_lock()
		_wait_for_victory_timeout(_active_execution_id)
		return
	_finalize_battle_end(not entity.is_player)


# 表现丢失时仍能结束本场战斗，旧计时器不得影响新行动。
func _wait_for_victory_timeout(execution_id: int) -> void:
	await get_tree().create_timer(3.0, false).timeout
	if is_battle_active and execution_id == _pending_victory_execution_id:
		push_warning("[BattleManager] 致死攻击表现超时，完成结算")
		_finalize_battle_end(true)


# 胜负只派发一次，不继续推进已结束的时间轴。
func _finalize_battle_end(is_player_victory: bool) -> void:
	is_battle_active = false
	_action_settlement_active = false
	_pending_next_attack_buffs.clear()
	clear_battle_consumable_bridge()
	var player_current_hp := 0.0
	if is_player_victory:
		var hp := entity_manager.player_entity.attribute_set.get_attribute("hp")
		# computed_value 包含实际增减，排除临时 Buff 与公式。
		player_current_hp = hp.computed_value if hp != null else NAN
	_hovered_runtime_card = null
	_clear_ap_feedback()
	entity_manager.clear_player_action_points_state()
	combat_hud.clear_intent_preview()
	_presentation_input_ready = false
	_internal_input_locked = true
	_clear_action_presentation(true)
	timeline.cancel_advancement()
	_last_replenished_enemy_action = null
	_apply_battle_presentation()
	_apply_effective_input_lock()
	
	battle_result = BattleResult.VICTORY if is_player_victory else BattleResult.DEFEAT
	_refresh_hud()
	print("[BattleManager] 战斗结束！胜者: ", "玩家" if is_player_victory else "敌人")
	battle_ended.emit(BattleEndedEvent.new(is_player_victory, player_current_hp))


# 更新 Battle 内部交互锁，并与远征表现门闩合并。
func _set_internal_input_locked(is_locked: bool) -> void:
	_internal_input_locked = is_locked
	_apply_effective_input_lock()


# 显隐战斗 UI，BattleSystem 本身保持运行。
func _apply_battle_presentation() -> void:
	battle_ui.visible = is_battle_active and _presentation_input_ready
	if not battle_ui.visible:
		_hovered_runtime_card = null
		combat_hud.clear_intent_preview()
	if not battle_ui.visible and card_manager != null and card_manager.player_hand_deck != null:
		card_manager.player_hand_deck.set_discard_mode(false)
		if combat_hud != null:
			combat_hud.hide_intent_tooltip()
	if _dependencies_ready:
		_queue_hud_refresh()


# 仅在最终锁状态变化时向手牌广播。
func _apply_effective_input_lock() -> void:
	var should_lock := (
		not is_battle_active
		or _internal_input_locked
		or not _presentation_input_ready
	)
	if should_lock == _effective_input_locked:
		return
	_effective_input_locked = should_lock
	if should_lock:
		_hovered_runtime_card = null
		combat_hud.clear_intent_preview()
	input_lock_changed.emit(should_lock)
	card_manager.set_input_locked(should_lock)


#endregion
