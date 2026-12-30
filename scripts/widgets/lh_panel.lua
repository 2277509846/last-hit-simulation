local Widget = require("widgets/widget")
local Image = require("widgets/image")
local Text = require("widgets/text")
local ImageButton = require("widgets/imagebutton")
local Commands = require("usercommands")
local T = require("lh/tuning")
local S = require("lh/session")
local P = require("lh/panelstrings")

local INK = { .035, .052, .068, .96 }
local GOLD = { 1, .84, .46, 1 }
local BLUE = { .36, .91, 1, 1 }
local RED = { 1, .55, .38, 1 }
local WHITE = { .96, .95, .88, 1 }
local MUTED = { .70, .76, .76, 1 }
local LINE = { .52, .55, .52, .44 }
local TEAL = { .13, .37, .41, 1 }
local SLATE = { .14, .19, .22, 1 }
local BRASS = { .45, .29, .12, 1 }
local RUST = { .50, .19, .12, 1 }

local function rect(parent, x, y, w, h, color)
    local img = parent:AddChild(Image("images/global.xml", "square.tex"))
    img:SetTint(unpack(color))
    img:SetSize(w, h)
    img:SetPosition(x, y)
    img:SetClickable(false)
    return img
end

local function text(parent, x, y, size, s, color)
    local label = parent:AddChild(Text(DEFAULTFONT, size, s, color))
    label:SetPosition(x, y)
    label:SetClickable(false)
    return label
end

local function button(parent, x, y, width, label, tint, fn, height, size)
    local btn = parent:AddChild(ImageButton("images/global.xml", "square.tex"))
    btn:ForceImageSize(width, height or 38)
    btn:SetImageNormalColour(tint)
    btn:SetImageFocusColour(.55, .43, .23, 1)
    btn:SetImageDisabledColour(.09, .12, .14, 1)
    btn.scale_on_focus = false
    btn:SetPosition(x, y)
    btn:SetFont(DEFAULTFONT)
    btn:SetTextSize(size or 21)
    btn:SetTextColour(WHITE)
    btn:SetTextFocusColour(GOLD)
    btn:SetTextDisabledColour(.45, .50, .52, 1)
    btn:SetText(label)
    btn:SetOnClick(fn)
    return btn
end

local function send(self, action, minutes)
    -- DST stops serializing optional arguments at the first nil. Keep the
    -- revision on all buttons, including those that do not set minutes.
    Commands.RunUserCommand("lh", {
        action = action, minutes = tostring(minutes or 0), revision = tostring(self.revision),
    }, self.owner, false)
end

local function awards(style)
    return string.format(P.awards, style.hit, style.deny)
end

local function durationtext(minutes)
    return string.format(P.minutes, minutes) .. "   ·   " .. P.Waves(T.Waves(minutes))
end

local function highlight(btn, selected)
    btn:SetImageNormalColour(selected and BRASS or SLATE)
    btn:SetTextColour(selected and GOLD or WHITE)
end

-- Timer and score changes should preserve the focus of a visible button.
local function visible(widget, show)
    if widget.shown == show then return end
    if show then widget:Show() else widget:Hide() end
end

local BONUS_RULES = string.format(P.thresholds,
    T.Damage(1), T.Damage(2), T.BONUS[1].hit, T.BONUS[2].hit, T.BONUS[1].deny, T.BONUS[2].deny)

local function stripes(panel, width)
    rect(panel, -width / 4, -2, width / 2, 3, BLUE)
    rect(panel, width / 4, -2, width / 2, 3, RED)
end

local function stylebuttons(self, parent, y, offset)
    local buttons = {}
    for i, key in ipairs({ "melee", "ranged" }) do
        local action = key
        buttons[key] = button(parent, offset + (2 * i - 3) * 112, y, 216, T.STYLES[key].name,
            SLATE, function() send(self, action) end, 34)
    end
    return buttons
end

local function markstyle(buttons, style)
    for key, btn in pairs(buttons) do highlight(btn, T.STYLES[key] == style) end
end

-- Difficulty stays local until the player presses Start. The server sends
-- both actual attack styles, including when AI follows the player's choice.
local function showai(self)
    local style = self.aiStyle
    self.aiHint:SetString("AI " .. style.name .. "   ·   " .. awards(style) .. "   ·   " .. P.hints[self.difficulty])
    for key, btn in pairs(self.levels) do highlight(btn, self.difficulty == key) end
end

local function buildmenu(self)
    local menu = self:AddChild(Widget("LastHitMenu"))
    self.menu = menu
    menu:SetPosition(0, -12)
    rect(menu, 0, -242, 600, 484, INK)
    stripes(menu, 600)
    text(menu, 0, -28, 31, P.title, GOLD)
    text(menu, -222, -66, 21, P.your_style, BLUE)
    self.styles = stylebuttons(self, menu, -66, 52)
    self.attributes = text(menu, 0, -103, 20, "", WHITE)
    self.timing = text(menu, 0, -126, 18, "", MUTED)
    rect(menu, 0, -145, 544, 1, LINE)
    self.shorter = button(menu, -245, -170, 54, "-", SLATE, function() send(self, "shorter") end, 32, 26)
    self.longer = button(menu, 245, -170, 54, "+", SLATE, function() send(self, "longer") end, 32, 26)
    self.duration = text(menu, 0, -170, 22, "", GOLD)
    self.presets = {}
    for i, value in ipairs({ 1, 3, 5, 10, 15 }) do
        local minutes = value
        self.presets[minutes] = button(menu, (i - 3) * 110, -209, 104, string.format(P.minutes, minutes),
            SLATE, function() send(self, "time", minutes) end, 32, 18)
    end
    self.assist = button(menu, -193, -252, 158, "", SLATE, function()
        send(self, self.assisted and "assist_off" or "assist_on")
    end, 36, 20)
    text(menu, 83, -242, 17, P.eligibility, MUTED)
    text(menu, 83, -263, 16, BONUS_RULES, GOLD)
    button(menu, -138, -299, 268, P.solo, TEAL, function() send(self, "solo") end)
    button(menu, 138, -299, 268, P.pvp, RUST, function() send(self, "pvp") end)
    rect(menu, 0, -330, 544, 1, LINE)
    text(menu, -222, -355, 20, P.ai_style, RED)
    text(menu, -222, -393, 20, P.difficulty, RED)
    self.aiStyles, self.levels, self.difficulty = {}, {}, "normal"
    for i, key in ipairs({ "follow", "melee", "ranged" }) do
        local action = "ai_" .. key
        self.aiStyles[key] = button(menu, (i - 2) * 150 + 52, -355, 140,
            key == "follow" and P.follow or T.STYLES[key].name, SLATE, function() send(self, action) end, 32, 19)
    end
    for i, key in ipairs({ "easy", "normal", "hard" }) do
        local mode = key
        self.levels[key] = button(menu, (i - 2) * 150 + 52, -393, 140, S.labels[S.modes[key]],
            SLATE, function()
                self.difficulty = mode
                showai(self)
            end, 32, 19)
    end
    self.aiHint = text(menu, 0, -426, 18, "", MUTED)
    self.startAI = button(menu, -138, -459, 268, P.start_ai, BRASS,
        function() send(self, self.difficulty) end, 34)
    button(menu, 138, -459, 268, P.exit, SLATE, function() send(self, "exit") end, 34)
end

local function showsettings(self, data, style, minutes)
    self.duration:SetString(string.format(P.round, durationtext(minutes)))
    if minutes <= T.MIN_MINUTES then self.shorter:Disable() else self.shorter:Enable() end
    if minutes >= T.MAX_MINUTES then self.longer:Disable() else self.longer:Enable() end
    for value, btn in pairs(self.presets) do highlight(btn, minutes == value) end
    markstyle(self.styles, style)
    self.attributes:SetString(string.format(P.stats, style.range, T.PLAYER_DAMAGE, awards(style)))
    self.timing:SetString(style.speed
        and string.format(P.ranged, style.range / style.speed)
        or P.melee)
    self.assist:SetText(self.assisted and P.assist_on or P.assist_off)
    highlight(self.assist, self.assisted)
    local follow = data.ai_follow:value() == 1
    self.aiStyle = T.Style(data.other_style:value())
    for key, btn in pairs(self.aiStyles) do
        highlight(btn, follow and key == "follow" or not follow and self.aiStyle == T.STYLES[key])
    end
    showai(self)
end

local function buildlobby(self)
    local panel = self:AddChild(Widget("LastHitLobby"))
    self.lobby = panel
    panel:SetPosition(0, -72)
    rect(panel, 0, -186, 544, 372, INK)
    stripes(panel, 544)
    self.title = text(panel, 0, -31, 29, "", GOLD)
    self.invite = text(panel, 0, -66, 21, "", WHITE)
    self.rules = text(panel, 0, -98, 20, "", GOLD)
    self.stakes = text(panel, 0, -130, 20, "", BLUE)
    self.otherStakes = text(panel, 0, -157, 20, "", RED)
    self.offerStyles = stylebuttons(self, panel, -201, 0)
    self.waitHint = text(panel, 0, -201, 19, P.wait_hint, MUTED)
    text(panel, 0, -239, 18, P.rules, MUTED)
    self.bonusRules = text(panel, 0, -264, 18, BONUS_RULES, GOLD)
    self.timeout = text(panel, 0, -292, 18, "", MUTED)
    self.yes = button(panel, -112, -336, 216, "", TEAL, function()
        send(self, self.offered and "join" or "menu")
    end)
    self.no = button(panel, 112, -336, 216, "", SLATE, function()
        send(self, self.offered and "decline" or "exit")
    end)
end

local function showlobby(self, data, style, minutes, offer)
    self.offered = offer
    self.title:SetString(offer and P.choose or P.waiting)
    self.invite:SetTruncatedString(offer and string.format(P.opponent, data.opponent:value()) or P.invite, 492, nil, true)
    self.rules:SetString(durationtext(minutes) .. "   ·   " .. (self.assisted and P.assist_enabled or P.assist_disabled))
    visible(self.bonusRules, self.assisted)
    self.stakes:SetString(string.format(P.yours, style.name) .. "   ·   " .. awards(style))
    local other = data.other_style:value()
    local rival = T.Style(other)
    self.otherStakes:SetString(other == 0 and P.pending
        or (string.format(P.theirs, rival.name) .. "   ·   " .. awards(rival)))
    visible(self.waitHint, not offer)
    for _, btn in pairs(self.offerStyles) do visible(btn, offer) end
    if offer then markstyle(self.offerStyles, style) end
    self.timeout:SetString(string.format(P.timeout, data.left:value()))
    self.yes:SetText(offer and P.join or P.cancel_wait)
    self.no:SetText(offer and P.decline or P.exit)
end

local BOARD = 640
local columns = { -249, -151, -89, -35, 29, 94, 175, 267 }
local function row(parent, y, label, colour)
    local r = parent:AddChild(Widget("LastHitRow"))
    r:SetPosition(0, y)
    r.name = text(r, columns[1], 0, 20, label, colour)
    r.style = text(r, columns[2], 0, 18, "", colour)
    r.values = {}
    for i = 1, #columns - 2 do
        r.values[i] = text(r, columns[i + 2], 0, 21, "", i == 6 and GOLD or WHITE)
    end
    return r
end

local function setrow(r, name, style, hits, denies, misses, bonus, points)
    r.name:SetTruncatedString(name, 122, nil, true)
    r.style:SetString(style.name)
    local rate = hits + misses > 0 and string.format("%.1f%%", hits * 100 / (hits + misses)) or "--"
    for i, value in ipairs({ hits, denies, misses, rate, bonus and ("+" .. bonus) or "--", points }) do
        r.values[i]:SetString(tostring(value))
    end
end

-- Only one of guide, vote, end confirmation and result actions occupies this
-- strip. It moves with the bottom of the single- or double-row score table.
local function buildactions(self, tray)
    local function strip(name, height)
        local panel = tray:AddChild(Widget(name))
        rect(panel, 0, -height / 2, BOARD, height, INK)
        return panel
    end
    self.guide = strip("LastHitGuide", 38)
    text(self.guide, 0, -18, 18, P.guide, GOLD)
    self.result = strip("LastHitResult", 58)
    for i, title in ipairs({ P.again, P.menu, P.exit }) do
        local action = ({ "restart", "menu", "exit" })[i]
        button(self.result, (i - 2) * 196, -29, 184, title, i == 1 and TEAL or SLATE,
            function() send(self, action) end)
    end

    self.proposal = strip("LastHitVote", 58)
    self.prompt = text(self.proposal, -149, -29, 19, "", GOLD)
    self.accept = button(self.proposal, 85, -29, 140, "", TEAL, function() send(self, "restart") end)
    self.reject = button(self.proposal, 235, -29, 140, "", SLATE, function()
        send(self, self.hasvote and "decline" or "exit")
    end)
    self.confirmation = strip("LastHitEnd", 58)
    self.warning = text(self.confirmation, -149, -29, 19, "", GOLD)
    self.endConfirm = button(self.confirmation, 85, -29, 140, "", RUST, function() send(self, "end_confirm") end)
    self.endCancel = button(self.confirmation, 235, -29, 140, P.keep_playing, TEAL, function() send(self, "end_cancel") end)
end

local Panel = Class(Widget, function(self, owner)
    Widget._ctor(self, "LastHitPanel")
    self:SetPosition(0, -12)
    self.owner = owner
    buildmenu(self)
    buildlobby(self)
    local board = self:AddChild(Widget("LastHitBoard"))
    self.board = board
    rect(board, 0, -51, BOARD, 102, INK)
    stripes(board, BOARD)
    self.wave = text(board, -209, -22, 18, "", MUTED)
    self.clock = text(board, 0, -21, 28, "", GOLD)
    self.next = text(board, 209, -22, 18, "", MUTED)
    rect(board, 0, -41, 608, 1, LINE)
    for i, label in ipairs(P.headers) do
        text(board, columns[i], -57, 17, label, i == 8 and GOLD or MUTED)
    end
    self.player = row(board, -85, P.player, BLUE)
    self.duel = board:AddChild(Widget("LastHitDuel"))
    rect(self.duel, 0, -117, BOARD, 30, INK)
    self.other = row(self.duel, -116, "", RED)

    self.footer = board:AddChild(Widget("LastHitFooter"))
    rect(self.footer, 0, -19, BOARD, 38, INK)
    rect(self.footer, 0, 0, 608, 1, LINE)
    self.soloFooter = self.footer:AddChild(Widget("LastHitSoloFooter"))
    self.soloRules = text(self.soloFooter, -110, -19, 19, "", MUTED)
    self.lead = text(self.footer, -230, -19, 17, "", MUTED)
    self.bonusInfo = text(self.footer, -35, -19, 16, "", GOLD)
    self.summary = text(self.footer, 0, -19, 18, "", WHITE)
    self.restart = button(self.footer, 139, -19, 112, P.restart, SLATE,
        function() send(self, "restart") end, 28, 16)
    self.finish = button(self.footer, 257, -19, 108, P.finish, RUST,
        function() send(self, "end") end, 28, 18)
    self.tray = board:AddChild(Widget("LastHitActions"))
    buildactions(self, self.tray)
    self:Hide()
end)

local function showlead(label, diff, hitDiff, denyDiff)
    local unit = P.units.points
    if diff == 0 then diff, unit = hitDiff, P.units.hits end
    if diff == 0 then diff, unit = denyDiff, P.units.denies end
    if diff == 0 then
        label:SetString(P.tied)
        label:SetColour(MUTED)
    else
        local count = math.abs(diff)
        label:SetString(string.format(diff > 0 and P.ahead or P.behind, count, unit[count == 1 and 1 or 2]))
        label:SetColour(diff > 0 and BLUE or RED)
    end
end

local function showvote(self, data, result, vote)
    visible(self.accept, vote ~= S.REQUESTED)
    if vote == S.REQUESTED then
        self.prompt:SetString(string.format(P.awaiting_vote, data.vote_left:value()))
        self.reject:SetText(P.withdraw)
    elseif vote == S.RECEIVED then
        self.prompt:SetString(string.format(result and P.vote_rematch or P.vote_restart, data.vote_left:value()))
        self.accept:SetText(result and P.accept_rematch or P.accept_restart)
        self.reject:SetText(P.reject)
    else
        self.prompt:SetString(P.swap)
        self.accept:SetText(P.rematch)
        self.reject:SetText(P.exit)
    end
end

local function showactions(self, data, phase, pvp)
    local result = phase == S.RESULT
    local vote = pvp and data.vote:value() or 0
    self.hasvote = vote ~= 0
    local confirm = not result and data.confirm:value() == 1
    local proposal = pvp and not confirm and (result or self.hasvote)
    visible(self.restart, not result and not confirm and not self.hasvote)
    visible(self.finish, not result and not confirm)
    visible(self.guide, phase == S.PREP and not confirm and not proposal)
    visible(self.result, result and not pvp)
    visible(self.proposal, proposal)
    visible(self.confirmation, confirm)
    if confirm then
        self.warning:SetString(pvp and P.warn_forfeit or P.warn_end)
        self.endConfirm:SetText(pvp and P.confirm_forfeit or P.confirm_end)
    elseif proposal then
        showvote(self, data, result, vote)
    end
end

local function showbonus(self, data, pvp)
    local own = data.tier:value()
    local other = pvp and data.other_tier:value() or 0
    if not self.assisted then
        self.bonusInfo:SetString(P.assist_disabled)
    elseif own == 0 and other == 0 then
        self.bonusInfo:SetString(P.assist_enabled)
    else
        local tier = own > 0 and own or other
        local b = T.BONUS[tier]
        self.bonusInfo:SetString(string.format(P.boost,
            own > 0 and P.you or P.rival, T.Damage(tier), b.hit, b.deny))
    end
end

local function mmss(seconds)
    return string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
end

function Panel:Refresh(data)
    local phase = data.phase:value()
    visible(self, phase ~= S.OFF)
    if phase == S.OFF then return end
    self.revision = data.revision:value()
    self.assisted = data.assist:value() == 1
    local style = T.Style(data.style:value())
    local minutes = data.minutes:value()
    if minutes == 0 then minutes = T.DEFAULT_MINUTES end
    local lobby = phase == S.WAIT or phase == S.OFFER
    visible(self.menu, phase == S.MENU)
    visible(self.lobby, lobby)
    visible(self.board, phase ~= S.MENU and not lobby)
    if phase == S.MENU then return showsettings(self, data, style, minutes) end
    if lobby then return showlobby(self, data, style, minutes, phase == S.OFFER) end

    local mode = data.mode:value()
    local pvp = mode == S.modes.pvp
    local duel = mode > S.modes.solo
    local result = phase == S.RESULT
    local time, wave, nextwave = data.left:value(), data.wave:value(), data.nextwave:value()
    local hits, denies, points = data.hits:value(), data.denies:value(), data.points:value()
    setrow(self.player, pvp and self.owner:GetDisplayName() or P.player, style, hits, denies,
        data.misses:value(), duel and self.assisted and data.bonus:value(), points)
    if duel then
        local bh, bd, bp = data.other_hits:value(), data.other_denies:value(), data.other_points:value()
        local name = pvp and data.opponent:value() or ("AI · " .. (S.labels[mode] or ""))
        setrow(self.other, name, T.Style(data.other_style:value()), bh, bd, data.other_misses:value(),
            pvp and self.assisted and data.other_bonus:value(), bp)
        showlead(self.lead, points - bp, hits - bh, denies - bd)
    end
    visible(self.duel, duel)
    visible(self.lead, duel)
    visible(self.soloFooter, not duel and not result)
    visible(self.bonusInfo, duel and not result)
    visible(self.summary, result)
    if duel and not result then showbonus(self, data, pvp) end
    if self.boardMode ~= mode then
        self.boardMode = mode
        self.footer:SetPosition(0, duel and -132 or -102)
        self.tray:SetPosition(0, duel and -170 or -140)
        self.summary:SetPosition(duel and 76 or 0, -19)
        self.restart:SetText(pvp and P.request or P.restart)
        self.finish:SetText(pvp and P.forfeit or P.finish)
    end
    if not duel then self.soloRules:SetString(durationtext(minutes)) end
    if phase == S.PREP then
        self.wave:SetString(style.name .. " · " .. (pvp and P.pvp_label or duel and P.ai_label or P.solo_label))
        self.clock:SetString(string.format(P.ready, time))
        self.next:SetString(awards(style))
    elseif phase == S.PLAY then
        self.wave:SetString(string.format(P.wave, style.name, wave, T.Waves(minutes)))
        self.clock:SetString(mmss(time))
        self.next:SetString(nextwave > 0 and string.format(P.next_wave, nextwave) or P.last_wave)
    else
        self.wave:SetString(style.name .. " · " .. P.Waves(wave))
        self.clock:SetString(P.outcomes[data.winner:value()] or P.complete)
        self.next:SetString(pvp and string.format(P.returning, time) or string.format(P.score, points))
        local reason = P.reasons[data.reason:value()] or P.reasons[0]
        self.summary:SetString(string.format(P.summary, reason, mmss(data.elapsed:value())))
    end
    showactions(self, data, phase, pvp)
end

return Panel
