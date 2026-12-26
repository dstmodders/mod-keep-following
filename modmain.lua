----
-- Modmain.
--
-- **Source Code:** [https://github.com/dstmodders/mod-keep-following](https://github.com/dstmodders/mod-keep-following)
--
-- @author [Depressed DST Modders](https://github.com/dstmodders)
-- @copyright 2019-2026
-- @license MIT
-- @release 0.21.2
----

local _G = GLOBAL
_G.MOD_KEEP_FOLLOWING_TEST = false
local require = _G.require

local Utils = require("keepfollowing/utils")

--- Globals
-- @section globals

local ACTION_FOLLOW
local ACTION_PUSH
local ACTION_TENT_FOLLOW
local ACTION_TENT_PUSH

local ACTIONS = _G.ACTIONS
local BufferedAction = _G.BufferedAction
local CONTROL_ACTION = _G.CONTROL_ACTION
local CONTROL_MOVE_DOWN = _G.CONTROL_MOVE_DOWN
local CONTROL_MOVE_LEFT = _G.CONTROL_MOVE_LEFT
local CONTROL_MOVE_RIGHT = _G.CONTROL_MOVE_RIGHT
local CONTROL_MOVE_UP = _G.CONTROL_MOVE_UP
local CONTROL_PRIMARY = _G.CONTROL_PRIMARY
local CONTROL_SECONDARY = _G.CONTROL_SECONDARY
local TheInput = _G.TheInput
local TheSim = _G.TheSim

--- Debugging
-- @section debugging

local Debug

if GetModConfigData("debug") then
    Debug = require("keepfollowing/debug")
    Debug:DoInit(modname)
    Debug:SetIsEnabled(true)
    Debug:DebugModConfigs()
end

_G.ModKeepFollowingDebug = Debug

local function DebugString(...)
    return Debug and Debug:DebugString(...)
end

local function DebugInit(...)
    return Debug and Debug:DebugInit(...)
end

--- Helpers
-- @section helpers

local function GetKeyFromConfig(config)
    local key = GetModConfigData(config)
    return key and (type(key) == "number" and key or _G[key]) or -1
end

local function IsDST()
    return TheSim:GetGameID() == "DST"
end

local function IsClient()
    return IsDST() and _G.TheNet:GetIsClient()
end

local function IsMoveButton(control)
    return control == CONTROL_MOVE_UP
        or control == CONTROL_MOVE_DOWN
        or control == CONTROL_MOVE_LEFT
        or control == CONTROL_MOVE_RIGHT
end

local function IsOurAction(action)
    return action == ACTION_FOLLOW
        or action == ACTION_PUSH
        or action == ACTION_TENT_FOLLOW
        or action == ACTION_TENT_PUSH
end

--- Configurations
-- @section configurations

local _COMPATIBILITY = GetModConfigData("compatibility")
local _KEY_ACTION = GetKeyFromConfig("key_action")
local _KEY_PUSH = GetKeyFromConfig("key_push")
local _PUSH_WITH_RMB = GetModConfigData("push_with_rmb")

--- Key state
-- @section key-state

-- TheInput:IsKeyDown() reads the raw engine key state, which can remain stuck after the window
-- loses focus. Track the configured keys from key events instead and reset that state on focus
-- changes so a missed key-up cannot keep the action key held down.

local _KEY_ACTION_DOWN = false
local _KEY_EVENTS_SUPPORTED = TheInput ~= nil and TheInput.AddKeyHandler ~= nil
local _KEY_PUSH_DOWN = false

local function IsConfiguredKeyEvent(key, configured)
    if key == nil or configured == nil or configured == -1 then
        return false
    elseif key == configured then
        return true
    elseif configured == _G.KEY_SHIFT then
        return key == _G.KEY_LSHIFT or key == _G.KEY_RSHIFT
    elseif configured == _G.KEY_CTRL then
        return key == _G.KEY_LCTRL or key == _G.KEY_RCTRL
    elseif configured == _G.KEY_ALT then
        return key == _G.KEY_LALT or key == _G.KEY_RALT
    end
    return false
end

local function IsActionKeyDown()
    if _KEY_ACTION == nil or _KEY_ACTION < 0 then
        return false
    elseif _KEY_EVENTS_SUPPORTED then
        return _KEY_ACTION_DOWN
    end
    return TheInput ~= nil and TheInput:IsKeyDown(_KEY_ACTION) or false
end

local function IsPushKeyDown()
    if _KEY_PUSH == nil or _KEY_PUSH < 0 then
        return false
    elseif _KEY_EVENTS_SUPPORTED then
        return _KEY_PUSH_DOWN
    end
    return TheInput ~= nil and TheInput:IsKeyDown(_KEY_PUSH) or false
end

local function ResetKeyStates()
    _KEY_ACTION_DOWN = false
    _KEY_PUSH_DOWN = false
end

if _KEY_EVENTS_SUPPORTED then
    TheInput:AddKeyHandler(function(key, down)
        local is_down = down and true or false
        if IsConfiguredKeyEvent(key, _KEY_ACTION) then
            _KEY_ACTION_DOWN = is_down
        end
        if IsConfiguredKeyEvent(key, _KEY_PUSH) then
            _KEY_PUSH_DOWN = is_down
        end
    end)
end

local function HookFocusEvent(name)
    local original = _G[name]
    _G[name] = function(...)
        ResetKeyStates()
        if original then
            return original(...)
        end
    end
end

HookFocusEvent("OnFocusLost")
HookFocusEvent("OnFocusGained")

--- Actions
-- @section actions

local function AddClientAction(id, str, fn)
    -- Note: Use this function instead of the built-in AddAction. AddAction writes into ACTIONS.
    -- This mod is client-only, and the game numbers a character's inherent actions by walking
    -- pairs(ACTIONS). Those extra keys change that order on the client, so built-in actions show up
    -- on the wrong characters.
    local action = _G.Action()

    action.id = id
    action.str = str
    action.fn = fn
    action.mod_name = modname

    local mod_ids = _G.ACTION_MOD_IDS
    if mod_ids[modname] == nil then
        mod_ids[modname] = {}
    end
    table.insert(mod_ids[modname], action.id)
    action.code = #mod_ids[modname]

    local by_code = _G.MOD_ACTIONS_BY_ACTION_CODE
    if by_code[modname] == nil then
        by_code[modname] = {}
    end
    by_code[modname][action.code] = action

    _G.STRINGS.ACTIONS[action.id] = action.str

    return action
end

local function ActionFollow(act)
    local keepfollowing = Utils.ChainGet(act, "doer", "components", "keepfollowing")
    if keepfollowing and act.doer and act.target then
        keepfollowing:Stop()
        keepfollowing:StartFollowing(act.target)
        return true
    end
    return false
end

local function ActionPush(act)
    local keepfollowing = Utils.ChainGet(act, "doer", "components", "keepfollowing")
    if keepfollowing and act.doer and act.target then
        keepfollowing:Stop()
        keepfollowing:StartPushing(act.target)
        return true
    end
    return false
end

local function ActionTentFollow(act)
    local keepfollowing = Utils.ChainGet(act, "doer", "components", "keepfollowing")
    if keepfollowing and act.doer and act.target then
        local leader = keepfollowing:GetTentSleeper(act.target)
        if leader then
            keepfollowing:Stop()
            keepfollowing:StartFollowing(leader)
            return true
        end
    end
    return false
end

local function ActionTentPush(act)
    local keepfollowing = Utils.ChainGet(act, "doer", "components", "keepfollowing")
    if keepfollowing and act.doer and act.target then
        local leader = keepfollowing:GetTentSleeper(act.target)
        if leader then
            keepfollowing:Stop()
            keepfollowing:StartPushing(leader)
            return true
        end
    end
    return false
end

ACTION_FOLLOW = AddClientAction("MOD_KEEP_FOLLOWING_FOLLOW", "Follow", ActionFollow)
ACTION_PUSH = AddClientAction("MOD_KEEP_FOLLOWING_PUSH", "Push", ActionPush)
ACTION_TENT_FOLLOW =
    AddClientAction("MOD_KEEP_FOLLOWING_TENT_FOLLOW", "Follow player in", ActionTentFollow)
ACTION_TENT_PUSH = AddClientAction(
    "MOD_KEEP_FOLLOWING_TENT_PUSH",
    _PUSH_WITH_RMB and "Push player" or "Push player in",
    ActionTentPush
)

--- Player
-- @section player

local function OnPlayerActivated(player, world)
    ResetKeyStates()
    player:AddComponent("keepfollowing")

    local keepfollowing = player.components.keepfollowing
    if keepfollowing then
        keepfollowing.is_client = IsClient()
        keepfollowing.is_dst = IsDST()
        keepfollowing.is_master_sim = world.ismastersim
        keepfollowing.world = world

        -- GetModConfigData
        local configs = {
            "follow_distance",
            "follow_distance_keeping",
            "follow_method",
            "push_lag_compensation",
            "push_mass_checking",
        }

        for _, config in ipairs(configs) do
            keepfollowing.config[config] = GetModConfigData(config)
        end
    end

    DebugString("Player", player:GetDisplayName(), "activated")
end

local function OnPlayerDeactivated(player)
    ResetKeyStates()
    player:RemoveComponent("keepfollowing")
    DebugString("Player", player:GetDisplayName(), "deactivated")
end

local function AddPlayerPostInit(onActivatedFn, onDeactivatedFn)
    DebugString("Game ID -", TheSim:GetGameID())

    if IsDST() then
        env.AddPrefabPostInit("world", function(world)
            world:ListenForEvent("playeractivated", function(_, player)
                if player == _G.ThePlayer then
                    onActivatedFn(player, world)
                end
            end)

            world:ListenForEvent("playerdeactivated", function(_, player)
                if player == _G.ThePlayer then
                    onDeactivatedFn(player)
                end
            end)
        end)
    else
        env.AddPlayerPostInit(function(player)
            onActivatedFn(player)
        end)
    end

    DebugInit("AddPlayerPostInit")
end

local function PlayerActionPickerPostInit(playeractionpicker, player)
    if player ~= _G.ThePlayer then
        return
    end

    --
    -- Overrides
    --

    local OldDoGetMouseActions = playeractionpicker.DoGetMouseActions
    playeractionpicker.DoGetMouseActions = function(self, position, given_target)
        local lmb, rmb = OldDoGetMouseActions(self, position, given_target)
        if IsActionKeyDown() then
            local keepfollowing = player.components.keepfollowing
            local buffered = self.inst:GetBufferedAction()

            -- We could have used lmb.target. However, the PlayerActionPicker has leftclickoverride
            -- and rightclickoverride so we can't trust that. A good example is Woodie's Weregoose
            -- form which overrides mouse actions.
            local target = TheInput:GetWorldEntityUnderMouse()
            if not target then
                return lmb, rmb
            end

            -- You are probably wondering why we need this check? Isn't it better to just show our
            -- actions without the buffered action check?
            --
            -- There are so many mods out there "in the wild" which also do different in-game
            -- actions and don't bother checking for interruptions in their scheduler tasks
            -- (threads). For example, ActionQueue Reborn will always try to force their action if
            -- entities have already been selected. We can adapt our mod for such cases to improve
            -- compatibility but this is the only bulletproof way to cover the most.
            if
                buffered
                and not IsOurAction(buffered.action)
                and buffered.action ~= ACTIONS.WALKTO
            then
                return lmb, rmb
            end

            if target:HasTag("tent") and target:HasTag("hassleeper") then
                if _PUSH_WITH_RMB then
                    lmb = BufferedAction(player, target, ACTION_TENT_FOLLOW)
                elseif IsPushKeyDown() then
                    lmb = BufferedAction(player, target, ACTION_TENT_PUSH)
                else
                    lmb = BufferedAction(player, target, ACTION_TENT_FOLLOW)
                end
            end

            if keepfollowing:CanBeLeader(target) then
                if _PUSH_WITH_RMB then
                    lmb = BufferedAction(player, target, ACTION_FOLLOW)
                elseif IsPushKeyDown() and keepfollowing:CanBePushed(target) then
                    lmb = BufferedAction(player, target, ACTION_PUSH)
                else
                    lmb = BufferedAction(player, target, ACTION_FOLLOW)
                end
            end

            if _PUSH_WITH_RMB then
                if target:HasTag("tent") and target:HasTag("hassleeper") then
                    rmb = BufferedAction(player, target, ACTION_TENT_PUSH)
                end

                if keepfollowing:CanBeLeader(target) and keepfollowing:CanBePushed(target) then
                    rmb = BufferedAction(player, target, ACTION_PUSH)
                end
            end
        end
        return lmb, rmb
    end

    DebugInit("PlayerActionPickerPostInit")
end

local function PlayerControllerPostInit(playercontroller, player)
    if player ~= _G.ThePlayer then
        return
    end

    --
    -- Helpers
    --

    local function KeepFollowingStop()
        local keepfollowing = player.components.keepfollowing
        if keepfollowing then
            keepfollowing:Stop()
        end
    end

    -- We ignore ActionQueue(DST) mod here intentionally. Our mod won't work with theirs if the same
    -- action key is used. So there is no point to mess with their functions anyway.
    --
    -- From an engineering perspective, the method which ActionQueue(DST) mod uses for overriding
    -- PlayerController:OnControl() should never be used. Technically, we can fix this issue by
    -- either using the same approach or using the global input handler when ActionQueue(DST) mod is
    -- enabled. However, I don't see any valid reason to do that.
    local function ClearActionQueueRebornEntities()
        local actionqueuer = player.components.actionqueuer
        if
            not actionqueuer
            or not actionqueuer.ClearActionThread
            or not actionqueuer.ClearSelectionThread
            or not actionqueuer.ClearSelectedEntities
        then
            return
        end

        actionqueuer:ClearActionThread()
        actionqueuer:ClearSelectionThread()
        actionqueuer:ClearSelectedEntities()
    end

    local function OurMouseAction(act)
        if not act then
            KeepFollowingStop()
            return false
        end

        local action = act.action
        if IsOurAction(action) then
            ClearActionQueueRebornEntities()
            if action.fn(act) then
                return true
            end
        else
            KeepFollowingStop()
        end

        return false
    end

    --
    -- Overrides
    --

    local OldOnControl = playercontroller.OnControl
    playercontroller.OnControl = function(self, control, down)
        if IsMoveButton(control) or control == CONTROL_ACTION then
            KeepFollowingStop()
        end

        if _COMPATIBILITY == "alternative" then
            local is_mouse_action = control == CONTROL_PRIMARY
                or (_PUSH_WITH_RMB and control == CONTROL_SECONDARY)
            if
                is_mouse_action
                and not TheInput:GetHUDEntityUnderMouse()
                and not self:IsAOETargeting()
            then
                local act = control == CONTROL_PRIMARY and self:GetLeftMouseAction()
                    or self:GetRightMouseAction()
                if act and act.action and IsOurAction(act.action) then
                    if down then
                        -- Consume the press locally and start the action immediately.
                        OurMouseAction(act)
                        return
                    else
                        OldOnControl(self, control, down)
                        return
                    end
                end
            end
        end

        OldOnControl(self, control, down)
    end

    if _COMPATIBILITY == "recommended" then
        local OldOnLeftClick = playercontroller.OnLeftClick
        playercontroller.OnLeftClick = function(self, down)
            if not self:IsAOETargeting() and not TheInput:GetHUDEntityUnderMouse() then
                local act = self:GetLeftMouseAction()
                if act and act.action and IsOurAction(act.action) then
                    if down then
                        -- Consume the press locally and start the action immediately.
                        OurMouseAction(act)
                    else
                        OldOnLeftClick(self, false)
                    end
                    return
                end
            end
            OldOnLeftClick(self, down)
        end

        if _PUSH_WITH_RMB then
            local OldOnRightClick = playercontroller.OnRightClick
            playercontroller.OnRightClick = function(self, down)
                if not self:IsAOETargeting() and not TheInput:GetHUDEntityUnderMouse() then
                    local act = self:GetRightMouseAction()
                    if act and act.action and IsOurAction(act.action) then
                        if down then
                            -- Consume the press locally and start the action immediately.
                            OurMouseAction(act)
                        else
                            OldOnRightClick(self, false)
                        end
                        return
                    end
                end
                OldOnRightClick(self, down)
            end
        end
    end

    DebugInit("PlayerControllerPostInit")
end

AddPlayerPostInit(OnPlayerActivated, OnPlayerDeactivated)
AddComponentPostInit("playeractionpicker", PlayerActionPickerPostInit)
AddComponentPostInit("playercontroller", PlayerControllerPostInit)

--- KnownModIndex
-- @section knownmodindex

if GetModConfigData("hide_changelog") then
    Utils.HideChangelog(modname, true)
end
