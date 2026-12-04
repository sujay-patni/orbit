package app.orbit.dataset

import android.content.Context

/** One durable launcher record outside the two Orbit datasets. Null means real. */
object OrbitDataset {
    private const val FILE = "orbit_launcher"
    private const val KEY = "orbit_dataset"
    private const val DISCARD = "discard"
    const val SAMPLE_SETTINGS = "orbit_settings_sample"
    private val lock = Any()

    fun read(context: Context): String? = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(KEY, null)

    fun write(context: Context, value: String?): Boolean = synchronized(lock) {
        val edit = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
        if (value == null) edit.remove(KEY) else edit.putString(KEY, value)
        edit.commit()
    }

    // The DB seed commit must not overtake an async preferences write.
    fun initializeSampleSettings(context: Context, grouping: String, modules: String): Boolean = synchronized(lock) {
        val current = read(context)
        if (current == null || current == DISCARD) return@synchronized false
        context.getSharedPreferences(SAMPLE_SETTINGS, Context.MODE_PRIVATE).edit()
            .putString("digitGrouping", grouping).putString("modules", modules).commit()
    }

    // Resume the real wizard before clearing the discard marker, so a crash can retry safely.
    fun resumeRealSetup(context: Context, progress: String): Boolean = synchronized(lock) {
        if (read(context) != DISCARD) return@synchronized false
        context.getSharedPreferences("orbit_settings", Context.MODE_PRIVATE).edit()
            .putString("setupProgress", progress).remove("setupDone").commit()
    }

    fun externalUnavailable(context: Context): Boolean = read(context) != null

    /** A receiver's final check and short queue write cannot overlap a launcher change. */
    fun <T> withRealDataset(context: Context, work: () -> T): T? = synchronized(lock) {
        if (externalUnavailable(context)) null else work()
    }
}
