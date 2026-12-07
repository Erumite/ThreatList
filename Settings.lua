local _, NS = ...

local SettingsUI = {}
NS.SettingsUI = SettingsUI

-- Standalone, completely isolated options window.
-- Intentionally does NOT register with Blizzard's Settings / InterfaceOptions /
-- UIPanelWindows / UISpecialFrames globals so it can NEVER propagate UI taint
-- to bags (UseContainerItem) or secure frames.
local window
local controls = {}

-- ---------------------------------------------------------------------------
-- Widget Helpers
-- ---------------------------------------------------------------------------

local function AddBorder(frame, r, g, b, a)
    local t = frame:CreateTexture(nil, "BORDER")
    t:SetColorTexture(r, g, b, a)
    t:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    t:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    t:SetHeight(1)

    local bo = frame:CreateTexture(nil, "BORDER")
    bo:SetColorTexture(r, g, b, a)
    bo:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    bo:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    bo:SetHeight(1)

    local l = frame:CreateTexture(nil, "BORDER")
    l:SetColorTexture(r, g, b, a)
    l:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    l:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    l:SetWidth(1)

    local ri = frame:CreateTexture(nil, "BORDER")
    ri:SetColorTexture(r, g, b, a)
    ri:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    ri:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    ri:SetWidth(1)
end

local function CreateSectionHeader(parent, text, anchorTo, yOffset)
    local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, yOffset)
    fs:SetText(text)
    return fs
end

local function CreateCheckbox(parent, label, anchorTo, yOffset, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, yOffset)
    cb:SetSize(24, 24)

    local text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    text:SetText(label)
    cb.labelText = text

    cb:SetScript("OnClick", function(self)
        local checked = self:GetChecked() and true or false
        onClick(checked)
        SettingsUI:Refresh()
    end)

    return cb
end

local function CreateChoiceButtons(parent, choices, anchorTo, yOffset, onSelect)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, yOffset)
    holder:SetSize(410, 24)
    holder.buttons = {}

    local x = 0
    for i = 1, #choices do
        local choice = choices[i]
        local btn = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
        btn:SetSize(choice.width or 72, 22)
        btn:SetPoint("LEFT", holder, "LEFT", x, 0)
        btn:SetText(choice.label)
        btn.value = choice.value
        btn:SetScript("OnClick", function()
            onSelect(choice.value)
            SettingsUI:Refresh()
        end)
        holder.buttons[i] = btn
        x = x + (choice.width or 72) + 6
    end

    return holder
end

local function HighlightChoiceGroup(holder, selectedValue, disabled)
    if not holder or not holder.buttons then
        return
    end
    for i = 1, #holder.buttons do
        local btn = holder.buttons[i]
        if disabled then
            btn:Disable()
            btn:SetAlpha(0.45)
        else
            btn:Enable()
            if btn.value == selectedValue then
                btn:SetAlpha(1.0)
                if btn.LockHighlight then
                    btn:LockHighlight()
                end
            else
                btn:SetAlpha(0.75)
                if btn.UnlockHighlight then
                    btn:UnlockHighlight()
                end
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Refresh Controls from NS.db
-- ---------------------------------------------------------------------------

function SettingsUI:Refresh()
    if not window or not NS.db then
        return
    end

    local db = NS.db

    if controls.locked then
        controls.locked:SetChecked(db.locked and true or false)
    end
    if controls.ooc then
        controls.ooc:SetChecked(db.showOutOfCombat and true or false)
    end
    if controls.iconPos then
        HighlightChoiceGroup(controls.iconPos, db.npIconPos or "left", false)
    end
    if controls.iconSizeText then
        controls.iconSizeText:SetText(string.format("Icon Size: %dpx", db.npIconSize or 18))
    end
    if controls.iconPartyOnly then
        controls.iconPartyOnly:SetChecked(db.npIconPartyOnly and true or false)
    end
    if controls.glowEnabled then
        controls.glowEnabled:SetChecked(db.npGlowEnabled ~= false)
    end
    if controls.glowAuto then
        controls.glowAuto:SetChecked(db.npGlowAuto ~= false)
        if db.npGlowEnabled == false then
            controls.glowAuto:Disable()
            controls.glowAuto:SetAlpha(0.45)
        else
            controls.glowAuto:Enable()
            controls.glowAuto:SetAlpha(1.0)
        end
    end
    if controls.detectedRoleText and NS.Threat and NS.Threat.ResolvePlayerRole then
        local role, reason = NS.Threat.ResolvePlayerRole()
        controls.detectedRoleText:SetText(
            string.format("|cffaaaaaaCurrent auto-detected mode:|r |cffffffff%s|r |cff888888(%s)|r", role, reason or "")
        )
    end
    if controls.glowManual then
        local manualDisabled = (db.npGlowEnabled == false) or (db.npGlowAuto ~= false)
        HighlightChoiceGroup(controls.glowManual, db.npGlowMode or "dps", manualDisabled)
    end
    if controls.glowPartyOnly then
        controls.glowPartyOnly:SetChecked(db.npGlowPartyOnly and true or false)
    end
    if controls.debugLogging then
        controls.debugLogging:SetChecked(db.debugLogging and true or false)
    end
    if controls.debugCountText then
        local count = (type(db.debugLog) == "table") and #db.debugLog or 0
        controls.debugCountText:SetText(string.format("|cffaaaaaaEntries: %d / %d|r", count, NS.MAX_DEBUG_ENTRIES or 500))
    end
end

-- ---------------------------------------------------------------------------
-- Standalone Options Window Construction
-- ---------------------------------------------------------------------------

function SettingsUI:Initialize()
    if window then
        return
    end

    window = CreateFrame("Frame", "ThreatListOptionsWindow", UIParent)
    window:SetSize(450, 525)
    window:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function(self) self:StartMoving() end)
    window:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    window:Hide() -- Always starts hidden so it never intercepts clicks in-game

    local bg = window:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(window)
    bg:SetColorTexture(0.06, 0.07, 0.10, 0.94)
    AddBorder(window, 0.30, 0.34, 0.44, 0.95)

    local titleBar = window:CreateTexture(nil, "ARTWORK")
    titleBar:SetPoint("TOPLEFT", window, "TOPLEFT", 1, -1)
    titleBar:SetPoint("TOPRIGHT", window, "TOPRIGHT", -1, -1)
    titleBar:SetHeight(30)
    titleBar:SetColorTexture(0.10, 0.12, 0.18, 0.95)

    local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", titleBar, "LEFT", 12, 0)
    title:SetText("ThreatList Settings  |cff888888v" .. (NS.version or "1.0.0") .. "|r")

    local closeBtn = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    closeBtn:SetSize(24, 22)
    closeBtn:SetPoint("RIGHT", titleBar, "RIGHT", -6, 0)
    closeBtn:SetText("X")
    closeBtn:SetScript("OnClick", function()
        window:Hide()
    end)

    local topAnchor = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    topAnchor:SetPoint("TOPLEFT", window, "TOPLEFT", 16, -40)
    topAnchor:SetText("Drag title bar to move  •  Type /tl options to toggle")
    topAnchor:SetTextColor(0.65, 0.70, 0.78, 1.0)

    -- Section 1: Enemy List HUD
    local secHud = CreateSectionHeader(window, "Enemy List HUD", topAnchor, -12)

    controls.locked = CreateCheckbox(window, "Lock frame position (mouse-transparent)", secHud, -6, function(checked)
        NS.db.locked = checked
        if NS.UI and NS.UI.ApplySettings then
            NS.UI:ApplySettings()
        end
    end)

    controls.ooc = CreateCheckbox(window, "Show ENEMIES header out of combat", controls.locked, -2, function(checked)
        NS.db.showOutOfCombat = checked
        if NS.UI and NS.UI.ApplySettings then
            NS.UI:ApplySettings()
        end
        NS.RequestUpdate(true)
    end)

    local hudActions = CreateFrame("Frame", nil, window)
    hudActions:SetPoint("TOPLEFT", controls.ooc, "BOTTOMLEFT", 0, -6)
    hudActions:SetSize(320, 24)

    local testBtn = CreateFrame("Button", nil, hudActions, "UIPanelButtonTemplate")
    testBtn:SetSize(130, 22)
    testBtn:SetPoint("LEFT", hudActions, "LEFT", 0, 0)
    testBtn:SetText("Toggle Preview")
    testBtn:SetScript("OnClick", function()
        NS.testMode = not NS.testMode
        if NS.testMode then
            NS.UI:RenderTestMode()
        else
            NS.RequestUpdate(true)
        end
    end)

    local resetBtn = CreateFrame("Button", nil, hudActions, "UIPanelButtonTemplate")
    resetBtn:SetSize(130, 22)
    resetBtn:SetPoint("LEFT", testBtn, "RIGHT", 8, 0)
    resetBtn:SetText("Reset Defaults")
    resetBtn:SetScript("OnClick", function()
        NS.testMode = false
        NS.ResetDB()
        SettingsUI:Refresh()
    end)

    -- Section 2: Nameplate Threat Icons
    local secIcon = CreateSectionHeader(window, "Nameplate Threat Icons", hudActions, -14)

    local iconPosLabel = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    iconPosLabel:SetPoint("TOPLEFT", secIcon, "BOTTOMLEFT", 0, -6)
    iconPosLabel:SetText("Icon Position Relative to Health Bar:")

    controls.iconPos = CreateChoiceButtons(window, {
        { value = "left",   label = "Left",   width = 68 },
        { value = "right",  label = "Right",  width = 68 },
        { value = "top",    label = "Above",  width = 68 },
        { value = "bottom", label = "Below",  width = 68 },
        { value = "off",    label = "Off",    width = 68 },
    }, iconPosLabel, -4, function(val)
        NS.db.npIconPos = val
        if NS.Nameplates and NS.Nameplates.UpdateAll then
            NS.Nameplates:UpdateAll()
        end
    end)

    local sizeRow = CreateFrame("Frame", nil, window)
    sizeRow:SetPoint("TOPLEFT", controls.iconPos, "BOTTOMLEFT", 0, -6)
    sizeRow:SetSize(260, 22)

    local minusBtn = CreateFrame("Button", nil, sizeRow, "UIPanelButtonTemplate")
    minusBtn:SetSize(26, 22)
    minusBtn:SetPoint("LEFT", sizeRow, "LEFT", 0, 0)
    minusBtn:SetText("-")
    minusBtn:SetScript("OnClick", function()
        local sz = math.max(10, (NS.db.npIconSize or 18) - 2)
        NS.db.npIconSize = sz
        if NS.Nameplates and NS.Nameplates.UpdateAll then
            NS.Nameplates:UpdateAll()
        end
        SettingsUI:Refresh()
    end)

    local plusBtn = CreateFrame("Button", nil, sizeRow, "UIPanelButtonTemplate")
    plusBtn:SetSize(26, 22)
    plusBtn:SetPoint("LEFT", minusBtn, "RIGHT", 4, 0)
    plusBtn:SetText("+")
    plusBtn:SetScript("OnClick", function()
        local sz = math.min(36, (NS.db.npIconSize or 18) + 2)
        NS.db.npIconSize = sz
        if NS.Nameplates and NS.Nameplates.UpdateAll then
            NS.Nameplates:UpdateAll()
        end
        SettingsUI:Refresh()
    end)

    controls.iconSizeText = sizeRow:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    controls.iconSizeText:SetPoint("LEFT", plusBtn, "RIGHT", 10, 0)

    controls.iconPartyOnly = CreateCheckbox(
        window,
        "Only show nameplate threat icons while in a party or raid",
        sizeRow,
        -4,
        function(checked)
            NS.db.npIconPartyOnly = checked
            if NS.Nameplates and NS.Nameplates.UpdateAll then
                NS.Nameplates:UpdateAll()
            end
        end
    )

    -- Section 3: Nameplate Threat Glow
    local secGlow = CreateSectionHeader(window, "Nameplate Threat Glow", controls.iconPartyOnly, -14)

    controls.glowEnabled = CreateCheckbox(window, "Enable threat glow around enemy nameplates", secGlow, -6, function(checked)
        NS.db.npGlowEnabled = checked
        if NS.Nameplates and NS.Nameplates.UpdateAll then
            NS.Nameplates:UpdateAll()
        end
    end)

    controls.glowAuto = CreateCheckbox(
        window,
        "Auto-detect Tank / DPS glow from class & form/stance",
        controls.glowEnabled,
        -2,
        function(checked)
            NS.db.npGlowAuto = checked
            if NS.Nameplates and NS.Nameplates.UpdateAll then
                NS.Nameplates:UpdateAll()
            end
        end
    )

    controls.detectedRoleText = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    controls.detectedRoleText:SetPoint("TOPLEFT", controls.glowAuto, "BOTTOMLEFT", 28, -2)

    local manualLabel = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    manualLabel:SetPoint("TOPLEFT", controls.detectedRoleText, "BOTTOMLEFT", -28, -8)
    manualLabel:SetText("Manual Glow Mode (used when Auto-detect is unchecked):")

    controls.glowManual = CreateChoiceButtons(window, {
        { value = "dps",  label = "DPS (80%+)",          width = 110 },
        { value = "tank", label = "Tank (Not Red Star)", width = 140 },
        { value = "all",  label = "All Tiers",           width = 96 },
    }, manualLabel, -4, function(val)
        NS.db.npGlowAuto = false
        NS.db.npGlowEnabled = true
        NS.db.npGlowMode = val
        if NS.Nameplates and NS.Nameplates.UpdateAll then
            NS.Nameplates:UpdateAll()
        end
    end)

    controls.glowPartyOnly = CreateCheckbox(
        window,
        "Only show nameplate glow while in a party or raid",
        controls.glowManual,
        -6,
        function(checked)
            NS.db.npGlowPartyOnly = checked
            if NS.Nameplates and NS.Nameplates.UpdateAll then
                NS.Nameplates:UpdateAll()
            end
        end
    )

    -- Section 4: Debug Logging (Opt-In, Zero Overhead When Off)
    local secDebug = CreateSectionHeader(window, "Diagnostics", controls.glowPartyOnly, -14)

    controls.debugLogging = CreateCheckbox(
        window,
        "Enable debug logging (writes to SavedVariables on /reload)",
        secDebug,
        -6,
        function(checked)
            NS.db.debugLogging = checked
            if checked and NS.DebugLog then
                NS.DebugLog("SYS", "Debug logging enabled via Options (v" .. (NS.version or "1.0.0") .. ")")
            end
        end
    )

    local debugRow = CreateFrame("Frame", nil, window)
    debugRow:SetPoint("TOPLEFT", controls.debugLogging, "BOTTOMLEFT", 0, -6)
    debugRow:SetSize(410, 24)

    local snapBtn = CreateFrame("Button", nil, debugRow, "UIPanelButtonTemplate")
    snapBtn:SetSize(120, 22)
    snapBtn:SetPoint("LEFT", debugRow, "LEFT", 0, 0)
    snapBtn:SetText("Snapshot Target")
    snapBtn:SetScript("OnClick", function()
        if NS.RunDebugSnapshot then
            NS.RunDebugSnapshot()
        end
    end)

    local clearBtn = CreateFrame("Button", nil, debugRow, "UIPanelButtonTemplate")
    clearBtn:SetSize(96, 22)
    clearBtn:SetPoint("LEFT", snapBtn, "RIGHT", 6, 0)
    clearBtn:SetText("Clear Log")
    clearBtn:SetScript("OnClick", function()
        if NS.ClearDebugLog then
            NS.ClearDebugLog()
        end
        NS.Print("Debug log cleared.")
    end)

    controls.debugCountText = debugRow:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    controls.debugCountText:SetPoint("LEFT", clearBtn, "RIGHT", 10, 0)

    window:SetScript("OnShow", function()
        SettingsUI:Refresh()
    end)

    SettingsUI:Refresh()
end

function SettingsUI:Open()
    if not window then
        SettingsUI:Initialize()
    end
    if window:IsShown() then
        window:Hide()
    else
        SettingsUI:Refresh()
        window:Show()
    end
end
