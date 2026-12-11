local ADDON_NAME, FC = ...

-- Small pop-up for "learned something" messages, shown instead of chat lines.
-- Starts at the top centre of the screen; Shift+drag its gold border to move it (saved
-- per character). Clicks on the middle pass through to the game world; a pop-up
-- with an action (e.g. "Show") has one button, the only other part that takes the mouse.
local WIDTH = 340
local SHOW_SECONDS = 5
local ACTION_SECONDS = 12            -- pop-ups with a button stay longer
local FADE_SECONDS = 0.6
local EDGE = 6                      -- grab area along the border, in pixels
local GOLD = { 1.00, 0.82, 0.20, 1 }
local BACKGROUND = { 0, 0, 0, 0.72 }

local toast
local queue = {}

local function settings()
    FC.char.ui = FC.char.ui or {}
    return FC.char.ui
end

-- Top centre, above the zone name and error messages that the game shows lower down.
local function defaultAnchor()
    return "TOP", UIParent, "TOP", 0, -60
end

local function applyPosition()
    toast:ClearAllPoints()
    local saved = settings().toastPoint
    if saved then
        toast:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
    else
        toast:SetPoint(defaultAnchor())
    end
end

local function savePosition()
    local point, _, relativePoint, x, y = toast:GetPoint(1)
    settings().toastPoint = { point, relativePoint, x, y }
end

local function showNext()
    local entry = table.remove(queue, 1)
    if not entry then
        toast.action = nil
        toast.actionButton:Hide()
        toast:Hide()
        return
    end
    toast.text:SetText(entry.message)
    toast.action = entry.action
    local height = toast.text:GetStringHeight() + 36
    if entry.action then
        toast.actionButton.label:SetText(entry.action.label)
        toast.actionButton:Show()
        height = height + 26
    else
        toast.actionButton:Hide()
    end
    toast:SetHeight(math.max(44, height))
    toast.remaining = entry.action and ACTION_SECONDS or SHOW_SECONDS
    toast:SetAlpha(1)
    toast:Show()
end

-- Thin mouse-enabled strips along each side: the only part of the toast that
-- takes the mouse, so Shift+drag on the border moves it and the rest clicks through.
local function addGrabEdge(side)
    local edge = CreateFrame("Frame", nil, toast)
    if side == "TOP" or side == "BOTTOM" then
        edge:SetPoint(side .. "LEFT")
        edge:SetPoint(side .. "RIGHT")
        edge:SetHeight(EDGE)
    else
        edge:SetPoint("TOP" .. side)
        edge:SetPoint("BOTTOM" .. side)
        edge:SetWidth(EDGE)
    end
    edge:EnableMouse(true)
    edge:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" and IsShiftKeyDown() then
            toast.moving = true
            toast:StartMoving()
        end
    end)
    edge:SetScript("OnMouseUp", function()
        if not toast.moving then return end
        toast.moving = nil
        toast:StopMovingOrSizing()
        savePosition()
    end)
    edge:SetScript("OnEnter", function(self)
        toast.hovered = true
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Shift+drag the border to move", 1, 1, 1)
        GameTooltip:Show()
    end)
    edge:SetScript("OnLeave", function()
        toast.hovered = nil
        GameTooltip:Hide()
    end)
end

local function createToast()
    toast = CreateFrame("Frame", "ForeverChefToast", UIParent, "BackdropTemplate")
    toast:SetSize(WIDTH, 44)
    toast:SetFrameStrata("DIALOG")
    toast:SetClampedToScreen(true)
    toast:SetMovable(true)
    toast:EnableMouse(false)
    toast:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
    toast:SetBackdropColor(unpack(BACKGROUND))
    toast:SetBackdropBorderColor(unpack(GOLD))

    local icon = FC:CreateBrandIcon(toast, 22)
    icon:SetPoint("TOPLEFT", 10, -10)

    local title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 1)
    title:SetText("Forever Chef")
    title:SetTextColor(unpack(GOLD))

    toast.text = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    toast.text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    toast.text:SetWidth(WIDTH - 60)
    toast.text:SetJustifyH("LEFT")
    toast.text:SetWordWrap(true)
    toast.text:SetTextColor(1, 1, 1)

    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do addGrabEdge(side) end

    -- The action button (hidden on plain messages).
    local action = CreateFrame("Button", nil, toast, "BackdropTemplate")
    action:SetSize(110, 22)
    action:SetPoint("BOTTOMRIGHT", -10, 10)
    action:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    action:SetBackdropColor(0.12, 0.10, 0.04, 1)
    action:SetBackdropBorderColor(unpack(GOLD))
    action.label = action:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    action.label:SetPoint("CENTER")
    action.label:SetTextColor(unpack(GOLD))
    local shine = action:CreateTexture(nil, "HIGHLIGHT")
    shine:SetAllPoints()
    shine:SetColorTexture(1, 0.82, 0.2, 0.15)
    action:SetScript("OnEnter", function() toast.hovered = true end)
    action:SetScript("OnLeave", function() toast.hovered = nil end)
    action:SetScript("OnClick", function()
        local run = toast.action and toast.action.run
        toast.hovered = nil
        showNext()
        if run then run() end
    end)
    action:Hide()
    toast.actionButton = action

    -- Count down while visible; pause while hovered or being moved, then fade.
    toast:SetScript("OnUpdate", function(self, elapsed)
        if self.hovered or self.moving then
            self:SetAlpha(1)
            return
        end
        self.remaining = self.remaining - elapsed
        if self.remaining <= 0 then
            showNext()
        elseif self.remaining < FADE_SECONDS then
            self:SetAlpha(self.remaining / FADE_SECONDS)
        end
    end)

    applyPosition()
    toast:Hide()
end

local MAX_WAITING = 3

-- Queues a message, optionally with `action` = { label = "Show", run = function }.
-- Repeats of the message on screen or already waiting are dropped, and only the
-- newest few wait, so pop-ups cannot pile up.
function FC:ShowToast(message, action)
    if not toast then createToast() end
    if toast:IsShown() and toast.text:GetText() == message then return end
    for _, waiting in ipairs(queue) do
        if waiting.message == message then return end
    end
    table.insert(queue, { message = message, action = action })
    while #queue > MAX_WAITING do table.remove(queue, 1) end
    if not toast:IsShown() then showNext() end
end

function FC:ResetToastPosition()
    settings().toastPoint = nil
    if toast then applyPosition() end
end
