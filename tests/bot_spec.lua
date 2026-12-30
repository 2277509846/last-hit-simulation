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
    assert(a.target.match:Commit(a))
end

-- Keep a single target in both heroes' reach and remove unrelated lane pressure.
local function contest(mode, wave, team)
    local m = Match.new({ Strike = strike }, mode)
    for i = 1, wave do m:Wave() end
    local u = m.units[#m.units]
    if u.team ~= team then u = m.units[#m.units - 1] end
    m.units = { u }
    u.hp, u.x, u.z = 30, m.bot.x, m.bot.z
    return m, u
end

test("bot and player use the same wind-up, range, damage and cooldown", function()
    local m, u = contest("normal", 1, 1)
    m:Step(6)
    assert(m.bot.pending.start == 6 and m.bot.pending.due == 6 + T.PLAYER_WINDUP)
    u.hp = 100 -- Make the attack nonlethal to measure its damage.
    m:Step(13)
    assert(u.hp == 100)
    m:Step(14)
    assert(u.hp == 100 - T.PLAYER_DAMAGE and not m.bot.pending)
    assert(m.bot.ready == 6 + T.PLAYER_PERIOD)
    m:Step(30)
    assert(not m.bot.pending)
    m:Step(36)
    assert(m.bot.pending)
    u.x = m.bot.x + T.PLAYER_RANGE + .01
    m:Step(44)
    assert(u.hp == 50 and m.bot.ready == 36 and not m.bot.pending)
end)

test("deny threshold is strict at both start and impact", function()
    local m, u = contest("hard", 1, 2)
    u.hp = u.maxhp / 2
    local incoming = { target = u, source = {ranged = true}, flying = true, x = u.x, z = u.z }
    assert(not m.bot:Choose({u}, {incoming, incoming}, 3))
    u.hp = u.hp - 1
    assert(m.bot:Choose({u}, {incoming, incoming}, 3) == u)
    u.hp = 30
    m:Step(3)
    assert(m.bot.pending)
    u.hp = u.maxhp / 2
    m:Step(11)
    assert(u.hp == u.maxhp / 2 and m.bot.denies == 0 and m.misses == 0)
end)

test("decision intervals and visible information differ by difficulty", function()
    for mode, interval in pairs({ easy = 12, normal = 6, hard = 3 }) do
        local m, u = contest(mode, 1, 1)
        for tick = 1, interval - 1 do
            m:Step(tick)
            assert(not m.bot.pending)
        end
        m:Step(interval)
        assert(m.bot.pending and m.bot.pending.start == interval)
        local hero = setmetatable({player = true}, {
            __index = function(_, key)
                assert(key == "source", "read a hero's private attack data")
            end,
        })
        u.hp = T.PLAYER_DAMAGE + T.MELEE_DAMAGE
        local creep = { x = u.x, z = u.z, range = 1 }
        local swing = { source = creep, target = u, due = interval + 6 }
        local shot = { source = {ranged = true, dead = true}, flying = true,
            target = u, x = u.x + 1, z = u.z }
        assert(not m.bot:Choose({u}, {hero}, interval))
        assert((m.bot:Choose({u}, {hero, swing}, interval) == u) == (mode == "hard"))
        assert((m.bot:Choose({u}, {hero, shot}, interval) == u) == (mode ~= "easy"))
        -- A lethal shot will arrive after a stationary swing but before the
        -- bot can cover the gap and swing. Hard can avoid this wasted trip.
        u.x, u.z, u.hp = m.bot.x + 4, m.bot.z, 30
        shot.x, shot.z = u.x + 4, u.z
        assert(not m.bot:Choose({u}, {shot}, interval))
        assert((m.bot.target == nil) == (mode == "hard"))
    end
end)

test("simultaneous contests alternate by birth wave in either callback order", function()
    for wave = 1, 2 do
        for team = 1, 2 do
            for _, playerQueuedFirst in ipairs({true, false}) do
                local m, u = contest("hard", wave, team)
                local playerWins = wave == 1
                local deaths = 0
                m.view.Death = function(_, victim, scored, bybot)
                    assert(victim == u and scored == playerWins and bybot ~= scored)
                    deaths = deaths + 1
                end
                if playerQueuedFirst then assert(m:Begin(u, 3)) end
                m:Step(3)
                assert(m.bot.pending)
                if not playerQueuedFirst then assert(m:Begin(u, 3)) end
                m:Step(11)
                m:Damage(u, 50, false, true)
                assert(deaths == 1 and not m.pending and not m.bot.pending)
                assert(m.hits == (playerWins and team == 2 and 1 or 0))
                assert(m.denies == (playerWins and team == 1 and 1 or 0))
                assert(m.bot.hits == (not playerWins and team == 1 and 1 or 0))
                assert(m.bot.denies == (not playerWins and team == 2 and 1 or 0))
                assert(m.misses == m.bot.denies and m.bot.misses == m.denies)
            end
        end
    end
end)

test("earlier hits and creeps keep their place in the timeline", function()
    local m, u = contest("hard", 2, 2)
    assert(m:Begin(u, 2))
    m:Step(3)
    m:Step(10)
    m:Step(11)
    assert(m.hits == 1 and m.bot.denies == 0)
    m, u = contest("normal", 1, 1)
    u.hp = T.MELEE_DAMAGE
    m.attacks[1] = { source = { x = u.x, z = u.z, range = 2 }, target = u, due = 14 }
    m:Step(6)
    assert(m.bot.pending and m:Begin(u, 6))
    m:Step(14)
    assert(m.denies == 0 and m.bot.hits == 0 and m.bot.misses == 1)
end)

test("points precede last hits and misses never break a tie", function()
    local m = Match.new(nil, "normal")
    m.hits, m.denies, m.bot.denies = 1, 0, 3
    assert(m:Winner() == "bot")
    m.bot.denies = 2
    assert(m:Winner() == "player")
    m.bot.hits = 1
    assert(m:Winner() == "bot")
    m.denies, m.misses = 2, 15
    assert(m:Winner() == "draw")
end)

local function full(mode, compete, style)
    local count, spawned, moved, swung, idled = {0, 0}, 0, 0, 0, 0
    local m = Match.new({
        SpawnBot = function() spawned = spawned + 1 end,
        MoveBot = function() moved = moved + 1 end,
        AttackBot = function() swung = swung + 1 end,
        IdleBot = function() idled = idled + 1 end,
        Strike = strike,
        Origin = function(_, team) assert(team == 1); return 0, 0 end,
        Death = function(_, u, scored, bybot)
            assert(not (scored and bybot))
            count[u.team] = count[u.team] + 1
        end,
    }, mode, style)
    local bot = m.bot
    assert(bot.style == m.style)
    local cadence = m.style.speed and 13 or 6
    for tick = 0, T.DURATION - 1 do
        local x, z = bot.x, bot.z
        m:Step(tick)
        assert((bot.x - x)^2 + (bot.z - z)^2 <= (T.BOT_SPEED / T.FPS)^2 + .00001)
        assert(math.abs(bot.x) < 14 and math.abs(bot.z) < 6)
        if compete and tick % cadence == 0 then
            for _, u in ipairs(m.units) do
                if u.hp <= T.PLAYER_DAMAGE and u.x^2 + u.z^2 < m.style.range^2
                    and m:Begin(u, tick) then break end
            end
        end
    end
    assert(spawned == 1 and swung > 0 and moved > 0 and idled > 0)
    assert(m.wave == 20 and count[1] <= 80 and count[2] <= 80)
    assert(bot.hits + bot.misses == count[1] and m.hits + m.misses == count[2])
    assert(bot.denies <= m.misses and m.denies <= bot.misses)
    return m
end

test("full matches, solo compatibility, graded difficulty and opposition", function()
    assert(not Match.new().bot and not Match.new(nil, "solo").bot)
    local prev = 0
    for _, mode in ipairs({"easy", "normal", "hard"}) do
        local m = full(mode, false)
        print("    " .. mode, "bot hits", m.bot.hits, "denies", m.bot.denies)
        assert(m.bot.hits > prev and m.bot.denies > 0 and m:Winner() == "bot")
        prev = m.bot.hits
        m = full(mode, true)
        assert(m.hits > 0 and m.bot.hits > 0)
    end
end)

test("ranged bots finish full matches with graded difficulty and live opposition", function()
    local prev = 0
    for _, mode in ipairs({"easy", "normal", "hard"}) do
        local m = full(mode, false, T.STYLES.ranged)
        print("    ranged " .. mode, "bot hits", m.bot.hits, "denies", m.bot.denies)
        assert(m.bot.hits > prev and m.bot.denies > 0 and m:Winner() == "bot")
        prev = m.bot.hits
        m = full(mode, true, T.STYLES.ranged)
        assert(m.hits > 0 and m.bot.hits > 0)
    end
end)

print(string.format("%d bot tests passed", passed))
