# mister-tidy

mister-tidy puts console launchers directly in the MiSTer boot menu.

## Run

**Back up your SD card first.** Every update deletes files outside the [card layout](docs/scripts.md#card-layout), including anything you add later.

Copy `scripts/update.sh` to the SD card’s `scripts/` folder and run it from the MiSTer Scripts menu. It installs the other scripts and keeps itself up to date. It works on the card it sits on; pass a path to use another. It refuses to run while anything is mounted inside the card, and stops if it sees a new mount before a delete. Don’t mount drives there during an update: one mounted in the middle of a delete [can still be emptied](docs/scripts.md#mounted-drives).

Downloads are not authenticated, because MiSTer Linux has no CA bundle. Cores, system files and BIOS are checked against an MD5 list, but that list and the scripts are trusted as received. Use a network you trust.

## Check

```sh
bash tests/test_scripts.sh
```

## Docs

- [Scripts and card layout](docs/scripts.md)
