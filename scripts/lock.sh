# Drives the app in a simulator, with real AlarmKit registrations. Optional arguments: test names.
set -uo pipefail
mkdir -p build
only=(); for name in "$@"; do [[ $name == */* ]] || name=LockTests/$name; only+=("-only-testing:DaybreakUITests/$name"); done
id=$(bash scripts/device.sh)
xcrun simctl boot "$id" & # Boots while the build runs.
python3 scripts/tones.py && xcodegen generate || exit 1
xcrun simctl uninstall "$id" com.adamghawanmeh.daybreak 2>/dev/null
rm -rf build/lock.xcresult build/lock
# Shows where the app is stuck if a screen ever stops responding.
mkdir -p build/samples
( while sleep 6; do
    pid=$(pgrep -nf 'Daybreak.app/Daybreak( |$)') && sample "$pid" 1 -file "build/samples/$(date +%H%M%S).txt" >/dev/null 2>&1
  done ) & watcher=$!
xcodebuild test -project Daybreak.xcodeproj -scheme Daybreak -configuration Release -derivedDataPath build/dd -destination "id=$id" \
  -parallel-testing-enabled NO -resultBundlePath build/lock.xcresult CODE_SIGNING_ALLOWED=NO ${only[@]+"${only[@]}"}
status=$?
kill "$watcher" 2>/dev/null
xcrun xcresulttool export attachments --path build/lock.xcresult --output-path build/lock
mv build/samples build/lock/samples
exit $status
