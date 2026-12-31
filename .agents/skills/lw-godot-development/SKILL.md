---
name: lw-godot-development
description: 在 LW 项目规划或实现 Godot 功能、排查跨系统故障、审查执行交接时，定位状态所有者、审批范围和真实调用链。
---

# LW 功能开发

从仓库根目录读 AGENTS.md 和 Docs/README.md 的当前交接。核对分支、HEAD、暂存区、工作区及未跟踪文件。上批执行报告只作为查找线索。只读任务在对话中给出结论。

1. 对照 Docs/CODE_STANDARDS.md 和 Docs/CODEMAP.md，从玩家操作跟到实际场景、脚本和调用方。用 Docs/SYSTEM_REGISTRY.md 核实分类，用 Docs/ARCHITECTURE.md 核实依赖和生命周期。玩法以本次明确决定和 Docs/GAME_DESIGN.md 为准。
2. 写出谁接收意图、谁持有并修改状态、谁返回结果、谁通知界面，以及失败后是否可重试。跨系统只经公开 Entry。核实场景引用、信号和初始化顺序，避免从 UI 直接写 Manager。
3. 按 AGENTS.md 的 Implementation Approval Gate 分类。重大改动在编码前明确逐文件、逐方法契约、场景与存档影响、失败清理及验收。复用已批准范围，仅就新增范围重新确认。不要把后续批次或待设计项带入本批。
4. 依变更选择针对性验证，按原批准范围复核 diff 和新文件。只同步事实发生变化的正式文档，保留其他人的未提交修改。交接时区分已验证、待体验和已知偏差。
