# WOD Log

An iPhone app for logging CrossFit workouts. It pulls the daily WOD from the 850 CrossFit feed (`https://www.850crossfit.com/feed/`), tracks PRs for lifts and named workouts, and charts your progress. Everything is stored on the phone.

## Install on your iPhone

1. Install XcodeGen (once). It turns `project.yml` into an Xcode project:
   ```bash
   brew install xcodegen
   ```
2. Generate and open the project:
   ```bash
   cd WODLog && xcodegen && open WODLog.xcodeproj
   ```
3. In Xcode, select the **WODLog** project in the sidebar. For **each** target (**WODLog**, **WODLogWidget** and **WODLogWatch**), open **Signing & Capabilities** and pick your Apple ID under **Team** (add it under Xcode → Settings → Accounts if needed). If Xcode says the bundle ID is taken, change `com.schwartzjoseph` to something unique in `project.yml` and run `xcodegen` again.
   To stop re-picking the team after every `xcodegen`, put your Team ID (Xcode → Settings → Accounts) in `DEVELOPMENT_TEAM` in `project.yml`.
4. Plug in your iPhone, select it as the run destination at the top of the window, and press ⌘R.
5. First run only: on the iPhone, open **Settings → General → VPN & Device Management**, trust your developer certificate, and turn on **Developer Mode** if iOS asks for it.

With a free Apple ID the app stops opening after 7 days. Your data stays on the phone; plug in and press ⌘R again to reinstall. A paid Apple Developer account ($99/yr) removes the limit.

Needs iOS 17 or later and Xcode 15 or later.

## What it does

- **WOD tab:** today's WOD from the gym feed, cached for offline use. Swipe for other days. **Log It** pre-fills the score type, named workout and lift. **Your history** shows past results for the same named workout or lifts, with percentage targets; tap a target for the plates to load.
- **Tools tab:** timer, chip counter, score recorder (score each round, then total, average, best or worst), plate calculator (weight → plates) and plate counter (plates → weight).
- **Timer:** For Time (with optional cap), AMRAP and EMOM, set up from the WOD text. 10-second countdown, beeps and haptics, a big tap-to-count rounds button with split times, and **Log It** fills in your score.
- **Log form:** Rx/Scaled with scaling notes, lifts, effort rating (RPE 1–10) and notes.
- **History:** always-visible search, keyword chips (movements, lifts, named workouts) and search suggestions. Tap a workout to edit or share it.
- **PRs:** lifts (1/3/5RM, estimated 1RM), named workouts (best Rx and Scaled) and skills (max unbroken reps, row/run times, holds). New PRs are celebrated.
- **Progress:** sessions, weekly streak, weekly charts for sessions and effort, lift trends, Apple Health, backup and restore, CSV export and lb/kg.
- **Share:** a 1080×1350 image card of any logged workout.
- **Widget:** today's WOD on the Home Screen or Lock Screen. Long-press the Home Screen → **+** (or **Edit** → **Add Widget**) → **WOD Log**.

### Apple Watch

The watch app installs with the iPhone app (or from the **Watch** app on your iPhone → **Available Apps** → **Install**). It gets today's WOD from your phone and offers:

- **Start** with the timer set up from today's WOD, or pick Chip Counter, For Time, AMRAP or EMOM.
- **Tap anywhere on the big orange area to drop a chip** (+1 round), with a wrist tap. Undo, pause and end are under **⋯**.
- Wrist taps for the countdown, each EMOM interval and the last 3 seconds. It runs as a workout, so it keeps going with your wrist down and records heart rate and calories to Health.
- **Score Recorder:** pick what each round is scored in, dial each round in with the Digital Crown (or use the round clock for times), and choose total, average, best or worst as the final score.
- **Send to iPhone** when you finish. A "From your watch" card appears on the iPhone's WOD tab; tap **Log It** and the score is filled in.

### Apple Health

Turn it on in **Progress → Settings**. Each logged workout is saved as a Cross Training workout of the length you set. Leave it off if your Apple Watch already records your classes.
