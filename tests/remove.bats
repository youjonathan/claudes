#!/usr/bin/env bats
# `claudes remove` and `add`: the list of instances, and --purge. HOME is a temp folder and `ps`, `kill`,
# `date`, `sleep`, `open` and `killall` are stubs on PATH; no real process, app or Library folder is touched.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR"
  export HOME="$T/home"
  export CLAUDES_APP_SRC="$T/Applications/Claude.app" CLAUDES_APPS_DIR="$T/Applications"
  export CLAUDES_SUPPORT_DIR="$HOME/Library/Application Support"
  export CLAUDES_CONFIG="$T/instances" CLAUDES_STOP_TIMEOUT=0
  APP="$CLAUDES_APP_SRC"; SUP="$CLAUDES_SUPPORT_DIR"
  export PSFIX="$T/ps.txt" STUCK="$T/stuck.txt" CLK="$T/clock"   # process table, pids that will not die, fake clock
  echo "1 0 /sbin/launchd" > "$PSFIX"; : > "$STUCK"; echo 1000 > "$CLK"
  mkdir -p "$T/bin" "$SUP" "$CLAUDES_APPS_DIR"

  # the ps stub drops the PPID column when asked for pid and command only
  cat > "$T/bin/ps" <<'STUB'
#!/bin/bash
case "$*" in *ppid*) cat "$PSFIX";; *) awk '{ $2 = ""; print }' "$PSFIX";; esac
STUB
  cat > "$T/bin/kill" <<'STUB'
#!/bin/bash
grep -qx "$2" "$STUCK" && exit 0
awk -v p="$2" '$1 != p' "$PSFIX" > "$PSFIX.new"; mv "$PSFIX.new" "$PSFIX"
STUB
  cat > "$T/bin/date" <<'STUB'
#!/bin/bash
n=$(( $(cat "$CLK") + 1 )); echo "$n" > "$CLK"; echo "$n"
STUB
  for s in sleep open killall; do printf '#!/bin/bash\n' > "$T/bin/$s"; done
  chmod +x "$T/bin/"*
  export PATH="$T/bin:$PATH"
}

HEADER='# suffix\tcolor\tprofile-dir\n# my note: . and A.B are letters too\n\n'
rows() { # FILE ROW... — header, comments and the given rows, byte for byte
  local f="$1" r; shift
  printf "$HEADER" > "$f"
  for r in "$@"; do printf '%b\n' "$r" >> "$f"; done
}

# the repo with a stand-in for build_instance, so `add` builds nothing
fake_build_repo() {
  mkdir -p "$T/repo"; cp -R "$REPO/bin" "$REPO/lib" "$T/repo/"
  echo 'build_instance() { echo "built $1"; }' > "$T/repo/lib/instance.sh"
}

# an account W with a launcher and a data folder
account_w() {
  rows "$CLAUDES_CONFIG" 'W\tred\tClaude-Acct-W' 'B\tblue\tClaude-Acct-B'
  mkdir -p "$CLAUDES_APPS_DIR/Claude W.app" "$SUP/Claude-Acct-W"
  echo login > "$SUP/Claude-Acct-W/Cookies"
}
main_proc() { echo "$1 1 $APP/Contents/MacOS/Claude --user-data-dir=$SUP/Claude-Acct-W" >> "$PSFIX"; }
assert_untouched() {
  [ -f "$SUP/Claude-Acct-W/Cookies" ]
  [ -d "$CLAUDES_APPS_DIR/Claude W.app" ]
  grep -q '^W' "$CLAUDES_CONFIG"
}
assert_purged() {
  [ ! -e "$SUP/Claude-Acct-W" ]
  [ ! -e "$CLAUDES_APPS_DIR/Claude W.app" ]
  rows "$T/want" 'B\tblue\tClaude-Acct-B'
  cmp "$T/want" "$CLAUDES_CONFIG"
}

@test "remove with a dot as the letter drops only that row, keeping header, comments and one-letter rows" {
  rows "$CLAUDES_CONFIG" 'W\tred\tClaude-Acct-W' '.\tgreen\tClaude-Acct-dot' '  B   blue   Claude-Acct-B  '
  run "$REPO/bin/claudes" remove .
  [ "$status" -eq 0 ]
  rows "$T/want" 'W\tred\tClaude-Acct-W' '  B   blue   Claude-Acct-B  '
  cmp "$T/want" "$CLAUDES_CONFIG"
}

@test "remove A.B leaves A-B alone" {
  rows "$CLAUDES_CONFIG" 'A-B\tred\tClaude-Acct-1' 'A.B\tblue\tClaude-Acct-2' 'AxB\tgreen\tClaude-Acct-3'
  run "$REPO/bin/claudes" remove A.B
  [ "$status" -eq 0 ]
  rows "$T/want" 'A-B\tred\tClaude-Acct-1' 'AxB\tgreen\tClaude-Acct-3'
  cmp "$T/want" "$CLAUDES_CONFIG"
}

@test "add with a dot as the letter adds its row and keeps every other line" {
  fake_build_repo
  rows "$CLAUDES_CONFIG" 'W\tred\tClaude-Acct-W' 'B\tblue\tClaude-Acct-B'
  run "$T/repo/bin/claudes" add . green
  [ "$status" -eq 0 ]
  rows "$T/want" 'W\tred\tClaude-Acct-W' 'B\tblue\tClaude-Acct-B' '.\tgreen\tClaude-Acct-.'
  cmp "$T/want" "$CLAUDES_CONFIG"
}

@test "add A.B leaves A-B alone, and add still replaces its own row in either case" {
  fake_build_repo
  rows "$CLAUDES_CONFIG" 'A-B\tred\tClaude-Acct-1' 'w\tred\tClaude-Acct-W'
  "$T/repo/bin/claudes" add A.B blue
  "$T/repo/bin/claudes" add W teal Claude-Acct-W
  rows "$T/want" 'A-B\tred\tClaude-Acct-1' 'A.B\tblue\tClaude-Acct-A.B' 'W\tteal\tClaude-Acct-W'
  cmp "$T/want" "$CLAUDES_CONFIG"
}

@test "purge is refused while the app will not quit, and nothing is deleted" {
  account_w; main_proc 100; echo 100 >> "$STUCK"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  [[ "$output" == *"still using the data folder of Claude W (process ID 100), so nothing was deleted"* ]]
  [[ "$output" == *"claudes remove W --purge"* ]]
  assert_untouched
}

@test "purge is refused when a second copy still runs on the folder" {
  account_w; main_proc 100; main_proc 200; echo 200 >> "$STUCK"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  [[ "$output" == *"process ID 200"* ]]
  assert_untouched
}

@test "purge is refused when another program still runs from inside the folder" {
  account_w
  echo "300 1 $SUP/Claude-Acct-W/claude-code/2.0/claude --resume" >> "$PSFIX"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  assert_untouched
}

@test "purge is refused when an old full-copy clone still has the folder open" {
  account_w
  echo "400 1 $CLAUDES_APPS_DIR/Claude W.app/Contents/MacOS/Claude-bin --user-data-dir=$SUP/Claude-Acct-W" >> "$PSFIX"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  assert_untouched
}

@test "purge is refused when the process list cannot be read" {
  account_w
  printf '#!/bin/bash\nexit 1\n' > "$T/bin/ps"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  assert_untouched
}

@test "purge deletes data, launcher and row when nothing runs; a similar folder name does not block it" {
  account_w
  echo "500 1 $APP/Contents/MacOS/Claude --user-data-dir=$SUP/Claude-Acct-W2" >> "$PSFIX"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -eq 0 ]
  [[ "$output" == *"purged profile: Claude-Acct-W"* ]]
  assert_purged
}

@test "purge quits every copy that will quit, then deletes" {
  account_w; main_proc 100; main_proc 200
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -eq 0 ]
  [ "$(cat "$PSFIX")" = "1 0 /sbin/launchd" ]
  assert_purged
}

@test "after a refused purge, the same command finishes the job once the app has quit" {
  account_w; main_proc 100; echo 100 >> "$STUCK"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  assert_untouched
  echo "1 0 /sbin/launchd" > "$PSFIX"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -eq 0 ]
  assert_purged
}

@test "remove without --purge still removes launcher and row when the app will not quit, keeping the data" {
  account_w; main_proc 100; echo 100 >> "$STUCK"
  run "$REPO/bin/claudes" remove W
  [ "$status" -eq 0 ]
  [[ "$output" == *"would not quit"* ]]
  [ ! -e "$CLAUDES_APPS_DIR/Claude W.app" ]
  [ -f "$SUP/Claude-Acct-W/Cookies" ]
  ! grep -q '^W' "$CLAUDES_CONFIG"
}

@test "purge is refused when another row uses the same folder, in any case, and nothing is stopped" {
  account_w; main_proc 100
  printf 'P\tblue\tclaude-acct-w\n' >> "$CLAUDES_CONFIG"; cp "$CLAUDES_CONFIG" "$T/before"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  [[ "$output" == *"is also used by P, so nothing was changed"* ]]
  assert_untouched
  cmp "$T/before" "$CLAUDES_CONFIG"
  grep -q '^100 ' "$PSFIX"
}

@test "purge needs exactly one row, with three fields and a safe folder name" {
  [[ "$HOME" == "$BATS_TEST_TMPDIR"/* ]]
  account_w; main_proc 100
  mkdir -p "$HOME/Library/Keep" "$SUP/My" "$SUP/Other"
  local bad
  for bad in 'W\tred\t/' 'W\tred\t../Keep' 'W\tred\tMy Work' 'W\tred\t..' 'W\tred' \
             'W\tred\tClaude-Acct-W\nw\tred\tOther' 'B\tblue\tClaude-Acct-B'; do
    printf '%b\n' "$bad" > "$CLAUDES_CONFIG"; cp "$CLAUDES_CONFIG" "$T/before"
    run "$REPO/bin/claudes" remove W --purge
    echo "row: $bad -> $status $output"
    [ "$status" -ne 0 ]
    [[ "$output" == *ERROR* ]]
    [ -f "$SUP/Claude-Acct-W/Cookies" ]
    [ -d "$CLAUDES_APPS_DIR/Claude W.app" ]
    [ -d "$HOME/Library/Keep" ] && [ -d "$SUP/My" ] && [ -d "$SUP/Other" ]
    cmp "$T/before" "$CLAUDES_CONFIG"
    grep -q '^100 ' "$PSFIX"
  done
}

@test "a delete that stops half way leaves nothing to open on, and the same command finishes it" {
  account_w; echo history > "$SUP/Claude-Acct-W/History"
  # rm removes one file of the account's folder and then fails, once
  cat > "$T/bin/rm" <<'STUB'
#!/bin/bash
last="${@: -1}"
case "$last" in *Claude-Acct-W*)
  if [ -e "$last/Cookies" ] && [ ! -e "$HOME/broke" ]; then : > "$HOME/broke"; /bin/rm "$last/Cookies"; exit 1; fi;;
esac
exec /bin/rm "$@"
STUB
  chmod +x "$T/bin/rm"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  [ -e "$HOME/broke" ]
  [ ! -e "$SUP/Claude-Acct-W" ]
  [ ! -e "$CLAUDES_APPS_DIR/Claude W.app" ]
  grep -q '^W' "$CLAUDES_CONFIG"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -eq 0 ]
  assert_purged
  [ -z "$(ls "$SUP")" ]
}

@test "a copy that opens just before the delete gets the folder back and nothing is deleted" {
  account_w
  cat > "$T/bin/mv" <<'STUB'
#!/bin/bash
/bin/mv "$@"
case "$1" in */Claude-Acct-W) echo "600 1 $CLAUDES_APP_SRC/Contents/MacOS/Claude --user-data-dir=$1" >> "$PSFIX";; esac
STUB
  chmod +x "$T/bin/mv"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  [[ "$output" == *"process ID 600"* ]]
  assert_untouched
}

@test "purge waits a few seconds for a helper that is still closing" {
  account_w
  echo "700 1 $SUP/Claude-Acct-W/helper" >> "$PSFIX"
  cat > "$T/bin/sleep" <<'STUB'
#!/bin/bash
echo x >> "$HOME/sleeps"
if [ "$(grep -c x "$HOME/sleeps")" -ge 3 ]; then echo "1 0 /sbin/launchd" > "$PSFIX"; fi
STUB
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -eq 0 ]
  assert_purged
}

@test "a copy that opens and makes a new folder just before the delete: the old data is kept and the message says where" {
  account_w
  cat > "$T/bin/mv" <<'STUB'
#!/bin/bash
/bin/mv "$@"
case "$1" in */Claude-Acct-W) mkdir "$1"; echo "600 1 $CLAUDES_APP_SRC/Contents/MacOS/Claude --user-data-dir=$1" >> "$PSFIX";; esac
STUB
  chmod +x "$T/bin/mv"
  run "$REPO/bin/claudes" remove W --purge
  [ "$status" -ne 0 ]
  [[ "$output" == *"old data is kept in "*"Claude-Acct-W~purging"* ]]
  [ -n "$(ls -A "$HOME/Library/Application Support/Claude-Acct-W~purging")" ]
}
