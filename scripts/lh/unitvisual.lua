local T = require("lh/tuning")
local L = require("lh/i18n").Text
local PVP = require("lh/session").modes.pvp
local Visual = {}
local WIDTH, HEIGHT, Y = T.BAR_WIDTH, T.BAR_HEIGHT, T.BAR_Y
local INK = { .035, .05, .075, .95 }
local BLUE = { .09, .77, .96, 1 }
local RED = { .99, .32, .16, 1 }
local GOLD = { 1, .83, .34, 1 }

-- Only clients register visuals. Weak keys let removed waves, projectiles and
-- labels disappear along with their entities. The painters never capture them.
local tracked = setmetatable({}, { __mode = "k" })
local team, pvp, damage = 1, false, T.PLAYER_DAMAGE

function Visual.RefreshPerspective()
    local c = ThePlayer and ThePlayer.player_classified
    local hud = c and c._lh
    local side = hud and hud.team and hud.team:value() == 2 and 2 or 1
    local versus = hud and hud.mode and hud.mode:value() == PVP or false
    local power = T.Damage(hud and hud.tier and hud.tier:value() or 0)
    local changed = team ~= side or pvp ~= versus
    if not changed and damage == power then return end
    team, pvp, damage = side, versus, power
    for inst, paint in pairs(tracked) do
        if inst:IsValid() then
            if changed then
                paint(inst, team, pvp)
            elseif inst._lh_bar then
                -- Tier changes affect all living bars, even at unchanged HP.
                Visual.Refresh(inst)
            end
        end
    end
end

function Visual.Track(inst, paint)
    -- Replication can create the entity before the HUD's next dirty event.
    Visual.RefreshPerspective()
    tracked[inst] = paint
    paint(inst, team, pvp)
end

-- All attached entities are local and retire with their parent, including
-- when a wave is cleared or the client loses sight of the lane.
local function Child(inst)
    local part = CreateEntity()
    part.entity:AddTransform()
    part:AddTag("CLASSIFIED")
    part:AddTag("NOCLICK")
    part.persists = false
    inst:AddChild(part)
    return part
end

local function BarPart(inst, width, height, x, colour)
    local part = Child(inst)
    part.entity:AddImage()
    local image = part.Image
    image:SetTexture(resolvefilepath("images/global.xml"), "square.tex")
    image:SetWorldOffset(0, Y, 0)
    image:SetUIOffset(x, 0, 0)
    image:SetSize(width, height)
    image:SetTint(unpack(colour))
    return image
end

local function Label(inst, font, size)
    local part = Child(inst)
    part.entity:AddLabel()
    part.Label:SetFont(font)
    part.Label:SetFontSize(size)
    part.Label:SetWorldOffset(0, Y, 0)
    return part
end

function Visual.Refresh(inst)
    local bar = inst._lh_bar
    if not bar then return end
    local hp = inst.lh_hp:value()
    local show = hp > 0
    bar.frame:Enable(show and bar.focused == true)
    bar.bg:Enable(show)
    bar.fill:Enable(show)
    bar.mark:Enable(show)
    bar.text:Enable(show)
    bar.deny:Enable(show and inst.lh_team == team and 2 * hp < inst.lh_maxhp)
    if not show then return end

    local width = math.max(1, WIDTH * hp / inst.lh_maxhp)
    bar.fill:SetSize(width, HEIGHT)
    bar.fill:SetUIOffset((width - WIDTH) / 2, 0, 0)
    if bar.damage ~= damage then
        bar.damage = damage
        bar.mark:SetUIOffset(WIDTH * (damage / inst.lh_maxhp - .5), 0, 0)
    end
    bar.text:SetText(hp .. "/" .. inst.lh_maxhp)
    if hp <= damage then
        bar.text:SetColour(1, .83, .34)
    else
        bar.text:SetColour(1, 1, 1)
    end
end

function Visual.Focus(inst, active)
    if inst and inst:IsValid() and inst._lh_bar then
        inst._lh_bar.focused = active
        inst._lh_bar.frame:Enable(active and inst.lh_hp:value() > 0)
    end
end

local function PaintUnit(inst, side)
    -- The server owns lh_team. A listen host's palette must never replicate
    -- to the other player or interfere with the mouse highlight.
    local allied = inst.lh_team == side
    if allied then
        inst.AnimState:OverrideMultColour(.36, .91, 1, 1)
    else
        inst.AnimState:OverrideMultColour(1, .50, .27, 1)
    end
    inst._lh_bar.fill:SetTint(unpack(allied and BLUE or RED))
    Visual.Refresh(inst)
end

function Visual.Attach(inst)
    local frame = BarPart(inst, WIDTH + 8, HEIGHT + 8, 0, GOLD)
    local bg = BarPart(inst, WIDTH + 4, HEIGHT + 4, 0, INK)
    local fill = BarPart(inst, WIDTH, HEIGHT, 0, INK)
    local tick = BarPart(inst, 2, HEIGHT + 4, 0, GOLD)
    local text = Label(inst, SMALLNUMBERFONT, 18).Label
    text:SetUIOffset(0, 14, 0)
    local deny = Label(inst, DEFAULTFONT, 16).Label
    deny:SetText(L("D", "反"))
    deny:SetColour(.34, .93, 1)
    deny:SetUIOffset(-WIDTH / 2 - 11, 0, 0)
    inst._lh_bar = { frame = frame, bg = bg, fill = fill, mark = tick, text = text, deny = deny }
    local controller = ThePlayer and ThePlayer.components.playercontroller
    if controller and controller.highlight_guy == inst then Visual.Focus(inst, true) end
    Visual.Track(inst, PaintUnit)
    Visual.ShowScore(inst) -- The initial snapshot can already contain the kill.
end

local function Rise(part, started)
    local t = (GetTime() - started) / 1.05
    if t >= 1 then
        part:Remove()
        return
    end
    part.Label:SetUIOffset(0, 12 + 42 * (2 * t - t * t), 0)
end

local function PaintScore(part, side, versus)
    local deny = part.scorer == part.targetTeam
    local action = deny and L("Deny +", "反补 +") or L("Last Hit +", "正补 +")
    local extra = part.bonus > 0 and L(" (+%d bonus)", "（追分 +%d）"):format(part.bonus) or ""
    local mine = part.scorer == side
    local prefix = mine and "" or (versus and L("Rival ", "对手") or "AI ")
    part.Label:SetText(prefix .. action .. part.total .. extra)
    if not mine then
        part.Label:SetColour(1, .40, .24)
    elseif deny then
        part.Label:SetColour(.34, .93, 1)
    else
        part.Label:SetColour(1, .85, .34)
    end
end

-- One unsigned short keeps the scorer (2 bits), awarded total (7 bits,
-- already including the bonus) and bonus (7 bits) in one network update.
function Visual.EncodeScore(scorer, total, bonus)
    return scorer + 4 * ((total or 0) + 128 * (bonus or 0))
end

function Visual.ShowScore(inst)
    local code = inst._lh_scored:value()
    if code == 0 or inst._lh_scoreShown then return end
    inst._lh_scoreShown = true
    local bonus = math.floor(code / 512)
    local part = Label(inst, DEFAULTFONT, bonus > 0 and 21 or 25)
    part.scorer, part.targetTeam = code % 4, inst.lh_team
    part.total, part.bonus = math.floor(code / 4) % 128, bonus
    Visual.Track(part, PaintScore)
    part.Label:SetUIOffset(0, 12, 0)
    part.Label:Enable(true)
    part:DoPeriodicTask(FRAMES, Rise, FRAMES, GetTime())
end

return Visual
