package com.aieye.app

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Base64
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.abs

class LiveGuardService : Service() {
    private val running = AtomicBoolean(false)
    private val executor = Executors.newSingleThreadExecutor()
    private val alertId = AtomicInteger(2001)

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var apiKey: String = ""

    override fun onCreate() {
        super.onCreate()
        ensureChannels()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelfCleanly("Off — Live Guard stopped")
            return START_NOT_STICKY
        }

        val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
            ?: Activity.RESULT_CANCELED
        val resultData = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent?.getParcelableExtra(EXTRA_RESULT_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra(EXTRA_RESULT_DATA)
        }
        apiKey = intent?.getStringExtra(EXTRA_API_KEY).orEmpty()

        if (resultCode != Activity.RESULT_OK || resultData == null || apiKey.isBlank()) {
            stopSelfCleanly("Off — missing permission or API key")
            return START_NOT_STICKY
        }

        val notif = buildForegroundNotification("Watching screen — scans when scrolling stops")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(SERVICE_NOTIFICATION_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(SERVICE_NOTIFICATION_ID, notif)
        }

        startProjection(resultCode, resultData)
        return START_NOT_STICKY
    }

    private fun startProjection(resultCode: Int, resultData: Intent) {
        releaseProjection()
        val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val projection = runCatching { mpm.getMediaProjection(resultCode, resultData) }.getOrNull()
        if (projection == null) {
            stopSelfCleanly("Off — could not start screen capture")
            return
        }

        mediaProjection = projection
        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                stopSelfCleanly("Off — screen sharing ended")
            }
        }, Handler(Looper.getMainLooper()))

        val metrics = resources.displayMetrics
        val srcW = metrics.widthPixels.coerceAtLeast(360)
        val srcH = metrics.heightPixels.coerceAtLeast(640)
        val capW = 540.coerceAtMost(srcW)
        val capH = (srcH.toFloat() * capW / srcW).toInt().coerceAtLeast(320)

        val reader = ImageReader.newInstance(capW, capH, PixelFormat.RGBA_8888, 2)
        imageReader = reader
        virtualDisplay = projection.createVirtualDisplay(
            "AI_EYE_LiveGuard",
            capW,
            capH,
            metrics.densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            reader.surface,
            null,
            null,
        )

        running.set(true)
        publishStatus(true, "Active — waiting for screen to stop scrolling", lastScore, lastVerdict)

        executor.execute { monitorLoop() }
    }

    private fun monitorLoop() {
        var prevFp: IntArray? = null
        var lastScanFp: IntArray? = null
        var lastChangeMs = System.currentTimeMillis()
        var lastScanMs = 0L

        while (running.get()) {
            try {
                Thread.sleep(500L)
            } catch (_: InterruptedException) {
                break
            }
            if (!running.get()) break

            val bmp = grabBitmap() ?: continue
            val fp = fingerprint(bmp)
            val now = System.currentTimeMillis()
            val prev = prevFp
            prevFp = fp

            if (prev == null) {
                bmp.recycle()
                lastChangeMs = now
                continue
            }

            if (meanAbsDiff(prev, fp) > 7.5) {
                bmp.recycle()
                lastChangeMs = now
                publishStatus(true, "Scrolling detected — waiting to stop…", lastScore, lastVerdict)
                continue
            }

            val settled = now - lastChangeMs
            val diffFromLast = lastScanFp?.let { meanAbsDiff(it, fp) } ?: Double.MAX_VALUE
            if (settled < 1600L || diffFromLast < 9.0 || (now - lastScanMs) < 4500L) {
                bmp.recycle()
                continue
            }

            lastScanFp = fp
            lastScanMs = now
            publishStatus(true, "Screen stopped — scanning with AI EYE…", lastScore, lastVerdict)
            updateForegroundNotification("Scanning settled screen…")

            val jpeg = bitmapToJpeg(bmp)
            bmp.recycle()

            val res = callGeminiImage(jpeg)
            if (res != null) {
                val aiScore = res.first
                val humanScore = (100 - aiScore).coerceIn(0, 100)
                val verdict = res.second
                val summary = res.third
                val msg = "Last: $aiScore% AI • $humanScore% Human ($verdict)"
                publishStatus(true, msg, aiScore, verdict)
                updateForegroundNotification(msg)
                if (aiScore >= 50 || verdict.contains("AI")) {
                    postAlertNotification("$aiScore% AI • $humanScore% Human — $verdict", summary)
                }
            } else {
                publishStatus(true, "Watching screen (last scan skipped)", lastScore, lastVerdict)
            }
        }
    }

    private fun callGeminiImage(jpegBytes: ByteArray): Triple<Int, String, String>? = runCatching {
        val b64 = Base64.encodeToString(jpegBytes, Base64.NO_WRAP)
        val payload = JSONObject().apply {
            put("contents", JSONArray().put(JSONObject().put("parts", JSONArray()
                .put(JSONObject().put("inlineData", JSONObject()
                    .put("mimeType", "image/jpeg")
                    .put("data", b64)))
                .put(JSONObject().put("text", "Inspect this mobile screen capture for AI-generated photo/art/video artifacts. Return ONLY JSON: {\"aiScore\":0..100,\"verdict\":\"Likely Human\"|\"Mixed / AI-Edited\"|\"Likely AI-Generated\"|\"Inconclusive\",\"summary\":\"1 short sentence\"}")))))
            put("generationConfig", JSONObject().put("responseMimeType", "application/json"))
        }

        val url = URL("https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=$apiKey")
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            setRequestProperty("Content-Type", "application/json")
            connectTimeout = 15000
            readTimeout = 25000
            doOutput = true
        }
        conn.outputStream.use { it.write(payload.toString().toByteArray(Charsets.UTF_8)) }
        val responseText = conn.inputStream.bufferedReader().use { it.readText() }
        val root = JSONObject(responseText)
        val text = root.getJSONArray("candidates").getJSONObject(0)
            .getJSONObject("content").getJSONArray("parts").getJSONObject(0).getString("text")
        val parsed = JSONObject(text)
        Triple(
            parsed.optInt("aiScore", 50).coerceIn(0, 100),
            parsed.optString("verdict", "Inconclusive"),
            parsed.optString("summary", "Screen scan finished."),
        )
    }.getOrNull()

    private fun grabBitmap(): Bitmap? {
        val reader = imageReader ?: return null
        val image = runCatching { reader.acquireLatestImage() }.getOrNull() ?: return null
        return try {
            val plane = image.planes[0]
            val rowPadding = plane.rowStride - plane.pixelStride * image.width
            val padded = Bitmap.createBitmap(
                image.width + rowPadding / plane.pixelStride,
                image.height,
                Bitmap.Config.ARGB_8888,
            )
            padded.copyPixelsFromBuffer(plane.buffer)
            val cropped = Bitmap.createBitmap(padded, 0, 0, image.width, image.height)
            if (cropped !== padded) padded.recycle()
            cropped
        } catch (_: Exception) {
            null
        } finally {
            image.close()
        }
    }

    private fun fingerprint(bmp: Bitmap): IntArray {
        val s = Bitmap.createScaledBitmap(bmp, 32, 18, true)
        val px = IntArray(32 * 18)
        s.getPixels(px, 0, 32, 0, 0, 32, 18)
        if (s !== bmp) s.recycle()
        return IntArray(px.size) { i ->
            val c = px[i]
            (((c shr 16) and 0xFF) * 30 + ((c shr 8) and 0xFF) * 59 + (c and 0xFF) * 11) / 100
        }
    }

    private fun meanAbsDiff(a: IntArray, b: IntArray): Double {
        var sum = 0L
        for (i in a.indices) sum += abs(a[i] - b[i])
        return sum.toDouble() / a.size.toDouble()
    }

    private fun bitmapToJpeg(bmp: Bitmap): ByteArray {
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, 78, out)
        return out.toByteArray()
    }

    private fun ensureChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(
            NotificationChannel(SERVICE_CHANNEL, "AI EYE Live Guard", NotificationManager.IMPORTANCE_LOW).apply {
                setSound(null, null)
                enableVibration(false)
            }
        )
        nm.createNotificationChannel(
            NotificationChannel(ALERT_CHANNEL, "AI EYE Alerts", NotificationManager.IMPORTANCE_HIGH).apply {
                enableVibration(true)
            }
        )
    }

    private fun buildForegroundNotification(text: String): Notification {
        val stopIntent = Intent(this, LiveGuardService::class.java).apply { action = ACTION_STOP }
        val stopPending = PendingIntent.getService(
            this, 102, stopIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, SERVICE_CHANNEL)
            .setSmallIcon(android.R.drawable.ic_menu_view)
            .setContentTitle("AI EYE Live Guard is ON")
            .setContentText(text)
            .setOngoing(true)
            .setSilent(true)
            .addAction(0, "Stop", stopPending)
            .build()
    }

    private fun updateForegroundNotification(text: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(SERVICE_NOTIFICATION_ID, buildForegroundNotification(text))
    }

    private fun postAlertNotification(title: String, body: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notif = NotificationCompat.Builder(this, ALERT_CHANNEL)
            .setSmallIcon(android.R.drawable.ic_dialog_alert)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .build()
        nm.notify(alertId.incrementAndGet(), notif)
    }

    private fun stopSelfCleanly(message: String) {
        running.set(false)
        releaseProjection()
        publishStatus(false, message, lastScore, lastVerdict)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun releaseProjection() {
        runCatching { virtualDisplay?.release() }
        virtualDisplay = null
        runCatching { imageReader?.close() }
        imageReader = null
        runCatching { mediaProjection?.stop() }
        mediaProjection = null
    }

    override fun onDestroy() {
        running.set(false)
        executor.shutdownNow()
        releaseProjection()
        publishStatus(false, "Off — tap Start to scan when scrolling stops", lastScore, lastVerdict)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        const val ACTION_STOP = "com.aieye.app.ACTION_STOP"
        const val EXTRA_RESULT_CODE = "extra_result_code"
        const val EXTRA_RESULT_DATA = "extra_result_data"
        const val EXTRA_API_KEY = "extra_api_key"
        private const val SERVICE_CHANNEL = "ai_eye_guard_service"
        private const val ALERT_CHANNEL = "ai_eye_guard_alerts"
        private const val SERVICE_NOTIFICATION_ID = 7701

        @Volatile var isRunning: Boolean = false
        @Volatile var statusText: String = "Off — tap Start to scan when scrolling stops"
        @Volatile var lastScore: Int? = null
        @Volatile var lastVerdict: String? = null
        @Volatile var statusListener: ((Map<String, Any?>) -> Unit)? = null

        fun currentStatusMap(): Map<String, Any?> = mapOf(
            "isRunning" to isRunning,
            "statusText" to statusText,
            "lastScore" to lastScore,
            "lastVerdict" to lastVerdict,
        )

        private fun publishStatus(running: Boolean, text: String, score: Int?, verdict: String?) {
            isRunning = running
            statusText = text
            lastScore = score
            lastVerdict = verdict
            statusListener?.invoke(currentStatusMap())
        }
    }
}
