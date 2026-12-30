-- Run from the project root with Lua 5.1.
package.path = "./scripts/?.lua;" .. package.path
local T = require("lh/tuning")
local Match = require("lh/match")
local melee, ranged = T.STYLES.melee, T.STYLES.ranged
local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print("OK  " .. name)
end

local function lane(style, otherStyle, assist, mode)
    local view = { kills = {}, shots = 0 }
    function view:Origin(team)
        assert(self.match:Side(team).style == ranged)
        return 0, 0
    end
    function view:Strike(a) assert(self.match:Commit(a)) end
    function view:Launch(a)
        assert(self.match:Side(a.team).style == ranged)
        self.shots = self.shots + 1
    end
    function view:Death(u, first, second, total, bonus)
        assert(not self.kills[u])
        self.kills[u] = { team = first and 1 or second and 2 or 0,
            tick = self.match.last, total = total, bonus = bonus }
    end
    view.match = Match.new(view, mode or "pvp", style, nil, otherStyle, assist)
    return view.match
end

-- Stationary targets two units away give ranged attacks five ticks of flight.
local function target(m, team, wave)
    return { match = m, team = team, wave = wave or 1, hp = 50, maxhp = 300, x = 2, z = 0 }
end

local function advance(m, tick)
    for i = math.max(1, m.last + 1), tick do m:Step(i) end
end

local function kill(m, team, deny)
    local u = target(m, deny and team or 3 - team)
    m:Damage(u, 50, team == 1, team == 2)
    return m.view.kills[u]
end

test("each seat uses its own release, flight time and point scale in all four pairings", function()
    assert(lane(ranged).guest.style == ranged)
    for _, first in ipairs({melee, ranged}) do
        for _, second in ipairs({melee, ranged}) do
            local m = lane(first, second)
            assert(m.assist and m.style == first and m.guest.style == second)
            local u, v = target(m, 2), target(m, 1)
            assert(m:Begin(u, 1, nil, 1) and m:Begin(v, 1, nil, 2))
            advance(m, 8)
            assert(not u.dead and not v.dead and m.view.shots == 0)
            advance(m, 9)
            assert(m.ready == 31 and m.guest.ready == 31)
            assert(m.view.shots == (first == ranged and 1 or 0) + (second == ranged and 1 or 0))
            advance(m, 14)
            for team, unit in ipairs({u, v}) do
                local style = m:Side(team).style
                local award = m.view.kills[unit]
                assert(award.team == team and award.tick == (style == melee and 9 or 14))
                assert(award.total == style.hit and award.bonus == 0 and m:Points(team) == style.hit)
            end
            assert(m:Winner() == (first == second and "draw" or first == ranged and "player" or "bot"))
        end
    end
end)

test("mixed contests use birth-wave priority on arrival and never on release", function()
    for shooter = 1, 2 do
        for wave = 1, 2 do
            for _, start in ipairs({1, 6}) do
                local m = lane(shooter == 1 and ranged or melee, shooter == 2 and ranged or melee)
                local u = target(m, 1, wave)
                assert(m:Begin(u, 1, nil, shooter))
                advance(m, start)
                assert(m:Begin(u, start, nil, 3 - shooter))
                advance(m, 14)
                local award = m.view.kills[u]
                assert(award.team == (start == 6 and wave or 3 - shooter))
                assert(award.tick == start + 8 and not next(m.attacks))
                assert(m:Side(shooter).ready == 31)
                assert(m:Side(3 - shooter).ready == (award.team == shooter and 0 or start + 30))
            end
        end
    end
end)

test("melee and ranged hits and denies use the same damage and award thresholds", function()
    for team = 1, 2 do
        for _, gap in ipairs({0, 29, 30, 31, 59, 60, 61}) do
            local tier = gap >= 60 and 2 or gap >= 30 and 1 or 0
            for _, deny in ipairs({true, false}) do
                local m = lane(melee, ranged)
                local side = m:Side(team)
                m:Side(3 - team).bonus = gap
                assert(m:BonusTier(team) == tier and m:BonusTier(3 - team) == 0)
                local u = target(m, deny and team or 3 - team)
                u.hp = 50 + 5 * tier
                assert(m:Begin(u, 1, nil, team))
                advance(m, 14)
                local award = assert(m.view.kills[u])
                local extra = deny and tier or 2 * tier
                local base = deny and side.style.deny or side.style.hit
                assert(award.team == team and award.total == base + extra and award.bonus == extra)
                assert(m:Points(team) == award.total and side.bonus == extra)
                assert(m:Side(3 - team).misses == (deny and 1 or 0))
            end
        end
    end
end)

test("nonlethal damage is exactly 50, 55 or 60, with the deny threshold unchanged", function()
    for _, style in ipairs({melee, ranged}) do
        for tier = 0, 2 do
            local m = lane(style, melee)
            m.guest.hits = tier * 3
            local ally = target(m, 1)
            ally.hp = ally.maxhp / 2
            assert(not m:Begin(ally, 1))
            ally.hp = 51 + 5 * tier
            assert(m:Begin(ally, 1))
            advance(m, 14)
            assert(ally.hp == 1 and not ally.dead and m:Points(1) == 0)
        end
    end
end)

test("direct kills re-evaluate the gap and accumulated bonus affects the result", function()
    local m = lane(melee, ranged)
    m.guest.hits = 4
    assert(kill(m, 1).total == 14 and m:BonusTier(1) == 1)
    assert(kill(m, 1, true).total == 6 and kill(m, 1).total == 12)
    assert(m:Points(1) == 32 and m.bonus == 7 and m:BonusTier(1) == 0)
    for i = 1, 3 do assert(kill(m, 1).total == 10) end
    assert(m:Points(1) == 62 and m:Points(2) == 60 and m:Winner() == "player")
end)

test("same-tick points never change another award on the same tick", function()
    for first = 1, 2 do
        for trailing = 1, 2 do
            local m = lane(melee, melee)
            m:Side(3 - trailing).hits = 2
            for _, team in ipairs({first, 3 - first}) do
                assert(m:Begin(target(m, 3 - team), 1, nil, team))
            end
            advance(m, 9)
            assert(m:Points(trailing) == 10 and m:Points(3 - trailing) == 30)
            assert(m.bonus == 0 and m.guest.bonus == 0)
        end
    end
end)

test("a lead crossing either threshold this tick cannot boost damage until the next", function()
    for _, lead in ipairs({2, 5}) do
        local m = lane(melee, melee)
        m.guest.hits = lead
        local u = target(m, 2)
        u.hp = lead == 2 and 55 or 60
        assert(m:Begin(target(m, 1), 1, nil, 2) and m:Begin(u, 1))
        advance(m, 9)
        assert(u.hp == 5 and m:Points(1) == 0)
        assert(m:BonusTier(1) == (lead == 2 and 1 or 2))
    end
end)

test("a shot uses the gap on impact, with no points for chip damage or creep kills", function()
    local m = lane(ranged, melee)
    m.guest.hits = 2
    local u, v = target(m, 2), target(m, 2)
    u.hp = 55
    assert(m:Begin(u, 1))
    advance(m, 9)
    assert(m:BonusTier(1) == 0 and not u.dead)
    kill(m, 2)
    assert(m:BonusTier(1) == 1)
    m:Damage(v, 20, true)
    assert(not m.view.kills[v] and m:Points(1) == 0)
    m:Damage(v, 30, false)
    m:Damage(v, 50, true)
    local award = m.view.kills[v]
    assert(award.team == 0 and award.total == 0 and award.bonus == 0 and m.misses == 1)
    advance(m, 14)
    assert(m.view.kills[u].total == 17 and m:Points(1) == 17 and m:BonusTier(1) == 0)
end)

test("a shot also loses damage if its owner catches up during flight", function()
    local m = lane(ranged, melee)
    m.guest.hits = 6
    local u = target(m, 1)
    u.hp = 60
    assert(m:Begin(u, 1))
    advance(m, 9)
    assert(m:BonusTier(1) == 2 and kill(m, 1).total == 19)
    advance(m, 14)
    assert(u.hp == 5 and not u.dead and m.denies == 0)
end)

test("solo and disabled assistance never award bonuses", function()
    local solo = lane(melee, ranged, true, "solo")
    assert(not solo.assist and not solo:Side(2) and solo:Points(2) == 0)
    assert(kill(solo, 1).total == 10 and solo:BonusTier(2) == 0)
    for _, mode in ipairs({"pvp", "normal"}) do
        local m = lane(ranged, melee, false, mode)
        m:Side(2).hits = 8
        assert(not m.assist and m:BonusTier(1) == 0 and kill(m, 1).total == 15)
        local u = target(m, 2)
        u.hp = 51
        assert(m:Begin(u, 1))
        advance(m, 14)
        assert(u.hp == 1)
    end
end)

test("trailing AI deals 50 damage while a trailing human against AI gets 60", function()
    for _, style in ipairs({melee, ranged}) do
        for team = 1, 2 do
            local m = lane(style, style, true, "normal")
            m.bot.x, m.bot.z = 0, 0
            m:Side(3 - team).bonus = 60
            local u = target(m, 3 - team)
            u.hp = 61
            assert(m:Begin(u, 1, nil, team))
            advance(m, 14)
            assert(u.hp == (team == 1 and 1 or 11))
        end
    end
end)

test("mixed AI uses its own range and shot speed, only the human gets assistance", function()
    for _, mode in ipairs({"easy", "normal", "hard"}) do
        local m = lane(melee, ranged, nil, mode)
        local u = target(m, 1)
        u.hp, u.x = 30, 5.2
        m.hits, m.bot.x, m.bot.z = 6, 0, 0
        assert(m.bot.style == ranged and m:BonusTier(2) == 0)
        assert(m.bot:Choose({u}, {}, 1) == u and m:Begin(u, 1, nil, 2))
        advance(m, 21)
        assert(not u.dead and m.view.shots == 1)
        advance(m, 22)
        assert(m.view.kills[u].total == 15 and m.bot.bonus == 0)

        m = lane(ranged, melee, nil, mode)
        u = target(m, 1)
        u.hp, u.x = 30, 5.2
        m.bot.hits, m.bot.x, m.bot.z = 6, 0, 0
        assert(m.bot.style == melee and not m.bot:Choose({u}, {}, 1))
        assert(m:Begin(u, 1, nil, 2))
        advance(m, 9)
        assert(u.hp == 30 and m.bot.ready == 0 and not m.bot.pending and m.view.shots == 0)
        assert(m:BonusTier(1) == 2 and kill(m, 1).total == 19)
    end
end)

print(string.format("%d mixed tests passed", passed))
