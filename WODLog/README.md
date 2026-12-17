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
3. In Xcode, select the **WODLog** target, then **Signing & Capabilities**. Under **Team**, pick your Apple ID (add it under Xcode → Settings → Accounts if needed). If Xcode says the bundle ID is taken, change it to something unique.
4. Plug in your iPhone, select it as the run destination at the top of the window, and press ⌘R.
5. First run only: on the iPhone, open **Settings → General → VPN & Device Management**, trust your developer certificate, and turn on **Developer Mode** if iOS asks for it.

With a free Apple ID the app stops opening after 7 days. Your data stays on the phone; plug in and press ⌘R again to reinstall. A paid Apple Developer account ($99/yr) removes the limit.

Needs iOS 17 or later and Xcode 15 or later.

## What it does

- **WOD tab:** today's WOD from the gym feed, cached for offline use. Swipe for other days and tap **Log It**. The log form guesses the score type (for time, AMRAP, rep max), the named workout (e.g. “Kelly”) and the lift.
- **History:** every workout logged, with search. Tap one to edit it, swipe to delete.
- **PRs:** best 1/3/5 rep maxes and estimated 1RM for each lift, plus best Rx and Scaled scores for each named workout. Saving a new PR shows a celebration. Use **+** to enter your existing PRs.
- **Progress:** session counts, a weekly streak, sessions-per-week chart, lift trends, percentage charts and CSV export. Weight units (lb/kg) are set here too.
