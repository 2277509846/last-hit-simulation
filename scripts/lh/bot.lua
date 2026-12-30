local T = require("lh/tuning")
local Bot = {}
Bot.__index = Bot

local STEP = T.BOT_SPEED / T.FPS
local function distance(a, b)
    return math.sqrt((a.x - b.x)^2 + (a.z - b.z)^2)
end

function Bot.new(mode, style)
    if not T.BOT_INTERVAL[mode] then return end
    return setmetatable({
        mode = mode, interval = T.BOT_INTERVAL[mode], style = style or T.STYLES.melee,
        x = 3, z = -3, ready = 0, hits = 0, denies = 0, misses = 0,
    }, Bot)
end

-- Only creep actions have a source. A hero's pending target, action and
-- release time never participate in the estimate.
local function forecast(mode, attacks, unit, tick, horizon)
    local hp, later = unit.hp, unit.hp
    if mode == "easy" then return hp, later end
    for _, a in ipairs(attacks) do
        local src = a.source
        if src and a.target == unit and not a.cancelled then
            local eta
            if a.flying then
                eta = distance(a, unit) * T.FPS / T.SHOT_SPEED
            elseif mode == "hard" and not src.dead and distance(src, unit) <= src.range + .00001 then
                eta = a.due - tick
                if src.ranged then
                    eta = eta + distance(src, unit) * T.FPS / T.SHOT_SPEED
                end
            end
            if eta then
                local damage = src.ranged and T.RANGED_DAMAGE or T.MELEE_DAMAGE
                later = later - damage
                if eta <= horizon + .00001 then hp = hp - damage end
            end
        end
    end
    return hp, later
end

-- Pick a reachable last hit before a deny. Keep walking toward an upcoming
-- opportunity between decisions, but never swing between decision ticks.
function Bot:Choose(units, attacks, tick)
    -- Beginners wait an extra melee hit for certainty. This changes when
    -- they choose to swing, never the damage or the deny threshold.
    local threshold = T.PLAYER_DAMAGE - (self.mode == "easy" and T.MELEE_DAMAGE or 0)
    local best, rank, nearest
    local range, speed = self.style.range, self.style.speed
    for _, u in ipairs(units) do
        if not u.dead and (u.team == 1 or 2 * u.hp < u.maxhp) then
            local d = distance(self, u)
            local horizon = T.PLAYER_WINDUP
            if speed and self.mode ~= "easy" then
                -- Shots start moving one tick after release. Outside range,
                -- estimate the flight from the first legal firing position.
                local flight = math.ceil(math.min(d, range) * T.FPS / speed - .00001)
                horizon = horizon + math.max(1, flight)
            end
            if self.mode == "hard" then
                local travel = math.ceil((d - range) / STEP)
                horizon = horizon + math.max(0, travel, self.ready - tick)
            end
            local hp, later = forecast(self.mode, attacks, u, tick, horizon)
            local priority
            if hp > 0 and hp <= threshold then
                local now = tick >= self.ready and d <= range + .000001
                priority = now and 0 or 2
            elseif hp > 0 and later <= T.PLAYER_DAMAGE then
                priority = 4
            end
            if priority then
                priority = priority + (u.team == 1 and 0 or 1)
                if not rank or priority < rank or priority == rank and d < nearest then
                    best, rank, nearest = u, priority, d
                end
            end
        end
    end
    self.target = best
    if rank and rank < 2 then return best end
end

function Bot:Move()
    local target = self.target
    local x, z, stop = 1, -1, 0
    if target and not target.dead then
        x, z, stop = target.x, target.z, self.style.range - .7
    elseif self.mode == "easy" then
        x, z = 3, -3
    end
    local dx, dz = x - self.x, z - self.z
    local dist = math.sqrt(dx * dx + dz * dz)
    if dist <= stop + .000001 then return false end
    local scale = math.min(STEP, dist - stop) / dist
    self.x, self.z = self.x + dx * scale, self.z + dz * scale
    return true
end

return Bot
