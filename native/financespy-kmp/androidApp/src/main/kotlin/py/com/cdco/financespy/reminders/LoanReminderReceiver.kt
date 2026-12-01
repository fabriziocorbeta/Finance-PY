package py.com.cdco.financespy.reminders

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class LoanReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val pendingResult = goAsync()
        Thread {
            try {
                LoanReminderNotifier.checkAndNotify(context.applicationContext)
            } finally {
                pendingResult.finish()
            }
        }.start()
    }
}
