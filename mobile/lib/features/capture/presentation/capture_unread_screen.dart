import 'package:flutter/material.dart';
import 'package:orbit/core/database/orbit_database.dart' show CaptureEventRow;
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/features/capture/data/capture_reads.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// "Couldn't read" (Home `capture.unread`): unreadable messages in the retention window. A message from a
/// source the person added offers Teach Orbit; every message can be marked "Not a payment".
class CaptureUnreadScreen extends StatelessWidget {
  const CaptureUnreadScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final runtime = LedgerScope.read(context).runtime;
    return PageFrame(
      route: 'capture/unread',
      child: OrbitScaffold(
        title: "Couldn't read",
        leading: OrbitLeading.back,
        body: ValueListenableBuilder<int>(
          valueListenable: runtime.datasetGeneration,
          builder: (context, generation, _) => CaptureUnreadList(
            key: ValueKey(generation),
            reads: CaptureReads(runtime.db),
            repository: CaptureRepository(runtime.db, runtime.boundary, runtime.datasetGeneration),
            generation: generation,
            onTeach: (eventId) => OrbitShell.of(context).nav.push<void>('capture/teach/$eventId'),
          ),
        ),
      ),
    );
  }
}

class CaptureUnreadList extends StatefulWidget {
  const CaptureUnreadList({
    super.key,
    required this.reads,
    required this.repository,
    required this.generation,
    this.onTeach,
  });
  final CaptureReads reads;
  final CaptureRepository repository;
  final int generation;

  /// Opens Teach Orbit for one event; returns when it closes.
  final Future<void> Function(String eventId)? onTeach;

  @override
  State<CaptureUnreadList> createState() => _CaptureUnreadListState();
}

typedef _Unread = ({List<CaptureEventRow> rows, Map<String, CaptureSource> sources});

class _CaptureUnreadListState extends State<CaptureUnreadList> {
  late Future<_Unread> _messages = _load();
  bool busy = false;

  Future<_Unread> _load() async {
    final rows = await widget.reads.unreadMessages();
    final config = await widget.repository.config();
    return (
      rows: rows,
      sources: {
        for (final r in rows)
          if (_message(r) case final m?) r.id: ?CaptureRepository.customSourceFor(m, config.customSources.values),
      },
    );
  }

  static CaptureMessage? _message(CaptureEventRow r) => r.body == null
      ? null
      : CaptureMessage(
          sourceKind: CaptureSourceKind.fromCode(r.sourceKind),
          sourceApp: r.sourceApp,
          sender: r.sender,
          title: r.title,
          body: r.body!,
          receivedAt: r.receivedAt,
          deliveryKey: r.deliveryKey,
        );

  void _reload() {
    final next = _load();
    setState(() {
      _messages = next;
    });
  }

  Future<void> _teach(String eventId) async {
    await widget.onTeach?.call(eventId);
    if (mounted) _reload();
  }

  Future<void> _notPayment(String eventId) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.repository.markNotPayment(eventId, expectedGeneration: widget.generation);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('That could not be saved. Try again.')));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        _reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _messages,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const LoadingState();
      if (snapshot.hasError) return ErrorState(message: 'Messages could not be loaded.', onRetry: _reload);
      final (:rows, :sources) = snapshot.requireData;
      if (rows.isEmpty) {
        return const EmptyState(icon: Icons.mark_email_read_outlined, title: 'No unread messages');
      }
      return ListView(
        children: [
          OrbitSection(
            children: [
              for (final message in rows)
                OrbitListRow(
                  key: ValueKey('capture.unread.${message.id}'),
                  headline: sources[message.id]?.label ?? message.sender ?? message.sourceApp,
                  supporting: [
                    MaterialLocalizations.of(context).formatMediumDate(
                      DateTime.fromMillisecondsSinceEpoch(message.receivedAt),
                    ),
                    if (sources.containsKey(message.id)) 'Tap to teach Orbit',
                  ].join(' · '),
                  onTap: busy || !sources.containsKey(message.id) || widget.onTeach == null
                      ? null
                      : () => _teach(message.id),
                  actions: [
                    if (sources.containsKey(message.id) && widget.onTeach != null)
                      OrbitRowAction(label: 'Teach Orbit', onSelected: () => _teach(message.id)),
                    OrbitRowAction(label: 'Not a payment', onSelected: () => _notPayment(message.id)),
                  ],
                ),
            ],
          ),
        ],
      );
    },
  );
}
