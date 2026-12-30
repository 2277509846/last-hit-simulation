# Contributing · 贡献指南

[Home / 项目首页](README.md)　|　[English](#english)　|　[简体中文](#简体中文)　|　[Tests / 测试](#tests)　|　[Packaging / 打包](#packaging)

## English

You can help by reporting a missed click, testing an AI decision, translating an awkward label, or submitting a fix. Reports and patches are welcome in English or Chinese.

### Report a problem

- Include the game build, mod version, language, server type and whether you were the host or a joining player.
- List the steps, expected result and actual result. For timing or scoring bugs, include mode, both attack styles, match length, catch-up setting, score gap and target HP at impact.
- A short clip or a few relevant log lines help. Remove account IDs, IP addresses, tokens, private paths and chat before sharing. Keep world saves and full logs out of the repository.

For example, if a deny fails at half health, try **150 HP and 149 HP** on a melee creep. Only the second attempt should be allowed. Record both results.

### Make a change

1. Start from `main` in a Git checkout. Create a focused branch with `git switch -c fix/deny-hint`. Use a disposable world for in-game checks. The island persists after the mod is disabled.
2. Find the relevant code in the [source map](#source-map). Keep Lua 5.1 compatibility, UTF-8 text, four-space indentation and LF line endings. Keep timing and scoring decisions on the server.
3. For a bug fix, add a test that reproduces it. For a visible change, update both languages and the [English](docs/guide.en.md) and [Chinese](docs/guide.zh-CN.md) guides as needed. Keep command names independent of the display language.
4. Run the [tests](#tests) and `git diff --check`. Stage only the intended files, review `git diff --cached` and commit.
5. Describe the change, why it helps and what you tested. Mention any checks you skipped. For UI changes include both languages when possible. Submit a pull request if a remote is available, or create patch files with `git format-patch -o ../patches main..HEAD`.

Contribute only work you can share under the project's [MIT License](LICENSE). Use references to built-in game assets. Keep extracted game files out of the repository.

## 简体中文

欢迎用中文或英文反馈问题、改进翻译、测试数值或贡献代码。一次可复现的误点记录也很有帮助。

### 反馈问题

- 写明游戏版本、模组版本、语言、服务器类型，以及你是房主还是加入者。
- 列出复现步骤、预期结果和实际结果。出手或计分问题请补充对局模式、双方攻击方式、时长、追分开关、分差和命中时的小兵血量。
- 可以附短视频或相关日志片段。分享前请隐去账号、IP 地址、令牌、私人路径和聊天内容。请勿提交世界存档或完整日志。

例如，怀疑半血反补失效时，可分别点击剩余 **150 血和 149 血**的友方近战兵。只有后者允许反补，请记录两次结果。

### 提交修改

1. 在 Git 仓库中从 `main` 创建分支，例如 `git switch -c fix/deny-hint`。每个分支聚焦一项改动。游戏内验证请使用测试世界，停用模组后训练岛仍会保留。
2. 按[源码导航](#source-map)找到相关模块。代码兼容 Lua 5.1，使用 UTF-8、四个空格缩进和 LF 换行。出手时序和计分由服务器判定。
3. 修复问题时先补充能复现问题的测试。界面有变动时同步更新中英文文案，按需修订[中文指南](docs/guide.zh-CN.md)和[英文指南](docs/guide.en.md)。聊天指令名称保持语言无关。
4. 运行[测试](#tests)和 `git diff --check`。仅暂存相关文件，用 `git diff --cached` 检查后提交。
5. 说明改了什么、解决了什么问题、做过哪些验证和哪些尚未验证。界面改动尽量附双语截图。有远程仓库时可发起合并请求，本地协作可用 `git format-patch -o ../patches main..HEAD` 导出补丁。

请仅贡献可按本项目 [MIT 许可证](LICENSE)分享的内容。游戏内置资源使用引用方式加载，请勿提交从游戏中提取的素材。

## Source map

| Path / 路径 | Responsibility | 职责 |
| --- | --- | --- |
| [modinfo.lua](modinfo.lua), [modmain.lua](modmain.lua) | Mod settings, bootstrap, commands and private HUD data | 模组设置、初始化、指令和玩家私有界面数据 |
| [scripts/components/lh_manager.lua](scripts/components/lh_manager.lua) | Entry, invitations, round state, votes and return trips | 进岛、邀请、对局状态、投票和返程 |
| [scripts/lh/match.lua](scripts/lh/match.lua), [bot.lua](scripts/lh/bot.lua), [tuning.lua](scripts/lh/tuning.lua) | Simulation, AI decisions and balance values | 兵线模拟、AI 决策和数值 |
| [island.lua](scripts/lh/island.lua), [arena.lua](scripts/lh/arena.lua), [portals.lua](scripts/lh/portals.lua) | Island generation, player protection and travel | 造岛、角色保护和传送 |
| [actions.lua](scripts/lh/actions.lua), [picking.lua](scripts/lh/picking.lua) | Input, targeting and attack windup | 操作、选兵和攻击前摇 |
| [laneview.lua](scripts/lh/laneview.lua), [unitvisual.lua](scripts/lh/unitvisual.lua), [prefabs](scripts/prefabs/) | World entities, health bars and score feedback | 世界实体、血条和得分飘字 |
| [lh_panel.lua](scripts/widgets/lh_panel.lua), [panelstrings.lua](scripts/lh/panelstrings.lua), [i18n.lua](scripts/lh/i18n.lua) | UI layout, bilingual labels and language selection | 界面布局、双语文案和语言选择 |
| [tests/](tests/) | Standalone Lua 5.1 tests with simulated game objects | 使用模拟游戏对象的独立 Lua 5.1 测试 |

## Tests

Run from the project root with **Lua 5.1**. Each file gets its own interpreter so simulated game objects stay isolated. Tests use `setfenv` and need no game installation. Replace `lua` with `lua5.1` if needed.

从项目根目录使用 **Lua 5.1** 运行。每个测试文件独立启动解释器，避免模拟环境互相影响。测试用到了 `setfenv`，无需安装游戏。如果本机可执行文件名是 `lua5.1`，请替换下方的 `lua`。

**PowerShell**

```powershell
lua -v
foreach ($spec in Get-ChildItem -LiteralPath tests -File -Filter '*_spec.lua') {
    lua $spec.FullName
    if ($LASTEXITCODE -ne 0) { throw $spec.Name }
}
```

**Bash**

```bash
lua -v
for spec in tests/*_spec.lua; do
    lua "$spec" || exit 1
done
```

The island tests deliberately simulate failed tile writes to check rollback. Check the final result and exit code. For a single suite, run `lua tests/island_spec.lua`.

造岛测试会主动模拟地皮写入失败，验证回滚。请以最终测试结果和退出码为准。单独运行该组可用 `lua tests/island_spec.lua`。

### In-game checks · 游戏内验证

| Change / 改动 | What to verify | 验证内容 |
| --- | --- | --- |
| Combat / 战斗 | Move during windup. Check projectile impact and bonus thresholds at gaps of 29, 30, 59 and 60. | 走位取消前摇，检查弹道命中和分差 29、30、59、60 时的奖励档位。 |
| PvP / 真人对抗 | Use two clients. Check ally colors, a restart vote, side swap, forfeit and return positions. | 用两个客户端检查阵营颜色、重开投票、换边、认输和返程位置。 |
| Interface / 界面 | Restart once per language. Check menu, scoreboard, invites and results for clipping. | 分别切换语言并重启，检查菜单、计分板、邀请和结算文字是否截断。 |
| World / 世界 | Reload the same test world. Check for duplicate islands, portal access and safe exits. | 重载同一测试世界，检查岛屿是否重复、传送塔是否可用、返程是否安全。 |

## Packaging

Run these commands from the repository root after committing. Both ZIPs use the files in `HEAD`. The first is the installable mod. The second is the complete tracked source tree. Keep generated archives under `dist/`, which Git ignores.

提交后从仓库根目录执行以下命令。两份 ZIP 均使用 `HEAD` 中的文件，未提交的修改不会打包。第一份可直接安装，第二份包含全部受版本控制的源码。生成物放在 Git 已忽略的 `dist/` 中。

```sh
mkdir -p dist
git archive --format=zip --prefix=last_hit_simulation/ --output=dist/last_hit_simulation.zip HEAD LICENSE modinfo.lua modmain.lua modicon.xml modicon.tex scripts
git archive --format=zip --prefix=last-hit-simulation/ --output=dist/last-hit-simulation-source.zip HEAD
```

In PowerShell, replace `mkdir -p dist` with `New-Item -ItemType Directory -Force -Path dist`. The icon source is [assets/modicon.png](assets/modicon.png). If you replace the artwork, update the packaged texture and atlas together.

PowerShell 中请将首行换成 `New-Item -ItemType Directory -Force -Path dist`。图标原图位于 [assets/modicon.png](assets/modicon.png)。替换原画时请同步更新安装包中的纹理和图集。
