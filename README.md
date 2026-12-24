# Mend (다나음)

A family sick-day diary for iPhone, Apple Watch and widgets. Built as a response to SickDays' weaknesses (single user, day-based logging, early paywall, data loss, no Watch). See `docs/PRODUCT_KO.md` for the competitive analysis and positioning.

## Build

Requires Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open Mend.xcodeproj
```

Then in Xcode:

1. Set your **Team** on the `Mend`, `MendWidget` and `MendWatch` targets (or put it in `DEVELOPMENT_TEAM` in `project.yml`).
2. Change the bundle prefix `com.leeo` and the app group `group.com.leeo.mend` if needed (also in `Shared/Store.swift`).
3. Register the App Group and HealthKit capabilities for your team (Xcode does this automatically with automatic signing).
4. Run `Mend` on an iPhone simulator. Run `MendTests` with ⌘U.

> This source was written without being compiled. Expect a handful of small fixes on the first build (typically type inference in SwiftUI modifiers). Logic in `Shared/Logic` is covered by Swift Testing tests.

## Architecture

```
Shared/            compiled into the app + widget (Logic also into the Watch app)
  Logic/Logic.swift    pure Foundation logic: temperature, fever-free timer, dose timing, stats, outbreaks, Health signal
  Models.swift         SwiftData VersionedSchema (CloudKit-compatible shapes) + migration plan
  Store.swift          ModelContainer in the app group, AppSettings, LogService (single write path)
  WatchMessages.swift  Codable wire format for WatchConnectivity
App/
  Views/             Today, History (calendar + household outbreaks), Insights, Settings, log sheets, episode detail, paywall
  Services/          notifications, HealthKit, StoreKit 2, backup/CSV, PDF report, Watch session
  Intents/           App Intents + App Shortcuts (Siri, Spotlight, Action button)
  Resources/         String catalogs (en, ko)
Widget/            Who's sick widget (small, medium, Lock Screen)
Watch/             Watch app: Digital Crown temperature entry, one-tap medicine log
Tests/             Swift Testing suite for Shared/Logic
```

Key decisions:

- **Episodes, not days.** Every log goes into the person's active episode; one is created automatically. "Mark as recovered" closes it.
- **Never computes doses.** The user enters the minimum interval from the label or prescription; the app only counts time and sends a reminder. No defaults are pre-filled.
- **Back-to-daycare timer.** Counts hours since the later of the last fever reading and the last fever reducer, against a user-set rule (default 38.0 °C / 24 h).
- **Data safety.** VersionedSchema from v1, a daily JSON backup to Files (last 14 kept), merge-only import, and CSV export. The store never resets itself on failure.
- **No accounts, no third-party SDKs.**

## Monetization (StoreKit 2)

Product IDs: `com.leeo.mend.pro.lifetime`, `com.leeo.mend.pro.yearly`. Create them in App Store Connect or in a local StoreKit configuration file. In DEBUG builds, Settings has a "Debug: unlock Pro" toggle.

Pro unlocks: PDF doctor reports (per episode and 30/90/365-day range) and Apple Health pre-illness signals. Logging, family profiles, timers, widgets, Watch and backups stay free.

## Roadmap

- Caregiver sharing (CloudKit share; requires moving off SwiftData's built-in sync or adding a CKShare layer)
- iOS 18 Control Center control
- Read body temperature from Apple Health (smart thermometers)
- App Store review notes for guideline 1.4.1 (medical): diary only, no dosing
