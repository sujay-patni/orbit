package app.orbit.capture

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import java.security.MessageDigest

/**
 * Native holding area for captured messages (F1, PLAN 8.2). The listener only stores here; the Dart side
 * drains it into orbit.db under the restore boundary when Orbit is open (decision D7 a). Private app
 * storage, outside orbit.db, so a restore neither loses nor replays it. No parsing, amounts or ledger
 * knowledge here.
 */
class CaptureQueue private constructor(private val appContext: Context) :
    SQLiteOpenHelper(appContext, FILE, null, 1) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            "CREATE TABLE queue (id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, app TEXT NOT NULL, " +
                "sender TEXT, title TEXT, body TEXT NOT NULL, receivedAt INTEGER NOT NULL, deliveryKey TEXT NOT NULL, " +
                "bodyHash TEXT NOT NULL, UNIQUE(kind, deliveryKey, bodyHash))"
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    /** Stores one message once; returns true when it was new. Applies the cap afterwards. */
    @Synchronized
    fun add(kind: String, app: String, sender: String?, title: String?, body: String, receivedAt: Long, deliveryKey: String): Boolean {
        if (CapturePrefs.modulePaused(appContext)) return false
        val values = ContentValues().apply {
            put("kind", kind); put("app", app); put("sender", sender); put("title", title); put("body", body)
            put("receivedAt", receivedAt); put("deliveryKey", deliveryKey); put("bodyHash", hash(title, body))
        }
        val id = writableDatabase.insertWithOnConflict("queue", null, values, SQLiteDatabase.CONFLICT_IGNORE)
        if (id == -1L) return false
        trim(receivedAt)
        return true
    }

    /** D1: at most 60 days / 2,000 messages waiting; the oldest go first and are counted as dropped. */
    private fun trim(now: Long) {
        val db = writableDatabase
        var dropped = db.delete("queue", "receivedAt < ?", arrayOf((now - MAX_AGE_MS).toString()))
        dropped += db.delete(
            "queue", "id IN (SELECT id FROM queue ORDER BY receivedAt DESC, id DESC LIMIT -1 OFFSET ?)", arrayOf(MAX_ROWS.toString())
        )
        if (dropped > 0) CapturePrefs.addDropped(appContext, dropped)
    }

    @Synchronized
    fun drain(max: Int): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        readableDatabase.query("queue", null, null, null, null, null, "receivedAt ASC, id ASC", max.toString()).use { c ->
            while (c.moveToNext()) {
                out += mapOf(
                    "id" to c.getLong(c.getColumnIndexOrThrow("id")),
                    "kind" to c.getString(c.getColumnIndexOrThrow("kind")),
                    "app" to c.getString(c.getColumnIndexOrThrow("app")),
                    "sender" to c.getString(c.getColumnIndexOrThrow("sender")),
                    "title" to c.getString(c.getColumnIndexOrThrow("title")),
                    "body" to c.getString(c.getColumnIndexOrThrow("body")),
                    "receivedAt" to c.getLong(c.getColumnIndexOrThrow("receivedAt")),
                    "deliveryKey" to c.getString(c.getColumnIndexOrThrow("deliveryKey")),
                )
            }
        }
        return out
    }

    @Synchronized
    fun ack(ids: List<Long>) {
        if (ids.isEmpty()) return
        val db = writableDatabase
        db.beginTransaction()
        try {
            ids.forEach { db.delete("queue", "id = ?", arrayOf(it.toString())) }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    @Synchronized
    fun waiting(): Int = readableDatabase.rawQuery("SELECT COUNT(*) FROM queue", null).use { if (it.moveToFirst()) it.getInt(0) else 0 }

    @Synchronized
    fun clear() { writableDatabase.delete("queue", null, null) }

    companion object {
        const val FILE = "capture_queue.db"
        private const val MAX_AGE_MS = 60L * 24 * 60 * 60 * 1000
        private const val MAX_ROWS = 2000

        @Volatile private var instance: CaptureQueue? = null

        fun get(context: Context): CaptureQueue = instance ?: synchronized(this) {
            instance ?: CaptureQueue(context.applicationContext).also { instance = it }
        }

        private fun hash(title: String?, body: String): String {
            val bytes = MessageDigest.getInstance("SHA-256").digest(("${title ?: ""}\u0000$body").toByteArray(Charsets.UTF_8))
            return bytes.joinToString("") { "%02x".format(it) }
        }
    }
}

/** Package names to read (written from Dart; no financial data) and counters for the Health screen. */
object CapturePrefs {
    private const val FILE = "orbit_capture"

    private fun prefs(context: Context) = context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    /** Reads the same portable choice as Dart, including after restore or when the Flutter engine is closed. */
    fun modulePaused(context: Context): Boolean {
        val modules = context.applicationContext.getSharedPreferences("orbit_settings", Context.MODE_PRIVATE)
            .getString("modules", null) ?: return false
        return modules.split(',').asReversed().firstNotNullOfOrNull { part ->
            val separator = part.indexOf(':')
            if (separator <= 0 || part.substring(0, separator).trim() != "capture") return@firstNotNullOfOrNull null
            when (part.substring(separator + 1).trim()) {
                "off" -> true
                "on" -> false
                else -> null
            }
        } ?: false
    }

    fun sources(context: Context): Set<String> = prefs(context).getStringSet("sources", emptySet()) ?: emptySet()
    fun setSources(context: Context, packages: Set<String>) { prefs(context).edit().putStringSet("sources", HashSet(packages)).apply() }

    /** Phase B: SMS sender codes to store (empty = SMS off). Codes only, no message data. */
    fun smsSenders(context: Context): Set<String> = prefs(context).getStringSet("smsSenders", emptySet()) ?: emptySet()
    fun setSmsSenders(context: Context, codes: Set<String>) { prefs(context).edit().putStringSet("smsSenders", HashSet(codes)).apply() }

    fun lastReceivedAt(context: Context): Long? = prefs(context).getLong("lastReceivedAt", -1L).takeIf { it >= 0 }
    fun setLastReceivedAt(context: Context, at: Long) { prefs(context).edit().putLong("lastReceivedAt", at).apply() }

    fun dropped(context: Context): Int = prefs(context).getInt("dropped", 0)

    @Synchronized
    fun addDropped(context: Context, n: Int) { prefs(context).edit().putInt("dropped", dropped(context) + n).apply() }
}
