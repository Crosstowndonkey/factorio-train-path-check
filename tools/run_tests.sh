#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/tools/engine.sh"
if [[ ${1:-} == both ]]; then
  status=0
  # The two versions share nothing, so they run side by side; each one's output is printed whole.
  logs="$(mktemp -d "${TMPDIR:-/tmp}/train-path-both.XXXXXXXX")"
  trap 'rm -rf -- "$logs"' EXIT
  CHECK_UPGRADE=1 FACTORIO_VERSION=2.0 "$0" > "$logs/2.0" 2>&1 & old=$!
  FACTORIO_VERSION=2.1 "$0" > "$logs/2.1" 2>&1 & new=$!
  wait "$old" || status=1
  wait "$new" || status=1
  cat "$logs/2.0" "$logs/2.1"
  exit "$status"
fi
export FACTORIO_VERSION="${FACTORIO_VERSION:-2.1}"
if [[ ${1:-} == elevator ]]; then
  shift
  exec python3 -B "$(dirname "$0")/elevator_tests.py" "$@"
fi
if [[ ${1:-} == compat ]]; then
  shift
  exec python3 -B "$(dirname "$0")/compat_matrix.py" "$@"
fi
select_engine "$FACTORIO_VERSION" "${1:-${FACTORIO:-}}"
factorio="$engine"
work="$(mktemp -d "${TMPDIR:-/tmp}/train-path-tests.XXXXXXXX")"
trap 'if [[ ${KEEP:-} == "" ]]; then rm -rf -- "$work"; fi' EXIT
echo "Factorio $FACTORIO_VERSION test scratch directory $work"

fixture_metadata() {
  if [[ "$FACTORIO_VERSION" == 2.0 ]]; then
    sed -i 's/"2.1"/"2.0"/g; s/base >= 2.1.0/base >= 2.0.0/g' "$1"
  fi
}

test_support() {
  cp "$root/tests/test-mode.lua" "$1/"
  printf 'return false\n' > "$1/test-override.lua"
}

run() {
  local log="$1"
  shift
  if ! "$factorio" "${args[@]}" "$@" > "$log" 2>&1; then
    cat "$log"
    echo "FAIL $mode $(basename "$log") exited nonzero"
    return 1
  fi
}

verify() {
  local log="$1" sentinel="$2"
  rg '^(PASS|FAIL) ' "$log" || true
  if rg -q '^FAIL |Error (while running|loading|in)' "$log" || ! rg -qx "$sentinel" "$log"; then
    tail -60 "$log"
    echo "FAIL $mode $(basename "$log") check failures or missing completion marker"
    return 1
  fi
}

save_test() {
  local log="$1" save="$2" ticks="$3" profile="$4"
  if [[ "$FACTORIO_VERSION" == 2.0 ]]; then
    printf 'return "%s"\n' "$profile" > "$suite/test-override.lua"
    run "$log" --benchmark "$save" --benchmark-ticks "$ticks" --benchmark-runs 1
    printf 'return false\n' > "$suite/test-override.lua"
  else
    run "$log" --test-save "$save" --test-ticks "$ticks" --test-arg "$profile"
  fi
}

archive="$("$root/tools/package.sh" --build "$FACTORIO_VERSION")"
echo "PASS archive, metadata, changelog and English locale"

# Each mode has its own folder, game and world, so they run at the same time. The timing part (scale) comes after,
# on its own.
run_mode() {
  mode="$1"
  echo "=== $mode ==="
  dir="$work/$mode"
  mkdir -p "$dir/write" "$dir/mods"
  cp "$archive" "$dir/mods/"
  cp -R "$root/tests/route-tests" "$dir/mods/"
  fixture_metadata "$dir/mods/route-tests/info.json"
  suite="$dir/mods/route-tests"
  test_support "$suite"
  if [[ "$mode" == space-age ]]; then
    cp "$root/tests/compat-surfaces.lua" "$root/tests/compat-elevator.lua" "$root/tests/compat-rewrites.lua" "$suite/"
    sed -i 's/nil -- COMPAT MODULE/require("compat-surfaces")/; s/nil -- COMPAT REWRITES/require("compat-rewrites")/' "$suite/control.lua"
  fi
  elevated=false
  space=false
  [[ "$mode" == base ]] || elevated=true
  [[ "$mode" != space-age ]] || space=true
  printf '[path]\nread-data=%s\nwrite-data=%s\n' "$read_data" "$dir/write" > "$dir/config.ini"
  mod_list() {
    cat > "$dir/mods/mod-list.json" <<JSON
{"mods":[{"name":"base","enabled":true},{"name":"train-path-check","enabled":${2:-true}},{"name":"route-tests","enabled":$1},{"name":"elevated-rails","enabled":$elevated},{"name":"space-age","enabled":$space},{"name":"quality","enabled":$space},{"name":"recycler","enabled":$space}]}
JSON
  }
  mod_list false
  args=(-c "$dir/config.ini" --mod-directory "$dir/mods")
  run "$dir/archive.log" --create "$dir/archive.zip" --map-gen-settings "$root/tests/map-gen-settings.json"
  echo "PASS release archive loads"
  mkdir -p "$dir/instrumented"
  unzip -q "$archive" -d "$dir/instrumented"
  mod="$(find "$dir/instrumented" -mindepth 1 -maxdepth 1 -type d)"
  mv "$mod" "$dir/mods/train-path-check"
  rm -- "$dir/mods/$(basename "$archive")"
  sed -i '/^return diagnose/i diagnose.test_failure = failure\ndiagnose.test_limits = limits\ndiagnose.test_accessibility = accessibility\ndiagnose.test_connected = connected' "$dir/mods/train-path-check/scripts/diagnose.lua"
  cp "$root/tests/gui-model.lua" "$dir/mods/train-path-check/"
  cat "$root/tests/driver.lua" >> "$dir/mods/train-path-check/control.lua"
  mod_list true
  run "$dir/create.log" --create "$dir/test.zip" --map-gen-settings "$root/tests/map-gen-settings.json"
  run "$dir/run.log" --benchmark "$dir/test.zip" --benchmark-ticks "${TEST_TICKS:-360}" --benchmark-runs 1
  verify "$dir/run.log" 'COMPLETE route-tests'
  if [[ "$mode" == space-age ]]; then
    for target in 'planet nauvis' 'planet vulcanus' 'planet fulgora' 'planet gleba' 'planet aquilo' platform; do
      rg -Fxq "SURFACE classifier $target" "$dir/run.log"
    done
  fi
  if [[ "$mode" == base ]]; then
    profile=route-gui
    [[ "$FACTORIO_VERSION" != 2.0 ]] || profile=route-gui-model
    save_test "$dir/gui.log" "$dir/test.zip" 1720 "$profile"
    verify "$dir/gui.log" "COMPLETE $profile"
    [[ "$profile" != route-gui ]] || rg -qx 'DONE list and alerts' "$dir/gui.log"
    save_test "$dir/reload-storage.log" "$dir/test.zip" 20 route-reload-storage
    verify "$dir/reload-storage.log" 'COMPLETE route-reload-storage'
    mod_list true false
    save_test "$dir/uninstall.log" "$dir/test.zip" 20 route-uninstall
    verify "$dir/uninstall.log" 'COMPLETE route-uninstall'
    mod_list false false
    run "$dir/vanilla.log" --create "$dir/vanilla.zip" --map-gen-settings "$root/tests/map-gen-settings.json"
    mod_list true
    save_test "$dir/install.log" "$dir/vanilla.zip" 20 route-install
    verify "$dir/install.log" 'COMPLETE route-install'
    mv "$dir/mods/train-path-check" "$dir/current"
    cp -R "$root/tests/legacy/train-path-check" "$dir/mods/"
    fixture_metadata "$dir/mods/train-path-check/info.json"
    mod_list false
    run "$dir/legacy.log" --create "$dir/legacy.zip" --map-gen-settings "$root/tests/map-gen-settings.json"
    mv "$dir/mods/train-path-check" "$dir/legacy-mod"
    mv "$dir/current" "$dir/mods/train-path-check"
    mod_list true
    save_test "$dir/migration.log" "$dir/legacy.zip" 20 route-install
    verify "$dir/migration.log" 'COMPLETE route-install'
    if [[ ${CHECK_UPGRADE:-} == 1 && "$FACTORIO_VERSION" == 2.0 ]]; then
      mkdir -p "$work/upgrade"
      cp -R "$dir/mods" "$work/upgrade/"
      upgrade="$work/upgrade"
      metadata="$upgrade/mods/train-path-check/info.json"
      cp "$metadata" "$upgrade/current-info.json"
      # A synthetic 2.0 predecessor with populated schema-1 storage.
      sed -i '/"version":/s/"[0-9.]*"/"1.0.0"/' "$metadata"
      cp "$dir/mods/mod-list.json" "$upgrade/mods/"
      args=(-c "$dir/config.ini" --mod-directory "$upgrade/mods")
      run "$upgrade/create.log" --create "$upgrade/from-20.zip" --map-gen-settings "$root/tests/map-gen-settings.json"
      cp "$upgrade/current-info.json" "$metadata"
      sed -E -i 's/"2.0"/"2.1"/g; s/base >= 2\.0\.(36|0)/base >= 2.1.0/g' \
        "$metadata" "$upgrade/mods/route-tests/info.json"
      select_engine 2.1
      mkdir -p "$upgrade/write"
      printf '[path]\nread-data=%s\nwrite-data=%s\n' "$read_data" "$upgrade/write" > "$upgrade/config.ini"
      factorio="$engine"
      args=(-c "$upgrade/config.ini" --mod-directory "$upgrade/mods")
      run "$upgrade/load.log" --test-save "$upgrade/from-20.zip" --test-ticks 20 --test-arg route-upgrade
      verify "$upgrade/load.log" 'COMPLETE route-upgrade'
      select_engine 2.0 "${FACTORIO:-}"
      factorio="$engine"
    fi
  fi
}

declare -A running
for mode in base elevated space-age; do
  (run_mode "$mode") > "$work/$mode.out" 2>&1 &
  running[$mode]=$!
done
failed=0
for mode in base elevated space-age; do
  wait "${running[$mode]}" || failed=1
  cat "$work/$mode.out"
done
[[ "$failed" == 0 ]] || { echo "FAIL a test mode failed"; exit 1; }

echo '=== base scale ==='
mode=scale
dir="$work/scale"
mkdir -p "$dir/write" "$dir/mods"
cp -R "$root/tests/route-scale" "$dir/mods/"
fixture_metadata "$dir/mods/route-scale/info.json"
test_support "$dir/mods/route-scale"
cp "$root/tests/route-tests/fixtures.lua" "$dir/mods/route-scale/"
cp "$archive" "$dir/mods/"
printf '[path]\nread-data=%s\nwrite-data=%s\n' "$read_data" "$dir/write" > "$dir/config.ini"
scale_mod_list() {
  cat > "$dir/mods/mod-list.json" <<JSON
{"mods":[{"name":"base","enabled":true},{"name":"train-path-check","enabled":$1},{"name":"route-scale","enabled":true},{"name":"elevated-rails","enabled":false},{"name":"space-age","enabled":false},{"name":"quality","enabled":false},{"name":"recycler","enabled":false}]}
JSON
}
args=(-c "$dir/config.ini" --mod-directory "$dir/mods")
scale_mod_list true
run "$dir/create.log" --create "$dir/test.zip" --map-gen-settings "$root/tests/map-gen-settings.json"
rg '^PASS scale fixture ' "$dir/create.log"
run "$dir/idle-enabled.log" --benchmark "$dir/test.zip" --benchmark-ticks 3600 --benchmark-runs 5
scale_mod_list false
run "$dir/idle-disabled.log" --benchmark "$dir/test.zip" --benchmark-ticks 3600 --benchmark-runs 5
rg '^  (Performed|avg:)' "$dir"/idle-*.log
scale_mod_list true
rm -- "$dir/mods/$(basename "$archive")"
cp -R "$work/base/mods/train-path-check" "$dir/mods/"
suite="$dir/mods/route-scale"
save_test "$dir/invocation.log" "$dir/test.zip" 1860 route-scale
verify "$dir/invocation.log" 'COMPLETE route-scale'
if [[ "$(rg -c 'Scale invocation:' "$dir/invocation.log")" -ne 30 ]]; then
  echo "FAIL expected exactly 30 profiled requests"
  exit 1
fi
rg 'Scale invocation:|Heavy check' "$dir/invocation.log"
