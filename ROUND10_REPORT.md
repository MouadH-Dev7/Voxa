# ROUND 10 — Maintenance Fixes Report

Date: 2026-12-18
Project: Voxa Flutter Android (`C:\Users\mouad\Desktop\Melo`)

## Scope

Round 10 fixes five maintenance issues only:

1. M4A/library indexing `ArgumentError` caused by decoding raw filenames containing `%`, Arabic text, `#`, etc.
2. Saved-file indexing failure semantics: a saved, still-readable file must not be marked failed just because library indexing threw.
3. Bounded video-only DASH 403 handling with a video-specific Arabic message, safe redacted diagnostics, temp cleanup, and telemetry-only speed-drop logging.
4. Duplicate/rapid-tap blocking must be source + format/quality aware; failed/cancelled jobs must never block; same-format active duplicates keep the exact Arabic duplicate message.
5. Safe Unicode filename sanitization (unsafe characters, control characters, reserved Windows names, surrogate-safe length cap, collision handling).

Out of scope and not changed: `pages/*.html`, `on_audio_query` Gradle fixes, ABI splits, `compileSdk`/`targetSdk`, Gradle settings, new dependencies, new state management/database, and deferred Phase 2A–2G. `audio_session` was not executed/integrated. Playback, `audio_service`, `just_audio`, library/playlists/favorites/history, FFmpeg DASH muxing + MediaMuxer fallback, Round 7 403 handling, and Round 9 Phase 2.5 save behavior were preserved.

## PRE-EDIT FINDINGS

Findings gathered while inspecting the relevant files before/during the Round 10 edit pass:

1. **Library indexing (`lib/providers/library_provider.dart`)**
   - `addImportedTrack` deduplication relied on `_extractVideoFormatTag`, which decoded raw paths/URIs (`Uri.decodeFull`/`Uri.parse`-style decoding). Raw filenames containing `%`, `!`, `#`, Arabic text, or malformed percent sequences could throw `ArgumentError`/`FormatException` while indexing an already-saved, readable file.
   - The callback contract mixed "already exists" (`false`) with thrown errors, making it hard for the importer to distinguish expected duplicate outcomes from real indexing failures.

2. **Saved-file indexing semantics (`lib/providers/import_provider.dart`, `lib/features/import/screens/import_center_screen.dart`)**
   - Any exception from the indexing callback marked an otherwise saved and verified job as `failed` with `indexingFailed`, even when the media file was still present and readable. There was no warning state and no retry-index-only action that avoided re-downloading.
   - `ImportJob` had no persisted fields for an indexing warning, and the history card had no retry-index UI.

3. **DASH/stream 403 and telemetry (`lib/core/services/media_download_service.dart`)**
   - The shared stream downloader did not clearly distinguish video-only vs audio-only streams for persistent HTTP 403 user messaging, and diagnostics/probe result logging lacked a bounded, stream-type-aware path (`_HeadProbeResult` had no `statusCode` for safe probe logging).
   - Persistent 403 retry/refresh needed explicit bounding to one refresh attempt per stream with temp cleanup and redacted diagnostics only.
   - For DASH audio 403 refreshes, selecting `refreshed.downloadUrl` would retry the video URL instead of the refreshed `muxAudioUrl`.
   - There was no deterministic, telemetry-only speed-drop detector (prior fast rate ≥ 300 KB/s within 15 s, then < 100 KB/s sustained ≥ 2 s) and no guarantee that a speed drop never rotates URLs.

4. **Duplicate blocking (`lib/providers/import_provider.dart`, existing tests)**
   - Duplicate detection matched active/completed jobs by `videoId` or normalized source URL only, ignoring format/quality. An active M4A download blocked starting an MP4 of the same video, and completed duplicate checks were not format/quality-aware.
   - Matching logic needed to exclude failed/cancelled jobs and remain robust to rapid taps before the queue pump runs.

5. **Filename sanitization (`lib/core/services/media_download_service.dart`, `youtube_download_service.dart` shim)**
   - `MediaFileNameUtils` did not strip `%`, `#`, `&`, `!`, or all control characters, did not cap titles by Unicode code points without splitting surrogate pairs, and did not protect reserved Windows device names (`CON`, `NUL`, `COM1`, `LPT1`, etc.). The appended `[videoId]` suffix could be affected by naive post-build truncation.

## Fixes Implemented

### 1. Safe library tag extraction and typed indexing outcome

- `LibraryProvider._extractVideoFormatTag` now scans the raw filename/path/URI directly with `r'\[([A-Za-z0-9_-]{11})\]'` using the last match, extracts a trailing extension via regex, lowercases it, and is wrapped in a catch-all returning `null`. It never calls URI decoding/parsing on the raw filename.
- Added `LibraryIndexOutcome { added, alreadyExists }` and `indexImportedTrack`; `addImportedTrack` delegates to it and still throws on real errors while returning `false` for already-existing entries.
- Added `@visibleForTesting LibraryProvider.extractVideoFormatTagForTest`.
- Handles Arabic titles, `%`, `#`, `!`, `&`, emoji, Windows-style paths, malformed percent sequences, and multiple bracketed tags.

### 2. Saved-file indexing warning and retry-index-only action

- `ImportJob` gained persisted `libraryIndexingFailed` / `libraryIndexingWarning` fields with map round-trip support and backfill defaults, plus `ImportJob.indexingWarningMessage = 'حُفظ الملف لكن تعذرت إضافته للمكتبة تلقائيًا'`.
- `ImportProvider._runJob`:
  - Verifies readability after save as before.
  - If indexing throws and the saved file is still readable, the job becomes `completed` with `libraryIndexingFailed = true` and the warning; the error is logged via redacted `ImportLogger.logError`.
  - If indexing throws and the saved file is no longer readable, the job still fails with `ImportErrorCode.indexingFailed` (no completion warning).
  - Indexing callback returning `false` ("already exists") is treated as successful indexing with no warning.
- Added `ImportProvider.retryIndex(id)`:
  - Only operates on completed jobs; verifies the saved file is readable; re-runs only the indexer (never downloads/saves again).
  - Clears warning flags on success (including "already exists"); keeps the job completed with the warning on ongoing indexing failure or unavailable file.
- `ImportProvider.retry`, `_finish`, `_runJob`, `markLocationDeleted`, and `load()` reset stale warning fields appropriately.
- `_HistoryJobCard` shows the warning and an `إعادة إضافة للمكتبة` button wired through `_retryIndex`.
- `_pump` now guards each job with per-job try/catch and cleans queue state in `finally`.

### 3. Bounded video-only DASH 403 and telemetry-only speed-drop detection

- `_downloadStreamToPart` now explicitly bounds 403 handling to the initial attempt plus one refresh attempt; persistent 403 deletes the partial file and:
  - Uses `videoSourceForbiddenMessage` (`'تعذر تنزيل الفيديو من هذا المصدر. يمكنك اختيار تنزيل الصوت فقط إذا كان متاحًا.'`) for video/video-only streams.
  - Preserves the existing audio/YouTube protection message (`'تعذر التنزيل بسبب حماية YouTube، حاول لاحقًا'`).
  - Logs redacted diagnostics via `ImportLogger` (`stream_transfer_start`, `stream_probe_result`, `http_403_wait_and_refresh`, `http_403_refresh_result`, `http_403_persistent`) with no URLs, tokens, cookies, auth headers, or signed query parameters.
- `_HeadProbeResult` now carries `statusCode` for safe probe diagnostics.
- DASH video/audio calls pass `streamKind` / `isVideoStream`. On 403 refresh, DASH audio now selects the refreshed `muxAudioUrl` (and its `muxAudioHeaders` when present) instead of incorrectly reusing the refreshed video `downloadUrl`.
- Added deterministic telemetry-only `DownloadSpeedDropDetector`:
  - Requires prior rate ≥ 300 KB/s within the last 15 s, followed by rate < 100 KB/s sustained ≥ 2 s.
  - Emits at most once per stream; byte restarts (negative delta) and `resetForRetry()` clear stale history.
  - Wired into `_downloadStreamToPart` progress reporting; logs `stream_speed_drop_telemetry` with `urlRotation=none` and never rotates or changes URLs.
- Temp `.part` files are removed on persistent failure and existing DASH/mux cleanup paths are unchanged.

### 4. Source + format/quality aware duplicate blocking

- `ImportJob` gained `dedupeKey` / `effectiveDedupeKey`; `startDownload` computes a dedupe key from `source.dedupeKey`, format ID, and quality label.
- Active and completed duplicate checks require matching dedupe keys; failed/cancelled jobs are excluded because they are neither active nor completed.
- Same-format active duplicates still return `ImportStartStatus.alreadyInProgress` with the exact message `'هذا الفيديو قيد التنزيل بالفعل'`; completed duplicates return `alreadyDownloaded` with `'سبق تنزيل هذا الفيديو'`.
- Different formats/quality variants can be queued independently; `forceRedownload`/`allowDuplicate` bypass completed-job blocking as before.
- `cancel` clears the per-job cancel flag for queued-only jobs so stale flags cannot affect later retries.

### 5. Safe Unicode filename sanitization

- `MediaFileNameUtils` now:
  - Replaces `< > : " / \ | ? * % # & !` plus C0/C1 control characters with spaces and collapses whitespace.
  - Trims leading/trailing dots and spaces.
  - Caps the title at 80 Unicode code points using `runes` (never splits surrogate pairs), then re-trims.
  - Renames reserved Windows stems (`CON`, `PRN`, `AUX`, `NUL`, `COM1`–`COM9`, `LPT1`–`LPT9`) before the first dot (e.g. `con.txt` → `con_.txt`).
  - Uses `melo_audio` fallback for empty results; the `YouTubeDownloadService` shim keeps its `youtube_audio` fallback.
  - `buildFileName` sanitizes the title before appending `[sourceId].<extension>` and preserves collision suffixes (`(2)`, `(3)`, …).

## Tests Added / Updated

Test count increased from the verified baseline of 100 to **118 passing tests** (+18).

- `test/import_test.dart`
  - Updated filename sanitization tests for unsafe character stripping, control characters, reserved Windows names, Unicode code-point truncation/surrogate pairs, and unchanged collision behavior.
  - Added Round 10 library indexing tests: raw tag extraction with `%`/Arabic/emoji/malformed sequences, indexing multiple percent/Arabic filenames without `ArgumentError`, and typed `LibraryIndexOutcome`.
  - Added `ImportJob` warning field map round-trip/backfill test.
  - Updated/replaced indexing failure test: readability failure still fails; indexing exception on readable saved file keeps `completed` + warning; retry-index succeeds without re-download; missing/unreadable retry is safe; callback `false` is success; disappeared-file indexing exception still fails with `indexingFailed`.
  - Updated/replaced duplicate test: same active format blocked with exact message; different format allowed; quality variants distinct; completed format-aware blocking; forceRedownload; failed/cancelled never block.
- `test/source_resolver_and_downloader_test.dart`
  - Added `DownloadSpeedDropDetector` unit tests: thresholds, 15 s lookback, slow sustain, at-most-once emission, negative-delta restart, and `resetForRetry`.
  - Added DASH video-only persistent 403 test: one refresh only, video message, HTTP status/code, no audio request, zero mux calls, empty temp dir, redacted logs with no signed/token secrets.
  - Added DASH audio 403 refresh test verifying refreshed `muxAudioUrl` is used instead of the video URL.
  - Added speed-drop telemetry integration test: logs once with `urlRotation=none`, single requested URL, no query-secret leakage in redacted report.

## Verification Results

Ordered validation was run successfully:

| Gate | Command | Result |
|---|---|---|
| Format | `dart format lib test` | Completed; 48 files checked, 5 formatted (no errors) |
| Static analysis | `flutter analyze` | **No issues found!** (5.0 s) |
| Unit/widget tests | `flutter test` | **118 tests passed, 0 failed** (~23 s) |
| Kotlin compile | `$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'; .\android\gradlew.bat -p android :app:compileDebugKotlin --no-daemon --console=plain` | **BUILD SUCCESSFUL**, exit code 0 (161 actionable tasks, 4 executed / 157 up-to-date) |
| Debug APK build | `flutter build apk --debug` | **Success**, `build\app\outputs\flutter-apk\app-debug.apk` (exit code 0, ~38 s) |

Notes:
- The first Gradle invocation through PowerShell displayed `BUILD SUCCESSFUL` but showed a pipeline exit code 1 due to PowerShell native command/stderr handling; re-running the exact same command with output redirected to a log file reported `GRADLE_EXIT=0` and `BUILD SUCCESSFUL`.
- `flutter pub upgrade` was not run. No dependencies were added.

## Verification Categories

### Verified in this environment
- `flutter analyze` clean.
- All 118 Flutter unit/widget tests passing (mock HTTP clients, fake storage/importer/muxer, in-memory SharedPreferences).
- Dart formatting clean.
- Android debug Kotlin compilation and debug APK assembly successful.

### Mock-only test coverage
- All new DASH 403, refresh, cleanup, telemetry, indexing, duplicate, and filename tests use local fakes/stubs (`_StubHttpClient`, `_FakeMediaStorage`, `_FakeDashMuxer`, fake importers/resolvers) and do not contact real YouTube/CDN endpoints or real Android MediaStore/FFmpeg.
- The speed-drop integration test uses real Dart timers/stream delays against a fake in-process HTTP stream to exercise the production progress wrapper; threshold math is also covered deterministically by direct `DownloadSpeedDropDetector` unit tests.

### Device-tested
- **NOT TESTED.** No physical Android device or emulator validation was performed in this environment. Real-device network 403s, MediaStore publishing, on-device FFmpeg/MediaMuxer muxing, playback/library UI flows, and real speed-drop behavior were not exercised on a device.

Exact commands to run device validation when a device/emulator is connected:

```powershell
flutter devices
flutter run -d <device-id>
# or install the built debug APK:
adb install -r build\app\outputs\flutter-apk\app-debug.apk
```

Recommended manual device checks:
1. Download an M4A/MP4 video whose title contains Arabic + `%` + `#` + `!`; confirm completion, library indexing, and playback.
2. Simulate or encounter a video-only DASH 403; confirm the video-specific Arabic message appears, at most one refresh occurs, and temp files are cleaned.
3. Force an indexing exception / missing file scenarios; confirm completed job warning + `إعادة إضافة للمكتبة` behavior and no duplicate re-download.
4. Rapid-tap two formats of the same video; confirm only same-format duplicates are blocked with the exact Arabic message and failed/cancelled jobs do not block retries.

### Untested / out of scope
- Real YouTube CDN / signed URL behavior and actual long-running network speed-drop telemetry on device.
- Android MediaStore/Android 13+ storage permissions, on-device filename publishing edge cases, real FFmpeg/MediaMuxer binaries.
- Any device/emulator UI or performance validation.
- Deferred Phase 2A–2G work items (including `audio_session` integration/interruptions/ducking) were intentionally not implemented or executed; they remain documented as deferred only.

## Deferred Items (Documented Only)

- **Phase 2A–2G**: previously deferred stabilization items remain out of scope for Round 10 and were not implemented or executed. No new state management, database, dependencies, or `audio_session` integration was added. This report makes no claim of completion for those phases.
