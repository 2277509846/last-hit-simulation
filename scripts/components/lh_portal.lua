-- Server authority for the two ends of the trip. Never accept a destination,
-- command or distance supplied by the client.
local Portal = Class(function(self, inst)
    self.inst = inst
end)

function Portal:Use(act)
    local p, target = act.doer, self.inst
    local manager = TheWorld.components.lh_manager
    if not manager or not p or not p:IsValid() or not p:HasTag("player")
        or p:HasTag("playerghost") or p._despawning or p.migration or p.is_teleporting
        or not p.components.health or p.components.health:IsDead()
        or not target:IsValid() or p:GetDistanceSqToInst(target) > act.action.distance^2 then
        return false
    end

    local command
    if target == TheWorld._lh_return then
        if not manager:IsParticipant(p) or not p:HasTag("lh_training") then return false end
        command = "exit"
    elseif target ~= TheWorld._lh_entrance or p:HasTag("lh_training") then
        return false
    end

    -- Teleportation clears pending actions. Detach just this executing action
    -- so ClearBufferedAction doesn't fail it before BufferedAction:Do returns.
    if p.bufferedaction == act then p.bufferedaction = nil end
    return manager:Command(p, command)
end

return Portal
