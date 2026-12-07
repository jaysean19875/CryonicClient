# MeowClient

Fork of MeowClient with fixes applied. Maintained by [jaysean19875](https://github.com/jaysean19875).

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/jaysean19875/Meow/main/loadstring.lua", true))({
    Closet = true -- Set true to hide Meow notifications, logs, loading screen and update prompts.
})
```

## Changes in this fork

- **Killaura: `NextHit` deadline drift fixed.** The attack scheduler accumulated `Spacing` every frame while the clock advanced only one frame's worth, pushing `NextHit` seconds into the future. `Deadline = max(NextHit, ...)` then became unreachable and the module stopped firing mid-combat with a target in range. It now advances monotonically from the later of `now + Spacing` or the previous scheduled time, so hits land on a proper cadence across all four hitreg modes (`Legit`, `High`, `Extra High`, `Max`).
- **Loader repointed to this repository.** `loadstring.lua` previously fetched `release/` from upstream Codeberg, which silently served the original unpatched bundle. It now sources from this fork.

## Upstream

Original project: [Mascot/Meow](https://codeberg.org/Mascot/Meow) on Codeberg. The `origin` remote tracks upstream for reference; `fork` is the push target for this repository.
