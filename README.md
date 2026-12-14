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
| 自动摸鱼 | 关闭时取消开窗并退出专用浏览器。上班期间保留工时统计 |
| 仅在 Codex 位于前台时打开 | 默认选中。计时结束时你已切走，就跳过这一轮 |
| 开启延迟 | 立即、5、10、30 或 60 秒，从下一轮生效 |
| 跳过本轮 / 关闭本次抖音 | 取消本轮等待，或提前关掉抖音 |
| 退出 AsyncFish | 结束监听并退出专用 Chrome 实例 |

构建产物使用本地临时签名，不会设置开机自启。需要长期使用时，可以把生成的应用移到「应用程序」。

## 上下班和工时统计

点击菜单栏的鱼形图标，选择「开始上班」。需要区分项目时，先用「选择项目 → 新建项目…」填写名称。结束时点「愉快下班」，本次记录会保存到「工时统计」，可按项目筛选和查看累计时长。

| 指标 | 计算方式 |
| --- | --- |
| 总时长 | 从「开始上班」到「愉快下班」的自然时间，跨天也连续计算 |
| 摸鱼 | 班内检测到专用抖音窗口打开的时间，最小化或切换到其他应用仍会计时 |
| 工作 | 班内日志监听正常且没有任何已跟踪任务在运行的时间。并行任务全部结束后才恢复计时 |
| 摸鱼占比 | 摸鱼时长除以总时长 |

两项计时彼此独立。例如上班 60 分钟，Agent 共运行 40 分钟，其中抖音打开了 25 分钟，其余 15 分钟在等待或看输出。那么工作是 20 分钟，摸鱼是 25 分钟。若在 Agent 停止时使用「试开抖音」，两项会同时增加。

项目名是手动选择的统计标签，不会读取或绑定项目路径。自动摸鱼开关和上下班分别控制。下班后不再计时，如需同时停止自动开窗，请关闭「自动摸鱼」。

记录仅保存在本机 `~/Library/Application Support/AsyncFish/shifts.json`，包含项目名、时间、时长和班次编号。每次状态切换和每 30 秒保存进度。应用重启时会继续未下班的记录，退出期间的时间只计入总时长。启用监听前已开始的任务不会回放，建议在发起新任务前启动应用。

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

等待用户批准操作尚无稳定的独立事件。遇到审批等待、日志丢失或任务卡住时，可以点击菜单中的「关闭本次抖音」。若提示无法读取日志，请先确认 Codex 已在本机运行过任务，然后点击「重新连接 Codex 日志」。

## 验证

```bash
./test.sh
```

默认测试使用临时日志，不会打开 Chrome。要验证真实窗口，请确保 Codex 桌面端正在运行，再执行以下命令。测试会用临时浏览器配置打开抖音，检查无关任务不会关窗、匹配的任务会关闭专用进程，以及原有 Chrome 进程仍然运行。

```bash
ASYNCFISH_LIVE=1 ./test.sh --filter liveChromeRoundTrip
```
