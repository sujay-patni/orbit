import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/features/capture/data/capture_approvals.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

enum CaptureReviewAction { save, link }

typedef CaptureReviewChoice = ({CaptureReviewAction action, String? note});

Future<CaptureReviewChoice?> showCaptureTransferReview(
  BuildContext context, {
  required CaptureReview preview,
  required List<Account> accounts,
}) {
  final privacy = AmountPrivacy.of(context);
  final names = {for (final account in accounts) account.id: account.name};
  var useDefaults = false;
  final proposal = preview.proposal;
  var note = proposal?.note;
  return showModalBottomSheet<CaptureReviewChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setSheetState) {
        final payment = preview.item.payment;
        String amount(int value) => privacy.show(money(value, payment.currency));
        String when(ParsedPayment p) {
          final time = DateTime.fromMillisecondsSinceEpoch(p.occurredAt);
          final labels = MaterialLocalizations.of(context);
          return '${labels.formatMediumDate(time)} · ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
        }

        final existing = preview.existing;
        final from = names[proposal?.accountId] ?? 'Choose account';
        final to = names[proposal?.toAccountId];
        final label = existing != null && preview.canLinkExisting
            ? (existing.type == TxType.transfer ? 'Link existing transfer' : 'Link existing entry')
            : 'Save transfer';
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Text(
                  'Review transfer',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (proposal != null) ...[
                  Text(to == null ? from : '$from → $to'),
                  Text(amount(proposal.amount)),
                  if (preview.fee case final fee?) Text('Fee ${amount(fee)}'),
                  if (preview.other case final other?) ...[
                    Text('First message · ${when(payment)}'),
                    Text('Other message · ${when(other.payment)}'),
                  ],
                ],
                if (existing != null)
                  Text(
                    '${names[existing.accountId] ?? 'Account'} · ${amount(existing.amount)}'
                    '${existing.note.isEmpty ? '' : ' · ${existing.note}'}',
                  ),
                if (preview.problem case final problem?) Text(problem),
                if (preview.canSave)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Save with defaults'),
                    value: useDefaults,
                    onChanged: (checked) => setSheetState(() => useDefaults = checked ?? false),
                  ),
                if (preview.canSave && !useDefaults)
                  TextFormField(
                    initialValue: note,
                    decoration: const InputDecoration(labelText: 'Note'),
                    onChanged: (value) => note = value,
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                    if (preview.canLinkExisting || preview.canSave)
                      FilledButton(
                        onPressed: () => Navigator.pop<CaptureReviewChoice>(
                          context,
                          (
                            action: preview.canLinkExisting ? CaptureReviewAction.link : CaptureReviewAction.save,
                            note: useDefaults ? null : note,
                          ),
                        ),
                        child: Text(label),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
