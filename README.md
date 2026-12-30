<p align="center">
  <img src="assets/modicon.png" width="112" height="112" alt="Last Hit Trainer · 补刀训练场">
</p>

# Last Hit Trainer · 补刀训练场

**Don't Starve Together · 饥荒联机版**　|　[English guide](docs/guide.en.md)　|　[中文指南](docs/guide.zh-CN.md)　|　[Contributing / 参与贡献](CONTRIBUTING.md)　|　[MIT](LICENSE)

Practice last hits and denies on a dedicated island in your existing world. Train solo, play against three levels of AI, or challenge a friend to a 1v1 duel. Players compete for creeps and can't damage each other. World PvP can stay off.

在已有世界的独立训练岛上练习正补和反补。支持单人练习、三档 AI 和双人对抗。双方只争夺小兵，不能互相攻击，无需开启世界 PvP。

| Feature / 功能 | English | 简体中文 |
| --- | --- | --- |
| Timing / 节奏 | 1–60 minutes per round, waves every 30 seconds | 每局 1～60 分钟，每 30 秒出兵 |
| Attacks / 攻击 | Choose melee or ranged for each side. Move to cancel the windup. | 双方独立选择近战或远程，走位可取消前摇 |
| Targeting / 选兵 | Click the creep or its health bar. Gold marks your kill threshold. | 点击小兵或血条选中目标，金线标出斩杀线 |
| Scoring / 计分 | Melee earns 10/5 points per last hit/deny. Ranged earns 15/8. | 近战正补 10 分、反补 5 分，远程 15 分、8 分 |
| Catch-up / 追分 | Optional damage and point bonuses at 30 and 60 points behind | 落后 30 或 60 分时提高伤害并奖励积分，可关闭 |

## Quick start

> **Back up your world first.** The mod creates a permanent 11 × 7 tile island. Disabling it leaves the land in place.

1. Extract `last_hit_simulation.zip` into the game's `mods/` folder. From source, copy the files listed [below](#installation-layout) into `mods/last_hit_simulation/`. The host and all players need the same version.
2. Enable **Last Hit Trainer** under **Server Mods**. The host selects **Language / 语言** for everyone. English is the default.
3. Start the surface world. Right-click the blue portal near the Florid Postern or type `/lh`. Choose your attack style, duration and mode.
4. Click red creeps to last-hit them. Deny blue creeps marked **D** below half health. Type `/lh exit` to return. Leaving a live duel forfeits the round.

Read the [English player guide](docs/guide.en.md) for commands, scoring, AI behavior, PvP and dedicated server settings.

## 快速开始

> **请先备份世界。** 模组会在海上生成一座 11 × 7 格的永久小岛，停用后陆地仍会保留。

1. 将 `last_hit_simulation.zip` 解压至游戏的 `mods/` 目录。若使用源码包，请按[下方目录](#installation-layout)复制文件。房主和所有玩家需使用相同版本。
2. 房主在「服务器模组」中启用「补刀训练场」。点击齿轮，将「Language / 语言」从默认的英文切换为「简体中文」。修改后重启世界，设置对所有玩家生效。
3. 在地表右键点击绚丽之门附近的蓝色传送塔，或输入 `/lh`。选择攻击方式、时长和训练模式。
4. 左键点击红兵正补，蓝兵低于半血并出现「反」时可反补。输入 `/lh exit` 返程，真人局中途退出会判负。

完整指令、计分规则、AI 难度、真人对抗和专服配置请查看[中文玩家指南](docs/guide.zh-CN.md)。

## Installation layout

从源码安装时只需复制以下文件和目录。Keep this layout when installing from source.

```text
mods/
└── last_hit_simulation/
    ├── modinfo.lua
    ├── modmain.lua
    ├── modicon.xml
    ├── modicon.tex
    ├── scripts/
    └── LICENSE
```

## Contributing · 参与贡献

Bug reports, balance experiments, translations and code changes are welcome. The [contribution guide](CONTRIBUTING.md) covers Lua 5.1 tests, in-game checks and packaging.

欢迎反馈问题、提供平衡性测试数据、改进翻译或提交代码。[贡献指南](CONTRIBUTING.md)包含源码结构、Lua 5.1 测试、游戏内验收和打包方法。

## License · 许可证

This community mod is released under the [MIT License](LICENSE). It uses game assets at runtime. The game and its assets are separate from this distribution.

本社区模组采用 [MIT 许可证](LICENSE)。模组运行时调用游戏资源，分发包不含游戏本体及其原版素材。
