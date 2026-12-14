<p align="center"><img src="AsyncFish.png" width="640" alt="程序员靠在椅子上刷 TikTok，电脑里的 Agent 一边敲代码，一边拍 Bug、处理报错"></p>
<h1 align="center">AsyncFish · 异步摸鱼</h1>
<p align="center"><strong>Agent 开工，我摸鱼。Agent 收工，我上班。</strong></p>

AsyncFish 是一个 macOS 菜单栏工具。向 Codex 发送任务，等 5 秒，如果它还在运行，就弹出一个独立的抖音网页窗口。任务完成或中断，窗口自动关闭。你还在看抖音时，焦点会回到 Codex。如果已经切到其他应用，就不会主动拉你回来。

## 运行

需要 macOS 14 或更新版本、Google Chrome 和 Codex 桌面端。当前版本在 Apple Silicon 上验证。编译需要 Swift 6，可使用 Xcode 或 Apple 命令行工具。没有第三方包依赖。

```bash
./build.sh
open .build/AsyncFish.app
```

启动后看菜单栏的鱼形图标，Dock 中没有常驻窗口。默认启用自动摸鱼，从**下一轮**手动任务开始。点击图标可使用以下功能。

| 菜单 | 行为 |
| --- | --- |
| 试开抖音 10 秒 | 不用等 Codex，验证 Chrome 打开和自动退出 |
| 自动摸鱼 | 关闭时停止监听、取消计时并关闭专用浏览器 |
| 仅在 Codex 位于前台时打开 | 默认选中。计时结束时你已切走，就跳过这一轮 |
| 开启延迟 | 立即、5、10、30 或 60 秒，从下一轮生效 |
| 跳过本轮 / 现在收工 | 取消本轮等待，或提前关掉抖音 |
| 退出 AsyncFish | 结束监听并退出专用 Chrome 实例 |

构建产物使用本地临时签名，不会设置开机自启。需要长期使用时，可以把生成的应用移到「应用程序」。

## 窗口和数据

- 直接调用系统 API 和 Chrome App Mode，无需鼠标键盘模拟、辅助功能控制或截图。请求的初始窗口尺寸为 450 × 800，实际大小由 Chrome 和显示器决定。
- 浏览器配置保存在 `~/Library/Application Support/AsyncFish/Chrome`。首次使用可能需要在这里单独登录抖音。登录状态、缓存和网站数据会保留。要清理时，先退出应用，再移除这个专用目录。
- 任务结束时退出 AsyncFish 启动的整个专用 Chrome 进程。请勿在这个实例里开其他需要保留的页面。日常 Chrome 使用不同的用户目录，AsyncFish 不按应用名称批量关闭浏览器。
- 只在本机处理 Codex 日志，应用不向抖音传入对话、项目路径或代码。联网访问由 Chrome 完成。网页是否登录、能否播放、是否出现验证由网站和浏览器决定。

## 工作原理

1. [CodexMonitor](Sources/AsyncFish/CodexMonitor.swift) 监听 `~/.codex/sessions` 下的文件变化。若进程配置了 `CODEX_HOME`，则从其 `sessions` 子目录读取。
2. [RolloutReader](Sources/AsyncFish/RolloutReader.swift) 对已有文件从末尾开始，按完整 JSONL 行解析任务事件。只接收用户触发的顶层任务，忽略自动化心跳和子任务。
3. [SessionManager](Sources/AsyncFish/SessionManager.swift) 用日志路径和 `turn_id` 匹配开始与结束。先触发的会话拥有窗口，其他并发会话不会接管，结束后也不补开。
4. [BreakController](Sources/AsyncFish/BreakController.swift) 管理计时、手动关窗和焦点。[DouyinController](Sources/AsyncFish/DouyinController.swift) 启动并持有专用浏览器进程。[AsyncFishApp](Sources/AsyncFish/AsyncFishApp.swift) 负责菜单栏和设置。

### 兼容范围

已核对 Codex Desktop 内置 CLI 0.177.4 的本地日志格式。依赖 `task_started` 的 `turn_attribution.turn_trigger` 和结束事件 `task_complete`、`turn_aborted` 或 `task_failed`。若客户端升级后字段改变，可能无法触发。桌面端退出时也会结束摸鱼。

等待用户批准操作尚无稳定的独立事件。遇到审批等待、日志丢失或任务卡住时，可以点击菜单中的「现在收工」。若提示无法读取日志，请先确认 Codex 已在本机运行过任务，然后点击「重新连接 Codex 日志」。

## 验证

```bash
./test.sh
```

默认测试使用临时日志，不会打开 Chrome。要验证真实窗口，请确保 Codex 桌面端正在运行，再执行以下命令。测试会用临时浏览器配置打开抖音，检查无关任务不会关窗、匹配的任务会关闭专用进程，以及原有 Chrome 进程仍然运行。

```bash
ASYNCFISH_LIVE=1 ./test.sh --filter liveChromeRoundTrip
```
