local G = GLOBAL
local I18n = require("lh/i18n")
I18n.SetLanguage(GetModConfigData("language"))
local L = I18n.Text

PrefabFiles = { "lh_units", "lh_arena", "lh_portals", "lh_opponent" }

modimport("scripts/lh/actions.lua")
modimport("scripts/lh/portals.lua")

AddPrefabPostInit("world", function(world)
    if world.ismastersim and world:HasTag("forest") then
        world:AddComponent("lh_manager")
    end
end)

AddUserCommand("lh", {
    prettyname = L("Last Hit Trainer", "补刀训练场"),
    desc = L("/lh to enter, /lh time 5 for 5 minutes, /lh melee or /lh ranged to pick a style, /lh pvp to host, /lh join to join, /lh restart to restart, /lh end to finish or forfeit, /lh exit to return.",
        "/lh 进入训练岛，/lh time 5 设置 5 分钟，/lh melee 近战，/lh ranged 远程，/lh pvp 等待对手，/lh join 加入，/lh restart 重开，/lh end 提前结束或认输，/lh exit 返回。"),
    permission = G.COMMAND_PERMISSION.USER,
    slash = true, usermenu = false, servermenu = false, vote = false,
    params = { "action", "minutes", "revision" }, paramsoptional = { true, true, true },
    serverfn = function(params, caller)
        if not caller or not caller:IsValid() then return end
        local manager = G.TheWorld.components.lh_manager
        if manager then
            manager:Command(caller, params.action, params.revision, params.minutes)
        elseif caller.components.talker then
            caller.components.talker:Say(L("Return to the surface to start training.", "请回到地表再进入训练场。"))
        end
    end,
})

-- The stock classified entity is private to its owner. Declare the same fields on
-- both ends and draw from snapshots, including when the HUD is recreated.
local function refresh(c)
    local p = G.ThePlayer
    if p and p.player_classified == c then
        require("lh/unitvisual").RefreshPerspective()
        if p.HUD and p.HUD.controls and p.HUD.controls.lh_panel then
            p.HUD.controls.lh_panel:Refresh(c._lh)
        end
    end
end

AddPrefabPostInit("player_classified", function(c)
    c._lh = {}
    for _, key in ipairs({ "phase", "mode", "left", "wave", "nextwave", "hits", "denies",
        "misses", "other_hits", "other_denies", "other_misses", "winner", "team",
        "style", "other_style", "ai_follow", "minutes", "points", "other_points",
        "assist", "bonus", "other_bonus", "tier", "other_tier", "confirm", "elapsed",
        "reason", "vote", "vote_left", "revision" }) do
        c._lh[key] = G.net_ushortint(c.GUID, "lh." .. key, "lh_paneldirty")
    end
    c._lh.opponent = G.net_string(c.GUID, "lh.opponent", "lh_paneldirty")
    if not G.TheNet:IsDedicated() then
        c:ListenForEvent("lh_paneldirty", refresh)
        c:DoStaticTaskInTime(0, refresh)
    end
end)

if not G.TheNet:IsDedicated() then
    AddClassPostConstruct("widgets/controls", function(controls)
        local Panel = require("widgets/lh_panel")
        controls.lh_panel = controls.top_root:AddChild(Panel(controls.owner))
        local c = controls.owner and controls.owner.player_classified
        if c and c._lh then
            require("lh/unitvisual").RefreshPerspective()
            controls.lh_panel:Refresh(c._lh)
        end
    end)
end
