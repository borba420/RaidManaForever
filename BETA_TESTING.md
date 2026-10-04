# Forever beta test checklist

Record the exact client build with `/dump GetBuildInfo()` before each pass. This port was verified against `1.60.1.70205` / interface `16001`; beta API behavior can change between builds.

## P0 smoke pass

- Fresh install with **Load out of date AddOns** disabled.
- Enable `/console scriptErrors 1`, reload, and confirm zero Lua or taint errors.
- Confirm the AddOns list, options title, chat prefix, and SavedVariables all say **Raid Mana Forever**.
- Test solo → party → raid → leave group; auto-group visibility must follow the roster.
- Include a mana user and a Warrior or Rogue; only mana users should appear.
- Include two players with the same first name and different surnames; rows, overrides, alerts, and synchronization must remain distinct.
- Enter ordinary combat and a dungeon encounter. Percentages should remain visible; the header should switch to `analysis restricted` whenever Blizzard makes group mana secret. No arithmetic/secret-value error is acceptable.
- Confirm full restricted mana shows `100.0%` and half mana shows `50.0%`, never `1.0%` or `0.5%`.
- Confirm the native minimap button appears without any library addons; left-click toggles the frame, right-click opens options, and dragging persists.
- Confirm the AddOn Compartment entry opens the same options panel.
- Open each of the four settings sections; confirm labels, controls, help text, and status do not overlap.
- Enable Group announcements, check the Alert status readout, and click Send test in a party/raid. Test while alerts are off, while not the leader, while chat is locked, and while healer mana is secret; each should show its reason.
- Hold a healer below 25% while changing the group leader or ending chat lockdown. An unsent alert must recover without requiring another mana dip, and readable healer alerts must work independently of display filtering.
- Enter combat with party/raid members and confirm no `GetBuffDataByIndex` aura-taint errors are produced when addon restrictions activate.

## Readable-data behavior

- Compare displayed percentages with Blizzard unit frames.
- Cross 70%, 40%, 25%, 20%, and 10% thresholds.
- Verify weighted/mean averages and low/high sorting.
- Cause an 8%+ mana drop; the drop marker should clear after about three seconds.
- Kill, resurrect, disconnect, and reconnect a mana user.
- Confirm dead players show `DEAD`, sort last, and never trigger alerts.
- Confirm LOW/CRITICAL alerts fire once per crossing and respect hysteresis/cooldown.

## Roles and synchronization

- Set/remove/clear roles from the UI and slash commands as leader.
- Confirm a non-leader cannot change shared overrides.
- Join with a second addon client and verify one alert sender is elected.
- Fill a large raid with long full names and verify the late joiner receives every override; no addon message may exceed 255 bytes.
- Repeat after chat/addon restrictions end to verify synchronization recovers on the next roster update or peer ping.

## Druid coverage

- At beta level 20/30, confirm no druid is marked Innervate-ready and no alert suggests Innervate.
- Test Bear, Aquatic, Cat, and Travel Form visibility as they become available.
- Innervate casts, its active aura, Moonkin/Dire Bear handling, and the real six-minute cooldown require level 40 and cannot be fully verified in the current level-20/30 phases.

## Persistence and packaging

- Verify settings after `/reload`, normal logout/login, and a full cold restart.
- Test the packaged zip with no other addons installed; only the optional minimap button may be absent.
- Recheck the interface number before every beta release and before launch.
