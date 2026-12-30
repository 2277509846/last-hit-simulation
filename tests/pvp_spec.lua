-- Run from the project root with Lua 5.1.
package.path = "./scripts/?.lua;" .. package.path
local Match = require("lh/match")
local T = require("lh/tuning")
local passed = 0

local function test(name, fn)
    fn()
    print("OK  " .. name)
    passed = passed + 1
end

local function strike(_, a)
    local m = a.target.match
    assert(a.player and not a.bot and m.resolving == a)
    assert(m:Side(a.team).pending == a)
    assert(not m:Commit(m:Side(3 - a.team).pending))
    assert(m:Commit(a) and not m:Commit(a))
end

local function duel()
    local m = Match.new({ Strike = strike }, "pvp")
    m:Step(0)
    return m, m.units[1], m.units[2]
end

test("independent seats and mirrored deny thresholds", function()
    local solo = Match.new()
    local ai = Match.new(nil, "hard")
    assert(solo:Side(1) == solo and not solo:Side(2))
    assert(ai:Side(2) == ai.bot)
    local m, blue, red = duel()
    assert(not m.bot and m:Side(1) == m and m:Side(2) ~= m)
    assert(m:CanTarget(red) and m:CanTarget(blue, 2))
    assert(not m:Side(3) and not m:Begin(blue, 1, nil, 3))
    assert(not solo:CanTarget(blue, 2) and not ai:CanTarget(blue, 2))
    for _, u in ipairs({ blue, red, m.units[7], m.units[8] }) do
        u.hp = u.maxhp / 2
        assert(not m:Begin(u, 1, nil, u.team) and m:CanTarget(u, 3 - u.team))
        u.hp = u.hp - 1
        assert(m:CanTarget(u, u.team))
    end
end)

test("cancellation and missed releases keep the other player's action and cooldown", function()
    local m, blue, red = duel()
    local guest = m:Side(2)
    local a = assert(m:Begin(red, 1, "blue"))
    local b = assert(m:Begin(blue, 1, "red", 2))
    assert(a.team == 1 and b.team == 2 and a.action == "blue" and b.action == "red")
    assert(not m:Begin(blue, 1, nil, 2) and not m:Commit(b))
    m:Cancel(b)
    assert(m.pending == a and not guest.pending)
    local retry = assert(m:Begin(blue, 2, "retry", 2))
    m:Cancel(b)
    m:Step(9)
    assert(red.hp == red.maxhp - T.PLAYER_DAMAGE and guest.pending == retry)
    assert(m.ready == 1 + T.PLAYER_PERIOD and not m.pending)
    m.view.Strike = function(_, token) assert(token == retry) end
    local miss
    m.view.Miss = function(_, token) miss = token end
    m:Step(10)
    assert(miss == retry and not guest.pending and guest.ready == 0 and blue.hp == blue.maxhp)
    assert(not m:Begin(red, 11) and m:Begin(blue, 11, nil, 2))
    m.view.Strike = strike
    m:Step(19)
    assert(blue.hp == blue.maxhp - T.PLAYER_DAMAGE and guest.ready == 11 + T.PLAYER_PERIOD)
    assert(m:Begin(red, 31) and not m:Begin(blue, 31, nil, 2))
end)

test("same-tick last hits, denies, misses and winner are symmetric", function()
    local m, blue, red = duel()
    local guest = m:Side(2)
    local deaths = {}
    m.view.Death = function(_, u, first, second)
        assert(first ~= second and not deaths[u])
        deaths[u] = first and 1 or 2
    end
    blue.hp, red.hp = 50, 50
    assert(m:Begin(red, 1) and m:Begin(blue, 1, nil, 2))
    m:Step(9)
    assert(m.hits == 1 and guest.hits == 1 and deaths[red] == 1 and deaths[blue] == 2)
    blue, red = m.units[1], m.units[2]
    blue.hp, red.hp = 50, 50
    assert(m:Begin(red, 31, nil, 2) and m:Begin(blue, 31))
    m:Step(39)
    assert(m.denies == 1 and guest.denies == 1 and deaths[blue] == 1 and deaths[red] == 2)
    assert(m.misses == 1 and guest.misses == 1 and m:Winner() == "draw")
    m:Damage(m.units[2], 300, false, true)
    assert(m:Winner() == "bot" and m.misses == 2)
    m:Damage(m.units[4], 300, true)
    assert(m:Winner() == "player")
end)

test("simultaneous lethal hits alternate by birth wave in either arrival order", function()
    for wave = 1, 2 do
        for team = 1, 2 do
            for first = 1, 2 do
                local m = duel()
                if wave == 2 then m:Wave() end
                local u = m.units[#m.units]
                if u.team ~= team then u = m.units[#m.units - 1] end
                u.hp = 40
                m:Wave() -- A surviving creep retains its original initiative.
                local miss, death
                m.view.Miss = function(_, a) assert(not miss); miss = a.team end
                m.view.Death = function(_, victim, one, two)
                    assert(not death and victim == u and one ~= two)
                    death = one and 1 or 2
                end
                assert(m:Begin(u, 1, nil, first) and m:Begin(u, 1, nil, 3 - first))
                m:Step(9)
                assert(death == wave and miss == 3 - wave)
                local winner, loser = m:Side(death), m:Side(miss)
                assert(not winner.pending and not loser.pending)
                assert(winner.ready == 31 and loser.ready == 0)
                assert(winner.hits == (team == wave and 0 or 1))
                assert(winner.denies == (team == wave and 1 or 0))
                assert(loser.misses == winner.denies)
            end
        end
    end
end)

test("earlier releases and existing creep impacts take precedence", function()
    local m, blue = duel()
    blue.hp = 40
    assert(m:Begin(blue, 1, nil, 2) and m:Begin(blue, 2))
    m:Step(9)
    m:Step(10)
    assert(m:Side(2).hits == 1 and m.denies == 0 and m:Winner() == "bot")
    local r, target, src = duel()
    target.hp = T.MELEE_DAMAGE
    src.x, src.z = target.x + 1, target.z
    r.attacks[1] = { source = src, target = target, due = 20 }
    assert(r:Begin(target, 12, nil, 2) and r:Begin(target, 12))
    r:Step(20)
    assert(r:Side(2).misses == 1 and r.denies == 0 and r:Side(2).hits == 0)
    assert(r:Winner() == "draw")
end)

local function fullDuel(style)
    local deaths = {0, 0}
    local shots, ended = 0, 0
    local function noBot() error("unexpected bot in human duel") end
    local m = Match.new({
        Strike = strike, SpawnBot = noBot, MoveBot = noBot, IdleBot = noBot, AttackBot = noBot,
        Origin = function() return 0, 0 end,
        Launch = function(_, a) if a.team then shots = shots + 1 end end,
        EndShot = function(_, a) if a.team then ended = ended + 1 end end,
        Death = function(_, u, one, two)
            assert(not (one and two))
            deaths[u.team] = deaths[u.team] + 1
        end,
    }, "pvp", style)
    for tick = 0, T.DURATION - 1 do
        m:Step(tick)
        -- Different click cadences create both simultaneous and staggered races.
        for team = 1, 2 do
            if tick % (5 + team) == 0 then
                for _, u in ipairs(m.units) do
                    if u.hp <= T.PLAYER_DAMAGE and u.x^2 + u.z^2 < style.range^2
                        and m:Begin(u, tick, nil, team) then break end
                end
            end
        end
    end
    assert(m.wave == 20 and not m.bot)
    assert(shots == ended and (shots > 0) == (style.speed ~= nil))
    for team = 1, 2 do
        local side = m:Side(team)
        assert(side.hits > 0 and side.denies > 0)
        assert(side.hits + side.misses == deaths[3 - team])
        assert(side.denies <= m:Side(3 - team).misses)
    end
end

test("ten-minute duel creates no AI and accounts for every killed creep once", function()
    fullDuel(T.STYLES.melee)
end)

test("ten-minute ranged duel accounts for every hero projectile and kill", function()
    fullDuel(T.STYLES.ranged)
end)

print(string.format("%d PvP tests passed", passed))
