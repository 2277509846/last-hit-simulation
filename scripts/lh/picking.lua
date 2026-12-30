-- Client-only. Resolve clicks in screen space so the camera angle, zoom and
-- the front-to-back order of overlapping animation frames don't decide a hit.
local T = require("lh/tuning")
local Visual = require("lh/unitvisual")
local Picking = {}
local tags = { "lh_unit" }
local halfWidth, halfHeight = T.BAR_WIDTH / 2 + 2, T.BAR_HEIGHT / 2 + 2

local function distance(unit, mx, my)
    local x, y, z = unit.Transform:GetWorldPosition()
    local bx, by = TheSim:GetScreenPos(x, y + T.BAR_Y, z)
    if not bx then return end
    local dx, dy = mx - bx, my - by
    -- A visible health bar wins even when another unit stands behind it.
    if math.abs(dx) <= halfWidth and math.abs(dy) <= halfHeight then
        return 0, dx * dx + dy * dy
    end

    local fx, fy = TheSim:GetScreenPos(x, y, z)
    if not fx or by <= fy then return end
    local h = by - fy
    dx, dy = mx - (bx + fx) * .5, my - (fy + h * .45)
    -- Cover the body down to just below the feet, with a small minimum
    -- hit area at maximum zoom-out. Ignore empty corners between units.
    local d = (dx / math.max(16, h * .43))^2 + (dy / math.max(18, h * .54))^2
    if d <= 1 then return 1, d end
end

function Picking.AtCursor(player)
    if not TheInput.mouse_enabled or TheInput:GetHUDEntityUnderMouse() then return end
    local mx, my = TheSim:GetPosition()
    local x, y, z = player.Transform:GetWorldPosition()
    local best, tier, score = nil, 2, math.huge
    -- 32 covers the diagonal of the lane. Never prefer low HP or an
    -- attackable neighbour over the unit the player actually pointed at.
    for _, unit in ipairs(TheSim:FindEntities(x, y, z, 32, tags)) do
        if unit.entity:IsVisible() and unit.lh_hp:value() > 0 and not unit:HasTag("NOCLICK") then
            local rank, d = distance(unit, mx, my)
            if rank and (rank < tier or (rank == tier and
                (d < score or (d == score and unit.GUID < best.GUID)))) then
                best, tier, score = unit, rank, d
            end
        end
    end
    return best
end

function Picking.Focus(picker, target)
    if picker._lh_focus ~= target then
        Visual.Focus(picker._lh_focus, false)
        Visual.Focus(target, true)
        picker._lh_focus = target
    end
end

-- DST uses the cached LMB action for prediction but asks the input system
-- again for the RPC target. Keep those identical during a remote click.
function Picking.Install()
    local original = TheInput.GetWorldEntityUnderMouse
    TheInput.GetWorldEntityUnderMouse = function(input, ...)
        local controller = ThePlayer and ThePlayer.components.playercontroller
        if controller and controller._lh_clicktarget then return controller._lh_clicktarget end
        return original(input, ...)
    end
end

return Picking
