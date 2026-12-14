# AsyncFish · 异步摸鱼 ｜ 仅支持 macOS 14 及以上版本

<img align="right" src="AsyncFish.png" width="278" alt="程序员躺着刷手机，屏幕里的 Agent 正忙着写代码">

**Agent 开工，我摸鱼。Agent 收工，我上班。**

在 Mac 上向 Codex 发送任务。如果 5 秒后任务还在运行，AsyncFish 就打开一个独立的抖音网页窗口。任务结束或中断时，窗口自动关闭。如果你仍在看抖音，焦点会回到 Codex。

## 使用指南

### 1. 打开应用

已有 `AsyncFish.app` 时，双击打开「工时统计」。关闭窗口后，点屏幕顶部菜单栏的小鱼，选择「工时统计」即可回来。

从源码运行需要 **Google Chrome、Codex 桌面端和 Swift 6**。先在 Codex 里运行一次任务，让它创建会话日志。安装 Xcode 或 Apple 命令行工具后，在终端执行以下命令。

```bash
git clone https://github.com/zhuhaoran666/AsyncFish.git
cd AsyncFish
./build.sh
open .build/AsyncFish.app
```

已在 Apple Silicon 上测试。应用使用本地临时签名，可以把 `.build/AsyncFish.app` 移到「应用程序」。默认不开机自启。

### 2. 先试开，再发任务

1. **试开窗口。** 点击右上角「试开抖音 10 秒」。抖音窗口出现后会自动关闭。首次使用可能需要单独登录抖音。
2. **开始计时。** 左上角可选项目或新建项目，也可以沿用「默认项目」。点击「开始上班」。
3. **试一次自动开关。** 回到 Codex，发送一个预计超过 5 秒的任务，例如「请在终端等待 15 秒，结束后回复完成」。保持 Codex 在前台，等抖音弹出。任务结束后，窗口会自动关闭。
4. **结束计时。** 点击「愉快下班」保存班次。在「全部项目」下拉框里选择项目，查看历史和累计时长。

**窗口实录** · 左侧是 AsyncFish，右侧是自动弹出的抖音网页版。任务结束时，抖音窗口关闭，工作计时恢复。

<p align="center"><img src="docs/images/douyin-popup.gif" width="850" alt="AsyncFish 等待 5 秒后自动打开抖音，浏览动物分类时摸鱼时长增加，任务结束后窗口自动关闭"></p>

演示用本地测试事件触发开关窗，两扇窗口同步录制后并排展示。动图已加速，省略了登录提示和手动选择「动物」分类的过程。若登录框显示不全，可在抖音窗口按 <kbd>⌘</kbd> + <kbd>−</kbd> 缩小网页。

<details>
<summary>单独查看工时面板的计时过程</summary>

<p align="center"><img src="docs/images/shift-demo.gif" width="660" alt="从开始上班到愉快下班，Agent 运行时工作计时暂停，抖音开窗后摸鱼计时增加"></p>

</details>

### 3. 看懂工时

<p align="center"><img src="docs/images/menu-clock.png" width="342" alt="菜单栏里的本班计时卡片和摸鱼占比"></p>

| 指标 | 怎么算 |
| --- | --- |
| 总时长 | 从「开始上班」到「愉快下班」的自然时间，跨天连续计算 |
| 摸鱼 | 班内专用抖音窗口打开的时间，最小化或切到后台也算。自己另开的抖音页面不算 |
| 工作 | 班内日志监听正常，且没有已跟踪的 Agent 任务在运行的时间。并行任务全部停止后恢复计时 |
| 摸鱼占比 | 摸鱼时长 ÷ 总时长 |

工作与摸鱼独立计时。比如上班 60 分钟，Agent 运行了 40 分钟，其中抖音打开了 25 分钟。统计结果是工作 20 分钟、摸鱼 25 分钟，等待开窗等剩余 15 分钟只计入总时长。若 Agent 空闲时手动试开抖音，两项都会增加。

项目是手动选择的统计标签，不会自动绑定代码路径。左上角选择本次上班的项目，右侧筛选统计范围。下图使用示例数据。

<p align="center"><img src="docs/images/work-history.png" width="660" alt="按项目查看累计工时、进行中的班次和历史记录"></p>

### 4. 从菜单栏控制自动开窗

点击 Mac 顶部的小鱼调整设置。**上下班只控制统计。** 下班后也想停止弹窗，请一并关闭「自动摸鱼」。

| 操作 | 效果 |
| --- | --- |
| 自动摸鱼 | 默认开启。关闭时取消开窗并退出专用浏览器，班内仍记录工作时间 |
| 仅在 Codex 位于前台时打开 | 默认选中。延迟结束时已切到其他应用，就跳过本轮 |
| 开启延迟 | 立即、5、10、30 或 60 秒，从下一轮生效 |
| 跳过本轮 / 关闭本次抖音 | 取消本轮等待，或提前关掉窗口 |
| 退出 AsyncFish | 结束监听并退出专用 Chrome。未下班的记录会在下次启动时恢复 |

**没有自动弹出？** 先试开 10 秒，确认 Chrome 可用。检查「自动摸鱼」已勾选，再从 Codex 桌面端手动发起新任务。启动监听前就已开始的任务不会回放。若提示无法读取日志，先在 Codex 里运行一次任务，再点「重新连接 Codex 日志」。

## 设计框架

```mermaid
flowchart TD
    A[Codex 本机 JSONL 日志] --> B[CodexMonitor + RolloutReader]
    B -->|用户发起的任务事件| C[SessionManager]
    C -->|任务归属与阶段| D[BreakController]
    D -->|延迟、前台检查、退出| E[DouyinController]
    E --> F[独立 Chrome 抖音窗口]
    B -->|并行任务状态| G[WorkClock]
    D -->|实际窗口状态| G
    H[开始上班 / 愉快下班] --> G
    G --> I[菜单栏与工时统计]
    G --> J[本地 shifts.json]
```

### 任务和窗口如何配对

- [CodexMonitor](Sources/AsyncFish/CodexMonitor.swift) 监听 `~/.codex/sessions`，也支持 `CODEX_HOME`。FSEvents 负责发现文件变动，每 0.5 秒补查已知文件的长度和文件号，避免错过 Codex 保持文件打开时的追加写入。[RolloutReader](Sources/AsyncFish/RolloutReader.swift) 从文件末尾增量解析完整事件行。
- [SessionManager](Sources/AsyncFish/SessionManager.swift) 按日志文件和 `turn_id` 配对。第一个触发的会话拥有窗口，其他会话结束时不会误关它。自动化心跳和子任务不触发开窗。
- [BreakController](Sources/AsyncFish/BreakController.swift) 负责延迟、焦点和关窗。[DouyinController](Sources/AsyncFish/DouyinController.swift) 直接启动 Chrome App Mode，请求 450 × 800 的初始窗口，检查进程和窗口状态，无需模拟鼠标键盘、截图或辅助功能控制。
- [WorkClock](Sources/AsyncFish/WorkClock.swift) 分别记录实际开窗时间和所有受跟踪任务均停止的时间。[WorkMenu](Sources/AsyncFish/WorkMenu.swift) 与 [TimeViews](Sources/AsyncFish/TimeViews.swift) 显示班次和项目汇总。

### 数据与兼容性

工时写入 `~/Library/Application Support/AsyncFish/shifts.json`，只保存项目名、班次编号、时间和时长。状态切换时保存，上班期间另每 30 秒保存一次。应用退出期间只计入未结束班次的总时长。

专用 Chrome 配置保存在 `~/Library/Application Support/AsyncFish/Chrome`，保留登录和缓存。任务结束时会退出整个专用实例，请勿在其中打开需要长期保留的页面。日常 Chrome 使用其他配置目录。AsyncFish 在本地处理日志，不会把对话、代码或项目路径传给抖音。

已核对 Codex Desktop 内置 CLI 0.177.4 的日志格式。依赖 `task_started` 的 `turn_attribution.turn_trigger` 和结束事件 `task_complete`、`turn_aborted` 或 `task_failed`。客户端升级可能改变这些字段。等待用户审批时还没有稳定的独立事件，可以手动点「关闭本次抖音」。

### 本地验证

```bash
# 临时日志和工时测试，不打开浏览器
./test.sh

# 使用临时配置打开真实抖音窗口，需要 Codex 桌面端在运行
ASYNCFISH_LIVE=1 ./test.sh -c release
```
