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
  # Sleep and ringing look the same in both.
  for look in dark light; do
    xcrun simctl ui "$id" appearance $look
    scenes="list editor missions quick report wakes month today settings tones step walls habit score away vacation routine steps badges backup puzzle-step"
    [[ $look == dark ]] && scenes="$scenes math memory symbol typing sleep sounds ring gentle mission tapping pairs puzzle colours"
    for scene in $scenes; do
      SIMCTL_CHILD_DAYBREAK_DEMO="$scene" xcrun simctl launch --terminate-running-process "$id" com.adamghawanmeh.daybreak
      sleep 6 # Slow runners are still switching tabs after three seconds.
      xcrun simctl io "$id" screenshot "build/$look-$scene.png"
      xcrun simctl spawn "$id" launchctl list | grep com.adamghawanmeh.daybreak
    done
  done
fi
