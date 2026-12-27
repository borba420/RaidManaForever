# Raid Mana Forever

The separate [Blacklisted: Forever](https://github.com/borba420/BlacklistForever) addon provides personal blacklist reasons, current/previous group selection, separate chat transcripts, and manual group warnings. Install its `BlacklistForever` folder separately.

![Raid Mana Forever logo](RaidManaForever.png)

Raid Mana Forever is a lightweight party/raid mana overview for World of Warcraft: Forever. This beta port is based on RaidManaTBC v1.0.12 and targets interface `16001`. The last documented client build check was `1.60.1.70205`; the mocked regression suite covers the `0.1.0-beta.9` display changes, with live multi-client timing and full-raid performance still requiring verification.

## Forever compatibility

Forever uses the modern addon API and its secret-value restrictions. Raid Mana Forever therefore has two display modes automatically:

- When mana is readable, it preserves weighted/mean averages, low/high sorting, threshold colors, fast-drop markers, and healer alerts. Readiness averages include only living, connected mana users in the selected view. Visible dead and offline members show `DEAD` and `OFFLINE`; an empty view says no mana users or no healers were detected.
- If raw mana totals are secret but a numeric percentage is explicitly readable, that percentage can still drive ordering, healer thresholds, and manual drafts. Weighted averages remain unavailable without readable totals.
- The default order is **Healers → DPS → Tanks → Unassigned**, then class and full name alphabetically within each role. This order works with secret mana too. Optional lowest/highest mana sorting falls back to role/class/name while percentages are secret, then resumes when readable. No hidden percentage is compared or reconstructed.

The addon uses `C_Spell`, `C_UnitAuras`, `C_ChatInfo`, full first-name/surname identities, chunked override synchronization, and Forever's six-minute Innervate cooldown. Druids below Innervate's learned level are not marked ready or suggested as casters. An unobserved cooldown is unknown rather than assumed ready. Observed cooldowns use wall-clock expiry so a machine restart cannot extend a saved uptime-based timer; unsafe legacy timer values become unknown. Cooldown markers refresh when their deadline expires.

## Install the beta

1. Copy the `RaidManaForever` folder into `_classic_beta_/Interface/AddOns/`.
2. Start World of Warcraft: Forever and enable **Raid Mana Forever** in the AddOns list.
3. Enable Lua error display while testing: `/console scriptErrors 1`.
4. Right-click the Raid Mana Forever minimap button, use the AddOn Compartment, or enter `/raidmana options`.

The core frame and minimap button have no external dependency. When LibDataBroker and LibDBIcon are already available, the addon integrates with them; otherwise it creates its own draggable minimap button.

Settings are grouped into Display, Healer Alerts, Roles, and Minimap. The alert-status readout explains why messages are waiting or blocked, and the main window also shows a compact status. Enable group announcements in Healer Alerts, choose Leader only or Auto single sender, and use Send test to check group chat. The test uses a sample message; it does not test secret mana thresholds. Existing saved settings are preserved, including alerts being switched off.

Automatic healer announcements require readable mana and client permission to send chat. During Forever restrictions, percentages can remain visible while automatic LOW/CRITICAL messages are unavailable.

In Display, turn **Show mana header** off to hide the mana summary while keeping the player list and alert status visible. Empty-state explanations still appear. The setting defaults to On and is saved between sessions.

While the mana window is visible, percentages, averages, and sorting refresh every 0.2 seconds even when the client omits power-change events. This includes spending down to zero, regeneration, and restricted percentages passed directly to the display. Secret percentages cannot drive mana-based sorting or threshold alerts; role/class/name sorting remains active.

On clients supporting power color curves, secret percentages now change color through the client's own curve evaluation: red below 10%, orange below 25%, yellow below 70%, and green from 70%. The addon passes the resulting color straight to the percentage text without reading its components or using it to reorder rows. Older builds retain blue text if the color API is unavailable. This helps identify low mana during restrictions; it does not restore percentage sorting.

Visible group chat and hidden addon synchronization have separate checks. A restricted addon-communication policy does not by itself disable party/raid/instance announcements or the Send test button. Actual chat lockdown still pauses sending, and client rejections are caught. When hidden synchronization is restricted, Auto keeps its last agreed announcer while the connected roster and leader are unchanged. If discovery has not completed or the roster changes, Auto waits for synchronization instead of assuming the leader runs the addon. The main/settings status explains this; manual drafts and Send test remain available.

Use `/raidmana message` to prepare a group message manually. It opens ordinary chat with `/p`, `/raid`, or `/i` chosen for your current group; review the text and press Enter to send it yourself. When mana is secret, the draft uses a generic mana-check request and never invents percentages. Preparing the draft does not send a message and does not require you to be the automatic announcer.

LOW alerts begin below 25% and reset after recovery to 30%; CRITICAL alerts begin below 10% and reset after recovery to 15%. Pending warnings for one healer coalesce so a rapid drop replaces LOW with CRITICAL. Messages remain spaced and are rechecked before delivery.

## Healer roles and Auto announcer

These are separate decisions:

- **Healer detection** uses a valid assigned `HEALER` group role, unless the leader has explicitly overridden it. Priests, druids, paladins, and shamans are never assumed to be healers just because of their class. Missing, restricted, or unavailable group roles remain `AUTO:UNASSIGNED` and cannot trigger healer alerts. Use **Assign roles** when a manually formed group has no roles supplied by the client.
- **Manual role assignments** take priority over the game's role and are labelled `MANUAL:HEALER`, `MANUAL:TANK`, or `MANUAL:DAMAGER`. Hover a role row to see its source. Clear an old override to return to the assigned group role, especially if someone changes jobs between groups.
- **Auto single sender** chooses one connected addon user to announce about the detected healers. The announcer does not need to be a healer. A discovered addon-running leader is preferred; otherwise, the alphabetically first connected addon user by full name is selected. It waits three seconds for peer discovery after connected-roster/leader changes and when chat restrictions end. During synchronization restrictions it retains the last agreed sender only while the connected roster and leader stay unchanged; otherwise it waits for discovery. Disconnected peers are excluded immediately, and outsiders cannot trigger role synchronization.

Healer eligibility is checked again immediately before an automatic message is sent. A role change to tank, DPS, or unassigned cancels a queued healer warning. All participating addon clients should use the same version; live multi-client timing and client restrictions still require testing.

Manual show/hide is remembered independently of Hide when solo. Reopening the window refreshes it immediately. Adjust the mana-window scale and width in settings or with the commands below. Hover a row for the full character name. Escape closes settings and role assignments. Followers can inspect shared roles; only the leader can edit them, and an open role list refreshes when assignments arrive remotely.

On the first upgrade to beta.4, automatic-visibility users start with the window enabled, since older versions saved solo auto-hiding as the same flag as manual hiding. It will still hide while solo. After this one-time migration, explicit show/hide choices persist. Existing explicit hides with automatic visibility disabled are preserved. Full-name hover tooltips on the main window are available while unlocked; locking keeps its rows click-through.

## Commands

Run `/raidmana` for the complete in-game command list. Common commands:

- `/raidmana show|hide`
- `/raidmana view all|healers`
- `/raidmana mode weighted|mean`
- `/raidmana sort roles|low|high`
- `/raidmana alerts on|off`
- `/raidmana message`
- `/raidmana scale <0.7-1.5>`
- `/raidmana width <260-600>`
- `/raidmana set <full-name> healer|tank|dps`
- `/raidmana options`

## Development checks

CurseForge project ID: **1839975**. GitHub release tags build a Forever package and upload it to CurseForge when the `CF_API_KEY` Actions secret is set in the `borba420/RaidManaForever` repository. Repository secrets are separate from the Blacklisted: Forever repository. Never commit upload tokens to source files.

The smoke test runs the addon against a mocked Forever API, including surname collisions, restricted values, alert thresholds, queue coalescing, visibility/status refreshes, Innervate state, group chat drafts, role synchronization, and 255-byte addon-message limits:

```powershell
npx --yes luaparse RaidManaForever.lua > $null
npx --yes luaparse tests/smoke.lua > $null
npx --yes --package fengari-node-cli fengari tests/smoke.lua
```

Check for the final `RaidManaForever smoke tests passed` line. Fengari can print a Lua script error while returning exit code zero; CI and release workflows therefore require that explicit success line. Tag-triggered release builds also require the tag version to match the TOC. Packages exclude tests, tools, preview/artwork source directories, and the separate Blacklist addon folder.

See [BETA_TESTING.md](BETA_TESTING.md) for the in-client verification matrix.
