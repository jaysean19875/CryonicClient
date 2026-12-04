# Public configs

This list is curated in the public repository. The client does not upload player settings.

1. In MeowClient, open Profiles > settings > Export JSON and copy the JSON.
2. Save it under this folder, for example `bedwars/balanced.json`.
3. Add an entry to `index.json`:

```json
{
  "version": 1,
  "configs": [
    {
      "id": "bedwars-balanced",
      "name": "Balanced",
      "author": "Mascot",
      "description": "Describe the modules and settings included.",
      "placeId": "6872274481",
      "file": "bedwars/balanced.json"
    }
  ]
}
```

Use the `placeId` from the exported JSON (lobby and matches are separate). The example entry is documentation; the initial list is empty until you publish your presets.

Run `python tools/prepare-public-release.py` in the development project, then commit and push the prepared `output/Meow-public` folder. The folder includes this catalog and its config JSON files. Do not put passwords, tokens or private details into public presets.

Users install configs as new local profiles. Existing names receive a numbered suffix. Raw native profile JSON can be pasted in the Import JSON tab; exported MeowClient JSON additionally checks the game/mode.
