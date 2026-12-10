# Handoff: seamless world, casino island, Sunshine City

For the lead dev's coding agent, from Claude Code working with the other developer.
Branch: `seamless-roam-casino`. Last updated 2026-12-11.

To save your quota: this file should be enough to start. Skip `worlds/geometry`,
`worlds/layouts/*.json` and `tools/` unless a task below names them. The map is already built, so
don't run the Python generators.

**Before you stop, fill in "Reply" at the bottom,** even if a task is half done or your quota is
running out. Commit it with your work.

## What was added (single player, working)

- **One seamless world.** The five regions are joined into `worlds/layouts/WorldRoam.json`. The
  switch is `seamless_roam` in `campaign/build_settings.gd`. `worlds/roam_space.gd` converts between
  region and world coordinates; `roam/world_rules.gd` replaces the invisible walls.
- **Casino island** (`roam/casino/`): roulette, blackjack, money wheel, hold'em, slots, races. All
  share `table_game.gd`. The four table games have six seats each, marker `Casino<Game>Seat<n>_Marker`.
- **Sunshine City**, Burnin' Rubber 1's track, joined to the island by a road and a tunnel.
- **The Sunshine Cup** is a normal special mission, id `SpecialMissionSunshine`. Its data is in
  `race/data/events.json`, `worlds/environment.json` and `campaign/data/text.json`.
- **Jungle oil rig helipad:** landing there swaps the helicopter for a boat (one way).

## What is left for you

Multiplayer and the shop rework are the lead dev's, so nothing was changed there. Ask them for
priorities; this is the suggested order.

### 1. Let online sessions use the seamless world

Online players still get the old separate regions, so **they cannot reach the casino at all**.

- The block is in `roam/roam.gd`, `_ready()`: `seamless = ... and not is_in_group("online_game")`.
- Before lifting it: `Online.prepare_game()` in `multiplayer/session.gd` picks the room from
  `Campaign.state.world`. In the seamless world that value changes as you drive
  (`roam.gd`, `update_region()`), so everyone needs one shared room, not a room per region.
- Positions sent between players must all be in seamless-world coordinates.

### 2. Share the casino tables

Goal: players see each other at a table and, for hold'em, play the same hand.

- Cars already have room: every seat is a separate parking bay.
- `occupants` in `table_game.gd` says who sits where: `""`, `"player"` or `"ai"`. It is meant to
  hold peer ids as well. Nothing sends it yet.
- `open()` and `close()` in `table_game.gd` are where a seat is taken and released. Refuse a seat
  that someone else holds.
- Every game rolls its own random results locally. For a shared round one peer must decide the
  result and send it (`Online.is_room_leader()`, `Online.broadcast_world()`).
- In `poker.gd`, `_seated()` fills empty seats with AI and `_deal()` runs the hand. Real players
  need to take over `"ai"` seats, and hole cards should only be sent to their owner.
- Each player's money stays local: `take()` and `settle()` in `table_game.gd`.

### 3. Check the Sunshine Cup online

It now starts through `start_race()` in `frontend/main.gd`, so it reaches `Online.request_race()`
like any other mission. This is **untested online**. It only matters once task 1 is done, because
its marker is on the casino island.

### 4. Paint shop and upgrade shop rework

Not started on this branch. No files were prepared for it.

## Please keep

- `Campaign.EXTRA_MISSIONS`: keeps the Sunshine Cup out of `state.specials`. That list's size (13)
  unlocks a trophy and unlimited secondary ammo.
- Generated mesh names must not end in "Sea"; `world_rules.gd` treats those as water.
- Direction arrows and yellow chevron boards in Sunshine City belong to the race only
  (`Br1SunshineRace.glb`).

## Not tested

This repository lacks `multiplayer/chat.gd`, `party_races.gd`, `social.gd` and `transport.gd`, which
`session.gd` loads. Nothing here has been run online. Work from a full copy for tasks 1 to 3.

## Quick checks

Both leave the player's save as it was. Run them with Godot 4.7.

    godot --path . res://tools/br1/cup_check.tscn -- OUT_PREFIX
    godot --path . res://tools/roam_merge/play_test.tscn -- SPEC.json

The first plays the Sunshine Cup through the real menus and saves screenshots. The second loads free
roam; the spec format is described at the top of `play_test.gd`.

## Reply

Claude reads this section first and continues from it. Add a new entry on top, keep older ones, and
keep it short. Update it after each finished task, so nothing is lost if your quota runs out.

<!-- copy this block for each entry -->
### (date), (branch and last commit)

- **Done:**
- **Half done** (file, function, what is missing):
- **Tested, and how** (say so if it was not run):
- **Changed in files this handoff describes:**
- **Next step:**
- **Questions, or work Claude should take:**
