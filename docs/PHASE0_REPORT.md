# Phase 0 report (in progress)

## Done
- `xcodegen generate`; Mend, MendWidget, MendWatch and MendTests build with no errors. The original source compiled unchanged.
- 27 tests pass on the iPhone 18 Pro simulator: the 14 original logic tests, LogService tests (auto episode, backdated entry extends start, one active episode per person), prescription parser/schedule tests, and an end-to-end text recognition test on a rendered bag.
- Verified on simulator (ko): seed flow, Today with active episode and "Taking now", History calendar and episode list.
- DEBUG launch arguments `-demo YES` and `-tab N` for screenshots and UI checks.

## Not done / not verified
- Device build: `xcodebuild` reports "No Accounts", so App Groups / HealthKit profiles cannot be created from the command line. Needs an Apple ID signed in to Xcode (team QGAQ3AY3R3 is set in `project.yml`).
- Camera capture and recognition of real, photographed bags (only a rendered bag was tested). Bag layouts vary; expect parser tuning.
- `Mend.storekit`, accessibility audit, Watch → iPhone logging, widget refresh, notifications, PDF render, backup round trip.
- Two warnings: unused Korean App Shortcut phrases in `AppShortcuts.xcstrings`.

## Next
- Remaining Phase 0 items above, then prescriptions in backup/export.
