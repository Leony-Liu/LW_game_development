# CODEMAP

## 0. Purpose and usage

This is the repository navigation map for developers and agents. Use it before a broad repository search: locate the likely implementation files here, then inspect those real files. Real workspace files override this document. This file does not define gameplay rules, architecture rules, milestone status, or production scope.

早期核对日期为 2026-10-28，以下按任务局部维护。当前导航包括武器双牌组、玩家存档、主菜单、Base 设施 E/确认/编辑、远征 L 和开门战斗；P 临时入口已移除。未重做全仓审计；早期 52 脚本/22 场景/12 资源仅是历史基线，不是当前总量。逻辑证据与历史记录见 `Docs/ARCHITECTURE.md` 第 12 节。`[LIVE]` 表示保存接线，`[SOURCE]` 表示源码证据，均不代表视觉验收。

```text
task
-> Docs/CODEMAP.md
-> relevant Docs/ARCHITECTURE.md or Docs/GAME_DESIGN.md section when needed and present
-> real files
-> targeted search only if necessary
```

## 1. Project entry points

| Entry | Class / attachment | Primary role | Inspect when |
| --- | --- | --- | --- |
| `project.godot` | Godot project configuration | Main scene, Autoloads, input map, plugins, project settings | Any entry-point, global-service, configuration, or input task |
| `MainMenuSystem/MainMenu.tscn` | Root `MainMenu`; `MainMenu.gd`, `Control` | Configured main scene (`uid://cu8ebs30en5qs`); Start/Quit buttons | Start calls GameManager; Base normally, fresh Expedition on interrupted-session marker |
| `BaseSystem/Base.tscn` | Root `Base`; `Node3D`, `BaseSystem/Scripts/Base.gd` | Field, 4 facilities (testentrance, testcardeditor, Warehouse, DismantleStation each with InteractionArea), PlayerVisual, BaseUI | Nearest Area3D target + E opens confirmation/editor/warehouse/dismantle; ESC restores control; only entrance confirm calls GameManager.start_expedition() |
| `Scripts/GameManager.gd` | Autoload `GameManager`; `Node` | Application flow and save-before-transition coordination | `start_game()`, `start_expedition()`, `return_to_base()`, death return and recovery |
| `Scripts/SaveManager.gd` | Autoload `SaveManager`; `Node` | Save slots, module registry, checked JSON I/O | Atomic file commit; bool operation results; legacy BattleSaveModule remains inactive |
| `PlayerLoadoutSystem/player_loadout_system.gd` | Autoload `PlayerLoadoutSystem`; after static databases | Player persistence and warehouse Entry | open_profile, weapon/warehouse snapshots, dismantle preview/commit, deck handoff and marker, expedition block reason |
| `PlayerLoadoutSystem/warehouse_contracts.gd` / `warehouse_calculator.gd` | RefCounted contracts and Manager-owned calculator Component | WarehouseSnapshot / MaterialView / Dismantle Request-Preview-Result; checked math, weight, preview, apply, and candidate warehouse `merge_loot()` |
| `Scripts/Content/ContentCatalog.gd` | Autoload `ContentCatalog` | Official read-only CSV definitions | Material and loot queries, initialization state |
| `Scripts/CardData/AllCardData.gd` | Autoload `AllCardData`; `Node` | Loads `CardData` resources by ID | Card lookup, card database, persistent card construction |
| `Scripts/WeaponData/AllWeaponData.gd` | Autoload `AllWeaponData`; `Node`, after `AllCardData` | Validates and indexes static `WeaponData` | Two starting arrays; testweapon 3001; missing optional card references warn and skip during creation |
| `Scripts/EnemyData/AllEnemyData.gd` | Autoload `AllEnemyData`; `Node` | Loads `EnemyData` resources by ID | Enemy lookup, map enemy assignment, battle entity setup |
| `ExpeditionSystem/ExpeditionSystem.tscn` | Top-level root; `ExpeditionSystem/Scripts/expedition_system.gd` Entry | Expedition assembly and application-facing boundary | Expedition, World/Battle composition, or saved node-reference wiring |
| `ExpeditionSystem/Scripts/expedition_system.gd` | Root Entry; `ExpeditionSystem` | Typed initialization, terminal queries, extraction settlement, rejection and return retry, failure abort, and outward signals | `GameManager` to Expedition boundary; see `Docs/SYSTEM_REGISTRY.md` |
| `ExpeditionSystem/Scripts/ExpeditionInitializationRequest.gd`, `ExpeditionInitializationResult.gd`, `ExpeditionExtractionRequestedEvent.gd`, `ExpeditionExtractionRejectionRequest.gd`, `ExpeditionExtractionSettlement.gd` | Typed public contracts | Initialization, extraction event, and box-loot candidate result payloads | Application-level Expedition calls/events |
| `ExpeditionSystem/Scripts/ExpeditionLootContracts.gd` | Runtime data contracts (`ExpeditionLootView`, pickup preview, container view, placement request) | Formal loot display, F preview, placement and UI snapshots | Loot pickup, cargo display, PlayerMenu, ConversionStoragePanel |
| `ExpeditionSystem/Scripts/ExpeditionManager.gd` | Attached to `ExpeditionManager`; `Node` | Expedition-level World/Battle/loot coordination and development layout | Explore/Battle handoff, cargo display, F pickup, extraction settlement, map loot placement |
| `ExpeditionSystem/BattleSystem/BattleSystem.tscn` | Root script `BattleManager.gd` | Resident battle subsystem assembly | Battle scene wiring and subsystem ownership |
| `tools/godot_cli.ps1` | PowerShell wrapper | Canonical Godot 4.7.2 CLI entry point | Automated parse, load, editor, or targeted scene validation |

Configured Autoloads in `project.godot`:

```text
GameManager      -> Scripts/GameManager.gd
SaveManager      -> Scripts/SaveManager.gd
ContentCatalog   -> Scripts/Content/ContentCatalog.gd
AllCardData      -> Scripts/CardData/AllCardData.gd
AllWeaponData    -> Scripts/WeaponData/AllWeaponData.gd (after AllCardData)
AllEnemyData     -> Scripts/EnemyData/AllEnemyData.gd
PlayerLoadoutSystem -> PlayerLoadoutSystem/player_loadout_system.gd (after static databases)
godot_mcp_runtime -> development infrastructure, not gameplay ownership
```

### 官方材料与战利品

- 编辑 [materials.csv](../Content/Core/materials.csv)、[loot.csv](../Content/Core/loot.csv)、[loot_yields.csv](../Content/Core/loot_yields.csv)。UTF-8，表头按名称匹配。局部 ID 使用小写英文开头，后接小写英文、数字或下划线。单件重量和每项产量必须是正整数。图标可空，非空时相对 `Content/Core/`。
- `Scripts/Content/ContentID.gd` 解析 `namespace:type/local_id`。例如 `core:loot/wooden_bowl`。本批只加载 core，跨包语法不代表已启用第三方包。
- `Scripts/Content/ContentLoader.gd` 先校验三张表，再构建同目录下 `MaterialDefinition.gd`、`LootDefinition.gd` 的内存实例。启动时 `ContentCatalog` 只发布完整目录。修改 CSV 后重启游戏。保留 CSV 的 Keep 导入设置及 `export_presets.cfg` 的原始文件包含规则。
- 正式战利品由 `ExpeditionSystem/Scripts/ExpeditionLootContracts.gd` 在展示、放置与 UI 间传递独立视图。`ExpeditionManager` 从 Entry 注入的 `ContentCatalog` 定义生成视图、校验 ID 与重量；`ExpeditionLootCargo` 使用完整 `StringName` 与整数实例 ID，不读取旧原型目录。
- 初始房开发验证摆放由 `ExpeditionManager.enable_test_loot_layout` 控制，仅在调试构建且开关启用时按木材、铁、精钢、皮革、布料、混合产出分组，每种 20 种正式战利品各一件。每张新地图至多摆一次；发布构建不生成测试物品。
- 旧远征入口 `Scripts/ExpeditionItemData/ExpeditionItemCatalog.gd`、`ExpeditionItemData` 与 `Tests/Fixtures/ExpeditionItems/` 仅保留旧原型/测试夹具，不再由 Expedition 加载或生成。不要将正式配置复制到旧目录。

### Current input routes

| Input | Source and route |
| --- | --- |
| E / `interact` in Base | `project.godot` → `BaseSystem/Scripts/Base.gd`; proximity to one of 4 facilities, nearest target only; entrance confirm checks get_expedition_block_reason() before GameManager.start_expedition(); Esc closes warehouse/dismantle in _input |
| Tab / `toggle_weapon_deck_viewer` | Physical Tab → active Base or ExpeditionManager `_input()` before GUI focus traversal; shared WeaponDeckEditor COMBAT_VIEW, Tab / ui_cancel / close button closes; EDIT remains open on Tab |
| M / `toggle_expedition_map` | Physical M → ExpeditionManager `_input()`; toggles ExpeditionMap only in idle EXPLORE; no Esc shortcut; mutually exclusive with the deck viewer |
| P / `start_expedition` | Legacy InputMap declaration remains, but no active gameplay input handler was found; it does not create a return/extraction bypass. Use the Base entrance facility |
| E / `interact` at initial-room extraction facility | WorldManager's shared nearest-target dispatch → ExtractionFacility → BattleRoom → RoomSet → WorldManager → ExpeditionManager.request_extraction() → GameManager; via ExpeditionSystem. See settlement and retry below |
| F / `pickup_loot` at loot pickup | `WorldManager._unhandled_key_input()` queries the nearest valid `LootPickup`; `ExpeditionManager._refresh_loot_preview()` supplies the formal preview + current carried weight; F emits the pickup intent and only successful `try_add_loot()` claims/removes the item |
| E / `interact` at conversion storage | WorldManager's nearest-target dispatch → `ConversionStorageFacility` → `conversion_storage_requested` → `ExpeditionManager._on_conversion_storage_requested()` opens `ConversionStoragePanel`; single-instance drag or deposit-all only submits intent to cargo |
| L / `return_to_base` | Development only: `OS.is_debug_build()` guards the Expedition input/eligibility and `GameManager.return_to_base()`; retains saved debug return, explicitly performs no extraction reward settlement; release cannot use this shortcut |
| F / `combat_draw_to_full`, Space / `combat_advance_time` | `project.godot` → `BattleManager._unhandled_input()`; battle input gates remain owned by BattleManager |
| WASD / mouse / Shift / Esc | Shared `PlayerController.gd` and `HeadController.gd` in `PlayerVisual.tscn`; Base has no separate movement implementation |
| E door / workbench / storage interaction | `WorldManager._unhandled_key_input()` reuses `interact`; nearest valid door/facility/storage, path tie-break, one consumed press. Managed Door/ExtractionFacility disable local E listeners; standalone legacy paths remain. Workbench itself has no E listener |

## 2. Task routing / Fast lookup

Task 5C interaction: `WorldManager.update_interaction_targets()` / `get_active_interaction_target()` / `_unhandled_key_input()` query original DoorSet/RoomSet instances; `update_extraction_interaction()` remains a compatibility wrapper. Workbench signal route: CardWorkbenchFacility → BattleRoom.workbench_requested → RoomSet.workbench_requested → WorldManager.workbench_requested → ExpeditionManager._on_workbench_requested → open_workbench(). Facility Prompt Label3D is `E - 使用工作台`, enabled only for the selected valid real-player target. `DoorSet.configure_interaction_player()` / `Door.configure_interaction_dispatch()` and ExtractionFacility.set_external_interaction_dispatch() remove duplicate input dispatch inside the Expedition. No new global manager or registry.

Task 5B placement: `WorldGenerator.generate()` / `_populate_enemies_and_types()` reserve one non-initial safe room before regular enemy configuration (minimum rooms = boss_count + 2). `WorldManager.init_map()` requires `RoomSet.generate_workbench_facilities(1)` after rooms/doors assemble. `RoomSet.get_eligible_workbench_rooms()` filters authoritative RoomData and registered scene identity; optional RNG and nonreplacement multi-count selection, completed-batch guard. `BattleRoom.tscn/WorkbenchFacilityMount` (central floor-top marker) + `BattleRoom.place_workbench_facility()` / `get_workbench_facility()` own the original facility scene. No discovery writes, E, prompt or UI wiring.

Task 5A workbench facility: `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/CardWorkbenchFacility.tscn` and `RoomSystem/Scripts/CardWorkbenchFacility.gd`. Independent Node3D, nonblocking primitive table, player-layer Area sphere radius 1.5 (layer 0/mask 1). Endpoint: configure_interaction(player, enabled), is_player_in_range(player), request_interaction() → interaction_requested. Disabled by default; no E listener, room placement, UI creation or save. Future Task 5C must route intent through the owning world/expedition coordinator to ExpeditionManager.open_workbench().

Task 4B workbench UI: `ExpeditionSystem/UISystem/CardWorkbench.tscn` + `UISystem/Scripts/CardWorkbench.gd`, persistent at `ExpeditionSystem/UISystem/CardWorkbench`, exported to ExpeditionManager. Open/close via `ExpeditionManager.open_workbench()` / `close_workbench()` (existing World exploration modal). Fixed 3 original `Card.tscn` instances use `CardLogic.display_card_data(CardData)` without instances/UIDs. Workbench child DeckEditor instances the existing WeaponDeckEditor scene for delete-confirm/adjust flows; Tab's original viewer remains independent. No facility/E input or save integration.

Task 4A shared editor: `BaseSystem/UI/Scripts/WeaponDeckEditor.gd::setup_editor(weapon, mode, workbench_session)` binds the exact expedition weapon and its matching existing session. Modes: EDIT (legacy Base intent route), EXPEDITION_EDIT (existing CardContainer.transfer_to), EXPEDITION_DELETE_SELECT (typed card_selected_for_deletion only), COMBAT_VIEW (legacy open_combat_view). `get_weapon_instance()` / `refresh_weapon()` expose current context/refresh; `DeckType` maps to session deck IDs via `deck_id_for_type()`. `WeaponDeckCard.gd` adds left-click selection while disabling transfers in selection mode. One scene, no persistence or confirmation UI; lifecycle is validated against the session and callbacks disconnected on close.

Task 3B workbench business: `Scripts/RefCounted/CardWorkbenchSession.gd` → initialize(weapon, wallet, generator), begin_draw(), choose_card(index), delete_card(exact_instance, "combat_deck"/"reserve_deck"), get_pending_offer()/has_pending_offer(), get_weapon_instance(), clear(). Owned by ExpeditionPlayerData.get_workbench_session(); ExpeditionManager.get_workbench_session() exposes the same session. Player-data initialization now requires an injected pool Callable (manager supplies AllCardData.get_card_pool); Wallet.can_add_soul() is read-only refund preflight. Pending offers survive UI closure; 3 Soul draw, 1 Soul deletion refund, no saves. Future WeaponDeckEditor reuse must use expedition weapon and owner, bypassing Base persistence; no UI/facility added.

Task 3A card offers: `Scripts/CardData/AllCardData.gd::get_card_pool()` returns valid positive-ID CardData references, deduplicated by object identity. `Scripts/RefCounted/CardOfferGenerator.gd` takes the pool Callable and optional seeded RNG; `generate_offer()` returns exactly 3 independent uniform draws with replacement, or an empty typed array on failure. Example: `CardOfferGenerator.new(Callable(AllCardData, "get_card_pool"))`. No extra provider, instances, UIDs, payments or workbench UI.

Task 2 enemy Soul rewards: `Scripts/Resource/Enemy/R_EnemyData.gd` exports `soul_reward=2` (existing 1001/1002 inherit default). `ExpeditionSystem/Scripts/ExpeditionManager.gd` captures the active encounter reward, receives existing `BattleManager.battle_ended(bool)`, and calls `settle_active_encounter_reward()` → `add_soul()` → ExpeditionWallet. Encounter-local claim guard prevents duplicate/reentrant credit; zero is settled silently, invalid/defeated/aborted encounters give nothing. No reward UI, physical loot or persistence.

| Task / concern | Read first | Then inspect | Notes |
| --- | --- | --- | --- |
| Main scene / Autoloads / input map | `project.godot` | Referenced scene or Autoload script | Main scene is UID-backed; verify both config and scene |
| Main menu / application or Base <-> Expedition flow | `Scripts/GameManager.gd` | `MainMenuSystem/MainMenu.gd`, `PlayerLoadoutSystem/player_loadout_system.gd`, `BaseSystem/Base.tscn`, `BaseSystem/Scripts/Base.gd` | Normal Start enters Base; interrupted Start directly creates Expedition; entrance E confirmation uses start_expedition(); direct Editor expedition receives same handoff |
| Base facilities / warehouse / weapon deck editor | `BaseSystem/Scripts/Base.gd`, `BaseSystem/UI/BaseUI.tscn`, `BaseSystem/UI/WarehousePanel.tscn` | `BaseSystem/UI/WeaponDeckEditor.tscn`, `BaseSystem/UI/Scripts/WeaponDeckEditor.gd`, `BaseSystem/UI/Scripts/WeaponDeckCard.gd`, `BaseSystem/UI/Scripts/WeaponDeckRegion.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn`, `Scripts/RefCounted/CardContainer.gd` | Base submits transfer requests; separated upper combat grid and lower horizontal reserve row; adapter reuses CardLogic.display_instance with presentation_only; UID preserved, successful transfers commit immediately |
| Read-only Combat Deck in Base / Expedition | `BaseSystem/UI/Scripts/WeaponDeckEditor.gd`, `BaseSystem/Scripts/Base.gd`, `ExpeditionSystem/Scripts/ExpeditionManager.gd` | `BaseSystem/UI/BaseUI.tscn`, `ExpeditionSystem/ExpeditionSystem.tscn/UISystem/DeckEditor`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `Scripts/GameManager.gd` | One shared scene; open_for_edit / open_combat_view / close_editor; World begin/end_exploration_modal coordinates PlayerVisual; GameManager.is_scene_transition_pending reads the existing transition gate |
| Expedition lifecycle / World <-> Battle coordination | `ExpeditionSystem/Scripts/ExpeditionManager.gd` | `Scripts/RefCounted/ExpeditionPlayerData.gd`, `ExpeditionSystem/ExpeditionSystem.tscn`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | GameManager supplies persistent weapon source; ExpeditionPlayerData owns independent clone; each encounter uses latest expedition combat snapshot; victory continues exploration, death/return notify GameManager |
| Independent expedition weapon / deep copy | `Scripts/RefCounted/ExpeditionPlayerData.gd` | `Scripts/RefCounted/WeaponInstance.gd`, `Scripts/RefCounted/CardContainer.gd`, `Scripts/RefCounted/CardInstance.gd`, `ExpeditionSystem/Scripts/ExpeditionManager.gd` | initialize_from_weapon / clone / clear; separate weapon, containers and cards; preserve UID/order/capacity/modifiers and static template references; no save or settlement |
| Persistent player / battle input | `PlayerLoadoutSystem/player_loadout_system.gd` | `Scripts/RefCounted/WeaponInstance.gd`, `Scripts/RefCounted/CardContainer.gd`, `PlayerLoadoutSystem/player_profile_save_module.gd`, `ExpeditionSystem/Scripts/ExpeditionManager.gd` | WeaponInstance owns ordered combat/reserve containers; only combat goes to Battle; ExpeditionManager Inspector supplies current combat attributes |
| Initial weapon and warehouse limit / authored starting references | `Scripts/NewGame.tres`, `Scripts/Resource/NewGameConfig.gd` | `Scripts/GameManager.gd`, `PlayerLoadoutSystem/player_loadout_manager.gd`, `Scripts/WeaponData/Weapons/testweapon.tres` | initial_weapon_id 3001 and initial_warehouse_limit_grams 10000 (dev test); used for new profile and v1 fill, never reset v2 warehouse capacity |
| Map generation | `ExpeditionSystem/WorldSystem/Scripts/WorldGenerator.gd` | `Scripts/MapBlueprint.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd`, `Scripts/EnemyData/AllEnemyData.gd` | `generate()` returns `rooms` and `doors` dictionaries |
| Discovery map / physical room occupancy | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/BattleRoom.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd` | `BattleRoom.tscn/RoomEntryArea`, `RoomSet.gd`, `ExpeditionSystem/Scripts/ExpeditionManager.gd`, `ExpeditionSystem/UISystem/ExpeditionMap.tscn`, `ExpeditionSystem/UISystem/Scripts/ExpeditionMap.gd` | Actual player binding and origin-inside check → register_player_entered_room → discovered-only snapshot; player_room_coords is separate from the door/encounter target current_room_coords |
| World state / current room / encounter pre-flow | `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd` | `ExpeditionSystem/ExpeditionSystem.tscn`, `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/DoorSet.gd` | `WorldManager.mapdata` is the current runtime map container |
| Room data / encounter state | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/BattleRoom.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldGenerator.gd` | Resource fields hold enemy and room state |
| Room assembly | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/RoomSet.gd` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/BattleRoom.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/BattleRoom.tscn` | Builds room instances from `mapdata` |
| Door interaction / room transition detection | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Door.gd` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/DoorSet.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/Door.tscn` | Door signals relay upward to `WorldManager` |
| Exploration movement / camera | `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerVisualManager.gd` | `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerController.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/HeadController.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/CameraBobMount.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/DebugFreeCamera.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn` | Use the `PlayerVisual/` implementation, not the obsolete standalone debug scene |
| First-person lantern presentation | `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/Lantern.tscn` | `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/LanternController.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/oil_lantern_001_production.tscn`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerVisualManager.gd` | PlayerVisual forwards head pitch and movement; separate gravity and motion pivots move model and light together, while `set_lit(enabled)` controls lighting |
| Combat feedback / action completion | `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | `ExpeditionSystem/Scripts/ExpeditionManager.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/EnemyVisual/EnemyVisual.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerDamageFeedback.gd` | Battle tracks card exit and combat effect receipts before Timeline releases the next action |
| Battle lifecycle | `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | `ExpeditionSystem/BattleSystem/BattleSystem.tscn`, `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | `start_battle()` is the public start entry; `battle_ended` is the result signal |
| Prototype combat HUD | `ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn` | `ExpeditionSystem/BattleSystem/Scripts/CombatHUD.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`, `ExpeditionSystem/BattleSystem/BattleSystem.tscn` | Edit hierarchy/style in HUD scene; `BattleManager._refresh_hud()` supplies values to `CombatHUD.display_state()`; HUD has no gameplay-system references |
| Timeline / logical time | `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`, `ExpeditionSystem/Scripts/CombatAction.gd` | Owns `current_time`, `action_line`, and advancement state |
| Enemy AI | `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/EnemyAI.gd` | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`, `Scripts/Resource/Enemy/R_EnemyData.gd`, `Scripts/Resource/Enemy/R_EnemyAction.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | Converts `EnemyAction` resources to `CombatAction` |
| Entity initialization / action execution | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd` | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/CombatEntity.gd`, `ExpeditionSystem/BattleSystem/Scripts/EntityData.gd`, `ExpeditionSystem/Scripts/CombatAction.gd` | Mediates entities, resources, AI, and action resolution |
| Attributes / damage / entity buffs | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/CombatEntity.gd` | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/AttributeSet.gd`, `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/Attribute.gd`, `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/AttributeBuff.gd` | Damage/shield handling begins in `apply_attribute_impact()` |
| Unified battle action payload | `ExpeditionSystem/Scripts/CombatAction.gd` | Producers: `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/EnemyAI.gd`; consumer: `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd` | Crosses cards/AI, Timeline, and entity resolution |
| Player card-play flow | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Logic.gd` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | UI requests; managers authorize and mutate state |
| Card pile state | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`, `ExpeditionSystem/BattleSystem/CardSystem/CardSystem.tscn` | Owns draw, hand, and discard piles |
| Battle-time card state | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardBuff.gd`, `ExpeditionSystem/Scripts/CombatAction.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | Mutable per-battle representation |
| Persistent card instance | `Scripts/RefCounted/CardInstance.gd` | `Scripts/Resource/Card/R_carddata.gd`, `Scripts/CardData/AllCardData.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd` | Carries `card_id`, `modifiers`, and `unique_id` outside active battle |
| Static card data | `Scripts/Resource/Card/R_carddata.gd` | `Scripts/CardData/AllCardData.gd`, `Scripts/CardData/Cards/` | `CardData` resource type and templates |
| Static weapon definitions / database | `Scripts/Resource/Weapon/R_weapondata.gd` | `Scripts/WeaponData/AllWeaponData.gd`, `Scripts/WeaponData/Weapons/` | id/name/description plus starting_combat_deck_card_ids / starting_reserve_deck_card_ids; testweapon 3001; initial selection in Scripts/NewGame.tres |
| Card buffs | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardBuff.gd` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | Runtime modifiers on individual cards or pending with `BattleManager` for the next attack |
| Enemy data | `Scripts/Resource/Enemy/R_EnemyData.gd` | `Scripts/Resource/Enemy/R_EnemyAction.gd`, `Scripts/EnemyData/AllEnemyData.gd`, `Scripts/EnemyData/EnemyDatas/` | Static enemy attributes and action pools |
| Formal loot pickup and storage | `ExpeditionSystem/Scripts/ExpeditionLootContracts.gd`, `Scripts/RefCounted/ExpeditionLootCargo.gd` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/UISystem/Scripts/ConversionStoragePanel.gd`, `BaseSystem/UI/Scripts/PlayerMenu.gd` | Full `StringName` IDs and integer instance IDs; `try_add_loot()`, `try_deposit()`, `try_deposit_instance()`, `try_deposit_all()`, `_deposit_instances()`, `_make_snapshot()`; F preview from `_cargo_display()` |
| Extraction settlement and retry | `Scripts/GameManager.gd`, `ExpeditionSystem/Scripts/expedition_system.gd` | `ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd`, `PlayerLoadoutSystem/player_loadout_system.gd`, `PlayerLoadoutSystem/player_loadout_manager.gd`, `PlayerLoadoutSystem/warehouse_calculator.gd` | `build_extraction_settlement()` copies storage `loot_quantities`; commit merges only box loot into warehouse, allows overweight, preserves materials/prototype_gold, clears active once; retry return never saves again |
| Save infrastructure | `Scripts/SaveManager.gd` | `Scripts/RefCounted/SaveModule.gd`, `PlayerLoadoutSystem/player_profile_save_module.gd` | Global format_version 1; PROFILE module schema v2 adds warehouse_loot and warehouse_limit_grams; migrate_save_data on load only, write-back verifies current schema; no room/battle checkpoint |
| Persistent player data | `PlayerLoadoutSystem/player_loadout_system.gd` | `PlayerLoadoutSystem/warehouse_contracts.gd`, `PlayerLoadoutSystem/warehouse_calculator.gd`, `PlayerLoadoutSystem/player_profile_save_module.gd` | open_profile(), get_warehouse_snapshot(), preview_dismantle(), dismantle_loot(), commit_extraction(), merge_loot(), get_expedition_block_reason(), get_weapon_snapshot(), transfer_card(), prepare_expedition() |
| Card UI visuals / interaction | `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Logic.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Interaction.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Animation.gd` | Scene owns UI composition; `RuntimeCard` owns battle card state |
| Automated Godot validation | `tools/godot_cli.ps1` | Target `.gd` / `.tscn` plus `project.godot` | Use the smallest targeted CLI check that proves the task |

### 2.1 内容任务的最小起点

先读本行的创建与消费文件，再按具体影响追入第 3 节；不默认修改整条系统链。就绪等级、所有权与限制统一见 ARCHITECTURE 第 7、10–12 节。

| 任务 | 先看 / 最小文件组 | 需要扩大范围时才追入 | 定位注意事项 |
| --- | --- | --- | --- |
| 新增/修改基础伤害卡 | `Scripts/Resource/Card/R_carddata.gd`、`Scripts/CardData/Cards/`、`ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd` | `Scripts/CardData/AllCardData.gd`；WeaponData 的两个 starting 数组 | 当前 7 模板；testweapon 3001 引用 5 Attack、2 Skill；已有存档不因新增模板补牌 |
| 新卡牌效果 / Buff | `Scripts/Resource/Card/R_cardeffect.gd`、`Scripts/CardData/CardEffect/E_NextAttackDamage.gd`、`ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd` | `ExpeditionSystem/Scripts/CombatAction.gd`、`ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`、`ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardBuff.gd`；单卡 Buff 再看 CardManager | `create_action()` 调用 `CardEffect.append_to_action()`；`next_attack_buffs` 由 BattleManager 在行动结算时授予、消费及清理；牌面和出牌共用运行时费用与资源类型，Attack 支付 stamina（绿色），Skill / Power 支付 mana（蓝色） |
| 新增/修改敌人及行动 | `Scripts/EnemyData/EnemyDatas/`、`Scripts/Resource/Enemy/R_EnemyData.gd`、`Scripts/Resource/Enemy/R_EnemyAction.gd` | `Scripts/EnemyData/AllEnemyData.gd`、`ExpeditionSystem/BattleSystem/CombatSystem/Scripts/EnemyAI.gd`、`ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd` | 行动为敌人 .tres 子资源；attack / 自身 shield 可消费，skill 为空；time_cost > 0、cooldown >= 0，人工检查权重/唯一 action_id |
| 修改地图参数 / 房间 / 遭遇 | `ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres`、`Scripts/MapBlueprint.gd` | `ExpeditionSystem/WorldSystem/Scripts/WorldGenerator.gd`；房间外观从 `ExpeditionSystem/WorldSystem/RoomSystem/BattleRoom.tscn` 与 `Prefab/`；遭遇从 `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd` 与 RoomData | 当前单一房间场景，只有 INITIAL/NORMAL、单 enemy_id；Boss 配额需 level 2 模板，现无此模板；设施房不是已存在入口 |
| 修改伤害结算 / 排期 / 时间 | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/CombatEntity.gd`、`ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`、`ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`、`ExpeditionSystem/Scripts/CombatAction.gd` | apply_attribute_impact / execute_action / receive_card / notify_action_finished；先核对 GAME_DESIGN 时机，不用 Tween 改逻辑时间 |
| 添加/替换战斗反馈 | `ExpeditionSystem/WorldSystem/RoomSystem/EnemyVisual/EnemyVisual.tscn` 与 `EnemyVisual.gd`；玩家反馈为 `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerDamageFeedback.gd` 与 `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn` | 新事件才追 `ExpeditionSystem/Scripts/ExpeditionManager.gd`、WorldManager、BattleManager | 保留 bool 启动结果、完成/取消 Callable 与 execution_id/effect_id；保持 EnemyRoot、碰撞与属性不受表现控制 |
| 修改 HUD / 卡牌表现 | `ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn`、`ExpeditionSystem/BattleSystem/Scripts/CombatHUD.gd`；单卡从 `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn` | 新快照字段再看 BattleManager._refresh_hud；手牌布局看 `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`；交互/动画看 `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/` | HUD 只收值；卡牌保留 Visuals、导出控件与离场完成通知；行动预览用 action_instance_id |
| 修改玩家输入 / 远征状态 | `PlayerLoadoutSystem/player_loadout_system.gd`、`Scripts/RefCounted/ExpeditionPlayerData.gd`、`ExpeditionSystem/Scripts/ExpeditionManager.gd` | `ExpeditionSystem/ExpeditionSystem.tscn` 的玩家战斗属性配置；WorldManager / BattleManager 只在边界变化时检查 | GameManager 传来源武器供远征独立复制；每场 EntityData 仍由现有场景配置创建，不持久化 HP/Fuel |
| 玩家容器存档 / 中断恢复 | `PlayerLoadoutSystem/player_loadout_system.gd`、`PlayerLoadoutSystem/player_profile_save_module.gd`、`Scripts/GameManager.gd` | `Scripts/SaveManager.gd`、`Scripts/RefCounted/SaveModule.gd`、`Scripts/RefCounted/CardContainer.gd` | 进入远征前保存并置 active；死亡确认保存并清 active；恢复为全新远征，未接通房间/Battle checkpoint |

## 3. System maps

### Application

Primary:
- `project.godot`
- `MainMenuSystem/MainMenu.tscn`
- `MainMenuSystem/MainMenu.gd`
- `BaseSystem/Base.tscn`
- `Scripts/GameManager.gd`
- `BaseSystem/Scripts/Base.gd` (nearest facility E input, modal ownership and transfer intent and snapshot display)
- `BaseSystem/UI/BaseUI.tscn` / `BaseSystem/UI/Scripts/BaseUI.gd` (prompt, confirmation and editor composition)
- `BaseSystem/UI/WeaponDeckEditor.tscn` / `BaseSystem/UI/Scripts/WeaponDeckEditor.gd` (four-column combat grid and overlapping foreground reserve row; native single-axis scrolling)
- `BaseSystem/UI/WeaponDeckCard.tscn` / `BaseSystem/UI/Scripts/WeaponDeckCard.gd` (Card.tscn composition, uniform scaling, drag and right-click adapter; card presentation remains in CardLogic)
- `BaseSystem/UI/Scripts/WeaponDeckRegion.gd` (native scroll and background drop target)
- `Scripts/NewGame.tres` / `Scripts/Resource/NewGameConfig.gd` (initial weapon 3001)

Related:
- `Scripts/SaveManager.gd`

Key entry points:
- `run/main_scene`
- Autoload declarations

### Expedition

Primary:
- `ExpeditionSystem/Scripts/ExpeditionManager.gd`
- `ExpeditionSystem/ExpeditionSystem.tscn`

Related:
- `PlayerLoadoutSystem/player_loadout_system.gd`
- `ExpeditionSystem/Scripts/ExpeditionLootContracts.gd`
- `Scripts/RefCounted/ExpeditionLootCargo.gd`
- `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd`
- `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`

Key entry points:
- `GameManager.start_game()` / `start_expedition()` / `return_to_base()` (save owned data, clear marker, reuse death-return transition)
- `PlayerLoadoutSystem.get_weapon_snapshot()` / `prepare_expedition()` return independent copies
- `ExpeditionManager.initialize_player_data()` receives Entry-injected `ContentCatalog` definitions; `get_expedition_weapon()` / `get_player_deck()` / `get_player_reserve_deck()` / `clear_player_data()`; compatible `get_player_combat_container()` returns expedition container only
- `ExpeditionPlayerData.initialize_from_weapon()` receives normalized loot definitions; `get_weapon_instance()` / `get_combat_deck()` / `get_reserve_deck()` / `get_loot_cargo()` / `clear()`; all three instance/container models expose `clone()`
- `ExpeditionLootCargo.initialize()` / `try_add_loot()` / `try_deposit()` / `try_deposit_instance()` / `try_deposit_all()` / `get_carried_snapshot()` / `get_storage_snapshot()`: full ID validation, integer-gram capacity, independent snapshot maps
- `WorldManager.place_loot_pickup(room, placement_request)` / `place_initial_room_loot(requests)` / `get_active_loot_pickup()` / `is_pickup_context_valid()` / `is_conversion_storage_in_range()`: dev layout placement rolls back the batch on failure; F target is separate from E target arbitration
- `ExpeditionManager.enable_test_loot_layout` + `_build_test_loot_layout()`: debug-only initial-room layout grouped by wood/iron/steel/leather/cloth/mixed; once per new map; release builds spawn nothing
- `ExpeditionManager.can_return_to_base()` / `return_to_base_requested`: debug-build-only L; requires current Expedition, initialized deck, active exploration and no terminal/battle/result conflict; GameManager checks debug build and application transition again
- `ExpeditionManager.request_extraction()` / `extraction_requested(operation_id)` / `reject_extraction()` / `build_extraction_settlement()` / `confirm_extraction_committed()`: locks a single terminal operation, builds a storage-only loot candidate, rejects stale callbacks; see GameManager._on_extraction_requested() for merge commit and _on_extraction_return_retry_requested() for post-save scene retry
- `BattleManager.is_starting_battle()`: read-only startup gate for Expedition return validation
- `ExpeditionManager._on_world_encounter_requested()`
- `ExpeditionManager._on_world_state_changed()`

### World

Primary:
- `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`
- `ExpeditionSystem/WorldSystem/Scripts/WorldGenerator.gd`

Data / resources:
- `Scripts/MapBlueprint.gd`
- `ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd`

Key entry points:
- `WorldManager.init_map()`
- `WorldManager.report_encounter()` / `encounter_requested`
- `report_encounter()` returns notification-dispatched status; acceptance is a separate `resolve_encounter_request()` command
- `WorldManager.is_encounter_pending()`
- `WorldManager.world_state_changed`
- `WorldManager.resolve_encounter_request()`
- `WorldManager.enter_explore_mode()`
- `WorldManager.enter_preparing_battle_mode()`
- `WorldManager.enter_battle_mode()`
- `WorldManager.has_valid_encounter_approach()`
- `WorldManager.finish_battle()`
- `WorldGenerator.generate()`

### Rooms / Doors

Primary:
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/RoomSet.gd`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/BattleRoom.gd`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/DoorSet.gd`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Door.gd`

Scenes:
- `ExpeditionSystem/WorldSystem/RoomSystem/BattleRoom.tscn`
- `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/Door.tscn`
- `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/ExtractionFacility.tscn` (editable nonblocking primitive placeholder, SphereShape3D radius and Label3D prompt; only instantiated for INITIAL)
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/ExtractionFacility.gd` (receives player/enabled state, emits E intent from real Area overlap; no scene or save ownership)
- `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/`

Key entry points / signals:
- `RoomSet.build_rooms()`
- `BattleRoom.set_room_data()` / `room_data_changed`
- `RoomSet.get_room_instance()` / `get_encounter_approach_target()`
- `BattleRoom.get_encounter_approach_target()`
- `BattleRoom.clear_enemies()`
- `BattleRoom.get_extraction_facility()` / `RoomSet.get_extraction_facility()` / `extraction_requested(room_data, facility)` (existing RoomData identity index; rebuild removes old instances)
- `WorldManager.is_extraction_context_valid()` / `update_extraction_interaction()` (current initial room, owned facility and real player proximity; does not settle rewards)
- `DoorSet.build_doors()` / `door_opened_relay`
- `Door.open_door()` / `door_opened`

### Player Visual / Exploration

Primary:
- `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerVisualManager.gd`

Related:
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerController.gd`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/HeadController.gd`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/CameraBobMount.gd`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/DebugFreeCamera.gd`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerDamageFeedback.gd`

Key entry points / signals:
- `PlayerVisualManager.change_mode()`
- `PlayerVisualManager.start_encounter_approach()` / `encounter_approach_finished`
- `PlayerController.start_cinematic_approach()` / `cinematic_approach_finished`
- `PlayerController.set_active()` / `movement_state_changed`
- `HeadController.smooth_face_world_position()` / `set_active()`
- `DebugFreeCamera.set_active()`

### Battle

Primary:
- `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`
- `ExpeditionSystem/BattleSystem/BattleSystem.tscn`

Related:
- `project.godot` `[input]` (`combat_draw_to_full`, `combat_advance_time`)
- `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd`
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`

Key entry points / signals:
- `BattleManager.start_battle(Array[CardInstance], EntityData, int) -> bool`
- `BattleManager.set_presentation_ready()`
- `BattleManager.is_battle_input_locked()`
- `BattleManager.request_draw_to_full()` / `request_advance_time()`
- `BattleManager.notify_visual_completed(execution_id, effect_id)`
- `battle_started`
- `battle_ended(is_player_victory)`
- `input_lock_changed(is_locked)`
- `visual_effect_requested(visual_type, data)`
- `enemy_attack_started(source_id, execution_id, effect_id)` / `health_damage_applied(..., execution_id, effect_id)`
- `action_presentation_cancelled(execution_id)`

### Timeline / Enemy AI

Primary:
- `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd`
- `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/EnemyAI.gd`

Data:
- `ExpeditionSystem/Scripts/CombatAction.gd`
- `Scripts/Resource/Enemy/R_EnemyAction.gd`

Key entry points / signals:
- `Timeline.add_action()`
- `Timeline.receive_card()`
- `Timeline.advance_timeline_to()`
- `Timeline.notify_action_finished(action)`
- `Timeline.reset_for_battle()`
- `Timeline.cancel_advancement()`
- `Timeline.has_pending_action()`
- `Timeline.get_scheduled_enemy_action_snapshots()`
- `action_triggered`
- `time_advanced`
- `timeline_advancement_finished`
- `EnemyAI.setup_ai()`
- `EnemyAI.plan_initial_actions()`
- `EnemyAI.plan_next_action()` / `action_planned`

### Entity / Attributes

Primary:
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/CombatEntity.gd`

Related:
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/AttributeSet.gd`
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/Attribute.gd`
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/AttributeBuff.gd`
- `ExpeditionSystem/BattleSystem/Scripts/EntityData.gd`

Key entry points / signals:
- `EntityManager.initialize()`
- `EntityManager.plan_next_enemy_action()`
- `EntityManager.can_initialize()`
- `EntityManager.validate_configuration()`
- `EntityManager.get_enemy_entities()`
- `EntityManager.can_player_afford()`
- `EntityManager.consume_player_resource()`
- `EntityManager.advance_player_resource_regeneration()`
- `EntityManager.execute_action()`
- `enemy_action_generated`
- `entity_died`
- `CombatEntity.initialize_from_data()`
- `CombatEntity.apply_attribute_impact()`
- `CombatEntity.apply_entity_buff()`
- `AttributeSet.register_attribute()`
- `AttributeSet.get_attribute()`

### Cards

Primary:
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd`
- `Scripts/RefCounted/CardInstance.gd`

UI:
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Logic.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Interaction.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Animation.gd`

Data / resources:
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardBuff.gd`
- `Scripts/Resource/Card/R_carddata.gd`
- `Scripts/CardData/AllCardData.gd`
- `Scripts/CardData/Cards/`

Key entry points / signals:
- `CardManager.initialize()`
- `CardManager.can_initialize()`
- `CardManager.validate_configuration()` / `set_input_locked()`
- `CardManager.draw_cards()`
- `CardManager.execute_player_draw_action() -> int`
- `CardManager.confirm_play_card() -> bool` (whether the card exit visual started)
- `PlayerHandDeck.card_play_exit_finished` / `CardManager.card_play_presentation_completed`
- `CardManager.discard_card()`
- `CardManager.advance_hand_buffs_time()`
- `RuntimeCard.create_action()`
- `RuntimeCard.add_buff()`
- `PlayerHandDeck.add_card_to_hand()`
- `CardLogic.card_played_request`
- `PlayerHandDeck.card_play_requested`
- `CardManager.card_play_requested`
- `CardInstance.new(id, template, instance_uid = "")` / `from_dictionary(data, template)` preserve UID; new profile validation rejects missing templates; WeaponInstance creates initial cards, PlayerProfileSaveModule restores them
- `BattleManager._convert_deck_to_runtime()` passes `CardInstance.unique_id` to `RuntimeCard.source_instance_uid`; both dictionary APIs preserve identity

### Static Data / Resources

| Type / database | Definition | Instances / loader |
| --- | --- | --- |
| `MapBlueprint` | `Scripts/MapBlueprint.gd` | `ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres` |
| `RoomData` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd` | Created by `WorldGenerator.gd` at runtime |
| `CardData` | `Scripts/Resource/Card/R_carddata.gd` | `Scripts/CardData/Cards/`; loaded by `AllCardData.gd` |
| `WeaponData` | `Scripts/Resource/Weapon/R_weapondata.gd` | `Scripts/WeaponData/Weapons/`; indexed by `AllWeaponData.gd`; testweapon.tres ID 3001, 20 combat / 10 reserve references |
| `EnemyData` | `Scripts/Resource/Enemy/R_EnemyData.gd` | `Scripts/EnemyData/EnemyDatas/`; loaded by `AllEnemyData.gd` |
| `EnemyAction` | `Scripts/Resource/Enemy/R_EnemyAction.gd` | Subresources inside enemy data resources |
| `EntityData` | `ExpeditionSystem/BattleSystem/Scripts/EntityData.gd` | Constructed from ExpeditionManager's existing Inspector combat attributes |
| `WeaponInstance` | `Scripts/RefCounted/WeaponInstance.gd` | Weapon UID, static definition, combat/reserve containers; starting factory, clone and dictionary APIs; separate Base and expedition representations |
| `ExpeditionPlayerData` | `Scripts/RefCounted/ExpeditionPlayerData.gd` | Single-run RefCounted model; owns cloned weapon, fresh combat/reserve snapshots, clear; no persistence |
| `ExpeditionWallet` | `Scripts/RefCounted/ExpeditionWallet.gd` | Single-run Soul balance, owned by ExpeditionPlayerData; initialize/get_soul_balance/add_soul/try_spend_soul/clear; balance_changed; no persistence |
| `CardContainer` | `Scripts/RefCounted/CardContainer.gd` | Ordered CardInstance collection; combat capacity 20, reserve unlimited; transfers retain existing object and UID |
| `CombatAction` | `ExpeditionSystem/Scripts/CombatAction.gd` | Constructed by `RuntimeCard.gd` and `EnemyAI.gd` |

Task 1B currency route: `ExpeditionManager.get_soul_balance()` / `add_soul(amount)` / `try_spend_soul(amount)` → `ExpeditionPlayerData.get_wallet()` → `ExpeditionWallet`; `balance_changed` → `ExpeditionManager.soul_balance_changed`. Both player-data initialization methods accept optional `initial_soul=0`; GameManager uses default zero. Cleanup disconnects before clearing/releasing. Enemy reward caller is implemented in Task 2; no workbench or extraction settlement callers.

### Save / Persistence

`PlayerLoadoutSystem/player_loadout_manager.gd` is internal and coordinates `warehouse_calculator.gd` plus staged `player_profile.gd` candidates through `player_profile_save_module.gd`. Only the Entry exposes business operations. `Tests/PlayerLoadout/PlayerLoadoutTest.gd` and `WarehouseTest.gd` use PID-unique slots on separate SaveManager instances; WarehouseTest also injects its Manager into the Entry while exercising real `Base.tscn` interactions. See [README](README.md) for CLI commands.

Primary:
- `Scripts/SaveManager.gd`
- `Scripts/RefCounted/SaveModule.gd`
- `PlayerLoadoutSystem/player_profile_save_module.gd`
- `Scripts/RefCounted/WeaponInstance.gd`
- `Scripts/RefCounted/CardContainer.gd`

Related:
- `Scripts/RefCounted/CardInstance.gd`
- `PlayerLoadoutSystem/player_loadout_system.gd`

Key entry points / signals:
- `SaveManager.register_module()`
- `SaveManager.create_new_save()`
- `SaveManager.load_slot()`
- `SaveManager.save_game()`
- `SaveManager.unload_current_save()`
- `SaveModule.supports_scope()` / `get_schema_version()` / `validate_save_data()` / `try_load_save_data()` / `can_save()` / `migrate_save_data()`
- `CardContainer.get_cards()` / `add_card()` / `remove_card()` / `transfer_to()` / dictionary APIs
- `PlayerLoadoutSystem.save_with_expedition_marker()` (default slot: user://saves/player_profile.json)
- `PlayerLoadoutSystem.get_warehouse_snapshot()` / `preview_dismantle()` / `dismantle_loot()` / `get_expedition_block_reason()`
- `save_started` / `save_finished`
- `load_started` / `load_finished`

### UI

World lighting belongs to the scene root. `BaseSystem/Base.tscn` → `WorldEnvironment` → `Arts/Theme/BaseEnvironment.tres`. `ExpeditionSystem/ExpeditionSystem.tscn` → `WorldEnvironment` → `Arts/Theme/ExpeditionEnvironment.tres`. Shared `Card.tscn` instances do not provide a world environment. See [visual design](VISUAL_DESIGN.md).

UI visual direction, motion studies and acceptance criteria: [UI_DESIGN.md](UI_DESIGN.md). Implementation rules: [CODE_STANDARDS.md](CODE_STANDARDS.md).

Combat HUD:
- `ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn` (editable enemy/player health groups, bottom resource pips and right-side action VBox; 14 exported control references, including both health bars, intent template and tooltip; empty artwork slots)
- `ExpeditionSystem/BattleSystem/Scripts/CombatHUD.gd` (`display_state(snapshot)`, no gameplay queries)
- `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` (collects subsystem updates and produces display values)

Combat feedback:
- `ExpeditionSystem/WorldSystem/RoomSystem/EnemyVisual/EnemyVisual.tscn` and `EnemyVisual.gd` (enemy model lunge and hit reaction)
- `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn` and `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerDamageFeedback.gd` (camera shake pivot and damage overlay)
- `ExpeditionSystem/Scripts/ExpeditionManager.gd` (Battle event to World presentation routing)

Expedition result UI:
- `ExpeditionSystem/ExpeditionSystem.tscn/UISystem`
- `ExpeditionSystem/UISystem/Scripts/ExpeditionResultUI.gd`
- `ExpeditionSystem/Scripts/ExpeditionManager.gd` (result signal coordination)

Discovery map UI:
- `ExpeditionSystem/UISystem/ExpeditionMap.tscn`, `ExpeditionSystem/UISystem/Scripts/ExpeditionMap.gd` (full-screen custom Control drawing, root Map Colors / Map Layout exports, isolated editor preview, runtime-ready hides)
- `WorldManager.get_expedition_map_snapshot()` / `expedition_map_updated(snapshot)` → `ExpeditionManager` → `ExpeditionMap.display_map(snapshot)`; no undiscovered room data reaches the drawing layer
- `WorldManager.begin_expedition_map()` / `end_expedition_map()` → `PlayerVisualManager.suspend_exploration_input()` / `resume_exploration_input()`; no temporary mode change

Expedition loot UI:
- `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/LootPickup.tscn` / `RoomSystem/Scripts/LootPickup.gd`: billboard placeholder/icon, `Prompt` Label3D with name, unit weight, all single-item material yields, current carried weight and F; selected only through `WorldManager.get_active_loot_pickup()`
- `BaseSystem/UI/PlayerMenu.tscn` / `BaseSystem/UI/Scripts/PlayerMenu.gd`: shared backpack/weapon menu. `_build_inventory()` consumes grouped `ExpeditionLootContainerView` or Base's empty `{}`; `%LootList` selects the first row, `_show_item()` displays optional icon, unit/total weight and one row per yield. WeaponView stays read-only.
- `BaseSystem/UI/BackpackItemRow.tscn` / `BaseSystem/UI/Scripts/BackpackItemRow.gd`: ButtonGroup selection, hover/focus underline and ink reversal. Shared textures at `Arts/UI/Ink/InkLine.svg` and `Arts/UI/Ink/InkStroke.svg`.
- `ExpeditionSystem/UISystem/ConversionStoragePanel.tscn` / `UISystem/Scripts/ConversionStoragePanel.gd`: per-instance carried/storage rows; drag payload and deposit-all submit intents; refresh rebuilds both lists from `ExpeditionLootContainerView`

Primary card UI area:
- `ExpeditionSystem/BattleSystem/CardSystem/CardSystem.tscn`
- `ExpeditionSystem/BattleSystem/CardSystem/player_hand_deck.tscn`
- `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn`

- `CardSystem.tscn/HandLayout/PlayerHandDeck` (authored hand area; actual card count fits its width/height through the existing hand script; empty `HandLayout/PanelArt`)

Weapon deck editor:
- `BaseSystem/UI/WeaponDeckEditor.tscn` (`Window/Content/DeckLayers` contains independently anchored `CombatPanel` and `ReservePanel`; native padding, grid/row separation and panel artwork slots)
- `BaseSystem/UI/Scripts/WeaponDeckEditor.gd` (`DisplayMode.EDIT` / `COMBAT_VIEW`; `open_for_edit()`, compatible `open_editor()`, `open_combat_view()`, `close_editor()`; same card factory and `preferred_card_scale`)
- `BaseSystem/UI/WeaponDeckCard.tscn`, `BaseSystem/UI/Scripts/WeaponDeckCard.gd`, `BaseSystem/UI/Scripts/WeaponDeckRegion.gd` (existing card adapter and single-axis scrolling/drop targets)
- `BaseSystem/UI/BaseUI.tscn/DeckEditor`, `ExpeditionSystem/ExpeditionSystem.tscn/UISystem/DeckEditor` (hidden parent instances of the same scene; independent WeaponDeckEditor root stays visible)

Navigation rule:
- Inspect `CardManager.gd` for pile/state ownership.
- Inspect `PlayerHandDeck.gd` and `Card_Logic.gd` for request relays and UI lifecycle.
- Inspect `Card_Interaction.gd` and `Card_Animation.gd` for input and presentation only.

### Development tooling

Primary:
- `tools/godot_cli.ps1`
- `addons/godot-mcp/`

Related:
- `.ai/README.md` (Automation artifact ownership and placement; root `AGENTS.md` remains the collaboration contract)
- `.ai/runtime/` (generated isolated automation state, logs and verification evidence; migrated from `.codex_runtime/` on 2026-10-29; not gameplay source)
- `.ai/scripts/build_godot_snapshot.py` (standalone Python source-snapshot generator; discovers the project root above its script location; default output `.ai/generated/PROJECT_DUMP.md`; not a test runner or live implementation authority)
- `.ai/generated/PROJECT_DUMP.md` (ignored generated snapshot; existing snapshot migrated unchanged, not automatically refreshed)
- `.ai/tmp/` (ignored task-scoped temporary probes and scratch files; remove disposable task-created files on completion)

Validation entry points:

- `tools/godot_cli.ps1 --version` resolves the installed 4.7.2 executable; `GODOT_472_PATH` can override discovery. The wrapper isolates automation user/temp data in `.ai/runtime/`.
- `tools/godot_cli.ps1 --headless --path . --script <absolute_probe.gd>` runs a scoped external probe. Avoid preloading typed gameplay dependencies before Autoload names are registered in a SceneTree script; defer business-script loading until initialization. Track the probe PID and confirm its final marker as well as the exit code.
- Direct gameplay entry: `tools/godot_cli.ps1 --headless --path . res://ExpeditionSystem/ExpeditionSystem.tscn --quit-after 120`; this checks bounded startup, not a complete encounter or visual quality.
- `Tests/Content/ContentCatalogTest.gd` checks IDs, CSV validation, publication and lookup isolation. See [README](README.md) for the CLI command.
- `Tests/Expedition/ExpeditionLootTest.gd` drives real Base ↔ Expedition scenes with an isolated SaveManager/Manager: initial-room layout, preview/F pickup, cargo capacity, single/all deposit, extraction commit/retry/duplicate guards, reload, Base dismantle, overweight, and re-expedition. See [README](README.md) for the CLI command.
- Editor plugin: `addons/godot-mcp/plugin.gd` (9876); runtime Autoload: `addons/godot-mcp/runtime_bridge.gd` (9877). Avoid launching a second Editor against the user's session; clean up only task-created processes and verify released ports.

## 4. Important data lifecycle routes

```text
Scripts/MapBlueprint.gd
-> WorldGenerator.generate()
-> WorldManager.mapdata
-> RoomSet.build_rooms() / DoorSet.build_doors()
-> BattleRoom / Door instances
```

```text
Door.open_door()
-> Door.door_opened
-> DoorSet.door_opened_relay
-> WorldManager._on_door_opened()
-> WorldManager.report_encounter(RoomData)
-> encounter_requested(RoomData, enemy_id)
-> ExpeditionManager._on_world_encounter_requested()
-> WorldManager.is_encounter_pending(RoomData)
-> ExpeditionManager._create_player_data() / get_player_deck()
-> latest ExpeditionPlayerData combat snapshot (independent expedition CardInstance objects, no per-encounter persistent card creation)
-> BattleManager.start_battle(...) -> bool (internally checks EntityManager.can_initialize() / CardManager.can_initialize())
-> WorldManager.resolve_encounter_request(RoomData, startup_succeeded)
-> PREPARING_BATTLE resolves RoomData -> BattleRoom -> EncounterApproachAnchor
-> real PlayerController moves and faces target with collision; absent optional target skips approach and enters BATTLE
-> completion validates transition id + RoomData + target identity
-> WorldManager.world_state_changed(..., BATTLE)
-> ExpeditionManager._on_world_state_changed()
-> BattleManager.set_presentation_ready(true)
```

```text
Scripts/Resource/Card/R_carddata.gd (CardData)
-> AllCardData
-> GameManager selects Scripts/NewGame.tres for a new WeaponInstance; PlayerLoadoutSystem coordinates PlayerProfileSaveModule restoration
-> PlayerLoadoutSystem.prepare_expedition() -> GameManager -> ExpeditionSystem.initialize_player_data(request)
-> ExpeditionPlayerData.initialize_from_weapon() -> WeaponInstance.clone() -> CardContainer.clone() -> CardInstance.clone()
-> ExpeditionManager.get_player_deck() reads latest expedition Combat CardContainer snapshot
-> BattleManager.start_battle()
-> BattleManager._convert_deck_to_runtime()
-> RuntimeCard
-> Timeline.receive_card()
-> RuntimeCard.create_action()
-> CombatAction
```

```text
Scripts/EnemyData/EnemyDatas/*.tres
-> AllEnemyData
-> EntityManager.initialize()
-> EnemyAI
-> CombatAction
-> Timeline
```

```text
EntityData / EnemyData
-> EntityManager
-> CombatEntity
-> AttributeSet
-> Attribute
```

```text
SaveManager
-> registered SaveModule implementations
-> modules_data
-> user://saves/<slot>.json
```

## 5. Scene and resource navigation

### Important scenes

| Scene | Root / attached script | Inspect for |
| --- | --- | --- |
| `MainMenuSystem/MainMenu.tscn` | `MainMenu` / `MainMenu.gd`; `Control` | Start calls GameManager.start_game(): Base normally, newly generated Expedition on active recovery marker; Quit exits |
| `BaseSystem/Base.tscn` | `Base` / `BaseSystem/Scripts/Base.gd` | 4 facility Area3Ds, PlayerVisual, BaseUI; E opens confirmation/editor/warehouse/dismantle modal; P does not start expedition |
| `BaseSystem/UI/BaseUI.tscn` | `CanvasLayer` / `BaseUI.gd` | Prompt, MaterialBalances, ConfirmationDialog, DeckEditor, PlayerMenu and hidden WarehousePanel; forwards warehouse/dismantle intents only |
| `BaseSystem/UI/WeaponDeckEditor.tscn` | `Control` / `WeaponDeckEditor.gd` | DeckLayers: vertical four-column CombatGrid, opaque foreground ReservePanel with horizontal ReserveRow; counts, close and status |
| `BaseSystem/UI/WarehousePanel.tscn` | `Control` / `BaseSystem/UI/Scripts/WarehousePanel.gd` | Shared VIEW / DISMANTLE panel: summary weights and five materials + soul, ItemsScroll list, quantity SpinBox +/- / all / clear controls, preview and result feedback |
| `BaseSystem/UI/WeaponDeckCard.tscn` | `Control` / `WeaponDeckCard.gd` | Instanced Card.tscn with presentation_only and display_instance(CardInstance); adapter owns only scaling and deck input |
| `ExpeditionSystem/ExpeditionSystem.tscn` | Top-level root; `ExpeditionSystem` Entry | Formal loot layout switch, World/Battle composition, Manager/UI wiring |
| `ExpeditionSystem/BattleSystem/BattleSystem.tscn` | `BattleSystem` / `BattleManager.gd` | Battle composition and exported references; `Timeline`, `EnemyAI`, and `EntityManager` remain inline |
| `ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn` | `CombatHUD` / `CombatHUD.gd` | Independently editable HUD hierarchy, layout, styles, and internal label references |
| `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn` | `PlayerVisual` / `PlayerVisualManager.gd` | Exploration player, head, camera bob, damage shake pivot, player camera, damage overlay, debug camera |
| `ExpeditionSystem/WorldSystem/RoomSystem/EnemyVisual/EnemyVisual.tscn` | `EnemyVisual` / `EnemyVisual.gd` | Replaceable model-only lunge and hit reaction |
| `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/Lantern.tscn` | `Lantern` / `LanternController.gd` | Editable gravity/motion pivots, light and model composition |
| `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/oil_lantern_001_production.tscn` | Imported model wrapper; no script | Model from `Arts/Props/Lantern/Oil_Lantern_001.glb` |
| `ExpeditionSystem/WorldSystem/RoomSystem/BattleRoom.tscn` | `BattleRoom` / `BattleRoom.gd` | Dynamic room walls, floor, ceiling, enemy visual root |
| `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/Door.tscn` | `Door` / `Door.gd` | Door body, interaction area, open/close behavior |
| `ExpeditionSystem/BattleSystem/CardSystem/CardSystem.tscn` | `CardSystem` / `CardManager.gd` | Card-system UI root and PlayerHandDeck binding |
| `ExpeditionSystem/BattleSystem/CardSystem/player_hand_deck.tscn` | `PlayerHandDeck` / `PlayerHandDeck.gd` | Hand container and card scene factory |
| `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn` | `Card` / `Card_Logic.gd` | Card visual tree, interaction component, animation component |

### Important resource locations

| Path | Type / use |
| --- | --- |
| `Scripts/MapBlueprint.gd` | `MapBlueprint` resource definition |
| `ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres` | Current Expedition scene's default map blueprint |
| `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd` | Runtime room/encounter resource type |
| `Scripts/Resource/Card/R_carddata.gd` | `CardData` resource definition |
| `Scripts/CardData/Cards/` | Card template resources |
| `Scripts/Resource/Weapon/R_weapondata.gd` | `WeaponData` static metadata and two ordered starting card-template ID arrays |
| `Scripts/Resource/NewGameConfig.gd` / `Scripts/NewGame.tres` | Separate new-game configuration; initial_weapon_id 3001, not a saved weapon model |
| `Scripts/WeaponData/AllWeaponData.gd` | Weapon database Autoload; loading, ID/deck-reference validation and queries |
| `Scripts/WeaponData/Weapons/` | User-authored definitions; existing testweapon.tres ID 3001 |
| `Scripts/Resource/Enemy/R_EnemyData.gd` | `EnemyData` resource definition |
| `Scripts/Resource/Enemy/R_EnemyAction.gd` | `EnemyAction` resource definition |
| `Scripts/EnemyData/EnemyDatas/` | Enemy template resources |
| `Arts/Theme/GlobalTheme.tres` | Project custom theme referenced by `project.godot` |

## 6. Legacy / hazardous paths

| Path | Status | Reason / preferred route |
| --- | --- | --- |
| `ExpeditionSystem/BattleSystem/Scripts/BattleSaveModule.gd` | `[LEGACY]` | No active construction/registration chain; incompatible with Battle's optional Node slot. Remains inactive; use PlayerProfileSaveModule only for current player-container persistence. |
| `Scripts/ExpeditionItemData/ExpeditionItemCatalog.gd`, `Scripts/Resource/ExpeditionItem/R_ExpeditionItemData.gd`, `Tests/Fixtures/ExpeditionItems/` | `[LEGACY]` | Old prototype catalog/fixtures (including GoldGoblet). No longer loaded or instantiated by Expedition; formal loot uses ContentCatalog, ExpeditionLootContracts and ExpeditionLootCargo. Retain as historical test resources. |
| `CardData.play()` / `CardEffect.execute()` | `[LEGACY]` | Old direct execution hook. The active battle path reads configured effects through `RuntimeCard.create_action()` and `CardEffect.append_to_action()`, as used by `E_NextAttackDamage.gd`. |
| `ExpeditionSystem/WorldSystem/DebugFreeCamera.tscn` | `[DO NOT USE AS NEW ARCHITECTURE]` | Unreferenced by the saved current Expedition scene and points to missing `WorldSystem/Scripts/DebugFreeCamera.gd`. Use `PlayerVisual.tscn` plus `PlayerVisual/Scripts/DebugFreeCamera.gd`. |
| `ExpeditionSystem/ExpeditionSystem.tscn4534689310.tmp` | `[TEMPORARY]` | Tracked editor recovery artifact with obsolete scene wiring. Use `ExpeditionSystem.tscn`. |
| `ExpeditionSystem/BattleSystem/CardSystem/CardSystem.tscn58389123.tmp` | `[TEMPORARY]` | Tracked editor recovery artifact containing stale `res://Scene/Battle_Scene/...` paths. Use `CardSystem.tscn`. |

## 7. Common implementation chains

### Map initialization

```text
ExpeditionSystem.tscn
-> WorldManager._ready()
-> WorldManager.init_map()
-> WorldGenerator.generate()
-> RoomSet.build_rooms()
-> DoorSet.build_doors()
```

### Formal loot pickup, storage and extraction

```text
ContentCatalog (Entry injects read-only loot/material definitions)
-> ExpeditionManager.initialize_player_data() -> ExpeditionPlayerData -> ExpeditionLootCargo
-> initial_room_assembled -> _try_place_test_loot_layout() (debug + enable_test_loot_layout only)
-> WorldManager.place_initial_room_loot(requests) -> LootPickup instances in the real initial room
-> F: WorldManager.get_active_loot_pickup() -> ExpeditionManager._refresh_loot_preview()
-> ExpeditionManager._on_loot_pickup_requested() -> cargo.try_add_loot(full_id, qty) -> mark_claimed()
-> E conversion storage -> ConversionStoragePanel -> try_deposit_instance()/try_deposit_all()
-> E extraction -> GameManager._on_extraction_requested()
-> ExpeditionManager.build_extraction_settlement(operation_id) -> loot_quantities (storage only)
-> PlayerLoadoutSystem.commit_extraction(result) -> WarehouseCalculator.merge_loot(candidate)
-> one _commit(): warehouse += box loot, active marker cleared; materials and prototype_gold unchanged
-> confirm_extraction_committed() -> transition Base
-> Base dismantle screen -> preview_dismantle() -> dismantle_loot() -> materials + weight release
```

### Door interaction / encounter pre-flow

```text
Prefab/Door.tscn + Door.gd
-> DoorSet.gd
-> WorldManager._on_door_opened()
-> RoomData
-> WorldManager.report_encounter()
-> ExpeditionManager
-> BattleManager.start_battle()
-> WorldManager.enter_preparing_battle_mode()
-> PlayerVisualManager.start_encounter_approach()
-> PlayerController / HeadController complete movement and facing
-> WorldManager.enter_battle_mode()
-> ExpeditionManager._on_world_state_changed()
-> BattleManager.set_presentation_ready()
```

### Player card interaction

```text
Card.tscn / Card_Interaction.gd
-> CardLogic.card_played_request
-> PlayerHandDeck.card_play_requested
-> CardManager.card_play_requested
-> BattleManager._on_card_play_requested()
-> Timeline.receive_card()
-> RuntimeCard.create_action() -> CardEffect.append_to_action()
```

卡牌悬停预览沿 `Card_Interaction.gd` → `CardLogic.hover_changed` → `PlayerHandDeck.card_hover_changed` → `CardManager.card_hover_changed` → `BattleManager` 传递当前 `RuntimeCard`；协调器把已排期行动的实例 ID 交给 `CombatHUD` 缩放现有图标。运行时卡牌属性更新由 `CardLogic.hovered_stats_updated` 触发同一路径刷新。

### Timeline action resolution

```text
Timeline.action_triggered
-> BattleManager._on_timeline_action_triggered()
-> register any in-flight confirmed card exit for this player action
-> BattleManager._apply_next_attack_buffs()
-> EntityManager.execute_action()
-> CombatEntity
-> AttributeSet / Attribute
-> BattleManager retains action.next_attack_buffs if the battle continues
-> BattleManager dispatches action.card_buffs once to CardManager
-> ExpeditionManager -> WorldManager -> EnemyVisual / PlayerDamageFeedback
-> card exit or removal -> PlayerHandDeck -> CardManager -> BattleManager
-> combat Tween finished or canceled -> ExpeditionManager -> BattleManager.notify_visual_completed(execution_id, effect_id)
-> BattleManager waits for all receipts from this action
-> Timeline.notify_action_finished(action)

Battle 结束时：
BattleManager -> Timeline.cancel_advancement()
```

`BattleManager._refresh_hud()` 通过 `player_buffs` 提供每项待用增伤的 `buff_id`、`source_name`、`operation`、`amount` 与 `remaining_uses`。这些字段是快照值，可由 HUD 读取。卡牌配置使用 `Scripts/CardData/Cards/S_Chargeup.tres`、`S_Staggerstep.tres`、`Lethalsk.tres` 中的同一种效果子资源。

### Enemy action planning

```text
AllEnemyData / EnemyData
-> EntityManager.initialize()
-> EnemyAI.setup_ai()
-> EnemyAI.plan_initial_actions()
-> EnemyAI.action_planned
-> EntityManager.enemy_action_generated
-> BattleManager
-> Timeline.add_action()

Timeline.action_triggered (enemy action)
-> BattleManager._on_timeline_action_triggered()
-> EntityManager.execute_action()
-> action presentation receipts completed
-> EntityManager.plan_next_enemy_action()
-> EnemyAI.plan_next_action()
-> EnemyAI.action_planned
-> EntityManager.enemy_action_generated
-> BattleManager -> Timeline.add_action()
-> Timeline.notify_action_finished()
```

### Card data to battle action

```text
CardData
-> AllCardData
-> GameManager selects Scripts/NewGame.tres for a new WeaponInstance; PlayerLoadoutSystem coordinates PlayerProfileSaveModule restoration
-> PlayerLoadoutSystem.prepare_expedition() -> GameManager -> ExpeditionSystem.initialize_player_data(request)
-> ExpeditionPlayerData owns WeaponInstance.clone() with independent combat/reserve containers and cards
-> ExpeditionManager.get_player_deck() reads latest expedition combat snapshot
-> BattleManager.start_battle()
-> BattleManager._convert_deck_to_runtime()
-> RuntimeCard
-> Timeline.receive_card()
-> RuntimeCard.create_action()
-> CombatAction
```

### Save pipeline

```text
SaveManager.register_module()
-> SaveModule.get_save_data()
-> SaveManager.save_game()
-> user://saves/<slot>.json

SaveManager.load_slot()
-> SaveModule.load_save_data()
```

## 8. Maintenance rules

Update `Docs/CODEMAP.md` when any of the following materially changes:

- important files are added, deleted, renamed, or moved;
- a major `class_name` changes;
- an important scene changes its attached script;
- main scene or Autoload configuration changes;
- major public entry points or signals used for cross-system navigation change;
- a system responsibility moves to another implementation file;
- a legacy path is removed or replaced;
- a new major gameplay/system area is introduced;
- an existing task route would lead an agent to the wrong files.

Normally do not update CODEMAP for:

- private helper changes;
- local algorithm changes;
- balance changes;
- visual-only changes;
- variable renames that do not affect navigation;
- implementation details already easy to locate from the mapped primary file.

```text
CODEMAP should change when "where an agent should look" changes,
not whenever "what the code does internally" changes.
```

A coding task that changes code locations or system routing should update CODEMAP in the same task. If an agent notices CODEMAP is stale while working, they should correct the affected entry as part of that task when safe and in scope. Do not rewrite unrelated CODEMAP sections merely for formatting consistency.
