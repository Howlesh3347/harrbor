package com.harrbor.harrbor_app

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    /** Logo to switch the launcher icon to once the app is out of sight. */
    private var pendingLogo: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestFullRefreshRate()
        val app = applicationContext
        thread {
            try {
                ShareShortcuts.offer(app)
            } catch (e: Exception) {
                // Harrbor stays in the list below.
                Log.w("HarrborShare", "No place in the top row", e)
            }
        }
    }

    /**
     * Many phones run apps at 60 Hz unless they ask for more. Picks the fastest
     * mode at the resolution already in use.
     */
    private fun requestFullRefreshRate() {
        val screen =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            } ?: return
        val now = screen.mode
        val best = screen.supportedModes
            .filter {
                it.physicalWidth == now.physicalWidth &&
                    it.physicalHeight == now.physicalHeight
            }
            .maxByOrNull { it.refreshRate } ?: return
        window.attributes = window.attributes.apply {
            preferredDisplayModeId = best.modeId
        }
    }

    private var notices: MethodChannel? = null

    /** App whose message was tapped, until Harrbor asks for it. */
    private var openedApp: String? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        takeApp(intent)?.let { notices?.invokeMethod("opened", it) }
    }

    private fun takeApp(intent: Intent?): String? {
        val app = intent?.getStringExtra(NoticeJob.EXTRA_APP)
        // Once only: Android hands the same intent back after a rotation.
        intent?.removeExtra(NoticeJob.EXTRA_APP)
        return app
    }

    private fun watchNotices() {
        NoticeJob.schedule(applicationContext)
        thread {
            // How to share, for the next time you press Harrbor in the share menu.
            try {
                HarrborServer.of(applicationContext)?.let { Outbox.refresh(applicationContext, it) }
            } catch (_: Exception) {
                // NoticeJob asks again.
            }
            if (Outbox.waiting(applicationContext).isNotEmpty()) SendJob.start(applicationContext)
        }
        val permission = "android.permission.POST_NOTIFICATIONS"
        val asked = getSharedPreferences("notices", MODE_PRIVATE)
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED &&
            !asked.getBoolean("asked", false)
        ) {
            asked.edit().putBoolean("asked", true).apply()
            requestPermissions(arrayOf(permission), 1)
        }
    }

    override fun onStop() {
        super.onStop()
        pendingLogo?.let { applyLauncherIcon(it) }
        pendingLogo = null
    }

    private fun alias(logo: String) =
        ComponentName(packageName, "com.harrbor.harrbor_app.Logo_$logo")

    private fun isOn(logo: String): Boolean =
        when (packageManager.getComponentEnabledSetting(alias(logo))) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> logo == DEFAULT_LOGO
            else -> false
        }

    /** Turns the new icon on before the old one off, so one is always there. */
    private fun applyLauncherIcon(logo: String) {
        if (logo !in LOGOS || isOn(logo)) return
        packageManager.setComponentEnabledSetting(
            alias(logo),
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
        for (other in LOGOS) {
            if (other != logo && isOn(other)) {
                packageManager.setComponentEnabledSetting(
                    alias(other),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
    }

    companion object {
        private const val DEFAULT_LOGO = "night"
        private val LOGOS = listOf(
            "umbrella",
            "anchor",
            "night",
            "lighthouse",
            "beacon",
            "compass",
            "wave",
            "sail",
            "monogram",
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        openedApp = takeApp(intent)
        SendOut.listen(this, flutterEngine.dartExecutor.binaryMessenger)
        ScreenHold.listen(this, flutterEngine.dartExecutor.binaryMessenger)
        notices = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.harrbor.harrbor_app/notices",
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "watch" -> {
                        watchNotices()
                        result.success(null)
                    }

                    "takeOpened" -> {
                        result.success(openedApp)
                        openedApp = null
                    }

                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.harrbor.harrbor_app/updater",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getUpdateDir" -> {
                    val dir = File(cacheDir, "updates")
                    if (!dir.exists()) {
                        dir.mkdirs()
                    }
                    result.success(dir.absolutePath)
                }

                "keepBackAwayFrom" -> {
                    // Swiping in from the edge means Back, except on the tab.
                    val at = call.argument<List<Int>>("place")
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        window.decorView.systemGestureExclusionRects =
                            if (at == null) emptyList()
                            else listOf(Rect(at[0], at[1], at[2], at[3]))
                    }
                    result.success(null)
                }

                "setLauncherIcon" -> {
                    // Changing it now could close the app on some phones.
                    pendingLogo = call.argument<String>("logo")
                    result.success(null)
                }

                "getPrivateDir" -> {
                    if (!filesDir.exists()) {
                        filesDir.mkdirs()
                    }
                    result.success(filesDir.absolutePath)
                }

                "installApk" -> {
                    val apkPath = call.argument<String>("path")
                    if (apkPath.isNullOrBlank()) {
                        result.error("invalid_arg", "Missing APK path", null)
                        return@setMethodCallHandler
                    }
                    val apkFile = File(apkPath)
                    if (!apkFile.exists()) {
                        result.error("missing_file", "APK file not found", null)
                        return@setMethodCallHandler
                    }
                    if (
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        val settingsIntent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName"),
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(settingsIntent)
                        result.success("permission_required")
                        return@setMethodCallHandler
                    }
                    val uri = FileProvider.getUriForFile(
                        this,
                        "$packageName.fileprovider",
                        apkFile,
                    )
                    val installIntent = Intent(Intent.ACTION_VIEW)
                        .setDataAndType(uri, "application/vnd.android.package-archive")
                        .addFlags(
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_ACTIVITY_NEW_TASK,
                        )
                    startActivity(installIntent)
                    result.success("launched")
                }

                "launchApp" -> {
                    val pkg = call.argument<String>("package")?.trim()
                    if (pkg.isNullOrEmpty()) {
                        result.error("invalid_arg", "Missing package name", null)
                        return@setMethodCallHandler
                    }
                    val launchIntent = packageManager.getLaunchIntentForPackage(pkg)
                    if (launchIntent == null) {
                        result.success("not_installed")
                    } else {
                        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(launchIntent)
                        result.success("launched")
                    }
                }

                "openWeb" -> {
                    val uri = Uri.parse(call.argument<String>("url") ?: "")
                    if (uri.scheme != "https") {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        startActivity(
                            Intent(Intent.ACTION_VIEW, uri)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(true)
                    } catch (e: android.content.ActivityNotFoundException) {
                        result.success(false)
                    }
                }

                "canLaunchApp" -> {
                    val pkg = call.argument<String>("package")?.trim()
                    if (pkg.isNullOrEmpty()) {
                        result.success(false)
                    } else {
                        result.success(packageManager.getLaunchIntentForPackage(pkg) != null)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }
}
