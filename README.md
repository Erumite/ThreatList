# ThreatList

A lightweight, display-only World of Warcraft: Forever (`Interface: 16001`) threat HUD modeled after **Final Fantasy XIV's Enemy List**.

## Features

- **FFXIV-Style Vertical Enemy List:** Lists active combat enemies with their name and a compact health bar directly underneath.
- **Right-Side Cast Bars:** Displays an enemy's active cast or channel bar to the right of their name with the spell name overlaid. Uninterruptible casts are visually distinguished.
- **5-Tier Threat Icons:** Displays your threat standing to the left of each enemy's name:
  - **Green Circle:** 0% – 50% of tank threat
  - **Yellow Triangle (Up):** 50% – 80% of tank threat
  - **Orange Triangle (Down):** 80% – 99% of tank threat
  - **Red Square:** 100% – 125% (or while tanking: 100% – 125% lead over #2 threat)
  - **Red Star:** 125%+ (or while tanking: 125%+ lead over #2 threat)
- **Nameplate Threat Icons & Role-Aware Glow:** Optionally places the same threat icon next to each enemy's nameplate (`left`, `right`, `top`, `bottom`, or `off`) and adds a color-coded glow around enemy health bars:
  - **`auto` (default):** Automatically switches between `dps` and `tank` mode based on your assigned role.
  - **`dps`:** Glows only when threat is getting high (Orange 80–99%, Red Square 100–125%, or Red Star 125%+).
  - **`tank`:** Glows whenever threat is **not** a Red Star (under 125% lead or missing aggro).
  - **`all` / `off`:** Glow on all 5 tiers or disable nameplate glow.
- **WoW: Forever / 12.0 Secret-Value Safe:** Uses native `StatusBar` pass-through for health, `UnitCastingDuration` / `UnitChannelDuration` with `SetTimerDuration` for cast bars, `SetAlphaFromBoolean` for secret booleans, and safe fallbacks when detailed threat percentages are restricted in instances.
- **Display-Only HUD:** Mouse-transparent while locked so it never blocks clicks or camera movement in combat.

## Installation

Copy the `ThreatList` folder into your WoW: Forever AddOns directory:

```text
<WoW Install>/_forever_/Interface/AddOns/ThreatList/
```

## Slash Commands

| Command | Description |
| --- | --- |
| `/tl test` | Toggle preview mode showing all 5 threat icons, health bars, target highlight, and cast bars |
| `/tl unlock` | Unlock the frame and drag the header to reposition |
| `/tl lock` | Lock the frame (mouse-transparent) |
| `/tl scale <0.5-2.0>` | Scale the HUD size |
| `/tl max <1-20>` | Set maximum visible enemy rows (default: 10) |
| `/tl ooc` | Toggle showing the `ENEMIES` header out of combat |
| `/tl npicon <left\|right\|top\|bottom\|off>` | Set nameplate threat icon position (default: `left`) |
| `/tl npiconsize <10-36>` | Set nameplate threat icon size in pixels (default: `18`) |
| `/tl npglow <auto\|dps\|tank\|all\|off>` | Set nameplate threat glow mode (default: `auto`) |
| `/tl reset` | Reset position and settings to defaults |
