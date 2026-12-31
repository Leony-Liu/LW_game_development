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
var _approach_progress := 0.0
var _mode := ""
var _lit := false
var _energy := 0.0
var _idle: Texture2D
var _strike: Texture2D
var _sword_offset := Vector2.ZERO
var _sword_enabled := true
var _hide_in_modal := false
var _setup_complete := false
@onready var _right: Node2D = $RightMotion
@onready var _weapon: Sprite2D = $RightMotion/WeaponHand
@onready var _motion: Node2D = $Motion
@onready var _hand: Sprite2D = $Motion/Hand
@onready var _fire: Sprite2D = $Motion/Flame

# 初始化正式手部参数默认副本；素材在 setup 中按实例配置加载。
func _ready() -> void:
	set_process(false)
	for item: Array in SETTINGS:
		_settings[item[1]] = item[3]

# 按持剑与模态隐藏配置加载素材，检查通过后切换三维灯体模型显隐。
func setup(lantern: LanternController, sword_enabled: bool = true, hide_in_modal: bool = false) -> bool:
	_lantern = lantern
	_sword_enabled = sword_enabled
	_hide_in_modal = hide_in_modal
	_setup_complete = false
	_sword_offset = Vector2.ZERO
	if not is_instance_valid(lantern):
		push_warning("[FirstPersonHands] 缺少提灯控制器，保留三维提灯")
		return false
	_idle = (load("res://Arts/FirstPerson/RightHandSwordIdle.png") as Texture2D) if _sword_enabled else null
	_strike = (load("res://Arts/FirstPerson/RightHandSwordAttack.png") as Texture2D) if _sword_enabled else null
	if _sword_enabled and (_idle == null or _strike == null):
		push_warning("[FirstPersonHands] 缺少右手持剑纹理，保留三维提灯")
		_idle = null
		_strike = null
		_weapon.texture = null
		_lantern.set_model_visible(true)
		return false
	_weapon.texture = _idle
	_hand.texture = load("res://Arts/FirstPerson/LeftHandLantern.png") as Texture2D
	_fire.texture = load("res://Arts/FirstPerson/LanternFlame.png") as Texture2D
	if not _hand.texture or not _fire.texture:
		push_warning("[FirstPersonHands] 缺少纹理，保留三维提灯")
		visible = false
		_motion.visible = false
		_fire.visible = false
		_lantern.set_model_visible(true)
		return false
	if not get_viewport().size_changed.is_connected(_update_layout):
		get_viewport().size_changed.connect(_update_layout)
	var state := lantern.get_light_visual_state()
	_lit = state.lit
	_energy = state.intensity
	if not apply_tuning(_settings):
		visible = false
		_lantern.set_model_visible(true)
		return false
	_setup_complete = true
	return true

# 二维与三维灯体模型只显示其一，真实世界光源不受影响。
func set_enabled(active: bool) -> bool:
	if not _hand.texture or not _fire.texture or not is_instance_valid(_lantern) or not _lantern.set_model_visible(not active):
		return false
	_settings.hand_enabled = active
	set_mode(_mode)
	return true

# 按实例配置、模式与 hand_enabled 计算左右手显隐，不改动三维模型或调参开关。
func set_mode(mode: String) -> void:
	_mode = mode
	if mode != "preparing_battle":
		_approach_progress = 0.0
	if mode == "modal":
		_velocity = 0.0
		_amplitude = 0.0
	var hand_enabled: bool = _settings.hand_enabled
	var show_left: bool = (
		mode == "explore"
		or (mode == "modal" and not _hide_in_modal)
		or (mode == "preparing_battle" and _sword_enabled and _approach_progress < 1.0)
	) and hand_enabled
	var show_right: bool = (
		_sword_enabled
		and hand_enabled
		and mode in ["battle", "preparing_battle"]
		and _idle != null
	)
	_motion.visible = show_left
	_right.visible = show_right
	visible = show_left or show_right
	set_process(visible)
	if not visible:
		_lag = Vector2.ZERO
		_amplitude = 0.0
		_velocity = 0.0
		_running = false
	set_lantern_state(_lit, _energy)
	_update_layout()

# 接近期间两只手共用运镜进度。
func set_approach_progress(progress: float) -> void:
	if _mode == "preparing_battle":
		_approach_progress = clampf(progress, 0.0, 1.0)
		set_mode(_mode)


# 两张画布共用底边锚点；未启用持剑时安全拒绝右手表现。
func set_sword_pose(striking: bool, offset: Vector2 = Vector2.ZERO) -> bool:
	if not _sword_enabled or _idle == null or _strike == null:
		return false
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

# 点灭和强度来自真实灯光，围绕灯芯伸缩；手部隐藏时同步隐藏火焰。
func set_lantern_state(lit: bool, intensity: float) -> void:
	_lit = lit
	_energy = intensity
	var power := clampf(1.0 + (intensity - 1.0) * _settings.hand_flicker, 0.0, 1.6) if lit and intensity > 0.0 else 0.0
	_fire.visible = power > 0.0 and _motion.visible
	_fire.scale = Vector2(1.0, 0.3 + 0.7 * power) * _settings.hand_fire
	_fire.modulate.a = minf(power, 1.0)
	if _hand.material:
		_hand.material.set_shader_parameter("power", power)

# 调试面板已校验范围，暂停时也立即更新，并遵守当前模式显隐规则。
func apply_tuning(values: Dictionary) -> bool:
	for key: String in _settings:
		if not values.has(key):
			return false
	if not set_enabled(values.hand_enabled):
		return false
	for key: String in _settings:
		_settings[key] = values[key]
	_hand.material.set_shader_parameter("influence", _settings.hand_env)
	_hand.material.set_shader_parameter("floor_light", _settings.hand_floor)
	_hand.material.set_shader_parameter("warmth", _settings.hand_warm)
	_fire.position = Vector2(722 + _settings.hand_fx, 1150 + _settings.hand_fy)
	set_mode(_mode)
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

# 以左下为基准，绕握点旋转；右手未加载时只计算左手。
func _update_layout() -> void:
	if not is_inside_tree() or not _motion or not _hand:
		return
	var size := get_viewport().get_visible_rect().size
	var unit := minf(size.y / 1080.0, size.x / 1920.0)
	if _right.visible:
		var factor := minf(size.y / 1086.0, size.x / 1448.0)
		_right.scale = Vector2.ONE * factor
		_right.position = size + (Vector2(-1448, -1086) + _sword_offset) * factor
		if _mode == "preparing_battle":
			_right.position.y += 1086.0 * factor * (1.0 - smoothstep(0.25, 1.0, _approach_progress))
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

	if _mode == "preparing_battle":
		_motion.position.y += 1536.0 * unit * _settings.hand_scale * smoothstep(0.0, 0.75, _approach_progress)

# 组件单独移除时断开窗口适配并恢复三维灯体模型。
func _exit_tree() -> void:
	if is_inside_tree() and get_viewport() and get_viewport().size_changed.is_connected(_update_layout):
		get_viewport().size_changed.disconnect(_update_layout)
	if is_instance_valid(_lantern):
		_lantern.set_model_visible(true)
	set_process(false)
