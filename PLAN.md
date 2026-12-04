# Plan

Test follow-ups from a review of `tests/test_scripts.sh`. Check: `bash tests/test_scripts.sh`.

1. Game Gear in `SMS/`: add a test that a top-level `games/SMS/*.gg` survives `update.sh` and lands in the cache, and one that a `.gg` in a subfolder of `games/SMS/` is dropped.
2. Launch other families end to end: run `shuffle.sh`, `repeat.sh` and `delete.sh` against a GG, an NGPC and an S32X game, not only NES, and check the `.mgl` each writes.
3. Tighten assertions: compare output and files exactly instead of by substring, and put a timeout on `run_card` so a hung script fails the test instead of stalling it.
