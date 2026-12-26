package com.ertugrul.lg_kumanda

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.pm.PackageManager
import android.content.Intent
import android.os.Build

class MainActivity : FlutterActivity() {
    private var permissionResult: MethodChannel.Result? = null
    private val permission = "android.permission.ACCESS_LOCAL_NETWORK"
    private var tvScreen: TVScreen? = null
    private var mediaLibrary: MediaLibrary? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        tvScreen?.dispose()
        tvScreen = TVScreen(this, flutterEngine.dartExecutor.binaryMessenger)
        mediaLibrary?.dispose()
        mediaLibrary = MediaLibrary(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lgkumanda/network")
            .setMethodCallHandler { call, result ->
                if (call.method != "requestLocalNetwork") {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT < 37 || checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
                    result.success(true)
                } else if (permissionResult != null) {
                    result.error("pending", "İzin isteği zaten açık.", null)
                } else {
                    permissionResult = result
                    requestPermissions(arrayOf(permission), 7430)
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        tvScreen?.dispose()
        tvScreen = null
        mediaLibrary?.dispose()
        mediaLibrary = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (mediaLibrary?.onPermissions(requestCode) == true) return
        if (requestCode == 7430) {
            permissionResult?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
        }
    }

    @Deprecated("Flutter activities still receive picker results here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (mediaLibrary?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }
}
