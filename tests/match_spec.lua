-- Run from the project root with Lua 5.1. No game installation is needed.
package.path = "./scripts/?.lua;" .. package.path
local Match = require("lh/match")
local T = require("lh/tuning")
local passed = 0
local function test(name, fn)
    fn()
    print("OK  " .. name)
    passed = passed + 1
end

local function match()
    local m = Match.new({ Strike = function(_, a) assert(a.target.match:Commit(a)) end })
    m:Step(0)
    return m, m.units[1], m.units[2]
end

test("strict deny threshold for both classes and no cross-match targeting", function()
    local m, ally, enemy = match()
    assert(m:CanTarget(enemy))
    for _, u in ipairs({ally, m.units[7]}) do
        u.hp = u.maxhp / 2
        assert(not m:Begin(u, 1))
        u.hp = u.hp - 1
        assert(m:CanTarget(u))
    end
    assert(not Match.new():CanTarget(enemy))
end)

test("cancel before contact; exact lethal hit; cooldown survives movement", function()
    local m, ally, enemy = match()
    enemy.hp = 50
    local first = m:Begin(enemy, 1)
    assert(first and not m:Commit(first))
    m:Cancel(first)
    m:Step(9)
    assert(enemy.hp == 50 and m.hits == 0)
    local nextattack = m:Begin(enemy, 10)
    assert(nextattack and not m:Begin(enemy, 10))
    m:Step(17)
    assert(enemy.hp == 50)
    m:Step(18)
    m:Cancel(nextattack)
    assert(m.hits == 1 and enemy.dead)
    ally.hp = 40
    assert(not m:Begin(ally, 39))
    assert(m:Begin(ally, 40))
    m:Step(48)
    assert(m.denies == 1 and m.misses == 0)
end)

test("first lethal impact owns a contested tick, never the previous hitter", function()
    for _, playerFirst in ipairs({true, false}) do
        local m, ally, enemy = match()
        ally.x, ally.z = enemy.x - 1, enemy.z
        enemy.hp = 20
        local function creepAttack()
            m.attacks[#m.attacks + 1] = {target = enemy, source = ally, due = 20}
        end
        if not playerFirst then creepAttack() end
        assert(m:Begin(enemy, 12))
        if playerFirst then creepAttack() end
        m:Step(20)
        m:Damage(enemy, 50, true)
        assert(m.hits == (playerFirst and 1 or 0) and m.hits + m.misses == 1)
        assert(not m.pending and not m:CanTarget(enemy))
    end
end)

test("projectile only damages on arrival, even after its source dies", function()
    local m, _, target = match()
    local src = m.units[7]
    src.x, src.z = target.x - 5, target.z
    m.attacks[1] = {target = target, source = src, due = 1}
    m:Step(1)
    assert(target.hp == 300 and m.attacks[1].flying)
    m:Damage(src, src.hp, false)
    for i = 2, 12 do m:Step(i) end
    assert(target.hp == 300)
    for i = 13, 17 do m:Step(i) end
    assert(target.hp == 270)
end)

test("failed release never consumes damage or cooldown", function()
    local m, _, target = match()
    m.view.Strike = function() end -- Out of range in the view.
    assert(m:Begin(target, 1))
    m:Step(9)
    assert(m.ready == 0 and not m.pending and target.hp == 300)
end)

test("melee units spread out when the first wave engages", function()
    local m = match()
    for tick = 1, 180 do m:Step(tick) end
    assert(#m.units == 8)
    for i, u in ipairs(m.units) do
        if not u.ranged then
            assert(u.hp < u.maxhp)
            for j = i + 1, #m.units do
                local v = m.units[j]
                if v.team == u.team and not v.ranged then
                    assert((v.x - u.x)^2 + (v.z - u.z)^2 >= 1.8^2)
                end
            end
        end
    end
end)

test("ten minutes, twenty waves, bounded units and no duplicate removals", function()
    local count, alive, shots, peak = 0, {}, {}, 0
    local function gone(_, u) assert(alive[u]); alive[u] = nil end
    local m = Match.new({
        Spawn = function(_, u) count = count + 1; alive[u] = true end,
        Death = gone, Despawn = gone,
        Launch = function(_, a) shots[a] = true end,
        EndShot = function(_, a) assert(shots[a]); shots[a] = nil end,
    })
    for tick = 0, T.DURATION do
        m:Step(tick)
        peak = math.max(peak, #m.units)
        assert(#m.attacks <= 40)
        for _, u in ipairs(m.units) do
            assert(alive[u] and not u.dead and math.abs(u.z) < 6 and math.abs(u.x) < 14)
        end
    end
    assert(m.wave == 20 and count == 160 and peak <= 16)
    assert(m.hits == 0 and m.misses > 0 and m.misses <= 80)
    assert(m.last == T.DURATION - 1)
    print("    spawned", count, "peak", peak, "missed", m.misses)
end)

print(string.format("%d tests passed", passed))
