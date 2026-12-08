# Cryonic

Fork of MeowClient with fixes applied. Maintained by [jaysean19875](https://github.com/jaysean19875).

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/jaysean19875/CryonicClient/main/loadstring.lua", true))({
    Closet = true -- Set true to hide Cryonic notifications, logs, loading screen and update prompts.
})
```

## Changes in this fork

### Killaura
- **`NextHit` deadline drift fixed.** The attack scheduler accumulated `Spacing` every frame while the clock advanced one frame's worth, pushing `NextHit` seconds into the future and making `Deadline` unreachable. The module would freeze mid-fight with a target in range.
- **Per-hit frame cost removed.** The deadline block slept the exact remainder and then re-tested the deadline, costing a full extra frame on every hit.
- **Cooldown no longer starves targets.** The shared deadline is checked with `break`, not `continue`, so a not-ready deadline does not re-evaluate for every remaining target.
- **No client-side throttle.** `Spacing` has no artificial floor; `SendRoom` is a flood guard only, well above the configured rate.
- **Ghost hits removed.** Resend-missed-hits defaults off and, when enabled, requires both a missing server echo and an unchanged target health before re-sending.
- **Range reachable.** `ServerReach` raised so the 30-stud attack range actually applies instead of clamping near 18.

### Nuker
- Range 30-350 studs, break rate 0.1s-3s.
- Breaks target a real breakable cell resolved from the block handler and validated with `getPlacedBlock`. The part origin alone does not land on a placed block cell, which made breaks silently do nothing.
- `prefs.Direct` skips a full Dijkstra path search per block per tick.
- Toggles for Auto tool, Animations, Custom healthbar and Break path.

### Client
- **Stale local cache fixed.** The index was trusted without re-checking, and never invalidated on a manifest revision change, so updated modules kept being read from an old local copy.
- **AutoMatchDodge is opt-in per session.** It could re-enable itself from saved state on every inject.
- **No busy-waits.** The Killaura CPU spin was replaced with a real yield; the AutoWin pathfinder is time-sliced so no frame absorbs thousands of engine queries.
- **Fork integrity.** Loader defaults point at this repository so upstream code cannot be served silently.

## Upstream

Original project: [Mascot/Meow](https://codeberg.org/Mascot/Meow) on Codeberg. The `origin` remote tracks upstream for reference; `fork` is the push target for this repository.
