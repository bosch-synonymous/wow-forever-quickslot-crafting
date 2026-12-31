local addon, recipes = ...
local events = CreateFrame("Frame")
local db, bar, page, ghost, dragging, last, hintShown, dragFailure
local version = "0.1.4"
local slots, hooked, pins = {}, {}, {}
local refreshPins, lastDrop, picker

local function message(text)
    print("|cffffcf65Quickslot Crafting|r  " .. text)
end

local function editing()
    return page ~= nil and page:IsVisible() and not InCombatLockdown()
end

local function cursorKind()
    local ok, kind = pcall(GetCursorInfo)
    if not ok or (issecretvalue and issecretvalue(kind)) then return "unavailable" end
    return kind
end

local function countLabel(recipe, count)
    if recipe.kind == "choose" then return "..." end
    if not next(recipe.cost) then return "" end
    if not count then return "?" end
    return count > 9999 and "9999+" or tostring(count)
end

local function paint(button, recipe)
    local count = recipes.count(recipe)
    button.icon:SetTexture(recipes.icon(recipe))
    button.icon:SetDesaturated(count == 0)
    button.icon:SetAlpha(count == 0 and 0.35 or 1)
    button.count:SetText(countLabel(recipe, count))
end

-- Read Blizzard's active page and occupancy without modifying the secure button.
local function emptyAction(target)
    if not target or not target:IsVisible() or not C_ActionBar or not C_ActionBar.HasAction then return end
    local id = target.action
    if not recipes.actionID(id) then return end
    local ok, used = pcall(C_ActionBar.HasAction, id)
    if not ok or (issecretvalue and issecretvalue(used)) or used ~= false then return end
    return id
end

local function pinsAllowed()
    return not InCombatLockdown() and not cursorKind()
        and not (EditModeManagerFrame and EditModeManagerFrame:IsShown())
        and not (KeybindFrames_InQuickKeybindMode and KeybindFrames_InQuickKeybindMode())
end

local function assigned(button)
    if not button.pinID then return db.showBar and db.slots[button:GetID()] end
    local pin = db.pins[button.pinID]
    if pin and pinsAllowed() and emptyAction(_G[pin.target]) == button.pinID then
        return pin.recipe
    end
end

local function closePicker()
    local current = picker
    picker = nil
    if current and StackSplitFrame.owner == current.button and StackSplitFrame:IsShown() then
        StackSplitFrame:Hide()
    end
end

local function refresh()
    refreshPins(true)
    if not db.showBar then
        bar:Hide()
        return
    end
    local edit = editing()
    local visible = edit
    for i, button in ipairs(slots) do
        local recipe = db.slots[i]
        button:SetShown(edit or recipe ~= nil)
        if recipe then
            visible = true
            paint(button, recipe)
        else
            button.icon:SetTexture(nil)
            button.count:SetText("")
        end
        button.plus:SetShown(recipe == nil)
    end
    bar:SetFrameStrata(edit and "DIALOG" or "MEDIUM")
    bar:SetShown(visible or false)
end

local function openRecipe(recipe)
    if not ProfessionsUtil or not ProfessionsUtil.OpenProfessionFrameToRecipe
        or not ProfessionsUtil.OpenProfessionFrameToRecipe(recipe.id) then
        message("Open your profession to view " .. recipe.name .. ".")
    end
end

local function requestCraft(button, recipe, quantity)
    if InCombatLockdown() or dragging or cursorKind() or assigned(button) ~= recipe then return end
    if C_TradeSkillUI.IsDataSourceChanging() or (editing() and not Professions.InLocalCraftingMode()) then
        message("Wait for your own profession to finish loading.")
        return
    end
    if recipe.kind == "choose" then
        openRecipe(recipe)
        return
    end
    local count = recipes.count(recipe)
    if next(recipe.cost) and (not count or count < (quantity or 1)) then
        refresh()
        message(count and "Not enough materials in your bags." or "Bag counts are unavailable.")
        return
    end
    if quantity ~= 1 and not recipes.canBatch(recipe) then
        message("Batch crafting is unavailable for this recipe. Left-click to craft once.")
        return
    end
    if not quantity then
        if not StackSplitFrame or not StackSplitFrame.OpenStackSplitFrame then
            message("The quantity picker is unavailable.")
            return
        end
        if StackSplitFrame:IsShown() then
            message("Finish the open quantity selection first.")
            return
        end
        local session = {button = button, maximum = count}
        picker = session
        -- Blizzard hides its picker before calling the owner's SplitStack on OK.
        button.SplitStack = function(owner, amount)
            if picker ~= session or owner ~= button or StackSplitFrame.owner ~= button then return end
            picker = nil
            if (issecretvalue and issecretvalue(amount)) or type(amount) ~= "number"
                or amount < 1 or amount > session.maximum or amount ~= math.floor(amount) then return end
            requestCraft(button, recipe, amount)
        end
        GameTooltip:Hide()
        StackSplitFrame:OpenStackSplitFrame(count, button, "BOTTOM", "TOP")
        return
    end
    -- As in Blizzard's CreateInternal, an enchant without an allocated target uses
    -- CraftRecipe. The player picks the item and handles replacement prompts.
    local attempt = { recipe = recipe, open = editing(), state = "waiting for craft start", waiting = true }
    last, lastDrop = attempt, nil
    if not pcall(C_TradeSkillUI.CraftRecipe, recipe.id, quantity) then
        attempt.waiting = false
        attempt.state = "craft request failed"
        message("Could not start " .. recipe.name .. ". Right-click to open the recipe.")
    elseif attempt.waiting then
        C_Timer.After(1.5, function()
            if last ~= attempt or not attempt.waiting then return end
            attempt.waiting = false
            if recipe.kind == "enchant" then
                attempt.state = "enchant requested, check the targeting cursor"
                return
            end
            attempt.state = "no craft start observed"
            if not hintShown and not attempt.open and not editing() and assigned(button) == recipe then
                hintShown = true
                message("If the craft didn't start, right-click the slot to open the recipe, then left-click again.")
            end
        end)
    end
end

local function click(button, mouse)
    if InCombatLockdown() or dragging or cursorKind() then return end
    local recipe = assigned(button)
    if not recipe then return end
    closePicker()
    if mouse == "RightButton" then
        openRecipe(recipe)
    elseif IsShiftKeyDown() then
        requestCraft(button, recipe)
    else
        requestCraft(button, recipe, 1)
    end
end

local function tooltip(button)
    local recipe = assigned(button)
    if button.pinID and not recipe then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(recipe and recipe.name or "Quickslot Crafting")
    if recipe then
        if recipe.kind == "choose" then
            GameTooltip:AddLine("Click to choose inputs in your profession window.")
        else
            if next(recipe.cost) then
                GameTooltip:AddLine("Crafts from bags  " .. (recipes.count(recipe) or "?"), 1, 1, 1)
            end
            GameTooltip:AddLine(recipe.kind == "enchant" and "Left-click, then choose an item to enchant."
                or "Left-click to craft once")
            if recipes.canBatch(recipe) then GameTooltip:AddLine("Shift-left-click to choose quantity") end
            GameTooltip:AddLine("Right-click to open recipe")
        end
    else
        GameTooltip:AddLine("Drag a learned recipe or its result icon here.")
    end
    GameTooltip:Show()
end

local function cancel()
    dragging = nil
    ghost:Hide()
end

local function dragShortcut(button)
    if not IsShiftKeyDown() or InCombatLockdown() or dragging or cursorKind() then return end
    local recipe = assigned(button)
    if not recipe then return end
    closePicker()
    GameTooltip:Hide()
    dragging = {source = button, recipe = recipe, removing = true}
    ghost.icon:SetTexture(recipes.icon(recipe))
    ghost.plus:Hide()
    ghost:Show()
end

local function releaseShortcut(button)
    if not dragging or not dragging.removing or dragging.source ~= button then return end
    local recipe = dragging.recipe
    cancel()
    if InCombatLockdown() or cursorKind() or button:IsMouseOver() or assigned(button) ~= recipe then return end
    if button.pinID then
        db.pins[button.pinID] = nil
        button:Hide()
    else
        db.slots[button:GetID()] = nil
    end
    lastDrop = nil
    refresh()
end

local function dropTarget(source)
    if db.showBar then
        for i, button in ipairs(slots) do
            if button:IsVisible() and button:IsMouseOver() then return i end
        end
    end
    if not pinsAllowed() then return end
    -- During a drag the source may retain mouse capture. Test the actual cursor
    -- against the destination, independently of the offset preview texture.
    local foci = GetMouseFoci and GetMouseFoci()
    local focus = foci and foci[1]
    for name in pairs(recipes.targets) do
        local target = _G[name]
        if target and target:IsVisible() and target:IsMouseOver() then
            local id = target.action
            if not focus or focus == source or focus == target or focus == target.container or
                (recipes.actionID(id) and focus == pins[id]) then
                return name, emptyAction(target)
            end
            return nil, nil, "Drop blocked by another window over " .. name .. "."
        end
    end
end

local function drop(source)
    if not dragging or source ~= dragging.source then return end
    local recipe = dragging.recipe
    cancel()
    if not editing() or cursorKind() then return end
    local target, id, reason = dropTarget(source)
    if type(target) == "number" then
        db.slots[target] = recipe
        lastDrop = recipe.name .. " on crafting slot " .. target
        refresh()
    elseif id then
        db.pins[id] = { target = target, recipe = recipe }
        lastDrop = recipe.name .. " on " .. target .. " (action " .. id .. ")"
        refreshPins(true)
    else
        lastDrop = reason or target and "That action button is occupied or unavailable. Use an empty slot."
            or "No slot under the cursor. Drop on an empty Blizzard button or use /qsc bar to toggle the recipe bar."
        if target then message(lastDrop) end
    end
end

local function startDrag(source)
    if not editing() or cursorKind() or C_TradeSkillUI.IsDataSourceChanging()
        or not Professions.InLocalCraftingMode() then return end
    closePicker()
    local stage = "reading the recipe row"
    local ok, recipe, reason = pcall(function()
        local info
        if source == page.SchematicForm.OutputIcon then
            stage = "reading the selected recipe"
            info = page.SchematicForm:GetRecipeInfo()
        else
            info = recipes.rowInfo(source)
            if not info then return nil, "Recipe row unavailable." end
            stage = "checking the learned rank"
            info = Professions.GetHighestLearnedRecipe(info)
            if not info then return nil, "Choose a learned recipe." end
        end
        stage = "reading the recipe details"
        return recipes.capture(info)
    end)
    if not ok or not recipe then
        if not ok then
            reason = "Error " .. stage
            if (not issecretvalue or not issecretvalue(recipe)) and type(recipe) == "string" then
                local location = recipe:match("(%a+%.lua:%d+)")
                if location then reason = reason .. " (" .. location .. ")" end
            end
        end
        if dragFailure ~= reason then
            dragFailure = reason
            message(version .. "  " .. reason)
        end
        return
    end
    dragFailure = nil
    if IsAltKeyDown() then
        -- Experimental native drop. Blizzard alone decides if the spell can go on a bar.
        if not C_Spell or not C_Spell.PickupSpell or not pcall(C_Spell.PickupSpell, recipe.id)
            or cursorKind() ~= "spell" then
            message("WoW didn't pick up this recipe as a spell. Drag without Alt to the crafting bar.")
        end
        return
    end
    lastDrop = "Dragging " .. recipe.name .. ". No drop recorded."
    dragging = { source = source, recipe = recipe, previewTime = 0.05 }
    ghost.icon:SetTexture(recipes.icon(recipe))
    ghost.plus:Hide()
    ghost:Show()
end

local function hookSource(source)
    if hooked[source] or source:GetScript("OnDragStart") or source:GetScript("OnDragStop") then return end
    hooked[source] = true
    source:RegisterForDrag("LeftButton")
    source:HookScript("OnDragStart", startDrag)
    source:HookScript("OnDragStop", drop)
    source:HookScript("OnHide", function(self)
        if dragging and dragging.source == self then cancel() end
    end)
end

local function hookRow(row)
    if InCombatLockdown() or not row.GetElementData then return end
    if recipes.rowInfo(row) then hookSource(row) end
end

local function attach()
    if not db or InCombatLockdown() or not ProfessionsFrame then return end
    local crafting = ProfessionsFrame.CraftingPage
    if not crafting then return end
    local box = crafting.RecipeList.ScrollBox
    if not page then
        page = crafting
        page:HookScript("OnShow", refresh)
        page:HookScript("OnHide", function() cancel() refresh() end)
        hookSource(page.SchematicForm.OutputIcon)
        ScrollUtil.AddInitializedFrameCallback(box, function(_, row) hookRow(row) end, events)
    end
    box:ForEachFrame(hookRow)
end

local function position()
    bar:ClearAllPoints()
    local x, y = db.x, db.y
    if type(x) == "number" and math.abs(x) <= 32768 and type(y) == "number" and math.abs(y) <= 32768 then
        bar:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
    else
        bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 160)
    end
end

local function styleButton(b)
    local edge = b:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(0.56, 0.42, 0.22, 0.95)
    local bg = b:CreateTexture(nil, "BORDER")
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(0.06, 0.045, 0.03, 0.97)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(bg)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.plus = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    b.plus:SetPoint("CENTER")
    b.plus:SetText("+")
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", dragShortcut)
    b:SetScript("OnDragStop", releaseShortcut)
    b:SetScript("OnHide", function(self)
        if picker and picker.button == self then closePicker() end
        if dragging and dragging.source == self then cancel() end
    end)
    b:SetScript("OnClick", click)
    b:SetScript("OnEnter", tooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function coordinate(n)
    return (not issecretvalue or not issecretvalue(n)) and type(n) == "number" and math.abs(n) < 1000000
end

-- Copy screen geometry. No native parent, anchor, click hook or attribute write.
local function alignPin(id, target, repaint)
    local x, y = target:GetCenter()
    local w, h = target:GetSize()
    local scale, root = target:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if not coordinate(x) or not coordinate(y) or not coordinate(w) or not coordinate(h)
        or not coordinate(scale) or not coordinate(root) or math.min(w, h, scale, root) <= 0 then return end
    local ratio = scale / root
    x, y, w, h = x * ratio, y * ratio, w * ratio, h * ratio
    local button = pins[id]
    if not button then
        button = CreateFrame("Button", nil, UIParent)
        pins[id] = button
        button.pinID = id
        button:SetFrameStrata("MEDIUM")
        styleButton(button)
        button.plus:Hide()
        button:Hide()
    end
    if button.x ~= x or button.y ~= y or button.w ~= w or button.h ~= h then
        button:ClearAllPoints()
        button:SetSize(w, h)
        button:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
        button.x, button.y, button.w, button.h = x, y, w, h
    end
    local level = target:GetFrameLevel()
    if not coordinate(level) then return end
    level = level + 2
    if button:GetFrameLevel() ~= level then button:SetFrameLevel(level) end
    if repaint or not button:IsShown() then paint(button, db.pins[id].recipe) end
    if not button:IsShown() then button:Show() end
    return true
end

local elapsed = 0
local function followBars(_, delta)
    elapsed = elapsed + delta
    if elapsed < 0.2 then return end
    elapsed = 0
    refreshPins(false)
end

refreshPins = function(repaint)
    local active = next(db.pins) ~= nil and not InCombatLockdown()
    local allowed = active and pinsAllowed()
    for id, pin in pairs(db.pins) do
        local target = _G[pin.target]
        local shown = allowed and emptyAction(target) == id and alignPin(id, target, repaint)
        if not shown and pins[id] and pins[id]:IsShown() then pins[id]:Hide() end
    end
    local update = active and followBars or nil
    if events:GetScript("OnUpdate") ~= update then events:SetScript("OnUpdate", update) end
end

local function build()
    bar = CreateFrame("Frame", nil, UIParent)
    bar:SetSize(178, 42)
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    position()
    local grip = CreateFrame("Button", nil, bar)
    grip:SetSize(17, 38)
    grip:SetPoint("LEFT")
    for offset = -2, 2, 4 do
        local line = grip:CreateTexture(nil, "ARTWORK")
        line:SetSize(2, 24)
        line:SetPoint("CENTER", offset, 0)
        line:SetColorTexture(0.95, 0.77, 0.44, 0.85)
    end
    grip:RegisterForDrag("LeftButton")
    grip:SetScript("OnDragStart", function() bar:StartMoving() end)
    grip:SetScript("OnDragStop", function()
        bar:StopMovingOrSizing()
        db.x, db.y = bar:GetCenter()
    end)
    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Drag to move Quickslot Crafting")
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() GameTooltip:Hide() end)

    for i = 1, 4 do
        local b = CreateFrame("Button", nil, bar)
        slots[i] = b
        b:SetID(i)
        b:SetSize(38, 38)
        b:SetPoint("LEFT", 17 + (i - 1) * 41, 0)
        styleButton(b)
    end

    ghost = CreateFrame("Frame", nil, UIParent)
    ghost:Hide()
    ghost:SetSize(32, 32)
    ghost:SetFrameStrata("TOOLTIP")
    ghost.icon = ghost:CreateTexture(nil, "ARTWORK")
    ghost.icon:SetAllPoints()
    ghost.icon:SetAlpha(0.8)
    ghost.plus = ghost:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    ghost.plus:SetPoint("BOTTOMRIGHT", 2, -2)
    ghost.plus:SetText("|cff44ff66+|r")
    ghost:SetScript("OnUpdate", function(self, delta)
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 5, y / scale - 5)
        if dragging.removing then return end
        dragging.previewTime = dragging.previewTime + delta
        if dragging.previewTime >= 0.05 then
            dragging.previewTime = 0
            local target, id = dropTarget(dragging.source)
            self.plus:SetShown(type(target) == "number" or id ~= nil)
        end
    end)
end

local barSettingKey = "QuickslotCrafting_ShowRecipeBar"
local barSetting

local function setBar(enabled)
    if type(enabled) ~= "boolean" or enabled == db.showBar then return end
    db.showBar = enabled
    refresh()
end

local function registerSettings()
    if not Settings or not Settings.RegisterVerticalLayoutCategory or not Settings.RegisterProxySetting
        or not Settings.CreateCheckbox or not Settings.RegisterAddOnCategory then return end
    local category = Settings.RegisterVerticalLayoutCategory("Quickslot Crafting")
    barSetting = Settings.RegisterProxySetting(category, barSettingKey, "boolean",
        "Show separate recipe bar", false, function() return db.showBar end, setBar)
    Settings.CreateCheckbox(category, barSetting,
        "Show four movable crafting slots for this character. Hiding the bar keeps its recipes and position. Blizzard action bar shortcuts work either way.")
    Settings.RegisterAddOnCategory(category)
end

local function command(arg)
    arg = arg:lower():match("^%s*(.-)%s*$")
    if arg == "bar" or arg == "bar on" or arg == "bar off" then
        setBar(arg == "bar on" or (arg == "bar" and not db.showBar))
        if barSetting and Settings.NotifyUpdate then Settings.NotifyUpdate(barSettingKey) end
        message(db.showBar and "Recipe bar enabled. Open a crafting profession to see empty slots."
            or "Recipe bar hidden. Use /qsc bar to show it again.")
    elseif arg == "reset" then
        db.x, db.y = nil, nil
        position()
    elseif dragFailure then
        message(version .. "  " .. dragFailure)
    elseif lastDrop then
        message(version .. "  " .. lastDrop)
    elseif last then
        message(("%s  %s (%d), crafting page %s, %s."):format(version, last.recipe.name,
            last.recipe.id, last.open and "open" or "closed", last.state))
    else
        message(version .. "  Drag a recipe to an empty Blizzard action button. /qsc bar toggles the separate recipe bar. /qsc reset resets its position.")
    end
end

events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, arg)
    if event == "ADDON_LOADED" then
        if arg == addon then
            db = recipes.load(QuickslotCraftingDB)
            if not db then
                message("Unrecognised saved data. Slots left unchanged.")
                return
            end
            QuickslotCraftingDB = db
            build()
            SLASH_QUICKSLOTCRAFTING1 = "/qsc"
            SlashCmdList.QUICKSLOTCRAFTING = command
            registerSettings()
            for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED",
                "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "TRADE_SKILL_CRAFT_BEGIN",
                "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "CURSOR_CHANGED",
                "UPDATE_BONUS_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR",
                "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_DATA_SOURCE_CHANGING" }) do
                self:RegisterEvent(name)
            end
        elseif arg ~= "Blizzard_Professions" or not db then
            return
        end
        attach()
    elseif event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED"
        or event == "CURSOR_CHANGED" or event == "UPDATE_BONUS_ACTIONBAR"
        or event == "UPDATE_OVERRIDE_ACTIONBAR" then
        if next(db.pins) then refreshPins(false) end
        return
    elseif event == "TRADE_SKILL_CRAFT_BEGIN" then
        if last and last.waiting and recipes.sameID(arg, last.recipe) then
            last.waiting, last.state = false, "craft start observed"
        end
        return
    elseif event == "PLAYER_REGEN_DISABLED" or event == "TRADE_SKILL_CLOSE"
        or event == "TRADE_SKILL_DATA_SOURCE_CHANGING" then
        closePicker()
        cancel()
    elseif event ~= "BAG_UPDATE_DELAYED" then
        attach()
    end
    refresh()
end)
