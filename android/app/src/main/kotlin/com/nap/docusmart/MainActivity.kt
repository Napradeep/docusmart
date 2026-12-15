package com.nap.docusmart

import android.os.Build
import android.os.StatFs
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Used by lib/core/security/secure_window.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "docusmart/security")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // FLAG_SECURE blocks screenshots, screen recording and the
                    // preview in the recent-apps screen while the vault is open.
                    "setProtected" -> {
                        val on = call.argument<Boolean>("enabled") == true
                        if (on) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(true)
                    }
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    else -> result.notImplemented()
                }
            }
        // Used by lib/core/services/disk_space.dart before backup and restore.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "docusmart/disk")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "freeBytes" -> result.success(StatFs(filesDir.path).availableBytes)
                    // Used by the storage details screen.
                    "totalBytes" -> result.success(StatFs(filesDir.path).totalBytes)
                    else -> result.notImplemented()
                }
            }
    }
}
