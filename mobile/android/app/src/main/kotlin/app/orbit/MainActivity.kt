package app.orbit

import android.app.Activity
import androidx.activity.result.contract.ActivityResultContracts
import android.provider.OpenableColumns
import android.provider.Settings
import app.orbit.capture.CaptureChannel
import app.orbit.dataset.OrbitDataset
import app.orbit.quickentry.EntryLaunch
import app.orbit.quickentry.EntryShortcuts
import app.orbit.notify.NotifyText
import app.orbit.notify.OrbitChannel
import app.orbit.notify.OrbitNotifier
import java.util.UUID
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.net.Uri
import android.provider.DocumentsContract
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Same class name as the Kotlin app's activity, so home-screen icons and shortcuts survive the update.
 * The "app.orbit/platform" channel exposes the few Android facts the Dart side needs.
 */
class MainActivity : FlutterFragmentActivity() {
    private val realDatasetMethods = setOf(
        "notifyPost", "notifyCancel", "notifyStatus", "notifyOpenSettings", "notifyRequestPermission",
        "openDocument", "createDocument", "pickBackupFolder", "openDeviceSecuritySettings",
        "folderTake", "folderRelease", "folderName", "folderWrite", "folderRotate", "keystoreEncrypt", "keystoreDecrypt"
    )
    private val worker = Executors.newSingleThreadExecutor()
    private var channel: MethodChannel? = null
    private var cover: View? = null
    private var pendingEntry: Map<String, String>? = null
    /** The last notification tap, kept until Dart opens it behind the lock (as pendingEntry). */
    private var pendingTap: Map<String, String>? = null
    private var permissionResult: MethodChannel.Result? = null
    private val askNotifications = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        permissionResult?.success(granted); permissionResult = null
    }
    private var pickerResult: MethodChannel.Result? = null
    private var writeBytes: ByteArray? = null
    private val openDocument = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        val result = pickerResult ?: return@registerForActivityResult
        if (uri == null) { pickerResult = null; result.success(null) }
        else documentWork(result) {
            val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            } ?: "document"
            mapOf("name" to name, "data" to contentResolver.openInputStream(uri)!!.use { it.readBytes() })
        }
    }
    private val createDocument = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { response ->
        val result = pickerResult ?: return@registerForActivityResult
        val bytes = writeBytes; writeBytes = null
        val uri = response.data?.data
        if (response.resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
            pickerResult = null; result.success(false)
        } else documentWork(result) { contentResolver.openOutputStream(uri, "wt")!!.use { it.write(bytes) }; true }
    }
    private val pickFolder = registerForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        val result = pickerResult ?: return@registerForActivityResult
        pickerResult = null; result.success(uri?.toString())
    }
    private fun documentWork(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try { val value = work(); runOnUiThread { pickerResult = null; result.success(value) } }
            catch (e: Exception) { runOnUiThread { pickerResult = null; result.error("document", e.javaClass.simpleName, null) } }
        }
    }
    private fun receiveTap(intent: Intent?) {
        if (intent?.action != OrbitNotifier.ACTION_OPEN) return
        val source = OrbitChannel.of(intent.getStringExtra(OrbitNotifier.EXTRA_CHANNEL)) ?: return
        val route = intent.getStringExtra(OrbitNotifier.EXTRA_ROUTE)?.takeIf(NotifyText::isRoute) ?: ""
        pendingTap = mapOf("id" to UUID.randomUUID().toString(), "channel" to source.name, "route" to route)
        channel?.invokeMethod("notificationTap", null)
    }
    private fun receiveEntry(intent: Intent?) {
        if (OrbitDataset.externalUnavailable(this)) return
        receiveTap(intent)
        val request = EntryLaunch.parse(intent?.action, intent?.getStringExtra(EntryLaunch.SOURCE)) ?: return
        pendingEntry = mapOf("id" to request.id, "kind" to request.kind.code, "source" to request.source.name)
        channel?.invokeMethod("quickEntry", null)
    }
    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); setIntent(intent); receiveEntry(intent) }
    override fun onSaveInstanceState(outState: Bundle) {
        pendingEntry?.let { outState.putStringArray("quickEntry", arrayOf(it.getValue("id"), it.getValue("kind"), it.getValue("source"))) }
        pendingTap?.let { outState.putStringArray("notificationTap", arrayOf(it.getValue("id"), it.getValue("channel"), it.getValue("route"))) }
        super.onSaveInstanceState(outState)
    }
    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            protect(); channel?.invokeMethod("screenOff", null)
        }
    }

    // ---- Window privacy (Kotlin WindowPrivacy): secure before content, synchronous cover on pause ----

    /** Strictest capture policy; the Dart side relaxes it only while private content is allowed. */
    private fun protect() {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
    }

    private fun showCover() {
        if (cover != null) return
        cover = View(this).apply { setBackgroundColor(Color.rgb(11, 11, 11)); elevation = 100000f; isClickable = true }
        (window.decorView as ViewGroup).addView(cover, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
    }

    private fun hideCover() { cover?.let { (window.decorView as ViewGroup).removeView(it) }; cover = null }

    override fun onCreate(savedInstanceState: Bundle?) {
        protect()
        super.onCreate(savedInstanceState)
        registerReceiver(screenOff, IntentFilter(Intent.ACTION_SCREEN_OFF))
        if (!OrbitDataset.externalUnavailable(this)) EntryShortcuts.publish(this)
        if (savedInstanceState == null) receiveEntry(intent)
        else savedInstanceState.getStringArray("quickEntry")?.takeIf { it.size == 3 }?.let {
            pendingEntry = mapOf("id" to it[0], "kind" to it[1], "source" to it[2])
        }
        savedInstanceState?.getStringArray("notificationTap")?.takeIf { it.size == 3 }?.let {
            pendingTap = mapOf("id" to it[0], "channel" to it[1], "route" to it[2])
        }
    }

    override fun onPause() { protect(); showCover(); super.onPause() }

    override fun onResume() { protect(); super.onResume() }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        CaptureChannel.register(flutterEngine, this) // F1 automatic capture (R1 ruling 5)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.orbit/platform")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            if (OrbitDataset.externalUnavailable(this) && call.method in realDatasetMethods) {
                result.error("sample", "Not available with sample data", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "readDatasetMarker" -> result.success(OrbitDataset.read(this))
                "writeDatasetMarker" -> {
                    if (OrbitDataset.write(this, call.argument<String>("value"))) result.success(null)
                    else result.error("sample", "Could not save the dataset choice", null)
                }
                "clearSampleSettings" -> {
                    val name = OrbitDataset.SAMPLE_SETTINGS
                    val path = java.io.File(applicationInfo.dataDir, "shared_prefs/$name.xml")
                    if (deleteSharedPreferences(name) || !path.exists()) result.success(null)
                    else result.error("sample", "Could not remove sample settings", null)
                }
                "initializeSampleSettings" -> {
                    val grouping = call.argument<String>("grouping")
                    val modules = call.argument<String>("modules")
                    if (grouping != null && modules != null && OrbitDataset.initializeSampleSettings(this, grouping, modules)) {
                        result.success(null)
                    } else result.error("sample", "Could not save sample settings", null)
                }
                "resumeRealSetup" -> {
                    val progress = call.argument<String>("progress")
                    if (progress != null && OrbitDataset.resumeRealSetup(this, progress)) result.success(null)
                    else result.error("sample", "Could not resume Orbit setup", null)
                }
                "closeForDatasetRestart" -> {
                    result.success(null)
                    finishAndRemoveTask()
                }
                "peekQuickEntry" -> result.success(pendingEntry)
                "ackQuickEntry" -> {
                    if (pendingEntry?.get("id") == call.argument<String>("id")) pendingEntry = null
                    result.success(null)
                }
                // Notifications (OrbitNotifier; Dart: OrbitPlatform.notifications).
                "peekNotificationTap" -> result.success(pendingTap)
                "ackNotificationTap" -> {
                    if (pendingTap?.get("id") == call.argument<String>("id")) pendingTap = null
                    result.success(null)
                }
                "notifyPost", "notifyCancel", "notifyStatus", "notifyOpenSettings" -> {
                    val target = OrbitChannel.of(call.argument<String>("channel"))
                    if (target == null && call.method != "notifyOpenSettings") {
                        result.error("channel", "Unknown notification channel", null); return@setMethodCallHandler
                    }
                    try {
                        when (call.method) {
                            "notifyPost" -> result.success(OrbitNotifier.post(this, target!!, call.argument<String>("key")!!,
                                call.argument<String>("title")!!, call.argument<String>("text")!!, call.argument<String>("route")))
                            "notifyCancel" -> { OrbitNotifier.cancel(this, target!!, call.argument<String>("key")!!); result.success(null) }
                            "notifyStatus" -> result.success(OrbitNotifier.status(this, target!!).name)
                            else -> { startActivity(OrbitNotifier.settingsIntent(this, target)); result.success(null) }
                        }
                    } catch (e: IllegalArgumentException) {
                        result.error("argument", e.message, null)
                    }
                }
                // Called only from a feature's "turn on" toggle, never at startup.
                "notifyRequestPermission" -> when {
                    Build.VERSION.SDK_INT < 33 -> result.success(true)
                    checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED ->
                        result.success(true)
                    permissionResult != null -> result.error("busy", "A permission request is already open", null)
                    else -> { permissionResult = result; askNotifications.launch(android.Manifest.permission.POST_NOTIFICATIONS) }
                }
                "openDeviceSecuritySettings" -> {
                    startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS)); result.success(null)
                }
                "openDocument", "createDocument", "pickBackupFolder" -> {
                    if (pickerResult != null) { result.error("busy", "A document picker is already open", null); return@setMethodCallHandler }
                    pickerResult = result
                    try {
                        when (call.method) {
                            "openDocument" -> openDocument.launch((call.argument<List<String>>("mimeTypes") ?: listOf("*/*")).toTypedArray())
                            "pickBackupFolder" -> pickFolder.launch(null)
                            else -> {
                                writeBytes = requireNotNull(call.argument<ByteArray>("data"))
                                createDocument.launch(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    type = call.argument<String>("mimeType") ?: "application/octet-stream"
                                    putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "orbit.orbk")
                                })
                            }
                        }
                    } catch (e: Exception) { pickerResult = null; writeBytes = null; result.error("document", e.javaClass.simpleName, null) }
                }
                // Applied by the Dart security host from CapturePolicy.
                "setCapturePolicy" -> {
                    if (call.argument<Boolean>("secure") == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(call.argument<Boolean>("suppressRecents") != true)
                    result.success(null)
                }
                "revealCover" -> { hideCover(); result.success(null) }
                "deviceLocked" -> result.success((getSystemService(KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked)
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                // Monotonic clock including deep sleep, for the relock grace period (Kotlin LockController clock).
                "elapsedRealtime" -> result.success(android.os.SystemClock.elapsedRealtime())
                // Back on the lock gate leaves the app without finishing it (Kotlin SecurityHost).
                "moveTaskToBack" -> { moveTaskToBack(true); result.success(null) }
                // Where Room kept orbit.db (…/databases/orbit.db); the Flutter app opens the same file.
                "databasePath" -> result.success(getDatabasePath(call.argument<String>("name") ?: "orbit.db").absolutePath)
                // Whether a SharedPreferences file exists on disk (a file that exists but reads as empty is corrupt).
                "prefsFileExists" -> result.success(
                    java.io.File(applicationInfo.dataDir, "shared_prefs/${call.argument<String>("name")}.xml").exists()
                )
                // Context.filesDir: the Kotlin app's restore-journal/ and backups/ folders live here.
                "filesDir" -> result.success(filesDir.absolutePath)
                "applicationId" -> result.success(packageName)
                "applicationVersion" -> {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    val build = androidx.core.content.pm.PackageInfoCompat.getLongVersionCode(info)
                    result.success("${info.versionName} ($build)")
                }
                // AES-256-GCM with the Kotlin app's own Keystore keys (same aliases, same key spec), so
                // journals and the wrapped auto-backup key it left behind stay readable after the update.
                "keystoreEncrypt", "keystoreDecrypt" -> {
                    val alias = call.argument<String>("alias")
                    if (alias !in KeystoreAes.aliases) { result.error("alias", "Unknown key alias", null); return@setMethodCallHandler }
                    worker.execute {
                        try {
                            val out: Any = if (call.method == "keystoreEncrypt") {
                                KeystoreAes.encrypt(alias!!, call.argument<ByteArray>("data")!!).let { (iv, data) -> mapOf("iv" to iv, "data" to data) }
                            } else KeystoreAes.decrypt(alias!!, call.argument<ByteArray>("iv")!!, call.argument<ByteArray>("data")!!)
                            runOnUiThread { result.success(out) }
                        } catch (e: AEADBadTagException) {
                            runOnUiThread { result.error("authentication", "The data does not match this device's key", null) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("keystore", e.javaClass.simpleName, null) }
                        }
                    }
                }
                // The backup folder picked with the system file picker (Kotlin AutoBackup's folder code, unchanged).
                "folderTake", "folderRelease", "folderName", "folderWrite", "folderRotate" -> {
                    val tree = Uri.parse(call.argument<String>("tree")!!)
                    worker.execute {
                        try {
                            val out: Any? = when (call.method) {
                                "folderTake" -> { contentResolver.takePersistableUriPermission(tree, SafFolder.FLAGS); null }
                                "folderRelease" -> { runCatching { contentResolver.releasePersistableUriPermission(tree, SafFolder.FLAGS) }; null }
                                "folderName" -> SafFolder.name(this, tree)
                                "folderWrite" -> { SafFolder.write(this, tree, call.argument<String>("name")!!, call.argument<ByteArray>("data")!!); null }
                                else -> { SafFolder.rotate(this, tree, call.argument<String>("prefix")!!, call.argument<Int>("keep")!!); null }
                            }
                            runOnUiThread { result.success(out) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("folder", e.message ?: e.javaClass.simpleName, null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() { runCatching { unregisterReceiver(screenOff) }; worker.shutdown(); super.onDestroy() }
}

/** Kotlin app: KeystoreJournalCipher and AutoBackup.keystoreKey(), unchanged. */
private object KeystoreAes {
    val aliases = setOf("orbit_restore_journal", "orbit_backup_key_wrap", "orbit_splitwise_key") // F5 Splitwise key (R1 wave 33)

    private fun key(alias: String): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(alias, null) as? SecretKey)?.let { return it }
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build())
        return g.generateKey()
    }

    fun encrypt(alias: String, plain: ByteArray): Pair<ByteArray, ByteArray> {
        val c = Cipher.getInstance("AES/GCM/NoPadding"); c.init(Cipher.ENCRYPT_MODE, key(alias))
        val iv = c.iv; require(iv.size == 12)
        return iv to c.doFinal(plain)
    }

    fun decrypt(alias: String, iv: ByteArray, data: ByteArray): ByteArray {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, key(alias), GCMParameterSpec(128, iv))
        return c.doFinal(data)
    }
}

/** Kotlin app: AutoBackup.writeToFolder / rotateFolder / folderName, unchanged. */
private object SafFolder {
    const val FLAGS = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION

    fun write(context: android.content.Context, tree: Uri, name: String, bytes: ByteArray) {
        val r = context.contentResolver
        val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val doc = DocumentsContract.createDocument(r, parent, "application/octet-stream", name) ?: error("the folder refused a new file")
        try {
            r.openOutputStream(doc, "wt")!!.use { it.write(bytes) }
            val back = r.openInputStream(doc)!!.use { it.readBytes() }
            check(back.contentEquals(bytes)) { "the copy in the folder didn't match" }
        } catch (e: Exception) {
            runCatching { DocumentsContract.deleteDocument(r, doc) }
            throw e
        }
    }

    fun rotate(context: android.content.Context, tree: Uri, prefix: String, keep: Int) {
        val r = context.contentResolver
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val found = mutableListOf<Pair<String, String>>()
        r.query(children, arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val name = c.getString(1) ?: continue
                if (name.startsWith(prefix) && name.endsWith(".orbk")) found += c.getString(0) to name
            }
        }
        found.sortedByDescending { it.second }.drop(keep).forEach { (id, _) ->
            runCatching { DocumentsContract.deleteDocument(r, DocumentsContract.buildDocumentUriUsingTree(tree, id)) }
        }
    }

    fun name(context: android.content.Context, tree: Uri): String? = runCatching {
        val doc = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        context.contentResolver.query(doc, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        }
    }.getOrNull() ?: fallbackName(tree)

    fun fallbackName(tree: Uri) = tree.lastPathSegment?.substringAfterLast(':')?.substringAfterLast('/')
}
