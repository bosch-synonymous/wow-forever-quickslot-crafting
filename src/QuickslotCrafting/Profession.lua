local _, recipes = ...
local api = C_TradeSkillUI
local show = "TRADE_SKILL_SHOW"
local owned, blocked, opening
local prepared = {}
local hoverFailure
local sourceRevision = 0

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

function recipes.sourceChanging()
    local ok, changing = pcall(api.IsDataSourceChanging)
    if ok and public(changing) then return not not changing end
end

local function localSource()
    if Professions and Professions.InLocalCraftingMode then
        return flag(Professions.InLocalCraftingMode)
    end
    -- The professions addon is load-on-demand, including after a reload.
    local npc, linked = flag(api.IsNPCCrafting), flag(api.IsTradeSkillLinked)
    local guild, member = flag(api.IsTradeSkillGuild), flag(api.IsTradeSkillGuildMember)
    if npc or linked or guild or member then return false end
    if npc == false and linked == false and guild == false and member == false then return true end
end

-- Unknown activity blocks a request, but unlike real work must not poll forever.
local function activity(checkRecasts)
    local casting = UnitCastingInfo("player")
    local channel = UnitChannelInfo("player")
    local targeting = SpellIsTargeting()
    if not public(casting) or not public(channel) or not public(targeting) then return "unknown" end
    if casting or channel or targeting then return "busy" end
    if not checkRecasts then return end
    local ok, remaining = pcall(api.GetRemainingRecasts)
    if not ok or not public(remaining) or type(remaining) ~= "number" then return "unknown" end
    if remaining > 0 then return "busy" end
end

function recipes.craftConflict()
    local state = activity(true)
    if state == "unknown" then return "Cannot check the current cast or batch." end
    if state then return "Finish the current cast, batch or targeting first." end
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

function recipes.loadBlocked()
    if opening then opening.blocked = true end
end

local function loadSkill(skill)
    local ok, frame = pcall(dispatcher)
    if not ok or not frame or not frame.RegisterEvent or not frame.UnregisterEvent
        or flag(frame.IsEventRegistered, frame, show) ~= true then
        return "Cannot identify the profession window handler."
    end
    local removed = pcall(frame.UnregisterEvent, frame, show)
    local attempt, loaded = {}
    if removed and flag(frame.IsEventRegistered, frame, show) == false then
        opening = attempt
        loaded = flag(api.OpenTradeSkill, skill)
        opening = nil
    end
    -- Restore on the same stack, including API errors. Never change the handler.
    if flag(frame.IsEventRegistered, frame, show) ~= true then
        pcall(frame.RegisterEvent, frame, show)
        if flag(frame.IsEventRegistered, frame, show) ~= true then
            blocked = "Could not restore the profession event. Use /reload."
        end
    end
    if visible() then blocked = blocked or "Another handler displayed the profession. Background loading disabled until /reload." end
    if blocked then return blocked, loaded end
    if attempt.blocked then return "WoW blocked the profession load.", loaded end
    if not removed then return "Cannot pause the profession window handler." end
    if not loaded then return "Background profession load failed." end
    return nil, true
end

-- Check the source again before closing and after a close with no return value.
local function ownsSource(token)
    if token ~= owned or visible() then return false end
    local skill, known, counter = recipes.activeProfession()
    if not known then return nil end
    if skill ~= token.skill then return false end
    if token.counter and not counter then return nil end
    if token.counter and counter ~= token.counter then return false end
    return localSource()
end

function recipes.releaseProfession()
    local token = owned
    if not token then return true end
    if visible() then
        owned = nil
        return true
    end
    if InCombatLockdown() then return false end
    local changing = recipes.sourceChanging()
    if changing == nil then return false, "unknown" end
    if changing then return false end
    local matches = ownsSource(token)
    if matches == nil then return false, "unknown" end
    if not matches then
        owned = nil
        return true
    end
    local state = activity(true)
    if state then return false, state end
    local ok = pcall(api.CloseTradeSkill)
    if token ~= owned then return true end
    if not ok or recipes.sourceChanging() ~= false or ownsSource(token) ~= false then return false, "unknown" end
    owned = nil
    return true
end

-- An old timeout must never close the player's window or a newer shortcut.
local function keepForClick(skill, counter)
    local token = {skill = skill, counter = counter}
    owned = token
    local failures = 0
    local function expire()
        if owned ~= token then return end
        if not (token.picker and token.picker:IsShown()) then
            local released, state = recipes.releaseProfession()
            if released then return end
            failures = state == "unknown" and failures + 1 or 0
            if failures >= 3 then
                print("|cffffcf65Quickslot Crafting|r  Could not close the background profession. Open it manually or use /reload.")
                return
            end
        end
        C_Timer.After(2, expire)
    end
    C_Timer.After(4, expire)
    return token
end

function recipes.professionEvent(event)
    if event == show or event == "TRADE_SKILL_CLOSE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGING" then
        sourceRevision = sourceRevision + 1
    end
    if not opening and (event == show or event == "TRADE_SKILL_CLOSE") then owned = nil end
end

function recipes.ownsPicker(session)
    return owned and session and session.token == owned
end

function recipes.prepare(recipe, hover)
    local skill = recipes.profession(recipe)
    local session = {recipe = recipe, skill = skill, open = visible() or false}
    if session.open then return session end
    -- A mouse crossing may start the first load, never switch professions,
    -- extend a previous load or disturb a pending craft.
    if hover and (hoverFailure or prepared[skill] or owned) then return session end
    if not hover then
        if hoverFailure then
            session.loadNote = "Hover loading disabled. " .. hoverFailure
        elseif owned and owned.preloaded and owned.skill == skill then
            session.loadNote = "Load started on hover."
        end
    end
    if blocked or not skill or not GetFramesRegisteredForEvent or not api.OpenTradeSkill
        or not api.CloseTradeSkill or opening or InCombatLockdown() or activity(owned or hover)
        or (ProfessionsFrame and ProfessionsFrame.openRecipeResponse) then
        session.error = blocked or (not skill and "Missing profession ID. Drag the recipe again."
            or "Cannot load a profession right now.")
        return session
    end
    if owned and owned.skill ~= skill and not recipes.releaseProfession() then
        session.error = "Cannot release the current profession yet."
        return session
    end
    local active, known, counter = recipes.activeProfession()
    if not known then
        session.error = "Cannot check the active profession."
        return session
    elseif owned and owned.preloaded and owned.skill == skill and
        (not active or (active ~= skill and api.IsTradeSkillReady and flag(api.IsTradeSkillReady) == false)) then
        -- The initial skill ID may still be zero or stale on mouse-down.
        -- Require a ready, matching local profession on release.
        session.token = owned
        return session
    elseif active then
        if active ~= skill then
            session.activeSkill = active
            session.error = "Another profession is active. Right-click to view this recipe."
            return session
        end
        if not owned or (owned.counter and owned.counter ~= counter) then
            -- A matching profession can already be loaded after a reload or
            -- by another addon. Validate it on use, but never claim or close it.
            if hover then return session end
            if owned and not counter then
                session.error = "Cannot verify the current profession data."
                return session
            end
            owned = nil
            session.existing = {revision = sourceRevision, counter = counter}
            return session
        end
        counter = owned.counter
    else
        local err, loaded = loadSkill(skill)
        if hover and err then hoverFailure = err end
        session.error = err
        if loaded and not visible() then
            -- OpenTradeSkill can expose the new skill ID with a provisional
            -- counter. Bind the counter only once its local list is ready.
            local current, source = recipes.readySource()
            if current == skill then counter = source end
            if err and recipes.activeProfession() == skill then keepForClick(skill, counter) end
        end
        if session.error then return session end
    end
    prepared[skill] = true
    session.token = keepForClick(skill, counter)
    session.token.preloaded = hover
    return session
end

function recipes.craftRequested(session)
    if session.token and session.token == owned then keepForClick(session.skill, owned.counter) end
end

function recipes.readySource()
    if opening or InCombatLockdown() or recipes.sourceChanging() ~= false then return end
    if api.IsTradeSkillReady and not flag(api.IsTradeSkillReady) then return end
    local ownList = localSource()
    if ownList == false then return nil, nil, "Use your own profession to craft this recipe." end
    if not ownList then return nil, nil, "Cannot verify the profession source." end
    local active, known, counter = recipes.activeProfession()
    if not known then return nil, nil, "Cannot check the active profession." end
    if active then prepared[active] = true end
    if owned and owned.skill == active and not owned.counter and not visible() then
        owned.counter = counter
    end
    return active, counter
end

function recipes.ready(session)
    if session.error then return false end
    if session.open then
        if not visible() then return false end
    elseif session.existing then
        if visible() or owned or session.existing.revision ~= sourceRevision then return false end
    elseif not session.token or owned ~= session.token or visible() then
        return false
    end
    local active, counter, reason = recipes.readySource()
    if not active then return false, reason end
    if session.skill and active ~= session.skill then
        session.activeSkill = active
        return false, "Different profession. Right-click to view this recipe."
    end
    if session.existing and session.existing.counter ~= counter then return false end
    if session.token and session.token.counter ~= counter then return false end
    if session.skill then return true end
    return flag(api.IsRecipeInBaseSkillLine, session.recipe.id) == true
end
