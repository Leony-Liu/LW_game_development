## 管理单手剑双帧、镜头冲击、音效与特效，不参与伤害计算。
## 由战斗决定命中或收剑时归还凭据，取消时清除残余运动。
class_name PlayerAttackFeedback
extends Node

signal impact_reached(execution_id: int)
signal recovery_finished(execution_id: int)

const Hands = preload("res://ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/FirstPersonHands.gd")
const IMPACT := 0.04
const HOLD_END := 0.10
const RETURN := 0.25
const END := 0.50
@export var pivot: Node3D
@export var hands: Hands

var _execution := 0
var _elapsed := 0.0
var _completion := Callable()
var _impacted := false
var _wait_recovery := false
var _loaded := false
@onready var _swing: AudioStreamPlayer = $SwingAudio
@onready var _hit: AudioStreamPlayer = $ImpactAudio
@onready var _slash: Sprite2D = $AttackEffects/Slash
@onready var _impact: Sprite2D = $AttackEffects/Impact

# 基地不加载攻击资源。
func _ready() -> void:
	set_process(false)


# 仅攻击发生时加载可选特效，缺图不阻止行动派发。
func play_attack(execution_id: int, wait_recovery: bool, completion: Callable) -> bool:
	interrupt_recovery()
	if not is_instance_valid(hands) or not is_instance_valid(pivot):
		return false
	if not hands.set_sword_pose(true, Vector2(115, 65)):
		hands.set_sword_pose(false)
		return false
	if not _loaded:
		_slash.texture = load("res://Arts/FirstPerson/SwordSlash.png") as Texture2D
		_impact.texture = load("res://Arts/FirstPerson/SwordImpact.png") as Texture2D
		_swing.stream = load("res://Arts/FirstPerson/SwordSwing.wav") as AudioStream
		_hit.stream = load("res://Arts/FirstPerson/SwordHit.wav") as AudioStream
		_loaded = true
	_elapsed = 0.0
	_impacted = false
	_execution = execution_id
	_wait_recovery = wait_recovery
	_completion = completion
	if _swing.stream:
		_swing.play()
	_slash.visible = true
	_slash.modulate.a = 0.85
	_slash.position = get_viewport().get_visible_rect().size * Vector2(0.41, 0.42)
	_slash.scale = Vector2.ONE * get_viewport().get_visible_rect().size.y / 1720.0
	set_process(true)
	return true


# 按一次累计时间跨过各阶段，低帧率时也只发出一次命中。
func _process(delta: float) -> void:
	_elapsed += delta
	# 下一帧将超过动作前 10% 时，在本帧提前显示命中。
	if not _impacted and _elapsed < IMPACT and _elapsed + delta <= END * 0.1:
		var progress := _elapsed / IMPACT
		hands.set_sword_pose(true, Vector2(115, 65) * (1.0 - progress))
		pivot.position.z = -0.065 * progress
		return
	if not _impacted:
		_impacted = true
		var current := _execution
		_play_impact()
		if _execution != current:
			return
	_play_recovery()


# 命中反馈与逻辑扣血分离，快速出牌时立即释放表现凭据。
func _play_impact() -> void:
	hands.set_sword_pose(true)
	if _hit.stream:
		_hit.play()
	_impact.position = get_viewport().get_visible_rect().size * Vector2(0.50, 0.46)
	_impact.visible = true
	impact_reached.emit(_execution)
	if not _wait_recovery:
		_complete()


# 只移动专用镜头节点；前六十毫秒保持挥剑姿势，随后下沉切回待机。
func _play_recovery() -> void:
	var t := maxf(0.0, _elapsed - IMPACT)
	var decay := 1.0 - clampf(t / 0.19, 0.0, 1.0)
	pivot.position = Vector3(-0.022 * cos(t * 68.0), 0.012 * sin(t * 80.0), -0.065) * decay
	_slash.modulate.a = 0.85 * maxf(0.0, 1.0 - t / 0.10)
	_impact.modulate.a = maxf(0.0, 1.0 - t / 0.13)
	_impact.scale = Vector2.ONE * get_viewport().get_visible_rect().size.y / 4800.0 * (1.0 + minf(t * 5.0, 0.5))
	if _elapsed >= END:
		var finished := _execution
		interrupt_recovery()
		recovery_finished.emit(finished)
	elif _elapsed >= RETURN:
		var remaining := (END - _elapsed) / (END - RETURN)
		hands.set_sword_pose(false, Vector2(100, 680) * remaining * remaining)
	elif _elapsed > HOLD_END:
		var fall := (_elapsed - HOLD_END) / (RETURN - HOLD_END)
		hands.set_sword_pose(true, Vector2(0, 570) * fall * fall)


# 先清除再回调，防止同步重入重复归还凭据。
func _complete() -> void:
	var callback := _completion
	_completion = Callable()
	if callback.is_valid():
		callback.call()


# 中断旧后摇，已播放的命中音允许短暂重叠。
func interrupt_recovery() -> void:
	if _execution == 0:
		return
	set_process(false)
	_execution = 0
	_slash.visible = false
	_impact.visible = false
	if is_instance_valid(pivot):
		pivot.position = Vector3.ZERO
	if is_instance_valid(hands) and hands.is_inside_tree():
		hands.set_sword_pose(false)
	_complete()


# 战斗结束时同时停止所有声音。
func cancel_feedback() -> void:
	interrupt_recovery()
	_swing.stop()
	_hit.stop()


# 离树时不保留镜头偏移和等待。
func _exit_tree() -> void:
	cancel_feedback()
