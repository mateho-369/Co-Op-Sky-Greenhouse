# Co-Op Sky Greenhouse

A stress-free cooperative farming tycoon for Roblox: up to friends share a
floating sky island, plant glowing crops, water them together, harvest
mutated fruits, and deliver crates across a rainbow bridge to the Cloud
Market for team-combo multiplied payouts. Built as the implementation of the
**Master Production & Launch Blueprint** — all five master prompts plus the
supporting systems they reference.

- **Genre:** Stress-free co-op tycoon / farming simulator (all ages)
- **Avatar:** R15 only (set in Studio experience settings)
- **Engine:** Roblox Studio + Luau (`--!strict`), synced with Rojo

## Repository layout

```
default.project.json              Rojo project mapping (sync to Studio)
package.json                      Dev tooling only (Luau syntax check)
scripts/check-luau.js             Syntax-checks every .luau file under src/
src/
├── ReplicatedStorage/
│   ├── Config/
│   │   └── GameConfig.luau              All tunables: 8 crops, combo, plots,
│   │                                   pastel world, shop, weather, economy, tools
│   └── Modules/
│       ├── ClientRemotes.luau           Client-side remote accessor
│       ├── ClientAudio.luau             SFX helper (no-ops until SoundIds set)
│       └── FloatingPopup.luau           Tweened "+Coins!" style world popups
└── ServerScriptService/
    ├── RemoteManager.luau               Creates ReplicatedStorage.Remotes (idempotent)
    ├── DataManager.luau                 DataStore saves: Coins, Gems, TotalHarvests,
    │                                   Rebirths, ToolLevel, UnlockedSeeds, +60s autosave
    ├── TeamSessionManager.luau          Shared island session + Teamwork combo (x1.5→x3.0)
    ├── WeatherManager.luau              Sunny Boost / Bubble Rain / Starfall every 10 min
    ├── FarmManager.server.luau          Planting, watering, growth, harvest, tool upgrades
    ├── SeedShopManager.server.luau      180s restock timer + one-tap seed purchases
    ├── DeliveryCartManager.server.luau  Spring cart, crate loading, Cloud Market cashout
    └── MonetizationManager.server.luau  Game Passes + Dev Products, dynamic pricing
└── StarterPlayer/
    └── StarterPlayerScripts/
        ├── FarmVisuals.client.luau      TweenService growth, progress rings, SFX, popups
        └── MainHUD.client.luau          Procedural kid-friendly UI (mobile + PC)
```

### Blueprint prompt mapping

| Blueprint prompt | Files |
| --- | --- |
| 1 — Folder architecture & team data system | `GameConfig.luau`, `RemoteManager.luau`, `DataManager.luau`, `TeamSessionManager.luau` |
| 2 — Planting, watering, growth & harvesting | `FarmManager.luau`, `FarmVisuals.client.luau` |
| 3 — Seed shop restock & delivery cart | `SeedShopManager.luau`, `DeliveryCartManager.luau` |
| 4 — Clean kid-friendly UI | `MainHUD.client.luau` (+ `ClientAudio`, `FloatingPopup`, `ClientRemotes`) |
| 5 — 2026 monetization & policy compliance | `MonetizationManager.luau` |

## Development

```bash
npm install   # installs luau-parser (dev only)
npm run check # syntax-checks every .luau file under src/
```

Keep the check green after every change — it catches syntax errors before
they reach Studio.

## Loading into Roblox Studio

The game runs on a fresh **Baseplate** — all geometry (island, plots, cart,
bridge, market) is created automatically by the server scripts on first run.

### Option A — Rojo (recommended)

1. Install Rojo: `npm install -g rojo` (or use the VS Code Rojo extension).
2. Run `rojo serve` in the project root, then open the project in Studio via
   the Rojo VS Code extension (or connect Studio to the running server).
3. Rojo infers each instance's type from the **filename suffix**, so the
   project file maps files without explicit `$className`:
   - `*.server.luau` → **Script** (`FarmManager`, `SeedShopManager`,
     `DeliveryCartManager`, `MonetizationManager`)
   - `*.client.luau` → **LocalScript** (`FarmVisuals`, `MainHUD`)
   - plain `*.luau` → **ModuleScript** (`GameConfig`, `RemoteManager`,
     `DataManager`, `TeamSessionManager`, `WeatherManager`, `ClientRemotes`,
     `ClientAudio`, `FloatingPopup`)

### Option B — Manual paste

Create the folder tree in Studio and paste each file with the **instance type**
from the table above. When pasting manually, the instance name in Studio is the
file name **without** the `.server` / `.client` suffix (e.g. paste
`FarmManager.server.luau` as a Script named `FarmManager`). Script load order
does not matter — every server module calls `RemoteManager.Init()`
(idempotent) and uses `WaitForChild`, so the remotes are guaranteed to exist
before any handler binds.

## Configuration checklist

Open `src/ReplicatedStorage/Config/GameConfig.luau` and `ClientAudio.luau`:

1. **Monetization IDs** — set `productId` for each pass and dev product in
   `GameConfig.Monetization`, and `privateServerPassId` if you sell a paid
   private-island pass (0 = politely guides players to Roblox's built-in
   private server UI, which is the Roblox Plus earning path).
2. **Audio** — replace the `rbxassetid://0` placeholders in
   `ClientAudio.luau` with real SoundIds. Until then, SFX silently no-op.
3. **Geometry and style** — island, six shared plots, service stands, cart,
   juicer, bridge, palette, and lighting values live in `GameConfig`.
4. **Studio settings** — set `Lighting.Technology` to `ShadowMap` and Avatar
   Type to `R15` in Studio before publishing. The runtime scripts leave these
   protected experience settings untouched; verify them directly in Studio.
5. **Balance** — crop costs, grow times, sell values, combo tiers, weather
   durations, and tool costs are all centralized in `GameConfig`.

## Gameplay systems

- **First 30 seconds:** every new player spawns with 50 Coins and 1 free
  Sunberry Seed, with an onboarding beam pointing at the nearest empty plot
  until their first harvest.
- **Farming loop:** buy seeds → plant → continuous growth (10–90s) → water
  (halves remaining growth, higher watering-can tiers splash neighboring
  plots) → harvest (Golden 3x / Galaxy 5x mutations during Starfall).
- **Teamwork combo:** watering/harvesting/loading together within 10 seconds
  stacks the combo bar from x1.5 to x3.0; it decays back to 1.0 when idle.
- **Delivery:** harvested crops drop recoverable pickups. Convert raw fruit
  crates into Sky Jam or Star Cakes at the Sky Juicer for 2.5x delivery value,
  load up to six crates, and drive across the rainbow bridge to the Cloud
  Market. Spilled crates remain recoverable; payouts include delivery and
  team-combo multipliers and are shared across the team.
- **Progression:** Copper → Gold → Rainbow tool tiers (coin purchases),
  Extra Plot Slots, and "Sky Ascension" rebirth at 1,000,000 Coins for a
  permanent +25% coin multiplier per rebirth.
- **Weather (every 10 min):** Sunny Boost (2x growth), Bubble Rain
  (auto-waters all plants), Starfall (mutates mature crops). Dev products
  can trigger Rainbow Rain (3x growth) and Starfall on demand.

## Monetization & policy notes (2026)

- Prices are resolved at runtime via `MarketplaceService:GetProductInfoAsync`
  — never hardcoded — so Roblox Plus 10–20% subscriber discounts display
  accurately.
- **No paid random items.** No loot boxes, mystery eggs, or paid gacha. Eggs
  and pets are earned through gameplay milestones, keeping the experience
  unlocked for all ages and avoiding `PaidRandomItems` regional restrictions.
- Set Studio Avatar Settings to **R15 only** before publishing. Avatar type is
  an experience setting, not a Rojo `StarterPlayer` property; R15 selection
  does not itself guarantee eligibility for any platform program or payout.
- The side menu's **Private Island** button either prompts a configured
  private-server pass or politely guides players to Roblox's private server
  UI — the path that earns up to 100 R$/subscriber for 60+ minute sessions
  from Roblox Plus subscribers.
- Content stays focused on active co-op tasks (farming, baking, delivery) —
  never "hangout/vibe" framing — to avoid 16+ social-hangout age gating.

## Playtest checklist

1. `Test > Clients and Servers > 2 Players` in Studio.
2. Verify: plant → water → progress ring fills → harvest → collect a fruit
   crate → convert it at the Sky Juicer → load cart → drive to market →
   team payout toast + fireworks.
3. Check the **Output** window for zero red errors, and confirm data survives
   a server restart (60s autosave + leave-time save).

DataStore persistence requires a published experience and **Game Settings >
Security > Enable Studio Access to API Services** for Studio tests. Without
DataStore access, the game logs a `[CoOp] DataManager` warning and uses
session-only player data.
