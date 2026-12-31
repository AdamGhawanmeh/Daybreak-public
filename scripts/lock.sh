# Drives the app in a simulator, with real AlarmKit registrations. Optional arguments: test names.
set -uo pipefail
mkdir -p build
only=(); for name in "$@"; do [[ $name == */* ]] || name=LockTests/$name; only+=("-only-testing:DaybreakUITests/$name"); done
id=$(bash scripts/device.sh)
xcrun simctl boot "$id" & # Boots while the build runs.
python3 scripts/tones.py && xcodegen generate || exit 1
xcrun simctl uninstall "$id" com.adamghawanmeh.daybreak 2>/dev/null
rm -rf build/lock.xcresult build/lock
# The app writes a line a second (App/Pulse.swift). If its main thread stops answering, this shows what it and the machine were doing.
mkdir -p build/samples && touch build/samples/started
pulse() { ls -t "$HOME/Library/Developer/CoreSimulator/Devices/$id/data/Containers/Data/Application/"*/Library/Caches/pulse.txt 2>/dev/null | head -1; }
( while sleep 3; do
    file=$(pulse); [ -n "$file" ] || continue
    lag=$(tail -1 "$file" | sed -E 's/.*lag=([0-9]+).*/\1/')
    [ "${lag:-0}" -ge 3 ] || continue
    now=$(date +%H%M%S)
    { echo "$now lag=$lag"; uptime; ps -Ao pcpu,comm -r | head -8; } >> build/samples/load.txt
    pid=$(pgrep -nf 'Daybreak.app/Daybreak( |$)') && sample "$pid" 1 -file "build/samples/$now.txt" >/dev/null 2>&1
  done ) & watcher=$!
test=(-project Daybreak.xcodeproj -scheme Daybreak -configuration Release -derivedDataPath build/dd -destination "id=$id" CODE_SIGNING_ALLOWED=NO)
xcodebuild build-for-testing -quiet "${test[@]}" || { kill "$watcher"; exit 65; }
# A simulator that has just started keeps the runner so busy that the app waits many seconds for the disk.
xcrun simctl bootstatus "$id" -b >/dev/null
for _ in $(seq 24); do
  load=$(sysctl -n vm.loadavg | awk '{print int($2)}'); echo "Load $load"
  [ "$load" -le 15 ] && break
  sleep 10
done
xcodebuild test-without-building "${test[@]}" -parallel-testing-enabled NO -resultBundlePath build/lock.xcresult ${only[@]+"${only[@]}"}
status=$?
kill "$watcher" 2>/dev/null
xcrun xcresulttool export attachments --path build/lock.xcresult --output-path build/lock
file=$(pulse); [ -n "$file" ] && cp "$file" build/samples/pulse.txt && echo "Longest wait for the main thread: $(sed -E 's/.*lag=([0-9]+).*/\1/' "$file" | sort -n | tail -1) s"
# Shows which program gave up when the simulator itself goes down.
find "$HOME/Library/Logs/DiagnosticReports" -name '*.ips' -newer build/samples/started -exec cp {} build/samples/ \; 2>/dev/null
mv build/samples build/lock/samples
exit $status
