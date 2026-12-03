<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/Icon.png" width="112" alt="Monthlight icon">
</p>

<h1 align="center">Monthlight</h1>

<p align="center">
  Your month, your to-dos and today's activity, in one iPhone app and its large Home Screen widgets.<br>
  SwiftUI, EventKit, HealthKit, WidgetKit, App Intents. No accounts, no servers, no third-party code.
</p>

<p align="center">
  <img src="media/monthlight-1.png" width="240" alt="Month view with today's events">
  <img src="media/monthlight-2.png" width="240" alt="A day next month and the To Do list">
  <img src="media/monthlight-3.png" width="240" alt="Dark mode">
</p>

Published on the App Store by Vols Industries Oy.
[Support](https://vols-industries.github.io/light-apps/support.html#monthlight) ·
[Privacy policy](https://vols-industries.github.io/light-apps/monthlight/privacy.html) ·
Sister app: [Mintlight](https://github.com/Vols-Industries/mintlight)

---

## Features

- Month grid with coloured event dots, a day list with time, length, place or meeting service
  (Teams, Zoom, Google Meet, Webex) and calendar, and search across the loaded months.
- Create, view and edit events with Apple's own EventKitUI editor; read-only calendars stay read-only.
- Show or hide calendars, choose the first day of the week. Calendars named "priority" or "family" sort first.
- The incomplete reminders of the Reminders list named **To Do**, earliest due first; complete and undo from
  the app or straight from the widget.
- Fitness dashboard from Apple Health (read only): activity rings, steps, walking + running distance, the
  week's workouts and the latest heart rate.
- Two widgets: **Month, tasks & steps** (the month with event titles, month arrows, refresh, To Do, steps)
  and **Fitness dashboard**.

## How it works

```
EventKit ──► CalendarModel ──┐                       ┌──► MonthWidget
Reminders ─► DashboardRefresh├─► JSON snapshots in ──┤
HealthKit ─► FitnessStore ───┘   the App Group       └──► FitnessWidget
                 ▲
   BGAppRefreshTask, HKObserverQuery background delivery, EKEventStoreChanged
```

- The app is the only process that talks to EventKit and HealthKit. It writes small JSON snapshots
  (`calendar.json`, `dashboard.json`, `fitness.json`) into the shared App Group container and asks WidgetKit
  to reload. The widget extension only reads them.
- Widget buttons are App Intents (`ChangeWidgetMonthIntent`, `CompleteReminderIntent`, `RefreshWidgetIntent`).
  The ones that need the user's EventKit grant are `ForegroundContinuableIntent`s, so they run in the app.
- Snapshots are written atomically with `completeUntilFirstUserAuthentication` file protection and are
  excluded from backups: they are caches of EventKit and HealthKit data, rebuilt on every refresh, and Health
  data must never reach iCloud.
- Refresh paths: opening the app, pull to refresh, `EKEventStoreChanged` (debounced), `BGAppRefreshTask`
  (every 30 minutes, an hour in Low Power Mode), and HealthKit background delivery (hourly).
- After the person allows the Reminders or the calendars, EventKit can keep answering `.notDetermined` to the
  process that asked until the next launch (the calendars only on a real iPhone, not in the simulator), so the
  answer to the request counts for that run (`DashboardRefresh.remindersAllowed`, `CalendarModel.allowed`).
- HealthKit answers a statistics query over no samples (no steps yet today, a phone without Health data) with
  the error `errorNoData`; that counts as "nothing to show", not as a failed refresh (`Error.isNoHealthData`).
- Revision counters drop a slow read that finishes after a newer write, so completing a reminder in the
  widget can't be undone by a refresh that started before it.

## Build and run

Requirements: a Mac with **Xcode 27** or later (built and tested with Xcode 27.1), iOS 17 or later on the
device. No packages to fetch.

```sh
git clone https://github.com/Vols-Industries/monthlight.git
open monthlight/Monthlight.xcodeproj
```

Pick your team under Signing & Capabilities for the app and the widget extension. The app needs HealthKit and
an App Group on its App ID (`group.industries.vols.monthlight` here); with your own team, change the bundle
identifiers and the App Group in `project.yml`, both `.entitlements` files and `SharedCalendar.group`.

`project.yml` is the source of the Xcode project ([XcodeGen](https://github.com/yonaskolb/XcodeGen)); after
changing it, run `xcodegen generate`. The icon is drawn by `tools/icon.swift` (Core Graphics, no image
assets): `swift tools/icon.swift`.

## Tests

```sh
xcrun simctl privacy booted grant calendar industries.vols.monthlight
xcrun simctl privacy booted grant reminders industries.vols.monthlight
xcodebuild test -project Monthlight.xcodeproj -scheme Monthlight \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

Calendar behaviour (month grid, routes, widget links, sorting), EventKit integration against the simulator's
calendar store (the two grants above), fitness summaries and progress maths, and the backup exclusion of the
widget snapshots.

**First run.** `UITests/FirstRunTests` allows the calendars and the Reminders on a fresh install and checks
that each shows at once; it is skipped unless asked for:

```sh
xcrun simctl uninstall booted industries.vols.monthlight
TEST_RUNNER_FIRST_RUN=1 xcodebuild test -project Monthlight.xcodeproj -scheme Monthlight \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:MonthlightUITests/FirstRunTests
```

**Screenshots.** The App Store screenshots come from a UI test that is skipped unless asked for, after a demo
month is seeded into the simulator:

```sh
TEST_RUNNER_SEED_DEMO=1 xcodebuild test -project Monthlight.xcodeproj -scheme Monthlight \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' -only-testing:MonthlightTests/DemoDataSeed
TEST_RUNNER_SCREENSHOT_DIR=/tmp/shots xcodebuild test -project Monthlight.xcodeproj -scheme Monthlight \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' -only-testing:MonthlightUITests/StoreScreenshots
```

## Layout

```
App/        the app: screens, CalendarModel, DashboardModel, FitnessStore, RefreshService
Shared/     compiled into both the app and the widgets: snapshots, MonthGrid, FitnessPanel, intents
Widgets/    the widget extension: MonthWidget, FitnessWidget
Tests/      unit and EventKit integration tests, the demo-month seed
UITests/    the first run, the store screenshots, the App Review recording flow
media/      README pictures
tools/      icon.swift
project.yml
```

## Privacy

No networking code, SDK or analytics library. The privacy manifest (`PrivacyInfo.xcprivacy`) declares no
tracking and no collected data. Health data is read only, never written. The widget snapshots stay in the App
Group container, protected by iOS data protection and kept out of backups. Full policy:
[vols-industries.github.io/light-apps/monthlight/privacy.html](https://vols-industries.github.io/light-apps/monthlight/privacy.html).

## Releasing

No CI here on purpose. Raise `CFBundleShortVersionString` / `CFBundleVersion` in `App/Info.plist` and
`Widgets/Info.plist` (they must match), then Product → Archive in Xcode and Distribute App → App Store Connect.

## License

Copyright © 2026 Vols Industries Oy. All rights reserved. The source is public so anyone can see what the app
does with their data; it is not licensed for reuse.
