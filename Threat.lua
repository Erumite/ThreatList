local _, NS = ...

local Threat = {}
NS.Threat = Threat

-- FFXIV-inspired threat tiers mapped to custom 64x64 TGA textures
-- Tier 1: Green Circle        (0% to 50% of tank threat)
-- Tier 2: Yellow Up Triangle  (50% to 80%)
-- Tier 3: Orange Down Triangle (80% to 99%)
-- Tier 4: Red Square          (100% to 200%; or tanking with <=200% lead over #2)
-- Tier 5: Red Star            (>200% to 500%; or tanking with >200%-500% lead over #2)
-- Tier 6: Double Red Star     (>500%; or tanking with >500% lead over #2)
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
        label = "100-200%",
        texture = "Interface\\AddOns\\ThreatList\\Media\\threat_red_square",
        color = { 1.00, 0.22, 0.22 },
    },
    [5] = {
        key = "OVER_TANK",
        label = ">200%",
        texture = "Interface\\AddOns\\ThreatList\\Media\\threat_red_star",
        color = { 1.00, 0.12, 0.24 },
    },
    [6] = {
        key = "MASSIVE_TANK",
        label = ">500%",
        texture = "Interface\\AddOns\\ThreatList\\Media\\threat_red_star2",
        color = { 1.00, 0.08, 0.32 },
    },
}

-- Tanking buff spell IDs for classes that toggle tanking via a player aura
local CLASS_TANK_AURAS = {
    PALADIN     = { { id = 25780,  name = "Righteous Fury" } },
    WARLOCK     = { { id = 403789, name = "Metamorphosis" } },
    SHAMAN      = { { id = 408531, name = "Way of Earth" } },
    ROGUE       = { { id = 400014, name = "Just a Flesh Wound" } },
    DEATHKNIGHT = { { id = 48263,  name = "Blood Presence" } },
}

local function PlayerHasAura(spellID, fallbackName)
    if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
        if ok and aura ~= nil then
            return true
        end
    end

    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or aura == nil then
                break
            end
            if NS.CanAccess(aura) and type(aura) == "table" then
                local aID = NS.SafeNumber(aura.spellId)
                if aID == spellID then
                    return true
                end
                if fallbackName and NS.CanAccess(aura.name) and aura.name == fallbackName then
                    return true
                end
            end
        end
    elseif UnitBuff then
        for i = 1, 40 do
            local ok, name, _, _, _, _, _, _, _, _, aID = pcall(UnitBuff, "player", i)
            if not ok or (NS.CanAccess(name) and name == nil) then
                break
            end
            if NS.SafeNumber(aID) == spellID then
                return true
            end
            if fallbackName and NS.CanAccess(name) and name == fallbackName then
                return true
            end
        end
    end

    return false
end

local function GetActiveShapeshiftSpellID()
    if GetShapeshiftForm and GetShapeshiftFormInfo then
        local idx = GetShapeshiftForm()
        if idx and idx > 0 then
            local _, _, _, spellID = GetShapeshiftFormInfo(idx)
            return NS.SafeNumber(spellID)
        end
    end
    return nil
end

--- Detect whether the player is currently acting as TANK or DPS based on:
---   1. Class + active form / stance (e.g., Druid Bear vs Cat, Warrior Defensive vs Battle/Berserker)
---   2. Class + active tank aura (e.g., Paladin Righteous Fury, Warlock Meta, Shaman Way of Earth)
---   3. Fallback to assigned group role or specialization role
--- Returns: role ("TANK" or "DPS"), reason (human-readable string)
function Threat.ResolvePlayerRole()
    local classToken = UnitClass and select(2, UnitClass("player")) or nil
    local formID = GetShapeshiftFormID and NS.SafeNumber(GetShapeshiftFormID()) or nil
    local formSpellID = GetActiveShapeshiftSpellID()

    -- 1. Druid: Bear / Dire Bear -> TANK; Cat / Moonkin / Caster / Travel -> DPS
    if classToken == "DRUID" then
        if formID == 5 or formID == 8 or formSpellID == 5487 or formSpellID == 9634 then
            return "TANK", "Bear Form"
        elseif formID == 1 or formSpellID == 768 then
            return "DPS", "Cat Form"
        elseif formID == 31 then
            return "DPS", "Moonkin Form"
        else
            return "DPS", "Druid Caster"
        end
    end

    -- 2. Warrior: Defensive Stance -> TANK; Battle / Berserker / other -> DPS
    if classToken == "WARRIOR" then
        if formID == 18 or formSpellID == 71 then
            return "TANK", "Defensive Stance"
        elseif formID == 17 or formSpellID == 2457 then
            return "DPS", "Battle Stance"
        elseif formID == 19 or formSpellID == 2458 then
            return "DPS", "Berserker Stance"
        else
            return "DPS", "Warrior"
        end
    end

    -- 3. Aura-based tanking classes (Paladin Righteous Fury, Warlock Meta, Shaman, Rogue, DK)
    local tankAuras = classToken and CLASS_TANK_AURAS[classToken]
    if tankAuras then
        for i = 1, #tankAuras do
            local entry = tankAuras[i]
            if PlayerHasAura(entry.id, entry.name) then
                return "TANK", entry.name
            end
        end
    end

    -- 4. Fallback: Group role assignment or Specialization role (e.g. Monk, Demon Hunter)
    if UnitGroupRolesAssigned then
        local role = UnitGroupRolesAssigned("player")
        if role == "TANK" then
            return "TANK", "Group Role"
        elseif role == "DAMAGER" or role == "HEALER" then
            return "DPS", "Group Role"
        end
    end

    if GetSpecialization and GetSpecializationRole then
        local spec = GetSpecialization()
        if spec then
            local role = GetSpecializationRole(spec)
            if role == "TANK" then
                return "TANK", "Specialization"
            end
        end
    end

    return "DPS", classToken or "Default"
end

--- Determine whether a nameplate should glow (and pulse) for a given tier.
--- Supports both legacy string mode ("auto", "dps", "tank", "all", "off")
--- and explicit autoDetect + manualMode parameters.
--- Returns: shouldGlow (boolean), shouldPulse (boolean)
function Threat.ShouldGlowForTier(tier, glowMode, roleOverride, glowEnabled, glowAuto)
    if glowEnabled == false or glowMode == "off" or not tier then
        return false, false
    end

    local effectiveMode = glowMode or "dps"
    if glowAuto == true or (glowAuto == nil and effectiveMode == "auto") then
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

--- Classify a threat percentage into tiers 1..6.
--- Thresholds:
---   0% - 50%    -> 1 (Green Circle)
---  50% - 80%    -> 2 (Yellow Triangle Up)
---  80% - 99%    -> 3 (Orange Triangle Down)
--- 100% - 200%   -> 4 (Red Square)
--- >200% - 500%  -> 5 (Red Star)
--- >500%         -> 6 (Double Red Star / 10-point starburst)
function Threat.ClassifyPercent(pct)
    if type(pct) ~= "number" or pct < 50 then
        return 1
    elseif pct < 80 then
        return 2
    elseif pct < 100 then
        return 3
    elseif pct <= 200 then
        return 4
    elseif pct <= 500 then
        return 5
    else
        return 6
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
            -- 100%-200% of #2 -> Red Square (4)
            -- >200%-500% of #2 -> Red Star (5)
            -- >500% of #2     -> Double Red Star (6)
            local secondThreatVal, secondRawPct = Threat.GetSecondThreatForUnit(mobUnit)

            if safeThreatValue and safeThreatValue > 0 and secondThreatVal and secondThreatVal > 0 then
                local leadPct = (safeThreatValue / secondThreatVal) * 100
                local tier = (leadPct > 500) and 6 or ((leadPct > 200) and 5 or 4)
                return tier, true, leadPct
            end

            if secondRawPct and secondRawPct > 0 then
                -- If #2 has X% of tank threat, tank has (100 / X) * 100% of #2's threat.
                -- e.g. #2 at 19% -> 526% (Double Red Star); #2 at 40% -> 250% (Red Star); #2 at 50% -> 200% (Red Square).
                local leadPct = (100 / secondRawPct) * 100
                local tier = (leadPct > 500) and 6 or ((leadPct > 200) and 5 or 4)
                return tier, true, leadPct
            end

            -- No #2 threat holder found (solo or untouched by party):
            -- If status == 2 (insecurely tanking), show Red Square; otherwise Double Red Star (uncontested lead).
            if safeStatus == 2 then
                return 4, true, 100
            end
            return 6, true, 501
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
