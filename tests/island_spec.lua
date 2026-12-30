-- Run from the project root with Lua 5.1. No game installation is needed.
package.path = "./scripts/?.lua;" .. package.path
local i18n = require("lh/i18n")
local Island = require("lh/island")
local Arena = require("lh/arena")
local passed = 0
local function test(name, fn)
    fn()
    print("OK  " .. name)
    passed = passed + 1
end

local function yes() return true end
local function no() return false end
local function noop() end
FRAMES = 1 / 30
WORLD_TILES = { OCEAN_COASTAL = 1, OCEAN_SWELL = 2, OCEAN_ROUGH = 3,
    CHECKER = 11, ROAD = 12, GRASS = 13, SHELLBEACH = 14 }
IsAnyPlayerInRange = no
TheSim = { entities = {}, FindEntities = function(self) return self.entities end }
function SpawnPrefab(name)
    assert(name == "lh_arena_x")
    return { IsValid = yes, Transform = { SetPosition = noop } }
end

-- One candidate, with mixed ocean types so the rollback must restore each cell.
local function water(x, z) return (x + z) % 3 + 1 end
local function world(saved)
    local map = {
        tiles = saved and saved.Map.tiles or {}, writes = 0,
        GetSize = function() return 36, 32 end,
        GetTileCenterPoint = function(_, x, z) return x * 4 + 2, 0, z * 4 + 2 end,
        IsOceanAtPoint = yes, IsPointInSharkBoiArena = no, IsPointInWagPunkArena = no,
        GetVirtualRoomSetNameAtPoint = noop, IsLandTileNoDocksAtPoint = yes,
        IsTemporaryTileAtPoint = no, IsGroundTargetBlocked = no,
    }
    function map:GetTile(x, z) return self.tiles[x * 1000 + z] or water(x, z) end
    function map:SetTile(x, z, tile)
        self.writes = self.writes + 1
        self.tiles[x * 1000 + z] = tile
        if self.writes == self.failAt then
            if self.externalEdit then self.tiles[x * 1000 + z] = 99 end
            error("simulated onterraform failure after native write")
        end
    end
    return {
        ismastersim = true, has_ocean = true, HasTag = yes, components = {},
        Map = map, topology = saved and saved.topology or {},
        DoPeriodicTask = function(self, _, step)
            self.step = step
            return { Cancel = function() self.step = nil end }
        end,
    }
end

local function ensure(w)
    local calls, site, reason = 0
    Island.Ensure(w, function(s, err) calls, site, reason = calls + 1, s, err end)
    assert(calls == 0 and w.step)
    for _ = 1, 10 do if w.step then w.step() end end
    assert(not w.step and calls == 1 and (site or reason))
    return site, reason
end

test("old world gains one marked island and reload recreates only the fence", function()
    local w = world()
    local site = assert(ensure(w))
    local record = w.topology.lh_training_island
    assert(record.version == 1 and #record.original == 77 and not record.fence)
    for dx = -5, 5 do
        for dz = -3, 3 do
            local x, z = record.tx + dx, record.tz + dz
            local index = (dx + 5) * 7 + dz + 4
            assert(WORLD_TILES[record.original[index]] == water(x, z))
            if math.abs(dx) <= 3 and math.abs(dz) <= 1 then
                assert(w.Map:GetTile(x, z) == WORLD_TILES.CHECKER)
            end
        end
    end
    assert(ensure(w) == site and w.Map.writes == 77)
    local loaded = world(w)
    local reused = assert(ensure(loaded))
    assert(reused.x == site.x and reused.z == site.z and reused.fence ~= site.fence)
    assert(Island.IsIntact(loaded, reused) and loaded.Map.writes == 0)
    loaded.Map:SetTile(record.tx, record.tz, WORLD_TILES.GRASS)
    local changed = world(loaded)
    changed.Map.GetSize = function() return 128, 128 end -- room for a second island
    local failed, reason = ensure(changed)
    assert(not failed and changed.Map.writes == 0 and reason:find("Last Hit Island"))
end)

test("an overlapping hull blocks construction and an occupied lane blocks entry", function()
    local w = world()
    local x, _, z = w.Map:GetTileCenterPoint(16, 14)
    local boat = {
        components = { walkableplatform = { platform_radius = 4 } },
        GetPhysicsRadius = function() return 0 end,
        Transform = { GetWorldPosition = function() return x + 25, 0, z end },
    }
    TheSim.entities = { boat }
    assert(not ensure(w) and w.Map.writes == 0 and not w.topology.lh_training_island)
    TheSim.entities = {}
    local site = assert(ensure(w))
    TheWorld = w
    TheSim.entities = { { Transform = { GetWorldPosition = function() return x, 0, z end },
        GetPhysicsRadius = function() return 1 end } }
    local p = { IsValid = yes, HasTag = no, sg = { HasAnyStateTag = no },
        components = { health = { IsDead = no } }, GetCurrentPlatform = noop,
        GetPosition = function() return { x = -20, z = -20 } end }
    local handle, reason = Arena.Enter(p, site)
    assert(not handle and w.Map.writes == 77 and reason:find("occupied"))
    i18n.SetLanguage("zh")
    handle, reason = Arena.Enter(p, site)
    assert(not handle and reason:find("占位"))
    i18n.SetLanguage("en")
    TheSim.entities = {}
end)

test("island setup explains unavailable worlds in the host language without changing tiles", function()
    local w = world()
    w.has_ocean = false
    local site, reason = ensure(w)
    assert(not site and w.Map.writes == 0 and reason:find("ocean"))
    i18n.SetLanguage("zh")
    site, reason = ensure(w)
    assert(not site and w.Map.writes == 0 and reason:find("海域"))
    i18n.SetLanguage("en")
    w.has_ocean, w.HasTag = true, no
    site, reason = ensure(w)
    assert(not site and w.Map.writes == 0 and reason:find("surface"))
end)

test("a stranded visitor may exit the fence only from its interior", function()
    local w = world()
    TheWorld = w
    local site = assert(ensure(w))
    function Vector3(x, y, z) return { x = x, y = y, z = z } end
    IsTeleportingPermittedFromPointToPoint = yes
    w.Map.IsDeployPointClear = yes
    local pos = Vector3(site.x, 0, site.z)
    local p = { IsValid = yes, HasTag = no, sg = { HasAnyStateTag = no },
        components = { health = { IsDead = no } }, GetCurrentPlatform = noop,
        GetPosition = function() return pos end, ClearBufferedAction = noop,
        Physics = { Teleport = function(_, x, y, z) pos = Vector3(x, y, z) end } }
    assert(Arena.ExitStranded(p, site))
    assert(pos.x == site.x and pos.z == site.z + 10)
    assert(not Arena.ExitStranded(p, site))
end)

test("two reserved seats mirror spawns, preserve the fence and return independently", function()
    local w = world()
    TheWorld = w
    local site = assert(ensure(w))
    w.Map.IsDeployPointClear = yes
    function w.Map:GetTileAtPoint() return WORLD_TILES.CHECKER end
    function GetTick() return 30 end
    IsTeleportingPermittedFromPointToPoint = yes
    COLLISION = { CHARACTERS = 1024 }
    -- Here only one bit at a time is tested. Lua 5.1 has no bit library.
    bit = { band = function(n, mask) return math.floor(n / mask) % 2 * mask end }
    local function player(origin, mask)
        local p = { tags = {}, x = origin, z = 0, IsValid = yes,
            GetCurrentPlatform = noop, sg = { HasAnyStateTag = no },
            Transform = {}, Physics = { mask = mask }, FacePoint = noop,
            ClearBufferedAction = noop, GetPhysicsRadius = function() return .5 end,
            components = {
                health = { IsDead = no, invincible = false,
                    SetInvincible = function(self, v) self.invincible = v end },
                inventory = { IsHeavyLifting = no, ignorecombat = false },
                playercontroller = { attack_buffer = {}, ClearActionHold = noop,
                    CancelAOETargeting = noop },
            },
        }
        function p:HasTag(tag) return self.tags[tag] == true end
        function p:AddTag(tag) self.tags[tag] = true end
        function p:RemoveTag(tag) self.tags[tag] = nil end
        function p:GetPosition() return { x = self.x, z = self.z } end
        function p:GetSaveRecord() return self:GetPosition() end
        function p.Transform:GetWorldPosition() return p.x, 0, p.z end
        function p.Physics:Teleport(x, _, z) p.x, p.z = x, z end
        function p.Physics:GetCollisionMask() return self.mask end
        function p.Physics:CollidesWith(m)
            if bit.band(self.mask, m) == 0 then self.mask = self.mask + m end
        end
        function p.Physics:ClearCollidesWith(m) self.mask = self.mask - bit.band(self.mask, m) end
        return p
    end
    local a, b, outsider = player(-10, 1024 + 33), player(-20, 33), player(-30, 33)
    b:AddTag("noplayertarget")
    assert(not Arena.Enter(b, site, a))
    local ha = assert(Arena.Enter(a, site))
    assert(a.x == site.x - 3 and a.z == site.z + 3 and a.Physics.mask == 1057)
    assert(not a:HasTag("lh_duel") and not a:HasTag("noplayertarget"))
    TheSim.entities = { a }
    assert(not Arena.Enter(b, site) and not Arena.Enter(b, site, outsider))
    a:AddTag("lh_playing")
    assert(not Arena.Enter(b, site, a))
    a:RemoveTag("lh_playing")
    outsider.x, outsider.z = site.x, site.z
    TheSim.entities = { a, outsider }
    assert(not Arena.Enter(b, site, a))
    TheSim.entities = { a }
    outsider.x, outsider.z = -30, 0
    local hb = assert(Arena.Enter(b, site, a))
    assert(b.x == site.x + 3 and b.z == site.z - 3)
    assert(not Arena.Enter(outsider, site, a))
    Arena.SetDuel(ha, b, true)
    assert(not b:HasTag("lh_duel"))
    Arena.SetDuel(ha, a, true)
    Arena.SetDuel(ha, a, true)
    Arena.SetDuel(hb, b, true)
    for _, p in ipairs({ a, b }) do
        assert(p:HasTag("lh_duel") and p:HasTag("noplayertarget") and p:HasTag("notarget"))
        assert(p.components.health.invincible and p.components.inventory.ignorecombat)
        assert(p.Physics.mask == 33 and not p.components.playercontroller.attack_buffer)
    end
    a.Physics.mask = 1024 + 35
    assert(Arena.Update(ha, a) and a.Physics.mask == 35)
    Arena.Reset(ha, a, 2)
    Arena.Reset(hb, b)
    assert(a.x == site.x + 3 and a.z == site.z - 3)
    assert(b.x == site.x - 3 and b.z == site.z + 3)
    assert(a:GetSaveRecord().x == -10 and b:GetSaveRecord().x == -20)
    Arena.SetDuel(ha, a, false)
    assert(a.Physics.mask == 1059 and not a:HasTag("lh_duel") and not a:HasTag("noplayertarget"))
    assert(a:HasTag("notarget") and b:HasTag("lh_duel"))
    Arena.Leave(hb, b)
    assert(b.Physics.mask == 33 and not b:HasTag("lh_duel") and b:HasTag("noplayertarget"))
    assert(b.x == -20 and a.x == site.x + 3)
    Arena.Leave(ha, a)
    assert(a.x == -10 and a.Physics.mask == 1059)
    for _, p in ipairs({ a, b }) do
        assert(not p.components.health.invincible and not p.components.inventory.ignorecombat)
        assert(not p:HasTag("notarget"))
    end
    TheSim.entities = {}
end)

test("a failed terraform listener rolls back even the last write", function()
    local w = world()
    w.Map.failAt = 42
    assert(not ensure(w) and not w.topology.lh_training_island)
    assert(w.Map.writes == 84)
    for key, tile in pairs(w.Map.tiles) do
        assert(tile == water(math.floor(key / 1000), key % 1000))
    end
end)

test("rollback preserves external edits and prevents a second build", function()
    local w = world()
    w.Map.failAt, w.Map.externalEdit = 1, true
    assert(not ensure(w) and w.topology.lh_training_island.incomplete)
    local loaded = world(w)
    assert(not ensure(loaded) and loaded.Map.writes == 0)
    assert(loaded.Map:GetTile(11, 11) == 99)
end)

print(string.format("%d tests passed", passed))
