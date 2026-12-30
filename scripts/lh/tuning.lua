local L = require("lh/i18n").Text

-- Times are simulation ticks (30 per second). Distances use world units.
local T = {
    FPS = 30, PREP = 90, INTERVAL = 900,
    DEFAULT_MINUTES = 10, MIN_MINUTES = 1, MAX_MINUTES = 60,
    PLAYER_DAMAGE = 50, PLAYER_RANGE = 2.4, PLAYER_WINDUP = 8, PLAYER_PERIOD = 30,
    BOT_SPEED = 6, -- Unmodified Wilson run speed.
    BOT_INTERVAL = { easy = 12, normal = 6, hard = 3 },
    MELEE_HP = 300, MELEE_DAMAGE = 20, MELEE_RANGE = 1.8,
    MELEE_WINDUP = 14, MELEE_PERIOD = 36,
    RANGED_HP = 200, RANGED_DAMAGE = 30, RANGED_RANGE = 6,
    RANGED_WINDUP = 24, RANGED_PERIOD = 45,
    SHOT_SPEED = 10, WALK_SPEED = 2.5, ENDPOINT = 12.6,
    UNIT_SCALE = .82, ALLY_SPACING = 2.1,
    BAR_WIDTH = 56, BAR_HEIGHT = 10, BAR_Y = 2.45,
}

function T.Duration(minutes)
    return minutes * 60 * T.FPS
end

function T.Waves(minutes)
    -- The first wave spawns at tick zero and the end tick is exclusive.
    return math.ceil(T.Duration(minutes) / T.INTERVAL)
end

T.DURATION = T.Duration(T.DEFAULT_MINUTES)

-- Each participant keeps their own style, even after a side swap.
T.STYLES = {
    melee  = { id = 1, name = L("Melee", "近战"), range = T.PLAYER_RANGE, hit = 10, deny = 5 },
    ranged = { id = 2, name = L("Ranged", "远程"), range = 6, speed = 12, hit = 15, deny = 8 },
}

function T.Style(id)
    return id == T.STYLES.ranged.id and T.STYLES.ranged or T.STYLES.melee
end

function T.Points(style, hits, denies)
    return hits * style.hit + denies * style.deny
end

T.BONUS = {
    [0] = { hit = 0, deny = 0, damage = 0 },
    [1] = { hit = 2, deny = 1, damage = 5 },
    [2] = { hit = 4, deny = 2, damage = 10 },
}

function T.BonusTier(deficit)
    return deficit >= 60 and 2 or deficit >= 30 and 1 or 0
end

function T.Damage(tier)
    return T.PLAYER_DAMAGE + T.BONUS[tier or 0].damage
end

return T
