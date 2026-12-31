# Daybreak

A personal iPhone alarm prototype written in SwiftUI. Alarm definitions, pending challenges and session history live in a SQLite database on the phone. No account or service is needed for alarm execution. The app contains no subscription or ad SDK.

**Keep a separate trusted alarm.** This is an unsigned test build. The phone, signing profile, locked screen and overnight behavior have not been tested. System Stop can silence the current alert. After a force close only the retries already registered can ring. See [the plan](PLAN.md) for what is finished and what is open. Repeating alarms keep ringing on their days without the app being opened. Their retry alerts are only registered for the next two days.

## Install a test build

1. Open [iOS Actions](https://github.com/AdamGhawanmeh/Daybreak-public/actions/workflows/ios.yml). Use a successful run with the permission verification and simulator smoke steps. Download Daybreak-unsigned and extract the ZIP. On Linux run `sha256sum -c Daybreak.sha256` beside the IPA.
2. Import Daybreak.ipa into your signing app. Sign it with your own profile and install. Keep the certificate, provisioning file and password private. Keep the same bundle ID and signing identity for updates. Do not uninstall to update without accounting for local data loss.
3. Open the app. Tap + and choose Quick alarm, +2 min and Start and allow alarm access. Verify the signal count and lock the phone. Run [the test card](DEVICE.md) during the day.
4. Only after trying the base version, test DaybreakWidgets.ipa. It uses the same app ID, so this is an update. Keep the nested extension enabled. The widget uses group.com.adamghawanmeh.daybreak only if the signed app and extension both have access. Otherwise the widgets still open the app but show no alarm time, and the sleep control always reads off, so end a session in the app. The profile may require a different registered group. A certificate alone cannot register one.
5. Verify expiration in the signing app. Renew before expiration and retest after any signing change. Losing the signing identity can prevent launch or access to existing data.

## Source and testing

Run `swift test` with Swift 6 and Foundation. A macOS runner with Xcode 26 or later and XcodeGen runs `bash scripts/build.sh Daybreak` or `bash scripts/build.sh DaybreakWidgets` followed by `bash scripts/smoke.sh Daybreak`. `bash scripts/lock.sh` leaves and force closes a mission in the simulator and checks the AlarmKit registrations. The packaging script synthesizes the electronic signals, converts the recordings, generates the Xcode project, builds the simulator and device versions, and checks the unsigned archive. Inspect the simulator screenshot before accepting a build.

- Sources/WakeCore owns calendar calculations, retry schedules, wake checks, snooze limits and mission progress.
- Sources/WakeCore/Ringing.swift derives the ringing phase, backup schedule, audio handoff and keep-alive decision as pure functions. App/Ringing.swift applies them, and App/Ringer.swift makes the sound. Audio and AlarmKit calls run off the main thread.
- Sources/WakeCore/Schedule.swift plans the coming days, ends unfinished ones and ranks alerts when space is limited.
- App/Store.swift persists state before registration, runs alarm operations one at a time and reconciles AlarmKit with the saved alarms. The retry button attempts outstanding registration and cancellation. Use it if the schedule is incomplete. A failed edit can leave old alarms pending or a replacement unregistered.
- App/Challenge.swift and App/Beat.swift evaluate missions. Motion thresholds, photo similarity, classification and English speech recognition are experimental. Use a reachable target. Most math levels, typing, memory, symbols, walking and shaking have no emergency escape.
- App/Sleep.swift runs the sleep session. App/SnoreListener.swift listens on the iPhone when the person turns it on. It keeps loudness, minutes of snoring and up to five clips of 10 seconds, not a full recording. iOS may refuse to detect snoring while the phone is locked. An option, off by default, then keeps up to 10 seconds of each loud minute until the app is opened. Sources/WakeCore/SleepAnalysis.swift and SleepScore.swift estimate phases and a score. These are not medical measurements. Record only with consent. Deleting a sleep session removes its clips. Reference photos persist separately.
- App/Weather.swift is optional and off until a place is chosen. It uses [Open-Meteo](https://open-meteo.com/en/terms), which receives the place rounded to about 11 km, search text and the IP address. The free service is for non-commercial use only.
- Art holds the drawings as SVG. `python3 scripts/art.py` draws them and fills the asset catalogs. The results are committed, so a build does not run it.
- App/Recordings and Recordings hold public-domain recordings. [SOUNDS.md](SOUNDS.md) lists every source and licence. App/SleepSounds.swift unpacks the loops, which then repeat without a gap.
- [PLAN.md](PLAN.md) lists the known gaps. The code, the drawings and the electronic sounds were made for Daybreak.
