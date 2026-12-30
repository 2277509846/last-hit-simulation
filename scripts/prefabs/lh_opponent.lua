-- A visual opponent only. The lane simulation owns position, timing and damage.
local S = require("lh/session")
local L = require("lh/i18n").Text
local assets = {
    Asset("ANIM", "anim/wilson.zip"),
    Asset("ANIM", "anim/player_basic.zip"),
    Asset("ANIM", "anim/player_attacks.zip"),
    Asset("ANIM", "anim/player_idles.zip"),
    Asset("ANIM", "anim/hat_football.zip"),
}

local function RefreshLabel(inst)
    local difficulty = S.labels[inst._lh_difficulty:value()]
    inst.Label:SetText(difficulty and L("%s AI", "AI · %s"):format(difficulty) or "AI")
end

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddDynamicShadow()
    inst.entity:AddNetwork()
    inst:AddTag("lh_opponent")
    inst:AddTag("NOCLICK")
    inst:AddTag("NOBLOCK")
    inst:AddTag("notarget")
    inst.Transform:SetFourFaced()
    inst.DynamicShadow:SetSize(1.35, .68)
    local anim = inst.AnimState
    anim:SetBank("wilson")
    anim:SetBuild("wilson")
    anim:OverrideSymbol("swap_hat", "hat_football", "swap_hat")
    anim:Hide("ARM_carry")
    anim:Hide("HAIR_NOHAT")
    anim:Hide("HAIR")
    anim:Show("HAIR_HAT")
    anim:Show("HAT")
    anim:SetMultColour(.72, .18, .12, .85)
    anim:SetAddColour(.22, .035, .015, 0)
    anim:PlayAnimation("idle_loop", true)
    inst._lh_difficulty = net_tinybyte(inst.GUID, "lh_opponent.difficulty", "lh_difficultydirty")
    inst.entity:SetPristine()
    if not TheNet:IsDedicated() then
        inst.entity:AddLabel()
        inst.Label:SetFont(DEFAULTFONT)
        inst.Label:SetFontSize(20)
        inst.Label:SetWorldOffset(0, 3, 0)
        inst.Label:SetColour(1, .58, .32)
        inst.Label:Enable(true)
        inst:ListenForEvent("lh_difficultydirty", RefreshLabel)
        inst:DoTaskInTime(0, RefreshLabel)
    end
    if TheWorld.ismastersim then inst.persists = false end
    return inst
end

return Prefab("lh_opponent", fn, assets)
