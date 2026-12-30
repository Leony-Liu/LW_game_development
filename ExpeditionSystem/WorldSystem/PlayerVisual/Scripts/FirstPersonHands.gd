## 探索左手与火焰共用运动坐标系，战斗右手切换持剑双帧。
## 只接受表现状态，不改变灯光、燃油或玩家控制。
extends CanvasLayer

const SETTINGS := [
	["构图","hand_enabled","启用二维手部",true,0,1,1],
	["构图","hand_x","水平偏移",0,-240,180,1],
	["构图","hand_y","垂直偏移",0,-180,200,1],
	["构图","hand_scale","整体缩放",0.60,0.36,0.88,0.01],
	["构图","hand_angle","旋转角度",0,-15,15,1],
	["运动","hand_breath","呼吸幅度",3,0,16,1],
	["运动","hand_walk","行走摆幅",12,0,35,1],
	["运动","hand_run","奔跑摆幅",20,0,50,1],
	["运动","hand_lag","转向惯性",0.55,0,1,0.01],
	["运动","hand_return","回弹速度",9,2,22,1],
	["火焰","hand_fire","火焰大小",0.14,0.04,0.20,0.005],
	["火焰","hand_fx","灯芯水平偏移",0,-60,60,1],
	["火焰","hand_fy","灯芯垂直偏移",0,-60,60,1],
	["火焰","hand_flicker","闪烁幅度",1.0,0,3,0.05],
	["光照","hand_env","环境影响",0.72,0,1,0.01],
	["光照","hand_floor","最低亮度",0.19,0,1,0.01],
	["光照","hand_warm","暖光强度",0.9,0,2,0.01],
]
const GRIP := Vector2(715, 320)
var _settings := {}
var _lantern: LanternController
var _phase := 0.0
var _age := 0.0
var _amplitude := 0.0
var _velocity := 0.0
var _running := false
var _lag := Vector2.ZERO
var _mode := ""
var _lit := false
var _energy := 0.0
var _idle: Texture2D
var _strike: Texture2D
var _sword_offset := Vector2.ZERO
@onready var _right: Node2D = $RightMotion
@onready var _weapon: Sprite2D = $RightMotion/WeaponHand
@onready var _motion: Node2D = $Motion
@onready var _hand: Sprite2D = $Motion/Hand
@onready var _fire: Sprite2D = $Motion/Flame

# 基地不加载远征纹理。
func _ready() -> void:
	set_process(false)
	for item: Array in SETTINGS:
		_settings[item[1]] = item[3]

# 先检查两张图，再切换灯体，失败时保留三维表现。
func setup(lantern: LanternController) -> bool:
	_lantern = lantern
	if not lantern:
		return false
	_idle = load("res://Arts/FirstPerson/RightHandSwordIdle.png") as Texture2D
	_strike = load("res://Arts/FirstPerson/RightHandSwordAttack.png") as Texture2D
	_weapon.texture = _idle
	_hand.texture = load("res://Arts/FirstPerson/LeftHandLantern.png") as Texture2D
	_fire.texture = load("res://Arts/FirstPerson/LanternFlame.png") as Texture2D
	if not _hand.texture or not _fire.texture:
		push_warning("[FirstPersonHands] 缺少纹理，保留三维提灯")
		return false
	get_viewport().size_changed.connect(_update_layout)
	return apply_tuning(_settings)

# 二维与三维只显示其一，模式隐藏时仍保留照明。
func set_enabled(active: bool) -> bool:
	if not _hand.texture or not _fire.texture or not _lantern.set_model_visible(not active):
		return false
	_settings.hand_enabled = active
	set_mode(_mode)
	return true

# 探索显示提灯，战斗显示持剑右手。
func set_mode(mode: String) -> void:
	_mode = mode
	_motion.visible = mode == "explore"
	_right.visible = mode == "battle" and _idle != null
	visible = (_motion.visible or _right.visible) and _settings.hand_enabled
	set_process(visible)
	if not visible:
		_lag = Vector2.ZERO
		_amplitude = 0.0
		_velocity = 0.0
	_update_layout()

# 两张画布共用底边锚点；只偏移表现，不改变镜头或角色位置。
func set_sword_pose(striking: bool, offset: Vector2 = Vector2.ZERO) -> bool:
	_weapon.texture = _strike if striking else _idle
	_sword_offset = offset
	_update_layout()
	return visible and _right.visible and _weapon.texture != null


# 按地面速度驱动步态。
func update_movement(speed: float, grounded: bool, sprinting: bool) -> void:
	_velocity = speed if grounded else 0.0
	_running = sprinting

# 限制瞬间转身的最大位移。
func update_view(yaw_delta: float, pitch_delta: float) -> void:
	if visible:
		_lag = (_lag + Vector2(yaw_delta, pitch_delta) * 140.0).limit_length(32.0)

# 点灭和强度来自真实灯光，围绕灯芯伸缩。
func set_lantern_state(lit: bool, intensity: float) -> void:
	_lit = lit
	_energy = intensity
	var power := clampf(1.0 + (intensity - 1.0) * _settings.hand_flicker, 0.0, 1.6) if lit and intensity > 0.0 else 0.0
	_fire.visible = power > 0.0
	_fire.scale = Vector2(1.0, 0.3 + 0.7 * power) * _settings.hand_fire
	_fire.modulate.a = minf(power, 1.0)
	_hand.material.set_shader_parameter("power", power)

# 调试面板已校验范围，暂停时也立即更新。
func apply_tuning(values: Dictionary) -> bool:
	if not set_enabled(values.hand_enabled):
		return false
	for key: String in _settings:
		_settings[key] = values[key]
	_hand.material.set_shader_parameter("influence", _settings.hand_env)
	_hand.material.set_shader_parameter("floor_light", _settings.hand_floor)
	_hand.material.set_shader_parameter("warmth", _settings.hand_warm)
	_fire.position = Vector2(722 + _settings.hand_fx, 1150 + _settings.hand_fy)
	set_lantern_state(_lit, _energy)
	_update_layout()
	return true

# 起步、急停与视角惯性按时间平滑过渡。
func _process(delta: float) -> void:
	_age += delta
	var target := 0.0
	if _velocity > 0.2:
		_phase += delta * (10.5 if _running else 7.2)
		target = _settings.hand_run if _running else _settings.hand_walk
	var decay := exp(-delta * _settings.hand_return)
	_amplitude = lerpf(target, _amplitude, decay)
	_lag *= decay
	_update_layout()

# 以左下为基准，绕握点旋转。
func _update_layout() -> void:
	var size := get_viewport().get_visible_rect().size
	var unit := minf(size.y / 1080.0, size.x / 1920.0)
	if _right.visible:
		var factor := minf(size.y / 1086.0, size.x / 1448.0)
		_right.scale = Vector2.ONE * factor
		_right.position = size + (Vector2(-1448, -1086) + _sword_offset) * factor
	var bob := Vector2(sin(_phase), cos(2.0 * _phase) * 0.60) * _amplitude
	bob.y += sin(_age * 1.8) * _settings.hand_breath
	var grip := Vector2(405 + _settings.hand_x, -590 + _settings.hand_y)
	_motion.scale = Vector2.ONE * unit * _settings.hand_scale
	_motion.rotation = deg_to_rad(_settings.hand_angle + bob.x * 0.045)
	_motion.position = Vector2(0, size.y) + (grip + bob + _lag * _settings.hand_lag) * unit - _motion.transform.basis_xform(GRIP)
	# 限制袖子两条裁切边，避免急转与缩放时露出直线。
	var left := maxf((_motion.transform * Vector2(0, 980)).x, (_motion.transform * Vector2(0, 1536)).x)
	var bottom := minf((_motion.transform * Vector2(0, 1536)).y, (_motion.transform * Vector2(200, 1536)).y)
	_motion.position += Vector2(minf(-unit - left, 0.0), maxf(size.y + unit - bottom, 0.0))

# 组件单独移除时也恢复三维模型。
func _exit_tree() -> void:
	if is_instance_valid(_lantern):
		_lantern.set_model_visible(true)
