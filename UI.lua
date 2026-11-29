local _, NS = ...

local UI = {}
NS.UI = UI

local ROW_HEIGHT = 28
local ROW_SPACING = 3
local HEADER_HEIGHT = 18
local ICON_SIZE = 18
local HEALTH_BAR_HEIGHT = 6
local CAST_BAR_HEIGHT = 15
local CAST_BAR_GAP = 8

local BAR_TEXTURE = "Interface\\Buttons\\WHITE8x8"

-- FFXIV-inspired palette
local COLORS = {
    rowBg         = { 0.04, 0.05, 0.08, 0.78 },
    rowBgTarget   = { 0.24, 0.18, 0.05, 0.42 },
    rowBorder     = { 0.18, 0.20, 0.26, 0.85 },
    targetBorder  = { 0.98, 0.84, 0.36, 0.95 },
    hpBg          = { 0.05, 0.03, 0.04, 0.92 },
    hpFill        = { 0.88, 0.24, 0.26, 1.00 },
    hpFillBoss    = { 0.92, 0.26, 0.36, 1.00 },
    hpBorder      = { 0.02, 0.02, 0.03, 0.95 },
    castBg        = { 0.06, 0.05, 0.07, 0.90 },
    castFill      = { 0.94, 0.66, 0.18, 1.00 },
    castNoInt     = { 0.72, 0.20, 0.24, 1.00 },
    castBorder    = { 0.24, 0.20, 0.16, 0.95 },
    headerBg      = { 0.08, 0.10, 0.14, 0.88 },
    nameText      = { 1.00, 1.00, 1.00, 1.00 },
    castText      = { 1.00, 1.00, 1.00, 1.00 },
}

local rootFrame
local headerFrame
local rows = {}
local activeFallbackCasts = {}

-- ---------------------------------------------------------------------------
-- Frame Helpers
-- ---------------------------------------------------------------------------

local function AddBorder(frame, r, g, b, a, thickness)
    thickness = thickness or 1
    local borders = {}

    local top = frame:CreateTexture(nil, "BORDER")
    top:SetColorTexture(r, g, b, a)
    top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    top:SetHeight(thickness)
    borders.top = top

    local bottom = frame:CreateTexture(nil, "BORDER")
    bottom:SetColorTexture(r, g, b, a)
    bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    bottom:SetHeight(thickness)
    borders.bottom = bottom

    local left = frame:CreateTexture(nil, "BORDER")
    left:SetColorTexture(r, g, b, a)
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    left:SetWidth(thickness)
    borders.left = left

    local right = frame:CreateTexture(nil, "BORDER")
    right:SetColorTexture(r, g, b, a)
    right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    right:SetWidth(thickness)
    borders.right = right

    return borders
end

-- ---------------------------------------------------------------------------
-- Row Creation
-- ---------------------------------------------------------------------------

local function CreateEnemyRow(parent, index)
    local rowWidth = (NS.db and NS.db.rowWidth) or NS.DEFAULTS.rowWidth
    local castWidth = (NS.db and NS.db.castBarWidth) or NS.DEFAULTS.castBarWidth

    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(rowWidth, ROW_HEIGHT)
    row:EnableMouse(false) -- Display-only HUD: never intercepts clicks or camera drag

    -- Subtle dark card backdrop
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(row)
    row.bg:SetColorTexture(unpack(COLORS.rowBg))

    row.borders = AddBorder(row, unpack(COLORS.rowBorder))

    -- Target highlight glow (sits ABOVE row.bg, strictly BELOW row.content so it never dims icon/text/bar)
    row.targetGlow = CreateFrame("Frame", nil, row)
    row.targetGlow:SetAllPoints(row)
    row.targetGlow:SetFrameLevel(row:GetFrameLevel() + 1)
    row.targetGlow.bg = row.targetGlow:CreateTexture(nil, "BACKGROUND")
    row.targetGlow.bg:SetAllPoints(row.targetGlow)
    row.targetGlow.bg:SetColorTexture(unpack(COLORS.rowBgTarget))
    row.targetGlow.borders = AddBorder(row.targetGlow, unpack(COLORS.targetBorder))

    row.targetGlow.accent = row.targetGlow:CreateTexture(nil, "OVERLAY")
    row.targetGlow.accent:SetColorTexture(unpack(COLORS.targetBorder))
    row.targetGlow.accent:SetPoint("TOPLEFT", row.targetGlow, "TOPLEFT", 0, 0)
    row.targetGlow.accent:SetPoint("BOTTOMLEFT", row.targetGlow, "BOTTOMLEFT", 0, 0)
    row.targetGlow.accent:SetWidth(3)
    row.targetGlow:SetAlpha(0)

    -- Foreground content container (strictly above targetGlow so icons, text, and bars stay 100% crisp)
    local content = CreateFrame("Frame", nil, row)
    content:SetAllPoints(row)
    content:SetFrameLevel(row:GetFrameLevel() + 3)
    content:EnableMouse(false)
    row.content = content

    -- Left: Threat Icon
    row.icon = content:CreateTexture(nil, "OVERLAY")
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", content, "LEFT", 6, 0)

    -- Center-Top: Enemy Name (outlined + shadowed for crisp legibility)
    row.nameText = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if row.nameText.GetFont and row.nameText.SetFont then
        local fontPath, fontSize = row.nameText:GetFont()
        if fontPath then
            row.nameText:SetFont(fontPath, fontSize or 11, "OUTLINE")
        end
    end
    row.nameText:SetPoint("TOPLEFT", content, "TOPLEFT", ICON_SIZE + 12, -3)
    row.nameText:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, -3)
    row.nameText:SetJustifyH("LEFT")
    row.nameText:SetWordWrap(false)
    row.nameText:SetTextColor(unpack(COLORS.nameText))
    row.nameText:SetShadowOffset(1, -1)
    row.nameText:SetShadowColor(0, 0, 0, 1.0)

    -- Center-Bottom: Small Health Bar directly below the name
    local hpContainer = CreateFrame("Frame", nil, content)
    hpContainer:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", ICON_SIZE + 12, 4)
    hpContainer:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -6, 4)
    hpContainer:SetHeight(HEALTH_BAR_HEIGHT)
    hpContainer:SetFrameLevel(content:GetFrameLevel() + 1)
    hpContainer.bg = hpContainer:CreateTexture(nil, "BACKGROUND")
    hpContainer.bg:SetAllPoints(hpContainer)
    hpContainer.bg:SetColorTexture(unpack(COLORS.hpBg))
    hpContainer.borders = AddBorder(hpContainer, unpack(COLORS.hpBorder))

    local hpBar = CreateFrame("StatusBar", nil, hpContainer)
    hpBar:SetPoint("TOPLEFT", hpContainer, "TOPLEFT", 1, -1)
    hpBar:SetPoint("BOTTOMRIGHT", hpContainer, "BOTTOMRIGHT", -1, 1)
    hpBar:SetFrameLevel(hpContainer:GetFrameLevel() + 1)
    hpBar:SetStatusBarTexture(BAR_TEXTURE)
    hpBar:SetStatusBarColor(unpack(COLORS.hpFill))
    hpBar:SetMinMaxValues(0, 1)
    hpBar:SetValue(1)
    row.hpBar = hpBar

    -- Subtle glossy top edge on health bar
    local hpGloss = hpBar:CreateTexture(nil, "OVERLAY")
    hpGloss:SetColorTexture(1, 1, 1, 0.14)
    hpGloss:SetPoint("TOPLEFT", hpBar, "TOPLEFT", 0, 0)
    hpGloss:SetPoint("TOPRIGHT", hpBar, "TOPRIGHT", 0, 0)
    hpGloss:SetHeight(2)

    -- Right: Cast Bar (shown only while the enemy is casting/channeling)
    local castHolder = CreateFrame("Frame", nil, row)
    castHolder:SetPoint("LEFT", row, "RIGHT", CAST_BAR_GAP, 0)
    castHolder:SetSize(castWidth, CAST_BAR_HEIGHT)
    castHolder:EnableMouse(false)

    castHolder.bg = castHolder:CreateTexture(nil, "BACKGROUND")
    castHolder.bg:SetAllPoints(castHolder)
    castHolder.bg:SetColorTexture(unpack(COLORS.castBg))
    castHolder.borders = AddBorder(castHolder, unpack(COLORS.castBorder))

    local castBar = CreateFrame("StatusBar", nil, castHolder)
    castBar:SetPoint("TOPLEFT", castHolder, "TOPLEFT", 1, -1)
    castBar:SetPoint("BOTTOMRIGHT", castHolder, "BOTTOMRIGHT", -1, 1)
    castBar:SetStatusBarTexture(BAR_TEXTURE)
    castBar:SetStatusBarColor(unpack(COLORS.castFill))
    castBar:SetMinMaxValues(0, 1)
    castBar:SetValue(0)
    castHolder.bar = castBar

    -- Uninterruptible overlay tint (driven via SetAlphaFromBoolean when notInterruptible is secret)
    local noIntOverlay = CreateFrame("Frame", nil, castBar)
    noIntOverlay:SetAllPoints(castBar)
    noIntOverlay:SetFrameLevel(castBar:GetFrameLevel() + 1)
    noIntOverlay.tex = noIntOverlay:CreateTexture(nil, "ARTWORK")
    noIntOverlay.tex:SetAllPoints(noIntOverlay)
    noIntOverlay.tex:SetColorTexture(0.55, 0.10, 0.14, 0.55)
    noIntOverlay.borders = AddBorder(noIntOverlay, 0.92, 0.25, 0.28, 0.95, 1)
    noIntOverlay:SetAlpha(0)
    castHolder.noIntOverlay = noIntOverlay

    -- Spell Name displayed directly over the cast bar
    local castTextFrame = CreateFrame("Frame", nil, castHolder)
    castTextFrame:SetAllPoints(castHolder)
    castTextFrame:SetFrameLevel(castBar:GetFrameLevel() + 3)

    local castText = castTextFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if castText.GetFont and castText.SetFont then
        local fontPath, fontSize = castText:GetFont()
        if fontPath then
            castText:SetFont(fontPath, fontSize or 11, "OUTLINE")
        end
    end
    castText:SetPoint("LEFT", castTextFrame, "LEFT", 4, 0)
    castText:SetPoint("RIGHT", castTextFrame, "RIGHT", -4, 0)
    castText:SetJustifyH("CENTER")
    castText:SetWordWrap(false)
    castText:SetTextColor(unpack(COLORS.castText))
    castText:SetShadowOffset(1, -1)
    castText:SetShadowColor(0, 0, 0, 1.0)
    castHolder.text = castText

    castHolder:Hide()
    row.castHolder = castHolder

    row.index = index
    row:Hide()
    return row
end

local function EnsureRow(index)
    if not rows[index] then
        local row = CreateEnemyRow(rootFrame, index)
        local yOffset = -(HEADER_HEIGHT + 2 + (index - 1) * (ROW_HEIGHT + ROW_SPACING))
        row:SetPoint("TOPLEFT", rootFrame, "TOPLEFT", 0, yOffset)
        rows[index] = row
    end
    return rows[index]
end

-- ---------------------------------------------------------------------------
-- Cast Bar Updating (WoW 12.0+ Secret-Safe Duration Pipeline + Fallback)
-- ---------------------------------------------------------------------------

local function UpdateRowCastBar(row, unit)
    local castHolder = row.castHolder
    local castBar = castHolder.bar
    activeFallbackCasts[row] = nil

    local isChannel = false
    local spellName, _, _, startTimeMS, endTimeMS, _, _, notInterruptible

    local hasCast = false
    if UnitCastingInfo then
        spellName, _, _, startTimeMS, endTimeMS, _, _, notInterruptible = UnitCastingInfo(unit)
        hasCast = NS.IsSecret(spellName) or (spellName ~= nil)
    end

    if (not hasCast) and UnitChannelInfo then
        spellName, _, _, startTimeMS, endTimeMS, _, notInterruptible = UnitChannelInfo(unit)
        if NS.IsSecret(spellName) or (spellName ~= nil) then
            hasCast = true
            isChannel = true
        end
    end

    if not hasCast then
        castHolder:Hide()
        return
    end

    castHolder:Show()

    -- FontString:SetText natively accepts both plain and secret spell names in 12.0+
    castHolder.text:SetText(spellName)

    -- Handle interruptible vs uninterruptible safely for both plain and secret booleans
    if NS.IsSecret(notInterruptible) then
        castBar:SetStatusBarColor(unpack(COLORS.castFill))
        if castHolder.noIntOverlay.SetAlphaFromBoolean then
            castHolder.noIntOverlay:SetAlphaFromBoolean(notInterruptible, 1, 0)
        else
            castHolder.noIntOverlay:SetAlpha(0)
        end
    else
        castHolder.noIntOverlay:SetAlpha(0)
        if notInterruptible then
            castBar:SetStatusBarColor(unpack(COLORS.castNoInt))
        else
            castBar:SetStatusBarColor(unpack(COLORS.castFill))
        end
    end

    -- Primary path: WoW 12.0+ native Duration object + StatusBar:SetTimerDuration
    local durationObj = nil
    if isChannel and UnitChannelDuration then
        local ok, d = pcall(UnitChannelDuration, unit)
        if ok then
            durationObj = d
        end
    elseif (not isChannel) and UnitCastingDuration then
        local ok, d = pcall(UnitCastingDuration, unit)
        if ok then
            durationObj = d
        end
    end

    if durationObj and castBar.SetTimerDuration then
        local interp = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate
        local direction = nil
        if Enum and Enum.StatusBarTimerDirection then
            direction = isChannel
                and Enum.StatusBarTimerDirection.RemainingTime
                or Enum.StatusBarTimerDirection.ElapsedTime
        end
        local ok = pcall(castBar.SetTimerDuration, castBar, durationObj, interp, direction)
        if ok then
            return
        end
    end

    -- Fallback path: numeric timestamps (when non-secret)
    local safeStart = NS.SafeNumber(startTimeMS)
    local safeEnd = NS.SafeNumber(endTimeMS)
    if safeStart and safeEnd and safeEnd > safeStart then
        local startSec = safeStart / 1000
        local endSec = safeEnd / 1000
        local duration = endSec - startSec
        local now = GetTime()
        local progress = isChannel and (endSec - now) or (now - startSec)
        if progress < 0 then progress = 0 end
        if progress > duration then progress = duration end

        castBar:SetMinMaxValues(0, duration)
        castBar:SetValue(progress)
        activeFallbackCasts[row] = {
            startSec = startSec,
            endSec = endSec,
            duration = duration,
            isChannel = isChannel,
        }
    else
        -- Indeterminate fallback if timestamps are secret and SetTimerDuration is unavailable
        castBar:SetMinMaxValues(0, 1)
        castBar:SetValue(1)
    end
end

function UI:UpdateFallbackCastBars()
    local now = GetTime()
    for row, info in pairs(activeFallbackCasts) do
        if not row:IsShown() or not row.castHolder:IsShown() then
            activeFallbackCasts[row] = nil
        else
            local progress = info.isChannel and (info.endSec - now) or (now - info.startSec)
            if progress <= 0 and info.isChannel then
                row.castHolder:Hide()
                activeFallbackCasts[row] = nil
            elseif progress >= info.duration and not info.isChannel then
                row.castHolder:Hide()
                activeFallbackCasts[row] = nil
            else
                row.castHolder.bar:SetValue(progress)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Row Rendering (Live Enemies)
-- ---------------------------------------------------------------------------

local function UpdateRowFromEnemy(row, enemy)
    local unit = enemy.unit

    -- 1. Threat Icon
    local tierInfo = NS.Threat.GetTierInfo(enemy.tier)
    row.icon:SetTexture(tierInfo.texture)

    -- 2. Enemy Name (natively accepts secret UnitName values without touching truthiness)
    local name = UnitName and UnitName(unit) or nil
    if NS.IsSecret(name) then
        row.nameText:SetText(name)
    else
        row.nameText:SetText(name or unit or "Unknown")
    end

    -- 3. Health Bar (StatusBar:SetMinMaxValues and SetValue natively accept secret values)
    if UnitHealth and UnitHealthMax then
        local hp = UnitHealth(unit)
        local maxHp = UnitHealthMax(unit)
        row.hpBar:SetMinMaxValues(0, maxHp)
        row.hpBar:SetValue(hp)
    end

    if enemy.isBoss then
        row.hpBar:SetStatusBarColor(unpack(COLORS.hpFillBoss))
    else
        row.hpBar:SetStatusBarColor(unpack(COLORS.hpFill))
    end

    -- 4. Current Target Highlight
    if UnitIsUnit then
        local isTarget = UnitIsUnit(unit, "target")
        if NS.IsSecret(isTarget) then
            if row.targetGlow.SetAlphaFromBoolean then
                row.targetGlow:SetAlphaFromBoolean(isTarget, 1, 0)
            else
                row.targetGlow:SetAlpha(0)
            end
        else
            row.targetGlow:SetAlpha(isTarget and 1 or 0)
        end
    else
        row.targetGlow:SetAlpha(0)
    end

    -- 5. Cast Bar to the right of the name
    UpdateRowCastBar(row, unit)

    row:Show()
end

function UI:RenderEnemies(enemies)
    if not rootFrame then
        return
    end

    local count = #enemies
    for i = 1, count do
        local row = EnsureRow(i)
        UpdateRowFromEnemy(row, enemies[i])
    end

    for i = count + 1, #rows do
        activeFallbackCasts[rows[i]] = nil
        rows[i].castHolder:Hide()
        rows[i]:Hide()
    end

    local showHeader = (not NS.db.locked) or NS.db.showOutOfCombat
    if showHeader then
        headerFrame:Show()
    else
        headerFrame:Hide()
    end

    if count > 0 or showHeader then
        rootFrame:Show()
    else
        rootFrame:Hide()
    end
end

-- ---------------------------------------------------------------------------
-- Test Preview Mode (/tl test)
-- ---------------------------------------------------------------------------

local TEST_ENEMIES = {
    {
        name = "Ragnaros, Firelord",
        tier = 6,
        hp = 0.78,
        isBoss = true,
        isTarget = true,
        castSpell = "Sulfuras Smash",
        castDuration = 3.2,
        castOffset = 0.4,
        notInterruptible = true,
    },
    {
        name = "Majordomo Executus",
        tier = 5,
        hp = 0.84,
        isBoss = true,
        isTarget = false,
        castSpell = nil,
    },
    {
        name = "Core Hound Packleader",
        tier = 4,
        hp = 0.62,
        isBoss = false,
        isTarget = false,
        castSpell = nil,
    },
    {
        name = "Flamewaker Pyromancer",
        tier = 3,
        hp = 0.45,
        isBoss = false,
        isTarget = false,
        castSpell = "Fireball",
        castDuration = 2.4,
        castOffset = 1.1,
        notInterruptible = false,
    },
    {
        name = "Lava Surger",
        tier = 2,
        hp = 0.91,
        isBoss = false,
        isTarget = false,
        castSpell = nil,
    },
    {
        name = "Molten Giant",
        tier = 1,
        hp = 0.33,
        isBoss = false,
        isTarget = false,
        castSpell = "Ground Stomp",
        castDuration = 2.0,
        castOffset = 0.8,
        notInterruptible = false,
    },
}

local testClock = 0

function UI:RenderTestMode()
    if not rootFrame then
        return
    end

    wipe(activeFallbackCasts)

    local count = math.min(#TEST_ENEMIES, (NS.db and NS.db.maxRows) or NS.DEFAULTS.maxRows)
    for i = 1, count do
        local sample = TEST_ENEMIES[i]
        local row = EnsureRow(i)
        local tierInfo = NS.Threat.GetTierInfo(sample.tier)

        row.icon:SetTexture(tierInfo.texture)
        row.nameText:SetText(sample.name)
        row.hpBar:SetMinMaxValues(0, 1)
        row.hpBar:SetValue(sample.hp)
        row.hpBar:SetStatusBarColor(unpack(sample.isBoss and COLORS.hpFillBoss or COLORS.hpFill))
        row.targetGlow:SetAlpha(sample.isTarget and 1 or 0)

        if sample.castSpell then
            row.castHolder:Show()
            row.castHolder.text:SetText(sample.castSpell)
            row.castHolder.noIntOverlay:SetAlpha(0)
            row.castHolder.bar:SetStatusBarColor(unpack(sample.notInterruptible and COLORS.castNoInt or COLORS.castFill))
            row.castHolder.bar:SetMinMaxValues(0, sample.castDuration)
            row.castHolder.bar:SetValue((testClock + sample.castOffset) % sample.castDuration)
        else
            row.castHolder:Hide()
        end

        row:Show()
    end

    for i = count + 1, #rows do
        rows[i].castHolder:Hide()
        rows[i]:Hide()
    end

    headerFrame:Show()
    rootFrame:Show()
end

function UI:UpdateTestCasts(elapsed)
    testClock = testClock + elapsed
    local count = math.min(#TEST_ENEMIES, #rows)
    for i = 1, count do
        local sample = TEST_ENEMIES[i]
        local row = rows[i]
        if sample.castSpell and row and row.castHolder:IsShown() then
            row.castHolder.bar:SetValue((testClock + sample.castOffset) % sample.castDuration)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Initialization & Settings Application
-- ---------------------------------------------------------------------------

function UI:ApplySettings()
    if not rootFrame then
        return
    end

    local db = NS.db
    rootFrame:SetScale(db.scale or 1.0)
    rootFrame:ClearAllPoints()
    rootFrame:SetPoint(db.point or "LEFT", UIParent, db.relativePoint or "LEFT", db.x or 40, db.y or 80)

    if db.locked then
        headerFrame:EnableMouse(false)
        headerFrame.title:SetText("ENEMIES")
    else
        headerFrame:EnableMouse(true)
        headerFrame.title:SetText("ThreatList (Drag • /tl lock)")
    end

    if NS.testMode then
        UI:RenderTestMode()
    else
        local showHeader = (not db.locked) or db.showOutOfCombat
        if showHeader then
            headerFrame:Show()
            rootFrame:Show()
        else
            headerFrame:Hide()
        end
    end
end

function UI:Initialize()
    if rootFrame then
        return
    end

    local rowWidth = (NS.db and NS.db.rowWidth) or NS.DEFAULTS.rowWidth

    rootFrame = CreateFrame("Frame", "ThreatListFrame", UIParent)
    rootFrame:SetSize(rowWidth, HEADER_HEIGHT)
    rootFrame:SetClampedToScreen(true)
    rootFrame:SetMovable(true)
    rootFrame:EnableMouse(false)
    rootFrame:SetFrameStrata("MEDIUM")

    -- Drag header (visible when unlocked, in test mode, or if /tl ooc is enabled)
    headerFrame = CreateFrame("Frame", nil, rootFrame)
    headerFrame:SetPoint("TOPLEFT", rootFrame, "TOPLEFT", 0, 0)
    headerFrame:SetPoint("TOPRIGHT", rootFrame, "TOPRIGHT", 0, 0)
    headerFrame:SetHeight(HEADER_HEIGHT)
    headerFrame:RegisterForDrag("LeftButton")

    headerFrame.bg = headerFrame:CreateTexture(nil, "BACKGROUND")
    headerFrame.bg:SetAllPoints(headerFrame)
    headerFrame.bg:SetColorTexture(unpack(COLORS.headerBg))
    headerFrame.borders = AddBorder(headerFrame, unpack(COLORS.rowBorder))

    headerFrame.title = headerFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    headerFrame.title:SetPoint("LEFT", headerFrame, "LEFT", 6, 0)
    headerFrame.title:SetText("ENEMIES")
    headerFrame.title:SetTextColor(0.82, 0.85, 0.92, 1.0)

    headerFrame:SetScript("OnDragStart", function()
        if not NS.db.locked then
            rootFrame:StartMoving()
        end
    end)

    headerFrame:SetScript("OnDragStop", function()
        rootFrame:StopMovingOrSizing()
        local point, _, relativePoint, x, y = rootFrame:GetPoint(1)
        if point then
            NS.db.point = point
            NS.db.relativePoint = relativePoint
            NS.db.x = math.floor(x + 0.5)
            NS.db.y = math.floor(y + 0.5)
        end
    end)

    UI:ApplySettings()
end
