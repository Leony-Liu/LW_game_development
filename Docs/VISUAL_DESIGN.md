# 视觉设计与渲染

**用简练的 Low Poly 体块和统一的明暗，表现提灯照亮的黑暗奇幻空间。** 近处看得清手边的物件，中距离能判断去路，远处仍有未知。隐藏 UI 后，场景本身也应能说明哪里可以靠近、哪里值得观察。

本文维护三维场景、第一人称手部、世界内精灵、材质、光照、特效、后处理与画面验收。世界观、探索和燃料规则见[主设计第 1.1、8 节](GAME_DESIGN.md)，屏幕信息与交互反馈见[UI 设计与动效](UI_DESIGN.md)。当前任务与授权见[项目交接](README.md)，实现须遵守[代码规范](CODE_STANDARDS.md)。

| 标记 | 含义 |
| --- | --- |
| 已确认方向 | 负责人确认的创作取向，供后续制作取舍 |
| 试验 | 供对照的手法或参数，可在批准的试验范围内验证 |
| 实机接受 | 负责人看过游戏运行画面，确认适用范围后可复用 |

方向确认、实施批准、实机接受分别记录。本页不授予代码、素材或场景修改权限。

**开发版素材取舍。** 机制优先。设施、房间、敌人、武器和道具可复用现有模型、简单几何体或占位图片，卡牌可先用统一占位插画。保留能区分用途的轮廓、正确的交互位置和必要的攻击反馈。资产替换不应改变判定、结算或存档。燃油对可视范围的影响随生存机制验证，正式手部、灯体精修、材质、粒子与环境气氛后置。以下美术方向继续有效，接入顺序见[开发排期](README.md#当前阶段推进顺序)。

## 1. 画面的辨识度｜已确认方向

整体美术以《漫漫长夜》（The Long Dark）为主参考，用 Low Poly 体块、手绘质感和成片的冷暖明暗组织场景，让白墨 UI 在画面中清楚可读。第一人称手部的二维表现参考《原谅我，神父》，界面信息取舍与操作反馈参考《孤山独影》。三者分别指导场景、前景动作和界面，沿用本项目的黑暗奇幻设定。

**单人制作，按实际游戏视角决定投入。** 中世纪黑暗奇幻，机械和魔法共存。参考《SIGNALIS》和 PSX 风格游戏以有限的模型和统一的渲染建立辨识度的思路。画面偏向 Low Poly，保留清楚的轮廓和稳定的运动画面，避免强像素化。用油灯的暖光表现距离，用冷暗空间保留未知，用白色飞白传达玩家可以执行的操作。

- 模型先交代“这是什么、朝哪边、怎么用”。允许粗糙的几何与简单贴图。储物箱靠箱体和盖子的比例就能认出时，可以省掉铆钉、划痕和独立磨损贴图。
- 优先用可复用的模型 Shader 组织受光面、暗面与材质差异，用场景光照和渲染控制视线与空间层次。让粗糙程度不同的资产看起来属于同一个世界。保留有表现力的棱角，弱化无意义的接缝和细碎噪点。轮廓误读、穿模和交互遮挡应从源头修正。
- 加细节前先关掉它，在正常游玩距离静看并走动。若物件辨识、操作判断、空间关系和气氛都没有明显损失，就省去这项制作。共享效果还应换到普通房或另一件道具上检查，避免每个资产单独调参。

**首个样板为远征初始房。** 出生视角应先看出升降梯踏板与立柱，沿链条和木板找到机械结构，再从背墙上分辨门洞。移动到侧面应能区分储物箱与升降梯。提灯在左下角能看出火焰、玻璃和提手，亮度不应盖过正前方的目标。

| 观察位置 | 玩家应能判断 | 可以保留在暗处的内容 |
| --- | --- | --- |
| 提灯附近 | 拾取物轮廓、脚下高差、木纹与金属接缝 | 与操作无关的细小划痕 |
| 房间中段 | 设施朝向、可通行路径、门框与墙体的区别 | 远侧铆钉、石缝和装饰 |
| 远处或门后 | 大体空间边界与关键剪影 | 深处的材质与未揭示内容 |

基地用稳定、较暖的固定光让人愿意停留整备。远征以随身提灯和稀疏的场景光为主。战斗延续探索时的空间关系，让敌人动作、预告和手牌清晰。环境明暗不能改变可交互目标、发现状态或行动判定。

### 1.1 三维空间与二维素材｜已确认方向，后续实施

| 对象 | 表现方式 | 制作重点 |
| --- | --- | --- |
| 房间、建筑与大型设施 | Low Poly 三维场景 | 用体块、遮挡和光照交代空间与路径 |
| 第一人称手部 | 用 2D 素材替代手部建模，技术表现参考《原谅我，神父》（Forgive Me Father） | 保持握持动作清晰，移动和转向时不遮挡目标。参考其表现思路，沿用本项目的清晰轮廓与冷暖关系 |
| 敌人 | 三维世界中的广告牌精灵（Billboard） | 脚底落地，动作预告清楚，绕行时检查朝向和遮挡 |
| 场景物品 | 三维世界中的广告牌精灵 | 远近尺寸和落点可信，近看可辨识，画面位置与交互位置一致 |

**提灯的过渡安排。** V03 的三维提灯用于验证现有照明和握持位置。二维手部现已在远征探索与基地自由探索启用：左手和灯体合图，火焰单独锚定灯芯，隐藏三维灯体模型而保留三维世界照明；基地只使用左手，远征探索左手并在遇敌接近/战斗中切换右手持剑。画面中的火焰与真实提灯点灭状态同步，分别检查贴墙时的前景遮挡与墙面受光。

**世界内精灵样板。** 在同一房间用一名敌人、一件拾取物与手部前景对照。观察绕行、开关灯和门框遮挡，再决定精灵是否需要多方向图、额外动画帧或专用 Shader。广告牌只改变外观，不改变碰撞、命中、拾取和发现判定。物品名称与操作提示按 [UI 设计第 1.1 节](UI_DESIGN.md)处理。

### 1.2 第一人称手部素材｜已确认原则

**每只手的每种持有姿态优先只画一张透明图。** 以负责人提供的《左右手设定图.jpg》为造型参考，保留分节金属护指、皮革、缠带和腕扣。按第一人称视角独立出图，补足前臂和画面边缘的移动余量，避免摆动时露出裁切边。

| 变化 | 素材与运动 |
| --- | --- |
| 持灯待机、行走、奔跑 | 共用同一张持灯图。直接移动素材，按运动状态调整起伏、横摆幅度和频率，不为步态绘制逐帧序列 |
| 转向、受击、回稳 | 左右手可独立偏移、旋转和回弹。按需要调整旋转中心与缩放 |
| 提灯换成火把 | 持有物改变，分别使用一张持灯图和一张持火把图。此例只说明换图条件 |
| 挥砍、格挡、施法 | 先复用原图表现动作。握法或手势明显改变、原图无法清楚表达时，再为新姿态补图。战斗判定独立于画面播放 |

**当前样板｜混色版外观已接受。** 探索使用[左手持灯合图](../Arts/FirstPerson/LeftHandLantern.png)（1024 × 1536，透明背景），[火焰](../Arts/FirstPerson/LanternFlame.png)独立对齐灯芯。护指、菱形护腕和灯罩以冷紫灰铁为主，缠带用暗酒红，提梁、铆钉与灯框窄边保留旧铜色。构图时可按冷紫灰约 60%、酒红约 25%、旧铜约 15% 分配有色区域。比例仅指导这张手部原画，不计透明区和动态火焰，也不约束整屏色彩。

**战斗右手样板（待体验验收）。** 以[双手设定图](FirstPersonHandsReference.png)为造型参考，战斗中使用[低位待机](../Arts/FirstPerson/RightHandSwordIdle.png)和[横斩](../Arts/FirstPerson/RightHandSwordAttack.png)两张透明原画。探索仍用左手提灯。右手以画面右下角为锚点，在出手时硬切攻击帧，斩击、爆点、音效与攻击镜头独立播放。样板动作 500 ms，命中目标 40 ms，100 ms 后下沉，250 ms 切回待机并回收。新牌打断时清除旧姿势和镜头偏移。

手部位于提示与菜单下方。静止时检查灯芯、握点和透明镂空，再看移动、急停、转向与贴墙时的裁切和遮挡。点灯后暖光集中在灯芯和朝火的边缘，熄灯后仍能区分布、铁与铜。运动和后处理参数继续单独验收。基地二维左手的启用配置、模态隐藏与开发修改器规则见 §3.6。

### 1.3 玩家外观

玩家异化后身形瘦弱，类似干尸和食尸鬼，戴着遮住整个脸部的兜帽。异化原因见[主设计第 1.1 节](GAME_DESIGN.md)。

## 2. 色彩与材料

### 2.1 色彩分工｜已确认方向，色值为试验

| 用途 | 候选色 | 使用边界 |
| --- | --- | --- |
| 深处与遮蔽 | 炭黑 `#101116`、冷墨蓝 `#202936` | 最深色留给缝隙和真正遮蔽处，别让整面墙与门合成一块 |
| 建筑与机械 | 石板灰 `#505663`、旧木棕 `#634839`、暗铜 `#966B46` | 通过明暗、粗糙度与磨损位置区分材质 |
| 提灯与火源 | 橙 `#E99A4B`、暖白 `#FFE2AD` | 高亮集中在灯芯和受光边缘，避免整片地面发橙 |
| 玩家交互 | 白墨 `#F2F0E8` | 仅强调当前信息，沿用已接受的背包标准与卡面白色费用 |
| 危险与魔法 | 暗血红 `#A33D35`、冷紫 `#8875AA` | 候选点色，需另验语义与可读性，不能单靠颜色表达结果 |

色板用于比较最终画面。材质底色、光源颜色与屏幕采样值应分别记录。先在同一机位看灰度下的明暗关系，再比较冷暖。

**地牢实机参照。** 以出生点升降梯附近幽暗的紫蓝色为主调，保留各材料的固有色。黑色组织遮蔽与轮廓，暖色聚在提灯附近，粉紫光限定在工作台周围。下表取自本机 Forward+ 调试预设下的画面和项目资源，供制作对照，正式渲染参数仍待确认。

| 参照位置 | 材质或光源输入 | 屏幕取色与观察重点 |
| --- | --- | --- |
| 出生房升降梯 | 井道灯 `#B0D9FF` | 冷岩蓝 `#242836`、烟灰紫 `#332C3A`，在暗处辨认立柱和踏板边缘 |
| 提灯下的地砖 | 灯光 `#FFC47C` | 暖灰棕 `#6F4A49`、赤陶棕 `#7F4E39`，远离灯芯逐渐回到冷色 |
| 工作台与地面 | 水晶贴图 `#8F69CB`、灯光 `#FFDDFF` | 暗玫红 `#804C55` 到亮粉 `#F07C8B`，保留台脚剪影和灯框内透出的地面反光 |

### 2.2 制作原则｜已确认方向

**二维资产。** 用黑色剪影和粗细有别的墨线区分外轮廓与内部结构，建议先归纳为 3～5 组明暗，再沿转折添加断续干刷与短排线。手部和世界内精灵保留基础体积，避免把整片环境光画死。缩到游戏显示尺寸检查剪影、镂空与透明边缘。

**三维资产。** 先以 Low Poly 大切面和局部倒角建立轮廓，再用手绘贴图区分材质，最后检查漫画描边与分阶后的效果。[工作台贴图](../Arts/Props/Workbench/)可参考凹槽铁 `#1C1820`、暗铁 `#24202E`、磨损铁 `#342B3E`、石板 `#49404E`。避免把屏幕暗部采样直接回填到材质底色，造成二次压暗。二维和三维资产放在上述三处及远离光源的暗处同框比较。

- **建筑。** 先用大块明暗建立体积，在门洞、转折和承重构件处加强层次。地砖接缝避免形成压过路径的高对比网格。
- **道具。** 优先用大块色值与受光差异区分木、石、铁。只有在能帮助识别用途或表达环境时才添加磨损。
- **笔触。** 手绘和干刷可按需使用，已有笔触尽量保留。优先让笔触跟随物体表面，走动、转头时检查纹理是否漂移，避免全场景等粗描边。
- **灯具。** 灯芯最亮，玻璃透光，金属框架保持暗面和局部反光。世界照明和看得见的火焰要同亮同灭。燃料影响亮度、范围或闪烁的规则须单独确认。

## 3. 光照与后处理

### 3.1 画面约束｜已确认方向

1. 基地与远征各自保持稳定的世界环境。开关背包、牌组、工作台及抽弃牌时，场景曝光、雾和色调不应随卡牌数量变化。
2. 先比较环境底光、提灯和设施光各自的贡献。场景重点光应有可解释的来源，例如井道上方的冷光。关掉提灯仍应看见大体轮廓，近处细节应明显减少。
3. 光照不能穿墙暴露相邻房间。局部灯随所属设施出现与释放，普通房间不应平白多出初始房的灯光。
4. UI 保持清晰。检查白字在亮墙、火焰与暗处的边缘，以及打开武器页前后的世界画面。局部发光优先，避免屏幕文字泛光。

### 3.2 初始房的试验起点｜未定稿

**V01 技术基线。** 基地和远征分别持有独立的根级世界环境，卡牌不创建环境。两者均为黑色背景、线性色调映射、曝光 1.0、辉光关闭。基地环境光取自背景，雾关闭。固定机位和提灯亮度时，开关牌组后世界画面应保持一致。

**V02 远征实测参数，待负责人看图确认。** 远征底光 `#98A1B0`、能量 0.45，普通雾 `#61728A`、能量 0.6、密度 0.015。初始房 `ExtractionFacility/Visuals/ShaftLight` 位于设施局部坐标 (2.2, 6.8, 2.8)，颜色 `#B0D9FF`，能量 10、范围 11、半角 42°，开启阴影。踏板和立柱清晰，储物箱可辨，背墙门洞对比仍低。同机位将底光提高至 0.58 和 0.67 时墙面也随之变亮，门洞改善有限。V03 保持此处生产参数不变，单独对照提灯。

**V03 提灯补充修复，技术复核通过，负责人已接受。** 暖光 `#FFC47C`，能量 1.75、范围 7.2、衰减 0.85。环境光源位于玩家相机局部坐标 (-0.15, -0.16, 0)，跟随相机，脱离灯体的俯仰补偿与次级摆动。模型保持原构图与局部补光。每个实例仅记录一次发光基准，入树前熄灯后重燃可恢复灯芯、外焰和玻璃自发光。

**燃油照明对照｜后续验证。** 当前画面较早期敞亮，早期整体过暗。以 V03 为对照，按[主设计第 8 节](GAME_DESIGN.md)在同一门口、同一朝向比较不同剩余燃油。开门后留在本房，满油应能观察邻房布局与敌人，低油应明显失去远处细节。分别核对底光、固定设施光、雾和提灯范围，防止底光过强抵消低油压力。近处的白墨提示仍应可读。V03 数值仅记录现状，燃油联动尚未实施。

**验收边界。** 当前玩家胶囊与实墙、墙角共采样 32,400 组姿态，覆盖水平整周、俯仰 ±60°、行走、奔跑与受击偏移。光源距墙最小约 0.213 m。1280×720 固定机位对照中，正对与斜对东墙时石面恢复暖光，靠近踏板的局部亮斑减弱。出生视角的背墙门洞仍偏暗，贴墙时三维灯体仍会被遮挡。后续二维前景沿用独立的三维环境照明，灯体造型留待样板对照。

下表为早期组合试验起点，供复现对照。不能从一次组合试验判断某一参数的独立贡献。

| 项目 | 对照起点 | 重点检查 |
| --- | --- | --- |
| 冷灰底光 | `#98A1B0`，能量 0.67 | 逐步降低，直至门洞仍可从墙体上辨认 |
| 普通雾 | `#61728A`，密度 0.039 | 与关闭雾的画面对比，近处不发灰 |
| 提灯 | `#FFC47C`，能量 3.3，范围 6.5 | 与现有 1.2、8.0 对照，近处木板不过曝，转身仍有距离感 |
| 井道光 | `#B0D9FF`，能量 10，范围 11，半角 42°，阴影开启 | 试验光按相机定位，正式挂载须按升降梯局部坐标重新瞄准 |

亮度分布只供同机位排查。禁止以极暗像素占比单独判定画面合格。白墨、菜单、发光物件和场景几何变化都会影响统计。

### 3.3 后续候选｜试验

普通光照先作为对照，再分别比较柔和五阶明暗、四阶明暗配表面干刷。按需逐项试验接触阴影、局部体积雾、色彩分级、微弱颗粒和暗角。灰尘在光束内可见，火星与扬尘由明确的场景动作触发。敌人、目标和斩击可试局部断续笔触。

默认不常驻扫描线、强色差、桶形畸变、持续扭曲、强景深或大幅像素化。先用同一画面对照关闭与开启的差异，再决定是否保留。未确认的魔法、燃料、交互和战斗反馈不进入玩法规则。

### 3.4 远征开发修改器

远征调试修改器仅在调试构建的远征场景提供；正式版（含远征）的漫画渲染与二维手部由场景局部组件 `WorldVisual` 独立初始化，不依赖修改器节点存在。按 Esc 下方的反引号键打开或收起，拖动标题移动，Esc 或 × 关闭。打开时暂停游戏、释放鼠标，关闭时恢复打开前的暂停、鼠标模式与焦点状态，画面沿用本次调整。默认宽度为视口的 25%，窄屏保留控件最小宽度。

点击上方下拉框选择场景渲染、第一人称、玩家、探索、战斗或界面，再用下方下拉框选择页面。同一场景内记住各分类最近选择。「场景渲染」下有卡通着色、光照（含环境、随身提灯、初始房井道分组）、雾效、描边、色阶、色彩六页，手部调整分为构图、运动、火焰、光照四页（共 17 项手部参数）。远征渲染与手部两个分类的保存、读取、恢复默认共同作用于整套视觉预设 `user://debug/render_tuning.cfg`（版本 3，66 项，下次远征自动读取）。玩家数据页隐藏这三个按钮，操作说明见[当前交接](README.md#当前交接)。基地视觉参数与预设与远征隔离，见 §3.6。

「战斗」下的战斗修改用于调整本局开关，布局页用于在真实游戏画面里调整战斗 HUD 与手牌布局，含六个二级页「玩家信息」「敌人信息」「手牌布局」「战斗操作」「快捷道具」「提示信息」（直接从下拉列表选择）。每行提供滑块、数值输入与行内 `↺` 单项恢复，每页有「恢复本组默认」，底部按钮在此分类下变为「恢复全部默认 / 读取布局 / 保存布局」。它使用独立预设 `user://debug/combat_ui_tuning.cfg`（版本 1，51 项），与视觉预设完全隔离：只手动保存和读取，不自动加载，跨战斗保留但不跨远征，退出远征或重启后回到正式默认。打开修改器时游戏照常暂停，战斗中底层战斗输入被隔离的同时可实时预览布局变化；关闭修改器恢复打开前的暂停与鼠标状态。参数映射、默认值来源、手牌实际生效指标与后续把确认预设固化为正式场景默认值的规则见 [UI 设计](UI_DESIGN.md) 的「3.1 战斗 HUD 布局调试」小节。

| 渲染调整 | 试验范围 |
| --- | --- |
| Shader | 默认开启柔和五阶。不透明普通 `StandardMaterial3D`（透明、发光、自定义 `material_override`、专用 ShaderMaterial 等跳过）使用实例表面覆盖，保留原贴图与 Albedo 颜色。仅对直接光的朝向分阶，保留连续衰减。关闭开关恢复原材质，其他视觉项独立生效 |
| 光照 | 环境光颜色与能量、随身提灯颜色/亮度/范围/衰减（提灯控制器保留点灭与闪烁职责）、远征初始房井道灯。基地另有基地主光分组且不含井道灯参数 |
| 雾效 | 普通雾开关、颜色、密度、亮度和空中透视 |
| 描边 | 根据深度、法线和明暗交界绘制深紫墨线。宽度按三维内部像素计算，远处逐渐淡出。砖缝太密时先降低法线灵敏度 |
| 色阶 | 对整幅三维画面分别压缩亮度和颜色层次，可保留暗部与灯芯高亮。减少亮度阶数会扩大色块 |
| 色彩 | 分别设置阴影、中间调、亮部色相，调整冷暖平衡、强度、曝光、饱和度和对比度 |

首次选中手部调整时浮窗移到右侧，开关可对照三维灯体。可调构图、步态、转向惯性、火焰和屏幕亮度适配。熄灯隐藏火焰与暖色反光，保留手和灯体。

描边、色阶、色彩需要 Forward+ 与 `RenderingDevice`，默认开启。在三维透明物体绘制后分阶、调色、合成描边，二维第一人称手部与所有 CanvasLayer UI 均在此之后独立绘制，不受全屏后处理污染。每个场景只追加一个当前 `ComicPostEffect` 实例并保留原 `Compositor` 其他效果，场景退出时恢复原 `Compositor` 引用并释放运行时后处理资源。非 Forward+ 或 Headless 环境如实报告 `post_process=false` 并保留可安全运行的 Toon、灯光与二维手部，不使场景启动失败。要比较 V03 基准，先恢复默认，再关掉 Shader、描边、色阶、色彩四个开关。

滑块或数值框实时预览。远征视觉保存写入 `user://debug/render_tuning.cfg`，读取和下次进入远征都会加载这份预设；旧版 24 或 49 项（v1/v2）保留原有迁移补齐规则，只有点击保存才写成第 3 版（66 项）。恢复默认只重置当前预览，不覆盖磁盘预设。调试参数不进入玩家档；正式构建不读取也不自动应用任何调试视觉预设，正式风格和默认值待体验验收。

### 3.5 屏幕文字偏移硬阴影规范（V05-B1 与 V05-B2 均已获负责人实机验收）

调试构建的「界面 → 文字样式」实时预览字重、亮字阴影开关、左下偏移（0 使用原分级）、不透明度和反白字色。反白始终单层，保留警告语义色。手动保存到 `user://ink_text_tuning.cfg`，基地与远征进入时共用，恢复默认不覆盖文件。以下为未调节时的正式基准。

**状态：V05-B1 已实机接受；V05-B2 全局文字风格已由负责人实机检查并验收通过。** 负责人已实机确认 V05-B1 样例视觉效果，并正式批准将该风格推广至全游戏。字体家族固定为项目现有思源黑体 `SourceHanSansSC-Heavy.otf`、`SourceHanSansSC-Bold.otf`、`SourceHanSansSC-Medium.otf`（字重分别为 Heavy / Bold / Medium），不新增外部字体、不删除既有字体资源。

目标特征参照负责人的偏移硬阴影参考图：高字重思源黑体、默认纯白主体、纯黑不透明实体轮廓偏移阴影、固定向左下方偏移（Godot 坐标 `shadow_offset_x < 0`、`shadow_offset_y > 0`）、锐利边缘、前后层次明确；不以普通黑色描边、模糊投影、发光/外发光、渐变阴影、浮雕、多方向重复描边或图片字替代。禁用/透明过渡状态允许阴影随节点 `modulate` 一起衰减。Variation 均不写 `font_size`，字号保留各节点原值。

`Arts/Theme/GlobalTheme.tres` 新增的 7 个 `Label` Type Variation（公共属性：`font_color = Color(1,1,1,1)`、`font_shadow_color = Color(0,0,0,1)`、`outline_size = 0`、`shadow_outline_size = 0`）：

| Variation | 字体 | 阴影偏移 | 定位 |
| --- | --- | --- | --- |
| `InkHeavyLarge` | SourceHanSansSC-Heavy | (-4, 4) | 大型标题、卡牌名称 |
| `InkHeavyMedium` | SourceHanSansSC-Heavy | (-3, 3) | 血量、卡牌费用、交互名称等中号 Heavy 数值/标题 |
| `InkHeavySmall` | SourceHanSansSC-Heavy | (-2, 2) | 快捷键数字等较重小字 |
| `InkBoldMedium` | SourceHanSansSC-Bold | (-3, 3) | F 操作提示等中号 Bold 操作文字 |
| `InkBoldBody` | SourceHanSansSC-Bold | (-2, 2) | 卡牌描述、普通正文、中号 Bold 名称/提示 |
| `InkBoldSmall` | SourceHanSansSC-Bold | (-1, 1) | 12～17 号 Bold 小字（B1 已建 Variation，B2 起用于该字号段文字） |
| `InkCompact` | SourceHanSansSC-Medium | (-1, 1) | 资源数值、冷却/状态详情、密集 15～16 号说明 |

B1 样例落点（B1 已验收，节点最终样式原样保留，B2 未改动以下节点最终样式；节点路径相对各场景根）：

| 场景 | 节点与 Variation | 实际字体 / 字号 / 阴影偏移 | 颜色与覆盖处理 |
| --- | --- | --- | --- |
| `CombatHUD.tscn` | `PlayerInformation/HealthPanel/HPValue` → `InkHeavyMedium` | Heavy / 28 / (-3, 3) | 移除旧米白 `font_color` 覆盖，纯白主体 |
| `CombatHUD.tscn` | `EnemyStatus/EnemyHealthGroup/HealthValue` → `InkHeavyMedium` | Heavy / 26 / (-3, 3) | 移除右下 `(2,2)` 与旧阴影色/米白覆盖，纯白主体 |
| `CombatHUD.tscn` | `PlayerInformation/HealthPanel/ResourceValues` → `InkCompact` | Medium / 16 / (-1, 1) | 移除米白覆盖，纯白主体，显隐未改 |
| `CombatHUD.tscn` | 快捷栏 `IconPlaceholder`（`InkBoldBody`）、`KeyLabel`（`InkHeavySmall`）、`NameLabel`（`InkBoldBody`）、`DetailLabel`（`InkCompact`） | 20 Bold (-2,2)；20 Heavy (-2,2)；19 Bold (-2,2)；15 Medium (-1,1) | 移除 4px `outline_size`/`font_outline_color` 与旧 `font` 覆盖；`CombatHUD.gd` 只覆盖 `font_color` 的四态/可用语义色原样保留（脚本未改） |
| `CombatHUD.tscn` | `IntentTooltip/TooltipMargin/TooltipText` → `InkBoldBody`；`SlotTooltip/TooltipMargin/TooltipText` → `InkCompact` | Bold / 18 / (-2, 2)；Medium / 16 / (-1, 1) | 移除旧暖白 `font_color` 与道具提示 `font` 覆盖；提示框宽度、换行模式、定位与 V05-A 偏移/宽度映射未改 |
| `Card.tscn` | `NameLable` → `InkHeavyLarge`；`Digit` → `InkHeavyMedium`；`Description` → `InkBoldBody` | Heavy / 38 / (-4, 4)；Heavy / 28 / (-3, 3)；Bold / 20 / (-2, 2) | 移除局部 `theme_override_fonts/font` 改由 Variation 供字体，保留白色 `font_color`、`line_spacing = 4` 与换行/最大行数；隐藏 `TypeLabel` 未动。费用只有单一模板 `Digit`，动态改文本与多位数自然继承模板样式；卡面 `modulate` 错误/弃牌着色与动画不变 |
| `InteractionPrompt.tscn` | `ItemName` → `InkHeavyMedium`；`Action` → `InkBoldMedium` | Heavy / 32 / (-3, 3)；Bold / 30 / (-3, 3) | 移除 3px 描边、`shadow_outline_size = 5`、旧暗影与米白 `font_color` 覆盖；F 文本、物品名、失败原因、最近目标与淡入淡出逻辑未改 |

**B1 阶段验证记录（历史证据，不代表 B2 全局覆盖结果）。** Godot 4.7.2 真实窗口 Forward+（Vulkan，NVIDIA RTX 4060 Laptop）：进入 SceneTree 后读取 `get_theme_font`/`font_size`/`font_color`/`font_shadow_color`/`shadow_offset_*`/`outline_size` 与改前几何基线对比通过（全部 7 张正式卡牌最小尺寸、名称/描述行数及 HUD 样例锚点/offsets/尺寸零变化）；实机六组画面（基地设施提示、远征战利品与满载失败/撤离提示、玩家/敌人血量与动态数值、卡牌名称/费用/多行描述、快捷栏可用/冷却/锁定/空槽、两类提示框）、明亮/暗处/提灯火光环境、三位数内多位数费用与 V05-A 修改器实时预览/预设存读/恢复默认均实测通过。1280×720、1920×1080、2560×1440 下 `shadow_offset_x/y` 逻辑值保持整数（如 -3/3、-4/4）不按物理分辨率重复放大；卡牌 `hand_scale` 目标 0.7/0.9/1.0/1.2 中前 3 档实际生效与目标一致，目标 1.2 在 5 张手牌时被 V05-A 既有 `fit_scale` 安全上限收敛为实际约 1.10（未改手牌布局算法）。五组亮衬底像素对分析均为左下偏移方向命中率最高。持久回归：`CombatUITuningTest` 227/0、`ExpeditionLootTest` 902/0（首轮命中既有 `time_cost=5` 偶发 `836/1`，复跑通过）、`ContentCatalogTest` 205/0、`PlayerLoadoutTest` 682/0、`WarehouseTest` 504/0、`M01MapEncounterTest` 77407/0；默认存档、默认视觉/布局预设哈希未变。探针输入经 Viewport `push_input` 路由，未覆盖 OS 级硬件鼠标手势与发布导出包。

`IntentTooltip` 18 号 Bold 在 B1 验收时保留原内宽与 `(-2, 2)` 偏移；B1 节点样式在 B2 中未再改动。

**全局字重分级（4.2 原则）。** 大型标题、页面标题、重要信息/核心数值、卡牌名称与费用用 Heavy；主要操作按钮用 Bold 或 Heavy、普通按钮与常规正文/物品描述/卡牌描述用 Bold；小型说明、密集数值、数值输入与开发修改器密集参数用 Medium。Label 通过 `GlobalTheme` 默认 `Label` 配置或 7 个 `Ink*` Variation 落实（Variation 本身不写 `font_size`）；`LabelSettings` 直接写 `font`（取自对应 Variation 的字体资源），不写其他字体文件路径副本。

**字号与阴影距离分级（`InkTextStyle.get_shadow_offset()`）。** Label Variation 的固定偏移见上表；独立 `LabelSettings` 或非 Variation 场景按下表计算：12～17 → `(-1,1)`，18～25 → `(-2,2)`，26～35 → `(-3,3)`，36～47 → `(-4,4)`，48～59 → `(-5,5)`，60～71 → `(-6,6)`，72～89 → `(-7,7)`，90 及以上约 8%～9%（取约 8.5% 整数，最小 1）。当前项目实际最大字号为 38（卡牌名 `InkHeavyLarge`），没有 48 号以上真实文字，按批准规则**未创建** `InkHeavyTitle` / `InkHeavyDisplay`。`LabelSettings` 的 `shadow_size` 设为 `0`（硬阴影不扩展描边）、`outline_size = 0`、`stacked_shadow_count = 0`、`stacked_outline_count = 0`、`shadow_color = Color(0,0,0,1)`，保留原 `font_size`（除显式传入外）与 `line_spacing`；紧凑/密集 `LabelSettings` 固定用 Medium 与 `(-1,1)`。

**GlobalTheme 默认 Label 接入（B2-1）。** `Arts/Theme/GlobalTheme.tres` 新增 `Label` 类型默认项：字体 Bold、`font_color = #FFFFFF`、`font_shadow_color = #000000`、偏移 `(-2,2)`、`outline_size = 0`、`shadow_outline_size = 0`；`default_font_size = 22` 不变，`default_font`（Medium）与 `Button` 原字体/StyleBox/颜色表保留以维持原生最小尺寸，7 个 Ink Variation 原样保留；`project.godot` 的 `theme/custom`、`theme/custom_font` 与窗口缩放规则均未改。普通未覆盖 Label 在 SceneTree 中已实测解析到 Bold、22、白字、黑影 `(-2,2)`、双描边 0。

**颜色与状态语义原则。**
- 默认文字主体纯白 `#FFFFFF`、纯黑不透明左下硬阴影；禁止右下/向上偏移、模糊投影、外发光、浮雕、多方向叠影或用黑色描边代替偏移阴影。
- 功能性颜色保留：伤害/恢复/警告/错误/成功、材料不足 `WARN_COLOR`、交互反馈红字、选中/可用状态色、反白选中底上的深字（如 `#191917` / `INK_DARK`）、道具提示与快捷栏既有语义色均保留；反白选中行的深色文字和深色警告一律单层无影无描边，恢复亮字后继承当前阴影。其余亮色功能文字默认带左下黑影，阴影透明度随文字状态透明度同步（淡入淡出、节点 `modulate` 原样保留）。非功能性的旧米白/灰白局部 `font_color` 与 `outline_size = 4/5/6` 覆盖已清理，由 Variation 白字黑影接管。
- 原生 Button/CheckButton 覆盖 Label 的颜色映射：默认 normal 为白字；显式局部亮色 normal（如反白标签灰白 `0.84`、交换金 `1.0,0.9,0.62`）保留。hover / focus / pressed 取原状态色，若亮度过暗（感知亮度 < 0.55，如旧主题暗橄榄 `0.6,0.54,0.25`）映射为同系亮暖金 `Color(1, 0.86, 0.42, 原透明度)`，亮色主题色（如修改器青色 `83daca`、浅青 `0.46,0.9,0.8` 或纯白）原样保留。disabled 若原色为半透明或亮色（如 `0.74` 灰白）原样保留，若为旧暗灰 `0.292`（不透明且亮度 < 0.45）用 `Color(1,1,1,0.55)` 并在覆盖 Label 上同步 `font_shadow_color.a = font_color.a`（适配 Label 上的 `font_color`/`font_shadow_color` 均为局部覆盖；原生 Button 字体颜色覆盖为 alpha 0 仅用于隐藏重复原生文字，业务读 `Button.text` 不受影响）。

**特殊控件局部适配（`UI/InkTextStyle.gd`）。** 原生 Button/CheckButton、LineEdit、TabBar 在 Godot 4.7.2 不支持 `font_shadow_color`/`shadow_offset_*` Theme 项，Label 与 `LabelSettings` 原生支持。`InkTextStyle` 为无静态节点引用、无每帧循环的静态辅助类，调用方以 `const InkStyle = preload("res://UI/InkTextStyle.gd")`（或编辑器扫描后的 `InkTextStyle`）调用：
- **Button / CheckButton**：保留原生 Button 节点、`Button.text`、图标、StyleBox、最小尺寸、焦点模式、信号与点击区域；在 Button 内挂唯一子 `Label`（名 `InkButtonTextOverlay`，`mouse_filter = IGNORE`、`focus_mode = FOCUS_NONE`、置顶绘制），按原生 Button/CheckButton 文字矩形算法计算 `position`/`size`（CheckButton 在右侧预留开关图标 + `h_separation` 空间），原生文字颜色与 `font_outline_color` 置 alpha 0、`outline_size` 置 0 避免重影；通过 `draw`/`resized`/`minimum_size_changed`/`theme_changed`/`toggled` 局部信号与动态 `.text` 修改处的 `refresh_button_style()` 同步（带重入锁与「值变化才写 Theme」收敛保护）。原生 `text` 为空且靠自定义子 Label 显示的按钮（如背包行、快捷槽、候选卡按钮）不叠空覆盖层。所有已适配按钮均提供 `remove_style_adapter()` 精确恢复原 Theme 覆盖、断开适配信号并释放覆盖节点。切换主操作文字按钮在场景脚本 `_ready()` 或动态创建处调用 `apply_button()`。
- **LineEdit**：原生节点保留输入/光标/选区/输入法/滚轮/剪贴板。非编辑态子容器 `InkLineEditOverlay`（`mouse_filter = IGNORE`、`clip_contents = true`）内 `InkText` Label（默认 `InkCompact` Medium `(-1,1)`）显示与 `line_edit.text` 相同的文字（空文字显示 `placeholder_text` 并取 `font_placeholder_color`），原生文字色临时置透明；进入编辑（`is_editing()` 或 `editing_toggled`）即隐藏展示 Label 并恢复原原生文字覆盖，退出编辑（含编程 `unedit()`、回车提交、焦点离开）在局部信号与 `draw` 中恢复展示。覆盖 Label 字体与原生编辑字体一致，保证点击光标定位字形不跳变。**批准例外**：编辑过程中使用原生无阴影文字以保证光标、选区和输入法稳定。`remove_style_adapter` 恢复原字体与颜色覆盖。
- **SpinBox**：经 `spin_box.get_line_edit()` 复用 LineEdit 适配（`InkCompact` Medium `(-1,1)`），显示字符串始终直接取 `line_edit.text`（SpinBox 已格式化的实际字符串，含小数位/前后缀，禁止由浮点重拼）；额外挂接 `spin_box.draw`（原生 SpinBox 在该通知内更新文本）以「值变化才写」局部刷新覆盖文字。加减按钮位于 LineEdit 右侧之外不被覆盖，步长/范围/精度/滚轮/静默同步逻辑不变。
- **TabBar / TabContainer**：对 `TabBar`（含 `TabContainer.get_tab_bar()`）适配；保留原生标题数据、字号/字体宽度计算、选中态、滚动按钮、隐藏/禁用标签和页面切换逻辑。原生标签字体色置透明、`outline_size` 置 0；子容器 `InkTabBarOverlay` 内按标签索引复用子 Label（修改器中 `InkBoldSmall` Bold `(-1,1)`，`OVERRUN_NO_TRIMMING` 左对齐避免 Bold 宽度略大于原生 Medium 宽度计算时出现多余省略号）。位置取 `get_tab_rect(i)` 与 `get_tab_offset()`，显隐同步隐藏/滚出标签，颜色同步 selected / hovered / disabled / unselected；hover 位置通过 `tab_bar.gui_input` 事件本地坐标记录于控件元数据并在 `mouse_exited` 清除。原生滚动箭头点击仍由 TabBar 处理（覆盖层不拦截输入）。
- **LabelSettings 与静态 Label**：静态 Label 优先在 `.tscn` 设 `theme_type_variation` 并移除冲突的 `font`/`outline_size`/`font_outline_color`/`font_shadow_color`/`shadow_offset_*` 局部覆盖；动态 Label 调 `InkTextStyle.apply_label()`（只清字体/阴影/描边覆盖，保留 `font_size`、`font_color` 功能色、对齐与换行）。`PlayerMenu` 的 `FactStyle`（`_orig_fact_settings`：Bold 24、`(-2,2)`、行距 14）与运行时 `_compact_fact_settings`（Medium 21、`(-1,1)`、行距 3）、`_compact_hint_settings`（Medium 18、`(-1,1)`、行距 2）均已在创建/赋值处配置，动态产出 Label 与切页重赋引用同一已配置资源，不重复新建 LabelSettings。
- **3D / 地图 / 进度条**：`BattleRoom.gd` 的 `Label3D` 实测 `text` 未设置为空字符串，仅作 `Fill` QuadMesh 预警 Shader 锚点，按批准要求连同 Shader 完全未改；`ExpeditionMap.gd` 无文字绘制，未新增文字或改图形；战斗 ProgressBar 的 `show_percentage = false` 未改。所有含文字控件的游戏 `.tscn` 均已纳入范围。烘焙文字排查：在用的 `CardInk.png` 与 `Arts/UI/button.png` 均无烘焙文字；`Arts` 内存在未被任何 `.tscn`/`.gd`/`.tres` 引用的旧数字贴图 `CostDigits/blue|green/0–9.png`（烘焙蓝/绿数字，当前不显示于游戏，未修改；若后续重新启用需另行评估替换）。

**B2 实际覆盖范围。** 已覆盖：主菜单、基地常驻提示与材料余额/出征确认弹窗、背包（战利品/消耗品/紧凑 `LabelSettings`/详情动态产出）、快捷四槽卡片、仓库（视图/分解/消耗品/空状态/动态行与 SpinBox）、医疗台（配方行/详情/材料表/数量输入/制作按钮）、武器双牌组与基地卡面、远征常驻提示与转存储物箱/卡牌工作台/结算三面板（胜利、失败、撤离重试与失败原因）、战斗 HUD 非 B1 按钮与剩余 B1 兼容文字（`Card.tscn`/`Card_Logic.gd`/`InteractionPrompt.tscn` 因已继承 B1 未改动）、开发修改器全部四类页（含 V05-A 51 项参数行、`↺` 按钮、TabBar/TabContainer、LineEdit、SpinBox、CheckButton 文字、只读指标与状态栏）、动态生成文字与拖拽预览 Label 创建处。卡牌 `Card.tscn` 隐藏未显示的 `TypeLabel` 保持 B1 原状未动。

**B2 验证记录（执行方证据，不替代负责人全局体验验收）。** 无头隔离专项 `Tests/Expedition/InkTextStyleTest.gd`（命令见 README/CODEMAP）实测 `INK_TEXT_STYLE_RESULT checks=258 failures=0`，0 `SCRIPT ERROR`；真实 Forward+ 窗口（Vulkan Forward+）隔离探针实测 `268/0` 并生成 66 张截图供执行方直接目检（目检后已按临时产物规则清理）：覆盖 15 类指定界面、`1280×720`/`1920×1080`/`2560×1440`/`1280×960` 四种物理窗口（按项目真实 `canvas_items` + `expand` 拉伸核对逻辑偏移整数不随物理分辨率放大）、亮底像素对分析确认左下偏移方向最高、卡面缩放目标 `0.7/0.9/1.0/1.2`（前 3 档实际 `0.70/0.90/1.00`，`1.2` 经既有自适应安全上限收敛为约 `1.10` 与 B1 一致）、LineEdit 真实 OS 剪贴板复制粘贴/中文/小数负数/全选删除/点击定位/placeholder/焦点进出、SpinBox 加减箭头真实点击与滚轮/前后缀格式化一致、TabBar 原生滚动按钮点击与悬浮/选中/禁用/隐藏状态、V05-A 修改器 51 项 SpinBox 文本一致与滑块实时预览及恢复默认、真实距离遇敌进战斗、真实权威胜利与真实鼠标点击确认按钮恢复探索。回归（均规范 CLI、隔离环境）通过：`CombatUITuningTest` 227/0、`ExpeditionLootTest` 902/0、`WarehouseTest` 504/0、`PlayerLoadoutTest` 682/0、`ContentCatalogTest` 205/0、`M01MapEncounterTest` 77419/0；默认存档与两套预设前后哈希/文件集合未变。所有自行启动的测试进程均退出，临时探针与截图在任务完成后删除。

**B2 已知边界与保留规则（全局文字已获负责人实机验收通过，以下技术边界持续保留）。** 原生 `Window` 边框标题栏文字（如 `ExpeditionConfirmation` 的窗口标题「进入远征」）由原生标题栏绘制、不支持 Label 偏移硬阴影，未做特殊覆盖；原生内置 `ColorPicker` 弹窗内部子控件未逐个做覆盖 Label（ColorPickerButton 本体无文字、颜色预览原样保留）；拖拽预览 Label 已在创建处接入 `apply_label`，未做 OS 级真实拖拽截图；输入验证经 Viewport 投递，未覆盖 OS 硬件鼠标手势与导出发布包。待负责人全局实机重点确认：各界面白字黑影在亮墙/火光/暗处可读性、按钮亮暖金 hover/focus 与半透明禁用白接受度、选中反显单层深字观感、修改器 14～18 号小字清晰度与下拉选择/输入/按钮手感，以及上述原生标题栏与编辑态输入例外的接受度。

### 3.6 基地漫画渲染与二维第一人称手部（V05-C / V05-D 已实施，待负责人实机验收）

**验收状态。** V05-B2 全局文字效果已获负责人实机验收通过（本节样式与参数未改）；V05-C 基地漫画渲染与 V05-D 基地二维左手已完成实施与执行方验证，**尚待负责人实机验收**，基地最终亮度、雾效、色彩与手部参数尚未固化。

**架构与生命周期（共享视觉组件，正式版与调试界面解耦）。** 新增场景局部表现组件 `Scripts/WorldVisual.gd`（`class_name WorldVisual extends Node`，`enum VisualProfile { EXPEDITION, BASE }`）。`Base.tscn/WorldVisual` 与 `ExpeditionSystem.tscn/WorldVisual` 各持有当前场景唯一 `RenderTuning` 实例并调用 `RenderTuning.initialize(world_root, world_environment, visual_profile)`。正式漫画视觉在调试与正式构建都初始化，不依赖 `RuntimeTuner` 节点存在；`RuntimeTuner` 仅在调试构建提供修改器界面，通过 `@export var world_visual` 复用同一 `RenderTuning`（不自行创建、不重复初始化 Compositor，退出时不 dispose 共享渲染实例，正式构建 `_ready()` 直接 `queue_free()`）。`WorldVisual` 初始化顺序在子节点 `PlayerVisual`（含 `FirstPersonHands.setup`）、`LanternController` 与 `WorldEnvironment` 就绪之后（场景子节点排列保证）；若晚于 `WorldVisual` 接入或等待信号，调试修改器通过 `is_initialized()` / `is_initialization_complete()` 与一次性 `visual_initialized(success)` 信号兼容三种状态（已成功、未完成、已失败），不使用固定延时或循环等待。退出场景树时 `WorldVisual._exit_tree()` → `dispose()` → `RenderTuning.dispose()` 幂等恢复原始 `Environment` 引用、原 `Compositor`、各实例 Surface Override、基地主光原属性与提灯调试光照基准，并解除 `node_added` 和 `tree_exiting` 订阅。

**基地漫画化与共享视觉算法。** 基地与远征共用同一 `Arts/Shader/Toon/StylizedToon.gdshader`、`addons/runtime_tuner/RenderTuning.gd` 参数与材质转换算法、`addons/runtime_tuner/ComicPostEffect.gd`（及 `ComicPost.glsl` 后处理算法）以及 `FirstPersonHand.gdshader` 手部环境混色算法。基地在 `Base.tscn` 中标记地面/墙体现有 `tuner_geometry` 沿用（Prefab 内 `Model`），并在设施 `testentrance`、`testcardeditor`（自身即 `MeshInstance3D`）、`Warehouse`、`DismantleStation`、`MedicalStation`（父节点，后代 `Visual` 去重）上标记 `tuner_geometry`；主光 `Lights/AreaLight3D` 标记 `tuner_base_light`。`world_root` 指向 `Base` 根，覆盖 `PlayerVisual`、`Field`、`Facility`、`Lights`、`WorldEnvironment` 等整个基地世界，只处理当前世界后代目标。UI、`CanvasLayer`、二维手部/火焰、灯光、碰撞体、交互 Area3D 与文字不参与 Toon 转换；透明、发光或自定义 `material_override`/专用 `ShaderMaterial` 保持原材质安全跳过。二维手部在 3D 后处理之后绘制且 `CanvasLayer layer = 0`，所有 `BaseUI`/F 提示（`layer=1` 以上）与修改器（`layer=120`）在其上方独立渲染，白墨文字与硬阴影不受后处理污染。

**基地独立 Environment 与初始视觉默认值来源。** 基地继续使用 `Arts/Theme/BaseEnvironment.tres`，远征继续使用 `Arts/Theme/ExpeditionEnvironment.tres`，两者不互换；运行时均复制各自独立 `Environment` 副本，退出恢复原资源引用且不写入共享 `.tres`。第一版初始来源：

| 内容 | 基地第一版默认来源 |
| --- | --- |
| Toon 算法、明暗分阶、阴影颜色/强度、高光与纹理参数 | 与远征正式默认一致（柔和五阶等） |
| 描边、色阶压缩、色彩分级、曝光等漫画后处理参数 | 与远征正式默认一致（开启；Forward+ 生效） |
| 手部环境混色算法与 17 项手部默认参数 | 共用 `FirstPersonHands.SETTINGS`（`hand_scale=0.60`、`hand_env=0.72`、`hand_floor=0.19`、`hand_warm=0.9` 等） |
| 环境光颜色、强度与环境光来源、雾效启用/颜色/密度/亮度、色调映射 | 基地原 `BaseEnvironment.tres`（底光取自黑色背景 `ambient_light_source=0`、普通雾关闭） |
| `Lights/AreaLight3D` 能量、颜色、范围、间接光与体积雾能量 | 基地场景原值（8.662、`#FFFFFF`、18.14、3.254、3.028） |
| 随身提灯基础光源与颜色/亮度/范围/衰减 | 基地现有 `LanternController`（`#FFC47C` 原色、1.75、7.2、0.85），真实光源状态仍由 `LanternController` 唯一持有 |
| 井道灯参数 | 基地不生成、不定义（远征保留 `shaft_energy`/`shaft_color` 共 66 项；基地 66−2+5=69 项） |

**基地主光调整与已知参数效果限制。** 修改器「渲染调整 → 基地灯光」子页含 5 项：`base_light_energy`（基地主光亮度，0～30 步长 0.05，默认 8.662）、`base_light_color`（基地主光颜色，默认白）、`base_light_range`（基地主光范围，0.5～60 步长 0.1，默认 18.14）、`base_light_indirect`（间接光强度，0～10 步长 0.05，默认 3.254，映射 `light_indirect_energy`）、`base_light_fog`（体积雾光照强度，0～10 步长 0.05，默认 3.028，映射 `light_volumetric_fog_energy`）。像素级实测：调高 `base_light_energy`（至 24）区域平均亮度从 0.1617 升至 0.4329，`post_exposure`（0.48→1.2）升至 0.2591，均实际影响画面。**限制（如实记录）：** ① 基地原 `ambient_light_source = 0`（背景光）且背景为纯黑，因此「光照 → 环境光颜色 / 环境光强度」在该配置下几乎无可见作用（实测设白/2.0 区域亮度差仅 0.0014），调整体明暗优先用 `base_light_energy` / `post_exposure`；② `base_light_fog` 已写入真实灯光属性，但基地原 Environment 未启用 `volumetric_fog_enabled`，故不产生可见体积雾光束（需另行批准启用体积雾资源）；③ 默认基地天花板方向纯黑背景、顶照 AreaLight 与弱底光下远处高墙偏暗（局部暖光与地砖分阶/描边清晰，高亮近灯处砖缝描边明显），是否提亮底光/雾效/曝光或改 `BaseEnvironment.tres` 留待负责人在修改器调参后决定，未擅改共享 `.tres`。

**基地二维第一人称左手与提灯同步。** 基地在既有 `PlayerVisual` 实例上启用 `use_hand_overlay=true`，配置 `use_sword_overlay=false`、`hide_hands_in_modal=true`；只加载 `LeftHandLantern.png` 与 `LanternFlame.png`（不加载 `RightHandSwordIdle/Attack.png`，右手贴图变量为 `null`），禁用右手持剑与一切基地攻击表现，`set_sword_pose` 安全返回 `false`。启用二维手部时只隐藏三维灯体模型节点（`LanternController.set_model_visible(false)` 控制 `motion_pivot`），真实 `OmniLight3D` 持续工作；二维火焰由 `set_lantern_state(lit, intensity)` 按真实提灯状态与强度驱动并挂在同一 `Motion` 节点下，与左手同一父级坐标系运动（呼吸、步态/冲刺摆动、水平/垂直转向惯性与回弹算法完全复用）。显隐规则：

| 状态 | 二维左手 | 二维火焰 | 三维灯体模型 | 真实世界光源 |
| --- | --- | --- | --- | --- |
| 自由探索/观察提示，提灯亮 | 显示 | 显示 | 隐藏 | 按真实状态运行 |
| 自由探索，提灯灭 | 显示 | 隐藏 | 隐藏 | 按真实状态运行（关） |
| 用户 `hand_enabled=false` | 隐藏 | 隐藏 | 恢复显示 | 按真实状态运行 |
| 任一基地设施/背包/消耗品/远征确认模态 | 隐藏 | 隐藏 | 保持隐藏（不改 `hand_enabled`） | 按真实状态运行 |
| 模态关闭 | 按 `hand_enabled` 恢复 | 按真实提灯状态恢复 | 按 `hand_enabled` 恢复 | 按真实状态运行 |
| 打开开发修改器 | 保留当前显示 | 按真实提灯状态显示 | 按当前设置 | 保留真实状态 |

**开发修改器在基地与远征的区别。** 基地实例 `RuntimeTuner.visual_only=true`，一级分类为「场景渲染」「第一人称」「界面」（仅文字样式），渲染子页为卡通着色、光照、基地灯光、雾效、描边、色阶、色彩，无井道灯参数，不显示「玩家数据」「战斗 UI 调整」；继承 V05-B2 Ink 文字适配、拖窗、暂停/鼠标/焦点恢复与反引号快捷键。远征 `visual_only=false`，按 §3.4 的六类下拉导航组织，V05-A 51 项战斗 UI 参数、井道灯、遇敌/战斗开关不变。基地由 `Base._refresh_visual_tuner_access()` 根据 `_modal`、`_entry_requested`、`GameManager.is_scene_transition_pending()` 与 `_base_initialized` 同步 `set_open_allowed()` 实现双向互斥；修改器打开时 F/Tab/点击不穿透，暂停与鼠标焦点关闭时恢复进入前原状态。

**视觉预设路径与隔离。**

| 场景 | 默认路径 | 版本与内容 | 启动加载与恢复默认 |
| --- | --- | --- | --- |
| 远征 | `user://debug/render_tuning.cfg` | Version 3，66 项（含井道灯、17 项手部、后处理/环境），兼容 v1（24 项）/v2（49 项）迁移 | 仅调试构建自动加载合法预设；正式版使用正式默认。恢复默认重置当前预览不改磁盘 |
| 基地 | `user://debug/base_render_tuning.cfg` | Version 1，69 项（不含井道灯，含 5 项 `base_light_*` 与 17 项手部），`[render]` 下 `version=1`、`profile="base"`、`values={...}` | 仅调试构建自动加载；缺失/损坏/版本或 profile 不符/缺字段/越界/类型非法时不部分应用并保留当前或正式默认。恢复默认恢复基地原灯光/环境与正式视觉/手部默认且不删除磁盘预设 |

两套视觉预设与 `combat_ui_tuning.cfg`（v1，51 项）及玩家存档互不读写；预设只保存纯视觉数值与颜色/布尔参数，不保存模态、位置、朝向、战斗或玩家状态。`TuningPreset` 保留原 `PATH`/`VERSION` 与 `save_preset`/`load_preset` 兼容接口，新增 `BASE_PATH`/`BASE_VERSION` 与基地专用读写/路径版本查询方法。正式构建从不自动加载调试预设。

**正式版与调试版验证范围（执行方证据，不替代负责人验收）。**
- 持久专项 `Tests/Expedition/BaseVisualIntegrationTest.gd`：规范隔离 CLI 无头实测 `359/0`（0 `SCRIPT ERROR`、退出 0 泄漏报告），真实 Forward+ 窗口实测 `360/0`。覆盖 WorldVisual 幂等/缺失依赖/重复环境归属/后处理生命周期与恢复、地面墙体设施 Toon、5 项主光参数与默认恢复、特殊材质保护、异世界隔离、二维左手/无右手素材/提灯与模型同步/运动与惯性/窗口等比/关闭重开、6 模态与消耗品页/F 提示显隐、`hand_enabled=false` 往返、修改器两类/滑块/数值/颜色/拖窗/反引号/不穿透/模态互斥/原暂停恢复、基地 v1 预设 20+ 类损坏与越界拒绝和回滚、无 RuntimeTuner 实例独立运行与晚初始化信号接入、远征 66 项与 v1/v2/v3 兼容、4 类修改器 51 项保留，以及一次完整真实玩法切换（真实入口确认→距离遇敌→接近/战斗右手与攻击表现→权威胜利→真实 L 返回基地）加共 3 轮 Base↔远征往返弱引用释放核对。
- 真实 Forward+ 画面探针（Vulkan，RTX 4060 Laptop，截图目检后按规则清理）：基地出生、关闭后处理对照、5 设施与明暗区/近墙提灯照明、静止/行走/冲刺/转向、熄灯无残留火苗、明暗背景手部混色、F 提示同框、仓库/背包模态手部隐藏、修改器「基地灯光」与右侧「手部调整」页同框，以及远征探索左手、真实遇敌接近右手、战斗持剑、挥剑攻击特效、胜利返回基地均观察通过。像素测量确认主光/曝光调参实际提亮画面，白字黑影与 UI 均未被后处理污染。
- 多分辨率：实际物理窗口 `1280×720`、`1600×900`、`1920×1080`、`2560×1440`（逻辑均 `1920×1080`）与非 16:9 `1280×960`（逻辑 `1920×1440`，`canvas_items` + `expand`）截图目检与手部等比/火焰画布位置检查通过，5 种实际窗口尺寸均与请求一致。
- 帧时间参考：未开垂直同步、`Engine.max_fps=0` 的同机位预热测得主循环帧间隔均值约 1.11 ms（无 `WorldVisual` 旧三维基地基线）与约 1.00 ms（默认漫画基地），差异在测量噪声内；该方法测得为主循环帧间隔而非纯 GPU 管线耗时，未取得 GPU timestamp 数据，不作 GPU 性能提升或下降断言。
- 正式版验证：使用已安装 Windows release 模板（未改 `export_presets.cfg`，临时导出路径验证）导出正式包，`OS.is_debug_build() == false` 且 Forward+ Vulkan 非无头运行实测：`RenderTuning`/`ComicPostEffect`/`TuningPreset`/`StylizedToon`/后处理 `.glsl` 导入资源/手部贴图/两套 Environment 均在 PCK 中加载存在；基地与远征均**无 `RuntimeTuner` 节点**而 `WorldVisual` 正常初始化、漫画后处理 `post_process=true`、Toon 表面生效、二维左手正常且三维模型隐藏；在隔离 `user://` 预置伪 `base_render_tuning.cfg`/`render_tuning.cfg` 后正式版仍使用正式默认 `hand_scale=0.6`（忽略调试预设），反引号不打开面板不暂停，场景往返重进正常；正式版截图已目检确认漫画画面与手部实际渲染。正式包导出与实跑中观察到**既有**导出内容问题（与 README 验证边界一致）：`AllCardData`/`AllWeaponData` 加载数为 0，导致新档初始武器配置失败并显示「基地材料读取失败」，故正式包内跨场景使用 `change_scene_to_file` 验证视觉生命周期而非完整存档出征结算链；该既有导出内容问题不属于本批范围，仍需后续专项处理。

**尚待负责人确认。** 基地最终环境底光/雾效/主光亮度与色彩后处理参数（暗墙上部偏黑是否接受或提亮）、基地二维左手正式构图微调，以及上述 `ambient_light_*` 与 `base_light_fog` 在基地当前 Environment 下作用受限的取舍；负责人调参确认后再另行批准是否固化到正式默认值或 `BaseEnvironment.tres`。B2 原生 `Window` 标题栏与 LineEdit 编辑态原生文字等已知文字边界规则维持不变。

## 4. 统一验收方法

| 机位或操作 | 看什么 |
| --- | --- |
| 初始房出生点，正视升降梯 | 对照踏板、立柱、背墙门洞与提灯，检查是否一眼分出前中后景 |
| 升降梯侧面，面对储物箱 | 对比受光木板与暗部铁件，检查储物箱轮廓、交互提示与阴影 |
| 普通房门两侧，转身回望 | 检查漏光、薄雾断层、远处细节与门前威胁的可辨性 |
| 静止、行走、奔跑、抬头、低头 | 检查火焰穿模、闪烁、镜头遮挡和笔触漂移 |
| 基地与远征，反复开关背包和牌组 | 比较世界环境、白字、卡面、焦点与返回游戏后的画面 |
| 撤离、返回基地、再次出征 | 检查环境资源归属、灯光数量、旧节点残留和交互恢复 |

**比较条件。** 使用同一地图、相机变换、视场、分辨率与渲染后端。静帧对照时在临时验证实例固定闪烁相位或亮度，动态验收时恢复。分别看 1920×1080 和 1280×720。每次只改一组变量，保留可解释的前后差异。截图按仓库规则临时使用。

**性能。** 1080p、60 FPS 为候选目标。相同硬件和机位预热后，比较帧时间中位数、较慢的 5% 帧和可取得的 GPU 时间。记录分辨率、帧率上限、垂直同步和阴影状态。无法取得 GPU 数据时明确缺口，不从截图估算性能。

**维护。** 负责人决定创作方向与最终视觉接受。主 agent 编写任务、复核差异、独立验证，按反馈在对应章节原位修订。执行 agent 在批准的批次范围内实施和自检。技术验证通过后仍须区分已实测与负责人已接受。当前交接统一更新到 README，不在此追加任务流水或保存临时报告。
