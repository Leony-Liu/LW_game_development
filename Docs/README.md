# LW_game_development


# 项目概览

本文档是项目的快速入口，面向：

- 开发者；
- Web GPT；
- Desktop Codex；
- 其他参与项目开发的 AI 或人员。

它用于快速恢复项目上下文，包括：

- 项目是什么；
- 当前开发环境；
- 当前开发阶段；
- 当前主要目标；
- 当前阻塞问题；
- 下一步开发方向；
- 人与 AI 如何协作推进项目。

本文档描述的是**当前项目状态摘要**。

当需要确认实际实现时，应以：

- 真实工作区文件；
- Godot Editor 状态；
- Runtime 行为；

作为最终事实来源。


# AI 协作入口规则

本项目所有 AI 协作必须首先遵守：

```
/AGENTS.md
```

`AGENTS.md` 是本项目 AI 工作规则的最高优先级文件。

它定义：

- AI 如何理解项目；
- AI 如何读取文档；
- AI 如何修改代码；
- AI 如何验证结果；
- AI 如何与开发者协作。

其他项目文档用于提供领域信息，但不能覆盖 `AGENTS.md` 中定义的 AI 工作规则。

文档职责关系：

```
AGENTS.md
    ↓
AI 工作规则（最高优先级）

README.md
    ↓
当前项目状态

GAME_DESIGN.md
    ↓
游戏应该是什么

ARCHITECTURE.md
    ↓
系统如何组织

CODEMAP.md
    ↓
代码在哪里

真实工作区
    ↓
最终实现事实
```

README 不替代：

- `/AGENTS.md`
- `Docs/GAME_DESIGN.md`
- `Docs/ARCHITECTURE.md`
- `Docs/CODEMAP.md`


# 文档体系

本项目使用多个文档维护不同类型的信息。

| 文件 | 作用 |
| --- | --- |
| `/AGENTS.md` | AI 协作规则、工作流程、修改原则、验证要求 |
| `Docs/README.md` | 项目状态、当前阶段、开发方向、协作流程 |
| `Docs/CODE_STANDARDS.md` | 代码架构与实现规范 |
| `Docs/SYSTEM_REGISTRY.md` | 项目负责人已批准的 System / Subsystem 分类与实现状态 |
| `Docs/GAME_DESIGN.md` | 游戏设计目标、玩法规则、玩家体验 |
| `Docs/ARCHITECTURE.md` | 系统关系、职责边界、接口、数据流 |
| `Docs/CODEMAP.md` | AI 实现阶段的代码导航和文件定位 |

Codex 专用过程文件集中在 `.ai/`，归属与放置规则见 [`.ai/README.md`](../.ai/README.md)；规范文档仍按上表维护。


---

# AI 协作工作流

本项目采用：

```
需求讨论与规划

        ↓

生成实现任务

        ↓

Codex 执行

        ↓

验证与反馈
```

的双阶段 AI 协作模式。


目标：

当开启新的 Web GPT 对话、新模型会话，或者新的 Desktop Codex 工作环境时，只需要提供项目文档和当前任务，即可快速恢复一致的项目理解，并继续产生符合项目方向的实现。


---

# 第一阶段：需求讨论与任务规划


## 使用对象

- Web GPT；
- 其他推理模型；
- 开发者与 AI 的讨论过程。


## 目标

这一阶段不是修改代码，而是：

- 理解需求；
- 明确目标；
- 分析影响范围；
- 确认实现方案；
- 生成明确的 Codex 任务。


## 文档使用方式


### README

用于了解：

- 当前项目是什么；
- 当前开发阶段；
- 当前目标；
- 当前阻塞问题；
- 下一步方向。


### GAME_DESIGN

用于确认：

- 游戏应该如何工作；
- 玩家体验目标；
- 已确定设计；
- 未确定设计。


### ARCHITECTURE

用于确认：

- 系统之间的关系；
- 已存在职责边界；
- 数据流；
- 实现限制。


### CODEMAP

用于辅助确认：

- 可能涉及的代码区域；
- 当前实现入口；
- 相关文件位置。


## Web GPT 输出规范

Web GPT 负责：

- 分析需求；
- 讨论设计；
- 判断影响范围；
- 制定实现方案；
- 生成 Desktop Codex 执行任务。


最终提供给 Desktop Codex 的任务说明必须使用英文。


Codex 任务说明应包含：

- Goal；
- Expected behavior；
- Scope of change；
- Possible affected files；
- Implementation constraints；
- Validation requirements。


中文用于需求讨论。

英文用于 Codex 最终执行指令。


---

# 第二阶段：Codex 实现与验证


## 使用对象

- Desktop Codex


## 目标

根据明确任务，在真实项目环境中完成：

- 文件定位；
- 代码修改；
- 场景调整；
- 验证测试；
- 结果反馈。


## Codex 工作流程


```
读取任务说明

        ↓

读取 /AGENTS.md

        ↓

README
确认当前项目状态

        ↓

CODE_STANDARDS
核对代码架构规则

        ↓

SYSTEM_REGISTRY
边界任务核对已批准分类

        ↓

CODEMAP
定位实现文件

        ↓

检查真实源码 / Scene / Resource

        ↓

必要时阅读 ARCHITECTURE

        ↓

必要时阅读 GAME_DESIGN

        ↓

进行最小范围修改

        ↓

验证结果

        ↓

反馈实际情况
```


Codex 不应跳过 `/AGENTS.md` 直接修改项目。


CODEMAP 是实现阶段的主要导航入口。

文档用于提供上下文。

真实工作区、Godot Editor 和 Runtime 状态是最终实现事实。


---

# 协作原则


## 用户负责

用户负责：

- 最终设计决策；
- 未确定需求确认；
- 项目方向控制；
- 实现结果验收。


AI 不应该替代用户决定：

- 未设计玩法；
- 未确认规则；
- 未确认架构变化。


## AI 负责

AI 负责：

- 理解已有信息；
- 发现不确定点；
- 提供实现方案；
- 执行明确任务；
- 验证实际结果。


目标不是替代开发者，而是让人和 AI 可以基于相同项目理解持续协作。


---

# 项目概况

`LW_game_development` 是一个以：

- 第一人称程序生成远征；
- 逻辑时间轴卡牌战斗；
- "武器即牌组"构筑；

为核心方向的游戏项目。


---

# 当前开发阶段

本阶段玩法交付优先级见下文“试玩版前的开发版本 · 个人测试目标”。架构迁移进度与玩法测试目标分开记录。

架构工作已进入 **Phase R2：System Boundary Normalization**，采用适度规范化，优先处理经确认的跨系统耦合。`Docs/CODE_STANDARDS.md` v1.0 已由项目负责人于 2026-11-03 正式接受；`Docs/SYSTEM_REGISTRY.md` 的既有 System / Subsystem 分类保持批准状态。本轮 R2.0 建立迁移前验证基线，证据见 `.ai/runtime/r2_0_baseline_2026-11-03.md`；下一项计划实施任务为 R2.1 `PlayerLoadoutSystem` 边界。此阶段状态不改变下述既有玩法实现进度，也不表示架构迁移已完成。

当前阶段已接通 **武器双牌组、玩家数据持久化及 Base ↔ Expedition 的最小应用流程**，可作为后续内容与整备交互开发的基础；不代表完整试玩版或完整远征成长循环完成。

当前已接通 WeaponInstance 拥有的战斗/备用双牌组、最小保存和应用级场景流程。主菜单正常进入 Base；Base 复用完整 PlayerVisual 控制、碰撞和相机，接近 Facility/testentrance 按 E 打开确认，确认后通过 GameManager.start_expedition() 保存并进入远征。中断恢复武器与双牌组并直接生成新远征；死亡确认保存并清标记后返回 Base，胜利继续探索。Facility/testcardeditor 的 E 交互可打开同一武器的双牌组编辑窗口；P 没有活动启动处理器，InputMap 中的 start_expedition 遗留声明保持原样。

Base 与远征探索阶段现可按 Tab 只读查看实战牌组，Tab / Esc / 关闭按钮结束；复用同一 WeaponDeckEditor 场景及卡面，保留原 E 编辑流程。远征只在无遭遇、战斗启动、结果、终局或场景切换冲突的 EXPLORE 打开；自动关闭不恢复过时探索控制，不新增保存操作。2026-10-30 经 tools/godot_cli.ps1 的隔离 headless 探针取得 `COMBAT_VIEW_RESULT checks=94 failures=0 saves=0`，覆盖真实按键注入、卡片上滚轮、E 入口、转移回调/容量、关闭重开和真实遭遇启动。人工拖拽手感、编辑器实际画面、多分辨率与完整战斗胜负未验收；日志中的系统证书读取错误不属于此功能，缺模板与拒绝遭遇警告来自故障用例。

远征探索阶段的 L 返回仅保留在 OS.is_debug_build() 的开发环境：保存武器与双牌组、清除中断标记后返回 Base，不执行撤离收益结算；发布版不能用它绕过撤离。战斗、准备、待确认结果、撤离中和场景转换均拒绝。初始房已增加真实 E 撤离设施入口，但资源仓库、随身资源、转换数据与长期结算存档尚缺，当前会明确拒绝并保留远征，完整成功撤离仍未接通。死亡返回沿既有保存路径保持原样。Base 与 Expedition 复用 PlayerVisual；此前 Base 操控问题已由用户手动解决，画面和手感仍需用户验收。

远征发现地图已接入：M 开关，真实玩家进入 BattleRoom 内侧检测区后才揭示房间；物理占用与开门预测目标分开记录，不改变原遭遇流程。地图期间仅挂起移动/视角输入，保持 explore 模式，关闭恢复正常探索输入；与 Tab 窗口互斥，战斗/结果/终局和场景转换时自动关闭。三个根节点颜色与地图布局可在独立 ExpeditionMap 场景调整，编辑预览与运行时数据隔离；未新增地图存档。

2026-10-30 经 tools/godot_cli.ps1 的隔离探针获得 headless `EXPEDITION_MAP_RESULT checks=78 failures=0 saves=0`、Windows Compatibility 窗口 `checks=85 failures=0 saves=0`。验证真实重叠/玩家原点、开门不揭示、外来物理体过滤、重入去重、初始化/失败清理、M/Tab 互斥、输入锁与原生鼠标捕获、真实 Battle 启动，以及截图中的中心标记叠放和三色独立重绘。缺玩家绑定/房间场景、空牌组和缺可选接近锚点是故障/降级用例；另有系统证书读取错误。未验收 Forward Plus 实际渲染、人工完整走图/战斗胜负及导出包；窗口截图只证明本次测试尺寸的表现。

WeaponData 使用 starting_combat_deck_card_ids / starting_reserve_deck_card_ids。已有 testweapon（3001）配置 20 张战斗牌（14 Attack、6 Skill）与 10 张备用牌（6 Attack、4 Skill）；Attack 1001–1005 各 4 张，Skill 2001–2002 各 5 张。Scripts/NewGame.tres 指定初始武器 3001，仅初始化尚无武器的玩家；已有武器恢复原 UID 和双牌组，不按模板重新补牌。没有独立玩家卡牌仓库，战斗只从武器的 combat_deck 转换 RuntimeCard。

远征现由 ExpeditionManager 持有独立的 ExpeditionPlayerData；GameManager 传入当前持久 WeaponInstance，由模型显式复制武器、战斗/备用容器和每张 CardInstance。保留武器/卡牌 UID、顺序、容量与修改器，共享静态 WeaponData / CardData；远征编辑不直接改变 Base 武器。get_player_deck() / get_player_reserve_deck() 每次读取远征容器的新数组快照，Battle 每场接收最新战斗快照。失败、退出或替换时释放远征数据；不保存或结算该副本。

2026-10-30 经 tools/godot_cli.ps1 的隔离 headless 探针获得 `EXPEDITION_PLAYER_RESULT checks=288 failures=0 saves=9`。覆盖对象身份、全部现有实例字段、嵌套修改器与双向隔离、两场真实 Battle 启动、Base 编辑与既有保存、死亡确认/L 返回、撤离拒绝、中断恢复、直接入口及初始化/保存失败清理。9 次保存尝试含测试置标记和两次预期失败注入；复制、远征编辑和两场战斗本身未触发保存。使用独立测试槽并删除，日志在 `.ai/runtime/expedition_player_probe.log`；对象型/循环修改器明确拒绝复制。保存格式、保存触发点、死亡和撤离处理保持原样，成功撤离结算与死亡资产损失仍未实现。完整人工战斗、走门、视觉与导出未验收；此 Task 1A-2 记录不含 Soul 或钱包；后续 Task 1B 实现见下方，工作台仍未实现。

| 状态 | 本阶段范围 |
| --- | --- |
| 已实现并有最小逻辑验证记录 | Start/Exit 主菜单；武器数据库和双牌组模型；卡牌 UID 与 runtime 来源身份；玩家数据保存/恢复；设施 E 确认进入远征；双牌组拖放/右键编辑；探索 L 返回；开门到 Battle 初始化 |
| 已有基础、仍需内容或人工验收 | 单把 testweapon 的原型流程；后续武器/卡牌内容；画面、输入手感及完整远征胜负流程。Base 操控的用户修正不等同于整体验收 |
| 未实现 | 其他基地设施；武器获取、存放及切换交互；跨战斗 Fuel 写回；完整地图/战斗 checkpoint 恢复 |

Task 5C 已接通生成工作台的 E 到 UI 流程：指定玩家进入原 1.5 米 Area 并成为有效最近目标时显示 `E - 使用工作台`；WorldManager 复用 interact 动作统一派发门/设施，单次 E 只激活一个目标，echo 忽略。设施经 BattleRoom/RoomSet/World 向远征协调器通知，调用原 open_workbench，复用常驻 UI。工作台自身没有 E 监听；门和撤离在远征中停用独立按键路径，原动画与撤离处理保留。模态、战斗、离开范围、设施移除、玩家替换和清理使目标/提示失效；M/Tab/Esc 行为保持。

CLI 最终 `WORKBENCH_INTERACTION_RESULT checks=44 failures=0 saves=1`，含真实 E 输入、重叠目标唯一派发、候选恢复、控制/模态、生命周期及撤离提示回归；1 次保存来自既有入征调用，交互新增保存为 0。日志 `.ai/runtime/workbench_interaction_probe.log`。地图生成、UI、交易与发现实现未改；人工走图、观感、鼠标手感和导出未验收。

Task 5B 已接入每张成功远征地图恰好 1 个工作台设施。资格来自生成期 RoomData，排除 INITIAL 和已配置敌人的房间；房间/门装配后、开放探索前随机放置到选中房间中央挂载点，绑定真实玩家。生成前预留正常安全房，房间数至少 boss_count+2，不事后移除遭遇；其余遇敌规则不变，同 seed 的旧版本敌人分布可能变化。支持未来传入多个目标数量，但当前只请求 1；同批次重复调用不追加，随房间和新地图清理。

CLI 验证 `WORKBENCH_PLACEMENT_RESULT checks=498 failures=0 saves=0`，覆盖极端遇敌概率/最小地图/Boss、连通门邻接、固定 seed 选址、多数量与回滚、零候选整图失败、实例归属/玩家绑定及原发现机制。放置不揭示位置，真实进入后才显示该房间；没有 E、提示或 UI 打开接线。日志 `.ai/runtime/workbench_placement_probe.log`。人工走图、渲染及导出未验收。

Task 5A 已新增独立 CardWorkbenchFacility 3D 场景：基础桌面/四腿与名称占位，沿用撤离设施的非阻挡 Area3D 球形检测（半径 1.5、layer 0/mask 1）。指定玩家与可用性由未来拥有者注入，request_interaction() 只发 interaction_requested，不打开界面；后续须接到 ExpeditionManager.open_workbench()。未放入任何房间，未添加房间规则、随机生成、E 监听、UI 或业务改动。

CLI 隔离验证 `WORKBENCH_FACILITY_RESULT checks=29 failures=0 saves=0`：覆盖独立加载、物理重叠过滤、移动/射线非阻挡、多实例隔离与销毁清理；日志 `.ai/runtime/workbench_facility_probe.log`。仅确认网格资源可加载，实际渲染、人工观感、设施放置及 E 到 UI 的流程尚未验收/实现。

Task 4B 已接通功能优先的 CardWorkbench UI：远征 UISystem 常驻一个场景，运行时隐藏、编辑场景根节点保持可见。入口 `ExpeditionManager.open_workbench()`，尚无设施或 E 交互。主菜单显示 Soul 和抽卡/删除/调整/关闭；候选使用三张原 Card.tscn 直接展示 CardData，待选关闭重开恢复且不重购；删除先确认再调用原会话，调整复用原 WeaponDeckEditor 场景。普通控件无新增装饰或 Theme 改造。模态复用 WorldManager，手动关闭恢复原控制/鼠标，战斗/状态失效自动关闭；Tab/M 关闭工作台后照常工作。

隔离 CLI 检查 `WORKBENCH_UI_RESULT checks=61 failures=0 saves=2`：覆盖功能、原卡牌/索引/候选不变、交易错误、确认取消/失效、重开/同步回调关闭、Soul 监听、移动/相机与鼠标恢复、实际 Esc/Tab/M、状态转换/真实 Battle 和死亡返回。UI 新增保存为 0，2 次来自原有场景边界；日志 `.ai/runtime/workbench_ui_probe.log`。人工 Editor 画面、鼠标手感、多分辨率和导出未验收。

Task 4A 已适配唯一 WeaponDeckEditor 场景：保留 Base EDIT 与 Tab COMBAT_VIEW，增加远征调整和删除选择模式。setup_editor 接收原远征武器和匹配工作台会话，不复制武器、不访问 Base 存档；调整共用 CardContainer.transfer_to。删除模式只上报精确 CardInstance 与 DeckType，禁用拖放/转移，确认和退款仍归未来拥有者/现有业务会话。业务增删、外部转移与重开会刷新；远征清理后拒绝旧操作并关闭。未增加工作台 UI、设施或确认框。

CLI 隔离检查 `EDITOR_CONTEXT_RESULT checks=44 failures=0 saves=1`，覆盖 Base/远征调整、实例选择、禁用修改、刷新和清理、真实 Tab 输入与 Combat-only 可见性；保存仅为既有入征调用。日志 `.ai/runtime/editor_context_probe.log`。场景布局、Base 保存、工作台业务、钱包及敌人奖励未改；人工视觉、鼠标拖拽、多分辨率和导出未验收。

Task 3B 已实现 CardWorkbenchSession 业务层：ExpeditionPlayerData 拥有单次远征会话，生成成功才支付 3 Soul，保存 3 个候选直至成功选择或远征结束；模拟 UI 关闭/重开保留原候选且不退款。选择才创建 CardInstance/UID，追加到 Combat（最多 20）；Combat/Reserve 均可精确删除实例并退 1 Soul，转移不退款。已加同步交易门闩和退款溢出预检/失败回滚。协调器提供同一会话和完整远征武器，未接入 UI、设施或 Base 保存。

2026-10-30 CLI 隔离验证 `WORKBENCH_RESULT checks=57 failures=0 saves=2`，包括失败/重入/清理、退款回滚、实例隔离及真实 Battle 使用最新牌组；2 次保存只来自既有入征/死亡返回，业务新增保存为 0。日志 `.ai/runtime/workbench_probe.log`。卡池通过协调器显式注入，直接初始化 ExpeditionPlayerData 的调用方也必须提供查询接口；不再允许缺少此依赖的初始化。人工工作台交互、视觉、完整游玩和导出未验收。

Task 3A 已增加只读卡池快照 AllCardData.get_card_pool() 与独立 CardOfferGenerator：全部有效注册模板按资源引用去重，每次独立、等概率、有放回地生成 3 个 CardData 候选，可重复或三张相同；不筛选武器、稀有度或已有牌组。支持注入 seed RNG，空池明确失败。未创建 CardInstance/UID，也未接入交易、牌组修改或工作台。隔离 CLI 验证 `OFFER_RESULT checks=879 failures=0 saves=0`，含确定性逐抽样对照、注册表/模板/既有实例不变检查；日志 `.ai/runtime/offer_probe.log`。人工 UI、游玩和导出未验收。

Task 2 已接入单敌人遭遇胜利 Soul 奖励：EnemyData 的 Inspector 属性 soul_reward 默认 2，现有 1001/1002 均继承默认值；可独立覆盖，0 为无奖励，负值或缺模板不发奖。ExpeditionManager 在启动前截取奖励值，Battle 与 World 交接成功后发布本场上下文；收到 BattleManager.battle_ended(true) 且权威结果为 VICTORY 时直接入账当前钱包。领取门闩限定本场，防止重复/重入，同类敌人在新遭遇仍可获奖；失败、中止、死亡或远征清理不会发奖。无物理掉落、奖励 UI 或新增保存。

2026-10-30 隔离 CLI 探针：`REWARD_RESULT checks=48 failures=0 saves=2`，覆盖两个默认敌人、配置覆盖与捕获、零/负奖励、重复/重入、同类下一场、真实 Battle 启动失败、中止、缺钱包、钱包拒绝、死亡返回和 Base 武器隔离。2 次保存仅为原有入征及死亡返回；奖励新增保存为 0。日志 `.ai/runtime/reward_probe.log`；未验收人工完整战斗、镜头表现与导出。

Task 2 已接入单敌人遭遇胜利 Soul 奖励：EnemyData 的 Inspector 属性 soul_reward 默认 2，现有 1001/1002 均继承默认值；可独立覆盖，0 为无奖励，负值或缺模板不发奖。ExpeditionManager 在启动前截取奖励值，Battle 与 World 交接成功后发布本场上下文；收到 BattleManager.battle_ended(true) 且权威结果为 VICTORY 时直接入账当前钱包。领取门闩限定本场，防止重复/重入，同类敌人在新遭遇仍可获奖；失败、中止、死亡或远征清理不会发奖。无物理掉落、奖励 UI 或新增保存。

2026-10-30 隔离 CLI 探针：`REWARD_RESULT checks=48 failures=0 saves=2`，覆盖两个默认敌人、配置覆盖与捕获、零/负奖励、重复/重入、同类下一场、真实 Battle 启动失败、中止、缺钱包、钱包拒绝、死亡返回和 Base 武器隔离。2 次保存仅为原有入征及死亡返回；奖励新增保存为 0。日志 `.ai/runtime/reward_probe.log`；未验收人工完整战斗、镜头表现与导出。

Task 1B 已新增 ExpeditionPlayerData 拥有的瞬态 ExpeditionWallet。新远征默认 0 Soul；initialize_from_weapon / initialize_player_data 可选 initial_soul 仅预留注入能力，当前 GameManager 仍用默认 0。ExpeditionManager 提供 get_soul_balance / add_soul / try_spend_soul，并转发 soul_balance_changed；不持有第二份余额。金额为整数，收入/支出必须为正，余额不足或 int64 加法溢出时拒绝且不通知；没有人为余额上限。退出或重新初始化时清空并释放钱包，Soul 不序列化、不结算、不跨局转移。该 Task 1B 记录不含奖励调用；后续敌人奖励见 Task 2，工作台和 UI 仍未接入。

2026-10-30 隔离 headless 验证：`WALLET_RESULT checks=93 failures=0 saves=3`，覆盖钱包操作/信号、模型与协调器生命周期、现有全部武器配置复制兼容、真实 Battle 启动、Base 编辑与死亡返回。3 次保存来自既有进入/死亡流程，钱包操作新增保存为 0；日志 `.ai/runtime/wallet_probe.log`。当前作者配置的 modifiers 为空，不受对象型/循环修改器复制限制影响；未读取用户存档或修改复制规则。人工完整战斗、视觉和导出未验收。

Task 1B 已新增 ExpeditionPlayerData 拥有的瞬态 ExpeditionWallet。新远征默认 0 Soul；initialize_from_weapon / initialize_player_data 可选 initial_soul 仅预留注入能力，当前 GameManager 仍用默认 0。ExpeditionManager 提供 get_soul_balance / add_soul / try_spend_soul，并转发 soul_balance_changed；不持有第二份余额。金额为整数，收入/支出必须为正，余额不足或 int64 加法溢出时拒绝且不通知；没有人为余额上限。退出或重新初始化时清空并释放钱包，Soul 不序列化、不结算、不跨局转移。该 Task 1B 记录不含奖励调用；后续敌人奖励见 Task 2，工作台和 UI 仍未接入。

2026-10-30 隔离 headless 验证：`WALLET_RESULT checks=93 failures=0 saves=3`，覆盖钱包操作/信号、模型与协调器生命周期、现有全部武器配置复制兼容、真实 Battle 启动、Base 编辑与死亡返回。3 次保存来自既有进入/死亡流程，钱包操作新增保存为 0；日志 `.ai/runtime/wallet_probe.log`。当前作者配置的 modifiers 为空，不受对象型/循环修改器复制限制影响；未读取用户存档或修改复制规则。人工完整战斗、视觉和导出未验收。

既有集中检查记录为 72 项/0 失败与 31 项/0 失败，分别覆盖武器/开门链路和 L 返回/失败/恢复分支；仅代表当时的隔离逻辑验证。具体证据与历史边界见 ARCHITECTURE 第 12 节。上述为上阶段记录。本次设施集中逻辑探针 55 项、0 失败，覆盖范围/E、确认/取消、模态控制、转移/容量、确认保存失败与重试、P 移除和 L 返回；只检查逻辑与 UI 回调，不检查画面、真实拖拽手感、分辨率或导出。


## 既有远征核心目标

此前阶段的基础目标是完成远征系统最基础的可运行闭环：

```
地图生成

    ↓

触发战斗

    ↓

进行战斗

    ↓

结束战斗

    ↓

继续探索
```


既有核心流程仍以以下交互为基础：

```
World ↔ Battle
```

本阶段不替代或重写这条既有流程；后续改动应在需要时对受影响的远征流程进行回归验证。


## 当前阶段目标：基地与远征循环

`BaseSystem/Base.tscn` 保留现有 Field、Facility/testentrance、Facility/testcardeditor、Lights 和完整 PlayerVisual。两个原设施各新增可调 SphereShape3D 检测区；Base.gd 选择与真实玩家重叠的最近设施，只显示一个提示并接收 E。BaseUI.tscn 持有确认窗口与上下双牌组编辑窗口，模态期间停用移动/视角并释放鼠标，关闭后恢复。所有画面与交互手感由用户手动验收。

当前最小往返流程与基础双牌组整备已接通：

1. **基地整备：** 卡牌编辑设施操作当前武器的 combat_deck / reserve_deck；跨容器拖放或右键移动原实例，实战上限 20，目标容器末尾追加，不提供删除、复制或武器切换。
2. **进入远征：** 玩家能够从基地进入现有远征流程。
3. **返回基地：** 死亡确认后保存并返回 Base；另提供探索阶段的 L 主动返回入口，不增加损失或撤退惩罚。
4. **整备配置接入远征：** Base 编辑立即更新持久武器，进入远征时复制完整武器和双牌组供本次远征使用，Battle 只读取远征战斗快照；关闭窗口不重置牌组、不新增自动保存，进入远征仍按既有边界保存 Base 数据，远征副本不直接回写。

预期的整体流程方向：

```
Base
  ↓
编辑武器及其绑定牌组
  ↓
进入 Expedition
  ↓
继续既有的 World ↔ Battle 流程
  ↓
玩家在远征中死亡
  ↓
返回 Base
```

图中的基础双牌组编辑与最小进入/返回路由已接通；完整基地经营与成长仍是后续目标。试玩版已确定采用可自由移动的 3D 实体基地，玩家走到对应设施前交互。当前 3D Base 仍处于原型阶段。


## 实现前的设计讨论范围

开始编写实现任务前，将逐项讨论并确认需求，包括但不限于：

- 玩家如何在基地中移动、交互并打开整备功能；
- 基地的画面内容、整备界面与其他 UI 的布局和操作方式；
- 武器双牌组与战斗牌组最多 20 张已确认；牌组编辑交互与其余操作规则仍待确定；
- 基地进入远征时，整备配置如何交给现有远征系统并被实际使用；
- 玩家死亡、远征结束、返回基地时的流程与状态处理；
- 基地场景需要新增哪些模型、交互物件或其他场景节点，以及它们的外观和用途；
- 对应的代码职责、数据流、场景切换方式和验证要求。

上述细节目前均不应仅凭 README 推定为已确定设计。交互方式、UI 视觉、模型造型、节点结构、代码架构与具体数据结构，都应在后续讨论中确认后再形成 Codex 实现任务。


## 试玩版前的开发版本 · 个人测试目标

**计划状态**　优先让项目负责人从开局就能使用全部 8 处基地设施，验证整备、远征、带回战利品、分解、生产、再次出征的循环。下列内容为执行计划，现有原型仅接通部分交互。

| 开发版设施 | 首轮可操作的测试目标 |
| --- | --- |
| 远征入口 | 用当前武器与实战牌组出征，结束后能再次出发 |
| 武器架 | 存放、切换武器并调整各自的双牌组 |
| 商店 | 领取免费武器，购买道具，检验失去武器后的恢复路径 |
| 仓库 | 查看完整战利品、承重、材料余额及扩容效果 |
| 分解台 | 选择物品与件数，预览产出，分解并释放承重 |
| 锻造台 | 强化武器、升级斧头，检查下次远征的变化 |
| 基地卡牌工作台 | 升级或删除已有卡牌，核对指定实例的变化 |
| 医疗台 | 制作治疗道具，验证消耗与远征恢复效果 |

**版本边界**　开发版跳过设施修复门槛。全开放只针对设施可用状态，保留资源消耗、容量、首次远征后才开放武器丢弃与分解、最后一把武器保护等独立规则。试玩版按 [GAME_DESIGN.md 第 4 节](GAME_DESIGN.md) 恢复锻造台、基地卡牌工作台和医疗台的一次性修复流程，另测从零起步。开发版全开放的进度不得覆盖试玩版初始状态。

## 当前阶段推进顺序

1. **准备设施与数据方案。** 盘点现有出征入口和牌组编辑交互，列明各设施缺少的操作、状态归属、界面与存档影响。先给出开发版全开放的实现及测试方案，同时评估用 CSV 编辑战利品与分解产出、导入后校验和兼容旧材料存档的方式。按仓库审批流程分批实施。
2. **优先打通基地设施。** 复用已有交互，按上表逐项接入。先让仓库、分解台与生产设施能用隔离测试数据完成一次投入和产出，再核对其他设施。只显示入口或占位窗口不算功能可测。
3. **接入真实远征收益。** 按[远征与基地参数](DESIGN_EXPEDITION.md)录入首批战利品，验证拾取前预览、承重、存放、撤离保留原物品、部分分解及再次出征。检查死亡损失、仓库超重与恢复出征。按功能同步验证保存和重载，防止重复入账。
4. **项目负责人首轮实机测试。** 从各设施可用的基地开始，走完远征、回收、生产、再出征。记录哪些物品被放弃、哪些材料短缺或积压、哪些设施没有使用理由，以及升级能否改变下次决策。根据这些观察再确定配方、消耗、掉落与尚未确定的机制。
5. **按测试反馈推进战斗与地图。** 分批验证单资源、武器公共属性、卡牌效果与敌人预告，再接入开门观察、踏入开战、难度与敌人池、地图干预、任务链和奖励。具体试验参照[战斗与敌人](DESIGN_COMBAT.md)和[武器与卡牌](DESIGN_CARDS.md)。
6. **切回试玩版验收。** 验证设施修复与首次远征节奏、长期存档、房间入口及战斗开始检查点。按主设计第 70～71 节回归完整循环，最后安排表现和导出验证。

---

# 当前开发方向

近期优先形成基地全设施开放与数据配置的具体方案。已有牌组提示、确认窗、双牌组布局及拖放、滚动手感仍待项目负责人实机检查。保留已有战斗流程和可替换的反馈占位效果。

牌组布局修正复用既有 Card.tscn；一次隔离 headless 集中探针 168 项、0 失败，覆盖数据绑定、单轴滚动、覆盖区输入、转移身份、20 张上限与重开不重建。未截图、未做自动视觉验收或多分辨率测试；最终画面和手感仍由用户在 Godot 中检查。

敌人攻击、受击、玩家受伤的当前效果仅用于建立接入点；未来可替换为专用动画、受击表现及血液效果，现阶段不视为正式素材。

当前最小存档保存拥有的 WeaponInstance、当前武器 UID、各自的 combat_deck / reserve_deck 及 expedition_was_active；没有独立玩家卡牌仓库。进入远征前、死亡确认后与探索 L 主动返回时保存；中断恢复生成新远征，不恢复旧地图/房间/战斗。Room Entry / Battle Start checkpoint、战斗快照和其他存档扩展继续暂缓，旧 BattleSaveModule 未启用。

蓄力、崩势步、致命斩击的下一次攻击增伤已接通，后续抽到的攻击牌可以触发，当前持有效果通过 `CombatHUD` 快照提供给后续展示。其他 `CardBuff` 的持续时间、次数消耗和共享状态规则仍待设计。

## 战斗与卡牌原型的对照基线

以下为远征入口的静态核对结果，供后续调参对照。体验目标、候选机制与算例见 [GAME_DESIGN](GAME_DESIGN.md) 第 25、33、38、40、41、62、68 节。讨论稿 0.1 中的快速斩击、普通斩击、重击分别对应资源名快砍、劈砍、重劈。

| 对照项 | 当前原型 |
| --- | --- |
| 远征生命 | 初始及上限 100。ExpeditionManager 在战斗结束时校验并通过 commit_battle_health 写回本次远征，下一场读取剩余 HP。战斗期间暂停燃料消耗是第 27 节的设计要求，未验证实现。 |
| 战斗资源 | 体力和法力初始及上限均为 5，分别每 40、80 逻辑时间恢复 1 点。Attack 支付体力，其他类型支付法力。先支付，再随时间按完整间隔恢复，受上限约束。 |
| 牌堆 | CardSystem.tscn 独立上限为 6，BattleSystem.tscn 覆盖为 5。开战洗牌抽至上限，出牌进入弃牌堆，不自动补牌。抽牌堆耗尽后按需洗回弃牌。 |
| 主动操作 | 免费弃牌，主动补至上限实际抽到牌才扣 1 体力，两者均不推进时间。主动等待推进 10。 |
| 预判与防护 | 悬停预览出牌期间涉及的已排期敌人行动。普通护盾先于 HP 抵扣伤害。限时格挡、常驻防御入口和反击属于提案。 |
| 敌人 | testenemy1、testenemy2 均为 100 HP，唯一攻击准备 30、冷却 60，默认伤害 10，priority 为 1。按单动作连续排期推算，攻击发生在 30、120、210……两者无法对照高低频威胁。 |
| 武器与卡池 | testweapon（3001）起始实战 20 张、备用 10 张。工作台目前从全注册表有效模板等概率有放回抽取，尚未按武器专属池筛选。 |

核对入口为 `ExpeditionSystem/ExpeditionSystem.tscn`、`ExpeditionSystem/Scripts/ExpeditionManager.gd`、`ExpeditionSystem/BattleSystem/` 下的 BattleSystem.tscn、BattleManager.gd、CardManager.gd、EntityManager.gd、CombatEntity.gd、EnemyAI.gd，以及 `Scripts/CardData/Cards/` 和 `Scripts/EnemyData/EnemyDatas/`。

**首轮验证方向**　固定一把武器、一名敌人、起手和资源，先记录现有卡牌的选择，再比较常驻与抽取格挡。重点观察首次攻击前玩家为什么改变进攻、防御或准备的顺序。格挡尚待方案确认，此处没有试玩结论。


---

# 工具链与验证


Godot CLI：

```powershell
.\tools\godot_cli.ps1 <Godot args>
```


验证原则：

根据任务选择最小必要验证：

1. 源码检查；
2. Godot CLI 验证；
3. Scene 运行验证；
4. Editor 状态验证；
5. Runtime 行为验证。


不能仅通过静态代码分析声称运行行为正确。


---

# 文档维护规则


只更新负责对应信息的文档。


| 信息 | 文档 |
| --- | --- |
| AI 工作规则 | `/AGENTS.md` |
| 当前项目状态 | `Docs/README.md` |
| 游戏设计 | `Docs/GAME_DESIGN.md` |
| 系统架构 | `Docs/ARCHITECTURE.md` |
| 代码导航 | `Docs/CODEMAP.md` |


不要创建重复的信息来源。


---

# 项目知识结构


```
AGENTS.md
    ↓
AI 如何工作
（最高优先级）


README.md
    ↓
项目现在是什么状态


GAME_DESIGN.md
    ↓
游戏应该是什么


ARCHITECTURE.md
    ↓
系统如何组织


CODEMAP.md
    ↓
代码在哪里


真实工作区
    ↓
最终实现事实
```
