# Device acceptance card

Record the phone model, iOS version and signing method. Use a separate backup alarm. All rows start unverified. Save the build SHA, signed bundle ID, variant, expiry, settings, expected time, observed time and result with each trial. Do not share profile identifiers or private recordings.

| Trial | Expected evidence |
|---|---|
| Base launch | Launch twice, allow alarms, deny and restore access. A denied schedule remains visibly incomplete. |
| Quick alarm | In airplane mode lock the phone. Ring at +2 min. Press Stop and leave math incomplete. Observe the backup at +3 min, then solve. No more signals at +4 or +5. |
| Handoff | Lock the phone and let the alarm ring. Press Stop without unlocking. Daybreak should start ringing within seconds. Open it: one sound source, then the ringing screen. |
| Leaving a mission | Start math, go Home and wait. Expect a banner after about 3 seconds and a system alert after about 10. Return: same round, no late alert. |
| Force close | Start math and swipe Daybreak away. The next system alert should come within the retry interval plus 15 seconds. Reopen: same round. Finish: nothing rings afterwards. |
| Muted media volume | Turn media volume to zero during a mission. Backups should keep ringing on schedule. |
| Overnight keep-alive | Set an alarm 8 hours out with Stay ready on. Record battery use and compare a night with it off. |
| Next day | Set a daily mission alarm. Let it ring, press Stop and force close Daybreak. Tomorrow it should ring on time. Open it: round 1, and yesterday listed as Not finished in Report. |
| Long force close | Force close during a mission and wait 45 minutes. Record every alert: retries first, then about every 5 minutes. Finish and confirm Unmatched signals is 0. |
| Many alarms | Turn on five or more daily mission alarms. Record Registered signals and any warning in Settings. |
| Movement | Run two nights with Movement on, one on the mattress and one on a nightstand. The second should report that no movement reached the phone. |
| Cancellation | Edit time, disable, re-enable and delete. No retired alert rings. Repeat with a second unrelated alarm scheduled. |
| Wake Up Check | Set 1 minute, allow notifications. Solve math. Acknowledge the prompt before the next minute. Repeat without acknowledgment and verify the new alert. |
| Snooze | Limit to one. Confirm the next alert moves and a second snooze is unavailable. |
| Recovery | Test background, forced termination, restart before unlock, Silent Mode, Focus, Low Power Mode and Bluetooth separately. Record actual delivery and missed alerts for each. |
| Mission sequence | Two rounds each of math and typing. Enter an incorrect answer, relaunch mid-round, then complete. Try each sensor task in daylight before relying on it. |
| Emergency Escape | Use photo or hard math, tap ten times and type the pledge. Repeat to see an extra pledge. No stale backup should ring. |
| Storage | Update in place and check alarms, history and photos. Test changing time zones and a daylight saving boundary. Fixed alerts may require editing after travel. |
| Widgets | Verify the extension survives signing. Quick alarm: each button opens the quick alarm with its time filled in. Sleep: shows the next alarm and its day, and opens the Sleep tab. |
| Controls | Add both controls. Turn sleep tracking on and off with the app closed, with Sound off and on. With Sound on, Daybreak should open to start the microphone. |
| Live Activity | Start sleep, change the next alarm, then pause and play the sound from the Lock Screen. Take a call: expect the paused view, then sound and recording again after it. |
| Siri and quick action | Say "Play Daybreak sleep sound" and "Pause Daybreak sleep sound" while locked. Hold the app icon and choose Add alarm, with the app closed and open. |
| Sleep | Deny the mic, then permit it. Record overnight, interrupt and end. Compare settling and restless spells with what you remember. Play and delete the session. Confirm alarm priority and test low storage. |
| Sunrise | Ring an alarm with Daybreak open and gentle wake-up at 1 minute. The screen goes from night to morning and gets brighter. Finish: your old brightness is back. Repeat and lower the brightness by hand: it stays low. |
| Smart wake-up | Set 30 minutes and start a sleep session with Movement on, phone on the mattress. Note when the soft sound starts. Tap Sleep until: it is quiet and the alarm still rings at its time. On another morning get up early: nothing rings at the set time. |
| Vacation | Set a daily and a one-day alarm inside a vacation. Only the one-day alarm rings. The daily one is back on the first day after it. |
| Morning routine | Finish an alarm, leave Daybreak in the first step and wait. A reminder comes every five minutes. Finish: no more reminders. |
| New missions | Solve fast tapping at each level with two fingers, pairs, a puzzle with your own photo and the colour trap. |
| Backup | Save a backup to Files, change some alarms and load it. Alarms, photos and own sounds are back, and Unmatched signals is 0. Undo the last load brings the changes back. |
| Daily readiness | Repeat critical locked tests three times. Run an overnight trial with an independent alarm. Fail readiness on missed delivery, stale retries or lost state. |

A simulator screenshot and an IPA checksum cannot establish any of these results.
