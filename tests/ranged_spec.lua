-- Run from the project root with Lua 5.1.
package.path = "./scripts/?.lua;" .. package.path
local T = require("lh/tuning")
local Match = require("lh/match")
local ranged = T.STYLES.ranged
local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print("OK  " .. name)
end

-- Keep one stationary creep from each side and track shot lifetimes.
local function lane(mode, wave)
    local view = { from = {{-4, 0}, {4, 0}}, shots = {}, ended = 0, misses = 0 }
    function view:Origin(team)
        local pt = self.from[team]
        if pt then return pt[1], pt[2] end
    end
    function view:Strike(a) a.target.match:Commit(a) end
    function view:Miss() self.misses = self.misses + 1 end
    function view:Launch(a)
        assert(a.flying and a.team and not a.source and not self.shots[a])
        self.shots[a] = true
    end
    function view:Fly(a) assert(self.shots[a]) end
    function view:EndShot(a)
        assert(self.shots[a])
        self.shots[a], self.ended = nil, self.ended + 1
    end
    local m = Match.new(view, mode or "pvp", ranged)
    for i = 1, wave or 1 do m:Wave() end
    local blue, red = m.units[#m.units - 7], m.units[#m.units - 6]
    if blue.team ~= 1 then blue, red = red, blue end
    m.units = { blue, red }
    for _, u in ipairs(m.units) do
        u.x, u.z, u.hp, u.windup = 0, 0, 50, {}
    end
    return m, blue, red
end

local function advance(m, tick)
    for i = math.max(1, m.last + 1), tick do m:Step(i) end
end

test("default style and both point scales, then last hits for equal scores", function()
    assert(Match.new().style == T.STYLES.melee)
    assert(T.Points(T.STYLES.melee, 1, 2) == 20 and T.Points(ranged, 1, 2) == 31)
    local m = lane()
    local other = m:Side(2)
    m.hits, other.denies = 8, 16
    assert(m:Winner() == "bot")
    other.denies = 15
    assert(m:Winner() == "player")
    m.hits, m.denies, other.hits, other.denies = 0, 15, 8, 0
    assert(m:Winner() == "bot")
    other.hits, other.denies, other.misses = 0, 15, 12
    assert(m:Winner() == "draw")
end)

test("release uses the current origin, starts cooldown and travels 12 units per second", function()
    local m, _, u = lane("solo")
    local a = assert(m:Begin(u, 1))
    advance(m, 8)
    assert(m.pending == a and not a.flying and not next(m.view.shots))
    m.view.from[1] = {3.6, -4.8}
    advance(m, 9)
    assert(m.view.shots[a] and a.x == 3.6 and a.z == -4.8 and u.hp == 50)
    assert(not m.pending and m.ready == 31 and not m:Commit(a))
    m:Cancel(a)
    m.view.from[1] = {100, 100}
    advance(m, 10)
    assert(math.abs(a.x - 3.36) < .00001 and math.abs(a.z + 4.48) < .00001)
    advance(m, 23)
    assert(u.hp == 50 and not a.cancelled)
    advance(m, 24)
    assert(u.dead and m.hits == 1 and m.view.ended == 1 and not next(m.view.shots))
end)

test("cancelled, missing, out-of-range and no-longer-deniable releases cannot launch", function()
    local m, ally, enemy = lane()
    m:Cancel(assert(m:Begin(enemy, 1)))
    advance(m, 9)
    assert(not m.pending and m.view.misses == 0)
    for _, x in ipairs({false, 6.01}) do
        m.view.from[1] = x and {x, 0} or nil
        local a = assert(m:Begin(enemy, m.last))
        advance(m, a.due)
        assert(not m.pending and not a.flying and m.ready == 0)
    end
    m.view.from[1] = {0, 0}
    local a = assert(m:Begin(ally, m.last))
    ally.hp = ally.maxhp / 2
    advance(m, a.due)
    assert(not a.flying and not m.pending and m.ready == 0 and m.view.misses == 3)
    assert(not next(m.view.shots) and enemy.hp == 50)
end)

test("a homing shot survives a turn, a late cancellation and a second release", function()
    local m, ally, enemy = lane()
    m.view.from[1] = {-6, 0}
    local first = assert(m:Begin(enemy, 1))
    advance(m, 9)
    enemy.x, enemy.z = 7, 1
    advance(m, 30)
    assert(first.z > 0 and not m:Begin(ally, 30))
    m.view.from[1] = {0, 0}
    advance(m, 31)
    local second = assert(m:Begin(ally, 31))
    m:Cancel(first)
    assert(m.pending == second)
    advance(m, 39)
    assert(m.view.shots[first] and m.view.shots[second] and not m.pending)
    advance(m, 40)
    assert(ally.dead and m.denies == 1 and not enemy.dead)
    advance(m, 42)
    assert(enemy.dead and m.hits == 1 and m.ready == 61 and m.view.ended == 2)
end)

test("a dead target clears its shot once, without refunding or awarding the kill", function()
    local m, _, enemy = lane()
    assert(m:Begin(enemy, 1))
    advance(m, 9)
    m:Damage(enemy, 50, false)
    advance(m, 35)
    assert(m.hits == 0 and m.misses == 1 and m.ready == 31 and m.view.misses == 0)
    assert(m.view.ended == 1 and not next(m.view.shots))
end)

test("different launches landing together use the birth wave, earlier arrivals always win", function()
    for wave = 1, 2 do
        for team = 1, 2 do
            for first = 1, 2 do
                for _, tied in ipairs({true, false}) do
                    local m = lane("pvp", wave)
                    local u = m.units[team]
                    m:Wave() -- The target survives into a later wave.
                    m.units = {u}
                    m.view.from[3 - first] = {tied and 2.8 or 2.4, 0}
                    assert(m:Begin(u, 1, nil, first))
                    advance(m, 4)
                    assert(m:Begin(u, 4, nil, 3 - first))
                    advance(m, 17)
                    assert(not u.dead)
                    advance(m, 18)
                    assert((not u.dead) == tied)
                    advance(m, 19)
                    local winner = tied and wave or 3 - first
                    local own, other = m:Side(winner), m:Side(3 - winner)
                    assert(own.hits == (team == winner and 0 or 1) and own.denies == (team == winner and 1 or 0))
                    assert(other.hits + other.denies == 0 and other.misses == own.denies)
                    assert(m.view.ended == 2 and m.view.misses == 0 and m:Side(first).ready == 31)
                end
            end
        end
    end
end)

test("a creep between simultaneous hero impacts retains its queue slot", function()
    local m, blue, red = lane()
    red.hp = T.PLAYER_DAMAGE + T.MELEE_DAMAGE
    m.view.from[1] = {-2.8, 0}
    assert(m:Begin(red, 1, nil, 2))
    m.attacks[2] = { source = blue, target = red, due = 19 }
    advance(m, 4)
    assert(m:Begin(red, 4, nil, 1))
    advance(m, 19)
    assert(red.dead and m.hits == 0 and m.misses == 1 and m:Side(2).denies == 0)
    assert(m.view.ended == 2)
end)

test("the bot fires from its own position and can move before impact", function()
    local m, u = lane("normal")
    m.units = {u}
    m.view.Origin = function() error("bot queried a human origin") end
    m.bot.x, m.bot.z = 6, 0
    m:Step(6)
    local shot = assert(m.bot.pending)
    advance(m, 14)
    assert(shot.x == 6 and shot.z == 0 and shot.team == 2 and m.bot.ready == 36)
    advance(m, 28)
    assert(m.bot.x < 6 and u.hp == 50)
    advance(m, 29)
    assert(u.dead and m.bot.hits == 1 and m.view.ended == 1)
end)

test("normal and hard include flight time in forecasts, never hero intent", function()
    for _, mode in ipairs({"easy", "normal", "hard"}) do
        local m, u = lane(mode)
        local b = m.bot
        u.hp = 80
        local hidden = setmetatable({}, { __index = function(_, k) assert(k == "source") end })
        local shot = { source = { ranged = true }, target = u, flying = true, x = 4, z = 0 }
        -- The creep projectile will arrive in 12 ticks. A short shot takes
        -- 8 + 3 ticks, while the longer shot takes 8 + 4.
        b.x, b.z = 1, 0
        assert(not b:Choose({u}, {hidden, shot}, 12))
        b.x = 1.21
        assert((b:Choose({u}, {hidden, shot}, 12) == u) == (mode ~= "easy"))
        b.x, u.hp = 6, 70
        local windup = { source = {x = 1, z = 0, range = 2}, target = u, due = 35 }
        assert((b:Choose({u}, {hidden, windup}, 12) == u) == (mode == "hard"))
    end
end)

print(string.format("%d ranged tests passed", passed))
