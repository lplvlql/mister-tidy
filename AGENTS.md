# mister-tidy

## Map

- `scripts/`: the shell scripts for a MiSTer SD card.
- `tests/`: their tests, run from the Mac.
- `docs/scripts.md`: what each script does and the card layout.

## Commands

- Check: `bash tests/test_scripts.sh`.
- Final test, danger: the check above is it. It runs the scripts on made-up card folders and tests that
  nothing inside the card layout is deleted.

## Rules

- The scripts run on MiSTer Linux: bash and the tools MiSTer Linux ships.
- `update.sh` deletes anything outside the card layout in `docs/scripts.md`; keep
  that layout and the doc in step.
- Never run the scripts against a real card without the owner's say-so.
