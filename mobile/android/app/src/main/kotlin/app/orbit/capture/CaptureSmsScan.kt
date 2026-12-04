package app.orbit.capture

import android.content.Context
import android.provider.Telephony

/**
 * One-off historic SMS scan (F1 phase B). Reads the SMS inbox for a date range and returns only messages whose
 * sender code is in [senders]; nothing is queued or stored here. The Dart side previews them and stores only what
 * the person adds. Needs READ_SMS (the caller checks).
 */
object CaptureSmsScan {
    /** Upper bound on rows one scan returns, so a long range cannot exhaust memory. */
    const val MAX_ROWS = 5000

    fun scan(context: Context, from: Long, to: Long, senders: Set<String>?): List<Map<String, Any?>> {
        if (senders != null && senders.isEmpty()) return emptyList()
        val out = mutableListOf<Map<String, Any?>>()
        val projection = arrayOf(
            Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.DATE_SENT,
        )
        context.contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            projection,
            "${Telephony.Sms.DATE} >= ? AND ${Telephony.Sms.DATE} <= ?",
            arrayOf(from.toString(), to.toString()),
            "${Telephony.Sms.DATE} " + if (senders == null) "DESC" else "ASC",
        )?.use { c ->
            val address = c.getColumnIndexOrThrow(Telephony.Sms.ADDRESS)
            val body = c.getColumnIndexOrThrow(Telephony.Sms.BODY)
            val date = c.getColumnIndexOrThrow(Telephony.Sms.DATE)
            val sent = c.getColumnIndexOrThrow(Telephony.Sms.DATE_SENT)
            while (c.moveToNext() && out.size < MAX_ROWS) {
                val sender = c.getString(address) ?: continue
                if (senders != null && SmsSenders.code(sender) !in senders) continue
                val text = c.getString(body)?.takeIf { it.isNotBlank() } ?: continue
                val receivedAt = c.getLong(date)
                val sentAt = c.getLong(sent).takeIf { it > 0 } ?: receivedAt
                out += mapOf(
                    "sender" to sender,
                    "body" to text,
                    "receivedAt" to receivedAt,
                    "deliveryKey" to SmsSenders.deliveryKey(sender, sentAt),
                )
            }
        }
        return out
    }
}
