local G = GLOBAL
local L = require("lh/i18n").Text
G.STRINGS.NAMES.LH_ENTRANCE = L("Last Hit Island", "补刀训练岛")
G.STRINGS.NAMES.LH_RETURN = L("Return Portal", "返程传送塔")

local travel = AddAction("LH_PORTAL", L("Travel", "前往"), function(act)
    local portal = act.target and act.target.components.lh_portal
    return portal and portal:Use(act) or false
end)
travel.rmb = true
travel.priority = 10
travel.distance = 2
travel.invalid_hold_action = true
travel.silent_fail = true
travel.stroverridefn = function(act)
    return act.target and act.target.prefab == "lh_return"
        and L("Return", "返回原处") or L("Enter Last Hit Island", "进入补刀训练岛")
end

AddComponentAction("SCENE", "lh_portal", function(target, doer, actions, right)
    if right and doer:HasTag("player") and not doer:HasTag("playerghost")
        and doer:HasTag("lh_training") == (target.prefab == "lh_return") then
        G.table.insert(actions, travel)
    end
end)

-- An ActionHandler with no destination performs the action (or sends its
-- preview RPC) on arrival without entering a busy state. An instant action
-- would bypass locomotion entirely.
AddStategraphActionHandler("wilson", G.ActionHandler(travel))
AddStategraphActionHandler("wilson_client", G.ActionHandler(travel))

local function Clear(pt)
    local map = G.TheWorld.Map
    return map:IsLandTileNoDocksAtPoint(pt.x, 0, pt.z)
        and not map:IsTemporaryTileAtPoint(pt.x, 0, pt.z)
        and not map:IsGroundTargetBlocked(pt)
        and map:IsDeployPointClear(pt, nil, 1.5)
end

local function Entrance(door)
    local world = G.TheWorld
    if world._lh_entrance and world._lh_entrance:IsValid() then return end

    -- Start to the right of the Florid Postern at the default camera angle.
    -- Fan out around existing buildings without moving anything in the save.
    local pos = door:GetPosition()
    for _, radius in G.ipairs({ 5, 6, 4, 8, 10 }) do
        local offset = G.FindWalkableOffset(pos, 225 * G.DEGREES, radius, 24, false, false, Clear)
        if offset then
            local gate = G.SpawnPrefab("lh_entrance")
            gate.Transform:SetPosition(pos.x + offset.x, 0, pos.z + offset.z)
            world._lh_entrance = gate
            gate:ListenForEvent("onremove", function() gate:Remove() end, door)
            return
        end
    end
end

local function OnDoor(door)
    if G.TheWorld.ismastersim and G.TheWorld:HasTag("forest") then
        -- Wait for the map, the final position and the previous construction
        -- stage's removal, both on save load and during an upgrade.
        door:DoTaskInTime(0, Entrance)
    end
end
AddPrefabPostInit("multiplayer_portal", OnDoor)
AddPrefabPostInit("multiplayer_portal_moonrock_constr", OnDoor)
AddPrefabPostInit("multiplayer_portal_moonrock", OnDoor)

local function OnIslandReady(world, site)
    local gate = world._lh_return
    if not gate or not gate:IsValid() then
        gate = G.SpawnPrefab("lh_return")
        world._lh_return = gate
    end
    gate.Transform:SetPosition(site.x, 0, site.z + 4.7)
end

AddPrefabPostInit("world", function(world)
    if world.ismastersim and world:HasTag("forest") then
        world:ListenForEvent("lh_island_ready", OnIslandReady)
    end
end)
