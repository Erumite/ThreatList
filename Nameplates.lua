local _, NS = ...

local Nameplates = {}
NS.Nameplates = Nameplates

-- Private overlay map keyed by nameplate frame so we never write keys onto Blizzard's
-- protected nameplate tables (avoids taint).
local plateOverlays = {}
local pulsingOverlays = {}
local pulseClock = 0

local ICON_GAP = 4

-- ---------------------------------------------------------------------------
-- Anchor Resolution (Blizzard Default Nameplates + Safe Fallback)
-- ---------------------------------------------------------------------------

local function IsUsableRegion(region)
    if not region then
        return false
    end
    if region.IsForbidden and region:IsForbidden() then
        return false
    end
    return true
end

local function ResolveBarAnchor(plate)
    local uf = plate.UnitFrame
    if IsUsableRegion(uf) then
        if IsUsableRegion(uf.healthBar) then
            return uf.healthBar
        end
        if IsUsableRegion(uf.HealthBar) then
            return uf.HealthBar
        end
        if IsUsableRegion(uf.HealthBarsContainer) then
            return uf.HealthBarsContainer
        end
        return uf
    end
    return plate
end

local function ResolveTopAnchor(plate, barAnchor)
    local uf = plate.UnitFrame
    if IsUsableRegion(uf) and IsUsableRegion(uf.name) then
        if (not uf.name.IsShown) or uf.name:IsShown() then
            return uf.name
        end
    end
    return barAnchor
end

-- ---------------------------------------------------------------------------
-- Layered Glow Ring Construction (Zero Aspect-Ratio Distortion)
-- ---------------------------------------------------------------------------

local function CreateGlowRing(parent, outset, thickness, baseAlpha, blendMode)
    local ring = {
        baseAlpha = baseAlpha,
        edges = {},
    }

    local top = parent:CreateTexture(nil, "BACKGROUND")
    top:SetColorTexture(1, 1, 1, 1)
    top:SetBlendMode(blendMode)
    top:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", -outset, outset - thickness)
    top:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", outset, outset - thickness)
    top:SetHeight(thickness)
    ring.edges[1] = top

    local bottom = parent:CreateTexture(nil, "BACKGROUND")
    bottom:SetColorTexture(1, 1, 1, 1)
    bottom:SetBlendMode(blendMode)
    bottom:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", -outset, -(outset - thickness))
    bottom:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", outset, -(outset - thickness))
    bottom:SetHeight(thickness)
    ring.edges[2] = bottom

    local left = parent:CreateTexture(nil, "BACKGROUND")
    left:SetColorTexture(1, 1, 1, 1)
    left:SetBlendMode(blendMode)
    left:SetPoint("TOPRIGHT", parent, "TOPLEFT", -(outset - thickness), outset - thickness)
    left:SetPoint("BOTTOMRIGHT", parent, "BOTTOMLEFT", -(outset - thickness), -(outset - thickness))
    left:SetWidth(thickness)
    ring.edges[3] = left

    local right = parent:CreateTexture(nil, "BACKGROUND")
    right:SetColorTexture(1, 1, 1, 1)
    right:SetBlendMode(blendMode)
    right:SetPoint("TOPLEFT", parent, "TOPRIGHT", outset - thickness, outset - thickness)
    right:SetPoint("BOTTOMLEFT", parent, "BOTTOMRIGHT", outset - thickness, -(outset - thickness))
    right:SetWidth(thickness)
    ring.edges[4] = right

    return ring
end

local function SetGlowColor(glowFrame, r, g, b)
    for i = 1, #glowFrame.rings do
        local ring = glowFrame.rings[i]
        for j = 1, #ring.edges do
            ring.edges[j]:SetColorTexture(r, g, b, ring.baseAlpha)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Overlay Pool & Positioning
-- ---------------------------------------------------------------------------

local function PositionOverlayElements(overlay, plate)
    local barAnchor = ResolveBarAnchor(plate)
    local iconPos = (NS.db and NS.db.npIconPos) or NS.DEFAULTS.npIconPos
    local iconSize = (NS.db and NS.db.npIconSize) or NS.DEFAULTS.npIconSize

    -- Anchor glow container tightly around the health bar
    overlay.glow:ClearAllPoints()
    overlay.glow:SetPoint("TOPLEFT", barAnchor, "TOPLEFT", 0, 0)
    overlay.glow:SetPoint("BOTTOMRIGHT", barAnchor, "BOTTOMRIGHT", 0, 0)

    -- Anchor threat icon around the health bar (or above name text for "top")
    overlay.icon:SetSize(iconSize, iconSize)
    overlay.icon:ClearAllPoints()
    if iconPos == "right" then
        overlay.icon:SetPoint("LEFT", barAnchor, "RIGHT", ICON_GAP, 0)
    elseif iconPos == "top" then
        local topAnchor = ResolveTopAnchor(plate, barAnchor)
        overlay.icon:SetPoint("BOTTOM", topAnchor, "TOP", 0, ICON_GAP)
    elseif iconPos == "bottom" then
        overlay.icon:SetPoint("TOP", barAnchor, "BOTTOM", 0, -ICON_GAP)
    else
        -- Default: left of health bar
        overlay.icon:SetPoint("RIGHT", barAnchor, "LEFT", -ICON_GAP, 0)
    end
end

local function GetOrCreateOverlay(plate)
    local overlay = plateOverlays[plate]
    if overlay then
        return overlay
    end

    overlay = CreateFrame("Frame", nil, plate)
    overlay:SetAllPoints(plate)
    overlay:EnableMouse(false)

    -- Threat icon texture
    local icon = overlay:CreateTexture(nil, "OVERLAY")
    icon:SetSize(NS.DEFAULTS.npIconSize, NS.DEFAULTS.npIconSize)
    icon:Hide()
    overlay.icon = icon

    -- Layered glow container anchored to health bar
    local glow = CreateFrame("Frame", nil, overlay)
    glow:EnableMouse(false)
    glow.rings = {
        CreateGlowRing(glow, 1.5, 1.5, 0.95, "BLEND"), -- 0..1.5px crisp inner rim
        CreateGlowRing(glow, 3.5, 2.0, 0.45, "ADD"),   -- 1.5..3.5px mid luminous halo
        CreateGlowRing(glow, 6.5, 3.0, 0.20, "ADD"),   -- 3.5..6.5px soft outer bloom
    }
    glow:Hide()
    overlay.glow = glow

    overlay:Hide()
    plateOverlays[plate] = overlay
    return overlay
end

-- ---------------------------------------------------------------------------
-- Nameplate Update & Lifecycle
-- ---------------------------------------------------------------------------

local function HidePlateOverlay(plate)
    local overlay = plateOverlays[plate]
    if not overlay then
        return
    end
    pulsingOverlays[overlay] = nil
    overlay.icon:Hide()
    overlay.glow:Hide()
    overlay:Hide()
end

function Nameplates:UpdateUnit(unit)
    if not unit or not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then
        return
    end

    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit, false)
    if not ok or not plate or (plate.IsForbidden and plate:IsForbidden()) then
        return
    end

    local iconPos = (NS.db and NS.db.npIconPos) or NS.DEFAULTS.npIconPos
    local glowMode = (NS.db and NS.db.npGlowMode) or NS.DEFAULTS.npGlowMode

    -- If both nameplate indicators are disabled, ensure overlay stays hidden
    if iconPos == "off" and glowMode == "off" then
        HidePlateOverlay(plate)
        return
    end

    -- Reuse Units.lua combat enemy eligibility filter for 100% consistency with the list
    if not (NS.Units and NS.Units.IsValidCombatEnemy(unit, false)) then
        HidePlateOverlay(plate)
        return
    end

    local tier = NS.Threat.EvaluateUnit(unit)
    local tierInfo = NS.Threat.GetTierInfo(tier)
    local overlay = GetOrCreateOverlay(plate)

    PositionOverlayElements(overlay, plate)

    local anyVisible = false

    -- 1. Threat Icon
    if iconPos ~= "off" then
        overlay.icon:SetTexture(tierInfo.texture)
        overlay.icon:Show()
        anyVisible = true
    else
        overlay.icon:Hide()
    end

    -- 2. Threat Glow (Role-Aware)
    local shouldGlow, shouldPulse = NS.Threat.ShouldGlowForTier(tier, glowMode)
    if shouldGlow then
        local c = tierInfo.color
        SetGlowColor(overlay.glow, c[1], c[2], c[3])
        overlay.glow:SetAlpha(1.0)
        overlay.glow:Show()
        pulsingOverlays[overlay] = shouldPulse and true or nil
        anyVisible = true
    else
        pulsingOverlays[overlay] = nil
        overlay.glow:Hide()
    end

    if anyVisible then
        overlay:Show()
    else
        overlay:Hide()
    end
end

function Nameplates:OnNamePlateAdded(unit)
    self:UpdateUnit(unit)
end

function Nameplates:OnNamePlateRemoved(unit)
    if not unit or not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then
        return
    end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit, false)
    if ok and plate and not (plate.IsForbidden and plate:IsForbidden()) then
        HidePlateOverlay(plate)
    end
end

function Nameplates:UpdateAll()
    if not C_NamePlate or not C_NamePlate.GetNamePlates then
        return
    end

    local activePlates = {}
    local ok, plates = pcall(C_NamePlate.GetNamePlates, false)
    if ok and plates then
        for i = 1, #plates do
            local plate = plates[i]
            if plate and not (plate.IsForbidden and plate:IsForbidden()) then
                local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
                if unit then
                    activePlates[plate] = true
                    self:UpdateUnit(unit)
                end
            end
        end
    end

    -- Hide any stale overlay whose plate is no longer active
    for plate in pairs(plateOverlays) do
        if not activePlates[plate] then
            HidePlateOverlay(plate)
        end
    end
end

function Nameplates:HideAll()
    for plate in pairs(plateOverlays) do
        HidePlateOverlay(plate)
    end
end

function Nameplates:UpdatePulse(elapsed)
    if not next(pulsingOverlays) then
        return
    end
    pulseClock = pulseClock + elapsed
    local alpha = 0.65 + 0.35 * (0.5 + 0.5 * math.sin(pulseClock * 5.0))
    for overlay in pairs(pulsingOverlays) do
        if overlay:IsShown() and overlay.glow:IsShown() then
            overlay.glow:SetAlpha(alpha)
        else
            pulsingOverlays[overlay] = nil
        end
    end
end
