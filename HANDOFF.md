# HANDOFF — Co-Op Sky Greenhouse (Roblox) Studio Setup

**Status:** Mid-walkthrough. The full Luau codebase is complete, merged to `main`, and Rojo sync
is ALMOST working. The user is currently stuck installing the **Rojo plugin inside Roblox Studio**.
This document gives another AI everything needed to continue from this exact point.

---

## 1. What is already done (do NOT redo)

- Full Roblox codebase implemented (14 `.luau` files, all pass `npm run check`).
- **PR #1 merged to `main`** (merge commit `e5d861f`).
- **PR #2 OPEN**: "Fix Rojo project mapping for suffix-based instance types"
  - URL: https://github.com/mateho-369/Co-Op-Sky-Greenhouse/pull/2
  - Commits: `cdaf82b`, `9bfe437`
  - Merge with `gh pr merge 2 --merge` when the user wants it on `main` (user then `git pull`).
- Repo location (user's Windows machine): `C:\Users\Makara\Desktop\game-roblox\Co-Op-Sky-Greenhouse`
- Branch: `arena/12c40ac6-co-op-sky-greenhouse` (working branch).
- **Rojo installed globally**: `npm install -g rojo` → v7.7.1. (Note: `@rojo-rbx/rojo` is a 404; the
  correct package is plain `rojo`.)
- **`rojo serve` is RUNNING** in the user's PowerShell:
  ```
  PS C:\Users\Makara\Desktop\game-roblox\Co-Op-Sky-Greenhouse> rojo serve
  Rojo server listening:
    Address: localhost
    Port:    34872
  ```
  The user must KEEP this PowerShell window open.
- **VS Code** is open with the project folder loaded; the **Rojo VS Code extension** is installed.
- **Roblox Studio** is open with a **Baseplate** place created (`New → Baseplate → Create` succeeded).
- Git credential helper fix applied (for future pushes):
  `git config credential.helper '!gh auth git-credential'`

## 2. Where the user is stuck (the immediate next step)

The user could NOT find/install the **Rojo plugin inside Roblox Studio**, so code has not yet been
synced into the place. The Rojo VS Code extension only *pushes files to the server*; the **Studio
plugin** is what *pulls the instance tree from the server into Studio*.

**Goal:** Install + enable the Rojo plugin in Studio, let it connect to `localhost:34872`, and
verify the code syncs into the place's Explorer.

### Primary instructions to give the user (in their language)

1. Make sure they are in the **editing view** of the place (not the Studio start screen), and the
   top menu bar (`File`, `Edit`, `View`, ...) is visible.
2. Open the plugin browser: menu **`Window` → `Plugins`**. If that menu item is missing, click the
   **plugin/grid icon** in the toolbar (usually near the left of the toolbar).
3. In the **Plugin Browser**, search for **`Rojo`**.
4. Find the plugin named **`Rojo`** (by Rojo-rbx) → click **`Install`** / **`Add to Studio`**.
   Wait until it shows **`Installed`**.
5. **Click the `Rojo` entry** once in the plugin list to open/enable it. A **Rojo icon** appears in
   the toolbar and connects to `localhost:34872` automatically.
6. Wait ~5–20 s; the sync indicator (spinning "Syncing...") appears at the top.

**Verify success:** In Studio's **Explorer** (left panel), confirm these instances now exist:
- `ServerScriptService` → `DataManager`, `FarmManager`, `SeedShopManager`, `DeliveryCartManager`,
  `MonetizationManager`, `TeamSessionManager`, `WeatherManager`, `RemoteManager`
- `ReplicatedStorage` → `Config`, `Modules`
- `StarterPlayer` → `StarterPlayerScripts` → `FarmVisuals`, `MainHUD`

### Fallback if the Studio plugin cannot be installed

Use `rojo build` to produce a `.rbxmx` file and import it manually (no plugin needed):
```
rojo build -o default.rbxmx
```
Then in Studio: **`Insert` tab → `Choose a File` → select `default.rbxmx`**. This places the whole
instance tree in one shot. (Explain this to the user if the plugin route keeps failing.)

## 3. What remains AFTER sync completes (the rest of the walkthrough)

1. **Studio settings** (before playtest):
   - Publish the place **privately once** (so API services work) — Game Settings → Permissions.
   - Enable **Studio API access** (for DataStore/MarketplaceService in Studio).
   - Set avatars to **R15 only**.
2. **Fill product IDs** in `src/ReplicatedStorage/Config/GameConfig.luau` → `Monetization` table
   (4 Game Passes + 3 Developer Products) with real IDs from the Creator Dashboard.
3. **Fill SoundIds** in `src/ReplicatedStorage/Modules/ClientAudio.luau` (client audio no-ops until set).
4. **2-player playtest checklist** (both clients plant/water/harvest, combo, shop restock, delivery
   cart cashout, monetization prompts, no errors in Studio output).
5. **Creator Dashboard pre-launch checklist** (monetization + all-ages compliance, no paid random
   loot boxes, R15).

## 4. Key contracts / facts for any AI continuing

- Rojo suffix convention (documented in README): `*.server.luau` → Script, `*.client.luau` →
  LocalScript, plain `*.luau` → ModuleScript. Do NOT re-add per-file `$className` fields to
  `default.project.json` (Rojo rejects `$className` + `$path` together — that was PR #2's fix).
- Server managers: `require(script.Parent.RemoteManager)` then `RemoteManager.Init()` first;
  managers call `DataManager.Init()` / `TeamSessionManager.Init()` / `WeatherManager.Init()`
  (all idempotent). Client scripts use `ClientRemotes.Get(name)`.
- Remote event names are FIXED — do not rename without updating `RemoteManager.luau`,
  `ClientRemotes.luau`, and every consumer.
- Instance contract (auto-created if missing): `Workspace.GardenPlots` (Plot1..N with `Crop`/
  `Growth`/`Watered`/`Mutation` attributes), `Workspace.TeamSpawn`, `Workspace.DeliveryCart`
  (Body/Seat/BedAttachment), `Workspace.CloudMarketZone` (`Zone = "CloudMarket"`).
- `MonetizationManager` resolves prices via `MarketplaceService:GetProductInfoAsync` at runtime
  (no hardcoded Robux prices). `ClientAudio` no-ops until SoundIds are set.
- Single source of tunables: `ReplicatedStorage/Config/GameConfig.luau` (8 crops, combo tiers
  1.5/2.25/3.0, plots, shop 180s restock, weather 600s, economy, tools, delivery, `Monetization`).

## 5. User context

- User communicates in **Khem** (Khmer). Give instructions in Khmer.
- User gets frustrated when UI steps are unclear — be precise, tell them exactly which button/menu
  to click, and confirm each step before moving on.
- The user's machine: Windows, PowerShell. Studio + VS Code + the `rojo serve` PowerShell must all
  stay open during sync.
