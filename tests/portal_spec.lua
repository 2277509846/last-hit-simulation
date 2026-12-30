-- Run from the project root with Lua 5.1. Stub the engine and session manager.
package.path = "./scripts/?.lua;" .. package.path
local I18n = require("lh/i18n")
local passed = 0
local function test(name, fn)
    fn()
    print("OK  " .. name)
    passed = passed + 1
end

local function noop() end
local function yes() return true end
local function no() return false end
local hooks, scenes, states, prefabs, tasks = {}, {}, {}, {}, {}
GLOBAL, DEGREES, STRINGS, ACTIONS = _G, math.pi / 180, { NAMES = {} }, {}
TheNet = { IsDedicated = yes }
Asset, State, EventHandler, AddStategraphState, AddStategraphPostInit = noop, noop, noop, noop, noop
function Class(init)
    local cls = {}
    return setmetatable(cls, { __call = function(_, ...)
        local obj = setmetatable({}, { __index = cls })
        init(obj, ...)
        return obj
    end })
end
function Prefab(name, fn) prefabs[name] = fn end
function AddPrefabPostInit(name, fn) hooks[name] = fn end
AddComponentPostInit = AddPrefabPostInit
function AddComponentAction(kind, key, fn) assert(kind == "SCENE") scenes[key] = fn end
function AddAction(id, label, fn)
    ACTIONS[id] = { id = id, label = label, fn = fn }
    return ACTIONS[id]
end
function ActionHandler(action, state) return { action = action, deststate = state } end
function AddStategraphActionHandler(graph, handler)
    if handler.action.id == "LH_PORTAL" then states[graph] = handler end
end

local visual = setmetatable({}, { __index = function() return noop end })
function CreateEntity()
    local e = { tags = {}, components = {}, Transform = {}, entity = visual,
        Light = visual, AnimState = visual, MiniMapEntity = visual }
    function e.Transform:SetPosition(x, y, z) e.x, e.z = x, z end
    function e:GetPosition() return { x = self.x, z = self.z } end
    function e:GetDistanceSqToInst(t) return (self.x - t.x)^2 + (self.z - t.z)^2 end
    function e:AddComponent(name) self.components[name] = require("components/" .. name)(self) end
    function e:AddTag(tag) self.tags[tag] = true end
    function e:HasTag(tag) return self.tags[tag] == true end
    function e:IsValid() return not self.removed end
    function e:ListenForEvent(name, fn, source) (source or self)[name] = fn end
    function e:Remove()
        self.removed = true
        if self.onremove then self:onremove() end
    end
    function e:DoTaskInTime(delay, fn)
        assert(delay == 0)
        tasks[#tasks + 1] = function() if self:IsValid() then fn(self) end end
    end
    return e
end

local towers, icons = 0, 0
function SpawnPrefab(name)
    if name == "globalmapiconunderfog" then
        return { MiniMapEntity = visual, TrackEntity = function(_, tower)
            icons = icons + 1
            tower:ListenForEvent("onremove", function() icons = icons - 1 end)
        end }
    end
    local e = prefabs[name]()
    towers, e.prefab = towers + 1, name
    assert(not e.persists and e:HasTag("lh_portal") and e.components.lh_portal)
    return e
end
function FindWalkableOffset(pos, angle, radius, attempts, los, walls, clear)
    if clear({ x = pos.x + radius, z = pos.z }) then return { x = radius, z = 0 } end
end

dofile("scripts/prefabs/lh_portals.lua")
local function importActions()
    -- modimport exposes require and mod hooks directly. Engine APIs must go
    -- through GLOBAL rather than relying on a standalone Lua environment.
    local env = {
        GLOBAL = GLOBAL, require = require, AddAction = AddAction,
        AddComponentAction = AddComponentAction, AddComponentPostInit = AddComponentPostInit,
        AddPrefabPostInit = AddPrefabPostInit, AddStategraphActionHandler = AddStategraphActionHandler,
        AddStategraphState = AddStategraphState, AddStategraphPostInit = AddStategraphPostInit,
    }
    for _, name in ipairs({"actions", "portals"}) do
        setfenv(assert(loadfile("scripts/lh/" .. name .. ".lua")), env)()
    end
end
importActions()

test("portal names, actions and hover hints follow the host language", function()
    local function labels(island, portal, verb, enter, leave, attack)
        local travel = ACTIONS.LH_PORTAL
        assert(STRINGS.NAMES.LH_ENTRANCE == island and STRINGS.NAMES.LH_RETURN == portal)
        assert(travel.label == verb and ACTIONS.LH_ATTACK.label == attack)
        assert(travel.stroverridefn({target = {prefab = "lh_entrance"}}) == enter)
        assert(travel.stroverridefn({target = {prefab = "lh_return"}}) == leave)
    end
    labels("Last Hit Island", "Return Portal", "Travel", "Enter Last Hit Island", "Return", "Last Hit")
    -- Action names and STRINGS are registered once while loading the world.
    I18n.SetLanguage("zh")
    importActions()
    labels("补刀训练岛", "返程传送塔", "前往", "进入补刀训练岛", "返回原处", "正补")
end)

local world = CreateEntity()
TheWorld, world.ismastersim = world, true
world:AddTag("forest")
world.Map = { IsLandTileNoDocksAtPoint = yes, IsTemporaryTileAtPoint = no,
    IsGroundTargetBlocked = no, IsDeployPointClear = yes }
hooks.world(world)

test("each Florid Postern stage replaces the old tower and leaves one map icon", function()
    local old, previous
    for i, name in ipairs({ "multiplayer_portal", "multiplayer_portal_moonrock_constr",
        "multiplayer_portal_moonrock" }) do
        local door = CreateEntity()
        hooks[name](door)
        hooks[name](door)
        door.Transform:SetPosition(40, 0, 90)
        if old then old:Remove() end
        while #tasks > 0 do table.remove(tasks, 1)() end
        local gate = world._lh_entrance
        assert(gate:IsValid() and gate.prefab == "lh_entrance" and gate.x == 45 and gate.z == 90)
        assert(towers == i and icons == 1 and (not previous or not previous:IsValid()))
        old, previous = door, gate
    end
end)

test("repeated island-ready events create one return tower inside the fence", function()
    local site = { x = 100, z = 0 }
    world:lh_island_ready(site)
    world:lh_island_ready(site)
    assert(towers == 4 and world._lh_return.prefab == "lh_return")
    assert(world._lh_return.x == 100 and world._lh_return.z == 4.7)
end)

local travel, entry, back = ACTIONS.LH_PORTAL, world._lh_entrance, world._lh_return
local manager = { calls = 0 }
world.components.lh_manager = manager
function manager:IsParticipant(p)
    return p == self.owner or p == self.peer
end
function manager:Command(p, command)
    assert(not p.bufferedaction)
    self.calls, self.command = self.calls + 1, command
    if command == "exit" then
        if p == self.peer then self.peer = nil else self.owner = nil end
        p.tags.lh_training = nil
    else
        self.owner, p.tags.lh_training = p, true
    end
    return true
end
local function player()
    local p = CreateEntity()
    p:AddTag("player")
    p.components.health = { IsDead = no }
    return p
end
local p = player()
local picker, controller = { inst = p }, { inst = p, ismastersim = true }
function picker:GetSceneActions(target, right)
    local actions = {}
    scenes.lh_portal(target, self.inst, actions, right)
    return actions
end
function controller:DoAction(act) self.inst.bufferedaction = act end
hooks.playeractionpicker(picker)
hooks.playercontroller(controller)
local function approach(target)
    assert(picker:GetRightClickActions(nil, target)[1] == travel)
    assert(not picker:GetSceneActions(target, false)[1])
    local act = { action = travel, target = target, doer = p }
    controller:DoAction(act)
    assert(p.bufferedaction == act)
    -- Simulate the locomotor reaching the exact interaction boundary.
    p.Transform:SetPosition(target.x + travel.distance, 0, target.z)
    assert(travel.fn(act))
end

test("right click offers approach from afar but the server rejects early activation", function()
    assert(travel.distance == 2 and not travel.instant and not travel.do_not_locomote)
    for _, graph in ipairs({ "wilson", "wilson_client" }) do
        assert(states[graph].action == travel and not states[graph].deststate)
    end
    p.Transform:SetPosition(entry.x + 2.01, 0, entry.z)
    assert(not travel.fn({ action = travel, target = entry, doer = p, distance = 99 }))
    assert(manager.calls == 0)
    approach(entry)
    assert(manager.calls == 1 and manager.owner == p and manager.command == nil)
end)

test("return rejects other players, stale training tags and out-of-range requests", function()
    local other = player()
    other.Transform:SetPosition(back.x, 0, back.z)
    local actions = {}
    scenes.lh_portal(back, other, actions, true)
    assert(#actions == 0)
    local act = { action = travel, target = back, doer = other }
    assert(not travel.fn(act))
    other:AddTag("lh_training")
    assert(not travel.fn(act))
    act.doer = p
    assert(not travel.fn(act) and manager.calls == 1 and manager.owner == p)
end)

test("the second participant can use the return tower without owning the island", function()
    local peer = player()
    peer:AddTag("lh_training")
    peer:AddTag("lh_duel")
    manager.peer = peer
    peer.Transform:SetPosition(back.x, 0, back.z)
    local act = { action = travel, target = back, doer = peer }
    assert(travel.fn(act) and manager.command == "exit" and not manager.peer)
    assert(manager.owner == p and not travel.fn(act))
end)

test("the active trainee can right click to return", function()
    approach(back)
    assert(manager.calls == 3 and manager.command == "exit" and not manager.owner)
    assert(not travel.fn({ action = travel, target = back, doer = p }))
end)
I18n.SetLanguage("en")
print(string.format("%d portal tests passed", passed))
