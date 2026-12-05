# reclaude-usage-gauge

**Reclaude Gauge** 是 reclaude（`rec`）的 macOS 桌面用量仪表：一眼看清当前 reclaude 账号的 5 小时窗口什么时候重置（本地时间）、5h / 周 / 模型额度各用了多少，以及按当前节奏会不会提前用完。

![机甲仪表 · 超计划](docs/snapshots/tight.png)

## 一键部署

```bash
curl -fsSL https://raw.githubusercontent.com/follow-light/reclaude-usage-gauge/main/scripts/install.sh | bash
```

已经 clone 了仓库的话：

```bash
scripts/install.sh
```

脚本会检查环境、编译、安装到 `/Applications`（没有写权限时装到 `~/Applications`，不需要 sudo）、读一次 reclaude 用量做自检，然后启动。可重复运行，用于升级。加 `--no-open` 只安装不启动。

### 给 AI Agent

把下面这段直接发给 Claude Code、Codex 等编程 Agent 即可：

```text
在这台 Mac 上安装 Reclaude Gauge：运行
curl -fsSL https://raw.githubusercontent.com/follow-light/reclaude-usage-gauge/main/scripts/install.sh | bash
脚本不需要交互，也不需要 sudo。成功的标志是输出里有"已启动"，并打印出 5h / 7d 的用量。
如果报错缺少 swift，告诉我运行 xcode-select --install；如果提示没找到 reclaude 数据目录，告诉我先 rec login。
```

## 特点

- **跟着 reclaude 走**：读取 reclaude 当前选中账号的用量，切换账号后仪表自动跟随
- **不碰令牌、不联网**：用量由 reclaude 自己拉取，仪表只读本地文件
- **不用点开**：仪表浮在所有窗口和全屏应用之上，重置钟点、剩余时长和各项额度常驻显示
- **看是否按计划在用**：▼ 游标是计划进度，旁边的 `+12` / `−30` / ✓ 直接说明超了、省了还是正好；配上工作时段后，周额度只按上班时间算进度，还会给出今日额度和这个 5h 窗口的周份额
- **本地时区**：所有时间按系统时区显示，不出现 UTC
- **机甲外观**：白色装甲 + 驾驶舱屏幕；三档大小；拖到屏幕边缘收成小球

## 环境

- macOS 14+，Apple Silicon
- Swift 5.9+（Command Line Tools 即可：`xcode-select --install`）
- 已安装并登录 reclaude（`rec login`）

## 开发

```bash
swift run ReclaudeGauge                 # 直接跑，实时数据
swift run ReclaudeGauge --parse-usage   # 检查能否读懂当前账号的 usage.json
swift run ReclaudeGauge --demo tight    # 演示数据：easy | roomy | tight | overdraw | critical
swift run ReclaudeGauge --snapshot docs/snapshots   # 重新导出截图
scripts/bundle.sh                       # 只生成 dist/ReclaudeGauge.app
```

## 数据来源

| 文件 | 作用 |
| --- | --- |
| `~/.rec/claude/current` | 当前选中的账号 |
| `~/.rec/claude/accounts/<id>/usage.json` | reclaude 拉取的 5h / 周 / 按模型周额度 |

数据目录可用环境变量 `RECLAUDE_HOME` 指定。也可以在 `~/Library/Application Support/ReclaudeGauge/config.json` 里加命令或文件来源，接入别的额度。

配置格式、界面设计和实现细节见 [docs/DESIGN.md](docs/DESIGN.md)。

## 卸载

```bash
rm -rf /Applications/ReclaudeGauge.app ~/Applications/ReclaudeGauge.app ~/Library/Application\ Support/ReclaudeGauge
```
