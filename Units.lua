local _, NS = ...

local Units = {}
NS.Units = Units

-- Stable ordering tracker so rows do not jump randomly during combat.
local firstSeenOrder = {}
local nextSeenIndex = 0

function Units:ResetCombatState()
    wipe(firstSeenOrder)
    nextSeenIndex = 0
end

local function IsUnitEngagedWithGroup(unit, isBoss)
    local playerInCombat = UnitAffectingCombat and NS.SafeBool(UnitAffectingCombat("player"))

    -- Boss encounter units during combat always belong on the list
    if isBoss and playerInCombat then
        return true
    end

    -- Check whether player is directly on the unit's threat table
    if UnitThreatSituation then
        local ok, st = pcall(UnitThreatSituation, "player", unit)
        if ok then
            if NS.IsSecret(st) or st ~= nil then
                return true
            end
        end
    end

    -- Check whether unit is affecting combat at all
    local unitInCombat = UnitAffectingCombat and NS.SafeBool(UnitAffectingCombat(unit))
    if unitInCombat == false then
        return false
    end

    -- If unit's combat flag is secret, include it while player is in combat
    if unitInCombat == nil then
        return playerInCombat == true
    end

    -- Unit IS in combat: ensure it is fighting us or our group (not a random passerby in open world)
    if not playerInCombat then
        return false
    end

    -- Targeting player or pet?
    local targetToken = unit .. "target"
    if UnitExists and UnitExists(targetToken) then
        if UnitIsUnit then
            local targetingPlayer = NS.SafeBool(UnitIsUnit(targetToken, "player"))
            if targetingPlayer == true then
                return true
            end
            if UnitExists("pet") and NS.SafeBool(UnitIsUnit(targetToken, "pet")) == true then
                return true
            end
        end
        if UnitInParty and NS.SafeBool(UnitInParty(targetToken)) == true then
            return true
        end
        if UnitInRaid and NS.SafeBool(UnitInRaid(targetToken)) == true then
            return true
        end
    end

    -- Pet or group member on its threat table?
    if UnitThreatSituation then
        if UnitExists and UnitExists("pet") then
            local ok, st = pcall(UnitThreatSituation, "pet", unit)
            if ok and (NS.IsSecret(st) or st ~= nil) then
                return true
            end
        end
        if IsInRaid and IsInRaid() then
            local count = (GetNumGroupMembers and GetNumGroupMembers()) or 0
            for i = 1, count do
                local ok, st = pcall(UnitThreatSituation, "raid" .. i, unit)
                if ok and (NS.IsSecret(st) or st ~= nil) then
                    return true
                end
            end
        elseif IsInGroup and IsInGroup() then
            local count = (GetNumSubgroupMembers and GetNumSubgroupMembers()) or 4
            for i = 1, count do
                local ok, st = pcall(UnitThreatSituation, "party" .. i, unit)
                if ok and (NS.IsSecret(st) or st ~= nil) then
                    return true
                end
            end
        end
    end

    -- Player's current target while both are in combat
    if UnitIsUnit and NS.SafeBool(UnitIsUnit(unit, "target")) == true then
        return true
    end

    -- Inside an instance (dungeon/raid), any hostile mob in combat while player is in combat belongs on the list
    if IsInInstance then
        local inInstance, instanceType = IsInInstance()
        if inInstance and (instanceType == "party" or instanceType == "raid" or instanceType == "scenario") then
            return true
        end
    end

    return false
end

local function IsValidCombatEnemy(unit, isBoss)
    if not UnitExists or not UnitExists(unit) then
        return false
    end

    if UnitIsDeadOrGhost then
        local dead = NS.SafeBool(UnitIsDeadOrGhost(unit))
        if dead == true then
            return false
        end
    end

    if UnitCanAttack then
        local canAttack = NS.SafeBool(UnitCanAttack("player", unit))
        if canAttack == false then
            return false
        end
    end

    if UnitIsFriend then
        local isFriend = NS.SafeBool(UnitIsFriend("player", unit))
        if isFriend == true then
            return false
        end
    end

    return IsUnitEngagedWithGroup(unit, isBoss)
end

Units.IsValidCombatEnemy = IsValidCombatEnemy

local function GetStableOrderKey(unit, safeGUID)
    if safeGUID then
        return safeGUID
    end
    return unit
end

local function RecordSeenOrder(key)
    local idx = firstSeenOrder[key]
    if not idx then
        nextSeenIndex = nextSeenIndex + 1
        idx = nextSeenIndex
        firstSeenOrder[key] = idx
    end
    return idx
end

local function IsDuplicateUnit(unit, safeGUID, seenGUIDs, collected)
    if safeGUID then
        if seenGUIDs[safeGUID] then
            return true
        end
        seenGUIDs[safeGUID] = true
        return false
    end

    -- Secret GUID fallback: only compare with UnitIsUnit when the return value is accessible
    if UnitIsUnit then
        for i = 1, #collected do
            local same = NS.SafeBool(UnitIsUnit(unit, collected[i].unit))
            if same == true then
                return true
            end
        end
    end
    return false
end

--- Discover, filter, deduplicate, and sort all enemies currently in combat.
--- Returns an array of enemy entry tables up to NS.db.maxRows.
function Units:CollectEnemies()
    local candidates = {}

    -- 1. Boss encounter frames (highest priority)
    for i = 1, 5 do
        candidates[#candidates + 1] = { unit = "boss" .. i, isBoss = true }
    end

    -- 2. Visible nameplates
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local plates = C_NamePlate.GetNamePlates()
        if plates then
            for i = 1, #plates do
                local plate = plates[i]
                local unit = plate and (plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit))
                if unit then
                    candidates[#candidates + 1] = { unit = unit, isBoss = false }
                end
            end
        end
    else
        for i = 1, 40 do
            candidates[#candidates + 1] = { unit = "nameplate" .. i, isBoss = false }
        end
    end

    -- 3. Player target & focus (catches mobs whose nameplate is off-screen)
    candidates[#candidates + 1] = { unit = "target", isBoss = false }
    candidates[#candidates + 1] = { unit = "focus", isBoss = false }

    -- 4. Group targets (catches engaged mobs off-screen)
    if IsInRaid and IsInRaid() then
        local count = (GetNumGroupMembers and GetNumGroupMembers()) or 0
        for i = 1, count do
            candidates[#candidates + 1] = { unit = "raid" .. i .. "target", isBoss = false }
        end
    elseif IsInGroup and IsInGroup() then
        local count = (GetNumSubgroupMembers and GetNumSubgroupMembers()) or 4
        for i = 1, count do
            candidates[#candidates + 1] = { unit = "party" .. i .. "target", isBoss = false }
        end
    end

    local seenGUIDs = {}
    local enemies = {}

    for i = 1, #candidates do
        local cand = candidates[i]
        local unit = cand.unit
        if IsValidCombatEnemy(unit, cand.isBoss) then
            local rawGUID = UnitGUID and UnitGUID(unit) or nil
            local safeGUID = (NS.CanAccess(rawGUID) and type(rawGUID) == "string") and rawGUID or nil

            if not IsDuplicateUnit(unit, safeGUID, seenGUIDs, enemies) then
                local key = GetStableOrderKey(unit, safeGUID)
                local order = RecordSeenOrder(key)
                local tier, isTanking, threatPct = NS.Threat.EvaluateUnit(unit)

                enemies[#enemies + 1] = {
                    unit = unit,
                    guid = safeGUID,
                    isBoss = cand.isBoss,
                    order = order,
                    tier = tier,
                    isTanking = isTanking,
                    threatPct = threatPct,
                }
            end
        end
    end

    -- Sort bosses first, then stable first-seen order (FFXIV enemy list style)
    table.sort(enemies, function(a, b)
        if a.isBoss ~= b.isBoss then
            return a.isBoss
        end
        return a.order < b.order
    end)

    local maxRows = (NS.db and NS.db.maxRows) or NS.DEFAULTS.maxRows
    if #enemies > maxRows then
        for i = #enemies, maxRows + 1, -1 do
            enemies[i] = nil
        end
    end

    return enemies
end
