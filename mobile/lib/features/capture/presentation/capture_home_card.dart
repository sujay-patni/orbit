import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/capture/data/capture_reads.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/home/home.dart';

/// Capture on Home (DESIGN-OVERHAUL §3.6, DO-3 a): a card whenever Capture is on, plus the attention lines.
///
/// The card's lines are plain data; Home formats and masks every amount. While Capture is off the source is
/// "not set up", and the catalogue's `onlyWhenReady` keeps Home from drawing the card at all.
abstract final class CaptureHomeCard {
  static final _states = Expando<_CaptureHome>();

  static final source = HomeCardSource(
    id: 'capture',
    title: 'Capture',
    open: const PushRoute('capture'),
    watch: (runtime) => _states[runtime] ??= _CaptureHome(CaptureReads(runtime.db)),
  );

  /// The card for [summary] at [now]: Home lines, then attention.
  static HomeCardReady ready(CaptureHomeSummary summary, DateTime now) => HomeCardReady(
    asOf: LocalDate.fromDateTime(now),
    lines: lines(summary, now),
    attention: [
      if (summary.open > 0)
        HomeAttention(
          id: 'capture.review',
          text: summary.open == 1 ? '1 captured payment to review' : '${summary.open} captured payments to review',
          severity: 2,
          target: const PushRoute('capture'),
        ),
      if (summary.unread > 0)
        HomeAttention(
          id: 'capture.unread',
          text: summary.unread == 1
              ? "1 message Orbit couldn't read"
              : "${summary.unread} messages Orbit couldn't read",
          severity: 1,
          target: const PushRoute('capture/unread'),
        ),
    ],
  );

  /// At most 3 lines: the count line, then the newest open payments.
  static List<HomeLine> lines(CaptureHomeSummary summary, DateTime now) {
    final saved = summary.savedThisMonth == 0 ? null : '${summary.savedThisMonth} saved this month';
    if (summary.open == 0) {
      final last = summary.lastCaptureAt;
      return [
        HomeLine(
          label: 'All caught up',
          note: [last == null ? 'Nothing captured yet' : 'Last capture ${ago(last, now)}', ?saved].join(' · '),
        ),
      ];
    }
    return [
      HomeLine(label: 'To review', value: HomeCount(summary.open), note: saved),
      for (final p in summary.latest.take(2))
        HomeLine(
          label: p.counterparty ?? kindLabel(p.kind),
          value: HomeAmount(minor: p.direction == PaymentDirection.debit ? -p.amount : p.amount, currency: p.currency),
          tone: p.direction == PaymentDirection.debit ? HomeTone.bad : HomeTone.good,
          note: [?_accountWord(p.account), day(p.occurredAt, now)].join(' · '),
        ),
    ];
  }

  static String kindLabel(PaymentKind k) => switch (k) {
    PaymentKind.expense => 'Payment',
    PaymentKind.income => 'Money received',
    PaymentKind.cardRepayment => 'Card bill payment',
    PaymentKind.walletTopUp => 'Wallet top-up',
    PaymentKind.refund => 'Refund',
    PaymentKind.reversal => 'Reversal',
  };

  static String? _accountWord(AccountHint? hint) => switch (hint?.kind) {
    null => null,
    AccountKind.card => 'Card',
    AccountKind.bank => 'Bank',
    AccountKind.wallet => 'Wallet',
    AccountKind.upi => 'UPI',
  };

  /// "just now", "5 min ago", "2 h ago", "3 days ago", or a date after a week.
  static String ago(int epochMs, DateTime now) {
    final d = now.difference(DateTime.fromMillisecondsSinceEpoch(epochMs));
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    if (d.inDays < 7) return d.inDays == 1 ? '1 day ago' : '${d.inDays} days ago';
    return 'on ${day(epochMs, now)}';
  }

  /// "Today", "Yesterday", "3 Dec" (with the year when it is not this year).
  static String day(int epochMs, DateTime now) {
    final d = LocalDate.fromEpochMs(epochMs);
    final today = LocalDate.fromDateTime(now);
    if (d == today) return 'Today';
    if (d == today.plusDays(-1)) return 'Yesterday';
    final text = '${d.day} ${_months[d.month - 1]}';
    return d.year == today.year ? text : '$text ${d.year}';
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
}

class _CaptureHome extends ValueNotifier<HomeCardState> {
  _CaptureHome(this.reads) : super(const HomeCardLoading());

  final CaptureReads reads;
  StreamSubscription<void>? _changes;
  int _epoch = 0;

  @override
  void addListener(VoidCallback listener) {
    final start = !hasListeners;
    super.addListener(listener);
    if (!start) return;
    _changes = reads.attentionChanges.listen((_) => unawaited(_refresh()));
    unawaited(_refresh());
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    _epoch++;
    unawaited(_changes?.cancel());
    _changes = null;
    value = const HomeCardLoading();
  }

  Future<void> _refresh() async {
    final epoch = ++_epoch;
    try {
      final now = DateTime.now();
      final summary = await reads.homeSummary(now: now);
      if (!hasListeners || epoch != _epoch) return;
      value = summary == null
          ? const HomeCardNotSetUp(prompt: 'Set up Capture', target: PushRoute('capture/setup'))
          : CaptureHomeCard.ready(summary, now);
    } catch (_) {
      if (hasListeners && epoch == _epoch) value = const HomeCardUnavailable('Capture could not be loaded.');
    }
  }
}
