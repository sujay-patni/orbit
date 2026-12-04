import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

String memoDateLabel(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} (${days[d.weekday - 1]})';
}

/// Standalone notes, pinned first and newest first within each group.
class MemoList extends StatelessWidget {
  const MemoList({super.key, required this.memos, required this.onOpen});
  final List<Memo> memos;
  final ValueChanged<String?> onOpen;

  @override
  Widget build(BuildContext context) {
    if (memos.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 132),
        child: Column(
          children: [
            Icon(
              Icons.sticky_note_2_outlined,
              size: 56,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 6),
            Text(
              'No data available.',
              style: TextStyle(
                fontSize: 14,
                height: 19 / 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    final sorted = sortedStable(memos, (a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.date.compareTo(a.date);
    });
    return ListView(
      key: const PageStorageKey('money.memo.list'),
      children: [
        for (final m in sorted) MemoRow(memo: m, onOpen: () => onOpen(m.id)),
      ],
    );
  }
}

class MemoRow extends StatelessWidget {
  const MemoRow({super.key, required this.memo, required this.onOpen});
  final Memo memo;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          child: Row(
            children: [
              Icon(
                Icons.sticky_note_2_outlined,
                size: 22,
                color: Color(memo.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      memo.title.trim().isEmpty ? memo.text : memo.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, height: 19 / 14),
                    ),
                    if (memo.title.trim().isNotEmpty && memo.text.trim().isNotEmpty)
                      Text(
                        memo.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 16 / 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    Text(
                      memoDateLabel(memo.date),
                      style: TextStyle(
                        fontSize: 10,
                        height: 14 / 10,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (memo.pinned)
                Icon(
                  Icons.push_pin_outlined,
                  semanticLabel: 'Pinned',
                  size: 18,
                  color: Color(memo.color),
                ),
            ],
          ),
        ),
      ),
      const Divider(height: 1),
    ],
  );
}

class MemoEditScreen extends StatefulWidget {
  const MemoEditScreen({super.key, this.id});
  final String? id;
  @override
  State<MemoEditScreen> createState() => _MemoEditScreenState();
}

class _MemoEditScreenState extends State<MemoEditScreen> {
  final _title = TextEditingController(), _text = TextEditingController();
  late String _newId;
  late OrbitRouteUiState _ui;
  String? _actualId;
  late int _date, _color;
  bool _pinned = false, _initialized = false, _closing = false, _allowPop = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _newId = _ui.read<String>('memo.newId') ?? const Uuid().v4();
    final id = widget.id;
    _actualId = id == 'new' || (id?.startsWith('day:') ?? false) ? null : id;
    final memo = LedgerScope.read(context).state.memos.where((m) => m.id == _actualId).firstOrNull;
    var now = DateTime.now();
    if (id != null && id.startsWith('day:')) {
      final epoch = int.tryParse(id.substring(4));
      if (epoch != null) {
        final day = LocalDate.ofEpochDay(epoch);
        now = DateTime(
          day.year,
          day.month,
          day.day,
          now.hour,
          now.minute,
          now.second,
          now.millisecond,
          now.microsecond,
        );
      }
    }
    _date = _ui.read<int>('memo.date') ?? memo?.date ?? now.millisecondsSinceEpoch;
    _color = _ui.read<int>('memo.color') ?? memo?.color ?? Memo.defaultColor;
    _pinned = _ui.read<bool>('memo.pin') ?? memo?.pinned ?? false;
    _title.text = _ui.read<String>('memo.title') ?? memo?.title ?? '';
    _text.text = _ui.read<String>('memo.text') ?? memo?.text ?? '';
    _saveDraft();
    _title.addListener(_saveDraft);
    _text.addListener(_saveDraft);
  }

  void _saveDraft() {
    _ui.write('memo.newId', _newId);
    _ui.write('memo.date', _date);
    _ui.write('memo.color', _color);
    _ui.write('memo.pin', _pinned);
    _ui.write('memo.title', _title.text);
    _ui.write('memo.text', _text.text);
  }

  Future<void> _finish({bool delete = false}) async {
    if (_closing) return;
    _closing = true;
    final store = LedgerScope.read(context);
    if (delete || (_title.text.trim().isEmpty && _text.text.trim().isEmpty)) {
      if (_actualId != null) await store.deleteMemo(_actualId!);
    } else {
      await store.saveMemo(
        Memo(
          id: _actualId ?? _newId,
          date: _date,
          title: _title.text.trim(),
          text: _text.text.trim(),
          color: _color,
          pinned: _pinned,
        ),
      );
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _chooseDate() async {
    final day = await showOrbitDatePicker(
      context,
      LocalDate.fromEpochMs(_date),
    );
    if (!mounted || day == null) return;
    final old = DateTime.fromMillisecondsSinceEpoch(_date);
    setState(
      () => _date = DateTime(
        day.year,
        day.month,
        day.day,
        old.hour,
        old.minute,
        old.second,
        old.millisecond,
      ).millisecondsSinceEpoch,
    );
    _saveDraft();
  }

  void _chooseColor() => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Note colour'),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final c in chartColors.take(5))
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Semantics(
                button: true,
                label: 'Colour ${chartColors.indexOf(c) + 1}',
                child: InkWell(
                  onTap: () {
                    setState(() => _color = c.toARGB32().toSigned(32));
                    _saveDraft();
                    Navigator.pop(dialogContext);
                  },
                  child: Container(width: 36, height: 36, color: c),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageFrame(
    route: 'memo/${widget.id ?? 'new'}',
    onBack: _allowPop ? null : _finish,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OrbitTopBar(
          title: 'Note',
          back: true,
          actions: [
            if (_actualId != null)
              IconButton(
                tooltip: 'Delete note',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (await confirmDelete(context, message: 'Delete note?') && mounted) {
                    await _finish(delete: true);
                  }
                },
              ),
            // F9 r4 D-r4-1: Note colour moves into More options with Help; Delete and Pin stay direct.
            PopupMenuButton<String>(
              tooltip: 'More options',
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                if (value == 'colour') {
                  _chooseColor();
                } else {
                  OrbitShell.helpActionOf(context)?.onPressed?.call();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'colour', child: Text('Note colour')),
                if (OrbitShell.helpActionOf(context) != null) const PopupMenuItem(value: 'help', child: Text('Help')),
              ],
            ),
            IconButton(
              tooltip: 'Pin note',
              isSelected: _pinned,
              icon: Icon(
                Icons.push_pin_outlined,
                color: _pinned ? Color(_color) : Theme.of(context).colorScheme.onSurface,
              ),
              onPressed: () => setState(() {
                _pinned = !_pinned;
                _saveDraft();
              }),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 25, top: 25),
          child: InkWell(
            onTap: _chooseDate,
            child: SizedBox(
              height: 25,
              child: Text(
                memoDateLabel(_date),
                style: TextStyle(
                  fontSize: 18,
                  height: 25 / 18,
                  color: Color(_color),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 8),
            child: TextField(
              controller: _title,
              cursorColor: Color(_color),
              style: const TextStyle(fontSize: 16, height: 22 / 16),
              decoration: const InputDecoration(
                hintText: 'Title',
                border: InputBorder.none,
                isCollapsed: true,
              ),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 8),
            child: TextField(
              controller: _text,
              cursorColor: Color(_color),
              expands: true,
              maxLines: null,
              textAlignVertical: TextAlignVertical.top,
              style: const TextStyle(fontSize: 14, height: 20 / 14),
              decoration: const InputDecoration(
                hintText: 'Note',
                border: InputBorder.none,
                isCollapsed: true,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
