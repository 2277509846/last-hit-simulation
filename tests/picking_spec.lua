-- Lua 5.1. Simulate a mouse and a camera, including a remote client's two
-- separate reads of the target (action prediction and RPC submission).
package.path = "./scripts/?.lua;" .. package.path
local I18n = require("lh/i18n")
local T = require("lh/tuning")
local Picking = require("lh/picking")
local mx, my, zoom, hud, raw, units = 0, 0, 40
local passed = 0
local function test(name, fn)
    fn()
    print("OK  " .. name)
    passed = passed + 1
end

TheSim = {
    GetPosition = function() return mx, my end,
    GetScreenPos = function(_, x, y, z) return x * zoom, (z + y) * zoom end,
    FindEntities = function() return units end,
}
TheInput = {
    mouse_enabled = true,
    GetHUDEntityUnderMouse = function() return hud end,
    GetWorldEntityUnderMouse = function() return raw end,
}

local function unit(id, x, z)
    local u = { GUID = id, hp = 300, lh_team = 2, lh_maxhp = 300 }
    u.Transform = { GetWorldPosition = function() return x, 0, z end }
    u.lh_hp = { value = function() return u.hp end }
    u.entity = { IsVisible = function() return not u.hidden end }
    u.IsValid = function() return true end
    u.HasTag = function(_, tag) return tag == "lh_unit" or tag == "NOCLICK" and u.noclick end
    u._lh_bar = { frame = { Enable = function(_, enabled) u.focused = enabled end } }
    return u
end
local a, b = unit(1, 0, 0), unit(2, 1, 0)
local p = unit(3, 0, 0)
p.components = {}
local function pick(x, y)
    mx, my = x, y
    return Picking.AtCursor(p)
end

test("nearest body wins across zoom levels and either draw order", function()
    for _, scale in ipairs({20, 40, 80}) do
        zoom = scale
        for _, order in ipairs({{a, b}, {b, a}}) do
            units = order
            assert(pick(.4 * zoom, zoom) == a)
            assert(pick(.6 * zoom, zoom) == b)
            assert(pick(.5 * zoom, zoom) == a)
            assert(pick(4 * zoom, zoom) == nil)
        end
    end
end)

test("a bar takes priority over a body, overlapping bars resolve by distance", function()
    zoom = 40
    local behind = unit(4, 0, T.BAR_Y - 1)
    units = {behind, a, b}
    assert(pick(0, T.BAR_Y * zoom) == a)
    assert(pick(0, T.BAR_Y * zoom - 14) == behind)
    assert(pick(18, T.BAR_Y * zoom) == a)
    assert(pick(22, T.BAR_Y * zoom) == b)
end)

test("ignore dead and hidden units, HUD and disabled mouse", function()
    units = {a}
    a.hp = 0
    assert(not pick(0, 40))
    a.hp, a.hidden = 300, true
    assert(not pick(0, 40))
    a.hidden, a.noclick = false, true
    assert(not pick(0, 40))
    a.noclick, hud = false, true
    assert(not pick(0, 40))
    hud, TheInput.mouse_enabled = nil, false
    assert(not pick(0, 40))
    TheInput.mouse_enabled = true
end)

-- Minimal mod API and the stock cached-action / fresh-mouseover sequence.
local hooks, attack, sent, training = {}, {}, nil, true
local duel, team2, ranged = false, false, false
local function identity(_, act) return act end
local function yes() return true end
GLOBAL, ThePlayer, TheWorld = _G, p, { ismastersim = false }
ACTIONS = { WALKTO = {}, ATTACK = {}, LH_PORTAL = {} }
TheNet = { IsDedicated = function() return false end }
local function noop() end
AddPrefabPostInit, AddComponentAction = noop, noop
AddStategraphActionHandler, AddStategraphState, AddStategraphPostInit = noop, noop, noop
ActionHandler, State, EventHandler = noop, noop, noop
function AddAction(id, label)
    assert(id == "LH_ATTACK")
    attack.label = label
    return attack
end
function AddComponentPostInit(name, fn) hooks[name] = fn end
function AddSimPostInit(fn) fn() end
dofile("scripts/lh/actions.lua")
function p:HasTag(tag)
    return tag == "player" or training and (tag == "lh_playing" or tag == "lh_training"
        or tag == "lh_duel" and duel or tag == "lh_team2" and team2
        or tag == "lh_ranged" and ranged)
end
local picker = { inst = p }
function picker:DoGetMouseActions(pos, target)
    if not pos and hud then return end
    target = target or TheInput:GetWorldEntityUnderMouse()
    if target then return {action = attack, target = target} end
end
local controller = { inst = p, ismastersim = false, DoAction = identity,
    TryAOETargeting = yes, TryAOECharging = yes, StartAOETargetingUsing = yes }
function controller:OnLeftClick(down)
    if down then sent = TheInput:GetWorldEntityUnderMouse() end
end
p.components.playercontroller = controller
hooks.playeractionpicker(picker)
hooks.playercontroller(controller)

test("English attack and deny hints are the default", function()
    local ally = unit(8, 0, 0)
    local act = { action = attack, doer = p, target = ally }
    assert(attack.label == "Last Hit" and not attack.stroverridefn(act))
    ally.lh_team, ally.hp = 1, 150
    assert(attack.stroverridefn(act) == "Deny below 50% HP")
    ally.hp = 149
    assert(attack.stroverridefn(act) == "Deny")
end)

test("highlight and remote click match, even with another unit in front", function()
    units, raw = {a, b}, b
    mx, my = 2, 40
    controller.LMBaction = picker:DoGetMouseActions()
    assert(a.focused and not b.focused and controller.LMBaction.target == a)
    controller:OnLeftClick(true)
    assert(sent == a and TheInput:GetWorldEntityUnderMouse() == b)
    mx = 38
    controller.LMBaction = picker:DoGetMouseActions()
    assert(not a.focused and b.focused)
    sent, b.hp = nil, 0
    controller:OnLeftClick(true)
    assert(not sent)
    b.hp, hud = 300, true
    assert(not picker:DoGetMouseActions() and not b.focused)
    hud = nil
end)

test("do not redirect healthy allies, server requests or normal play", function()
    a.lh_team, a.hp, b.hp = 1, 300, 10
    mx, my = 10, 40
    assert(picker:DoGetMouseActions().target == a)
    assert(picker:DoGetMouseActions({}, b).target == b)
    training = false
    assert(picker:DoGetMouseActions().target == b)
end)

test("hover and action validation use the player's side and strict half HP", function()
    I18n.SetLanguage("zh")
    training, duel = true, true
    local act = { action = attack, doer = p, target = a }
    for team = 1, 2 do
        team2 = team == 2
        a.lh_team, a.hp = team, 150
        assert(attack.stroverridefn(act) == "血量低于一半可反补" and not controller:DoAction(act))
        a.hp = 149
        assert(attack.stroverridefn(act) == "反补" and controller:DoAction(act) == act)
        a.lh_team, a.hp = 3 - team, 300
        assert(not attack.stroverridefn(act) and controller:DoAction(act) == act)
    end
    assert(not controller:DoAction({ action = attack, doer = p, target = p }))
    I18n.SetLanguage("en")
end)

test("duel movement and action checks match on prediction and server, then release", function()
    local speed, multiplier = 8, 1.25
    local function makeMotor()
        local motor = { inst = p, RunSpeed = function() return speed end,
            GetSpeedMultiplier = function() return multiplier end,
            PreviewAction = identity, PushAction = identity }
        hooks.locomotor(motor)
        return motor
    end
    local native = { action = ACTIONS.ATTACK, target = p }
    local walk = { action = ACTIONS.WALKTO }
    local portal = { IsValid = yes, HasTag = function(_, tag) return tag == "lh_portal" end }
    local back = { action = ACTIONS.LH_PORTAL, target = portal }
    local hit = { action = attack, doer = p, target = a }
    training, duel, team2 = true, true, true
    a.lh_team, a.hp = 1, 300
    assert(not controller:TryAOETargeting() and not controller:TryAOECharging())
    assert(not controller:StartAOETargetingUsing())
    local allowed = true
    TheWorld.components = { lh_manager = { CanAttack = function() return allowed end } }
    for _, method in ipairs({ "PreviewAction", "PushAction" }) do
        TheWorld.ismastersim = method == "PushAction"
        local motor = makeMotor()
        assert(motor:RunSpeed() == 6 and motor:GetSpeedMultiplier() == 1)
        local run = motor[method]
        assert(not run(motor, native) and not run(motor, { action = {} }))
        assert(run(motor, walk) == walk and run(motor, back) == back)
        assert(run(motor, hit) == hit)
        a.lh_team = 2
        assert(not run(motor, hit))
        a.lh_team = 1
        if TheWorld.ismastersim then
            allowed = false
            assert(not run(motor, hit))
        end
        speed, multiplier, duel = 7, .75, false
        assert(motor:RunSpeed() == 7 and motor:GetSpeedMultiplier() == .75)
        assert(run(motor, native) == native and controller:TryAOECharging())
        assert(not controller:DoAction(native)) -- single-player training rules
        duel = true
    end
    training, duel = false, false
    assert(controller:DoAction(native) == native)
end)

test("preview and server approach use the current style on each buffered attack", function()
    -- DST calls pre_action_cb inside both locomotor paths before GoToEntity.
    -- When set, arrivedist takes precedence over the usual physics fallback.
    local function approach(_, act)
        act.action.pre_action_cb(act)
        return act.arrivedist or act.distance
    end
    local motor = { inst = p, PreviewAction = approach, PushAction = approach }
    hooks.locomotor(motor)
    training, duel, team2 = true, true, false
    TheWorld.components = { lh_manager = { CanAttack = yes } }
    a.lh_team, a.hp = 2, 300
    local function click()
        return { action = attack, doer = p, target = a, distance = 99, arrivedist = 99 }
    end
    local preview, server = click(), click()
    for _, range in ipairs({ 2.4, 6, 2.4 }) do
        ranged = range == 6
        TheWorld.ismastersim = false
        assert(motor:PreviewAction(preview) == range and preview.distance == range)
        TheWorld.ismastersim = true
        assert(motor:PushAction(server) == range and server.distance == range)
        assert(attack.distance == 2.4 and not attack.arrivedist)
        assert(preview.target == a and server.target == a)
    end
    training, duel, TheWorld.ismastersim = false, false, false
end)
print(string.format("%d picking tests passed", passed))
