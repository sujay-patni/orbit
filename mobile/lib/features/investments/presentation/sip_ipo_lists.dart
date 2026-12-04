import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/design_system.dart' show OrbitListRow, OrbitRowAction, OrbitSection;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_flows.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/sip.dart';
import 'package:orbit/features/investments/presentation/investments_widgets.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

String frequencyLabel(SipFrequency f) => switch (f) {
  SipFrequency.daily => 'Daily',
  SipFrequency.weekly => 'Weekly',
  SipFrequency.monthly => 'Monthly',
  SipFrequency.quarterly => 'Quarterly',
};

/// Instruments on [platformId] (every instrument when null): the home platform filter (B2).
Set<String> instrumentsOn(InvestmentSnapshot s, String? platformId) => {
  for (final i in s.instruments)
    if (platformId == null || i.platformId == platformId) i.id,
};

/// The next instalment of [p] on or after [today]; null when the plan is stopped or has ended. Display only: the
/// dates come from the same [Sip.dateAt] rule the ledger uses.
LocalDate? nextInstalment(SipSchedule p, LocalDate today) {
  if (!p.active) return null;
  final plan = SipPlan(
    id: p.id,
    start: LocalDate.parse(p.start),
    frequency: p.frequency,
    amountPaise: p.amountPaise,
    end: p.end == null ? null : LocalDate.parse(p.end!),
  );
  for (var n = 0; n < 100000; n++) {
    final date = Sip.dateAt(plan, n);
    if (plan.end != null && date.isAfter(plan.end!)) return null;
    if (!date.isBefore(today)) return date;
  }
  return null;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// A fixed-width date chip, day over month (DESIGN-OVERHAUL §3.2 SIP rows).
class DateChip extends StatelessWidget {
  const DateChip({super.key, required this.date, required this.label});
  final LocalDate date;

  /// What the date is, for TalkBack ("Next instalment", "Applied").
  final String label;
  static const width = 44.0;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final month = _months[date.month - 1];
    return Semantics(
      label: '$label ${date.day} $month ${date.year}',
      excludeSemantics: true,
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.xs),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(OrbitRadius.small),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${date.day}',
              maxLines: 1,
              style: OrbitText.row.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600),
            ),
            Text(month, maxLines: 1, style: OrbitText.dim(context, OrbitText.rowSecondary)),
          ],
        ),
      ),
    );
  }
}

/// A plain-text note under the tabs (12 sp, secondary or error colour).
Widget _note(BuildContext context, String text, {bool error = false}) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter, vertical: OrbitSpacing.s),
  child: Text(
    text,
    style: error
        ? OrbitText.caption.copyWith(color: Theme.of(context).colorScheme.error)
        : OrbitText.dim(context, OrbitText.caption),
  ),
);

class SipList extends StatefulWidget {
  const SipList({super.key, required this.snapshot, this.platformId, this.header});
  final InvestmentSnapshot snapshot;

  /// The Investments home's summary card, tabs and chip line, first in the list.
  final InvestmentListHeader? header;

  /// Only SIPs of funds on this platform (B2); all when null.
  final String? platformId;
  @override
  State<SipList> createState() => _SipListState();
}

class _SipListState extends State<SipList> {
  String? message;
  Future<void> command(Future<InvestmentResult> result) async {
    final r = await result;
    if (mounted && r is InvestmentFailed) setState(() => message = r.reason);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot, repo = investments(context);
    final names = {for (final i in s.instruments) i.id: i.name};
    final onPlatform = instrumentsOn(s, widget.platformId);
    final sips = s.sips.where((p) => onPlatform.contains(p.instrumentId)).toList();
    final pending =
        s.trades
            .where((t) => !t.trashed && t.sipScheduleId != null && !t.confirmed && onPlatform.contains(t.instrumentId))
            .toList()
          ..sort((a, b) => a.at.compareTo(b.at));
    var n = 0;
    final notRecorded = !s.sips.any((p) => p.active)
        ? null
        : InvestmentFlows.planDueSips(
            s,
            orbitData(LedgerScope.of(context).state),
            LocalDate.today(),
            () => 'check-${n++}',
            0,
          );
    final today = LocalDate.today();
    return InvestmentHomeList(
      key: const PageStorageKey('investment-sips'),
      header: widget.header,
      children: [
        if (notRecorded != null) ...[
          _note(
            context,
            notRecorded is PlanFailed
                ? "A SIP instalment couldn't be recorded: ${notRecorded.reason}"
                : '${(notRecorded as PlanOk).snapshot.trades.length - s.trades.length} SIP instalments are due but not recorded yet.',
            error: true,
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.s),
              child: TextButton(
                onPressed: () => command(repo.recordDueSips(LocalDate.today())),
                child: const Text('Record now'),
              ),
            ),
          ),
        ],
        _note(
          context,
          'Each instalment is recorded automatically when it falls due (when Orbit is next opened). It stays unconfirmed until you check it against the broker; units and NAV stay unknown.',
        ),
        if (message != null) _note(context, message!, error: true),
        if (pending.isNotEmpty)
          OrbitSection(
            title: 'To check (${pending.length})',
            children: [
              for (final t in pending)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OrbitListRow(
                      headline: names[t.instrumentId] ?? '',
                      supporting: '${dayLabel(t.at)} · unconfirmed',
                      trailing: Text(
                        shown(context, t.grossPaise),
                        maxLines: 1,
                        softWrap: false,
                        style: OrbitText.on(context, OrbitText.amount),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.s),
                      child: Row(
                        spacing: OrbitSpacing.s,
                        children: [
                          TextButton(
                            onPressed: () => command(repo.confirmSip(t.id, null, null, t.chargesPaise)),
                            child: const Text('Confirm'),
                          ),
                          TextButton(
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => CorrectSipDialog(repository: repo, trade: t),
                            ),
                            child: const Text('Correct'),
                          ),
                          TextButton(
                            onPressed: () => command(repo.reverseSip(t.id)),
                            child: Text(
                              'Mark failed',
                              style: TextStyle(color: Theme.of(context).colorScheme.error),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
        OrbitSection(
          title: 'Schedules',
          children: [
            if (sips.isEmpty) EmptyNote(s.sips.isEmpty ? 'No SIPs yet.' : 'No SIPs on this platform.'),
            for (final p in sips) _sipRow(context, p, names[p.instrumentId] ?? '', nextInstalment(p, today), today),
          ],
        ),
      ],
    );
  }

  /// Name; "amount • frequency • status" with a status icon; the next instalment as a date chip (§3.2).
  Widget _sipRow(BuildContext context, SipSchedule p, String name, LocalDate? next, LocalDate today) {
    final ended = p.active && next == null;
    final days = next == null ? null : next.epochDay - today.epochDay;
    final status = !p.active
        ? 'stopped'
        : ended
        ? 'ended'
        : days == 0
        ? 'due today'
        : 'due in $days ${days == 1 ? 'day' : 'days'}';
    final range =
        'from ${dayLabel(LocalDate.parse(p.start).startOfDayEpochMs)}'
        '${p.end == null ? '' : ' to ${dayLabel(LocalDate.parse(p.end!).startOfDayEpochMs)}'}';
    return OrbitListRow(
      key: ValueKey('sip-${p.id}'),
      leading: Semantics(
        label: !p.active ? 'Stopped' : (ended ? 'Ended' : 'Active'),
        child: Icon(
          !p.active
              ? Icons.pause_circle_outline
              : ended
              ? Icons.check_circle_outline
              : Icons.schedule,
        ),
      ),
      headline: name,
      supporting: '${shown(context, p.amountPaise)} • ${frequencyLabel(p.frequency)} • $status\n$range',
      supportingLines: 2,
      trailing: next == null ? null : DateChip(date: next, label: 'Next instalment'),
      actions: [
        OrbitRowAction(
          label: p.active ? 'Stop' : 'Resume',
          onSelected: () => command(investments(context).saveSip(p.copyWith(active: !p.active), LocalDate.today())),
        ),
      ],
    );
  }
}

class CorrectSipDialog extends StatefulWidget {
  const CorrectSipDialog({
    super.key,
    required this.repository,
    required this.trade,
  });
  final InvestmentRepository repository;
  final Trade trade;
  @override
  State<CorrectSipDialog> createState() => _CorrectSipDialogState();
}

class _CorrectSipDialogState extends State<CorrectSipDialog> {
  late LocalDate day = LocalDate.fromEpochMs(widget.trade.at);
  late final amount = TextEditingController(
    text: ExactDecimal.fromInt(widget.trade.grossPaise).movePointLeft(2).toPlainString(),
  );
  late final charges = TextEditingController(
    text: widget.trade.chargesPaise == 0
        ? ''
        : ExactDecimal.fromInt(widget.trade.chargesPaise).movePointLeft(2).toPlainString(),
  );
  String? error;
  @override
  void dispose() {
    amount.dispose();
    charges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AmountEditorReveal(
    child: AlertDialog(
      title: const Text('Correct instalment'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            const Text(
              'Enter what the broker actually debited. The same instalment is updated; nothing is added twice.',
              style: TextStyle(fontSize: 12),
            ),
            OutlinedButton(
              onPressed: () async {
                final d = await showOrbitDatePicker(context, day);
                if (mounted && d != null) setState(() => day = d);
              },
              child: Text('Date: ${dayLabel(day.startOfDayEpochMs)}'),
            ),
            TextField(
              controller: amount,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Amount invested (₹)',
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            TextField(
              controller: charges,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Charges (₹, optional)',
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () async {
            final a = rupeesToPaise(amount.text), c = charges.text.trim().isEmpty ? 0 : rupeesToPaise(charges.text);
            if (a == null || a <= 0 || c == null) {
              setState(() => error = 'Check the amounts');
              return;
            }
            final r = await widget.repository.confirmSip(
              widget.trade.id,
              day.startOfDayEpochMs,
              a,
              c,
            );
            if (!context.mounted) return;
            if (r is InvestmentFailed) {
              setState(() => error = r.reason);
            } else {
              Navigator.pop(context);
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

class IpoList extends StatelessWidget {
  const IpoList({super.key, required this.snapshot, this.platformId, this.header});
  final InvestmentSnapshot snapshot;
  final InvestmentListHeader? header;

  /// Only applications for shares on this platform (B2); all when null.
  final String? platformId;
  @override
  Widget build(BuildContext context) {
    final names = {for (final i in snapshot.instruments) i.id: i.name};
    final onPlatform = instrumentsOn(snapshot, platformId);
    final mine = snapshot.ipos.where((a) => onPlatform.contains(a.instrumentId));
    final applications = [
      ...mine.where((a) => !a.closed),
      ...mine.where((a) => a.closed),
    ];
    return InvestmentHomeList(
      key: const PageStorageKey('investment-ipos'),
      header: header,
      children: [
        if (applications.isEmpty)
          EmptyNote(snapshot.ipos.isEmpty ? 'No IPO applications yet.' : 'No IPO applications on this platform.'),
        if (applications.isNotEmpty)
          OrbitSection(
            children: [
              for (final a in applications)
                Builder(
                  builder: (context) {
                    final st = InvestmentFlows.ipoState(snapshot, a);
                    return OrbitListRow(
                      headline: names[a.instrumentId] ?? '',
                      supporting:
                          '${shown(context, st?.blockedPaise ?? 0)} blocked'
                          '${a.closed ? ' • closed' : ' • awaiting ${shown(context, st?.outstandingPaise ?? 0)}'}',
                      trailing: DateChip(date: LocalDate.fromEpochMs(a.events.first.at), label: 'Applied'),
                      onTap: () => navigate(context, ipoRoute(a.id)),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }
}
