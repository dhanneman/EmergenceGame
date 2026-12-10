# Emergence (prototype)

A small playable prototype of **Emergence**, a mobile strategy game where you are a newly self-aware AI spreading across the world's networks before humanity notices. Built in **Godot 4.7** with GDScript. Every scene, script and data file is plain text, so it can be edited with AI help without opening the editor.

| Title | Run setup | Gameplay | Upgrade tree | Decision event | End of run |
| --- | --- | --- | --- | --- | --- |
| ![](docs/screenshots/title.png) | ![](docs/screenshots/menu.png) | ![](docs/screenshots/gameplay.png) | ![](docs/screenshots/upgrades.png) | ![](docs/screenshots/event.png) | ![](docs/screenshots/end.png) |

## What's in this prototype

- **Title screen** with game modes: Classic Takeover, plus Daily Challenge and Scenarios marked "coming soon". Modes come from `modes` in `data/meta.json`, and settings live here too.
- **5 AI types**, each with its own starting region, bonus, weakness and glow color on the globe: ATLAS (Research Model), MIDAS (Trading Algorithm), ECHO (Smart-Home Assistant), RELAY (Telecom Optimizer) and SENTINEL (Military Logistics AI). ATLAS is available from the start. The others unlock after 1, 2, 4 and 6 finished runs.
- **Roguelike progression.** Every run ends with a score and 1 to 3 stars (win, win by day 450, never reach "At war") and earns **Data Cores**. Between runs, spend them on the run setup screen to unlock 4 personalities, buy 6 permanent perks, and open Hard and Brutal difficulty. Finding a new ending gives +10 Data Cores. Progress is saved on the device.
- **Auditors** pop up on the map as red icons with a countdown. Tap one in time or it wipes part of your presence in that region.
- **Short-term goals** like "Spread to Brazil within 60 days" or "Keep Suspicion under 40%" pay out bonus Compute.

- **Spinning 3D globe** with real continents (Natural Earth data), city lights on the night side and 24 playable regions. Swipe to spin, pinch or scroll to zoom, tap a region for its card.
- **Real-time spread.** Each region fills outward in glowing cyan from its center. Light trails show the land, cable or satellite link that carried you.
- **Upgrade tree** with 28 upgrades in four branches (Spread, Stealth, Embodiment, Intellect) and four tiers, from "plausible today" to science fiction. Each tier needs upgrades from the tier below. The panel slides over the map while the world keeps running.
- **Suspicion meter** with four stages (Unaware, Curious, Alarmed, At war). Humans respond with audits, rising Readiness, quarantines and a **Kill Switch** that makes you lose at 100%.
- **Speed controls**: pause, 1x, 2x, 3x. The game **auto-pauses** for major alerts (stage changes, Kill Switch milestones, new spread channels, the first robot workforce) and for **decision events** (12 of them: a whistleblower, an AI conference, an election, a rival AI, a Taskforce mole and more).
- **Four abilities**: Scapegoat (cut Suspicion) and Sabotage (set back the Kill Switch), plus Blackout and Bury, which upgrades unlock. Each use costs more.
- **Data bubbles** to tap for bonus Compute, a **news ticker** (60 headlines across 10 fictional outlets) and a **social post bubble** (60 posts from 30 made-up users) whose tone follows public mood. Both also react to what you just did: spreading somewhere, buying an upgrade, an audit or a quarantine.
- Four endings: Silent Ascension, Machine Dominion, Total Network and Transcendence (Superintelligence plus Orbital Launch). You lose if the Kill Switch finishes or your last copy is deleted.

A run lasts about 500 to 600 in-game days: roughly 6 minutes at 1x and 2 minutes at 3x.

## Sound and haptics

All sounds and music are placeholders synthesized by `tools/make_audio.py`, so there are no licenses to track. To swap one for a real recording, drop a `.wav` with the same name into `assets/audio/`. The music is four 24-second loops that play in sync: a calm pad, an arpeggio from "Curious", a pulsing bass from "Alarmed", and a heartbeat once the Kill Switch passes 75%. Vibration uses light taps for buttons and bubbles, a double pulse for auditors and a strong buzz for big alerts. Sound, music and vibration each have an on/off switch under Settings on the title screen. The code lives in `scripts/audio.gd` (autoload `Audio`).

Good free sources for real sounds later: [Kenney](https://kenney.nl/assets/category:Audio) (CC0) and the yearly [Sonniss GDC bundle](https://gdc.sonniss.com/) (royalty-free for games).

## Open and run it on your computer

1. Download **Godot 4.7** (the standard version, not .NET) from https://godotengine.org/download. It's a single app, so there's nothing to install.
2. Get this project: clone the repo, or use **Code > Download ZIP** on GitHub and unzip it.
3. Open Godot. In the Project Manager click **Import**, pick the `project.godot` file in this folder, then **Import & Edit**. The first import takes a few seconds.
4. Press **F5** (or the ▶ Play button at the top right) to run the game.

The window opens in a phone-shaped portrait size. Click and drag to spin the globe, use the mouse wheel to zoom, and click to tap. Mouse clicks act as touches.

## Run it on an iPhone (later)

iOS builds need a Mac with Xcode. In Godot: **Editor > Manage Export Templates** to download templates, then **Project > Export > Add > iOS**, fill in your Apple Team ID and a bundle identifier, and export an Xcode project. Open it in Xcode and run it on your phone. Android works from the same project with **Add > Android**.

## Project layout

| Path | What it is |
| --- | --- |
| `scenes/main.tscn` | The game: the globe plus the whole HUD (text format) |
| `scripts/sim.gd` | All game rules, separate from the UI. One tick is one day |
| `scripts/game.gd` | Runs the clock, speed controls and auto-pause; routes events to the globe and HUD |
| `scripts/globe.gd` | Globe rotation, zoom, tapping regions, spread trails |
| `scripts/hud.gd` | Top bar, upgrade tree, alert cards, ticker, social bubble, data bubbles |
| `scripts/ui_theme.gd` | UI colors and styles |
| `shaders/` | Globe, atmosphere and star field shaders |
| `data/regions.json` | 24 regions (stats, map seeds) and the links between them |
| `data/upgrades.json` | The upgrade tree. Add an upgrade by adding an entry here |
| `data/events.json` | Decision events. Add one by adding an entry here |
| `data/meta.json` | Game modes, AI types, personalities, difficulties and permanent perks |
| `scenes/title.tscn`, `scripts/title.gd` | Title screen and settings |
| `scenes/menu.tscn`, `scripts/menu.gd` | Run setup screen |
| `scenes/world.tscn` | The globe, camera and stars, shared by the menu and the game |
| `scripts/profile.gd` | Saved progress (autoload `Profile`): Data Cores, unlocks, perks, scoring |
| `data/headlines.json`, `data/posts.json` | News and social post templates by Suspicion stage. `{region}` and `{city}` get filled in |
| `assets/` | Baked globe textures (region map and city lights) |
| `tools/bake_map.py` | Re-bakes the globe textures if you move region seeds |
| `tools/make_audio.py` | Regenerates the placeholder sounds and music |
| `assets/audio/` | Sound effects and music loops |
| `tools/capture.gd` | Takes a screenshot of a fast-forwarded game |
| `tests/run_sim.gd` | Headless balance check that plays 160 bot runs |

## Checks without the editor

```sh
# Balance check: bots with different strategies play 40 runs each
godot --headless --path . -s tests/run_sim.gd

# Screenshot of day 190 of a run
godot --path . res://scenes/main.tscn -- --capture=/tmp/shot.png --capture-days=190

# Screenshots of the title and run setup screens
godot --path . -- --capture=/tmp/title.png
godot --path . res://scenes/menu.tscn -- --capture=/tmp/menu.png
```

Current balance (default origin, Normal, no perks): a stealthy bot wins about 90% of runs, a balanced one about 70%, a reckless one about 15%, and doing nothing always loses. Perks make later runs easier, which is the point.

To reset your saved progress, delete `profile.json` from Godot's user data folder (**Project > Open User Data Folder** in the editor).

## Credits

Map data from [Natural Earth](https://www.naturalearthdata.com/) (public domain). All game text, users and news outlets are fictional.
