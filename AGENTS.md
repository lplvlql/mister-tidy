# mister-tidy

## Map

- `scripts/`: the shell scripts for a MiSTer SD card.
- `tests/`: their tests, run from the Mac.

## Commands

- Check: `bash tests/test_scripts.sh`.

## Rules

- The scripts run on MiSTer Linux: bash and the tools MiSTer Linux ships.
- `update.sh` deletes anything outside the card layout in the README; keep that
  layout and the README in step.
- Never run the scripts against a real card without the owner's say-so.
