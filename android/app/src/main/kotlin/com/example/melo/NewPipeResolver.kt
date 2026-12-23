package com.example.melo

import android.util.Log
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.exceptions.AccountTerminatedException
import org.schabi.newpipe.extractor.exceptions.AgeRestrictedContentException
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.GeographicRestrictionException
import org.schabi.newpipe.extractor.exceptions.PaidContentException
import org.schabi.newpipe.extractor.exceptions.ParsingException
import org.schabi.newpipe.extractor.exceptions.PrivateContentException
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.exceptions.UnsupportedContentInCountryException
import org.schabi.newpipe.extractor.localization.Localization
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.AudioTrackType
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.VideoStream
import java.io.IOException

/**
 * Primary YouTube format resolver backed by NewPipeExtractor.
 *
 * Emits the same map shape as [YtDlpResolver.parseInfoJson] so the Dart
 * `YouTubeResolutionResult.fromNativeMap` contract stays unchanged. Only the
 * original-language audio track is kept when the extractor exposes track types.
 * URLs are never logged.
 */
internal object NewPipeResolver {
    private const val TAG = "MeloYouTubeResolve"
    private const val UNKNOWN_KBPS = -1

    private val initLock = Any()

    @Volatile private var initialized = false

    fun ensureInitialized() {
        if (initialized) return
        synchronized(initLock) {
            if (initialized) return
            NewPipe.init(NewPipeDownloader.instance, Localization("en", "US"))
            initialized = true
        }
    }

    fun resolve(url: String): Map<String, Any?> {
        val clock = System.nanoTime()
        return try {
            ensureInitialized()
            val info = StreamInfo.getInfo(ServiceList.YouTube, url)
            val durationSeconds = info.duration.takeIf { it > 0 } ?: 0L
            val durationMs = durationSeconds.takeIf { it > 0 }?.times(1000L)

            val rawAudio = info.audioStreams.orEmpty()
            val originalAudio = rawAudio.filter { stream ->
                val trackType = stream.audioTrackType
                trackType == null || trackType == AudioTrackType.ORIGINAL
            }
            val audioSource = originalAudio.ifEmpty { rawAudio }
            val audio = audioSource.mapNotNull { audioMap(it, durationMs) }

            val muxed = info.videoStreams.orEmpty().mapNotNull {
                videoMap(it, durationMs)
            }
            val videoOnly = info.videoOnlyStreams.orEmpty().mapNotNull {
                videoMap(it, durationMs)
            }

            val maxHeight = (muxed + videoOnly)
                .mapNotNull { (it["heightP"] as? Number)?.toInt() }
                .maxOrNull() ?: 0
            Log.i(
                TAG,
                "DIAG newpipe_resolve_ms=${(System.nanoTime() - clock) / 1_000_000} " +
                    "audio=${audio.size} muxed=${muxed.size} videoOnly=${videoOnly.size} " +
                    "maxHeight=$maxHeight backend=newpipe"
            )

            val thumbnail = info.thumbnails
                .maxByOrNull { it.height * it.width }
                ?.url
                ?: info.thumbnails.firstOrNull()?.url
            mapOf(
                "title" to info.name,
                "author" to info.uploaderName,
                "durationMs" to durationMs,
                "thumbnailUrl" to thumbnail,
                "resolverBackend" to "newpipe",
                "audioStreams" to audio,
                "videoStreams" to (muxed + videoOnly)
            )
        } catch (error: Exception) {
            Log.w(
                TAG,
                "DIAG newpipe_resolve_failed type=${error.javaClass.simpleName} " +
                    "ms=${(System.nanoTime() - clock) / 1_000_000}"
            )
            mapOf(
                "errorCode" to errorCode(error),
                "errorMessage" to "تعذر استخراج مسارات YouTube باستخدام NewPipe.",
                "resolverBackend" to "newpipe",
                "audioStreams" to emptyList<Map<String, Any?>>(),
                "videoStreams" to emptyList<Map<String, Any?>>()
            )
        }
    }

    private fun audioMap(
        stream: AudioStream,
        durationMs: Long?
    ): Map<String, Any?>? {
        val url = stream.url?.takeIf { it.startsWith("https://") } ?: return null
        val mime = stream.format?.mimeType ?: "audio/mp4"
        val isM4a = mime.contains("mp4", true) || mime.contains("aac", true) ||
            mime.contains("m4a", true)
        val rawBitrate = stream.averageBitrate.takeIf { it > 0 }
            ?: stream.bitrate.takeIf { it > 0 }
            ?: 0
        val bitrateKbps = normalizeKbps(rawBitrate, isAudio = true)
        val size = estimateBytes(stream.itagItem?.contentLength, bitrateKbps, durationMs)
        val trackType = stream.audioTrackType?.name?.lowercase()
        return mapOf(
            "url" to url,
            "mimeType" to mime,
            "container" to if (isM4a) "m4a" else "webm",
            "bitrateKbps" to bitrateKbps.takeIf { it > 0 },
            "approxBytes" to size,
            "sizeEstimated" to ((stream.itagItem?.contentLength ?: 0L) <= 0L),
            "isM4a" to isM4a,
            "codecs" to stream.codec,
            "label" to buildString {
                append(if (isM4a) "M4A" else "WebM")
                if (bitrateKbps > 0) append(" • $bitrateKbps kbps")
            },
            "itag" to stream.itag,
            "trackType" to trackType,
            "language" to stream.audioLocale?.toLanguageTag(),
            "trackId" to stream.audioTrackId,
            "trackName" to stream.audioTrackName,
            "headers" to NewPipeDownloader.instance.headersForStreamUrl(url)
        )
    }

    private fun videoMap(
        stream: VideoStream,
        durationMs: Long?
    ): Map<String, Any?>? {
        val url = stream.url?.takeIf { it.startsWith("https://") } ?: return null
        val mime = stream.format?.mimeType ?: "video/mp4"
        val container = if (mime.contains("webm", true)) "webm" else "mp4"
        val codec = stream.codec.orEmpty()
        val height = stream.height.takeIf { it > 0 }
        val rawBitrate = stream.bitrate.takeIf { it > 0 } ?: 0
        val bitrateKbps = normalizeKbps(rawBitrate, isAudio = false)
        val size = estimateBytes(stream.itagItem?.contentLength, bitrateKbps, durationMs)
        val isMuxable = !stream.isVideoOnly || (
            container == "mp4" && (
                codec.isBlank() || codec.startsWith("avc1") ||
                    codec.startsWith("hev1") || codec.startsWith("hvc1")
                )
            )
        return mapOf(
            "url" to url,
            "mimeType" to mime,
            "container" to container,
            "heightP" to height,
            "fps" to stream.fps.takeIf { it > 0 },
            "bitrateKbps" to bitrateKbps.takeIf { it > 0 },
            "approxBytes" to size,
            "sizeEstimated" to ((stream.itagItem?.contentLength ?: 0L) <= 0L),
            "isVideoOnly" to stream.isVideoOnly,
            "isMuxable" to isMuxable,
            "codec" to codec,
            "codecs" to codec,
            "label" to "${if (container == "webm") "WebM" else "MP4"} • ${
                height?.let { "${it}p" } ?: "فيديو"
            }",
            "itag" to stream.itag,
            "headers" to NewPipeDownloader.instance.headersForStreamUrl(url)
        )
    }

    /** NewPipe reports bitrates in kbps; guard against a bps value. */
    private fun normalizeKbps(value: Int, isAudio: Boolean): Int {
        if (value <= 0) return UNKNOWN_KBPS
        return if (isAudio) {
            if (value > 1000) value / 1000 else value
        } else {
            if (value > 100_000) value / 1000 else value
        }
    }

    private fun estimateBytes(
        contentLength: Long?,
        bitrateKbps: Int,
        durationMs: Long?
    ): Long? {
        if (contentLength != null && contentLength > 0L) return contentLength
        if (bitrateKbps <= 0 || durationMs == null || durationMs <= 0L) return null
        return bitrateKbps.toLong() * 1000L * durationMs / 8000L
    }

    private fun errorCode(error: Exception): String = when (error) {
        is AgeRestrictedContentException -> "age_restricted"
        is GeographicRestrictionException,
        is UnsupportedContentInCountryException -> "region_blocked"
        is PaidContentException -> "paid_content"
        is PrivateContentException -> "private_content"
        is ContentNotAvailableException,
        is AccountTerminatedException -> "unavailable"
        is ReCaptchaException -> "rate_limited"
        is ParsingException -> "parse_error"
        is IOException -> "network_error"
        else -> "newpipe_failed"
    }
}
