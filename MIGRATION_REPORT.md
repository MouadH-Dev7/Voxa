# Voxa Android – Import & Download Audit, Root Cause Analysis & Migration Report

## 1. Root Cause Analysis (RCA)

Auditing the original import pipeline (`AndroidManifest.xml` → `ShareIntentService` → `ShareIntentCoordinator` → `ImportProvider` → `YouTubeDownloadService` → `MediaStore` → `LibraryProvider`) revealed multiple compounding root causes:

1. **Unconditional YouTube Stream Extraction & Misleading Generic Error**
   - **Files:** `lib/core/services/youtube_download_service.dart`, `lib/providers/import_provider.dart`
   - **Evidence:** `YouTubeDownloadService.download()` called `_youtube.videos.streams.getManifest(videoId)` and `_youtube.videos.streams.get(stream)` directly without a JS challenge solver or PO tokens. When YouTube rejected `androidSdkless` / `tv` clients (HTTP 403 / unplayable / decipher failure), `_youtubeErrorMessage` and `_genericErrorMessage` collapsed the failure into `'تعذّر استخراج الصوت. حاول لاحقًا'`, while discarding `StackTrace` and leaving `debugError` invisible in logs/UI.
   - **Fix:** Removed all `streams.getManifest` / `streams.getHttpLiveStreamUrl` calls. Separated source inspection (`SourceResolver`) from downloading (`RealMediaImporter`). YouTube links now resolve metadata only and show an honest preview card with `"YouTube لا يوفّر تنزيلًا مباشرًا داخل Voxa.\nيمكنك فتح الفيديو في YouTube."` and a `"افتح في YouTube"` button (`url_launcher`), with no progress bar or fake download state.

2. **Conflation of Share Intake with Immediate Download & Cold-Start Race**
   - **Files:** `lib/core/services/share_coordinator.dart`, `lib/main.dart`, `lib/providers/import_provider.dart`
   - **Evidence:** `ShareIntentCoordinator._handle()` rejected any non-YouTube URL, and when `importAutoStartOnShare` was enabled, immediately called `imports.startImport(url)` (creating an active `queued -> resolving` job with an indeterminate progress bar). In `main.dart`, `importProvider.load()` ran asynchronously (`unawaited`), while `ShareIntentCoordinator.start()` ran in `addPostFrameCallback` without awaiting `importProvider.load()`, creating a race on duplicate detection and job ordering.
   - **Fix:** Added `ImportProvider.ready` completer awaited by `handleSharedInputs()`, separated `inspectInput()` / preview from `startDownload()`, and ensured YouTube links never auto-start downloads.

3. **Limited Share Intent Support (No Local Media, No Multi-Item Shares)**
   - **Files:** `android/app/src/main/AndroidManifest.xml`, `lib/core/services/share_intent_service.dart`
   - **Evidence:** `AndroidManifest.xml` only declared `ACTION_SEND` for `text/plain`, and `ShareIntentService._firstSharedText()` discarded all items after the first and ignored `SharedMediaType` and `mimeType`.
   - **Fix:** Added `ACTION_SEND` and `ACTION_SEND_MULTIPLE` filters for `audio/*` and `video/*`, added `<queries>` for `https`/`http` `ACTION_VIEW` (required for `url_launcher` on Android 11+), and upgraded `ShareIntentService` to emit `List<SharedMediaInput>` preserving `type` and `mimeType`.

4. **Missing Direct Media Probing, HTML Rejection, Range Resume, and Format Selection**
   - **Files:** `lib/core/services/youtube_download_service.dart`, `lib/features/import/screens/import_center_screen.dart`
   - **Evidence:** No HTTP probe existed for direct MP4/MP3/M4A/WebM links, no HTML response rejection existed, no Range resume existed, and no format selector existed.
   - **Fix:** Implemented `SourceResolver` (HTTP `HEAD` + bounded ranged `GET` fallback, redirect handling, HTML/JSON rejection, status mapping for 401/403/404/429/5xx), `RealMediaImporter` (Range `206` resume, bounded transient retries, speed/ETA telemetry, 0-byte rejection, temp cleanup), `FormatSelectorSheet`, and native Android `MediaExtractor` + `MediaMuxer` lossless AAC-to-M4A extraction in `MainActivity.kt`.

5. **MediaStore Verification Gap, API 29 Permission Edge Case, and Missing Automatic Library Indexing**
   - **Files:** `lib/core/services/youtube_download_service.dart`, `lib/providers/import_provider.dart`, `android/app/src/main/AndroidManifest.xml`
   - **Evidence:** `YouTubeDownloadService._publishToMediaStore()` only checked `sdk < 29` for `Permission.storage`, whereas `media_store_plus` `0.1.3` uses direct `File.copy` for `_sdkInt <= 29` (including API 29). Furthermore, `ImportProvider` marked jobs `completed` immediately without verifying readability of `content://` URIs and without indexing into `LibraryProvider`.
   - **Fix:** Added `AndroidMediaStorage` with `sdk <= 29` storage permission handling, native `verifyContentUriReadable` verification via `ContentResolver`, strict post-save verification, and an explicit `indexing` stage calling `LibraryProvider.addImportedTrack` before transitioning to `completed`.

6. **Swallowed Exceptions & Unredacted Diagnostics**
   - **Files:** `lib/core/services/youtube_download_service.dart`, `lib/providers/import_provider.dart`, `lib/core/services/share_intent_service.dart`, `lib/core/services/foreground_import_notifications.dart`
   - **Evidence:** Multiple `catch (_) {}` blocks silently dropped errors and stack traces.
   - **Fix:** Added `ImportFailure` (16 typed `ImportErrorCode`s) and `ImportLogger` (debug-only `debugPrint` + in-memory ring buffer + secret/token/cookie redaction + copyable debug diagnostics sheet).

---

## 2. Explicit Decision on `youtube_explode_dart`

- `youtube_explode_dart` (`^3.1.0`) is **KEPT strictly for metadata only** inside `ExplodeYouTubeMetadataClient` (`lib/core/services/source_resolver.dart`), using `_youtube.videos.get(videoId)` to fetch title, author, duration, and thumbnail URL, with an HTTP fallback to YouTube's public `oembed` endpoint.
- `_youtube.videos.streams.getManifest` and `_youtube.videos.streams.getHttpLiveStreamUrl` are **NOT called anywhere** in the codebase.

---

## 3. New / Modified Files Summary

| File | Role |
|---|---|
| `pubspec.yaml` | Added `url_launcher: ^6.3.3` and direct `http: ^1.7.0` |
| `android/app/src/main/AndroidManifest.xml` | Switched main activity to `.MainActivity`, added audio/video `SEND`/`SEND_MULTIPLE` filters, added `https`/`http` `<queries>` |
| `android/app/src/main/kotlin/com/example/melo/MainActivity.kt` | Extended `AudioServiceActivity`; added `com.example.melo/media_tools` for native AAC→M4A extraction and `content://` readability verification |
| `lib/core/services/import_failure.dart` | `ImportErrorCode`, `ImportFailure`, `ImportException` |
| `lib/core/services/import_logger.dart` | Debug-only structured logging with secret redaction & report export |
| `lib/core/services/media_source.dart` | `MediaSourceType`, `MediaFormatId`, `MediaFormatOption`, `ResolvedMediaSource` |
| `lib/core/services/source_resolver.dart` | `SourceResolver`, `ExplodeYouTubeMetadataClient`, `AuthorizedMediaProvider` |
| `lib/core/services/media_storage_service.dart` | `MediaStorage`, `AndroidMediaStorage` (`Music/Voxa/` + private fallback + verification) |
| `lib/core/services/media_download_service.dart` | `MediaImporter`, `RealMediaImporter`, `AndroidAudioFormatConverter`, `MediaFileNameUtils` |
| `lib/core/services/youtube_download_service.dart` | Compatibility shim for filename utilities only (no stream extraction) |
| `lib/core/services/youtube_url_utils.dart` | Added `extractOriginalUrl` and `extractAnyHttpUrl` |
| `lib/core/services/share_intent_service.dart` | Multi-item + typed `SharedMediaInput` intake |
| `lib/core/services/share_coordinator.dart` | Cold/warm start routing through `ImportProvider.handleSharedInputs` |
| `lib/providers/import_provider.dart` | 12-state lifecycle, preview/format separation, strict completion & indexing gate |
| `lib/providers/library_provider.dart` | Updated imported album label & added `trackForLocation` |
| `lib/features/import/widgets/format_selector_sheet.dart` | Snaptube-style dynamic format selection bottom sheet |
| `lib/features/import/screens/import_center_screen.dart` | Preview card, honest YouTube card + `url_launcher`, progress/speed/ETA, play button, debug diagnostics sheet |
| `lib/features/settings/screens/settings_screen.dart` | Updated import center entry label |
| `lib/main.dart` | Wired `SourceResolver`, `RealMediaImporter`, and `library.addImportedTrack` |
| `test/import_test.dart` & `test/source_resolver_and_downloader_test.dart` | Comprehensive unit, integration, and widget tests |

## 4. Round 7 - HTTP 403 Forbidden fixes

| Area | Change |
|---|---|
| `lib/core/services/media_download_service.dart` | 4s post-issuance delay for YouTube streams; bounded `Range` on every request (HEAD and GET); `Accept`, `Accept-Encoding` and YouTube `Referer` headers; one 403 retry after 5s with a refreshed stream URL; Arabic protection message on a persistent 403. |
| `lib/providers/import_provider.dart` | Supplies `refreshFormat` (re-resolves the YouTube source) to the importer. |
| `test/source_resolver_and_downloader_test.dart` | Bounded-Range expectations plus 403 refresh/persistent tests. |
| `test/import_test.dart` | Fake importer accepts the optional `refreshFormat` callback. |

Piped stays a fallback only: `CompositeYouTubeStreamResolver` calls it only when the native resolver throws a non-terminal resolution error; a download-time 403 never switches backends.

## 4. Round 8A - All Native Formats & DASH Video-Only Mux

| Area | Change |
|---|---|
| `lib/core/services/youtube_stream_resolver.dart` | Removed audio deduplication. `sortAudioStreams` keeps every distinct bitrate (M4A/AAC first, then WebM/Opus, descending bitrate). `sortVideoStreams` keeps one stream per `(container, height, videoOnly)` sorted by descending height (muxed first at equal height). Added `fps` and `codec` to `YouTubeVideoStreamOption`. Piped stays a strict fallback only. |
| `lib/core/services/media_source.dart` | `MediaFormatOption` gains `needsMux`, `muxAudioUrl`, `muxAudioHeaders`, `muxAudioEstimatedBytes` (serialized in `toMap`/`fromMap`). |
| `lib/core/services/source_resolver.dart` | `buildYouTubeFormatOptions` now emits every audio bitrate and every resolution. DASH video-only MP4 options set `needsMux=true` paired with the highest-bitrate M4A/AAC stream; WebM video-only options remain listed as unsupported with `صيغة الفيديو هذه غير مدعومة للدمج على هذا الجهاز`. Piped fallback unchanged. |
| `android/app/src/main/kotlin/com/example/melo/MainActivity.kt` | `mapAudioStream`/`mapVideoStream` return all native streams with `url`, `mimeType`, `container`, `bitrateKbps`, `heightP`, `fps`, `codec`, `approxBytes`, `isVideoOnly`, `headers`. Added `media_tools.muxDashMp4` using Android `MediaExtractor` + `MediaMuxer` (no FFmpeg, no transcoding): muxes H.264/H.265 video-only MP4 with AAC audio-only M4A into MP4, preserving rotation metadata. Unsupported codecs return Arabic error codes. |
| `lib/core/services/media_download_service.dart` | Added `DashMuxer` / `AndroidDashMuxer` bridge to `muxDashMp4` and `ImporterStage.muxing`. `_importDashMux` downloads video-only then best audio (M4A preferred), aggregates weighted progress, reports the muxing stage, checks the muxed file is non-empty, saves through the normal `MediaStorage` verification flow, and deletes all temporary files on success, failure, or cancel. |
| `lib/providers/import_provider.dart` | Added `muxing` status with `جارٍ دمج الصوت والفيديو...`; `refreshFormat` passes the selected format so 403 retries stay pinned to the same audio/video pair. |
| `lib/features/import/widgets/format_selector_sheet.dart` | Redesigned sheet with `الموسيقى` and `فيديو` sections, format/bitrate/size metadata, `مدمج` vs `يتطلب دمج الصوت` badges, default highlight for highest M4A audio and highest muxed MP4 video, and preview count line (`X صيغة صوتية • Y فيديو`). |
| `test/source_resolver_and_downloader_test.dart`, `test/import_test.dart` | Updated existing format/dedup tests for full lists; added Round 8A tests for all bitrates/resolutions, `needsMux` pairing, unsupported WebM video-only, successful DASH mux with weighted progress and temp cleanup, Arabic mux failure propagation, cancel during mux, and the redesigned sheet UI. |

Notes:
- MP3 remains intentionally skipped in this round (no FFmpeg / no transcoding).
- DASH muxing is validated only by Kotlin compilation (`:app:compileDebugKotlin`) and Dart unit tests with a fake muxer; no Android device was attached for on-device validation.
- Round 7 protections (4s post-issuance delay, bounded Range, headers, 403 retry, Piped fallback), playback, `audio_service`, library, playlists, favorites, and history are unchanged.

## 5. Round 8A-fix - Device-Observed Bug Fixes

| Area | Change |
|---|---|
| `lib/data/models/models.dart` | Extended `Track` with optional `mediaStoreUri`, `filePath`, `fileSizeBytes`, `videoId`, `formatLabel`; persisted them in `Track.toMap`/`Track.fromMap`. |
| `lib/core/services/music_scanner_service.dart` | Scanner now fills `mediaStoreUri` (from `content://` URI), `filePath` (`s.data`), and `fileSizeBytes` (`s.size`) so scanned and imported copies can be matched. |
| `lib/providers/library_provider.dart` | Canonical `_trackIdentityKey` prefers MediaStore URI, then canonical file path, then title+duration+size. Scanned tracks dedup against `importedTracks` by identity key or same title + duration within ±500 ms + exact size when both sizes are known; duplicates merge imported identity/title/artist with richer scanned album/art/genre/dateAdded/uri. Duplicate checks on `addImportedTrack` use the same matching plus the existing videoId+extension guard. Imported fields are persisted, and `trackForLocation` matches URI, MediaStore URI, path, and canonical path. Files under `Music/Voxa/` are hidden only when they match an imported track; user-added files stay visible. |
| `lib/providers/import_provider.dart` | `TrackIndexCallback` forwards optional `mediaStoreUri`, `videoId`, `formatLabel`, and `fileSizeBytes` from the completed result/selected format to the library indexer. |
| `lib/features/import/screens/import_center_screen.dart` | Manual "add to library" and "play completed" calls pass the same imported metadata fields. |
| `android/app/src/main/kotlin/com/example/melo/MainActivity.kt` | Root cause of zero videos: `handleYouTubeResolve` only read `info.videoStreams` (muxed) and ignored `info.videoOnlyStreams`. It now maps both lists with explicit `isVideoOnly` flags, dedups by URL, logs `YT_RESOLVE: audio=<n> video=<n> muxed=<n> videoOnly=<n>`, and returns explicit `no_video_streams` when both lists are empty. |
| `lib/core/services/youtube_stream_resolver.dart` | Added `YT_RESOLVE` debug counts for native and Piped parsing, kept Piped video-only MP4 streams instead of dropping them, mapped `no_video_streams` to an Arabic unsupported-source message, and included parsed counts in the empty-stream failure debug message. |
| `lib/features/import/widgets/format_selector_sheet.dart` | Replaced the old `M4A => جودة عالية`/fixed descriptor with bitrate thresholds: `<64 kbps` → `حجم صغير جدًا`; `64–96` → `جودة عادية`; `128–160` → `الأفضل للتشغيل على الهاتف`; `192+` → `جودة عالية`; WebM rows append `• Opus`. A 48K stream now reads `حجم صغير جدًا`, never `جودة عالية`. |
| `lib/core/services/media_download_service.dart` | Added optional `channel`/`isAndroid` constructor seams to `AndroidDashMuxer` (defaults unchanged) so the native `muxDashMp4` MethodChannel path is unit-testable. |
| `test/library_dedup_test.dart` | New tests: same MediaStore URI dedups with persisted enrichment; same title+duration without shared URI/size dedups; different duration keeps both; user-added `Music/Voxa/` file stays visible; imported fields persist and `trackForLocation` matches URI/path. |
| `test/source_resolver_and_downloader_test.dart` | Added full native-map fixture (5 audio bitrates, 2 muxed + 4 video-only) asserting 5 audio options, 6 video options, sorted order and `needsMux` flags; added mock-channel test proving a video-only format invokes `muxDashMp4` via `AndroidDashMuxer` and saves the muxed MP4. |
| `test/import_test.dart` | Updated the existing sheet test and added Arabic bitrate-label/Opus tests plus a sheet test rendering all 6 video rows from the resolver fixture with `مدمج` / `يتطلب دمج الصوت` badges and video-only selection returning `needsMux=true` + paired AAC URL. |

Notes:
- Unit-tested with `flutter test` (78 tests), `flutter analyze` (no issues), and Kotlin compile (`:app:compileDebugKotlin` BUILD SUCCESSFUL); not validated on a physical Android device because no device is attached.

## 6. Round 8A-fix-2 - Codec-Aware Video-Only Options

Goal: prevent users from downloading tens of MBs of VP9/AV1 WebM before the native Android DASH muxer rejects it.

| Area | Change |
|---|---|
| `android/app/src/main/kotlin/com/example/melo/MainActivity.kt` | Native `mapVideoStream` now emits `codecs` (raw NewPipeExtractor codec string, also kept in `codec`) and `isMuxable`. `isMuxable` is true only when `container == "mp4"` and the codec starts with `avc1`, `hev1`, or `hvc1`; VP9, AV1, and all WebM streams are false. |
| `lib/core/services/youtube_stream_resolver.dart` | `YouTubeVideoStreamOption` gains `codecs`, `isMuxable`, and `unsupportedForMux` (`isVideoOnly && !isMuxable`). Native parsing uses explicit `isMuxable`, derives it from `codecs` when absent, and keeps a legacy MP4 fallback for older payloads without codec metadata. Piped parsing now also keeps WebM entries and parses `codec`/`codecs` so VP9/AV1 rows can be classified. Video sorting is grouped: muxed first, then muxable video-only (H.264/HEVC MP4), then unsupported video-only; within each tier height desc and H.264 preferred over HEVC/VP9. Same-container duplicates prefer muxable codecs before bitrate. |
| `lib/core/services/media_source.dart` | `MediaFormatOption` gains `unsupportedForMux` (persisted in `toMap`/`fromMap`). |
| `lib/core/services/source_resolver.dart` | Video options are marked `unsupportedForMux` and `isSupported=false` when video-only is not muxable, with the Arabic reason `صيغة الفيديو هذه غير مدعومة للدمج على هذا الجهاز`. Mux audio pairing still selects only the highest-bitrate M4A/AAC stream (never WebM/Opus) and leaves unsupported rows unpaired. Tapping/importing an unsupported row is blocked by the existing `isSupported` guards. |
| `lib/features/import/widgets/format_selector_sheet.dart` | Video section now renders unsupported rows greyed out/disabled with badge `غير مدعوم على هذا الجهاز` instead of hiding them; supported video-only rows keep `يتطلب دمج الصوت` and selectable behavior. Disabled rows have no tap/download action and show no download button. Muxed rows keep `مدمج`. |
| `test/source_resolver_and_downloader_test.dart` | Added mixed-codec native fixture (H.264/HEVC MP4 muxable; VP9/AV1 WebM and VP9-in-MP4 unsupported), codec-derivation test, ordering/flag assertions, and a mux-pipeline test proving only the highest AAC M4A is downloaded (never the 160 kbps WebM/Opus stream). Updated existing order expectations for the new muxed -> video-only muxable -> unsupported sort. |
| `test/import_test.dart` | Added widget test: AVC 720p video-only renders selectable with `يتطلب دمج الصوت`, VP9 WebM rows render disabled with `غير مدعوم على هذا الجهاز`, disabled tap does not select/close the sheet, and selecting AVC returns `needsMux=true` paired with AAC M4A. |

Example format list for a typical 1080p YouTube video:

| Row | State |
|---|---|
| `MP4 (720p)` muxed | Selectable, badge `مدمج` |
| `MP4 (1080p)` video-only AVC (if YouTube provides H.264) | Selectable, badge `يتطلب دمج الصوت`; downloads highest AAC M4A and muxes |
| `WebM (1080p)` video-only VP9 (typical 1080p-only case) | Greyed/disabled, badge `غير مدعوم على هذا الجهاز`; shown if no H.264 option at that resolution |
| `MP4 (1440p)` video-only HEVC | Selectable, badge `يتطلب دمج الصوت` (HEVC supported by MediaMuxer on most modern devices) |
| `WebM (1440p)` video-only AV1 | Greyed/disabled, badge `غير مدعوم على هذا الجهاز` |
| Audio `M4A (AAC)` 128/64 kbps and `WebM (Opus)` 160 kbps | All selectable audio rows; for DASH muxing only highest AAC M4A is paired, never WebM/Opus |

Notes:
- Unit-tested with `flutter test` (82 tests), `flutter analyze` (no issues), and Kotlin compile (`:app:compileDebugKotlin` BUILD SUCCESSFUL). Not validated on a physical Android device because no device is attached; native MediaExtractor/MediaMuxer behavior with real YouTube VP9/AV1/H.264 streams remains to be confirmed on device.
