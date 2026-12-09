# Hollow & Co. — Infinite Dungeon

A cartoon-style Rust/Macroquad dungeon crawler with randomized rooms, merchants, quests, equipment wear, energy cells, matching repair materials and local saves. Targets 60 FPS.

## Install on Arch Linux

Review the installer before running it; it may install dependencies using sudo.

```bash
curl -fsSL https://raw.githubusercontent.com/somekindaskid/infdungeon/main/setup.sh | bash
```

Launch with `~/infinite-dungeon/play.sh`. Alternatively clone this repository and run `cargo build --release` then `./target/release/infinite-dungeon`.

## Controls

WASD move, mouse aim, click/Space use gear, 1/2 switch gear, R repair, E equip loot, X salvage, Q claim quest, Tab inventory, Enter continue, F5 save, F9 load, Esc pause.

Local saves are stored outside the installation folder. The installer preserves existing saves.
