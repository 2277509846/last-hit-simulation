local T = require("lh/tuning")
local S = require("lh/session")
local View = {}
View.__index = View

function View.new(site, player, mode, rival, style, otherStyle)
    style = style or T.STYLES.melee
    return setmetatable({ site = site, players = { player, rival }, mode = mode,
        style = style, otherStyle = otherStyle or style, entities = {} }, View)
end

local function world(site, pos)
    if site.axis == "z" then return site.x + pos.z, site.z + pos.x end
    return site.x + pos.x, site.z + pos.z
end

function View:Origin(team)
    local p = self.players[team]
    if not p or not p:IsValid() then return end
    local x, _, z = p.Transform:GetWorldPosition()
    local site = self.site
    if site.axis == "z" then return z - site.z, x - site.x end
    return x - site.x, z - site.z
end

local function delete(inst)
    if inst and inst:IsValid() then inst:Remove() end
end

function View:Create(name)
    local ent = SpawnPrefab(name)
    self.entities[ent] = true
    ent:ListenForEvent("onremove", function() self.entities[ent] = nil end)
    return ent
end

function View:SpawnBot(bot)
    local inst = self:Create("lh_opponent")
    self.opponent = inst
    inst._lh_difficulty:set(S.modes[self.mode])
    local x, z = world(self.site, bot)
    inst.Transform:SetPosition(x, 0, z)
    inst:ForceFacePoint(self.site.x, 0, self.site.z)
end

function View:MoveBot(bot)
    local inst = self.opponent
    local x, z = world(self.site, bot)
    inst:ForceFacePoint(x, 0, z)
    inst.Transform:SetPosition(x, 0, z)
    if not inst.AnimState:IsCurrentAnimation("run_loop") then
        inst.AnimState:PlayAnimation("run_loop", true)
    end
end

function View:IdleBot()
    local anim = self.opponent.AnimState
    if anim:IsCurrentAnimation("run_loop") then anim:PlayAnimation("idle_loop", true) end
end

function View:AttackBot(bot, target)
    local inst = self.opponent
    inst:ForceFacePoint(target.inst.Transform:GetWorldPosition())
    inst.AnimState:PlayAnimation("punch")
    inst.AnimState:PushAnimation("idle_loop", true)
end

function View:Spawn(u)
    local team = u.team == 1 and "blue" or "red"
    local inst = self:Create("lh_" .. team .. (u.ranged and "_ranged" or "_melee"))
    u.inst, inst._lh_unit = inst, u
    local x, z = world(self.site, u)
    inst.Transform:SetPosition(x, 0, z)
    inst:ForceFacePoint(self.site.x, 0, self.site.z)
end

function View:Move(u)
    u.inst:LHMove(world(self.site, u))
end

function View:Attack(u, v) u.inst:LHAttack(v.inst) end
function View:Idle(u) u.inst:LHIdle() end
function View:Health(u) u.inst:LHHealth(u.hp) end
function View:Death(u, scored, scored2, total, bonus)
    u.inst:LHDie(scored, scored2, total, bonus)
end
function View:Despawn(u) delete(u.inst) end

function View:Fly(a)
    local x, z = world(self.site, a)
    a.shot.Transform:SetPosition(x, 1, z)
end

function View:Launch(a)
    a.shot = self:Create(a.team and "lh_hero_shot" or "lh_shot")
    a.shot:LHSetTeam(a.team or a.source.team)
    self:Fly(a)
end

function View:EndShot(a) delete(a.shot) end

function View:InRange(target, team)
    local p = self.players[team]
    local style = team == 2 and self.otherStyle or self.style
    return p and p:IsValid() and p:GetDistanceSqToInst(target) <= style.range^2 + .00001
end

function View:Strike(a)
    local p = self.players[a.team]
    if p and p:IsValid() and p:GetBufferedAction() == a.action and a.target.inst:IsValid()
        and self:InRange(a.target.inst, a.team) then
        p:PerformBufferedAction()
    end
end

function View:Miss(a)
    local p = self.players[a.team]
    if not p or not p:IsValid() then return end
    local c = p.player_classified
    if c and c._lh_miss_target then
        c._lh_miss_target:set_local(nil)
        c._lh_miss_target:set(a.target.inst:IsValid() and a.target.inst or nil)
    end
    if p:GetBufferedAction() == a.action then
        p:ClearBufferedAction()
    end
end

function View:Clear()
    for ent in pairs(self.entities) do delete(ent) end
end

return View
