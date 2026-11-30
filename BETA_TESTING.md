# Forever beta test checklist

Record the exact client build with `/dump GetBuildInfo()` before each pass. The last documented client check was `1.60.1.70205` / interface `16001`; beta API behavior can change between builds. Beta.4's code and mocked checks still require this live-client pass.

## P0 smoke pass

- Fresh install with **Load out of date AddOns** disabled.
- Enable `/console scriptErrors 1`, reload, and confirm zero Lua or taint errors.
- Confirm the AddOns list, options title, chat prefix, and SavedVariables all say **Raid Mana Forever**.
- Test solo → party → raid → leave group; Hide when solo must suppress the window without changing your manual visibility preference. Hide it manually while grouped, change the roster, and confirm it stays hidden. Show it again and confirm current percentages appear immediately.
- Include a mana user and a Warrior or Rogue; only mana users should appear.
- Include two players with the same first name and different surnames; rows, overrides, alerts, and synchronization must remain distinct.
- Enter ordinary combat and a dungeon encounter. If percentages are secret, confirm the header says `roles/classes (secret)` and the Player order control shows `Role / Class / A-Z`. Verify healers, DPS, tanks, then unassigned, with classes and full names alphabetical within each role. If only raw totals are secret but percentages are readable, optional mana ordering should still work and the header says `totals restricted`. No arithmetic/secret-value error is acceptable.
- With raw data readable, choose both Lowest first and Highest first and verify actual row order. Repeat when only percentages are readable, then confirm a paused preference resumes after restrictions end.
- On a realm that restricts addon synchronization, test visible group announcements separately: Send test must still attempt visible chat and hidden sync stays blocked. Auto should retain its previously agreed sender for an unchanged connected roster/leader, or wait for discovery if no valid agreement exists. Confirm a non-addon leader never becomes the assumed sender and actual chat lockdown still pauses sending.
- Confirm full restricted mana shows `100.0%` and half mana shows `50.0%`, never `1.0%` or `0.5%`.
- With secret percentages, spend/regenerate across 10%, 25%, and 70%. On color-curve-capable builds the percentage should change red/orange/yellow/green while role/class/name ordering remains active. Confirm no secret-value errors; an unsupported color API should retain readable blue percentage text.
- Confirm the native minimap button appears without any library addons; left-click toggles the frame, right-click opens options, and dragging persists.
- Confirm the AddOn Compartment entry opens the same options panel.
- Open each of the four settings sections; confirm labels, controls, help text, and status do not overlap.
- Try scale `0.7`, `1.0`, and `1.5`, and widths `260`, `300`, and `600` through settings and slash commands. Check both readability presets, full-name hover text, and value-column alignment. Escape should close settings and role assignments.
- Enable Group announcements, check the Alert status readout, and click Send test in a party/raid. Test while alerts are off, while not the leader, while chat is locked, and while healer mana is secret; each should show its reason.
- Hold a healer below 25% while changing the group leader or ending chat lockdown. An unsent alert must recover without requiring another mana dip, and readable healer alerts must work independently of display filtering.
- Enter combat with party/raid members and confirm no `GetBuffDataByIndex` aura-taint errors are produced when addon restrictions activate.
- Use `/raidmana message` in party, raid, and an instance-category group. Confirm the correct chat channel is selected, nothing is sent before Enter, and restricted mana produces only a generic request. Check the main-window status agrees with the detailed settings readout.

## Readable-data behavior

- Compare displayed percentages with Blizzard unit frames.
- Spend mana below 10%, down to zero, then regenerate with the window visible. Repeat in combat and under restrictions; values must keep moving without reopening the window. Verify readable sorting and averages follow recovery. Check a full raid for frame-time impact from the 0.2-second visible refresh.
- Cross 70%, 40%, 25%, 20%, and 10% thresholds.
- Verify weighted/mean averages and low/high sorting.
- Cause an 8%+ mana drop; the drop marker should clear after about three seconds.
- Kill, resurrect, disconnect, and reconnect a mana user.
- Confirm these status changes refresh without needing another mana change. Dead players show `DEAD`; visible offline players show `OFFLINE`. Neither contributes to the readiness average or triggers alerts.
- Confirm LOW/CRITICAL alerts fire once per crossing and respect hysteresis/cooldown.
- Test `9% → 13% → 9%`: no new critical crossing should be recorded before recovery to 15%. Test LOW recovery around 30%. Queue LOW, drop immediately to CRITICAL, and confirm only the current critical warning is sent.
- Select Healers with no eligible healer and All with no mana user; confirm the header explains the empty view instead of showing `0.0%`.

## Roles and synchronization

- Test priests, druids, paladins, and shamans assigned HEALER, TANK, DAMAGER, and NONE. Only HEALER or an explicit manual healer assignment may appear in the healer view and trigger healer warnings.
- Test unreadable/missing roles: show unassigned, never infer healer from class. Confirm the Roles window explains the source and that clearing a manual override restores the game's role.
- Change a queued healer to DPS/tank/unassigned before delivery; verify no stale warning is sent.
- In Auto single sender mode, verify a DPS addon user can announce for a healer. Check the three-second discovery state, leader preference, disconnected-announcer takeover, and discovery again after chat restrictions end.
- With two or more addon clients, test simultaneous login, leader changes, reconnects, and stale peers for duplicate or missed warnings. Mocked tests cannot verify actual network timing.

- Set/remove/clear roles from the UI and slash commands as leader.
- Confirm a non-leader cannot change shared overrides.
- Join with a second addon client and verify one alert sender is elected.
- Fill a large raid with long full names and verify the late joiner receives every override; no addon message may exceed 255 bytes.
- Repeat after chat/addon restrictions end to verify synchronization recovers on the next roster update or peer ping.
- Leave a follower's Roles window open while the leader edits, deletes, and clears assignments. Confirm labels update immediately. Non-leaders' editing controls should be disabled with an explanation.
- Exercise an instance-category group and confirm both shared role messages and healer messages use that group's channel.

## Druid coverage

- At beta level 20/30, confirm no druid is marked Innervate-ready and no alert suggests Innervate.
- Test Bear, Aquatic, Cat, and Travel Form visibility as they become available.
- Innervate casts, its active aura, Moonkin/Dire Bear handling, and the real six-minute cooldown require level 40. Record any beta level cap that prevents this coverage.
- When level 40 testing is available, join midway through another druid's cooldown: unknown must not be presented as known ready. Observe a cast, keep mana unchanged through expiry, and confirm the marker refreshes. Verify saved cooldown expiry after a machine restart; old uptime-based data must not become a long false cooldown.

## Persistence and packaging

- Verify settings after `/reload`, normal logout/login, and a full cold restart.
- Test the packaged zip with no other addons installed; the native minimap button must remain available. Check square minimaps and collector-managed positioning as well as the standard round map.
- Confirm the package contains only Raid Mana Forever runtime files, logo, license, readme, and changelog; it must not include tests, tools, previews, or the separate Blacklist addon.
- Deliberately fail a smoke-test assertion in a temporary branch and confirm CI and Release fail even if Fengari exits zero. A mismatched version tag must fail before packaging; a manual workflow dispatch should not incorrectly enforce a tag check.
- Recheck the interface number before every beta release and before launch.
