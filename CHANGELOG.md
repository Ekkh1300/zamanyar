# Changelog

## 1.2.0 — Unreleased

> APK built after merge — این نسخه هنوز منتشر نشده و فایل APK بعد از مرج ساخته می‌شود.

### Fixed
- Corrupt saved JSON no longer wipes all data: bad items are repaired or
  skipped, good items are kept, and the corrupt blob is backed up under
  `zamanyar_state_v1.corrupt.<timestamp>`. State schema is now versioned
  (`version: 2`) with a v1 → v2 migration.
- `newId()` can no longer collide when called in a tight loop (timestamp +
  counter + random).
- Fresh installs no longer ship fake sample tasks and focus sessions; the
  first-run stats are the user's own. "Clear all data" truly empties tasks
  and sessions.
- Deleted subjects no longer resurrect: default subjects are seeded only on
  first run (`seededSubjects`).
- Save race fixed: saves are chained in order and share one cached
  `SharedPreferences` instance; errors are logged, not swallowed silently.
- Focus timer survives an app restart (state persisted in
  `zamanyar_timer_v1`): a long gap stops the session as interrupted instead
  of counting hours of fake focus, a single tick is capped at 60s and then
  pauses, skipping logs the minutes actually focused (≥ 5 min), and
  finishing logs the real session length, not the preset.
- A corrupt date key (`DateTime.parse` in widget builds) can no longer
  crash the app: strict `tryFromKey()` validates `yyyy-MM-dd` by hand and
  `fromKey()` falls back to today.
- Deleting a subject also clears it from focus sessions, and the delete
  dialog says so.
- Weekly average now divides by elapsed days of the week, not always 7.
  The activity heatmap is driven by focus minutes; tasks alone can only
  reach level 1.
- The whole app no longer rebuilds on every change; only theme changes
  rebuild `MaterialApp`. Typing a name in Settings is debounced (500ms).
- Export/import of the full state as JSON (copy to clipboard / paste in a
  dialog); a corrupt import leaves the current data untouched.
  `android:allowBackup` is now `false`, matching the offline privacy claim.
- Release builds fail loudly without `key.properties` instead of silently
  debug-signing.
- Minors: emoji-safe avatar initial, donut legend shows 5 items everywhere,
  one shared `goalRatio()` (goal 0 → 0), an "All tasks" view sorted by date
  with per-day headers, validated time parsing (hour 0–23, minute 0–59),
  10/20-minute duration chips plus a numeric duration input (5–480 min),
  goal slider clamped on open, one shared `appVersion` constant, safe
  fallbacks for `labelSmall` and the theme extension, quote of the day based
  on the Jalali day, and a comment explaining the Jalali month-name clamp.

### Added
- Task recurrence: none / daily / weekly. Completing a recurring task
  auto-creates its next occurrence (+1 / +7 days).
- Jalali day occasions (1404–1405, fixed dates only — Nowruz, 12–13
  Farvardin, 14–15 Khordad, 20 Mehr, 13 Aban, 16 Azar, 22 Bahman, 29
  Esfand). Lunar holidays are deliberately excluded. Shown in the date
  picker and on today's card at home.
- Configurable break length (5 / 10 / 15 min) and a 15-minute long break
  after every 4 focus sessions; 10-minute focus preset added
  (10 / 15 / 25 / 45 / 60).
- CI: GitHub Actions runs `flutter pub get`, `flutter analyze` and
  `flutter test` on push/PR to main.
- Tests: `test/jalali_test.dart` (conversions, round-trips 2024–2027 and
  1403–1405, Esfand leap years, holidays, `tryFromKey`, week index),
  `test/app_state_test.dart` (corrupt data, migration, seeding, IDs,
  delete-subject, averages, recurrence, export/import) and extended
  `test/focus_timer_test.dart` (real-minute logging, skip rules).

### Not changed (deliberate)
- No foreground service / notification plugin for the timer: the timer
  still pauses when the app is frozen; interruptions are handled by
  stopping the session, not by keeping it alive in the background.
- `isMinifyEnabled` stays `false` (unverified).
- No `uuid` dependency for IDs.
- No lunar holidays in the Jalali table.

## 1.1.0

- Subjects section with inline subject creation and weekly goals.

## 1.0.0

- Initial release: today dashboard, tasks, Jalali calendar, Pomodoro focus
  timer, stats, subjects, offline storage.
