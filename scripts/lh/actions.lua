-- Loaded by modimport on both the server and clients.
local G = GLOBAL
local T = require("lh/tuning")
local L = require("lh/i18n").Text
local STATE = "lh_attack"

local function IsUnit(target)
    return target ~= nil and target:IsValid() and target:HasTag("lh_unit")
        and target.lh_hp ~= nil and target.lh_hp:value() > 0
end

local function IsPortal(target)
    return target ~= nil and target:IsValid() and target:HasTag("lh_portal")
end

local function InDenyRange(target)
    return 2 * target.lh_hp:value() < target.lh_maxhp
end

local function IsAlly(player, target)
    return target.lh_team == (player:HasTag("lh_team2") and 2 or 1)
end

local function CanStart(inst, target)
    if not inst:HasTag("lh_training") or not inst:HasTag("lh_playing")
        or not IsUnit(target) or (IsAlly(inst, target) and not InDenyRange(target)) then
        return false
    end
    if G.TheWorld.ismastersim then
        local manager = G.TheWorld.components.lh_manager
        return manager ~= nil and manager:CanAttack(inst, target)
    end
    -- Non-predicting clients have no local SG. Their clicks go straight to the host.
    local prediction = inst.sg and inst.sg.mem.lh_prediction
    return not prediction or G.GetTick() >= prediction.ready or not prediction.target:IsValid()
end

-- A creep may die or leave attack range during the windup. The server charges no
-- cooldown in that case. Only correct a prediction for the reported target.
AddPrefabPostInit("player_classified", function(c)
    c._lh_miss_target = G.net_entity(c.GUID, "lh.miss_target", "lh_missdirty")
    if not G.TheWorld.ismastersim then
        c:ListenForEvent("lh_missdirty", function()
            local inst = G.ThePlayer
            if not inst or inst.player_classified ~= c or not inst.sg then return end
            local prediction = inst.sg.mem.lh_prediction
            if prediction and prediction.target == c._lh_miss_target:value() then
                inst.sg.mem.lh_prediction = nil
                local act = inst.bufferedaction
                if act and act == prediction.action then inst:ClearBufferedAction() end
            end
        end)
    end
end)

local attack = AddAction("LH_ATTACK", L("Last Hit", "正补"), function(act)
    -- The manager performs this action at melee contact or projectile release.
    local manager = G.TheWorld.ismastersim and G.TheWorld.components.lh_manager
    return manager and manager:Hit(act.doer, act.target, act) or false
end)
attack.distance = T.STYLES.melee.range
attack.pre_action_cb = function(act)
    -- Both prediction and the server call this before GoToEntity. Override
    -- this buffered action only, including any cached arrival distance.
    local style = act.doer:HasTag("lh_ranged") and T.STYLES.ranged or T.STYLES.melee
    act.distance, act.arrivedist = style.range, style.range
end
attack.priority = 10
attack.invalid_hold_action = true
attack.silent_fail = true
attack.stroverridefn = function(act)
    if IsUnit(act.target) and IsAlly(act.doer, act.target) then
        return InDenyRange(act.target) and L("Deny", "反补") or L("Deny below 50% HP", "血量低于一半可反补")
    end
end

AddComponentAction("SCENE", "lh_creep", function(target, doer, actions, right)
    if not right and doer:HasTag("lh_playing") and IsUnit(target) then
        -- Keep the hover hint on healthy allies. Reject the click before it can
        -- turn into a walk command or a queued attack for a future HP threshold.
        G.table.insert(actions, attack)
    end
end)

local function WhileTagged(component, method, tag, replacement)
    local original = component[method]
    component[method] = function(self, ...)
        if self.inst:HasTag(tag) then
            return replacement(self, ...)
        end
        return original(self, ...)
    end
end

local function DuringTraining(component, method, replacement)
    WhileTagged(component, method, "lh_training", replacement)
end

local function Allowed(inst, act)
    return act and (act.action == G.ACTIONS.WALKTO
        or (act.action == G.ACTIONS.LH_PORTAL and IsPortal(act.target))
        or (act.action == attack and CanStart(inst, act.target)))
end

-- Server and client prediction each construct their own player locomotor.
-- Read the replicated tag on demand so gear, character and ground modifiers
-- resume with their current values as soon as the duel ends.
AddComponentPostInit("locomotor", function(motor)
    if not motor.inst:HasTag("player") then return end
    WhileTagged(motor, "RunSpeed", "lh_duel", function() return 6 end)
    WhileTagged(motor, "GetSpeedMultiplier", "lh_duel", function() return 1 end)

    -- Inventory, crafting, the action key and chained attacks bypass DoAction.
    for _, method in G.ipairs({ "PushAction", "PreviewAction" }) do
        local original = motor[method]
        WhileTagged(motor, method, "lh_duel", function(self, act, ...)
            if Allowed(self.inst, act) then return original(self, act, ...) end
        end)
    end
end)

local function NoActions()
    return {}
end

local Picking = not G.TheNet:IsDedicated() and require("lh/picking")
if Picking then
    AddSimPostInit(function()
        if not G.TheWorld.ismastersim then Picking.Install() end
    end)
end

AddComponentPostInit("playeractionpicker", function(picker)
    if Picking then
        local getactions = picker.DoGetMouseActions
        DuringTraining(picker, "DoGetMouseActions", function(self, pos, target, ...)
            -- Positions supplied by another client already carry its chosen target.
            if pos or target or self.inst ~= G.ThePlayer then
                return getactions(self, pos, target, ...)
            end
            -- A tower under the mouse must stay clickable even if a unit's
            -- enlarged screen-space hit area overlaps it at low zoom.
            local raw = G.TheInput:GetWorldEntityUnderMouse()
            local chosen = IsPortal(raw) and raw or Picking.AtCursor(self.inst)
            local lmb, rmb = getactions(self, nil, chosen, ...)
            Picking.Focus(self, lmb and lmb.action == attack and lmb.target or nil)
            return lmb, rmb
        end)
    end
    -- Bypass equipment and cursor item actions. An empty result on the ground
    -- preserves DST's click-to-walk, and the controller still checks UI focus.
    DuringTraining(picker, "GetLeftClickActions", function(self, pos, target)
        if IsUnit(target) then
            return self:GetSceneActions(target, false)
        end
        return {}
    end)
    local rightclick = picker.GetRightClickActions
    picker.GetRightClickActions = function(self, pos, target, ...)
        if IsPortal(target) and not self.disable_right_click then
            return self:GetSceneActions(target, true)
        end
        if self.inst:HasTag("lh_training") then return {} end
        return rightclick(self, pos, target, ...)
    end
    DuringTraining(picker, "GetDoubleClickActions", NoActions)
end)

local function IgnoreAttack() end

AddComponentPostInit("playercontroller", function(controller)
    if Picking and not controller.ismastersim then
        local onclick = controller.OnLeftClick
        DuringTraining(controller, "OnLeftClick", function(self, down, ...)
            local act = self.LMBaction
            if down and self.inst == G.ThePlayer and act and act.action == attack then
                if not IsUnit(act.target) then return end
                self._lh_clicktarget = act.target
                onclick(self, down, ...)
                self._lh_clicktarget = nil
                return
            end
            return onclick(self, down, ...)
        end)

        -- Both towers use the native RightClick RPC. As with attacks, bind its
        -- fresh mouseover query to the action shown when the button went down.
        local rightclick = controller.OnRightClick
        controller.OnRightClick = function(self, down, ...)
            local act = self.RMBaction
            if down and self.inst == G.ThePlayer and act and act.action == G.ACTIONS.LH_PORTAL then
                if not IsPortal(act.target) then return end
                self._lh_clicktarget = act.target
                rightclick(self, down, ...)
                self._lh_clicktarget = nil
                return
            end
            return rightclick(self, down, ...)
        end
    end

    -- F and controller attacks use separate input/RPC paths from left click.
    DuringTraining(controller, "DoAttackButton", IgnoreAttack)
    DuringTraining(controller, "OnRemoteAttackButton", IgnoreAttack)
    DuringTraining(controller, "DoControllerAttackButton", IgnoreAttack)
    DuringTraining(controller, "OnRemoteControllerAttackButton", IgnoreAttack)

    -- A held staff or weapon can enter targeting/charging without an action.
    WhileTagged(controller, "TryAOETargeting", "lh_duel", IgnoreAttack)
    WhileTagged(controller, "TryAOECharging", "lh_duel", IgnoreAttack)
    WhileTagged(controller, "StartAOETargetingUsing", "lh_duel", IgnoreAttack)

    local doaction = controller.DoAction
    DuringTraining(controller, "DoAction", function(self, act, ...)
        if Allowed(self.inst, act) then
            return doaction(self, act, ...)
        end
        self.actionholdtime = nil
    end)
end)

local function EnterAttack(inst)
    local mem = inst.sg.statemem
    local act = inst:GetBufferedAction()
    mem.action = act
    if not act or act.action ~= attack or not CanStart(inst, act.target) then
        inst.sg:GoToState("idle")
        return
    end
    if G.TheWorld.ismastersim then
        mem.no_predict_fastforward = true
        mem.token = G.TheWorld.components.lh_manager:BeginAttack(inst, act.target, act)
        if not mem.token then
            inst.sg:GoToState("idle")
            return
        end
    else
        mem.starttick = G.GetTick()
        inst.sg.mem.lh_prediction = {
            target = act.target, action = act, ready = mem.starttick + T.PLAYER_PERIOD,
        }
        inst:PerformPreviewBufferedAction()
    end

    inst.components.locomotor:Stop()
    inst:FacePoint(act.target:GetPosition())
    -- The punch reaches full extension on frame 8 for both attacks.
    inst.AnimState:PlayAnimation("punch")
    inst.SoundEmitter:PlaySound("dontstarve/wilson/attack_whoosh", nil, nil, true)
    inst.sg:SetTimeout(T.PLAYER_PERIOD * G.FRAMES)
end

local function ExitAttack(inst)
    local mem = inst.sg.statemem
    if mem.token and G.TheWorld.components.lh_manager then
        G.TheWorld.components.lh_manager:CancelAttack(inst, mem.token)
    elseif mem.starttick and G.GetTick() < mem.starttick + T.PLAYER_WINDUP then
        inst.sg.mem.lh_prediction = nil
    end
    -- A movement command or new action may have replaced the original buffer.
    if mem.action and inst.bufferedaction == mem.action then
        inst:ClearBufferedAction()
    end
end

local function FinishAttack(inst)
    inst.sg:GoToState("idle")
end

local function RegisterAttack(graph, tags)
    AddStategraphActionHandler(graph, G.ActionHandler(attack, STATE))
    AddStategraphState(graph, G.State {
        name = STATE,
        -- No busy tag. The standard locomote handler can cancel the windup.
        tags = tags,
        onenter = EnterAttack,
        onexit = ExitAttack,
        ontimeout = FinishAttack,
        events = {
            G.EventHandler("animqueueover", function(inst)
                if inst.AnimState:AnimDone() then
                    FinishAttack(inst)
                end
            end),
        },
    })
end

RegisterAttack("wilson", { "notalking", "autopredict" })
RegisterAttack("wilson_client", { "notalking" })

AddStategraphPostInit("wilson", function(sg)
    -- Suppress reaction states only. Event listeners, health and the original
    -- handlers for everyone outside the arena remain untouched.
    for _, name in G.ipairs({ "attacked", "blocked", "knockback", "repelled" }) do
        local handler = sg.events[name]
        if handler then
            local original = handler.fn
            handler.fn = function(inst, ...)
                if not inst:HasTag("lh_training") then
                    return original(inst, ...)
                end
            end
        end
    end
end)
