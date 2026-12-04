package app.orbit.notify

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import app.orbit.MainActivity
import app.orbit.R

/**
 * One channel per feature (R0 DESIGN.md §6). A feature that notifies adds one line here; users can mute
 * each channel in system settings. Channels are created on first use, never at startup.
 */
enum class OrbitChannel(val id: String, val title: Int, val description: Int) {
    CAPTURE("orbit_capture", R.string.notify_capture, R.string.notify_capture_about),
    BUDGETS("orbit_budgets", R.string.notify_budgets, R.string.notify_budgets_about),
    AGENT("orbit_agent", R.string.notify_agent, R.string.notify_agent_about);

    companion object {
        fun of(name: String?): OrbitChannel? = entries.find { it.name == name }
    }
}

/** Whether a channel can post now, in the order a feature's toggle explains it to the user. */
enum class NotifyStatus { ALLOWED, PERMISSION_NEEDED, APP_BLOCKED, CHANNEL_BLOCKED }

/**
 * Posts Orbit's notifications. Works from any Kotlin code with a Context, including services and jobs
 * that run while Orbit is closed (no Flutter engine needed). The Dart side reaches it through the
 * "app.orbit/platform" channel (OrbitPlatform.notifications).
 *
 * Privacy: text must not carry amounts, account numbers or names ("3 payments to review"); post() refuses
 * money-like text. On the lock screen only a public version reading "Orbit" is shown. A tap opens a route
 * inside Orbit, behind the app lock, through MainActivity (same pattern as quick entry).
 */
object OrbitNotifier {
    const val ACTION_OPEN = "app.orbit.notify.OPEN"
    const val EXTRA_ROUTE = "orbit_route"
    const val EXTRA_CHANNEL = "orbit_channel"

    fun status(context: Context, channel: OrbitChannel): NotifyStatus {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return NotifyStatus.PERMISSION_NEEDED
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return NotifyStatus.APP_BLOCKED
        val existing = manager.getNotificationChannel(channel.id)
        if (existing != null && existing.importance == NotificationManager.IMPORTANCE_NONE) return NotifyStatus.CHANNEL_BLOCKED
        return NotifyStatus.ALLOWED
    }

    fun canPost(context: Context, channel: OrbitChannel) = status(context, channel) == NotifyStatus.ALLOWED

    /**
     * Shows (or replaces) the notification [key] on [channel]. Returns false, posting nothing, when the
     * channel cannot post now. Throws IllegalArgumentException for unsafe text or route.
     */
    fun post(context: Context, channel: OrbitChannel, key: String, title: String, text: String, route: String? = null): Boolean {
        require(NotifyText.isSafe(title) && NotifyText.isSafe(text)) { "Notification text must not contain amounts" }
        require(route == null || NotifyText.isRoute(route)) { "Not an Orbit route" }
        require(key.isNotEmpty() && key.length <= 100) { "Bad notification key" }
        if (!canPost(context, channel)) return false
        val manager = context.getSystemService(NotificationManager::class.java)
        ensureChannel(context, manager, channel)
        val public = Notification.Builder(context, channel.id)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(context.getString(R.string.app_name))
            .build()
        val notification = Notification.Builder(context, channel.id)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
            .setContentIntent(openIntent(context, channel, key, route))
            .build()
        manager.notify(tag(channel, key), 0, notification)
        return true
    }

    fun cancel(context: Context, channel: OrbitChannel, key: String) =
        context.getSystemService(NotificationManager::class.java).cancel(tag(channel, key), 0)

    /** System settings for [channel] (created first so the screen exists), or the app's notification page. */
    fun settingsIntent(context: Context, channel: OrbitChannel?): Intent {
        if (channel != null) {
            ensureChannel(context, context.getSystemService(NotificationManager::class.java), channel)
            return Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, channel.id)
        }
        return Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
    }

    private fun tag(channel: OrbitChannel, key: String) = "${channel.id}/$key"

    private fun ensureChannel(context: Context, manager: NotificationManager, channel: OrbitChannel) {
        if (manager.getNotificationChannel(channel.id) != null) return // keep the user's choices
        manager.createNotificationChannel(
            NotificationChannel(channel.id, context.getString(channel.title), NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = context.getString(channel.description)
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            }
        )
    }

    private fun openIntent(context: Context, channel: OrbitChannel, key: String, route: String?): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction(ACTION_OPEN)
            // Extras do not distinguish PendingIntents. Include the full key so hash collisions
            // (e.g. "Aa" and "BB") cannot make one notification open another's route.
            .setData(Uri.Builder().scheme("orbit-notification").authority(context.packageName)
                .appendPath(channel.id).appendPath(key).build())
            .putExtra(EXTRA_CHANNEL, channel.name)
            .apply { if (route != null) putExtra(EXTRA_ROUTE, route) }
            // Never CLEAR_TASK: an unfinished editor must survive the tap (as quick entry).
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(context, tag(channel, key).hashCode(), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }
}

/** Pure checks, shared by post() and the tap handler (mirrored in Dart: orbit_notifications.dart). */
object NotifyText {
    // Currency markers, or digits grouped / with decimals (1,234 / 12.50). Plain counts ("3 payments") are fine.
    private val money = Regex("""(₹|\bRs\.?|\bINR\b|\$|€|£)|\d[\d,]*[.,]\d""", RegexOption.IGNORE_CASE)
    private val route = Regex("""^[a-z0-9_\-]+(/[A-Za-z0-9_\-]+)*(\?[A-Za-z0-9_\-=&]*)?$""")

    fun isSafe(text: String) = text.length <= 200 && !money.containsMatchIn(text)
    fun isRoute(value: String) = value.length <= 200 && route.matches(value)
}
