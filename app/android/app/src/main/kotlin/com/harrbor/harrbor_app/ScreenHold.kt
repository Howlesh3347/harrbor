package com.harrbor.harrbor_app

import android.app.Activity
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Keeps the screen on or bright while Harrbor shows something. Ends with Harrbor's window. */
object ScreenHold {
    fun listen(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.harrbor.harrbor_app/screen").setMethodCallHandler { call, result ->
            val window = activity.window
            when (call.method) {
                "keep" -> {
                    if (call.argument<Boolean>("awake") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    // -1 leaves it to the phone.
                    val level = (call.argument<Double>("brightness") ?: -1.0).toFloat()
                    window.attributes = window.attributes.apply { screenBrightness = level }
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }
    }
}
