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
- [x] 108 drawings of our own: missions, scenes, habits, feelings, weather, sounds and nine alarm backgrounds (`scripts/art.py`)
- [x] Pictures first on every screen, short labels, explanations behind an info button
- [x] Each mission shows a short moving demonstration in its settings
- [x] Light and dark look that follows the iPhone; sleep and ringing stay dark
- [x] Public-domain recordings for 13 sleep loops and 12 alarm sounds, listed in `SOUNDS.md`; loops without a seam

## 0.10 Waking up (`v0.10`)
- [x] Sunrise while an alarm rings, with the screen getting brighter
- [x] Smart wake-up: a soft start in a light moment up to 30 minutes early. The registered alarm is never moved
- [x] Alarms for a single day; vacation for repeating alarms and habits
- [x] Morning routine with picture steps, timers and reminders until it is finished

## 0.11 Missions, streaks and backup (`v0.11`)
- [x] Fast tapping, picture pairs, picture puzzle and colour trap
- [x] Calmer mission screen: one slim row, a plain background, the time left as a line along the top, raised keys, typing straight into the sentence
- [x] Fast tapping counts short taps. On an iPhone the scroll view kept them
- [x] Missions as a row of picture slots in the editor; the date and a larger clock while ringing
- [x] Streak of mornings finished within ten minutes, and twelve badges
- [x] Everything saved to one file and loaded again

## 0.12 Alarms that keep ringing (`v0.12`)
On 1 January 2027 a 9:30 alarm without a mission did not wake its owner. The phone's log: iOS rang for twelve seconds, then the volume button ended the alert. Daybreak was suspended, and the action behind the Stop button never ran because it first had to open the app on a locked iPhone.
- [~] Stays awake from the moment it leaves the screen until the alarm: background time at once, then a short silent sound every ten seconds, however far away the alarm is. Before, iOS suspended the app first
- [x] Stop on the system alert, or a side button, no longer ends an alarm. The action runs on a locked iPhone, Daybreak rings on at the volume of the alarm, and another system alert follows
- [x] One sound: ten seconds before the alarm the iOS alert is replaced by a silent one, and the app rings. A loud alert follows after fifteen seconds if it does not
- [x] Pulse and Beacon are louder. Beacon is the louder backup sound and was the quietest of all
- [~] The alarm stays on the speaker while headphones are connected: one audio category from the first to the last sound, the same player after an interruption. The volume is only raised on the speaker, never in headphones
- [~] While Daybreak rings in the background, an iOS alert always waits at most 25 seconds away, in case iOS closes the app
- [x] Alarms without a mission have backups too. They end after half an hour if nobody is there
- [x] A note when Daybreak is closed in the app switcher while an alarm is set

All core and simulator tests pass. The open lines are built, but only a real iPhone can prove them; see below.

## Needs an iPhone
- [ ] How the new sounds sound. They were chosen by measurement, not by ear
- [ ] Brightness of the sunrise, and one night with smart wake-up
- [ ] Ringing screen appears at once when an alarm comes due with Daybreak open
- [ ] Alarm with the phone locked, in silent mode and in a Focus
- [ ] Volume hold, speaker output with headphones connected
- [ ] A whole night awake in the background until the alarm, and the battery it takes. Seven minutes are proven
- [ ] The loud iOS alert when Daybreak is closed just before or while it rings
- [ ] Camera, barcode, steps, squats and shaking thresholds
- [ ] A night of sleep tracking: battery, phases, snoring

## Settled by judgement
- After a snooze the mission starts over; the number of snoozes used counts on until the alarm is finished
- The Wake Up Check repeats until it is confirmed; the bedtime reminder can be put off by 15 minutes
- Sleep phases, snoring and movement limits are our own estimates

## Left out on purpose
Accounts, ads, subscriptions, points, shared rooms and anything else that needs a Daybreak server.
