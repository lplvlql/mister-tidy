#!/bin/bash
# Shell tests for the MiSTer scripts. Run from the Mac against temp cards.
# Usage: bash tests/test_scripts.sh
set -eu
set -o pipefail 2>/dev/null || true

SOURCE="$(cd -- "$(dirname -- "$0")"/../scripts && pwd -P)"
FAMILIES="GBA Gameboy MegaCD MegaDrive N64 NeoGeo-CD NES NeoGeo NGPC PSX S32X Saturn SMS SNES TGFX16 TGFX16-CD"
STEPS="checking scripts
tidying card
listing games
checking system
checking cores
checking game files
done"

fail() {
  echo "FAIL: $1" >&2
  if [ -n "${TEST_DETAIL:-}" ]; then
    printf '%s\n' "$TEST_DETAIL" >&2
  fi
  exit 1
}

pass() {
  echo "ok: $1"
}

# expect_out want what: fail unless the scripts' own lines in RUN_OUT are exactly
# want. Tool noise (curl, jq, bash) is dropped; it differs between versions.
expect_out() {
  got="$(printf '%s\n' "$RUN_OUT" | grep -E '^(checking|tidying|listing|updated|removed|failed|stopped|done|[0-9]+ failed|playing|deleted)' || :)"
  if [ "$got" != "$1" ]; then
    TEST_DETAIL="$(diff <(printf '%s\n' "$1") <(printf '%s\n' "$got"))" fail "$2"
  fi
}

write_file() {
  mkdir -p "$(dirname -- "$1")"
  if [ $# -ge 2 ]; then
    printf '%s' "$2" > "$1"
  else
    printf 'x' > "$1"
  fi
}

# snapshot_tree root out: stable listing of paths, types, hashes and targets.
snapshot_tree() {
  : > "$2"
  find "$1" | sort | while IFS= read -r p; do
    rel="${p#"$1"}"
    [ -n "$rel" ] || rel="/"
    if [ -L "$p" ]; then
      printf 'L %s -> %s\n' "$rel" "$(readlink "$p")" >> "$2"
    elif [ -d "$p" ]; then
      printf 'D %s\n' "$rel" >> "$2"
    elif [ -f "$p" ]; then
      printf 'F %s %s\n' "$rel" "$(md5sum "$p" | cut -d' ' -f1)" >> "$2"
    else
      printf '? %s\n' "$rel" >> "$2"
    fi
  done
}

# Set up BASE CARD REMOTE COMMAND HOME_DIR OUTSIDE plus download URLs.
setup_fixture() {
  BASE="$(mktemp -d "${TMPDIR:-/tmp}/mister-tidy-test-XXXXXX")"
  BASE="$(cd -- "$BASE" && pwd -P)"
  CARD="$BASE/card"
  REMOTE="$BASE/remote"
  COMMAND="$BASE/command"
  HOME_DIR="$BASE/home"
  OUTSIDE="$BASE/outside/keep.nes"
  : > "$COMMAND"
  write_file "$CARD/MiSTer" "old"
  write_file "$CARD/menu.rbf" "old"
  write_file "$HOME_DIR/keep"
  mkdir -p "$CARD/scripts" "$REMOTE/scripts"
  for src in "$SOURCE"/*; do
    name="${src##*/}"
    sed "s|/dev/MiSTer_cmd|$COMMAND|g" "$src" > "$CARD/scripts/$name"
    if [ "$name" = "update.sh" ]; then
      cp "$CARD/scripts/$name" "$REMOTE/scripts/$name"
    else
      printf '#!/bin/bash\n# new %s\n' "$name" > "$REMOTE/scripts/$name"
    fi
  done
  write_file "$OUTSIDE" "outside"
  export HOME="$HOME_DIR"
  export DIST_URL="file://$REMOTE/dist.zip"
  export BIOS_URL="file://$REMOTE/bios.json"
  export SCRIPTS_URL="file://$REMOTE/scripts"
  manifest_defaults
}

# Default manifests: dist has menu.rbf, bios has games/NES/boot0.rom.
manifest_defaults() {
  remote_new_file "menu.rbf" >/dev/null
  dist_manifest "menu.rbf"
  remote_new_file "games/NES/boot0.rom" >/dev/null
  bios_manifest "games/NES/boot0.rom"
}

# remote_new_file rel: write "new rel" under REMOTE, print its md5.
remote_new_file() {
  write_file "$REMOTE/$1" "new $1"
  md5sum "$REMOTE/$1" | cut -d' ' -f1
}

dist_manifest() {
  db="$REMOTE/db.json"
  {
    printf '{"base_files_url":"file://%s/","files":{' "$REMOTE"
    first=1
    for rel in "$@"; do
      h="$(md5sum "$REMOTE/$rel" | cut -d' ' -f1)"
      if [ "$first" -eq 1 ]; then first=0; else printf ','; fi
      printf '"%s":{"hash":"%s"}' "$rel" "$h"
    done
    printf '}}'
  } > "$db"
  (cd "$REMOTE" && zip -q -j dist.zip db.json)
  rm -f "$db"
}

bios_manifest() {
  {
    printf '{"files":{'
    first=1
    for rel in "$@"; do
      h="$(md5sum "$REMOTE/$rel" | cut -d' ' -f1)"
      if [ "$first" -eq 1 ]; then first=0; else printf ','; fi
      printf '"%s":{"hash":"%s","url":"file://%s/%s"}' "$rel" "$h" "$REMOTE" "$rel"
    done
    printf '}}'
  } > "$REMOTE/bios.json"
}

# Run the fixture card scripts (default ROOT) or the repo updater (side run).
run_card() {
  set +e
  RUN_OUT="$(timeout 60 bash "$CARD/scripts/update.sh" "$@" 2>&1)"
  RUN_RC=$?
  set -e
}

run_repo() {
  set +e
  RUN_OUT="$(timeout 60 bash "$SOURCE/update.sh" "$CARD" 2>&1)"
  RUN_RC=$?
  set -e
}

test_wrong_targets_are_refused_untouched() (
  BASE=""; CARD=""; REMOTE=""; SNAP=""; AFTER=""
  trap 'rm -rf "${BASE:-}" "${SNAP:-}" "${AFTER:-}"' EXIT
  setup_fixture
  write_file "$HOME_DIR/MiSTer"
  write_file "$HOME_DIR/menu.rbf"
  write_file "$BASE/half/MiSTer"
  write_file "$BASE/half2/menu.rbf"
  write_file "$BASE/twin/MiSTer"
  write_file "$BASE/twin/menu.rbf"
  mkdir "$BASE/twin"$'\n'
  ln -s "$HOME_DIR" "$BASE/alias"
  write_file "$CARD/extra"
  mkdir -p "$BASE/bin"
  cat > "$BASE/bin/grep" <<'EOF'
#!/bin/bash
exec /usr/bin/grep "${@/#\/proc\/mounts/$FAKE_MOUNTS}"
EOF
  chmod 755 "$BASE/bin/grep"
  SNAP="$(mktemp "${TMPDIR:-/tmp}/snap-XXXXXX")"
  AFTER="$(mktemp "${TMPDIR:-/tmp}/after-XXXXXX")"
  snapshot_tree "$BASE" "$SNAP"
  for target in "" "/" "///" "$HOME_DIR" "$BASE/alias" "$BASE/half" "$BASE/half2" "$BASE/missing" "$BASE/twin"$'\n'; do
    run_card "$target"
    if [ "$RUN_RC" -eq 0 ]; then
      TEST_DETAIL="$RUN_OUT" fail "wrong target accepted: [$target]"
    fi
    snapshot_tree "$BASE" "$AFTER"
    if ! cmp -s "$SNAP" "$AFTER"; then
      TEST_DETAIL="$(diff "$SNAP" "$AFTER" | head -20)" fail "wrong target changed tree: [$target]"
    fi
  done
  mv "$CARD" "$BASE/card with spaces"
  CARD="$BASE/card with spaces"
  export FAKE_MOUNTS="$BASE/mounts"
  # exFAT ignores case, so the mount may be listed in another one.
  printf '%s\n' "/dev/sda1 $BASE/CARD\\040with\\040spaces/games exfat rw 0 0" > "$FAKE_MOUNTS"
  snapshot_tree "$BASE" "$SNAP"
  set +e
  RUN_OUT="$(PATH="$BASE/bin:$PATH" timeout 60 bash "$CARD/scripts/update.sh" 2>&1)"
  RUN_RC=$?
  set -e
  if [ "$RUN_RC" -eq 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "mounted card accepted"
  fi
  expect_out "stopped: unmount drives inside $CARD" "mount refusal output"
  snapshot_tree "$BASE" "$AFTER"
  if ! cmp -s "$SNAP" "$AFTER"; then
    TEST_DETAIL="tree changed by mount refusal" fail "mount refusal changed tree"
  fi
  for name in saves games games/NES; do
    rm -f "$CARD/$name"
    if [ "$name" = "games/NES" ]; then
      mkdir -p "$CARD/games"
    fi
    ln -s "$BASE/outside" "$CARD/$name"
    run_card
    if [ "$RUN_RC" -eq 0 ]; then
      TEST_DETAIL="$RUN_OUT" fail "symlinked $name accepted"
    fi
    if [ ! -f "$CARD/extra" ]; then
      TEST_DETAIL="$RUN_OUT" fail "symlinked $name run removed extra"
    fi
    rm -f "$CARD/$name"
    if [ "$name" = "games" ]; then
      mkdir -p "$CARD/games"
    fi
  done
  # A drive mounted during the downloads must stop the tidy.
  mv "$FAKE_MOUNTS" "$BASE/late"
  : > "$FAKE_MOUNTS"
  cat > "$BASE/bin/curl" <<'EOF'
#!/bin/bash
cp "${FAKE_MOUNTS%/*}/late" "$FAKE_MOUNTS"
exec /usr/bin/curl "$@"
EOF
  chmod 755 "$BASE/bin/curl"
  set +e
  RUN_OUT="$(PATH="$BASE/bin:$PATH" timeout 60 bash "$CARD/scripts/update.sh" 2>&1)"
  RUN_RC=$?
  set -e
  if [ "$RUN_RC" -eq 0 ] || [ ! -f "$CARD/extra" ] ||
      [[ "$RUN_OUT" != *"tidying card"*"stopped: unmount drives inside $CARD" ]]; then
    TEST_DETAIL="$RUN_OUT" fail "late mount did not stop the tidy"
  fi
  pass "wrong targets are refused untouched"
)

test_tidy_keeps_only_allowed_content_and_is_stable() (
  BASE=""; CARD=""; REMOTE=""
  trap 'if [ -n "${BASE:-}" ]; then rm -rf "$BASE"; fi' EXIT
  setup_fixture
  while IFS= read -r name; do
    [ -n "$name" ] && write_file "$CARD/$name"
  done <<'EOF'
mister.ini
MiSTer_alt.ini
Saves/NES/a.sav
SaveStates/a.ss
Config/a.cfg
linux/a
Games/nes/a.nes
games/SMS/a.sms
SNES_20260101.rbf
scripts/.shuffle
scripts/.mgl
EOF
  for family in $FAMILIES; do
    write_file "$CARD/games/$family/keep"
  done
  while IFS= read -r name; do
    [ -n "$name" ] && write_file "$CARD/$name"
  done <<'EOF'
random.txt
.hidden
other.ini
_Arcade/a.mra
Atari2600_20260101.rbf
games/loose.bin
games/.hidden/a
games/ATARI2600/a.a26
games/SMS/sub/a.Gg
games/NEOGEO/gog-romsets.xml
scripts/old.sh
scripts/.manifest
scripts/.cache.tmp
scripts/.log
EOF
  ln -s "$BASE/outside" "$CARD/link"
  mkdir -p "$CARD/games"
  ln -s "$BASE/outside" "$CARD/games/link"
  mv "$CARD/MiSTer" "$CARD/mister"
  rm -f "$REMOTE/MiSTer"
  run_repo
  if [ "$RUN_RC" -ne 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "tidy first run failed"
    return
  fi
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    if [ ! -e "$CARD/$name" ]; then
      TEST_DETAIL="$RUN_OUT" fail "tidy removed kept file: $name"
      return
    fi
  done <<'EOF'
mister.ini
MiSTer_alt.ini
Saves/NES/a.sav
SaveStates/a.ss
Config/a.cfg
linux/a
Games/nes/a.nes
games/SMS/a.sms
SNES_20260101.rbf
scripts/.shuffle
scripts/.mgl
mister
menu.rbf
EOF
  for family in $FAMILIES; do
    if [ ! -e "$CARD/games/$family/keep" ]; then
      TEST_DETAIL="$RUN_OUT" fail "tidy removed games/$family/keep"
      return
    fi
  done
  for name in random.txt .hidden other.ini _Arcade/a.mra Atari2600_20260101.rbf \
      games/loose.bin games/.hidden/a games/ATARI2600/a.a26 \
      games/NEOGEO/gog-romsets.xml scripts/old.sh scripts/.manifest \
      scripts/.cache.tmp scripts/.log link games/link; do
    if [ -e "$CARD/$name" ] || [ -L "$CARD/$name" ]; then
      TEST_DETAIL="$RUN_OUT" fail "tidy kept dropped path: $name"
      return
    fi
  done
  if [ "$(cat "$OUTSIDE")" != "outside" ]; then
    fail "tidy changed outside file"
    return
  fi
  SNAP="$BASE/snap"
  snapshot_tree "$CARD" "$SNAP"
  run_repo
  if [ "$RUN_RC" -ne 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "tidy second run failed"
    return
  fi
  if [ "$RUN_OUT" != "$STEPS" ]; then
    TEST_DETAIL="$RUN_OUT" fail "tidy second run output is not stable steps"
    return
  fi
  AFTER="$BASE/after"
  snapshot_tree "$CARD" "$AFTER"
  if ! cmp -s "$SNAP" "$AFTER"; then
    TEST_DETAIL="$(diff "$SNAP" "$AFTER" | head -20)" fail "tidy second run changed tree"
    return
  fi
  pass "tidy keeps only allowed content and is stable"
)

test_cache_lists_playable_games_only() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    rel="${line%%|*}"
    write_file "$CARD/games/$rel"
  done <<'EOF'
Gameboy/a.GBC|
GBA/a.gba|
NES/a.fds|
SNES/a.sfc|
N64/a.z64|
SMS/a.sms|
SMS/b.GG|
SMS/sub/c.gg|
MegaDrive/a.md|
S32X/a.32x|
NGPC/a.ngc|
NGPC/b.ngp|
MegaCD/a.cue|
NeoGeo/a.neo|
NeoGeo-CD/a.chd|
TGFX16/a.pce|
TGFX16-CD/a.cue|
PSX/sub/a (Disc 1).chd|
Saturn/a.chd|
PSX/a (Disc 2).chd|
NES/.a.nes|
NES/a.txt|
PSX/a.bin|
EOF
  run_repo
  if [ "$RUN_RC" -ne 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "cache run failed"
  fi
  {
    printf '%s\t%s\n' "Gameboy/a.GBC" "Gameboy f 1 2"
    printf '%s\t%s\n' "GBA/a.gba" "GBA f 1 2"
    printf '%s\t%s\n' "NES/a.fds" "NES f 1 2"
    printf '%s\t%s\n' "SNES/a.sfc" "SNES f 0 2"
    printf '%s\t%s\n' "N64/a.z64" "N64 f 1 1"
    printf '%s\t%s\n' "SMS/a.sms" "SMS f 1 1"
    printf '%s\t%s\n' "SMS/b.GG" "SMS f 2 1"
    printf '%s\t%s\n' "SMS/sub/c.gg" "SMS f 2 1"
    printf '%s\t%s\n' "MegaDrive/a.md" "MegaDrive f 1 1"
    printf '%s\t%s\n' "S32X/a.32x" "S32X f 1 1"
    printf '%s\t%s\n' "NGPC/a.ngc" "NGPC f 1 1"
    printf '%s\t%s\n' "NGPC/b.ngp" "NGPC f 1 1"
    printf '%s\t%s\n' "MegaCD/a.cue" "MegaCD s 0 1"
    printf '%s\t%s\n' "NeoGeo/a.neo" "NeoGeo f 1 1"
    printf '%s\t%s\n' "NeoGeo-CD/a.chd" "NeoGeo s 1 1"
    printf '%s\t%s\n' "TGFX16/a.pce" "TurboGrafx16 f 0 1"
    printf '%s\t%s\n' "TGFX16-CD/a.cue" "TurboGrafx16 s 1 1"
    printf '%s\t%s\n' "PSX/sub/a (Disc 1).chd" "PSX s 0 1"
    printf '%s\t%s\n' "Saturn/a.chd" "Saturn s 0 1"
  } | sort > "$BASE/want"
  sort "$CARD/scripts/.cache" > "$BASE/got"
  if ! cmp -s "$BASE/want" "$BASE/got"; then
    TEST_DETAIL="$(diff "$BASE/want" "$BASE/got")" fail "cache mapping mismatch"
  fi
  for rel in SMS/b.GG SMS/sub/c.gg; do
    [ -f "$CARD/games/$rel" ] || fail "update removed Game Gear game: $rel"
  done
  pass "cache lists playable games only"
)

test_sync_installs_wanted_files_only() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  CORES="GBA Gameboy MegaCD MegaDrive N64 NeoGeo NES NGPC PSX S32X Saturn SMS SNES TurboGrafx16"
  write_file "$CARD/NES_20260101.rbf" "old"
  write_file "$CARD/nes_20260601.rbf" "old"
  for family in $CORES; do
    remote_new_file "_Console/${family}_20261016.rbf" >/dev/null
  done
  remote_new_file "_Console/NES_20250101.rbf" >/dev/null
  remote_new_file "MiSTer" >/dev/null
  remote_new_file "menu.rbf" >/dev/null
  remote_new_file "linux/a dir/A?B [C].txt" >/dev/null
  remote_new_file "games/NES/A #100% + & café.bin" >/dev/null
  remote_new_file "yc.txt" >/dev/null
  remote_new_file "_Console/Atari2600_20261016.rbf" >/dev/null
  remote_new_file "games/ATARI2600/a" >/dev/null
  remote_new_file "games/NEOGEO/gog-romsets.xml" >/dev/null
  dist_manifest "MiSTer" "menu.rbf" "linux/a dir/A?B [C].txt" \
    "games/NES/A #100% + & café.bin" "yc.txt" "_Console/Atari2600_20261016.rbf" \
    "games/ATARI2600/a" "games/NEOGEO/gog-romsets.xml" \
    "_Console/GBA_20261016.rbf" "_Console/Gameboy_20261016.rbf" \
    "_Console/MegaCD_20261016.rbf" "_Console/MegaDrive_20261016.rbf" \
    "_Console/N64_20261016.rbf" "_Console/NeoGeo_20261016.rbf" \
    "_Console/NES_20261016.rbf" "_Console/NGPC_20261016.rbf" \
    "_Console/PSX_20261016.rbf" "_Console/S32X_20261016.rbf" \
    "_Console/Saturn_20261016.rbf" "_Console/SMS_20261016.rbf" \
    "_Console/SNES_20261016.rbf" "_Console/TurboGrafx16_20261016.rbf" \
    "_Console/NES_20250101.rbf"
  remote_new_file "games/NEOGEO/a.rom" >/dev/null
  remote_new_file "games/GAMEBOY/b.rom" >/dev/null
  remote_new_file "saves/a" >/dev/null
  bios_manifest "games/NEOGEO/a.rom" "games/GAMEBOY/b.rom" "saves/a"
  run_repo
  if [ "$RUN_RC" -ne 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "sync run failed"
  fi
  for name in "MiSTer" "menu.rbf" "linux/a dir/A?B [C].txt" \
      "games/NES/A #100% + & café.bin" "games/NeoGeo/a.rom" "games/Gameboy/b.rom"; do
    if ! head -c 4 "$CARD/$name" | grep -q "new "; then
      TEST_DETAIL="$RUN_OUT" fail "wanted file not updated: $name"
    fi
  done
  case "$(ls "$CARD/games")" in
    *NeoGeo*) ;;
    *) TEST_DETAIL="$RUN_OUT" fail "games listing lacks NeoGeo" ;;
  esac
  for name in "yc.txt" "_Console/Atari2600_20261016.rbf" "games/ATARI2600/a" \
      "games/NEOGEO/gog-romsets.xml" "saves/a"; do
    if [ -e "$CARD/$name" ]; then
      TEST_DETAIL="$RUN_OUT" fail "unwanted file present: $name"
    fi
  done
  (cd "$CARD" && ls *_*.rbf 2>/dev/null | sort) > "$BASE/got_rbf"
  {
    for family in $CORES; do printf '%s_20261016.rbf\n' "$family"; done
  } | sort > "$BASE/want_rbf"
  if ! cmp -s "$BASE/want_rbf" "$BASE/got_rbf"; then
    TEST_DETAIL="$(diff "$BASE/want_rbf" "$BASE/got_rbf")" fail "core set mismatch"
  fi
  for name in shuffle.sh repeat.sh delete.sh; do
    script="$CARD/scripts/$name"
    if [ "$(cat "$script")" != "$(printf '#!/bin/bash\n# new %s\n' "$name")" ]; then
      TEST_DETAIL="$RUN_OUT" fail "script not updated: $name"
    fi
    if [ ! -x "$script" ]; then
      TEST_DETAIL="$RUN_OUT" fail "script not executable: $name"
    fi
  done
  if [ ! -x "$CARD/MiSTer" ]; then
    TEST_DETAIL="$RUN_OUT" fail "MiSTer not executable"
  fi
  pass "sync installs wanted files only"
)

test_new_updater_does_everything_in_one_run() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  sed 's/tidying card/tidying v2/' "$SOURCE/update.sh" > "$REMOTE/scripts/update.sh"
  write_file "$CARD/junk"
  run_card
  if [ "$RUN_RC" -ne 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "new updater run failed"
  fi
  expect_out "$(printf 'checking scripts\nupdated: scripts/delete.sh\nupdated: scripts/repeat.sh\nupdated: scripts/shuffle.sh\nupdated: scripts/update.sh\nchecking scripts\ntidying v2\nremoved: junk\nlisting games\nchecking system\nupdated: menu.rbf\nchecking cores\nchecking game files\nupdated: games/NES/boot0.rom\ndone')" "new updater output"
  if [ ! -x "$CARD/scripts/update.sh" ]; then
    fail "handed-over update.sh is not executable"
  fi
  run_card
  V2="$(printf '%s\n' "$STEPS" | sed 's/tidying card/tidying v2/')"
  if [ "$RUN_RC" -ne 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "second run failed"
  fi
  if [ "$RUN_OUT" != "$V2" ]; then
    TEST_DETAIL="$RUN_OUT" fail "second run output is not stable v2 steps"
  fi
  mkdir -p "$BASE/bin"
  printf '#!/bin/bash\nexit 127\n' > "$BASE/bin/cmp"
  chmod 755 "$BASE/bin/cmp"
  set +e
  RUN_OUT="$(PATH="$BASE/bin:$PATH" timeout 60 bash "$CARD/scripts/update.sh" 2>&1)"
  RUN_RC=$?
  set -e
  if [ "$RUN_RC" -ne 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "run without cmp failed"
  fi
  expect_out "$(printf 'checking scripts\nupdated: scripts/delete.sh\nupdated: scripts/repeat.sh\nupdated: scripts/shuffle.sh\nupdated: scripts/update.sh\nchecking scripts\nupdated: scripts/delete.sh\nupdated: scripts/repeat.sh\nupdated: scripts/shuffle.sh\nupdated: scripts/update.sh\ntidying v2\nlisting games\nchecking system\nchecking cores\nchecking game files\ndone')" "run without cmp output"
  pass "new updater does everything in one run"
)

test_failed_files_keep_their_originals() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  remote_new_file 'MiSTer' >/dev/null
  h_linux="$(remote_new_file 'linux/a')"
  h_core="$(remote_new_file '_Console/NES_20261016.rbf')"
  h_a="$(remote_new_file 'games/NES/a')"
  remote_new_file 'games/NES/b' >/dev/null
  rm -f "$REMOTE/linux/a" "$REMOTE/_Console/NES_20261016.rbf"
  {
    printf '{"base_files_url":"file://%s/","files":' "$REMOTE"
    printf '{"MiSTer":{"hash":"%s"},' "00000000000000000000000000000000"
    printf '"linux/a":{"hash":"%s"},' "$h_linux"
    printf '"_Console/NES_20261016.rbf":{"hash":"%s"},' "$h_core"
    printf '"games/NES/a":{"hash":"%s"},' "$h_a"
    printf '"games/NES/b":{"hash":""}}}' 
  } > "$REMOTE/db.json"
  (cd "$REMOTE" && zip -q -j dist.zip db.json)
  rm -f "$REMOTE/db.json"
  remote_new_file "games/NES/boot0.rom" >/dev/null
  bios_manifest "games/NES/boot0.rom"
  for name in MiSTer linux/a NES_20260101.rbf games/NES/b scripts/delete.sh scripts/update.sh; do
    write_file "$CARD/$name" "old"
  done
  rm -f "$REMOTE/scripts/delete.sh"
  printf '<!DOCTYPE html>\n<html>login</html>\n' > "$REMOTE/scripts/update.sh"
  run_repo
  if [ "$RUN_RC" -eq 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "failed-files run unexpectedly succeeded"
  fi
  expect_out "$(printf 'checking scripts\nfailed: scripts/delete.sh\nupdated: scripts/repeat.sh\nupdated: scripts/shuffle.sh\nfailed: scripts/update.sh\ntidying card\nlisting games\nchecking system\nfailed: MiSTer\nfailed: linux/a\nchecking cores\nfailed: NES_20261016.rbf\nchecking game files\nupdated: games/NES/a\nfailed: games/NES/b\nupdated: games/NES/boot0.rom\n6 failed')" "failed-files output"
  for name in MiSTer linux/a NES_20260101.rbf games/NES/b scripts/delete.sh scripts/update.sh; do
    if [ "$(cat "$CARD/$name")" != "old" ]; then
      TEST_DETAIL="$RUN_OUT" fail "original not preserved: $name"
    fi
  done
  if [ ! -f "$CARD/games/NES/a" ]; then
    TEST_DETAIL="$RUN_OUT" fail "good download missing: games/NES/a"
  fi
  if [ -n "$(find "$CARD" -name '.tmp.*')" ]; then
    TEST_DETAIL="$(find "$CARD" -name '.tmp.*')" fail "leftover .tmp files"
  fi
  pass "failed files keep their originals"
)

test_unsafe_manifest_paths_are_refused() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  write_file "$CARD/saves/keep" "save"
  mkdir -p "$CARD/linux"
  ln -s "$BASE/outside" "$CARD/linux/link"
  write_file "$REMOTE/bad" "bad"
  h_bad="$(md5sum "$REMOTE/bad" | cut -d' ' -f1)"
  {
    printf '{"base_files_url":"file://%s/","files":' "$REMOTE"
    printf '{"games/NES/../../saves/keep":{"hash":"%s"},' "$h_bad"
    printf '"linux/../../outside/keep.nes":{"hash":"%s"},' "$h_bad"
    printf '"linux/link/keep.nes":{"hash":"%s"}}}' "$h_bad"
  } > "$REMOTE/db.json"
  (cd "$REMOTE" && zip -q -j dist.zip db.json)
  rm -f "$REMOTE/db.json"
  remote_new_file "games/NES/boot0.rom" >/dev/null
  bios_manifest "games/NES/boot0.rom"
  run_repo
  if [ "$RUN_RC" -eq 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "unsafe-paths run unexpectedly succeeded"
  fi
  expect_out "$(printf 'checking scripts\nupdated: scripts/delete.sh\nupdated: scripts/repeat.sh\nupdated: scripts/shuffle.sh\ntidying card\nlisting games\nchecking system\nfailed: linux/../../outside/keep.nes (unsafe path)\nfailed: linux/link/keep.nes (unsafe path)\nchecking cores\nchecking game files\nfailed: games/NES/../../saves/keep (unsafe path)\nupdated: games/NES/boot0.rom\n3 failed')" "unsafe-paths output"
  if [ "$(cat "$CARD/saves/keep")" != "save" ]; then
    fail "save file changed by unsafe run"
  fi
  if [ "$(cat "$OUTSIDE")" != "outside" ]; then
    fail "outside file changed by unsafe run"
  fi
  pass "unsafe manifest paths are refused"
)

test_bad_manifests_block_content_but_not_scripts_or_cache() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  write_file "$CARD/games/NES/a.nes"
  for kind in dist bios; do
    for i in 1 2 3 4 5 6; do
      manifest_defaults
      case "$i" in
        1) TEXT='' ;;
        2) TEXT='{' ;;
        3) TEXT='{}' ;;
        4) TEXT='[]' ;;
        5) TEXT='{"files":{}}' ;;
        6) TEXT='__MISSING__' ;;
      esac
      if [ "$kind" = "dist" ]; then
        if [ "$TEXT" = "__MISSING__" ]; then
          rm -f "$REMOTE/dist.zip"
        else
          printf '%s' "$TEXT" > "$REMOTE/db.json"
          (cd "$REMOTE" && zip -q -j dist.zip db.json)
          rm -f "$REMOTE/db.json"
        fi
      else
        if [ "$TEXT" = "__MISSING__" ]; then
          rm -f "$REMOTE/bios.json"
        else
          printf '%s' "$TEXT" > "$REMOTE/bios.json"
        fi
      fi
      rm -f "$CARD/scripts/.cache" "$CARD/scripts/update.sh"
      run_repo
      ctx="kind=$kind case=$i"
      if [ "$RUN_RC" -eq 0 ]; then
        TEST_DETAIL="$RUN_OUT" fail "bad manifest accepted ($ctx)"
      fi
      RUN_OUT="$(printf '%s\n' "$RUN_OUT" | sed -n '/^tidying/,$p')" expect_out "$(printf 'tidying card\nlisting games\nchecking system\nfailed: file lists')" "bad manifest output ($ctx)"
      if [ "$(cat "$CARD/MiSTer")" != "old" ]; then
        TEST_DETAIL="$RUN_OUT" fail "MiSTer changed under bad manifest ($ctx)"
      fi
      if [ ! -f "$CARD/scripts/update.sh" ]; then
        TEST_DETAIL="$RUN_OUT" fail "update.sh not restored ($ctx)"
      fi
      if [ "$(cat "$CARD/scripts/.cache")" != "$(printf 'NES/a.nes\tNES f 1 2')" ]; then
        TEST_DETAIL="got: $(cat "$CARD/scripts/.cache")" fail "cache wrong under bad manifest ($ctx)"
      fi
    done
  done
  pass "bad manifests block content but not scripts or cache"
)

# Launch helpers: the fixture scripts write load commands to $COMMAND.
run_shuffle() {
  set +e
  RUN_OUT="$(timeout 60 bash "$CARD/scripts/shuffle.sh" 2>&1)"
  RUN_RC=$?
  set -e
}

run_repeat() {
  set +e
  RUN_OUT="$(timeout 60 bash "$CARD/scripts/repeat.sh" 2>&1)"
  RUN_RC=$?
  set -e
}

run_delete() {
  set +e
  RUN_OUT="$(timeout 60 bash "$CARD/scripts/delete.sh" 2>&1)"
  RUN_RC=$?
  set -e
}

write_cache() {
  : > "$CARD/scripts/.cache"
  for n in "$@"; do
    printf '%s\tNES f 1 2\n' "$n" >> "$CARD/scripts/.cache"
  done
}

# played: .mgl path attribute with XML entities decoded.
played() {
  sed -n 's/.*path="\([^"]*\)".*/\1/p' "$CARD/scripts/.mgl" |
    sed -e 's/&quot;/"/g' -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g'
}

test_shuffle_plays_every_existing_game_before_repeating() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  : > "$BASE/games"
  for i in 0 1 2 3 4 5; do
    write_file "$CARD/games/NES/$i.nes"
    printf '%s\n' "$CARD/games/NES/$i.nes" >> "$BASE/games"
  done
  write_cache NES/0.nes NES/1.nes NES/2.nes NES/3.nes NES/4.nes NES/5.nes NES/missing.nes
  : > "$BASE/picks"
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    run_shuffle
    if [ "$RUN_RC" -ne 0 ]; then
      TEST_DETAIL="$RUN_OUT" fail "shuffle run failed"
    fi
    played >> "$BASE/picks"
  done
  sort "$BASE/games" > "$BASE/want"
  head -6 "$BASE/picks" | sort > "$BASE/got1"
  tail -6 "$BASE/picks" | sort > "$BASE/got2"
  cmp -s "$BASE/want" "$BASE/got1" || { TEST_DETAIL="$(diff "$BASE/want" "$BASE/got1")" fail "first cycle is not every game"; }
  cmp -s "$BASE/want" "$BASE/got2" || { TEST_DETAIL="$(diff "$BASE/want" "$BASE/got2")" fail "second cycle is not every game"; }
  attrs="$(cat "$CARD/scripts/.mgl")"
  case "$attrs" in
    *'type="f"'*) ;;
    *) TEST_DETAIL="$attrs" fail "mgl launch type is not f" ;;
  esac
  case "$attrs" in
    *'index="1"'*) ;;
    *) TEST_DETAIL="$attrs" fail "mgl launch index is not 1" ;;
  esac
  case "$attrs" in
    *'delay="2"'*) ;;
    *) TEST_DETAIL="$attrs" fail "mgl launch delay is not 2" ;;
  esac
  : > "$COMMAND"
  write_cache NES/missing.nes
  run_shuffle
  if [ "$RUN_RC" -eq 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "shuffle with only missing games succeeded"
  fi
  if [ -n "$(cat "$COMMAND")" ]; then
    fail "shuffle with only missing games wrote a command"
  fi
  pass "shuffle plays every existing game before repeating"
)

test_shuffle_repeat_delete_handle_odd_names() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  printf 'load_core %s\n' "$CARD/scripts/.mgl" > "$BASE/want_load"
  for name in 'NES/A [x] & B.nes' 'NES/sub/A "quoted" <B>.nes' 'NES/ $(x) &lt; &amp;.nes'; do
    target="$CARD/games/$name"
    decoy="$CARD/games/NES/keep.nes"
    write_file "$target"
    write_file "$decoy"
    write_cache "$name"
    run_shuffle
    if [ "$RUN_RC" -ne 0 ]; then
      TEST_DETAIL="$RUN_OUT" fail "shuffle failed for odd name: $name"
    fi
    if [ "$(played)" != "$target" ]; then
      TEST_DETAIL="got: $(played)" fail "shuffle picked wrong file for odd name: $name"
    fi
    : > "$COMMAND"
    run_repeat
    if [ "$RUN_RC" -ne 0 ]; then
      TEST_DETAIL="$RUN_OUT" fail "repeat failed for odd name: $name"
    fi
    if ! cmp -s "$COMMAND" "$BASE/want_load"; then
      TEST_DETAIL="$(diff "$BASE/want_load" "$COMMAND")" fail "repeat command wrong for odd name: $name"
    fi
    run_delete
    if [ "$RUN_RC" -ne 0 ]; then
      TEST_DETAIL="$RUN_OUT" fail "delete failed for odd name: $name"
    fi
    if [ -e "$target" ]; then
      fail "delete kept odd target: $name"
    fi
    if [ ! -e "$decoy" ]; then
      fail "delete removed decoy for odd name: $name"
    fi
    run_repeat
    if [ "$RUN_RC" -eq 0 ]; then
      TEST_DETAIL="$RUN_OUT" fail "repeat succeeded after delete for odd name: $name"
    fi
  done
  pass "shuffle repeat delete handle odd names"
)

test_other_families_launch_and_delete() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  printf 'load_core %s\n' "$CARD/scripts/.mgl" > "$BASE/want_load"
  while IFS='|' read -r rel core type index delay; do
    write_file "$CARD/games/$rel"
    printf '%s\t%s %s %s %s\n' "$rel" "$core" "$type" "$index" "$delay" > "$CARD/scripts/.cache"
    : > "$CARD/scripts/.shuffle"
    run_shuffle
    expect_out "playing: $rel" "shuffle output for $rel"
    printf '<mistergamedescription>\n  <rbf>%s</rbf>\n  <file delay="%s" type="%s" index="%s" path="%s"/>\n</mistergamedescription>\n' \
      "$core" "$delay" "$type" "$index" "$CARD/games/$rel" > "$BASE/want_mgl"
    cmp -s "$BASE/want_mgl" "$CARD/scripts/.mgl" ||
      { TEST_DETAIL="$(diff "$BASE/want_mgl" "$CARD/scripts/.mgl")" fail "mgl wrong for $rel"; }
    : > "$COMMAND"
    run_repeat
    cmp -s "$BASE/want_load" "$COMMAND" || { TEST_DETAIL="$RUN_OUT" fail "repeat command wrong for $rel"; }
    run_delete
    [ "$RUN_RC" -eq 0 ] || { TEST_DETAIL="$RUN_OUT" fail "delete failed for $rel"; }
    [ ! -e "$CARD/games/$rel" ] || fail "delete kept $rel"
    [ ! -e "$CARD/scripts/.mgl" ] || fail "delete kept .mgl for $rel"
  done <<'EOF2'
SMS/a.gg|SMS|f|2|1
NGPC/a.ngc|NGPC|f|1|1
S32X/a.32x|S32X|f|1|1
EOF2
  pass "other families launch and delete"
)

write_mgl() {
  printf '<file path="%s"/>' "$1" > "$CARD/scripts/.mgl"
}

test_delete_removes_all_discs_and_tracks_only() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  : > "$BASE/gone"
  : > "$BASE/keep"
  for n in 1 2; do
    cue="$CARD/games/PSX/RPG (Disc $n).cue"
    write_file "$cue"
    printf '%s\n' "$cue" >> "$BASE/gone"
    for t in 1 2; do
      track="$CARD/games/PSX/RPG (Disc $n) (Track $t).bin"
      write_file "$track"
      printf '%s\n' "$track" >> "$BASE/gone"
    done
    {
      printf 'FILE "RPG (Disc %s) (Track 1).bin" BINARY\r\n' "$n"
      printf 'FILE "RPG (Disc %s) (Track 2).bin" BINARY\r\n' "$n"
      printf 'FILE "../../saves/a.sav" BINARY'
    } > "$cue"
  done
  write_file "$CARD/games/PSX/RPG 2 (Disc 1).cue"
  printf '%s\n' "$CARD/games/PSX/RPG 2 (Disc 1).cue" >> "$BASE/keep"
  write_file "$CARD/games/PSX/RPG 2 (Disc 1).bin"
  printf '%s\n' "$CARD/games/PSX/RPG 2 (Disc 1).bin" >> "$BASE/keep"
  write_file "$CARD/games/PSX/Other.chd"
  printf '%s\n' "$CARD/games/PSX/Other.chd" >> "$BASE/keep"
  write_file "$CARD/saves/a.sav"
  printf '%s\n' "$CARD/saves/a.sav" >> "$BASE/keep"
  write_mgl "$CARD/games/PSX/RPG (Disc 1).cue"
  run_delete
  if [ "$RUN_RC" -ne 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "delete run failed"
  fi
  while IFS= read -r p; do
    if [ -e "$p" ]; then
      TEST_DETAIL="$RUN_OUT" fail "delete kept target: $p"
    fi
  done < "$BASE/gone"
  while IFS= read -r p; do
    if [ ! -e "$p" ]; then
      TEST_DETAIL="$RUN_OUT" fail "delete removed kept file: $p"
    fi
  done < "$BASE/keep"
  pass "delete removes all discs and tracks only"
)

test_delete_refuses_anything_outside_games() (
  BASE=""; CARD=""; REMOTE=""
  trap 'rm -rf "${BASE:-}"' EXIT
  setup_fixture
  mkdir -p "$CARD/games"
  ln -s "$BASE/outside" "$CARD/games/link"
  ln -s "$OUTSIDE" "$CARD/games/link.nes"
  save="$CARD/saves/a.sav"
  write_file "$save"
  sibling="$CARD/games2/a.nes"
  write_file "$sibling"
  i=0
  for path in "" "$CARD/games" "$OUTSIDE" "$save" "$sibling" \
      "$CARD/games/../saves/a.sav" "$CARD/games/link/keep.nes" "$CARD/games/link.nes"; do
    i=$((i + 1))
    write_mgl "$path"
    run_delete
    if [ "$RUN_RC" -eq 0 ]; then
      TEST_DETAIL="$RUN_OUT" fail "delete accepted outside path #$i: [$path]"
    fi
    for p in "$save" "$sibling" "$OUTSIDE"; do
      if [ ! -e "$p" ]; then
        fail "delete removed protected file for outside path #$i: [$path]"
      fi
    done
    if [ ! -L "$CARD/games/link.nes" ]; then
      fail "delete removed link.nes for outside path #$i"
    fi
  done
  pass "delete refuses anything outside games"
)

test_update_killed_at_any_step_recovers() (
  BASE=""; CARD=""; REMOTE=""
  trap '/bin/rm -rf "${BASE:-}"' EXIT
  setup_fixture
  remote_new_file "MiSTer" >/dev/null
  remote_new_file "menu.rbf" >/dev/null
  remote_new_file "_Console/NES_20261016.rbf" >/dev/null
  dist_manifest "MiSTer" "menu.rbf" "_Console/NES_20261016.rbf"
  remote_new_file "games/NES/boot0.rom" >/dev/null
  bios_manifest "games/NES/boot0.rom"
  write_file "$CARD/Saves/a.sav"
  write_file "$CARD/SaveStates/a.ss"
  write_file "$CARD/Config/a.cfg"
  write_file "$CARD/Games/nes/a.nes"
  write_file "$CARD/NES_20260101.rbf"
  write_file "$CARD/junk"
  write_file "$CARD/_Arcade/a.mra"
  START="$BASE/start"
  /bin/rm -rf "$START"
  /bin/cp -R "$CARD" "$START"
  # Wrapped tools count their calls in STEP_DIR and kill the updater at call KILL_AT.
  mkdir -p "$BASE/bin"
  for tool in curl mv rm; do
    real="$(command -v "$tool")"
    cat > "$BASE/bin/$tool" <<EOF
#!/bin/bash
"$real" "\$@"
rc=\$?
echo >> "\$STEP_DIR/count"
if [ -n "\${KILL_AT:-}" ] && [ "\$(wc -l < "\$STEP_DIR/count")" -ge "\$KILL_AT" ]; then
  kill -9 "\$(cat "\$STEP_DIR/pid")" 2>/dev/null || true
fi
exit \$rc
EOF
    chmod 755 "$BASE/bin/$tool"
  done
  export STEP_DIR="$BASE"
  : > "$STEP_DIR/count"
  PATH="$BASE/bin:$PATH" run_repo
  if [ "$RUN_RC" -ne 0 ]; then
    TEST_DETAIL="$RUN_OUT" fail "initial clean run failed"
  fi
  snapshot_tree "$CARD" "$BASE/final"
  steps=$(($(wc -l < "$BASE/count")))
  if [ "$steps" -le 10 ] || [ "$steps" -ge 99 ]; then
    fail "clean run made $steps tool calls, want 10 < calls < 99"
  fi
  # One kill per tool call, each on its own copy of the card, all at once.
  pids=""
  step=0
  while [ "$step" -lt "$steps" ]; do
    step=$((step + 1))
    (
      STEP_DIR="$BASE/step$step"
      CARD="$STEP_DIR/card"
      mkdir "$STEP_DIR"
      /bin/cp -R "$START" "$CARD"
      : > "$STEP_DIR/count"
      KILL_AT="$step" PATH="$BASE/bin:$PATH" \
        bash -c 'echo $$ > "$STEP_DIR/pid"; exec bash "$0" "$1"' \
        "$SOURCE/update.sh" "$CARD" > "$STEP_DIR/out" 2>&1 || :
      for f in saves/a.sav savestates/a.ss config/a.cfg games/NES/a.nes; do
        if [ ! -e "$CARD/$f" ]; then
          TEST_DETAIL="$(cat "$STEP_DIR/out")" fail "step $step lost $f"
        fi
      done
      content="$(cat "$CARD/MiSTer")"
      if [ "$content" != "old" ] && [ "$content" != "new MiSTer" ]; then
        TEST_DETAIL="$content" fail "step $step MiSTer is neither old nor new"
      fi
      if [ -z "$(ls "$CARD"/NES_*.rbf 2>/dev/null)" ]; then
        TEST_DETAIL="$(cat "$STEP_DIR/out")" fail "step $step has no NES core"
      fi
      run_repo
      if [ "$RUN_RC" -ne 0 ]; then
        TEST_DETAIL="$RUN_OUT" fail "step $step recovery run failed"
      fi
      snapshot_tree "$CARD" "$STEP_DIR/after"
      if ! cmp -s "$BASE/final" "$STEP_DIR/after"; then
        TEST_DETAIL="$(diff "$BASE/final" "$STEP_DIR/after" | head -20)" fail "step $step recovery differs"
      fi
    ) &
    pids="$pids $!"
  done
  for pid in $pids; do
    wait "$pid" || fail "kill sweep failed"
  done
  pass "update killed at any step recovers"
)

# Each test builds its own temp card, so they all run at once.
RESULTS="$(mktemp -d "${TMPDIR:-/tmp}/mister-tidy-results-XXXXXX")"
trap 'rm -rf "$RESULTS"' EXIT
TESTS="$(declare -F | sed -n 's/^declare -f \(test_.*\)$/\1/p')"
for t in $TESTS; do
  { "$t" > "$RESULTS/$t" 2>&1 || : > "$RESULTS/$t.failed"; } &
done
wait
PASS=0
FAIL=0
for t in $TESTS; do
  cat "$RESULTS/$t"
  if [ -e "$RESULTS/$t.failed" ]; then
    FAIL=$((FAIL + 1))
  else
    PASS=$((PASS + 1))
  fi
done

echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
