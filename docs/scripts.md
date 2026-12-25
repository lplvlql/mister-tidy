# Scripts and card layout

## Scripts menu

| Script | Action |
| --- | --- |
| `update.sh` | Tidy the card, rebuild the game cache and update everything |
| `shuffle.sh` | Launch a random game, never repeating one until every game has played |
| `repeat.sh` | Relaunch the last game |
| `delete.sh` | Delete the last game, including its tracks and other discs in the same folder |

`update.sh` shows what it updates and ends with `done` only if nothing failed.

## Card layout

```text
/
├── MiSTer
├── menu.rbf
├── MiSTer*.ini
├── <family>_<date>.rbf
├── config/
├── games/
├── linux/
├── saves/
├── savestates/
└── scripts/
```

Supported core families: `GBA`, `Gameboy`, `MegaCD`, `MegaDrive`, `N64`, `NES`, `NeoGeo`, `NGPC`, `PSX`, `S32X`, `Saturn`, `SMS`, `SNES`, `TurboGrafx16`. Each has a `games/` folder of the same name, except `NeoGeo` also uses `NeoGeo-CD/` and `TurboGrafx16` uses `TGFX16/` and `TGFX16-CD/`. `NES/` also holds FDS games; `SMS/` also holds Game Gear games, as the SMS core expects.

`update.sh` first updates the scripts, switching to its own new version if there is one. It removes everything outside this layout, then the unused `gog-*` lists in `NeoGeo/`. Names match in any case. It then rebuilds the game cache and syncs `MiSTer`, `menu.rbf`, Linux support files, the newest core of each family (removing every other version), game data and BIOS files. Game data and BIOS files that differ from the manifests are replaced. `saves/` and `savestates/` are never touched.

The scripts keep their state in `scripts/`: `.cache`, `.shuffle` and `.mgl`.

## Mounted drives

`update.sh` looks in `/proc/mounts` for drives inside the card at the start and again before each delete from the card layout. It can still miss a drive that:

- is mounted while a folder is being deleted
- is listed under another path, because the card itself is mounted in two places
- is listed with an accented letter in another case, if the system has no UTF-8 locale
