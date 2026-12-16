# Cryonic

Roblox Bedwars client. Maintained by [jaysean19875](https://github.com/jaysean19875).

> **Cryonic is jaysean19875's own personal client, not a fork of anyone else's
> client.** It is developed and maintained independently and is not affiliated
> with, endorsed by, or claiming to be any other project.
>
> It is fair to say where the starting point came from: the project began from
> the open-source client lineage published by others and has since been
> restructured, renamed and carried in its own direction — its own workspace
> identity (CryonicClient), its own branding and intro art, its own modules
> (Nuker, StunDisabler, StutterWatch) and a long list of fixes to Killaura, the
> aimbot solver, the ESP renderers and the profile system.
>
> Everything shipped from this repository is maintained here. Game data that
> the client reads at runtime (item and animation metadata, sounds) comes from
> the game itself, not from another client.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/jaysean19875/CryonicClient/main/loadstring.lua", true))({
    Closet = true -- Set true to hide Cryonic notifications, logs, loading screen and update prompts.
})
```

## Features

### Killaura
- **No deadline drift.** The attack scheduler advanced its own timer every frame, pushing the deadline past reachable and freezing the module mid-fight. It now tracks the clock correctly.
- **No per-hit frame cost.** The cooldown path no longer yields and then re-tests the deadline, which used to add a full frame to every hit.
- **No target starvation.** The shared deadline exits the loop instead of re-evaluating per target.
- **No client-side throttle.** The hit schedule is what you set it to; the packet cap is a flood guard only.
- **No duplicate hits.** Re-sends are off by default and require both a missing server echo and unchanged target health.
- **Hit through walls.** Toggle in the Targets row controls whether targets behind cover are skipped.
- **Full range.** Reach is no longer clamped short of the configured attack range.

### Nuker
- Range 30-350 studs, break rate 0.1s-3s.
- Each bed fires on its own cooldown, so multiple beds at once are not serialised behind one timer.
- Breaks resolve a real breakable cell inside the block and validate it before sending, instead of targeting the part origin and silently doing nothing.
- No path search per break.
- Toggles for Auto tool, Animations, Custom healthbar and Break path.

### AutoHannah
- Execute arms only within a 5-18 stud window.

### Client
- **Stale cache fixed.** The local file index is invalidated when the manifest revision changes, so updated modules actually reach the client.
- **AutoMatchDodge is opt-in per session.** It cannot re-enable itself from saved state.
- **No busy-waits.** The attack loop yields properly and the AutoWin pathfinder is time-sliced so no frame absorbs thousands of engine queries.
- **Profile persistence.** The active profile is pinned, a backup copy is written on every save and restored if the live file is damaged, and a fresh install is seeded with the saved module set.
- **Profiler toggle.** Records per-call frame cost so stutter can be measured rather than guessed.

## Configuration

Override the content source if you host your own build:

```lua
shared.CryonicSourceUrl = 'https://example.com/release/'
```
