# Plan

Daybreak grows in milestones. Each one has its own branch, passes the core tests and the simulator checks, and produces
two verified unsigned packages: `Daybreak.ipa` and `DaybreakWidgets.ipa`.

Status: `[x]` finished, builds and passes the core and simulator tests, `[~]` written but not yet checked, `[ ]` open.
Camera, motion, microphone, audio output and the Lock Screen cannot be checked by those tests. They are listed under "Needs an iPhone".

## 0.5
- [x] Both packages built and verified (build 6)
- [x] Freeze as an alarm came due with Daybreak open. In 0.5 the audio and AlarmKit calls ran on the main thread. The stalls measured since
  were the first use of the graphics and audio systems on overloaded test machines. Both now start at launch, and `testRingsOnScreenEveryTime`
  repeats the moment five times. `pulse.txt` in the evidence of each run shows how long the main thread took to answer.

## 0.6 Missions (`v0.6`)
- [x] Audio and AlarmKit calls off the main thread
- [x] Several missions per alarm, each with its own amount, difficulty and settings
- [x] Item hunt, say it on beat, steps, barcode, shake, photo, squats, memory, typing, math, missing symbol
- [x] A mission left alone rings again; silence during missions
- [x] Emergency exit that takes longer each time it is used

## 0.7 Alarms (`v0.7`)
- [x] One weekly alert per repeating alarm that follows the time zone
- [x] Wake Up Check that repeats until confirmed; unlimited snooze; missed alarms
- [x] Volume, vibration, gentle wake-up, louder sound after 40 seconds, spoken time and label
- [x] Sound library, own audio files; new editor; quick alarm; undo after deleting
- [x] Thirteen more generated sounds, recording a sound
- [x] Settings: speaker, volume hold, list order, evening reminder to set an alarm, reliability tips
- [x] Walking with its own step counter that shaking cannot fool; photo tolerance that grows with failed tries
- [x] Item hunt with more time and another item; beat mission with music, rounds and a score

## 0.8 Sleep, morning, habits and widgets (`v0.8`)
- [x] Widgets, controls, Live Activity, shortcuts
- [x] Today: weather (opt-in), feeling check, wake-up score, quotes
- [x] Onboarding
- [x] Habit alarms with goals, times, a mission and a calendar
- [x] Sleep phases, snoring, sleep score, sounds with timer, bedtime reminder
- [x] Alarm history feeding the wake-up score and reports, monthly report
- [x] Names for saved barcodes; optional weather notification after getting up

## 0.9 Pictures, sounds and look (`v0.9`)
- [~] 108 drawings of our own: missions, scenes, habits, feelings, weather, sounds and nine alarm backgrounds (`scripts/art.py`)
- [~] Pictures first on every screen, short labels, explanations behind an info button
- [~] Each mission shows a short moving demonstration in its settings
- [~] Light and dark look that follows the iPhone; sleep and ringing stay dark
- [~] Public-domain recordings for 13 sleep loops and 12 alarm sounds, listed in `SOUNDS.md`; loops without a seam

## 0.10 Waking up (`v0.10`)
- [~] Sunrise while an alarm rings, with the screen getting brighter
- [~] Smart wake-up: a soft start in a light moment up to 30 minutes early. The registered alarm is never moved
- [~] Alarms for a single day; vacation for repeating alarms and habits
- [~] Morning routine with picture steps, timers and reminders until it is finished

## 0.11 Missions, streaks and backup (`v0.11`)
- [~] Fast tapping, picture pairs, picture puzzle and colour trap
- [~] Calmer mission screen: one slim row, a plain background, the time left as a line along the top, raised keys, typing straight into the sentence
- [~] Fast tapping counts short taps. On an iPhone the scroll view kept them
- [~] Missions as a row of picture slots in the editor; the date and a larger clock while ringing
- [~] Streak of mornings finished within ten minutes, and twelve badges
- [~] Everything saved to one file and loaded again

## Needs an iPhone
- [ ] How the new sounds sound. They were chosen by measurement, not by ear
- [ ] Brightness of the sunrise, and one night with smart wake-up
- [ ] Ringing screen appears at once when an alarm comes due with Daybreak open
- [ ] Alarm with the phone locked, in silent mode and in a Focus
- [ ] Volume hold, speaker output with headphones connected
- [ ] Camera, barcode, steps, squats and shaking thresholds
- [ ] A night of sleep tracking: battery, phases, snoring

## Settled by judgement
- After a snooze the mission starts over; the number of snoozes used counts on until the alarm is finished
- The Wake Up Check repeats until it is confirmed; the bedtime reminder can be put off by 15 minutes
- Sleep phases, snoring and movement limits are our own estimates

## Left out on purpose
Accounts, ads, subscriptions, points, shared rooms and anything else that needs a Daybreak server.
