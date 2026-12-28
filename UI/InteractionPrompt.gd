## 共享基地与远征的屏幕白墨提示，仅接收展示数据。
## 目标选择、操作执行和库存结算均由调用方负责。
extends VBoxContainer

const Contracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")

var _fade: Tween


# 展示当前操作，只有从隐藏转为可见时才淡入。
func show_action(action_text: String) -> void:
	if action_text.is_empty():
		hide_prompt()
		return
	%ItemName.hide()
	%Action.text = "[F]  " + action_text
	if visible:
		return
	modulate.a = 0.0
	show()
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", 1.0, 0.1)


# 拾取提示仅显示名称与 F 操作；失败时在操作旁附带简短原因。
func show_loot(preview: Contracts.ExpeditionLootPickupPreview, message: String) -> void:
	if preview == null or preview.loot == null:
		hide_prompt()
		return
	show_action("拾取" if message.is_empty() else "拾取  ·  " + message)
	%ItemName.text = preview.loot.display_name
	%ItemName.show()


# 收起时取消未完成的过渡，避免旧反馈跨目标残留。
func hide_prompt() -> void:
	if not visible:
		return
	if _fade != null:
		_fade.kill()
		_fade = null
	hide()
	%Action.text = ""
	%ItemName.text = ""
