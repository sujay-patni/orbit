package app.orbit.capture

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import app.orbit.dataset.OrbitDataset
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.concurrent.Executors

/**
 * Method channel `app.orbit/capture` (F1, PLAN 8.2; Dart side: lib/platform/capture_bridge.dart).
 * Registered with one line in MainActivity.configureFlutterEngine (R1's file).
 */
object CaptureChannel {
    private const val NAME = "app.orbit/capture"
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    @Volatile private var channel: MethodChannel? = null
    @Volatile private var activity: WeakReference<Activity>? = null
    private const val SMS_REQUEST = 4711

    /** Tells an open Orbit that a message landed; a closed Orbit drains on its next start. */
    fun notifyArrived() {
        main.post { channel?.invokeMethod("captureArrived", null) }
    }

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        activity = (context as? Activity)?.let { WeakReference(it) }
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, NAME)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            if (OrbitDataset.externalUnavailable(app)) {
                result.error("sample", "Not available with sample data", null)
                return@setMethodCallHandler
            }
            fun background(work: () -> Any?) = worker.execute {
                try {
                    OrbitDataset.withRealDataset(app) {
                        val value = work()
                        main.post { result.success(value) }
                        true
                    } ?: main.post { result.error("sample", "Not available with sample data", null) }
                } catch (e: Exception) {
                    main.post { result.error("capture", e.javaClass.simpleName, null) }
                }
            }
            when (call.method) {
                "status" -> background {
                    mapOf(
                        "listenerAccess" to listenerAccess(app),
                        "smsPermission" to smsGranted(app),
                        "lastReceivedAt" to CapturePrefs.lastReceivedAt(app),
                        "waiting" to CaptureQueue.get(app).waiting(),
                        "dropped" to CapturePrefs.dropped(app),
                    )
                }
                "openAccessSettings" -> {
                    app.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success(null)
                }
                "setSources" -> {
                    val packages = (call.arguments as? List<*>)?.filterIsInstance<String>()?.toSet() ?: emptySet()
                    CapturePrefs.setSources(app, packages)
                    setListenerEnabled(app, packages.isNotEmpty())
                    result.success(null)
                }
                "installedSources" -> background {
                    (call.arguments as? List<*>)?.filterIsInstance<String>()?.filter { installed(app, it) } ?: emptyList<String>()
                }
                "launchableApps" -> background {
                    val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                    app.packageManager.queryIntentActivities(launcher, 0)
                        .distinctBy { it.activityInfo.packageName }
                        .filter { it.activityInfo.packageName != app.packageName }
                        .map { info ->
                            mapOf(
                                "package" to info.activityInfo.packageName,
                                "label" to info.loadLabel(app.packageManager).toString(),
                            )
                        }
                }
                "drain" -> background {
                    if (CapturePrefs.modulePaused(app)) emptyList<Map<String, Any?>>()
                    else CaptureQueue.get(app).drain((call.arguments as? Int) ?: 200)
                }
                "ack" -> background {
                    CaptureQueue.get(app).ack((call.arguments as? List<*>)?.mapNotNull { (it as? Number)?.toLong() } ?: emptyList())
                    null
                }
                "clearQueue" -> background { CaptureQueue.get(app).clear(); null }
                // Phase B (SMS, off by default). The permission answer arrives in MainActivity; Dart re-reads
                // `status` when Orbit resumes, so no result callback is needed here.
                "requestSms" -> {
                    val a = activity?.get()
                    if (!smsGranted(app) && a != null) {
                        a.requestPermissions(arrayOf(Manifest.permission.RECEIVE_SMS, Manifest.permission.READ_SMS), SMS_REQUEST)
                    }
                    result.success(null)
                }
                "setSmsSenders" -> {
                    val codes = (call.arguments as? List<*>)?.filterIsInstance<String>()?.toSet() ?: emptySet()
                    CapturePrefs.setSmsSenders(app, codes)
                    // Fails only if the manifest lacks the receiver (R1 adds it at merge); the prefs still gate it.
                    val ok = runCatching { setComponent(app, CaptureSmsReceiver::class.java, codes.isNotEmpty()) }.isSuccess
                    if (ok) result.success(null) else result.error("capture", "receiver", null)
                }
                "scanSms", "scanSmsAll" -> {
                    if (!smsGranted(app)) {
                        result.error("capture", "permission", null)
                    } else {
                        val args = call.arguments as? Map<*, *>
                        val from = (args?.get("from") as? Number)?.toLong() ?: 0L
                        val to = (args?.get("to") as? Number)?.toLong() ?: 0L
                        val senders = (args?.get("senders") as? List<*>)?.filterIsInstance<String>()?.toSet() ?: emptySet()
                        background {
                            val scanAll = call.method == "scanSmsAll"
                            val oldest = to - 90L * 24 * 60 * 60 * 1000
                            CaptureSmsScan.scan(app, if (scanAll) maxOf(from, oldest) else from, to, if (scanAll) null else senders)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** The listener component stays disabled until the person turns capture on with at least one source. */
    private fun setListenerEnabled(context: Context, on: Boolean) = setComponent(context, CaptureNotificationListener::class.java, on)

    private fun setComponent(context: Context, cls: Class<*>, on: Boolean) {
        context.packageManager.setComponentEnabledSetting(
            ComponentName(context, cls),
            if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP,
        )
    }

    private fun smsGranted(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED &&
            context.checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

    private fun listenerAccess(context: Context): Boolean {
        val enabled = Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners") ?: return false
        val mine = ComponentName(context, CaptureNotificationListener::class.java)
        return enabled.split(':').mapNotNull { ComponentName.unflattenFromString(it) }.any { it == mine }
    }

    private fun installed(context: Context, pkg: String): Boolean = try {
        context.packageManager.getPackageInfo(pkg, 0); true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }
}
