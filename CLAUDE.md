# Velodrome Game

Open-world 3D cycling game of the real Bay Area. Project state, plans and decisions live in
`~/.openclaw/workspace/projects/velodrome-game.md` (read it first). This repo holds deliverables only.

## Engine: Godot 4.7.2 stable, GDScript, Compatibility renderer

- The binary is `godot` (Homebrew cask, `/Applications/Godot.app`). **This is Godot 4, not 3.** Do not use
  Godot 3 names (`KinematicBody`, `Spatial`, `export var`, `onready var`, `yield`, `move_and_slide(vel)`).
  When unsure of an API, check `godot --doctool` output or the 4.7 docs, do not guess.
- The Compatibility renderer is used on desktop and web so both look the same. Web export is WebGL 2:
  no normal-roughness buffer, no compute, no volumetric fog, no SDFGI.

## Layout

- `game/rules/`: plain scripts with no scene or node dependencies (RefCounted or Resource, static typed).
  All game rules live here and are written test-first.
- `game/scenes/`, `game/shaders/`: thin scenes and the look.
- `tests/`: GUT tests. `tools/ingest/`: Python (uv) that turns open map data into `data/<place>/`.
- `data/SOURCES.md`: the rights record for every map layer and asset. Update it with every new source.

## Rules

- Strict red/green TDD. Write the failing test, watch it fail, then implement.
- Run `godot --headless --path . --import` before tests: a missing import can exit 0 without running anything.
- `scripts/check` is the gate. Never claim done without running it and reading its output.
- Every feel number goes in `game/rules/tuning.gd`, never as a literal in a scene or script.
- American English. Small focused files; no dead code.
- The remote (`origin`, East-Peak/golden-gate-velo) is public: nothing private goes in a commit. Push finished
  batches, not every commit. No deploy or hosting until Stuart says so.
- Commit by explicit pathspec (never `git add -A`); author is Stuart Watson <stuart@eastpeak.cc>.
- No Google map data or imagery at any step.
