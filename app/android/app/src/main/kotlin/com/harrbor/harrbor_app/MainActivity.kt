package com.harrbor.harrbor_app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
