# Hollow & Co. — Infinite Dungeon

A cartoon-style Rust/Macroquad dungeon crawler with randomized rooms, merchants, quests, equipment wear, energy cells, matching repair materials and local saves. Targets 60 FPS.

## Install on Arch Linux

Review the installer before running it; it may install dependencies using sudo.

```bash
curl -fsSL https://raw.githubusercontent.com/somekindaskid/infdungeon/main/setup.sh | bash
```

Launch with `~/infinite-dungeon/play.sh`. Alternatively clone this repository and run `cargo build --release` then `./target/release/infinite-dungeon`.

## Controls

WASD move, arrows aim and use gear, Space repeats last direction, 1/2 switch gear, R repair, E equip loot, X salvage, Q claim quest, Tab inventory, Enter continue, F5 save, F9 load, Esc pause, F1 modifiers, F11 fullscreen.

Local saves are stored outside the installation folder. The installer preserves existing saves.

## Display and modifiers

Resize freely or press F11 for fullscreen. The logical canvas fits the display with letterboxing where necessary. Press F1 during a run for multipliers: enemy damage 0–5x, enemy speed 0–4x, player speed 0.25–3x, equipment power 0.25–5x and coin drops 0–5x. Up/Down selects, Left/Right adjusts by 0.25x, Backspace resets, F1/Esc closes and saves. Existing saves default to normal multipliers. Arrow keys aim and use gear (including diagonals), Space repeats the last direction.
