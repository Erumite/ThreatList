local _, NS = ...

local Threat = {}
NS.Threat = Threat

-- FFXIV-inspired threat tiers mapped to custom 64x64 TGA textures
-- Tier 1: Green Circle        (0% to 50% of tank threat)
-- Tier 2: Yellow Up Triangle  (50% to 80%)
-- Tier 3: Orange Down Triangle (80% to 99%)
-- Tier 4: Red Square          (100% to 125%; or tanking with 100-125% lead over #2)
-- Tier 5: Red Star            (125%+; or tanking with 125%+ lead over #2)
Threat.TIERS = {
    [1] = {
        key = "LOW",
        label = "0-50%",
        texture = "Interface\\AddOns\\ThreatList\\Media\\threat_green_circle",
        color = { 0.24, 0.90, 0.42 },
    },
    [2] = {
        key = "MEDIUM",
        label = "50-80%",
        texture = "Interface\\AddOns\\ThreatList\\Media\\threat_yellow_up",
        color = { 1.00, 0.90, 0.22 },
    },
    [3] = {
        key = "HIGH",
        label = "80-99%",
        texture = "Interface\\AddOns\\ThreatList\\Media\\threat_orange_down",
        color = { 1.00, 0.56, 0.12 },
    },
    [4] = {
        key = "TANKING",
        label = "100-125%",
        texture = "Interface\\AddOns\\ThreatList\\Media\\threat_red_square",
        color = { 1.00, 0.22, 0.22 },
    },
    [5] = {
        key = "OVER_TANK",
        label = "125%+",
        texture = "Interface\\AddOns\\ThreatList\\Media\\threat_red_star",
        color = { 1.00, 0.12, 0.24 },
    },
}

--- Resolve player role ("TANK" or "DPS") for role-aware nameplate glow mode.
function Threat.ResolvePlayerRole()
    if UnitGroupRolesAssigned then
        local role = UnitGroupRolesAssigned("player")
        if role == "TANK" then
            return "TANK"
        elseif role == "DAMAGER" or role == "HEALER" then
            return "DPS"
        end
    end

    if GetSpecialization and GetSpecializationRole then
        local spec = GetSpecialization()
        if spec then
            local role = GetSpecializationRole(spec)
            if role == "TANK" then
                return "TANK"
            end
        end
    end

    return "DPS"
end

--- Determine whether a nameplate should glow (and pulse) for a given tier & glowMode.
--- Modes:
---   "off"  -> never glow
---   "all"  -> glow on all 5 tiers
---   "dps"  -> glow on Orange/Red tiers (3, 4, 5: 80%+)
---   "tank" -> glow whenever threat is NOT Red Star (1, 2, 3, 4)
---   "auto" -> "tank" if player role is TANK, otherwise "dps"
--- Returns: shouldGlow (boolean), shouldPulse (boolean)
function Threat.ShouldGlowForTier(tier, glowMode, roleOverride)
    if glowMode == "off" or not tier then
        return false, false
    end

    local effectiveMode = glowMode or "auto"
    if effectiveMode == "auto" then
        local role = roleOverride or Threat.ResolvePlayerRole()
        effectiveMode = (role == "TANK") and "tank" or "dps"
    end

    if effectiveMode == "all" then
        return true, (tier >= 4)
    elseif effectiveMode == "tank" then
        -- Tanks care when threat is NOT a Red Star (tier < 5)
        -- Pulse urgently if tank doesn't have aggro (tier <= 3)
        if tier < 5 then
            return true, (tier <= 3)
        end
        return false, false
    else
        -- DPS cares when threat is getting high (Orange or Red: tier >= 3)
        -- Pulse urgently once at 100%+ (tier >= 4)
        if tier >= 3 then
            return true, (tier >= 4)
        end
        return false, false
    end
end

--- Classify a threat percentage into tiers 1..5.
--- Thresholds from spec.txt:
---   0% - 50%   -> 1 (Green Circle)
---  50% - 80%   -> 2 (Yellow Triangle Up)
---  80% - 99%   -> 3 (Orange Triangle Down)
--- 100% - 125%  -> 4 (Red Square)
--- 125%+        -> 5 (Red Star)
function Threat.ClassifyPercent(pct)
    if type(pct) ~= "number" or pct < 50 then
        return 1
    elseif pct < 80 then
        return 2
    elseif pct < 100 then
        return 3
    elseif pct < 125 then
        return 4
    else
        return 5
    end
end

--- Fallback classification using WoW's discrete UnitThreatSituation status (0..3)
--- when exact percentages are unavailable or protected as 12.0+ Secret Values.
function Threat.ClassifyStatusFallback(status)
    if status == 3 then
        return 5 -- Securely tanking -> Red Star
    elseif status == 2 then
        return 4 -- Insecurely tanking / contested -> Red Square
    elseif status == 1 then
        return 3 -- Not tanking, high threat -> Orange Down Triangle
    else
        return 1 -- Low threat / not on threat table -> Green Circle
    end
end

--- Collect candidate friendly unit tokens (excluding player) to determine #2 threat
--- when the player is currently tanking a mob.
local function GetGroupMemberTokens()
    local tokens = {}
    if UnitExists and UnitExists("pet") then
        tokens[#tokens + 1] = "pet"
    end

    if IsInRaid and IsInRaid() then
        local count = (GetNumGroupMembers and GetNumGroupMembers()) or 0
        for i = 1, count do
            tokens[#tokens + 1] = "raid" .. i
            tokens[#tokens + 1] = "raidpet" .. i
        end
    elseif IsInGroup and IsInGroup() then
        local count = (GetNumSubgroupMembers and GetNumSubgroupMembers()) or 4
        for i = 1, count do
            tokens[#tokens + 1] = "party" .. i
            tokens[#tokens + 1] = "partypet" .. i
        end
    end

    return tokens
end

--- Find the highest threat among non-player group members on mobUnit.
--- Returns maxThreatValue (number or nil), maxRawPct (number or nil).
function Threat.GetSecondThreatForUnit(mobUnit)
    if not UnitDetailedThreatSituation then
        return nil, nil
    end

    local members = GetGroupMemberTokens()
    local maxThreatValue = 0
    local maxRawPct = 0
    local foundThreatValue = false
    local foundRawPct = false

    for i = 1, #members do
        local member = members[i]
        if UnitExists and UnitExists(member) then
            local isPlayer = UnitIsUnit and NS.SafeBool(UnitIsUnit(member, "player"))
            if not isPlayer then
                local ok, mIsTanking, _, mScaledPct, mRawPct, mThreatVal =
                    pcall(UnitDetailedThreatSituation, member, mobUnit)

                if ok then
                    local safeThreatVal = NS.SafeNumber(mThreatVal)
                    if safeThreatVal and safeThreatVal > maxThreatValue then
                        maxThreatValue = safeThreatVal
                        foundThreatValue = true
                    end

                    local safeTank = NS.SafeBool(mIsTanking)
                    local safeRaw = NS.SafeNumber(mRawPct)
                    if safeTank == false and safeRaw and safeRaw >= 0 and safeRaw < 255 then
                        if safeRaw > maxRawPct then
                            maxRawPct = safeRaw
                            foundRawPct = true
                        end
                    elseif safeTank == false then
                        local safeScaled = NS.SafeNumber(mScaledPct)
                        if safeScaled and safeScaled >= 0 and safeScaled < 255 and safeScaled > maxRawPct then
                            maxRawPct = safeScaled
                            foundRawPct = true
                        end
                    end
                end
            end
        end
    end

    return foundThreatValue and maxThreatValue or nil, foundRawPct and maxRawPct or nil
end

--- Evaluate the player's threat tier (1..5) against mobUnit.
--- Returns: tier (1..5), isTanking (boolean or nil), pct (number or nil)
function Threat.EvaluateUnit(mobUnit)
    local isTanking, status, scaledPct, rawPct, threatValue

    if UnitDetailedThreatSituation then
        local ok
        ok, isTanking, status, scaledPct, rawPct, threatValue =
            pcall(UnitDetailedThreatSituation, "player", mobUnit)
        if not ok then
            isTanking, status, scaledPct, rawPct, threatValue = nil, nil, nil, nil, nil
        end
    end

    local safeIsTanking = NS.SafeBool(isTanking)
    local safeStatus = NS.SafeNumber(status)
    local safeRawPct = NS.SafeNumber(rawPct)
    local safeScaledPct = NS.SafeNumber(scaledPct)
    local safeThreatValue = NS.SafeNumber(threatValue)

    -- Path 1: Detailed non-secret threat data is accessible
    if safeIsTanking ~= nil then
        if safeIsTanking then
            -- Player has aggro (is tanking): compare player threat vs #2 threat in group.
            -- 100%-125% of #2 -> Red Square (4)
            -- 125%+ of #2     -> Red Star   (5)
            local secondThreatVal, secondRawPct = Threat.GetSecondThreatForUnit(mobUnit)

            if safeThreatValue and safeThreatValue > 0 and secondThreatVal and secondThreatVal > 0 then
                local leadPct = (safeThreatValue / secondThreatVal) * 100
                local tier = (leadPct >= 125) and 5 or 4
                return tier, true, leadPct
            end

            if secondRawPct and secondRawPct > 0 then
                -- If #2 has X% of tank threat, tank has (100 / X) * 100% of #2's threat.
                -- e.g. #2 at 80% -> tank lead is 125% (Red Star); #2 at 85% -> 117.6% (Red Square).
                local leadPct = (100 / secondRawPct) * 100
                local tier = (leadPct >= 125) and 5 or 4
                return tier, true, leadPct
            end

            -- No #2 threat holder found (solo or untouched by party):
            -- If status == 2 (insecurely tanking), show Red Square; otherwise Red Star.
            if safeStatus == 2 then
                return 4, true, 100
            end
            return 5, true, 125
        else
            -- Player does NOT have aggro: use player's threat as % of tank threat.
            -- Blizzard's rawPercentage is (playerThreat / tankThreat) * 100 (255 sentinel when tanking).
            if safeRawPct and safeRawPct >= 0 and safeRawPct < 255 then
                return Threat.ClassifyPercent(safeRawPct), false, safeRawPct
            end
            if safeScaledPct and safeScaledPct >= 0 then
                return Threat.ClassifyPercent(safeScaledPct), false, safeScaledPct
            end
            if safeStatus ~= nil then
                return Threat.ClassifyStatusFallback(safeStatus), false, nil
            end
            return 1, false, 0
        end
    end

    -- Path 2: Fallback when detailed threat metrics are Secret Values (12.0+ restricted instances)
    local fallbackStatus = safeStatus
    if fallbackStatus == nil and UnitThreatSituation then
        local ok, st = pcall(UnitThreatSituation, "player", mobUnit)
        if ok then
            fallbackStatus = NS.SafeNumber(st)
        end
    end

    if fallbackStatus ~= nil then
        local tier = Threat.ClassifyStatusFallback(fallbackStatus)
        return tier, (fallbackStatus >= 2), nil
    end

    return 1, nil, nil
end

function Threat.GetTierInfo(tier)
    return Threat.TIERS[tier] or Threat.TIERS[1]
end
