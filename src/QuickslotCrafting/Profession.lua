local _, recipes = ...
local api = C_TradeSkillUI
local show = "TRADE_SKILL_SHOW"
local owned, blocked, opening

local function public(value)
    return not issecretvalue or not issecretvalue(value)
end

local function flag(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok and public(value) and type(value) == "boolean" then return value end
end

local function visible()
    return ProfessionsFrame and ProfessionsFrame:IsShown()
end

local function localSource()
    if Professions and Professions.InLocalCraftingMode then
        return flag(Professions.InLocalCraftingMode) == true
    end
    -- The professions addon is load-on-demand, including after a reload.
    return flag(api.IsNPCCrafting) == false and flag(api.IsTradeSkillLinked) == false
        and flag(api.IsTradeSkillGuild) == false and flag(api.IsTradeSkillGuildMember) == false
end

local function busy()
    local casting = UnitCastingInfo("player")
    local channel = UnitChannelInfo("player")
    local targeting = SpellIsTargeting()
    if not public(casting) or not public(channel) or not public(targeting) or casting or channel or targeting then
        return true
    end
    if not owned then return false end
    local ok, remaining = pcall(api.GetRemainingRecasts)
    return not ok or not public(remaining) or type(remaining) ~= "number" or remaining > 0
end

-- Blizzard_Game's anonymous event frame routes the synchronous show event.
-- Match its shared and Camelot registrations, excluding all-event listeners.
-- Leave action buttons, the professions UI and other addons subscribed.
local function dispatcher()
    local match
    for _, frame in ipairs({GetFramesRegisteredForEvent(show)}) do
        if not frame:IsForbidden() and flag(frame.IsEventRegistered, frame, "PLAYER_CAMPING")
            and flag(frame.IsEventRegistered, frame, "DUEL_TO_THE_DEATH_REQUESTED")
            and flag(frame.IsEventRegistered, frame, "AREA_SPIRIT_HEALER_IN_RANGE")
            and flag(frame.IsEventRegistered, frame, "BAG_UPDATE_DELAYED") == false then
            if match then return end
            match = frame
        end
    end
    return match
end

local function loadSkill(skill)
    local ok, frame = pcall(dispatcher)
    if not ok or not frame or not frame.RegisterEvent or not frame.UnregisterEvent
        or flag(frame.IsEventRegistered, frame, show) ~= true then
        return "Cannot identify the profession window handler."
    end
    opening = true
    local removed = pcall(frame.UnregisterEvent, frame, show)
    local loaded = removed and flag(frame.IsEventRegistered, frame, show) == false
        and flag(api.OpenTradeSkill, skill)
    -- Restore on the same stack, including API errors. Never change the handler.
    if flag(frame.IsEventRegistered, frame, show) ~= true then
        pcall(frame.RegisterEvent, frame, show)
        if flag(frame.IsEventRegistered, frame, show) ~= true then
            blocked = "Could not restore the profession event. Use /reload."
        end
    end
    opening = nil
    if visible() then blocked = "Another handler displayed the profession. Background loading disabled until /reload." end
    if blocked then return blocked end
    if not removed then return "Cannot pause the profession window handler." end
    if not loaded then return "Background profession load failed." end
end

function recipes.releaseProfession()
    if not owned then return true end
    if visible() then
        owned = nil
        return true
    end
    if InCombatLockdown() or api.IsDataSourceChanging() then return false end
    if recipes.activeProfession() ~= owned.skill or not localSource() then
        owned = nil
        return true
    end
    if busy() then return false end
    owned = nil
    return pcall(api.CloseTradeSkill)
end

-- An old timeout must never close the player's window or a newer shortcut.
local function keepForClick(skill)
    local token = {skill = skill}
    owned = token
    local function expire()
        if owned ~= token then return end
        if (token.picker and token.picker:IsShown())
            or not recipes.releaseProfession() then
            C_Timer.After(2, expire)
        end
    end
    C_Timer.After(4, expire)
    return token
end

function recipes.professionEvent(event)
    if not opening and (event == show or event == "TRADE_SKILL_CLOSE") then owned = nil end
end

function recipes.ownsPicker(session)
    return owned and session and session.token == owned
end

function recipes.prepare(recipe)
    local skill = recipes.profession(recipe)
    local session = {recipe = recipe, skill = skill, open = visible() or false}
    if session.open then return session end
    if blocked or not skill or not GetFramesRegisteredForEvent or not api.OpenTradeSkill
        or not api.CloseTradeSkill or opening or InCombatLockdown() or busy()
        or (ProfessionsFrame and ProfessionsFrame.openRecipeResponse) then
        session.error = blocked or (not skill and "Missing profession ID. Drag the recipe again."
            or "Cannot load a profession right now.")
        return session
    end
    if owned and owned.skill ~= skill then recipes.releaseProfession() end
    if not owned or recipes.activeProfession() ~= skill then
        if recipes.activeProfession() then
            session.error = "Another profession is active. Right-click to view this recipe."
        else
            session.error = loadSkill(skill)
        end
        if session.error then return session end
    end
    session.token = keepForClick(skill)
    return session
end

function recipes.craftRequested(session)
    if session.token and session.token == owned then keepForClick(session.skill) end
end

function recipes.ready(session)
    if session.error or api.IsDataSourceChanging() or not localSource() then return false end
    if session.open then
        if not visible() then return false end
    elseif not session.token or owned ~= session.token or visible() then
        return false
    end
    if api.IsTradeSkillReady and not flag(api.IsTradeSkillReady) then return false end
    local active = recipes.activeProfession()
    if active and session.skill then return active == session.skill end
    return flag(api.IsRecipeInBaseSkillLine, session.recipe.id) == true
end
