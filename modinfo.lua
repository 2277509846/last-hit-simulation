-- The mod list opens before a world's settings are loaded.
local chinese = locale == "zh" or locale == "zhr" or locale == "zht"
name = chinese and "补刀训练场" or "Last Hit Trainer"
description = chinese and [[绚丽之门旁右键传送或输入 /lh 进入训练岛。
训练场默认使用英文。在模组设置的「Language / 语言」中可切换为简体中文。
单人练习、三档 AI 或真人 1v1 补刀。每局可选 1～60 分钟，默认 10 分钟。
进岛后用菜单或 /lh time 5 设置时长，场内点击计分板旁的重开按钮。
双方可分别选择近战或远程。近战正补 10 分、反补 5 分，远程正补 15 分、反补 8 分。
追分奖励可关闭。落后 30 或 60 分时，伤害升至 55 或 60，补刀还有额外积分。
/lh pvp 等待对手，好友输入 /lh 确认加入。
/lh menu 选模式，/lh restart 重开，/lh end 提前结算或认输，/lh exit 返回。
真人局双方同意才换边重开，提前退出判负。无需世界 PvP。
启用后会在地表海域生成永久小岛，停用后保留陆地。建议先备份存档。
本地联机需要房主和加入者安装相同版本。]] or
[[Right-click the portal near the Florid Postern or type /lh to enter Last Hit Island.
Practice last hits and denies solo, against three AI levels, or in a 1v1 duel. World PvP can stay off.
Choose melee or ranged independently. Melee earns 10/5 points per last hit/deny, ranged earns 15/8.
Optional catch-up bonuses boost damage and points at deficits of 30 and 60 points.
Pick 1 to 60 minutes in the menu (default 10) or type /lh time 5 for a five-minute round.
Host with /lh pvp. Your friend can type /lh to join. Both players must agree to restart and swap sides.
Use /lh menu to select a mode, /lh restart to restart, /lh end to finish or forfeit, and /lh exit to return.
Back up your world first. The island remains on the map after you disable this mod.
All players need the same mod version. The host selects English (default) or Simplified Chinese in mod settings.]]
author = "Last Hit Simulation"
version = "1.7.0"
icon_atlas = "modicon.xml"
icon = "modicon.tex"
api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false
all_clients_require_mod = true
client_only_mod = false
server_only_mod = false
server_filter_tags = { "Last Hit Trainer", "补刀训练场" }

configuration_options = {
    {
        name = "language",
        label = "Language / 语言",
        hover = chinese and "选择所有玩家的训练场界面和提示语言。默认英文。"
            or "Select the training interface and messages for everyone in this world. Defaults to English.",
        options = {
            { description = "English", data = "en" },
            { description = "简体中文", data = "zh" },
        },
        default = "en",
    },
}
