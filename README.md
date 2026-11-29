# ThreatList

A lightweight, display-only World of Warcraft: Forever (`Interface: 16001`) threat HUD modeled after **Final Fantasy XIV's Enemy List**.

## Features

- **FFXIV-Style Vertical Enemy List:** Lists active combat enemies with their name and a compact health bar directly underneath.
- **Right-Side Cast Bars:** Displays an enemy's active cast or channel bar to the right of their name with the spell name overlaid. Uninterruptible casts are visually distinguished.
- **6-Tier Threat Icons:** Displays your threat standing to the left of each enemy's name:
  - **Green Circle:** 0% – 50% of tank threat
  - **Yellow Triangle (Up):** 50% – 80% of tank threat
  - **Orange Triangle (Down):** 80% – 99% of tank threat
  - **Red Square:** 100% – 200% (or while tanking: up to 200% lead over #2 threat)
  - **Red Star:** >200% – 500% (or while tanking: >200% – 500% lead over #2 threat)
  - **Double Red Star (10-point starburst):** >500% (or while tanking: >500% lead over #2 threat)
- **Nameplate Threat Icons & Class/Form Auto-Detected Glow:** Optionally places the same threat icon next to each enemy's nameplate (`left`, `right`, `top`, `bottom`, or `off`) and adds a color-coded glow behind enemy health bars:
  - **Auto-detect (default, toggleable in Settings):** Automatically switches between `tank` and `dps` glow modes based on your class and active form/stance/tank buff (e.g., Druid Bear Form vs Cat Form, Warrior Defensive vs Battle/Berserker Stance, Paladin Righteous Fury, Warlock Metamorphosis, Shaman Way of Earth, Rogue Just a Flesh Wound, DK Blood Presence), falling back to group/spec role.
  - **Manual modes (`dps`, `tank`, `all`, `off`):** Disable auto-detect in Settings (`/tl options`) or via `/tl npauto` to choose manually.
  - **Party/Raid-Only Toggles:** Independently restrict nameplate icons and/or glow to only display while in a party or raid (`/tl npiconparty`, `/tl npglowparty`, `/tl npparty`).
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
| `/tl options` | Open the standalone ThreatList settings window |
| `/tl status` | Print current nameplate settings and live auto-detected role |
| `/tl test` | Toggle preview mode showing all 5 threat icons, health bars, target highlight, and cast bars |
| `/tl unlock` | Unlock the frame and drag the header to reposition |
| `/tl lock` | Lock the frame (mouse-transparent) |
| `/tl scale <0.5-2.0>` | Scale the HUD size |
| `/tl max <1-20>` | Set maximum visible enemy rows (default: 10) |
| `/tl ooc` | Toggle showing the `ENEMIES` header out of combat |
| `/tl npicon <left\|right\|top\|bottom\|off>` | Set nameplate threat icon position (default: `left`) |
| `/tl npiconsize <10-36>` | Set nameplate threat icon size in pixels (default: `18`) |
| `/tl npiconparty` / `/tl npglowparty` / `/tl npparty` | Toggle showing nameplate icons and/or glow only while in a party or raid |
| `/tl npauto` | Toggle class/form auto-detection for nameplate glow mode |
| `/tl npglow <auto\|dps\|tank\|all\|on\|off>` | Configure nameplate threat glow mode |
| `/tl reset` | Reset position and settings to defaults |
