local checks, messages, frames, timers = 0, {}, {}, {}
local function check(value, label)
    assert(value, label)
    checks = checks + 1
end
local report = print
function print(text) table.insert(messages, text) end
local methods = {}
for name in ("SetSize SetPoint SetAllPoints SetFrameStrata SetColorTexture SetTexCoord SetHighlightTexture " ..
    "SetMovable SetClampedToScreen ClearAllPoints RegisterForDrag RegisterForClicks StartMoving " ..
    "StopMovingOrSizing SetOwner AddLine SetMaxLetters SetJustifyH HighlightText"):gmatch("%S+") do
    methods[name] = function() end
end
function methods:SetScript(key, fn) self.scripts[key] = fn end
function methods:GetScript(key) return self.scripts[key] end
function methods:HookScript(key, fn)
    assert(not self.scripts[key], "duplicated or replaced script " .. key)
    self:SetScript(key, fn)
end
function methods:run(key, ...) return self.scripts[key](self, ...) end
function methods:RegisterEvent(event) self.events[event] = true return true end
function methods:UnregisterEvent(event) self.events[event] = nil return true end
function methods:IsEventRegistered(event) return self.events[event] == true end
function methods:IsForbidden() return false end
function methods:IsShown() return self.shown end
function methods:SetID(id) self.id = id end
function methods:GetID() return self.id end
function methods:SetText(text) self.text = text end
function methods:SetTexture(t) self.texture = t end
function methods:SetDesaturated(d) self.gray = d end
function methods:SetAlpha(a) self.alpha = a end
function methods:EnableMouse(enabled) self.mouseEnabled = enabled end
function methods:SetShown(s) self.shown = s end
function methods:Show() self.shown = true end
function methods:Hide() self.shown = false end
function methods:IsVisible() return self.shown end
function methods:IsMouseOver() return self.hover end
function methods:GetCenter() return 140, 230 end
local function frame()
    return setmetatable({scripts = {}, events = {}, shown = true}, {__index = methods})
end
function methods:CreateTexture() return frame() end
function methods:CreateFontString() return frame() end
function methods:SetNumber(n) self.number = n end
function methods:GetNumber() return self.number end
function methods:SetFocus() self.focus = true end
function methods:ClearFocus() self.focus = false end
local dialog, cancelButton
function CreateFrame(kind, _, parent, template)
    local f = frame()
    if template == "NumericInputSpinnerTemplate" then
        assert(kind == "EditBox")
        dialog = parent
        f.IncrementButton, f.DecrementButton, f.MouseWheelCatcher = frame(), frame(), frame()
        if NumericInputSpinnerMixin then
            for name, fn in pairs(NumericInputSpinnerMixin) do f[name] = fn end
        else
            function f:SetMinMaxValues(low, high) self.min, self.max = low, high end
            function f:SetValue(n) self:SetNumber(math.max(self.min, math.min(self.max, n))) end
            function f:Increment() self:SetValue(self.number + 1) end
            function f:Decrement() self:SetValue(self.number - 1) end
            function f:EndIncrement() end
        end
    elseif dialog and parent == dialog and parent.craft then
        cancelButton = f
    end
    table.insert(frames, f)
    return f
end
local combat, shift, alt, cursor, changing, foreign
function InCombatLockdown() return combat end
function IsShiftKeyDown() return shift end
function IsAltKeyDown() return alt end
local mouseDown = false
function IsMouseButtonDown() return mouseDown end
function GetCursorInfo() return cursor end
local secret = {}
function issecretvalue(v) return v == secret end
local bags, calls, opens = {[10] = 17, [20] = 4}, {}, {}
UIParent, GameTooltip, SlashCmdList = frame(), frame(), {}
Enum = {TradeskillRecipeType = {Item = 1, Salvage = 2, Enchant = 3, Gathering = 4},
    CraftingReagentType = {Basic = 1}}
local cleanup = {}
C_Timer = {After = function(delay, cb) table.insert(delay == 1.5 and timers or cleanup, cb) end}
local active, pending, cast, recasts, loads, closes, displays = nil, false, nil, 0, {}, 0, 0
local route, observer = frame(), frame()
for _, name in ipairs({"TRADE_SKILL_SHOW","DUEL_TO_THE_DEATH_REQUESTED","PLAYER_CAMPING",
    "AREA_SPIRIT_HEALER_IN_RANGE"}) do route:RegisterEvent(name) end
observer:RegisterEvent("TRADE_SKILL_SHOW")
function GetFramesRegisteredForEvent(name)
    assert(name == "TRADE_SKILL_SHOW")
    return observer, route
end
function UnitCastingInfo() return cast end
function UnitChannelInfo() end
function SpellIsTargeting() return false end
C_Item = {
    GetItemCount = function(item, bank, uses, reagents, account)
        assert(bank == false and uses == false and reagents == false and account == false)
        if bags[item] == "error" then error("loading") end
        return bags[item]
    end,
    GetItemIconByID = function(item) return 1000 + item end,
}
local function ingredient(item, amount)
    return {required = true, reagentType = 1, quantityRequired = amount,
        reagents = {{itemID = item}}, variableQuantities = {}}
end
local entries = {ingredient(10, 2), ingredient(20, 2), ingredient(10, 1), {required = false, reagentType = 0}}
local function info(id)
    return {recipeID = id, learned = true, disabled = false, supportsQualities = false}
end
C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return {professionID=active or 0} end,
    GetRecipeInfo = info,
    GetTradeSkillLineForRecipe = function(id) return 999, "ignored", id == 104 and 185 or 197 end,
    GetRemainingRecasts = function() return recasts end,
    IsTradeSkillReady = function() return active ~= nil and not pending end,
    OpenTradeSkill = function(id)
        table.insert(loads, id)
        if route:IsEventRegistered("TRADE_SKILL_SHOW") then displays = displays + 1 end
        assert(observer:IsEventRegistered("TRADE_SKILL_SHOW"))
        active = id
        return true
    end,
    CloseTradeSkill = function() active = nil closes = closes + 1 end,
    IsDataSourceChanging = function() return changing end,
    GetRecipeSchematic = function(id, recraft)
        assert(recraft == false)
        return {recipeID = id, recipeType = 1, isRecraft = false, name = "Test " .. id,
            outputItemID = id + 10, icon = 987, quantityMin = 3, reagentSlotSchematics = entries}
    end,
    CraftRecipe = function(id, n)
        assert(active and not pending, "closed or loading skill cannot craft")
        table.insert(calls, {id, n})
    end,
}
Professions = {InLocalCraftingMode = function() return not foreign end,
    GetHighestLearnedRecipe = function(i) return i end}
ProfessionsUtil = {OpenProfessionFrameToRecipe = function(id) table.insert(opens, id) return true end}
ScrollUtil = {AddInitializedFrameCallback = function(box, cb, owner)
    box.initialize = function(row) cb(owner, row, row.node) end
end}
local addon = "QuickslotCrafting"
local option, registered, notified
Settings = {
    RegisterVerticalLayoutCategory = function(name) return { name = name } end,
    RegisterProxySetting = function(category, key, kind, name, default, get, set)
        assert(kind == "boolean" and default == false)
        return { category = category, key = key, get = get, set = set }
    end,
    CreateCheckbox = function(category, setting)
        assert(category == setting.category)
        option = setting
    end,
    RegisterAddOnCategory = function(category) registered = category end,
    NotifyUpdate = function(key) notified = key end,
}
loadAddon(chunks, addon, recipes)
local events = frames[1]
local function event(name, arg)
    assert(events.events[name])
    events:run("OnEvent", name, arg)
end
event("ADDON_LOADED", addon)
local bar, grip, first, second, ghost = frames[2], frames[3], frames[4], frames[5], frames[8]
check(not bar.shown, "bar initially hidden")
local page, row, box, output = frame(), frame(), frame(), frame()
row.node = {data = {recipeInfo = info(42)}}
function row:GetElementData() return self.node end
function box:ForEachFrame(callback) callback(row, row.node) end
page.RecipeList = {ScrollBox = box}
page.SchematicForm = {OutputIcon = output, GetRecipeInfo = function() return info(72) end}
local function professionFrame()
    active = page.shown and 197 or nil
    return {CraftingPage = page, IsShown = function() return page.shown end}
end
ProfessionsFrame = professionFrame()
event("ADDON_LOADED", "Blizzard_Professions")
event("TRADE_SKILL_SHOW")
box.initialize(row)
check(registered == option.category and registered.name == "Quickslot Crafting", "addon settings checkbox")
check(not bar.shown and option.get() == false, "new character has no separate bar while crafting")
SlashCmdList.QUICKSLOTCRAFTING("bar")
check(option.get() and notified == option.key, "slash toggle updates settings")
check(bar.shown and first.plus.shown, "slots on profession open")
local db = QuickslotCraftingDB
local function drag(source, destination)
    destination.hover = true
    source:run("OnDragStart")
    source:run("OnDragStop")
    destination.hover = false
end
drag(row, first)
check(db.slots[1].id == 42 and not ghost.shown and #calls == 0, "drop only assigns")
check(first.icon.texture == 1052, "output icon")
check(first.count.text == "2", "limiting ingredient, crafts rather than output quantity")
bags[20] = 30
event("BAG_UPDATE_DELAYED")
check(first.count.text == "5", "duplicate ingredients combined, partial craft excluded")
row.node.data.recipeInfo = info(51)
drag(row, second)
check(db.slots[2].id == 51 and db.slots[1].id == 42, "recycled row")
drag(output, second)
check(db.slots[2].id == 72, "result icon")
row.node.data.recipeInfo.learned = false
drag(row, first)
check(db.slots[1].id == 42, "unlearned recipe rejected")
row.node.data.recipeInfo.learned = true
entries[1].reagents[2] = {itemID = 82}
drag(row, frames[6])
check(db.slots[3].kind == "choose" and frames[6].count.text == "...", "alternatives require selection")
frames[6]:run("OnClick", "LeftButton")
check(#opens == 0 and #calls == 0, "no automatic ingredient choice or window")
frames[6]:run("OnClick", "RightButton")
check(table.remove(opens) == 51, "explicit choice opens recipe")
shift = true
drag(frames[6], frame())
shift = false
entries[1].reagents[2] = nil
entries[1].quantityRequired = secret
check(recipes.capture(info(42)) == nil, "restricted input rejected")
entries[1].quantityRequired = 2
foreign = true
drag(row, first)
first:run("OnClick", "LeftButton")
check(db.slots[1].id == 42 and #calls == 0, "linked profession ignored")
foreign = false
row:run("OnDragStart")
combat = true
event("PLAYER_REGEN_DISABLED")
first.hover = true
row:run("OnDragStop")
first.hover = false
first:run("OnClick", "LeftButton")
check(not ghost.shown and db.slots[1].id == 42 and #calls == 0, "combat cancels drag and click")
combat = false
event("PLAYER_REGEN_ENABLED")
alt = true
C_Spell = {PickupSpell = function(id) assert(id == 51) cursor = "spell" end}
drag(row, first)
check(cursor == "spell" and db.slots[1].id == 42, "native attempt leaves custom slots untouched")
alt, cursor = false, nil
page:Hide()
page:run("OnHide")
active = nil
check(bar.shown and first.shown and not frames[6].shown, "filled slots persist after close")
bags[10] = 1
first:run("OnClick", "LeftButton")
check(first.count.text == "0" and first.icon.gray and #calls == 0, "fresh shortage blocks click")
for _, bad in ipairs({secret, -1, math.huge, "error"}) do
    bags[10] = bad
    event("BAG_UPDATE_DELAYED")
    first:run("OnClick", "LeftButton")
    check(first.count.text == "?" and #calls == 0, "unknown quantity")
end
bags[10] = 12
event("BAG_UPDATE_DELAYED")
check(first.count.text == "4" and not first.icon.gray, "recovery")
check(#loads == 0, "shortages do not load a profession")
first:run("OnMouseDown", "LeftButton")
check(#loads == 1 and active == 197 and displays == 0 and #calls == 0, "press loads without displaying or crafting")
check(route:IsEventRegistered("TRADE_SKILL_SHOW"), "native display handler restored immediately")
first:run("OnClick", "LeftButton")
check(#calls == 1 and calls[1][1] == 42 and calls[1][2] == 1, "one request with window closed")
event("TRADE_SKILL_CRAFT_BEGIN", 42)
local n = #messages
timers[1]()
check(#messages == n and #calls == 1, "no repeat after start")
SlashCmdList.QUICKSLOTCRAFTING("")
check(messages[#messages]:find("craft start observed"), "diagnostic")
second:run("OnClick", "LeftButton")
timers[2]()
check(#calls == 2 and messages[#messages]:find("right%-click"), "no retry on silent failure")
event("TRADE_SKILL_CRAFT_BEGIN", 72)
SlashCmdList.QUICKSLOTCRAFTING("")
check(messages[#messages]:find("no craft start observed"), "later manual craft cannot confirm earlier click")
cursor = secret
first:run("OnClick", "LeftButton")
cursor = nil
check(#calls == 2, "restricted cursor blocks action")
first:run("OnClick", "RightButton")
check(opens[1] == 42 and #calls == 2, "explicit fallback")
grip:run("OnDragStop")
check(db.x == 140 and db.y == 230 and recipes.load(db) == db, "position and slots persisted")
option.set(false)
event("BAG_UPDATE_DELAYED")
check(not bar.shown and not db.showBar and db.x == 140 and db.slots[1].id == 42, "checkbox preserves layout")
check(recipes.load(db).showBar == false, "explicit hidden survives populated save")
check(recipes.load({version=1,slots=db.slots}).showBar == true, "existing recipes remain visible on upgrade")
check(recipes.load({version=1,slots={}}).showBar == false, "unused bar disabled on upgrade")
SlashCmdList.QUICKSLOTCRAFTING(" BAR ON ")
check(bar.shown and db.y == 230, "show again restores populated bar")
SlashCmdList.QUICKSLOTCRAFTING("reset")
check(db.x == nil and db.slots[1].id == 42, "position reset only")
shift = true
first:run("OnClick", "RightButton")
check(db.slots[1].id == 42 and opens[#opens] == 42, "modified right click no longer clears")
drag(first, first)
check(db.slots[1].id == 42, "drag back to source cancels removal")
drag(first, frame())
check(not db.slots[1] and db.slots[2].id == 72, "clear one slot")
check(not recipes.load({version = 2, slots = {}}), "unknown schema")
check(not recipes.load({version = 1, slots = { {cost = {}} }}), "malformed slot")
db.slots[2].kind = nil -- Original 0.1.0 item slot.
shift = false
frames = {}
page, row, box, output = frame(), frame(), frame(), frame()
page:Hide()
function box:ForEachFrame(callback) end
page.RecipeList = {ScrollBox = box}
page.SchematicForm = {OutputIcon = output}
ProfessionsFrame = professionFrame()
loadAddon(chunks, addon, recipes)
events = frames[1]
event("ADDON_LOADED", addon)
check(frames[5].shown and frames[5].count.text == "4", "fresh load with saved recipe, closed page")
page:Show()
active = 197
page:run("OnShow")
local savedCraft = C_TradeSkillUI.CraftRecipe
C_TradeSkillUI.CraftRecipe = function(id, count)
    savedCraft(id, count)
    event("TRADE_SKILL_CRAFT_BEGIN", id)
end
frames[5]:run("OnClick", "LeftButton")
check(#calls == 3 and #timers == 2, "synchronous craft start needs no timer")
SlashCmdList.QUICKSLOTCRAFTING("")
check(messages[#messages]:find("page open, shortcut x1, craft start observed"), "open page diagnostic")

-- Exercise the shared Blizzard entry points with synthetic recipes. Profession
-- names are test labels only, never passed to the addon or used as a lookup.
local recipeType, outputID, materials, name, icon, editingID
local schematics = {}
C_TradeSkillUI.GetRecipeSchematic = function(id, recraft)
    assert(recraft == false)
    if id ~= editingID then return schematics[id] end
    return { recipeID = id, recipeType = recipeType, outputItemID = outputID,
        name = name, icon = icon, isRecraft = false, reagentSlotSchematics = materials }
end
function row:GetElementData() return self.node end
local function assign(index, id, kind, result, inputs, title)
    editingID = id
    recipeType, outputID, materials, name, icon = kind, result, inputs, title, 5000 + id
    schematics[id] = C_TradeSkillUI.GetRecipeSchematic(id, false)
    row.node = {data = {recipeInfo = info(id)}}
    box.initialize(row)
    drag(row, frames[index + 3])
end
bags[30], bags[40], bags[50] = 9, 2, 0
assign(1, 101, 1, 201, {ingredient(30, 2)}, "Tailoring")
assign(2, 102, 1, 202, {ingredient(30, 3), ingredient(40, 2)}, "Alchemy")
assign(3, 103, 3, nil, {ingredient(50, 1)}, "Enchanting")
assign(4, 104, 1, 204, {ingredient(40, 1)}, "Cooking")
check(frames[4].count.text == "4" and frames[5].count.text == "1" and frames[7].count.text == "2",
    "different recipes coexist with independent costs")
check(frames[6].icon.texture == 5103 and frames[6].icon.gray, "enchant uses recipe icon, dims at zero")
local before = #calls
frames[6]:run("OnClick", "LeftButton")
check(#calls == before, "missing enchant reagents block targeting")
bags[30], bags[50] = 2, 6
event("BAG_UPDATE_DELAYED")
check(frames[4].count.text == "1" and frames[5].icon.gray and frames[6].count.text == "6",
    "shared materials update all professions")
check(recipes.load(db) == db, "mixed bar survives saved data validation")
page:Hide()
page:run("OnHide")
active = nil
db.slots[4].skillLine = nil -- Preview shortcut with only a recipe ID.
frames[4]:run("OnClick", "LeftButton")
frames[7]:run("OnClick", "LeftButton")
check(calls[before+1][1] == 101 and calls[before+2][1] == 104, "closed page uses each saved recipe ID")
check(active == 185 and displays == 0, "legacy pin resolves cooking and switches in background")
C_TradeSkillUI.CraftRecipe = function(id, n, ...)
    assert(select("#", ...) == 0, "must not allocate a target")
    savedCraft(id, n)
end
frames[6]:run("OnClick", "LeftButton")
check(#calls == before+3 and calls[#calls][1] == 103 and calls[#calls][2] == 1, "one untargeted enchant request")
local messageCount = #messages
timers[#timers]()
check(#messages == messageCount, "no failure hint while selecting enchant target")
page:Show()
active = 197
event("TRADE_SKILL_SHOW")
page:run("OnShow")
local ore = ingredient(30, 9)
ore.variableQuantities = {{reagent = {itemID = 30}, quantity = 2}}
assign(1, 105, 1, nil, {ore}, "Smelting")
check(frames[4].count.text == "1" and frames[4].icon.texture == 5105, "single reagent override and missing output ID")
assign(2, 106, 1, 206, {ingredient(30, 1), ingredient(40, 1)}, "Engineering")
assign(3, 107, 1, 207, {ingredient(40, 2)}, "Blacksmithing")
assign(4, 108, 1, 208, {ingredient(50, 2)}, "First Aid")
check(frames[5].count.text == "2" and frames[6].count.text == "1" and frames[7].count.text == "3",
    "replacing mixed slots refreshes costs and counts")
assign(1, 109, 1, 209, {ingredient(50, 3)}, "Leatherworking")
check(frames[4].count.text == "2" and frames[4].icon.texture == 1209, "ordinary item output")
assign(1, 110, 1, 210, {}, "No material limit")
check(frames[4].count.text == "" and not frames[4].icon.gray, "no misleading zero for material-free craft")
frames[4]:run("OnClick", "LeftButton")
check(calls[#calls][1] == 110, "material-free request")
assign(2, 111, 2, nil, {}, "Salvage")
before = #calls
frames[5]:run("OnClick", "LeftButton")
check(#calls == before and opens[#opens] ~= 111, "salvage never opens or picks an item automatically")
frames[5]:run("OnClick", "RightButton")
check(opens[#opens] == 111, "explicit right click opens salvage")
assign(2, 112, 4, nil, {}, "Gathering")
check(db.slots[2].id == 111, "gathering is not crafting")
assign(2, 113, 1, 213, {ingredient(50, 1)}, "Quality choice")
row.node.data.recipeInfo.supportsQualities = true
drag(row, frames[5])
check(db.slots[2].kind == "choose", "quality choice stays with player")
assign(2, 114, 1, 214, {ingredient(50, secret)}, "Restricted")
check(db.slots[2].id == 113, "restricted costs leave existing shortcut intact")
C_TradeSkillUI.GetRecipeOutputItemData = function(id)
    if id == 115 then return { itemID = 215, icon = 344 } end
    error("item data loading")
end
assign(2, 115, 1, 0, {ingredient(50, 2)}, "Output query")
check(frames[5].icon.texture == 1215, "resolve missing item ID from profession output")
assign(2, 116, 1, nil, {ingredient(50, 2)}, "Uncached output")
check(frames[5].icon.texture == 5116, "retain schematic icon during loading")
assign(2, 117, 1, 217, {ingredient(50, 1)}, "Recraft test")
row.node.data.recipeInfo.isRecraft = true
drag(row, frames[4])
check(db.slots[1].id == 110, "recraft cannot become a fresh craft")
local cloth = ingredient(50, 2)
cloth.required, cloth.variableQuantities = false, nil
assign(1, 118, 1, 218, {cloth}, "Tailoring")
check(frames[4].count.text == "3", "basic ingredient counts independently of required flag")
cloth.required = nil
icon = 0
drag(row, frames[4])
check(frames[4].count.text == "3" and frames[4].icon.texture == 1218,
    "missing schematic art and flag do not block an item with a known output")
cloth.quantityRequired = nil
local previous = #messages
drag(row, frames[4])
drag(row, frames[4])
check(#messages == previous + 1 and messages[#messages]:find("Ingredient 1 has no usable quantity"),
    "specific repeated rejection only prints once")
SlashCmdList.QUICKSLOTCRAFTING("")
check(messages[#messages]:find(addonVersion .. "  Ingredient 1", 1, true), "inspect drag failure with version")
cloth.quantityRequired = 2
drag(row, frames[4])
C_TradeSkillUI.GetRecipeSchematic = function() error("test exception") end
drag(row, frames[4])
check(messages[#messages]:find("Error reading the recipe details"), "distinguish API errors from validation")

-- Real Tailoring schematic with a zero icon. Only the surrounding UI, recipe
-- info, inventory, output texture lookup and craft request are simulated.
C_TradeSkillUI.GetRecipeOutputItemData = nil
C_TradeSkillUI.GetRecipeSchematic = function(id, recraft)
    assert(id == 2963 and recraft == false)
    return linen
end
bags[2589] = 7
row.node = {data = {recipeInfo = info(2963)}}
box.initialize(row)
drag(row, frames[5])
check(db.slots[2].id == 2963 and db.slots[2].output == 2996, "linen row survives zero schematic icon")
check(frames[5].count.text == "3" and frames[5].icon.texture == 3996, "linen output art and seven cloth")
function page.SchematicForm:GetRecipeInfo() return info(2963) end
drag(output, frames[6])
check(db.slots[3].id == 2963 and recipes.load(db) == db, "linen result icon drag and saved slots")
bags[2589] = 1
event("BAG_UPDATE_DELAYED")
check(frames[5].icon.gray and frames[6].count.text == "0", "one cloth insufficient")
bags[2589] = 2
event("BAG_UPDATE_DELAYED")
page:Hide()
page:run("OnHide")
active = nil
before = #calls
frames[5]:run("OnClick", "LeftButton")
check(#calls == before+1 and calls[#calls][1] == 2963 and calls[#calls][2] == 1, "request linen recipe, not item ID")

-- Empty Blizzard action button under the released cursor, as on the left in the
-- player report. The native control stays unmodified, including its action ID.
local focus, occupied
function GetMouseFoci() return {focus} end
function methods:GetSize() return 36, 36 end
function methods:GetEffectiveScale() return self.scale or 1 end
function methods:GetFrameLevel() return self.level or 0 end
function methods:SetFrameLevel(level) self.level = level end
function methods:SetPoint(point, parent, relative, x, y)
    self.point = {point, parent, relative, x, y}
end
function methods:SetSize(w, h) self.width, self.height = w, h end
C_ActionBar = {HasAction = function(id)
    assert(id == 37 or id == 49)
    return occupied
end}
local native = frame()
MultiBarLeftButton1 = native
native.action, native.scale, native.level = 37, 0.8, 4
UIParent.scale = 0.5
focus, occupied = native, false
bags[2589] = 1
page:Show()
active = 197
event("TRADE_SKILL_SHOW")
page:run("OnShow")
before = #calls
function GetCursorPosition() return 112, 184 end
native.hover = true
row:run("OnDragStart")
frames[8]:run("OnUpdate", 0.06)
check(frames[8].plus.shown, "green plus signals empty action button")
occupied = true
frames[8]:run("OnUpdate", 0.06)
check(not frames[8].plus.shown, "preview clears for a populated button")
occupied = false
row:run("OnDragStop")
native.hover = false
local pin = frames[9]
check(db.pins[37] and db.pins[37].target == "MultiBarLeftButton1" and #calls == before,
    "normal drag onto empty Blizzard slot pins without crafting")
check(pin.shown and pin.icon.gray and pin.count.text == "0", "pin visible even when short of materials")
check(pin.point[2] == UIParent and pin.point[4] == 224 and pin.point[5] == 368
    and pin.width == 36 * 1.6 and pin.level > native.level, "UIParent geometry at differing scales")
check(native.action == 37 and not next(native.scripts) and native.level == 4, "native button untouched")
SlashCmdList.QUICKSLOTCRAFTING("")
check(messages[#messages]:find("MultiBarLeftButton1"), "drop diagnostic includes destination")
bags[2589] = 9
event("BAG_UPDATE_DELAYED")
check(pin.count.text == "4" and not pin.icon.gray, "pinned craft recovers from shortage")
focus = pin
drag(output, native)
check(#frames == 9 and pin.shown, "replace in place even with mouse over pin")
focus = native
page:Hide()
page:run("OnHide")
active = nil
event("TRADE_SKILL_CLOSE")
pin:run("OnMouseDown", "LeftButton")
pin:run("OnClick", "LeftButton")
check(#calls == before+1 and calls[#calls][1] == 2963, "pin click crafts after closing profession")
before = #calls
occupied = true
pin:run("OnClick", "LeftButton")
event("ACTIONBAR_SLOT_CHANGED", 37)
check(#calls == before and not pin.shown, "real action takes priority even before event")
occupied = false
native.action = 49
event("ACTIONBAR_PAGE_CHANGED")
check(not pin.shown, "pin stays on its own page")
native.action = 37
event("ACTIONBAR_PAGE_CHANGED")
check(pin.shown, "pin returns on original page")
cursor = "spell"
event("CURSOR_CHANGED")
check(not pin.shown, "real cursor can drop through to native button")
cursor = nil
event("CURSOR_CHANGED")
combat = true
event("PLAYER_REGEN_DISABLED")
check(pin.shown and pin.icon.gray and pin.icon.alpha == 0.35 and pin.count.text == "4",
    "combat dims the pin and keeps the craft count readable")
check(frames[5].shown and frames[5].icon.gray and frames[5].icon.alpha == 0.35,
    "combat also dims the separate bar")
check(pin.mouseEnabled == false and frames[5].mouseEnabled == false and native.mouseEnabled == nil,
    "combat makes only the addon buttons click-through")
check(not events:GetScript("OnUpdate"), "combat still suspends layout polling")
local combatCalls, combatLoads, combatOpens = #calls, #loads, #opens
pin:run("OnMouseDown", "LeftButton")
pin:run("OnClick", "LeftButton")
pin:run("OnClick", "RightButton")
shift = true
drag(pin, frame())
shift = false
check(#calls == combatCalls and #loads == combatLoads and #opens == combatOpens and db.pins[37],
    "combat cannot load, craft, open or remove a recipe")
bags[2589] = 6
event("BAG_UPDATE_DELAYED")
check(pin.count.text == "3" and pin.icon.gray and frames[5].count.text == "3" and frames[5].icon.gray,
    "bag changes update both counts without brightening combat icons")
native.action = 49
event("ACTIONBAR_PAGE_CHANGED")
check(not pin.shown, "combat respects action pages")
native.action, occupied = 37, true
event("ACTIONBAR_SLOT_CHANGED", 37)
check(not pin.shown, "a real action still takes priority during combat")
occupied = secret
event("ACTIONBAR_SLOT_CHANGED", 37)
check(not pin.shown, "never cover a slot whose occupancy is restricted in combat")
occupied = false
event("ACTIONBAR_SLOT_CHANGED", 37)
check(pin.shown and pin.icon.gray and not pin.mouseEnabled, "returning combat pin is still dim and inert")
bags[2589] = 9
combat = false
event("PLAYER_REGEN_ENABLED")
check(pin.shown and not pin.icon.gray and pin.icon.alpha == 1 and pin.mouseEnabled
    and not frames[5].icon.gray and frames[5].mouseEnabled and pin.count.text == "4",
    "combat exit restores interaction and recalculates availability")
combat = true
event("PLAYER_REGEN_DISABLED")
bags[2589] = 1
combat = false
event("PLAYER_REGEN_ENABLED")
check(pin.shown and pin.icon.gray and pin.mouseEnabled and pin.count.text == "0",
    "an actual shortage stays dim after combat")
bags[2589] = 9
event("BAG_UPDATE_DELAYED")
native.scale = 1
events:run("OnUpdate", 0.21)
check(pin.shown and pin.width == 72 and #frames == 9, "follows layout and reuses overlay")
native:Hide()
events:run("OnUpdate", 0.21)
check(not pin.shown, "hidden bar has no floating recipe")
native:Show()
occupied = secret
event("ACTIONBAR_SLOT_CHANGED", 37)
check(not pin.shown, "restricted occupancy never exposes an active pin")
occupied = false
check(recipes.load(db) == db, "accept saved pins alongside existing slots")
SlashCmdList.QUICKSLOTCRAFTING("bar off")
check(pin.shown and not frames[2].shown, "hiding recipe bar leaves pin visible")
combat = true
event("PLAYER_REGEN_DISABLED")
check(pin.shown and pin.icon.gray and not frames[2].shown, "combat keeps the optional bar setting")
combat = false
event("PLAYER_REGEN_ENABLED")
frames = {}
ProfessionsFrame = nil
Settings = nil
loadAddon(chunks, addon, recipes)
events = frames[1]
event("ADDON_LOADED", addon)
pin = frames[9]
check(pin.shown and pin.count.text == "4", "restores before professions UI loads")
check(not frames[2].shown and not db.showBar, "hidden bar survives reload without Settings")
do
    -- The first profession after reload can finish loading between mouse entry
    -- and release. No game event or timer may stand in for the player's click.
    local loadsBefore, craftsBefore, opensBefore = #loads, #calls, #opens
    local normalOpen, normalInfo = C_TradeSkillUI.OpenTradeSkill, C_TradeSkillUI.GetBaseProfessionInfo
    local professions = Professions
    Professions = nil
    local function no() return false end
    C_TradeSkillUI.IsTradeSkillLinked, C_TradeSkillUI.IsTradeSkillGuild = no, no
    C_TradeSkillUI.IsTradeSkillGuildMember, C_TradeSkillUI.IsNPCCrafting = no, no
    pin:run("OnEnter", false)
    shift = true
    pin:run("OnEnter", true)
    shift, mouseDown = false, true
    pin:run("OnEnter", true)
    mouseDown, combat = false, true
    pin:run("OnEnter", true)
    combat, cast = false, "Other spell"
    pin:run("OnEnter", true)
    cast, active = nil, 185
    pin:run("OnEnter", true)
    check(active == 185 and #loads == loadsBefore, "motion never displaces another profession")
    active = nil
    bags[2589] = 1
    pin:run("OnEnter", true)
    bags[2589] = 9
    check(#loads == loadsBefore, "no load under a stationary cursor, while busy, on drag or on shortage")
    C_TradeSkillUI.OpenTradeSkill = function(skill)
        pending = true
        return normalOpen(skill)
    end
    pin:run("OnEnter", true)
    check(active == 197 and #loads == loadsBefore+1 and #calls == craftsBefore and displays == 0
        and #opens == opensBefore and not ProfessionsFrame, "real mouse entry prepares a cold profession only")
    pin:run("OnLeave")
    pin:run("OnEnter", true)
    C_TradeSkillUI.GetBaseProfessionInfo = function() return {professionID=0} end
    pin:run("OnMouseDown", "LeftButton")
    check(#loads == loadsBefore+1, "press does not restart a pending first load")
    C_TradeSkillUI.GetBaseProfessionInfo = normalInfo
    pending = false
    event("TRADE_SKILL_LIST_UPDATE")
    check(#calls == craftsBefore, "readiness alone never crafts")
    pin:run("OnClick", "LeftButton")
    check(#calls == craftsBefore+1 and #loads == loadsBefore+1 and calls[#calls][1] == 2963
        and displays == 0 and #opens == opensBefore, "one click after reload crafts once without a window")
    C_TradeSkillUI.OpenTradeSkill = normalOpen
    cleanup[#cleanup]()
    pin:run("OnEnter", true)
    check(not active and #loads == loadsBefore+1, "no repeated loads from crossing the same profession")
    local function reloadBar()
        frames = {}
        loadAddon(chunks, addon, recipes)
        events = frames[1]
        event("ADDON_LOADED", addon)
        SlashCmdList.QUICKSLOTCRAFTING("bar on")
        return frames[5]
    end
    local shortcut = reloadBar()
    shortcut:run("OnEnter", true)
    check(active == 197 and #calls == craftsBefore+1, "separate bar also prepares without crafting")
    shortcut:run("OnLeave")
    cleanup[#cleanup]()
    check(not active and #calls == craftsBefore+1, "hover alone expires without crafting")

    shortcut = reloadBar()
    local blockedHovers = 0
    C_TradeSkillUI.OpenTradeSkill = function()
        blockedHovers = blockedHovers + 1
        event("ADDON_ACTION_BLOCKED", addon)
        return true
    end
    shortcut:run("OnEnter", true)
    shortcut:run("OnLeave")
    shortcut:run("OnEnter", true)
    check(blockedHovers == 1 and not active and #calls == craftsBefore+1
        and route:IsEventRegistered("TRADE_SKILL_SHOW"), "refused hover is not repeated")
    C_TradeSkillUI.OpenTradeSkill = normalOpen
    pending = true
    shortcut:run("OnMouseDown", "LeftButton")
    shortcut:run("OnClick", "LeftButton")
    SlashCmdList.QUICKSLOTCRAFTING("")
    check(active == 197 and #calls == craftsBefore+1 and messages[#messages]:find("Hover loading disabled"),
        "a slow click after a refused hover reports the cause")
    pending = false
    event("TRADE_SKILL_LIST_UPDATE")
    check(#calls == craftsBefore+1, "finishing a late load never submits the missed click")
    shortcut:run("OnMouseDown", "LeftButton")
    shortcut:run("OnClick", "LeftButton")
    check(#calls == craftsBefore+2 and #opens == opensBefore and displays == 0,
        "regular click still works after a refused hover")
    cleanup[#cleanup]()
    SlashCmdList.QUICKSLOTCRAFTING("bar off")
    Professions = professions
end
-- A hover can expose Tailoring's ID before the first recipe list is ready.
-- Exercise the reported wool shortcut with a provisional source counter.
do
    local api, saved = C_TradeSkillUI, db.pins[37].recipe
    local baseInfo, schematic = api.GetBaseProfessionInfo, api.GetRecipeSchematic
    local counter, startLoads, startCalls, startCloses = 0, #loads, #calls, closes
    local function woolClick()
        pin:run("OnMouseDown", "LeftButton")
        pin:run("OnClick", "LeftButton")
    end
    local function hoverAfterReload()
        frames = {}
        loadAddon(chunks, addon, recipes)
        events = frames[1]
        event("ADDON_LOADED", addon)
        pin = frames[9]
        pending = true
        pin:run("OnEnter", true)
    end
    api.GetBaseProfessionInfo = function() return {professionID=active or 0, sourceCounter=counter} end
    api.GetRecipeSchematic = function(id)
        if id ~= 2964 then return schematic(id, false) end
        return {recipeID=2964, recipeType=1, outputItemID=2997, name="Bolt of Woolen Cloth",
            icon=0, reagentSlotSchematics={ingredient(2592, 3)}}
    end
    bags[2592] = 12
    db.pins[37].recipe = {id=2964, skillLine=197, name="Bolt of Woolen Cloth", kind="item",
        output=2997, icon=134400, cost={[2592]=3}}
    hoverAfterReload()
    check(active == 197 and #loads == startLoads+1, "hover starts loading Tailoring for wool")
    counter, pending = 1, false
    event("TRADE_SKILL_LIST_UPDATE")
    woolClick()
    SlashCmdList.QUICKSLOTCRAFTING("")
    check(#calls == startCalls+1 and calls[#calls][1] == 2964 and #loads == startLoads+1,
        "first wool click uses the finished hover load: " .. messages[#messages])
    cleanup[#cleanup]()
    check(not active and closes == startCloses+1, "finished hover load closes normally")
    -- The list can also arrive during the mouse press, with no prior list event.
    hoverAfterReload()
    pin:run("OnMouseDown", "LeftButton")
    pending, counter = false, 2
    pin:run("OnClick", "LeftButton")
    check(#calls == startCalls+2 and #loads == startLoads+2 and displays == 0,
        "first ready source can arrive between mouse press and release")
    cleanup[#cleanup]()
    check(not active and closes == startCloses+2, "release-time identity protects cleanup")
    hoverAfterReload()
    active = 185
    pin:run("OnMouseDown", "LeftButton")
    active, pending, counter = 197, false, 3
    pin:run("OnClick", "LeftButton")
    check(#calls == startCalls+3 and #loads == startLoads+3, "a provisional skill ID is rechecked at release")
    counter = 4
    woolClick()
    cleanup[#cleanup]()
    check(#calls == startCalls+4 and #loads == startLoads+3 and active == 197 and closes == startCloses+2,
        "a replaced local Tailoring list can be used but the old timer cannot close it")
    active = nil
    event("TRADE_SKILL_CLOSE")
    db.pins[37].recipe = saved
    api.GetBaseProfessionInfo, api.GetRecipeSchematic = baseInfo, schematic
end
-- Reload afresh for saved-cost checks, before anything has validated this slot.
frames = {}
loadAddon(chunks, addon, recipes)
events = frames[1]
event("ADDON_LOADED", addon)
pin = frames[9]
local cached = db.pins[37].recipe
cached.cost = {[2589] = 12}
active, foreign = 197, true
event("TRADE_SKILL_LIST_UPDATE")
check(cached.cost[2589] == 12, "external list cannot update saved costs")
foreign, pending = false, true
event("TRADE_SKILL_LIST_UPDATE")
check(cached.cost[2589] == 12, "wait for the matching profession to finish loading")
pending = false
event("TRADE_SKILL_LIST_UPDATE")
check(cached.cost[2589] == 2 and pin.count.text == "4", "refresh a stale shortage from the local list")
active = nil
shift = true
drag(pin, frame())
shift = false
check(not db.pins[37] and not pin.shown and not events:GetScript("OnUpdate") and db.slots[2],
    "clear only the pin and stop tracking")
page, row, box, output = frame(), frame(), frame(), frame()
function box:ForEachFrame(callback) end
page.RecipeList = {ScrollBox = box}
page.SchematicForm = {OutputIcon = output, GetRecipeInfo = function() return info(2963) end}
ProfessionsFrame = professionFrame()
event("ADDON_LOADED", "Blizzard_Professions")
occupied = true
drag(output, native)
check(not next(db.pins) and messages[#messages]:find("occupied"), "occupied drop explains refusal")
occupied, focus = false, frame()
drag(output, native)
check(not next(db.pins), "another window obscuring a button blocks the drop")
focus = output
frames[4].hover = true
local stored = db.slots[1]
drag(output, native)
check(db.pins[37] and pin.shown, "mouse capture by source allows drop at cursor")
check(db.slots[1] == stored and not frames[2].shown, "hidden bar cannot intercept a drop")
frames[4].hover = false
bags[2589] = 12
event("BAG_UPDATE_DELAYED")
check(pin.count.text == "6", "pin counts update with separate bar disabled")
before = #calls
pin:run("OnClick", "LeftButton")
check(#calls == before + 1, "can craft with separate bar disabled")
SlashCmdList.QUICKSLOTCRAFTING("bar on")
check(frames[2].shown and frames[5].count.text == "6", "command works without settings and repaints saved recipes")

-- Inventory splitting stays independent of the addon-owned crafting dialog.
StackSplitFrame = frame()
StackSplitFrame:Hide()
function StackSplitFrame:OpenStackSplitFrame(maximum, owner, anchor, anchorTo)
    assert(anchor == "BOTTOM" and anchorTo == "TOP")
    self.maxStack, self.owner = maximum, owner
    self:Show()
end
local function confirm(n, enter)
    assert(dialog.shown)
    dialog.input:SetNumber(n)
    if enter then dialog.input:run("OnEnterPressed") else dialog.craft:run("OnClick", "LeftButton") end
end
local lines = {}
function GameTooltip:AddLine(line) lines[#lines + 1] = line end
pin:run("OnEnter")
local tip = table.concat(lines, " ")
check(tip:find("Shift%-left%-click to choose quantity") and not tip:find("clear") and not tip:find("drag"),
    "tooltip teaches quantity only")
before = #calls
shift = true
pin:run("OnClick", "LeftButton")
check(dialog.shown and dialog.point[2] == pin and dialog.input.max == 6 and #calls == before,
    "shift click picks number of crafts bounded by bags")
check(not StackSplitFrame.shown and pin.SplitStack == nil and dialog.input.focus and dialog.input.number == 1,
    "focused quantity input with no inventory callback")
dialog.input:run("OnArrowPressed", "UP")
check(dialog.input.number == 2, "keyboard increment")
dialog.input:run("OnArrowPressed", "DOWN")
check(dialog.input.number == 1, "keyboard decrement")
shift = false
confirm(2)
check(#calls == before + 1 and calls[#calls][1] == 2963 and calls[#calls][2] == 2 and not dialog.shown,
    "Craft requests two linen bolts once")
dialog.craft:run("OnClick")
check(#calls == before + 1, "ignore duplicate confirmation")
local slot = frames[5]
shift = true
slot:run("OnClick", "LeftButton")
check(dialog.point[2] == slot and dialog.shown, "separate bar also uses picker")
confirm(3, true)
check(#calls == before + 2 and calls[#calls][2] == 3, "confirm while shift held")
SlashCmdList.QUICKSLOTCRAFTING("")
check(messages[#messages]:find("Enter x3"), "diagnostic identifies input and quantity")
before = #calls
slot:run("OnClick", "LeftButton")
local stale = dialog.craft:GetScript("OnClick")
cancelButton:run("OnClick")
check(not dialog.shown and not dialog.input.focus and #calls == before, "cancel releases input without crafting")
slot:run("OnClick", "LeftButton")
dialog.input:run("OnEscapePressed")
check(not dialog.shown and #calls == before, "Escape cancels")
pin:run("OnClick", "LeftButton")
stale(dialog.craft)
check(#calls == before and dialog.shown and dialog.point[2] == pin, "cancelled picker cannot confirm later session")
bags[2589] = 4
confirm(5)
check(#calls == before and pin.count.text == "2", "check inventory again on confirmation")
for _, n in ipairs({0, -1, 1.5, 3, math.huge, secret, "2"}) do
    pin:run("OnClick", "LeftButton")
    confirm(n)
    check(#calls == before and dialog.shown and dialog.input.focus and dialog.limit.text == "Choose 1 to 2",
        "invalid amounts leave the field ready for correction")
end
confirm(2, true)
check(#calls == before+1 and calls[#calls][2] == 2 and not dialog.shown, "corrected quantity confirms once")
before = #calls
pin:run("OnClick", "LeftButton")
occupied = true
confirm(2)
check(#calls == before, "new native action blocks pending craft")
occupied = false
slot:run("OnClick", "LeftButton")
combat = true
event("PLAYER_REGEN_DISABLED")
dialog.input:run("OnEnterPressed")
check(not dialog.shown and #calls == before, "combat cancels quantity")
combat = false
event("PLAYER_REGEN_ENABLED")
local other = frame()
StackSplitFrame:OpenStackSplitFrame(7, other, "BOTTOM", "TOP")
slot:run("OnClick", "LeftButton")
check(StackSplitFrame.shown and StackSplitFrame.owner == other and not dialog.shown, "leave another picker alone")
StackSplitFrame:Hide()
db.slots[2].canCreateMultiple = false
slot:run("OnClick", "LeftButton")
check(not dialog.shown and #calls == before, "single craft flag respected")
db.slots[2].canCreateMultiple = nil
C_TradeSkillUI.HasNoReagentCost = function() return true end
slot:run("OnClick", "LeftButton")
check(not dialog.shown and #calls == before, "no reagent cost cannot batch")
C_TradeSkillUI.HasNoReagentCost = function() return false end
C_TradeSkillUI.GetRecipeInfo = function(id)
    local data = info(id)
    data.canCreateMultiple = false
    return data
end
slot:run("OnClick", "LeftButton")
check(not dialog.shown and #calls == before, "legacy shortcut respects live single craft flag")
C_TradeSkillUI.GetRecipeInfo = function(id)
    local data = info(id)
    data.canCreateMultiple = true
    return data
end
slot:run("OnClick", "LeftButton")
check(dialog.shown and db.pins[37].recipe.canCreateMultiple, "live batch support refreshes both bars")
slot:run("OnDragStart", "LeftButton")
frames[8]:run("OnUpdate", 0.1)
check(not dialog.shown and frames[8].shown and not frames[8].plus.shown,
    "shift drag cancels picker and previews removal")
event("PLAYER_REGEN_DISABLED")
slot:run("OnDragStop")
check(db.slots[2] and #calls == before, "interrupted removal leaves recipe")
shift = false
drag(slot, frame())
check(db.slots[2] and #calls == before, "ordinary drag never clears")
shift = true
drag(slot, frame())
check(not db.slots[2] and db.pins[37] and #calls == before, "drag off clears only source without crafting")

-- The client unloads the active profession when its window closes.
shift = false
page:Hide()
page:run("OnHide")
active = nil
event("TRADE_SKILL_CLOSE")
bags[2589] = 12
local function left()
    pin:run("OnMouseDown", "LeftButton")
    pin:run("OnClick", "LeftButton")
end
local priorLoads = #loads
local priorOpens = #opens
local oldOpen = C_TradeSkillUI.OpenTradeSkill
local getFrames = GetFramesRegisteredForEvent
local function expire() cleanup[#cleanup]() end
local function noWindow()
    return displays == 0 and #opens == priorOpens and not page.shown
        and observer:IsEventRegistered("TRADE_SKILL_SHOW") and route:IsEventRegistered("TRADE_SKILL_SHOW")
end
check(db.pins[37].recipe.skillLine == 197, "save the active base profession with the recipe")
shift = true
pin:run("OnMouseDown", "LeftButton")
drag(pin, pin)
check(#loads == priorLoads and #calls == before, "shift drag never loads")
pending = true
left()
event("TRADE_SKILL_DATA_SOURCE_CHANGING")
check(dialog.shown and noWindow() and #calls == before, "picker survives its own background load")
expire()
check(active == 197, "picker keeps the profession available")
pending, shift = false, false
local normalCraft = C_TradeSkillUI.CraftRecipe
local duringInput = false
C_TradeSkillUI.CraftRecipe = function(id, n)
    duringInput = dialog.shown and not StackSplitFrame.shown
    event("ADDON_ACTION_BLOCKED", "OtherAddon")
    normalCraft(id, n)
end
confirm(2)
check(duringInput and noWindow() and #calls == before+1 and calls[#calls][1] == 2963
    and calls[#calls][2] == 2 and not dialog.shown, "two bolts from the direct Craft button while visible")
SlashCmdList.QUICKSLOTCRAFTING("")
check(messages[#messages]:find("Craft button x2") and not messages[#messages]:find("blocked"), "unrelated block ignored")
C_TradeSkillUI.CraftRecipe = normalCraft
recasts = 1
expire()
check(active == 197, "never unload between casts")
recasts, cast = 0, "Linen"
expire()
check(active == 197, "last cast still running")
cast = nil
expire()
check(not active and noWindow(), "release only the completed hidden session")
before = #calls
local priorTimers, blockedCalls = #timers, 0
C_TradeSkillUI.CraftRecipe = function()
    blockedCalls = blockedCalls + 1
    event("ADDON_ACTION_BLOCKED", addon)
    return true
end
shift = true
left()
confirm(2)
dialog.input:run("OnEnterPressed")
SlashCmdList.QUICKSLOTCRAFTING("")
check(messages[#messages]:find("Craft button x2, craft blocked by WoW") and noWindow(),
    "blocked call reported even if pcall succeeds")
check(blockedCalls == 1 and #timers == priorTimers, "no retry or misleading timeout on a block")
shift = false
C_TradeSkillUI.CraftRecipe = normalCraft
expire()
pending = true
left()
check(noWindow() and #calls == before and messages[#messages]:find("not ready"), "deferred readiness requests a fresh click")
pending = false
event("BAG_UPDATE_DELAYED")
check(#calls == before, "new data never triggers a craft")
priorLoads = #loads
left()
check(#loads == priorLoads and #calls == before+1 and noWindow(), "second click uses loaded data")
local staleTimer = cleanup[#cleanup]
left()
staleTimer()
check(active == 197 and #calls == before+2, "old cleanup cannot interrupt a newer craft")
page:Show()
event("TRADE_SKILL_SHOW")
expire()
check(page.shown and active == 197, "manual opening takes ownership")
before = #calls
active = 185
left()
check(#calls == before and active == 185 and #loads == priorLoads, "never switch an open window")
page:Hide()
active = nil
event("TRADE_SKILL_CLOSE")
GetFramesRegisteredForEvent = nil
left()
check(#loads == priorLoads and #calls == before and noWindow(), "no fallback show when dispatch API missing")
GetFramesRegisteredForEvent = function() return route, observer, route end
left()
check(#loads == priorLoads and #calls == before and noWindow(), "refuse ambiguous dispatchers")
GetFramesRegisteredForEvent = getFrames
route.UnregisterEvent = function() return false end
left()
check(#loads == priorLoads and #calls == before and noWindow(), "registration removal refused")
route.UnregisterEvent = nil
C_TradeSkillUI.OpenTradeSkill = function() error("synthetic load failure") end
left()
check(#calls == before and noWindow(), "load exception restores event before returning")
C_TradeSkillUI.OpenTradeSkill = function() return false end
left()
check(#calls == before and noWindow(), "load refusal does not craft or open")
C_TradeSkillUI.OpenTradeSkill = oldOpen
cast = secret
left()
cast = nil
check(#loads == priorLoads and noWindow(), "restricted cast state blocks loading")
local prof, window = Professions, ProfessionsFrame
Professions, ProfessionsFrame = nil, nil
local function no() return false end
C_TradeSkillUI.IsTradeSkillLinked, C_TradeSkillUI.IsTradeSkillGuild = no, no
C_TradeSkillUI.IsTradeSkillGuildMember, C_TradeSkillUI.IsNPCCrafting = no, no
SpellIsTargeting = function() return nil end
left()
check(#calls == before+1 and noWindow(), "works before profession UI has loaded")
expire()
Professions, ProfessionsFrame = prof, window
pin:run("OnMouseDown", "LeftButton")
bags[2589] = 0
pin:run("OnClick", "LeftButton")
check(#calls == before+1 and noWindow(), "recheck materials after the press")
pin:run("OnClick", "RightButton")
check(not active and #opens == priorOpens+1 and opens[#opens] == 2963, "right click releases background and opens explicitly")

-- A cleanup retry must keep its ownership but never retry a craft.
local api = C_TradeSkillUI
local getSource, closeSkill = api.GetBaseProfessionInfo, api.CloseTradeSkill
bags[2589] = 12
event("BAG_UPDATE_DELAYED")
before = #calls
left()
api.CloseTradeSkill = function() error("transient close error") end
expire()
check(active == 197, "failed close leaves the skill loaded")
api.CloseTradeSkill = function() end
expire()
api.CloseTradeSkill = closeSkill
expire()
check(not active and #calls == before+1, "retry after thrown and silently ignored close")
left()
api.GetBaseProfessionInfo = function() error("transient read error") end
expire()
api.GetBaseProfessionInfo = getSource
expire()
check(not active and #calls == before+2, "unreadable source at expiry retains ownership")
left()
api.CloseTradeSkill = function() error("transient close error") end
expire()
api.CloseTradeSkill = closeSkill
page:Show()
event("TRADE_SKILL_SHOW")
expire()
check(active == 197 and page.shown, "a player opening the profession cancels a scheduled retry")
page:Hide()
active = nil
event("TRADE_SKILL_CLOSE")
priorLoads = #loads
active = 185
before = #calls
left()
SlashCmdList.QUICKSLOTCRAFTING("")
check(#calls == before and #loads == priorLoads and active == 185
    and messages[#messages]:find("active skill 185"), "diagnostic identifies a real profession mismatch")
for _, read in ipairs({function() error("unavailable") end, function() return secret end,
    function() return {professionID=secret} end, function() return nil end}) do
    api.GetBaseProfessionInfo = read
    left()
    check(#loads == priorLoads and active == 185, "unknown skill must not replace an existing profession")
end
active = nil
local counter = 12
api.GetBaseProfessionInfo = function() return {professionID=active or 0, sourceCounter=counter} end
left()
counter = 13
event("TRADE_SKILL_DATA_SOURCE_CHANGING")
expire()
check(active == 197, "a changed source with the same profession is left alone")
do
    local startCalls, startLoads, startCloses, scheduled = #calls, #loads, closes, #cleanup
    foreign = true
    left()
    check(#calls == startCalls and messages[#messages]:find("your own profession"),
        "same skill in a linked profession cannot craft")
    foreign = false
    left()
    check(#calls == startCalls+1 and #loads == startLoads and #cleanup == scheduled,
        "use an already loaded local skill without opening or scheduling cleanup")
    shift = true
    left()
    confirm(2)
    check(#calls == startCalls+2 and calls[#calls][2] == 2, "existing local skill supports batches")
    left()
    counter = 14
    confirm(2)
    check(#calls == startCalls+2, "do not submit a batch after the existing source changes")
    shift = false
    pin:run("OnMouseDown", "LeftButton")
    event("TRADE_SKILL_CLOSE")
    pin:run("OnClick", "LeftButton")
    check(#calls == startCalls+2, "even an identical reopened source invalidates the old press")
    expire()
    check(closes == startCloses and active == 197, "never close a reused local profession")
end
active = nil
event("TRADE_SKILL_CLOSE")
api.GetBaseProfessionInfo = getSource
left()
local remaining = api.GetRemainingRecasts
api.GetRemainingRecasts = function() error("unavailable") end
local scheduled = #cleanup
expire()
expire()
expire()
check(#cleanup == scheduled+2 and active == 197 and messages[#messages]:find("Could not close"),
    "persistent read errors stop after two retries with a diagnostic")
api.GetRemainingRecasts = remaining
before = #calls
left()
expire()
check(not active and #calls == before+1, "next deliberate click recovers after cleanup stopped")

-- Both direct clicks and delayed quantity confirmations check current activity.
before = #calls
pin:run("OnMouseDown", "LeftButton")
cast = "Other spell"
pin:run("OnClick", "LeftButton")
check(#calls == before, "cast starting after press prevents submission")
cast = nil
shift = true
left()
cast = "Other spell"
confirm(2)
check(dialog.shown and #calls == before, "cast during selection leaves the picker available")
cast, recasts = nil, 2
confirm(2, true)
check(dialog.shown and #calls == before, "do not interrupt an existing batch")
recasts = 0
local channelInfo, targeting = UnitChannelInfo, SpellIsTargeting
UnitChannelInfo = function() return "Channel" end
confirm(2)
check(dialog.shown and #calls == before, "channel started after selection")
UnitChannelInfo = channelInfo
SpellIsTargeting = function() return true end
confirm(2)
check(dialog.shown and #calls == before, "preserve existing targeting")
SpellIsTargeting = targeting
confirm(2, true)
check(not dialog.shown and #calls == before+1 and calls[#calls][2] == 2, "fresh confirmation submits once")
shift = false
expire()
active = 197
page:Show()
event("TRADE_SKILL_SHOW")
before = #calls
recasts = 1
left()
recasts, cast = 0, "Other spell"
left()
cast = nil
check(#calls == before, "manual window also respects casts and remaining recasts")
page:Hide()
active = nil
event("TRADE_SKILL_CLOSE")

-- A shortcut is a cache. Check live restrictions and costs on both inputs.
local getInfo, getSchematic = api.GetRecipeInfo, api.GetRecipeSchematic
for _, field in ipairs({"disabled", "learned", "craftable"}) do
    shift = true
    left()
    api.GetRecipeInfo = function(id)
        local data = getInfo(id)
        data[field] = field == "disabled"
        return data
    end
    confirm(2)
    shift = false
    left()
    check(not dialog.shown and #calls == before, "both paths respect live " .. field)
    api.GetRecipeInfo = getInfo
end
api.GetRecipeInfo = function() return nil end
left()
api.GetRecipeInfo = getInfo
api.GetRecipeSchematic = function() error("unavailable") end
left()
check(#calls == before and db.pins[37].recipe.cost[2589] == 2, "missing recipe data preserves shortcut")
local cost = 3
api.GetRecipeSchematic = function(id)
    return {recipeID=id, recipeType=1, outputItemID=2996, name="Bolt of Linen Cloth", icon=0,
        reagentSlotSchematics={ingredient(2589, cost)}}
end
shift = true
left()
check(dialog.input.max == 4 and pin.count.text == "4" and frames[6].count.text == "4",
    "changed cost refreshes quantity and both bars")
cost = 4
confirm(4)
check(not dialog.shown and #calls == before and pin.count.text == "3", "cost increase invalidates pending quantity")
left()
cost = 3
confirm(2)
check(not dialog.shown and #calls == before and pin.count.text == "4",
    "changed ingredients require a fresh choice even if still affordable")
api.GetRecipeSchematic = getSchematic
shift = false
left()
expire()
check(#calls == before+1 and pin.count.text == "6" and not active, "updated price recovers without another drag")

-- A synchronous block is authoritative even when the protected call returned true.
before = #calls
for _, name in ipairs({"ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN"}) do
    api.OpenTradeSkill = function()
        event(name, addon)
        return true
    end
    left()
    SlashCmdList.QUICKSLOTCRAFTING("")
    check(#calls == before and messages[#messages]:find("blocked the profession load")
        and route:IsEventRegistered("TRADE_SKILL_SHOW"), "identify " .. name .. " on load")
end
api.OpenTradeSkill = function(skill)
    event("ADDON_ACTION_BLOCKED", "OtherAddon")
    return oldOpen(skill)
end
left()
expire()
check(#calls == before+1 and not active, "ignore unrelated load block")
api.OpenTradeSkill = oldOpen
route.RegisterEvent = function() return false end
left()
check(active == 197 and #calls == before+1 and messages[#messages]:find("/reload"),
    "registration failure stops submission and reports reload")
expire()
check(not active, "a successful load is cleaned up even when restoration failed")
report(checks .. " checks passed on " .. _VERSION)
