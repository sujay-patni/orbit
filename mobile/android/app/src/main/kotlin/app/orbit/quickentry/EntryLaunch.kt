package app.orbit.quickentry

import java.util.UUID

/** Generic destinations only: external launches never carry financial fields or entity IDs. */
enum class EntryKind(val code: String) { EXPENSE("expense"), INCOME("income"), TRANSFER("transfer") }
enum class EntrySource { LAUNCHER, TILE }
data class EntryLaunchRequest(val id: String, val kind: EntryKind, val source: EntrySource)

object EntryLaunch {
    const val ACTION_PREFIX = "app.orbit.quickentry."
    const val SOURCE = "entry_source"

    fun parse(action: String?, source: String?): EntryLaunchRequest? {
        val kind = EntryKind.entries.find { action == ACTION_PREFIX + it.code } ?: return null
        val origin = EntrySource.entries.find { it.name == source } ?: return null
        if (origin == EntrySource.TILE && kind != EntryKind.EXPENSE) return null
        return EntryLaunchRequest(UUID.randomUUID().toString(), kind, origin)
    }
}

/** An existing editor (including any of its child screens) always wins; no deferred launch queue. */
enum class EntryLaunchDecision { WAIT, OPEN, KEEP_CURRENT }
fun entryLaunchDecision(ready: Boolean, hasEditor: Boolean): EntryLaunchDecision = when {
    !ready -> EntryLaunchDecision.WAIT
    hasEditor -> EntryLaunchDecision.KEEP_CURRENT
    else -> EntryLaunchDecision.OPEN
}

/** Future defaults must be able to distinguish untouched fields from deliberate user/template choices. */
enum class EntryChoiceOrigin {
    DEFAULT, HISTORY, PRESET, BOOKMARK, EXPLICIT,
    /** Filled by a categorisation rule; a later rule or a lost match may replace or undo it. */
    RULE;
    val acceptsSuggestion get() = this == DEFAULT || this == HISTORY || this == RULE
}
