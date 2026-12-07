local addonName, NS = ...

NS.name = addonName
NS.version = "1.0.0"

NS.DEFAULTS = {
    locked = true,
    scale = 1.0,
    maxRows = 10,
    showOutOfCombat = false,
    rowWidth = 210,
    castBarWidth = 140,
    point = "LEFT",
    relativePoint = "LEFT",
    x = 40,
    y = 80,
    npIconPos = "left",      -- "left", "right", "top", "bottom", "off"
    npIconSize = 18,         -- 10..36
    npIconPartyOnly = false, -- only show nameplate icons in party/raid
    npGlowEnabled = true,    -- master toggle for nameplate threat glow
    npGlowAuto = true,       -- auto-detect tank/dps glow from class & form/stance
    npGlowMode = "dps",      -- manual mode when npGlowAuto is false: "dps", "tank", "all"
    npGlowPartyOnly = false, -- only show nameplate glow in party/raid
    debugLogging = false,    -- opt-in SavedVariables debug log (0 overhead when false)
}

NS.testMode = false

-- ---------------------------------------------------------------------------
-- WoW 12.0+ / WoW: Forever (Interface 16001) Secret Value Safety Helpers
-- ---------------------------------------------------------------------------

function NS.IsSecret(val)
    if issecretvalue and issecretvalue(val) then
        return true
    end
    return false
end

function NS.CanAccess(val)
    if NS.IsSecret(val) then
        return false
    end
    if canaccessvalue then
        return canaccessvalue(val) and true or false
    end
    return true
end

function NS.SafeBool(val)
    if not NS.CanAccess(val) then
        return nil
    end
    if val == nil then
        return nil
    end
    return val and true or false
end

function NS.SafeNumber(val)
    if not NS.CanAccess(val) then
        return nil
    end
    if type(val) == "number" then
        return val
    end
    return nil
end

function NS.FormatSafe(val)
    if NS.IsSecret(val) then
        return "<secret>"
    end
    if type(val) == "number" then
        if val == math.floor(val) then
            return tostring(val)
        end
        return string.format("%.2f", val)
    end
    return tostring(val)
end

function NS.Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cff4fd1c5ThreatList:|r " .. tostring(msg))
    end
end

-- ---------------------------------------------------------------------------
-- Opt-In Debug Logger (Writes to ThreatListDB.debugLog -> SavedVariables)
-- Strictly zero allocations / zero work when NS.db.debugLogging is false.
-- ---------------------------------------------------------------------------

local MAX_DEBUG_ENTRIES = 500
local EVAL_LOG_THROTTLE = 2.0
local lastEvalLog = {}
local lastLoggedRoleKey = nil

NS.MAX_DEBUG_ENTRIES = MAX_DEBUG_ENTRIES

function NS.DebugLog(tag, message)
    if not (NS.db and NS.db.debugLogging) then
        return
    end
    local log = NS.db.debugLog
    if type(log) ~= "table" then
        log = {}
        NS.db.debugLog = log
    end
    local ts = (date and date("%H:%M:%S")) or string.format("%.1f", GetTime and GetTime() or 0)
    log[#log + 1] = string.format("[%s] [%s] %s", ts, tostring(tag), tostring(message))
    if #log > MAX_DEBUG_ENTRIES then
        table.remove(log, 1)
    end
end

function NS.ClearDebugLog()
    if NS.db then
        NS.db.debugLog = {}
    end
    wipe(lastEvalLog)
    if NS.SettingsUI and NS.SettingsUI.Refresh then
        NS.SettingsUI:Refresh()
    end
end

function NS.ResetDebugThrottle()
    wipe(lastEvalLog)
end

--- Log a threat evaluation only when a unit's state changed or EVAL_LOG_THROTTLE elapsed.
function NS.DebugLogEval(mobUnit, queryUnit, rawIsTanking, rawStatus, rawScaled, rawPct, rawThreatVal, directLead, fallbackStatus, tier, outTank, outPct, isSecureFallback)
    if not (NS.db and NS.db.debugLogging) then
        return
    end

    local now = (GetTime and GetTime()) or 0
    local fmt = NS.FormatSafe
    local sig = string.format("%s|%s|%s|%s|%s",
        tostring(queryUnit), tostring(tier), tostring(isSecureFallback),
        fmt(rawStatus), fmt(fallbackStatus))

    local prev = lastEvalLog[mobUnit]
    if prev and prev.sig == sig and (now - prev.t) < EVAL_LOG_THROTTLE then
        return
    end

    lastEvalLog[mobUnit] = { sig = sig, t = now }

    local unitLabel = (mobUnit == queryUnit) and mobUnit or (mobUnit .. "->" .. queryUnit)
    NS.DebugLog("EVAL", string.format(
        "%s D=(%s,%s,%s,%s,%s) S=%s L=%s => tier=%s tank=%s pct=%s fb=%s",
        unitLabel,
        fmt(rawIsTanking), fmt(rawStatus), fmt(rawScaled), fmt(rawPct), fmt(rawThreatVal),
        fmt(fallbackStatus), fmt(directLead),
        fmt(tier), fmt(outTank), fmt(outPct), fmt(isSecureFallback)
    ))
end

function NS.RunDebugSnapshot()
    local fmt = NS.FormatSafe
    local unitsToCheck = { "target" }
    if C_NamePlate and C_NamePlate.GetNamePlateForUnit and UnitExists and UnitExists("target") then
        local ok, tp = pcall(C_NamePlate.GetNamePlateForUnit, "target", false)
        if ok and tp and tp.namePlateUnitToken then
            unitsToCheck[#unitsToCheck + 1] = tp.namePlateUnitToken
        end
    end

    local role, reason = "?", ""
    if NS.Threat and NS.Threat.ResolvePlayerRole then
        role, reason = NS.Threat.ResolvePlayerRole()
    end
    local inGroup = (IsInRaid and IsInRaid()) and "raid" or ((IsInGroup and IsInGroup()) and "party" or "solo")
    local header = string.format("role=%s(%s) group=%s glowAuto=%s glowMode=%s",
        tostring(role), tostring(reason), inGroup,
        tostring(NS.db and NS.db.npGlowAuto), tostring(NS.db and NS.db.npGlowMode))
    NS.Print("[SNAP] " .. header)
    NS.DebugLog("SNAP", header)

    for i = 1, #unitsToCheck do
        local u = unitsToCheck[i]
        if UnitExists and UnitExists(u) then
            local a, b, c, d, e
            if UnitDetailedThreatSituation then
                local ok
                ok, a, b, c, d, e = pcall(UnitDetailedThreatSituation, "player", u)
                if not ok then a, b, c, d, e = nil, nil, nil, nil, nil end
            end
            local st
            if UnitThreatSituation then
                local ok, v = pcall(UnitThreatSituation, "player", u)
                if ok then st = v end
            end
            local l
            if UnitThreatPercentageOfLead then
                local ok, v = pcall(UnitThreatPercentageOfLead, "player", u)
                if ok then l = v end
            end
            local tier, isTk, pct, fb = NS.Threat.EvaluateUnit(u)
            local line = string.format("[%s] D=(%s,%s,%s,%s,%s) S=%s L=%s => Tier=%s tank=%s pct=%s fb=%s",
                u, fmt(a), fmt(b), fmt(c), fmt(d), fmt(e), fmt(st), fmt(l),
                fmt(tier), fmt(isTk), fmt(pct), fmt(fb))
            NS.Print(line)
            NS.DebugLog("SNAP", line)
        else
            NS.Print("[" .. u .. "] does not exist.")
        end
    end

    if NS.SettingsUI and NS.SettingsUI.Refresh then
        NS.SettingsUI:Refresh()
    end
end

-- ---------------------------------------------------------------------------
-- SavedVariables Initialization
-- ---------------------------------------------------------------------------

local function CopyDefaults(dst, src)
    if type(dst) ~= "table" then
        dst = {}
    end
    for k, v in pairs(src) do
        if dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

function NS.InitDB()
    ThreatListDB = CopyDefaults(ThreatListDB, NS.DEFAULTS)
    -- Migrate earlier npGlowMode = "auto" / "off" values cleanly into the new booleans
    if ThreatListDB.npGlowMode == "auto" then
        ThreatListDB.npGlowAuto = true
        ThreatListDB.npGlowEnabled = true
        ThreatListDB.npGlowMode = "dps"
    elseif ThreatListDB.npGlowMode == "off" then
        ThreatListDB.npGlowEnabled = false
        ThreatListDB.npGlowMode = "dps"
    end
    if type(ThreatListDB.debugLog) ~= "table" then
        ThreatListDB.debugLog = {}
    end
    NS.db = ThreatListDB
end

function NS.ResetDB()
    ThreatListDB = CopyDefaults({}, NS.DEFAULTS)
    ThreatListDB.debugLog = {}
    NS.db = ThreatListDB
    wipe(lastEvalLog)
    if NS.UI and NS.UI.ApplySettings then
        NS.UI:ApplySettings()
    end
    if NS.SettingsUI and NS.SettingsUI.Refresh then
        NS.SettingsUI:Refresh()
    end
    NS.RequestUpdate(true)
    NS.Print("Settings reset to defaults.")
end

-- ---------------------------------------------------------------------------
-- Update Scheduler (Event-Driven + Throttled Active Ticker)
-- ---------------------------------------------------------------------------

local UPDATE_INTERVAL = 0.10
local elapsedSinceUpdate = 0
local needsRefresh = false
local isTicking = false

local driverFrame = CreateFrame("Frame", "ThreatListDriverFrame", UIParent)

local function DoRefresh()
    elapsedSinceUpdate = 0
    needsRefresh = false

    if not NS.UI then
        return
    end

    if NS.testMode then
        NS.UI:RenderTestMode()
        return
    end

    local enemies = NS.Units and NS.Units:CollectEnemies() or {}
    NS.UI:RenderEnemies(enemies)

    if NS.Nameplates and NS.Nameplates.UpdateAll then
        NS.Nameplates:UpdateAll()
    end

    -- Keep lightweight ticker active only while enemies are visible or player is in combat
    local inCombat = UnitAffectingCombat and UnitAffectingCombat("player")
    if #enemies > 0 or inCombat then
        isTicking = true
    else
        isTicking = false
    end
end

function NS.RequestUpdate(immediate)
    needsRefresh = true
    isTicking = true
    if immediate then
        DoRefresh()
    end
end

driverFrame:SetScript("OnUpdate", function(_, elapsed)
    if NS.testMode then
        if NS.UI and NS.UI.UpdateTestCasts then
            NS.UI:UpdateTestCasts(elapsed)
        end
        return
    end

    if NS.UI and NS.UI.UpdateFallbackCastBars then
        NS.UI:UpdateFallbackCastBars(elapsed)
    end

    if NS.Nameplates and NS.Nameplates.UpdatePulse then
        NS.Nameplates:UpdatePulse(elapsed)
    end

    if not isTicking and not needsRefresh then
        return
    end

    elapsedSinceUpdate = elapsedSinceUpdate + elapsed
    if elapsedSinceUpdate >= UPDATE_INTERVAL then
        DoRefresh()
    end
end)

-- ---------------------------------------------------------------------------
-- Slash Commands (/tl, /threatlist)
-- ---------------------------------------------------------------------------

local function HandleSlashCommand(input)
    local cmd, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()

    if cmd == "lock" then
        NS.db.locked = true
        NS.UI:ApplySettings()
        NS.Print("Frame locked.")
    elseif cmd == "unlock" then
        NS.db.locked = false
        NS.UI:ApplySettings()
        NS.Print("Frame unlocked. Drag the header to reposition, then run /tl lock.")
    elseif cmd == "test" then
        NS.testMode = not NS.testMode
        if NS.testMode then
            NS.Print("Test preview enabled. Run /tl test again to exit.")
            NS.UI:RenderTestMode()
        else
            NS.Print("Test preview disabled.")
            NS.RequestUpdate(true)
        end
    elseif cmd == "reset" then
        NS.testMode = false
        NS.ResetDB()
    elseif cmd == "scale" then
        local num = tonumber(arg)
        if num and num >= 0.5 and num <= 2.0 then
            NS.db.scale = num
            NS.UI:ApplySettings()
            NS.Print(string.format("Scale set to %.2f.", num))
        else
            NS.Print("Usage: /tl scale <0.5 - 2.0>")
        end
    elseif cmd == "max" then
        local num = math.floor(tonumber(arg) or 0)
        if num >= 1 and num <= 20 then
            NS.db.maxRows = num
            NS.RequestUpdate(true)
            NS.Print(string.format("Max rows set to %d.", num))
        else
            NS.Print("Usage: /tl max <1 - 20>")
        end
    elseif cmd == "ooc" then
        NS.db.showOutOfCombat = not NS.db.showOutOfCombat
        NS.UI:ApplySettings()
        NS.RequestUpdate(true)
        NS.Print("Show header out of combat: " .. (NS.db.showOutOfCombat and "ON" or "OFF"))
    elseif cmd == "options" or cmd == "config" or cmd == "settings" then
        if NS.SettingsUI and NS.SettingsUI.Open then
            NS.SettingsUI:Open()
        end
    elseif cmd == "debug" then
        NS.RunDebugSnapshot()
    elseif cmd == "debuglog" then
        local sub = (arg or ""):lower()
        if sub == "clear" then
            NS.ClearDebugLog()
            NS.Print("Debug log cleared.")
        elseif sub == "on" then
            NS.db.debugLogging = true
            NS.DebugLog("SYS", "Debug logging enabled (v" .. NS.version .. ")")
            if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
            NS.Print("Debug logging: ON (saved to WTF/Account/<ACCOUNT>/SavedVariables/ThreatList.lua on /reload).")
        elseif sub == "off" then
            NS.DebugLog("SYS", "Debug logging disabled")
            NS.db.debugLogging = false
            if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
            NS.Print("Debug logging: OFF (" .. tostring(#(NS.db.debugLog or {})) .. " entries stored).")
        else
            NS.db.debugLogging = not NS.db.debugLogging
            if NS.db.debugLogging then
                NS.DebugLog("SYS", "Debug logging enabled (v" .. NS.version .. ")")
                NS.Print("Debug logging: ON (saved to SavedVariables/ThreatList.lua on /reload; /tl debuglog clear to reset).")
            else
                NS.Print("Debug logging: OFF (" .. tostring(#(NS.db.debugLog or {})) .. " entries stored).")
            end
            if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
        end
    elseif cmd == "status" then
        local role, reason = NS.Threat.ResolvePlayerRole()
        local glowState = (not NS.db.npGlowEnabled) and "OFF"
            or (NS.db.npGlowAuto and ("AUTO -> " .. role .. " (" .. tostring(reason) .. ")") or ("MANUAL -> " .. tostring(NS.db.npGlowMode):upper()))
        NS.Print("Nameplate Icon: " .. tostring(NS.db.npIconPos) .. " (" .. tostring(NS.db.npIconSize) .. "px, partyOnly=" .. tostring(NS.db.npIconPartyOnly) .. ")")
        NS.Print("Nameplate Glow: " .. glowState .. " (partyOnly=" .. tostring(NS.db.npGlowPartyOnly) .. ")")
        NS.Print("Debug Logging: " .. (NS.db.debugLogging and "ON" or "OFF") .. " (" .. tostring(#(NS.db.debugLog or {})) .. "/" .. tostring(MAX_DEBUG_ENTRIES) .. " entries)")
    elseif cmd == "npicon" then
        local pos = (arg or ""):lower()
        if pos == "left" or pos == "right" or pos == "top" or pos == "bottom" or pos == "off" then
            NS.db.npIconPos = pos
            if NS.Nameplates and NS.Nameplates.UpdateAll then
                NS.Nameplates:UpdateAll()
            end
            if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
            NS.Print("Nameplate threat icon set to: " .. pos)
        else
            NS.Print("Usage: /tl npicon <left|right|top|bottom|off> (current: " .. tostring(NS.db.npIconPos) .. ")")
        end
    elseif cmd == "npiconsize" then
        local num = math.floor(tonumber(arg) or 0)
        if num >= 10 and num <= 36 then
            NS.db.npIconSize = num
            if NS.Nameplates and NS.Nameplates.UpdateAll then
                NS.Nameplates:UpdateAll()
            end
            if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
            NS.Print(string.format("Nameplate icon size set to %dpx.", num))
        else
            NS.Print("Usage: /tl npiconsize <10 - 36> (current: " .. tostring(NS.db.npIconSize) .. ")")
        end
    elseif cmd == "npiconparty" then
        NS.db.npIconPartyOnly = not NS.db.npIconPartyOnly
        if NS.Nameplates and NS.Nameplates.UpdateAll then NS.Nameplates:UpdateAll() end
        if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
        NS.Print("Nameplate icons party/raid only: " .. (NS.db.npIconPartyOnly and "ON" or "OFF"))
    elseif cmd == "npglowparty" then
        NS.db.npGlowPartyOnly = not NS.db.npGlowPartyOnly
        if NS.Nameplates and NS.Nameplates.UpdateAll then NS.Nameplates:UpdateAll() end
        if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
        NS.Print("Nameplate glow party/raid only: " .. (NS.db.npGlowPartyOnly and "ON" or "OFF"))
    elseif cmd == "npparty" then
        local nextVal = not (NS.db.npIconPartyOnly and NS.db.npGlowPartyOnly)
        NS.db.npIconPartyOnly = nextVal
        NS.db.npGlowPartyOnly = nextVal
        if NS.Nameplates and NS.Nameplates.UpdateAll then NS.Nameplates:UpdateAll() end
        if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
        NS.Print("Nameplate icons & glow party/raid only: " .. (nextVal and "ON" or "OFF"))
    elseif cmd == "npauto" then
        NS.db.npGlowAuto = not NS.db.npGlowAuto
        if NS.Nameplates and NS.Nameplates.UpdateAll then NS.Nameplates:UpdateAll() end
        if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
        if NS.db.npGlowAuto then
            local role, reason = NS.Threat.ResolvePlayerRole()
            NS.Print("Auto-detect glow role: ON (current: " .. role .. " via " .. tostring(reason) .. ")")
        else
            NS.Print("Auto-detect glow role: OFF (manual mode: " .. tostring(NS.db.npGlowMode) .. ")")
        end
    elseif cmd == "npglow" then
        local mode = (arg or ""):lower()
        if mode == "auto" then
            NS.db.npGlowEnabled = true
            NS.db.npGlowAuto = true
            if NS.Nameplates and NS.Nameplates.UpdateAll then NS.Nameplates:UpdateAll() end
            if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
            local role, reason = NS.Threat.ResolvePlayerRole()
            NS.Print("Nameplate glow set to: auto (" .. role .. " via " .. tostring(reason) .. ")")
        elseif mode == "dps" or mode == "tank" or mode == "all" then
            NS.db.npGlowEnabled = true
            NS.db.npGlowAuto = false
            NS.db.npGlowMode = mode
            if NS.Nameplates and NS.Nameplates.UpdateAll then NS.Nameplates:UpdateAll() end
            if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
            NS.Print("Nameplate glow set to manual mode: " .. mode)
        elseif mode == "off" then
            NS.db.npGlowEnabled = false
            if NS.Nameplates and NS.Nameplates.UpdateAll then NS.Nameplates:UpdateAll() end
            if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
            NS.Print("Nameplate glow disabled.")
        elseif mode == "on" then
            NS.db.npGlowEnabled = true
            if NS.Nameplates and NS.Nameplates.UpdateAll then NS.Nameplates:UpdateAll() end
            if NS.SettingsUI and NS.SettingsUI.Refresh then NS.SettingsUI:Refresh() end
            NS.Print("Nameplate glow enabled.")
        else
            NS.Print("Usage: /tl npglow <auto|dps|tank|all|on|off>")
        end
    else
        NS.Print("Commands:")
        NS.Print("  /tl options                    - Open the ThreatList settings panel")
        NS.Print("  /tl status                     - Show current nameplate & detected role status")
        NS.Print("  /tl unlock | lock              - Unlock or lock frame dragging")
        NS.Print("  /tl test                       - Toggle sample preview (all 6 icons & cast bars)")
        NS.Print("  /tl scale <0.5-2.0>            - Adjust HUD scale")
        NS.Print("  /tl max <1-20>                 - Set maximum visible enemies")
        NS.Print("  /tl ooc                        - Toggle showing frame header out of combat")
        NS.Print("  /tl npicon <left|right|top|bottom|off> - Nameplate threat icon position")
        NS.Print("  /tl npiconsize <10-36>         - Nameplate threat icon size")
        NS.Print("  /tl npiconparty | npglowparty | npparty - Party/raid-only nameplate toggles")
        NS.Print("  /tl npauto                     - Toggle class/form auto-detect for glow mode")
        NS.Print("  /tl npglow <auto|dps|tank|all|on|off>  - Configure nameplate glow mode")
        NS.Print("  /tl debug | debuglog [on|off|clear]    - Snapshot target or toggle SavedVariables log")
        NS.Print("  /tl reset                      - Reset position and settings")
    end
end

SLASH_THREATLIST1 = "/threatlist"
SLASH_THREATLIST2 = "/tl"
SlashCmdList["THREATLIST"] = HandleSlashCommand

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local EVENTS = {
    "ADDON_LOADED",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_TARGET_CHANGED",
    "PLAYER_FOCUS_CHANGED",
    "NAME_PLATE_UNIT_ADDED",
    "NAME_PLATE_UNIT_REMOVED",
    "UNIT_THREAT_LIST_UPDATE",
    "UNIT_THREAT_SITUATION_UPDATE",
    "UNIT_HEALTH",
    "UNIT_MAXHEALTH",
    "UNIT_SPELLCAST_START",
    "UNIT_SPELLCAST_STOP",
    "UNIT_SPELLCAST_FAILED",
    "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_DELAYED",
    "UNIT_SPELLCAST_CHANNEL_START",
    "UNIT_SPELLCAST_CHANNEL_STOP",
    "UNIT_SPELLCAST_CHANNEL_UPDATE",
    "UNIT_SPELLCAST_INTERRUPTIBLE",
    "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
    "INSTANCE_ENCOUNTER_ENGAGE_UNIT",
    "GROUP_ROSTER_UPDATE",
    "PLAYER_ROLES_ASSIGNED",
    "PLAYER_SPECIALIZATION_CHANGED",
    "UPDATE_SHAPESHIFT_FORM",
    "UNIT_AURA",
}

for i = 1, #EVENTS do
    pcall(driverFrame.RegisterEvent, driverFrame, EVENTS[i])
end

driverFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then
            return
        end
        NS.InitDB()
        if NS.UI and NS.UI.Initialize then
            NS.UI:Initialize()
        end
        if NS.SettingsUI and NS.SettingsUI.Initialize then
            NS.SettingsUI:Initialize()
        end
        NS.Print("Loaded (v" .. NS.version .. "). Use /tl options, /tl test, or /tl unlock.")
        NS.RequestUpdate(true)
        return
    end

    if event == "UNIT_AURA" then
        -- Only refresh on player aura changes (e.g. Righteous Fury, Metamorphosis, Way of Earth)
        if arg1 == "player" then
            if NS.db and NS.db.debugLogging and NS.Threat and NS.Threat.ResolvePlayerRole then
                local r, reason = NS.Threat.ResolvePlayerRole()
                local rk = tostring(r) .. ":" .. tostring(reason)
                if rk ~= lastLoggedRoleKey then
                    lastLoggedRoleKey = rk
                    NS.DebugLog("ROLE", "UNIT_AURA -> " .. rk)
                end
            end
            if NS.Nameplates and NS.Nameplates.UpdateAll then
                NS.Nameplates:UpdateAll()
            end
            if NS.SettingsUI and NS.SettingsUI.Refresh then
                NS.SettingsUI:Refresh()
            end
        end
        return
    end

    if event == "UPDATE_SHAPESHIFT_FORM" then
        if NS.db and NS.db.debugLogging and NS.Threat and NS.Threat.ResolvePlayerRole then
            local r, reason = NS.Threat.ResolvePlayerRole()
            local rk = tostring(r) .. ":" .. tostring(reason)
            if rk ~= lastLoggedRoleKey then
                lastLoggedRoleKey = rk
                NS.DebugLog("ROLE", "SHAPESHIFT -> " .. rk)
            end
        end
        if NS.Nameplates and NS.Nameplates.UpdateAll then
            NS.Nameplates:UpdateAll()
        end
        if NS.SettingsUI and NS.SettingsUI.Refresh then
            NS.SettingsUI:Refresh()
        end
        return
    end

    if event == "PLAYER_REGEN_ENABLED" then
        NS.DebugLog("COMBAT", "Leave combat")
        NS.ResetDebugThrottle()
        if NS.Threat and NS.Threat.ResetCache then
            NS.Threat.ResetCache()
        end
        if NS.Units and NS.Units.ResetCombatState then
            NS.Units:ResetCombatState()
        end
        if NS.Nameplates and NS.Nameplates.HideAll then
            NS.Nameplates:HideAll()
        end
        NS.RequestUpdate(true)
        return
    end

    if event == "PLAYER_REGEN_DISABLED" then
        NS.DebugLog("COMBAT", "Enter combat")
        NS.RequestUpdate(true)
        return
    end

    if event == "PLAYER_TARGET_CHANGED" then
        if NS.db and NS.db.debugLogging then
            local exists = UnitExists and UnitExists("target")
            local canAtk = exists and UnitCanAttack and NS.SafeBool(UnitCanAttack("player", "target"))
            NS.DebugLog("TARGET", "exists=" .. tostring(exists) .. " attackable=" .. tostring(canAtk))
        end
        NS.RequestUpdate(true)
        return
    end

    if event == "NAME_PLATE_UNIT_ADDED" then
        if NS.Nameplates and NS.Nameplates.OnNamePlateAdded then
            NS.Nameplates:OnNamePlateAdded(arg1)
        end
        NS.RequestUpdate(true)
        return
    end

    if event == "NAME_PLATE_UNIT_REMOVED" then
        if NS.Threat and NS.Threat.ClearUnitCache then
            NS.Threat.ClearUnitCache(arg1)
        end
        if NS.Nameplates and NS.Nameplates.OnNamePlateRemoved then
            NS.Nameplates:OnNamePlateRemoved(arg1)
        end
        NS.RequestUpdate(true)
        return
    end

    if event == "PLAYER_ENTERING_WORLD" then
        if NS.Threat and NS.Threat.ResetCache then
            NS.Threat.ResetCache()
        end
        NS.RequestUpdate(true)
        return
    end

    if event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT"
        or event == "PLAYER_ROLES_ASSIGNED" or event == "PLAYER_SPECIALIZATION_CHANGED"
    then
        NS.RequestUpdate(true)
        return
    end

    -- High-frequency combat/cast/health events use the throttled refresh
    if event:find("^UNIT_SPELLCAST") then
        NS.RequestUpdate(true)
    else
        NS.RequestUpdate(false)
    end
end)

ThreatList = NS
