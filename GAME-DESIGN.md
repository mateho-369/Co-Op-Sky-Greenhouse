# Co-Op Sky Greenhouse — Complete Game Design & Architecture Document

> **Purpose:** This document is a complete, deep specification of the game
> **Co-Op Sky Greenhouse**. It is written so that an AI coding agent (or any
> developer) can understand the entire game, modify it, redesign the gameplay,
> and rebuild or extend any system — safely, with no errors and no data loss.
> Read this fully before touching any code.

---

## 1. Game Overview & Vision

**Co-Op Sky Greenhouse** is a **co-op, multiplayer, Growtopia-style farming
game** built in **Roblox (Luau, R15)**. Players share a floating sky island
where they plant, water, grow, and harvest crops together, deliver crates for
team payouts, buy and activate their own weather, trade coins with each other,
summon flying pets, and **buy land to expand the shared world**. The game is
monetized via Roblox Game Passes and Dev Products (Robux), and is DevEx-ready.

**Core pillars:**
1. **Shared room-like world** — a Growtopia-style gathering lobby connects to
   the farm island; multiple players live in the same world at once.
2. **Earn money** — harvest crops, deliver crates to the Cloud Market, complete
   team combos for multipliers, rebirth for permanent multipliers.
3. **Buy the weather you want** — visit the in-world **World Store**, buy
   weather tickets, and activate any weather you choose across the world.
4. **Trade with other players** — meet at Trade Posts and swap coins.
5. **Lots of items & things** — 20 crops, 9 weather types, 5 tool tiers,
   5 consumables, 5 flying pets, 6 buyable land regions.
6. **Expand the world** — buy land to add new regions for everyone.

---

## 2. Tech Stack & Project Structure

- **Engine:** Roblox (Luau, R15 avatars).
- **Language:** Luau with `--!strict` type checking on server modules.
- **Sync tool:** Rojo. The `default.project.json` maps local `src/` files into
  the Roblox DataModel. **Rojo syncs from the local folder, NOT GitHub** — the
  user must `git pull` locally before `rojo serve`.
- **Syntax check:** `npm run check` runs `scripts/check-luau.js` (uses
  `luau-parser`) over every `.luau` file. **Every change must pass this.**

### 2.1 File Layout (20 Luau files, ~8,250 lines)

```
default.project.json                          # Rojo project map (DataModel tree)
src/
├── ReplicatedStorage/
│   ├── Config/
│   │   └── GameConfig.luau                   # Central tunables (ALL balance/content)
│   └── Modules/
│       ├── ClientRemotes.luau                # Client-side remote accessor (WaitForChild)
│       ├── ClientAudio.luau                  # Sound playback (SFX + music)
│       └── FloatingPopup.luau                # Floating coin/reward popups
└── ServerScriptService/
    ├── RemoteManager.luau                    # Creates ALL remotes under ReplicatedStorage.Remotes
    ├── DataManager.luau                      # Player persistence (DataStore) + world land data
    ├── TeamSessionManager.luau               # Shared spawn, team combo, online players
    ├── WeatherManager.luau                   # Server-wide + player-activated weather
    ├── FarmManager.server.luau               # Plots, plant/water/harvest, mutations, tools, buffs
    ├── SeedShopManager.server.luau           # Seed stall, stock/restock, buy seeds
    ├── DeliveryCartManager.server.luau       # Cart autopilot, juicer, Cloud Market payout
    ├── MonetizationManager.server.luau       # Game Passes + Dev Products + ProcessReceipt
    ├── WorldManager.server.luau              # Lobby, bridge, World Store, Trade Posts
    ├── WorldStoreManager.server.luau         # Weather Shop (buy/activate) + player roster
    ├── TradeManager.server.luau              # Player-to-player coin trading
    ├── PetManager.server.luau                # Server-owned flying pets (multiplayer)
    └── LandManager.server.luau               # Buyable land expansion (global)
└── StarterPlayer/StarterPlayerScripts/
    ├── FarmVisuals.client.luau               # Crop models, plot rings, plant/harvest effects
    ├── WeatherVisuals.client.luau            # Weather particle effects (rain/stars/sun)
    └── MainHUD.client.luau                   # HUD, modals, shop UI, trade UI, pet/land UI
```

### 2.2 Bootstrap Pattern

Every server module is a **Script** (self-initializing) that ends with:

```lua
local ok, e = pcall(SomeManager.Init)
if not ok then warn("[CoOp] SomeManager.Init threw: " .. tostring(e)) end
return SomeManager
```

Each `Init()` calls `RemoteManager.Init()` first (idempotent), so **script load
order does not matter**. Modules are required via
`script.Parent:WaitForChild("Name")`.

---

## 3. Architecture

### 3.1 The Remote Pattern (CRITICAL)

**All remotes are created in `RemoteManager.luau`** under
`ReplicatedStorage.Remotes`. The list is defined in two tables:

- `REMOTE_EVENTS` — `RemoteEvent` list
- `REMOTE_FUNCTIONS` — `RemoteFunction` list

**When adding any new remote:**
1. Add the name to `REMOTE_EVENTS` (or `REMOTE_FUNCTIONS`) in
   `RemoteManager.luau`.
2. Mirror the name in `ClientRemotes.luau`'s `REMOTE_NAMES` list (the client
   resolves each via a `WaitForChild` loop).
3. Access server-side with `RemoteManager.GetEvent("Name")` /
   `RemoteManager.GetFunction("Name")`.
4. Access client-side with `ClientRemotes.Get("Name")`.

The manager is idempotent — it reuses existing remotes and only recreates
mismatched ones.

### 3.2 Data Flow

- **Server owns all state.** Clients are presentation-only.
- **Persistence:** `DataManager` saves each player's `PlayerData` to a DataStore
  (`CoOpSkyGreenhouseData`, key `player_<UserId>`) with pcall retries +
  normalization. Auto-save every 60s; save on leave and on purchase.
- **World data:** Land ownership is global, stored under a single DataStore key
  `world_land` (see §5.2).
- **Push model:** Server fires `*Updated` events (e.g. `PlayerDataUpdated`,
  `WeatherUpdated`, `CartUpdated`, `TradeUpdated`) to clients. Clients never
  mutate state directly — they fire request remotes and the server validates.

### 3.3 Data-Loss Safety Rule (CRITICAL)

`DataManager.normalize()` **whitelists** fields — it only keeps keys that are
known and valid. **Any new `PlayerData` field MUST be added to:**
1. The `PlayerData` type definition,
2. The `defaultData()` factory,
3. The `normalize()` function (with validation against `GameConfig`).

Without all three, the field will be silently dropped on save/load → **data
loss**. This is the single most important rule when extending the data model.

---

## 4. Complete Feature List

### 4.1 Farming (`FarmManager`)
- **Plots:** 6 base plots (up to 8 via the Extra Plot Slot pass) on the shared
  island. Each plot has growth (0..1), watered state, crop name, mutation.
- **Plant:** Place a seed from inventory onto an empty plot.
- **Water:** Watering adds growth (base + tier bonus); AoE splash radius grows
  with tool tier.
- **Growth:** Continuous in Heartbeat, scaled by `WeatherManager.GetGrowthBoost()`.
- **Harvest:** When growth ≥ 1, harvest awards coins = `sellValue × mutationMult
  × combo × rebirth × coinBuff`. Spawns a crop pickup part that feeds the cart.
- **Mutations:** Normal (1x), Golden (3x), Galaxy (5x). Set by Starfall weather
  and by the Luck Boost consumable.
- **Tools:** Watering Can + Harvest Basket, each 5 tiers (see §7.5).
- **Buffs:** Per-player time-based buffs from consumables (memory-only).

### 4.2 Seed Shop (`SeedShopManager`)
- In-world **seed stall** + **upgrade stand** with `ProximityPrompt` → `OpenShop`.
- **Restock** every 3 min. Common/uncommon always stock; rare/epic/legendary
  stock on a chance with caps.
- **Buy seed:** Validates coins + stock, deducts, adds to `seedInventory`.

### 4.3 Delivery Cart & Cloud Market (`DeliveryCartManager`)
- Cart autopilot drives from spawn across a rainbow bridge to the Cloud Market.
- Crops harvested become **crates** (raw or processed treats via the juicer/mixer).
- Load crates into the cart (capacity 6), deliver to the Cloud Market arch for
  **team payout** (combo-multiplied, +50% delivery bonus).
- **Treats:** Sky Jam / Star Cake — processed versions worth 2.5x.
- VIP Golden Cart pass doubles team payout.

### 4.4 Weather (`WeatherManager` + `WeatherVisuals`)
- **Random server-wide events** every 10 min (Sunny Boost, Bubble Rain, Starfall).
- **Player-activated weather** via tickets bought at the World Store (9 types).
- Effects: growth boost, auto-water (rain types), mutation (star types),
  Cosmic Storm does both. Client renders rain/stars/sun particles.
- Activating player weather **delays** the random cycle so it isn't overwritten.

### 4.5 World Store & Weather Shop (`WorldStoreManager`)
- In-lobby **World Store** building with **Weather Shop** counter (ProximityPrompt).
- **BuyWeather** (buy a ticket), **ActivateWeather** (consume ticket → activate).
- Broadcasts a **live world player roster** (`WorldPlayers`) every 1s for the
  multiplayer room feel.

### 4.6 Trading (`TradeManager`)
- Two **Trade Posts** in the lobby (ProximityPrompt → `OpenTradeUI`).
- Flow: `RequestTrade` (distance-checked) → target accepts (`RespondTrade`) →
  `SetTradeOffer` (validated against coins) → `CompleteTrade` (swap coins) or
  `CancelTrade`. Requests auto-expire in 15s. Cooldown 2s. Max 100,000c/trade.
- **No coin duplication** — both offers validated against current coins before
  the swap.

### 4.7 Consumables (`FarmManager.onUseConsumable`)
- 5 instant-use boosts at the World Store: Instant Grow, Super Water, Double
  Payout (2x), Luck Boost (mutation chance), Harvest Fever (3x).
- Buy + use in one step. Server-side cooldowns. Buffs are memory-only.

### 4.8 Pets (`PetManager`)
- 5 flying pets: Sky Dragon, Night Drake, Golden Griffin, Phoenix, Sky Fairy.
- **Server-owned Workspace model** → visible to all clients (multiplayer).
- Wing-flapping animation + orbit flight above the owner, following them anywhere
  in the world. `BuyPet` (buy+summon), `TogglePet` (cycle/dismiss).
- Auto-despawn on leave; re-summon on rejoin.

### 4.9 Land Expansion (`LandManager`)
- 6 buyable regions around the island. `BuyLand` deducts coins, marks the slot
  owned (global), and builds the region (platform + path + decor + sign).
- Ownership persisted in the world data store; regions built on load.

### 4.10 Team Combo (`TeamSessionManager`)
- Shared spawn pad (now in the lobby). Combo bar fills when players water/
  harvest/load within 10s together. Tiers x1.5 → x2.25 → x3.0. Decays over time.
- Tracks online players; VIP pass gives a team-wide delivery bonus.

### 4.11 Monetization (`MonetizationManager`)
- **Game Passes:** Auto Water Can, Mega Harvest Basket, VIP Golden Cart,
  Extra Plot Slot. Set pass IDs in `GameConfig.Monetization.passes`.
- **Dev Products:** Rainbow Rain, Starfall Event, Starter Coin Pack. Set
  product IDs in `GameConfig.Monetization.products`.
- `PromptGamePassPurchaseFinished` + `ProcessReceipt` (DevProduct). Product IDs
  default to 0 = must be configured in Studio.

---

## 5. Data Model

### 5.1 PlayerData (`DataManager.luau`)

```lua
export type PlayerData = {
    coins: number,
    gems: number,
    totalHarvests: number,
    rebirths: number,
    toolLevel: number,           -- watering can tier (1..5)
    basketLevel: number,         -- harvest basket tier (1..5)
    unlockedSeeds: { [string]: boolean },
    seedInventory: { [string]: number },
    crates: { [string]: number },  -- raw crop crates + processed treats awaiting delivery
    passFlags: PassFlags,
    processedReceipts: { [string]: boolean },
    unlockedPlots: number,
    firstHarvestCompleted: boolean,
    weatherTickets: { [string]: number },
    pets: { [string]: boolean },   -- owned pet types
    activePet: string?,           -- currently summoned pet (nil = none)
}
```

- **Default:** 50 starting coins, 1 Sunberry seed, tier-1 tools.
- **Save:** DataStore `CoOpSkyGreenhouseData`, key `player_<UserId>`.
- **Normalize:** whitelists every field, validates crop/pet/weather keys against
  `GameConfig`. Unknown/invalid entries are dropped (this is the data-loss guard).

### 5.2 World Data (land)

- Stored under DataStore key `world_land` (an array of owned land slot IDs).
- `DataManager.LoadWorldLand()` / `SaveWorldLand()` / `OwnLand(id)` /
  `GetOwnedLand()`. Land is **global** — any player's purchase expands the world
  for everyone.

### 5.3 DataManager Helpers (public API)

`GetData`, `SavePlayer`, `SaveAll`, `NotifyChanged`, `AddCoins`, `AddGems`,
`AddHarvest`, `SetFirstHarvest`, `AddSeed`, `RemoveSeed`, `GetSeedCount`,
`UnlockSeed`, `AddCrate`, `RemoveCrate`, `ConvertCrate`, `SetPassFlag`,
`AddWeatherTicket`, `RemoveWeatherTicket`, `GetWeatherTicketCount`,
`AddPet`, `HasPet`, `SetActivePet`, `GetActivePet`, `GetRebirthMultiplier`,
plus world-land functions above.

---

## 6. World Layout (all positions in `GameConfig.World`)

The island floats at **Y = 50** (walking surface), size **140×140**, centered
at (0, 50, 0), spanning Z from −70 to +70.

| Feature | Position | Notes |
|---|---|---|
| Island center | (0, 50, 0) | 140×8×140 grass body |
| Seed stall | (22, 50.5, 0) | Seed shop |
| Upgrade stand | (−22, 50.5, 0) | Tool upgrades |
| Plots (6) | around (0, 51.25, 0) | layout in `GameConfig.Plots.layout` |
| Cart spawn | (−16, 51, 14) | Delivery cart start |
| Juicer/mixer | (0, 51, 18) | Process treats |
| Cloud Market | (0, 51, 60) | 44×44 market zone + platform |
| Farm bridge | (0, 49.5, 35) | 24×1×50 rainbow bridge to market |
| **World Lobby** | center (0, 48, −110) | 80×6×56 gathering room |
| Lobby bridge | (0, 50, −90) | 14×1×44 rainbow bridge to island |
| World Store | (−26, 51, −108) | Item shop |
| Weather Shop | (−26, 51, −100) | Weather counter (same building) |
| Trade Post 1 | (22, 51, −104) | Trading |
| Trade Post 2 | (22, 51, −116) | Trading |
| Lobby spawn | (0, 52, −92) | Players spawn here |

**Land regions** (buyable, `GameConfig.LandSlots`): East Meadow (95,0),
West Meadow (−95,0), South Grove (0,98), SE Highlands (74,74), SW Highlands
(−74,74), Far East Sanctuary (145,0) — all at Y≈48.

---

## 7. Config Reference (`GameConfig.luau`)

All balance and content live here. Rebalancing = editing this file only.

### 7.1 Mutation
`Mutation = { normal = 1, golden = 3, galaxy = 5 }` — sell-value multipliers.

### 7.2 Crops (20, across 5 tiers)
Each crop: `name, seedCost, growTime (s), sellValue, color, mutation{...}`.
- **Common:** Sunberry (10c/15s/40), Glowmelon (20/25/90), Cloudpuff (25/30/110), Honeydew (35/40/160)
- **Uncommon:** Moonbean (50/55/240), Starberry (55/60/280), Mintleaf (65/70/340)
- **Rare:** Starfruit (80/75/420), RainbowRose (100/90/600), Dragonpeach (120/100/720), Firebloom (140/110/850), Icepetal (160/120/980)
- **Epic:** Crystalvine (200/140/1200), Goldsnap (240/160/1500), Shadowroot (280/180/1800)
- **Legendary:** Stardustmelon (340/210/2400), Moonglow (400/240/2900), Sunfire (480/270/3500), Cosmosflower (560/300/4200), Galaxygrape (680/350/5200)

Rarity groups: `CommonCrops`, `UncommonCrops`, `RareCrops`, `EpicCrops`,
`LegendaryCrops`. `CropList` = ordered shop list (20).

### 7.3 Shop (restock)
`restockIntervalSeconds = 180`, `commonStockPerRestock = 12`,
`uncommonStockPerRestock = 8`, `rareStockMax = 5`, `rareStockChance = 0.65`,
`epicStockMax = 3`, `epicStockChance = 0.4`, `legendaryStockMax = 2`,
`legendaryStockChance = 0.2`.

### 7.4 Weather & Weather Shop (9 types)
`Weather.intervalSeconds = 600`; durations for sunny/bubbleRain/starfall/
rainbowRain. `starfallGoldenChance = 0.4`, `starfallGalaxyChance = 0.1`.

`WeatherShop.items` (key, label, description, cost, duration, boost):
- SunnyBoost (150c, 300s, x2), BubbleRain (250c, 120s, x1), RainbowRain (500c, 240s, x3),
  Starfall (800c, 360s, x1), DoubleRain (700c, 240s, x1), SuperSun (600c, 300s, x3),
  GalaxyRain (1200c, 300s, x3), GoldenStarfall (1800c, 420s, x2), CosmicStorm (3000c, 360s, x4).

### 7.5 Tools (5 tiers each)
- **Watering Can:** Copper 150, Iron 450, Gold 1200, Diamond 3500, Rainbow 9000.
- **Harvest Basket:** Copper 200, Iron 550, Gold 1500, Diamond 4500, Rainbow 11000.
- `ToolEffects`: `waterBaseGrowth = 0.5`, `waterTierGrowthBonus = 0.15`,
  `waterAoeRadiusByTier = {0, 9, 13, 18, 24}`,
  `basketAoeRadiusByTier = {4, 9, 13, 18, 24}` (1-indexed by tier).

### 7.6 Consumables (5)
`instantGrow` (300c, cd 30s), `superWater` (200c, cd 20s), `doublePayout`
(500c, cd 60s, 300s), `luckBoost` (600c, cd 60s, 600s), `harvestFever`
(1000c, cd 90s, 240s).

### 7.7 Pets (5)
`PetTypes`: dragon (2500c), drake (1800c), griffin (3500c), phoenix (5000c),
fairy (1200c). Each has `bodyColor, wingColor, wingSize, bodySize, flightSpeed,
flightHeight, orbitRadius, cost`. `PetShop` = ordered list.

### 7.8 Land (6 slots)
`LandSlots`: east1 (800c), west1 (800c), south1 (1000c), se1 (1400c), sw1
(1400c), far_east (2500c). Each has `id, label, description, center, size, price`.

### 7.9 Trade
`maxDistance = 18`, `tradeCooldownSeconds = 2`, `maxTradeAmount = 100000`.

### 7.10 Economy
`startCoins = 50`, `freeStarterSeed = "Sunberry"`, `freeStarterSeedCount = 1`,
`rebirthCost = 1_000_000`, `rebirthMultiplierPerLevel = 0.25`,
`deliveryBonusMultiplier = 1.5`.

### 7.11 Delivery
`cartCapacity = 6`, `treatValueMultiplier = 2.5`, cart drive/turn speed,
cashout cooldown, `vipGoldenCartMultiplier = 2`. `TreatProducts`: SkyJam,
StarCake (2.5x).

### 7.12 Visual
Full pastel palette (`grass, soil, wood, cream, glass, stone, leaf, bark,
gold, metal`, etc.), `bridge` = 7 rainbow colors, cozy lighting, sky gradient.

### 7.13 Monetization
`passes` (4): AutoWaterCan, MegaHarvestBasket, VIPGoldenCart, ExtraPlotSlot.
`products` (3): TriggerRainbowRain, TriggerStarfallEvent, StarterCoinPack
(500 coins). All `productId = 0` — **must be set in Studio**.

---

## 8. Remote API Reference

### 8.1 RemoteEvents (client → server actions)
| Remote | Arguments | Handler | Purpose |
|---|---|---|---|
| PlantSeed | plotId, cropName | FarmManager | Plant a seed on a plot |
| WaterPlant | plotId | FarmManager | Water a plot (AoE by tool tier) |
| HarvestPlant | plotId | FarmManager | Harvest a mature plot |
| BuySeed | cropName | SeedShopManager | Buy a seed |
| BuyTool | toolName | FarmManager | Upgrade a tool tier |
| BuyDevProduct | productId | MonetizationManager | Trigger DevProduct purchase |
| PromptPrivateServer | — | MonetizationManager | Open private server UI |
| BuyWeather | key | WorldStoreManager | Buy a weather ticket |
| ActivateWeather | key | WorldStoreManager | Activate a purchased weather |
| UseConsumable | key | FarmManager | Buy + use a consumable |
| BuyPet | petKey | PetManager | Buy + summon a pet |
| TogglePet | — | PetManager | Summon/dismiss/cycle pet |
| BuyLand | slotId | LandManager | Buy + build a land region |
| RequestTrade | targetUserId | TradeManager | Request a trade |
| RespondTrade | accept (bool) | TradeManager | Accept/decline |
| SetTradeOffer | amount | TradeManager | Set your coin offer |
| CompleteTrade | — | TradeManager | Execute the coin swap |
| CancelTrade | — | TradeManager | Cancel the trade |

### 8.2 RemoteEvents (server → client pushes)
| Remote | Payload | Consumer |
|---|---|---|
| OpenShop | shopKind ("Seeds"/"Upgrades") | MainHUD |
| OpenWorldStore | tab ("store"/"weather") | MainHUD |
| OpenTradeUI | — | MainHUD |
| PlayerDataUpdated | { data = PlayerData } | MainHUD |
| ComboUpdated | { multiplier } | MainHUD |
| ShopRestocked | { stock, nextRestockAt } | MainHUD |
| PlotUpdated | — | FarmVisuals |
| WeatherUpdated | { type, boost, expiresAt, nextEventIn } | MainHUD + WeatherVisuals |
| CartUpdated | { crates, celebrate, total } | MainHUD |
| TradeUpdated | { type, ... } | MainHUD |
| WorldPlayers | { players = [{userId, name, position}] } | MainHUD |
| PetUpdated | { pets, activePet } | MainHUD |
| LandUpdated | { land = [slotId] } | MainHUD |
| Notify | message, kind | MainHUD (toast) |

### 8.3 RemoteFunctions
| Function | Returns | Purpose |
|---|---|---|
| GetPlayerData | PlayerData | Initial data fetch on join |
| GetStoreInfo | store info | Seed shop stock info |

---

## 9. UI System (`MainHUD.client.luau`, ~1,140 lines)

### 9.1 Layout
- **Top bar:** coins, gems, rebirths, combo badge, weather label, menu button.
- **Bottom bar (7 buttons):** Seeds, Upgrades, Team, Pet, Store, Trade, Invite.
- **Side menu:** private island, sound toggle, close.
- **Toast:** centered notifications (Success/Warning/Error/Info colors).

### 9.2 Modal System
- `openModal(title, kind)` / `closeModal()` / `clearModal()` — a single
  `scrollFrame` inside an overlay. Each "screen" is a function that clears the
  frame and rebuilds rows.
- Screens (kind → builder): `shop`→`buildShop`, `upgrades`→`buildUpgrades`,
  `team`→`buildTeam`, `worldstore`→`buildWorldStore`, `weather`→`buildWeatherShop`,
  `consumables`→`buildConsumables`, `petshop`→`buildPetShop`, `land`→`buildLand`,
  `trade`→`buildTrade`.
- Helpers: `frame()`, `label()`, `button()`, `notify()` (toast with kind color).

### 9.3 Client State
`playerData` (HUDData), `shopStock`, `cartCrates`, `weatherType`,
`comboMultiplier`, `worldPlayers`, `worldLand`, `tradeState`. Synced from the
`*Updated` remotes + `fetchData()` on join.

### 9.4 Visual Scripts
- **FarmVisuals.client.luau:** builds crop models (stem, fruit by `crop.color`,
  leaves, ripe sparkles), plot rings, water splashes, plant/harvest bursts.
  Fully generic by crop — new crops render automatically.
- **WeatherVisuals.client.luau:** rain droplets, starfall, sun glow, butterflies.
  `applyEffect(weatherType)` maps each weather type to its particles.

---

## 10. Gameplay Loops

### 10.1 Earn Coins
1. Buy seeds at the seed stall (or from the Shop modal).
2. Plant → water → wait for growth (faster with weather boosts).
3. Harvest → coins awarded (mutation/combo/rebirth/buff multipliers).
4. **Deliver:** harvested crops become crates; load the cart, drive to the Cloud
   Market, cash out for a +50% team-combo bonus.
5. **Rebirth:** at 1,000,000 coins, ascend for a permanent +25% multiplier per
   level (resets coins, keeps progress).

### 10.2 Spend Coins
- Buy seeds, upgrade tools (5 tiers), buy weather tickets, buy consumables,
  buy pets, buy land, trade with players.

### 10.3 Multiplayer
- Share the island + lobby. Team combo (x3 max) when working within 10s.
- Trade coins at Trade Posts. Pets visible to everyone. Land expands for everyone.

### 10.4 World Control
- Buy weather tickets at the World Store → activate any weather you want.
- Buy land → expand the shared world with new regions.

---

## 11. Monetization Setup (in Studio)

1. In Roblox Studio, create the Game Passes and Dev Products, then set their
   IDs in `GameConfig.Monetization.passes[*].productId` and
   `products[*].productId`.
2. Publish the place privately, then in **Security → Configuration →
   "Enable Studio Access to API Services"**.
3. **Avatar Settings → R15 Only** (DevEx-ready).
4. `MonetizationManager` uses `PromptGamePassPurchaseFinished` (passes) and
   `ProcessReceipt` (DevProducts). `StarterCoinPack` grants coins directly.

---

## 12. How to Modify / Redesign (Guide for AI Agent)

### 12.1 Adding a New Crop
1. Add a `makeCrop(...)` entry in the `crops` table in `GameConfig.luau`.
2. Add the name to `CropList` and the appropriate rarity group
   (`CommonCrops`/`UncommonCrops`/etc.).
3. Done — shop, plant, grow, harvest, mutation, cart, crate, and data
   normalize all key off the crop name automatically. No other code changes
   needed. (FarmVisuals uses `crop.color` generically.)

### 12.2 Adding a New Weather Type
1. Add an entry to `GameConfig.WeatherShop.items` (key, label, cost, duration,
   boost).
2. Add a visual branch in `WeatherVisuals.client.luau`'s `applyEffect()`.
3. If it should auto-water or mutate, update `FarmManager`'s heartbeat weather
   reaction (`waters`/`stars` conditions).
4. Add a label branch in `MainHUD.updateTopBar()`.
5. `WeatherManager.ActivatePlayerWeather` already handles activation generically.

### 12.3 Adding a New Pet
1. Add a `PetTypes` entry (name, colors, sizes, flight tuning, cost) in
   `GameConfig.luau`.
2. Add the key to `GameConfig.PetShop`.
3. `PetManager.buildPetModel` builds generically from `petType` — no other
   changes needed.

### 12.4 Adding a New Land Region
1. Add a `LandSlots` entry (id, label, description, center, size, price).
2. `LandManager.buildRegion` builds generically — done.

### 12.5 Adding a New Consumable
1. Add an entry to `GameConfig.Consumables.items` (key, label, cost, cooldown,
   effect, duration).
2. Handle the `effect` in `FarmManager.ApplyConsumableEffect`.

### 12.6 Adding a New PlayerData Field
**Follow the data-loss rule (§3.3):** add to the `PlayerData` type,
`defaultData()`, AND `normalize()`. Then sync it in `MainHUD.fetchData` +
`PlayerDataUpdated` handler.

### 12.7 Adding a New Remote
Follow the remote pattern (§3.1): add to `RemoteManager` + `ClientRemotes`,
then access via `GetEvent`/`Get`.

### 12.8 Rebalancing
Edit `GameConfig.luau` only — no logic changes required.

### 12.9 Verification
After any change: run `npm run check` (must parse cleanly). The game must:
- render in Studio,
- initialize all server systems at runtime,
- playtest without errors,
- never lose player data.

---

## 13. Conventions & Safety Rules (READ CAREFULLY)

1. **Never delete/rename the repo root or `.git`.** Work on the current branch
   `arena/12c40ac6-co-op-sky-greenhouse`.
2. **Rojo syncs from local files, not GitHub.** The user must `git pull` locally
   before `rojo serve` for changes to reach Studio.
3. **Server owns all state.** Clients only present UI and fire requests.
4. **DataStore normalization whitelists fields.** New `PlayerData` fields must
   be added to the type + `defaultData()` + `normalize()` (§3.3) — otherwise
   they're dropped on save (data loss).
5. **No coin duplication.** All purchases/trades validate against current coins
   server-side before mutating.
6. **Memory-only buffs/cooldowns** (consumables, trade cooldowns) are intentionally
   not persisted — they're session state, not player progress.
7. **World land is global** — stored under `world_land`, not per-player.
8. **`--!strict` Luau** — keep types correct; the checker must pass.
9. **Self-initializing scripts** — every server module ends with
   `pcall(Module.Init)`; `Init()` calls `RemoteManager.Init()` first.
10. **Rojo className:** files named `*.server.luau` are Scripts; `*.luau` under
    Modules are ModuleScripts. `default.project.json` maps them explicitly.

---

## 14. Current Branch & PR Status

- **Branch:** `arena/12c40ac6-co-op-sky-greenhouse` (from `main` @ `09dd0dc`).
- **PR #10 (OPEN):** "Add Growtopia-style shared world: lobby, world store,
  weather shop, trading" — includes the lobby, world store, weather shop,
  trading, content expansion (20 crops, 9 weather, 5 tool tiers, consumables,
  decor), flying pets, and buyable land. 16 files, +2782/−37.
- **PR #9 (MERGED):** the visual/realism overhaul + `assets/visual-demo.html`.
- **`npm run check`:** passes cleanly on all 20 Luau files.

---

*This document is the authoritative specification. When redesigning or
extending the game, keep it updated so it always reflects the real code.*
