package com.example.melo

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/**
 * Window-scoped controls for the video player.
 *
 * Brightness only touches this Activity's window (`screenBrightness`) and is
 * restored by [resetBrightness]; the system setting is never modified. Volume
 * uses STREAM_MUSIC with no flags so the system panel is not shown - the
 * player draws its own overlay. Hardware volume-key changes are forwarded to
 * Dart through an EventChannel.
 */
class VideoControlsBridge(private val activity: Activity) :
    EventChannel.StreamHandler {

    private var volumeSink: EventChannel.EventSink? = null
    private var volumeReceiver: BroadcastReceiver? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getBrightness" -> result.success(currentBrightness())
            "setBrightness" -> {
                val value = (call.argument<Double>("value") ?: 0.5)
                    .toFloat()
                    .coerceIn(0.01f, 1f)
                val attrs = activity.window.attributes
                attrs.screenBrightness = value
                activity.window.attributes = attrs
                result.success(value.toDouble())
            }
            "resetBrightness" -> {
                val attrs = activity.window.attributes
                attrs.screenBrightness =
                    WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                activity.window.attributes = attrs
                result.success(null)
            }
            "getVolume" -> result.success(currentVolume())
            "setVolume" -> {
                val value = (call.argument<Double>("value") ?: 0.5)
                    .coerceIn(0.0, 1.0)
                val audio = activity.getSystemService(Context.AUDIO_SERVICE)
                    as AudioManager
                val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                audio.setStreamVolume(
                    AudioManager.STREAM_MUSIC,
                    (value * max).roundToInt(),
                    0
                )
                result.success(value)
            }
            "setKeepScreenOn" -> {
                val enabled = call.argument<Boolean>("value") == true
                if (enabled) {
                    activity.window.addFlags(
                        WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    )
                } else {
                    activity.window.clearFlags(
                        WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    )
                }
                result.success(null)
            }
            "setImmersive" -> {
                setImmersive(call.argument<Boolean>("value") == true)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun currentBrightness(): Double {
        val override = activity.window.attributes.screenBrightness
        if (override >= 0f) return override.toDouble()
        val system = try {
            Settings.System.getInt(
                activity.contentResolver,
                Settings.System.SCREEN_BRIGHTNESS
            )
        } catch (_: Exception) {
            128
        }
        return (system / 255.0).coerceIn(0.01, 1.0)
    }

    private fun currentVolume(): Double {
        val audio = activity.getSystemService(Context.AUDIO_SERVICE)
            as AudioManager
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        if (max <= 0) return 0.0
        return audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max
    }

    private fun setImmersive(enabled: Boolean) {
        val window = activity.window
        if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val attrs = window.attributes
            attrs.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            window.attributes = attrs
        }
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (enabled) {
            controller.hide(WindowInsetsCompat.Type.systemBars())
        } else {
            controller.show(WindowInsetsCompat.Type.systemBars())
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        volumeSink = events
        if (volumeReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                volumeSink?.success(currentVolume())
            }
        }
        volumeReceiver = receiver
        try {
            ContextCompat.registerReceiver(
                activity,
                receiver,
                IntentFilter("android.media.VOLUME_CHANGED_ACTION"),
                ContextCompat.RECEIVER_NOT_EXPORTED
            )
        } catch (_: Exception) {
            volumeReceiver = null
        }
    }

    override fun onCancel(arguments: Any?) {
        volumeReceiver?.let {
            try {
                activity.unregisterReceiver(it)
            } catch (_: Exception) {
            }
        }
        volumeReceiver = null
        volumeSink = null
    }
}
