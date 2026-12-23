# AGENTS.md — ThreatList

Developer & agent reference for **ThreatList**, a display-only **World of Warcraft: Forever (`Interface: 16001`)** threat HUD modeled after Final Fantasy XIV's Enemy List, with optional enemy nameplate threat icons and role-aware threat glows.

---

## 1. Project Overview & File Map

- **Target Client:** World of Warcraft: Forever (`## Interface: 16001`, 12.0-based client architecture codenamed *Camelot*).
- **Lua Runtime:** WoW embeds **Lua 5.1** (use global `unpack`, `wipe`; avoid Lua 5.2+ features such as `goto`, `table.unpack`, bitwise operators).
- **Local WoW AddOns Directory:**
  `/var/home/Eremite/.local/share/Steam/steamapps/compatdata/3357858172/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/ThreatList/`
- **Packaging:** CurseForge packager uses `.pkgmeta` (`package-as: ThreatList`, ignoring `AGENTS.md` and `package.sh`). For local zip builds, run `./package.sh` to generate `dist/ThreatList-v<version>.zip` (with `INSTALL.txt` at the zip root and release files inside `ThreatList/`). `dist/` is git-ignored.

| File | Responsibility |
| --- | --- |
| `ThreatList.toc` | Manifest (`Interface: 16001`, `SavedVariables: ThreatListDB`, load order). |
| `Core.lua` | Addon namespace (`NS`), Secret Value helpers (`IsSecret`, `CanAccess`, `SafeBool`, `SafeNumber`), `ThreatListDB` init/migration, throttled `0.10s` combat refresh loop, event dispatcher, and `/tl` / `/threatlist` slash commands (including `/tl debug`). |
| `Threat.lua` | 6-tier threat classification, `ResolveBestThreatUnit`, `UnitThreatPercentageOfLead` & group `#2` lead math, fallback status mapping, class/form/stance/aura role auto-detection, and nameplate glow rules. |
| `Units.lua` | Combat enemy discovery (`boss1–5`, visible enemy nameplates, `target` fallback), Secret-Value-safe deduplication via nameplate frame pointer identity, and stable boss-first sorting. |
| `UI.lua` | FFXIV-style vertical enemy list (threat icon left, name + compact health bar center, cast/channel bar right, target highlight, `/tl test` preview). |
| `Nameplates.lua` | Zero-taint overlay pool for Blizzard default enemy nameplates (threat icon + 3-ring layered glow + urgency pulse + party-only toggles). |
| `Settings.lua` | Standalone, zero-taint `/tl options` popup window (`ThreatListOptionsWindow`). |
| `Media/*.tga` | Six 64×64 uncompressed 32-bit BGRA `.tga` threat icons (`16402` bytes each). |
| `.pkgmeta` | CurseForge packager configuration (`package-as: ThreatList`, ignores dev/packaging files). |
| `package.sh` | Builds shareable release zip in `dist/`. |

> **WoW Asset Cache Note:** Modifying existing `.lua` files only needs `/reload` in-game, but adding any **new `.lua` file to `.toc`** or any **new `.tga` texture** requires a **full client restart** for WoW to recognize it.

---

## 2. Threat Tiers & Glow Behavior

| Tier | Key | Icon File | DPS (% of tank) | Tank (lead over #2) | Glow Color (RGB) |
| --- | --- | --- | --- | --- | --- |
| `1` | `LOW` | `threat_green_circle.tga` | `< 50%` | — | `0.24, 0.90, 0.42` |
| `2` | `MEDIUM` | `threat_yellow_up.tga` | `50%` – `< 80%` | — | `1.00, 0.90, 0.22` |
| `3` | `HIGH` | `threat_orange_down.tga` | `80%` – `< 100%` | — | `1.00, 0.56, 0.12` |
| `4` | `TANKING` | `threat_red_square.tga` | `100%` – `200%` | `<= 200%` lead (or insecure/fallback) | `1.00, 0.22, 0.22` |
| `5` | `OVER_TANK` | `threat_red_star.tga` | `> 200%` – `500%` | `> 200%` – `500%` lead | `1.00, 0.12, 0.24` |
| `6` | `MASSIVE_TANK` | `threat_red_star2.tga` | `> 500%` | `> 500%` lead (or uncontested solo) | `1.00, 0.08, 0.32` |

### Nameplate Glow Modes (`Threat.ShouldGlowForTier`)
- **`dps`:** Glows on Tier `3+` (Orange / Red, `80%+`); pulses on Tier `4+` (`100%+`).
- **`tank`:** Glows on Tier `< 5` (anything not Red Star / Double Red Star); pulses on Tier `<= 3` (no aggro). Stays quiet when `isSecureFallback == true` (untargeted `nameplateN` with `status == 3` and no exact % available).
- **`all`:** Glows on all 6 tiers; pulses on Tier `4+`.
- **Auto-Detect (`npGlowAuto`, default `true`):** Priority order in `Threat.ResolvePlayerRole()`:
  1. **Druid (`DRUID`):** `GetShapeshiftFormID()` `5` (Bear) / `8` (Dire Bear) or spellID `5487` / `9634` → `TANK`; Cat (`1` / `768`), Moonkin (`31`), Caster → `DPS` (overrides group role).
  2. **Warrior (`WARRIOR`):** Form ID `18` / spellID `71` (Defensive Stance) → `TANK`; Battle (`17` / `2457`) or Berserker (`19` / `2458`) → `DPS` (overrides group role).
  3. **Aura-based tanks:** Paladin Righteous Fury (`25780`), Warlock Metamorphosis (`403789`), Shaman Way of Earth (`408531`), Rogue Just a Flesh Wound (`400014`), DK Blood Presence (`48263`) → `TANK`.
  4. **Fallback:** `UnitGroupRolesAssigned("player")` → `GetSpecializationRole(GetSpecialization())` → `"DPS"`.
  - Listens to `UPDATE_SHAPESHIFT_FORM`, player `UNIT_AURA`, `PLAYER_ROLES_ASSIGNED`, and `PLAYER_SPECIALIZATION_CHANGED`.

---

## 3. Observed WoW: Forever (`16001`) API Behavior & Return Values

### Live In-Game Observations
Testing in a 5-man party on WoW: Forever (`1.60.1.16001`) produced:
- `UnitDetailedThreatSituation("player", "target")` → `true, 3, 100, 0, 1027` with `UnitThreatPercentageOfLead("player", "target")` → `218.97`
- `UnitDetailedThreatSituation("player", "target")` → `true, 3, 100, 90, 2083` with `UnitThreatPercentageOfLead("player", "target")` → `765`

Key takeaways from live behavior:
1. **`rawPct` when `isTanking == true` is unreliable:** Observed returning `0` and `90` (and historically `255` in other clients). **Never** use `rawPct` to compute tank lead when `isTanking == true`.
2. **`UnitThreatPercentageOfLead("player", unit)` is authoritative when tanking:** Returns the exact server-side lead percentage over #2 (e.g., `218.97`, `765`), matching `playerThreatValue / secondThreatValue * 100` to two decimals and handling pets/NPCs/out-of-range #2 units automatically.
   - Note: Blizzard's own Target Frame numeric display (`threatShowNumeric`) shows whole percentages `1%–99%` below 100%, `100%` at parity, and coarse/rounded hundreds above 100%, whereas `UnitThreatPercentageOfLead` exposes the exact float.
3. **`"target"` vs `nameplateN` discrepancy:** On WoW: Forever (`16001`), the server only streams detailed threat (`UnitDetailedThreatSituation` / `UnitThreatPercentageOfLead`) for `"target"`, `"focus"`, and `"boss1–5"`, while untargeted background `nameplateN` tokens only receive 4-state `UnitThreatSituation` (`0–3`).
   - **Fix in `Threat.lua`:** `ResolveBestThreatUnit(mobUnit)` upgrades any `nameplateN` matching `"target"`, `"focus"`, `"boss1–5"`, or `"mouseover"` via **nameplate frame pointer identity** (`C_NamePlate.GetNamePlateForUnit(mobUnit, false) == C_NamePlate.GetNamePlateForUnit(cand, false)`), which is never a Secret Value.
   - **Per-plate tank tier cache (`cachedTankTier[plate]`):** Once a mob is targeted and verified at `status == 3` (Red Square / Red Star / Double Red Star), its last-known tier is preserved on that nameplate frame while `UnitThreatSituation` remains `3` after switching targets. It is invalidated immediately if `status` drops below `3` (`2`/`1`/`0`), on `NAME_PLATE_UNIT_REMOVED` (prevents stale inheritance on recycled plates), or on `PLAYER_REGEN_ENABLED` / `PLAYER_ENTERING_WORLD`. Never-targeted mobs at `status == 3` show Red Star (`isSecureFallback = true`) until targeted to refine or status drops to `2`.
4. **`NS.SafeBool(nil)` MUST return `nil` (not `false`):** If `UnitDetailedThreatSituation` returns `nil`, converting `nil` to `false` causes `Threat.EvaluateUnit` to treat the unit as `isTanking == false` and skip the Path 2 fallback (`UnitThreatSituation` / `UnitThreatPercentageOfLead`).
5. **Fallback `status` mapping (untargeted nameplates with no exact %):**
   - `0` → Tier 1 (Green Circle)
   - `1` → Tier 3 (Orange Down-Triangle)
   - `2` → Tier 4 (Red Square, insecurely tanking / contested)
   - `3` → Tier 5 (Red Star, `isSecureFallback = true`, securely tanking until targeted to refine or status drops to `2`)

### WoW 12.0+ Secret Values Rules
Because WoW: Forever runs on the 12.0 engine, combat APIs (`UnitGUID`, `UnitIsUnit`, `UnitName`, `UnitHealth`, `UnitHealthMax`, `UnitCastingInfo`, `UnitChannelInfo`, `notInterruptible`, threat metrics in restricted contexts) can return opaque **Secret Values**:
- Always guard with `NS.IsSecret(v)` / `NS.CanAccess(v)` (`issecretvalue` / `canaccessvalue`) before **any** Lua comparison (`==`, `~=`, `<`, `>`), arithmetic, concatenation, table indexing, or truthiness check.
- Pass secret values directly to native C++ UI sinks that accept them safely:
  - Health: `StatusBar:SetMinMaxValues(0, maxHp)` and `StatusBar:SetValue(hp)`
  - Text: `FontString:SetText(secretString)` (do NOT write `secretName or "Unknown"` — check `NS.IsSecret(name)` first)
  - Cast bars: `UnitCastingDuration(unit)` / `UnitChannelDuration(unit)` → `StatusBar:SetTimerDuration(dur, Enum.StatusBarInterpolation.Immediate, direction)` (with non-secret timestamp `OnUpdate` fallback)
  - Booleans: `Frame:SetAlphaFromBoolean(secretBool, 1, 0)` (used for target highlight and uninterruptible cast overlay)
- **Enemy Deduplication (`Units.lua`):** Because both `UnitGUID` and `UnitIsUnit` can be secret in party/instance combat, **do NOT scan alias tokens like `party1target..4target` or `raidNtarget`** (this caused 1 mob in a 5-man party to appear 5 times). Only scan naturally-unique sets (`boss1–5`, `C_NamePlate.GetNamePlates(false)`) plus `"target"` as fallback, deduplicating by **nameplate frame object identity** (`seenPlates[plate]`), non-secret `UnitGUID`, and accessible `UnitIsUnit`.

---

## 4. UI, Nameplate & Taint Guardrails

- **Display-Only HUD:** Click-to-target and middle-click taunt on arbitrary combat mobs are blocked by Blizzard's `SecureUnitButtonTemplate` combat lockdown. All HUD rows and nameplate overlays must remain `EnableMouse(false)` (only `headerFrame` enables mouse when explicitly unlocked via `/tl unlock`).
- **No Blizzard Settings Panel Registration (`Settings.lua`):** Intentionally avoids `Settings.RegisterCanvasLayoutCategory`, `Settings.OpenToCategory`, `InterfaceOptions_AddCategory`, `UIPanelWindows`, and `UISpecialFrames`. Touching Blizzard's Settings panel API can propagate taint into `UseContainerItem` and block right-clicking items in bags. Keep `ThreatListOptionsWindow` standalone and immediately `window:Hide()` on creation.
- **Zero-Taint Nameplates (`Nameplates.lua`):**
  - Always check `plate:IsForbidden()` before touching any plate (friendly nameplates in instances are forbidden; enemy nameplates are accessible).
  - Never write keys onto Blizzard's `plate` frame; store overlays in the private table `plateOverlays[plate]`.
  - Resolve bar anchor in order: `UnitFrame.healthBar` → `UnitFrame.HealthBar` → `UnitFrame.HealthBarsContainer` → `UnitFrame` → `plate`.
  - **Z-order:** Keep `overlay.glow` at `math.max(0, barLevel - 1)` with a compact 3-ring outset (`1.5 / 3.0 / 4.5px`, zero overlap between rings) so it sits **behind** the health bar and Blizzard's enemy name text; keep `overlay.iconFrame` at `barLevel + 4` with `ICON_GAP = 6`.
- **Enemy List Z-Order (`UI.lua`):** `row.targetGlow` sits at `row + 1` strictly **below** `row.content` (`row + 3`, holding `icon`, outlined `nameText`, and `hpContainer`), so the target highlight never dims foreground text or icons.
- **Global Discipline:** Only `ThreatList`, `ThreatListDB`, `SLASH_THREATLIST1`, and `SLASH_THREATLIST2` may be written to `_G`.

---

## 5. TGA Asset Specs & Verification Checklist

- **Icon format:** Uncompressed 32-bit BGRA `.tga`, `64×64`, top-left origin (`0x28` descriptor), `16402` bytes (`18`-byte header + `16384` bytes pixel data). Transparent pixels store the outline RGB with `alpha = 0` to prevent bright bilinear filter fringes.
- **Validation commands** (prefix with `rtk proxy` in Antigravity):
  - Syntax & Lua 5.1 check: `luac -p Core.lua Threat.lua Units.lua UI.lua Nameplates.lua Settings.lua` and `luajit -bl <file> /dev/null`
  - Global write audit: `luac -l *.lua | grep -E "main <|SETTABUP.*_ENV|SETGLOBAL"`
  - In-game verification: `/tl test` (all 6 tiers + cast bars), `/tl debug` (compares `[target]` vs `[nameplateN]` raw API returns and evaluated tier), `/tl debuglog [on|off|clear]` (opt-in SavedVariables ring-buffer log, max 500 entries, written on `/reload` to `<WoW>/_forever_/WTF/Account/<ACCOUNT>/SavedVariables/ThreatList.lua`), `/tl status`, `/tl options`.
