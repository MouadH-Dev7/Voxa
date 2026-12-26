package com.example.melo

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Build
import android.os.PowerManager
import android.util.Log
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import com.yausername.youtubedl_android.YoutubeDLResponse
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/** Resolves YouTube formats with yt-dlp and emits Voxa's existing channel shape. */
internal object YtDlpResolver {
    private const val TAG = "MeloYouTubeResolve"
    private const val PREFS = "melo_ytdlp"
    private const val LAST_UPDATE_CHECK = "last_update_check_ms"
    private const val UPDATE_INTERVAL_MS = 7L * 24L * 60L * 60L * 1000L
    private const val INFO_CACHE_DIR = "melo_ytdlp_info"
    private const val INFO_CACHE_TTL_MS = 30L * 60L * 1000L
    private const val FINAL_FORMAT_FALLBACK = "bv*+ba/b"
    private const val MAX_VERBOSE_LINES = 30
    private const val UPDATE_IDLE_WINDOW_MS = 10L * 60L * 1000L
    // yt-dlp's verbose output is only needed when diagnosing extraction in a
    // debug build; normal runs stay quiet to keep inspection fast.
    private const val VERBOSE_LOGS = false
    private val VIDEO_ID_REGEX = Regex("^[A-Za-z0-9_-]{11}$")
    private val PLAYER_CLIENT_LINE = Regex(
        "(?i)(extracting url|downloading webpage|player[_ ]?client|player api json|" +
            "player response|api json|mweb|ios client|android client|tv client|" +
            "web_safari|web_embedded|web client|jsc|nsig|n challenge|js challenge|" +
            "player_sku|requested format|format is not available|" +
            "downloading.*player|player.*downloading)"
    )

    private val updateLock = Any()
    @Volatile private var initialized = false
    @Volatile private var lastExtractionAtMs = 0L
    private val updateScheduled = AtomicBoolean(false)
    private val downloadActive = AtomicBoolean(false)
    private val resolveActive = AtomicBoolean(false)

    private data class CachedInfo(val text: String, val ageMs: Long)

    private data class VideoAttempt(
        val payload: Map<String, Any?>,
        val success: Boolean,
        val stage: String,
        val usedInfoJson: Boolean,
        val forbidden403: Boolean
    )

    fun resolve(
        context: Context,
        url: String,
        playerClient: String = "",
        metadataFallback: () -> Map<String, Any?>?
    ): Map<String, Any?> {
        val resolveClock = System.nanoTime()
        val initClock = System.nanoTime()
        val wasInitialized = initialized
        resolveActive.set(true)
        lastExtractionAtMs = System.currentTimeMillis()
        return try {
            ensureInitialized(context)
            Log.i(TAG, "DIAG yt_init_ms=${(System.nanoTime() - initClock) / 1_000_000} cold=${!wasInitialized}")

            val videoId = extractYouTubeVideoId(url)
            val cacheFile = videoId?.let { infoCacheFile(context, it) }
            val cached = readFreshInfoJson(cacheFile)
            var rawJson: String? = null
            var cacheHit = false
            if (cached != null) {
                Log.i(
                    TAG,
                    "DIAG yt_info_cache=hit age_ms=${cached.ageMs} " +
                        "videoIdPresent=${videoId != null}"
                )
                rawJson = cached.text
                cacheHit = true
            } else {
                Log.i(
                    TAG,
                    "DIAG yt_info_cache=miss reason=${
                        when {
                            cacheFile == null -> "no_video_id"
                            !cacheFile.exists() -> "missing"
                            cacheFile.length() <= 0L -> "empty"
                            else -> "expired"
                        }
                    } videoIdPresent=${videoId != null}"
                )
                // An expired copy is still better than a failed inspection: if
                // extraction fails, reuse it instead of waiting for a retry.
                val staleCache = readCachedInfoJson(cacheFile)
                try {
                    val request = YoutubeDLRequest(url).apply {
                        addOption("--no-playlist")
                        addOption("--cache-dir", File(context.filesDir, "ytdlp-cache").absolutePath)
                        if (VERBOSE_LOGS) {
                            // Per-player-client timings; all output is redacted.
                            addOption("-v")
                        }
                        if (playerClient.isNotBlank()) {
                            addOption(
                                "--extractor-args",
                                "youtube:player_client=$playerClient"
                            )
                            Log.i(TAG, "DIAG ytdlp_client_variant=$playerClient")
                        }
                        addOption("--dump-json")
                    }
                    val infoClock = System.nanoTime()
                    val verboseCount = AtomicInteger(0)
                    val response = synchronized(updateLock) {
                        YoutubeDL.getInstance().execute(request, null) { _, _, line ->
                            val elapsed = (System.nanoTime() - infoClock) / 1_000_000
                            logPlayerClientLine("resolve", elapsed, line, verboseCount)
                        }
                    }
                    Log.i(TAG, "DIAG yt_get_info_ms=${(System.nanoTime() - infoClock) / 1_000_000}")
                    if (response.exitCode != 0) {
                        Log.w(
                            TAG,
                            "DIAG yt_info_failed exit=${response.exitCode} " +
                                "stderr_tail=${safeDiagnosticTail(response.err)}"
                        )
                        throw IllegalStateException("yt-dlp info failed exit=${response.exitCode}")
                    }
                    val output = response.out.orEmpty()
                    val json = output.lineSequence()
                        .map { it.trim() }
                        .lastOrNull { it.startsWith("{") }
                        ?: throw IllegalStateException("yt-dlp returned empty info json")
                    if (cacheFile != null) writeInfoCache(cacheFile, json)
                    rawJson = json
                } catch (error: Exception) {
                    if (staleCache == null) throw error
                    Log.w(
                        TAG,
                        "DIAG yt_info_stale_reuse age_ms=${staleCache.ageMs} " +
                            "reason=${error.javaClass.simpleName}"
                    )
                    rawJson = staleCache.text
                    cacheHit = true
                }
            }

            val jsonText = rawJson
                ?: throw IllegalStateException("yt-dlp returned no info json")
            val result = parseInfoJson(jsonText)
            val audioCount = (result["audioStreams"] as? List<*>)?.size ?: 0
            val videoCount = (result["videoStreams"] as? List<*>)?.size ?: 0
            Log.d(TAG, "YT_DLP: audio=$audioCount video=$videoCount")
            Log.i(
                TAG,
                "DIAG yt_resolve_total_ms=${(System.nanoTime() - resolveClock) / 1_000_000} " +
                    "audio=$audioCount video=$videoCount cacheHit=$cacheHit"
            )
            result
        } catch (error: Exception) {
            // Keep diagnostics free of the user-provided URL and extractor output.
            Log.w(TAG, "DIAG yt_resolve_failed_ms=${(System.nanoTime() - resolveClock) / 1_000_000} type=${error.javaClass.simpleName}")
            Log.w(TAG, "YT_DLP: resolve failed (${error.javaClass.simpleName})")
            val metadata = try {
                metadataFallback()
            } catch (_: Exception) {
                null
            }.orEmpty()
            mapOf(
                "errorCode" to "yt_dlp_failed",
                "errorMessage" to "تعذر استخراج روابط الفيديو باستخدام yt-dlp.",
                "metadataOnly" to true,
                "audioStreams" to emptyList<Map<String, Any?>>(),
                "videoStreams" to emptyList<Map<String, Any?>>(),
                "resolverBackend" to "newpipe_metadata"
            ) + metadata
        } finally {
            resolveActive.set(false)
        }
    }

    fun downloadMergedVideo(
        context: Context,
        url: String,
        maxHeight: Int,
        outputBasePath: String,
        processId: String,
        formatSelector: String,
        formatCandidates: List<String> = emptyList(),
        formatBranches: List<String> = emptyList(),
        progress: (Float, Long) -> Unit
    ): Map<String, Any?> {
        downloadActive.set(true)
        lastExtractionAtMs = System.currentTimeMillis()
        return try {
            val urlInfo = describeYtDlpUrl(url)
            val videoId = extractYouTubeVideoId(url)
            if (urlInfo.kind != "youtubePage" || videoId == null) {
                // Never start yt-dlp on a signed googlevideo URL or any other
                // non-page link: the generic extractor would reject it after
                // several seconds. Callers go straight to their fallback.
                Log.w(
                    TAG,
                    "DIAG youtube_ytdlp_url_guard_blocked provided=${urlInfo.describe()} " +
                        "ytdlpStarted=false"
                )
                return mapOf(
                    "success" to false,
                    "errorCode" to "ytdlp_url_guard_blocked",
                    "errorStage" to "url_guard",
                    "stageLabel" to stageLabel("url_guard"),
                    "selectorBranch" to "url_guard",
                    "selectorAttempts" to 0,
                    "usedInfoJson" to false,
                    "detail" to urlInfo.describe()
                )
            }
            ensureInitialized(context)
            val appContext = context.applicationContext
            val powerManager = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
            val wakeLock = powerManager?.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "voxa:ytdlp_download_wakelock"
            )?.apply { setReferenceCounted(false) }
            val wifiManager = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            @Suppress("DEPRECATION")
            val wifiMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            val wifiLock = wifiManager?.createWifiLock(
                wifiMode,
                "voxa:ytdlp_download_wifilock"
            )?.apply { setReferenceCounted(false) }
            try {
                wakeLock?.acquire(2L * 60L * 60L * 1000L) // 2h safety cap
            } catch (_: Exception) {
            }
            try {
                wifiLock?.acquire()
            } catch (_: Exception) {
            }
            try {
                synchronized(updateLock) {
                FFmpeg.getInstance().init(context.applicationContext)
                val height = maxHeight.coerceIn(144, 4320)
                val primarySelector = formatSelector.takeIf { it.isNotBlank() }
                    ?: "bv*[height<=$height][vcodec^=avc1]+ba[acodec^=mp4a]/" +
                    "b[ext=mp4][height<=$height][acodec^=mp4a]"
                val selectors = buildList {
                    addAll(formatCandidates.filter { it.isNotBlank() })
                    if (isEmpty()) add(primarySelector)
                    if (last().trim() != FINAL_FORMAT_FALLBACK) add(FINAL_FORMAT_FALLBACK)
                }
                val branches = selectors.indices.map { index ->
                    formatBranches.getOrNull(index)?.takeIf { it.isNotBlank() }
                        ?: when {
                            index == 0 -> "avc1_m4a_preferred"
                            index == selectors.lastIndex &&
                                selectors[index].trim() == FINAL_FORMAT_FALLBACK ->
                                "merge_best_fallback"
                            else -> "fallback_$index"
                        }
                }

                val cacheFile = infoCacheFile(context, videoId)
                var lastAttempt: VideoAttempt? = null

                for ((index, selector) in selectors.withIndex()) {
                    val branch = branches[index]
                    val attemptNumber = index + 1
                    var usedInfoJson = false
                    var attempt: VideoAttempt
                    val freshCache = cacheFile.takeIf { isFreshInfoJson(it) }
                    if (freshCache != null) {
                        Log.i(
                            TAG,
                            "DIAG execute_info_json=hit branch=$branch " +
                                "age_ms=${System.currentTimeMillis() - freshCache.lastModified()}"
                        )
                        attempt = executeVideoAttempt(
                            context, url, height, selector, outputBasePath, processId,
                            branch, attemptNumber, freshCache, progress
                        )
                        usedInfoJson = attempt.usedInfoJson
                        if (!attempt.success && attempt.forbidden403) {
                            // Signed URLs in the cached info JSON expired: retry the
                            // same branch through a normal yt-dlp execution.
                            try {
                                freshCache.delete()
                            } catch (_: Exception) {
                            }
                            Log.i(TAG, "DIAG info_json_fallback reason=403 branch=$branch retry=normal")
                            attempt = executeVideoAttempt(
                                context, url, height, selector, outputBasePath, processId,
                                branch, attemptNumber, null, progress
                            )
                            usedInfoJson = false
                        }
                    } else {
                        if (cacheFile.exists()) {
                            try {
                                cacheFile.delete()
                            } catch (_: Exception) {
                            }
                        }
                        Log.i(
                            TAG,
                            "DIAG execute_info_json=miss branch=$branch " +
                                "reason=missing_or_expired"
                        )
                        attempt = executeVideoAttempt(
                            context, url, height, selector, outputBasePath, processId,
                            branch, attemptNumber, null, progress
                        )
                        usedInfoJson = false
                    }
                    if (attempt.success) {
                        Log.i(
                            TAG,
                            "DIAG selected_selector_branch=$branch attempts=$attemptNumber " +
                                "usedInfoJson=$usedInfoJson"
                        )
                        return@synchronized attempt.payload + mapOf(
                            "selectorBranch" to branch,
                            "selectorAttempts" to attemptNumber,
                            "usedInfoJson" to usedInfoJson
                        )
                    }
                    lastAttempt = attempt
                    if (attempt.stage != "format_selection") break
                    if (index < selectors.lastIndex) {
                        Log.i(
                            TAG,
                            "DIAG selector_branch_failed branch=$branch " +
                                "stage=${attempt.stage} next=${branches[index + 1]}"
                        )
                        // Clear partial outputs from the previous selector branch
                        // so the next branch starts cleanly with --continue.
                        val parent = File(outputBasePath).parentFile
                        val prefix = File(outputBasePath).name
                        parent?.listFiles()?.forEach { file ->
                            if (file.name == "$prefix.mp4" || file.name.startsWith("$prefix.")) {
                                try {
                                    file.delete()
                                } catch (_: Exception) {
                                }
                            }
                        }
                    }
                }
                lastAttempt?.payload ?: mapOf(
                    "success" to false,
                    "errorCode" to "ytdlp_no_attempt"
                )
            }
            } finally {
                try {
                    if (wifiLock?.isHeld == true) wifiLock.release()
                } catch (_: Exception) {
                }
                try {
                    if (wakeLock?.isHeld == true) wakeLock.release()
                } catch (_: Exception) {
                }
            }
        } catch (error: Exception) {
            val stage = classifyFailureStage(error.message.orEmpty())
            Log.e(
                TAG,
                "YT_DLP: video execute exception stage=$stage " +
                    "type=${error.javaClass.simpleName} " +
                    "details=${safeDiagnosticTail(error.message)}"
            )
            mapOf(
                "success" to false,
                "errorCode" to "ytdlp_download_failed",
                "exceptionType" to error.javaClass.simpleName,
                "errorStage" to stage,
                "stageLabel" to stageLabel(stage),
                "detail" to safeDiagnosticTail(error.message)
            )
        } finally {
            downloadActive.set(false)
        }
    }

    private fun executeVideoAttempt(
        context: Context,
        url: String,
        height: Int,
        selector: String,
        outputBasePath: String,
        processId: String,
        branch: String,
        attemptNumber: Int,
        infoJsonFile: File?,
        progress: (Float, Long) -> Unit
    ): VideoAttempt {
        val usingInfoJson = infoJsonFile != null
        val request = YoutubeDLRequest(url).apply {
            addOption("--no-playlist")
            addOption("--no-mtime")
            addOption("--continue")
            addOption("--concurrent-fragments", "8")
            addOption("--http-chunk-size", "2M")
            addOption("--retries", "15")
            addOption("--fragment-retries", "15")
            addOption("--file-access-retries", "10")
            addOption("--socket-timeout", "30")
            addOption("--retry-sleep", "http:exp=1:10")
            addOption("--retry-sleep", "fragment:exp=1:10")
            addOption("--merge-output-format", "mp4")
            addOption("--cache-dir", File(context.filesDir, "ytdlp-cache").absolutePath)
            if (VERBOSE_LOGS) addOption("-v")
            addOption("-f", selector)
            if (infoJsonFile != null) {
                addOption("--load-info-json", infoJsonFile.absolutePath)
            }
            addOption("-o", "$outputBasePath.%(ext)s")
        }
        val executeClock = System.nanoTime()
        val firstProgressLogged = AtomicBoolean(false)
        val verboseCount = AtomicInteger(0)
        val mode = if (usingInfoJson) "info_json" else "normal"
        Log.i(
            TAG,
            "YT_DLP: video execute start height=$height branch=$branch " +
                "attempt=$attemptNumber mode=$mode"
        )
        val response = YoutubeDL.getInstance().execute(request, processId) { percent, eta, line ->
            val elapsed = (System.nanoTime() - executeClock) / 1_000_000
            if (firstProgressLogged.compareAndSet(false, true)) {
                Log.i(
                    TAG,
                    "DIAG execute_first_progress_ms=$elapsed mode=$mode branch=$branch"
                )
            }
            if (line.isNotBlank()) {
                logPlayerClientLine("execute", elapsed, line, verboseCount)
            }
            progress(percent, eta)
        }
        Log.i(
            TAG,
            "DIAG execute_total_ms=${(System.nanoTime() - executeClock) / 1_000_000} " +
                "mode=$mode branch=$branch"
        )
        if (response.exitCode != 0) {
            val stderr = safeDiagnosticTail(response.err)
            val stage = classifyFailureStage(response.err.orEmpty())
            val forbidden403 = is403Failure(response.err.orEmpty())
            logFormatAndMergeLines(response.err)
            Log.e(
                TAG,
                "YT_DLP: video execute failed stage=$stage " +
                    "exit=${response.exitCode} branch=$branch mode=$mode " +
                    "stderr_tail=$stderr"
            )
            return VideoAttempt(
                payload = mapOf(
                    "success" to false,
                    "errorCode" to "ytdlp_download_failed",
                    "errorStage" to stage,
                    "stageLabel" to stageLabel(stage),
                    "selectorBranch" to branch,
                    "selectorAttempts" to attemptNumber,
                    "usedInfoJson" to usingInfoJson,
                    "detail" to stderr,
                    "exitCode" to response.exitCode
                ),
                success = false,
                stage = stage,
                usedInfoJson = usingInfoJson,
                forbidden403 = forbidden403
            )
        }
        val output = File("$outputBasePath.mp4")
        val actualOutput = output.takeIf { it.isFile && it.length() > 0L }
        val selectionReason = "exact_merged_mp4_only"
        logTempOutputInventory(File(outputBasePath).parentFile, outputBasePath)
        logFormatAndMergeLines(response.err)
        if (actualOutput == null || !actualOutput.isFile || actualOutput.length() <= 0L) {
            Log.e(TAG, "YT_DLP: video execute failed stage=postprocess code=output_missing branch=$branch")
            return VideoAttempt(
                payload = mapOf(
                    "success" to false,
                    "errorCode" to "ytdlp_output_missing",
                    "errorStage" to "merge",
                    "stageLabel" to stageLabel("merge"),
                    "selectorBranch" to branch,
                    "selectorAttempts" to attemptNumber,
                    "usedInfoJson" to usingInfoJson,
                    "detail" to "output_missing"
                ),
                success = false,
                stage = "merge",
                usedInfoJson = usingInfoJson,
                forbidden403 = false
            )
        }
        Log.i(
            TAG,
            "YT_DLP: selected_output extension=${actualOutput.extension} " +
                "bytes=${actualOutput.length()} reason=$selectionReason"
        )
        val trackReport = inspectMediaTracks(actualOutput)
        Log.i(TAG, "YT_DLP: video execute complete bytes=${actualOutput.length()} extension=${actualOutput.extension}")
        if (!trackReport.first || !trackReport.second) {
            Log.e(TAG, "YT_DLP: video output invalid stage=merge hasVideo=${trackReport.first} hasAac=${trackReport.second}")
            return VideoAttempt(
                payload = mapOf(
                    "success" to false,
                    "errorCode" to "ytdlp_incomplete_av_output",
                    "errorStage" to "merge",
                    "stageLabel" to if (trackReport.first) "فشل دمج الصوت مع الفيديو" else "ملف الفيديو الناتج غير صالح",
                    "selectorBranch" to branch,
                    "selectorAttempts" to attemptNumber,
                    "usedInfoJson" to usingInfoJson,
                    "detail" to "hasVideo=${trackReport.first} hasAac=${trackReport.second}"
                ),
                success = false,
                stage = "merge",
                usedInfoJson = usingInfoJson,
                forbidden403 = false
            )
        }
        return VideoAttempt(
            payload = mapOf(
                "success" to true,
                "outputPath" to actualOutput.absolutePath,
                "size" to actualOutput.length(),
                "extension" to actualOutput.extension,
                "hasVideoTrack" to true,
                "hasAacAudioTrack" to true
            ),
            success = true,
            stage = "complete",
            usedInfoJson = usingInfoJson,
            forbidden403 = false
        )
    }

    fun cancelDownload(processId: String): Boolean =
        try {
            YoutubeDL.getInstance().destroyProcessById(processId)
        } catch (_: Exception) {
            false
        }

    // --- Info JSON cache -----------------------------------------------------

    private fun infoCacheFile(context: Context, videoId: String): File =
        File(File(context.cacheDir, INFO_CACHE_DIR).apply { mkdirs() }, "$videoId.info.json")

    private fun isFreshInfoJson(file: File): Boolean {
        if (!file.isFile || file.length() <= 0L) return false
        val age = System.currentTimeMillis() - file.lastModified()
        return age in 0..INFO_CACHE_TTL_MS
    }

    private fun readFreshInfoJson(file: File?): CachedInfo? {
        if (file == null || !isFreshInfoJson(file)) return null
        return readCachedInfoJson(file)
    }

    /** Reads any non-empty cached info JSON, regardless of age. */
    private fun readCachedInfoJson(file: File?): CachedInfo? {
        if (file == null || !file.isFile || file.length() <= 0L) return null
        return try {
            val text = file.readText(Charsets.UTF_8)
            if (!text.trimStart().startsWith("{")) return null
            CachedInfo(text, System.currentTimeMillis() - file.lastModified())
        } catch (_: Exception) {
            null
        }
    }

    private fun writeInfoCache(file: File, rawJson: String) {
        try {
            val dir = file.parentFile ?: return
            if (!dir.exists()) dir.mkdirs()
            val tmp = File(dir, "${file.name}.tmp")
            tmp.writeText(rawJson, Charsets.UTF_8)
            if (file.exists()) file.delete()
            if (!tmp.renameTo(file)) {
                tmp.copyTo(file, overwrite = true)
                tmp.delete()
            }
            Log.i(TAG, "DIAG yt_info_cache=write bytes=${file.length()}")
        } catch (error: Exception) {
            Log.w(TAG, "DIAG yt_info_cache_write_failed type=${error.javaClass.simpleName}")
        }
    }

    private data class YtDlpUrlInfo(val kind: String, val hostFamily: String) {
        fun describe(): String = "kind=$kind host=$hostFamily"
    }

    /** Mirrors Dart's YouTubeVideoPageUrl classification without exposing URLs. */
    private fun describeYtDlpUrl(rawUrl: String): YtDlpUrlInfo {
        val input = rawUrl.trim()
        val id = extractYouTubeVideoId(input)
        val withScheme = if (input.startsWith("http://") || input.startsWith("https://")) {
            input
        } else {
            "https://$input"
        }
        val host = try {
            java.net.URI(withScheme).host?.lowercase().orEmpty()
        } catch (_: Exception) {
            ""
        }
        val isYouTubeHost =
            host == "youtube.com" || host.endsWith(".youtube.com") || host == "youtu.be"
        val isGoogleVideoHost =
            host == "googlevideo.com" || host.endsWith(".googlevideo.com")
        return when {
            id != null && isYouTubeHost -> YtDlpUrlInfo("youtubePage", host)
            isGoogleVideoHost -> YtDlpUrlInfo("googlevideo", "googlevideo")
            host.isEmpty() -> YtDlpUrlInfo("other", "none")
            else -> YtDlpUrlInfo("other", "other")
        }
    }

    private fun extractYouTubeVideoId(rawUrl: String): String? {
        val input = rawUrl.trim()
        if (VIDEO_ID_REGEX.matches(input)) return input
        val withScheme = if (input.startsWith("http://") || input.startsWith("https://")) {
            input
        } else {
            "https://$input"
        }
        return try {
            val uri = java.net.URI(withScheme)
            val host = uri.host?.lowercase() ?: return null
            if (host == "youtu.be") {
                val segment = uri.path.orEmpty().trim('/').split('/').firstOrNull()
                    ?: return null
                return segment.takeIf { VIDEO_ID_REGEX.matches(it) }
            }
            if (host != "youtube.com" && !host.endsWith(".youtube.com")) return null
            val segments = uri.path.orEmpty().trim('/').split('/').filter { it.isNotBlank() }
            if (segments.isEmpty()) return null
            val candidate = when (segments[0].lowercase()) {
                "watch" -> queryParameter(uri.rawQuery, "v")
                "shorts", "embed", "live" -> segments.getOrNull(1)
                else -> null
            }
            candidate?.takeIf { VIDEO_ID_REGEX.matches(it) }
        } catch (_: Exception) {
            null
        }
    }

    private fun queryParameter(rawQuery: String?, key: String): String? {
        if (rawQuery.isNullOrBlank()) return null
        return rawQuery.split('&').firstNotNullOfOrNull { pair ->
            val parts = pair.split('=', limit = 2)
            if (parts[0] == key) parts.getOrNull(1) else null
        }
    }

    private fun parseInfoJson(rawJson: String): Map<String, Any?> {
        val root = JSONObject(rawJson)
        val formats = root.optJSONArray("formats") ?: JSONArray()
        val durationValue = root.optDouble("duration", 0.0)
        val duration = if (!durationValue.isNaN() && durationValue > 0.0) durationValue else 0.0
        val audio = mutableListOf<Map<String, Any?>>()
        val video = mutableListOf<Map<String, Any?>>()

        for (index in 0 until formats.length()) {
            val format = formats.optJSONObject(index) ?: continue
            val streamUrl = format.optString("url", "")
                .takeIf { it.startsWith("https://") } ?: continue
            val ext = format.optString("ext", "").lowercase()
            val vcodec = format.optString("vcodec", "").lowercase()
            val acodec = format.optString("acodec", "").lowercase()
            val headers = mutableMapOf<String, String>()
            format.optJSONObject("http_headers")?.let { rawHeaders ->
                val keys = rawHeaders.keys()
                while (keys.hasNext()) {
                    val key = keys.next()
                    val value = rawHeaders.optString(key, "")
                    if (key.isNotBlank() && value.isNotBlank()) headers[key] = value
                }
            }
            val tbrValue = format.optDouble("tbr", 0.0)
            val bitrateKbps = if (!tbrValue.isNaN() && tbrValue > 0.0) tbrValue.toInt() else null
            val fileSize = format.optLong("filesize", 0L)
            val fileSizeApprox = format.optLong("filesize_approx", 0L)
            val approxBytes: Long? = when {
                fileSize > 0L -> fileSize
                fileSizeApprox > 0L -> fileSizeApprox
                bitrateKbps != null && duration > 0.0 ->
                    bitrateKbps.toLong() * 1000L * duration.toLong() / 8L
                else -> null
            }
            val abrValue = format.optDouble("abr", 0.0)
            val abr = if (!abrValue.isNaN() && abrValue > 0.0) abrValue.toInt() else null

            if (vcodec == "none" && acodec.isNotBlank() && acodec != "none") {
                val isM4a = ext == "m4a" || ext == "mp4" || acodec.startsWith("mp4a")
                val mime = if (ext == "webm") "audio/webm" else "audio/mp4"
                val bitrate = abr ?: bitrateKbps
                val label = (if (isM4a) "M4A" else "WebM") +
                    (bitrate?.let { " • $it kbps" } ?: "")
                audio += mapOf(
                    "url" to streamUrl,
                    "mimeType" to mime,
                    "bitrateKbps" to bitrate,
                    "approxBytes" to approxBytes,
                    "isM4a" to isM4a,
                    "container" to if (isM4a) "m4a" else "webm",
                    "label" to label,
                    "headers" to headers
                )
            }

            val height = format.optInt("height", 0)
            if (vcodec.isNotBlank() && vcodec != "none" && height > 0) {
                val isVideoOnly = acodec.isBlank() || acodec == "none"
                val isWebm = ext == "webm"
                val mime = if (isWebm) "video/webm" else "video/mp4"
                val muxable = !isWebm && (
                    vcodec.startsWith("avc1") || vcodec.startsWith("hev1") ||
                        vcodec.startsWith("hvc1")
                    )
                val fpsValue = format.optDouble("fps", 0.0)
                val fps = if (!fpsValue.isNaN() && fpsValue > 0.0) fpsValue.toInt() else null
                video += mapOf(
                    "url" to streamUrl,
                    "mimeType" to mime,
                    "heightP" to height,
                    "fps" to fps,
                    "codec" to vcodec,
                    "codecs" to vcodec,
                    "isMuxable" to muxable,
                    "bitrateKbps" to bitrateKbps,
                    "approxBytes" to approxBytes,
                    "isVideoOnly" to isVideoOnly,
                    "container" to if (isWebm) "webm" else "mp4",
                    "label" to "${if (isWebm) "WebM" else "MP4"} • ${height}p",
                    "headers" to headers
                )
            }
        }

        if (audio.isEmpty() && video.isEmpty()) {
            throw IllegalStateException("yt-dlp returned no direct audio/video formats")
        }
        val title = root.optString("title", "")
            .ifBlank { root.optString("fulltitle", "") }
            .ifBlank { "فيديو يوتيوب" }
        val uploader = root.optString("uploader", "")
            .ifBlank { root.optString("channel", "") }
            .ifBlank { "YouTube" }
        val thumbnail = root.optString("thumbnail", "").ifBlank { null }
        return mapOf(
            "title" to title,
            "author" to uploader,
            "durationMs" to if (duration > 0.0) (duration * 1000.0).toLong() else null,
            "thumbnailUrl" to thumbnail,
            "audioStreams" to audio,
            "videoStreams" to video,
            "resolverBackend" to "yt-dlp"
        )
    }

    // --- Diagnostics and classification --------------------------------------

    private fun safeDiagnostic(raw: String?): String {
        if (raw.isNullOrBlank()) return "no-details"
        return raw
            .replace(Regex("https?://[^\\s]+"), "[url-redacted]")
            .replace(Regex("(?i)(cookie|authorization):?\\s*[^\\r\\n]+"), "$1:[redacted]")
            .replace(
                Regex("(?i)\\b(token|access_token|refresh_token|authorization|signature|sig|key)\\s*[:=]\\s*[^\\s&,;]+"),
                "$1=[redacted]"
            )
            .replace(Regex("/(?:data|storage|sdcard)/[^\\s'\"]+"), "<path>")
            .replace(Regex("[\\r\\n]+"), " ")
            .take(400)
    }

    private fun safeDiagnosticTail(raw: String?): String {
        if (raw.isNullOrBlank()) return "no-details"
        return raw.lineSequence()
            .filter { it.isNotBlank() }
            .toList()
            .takeLast(30)
            .joinToString(" | ") { safeDiagnostic(it).take(120) }
            .take(3800)
    }

    private fun logPlayerClientLine(
        scope: String,
        elapsedMs: Long,
        rawLine: String,
        counter: AtomicInteger
    ) {
        val line = rawLine.trim()
        if (line.isEmpty() || !PLAYER_CLIENT_LINE.containsMatchIn(line)) return
        if (counter.get() >= MAX_VERBOSE_LINES) return
        counter.incrementAndGet()
        Log.i(
            TAG,
            "DIAG yt_verbose scope=$scope elapsed_ms=$elapsedMs line=${safeDiagnostic(line).take(220)}"
        )
    }

    private fun is403Failure(text: String): Boolean {
        val lower = text.lowercase()
        return lower.contains("http error 403") ||
            lower.contains("403: forbidden") ||
            lower.contains("403 forbidden") ||
            Regex("(?im)^ERROR:.*\\b403\\b").containsMatchIn(text)
    }

    private fun classifyFailureStage(text: String): String {
        val lower = text.lowercase()
        return when {
            listOf(
                "requested format is not available",
                "format is not available",
                "no such format",
                "format selection"
            ).any(lower::contains) -> "format_selection"
            listOf(
                "postprocessing",
                "post-processor",
                "merging formats",
                "merge failed",
                "unable to merge",
                "ffmpeg command failed"
            ).any(lower::contains) -> "merge"
            listOf(
                "unable to extract",
                "unsupported url",
                "extractor error",
                "failed to extract",
                "no video formats found"
            ).any(lower::contains) -> "extract"
            listOf(
                "http error",
                "unable to download",
                "403 forbidden",
                "403: forbidden",
                "404 not found",
                "fragment",
                "giving up after"
            ).any(lower::contains) -> "download"
            else -> "unknown"
        }
    }

    private fun stageLabel(stage: String): String = when (stage) {
        "extract" -> "فشل استخراج الفيديو"
        "format_selection" -> "تعذر اختيار جودة الفيديو"
        "url_guard" -> "رابط الفيديو غير صالح لمحرك التنزيل"
        "download" -> "فشل تنزيل الفيديو"
        "merge" -> "فشل دمج الفيديو"
        else -> "فشل تنزيل الفيديو أو دمجه"
    }

    private fun logTempOutputInventory(directory: File?, outputBasePath: String) {
        val baseName = File(outputBasePath).name
        val contents = directory?.listFiles().orEmpty()
            .filter { it.isFile && it.name.startsWith(baseName + ".") }
            .joinToString(",") { file ->
                ".${file.extension.ifBlank { "unknown" }}:${file.length()}B"
            }
            .ifBlank { "empty" }
        Log.i(TAG, "DIAG video_temp_outputs=$contents")
    }

    private fun logFormatAndMergeLines(stderr: String?) {
        val relevant = stderr.orEmpty().lineSequence().filter { line ->
            line.contains("Downloading ") && line.contains("format(s)") ||
                line.contains("[Merger]", ignoreCase = true) ||
                line.contains("[Fixup", ignoreCase = true)
        }.take(12).joinToString(" | ") { safeDiagnostic(it).take(220) }
        Log.i(TAG, "DIAG selected_formats_merger=${relevant.ifBlank { "not_reported" }}")
    }

    private fun inspectMediaTracks(file: File): Pair<Boolean, Boolean> {
        val extractor = android.media.MediaExtractor()
        try {
            extractor.setDataSource(file.absolutePath)
            var hasVideo = false
            var hasAacAudio = false
            val tracks = (0 until extractor.trackCount).map { index ->
                val format = extractor.getTrackFormat(index)
                val mime = format.getString(android.media.MediaFormat.KEY_MIME) ?: "unknown"
                if (mime.startsWith("video/")) hasVideo = true
                if (mime == "audio/mp4a-latm") hasAacAudio = true
                val durationMs = if (format.containsKey(android.media.MediaFormat.KEY_DURATION)) {
                    format.getLong(android.media.MediaFormat.KEY_DURATION) / 1000L
                } else {
                    -1L
                }
                "$mime:${durationMs}ms"
            }
            Log.i(TAG, "DIAG final_tracks count=${tracks.size} tracks=${tracks.joinToString(",")} hasVideo=$hasVideo hasAac=$hasAacAudio")
            return hasVideo to hasAacAudio
        } catch (error: Exception) {
            Log.w(TAG, "DIAG final_tracks failed type=${error.javaClass.simpleName}")
            return false to false
        } finally {
            extractor.release()
        }
    }

    private fun ensureInitialized(context: Context) {
        if (initialized) return
        synchronized(updateLock) {
            if (initialized) return
            val appContext = context.applicationContext
            val engine = YoutubeDL.getInstance()
            engine.init(appContext)
            initialized = true
            // The weekly engine update is started only after the first lazy
            // use, in the background, never at app startup.
            scheduleWeeklyUpdate(appContext)
        }
    }

    private fun scheduleWeeklyUpdate(context: Context) {
        val appContext = context.applicationContext
        val prefs = appContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        if (now - prefs.getLong(LAST_UPDATE_CHECK, 0L) < UPDATE_INTERVAL_MS) return
        if (!updateScheduled.compareAndSet(false, true)) return

        Thread({
            var ranUpdateAttempt = false
            try {
                if (downloadActive.get() || resolveActive.get()) return@Thread
                // Never update right after an extraction: the user may start a
                // download and the updater would hold the extraction lock.
                if (System.currentTimeMillis() - lastExtractionAtMs < UPDATE_IDLE_WINDOW_MS) {
                    return@Thread
                }
                synchronized(updateLock) {
                    if (downloadActive.get() || resolveActive.get()) return@synchronized
                    ranUpdateAttempt = true
                    val status = YoutubeDL.getInstance().updateYoutubeDL(
                        appContext,
                        YoutubeDL.UpdateChannel.STABLE
                    )
                    val version = YoutubeDL.getInstance().versionName(appContext) ?: "unknown"
                    Log.i(TAG, "YT_DLP: updater status=$status version=$version")
                }
            } catch (error: Exception) {
                // A failed update leaves the bundled/current engine usable.
                Log.w(TAG, "YT_DLP: updater failed (${error.javaClass.simpleName})")
            } finally {
                // Only record the weekly check timestamp when an actual update
                // attempt ran; skipping during an active session must not
                // suppress updates for 7 days.
                if (ranUpdateAttempt) {
                    prefs.edit().putLong(LAST_UPDATE_CHECK, System.currentTimeMillis()).apply()
                }
                updateScheduled.set(false)
            }
        }, "melo-ytdlp-updater").apply { isDaemon = true }.start()
    }
}
