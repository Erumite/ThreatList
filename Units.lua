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

local function GetUnitPlate(unit)
    if not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then
        return nil
    end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit, false)
    if ok and plate then
        return plate
    end
    return nil
end

local function GetStableOrderKey(unit, safeGUID, plate)
    if safeGUID then
        return safeGUID
    end
    if plate then
        return plate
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

--- Deduplicate candidate units safely even when UnitGUID and UnitIsUnit return
--- WoW 12.0+ Secret Values.
---   1. Plate frame identity (C_NamePlate.GetNamePlateForUnit) is a plain Lua
---      frame reference and NEVER secret, so boss/nameplate/target aliases for
---      the same visible mob always share the exact same plate object.
---   2. Non-secret UnitGUID deduplicates off-screen units cleanly.
---   3. Non-secret UnitIsUnit deduplicates remaining cases.
---   4. Unverifiable alias tokens (like "target" when GUID & UnitIsUnit are
---      secret and no plate matches) are skipped unless the list is empty.
local function CheckDuplicateOrUnverifiable(unit, isAlias, safeGUID, plate, seenGUIDs, seenPlates, collected)
    if plate and seenPlates[plate] then
        return true
    end

    if safeGUID and seenGUIDs[safeGUID] then
        return true
    end

    -- Compare against already-collected entries when UnitIsUnit is accessible
    local hadSecretCompare = false
    if UnitIsUnit then
        for i = 1, #collected do
            local same = NS.SafeBool(UnitIsUnit(unit, collected[i].unit))
            if same == true then
                return true
            elseif same == nil then
                hadSecretCompare = true
            end
        end
    end

    -- If this is an alias token (e.g. "target") and we could NOT prove it is distinct
    -- from already-collected enemies because GUID & UnitIsUnit are secret, skip it
    -- unless we have no enemies collected yet.
    if isAlias and (not safeGUID) and (not plate) and hadSecretCompare and #collected > 0 then
        return true
    end

    if plate then
        seenPlates[plate] = true
    end
    if safeGUID then
        seenGUIDs[safeGUID] = true
    end
    return false
end

--- Discover, filter, deduplicate, and sort all enemies currently in combat.
--- Only uses naturally-unique unit token sets (boss1..5, visible nameplates)
--- plus player's own target as fallback — never duplicates mobs per party member.
function Units:CollectEnemies()
    local candidates = {}

    -- 1. Boss encounter frames (mutually unique; highest priority)
    for i = 1, 5 do
        candidates[#candidates + 1] = { unit = "boss" .. i, isBoss = true, isAlias = false }
    end

    -- 2. Visible enemy nameplates (mutually unique 1-to-1 per creature)
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local ok, plates = pcall(C_NamePlate.GetNamePlates, false)
        if ok and plates then
            for i = 1, #plates do
                local plate = plates[i]
                if plate and not (plate.IsForbidden and plate:IsForbidden()) then
                    local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
                    if unit then
                        candidates[#candidates + 1] = { unit = unit, isBoss = false, isAlias = false, plate = plate }
                    end
                end
            end
        end
    else
        for i = 1, 40 do
            candidates[#candidates + 1] = { unit = "nameplate" .. i, isBoss = false, isAlias = false }
        end
    end

    -- 3. Player's own target (alias fallback if target's nameplate is off-screen or disabled)
    candidates[#candidates + 1] = { unit = "target", isBoss = false, isAlias = true }

    local seenGUIDs = {}
    local seenPlates = {}
    local enemies = {}

    for i = 1, #candidates do
        local cand = candidates[i]
        local unit = cand.unit
        if IsValidCombatEnemy(unit, cand.isBoss) then
            local rawGUID = UnitGUID and UnitGUID(unit) or nil
            local safeGUID = (NS.CanAccess(rawGUID) and type(rawGUID) == "string") and rawGUID or nil
            local plate = cand.plate or GetUnitPlate(unit)

            if not CheckDuplicateOrUnverifiable(unit, cand.isAlias, safeGUID, plate, seenGUIDs, seenPlates, enemies) then
                local key = GetStableOrderKey(unit, safeGUID, plate)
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
