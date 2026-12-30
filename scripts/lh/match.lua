-- The timeline is independent of render frames, animation events and engine combat.
-- An adapter mirrors state changes into the world. Coordinates here are lane-local.
local T = require("lh/tuning")
local Bot = require("lh/bot")
local Match = {}
Match.__index = Match

local function d2(a, b)
    return (a.x - b.x)^2 + (a.z - b.z)^2
end

local function emit(self, event, ...)
    local fn = self.view[event]
    if fn then fn(self.view, ...) end
end

function Match.new(view, mode, style, duration, otherStyle, assist)
    if duration == nil then duration = T.DURATION end
    assert(type(duration) == "number" and duration > 0 and duration % 1 == 0,
        "match duration must be a positive number of whole ticks")
    local self = setmetatable({
        view = view or {}, units = {}, attacks = {}, wave = 0,
        last = -1, ready = 0, hits = 0, denies = 0, misses = 0, bonus = 0,
        mode = mode or "solo", style = style or T.STYLES.melee, duration = duration,
    }, Match)
    otherStyle = otherStyle or self.style
    if mode == "pvp" then
        self.guest = { style = otherStyle, ready = 0, hits = 0, denies = 0, misses = 0, bonus = 0 }
    else
        self.bot = Bot.new(mode, otherStyle)
        if self.bot then self.bot.bonus = 0 end
    end
    self.assist = assist ~= false and self:Side(2) ~= nil
    if self.bot then emit(self, "SpawnBot", self.bot) end
    return self
end

-- Side one retains the original match fields for solo callers.
function Match:Side(team)
    if team == 1 then return self end
    if team == 2 then return self.guest or self.bot end
end

function Match:Points(team)
    local side = self:Side(team or 1)
    return side and T.Points(side.style, side.hits, side.denies) + side.bonus or 0
end

function Match:BonusTier(team)
    team = team or 1
    if not self.assist or (team == 2 and self.bot) then return 0 end
    local gap = self.frameGap or (self:Points(2) - self:Points(1))
    return T.BonusTier(team == 1 and gap or -gap)
end

function Match:Winner()
    -- Keep the existing result keys for HUD and session consumers.
    local other = self:Side(2)
    if not other then return "draw" end
    local score, rival = self:Points(1), self:Points(2)
    if score ~= rival then return score > rival and "player" or "bot" end
    if self.hits ~= other.hits then return self.hits > other.hits and "player" or "bot" end
    if self.denies ~= other.denies then return self.denies > other.denies and "player" or "bot" end
    return "draw"
end

-- Spawn the middle melee first. The slight stagger leaves distinct last-hit windows.
local formation = { {9.5, 0}, {10.4, -2.3}, {11.25, 2.3}, {12.25, 0} }
function Match:Wave()
    self.wave = self.wave + 1
    for i, pos in ipairs(formation) do
        local ranged = i == 4
        -- Alternate equal-tick initiative between waves.
        for side = 1, 2 do
            local team = self.wave % 2 == 1 and side or 3 - side
            local dir = team == 1 and 1 or -1
            local unit = {
                match = self, wave = self.wave, team = team, dir = dir, ranged = ranged,
                x = -dir * pos[1], z = pos[2], ready = 0,
                maxhp = ranged and T.RANGED_HP or T.MELEE_HP,
                range = ranged and T.RANGED_RANGE or T.MELEE_RANGE,
            }
            unit.hp = unit.maxhp
            self.units[#self.units+1] = unit
            emit(self, "Spawn", unit)
        end
    end
end

function Match:CanTarget(u, team)
    if team == nil then team = 1 end
    return self:Side(team) ~= nil and u ~= nil and u.match == self and not u.dead and u.hp > 0
        and (u.team ~= team or 2 * u.hp < u.maxhp)
end

function Match:Begin(u, tick, action, team)
    if team == nil then team = 1 end
    local side = self:Side(team)
    if not side or tick < side.ready or tick >= self.duration or side.pending or not self:CanTarget(u, team) then
        return nil
    end
    local a = {
        team = team, target = u, start = tick, due = tick + T.PLAYER_WINDUP,
        action = action, player = side ~= self.bot, bot = side == self.bot,
    }
    self.attacks[#self.attacks+1] = a
    side.pending = a
    return a
end

function Match:Cancel(a)
    local side = a and self:Side(a.team)
    if side and side.pending == a then
        a.cancelled = true
        side.pending = nil
    end
end

function Match:Damage(u, n, scored, scored2)
    if u.dead or u.match ~= self or n <= 0 then return end
    u.hp = math.max(0, u.hp - n)
    u.dead = u.hp == 0
    local total, bonus = 0, 0
    if u.dead then
        local team = scored and 1 or (scored2 and 2)
        local killer = self:Side(team)
        local enemy = self:Side(3 - u.team)
        if killer then
            local key = team == u.team and "deny" or "hit"
            bonus = T.BONUS[self:BonusTier(team)][key]
            total = killer.style[key] + bonus
            killer.bonus = killer.bonus + bonus
            if team == u.team then
                killer.denies = killer.denies + 1
            else
                killer.hits = killer.hits + 1
            end
        end
        if enemy and enemy ~= killer then enemy.misses = enemy.misses + 1 end
    end
    emit(self, "Health", u)
    if u.dead then emit(self, "Death", u, scored == true, scored2 == true, total, bonus) end
end

local function launch(self, a, x, z)
    a.flying, a.x, a.z = true, x, z
    emit(self, "Launch", a)
end

-- Both melee contact and projectile arrival use the gap on the impact tick.
local function heroImpact(self, a)
    local damage = T.Damage(self:BonusTier(a.team))
    self:Damage(a.target, damage, a.team == 1, a.team == 2)
end

-- Release consumes the swing. Once launched, the shot no longer depends on
-- a buffered action, the attacker's position or its next pending swing.
function Match:Commit(a)
    local side = a and self:Side(a.team)
    if not side or self.resolving ~= a or side.pending ~= a or not self:CanTarget(a.target, a.team) then
        return false
    end
    local x, z
    if side.style.speed then
        if a.bot then
            x, z = side.x, side.z
        elseif self.view.Origin then
            x, z = self.view:Origin(a.team)
        end
        if not x or not z or (x - a.target.x)^2 + (z - a.target.z)^2 > side.style.range^2 + .00001 then
            return false
        end
    end
    side.pending = nil
    side.ready = a.start + T.PLAYER_PERIOD
    if side.style.speed then
        launch(self, a, x, z)
    else
        heroImpact(self, a)
    end
    return true
end

local function shotStep(self, a)
    return (a.team and self:Side(a.team).style.speed or T.SHOT_SPEED) / T.FPS
end

local function reaches(self, a, tick)
    if a.cancelled or tick < a.due then return false end
    if not self:Side(a.team).style.speed then return true end
    return a.flying and d2(a, a.target) <= (shotStep(self, a) + .00001)^2
end

-- Different launches can land together. Only exchange the two heroes'
-- slots on that tick, leaving every creep in its existing queue position.
local function orderImpacts(self, tick)
    local attacks = self.attacks
    for i, a in ipairs(attacks) do
        if a.team and not a.target.dead and reaches(self, a, tick) then
            local first = (a.target.wave or self.wave) % 2 == 1 and 1 or 2
            if a.team ~= first then
                for j = i + 1, #attacks do
                    local b = attacks[j]
                    if b.team == first and b.target == a.target and reaches(self, b, tick) then
                        attacks[i], attacks[j] = b, a
                        break
                    end
                end
            end
        end
    end
end

local function advanceAttack(self, a, tick)
    local target, src = a.target, a.source
    if a.cancelled or target.dead or (src and src.dead and not a.flying) then
        return false
    end
    if tick < a.due then return true end
    if a.flying then
        local dist, step = math.sqrt(d2(a, target)), shotStep(self, a)
        if dist <= step + .00001 then
            if a.team then
                heroImpact(self, a)
            else
                self:Damage(target, T.RANGED_DAMAGE, false)
            end
            return false
        end
        a.x = a.x + (target.x - a.x) * step / dist
        a.z = a.z + (target.z - a.z) * step / dist
        emit(self, "Fly", a)
        return true
    elseif a.team then
        self.resolving = a
        if a.player then
            emit(self, "Strike", a)
        elseif d2(self.bot, target) <= self.bot.style.range^2 + .00001 then
            self:Commit(a)
        end
        self.resolving = nil
        return a.flying
    end
    src.windup = nil
    if d2(src, target) > src.range^2 + .00001 then return false end
    if not src.ranged then
        self:Damage(target, T.MELEE_DAMAGE, false)
        return false
    end
    launch(self, a, src.x, src.z)
    return true
end

local function resolve(self, tick)
    orderImpacts(self, tick)
    local i = 1
    while i <= #self.attacks do
        local a = self.attacks[i]
        if advanceAttack(self, a, tick) then
            i = i + 1
        else
            if a.flying then emit(self, "EndShot", a) end
            if a.source and a.source.windup == a then a.source.windup = nil end
            if a.team and self:Side(a.team).pending == a then
                self:Cancel(a)
                if a.player then emit(self, "Miss", a) end
            end
            table.remove(self.attacks, i)
        end
    end
end

local function updateBot(self, tick)
    local bot = self.bot
    if not bot or bot.pending then return end
    if tick % bot.interval == 0 then
        local u = bot:Choose(self.units, self.attacks, tick)
        if u and self:Begin(u, tick, nil, 2) then
            emit(self, "AttackBot", bot, u)
            return
        end
    end
    emit(self, bot:Move() and "MoveBot" or "IdleBot", bot)
end

local function destination(self, u, tick)
    if u.windup then return end
    local target, best = nil, 9 * 9
    for _, v in ipairs(self.units) do
        if not v.dead and v.team ~= u.team then
            local dist = d2(u, v)
            if dist < best then target, best = v, dist end
        end
    end
    if target and best <= u.range^2 + 0.00001 then
        if tick >= u.ready then
            local a = { source = u, target = target,
                due = tick + (u.ranged and T.RANGED_WINDUP or T.MELEE_WINDUP) }
            self.attacks[#self.attacks+1] = a
            u.windup = a
            u.ready = tick + (u.ranged and T.RANGED_PERIOD or T.MELEE_PERIOD)
            emit(self, "Attack", u, target)
        else
            emit(self, "Idle", u)
        end
        return
    end
    local dx, dz = u.dir, 0
    if target then
        local dist = math.sqrt(best)
        dx, dz = (target.x - u.x) / dist, (target.z - u.z) / dist
    end
    -- Separate advancing allies so they remain individually clickable.
    for _, v in ipairs(self.units) do
        if u ~= v and not v.dead and u.team == v.team then
            local dist = math.sqrt(d2(u, v))
            if dist > 0 and dist < T.ALLY_SPACING then
                local push = (T.ALLY_SPACING - dist) * 2.4 / dist
                dx, dz = dx + (u.x - v.x) * push, dz + (u.z - v.z) * push
            end
        end
    end
    local step = T.WALK_SPEED / T.FPS / math.max(1, math.sqrt(dx*dx + dz*dz))
    u.nextx, u.nextz = u.x + dx * step, math.max(-4, math.min(4, u.z + dz * step))
end

function Match:Step(tick)
    if tick < 0 or tick >= self.duration or tick <= self.last then return end
    self.last = tick
    -- Damage and awards on this tick share a score gap, regardless of queue order.
    if self.assist then self.frameGap = self:Points(2) - self:Points(1) end
    if tick % T.INTERVAL == 0 then self:Wave() end
    resolve(self, tick)
    -- Plan from a shared position snapshot so the first side does not move twice.
    for _, u in ipairs(self.units) do
        if not u.dead then destination(self, u, tick) end
    end
    for i = #self.units, 1, -1 do
        local u = self.units[i]
        if u.nextx then
            u.x, u.z = u.nextx, u.nextz
            u.nextx, u.nextz = nil, nil
            if u.x * u.dir >= T.ENDPOINT then
                u.dead = true
                emit(self, "Despawn", u)
            else
                emit(self, "Move", u)
            end
        end
        if u.dead then table.remove(self.units, i) end
    end
    updateBot(self, tick)
    self.frameGap = nil
end

return Match
