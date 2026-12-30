-- Run from the project root with Lua 5.1.
package.path = "./scripts/?.lua;" .. package.path
local Match = require("lh/match")
local T = require("lh/tuning")
local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print("OK  " .. name)
end

test("duration belongs to the round and defaults to ten minutes", function()
    local short = Match.new(nil, "solo", nil, 1)
    local standard = Match.new()
    assert(standard.duration == 10 * 60 * T.FPS and standard.duration == T.DURATION)
    assert(short.duration == 1)
    short:Step(-1)
    assert(short.last == -1 and short.wave == 0)
    short:Step(0)
    assert(not short:Begin(short.units[2], -1))
    assert(short:Begin(short.units[2], 0))
    short:Step(T.PLAYER_WINDUP)
    standard:Step(0)
    standard:Step(T.PLAYER_WINDUP)
    assert(short.last == 0 and standard.last == T.PLAYER_WINDUP)
    for _, invalid in ipairs({0, -1, 1.5, "60", false}) do
        assert(not pcall(Match.new, nil, "solo", nil, invalid))
    end
end)

local function simulate(minutes, mode, style)
    local frames, waves = T.Duration(minutes), T.Waves(minutes)
    assert(frames == minutes * 60 * T.FPS and waves == minutes * 2)
    local counts, lastSwing = {}, -1
    local m = Match.new({
        Spawn = function(_, u)
            assert(u.match.last == (u.wave - 1) * 30 * T.FPS)
            counts[u.wave] = counts[u.wave] or {0, 0}
            counts[u.wave][u.team] = counts[u.wave][u.team] + 1
        end,
        AttackBot = function(_, _, u) lastSwing = u.match.last end,
    }, mode, style, frames)
    assert(m.duration == frames and m.mode == mode and m.style == style)
    for tick = 0, frames - 1 do m:Step(tick) end
    m:Step(frames - 1)
    m:Step(frames) -- This would also be the next wave's first tick.
    m:Step(frames + T.INTERVAL)
    assert(m.last == frames - 1 and m.wave == waves and #counts == waves)
    for _, count in ipairs(counts) do assert(count[1] == 4 and count[2] == 4) end
    if m.bot then
        assert(lastSwing >= frames - 2 * T.INTERVAL and lastSwing < frames)
    end
end

test("preset and custom lengths spawn exactly two complete waves per minute", function()
    simulate(1, "solo", T.STYLES.melee)
    simulate(3, "easy", T.STYLES.ranged)
    simulate(5, "normal", T.STYLES.melee)
    simulate(7, "hard", T.STYLES.ranged)
    simulate(10, "pvp", T.STYLES.melee)
    simulate(15, "pvp", T.STYLES.ranged)
    simulate(60, "hard", T.STYLES.melee)
end)

-- Keep both targets stationary so the only difference is impact time.
local function duel(minutes, style)
    local view = { launched = 0, ended = 0 }
    function view:Strike(a) assert(a.target.match:Commit(a)) end
    function view:Origin(team) return team == 1 and -2 or 2.4, 0 end
    function view:Launch() self.launched = self.launched + 1 end
    function view:EndShot() self.ended = self.ended + 1 end
    local m = Match.new(view, "pvp", style, T.Duration(minutes))
    m:Step(0)
    m.units = {m.units[1], m.units[2]}
    for _, u in ipairs(m.units) do u.x, u.z, u.hp, u.windup = 0, 0, T.PLAYER_DAMAGE, {} end
    return m, m.units[1], m.units[2]
end

test("both seats can begin through the last tick only, even beyond the old limit", function()
    for _, minutes in ipairs({1, 15}) do
        local m, blue, red = duel(minutes, T.STYLES.melee)
        local finish = m.duration
        for team, u in ipairs({red, blue}) do
            assert(not m:Begin(u, finish, nil, team))
            assert(not m:Begin(u, finish + 1, nil, team))
            assert(m:Begin(u, finish - 1, nil, team))
        end
    end
end)

test("a strike due on the deadline cannot change the result from the previous tick", function()
    local m, blue, red = duel(15, T.STYLES.melee)
    local last = m.duration - 1
    assert(m:Begin(red, last - T.PLAYER_WINDUP))
    assert(m:Begin(blue, last + 1 - T.PLAYER_WINDUP, nil, 2))
    m:Step(last)
    assert(red.dead and m.hits == 1 and m:Winner() == "player")
    m:Step(last + 1)
    assert(not blue.dead and m:Side(2).hits == 0 and m:Winner() == "player")
end)

test("only projectiles arriving before expiry count, and replay starts clean", function()
    local m, blue, red = duel(3, T.STYLES.ranged)
    local release = m.duration - 6
    assert(m:Begin(red, release - T.PLAYER_WINDUP))
    local late = assert(m:Begin(blue, release - T.PLAYER_WINDUP, nil, 2))
    for tick = release, m.duration - 1 do m:Step(tick) end
    assert(m.view.launched == 2 and m.view.ended == 1 and red.dead and late.flying)
    local x = late.x
    m:Step(m.duration)
    m:Step(m.duration + 1)
    assert(not blue.dead and late.x == x and m.view.ended == 1 and m:Winner() == "player")
    local replay = Match.new({}, m.mode, m.style, m.duration)
    assert(replay.duration == m.duration and replay.last == -1 and replay.wave == 0)
    assert(#replay.attacks == 0 and replay.hits == 0 and replay:Winner() == "draw")
    assert(not replay:CanTarget(blue, 2))
end)

print(string.format("%d duration tests passed", passed))
