local ADDON_NAME, FC = ...

-- "Recipes here": which recipes can be learned where the player stands.
-- The area is the town/outpost (sub-zone) when it has any recipe, else the whole
-- zone. A recipe is in a sub-zone when its place names it ("Three Corners, Redridge
-- Mountains") or its NPC stands within NEAR map units of the player in that zone
-- (most researched places name only the zone). Only sources this character's
-- faction can use count, suggested ones included (RecipeDetail decides that).
--   char.ui.locationFilter = true   -- the window's Location button is on
-- Entering an area with recipes this character does not know and has the Cooking
-- skill for shows a pop-up once per area per session (off with /fchef quiet).
local NEAR = 5               -- map units (0-100) around the player that count as "this town"
local SETTLE_SECONDS = 2     -- zone events come in bursts; wait for them to settle
local LOGIN_SECONDS = 6      -- after the What's new letter (about 4 s after login)

local cache = {}             -- key = zone|sub -> { recipes = { [id] = true }, name = area name }
local notified = {}          -- area name -> true, this session

local function lower(text)
    return tostring(text or ""):lower()
end

local function contains(text, name)
    return name ~= "" and lower(text):find(lower(name), 1, true) ~= nil
end

-- Where the player is: zone and sub-zone names, and the position on the zone's map.
local function currentArea()
    local zone = (GetZoneText and GetZoneText()) or ""
    local sub = (GetSubZoneText and GetSubZoneText()) or ""
    if sub == zone then sub = "" end
    local area = { zone = zone, sub = sub }
    local best = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local mapID = best and (FC.Geo.ZoneMapID(best) or best)
    local pos = mapID and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapID, "player")
    if pos then
        local x, y = pos:GetXY()
        if x and y and (x > 0 or y > 0) then area.x, area.y = x * 100, y * 100 end
    end
    return area
end

local function inZone(location, area)
    local place = location.zone or ""
    if place == "" or area.zone == "" then return false end
    return lower(FC.ZoneOf(place)) == lower(area.zone) or contains(place, area.zone)
end

local function inSubZone(location, area)
    if area.sub == "" then return false end
    if contains(location.zone, area.sub) then return true end
    if location.x and location.y and area.x and inZone(location, area) then
        local dx, dy = location.x - area.x, location.y - area.y
        return dx * dx + dy * dy <= NEAR * NEAR
    end
    return false
end

-- Recipes learnable here, and the name of the area they are for.
local function compute(area)
    local inSub, inWholeZone = {}, {}
    for _, recipeID in ipairs(FC:PrimaryRecipeIDs()) do
        local detail = FC:RecipeDetail(recipeID)
        for _, location in ipairs(detail and detail.locations or {}) do
            if inSubZone(location, area) then
                inSub[recipeID], inWholeZone[recipeID] = true, true
            elseif inZone(location, area) then
                inWholeZone[recipeID] = true
            end
        end
    end
    if next(inSub) then return { recipes = inSub, name = area.sub } end
    return { recipes = inWholeZone, name = area.zone }
end

-- { [recipeID] = true }, area name. Cached per zone|sub-zone, so walking around
-- inside one town does not redo the work.
function FC:RecipesHere()
    local area = currentArea()
    local key = area.zone .. "|" .. area.sub
    if not cache[key] then cache[key] = compute(area) end
    return cache[key].recipes, cache[key].name
end

function FC:LocationFilterOn()
    return self.char.ui and self.char.ui.locationFilter or false
end

function FC:ToggleLocationFilter()
    self.char.ui = self.char.ui or {}
    self.char.ui.locationFilter = not self.char.ui.locationFilter or nil
    wipe(cache)   -- recorded NPC positions may have changed since
    self:RefreshLists()
end

-- Opens the window on the recipes here (the pop-up's Show button). The buff
-- filter is cleared so none of them is hidden.
function FC:ShowRecipesHere()
    self.char.ui = self.char.ui or {}
    self.char.ui.locationFilter = true
    self.char.ui.buffFilter = nil
    if not (ForeverChefFrame and ForeverChefFrame:IsShown()) then self:ToggleWindow() end
    self:RefreshLists()
end

-- Pop-up ---------------------------------------------------------------------------

local pending

local function checkArea()
    pending = nil
    if not FC.char or FC.char.quiet then return end
    if InCombatLockdown and InCombatLockdown() then
        FC.areaCheckAfterCombat = true
        return
    end
    local skill = FC:PlayerCookingSkill()
    if not skill then return end   -- no Cooking on this character
    local here, name = FC:RecipesHere()
    if not name or name == "" or notified[name] then return end
    local count = 0
    for recipeID in pairs(here) do
        local needed = FC.CookingSkill and FC.CookingSkill[recipeID]
        if not FC:IsRecipeKnown(recipeID) and (not needed or needed <= skill) then count = count + 1 end
    end
    if count == 0 then return end
    notified[name] = true
    FC:ShowToast(string.format(count == 1 and "%d Cooking recipe you can learn is in %s."
        or "%d Cooking recipes you can learn are in %s.", count, name),
        { label = "Show recipes", run = function() FC:ShowRecipesHere() end })
end

local function scheduleCheck(delay)
    FC.listsDirty = true   -- the window's Location list follows the player
    if pending then return end
    pending = true
    C_Timer.After(delay or SETTLE_SECONDS, checkArea)
end

FC:On("ZONE_CHANGED", function() scheduleCheck() end)
FC:On("ZONE_CHANGED_INDOORS", function() scheduleCheck() end)
FC:On("ZONE_CHANGED_NEW_AREA", function() scheduleCheck() end)
FC:On("PLAYER_ENTERING_WORLD", function() scheduleCheck(LOGIN_SECONDS) end)
FC:On("PLAYER_REGEN_ENABLED", function()
    if FC.areaCheckAfterCombat then
        FC.areaCheckAfterCombat = nil
        scheduleCheck()
    end
end)
