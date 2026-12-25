# Decisions

## 2026-12-25 — Medicine bag scan

- **What:** one photo of a pharmacy medicine bag is read on device (Vision, ko + en) into medicine name, amount per dose, times a day, days, first day. The user reviews and edits every field before saving.
- **Principle 1 (never pre-fill doses):** the scan is a transcription of the user's own bag, not a suggestion. Values that are not printed stay "not set" (0); nothing is guessed. It never creates dose-interval timers. The review screen says so. This was requested directly by the owner and takes precedence over a literal reading of "never pre-fill".
- **Schema:** `Prescription` and `PrescribedDrug` were added to `SchemaV1` rather than a new `SchemaV2`, because V1 has never shipped and no V1 store exists outside development. From the first release on, every change goes through a new VersionedSchema + MigrationStage.
- **Filing rule:** a saved bag joins the episode that covers its first day; else the active episode if the course is still running; else it creates a closed past episode spanning the course, so old bags build illness history.
- **Backups:** prescriptions are in the JSON backup and CSV export. The bag photo is left out to keep daily backups small, so it does not survive a restore.
- **Text size:** all text is body size or larger (owner rule); caption/footnote/subheadline were raised to body.
- **Project file:** `Mend.xcodeproj` is committed so the project opens and builds in Xcode without running XcodeGen. Regenerate with `xcodegen generate` after editing `project.yml`.

## 2026-12-25 — Release setup

- **Icon:** a heart with a bandage on the app's coral. No cross shape, because the red cross emblem is legally protected.
- **Names:** "다나음" had no match in the KR or US App Store search. "Mend" is used by many health apps, so the English store name is "Mend: Family Sick Day Diary". This was a store search, not a trademark check.
- **English copy does not lead with scanning.** The parser is built for Korean pharmacy bags; US-style labels are not read reliably.
- **Sample data** (`App/DemoData.swift`, Watch demo context) exists in Debug builds only and is used for store captures.
