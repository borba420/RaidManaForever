# Raid Mana Forever

![Raid Mana Forever logo](RaidManaForever.png)

Raid Mana Forever is a lightweight party/raid mana overview for World of Warcraft: Forever. This beta port is based on RaidManaTBC v1.0.12 and targets the current Forever beta client (`1.60.1.69977`, interface `16001`).

## Forever compatibility

Forever uses the modern addon API and its secret-value restrictions. Raid Mana Forever therefore has two display modes automatically:

- When mana is readable, it preserves weighted/mean averages, low/high sorting, threshold colors, fast-drop markers, and healer alerts.
- When Blizzard restricts mana analysis, it keeps roster order and sends each percentage directly to a protected UI text region. Averages, sorting, thresholds, drop detection, and automatic alerts pause until readable data returns.

The addon uses `C_Spell`, `C_UnitAuras`, `C_ChatInfo`, full first-name/surname identities, chunked override synchronization, and Forever's six-minute Innervate cooldown. Druids below Innervate's learned level are not marked ready or suggested as casters.

## Install the beta

1. Copy the `RaidManaForever` folder into `_classic_beta_/Interface/AddOns/`.
2. Start World of Warcraft: Forever and enable **Raid Mana Forever** in the AddOns list.
3. Enable Lua error display while testing: `/console scriptErrors 1`.
4. Use `/raidmana options` or `/rmana options` in game.

The core frame has no external dependency. The minimap button activates only when LibStub, LibDataBroker-1.1, and LibDBIcon-1.0 are available from another installed addon.

## Commands

Run `/raidmana` for the complete in-game command list. Common commands:

- `/raidmana show|hide`
- `/raidmana view all|healers`
- `/raidmana mode weighted|mean`
- `/raidmana sort low|high`
- `/raidmana alerts on|off`
- `/raidmana set <full-name> healer|tank|dps`
- `/raidmana options`

## Development checks

The smoke test runs the addon against a mocked Forever API, including surname collisions, low-level Innervate eligibility, 255-byte addon-message limits, and secret mana values:

```powershell
npx --yes luaparse RaidManaForever.lua > $null
npx --yes --package fengari-node-cli fengari tests/smoke.lua
```

See [BETA_TESTING.md](BETA_TESTING.md) for the in-client verification matrix.
