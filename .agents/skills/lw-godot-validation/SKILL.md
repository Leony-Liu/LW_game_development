---
name: lw-godot-validation
description: 验证 LW 的 Godot CLI 测试、编辑器及运行时 MCP、双客户端交接、存档隔离和进程清理时使用。
---

# LW 验证

先读 AGENTS.md 的 Godot Validation、.ai/README.md 及 tools/godot_cli.ps1。记录已有进程、监听端口、任务输出目录和相关存档基线。只运行能证明本次改动的检查。

- 启动检查用 `.\tools\godot_cli.ps1 --headless --path . --quit`。定向测试将 `--quit` 换为 `--script res://Tests/实际路径.gd`，先检查脚本的写入和退出逻辑。核对退出码、断言总数及 ERROR、SCRIPT ERROR。启动成功不能证明交互成功。
- 包装器的 .ai/runtime 是共享目录。写档前确认实际 user:// 解析路径、测试专用槽位和备份位置，排除并发写入。隔离无法证明时跳过写入并说明缺口。导出程序需独立确认隔离。
- Codex 与 Kimi Code 轮流使用编辑器。先查 9876 监听 PID、项目路径和现有连接。由执行方优先连接，交接时原客户端释放连接后再接入。已有其他客户端、目标不明或请求超时时停止重试，检查有无自动拉起的额外编辑器。不要结束用户进程。
- 用 get_status 检查项目根和运行时探测，再用 editor_get_open_scenes 验证真实编辑器响应。工具枚举和端口监听只证明部分链路。9877 属于运行中的游戏，确认 PID 和目标后再读取场景。无头测试默认不开放运行时桥，仅隔离探针可临时设置 GODOT_MCP_RUNTIME=1，结束恢复环境。
- 按 PID 核实本次进程退出、端口释放和存档基线。精确清理本次临时产物。区分静态、无头、实窗、导出和负责人体验证据。
