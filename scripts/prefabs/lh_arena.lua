-- A single replicated collider. The small visual pieces belong to it locally
-- so a dedicated server never has to replicate 80 individual wall entities.
local Visual = require("lh/unitvisual")
local assets = {
    Asset("ANIM", "anim/wall.zip"),
    Asset("ANIM", "anim/wall_stone.zip"),
    Asset("ANIM", "anim/gridplacer.zip"),
}

local function BuildFence(hx, hz)
    local mesh = {}
    local function Panel(x1, z1, x2, z2)
        local verts = { x1, 0, z1, x1, 4, z1, x2, 0, z2,
                        x2, 0, z2, x1, 4, z1, x2, 4, z2 }
        for _, v in ipairs(verts) do
            mesh[#mesh + 1] = v
        end
    end
    -- Both faces: keep passersby outside and the trainee inside.
    for _, sign in ipairs({ -1, 1 }) do
        Panel(-hx, sign * hz, hx, sign * hz)
        Panel(hx, sign * hz, -hx, sign * hz)
        Panel(sign * hx, -hz, sign * hx, hz)
        Panel(sign * hx, hz, sign * hx, -hz)
    end
    return mesh
end

local function PaintFence(inst, side)
    for team, pieces in ipairs(inst._lh_pieces) do
        for _, anim in ipairs(pieces) do
            if team == side then
                anim:SetMultColour(.38, .91, 1, 1)
                anim:SetAddColour(0, .12, .20, 0)
            else
                anim:SetMultColour(1, .62, .38, 1)
                anim:SetAddColour(.24, .05, 0, 0)
            end
        end
    end
end

local function Decorate(inst)
    inst._lh_pieces = { {}, {} }
    local function Piece(u, v)
        local obj = CreateEntity()
        obj.entity:AddTransform()
        obj.entity:AddAnimState()
        obj:AddTag("FX")
        obj:AddTag("NOCLICK")
        obj.persists = false
        inst:AddChild(obj)
        obj.Transform:SetPosition(u, 0, v)
        if u == 0 then
            obj.AnimState:SetMultColour(1, .9, .58, 1)
        else
            local pieces = inst._lh_pieces[u < 0 and 1 or 2]
            pieces[#pieces + 1] = obj.AnimState
        end
        return obj
    end

    local function Wall(u, v, post)
        local obj = Piece(u, v)
        obj.Transform:SetEightFaced()
        obj.AnimState:SetBank("wall")
        obj.AnimState:SetBuild("wall_stone")
        obj.AnimState:PlayAnimation(post and "half" or "onequarter")
    end

    for _, sign in ipairs({ -1, 1 }) do
        for u = -14, 14 do
            Wall(u, sign * 6, u == 0 or math.abs(u) % 4 == 2)
        end
        for v = -5, 5 do
            Wall(sign * 14, v, v == 0)
        end
    end

    -- The paired spawn marks and center line remain visible at night.
    for _, u in ipairs({ -12, 0, 12 }) do
        for v = -4, 4, 2 do
            local obj = Piece(u, v)
            obj.Transform:SetScale(.48, .48, .48)
            obj.AnimState:SetBank("gridplacer")
            obj.AnimState:SetBuild("gridplacer")
            obj.AnimState:PlayAnimation("tileunit")
            obj.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            obj.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
            obj.AnimState:SetSortOrder(3)
            obj.AnimState:SetLightOverride(.8)
        end
    end
    Visual.Track(inst, PaintFence)
end

local function fn()
    local inst = CreateEntity()
    -- A sleeping physics mesh can be crossed while the area is waking up.
    -- Keep this one fixture active for the lifetime of the loaded world.
    inst.entity:SetCanSleep(false)
    inst.entity:AddTransform()
    inst.entity:AddLight()
    inst.entity:AddNetwork()
    inst.entity:AddPhysics()
    inst.Physics:SetMass(0)
    inst.Physics:SetCollisionGroup(COLLISION.LAND_OCEAN_LIMITS)
    inst.Physics:SetCollisionMask(COLLISION.CHARACTERS, COLLISION.GIANTS, COLLISION.FLYERS)
    inst.Physics:SetTriangleMesh(BuildFence(14, 6))
    inst.Light:SetColour(.92, .94, 1)
    inst.Light:SetRadius(21)
    inst.Light:SetFalloff(.75)
    inst.Light:SetIntensity(.77)
    inst.Light:Enable(true)
    inst:AddTag("lh_arena")
    inst:AddTag("NOCLICK")
    inst:AddTag("NOBLOCK")
    inst:AddTag("ignorewalkableplatforms")
    -- The farthest corner is sqrt(22^2 + 14^2) world units from here.
    inst:SetTerraformExtraSpacing(26.1)
    inst.persists = false
    inst.entity:SetPristine()
    if not TheNet:IsDedicated() then
        Decorate(inst)
    end
    return inst
end

return Prefab("lh_arena_x", fn, assets)
