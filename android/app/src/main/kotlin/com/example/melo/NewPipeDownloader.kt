package com.example.melo

import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.RequestBody.Companion.toRequestBody
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import java.io.IOException
import java.util.concurrent.TimeUnit

class NewPipeDownloader private constructor() : Downloader() {
    companion object {
        val instance: NewPipeDownloader by lazy { NewPipeDownloader() }
        const val DESKTOP_USER_AGENT =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0"
        const val ANDROID_FALLBACK_USER_AGENT =
            "com.google.android.youtube/19.29.37 (Linux; U; Android 14) gzip"
        const val IOS_USER_AGENT =
            "com.google.ios.youtube/19.29.1 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X;)"
    }

    @Volatile
    var lastAndroidUserAgent: String? = null
        private set

    @Volatile
    var lastWebUserAgent: String? = null
        private set

    private val client: OkHttpClient = OkHttpClient.Builder()
        .readTimeout(25, TimeUnit.SECONDS)
        .connectTimeout(15, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    @Throws(IOException::class, ReCaptchaException::class)
    override fun execute(request: Request): Response {
        val url = request.url()
        val method = request.httpMethod()
        val headers = request.headers()
        val dataToSend = request.dataToSend()

        val requestBody = when {
            dataToSend != null -> {
                val contentType = headers["Content-Type"]?.firstOrNull()
                    ?: "application/octet-stream"
                dataToSend.toRequestBody(contentType.toMediaTypeOrNull())
            }
            method.equals("POST", ignoreCase = true) -> ByteArray(0).toRequestBody(null)
            else -> null
        }

        val extractorUa = headers.entries
            .firstOrNull { it.key.equals("User-Agent", ignoreCase = true) }
            ?.value
            ?.firstOrNull()
            ?.takeIf { it.isNotBlank() }

        val effectiveUa = extractorUa ?: DESKTOP_USER_AGENT
        if (extractorUa != null && url.contains("youtubei/v1/player")) {
            if (extractorUa.contains("Android", ignoreCase = true) ||
                extractorUa.contains("com.google.android", ignoreCase = true)
            ) {
                lastAndroidUserAgent = extractorUa
            } else {
                lastWebUserAgent = extractorUa
            }
        }

        val builder = okhttp3.Request.Builder()
            .url(url)
            .method(method, requestBody)
            .header("User-Agent", effectiveUa)

        for ((headerName, headerValues) in headers) {
            if (headerName.equals("User-Agent", ignoreCase = true)) continue
            for (headerValue in headerValues) {
                builder.addHeader(headerName, headerValue)
            }
        }

        client.newCall(builder.build()).execute().use { okResponse ->
            val latestUrl = okResponse.request.url.toString()
            if (okResponse.code == 429) {
                throw ReCaptchaException("reCaptcha Challenge requested", latestUrl)
            }
            val bodyString = okResponse.body?.string() ?: ""
            return Response(
                okResponse.code,
                okResponse.message,
                okResponse.headers.toMultimap(),
                bodyString,
                latestUrl
            )
        }
    }

    /**
     * Returns the client-matching HTTP headers required to download a YouTube
     * stream URL without triggering YouTube's User-Agent mismatch throttling.
     */
    fun headersForStreamUrl(streamUrl: String): Map<String, String> {
        val clientParam = try {
            android.net.Uri.parse(streamUrl).getQueryParameter("c")?.uppercase()
        } catch (_: Exception) {
            null
        }

        if (clientParam != null && clientParam.startsWith("IOS")) {
            return mapOf("User-Agent" to IOS_USER_AGENT)
        }

        if (clientParam != null && clientParam.startsWith("ANDROID")) {
            val androidUa = lastAndroidUserAgent ?: ANDROID_FALLBACK_USER_AGENT
            return mapOf("User-Agent" to androidUa)
        }

        val webUa = lastWebUserAgent ?: DESKTOP_USER_AGENT
        return mapOf(
            "User-Agent" to webUa,
            "Referer" to "https://www.youtube.com/",
            "Origin" to "https://www.youtube.com"
        )
    }
}
