local Arena = require("lh/arena")
local Island = require("lh/island")
local S = require("lh/session")
local Match = require("lh/match")
local View = require("lh/laneview")
local T = require("lh/tuning")
local L = require("lh/i18n").Text

local function valid(p)
    return p and p:IsValid() and not p:HasTag("playerghost")
        and p.components.health and not p.components.health:IsDead()
end

local function say(p, text)
    if p and p:IsValid() and p.components.talker then p.components.talker:Say(text) end
end

local function hud(p)
    local c = p and p:IsValid() and p.player_classified
    return c and c._lh
end

local function remaining(deadline)
    return deadline and math.max(0, math.ceil((deadline - GetTick()) / T.FPS)) or 0
end

local function scoreboard(h, match, team, final, endedBy, elapsed)
    local own = match and match:Side(team)
    local other = match and match:Side(3 - team)
    h.wave:set(match and match.wave or 0)
    h.hits:set(own and own.hits or 0)
    h.denies:set(own and own.denies or 0)
    h.misses:set(own and own.misses or 0)
    h.points:set(own and match:Points(team) or 0)
    h.bonus:set(own and own.bonus or 0)
    h.tier:set(not final and own and match:BonusTier(team) or 0)
    h.other_hits:set(other and other.hits or 0)
    h.other_denies:set(other and other.denies or 0)
    h.other_misses:set(other and other.misses or 0)
    h.other_points:set(other and match:Points(3 - team) or 0)
    h.other_bonus:set(other and other.bonus or 0)
    h.other_tier:set(not final and other and match:BonusTier(3 - team) or 0)
    local winner = final and other and S.results[match:Winner()] or 0
    if team == 2 and (winner == 1 or winner == 2) then winner = 3 - winner end
    local reason = 0
    if endedBy then
        if match.mode == "pvp" then
            reason = endedBy == team and S.RESIGNED or S.OPPONENT_RESIGNED
            winner = endedBy == team and 2 or 1
        else
            reason = S.EARLY
        end
    end
    h.reason:set(reason)
    h.elapsed:set(elapsed)
    h.winner:set(winner)
end

local function hide(p)
    local h = hud(p)
    if h then
        h.team:set(0)
        h.mode:set(0)
        h.style:set(0)
        h.other_style:set(0)
        h.ai_follow:set(0)
        h.assist:set(0)
        h.confirm:set(0)
        h.minutes:set(0)
        scoreboard(h, nil, 1, false, nil, 0)
        h.opponent:set("")
        h.vote:set(0)
        h.phase:set(S.OFF)
    end
end

local exitEvents = { "player_despawn", "onremove", "death", "ms_becameghost" }

local Manager = Class(function(self, inst)
    self.inst = inst
    self.seats = {} -- indexed by lane side, exchanged as a pair on rematch
    self.offers = {} -- players who have seen the confirmation, still off the island
    self.phase, self.revision, self.serial = S.OFF, 0, 0
    self.step = function() self:Update() end
    self.gone = function(p)
        self.offers[p] = nil
        if self:IsParticipant(p) then self:Leave(p) end
    end
    inst:ListenForEvent("ms_playerleft", function(_, p) self.gone(p) end)
    inst:DoTaskInTime(0, function()
        Island.Ensure(inst, function(site, reason)
            self.site, self.error = site, reason
            if site then
                inst:PushEvent("lh_island_ready", site)
            else
                print(L("[Last Hit] Last Hit Island is unavailable.", "[补刀训练场] 训练岛不可用。"), reason)
            end
        end)
    end)
end)

function Manager:Team(p)
    for team, seat in ipairs(self.seats) do
        if seat.player == p then return team end
    end
end

function Manager:IsParticipant(p)
    return self:Team(p) ~= nil
end

-- Each off-island confirmation has its own lifetime. Declining and reopening
-- one must not invalidate a different guest's prompt or the host's controls.
function Manager:NextRevision()
    self.serial = self.serial % 65535 + 1
    return self.serial
end

function Manager:Changed()
    self.revision = self:NextRevision()
end

function Manager:Publish(endedBy)
    local left = remaining(self.deadline)
    local vote = self.vote
    local match = self.match
    local elapsed = match and math.floor(math.max(0, math.min(match.duration, GetTick() - self.start)) / T.FPS) or 0
    local nextwave = match and self.phase == S.PLAY and match.wave * T.INTERVAL
    for team, seat in ipairs(self.seats) do
        local h = hud(seat.player)
        if h then
            local rival = self.seats[3 - team]
            local otherStyle = rival and rival.style
            if self.phase == S.MENU or T.BOT_INTERVAL[self.mode] then
                otherStyle = self.aiStyle or seat.style
            end
            h.team:set(team)
            h.mode:set(S.modes[self.mode] or 0)
            h.style:set(seat.style.id)
            h.other_style:set(otherStyle and otherStyle.id or 0)
            h.ai_follow:set(self.aiStyle and 0 or 1)
            h.assist:set(self.assist and self.mode ~= "solo" and 1 or 0)
            h.confirm:set(seat.confirm and 1 or 0)
            h.minutes:set(self.minutes)
            h.revision:set(seat.confirm or self.revision)
            h.left:set(left)
            h.nextwave:set(nextwave and nextwave < match.duration and remaining(self.start + nextwave) or 0)
            local name = rival and rival.name or ""
            if h.opponent:value() ~= name then h.opponent:set(name) end
            h.vote:set(vote and (vote.by == team and S.REQUESTED or S.RECEIVED) or 0)
            h.vote_left:set(vote and remaining(vote.deadline) or 0)
            -- Keep the final snapshot after removing all simulation entities.
            if match or self.phase ~= S.RESULT then
                scoreboard(h, match, team, self.phase == S.RESULT, endedBy, elapsed)
            end
            h.phase:set(self.phase)
        end
    end
    for p in pairs(self.offers) do
        local h = hud(p)
        if h and valid(p) then
            h.left:set(left)
        else
            self.offers[p] = nil
            hide(p)
        end
    end
end

function Manager:CloseOffers()
    for p in pairs(self.offers) do hide(p) end
    self.offers = {}
end

function Manager:StopRound()
    for _, seat in ipairs(self.seats) do
        seat.confirm = nil
        local p = seat.player
        if p:IsValid() then
            p:RemoveTag("lh_playing")
            p:RemoveTag("lh_ranged")
            if p.components.locomotor then p.components.locomotor:Stop() end
            p:ClearBufferedAction()
            if p.sg and p.sg.currentstate.name == "lh_attack" then p.sg:GoToState("idle") end
        end
    end
    if self.match then
        self.match.view:Clear()
        self.match = nil
    end
    self.vote = nil
end

function Manager:Lobby(waiting)
    self:StopRound()
    self:CloseOffers()
    self:Changed()
    local host = self.seats[1]
    Arena.Reset(host.handle, host.player, 1)
    self.phase = waiting and S.WAIT or S.MENU
    self.mode = waiting and "pvp" or nil
    self.deadline = waiting and GetTick() + S.WAIT_SECONDS * T.FPS or nil
    self:Publish()
end

function Manager:Restart(mode, swap)
    self:StopRound()
    self:CloseOffers()
    self:Changed()
    local seats = self.seats
    if swap then seats[1], seats[2] = seats[2], seats[1] end
    for team, seat in ipairs(seats) do
        local p = seat.player
        if team == 2 then p:AddTag("lh_team2") else p:RemoveTag("lh_team2") end
        if seat.style == T.STYLES.ranged then p:AddTag("lh_ranged") end
        Arena.Reset(seat.handle, p, team)
    end
    self.mode, self.phase = mode, S.PREP
    self.start = GetTick() + T.PREP
    self.deadline = self.start
    local first = seats[1].style
    local second = seats[2] and seats[2].style or self.aiStyle or first
    local view = View.new(self.site, seats[1].player, mode, seats[2] and seats[2].player, first, second)
    self.match = Match.new(view, mode, first, T.Duration(self.minutes), second, self.assist)
    self:Publish()
end

-- Freeze the final snapshot before clearing entities, including any shots in flight.
function Manager:Finish(endedBy)
    self.phase, self.vote = S.RESULT, nil
    self.deadline = self.seats[2] and GetTick() + S.RESULT_SECONDS * T.FPS or nil
    for _, seat in ipairs(self.seats) do seat.confirm = nil end
    self:Changed()
    self:Publish(endedBy)
    self:StopRound()
end

-- Until both players confirm, every swing and the match clock keep running.
function Manager:RestartVote(team)
    if self.vote then
        if self.vote.by ~= team then self:Restart("pvp", true) end
    else
        local deadline = GetTick() + S.VOTE_SECONDS * T.FPS
        if self.phase == S.RESULT then deadline = self.deadline end
        self.vote = { by = team, deadline = deadline }
        self:Changed()
        self:Publish()
    end
    return true
end

function Manager:Leave(leaver, reason)
    local seats = self.seats
    if not seats[1] or self.closing then return end
    self.closing = true
    local forfeit = leaver and seats[2] and (self.phase == S.PLAY or self.phase == S.PREP)
    self.inst.components.updatelooper:RemovePostUpdateFn(self.step)
    self:StopRound()
    self:CloseOffers()
    self.seats = {}
    self.phase, self.mode, self.deadline = S.OFF, nil, nil
    self.minutes, self.aiStyle, self.assist = nil, nil, nil
    for _, seat in ipairs(seats) do
        local p = seat.player
        if p:IsValid() then
            for _, event in ipairs(exitEvents) do p:RemoveEventCallback(event, self.gone) end
            p:RemoveTag("lh_team2")
            p:RemoveTag("lh_training")
            hide(p)
        end
        Arena.Leave(seat.handle, p)
        if forfeit then
            say(p, p == leaver and L("You left early and forfeited the match.", "提前离场，本局判负。")
                or L("Your opponent left. You win!", "对手已离场，本局你获胜！"))
        elseif reason then
            say(p, reason)
        end
    end
    self.closing = nil
end

function Manager:Enter(p)
    if not valid(p) then return false end
    if not self.site then
        say(p, self.error or L("Last Hit Island is loading. Try again soon.", "训练岛正在准备，请稍后再试。"))
        return false
    end
    local host = self.seats[1]
    local handle, reason = Arena.Enter(p, self.site, host and host.player)
    if not handle then
        say(p, reason or L("Last Hit Island is unavailable right now.", "训练岛暂时无法进入。"))
        return false
    end
    local offer = self.offers[p]
    self.offers[p] = nil
    self.seats[#self.seats + 1] = {
        player = p, handle = handle, name = p:GetDisplayName() or L("Player", "玩家"),
        style = offer and offer.style or host and host.style or T.STYLES.melee,
    }
    for _, event in ipairs(exitEvents) do p:ListenForEvent(event, self.gone) end
    p:AddTag("lh_training")
    if host then
        Arena.SetDuel(host.handle, host.player, true)
        Arena.SetDuel(handle, p, true)
        self:Restart("pvp")
    else
        if not self.inst.components.updatelooper then self.inst:AddComponent("updatelooper") end
        self.inst.components.updatelooper:AddPostUpdateFn(self.step)
        self:Changed()
        self.phase = S.MENU
        self.assist = true
        self.minutes = T.DEFAULT_MINUTES
        self:Publish()
    end
    return true
end

function Manager:Command(p, action, revision, minutes)
    if self.closing or not p or not p:IsValid() then return false end
    local now = GetTick()
    -- Enforce timeouts even if a command arrives before this tick's update.
    if (self.deadline and now >= self.deadline) or (self.vote and now >= self.vote.deadline) then
        self:Update()
    end
    local team = self:Team(p)
    local seat, offer = self.seats[team], self.offers[p]
    local expected = offer and offer.revision or seat and seat.confirm or self.revision
    if revision and tonumber(revision) ~= expected then return false end
    local entering = not action or action == ""
    if not team then
        if self.offers[p] and (action == "decline" or action == "exit") then
            self.offers[p] = nil
            hide(p)
            return true
        end
        if action == "exit" and Arena.ExitStranded(p, self.site) then return true end
        if self.phase == S.WAIT and valid(p) then
            if action == "join" then
                -- Text /lh join is itself an explicit confirmation.
                if revision and not self.offers[p] then return false end
                return self:Enter(p)
            end
            if (entering or (offer and T.STYLES[action])) and hud(p) then
                local host = self.seats[1]
                offer = offer or { revision = self:NextRevision(), style = host.style }
                offer.style = T.STYLES[action] or offer.style
                self.offers[p] = offer
                local h = hud(p)
                h.revision:set(offer.revision)
                h.style:set(offer.style.id)
                h.other_style:set(host.style.id)
                h.assist:set(self.assist and 1 or 0)
                h.minutes:set(self.minutes)
                h.opponent:set(host.name)
                h.left:set(remaining(self.deadline))
                h.phase:set(S.OFFER)
                return true
            end
        end
        if self.phase == S.OFF and entering then return self:Enter(p) end
        say(p, self.phase == S.OFF and L("Type /lh to visit Last Hit Island first.", "请先输入 /lh 前往训练岛。")
            or L("Last Hit Island is occupied. Try again later.", "训练岛已有玩家，请稍后再试。"))
        return false
    end
    if action == "exit" or not valid(p) then
        self:Leave(p)
        return true
    end
    -- Confirmations are private. Opening one must not cancel the other
    -- participant's vote or change their button revision.
    if action == "end" or action == "end_confirm" or action == "end_cancel" then
        if self.phase ~= S.PREP and self.phase ~= S.PLAY then return false end
        if action == "end" then
            seat.confirm = seat.confirm or self:NextRevision()
        elseif not seat.confirm then
            return false
        elseif action == "end_confirm" then
            self:Finish(team)
            return true
        else
            seat.confirm = nil
        end
        self:Publish()
        return true
    end
    if seat.confirm then return false end
    if action == "time" or action == "shorter" or action == "longer" then
        if self.phase ~= S.MENU then
            say(p, L("Match duration is locked. Change it in the mode menu.", "本局时长已锁定，请在模式菜单中设置。"))
            return false
        end
        -- Apply each step to the server's latest selection, even when the
        -- client has several clicks in flight on the same menu revision.
        if action == "shorter" then
            minutes = math.max(T.MIN_MINUTES, self.minutes - 1)
        elseif action == "longer" then
            minutes = math.min(T.MAX_MINUTES, self.minutes + 1)
        elseif type(minutes) == "string" then
            minutes = minutes:match("^%d+$") and tonumber(minutes)
        end
        if type(minutes) ~= "number" or minutes % 1 ~= 0
            or minutes < T.MIN_MINUTES or minutes > T.MAX_MINUTES then
            say(p, L("Enter a whole number from 1 to 60 minutes. Try /lh time 5.", "请输入 1～60 的整数分钟数，例如 /lh time 5。"))
            return false
        end
        self.minutes = minutes
        self:Publish()
        return true
    end
    if T.STYLES[action] or action == "ai_melee" or action == "ai_ranged" or action == "ai_follow"
        or action == "assist_on" or action == "assist_off" then
        if self.phase ~= S.MENU then
            say(p, L("Match settings are locked. Change them in the mode menu.", "对局设置已锁定，请在模式菜单中选择。"))
            return false
        end
        -- Keep the same menu revision so a following Start click can be
        -- accepted without waiting a network round trip for the selection.
        if T.STYLES[action] then
            seat.style = T.STYLES[action]
        elseif action == "assist_on" or action == "assist_off" then
            self.assist = action == "assist_on"
        else
            self.aiStyle = T.STYLES[action:sub(4)] -- nil for "ai_follow"
        end
        self:Publish()
        return true
    end
    if self.seats[2] then
        if action == "restart" then return self:RestartVote(team) end
        if action == "decline" and self.vote then
            self.vote = nil
            self:Changed()
            self:Publish()
            return true
        end
        say(p, L("Type /lh restart to request a side swap and rematch, or /lh exit to return.",
            "/lh restart 申请换边重开，/lh exit 返回。"))
        return false
    end
    if action == "menu" then
        self:Lobby(false)
    elseif self.phase == S.WAIT then
        say(p, L("Waiting for an opponent. Type /lh menu to cancel.", "等待对手中，/lh menu 取消等待。"))
        return false
    elseif action == "pvp" then
        self:Lobby(true)
    elseif S.modes[action] or (action == "restart" and self.mode) then
        self:Restart(action == "restart" and self.mode or action)
    else
        say(p, self.mode and L("Type /lh menu to change modes, /lh restart to restart, or /lh exit to return.",
            "/lh menu 选模式，/lh restart 重开，/lh exit 返回。")
            or L("Choose a training mode or type /lh exit to return.", "请选择训练模式，或输入 /lh exit 返回。"))
        return false
    end
    return true
end

function Manager:Update()
    local now = GetTick()
    for _, seat in ipairs(self.seats) do
        if not valid(seat.player) then return self:Leave(seat.player) end
        if not Arena.Update(seat.handle, seat.player) then
            return self:Leave(nil, L("The arena is unavailable. Match canceled.", "训练场状态异常，已取消本局。"))
        end
    end
    if self.vote and now >= self.vote.deadline then
        self.vote = nil
        self:Changed()
    end
    if self.phase == S.WAIT and now >= self.deadline then return self:Lobby(false) end
    if self.phase == S.RESULT and self.deadline and now >= self.deadline then return self:Leave() end
    local m = self.match
    if not m then
        if self.deadline then self:Publish() end
        return
    end
    local tick = now - self.start
    if tick < 0 then return self:Publish() end
    if m.last < 0 then
        self.phase = S.PLAY
        self.deadline = self.start + m.duration
        for _, seat in ipairs(self.seats) do seat.player:AddTag("lh_playing") end
    end
    for i = m.last + 1, math.min(tick, m.duration - 1) do m:Step(i) end
    if tick >= m.duration then return self:Finish() end
    self:Publish()
end

function Manager:CanAttack(p, target)
    local m, team = self.match, self:Team(p)
    if not (m and team and valid(p) and p:HasTag("lh_playing")
        and target and target:IsValid() and m:CanTarget(target._lh_unit, team)) then return false end
    local side = m:Side(team)
    local tick = GetTick() - self.start
    return tick >= side.ready and tick < m.duration and (not side.pending or side.pending.target == target._lh_unit)
end

function Manager:BeginAttack(p, target, action)
    local team = self:Team(p)
    if self:CanAttack(p, target) and self.match.view:InRange(target, team) then
        return self.match:Begin(target._lh_unit, GetTick() - self.start, action, team)
    end
end

function Manager:CancelAttack(p, token)
    if self.match and token and self:Team(p) == token.team then self.match:Cancel(token) end
end

function Manager:Hit(p, target, action)
    local m, team = self.match, self:Team(p)
    if not self:CanAttack(p, target) or not m.resolving or m.resolving.team ~= team
        or m.resolving.action ~= action or not m.view:InRange(target, team) then return false end
    return m:Commit(m.resolving)
end

return Manager
