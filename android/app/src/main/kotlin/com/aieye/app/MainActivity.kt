package com.aieye.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val methodChannelName = "com.aieye/live_guard"
    private val eventChannelName = "com.aieye/live_guard_events"
    private val projectionRequestCode = 4021
    private val notificationRequestCode = 4022

    private var pendingApiKey: String = ""
    private var pendingResult: MethodChannel.Result? = null
    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        LiveGuardService.statusListener = { map ->
            mainHandler.post { eventSink?.success(map) }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        pendingApiKey = call.argument<String>("apiKey") ?: ""
                        pendingResult = result
                        requestPermissionsAndCapture()
                    }
                    "stop" -> {
                        val stopIntent = Intent(this, LiveGuardService::class.java).apply {
                            action = LiveGuardService.ACTION_STOP
                        }
                        startService(stopIntent)
                        result.success(true)
                    }
                    "getStatus" -> {
                        result.success(LiveGuardService.currentStatusMap())
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    events?.success(LiveGuardService.currentStatusMap())
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
    }

    private fun requestPermissionsAndCapture() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                notificationRequestCode,
            )
            return
        }
        launchScreenCapturePrompt()
    }

    private fun launchScreenCapturePrompt() {
        val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        @Suppress("DEPRECATION")
        startActivityForResult(mpm.createScreenCaptureIntent(), projectionRequestCode)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notificationRequestCode) {
            launchScreenCapturePrompt()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == projectionRequestCode) {
            if (resultCode == Activity.RESULT_OK && data != null) {
                val intent = Intent(this, LiveGuardService::class.java).apply {
                    putExtra(LiveGuardService.EXTRA_RESULT_CODE, resultCode)
                    putExtra(LiveGuardService.EXTRA_RESULT_DATA, data)
                    putExtra(LiveGuardService.EXTRA_API_KEY, pendingApiKey)
                }
                ContextCompat.startForegroundService(this, intent)
                pendingResult?.success(true)
            } else {
                pendingResult?.success(false)
            }
            pendingResult = null
        }
    }

    override fun onDestroy() {
        LiveGuardService.statusListener = null
        super.onDestroy()
    }
}
