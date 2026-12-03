# Mister Tidy

Shell scripts for a MiSTer SD card (`scripts/`), tested from the Mac (`tests/`).

- Check: `python3 -m unittest discover -s tests`.
- The scripts run on MiSTer Linux: plain POSIX sh and busybox tools only.
- `update.sh` deletes anything outside the card layout in the README; keep that
  layout and the README in step.
- Never run the scripts against a real card without the user's say-so.
