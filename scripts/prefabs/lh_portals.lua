local assets = {
    Asset("ANIM", "anim/townportal.zip"),
    Asset("MINIMAP_IMAGE", "townportalactive"),
}

local function MakePortal(name)
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddLight()
        inst.entity:AddMiniMapEntity()
        inst.entity:AddNetwork()

        -- Use the active tower animation without joining the town portal
        -- network, starting a channel, consuming sanity or blocking the lane.
        inst:AddTag("lh_portal")
        inst:AddTag("NOBLOCK")
        inst:AddTag("ignorewalkableplatforms")
        inst.AnimState:SetBank("townportal")
        inst.AnimState:SetBuild("townportal")
        inst.AnimState:PlayAnimation("idle_on_loop", true)
        inst.AnimState:SetMultColour(.35, .75, 1, 1)
        inst.AnimState:SetAddColour(.01, .17, .39, 0)
        inst.AnimState:SetLightOverride(.75)
        inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
        inst.Light:SetColour(.30, .68, 1)
        inst.Light:SetRadius(1.5)
        inst.Light:SetFalloff(.8)
        inst.Light:SetIntensity(.7)
        inst.Light:Enable(true)
        inst.MiniMapEntity:SetIcon("townportalactive.png")
        inst.MiniMapEntity:SetCanUseCache(false)
        inst.MiniMapEntity:SetPriority(5)
        inst.entity:SetPristine()

        if not TheWorld.ismastersim then return inst end
        inst.persists = false
        inst:AddComponent("lh_portal")
        if name == "lh_entrance" then
            -- Keep the entrance on explored maps beyond replication range.
            -- TrackEntity removes its proxy with the tower. Its last argument
            -- disables per-frame position updates for this static landmark.
            inst:DoTaskInTime(0, function()
                local icon = SpawnPrefab("globalmapiconunderfog")
                icon:TrackEntity(inst, nil, nil, true)
                icon.MiniMapEntity:SetPriority(5)
            end)
        end
        return inst
    end
    return Prefab(name, fn, assets, { "globalmapiconunderfog" })
end

return MakePortal("lh_entrance"), MakePortal("lh_return")
