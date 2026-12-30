local T = require("lh/tuning")
local Visual = require("lh/unitvisual")

local function Move(inst, x, z)
    if inst._lh_dead then return end
    inst:ForceFacePoint(x, 0, z)
    inst.Transform:SetPosition(x, 0, z)
    if not inst.AnimState:IsCurrentAnimation("walk_loop") then
        inst.AnimState:PlayAnimation("walk_loop", true)
    end
end

local function Idle(inst)
    -- A stationary frame during a wind-up must not cancel its animation.
    if not inst._lh_dead and inst.AnimState:IsCurrentAnimation("walk_loop") then
        inst.AnimState:PlayAnimation("idle_loop", true)
    end
end

local function Attack(inst, target)
    if inst._lh_dead or not target:IsValid() then return end
    inst:ForceFacePoint(target.Transform:GetWorldPosition())
    inst.AnimState:PlayAnimation("atk")
    inst.AnimState:PushAnimation("idle_loop", true)
end

local function Health(inst, hp)
    if inst._lh_dead then return end
    hp = math.max(0, math.min(inst.lh_maxhp, hp))
    if inst.lh_hp:value() ~= hp then
        inst.lh_hp:set(hp)
        Visual.Refresh(inst)
    end
end

local function Die(inst, scored, otherScored, total, bonus)
    if inst._lh_dead then return end
    Health(inst, 0)
    inst._lh_dead = true
    inst:AddTag("NOCLICK")
    inst.AnimState:PlayAnimation("death")
    if scored or otherScored then
        inst._lh_scored:set(Visual.EncodeScore(otherScored and 2 or 1, total, bonus))
        if not TheNet:IsDedicated() then Visual.ShowScore(inst) end
    end
    inst:DoTaskInTime(1.6, inst.Remove)
end

local function Unit(name, team, ranged)
    local bank = ranged and "bishop" or "knight"
    local build = bank .. (team == 1 and "_build" or "_nightmare")
    local assets = {
        Asset("ANIM", "anim/" .. bank .. ".zip"),
        Asset("ANIM", "anim/" .. build .. ".zip"),
    }
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddDynamicShadow()
        inst.entity:AddNetwork()
        inst:AddTag("lh_unit")
        inst.Transform:SetFourFaced()
        inst.DynamicShadow:SetSize(1.5 * T.UNIT_SCALE, .75 * T.UNIT_SCALE)
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(build)
        inst.AnimState:SetScale(T.UNIT_SCALE, T.UNIT_SCALE)
        -- The client picks the torso or bar first. Keep the native fallback
        -- limited to visible pixels, not the empty corners of an attack frame.
        inst.AnimState:SetRayTestOnBB(false)
        inst.highlightoverride = { .42, .36, .18 }
        -- A neutral lift keeps the nightmare build legible on either side.
        inst.AnimState:SetAddColour(.045, .045, .045, 0)
        inst.AnimState:PlayAnimation("idle_loop", true)

        inst.lh_team = team
        inst.lh_maxhp = ranged and T.RANGED_HP or T.MELEE_HP
        inst.lh_hp = net_ushortint(inst.GUID, "lh_unit.hp", "lh_hpdirty")
        inst._lh_scored = net_ushortint(inst.GUID, "lh_unit.scored", "lh_unitscored")
        inst.entity:SetPristine()

        if not TheNet:IsDedicated() then
            inst:DoTaskInTime(0, Visual.Attach)
            if not TheWorld.ismastersim then
                inst:ListenForEvent("lh_hpdirty", Visual.Refresh)
                inst:ListenForEvent("lh_unitscored", Visual.ShowScore)
            end
        end
        if not TheWorld.ismastersim then return inst end

        -- Only the lane simulator moves and damages these units. No physics
        -- collisions, combat brain or hit state can change its timing.
        inst.persists = false
        inst:AddComponent("lh_creep")
        inst.lh_hp:set(inst.lh_maxhp)
        inst.LHMove = Move
        inst.LHIdle = Idle
        inst.LHAttack = Attack
        inst.LHHealth = Health
        inst.LHDie = Die
        return inst
    end
    return Prefab(name, fn, assets)
end

local function PaintShot(inst, side)
    -- Shots are NOCLICK FX, so the local highlight channel is free for glow.
    local glow = inst._lh_heroShot and 1.65 or 1
    if inst._lh_shotteam:value() == side then
        inst.AnimState:OverrideMultColour(.28, .90, 1, 1)
        inst.AnimState:SetHighlightColour(0, .16 * glow, .36 * glow, 0)
    else
        inst.AnimState:OverrideMultColour(1, .48, .20, 1)
        inst.AnimState:SetHighlightColour(.40 * glow, .09 * glow, 0, 0)
    end
end

local function OnShotTeam(inst)
    if inst._lh_shotteam:value() ~= 0 then Visual.Track(inst, PaintShot) end
end

local function SetShotTeam(inst, team)
    inst._lh_shotteam:set(team)
    if not TheNet:IsDedicated() then OnShotTeam(inst) end
end

local function Shot(hero)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.AnimState:SetBank("bishop_attack")
    inst.AnimState:SetBuild("bishop_attack")
    inst._lh_heroShot = hero
    if hero then inst.AnimState:SetScale(1.45, 1.45) end
    inst.AnimState:PlayAnimation("shot_fx", true)
    inst.AnimState:SetLightOverride(1)
    inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
    inst._lh_shotteam = net_tinybyte(inst.GUID, "lh_shot.team", "lh_shotdirty")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        inst:ListenForEvent("lh_shotdirty", OnShotTeam)
        inst:DoTaskInTime(0, OnShotTeam)
        return inst
    end
    inst.persists = false
    inst.LHSetTeam = SetShotTeam
    return inst
end

local shotAssets = { Asset("ANIM", "anim/bishop_attack.zip") }
return Unit("lh_blue_melee", 1, false),
    Unit("lh_red_melee", 2, false),
    Unit("lh_blue_ranged", 1, true),
    Unit("lh_red_ranged", 2, true),
    Prefab("lh_shot", function() return Shot(false) end, shotAssets),
    Prefab("lh_hero_shot", function() return Shot(true) end, shotAssets)
