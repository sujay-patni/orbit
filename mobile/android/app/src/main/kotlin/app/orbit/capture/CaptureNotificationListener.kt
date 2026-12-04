package app.orbit.capture

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import app.orbit.dataset.OrbitDataset

/**
 * Stores notifications from the apps the person ticked in Capture → Choose sources (F1, PLAN 8.2).
 * Anything else is dropped without being stored. Runs with Orbit's screen closed; never parses or saves.
 */
class CaptureNotificationListener : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        val n = sbn ?: return
        OrbitDataset.withRealDataset(this) {
            if (!CapturePrefs.modulePaused(this)) storeNotification(n)
        }
    }

    private fun storeNotification(n: StatusBarNotification) {
        if (n.packageName !in CapturePrefs.sources(this)) return
        val notification = n.notification ?: return
        val flags = notification.flags
        if (flags and Notification.FLAG_ONGOING_EVENT != 0 || flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()
        val body = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: extras.getCharSequence(Notification.EXTRA_TEXT))
            ?.toString()?.takeIf { it.isNotBlank() } ?: return
        val now = System.currentTimeMillis()
        val stored = runCatching {
            CaptureQueue.get(this).add("notification", n.packageName, null, title, body, n.postTime.takeIf { it > 0 } ?: now, n.key)
        }.getOrDefault(false)
        if (stored) {
            CapturePrefs.setLastReceivedAt(this, now)
            CaptureChannel.notifyArrived()
        }
    }
}
