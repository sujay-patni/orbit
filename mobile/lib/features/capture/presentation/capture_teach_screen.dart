import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/inputs/orbit_segmented_control.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/taught_pattern.dart';
import 'package:orbit/features/capture/domain/parse/teach_selection.dart';
import 'package:orbit/shared/ledger/domain/money.dart' show moneyAbs, newId;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Teach Orbit (PLAN 4.3, route `capture/teach/{id}`): the person taps the amount and the other parts of one
/// unreadable message from a source they added; Orbit saves a template with no digits or values and reads
/// the source's other unread messages again.
class CaptureTeachScreen extends StatelessWidget {
  const CaptureTeachScreen({super.key, required this.eventId});
  final String eventId;

  @override
  Widget build(BuildContext context) {
    final scope = LedgerScope.read(context);
    final runtime = scope.runtime;
    final currencies = scope.state.currencies;
    return PageFrame(
      route: 'capture/teach',
      child: ValueListenableBuilder<int>(
        valueListenable: runtime.datasetGeneration,
        builder: (context, generation, _) => CaptureTeach(
          key: ValueKey(generation),
          repository: CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration),
          eventId: eventId,
          generation: generation,
          baseCurrency: currencies.where((c) => c.main).firstOrNull?.code,
          configuredCurrencies: {for (final c in currencies) c.code},
          onDone: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

class CaptureTeach extends StatefulWidget {
  const CaptureTeach({
    super.key,
    required this.repository,
    required this.eventId,
    required this.generation,
    required this.baseCurrency,
    this.configuredCurrencies = const {},
    this.onDone,
    this.ids = newId,
    this.clock,
  });
  final CaptureRepository repository;
  final String eventId;
  final int generation;
  final String? baseCurrency;
  final Set<String> configuredCurrencies;
  final VoidCallback? onDone;
  final String Function() ids;
  final int Function()? clock;

  @override
  State<CaptureTeach> createState() => _CaptureTeachState();
}

class _CaptureTeachState extends State<CaptureTeach> {
  CaptureMessage? message;
  CaptureSource? source;
  int formats = 0;
  bool loaded = false, busy = false;
  String? error;
  TeachSelection selection = const TeachSelection('');
  TeachMode mode = TeachMode.amount;
  PaymentDirection direction = PaymentDirection.debit;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final m = await widget.repository.unreadMessage(widget.eventId);
      final c = await widget.repository.config();
      final s = m == null ? null : CaptureRepository.customSourceFor(m, c.customSources.values);
      if (!mounted) return;
      setState(() {
        message = m;
        source = s;
        formats = s == null ? 0 : c.patternsFor(s.id).length;
        selection = TeachSelection(m?.text ?? '');
        loaded = true;
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loaded = true;
          error = 'This message could not be loaded.';
        });
      }
    }
  }

  TaughtPattern? get pattern => selection.compile(
    direction: direction,
    baseCurrency: widget.baseCurrency,
    configuredCurrencies: widget.configuredCurrencies,
  );

  Future<void> save(TaughtPattern compiled) async {
    final s = source;
    if (busy || s == null) return;
    setState(() => busy = true);
    try {
      await widget.repository.savePattern(
        CapturePattern(
          id: widget.ids(),
          sourceId: s.id,
          tokens: compiled.tokenCodes,
          direction: compiled.direction,
          accountKind: compiled.accountKind,
          createdAt: (widget.clock ?? () => DateTime.now().millisecondsSinceEpoch)(),
        ),
        expectedGeneration: widget.generation,
      );
      final reread = await widget.repository.rereadUnread(s.id, expectedGeneration: widget.generation);
      if (!mounted) return;
      final read = reread.newItems + reread.merged;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            read == 1
                ? 'Format saved. 1 message is ready to review.'
                : 'Format saved. $read messages are ready to review.',
          ),
        ),
      );
      widget.onDone?.call();
    } on StateError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('The format could not be saved. Try again.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compiled = loaded && source != null ? pattern : null;
    return OrbitScaffold(
      title: 'Teach Orbit',
      leading: OrbitLeading.back,
      body: _body(context, compiled),
      bottomBar: source == null
          ? null
          : Padding(
              padding: const EdgeInsets.all(OrbitSpacing.gutter),
              child: OrbitButton.primary(
                key: const ValueKey('capture.teach.save'),
                label: 'Save format',
                onPressed: busy || compiled == null || formats >= CaptureCodec.maxPatternsPerSource
                    ? null
                    : () => save(compiled),
              ),
            ),
    );
  }

  Widget _body(BuildContext context, TaughtPattern? compiled) {
    if (!loaded) return const LoadingState();
    if (error != null) return ErrorState(message: error!, onRetry: load);
    final m = message;
    final s = source;
    if (m == null) {
      return const EmptyState(icon: Icons.mark_email_read_outlined, title: 'This message was already read or removed.');
    }
    if (s == null) {
      return const EmptyState(
        icon: Icons.school_outlined,
        title: 'Teach Orbit works for senders and apps you added yourself.',
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Color? tint(TeachMode? mark) => switch (mark) {
      TeachMode.amount => scheme.primaryContainer,
      TeachMode.account => scheme.secondaryContainer,
      TeachMode.merchant => scheme.tertiaryContainer,
      TeachMode.reference => scheme.surfaceContainerHighest,
      TeachMode.hide => scheme.errorContainer,
      null => null,
    };
    final preview = compiled == null ? null : _preview(compiled, m, s);
    return ListView(
      children: [
        OrbitSection(
          title: 'From ${s.label}',
          padding: const EdgeInsets.all(OrbitSpacing.m),
          children: [
            Wrap(
              spacing: OrbitSpacing.xs,
              runSpacing: OrbitSpacing.xs,
              children: [
                for (final t in selection.tokens)
                  Semantics(
                    button: true,
                    label: '${t.text}${selection.markOf(t) == null ? '' : ', marked ${selection.markOf(t)!.name}'}',
                    child: InkWell(
                      key: ValueKey('capture.teach.token.${t.start}'),
                      onTap: busy ? null : () => setState(() => selection = selection.tap(t, mode)),
                      borderRadius: BorderRadius.circular(OrbitSpacing.xs),
                      // No alignment: inside a Wrap that would stretch each word to the full line.
                      child: Container(
                        constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget, minWidth: 32),
                        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.xs, vertical: OrbitSpacing.m),
                        decoration: BoxDecoration(
                          color: tint(selection.markOf(t)),
                          borderRadius: BorderRadius.circular(OrbitSpacing.xs),
                        ),
                        child: Text(t.text, style: theme.textTheme.bodyLarge),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        OrbitSection(
          title: 'Tap a word to mark it as',
          padding: const EdgeInsets.all(OrbitSpacing.m),
          children: [
            OrbitSegmentedControl<TeachMode>(
              segments: const [
                OrbitSegment(TeachMode.amount, 'Amount'),
                OrbitSegment(TeachMode.account, 'Account'),
                OrbitSegment(TeachMode.merchant, 'With'),
                OrbitSegment(TeachMode.reference, 'Ref'),
                OrbitSegment(TeachMode.hide, 'Hide'),
              ],
              selected: mode,
              onChanged: (v) => setState(() => mode = v),
            ),
          ],
        ),
        OrbitSection(
          title: 'Money went',
          padding: const EdgeInsets.all(OrbitSpacing.m),
          children: [
            OrbitSegmentedControl<PaymentDirection>(
              segments: const [
                OrbitSegment(PaymentDirection.debit, 'Out'),
                OrbitSegment(PaymentDirection.credit, 'In'),
              ],
              selected: direction,
              onChanged: (v) => setState(() => direction = v),
            ),
          ],
        ),
        OrbitSection(
          title: 'Orbit will remember',
          padding: const EdgeInsets.all(OrbitSpacing.m),
          children: [
            Text(
              compiled?.preview ?? 'Tap the amount first. Hide any word, such as your name, that should not be kept.',
              key: const ValueKey('capture.teach.preview'),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (preview != null)
              Padding(
                padding: const EdgeInsets.only(top: OrbitSpacing.s),
                child: Text(preview, key: const ValueKey('capture.teach.result'), style: theme.textTheme.bodyLarge),
              ),
            if (formats >= CaptureCodec.maxPatternsPerSource)
              Text(
                'This source already has ${CaptureCodec.maxPatternsPerSource} formats. Delete one in Capture setup.',
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
              ),
          ],
        ),
      ],
    );
  }

  /// "Paid ₹250.00 · a/c 1234 · shop@ybl", read back with the new template.
  String? _preview(TaughtPattern compiled, CaptureMessage m, CaptureSource s) {
    final read = compiled.read(
      m,
      issuer: s.issuer,
      baseCurrency: widget.baseCurrency,
      configuredCurrencies: widget.configuredCurrencies,
    );
    if (read == null) return null;
    return [
      '${read.direction == PaymentDirection.debit ? 'Paid' : 'Received'} ${moneyAbs(read.amount, read.currency)}',
      if (read.account?.last4 case final last4?) 'a/c $last4',
      ?read.counterparty,
      if (read.reference case final ref?) 'ref $ref',
    ].join(' · ');
  }
}
