-- Run from the project root with Lua 5.1. The game supplies entities at runtime.
package.path = "./scripts/?.lua;" .. package.path
local T = require("lh/tuning")
local View = require("lh/laneview")
local Match = require("lh/match")
local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print("OK  " .. name)
end

local function entity(x, z)
    local e = { x = x, z = z, Transform = {} }
    function e.Transform:GetWorldPosition() return e.x, 0, e.z end
    function e.Transform:SetPosition(px, py, pz) e.x, e.y, e.z = px, py, pz end
    function e:IsValid() return not self.removed end
    function e:GetDistanceSqToInst(target)
        return (self.x - target.x)^2 + (self.z - target.z)^2
    end
    return e
end

function SpawnPrefab(name)
    local shot = entity()
    shot.prefab = name
    function shot:LHSetTeam(team) self.team = team end
    function shot:ListenForEvent(event, callback)
        assert(event == "onremove")
        self.onremove = callback
    end
    function shot:Remove()
        self.removed = true
        self:onremove()
    end
    return shot
end

test("strike checks the selected range and exact buffered action at release", function()
    local p, target = entity(10, 9), entity(10, 9)
    local melee = View.new({}, p, "solo")
    local ranged = View.new({}, nil, "pvp", p, T.STYLES.ranged)
    local function check(view, team, range)
        local act = { team = team, action = {}, target = { inst = target } }
        local hits = 0
        function p:GetBufferedAction() return self.buffer end
        function p:PerformBufferedAction() hits = hits + 1 end
        p.buffer = act.action
        target.x = p.x + range
        assert(view:InRange(target, team))
        view:Strike(act)
        assert(hits == 1)
        target.x = target.x + .01
        assert(not view:InRange(target, team))
        view:Strike(act)
        target.x, p.buffer = p.x + 1, {}
        view:Strike(act)
        assert(hits == 1)
    end
    check(melee, 1, 2.4)
    check(ranged, 2, 6)
end)

test("each seat uses its own range when melee and ranged players switch sides", function()
    local target = entity(4, 0)
    for _, first in ipairs({T.STYLES.melee, T.STYLES.ranged}) do
        local second = first == T.STYLES.melee and T.STYLES.ranged or T.STYLES.melee
        local a, b = entity(0, 0), entity(0, 0)
        local view = View.new({}, a, "pvp", b, first, second)
        assert(view.style == first and view.otherStyle == second)
        for team, p in ipairs({a, b}) do
            local style = team == 1 and first or second
            local action = {}
            function p:GetBufferedAction() return action end
            function p:PerformBufferedAction() self.hit = true end
            target.x = 4
            view:Strike({team = team, action = action, target = {inst = target}})
            assert((p.hit == true) == (style == T.STYLES.ranged))
            target.x = style.range
            assert(view:InRange(target, team))
            target.x = target.x + .01
            assert(not view:InRange(target, team))
        end
    end
end)

test("death forwards the awarded total and its bonus unchanged to the prefab", function()
    local view = View.new({}, nil, "normal", nil, T.STYLES.melee, T.STYLES.ranged)
    local inst = {}
    function inst:LHDie(first, second, total, bonus)
        self.first, self.second, self.total, self.bonus = first, second, total, bonus
    end
    local u = {inst = inst}
    view:Death(u, false, true, 19, 4)
    assert(not inst.first and inst.second and inst.total == 19 and inst.bonus == 4)
    view:Death(u, true, false, 5, 0)
    assert(inst.first and not inst.second and inst.total == 5 and inst.bonus == 0)
    view:Death(u, false, false, 0, 0)
    assert(not inst.first and not inst.second and inst.total == 0 and inst.bonus == 0)
end)

test("each hero launches from their current position on either lane axis", function()
    for _, axis in ipairs({ "x", "z" }) do
        local site = { x = -20, z = 60, axis = axis }
        local players = { entity(-24, 61), entity(-17, 58) }
        local view = View.new(site, players[1], "pvp", players[2], T.STYLES.ranged)
        for team, p in ipairs(players) do
            p.x = p.x + .5
            local x, z = view:Origin(team)
            local dx, dz = p.x - site.x, p.z - site.z
            if axis == "z" then dx, dz = dz, dx end
            assert(x == dx and z == dz)
            local a = { team = team, x = x, z = z }
            view:Launch(a)
            local shot = a.shot
            assert(shot.prefab == "lh_hero_shot" and shot.team == team)
            assert(shot.x == p.x and shot.z == p.z and shot.y == 1)
            p.removed = true
            assert(not view:Origin(team))
            a.x, a.z = 1, 3
            view:Fly(a)
            assert(shot.x == site.x + (axis == "z" and 3 or 1))
            assert(shot.z == site.z + (axis == "z" and 1 or 3))
            view:EndShot(a)
            assert(shot.removed and not next(view.entities))
        end
    end
end)

test("creep shots retain source colours and clear together with hero shots", function()
    local view = View.new({ x = 10, z = 20 }, entity(11, 22), "solo", nil, T.STYLES.ranged)
    local creep = { source = { team = 2 }, x = -1, z = .5 }
    local hero = { team = 1, x = 1, z = 2 }
    view:Launch(creep)
    view:Launch(hero)
    assert(creep.shot.prefab == "lh_shot" and creep.shot.team == 2)
    assert(creep.shot.x == 9 and creep.shot.z == 20.5)
    view:Clear()
    assert(creep.shot.removed and hero.shot.removed and not next(view.entities))
end)

test("frame 8 releases from the player, damage waits for the six-unit flight", function()
    local p = entity(11, 20)
    local view = View.new({ x = 10, z = 20 }, p, "solo", nil, T.STYLES.ranged)
    local match = Match.new(view, "solo", T.STYLES.ranged)
    local target = { match = match, team = 2, x = 6, z = 0, hp = 100, inst = entity(16, 20) }
    function target.inst:LHHealth(hp) self.hp = hp end
    p.buffer = {}
    function p:GetBufferedAction() return self.buffer end
    function p:PerformBufferedAction()
        assert(match:Commit(match.resolving))
        self.buffer = nil
    end
    local a = assert(match:Begin(target, 0, p.buffer, 1))
    for tick = 1, 7 do match:Step(tick) end
    assert(not a.shot)
    p.x = 10
    match:Step(8)
    assert(a.shot.x == 10 and a.shot.z == 20 and target.hp == 100)
    p.x = 0
    for tick = 9, 22 do match:Step(tick) end
    assert(target.hp == 100 and a.shot:IsValid())
    match:Step(23)
    assert(target.inst.hp == 50 and not a.shot:IsValid())
end)
print(string.format("%d lane view tests passed", passed))
