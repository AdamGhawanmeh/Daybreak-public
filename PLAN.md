# Plan

Daybreak grows in milestones. Each one has its own branch, passes the core tests and the simulator checks, and produces
two verified unsigned packages: `Daybreak.ipa` and `DaybreakWidgets.ipa`.

Status: `[x]` finished and checked by CI, `[~]` written but not yet checked, `[ ]` open.

## 0.5 (main)
- [x] Both packages built and verified (build 6)
- [ ] Known problem: the screen can freeze when an alarm comes due while Daybreak is open. Seen in the simulator on 0.5 and again on 0.7, so moving audio off the main thread in 0.6 was not enough.
- [~] One measured stall was the main thread waiting for the disk while the ringing screen started Metal, on a test machine with a load of 366. A 73 second stall on the same kind of machine was the first use of the audio system. Both now start at launch. The five repeats passed on 0.7 with waits of at most one second. `testRingsOnScreenEveryTime` repeats the moment five times, and `pulse.txt` in its evidence shows how long the main thread took to answer.

## 0.6 Missions (`v0.6`)
- [~] Audio and AlarmKit calls off the main thread
- [~] Several missions per alarm, each with its own amount, difficulty and settings
- [~] Item hunt, say it on beat, steps, barcode, shake, photo, squats, memory, typing, math, missing symbol
- [~] A mission left alone rings again; silence during missions
- [~] Emergency exit that takes longer each time it is used

## 0.7 Alarms (`v0.7`)
- [~] One weekly alert per repeating alarm that follows the time zone
- [~] Wake Up Check that repeats until confirmed; unlimited snooze; missed alarms
- [~] Volume, vibration, gentle wake-up, louder sound after 40 seconds, spoken time and label
- [~] Sound library, own audio files; new editor; quick alarm; undo after deleting
- [~] Thirteen more generated sounds, recording a sound
- [~] Settings: speaker, volume hold, list order, evening reminder to set an alarm, reliability tips
- [~] Walking with its own step counter that shaking cannot fool; photo tolerance that grows with failed tries
- [~] Item hunt with more time and another item; beat mission with music, rounds and a score

## 0.8 Sleep, morning, habits and widgets (`v0.8`)
- [~] Widgets, controls, Live Activity, shortcuts
- [~] Today: weather (opt-in), feeling check, wake-up score, quotes
- [~] Onboarding
- [~] Habit alarms with goals, times, a mission and a calendar
- [~] Sleep phases, snoring, sleep score, sounds with timer, bedtime reminder
- [~] Alarm history feeding the wake-up score and reports, monthly report
- [~] Names for saved barcodes; optional weather notification after getting up

## Needs an iPhone
- [ ] Alarm with the phone locked, in silent mode and in a Focus
- [ ] Volume hold, speaker output with headphones connected
- [ ] Camera, barcode, steps, squats and shaking thresholds
- [ ] A night of sleep tracking: battery, phases, snoring

## Left out on purpose
Accounts, ads, subscriptions, points, shared rooms and anything else that needs a Daybreak server.
