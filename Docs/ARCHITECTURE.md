# ARCHITECTURE

## 0. 文档作用与阅读方式

本文记录当前实现的系统层级、SceneTree、接口、数据流和状态归属。精确文件导航见 `Docs/CODEMAP.md`；玩法规则见 `Docs/GAME_DESIGN.md`。场景装配以 `.tscn` 与 `project.godot` 为准，方法与信号以 `.gd` 为准。

| 标签 | 含义 |
| --- | --- |
| `[LIVE]` | 已核对当前保存配置或场景接线；不单独证明运行行为 |
| `[SOURCE]` | 当前源码支持，未声称完整运行时行为已验证 |
| `[VERIFY]` | 证据不足，结论待核对 |
| `[PLACEHOLDER]` | 文件或节点存在，已实现内容有限 |
| `[LEGACY]` | 当前仓库中的旧实现路径 |
| `[TARGET]` | 其他文档使用的目标态标签；本文不用于架构结论 |

树形图表示保存的 SceneTree，明确注明“概念分组”的图除外。`Resource` 与 `RefCounted` 是数据对象。

导航审计基线日期：2026-10-28，原覆盖 52 个项目脚本；后续玩家容器与场景恢复的限定改动见相关章节及第 12 节新增验证记录。本文不是完整依赖图或完整游戏验收记录。

## 1. 目录

| 章节 | 内容 |
| --- | --- |
| [2. 项目架构总览](#2-项目架构总览) | 顶层分组、SceneTree、Autoload |
| [3. 系统概览](#3-系统概览) | 系统位置与角色 |
| [4. Application 系统](#4-application-系统) | 应用入口与全局服务 |
| [5. ExpeditionSystem](#5-expeditionsystem) | 远征、世界、玩家表现、外层界面 |
| [6. BattleSystem](#6-battlesystem) | 战斗内部子系统 |
| [7. 数据结构与生命周期](#7-数据结构与生命周期) | 当前数据转换 |
| [8. 跨系统通信](#8-跨系统通信) | 已核实的方法、参数、信号 |
| [9. 状态归属摘要](#9-状态归属摘要) | 当前运行时状态持有者 |
| [10. 依赖方向审计](#10-依赖方向审计) | 脚本边界、保留例外与未修复问题 |
| [11. 内容生产就绪评估](#11-内容生产就绪评估) | 增量内容任务的可用范围与阻塞 |
| [12. 阶段收尾与验证记录](#12-阶段收尾与验证记录) | 当前收尾边界、既有逻辑证据与历史记录 |

## 2. 项目架构总览

### 顶层系统树

以下是概念分组，不是另一棵 SceneTree。`Application` 仅把入口场景 `MainMenu` 与已注册的 Autoload 服务放在一起说明；没有名为 `Application` 的节点或管理器。`PlayerVisualSystem` 也是文档分组，实际节点名见下方 SceneTree。`ExpeditionSystem` 是独立保存的场景，`BattleSystem` 是其中的常驻子场景。`[LIVE]`

```text
Application
├─ MainMenu
├─ GameManager
├─ SaveManager
├─ PlayerSaveManager
└─ Static Data
   ├─ AllCardData
   ├─ AllWeaponData
   └─ AllEnemyData

ExpeditionSystem
├─ ExpeditionManager
├─ WorldSystem
│  └─ PlayerVisualSystem（PlayerVisual 场景）
├─ BattleSystem
└─ UISystem
```

### 当前 SceneTree 抽象

`project.godot` 的主场景是 `MainMenuSystem/MainMenu.tscn`。远征保存场景的根节点实际名为 `Expedition‌System`，其中含 U+200C。`[LIVE]`

```text
MainMenu（主场景，Control；MainMenu.gd）

Expedition‌System（独立保存场景，Node）
├─ ExpeditionManager
├─ WorldSystem [WorldManager]
│  ├─ RoomSet
│  ├─ DoorSet
│  ├─ PlayerVisualRoot
│  │  └─ PlayerVisual [PlayerVisualManager]
│  └─ WorldGenerator
├─ BattleSystem [BattleManager]
└─ UISystem（CanvasLayer）
   ├─ VictoryPanel / GameOverPanel
   ├─ DeckEditor（共享 WeaponDeckEditor.tscn，默认隐藏）
   └─ ExpeditionMap（独立 Control 场景，运行时 _ready 隐藏）
```

### Autoload

| 名称 | 脚本 | 当前作用 |
| --- | --- | --- |
| `GameManager` | `Scripts/GameManager.gd` | 应用级 Start、进入远征、死亡返回与中断恢复 `[SOURCE]` |
| `SaveManager` | `Scripts/SaveManager.gd` | 存档槽、模块注册与 JSON 读写 `[LIVE][SOURCE]` |
| `AllCardData` | `Scripts/CardData/AllCardData.gd` | 从 CSV 数据集在内存构建并发布的 `CardData` 静态索引 `[LIVE][SOURCE]` |
| `AllWeaponData` | `Scripts/WeaponData/AllWeaponData.gd` | 静态武器定义索引；在 AllCardData 之后初始化 `[SOURCE]` |
| `AllEnemyData` | `Scripts/EnemyData/AllEnemyData.gd` | `EnemyData` 资源索引 `[LIVE][SOURCE]` |
| `PlayerSaveManager` | `Scripts/PlayerSaveManager.gd` | 位于静态数据库之后，协调武器恢复、保存与交接 `[SOURCE]` |
| `godot_mcp_runtime` | `addons/godot-mcp/` | 开发工具运行时 `[LIVE]` |

`project.godot` 保存 Forward Plus、1920×1080 UI 基准、1280×720 窗口覆盖和 `canvas_items/expand` 拉伸，以及全局 Theme/字体 UID。战斗通过 InputMap 的 `combat_draw_to_full`（F）、`combat_advance_time`（Space）接收操作；探索 PlayerController 与门/调试相机仍直接读取 WASD、Shift、E 等按键。已有 InputMap 项不能单凭名称视作对应玩法已实现或已支持重绑定。`[LIVE][SOURCE]`

## 3. 系统概览

| 系统 | 位置 | 类型 | 主要作用 |
| --- | --- | --- | --- |
| `MainMenu` | `MainMenuSystem/MainMenu.tscn` | 主场景 | 应用入口节点 |
| `GameManager` | `Scripts/GameManager.gd` | Autoload | 保存后提交应用级场景切换 |
| `SaveManager` | `Scripts/SaveManager.gd` | Autoload | 存档文件与模块生命周期 |
| `AllCardData` / `AllEnemyData` | `Scripts/CardData/` / `Scripts/EnemyData/` | Autoload | `AllCardData` 为 CSV 内存静态模板索引；`AllEnemyData` 为 `.tres` 静态资源索引 |
| `AllWeaponData` | `Scripts/WeaponData/AllWeaponData.gd` | Autoload | 静态武器定义加载与卡牌模板引用校验 |
| `ExpeditionManager` | `ExpeditionSystem/Scripts/ExpeditionManager.gd` | 场景节点 | 遭遇与战斗启动交接 |
| `PlayerSaveManager` | `Scripts/PlayerSaveManager.gd` | Autoload | 恢复/保存武器模型与卡牌交接；初始选择归应用配置 |
| `WorldSystem` | `ExpeditionSystem/WorldSystem/` | 场景子树 | 地图、房间、门与世界状态 |
| `PlayerVisual` | `ExpeditionSystem/WorldSystem/PlayerVisual/` | 子场景 | 玩家控制、相机与遇敌接近 |
| `BattleSystem` | `ExpeditionSystem/BattleSystem/` | 常驻子场景 | 单场战斗装配与协调 |
| `UISystem` | `ExpeditionSystem/ExpeditionSystem.tscn` | `CanvasLayer` | 结果面板与共享牌组窗口的组合；各自向 ExpeditionManager 上报意图 |

## 4. Application 系统

本节的 `Application` 只是阅读分组：`MainMenu` 是主场景节点，GameManager、SaveManager、静态数据库和 PlayerSaveManager 分别注册为 Autoload。GameManager 向玩家数据服务和新场景下发调用；远征协调器通过 death_confirmed 向上通知，不反向控制应用流程。远征内 World/Battle 交接仍由 ExpeditionManager 负责。`[SOURCE]`

### `MainMenu`

`MainMenu` 提供项目配置的场景入口，用可编辑的居中容器显示“开始游戏”和“退出游戏”，复用全局 Theme/字体；不承载远征、存档或战斗状态。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `MainMenuSystem/MainMenu.tscn`；`Control` 根挂载 `MainMenu.gd`，内部 CenterContainer / VBoxContainer / 两个 Button `[SOURCE]` |
| 输入 | `project.godot` 的 `run/main_scene` 指向该场景 |
| 输出 | Start 调用 `GameManager.start_game() -> bool` 并检查失败结果；正常进入 Base，中断标记为 true 时恢复玩家数据并直接进入新远征。Quit 调用 SceneTree.quit() `[SOURCE]` |

主场景 UID 保持 `uid://cu8ebs30en5qs`。Base 实例化已有完整 PlayerVisual.tscn，复用 CharacterBody3D、PlayerController、HeadController、提灯与主相机；共享受伤表现组件不接收 Base 战斗事件。Base.gd 只在活动 Base 接收 InputMap.interact（物理 E），按原生检测区选择最近设施并管理唯一模态；远征入口确认后调用 GameManager.start_expedition()，应用重入门闩阻止并发切换。P 临时入口已移除。Editor 直接运行 Expedition 时，GameManager 延迟启动同样完成恢复/初始化、牌组交接、保存与活动标记。已有两个测试设施及基础双牌组编辑窗口，其他设施与武器获取/切换仍未实现。`[SOURCE]`

### Base 设施与双牌组编辑

Base 仍是组合根：保留 Facility/testentrance 与 Facility/testcardeditor 的可见模型、变换、材质和 Lights；两者各新增 InteractionArea/CollisionShape3D。Base 导出 player_visual、entrance_area、editor_area、base_ui 必需引用。Area3D.overlaps_body() 只接受共享玩家的真实 CharacterBody3D；重叠时按距离选择一个设施，离开即隐藏提示。不新增通用设施框架。`[SOURCE]`

BaseUI.tscn（CanvasLayer）组合唯一提示 Label、ConfirmationDialog 和独立 WeaponDeckEditor.tscn（Control）。Base.gd 持有唯一模态状态、打开前的模式/鼠标状态和编辑武器引用；PlayerVisualManager.change_mode("modal") 统一关闭移动/视角并释放鼠标，取消、关闭或 Esc 后恢复。UI 只上报意图，确认失败保留模态供取消/重试；E 在打开前被消费，不用于确认按钮。`[SOURCE]`

WeaponDeckEditor 只有同一场景和卡面工厂，提供 `open_for_edit(WeaponInstance)`、兼容入口 `open_editor(WeaponInstance)`、`open_combat_view(Array[CardInstance])` 和 `close_editor()`。EDIT 保留双牌组编辑；COMBAT_VIEW 只隐藏 ReservePanel，保留 CombatPanel 的场景布局，使用原 Card.tscn 展示传入的实战卡牌。卡片和滚动区按实例禁用拖放/右键，编辑器出口再次验证模式与会话；只读状态不向 Base 发出转移请求，滚轮仍通过适配层的 PASS 传播。每次打开重建卡片，关闭清卡并重置为 EDIT，不触发保存。独立场景根节点可见，BaseUI 与远征 UISystem 的实例覆盖为隐藏。`[SOURCE]`

Base 在 `_input()` 消费 `toggle_weapon_deck_viewer`（物理 Tab），无模态时沿原 PlayerSaveManager 入口读取当前武器的 combat_deck，并复用 BaseUI 中已有窗口；Tab / ui_cancel / 关闭按钮结束只读模态。EDIT 和远征确认期间 Tab 不切换窗口；原 E 交互与 Base 转移/容量校验保持不变。`[SOURCE]`

编辑窗口接收当前 WeaponInstance，只读渲染两个容器。WeaponDeckCard.tscn 仅适配牌组输入和等比缩放，内部实例化既有 Card.tscn；CardLogic.presentation_only 禁用战斗输入与抽牌隐藏，display_instance(CardInstance) 直接绑定真实名称、类型、费用和描述，不创建 RuntimeCard。缺模板时显示诊断并保留真实卡牌位置，不生成替代内容。实战用四列 GridContainer + 纵向 ScrollContainer；备用用单行 HBoxContainer + 横向 ScrollContainer，滚轮由指针所在区域原生处理。`[SOURCE]`

DeckLayers 内的 CombatPanel 位于上方中间、ReservePanel 位于下方较宽区域，两者独立锚定并分开排列；实战仍为可调列数的纵向网格，备用仍为横向单行。两区卡面按模板 240:360 比例统一缩放，以 preferred_card_scale 为首选值，并受实际滚动区高度和网格宽度限制；CombatPadding 仅保留原生内边距，不再为覆盖区追加底部余量。面板及按钮预留忽略输入的空纹理槽；静态卡面内部仍忽略鼠标，仅适配层处理右键和拖放。Header/CloseButton 位于 DeckLayers 之外。Figma 接入及编辑入口见 Docs/UI_WORKFLOW.md；最终视觉与手感仍待用户人工验收。`[SOURCE]`

WeaponDeckCard / WeaponDeckRegion 只发右键或拖放意图；载荷含会话 ID、原容器 ID 和卡牌 UID。窗口拒绝旧会话/同容器请求，Base 验证源卡及容量后调用原 CardContainer.transfer_to()，将同一实例追加到另一容器末尾。保留武器 UID、卡牌 UID、modifiers 和其余顺序，实战满 20 时显示拒绝原因。打开/关闭不创建武器、不重置起始数组、不新增保存；编辑在内存立即生效，远征入口确认时沿既有流程保存，L/死亡边界不变。`[SOURCE]`

### `GameManager`

`GameManager` 使用既有 Autoload 承担应用流程。先加载并实例化目标场景，进入远征前经 PlayerSaveManager.get_current_weapon() 取得持久来源，调用 ExpeditionManager.initialize_player_data(source)，由 ExpeditionPlayerData 创建完整独立副本后才允许继续。来源不被远征保留。进入远征保存 active=true，死亡确认保存 active=false；保存成功才调用 SceneTree.change_scene_to_node()，原生切换失败时保存回原标记。若回滚写入也失败，会明确报错停止流程，不能声称已恢复磁盘状态。`[SOURCE]`

InputMap.return_to_base（物理 L）仅供开发调试：ExpeditionManager 的输入入口和 can_return_to_base()、GameManager.return_to_base() 均要求 OS.is_debug_build()，还须通过当前场景、探索、终局/战斗/结果和应用转换检查。调试返回明确不执行撤离奖励结算；仍与死亡确认复用 _return_to_base() → _save_and_transition(Base, false)。死亡确认走独立监听和私有返回路径，不受 debug 限制。保存失败保留远征、恢复内存标记，成功后仍保留现有武器与牌组；设计第 16 节的死亡资产损失尚未实现，本次不改变它。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `Scripts/GameManager.gd`；`GameManager` Autoload `[LIVE]` |
| 输入 | start_game()、start_expedition()、开发 return_to_base()、ExpeditionManager.death_confirmed / return_to_base_requested / extraction_requested(operation_id) |
| 输出与数据 | bool 返回请求是否成功提交；scene_changed 后解除重入门闩并报告完成。无地图或战斗快照。`[SOURCE]` |

### `SaveManager`

`SaveManager` 集中处理存档槽与文件读写，并通过 `SaveModule` 接口收集各模块的数据。模块负责提供和恢复自身数据；`SaveManager` 持有当前槽、元数据及模块注册表，不持有 World 或 Battle 的运行时事实。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `Scripts/SaveManager.gd` Autoload；接收 `SaveModule` 实例 `[LIVE][SOURCE]` |
| 输入 | `register_module(module)`、`create_new_save(slot_id, save_name)`、`load_slot(slot_id)`、`save_game()`、`unload_current_save()`；模块提供 `get_module_key()`、`get_save_data()`、`load_save_data(data)`、`clear_data()` |
| 输出 | `save_started`、`save_finished(success)`、`load_started`、`load_finished(success)`；读写 `user://saves/<slot_id>.json` |
| 数据 | `current_slot_id`、`current_metadata`、`_modules`；文件根字典含 `metadata` 与 `modules_data` |

create_new_save()/load_slot()/save_game() 返回 bool；create_new_save(..., save_immediately=false) 允许先初始化业务数据，不写入空白中间快照。SaveModule 新增 can_save() / try_load_save_data()，兼容旧 void load_save_data()；PlayerCardSaveModule 提供明确失败结果。加载先验证根结构和模块数据，缺可选模板保留持久记录，结构失败保留原槽位和文件；写入使用 .json.tmp、flush 和 rename 提交，不直接截断原文件。未注册模块原数据会保留。`[SOURCE]`

### `WeaponInstance`、`PlayerSaveManager` 与 `CardContainer`

WeaponInstance（Scripts/RefCounted/WeaponInstance.gd）表示具体武器：unique_id、weapon_id / weapon_data、combat_deck、reserve_deck。持久版本由 PlayerCardSaveModule 持有，远征版本由 ExpeditionPlayerData 独立持有。每把武器持有两个独立有序 CardContainer；新武器战斗容器容量 20，备用容器无额外上限。CardInstance 弱引用记录所属容器，add_card 拒绝已有归属，transfer_to 移动原对象并保留 UID，失败回到原位置。没有独立玩家卡牌仓库。`[SOURCE]`

PlayerSaveManager 协调恢复、保存和交接；PlayerCardSaveModule 保存 schema_version=2、owned_weapons、current_weapon_uid、expedition_was_active。模型允许多把武器，本切片只初始化一把，无切换或多武器 UI。默认槽位 user://saves/player_cards.json。缺少 CardData 的已存卡牌仍保留 ID、UID、modifiers 和位置，战斗转换诊断并跳过；无效结构或重复 UID 拒绝恢复，保留原文件。缺失 WeaponData 的既有武器保留模板 ID 与双牌组。`[SOURCE]`

GameManager 使用独立 NewGameConfig / Scripts/NewGame.tres 选择初始武器 3001；只有没有已有武器时调用 WeaponInstance.create_starting()，按两个静态数组逐项创建独立 UID，允许重复模板 ID。已有武器及空牌组只恢复，不补牌。原 testweapon 资源配置 combat 14 Attack + 6 Skill，reserve 6 Attack + 4 Skill；Attack 1001–1005 各 4 张，Skill 2001–2002 各 5 张。`[SOURCE]`

旧无版本模块：weapon_deck 前 20 张按序迁入 combat_deck，超限卡按序放入 reserve_deck，再追加原 warehouse。保留全部原卡牌 UID、modifiers 和各来源顺序，报告迁移及超限数。旧未初始化且容器皆空可按新游戏初始化；未初始化却已有卡牌、未知容器或损坏数据不猜测归属，拒绝恢复并保留原文件。迁移先发生在内存，下一次既定保存时写入新结构。`[SOURCE]`

只在进入远征前、死亡确认后与探索 L 主动返回时保存；无逐次编辑或行动自动保存。active=true 时下一次 Start 恢复武器并直接生成新远征；不保存地图、房间、敌人、EntityData、RuntimeCard、时间轴或战斗 Buff。本切片不新增死亡资产损失规则。`[SOURCE]`

### `ExpeditionPlayerData` 与独立复制

Task 3B：ExpeditionPlayerData 另拥有 `CardWorkbenchSession`，初始化接口扩展为 initialize_from_weapon(source, initial_soul=0, pool_source=Callable())。pool_source 为必需依赖：ExpeditionManager 注入 Callable(AllCardData, "get_card_pool")，模型本身不访问 Autoload；直接调用模型的其他使用者也须显式提供有效查询。武器复制、钱包和会话全部成功后才发布，失败不保留部分组件。clear() 先清理会话并释放其武器/钱包/生成器引用，再释放武器和清空钱包；新远征会话无候选。`[SOURCE]`

`Scripts/RefCounted/CardWorkbenchSession.gd` 只持有注入的远征武器、钱包、CardOfferGenerator，不反向引用玩家模型。begin_draw() 返回 Result 枚举：先检查会话、已有候选、Combat 空位与 3 Soul，再生成三个有效模板，生成成功才扣费并保存候选。已有候选返回 OFFER_ALREADY_PENDING，UI 通过 get_pending_offer() 取得保留顺序和模板引用的新数组；关闭 UI 不应调用 clear()，不退款、不替换候选，也不序列化。`[SOURCE]`

choose_card(index) 重查候选和容量，只有此时调用 CardInstance.new() 生成 UID 并追加到 Combat；成功后清候选，失败保留已购候选且不退款。delete_card(instance, "combat_deck"/"reserve_deck") 同时核对精确对象、UID 与容器归属，用 ExpeditionWallet.can_add_soul(1) 预检溢出，移除后入账 1 Soul；意外入账失败则把原对象按原索引放回。两个容器之间的 transfer_to 不经过删除逻辑，不发退款。一个交易门闩覆盖全部同步通知，防止扣费/退款信号重入；修订号使清理回调里的旧交易不能重新建立候选。`[SOURCE]`

pending_offer_changed / card_added / card_removed 在成功状态变更后通知；会话不显示 UI。ExpeditionManager.get_workbench_session() 不复制会话，get_expedition_weapon() 继续暴露完整远征双牌组。后续应复用 WeaponDeckEditor 的显示/意图接口，并由远征拥有者处理转移，禁止接入 Base 的持久数据或保存流程；本次未修改编辑器或另造调整算法。`[SOURCE]`

2026-10-30 隔离 CLI 探针：`WORKBENCH_RESULT checks=57 failures=0 saves=2`。覆盖费用/容量/空池/生成失败、待选快照与模拟 UI 重开、选择后身份/模板/顺序、失败保留、双牌组精确删除、溢出及故障退款回滚、交易重入、支付回调清理、初始化失败/退出、Base 编辑与真实 Battle 最新牌组、死亡返回。2 次保存仅为既有入征/死亡边界，业务新增保存为 0；日志 `.ai/runtime/workbench_probe.log`。源码比对确认奖励、克隆、Battle、Base 编辑和保存/死亡/撤离方法未变。未做工作台 UI、设施、人工拖拽或完整游玩/导出验收。

Task 3B：ExpeditionPlayerData 另拥有 `CardWorkbenchSession`，初始化接口扩展为 initialize_from_weapon(source, initial_soul=0, pool_source=Callable())。pool_source 为必需依赖：ExpeditionManager 注入 Callable(AllCardData, "get_card_pool")，模型本身不访问 Autoload；直接调用模型的其他使用者也须显式提供有效查询。武器复制、钱包和会话全部成功后才发布，失败不保留部分组件。clear() 先清理会话并释放其武器/钱包/生成器引用，再释放武器和清空钱包；新远征会话无候选。`[SOURCE]`

`Scripts/RefCounted/CardWorkbenchSession.gd` 只持有注入的远征武器、钱包、CardOfferGenerator，不反向引用玩家模型。begin_draw() 返回 Result 枚举：先检查会话、已有候选、Combat 空位与 3 Soul，再生成三个有效模板，生成成功才扣费并保存候选。已有候选返回 OFFER_ALREADY_PENDING，UI 通过 get_pending_offer() 取得保留顺序和模板引用的新数组；关闭 UI 不应调用 clear()，不退款、不替换候选，也不序列化。`[SOURCE]`

choose_card(index) 重查候选和容量，只有此时调用 CardInstance.new() 生成 UID 并追加到 Combat；成功后清候选，失败保留已购候选且不退款。delete_card(instance, "combat_deck"/"reserve_deck") 同时核对精确对象、UID 与容器归属，用 ExpeditionWallet.can_add_soul(1) 预检溢出，移除后入账 1 Soul；意外入账失败则把原对象按原索引放回。两个容器之间的 transfer_to 不经过删除逻辑，不发退款。一个交易门闩覆盖全部同步通知，防止扣费/退款信号重入；修订号使清理回调里的旧交易不能重新建立候选。`[SOURCE]`

pending_offer_changed / card_added / card_removed 在成功状态变更后通知；会话不显示 UI。ExpeditionManager.get_workbench_session() 不复制会话，get_expedition_weapon() 继续暴露完整远征双牌组。后续应复用 WeaponDeckEditor 的显示/意图接口，并由远征拥有者处理转移，禁止接入 Base 的持久数据或保存流程；本次未修改编辑器或另造调整算法。`[SOURCE]`

2026-10-30 隔离 CLI 探针：`WORKBENCH_RESULT checks=57 failures=0 saves=2`。覆盖费用/容量/空池/生成失败、待选快照与模拟 UI 重开、选择后身份/模板/顺序、失败保留、双牌组精确删除、溢出及故障退款回滚、交易重入、支付回调清理、初始化失败/退出、Base 编辑与真实 Battle 最新牌组、死亡返回。2 次保存仅为既有入征/死亡边界，业务新增保存为 0；日志 `.ai/runtime/workbench_probe.log`。源码比对确认奖励、克隆、Battle、Base 编辑和保存/死亡/撤离方法未变。未做工作台 UI、设施、人工拖拽或完整游玩/导出验收。

Task 1B：ExpeditionPlayerData 同时拥有独立武器与 `ExpeditionWallet`，后文 Task 1A-2 的武器复制约定保持不变。initialize_from_weapon(source, initial_soul=0) 清理旧数据、拒绝负初值，完整构造武器副本和新钱包后才发布；任一失败均不保留旧钱包或部分组件。get_wallet() 为模型访问入口；clear() 先释放模型引用，再将旧钱包清零，重复清理安全。模型不序列化钱包。`[SOURCE]`

ExpeditionWallet 为独立 RefCounted，唯一余额为 _soul_balance，soul_balance 只读展示；initialize / get_soul_balance / add_soul / try_spend_soul / clear 不访问其他系统。负初值拒绝且保留原有效余额；收支拒绝非正金额，支出预检余额，收入预检 int64 溢出，不设人为上限。成功变化后发 balance_changed(current_balance)，失败或同值初始化/清零不发信号。`[SOURCE]`

ExpeditionManager.initialize_player_data(source, initial_soul=0) 将初值向下传递，并连接唯一钱包监听；get_soul_balance / add_soul / try_spend_soul 仅委托钱包，缺模型或钱包时返回 0 / false，不自动补建。_on_soul_balance_changed 转发 soul_balance_changed；clear_player_data 先断开监听再清理模型，旧钱包之后变化不会通知当前远征。GameManager 不传入 Soul，正常新局为 0。钱包无敌人、卡牌、UI、存档或结算依赖，敌人奖励现由协调器接入（见 Task 2）；工作台业务调用已在 Task 3B 接入，UI 与设施尚未实现。`[SOURCE]`

Task 1B：ExpeditionPlayerData 同时拥有独立武器与 `ExpeditionWallet`，后文 Task 1A-2 的武器复制约定保持不变。initialize_from_weapon(source, initial_soul=0) 清理旧数据、拒绝负初值，完整构造武器副本和新钱包后才发布；任一失败均不保留旧钱包或部分组件。get_wallet() 为模型访问入口；clear() 先释放模型引用，再将旧钱包清零，重复清理安全。模型不序列化钱包。`[SOURCE]`

ExpeditionWallet 为独立 RefCounted，唯一余额为 _soul_balance，soul_balance 只读展示；initialize / get_soul_balance / add_soul / try_spend_soul / clear 不访问其他系统。负初值拒绝且保留原有效余额；收支拒绝非正金额，支出预检余额，收入预检 int64 溢出，不设人为上限。成功变化后发 balance_changed(current_balance)，失败或同值初始化/清零不发信号。`[SOURCE]`

ExpeditionManager.initialize_player_data(source, initial_soul=0) 将初值向下传递，并连接唯一钱包监听；get_soul_balance / add_soul / try_spend_soul 仅委托钱包，缺模型或钱包时返回 0 / false，不自动补建。_on_soul_balance_changed 转发 soul_balance_changed；clear_player_data 先断开监听再清理模型，旧钱包之后变化不会通知当前远征。GameManager 不传入 Soul，正常新局为 0。钱包无敌人、卡牌、UI、存档或结算依赖，敌人奖励现由协调器接入（见 Task 2）；工作台业务调用已在 Task 3B 接入，UI 与设施尚未实现。`[SOURCE]`

`Scripts/RefCounted/ExpeditionPlayerData.gd` 为 RefCounted，拥有单次远征的 WeaponInstance 与 ExpeditionWallet。initialize_from_weapon(source, initial_soul=0) 先清除旧数据，再调用通用 WeaponInstance.clone()；仅在复制完整成功后发布武器。get_weapon_instance() 暴露远征完整武器，get_combat_deck() / get_reserve_deck() 按需从对应容器获取新数组快照；数组中的卡牌是远征实例，快照不是永久牌组来源。不访问存档、UI、Battle 或 Autoload，钱包同样仅属于本次远征。`[SOURCE]`

WeaponInstance.clone() → CardContainer.clone() → CardInstance.clone() 显式创建新对象，保留武器 UID、weapon_id、双容器 ID/容量、卡牌顺序、card_id / unique_id 及 modifiers。WeaponData / CardData 保留共享静态模板引用，缺模板记录也保留；CardInstance.container_ref 由新容器 add_card() 重建。modifiers 递归确认不含 Object、Callable、Signal、RID 或超过 64 层的结构，再用 Array.duplicate(true) 复制嵌套集合；不支持的结构明确失败，不隐式共享可变对象。无 Resource.duplicate(true)、新卡牌 UID、游戏信号或存档回调。`[SOURCE]`

持久与远征可变对象互不共享；远征双牌组编辑、卡牌修改器变化不会改变 Base，Base 后续修改也不会影响既有副本。初始化失败不保留旧副本，clear_player_data()、_exit_tree() 以及直接入口保存失败时释放远征数据；新场景创建新模型。当前保存、死亡和 L 返回仍只序列化 PlayerCardSaveModule 的持久武器，没有远征回写、撤离结算或死亡损失实现。`[SOURCE]`

### `AllCardData` 与 `AllEnemyData`

Task 3A：AllCardData.get_card_pool() 从当前 card_database 返回新的 Array[CardData]，只接受 CardData 且 id > 0（沿用 CardInstance 契约），排除 null/其他类型/无效 ID。按资源对象引用去重，不按名称或 ID 合并不同资源；不扫描目录、不缓存第二份注册表，也不触发 get_cards() 的空库重载。原加载与 get_cards() 行为保持不变。`[SOURCE]`

`Scripts/RefCounted/CardOfferGenerator.gd` 为 RefCounted，构造时注入 `Callable(AllCardData, "get_card_pool")`，可选注入已设种子的 RandomNumberGenerator。每次 generate_offer() 取得当前完整池，执行三次 randi_range(0, size-1)，独立、等概率、有放回地追加原 CardData 引用；允许重复和三张相同，不考虑武器/稀有度/当前牌组。默认 RNG 只在构造时 randomize，不修改全局 RNG。缺查询接口或空池报错并返回空的类型化数组。无 CardInstance、UID、交易、牌组或存档操作，也尚未接入工作台。此阶段按明确 Task 3A 全注册表要求实施，GAME_DESIGN 第 40 节的武器专属池不在本阶段实现。`[SOURCE]`

2026-10-30 隔离 CLI 验证 `OFFER_RESULT checks=879 failures=0 saves=0`：逐次比对固定 seed 的独立均匀索引；覆盖全部作者模板、引用去重、同名同 ID 不同对象、空池/无效项、三张相同、动态注册、资源与既有武器卡牌不变。源码边界比对确认原加载、CardData/CardInstance、Battle、钱包及敌人数据脚本未改；生成器无实例/UID 创建路径。日志 `.ai/runtime/offer_probe.log`。未做工作台 UI、人工游玩或导出验收。

Task 3A：AllCardData.get_card_pool() 从当前 card_database 返回新的 Array[CardData]，只接受 CardData 且 id > 0（沿用 CardInstance 契约），排除 null/其他类型/无效 ID。按资源对象引用去重，不按名称或 ID 合并不同资源；不扫描目录、不缓存第二份注册表，也不触发 get_cards() 的空库重载。原加载与 get_cards() 行为保持不变。`[SOURCE]`

`Scripts/RefCounted/CardOfferGenerator.gd` 为 RefCounted，构造时注入 `Callable(AllCardData, "get_card_pool")`，可选注入已设种子的 RandomNumberGenerator。每次 generate_offer() 取得当前完整池，执行三次 randi_range(0, size-1)，独立、等概率、有放回地追加原 CardData 引用；允许重复和三张相同，不考虑武器/稀有度/当前牌组。默认 RNG 只在构造时 randomize，不修改全局 RNG。缺查询接口或空池报错并返回空的类型化数组。无 CardInstance、UID、交易、牌组或存档操作，也尚未接入工作台。此阶段按明确 Task 3A 全注册表要求实施，GAME_DESIGN 第 40 节的武器专属池不在本阶段实现。`[SOURCE]`

2026-10-30 隔离 CLI 验证 `OFFER_RESULT checks=879 failures=0 saves=0`：逐次比对固定 seed 的独立均匀索引；覆盖全部作者模板、引用去重、同名同 ID 不同对象、空池/无效项、三张相同、动态注册、资源与既有武器卡牌不变。源码边界比对确认原加载、CardData/CardInstance、Battle、钱包及敌人数据脚本未改；生成器无实例/UID 创建路径。日志 `.ai/runtime/offer_probe.log`。未做工作台 UI、人工游玩或导出验收。

这两个 Autoload 分别索引卡牌与敌人静态资源，供武器模型和存档模块构造/恢复实例、供 World 和 Battle 查询敌人。它们只持有资源索引；玩家容器、房间事实和战斗实体仍由各自拥有者持有。`[SOURCE]`

| 系统与位置 | 输入 | 输出与数据 |
| --- | --- | --- |
| `AllCardData`：`Scripts/CardData/AllCardData.gd` | `_ready()` 同步调用 `CardContentLoader.load_dataset(root)` 读取 `Data/Cards/cards.csv`、`card_effects.csv` 与 `Data/Localization/cards.csv`（或调试外部完整数据根目录） | `get_cards() -> Dictionary`（`card_database[id]` 为内存 `CardData`）、`get_card_pool() -> Array[CardData]`、`initialization_succeeded: bool`、`get_last_errors()`、`get_data_root()` `[LIVE][SOURCE]` |
| `AllEnemyData`：`Scripts/EnemyData/AllEnemyData.gd` | `_ready()` 扫描 `Scripts/EnemyData/EnemyDatas/` | `get_enemy(id) -> EnemyData`、`get_all_enemy_data()`；`all_enemy_data[enemy_id]` 保存 `EnemyData` `[SOURCE]` |

R01 起 `AllCardData` 生产路径不再扫描 `Scripts/CardData/Cards/`：正式来源仅为 CSV，启动时一次性在内存创建共享 `CardData` / `CardEffect`（`resource_path` 为空，不写磁盘 `.tres`），重复卡牌模板 ID 或内容 key 在加载阶段即拒绝。`Scripts/CardData/Cards/` 下 7 张旧 `.tres` 原位保留，仅供迁移对照测试显式加载，不与 CSV 混合也不作失败回退。`AllEnemyData` 读取与导出 `.tres` 重映射行为未在本批改动（导出包中 `.tres.remap` 扫描为 0 的历史问题仍见第 7 节与 README 说明）。`[LIVE][SOURCE]`

### 卡牌 CSV 数据库、本地化与三层实例边界（R01 已实施；R02 同步字段与分类）

以下为经负责人 R01 明确授权核对并更新的卡牌数据/静态库架构，并按 R02 授权同步了 `category`/`tags`/`action_cost` 与 AP 费用读取；本文其余冻结段落边界不变。`[LIVE][SOURCE]`

- **职责划分与组件归属（无新 System/Autoload/Manager）**：`AllCardData` 仍是唯一正式卡牌静态数据库 Autoload（静态基础设施注册表），负责生命周期、数据来源选择、事务发布与公开只读查询（`get_cards()`、`get_card_pool()`、`initialization_succeeded`）。内部协作组件均为 `RefCounted`，不是新 System：
  - `Scripts/Content/CsvTableReader.gd`：通用 RFC-4180 状态机 CSV 语法解析、BOM/CRLF/LF 处理、表头空名/重名拒绝与记录起始物理行号；不含卡牌业务字段。原有 `ContentLoader`/`ContentCatalog` 未改。
  - `Scripts/CardData/CardContentLoader.gd`：`load_dataset(root) -> LoadResult`（`succeeded`、`cards`、`localization`、`errors`、`warnings`、`source_root`、`source_files`）。协调三表读取、结构与数值范围（int32 安全整数防溢出、禁 NaN/Infinity/非法文本转零）、`category`（`ATTACK`/`DEFENSE`/`UTILITY` 及中文「攻击/防御/功能」归一化）、`tags`（`|` 分隔中英文标签归一化、去外围空白、允许合法空标签，拒绝未知/归一化重复/非空列表空片段）、`action_cost`（非负 int32 整数）、孤立效果与 `order` 重复、翻译键存在与简体中文非空、占位符来源校验，全部通过后才 `_build_card_resource` 显式字段构建候选 `CardData`（tags 每模板独立数组）。不碰全局数据库或 `TranslationServer`。旧 `card_type`/`stamina_cost`/`mana_cost` 表头明确拒绝（提示升级字段），新旧费用字段混用按冲突拒绝；后续阶段预留列名（`damage_multiplier, pool_type, weapon_category, weapon_id, art_id, enabled`）允许出现在表头但不解释其值。
  - `Scripts/CardData/CardEffectFactory.gd`：集中维护白名单 `effect_type`（R01 仅 `next_attack_damage` / 中文 `下一次攻击增伤`）与 `operation`（`ADD`/`固定增伤` → `CardBuff.ModifierType.ADD`，`value > 0`；`MULTIPLY`/`倍率增伤` → `MULTIPLY`，`value > 1.0`），显式 `E_NextAttackDamage.new()` 后赋 `operation`/`amount`。数值含义与 `E_NextAttackDamage` 运行时校验完全一致（`1.5` 为 1.5 倍），拒绝任意脚本路径、Expression、任意方法调用与非白名单效果。`_build_card_resource` 按 `order` 排序生成 `Array[CardEffect]`。
  - `Scripts/Content/ContentLocalization.gd`：读取并校验领域语言表（`key,zh_CN,en` + 合法语言代码扩展列；简中必填非空、重复键拒绝、非空多语言占位符语法及参数集合与 `zh_CN` 一致而空语言格允许回退）。先保存候选内存表，`register_translations()` 才创建自有 `Translation` 对象（`zh_CN`、`en` 及有值扩展语言列，只添加非空消息）注册进 `TranslationServer`；重复调用幂等，注册异常回滚本轮已加资源；`unregister_translations()` 只移除本实例拥有的 `Translation`，不清空或移除其他模块/负责人的翻译。
  - `Scripts/CardData/CardTextFormatter.gd`：唯一翻译键推导（`card.<content_key>.name` 与 `card.<content_key>.description`）与具名参数格式化入口。先用 `TranslationServer.translate(key)`（原生 `tr()` 同一翻译域与回退规则），未命中或返回原键时用 `CardData.name`/`description` 中文兼容文本兜底，再对完整翻译句做单次扫描替换 `{name}` 参数（替换值不二次展开；支持语序调整与参数重复；整数型浮点去 `.0`、百分数消除浮点尾差）。支持参数 `damage`、`cost`、`time`（静态基础字段，动态取 `RuntimeCard` 有效值）与来自已验证效果的 `bonus_damage`（ADD 固定增伤点数）、`percent`（MULTIPLY `(amount-1)×100` 百分数）与 `multiplier`（倍率原值）；`duration` 等未来参数仅登记预留名称，无真实数据来源时加载拒绝，不凭空填值。不在此实现额外伤害计算或战斗结算。
- **本地化注册、回退与语言切换**：`project.godot` 仅新增 `internationalization/locale/fallback="zh_CN"`，保留原有 `locale/test="en"`（不强制全局永久中文、不清空任何翻译）。Godot 原生回退链为：当前语言列匹配 `Translation` 非空消息（含 `en_US → en` 前缀匹配）→ 回退 locale `zh_CN` 的 `Translation`；因此英文留空键、`fr`/`ja` 等未支持语言都回退简体中文，填了英文或扩展语言列则优先返回对应文本。切换 `TranslationServer.set_locale()` 时引擎向节点广播 `NOTIFICATION_TRANSLATION_CHANGED`：`CardLogic`（静态 `_displayed_card_data` 或战斗 `runtime_card`）与 `WeaponDeckCard`（tooltip 与拖拽预览名称）据此重算文本，不创建新实例、不重复连接信号、不改模板 ID 或实例 UID。`Card_Logic._display_data` 直接写完整名称与格式化描述，已移除 `replace("，", "，\n").replace("并使", "并使\n")`，换行依赖既有 `Label.autowrap_mode`（`AUTOWRAP_WORD_SMART`）或翻译句内显式 `\n`。
- **CardData 字段职责与三层对象边界**：
  - `CardData`（共享只读静态模板，`Resource`）：保留 `id`、`name`、`description`、`damage`、`time_cost`、`priority` 与 `effects: Array[CardEffect]` 及 `content_key`、`name_key`、`description_key`；R02 主分类与标签/费用字段为 `category: CardType`（`enum CardType { ATTACK, DEFENSE, UTILITY }`）、`tags: Array[StringName]`、`action_cost: int`，方法含 `has_tag(tag: StringName)`、`normalize_category`、`normalize_tag`、`parse_tags_csv` 与显式旧语义映射 `legacy_category_from_old_type`（Attack→ATTACK，Skill/Power→UTILITY）/`legacy_cost_from_old_fields`；已删除 `resource_for_card_type()`。非导出 `card_type`/`stamina_cost`/`mana_cost` 变量仅供旧 `.tres` 反序列化对照测试读取，CSV 构建与正式运行时不读写，绝不按旧枚举整数直接强转新枚举。`name` 存语言表简中名、`description` 存简中模板代入静态参数后的中文文本，仅作历史快照/旧调用兼容，不作第二可编辑来源；业务身份只用数字 `id`（长期）与 `key`/`content_key`（静态内容标识），从不使用翻译后名称作身份判断。严禁写入实例 UID、临时 Buff、当前费用变化或玩家绑定。
  - `CardInstance`（长期持有实例，`RefCounted`）：持有 `card_id`、共享 `card_data` 引用、独立 `unique_id` 与 `modifiers`；重复模板 ID 各自独立实例；`clone()`/`to_dictionary()`/`from_dictionary()` 只序列化原语与修改器值，不把 `CardData` 写进玩家 JSON。`get_card_name()` 仅返回本地化展示名（供工作台删除确认等展示使用）。
  - `RuntimeCard`（单场战斗临时实例，`RefCounted`）：构造时从 `CardData` 或 `Dictionary` 复制 `card_data` 字典（跳过旧三字段、深拷贝 Array/Dictionary 含 `tags` 使与模板隔离）并持有独立 `active_buffs` 与 `source_instance_uid`。只读 `get_damage() -> int` 与 `create_action()` 伤害同源；`get_resource_cost()` 读取 `action_cost` 并应用合法 `"resource_cost"` 费用 Buff 且结果非负，`get_resource_type()` 恒返回 `"action_points"`，新增只读 `get_action_cost()`、`get_category()`、`has_tag(tag)`；`create_action()` 攻击归属按 `get_category() == CardData.CardType.ATTACK` 判断。`get_time_cost()` 逻辑不变。`get_action_name()` 经格式化入口取当前语言展示名（用于 `CombatAction.action_name` 与 Buff 来源名展示，不作业务键）。修改 `RuntimeCard` 不改写正式 `CardData` 模板。
  - 数据流：`Data/Cards/*.csv + Data/Localization/cards.csv` → `CardContentLoader` 候选 → `CardData` → `AllCardData.card_database` → `WeaponInstance`（`testweapon` 3001 的 20 实战 + 10 备用引用不变）→ `CardInstance`（存档只存 `card_id`/`unique_id`/`modifiers`，schema 保持 `player_profile` v3、外层 `format_version` 1，不新增字段）→ `BattleManager._convert_deck_to_runtime` → `RuntimeCard` → `CombatAction`（`E_NextAttackDamage.append_to_action` 写入 `next_attack_buffs` 由 `BattleManager` 授予/消费）与 `CardLogic` 展示。
- **发布事务与引用安全**：`AllCardData.card_database` 从脚本初始化起**永不重新绑定新 Dictionary 对象**，因此启动时 `PlayerLoadoutSystem` 传给 `PlayerLoadoutManager` / `PlayerProfileSaveModule` 的 `_cards` 引用永远指向同一字典。发布时先在局部变量中完成整个候选数据集构建与校验、再把新 `ContentLocalization` 的 `Translation` 全部注册并验证成功；最后在一个无 `await`、不发信号的单线程同步块内清空并填入完整新条目、换绑 `_localization` 引用，最后注销上一轮本组件拥有的旧 `Translation`。任何观察者都看不到半批数据；失败时 `_load_from_root`/`_record_failure` 完全不触碰 `card_database` 与 `_localization`（初始启动失败则库为空且 `initialization_succeeded=false`；已有有效库的隔离重载失败保留旧库、旧 `CardData` 对象与旧翻译，`initialization_succeeded=false`），`get_cards()` 直接返回当前字典不重载不刷日志。未来替换内容生成的是全新 `CardData` 对象而非改写旧对象字段，故旧 `CardInstance`/`WeaponInstance` 仍引用的旧模板与正在进行的战斗 `RuntimeCard`、待消费 Buff 不被改写或重置。R01 不实现正式手动热重载（属 R06）。
- **启动顺序与失败传播**：Autoload 顺序保持 `GameManager → SaveManager → ContentCatalog → AllCardData → AllWeaponData → AllEnemyData → PlayerLoadoutSystem → godot_mcp_runtime`，全部同步完成无延迟异步。`AllWeaponData._load_all_weapons()` 先检查 `AllCardData.initialization_succeeded`（失败则 `initialization_succeeded=false` 并拒绝发布武器索引），其 `_validate_starting_deck` 对武器起始数组引用了不存在的 `CardData` 改为 `push_error` 并返回 `false`（不再仅警告放行缺失模板索引；`WeaponInstance.create_starting` 被直接调用时跳过缺失项的原行为不变）。`PlayerLoadoutSystem._ready()` 检查 `ContentCatalog.is_initialized() and AllCardData.initialization_succeeded and AllWeaponData.initialization_succeeded` 三者，任一失败则报错且不创建 Manager，`open_profile()` 返回 `false`，下游不会把加载失败误当合法的零卡牌新游戏。
- **外部开发数据集与导出边界**：`AllCardData._resolve_data_root()` 默认返回 `res://Data`；扫描 `OS.get_cmdline_user_args()` 的 `--card-data-root=<dir>`（或分离两参数形式）时，仅 `OS.is_debug_build()` 生效，要求目录存在，加载时只从该目录读取完整三表（`Cards/cards.csv`、`Cards/card_effects.csv`、`Localization/cards.csv`），缺失或校验失败不拼接 `res://Data` 也不回退 `.tres`；非调试构建忽略该参数、`push_warning` 并固定使用 `res://Data`。`export_presets.cfg` 的 `include_filter` 为 `Content/Core/*.csv,Data/Cards/*.csv,Data/Localization/*.csv`。实测导出 PCK/Debug/Release 均包含原始三张 CSV 且未生成自动翻译导入，`AllCardData` 在 Debug 和 Release 导出运行时从 PCK 加载 7 张内存 `CardData`；`AllWeaponData` 使用 `ResourceLoader.list_directory()` 枚举逻辑资源名，PCK 内的 .tres.remap 可按原 .tres 路径加载。
- **展示计算边界**：单张卡的 `{damage}`、`{cost}`、`{time}` 在静态卡面取 `CardData`、战斗手牌取 `RuntimeCard` 的 `get_damage()`/`get_resource_cost()`/`get_time_cost()`（含该 `RuntimeCard.active_buffs` 对自身属性的调整）。由其他牌授予、保存在 `BattleManager._pending_next_attack_buffs` 的全局「下一次攻击」待用增伤在实际攻击结算时才施加并消费，不预先计入单张 `RuntimeCard.get_damage()`（`create_action` 本身同样不在此处叠加该列表）；蓄力/崩势步牌面上的 `{bonus_damage}`/`{percent}` 来自其自身 `E_NextAttackDamage` 配置参数，与实际授予值一致。R01 未改动任何战斗数值、结算时机或资源规则；R02 已将 `{cost}` 改为静态取 `CardData.action_cost`、战斗取 `RuntimeCard.get_resource_cost()`（统一 AP，不再按类型分流体力/法力）。

### 统一行动力 AP、分类/结算与战斗调参边界（R02 已实施，局部授权同步）

以下为经负责人 R02 明确授权对直接涉及战斗资源/AP/结算/布局/调参段落的局部同步；`CombatTuning` 属于内部 `RefCounted` 配置数据对象，不升级为 System/Subsystem/Manager/Autoload，无新增全局事件总线。`[LIVE][SOURCE]`

- **配置与状态所有权分离**：`CombatTuning`（`ExpeditionSystem/BattleSystem/Scripts/CombatTuning.gd`）集中保存 10 项基础可调参数默认值、范围、`validate()` 跨字段校验、`clone()`、`to_dictionary()`/静态 `from_dictionary()`（严格类型与键集合校验，失败返回 `tuning=null` 零部分套用）与 `get_definitions()`，以及 `PRESET_PATH = "user://combat_tuning.cfg"` 常量；不保存当前 AP、当前恢复进度、手牌、Buff、无限行动力开关或玩家持久数据。`BattleManager` 持有当前生效 `_combat_tuning` 副本（跨本场战斗保留，退出远征随场景释放恢复默认）并持有 `_action_settlement_active` 重入锁；`EntityManager` 与玩家战斗实体持有**唯一 AP 余额与恢复进度**（余额在 `AttributeSet` 的 `action_points`/`max_action_points`，进度在 `_action_recovery_progress`），不存在第二份可独立修改的 AP 余额。
- **自然恢复权威与纯函数**：`EntityData` 改为 `current_action_points`、`max_action_points`、`action_recovery_interval`、`action_recovery_amount`、`action_recovery_progress` 并导出 `action_points`/`max_action_points`/`action_recovery_interval`/`action_recovery_amount` 属性。恢复只由 `Timeline.time_advanced(delta_time)` → `BattleManager._on_timeline_time_advanced` → `EntityManager.advance_player_resource_regeneration(delta_time: int)` 驱动，不按现实帧 delta、动画时长或暂停时间恢复。纯函数 `EntityManager.compute_action_recovery(current_ap, max_ap, progress, delta_time, interval, amount)` 返回 `{action_points, progress, restored}`，实际状态写入仅由 `EntityManager` 完成，悬停预览复用同一纯函数不重复维护公式。未满保留余量、达满清空进度、满额不积蓄、溢出舍弃、分段与一次推进一致。
- **统一费用与行动仲裁**：`EntityManager.can_player_afford(cost: int)`（0 合法、负拒绝、无限 AP 对合法费用放行但不改余额）与 `consume_player_resource(cost: int) -> PaymentResult`（`success/requested_cost/paid_amount/reason`，无限 AP `paid_amount = 0`）是统一支付接口。`BattleManager` 协调：
  - 出牌 `_on_card_play_requested(runtime_card)`：预检玩家许可/手牌归属/状态与支付能力 → 锁内扣费并锁输入、清预览 → `CardManager.confirm_play_card` → 失败用 `restore_player_action_points(pay.paid_amount)` 回滚并恢复卡牌 IDLE/解锁；成功则 `player_card_committed` 与 `timeline.receive_card`。拒绝不扣费、不动牌堆、不推时间、不耗 `_pending_next_attack_buffs`、不计出牌并触发 `combat_hud.show_ap_feedback` 不足提示与卡面反馈。
  - 主动补牌 `request_draw_to_full()`：手牌满/两堆皆空/结算中/弃牌模式或 AP 不足均拒绝且零扣费；锁内执行抽牌，实际抽到 >0 才扣一次 `draw_cost`（含理论失败分支 `_rollback_drawn_cards` 防御回滚），0 耗时、不自动推时间；起手 `CardManager.draw_initial_hand()` 抽 `mini(initial_hand_size, hand_limit)` 免费；卡牌效果抽牌不走主动补牌收费。
  - 主动弃牌链：原 `CardManager._ready()` 直连 `player_hand_deck.card_discard_requested` 到 `discard_card` 已改为 `PlayerHandDeck.card_discard_requested` → `CardManager._on_hand_deck_card_discard_requested` 转发向上信号 `CardManager.card_discard_requested(runtime_card)` → `BattleManager.request_discard_card(runtime_card) -> bool` 校验许可/归属/状态与 AP → `CardManager` 执行合法移动 → 成功扣一次 `discard_cost`。通用 `card_discarded` 仅作通知绝不扣费（正常出牌入弃牌堆、战斗结束 `discard_all_hand_pile` 清理均不收费）。失败退出弃牌模式并恢复卡牌 IDLE，避免无响应交互残留。
  - 主动等待 `request_advance_time()`：读 `_combat_tuning.wait_cost`/`wait_time`（默认 0 / 10），当 `wait_cost > 0` 且 AP 不足时执行免费基础等待（实付 0），仍推进 `wait_time`、仍允许敌人行动与自然恢复、不绕其他输入锁；不计出牌、不入弃牌堆、不耗下一击增伤、不自动补牌。
  - 手牌上限：`CardManager.initial_hand_size` 与 `hand_limit` 独立；修改器降低 `hand_limit` 不删除已有手牌（当前手牌可暂时超上限，达到/超过时禁主动补牌），提高上限不自动发牌。
- **HUD 快照与预览**：`CombatHUD` 只读 `BattleManager._refresh_hud()` 下发的快照绘制 `PlayerInformation/ActionPointPips`（普通 `Control` 内手动排布旋转 45° 的 `Panel/Diamond` 槽位，实心/空心两种共享 `StyleBoxFlat` 仅创建一次）、`ActionPointValue`、`RecoveryBar`、`ActionPointPreview` 与 `HealthPanel/ResourceValues`。`BattleManager.get_action_point_preview()` 返回只读预览字典（`active,current_ap,max_ap,progress,interval,amount,cost,time_cost,paid,restored,remaining,remaining_progress,can_afford,infinite` 等），不触发真实效果、不改 AP/牌堆/Buff/时间轴。`CombatUILayout` 新参数为 `action_points_x/y/scale/gap` 与 `recovery_bar_x/y/width/height`（共 7 个布局组 51 项）；`CombatUITuning.load_preset` 经显式迁移将旧 `stamina_*` 映射至 `action_points_*`、忽略 `mana_*`、缺失 `recovery_bar_*` 用当前默认，新旧同存优先有效新字段、非法新字段整份拒绝，保存只写新键且不自动覆盖磁盘预设。
- **修改器调参与生命周期**：数据流为 `RuntimeTuner`（`_build_action_point_controls`、`_build_hand_action_controls`；信号 `combat_tuning_requested(values)`、`combat_ap_command_requested(command, value)`）→ `ExpeditionManager`（`_on_combat_tuning_requested`、`_on_combat_ap_command_requested`，门禁 `_can_debug_combat_tuning`：debug 构建、修改器可见、非终局/结果/切场/医疗冲突，区分战斗 AP 与探索体力）→ `BattleManager.apply_combat_tuning(candidate)` / `set_current_action_points(value)` / `refill_action_points()` / `clear_action_points()`（内部由 `EntityManager` 写余额，`apply_action_point_tuning` 负责 max 截断与 interval 按比例折算进度且不触发恢复）→ `get_combat_tuning_snapshot()` 独立字典快照经 `ExpeditionManager` 回传 `RuntimeTuner.refresh_combat_tuning(snapshot)`（`_updating_combat_tuning` 守卫防反向重复提交）。`BattleManager` 生命周期 `_setup_combat_localization()` 注册 `Data/Localization/combat.csv`，`_exit_tree` 只注销自身 `ContentLocalization`（`Translation.resource_name` 按来源文件名推导 `cards_localization_`/`combat_localization_` 前缀互不覆盖），不破坏 R01 卡牌三表外部覆盖契约。`ExpeditionManager` 旧 6 个 `player_*stamina*`/`player_*mana*` 导出属性及 `ExpeditionSystem.tscn` 对应覆盖已移除；`EntityManager._debug_flags` 合并键为 `"action_points"` 且 `is_infinite_action_points()` 仅在 debug 构建为真。探索体力系统未改，与 AP 完全分离；`player_profile` schema v3、`format_version` 1、字段集合与实例 UID 均不变。`BattleSaveModule` 旧双资源序列化键已替换为 AP 字段，但仍保持未挂载未实例化的历史边界（见下文存档兼容性节）。

## 5. ExpeditionSystem

### Task 5C：共享 E 交互与工作台打开

既有架构没有跨门/设施的统一仲裁：Door 自行 _unhandled_input，ExtractionFacility 自行 _unhandled_key_input。本轮在原 WorldManager 协调层扩展唯一目标选择，不添加新 Node、Autoload 或独立交互注册表。ExpeditionManager 下发当前交互资格；World.update_interaction_targets 从 DoorSet 原子节点与 RoomSet 原索引查询有效候选，选离真实玩家最近的 Node3D，同距按节点路径排序。update_extraction_interaction 保留为兼容包装。远征 DoorSet 将实际玩家弱引用注入门并启用外部派发，撤离设施也启用外部派发；两者在远征内不再自行响应 E，独立场景保留旧输入路径。`[SOURCE]`

World._unhandled_key_input 复用已存在的 interact（物理 E），先消费事件，忽略 echo，重新验证当前目标后只请求一次：门调用 Door.request_interaction(player) 并复用原开门动画/发起位置；设施调用原 request_interaction。工作台仍没有键盘监听，不访问 UI 或业务数据。已有 1.5 米 Area3D、碰撞层/掩码和生成约束不变，仅增加初始隐藏的 Label3D Prompt，文本 `E - 使用工作台`。只有唯一选中、启用、真实玩家重叠且探索资格有效时显示；范围离开、模态、战斗、移除/换图/清理或玩家替换后撤销。撤离提示也服从唯一目标规则，原失败状态文字在刷新时保留。`[SOURCE]`

设施创建处只连接一次 interaction_requested → BattleRoom._on_workbench_requested → RoomSet._on_workbench_requested → WorldManager._on_workbench_requested → ExpeditionManager._on_workbench_requested。各层核对原 RoomData/房间/设施身份；World 使用真实 player_room_coords 和原房间入室检测、玩家重叠及当前选中对象，不用开门预测坐标。协调器再次验证后调用既有 open_workbench，复用常驻 UI、会话、钱包和远征武器，无 Base 或保存依赖。独立设施手工发射过期信号不能绕过这些检查。`[SOURCE]`

工作台、地图、Tab 模态进入时立即清目标并禁用提示；打开期间共享 E 不派发，已有 M/Tab/单层 Esc 逻辑不改。Battle 启动/结果、World 非 EXPLORE 状态、clear_player_data 和退出时禁用交互，弱引用与房间归属检查阻止旧目标继续请求；设施随房间销毁，旧地图中继因索引不匹配失效。每图仍恰好一个非初始/非敌人工作台，原选址、发现、UI 和交易实现均未修改。`[SOURCE]`

2026-10-30 隔离 CLI 最终验证：`WORKBENCH_INTERACTION_RESULT checks=44 failures=0 saves=1`，不同随机地图复测通过。覆盖真实物理重叠/指定玩家、实际 E/echo、门与工作台重叠仲裁及原门动画、提示、模态 E/M/Tab/Esc、已付款候选恢复、战斗阻断、设施移除/换图/玩家替换/退出、单次信号连接，以及原撤离 E 与失败提示。1 次保存仅为既有入征边界，交互新增保存为 0；日志 `.ai/runtime/workbench_interaction_probe.log`。初期探针的玩家替换类型及靠近门的范围外测试点已修正；最终无脚本错误，缺结算撤离诊断为预期用例。未执行人工完整走图/鼠标手感、视觉、多分辨率或导出验收。

### Task 5B：工作台随机放置

WorldGenerator 仍先生成连通拓扑与双向门，再分配房间类型和敌人。为满足当前每图一个工作台，房间数最小值变为 boss_count + 2（初始房、Boss 配额、至少一个正常安全房），保留原 999 上限；负 Boss 配额或超过 997 明确失败。Boss 按原算法选完后，从尚未分配普通敌人的非 Boss 房中随机预留一个 NORMAL、has_enemies=false、enemy_id=-1 的安全房；其他房仍按原概率分配。不把已经配置的遭遇改成安全房；因此与旧版本同 seed 的敌人分布不保证相同。`[SOURCE]`

WorldManager.init_map 在 RoomSet 完成房间实例与身份登记、DoorSet 完成门装配后，进入 EXPLORE 前调用 RoomSet.generate_workbench_facilities(1)，返回值必须等于 1，否则走既有 _abort_map_initialization 清图并挂起控制。RoomSet.get_eligible_workbench_rooms 只使用原 RoomData→BattleRoom 索引，验证真实房间身份/挂载/装配状态/有限非退化变换，按 RoomData.room_type 排除 INITIAL，按 has_enemies / enemy_id 排除配置遭遇；不检查敌人模型是否显示或已生成。当前只有 NORMAL 为有效非战斗类型，不新增房间类型或第二套注册表。`[SOURCE]`

generate_workbench_facilities(target_count=1, rng=null) 支持注入 RNG，默认沿用全局随机约定；在候选中均匀抽索引并移除，未来多数量也不重复选房。超出可用数量时夹到可用数量并报告，空候选/无效依赖失败，放置中途失败撤回本批。当前 World 只传 1，不随机数量。成功批次置完成门闩，重复调用只返回实际已放置数量，不追加或重新选址；clear_rooms 在新地图批次重置门闩。现有房间常驻整次远征，无独立懒加载/卸载路径，不引入额外持久选址状态。`[SOURCE]`

BattleRoom 通过原设施场景引用创建一次，并将其归属 WorkbenchFacilityMount：房间中心 (0,0.05,0)，对应 10×10 地板碰撞顶面，远离墙中央门位；挂载点还按真实 RoomEntryArea 盒范围预留 1.5 米安全距离。设施本身模型、非阻挡碰撞与范围不改，configure_interaction 注入 RoomSet 原有真实玩家并启用 Area。get_workbench_facility 查询原对象，房间/世界清理销毁子设施；失败回滚先移出树再释放。没有连接交互到 UI，也无 E 或提示。`[SOURCE]`

放置不调用发现/入室接口，不写 explored_room_coords、player_room_coords 或 current_room_coords。真实玩家进入设施房后仍由原 RoomEntryArea 与 World.register_player_entered_room 揭示。2026-10-30 隔离 CLI：`WORKBENCH_PLACEMENT_RESULT checks=498 failures=0 saves=0`；覆盖多 seed、100% 遇敌概率、最小房间/Boss 保证、图连通与门邻接、真实世界一设施/锚点/玩家绑定、未探索不揭示与真实入室揭示、固定 RNG、候选变化、多数量夹取/不重复、批次回滚及零候选整图失败/恢复。日志 `.ai/runtime/workbench_placement_probe.log`。首轮探针曾触发 Editor 直运行的既有保存入口，发生于 wrapper 隔离目录，复测已隔离此入口；没有新增生产保存调用。原 UI、设施脚本/模型、地图发现方法、门、移动、Battle/奖励/钱包未改。未验收人工完整走图、渲染、E 到 UI 或导出。

### Task 5B：工作台随机放置

WorldGenerator 仍先生成连通拓扑与双向门，再分配房间类型和敌人。为满足当前每图一个工作台，房间数最小值变为 boss_count + 2（初始房、Boss 配额、至少一个正常安全房），保留原 999 上限；负 Boss 配额或超过 997 明确失败。Boss 按原算法选完后，从尚未分配普通敌人的非 Boss 房中随机预留一个 NORMAL、has_enemies=false、enemy_id=-1 的安全房；其他房仍按原概率分配。不把已经配置的遭遇改成安全房；因此与旧版本同 seed 的敌人分布不保证相同。`[SOURCE]`

WorldManager.init_map 在 RoomSet 完成房间实例与身份登记、DoorSet 完成门装配后，进入 EXPLORE 前调用 RoomSet.generate_workbench_facilities(1)，返回值必须等于 1，否则走既有 _abort_map_initialization 清图并挂起控制。RoomSet.get_eligible_workbench_rooms 只使用原 RoomData→BattleRoom 索引，验证真实房间身份/挂载/装配状态/有限非退化变换，按 RoomData.room_type 排除 INITIAL，按 has_enemies / enemy_id 排除配置遭遇；不检查敌人模型是否显示或已生成。当前只有 NORMAL 为有效非战斗类型，不新增房间类型或第二套注册表。`[SOURCE]`

generate_workbench_facilities(target_count=1, rng=null) 支持注入 RNG，默认沿用全局随机约定；在候选中均匀抽索引并移除，未来多数量也不重复选房。超出可用数量时夹到可用数量并报告，空候选/无效依赖失败，放置中途失败撤回本批。当前 World 只传 1，不随机数量。成功批次置完成门闩，重复调用只返回实际已放置数量，不追加或重新选址；clear_rooms 在新地图批次重置门闩。现有房间常驻整次远征，无独立懒加载/卸载路径，不引入额外持久选址状态。`[SOURCE]`

BattleRoom 通过原设施场景引用创建一次，并将其归属 WorkbenchFacilityMount：房间中心 (0,0.05,0)，对应 10×10 地板碰撞顶面，远离墙中央门位；挂载点还按真实 RoomEntryArea 盒范围预留 1.5 米安全距离。设施本身模型、非阻挡碰撞与范围不改，configure_interaction 注入 RoomSet 原有真实玩家并启用 Area。get_workbench_facility 查询原对象，房间/世界清理销毁子设施；失败回滚先移出树再释放。没有连接交互到 UI，也无 E 或提示。`[SOURCE]`

放置不调用发现/入室接口，不写 explored_room_coords、player_room_coords 或 current_room_coords。真实玩家进入设施房后仍由原 RoomEntryArea 与 World.register_player_entered_room 揭示。2026-10-30 隔离 CLI：`WORKBENCH_PLACEMENT_RESULT checks=498 failures=0 saves=0`；覆盖多 seed、100% 遇敌概率、最小房间/Boss 保证、图连通与门邻接、真实世界一设施/锚点/玩家绑定、未探索不揭示与真实入室揭示、固定 RNG、候选变化、多数量夹取/不重复、批次回滚及零候选整图失败/恢复。日志 `.ai/runtime/workbench_placement_probe.log`。首轮探针曾触发 Editor 直运行的既有保存入口，发生于 wrapper 隔离目录，复测已隔离此入口；没有新增生产保存调用。原 UI、设施脚本/模型、地图发现方法、门、移动、Battle/奖励/钱包未改。未验收人工完整走图、渲染、E 到 UI 或导出。

### Task 5A：3D 工作台设施预制体

`ExpeditionSystem/WorldSystem/RoomSystem/Prefab/CardWorkbenchFacility.tscn` 与同目录体系下 `Scripts/CardWorkbenchFacility.gd` 沿用既有 ExtractionFacility 组织方式；未新建设施管理器或更改房间生成。Node3D 根节点原点在地面，Visuals 为 BoxMesh 桌面、四条桌腿与 Label3D 名称；未找到现成工作台模型，使用简单原始几何，不导入美术。没有 PhysicsBody3D，作为与撤离设施一致的非阻挡占位；InteractionArea 位于 y=0.8，SphereShape3D 半径 1.5，shape 为 resource_local_to_scene，collision_layer=0、collision_mask=1、monitoring=true、monitorable=false，检测玩家默认层而不进入环境/战斗射线目标。`[SOURCE]`

设施只提供 validate_configuration()、configure_interaction(player, enabled) -> bool、is_player_in_range(player) 与 request_interaction() -> bool，并发无参数 interaction_requested。默认禁用，未来拥有者注入真实 CharacterBody3D 和资格；request 只在入树、未排队删除、已启用、指定玩家真实重叠时通知。玩家为弱引用，退出清空上下文，无监听者时发信号安全；返回 true 仅代表意图已发出，不代表 UI 已打开。没有输入回调、UI/Autoload/存档/钱包或会话依赖。未来 Task 5C 需通过现有上层协调验证房间/远征资格，再调用 ExpeditionManager.open_workbench()；本轮未连接该信号、未接入 E、未放置或选择房间。`[SOURCE]`

未来房间持有实例并负责销毁；场景无持久状态，多实例运行数据独立。2026-10-30 隔离 CLI：`WORKBENCH_FACILITY_RESULT checks=29 failures=0 saves=0`，验证场景/网格资源加载、配置、真实物理重叠/指定玩家过滤、无 E 行为、非阻挡移动、包含 Area 查询的射线不命中、形状实例隔离、玩家释放/设施移除/所属节点销毁。日志 `.ai/runtime/workbench_facility_probe.log`；缺玩家报错为预期失败用例，另有系统证书错误，无脚本错误。未进行实际渲染、人工视觉、放置、门到设施交互或导出验收；房间、门、玩家、战斗、地图与 UI 源码本轮未修改。

### Task 5A：3D 工作台设施预制体

`ExpeditionSystem/WorldSystem/RoomSystem/Prefab/CardWorkbenchFacility.tscn` 与同目录体系下 `Scripts/CardWorkbenchFacility.gd` 沿用既有 ExtractionFacility 组织方式；未新建设施管理器或更改房间生成。Node3D 根节点原点在地面，Visuals 为 BoxMesh 桌面、四条桌腿与 Label3D 名称；未找到现成工作台模型，使用简单原始几何，不导入美术。没有 PhysicsBody3D，作为与撤离设施一致的非阻挡占位；InteractionArea 位于 y=0.8，SphereShape3D 半径 1.5，shape 为 resource_local_to_scene，collision_layer=0、collision_mask=1、monitoring=true、monitorable=false，检测玩家默认层而不进入环境/战斗射线目标。`[SOURCE]`

设施只提供 validate_configuration()、configure_interaction(player, enabled) -> bool、is_player_in_range(player) 与 request_interaction() -> bool，并发无参数 interaction_requested。默认禁用，未来拥有者注入真实 CharacterBody3D 和资格；request 只在入树、未排队删除、已启用、指定玩家真实重叠时通知。玩家为弱引用，退出清空上下文，无监听者时发信号安全；返回 true 仅代表意图已发出，不代表 UI 已打开。没有输入回调、UI/Autoload/存档/钱包或会话依赖。未来 Task 5C 需通过现有上层协调验证房间/远征资格，再调用 ExpeditionManager.open_workbench()；本轮未连接该信号、未接入 E、未放置或选择房间。`[SOURCE]`

未来房间持有实例并负责销毁；场景无持久状态，多实例运行数据独立。2026-10-30 隔离 CLI：`WORKBENCH_FACILITY_RESULT checks=29 failures=0 saves=0`，验证场景/网格资源加载、配置、真实物理重叠/指定玩家过滤、无 E 行为、非阻挡移动、包含 Area 查询的射线不命中、形状实例隔离、玩家释放/设施移除/所属节点销毁。日志 `.ai/runtime/workbench_facility_probe.log`；缺玩家报错为预期失败用例，另有系统证书错误，无脚本错误。未进行实际渲染、人工视觉、放置、门到设施交互或导出验收；房间、门、玩家、战斗、地图与 UI 源码本轮未修改。

### Task 4B：CardWorkbench 功能界面

`ExpeditionSystem/UISystem/CardWorkbench.tscn` 为可编辑的 Control 场景，根节点保存为可见，非 @tool 脚本在运行时 _ready 隐藏。ExpeditionSystem 的 UISystem 常驻一个实例，由 ExpeditionManager.card_workbench 导出引用。公开入口为 ExpeditionManager.open_workbench() / close_workbench()，未来设施应调用该入口；本轮不增加设施或 E 输入。界面只用标准 PanelContainer/BoxContainer/Label/Button；没有新增装饰、素材、Theme、动画或 Fuel。`[SOURCE]`

CardWorkbench.gd 使用 CLOSED / MAIN_MENU / DRAW_OFFER / DELETE_EDITOR / DELETE_CONFIRMATION / ADJUST_EDITOR 表现状态，弱引用当前协调器和匹配会话，仅保存确认所需的临时精确卡牌引用。初始 Soul 从协调器查询，打开期间监听 soul_balance_changed，关闭/退出断开；不缓存余额或候选作为权威状态。调用会话后重新核验上下文，避免同步余额通知关闭界面后被旧回调重新打开。`[SOURCE]`

候选屏在场景中固定三个 Button 位置，各实例化原 `BattleSystem/CardSystem/Card.tscn`，启用 presentation_only 并调用新增 CardLogic.display_card_data(CardData)；不创建 CardInstance/UID 或替代渲染器。菜单 Draw 调用原 begin_draw，成功后按索引展示原候选，选中调用 choose_card(index)。失败保留候选及错误文本；关闭不清会话或退款，重开若有 pending 直接回候选屏且不再扣费。菜单 Delete/Adjust 使用子实例化的原 WeaponDeckEditor.tscn，两者传入同一远征武器与会话。Tab 使用远征原来的独立只读实例；两个实例共用同一个编辑器场景与脚本，不是第二套编辑器实现。`[SOURCE]`

删除选择仅打开简单确认面板，显示精确实例名称与所在牌组。Cancel/Esc 清除临时引用并返回删除选择，不调用业务；Confirm 调用会话 delete_card，依据 Result 显示反馈并刷新编辑器，成功后仍在删除模式。调整使用 EXPEDITION_EDIT；编辑器 close_requested 返回主菜单。Esc 每次仅处理一层并消费事件：确认取消、编辑返回主菜单、候选/主菜单关闭整个工作台。`[SOURCE]`

模态归属仍在 ExpeditionManager：打开前校验活动远征、探索/战斗/终局/场景切换及已有 Tab/M 模态，调用 WorldManager.begin_exploration_modal 保存原模式与鼠标状态。手动关闭仅在原模态仍有效时通过 end_exploration_modal 恢复；战斗、World 状态转换、清理和退出时自动关闭，不强行启用新阶段控制。工作台打开时 Tab/M 不叠加窗口，关闭后原功能保持。界面不访问 PlayerSaveManager，不执行保存，原工作台交易、钱包及敌人奖励未改。`[SOURCE]`

2026-10-30 CLI 隔离验证：`WORKBENCH_UI_RESULT checks=61 failures=0 saves=2`。覆盖场景实例化/保存可见性/运行隐藏、三张原卡牌和直接模板展示、三功能/确认取消与失效对象、满牌/缺魂/空池/候选失败保留、关闭重开与支付回调关闭、精确候选索引、调整/原武器隔离、Soul 监听、Esc/Tab/M 实际按键、移动与相机锁定/恢复、状态转换和真实 Battle 启动自动关闭、死亡返回及 UI 释放。2 次保存仅为原有入征/死亡边界，UI 新增保存为 0；日志 `.ai/runtime/workbench_ui_probe.log`。无脚本错误，空池诊断为预期用例，另有系统证书错误。未执行实际 Editor 打开、人工视觉/鼠标手感、多分辨率或导出验收；可见性依据保存场景与 headless 实例检查，不能等同人工视觉通过。

### Task 4B：CardWorkbench 功能界面

`ExpeditionSystem/UISystem/CardWorkbench.tscn` 为可编辑的 Control 场景，根节点保存为可见，非 @tool 脚本在运行时 _ready 隐藏。ExpeditionSystem 的 UISystem 常驻一个实例，由 ExpeditionManager.card_workbench 导出引用。公开入口为 ExpeditionManager.open_workbench() / close_workbench()，未来设施应调用该入口；本轮不增加设施或 E 输入。界面只用标准 PanelContainer/BoxContainer/Label/Button；没有新增装饰、素材、Theme、动画或 Fuel。`[SOURCE]`

CardWorkbench.gd 使用 CLOSED / MAIN_MENU / DRAW_OFFER / DELETE_EDITOR / DELETE_CONFIRMATION / ADJUST_EDITOR 表现状态，弱引用当前协调器和匹配会话，仅保存确认所需的临时精确卡牌引用。初始 Soul 从协调器查询，打开期间监听 soul_balance_changed，关闭/退出断开；不缓存余额或候选作为权威状态。调用会话后重新核验上下文，避免同步余额通知关闭界面后被旧回调重新打开。`[SOURCE]`

候选屏在场景中固定三个 Button 位置，各实例化原 `BattleSystem/CardSystem/Card.tscn`，启用 presentation_only 并调用新增 CardLogic.display_card_data(CardData)；不创建 CardInstance/UID 或替代渲染器。菜单 Draw 调用原 begin_draw，成功后按索引展示原候选，选中调用 choose_card(index)。失败保留候选及错误文本；关闭不清会话或退款，重开若有 pending 直接回候选屏且不再扣费。菜单 Delete/Adjust 使用子实例化的原 WeaponDeckEditor.tscn，两者传入同一远征武器与会话。Tab 使用远征原来的独立只读实例；两个实例共用同一个编辑器场景与脚本，不是第二套编辑器实现。`[SOURCE]`

删除选择仅打开简单确认面板，显示精确实例名称与所在牌组。Cancel/Esc 清除临时引用并返回删除选择，不调用业务；Confirm 调用会话 delete_card，依据 Result 显示反馈并刷新编辑器，成功后仍在删除模式。调整使用 EXPEDITION_EDIT；编辑器 close_requested 返回主菜单。Esc 每次仅处理一层并消费事件：确认取消、编辑返回主菜单、候选/主菜单关闭整个工作台。`[SOURCE]`

模态归属仍在 ExpeditionManager：打开前校验活动远征、探索/战斗/终局/场景切换及已有 Tab/M 模态，调用 WorldManager.begin_exploration_modal 保存原模式与鼠标状态。手动关闭仅在原模态仍有效时通过 end_exploration_modal 恢复；战斗、World 状态转换、清理和退出时自动关闭，不强行启用新阶段控制。工作台打开时 Tab/M 不叠加窗口，关闭后原功能保持。界面不访问 PlayerSaveManager，不执行保存，原工作台交易、钱包及敌人奖励未改。`[SOURCE]`

2026-10-30 CLI 隔离验证：`WORKBENCH_UI_RESULT checks=61 failures=0 saves=2`。覆盖场景实例化/保存可见性/运行隐藏、三张原卡牌和直接模板展示、三功能/确认取消与失效对象、满牌/缺魂/空池/候选失败保留、关闭重开与支付回调关闭、精确候选索引、调整/原武器隔离、Soul 监听、Esc/Tab/M 实际按键、移动与相机锁定/恢复、状态转换和真实 Battle 启动自动关闭、死亡返回及 UI 释放。2 次保存仅为原有入征/死亡边界，UI 新增保存为 0；日志 `.ai/runtime/workbench_ui_probe.log`。无脚本错误，空池诊断为预期用例，另有系统证书错误。未执行实际 Editor 打开、人工视觉/鼠标手感、多分辨率或导出验收；可见性依据保存场景与 headless 实例检查，不能等同人工视觉通过。

### Task 4A：共享牌组编辑器上下文

继续复用唯一 `BaseSystem/UI/WeaponDeckEditor.tscn`、WeaponDeckCard 和原 CardLogic 卡面；场景、布局、节点路径与默认可见性未改。DisplayMode 保留 EDIT / COMBAT_VIEW 的原枚举值，增加 EXPEDITION_EDIT / EXPEDITION_DELETE_SELECT。Base 的 open_for_edit / open_editor / display_weapon 与 transfer_requested 链路保留，Base 仍校验意图并调用 CardContainer.transfer_to，保存仍归原应用边界。编辑器不访问 PlayerSaveManager。`[SOURCE]`

远征调用 setup_editor(weapon, mode, workbench_session) → bool，必须显式提供原 Expedition WeaponInstance 和匹配的 CardWorkbenchSession，不能代入 Base 武器。编辑器只持有两者弱引用；get_weapon_instance() 返回原对象，没有额外副本。EXPEDITION_EDIT 直接复用 CardContainer.transfer_to 的原子移动、追加顺序和容量检查，不上报 Base 的转移信号、不保存；没有新增同容器重排算法（原界面也只支持跨容器末尾追加）。`[SOURCE]`

EXPEDITION_DELETE_SELECT 展示双牌组，仅左键选择，禁用卡片与区域拖放、右键转移。WeaponDeckCard 上报容器 ID/UID/窗口会话 ID，编辑器从当前容器重新解析精确对象并发 card_selected_for_deletion(CardInstance, DeckType)。DeckType 为 COMBAT/RESERVE，deck_id_for_type() 转为业务层既有 "combat_deck"/"reserve_deck"。编辑器不删除、不退款、不创建卡牌，也不显示确认；未来拥有者确认后调用 CardWorkbenchSession.delete_card，取消无需修改数据。`[SOURCE]`

refresh_weapon() 按原武器容器刷新；会话 card_added/card_removed 自动刷新，外部容器转移/顺序变化通过可见远征模式中的显示快照比较刷新，快照不作为权威数据。关闭/切换/退出时断开会话监听并丢弃上下文；会话清理后操作入口立即拒绝旧上下文，下一帧关闭显示，即使外部仍持有武器也不能继续编辑。COMBAT_VIEW 继续使用 get_player_deck 的数组输入、隐藏 Reserve、禁用修改，并沿原 Tab 模态流程开关。`[SOURCE]`

2026-10-30 CLI 隔离验证：`EDITOR_CONTEXT_RESULT checks=44 failures=0 saves=1`。覆盖 Base 原右键/拖放/容量、远征原引用/转移/隔离、两区精确选择/同模板实例区分/禁止修改、业务增删/外部转移刷新、模式切换/重开/无效数据/清理，以及 Base/远征真实 Tab 输入。1 次保存为既有入征边界，编辑器新增保存为 0；日志 `.ai/runtime/editor_context_probe.log`。源码比对确认场景、Base、存档/死亡/撤离、钱包、奖励及工作台业务未改。UI 输入以 headless 按键注入和原生控件回调验证，未进行人工鼠标拖拽、视觉、多分辨率或完整游玩/导出验收；没有工作台 UI 或设施。

### Task 4A：共享牌组编辑器上下文

继续复用唯一 `BaseSystem/UI/WeaponDeckEditor.tscn`、WeaponDeckCard 和原 CardLogic 卡面；场景、布局、节点路径与默认可见性未改。DisplayMode 保留 EDIT / COMBAT_VIEW 的原枚举值，增加 EXPEDITION_EDIT / EXPEDITION_DELETE_SELECT。Base 的 open_for_edit / open_editor / display_weapon 与 transfer_requested 链路保留，Base 仍校验意图并调用 CardContainer.transfer_to，保存仍归原应用边界。编辑器不访问 PlayerSaveManager。`[SOURCE]`

远征调用 setup_editor(weapon, mode, workbench_session) → bool，必须显式提供原 Expedition WeaponInstance 和匹配的 CardWorkbenchSession，不能代入 Base 武器。编辑器只持有两者弱引用；get_weapon_instance() 返回原对象，没有额外副本。EXPEDITION_EDIT 直接复用 CardContainer.transfer_to 的原子移动、追加顺序和容量检查，不上报 Base 的转移信号、不保存；没有新增同容器重排算法（原界面也只支持跨容器末尾追加）。`[SOURCE]`

EXPEDITION_DELETE_SELECT 展示双牌组，仅左键选择，禁用卡片与区域拖放、右键转移。WeaponDeckCard 上报容器 ID/UID/窗口会话 ID，编辑器从当前容器重新解析精确对象并发 card_selected_for_deletion(CardInstance, DeckType)。DeckType 为 COMBAT/RESERVE，deck_id_for_type() 转为业务层既有 "combat_deck"/"reserve_deck"。编辑器不删除、不退款、不创建卡牌，也不显示确认；未来拥有者确认后调用 CardWorkbenchSession.delete_card，取消无需修改数据。`[SOURCE]`

refresh_weapon() 按原武器容器刷新；会话 card_added/card_removed 自动刷新，外部容器转移/顺序变化通过可见远征模式中的显示快照比较刷新，快照不作为权威数据。关闭/切换/退出时断开会话监听并丢弃上下文；会话清理后操作入口立即拒绝旧上下文，下一帧关闭显示，即使外部仍持有武器也不能继续编辑。COMBAT_VIEW 继续使用 get_player_deck 的数组输入、隐藏 Reserve、禁用修改，并沿原 Tab 模态流程开关。`[SOURCE]`

2026-10-30 CLI 隔离验证：`EDITOR_CONTEXT_RESULT checks=44 failures=0 saves=1`。覆盖 Base 原右键/拖放/容量、远征原引用/转移/隔离、两区精确选择/同模板实例区分/禁止修改、业务增删/外部转移刷新、模式切换/重开/无效数据/清理，以及 Base/远征真实 Tab 输入。1 次保存为既有入征边界，编辑器新增保存为 0；日志 `.ai/runtime/editor_context_probe.log`。源码比对确认场景、Base、存档/死亡/撤离、钱包、奖励及工作台业务未改。UI 输入以 headless 按键注入和原生控件回调验证，未进行人工鼠标拖拽、视觉、多分辨率或完整游玩/导出验收；没有工作台 UI 或设施。

### 组成与通信

`ExpeditionSystem/ExpeditionSystem.tscn` 中，ExpeditionManager、WorldSystem、BattleSystem、UISystem 为同级节点。应用级 GameManager 在入树前传入持久武器来源，ExpeditionManager 通过 ExpeditionPlayerData 创建独立远征副本；Editor 直接入口在主场景入树后执行相同初始化。原 PrototypePlayerDataProvider 节点、脚本与 UID 元数据已删除。原玩家战斗属性迁到 ExpeditionManager Inspector，沿用场景已有值。`[SOURCE]`

```text
WorldManager.encounter_requested(RoomData, enemy_id)
→ ExpeditionManager
→ ExpeditionManager._create_player_data() / get_player_deck()
→ BattleManager.start_battle(deck, player_data, enemy_id)
→ WorldManager.resolve_encounter_request(RoomData, startup_succeeded)

WorldManager.world_state_changed(previous_state, current_state)
→ ExpeditionManager
→ BattleManager.set_presentation_ready(current_state == BATTLE)
```

### `ExpeditionManager`

Task 2：当前单敌人遭遇的奖励归协调器管理。EnemyData.soul_reward 为 Inspector 整数，默认 2；现有两个资源无覆盖，其他属性与资源文件未改。_on_world_encounter_requested 在 start_battle 前按相同 enemy_id 查询 AllEnemyData 并截取金额，仅在 Battle 启动和 World.resolve_encounter_request 成功后发布 _encounter_reward_active / _encounter_soul_reward。不在结果时重新查询房间或模板。`[SOURCE]`

既有 BattleManager.battle_ended(bool) 在 _on_entity_died 中由 is_battle_active 门闩保护：先停用 Battle、设置 VICTORY/DEFEAT，再通知；启动失败不发结果。ExpeditionManager 复用原连接，并检查避免重复连接；不从 EntityManager.entity_died 直接发奖。settle_active_encounter_reward 检查本场上下文、未领取、权威 VICTORY 和钱包，先设领取门闩再调用 add_soul，防止钱包通知重入。0 奖励直接标记完成，不调用 add_soul(0)；负配置/缺模板禁用本场奖励，钱包拒绝收入时报错并恢复未领取状态。结果 UI 流程不变。`[SOURCE]`

新战斗启动、失败交接、World INIT、死亡及 clear_player_data 清除奖励上下文；无胜负的 Battle 停用通过现有 _process 识别并清理，结算入口也拒绝并清理该状态。结果窗口关闭不重置领取状态；只有新遭遇重新初始化奖励，同类敌人可重复出现在后续遭遇并再次奖励。钱包和玩家模型不保存领取记录；无持久化、物理掉落、奖励表现或工作台。`[SOURCE]`

Task 2：当前单敌人遭遇的奖励归协调器管理。EnemyData.soul_reward 为 Inspector 整数，默认 2；现有两个资源无覆盖，其他属性与资源文件未改。_on_world_encounter_requested 在 start_battle 前按相同 enemy_id 查询 AllEnemyData 并截取金额，仅在 Battle 启动和 World.resolve_encounter_request 成功后发布 _encounter_reward_active / _encounter_soul_reward。不在结果时重新查询房间或模板。`[SOURCE]`

既有 BattleManager.battle_ended(bool) 在 _on_entity_died 中由 is_battle_active 门闩保护：先停用 Battle、设置 VICTORY/DEFEAT，再通知；启动失败不发结果。ExpeditionManager 复用原连接，并检查避免重复连接；不从 EntityManager.entity_died 直接发奖。settle_active_encounter_reward 检查本场上下文、未领取、权威 VICTORY 和钱包，先设领取门闩再调用 add_soul，防止钱包通知重入。0 奖励直接标记完成，不调用 add_soul(0)；负配置/缺模板禁用本场奖励，钱包拒绝收入时报错并恢复未领取状态。结果 UI 流程不变。`[SOURCE]`

新战斗启动、失败交接、World INIT、死亡及 clear_player_data 清除奖励上下文；无胜负的 Battle 停用通过现有 _process 识别并清理，结算入口也拒绝并清理该状态。结果窗口关闭不重置领取状态；只有新遭遇重新初始化奖励，同类敌人可重复出现在后续遭遇并再次奖励。钱包和玩家模型不保存领取记录；无持久化、物理掉落、奖励表现或工作台。`[SOURCE]`

ExpeditionManager 拥有 _expedition_player_data，不保留来源武器或来源容器。接收 World 遭遇请求时，get_player_deck() 从远征 Combat CardContainer 取得最新数组快照，并按场景配置创建 EntityData 启动 Battle，再交还启动结果。get_player_reserve_deck() 提供备用快照，get_expedition_weapon() 提供完整远征武器，兼容 get_player_combat_container() 也只返回远征容器。远征成员变化会出现在下一场 Battle；不缓存永久卡牌数组。空战斗牌组允许启动；缺 CardData 条目在 BattleManager._convert_deck_to_runtime() 跳过，保留可用卡的顺序和 RuntimeCard.source_instance_uid，不修改远征实例。缺 EnemyData 时 EntityManager 省略敌人及 AI，缺行动引用则跳过，无可用行动不排期；必需场景和非法行动数值仍明确失败。World 保留探索事实，Battle 保留单场状态；协调器持有远征数据、启动门闩和待确认结果标志。`[SOURCE]`

旧 initialize_player_combat_container() 和 PlayerSaveManager.get_expedition_combat_container() 的源码调用链已迁移并移除，避免继续绑定 Base 容器。PlayerSaveManager.get_expedition_deck() 和 validate_deck_handoff() 保留持久快照兼容接口，后者仍检查持久卡牌对象身份，不用于远征副本。复制校验来源身份、模板匹配、容器归属、实际容量及跨容器 UID；失败向上传播并阻止应用进入。此任务只改变数据所有权，不增加编辑业务或保存操作。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `ExpeditionSystem/ExpeditionSystem.tscn/ExpeditionManager`；导出 world_manager、battle_manager、result_ui 和玩家战斗属性 `[SOURCE]` |
| 输入 | `WorldManager.encounter_requested(room_data, enemy_id)`、`world_state_changed(previous_state, current_state)` |
| 输出 | BattleManager.start_battle()、WorldManager.resolve_encounter_request()、BattleManager.set_presentation_ready()；death_confirmed、开发 return_to_base_requested、extraction_requested(operation_id)；应用层失败通过 reject_extraction() 下发 |
| 数据 | `_is_starting_battle` 保存启动门闩，`_result_pending` 保存待确认结果；`_terminal_state` 为 ACTIVE/EXTRACTING/DEAD，`_extraction_operation_id` 拒绝过期失败回调；World 保留房间与 pending 事实 `[SOURCE]` |

### 初始房撤离入口与当前阻塞

`BattleRoom.tscn` 继续作为通用房间，只新增可调的 ExtractionFacilityMount 与撤离预制体引用。BattleRoom.build_room() 先清理旧设施，仅按 RoomData.RoomType.INITIAL 创建一个 ExtractionFacility.tscn；NORMAL 不创建。挂载位置使用原生 Node3D transform，交互半径使用场景中的 SphereShape3D.radius。占位 CylinderMesh 与 Label3D 没有阻挡移动的实体碰撞；未添加图片或新的全局交互系统。`[SOURCE]`

设施接收 World 提供的真实玩家和 enabled 值，只按 Area3D.overlaps_body() 显示提示；Task 5C 后远征 E/interact 由 WorldManager 唯一派发，撤离设施的独立 _unhandled_key_input 仅保留给未接管的独立场景。通知沿 ExtractionFacility → BattleRoom → RoomSet → WorldManager → ExpeditionManager → GameManager 上报。每层验证当前实例归属；World 检查当前 INITIAL 房间、探索/待处理遭遇、真实范围，协调器检查活动场景、牌组交接、战斗/结果及唯一终局门闩，应用层复核场景与转换状态。`[SOURCE]`

接受请求将终局门闩设为 EXTRACTING 并分配 operation_id；重复请求、旧回调、死亡后的失败回调不能重开该操作。当前没有资源仓库、随身物资/魂模型、逐物资转换数据、长期资源保存模块及幂等结算记录。GameManager._on_extraction_requested() 因此明确拒绝，调用匹配的 reject_extraction() 恢复交互并显示缺项；不调用保存、不清除活动标记、不结束远征、不返回 Base，也不声称收益已入账。木材/金属/塑料/魂的设计分类不等于已有转换数值或可假定为空的仓库。`[SOURCE]`

本次复用既有 PlayerSaveManager.save_with_expedition_marker() 与 GameManager._save_and_transition() 只验证开发返回和死亡路径，未新增可成功结算的替代函数。完整成功撤离须待资源归属、物资转换和持久结算能力真实落地；随身资源的适用结算边界也不得凭空推定。初始房停留及请求被拒绝不改变玩家控制或既有燃料行为。`[SOURCE]`

### 玩家战斗属性边界

ExpeditionManager._create_player_data() 沿用已配置的身份、HP 与护盾等基础配置，不再设置体力/法力双资源属性（R02 起玩家 AP 由当前 `CombatTuning` 经 EntityManager 初始化，并拒绝 `custom_properties` 覆盖 `action_points`/`max_action_points`）。EntityData 仍是每场战斗输入，本任务未实现跨战斗 HP 继承；持久双牌组归 WeaponInstance，不能从这些属性或旧测试 ID 列表推导牌组。`[SOURCE]`

### `WorldSystem`

`WorldSystem` 负责地图生成后的探索流程：`WorldManager` 保存地图、当前房间、World 模式和遭遇请求，`RoomSet` / `DoorSet` 根据地图数据装配场景。遇敌时它向 `ExpeditionManager` 报告房间与敌人，并通过 `PlayerVisualManager` 完成接近表现；它不构造牌组，也不启动 Battle。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `WorldSystem` 挂 `WorldManager.gd`；子节点为 `RoomSet`、`DoorSet`、`PlayerVisualRoot/PlayerVisual`、`WorldGenerator` `[LIVE]` |
| 输入 | `init_map(blueprint: MapBlueprint = null) -> bool`、`default_blueprint: MapBlueprint`、`DoorSet.door_opened_relay(door)`、`PlayerVisualManager.encounter_approach_finished(transition_id, succeeded)`、`resolve_encounter_request(room_data, should_prepare_battle)`；战斗表现入口 `show_enemy_attack_feedback(source_id)`、`show_enemy_hit_feedback(target_id)`、`show_player_damage_feedback()` |
| 输出 | `encounter_requested(room_data, enemy_id)`、`world_state_changed(previous_state, current_state)`；调用生成器、房间与门装配、玩家表现模式 |
| 数据 | `mapdata`（`rooms` / `doors`）、`current_room_coords`、`current_state`；`RoomData` 保存房间与敌人事实 `[SOURCE]` |

`WorldGenerator.generate(blueprint)` 返回 `rooms` / `doors` 字典；`WorldManager.init_map() -> bool` 检查结构和初始房间，依次检查 `RoomSet.build_rooms() -> bool`、`DoorSet.build_doors() -> bool`，再赋值 `mapdata` 并调用 `enter_explore_mode() -> bool`；探索切换失败时回滚清空地图。`RoomSet` 按 `RoomData.connected_doors` 建立 `BattleRoom`，并保存 RoomData 到实例及接近锚点的索引；`DoorSet` 创建 `Door` 并中继 `door_opened`。`[SOURCE]`

Blueprint 当前配置房间数/浮动、Boss 配额、遇敌/精英概率和类型权重。RoomData 只定义 `INITIAL/NORMAL`；所有房间均由一个 `battle_room_scene` 装配，尚无设施房或按类型选房间预制体的路径。生成器按 `EnemyData.enemy_level` 抽敌人（0 普通、1 精英、2 Boss）；现有两个模板为 0/1，默认 `boss_count = 0`。启用 Boss 配额前须提供 level 2 模板，否则生成 `has_enemies = true, enemy_id = -1`；房间仍可装配并进入战斗，省略缺失敌人。10 米网格和形状偏好仍为代码常量，World 的开门推算也使用 10 米网格。`[SOURCE]`

`BattleRoom.build_room() -> bool` 组装四面墙、地板和天花板，`is_assembled` 供创建它的 `RoomSet` 在入树同步 `_ready()` 后检查。敌人模板、`enemy_root`、接近锚点是可选内容；缺敌人模板时隐藏模型，缺接近目标时跳过运镜进入已启动 Battle。墙体、地板、天花板及其场景仍是必需依赖。任一必需组件失败时房间撤下本次挂载；`RoomSet` / `DoorSet` 失败时撤下本批实例。World 收到失败结果后清理两组实例、清空 `mapdata`、通过 `PlayerVisualManager` 停用探索输入并保持 `INIT`；再次进入探索时恢复输入。无门的有效地图不需要门场景。失败日志不替代各层的布尔结果。`[SOURCE]`

`BattleRoom/EnemyRoot/EnemyVisual` 是可选模型表现。`EnemyVisual.gd` 只移动自身的 `MeshInstance3D`，不移动 `EnemyRoot`、碰撞或实体属性；受击和攻击各用短 Tween 返回保存的局部变换，重复事件替换旧 Tween，房间清敌释放节点时终止效果。`[LIVE][SOURCE]`

`report_encounter()` 的 `true` 只表示有效通知已发出，不表示 Battle 已接受。World 保留唯一 pending 请求，直到协调器调用 `resolve_encounter_request()`；不读取监听者的同步处理结果。没有消费者时明确返回 `false`，不留下 pending，也不切换 World 状态。`[SOURCE]`

开门/遭遇目标仍在门打开动画完成后预测：`Door.open_door()` 记录交互开始时的玩家位置，`WorldManager._on_door_opened()` 沿原路径推算门对面的房间并更新 `current_room_coords`，避免奔跑穿门后的方向反转。它继续服务遭遇校验、准备、结果/反馈和撤离上下文；本次没有将其改成物理占用坐标，也没有改变开门通知时机。`entry_direction` 与 `is_player_inside/nearby` 沿用原行为，不作为地图发现或 checkpoint。`[SOURCE]`

### 真实入室与发现地图

`BattleRoom.tscn/RoomEntryArea` 是只监测的 Area3D。当前墙挂载位在水平 ±4.95 米，墙碰撞厚 0.1 米，故触发器水平范围为内侧 ±4.9 米（9.8×9.8），竖向 0.1–2.9 米；Inspector 可调整检测形状。World 将现有 `player_visual.player` 向 RoomSet 和各 BattleRoom 显式绑定。只有该物理体的重叠会启动检测，并继续检查玩家原点是否进入内侧水平范围，避免胶囊擦边就提前揭示。玩家重叠期间才运行检测；离开后停用，重入可再次报告位置。通知沿 `BattleRoom.player_entered(RoomData)` → RoomSet 校验当前实例并中继 `player_entered_room(Vector2)` → `WorldManager.register_player_entered_room()`；World 再核验当前真实占用。`[SOURCE]`

World 单独持有 `explored_room_coords: Array[Vector2]`、`player_room_coords`、`initial_room_coords`；未占用坐标用 Vector2.INF 表示。首次入室添加一次发现，返回旧室只移动标记。初始化/失败会清空记录并发出空快照；初始房不因生成而发现，初次物理同步后用当前房间实例补查占用，旧地图延迟检查和旧房间通知均不能污染新图。不修改 RoomData 或新增存档。`[SOURCE]`

`get_expedition_map_snapshot()` 只含发现坐标副本、实际玩家/初始坐标和生成器原有 ROOM_SIZE；经 `expedition_map_updated(snapshot)` → ExpeditionManager → `ExpeditionMap.display_map()`。UISystem 实例化独立 `ExpeditionMap.tscn`，根绘制脚本只呈现快照，沿原 X/Z→2D X/Y 投影统一居中、等比缩放，无未知占位/连接线。根节点的 Map Colors 独立导出白/绿/金黄颜色；菱形先画、较小玩家圆后画。`@tool` 仅提供隔离的单位样例预览，运行时 _ready 隐藏，不将预览当地图数据。`[SOURCE]`

ExpeditionManager 独占物理 M 输入及地图显隐，复用活动场景、ACTIVE、探索/遭遇、战斗启动/激活、结果和应用转换门闩，与 Tab 牌组窗口互斥；Esc 不关闭地图。World 的 `begin_expedition_map()` / `end_expedition_map()` 调用 PlayerVisualManager 的 `suspend_exploration_input()` / `resume_exploration_input()`，只停用 PlayerController / HeadController 并释放鼠标，不调用临时 change_mode，也不暂停 SceneTree。手动 M 关闭仍有效的探索时恢复输入和正常鼠标捕获；遭遇、World 离开探索、战斗、结果/终局或场景退出自动关闭，不激活过时探索控制。正式模式切换会使输入挂起标志失效。`[SOURCE]`

### `PlayerVisualSystem`

此处是 `WorldSystem/PlayerVisualRoot/PlayerVisual` 的文档分组；真实子场景根节点名为 `PlayerVisual`。它把 World 请求的探索、准备和战斗模式落实到玩家控制与相机，并将接近运镜的完成结果回报 World。`PlayerVisualManager` 及子节点持有表现状态；World 决定当前世界阶段和对应转换身份。`[LIVE][SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `PlayerVisualManager`、`PlayerController`、`HeadController`、`CameraBobMount/DamageShakePivot/PlayerCamera`、`PlayerDamageFeedback`、`DamageOverlay/Flash`、`DebugFreeCamera`；保存于 `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn` `[LIVE]` |
| 输入 | `change_mode(mode)`、`suspend_after_world_initialization_failure()`、`start_encounter_approach(target, transition_id)`、`cancel_encounter_approach(transition_id)`、`show_damage_feedback()`；玩家运动信号 |
| 输出 | `encounter_approach_finished(transition_id, succeeded)`；更新控制、相机和鼠标模式 |
| 数据 | `current_mode`、当前接近运镜 ID；运动与相机状态由子节点持有 `[SOURCE]` |

`player`、`head`、`player_camera` 是正式模式的必需引用，缺失时 `change_mode()` 在变更控制状态前失败。`bob_mount` 与 `debug_free_camera` 是可选表现；缺少调试相机时调试请求失败并保留原模式，探索和战斗模式仍可用。`[SOURCE]`

`PlayerDamageFeedback` 是可选表现节点：它只驱动行走晃动节点下的独立 `DamageShakePivot` 与不拦截输入的红色 `ColorRect`。重复受伤替换旧 Tween 并恢复基准局部变换；离开战斗模式或节点退出场景树时清理效果。`[LIVE][SOURCE]`

`PlayerCamera/Lantern` 实例来自独立的 `Lantern.tscn`；`LanternGravityPivot/LanternMotionPivot` 下共同承载 `ModelRoot` 与 `LanternLight`，模型通过独立的 `oil_lantern_001_production.tscn` 装配。`PlayerVisualManager` 将 `HeadController.rotation.x` 与已有玩家运动信号分别转发给 `LanternController.set_head_pitch()` 和 `update_movement()`；控制器只驱动有界的俯仰惯性、次级摆动与点燃期间的灯光闪烁，`set_lit(enabled)` 保持灯光开关接口，不持有燃料或其他玩法状态。`[LIVE][SOURCE]`

### `UISystem`

`UISystem` 显示远征的胜利或失败结果，并把玩家确认动作发给 `ExpeditionManager`。它持有面板显示状态与操作信号；结果由 `BattleManager` 判定，清敌与恢复探索由 `WorldManager` 执行。`[SOURCE]`

同一 CanvasLayer 另含共享 `res://BaseSystem/UI/WeaponDeckEditor.tscn` 的隐藏实例，导出给 ExpeditionManager；结果 UI 脚本不管理牌组窗口。ExpeditionManager 在 `_input()` 消费 Tab，仅在活动场景、已初始化远征玩家数据、ACTIVE、World 的无冲突 EXPLORE 且无战斗启动/激活、待确认结果或应用场景切换时打开 COMBAT_VIEW。输入来自 `get_player_deck() -> Array[CardInstance]` 的顺序副本，引用远征独立实战卡牌，不携带武器/备用容器或构造 RuntimeCard。`[SOURCE]`

ExpeditionManager 通过 `WorldManager.begin_exploration_modal()`、`is_exploration_modal_valid()`、`end_exploration_modal(restore_controls)` 协调控制；World 保存原模式/鼠标状态并向 PlayerVisualManager 下发 `change_mode("modal")`，不暂停 SceneTree。仅仍有效的探索内手动关闭恢复旧控制。遭遇、战斗开始/结果、离开 EXPLORE、撤离/终局、应用场景切换或场景退出时自动关闭，不回写旧探索模式；每帧资格检查覆盖状态标志变化。若窗口被遭遇打断而请求随后遭拒，在 pending 成功释放且仍可探索时由 World 重新进入探索，避免残留控制锁。`GameManager.is_scene_transition_pending()` 只读暴露既有转换门闩。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `ExpeditionSystem/ExpeditionSystem.tscn/UISystem`；`ExpeditionResultUI.gd`、`VictoryPanel`、`GameOverPanel`、共享 `DeckEditor` 实例 `[LIVE]` |
| 输入、输出与数据 | 接收结果显隐请求；发出 `victory_confirmed`、`restart_requested`，不修改 World 或 Battle `[SOURCE]` |

ExpeditionManager 接收 BattleManager.battle_ended。胜利确认仍清敌并恢复探索；失败按钮保留 RestartButton/restart_requested 接线，标签改为“返回基地”，由协调器发出 death_confirmed，GameManager 保存容器并清恢复标记后进入 Base。失败时保留结果面板供重试，不再重新加载远征。`[SOURCE]`

## 6. BattleSystem

`BattleSystem` 常驻于远征场景，但由 `BattleManager` 控制单场战斗的启动、激活与结束。内部子系统分别持有时间、实体、卡牌、AI 与界面状态；外部通过 `BattleManager` 提交输入并接收结果。`[LIVE][SOURCE]`

### 保存的内部结构

`BattleSystem` 根节点挂 `BattleManager.gd`。`Timeline`、`EnemyAI` 与 `EntityManager` 仍是 `BattleSystem.tscn` 中的内联节点；`CardSystem` 和 `CombatHUD` 在 `UI` 下分别实例化各自的场景。`[LIVE]`

```text
BattleSystem [BattleManager]
├─ Timeline
├─ EnemyAI
├─ EntityManager
│  ├─ PlayerEntity [CombatEntity]
│  │  └─ AttributeSet
│  └─ EnemyEntity [CombatEntity]
│     └─ AttributeSet
└─ UI（CanvasLayer）
   ├─ CardSystem [CardManager]
   │  └─ HandLayout [Control]
   │     └─ PlayerHandDeck
   └─ CombatHUD [CombatHUD.tscn]
      ├─ EnemyStatus
      ├─ PlayerInformation
      └─ ActionButtons
```

### `BattleManager`

`BattleManager` 是单场战斗的协调入口：接收远征提供的玩家数据、牌组与敌人 ID，初始化实体和卡牌子系统，再连接时间轴行动与结算。它持有战斗激活、结果及输入/表现门闩；逻辑时间、实体属性和牌堆仍由对应子系统持有。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `ExpeditionSystem/BattleSystem/BattleSystem.tscn` 根节点；导出引用绑定 `Timeline`、`EntityManager`、`UI/CardSystem`、`UI`、`UI/CombatHUD` `[LIVE]` |
| 输入 | `start_battle(external_deck, external_player_data, enemy_id) -> bool`、`set_presentation_ready(is_ready) -> bool`、`request_draw_to_full()`、`request_advance_time()`、`request_discard_card(runtime_card) -> bool`（R02）、`get_action_point_preview()`、`apply_combat_tuning(candidate)`、`get_combat_tuning_snapshot()`、调试 AP 命令 `set_current_action_points`/`refill_action_points`/`clear_action_points`；接收 Card、Timeline、Entity 信号 |
| 输出 | `battle_started`、`battle_ended(is_player_victory)`、`input_lock_changed(is_locked)`、`combat_tuning_changed`（R02）、`visual_effect_requested(visual_type, data)`、`enemy_attack_started(source_id, execution_id, effect_id)`、`health_damage_applied(target_id, source_id, amount, execution_id, effect_id)`、`action_presentation_cancelled(execution_id)`；调用 Timeline、EntityManager、CardManager |
| 数据 | `is_battle_active`、`battle_result`、启动与输入锁状态、表现就绪状态、当前行动的表现凭据、`_combat_tuning` 配置副本与 `_action_settlement_active` 重入锁（R02）；`UI.visible` 随激活与表现状态更新 `[SOURCE]` |

`start_battle()` 将 `CardInstance[]` 转为 `RuntimeCard[]`，预检后复位 `Timeline`，依次初始化 `EntityManager` 和 `CardManager`。首次敌方行动必须成功进入时间轴才激活战斗。`EntityManager.entity_died` 触发战斗关闭、`Timeline.cancel_advancement()` 与 `battle_ended`。`[SOURCE]`

必需子系统、实体属性容器、手牌场景和 HUD 控件通过布尔预检；失败时拒绝启动，不继续激活半装配 Battle。`set_presentation_ready(false)` 可在父级初始化交接时早于 Battle 的 `_ready()` 调用，但也校验已保存引用。存档模块可选，非空但缺少 `save_initial_state()` 时警告并跳过快照。`visual_effect_requested` 保留普通表现通知，不参与当前行动的完成门闩。`[SOURCE]`

`BattleManager` 在 `Timeline.action_triggered` 后为该次执行分配单调递增的 `execution_id`，开启表现登记窗口；已确认出牌且仍在播放的卡牌离场、攻击开始和每次实际 HP 损失各登记一个 `effect_id`。`CardManager` 经 `PlayerHandDeck` 报告卡牌离场或移除；`ExpeditionManager` 将战斗表现事件交给 World 组件，并把 Tween 完成或取消回调带回 `notify_visual_completed(execution_id, effect_id)`。玩家受伤组件同时运行镜头与红屏 Tween，两个都结束后才回报一个完成凭据。派发窗口关闭且本次全部凭据归还后，`action_transition_delay`（Inspector 范围 `0–1` 秒，默认 `0.1` 秒）可额外等待，再补排下一次敌方行动并调用 `Timeline.notify_action_finished(action)`。等待期间仍保留原行动的 Timeline 门闩；取消、战斗结束或重启会清空等待令牌，过期计时器不能确认后续行动。没有启动的可选表现立即归还凭据；重复和过期回调被身份检查拒绝。外部取消、死亡、启动失败及重开会清理凭据并取消在途表现。抽牌、悬浮及弃牌动画不属于这次行动的完成门闩。`[SOURCE]`

保存值覆盖脚本默认值：`BattleSystem.tscn` 为 `0.4` 秒，远征实例再次覆盖为 `0.5` 秒。替换异步反馈必须保留成功、取消与释放时的完成回报；当前没有“回调丢失后自动超时放行”的通用机制。上述延迟与 Tween 只影响现实等待，逻辑时间仍由 Timeline 决定。`[LIVE][SOURCE]`

### `Timeline`

`Timeline` 保存逻辑时间与行动队列，按排期触发 `CombatAction`，再等待同一行动的完成确认；若目标区间仍有下一行动，它从下一帧开始，避免开闸时同帧连发。Battle 通过它统一推进玩家出牌、空等及敌方行动的时间；实体结算和卡牌状态不由时间轴持有。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `BattleSystem/Timeline`；`ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` `[LIVE]` |
| 输入 | `add_action(action) -> bool`、`reset_for_battle() -> bool`、`receive_card(runtime_card, source_id, target_id)`、`advance_timeline_to(target_time)`、`notify_action_finished(action)`、`cancel_advancement()` |
| 输出 | `action_triggered(action)`、`time_advanced(delta_time)`、`timeline_data_updated(current_time, action_line)`、`pending_action_changed(is_pending)`、`timeline_advancement_finished`；`get_scheduled_enemy_action_snapshots(horizon)` 返回字典快照 |
| 数据 | `current_time`、`action_line`、`is_advancing`、当前待确认行动；按触发时间、优先级及玩家先序排序 `[SOURCE]` |

### `EntitySystem`

`EntitySystem` 是实体相关代码的概念分组，实际由 `EntityManager`、`CombatEntity` 与 `AttributeSet` 等节点承担。`EntityManager` 用玩家数据和敌人 ID 装配实体，转交到期行动并连接 `EnemyAI`；属性数值保存在各实体的 `Attribute` 中，资源回复进度保存在 `EntityManager`。`[LIVE][SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | 概念分组；`BattleSystem/EntityManager` 下有 `PlayerEntity` 与 `EnemyEntity`，各含 `AttributeSet`；`EntityManager` 引用同级 `EnemyAI` `[LIVE]` |
| 输入 | `initialize(player_data, enemy_id, tuning = null)`、`can_initialize(player_data, enemy_id, tuning = null)`、`plan_next_enemy_action(current_timeline_time, source_id)`、`execute_action(action)`、`can_player_afford(cost: int)`、`consume_player_resource(cost: int)`、`advance_player_resource_regeneration(delta_time: int)`、`apply_action_point_tuning(old, new)`、`set_player_action_points`/`restore_player_action_points`/`clear_player_action_points_state`（R02） |
| 输出 | `enemy_action_generated(action)`、`visual_effect_generated(visual_type, data)`、`entity_died(entity)`、`health_damage_applied(target_id, source_id, amount)`；`get_enemy_entities()`、`get_action_point_snapshot()`、`get_player_action_points()`、`get_player_max_action_points()`、`get_action_recovery_progress()` |
| 数据 | `CombatEntity.attribute_set` 中的 `Attribute`（含 `action_points`/`max_action_points`）保存战斗数值；`EntityManager._action_recovery_progress` 保存唯一 AP 自然恢复进度（R02 替代原体力/法力双进度） `[SOURCE]` |

`EntityManager.initialize()` 从 `EntityData` 注册玩家属性，从 `AllEnemyData.get_enemy(enemy_id)` 注册敌人属性并注入 AI 行动池。`CombatEntity.apply_attribute_impact()` 处理属性冲击，负向 `hp` 先扣 `shield`。`[SOURCE]`

当前初始化/AI/目标查找都只配置一个敌人；`get_enemy_entities()` 的枚举并不提供多敌人装配。`_get_entity_by_id()` 还把任意 `enemy_` 前缀映射到这个唯一实体。实体 Buff 当前统一作用于 `hp`，没有从载荷选择其他属性的契约。敌人要获得护盾，须在 `EnemyData.attributes` 中显式定义 `shield`，否则通用属性冲击不会创建该属性。`[SOURCE]`

`EntityManager.execute_action()` 比较每次 HP 冲击前后的实际生命值，只在确实扣血时发出 `health_damage_applied`；护盾完全吸收的攻击不产生该事件。敌方 `CombatAction.action_type` 来自 `EnemyAction`，`BattleManager` 仅在时间轴触发 `attack` 时发出 `enemy_attack_started`。`ExpeditionManager` 接收两种事件并调用 World 的表现入口；World 按当前 `RoomData.enemy_id` 查找 `BattleRoom/EnemyRoot/EnemyVisual`，或将玩家受伤交给 `PlayerVisualManager`。`EnemyVisual` 在模型归位或取消时回报完成；`PlayerDamageFeedback` 在镜头归位及红屏透明后回报完成。它们不参与伤害、命中及逻辑时间计算。`[SOURCE]`

### `CardSystem`

`CardSystem` 负责战斗内牌组和手牌：`CardManager` 持有抽牌、手牌、弃牌堆并处理卡牌请求，手牌节点负责界面输入。它接收 `BattleManager` 转换后的 `RuntimeCard`；出牌是否可支付以及何时进入时间轴由 `BattleManager` 协调，单卡 Buff 保存在该 `RuntimeCard`。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `BattleSystem/UI/CardSystem` 挂 `CardManager.gd`；子场景内联 `HandLayout/PlayerHandDeck`，卡牌节点由 `Card.tscn` 实例化 `[LIVE]` |
| 输入 | `initialize(player_deck: Array[RuntimeCard])`、`draw_initial_hand()`、`draw_cards(amount)`、`preview_player_draw_count()`、`can_discard_card(runtime_card)`、`confirm_play_card(runtime_card)`、`discard_card(runtime_card)`（只移动牌不扣费）、`advance_hand_buffs_time(delta_time)`、`set_input_locked(is_locked)`；`PlayerHandDeck.card_play_requested`、`PlayerHandDeck.card_discard_requested` |
| 输出 | `deck_initialized`、`card_drawn`、`card_play_requested`、`card_played`、`card_play_presentation_completed`、`card_discarded`、`card_discard_requested(runtime_card)`（R02 主动弃牌请求转发，交由 BattleManager 裁决扣费）、`discard_shuffled_into_draw`、`hand_pile_cleared`；更新手牌节点 |
| 数据 | `draw_pile`、`hand_pile`、`discard_pile`；`initial_hand_size`（起手，默认 5）与 `hand_limit`（上限，默认 5）独立（R02）；每张 `RuntimeCard.active_buffs` 保存战斗内卡牌 Buff `[SOURCE]` |

### `EnemyAI`

`EnemyAI` 根据 `EntityManager` 注入的行动池与敌我 ID 规划 `CombatAction`，再经 `EntityManager` 和 `BattleManager` 交给 `Timeline` 排期。它持有行动池、冷却和规划时间；敌人属性属于 `CombatEntity`，行动排期属于 `Timeline`。每次请求只规划一个行动；全部技能冷却时从最早可用时刻继续规划。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `BattleSystem/EnemyAI`；`ExpeditionSystem/BattleSystem/CombatSystem/Scripts/EnemyAI.gd` `[LIVE]` |
| 输入 | `setup_ai(action_pool, entity_id, target_id)`、`plan_initial_actions()`、`plan_next_action(current_timeline_time)` |
| 输出 | `action_planned(action: CombatAction)`；经 `EntityManager.enemy_action_generated` 进入 `Timeline.add_action()` |
| 数据 | `_action_pool`、`_cooldown_tracker`、`_last_planned_time`、施法者与目标 ID `[SOURCE]` |

`EntityManager.initialize()` 调用 `plan_initial_actions()` 生成首个排期行动。之后 `BattleManager` 在敌方行动结算及其表现完成、Battle 仍激活且原行动仍为 Timeline 待确认对象时，经 `EntityManager.plan_next_enemy_action()` 请求补充一个行动，再确认原行动完成，使 `Timeline` 在继续推进时看到新排期。重复行动引用、过期时间与排期失败由 `Timeline.add_action()` 拒绝并返回结果；BattleManager 检查结果，不进行同步重试。当前保存场景只有一个敌人实体；多个独立 AI 实例各自保存冷却与规划指针。`[SOURCE]`

`EnemyAction` 当前在两个敌人 `.tres` 内作为子资源编辑；支持配置时间、冷却、权重和 `effect_data`。AI 的 `attack` 读取 `damage`（缺省 10），`buff` 读取 `shield` 并以自身为目标，`skill` 仍为 `pass`；行动 priority 固定为 1。EntityManager 跳过缺失行动引用，空池只停用敌人排期，不阻止 Battle 初始化；非正 time_cost 和负 cooldown 仍明确拒绝。尚未校验 action_id 唯一性、权重或效果字典模式。后续补排失败会记录错误并确认原行动，不会自动结束 Battle 或恢复敌方行动链。`[SOURCE]`

### 战斗 `UI`

战斗 `UI` 展示战斗状态并把手牌操作送往 `CardManager`。`BattleManager` 监听现有子系统信号，合并同一帧更新，向 `CombatHUD.display_state(snapshot)` 下发显示值；HUD 只更新自身控件，不连接或查询玩法系统，不保存战斗结束副本。`BattleManager` 决定整层界面显隐，并经 `CardManager.set_input_locked()` 向手牌视图下发输入锁。`[SOURCE]`

| 项目 | 当前实现 |
| --- | --- |
| 位置与组成 | `BattleSystem/UI` 为 `CanvasLayer`；`CardSystem` 是原有场景实例，`PlayerInformation` 位于 `CombatHUD.tscn` 内，取代父场景中原本空置的同名节点。HUD 场景持有敌人血条、玩家生命与资源标记、未来行动图标模板及只读提示框、抽牌、弃牌、推进按钮；BattleSystem 根节点绑定 `combat_hud` `[LIVE]` |
| 输入 | `BattleManager` 控制 `UI.visible` 并调用 `CombatHUD.display_state(snapshot)`；HUD 三按钮向 `BattleManager` 发出操作意图（补牌/弃牌/等待分别走 `request_draw_to_full`、弃牌模式切换、`request_advance_time`）；`PlayerHandDeck` 与 `CardLogic` 接收卡牌数据、弃牌模式和输入锁 |
| 输出 | `CardLogic.card_played_request` → `PlayerHandDeck.card_play_requested` → `CardManager.card_play_requested`；卡牌悬停由 `Card_Interaction` 检测，经 `CardLogic.hover_changed`、`PlayerHandDeck.card_hover_changed`、`CardManager.card_hover_changed` 通知 `BattleManager`；主动弃牌意图经 `PlayerHandDeck.card_discard_requested` → `CardManager.card_discard_requested` 上送 `BattleManager.request_discard_card` 裁决后执行并退出模式；HUD 刷新玩家与敌人状态、AP 菱形/恢复条/预览及未来行动图标 |
| 数据 | `CombatHUD` 只保留控件引用、按钮显示状态、当前悬停图标的显示身份及预览中的行动实例 ID；行动图标保存对应快照的实例标识与显示字段作为节点元数据。`CombatHUD.hide_intent_tooltip()` 和 `clear_intent_preview()` 分别清除提示框和预览。弃牌模式由 `PlayerHandDeck` 持有并向各卡牌视图下发；`BattleManager` 协调按钮、输入锁、模式结束及只读悬停预览。`CardManager` 仍持有牌堆，且只在手牌区下方的空白点击时发出取消通知。刷新排队标志属于 `BattleManager` `[SOURCE]` |

快照包含 `player`、`enemies`、`piles`、`current_time`、`future_actions`、`preview_action_ids`、`scheduled_actions`、`input_allowed`、`is_advancing`、`has_pending_action`、`battle_ended` 及 R02 的 `action_points`（`current/max/progress/interval/amount`）与 `ap_preview` 等只读显示字典，只含字典、数组和显示值。实体快照含 ID、名称及 HP/上限（R02 起不再导出体力/法力进 `_get_entity_display_data` 的体力法力显示路径，AP 统一在 `action_points` 快照给出）。`future_actions` 继续使用 100 时间单位窗口，行动条目包含 `action_instance_id`（本次运行中的 `CombatAction` 实例标识）、`source_id`、`action_name`、`action_type`、`trigger_time`、`relative_time` 和 `priority`；攻击的明确负向 HP 冲击另提供 `base_damage`，增益的明确正向护盾冲击另提供 `shield_gain`，均为可选显示值。`BattleManager` 用悬停 `RuntimeCard.get_time_cost()` 与 `get_priority()` 和当前 `future_actions` 计算本次时间推进可到达的实例 ID；Timeline 的目标时间含边界，同刻优先级只改变结算先后。`CombatHUD` 仅按这些 ID 缩放已有可见图标，弃牌模式、输入锁及战斗关闭会清除预览。HUD 用首个敌人快照绘制上方细血条及对应行动图标，悬停时依实例标识显示名称、类型、时间及已有数值，并随鼠标移动且保持在视口内；玩家当前/最大 HP 同时驱动左下横条与数值，底部 AP 菱形区（`ActionPointPips`）以实心/空心菱形与 `current / max` 数值表达当前行动力（R02 替代原底部体力/法力两组菱形）。CardSystem 内联的 HandLayout 定义下方中间可用区域，其 PlayerHandDeck 根据真实卡数在宽高范围内缩放居中；ActionButtons 在 HUD 内保持右侧纵向按钮。空纹理槽只负责装饰。未收到快照的独立 HUD 保留场景占位值，Expedition 场景保留 HUD 显示覆盖。`[SOURCE]`

## 7. 数据结构与生命周期

| 数据层 | 所有权与生命周期 |
| --- | --- |
| CardData / WeaponData | 数据库索引的共享静态定义；保存模板数值和起始引用，不作为可变玩家状态 |
| WeaponInstance | 持久版本归 PlayerCardSaveModule；独立远征版本归 ExpeditionPlayerData；UID、模板关联及双牌组初始等价，可变实例互不共享 |
| ExpeditionPlayerData | ExpeditionManager 持有的单次远征 RefCounted 模型；初始化完整复制，失败/替换/退出时清理，不序列化 |
| CardContainer / CardInstance | 武器拥有容器，容器有序持有卡牌；CardInstance 保存具体卡 UID、模板 ID 和长期 modifiers，弱引用记录当前所属容器 |
| RuntimeCard | BattleManager 从 combat_deck 转换，CardManager 管理战斗牌堆；source_instance_uid 关联原卡，不生成持久身份，不写回临时状态 |

| 数据链 | 当前转换与持有位置 | 证据 |
| --- | --- | --- |
| `MapBlueprint → WorldGenerator.generate() → mapdata → RoomSet / DoorSet` | `WorldManager.mapdata` 保存 `rooms` / `doors`；两个 Set 创建场景实例 | `[SOURCE]` |
| `RoomData → BattleRoom` | `mapdata.rooms` 的 `RoomData` 传给 `BattleRoom.room_data`；`RoomSet` 保存对象到实例的映射 | `[SOURCE]` |
| `WeaponData → WeaponInstance → combat_deck / reserve_deck` | GameManager 按 NewGameConfig 选择初始模板并请求创建；已有武器由 PlayerCardSaveModule 恢复，PlayerSaveManager 协调存取 | `[SOURCE]` |
| `CardData → CardInstance → RuntimeCard → CombatAction` | 新武器工厂逐项创建持久 CardInstance；ExpeditionPlayerData 显式复制双牌组；每场 BattleManager 从最新远征 combat 快照保留来源 UID；RuntimeCard 生成行动 | `[SOURCE]` |
| `EntityData → CombatEntity → AttributeSet → Attribute` | ExpeditionManager 按已有场景配置构造 EntityData；EntityManager 注册属性 | `[SOURCE]` |
| `EnemyData / EnemyAction → CombatEntity / EnemyAI → CombatAction` | `AllEnemyData.get_enemy()` 提供属性和行动池；`EntityManager` 装配敌人并启动首轮规划，BattleManager 在行动结算后请求下一次规划 | `[SOURCE]` |
| `RuntimeCard / EnemyAI → CombatAction → Timeline → EntityManager` | 卡牌与 AI 生成行动；Timeline 排期；BattleManager 转交到期行动 | `[SOURCE]` |
| `SaveModule → SaveManager → JSON` | 注册模块提供序列化数据；`SaveManager` 写入 `metadata` / `modules_data`，加载时回调模块 | `[SOURCE]` |

`BattleManager._convert_deck_to_runtime()` 将 `CardInstance.unique_id` 传给 `RuntimeCard.source_instance_uid`。模板数字 ID、Godot Resource UID 和卡牌实例 UID 是不同身份；同模板的具体卡具有不同实例 UID。`RuntimeCard` 不生成来源身份，无实例来源时允许空字符串。`CardInstance.modifiers` 仍只保存在输入实例中，未参与 runtime 属性计算；转换语义待设计，本次未自动映射到 Buff。`[SOURCE]`

`CardInstance.new(id, template, instance_uid = "")` 和 from_dictionary(data, template) 接收匹配 CardData；已存模板缺失时仍保留身份与修改器，战斗转换时跳过。新 UID 使用 256 位安全随机值，恢复保留有效旧 UID，旧数据缺 UID 时补建并警告。RuntimeCard 来源 UID 契约不变；本次未新增 modifier/Buff 转换。`[SOURCE]`

### 静态武器模板基础

WeaponData extends Resource，字段为 id、name、description 与 starting_combat_deck_card_ids / starting_reserve_deck_card_ids。静态引用允许重复模板 ID；WeaponInstance.create_starting() 逐项创建独立 UID。共享模板不保存玩家可变状态，武器实例持有两个有序容器。`[SOURCE]`

`Scripts/WeaponData/AllWeaponData.gd` 作为唯一武器定义索引，沿用现有全局静态数据库模式；注册于 AllCardData 之后，只扫描 Weapons/ 同层 `.tres`（R01 起先要求 `AllCardData.initialization_succeeded`）。武器资源无效、ID 非正数/重复、起始战斗牌组超过 20 张或起始数组引用不存在的 `CardData` 时明确失败，不发布部分索引；`WeaponInstance.create_starting` 被外部直接调用且传入字典缺卡时仍跳过缺失项并警告；重复卡牌模板 ID 合法。`[SOURCE]`

get_weapons() 返回索引浅副本，get_weapon(id) 对不存在 ID 返回 null，空库有效且不反复重载。现有用户资源 testweapon.tres（3001）保留原身份与描述，配置 20 张战斗引用和 10 张备用引用。GameManager 从独立 NewGame.tres 读取初始选择；武器切换和装备 UI 未实现。`[SOURCE]`

### 内容创建与消费的实际边界

- 卡牌模板正式编辑来源为 `Data/Cards/` 与 `Data/Localization/cards.csv`（启动内存构建 `CardData`）；`Scripts/CardData/Cards/` 旧 `.tres` 原位保留但生产不加载。新武器的双牌组来自 WeaponData 两组起始引用，Battle 只转换已有 combat_deck。`RuntimeCard.create_action()` 生成伤害与可选 shield 冲击，并按 `effects` 数组调用每个 `CardEffect.append_to_action()`（非 `CardEffect` 项诊断跳过）。`[SOURCE]`
- 当前正式七张中“蓄力”“崩势步”“致命斩击”带有 `E_NextAttackDamage` 效果并已在战斗接入下一次攻击增伤（`BattleManager` 在 `action_triggered` 的 `_dispatch_action` 中先 `_apply_next_attack_buffs` 再结算行动，随后登记本行动 `next_attack_buffs` 到 `_pending_next_attack_buffs`）。“迅跃斩”文案虽写有“伤害提升10%”但实际 `effects` 为空、无该效果，属保留待 R05 重做的历史文案差异。`[LIVE][SOURCE]`
- `get_resource_cost()` 读取 `action_cost` 并应用合法费用 Buff（结果非负），`get_resource_type()` 统一返回 `"action_points"`；`BattleManager._on_card_play_requested()` 预检与扣费均经 `runtime_card.get_resource_cost()` 与 `EntityManager` 的统一 AP 接口，牌面 `{cost}`、白色费用数字与实际扣除的 AP 一致，主分类（`get_category()`）不参与费用类型判断。`[SOURCE]`
- 计数 Buff 在 `CardManager.confirm_play_card()` 内消耗，早于 `Timeline.receive_card()` 创建行动；持续时间只由 `advance_hand_buffs_time()` 推进当前手牌。此处记录当前顺序，不将其确认为最终 Buff 规则。`[SOURCE]`
- 持久 CardInstance 随 Base 武器保存恢复；远征 CardInstance 为独立表示并跨本次遭遇复用，不直接保存或回写 Base。EntityData 仍按每场配置创建，未接入跨战斗 HP 继承或战斗属性写回。`[SOURCE]`

### 存档接口的当前兼容性

`BattleSaveModule` 的玩家字段已与当前 EntityData 对齐，敌人恢复也会查模板取得行动池；旧文档关于字段/构造签名仍全面不兼容的结论已失效。但该类继承 `SaveModule/RefCounted`，当前没有实例化/注册调用链，不能赋给 Battle 的 `battle_save_module: Node`，也没有其要求的 `save_initial_state()`；`_compile_input_to_runtime()` 仍为空，`input_deck = [CardInstance]` 不是有效具体牌组。`RuntimeCard.to_dictionary()` 亦未覆盖临时 Buff。`[SOURCE][LEGACY]`

遗留 `BattleSaveModule.load_save_data()` 仍手工以两参数构造 RuntimeCard，未调用其 `from_dictionary()`，因此也不恢复新增来源 UID；该路径未启用，本次按存档暂停边界保留，不将新的 dictionary 契约宣称为完整存档兼容。`[SOURCE][LEGACY]`

遗留 `BattleSaveModule.load_save_data()` 仍手工以两参数构造 RuntimeCard，未调用其 `from_dictionary()`，因此也不恢复新增来源 UID；该路径未启用，本次按存档暂停边界保留，不将新的 dictionary 契约宣称为完整存档兼容。`[SOURCE][LEGACY]`

本次按用户明确任务恢复玩家容器的最小存档接入，仅包含两个容器、初始化身份和 expedition_was_active。Room Entry / Battle Start Checkpoint 尚未实现；当前中断恢复直接生成新远征，不恢复旧地图、房间或战斗。旧 BattleSaveModule 保持未启用，其接口问题不由本次玩家模块修复。`[SOURCE]`

## 8. 跨系统通信

### 远征与世界

`encounter_requested(room_data, enemy_id)` 同时传房间对象和敌人 ID，因为 World 持有房间遭遇事实，`ExpeditionManager` 需要用原对象核对 pending 请求及当前房间，并用 ID 校验和启动对应敌人。协调器决定启动结果，World 通过 `resolve_encounter_request()` 接受或释放这次请求。接近运镜的 `transition_id` 让 World 将回调匹配到当前准备转换，`succeeded` 则告知运镜结果；World 再发布状态变化供 Battle 开放表现。`[SOURCE]`

| 方向 | 接口与重要参数 | 当前传递 |
| --- | --- | --- |
| `Door → DoorSet → WorldManager` | `door_opened(door: Node3D)` → `door_opened_relay(door: Node3D)` | 门节点身份；World 根据玩家和门位置更新当前房间 `[SOURCE]` |
| `WorldManager → ExpeditionManager` | `encounter_requested(room_data: RoomData, enemy_id: int)` | 当前房间原对象及敌人 ID `[SOURCE]` |
| `ExpeditionManager → WorldManager` | `is_encounter_pending(room_data)`、`has_valid_encounter_approach(room_data, enemy_id)`、`resolve_encounter_request(room_data, should_prepare_battle)` | 校验并接受或释放同一遭遇请求 `[SOURCE]` |
| `WorldManager → PlayerVisualManager` | `change_mode(mode: String)`、`start_encounter_approach(target: Node3D, transition_id: int)` | World 模式与房间接近锚点 `[SOURCE]` |
| `PlayerVisualManager → WorldManager` | `encounter_approach_finished(transition_id: int, succeeded: bool)` | 接近完成身份与结果；World 校验后进入 `BATTLE` `[SOURCE]` |
| `WorldManager → ExpeditionManager → BattleManager` | `world_state_changed(previous_state: int, current_state: int)` → `set_presentation_ready(is_ready: bool)` | `BATTLE` 状态开放战斗 UI 与输入表现门闩 `[SOURCE]` |
| `BattleManager → ExpeditionManager → WorldManager` | `enemy_attack_started(..., execution_id, effect_id)` / `health_damage_applied(..., execution_id, effect_id)` → World 表现入口；完成后 `notify_visual_completed(execution_id, effect_id)` | 已执行攻击与实际扣血对应的可选模型、镜头及屏幕反馈；本次行动全部表现结束后才放行下一行动 `[SOURCE]` |

### 战斗与数据

Battle 启动参数 external_deck 来自 ExpeditionManager 每次从 ExpeditionPlayerData 取得的最新战斗牌组快照，external_player_data 来自原有场景属性，enemy_id 来自 World 房间事实。后续 RuntimeCard、CombatAction、Timeline 与实体执行链不变，运行时状态不会写回远征或持久容器。`[SOURCE]`

| 方向 | 接口与重要参数 | 当前传递 |
| --- | --- | --- |
| `GameManager → PlayerSaveManager / ExpeditionManager` | get_current_weapon()、initialize_player_data(source) | 临时传递持久来源，ExpeditionPlayerData 显式复制完整武器；不保留 Base 引用 `[SOURCE]` |
| `ExpeditionManager → GameManager` | death_confirmed 信号 | 仅通知死亡确认；应用拥有者决定保存与返回 Base `[SOURCE]` |
| `ExpeditionManager → BattleManager` | `start_battle(external_deck: Array[CardInstance], external_player_data: EntityData, enemy_id: int) -> bool` | 战斗启动输入和成败结果 `[SOURCE]` |
| `BattleManager → EntityManager / CardManager` | `EntityManager.can_initialize(player_data: EntityData, enemy_id: int, tuning = null)` / `initialize(player_data: EntityData, enemy_id: int, tuning = null)`；`CardManager.can_initialize(player_deck: Array[RuntimeCard])` / `initialize(player_deck: Array[RuntimeCard])`（起手按 `initial_hand_size`/`hand_limit` 免费抽取） | 玩家实体输入（含 `CombatTuning` 配置）与运行时牌组 `[SOURCE]` |
| `EnemyAI → EntityManager → BattleManager → Timeline` | `action_planned(action)` → `enemy_action_generated(action)` → `add_action(action)` | `CombatAction` `[SOURCE]` |
| `Timeline → BattleManager → EntityManager → EnemyAI` | 敌方 `action_triggered(action)` 结算及表现完成后，`plan_next_enemy_action(current_time, source_id)` → `plan_next_action(current_time)`；成功排期后确认原行动 | 每名敌人至多一个后续排期行动 `[SOURCE]` |
| `CardLogic → PlayerHandDeck → CardManager → BattleManager` | `card_played_request(runtime_card)` → `card_play_requested(runtime_card)` | 当前手牌的 `RuntimeCard` `[SOURCE]` |
| `BattleManager → Timeline` | `receive_card(runtime_card, source_id, target_id)`、`advance_timeline_to(target_time)` | 卡牌行动或空等目标时间 `[SOURCE]` |
| `Timeline → BattleManager → EntityManager` | `action_triggered(action)` → `execute_action(action)` | 到期 `CombatAction` `[SOURCE]` |
| `BattleManager → Timeline` | 全部表现凭据完成后 `notify_action_finished(action)`；战斗结束调用 `cancel_advancement()` | 使用同一行动引用确认结算与表现完成 `[SOURCE]` |
| `PlayerHandDeck → CardManager → BattleManager` | `card_play_exit_finished(runtime_card)` → `card_play_presentation_completed(runtime_card)` | 已确认出牌的卡牌离场完成或被移除后归还该玩家行动的表现凭据 `[SOURCE]` |
| `Timeline → BattleManager → CardManager / EntityManager` | `time_advanced(delta_time)` → `advance_hand_buffs_time(delta_time)` / `advance_player_resource_regeneration(delta_time)` | 实际流逝的逻辑时间段 `[SOURCE]` |
| `CombatEntity → EntityManager → BattleManager` | `entity_died(entity)`；`visual_requested` → `visual_effect_generated` → `visual_effect_requested` | 阵亡实体与表现请求；BattleManager 发出 `battle_ended(is_player_victory)` `[SOURCE]` |
| `BattleManager → CardManager` | 到期行动中遍历 `action.card_buffs`，调用 `apply_buff_to_all_hand_cards(buff)` | 唯一卡牌 Buff 派发入口；EntityManager 只处理实体效果，不再发出 `card_buff_requested` `[SOURCE]` |
| `BattleManager → CombatHUD` | `display_state(snapshot: Dictionary)` | 从各状态持有者复制显示值，不转交模型或管理器引用 `[SOURCE]` |

### 重要参数

| 参数 | 类型 | 用途 |
| --- | --- | --- |
| `room_data` | `RoomData` | 保持遭遇请求与当前房间的对象身份 |
| `enemy_id` | `int` | 查询 `AllEnemyData` 并初始化敌方实体 |
| `external_deck` | `Array[CardInstance]` | 转换为战斗内 `RuntimeCard` 牌组 |
| `external_player_data` | `EntityData` | 初始化玩家 `CombatEntity` 属性 |
| `transition_id` | `int` | 对应一次接近运镜与 World 模式转换 |
| `action` | `CombatAction` | 在 AI / Card、Timeline、Entity 间传递行动及完成确认 |
| `delta_time` | `int` | 推进手牌 Buff 时间和玩家资源回复 |

## 9. 状态归属摘要

沿接口读取或请求变更状态：`ExpeditionManager` 持有单次远征玩家模型及跨系统启动与结果确认状态；`WorldManager` 持有房间、遭遇和 World 模式；`BattleManager` 持有单场战斗生命周期与结果。玩家表现、时间轴、实体属性、AI 与牌堆各由下表所列节点或对象持有。`[SOURCE]`

| 状态 | 当前持有者 | 证据 |
| --- | --- | --- |
| 战斗启动重入门闩、待确认结果标志 | `ExpeditionManager` | `[SOURCE]` |
| 单次远征独立武器、战斗/备用容器及卡牌 | `ExpeditionManager → ExpeditionPlayerData → WeaponInstance` | 共享静态模板，保留 UID，不持有 Base 可变对象 `[SOURCE]` |
| 地图 `mapdata`、当前房间 `current_room_coords`、遭遇请求 | `WorldManager` | `[SOURCE]` |
| World 模式 `current_state`、准备转换身份 | `WorldManager` | `[SOURCE]` |
| 玩家控制、相机模式、当前接近运镜 ID | `PlayerVisualManager` 及其子节点 | `[SOURCE]` |
| 战斗激活、输入锁、表现就绪、当前行动的表现完成凭据 | `BattleManager` | `[SOURCE]` |
| 逻辑时间、行动队列、待确认行动 | `Timeline` | `[SOURCE]` |
| 玩家与敌人战斗属性 | 各 `CombatEntity.attribute_set` 中的 `Attribute` | `[SOURCE]` |
| 玩家资源回复进度 | `EntityManager` | `[SOURCE]` |
| 敌方行动池、冷却与规划时间 | `EnemyAI` | `[SOURCE]` |
| 抽牌堆、手牌、弃牌堆 | `CardManager` | `[SOURCE]` |
| 单卡战斗 Buff 列表 | `RuntimeCard`；共享可变 Buff 的计时归属仍待明确 | `[SOURCE]`，见第 10 节 |
| 玩家战斗属性配置 / 持久武器双牌组 | ExpeditionManager Inspector / WeaponInstance + PlayerCardSaveModule | 分离属性输入与武器模型；PlayerSaveManager 只协调存取 `[SOURCE]` |
| 远征结果面板显示状态 | `UISystem` | `[SOURCE]` |
| 存档槽、元数据、模块注册表 | `SaveManager` | `[SOURCE]` |

## 10. 依赖方向审计

2026-10-28 复核非 addons 项目的 52 个 `.gd`、22 个 `.tscn`、12 个 `.tres` 及 `project.godot`；检查主要方法、调用、信号、数据构造和保存引用。第 4–9 节记录主要协调器，下表补充叶节点和数据对象。覆盖不等于枚举所有动态 Callable、所有资源内嵌关系或证明不存在循环；`addons/godot-mcp` 只核对项目接入及运行桥端口，不保证插件内部实现正确。

### 叶节点与数据对象的边界

| 脚本 / 实际生命周期 | 责任、状态和依赖 | 调用 / 信号与依赖性质 |
| --- | --- | --- |
| `WorldGenerator.gd`；WorldSystem 子节点 | 从必需 `MapBlueprint` 和 `AllEnemyData` 索引生成 `RoomData`；临时生成过程状态 | `generate()` 返回 rooms/doors；无反向 World 调用或信号 |
| `RoomSet.gd` / `DoorSet.gd`；WorldSystem 子节点 | 持有生成实例索引；依赖房间/门 PackedScene | `build_rooms() -> bool` / `build_doors() -> bool` 向实例下发数据并清理失败批次；DoorSet 监听 `door_opened` 后中继 |
| `BattleRoom.gd`；RoomSet 创建的 BattleRoom.tscn 根 | 持有 RoomData 引用和表现节点；房间事实属于 RoomData | `build_room() -> bool`、`is_assembled`、`clear_enemies()`；发出 `room_data_changed`；墙/地板/天花板必需，敌人引用按是否有敌人判断 |
| `Door.gd`；DoorSet 创建的 Prefab/Door.tscn 根 | 门的开关、附近玩家与 Tween 状态；不持有连接房间 ID | `open_door()` 动画结束后发 `door_opened(self)`；不调用 World |
| `PlayerController.gd`；PlayerVisual/Player | 真实运动、速度、接近运动身份与进度 | 接收 `set_active()` / `start_cinematic_approach()`；必需接近目标和注入的 HeadController；发出运动与接近完成信号 |
| `HeadController.gd`；Player/Head | 俯仰和朝向插值 | 接收 `set_active()` / `smooth_face_world_position()`；父 Node3D 仅用于坐标换算；不调用模式协调器 |
| `CameraBobMount.gd`；Head/CameraBobMount | 相机晃动相位和偏移 | `apply_bob()` 接收运动值；无玩法依赖、信号或权威状态；功能可选 |
| `DebugFreeCamera.gd`；PlayerVisual/DebugFreeCamera | 调试相机输入与速度 | `set_active()` 向下控制；无 World 依赖；功能可选 |
| `CombatEntity.gd`；EntityManager 的两个实体 | ID 与 AttributeSet 引用；实体属性由下级 Attribute 持有 | 必需 AttributeSet；`initialize_from_data()`、`apply_attribute_impact()`、`apply_entity_buff()`；接收 `attribute_updated`，发 `visual_requested` / `entity_died` |
| `EnemyVisual.gd`；BattleRoom 的敌人表现子场景 | 胶囊模型的局部攻击与受击 Tween | 由 WorldManager 根据当前房间调用；效果替换旧 Tween，释放时复位；不读写实体属性 |
| `PlayerDamageFeedback.gd`；PlayerVisual 子节点 | 相机偏移节点与红色屏幕层 | 由 PlayerVisualManager 调用；模式切换、重复事件及退出场景树时复位；不控制玩家移动 |
| `LanternController.gd`；PlayerCamera 下 Lantern 子场景根 | 可选提灯的俯仰弹簧、运动摆动和灯光状态；内部 pivots/light 必需 | `set_head_pitch()`、`update_movement()`、`set_lit() -> bool`；只接受 PlayerVisualManager 下发数据，不持有 Fuel |
| `AttributeSet.gd`；每个实体的子节点 | 属性字典和初始值 | 创建 Attribute；中继 `value_changed` 为 `attribute_updated`；可选公式是注入 Callable，无管理器查找 |
| `Attribute.gd` / `AttributeBuff.gd`；RefCounted，AttributeSet/Attribute 持有 | 属性计算值、缓存和修改器；缓存不是独立游戏事实 | 属性操作及 `value_changed`；Buff 只计算数值；不访问场景树或全局服务 |
| `PlayerHandDeck.gd`；CardSystem 子场景 | 卡牌视图列表、输入锁和布局，牌堆权威在 CardManager | 必需 `card_scene: PackedScene`；创建 CardLogic，调用确认/拒绝动画；中继出牌与弃牌意图 |
| `Card_Logic.gd`；动态 Card.tscn 根 | 战斗绑定 RuntimeCard 并持有显示/动画状态；presentation_only 直接展示 CardInstance 模板 | 必需费用/名称/描述控件、Interaction/Animation；类型控件可选；战斗监听 `stats_updated` 并发出牌/弃牌意图，静态模式不连接战斗输入或播放抽牌动画；不改牌堆或玩家资源 |
| `Card_Interaction.gd` / `Card_Animation.gd`；Card.tscn 子节点 | 输入检测 / Tween 生命周期 | 注入通用 Control 目标；调用控件 API、发交互/动画完成信号；不依赖 CardManager、Timeline 或 BattleManager |
| `RuntimeCard.gd` / `CardBuff.gd`；RefCounted，CardManager 牌堆持有 | 战斗卡牌数据与 Buff 列表 / 可变时间次数 | 模板由构造参数注入；`create_action()` 生成 CombatAction；`stats_updated` 通知单卡视图；共享 Buff 风险见下表 |
| `WeaponInstance.gd` / `CardContainer.gd` / `CardInstance.gd`；RefCounted，按武器→容器→卡牌持有 | 具体武器身份 / 有序双牌组 / 卡牌身份与修改器 | 模板显式注入，数据对象不访问 Autoload；clone 显式独立复制可变数据；转移移动原对象并保留 UID |
| `ExpeditionPlayerData.gd`；RefCounted，由 ExpeditionManager 创建 | 单次远征独立武器及双牌组快照入口 | 接收来源后复制，不持有持久来源，不访问 Autoload 或保存，另拥有瞬态 ExpeditionWallet，不执行结算 |
| `EntityData.gd` / `CombatAction.gd`；RefCounted，由 ExpeditionManager / Card或AI 创建 | 启动属性输入 / 一次行动载荷 | 调用者传入数据；无节点、反向管理器引用或信号；由相应消费方解释 |
| `MapBlueprint.gd` / `RoomData.gd`；Resource，默认配置 / mapdata 持有 | 生成配置 / 房间与敌人事实 | 由 WorldGenerator 创建房间数据，World/BattleRoom 操作；不主动找管理器 |
| `R_carddata.gd` / `R_EnemyData.gd` / `R_EnemyAction.gd`；Resource，目录索引持有 | 卡牌模板 / 敌人模板 / 行动配置 | 由 PlayerSaveManager、EntityManager、EnemyAI 向下读取；CardData.play 的旧效果执行路径未接入现行 Battle |
| `SaveModule.gd`；RefCounted，SaveManager 注册表持有 | 通用序列化接口，无玩法事实 | `get_save_data()` / `load_save_data()` / `clear_data()` 由 SaveManager 调用；不要求具体玩法监听者 |
| `BattleSaveModule.gd`；SaveModule 子类，当前未挂载 | 旧战前快照缓存，非现行状态持有者 | 反向调用注入的 save_manager 注册/保存，读取 AllEnemyData；与 Battle 可选 Node 槽接口不兼容，保留为遗留问题 |
| `R_cardeffect.gd`、`E_cost.gd`、`E_Priority.gd`、`E_AddPoison.gd`；Resource 旧效果路径 | 旧卡牌直接修改 source/target | 依赖调用者提供旧字段/方法，现行 RuntimeCard 不调用；迁移范围待单独处理 |
| `PlayerSaveManager.gd` / `PlayerCardSaveModule.gd`；Autoload / RefCounted | 玩家数据的存取协调 / 拥有的武器列表、当前武器 UID、最小恢复标记 | 新游戏选择归 GameManager 配置；模块接收模板并序列化武器模型，不访问场景或反向调用拥有者 |

### 旧审计问题的当前状态

- 当前 HUD 无玩法系统导出引用，由 BattleManager 下发值快照；手牌输入锁经 CardManager 下发。`[SOURCE]`
- CardInstance 构造/恢复要求显式模板，不再隐式读取 AllCardData。`[SOURCE]`
- 当前只有 BattleManager 派发 `action.card_buffs`，EntityManager 无重复派发信号；共享可变状态问题仍存在，见下表。此项本轮为源码复核，未重跑旧重复结算探针。`[SOURCE]`
- World 通知与 resolve 分开，无消费者时不登记 pending；Battle 与地图装配关键入口检查布尔结果，World 失败时清理地图。PlayerVisual 正式模式校验必需引用，可选功能具有局部降级路径。`[SOURCE]`
- BattleSaveModule 的 EntityData 字段/构造方式已对齐；保留真实的未挂载、类型、方法和转换缺口，见第 7 节。`[SOURCE]`

### 保留的合理例外

- EntityManager 注入同级 EnemyAI 是明确装配的下级规划器关系，不因 SceneTree 同级而构成反向依赖；PlayerController 接收 HeadController 也是局部运动组合。
- Timeline 的 `action_triggered` 有明确必需消费者 BattleManager，后者以同一行动调用 `notify_action_finished()`；这是现有具备取消出口的完成协议。Timeline 不读取信号监听者的返回值。
- PlayerSaveManager、WorldGenerator、WorldManager、ExpeditionManager 和 EntityManager 对静态目录的访问是显式低层依赖；数据模型通过参数取得模板，目录不反向访问使用者。
- CardLogic 观察一张 RuntimeCard、通用交互/动画组件操作注入的 Control，以及 Attribute 的计算缓存均有局部责任边界，不能仅凭对象引用判为循环。

### 未修复项与验证边界

| 优先级 / 分类 | 证据与影响 | 后续边界 |
| --- | --- | --- |
| 高 / 确认：共享可变 CardBuff 归属 | `apply_buff_to_all_hand_cards()` 将同一实例加入多张牌，之后各 RuntimeCard 分别修改其 time_left/count_left；当前模板未产生该载荷，属于扩展入口的确认风险，非本轮默认牌组故障复现 | 需先明确每牌独立效果还是整手共享效果；前者逐牌创建状态，后者由一个拥有者推进共享计数。GAME_DESIGN 的 Buff 时机仍待设计，本次不猜测 |
| 历史项（R02 已消解双资源部分）/ 卡牌内容消费边界 | 早期 `mana_cost` 计算后仍扣 `stamina` 的双资源费用错位已由 R02 统一 AP 消除（`action_cost`/`RuntimeCard.get_resource_cost`/`EntityManager` 统一 AP 支付，`E_cost` 也同步改 AP）；但 CSV 效果白名单仍只启用 `next_attack_damage`，尚未表达全部未来卡牌描述 | 新机制与可组合效果留待已规划的 R04 等后续获批批次实施，本批不扩大范围 |
| 高 / 确认：跨战斗实体状态缺失 | 远征独立牌组跨遭遇复用；HP 等 EntityData 仍按场景配置每场创建，无结算写回 | 后续另行定义属性继承；武器副本不补充实体状态或结算规则 |
| 中 / 确认：遗留存档反向调用及接口错位 | BattleSaveModule 反向调用存档协调器，且是 RefCounted，无法直接赋给 Battle 的可选 Node 槽，也无 save_initial_state | 当前未挂载；需在存档接入任务中决定注册/快照的上级拥有者，不把旧模块当可用方案 |
| 中 / 确认：输入校验和失败处置不完整 | 重复模板 ID 直接覆盖；AI 不校验权重/action_id 唯一性，补排失败仅报错并继续；ExpeditionManager/结果 UI 必需引用仍主要用 assert | 新内容先做 ID/行动池/引用校验；独立任务补关键失败策略，本轮未运行故障注入或 Release 验证 |
| 低 / 未启用旧效果路径 | `E_cost` 旧效果脚本已同步改为 `action_cost` 与统一 AP 语义，但仍未加入 CSV 效果白名单，现行七张过渡牌不引用它 | 不影响正式 Battle 路径；后续启用新效果类型前按对应批次审批与测试 |
| 低 / 确认：失效场景 | `ExpeditionSystem/WorldSystem/DebugFreeCamera.tscn` 引用缺失脚本，未被活动远征引用；两个 `.tmp` 为旧接线 | 不作为新内容入口；独立清理任务处理，不以加载器成功掩盖该路径 |
| 待验证：房间缓存与实体复用 | BattleRoom 缓存 enemy_id；World 只更新 current_room_coords，未同步 inside/entry；EntityManager 逐键注册敌人属性，没有清空上场独有属性的入口 | 静态可见同步/重置缺口；新房间事件和不同属性敌人连续战斗需针对性运行验证，不宣称当前已复现玩家错误 |
| 已处理本次依赖：玩家存档 I/O | bool 操作结果、打开/根结构校验、模块恢复失败回滚和临时文件提交已接入 | 隔离检查覆盖缺模板、保存失败和标记回滚；未覆盖所有操作系统 I/O 故障或旧 BattleSaveModule |
| 待验证：公式依赖和替换表现 | AttributeSet 允许相互依赖 Callable，当前无绑定调用方；已登记效果若漏回调没有超时兜底 | 不把潜在公式循环或未制作表现视为已复现缺陷；新增效果验证完成/取消/释放 |

实现与设计仍有差距：当前一个敌人实体与一个 EnemyAI，不能把多个独立 AI 的状态隔离等同于完整多敌人 Battle。第 6 节已核对单敌人的装配、目标别名、补排与 HUD 首敌显示约束，本轮未运行多 AI 或多敌人测试。

## 11. 内容生产就绪评估

结论：当前结构能支持“明确需求 → 小范围实现 → 窄范围验证 → 人工审阅”的原型增量迭代；已有数值内容、HUD 和反馈替换路径可定位。但尚不能把完整远征成长、新 Buff/技能、多敌人或试玩版全功能视为现成内容生产管线。Web GPT 应从下表与 CODEMAP 选路，任务中明确数据字段、影响边界、待决项和验收证据，Codex 再核对所涉真实文件；不必每次重建全仓依赖图。

就绪等级仅适用于表内的扩展范围：`Ready` 表示已有实现/契约与足够证据支持该扩展；`Ready with constraints` 表示可以扩展但必须遵守已列限制；`Not ready` 表示确认缺口阻碍该范围；`Not verified` 表示证据不足，不等于确认缺陷。

| 内容 / 关注点 | 已核实实现路径 | 就绪等级 | 证据与实际限制 | 建议下一步 |
| --- | --- | --- | --- | --- |
| 普通伤害卡数值与文本 | CardData → AllCardData → WeaponInstance.combat_deck → RuntimeCard → CombatAction | Ready with constraints | testweapon 3001 的 20 张战斗牌已验证进入开门 Battle；旧 effects 不执行 | 内容由用户配置，单卡验证实际伤害/扣费/时间 |
| 新卡牌机制、计次/持续 Buff | CombatAction.card_buffs → BattleManager → CardManager → RuntimeCard | Not ready | API 存在，但无模板载荷转换，共享可变 Buff 与 confirm 前后消耗语义未定 | 先确认 Buff 归属/时机与资源分类，再实现一个机制切片 |
| 单敌人类型、攻击数值与冷却 | EnemyData / EnemyAction → EntityManager / EnemyAI → Timeline | Ready with constraints | 两个模板加载；现有敌人首次攻击/冷却补排已运行；attack/shield 分支有限，权重和 ID 需人工校验 | 新模板先验证属性、行动池、地图等级可选性与连续战斗复用 |
| 特殊敌方 skill / 多敌人 Battle | EnemyAI.skill；BattleSystem 单敌人装配 | Not ready | skill 为 pass；固定目标、实体和 HUD 首敌约束，枚举 API 不能弥补装配缺口 | 各自单独定义范围，不能仅新增 .tres 或复制 AI 节点 |
| 地图参数、现有房间外观 | MapBlueprint → WorldGenerator → RoomSet / DoorSet → BattleRoom / Prefab | Ready with constraints | 默认地图已生成并装配；一套房间结构、固定网格；Boss 需要 level 2 模板 | 参数任务先检查敌人等级供给；外观任务保留根类型/挂载点/锚点 |
| 设施房、任务/奖励与独立遭遇规则 | RoomData 当前仅 INITIAL/NORMAL 和单 enemy_id | Not ready | 没有相关创建/消费链；开门推算也不等于入口 checkpoint | 按已确认设计逐项定义房间事件与状态契约，不预造管理层 |
| 替换敌人/玩家战斗反馈 | Battle 事件 → ExpeditionManager → World → EnemyVisual / PlayerDamageFeedback | Ready with constraints | 游戏事实与表现分离，模型/pivots/覆盖层可编辑；本轮未运行 Tween 视觉/取消验收，必须归还完成凭据 | 保持布尔启动结果与完成/取消回报；验收不改逻辑时间和伤害 |
| HUD、卡牌视觉与局部布局 | BattleManager._refresh_hud() → CombatHUD.display_state()；Card.tscn / Animation | Ready with constraints | 引用与初始化通过；HUD 不查询玩法系统，手牌只观察单卡；首敌显示、字段契约与卡牌离场凭据有约束 | 布局先改所属场景；新显示字段由协调器提供，补目标分辨率与交互验收 |
| 提灯模型/光照的 Inspector 调整 | PlayerVisual → LanternController → gravity/motion pivots / model scene | Ready with constraints | 独立场景和导出参数、引用可解析；没有 Fuel owner，俯仰/移动观感未在本轮验证 | 保留表现职责，替换后人工检查低头和移动 |
| 武器双牌组与最小基地循环 | WeaponInstance → PlayerSaveManager → GameManager → ExpeditionManager；Base 设施 E 确认进入，探索 L / 死亡确认返回 | Ready with constraints | 有武器/开门与 L 返回的既有集中逻辑记录；Base 操控问题用户已手动解决，两个设施与双牌组编辑已有集中逻辑检查，武器获取/切换仍未实现，HP/Fuel 写回未实现 | 确认下一内容/交互切片，并单独安排完整游玩与表现验收 |
| 完整 checkpoint / 远征存档 | 当前只保存玩家容器和 active 标记；BattleSaveModule 遗留 | Not ready | 不保存房间、地图、实体或战斗；中断只生成新远征 | 本切片之外继续暂缓，不把活动标记当作 Room Entry checkpoint |
| 导出包资源发现与发布运行 | 目录加载器 → 导出资源 remap | Not verified | 本轮仅本地编辑器二进制 headless；无导出构建或包内扫描证据 | 发布相关任务再验证，不能从本地加载成功推导 |
| 当前玩家战斗参数调整 | ExpeditionManager Inspector → EntityData → start_battle | Ready with constraints | 保留原有场景参数；本次未重新验收完整战斗，实体属性仍每场构造 | 不与持久卡牌容器或尚未实现的 HP 继承混淆 |

从八项架构维度看：

| 维度 | 当前判断 |
| --- | --- |
| 所有权与模块边界 | World/Battle/Card/Entity/Timeline 与玩家容器权威已区分；应用流程统一由 GameManager 协调，实体状态写回仍有缺口 |
| 数据驱动 | 基础卡牌、敌人行动、地图概率可配置；新效果转换、房型行为、资源路由仍需代码任务 |
| 局部扩展成本 | 现有数值/视觉通常局部修改；新机制需沿 producer → CombatAction → consumer 核对，不能假设 effects 是扩展接口 |
| 权威状态与表现分离 | HUD 快照、卡牌意图信号、战斗表现凭据已有明确入口；完成协议仍须由替换组件遵守 |
| 场景/资源可编辑与可替换 | HUD、卡牌、敌人表现、提灯独立可编辑；Timeline/AI 等内联逻辑节点无需为形式拆场景 |
| 可发现性与公共契约 | CODEMAP 提供任务最小起点，第 5–8 节提供参数/结果/信号；动态字典字段仍需在生产者和消费者两端检查 |
| 窄范围验证 | CLI、资源加载和临时探针可用；没有可直接重跑全部旧审计场景的受版本管理测试套件，视觉/交互仍需单独验收 |
| 当前成熟度与未来需求 | 原型闭环部件可继续迭代；基地、跨战斗成长、设施/任务与 checkpoint 缺口明确，不等于试玩版完成 |

优先级按内容任务决定：批量新机制卡前先处理资源语义/效果载荷与 Buff 设计；远征成长前先处理实体属性写回。玩家容器存档已按本次明确任务接通，其他 checkpoint 扩展继续暂缓。未决项保留 Buff 归属/时机、资源类型、并列排序、modifiers 转换及高级伤害/Shield 规则；身份持久化不替代这些设计。

## 12. 阶段收尾与验证记录

### 独立远征玩家数据验证（2026-10-30）

经 `tools/godot_cli.ps1 --headless --path . --script .ai/tmp/expedition_player_probe.gd --quit-after 8000` 获得 `EXPEDITION_PLAYER_RESULT checks=288 failures=0 saves=9`。覆盖完整字段、对象身份、UID/模板引用/顺序/双容量、嵌套 modifiers 和两方向隔离；两次 World 遭遇启动真实 Battle，第二场读取远征最新增删结果，缺模板跳过及 runtime 转换保持原语义。并检查 Base 编辑回调与既有保存、死亡确认/L 返回只保存持久武器、撤离拒绝不保存、中断恢复新副本、直接入口成功/保存失败、无效输入与场景退出释放。9 次保存尝试包含测试置标记及两次故障注入；复制、远征编辑与战斗自身未新增保存。

静态边界比对确认 SaveManager、PlayerCardSaveModule、Base 编辑脚本、BattleManager 及死亡/撤离/保存转换方法未改；GameManager 仅改副本交接和直接入口失败清理。探针与独立测试槽已删除，日志留于 `.ai/runtime/expedition_player_probe.log`；测试进程退出，MCP 查询超时产生的额外 Editor 也已定向清理，用户 Editor PID 20072 保留，9877 释放，9876 仍归用户 Editor。日志包含预期无效数据/保存失败/撤离阻塞诊断和系统证书错误，无脚本错误。未验收人工拖拽、完整战斗伤害致死、走门与镜头动画、视觉或导出；不宣称成功撤离结算、死亡资产损失或远征副本持久化已实现。

路径迁移说明（2026-10-29）：历史记录中 `.codex_runtime/` 下的数据已原样迁至 `.ai/runtime/`，相对子路径保持不变；下文保留执行当时的路径、日期、PID 和结果。当前工具入口与过程文件位置见 `Docs/CODEMAP.md` 的 Development tooling 和 `.ai/README.md`；本次目录整理不重新验证历史玩法结果。

### 基地设施与双牌组编辑验证（2026-10-28）

经 tools/godot_cli.ps1 的同一个临时 headless 探针获得 FACILITY_CHECKS=55 FAILURES=0。覆盖实际 Area3D 与玩家重叠/最近目标、E 范围限制、确认/取消、模态控制锁定/恢复、双容器显示、原生滚动配置、右键/拖放回调双向转移、20 张容量拒绝、旧会话拒绝、缺模板/空数据、关闭重开不重置、不增加编辑保存、确认保存失败留在 Base/重试、空战斗牌组入征和原有 L 返回。

原设施几何参数、材质及设施/玩家/灯光变换与接入前用户保存快照一致。只使用 wrapper 隔离临时槽，未覆盖用户存档；日志含预期保存失败注入和系统证书读取错误。拖放通过回调逻辑检查，未声称真实鼠标拖拽、布局或手感验收；无截图、多分辨率、完整遭遇、导出或其他回归。临时探针/快照在任务末清理，日志留于忽略目录 .codex_runtime/facility_probe.log。

### 前一阶段文档收尾（历史，2026-10-28）

当时只同步 README、CODEMAP、ARCHITECTURE、GAME_DESIGN，按当时源码、保存场景和工作树状态核对既有实现。未运行 Godot、未重跑以下逻辑探针、未检查画面或导出；本次文档一致性检查不能替代运行验证。没有启动测试进程、操作用户 Editor 或读写玩家存档。

| 既有记录 | 实际覆盖与边界 |
| --- | --- |
| weapon_deck_probe.log：WEAPON_DECK_CHECKS=72 FAILURES=0 | 当时的武器 3001、两组起始引用、独立卡牌 UID、有序容器/迁移、P 交接、开门到 Battle、空牌组及缺失内容路径；包含隔离存档检查，不是完整战斗回归 |
| base_return_probe.log：BASE_RETURN_CHECKS=31 FAILURES=0 | 当时的主菜单入口、共享玩家配置、L 状态限制/重复输入、保存失败保留远征、主动返回、死亡返回与中断恢复；死亡返回通过现有确认信号触发，不是完整战斗死亡验收 |

上述日志仍位于忽略目录 `.codex_runtime/`，本次只读取其最终结果，临时探针已经删除，不能把历史计数当作当前可重跑的版本化测试套件。日志含预期失败注入及系统证书库读取错误，不代表 stderr 全空；早先进程清理记录不代表当前 Editor PID。

Base 操控问题由用户确认已手动解决。当前保存的 Base 仍复用 PlayerVisual 子场景，本次不重新归因、不记录未经核实的修复细节，也不把这项用户确认扩展为完整视觉/碰撞/游玩验收。

该收尾时点的后续工作（两个测试设施与双牌组编辑现已接通）：其他基地设施、武器获取/存放/切换交互、更多作者内容、跨战斗属性写回、完整地图/战斗 checkpoint；完整游玩与导出仍需单独验证。GAME_DESIGN 的完整试玩版仍以界面式基地为目标，当前可移动 3D Base 是本阶段原型；两者不应混写为已经一致。死亡资产损失和完整 checkpoint 仍是后续目标，本阶段无新增损失规则。

### 早期导航审计（历史快照）

以下保留历史证据与限制。旧记录中的 provider、示例武器 ID 1、未配置武器、独立 warehouse 和“缺模板拒绝恢复”均已被第 4/7 节的当前武器双牌组契约取代，不能作为当前初始化、存档格式或导航依据。

早期记录日期：2026-10-28；当时只修改 ARCHITECTURE 与 CODEMAP。以下为当时执行的检查，并非本次收尾重新执行的验证。

- 静态清单：52 个项目 `.gd`、22 个 `.tscn`、12 个 `.tres`（不含 addons/cache）。检查保存层级、脚本挂载、主要导出引用/信号连接代码与内容生产链；扫描场景/资源显式 `res://` 外部引用，仅发现旧 `WorldSystem/DebugFreeCamera.tscn` 的缺失脚本。两个 `.tmp` 单独作为遗留材料查看，不算有效场景。
- CLI：经 `tools/godot_cli.ps1 --version` 确认为 `4.7.2.stable.official.ed1daf0bf`。临时 SceneTree 探针存于仓库外，通过同一 wrapper 的 `--headless --path . --script <absolute_probe.gd>` 执行；52 个脚本加载并通过 `can_instantiate()`，21 个可用场景加载并实例化、12 个资源加载，64 处保存 NodePath 可解析，断言失败 0。旧 DebugFreeCamera 场景显式跳过，未声称全仓场景无错误。场景保存连接数为 0，主要信号由脚本动态连接，不能把此计数解释为无事件通信。
- 有限运行：真实远征场景入树后生成/装配默认地图并进入 EXPLORE；Battle 初始未激活且锁定；provider 和 Battle 必需引用校验通过。直接调用 start_battle 与表现门闩（未经过走门/运镜），以现有 1001 敌人三次空等推进至 T=30，玩家 HP 100→90，后续敌人排期 T=120；随后取消 Timeline 并释放场景。覆盖首轮攻击与一次补排，不覆盖完整胜负。
- 环境输出：存在 `Failed to read the root certificate store`；冷却池为空时出现已有的“下一次从 T=90 规划”恢复警告；应用断言失败 0、最终 probe 与 wrapper 退出码 0。不能据此声称 stderr 全空。首轮探针因提前静态引用业务类型，在 Autoload 注册前编译失败；移除探针里的提前类型引用后复跑，未修改业务源码。
- 进程：最终 Godot 测试 PID `7212`、wrapper PID `36644` 已退出；此前探针 PID `7884/7680` 及其 wrapper 也已退出。进程检查仅留下原有用户 Editor PID `26364`；`netstat` 未见测试后的 9876/9877 TCP 监听，测试运行桥 9877 已释放。未终止用户进程。
- 文档验证：核对真实文件路径、主要方法/信号名、Markdown 内部链接及差异范围，并执行 `git diff --check`；未将静态检查当作完整 Runtime 验证。

未执行：Editor MCP/Runtime MCP 现场检查、窗口渲染/截图/人工交互、完整走门与运镜、胜利清敌/失败重开回归、多 AI/多敌人场景、完整 Buff 组合、不同敌人连续战斗属性残留验证、存档 I/O/恢复、Release/导出包验证。wrapper 隔离自动化 user/temp 数据，探针没有创建、加载或覆盖存档槽。临时探针与日志不加入玩法源码或受版本管理的测试入口。

### 早期主菜单、卡牌身份与武器元数据（历史快照，2026-10-28）

本任务修改 MainMenu、CardInstance、RuntimeCard、BattleManager 并新增 WeaponData / 示例资源，保留任务开始前已暂存的 Base、素材移动和文档改动。以下证据独立于上方导航审计：

- 经 `tools/godot_cli.ps1` 运行临时 SceneTree 探针，headless 和窗口运行均获得应用断言失败 0、最终标记和退出码 0。窗口最终使用项目原有 Vulkan / Forward+，另做过 Compatibility 检查；未修改 renderer 配置。
- 同模板 4096 个实例 UID 均为 64 位十六进制且无重复；现有旧格式 UID、CardInstance / RuntimeCard JSON 往返、缺失/空/空白/null/非字符串 UID 的替代、修改器字典深拷贝、两参数 RuntimeCard 和旧字典兼容通过。Runtime 基础消耗、时间、优先级、伤害行动及现有 Buff 运算保持测试值。
- 实际 Expedition 场景入树、地图装配进入 EXPLORE，provider 配置通过。直接调用 Battle.start_battle，15 张牌的来源 UID 全部与输入匹配，6 张起手牌与首轮敌人排期完成；不等于完整走门、运镜或完整遭遇回归。
- 按 project.godot 原主场景引用加载菜单，两个按钮名称/中文标签与单次保存连接通过；1920×1080、1280×720、640×360 下按钮矩形均位于菜单内。最终窗口探针注入鼠标按下/释放，进入精确 `res://BaseSystem/Base.tscn` 并确认 Field；重新加载菜单后聚焦 Quit 并注入 Enter，正常退出。1280×720 截图已检查中文字体与居中布局。场景加载失败分支仅源码检查，未破坏真实 Base 资源来注入失败。
- 示例资源加载为 `WeaponData`，ID 1、名称、描述有效。无 registry，因此没有 ID 查询/重复 ID 行为；此任务不定义武器牌组格式或全局访问。
- stderr 仍有 `Failed to read the root certificate store`，旧数据替代 UID 的警告是预期输出；不声称日志全空。首轮探针的 JSON 数字类型比较和错误敌人测试 ID，以及后续鼠标注入坐标空间问题均已在临时探针中修正；最终应用断言失败 0。
- 最终窗口 Godot PID `41756`、wrapper PID `31660` 已退出；此前任务启动的验证进程亦已退出。9876/9877 无 TCP 监听，用户 Editor PID `21680` 保留。未操作用户存档，临时探针运行后移除；日志和截图留在忽略的 `.codex_runtime/task_menu_identity/`。

未验收：完整战斗胜负、跨战斗状态、Base 内交互与可见场景内容、Base-to-Expedition、存档恢复、导出包。CardInstance.modifiers 的 runtime 语义及 Weapon = Deck 的具体字段仍待设计。

### 早期玩家卡牌容器与远征中断恢复（历史快照，2026-10-28）

本轮只运行同一个临时 headless 聚焦检查：经 tools/godot_cli.ps1 执行，初次因新类尚未进入全局类缓存而编译失败；恢复构造改为显式加载自身脚本后重跑，最终 PLAYER_CONTAINER_FOCUSED_FAILURES=0，退出码 0。未另外运行视觉、完整遭遇、导出或其他回归套件。

检查涵盖未配置武器时的空容器与成功空交接、使用现有卡牌模板的临时实例转移、两个容器的顺序/UID 磁盘往返、缺模板拒绝恢复、非空来源缺牌拒绝交接、保存失败阻止场景切换、切换失败持久化回滚恢复标记、正常 Start 到 Base、活动标记恢复后直接实例化新 Expedition（无 Base 中转）、已有失败确认信号保存后返回 Base。RuntimeCard 的来源 UID 与持久卡牌隔离也经过检查。死亡由结果状态和现有按钮信号模拟，未声称真实战斗死亡或完整走门链路已验收。

数据只写入 wrapper 隔离环境中的 codex_player_cards_probe_<PID> 与对应 _invalid 临时槽，已清理；未操作真实玩家槽。新武器定义和初始牌组均未配置，因此“真实武器初始化出的牌组”及“已配置空武器”的内容路径未运行验证；只对代码进行了检查。无截图或视觉验收。

最终测试 PID 44860 退出，首轮 PID 44400 超时退出也已确认；用户 Editor PID 21680 保留，9876/9877 无监听。日志包含预期的失败注入诊断及系统证书读取错误，不声称 stderr 全空。CardData、WeaponData、现有卡牌/武器资源、RuntimeCard、BattleManager、BattleSaveModule 与原 MainMenu.tscn 修改按任务开始时的 SHA-256 核对未变。临时探针随后移除，日志保留在忽略的 .codex_runtime/task_player_containers/。
