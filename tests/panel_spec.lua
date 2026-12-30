-- Run from the project root with Lua 5.1. Exercise the real panel without DST.
package.path = "./scripts/?.lua;" .. package.path
local i18n = require("lh/i18n")
local S, T
local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print("OK  " .. name)
end

local function class(base, init)
    local cls = { _ctor = init }
    cls.__index = cls
    return setmetatable(cls, { __index = base, __call = function(_, ...)
        local obj = setmetatable({}, cls)
        init(obj, ...)
        return obj
    end })
end
local function noop() end
local buttons, widgets = {}, {}
local Widget = class(function(_, key)
    if key:match("^Set") then return noop end
end, function(self, _, _, text)
    self.shown, self.text = true, text
    widgets[#widgets + 1] = self
end)
function Widget:AddChild(child) child.parent = self; return child end
function Widget:Hide() self.shown = false end
function Widget:Show() self.shown = true end
function Widget:Enable() self.disabled = false end
function Widget:Disable() self.disabled = true end
function Widget:SetPosition(x, y) self.x, self.y = x, y end
function Widget:ForceImageSize(w, h) self.w, self.h = w, h end
function Widget:SetOnClick(fn) self.click = fn; buttons[#buttons + 1] = self end
function Widget:SetImageNormalColour(c) self.tint = c end
function Widget:SetString(s) self.text = s end
Widget.SetText, Widget.SetTruncatedString = Widget.SetString, Widget.SetString
local function visible(w) return w.shown and (not w.parent or visible(w.parent)) end
local function checkbuttons()
    local shown = {}
    for _, btn in ipairs(buttons) do
        if visible(btn) then
            local x, y, parent = btn.x, btn.y, btn.parent
            while parent do
                x, y, parent = x + (parent.x or 0), y + (parent.y or 0), parent.parent
            end
            for _, prev in ipairs(shown) do
                assert(2 * math.abs(prev.x - x) >= btn.w + prev.btn.w
                    or 2 * math.abs(prev.y - y) >= btn.h + prev.btn.h,
                    "overlapping buttons: " .. prev.btn.text .. ", " .. btn.text)
            end
            shown[#shown + 1] = { btn = btn, x = x, y = y }
        end
    end
end

local owner = { GetDisplayName = function() return "A" end }
local sent
local commands = { RunUserCommand = function(name, args, player, localonly)
    assert(name == "lh" and player == owner and localonly == false and not sent)
    sent = args
end }
local env = setmetatable({ Class = class, require = function(name)
    if name == "usercommands" then return commands end
    if name:match("^widgets/") then return Widget end
    return require(name)
end }, { __index = _G })
-- Simulate a new world loading its configured language before the HUD.
local panel
local function loadpanel(language)
    i18n.SetLanguage(language)
    for _, name in ipairs({ "lh/session", "lh/tuning", "lh/panelstrings" }) do
        package.loaded[name] = nil
    end
    S, T = require("lh/session"), require("lh/tuning")
    buttons, widgets = {}, {}
    local Panel = setfenv(assert(loadfile("scripts/widgets/lh_panel.lua")), env)()
    panel = Panel(owner)
end
loadpanel("zh")
local state = { revision = 20, opponent = "B", style = 2 }
local data = setmetatable({}, { __index = function(_, k)
    return { value = function() return state[k] or 0 end }
end })
local function refresh(phase, mode, minutes, vote)
    state.phase, state.mode, state.minutes, state.vote = phase, S.modes[mode], minutes, vote
    state.revision = state.revision + 1
    panel:Refresh(data)
    checkbuttons()
end
local function click(btn, action, minutes)
    assert(visible(btn) and not btn.disabled, action)
    sent = nil
    btn.click()
    assert(sent.action == action and sent.revision == tostring(state.revision))
    -- Preserve the revision argument after the minutes slot in DST's parser.
    assert(sent.minutes == tostring(minutes or 0))
end
local function duration(label, minutes)
    assert(visible(label))
    assert(label.text:match("%f[%d]" .. minutes .. "%s*分"), label.text)
    assert(label.text:match("%f[%d]" .. minutes * 2 .. "%s*波"), label.text)
end

test("duration controls send the chosen preset and latest revision", function()
    refresh(S.MENU, "solo", 0) -- menu can arrive before the minutes field
    duration(panel.duration, 10)
    click(panel.longer, "longer")
    refresh(S.MENU, "solo", 11)
    duration(panel.duration, 11)
    click(panel.shorter, "shorter")
    for _, minutes in ipairs({ 1, 3, 5, 10, 15 }) do
        click(panel.presets[minutes], "time", minutes)
        refresh(S.MENU, "solo", minutes)
        duration(panel.duration, minutes)
    end
end)

test("only the out-of-bounds step is disabled, including jumps between limits", function()
    for _, minutes in ipairs({ 1, 2, 59, 60, 1, 60, 10 }) do
        refresh(S.MENU, "solo", minutes)
        duration(panel.duration, minutes)
        assert(visible(panel.shorter) and visible(panel.longer))
        assert(panel.shorter.disabled == (minutes == 1))
        assert(panel.longer.disabled == (minutes == 60))
        if minutes > 1 then click(panel.shorter, "shorter") end
        if minutes < 60 then click(panel.longer, "longer") end
    end
end)

test("both PvP lobbies refresh minutes and total waves", function()
    refresh(S.WAIT, "pvp", 15)
    duration(panel.rules, 15)
    click(panel.yes, "menu")
    refresh(S.OFFER, "pvp", 30)
    duration(panel.rules, 30)
    click(panel.yes, "join")
end)

test("in-round restart changes across modes and hides during votes and results", function()
    for _, mode in ipairs({ "solo", "easy", "normal", "pvp", "hard", "solo" }) do
        for _, phase in ipairs({ S.PREP, S.PLAY }) do
            refresh(phase, mode, 10)
            assert(visible(panel.soloFooter) == (mode == "solo"))
            assert(panel.restart.text == (mode == "pvp" and "申请重开" or "重开"))
            click(panel.restart, "restart")
            if mode == "pvp" then
                for _, vote in ipairs({ S.REQUESTED, S.RECEIVED }) do
                    refresh(phase, mode, 10, vote)
                    assert(not visible(panel.restart) and visible(panel.proposal))
                end
                refresh(phase, mode, 10)
                click(panel.restart, "restart")
            end
        end
        refresh(S.RESULT, mode, 10)
        assert(not visible(panel.restart))
    end
end)

test("a long round replaces the default total and counts down the final wave", function()
    state.wave, state.left = 1, T.Duration(60) / T.FPS
    refresh(S.PLAY, "solo", 60)
    duration(panel.soloRules, 60)
    assert(panel.wave.text:find("1/120", 1, true) and panel.clock.text == "60:00")
    state.wave, state.left = T.Waves(60), 1
    refresh(S.PLAY, "solo", 60)
    assert(panel.wave.text:find("120/120", 1, true) and panel.clock.text == "00:01")
    refresh(S.OFF, "solo", 0)
    assert(not visible(panel.restart))
end)

local function contains(label, ...)
    assert(visible(label))
    for _, part in ipairs({ ... }) do assert(label.text:find(part, 1, true), label.text) end
end

test("my style, AI style, difficulty and chase settings are independent", function()
    state.style, state.other_style, state.ai_follow, state.assist = 2, 2, 1, 1
    refresh(S.MENU, "solo", 10)
    click(panel.styles.melee, "melee")
    click(panel.styles.ranged, "ranged")
    for key, btn in pairs(panel.aiStyles) do click(btn, "ai_" .. key) end
    assert(panel.aiStyles.follow.tint == panel.styles.ranged.tint)
    contains(panel.aiHint, "远程", "+15", "+8")
    contains(panel.assist, "开")
    click(panel.assist, "assist_off")
    click(panel.startAI, "normal")
    panel.levels.hard.click()
    state.other_style, state.ai_follow, state.assist = 1, 0, 0
    refresh(S.MENU, "solo", 10)
    assert(panel.aiStyles.melee.tint == panel.styles.ranged.tint)
    assert(panel.aiStyles.follow.tint ~= panel.styles.ranged.tint)
    contains(panel.attributes, "+15", "+8")
    contains(panel.aiHint, "近战", "+10", "+5")
    contains(panel.assist, "关")
    click(panel.assist, "assist_on")
    click(panel.startAI, "hard")
    panel.levels.easy.click()
    click(panel.startAI, "easy")
end)

test("only the guest chooses their style in the lobby, without changing the host", function()
    state.style, state.other_style, state.assist = 1, 0, 1
    refresh(S.WAIT, "pvp", 60)
    contains(panel.rules, "开启")
    contains(panel.bonusRules, "30/60", "55/60", "+2/+4", "+1/+2")
    contains(panel.stakes, "近战", "+10", "+5")
    contains(panel.otherStakes, "等待选择")
    assert(visible(panel.waitHint) and not visible(panel.offerStyles.ranged))
    click(panel.no, "exit")
    state.other_style, state.assist = 1, 0
    refresh(S.OFFER, "pvp", 60)
    contains(panel.rules, "关闭")
    assert(not visible(panel.bonusRules) and not visible(panel.waitHint))
    click(panel.offerStyles.ranged, "ranged")
    state.style = 2
    refresh(S.OFFER, "pvp", 60)
    contains(panel.stakes, "远程", "+15", "+8")
    contains(panel.otherStakes, "近战", "+10", "+5")
    click(panel.offerStyles.melee, "melee")
    click(panel.no, "decline")
    click(panel.yes, "join")
end)

test("active bonuses and accumulated points respect the local perspective and mode", function()
    state.style, state.other_style, state.assist = 1, 2, 1
    state.bonus, state.other_bonus, state.points, state.other_points = 8, 2, 88, 122
    state.tier, state.other_tier = 1, 0
    refresh(S.PLAY, "normal", 10)
    contains(panel.player.style, "近战")
    contains(panel.other.style, "远程")
    contains(panel.bonusInfo, "我方", "伤害55", "正补+2", "反补+1")
    contains(panel.player.values[5], "+8")
    contains(panel.other.values[5], "--")
    contains(panel.player.values[6], "88")
    state.tier, state.other_tier = 0, 2
    refresh(S.PLAY, "normal", 10)
    contains(panel.bonusInfo, "开启") -- AI never benefits
    refresh(S.PLAY, "pvp", 10)
    contains(panel.bonusInfo, "对手", "伤害60", "正补+4", "反补+2")
    contains(panel.other.values[5], "+2")
    state.assist = 0
    refresh(S.PLAY, "pvp", 10)
    contains(panel.bonusInfo, "关闭")
    contains(panel.player.values[5], "--")
    state.assist = 1
    refresh(S.PLAY, "solo", 10)
    assert(not visible(panel.bonusInfo) and not visible(panel.other))
    contains(panel.player.values[5], "--")
end)

test("ending a round awaits server confirmation and temporarily hides a pending vote", function()
    for _, mode in ipairs({ "solo", "normal", "pvp" }) do
        local pvp = mode == "pvp"
        for _, phase in ipairs({ S.PREP, S.PLAY }) do
            local vote = pvp and S.RECEIVED or 0
            refresh(phase, mode, 10, vote)
            assert(panel.finish.text == (pvp and "结束/认输" or "结束"))
            click(panel.finish, "end")
            assert(not visible(panel.confirmation))
            state.confirm = 1
            refresh(phase, mode, 10, vote)
            assert(not visible(panel.finish) and not visible(panel.restart))
            assert(not visible(panel.guide) and not visible(panel.proposal))
            contains(panel.warning, pvp and "判负" or "提前结束")
            contains(panel.endConfirm, pvp and "确认认输" or "确认结束")
            click(panel.endConfirm, "end_confirm")
            click(panel.endCancel, "end_cancel")
            state.confirm = 0
            refresh(phase, mode, 10, vote)
            assert(not visible(panel.confirmation) and visible(panel.finish))
            if pvp then
                click(panel.accept, "restart")
                click(panel.reject, "decline")
            end
        end
    end
end)

test("results retain elapsed time, actual waves and rewards, including resignations", function()
    state.elapsed, state.wave, state.confirm = 73, 3, 1
    state.assist, state.bonus, state.other_bonus = 1, 8, 2
    local reasons = {
        [0] = "正常结束", [S.EARLY] = "提前结束",
        [S.RESIGNED] = "我方认输", [S.OPPONENT_RESIGNED] = "对手认输",
    }
    for reason, label in pairs(reasons) do
        local pvp = reason == S.RESIGNED or reason == S.OPPONENT_RESIGNED
        state.reason = reason
        refresh(S.RESULT, pvp and "pvp" or "normal", 60)
        contains(panel.summary, label, "01:13")
        contains(panel.wave, "共 3 波")
        contains(panel.player.values[5], "+8")
        assert(not visible(panel.finish) and not visible(panel.confirmation))
        assert(visible(panel.result) ~= pvp)
        if pvp then
            contains(panel.other.values[5], "+2")
            contains(panel.accept, "换边再战")
            click(panel.accept, "restart")
            click(panel.reject, "exit")
        end
    end
    state.confirm, state.reason, state.elapsed, state.wave = 0, S.EARLY, 0, 0
    refresh(S.RESULT, "solo", 60)
    contains(panel.summary, "提前结束", "00:00")
    contains(panel.wave, "共 0 波")
    assert(visible(panel.result) and not visible(panel.proposal))
end)

loadpanel("en")
state = { revision = 50, opponent = "B", style = 2, other_style = 1, assist = 1 }
test("English menus and lobbies preserve style selection and command names", function()
    refresh(S.MENU, "solo", 1)
    contains(panel.duration, "1 min", "2 waves")
    contains(panel.attributes, "Range", "Damage", "Last hit +15", "Deny +8")
    contains(panel.aiHint, "Melee", "Last hit +10", "Deny +5")
    contains(panel.aiStyles.follow, "Match Mine")
    contains(panel.levels.hard, "Hard")
    click(panel.aiStyles.follow, "ai_follow")
    click(panel.presets[15], "time", 15)
    click(panel.assist, "assist_off")
    state.other_style = 0
    refresh(S.WAIT, "pvp", 60)
    contains(panel.title, "Waiting")
    contains(panel.rules, "60 min", "120 waves", "Catch-up on")
    contains(panel.bonusRules, "30/60", "55/60", "+2/+4", "+1/+2")
    state.other_style, state.assist = 1, 0
    refresh(S.OFFER, "pvp", 60)
    contains(panel.rules, "Catch-up off")
    contains(panel.stakes, "You", "Ranged")
    contains(panel.otherStakes, "Opponent", "Melee")
    click(panel.offerStyles.melee, "melee")
    click(panel.yes, "join")
end)

test("English scores and waves use singular and plural counts", function()
    state.assist, state.tier, state.points, state.other_points = 1, 2, 1, 61
    refresh(S.PREP, "hard", 60)
    contains(panel.clock, "Ready")
    contains(panel.other.name, "Hard")
    contains(panel.lead, "Down 60 pts")
    contains(panel.bonusInfo, "You", "60 DMG", "LH +4", "Deny +2")
    state.tier, state.points, state.wave, state.nextwave = 0, 62, 119, 1
    refresh(S.PLAY, "hard", 60)
    assert(panel.lead.text == "Up 1 pt")
    contains(panel.wave, "Wave 119/120")
    contains(panel.next, "Next wave in 1 s")
    state.points, state.other_hits, state.nextwave = 61, 1, 0
    refresh(S.PLAY, "hard", 60)
    assert(panel.lead.text == "Down 1 last hit")
    state.other_hits, state.denies = 0, 2
    refresh(S.PLAY, "hard", 60)
    assert(panel.lead.text == "Up 2 denies")
    state.reason, state.elapsed = S.EARLY, 4
    for _, count in ipairs({ 0, 1, 120 }) do
        state.wave = count
        refresh(S.RESULT, "solo", 60)
        assert(panel.wave.text == "Ranged · " .. count .. (count == 1 and " wave" or " waves"))
        contains(panel.summary, "Ended early", "00:04")
    end
end)

test("English restart votes, forfeits and rematches remain distinct", function()
    state.vote_left = 15
    refresh(S.PLAY, "pvp", 60, S.RECEIVED)
    contains(panel.prompt, "Swap sides", "restart", "15 s")
    contains(panel.finish, "Forfeit")
    click(panel.finish, "end")
    state.confirm = 1
    refresh(S.PLAY, "pvp", 60, S.RECEIVED)
    contains(panel.warning, "lose this round")
    click(panel.endCancel, "end_cancel")
    state.confirm, state.reason, state.winner = 0, S.OPPONENT_RESIGNED, 1
    refresh(S.RESULT, "pvp", 60)
    contains(panel.clock, "Victory")
    contains(panel.summary, "Opponent forfeited")
    contains(panel.accept, "Rematch")
    click(panel.accept, "restart")
    refresh(S.RESULT, "pvp", 60, S.REQUESTED)
    contains(panel.reject, "Withdraw")
    refresh(S.RESULT, "pvp", 60, S.RECEIVED)
    contains(panel.prompt, "rematch")
    click(panel.reject, "decline")
    -- Static labels, including buttons outside the currently active panel.
    for _, w in ipairs(widgets) do
        if w.text then assert(not w.text:find("[\228-\233][\128-\191][\128-\191]"), w.text) end
    end
end)

print(string.format("%d panel tests passed", passed))
