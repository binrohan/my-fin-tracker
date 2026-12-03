package com.myfin.my_fin_tracker

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FragmentActivity so the fingerprint prompt (local_auth) can be shown.
class MainActivity : FlutterFragmentActivity() {
    private var pendingPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // In-app update: open the installer for a downloaded, checked APK.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "myfin/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("path", "No file", null)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        // First time: Android asks to allow installs from this app.
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName"),
                            ),
                        )
                        result.success("allow")
                    } else {
                        val uri = FileProvider.getUriForFile(this, "$packageName.updates", File(path))
                        startActivity(
                            Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            },
                        )
                        result.success("opened")
                    }
                }
                else -> result.notImplemented()
            }
        }
        // Bank and bKash messages for SMS suggestions. Read only, on request.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "myfin/sms").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(granted())
                "requestPermission" -> {
                    if (granted()) {
                        result.success(true)
                    } else {
                        pendingPermission?.success(false)
                        pendingPermission = result
                        requestPermissions(arrayOf(Manifest.permission.READ_SMS), SMS_REQUEST)
                    }
                }
                "inbox" -> {
                    if (!granted()) {
                        result.success(emptyList<Map<String, Any>>())
                    } else {
                        val since = (call.argument<Number>("since") ?: 0).toLong()
                        result.success(readInbox(since))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun granted() = checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

    private fun readInbox(since: Long): List<Map<String, Any>> {
        val messages = mutableListOf<Map<String, Any>>()
        contentResolver.query(
            Uri.parse("content://sms/inbox"),
            arrayOf("address", "body", "date"),
            "date >= ?",
            arrayOf(since.toString()),
            "date DESC",
        )?.use { cursor ->
            while (cursor.moveToNext() && messages.size < 1000) {
                messages.add(
                    mapOf(
                        "sender" to (cursor.getString(0) ?: ""),
                        "body" to (cursor.getString(1) ?: ""),
                        "date" to cursor.getLong(2),
                    ),
                )
            }
        }
        return messages
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SMS_REQUEST) {
            pendingPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingPermission = null
        }
    }

    companion object {
        private const val SMS_REQUEST = 4127
    }
}
