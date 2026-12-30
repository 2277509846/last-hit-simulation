-- The land and a plain topology record survive vanilla saves. Networked
-- fixtures are rebuilt on load and never go into that record.
local L = require("lh/i18n").Text
local M = {}
local HX, HZ = 5, 3 -- half-extents in tiles, excluding the centre tile
local BUFFER = 3
local IGNORE = { "INLIMBO", "CLASSIFIED", "FX" }

local function Turf(dx, dz)
    local x, z = math.abs(dx), math.abs(dz)
    if x <= 3 and z <= 1 then return WORLD_TILES.CHECKER end
    if x == HX or z == HZ then return WORLD_TILES.SHELLBEACH end
    if x == 4 and z == 0 or z == 2 and x <= 2 then return WORLD_TILES.ROAD end
    return WORLD_TILES.GRASS
end

-- Store names rather than numeric IDs, which may be reassigned on load.
local function OpenWater(tile)
    if tile == WORLD_TILES.OCEAN_SWELL then return "OCEAN_SWELL" end
    if tile == WORLD_TILES.OCEAN_ROUGH then return "OCEAN_ROUGH" end
    if tile == WORLD_TILES.OCEAN_COASTAL then return "OCEAN_COASTAL" end
end

local function ClearWater(world, tx, tz)
    local map = world.Map
    local x, _, z = map:GetTileCenterPoint(tx, tz)
    if not x or IsAnyPlayerInRange(x, 0, z, 40) then return false end
    -- Include overhang and the hull, even if the boat centre is off the island.
    for _, ent in ipairs(TheSim:FindEntities(x, 0, z, 40, nil, IGNORE)) do
        local ex, _, ez = ent.Transform:GetWorldPosition()
        local platform = ent.components.walkableplatform
        local pad = 2 + math.max(ent:GetPhysicsRadius(0), platform and platform.platform_radius or 0,
            ent._groundhole_outerradius or 0, ent.ground_target_blocker_radius or 0)
        if math.abs(ex - x) <= 22 + pad and math.abs(ez - z) <= 14 + pad then
            return false
        end
    end

    local under = world.components.undertile
    for dx = -HX - BUFFER, HX + BUFFER do
        for dz = -HZ - BUFFER, HZ + BUFFER do
            local i, j = tx + dx, tz + dz
            if not OpenWater(map:GetTile(i, j)) then return false end
            if math.abs(dx) <= HX and math.abs(dz) <= HZ then
                local px, _, pz = map:GetTileCenterPoint(i, j)
                if (under and under:GetTileUnderneath(i, j) ~= nil)
                    or not map:IsOceanAtPoint(px, 0, pz)
                    or map:IsPointInSharkBoiArena(px, 0, pz)
                    or map:IsPointInWagPunkArena(px, 0, pz)
                    or map:GetVirtualRoomSetNameAtPoint(px, 0, pz) ~= nil
                    or (RoadManager and RoadManager:IsOnRoad(px, 0, pz)) then
                    return false
                end
            end
        end
    end
    return true
end

local function Matches(map, record)
    if type(record) ~= "table" or record.version ~= 1 or record.incomplete then return false end
    local tx, tz = record.tx, record.tz
    local w, h = map:GetSize()
    if type(tx) ~= "number" or type(tz) ~= "number" or tx % 1 ~= 0 or tz % 1 ~= 0
        or tx < HX or tx >= w - HX or tz < HZ or tz >= h - HZ then return false end
    for dx = -HX, HX do
        for dz = -HZ, HZ do
            if map:GetTile(tx + dx, tz + dz) ~= Turf(dx, dz) then return false end
        end
    end
    return true
end

function M.IsIntact(world, site)
    return site and world._lh_training_site == site and site.fence:IsValid()
        and world.topology.lh_training_island == site.record and Matches(world.Map, site.record)
end

local function Restore(map, changes)
    local restored = true
    for i = #changes, 1, -1 do
        local c = changes[i]
        -- Only undo our own writes. A terraform listener may have changed a
        -- cell again, or raised after the native SetTile call already ran.
        if map:GetTile(c.x, c.z) == c.after then
            pcall(map.SetTile, map, c.x, c.z, c.before)
        end
        if map:GetTile(c.x, c.z) ~= c.before then restored = false end
    end
    return restored
end

local function Prepare(world, tx, tz)
    local map = world.Map
    local saved = world.topology.lh_training_island
    if saved ~= nil then
        if not Matches(map, saved) then
            return nil, L("Last Hit Island has changed. Check the turf. Your edits are intact.",
                "训练岛地形已改变，已保留原状。请检查岛上的地皮。")
        end
        local cached = world._lh_training_site
        if cached and cached.record == saved and cached.fence:IsValid() then return cached end
        tx, tz = saved.tx, saved.tz
    end

    local record = saved or { version = 1, tx = tx, tz = tz, original = {} }
    local x, _, z = map:GetTileCenterPoint(tx, tz)
    local site = { x = x, z = z, axis = "x", record = record }
    local changes = {}
    -- All writes and checks are in one simulation tick. Never yield half an
    -- island to the save system, and never replace a modified saved island.
    local ok, err = pcall(function()
        if not saved then
            for dx = -HX, HX do
                for dz = -HZ, HZ do
                    local i, j = tx + dx, tz + dz
                    local before, after = map:GetTile(i, j), Turf(dx, dz)
                    record.original[#changes + 1] = assert(OpenWater(before), L("ocean changed", "海域已改变"))
                    changes[#changes + 1] = { x = i, z = j, before = before, after = after }
                    map:SetTile(i, j, after)
                end
            end
            assert(Matches(map, record), L("tile write failed", "地皮写入失败"))
        end
        site.fence = assert(SpawnPrefab("lh_arena_x"), L("missing arena fence", "训练场围栏缺失"))
        site.fence.Transform:SetPosition(x, 0, z)
    end)
    if not ok then
        print(L("[lh] Island setup failed", "[lh] 训练岛初始化失败"), err)
        if site.fence and site.fence:IsValid() then site.fence:Remove() end
        if not Restore(map, changes) then
            record.incomplete = true
            world.topology.lh_training_island = record
            return nil, L("Last Hit Island could not be fully restored. Roll back and check the map.",
                "训练岛地形恢复不完整，请回档检查。")
        end
        return nil, L("Last Hit Island setup failed. All terrain changes were undone.",
            "训练岛初始化失败，未保留地形改动。")
    end
    world.topology.lh_training_island = record
    world._lh_training_site = site
    return site
end

-- The manager calls this after the surface world and its entities have loaded.
-- Spread searches across frames, using a deterministic grid and no world RNG.
function M.Ensure(world, callback)
    local task
    local function Cancel()
        if task then task:Cancel() end
        task = nil
    end
    local function Done(site, reason)
        Cancel()
        callback(site, reason)
    end
    local cursor = 0
    task = world:DoPeriodicTask(FRAMES, function()
        if not world.ismastersim or not world:HasTag("forest") or not world.topology then
            return Done(nil, L("Last Hit Island requires a surface world.", "训练岛只能建在地表世界。"))
        end
        if world.topology.lh_training_island ~= nil then return Done(Prepare(world)) end
        if not world.has_ocean then return Done(nil, L("This world has no open ocean.", "此世界没有可用海域。")) end
        local map = world.Map
        local w, h = map:GetSize()
        local mx, mz = HX + BUFFER + 8, HZ + BUFFER + 8
        local cols, rows = math.ceil((w - 2 * mx) / 4), math.ceil((h - 2 * mz) / 4)
        local probes = 0
        for _ = 1, 160 do
            if cols <= 0 or rows <= 0 or cursor >= cols * rows then
                return Done(nil, L("No clear stretch of ocean was large enough. The map is unchanged.",
                    "没有找到足够大的安全海域，未改动地图。"))
            end
            local tx = mx + (cursor % cols) * 4
            local tz = mz + math.floor(cursor / cols) * 4
            cursor = cursor + 1
            if OpenWater(map:GetTile(tx, tz)) then
                if ClearWater(world, tx, tz) then return Done(Prepare(world, tx, tz)) end
                probes = probes + 1
                if probes >= 16 then break end
            end
        end
    end, FRAMES)
    return Cancel
end

return M
