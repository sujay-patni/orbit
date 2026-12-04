import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/data/sms_history_scan.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/domain/money.dart' show moneyAbs;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Capture → Scan past SMS (F1 phase B, route `capture/sms-scan`). Reads the SMS inbox for a date range from
/// the ticked sources only, shows what it found, and stores nothing until "Add". Added payments go to the
/// Capture inbox like any other message (same payment key, so ones already seen become the same item).
class CaptureSmsScanScreen extends StatelessWidget {
  const CaptureSmsScanScreen({super.key, this.bridge});
  final CaptureBridge? bridge;

  @override
  Widget build(BuildContext context) {
    final runtime = LedgerScope.read(context).runtime;
    return PageFrame(
      route: 'capture/sms-scan',
      child: ValueListenableBuilder<int>(
        valueListenable: runtime.datasetGeneration,
        builder: (_, generation, _) => CaptureSmsScan(
          key: ValueKey(generation),
          repository: CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration),
          bridge: bridge ?? platformCaptureBridge(),
          generation: generation,
        ),
      ),
    );
  }
}

class CaptureSmsScan extends StatefulWidget {
  const CaptureSmsScan({super.key, required this.repository, required this.bridge, required this.generation, this.now});
  final CaptureRepository repository;
  final CaptureBridge bridge;
  final int generation;

  /// Today, for the default range (tests pass a fixed day).
  final DateTime Function()? now;

  /// Longest range one scan reads.
  static const maxDays = 366;

  @override
  State<CaptureSmsScan> createState() => _CaptureSmsScanState();
}

class _CaptureSmsScanState extends State<CaptureSmsScan> {
  late final DateTime today = _day((widget.now ?? DateTime.now)());
  late DateTime from = today.subtract(const Duration(days: 30)), to = today;
  SmsScanPreview? preview;
  bool busy = false;
  String? message;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
  static String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Future<void> pick(bool start) async {
    final first = today.subtract(const Duration(days: 5 * 366));
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? from : to,
      firstDate: first,
      lastDate: today,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        from = picked;
        if (to.isBefore(from)) to = from;
      } else {
        to = picked;
        if (from.isAfter(to)) from = to;
      }
      if (to.difference(from).inDays > CaptureSmsScan.maxDays) {
        start
            ? to = from.add(const Duration(days: CaptureSmsScan.maxDays))
            : from = to.subtract(const Duration(days: CaptureSmsScan.maxDays));
      }
      preview = null;
      message = null;
    });
  }

  Future<void> scan() async {
    if (busy) return;
    setState(() {
      busy = true;
      preview = null;
      message = null;
    });
    try {
      final codes = smsSenderCodes((await widget.repository.config()).settings);
      if (codes.isEmpty) {
        message = 'Turn on Read bank SMS and tick at least one source first.';
        return;
      }
      final end = to.add(const Duration(days: 1)).millisecondsSinceEpoch - 1;
      final scanned = await widget.bridge.scanSms(from.millisecondsSinceEpoch, end, codes);
      preview = await widget.repository.previewSms(scanned);
      if (preview!.total == 0) message = 'No SMS from your ticked sources in these dates.';
    } on PlatformException catch (_) {
      message = 'Android has not allowed Orbit to read SMS. Allow it in Capture setup, then scan again.';
    } catch (_) {
      message = 'The scan did not finish. Try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add() async {
    final p = preview;
    if (busy || p == null || p.payments.isEmpty) return;
    setState(() => busy = true);
    try {
      await widget.repository.intake([for (final s in p.payments) s.message], expectedGeneration: widget.generation);
      if (!mounted) return;
      final n = p.payments.length;
      setState(() {
        preview = null;
        message = n == 1
            ? 'Added 1 payment to Capture. Review it in the inbox.'
            : 'Added $n payments to Capture. Review them in the inbox.';
      });
    } catch (_) {
      if (mounted) setState(() => message = 'Nothing was added. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dim = OrbitText.dim(context, OrbitText.rowSecondary);
    final p = preview;
    final privacy = AmountPrivacy.of(context);
    return Column(
      children: [
        const OrbitTopBar(title: 'Scan past SMS', back: true),
        Expanded(
          child: ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  'Orbit reads SMS from your ticked sources for the dates you pick, on this phone only. '
                  'Nothing is kept until you tap Add; one-time passwords and offers are skipped.',
                  style: dim,
                ),
              ),
              ListTile(
                key: const ValueKey('capture.scan.from'),
                title: const Text('From'),
                trailing: Text(_date(from)),
                onTap: busy ? null : () => pick(true),
              ),
              ListTile(
                key: const ValueKey('capture.scan.to'),
                title: const Text('To'),
                trailing: Text(_date(to)),
                onTap: busy ? null : () => pick(false),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(
                    key: const ValueKey('capture.scan.run'),
                    onPressed: busy ? null : scan,
                    child: const Text('Scan'),
                  ),
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (message != null) EmptyNote(message!),
              if (p != null && p.total > 0) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                  child: Text(
                    [
                      p.payments.length == 1 ? '1 new payment' : '${p.payments.length} new payments',
                      if (p.alreadySeen > 0) '${p.alreadySeen} already in Capture',
                      if (p.notPayments > 0) '${p.notPayments} not payments',
                      if (p.unread > 0) '${p.unread} could not be read',
                    ].join(' · '),
                    key: const ValueKey('capture.scan.summary'),
                    style: OrbitText.dim(context, OrbitText.rowSecondary).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                for (final s in p.payments)
                  ListTile(
                    title: Text(s.payment.counterparty ?? 'Payment'),
                    subtitle: Text(_date(DateTime.fromMillisecondsSinceEpoch(s.payment.occurredAt)), style: dim),
                    trailing: Text(
                      privacy.show(
                        '${s.payment.direction == PaymentDirection.debit ? '−' : '+'}'
                        '${moneyAbs(s.payment.amount, s.payment.currency)}',
                      ),
                    ),
                  ),
                if (p.payments.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: FilledButton(
                      key: const ValueKey('capture.scan.add'),
                      onPressed: busy ? null : add,
                      child: Text(p.payments.length == 1 ? 'Add 1 to Capture' : 'Add ${p.payments.length} to Capture'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
