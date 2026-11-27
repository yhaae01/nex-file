package com.example.nex_file

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * Keeps the Flutter process alive for queued file operations and mirrors
 * progress into an ongoing notification. File I/O stays in Dart; this service
 * only owns the foreground lifecycle and notification.
 */
class OperationForegroundService : Service() {
    companion object {
        @Volatile
        var instance: OperationForegroundService? = null

        const val ACTION_START = "com.superfileexplorer.foreground.START"

        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_PROGRESS = "progress"

        private const val CHANNEL_ID = "file_operations"
        private const val NOTIFICATION_ID = 4310
    }

    private var started = false
    private var title = "File operation"
    private var text = "Preparing..."
    private var progress = -1

    private val notificationManager by lazy {
        getSystemService(NOTIFICATION_SERVICE) as NotificationManager
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                title = intent.getStringExtra(EXTRA_TITLE) ?: title
                text = intent.getStringExtra(EXTRA_TEXT) ?: text
                progress = intent.getIntExtra(EXTRA_PROGRESS, -1)
                started = true
                startForeground(NOTIFICATION_ID, buildNotification())
            }

            else -> stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        started = false
        if (instance === this) instance = null
        super.onDestroy()
    }

    /** Called directly from MainActivity so updates also work while the app is
     *  in the background (no background-service start restriction). */
    fun updateFromDart(newTitle: String, newText: String, newProgress: Int) {
        if (!started) return
        title = newTitle
        text = newText
        progress = newProgress
        notificationManager.notify(NOTIFICATION_ID, buildNotification())
    }

    fun stopFromDart() {
        if (started) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            started = false
        }
        stopSelf()
    }

    private fun buildNotification(): Notification {
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(openApp)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setProgress(100, progress.coerceIn(0, 100), progress < 0)
            .build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "File operations",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Progress for copy, move, compress, and extract jobs"
            setShowBadge(false)
        }
        notificationManager.createNotificationChannel(channel)
    }
}
