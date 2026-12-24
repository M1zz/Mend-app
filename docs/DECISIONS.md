# Decisions

## 2026-12-25 — Medicine bag scan

- **What:** one photo of a pharmacy medicine bag is read on device (Vision, ko + en) into medicine name, amount per dose, times a day, days, first day. The user reviews and edits every field before saving.
- **Principle 1 (never pre-fill doses):** the scan is a transcription of the user's own bag, not a suggestion. Values that are not printed stay "not set" (0); nothing is guessed. It never creates dose-interval timers. The review screen says so. This was requested directly by the owner and takes precedence over a literal reading of "never pre-fill".
- **Schema:** `Prescription` and `PrescribedDrug` were added to `SchemaV1` rather than a new `SchemaV2`, because V1 has never shipped and no V1 store exists outside development. From the first release on, every change goes through a new VersionedSchema + MigrationStage.
- **Filing rule:** a saved bag joins the episode that covers its first day; else the active episode if the course is still running; else it creates a closed past episode spanning the course, so old bags build illness history.
- **Not yet in backups:** prescriptions are not part of the JSON backup/CSV export. Must be added before release (photo excluded or stored as a sidecar file).
- **Text size:** all text is body size or larger (owner rule); caption/footnote/subheadline were raised to body.
- **Project file:** `Mend.xcodeproj` is committed so the project opens and builds in Xcode without running XcodeGen. Regenerate with `xcodegen generate` after editing `project.yml`.
