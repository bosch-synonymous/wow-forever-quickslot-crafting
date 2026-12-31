local _, recipes = ...

local function public(value)
    return not issecretvalue or not issecretvalue(value)
end

local function readable(value)
    return public(value) and type(value) == "table" and (not canaccesstable or canaccesstable(value))
end

local function integer(value, minimum)
    return public(value) and type(value) == "number" and value >= minimum
        and value <= 2147483647 and value == math.floor(value)
end

local function valid(recipe)
    if not readable(recipe) or not integer(recipe.id, 1) or not public(recipe.output)
        or (recipe.output ~= nil and not integer(recipe.output, 1))
        or (recipe.canCreateMultiple ~= nil and type(recipe.canCreateMultiple) ~= "boolean")
        or not public(recipe.kind) or not integer(recipe.icon, 1) or not public(recipe.name) or type(recipe.name) ~= "string"
        or recipe.name == "" or not readable(recipe.cost) then
        return false
    end
    if recipe.kind == nil then
        -- 0.1.0 slots always represented an item with at least one material.
        if not recipe.output or not next(recipe.cost) then return false end
    elseif recipe.kind ~= "item" and recipe.kind ~= "enchant" and recipe.kind ~= "choose" then
        return false
    end
    for item, amount in pairs(recipe.cost) do
        if not integer(item, 1) or not integer(amount, 1) then return false end
    end
    return true
end

-- Return "choose" when only the profession UI can resolve the required inputs.
-- Unreadable inputs instead cancel the drop, preserving the previous shortcut.
local function fixedCost(slots)
    local cost = {}
    for index, slot in ipairs(slots) do
        local label = "Ingredient " .. index .. " "
        if not readable(slot) or not integer(slot.reagentType, 0) then
            return nil, label .. "has no readable type."
        end
        -- Blizzard's GetCraftableCount includes all Basic slots. The required
        -- flag is used separately for modifying slots.
        if slot.reagentType == Enum.CraftingReagentType.Basic then
            if not readable(slot.reagents) then return nil, label .. "has no item list." end
            if #slot.reagents > 1 then return "choose" end
            local reagent = slot.reagents[1]
            if not readable(reagent) or not public(reagent.itemID) then return nil, label .. "is unavailable." end
            local id, amount = reagent.itemID, slot.quantityRequired
            if not id and integer(reagent.currencyID, 1) then return "choose" end
            if not integer(id, 1) then return nil, label .. "has no item ID." end
            local overrides = slot.variableQuantities
            if not public(overrides) or (overrides ~= nil and not readable(overrides)) then
                return nil, label .. "has unreadable quantities."
            end
            for _, override in ipairs(overrides or {}) do
                if not readable(override) or not readable(override.reagent)
                    or not integer(override.reagent.itemID, 1) then return nil, label .. "has an invalid override." end
                if override.reagent.itemID == id then
                    amount = override.quantity
                    break
                end
            end
            if not integer(amount, 1) then return nil, label .. "has no usable quantity." end
            cost[id] = (cost[id] or 0) + amount
        elseif not public(slot.required) or type(slot.required) ~= "boolean" then
            return nil, label .. "has an unknown requirement."
        elseif slot.required then
            return "choose"
        end
    end
    return cost
end

-- Only regular player action buttons. Stance, pet and special bars are separate.
recipes.targets = {}
for _, prefix in ipairs({ "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarRightButton", "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }) do
    for i = 1, 12 do recipes.targets[prefix .. i] = true end
end

function recipes.actionID(id)
    return integer(id, 1) and id <= 180
end

-- A slot stores a recipe and its fixed costs. Bag contents are always read live.
function recipes.load(db)
    if db == nil then return { version = 1, slots = {}, pins = {}, showBar = false } end
    if type(db) ~= "table" or db.version ~= 1 or type(db.slots) ~= "table" then return end
    if db.showBar ~= nil and type(db.showBar) ~= "boolean" then return end
    for i, recipe in pairs(db.slots) do
        if not integer(i, 1) or i > 4 or not valid(recipe) then return end
    end
    if db.pins == nil then db.pins = {} end
    if type(db.pins) ~= "table" then return end
    for id, pin in pairs(db.pins) do
        if not recipes.actionID(id) or type(pin) ~= "table" or not recipes.targets[pin.target]
            or not valid(pin.recipe) then return end
    end
    -- Preserve a populated bar on upgrade. Action bar shortcuts are independent.
    if db.showBar == nil then db.showBar = next(db.slots) ~= nil end
    return db
end

function recipes.rowInfo(row)
    local node = row:GetElementData()
    if not readable(node) or not readable(node.data) then return end
    local info = node.data.recipeInfo
    if not readable(info) or not integer(info.recipeID, 1) then return end
    return info
end

local function professionID(info)
    if not readable(info) then return end
    if not public(info.parentProfessionID) then return end
    if integer(info.parentProfessionID, 1) then return info.parentProfessionID end
    if integer(info.professionID, 1) then return info.professionID end
end

-- Capture the base skill while dragging. Older shortcuts only have a recipe ID.
function recipes.profession(recipe)
    if integer(recipe.skillLine, 1) then return recipe.skillLine end
    if C_TradeSkillUI.GetTradeSkillLineForRecipe then
        local ok, line, _, parent = pcall(C_TradeSkillUI.GetTradeSkillLineForRecipe, recipe.id)
        if ok and integer(parent, 1) then return parent end
        if ok and integer(line, 1) then return line end
    end
    local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, recipe.id)
    if ok then return professionID(info) end
end

-- An unreadable source is not evidence that the player has no profession open.
function recipes.activeProfession()
    local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    if not ok or not readable(info) or not public(info.parentProfessionID)
        or not integer(info.professionID, 0) then return nil, false end
    local skill = professionID(info)
    if not skill then return nil, true end
    if not public(info.sourceCounter) then return nil, false end
    return skill, true, integer(info.sourceCounter, 0) and info.sourceCounter or nil
end

-- Keep validation lifetime separate from the per-character saved recipes.
local checked = setmetatable({}, {__mode = "k"})

function recipes.capture(info)
    if not readable(info) or not integer(info.recipeID, 1) then return nil, "No recipe ID at drag start." end
    if not public(info.learned) or info.learned ~= true then return nil, "Choose a learned recipe." end
    if not public(info.disabled) or info.disabled then return nil, "This recipe is disabled." end
    if not public(info.supportsQualities) or not public(info.isRecraft) or info.isRecraft
        or not public(info.isDummyRecipe) or info.isDummyRecipe then return nil, "Choose an ordinary crafting recipe." end

    local schematic = C_TradeSkillUI.GetRecipeSchematic(info.recipeID, false)
    if not readable(schematic) then return nil, "Recipe details aren't available yet." end
    if not public(schematic.recipeID) or (schematic.recipeID ~= nil and schematic.recipeID ~= info.recipeID) then
        return nil, "The recipe details have a different ID."
    end
    if not integer(schematic.recipeType, 1) then return nil, "No readable recipe type." end
    if not public(schematic.isRecraft) or schematic.isRecraft then return nil, "Recrafts require the profession window." end
    if not readable(schematic.reagentSlotSchematics) then return nil, "Ingredient list unavailable." end
    if not public(schematic.name) or not public(schematic.icon) then return nil, "Recipe display data unavailable." end

    local types = Enum.TradeskillRecipeType
    local recipe = { id = info.recipeID, name = schematic.name, icon = schematic.icon, cost = {} }
    if not public(info.canCreateMultiple) then return nil, "Craft quantity unavailable." end
    recipe.canCreateMultiple = info.canCreateMultiple
    if type(recipe.name) ~= "string" or recipe.name == "" then recipe.name = info.name end
    if schematic.recipeType == types.Item then
        recipe.kind = "item"
        if not public(schematic.outputItemID) then return nil, "Output item unavailable." end
        if schematic.outputItemID and schematic.outputItemID ~= 0 then
            recipe.output = schematic.outputItemID
        end
    elseif schematic.recipeType == types.Enchant then
        recipe.kind = "enchant"
    elseif schematic.recipeType == types.Salvage then
        recipe.kind = "choose"
    else
        return nil, "This entry isn't a crafting recipe."
    end

    -- The native form gets the displayed icon from output data, independently
    -- of the schematic's icon. Missing art must not block a learned recipe.
    if (not recipe.output or not integer(recipe.icon, 1)) and C_TradeSkillUI.GetRecipeOutputItemData then
        local ok, result = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipe.id)
        if ok and readable(result) then
            if recipe.kind == "item" and not recipe.output and integer(result.itemID, 1) then
                recipe.output = result.itemID
            end
            if integer(result.icon, 1) then recipe.icon = result.icon end
        end
    end
    if not integer(recipe.icon, 1) then
        recipe.icon = integer(info.icon, 1) and info.icon or 134400
    end

    if info.supportsQualities or recipe.kind == "choose" then
        recipe.kind = "choose"
    else
        local cost, reason = fixedCost(schematic.reagentSlotSchematics)
        if not cost then return nil, reason end
        if cost == "choose" then
            recipe.kind = "choose"
        else
            recipe.cost = cost
        end
    end
    if valid(recipe) then
        recipe.skillLine = recipes.activeProfession() or recipes.profession(recipe)
        checked[recipe] = true
        return recipe
    end
    return nil, "Incomplete recipe name, output or ingredient data."
end

local function sameCost(a, b)
    for item, amount in pairs(a) do
        if b[item] ~= amount then return false end
    end
    for item in pairs(b) do
        if not a[item] then return false end
    end
    return true
end

-- Only call with the matching local profession ready. Refresh every copy in
-- place, so a pending click still refers to the original slot assignment.
function recipes.revalidate(db, recipe)
    local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipe.id)
    if not ok or not readable(info) or not public(info.recipeID) or info.recipeID ~= recipe.id then
        return "Recipe information is unavailable."
    end
    if not public(info.craftable) then return "Recipe information is unavailable." end
    local success, fresh, reason = pcall(recipes.capture, info)
    if not success then return "Could not read the recipe details." end
    if not fresh then return reason end
    local changed = false
    local function update(saved)
        if saved.id ~= recipe.id then return end
        checked[saved] = true
        if not sameCost(saved.cost, fresh.cost) or (saved.kind or "item") ~= fresh.kind then
            saved.cost, saved.kind = fresh.cost, fresh.kind
            changed = true
        end
        if fresh.canCreateMultiple ~= nil and saved.canCreateMultiple ~= fresh.canCreateMultiple then
            saved.canCreateMultiple = fresh.canCreateMultiple
            changed = true
        end
    end
    for _, saved in pairs(db.slots) do update(saved) end
    for _, pin in pairs(db.pins) do update(pin.recipe) end
    if info.craftable == false then return "This recipe cannot be crafted right now.", changed end
    return nil, changed
end

-- Refresh saved costs once when this profession becomes available after login.
-- A click and a confirmation always validate again, even after this pass.
function recipes.refreshSaved(db, skill)
    local changed = false
    local function visit(recipe)
        if not checked[recipe] and recipes.profession(recipe) == skill then
            local _, updated = recipes.revalidate(db, recipe)
            if updated then changed = true end
        end
    end
    for _, recipe in pairs(db.slots) do visit(recipe) end
    for _, pin in pairs(db.pins) do visit(pin.recipe) end
    return changed
end

function recipes.count(recipe)
    local count
    for item, amount in pairs(recipe.cost) do
        local ok, have = pcall(C_Item.GetItemCount, item, false, false, false, false)
        if not ok or not integer(have, 0) then return end
        local available = math.floor(have / amount)
        count = math.min(count or available, available)
    end
    return count
end

-- Never skip the first load on the strength of a saved cost from an old build.
function recipes.shortage(recipe)
    if not checked[recipe] or not next(recipe.cost) then return end
    local count = recipes.count(recipe)
    if not count then return "Bag counts are unavailable." end
    if count < 1 then return "Not enough materials in your bags." end
end

function recipes.canBatch(recipe, mode)
    if recipe.kind == "enchant" or recipe.kind == "choose" or not next(recipe.cost)
        or recipe.canCreateMultiple == false then return false end
    -- The player can choose a quantity during loading. Check live restrictions on confirmation.
    if mode == "loading" then return true end
    -- Older shortcuts predate the batch flag. Respect an explicit live restriction
    -- when the client has recipe data, even if the shortcut was saved earlier.
    if mode == "tooltip" and C_TradeSkillUI.GetRecipeInfo then
        local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipe.id)
        if not ok or not public(info) then return false end
        if info ~= nil and (not readable(info) or not public(info.canCreateMultiple)
            or info.canCreateMultiple == false) then return false end
    end
    if C_TradeSkillUI.HasNoReagentCost then
        local ok, free = pcall(C_TradeSkillUI.HasNoReagentCost, recipe.id)
        if not ok or not public(free) or free ~= false then return false end
    end
    return true
end

function recipes.icon(recipe)
    if not recipe.output then return recipe.icon end
    local ok, icon = pcall(C_Item.GetItemIconByID, recipe.output)
    if ok and not public(icon) then return 134400 end
    if ok and integer(icon, 1) then return icon end
    return recipe.icon
end

function recipes.sameID(id, recipe)
    return integer(id, 1) and id == recipe.id
end
