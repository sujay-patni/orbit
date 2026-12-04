package app.orbit.quickentry

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import app.orbit.MainActivity
import app.orbit.R

object EntryShortcuts {
    fun intent(context: Context, kind: EntryKind, source: EntrySource) = Intent(context, MainActivity::class.java)
        .setAction(EntryLaunch.ACTION_PREFIX + kind.code)
        .putExtra(EntryLaunch.SOURCE, source.name)
        // Never CLEAR_TASK: an unfinished Compose editor must survive a launcher/tile tap.
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)

    /** Generic dynamic shortcuts keep audit/normal package targets correct without a second XML manifest. */
    fun publish(context: Context) {
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        val labels = listOf(R.string.entry_expense, R.string.entry_income, R.string.entry_transfer)
        val icons = listOf(R.drawable.ic_entry_expense, R.drawable.ic_entry_income, R.drawable.ic_entry_transfer)
        val shortcuts = EntryKind.entries.mapIndexed { rank, kind ->
            ShortcutInfo.Builder(context, "entry_${kind.code}")
                .setShortLabel(context.getString(labels[rank]))
                .setIcon(Icon.createWithResource(context, icons[rank]))
                .setRank(rank)
                .setIntent(intent(context, kind, EntrySource.LAUNCHER))
                .build()
        }
        // Publishing is convenience only. A launcher/service failure must never prevent normal entry.
        runCatching { manager.dynamicShortcuts = shortcuts }
    }
}
