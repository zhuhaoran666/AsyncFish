<p align="center"><img src="AsyncFish.png" width="280" alt="咸鱼躺着刷手机，电脑里的 Agent 正忙着写代码"></p>
<h1 align="center">AsyncFish · 异步摸鱼</h1>
<p align="center"><strong>Agent 开工，我摸鱼。Agent 收工，我上班。</strong></p>

AsyncFish 是一款设计中的 macOS 菜单栏工具。它把刷抖音的时间限定在等待 Codex 的这段空档里。

## 一次摸鱼

假设你让 Codex 修一个测试。前 5 秒什么都不会发生。如果任务还在跑，AsyncFish 会打开一个独立的抖音网页窗口。等这轮任务结束，窗口自动关闭，焦点回到 Codex。你也可以提前关掉它，这一轮不会再弹出。

## 第一版设计

| 模块 | 职责 |
| --- | --- |
| CodexMonitor | 增量读取本机 Codex 会话事件，按 turn_id 关联 task_started 和 task_complete |
| SessionManager | 管理 5 秒延迟、手动关闭和任务结束，忽略其他轮次的完成事件 |
| DouyinController | 用 Swift Process 启动专用 Chrome 实例，使用独立用户目录和 450 × 800 的初始窗口 |
| AsyncFishApp | 在菜单栏提供开关，使用 AppKit 恢复焦点 |

直接调用系统接口，无需模拟鼠标或键盘。只管理 AsyncFish 自己启动的浏览器实例。若无法确认实例归属，保留窗口。

## 开发状态

目前是设计稿，尚无可运行版本。首轮验证计划如下。

- [ ] 短任务结束后取消定时器，避免延迟弹窗。
- [ ] 用两个并发任务验证窗口只跟随触发它的那一轮。
- [ ] 验证手动关窗、任务中断和 Codex 异常退出。
- [ ] 保持日常 Chrome 窗口和已有抖音标签页不受影响。
