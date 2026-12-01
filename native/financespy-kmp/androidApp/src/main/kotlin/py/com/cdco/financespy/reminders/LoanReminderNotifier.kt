package py.com.cdco.financespy.reminders

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import py.com.cdco.financespy.MainActivity
import py.com.cdco.financespy.R
import py.com.cdco.financespy.auth.AndroidTokenStorage
import py.com.cdco.financespy.wallet.WebhookClient
import java.net.HttpURLConnection
import java.net.URL
import java.util.Calendar

object LoanReminderNotifier {
    private const val TAG = "LoanReminderNotifier"
    private const val CHANNEL_ID = "loan_payment_reminders"
    private const val PREFS_NAME = "loan_reminder_notifier_prefs"
    private const val KEY_SHOWN_TAGS = "shown_tags"
    private const val ALARM_REQUEST_CODE = 9042

    fun scheduleDaily(context: Context) {
        val appContext = context.applicationContext
        val alarmManager = appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(appContext, LoanReminderReceiver::class.java)
        val pendingIntent = PendingIntent.getBroadcast(
            appContext,
            ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val calendar = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 9)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            if (timeInMillis <= System.currentTimeMillis()) {
                add(Calendar.DAY_OF_YEAR, 1)
            }
        }

        alarmManager.setInexactRepeating(
            AlarmManager.RTC_WAKEUP,
            calendar.timeInMillis,
            AlarmManager.INTERVAL_DAY,
            pendingIntent
        )
    }

    fun checkAndNotifyAsync(context: Context) {
        val appContext = context.applicationContext
        CoroutineScope(Dispatchers.IO).launch {
            checkAndNotify(appContext)
        }
    }

    fun checkAndNotify(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        val tokenStorage = AndroidTokenStorage(context)
        val token = runBlocking { tokenStorage.accessToken() } ?: return
        val body = httpGet("${WebhookClient.BASE_URL}/api/v1/loans/reminders", token) ?: return

        val json = runCatching { JSONObject(body) }.getOrNull() ?: return
        val reminders = json.optJSONArray("reminders") ?: return
        if (reminders.length() == 0) return

        ensureChannel(context)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val shownTags = prefs.getStringSet(KEY_SHOWN_TAGS, emptySet())?.toMutableSet() ?: mutableSetOf()
        var updated = false

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

        for (i in 0 until reminders.length()) {
            val item = reminders.optJSONObject(i) ?: continue
            val tag = item.optString("tag").ifBlank { continue }
            if (shownTags.contains(tag)) continue

            val title = item.optString("title", "Recordatorio de pago")
            val message = item.optString("body", "")
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val contentPendingIntent = PendingIntent.getActivity(
                context,
                tag.hashCode(),
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(message)
                .setStyle(Notification.BigTextStyle().bigText(message))
                .setContentIntent(contentPendingIntent)
                .setAutoCancel(true)
                .build()

            nm.notify(tag.hashCode(), notification)
            shownTags.add(tag)
            updated = true
        }

        if (updated) {
            // Keep at most last 50 tags to avoid unbounded growth
            val trimmed = shownTags.toList().takeLast(50).toSet()
            prefs.edit().putStringSet(KEY_SHOWN_TAGS, trimmed).apply()
        }
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return

        val channel = NotificationChannel(
            CHANNEL_ID,
            "Recordatorios de préstamos",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "Notificaciones de vencimiento de cuotas de préstamos"
        }
        nm.createNotificationChannel(channel)
    }

    private fun httpGet(urlString: String, accessToken: String): String? {
        return try {
            val conn = (URL(urlString).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 5000
                readTimeout = 8000
                setRequestProperty("Authorization", "Bearer $accessToken")
                setRequestProperty("Accept", "application/json")
            }
            if (conn.responseCode in 200..299) {
                conn.inputStream.bufferedReader().use { it.readText() }
            } else {
                null
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed fetching loan reminders: ${e.message}")
            null
        }
    }
}
