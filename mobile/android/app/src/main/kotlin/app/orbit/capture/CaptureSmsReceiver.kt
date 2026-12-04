package app.orbit.capture

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import app.orbit.dataset.OrbitDataset

/**
 * Optional live SMS capture (F1 phase B, PLAN D5 a). The component is disabled in the manifest and enabled only
 * while the person has SMS turned on with at least one source (CaptureChannel.setSmsSenders). Stores an SMS only
 * when its sender code is one Dart passed (the ticked sources'); every other SMS, including all personal ones,
 * is dropped unread. Never parses or saves.
 */
class CaptureSmsReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION || OrbitDataset.externalUnavailable(context)) return
        if (CapturePrefs.modulePaused(context)) return
        val senders = CapturePrefs.smsSenders(context)
        if (senders.isEmpty()) return
        val parts = runCatching { Telephony.Sms.Intents.getMessagesFromIntent(intent) }.getOrNull() ?: return
        // A long SMS arrives as several parts from one sender: join them in order.
        val bySender = parts.filterNotNull().groupBy { it.originatingAddress ?: "" }
        val pending = goAsync()
        Thread {
            try {
                OrbitDataset.withRealDataset(context) {
                    if (CapturePrefs.modulePaused(context)) return@withRealDataset
                    val now = System.currentTimeMillis()
                    var any = false
                    for ((sender, list) in bySender) {
                        if (sender.isEmpty() || SmsSenders.code(sender) !in senders) continue
                        val body = list.joinToString("") { it.messageBody ?: "" }.takeIf { it.isNotBlank() } ?: continue
                        val sent = list.first().timestampMillis
                        val stored = runCatching {
                            CaptureQueue.get(context).add("sms", "sms", sender, null, body, now, SmsSenders.deliveryKey(sender, sent))
                        }.getOrDefault(false)
                        any = any || stored
                    }
                    if (any) {
                        CapturePrefs.setLastReceivedAt(context, now)
                        CaptureChannel.notifyArrived()
                    }
                }
            } finally {
                pending.finish()
            }
        }.start()
    }
}

/** Sender helpers shared by the receiver and the historic scan. No provider knowledge: the codes come from Dart. */
object SmsSenders {
    /** `VM-HDFCBK-S` → `HDFCBK`; `AD-ICICIB` → `ICICIB`; `HDFCBK` → `HDFCBK` (same as Dart `senderCode`). */
    fun code(sender: String): String {
        val parts = sender.uppercase().split('-', '_', ' ')
        if (parts.size == 1) return parts[0]
        if (parts[0].length == 2) return parts[1]
        return parts[0]
    }

    /** The same SMS gives the same key live and in a scan: sender + the time the bank sent it. */
    fun deliveryKey(sender: String, sentAt: Long): String = "sms|$sender|$sentAt"
}
