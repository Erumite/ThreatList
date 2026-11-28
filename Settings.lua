local _, NS = ...

local SettingsUI = {}
NS.SettingsUI = SettingsUI

local panel
local category
local controls = {}

-- ---------------------------------------------------------------------------
-- Widget Helpers (Zero-Taint Standard Blizzard Templates)
-- ---------------------------------------------------------------------------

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

    local text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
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
    holder:SetSize(460, 24)
    holder.buttons = {}

    local x = 0
    for i = 1, #choices do
        local choice = choices[i]
        local btn = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
        btn:SetSize(choice.width or 76, 22)
        btn:SetPoint("LEFT", holder, "LEFT", x, 0)
        btn:SetText(choice.label)
        btn.value = choice.value
        btn:SetScript("OnClick", function()
            onSelect(choice.value)
            SettingsUI:Refresh()
        end)
        holder.buttons[i] = btn
        x = x + (choice.width or 76) + 6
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
    if not panel or not NS.db then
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
end

-- ---------------------------------------------------------------------------
-- Panel Construction & Registration
-- ---------------------------------------------------------------------------

function SettingsUI:Initialize()
    if panel then
        return
    end

    panel = CreateFrame("Frame", "ThreatListSettingsPanel", UIParent)
    panel.name = "ThreatList"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText("ThreatList  |cff888888v" .. (NS.version or "1.0.0") .. "|r")

    local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    subtitle:SetText("FFXIV-style Enemy List & Nameplate Threat Indicators")

    -- Section 1: Enemy List HUD
    local secHud = CreateSectionHeader(panel, "Enemy List HUD", subtitle, -16)

    controls.locked = CreateCheckbox(panel, "Lock frame position (mouse-transparent)", secHud, -8, function(checked)
        NS.db.locked = checked
        if NS.UI and NS.UI.ApplySettings then
            NS.UI:ApplySettings()
        end
    end)

    controls.ooc = CreateCheckbox(panel, "Show ENEMIES header out of combat", controls.locked, -4, function(checked)
        NS.db.showOutOfCombat = checked
        if NS.UI and NS.UI.ApplySettings then
            NS.UI:ApplySettings()
        end
        NS.RequestUpdate(true)
    end)

    local hudActions = CreateFrame("Frame", nil, panel)
    hudActions:SetPoint("TOPLEFT", controls.ooc, "BOTTOMLEFT", 0, -8)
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
    local secIcon = CreateSectionHeader(panel, "Nameplate Threat Icons", hudActions, -18)

    local iconPosLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    iconPosLabel:SetPoint("TOPLEFT", secIcon, "BOTTOMLEFT", 0, -8)
    iconPosLabel:SetText("Icon Position Relative to Health Bar:")

    controls.iconPos = CreateChoiceButtons(panel, {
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

    local sizeRow = CreateFrame("Frame", nil, panel)
    sizeRow:SetPoint("TOPLEFT", controls.iconPos, "BOTTOMLEFT", 0, -8)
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

    controls.iconSizeText = sizeRow:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    controls.iconSizeText:SetPoint("LEFT", plusBtn, "RIGHT", 10, 0)

    controls.iconPartyOnly = CreateCheckbox(
        panel,
        "Only show nameplate threat icons while in a party or raid",
        sizeRow,
        -6,
        function(checked)
            NS.db.npIconPartyOnly = checked
            if NS.Nameplates and NS.Nameplates.UpdateAll then
                NS.Nameplates:UpdateAll()
            end
        end
    )

    -- Section 3: Nameplate Threat Glow
    local secGlow = CreateSectionHeader(panel, "Nameplate Threat Glow", controls.iconPartyOnly, -18)

    controls.glowEnabled = CreateCheckbox(panel, "Enable threat glow around enemy nameplates", secGlow, -8, function(checked)
        NS.db.npGlowEnabled = checked
        if NS.Nameplates and NS.Nameplates.UpdateAll then
            NS.Nameplates:UpdateAll()
        end
    end)

    controls.glowAuto = CreateCheckbox(
        panel,
        "Auto-detect Tank / DPS glow from class & form/stance (e.g. Bear vs Cat, Defensive Stance)",
        controls.glowEnabled,
        -4,
        function(checked)
            NS.db.npGlowAuto = checked
            if NS.Nameplates and NS.Nameplates.UpdateAll then
                NS.Nameplates:UpdateAll()
            end
        end
    )

    controls.detectedRoleText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    controls.detectedRoleText:SetPoint("TOPLEFT", controls.glowAuto, "BOTTOMLEFT", 28, -2)

    local manualLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    manualLabel:SetPoint("TOPLEFT", controls.detectedRoleText, "BOTTOMLEFT", -28, -10)
    manualLabel:SetText("Manual Glow Mode (used when Auto-detect is unchecked):")

    controls.glowManual = CreateChoiceButtons(panel, {
        { value = "dps",  label = "DPS (80%+)",         width = 110 },
        { value = "tank", label = "Tank (Not Red Star)", width = 140 },
        { value = "all",  label = "All Tiers",          width = 96 },
    }, manualLabel, -4, function(val)
        NS.db.npGlowAuto = false
        NS.db.npGlowEnabled = true
        NS.db.npGlowMode = val
        if NS.Nameplates and NS.Nameplates.UpdateAll then
            NS.Nameplates:UpdateAll()
        end
    end)

    controls.glowPartyOnly = CreateCheckbox(
        panel,
        "Only show nameplate glow while in a party or raid",
        controls.glowManual,
        -8,
        function(checked)
            NS.db.npGlowPartyOnly = checked
            if NS.Nameplates and NS.Nameplates.UpdateAll then
                NS.Nameplates:UpdateAll()
            end
        end
    )

    panel:SetScript("OnShow", function()
        SettingsUI:Refresh()
    end)

    -- Register with modern WoW 10.0+/12.0+/Forever Settings API (with legacy fallback)
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, panel, "ThreatList")
        if ok and cat then
            category = cat
            pcall(Settings.RegisterAddOnCategory, category)
        end
    elseif InterfaceOptions_AddCategory then
        pcall(InterfaceOptions_AddCategory, panel)
    end

    SettingsUI:Refresh()
end

function SettingsUI:Open()
    if Settings and Settings.OpenToCategory and category and category.GetID then
        Settings.OpenToCategory(category:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory and panel then
        InterfaceOptionsFrame_OpenToCategory(panel)
    else
        NS.Print("Open ESC -> Options -> AddOns -> ThreatList to configure settings.")
    end
end
