package app.orbit.quickentry

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import app.orbit.R

class QuickEntryTile : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        qsTile?.apply {
            label = getString(R.string.entry_tile)
            contentDescription = label
            state = Tile.STATE_INACTIVE // action, not an on/off toggle
            updateTile()
        }
    }

    // The PendingIntent overload does not exist below API 34; the Intent call is OS-version gated.
    @SuppressLint("StartActivityAndCollapseDeprecated")
    @Suppress("DEPRECATION")
    override fun onClick() {
        super.onClick()
        val launch = Runnable {
            val intent = EntryShortcuts.intent(this, EntryKind.EXPENSE, EntrySource.TILE)
            if (Build.VERSION.SDK_INT >= 34) {
                startActivityAndCollapse(PendingIntent.getActivity(this, 0, intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            } else startActivityAndCollapse(intent)
        }
        // Device keyguard first; Orbit's independent authentication/recovery gate still runs afterwards.
        if (isLocked) unlockAndRun(launch) else launch.run()
    }
}
