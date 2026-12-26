package com.example.melo

import android.app.Activity
import android.app.NotificationManager
import android.app.RecoverableSecurityException
import android.content.ContentUris
import android.content.ContentValues
import android.app.PendingIntent
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.MediaStore
import android.util.Log
import android.util.Size
import androidx.core.app.NotificationCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.stream.StreamInfo
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.Channels
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val MEDIA_TOOLS_CHANNEL = "com.example.melo/media_tools"
        private const val YOUTUBE_RESOLVER_CHANNEL = "com.example.melo/youtube_resolver"
        private const val IMPORT_PROGRESS_CHANNEL = "com.example.melo/import_progress"
        private const val VIDEO_LIBRARY_CHANNEL = "com.example.melo/video_library"
        private const val VIDEO_CONTROLS_CHANNEL = "com.example.melo/video_controls"
        private const val VIDEO_VOLUME_EVENTS_CHANNEL =
            "com.example.melo/video_volume_events"
        private const val IMPORT_NOTIFICATION_ID = 8801
        private const val IMPORT_NOTIFICATION_CHANNEL_ID = "com.example.melo.imports"
        private const val EXTRA_OPEN_IMPORT_CENTER = "com.example.melo.OPEN_IMPORT_CENTER"
        private const val OPEN_IMPORT_REQUEST_CODE = 8805
        private const val DELETE_REQUEST_CODE = 8801
        private const val DELETE_RECOVERABLE_REQUEST_CODE = 8802
        private const val VIDEO_DELETE_REQUEST_CODE = 8803
        private const val TAG_YOUTUBE_RESOLVE = "MeloYouTubeResolve"
        private const val NEWPIPE_TIMEOUT_SECONDS = 15L
    }

    private val executor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var mediaToolsChannel: MethodChannel? = null
    private var youtubeResolverChannel: MethodChannel? = null
    private var importProgressChannel: MethodChannel? = null
    @Volatile
    private var pendingOpenImportCenter = false
    @Volatile
    private var pendingDeleteResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        handleOpenImportIntent(intent)
        // yt-dlp (and its Python runtime) initializes lazily on first fallback
        // use; NewPipe needs no context and is initialized on first resolve.
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleOpenImportIntent(intent)
    }

    private fun handleOpenImportIntent(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_OPEN_IMPORT_CENTER, false) != true) return
        intent.removeExtra(EXTRA_OPEN_IMPORT_CENTER)
        val channel = importProgressChannel
        if (channel != null) {
            mainHandler.post {
                channel.invokeMethod("openImportCenter", null)
            }
        } else {
            pendingOpenImportCenter = true
        }
    }
    @Volatile
    private var pendingDeleteUri: Uri? = null
    private var pendingVideoDeleteResult: MethodChannel.Result? = null
    private var pendingVideoDeleteUris: List<Uri> = emptyList()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val mediaTools = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_TOOLS_CHANNEL)
        mediaToolsChannel = mediaTools
        mediaTools.setMethodCallHandler { call, result ->
            when (call.method) {
                "extractAudioToM4a" -> handleExtractAudio(call, result)
                "muxDashMp4" -> handleMuxDashMp4(call, result)
                "verifyContentUriReadable" -> handleVerifyContentUri(call, result)
                "deleteAudioFile" -> handleDeleteAudioFile(call, result)
                "saveCompletedAudioToMediaStore" -> handleSaveCompletedAudioToMediaStore(call, result)
                else -> result.notImplemented()
            }
        }

        val youtubeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, YOUTUBE_RESOLVER_CHANNEL)
        youtubeResolverChannel = youtubeChannel
        youtubeChannel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "resolve" -> handleYouTubeResolve(call, result)
                    "downloadMergedVideo" -> handleYouTubeMergedDownload(call, result)
                    "cancelMergedVideo" -> {
                        val processId = call.argument<String>("processId").orEmpty()
                        result.success(YtDlpResolver.cancelDownload(processId))
                    }
                    else -> result.notImplemented()
                }
            }

        val importChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, IMPORT_PROGRESS_CHANNEL)
        importProgressChannel = importChannel
        importChannel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> result.success(updateImportProgressNotification(call))
                    "consumePendingOpenImport" -> {
                        val pending = pendingOpenImportCenter
                        pendingOpenImportCenter = false
                        result.success(pending)
                    }
                    else -> result.notImplemented()
                }
            }

        val videoControls = VideoControlsBridge(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VIDEO_CONTROLS_CHANNEL)
            .setMethodCallHandler { call, result -> videoControls.handle(call, result) }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, VIDEO_VOLUME_EVENTS_CHANNEL)
            .setStreamHandler(videoControls)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VIDEO_LIBRARY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "queryVideos" -> handleQueryVideos(result)
                    "loadThumbnail" -> handleLoadVideoThumbnail(call, result)
                    "openExternalVideo" -> handleOpenExternalVideo(call, result)
                    "shareVideo" -> handleShareVideo(call, result)
                    "deleteVideos" -> handleDeleteVideos(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Queries MediaStore.Video.Media off the UI thread. Returns metadata only;
     * video bytes are never read into memory here.
     */

    private fun handleOpenExternalVideo(call: MethodCall, result: MethodChannel.Result) {
        val rawUri = call.argument<String>("uri")?.trim().orEmpty()
        if (rawUri.isEmpty()) {
            result.success(false)
            return
        }
        try {
            val uri = Uri.parse(rawUri)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, call.argument<String>("mimeType") ?: "video/*")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            result.success(true)
        } catch (error: Exception) {
            Log.w("MeloVideoLibrary", "external player unavailable type=${error.javaClass.simpleName}")
            result.success(false)
        }
    }

    private fun handleShareVideo(call: MethodCall, result: MethodChannel.Result) {
        val rawUri = call.argument<String>("uri")?.trim().orEmpty()
        if (rawUri.isEmpty()) {
            result.success(false)
            return
        }
        try {
            val uri = Uri.parse(rawUri)
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = call.argument<String>("mimeType") ?: "video/*"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val title = call.argument<String>("title")?.trim().orEmpty()
            val chooser = Intent.createChooser(sendIntent, title.ifEmpty { null })
            startActivity(chooser)
            result.success(true)
        } catch (error: Exception) {
            Log.w("MeloVideoLibrary", "share unavailable type=${error.javaClass.simpleName}")
            result.success(false)
        }
    }

    /**
     * Permanently deletes videos (never trash). Owned items are removed
     * directly; otherwise API 30+ asks the system for confirmation through
     * MediaStore.createDeleteRequest.
     */
    private fun handleDeleteVideos(call: MethodCall, result: MethodChannel.Result) {
        val rawUris = call.argument<List<*>>("uris")
            ?.mapNotNull { it?.toString() }
            .orEmpty()
        val uris = rawUris.mapNotNull { raw ->
            try {
                Uri.parse(raw)
            } catch (_: Exception) {
                null
            }
        }.filter { it.scheme == "content" }
        if (uris.isEmpty()) {
            result.success(mapOf("status" to "failed", "reason" to "invalid_args"))
            return
        }
        executor.execute {
            var directFailed = false
            try {
                for (uri in uris) contentResolver.delete(uri, null, null)
            } catch (error: Exception) {
                directFailed = true
                Log.w(
                    TAG_YOUTUBE_RESOLVE,
                    "DIAG video_delete direct_failed type=${error.javaClass.simpleName}"
                )
            }
            val remainingAfterDirect = uris.count { uriExists(it) }
            if (remainingAfterDirect == 0) {
                Log.i(
                    TAG_YOUTUBE_RESOLVE,
                    "DIAG video_delete result=deleted api=${Build.VERSION.SDK_INT} " +
                        "path=direct count=${uris.size}"
                )
                mainHandler.post {
                    result.success(
                        mapOf(
                            "status" to "deleted",
                            "deleted" to uris.size,
                            "failed" to 0,
                            "path" to "direct"
                        )
                    )
                }
                return@execute
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                try {
                    val pendingRequest =
                        MediaStore.createDeleteRequest(contentResolver, uris)
                    pendingVideoDeleteResult = result
                    pendingVideoDeleteUris = uris
                    mainHandler.post {
                        try {
                            startIntentSenderForResult(
                                pendingRequest.intentSender,
                                VIDEO_DELETE_REQUEST_CODE,
                                null,
                                0,
                                0,
                                0
                            )
                        } catch (error: Exception) {
                            pendingVideoDeleteResult = null
                            pendingVideoDeleteUris = emptyList()
                            result.success(
                                mapOf("status" to "failed", "reason" to "intent")
                            )
                        }
                    }
                } catch (error: Exception) {
                    mainHandler.post {
                        result.success(
                            mapOf(
                                "status" to "failed",
                                "reason" to error.javaClass.simpleName
                            )
                        )
                    }
                }
            } else {
                mainHandler.post {
                    result.success(
                        mapOf(
                            "status" to "failed",
                            "reason" to "unsupported_api",
                            "failed" to remainingAfterDirect
                        )
                    )
                }
            }
        }
    }

    private fun uriExists(uri: Uri): Boolean {
        return try {
            contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns._ID),
                null,
                null,
                null
            )?.use { it.moveToFirst() } ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun handleQueryVideos(result: MethodChannel.Result) {
        executor.execute {
            try {
                val collection = MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                val projection = mutableListOf(
                    MediaStore.Video.Media._ID,
                    MediaStore.Video.Media.DISPLAY_NAME,
                    MediaStore.Video.Media.TITLE,
                    MediaStore.Video.Media.DURATION,
                    MediaStore.Video.Media.SIZE,
                    MediaStore.Video.Media.WIDTH,
                    MediaStore.Video.Media.HEIGHT,
                    MediaStore.Video.Media.DATE_ADDED,
                    MediaStore.Video.Media.DATE_MODIFIED,
                    MediaStore.Video.Media.DATE_TAKEN,
                    MediaStore.Video.Media.BUCKET_DISPLAY_NAME,
                    MediaStore.Video.Media.MIME_TYPE
                )
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    projection.add(MediaStore.Video.Media.RELATIVE_PATH)
                } else {
                    @Suppress("DEPRECATION")
                    projection.add(MediaStore.Video.Media.DATA)
                }
                val sortOrder = "${MediaStore.Video.Media.DATE_ADDED} DESC"
                val items = ArrayList<Map<String, Any?>>()
                val seen = HashSet<String>()
                contentResolver.query(
                    collection,
                    projection.toTypedArray(),
                    null,
                    null,
                    sortOrder
                )?.use { cursor ->
                    val idIdx = cursor.getColumnIndexOrThrow(MediaStore.Video.Media._ID)
                    val nameIdx = cursor.getColumnIndex(MediaStore.Video.Media.DISPLAY_NAME)
                    val titleIdx = cursor.getColumnIndex(MediaStore.Video.Media.TITLE)
                    val durationIdx = cursor.getColumnIndex(MediaStore.Video.Media.DURATION)
                    val sizeIdx = cursor.getColumnIndex(MediaStore.Video.Media.SIZE)
                    val widthIdx = cursor.getColumnIndex(MediaStore.Video.Media.WIDTH)
                    val heightIdx = cursor.getColumnIndex(MediaStore.Video.Media.HEIGHT)
                    val addedIdx = cursor.getColumnIndex(MediaStore.Video.Media.DATE_ADDED)
                    val modifiedIdx = cursor.getColumnIndex(MediaStore.Video.Media.DATE_MODIFIED)
                    val takenIdx = cursor.getColumnIndex(MediaStore.Video.Media.DATE_TAKEN)
                    val bucketIdx = cursor.getColumnIndex(MediaStore.Video.Media.BUCKET_DISPLAY_NAME)
                    val mimeIdx = cursor.getColumnIndex(MediaStore.Video.Media.MIME_TYPE)
                    val relativeIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        cursor.getColumnIndex(MediaStore.Video.Media.RELATIVE_PATH)
                    } else {
                        -1
                    }
                    @Suppress("DEPRECATION")
                    val dataIdx = cursor.getColumnIndex(MediaStore.Video.Media.DATA)

                    while (cursor.moveToNext()) {
                        val mediaId = cursor.getLong(idIdx)
                        val uri = ContentUris.withAppendedId(collection, mediaId).toString()
                        if (!seen.add(uri)) continue
                        val displayName = if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                            cursor.getString(nameIdx) ?: ""
                        } else {
                            ""
                        }
                        val title = if (titleIdx >= 0 && !cursor.isNull(titleIdx)) {
                            cursor.getString(titleIdx) ?: ""
                        } else {
                            ""
                        }
                        val relativePath = if (relativeIdx >= 0 && !cursor.isNull(relativeIdx)) {
                            cursor.getString(relativeIdx)
                        } else {
                            null
                        }
                        val dataPath = if (dataIdx >= 0 && !cursor.isNull(dataIdx)) {
                            cursor.getString(dataIdx)
                        } else {
                            null
                        }
                        val bucket = if (bucketIdx >= 0 && !cursor.isNull(bucketIdx)) {
                            cursor.getString(bucketIdx)
                        } else {
                            null
                        }
                        val folderName = bucket?.takeIf { it.isNotBlank() }
                            ?: relativePath?.trimEnd('/')?.substringAfterLast('/')
                            ?: dataPath?.let { File(it).parentFile?.name }
                        val duration = if (durationIdx >= 0 && !cursor.isNull(durationIdx)) {
                            cursor.getLong(durationIdx).takeIf { it > 0 }
                        } else {
                            null
                        }
                        val size = if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                            cursor.getLong(sizeIdx).takeIf { it > 0 }
                        } else {
                            null
                        }
                        val width = if (widthIdx >= 0 && !cursor.isNull(widthIdx)) {
                            cursor.getInt(widthIdx).takeIf { it > 0 }
                        } else {
                            null
                        }
                        val height = if (heightIdx >= 0 && !cursor.isNull(heightIdx)) {
                            cursor.getInt(heightIdx).takeIf { it > 0 }
                        } else {
                            null
                        }
                        items.add(
                            mapOf<String, Any?>(
                                "id" to uri,
                                "uri" to uri,
                                "displayName" to displayName,
                                "title" to title,
                                "fileName" to displayName,
                                "path" to dataPath,
                                "relativePath" to relativePath,
                                "mimeType" to if (mimeIdx >= 0 && !cursor.isNull(mimeIdx)) {
                                    cursor.getString(mimeIdx)
                                } else {
                                    null
                                },
                                "durationMs" to duration,
                                "sizeBytes" to size,
                                "width" to width,
                                "height" to height,
                                "dateAdded" to if (addedIdx >= 0) cursor.getLong(addedIdx) else null,
                                "dateModified" to if (modifiedIdx >= 0) cursor.getLong(modifiedIdx) else null,
                                "dateTaken" to if (takenIdx >= 0 && !cursor.isNull(takenIdx)) {
                                    cursor.getLong(takenIdx).takeIf { it > 0 }
                                } else {
                                    null
                                },
                                "folderName" to folderName
                            )
                        )
                    }
                }
                mainHandler.post { result.success(items) }
            } catch (e: SecurityException) {
                mainHandler.post {
                    result.error("PERMISSION_DENIED", "Video media permission denied", null)
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("QUERY_FAILED", e.message ?: "Video query failed", e.javaClass.simpleName)
                }
            }
        }
    }

    /**
     * Generates one small JPEG thumbnail into the cache directory. The Dart side
     * only receives its path, so full-resolution frames never cross the channel.
     */
    private fun handleLoadVideoThumbnail(call: MethodCall, result: MethodChannel.Result) {
        val uriString = call.argument<String>("uri")
        val cacheKey = call.argument<String>("cacheKey") ?: uriString
        val requestedSize = (call.argument<Int>("size") ?: 320).coerceIn(64, 1024)
        if (uriString.isNullOrBlank() || cacheKey.isNullOrBlank()) {
            result.success(null)
            return
        }
        executor.execute {
            var bitmap: Bitmap? = null
            try {
                val uri = Uri.parse(uriString)
                val dir = File(cacheDir, "video_thumbs").apply { mkdirs() }
                val key = cacheKey.hashCode().toUInt().toString(16)
                val outFile = File(dir, "${key}_$requestedSize.jpg")
                if (outFile.exists() && outFile.length() > 0) {
                    mainHandler.post { result.success(outFile.absolutePath) }
                    return@execute
                }
                bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    contentResolver.loadThumbnail(
                        uri,
                        Size(requestedSize, requestedSize),
                        null
                    )
                } else {
                    val retriever = MediaMetadataRetriever()
                    try {
                        retriever.setDataSource(this, uri)
                        retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    } finally {
                        retriever.release()
                    }
                }
                val thumb = bitmap
                if (thumb == null) {
                    mainHandler.post { result.success(null) }
                    return@execute
                }
                FileOutputStream(outFile).use { output ->
                    thumb.compress(Bitmap.CompressFormat.JPEG, 82, output)
                }
                mainHandler.post { result.success(outFile.absolutePath) }
            } catch (_: Exception) {
                mainHandler.post { result.success(null) }
            } finally {
                bitmap?.recycle()
            }
        }
    }

    /**
     * Rewrites the existing import foreground-service notification with a real
     * progress bar while preserving its Cancel action and content intent.
     *
     * Returns false when the plugin notification is not available yet; Dart
     * then falls back to the plugin's text-only update.
     */
    private fun updateImportProgressNotification(call: MethodCall): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val manager = getSystemService(NotificationManager::class.java) ?: return false
        val active = manager.activeNotifications.firstOrNull {
            it.id == IMPORT_NOTIFICATION_ID
        } ?: return false
        val original = active.notification
        // The Cancel button belongs to flutter_foreground_task; reuse its
        // PendingIntent when available without hiding the progress bar if the
        // plugin action has not attached yet.
        val cancelAction = original.actions?.firstOrNull {
            it.actionIntent != null
        }

        val title = call.argument<String>("title") ?: return false
        val text = call.argument<String>("text") ?: ""
        val expandedText = call.argument<String>("expandedText")?.takeIf { it.isNotBlank() } ?: text
        val indeterminate = call.argument<Boolean>("indeterminate") ?: false
        val progress = (call.argument<Double>("progress") ?: 0.0).coerceIn(0.0, 1.0)
        val channelId = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            original.channelId ?: IMPORT_NOTIFICATION_CHANNEL_ID
        } else {
            IMPORT_NOTIFICATION_CHANNEL_ID
        }

        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_OPEN_IMPORT_CENTER, true)
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            OPEN_IMPORT_REQUEST_CODE,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(expandedText))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(contentPendingIntent)
            .setVisibility(original.visibility)
            .setProgress(
                1000,
                if (indeterminate) 0 else (progress * 1000).toInt(),
                indeterminate
            )
        if (cancelAction != null) {
            builder.addAction(cancelAction.icon, cancelAction.title, cancelAction.actionIntent)
        }

        manager.notify(IMPORT_NOTIFICATION_ID, builder.build())
        return true
    }

    private fun ensureNewPipeInitialized() {
        NewPipeResolver.ensureInitialized()
    }

    private fun handleYouTubeResolve(call: MethodCall, result: MethodChannel.Result) {
        val rawUrl = call.argument<String>("url")
        val rawVideoId = call.argument<String>("videoId")
        // Debug-only switch (Dart sends it only in debug builds): auto|newpipe|ytdlp.
        val backend = call.argument<String>("backend")?.trim()?.lowercase().orEmpty()
        val ytdlpClient = call.argument<String>("ytdlpClient")?.trim().orEmpty()
        val targetUrl = when {
            !rawVideoId.isNullOrBlank() -> "https://www.youtube.com/watch?v=${rawVideoId.trim()}"
            !rawUrl.isNullOrBlank() -> rawUrl.trim()
            else -> {
                mainHandler.post {
                    result.success(
                        mapOf(
                            "errorCode" to "invalid_url",
                            "errorMessage" to "رابط يوتيوب غير صالح."
                        )
                    )
                }
                return
            }
        }

        executor.execute {
            val payload = resolveYouTubePayload(targetUrl, backend, ytdlpClient)
            mainHandler.post { result.success(payload) }
        }
    }

    /**
     * Backend order: NewPipe (primary) -> yt-dlp (fallback), unless the debug
     * switch pins one. Piped stays a Dart-side last resort.
     */
    private fun resolveYouTubePayload(
        targetUrl: String,
        backend: String,
        ytdlpClient: String
    ): Map<String, Any?> {
        if (backend == "ytdlp") {
            Log.i(TAG_YOUTUBE_RESOLVE, "DIAG youtube_backend selected=yt-dlp source=debug_switch")
            return YtDlpResolver.resolve(applicationContext, targetUrl, ytdlpClient) {
                resolveNewPipeMetadata(targetUrl)
            }
        }
        if (backend == "newpipe") {
            Log.i(TAG_YOUTUBE_RESOLVE, "DIAG youtube_backend selected=newpipe source=debug_switch")
            return resolveNewPipeWithTimeout(targetUrl)
        }

        val newPipe = resolveNewPipeWithTimeout(targetUrl)
        val audioCount = (newPipe["audioStreams"] as? List<*>)?.size ?: 0
        val videoCount = (newPipe["videoStreams"] as? List<*>)?.size ?: 0
        if (newPipe["errorCode"] == null && audioCount > 0 && videoCount > 0) {
            Log.i(
                TAG_YOUTUBE_RESOLVE,
                "DIAG youtube_backend selected=newpipe source=auto " +
                    "audio=$audioCount video=$videoCount"
            )
            return newPipe
        }
        Log.i(
            TAG_YOUTUBE_RESOLVE,
            "DIAG youtube_backend_fallback from=newpipe to=yt-dlp " +
                "reason=${newPipe["errorCode"] ?: "incomplete_streams"} " +
                "audio=$audioCount video=$videoCount"
        )
        val ytDlp = YtDlpResolver.resolve(applicationContext, targetUrl, ytdlpClient) {
            resolveNewPipeMetadata(targetUrl)
        }
        Log.i(
            TAG_YOUTUBE_RESOLVE,
            "DIAG youtube_backend selected=yt-dlp source=auto " +
                "error=${ytDlp["errorCode"] ?: "none"}"
        )
        // Keep NewPipe metadata (title/thumbnail/duration) when yt-dlp fails.
        val newPipeTitle = newPipe["title"]?.toString().orEmpty()
        if (ytDlp["errorCode"] != null && newPipeTitle.isNotBlank()) {
            return ytDlp + mapOf(
                "title" to (newPipe["title"] ?: ytDlp["title"]),
                "author" to (newPipe["author"] ?: ytDlp["author"]),
                "durationMs" to (newPipe["durationMs"] ?: ytDlp["durationMs"]),
                "thumbnailUrl" to (newPipe["thumbnailUrl"] ?: ytDlp["thumbnailUrl"])
            )
        }
        return ytDlp
    }

    /**
     * Bounds the blocking NewPipe extraction to 15 s. The extractor thread may
     * still finish afterwards; its result is discarded.
     */
    private fun resolveNewPipeWithTimeout(targetUrl: String): Map<String, Any?> {
        val future = executor.submit<Map<String, Any?>> {
            NewPipeResolver.resolve(targetUrl)
        }
        return try {
            future.get(NEWPIPE_TIMEOUT_SECONDS, TimeUnit.SECONDS)
        } catch (timeout: TimeoutException) {
            future.cancel(true)
            Log.w(
                TAG_YOUTUBE_RESOLVE,
                "DIAG newpipe_resolve_timeout ms=${NEWPIPE_TIMEOUT_SECONDS * 1000}"
            )
            mapOf(
                "errorCode" to "timeout",
                "errorMessage" to "انتهت مهلة تحليل الفيديو من YouTube.",
                "resolverBackend" to "newpipe",
                "audioStreams" to emptyList<Map<String, Any?>>(),
                "videoStreams" to emptyList<Map<String, Any?>>()
            )
        } catch (error: Exception) {
            Log.w(
                TAG_YOUTUBE_RESOLVE,
                "DIAG newpipe_resolve_exec_failed type=${error.javaClass.simpleName}"
            )
            mapOf(
                "errorCode" to "newpipe_failed",
                "resolverBackend" to "newpipe",
                "audioStreams" to emptyList<Map<String, Any?>>(),
                "videoStreams" to emptyList<Map<String, Any?>>()
            )
        }
    }

    private fun handleYouTubeMergedDownload(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url")?.trim()
        val height = call.argument<Int>("height") ?: 720
        val formatSelector = call.argument<String>("formatSelector").orEmpty()
        val formatCandidates = call.argument<List<*>>("formatCandidates")
            ?.mapNotNull { it?.toString() }
            .orEmpty()
        val formatBranches = call.argument<List<*>>("formatBranches")
            ?.mapNotNull { it?.toString() }
            .orEmpty()
        val outputBasePath = call.argument<String>("outputBasePath")?.trim()
        val processId = call.argument<String>("processId")?.trim()
        if (url.isNullOrEmpty() || outputBasePath.isNullOrEmpty() || processId.isNullOrEmpty()) {
            result.success(mapOf("success" to false, "errorCode" to "invalid_args"))
            return
        }
        executor.execute {
            val response = YtDlpResolver.downloadMergedVideo(
                applicationContext,
                url,
                height,
                outputBasePath,
                processId,
                formatSelector,
                formatCandidates,
                formatBranches
            ) { percent, eta ->
                mainHandler.post {
                    youtubeResolverChannel?.invokeMethod(
                        "downloadProgress",
                        mapOf(
                            "processId" to processId,
                            "percent" to percent,
                            "etaSeconds" to eta.coerceAtLeast(0L)
                        )
                    )
                }
            }
            mainHandler.post { result.success(response) }
        }
    }

    /** NewPipe is retained for metadata only when yt-dlp omits it or fails. */
    private fun resolveNewPipeMetadata(targetUrl: String): Map<String, Any?>? {
        return try {
            ensureNewPipeInitialized()
            val youtubeService = ServiceList.YouTube
            val normalizedUrl = try {
                val parsedId = youtubeService.streamLHFactory.getId(targetUrl)
                "https://www.youtube.com/watch?v=$parsedId"
            } catch (_: Exception) {
                targetUrl
            }
            val info = StreamInfo.getInfo(youtubeService, normalizedUrl)
            val thumbnail = info.thumbnails
                .maxByOrNull { it.height * it.width }
                ?.url
                ?: info.thumbnails.firstOrNull()?.url
            mapOf(
                "title" to info.name,
                "author" to info.uploaderName,
                "durationMs" to info.duration.takeIf { it > 0 }?.times(1000L),
                "thumbnailUrl" to thumbnail
            )
        } catch (error: Exception) {
            Log.d(TAG_YOUTUBE_RESOLVE, "NewPipe metadata fallback unavailable (${error.javaClass.simpleName})")
            null
        }
    }

    private fun handleExtractAudio(call: MethodCall, result: MethodChannel.Result) {
        val inputPath = call.argument<String>("inputPath")
        val outputPath = call.argument<String>("outputPath")
        if (inputPath.isNullOrBlank() || outputPath.isNullOrBlank()) {
            result.error("INVALID_ARGS", "inputPath and outputPath are required", null)
            return
        }
        executor.execute {
            try {
                extractAacToM4a(inputPath, outputPath)
                mainHandler.post { result.success(outputPath) }
            } catch (e: Exception) {
                try {
                    File(outputPath).delete()
                } catch (_: Exception) {
                }
                mainHandler.post {
                    result.error(
                        "CONVERSION_FAILED",
                        e.message ?: "Audio extraction failed",
                        e.javaClass.simpleName
                    )
                }
            }
        }
    }

    private fun handleVerifyContentUri(call: MethodCall, result: MethodChannel.Result) {
        val uriString = call.argument<String>("uri")
        if (uriString.isNullOrBlank()) {
            result.success(false)
            return
        }
        executor.execute {
            var readable = false
            try {
                val uri = Uri.parse(uriString)
                contentResolver.openAssetFileDescriptor(uri, "r")?.use { afd ->
                    val length = afd.length
                    if (length > 0) {
                        readable = true
                    } else {
                        contentResolver.openInputStream(uri)?.use { stream ->
                            val buf = ByteArray(16)
                            readable = stream.read(buf) > 0
                        }
                    }
                }
            } catch (_: Exception) {
                readable = false
            }
            mainHandler.post { result.success(readable) }
        }
    }

    private fun extractAacToM4a(inputPath: String, outputPath: String) {
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        try {
            extractor.setDataSource(inputPath)
            var audioTrackIndex = -1
            var audioFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/mp4a-latm") || mime == "audio/aac") {
                    audioTrackIndex = i
                    audioFormat = format
                    break
                }
            }
            if (audioTrackIndex < 0 || audioFormat == null) {
                throw IllegalStateException("No AAC audio track found in source container")
            }

            extractor.selectTrack(audioTrackIndex)
            val outFile = File(outputPath)
            outFile.parentFile?.mkdirs()
            if (outFile.exists()) outFile.delete()

            muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val dstTrack = muxer.addTrack(audioFormat)
            muxer.start()
            muxerStarted = true

            val maxInput = if (audioFormat.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                audioFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
            } else {
                256 * 1024
            }
            val bufferSize = maxInput.coerceIn(64 * 1024, 2 * 1024 * 1024)
            val buffer = ByteBuffer.allocate(bufferSize)
            val bufferInfo = MediaCodec.BufferInfo()

            while (true) {
                bufferInfo.offset = 0
                bufferInfo.size = extractor.readSampleData(buffer, 0)
                if (bufferInfo.size < 0) {
                    bufferInfo.size = 0
                    break
                }
                bufferInfo.presentationTimeUs = extractor.sampleTime
                @Suppress("DEPRECATION")
                bufferInfo.flags = extractor.sampleFlags
                muxer.writeSampleData(dstTrack, buffer, bufferInfo)
                extractor.advance()
            }

            muxer.stop()
            muxerStarted = false
            if (!outFile.exists() || outFile.length() <= 0) {
                throw IllegalStateException("Extracted M4A file is empty")
            }
        } finally {
            try {
                if (muxerStarted) muxer?.stop()
            } catch (_: Exception) {
            }
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private class MuxException(
        val code: String,
        message: String,
        val stage: String = "validation"
    ) : Exception(message)

    private class NativeMuxStageException(val stage: String, cause: Exception) :
        Exception(cause.message, cause)

    private fun handleMuxDashMp4(call: MethodCall, result: MethodChannel.Result) {
        val videoPath = call.argument<String>("videoPath")
        val audioPath = call.argument<String>("audioPath")
        val outputPath = call.argument<String>("outputPath")
        if (videoPath.isNullOrBlank() || audioPath.isNullOrBlank() || outputPath.isNullOrBlank()) {
            result.success(
                mapOf(
                    "success" to false,
                    "errorCode" to "invalid_args",
                    "errorMessage" to "مسارات الدمج غير صالحة."
                )
            )
            return
        }
        executor.execute {
            Log.i(
                TAG_YOUTUBE_RESOLVE,
                "DIAG native_mux_inputs video=${summarizeMuxFile(videoPath)} " +
                    "audio=${summarizeMuxFile(audioPath)} output=${summarizeMuxFile(outputPath)}"
            )
            try {
                val size = muxDashToMp4(videoPath, audioPath, outputPath)
                mainHandler.post {
                    result.success(
                        mapOf(
                            "success" to true,
                            "outputPath" to outputPath,
                            "size" to size
                        )
                    )
                }
            } catch (e: MuxException) {
                Log.w(
                    TAG_YOUTUBE_RESOLVE,
                    "DIAG native_mux_failed stage=${e.stage} code=${e.code} " +
                        "video=${summarizeMuxFile(videoPath)} " +
                        "audio=${summarizeMuxFile(audioPath)} " +
                        "output=${summarizeMuxFile(outputPath)}"
                )
                try {
                    File(outputPath).delete()
                } catch (_: Exception) {
                }
                mainHandler.post {
                    result.success(
                        mapOf(
                            "success" to false,
                            "errorCode" to e.code,
                            "errorMessage" to (e.message ?: "تعذر دمج الصوت والفيديو."),
                            "errorStage" to e.stage,
                            "detail" to "code=${e.code}"
                        )
                    )
                }
            } catch (e: NativeMuxStageException) {
                val cause = e.cause
                val detail = buildString {
                    append("stage=${e.stage} ")
                    append("type=${cause?.javaClass?.simpleName ?: "unknown"} ")
                    append("message=${redactMuxText(cause?.message)} ")
                    append("frames=${redactMuxFrames(cause)} ")
                    append("video=${summarizeMuxFile(videoPath)} ")
                    append("audio=${summarizeMuxFile(audioPath)} ")
                    append("output=${summarizeMuxFile(outputPath)}")
                }
                Log.e(
                    TAG_YOUTUBE_RESOLVE,
                    "DASH mux failed (${cause?.javaClass?.simpleName ?: "Exception"}) $detail"
                )
                try {
                    File(outputPath).delete()
                } catch (_: Exception) {
                }
                mainHandler.post {
                    result.success(
                        mapOf(
                            "success" to false,
                            "errorCode" to "mux_failed",
                            "errorMessage" to "تعذر دمج الصوت والفيديو على هذا الجهاز.",
                            "errorStage" to e.stage,
                            "detail" to detail
                        )
                    )
                }
            } catch (e: Exception) {
                val detail = buildString {
                    append("stage=unknown ")
                    append("type=${e.javaClass.simpleName} ")
                    append("message=${redactMuxText(e.message)} ")
                    append("frames=${redactMuxFrames(e)} ")
                    append("video=${summarizeMuxFile(videoPath)} ")
                    append("audio=${summarizeMuxFile(audioPath)} ")
                    append("output=${summarizeMuxFile(outputPath)}")
                }
                Log.e(
                    TAG_YOUTUBE_RESOLVE,
                    "DASH mux failed (${e.javaClass.simpleName}) $detail"
                )
                try {
                    File(outputPath).delete()
                } catch (_: Exception) {
                }
                mainHandler.post {
                    result.success(
                        mapOf(
                            "success" to false,
                            "errorCode" to "mux_failed",
                            "errorMessage" to "تعذر دمج الصوت والفيديو على هذا الجهاز.",
                            "errorStage" to "unknown",
                            "detail" to detail
                        )
                    )
                }
            }
        }
    }

    private fun summarizeMuxFile(path: String): String {
        return try {
            val file = File(path)
            val parent = file.parentFile
            val exists = file.exists()
            val pattern = file.name.replace(Regex("[A-Za-z0-9]{8,}"), "<id>")
            "pattern=$pattern exists=$exists size=${if (exists) file.length() else -1L} " +
                "readable=${file.canRead()} canWrite=${file.canWrite()} " +
                "parentExists=${parent?.exists() == true} parentCanWrite=${parent?.canWrite() == true}"
        } catch (_: Exception) {
            "pattern=<error> exists=false size=-1 readable=false canWrite=false"
        }
    }

    private fun redactMuxText(raw: String?): String {
        if (raw.isNullOrBlank()) return "none"
        return raw
            .replace(Regex("https?://\\S+"), "<url>")
            .replace(
                Regex("(?i)(cookie|authorization|token|signature|sig|key)\\s*[:=]\\s*[^\\s&,;]+"),
                "<secret>"
            )
            .replace(Regex("/(?:data|storage|sdcard|mnt)/[^\\s'\"]+"), "<path>")
            .replace(Regex("[\\r\\n]+"), " ")
            .take(320)
    }

    private fun redactMuxFrames(error: Throwable?): String {
        val frames = error?.stackTrace?.take(6)?.joinToString("<-") { frame ->
            "${frame.className.substringAfterLast('.')}.${frame.methodName}:${frame.lineNumber}"
        }.orEmpty()
        return frames.ifBlank { "none" }
    }

    /**
     * Muxes a DASH video-only MP4 (H.264/H.265) with an AAC/M4A audio track
     * into a single MP4 using MediaExtractor + MediaMuxer (no FFmpeg).
     */
    private fun muxDashToMp4(videoPath: String, audioPath: String, outputPath: String): Long {
        val videoExtractor = MediaExtractor()
        val audioExtractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        var stage = "init"
        try {
            stage = "video_set_data_source"
            videoExtractor.setDataSource(videoPath)
            stage = "audio_set_data_source"
            audioExtractor.setDataSource(audioPath)

            stage = "video_track_selection"
            val videoTrack = findTrack(videoExtractor) { it.startsWith("video/") }
            if (videoTrack < 0) {
                throw MuxException("no_video_track", "لم يتم العثور على مسار فيديو صالح.", stage)
            }
            val videoFormat = videoExtractor.getTrackFormat(videoTrack)
            val videoMime = videoFormat.getString(MediaFormat.KEY_MIME) ?: ""
            if (videoMime != "video/avc" && videoMime != "video/hevc") {
                throw MuxException(
                    "unsupported_codec",
                    "صيغة الفيديو هذه غير مدعومة للدمج على هذا الجهاز",
                    stage
                )
            }

            stage = "audio_track_selection"
            val audioTrack = findTrack(audioExtractor) {
                it == "audio/mp4a-latm" || it == "audio/aac"
            }
            if (audioTrack < 0) {
                throw MuxException(
                    "unsupported_audio",
                    "صيغة الصوت هذه غير مدعومة للدمج على هذا الجهاز",
                    stage
                )
            }
            val audioFormat = audioExtractor.getTrackFormat(audioTrack)

            videoExtractor.selectTrack(videoTrack)
            audioExtractor.selectTrack(audioTrack)

            stage = "prepare_output"
            val outFile = File(outputPath)
            outFile.parentFile?.mkdirs()
            if (outFile.exists()) outFile.delete()

            stage = "create_media_muxer"
            muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            stage = "add_tracks"
            val outVideoTrack = muxer.addTrack(videoFormat)
            val outAudioTrack = muxer.addTrack(audioFormat)
            if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                try {
                    muxer.setOrientationHint(videoFormat.getInteger(MediaFormat.KEY_ROTATION))
                } catch (_: Exception) {
                }
            }
            stage = "muxer_start"
            muxer.start()
            muxerStarted = true

            stage = "allocate_buffers"
            val videoBuffer = ByteBuffer.allocate(bufferSizeFor(videoFormat))
            val audioBuffer = ByteBuffer.allocate(bufferSizeFor(audioFormat))
            val bufferInfo = MediaCodec.BufferInfo()

            stage = "write_samples"
            var videoSize = videoExtractor.readSampleData(videoBuffer, 0)
            var audioSize = audioExtractor.readSampleData(audioBuffer, 0)
            var lastVideoPts = -1L
            var lastAudioPts = -1L

            while (videoSize >= 0 || audioSize >= 0) {
                val videoTime = if (videoSize >= 0) videoExtractor.sampleTime else Long.MAX_VALUE
                val audioTime = if (audioSize >= 0) audioExtractor.sampleTime else Long.MAX_VALUE

                if (videoTime <= audioTime) {
                    bufferInfo.offset = 0
                    bufferInfo.size = videoSize
                    bufferInfo.presentationTimeUs = monotonicPts(videoTime, lastVideoPts)
                    lastVideoPts = bufferInfo.presentationTimeUs
                    @Suppress("DEPRECATION")
                    bufferInfo.flags = videoExtractor.sampleFlags
                    muxer.writeSampleData(outVideoTrack, videoBuffer, bufferInfo)
                    videoExtractor.advance()
                    videoSize = videoExtractor.readSampleData(videoBuffer, 0)
                } else {
                    bufferInfo.offset = 0
                    bufferInfo.size = audioSize
                    bufferInfo.presentationTimeUs = monotonicPts(audioTime, lastAudioPts)
                    lastAudioPts = bufferInfo.presentationTimeUs
                    @Suppress("DEPRECATION")
                    bufferInfo.flags = audioExtractor.sampleFlags
                    muxer.writeSampleData(outAudioTrack, audioBuffer, bufferInfo)
                    audioExtractor.advance()
                    audioSize = audioExtractor.readSampleData(audioBuffer, 0)
                }
            }

            stage = "muxer_stop"
            muxer.stop()
            muxerStarted = false

            stage = "verify_output"
            if (!outFile.exists() || outFile.length() <= 0) {
                throw MuxException("mux_failed", "ملف الفيديو المدمج فارغ.", stage)
            }
            return outFile.length()
        } catch (e: MuxException) {
            throw e
        } catch (e: Exception) {
            throw NativeMuxStageException(stage, e)
        } finally {
            try {
                if (muxerStarted) muxer?.stop()
            } catch (_: Exception) {
            }
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
            try {
                videoExtractor.release()
            } catch (_: Exception) {
            }
            try {
                audioExtractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun findTrack(
        extractor: MediaExtractor,
        predicate: (String) -> Boolean
    ): Int {
        for (index in 0 until extractor.trackCount) {
            val mime = extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME) ?: continue
            if (predicate(mime)) return index
        }
        return -1
    }

    private fun bufferSizeFor(format: MediaFormat): Int {
        val maxInput = if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
            format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
        } else {
            1024 * 1024
        }
        return maxInput.coerceIn(256 * 1024, 8 * 1024 * 1024)
    }

    private fun monotonicPts(sampleTime: Long, lastPts: Long): Long {
        val clamped = sampleTime.coerceAtLeast(0L)
        return if (clamped > lastPts) clamped else lastPts + 1
    }

    private fun handleSaveCompletedAudioToMediaStore(call: MethodCall, result: MethodChannel.Result) {
        val sourcePath = call.argument<String>("sourcePath")?.trim()
        val displayName = call.argument<String>("displayName")?.trim()
        val mimeType = call.argument<String>("mimeType")?.trim()
        val token = call.argument<String>("token")
        if (sourcePath.isNullOrEmpty() || displayName.isNullOrEmpty()) {
            mainHandler.post {
                result.success(
                    mapOf<String, Any?>(
                        "success" to false,
                        "errorCode" to "INVALID_ARGS",
                        "errorMessage" to "sourcePath and displayName are required"
                    )
                )
            }
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            mainHandler.post {
                result.success(
                    mapOf<String, Any?>(
                        "success" to false,
                        "errorCode" to "UNSUPPORTED_SDK",
                        "errorMessage" to "MediaStore IS_PENDING requires Android 10+"
                    )
                )
            }
            return
        }
        executor.execute {
            saveCompletedAudioToMediaStore(sourcePath, displayName, mimeType, token, call.argument<Boolean>("isVideo") == true, result)
        }
    }

    private fun saveCompletedAudioToMediaStore(
        sourcePath: String,
        displayName: String,
        mimeType: String?,
        token: String?,
        isVideo: Boolean,
        result: MethodChannel.Result
    ) {
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists() || sourceFile.length() <= 0L) {
            mainHandler.post {
                result.success(
                    mapOf<String, Any?>(
                        "success" to false,
                        "errorCode" to "SOURCE_MISSING",
                        "errorMessage" to "Source file missing or empty: $sourcePath"
                    )
                )
            }
            return
        }
        var insertedUri: Uri? = null
        var movedTargetFile: File? = null
        try {
            val relativePath = if (isVideo) "${Environment.DIRECTORY_MOVIES}/Voxa" else "${Environment.DIRECTORY_MUSIC}/Voxa"
            val collection = if (isVideo) {
                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            } else {
                MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            }
            Log.i(
                "MeloImportSave",
                "video_save_target collection=${if (isVideo) "Video" else "Audio"} relativePath=$relativePath " +
                    "mimeType=${mimeType ?: "unknown"} codePath=saveCompletedMediaToMediaStore"
            )
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(
                    MediaStore.MediaColumns.MIME_TYPE,
                    mimeType?.takeIf { it.isNotEmpty() } ?: "audio/mpeg"
                )
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(collection, values)
                ?: throw IOException("MediaStore insert returned null")
            insertedUri = uri

            // Best effort: if the requested MediaStore DATA path is reachable via a
            // same-volume rename, this avoids copying at all. Otherwise fall back to
            // a 1 MB buffered copy straight into the pending MediaStore URI.
            @Suppress("DEPRECATION")
            val requestedPath = queryMediaStoreString(uri, MediaStore.MediaColumns.DATA)
            var renamed = false
            if (!requestedPath.isNullOrBlank()) {
                val dest = File(requestedPath)
                if (dest.absolutePath != sourceFile.absolutePath) {
                    try {
                        dest.parentFile?.mkdirs()
                        if (sourceFile.renameTo(dest)) {
                            renamed = true
                            movedTargetFile = dest
                        }
                    } catch (_: Exception) {
                    }
                }
            }
            if (renamed) {
                emitMediaStoreSaveProgress(token, 1.0)
            } else {
                copyFileToMediaStoreUri(sourceFile, uri, token)
            }

            val complete = ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
            }
            contentResolver.update(uri, complete, null, null)

            @Suppress("DEPRECATION")
            val finalLocation = queryMediaStoreString(uri, MediaStore.MediaColumns.DATA)
            val finalSize = queryMediaStoreLong(uri, MediaStore.MediaColumns.SIZE)
            val response = mapOf<String, Any?>(
                "success" to true,
                "uri" to uri.toString(),
                "location" to (finalLocation?.takeIf { it.isNotBlank() } ?: uri.toString()),
                "size" to if (finalSize > 0L) finalSize else sourceFile.length()
            )
            mainHandler.post { result.success(response) }
        } catch (e: Exception) {
            // Roll back a same-volume rename before deleting the pending row so the
            // Dart fallback can still find the source at its original path.
            val moved = movedTargetFile
            if (moved != null && moved.exists() && !sourceFile.exists()) {
                try {
                    moved.renameTo(sourceFile)
                } catch (_: Exception) {
                }
            }
            val failedUri = insertedUri
            if (failedUri != null) {
                try {
                    contentResolver.delete(failedUri, null, null)
                } catch (_: Exception) {
                }
            }
            mainHandler.post {
                result.success(
                    mapOf<String, Any?>(
                        "success" to false,
                        "errorCode" to (e.javaClass.simpleName ?: "SAVE_FAILED"),
                        "errorMessage" to (e.message ?: "Failed to save audio to MediaStore")
                    )
                )
            }
        }
    }

    private fun copyFileToMediaStoreUri(sourceFile: File, uri: Uri, token: String?) {
        val totalBytes = sourceFile.length().coerceAtLeast(1L)
        val outputStream = contentResolver.openOutputStream(uri, "w")
            ?: throw IOException("Cannot open MediaStore output stream")
        var copied = 0L
        var lastReport = 0L
        FileInputStream(sourceFile).use { input ->
            outputStream.use { output ->
                val inputChannel = input.channel
                val outputChannel = Channels.newChannel(output)
                val buffer = ByteBuffer.allocateDirect(1024 * 1024)
                while (true) {
                    buffer.clear()
                    val read = inputChannel.read(buffer)
                    if (read <= 0) break
                    buffer.flip()
                    while (buffer.hasRemaining()) {
                        outputChannel.write(buffer)
                    }
                    copied += read.toLong()
                    val now = SystemClock.elapsedRealtime()
                    if (lastReport == 0L || now - lastReport >= 200L || copied >= totalBytes) {
                        lastReport = now
                        emitMediaStoreSaveProgress(
                            token,
                            (copied.toDouble() / totalBytes.toDouble()).coerceIn(0.0, 1.0)
                        )
                    }
                }
                output.flush()
            }
        }
        if (copied <= 0L) {
            throw IOException("Copied 0 bytes to MediaStore")
        }
        emitMediaStoreSaveProgress(token, 1.0)
    }

    private fun emitMediaStoreSaveProgress(token: String?, progress: Double) {
        if (token.isNullOrEmpty()) return
        mainHandler.post {
            try {
                mediaToolsChannel?.invokeMethod(
                    "mediaStoreSaveProgress",
                    mapOf("token" to token, "progress" to progress)
                )
            } catch (_: Exception) {
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun queryMediaStoreString(uri: Uri, column: String): String? {
        return try {
            contentResolver.query(uri, arrayOf(column), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(column)
                    if (index >= 0 && !cursor.isNull(index)) cursor.getString(index) else null
                } else {
                    null
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun queryMediaStoreLong(uri: Uri, column: String): Long {
        return try {
            contentResolver.query(uri, arrayOf(column), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(column)
                    if (index >= 0 && !cursor.isNull(index)) cursor.getLong(index) else 0L
                } else {
                    0L
                }
            } ?: 0L
        } catch (_: Exception) {
            0L
        }
    }

    private fun handleDeleteAudioFile(call: MethodCall, result: MethodChannel.Result) {        val location = call.argument<String>("uri")?.trim()
        if (location.isNullOrEmpty()) {
            result.error("INVALID_ARGS", "uri is required", null)
            return
        }
        if (pendingDeleteResult != null) {
            result.error("DELETE_IN_PROGRESS", "Another delete confirmation is pending", null)
            return
        }

        executor.execute {
            try {
                if (location.startsWith("content://")) {
                    deleteContentUri(Uri.parse(location), result)
                    return@execute
                }

                val path = if (location.startsWith("file://")) {
                    Uri.parse(location).path ?: location
                } else {
                    location
                }
                val file = File(path)
                if (!file.exists()) {
                    mainHandler.post { result.success(true) }
                    return@execute
                }

                if (file.delete()) {
                    try {
                        @Suppress("DEPRECATION")
                        contentResolver.delete(
                            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                            "${MediaStore.MediaColumns.DATA} = ?",
                            arrayOf(path)
                        )
                    } catch (_: Exception) {
                    }
                    mainHandler.post { result.success(true) }
                    return@execute
                }

                val mediaUri = findAudioMediaStoreUriByPath(path)
                if (mediaUri != null) {
                    deleteContentUri(mediaUri, result)
                } else {
                    mainHandler.post { result.success(false) }
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error(
                        "DELETE_FAILED",
                        e.message ?: "Failed to delete audio file",
                        e.javaClass.simpleName
                    )
                }
            }
        }
    }

    private fun findAudioMediaStoreUriByPath(path: String): Uri? {
        return try {
            @Suppress("DEPRECATION")
            val projection = arrayOf(MediaStore.MediaColumns._ID)
            @Suppress("DEPRECATION")
            val selection = "${MediaStore.MediaColumns.DATA} = ?"
            contentResolver.query(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                projection,
                selection,
                arrayOf(path),
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val id = cursor.getLong(0)
                    ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id)
                } else {
                    null
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun doesContentUriExist(uri: Uri): Boolean {
        return try {
            contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns._ID),
                null,
                null,
                null
            )?.use { cursor ->
                cursor.count > 0
            } ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun deleteContentUri(uri: Uri, result: MethodChannel.Result) {
        try {
            val deletedRows = contentResolver.delete(uri, null, null)
            if (deletedRows > 0 || !doesContentUriExist(uri)) {
                mainHandler.post { result.success(true) }
                return
            }
            mainHandler.post { result.success(false) }
        } catch (sec: SecurityException) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                mainHandler.post {
                    try {
                        pendingDeleteResult = result
                        pendingDeleteUri = uri
                        val pendingIntent = MediaStore.createDeleteRequest(
                            contentResolver,
                            listOf(uri)
                        )
                        startIntentSenderForResult(
                            pendingIntent.intentSender,
                            DELETE_REQUEST_CODE,
                            null,
                            0,
                            0,
                            0
                        )
                    } catch (e: Exception) {
                        pendingDeleteResult = null
                        pendingDeleteUri = null
                        result.error(
                            "DELETE_FAILED",
                            e.message ?: "Unable to launch delete confirmation",
                            e.javaClass.simpleName
                        )
                    }
                }
            } else if (Build.VERSION.SDK_INT == Build.VERSION_CODES.Q &&
                sec is RecoverableSecurityException
            ) {
                mainHandler.post {
                    try {
                        pendingDeleteResult = result
                        pendingDeleteUri = uri
                        val sender = sec.userAction.actionIntent.intentSender
                        startIntentSenderForResult(
                            sender,
                            DELETE_RECOVERABLE_REQUEST_CODE,
                            null,
                            0,
                            0,
                            0
                        )
                    } catch (e: Exception) {
                        pendingDeleteResult = null
                        pendingDeleteUri = null
                        result.error(
                            "DELETE_FAILED",
                            e.message ?: "Unable to launch delete confirmation",
                            e.javaClass.simpleName
                        )
                    }
                }
            } else {
                mainHandler.post { result.success(false) }
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        when (requestCode) {
            DELETE_REQUEST_CODE -> {
                val res = pendingDeleteResult
                pendingDeleteResult = null
                pendingDeleteUri = null
                res?.success(resultCode == Activity.RESULT_OK)
            }
            DELETE_RECOVERABLE_REQUEST_CODE -> {
                val res = pendingDeleteResult
                val uri = pendingDeleteUri
                pendingDeleteResult = null
                pendingDeleteUri = null
                if (resultCode != Activity.RESULT_OK || uri == null || res == null) {
                    res?.success(false)
                    return
                }
                executor.execute {
                    val deleted = try {
                        contentResolver.delete(uri, null, null) > 0 || !doesContentUriExist(uri)
                    } catch (_: Exception) {
                        false
                    }
                    mainHandler.post { res.success(deleted) }
                }
            }
            VIDEO_DELETE_REQUEST_CODE -> {
                val res = pendingVideoDeleteResult
                val uris = pendingVideoDeleteUris
                pendingVideoDeleteResult = null
                pendingVideoDeleteUris = emptyList()
                if (res == null) return
                executor.execute {
                    val remaining = uris.count { uriExists(it) }
                    val deleted = uris.size - remaining
                    val status = when {
                        remaining == 0 && deleted > 0 -> "deleted"
                        resultCode != Activity.RESULT_OK -> "cancelled"
                        else -> "failed"
                    }
                    Log.i(
                        TAG_YOUTUBE_RESOLVE,
                        "DIAG video_delete result=$status api=${Build.VERSION.SDK_INT} " +
                            "path=request deleted=$deleted failed=$remaining"
                    )
                    mainHandler.post {
                        res.success(
                            mapOf(
                                "status" to status,
                                "deleted" to deleted,
                                "failed" to remaining,
                                "path" to "request"
                            )
                        )
                    }
                }
            }
            else -> super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onDestroy() {
        pendingDeleteResult?.success(false)
        pendingDeleteResult = null
        pendingDeleteUri = null
        pendingVideoDeleteResult?.success(
            mapOf("status" to "cancelled", "path" to "request")
        )
        pendingVideoDeleteResult = null
        pendingVideoDeleteUris = emptyList()
        executor.shutdown()
        super.onDestroy()
    }
}
