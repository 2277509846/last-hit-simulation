-- All placement, teleportation and player state changes run on the server.
local Island = require("lh/island")
local L = require("lh/i18n").Text
local M = {}
local occupied = {}
local ignoreTags = { "INLIMBO", "FX", "CLASSIFIED", "DECOR", "lh_arena", "lh_portal" }

local function StableLand(map, x, z)
    return map:IsLandTileNoDocksAtPoint(x, 0, z)
        and not map:IsTemporaryTileAtPoint(x, 0, z)
        and not map:IsPointInSharkBoiArena(x, 0, z)
        and not map:IsPointInWagPunkArena(x, 0, z)
        and map:GetVirtualRoomSetNameAtPoint(x, 0, z) == nil
end

local function CanEnter(player)
    if not TheWorld.ismastersim or not TheWorld:HasTag("forest") then
        return false, L("Return to the surface to start training.", "请在地表世界开始训练。")
    end
    if not player:IsValid() or occupied[player] or player:HasTag("playerghost")
        or player:HasTag("spawnprotection")
        or not player.components.health or player.components.health:IsDead()
        or player._despawning or player.is_teleporting or player.migration
        or player.sg:HasAnyStateTag("busy", "sleeping", "jumping", "attack", "dead")
        or (player.components.rider and player.components.rider:IsRiding())
        or (player.components.inventory and player.components.inventory:IsHeavyLifting()) then
        return false, L("You must be awake, idle and on foot to train.", "请在角色清醒、空闲且未骑乘时开始训练。")
    end
    local pos = player:GetPosition()
    if player:GetCurrentPlatform() or not StableLand(TheWorld.Map, pos.x, pos.z)
        or TheWorld.Map:IsGroundTargetBlocked(pos) then
        return false, L("Stand on safe, solid ground to start training.", "请站在安全的陆地上开始训练。")
    end
    return true
end

local function LaneClear(site, peer)
    -- Only a waiting player's live handle can reserve a second seat.
    if peer then
        local h = occupied[peer]
        if not h or h.site ~= site or h.duel or not M.Update(h, peer)
            or peer:HasTag("lh_playing") then return false end
    end
    for player in pairs(occupied) do
        if player ~= peer then return false end
    end
    -- Never remove a player, creature, structure or drop to open a session.
    for _, ent in ipairs(TheSim:FindEntities(site.x, 0, site.z, 26, nil, ignoreTags)) do
        if ent ~= peer then
            local ex, _, ez = ent.Transform:GetWorldPosition()
            local pad = .5 + math.max(ent:GetPhysicsRadius(0), ent._groundhole_outerradius or 0,
                ent.ground_target_blocker_radius or 0)
            if math.abs(ex - site.x) <= 14 + pad and math.abs(ez - site.z) <= 6 + pad then
                return false
            end
        end
    end
    return true
end

local function Teleport(player, x, z)
    player:ClearBufferedAction()
    local c = player.components
    if c.combat then c.combat:SetTarget(nil) end
    if c.locomotor then
        c.locomotor:StopMoving()
        c.locomotor:Clear()
    end
    player.Physics:Teleport(x, 0, z)
    if c.areaaware then c.areaaware:UpdatePosition(x, 0, z) end
    if player.player_classified then player:SnapCamera() end
end

local function InLane(site, x, z)
    return math.abs(x - site.x) <= 14 and math.abs(z - site.z) <= 6
end

local function ReturnPoint(h, player)
    local map = TheWorld.Map
    local function Clear(pt)
        return not InLane(h.site, pt.x, pt.z) and StableLand(map, pt.x, pt.z)
            and not map:IsGroundTargetBlocked(pt)
            and map:IsDeployPointClear(pt, player, .75)
            and IsTeleportingPermittedFromPointToPoint(h.site.x, 0, h.site.z, pt.x, 0, pt.z)
    end
    local function Nearby(pt)
        if Clear(pt) then return pt end
        for _, r in ipairs({ 1, 2, 4, 8, 12, 16 }) do
            local offset = FindWalkableOffset(pt, 0, r, 16, false, false, Clear)
            if offset then return pt + offset end
        end
    end
    local pt = Nearby(h.origin)
    if pt then return pt end
    local spawner = TheWorld.components.playerspawner
    if spawner then
        local spawn = Vector3(spawner:GetAnySpawnPoint())
        pt = Nearby(spawn)
        if pt then return pt end
        if StableLand(map, spawn.x, spawn.z) then return spawn end
    end
    -- A custom world may have no registered spawn. Use the outside of the
    -- persistent fence as a last resort so a returning player isn't trapped.
    if StableLand(map, h.origin.x, h.origin.z) then return h.origin end
    local shore = Vector3(h.site.x, 0, h.site.z + 10)
    return Nearby(shore) or shore
end

-- A sailor can log out on the island while the mod is disabled, then
-- reconnect inside the rebuilt fence. Only move them on their own request.
function M.ExitStranded(player, site)
    if not site or not CanEnter(player) then return false end
    local pos = player:GetPosition()
    if not InLane(site, pos.x, pos.z) then return false end
    local shore = Vector3(site.x, 0, site.z + 10)
    local pt = ReturnPoint({ site = site, origin = shore }, player)
    Teleport(player, pt.x, pt.z)
    return true
end

local function Protect(h, player)
    local c = player.components
    -- DST's invincibility also stops the temperature and sanity ticks.
    h.invincible = c.health.invincible
    h.addedNoTarget = not player:HasTag("notarget")
    if h.addedNoTarget then player:AddTag("notarget") end
    h.resumeHunger = c.hunger and not c.hunger:IsPaused()
    if h.resumeHunger then c.hunger:Pause() end
    if c.sanity then
        h.ignoreSanity = c.sanity.ignore
        c.sanity.ignore = true
    end
    if c.inventory then
        h.ignoreCombat = c.inventory.ignorecombat
        c.inventory.ignorecombat = true
    end
    if not h.invincible then c.health:SetInvincible(true) end

    -- Persist the safe return point even if the server saves mid-session
    -- and the mod is disabled before the player reconnects.
    local original = player.GetSaveRecord
    h.previousSave = rawget(player, "GetSaveRecord")
    h.save = function(inst, ...)
        local record, refs = original(inst, ...)
        if not h.closed and record and not inst.migration then
            local pos = ReturnPoint(h, inst)
            record.x, record.y, record.z = pos.x, nil, pos.z
            record.puid, record.rx, record.ry, record.rz = nil, nil, nil, nil
        end
        return record, refs
    end
    player.GetSaveRecord = h.save
end

-- A temporary character ability can restore collisions during a round. Only
-- remove the character bit, preserving the fence, ground and other masks.
local function DisableCharacterCollisions(h, player)
    if bit.band(player.Physics:GetCollisionMask(), COLLISION.CHARACTERS) ~= 0 then
        h.restoreCharacters = true
        player.Physics:ClearCollidesWith(COLLISION.CHARACTERS)
    end
end

function M.SetDuel(h, player, active)
    if not h or h.closed or occupied[player] ~= h or not player:IsValid()
        or (h.duel or false) == active then return end
    h.duel = active
    if active then
        player:AddTag("lh_duel")
        h.addedNoPlayerTarget = not player:HasTag("noplayertarget")
        if h.addedNoPlayerTarget then player:AddTag("noplayertarget") end
        DisableCharacterCollisions(h, player)
        local controller = player.components.playercontroller
        if controller then
            controller.attack_buffer = nil
            controller:ClearActionHold()
            controller:CancelAOETargeting()
        end
        if player.components.combat then player.components.combat:SetTarget(nil) end
    else
        player:RemoveTag("lh_duel")
        if h.addedNoPlayerTarget then player:RemoveTag("noplayertarget") end
        if h.restoreCharacters and player.Physics then
            player.Physics:CollidesWith(COLLISION.CHARACTERS)
        end
        h.restoreCharacters = nil
    end
end

function M.Reset(h, player, team)
    if h.closed or occupied[player] ~= h then return end
    local site = h.site
    if not Island.IsIntact(TheWorld, site) then return end
    local offset = team == 2 and 3 or -3
    Teleport(player, site.x + offset, site.z - offset)
    player:FacePoint(site.x, 0, site.z)
end

function M.Enter(player, site, peer)
    local ok, reason = CanEnter(player)
    if not ok then return nil, reason end
    if not Island.IsIntact(TheWorld, site) then
        return nil, L("Last Hit Island is closed. Check the turf and fence.", "训练岛地形或围栏异常，暂时无法进入。")
    end
    if not LaneClear(site, peer) then
        return nil, L("The arena is occupied. Clear it and try again.", "训练场内有人或物品占位，请清空场地后再试。")
    end
    local origin = player:GetPosition()
    if not IsTeleportingPermittedFromPointToPoint(origin.x, 0, origin.z, site.x, 0, site.z) then
        return nil, L("You can't teleport to Last Hit Island from here.", "这里无法传送到训练场。")
    end
    local handle = { site = site, origin = origin, fence = site.fence }
    occupied[player] = handle
    Protect(handle, player)
    M.Reset(handle, player, peer and 2 or 1)
    return handle
end

function M.Update(h, player)
    if h.closed or occupied[player] ~= h or not h.fence:IsValid()
        or not player:IsValid() or player:HasTag("playerghost")
        or not player.components.health or player.components.health:IsDead()
        or player:GetCurrentPlatform()
        or (GetTick() % 15 == 0 and not Island.IsIntact(TheWorld, h.site)) then
        return false
    end
    -- An expiring character ability may remove its own immunity mid-round.
    if not player.components.health.invincible then
        h.invincible = false
        player.components.health:SetInvincible(true)
    end
    if h.duel then DisableCharacterCollisions(h, player) end
    local x, _, z = player.Transform:GetWorldPosition()
    return InLane(h.site, x, z)
        and TheWorld.Map:GetTileAtPoint(x, 0, z) == WORLD_TILES.CHECKER
end

function M.Leave(h, player)
    if not h or h.closed or occupied[player] ~= h then return end
    M.SetDuel(h, player, false)
    h.closed = true
    occupied[player] = nil
    if not player:IsValid() then return end

    if player.GetSaveRecord == h.save then player.GetSaveRecord = h.previousSave end
    local c = player.components
    if h.addedNoTarget then player:RemoveTag("notarget") end
    if c.inventory then c.inventory.ignorecombat = h.ignoreCombat end
    if c.sanity then c.sanity.ignore = h.ignoreSanity end
    if c.hunger and h.resumeHunger then c.hunger:Resume() end
    if c.health and not h.invincible then c.health:SetInvincible(false) end
    if not player.migration and player.Physics then
        local pos = ReturnPoint(h, player)
        Teleport(player, pos.x, pos.z)
    end
end

return M
