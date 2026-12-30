set -euo pipefail
id=$(bash scripts/device.sh)
xcrun simctl boot "$id" || xcrun simctl bootstatus "$id" -b
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" build/dd/Build/Products/Release-iphonesimulator/Daybreak.app
xcrun simctl launch "$id" com.adamghawanmeh.daybreak
sleep 4
xcrun simctl io "$id" screenshot build/welcome.png
xcrun simctl launch --terminate-running-process "$id" com.adamghawanmeh.daybreak -skipOnboarding YES
sleep 3
xcrun simctl io "$id" screenshot build/home.png
xcrun simctl spawn "$id" launchctl list | grep com.adamghawanmeh.daybreak
if [[ "${1:-}" == Daybreak ]]; then
  for scene in list editor missions math memory symbol typing quick sleep report wakes month today ring mission; do
    SIMCTL_CHILD_DAYBREAK_DEMO="$scene" xcrun simctl launch --terminate-running-process "$id" com.adamghawanmeh.daybreak
    sleep 6 # Slow runners are still switching tabs after three seconds.
    xcrun simctl io "$id" screenshot "build/$scene.png"
    xcrun simctl spawn "$id" launchctl list | grep com.adamghawanmeh.daybreak
  done
fi
