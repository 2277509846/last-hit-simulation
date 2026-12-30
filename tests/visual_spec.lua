-- Run from the project root with Lua 5.1. Drive the real prefab callbacks with
-- a simulated netvar stream and record the colours sent to the renderer.
package.path = "./scripts/?.lua;" .. package.path
local I18n = require("lh/i18n")
local Visual = require("lh/unitvisual")
local passed, factories = 0, {}
local function test(name, fn)
    fn()
    print("OK  " .. name)
    passed = passed + 1
end
local function noop() end
local function netvar(max)
    local n = 0
    return { writes = 0, value = function() return n end, set = function(self, v)
        assert(not max or (v >= 0 and v <= max and v % 1 == 0))
        self.writes, n = self.writes + 1, v
    end }
end
local function renderer()
    local function paint(self, r, g, b)
        self.blue, self.paints = b > r, self.paints + 1
    end
    return setmetatable({
        paints = 0, OverrideMultColour = paint, SetMultColour = paint, SetTint = paint,
        scale = 1, SetScale = function(self, x) self.scale = x end,
        SetHighlightColour = function(self, r, g, b) self.glow = math.max(r, g, b) end,
        SetColour = function(self, r, g, b) self.colour = {r, g, b} end,
        SetUIOffset = function(self, x, y) self.offsetX, self.offsetY = x, y end,
        SetText = function(self, s) self.text = s end,
        Enable = function(self, state) self.visible = state end,
    }, { __index = function() return noop end })
end

function CreateEntity()
    return {
        children = {}, events = {}, entity = renderer(), Transform = renderer(),
        Image = renderer(), Label = renderer(), AnimState = renderer(),
        Physics = renderer(), Light = renderer(), DynamicShadow = renderer(),
        AddComponent = noop, AddTag = noop, SetTerraformExtraSpacing = noop,
        DoPeriodicTask = noop, IsValid = function(self) return not self.removed end,
        AddChild = function(self, obj) table.insert(self.children, obj) end,
        ListenForEvent = function(self, key, fn) self.events[key] = fn end,
        DoTaskInTime = function(self, t, fn) if t == 0 then self.ready = fn end end,
    }
end
Asset, resolvefilepath, GetTime = noop, noop, function() return 0 end
function net_tinybyte() return netvar(7) end
function net_ushortint() return netvar(65535) end
FRAMES, COLLISION, ANIM_ORIENTATION = 1 / 30, {}, {}
TheNet = { dedicated = true, IsDedicated = function(self) return self.dedicated end }
TheWorld = { ismastersim = true }
function Prefab(name, fn) factories[name] = fn end
dofile("scripts/prefabs/lh_units.lua")
dofile("scripts/prefabs/lh_arena.lua")
local function spawn(name)
    local inst = factories[name]()
    if inst.ready then inst.ready(inst) end
    return inst
end

local bonusKill, plainKill
test("dedicated server sends each awarded score once without local visuals", function()
    local u, shot = spawn("lh_blue_melee"), spawn("lh_shot")
    shot:LHSetTeam(2)
    u:LHDie(false, true, 19, 4)
    u:LHDie(true, false, 5, 0)
    bonusKill = u._lh_scored:value()
    assert(bonusKill > 0 and u._lh_scored.writes == 1 and shot._lh_shotteam:value() == 2)
    assert(#u.children == 0 and shot.AnimState.paints == 0)
    local red = spawn("lh_red_ranged")
    red:LHDie(true, false, 10, 0)
    plainKill = red._lh_scored:value()
    assert(plainKill > 0 and plainKill ~= bonusKill)
    local unscored = spawn("lh_blue_ranged")
    unscored:LHDie(false, false, 0, 0)
    assert(unscored._lh_scored:value() == 0 and unscored._lh_scored.writes == 0)
    local hero = spawn("lh_hero_shot")
    hero:LHSetTeam(1)
    assert(hero._lh_shotteam:value() == 1 and hero.AnimState.paints == 0)
    assert(#spawn("lh_arena_x").children == 0)
end)

TheNet.dedicated = false
local hud = { team = netvar(), mode = netvar() }
ThePlayer = { components = {}, player_classified = { _lh = hud } }
test("English deny markers stay compact and scores identify the winner and bonus", function()
    local ally = spawn("lh_blue_melee")
    ally:LHHealth(50)
    assert(ally._lh_bar.deny.visible and ally._lh_bar.deny.text == "D")
    ally:LHDie(true, false, 5, 0)
    assert(ally.children[#ally.children].Label.text == "Deny +5")
    local enemy = spawn("lh_red_ranged")
    enemy:LHDie(true, false, 19, 4)
    local label = enemy.children[#enemy.children].Label
    assert(label.text == "Last Hit +19 (+4 bonus)")
    hud.team:set(2)
    hud.mode:set(5)
    Visual.RefreshPerspective()
    assert(label.text == "Rival Last Hit +19 (+4 bonus)")
    assert(ally.children[#ally.children].Label.text == "Rival Deny +5")
    hud.team:set(1)
    hud.mode:set(3)
    local botKill = spawn("lh_blue_ranged")
    botKill:LHDie(false, true, 15, 0)
    assert(botKill.children[#botKill.children].Label.text == "AI Last Hit +15")
    hud.mode:set(0)
end)

test("AI difficulty names load in English and Chinese", function()
    local function check(labels)
        dofile("scripts/prefabs/lh_opponent.lua")
        local bot = spawn("lh_opponent")
        assert(bot.Label.text == "AI")
        for i, expected in ipairs(labels) do
            bot._lh_difficulty:set(i + 1)
            bot.events.lh_difficultydirty(bot)
            assert(bot.Label.text == expected)
        end
    end
    check({"Easy AI", "Normal AI", "Hard AI"})
    -- Simulate another host loading the shared difficulty names in Chinese.
    I18n.SetLanguage("zh")
    local english = package.loaded["lh/session"]
    package.loaded["lh/session"] = nil
    check({"AI · 简单", "AI · 普通", "AI · 困难"})
    package.loaded["lh/session"] = english
end)

test("host swaps models, bars, deny markers, shots and arena without changing team IDs", function()
    local a, b = spawn("lh_blue_melee"), spawn("lh_red_melee")
    local arena, shot = spawn("lh_arena_x"), spawn("lh_shot")
    shot:LHSetTeam(1)
    a:LHHealth(a.lh_maxhp / 2)
    assert(a._lh_bar.deny.visible == false and a._lh_bar.deny.text == "反")
    a:LHHealth(a.lh_maxhp / 2 - 1)
    b:LHHealth(b.lh_maxhp / 2 - 1)
    local function check(side)
        for i, u in ipairs({ a, b }) do
            local ally = i == side
            assert(u.lh_team == i and u.AnimState.blue == ally)
            assert(u._lh_bar.fill.blue == ally and u._lh_bar.deny.visible == ally)
            assert(arena._lh_pieces[i][1].blue == ally)
        end
        assert(shot.AnimState.blue == (side == 1))
    end
    check(1)
    hud.team:set(2)
    hud.mode:set(5)
    Visual.RefreshPerspective()
    check(2)
    local paints = a.AnimState.paints
    Visual.RefreshPerspective()
    assert(a.AnimState.paints == paints)
end)

test("hero projectiles are larger and brighter and recolour on a side change", function()
    local hero, creep = spawn("lh_hero_shot"), spawn("lh_shot")
    hero:LHSetTeam(2)
    creep:LHSetTeam(2)
    assert(hero.AnimState.scale > creep.AnimState.scale)
    for _, side in ipairs({2, 1, 2}) do
        hud.team:set(side)
        Visual.RefreshPerspective()
        assert(hero.AnimState.blue == (side == 2))
        assert(hero.AnimState.blue == creep.AnimState.blue)
        assert(hero.AnimState.glow > creep.AnimState.glow)
    end
end)

local function checkThreshold(u, damage)
    local bar = u._lh_bar
    local expected = require("lh/tuning").BAR_WIDTH * (damage / u.lh_maxhp - .5)
    assert(bar.mark.visible and math.abs(bar.mark.offsetX - expected) < .00001)
    local r, g, b = unpack(bar.text.colour)
    if u.lh_hp:value() <= damage then
        assert(r == 1 and g == .83 and b == .34)
    else
        assert(r == 1 and g == 1 and b == 1)
    end
end

test("local tier alone moves every existing kill marker and recolours unchanged HP", function()
    local units = {spawn("lh_blue_melee"), spawn("lh_red_melee"),
                   spawn("lh_blue_ranged"), spawn("lh_red_ranged")}
    local hp = {55, 56, 60, 61}
    for i, u in ipairs(units) do
        u:LHHealth(hp[i])
        checkThreshold(u, 50) -- Older snapshots have no tier field.
    end
    hud.tier, hud.other_tier = netvar(), netvar()
    hud.other_tier:set(2)
    local function update(tier, damage)
        hud.tier:set(tier)
        Visual.RefreshPerspective()
        for _, u in ipairs(units) do checkThreshold(u, damage) end
    end
    update(0, 50)
    update(1, 55)
    update(2, 60)
    local late = spawn("lh_red_ranged")
    late:LHHealth(60)
    checkThreshold(late, 60)
    update(1, 55)
    checkThreshold(late, 55)
    hud.team:set(1)
    update(0, 50)
    units[1]:LHHealth(50)
    checkThreshold(units[1], 50)
    assert(units[1]._lh_bar.deny.visible and not units[2]._lh_bar.deny.visible)
    update(2, 60)
    hud.tier = nil
    hud.team:set(2)
    Visual.RefreshPerspective()
    for _, u in ipairs(units) do checkThreshold(u, 50) end
end)

test("floating scores retain the actual award across style, side and opponent changes", function()
    local function kill(name, scorer, total, bonus)
        local u = spawn(name)
        u:LHDie(scorer == 1, scorer == 2, total, bonus)
        assert(not u._lh_bar.deny.visible)
        return u.children[#u.children]
    end
    local a, b = kill("lh_blue_ranged", 1, 5, 0), kill("lh_red_ranged", 1, 10, 0)
    local c, d = kill("lh_blue_melee", 2, 19, 4), kill("lh_red_melee", 2, 8, 0)
    assert(a.Label.text == "对手反补 +5" and b.Label.text == "对手正补 +10")
    assert(c.Label.text == "正补 +19（追分 +4）" and d.Label.text == "反补 +8")
    hud.style = netvar()
    hud.style:set(2)
    Visual.RefreshPerspective()
    assert(a.Label.text == "对手反补 +5" and b.Label.text == "对手正补 +10")
    assert(c.Label.text == "正补 +19（追分 +4）" and d.Label.text == "反补 +8")
    hud.team:set(1)
    Visual.RefreshPerspective()
    assert(a.Label.text == "反补 +5" and b.Label.text == "正补 +10")
    assert(c.Label.text == "对手正补 +19（追分 +4）" and d.Label.text == "对手反补 +8")
    hud.mode:set(3)
    Visual.RefreshPerspective()
    assert(c.Label.text == "AI 正补 +19（追分 +4）" and d.Label.text == "AI 反补 +8")
    hud.style:set(1)
    Visual.RefreshPerspective()
    assert(c.Label.text == "AI 正补 +19（追分 +4）" and d.Label.text == "AI 反补 +8")
end)

test("mixed duel labels match actual score increases as the deficit shrinks", function()
    local T = require("lh/tuning")
    local View = require("lh/laneview")
    local Match = require("lh/match")
    local view = View.new({}, nil, "pvp", nil, T.STYLES.melee, T.STYLES.ranged)
    local m = Match.new(view, "pvp", view.style, nil, view.otherStyle, true)
    hud.team:set(1)
    hud.mode:set(5)
    m.hits = 6
    local function award(name, scorer, expected, text)
        local inst = spawn(name)
        local u = {match = m, team = inst.lh_team, hp = T.PLAYER_DAMAGE, inst = inst}
        local before = m:Points(scorer)
        m:Damage(u, T.PLAYER_DAMAGE, scorer == 1, scorer == 2)
        assert(m:Points(scorer) - before == expected)
        assert(inst.children[#inst.children].Label.text == text)
    end
    award("lh_blue_melee", 2, 19, "对手正补 +19（追分 +4）")
    award("lh_red_ranged", 2, 9, "对手反补 +9（追分 +1）")
    award("lh_red_melee", 1, 10, "正补 +10")
end)

test("remote spawn reads current side before HUD refresh and responds to late netvars", function()
    TheWorld.ismastersim = false
    hud.team:set(2)
    hud.mode:set(5)
    hud.style:set(2)
    hud.tier = netvar()
    hud.tier:set(2)
    local u, shot = spawn("lh_red_ranged"), spawn("lh_shot")
    assert(not u.LHDie and not shot.LHSetTeam)
    u.lh_hp:set(60)
    u.events.lh_hpdirty(u)
    assert(u.AnimState.blue and u._lh_bar.deny.visible)
    checkThreshold(u, 60)
    hud.tier:set(0)
    Visual.RefreshPerspective()
    checkThreshold(u, 50)
    shot._lh_shotteam:set(2)
    shot.events.lh_shotdirty(shot)
    assert(shot.AnimState.blue)
    local hero = spawn("lh_hero_shot")
    assert(not hero.LHSetTeam)
    hero._lh_shotteam:set(1)
    hero.events.lh_shotdirty(hero)
    assert(not hero.AnimState.blue)
    u._lh_scored:set(plainKill)
    u.events.lh_unitscored(u)
    assert(u.children[#u.children].Label.text == "对手正补 +10")
    local early = factories.lh_blue_melee()
    early._lh_scored:set(bonusKill)
    early.ready(early)
    local count = #early.children
    assert(early.children[count].Label.text == "正补 +19（追分 +4）")
    early.events.lh_unitscored(early)
    assert(#early.children == count)
    u.removed = true
    ThePlayer = nil
    Visual.RefreshPerspective()
    assert(u.AnimState.blue and not shot.AnimState.blue and hero.AnimState.blue)
end)

I18n.SetLanguage("en")
print(string.format("%d visual tests passed", passed))
