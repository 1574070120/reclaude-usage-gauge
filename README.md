# reclaude-usage-gauge

一个 macOS 桌面仪表（应用名 **Claude Meter**），一眼看清 Claude 的额度：5 小时窗口什么时候重置（本地时间）、5h 和周额度各用了多少，以及按当前节奏会不会提前用完。

![科技仪表 · 吃紧](docs/snapshots/tech-tight.png)

## 特点

- **不用点开**：仪表浮在所有窗口和全屏应用之上，5h 重置钟点、剩余时长、5h / 周 / 模型额度常驻显示
- **看节奏而不只是用量**：LED 亮格对比 ▼ 时间游标，用得比时间快时颜色抬到琥珀
- **本地时区**：所有时间按系统时区显示，不出现 UTC
- **两种外观**：科技 / 机甲；三档大小；拖到屏幕边缘收成小球
- **不绑定账号**：指标和取数方式由配置文件决定，也可以接任意命令或 JSON 文件

## 环境

- macOS 14+，Apple Silicon
- Swift 5.9+（Xcode 或 Command Line Tools，无需 Xcode 工程）

## 运行

```bash
scripts/bundle.sh                     # 生成 dist/ClaudeMeter.app，拖进"应用程序"即可
swift run ClaudeMeter                 # 直接跑，实时数据
swift run ClaudeMeter --demo tight    # 演示数据：easy | tight | critical
swift run ClaudeMeter --skin mecha    # 外观：tech | mecha
```

## 数据来源

- **Claude Code 状态栏（推荐）**：菜单里点"接入 Claude Code 状态栏"，会把 Claude Code 交给状态栏的 `rate_limits` 存一份到本地，原来的状态栏显示不变。修改 `~/.claude/settings.json` 前会先备份，再点一次即可恢复
- **用量接口**：读取 Claude Code 存在钥匙串里的登录令牌，只发往 `api.anthropic.com`，不落盘、不打日志
- **自定义**：在 `~/Library/Application Support/ClaudeMeter/config.json` 里配置命令或文件来源

配置格式、界面设计和实现细节见 [docs/DESIGN.md](docs/DESIGN.md)。

> 本项目是个人工具，与 Anthropic 无官方关联。
