package io.github.hoiz1668.ownkey

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import kotlin.math.abs

/**
 * Foreground-сервис на время генерации ответа/выполнения скрипта.
 *
 * Сам стриминг идёт в UI-изоляте Flutter, поэтому сервис только держит
 * процесс в foreground-приоритете и показывает постоянное уведомление.
 * Отдельный isolate не нужен (и не гарантируется на zombie-OEM).
 */
class BackgroundRunService : Service() {
    companion object {
        private const val ACTION_START = "io.github.hoiz1668.ownkey.action.START_RUN"
        private const val ACTION_STOP = "io.github.hoiz1668.ownkey.action.STOP_RUN"

        const val CHANNEL_SERVICE = "ownkey_service"
        const val CHANNEL_RESULTS = "ownkey_results"
        const val SERVICE_NOTIFICATION_ID = 4101

        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_CONVERSATION_ID = "conversation_id"
        const val EXTRA_KIND = "kind"
        const val EXTRA_RESULT_ID = "result_id"
        const val EXTRA_BODY = "body"
        const val EXTRA_OPEN_CONVERSATION = "open_conversation_id"

        fun start(
            context: Context,
            title: String,
            text: String,
            conversationId: String?,
            kind: String?,
        ) {
            val intent = Intent(context, BackgroundRunService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_TEXT, text)
                putExtra(EXTRA_CONVERSATION_ID, conversationId)
                putExtra(EXTRA_KIND, kind)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, BackgroundRunService::class.java))
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(SERVICE_NOTIFICATION_ID)
        }

        fun showResult(
            context: Context,
            resultId: Int,
            conversationId: String?,
            title: String,
            body: String,
        ) {
            ensureChannels(context)
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val launch = Intent(context, MainActivity::class.java)
            launch.flags =
                Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (!conversationId.isNullOrBlank()) {
                launch.putExtra(EXTRA_OPEN_CONVERSATION, conversationId)
            }
            val pending = PendingIntent.getActivity(
                context,
                resultId,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val builder = notificationBuilder(context, CHANNEL_RESULTS)
                .setSmallIcon(R.drawable.ic_stat_ownkey)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setContentIntent(pending)
                .setPriority(Notification.PRIORITY_DEFAULT)
                .setCategory(Notification.CATEGORY_STATUS)
            manager.notify(resultId, builder.build())
        }

        fun cancelResult(context: Context, resultId: Int) {
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(resultId)
        }

        fun resultIdFor(conversationId: String?): Int {
            if (conversationId.isNullOrBlank()) return 4200
            return 4200 + (abs(conversationId.hashCode()) % 100000)
        }

        fun ensureChannels(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val serviceChannel = NotificationChannel(
                CHANNEL_SERVICE,
                "Ownkey Chat",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Current generation progress"
                setShowBadge(false)
                enableVibration(false)
                setSound(null, null)
            }
            val resultsChannel = NotificationChannel(
                CHANNEL_RESULTS,
                "Ownkey Chat",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "Response ready and error notifications"
            }
            manager.createNotificationChannel(serviceChannel)
            manager.createNotificationChannel(resultsChannel)
        }

        private fun notificationBuilder(context: Context, channelId: String):
            Notification.Builder {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, channelId)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannels(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Ownkey Chat"
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: ""
        val launch = Intent(this, MainActivity::class.java)
        launch.flags =
            Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        val pending = PendingIntent.getActivity(
            this,
            SERVICE_NOTIFICATION_ID,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = notificationBuilder(this, CHANNEL_SERVICE)
            .setSmallIcon(R.drawable.ic_stat_ownkey)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pending)
            .setPriority(Notification.PRIORITY_LOW)
            .setCategory(Notification.CATEGORY_PROGRESS)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(
                Notification.FOREGROUND_SERVICE_IMMEDIATE,
            )
        }
        val notification = builder.build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                SERVICE_NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(SERVICE_NOTIFICATION_ID, notification)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
